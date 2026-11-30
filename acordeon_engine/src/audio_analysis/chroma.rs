use std::f32::consts::PI;

use super::fft::{fft_radix2, generate_hann_window};

/// Pico espectral detectado con interpolación parabólica sub-bin.
#[derive(Clone, Copy, Debug)]
struct SpectralPeak {
    freq: f32,
    amp: f32,
}

/// Resultado del análisis cromático multirresolución sobre toda la pista.
pub struct ExtractedChromagrams {
    pub combined: Vec<[f32; 12]>,
    pub bass: Vec<[f32; 12]>,
    pub harmony: Vec<[f32; 12]>,
    /// `true` cuando el frame contiene energía armónica tonal suficiente (no es silencio ni pura percusión).
    pub active_mask: Vec<bool>,
    pub global_chroma_sum: [f32; 12],
}

/// Diseña un filtro FIR pasa-bajos simétrico (ventana Hamming) y diezma la señal por `factor`.
/// Elimina el aliasing antes de ejecutar la FFT de alta resolución para bajos (45–260 Hz).
pub fn decimate_lowpass(samples: &[f32], sample_rate: f32, factor: usize, cutoff_hz: f32) -> Vec<f32> {
    if factor <= 1 || samples.is_empty() {
        return samples.to_vec();
    }

    let num_taps = 33usize; // Impar, retardo entero = 16 muestras
    let half = num_taps / 2;
    let fc = (cutoff_hz / sample_rate).clamp(0.005, 0.45 / (factor as f32));

    let mut taps = [0.0f32; 33];
    let mut sum = 0.0f32;
    for n in 0..num_taps {
        let m = (n as isize) - (half as isize);
        let sinc = if m == 0 {
            2.0 * fc
        } else {
            let x = 2.0 * PI * fc * (m as f32);
            x.sin() / (PI * (m as f32))
        };
        // Ventana de Hamming
        let win = 0.54 - 0.46 * (2.0 * PI * (n as f32) / ((num_taps - 1) as f32)).cos();
        let h = sinc * win;
        taps[n] = h;
        sum += h;
    }
    for t in &mut taps {
        *t /= sum.max(1e-9);
    }

    let out_len = samples.len() / factor;
    let mut out = Vec::with_capacity(out_len);
    let len_isize = samples.len() as isize;

    for out_idx in 0..out_len {
        let center = (out_idx * factor) as isize;
        let mut acc = 0.0f32;
        for (k, &h) in taps.iter().enumerate() {
            let src_idx = center + (k as isize) - (half as isize);
            if src_idx >= 0 && src_idx < len_isize {
                acc += samples[src_idx as usize] * h;
            }
        }
        out.push(acc);
    }

    out
}

/// Extrae picos espectrales prominentes con blanqueo espectral local (rechazo de caja/guacharaca)
/// e interpolación parabólica de frecuencia y magnitud.
fn extract_prominent_peaks(
    real: &[f32],
    imag: &[f32],
    sample_rate: f32,
    min_freq: f32,
    max_freq: f32,
    local_half_win: usize,
    prominence_ratio: f32,
) -> Vec<SpectralPeak> {
    let fft_size = real.len();
    let half_size = fft_size / 2;
    if half_size < 4 {
        return Vec::new();
    }

    let bin_hz = sample_rate / (fft_size as f32);
    let min_bin = ((min_freq / bin_hz).floor() as usize).max(2);
    let max_bin = ((max_freq / bin_hz).ceil() as usize).min(half_size - 2);
    if min_bin >= max_bin {
        return Vec::new();
    }

    // Calcular espectro de magnitud en el rango útil (+ margen para ventana local)
    let margin_start = min_bin.saturating_sub(local_half_win + 1);
    let margin_end = (max_bin + local_half_win + 2).min(half_size);

    let mut mags = vec![0.0f32; margin_end];
    for k in margin_start..margin_end {
        mags[k] = (real[k] * real[k] + imag[k] * imag[k]).sqrt();
    }

    // Sumas prefijas para media local O(1) (blanqueo espectral contra percusión de banda ancha)
    let mut prefix = vec![0.0f32; margin_end + 1];
    for k in margin_start..margin_end {
        prefix[k + 1] = prefix[k] + mags[k];
    }

    let mut peaks = Vec::new();
    for k in min_bin..=max_bin {
        let m0 = mags[k];
        if m0 <= 1e-6 || m0 <= mags[k - 1] || m0 < mags[k + 1] {
            continue;
        }

        let w_start = k.saturating_sub(local_half_win).max(margin_start);
        let w_end = (k + local_half_win + 1).min(margin_end);
        let count = (w_end - w_start).max(1) as f32;
        let local_mean = (prefix[w_end] - prefix[w_start]) / count;

        if m0 <= local_mean * prominence_ratio {
            continue;
        }

        // Interpolación parabólica sobre magnitudes (precisión sub-bin < 10 cents)
        let m_left = mags[k - 1];
        let m_right = mags[k + 1];
        let denom = m_left - 2.0 * m0 + m_right;
        let delta = if denom.abs() > 1e-9 {
            (0.5 * (m_left - m_right) / denom).clamp(-0.5, 0.5)
        } else {
            0.0
        };

        let interp_freq = ((k as f32) + delta) * bin_hz;
        if interp_freq < min_freq || interp_freq > max_freq {
            continue;
        }

        let interp_mag = (m0 - 0.25 * (m_left - m_right) * delta - local_mean).max(0.0);
        if interp_mag > 1e-6 {
            peaks.push(SpectralPeak {
                freq: interp_freq,
                amp: interp_mag,
            });
        }
    }

    peaks
}

/// Atenúa sobretonos no-octava (3f, 5f, 6f, 7f) generados por lengüetas libres de acordeón y cuerdas,
/// evitando que el 5º armónico convierta acordes menores en mayores o el 7º armónico cree falsos V7.
fn suppress_harmonic_overtones(peaks: &mut [SpectralPeak]) {
    const HARMONICS: [(f32, f32); 4] = [
        (3.0, 0.36), // Quinta justa (+19 st)
        (5.0, 0.30), // Tercera mayor (+28 st)
        (6.0, 0.20), // Quinta (+31 st)
        (7.0, 0.24), // Séptima armónica (~+33.7 st)
    ];

    let n = peaks.len();
    for i in 0..n {
        let f0 = peaks[i].freq;
        let a0 = peaks[i].amp;
        if a0 <= 1e-6 {
            continue;
        }

        for &(mult, alpha) in &HARMONICS {
            let target_f = f0 * mult;
            // Tolerancia de ±2.2% (~38 cents, cubre inarmonicidad y séptima natural 7f)
            let tol = target_f * 0.022;
            for j in (i + 1)..n {
                let df = (peaks[j].freq - target_f).abs();
                if df <= tol {
                    peaks[j].amp = (peaks[j].amp - alpha * a0).max(0.0);
                } else if peaks[j].freq > target_f + tol {
                    break;
                }
            }
        }
    }
}

/// Proyecta picos espectrales en un vector HPCP de 12 clases de altura con compresión logarítmica
/// y asignación suave gaussiana en cents (evita saltos de cuantización en bordes de semitono).
fn accumulate_hpcp(peaks: &[SpectralPeak], log_gamma: f32, freq_decay_ref: Option<f32>) -> [f32; 12] {
    let mut chroma = [0.0f32; 12];

    for peak in peaks {
        if peak.amp <= 1e-6 {
            continue;
        }

        // Compresión logarítmica invariante tras normalización de pista
        let mut compressed = (1.0 + log_gamma * peak.amp).ln();

        // Suave decaimiento espectral hacia agudos para evitar que notas melódicas aisladas dominen sobre el acorde
        if let Some(ref_hz) = freq_decay_ref {
            if peak.freq > ref_hz {
                compressed *= (ref_hz / peak.freq).powf(0.35);
            }
        }

        let midi = 12.0 * (peak.freq / 440.0).log2() + 69.0;
        let center_midi = midi.round() as i32;

        // Evaluar el semitono central y sus dos vecinos inmediatos con campana gaussiana (sigma = 0.28 st)
        for offset in -1..=1 {
            let m = center_midi + offset;
            let dist = (midi - (m as f32)).abs();
            if dist < 0.75 {
                let weight = (-0.5 * (dist / 0.28).powi(2)).exp();
                let pc = m.rem_euclid(12) as usize;
                chroma[pc] += compressed * weight;
            }
        }
    }

    chroma
}

/// Refuerza fundamentales de bajo (45–240 Hz) cuando su 2º armónico (2f) también está presente,
/// mitigando grabaciones donde el bajo fundamental está atenuado respecto a su primera octava.
fn reinforce_bass_fundamentals(bass_peaks: &mut [SpectralPeak], harm_peaks: &[SpectralPeak]) {
    let n = bass_peaks.len();
    for i in 0..n {
        let f0 = bass_peaks[i].freq;
        let target_2f = 2.0 * f0;
        let tol = target_2f * 0.02;

        let mut octave_amp = 0.0f32;
        for j in (i + 1)..n {
            if (bass_peaks[j].freq - target_2f).abs() <= tol {
                octave_amp += bass_peaks[j].amp;
            }
        }
        for hp in harm_peaks {
            if (hp.freq - target_2f).abs() <= tol {
                octave_amp += hp.amp;
            } else if hp.freq > target_2f + tol {
                break;
            }
        }

        if octave_amp > 0.0 {
            bass_peaks[i].amp += 0.25 * octave_amp;
        }
    }
}

/// Normaliza un vector cromático de 12 elementos con norma L2; retorna la norma previa.
fn normalize_l2(v: &mut [f32; 12]) -> f32 {
    let norm = v.iter().map(|x| x * x).sum::<f32>().sqrt();
    if norm > 1e-6 {
        for x in v.iter_mut() {
            *x /= norm;
        }
    } else {
        *v = [0.0; 12];
    }
    norm
}

/// Filtro temporal de mediana (ventana de `radius * 2 + 1` frames) por cada clase de altura.
/// Suprime adornos rápidos y golpes percusivos residuales preservando bordes exactos de cambio de acorde.
fn median_smooth_chromagram(frames: &[[f32; 12]], active_mask: &[bool], radius: usize) -> Vec<[f32; 12]> {
    let len = frames.len();
    if len == 0 || radius == 0 {
        return frames.to_vec();
    }

    let mut out = vec![[0.0f32; 12]; len];
    let mut buf = Vec::with_capacity(2 * radius + 1);

    for i in 0..len {
        if !active_mask[i] {
            continue;
        }
        let start = i.saturating_sub(radius);
        let end = (i + radius + 1).min(len);

        for p in 0..12 {
            buf.clear();
            for j in start..end {
                if active_mask[j] {
                    buf.push(frames[j][p]);
                }
            }
            if buf.is_empty() {
                out[i][p] = frames[i][p];
            } else {
                buf.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
                out[i][p] = buf[buf.len() / 2];
            }
        }
        let _ = normalize_l2(&mut out[i]);
    }

    out
}

/// Pipeline completo de extracción cromática multirresolución + HPCP sobre muestras PCM mono.
pub fn extract_multires_chromagrams(
    raw_samples: &[f32],
    sample_rate: f32,
    window_size: usize,
    hop_size: usize,
) -> ExtractedChromagrams {
    let total_frames = if raw_samples.len() >= window_size {
        ((raw_samples.len() - window_size) / hop_size).max(1)
    } else {
        0
    };

    if total_frames == 0 {
        return ExtractedChromagrams {
            combined: Vec::new(),
            bass: Vec::new(),
            harmony: Vec::new(),
            active_mask: Vec::new(),
            global_chroma_sum: [0.0; 12],
        };
    }

    // 1. Normalización de ganancia global para que la compresión logarítmica sea invariante al volumen,
    //    conservando `peak_abs` para detectar pistas completamente silenciosas.
    let mut peak_abs = 0.0f32;
    for &s in raw_samples {
        if s.is_finite() {
            let a = s.abs();
            if a > peak_abs {
                peak_abs = a;
            }
        }
    }

    // Si toda la pista es silencio digital (< -72 dBFS), devolver máscara inactiva (N.C.)
    if peak_abs < 2.5e-4 {
        return ExtractedChromagrams {
            combined: vec![[0.0; 12]; total_frames],
            bass: vec![[0.0; 12]; total_frames],
            harmony: vec![[0.0; 12]; total_frames],
            active_mask: vec![false; total_frames],
            global_chroma_sum: [0.0; 12],
        };
    }

    let inv_peak = 1.0 / peak_abs;
    let norm_samples: Vec<f32> = raw_samples
        .iter()
        .map(|&s| if s.is_finite() { s * inv_peak } else { 0.0 })
        .collect();

    // 2. Señal diezmada pasa-bajos para obtener resolución de ~2.69 Hz en la banda de bajos (45–260 Hz)
    let dec_factor = if sample_rate >= 32000.0 {
        4usize
    } else if sample_rate >= 16000.0 {
        2usize
    } else {
        1usize
    };
    let bass_sr = sample_rate / (dec_factor as f32);
    let bass_signal = decimate_lowpass(&norm_samples, sample_rate, dec_factor, 310.0);

    let hann = generate_hann_window(window_size);
    let bass_fft_size = 4096usize;
    let bass_hann = if bass_fft_size == window_size {
        hann.clone()
    } else {
        generate_hann_window(bass_fft_size)
    };

    let mut harm_real = vec![0.0f32; window_size];
    let mut harm_imag = vec![0.0f32; window_size];
    let mut bass_real = vec![0.0f32; bass_fft_size];
    let mut bass_imag = vec![0.0f32; bass_fft_size];

    let mut raw_bass = Vec::with_capacity(total_frames);
    let mut raw_harm = Vec::with_capacity(total_frames);
    let mut frame_rms = Vec::with_capacity(total_frames);
    let mut has_tonal_peaks = Vec::with_capacity(total_frames);

    let bass_half = (bass_fft_size / 2) as isize;
    let bass_sig_len = bass_signal.len() as isize;

    for frame in 0..total_frames {
        let offset = frame * hop_size;

        // Energía RMS del frame y enventanado para la FFT armónica (240–2600 Hz)
        let mut sum_sq = 0.0f32;
        for i in 0..window_size {
            let s = norm_samples[offset + i];
            sum_sq += s * s;
            harm_real[i] = s * hann[i];
            harm_imag[i] = 0.0;
        }
        let rms = (sum_sq / (window_size as f32)).sqrt();
        frame_rms.push(rms);

        fft_radix2(&mut harm_real, &mut harm_imag);

        // Enventanado centrado en el mismo instante temporal sobre la señal diezmada de bajos
        let center_sample = offset + window_size / 2;
        let bass_center = (center_sample / dec_factor) as isize;
        for i in 0..bass_fft_size {
            let idx = bass_center - bass_half + (i as isize);
            let s = if idx >= 0 && idx < bass_sig_len {
                bass_signal[idx as usize]
            } else {
                0.0
            };
            bass_real[i] = s * bass_hann[i];
            bass_imag[i] = 0.0;
        }

        fft_radix2(&mut bass_real, &mut bass_imag);

        // Extracción de picos con rechazo de percusión (blanqueo local)
        let mut bass_peaks = extract_prominent_peaks(
            &bass_real,
            &bass_imag,
            bass_sr,
            45.0,
            260.0,
            6,
            1.35,
        );
        let mut harm_peaks = extract_prominent_peaks(
            &harm_real,
            &harm_imag,
            sample_rate,
            220.0,
            2600.0,
            8,
            1.40,
        );

        // Refuerzo de fundamental de bajo por octava y supresión de armónicos de lengüeta (HPCP)
        reinforce_bass_fundamentals(&mut bass_peaks, &harm_peaks);
        suppress_harmonic_overtones(&mut bass_peaks);
        suppress_harmonic_overtones(&mut harm_peaks);

        let mut b_chroma = accumulate_hpcp(&bass_peaks, 12.0, None);
        let mut h_chroma = accumulate_hpcp(&harm_peaks, 16.0, Some(520.0));

        let b_norm = normalize_l2(&mut b_chroma);
        let h_norm = normalize_l2(&mut h_chroma);

        has_tonal_peaks.push(b_norm > 1e-4 || h_norm > 1e-4);
        raw_bass.push(b_chroma);
        raw_harm.push(h_chroma);
    }

    // 3. Puerta adaptativa de silencio / ruido percusivo (percentil 90 de RMS de la pista)
    let mut sorted_rms = frame_rms.clone();
    sorted_rms.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    let p90_rms = sorted_rms[(sorted_rms.len() * 9 / 10).min(sorted_rms.len() - 1)];
    let rms_gate = (p90_rms * 0.025).max(1e-4); // ~ -32 dB respecto al nivel activo de la canción

    let active_mask: Vec<bool> = (0..total_frames)
        .map(|i| frame_rms[i] >= rms_gate && has_tonal_peaks[i])
        .collect();

    // 4. Suavizado temporal de mediana (5 frames = radio 2, ~232 ms a 44.1 kHz)
    let smooth_bass = median_smooth_chromagram(&raw_bass, &active_mask, 2);
    let smooth_harm = median_smooth_chromagram(&raw_harm, &active_mask, 2);

    let mut combined = Vec::with_capacity(total_frames);
    let mut global_chroma_sum = [0.0f32; 12];

    for i in 0..total_frames {
        if !active_mask[i] {
            combined.push([0.0; 12]);
            continue;
        }
        let mut comb = [0.0f32; 12];
        // Ponderar cada frame en la suma global por la raíz de su RMS para que pasajes débiles no sesguen la tonalidad
        let energy_w = frame_rms[i].sqrt();
        for p in 0..12 {
            comb[p] = 0.35 * smooth_bass[i][p] + 0.65 * smooth_harm[i][p];
        }
        let _ = normalize_l2(&mut comb);
        for p in 0..12 {
            global_chroma_sum[p] += comb[p] * energy_w;
        }
        combined.push(comb);
    }

    ExtractedChromagrams {
        combined,
        bass: smooth_bass,
        harmony: smooth_harm,
        active_mask,
        global_chroma_sum,
    }
}

/// Compatibilidad retroactiva para constructores unitarios directos.
pub struct ChromaFilterbank {
    fft_size: usize,
    sample_rate: f32,
}

impl ChromaFilterbank {
    pub fn new(fft_size: usize, sample_rate: f32) -> Self {
        Self { fft_size, sample_rate }
    }

    pub fn process_frame(
        &self,
        real: &[f32],
        imag: &[f32],
        out_bass: &mut [f32; 12],
        out_harm: &mut [f32; 12],
        out_combined: &mut [f32; 12],
    ) {
        debug_assert_eq!(real.len(), self.fft_size);
        let mut bass_peaks = extract_prominent_peaks(real, imag, self.sample_rate, 45.0, 260.0, 4, 1.25);
        let mut harm_peaks = extract_prominent_peaks(real, imag, self.sample_rate, 220.0, 2600.0, 8, 1.35);
        reinforce_bass_fundamentals(&mut bass_peaks, &harm_peaks);
        suppress_harmonic_overtones(&mut bass_peaks);
        suppress_harmonic_overtones(&mut harm_peaks);

        *out_bass = accumulate_hpcp(&bass_peaks, 12.0, None);
        *out_harm = accumulate_hpcp(&harm_peaks, 16.0, Some(520.0));
        let _ = normalize_l2(out_bass);
        let _ = normalize_l2(out_harm);

        for p in 0..12 {
            out_combined[p] = 0.35 * out_bass[p] + 0.65 * out_harm[p];
        }
        let _ = normalize_l2(out_combined);
    }
}
