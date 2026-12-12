pub mod bpm;
pub mod chord_mlp;
pub mod chords;
pub mod chroma;
pub mod decoder;
pub mod fft;
pub mod key;
pub mod melody_transcriber;
pub mod musicxml_exporter;
pub mod stem_separator;
pub mod types;

use std::sync::{Mutex, OnceLock};

use bpm::{detect_beat_grid, detect_dynamic_beat_times};
use chords::{detect_beat_aligned_chords_with_mask, segment_chords_on_beats};
use chroma::{extract_multires_chromagrams, ExtractedChromagrams};
use decoder::decode_audio_bytes;
use key::detect_global_key;
use melody_transcriber::transcribe_accordion_melody;
use musicxml_exporter::build_musicxml_score;
use stem_separator::{isolate_accordion_signal, AccordionIsolationMode};
use types::{AudioAnalysisReport, BeatAlignedChordsReport, KeyDetectionResult};

/// Estado en caché del último archivo analizado en memoria nativa Rust (incluye audio estéreo/mono
/// para transcripción melódica posterior sin re-decodificar el contenedor).
struct CachedAudioFeatures {
    raw_mono: Vec<f32>,
    stereo_left: Option<Vec<f32>>,
    stereo_right: Option<Vec<f32>>,
    sample_rate: f32,
    hop_size: usize,
    bpm_rounded: i32,
    bpm_exact: f32,
    first_beat_offset: f32,
    beat_times: Vec<f64>,
    main_key: KeyDetectionResult,
    chromagrams: ExtractedChromagrams,
}

static LAST_ANALYSIS_CACHE: OnceLock<Mutex<Option<CachedAudioFeatures>>> = OnceLock::new();

fn analysis_cache() -> &'static Mutex<Option<CachedAudioFeatures>> {
    LAST_ANALYSIS_CACHE.get_or_init(|| Mutex::new(None))
}

/// Retorna los tiempos dinámicos de pulso (`beat_times` en segundos) del último audio analizado.
pub fn last_detected_beat_times() -> Vec<f64> {
    if let Ok(guard) = analysis_cache().lock() {
        if let Some(cached) = guard.as_ref() {
            return cached.beat_times.clone();
        }
    }
    Vec::new()
}

/// Decodifica bytes crudos de un archivo de audio (MP3, WAV, FLAC, OGG, M4A/AAC) con `symphonia`
/// y ejecuta el análisis armónico cuantizado estrictamente al beat.
pub fn analyze_encoded_audio(encoded_bytes: &[u8]) -> Result<String, String> {
    let decoded = decode_audio_bytes(encoded_bytes)?;
    analyze_audio_full(
        &decoded.mono,
        decoded.stereo_left,
        decoded.stereo_right,
        decoded.sample_rate,
        true,
        "Rust Native DSP (Symphonia + Beat-Quantized Viterbi)",
    )
}

/// Analiza un flujo de audio PCM mono Float32 y devuelve el reporte armónico cuantizado al beat en JSON.
pub fn analyze_audio(channel_data: &[f32], sample_rate: f32) -> Result<String, String> {
    analyze_audio_full(
        channel_data,
        None,
        None,
        sample_rate,
        true,
        "Rust Native DSP (Beat-Quantized Viterbi)",
    )
}

fn analyze_audio_full(
    channel_data: &[f32],
    stereo_left: Option<Vec<f32>>,
    stereo_right: Option<Vec<f32>>,
    sample_rate: f32,
    store_cache: bool,
    engine_label: &str,
) -> Result<String, String> {
    let window_size = 4096usize;
    let hop_size = 2048usize;

    if !sample_rate.is_finite() || sample_rate <= 0.0 {
        return Err(
            "La frecuencia de muestreo debe ser finita y estrictamente positiva.".to_string(),
        );
    }

    if channel_data.len() < window_size {
        return Err(
            "El audio es demasiado corto para análisis espectral (mínimo 4096 muestras)."
                .to_string(),
        );
    }

    let duration = (channel_data.len() as f32) / sample_rate;
    if !duration.is_finite() || duration <= 0.0 {
        return Err("Duración de audio inválida.".to_string());
    }

    let extracted = extract_multires_chromagrams(channel_data, sample_rate, window_size, hop_size);
    if extracted.combined.is_empty() {
        return Err("El audio no contiene suficientes frames para análisis.".to_string());
    }

    // 1. Detección automática de BPM exacto, fase y tiempos dinámicos de cada pulso (tempo irregular)
    let beat_grid = detect_beat_grid(channel_data, sample_rate);
    let beat_times = detect_dynamic_beat_times(channel_data, sample_rate, beat_grid);

    // 2. Detección de tonalidad global y afinación acordeonística sincronizada
    let main_key = detect_global_key(&extracted.global_chroma_sum);

    // 3. Segmentación armónica nacida estrictamente sobre los beats detectados
    let chords = segment_chords_on_beats(
        &extracted.combined,
        &extracted.bass,
        &extracted.harmony,
        &extracted.active_mask,
        hop_size,
        sample_rate,
        beat_grid.bpm_exact,
        beat_grid.first_beat_offset,
        &main_key,
        duration,
    );

    if store_cache {
        if let Ok(mut guard) = analysis_cache().lock() {
            *guard = Some(CachedAudioFeatures {
                raw_mono: channel_data.to_vec(),
                stereo_left,
                stereo_right,
                sample_rate,
                hop_size,
                bpm_rounded: beat_grid.bpm_rounded,
                bpm_exact: beat_grid.bpm_exact,
                first_beat_offset: beat_grid.first_beat_offset,
                beat_times,
                main_key: main_key.clone(),
                chromagrams: extracted,
            });
        }
    }

    let report = AudioAnalysisReport {
        duration: (duration * 100.0).round() / 100.0,
        bpm: beat_grid.bpm_rounded,
        bpm_exact: beat_grid.bpm_exact,
        first_beat_offset: beat_grid.first_beat_offset,
        main_key,
        chords,
        chromagram: Vec::new(),
        engine: engine_label.to_string(),
    };

    serde_json::to_string(&report).map_err(|e| format!("Error serializando reporte: {}", e))
}

/// Re-evalúa instantáneamente los acordes alineados a compases usando el cromagrama en caché del último archivo cargado.
pub fn analyze_beat_chords_cached(
    bpm: f32,
    start_offset: f32,
    beats_per_bar: usize,
) -> Result<String, String> {
    let guard = analysis_cache()
        .lock()
        .map_err(|_| "No se pudo bloquear el caché de análisis en Rust.".to_string())?;

    let cached = guard
        .as_ref()
        .ok_or_else(|| "No hay ningún archivo analizado en caché.".to_string())?;

    let effective_bpm = if bpm.is_finite() && bpm > 0.0 {
        // Si el llamador envía el BPM redondeado del mismo análisis, preservar `bpm_exact` para evitar deriva
        if (bpm - (cached.bpm_rounded as f32)).abs() < 0.01 {
            cached.bpm_exact
        } else {
            bpm.clamp(30.0, 300.0)
        }
    } else {
        cached.bpm_exact
    };

    let clean_offset = if start_offset.is_finite() && start_offset >= 0.0 {
        start_offset
    } else {
        cached.first_beat_offset
    };
    let bpb = beats_per_bar.clamp(1, 12);

    let beat_chords = detect_beat_aligned_chords_with_mask(
        &cached.chromagrams.combined,
        &cached.chromagrams.bass,
        &cached.chromagrams.harmony,
        &cached.chromagrams.active_mask,
        cached.hop_size,
        cached.sample_rate,
        effective_bpm,
        clean_offset,
        bpb,
        &cached.main_key,
    );

    let total_changes = beat_chords.iter().filter(|b| b.is_chord_change).count();

    let report = BeatAlignedChordsReport {
        bpm: effective_bpm,
        start_offset: clean_offset,
        beats_per_bar: bpb,
        total_changes,
        beat_chords,
    };

    serde_json::to_string(&report)
        .map_err(|e| format!("Error serializando reporte por compás: {}", e))
}

/// Analiza un flujo de audio PCM mono Float32 sincronizado a compases con BPM y Start Offset dados.
pub fn analyze_beat_chords(
    channel_data: &[f32],
    sample_rate: f32,
    bpm: f32,
    start_offset: f32,
) -> Result<String, String> {
    let window_size = 4096usize;
    let hop_size = 2048usize;

    if !sample_rate.is_finite() || sample_rate <= 0.0 {
        return Err(
            "La frecuencia de muestreo debe ser finita y estrictamente positiva.".to_string(),
        );
    }

    if channel_data.len() < window_size {
        return Err(
            "El audio es demasiado corto para análisis espectral (mínimo 4096 muestras)."
                .to_string(),
        );
    }

    let extracted = extract_multires_chromagrams(channel_data, sample_rate, window_size, hop_size);
    if extracted.combined.is_empty() {
        return Err("El audio no contiene suficientes frames para análisis.".to_string());
    }

    let main_key = detect_global_key(&extracted.global_chroma_sum);
    let beat_grid = detect_beat_grid(channel_data, sample_rate);
    let effective_bpm = if bpm.is_finite() && bpm > 0.0 {
        bpm.clamp(30.0, 300.0)
    } else {
        beat_grid.bpm_exact
    };
    let clean_offset = if start_offset.is_finite() {
        start_offset.max(0.0)
    } else {
        beat_grid.first_beat_offset
    };

    let beat_chords = detect_beat_aligned_chords_with_mask(
        &extracted.combined,
        &extracted.bass,
        &extracted.harmony,
        &extracted.active_mask,
        hop_size,
        sample_rate,
        effective_bpm,
        clean_offset,
        4,
        &main_key,
    );

    let total_changes = beat_chords.iter().filter(|b| b.is_chord_change).count();

    let report = BeatAlignedChordsReport {
        bpm: effective_bpm,
        start_offset: clean_offset,
        beats_per_bar: 4,
        total_changes,
        beat_chords,
    };

    serde_json::to_string(&report).map_err(|e| format!("Error serializando reporte: {}", e))
}

/// Extrae la melodía del acordeón a partir del archivo actualmente en caché y devuelve la partitura MusicXML 4.0 completa.
/// - `vocal_suppression == false`: modo rápido instrumental/solista (HPSS + pasa-banda).
/// - `vocal_suppression == true`: modo mezcla comercial con voz (HPSS + supresión vocal Mid/Side + bloqueo de fase de lengüeta).
pub fn export_cached_musicxml(
    bpm: f32,
    start_offset: f32,
    tuning_offset: Option<i32>,
    vocal_suppression: bool,
    title: &str,
) -> Result<String, String> {
    // Clonar datos necesarios liberando pronto el Mutex para no bloquear llamadas concurrentes
    let (mono, left, right, sr, hop, eff_bpm, eff_offset, main_key, comb, bass, harm, mask) = {
        let guard = analysis_cache()
            .lock()
            .map_err(|_| "No se pudo acceder al caché de audio en Rust.".to_string())?;
        let cached = guard.as_ref().ok_or_else(|| {
            "Primero analiza un archivo de audio antes de exportar la partitura.".to_string()
        })?;

        let use_bpm = if bpm.is_finite() && bpm > 0.0 {
            if (bpm - (cached.bpm_rounded as f32)).abs() < 0.01 {
                cached.bpm_exact
            } else {
                bpm.clamp(30.0, 300.0)
            }
        } else {
            cached.bpm_exact
        };
        let use_offset = if start_offset.is_finite() && start_offset >= 0.0 {
            start_offset
        } else {
            cached.first_beat_offset
        };

        (
            cached.raw_mono.clone(),
            cached.stereo_left.clone(),
            cached.stereo_right.clone(),
            cached.sample_rate,
            cached.hop_size,
            use_bpm,
            use_offset,
            cached.main_key.clone(),
            cached.chromagrams.combined.clone(),
            cached.chromagrams.bass.clone(),
            cached.chromagrams.harmony.clone(),
            cached.chromagrams.active_mask.clone(),
        )
    };

    let mode = if vocal_suppression {
        AccordionIsolationMode::FullMixVocalSuppression
    } else {
        AccordionIsolationMode::Instrumental
    };

    let isolated = isolate_accordion_signal(&mono, left.as_deref(), right.as_deref(), sr, mode);
    let eff_tuning_offset = tuning_offset.unwrap_or(main_key.recommended_offset);
    let notes = transcribe_accordion_melody(&isolated, sr, eff_tuning_offset);

    let beat_chords = detect_beat_aligned_chords_with_mask(
        &comb, &bass, &harm, &mask, hop, sr, eff_bpm, eff_offset, 4, &main_key,
    );

    Ok(build_musicxml_score(
        title,
        eff_bpm,
        4,
        eff_offset,
        &main_key,
        &beat_chords,
        &notes,
    ))
}

/// Pipeline autónomo de un solo paso: decodifica bytes de audio (MP3/WAV/FLAC/OGG/M4A),
/// aísla el acordeón (modo instrumental o supresión vocal), transcribe melodía + acordes al beat y genera MusicXML 4.0.
pub fn transcribe_encoded_to_musicxml(
    encoded_bytes: &[u8],
    bpm: f32,
    start_offset: f32,
    tuning_offset: Option<i32>,
    vocal_suppression: bool,
    title: &str,
) -> Result<String, String> {
    let _ = analyze_encoded_audio(encoded_bytes)?;
    export_cached_musicxml(bpm, start_offset, tuning_offset, vocal_suppression, title)
}
