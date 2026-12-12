use super::fft::{fft_radix2, generate_hann_window};

/// Evento melódico transcrito del acordeón (nota simple o doble cuerda en 3ra/6ta/8va/10ma).
#[derive(Debug, Clone)]
pub struct TranscribedAccordionNote {
    pub start_time: f32,
    pub end_time: f32,
    pub primary_midi: u8,
    pub secondary_midi: Option<u8>,
    pub velocity: f32,
    pub is_grace: bool,
    /// `"push"` (Cerrando) o `"pull"` (Abriendo) si la nota existe en el diapasón físico.
    pub bellows_dir: Option<&'static str>,
    /// Etiqueta ergonómica de tablatura (p. ej. `"▼ H2-4"` cerrando o `"▲ H2-3"` abriendo).
    pub button_label: Option<String>,
}

#[derive(Clone, Copy)]
struct PhysicalButton {
    row: u8,
    index: u8,
    push_midi: i32,
    pull_midi: i32,
}

/// Catálogo físico exacto de los 31 botones melódicos en afinación Cinco Letras (`offset = 0`),
/// sincronizado 1:1 con `AccordionData.baseCincoLetrasTreble`.
const BASE_CINCO_LETRAS_BUTTONS: [PhysicalButton; 31] = [
    // Hilera 1 (Afuera - Bb)
    PhysicalButton {
        row: 1,
        index: 1,
        push_midi: 64,
        pull_midi: 66,
    },
    PhysicalButton {
        row: 1,
        index: 2,
        push_midi: 58,
        pull_midi: 60,
    },
    PhysicalButton {
        row: 1,
        index: 3,
        push_midi: 62,
        pull_midi: 63,
    },
    PhysicalButton {
        row: 1,
        index: 4,
        push_midi: 65,
        pull_midi: 67,
    },
    PhysicalButton {
        row: 1,
        index: 5,
        push_midi: 70,
        pull_midi: 69,
    },
    PhysicalButton {
        row: 1,
        index: 6,
        push_midi: 74,
        pull_midi: 72,
    },
    PhysicalButton {
        row: 1,
        index: 7,
        push_midi: 77,
        pull_midi: 75,
    },
    PhysicalButton {
        row: 1,
        index: 8,
        push_midi: 82,
        pull_midi: 79,
    },
    PhysicalButton {
        row: 1,
        index: 9,
        push_midi: 86,
        pull_midi: 81,
    },
    PhysicalButton {
        row: 1,
        index: 10,
        push_midi: 89,
        pull_midi: 84,
    },
    // Hilera 2 (Medio - Eb)
    PhysicalButton {
        row: 2,
        index: 1,
        push_midi: 57,
        pull_midi: 59,
    },
    PhysicalButton {
        row: 2,
        index: 2,
        push_midi: 58,
        pull_midi: 62,
    },
    PhysicalButton {
        row: 2,
        index: 3,
        push_midi: 63,
        pull_midi: 65,
    },
    PhysicalButton {
        row: 2,
        index: 4,
        push_midi: 67,
        pull_midi: 68,
    },
    PhysicalButton {
        row: 2,
        index: 5,
        push_midi: 70,
        pull_midi: 72,
    },
    PhysicalButton {
        row: 2,
        index: 6,
        push_midi: 75,
        pull_midi: 74,
    },
    PhysicalButton {
        row: 2,
        index: 7,
        push_midi: 79,
        pull_midi: 77,
    },
    PhysicalButton {
        row: 2,
        index: 8,
        push_midi: 82,
        pull_midi: 80,
    },
    PhysicalButton {
        row: 2,
        index: 9,
        push_midi: 87,
        pull_midi: 84,
    },
    PhysicalButton {
        row: 2,
        index: 10,
        push_midi: 91,
        pull_midi: 86,
    },
    PhysicalButton {
        row: 2,
        index: 11,
        push_midi: 94,
        pull_midi: 89,
    },
    // Hilera 3 (Adentro - Ab)
    PhysicalButton {
        row: 3,
        index: 1,
        push_midi: 66,
        pull_midi: 64,
    },
    PhysicalButton {
        row: 3,
        index: 2,
        push_midi: 63,
        pull_midi: 67,
    },
    PhysicalButton {
        row: 3,
        index: 3,
        push_midi: 68,
        pull_midi: 70,
    },
    PhysicalButton {
        row: 3,
        index: 4,
        push_midi: 72,
        pull_midi: 73,
    },
    PhysicalButton {
        row: 3,
        index: 5,
        push_midi: 75,
        pull_midi: 77,
    },
    PhysicalButton {
        row: 3,
        index: 6,
        push_midi: 80,
        pull_midi: 79,
    },
    PhysicalButton {
        row: 3,
        index: 7,
        push_midi: 84,
        pull_midi: 82,
    },
    PhysicalButton {
        row: 3,
        index: 8,
        push_midi: 87,
        pull_midi: 85,
    },
    PhysicalButton {
        row: 3,
        index: 9,
        push_midi: 92,
        pull_midi: 89,
    },
    PhysicalButton {
        row: 3,
        index: 10,
        push_midi: 96,
        pull_midi: 91,
    },
];

const MIN_MELODY_MIDI: usize = 50; // D3 (~146.8 Hz, cubre Anisada -7)
const MAX_MELODY_MIDI: usize = 100; // E7 (~2637 Hz, cubre Colibrí +4)
const NUM_PITCHES: usize = MAX_MELODY_MIDI - MIN_MELODY_MIDI + 1;

#[derive(Clone, Copy)]
struct Peak {
    freq: f32,
    amp: f32,
}

fn midi_to_hz(midi: usize) -> f32 {
    440.0 * 2.0f32.powf((midi as f32 - 69.0) / 12.0)
}

/// Construye el conjunto de notas MIDI físicamente ejecutables en el diapasón para `tuning_offset`.
fn playable_midi_mask(tuning_offset: i32) -> [bool; 128] {
    let mut mask = [false; 128];
    for b in &BASE_CINCO_LETRAS_BUTTONS {
        let p = (b.push_midi + tuning_offset).clamp(0, 127) as usize;
        let pl = (b.pull_midi + tuning_offset).clamp(0, 127) as usize;
        mask[p] = true;
        mask[pl] = true;
    }
    mask
}

/// Extrae picos espectrales prominentes con interpolación parabólica en el rango melódico.
fn extract_melody_peaks(real: &[f32], imag: &[f32], sample_rate: f32) -> Vec<Peak> {
    let n = real.len();
    let half = n / 2;
    let bin_hz = sample_rate / (n as f32);
    let min_k = ((140.0 / bin_hz).floor() as usize).max(2);
    let max_k = ((5400.0 / bin_hz).ceil() as usize).min(half - 2);
    if min_k >= max_k {
        return Vec::new();
    }

    let mut mags = vec![0.0f32; max_k + 8];
    for k in min_k.saturating_sub(6)..mags.len().min(half) {
        mags[k] = (real[k] * real[k] + imag[k] * imag[k]).sqrt();
    }

    let mut prefix = vec![0.0f32; mags.len() + 1];
    for k in 0..mags.len() {
        prefix[k + 1] = prefix[k] + mags[k];
    }

    let mut peaks = Vec::new();
    for k in min_k..=max_k {
        let m0 = mags[k];
        if m0 <= 1e-6 || m0 <= mags[k - 1] || m0 < mags[k + 1] {
            continue;
        }
        let w0 = k.saturating_sub(6);
        let w1 = (k + 7).min(mags.len());
        let local_mean = (prefix[w1] - prefix[w0]) / ((w1 - w0).max(1) as f32);
        if m0 <= local_mean * 1.45 {
            continue;
        }

        let ml = mags[k - 1];
        let mr = mags[k + 1];
        let den = ml - 2.0 * m0 + mr;
        let delta = if den.abs() > 1e-9 {
            (0.5 * (ml - mr) / den).clamp(-0.5, 0.5)
        } else {
            0.0
        };
        let freq = ((k as f32) + delta) * bin_hz;
        let amp = (m0 - 0.25 * (ml - mr) * delta - local_mean).max(0.0);
        if amp > 1e-6 {
            peaks.push(Peak { freq, amp });
        }
    }

    peaks
}

/// Evalúa la saliencia armónica de cada nota MIDI candidata `50..=100` exigiendo presencia de fundamental `f0`
/// para impedir errores de sub-octava, y sumando armónicos `2f0, 3f0, 4f0`.
fn compute_pitch_salience(peaks: &[Peak], playable: &[bool; 128]) -> [f32; NUM_PITCHES] {
    let mut salience = [0.0f32; NUM_PITCHES];
    if peaks.is_empty() {
        return salience;
    }

    const HARM_WEIGHTS: [(f32, f32); 4] = [(1.0, 1.00), (2.0, 0.55), (3.0, 0.32), (4.0, 0.18)];

    for idx in 0..NUM_PITCHES {
        let midi = MIN_MELODY_MIDI + idx;
        let f0 = midi_to_hz(midi);
        let tol_f0 = f0 * 0.022; // ~38 cents

        // Verificar que exista un pico real en la fundamental f0
        let mut f0_amp = 0.0f32;
        for p in peaks {
            let df = (p.freq - f0).abs();
            if df <= tol_f0 {
                let w = (-0.5 * (df / (f0 * 0.012)).powi(2)).exp();
                f0_amp = f0_amp.max(p.amp * w);
            } else if p.freq > f0 + tol_f0 {
                break;
            }
        }

        if f0_amp <= 1e-6 {
            continue;
        }

        let mut total = f0_amp * HARM_WEIGHTS[0].1;
        for &(mult, hw) in &HARM_WEIGHTS[1..] {
            let fh = f0 * mult;
            let tol = fh * 0.024;
            let mut best_h = 0.0f32;
            for p in peaks {
                let df = (p.freq - fh).abs();
                if df <= tol {
                    best_h = best_h.max(p.amp);
                } else if p.freq > fh + tol {
                    break;
                }
            }
            total += best_h * hw;
        }

        // Prior físico del diapasón de 31 botones: favorece alturas reales del acordeón
        if playable[midi] {
            total *= 1.16;
        }

        salience[idx] = total;
    }

    salience
}

/// Busca una segunda voz simultánea idiomática del acordeón vallenato (3ra, 6ta, 8va o 10ma)
/// descontando primero los armónicos naturales de la nota principal `primary_midi`.
fn find_secondary_harmony_voice(
    primary_midi: usize,
    peaks: &[Peak],
    playable: &[bool; 128],
    primary_salience: f32,
) -> Option<u8> {
    if primary_salience <= 1e-6 {
        return None;
    }

    // Restar los armónicos de `primary_midi` sobre una copia local de los picos
    let mut residual = peaks.to_vec();
    let f_main = midi_to_hz(primary_midi);
    for mult in 1..=6 {
        let fh = f_main * (mult as f32);
        let tol = fh * 0.025;
        for p in &mut residual {
            if (p.freq - fh).abs() <= tol {
                p.amp = 0.0;
            }
        }
    }

    let res_salience = compute_pitch_salience(&residual, playable);

    // Intervalos idiomáticos a dos voces en acordeón vallenato: ±3, ±4 (terceras), ±8, ±9 (sextas), ±12 (octava), ±15, ±16 (décimas)
    const IDIOMATIC_INTERVALS: [isize; 14] =
        [-16, -15, -12, -9, -8, -4, -3, 3, 4, 8, 9, 12, 15, 16];

    let mut best_sec: Option<usize> = None;
    let mut best_val = primary_salience * 0.44; // Exigir al menos 44% de la saliencia principal

    for &iv in &IDIOMATIC_INTERVALS {
        let cand_isize = (primary_midi as isize) + iv;
        if cand_isize < (MIN_MELODY_MIDI as isize) || cand_isize > (MAX_MELODY_MIDI as isize) {
            continue;
        }
        let cand = cand_isize as usize;
        if !playable[cand] {
            continue;
        }
        let val = res_salience[cand - MIN_MELODY_MIDI];
        if val > best_val {
            best_val = val;
            best_sec = Some(cand);
        }
    }

    best_sec.map(|m| m as u8)
}

#[derive(Clone, Copy)]
struct FingeringCandidate {
    bellows: &'static str, // "push" | "pull"
    row: u8,
    btn: u8,
    sec_btn: Option<(u8, u8)>,
}

/// Asigna mediante programación dinámica (Viterbi ergonómico) la combinación óptima de botón + fuelle
/// para toda la frase melódica, minimizando desplazamientos de mano y cambios innecesarios de fuelle.
fn assign_ergonomic_fingering(notes: &mut [TranscribedAccordionNote], tuning_offset: i32) {
    if notes.is_empty() {
        return;
    }

    let mut candidates_per_note: Vec<Vec<FingeringCandidate>> = Vec::with_capacity(notes.len());

    for n in notes.iter() {
        let target_p = n.primary_midi as i32;
        let target_s = n.secondary_midi.map(|m| m as i32);
        let mut cands = Vec::new();

        for b in &BASE_CINCO_LETRAS_BUTTONS {
            for &(dir, midi_b) in &[
                ("push", b.push_midi + tuning_offset),
                ("pull", b.pull_midi + tuning_offset),
            ] {
                if midi_b != target_p {
                    continue;
                }

                if let Some(sec_m) = target_s {
                    // Buscar un segundo botón en la MISMA dirección de fuelle a distancia alcanzable (<= 6 botones)
                    for b2 in &BASE_CINCO_LETRAS_BUTTONS {
                        if b2.row == b.row && b2.index == b.index {
                            continue;
                        }
                        let midi_b2 = if dir == "push" {
                            b2.push_midi + tuning_offset
                        } else {
                            b2.pull_midi + tuning_offset
                        };
                        if midi_b2 == sec_m && (b2.index as i32 - b.index as i32).abs() <= 6 {
                            cands.push(FingeringCandidate {
                                bellows: dir,
                                row: b.row,
                                btn: b.index,
                                sec_btn: Some((b2.row, b2.index)),
                            });
                        }
                    }
                } else {
                    cands.push(FingeringCandidate {
                        bellows: dir,
                        row: b.row,
                        btn: b.index,
                        sec_btn: None,
                    });
                }
            }
        }

        // Si tenía 2ª voz pero no son co-ejecutables en el mismo fuelle, buscar al menos el botón principal
        if cands.is_empty() && target_s.is_some() {
            for b in &BASE_CINCO_LETRAS_BUTTONS {
                if b.push_midi + tuning_offset == target_p {
                    cands.push(FingeringCandidate {
                        bellows: "push",
                        row: b.row,
                        btn: b.index,
                        sec_btn: None,
                    });
                }
                if b.pull_midi + tuning_offset == target_p {
                    cands.push(FingeringCandidate {
                        bellows: "pull",
                        row: b.row,
                        btn: b.index,
                        sec_btn: None,
                    });
                }
            }
        }

        candidates_per_note.push(cands);
    }

    // Viterbi sobre los nodos con al menos 1 candidato físico
    let len = notes.len();
    let mut dp: Vec<Vec<f32>> = Vec::with_capacity(len);
    let mut back: Vec<Vec<usize>> = Vec::with_capacity(len);

    for (idx, cands) in candidates_per_note.iter().enumerate() {
        if cands.is_empty() {
            dp.push(Vec::new());
            back.push(Vec::new());
            continue;
        }

        let mut curr_costs = vec![0.0f32; cands.len()];
        let mut curr_back = vec![0usize; cands.len()];

        // Buscar el último índice anterior que tuvo candidatos físicos
        let prev_valid = (0..idx).rev().find(|&p| !candidates_per_note[p].is_empty());

        for (c_i, c) in cands.iter().enumerate() {
            // Ligera preferencia por la hilera central (row 2) y zona media (botones 3..8)
            let row_pref = if c.row == 2 { 0.0 } else { 0.25 };
            let zone_pref = ((c.btn as f32 - 5.5).abs()) * 0.04;
            let local_cost = row_pref + zone_pref;

            if let Some(p_idx) = prev_valid {
                let prev_cands = &candidates_per_note[p_idx];
                let prev_dp = &dp[p_idx];
                let dt = (notes[idx].start_time - notes[p_idx].end_time).max(0.0);

                let mut best_prev_cost = f32::INFINITY;
                let mut best_p = 0usize;

                for (p_i, pc) in prev_cands.iter().enumerate() {
                    let bellows_cost = if pc.bellows == c.bellows {
                        0.0
                    } else if dt > 0.25 {
                        0.55 // Cambio de fuelle cómodo tras respiración/pausa
                    } else {
                        1.45 // Penalizar inversión brusca de fuelle en pasajes ligados rápidos
                    };
                    let btn_dist = (pc.btn as f32 - c.btn as f32).abs() * 0.22;
                    let row_dist = (pc.row as f32 - c.row as f32).abs() * 0.35;
                    let total = prev_dp[p_i] + bellows_cost + btn_dist + row_dist + local_cost;
                    if total < best_prev_cost {
                        best_prev_cost = total;
                        best_p = p_i;
                    }
                }
                curr_costs[c_i] = best_prev_cost;
                curr_back[c_i] = best_p;
            } else {
                curr_costs[c_i] = local_cost;
            }
        }

        dp.push(curr_costs);
        back.push(curr_back);
    }

    // Reconstrucción hacia atrás por tramos conectados
    let mut chosen: Vec<Option<FingeringCandidate>> = vec![None; len];
    let mut idx = len;
    while idx > 0 {
        idx -= 1;
        if candidates_per_note[idx].is_empty() || chosen[idx].is_some() {
            continue;
        }
        // Encontrar el mejor estado final de esta cadena conectada
        let mut best_c = 0usize;
        let mut best_val = f32::INFINITY;
        for (c_i, &v) in dp[idx].iter().enumerate() {
            if v < best_val {
                best_val = v;
                best_c = c_i;
            }
        }

        let mut curr_i = idx;
        let mut curr_c = best_c;
        loop {
            chosen[curr_i] = Some(candidates_per_note[curr_i][curr_c]);
            if let Some(prev_i) = (0..curr_i)
                .rev()
                .find(|&p| !candidates_per_note[p].is_empty())
            {
                curr_c = back[curr_i][curr_c];
                curr_i = prev_i;
            } else {
                break;
            }
        }
    }

    for (n, opt_cand) in notes.iter_mut().zip(chosen.into_iter()) {
        if let Some(c) = opt_cand {
            n.bellows_dir = Some(c.bellows);
            let arrow = if c.bellows == "push" { "▼" } else { "▲" };
            let label = if let Some((r2, b2)) = c.sec_btn {
                if r2 == c.row {
                    format!("{} H{}-{}+{}", arrow, c.row, c.btn, b2)
                } else {
                    format!("{} H{}-{}/H{}-{}", arrow, c.row, c.btn, r2, b2)
                }
            } else {
                format!("{} H{}-{}", arrow, c.row, c.btn)
            };
            n.button_label = Some(label);
        }
    }
}

/// Transcribe las notas melódicas (y dobles cuerdas) a partir de la señal de acordeón ya aislada.
pub fn transcribe_accordion_melody(
    isolated_signal: &[f32],
    sample_rate: f32,
    tuning_offset: i32,
) -> Vec<TranscribedAccordionNote> {
    let win_size = 4096usize;
    let hop = 512usize; // ~11.6 ms a 44.1 kHz (alta resolución temporal para semicorcheas y adornos)

    if isolated_signal.len() < win_size || !sample_rate.is_finite() || sample_rate <= 0.0 {
        return Vec::new();
    }

    let mut peak_abs = 0.0f32;
    for &s in isolated_signal {
        if s.is_finite() {
            peak_abs = peak_abs.max(s.abs());
        }
    }
    if peak_abs < 2.5e-4 {
        return Vec::new();
    }

    let inv_peak = 1.0 / peak_abs;
    let norm_sig: Vec<f32> = isolated_signal
        .iter()
        .map(|&s| if s.is_finite() { s * inv_peak } else { 0.0 })
        .collect();

    let n_frames = (norm_sig.len() - win_size) / hop + 1;
    let frame_sec = (hop as f32) / sample_rate;
    let hann = generate_hann_window(win_size);
    let playable = playable_midi_mask(tuning_offset);

    let mut re = vec![0.0f32; win_size];
    let mut im = vec![0.0f32; win_size];

    let mut frame_primary: Vec<Option<u8>> = vec![None; n_frames];
    let mut frame_secondary: Vec<Option<u8>> = vec![None; n_frames];
    let mut frame_salience = vec![0.0f32; n_frames];
    let mut spectral_flux = vec![0.0f32; n_frames];
    let mut prev_sal = [0.0f32; NUM_PITCHES];

    for t in 0..n_frames {
        let offset = t * hop;
        for i in 0..win_size {
            re[i] = norm_sig[offset + i] * hann[i];
            im[i] = 0.0;
        }
        fft_radix2(&mut re, &mut im);

        let peaks = extract_melody_peaks(&re, &im, sample_rate);
        let sal = compute_pitch_salience(&peaks, &playable);

        let mut flux = 0.0f32;
        let mut best_idx = 0usize;
        let mut best_val = 0.0f32;
        for p in 0..NUM_PITCHES {
            let diff = sal[p] - prev_sal[p];
            if diff > 0.0 {
                flux += diff;
            }
            if sal[p] > best_val {
                best_val = sal[p];
                best_idx = p;
            }
        }
        prev_sal = sal;
        spectral_flux[t] = flux;
        frame_salience[t] = best_val;

        if best_val > 1e-5 {
            let main_midi = MIN_MELODY_MIDI + best_idx;
            frame_primary[t] = Some(main_midi as u8);
            frame_secondary[t] =
                find_secondary_harmony_voice(main_midi, &peaks, &playable, best_val);
        }
    }

    // Umbral adaptativo de nota activa (percentil 85 de saliencia)
    let mut sorted_sal = frame_salience.clone();
    sorted_sal.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    let p85 = sorted_sal[(sorted_sal.len() * 85 / 100).min(sorted_sal.len() - 1)];
    if p85 <= 1e-5 {
        return Vec::new();
    }
    let sal_gate = p85 * 0.14;

    for t in 0..n_frames {
        if frame_salience[t] < sal_gate {
            frame_primary[t] = None;
            frame_secondary[t] = None;
        }
    }

    // Filtro de mediana de 3 frames (~35 ms) sobre `frame_primary` para eliminar saltos aislados de 1 frame sin borrar adornos
    let raw_p = frame_primary.clone();
    for t in 1..n_frames.saturating_sub(1) {
        if raw_p[t - 1] == raw_p[t + 1] && raw_p[t] != raw_p[t - 1] {
            frame_primary[t] = raw_p[t - 1];
        }
    }

    // Umbral de re-articulación (ataque repetido sobre la misma nota)
    let mut sorted_flux = spectral_flux.clone();
    sorted_flux.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    let p90_flux = sorted_flux[(sorted_flux.len() * 90 / 100).min(sorted_flux.len() - 1)];
    let reattack_thresh = (p90_flux * 0.65).max(1e-4);

    // Segmentación en eventos discretos de nota
    let mut notes: Vec<TranscribedAccordionNote> = Vec::new();
    let mut t = 0usize;

    while t < n_frames {
        let Some(p_midi) = frame_primary[t] else {
            t += 1;
            continue;
        };

        let start_f = t;
        let mut end_f = t + 1;
        let mut max_s = frame_salience[t];
        let mut sec_counts = [0usize; 128];
        if let Some(sm) = frame_secondary[t] {
            sec_counts[sm as usize] += 1;
        }

        while end_f < n_frames && frame_primary[end_f] == Some(p_midi) {
            // Cortar si ocurre un re-ataque fuerte después de al menos 6 frames (~70 ms)
            if (end_f - start_f) >= 6
                && spectral_flux[end_f] > reattack_thresh
                && spectral_flux[end_f] > spectral_flux[end_f - 1] * 1.8
            {
                break;
            }
            max_s = max_s.max(frame_salience[end_f]);
            if let Some(sm) = frame_secondary[end_f] {
                sec_counts[sm as usize] += 1;
            }
            end_f += 1;
        }

        let dur_frames = end_f - start_f;
        let dur_sec = (dur_frames as f32) * frame_sec;

        // Descartar micro-ruido menor a 28 ms; entre 28 ms y 62 ms clasificar como adorno (`is_grace`)
        if dur_sec >= 0.028 {
            // Confirmar segunda voz si estuvo presente en al menos 40% de la duración de la nota
            let mut best_sec: Option<u8> = None;
            let mut best_cnt = (dur_frames * 2 / 5).max(2);
            for (m, &cnt) in sec_counts.iter().enumerate() {
                if cnt >= best_cnt {
                    best_cnt = cnt;
                    best_sec = Some(m as u8);
                }
            }

            let center_offset = (win_size as f32) * 0.5 / sample_rate;
            let start_time = (start_f as f32) * frame_sec + center_offset * 0.25;
            let end_time = start_time + dur_sec;
            let velocity = (max_s / p85.max(1e-6)).clamp(0.25, 1.0);

            notes.push(TranscribedAccordionNote {
                start_time,
                end_time,
                primary_midi: p_midi,
                secondary_midi: best_sec,
                velocity,
                is_grace: dur_sec < 0.062,
                bellows_dir: None,
                button_label: None,
            });
        }

        t = end_f;
    }

    // Asignar digitación y dirección de fuelle mediante Viterbi ergonómico sobre los 31 botones
    assign_ergonomic_fingering(&mut notes, tuning_offset);

    notes
}
