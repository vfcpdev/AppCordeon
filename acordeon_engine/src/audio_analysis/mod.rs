pub mod bpm;
pub mod chords;
pub mod chroma;
pub mod decoder;
pub mod fft;
pub mod key;
pub mod types;

use std::sync::{Mutex, OnceLock};

use bpm::detect_bpm;
use chords::{detect_beat_aligned_chords_with_mask, segment_chords_with_mask};
use chroma::{extract_multires_chromagrams, ExtractedChromagrams};
use decoder::decode_audio_bytes;
use key::detect_global_key;
use types::{AudioAnalysisReport, BeatAlignedChordsReport, KeyDetectionResult};

/// Características cromáticas en caché del último archivo analizado en memoria nativa Rust,
/// permitiendo recalcular acordes por compás en < 1 ms al calibrar BPM o `start_offset`.
struct CachedAudioFeatures {
    sample_rate: f32,
    hop_size: usize,
    bpm: i32,
    main_key: KeyDetectionResult,
    chromagrams: ExtractedChromagrams,
}

static LAST_ANALYSIS_CACHE: OnceLock<Mutex<Option<CachedAudioFeatures>>> = OnceLock::new();

fn analysis_cache() -> &'static Mutex<Option<CachedAudioFeatures>> {
    LAST_ANALYSIS_CACHE.get_or_init(|| Mutex::new(None))
}

/// Decodifica bytes crudos de un archivo de audio (MP3, WAV, FLAC, OGG, M4A/AAC) con `symphonia`
/// y ejecuta el pipeline completo de análisis armónico multirresolución + Viterbi.
pub fn analyze_encoded_audio(encoded_bytes: &[u8]) -> Result<String, String> {
    let decoded = decode_audio_bytes(encoded_bytes)?;
    analyze_audio_internal(
        &decoded.samples,
        decoded.sample_rate,
        true,
        "Rust Native DSP (Symphonia + MultiRes HPCP + Viterbi)",
    )
}

/// Analiza un flujo de audio PCM mono Float32 y devuelve el reporte armónico en JSON.
///
/// # Tripla de Hoare:
/// - {P}: `channel_data.len() >= 4096 && sample_rate > 0.0 && sample_rate.is_finite()`.
/// - {Q}: JSON válido o `Err(...)` — nunca pánico ni valores `NaN`/`Inf`.
pub fn analyze_audio(channel_data: &[f32], sample_rate: f32) -> Result<String, String> {
    analyze_audio_internal(
        channel_data,
        sample_rate,
        true,
        "Rust Native DSP (MultiRes HPCP + Viterbi)",
    )
}

fn analyze_audio_internal(
    channel_data: &[f32],
    sample_rate: f32,
    store_cache: bool,
    engine_label: &str,
) -> Result<String, String> {
    let window_size = 4096usize;
    let hop_size = 2048usize;

    if !sample_rate.is_finite() || sample_rate <= 0.0 {
        return Err("La frecuencia de muestreo debe ser finita y estrictamente positiva.".to_string());
    }

    if channel_data.len() < window_size {
        return Err("El audio es demasiado corto para análisis espectral (mínimo 4096 muestras).".to_string());
    }

    let duration = (channel_data.len() as f32) / sample_rate;
    if !duration.is_finite() || duration <= 0.0 {
        return Err("Duración de audio inválida.".to_string());
    }

    let extracted = extract_multires_chromagrams(channel_data, sample_rate, window_size, hop_size);
    if extracted.combined.is_empty() {
        return Err("El audio no contiene suficientes frames para análisis.".to_string());
    }

    // 1. Detección automática de BPM con prior perceptual
    let bpm = detect_bpm(channel_data, sample_rate);

    // 2. Detección de tonalidad global y afinación acordeonística sincronizada
    let main_key = detect_global_key(&extracted.global_chroma_sum);

    // 3. Segmentación armónica óptima mediante plantillas calibradas + Viterbi HMM
    let chords = segment_chords_with_mask(
        &extracted.combined,
        &extracted.bass,
        &extracted.harmony,
        &extracted.active_mask,
        hop_size,
        sample_rate,
        &main_key,
        Some(duration),
    );

    if store_cache {
        if let Ok(mut guard) = analysis_cache().lock() {
            *guard = Some(CachedAudioFeatures {
                sample_rate,
                hop_size,
                bpm,
                main_key: main_key.clone(),
                chromagrams: extracted,
            });
        }
    }

    let report = AudioAnalysisReport {
        duration: (duration * 100.0).round() / 100.0,
        bpm,
        main_key,
        chords,
        chromagram: Vec::new(), // Evita serializar ~600 KB de JSON descartado por Dart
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
        bpm.clamp(30.0, 300.0)
    } else {
        cached.bpm as f32
    };
    let clean_offset = if start_offset.is_finite() {
        start_offset.max(0.0)
    } else {
        0.0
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

    serde_json::to_string(&report).map_err(|e| format!("Error serializando reporte por compás: {}", e))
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
        return Err("La frecuencia de muestreo debe ser finita y estrictamente positiva.".to_string());
    }

    if channel_data.len() < window_size {
        return Err("El audio es demasiado corto para análisis espectral (mínimo 4096 muestras).".to_string());
    }

    let extracted = extract_multires_chromagrams(channel_data, sample_rate, window_size, hop_size);
    if extracted.combined.is_empty() {
        return Err("El audio no contiene suficientes frames para análisis.".to_string());
    }

    let main_key = detect_global_key(&extracted.global_chroma_sum);
    let effective_bpm = if bpm.is_finite() && bpm > 0.0 {
        bpm.clamp(30.0, 300.0)
    } else {
        detect_bpm(channel_data, sample_rate) as f32
    };
    let clean_offset = if start_offset.is_finite() {
        start_offset.max(0.0)
    } else {
        0.0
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
