use std::f32::consts::PI;

use acordeon_engine::audio_analysis::types::{AudioAnalysisReport, BeatAlignedChordsReport};
use acordeon_engine::audio_analysis::{
    analyze_audio, analyze_beat_chords_cached, export_cached_musicxml,
    transcribe_encoded_to_musicxml,
};

fn midi_to_hz(midi: i32) -> f32 {
    440.0 * 2.0f32.powf((midi as f32 - 69.0) / 12.0)
}

fn add_reed_segment(buf: &mut [f32], sr: f32, midi: i32, amp: f32) {
    let f0 = midi_to_hz(midi);
    let nyquist = sr * 0.48;
    let harms = [
        (1.0, 1.0),
        (2.0, 0.62),
        (3.0, 0.40),
        (4.0, 0.25),
        (5.0, 0.18),
    ];

    let n = buf.len();
    let fade = ((0.008 * sr) as usize).min(n / 4).max(1);

    for (i, sample) in buf.iter_mut().enumerate() {
        let t = (i as f32) / sr;
        let env = if i < fade {
            (i as f32) / (fade as f32)
        } else if i + fade > n {
            ((n - i) as f32) / (fade as f32)
        } else {
            1.0
        };
        let mut s = 0.0f32;
        for &(h, w) in &harms {
            let fh = f0 * h;
            if fh < nyquist {
                s += w * (2.0 * PI * fh * t).sin();
            }
        }
        *sample += amp * env * 0.22 * s;
    }
}

fn encode_wav_16bit_stereo(left: &[f32], right: &[f32], sample_rate: u32) -> Vec<u8> {
    assert_eq!(left.len(), right.len());
    let channels: u16 = 2;
    let bits: u16 = 16;
    let block_align = channels * (bits / 8);
    let byte_rate = sample_rate * (block_align as u32);
    let data_size = (left.len() as u32) * (block_align as u32);
    let riff_size = 36 + data_size;

    let mut out = Vec::with_capacity((riff_size + 8) as usize);
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&riff_size.to_le_bytes());
    out.extend_from_slice(b"WAVEfmt ");
    out.extend_from_slice(&16u32.to_le_bytes());
    out.extend_from_slice(&1u16.to_le_bytes());
    out.extend_from_slice(&channels.to_le_bytes());
    out.extend_from_slice(&sample_rate.to_le_bytes());
    out.extend_from_slice(&byte_rate.to_le_bytes());
    out.extend_from_slice(&block_align.to_le_bytes());
    out.extend_from_slice(&bits.to_le_bytes());
    out.extend_from_slice(b"data");
    out.extend_from_slice(&data_size.to_le_bytes());

    for (&l, &r) in left.iter().zip(right.iter()) {
        let vl = (l.clamp(-0.999, 0.999) * 32767.0).round() as i16;
        let vr = (r.clamp(-0.999, 0.999) * 32767.0).round() as i16;
        out.extend_from_slice(&vl.to_le_bytes());
        out.extend_from_slice(&vr.to_le_bytes());
    }
    out
}

/// Verifica que cada `<measure>` del MusicXML sume exactamente `16` divisiones en la voz principal (sin contar `<chord/>` ni `<grace/>`).
fn assert_valid_musicxml_measure_durations(xml: &str, expected_ticks_per_bar: usize) {
    assert!(xml.starts_with("<?xml version=\"1.0\""));
    assert!(xml.contains("<score-partwise version=\"4.0\">"));

    for measure_chunk in xml.split("<measure number=\"").skip(1) {
        let end_idx = measure_chunk
            .find("</measure>")
            .expect("Debe cerrar </measure>");
        let body = &measure_chunk[..end_idx];

        let mut measure_ticks = 0usize;
        for note_chunk in body.split("<note>").skip(1) {
            let note_end = note_chunk.find("</note>").expect("Debe cerrar </note>");
            let nbody = &note_chunk[..note_end];
            if nbody.contains("<grace") || nbody.contains("<chord/>") {
                continue;
            }
            let d_start = nbody
                .find("<duration>")
                .expect("Nota no-grace debe tener <duration>")
                + 10;
            let d_end = nbody[d_start..].find("</duration>").unwrap() + d_start;
            let dur: usize = nbody[d_start..d_end].parse().unwrap();
            measure_ticks += dur;
        }

        assert_eq!(
            measure_ticks, expected_ticks_per_bar,
            "Cada compás debe sumar exactamente {} divisiones, obtenido {} en:\n{}",
            expected_ticks_per_bar, measure_ticks, body
        );
    }
}

#[test]
fn test_sparse_beat_only_chord_emission_leaves_sustained_beats_blank() {
    let sr = 44100.0f32;
    // 8 segundos a 120 BPM (16 beats):
    // Beats 0..8 (0..4s): Do Mayor -> solo Beat 0 lleva "C", Beats 1..7 van en blanco ("")
    // Beats 8..16 (4..8s): Sol7    -> solo Beat 8 lleva "G7", Beats 9..15 van en blanco ("")
    let mut track = vec![0.0f32; (sr * 8.0) as usize];
    let half = (sr * 4.0) as usize;

    add_reed_segment(&mut track[0..half], sr, 36, 1.0); // C2
    add_reed_segment(&mut track[0..half], sr, 60, 0.9); // C4
    add_reed_segment(&mut track[0..half], sr, 64, 0.85); // E4
    add_reed_segment(&mut track[0..half], sr, 67, 0.80); // G4

    add_reed_segment(&mut track[half..], sr, 43, 1.0); // G2
    add_reed_segment(&mut track[half..], sr, 55, 0.9); // G3
    add_reed_segment(&mut track[half..], sr, 59, 0.85); // B3
    add_reed_segment(&mut track[half..], sr, 62, 0.80); // D4
    add_reed_segment(&mut track[half..], sr, 65, 0.65); // F4 (b7)

    let rep_json = analyze_audio(&track, sr).unwrap();
    let rep: AudioAnalysisReport = serde_json::from_str(&rep_json).unwrap();
    assert!(!rep.chords.is_empty());

    let beat_json = analyze_beat_chords_cached(120.0, 0.0, 4).unwrap();
    let beat_rep: BeatAlignedChordsReport = serde_json::from_str(&beat_json).unwrap();

    assert_eq!(beat_rep.beat_chords.len(), 16);
    assert_eq!(beat_rep.total_changes, 2);

    // Beat 0: C (cambio)
    assert!(beat_rep.beat_chords[0].is_chord_change);
    assert_eq!(beat_rep.beat_chords[0].chord_symbol, "C");

    // Beats 1..=7: prolongación en blanco estricto
    for b in 1..8 {
        assert!(!beat_rep.beat_chords[b].is_chord_change);
        assert_eq!(
            beat_rep.beat_chords[b].chord_symbol, "",
            "Beat {} debe quedar vacío",
            b
        );
        assert_eq!(
            beat_rep.beat_chords[b].chord_name, "",
            "Beat {} debe quedar vacío",
            b
        );
    }

    // Beat 8: G7 (cambio)
    assert!(beat_rep.beat_chords[8].is_chord_change);
    assert_eq!(beat_rep.beat_chords[8].chord_symbol, "G7");

    // Beats 9..=15: prolongación en blanco estricto
    for b in 9..16 {
        assert!(!beat_rep.beat_chords[b].is_chord_change);
        assert_eq!(
            beat_rep.beat_chords[b].chord_symbol, "",
            "Beat {} debe quedar vacío",
            b
        );
    }
}

#[test]
fn test_instrumental_accordion_melody_and_thirds_to_valid_musicxml() {
    let sr = 44100.0f32;
    // 4 segundos (2 compases a 120 BPM) en Mi♭ Mayor (Cinco Letras, offset = 0):
    // Compás 1 (cerrando sobre Eb): Eb5 (75), G5 (79), Bb5 (82), tercera paralela Eb5+G5 (75+79)
    // Compás 2 (abriendo sobre Bb7): Re5 (74), Fa5 (77)
    let mut track = vec![0.0f32; (sr * 4.0) as usize];
    let idx = |t: f32| (t * sr) as usize;

    // Armonía grave suave para definir tonalidad Eb -> Bb7
    add_reed_segment(&mut track[idx(0.0)..idx(2.0)], sr, 39, 0.55); // Eb2
    add_reed_segment(&mut track[idx(2.0)..idx(4.0)], sr, 34, 0.55); // Bb1

    // Melodía nítida de acordeón en hilera 2
    add_reed_segment(&mut track[idx(0.0)..idx(0.48)], sr, 75, 1.1); // Eb5 (H2-6 cerrando)
    add_reed_segment(&mut track[idx(0.5)..idx(0.98)], sr, 79, 1.1); // G5  (H2-7 cerrando)
    add_reed_segment(&mut track[idx(1.0)..idx(1.48)], sr, 82, 1.1); // Bb5 (H2-8 cerrando)
                                                                    // Doble cuerda (tercera mayor Eb5 + G5)
    add_reed_segment(&mut track[idx(1.5)..idx(1.98)], sr, 75, 1.05);
    add_reed_segment(&mut track[idx(1.5)..idx(1.98)], sr, 79, 0.95);

    // Compás 2 abriendo fuelle: F5 (77, H2-7 abriendo) -> D5 (74, H2-6 abriendo)
    add_reed_segment(&mut track[idx(2.0)..idx(2.98)], sr, 77, 1.1);
    add_reed_segment(&mut track[idx(3.0)..idx(3.95)], sr, 74, 1.1);

    let _ = analyze_audio(&track, sr).unwrap();
    let xml = export_cached_musicxml(120.0, 0.0, Some(0), false, "Paseo Cinco Letras").unwrap();

    assert_valid_musicxml_measure_durations(&xml, 16);
    assert!(xml.contains("<work-title>Paseo Cinco Letras</work-title>"));
    // Debe incluir notas transcritas reales, doble cuerda `<chord/>`, cifrado `<harmony>` y tablatura de botón/fuelle
    assert!(xml.contains("<step>E</step>"), "Debe transcribir Mi♭5");
    assert!(xml.contains("<step>G</step>"), "Debe transcribir Sol5");
    assert!(xml.contains("<step>F</step>"), "Debe transcribir Fa5");
    assert!(xml.contains("<step>D</step>"), "Debe transcribir Re5");
    assert!(
        xml.contains("<chord/>"),
        "Debe detectar la tercera paralela Eb5+G5 como <chord/>"
    );
    assert!(
        xml.contains("<harmony>"),
        "Debe incluir cifrado armónico en el beat de cambio"
    );
    assert!(
        xml.contains("▼ H") || xml.contains("▲ H"),
        "Debe anotar botón e indicador de fuelle"
    );
}

#[test]
fn test_full_mix_vocal_suppression_recovers_accordion_over_center_vibrato_voice() {
    let sr = 44100.0f32;
    let n = (sr * 3.0) as usize;
    let mut left = vec![0.0f32; n];
    let mut right = vec![0.0f32; n];

    // 1. Voz simulada paneada exactamente al centro (L == R) en La4 (440 Hz = MIDI 69)
    //    con vibrato vocal continuo de 6 Hz y ±65 cents (deriva de fase alta)
    let mut phase = 0.0f32;
    for i in 0..n {
        let t = (i as f32) / sr;
        let cents_mod = 65.0 * (2.0 * PI * 6.0 * t).sin();
        let f_inst = 440.0 * 2.0f32.powf(cents_mod / 1200.0);
        phase += 2.0 * PI * f_inst / sr;
        let v = 0.30 * (phase.sin() + 0.5 * (2.0 * phase).sin());
        left[i] += v;
        right[i] += v;
    }

    // 2. Melodía de acordeón con lengüeta fija (deriva 0 cents) y apertura estéreo (L=1.0, R=0.45):
    //    0..1.5s: Do5 (MIDI 72) | 1.5..3.0s: Mi5 (MIDI 76)
    let mut acc_mono = vec![0.0f32; n];
    let mid = n / 2;
    add_reed_segment(&mut acc_mono[0..mid], sr, 72, 1.05); // C5
    add_reed_segment(&mut acc_mono[mid..n], sr, 76, 1.05); // E5
    for i in 0..n {
        left[i] += acc_mono[i];
        right[i] += acc_mono[i] * 0.45;
    }

    let wav_bytes = encode_wav_16bit_stereo(&left, &right, 44100);
    let xml = transcribe_encoded_to_musicxml(
        &wav_bytes,
        120.0,
        0.0,
        Some(-3), // Rey Vallenato (G-C-F)
        true,     // Activar supresión vocal
        "Cancion Comercial con Voz",
    )
    .unwrap();

    assert_valid_musicxml_measure_durations(&xml, 16);
    assert!(
        xml.contains("<step>C</step>") && xml.contains("<octave>5</octave>"),
        "Debe recuperar Do5 del acordeón sobre la voz"
    );
    assert!(
        xml.contains("<step>E</step>") && xml.contains("<octave>5</octave>"),
        "Debe recuperar Mi5 del acordeón sobre la voz"
    );
}
