/// Detector de tempo (BPM) mediante envolvente de ataque con compresión logarítmica,
/// autocorrelación normalizada y ventana perceptual gaussiana (evita errores de mitad/doble tiempo).
pub fn detect_bpm(channel_data: &[f32], sample_rate: f32) -> i32 {
    if !sample_rate.is_finite() || sample_rate <= 0.0 {
        return 120;
    }

    let sub_rate = 200usize;
    let hop = (sample_rate as usize) / sub_rate;
    if hop == 0 {
        return 120;
    }

    let num_sub_samples = channel_data.len() / hop;
    if num_sub_samples < 80 {
        return 120;
    }

    // 1. Envolvente de energía comprimida logarítmicamente
    let mut log_energy = Vec::with_capacity(num_sub_samples);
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
        log_energy.push((1.0 + 40.0 * rms).ln());
    }

    // 2. Función de detección de ataques (rectificación de media onda con media local sustraída)
    let mut raw_onset = vec![0.0f32; num_sub_samples];
    for i in 1..num_sub_samples {
        let diff = log_energy[i] - log_energy[i - 1];
        if diff > 0.0 {
            raw_onset[i] = diff;
        }
    }

    // Restar media móvil corta (~0.2s = 40 muestras a 200 Hz) para resaltar pulsos rítmicos reales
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
        return 120;
    }

    let min_bpm = 55usize;
    let max_bpm = 205usize;
    let min_lag = (sub_rate * 60) / max_bpm;
    let max_lag = (sub_rate * 60) / min_bpm;

    let search_len = num_sub_samples.saturating_sub(max_lag);
    if search_len < 20 {
        return 120;
    }
    let max_search_lag = max_lag.min(num_sub_samples.saturating_sub(1));

    let mut acf = vec![0.0f32; max_search_lag + 1];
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

    // 3. Evaluación combinando armónicos de lag (lag y 2*lag) + prior perceptual log-gaussiano en 115 BPM
    let mut best_score = -1.0f32;
    let mut best_lag = (sub_rate * 60) / 120;

    for lag in min_lag..=max_search_lag {
        let bpm_cand = ((sub_rate * 60) as f32) / (lag as f32);
        // Prior perceptual suave centrado en 115 BPM (típico paseo/merengue vallenato 85–160 BPM)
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

    let raw_bpm = ((sub_rate * 60) as f32) / (best_lag as f32);
    let mut final_bpm = raw_bpm.round() as i32;
    if final_bpm < 65 {
        final_bpm *= 2;
    } else if final_bpm > 190 {
        final_bpm /= 2;
    }
    final_bpm.clamp(60, 200)
}
