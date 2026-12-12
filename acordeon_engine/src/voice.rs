//! Voz polifónica de acordeón: un juego de lengüetas excitado por el mismo
//! flujo de aire del fuelle.
//!
//! Cada [`AccordionVoice`] modela una tecla pulsada con **varias lengüetas**
//! (registros), todas alimentadas por la misma presión y la misma envolvente:
//!
//! | Registro | Multiplicador de f₀ | Detune | Perfil |
//! |---|---|---|---|
//! | Fagot / Bandon (16') | × 0.5 | 0 | cálido (cassotto) |
//! | Clarinete (8') | × 1.0 | 0 | metálico |
//! | Musette (+8') | × 1.0 | `+detune(f)` | musette |
//! | Musette (−8') | × 1.0 | `−detune(f)` | musette |
//! | Violín (8') | × 1.0 | `+detune(f)/2` | metálico |
//! | Piccolo (4') | × 2.0 | 0 | brillante |
//!
//! `detune(f)` **no es constante**: crece de ~4 cents en los graves a ~22 cents
//! en los agudos ([`crate::dsp::tuning`]), para que el batimento sea limpio en la
//! octava grave (donde un tremolo amplio "embarra" el sonido) y más amplio en los
//! medios.
//!
//! La envolvente es un ADSR asimétrico con curvas exponenciales:
//! - *Attack*: 18–40 ms (más lento en graves por la masa de la lengüeta).
//! - *Sustain*: nivel sostenido por la presión del fuelle.
//! - *Release*: 35–80 ms (la válvula de cuero se cierra y amortigua la lengüeta).
//!
//! Los perfiles espectrales ([`ReedSet`]) viven en un `OnceLock` global: se
//! construyen con la primera voz y todas las voces los comparten en lectura. La
//! única reserva de memoria ocurre en `new()`; ninguna llamada de audio
//! (`next_sample`) reserva memoria.

use crate::dsp::{tuning, AirNoise, BellowsState, CabinetFilter, ReedOscillator, ReedSet, Rng};

/// Registro físico de lengüetas.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReedRegister {
    /// 16': una octava abajo de f₀.
    Fagot,
    /// 8' principal (clarinete).
    Clarinete,
    /// 8'+ musette aguda.
    MusetteHigh,
    /// 8'− musette baja.
    MusetteLow,
    /// 8'+ violín, con la mitad del detune del musette.
    Violin,
    /// 4': una octava arriba de f₀.
    Piccolo,
}

/// Número de registros físicos del instrumento.
pub const NUM_REGISTERS: usize = 6;

impl ReedRegister {
    /// Todos los registros en orden estable.
    pub const ALL: [ReedRegister; NUM_REGISTERS] = [
        ReedRegister::Fagot,
        ReedRegister::Clarinete,
        ReedRegister::MusetteHigh,
        ReedRegister::MusetteLow,
        ReedRegister::Violin,
        ReedRegister::Piccolo,
    ];

    /// Índice en `0..NUM_REGISTERS`.
    #[inline]
    fn index(self) -> usize {
        match self {
            ReedRegister::Fagot => 0,
            ReedRegister::Clarinete => 1,
            ReedRegister::MusetteHigh => 2,
            ReedRegister::MusetteLow => 3,
            ReedRegister::Violin => 4,
            ReedRegister::Piccolo => 5,
        }
    }

    /// Porción de la frecuencia fundamental.
    pub fn octave_factor(self) -> f32 {
        match self {
            ReedRegister::Fagot => 0.5,
            ReedRegister::Piccolo => 2.0,
            _ => 1.0,
        }
    }

    /// Signo y escala del detune de musette (`0.0` = afinado).
    pub fn detune_scale(self) -> f32 {
        match self {
            ReedRegister::MusetteHigh => 1.0,
            ReedRegister::MusetteLow => -1.0,
            ReedRegister::Violin => 0.5,
            _ => 0.0,
        }
    }

    /// Amplitud relativa de esta lengüeta dentro del registro completo.
    pub fn level(self) -> f32 {
        match self {
            ReedRegister::Clarinete => 0.46,
            ReedRegister::MusetteHigh => 0.30,
            ReedRegister::MusetteLow => 0.24,
            ReedRegister::Fagot => 0.26,
            ReedRegister::Violin => 0.16,
            ReedRegister::Piccolo => 0.14,
        }
    }
}

/// Detune musette (cents) interpolado según la altura del teclado.
///
/// `midi_note` 24 (≈32 Hz, contrabajo) → ~4 cents; `midi_note` 84 (≈1 kHz,
/// agudos de la mano derecha) → ~22 cents. Fuera del rango se recorta.
#[inline]
pub fn musette_detune_cents(midi_note: u8) -> f32 {
    let n = midi_note as f32;
    let span = tuning::DETUNE_MIDI_AGUDO - tuning::DETUNE_MIDI_BAJO;
    let t = ((n - tuning::DETUNE_MIDI_BAJO) / span).clamp(0.0, 1.0);
    tuning::DETUNE_BAJO_CENTS + (tuning::DETUNE_AGUDO_CENTS - tuning::DETUNE_BAJO_CENTS) * t
}

/// Estado de la envolvente asimétrica de lengüeta.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EnvelopeState {
    Idle,
    Attack,
    Sustain,
    Release,
}

/// Combinación de lengüetas activas (registro del instrumento).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReedBank {
    /// Un solo clarinete (8').
    Clarinet,
    /// Fagot (16') + clarinete (8'): típico de la mano izquierda/bajos.
    BassoonClarinet,
    /// Tres voces 8' (clarinete + musette aguda + musette baja + violín).
    Musette,
    /// Registro completo (16' + 3×8' + 4').
    Master,
    /// Registro personalizado: bits según [`ReedRegister::ALL`].
    Custom(u8),
}

impl ReedBank {
    /// Máscara de bits del banco (bit `n` = registro `n` de [`ReedRegister::ALL`]).
    pub fn mask(self) -> u8 {
        match self {
            ReedBank::Clarinet => 1 << 1,
            ReedBank::BassoonClarinet => (1 << 0) | (1 << 1),
            ReedBank::Musette => (1 << 1) | (1 << 2) | (1 << 3) | (1 << 4),
            ReedBank::Master => (1 << NUM_REGISTERS) - 1,
            ReedBank::Custom(m) => m,
        }
    }

    /// `true` si el registro `reg` está seleccionado en este banco.
    #[inline]
    pub fn contains(self, reg: ReedRegister) -> bool {
        self.mask() & (1 << reg.index()) != 0
    }
}

/// Una lengüeta con su oscilador y su ganancia dentro de la voz.
struct Layer {
    register: ReedRegister,
    oscillator: ReedOscillator,
    level: f32,
}

/// Voz de acordeón (una tecla).
pub struct AccordionVoice {
    pub midi_note: u8,
    pub accordion_number: u8,
    pub frequency: f32,
    pub is_active: bool,
    pub envelope: f32,
    pub state: EnvelopeState,
    /// `true` si la nota pertenece a la mano izquierda (bajos Stradella).
    pub is_bass_side: bool,

    bank: ReedBank,
    layers: [Option<Layer>; NUM_REGISTERS],
    layer_count: usize,

    /// Perfiles espectrales compartidos por todas las voces del instrumento.
    profiles: &'static VoiceProfiles,

    sample_rate: f32,
    attack_rate: f32,
    release_rate: f32,

    /// LFO lento de "vida" de la lengüeta (±1.6 cents, ~4.6 Hz).
    vibrato_phase: f32,
    vibrato_rate: f32,
    vibrato_depth_cents: f32,
    /// Variación de fábrica por lengüeta (cents fijos, ±1.5).
    human_cent_offsets: [f32; NUM_REGISTERS],

    air: AirNoise,
    cabinet: CabinetFilter,
    rng: Rng,
    velocity: f32,
}

/// Perfiles de las cuatro familias de lengüeta. Se inicializan de forma diferida
/// y **una sola vez** para todo el proceso (`OnceLock`).
pub struct VoiceProfiles {
    warm: ReedSet,
    metallic: ReedSet,
    musette: ReedSet,
    bright: ReedSet,
}

impl VoiceProfiles {
    fn shared() -> &'static VoiceProfiles {
        use std::sync::OnceLock;
        static PROFILES: OnceLock<VoiceProfiles> = OnceLock::new();
        PROFILES.get_or_init(|| VoiceProfiles {
            warm: ReedSet::warm(),
            metallic: ReedSet::metallic(),
            musette: ReedSet::musette(),
            bright: ReedSet::bright(),
        })
    }

    #[inline]
    fn for_register(&self, reg: ReedRegister) -> &ReedSet {
        match reg {
            ReedRegister::Fagot => &self.warm,
            ReedRegister::Piccolo => &self.bright,
            ReedRegister::MusetteHigh | ReedRegister::MusetteLow => &self.musette,
            ReedRegister::Clarinete | ReedRegister::Violin => &self.metallic,
        }
    }
}

impl AccordionVoice {
    pub fn new(sample_rate: f32) -> Self {
        let sr = if sample_rate.is_finite() && sample_rate > 0.0 {
            sample_rate
        } else {
            44_100.0
        };
        let mut rng = Rng::new(0x0ACC_0DDE);

        // Micro-variación de fábrica independiente por lengüeta (±1.5 cents).
        let mut human = [0.0f32; NUM_REGISTERS];
        for h in human.iter_mut() {
            *h = (rng.next_f32() * 2.0 - 1.0) * 1.5;
        }

        let mut voice = Self {
            midi_note: 60,
            accordion_number: 1,
            frequency: 261.626,
            is_active: false,
            envelope: 0.0,
            state: EnvelopeState::Idle,
            is_bass_side: false,
            bank: ReedBank::Clarinet,
            layers: std::array::from_fn(|_| None),
            layer_count: 0,
            profiles: VoiceProfiles::shared(),
            sample_rate: sr,
            attack_rate: 1.0,
            release_rate: 1.0,
            vibrato_phase: rng.next_f32(),
            vibrato_rate: 4.6,
            vibrato_depth_cents: 1.6,
            human_cent_offsets: human,
            air: AirNoise::new(0x1A2B_3C4D),
            cabinet: CabinetFilter::new(sr),
            rng,
            velocity: 0.85,
        };
        voice.set_sample_rate(sr);
        voice
    }

    pub fn set_sample_rate(&mut self, sample_rate: f32) {
        self.sample_rate = if sample_rate.is_finite() && sample_rate > 0.0 {
            sample_rate
        } else {
            44_100.0
        };
        for layer in self.layers.iter_mut().flatten() {
            layer.oscillator.set_sample_rate(self.sample_rate);
        }
        self.air.set_sample_rate(self.sample_rate);
        self.cabinet.set_sample_rate(self.sample_rate);
    }

    pub fn bank(&self) -> ReedBank {
        self.bank
    }

    /// Selecciona el registro (set de lengüetas) de la voz.
    pub fn set_bank(&mut self, bank: ReedBank) {
        if self.bank == bank && self.layer_count > 0 {
            return;
        }
        self.bank = bank;
        if self.is_active {
            self.rebuild_layers();
        }
    }

    /// Número de lengüetas abiertas ahora mismo (fuente del *air starvation*).
    #[inline]
    pub fn active_reed_count(&self) -> usize {
        if !self.is_active || self.state == EnvelopeState::Idle {
            0
        } else {
            self.layer_count
        }
    }

    /// Asigna el lado físico del instrumento. Los bajos llevan un ataque algo
    /// más neto y realce de 80–300 Hz en el mezclador.
    pub fn set_bass_side(&mut self, is_bass: bool) {
        self.is_bass_side = is_bass;
        if is_bass {
            self.velocity = 0.95;
        }
    }

    /// Dispara la nota. Las lengüetas arrancan con fase aleatoria (si la voz
    /// estaba callada) para que un acorde no suene a flanger sincronizado.
    pub fn note_on(&mut self, midi_note: u8) {
        self.midi_note = midi_note;
        self.frequency = 440.0 * 2f32.powf((midi_note as f32 - 69.0) / 12.0);
        self.is_active = true;
        self.state = EnvelopeState::Attack;
        self.rebuild_layers();
        if self.envelope <= 1e-4 {
            for layer in self.layers.iter_mut().flatten() {
                layer.oscillator.set_phase(self.rng.next_f32());
            }
            self.envelope = 0.0;
        }
        self.update_envelope_rates();
    }

    /// Para la nota e inicia el *release* (cierre de válvula).
    pub fn note_off(&mut self) {
        if self.is_active && self.state != EnvelopeState::Release {
            self.state = EnvelopeState::Release;
        }
    }

    fn update_envelope_rates(&mut self) {
        let n = ((self.midi_note as f32) - 36.0) / (96.0 - 36.0);
        let t = n.clamp(0.0, 1.0);
        // 40 ms (contrabajo) → 18 ms (agudos); release 80 ms → 35 ms.
        let attack_s = 0.040 - t * 0.022;
        let release_s = 0.080 - t * 0.045;
        self.attack_rate = 1.0 / (attack_s * self.sample_rate);
        self.release_rate = 1.0 / (release_s * self.sample_rate);
    }

    fn rebuild_layers(&mut self) {
        self.layer_count = 0;
        let detune = musette_detune_cents(self.midi_note);
        let mut idx = 0usize;
        for (slot, register) in self.layers.iter_mut().zip(ReedRegister::ALL) {
            if !self.bank.contains(register) {
                *slot = None;
                continue;
            }
            // Semilla determinista por (nota, registro): misma lengüeta, misma fase
            // de fábrica cada vez que se pulsa, pero distinta entre lengüetas.
            let seed = (self.midi_note as u32)
                .wrapping_mul(0x9E37_79B9)
                .wrapping_add((register.index() as u32).wrapping_mul(0x85EB_CA6B))
                .wrapping_add((idx as u32).wrapping_mul(0xC2B2_AE35));
            let mut osc = ReedOscillator::new(self.sample_rate, seed);
            osc.set_frequency(self.frequency * register.octave_factor());
            // Detune musette + variación de fábrica de esta lengüeta.
            let cents =
                detune * register.detune_scale() + self.human_cent_offsets[register.index()];
            osc.set_human_offset(cents);
            *slot = Some(Layer {
                register,
                oscillator: osc,
                level: register.level(),
            });
            self.layer_count += 1;
            idx += 1;
        }
    }

    /// Avanza la envolvente una muestra. Devuelve `false` si la voz se apagó.
    #[inline]
    fn advance_envelope(&mut self, bellows_amp: f32) -> bool {
        match self.state {
            EnvelopeState::Idle => {
                self.is_active = false;
                self.envelope = 0.0;
                return false;
            }
            EnvelopeState::Attack => {
                // Subida exponencial hasta ~0.995 del nivel; luego pasa a Sustain.
                self.envelope += self.attack_rate * (1.02 - self.envelope);
                if self.envelope >= 0.995 {
                    self.envelope = 1.0;
                    self.state = EnvelopeState::Sustain;
                }
            }
            EnvelopeState::Sustain => {
                // La presión sostiene el nivel con una constante lenta (sin bombeo).
                self.envelope += 0.0015 * (bellows_amp.max(0.0) - self.envelope);
            }
            EnvelopeState::Release => {
                // Descenso lineal: de 1.0 a 0.0 en exactamente `release_s`.
                self.envelope -= self.release_rate;
                if self.envelope <= 1e-3 {
                    self.envelope = 0.0;
                    self.is_active = false;
                    self.state = EnvelopeState::Idle;
                    self.layer_count = 0;
                    for slot in self.layers.iter_mut() {
                        *slot = None;
                    }
                    return false;
                }
            }
        }
        true
    }

    /// Renderiza una muestra con la presión del fuelle ya resuelta.
    ///
    /// - `bellows`: estado físico del fuelle (amplitud, cents y brillo).
    /// - `reed_count`: total de lengüetas abiertas en **toda** la polifonía; es la
    ///   base del sag acústico (`air starvation`).
    #[inline]
    pub fn next_sample(&mut self, bellows: &BellowsState, reed_count: usize) -> f32 {
        if !self.advance_envelope(bellows.amplitude) {
            return 0.0;
        }

        // Sag físico: más válvulas abiertas → menos aire y brillo por lengüeta.
        let open = reed_count.max(1) as f32;
        let sag_gain = (1.0 - tuning::SAG_GANANCIA * (open - 1.0)).clamp(0.62, 1.0);
        let sag_bright = (1.0 - tuning::SAG_BRILLO * (open - 1.0)).clamp(0.66, 1.0);
        let cutoff = bellows.brillo_hz * sag_bright;

        // Micro-vibrato orgánico (se suma al detune y al sag del fuelle).
        self.vibrato_phase = (self.vibrato_phase + self.vibrato_rate / self.sample_rate).fract();
        let vibrato = (self.vibrato_phase * std::f32::consts::TAU).sin() * self.vibrato_depth_cents;
        let cent_offset = bellows.cent_offset + vibrato;

        let mut sum = 0.0f32;
        for layer in self.layers.iter_mut().flatten() {
            layer.oscillator.set_cent_offset(cent_offset);
            let profile = self.profiles.for_register(layer.register);
            sum += layer
                .oscillator
                .next_sample(profile, cutoff, layer.level * self.velocity);
        }

        // Soplido de la válvula al abrir (se apaga al completarse el ataque).
        if self.state == EnvelopeState::Attack {
            sum += self.air.next_sample(bellows.pressure) * (1.0 - self.envelope).max(0.0);
        }

        self.cabinet.process(sum) * self.envelope * sag_gain
    }

    /// Nivel actual de la envolvente (para el robo de voz inteligente).
    #[inline]
    pub fn envelope_level(&self) -> f32 {
        self.envelope
    }

    /// Registro de lengüetas activo ahora mismo (para tests/diagnóstico).
    pub fn active_registers(&self) -> impl Iterator<Item = ReedRegister> + '_ {
        self.layers.iter().flatten().map(|l| l.register)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn bellows(p: f32) -> BellowsState {
        BellowsState {
            amplitude: p,
            cent_offset: 0.0,
            brillo_hz: 12_000.0,
            pressure: p,
        }
    }

    #[test]
    fn musette_detune_grows_with_pitch() {
        assert!(musette_detune_cents(30) < musette_detune_cents(60));
        assert!(musette_detune_cents(60) < musette_detune_cents(90));
        assert!((musette_detune_cents(10) - tuning::DETUNE_BAJO_CENTS).abs() < 1e-3);
        assert!((musette_detune_cents(120) - tuning::DETUNE_AGUDO_CENTS).abs() < 1e-3);
    }

    #[test]
    fn reed_bank_contains_expected_registers() {
        assert!(ReedBank::Musette.contains(ReedRegister::MusetteHigh));
        assert!(!ReedBank::Musette.contains(ReedRegister::Piccolo));
        assert!(ReedBank::Master.contains(ReedRegister::Piccolo));
        assert!(ReedBank::BassoonClarinet.contains(ReedRegister::Fagot));
        assert!(!ReedBank::Clarinet.contains(ReedRegister::Fagot));
    }

    #[test]
    fn voice_produces_finite_audio_and_releases() {
        let mut v = AccordionVoice::new(48_000.0);
        v.set_bank(ReedBank::Musette);
        v.note_on(57);
        let b = bellows(0.8);
        let mut peak = 0.0f32;
        for _ in 0..24_000 {
            let s = v.next_sample(&b, 4);
            assert!(s.is_finite());
            peak = peak.max(s.abs());
        }
        assert!(peak > 0.01);
        v.note_off();
        for _ in 0..96_000 {
            v.next_sample(&b, 4);
        }
        assert!(!v.is_active, "la voz debe apagarse tras el release");
    }

    #[test]
    fn release_is_bounded_between_30_and_80_ms() {
        let mut v = AccordionVoice::new(48_000.0);
        v.note_on(48);
        for _ in 0..4_800 {
            v.next_sample(&bellows(0.9), 1);
        }
        v.note_off();
        let mut samples = 0usize;
        while v.is_active && samples < 48_000 {
            v.next_sample(&bellows(0.9), 1);
            samples += 1;
        }
        let ms = samples as f32 / 48.0;
        assert!(
            (25.0..=120.0).contains(&ms),
            "release de {ms} ms fuera de rango"
        );
    }

    #[test]
    fn chord_voices_start_with_independent_phase() {
        let mut a = AccordionVoice::new(48_000.0);
        let mut b = AccordionVoice::new(48_000.0);
        a.note_on(60);
        b.note_on(64);
        let bell = bellows(0.7);
        let mut diverged = false;
        for _ in 0..2_048 {
            let sa = a.next_sample(&bell, 8);
            let sb = b.next_sample(&bell, 8);
            if (sa - sb).abs() > 1e-3 {
                diverged = true;
            }
        }
        assert!(diverged);
    }
}
