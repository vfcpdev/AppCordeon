/// Resultado de seguimiento de tempo y fase de pulso.
#[derive(Debug, Clone, Copy)]
pub struct BeatGridEstimate {
    pub bpm_rounded: i32,
    pub bpm_exact: f32,
    pub first_beat_offset: f32,
}

/// Calcula simultáneamente el BPM exacto (con interpolación parabólica de lag) y el desplazamiento
/// del primer pulso fuerte (`first_beat_offset` en segundos) alineado a los ataques reales del audio.
pub fn detect_beat_grid(channel_data: &[f32], sample_rate: f32) -> BeatGridEstimate {
    let default_est = BeatGridEstimate {
        bpm_rounded: 120,
        bpm_exact: 120.0,
        first_beat_offset: 0.0,
    };

    if !sample_rate.is_finite() || sample_rate <= 0.0 {
        return default_est;
    }

    let sub_rate = 200usize;
    let hop = (sample_rate as usize) / sub_rate;
    if hop == 0 {
        return default_est;
    }

    let effective_sr = sample_rate / (hop as f32);
    let num_sub_samples = channel_data.len() / hop;
    if num_sub_samples < 80 {
        return default_est;
    }

    // 1. Envolvente de energía comprimida logarítmicamente + energía de primer sonido activo
    let mut log_energy = Vec::with_capacity(num_sub_samples);
    let mut max_rms = 0.0f32;
    for i in 0..num_sub_samples {
        let start = i * hop;
        let mut sum_sq = 0.0f32;
        for j in 0..hop {
            let s = channel_data[start + j];
            if s.is_finite() {
                sum_sq += s * s;
            }
        }
        let rms = (sum_sq / (hop as f32)).sqrt();
        if rms > max_rms {
            max_rms = rms;
        }
        log_energy.push((1.0 + 40.0 * rms).ln());
    }

    if max_rms <= 2.5e-4 {
        return default_est;
    }

    // 2. Función de detección de ataques (incluyendo el ataque inicial en i = 0 desde silencio digital)
    let mut raw_onset = vec![0.0f32; num_sub_samples];
    raw_onset[0] = log_energy[0];
    for i in 1..num_sub_samples {
        let diff = log_energy[i] - log_energy[i - 1];
        if diff > 0.0 {
            raw_onset[i] = diff;
        }
    }

    let local_win = 20usize;
    let mut onset = vec![0.0f32; num_sub_samples];
    let mut max_onset = 0.0f32;
    for i in 0..num_sub_samples {
        let a = i.saturating_sub(local_win);
        let b = (i + local_win + 1).min(num_sub_samples);
        let mean = raw_onset[a..b].iter().sum::<f32>() / ((b - a) as f32);
        let val = (raw_onset[i] - mean).max(0.0);
        onset[i] = val;
        if val > max_onset {
            max_onset = val;
        }
    }

    if max_onset <= 1e-6 {
        return default_est;
    }

    let min_bpm = 55usize;
    let max_bpm = 205usize;
    let min_lag = ((effective_sr * 60.0) / (max_bpm as f32)).round() as usize;
    let max_lag = ((effective_sr * 60.0) / (min_bpm as f32)).round() as usize;

    let search_len = num_sub_samples.saturating_sub(max_lag);
    if search_len < 20 {
        return default_est;
    }
    let max_search_lag = max_lag.min(num_sub_samples.saturating_sub(2));

    let mut acf = vec![0.0f32; max_search_lag + 2];
    for lag in min_lag..=max_search_lag {
        let reach = search_len.min(num_sub_samples - lag);
        if reach == 0 {
            continue;
        }
        let mut corr = 0.0f32;
        for i in 0..reach {
            corr += onset[i] * onset[i + lag];
        }
        acf[lag] = corr / (reach as f32);
    }

    // 3. Selección de lag óptimo con prior perceptual log-gaussiano en 115 BPM
    let mut best_score = -1.0f32;
    let mut best_lag = ((effective_sr * 60.0) / 120.0).round() as usize;

    for lag in min_lag..=max_search_lag {
        let bpm_cand = (effective_sr * 60.0) / (lag as f32);
        let log_ratio = (bpm_cand / 115.0).log2();
        let tempo_prior = (-0.5 * (log_ratio / 0.68).powi(2)).exp();

        let mut comb_corr = acf[lag];
        if lag * 2 <= max_search_lag {
            comb_corr += 0.45 * acf[lag * 2];
        }
        if lag / 2 >= min_lag && lag % 2 == 0 {
            comb_corr += 0.20 * acf[lag / 2];
        }

        let weighted = comb_corr * (0.65 + 0.35 * tempo_prior);
        if weighted > best_score {
            best_score = weighted;
            best_lag = lag;
        }
    }

    // Interpolación parabólica sobre `acf` alrededor de `best_lag` para precisión sub-muestra de BPM
    let refined_lag = if best_lag > min_lag && best_lag < max_search_lag {
        let y0 = acf[best_lag - 1];
        let y1 = acf[best_lag];
        let y2 = acf[best_lag + 1];
        let denom = y0 - 2.0 * y1 + y2;
        let delta = if denom.abs() > 1e-9 {
            (0.5 * (y0 - y2) / denom).clamp(-0.5, 0.5)
        } else {
            0.0
        };
        (best_lag as f32) + delta
    } else {
        best_lag as f32
    };

    let mut exact_bpm = (effective_sr * 60.0) / refined_lag.max(1.0);
    if exact_bpm < 65.0 {
        exact_bpm *= 2.0;
    } else if exact_bpm > 190.0 {
        exact_bpm *= 0.5;
    }
    exact_bpm = exact_bpm.clamp(60.0, 200.0);
    let bpm_rounded = exact_bpm.round() as i32;

    // Si `exact_bpm` está muy cerca de un entero (±0.25 BPM, pista grabada con metrónomo/click), anclarlo
    if (exact_bpm - (bpm_rounded as f32)).abs() <= 0.25 {
        exact_bpm = bpm_rounded as f32;
    }

    // 4. Estimación automática de fase de pulso (`first_beat_offset`):
    //    Detectar primero el inicio de audio activo (ignorar silencio inicial de la pista)
    let active_thresh = (1.0 + 40.0 * (max_rms * 0.06)).ln();
    let first_active_sub = log_energy
        .iter()
        .position(|&e| e >= active_thresh)
        .unwrap_or(0);

    let beat_period_sub = (effective_sr * 60.0) / exact_bpm;
    let period_steps = (beat_period_sub.round() as usize).max(4);

    let mut best_phase = 0usize;
    let mut best_phase_energy = -1.0f32;

    for phase in 0..period_steps {
        let mut sum = 0.0f32;
        let mut k = 0usize;
        loop {
            let idx = first_active_sub + phase + ((k as f32) * beat_period_sub).round() as usize;
            if idx >= num_sub_samples {
                break;
            }
            // Ventana pequeña ±1 sub-muestra (±5 ms) para tolerar micro-variación humana
            let mut local = onset[idx];
            if idx > 0 {
                local += 0.45 * onset[idx - 1];
            }
            if idx + 1 < num_sub_samples {
                local += 0.45 * onset[idx + 1];
            }
            sum += local;
            k += 1;
        }
        if sum > best_phase_energy {
            best_phase_energy = sum;
            best_phase = phase;
        }
    }

    // Si no hubo ataques claros (p. ej. pads continuos sin percusión), alinear al primer sonido activo
    let raw_offset_sec = if best_phase_energy > max_onset * 0.5 {
        ((first_active_sub + best_phase) as f32) / effective_sr
    } else {
        (first_active_sub as f32) / effective_sr
    };

    // Si el primer ataque está dentro de los primeros 45 ms del archivo, fijar 0.0 exacto
    let first_beat_offset = if raw_offset_sec < 0.045 {
        0.0
    } else {
        (raw_offset_sec * 1000.0).round() / 1000.0
    };

    BeatGridEstimate {
        bpm_rounded,
        bpm_exact: (exact_bpm * 100.0).round() / 100.0,
        first_beat_offset,
    }
}

/// Firma compatible retroactivamente que retorna el BPM redondeado.
pub fn detect_bpm(channel_data: &[f32], sample_rate: f32) -> i32 {
    detect_beat_grid(channel_data, sample_rate).bpm_rounded
}
