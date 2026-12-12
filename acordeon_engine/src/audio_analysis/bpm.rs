/// Resultado de seguimiento de tempo y fase de pulso.
#[derive(Debug, Clone, Copy)]
pub struct BeatGridEstimate {
    pub bpm_rounded: i32,
    pub bpm_exact: f32,
    pub first_beat_offset: f32,
}

/// Evalúa la energía total de ataques alineada a una rejilla perfecta de tempo `bpm`
/// y devuelve `(energia_normalizada, mejor_fase_sub_muestra)` con interpolación parabólica.
fn score_grid_and_phase(
    onset: &[f32],
    effective_sr: f32,
    first_active_sub: usize,
    bpm: f32,
) -> (f32, f32) {
    let n = onset.len();
    let beat_period_sub = (effective_sr * 60.0) / bpm.max(30.0);
    let period_steps = (beat_period_sub.round() as usize).clamp(4, 1000);

    let mut phase_energies = vec![0.0f32; period_steps];
    let mut best_phase = 0usize;
    let mut best_energy = -1.0f32;

    for phase in 0..period_steps {
        let mut sum = 0.0f32;
        let mut count = 0usize;
        let mut k = 0usize;
        loop {
            let idx = first_active_sub + phase + ((k as f32) * beat_period_sub).round() as usize;
            if idx >= n {
                break;
            }
            let mut local = onset[idx];
            if idx > 0 {
                local += 0.45 * onset[idx - 1];
            }
            if idx + 1 < n {
                local += 0.45 * onset[idx + 1];
            }
            sum += local;
            count += 1;
            k += 1;
        }
        let norm = if count > 0 { sum / (count as f32) } else { 0.0 };
        phase_energies[phase] = norm;
        if norm > best_energy {
            best_energy = norm;
            best_phase = phase;
        }
    }

    // Interpolación parabólica circular sobre `phase_energies` para precisión sub-milisegundo
    let prev_p = if best_phase == 0 {
        period_steps - 1
    } else {
        best_phase - 1
    };
    let next_p = if best_phase + 1 >= period_steps {
        0
    } else {
        best_phase + 1
    };
    let y0 = phase_energies[prev_p];
    let y1 = phase_energies[best_phase];
    let y2 = phase_energies[next_p];
    let denom = y0 - 2.0 * y1 + y2;
    let delta = if denom.abs() > 1e-9 {
        (0.5 * (y0 - y2) / denom).clamp(-0.5, 0.5)
    } else {
        0.0
    };
    let refined_phase = ((best_phase as f32) + delta).rem_euclid(beat_period_sub);
    (best_energy, refined_phase)
}

/// Calcula simultáneamente el BPM exacto (onset multi-banda grave/percusivo + autocorrelación +
/// refinamiento de rejilla a ±0.01 BPM) y el desplazamiento del primer pulso fuerte
/// (`first_beat_offset` en segundos) alineado al milisegundo con los ataques reales del audio.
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

    // 1. Separación rápida IIR de 1 polo en banda grave (< 220 Hz: bombo/bajo)
    //    y banda media-alta (> 220 Hz: caja/ataques), evitando que el fuelle sostenido enmascare el pulso.
    let rc_dt = (2.0 * std::f32::consts::PI * 220.0) / sample_rate;
    let lp_alpha = rc_dt / (1.0 + rc_dt);
    let mut lp_state = 0.0f32;

    let mut log_low = Vec::with_capacity(num_sub_samples);
    let mut log_high = Vec::with_capacity(num_sub_samples);
    let mut log_full = Vec::with_capacity(num_sub_samples);
    let mut max_rms = 0.0f32;

    for i in 0..num_sub_samples {
        let start = i * hop;
        let mut sum_low_sq = 0.0f32;
        let mut sum_high_sq = 0.0f32;
        let mut sum_full_sq = 0.0f32;
        for j in 0..hop {
            let s = channel_data[start + j];
            if s.is_finite() {
                lp_state += lp_alpha * (s - lp_state);
                let hi = s - lp_state;
                sum_low_sq += lp_state * lp_state;
                sum_high_sq += hi * hi;
                sum_full_sq += s * s;
            }
        }
        let inv_hop = 1.0 / (hop as f32);
        let rms_low = (sum_low_sq * inv_hop).sqrt();
        let rms_high = (sum_high_sq * inv_hop).sqrt();
        let rms_full = (sum_full_sq * inv_hop).sqrt();
        if rms_full > max_rms {
            max_rms = rms_full;
        }
        log_low.push((1.0 + 50.0 * rms_low).ln());
        log_high.push((1.0 + 40.0 * rms_high).ln());
        log_full.push((1.0 + 40.0 * rms_full).ln());
    }

    if max_rms <= 2.5e-4 {
        return default_est;
    }

    // 2. Función de detección de ataques (onset strength) por banda + combinación ponderada
    let build_band_onset = |env: &[f32]| -> Vec<f32> {
        let n = env.len();
        let mut raw = vec![0.0f32; n];
        raw[0] = env[0];
        for i in 1..n {
            let diff = env[i] - env[i - 1];
            if diff > 0.0 {
                raw[i] = diff;
            }
        }
        let local_win = 20usize;
        let mut out = vec![0.0f32; n];
        let mut peak = 0.0f32;
        for i in 0..n {
            let a = i.saturating_sub(local_win);
            let b = (i + local_win + 1).min(n);
            let mean = raw[a..b].iter().sum::<f32>() / ((b - a) as f32);
            let val = (raw[i] - mean).max(0.0);
            out[i] = val;
            if val > peak {
                peak = val;
            }
        }
        if peak > 1e-6 {
            for v in &mut out {
                *v /= peak;
            }
        }
        out
    };

    let low_onset = build_band_onset(&log_low);
    let high_onset = build_band_onset(&log_high);
    let mut onset = vec![0.0f32; num_sub_samples];
    let mut max_onset = 0.0f32;
    for i in 0..num_sub_samples {
        let v = 0.65 * low_onset[i] + 0.35 * high_onset[i];
        onset[i] = v;
        if v > max_onset {
            max_onset = v;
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

    // 3. Selección de lag óptimo con comb scoring armónico + prior perceptual log-gaussiano en 115 BPM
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
        if lag * 3 <= max_search_lag {
            comb_corr += 0.20 * acf[lag * 3];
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

    // Interpolación parabólica sobre `acf` alrededor de `best_lag`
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

    let mut base_bpm = (effective_sr * 60.0) / refined_lag.max(1.0);
    if base_bpm < 65.0 {
        base_bpm *= 2.0;
    } else if base_bpm > 190.0 {
        base_bpm *= 0.5;
    }
    base_bpm = base_bpm.clamp(60.0, 200.0);

    // 4. Detectar inicio de audio activo (ignorar silencio inicial)
    let active_thresh = (1.0 + 40.0 * (max_rms * 0.06)).ln();
    let first_active_sub = log_full
        .iter()
        .position(|&e| e >= active_thresh)
        .unwrap_or(0);

    // 5. Refinamiento fino de `exact_bpm` y `first_beat_offset` maximizando la energía de ataques
    //    sobre toda la pista: etapa 1 (±1.5 BPM, paso 0.05) + etapa 2 (±0.08 BPM, paso 0.01).
    let mut best_bpm = base_bpm;
    let (mut best_grid_score, mut best_phase_sub) =
        score_grid_and_phase(&onset, effective_sr, first_active_sub, base_bpm);

    for step_i in -30..=30 {
        let cand = (base_bpm + (step_i as f32) * 0.05).clamp(60.0, 200.0);
        let (sc, ph) = score_grid_and_phase(&onset, effective_sr, first_active_sub, cand);
        if sc > best_grid_score {
            best_grid_score = sc;
            best_bpm = cand;
            best_phase_sub = ph;
        }
    }

    let coarse_bpm = best_bpm;
    for step_i in -8..=8 {
        let cand = (coarse_bpm + (step_i as f32) * 0.01).clamp(60.0, 200.0);
        let (sc, ph) = score_grid_and_phase(&onset, effective_sr, first_active_sub, cand);
        if sc > best_grid_score {
            best_grid_score = sc;
            best_bpm = cand;
            best_phase_sub = ph;
        }
    }

    let mut exact_bpm = best_bpm.clamp(60.0, 200.0);
    let bpm_rounded = exact_bpm.round() as i32;

    // Anclar a entero solo si la diferencia es despreciable (±0.06 BPM) para evitar deriva en pistas reales
    if (exact_bpm - (bpm_rounded as f32)).abs() <= 0.06 {
        exact_bpm = bpm_rounded as f32;
        let (_, ph) = score_grid_and_phase(&onset, effective_sr, first_active_sub, exact_bpm);
        best_phase_sub = ph;
    }

    let raw_offset_sec = if best_grid_score > max_onset * 0.05 {
        ((first_active_sub as f32) + best_phase_sub) / effective_sr
    } else {
        (first_active_sub as f32) / effective_sr
    };

    // Fijar 0.0 solo si el ataque está a < 12 ms del inicio digital
    let first_beat_offset = if raw_offset_sec < 0.012 {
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

/// Rastrea los tiempos exactos de cada pulso individual (`beat_times` en segundos) mediante
/// programación dinámica (Ellis DP Beat Tracking) sobre la envolvente multi-banda de ataques,
/// permitiendo seguir variaciones dinámicas de tempo y pulsos irregulares en vivo.
pub fn detect_dynamic_beat_times(
    channel_data: &[f32],
    sample_rate: f32,
    grid: BeatGridEstimate,
) -> Vec<f64> {
    if !sample_rate.is_finite() || sample_rate <= 0.0 || grid.bpm_exact <= 20.0 {
        return Vec::new();
    }
    let sub_rate = 200usize;
    let hop = (sample_rate as usize) / sub_rate;
    if hop == 0 {
        return Vec::new();
    }
    let effective_sr = sample_rate / (hop as f32);
    let num_sub = channel_data.len() / hop;
    if num_sub < 80 {
        return Vec::new();
    }

    // Envolvente multi-banda grave (< 220 Hz) + media-alta
    let rc_dt = (2.0 * std::f32::consts::PI * 220.0) / sample_rate;
    let lp_alpha = rc_dt / (1.0 + rc_dt);
    let mut lp_state = 0.0f32;
    let mut log_low = Vec::with_capacity(num_sub);
    let mut log_high = Vec::with_capacity(num_sub);
    for i in 0..num_sub {
        let start = i * hop;
        let mut s_lo = 0.0f32;
        let mut s_hi = 0.0f32;
        for j in 0..hop {
            let s = channel_data[start + j];
            if s.is_finite() {
                lp_state += lp_alpha * (s - lp_state);
                let hi = s - lp_state;
                s_lo += lp_state * lp_state;
                s_hi += hi * hi;
            }
        }
        let inv = 1.0 / (hop as f32);
        log_low.push((1.0 + 50.0 * (s_lo * inv).sqrt()).ln());
        log_high.push((1.0 + 40.0 * (s_hi * inv).sqrt()).ln());
    }

    let build_onset = |env: &[f32]| -> Vec<f32> {
        let n = env.len();
        let mut raw = vec![0.0f32; n];
        raw[0] = env[0];
        for i in 1..n {
            let d = env[i] - env[i - 1];
            if d > 0.0 {
                raw[i] = d;
            }
        }
        let win = 20usize;
        let mut out = vec![0.0f32; n];
        let mut peak = 0.0f32;
        for i in 0..n {
            let a = i.saturating_sub(win);
            let b = (i + win + 1).min(n);
            let mean = raw[a..b].iter().sum::<f32>() / ((b - a) as f32);
            let v = (raw[i] - mean).max(0.0);
            out[i] = v;
            if v > peak {
                peak = v;
            }
        }
        if peak > 1e-6 {
            for v in &mut out {
                *v /= peak;
            }
        }
        out
    };

    let lo_on = build_onset(&log_low);
    let hi_on = build_onset(&log_high);
    let mut onset = vec![0.0f32; num_sub];
    for i in 0..num_sub {
        onset[i] = 0.65 * lo_on[i] + 0.35 * hi_on[i];
    }

    let period = (effective_sr * 60.0) / grid.bpm_exact;
    let min_step = ((period * 0.68).round() as usize).max(4);
    let max_step = ((period * 1.32).round() as usize).max(min_step + 1);
    let tightness = 110.0f32;

    // Precalcular penalización de transición para cada delta en [min_step..=max_step]
    let mut penalty = vec![0.0f32; max_step + 1];
    for step in min_step..=max_step {
        let ratio = (step as f32) / period;
        let ln_r = ratio.ln();
        penalty[step] = tightness * ln_r * ln_r;
    }

    let mut dp = vec![0.0f32; num_sub];
    let mut backlink = vec![usize::MAX; num_sub];
    let start_idx = ((grid.first_beat_offset * effective_sr).round() as usize).min(num_sub - 1);

    for t in 0..num_sub {
        let local_on = onset[t];
        if t < start_idx + min_step {
            // Anclar suavemente alrededor de `first_beat_offset` al inicio
            let dist = ((t as f32) - (start_idx as f32)).abs();
            let anchor = if dist <= 2.0 {
                0.35 * (1.0 - dist * 0.4)
            } else {
                0.0
            };
            dp[t] = local_on + anchor;
            continue;
        }
        let mut best_val = local_on;
        let mut best_prev = usize::MAX;
        let lo = t.saturating_sub(max_step);
        let hi = t.saturating_sub(min_step);
        for prev in lo..=hi {
            let step = t - prev;
            let cand = dp[prev] - penalty[step] + local_on;
            if cand > best_val {
                best_val = cand;
                best_prev = prev;
            }
        }
        dp[t] = best_val;
        backlink[t] = best_prev;
    }

    // Elegir el mejor beat final en el último periodo de la pista
    let tail_start = num_sub.saturating_sub(max_step);
    let mut cur = tail_start;
    let mut best_tail = f32::NEG_INFINITY;
    for t in tail_start..num_sub {
        if dp[t] > best_tail {
            best_tail = dp[t];
            cur = t;
        }
    }

    let mut beat_frames = Vec::new();
    while cur < num_sub {
        beat_frames.push(cur);
        let prev = backlink[cur];
        if prev == usize::MAX || prev >= cur {
            break;
        }
        cur = prev;
    }
    beat_frames.reverse();

    // Refinamiento parabólico ±1 sub-muestra y conversión a segundos (f64)
    let mut beat_times = Vec::with_capacity(beat_frames.len());
    for idx in beat_frames {
        let refined = if idx > 0 && idx + 1 < num_sub {
            let y0 = onset[idx - 1];
            let y1 = onset[idx];
            let y2 = onset[idx + 1];
            let denom = y0 - 2.0 * y1 + y2;
            let delta = if denom.abs() > 1e-9 && y1 >= y0 && y1 >= y2 {
                (0.5 * (y0 - y2) / denom).clamp(-0.5, 0.5)
            } else {
                0.0
            };
            (idx as f64) + (delta as f64)
        } else {
            idx as f64
        };
        beat_times.push((refined / (effective_sr as f64)).max(0.0));
    }

    beat_times
}

/// Firma compatible retroactivamente que retorna el BPM redondeado.
pub fn detect_bpm(channel_data: &[f32], sample_rate: f32) -> i32 {
    detect_beat_grid(channel_data, sample_rate).bpm_rounded
}
