//! Mezclador polifónico del acordeón.
//!
//! El [`AccordionSynth`] es el único punto que conoce a todas las voces: decide
//! cuántas lengüetas están abiertas, reparte el aire del fuelle (*air
//! starvation*), separa la reverberación de la mano izquierda (bajos Stradella)
//! y aplica el limitador cálido de salida.
//!
//! ### Flujo por muestra
//! 1. [`BellowsDynamics`] convierte la presión → `(amplitud, cents, brillo)`.
//! 2. [`MechanicalNoise`] dispara el clic de válvula al abrir/cerrar teclas.
//! 3. Total de lengüetas abiertas = Σ `active_reed_count()` → sag global.
//! 4. Cada voz se renderiza (perfil × detune × envolvente) y aporta a:
//!    - bus de melodía (mano derecha) o
//!    - bus de bajos (mano izquierda), con realce `BASS_BOOST_DB` en 80–300 Hz.
//! 5. Luces de la onda de la pista + metrónomo.
//! 6. Mezcla, `tanh` de saturación acústica y hard-clip de seguridad.
//!
//! Nada de este módulo reserva memoria dentro de [`DspRenderer::process_interleaved`].

use crate::dsp::{tuning, BellowsDynamics, Biquad, MechanicalNoise};
use crate::voice::{AccordionVoice, ReedBank};

/// Máximo de voces simultáneas (notas de las dos manos).
pub const MAX_POLYPHONY: usize = 32;

/// Ganancia de los bajos Stradella (mano izquierda) en la banda 80–300 Hz.
const BASS_BOOST_DB: f32 = 3.0;
/// Ganancia general de las voces antes del limitador.
const VOICE_GAIN: f32 = 0.50;

/// Segregación de Interfaz para recepción de eventos MIDI (ISP).
pub trait MidiReceiver {
    fn note_on(&mut self, midi_note: u8);
    fn note_off(&mut self, midi_note: u8);
    fn all_notes_off(&mut self);
}

/// Segregación de Interfaz para renderizado de señal de audio DSP (ISP & DIP).
pub trait DspRenderer {
    fn process_interleaved(&mut self, out_buffer: &mut [f32], channels: usize);
    fn process_buffer(&mut self, out_buffer: &mut [f32]) {
        self.process_interleaved(out_buffer, 1);
    }
}

/// Cola de mensajes MIDI sin asignaciones (productor/consumidor por índices).
#[derive(Clone, Copy, Debug)]
pub enum SynthCommand {
    NoteOn(u8),
    NoteOff(u8),
    AllNotesOff,
    SetBank(ReedBank),
    SetBellows(f32),
}

/// Capacidad de la cola de eventos entre el hilo UI y el hilo de audio.
pub const COMMAND_QUEUE_SIZE: usize = 64;

pub struct AccordionSynth {
    pub sample_rate: f32,
    pub master_volume: f32,
    voices: Vec<AccordionVoice>,

    /// Presión objetivo del fuelle `0..1` (la fija la UI o la expresión).
    bellows_target: [f32; 2],
    bellows: [BellowsDynamics; 2],
    key_click: [MechanicalNoise; 2],
    panel_volumes: [f32; 2],

    /// Efecto relegado a la mano izquierda (bajos): realce 80–300 Hz.
    bass_body: [Biquad; 2],
    bass_presence: [Biquad; 2],
    /// Notas asignadas a la mano izquierda (bajos Stradella).
    bass_notes: Vec<u8>,

    // ── Metrónomo y pista de audio (funcionalidad del producto existente) ──
    click_samples_left: usize,
    click_total_samples: usize,
    click_gain: f32,
    click_seed: u32,
    click_phase: f32,
    click_freq: f32,
    metronome_active: bool,
    metronome_bpm: f32,
    metronome_volume: f32,
    metronome_sample_pos: f64,
    metronome_beat: u8,
    metronome_offset_sec: f64,
    metronome_last_track_beat: i64,
    track_beat_times: Vec<f64>,
    track_first_beat_sec: f64,
    track_original_samples: Vec<f32>,
    track_samples: Vec<f32>,
    track_sample_rate: f32,
    track_playing: bool,
    track_pos: f64,
    track_volume: f32,
    track_rate: f32,
    track_pitch_semitones: i32,
    track_grain_phase: f32,
    track2_original_samples: Vec<f32>,
    track2_samples: Vec<f32>,
    track2_sample_rate: f32,
    track2_playing: bool,
    track2_pos: f64,
    track2_volume: f32,
    track2_rate: f32,
    track2_pitch_semitones: i32,
    track2_grain_phase: f32,
}

impl AccordionSynth {
    pub fn new(sample_rate: f32) -> Self {
        let safe_sr = if sample_rate.is_finite() && sample_rate > 0.0 {
            sample_rate
        } else {
            44_100.0
        };
        let mut voices = Vec::with_capacity(MAX_POLYPHONY);
        for _ in 0..MAX_POLYPHONY {
            voices.push(AccordionVoice::new(safe_sr));
        }
        Self {
            sample_rate: safe_sr,
            master_volume: 0.85,
            voices,
            bellows_target: [0.0; 2],
            bellows: std::array::from_fn(|_| BellowsDynamics::new(safe_sr)),
            key_click: [
                MechanicalNoise::new(0xC1C1_A5A5),
                MechanicalNoise::new(0xC1C1_A5A6),
            ],
            panel_volumes: [0.8; 2],
            bass_body: std::array::from_fn(|_| {
                Biquad::peaking(safe_sr, tuning::BODY_HZ, 0.8, BASS_BOOST_DB)
            }),
            bass_presence: std::array::from_fn(|_| {
                Biquad::peaking(safe_sr, 160.0, 1.0, BASS_BOOST_DB * 0.6)
            }),
            bass_notes: Vec::with_capacity(8),
            click_samples_left: 0,
            click_total_samples: 1,
            click_gain: 0.0,
            click_seed: 1337,
            click_phase: 0.0,
            click_freq: 2200.0,
            metronome_active: false,
            metronome_bpm: 120.0,
            metronome_volume: 0.85,
            metronome_sample_pos: 0.0,
            metronome_beat: 0,
            metronome_offset_sec: 0.0,
            metronome_last_track_beat: i64::MIN,
            track_beat_times: Vec::new(),
            track_first_beat_sec: 0.0,
            track_original_samples: Vec::new(),
            track_samples: Vec::new(),
            track_sample_rate: 44_100.0,
            track_playing: false,
            track_pos: 0.0,
            track_volume: 0.8,
            track_rate: 1.0,
            track_pitch_semitones: 0,
            track_grain_phase: 0.0,
            track2_original_samples: Vec::new(),
            track2_samples: Vec::new(),
            track2_sample_rate: 44_100.0,
            track2_playing: false,
            track2_pos: 0.0,
            track2_volume: 0.8,
            track2_rate: 1.0,
            track2_pitch_semitones: 0,
            track2_grain_phase: 0.0,
        }
    }

    // ─────────────────────────── Expresión / fuelle ───────────────────────────

    /// Presión del fuelle objetivo (`0.0` cerrado, `1.0` máxima).
    /// El motor la suaviza internamente, así que se puede llamar por frame.
    pub fn set_bellows_pressure(&mut self, pressure: f32) {
        self.set_bellows_pressure_for_panel(1, pressure);
    }

    pub fn set_bellows_pressure_for_panel(&mut self, accordion_number: u8, pressure: f32) {
        let Some(panel) = Self::panel_index(accordion_number) else {
            return;
        };
        self.bellows_target[panel] = if pressure.is_finite() {
            pressure.clamp(0.0, 1.0)
        } else {
            0.0
        };
    }

    /// Presión suavizada actual (útil para tests y UI).
    pub fn bellows_pressure(&self) -> f32 {
        self.bellows[0].current()
    }

    /// Cambia el registro de lengüetas de todas las voces (8', 16', musette…).
    pub fn set_bank(&mut self, bank: ReedBank) {
        for v in &mut self.voices {
            v.set_bank(bank);
        }
    }

    /// Marca un conjunto de notas como mano izquierda (bajos Stradella): usan
    /// registro 16'+8', ataque más neto y el bus de graves con realce 80–300 Hz.
    /// La lista persiste entre `note_on`; llamar con `&[]` para limpiarla.
    pub fn set_bass_notes(&mut self, notes: &[u8]) {
        self.bass_notes.clear();
        self.bass_notes.extend_from_slice(notes);
        for v in &mut self.voices {
            if v.is_active && self.bass_notes.contains(&v.midi_note) {
                v.set_bass_side(true);
            }
        }
    }

    /// Aplica comandos encolados por el hilo de UI (sin locks innecesarios).
    pub fn apply_command(&mut self, cmd: SynthCommand) {
        match cmd {
            SynthCommand::NoteOn(n) => self.note_on(n),
            SynthCommand::NoteOff(n) => self.note_off(n),
            SynthCommand::AllNotesOff => self.all_notes_off(),
            SynthCommand::SetBank(b) => self.set_bank(b),
            SynthCommand::SetBellows(p) => self.set_bellows_pressure(p),
        }
    }

    pub fn set_sample_rate(&mut self, sample_rate: f32) {
        let safe_sr = if sample_rate.is_finite() && sample_rate > 0.0 {
            sample_rate
        } else {
            44_100.0
        };
        self.sample_rate = safe_sr;
        for v in &mut self.voices {
            v.set_sample_rate(safe_sr);
        }
        for panel in 0..2 {
            self.bellows[panel].set_sample_rate(safe_sr);
            self.key_click[panel].set_sample_rate(safe_sr);
            self.bass_body[panel] = Biquad::peaking(safe_sr, tuning::BODY_HZ, 0.8, BASS_BOOST_DB);
            self.bass_presence[panel] = Biquad::peaking(safe_sr, 160.0, 1.0, BASS_BOOST_DB * 0.6);
        }
    }

    pub fn set_volume(&mut self, vol: f32) {
        self.master_volume = if vol.is_finite() {
            vol.clamp(0.0, 1.0)
        } else {
            0.0
        };
    }

    pub fn set_panel_volume(&mut self, accordion_number: u8, volume: f32) -> bool {
        let Some(panel) = Self::panel_index(accordion_number) else {
            return false;
        };
        self.panel_volumes[panel] = if volume.is_finite() {
            volume.clamp(0.0, 1.0)
        } else {
            0.0
        };
        true
    }

    fn panel_index(accordion_number: u8) -> Option<usize> {
        match accordion_number {
            1 => Some(0),
            2 => Some(1),
            _ => None,
        }
    }

    /// Número total de lengüetas abiertas (fuente del sag / compresión física).
    pub fn open_reed_count(&self) -> usize {
        self.voices.iter().map(|v| v.active_reed_count()).sum()
    }

    // ─────────────────────────── Pista de audio ───────────────────────────

    pub fn track_load_pcm(&mut self, samples: Vec<f32>, sample_rate: f32) -> f64 {
        self.track_original_samples = samples.clone();
        self.track_samples = if self.track_pitch_semitones != 0 {
            crate::pitch_shifter::pitch_shift_wsola(&samples, self.track_pitch_semitones)
        } else {
            samples
        };
        self.track_sample_rate = if sample_rate > 0.0 {
            sample_rate
        } else {
            44_100.0
        };
        self.track_pos = 0.0;
        self.track_playing = false;
        self.track_grain_phase = 0.0;
        self.metronome_last_track_beat = i64::MIN;
        self.track_beat_times.clear();
        self.track_first_beat_sec = 0.0;
        self.track_duration()
    }

    pub fn track_play(&mut self) {
        if !self.track_samples.is_empty() {
            self.track_playing = true;
            self.metronome_last_track_beat = i64::MIN;
        }
    }

    pub fn track_pause(&mut self) {
        self.track_playing = false;
        self.metronome_last_track_beat = i64::MIN;
    }

    pub fn track_stop(&mut self) {
        self.track_playing = false;
        self.track_pos = 0.0;
        self.track_grain_phase = 0.0;
        self.metronome_last_track_beat = i64::MIN;
    }

    pub fn track_seek(&mut self, seconds: f64) {
        if self.track_samples.is_empty() {
            return;
        }
        let target = (seconds.max(0.0) * (self.track_sample_rate as f64))
            .min((self.track_samples.len() - 1) as f64);
        self.track_pos = target;
        self.metronome_last_track_beat = i64::MIN;
    }

    pub fn track_set_volume(&mut self, volume: f32) {
        self.track_volume = volume.clamp(0.0, 1.0);
    }

    pub fn track_set_rate(&mut self, rate: f32) {
        self.track_rate = if rate.is_finite() {
            rate.clamp(0.25, 3.0)
        } else {
            1.0
        };
    }

    pub fn track_set_pitch(&mut self, semitones: i32) {
        let clamped = semitones.clamp(-12, 12);
        if clamped == self.track_pitch_semitones {
            return;
        }
        self.track_pitch_semitones = clamped;
        if self.track_original_samples.is_empty() {
            return;
        }
        self.track_samples = if clamped == 0 {
            self.track_original_samples.clone()
        } else {
            crate::pitch_shifter::pitch_shift_wsola(&self.track_original_samples, clamped)
        };
    }

    /// Devuelve una copia del PCM original si el pitch solicitado difiere del actual,
    /// para renderizar WSOLA fuera del lock de audio en tiempo real.
    pub fn prepare_pitch_render(&mut self, semitones: i32) -> Option<(i32, Vec<f32>)> {
        let clamped = semitones.clamp(-12, 12);
        if clamped == self.track_pitch_semitones {
            return None;
        }
        if self.track_original_samples.is_empty() {
            self.track_pitch_semitones = clamped;
            return None;
        }
        if clamped == 0 {
            self.track_pitch_semitones = 0;
            self.track_samples = self.track_original_samples.clone();
            return None;
        }
        Some((clamped, self.track_original_samples.clone()))
    }

    /// Intercambio atómico del buffer transpuesto preservando `track_pos` y `track_beat_times`.
    pub fn apply_rendered_pitch(&mut self, semitones: i32, rendered: Vec<f32>) {
        if rendered.len() == self.track_original_samples.len() {
            self.track_pitch_semitones = semitones.clamp(-12, 12);
            self.track_samples = rendered;
        }
    }

    pub fn track_position(&self) -> f64 {
        if self.track_sample_rate <= 0.0 {
            return 0.0;
        }
        self.track_pos / (self.track_sample_rate as f64)
    }

    pub fn track_duration(&self) -> f64 {
        if self.track_samples.is_empty() || self.track_sample_rate <= 0.0 {
            return 0.0;
        }
        (self.track_samples.len() as f64) / (self.track_sample_rate as f64)
    }

    #[inline]
    fn sample_track_at(&self, pos: f64) -> f32 {
        Self::sample_pcm_at(&self.track_samples, pos)
    }

    #[inline]
    fn sample_pcm_at(samples: &[f32], pos: f64) -> f32 {
        let len = samples.len();
        if len == 0 || pos < 0.0 {
            return 0.0;
        }
        let idx = pos as usize;
        if idx >= len {
            return 0.0;
        }
        let frac = (pos - idx as f64) as f32;
        let s0 = samples[idx];
        let s1 = if idx + 1 < len { samples[idx + 1] } else { s0 };
        s0 + (s1 - s0) * frac
    }

    // ─────────────────────────── Pista multipista (Slot 0 / 1) ───────────────────────────

    pub fn track_slot_load_pcm(&mut self, slot: i32, samples: Vec<f32>, sample_rate: f32) -> f64 {
        if slot == 0 {
            return self.track_load_pcm(samples, sample_rate);
        }
        self.track2_original_samples = samples.clone();
        self.track2_samples = if self.track2_pitch_semitones != 0 {
            crate::pitch_shifter::pitch_shift_wsola(&samples, self.track2_pitch_semitones)
        } else {
            samples
        };
        self.track2_sample_rate = if sample_rate > 0.0 {
            sample_rate
        } else {
            44_100.0
        };
        self.track2_pos = 0.0;
        self.track2_playing = false;
        self.track2_grain_phase = 0.0;
        self.track_slot_duration(slot)
    }

    pub fn track_slot_play(&mut self, slot: i32) {
        if slot == 0 {
            self.track_play();
        } else if !self.track2_samples.is_empty() {
            self.track2_playing = true;
        }
    }

    pub fn track_slot_pause(&mut self, slot: i32) {
        if slot == 0 {
            self.track_pause();
        } else {
            self.track2_playing = false;
        }
    }

    pub fn track_slot_stop(&mut self, slot: i32) {
        if slot == 0 {
            self.track_stop();
        } else {
            self.track2_playing = false;
            self.track2_pos = 0.0;
            self.track2_grain_phase = 0.0;
        }
    }

    pub fn track_slot_seek(&mut self, slot: i32, seconds: f64) {
        if slot == 0 {
            self.track_seek(seconds);
            return;
        }
        if self.track2_samples.is_empty() {
            return;
        }
        let target = (seconds.max(0.0) * (self.track2_sample_rate as f64))
            .min((self.track2_samples.len() - 1) as f64);
        self.track2_pos = target;
    }

    pub fn track_slot_set_volume(&mut self, slot: i32, volume: f32) {
        if slot == 0 {
            self.track_set_volume(volume);
        } else {
            self.track2_volume = volume.clamp(0.0, 1.0);
        }
    }

    pub fn track_slot_set_rate(&mut self, slot: i32, rate: f32) {
        if slot == 0 {
            self.track_set_rate(rate);
        } else {
            self.track2_rate = if rate.is_finite() {
                rate.clamp(0.25, 3.0)
            } else {
                1.0
            };
        }
    }

    pub fn prepare_pitch_render_slot(
        &mut self,
        slot: i32,
        semitones: i32,
    ) -> Option<(i32, Vec<f32>)> {
        if slot == 0 {
            return self.prepare_pitch_render(semitones);
        }
        let clamped = semitones.clamp(-12, 12);
        if clamped == self.track2_pitch_semitones {
            return None;
        }
        if self.track2_original_samples.is_empty() {
            self.track2_pitch_semitones = clamped;
            return None;
        }
        if clamped == 0 {
            self.track2_pitch_semitones = 0;
            self.track2_samples = self.track2_original_samples.clone();
            return None;
        }
        Some((clamped, self.track2_original_samples.clone()))
    }

    pub fn apply_rendered_pitch_slot(&mut self, slot: i32, semitones: i32, rendered: Vec<f32>) {
        if slot == 0 {
            self.apply_rendered_pitch(semitones, rendered);
            return;
        }
        if rendered.len() == self.track2_original_samples.len() {
            self.track2_pitch_semitones = semitones.clamp(-12, 12);
            self.track2_samples = rendered;
        }
    }

    pub fn track_slot_position(&self, slot: i32) -> f64 {
        if slot == 0 {
            return self.track_position();
        }
        if self.track2_sample_rate <= 0.0 {
            return 0.0;
        }
        self.track2_pos / (self.track2_sample_rate as f64)
    }

    pub fn track_slot_duration(&self, slot: i32) -> f64 {
        if slot == 0 {
            return self.track_duration();
        }
        if self.track2_samples.is_empty() || self.track2_sample_rate <= 0.0 {
            return 0.0;
        }
        (self.track2_samples.len() as f64) / (self.track2_sample_rate as f64)
    }

    // ─────────────────────────── Metrónomo ───────────────────────────

    /// Configura el reloj del metrónomo con precisión de muestra en Rust.
    pub fn set_metronome(&mut self, active: bool, bpm: f32, volume: f32) {
        let was_active = self.metronome_active;
        self.metronome_active = active;
        self.metronome_bpm = if bpm.is_finite() && bpm >= 20.0 {
            bpm
        } else {
            120.0
        };
        self.metronome_volume = volume.clamp(0.0, 1.0);
        if active && !was_active {
            self.metronome_sample_pos = 0.0;
            self.metronome_beat = 0;
            self.metronome_last_track_beat = i64::MIN;
            if !self.track_playing || self.track_samples.is_empty() {
                self.play_click(true, self.metronome_volume);
            }
        } else if !active {
            self.metronome_last_track_beat = i64::MIN;
        }
    }

    /// Ajusta el desplazamiento del primer beat en segundos.
    pub fn set_metronome_offset(&mut self, offset_sec: f64) {
        self.metronome_offset_sec = if offset_sec.is_finite() {
            offset_sec
        } else {
            0.0
        };
        self.metronome_last_track_beat = i64::MIN;
    }

    /// Registra los tiempos exactos de cada beat del audio (segundos).
    pub fn set_track_beat_times(&mut self, beats: Vec<f64>) {
        self.track_first_beat_sec = beats.first().copied().unwrap_or(0.0);
        self.track_beat_times = beats;
        self.metronome_last_track_beat = i64::MIN;
    }

    /// Dispara un chasquido seco de metrónomo (18 ms).
    pub fn play_click(&mut self, is_downbeat: bool, volume: f32) {
        let total = (0.018 * self.sample_rate).round().max(64.0) as usize;
        self.click_total_samples = total;
        self.click_samples_left = total;
        self.click_gain = volume.clamp(0.0, 1.0) * if is_downbeat { 1.4 } else { 1.1 };
        self.click_freq = if is_downbeat { 2200.0 } else { 1850.0 };
        self.click_phase = 0.0;
        self.click_seed = if is_downbeat { 1337 } else { 7331 };
    }

    #[inline]
    fn next_click_sample(&mut self) -> f32 {
        if self.click_samples_left == 0 {
            return 0.0;
        }
        let elapsed = (self.click_total_samples - self.click_samples_left) as f32;
        let env = (-(elapsed / self.click_total_samples as f32) * 6.5).exp();
        self.click_seed = self
            .click_seed
            .wrapping_mul(1_664_525)
            .wrapping_add(1_013_904_223);
        let noise = ((self.click_seed >> 16) as f32 / 32768.0) - 1.0;
        self.click_phase = (self.click_phase
            + 2.0 * std::f32::consts::PI * self.click_freq / self.sample_rate)
            .fract();
        let snap = (noise * 0.65 + (self.click_phase * std::f32::consts::TAU).sin() * 0.35)
            * env
            * self.click_gain;
        self.click_samples_left -= 1;
        snap
    }

    // ─────────────────────────── Voces ───────────────────────────

    /// Voces activas con `midi_note` (para tests de mezcla).
    pub fn active_notes(&self) -> impl Iterator<Item = u8> + '_ {
        self.voices
            .iter()
            .filter(|v| v.is_active)
            .map(|v| v.midi_note)
    }
}

impl AccordionSynth {
    pub fn note_on_for_panel(&mut self, accordion_number: u8, midi_note: u8) {
        let Some(panel) = Self::panel_index(accordion_number) else {
            return;
        };
        let start = panel * (MAX_POLYPHONY / 2);
        let end = start + (MAX_POLYPHONY / 2);
        let is_bass = self.bass_notes.contains(&midi_note);
        for v in &mut self.voices[start..end] {
            if v.is_active && v.midi_note == midi_note {
                v.accordion_number = accordion_number;
                v.set_bass_side(is_bass);
                v.note_on(midi_note);
                self.key_click[panel].trigger(0.8);
                return;
            }
        }

        for v in &mut self.voices[start..end] {
            if !v.is_active {
                v.accordion_number = accordion_number;
                v.set_bass_side(is_bass);
                if is_bass {
                    v.set_bank(ReedBank::BassoonClarinet);
                }
                v.note_on(midi_note);
                self.key_click[panel].trigger(0.8);
                return;
            }
        }

        if let Some(quietest) = self.voices[start..end].iter_mut().min_by(|a, b| {
            a.envelope_level()
                .partial_cmp(&b.envelope_level())
                .unwrap_or(std::cmp::Ordering::Equal)
        }) {
            quietest.accordion_number = accordion_number;
            quietest.set_bass_side(is_bass);
            if is_bass {
                quietest.set_bank(ReedBank::BassoonClarinet);
            }
            quietest.note_on(midi_note);
            self.key_click[panel].trigger(0.8);
        }
    }

    pub fn note_off_for_panel(&mut self, accordion_number: u8, midi_note: u8) {
        let Some(panel) = Self::panel_index(accordion_number) else {
            return;
        };
        for v in &mut self.voices {
            if v.is_active && v.accordion_number == accordion_number && v.midi_note == midi_note {
                v.note_off();
                self.key_click[panel].trigger(0.5);
            }
        }
    }

    pub fn all_notes_off_for_panel(&mut self, accordion_number: u8) {
        let Some(panel) = Self::panel_index(accordion_number) else {
            return;
        };
        let start = panel * (MAX_POLYPHONY / 2);
        let end = start + (MAX_POLYPHONY / 2);
        for voice in &mut self.voices[start..end] {
            if voice.is_active {
                voice.note_off();
            }
        }
    }
}

impl MidiReceiver for AccordionSynth {
    fn note_on(&mut self, midi_note: u8) {
        self.note_on_for_panel(1, midi_note);
    }

    fn note_off(&mut self, midi_note: u8) {
        self.note_off_for_panel(1, midi_note);
    }

    fn all_notes_off(&mut self) {
        for v in &mut self.voices {
            v.note_off();
        }
    }
}

impl DspRenderer for AccordionSynth {
    /// Rellena el buffer PCM intercalado (mono o multicanal, mismo contenido).
    ///
    /// # Tripla de Hoare:
    /// - {P}: `out_buffer` no vacío y `channels > 0`.
    /// - {Q}: Todos los valores quedan en `[-1.0, 1.0]` y son finitos.
    /// - {I}: Cero asignaciones de memoria dinámica (`no-alloc`).
    fn process_interleaved(&mut self, out_buffer: &mut [f32], channels: usize) {
        if channels == 0 || out_buffer.is_empty() {
            return;
        }

        let num_frames = out_buffer.len() / channels;
        let track_synced_metronome =
            self.metronome_active && self.track_playing && !self.track_samples.is_empty();
        let samples_per_beat =
            if self.metronome_active && !track_synced_metronome && self.metronome_bpm > 0.0 {
                let eff_bpm = (self.metronome_bpm as f64) * (self.track_rate as f64);
                (self.sample_rate as f64) * 60.0 / eff_bpm.max(20.0)
            } else {
                0.0
            };
        let track_beat_dur = if track_synced_metronome && self.metronome_bpm > 0.0 {
            60.0 / (self.metronome_bpm as f64)
        } else {
            0.0
        };

        for frame in 0..num_frames {
            // ── Metrónomo ──────────────────────────────────────────────────
            if track_synced_metronome && !self.track_beat_times.is_empty() {
                let track_sec = self.track_pos / (self.track_sample_rate as f64);
                let nudge = self.metronome_offset_sec - self.track_first_beat_sec;
                let target_t = track_sec - nudge + 0.0005;
                let count = self.track_beat_times.partition_point(|&bt| bt <= target_t);
                if count > 0 {
                    let beat_idx = (count - 1) as i64;
                    if beat_idx != self.metronome_last_track_beat {
                        let pos_in_beat = target_t - self.track_beat_times[count - 1];
                        if self.metronome_last_track_beat != i64::MIN || pos_in_beat < 0.025 {
                            let downbeat = beat_idx.rem_euclid(4) == 0;
                            self.play_click(downbeat, self.metronome_volume);
                        }
                        self.metronome_last_track_beat = beat_idx;
                    }
                } else {
                    self.metronome_last_track_beat = -1;
                }
            } else if track_synced_metronome && track_beat_dur > 0.0 {
                let track_sec = self.track_pos / (self.track_sample_rate as f64);
                let rel = track_sec - self.metronome_offset_sec;
                if rel >= -0.0005 {
                    let rel_pos = rel.max(0.0);
                    let beat_idx = (rel_pos / track_beat_dur).floor() as i64;
                    if beat_idx != self.metronome_last_track_beat {
                        let pos_in_beat = rel_pos - (beat_idx as f64) * track_beat_dur;
                        if self.metronome_last_track_beat != i64::MIN || pos_in_beat < 0.025 {
                            let downbeat = beat_idx.rem_euclid(4) == 0;
                            self.play_click(downbeat, self.metronome_volume);
                        }
                        self.metronome_last_track_beat = beat_idx;
                    }
                } else {
                    self.metronome_last_track_beat = -1;
                }
            } else if self.metronome_active && samples_per_beat > 0.0 {
                self.metronome_sample_pos += 1.0;
                if self.metronome_sample_pos >= samples_per_beat {
                    self.metronome_sample_pos -= samples_per_beat;
                    self.metronome_beat = (self.metronome_beat + 1) % 4;
                    let downbeat = self.metronome_beat == 0;
                    self.play_click(downbeat, self.metronome_volume);
                }
            }

            // ── Fuelle + clic de válvula ──────────────────────────────────
            let bellows_states = [
                self.bellows[0].process(self.bellows_target[0]),
                self.bellows[1].process(self.bellows_target[1]),
            ];
            let mechanical_clicks = [
                self.key_click[0].next_sample(),
                self.key_click[1].next_sample(),
            ];

            let mut open_reeds = [0usize; 2];
            for voice in &self.voices {
                if voice.is_active {
                    let panel = (voice.accordion_number.saturating_sub(1) as usize).min(1);
                    open_reeds[panel] += voice.active_reed_count();
                }
            }
            let mut melody = [0.0f32; 2];
            let mut bass = [0.0f32; 2];
            for v in &mut self.voices {
                if v.is_active {
                    let panel = (v.accordion_number.saturating_sub(1) as usize).min(1);
                    let s = v.next_sample(&bellows_states[panel], open_reeds[panel]);
                    if v.is_bass_side {
                        bass[panel] += s;
                    } else {
                        melody[panel] += s;
                    }
                }
            }

            let mut sum = 0.0f32;
            for panel in 0..2 {
                let bass_shaped = self.bass_presence[panel].process(bass[panel])
                    + self.bass_body[panel].process(bass[panel]) * 0.5;
                let panel_volume = self.panel_volumes[panel];
                sum += (melody[panel] + bass_shaped) * VOICE_GAIN * panel_volume;
                sum += mechanical_clicks[panel] * panel_volume;
            }
            sum += self.next_click_sample();

            if self.track_playing && !self.track_samples.is_empty() {
                let step = (self.track_rate as f64) * (self.track_sample_rate as f64)
                    / (self.sample_rate as f64);
                let sample = self.sample_track_at(self.track_pos);
                sum += sample * self.track_volume * 1.8;
                self.track_pos += step;
                if self.track_pos >= (self.track_samples.len() as f64) {
                    self.track_playing = false;
                    self.track_pos = 0.0;
                }
            }

            if self.track2_playing && !self.track2_samples.is_empty() {
                let step = (self.track2_rate as f64) * (self.track2_sample_rate as f64)
                    / (self.sample_rate as f64);
                let sample = Self::sample_pcm_at(&self.track2_samples, self.track2_pos);
                sum += sample * self.track2_volume * 1.8;
                self.track2_pos += step;
                if self.track2_pos >= (self.track2_samples.len() as f64) {
                    self.track2_playing = false;
                    self.track2_pos = 0.0;
                }
            }

            // Saturación acústica cálida: tanh(x) ∈ (−1, 1) para todo x real.
            let out = ((sum * self.master_volume).tanh()).clamp(-1.0, 1.0);

            for ch in 0..channels {
                out_buffer[frame * channels + ch] = out;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn render(synth: &mut AccordionSynth, frames: usize) -> Vec<f32> {
        let mut buf = vec![0.0f32; frames];
        synth.process_buffer(&mut buf);
        buf
    }

    fn peak(buf: &[f32]) -> f32 {
        buf.iter().fold(0.0f32, |acc, s| acc.max(s.abs()))
    }

    #[test]
    fn silence_when_no_notes() {
        let mut synth = AccordionSynth::new(48_000.0);
        synth.set_bellows_pressure(0.9);
        let buf = render(&mut synth, 4_096);
        assert!(buf.iter().all(|s| s.is_finite()));
        assert!(peak(&buf) < 1e-3);
    }

    #[test]
    fn single_note_with_bellows_expression_sounds() {
        let mut synth = AccordionSynth::new(48_000.0);
        synth.set_bank(ReedBank::Master);
        synth.set_bellows_pressure(0.8);
        synth.note_on(69);
        let buf = render(&mut synth, 24_000);
        assert!(peak(&buf) > 0.02, "la nota debe ser audible");
        assert!(buf.iter().all(|s| s.abs() <= 1.0));
    }

    #[test]
    fn chord_is_not_harsher_than_single_note() {
        let mut single = AccordionSynth::new(48_000.0);
        single.set_bank(ReedBank::Master);
        single.set_bellows_pressure(0.9);
        single.note_on(60);
        let p_single = peak(&render(&mut single, 24_000));

        let mut chord = AccordionSynth::new(48_000.0);
        chord.set_bank(ReedBank::Master);
        chord.set_bellows_pressure(0.9);
        for n in [60, 64, 67] {
            chord.note_on(n);
        }
        let p_chord = peak(&render(&mut chord, 24_000));

        assert!(p_chord <= 1.0);
        // El sag reduce el pico por voz: el acorde no debe saturar notablemente.
        assert!(
            p_chord < p_single * 2.8,
            "acorde ({p_chord}) desproporcionado frente a nota ({p_single})"
        );
        assert_eq!(chord.open_reed_count(), 3 * 6);
    }

    #[test]
    fn all_notes_off_returns_to_silence() {
        let mut synth = AccordionSynth::new(48_000.0);
        synth.set_bellows_pressure(0.8);
        synth.note_on(60);
        synth.note_on(64);
        render(&mut synth, 8_000);
        synth.all_notes_off();
        render(&mut synth, 48_000);
        let tail = render(&mut synth, 4_096);
        assert!(peak(&tail) < 0.01, "pico residual {}", peak(&tail));
    }

    #[test]
    fn commands_drive_the_synth() {
        let mut synth = AccordionSynth::new(44_100.0);
        synth.apply_command(SynthCommand::SetBellows(0.7));
        synth.apply_command(SynthCommand::SetBank(ReedBank::Musette));
        synth.apply_command(SynthCommand::NoteOn(55));
        let buf = render(&mut synth, 8_192);
        assert!(peak(&buf) > 0.01);
        synth.apply_command(SynthCommand::NoteOff(55));
    }

    #[test]
    fn dual_tracks_mix_simultaneously() {
        let sr = 44_100.0;
        let n = 44_100; // 1 segundo
        let tone_a: Vec<f32> = (0..n)
            .map(|i| (2.0 * std::f32::consts::PI * 440.0 * (i as f32) / sr).sin() * 0.25)
            .collect();
        let tone_b: Vec<f32> = (0..n)
            .map(|i| (2.0 * std::f32::consts::PI * 660.0 * (i as f32) / sr).sin() * 0.25)
            .collect();

        let mut synth = AccordionSynth::new(sr);
        let d0 = synth.track_slot_load_pcm(0, tone_a.clone(), sr);
        let d1 = synth.track_slot_load_pcm(1, tone_b.clone(), sr);
        assert!((d0 - 1.0).abs() < 0.01);
        assert!((d1 - 1.0).abs() < 0.01);

        // Solo slot 0
        synth.track_slot_play(0);
        let only_0 = render(&mut synth, 4_410);
        assert!(peak(&only_0) > 0.1);
        assert!(synth.track_slot_position(0) > 0.05);
        assert_eq!(synth.track_slot_position(1), 0.0);

        // Ambos slots simultáneos (0 y 1)
        synth.track_slot_seek(0, 0.0);
        synth.track_slot_play(0);
        synth.track_slot_play(1);
        let both = render(&mut synth, 4_410);
        assert!(synth.track_slot_position(0) > 0.05);
        assert!(synth.track_slot_position(1) > 0.05);

        // La mezcla de ambos difiere de solo slot 0
        let diff: f32 = both
            .iter()
            .zip(only_0.iter())
            .map(|(a, b)| (a - b).abs())
            .fold(0.0, f32::max);
        assert!(diff > 0.05, "la pista 2 no se mezcló en la salida ({diff})");
    }

    #[test]
    fn panel_note_off_and_volume_do_not_affect_the_other_accordion() {
        let mut synth = AccordionSynth::new(44_100.0);
        synth.note_on_for_panel(1, 60);
        synth.note_on_for_panel(2, 60);

        assert_eq!(
            synth
                .voices
                .iter()
                .filter(|voice| voice.is_active && voice.midi_note == 60)
                .count(),
            2
        );

        synth.note_off_for_panel(1, 60);
        let a1 = synth
            .voices
            .iter()
            .find(|voice| voice.accordion_number == 1 && voice.midi_note == 60)
            .unwrap();
        let a2 = synth
            .voices
            .iter()
            .find(|voice| voice.accordion_number == 2 && voice.midi_note == 60)
            .unwrap();
        assert_eq!(a1.state, crate::voice::EnvelopeState::Release);
        assert_eq!(a2.state, crate::voice::EnvelopeState::Attack);

        assert!(synth.set_panel_volume(2, 0.25));
        assert_eq!(synth.panel_volumes, [0.8, 0.25]);
    }
}
