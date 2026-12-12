use super::types::KeyDetectionResult;

const KRUMHANSL_MAJOR: [f32; 12] = [
    6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88,
];
const KRUMHANSL_MINOR: [f32; 12] = [
    6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17,
];

const TEMPERLEY_MAJOR: [f32; 12] = [5.0, 2.0, 3.5, 2.0, 4.5, 4.0, 2.0, 4.5, 2.0, 3.5, 1.5, 4.0];
const TEMPERLEY_MINOR: [f32; 12] = [5.0, 2.0, 3.5, 4.5, 2.0, 4.0, 2.0, 4.5, 3.5, 2.0, 1.5, 4.0];

const NOTE_NAMES_LAT_FLAT: [&str; 12] = [
    "Do", "Re♭", "Re", "Mi♭", "Mi", "Fa", "Sol♭", "Sol", "La♭", "La", "Si♭", "Si",
];
const NOTE_NAMES_LAT_SHARP: [&str; 12] = [
    "Do", "Do♯", "Re", "Re♯", "Mi", "Fa", "Fa♯", "Sol", "Sol♯", "La", "La♯", "Si",
];
const NOTE_NAMES_ALE_FLAT: [&str; 12] = [
    "C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B",
];
const NOTE_NAMES_ALE_SHARP: [&str; 12] = [
    "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B",
];

/// Tónicas reales cerrando fuelle en `Cinco Letras (offset = 0)`:
/// Row 1 = Si♭ (10), Row 2 = Mi♭ (3), Row 3 = La♭ (8).
/// Coincide exactamente con `AccordionData.baseCincoLetrasTreble` y `TuningRegistry.defaultTunings`.
const CINCO_LETRAS_BASE_TONICS: [usize; 3] = [10, 3, 8];

/// Catálogo completo sincronizado 1:1 con `TuningRegistry.defaultTunings` en Flutter.
const TUNING_CATALOG: [(&str, i32); 9] = [
    ("Cinco Letras (Bb - Eb - Ab)", 0),
    ("Rey Vallenato (G - C - F)", -3),
    ("Guacamayo (A - D - G)", -1),
    ("Simila (B - E - A)", 1),
    ("Cuatro Letras (F - Bb - Eb)", -5),
    ("Sabanera (C - F - Bb)", 2),
    ("Anisada (E - A - D)", -7),
    ("Lluvia (C# - F# - B)", 3),
    ("Colibrí (D - G - C)", 4),
];

pub fn detect_global_key(global_chroma: &[f32; 12]) -> KeyDetectionResult {
    let total_energy: f32 = global_chroma.iter().sum();
    if total_energy <= 1e-6 {
        return KeyDetectionResult {
            root_mod: 0,
            mode: "major".to_string(),
            key_name_lat: "Do Mayor".to_string(),
            key_name_ale: "C Major".to_string(),
            recommended_tuning: "Rey Vallenato (G - C - F)".to_string(),
            recommended_offset: -3,
            recommended_row: "row2".to_string(),
            correlation: 0.0,
        };
    }

    let mut best_score = -f32::INFINITY;
    let mut best_root = 0usize;
    let mut best_mode = "major";

    for r in 0..12 {
        let mut rotated = [0.0f32; 12];
        for i in 0..12 {
            rotated[i] = global_chroma[(i + r) % 12];
        }

        let score_krum_maj = pearson_correlation(&rotated, &KRUMHANSL_MAJOR);
        let score_krum_min = pearson_correlation(&rotated, &KRUMHANSL_MINOR);
        let score_temp_maj = pearson_correlation(&rotated, &TEMPERLEY_MAJOR);
        let score_temp_min = pearson_correlation(&rotated, &TEMPERLEY_MINOR);

        let combined_maj = 0.55 * score_krum_maj + 0.45 * score_temp_maj;
        let combined_min = 0.55 * score_krum_min + 0.45 * score_temp_min;

        let sum_rot = rotated.iter().sum::<f32>().max(1e-6);
        let maj_triad_share = (rotated[0] + rotated[4] + rotated[7]) / sum_rot;
        // En modo menor contemplar también sensible (grado 11, menor armónica V7) además de tríada menor
        let min_triad_share = (rotated[0] + rotated[3] + rotated[7] + 0.25 * rotated[11]) / sum_rot;

        let total_score_maj = combined_maj + (maj_triad_share * 0.14);
        let total_score_min = combined_min + (min_triad_share * 0.14);

        if total_score_maj > best_score {
            best_score = total_score_maj;
            best_root = r;
            best_mode = "major";
        }
        if total_score_min > best_score {
            best_score = total_score_min;
            best_root = r;
            best_mode = "minor";
        }
    }

    let prefer_flats = if best_mode == "minor" {
        matches!(best_root, 2 | 7 | 0 | 5 | 10 | 3)
    } else {
        matches!(best_root, 5 | 10 | 3 | 8 | 1 | 6)
    };

    let root_lat = if prefer_flats {
        NOTE_NAMES_LAT_FLAT[best_root]
    } else {
        NOTE_NAMES_LAT_SHARP[best_root]
    };
    let root_ale = if prefer_flats {
        NOTE_NAMES_ALE_FLAT[best_root]
    } else {
        NOTE_NAMES_ALE_SHARP[best_root]
    };
    let mode_label_lat = if best_mode == "major" {
        "Mayor"
    } else {
        "Menor"
    };
    let mode_label_ale = if best_mode == "major" {
        "Major"
    } else {
        "Minor"
    };

    let (tuning_name, offset, row_key) = recommend_accordion_tuning(best_root, best_mode);

    KeyDetectionResult {
        root_mod: best_root,
        mode: best_mode.to_string(),
        key_name_lat: format!("{} {}", root_lat, mode_label_lat),
        key_name_ale: format!("{} {}", root_ale, mode_label_ale),
        recommended_tuning: tuning_name,
        recommended_offset: offset,
        recommended_row: row_key,
        correlation: (best_score.clamp(0.0, 1.0) * 100.0).round() / 100.0,
    }
}

/// Recomienda la afinación e hilera óptimas usando offsets reales de `TuningRegistry`.
/// - En modo menor busca la hilera correspondiente a su relativo mayor (`(root_mod + 3) % 12`),
///   práctica estándar en el acordeón vallenato (p. ej. Do menor en la hilera Mi♭ de Cinco Letras).
/// - Prioriza la hilera central (`row2`) por ofrecer IV en `row3` y V en `row1`.
pub fn recommend_accordion_tuning(root_mod: usize, mode: &str) -> (String, i32, String) {
    let target_major_tonic = if mode == "minor" {
        (root_mod + 3) % 12
    } else {
        root_mod % 12
    };

    // 1ª pasada: buscar coincidencia exacta en la hilera central (`row2`) en orden de popularidad vallenata
    for &(name, offset) in &TUNING_CATALOG {
        let r2 = (CINCO_LETRAS_BASE_TONICS[1] as i32 + offset).rem_euclid(12) as usize;
        if target_major_tonic == r2 {
            return (name.to_string(), offset, "row2".to_string());
        }
    }

    // 2ª pasada: buscar en `row3` (adentro) o `row1` (afuera) de las afinaciones principales
    for &(name, offset) in &TUNING_CATALOG {
        let r3 = (CINCO_LETRAS_BASE_TONICS[2] as i32 + offset).rem_euclid(12) as usize;
        if target_major_tonic == r3 {
            return (name.to_string(), offset, "row3".to_string());
        }
        let r1 = (CINCO_LETRAS_BASE_TONICS[0] as i32 + offset).rem_euclid(12) as usize;
        if target_major_tonic == r1 {
            return (name.to_string(), offset, "row1".to_string());
        }
    }

    (
        "Cinco Letras (Bb - Eb - Ab)".to_string(),
        0,
        "row2".to_string(),
    )
}

fn pearson_correlation(x: &[f32; 12], y: &[f32; 12]) -> f32 {
    let mean_x: f32 = x.iter().sum::<f32>() / 12.0;
    let mean_y: f32 = y.iter().sum::<f32>() / 12.0;

    let mut num = 0.0f32;
    let mut den_x = 0.0f32;
    let mut den_y = 0.0f32;

    for i in 0..12 {
        let dx = x[i] - mean_x;
        let dy = y[i] - mean_y;
        num += dx * dy;
        den_x += dx * dx;
        den_y += dy * dy;
    }

    let den = (den_x * den_y).sqrt();
    if den < 1e-9 {
        0.0
    } else {
        num / den
    }
}
