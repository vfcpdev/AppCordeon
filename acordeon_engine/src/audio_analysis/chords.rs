use super::chord_mlp::ChordMlpModel;
use super::types::{BeatChordAnalysis, DetectedChordSegment, KeyDetectionResult};

pub const NOTE_NAMES_LAT_SHARP: [&str; 12] = [
    "Do", "Do#", "Re", "Re#", "Mi", "Fa", "Fa#", "Sol", "Sol#", "La", "La#", "Si",
];
pub const NOTE_NAMES_LAT_FLAT: [&str; 12] = [
    "Do", "Re♭", "Re", "Mi♭", "Mi", "Fa", "Sol♭", "Sol", "La♭", "La", "Si♭", "Si",
];
pub const NOTE_NAMES_ALE_SHARP: [&str; 12] = [
    "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B",
];
pub const NOTE_NAMES_ALE_FLAT: [&str; 12] = [
    "C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B",
];

/// Compatibilidad pública con constantes existentes.
pub const NOTE_NAMES_LAT: [&str; 12] = NOTE_NAMES_LAT_FLAT;
pub const NOTE_NAMES_ALE: [&str; 12] = NOTE_NAMES_ALE_FLAT;

/// Determina si la tonalidad detectada prefiere notación con bemoles (estándar en afinaciones vallenatas Bb-Eb-Ab / F / C menor).
pub fn key_prefers_flats(key: &KeyDetectionResult) -> bool {
    if key.mode == "minor" {
        // Re menor (2), Sol menor (7), Do menor (0), Fa menor (5), Sib menor (10), Mib menor (3)
        matches!(key.root_mod, 2 | 7 | 0 | 5 | 10 | 3)
    } else {
        // Fa (5), Sib (10), Mib (3), Lab (8), Reb (1), Solb (6)
        matches!(key.root_mod, 5 | 10 | 3 | 8 | 1 | 6)
    }
}

fn note_lat(pc: usize, prefer_flats: bool) -> &'static str {
    if prefer_flats {
        NOTE_NAMES_LAT_FLAT[pc % 12]
    } else {
        NOTE_NAMES_LAT_SHARP[pc % 12]
    }
}

fn note_ale(pc: usize, prefer_flats: bool) -> &'static str {
    if prefer_flats {
        NOTE_NAMES_ALE_FLAT[pc % 12]
    } else {
        NOTE_NAMES_ALE_SHARP[pc % 12]
    }
}

/// Perfil armónico calibrado con pesos internos y sufijos compatibles con `ChordCatalog` de Flutter.
#[derive(Debug, Clone, Copy)]
pub struct ChordProfile {
    pub profile_type: &'static str,
    /// Sufijo canónico compatible tanto con notación latina como alemana en `ChordCatalog`
    /// (`""`, `"m"`, `"7"`, `"m7"`, `"maj7"`, `"sus4"`, `"sus2"`, `"dim"`, `"aug"`, `"6"`, `"m6"`, `"add9"`).
    pub symbol: &'static str,
    pub name: &'static str,
    pub intervals: &'static [usize],
    pub weights: &'static [f32],
    /// Intervalo característico obligatorio (p. ej. 10 en dom7/m7, 11 en maj7, 9 en 6, 2 en add9) para evitar falsos positivos sobre tríadas puras.
    pub required_ext: Option<(usize, f32)>,
    /// Penalización leve de parsimonia para cuatríadas frente a tríadas.
    pub complexity_cost: f32,
}

pub const CHORD_PROFILES: [ChordProfile; 12] = [
    ChordProfile {
        profile_type: "maj",
        symbol: "",
        name: "Mayor",
        intervals: &[0, 4, 7],
        weights: &[1.00, 0.92, 0.84],
        required_ext: None,
        complexity_cost: 0.00,
    },
    ChordProfile {
        profile_type: "min",
        symbol: "m",
        name: "Menor",
        intervals: &[0, 3, 7],
        weights: &[1.00, 0.94, 0.84],
        required_ext: None,
        complexity_cost: 0.00,
    },
    ChordProfile {
        profile_type: "dom7",
        symbol: "7",
        name: "7ma",
        intervals: &[0, 4, 7, 10],
        weights: &[1.00, 0.90, 0.76, 0.82],
        required_ext: Some((10, 0.19)),
        complexity_cost: 0.022,
    },
    ChordProfile {
        profile_type: "min7",
        symbol: "m7",
        name: "Menor 7ma",
        intervals: &[0, 3, 7, 10],
        weights: &[1.00, 0.90, 0.76, 0.80],
        required_ext: Some((10, 0.20)),
        complexity_cost: 0.025,
    },
    ChordProfile {
        profile_type: "maj7",
        symbol: "maj7",
        name: "Mayor 7ma",
        intervals: &[0, 4, 7, 11],
        weights: &[1.00, 0.90, 0.76, 0.82],
        required_ext: Some((11, 0.21)),
        complexity_cost: 0.028,
    },
    ChordProfile {
        profile_type: "sus4",
        symbol: "sus4",
        name: "Sus4",
        intervals: &[0, 5, 7],
        weights: &[1.00, 0.92, 0.84],
        required_ext: Some((5, 0.28)),
        complexity_cost: 0.015,
    },
    ChordProfile {
        profile_type: "sus2",
        symbol: "sus2",
        name: "Sus2",
        intervals: &[0, 2, 7],
        weights: &[1.00, 0.90, 0.84],
        required_ext: Some((2, 0.28)),
        complexity_cost: 0.018,
    },
    ChordProfile {
        profile_type: "dim",
        symbol: "dim",
        name: "Dism.",
        intervals: &[0, 3, 6],
        weights: &[1.00, 0.92, 0.90],
        required_ext: Some((6, 0.26)),
        complexity_cost: 0.018,
    },
    ChordProfile {
        profile_type: "aug",
        symbol: "aug",
        name: "Aum.",
        intervals: &[0, 4, 8],
        weights: &[1.00, 0.92, 0.90],
        required_ext: Some((8, 0.28)),
        complexity_cost: 0.022,
    },
    ChordProfile {
        profile_type: "maj6",
        symbol: "6",
        name: "Sexta",
        intervals: &[0, 4, 7, 9],
        weights: &[1.00, 0.90, 0.78, 0.80],
        required_ext: Some((9, 0.23)),
        complexity_cost: 0.032,
    },
    ChordProfile {
        profile_type: "min6",
        symbol: "m6",
        name: "Menor 6ta",
        intervals: &[0, 3, 7, 9],
        weights: &[1.00, 0.90, 0.78, 0.80],
        required_ext: Some((9, 0.23)),
        complexity_cost: 0.032,
    },
    ChordProfile {
        profile_type: "add9",
        symbol: "add9",
        name: "Add9",
        intervals: &[0, 2, 4, 7],
        weights: &[1.00, 0.78, 0.90, 0.80],
        required_ext: Some((2, 0.24)),
        complexity_cost: 0.032,
    },
];

const NUM_TONAL_STATES: usize = 12 * CHORD_PROFILES.len(); // 144
const NC_STATE: usize = NUM_TONAL_STATES; // 144 = N.C. (Sin Acorde)
const TOTAL_STATES: usize = NUM_TONAL_STATES + 1; // 145

/// Estrategia para cálculo de flujo armónico entre frames (usada para ponderar transiciones en Viterbi).
pub trait HarmonicDistanceMetric {
    fn distance(&self, a: &[f32; 12], b: &[f32; 12]) -> f32;
}

pub struct CosineHarmonicDistance;

impl HarmonicDistanceMetric for CosineHarmonicDistance {
    fn distance(&self, a: &[f32; 12], b: &[f32; 12]) -> f32 {
        let mut dot = 0.0f32;
        let mut norm_a = 0.0f32;
        let mut norm_b = 0.0f32;

        for p in 0..12 {
            dot += a[p] * b[p];
            norm_a += a[p] * a[p];
            norm_b += b[p] * b[p];
        }

        let denom = (norm_a.sqrt() * norm_b.sqrt()).max(1e-6);
        (1.0 - (dot / denom)).clamp(0.0, 1.0)
    }
}

/// Plantilla precalculada L2-normalizada para evaluación rápida O(1) por estado.
struct CompiledTemplate {
    root: usize,
    prof_idx: usize,
    unit_weights: [f32; 12],
    mask: [bool; 12],
}

fn build_compiled_templates() -> Vec<CompiledTemplate> {
    let mut out = Vec::with_capacity(NUM_TONAL_STATES);
    for root in 0..12 {
        for (prof_idx, prof) in CHORD_PROFILES.iter().enumerate() {
            let mut w = [0.0f32; 12];
            let mut mask = [false; 12];
            let mut norm_sq = 0.0f32;
            for (&iv, &weight) in prof.intervals.iter().zip(prof.weights.iter()) {
                let pc = (root + iv) % 12;
                w[pc] = weight;
                mask[pc] = true;
                norm_sq += weight * weight;
            }
            let norm = norm_sq.sqrt().max(1e-6);
            for v in &mut w {
                *v /= norm;
            }
            out.push(CompiledTemplate {
                root,
                prof_idx,
                unit_weights: w,
                mask,
            });
        }
    }
    out
}

/// Bono diatónico moderado consciente tanto del modo (`major` / `minor`) como de la cualidad del acorde.
/// Evita aplastar grados secundarios (`ii`, `iii`, dominantes secundarias `V7/IV`, `V7/V`, `V7/vi`).
fn diatonic_prior(root: usize, quality: &str, main_key: &KeyDetectionResult) -> f32 {
    let deg = (root + 12 - main_key.root_mod) % 12;
    if main_key.mode == "minor" {
        match (deg, quality) {
            (0, "min" | "min7" | "min6") => 0.055,         // i
            (7, "maj" | "dom7" | "min" | "min7") => 0.050, // V / V7 (menor armónica) o v
            (5, "min" | "min7" | "maj") => 0.042,          // iv (o IV dórico)
            (3, "maj" | "maj7") => 0.040,                  // bIII (relativo mayor)
            (8, "maj" | "maj7" | "maj6") => 0.035,         // bVI
            (10, "maj" | "dom7") => 0.035,                 // bVII
            (2, "dim" | "min7") => 0.025,                  // ii°
            _ => 0.0,
        }
    } else {
        match (deg, quality) {
            (0, "maj" | "maj7" | "maj6" | "add9") => 0.055, // I
            (0, "dom7") => 0.025, // I7 (preparación a IV muy común en vallenato)
            (7, "maj" | "dom7" | "sus4") => 0.052, // V / V7
            (5, "maj" | "maj7" | "maj6" | "add9") => 0.045, // IV
            (9, "min" | "min7") => 0.038, // vi
            (2, "min" | "min7") => 0.032, // ii
            (2, "dom7") => 0.022, // V7/V (dominante secundaria frecuente)
            (4, "min" | "min7" | "dom7") => 0.025, // iii o V7/vi
            (11, "dim") => 0.020, // vii°
            _ => 0.0,
        }
    }
}

/// Puntúa los 144 estados tonales para un frame o ventana promediada.
fn score_tonal_states(
    harmony: &[f32; 12],
    bass: &[f32; 12],
    templates: &[CompiledTemplate],
    main_key: &KeyDetectionResult,
    out_scores: &mut [f32; NUM_TONAL_STATES],
) {
    let bass_norm_sq: f32 = bass.iter().map(|v| v * v).sum();
    let has_bass = bass_norm_sq > 1e-4;
    let mlp_probs = ChordMlpModel::predict_probs(harmony, bass);

    for (idx, tpl) in templates.iter().enumerate() {
        let prof = &CHORD_PROFILES[tpl.prof_idx];

        // Similitud coseno contra plantilla unitaria calibrada
        let mut dot = 0.0f32;
        let mut out_energy = 0.0f32;
        for p in 0..12 {
            if tpl.mask[p] {
                dot += harmony[p] * tpl.unit_weights[p];
            } else {
                out_energy += harmony[p] * harmony[p];
            }
        }

        // Verificar presencia mínima del intervalo característico en cuatríadas / suspendidos / alterados
        let mut ext_penalty = 0.0f32;
        if let Some((req_iv, min_val)) = prof.required_ext {
            let ext_pc = (tpl.root + req_iv) % 12;
            let val = harmony[ext_pc].max(bass[ext_pc] * 0.75);
            if val < min_val {
                ext_penalty = (min_val - val) * 0.85;
            }
        }

        // Penalizar ausencia de la tercera en tríadas mayores/menores para distinguirlas de sus2/sus4
        if prof.profile_type == "maj" || prof.profile_type == "min" {
            let third_pc = (tpl.root + prof.intervals[1]) % 12;
            if harmony[third_pc] < 0.14 && bass[third_pc] < 0.25 {
                ext_penalty += 0.10;
            }
        }

        // Contribución del bajo de alta resolución: raíz principal + soporte de inversión de 3ra/5ta/7ma
        let bass_score = if has_bass {
            let root_b = bass[tpl.root];
            let mut max_chord_tone_b = 0.0f32;
            for &iv in &prof.intervals[1..] {
                let pc = (tpl.root + iv) % 12;
                if bass[pc] > max_chord_tone_b {
                    max_chord_tone_b = bass[pc];
                }
            }
            // La raíz en el bajo pesa más (desempata C6 vs Am7), pero una inversión legítima también suma
            0.26 * root_b + 0.09 * max_chord_tone_b
        } else {
            0.0
        };

        let prior = diatonic_prior(tpl.root, prof.profile_type, main_key);
        let mlp_q_idx = match prof.profile_type {
            "maj" => Some(0),
            "min" => Some(1),
            "dom7" => Some(2),
            "min7" => Some(3),
            "sus2" => Some(4),
            "sus4" => Some(5),
            _ => None,
        };
        let mlp_bonus = mlp_q_idx
            .map(|q| mlp_probs[tpl.root * ChordMlpModel::NUM_QUALITIES + q] * 0.35)
            .unwrap_or(0.0);

        out_scores[idx] = dot - 0.28 * out_energy - prof.complexity_cost - ext_penalty
            + bass_score
            + prior
            + mlp_bonus;
    }
}

/// Limpia el piso de ruido espectral de un vector chroma (sustracción suave del percentil 25)
/// y aplica compresión de potencia para reforzar las notas armónicas reales frente a percusión/voz.
fn sharpen_chroma(raw: &[f32; 12]) -> [f32; 12] {
    let mut sorted = *raw;
    sorted.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    // Percentil 25 (índice 3 de 12): representa el ruido de fondo fuera de la tríada/cuatríada
    let floor = sorted[3] * 0.70;
    let mut out = [0.0f32; 12];
    let mut norm_sq = 0.0f32;
    for p in 0..12 {
        let v = (raw[p] - floor).max(0.0);
        // Realce suave para separar picos armónicos del sangrado espectral
        let shaped = v.powf(1.18);
        out[p] = shaped;
        norm_sq += shaped * shaped;
    }
    let norm = norm_sq.sqrt();
    if norm > 1e-6 {
        for v in &mut out {
            *v /= norm;
        }
        out
    } else {
        *raw
    }
}

/// Calcula una confianza calibrada en `[0.0, 1.0]` combinando ajuste absoluto,
/// margen sobre la mejor raíz rival y consistencia temporal.
fn calibrated_confidence(best_state: usize, scores: &[f32; NUM_TONAL_STATES]) -> f32 {
    if best_state >= NUM_TONAL_STATES {
        return 0.94;
    }
    let best_score = scores[best_state];
    let best_root = best_state / CHORD_PROFILES.len();

    let mut second_other_root = -f32::INFINITY;
    for (s, &sc) in scores.iter().enumerate() {
        if s / CHORD_PROFILES.len() != best_root && sc > second_other_root {
            second_other_root = sc;
        }
    }

    let margin = (best_score - second_other_root).max(0.0);
    // Calibración sobre chroma depurado: ajuste armónico + separación clara frente a raíces rivales
    let fit_norm = ((best_score - 0.28) / 0.62).clamp(0.15, 1.0);
    let margin_norm = (margin / 0.19).clamp(0.0, 1.0);
    let conf = 0.58 * fit_norm + 0.42 * margin_norm;
    (conf.clamp(0.15, 0.99) * 100.0).round() / 100.0
}

/// Detecta si un segmento presenta una inversión de bajo real (`C/E`, `G7/B`, pedal `C/G`),
/// cuidando no confundir el patrón vallenato alternante 1-5 con una segunda inversión `/5`.
fn detect_slash_bass(avg_bass: &[f32; 12], root: usize, prof: &ChordProfile) -> Option<usize> {
    let norm_sq: f32 = avg_bass.iter().map(|v| v * v).sum();
    if norm_sq < 1e-3 {
        return None;
    }

    let root_b = avg_bass[root];
    let mut best_pc = root;
    let mut best_val = root_b;

    for &iv in &prof.intervals[1..] {
        let pc = (root + iv) % 12;
        if avg_bass[pc] > best_val {
            best_val = avg_bass[pc];
            best_pc = pc;
        }
    }

    if best_pc == root {
        return None;
    }

    let interval = (best_pc + 12 - root) % 12;
    if interval == 7 {
        // Para la quinta justa en el bajo, exigir ausencia casi total de la tónica en graves (pedal genuino)
        // para no etiquetar erróneamente el acompañamiento alternante 1-5 del bajo vallenato.
        if best_val > 0.72 && root_b < 0.18 {
            return Some(best_pc);
        }
        None
    } else if best_val > 0.58 && best_val > root_b * 1.65 {
        Some(best_pc)
    } else {
        None
    }
}

/// Formatea los nombres latino y alemán canónicos compatibles con `ChordCatalog` de Flutter.
fn format_chord_labels(
    root: usize,
    prof: &ChordProfile,
    slash_bass: Option<usize>,
    prefer_flats: bool,
) -> (String, String) {
    let r_lat = note_lat(root, prefer_flats);
    let r_ale = note_ale(root, prefer_flats);

    let base_lat = format!("{}{}", r_lat, prof.symbol);
    let base_ale = format!("{}{}", r_ale, prof.symbol);

    if let Some(b_pc) = slash_bass {
        let b_lat = note_lat(b_pc, prefer_flats);
        let b_ale = note_ale(b_pc, prefer_flats);
        (
            format!("{}/{}", base_lat, b_lat),
            format!("{}/{}", base_ale, b_ale),
        )
    } else {
        (base_lat, base_ale)
    }
}

fn build_note_lists(
    root: usize,
    prof: &ChordProfile,
    slash_bass: Option<usize>,
) -> (Vec<usize>, Vec<i32>) {
    let mut note_mods: Vec<usize> = prof.intervals.iter().map(|&iv| (root + iv) % 12).collect();
    let mut playback_midis: Vec<i32> = Vec::with_capacity(prof.intervals.len() + 1);

    if let Some(b_pc) = slash_bass {
        if !note_mods.contains(&b_pc) {
            note_mods.push(b_pc);
        }
        // Colocar el bajo invertido en la octava grave (C2..B2 = 36..47)
        playback_midis.push(36 + (b_pc as i32));
    }

    for &iv in prof.intervals {
        playback_midis.push(48 + (root as i32) + (iv as i32));
    }

    (note_mods, playback_midis)
}

/// Decodificador global de Viterbi (HMM) sobre todos los frames de la pista.
/// Reemplaza la histéresis local defectuosa por optimización de secuencia completa,
/// modulando el costo de transición según el flujo cromático (`CosineHarmonicDistance`).
fn decode_viterbi_sequence(
    chromagram: &[[f32; 12]],
    bass_chromagram: &[[f32; 12]],
    harmony_chromagram: &[[f32; 12]],
    active_mask: &[bool],
    main_key: &KeyDetectionResult,
    templates: &[CompiledTemplate],
    beats_per_bar: Option<usize>,
) -> (Vec<usize>, Vec<f32>) {
    let n_frames = chromagram.len();
    if n_frames == 0 {
        return (Vec::new(), Vec::new());
    }

    let flux_metric = CosineHarmonicDistance;
    let mut backpointers = vec![0u16; n_frames * TOTAL_STATES];
    let mut prev_dp = [0.0f32; TOTAL_STATES];
    let mut curr_dp = [0.0f32; TOTAL_STATES];
    let mut frame_confidences = vec![0.0f32; n_frames];
    let mut tonal_scores = [0.0f32; NUM_TONAL_STATES];

    // Inicialización en t = 0
    if active_mask[0] {
        score_tonal_states(
            &harmony_chromagram[0],
            &bass_chromagram[0],
            templates,
            main_key,
            &mut tonal_scores,
        );
        for s in 0..NUM_TONAL_STATES {
            prev_dp[s] = tonal_scores[s];
        }
        prev_dp[NC_STATE] = -0.60;
        let best_s = (0..NUM_TONAL_STATES)
            .max_by(|&a, &b| {
                tonal_scores[a]
                    .partial_cmp(&tonal_scores[b])
                    .unwrap_or(std::cmp::Ordering::Equal)
            })
            .unwrap_or(0);
        frame_confidences[0] = calibrated_confidence(best_s, &tonal_scores);
    } else {
        for s in 0..NUM_TONAL_STATES {
            prev_dp[s] = -0.50;
        }
        prev_dp[NC_STATE] = 0.85;
        frame_confidences[0] = 0.92;
    }

    // Recursión de Viterbi O(T * K) aprovechando estructura de transición con bono de resolución por quinta
    let mut max_by_root = [(-f32::INFINITY, 0usize); 12];

    for t in 1..n_frames {
        let mut best_global_val = -f32::INFINITY;
        let mut best_global_state = 0usize;
        for r in 0..12 {
            max_by_root[r] = (-f32::INFINITY, 0);
        }

        for s in 0..TOTAL_STATES {
            let v = prev_dp[s];
            if v > best_global_val {
                best_global_val = v;
                best_global_state = s;
            }
            if s < NUM_TONAL_STATES {
                let r = s / CHORD_PROFILES.len();
                if v > max_by_root[r].0 {
                    max_by_root[r] = (v, s);
                }
            }
        }

        // Modular costo de cambio según el flujo armónico instantáneo y la métrica del compás:
        // - En tiempos fuertes (beat 1 / mitad de compás) los cambios armónicos reales son naturales.
        // - En tiempos débiles (beat 2 / beat 4) se exige mayor evidencia para evitar saltos espurios.
        let flux = if active_mask[t] && active_mask[t - 1] {
            flux_metric.distance(&chromagram[t - 1], &chromagram[t])
        } else {
            1.0
        };
        let metric_factor = match beats_per_bar {
            Some(bpb) if bpb >= 2 => {
                let pos = t % bpb;
                if pos == 0 {
                    0.74
                } else if bpb >= 4 && pos == bpb / 2 {
                    0.92
                } else {
                    1.28
                }
            }
            _ => 1.0,
        };
        let base_switch_cost = ((0.44 - 0.20 * flux) * metric_factor).clamp(0.16, 0.56);

        if active_mask[t] {
            score_tonal_states(
                &harmony_chromagram[t],
                &bass_chromagram[t],
                templates,
                main_key,
                &mut tonal_scores,
            );

            for s in 0..NUM_TONAL_STATES {
                let stay_val = prev_dp[s];
                let mut best_prev_val = stay_val;
                let mut best_prev_s = s;

                // Transición general desde el mejor estado previo
                let switch_val = best_global_val - base_switch_cost;
                if switch_val > best_prev_val {
                    best_prev_val = switch_val;
                    best_prev_s = best_global_state;
                }

                // Transición privilegiada por resolución dominante (V -> I: raíz previa a +7 semitonos)
                let dom_root = (s / CHORD_PROFILES.len() + 7) % 12;
                let (dom_val, dom_state) = max_by_root[dom_root];
                let cadential_val = dom_val - (base_switch_cost - 0.045);
                if cadential_val > best_prev_val {
                    best_prev_val = cadential_val;
                    best_prev_s = dom_state;
                }

                curr_dp[s] = best_prev_val + tonal_scores[s];
                backpointers[t * TOTAL_STATES + s] = best_prev_s as u16;
            }

            // Estado N.C. fuertemente desalentado en frames activos
            let stay_nc = prev_dp[NC_STATE];
            let switch_nc = best_global_val - 0.45;
            let (nc_prev_val, nc_prev_s) = if stay_nc >= switch_nc {
                (stay_nc, NC_STATE)
            } else {
                (switch_nc, best_global_state)
            };
            curr_dp[NC_STATE] = nc_prev_val - 0.60;
            backpointers[t * TOTAL_STATES + NC_STATE] = nc_prev_s as u16;

            let best_obs_s = (0..NUM_TONAL_STATES)
                .max_by(|&a, &b| {
                    tonal_scores[a]
                        .partial_cmp(&tonal_scores[b])
                        .unwrap_or(std::cmp::Ordering::Equal)
                })
                .unwrap_or(0);
            frame_confidences[t] = calibrated_confidence(best_obs_s, &tonal_scores);
        } else {
            // Frame silencioso o puramente percusivo -> favorecer estado N.C., pero exigir ~3 frames para entrar en N.C.
            for s in 0..NUM_TONAL_STATES {
                let stay_val = prev_dp[s] - 0.22;
                let switch_val = best_global_val - 0.55;
                if stay_val >= switch_val {
                    curr_dp[s] = stay_val;
                    backpointers[t * TOTAL_STATES + s] = s as u16;
                } else {
                    curr_dp[s] = switch_val;
                    backpointers[t * TOTAL_STATES + s] = best_global_state as u16;
                }
            }

            let stay_nc = prev_dp[NC_STATE] + 0.55;
            let enter_nc = best_global_val + 0.15; // Necesita persistir varios frames frente a stay_val
            if stay_nc >= enter_nc {
                curr_dp[NC_STATE] = stay_nc;
                backpointers[t * TOTAL_STATES + NC_STATE] = NC_STATE as u16;
            } else {
                curr_dp[NC_STATE] = enter_nc;
                backpointers[t * TOTAL_STATES + NC_STATE] = best_global_state as u16;
            }
            frame_confidences[t] = 0.90;
        }

        // Renormalizar `curr_dp` restando el máximo para evitar overflow en pistas largas (horas de audio)
        let max_curr = curr_dp.iter().copied().fold(-f32::INFINITY, f32::max);
        if max_curr.is_finite() {
            for v in &mut curr_dp {
                *v -= max_curr;
            }
        }
        prev_dp = curr_dp;
    }

    // Backtracking desde el mejor estado final
    let mut path = vec![0usize; n_frames];
    let mut best_last = 0usize;
    let mut best_last_val = -f32::INFINITY;
    for (s, &v) in prev_dp.iter().enumerate() {
        if v > best_last_val {
            best_last_val = v;
            best_last = s;
        }
    }

    path[n_frames - 1] = best_last;
    for t in (1..n_frames).rev() {
        let curr_s = path[t];
        path[t - 1] = backpointers[t * TOTAL_STATES + curr_s] as usize;
    }

    (path, frame_confidences)
}

/// Segmenta el flujo de audio empleando plantillas calibradas y decodificación global de Viterbi (con máscara activa).
pub fn segment_chords_with_mask(
    chromagram: &[[f32; 12]],
    bass_chromagram: &[[f32; 12]],
    harmony_chromagram: &[[f32; 12]],
    active_mask: &[bool],
    hop_size: usize,
    sample_rate: f32,
    main_key: &KeyDetectionResult,
    total_audio_duration: Option<f32>,
) -> Vec<DetectedChordSegment> {
    let mut segments = Vec::new();
    let n_frames = chromagram.len();
    if n_frames == 0 || sample_rate <= 0.0 {
        return segments;
    }

    let frame_duration = (hop_size as f32) / sample_rate;
    let prefer_flats = key_prefers_flats(main_key);
    let templates = build_compiled_templates();

    let (path, frame_confidences) = decode_viterbi_sequence(
        chromagram,
        bass_chromagram,
        harmony_chromagram,
        active_mask,
        main_key,
        &templates,
        None,
    );

    // Agrupar estados contiguos idénticos y fusionar micro-segmentos espurios (< 3 frames) con el vecino dominante
    let mut raw_runs: Vec<(usize, usize, usize)> = Vec::new(); // (start_frame, end_frame, state)
    let mut run_start = 0usize;
    for i in 1..n_frames {
        if path[i] != path[run_start] {
            raw_runs.push((run_start, i, path[run_start]));
            run_start = i;
        }
    }
    raw_runs.push((run_start, n_frames, path[run_start]));

    // Limpieza post-Viterbi: absorber segmentos ultracortos (< 3 frames, ~139 ms) si están rodeados
    if raw_runs.len() > 1 {
        let mut merged: Vec<(usize, usize, usize)> = Vec::with_capacity(raw_runs.len());
        for (start, end, state) in raw_runs {
            if let Some(last) = merged.last_mut() {
                if last.2 == state {
                    last.1 = end;
                    continue;
                }
                if (end - start) < 2 {
                    last.1 = end;
                    continue;
                }
            }
            merged.push((start, end, state));
        }
        raw_runs = merged;
    }

    let total_runs = raw_runs.len();
    for (run_idx, &(start_f, end_f, state)) in raw_runs.iter().enumerate() {
        let start_time = ((start_f as f32) * frame_duration * 100.0).round() / 100.0;
        let raw_end = if run_idx + 1 == total_runs {
            total_audio_duration.unwrap_or((end_f as f32) * frame_duration)
        } else {
            (end_f as f32) * frame_duration
        };
        let end_time = ((raw_end.max(start_time + 0.05)) * 100.0).round() / 100.0;

        let count = (end_f - start_f).max(1) as f32;
        let avg_conf =
            (frame_confidences[start_f..end_f].iter().sum::<f32>() / count * 100.0).round() / 100.0;

        if state == NC_STATE {
            segments.push(DetectedChordSegment {
                start_time,
                end_time,
                root_mod: 0,
                quality: "nc".to_string(),
                chord_name: "Sin Acorde".to_string(),
                chord_symbol: "N.C.".to_string(),
                note_mods: Vec::new(),
                playback_midis: Vec::new(),
                confidence: avg_conf,
            });
        } else {
            let root = state / CHORD_PROFILES.len();
            let prof_idx = state % CHORD_PROFILES.len();
            let prof = &CHORD_PROFILES[prof_idx];

            // Promediar el cromagrama de bajos del segmento para detectar inversiones reales
            let mut avg_bass = [0.0f32; 12];
            let mut active_cnt = 0.0f32;
            for f in start_f..end_f {
                if active_mask[f] {
                    for p in 0..12 {
                        avg_bass[p] += bass_chromagram[f][p];
                    }
                    active_cnt += 1.0;
                }
            }
            if active_cnt > 0.0 {
                for p in 0..12 {
                    avg_bass[p] /= active_cnt;
                }
            }

            let slash_bass = detect_slash_bass(&avg_bass, root, prof);
            let (chord_name, chord_symbol) =
                format_chord_labels(root, prof, slash_bass, prefer_flats);
            let (note_mods, playback_midis) = build_note_lists(root, prof, slash_bass);

            segments.push(DetectedChordSegment {
                start_time,
                end_time,
                root_mod: root,
                quality: prof.profile_type.to_string(),
                chord_name,
                chord_symbol,
                note_mods,
                playback_midis,
                confidence: avg_conf,
            });
        }
    }

    segments
}

/// Firma pública compatible retroactivamente (infiere máscara activa por energía de croma).
pub fn segment_chords(
    chromagram: &[[f32; 12]],
    bass_chromagram: &[[f32; 12]],
    harmony_chromagram: &[[f32; 12]],
    hop_size: usize,
    sample_rate: f32,
    main_key: &KeyDetectionResult,
) -> Vec<DetectedChordSegment> {
    let active_mask: Vec<bool> = chromagram
        .iter()
        .enumerate()
        .map(|(i, c)| {
            let sum_c: f32 = c.iter().map(|v| v.abs()).sum();
            let sum_h: f32 = harmony_chromagram[i].iter().map(|v| v.abs()).sum();
            sum_c > 1e-4 || sum_h > 1e-4
        })
        .collect();

    segment_chords_with_mask(
        chromagram,
        bass_chromagram,
        harmony_chromagram,
        &active_mask,
        hop_size,
        sample_rate,
        main_key,
        None,
    )
}

/// Detección optimizada de acordes sincronizada a compases y tiempos con Viterbi a nivel de pulso.
pub fn detect_beat_aligned_chords_with_mask(
    chromagram: &[[f32; 12]],
    bass_chromagram: &[[f32; 12]],
    harmony_chromagram: &[[f32; 12]],
    active_mask: &[bool],
    hop_size: usize,
    sample_rate: f32,
    bpm: f32,
    start_offset: f32,
    beats_per_bar: usize,
    main_key: &KeyDetectionResult,
) -> Vec<BeatChordAnalysis> {
    if chromagram.is_empty() || sample_rate <= 0.0 {
        return Vec::new();
    }

    let bpb = beats_per_bar.clamp(1, 12);
    let frame_duration = (hop_size as f32) / sample_rate;
    let total_duration = (chromagram.len() as f32) * frame_duration;
    let seconds_per_beat = 60.0 / bpm.clamp(30.0, 300.0);

    let effective_duration = (total_duration - start_offset).max(0.0);
    let total_beats = (effective_duration / seconds_per_beat).ceil() as usize;
    if total_beats == 0 {
        return Vec::new();
    }

    let mut beat_comb = Vec::with_capacity(total_beats);
    let mut beat_bass = Vec::with_capacity(total_beats);
    let mut beat_harm = Vec::with_capacity(total_beats);
    let mut beat_active = Vec::with_capacity(total_beats);
    let mut beat_times = Vec::with_capacity(total_beats);

    for k in 0..total_beats {
        let t_start = start_offset + (k as f32) * seconds_per_beat;
        let t_end = (t_start + seconds_per_beat).min(total_duration.max(t_start + 0.01));
        beat_times.push((t_start, t_end));

        let frame_start = ((t_start / frame_duration).floor() as usize).min(chromagram.len() - 1);
        let frame_end =
            ((t_end / frame_duration).ceil() as usize).clamp(frame_start + 1, chromagram.len());

        let mut pooled_harm = [0.0f32; 12];
        let mut pooled_bass = [0.0f32; 12];
        let mut weight_sum = 0.0f32;
        let span = (frame_end - frame_start).max(1) as f32;

        for f in frame_start..frame_end {
            if active_mask[f] {
                // Ventana ponderada centrada en el cuerpo sostenido del pulso (atenúa transientes de ataque inicial)
                let rel = ((f - frame_start) as f32 + 0.5) / span;
                let w = if rel < 0.15 {
                    0.55
                } else if rel > 0.90 {
                    0.75
                } else {
                    1.0
                };
                weight_sum += w;
                for p in 0..12 {
                    pooled_harm[p] += harmony_chromagram[f][p] * w;
                    pooled_bass[p] += bass_chromagram[f][p] * w;
                }
            }
        }

        if weight_sum <= 1e-4 {
            beat_comb.push([0.0; 12]);
            beat_bass.push([0.0; 12]);
            beat_harm.push([0.0; 12]);
            beat_active.push(false);
        } else {
            for p in 0..12 {
                pooled_harm[p] /= weight_sum;
                pooled_bass[p] /= weight_sum;
            }
            let sharp_harm = sharpen_chroma(&pooled_harm);
            let norm_b = pooled_bass.iter().map(|v| v * v).sum::<f32>().sqrt();
            if norm_b > 1e-4 {
                for p in 0..12 {
                    pooled_bass[p] /= norm_b;
                }
            }
            let mut comb = [0.0f32; 12];
            for p in 0..12 {
                comb[p] = 0.36 * pooled_bass[p] + 0.64 * sharp_harm[p];
            }
            let norm_c = comb.iter().map(|v| v * v).sum::<f32>().sqrt().max(1e-6);
            for p in 0..12 {
                comb[p] /= norm_c;
            }
            beat_comb.push(comb);
            beat_bass.push(pooled_bass);
            beat_harm.push(sharp_harm);
            beat_active.push(true);
        }
    }

    let prefer_flats = key_prefers_flats(main_key);
    let templates = build_compiled_templates();
    let (mut beat_states, mut beat_confs) = decode_viterbi_sequence(
        &beat_comb,
        &beat_bass,
        &beat_harm,
        &beat_active,
        main_key,
        &templates,
        Some(bpb),
    );

    // Absorción post-Viterbi de islas de 1 pulso en tiempos débiles rodeadas por el mismo acorde (A - B - A)
    if beat_states.len() >= 3 {
        for k in 1..(beat_states.len() - 1) {
            let is_weak_beat = bpb >= 4 && (k % bpb == 1 || k % bpb == 3);
            if is_weak_beat
                && beat_states[k - 1] == beat_states[k + 1]
                && beat_states[k] != beat_states[k - 1]
                && beat_confs[k] < 0.88
            {
                beat_states[k] = beat_states[k - 1];
                beat_confs[k] = ((beat_confs[k - 1] + beat_confs[k + 1]) * 0.5).clamp(0.15, 0.99);
            }
        }
    }

    // Recalibrar confianza sobre el promedio armónico de cada segmento contiguo (mayor SNR)
    let mut seg_scores = [0.0f32; NUM_TONAL_STATES];
    let mut seg_start = 0usize;
    while seg_start < beat_states.len() {
        let st = beat_states[seg_start];
        let mut seg_end = seg_start + 1;
        while seg_end < beat_states.len() && beat_states[seg_end] == st {
            seg_end += 1;
        }
        if st < NUM_TONAL_STATES && seg_end > seg_start {
            let mut seg_harm = [0.0f32; 12];
            let mut seg_bass = [0.0f32; 12];
            let mut cnt = 0.0f32;
            for b in seg_start..seg_end {
                if beat_active[b] {
                    cnt += 1.0;
                    for p in 0..12 {
                        seg_harm[p] += beat_harm[b][p];
                        seg_bass[p] += beat_bass[b][p];
                    }
                }
            }
            if cnt > 0.0 {
                for p in 0..12 {
                    seg_harm[p] /= cnt;
                    seg_bass[p] /= cnt;
                }
                let sharp_seg_harm = sharpen_chroma(&seg_harm);
                let nb = seg_bass.iter().map(|v| v * v).sum::<f32>().sqrt();
                if nb > 1e-4 {
                    for p in 0..12 {
                        seg_bass[p] /= nb;
                    }
                }
                score_tonal_states(
                    &sharp_seg_harm,
                    &seg_bass,
                    &templates,
                    main_key,
                    &mut seg_scores,
                );
                let pooled_conf = calibrated_confidence(st, &seg_scores);
                for b in seg_start..seg_end {
                    beat_confs[b] = beat_confs[b].max(pooled_conf);
                }
            }
        }
        seg_start = seg_end;
    }

    let mut beat_results = Vec::with_capacity(total_beats);
    let mut last_chord_symbol = String::new();

    for k in 0..total_beats {
        let bar_index = k / bpb;
        let beat_index = k % bpb;
        let (t_start, t_end) = beat_times[k];
        let state = beat_states[k];

        let (root, quality, chord_name, chord_symbol) = if state == NC_STATE {
            (0usize, "nc".to_string(), String::new(), String::new())
        } else {
            let r = state / CHORD_PROFILES.len();
            let p_idx = state % CHORD_PROFILES.len();
            let prof = &CHORD_PROFILES[p_idx];
            let slash = detect_slash_bass(&beat_bass[k], r, prof);
            let (c_name, c_sym) = format_chord_labels(r, prof, slash, prefer_flats);
            (r, prof.profile_type.to_string(), c_name, c_sym)
        };

        let is_change = !chord_symbol.is_empty() && chord_symbol != last_chord_symbol;
        if !chord_symbol.is_empty() && is_change {
            last_chord_symbol = chord_symbol.clone();
        } else if chord_symbol.is_empty() {
            last_chord_symbol.clear();
        }

        // Regla estricta: en el reporte por pulso solo se emite el texto del acorde en el beat exacto donde cambia
        let (emitted_name, emitted_symbol) = if is_change {
            (chord_name, chord_symbol)
        } else {
            (String::new(), String::new())
        };

        beat_results.push(BeatChordAnalysis {
            bar_index,
            beat_index,
            start_time: (t_start * 100.0).round() / 100.0,
            end_time: (t_end * 100.0).round() / 100.0,
            root_mod: root,
            quality,
            chord_name: emitted_name,
            chord_symbol: emitted_symbol,
            is_chord_change: is_change,
            confidence: beat_confs[k],
        });
    }

    beat_results
}

/// Genera segmentos `DetectedChordSegment` cuantizados estrictamente sobre la rejilla de beats (`first_beat_offset + k * spb`).
/// Si el audio es más corto que 2 pulsos, cae de forma segura a `segment_chords_with_mask`.
pub fn segment_chords_on_beats(
    chromagram: &[[f32; 12]],
    bass_chromagram: &[[f32; 12]],
    harmony_chromagram: &[[f32; 12]],
    active_mask: &[bool],
    hop_size: usize,
    sample_rate: f32,
    bpm_exact: f32,
    first_beat_offset: f32,
    main_key: &KeyDetectionResult,
    total_audio_duration: f32,
) -> Vec<DetectedChordSegment> {
    let spb = 60.0 / bpm_exact.clamp(30.0, 300.0);
    if total_audio_duration < spb * 1.75 || chromagram.is_empty() {
        return segment_chords_with_mask(
            chromagram,
            bass_chromagram,
            harmony_chromagram,
            active_mask,
            hop_size,
            sample_rate,
            main_key,
            Some(total_audio_duration),
        );
    }

    let beat_analyses = detect_beat_aligned_chords_with_mask(
        chromagram,
        bass_chromagram,
        harmony_chromagram,
        active_mask,
        hop_size,
        sample_rate,
        bpm_exact,
        first_beat_offset,
        4,
        main_key,
    );

    if beat_analyses.is_empty() {
        return segment_chords_with_mask(
            chromagram,
            bass_chromagram,
            harmony_chromagram,
            active_mask,
            hop_size,
            sample_rate,
            main_key,
            Some(total_audio_duration),
        );
    }

    let prefer_flats = key_prefers_flats(main_key);
    let frame_duration = (hop_size as f32) / sample_rate;
    let mut segments = Vec::new();

    // Si existe tramo previo a `first_beat_offset` (> 60 ms), verificar si es realmente silencio (`nc`)
    // o si el primer acorde ya estaba sonando desde 0.0s (evitando insertar un falso N.C. sobre música activa).
    let mut merge_intro_into_first_beat = false;
    if first_beat_offset >= 0.06 {
        let intro_end_f =
            ((first_beat_offset / frame_duration).ceil() as usize).clamp(1, chromagram.len());
        let intro_active = active_mask[0..intro_end_f].iter().filter(|&&a| a).count();
        if intro_active * 3 < intro_end_f {
            segments.push(DetectedChordSegment {
                start_time: 0.0,
                end_time: (first_beat_offset * 100.0).round() / 100.0,
                root_mod: 0,
                quality: "nc".to_string(),
                chord_name: "Sin Acorde".to_string(),
                chord_symbol: "N.C.".to_string(),
                note_mods: Vec::new(),
                playback_midis: Vec::new(),
                confidence: 0.90,
            });
        } else {
            merge_intro_into_first_beat = true;
        }
    }

    // Agrupar beats consecutivos pertenecientes al mismo acorde (un nuevo grupo nace solo cuando `is_chord_change` o pasa a `nc`)
    let mut grp_start_idx = 0usize;
    for k in 1..=beat_analyses.len() {
        let boundary = if k == beat_analyses.len() {
            true
        } else {
            let prev_nc = beat_analyses[k - 1].quality == "nc";
            let curr_nc = beat_analyses[k].quality == "nc";
            beat_analyses[k].is_chord_change || (prev_nc != curr_nc)
        };

        if boundary {
            let first_b = &beat_analyses[grp_start_idx];
            let last_b = &beat_analyses[k - 1];
            let seg_start = if grp_start_idx == 0 && merge_intro_into_first_beat {
                0.0
            } else {
                first_b.start_time
            };
            let seg_end = if k == beat_analyses.len() {
                ((total_audio_duration.max(last_b.end_time)) * 100.0).round() / 100.0
            } else {
                last_b.end_time
            };

            let avg_conf = (beat_analyses[grp_start_idx..k]
                .iter()
                .map(|b| b.confidence)
                .sum::<f32>()
                / ((k - grp_start_idx) as f32)
                * 100.0)
                .round()
                / 100.0;

            if first_b.quality == "nc" {
                segments.push(DetectedChordSegment {
                    start_time: seg_start,
                    end_time: seg_end,
                    root_mod: 0,
                    quality: "nc".to_string(),
                    chord_name: "Sin Acorde".to_string(),
                    chord_symbol: "N.C.".to_string(),
                    note_mods: Vec::new(),
                    playback_midis: Vec::new(),
                    confidence: avg_conf,
                });
            } else {
                let root = first_b.root_mod;
                let prof = CHORD_PROFILES
                    .iter()
                    .find(|p| p.profile_type == first_b.quality)
                    .unwrap_or(&CHORD_PROFILES[0]);

                let f_start =
                    ((seg_start / frame_duration).floor() as usize).min(chromagram.len() - 1);
                let f_end = ((seg_end / frame_duration).ceil() as usize)
                    .clamp(f_start + 1, chromagram.len());
                let mut avg_bass = [0.0f32; 12];
                let mut cnt = 0.0f32;
                for f in f_start..f_end {
                    if active_mask[f] {
                        for p in 0..12 {
                            avg_bass[p] += bass_chromagram[f][p];
                        }
                        cnt += 1.0;
                    }
                }
                if cnt > 0.0 {
                    for p in 0..12 {
                        avg_bass[p] /= cnt;
                    }
                }

                let slash = detect_slash_bass(&avg_bass, root, prof);
                let (c_name, c_sym) = format_chord_labels(root, prof, slash, prefer_flats);
                let (note_mods, playback_midis) = build_note_lists(root, prof, slash);

                segments.push(DetectedChordSegment {
                    start_time: seg_start,
                    end_time: seg_end,
                    root_mod: root,
                    quality: prof.profile_type.to_string(),
                    chord_name: c_name,
                    chord_symbol: c_sym,
                    note_mods,
                    playback_midis,
                    confidence: avg_conf,
                });
            }

            grp_start_idx = k;
        }
    }

    segments
}

/// Firma pública compatible retroactivamente (asume 4 tiempos por compás).
pub fn detect_beat_aligned_chords(
    chromagram: &[[f32; 12]],
    bass_chromagram: &[[f32; 12]],
    harmony_chromagram: &[[f32; 12]],
    hop_size: usize,
    sample_rate: f32,
    bpm: f32,
    start_offset: f32,
    main_key: &KeyDetectionResult,
) -> Vec<BeatChordAnalysis> {
    let active_mask: Vec<bool> = chromagram
        .iter()
        .enumerate()
        .map(|(i, c)| {
            let sum_c: f32 = c.iter().map(|v| v.abs()).sum();
            let sum_h: f32 = harmony_chromagram[i].iter().map(|v| v.abs()).sum();
            sum_c > 1e-4 || sum_h > 1e-4
        })
        .collect();

    detect_beat_aligned_chords_with_mask(
        chromagram,
        bass_chromagram,
        harmony_chromagram,
        &active_mask,
        hop_size,
        sample_rate,
        bpm,
        start_offset,
        4,
        main_key,
    )
}
