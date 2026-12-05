//! Demostración del motor DSP del acordeón.
//!
//! Ejecuta tres escenas y las reproduce por el altavoz con `cpal` (el motor de
//! síntesis no depende del hardware: todas las escenas se renderizan primero a
//! un buffer `Vec<f32>` con [`DspRenderer::process_buffer`]).
//!
//! 1. **Nota individual con expresión de fuelle**: Do4 (~261.6 Hz) en registro
//!    clarinete; el fuelle crece de 0 → 1 y vuelve a 0, y la afinación baja
//!    ligeramente a presión alta (sag de lengüeta).
//! 2. **Acorde mayor** (Do4-Mi4-Sol4) en registro musette: se valida la riqueza
//!    armónica, el batimento del detune y que la salida queda en [−1, 1].
//! 3. **Acorde menor** (La3-Do4-Mi4) con un bajo Stradella (La2 en 16'+8').
//!
//! Al final imprime estadísticas de pico y RMS de cada escena.
//!
//! Uso:
//! ```text
//! cargo run --example main --release
//! cargo run --example main --release -- --wav      # escribe scenes.wav y no reproduce
//! ```

use std::sync::{Arc, Mutex};

use acordeon_engine::dsp::tuning;
use acordeon_engine::synth::{AccordionSynth, DspRenderer, MidiReceiver};
use acordeon_engine::voice::ReedBank;

const SAMPLE_RATE: f32 = 48_000.0;

fn main() {
    println!("╔══════════════════════════════════════════════════════════════╗");
    println!("║     Motor DSP de Acordeón — Demo (nota, acorde M, acorde m)   ║");
    println!("╚══════════════════════════════════════════════════════════════╝");
    println!(
        "Muestreo: {:.0} Hz · Máx. armónicos: {} · Nyquist útil: {:.0} Hz",
        SAMPLE_RATE,
        tuning::HARMONICS,
        SAMPLE_RATE * tuning::NYQUIST_MARGIN
    );

    let scene_single = render_single_note();
    let scene_major = render_major_chord();
    let scene_minor = render_minor_chord_with_bass();

    print_stats(
        "Nota individual (Do4, clarinete, fuelle 0→1→0)",
        &scene_single,
    );
    print_stats("Acorde mayor (Do4-Mi4-Sol4, musette)", &scene_major);
    print_stats("Acorde menor (La3-Do4-Mi4 + bajo La2)", &scene_minor);

    let mut song = Vec::with_capacity(
        scene_single.len() + scene_major.len() + scene_minor.len() + SAMPLE_RATE as usize,
    );
    let gap = vec![0.0f32; (SAMPLE_RATE * 0.4) as usize];
    song.extend_from_slice(&scene_single);
    song.extend_from_slice(&gap);
    song.extend_from_slice(&scene_major);
    song.extend_from_slice(&gap);
    song.extend_from_slice(&scene_minor);

    assert!(
        song.iter().all(|s| s.is_finite() && s.abs() <= 1.0),
        "La mezcla debe ser finita y acotada a [-1, 1]"
    );

    if std::env::args().any(|a| a == "--wav") {
        let path = "scenes.wav";
        if let Err(err) = write_wav(path, &song, SAMPLE_RATE) {
            eprintln!("No se pudo escribir {path}: {err}");
        } else {
            println!(
                "\n✔ Escenas escritas en {path} ({:.1} s)",
                song.len() as f32 / SAMPLE_RATE
            );
        }
        return;
    }

    println!("\n▶ Reproduciendo las tres escenas por el dispositivo de audio predeterminado...");
    match play_blocking(song) {
        Ok(()) => println!("✔ Reproducción completada."),
        Err(err) => {
            eprintln!("No se pudo abrir el dispositivo de audio: {err}");
            eprintln!("Puedes renderizar a WAV con: cargo run --example main --release -- --wav");
        }
    }
}

// ─────────────────────────────── Escenas ───────────────────────────────

/// Nota individual con expresión: el fuelle sube suavemente, sostiene y baja.
fn render_single_note() -> Vec<f32> {
    let mut synth = AccordionSynth::new(SAMPLE_RATE);
    synth.set_bank(ReedBank::Clarinet);
    // MIDI 60 = Do4 / C4 (≈261.6 Hz).
    synth.note_on(60);

    let total = (SAMPLE_RATE * 4.0) as usize;
    let mut out = vec![0.0f32; total];
    let chunk = 256usize;
    let mut done = 0usize;
    while done < total {
        let n = chunk.min(total - done);
        let t = done as f32 / SAMPLE_RATE;
        // 0–0.6 s: swell 0→1; 0.6–2.8 s: sostenido; 2.8–3.6 s: desvanecimiento.
        let pressure = if t < 0.6 {
            smoothstep(t / 0.6)
        } else if t < 2.8 {
            1.0
        } else {
            1.0 - smoothstep(((t - 2.8) / 0.8).clamp(0.0, 1.0))
        };
        synth.set_bellows_pressure(pressure);
        synth.process_buffer(&mut out[done..done + n]);
        done += n;
    }
    out
}

/// Acorde mayor en registro musette: la desafinación produce el batimento.
fn render_major_chord() -> Vec<f32> {
    let mut synth = AccordionSynth::new(SAMPLE_RATE);
    synth.set_bank(ReedBank::Musette);
    // Do mayor: C4 (60), E4 (64), G4 (67).
    for note in [60u8, 64, 67] {
        synth.note_on(note);
    }
    render_held_chord(synth, 3.5)
}

/// Acorde menor con bajo Stradella: demuestra la separación de registros.
fn render_minor_chord_with_bass() -> Vec<f32> {
    let mut synth = AccordionSynth::new(SAMPLE_RATE);
    // Bajo La2 (45) en registro 16'+8' (fagot + clarinete) y acorde La menor.
    synth.set_bass_notes(&[45]);
    synth.note_on(45);
    for note in [57u8, 60, 64] {
        synth.note_on(note);
    }
    render_held_chord(synth, 4.0)
}

/// Envolvente de presión común para los acordes sostenidos.
fn render_held_chord(mut synth: AccordionSynth, seconds: f32) -> Vec<f32> {
    let total = (SAMPLE_RATE * seconds) as usize;
    let mut out = vec![0.0f32; total];
    let chunk = 256usize;
    let mut done = 0usize;
    while done < total {
        let n = chunk.min(total - done);
        let t = done as f32 / SAMPLE_RATE;
        let pressure = if t < 0.35 {
            0.75 + 0.25 * smoothstep(t / 0.35)
        } else if t < seconds - 0.7 {
            1.0
        } else {
            1.0 - smoothstep(((t - (seconds - 0.7)) / 0.7).clamp(0.0, 1.0))
        };
        synth.set_bellows_pressure(pressure);
        synth.process_buffer(&mut out[done..done + n]);
        done += n;
    }
    out
}

// ─────────────────────────────── Utilidades ───────────────────────────────

fn smoothstep(x: f32) -> f32 {
    let x = x.clamp(0.0, 1.0);
    x * x * (3.0 - 2.0 * x)
}

fn print_stats(label: &str, buffer: &[f32]) {
    let peak = buffer.iter().fold(0.0f32, |acc, s| acc.max(s.abs()));
    let rms = (buffer.iter().map(|s| s * s).sum::<f32>() / buffer.len().max(1) as f32).sqrt();
    println!("  • {label:<52} pico {:.3} · RMS {:.4}", peak, rms);
}

/// Escribe un WAV PCM 16 bits mono.
fn write_wav(path: &str, samples: &[f32], sample_rate: f32) -> std::io::Result<()> {
    use std::io::Write;
    let mut file = std::fs::File::create(path)?;
    let data_len = (samples.len() * 2) as u32;
    file.write_all(b"RIFF")?;
    file.write_all(&(36 + data_len).to_le_bytes())?;
    file.write_all(b"WAVEfmt ")?;
    file.write_all(&16u32.to_le_bytes())?;
    file.write_all(&1u16.to_le_bytes())?; // PCM
    file.write_all(&1u16.to_le_bytes())?; // mono
    file.write_all(&(sample_rate as u32).to_le_bytes())?;
    file.write_all(&((sample_rate as u32) * 2).to_le_bytes())?;
    file.write_all(&2u16.to_le_bytes())?;
    file.write_all(&16u16.to_le_bytes())?;
    file.write_all(b"data")?;
    file.write_all(&data_len.to_le_bytes())?;
    let mut pcm = Vec::with_capacity(samples.len() * 2);
    for s in samples {
        let v = (s.clamp(-1.0, 1.0) * 32_767.0) as i16;
        pcm.extend_from_slice(&v.to_le_bytes());
    }
    file.write_all(&pcm)?;
    Ok(())
}

/// Reproduce el buffer por `cpal`, mono duplicado a los canales del dispositivo.
fn play_blocking(samples: Vec<f32>) -> Result<(), String> {
    use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};

    let host = cpal::default_host();
    let device = host
        .default_output_device()
        .ok_or_else(|| "sin dispositivo de salida".to_string())?;
    let config = device.default_output_config().map_err(|e| e.to_string())?;
    let channels = config.channels() as usize;
    let stream_config: cpal::StreamConfig = config.clone().into();
    let sample_rate = config.sample_rate().0 as f32;

    let shared: Arc<Mutex<Vec<f32>>> = Arc::new(Mutex::new(samples));
    let state: Arc<Mutex<usize>> = Arc::new(Mutex::new(0));
    let total = {
        let s = shared.lock().unwrap();
        s.len()
    };
    let src = Arc::clone(&shared);
    let pos = Arc::clone(&state);
    let device_rate_ratio = sample_rate / SAMPLE_RATE;

    let stream = device
        .build_output_stream(
            &stream_config,
            move |data: &mut [f32], _| {
                let samples = src.lock().unwrap();
                let mut i = pos.lock().unwrap();
                for frame in data.chunks_mut(channels) {
                    let idx = (*i as f32 * device_rate_ratio) as usize;
                    let v = samples.get(idx).copied().unwrap_or(0.0);
                    for s in frame.iter_mut() {
                        *s = v;
                    }
                    *i += 1;
                }
            },
            |err| eprintln!("error de stream: {err}"),
            None,
        )
        .map_err(|e| e.to_string())?;
    stream.play().map_err(|e| e.to_string())?;

    let duration = total as f32 / SAMPLE_RATE;
    let start = std::time::Instant::now();
    while start.elapsed().as_secs_f32() < duration + 0.25 {
        std::thread::sleep(std::time::Duration::from_millis(50));
    }
    Ok(())
}
