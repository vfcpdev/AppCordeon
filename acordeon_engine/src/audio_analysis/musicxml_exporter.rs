use super::chords::key_prefers_flats;
use super::melody_transcriber::TranscribedAccordionNote;
use super::types::{BeatChordAnalysis, KeyDetectionResult};

const DIVISIONS_PER_BEAT: usize = 4; // Resolución de semicorchea (1/16)

#[derive(Clone, Debug)]
struct QuantizedSpan {
    start_tick: usize,
    end_tick: usize,
    primary_midi: Option<u8>, // `None` representa silencio
    secondary_midi: Option<u8>,
    button_label: Option<String>,
    grace_notes: Vec<u8>,
}

fn xml_escape(s: &str) -> String {
    s.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
        .replace('\'', "&apos;")
}

/// Calcula el número de alteraciones de armadura (`<fifths>` en `[-7, 7]`) para la tonalidad detectada.
fn key_fifths(key: &KeyDetectionResult) -> i32 {
    let major_root = if key.mode == "minor" {
        (key.root_mod + 3) % 12
    } else {
        key.root_mod % 12
    };
    match major_root {
        0 => 0,   // C / Am
        7 => 1,   // G / Em
        2 => 2,   // D / Bm
        9 => 3,   // A / F#m
        4 => 4,   // E / C#m
        11 => 5,  // B / G#m
        6 => -6,  // Gb / Ebm
        1 => -5,  // Db / Bbm
        8 => -4,  // Ab / Fm
        3 => -3,  // Eb / Cm (Cinco Letras)
        10 => -2, // Bb / Gm
        5 => -1,  // F / Dm
        _ => 0,
    }
}

/// Convierte una nota MIDI en `(step, alter, octave)` respetando bemoles o sostenidos de la tonalidad.
fn midi_to_pitch_xml(midi: u8, prefer_flats: bool) -> (&'static str, i32, i32) {
    let pc = (midi % 12) as usize;
    let octave = (midi as i32 / 12) - 1;
    if prefer_flats {
        match pc {
            0 => ("C", 0, octave),
            1 => ("D", -1, octave),
            2 => ("D", 0, octave),
            3 => ("E", -1, octave),
            4 => ("E", 0, octave),
            5 => ("F", 0, octave),
            6 => ("G", -1, octave),
            7 => ("G", 0, octave),
            8 => ("A", -1, octave),
            9 => ("A", 0, octave),
            10 => ("B", -1, octave),
            _ => ("B", 0, octave),
        }
    } else {
        match pc {
            0 => ("C", 0, octave),
            1 => ("C", 1, octave),
            2 => ("D", 0, octave),
            3 => ("D", 1, octave),
            4 => ("E", 0, octave),
            5 => ("F", 0, octave),
            6 => ("F", 1, octave),
            7 => ("G", 0, octave),
            8 => ("G", 1, octave),
            9 => ("A", 0, octave),
            10 => ("A", 1, octave),
            _ => ("B", 0, octave),
        }
    }
}

fn pitch_class_to_root_step_alter(pc: usize, prefer_flats: bool) -> (&'static str, i32) {
    let (step, alter, _) = midi_to_pitch_xml(60 + (pc as u8 % 12), prefer_flats);
    (step, alter)
}

fn parse_slash_bass_pc(chord_symbol: &str) -> Option<usize> {
    let parts: Vec<&str> = chord_symbol.split('/').collect();
    if parts.len() != 2 {
        return None;
    }
    match parts[1].trim() {
        "C" => Some(0),
        "C#" | "Db" => Some(1),
        "D" => Some(2),
        "D#" | "Eb" => Some(3),
        "E" => Some(4),
        "F" => Some(5),
        "F#" | "Gb" => Some(6),
        "G" => Some(7),
        "G#" | "Ab" => Some(8),
        "A" => Some(9),
        "A#" | "Bb" => Some(10),
        "B" => Some(11),
        _ => None,
    }
}

fn musicxml_harmony_kind(quality: &str) -> (&'static str, &'static str) {
    match quality {
        "maj" => ("major", ""),
        "min" => ("minor", "m"),
        "dom7" => ("dominant", "7"),
        "min7" => ("minor-seventh", "m7"),
        "maj7" => ("major-seventh", "maj7"),
        "sus4" => ("suspended-fourth", "sus4"),
        "sus2" => ("suspended-second", "sus2"),
        "dim" => ("diminished", "dim"),
        "aug" => ("augmented", "aug"),
        "maj6" => ("major-sixth", "6"),
        "min6" => ("minor-sixth", "m6"),
        "add9" => ("major", "add9"),
        _ => ("major", ""),
    }
}

/// Descompone una duración en ticks (`1..=16`, con `divisions = 4`) en figuras musicales canónicas exactas.
fn decompose_ticks_canonical(mut ticks: usize) -> Vec<(usize, &'static str, bool)> {
    const TABLE: [(usize, &str, bool); 8] = [
        (16, "whole", false),
        (12, "half", true),
        (8, "half", false),
        (6, "quarter", true),
        (4, "quarter", false),
        (3, "eighth", true),
        (2, "eighth", false),
        (1, "16th", false),
    ];

    let mut parts = Vec::new();
    while ticks > 0 {
        for &(val, name, dotted) in &TABLE {
            if ticks >= val {
                parts.push((val, name, dotted));
                ticks -= val;
                break;
            }
        }
    }
    parts
}

/// Cuantiza las notas transcritas a una rejilla de semicorcheas (`divisions = 4` por pulso) sin solapamientos
/// y rellena los huecos intermedios con silencios exactos hasta completar múltiplos enteros de compás.
fn quantize_notes_to_grid(
    notes: &[TranscribedAccordionNote],
    bpm: f32,
    start_offset: f32,
    beats_per_bar: usize,
    min_total_bars: usize,
) -> (Vec<QuantizedSpan>, usize) {
    let spb = 60.0 / bpm.clamp(30.0, 300.0);
    let tick_sec = spb / (DIVISIONS_PER_BEAT as f32);
    let ticks_per_bar = beats_per_bar.max(1) * DIVISIONS_PER_BEAT;

    let mut pending_graces: Vec<u8> = Vec::new();
    let mut raw_events: Vec<QuantizedSpan> = Vec::new();

    for n in notes {
        if n.end_time <= start_offset {
            continue;
        }
        let rel_start = (n.start_time - start_offset).max(0.0);
        let rel_end = (n.end_time - start_offset).max(rel_start + 0.02);

        if n.is_grace {
            if pending_graces.len() < 2 {
                pending_graces.push(n.primary_midi);
            }
            continue;
        }

        let s_tick = (rel_start / tick_sec).round() as usize;
        let dur_ticks = ((rel_end - rel_start) / tick_sec).round().max(1.0) as usize;
        let e_tick = s_tick + dur_ticks;

        // Evitar solapamiento con la nota previa en la voz principal
        if let Some(prev) = raw_events.last_mut() {
            if prev.end_tick > s_tick {
                if s_tick > prev.start_tick {
                    prev.end_tick = s_tick;
                } else {
                    // Misma semicorchea: conservar la nota más aguda como melodía y descartar colisión
                    if n.primary_midi > prev.primary_midi.unwrap_or(0) {
                        prev.primary_midi = Some(n.primary_midi);
                        prev.secondary_midi = n.secondary_midi;
                        prev.button_label = n.button_label.clone();
                    }
                    continue;
                }
            }
        }

        let graces = std::mem::take(&mut pending_graces);
        raw_events.push(QuantizedSpan {
            start_tick: s_tick,
            end_tick: e_tick,
            primary_midi: Some(n.primary_midi),
            secondary_midi: n.secondary_midi,
            button_label: n.button_label.clone(),
            grace_notes: graces,
        });
    }

    let last_note_tick = raw_events.last().map(|e| e.end_tick).unwrap_or(0);
    let needed_bars = ((last_note_tick + ticks_per_bar - 1) / ticks_per_bar)
        .max(min_total_bars)
        .max(1);
    let total_ticks = needed_bars * ticks_per_bar;

    // Construir línea temporal continua [0 .. total_ticks] intercalando silencios exactos
    let mut timeline: Vec<QuantizedSpan> = Vec::new();
    let mut cursor = 0usize;

    for mut ev in raw_events {
        if ev.start_tick >= total_ticks {
            break;
        }
        ev.end_tick = ev.end_tick.min(total_ticks);
        if ev.end_tick <= ev.start_tick {
            continue;
        }
        if ev.start_tick > cursor {
            timeline.push(QuantizedSpan {
                start_tick: cursor,
                end_tick: ev.start_tick,
                primary_midi: None,
                secondary_midi: None,
                button_label: None,
                grace_notes: Vec::new(),
            });
        }
        cursor = ev.end_tick;
        timeline.push(ev);
    }

    if cursor < total_ticks {
        timeline.push(QuantizedSpan {
            start_tick: cursor,
            end_tick: total_ticks,
            primary_midi: None,
            secondary_midi: None,
            button_label: None,
            grace_notes: Vec::new(),
        });
    }

    (timeline, needed_bars)
}

fn write_harmony_xml(
    xml: &mut String,
    bc: &BeatChordAnalysis,
    prefer_flats: bool,
    tick_offset_in_event: isize,
) {
    let (r_step, r_alter) = pitch_class_to_root_step_alter(bc.root_mod, prefer_flats);
    let (kind_val, kind_text) = musicxml_harmony_kind(&bc.quality);

    xml.push_str("      <harmony>\n");
    xml.push_str("        <root>\n");
    xml.push_str(&format!("          <root-step>{}</root-step>\n", r_step));
    if r_alter != 0 {
        xml.push_str(&format!("          <root-alter>{}</root-alter>\n", r_alter));
    }
    xml.push_str("        </root>\n");
    if kind_text.is_empty() {
        xml.push_str(&format!("        <kind>{}</kind>\n", kind_val));
    } else {
        xml.push_str(&format!(
            "        <kind text=\"{}\">{}</kind>\n",
            xml_escape(kind_text),
            kind_val
        ));
    }

    if let Some(bass_pc) = parse_slash_bass_pc(&bc.chord_symbol) {
        let (b_step, b_alter) = pitch_class_to_root_step_alter(bass_pc, prefer_flats);
        xml.push_str("        <bass>\n");
        xml.push_str(&format!("          <bass-step>{}</bass-step>\n", b_step));
        if b_alter != 0 {
            xml.push_str(&format!("          <bass-alter>{}</bass-alter>\n", b_alter));
        }
        xml.push_str("        </bass>\n");
    }

    if bc.quality == "add9" {
        xml.push_str("        <degree>\n");
        xml.push_str("          <degree-value>9</degree-value>\n");
        xml.push_str("          <degree-alter>0</degree-alter>\n");
        xml.push_str("          <degree-type>add</degree-type>\n");
        xml.push_str("        </degree>\n");
    }

    if tick_offset_in_event != 0 {
        xml.push_str(&format!(
            "        <offset>{}</offset>\n",
            tick_offset_in_event
        ));
    }
    xml.push_str("      </harmony>\n");
}

fn write_single_note_xml(
    xml: &mut String,
    midi: u8,
    prefer_flats: bool,
    dur_ticks: usize,
    note_type: &str,
    dotted: bool,
    is_chord_second_voice: bool,
    tie_stop: bool,
    tie_start: bool,
    lyric_tab: Option<&str>,
) {
    let (step, alter, octave) = midi_to_pitch_xml(midi, prefer_flats);
    xml.push_str("      <note>\n");
    if is_chord_second_voice {
        xml.push_str("        <chord/>\n");
    }
    xml.push_str("        <pitch>\n");
    xml.push_str(&format!("          <step>{}</step>\n", step));
    if alter != 0 {
        xml.push_str(&format!("          <alter>{}</alter>\n", alter));
    }
    xml.push_str(&format!("          <octave>{}</octave>\n", octave));
    xml.push_str("        </pitch>\n");
    xml.push_str(&format!("        <duration>{}</duration>\n", dur_ticks));
    if tie_stop {
        xml.push_str("        <tie type=\"stop\"/>\n");
    }
    if tie_start {
        xml.push_str("        <tie type=\"start\"/>\n");
    }
    xml.push_str("        <voice>1</voice>\n");
    xml.push_str(&format!("        <type>{}</type>\n", note_type));
    if dotted {
        xml.push_str("        <dot/>\n");
    }
    if tie_stop || tie_start {
        xml.push_str("        <notations>\n");
        if tie_stop {
            xml.push_str("          <tied type=\"stop\"/>\n");
        }
        if tie_start {
            xml.push_str("          <tied type=\"start\"/>\n");
        }
        xml.push_str("        </notations>\n");
    }
    if !is_chord_second_voice {
        if let Some(tab) = lyric_tab {
            xml.push_str("        <lyric number=\"1\">\n");
            xml.push_str("          <syllabic>single</syllabic>\n");
            xml.push_str(&format!("          <text>{}</text>\n", xml_escape(tab)));
            xml.push_str("        </lyric>\n");
        }
    }
    xml.push_str("      </note>\n");
}

/// Genera un documento estándar **MusicXML 4.0 (`score-partwise`)** con:
/// - Armadura de la tonalidad detectada y afinación recomendada del acordeón.
/// - Cifrado armónico `<harmony>` emitido **estrictamente en el beat exacto donde cambia el acorde**.
/// - Melodía cuantizada del acordeón (incluyendo terceras/sextas/décimas `<chord/>`, apoyaturas `<grace/>`,
///   ligaduras de barra de compás y tablatura de botón + fuelle `▼ H2-4` bajo cada nota).
pub fn build_musicxml_score(
    title: &str,
    bpm: f32,
    beats_per_bar: usize,
    start_offset: f32,
    main_key: &KeyDetectionResult,
    beat_chords: &[BeatChordAnalysis],
    notes: &[TranscribedAccordionNote],
) -> String {
    let bpb = beats_per_bar.clamp(1, 12);
    let ticks_per_bar = bpb * DIVISIONS_PER_BEAT;
    let prefer_flats = key_prefers_flats(main_key);
    let fifths = key_fifths(main_key);
    let mode_str = if main_key.mode == "minor" {
        "minor"
    } else {
        "major"
    };

    let min_bars_from_chords = (beat_chords.len() + bpb - 1) / bpb;
    let (timeline, total_bars) =
        quantize_notes_to_grid(notes, bpm, start_offset, bpb, min_bars_from_chords.max(1));

    // Indexar cambios de acorde por tick global exacto (`(bar * bpb + beat) * 4`)
    let mut chord_changes_by_tick: std::collections::BTreeMap<usize, &BeatChordAnalysis> =
        std::collections::BTreeMap::new();
    for bc in beat_chords {
        if bc.is_chord_change && bc.quality != "nc" && !bc.chord_symbol.is_empty() {
            let global_beat = bc.bar_index * bpb + bc.beat_index;
            let tick = global_beat * DIVISIONS_PER_BEAT;
            chord_changes_by_tick.insert(tick, bc);
        }
    }

    let safe_title = if title.trim().is_empty() {
        "Transcripción Acordeón Diatónico"
    } else {
        title.trim()
    };

    let mut xml = String::with_capacity(16384);
    xml.push_str("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"no\"?>\n");
    xml.push_str("<!DOCTYPE score-partwise PUBLIC \"-//Recordare//DTD MusicXML 4.0 Partwise//EN\" \"http://www.musicxml.org/dtds/partwise.dtd\">\n");
    xml.push_str("<score-partwise version=\"4.0\">\n");
    xml.push_str("  <work>\n");
    xml.push_str(&format!(
        "    <work-title>{}</work-title>\n",
        xml_escape(safe_title)
    ));
    xml.push_str("  </work>\n");
    xml.push_str("  <identification>\n");
    xml.push_str("    <encoding>\n");
    xml.push_str("      <software>AppCordeon Rust DSP Engine</software>\n");
    xml.push_str("    </encoding>\n");
    xml.push_str("  </identification>\n");
    xml.push_str("  <part-list>\n");
    xml.push_str("    <score-part id=\"P1\">\n");
    xml.push_str(&format!(
        "      <part-name>Acordeón ({})</part-name>\n",
        xml_escape(&main_key.recommended_tuning)
    ));
    xml.push_str("      <score-instrument id=\"P1-I1\">\n");
    xml.push_str("        <instrument-name>Accordion</instrument-name>\n");
    xml.push_str("      </score-instrument>\n");
    xml.push_str("      <midi-instrument id=\"P1-I1\">\n");
    xml.push_str("        <midi-channel>1</midi-channel>\n");
    xml.push_str("        <midi-program>22</midi-program>\n");
    xml.push_str("      </midi-instrument>\n");
    xml.push_str("    </score-part>\n");
    xml.push_str("  </part-list>\n");
    xml.push_str("  <part id=\"P1\">\n");

    let mut span_idx = 0usize;

    for bar in 0..total_bars {
        let bar_start = bar * ticks_per_bar;
        let bar_end = bar_start + ticks_per_bar;

        xml.push_str(&format!("    <measure number=\"{}\">\n", bar + 1));

        if bar == 0 {
            xml.push_str("      <attributes>\n");
            xml.push_str(&format!(
                "        <divisions>{}</divisions>\n",
                DIVISIONS_PER_BEAT
            ));
            xml.push_str("        <key>\n");
            xml.push_str(&format!("          <fifths>{}</fifths>\n", fifths));
            xml.push_str(&format!("          <mode>{}</mode>\n", mode_str));
            xml.push_str("        </key>\n");
            xml.push_str("        <time>\n");
            xml.push_str(&format!("          <beats>{}</beats>\n", bpb));
            xml.push_str("          <beat-type>4</beat-type>\n");
            xml.push_str("        </time>\n");
            xml.push_str("        <clef>\n");
            xml.push_str("          <sign>G</sign>\n");
            xml.push_str("          <line>2</line>\n");
            xml.push_str("        </clef>\n");
            xml.push_str("      </attributes>\n");

            let bpm_round = bpm.round() as i32;
            xml.push_str("      <direction placement=\"above\">\n");
            xml.push_str("        <direction-type>\n");
            xml.push_str("          <metronome>\n");
            xml.push_str("            <beat-unit>quarter</beat-unit>\n");
            xml.push_str(&format!(
                "            <per-minute>{}</per-minute>\n",
                bpm_round
            ));
            xml.push_str("          </metronome>\n");
            xml.push_str("        </direction-type>\n");
            xml.push_str(&format!("        <sound tempo=\"{:.2}\"/>\n", bpm));
            xml.push_str("      </direction>\n");
        }

        while span_idx < timeline.len() && timeline[span_idx].end_tick <= bar_start {
            span_idx += 1;
        }

        let mut i = span_idx;
        while i < timeline.len() && timeline[i].start_tick < bar_end {
            let ev = &timeline[i];
            let seg_start = ev.start_tick.max(bar_start);
            let seg_end = ev.end_tick.min(bar_end);
            let continued_from_prev_bar = ev.start_tick < bar_start && ev.primary_midi.is_some();
            let continues_into_next_bar = ev.end_tick > bar_end && ev.primary_midi.is_some();

            let pieces = decompose_ticks_canonical(seg_end - seg_start);
            let mut piece_cursor = seg_start;

            for (p_idx, &(p_ticks, p_type, p_dot)) in pieces.iter().enumerate() {
                let p_start = piece_cursor;
                let p_end = p_start + p_ticks;

                // Emitir cualquier cambio de acorde (`is_chord_change == true`) que caiga dentro de `[p_start, p_end)`
                for (&ch_tick, &bc) in chord_changes_by_tick.range(p_start..p_end) {
                    let rel_offset = (ch_tick as isize) - (p_start as isize);
                    write_harmony_xml(&mut xml, bc, prefer_flats, rel_offset);
                }

                if let Some(p_midi) = ev.primary_midi {
                    // Emitir apoyaturas `<grace/>` únicamente al inicio real del ataque de la nota
                    if !continued_from_prev_bar && p_idx == 0 {
                        for &gm in &ev.grace_notes {
                            let (gs, ga, go) = midi_to_pitch_xml(gm, prefer_flats);
                            xml.push_str("      <note>\n");
                            xml.push_str("        <grace slash=\"yes\"/>\n");
                            xml.push_str("        <pitch>\n");
                            xml.push_str(&format!("          <step>{}</step>\n", gs));
                            if ga != 0 {
                                xml.push_str(&format!("          <alter>{}</alter>\n", ga));
                            }
                            xml.push_str(&format!("          <octave>{}</octave>\n", go));
                            xml.push_str("        </pitch>\n");
                            xml.push_str("        <voice>1</voice>\n");
                            xml.push_str("        <type>16th</type>\n");
                            xml.push_str("      </note>\n");
                        }
                    }

                    let tie_stop = (continued_from_prev_bar && p_idx == 0) || p_idx > 0;
                    let tie_start = (p_idx + 1 < pieces.len()) || continues_into_next_bar;
                    let lyric = if !continued_from_prev_bar && p_idx == 0 {
                        ev.button_label.as_deref()
                    } else {
                        None
                    };

                    write_single_note_xml(
                        &mut xml,
                        p_midi,
                        prefer_flats,
                        p_ticks,
                        p_type,
                        p_dot,
                        false,
                        tie_stop,
                        tie_start,
                        lyric,
                    );

                    if let Some(s_midi) = ev.secondary_midi {
                        write_single_note_xml(
                            &mut xml,
                            s_midi,
                            prefer_flats,
                            p_ticks,
                            p_type,
                            p_dot,
                            true,
                            tie_stop,
                            tie_start,
                            None,
                        );
                    }
                } else {
                    xml.push_str("      <note>\n");
                    xml.push_str("        <rest/>\n");
                    xml.push_str(&format!("        <duration>{}</duration>\n", p_ticks));
                    xml.push_str("        <voice>1</voice>\n");
                    xml.push_str(&format!("        <type>{}</type>\n", p_type));
                    if p_dot {
                        xml.push_str("        <dot/>\n");
                    }
                    xml.push_str("      </note>\n");
                }

                piece_cursor = p_end;
            }

            if ev.end_tick <= bar_end {
                i += 1;
                span_idx = i;
            } else {
                break;
            }
        }

        if bar + 1 == total_bars {
            xml.push_str("      <barline location=\"right\">\n");
            xml.push_str("        <bar-style>light-heavy</bar-style>\n");
            xml.push_str("      </barline>\n");
        }
        xml.push_str("    </measure>\n");
    }

    xml.push_str("  </part>\n");
    xml.push_str("</score-partwise>\n");
    xml
}
