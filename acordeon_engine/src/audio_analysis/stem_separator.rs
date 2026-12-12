use std::f32::consts::PI;

use super::fft::{fft_radix2, generate_hann_window};

/// Modo de aislamiento de fuente para extracción de melodía de acordeón.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AccordionIsolationMode {
    /// Pista de acordeón solista, tutorial o conjunto instrumental sin voz (HPSS + pasa-banda).
    Instrumental,
    /// Mezcla comercial completa con voz cantante (HPSS + supresión vocal Mid/Side + bloqueo de fase de lengüeta libre).
    FullMixVocalSuppression,
}

/// IFFT in-place calculada mediante conjugación compleja sobre `fft_radix2`.
fn ifft_radix2(real: &mut [f32], imag: &mut [f32]) {
    let n = real.len() as f32;
    for im in imag.iter_mut() {
        *im = -*im;
    }
    fft_radix2(real, imag);
    let inv_n = 1.0 / n.max(1.0);
    for (re, im) in real.iter_mut().zip(imag.iter_mut()) {
        *re *= inv_n;
        *im = -*im * inv_n;
    }
}

fn wrap_phase(phi: f32) -> f32 {
    let two_pi = 2.0 * PI;
    phi - two_pi * ((phi + PI) / two_pi).floor()
}

/// Aísla la componente melódica del acordeón suprimiendo percusión (caja/guacharaca), bajo (`< 190 Hz`)
/// y, cuando `mode == FullMixVocalSuppression`, atenuando la voz cantante mediante coherencia central
/// estéreo (Mid/Side) combinada con estabilidad de frecuencia instantánea de lengüeta libre (vocoder de fase).
pub fn isolate_accordion_signal(
    mono: &[f32],
    stereo_left: Option<&[f32]>,
    stereo_right: Option<&[f32]>,
    sample_rate: f32,
    mode: AccordionIsolationMode,
) -> Vec<f32> {
    let win_size = 2048usize;
    let hop = 512usize; // Solapamiento 75% (cumple condición COLA con ventana Hann al cuadrado: suma = 1.5)

    if mono.len() < win_size || !sample_rate.is_finite() || sample_rate <= 0.0 {
        return mono.to_vec();
    }

    let n_frames = (mono.len() - win_size) / hop + 1;
    let half_bins = win_size / 2 + 1;
    let bin_hz = sample_rate / (win_size as f32);

    // Banda melódica útil del acordeón diatónico: ~G3 (196 Hz) hasta ~A7 (3520 Hz)
    let min_bin = ((185.0 / bin_hz).floor() as usize).max(2);
    let max_bin = ((3600.0 / bin_hz).ceil() as usize).min(half_bins - 2);
    if min_bin >= max_bin {
        return mono.to_vec();
    }

    let hann = generate_hann_window(win_size);

    let mut stft_re = vec![0.0f32; n_frames * half_bins];
    let mut stft_im = vec![0.0f32; n_frames * half_bins];
    let mut mags = vec![0.0f32; n_frames * half_bins];
    let mut phases = vec![0.0f32; n_frames * half_bins];

    // Coherencia central estéreo opcional en [0, 1] para atenuar voz solista paneada al centro
    let has_stereo = mode == AccordionIsolationMode::FullMixVocalSuppression
        && stereo_left.map(|l| l.len() == mono.len()).unwrap_or(false)
        && stereo_right.map(|r| r.len() == mono.len()).unwrap_or(false);

    let mut center_coherence = if has_stereo {
        vec![0.0f32; n_frames * half_bins]
    } else {
        Vec::new()
    };

    let mut buf_re = vec![0.0f32; win_size];
    let mut buf_im = vec![0.0f32; win_size];
    let mut l_re = if has_stereo {
        vec![0.0f32; win_size]
    } else {
        Vec::new()
    };
    let mut l_im = if has_stereo {
        vec![0.0f32; win_size]
    } else {
        Vec::new()
    };
    let mut r_re = if has_stereo {
        vec![0.0f32; win_size]
    } else {
        Vec::new()
    };
    let mut r_im = if has_stereo {
        vec![0.0f32; win_size]
    } else {
        Vec::new()
    };

    for t in 0..n_frames {
        let offset = t * hop;
        for i in 0..win_size {
            buf_re[i] = mono[offset + i] * hann[i];
            buf_im[i] = 0.0;
        }
        fft_radix2(&mut buf_re, &mut buf_im);

        if has_stereo {
            let left = stereo_left.unwrap();
            let right = stereo_right.unwrap();
            for i in 0..win_size {
                l_re[i] = left[offset + i] * hann[i];
                l_im[i] = 0.0;
                r_re[i] = right[offset + i] * hann[i];
                r_im[i] = 0.0;
            }
            fft_radix2(&mut l_re, &mut l_im);
            fft_radix2(&mut r_re, &mut r_im);
        }

        let row = t * half_bins;
        for k in 0..half_bins {
            let re = buf_re[k];
            let im = buf_im[k];
            stft_re[row + k] = re;
            stft_im[row + k] = im;
            mags[row + k] = (re * re + im * im).sqrt();
            phases[row + k] = im.atan2(re);

            if has_stereo {
                let l_mag_sq = l_re[k] * l_re[k] + l_im[k] * l_im[k];
                let r_mag_sq = r_re[k] * r_re[k] + r_im[k] * r_im[k];
                let cross_re = l_re[k] * r_re[k] + l_im[k] * r_im[k];
                let denom = (l_mag_sq + r_mag_sq).max(1e-12);
                center_coherence[row + k] = (2.0 * cross_re / denom).clamp(0.0, 1.0);
            }
        }
    }

    // 1. Separación Armónico-Percusiva 2D (HPSS por mediana horizontal vs vertical)
    let h_rad = 4usize; // 9 frames (~104 ms)
    let p_rad = 6usize; // 13 bins (~280 Hz)
    let mut med_buf = Vec::with_capacity(15);
    let mut h_spec = vec![0.0f32; n_frames * half_bins];
    let mut p_spec = vec![0.0f32; n_frames * half_bins];

    for t in 0..n_frames {
        let t0 = t.saturating_sub(h_rad);
        let t1 = (t + h_rad + 1).min(n_frames);
        let row = t * half_bins;

        for k in min_bin..=max_bin {
            med_buf.clear();
            for tt in t0..t1 {
                med_buf.push(mags[tt * half_bins + k]);
            }
            med_buf.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
            h_spec[row + k] = med_buf[med_buf.len() / 2];

            let k0 = k.saturating_sub(p_rad);
            let k1 = (k + p_rad + 1).min(half_bins);
            med_buf.clear();
            for kk in k0..k1 {
                med_buf.push(mags[row + kk]);
            }
            med_buf.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
            p_spec[row + k] = med_buf[med_buf.len() / 2];
        }
    }

    // 2. En modo FullMixVocalSuppression: calcular frecuencia instantánea por derivada de fase
    //    Las lengüetas de acero del acordeón mantienen frecuencia fija (< 15 cents de deriva entre frames),
    //    mientras que la voz cantante presenta vibrato (5–7 Hz, ±35–80 cents), portamento y consonantes.
    let mut inst_cents_drift = if mode == AccordionIsolationMode::FullMixVocalSuppression {
        vec![0.0f32; n_frames * half_bins]
    } else {
        Vec::new()
    };

    if mode == AccordionIsolationMode::FullMixVocalSuppression && n_frames >= 3 {
        let expected_adv_step = 2.0 * PI * (hop as f32) / (win_size as f32);
        let mut inst_freq = vec![0.0f32; n_frames * half_bins];

        for t in 1..n_frames {
            let row = t * half_bins;
            let prev_row = (t - 1) * half_bins;
            for k in min_bin..=max_bin {
                let expected = (k as f32) * expected_adv_step;
                let dphi = wrap_phase(phases[row + k] - phases[prev_row + k] - expected);
                let bin_dev = dphi / expected_adv_step;
                inst_freq[row + k] = ((k as f32) + bin_dev).max(1.0) * bin_hz;
            }
        }
        // Copiar t=1 en t=0
        for k in min_bin..=max_bin {
            inst_freq[k] = inst_freq[half_bins + k];
        }

        for t in 1..n_frames {
            let row = t * half_bins;
            let prev_row = (t - 1) * half_bins;
            for k in min_bin..=max_bin {
                let f_curr = inst_freq[row + k].max(20.0);
                let f_prev = inst_freq[prev_row + k].max(20.0);
                let cents = 1200.0 * (f_curr / f_prev).log2().abs();
                inst_cents_drift[row + k] = cents;
            }
        }
    }

    // 3. Construcción de máscara espectral combinada e inversión STFT (Overlap-Add exacto)
    let mut out = vec![0.0f32; mono.len()];
    let mut norm_win = vec![0.0f32; mono.len()];

    for t in 0..n_frames {
        let row = t * half_bins;
        buf_re.fill(0.0);
        buf_im.fill(0.0);

        for k in min_bin..=max_bin {
            let h2 = h_spec[row + k] * h_spec[row + k];
            let p2 = p_spec[row + k] * p_spec[row + k];
            // Máscara de Wiener armónica (elimina caja y guacharaca)
            let mut mask = h2 / (h2 + 1.25 * p2 + 1e-12);

            if mode == AccordionIsolationMode::FullMixVocalSuppression {
                let freq = (k as f32) * bin_hz;
                // Estabilidad de lengüeta libre: deriva < 14 cents conserva ganancia; vibrato/glissando vocal (> 22 cents) se atenúa
                let drift = inst_cents_drift[row + k];
                let reed_stability = if drift <= 14.0 {
                    1.0
                } else if drift >= 38.0 {
                    0.18
                } else {
                    1.0 - 0.82 * ((drift - 14.0) / 24.0)
                };

                // Verificar si el parcial tiene soporte de 2º armónico estable (típico de lengüeta de acordeón)
                let k2 = k * 2;
                let harmonic_lock = if k2 <= max_bin
                    && inst_cents_drift[row + k2] <= 16.0
                    && h_spec[row + k2] > h_spec[row + k] * 0.18
                {
                    1.15f32
                } else {
                    1.0f32
                };

                let mut vocal_mask = (reed_stability * harmonic_lock).clamp(0.15, 1.0);

                // Si es estéreo y cae en la zona formántica central de la voz (230–2600 Hz) sin bloqueo de lengüeta, atenuar centro
                if has_stereo && (230.0..=2600.0).contains(&freq) {
                    let coh = center_coherence[row + k];
                    if coh > 0.88 && reed_stability < 0.85 {
                        let pan_att = 1.0 - 0.72 * ((coh - 0.88) / 0.12).clamp(0.0, 1.0);
                        vocal_mask *= pan_att;
                    }
                }

                mask *= vocal_mask;
            }

            buf_re[k] = stft_re[row + k] * mask;
            buf_im[k] = stft_im[row + k] * mask;
            // Simetría hermítica para señal real
            if k > 0 && k < win_size / 2 {
                buf_re[win_size - k] = buf_re[k];
                buf_im[win_size - k] = -buf_im[k];
            }
        }

        ifft_radix2(&mut buf_re, &mut buf_im);

        let offset = t * hop;
        for i in 0..win_size {
            let w = hann[i];
            out[offset + i] += buf_re[i] * w;
            norm_win[offset + i] += w * w;
        }
    }

    for i in 0..mono.len() {
        if norm_win[i] > 1e-6 {
            out[i] /= norm_win[i];
        }
    }

    out
}
