use crate::voice::AccordionVoice;

pub const MAX_POLYPHONY: usize = 32;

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

pub struct AccordionSynth {
    pub sample_rate: f32,
    pub master_volume: f32,
    voices: Vec<AccordionVoice>,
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
}

impl AccordionSynth {
    pub fn new(sample_rate: f32) -> Self {
        let safe_sr = if sample_rate <= 0.0 { 44100.0 } else { sample_rate };
        let mut voices = Vec::with_capacity(MAX_POLYPHONY);
        for _ in 0..MAX_POLYPHONY {
            voices.push(AccordionVoice::new(safe_sr));
        }
        Self {
            sample_rate: safe_sr,
            master_volume: 0.85,
            voices,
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
            track_sample_rate: 44100.0,
            track_playing: false,
            track_pos: 0.0,
            track_volume: 0.8,
            track_rate: 1.0,
            track_pitch_semitones: 0,
            track_grain_phase: 0.0,
        }
    }

    pub fn track_load_pcm(&mut self, samples: Vec<f32>, sample_rate: f32) -> f64 {
        self.track_original_samples = samples.clone();
        self.track_samples = if self.track_pitch_semitones != 0 {
            crate::pitch_shifter::pitch_shift_wsola(&samples, self.track_pitch_semitones)
        } else {
            samples
        };
        self.track_sample_rate = if sample_rate > 0.0 { sample_rate } else { 44100.0 };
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
        self.track_rate = if rate.is_finite() { rate.clamp(0.25, 3.0) } else { 1.0 };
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
        let len = self.track_samples.len();
        if len == 0 || pos < 0.0 {
            return 0.0;
        }
        let idx = pos as usize;
        if idx >= len {
            return 0.0;
        }
        let frac = (pos - idx as f64) as f32;
        let s0 = self.track_samples[idx];
        let s1 = if idx + 1 < len { self.track_samples[idx + 1] } else { s0 };
        s0 + (s1 - s0) * frac
    }

    /// Configura el reloj del metrónomo con precisión de muestra (sample-accurate) en Rust.
    pub fn set_metronome(&mut self, active: bool, bpm: f32, volume: f32) {
        let was_active = self.metronome_active;
        self.metronome_active = active;
        self.metronome_bpm = if bpm.is_finite() && bpm >= 20.0 { bpm } else { 120.0 };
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

    /// Ajusta el desplazamiento del primer beat (`first_beat_offset + beatNudgeOffset` en segundos)
    /// para enganchar el metrónomo muestra-a-muestra con la pista en reproducción.
    pub fn set_metronome_offset(&mut self, offset_sec: f64) {
        self.metronome_offset_sec = if offset_sec.is_finite() { offset_sec } else { 0.0 };
        self.metronome_last_track_beat = i64::MIN;
    }

    /// Registra los tiempos dinámicos exactos de cada beat del audio en segundos para seguir
    /// variaciones de velocidad y tempos irregulares muestra-a-muestra sin retardo.
    pub fn set_track_beat_times(&mut self, beats: Vec<f64>) {
        self.track_first_beat_sec = beats.first().copied().unwrap_or(0.0);
        self.track_beat_times = beats;
        self.metronome_last_track_beat = i64::MIN;
    }

    /// Dispara un chasquido seco de metrónomo (18 ms) en el mezclador Rust.
    pub fn play_click(&mut self, is_downbeat: bool, volume: f32) {
        let total = (0.018 * self.sample_rate).round().max(64.0) as usize;
        self.click_total_samples = total;
        self.click_samples_left = total;
        self.click_gain = volume.clamp(0.0, 1.0) * if is_downbeat { 1.4 } else { 1.1 };
        self.click_freq = if is_downbeat { 2200.0 } else { 1850.0 };
        self.click_phase = 0.0;
        self.click_seed = if is_downbeat { 1337 } else { 7331 };
    }

    pub fn set_sample_rate(&mut self, sample_rate: f32) {
        let safe_sr = if sample_rate <= 0.0 { 44100.0 } else { sample_rate };
        self.sample_rate = safe_sr;
        for v in &mut self.voices {
            v.set_sample_rate(safe_sr);
        }
    }

    pub fn set_volume(&mut self, vol: f32) {
        self.master_volume = vol.clamp(0.0, 1.0);
    }
}

impl MidiReceiver for AccordionSynth {
    /// Activa una nota MIDI implementando asignación de voz y robo inteligente (Voice Stealing).
    ///
    /// # Tripla de Hoare:
    /// - {P}: `midi_note <= 127`.
    /// - {Q}: Al menos una voz en `self.voices` está activa con `midi_note`.
    fn note_on(&mut self, midi_note: u8) {
        // 1. Si ya está sonando, refrescarla
        for v in &mut self.voices {
            if v.is_active && v.midi_note == midi_note {
                v.note_on(midi_note);
                return;
            }
        }

        // 2. Asignar a la primera voz inactiva disponible
        for v in &mut self.voices {
            if !v.is_active {
                v.note_on(midi_note);
                return;
            }
        }

        // 3. Robo inteligente de voz (Least Audible Stealing):
        // Robar la voz que tenga el nivel de envolvente más bajo en lugar de siempre la primera.
        if let Some(quietest) = self
            .voices
            .iter_mut()
            .min_by(|a, b| a.envelope.partial_cmp(&b.envelope).unwrap_or(std::cmp::Ordering::Equal))
        {
            quietest.note_on(midi_note);
        }
    }

    fn note_off(&mut self, midi_note: u8) {
        for v in &mut self.voices {
            if v.is_active && v.midi_note == midi_note {
                v.note_off();
            }
        }
    }

    fn all_notes_off(&mut self) {
        for v in &mut self.voices {
            v.note_off();
        }
    }
}

impl DspRenderer for AccordionSynth {
    /// Rellena el buffer estéreo o multicanal PCM intercalado.
    ///
    /// # Tripla de Hoare:
    /// - {P}: `out_buffer` es mutable y `channels > 0`.
    /// - {Q}: Todos los valores en `out_buffer` están estrictamente acotados `[-1.0, 1.0]`
    ///        sin desbordamiento ni `NaN`.
    /// - {I}: Cero asignaciones de memoria dinámica (`no-alloc`) en tiempo real.
    fn process_interleaved(&mut self, out_buffer: &mut [f32], channels: usize) {
        if channels == 0 || out_buffer.is_empty() {
            return;
        }

        let num_frames = out_buffer.len() / channels;
        let track_synced_metronome =
            self.metronome_active && self.track_playing && !self.track_samples.is_empty();
        let samples_per_beat = if self.metronome_active && !track_synced_metronome && self.metronome_bpm > 0.0 {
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
                            self.play_click(beat_idx.rem_euclid(4) == 0, self.metronome_volume);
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
                            self.play_click(beat_idx.rem_euclid(4) == 0, self.metronome_volume);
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
                    self.play_click(self.metronome_beat == 0, self.metronome_volume);
                }
            }
            let mut sum = 0.0f32;
            for v in &mut self.voices {
                if v.is_active {
                    sum += v.next_sample();
                }
            }

            if self.click_samples_left > 0 {
                let elapsed = (self.click_total_samples - self.click_samples_left) as f32;
                let progress = elapsed / self.click_total_samples as f32;
                let env = (-progress * 6.5).exp();
                self.click_seed = self.click_seed.wrapping_mul(1664525).wrapping_add(1013904223);
                let noise = ((self.click_seed >> 16) as f32 / 32768.0) - 1.0;
                self.click_phase += 2.0 * std::f32::consts::PI * self.click_freq / self.sample_rate;
                let snap = (noise * 0.65 + self.click_phase.sin() * 0.35) * env * self.click_gain;
                sum += snap;
                self.click_samples_left -= 1;
            }

            if self.track_playing && !self.track_samples.is_empty() {
                let step = (self.track_rate as f64) * (self.track_sample_rate as f64) / (self.sample_rate as f64);
                let sample = self.sample_track_at(self.track_pos);
                sum += sample * self.track_volume * 1.8;
                self.track_pos += step;
                if self.track_pos >= (self.track_samples.len() as f64) {
                    self.track_playing = false;
                    self.track_pos = 0.0;
                }
            }

            // Saturación armónica suave (soft-clipping) simulando la resonancia de la caja acústica:
            // Invariante matemático: tanh(x) \in (-1.0, 1.0) para todo x real.
            let out = (sum * self.master_volume * 0.45).tanh();

            for ch in 0..channels {
                out_buffer[frame * channels + ch] = out;
            }
        }
    }
}
