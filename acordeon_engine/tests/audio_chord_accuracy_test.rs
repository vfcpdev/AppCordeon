use std::f32::consts::PI;

use acordeon_engine::audio_analysis::key::recommend_accordion_tuning;
use acordeon_engine::audio_analysis::types::{AudioAnalysisReport, BeatAlignedChordsReport};
use acordeon_engine::audio_analysis::{
    analyze_audio, analyze_beat_chords_cached, analyze_encoded_audio,
};
use acordeon_engine::chord_detector::detect_chord_from_notes;
use acordeon_engine::{acordeon_analyze_audio_ffi, acordeon_free_string};
use std::ffi::CStr;

fn midi_to_hz(midi: i32) -> f32 {
    440.0 * 2.0f32.powf((midi as f32 - 69.0) / 12.0)
}

/// Sintetiza una nota con timbre rico en armónicos de lengüeta libre de acordeón (1f..7f).
fn add_reed_note(buf: &mut [f32], sample_rate: f32, midi: i32, amp: f32) {
    let f0 = midi_to_hz(midi);
    let nyquist = sample_rate * 0.48;
    let harmonics: [(f32, f32); 7] = [
        (1.0, 1.00),
        (2.0, 0.65),
        (3.0, 0.42),
        (4.0, 0.28),
        (5.0, 0.26),
        (6.0, 0.16),
        (7.0, 0.15),
    ];

    for (i, sample) in buf.iter_mut().enumerate() {
        let t = (i as f32) / sample_rate;
        let mut s = 0.0f32;
        for &(h, w) in &harmonics {
            let fh = f0 * h;
            if fh < nyquist {
                s += w * (2.0 * PI * fh * t).sin();
            }
        }
        *sample += amp * 0.18 * s;
    }
}

/// Añade pulsos percusivos deterministas de banda ancha (simulando golpes de caja y raspado de guacharaca).
fn add_percussion_grid(buf: &mut [f32], sample_rate: f32, bpm: f32, level: f32) {
    let spb = 60.0 / bpm;
    let sub_step = (spb * 0.5 * sample_rate) as usize; // Corcheas
    if sub_step == 0 {
        return;
    }

    let mut lcg: u32 = 0x1234_5678;
    let burst_len = (0.018 * sample_rate) as usize; // 18 ms por golpe

    let mut pos = 0usize;
    while pos < buf.len() {
        for k in 0..burst_len.min(buf.len() - pos) {
            lcg = lcg.wrapping_mul(1664525).wrapping_add(1013904223);
            let noise = ((lcg >> 16) as f32 / 32768.0) - 1.0;
            let env = (-4.0 * (k as f32) / (burst_len as f32)).exp();
            buf[pos + k] += level * env * noise;
        }
        pos += sub_step;
    }
}

/// Construye un archivo WAV válido de 24-bit estéreo con un chunk `JUNK` previo a `data` (formato real de DAW).
fn encode_wav_24bit_stereo_with_junk(mono: &[f32], sample_rate: u32) -> Vec<u8> {
    let channels: u16 = 2;
    let bits_per_sample: u16 = 24;
    let bytes_per_sample = (bits_per_sample / 8) as u32;
    let block_align = (channels as u32) * bytes_per_sample;
    let byte_rate = sample_rate * block_align;
    let data_size = (mono.len() as u32) * block_align;
    let junk_payload = [0u8; 28]; // Desplaza el inicio de `data` muy lejos del byte 44
    let riff_size = 4 + (8 + 16) + (8 + junk_payload.len() as u32) + (8 + data_size);

    let mut out = Vec::with_capacity((riff_size + 8) as usize);
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&riff_size.to_le_bytes());
    out.extend_from_slice(b"WAVE");

    // Chunk fmt
    out.extend_from_slice(b"fmt ");
    out.extend_from_slice(&16u32.to_le_bytes());
    out.extend_from_slice(&1u16.to_le_bytes()); // PCM entero
    out.extend_from_slice(&channels.to_le_bytes());
    out.extend_from_slice(&sample_rate.to_le_bytes());
    out.extend_from_slice(&byte_rate.to_le_bytes());
    out.extend_from_slice(&visited_u16(block_align));
    out.extend_from_slice(&bits_per_sample.to_le_bytes());

    // Chunk JUNK intermedio
    out.extend_from_slice(b"JUNK");
    out.extend_from_slice(&(junk_payload.len() as u32).to_le_bytes());
    out.extend_from_slice(&junk_payload);

    // Chunk data (24-bit little-endian estéreo L/R)
    out.extend_from_slice(b"data");
    out.extend_from_slice(&data_size.to_le_bytes());

    for &s in mono {
        let clamped = s.clamp(-0.999, 0.999);
        let v = (clamped * 8_388_607.0).round() as i32;
        let b = v.to_le_bytes();
        // L y R con leve diferencia de ganancia
        out.extend_from_slice(&[b[0], b[1], b[2]]);
        let vr = ((clamped * 0.9) * 8_388_607.0).round() as i32;
        let br = vr.to_le_bytes();
        out.extend_from_slice(&[br[0], br[1], br[2]]);
    }

    out
}

fn visited_u16(v: u32) -> [u8; 2] {
    (v as u16).to_le_bytes()
}

/// Calcula el Weighted Chord Symbol Recall (WCSR) estándar MIREX sobre una referencia temporal `(t0, t1, root, quality)`.
fn compute_wcsr(report: &AudioAnalysisReport, ground_truth: &[(f32, f32, usize, &str)]) -> f32 {
    let step = 0.02f32; // Muestreo fino cada 20 ms
    let mut matched = 0usize;
    let mut total = 0usize;

    for &(gt_start, gt_end, gt_root, gt_qual) in ground_truth {
        // Excluir margen de 90 ms alrededor de cada frontera por ancho físico de ventana STFT
        let eval_start = gt_start + 0.09;
        let eval_end = gt_end - 0.09;
        let mut t = eval_start;
        while t < eval_end {
            total += 1;
            if let Some(seg) = report
                .chords
                .iter()
                .find(|c| t >= c.start_time && t <= c.end_time)
            {
                let ok = if gt_qual == "nc" {
                    seg.quality == "nc"
                } else {
                    seg.root_mod == gt_root && seg.quality == gt_qual
                };
                if ok {
                    matched += 1;
                }
            }
            t += step;
        }
    }

    if total == 0 {
        0.0
    } else {
        (matched as f32) / (total as f32)
    }
}

#[test]
fn test_g01_symphonia_decodes_stereo_48khz_24bit_wav_with_junk_chunk() {
    let sr = 48000.0f32;
    let n = (sr * 3.0) as usize;
    let mut mono = vec![0.0f32; n];

    // Mi♭ Mayor (Eb2=39 en bajo + Eb4=63, G4=67, Bb4=70)
    add_reed_note(&mut mono, sr, 39, 1.0);
    add_reed_note(&mut mono, sr, 63, 0.9);
    add_reed_note(&mut mono, sr, 67, 0.85);
    add_reed_note(&mut mono, sr, 70, 0.80);

    let wav_bytes = encode_wav_24bit_stereo_with_junk(&mono, 48000);
    let json = analyze_encoded_audio(&wav_bytes)
        .expect("Symphonia debe decodificar WAV 24-bit 48kHz estéreo");
    let report: AudioAnalysisReport = serde_json::from_str(&json).unwrap();

    assert!(
        (report.duration - 3.0).abs() < 0.05,
        "Duración exacta esperada 3.0s, obtenida {}",
        report.duration
    );
    assert_eq!(
        report.main_key.root_mod, 3,
        "La tónica en 48kHz estéreo debe ser Mi♭ (3), no desplazada"
    );
    assert_eq!(
        report.main_key.recommended_offset, 0,
        "Mi♭ Mayor debe recomendar Cinco Letras (offset 0)"
    );
    assert_eq!(report.chords[0].root_mod, 3);
    assert_eq!(report.chords[0].quality, "maj");
    assert_eq!(report.chords[0].chord_symbol, "Eb");
}

#[test]
fn test_g02_g05_minor_chord_with_reed_overtones_and_percussion_does_not_turn_major() {
    let sr = 44100.0f32;
    let n = (sr * 3.0) as usize;
    let mut audio = vec![0.0f32; n];

    // Do menor con bajo profundo C2 (65.4 Hz) + lengüeta con 5º y 7º armónicos + percusión
    add_reed_note(&mut audio, sr, 36, 1.0); // C2
    add_reed_note(&mut audio, sr, 60, 0.9); // C4
    add_reed_note(&mut audio, sr, 63, 0.88); // Eb4
    add_reed_note(&mut audio, sr, 67, 0.82); // G4
    add_percussion_grid(&mut audio, sr, 120.0, 0.12);

    let json = analyze_audio(&audio, sr).unwrap();
    let report: AudioAnalysisReport = serde_json::from_str(&json).unwrap();

    assert_eq!(
        report.chords.len(),
        1,
        "No debe fragmentarse por golpes de percusión"
    );
    assert_eq!(report.chords[0].root_mod, 0);
    assert_eq!(
        report.chords[0].quality, "min",
        "Debe detectar Do menor pese a los sobretonos de lengüeta"
    );
    assert_eq!(report.chords[0].chord_symbol, "Cm");
}

#[test]
fn test_g03_dominant_seventh_and_min7_vs_maj6_bass_disambiguation() {
    let sr = 44100.0f32;
    let n = (sr * 3.0) as usize;

    // 1. Si♭7 (Bb7 = V7 de Mi♭) con la 7ma menor (Ab4=68) a solo 42% de amplitud respecto a la raíz
    let mut bb7 = vec![0.0f32; n];
    add_reed_note(&mut bb7, sr, 34, 1.0); // Bb1 (58.27 Hz, antes sin bin FFT!)
    add_reed_note(&mut bb7, sr, 58, 0.95); // Bb3
    add_reed_note(&mut bb7, sr, 62, 0.85); // D4
    add_reed_note(&mut bb7, sr, 65, 0.80); // F4
    add_reed_note(&mut bb7, sr, 68, 0.42); // Ab4 (b7 moderada)

    let rep_bb7: AudioAnalysisReport =
        serde_json::from_str(&analyze_audio(&bb7, sr).unwrap()).unwrap();
    assert_eq!(
        rep_bb7.chords[0].root_mod, 10,
        "Debe resolver Bb1 (58.27 Hz) con exactitud"
    );
    assert_eq!(
        rep_bb7.chords[0].quality, "dom7",
        "Debe detectar Bb7 sin requerir 86.5% de energía en la 7ma"
    );

    // 2. Am7 en estado fundamental (bajo en A2=45 + C4, E4, G4) vs C6 (bajo en C2=36 + E4, G4, A4)
    let mut am7 = vec![0.0f32; n];
    add_reed_note(&mut am7, sr, 45, 1.1); // A2
    add_reed_note(&mut am7, sr, 60, 0.8); // C4
    add_reed_note(&mut am7, sr, 64, 0.8); // E4
    add_reed_note(&mut am7, sr, 67, 0.75); // G4
    let rep_am7: AudioAnalysisReport =
        serde_json::from_str(&analyze_audio(&am7, sr).unwrap()).unwrap();
    assert_eq!(rep_am7.chords[0].root_mod, 9);
    assert_eq!(rep_am7.chords[0].quality, "min7");

    let mut c6 = vec![0.0f32; n];
    add_reed_note(&mut c6, sr, 36, 1.1); // C2
    add_reed_note(&mut c6, sr, 60, 0.9); // C4
    add_reed_note(&mut c6, sr, 64, 0.8); // E4
    add_reed_note(&mut c6, sr, 67, 0.75); // G4
    add_reed_note(&mut c6, sr, 69, 0.65); // A4
    let rep_c6: AudioAnalysisReport =
        serde_json::from_str(&analyze_audio(&c6, sr).unwrap()).unwrap();
    assert_eq!(rep_c6.chords[0].root_mod, 0);
    assert_eq!(rep_c6.chords[0].quality, "maj6");
}

#[test]
fn test_g04_g10_vallenato_progression_wcsr_benchmark_and_glitch_rejection() {
    let sr = 44100.0f32;
    let total_sec = 16.0f32;
    let mut track = vec![0.0f32; (sr * total_sec) as usize];

    // Progresión vallenata en Mi♭ Mayor (120 BPM):
    // 0..4s: Eb   (I)
    // 4..8s: Ab   (IV)
    // 8..12s: Bb7 (V7)
    // 12..14s: Cm (vi)
    // 14..16s: Eb (I)
    let s = |t: f32| (t * sr) as usize;

    // 0..4s: Eb (Eb2=39, Eb4=63, G4=67, Bb4=70)
    add_reed_note(&mut track[s(0.0)..s(4.0)], sr, 39, 1.0);
    add_reed_note(&mut track[s(0.0)..s(4.0)], sr, 63, 0.9);
    add_reed_note(&mut track[s(0.0)..s(4.0)], sr, 67, 0.85);
    add_reed_note(&mut track[s(0.0)..s(4.0)], sr, 70, 0.8);

    // Inyectar un adorno/glitch disonante corto de 55 ms en t = 2.0s (no debe partir el segmento Eb!)
    add_reed_note(&mut track[s(2.0)..s(2.055)], sr, 66, 1.2); // F#4 transitorio

    // 4..8s: Ab (Ab1=32, Ab3=56, C4=60, Eb4=63)
    add_reed_note(&mut track[s(4.0)..s(8.0)], sr, 32, 1.0);
    add_reed_note(&mut track[s(4.0)..s(8.0)], sr, 56, 0.9);
    add_reed_note(&mut track[s(4.0)..s(8.0)], sr, 60, 0.85);
    add_reed_note(&mut track[s(4.0)..s(8.0)], sr, 63, 0.8);

    // 8..12s: Bb7 (Bb1=34, Bb3=58, D4=62, F4=65, Ab4=68)
    add_reed_note(&mut track[s(8.0)..s(12.0)], sr, 34, 1.0);
    add_reed_note(&mut track[s(8.0)..s(12.0)], sr, 58, 0.9);
    add_reed_note(&mut track[s(8.0)..s(12.0)], sr, 62, 0.85);
    add_reed_note(&mut track[s(8.0)..s(12.0)], sr, 65, 0.8);
    add_reed_note(&mut track[s(8.0)..s(12.0)], sr, 68, 0.55);

    // 12..14s: Cm (C2=36, C4=60, Eb4=63, G4=67)
    add_reed_note(&mut track[s(12.0)..s(14.0)], sr, 36, 1.0);
    add_reed_note(&mut track[s(12.0)..s(14.0)], sr, 60, 0.9);
    add_reed_note(&mut track[s(12.0)..s(14.0)], sr, 63, 0.88);
    add_reed_note(&mut track[s(12.0)..s(14.0)], sr, 67, 0.8);

    // 14..16s: Eb
    add_reed_note(&mut track[s(14.0)..s(16.0)], sr, 39, 1.0);
    add_reed_note(&mut track[s(14.0)..s(16.0)], sr, 63, 0.9);
    add_reed_note(&mut track[s(14.0)..s(16.0)], sr, 67, 0.85);
    add_reed_note(&mut track[s(14.0)..s(16.0)], sr, 70, 0.8);

    add_percussion_grid(&mut track, sr, 120.0, 0.10);

    let json = analyze_audio(&track, sr).unwrap();
    let report: AudioAnalysisReport = serde_json::from_str(&json).unwrap();

    let gt = [
        (0.0, 4.0, 3usize, "maj"),
        (4.0, 8.0, 8usize, "maj"),
        (8.0, 12.0, 10usize, "dom7"),
        (12.0, 14.0, 0usize, "min"),
        (14.0, 16.0, 3usize, "maj"),
    ];

    let wcsr = compute_wcsr(&report, &gt);
    assert!(
        wcsr >= 0.92,
        "WCSR esperado >= 92%, obtenido {:.1}%. Segmentos: {:?}",
        wcsr * 100.0,
        report.chords
    );
    assert_eq!(
        report.chords.len(),
        5,
        "Viterbi debe producir exactamente los 5 segmentos reales sin micro-cortes por el adorno de 55ms: {:?}",
        report.chords
    );

    // Validar también el recálculo instantáneo en caché alineado a compás (120 BPM -> 32 pulsos)
    let beat_json = analyze_beat_chords_cached(120.0, 0.0, 4).unwrap();
    let beat_report: BeatAlignedChordsReport = serde_json::from_str(&beat_json).unwrap();
    assert_eq!(beat_report.beat_chords.len(), 32);
    assert_eq!(beat_report.total_changes, 5);
    assert_eq!(beat_report.beat_chords[0].chord_symbol, "Eb");
    assert_eq!(beat_report.beat_chords[8].chord_symbol, "Ab");
    assert_eq!(beat_report.beat_chords[16].chord_symbol, "Bb7");
    assert_eq!(beat_report.beat_chords[24].chord_symbol, "Cm");
    assert_eq!(beat_report.beat_chords[28].chord_symbol, "Eb");
}

#[test]
fn test_g05_silence_and_nc_detection() {
    let sr = 44100.0f32;
    // 2s de silencio + 2s de Sol Mayor + 2s de silencio
    let mut audio = vec![0.0f32; (sr * 6.0) as usize];
    let s2 = (2.0 * sr) as usize;
    let s4 = (4.0 * sr) as usize;
    add_reed_note(&mut audio[s2..s4], sr, 43, 1.0); // G2
    add_reed_note(&mut audio[s2..s4], sr, 55, 0.9); // G3
    add_reed_note(&mut audio[s2..s4], sr, 59, 0.85); // B3
    add_reed_note(&mut audio[s2..s4], sr, 62, 0.80); // D4

    let report: AudioAnalysisReport =
        serde_json::from_str(&analyze_audio(&audio, sr).unwrap()).unwrap();
    assert_eq!(report.chords.first().unwrap().quality, "nc");
    assert_eq!(report.chords.first().unwrap().chord_symbol, "N.C.");
    assert!(report
        .chords
        .iter()
        .any(|c| c.root_mod == 7 && c.quality == "maj"));
    assert_eq!(report.chords.last().unwrap().quality, "nc");
}

#[test]
fn test_g06_slash_chord_inversion_and_tuning_offsets() {
    let sr = 44100.0f32;
    let mut audio = vec![0.0f32; (sr * 3.0) as usize];
    // Do Mayor en primera inversión (C/E): Mi2 (40 = 82.4 Hz) firme en el bajo + C4, E4, G4 arriba
    add_reed_note(&mut audio, sr, 40, 1.15); // E2 en el bajo
    add_reed_note(&mut audio, sr, 60, 0.90); // C4
    add_reed_note(&mut audio, sr, 64, 0.80); // E4
    add_reed_note(&mut audio, sr, 67, 0.85); // G4

    let report: AudioAnalysisReport =
        serde_json::from_str(&analyze_audio(&audio, sr).unwrap()).unwrap();
    assert_eq!(report.chords[0].root_mod, 0);
    assert_eq!(report.chords[0].chord_symbol, "C/E");
    assert_eq!(report.chords[0].chord_name, "Do/Mi");

    // Verificar alineación 1:1 con TuningRegistry de Flutter
    let (_, off_eb, row_eb) = recommend_accordion_tuning(3, "major");
    assert_eq!((off_eb, row_eb.as_str()), (0, "row2")); // Cinco Letras

    let (_, off_c, row_c) = recommend_accordion_tuning(0, "major");
    assert_eq!((off_c, row_c.as_str()), (-3, "row2")); // Rey Vallenato (G-C-F)

    let (_, off_cm, row_cm) = recommend_accordion_tuning(0, "minor");
    assert_eq!((off_cm, row_cm.as_str()), (0, "row2")); // Do menor -> relativo Mi♭ en Cinco Letras

    // Verificar prioridad del bajo en detector MIDI (Am7 fundamental vs C6)
    let midi_am7 = detect_chord_from_notes(&[57, 60, 64, 67]).unwrap();
    assert_eq!(midi_am7.root, "La");
    assert_eq!(midi_am7.name, "Lam7");
}

#[test]
fn test_g09_ffi_nan_and_invalid_sample_rate_safety() {
    let mut nan_buf = vec![f32::NAN; 8192];
    nan_buf[0] = f32::INFINITY;

    unsafe {
        // Sample rate inválido
        let ptr_bad_sr = acordeon_analyze_audio_ffi(nan_buf.as_ptr(), nan_buf.len(), -44100.0);
        let s_bad = CStr::from_ptr(ptr_bad_sr).to_str().unwrap().to_string();
        acordeon_free_string(ptr_bad_sr);
        assert!(s_bad.contains("\"error\""));

        // Buffer con NaN/Inf y sample_rate válido -> nunca produce `null` ni crashea JSON
        let ptr_nan = acordeon_analyze_audio_ffi(nan_buf.as_ptr(), nan_buf.len(), 44100.0);
        let s_nan = CStr::from_ptr(ptr_nan).to_str().unwrap().to_string();
        acordeon_free_string(ptr_nan);
        let parsed: AudioAnalysisReport =
            serde_json::from_str(&s_nan).expect("JSON válido sin nulls ante NaNs");
        assert_eq!(parsed.chords[0].quality, "nc");
    }
}
