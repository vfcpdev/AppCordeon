use std::sync::{
    atomic::{AtomicBool, Ordering},
    Arc, Mutex, OnceLock,
};

use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use serde::Serialize;

use super::audio_analysis::chord_mlp::ChordMlpModel;
use super::audio_analysis::fft::{fft_radix2, generate_hann_window};

#[derive(Serialize, Clone, Default)]
#[serde(rename_all = "camelCase")]
pub struct MicDetectionState {
    pub active: bool,
    pub level: f32,
    pub midi: Option<u8>,
    pub note_name: Option<String>,
    pub chord_symbol: Option<String>,
    pub chord_name: Option<String>,
}

struct MicCaptureEngine {
    running: Arc<AtomicBool>,
    ring: Arc<Mutex<Vec<f32>>>,
    sample_rate: Arc<Mutex<f32>>,
    _stream: Mutex<Option<cpal::Stream>>,
}

// `cpal::Stream` en Windows WASAPI es seguro detrás de `Mutex` para mantenerlo vivo.
unsafe impl Send for MicCaptureEngine {}
unsafe impl Sync for MicCaptureEngine {}

static MIC_ENGINE: OnceLock<MicCaptureEngine> = OnceLock::new();

const NOTE_NAMES_LAT: [&str; 12] = [
    "Do", "Do♯", "Re", "Mi♭", "Mi", "Fa", "Fa♯", "Sol", "Sol♯", "La", "Si♭", "Si",
];
const NOTE_NAMES_ALE: [&str; 12] = [
    "C", "C#", "D", "Eb", "E", "F", "F#", "G", "G#", "A", "Bb", "B",
];
const QUALITY_SYMBOLS: [&str; 6] = ["", "m", "7", "m7", "sus2", "sus4"];
const QUALITY_NAMES: [&str; 6] = [
    "Mayor",
    "Menor",
    "7ma",
    "Menor 7ma",
    "Sus2",
    "Sus4",
];

pub fn start_mic_capture() -> Result<(), String> {
    let engine = MIC_ENGINE.get_or_init(|| MicCaptureEngine {
        running: Arc::new(AtomicBool::new(false)),
        ring: Arc::new(Mutex::new(Vec::with_capacity(8192))),
        sample_rate: Arc::new(Mutex::new(44100.0)),
        _stream: Mutex::new(None),
    });

    if engine.running.load(Ordering::SeqCst) {
        return Ok(());
    }

    let host = cpal::default_host();
    let device = host
        .default_input_device()
        .ok_or_else(|| "No se encontró micrófono de entrada en Windows.".to_string())?;
    let config = device
        .default_input_config()
        .map_err(|e| format!("Error al configurar entrada de audio: {}", e))?;

    let sr = config.sample_rate().0 as f32;
    if let Ok(mut sr_guard) = engine.sample_rate.lock() {
        *sr_guard = sr;
    }

    let channels = config.channels() as usize;
    let ring = Arc::clone(&engine.ring);
    let running_flag = Arc::clone(&engine.running);
    running_flag.store(true, Ordering::SeqCst);

    let stream = device
        .build_input_stream(
            &config.into(),
            move |data: &[f32], _| {
                if !running_flag.load(Ordering::Relaxed) {
                    return;
                }
                if let Ok(mut buf) = ring.lock() {
                    for frame in data.chunks(channels.max(1)) {
                        let mono = frame.iter().sum::<f32>() / channels.max(1) as f32;
                        buf.push(mono);
                    }
                    if buf.len() > 8192 {
                        let excess = buf.len() - 8192;
                        buf.drain(0..excess);
                    }
                }
            },
            |_| {},
            None,
        )
        .map_err(|e| format!("No se pudo abrir el flujo del micrófono: {}", e))?;

    stream
        .play()
        .map_err(|e| format!("No se pudo iniciar la captura de micrófono: {}", e))?;

    if let Ok(mut guard) = engine._stream.lock() {
        *guard = Some(stream);
    }
    Ok(())
}

pub fn stop_mic_capture() {
    if let Some(engine) = MIC_ENGINE.get() {
        engine.running.store(false, Ordering::SeqCst);
        if let Ok(mut guard) = engine._stream.lock() {
            *guard = None;
        }
        if let Ok(mut buf) = engine.ring.lock() {
            buf.clear();
        }
    }
}

pub fn poll_mic_detection() -> MicDetectionState {
    let Some(engine) = MIC_ENGINE.get() else {
        return MicDetectionState::default();
    };
    if !engine.running.load(Ordering::SeqCst) {
        return MicDetectionState::default();
    }

    let sr = engine
        .sample_rate
        .lock()
        .map(|g| *g)
        .unwrap_or(44100.0);

    let samples: Vec<f32> = {
        let Ok(buf) = engine.ring.lock() else {
            return MicDetectionState {
                active: true,
                ..Default::default()
            };
        };
        if buf.len() < 4096 {
            return MicDetectionState {
                active: true,
                ..Default::default()
            };
        }
        buf[buf.len() - 4096..].to_vec()
    };

    let rms = (samples.iter().map(|s| s * s).sum::<f32>() / samples.len() as f32).sqrt();
    if rms < 0.008 {
        return MicDetectionState {
            active: true,
            level: rms,
            ..Default::default()
        };
    }

    const WIN: usize = 4096;
    let win = generate_hann_window(WIN);
    let mut real = vec![0.0_f32; WIN];
    let mut imag = vec![0.0_f32; WIN];
    for i in 0..WIN {
        real[i] = samples[i] * win[i];
    }
    fft_radix2(&mut real, &mut imag);

    // 1. Nota dominante por pico espectral
    let bin_hz = sr / WIN as f32;
    let min_bin = (65.0 / bin_hz).ceil() as usize;
    let max_bin = ((1400.0 / bin_hz).floor() as usize).min(WIN / 2 - 1);
    let mut best_bin = min_bin;
    let mut best_mag = 0.0_f32;
    for k in min_bin..=max_bin {
        let mag = (real[k] * real[k] + imag[k] * imag[k]).sqrt();
        if mag > best_mag {
            best_mag = mag;
            best_bin = k;
        }
    }

    let freq = best_bin as f32 * bin_hz;
    let midi_f = 12.0 * (freq / 440.0).log2() + 69.0;
    let midi_u8 = midi_f.round().clamp(36.0, 96.0) as u8;
    let pc = (midi_u8 % 12) as usize;
    let oct = (midi_u8 as i32 / 12) - 1;
    let note_name = format!("{}{}", NOTE_NAMES_LAT[pc], oct);

    // 2. Acorde mediante el mini-modelo MLP sobre el cromagrama
    let mut bass = [0.0_f32; 12];
    let mut harm = [0.0_f32; 12];
    let min_c_bin = (45.0 / bin_hz).ceil() as usize;
    let max_c_bin = ((2400.0 / bin_hz).floor() as usize).min(WIN / 2 - 1);
    for k in min_c_bin..=max_c_bin {
        let f = k as f32 * bin_hz;
        let mag = (real[k] * real[k] + imag[k] * imag[k]).sqrt();
        let m = 12.0 * (f / 440.0).log2() + 69.0;
        let p = ((m.round() as i32 % 12) + 12) as usize % 12;
        if f < 260.0 {
            bass[p] += mag;
        } else {
            harm[p] += mag;
        }
    }
    let norm_b = bass.iter().map(|v| v * v).sum::<f32>().sqrt().max(1e-6);
    let norm_h = harm.iter().map(|v| v * v).sum::<f32>().sqrt().max(1e-6);
    for p in 0..12 {
        bass[p] /= norm_b;
        harm[p] /= norm_h;
    }

    let probs = ChordMlpModel::predict_probs(&harm, &bass);
    let mut best_cls = 0usize;
    let mut best_prob = 0.0_f32;
    for (idx, &p) in probs.iter().enumerate() {
        if p > best_prob {
            best_prob = p;
            best_cls = idx;
        }
    }
    let root = best_cls / ChordMlpModel::NUM_QUALITIES;
    let q_idx = best_cls % ChordMlpModel::NUM_QUALITIES;

    MicDetectionState {
        active: true,
        level: rms.min(1.0),
        midi: Some(midi_u8),
        note_name: Some(note_name),
        chord_symbol: Some(format!("{}{}", NOTE_NAMES_ALE[root], QUALITY_SYMBOLS[q_idx])),
        chord_name: Some(format!("{} {}", NOTE_NAMES_LAT[root], QUALITY_NAMES[q_idx])),
    }
}
