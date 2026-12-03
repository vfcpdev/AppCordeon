//! Modelado acústico realista de acordeón diatónico de 3 lengüetas (MMM Musette Hohner Corona).
//!
//! Incluye:
//! - Banco de **3 lengüetas metálicas libres** (`M0` central + `M+` a +12 cents + `M-` a -9 cents)
//!   con espectro armónico real (armónicos 1..9 de lengüeta libre).
//! - **Filtro resonador de caja / parrilla** (peaking nasal alrededor de ~1.85 kHz + pasa-bajos cálido ~5.6 kHz).
//! - **Transiente sutil de flujo de aire del fuelle** al abrir la válvula de cuero (~18 ms).
//! - **Envolvente natural de fuelle** (ataque 16 ms, caída suave 65 ms) y `no-alloc` en tiempo real.

use std::f32::consts::PI;
use std::sync::OnceLock;

pub const WAVETABLE_SIZE: usize = 2048;

static REED_MAIN_TABLE: OnceLock<[f32; WAVETABLE_SIZE]> = OnceLock::new();
static REED_MUSETTE_TABLE: OnceLock<[f32; WAVETABLE_SIZE]> = OnceLock::new();

/// Tabla principal de lengüeta metálica libre (armónicos 1..9 con brillo nasal auténtico).
fn get_reed_main_table() -> &'static [f32; WAVETABLE_SIZE] {
    REED_MAIN_TABLE.get_or_init(|| {
        let mut table = [0.0f32; WAVETABLE_SIZE];
        let factor = 2.0 * PI / (WAVETABLE_SIZE as f32);
        // Perfil espectral medido de lengüeta de acordeón diatónico (énfasis en 1, 2, 3, 5, 7)
        const HARMONICS: [(f32, f32); 9] = [
            (1.0, 0.42),
            (2.0, 0.28),
            (3.0, 0.21),
            (4.0, 0.11),
            (5.0, 0.13),
            (6.0, 0.06),
            (7.0, 0.08),
            (8.0, 0.03),
            (9.0, 0.04),
        ];
        let mut peak = 0.0f32;
        for (i, sample) in table.iter_mut().enumerate() {
            let phase = (i as f32) * factor;
            let mut val = 0.0f32;
            for (h, amp) in HARMONICS {
                val += (phase * h).sin() * amp;
            }
            *sample = val;
            if val.abs() > peak {
                peak = val.abs();
            }
        }
        if peak > 1e-6 {
            for s in &mut table {
                *s /= peak;
            }
        }
        table
    })
}

/// Tabla para lengüetas musette secundarias (más cálidas en medios para batimento limpio).
fn get_reed_musette_table() -> &'static [f32; WAVETABLE_SIZE] {
    REED_MUSETTE_TABLE.get_or_init(|| {
        let mut table = [0.0f32; WAVETABLE_SIZE];
        let factor = 2.0 * PI / (WAVETABLE_SIZE as f32);
        const HARMONICS: [(f32, f32); 7] = [
            (1.0, 0.46),
            (2.0, 0.30),
            (3.0, 0.20),
            (4.0, 0.10),
            (5.0, 0.09),
            (6.0, 0.04),
            (7.0, 0.05),
        ];
        let mut peak = 0.0f32;
        for (i, sample) in table.iter_mut().enumerate() {
            let phase = (i as f32) * factor;
            let mut val = 0.0f32;
            for (h, amp) in HARMONICS {
                val += (phase * h).sin() * amp;
            }
            *sample = val;
            if val.abs() > peak {
                peak = val.abs();
            }
        }
        if peak > 1e-6 {
            for s in &mut table {
                *s /= peak;
            }
        }
        table
    })
}

#[inline(always)]
fn lookup_wavetable(table: &[f32; WAVETABLE_SIZE], phase_norm: f32) -> f32 {
    let clamped_phase = phase_norm.clamp(0.0, 1.0 - f32::EPSILON);
    let index_f = clamped_phase * (WAVETABLE_SIZE as f32);
    let i0 = (index_f as usize) % WAVETABLE_SIZE;
    let i1 = (i0 + 1) % WAVETABLE_SIZE;
    let frac = index_f - (index_f as usize as f32);
    table[i0] + frac * (table[i1] - table[i0])
}

/// Estado de la envolvente de la lengüeta acústica (State Pattern).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EnvelopeState {
    Idle,
    Attack,
    Release,
}

pub struct AccordionVoice {
    pub midi_note: u8,
    pub frequency: f32,
    pub is_active: bool,
    pub envelope: f32,
    pub state: EnvelopeState,
    phase_norm_a: f32, // Lengüeta central (M0)
    phase_norm_b: f32, // Lengüeta musette alta (M+, +12 cents)
    phase_norm_c: f32, // Lengüeta musette baja (M-, -9 cents)
    air_env: f32,      // Transiente de aire de válvula del fuelle
    air_seed: u32,     // PRNG determinístico para soplo de aire
    lp_state: f32,     // Pasa-bajos cálido de caja de madera (~5.6 kHz)
    formant_lp: f32,   // Pasa-bajos para resonancia nasal (~1.85 kHz)
    formant_hp: f32,   // Pasa-altos para aislar banda nasal (~900 Hz)
    sample_rate: f32,
    attack_speed: f32,
    release_speed: f32,
    lp_alpha: f32,
    formant_lp_alpha: f32,
    formant_hp_alpha: f32,
}

impl AccordionVoice {
    pub fn new(sample_rate: f32) -> Self {
        let safe_sr = if sample_rate <= 0.0 { 44100.0 } else { sample_rate };
        let _ = get_reed_main_table();
        let _ = get_reed_musette_table();

        let mut v = Self {
            midi_note: 0,
            frequency: 440.0,
            is_active: false,
            envelope: 0.0,
            state: EnvelopeState::Idle,
            phase_norm_a: 0.0,
            phase_norm_b: 0.0,
            phase_norm_c: 0.0,
            air_env: 0.0,
            air_seed: 2463534242,
            lp_state: 0.0,
            formant_lp: 0.0,
            formant_hp: 0.0,
            sample_rate: safe_sr,
            attack_speed: 1.0,
            release_speed: 1.0,
            lp_alpha: 0.5,
            formant_lp_alpha: 0.2,
            formant_hp_alpha: 0.1,
        };
        v.update_coefficients(safe_sr);
        v
    }

    fn update_coefficients(&mut self, sr: f32) {
        self.sample_rate = sr;
        self.attack_speed = 1.0 / (0.016 * sr);  // 16 ms ataque de lengüeta con aire
        self.release_speed = 1.0 / (0.065 * sr); // 65 ms caída natural de caja

        let one_pole = |fc: f32| -> f32 {
            let dt_rc = (2.0 * PI * fc) / sr;
            (dt_rc / (1.0 + dt_rc)).clamp(0.001, 0.99)
        };
        self.lp_alpha = one_pole(5600.0);
        self.formant_lp_alpha = one_pole(2200.0);
        self.formant_hp_alpha = one_pole(850.0);
    }

    /// Actualiza la tasa de muestreo preservando la estabilidad.
    pub fn set_sample_rate(&mut self, sample_rate: f32) {
        let safe_sr = if sample_rate <= 0.0 { 44100.0 } else { sample_rate };
        self.update_coefficients(safe_sr);
    }

    pub fn note_on(&mut self, midi_note: u8) {
        self.midi_note = midi_note;
        self.frequency = 440.0 * 2.0_f32.powf((midi_note as f32 - 69.0) / 12.0);
        self.is_active = true;
        self.state = EnvelopeState::Attack;
        self.air_env = 1.0;
        self.air_seed = self.air_seed.wrapping_add((midi_note as u32) * 2654435761);
    }

    pub fn note_off(&mut self) {
        if self.is_active {
            self.state = EnvelopeState::Release;
        }
    }

    /// Renderiza una muestra de acordeón diatónico de 3 lengüetas (MMM) con resonancia nasal
    /// de caja y transiente de aire del fuelle.
    #[inline]
    pub fn next_sample(&mut self) -> f32 {
        if !self.is_active || self.state == EnvelopeState::Idle {
            return 0.0;
        }

        match self.state {
            EnvelopeState::Attack => {
                self.envelope += self.attack_speed;
                if self.envelope >= 1.0 {
                    self.envelope = 1.0;
                }
            }
            EnvelopeState::Release => {
                self.envelope -= self.release_speed;
                if self.envelope <= 0.0001 {
                    self.envelope = 0.0;
                    self.is_active = false;
                    self.state = EnvelopeState::Idle;
                    return 0.0;
                }
            }
            EnvelopeState::Idle => {
                self.envelope = 0.0;
                self.is_active = false;
                return 0.0;
            }
        }

        // 3 lengüetas MMM: Central (0 cents), Musette alta (+12 cents), Musette baja (-9 cents)
        // + pequeño offset fijo para mantener batimento vivo también en notas graves
        let freq_a = self.frequency;
        let freq_b = self.frequency * 1.00695 + 0.35;
        let freq_c = self.frequency * 0.99481 - 0.20;

        let delta_a = freq_a / self.sample_rate;
        let delta_b = freq_b / self.sample_rate;
        let delta_c = (freq_c.max(20.0)) / self.sample_rate;

        let table_main = get_reed_main_table();
        let table_mus = get_reed_musette_table();

        let s_a = lookup_wavetable(table_main, self.phase_norm_a);
        let s_b = lookup_wavetable(table_mus, self.phase_norm_b);
        let s_c = lookup_wavetable(table_mus, self.phase_norm_c);

        self.phase_norm_a = (self.phase_norm_a + delta_a).rem_euclid(1.0);
        self.phase_norm_b = (self.phase_norm_b + delta_b).rem_euclid(1.0);
        self.phase_norm_c = (self.phase_norm_c + delta_c).rem_euclid(1.0);

        let mut raw = s_a * 0.48 + s_b * 0.30 + s_c * 0.22;

        // Transiente sutil de aire al abrir la válvula del fuelle (~18 ms)
        if self.air_env > 0.005 {
            self.air_seed = self.air_seed.wrapping_mul(1664525).wrapping_add(1013904223);
            let white = ((self.air_seed >> 16) as f32 / 32768.0) - 1.0;
            raw += white * 0.045 * self.air_env;
            self.air_env *= 0.996;
        }

        // Modelado de caja y parrilla metálica: calidez en agudos + realce formante nasal (850 Hz - 2.2 kHz)
        self.lp_state += self.lp_alpha * (raw - self.lp_state);
        self.formant_lp += self.formant_lp_alpha * (self.lp_state - self.formant_lp);
        self.formant_hp += self.formant_hp_alpha * (self.formant_lp - self.formant_hp);
        let nasal_band = self.formant_lp - self.formant_hp;

        let shaped = (self.lp_state * 0.78 + nasal_band * 0.42).clamp(-1.0, 1.0);
        shaped * self.envelope
    }
}
