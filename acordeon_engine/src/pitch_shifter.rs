//! Pitch-Shifter DSP de alta calidad en Rust puro:
//! **WSOLA (Waveform Similarity Overlap-Add)** + **Resampling Cúbico Hermite**.
//!
//! - Cambia el tono en semitonos (`[-12, +12]`) preservando exactamente la duración
//!   original (`output.len() == input.len()`), manteniendo intactos el BPM y `beat_times`.
//! - Alinea cada grano mediante máxima correlación cruzada para eliminar el efecto metálico
//!   (*phasiness* / *comb filtering*) del granular ingenuo.

/// Aplica un cambio de tono de `semitones` semitonos a `input`, preservando la duración exacta.
pub fn pitch_shift_wsola(input: &[f32], semitones: i32) -> Vec<f32> {
    let clamped = semitones.clamp(-12, 12);
    if clamped == 0 || input.len() < 512 {
        return input.to_vec();
    }

    let factor = 2.0_f64.powf((clamped as f64) / 12.0);
    let stretched = wsola_time_stretch(input, factor);
    resample_cubic_hermite(&stretched, input.len())
}

/// Time-stretching WSOLA: cambia la duración por `stretch_factor` sin alterar el tono.
fn wsola_time_stretch(input: &[f32], stretch_factor: f64) -> Vec<f32> {
    let in_len = input.len();
    let out_len = ((in_len as f64) * stretch_factor).round().max(512.0) as usize;

    let win_size: usize = if in_len >= 4096 { 2048 } else { 512 };
    let syn_hop = win_size / 2;
    let ana_hop = (syn_hop as f64) / stretch_factor;
    let max_seek: isize = (syn_hop / 4).min(256) as isize;
    let corr_len = syn_hop;

    // Ventana Hann (con 50% de solapamiento, la suma de ventanas es exactamente 1.0)
    let mut hann = Vec::with_capacity(win_size);
    for i in 0..win_size {
        let w = 0.5 * (1.0 - (2.0 * std::f32::consts::PI * (i as f32) / (win_size as f32)).cos());
        hann.push(w);
    }

    let mut output = vec![0.0f32; out_len + win_size];
    let mut weight_sum = vec![0.0f32; out_len + win_size];

    let mut prev_in_pos: usize = 0;
    let mut out_pos: usize = 0;
    let mut frame_idx: usize = 0;

    while out_pos < out_len {
        let nom_in = ((frame_idx as f64) * ana_hop).round() as isize;

        let best_in: usize = if frame_idx == 0 {
            0
        } else {
            // Referencia: continuación natural del grano anterior en el audio original
            let ref_pos = (prev_in_pos + syn_hop).min(in_len.saturating_sub(corr_len));
            let min_cand = (nom_in - max_seek).max(0) as usize;
            let max_cand = ((nom_in + max_seek).max(0) as usize)
                .min(in_len.saturating_sub(win_size));

            if min_cand >= max_cand {
                min_cand.min(in_len.saturating_sub(win_size))
            } else {
                // Búsqueda gruesa (paso 4) + refinamiento local (±3) para máxima velocidad
                let mut best_pos = nom_in.clamp(min_cand as isize, max_cand as isize) as usize;
                let mut best_corr = f32::NEG_INFINITY;

                let mut cand = min_cand;
                while cand <= max_cand {
                    let c = cross_correlation(input, ref_pos, cand, corr_len);
                    if c > best_corr {
                        best_corr = c;
                        best_pos = cand;
                    }
                    cand += 4;
                }

                let fine_lo = best_pos.saturating_sub(3).max(min_cand);
                let fine_hi = (best_pos + 3).min(max_cand);
                for fine_cand in fine_lo..=fine_hi {
                    let c = cross_correlation(input, ref_pos, fine_cand, corr_len);
                    if c > best_corr {
                        best_corr = c;
                        best_pos = fine_cand;
                    }
                }
                best_pos
            }
        };

        let copy_len = win_size.min(in_len.saturating_sub(best_in));
        for i in 0..copy_len {
            let w = hann[i];
            output[out_pos + i] += input[best_in + i] * w;
            weight_sum[out_pos + i] += w;
        }

        prev_in_pos = best_in;
        out_pos += syn_hop;
        frame_idx += 1;
    }

    output.truncate(out_len);
    for i in 0..out_len {
        let w = weight_sum[i];
        if w > 1e-4 {
            output[i] /= w;
        }
    }
    output
}

#[inline]
fn cross_correlation(buf: &[f32], ref_start: usize, cand_start: usize, len: usize) -> f32 {
    let max_len = len
        .min(buf.len().saturating_sub(ref_start))
        .min(buf.len().saturating_sub(cand_start));
    if max_len == 0 {
        return f32::NEG_INFINITY;
    }
    // Submuestreo x2 en la correlación: 2x más rápido sin pérdida perceptible de alineación de fase
    let mut dot = 0.0f32;
    let mut norm_c = 0.0f32;
    let mut i = 0usize;
    while i < max_len {
        let a = buf[ref_start + i];
        let b = buf[cand_start + i];
        dot += a * b;
        norm_c += b * b;
        i += 2;
    }
    dot / (norm_c.sqrt() + 1e-6)
}

/// Resampling cúbico Hermite (4 puntos) hacia `target_len` muestras exactas.
fn resample_cubic_hermite(input: &[f32], target_len: usize) -> Vec<f32> {
    let in_len = input.len();
    if in_len == 0 || target_len == 0 {
        return Vec::new();
    }
    if in_len == target_len {
        return input.to_vec();
    }

    let mut out = Vec::with_capacity(target_len);
    let max_in = (in_len - 1) as f64;
    let scale = max_in / ((target_len - 1).max(1) as f64);

    for i in 0..target_len {
        let pos = (i as f64) * scale;
        let idx = pos.floor() as isize;
        let t = (pos - (idx as f64)) as f32;

        let s = |k: isize| -> f32 {
            let clamped = k.clamp(0, (in_len - 1) as isize) as usize;
            input[clamped]
        };

        let y0 = s(idx - 1);
        let y1 = s(idx);
        let y2 = s(idx + 1);
        let y3 = s(idx + 2);

        let c0 = y1;
        let c1 = 0.5 * (y2 - y0);
        let c2 = y0 - 2.5 * y1 + 2.0 * y2 - 0.5 * y3;
        let c3 = 0.5 * (y3 - y0) + 1.5 * (y1 - y2);

        let val = ((c3 * t + c2) * t + c1) * t + c0;
        out.push(val.clamp(-1.0, 1.0));
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn estimate_freq_zero_crossings(samples: &[f32], sr: f32) -> f32 {
        // Ignorar bordes (primeros y últimos 10%)
        let start = samples.len() / 10;
        let end = samples.len() - start;
        let mut crossings = 0usize;
        for i in (start + 1)..end {
            if samples[i - 1] <= 0.0 && samples[i] > 0.0 {
                crossings += 1;
            }
        }
        let dur = ((end - start) as f32) / sr;
        (crossings as f32) / dur
    }

    #[test]
    fn test_wsola_pitch_shift_up_and_down_preserves_length_and_shifts_frequency() {
        let sr = 44100.0f32;
        let len = (sr * 1.0) as usize;
        let base_freq = 440.0f32;
        let sine: Vec<f32> = (0..len)
            .map(|i| (2.0 * std::f32::consts::PI * base_freq * (i as f32) / sr).sin() * 0.8)
            .collect();

        // +2 semitonos -> 493.88 Hz
        let up2 = pitch_shift_wsola(&sine, 2);
        assert_eq!(up2.len(), sine.len());
        let f_up2 = estimate_freq_zero_crossings(&up2, sr);
        assert!(
            (f_up2 - 493.88).abs() < 6.0,
            "Se esperaba ~493.88 Hz para +2 st, obtenido {f_up2:.2} Hz"
        );

        // -3 semitonos -> 369.99 Hz
        let down3 = pitch_shift_wsola(&sine, -3);
        assert_eq!(down3.len(), sine.len());
        let f_down3 = estimate_freq_zero_crossings(&down3, sr);
        assert!(
            (f_down3 - 369.99).abs() < 6.0,
            "Se esperaba ~369.99 Hz para -3 st, obtenido {f_down3:.2} Hz"
        );
    }
}
