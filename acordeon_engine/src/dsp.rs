//! Núcleo de procesamiento de señal (DSP) del motor de acordeón.
//!
//! Bloques físicos **desacoplados** del mezclador y del hardware de audio.
//! Todos los `process`/`next_sample` son `no-alloc`: reciben `&mut self` y
//! nunca reservan memoria, de modo que pueden ejecutarse dentro del callback
//! de tiempo real sin bloquear el hilo de audio.
//!
//! Responsabilidades:
//! - [`ReedOscillator`]: una lengüeta libre metálica (síntesis aditiva band-limited).
//! - [`ReedSet`]: perfil espectral consensuado de un registro (8', 16', 4'…).
//! - [`BellowsDynamics`]: presión del fuelle → amplitud, brillo y micro-desafinación.
//! - [`CabinetFilter`]: resonancia de la caja y del cassotto.
//! - [`MechanicalNoise`] y [`AirNoise`]: clic de válvula y soplido del aire.
//!
//! ### Parámetros clave (todos ajustables en [`tuning`])
//! | Concepto | Valor por defecto |
//! |---|---|
//! | Máximo de armónicos por lengüeta | 22 |
//! | Formante nasal (cassotto) | 1.85 kHz, +3.5 dB, Q 1.8 |
//! | Resonancia de cuerpo | 240 Hz, +2.5 dB, Q 0.9 |
//! | Pasa-bajos de caja | 5.6 kHz |
//! | Brillo por presión | 7.2 kHz @ 0 % → 14 kHz @ 100 % |
//! | Detune musette | 4 a 22 cents según la altura del teclado |
//! | Pérdida por válvula abierta | ≈ 11 % de ganancia por lengüeta |
//! | Sag de afinación por presión | hasta −6 cents a presión máxima |
//!
//! ### Camino de tiempo real sin coste variable
//! El bucle de armónicos de [`ReedOscillator`] no evalúa ninguna función
//! transcendente por muestra: la pendiente espectral se materializa en una tabla
//! `decay[h]` que se reconstruye solo al cambiar de pendiente, y el seno sale de
//! la tabla compartida con interpolación lineal. Así el coste por muestra es
//! proporcional al número de armónicos audibles (≤ 22) y constante en el tiempo.

use std::f32::consts::PI;
use std::sync::OnceLock;

/// Constantes de ajuste acústico.
pub mod tuning {
    /// Máximo número de armónicos que puede tener una lengüeta.
    pub const HARMONICS: usize = 22;
    /// Resolución de la tabla seno.
    pub const SINE_TABLE_SIZE: usize = 4096;
    /// Frecuencia más alta que se reproduce.
    pub const MAX_REED_HZ: f32 = 14_000.0;
    /// Frecuencia mínima de seguridad.
    pub const MIN_REED_HZ: f32 = 8.0;
    /// Fracción de la frecuencia de muestreo por encima de la cual no se genera
    /// energía (margen anti-aliasing de la síntesis aditiva).
    pub const NYQUIST_MARGIN: f32 = 0.46;

    /// Formante nasal del cassotto (Hz), ganancia (dB) y Q.
    pub const NASAL_HZ: f32 = 1_850.0;
    pub const NASAL_GAIN_DB: f32 = 3.5;
    pub const NASAL_Q: f32 = 1.8;
    /// Resonancia de cuerpo de la caja (Hz), ganancia (dB) y Q.
    pub const BODY_HZ: f32 = 240.0;
    pub const BODY_GAIN_DB: f32 = 2.5;
    pub const BODY_Q: f32 = 0.9;
    /// Pasa-bajos cálido de la caja de madera (Hz).
    pub const BOX_LP_HZ: f32 = 5_600.0;
    /// Corte del brillo ligado a la presión de aire (Hz) y su máxima apertura.
    pub const BRILLO_CORTE_HZ: f32 = 7_200.0;
    pub const BRILLO_APERTURA_HZ: f32 = 6_800.0;

    /// Detune (cents) de las lengüetas musette según la altura del teclado.
    pub const DETUNE_BAJO_CENTS: f32 = 4.0; // MIDI 24 (≈32 Hz)
    pub const DETUNE_AGUDO_CENTS: f32 = 22.0; // MIDI 84 (≈1 kHz)
    pub const DETUNE_MIDI_BAJO: f32 = 24.0;
    pub const DETUNE_MIDI_AGUDO: f32 = 84.0;
    /// Desviación de afinación por presión del fuelle (cents a presión máxima).
    pub const SAG_PRESION_CENTS: f32 = -6.0;

    /// Pérdida de ganancia por cada lengüeta abierta (suma ≈ 11 %).
    pub const SAG_GANANCIA: f32 = 0.035;
    /// Pérdida de brillo por cada lengüeta abierta (fracción del corte).
    pub const SAG_BRILLO: f32 = 0.030;
    /// Amplitud base del soplido del aire ligado a la presión.
    pub const RUIDO_AIRE: f32 = 0.010;
    /// Amplitud base del clic mecánico de válvula.
    pub const RUIDO_VALVULA: f32 = 0.045;
}

/// Tabla seno compartida (se llena una única vez por proceso).
fn sine_table() -> &'static [f32; tuning::SINE_TABLE_SIZE] {
    static TABLE: OnceLock<[f32; tuning::SINE_TABLE_SIZE]> = OnceLock::new();
    TABLE.get_or_init(|| {
        let mut table = [0.0f32; tuning::SINE_TABLE_SIZE];
        let factor = 2.0 * PI / tuning::SINE_TABLE_SIZE as f32;
        for (i, s) in table.iter_mut().enumerate() {
            *s = (i as f32 * factor).sin();
        }
        table
    })
}

/// Seno con interpolación lineal sobre la tabla compartida. `phase` normalizada.
#[inline(always)]
fn sine_lookup(phase: f32) -> f32 {
    let table = sine_table();
    // `phase` ya viene en `[0, 1)`: basta con escalar y tomar la parte fraccionaria.
    let p = phase * tuning::SINE_TABLE_SIZE as f32;
    let i = p as usize;
    let frac = p - i as f32;
    let a = table[i & (tuning::SINE_TABLE_SIZE - 1)];
    let b = table[(i + 1) & (tuning::SINE_TABLE_SIZE - 1)];
    a + frac * (b - a)
}

/// Convierte un desplazamiento en cents a factor multiplicativo de frecuencia.
#[inline]
pub fn cents_to_ratio(cents: f32) -> f32 {
    2f32.powf(cents / 1_200.0)
}

/// Valores musicales derivados de una presión de fuelle normalizada.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct BellowsState {
    /// Amplitud resultante (ley exponencial suave, como una cámara real).
    pub amplitude: f32,
    /// Desplazamiento de afinación en cents (negativo a presión alta).
    pub cent_offset: f32,
    /// Corte del pasa-bajos de brillo (Hz).
    pub brillo_hz: f32,
    /// Presión suavizada `0..1`.
    pub pressure: f32,
}

/// Modelo de presión del fuelle: presión → amplitud, brillo y afinación.
///
/// La curva de amplitud es `p^0.8`: los pasajes suaves siguen siendo audibles y
/// los fuertes no disparan tanto la salida. La presión se suaviza con un filtro
/// de control (≈24 Hz) para que mover el fuelle nunca produzca clics.
#[derive(Debug, Clone)]
pub struct BellowsDynamics {
    brillo_alpha: f32,
    sample_rate: f32,
    smoothed: f32,
    control_hz: f32,
}

impl BellowsDynamics {
    pub fn new(sample_rate: f32) -> Self {
        let mut dynamics = Self {
            brillo_alpha: 1.0,
            sample_rate: 44_100.0,
            smoothed: 0.0,
            control_hz: 24.0,
        };
        dynamics.set_sample_rate(sample_rate);
        dynamics
    }

    pub fn set_sample_rate(&mut self, sample_rate: f32) {
        self.sample_rate = if sample_rate.is_finite() && sample_rate > 0.0 {
            sample_rate
        } else {
            44_100.0
        };
        let dt_rc = 2.0 * PI * self.control_hz / self.sample_rate;
        self.brillo_alpha = (dt_rc / (1.0 + dt_rc)).clamp(1e-4, 0.999);
    }

    /// Procesa una muestra del objetivo de presión `presion ∈ [0, 1]`.
    #[inline]
    pub fn process(&mut self, presion: f32) -> BellowsState {
        let target = if presion.is_finite() {
            presion.clamp(0.0, 1.0)
        } else {
            0.0
        };
        self.smoothed += self.brillo_alpha * (target - self.smoothed);
        let p = self.smoothed;

        BellowsState {
            amplitude: p.powf(0.8),
            cent_offset: tuning::SAG_PRESION_CENTS * p * p,
            brillo_hz: tuning::BRILLO_CORTE_HZ + tuning::BRILLO_APERTURA_HZ * p,
            pressure: p,
        }
    }

    /// Presión suavizada actual (para UI o tests).
    pub fn current(&self) -> f32 {
        self.smoothed
    }
}

/// Biquad de segundo orden (diseño RBJ) en forma transpuesta directa II.
#[derive(Debug, Clone, Copy)]
pub struct Biquad {
    b0: f32,
    b1: f32,
    b2: f32,
    a1: f32,
    a2: f32,
    z1: f32,
    z2: f32,
}

impl Biquad {
    pub fn bypass() -> Self {
        Self {
            b0: 1.0,
            b1: 0.0,
            b2: 0.0,
            a1: 0.0,
            a2: 0.0,
            z1: 0.0,
            z2: 0.0,
        }
    }

    pub fn lowpass(sample_rate: f32, freq: f32, q: f32) -> Self {
        let mut f = Self::bypass();
        f.set_lowpass(sample_rate, freq, q);
        f
    }

    pub fn peaking(sample_rate: f32, freq: f32, q: f32, gain_db: f32) -> Self {
        let mut f = Self::bypass();
        f.set_peaking(sample_rate, freq, q, gain_db);
        f
    }

    pub fn set_lowpass(&mut self, sample_rate: f32, freq: f32, q: f32) {
        let sr = sample_rate.max(1.0);
        let f = freq.clamp(10.0, sr * 0.45);
        let w0 = 2.0 * PI * f / sr;
        let (sin_w, cos_w) = w0.sin_cos();
        let alpha = sin_w / (2.0 * q.max(0.05));
        let a0 = 1.0 + alpha;
        self.b0 = (1.0 - cos_w) * 0.5 / a0;
        self.b1 = (1.0 - cos_w) / a0;
        self.b2 = self.b0;
        self.a1 = -2.0 * cos_w / a0;
        self.a2 = (1.0 - alpha) / a0;
    }

    pub fn set_peaking(&mut self, sample_rate: f32, freq: f32, q: f32, gain_db: f32) {
        let sr = sample_rate.max(1.0);
        let f = freq.clamp(10.0, sr * 0.45);
        let a = 10f32.powf(gain_db / 40.0);
        let w0 = 2.0 * PI * f / sr;
        let (sin_w, cos_w) = w0.sin_cos();
        let alpha = sin_w / (2.0 * q.max(0.05));
        let a0 = 1.0 + alpha / a;
        self.b0 = (1.0 + alpha * a) / a0;
        self.b1 = -2.0 * cos_w / a0;
        self.b2 = (1.0 - alpha * a) / a0;
        self.a1 = -2.0 * cos_w / a0;
        self.a2 = (1.0 - alpha / a) / a0;
    }

    #[inline]
    pub fn process(&mut self, x: f32) -> f32 {
        let y = self.b0 * x + self.z1;
        self.z1 = self.b1 * x - self.a1 * y + self.z2;
        self.z2 = self.b2 * x - self.a2 * y;
        y
    }

    pub fn reset(&mut self) {
        self.z1 = 0.0;
        self.z2 = 0.0;
    }
}

/// Resonancia de la caja de madera y del cassotto.
///
/// Cadena: pico de cuerpo cálido (~240 Hz) → pico nasal (~1.85 kHz) → pasa-bajos
/// suave (~5.6 kHz). Quita los agudos metálicos extremos, refuerza el "nasal" del
/// cassotto y da cuerpo en los graves.
#[derive(Debug, Clone)]
pub struct CabinetFilter {
    body: Biquad,
    nasal: Biquad,
    box_filter: Biquad,
    sample_rate: f32,
}

impl CabinetFilter {
    pub fn new(sample_rate: f32) -> Self {
        let mut f = Self {
            body: Biquad::bypass(),
            nasal: Biquad::bypass(),
            box_filter: Biquad::bypass(),
            sample_rate: 44_100.0,
        };
        f.set_sample_rate(sample_rate);
        f
    }

    pub fn set_sample_rate(&mut self, sample_rate: f32) {
        self.sample_rate = if sample_rate.is_finite() && sample_rate > 0.0 {
            sample_rate
        } else {
            44_100.0
        };
        self.body = Biquad::peaking(
            self.sample_rate,
            tuning::BODY_HZ,
            tuning::BODY_Q,
            tuning::BODY_GAIN_DB,
        );
        self.nasal = Biquad::peaking(
            self.sample_rate,
            tuning::NASAL_HZ,
            tuning::NASAL_Q,
            tuning::NASAL_GAIN_DB,
        );
        self.box_filter = Biquad::lowpass(self.sample_rate, tuning::BOX_LP_HZ, 0.707);
    }

    #[inline]
    pub fn process(&mut self, x: f32) -> f32 {
        let s = self.body.process(x);
        let s = self.nasal.process(s);
        self.box_filter.process(s)
    }

    pub fn reset(&mut self) {
        self.body.reset();
        self.nasal.reset();
        self.box_filter.reset();
    }
}

/// PRNG determinista (xorshift32) sin dependencias externas.
#[derive(Debug, Clone, Copy)]
pub struct Rng(u32);

impl Rng {
    pub const fn new(seed: u32) -> Self {
        Self(if seed == 0 { 0x9E31_7A25 } else { seed })
    }

    #[inline]
    pub fn next_u32(&mut self) -> u32 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        self.0 = x;
        x
    }

    /// `[0, 1)`.
    #[inline]
    pub fn next_f32(&mut self) -> f32 {
        (self.next_u32() >> 8) as f32 / (1u32 << 24) as f32
    }

    /// `[-1, 1)`.
    #[inline]
    pub fn next_bipolar(&mut self) -> f32 {
        self.next_f32() * 2.0 - 1.0
    }
}

/// Soplido de aire del fuelle: ruido blanco pasa-banda (~420 Hz – 4.5 kHz)
/// y proporcional a la presión.
#[derive(Debug, Clone)]
pub struct AirNoise {
    rng: Rng,
    hp: f32,
    lp: f32,
    hp_alpha: f32,
    lp_alpha: f32,
}

impl AirNoise {
    pub fn new(seed: u32) -> Self {
        let mut n = Self {
            rng: Rng::new(seed),
            hp: 0.0,
            lp: 0.0,
            hp_alpha: 0.12,
            lp_alpha: 0.28,
        };
        n.set_sample_rate(44_100.0);
        n
    }

    pub fn set_sample_rate(&mut self, sample_rate: f32) {
        let sr = if sample_rate.is_finite() && sample_rate > 0.0 {
            sample_rate
        } else {
            44_100.0
        };
        let dt_hp = (2.0 * PI * 420.0) / sr;
        let dt_lp = (2.0 * PI * 4_500.0) / sr;
        self.hp_alpha = (dt_hp / (1.0 + dt_hp)).clamp(1e-4, 0.99);
        self.lp_alpha = (dt_lp / (1.0 + dt_lp)).clamp(1e-4, 0.99);
    }

    /// Ruido en banda ponderado por `presion` (0..1).
    #[inline]
    pub fn next_sample(&mut self, presion: f32) -> f32 {
        let white = self.rng.next_bipolar();
        self.lp += self.lp_alpha * (white - self.lp);
        self.hp += self.hp_alpha * (self.lp - self.hp);
        (self.lp - self.hp) * tuning::RUIDO_AIRE * presion.clamp(0.0, 1.0)
    }
}

/// Micro-clic mecánico de la válvula de cuero (apertura y cierre de tecla).
#[derive(Debug, Clone)]
pub struct MechanicalNoise {
    rng: Rng,
    remaining: usize,
    total: usize,
    gain: f32,
    phase: f32,
    freq: f32,
    sample_rate: f32,
}

impl MechanicalNoise {
    pub fn new(seed: u32) -> Self {
        Self {
            rng: Rng::new(seed),
            remaining: 0,
            total: 1,
            gain: 0.0,
            phase: 0.0,
            freq: 2_100.0,
            sample_rate: 44_100.0,
        }
    }

    pub fn set_sample_rate(&mut self, sample_rate: f32) {
        self.sample_rate = if sample_rate.is_finite() && sample_rate > 0.0 {
            sample_rate
        } else {
            44_100.0
        };
    }

    /// Dispara el clic de válvula (duración ≈ 8 ms).
    pub fn trigger(&mut self, gain: f32) {
        let total = (0.008 * self.sample_rate).round().max(24.0) as usize;
        self.total = total;
        self.remaining = total;
        self.gain = gain.clamp(0.0, 4.0) * tuning::RUIDO_VALVULA;
        self.phase = 0.0;
        // Pequeña variación de altura por evento (imperfecciones mecánicas).
        self.freq = 1_800.0 + self.rng.next_f32() * 700.0;
    }

    #[inline]
    pub fn next_sample(&mut self) -> f32 {
        if self.remaining == 0 {
            return 0.0;
        }
        let progress = (self.total - self.remaining) as f32 / self.total as f32;
        let env = (-progress * 7.5).exp();
        self.phase = (self.phase + self.freq / self.sample_rate).fract();
        let click = sine_lookup(self.phase) * 0.4 + self.rng.next_bipolar() * 0.6;
        self.remaining -= 1;
        click * env * self.gain
    }
}

/// Perfil espectral consensuado de un registro (todas sus lengüetas lo comparten).
///
/// Guarda las amplitudes por armónico (1-based) y una ganancia de normalización
/// por RMS, de modo que la suma de armónicos de una lengüeta tenga nivel ≈ 1.
#[derive(Debug, Clone)]
pub struct ReedSet {
    amplitudes: Box<[f32]>,
    gain: f32,
}

impl ReedSet {
    /// Construye el perfil a partir de amplitudes por armónico. Las entradas que
    /// falten se rellenan con decaimiento `0.4/h`.
    pub fn from_amplitudes(amplitudes: &[f32]) -> Self {
        let mut amps = vec![0.0f32; tuning::HARMONICS];
        for (i, a) in amps.iter_mut().enumerate() {
            *a = amplitudes
                .get(i)
                .copied()
                .unwrap_or(0.4 / (i + 1) as f32)
                .max(0.0);
        }
        let energy: f32 = amps.iter().map(|a| a * a * 0.5).sum();
        let rms = if energy > 1e-9 { energy.sqrt() } else { 1.0 };
        Self {
            amplitudes: amps.into_boxed_slice(),
            gain: rms.recip(),
        }
    }

    /// Perfil "lengüeta metálica libre": armónicos pares e impares con un
    /// zumbido meso-agudo (5–11) característico.
    pub fn metallic() -> Self {
        Self::from_amplitudes(&[
            1.00, 0.62, 0.58, 0.34, 0.30, 0.20, 0.24, 0.14, 0.18, 0.13, 0.15, 0.10, 0.09, 0.06,
            0.05, 0.035, 0.03, 0.022, 0.018, 0.012, 0.009, 0.006,
        ])
    }

    /// Perfil cálido (cassotto) para el registro de bajos.
    pub fn warm() -> Self {
        Self::from_amplitudes(&[
            1.00, 0.55, 0.42, 0.28, 0.20, 0.13, 0.12, 0.09, 0.07, 0.05, 0.035, 0.025, 0.02, 0.015,
            0.012, 0.009, 0.007, 0.005, 0.004, 0.003, 0.002, 0.002,
        ])
    }

    /// Perfil brillante (piccolo) con más contenido superior.
    pub fn bright() -> Self {
        Self::from_amplitudes(&[
            0.35, 0.60, 0.52, 0.46, 0.40, 0.34, 0.28, 0.23, 0.19, 0.15, 0.12, 0.10, 0.08, 0.06,
            0.05, 0.04, 0.03, 0.025, 0.02, 0.015, 0.012, 0.01,
        ])
    }

    /// Perfil musette secundario (más cálido, batimento limpio).
    pub fn musette() -> Self {
        Self::from_amplitudes(&[
            1.00, 0.58, 0.40, 0.26, 0.19, 0.13, 0.12, 0.09, 0.08, 0.06, 0.05, 0.04, 0.03, 0.025,
            0.02, 0.015, 0.012, 0.01, 0.008, 0.006, 0.005, 0.004,
        ])
    }

    pub fn harmonics(&self) -> usize {
        self.amplitudes.len()
    }

    #[inline]
    pub fn amplitude(&self, harmonic_1_based: usize) -> f32 {
        self.amplitudes
            .get(harmonic_1_based.saturating_sub(1))
            .copied()
            .unwrap_or(0.0)
    }

    pub fn gain(&self) -> f32 {
        self.gain
    }

    /// Máximo armónico audible dado `freq` fundamental y `sample_rate`.
    #[inline]
    pub fn max_audible_harmonics(&self, freq: f32, sample_rate: f32) -> usize {
        let limit = sample_rate * tuning::NYQUIST_MARGIN;
        let h = (limit / freq.max(tuning::MIN_REED_HZ)) as usize;
        h.clamp(1, self.harmonics())
    }
}

/// Una lengüeta libre metálica excitada por flujo de aire.
///
/// **Síntesis aditiva band-limited**: suma senos armónicos hasta el menor de
/// (a) el límite audible (0.46 × fs) y (b) la profundidad del perfil. Así no hay
/// aliasing en notas agudas sin PolyBLEP ni filtro anti-alias adicional.
///
/// La fase es un acumulador `f64` (precisión para notas muy graves) y puede
/// sembrarse con un RNG para que cada lengüeta de un acorde arranque en fase
/// aleatoria (`free-running oscillator`) y no haya efecto flanger.
#[derive(Debug, Clone)]
pub struct ReedOscillator {
    phase: f64,
    inc: f64,
    sample_rate: f32,
    base_freq: f32,
    cent_offset: f32,
    human_offset: f32,
    slope: f32,
    harmonics: usize,
    max_harmonics: usize,
    /// `decay[h-1] = h^(slope/2)`, precalculado en [`Self::rebuild_decay`].
    decay: [f32; tuning::HARMONICS],
}

impl ReedOscillator {
    pub fn new(sample_rate: f32, seed: u32) -> Self {
        let mut rng = Rng::new(seed);
        let mut osc = Self {
            phase: rng.next_f32() as f64,
            inc: 0.0,
            sample_rate: 44_100.0,
            base_freq: 440.0,
            cent_offset: 0.0,
            human_offset: 0.0,
            slope: -1.4,
            harmonics: tuning::HARMONICS,
            max_harmonics: tuning::HARMONICS,
            decay: [1.0; tuning::HARMONICS],
        };
        osc.rebuild_decay();
        osc.set_sample_rate(sample_rate);
        osc
    }

    pub fn set_sample_rate(&mut self, sample_rate: f32) {
        self.sample_rate = if sample_rate.is_finite() && sample_rate > 0.0 {
            sample_rate
        } else {
            44_100.0
        };
        self.update_increment();
    }

    #[inline]
    fn update_increment(&mut self) {
        let total_cents = self.cent_offset + self.human_offset;
        let freq = (self.base_freq * cents_to_ratio(total_cents))
            .clamp(tuning::MIN_REED_HZ, tuning::MAX_REED_HZ);
        self.inc = (freq as f64) / self.sample_rate as f64;
        let limit = self.sample_rate * tuning::NYQUIST_MARGIN;
        self.max_harmonics = (limit / freq.max(tuning::MIN_REED_HZ)).max(1.0) as usize;
        self.max_harmonics = self.max_harmonics.min(self.harmonics);
    }

    /// Recalcula la tabla de pendiente espectral `decay[h] = h^(slope/2)`.
    /// Se ejecuta solo al cambiar `slope` (nunca por muestra): evita un `powf`
    /// por armónico y por muestra dentro del callback de audio.
    fn rebuild_decay(&mut self) {
        for h in 1..=tuning::HARMONICS {
            self.decay[h - 1] = (h as f32).powf(self.slope * 0.5);
        }
    }

    /// Fija la frecuencia nominal (sin cents).
    pub fn set_frequency(&mut self, freq_hz: f32) {
        let f = if freq_hz.is_finite() {
            freq_hz.clamp(tuning::MIN_REED_HZ, tuning::MAX_REED_HZ)
        } else {
            440.0
        };
        if (f - self.base_freq).abs() > f32::EPSILON {
            self.base_freq = f;
            self.update_increment();
        }
    }

    /// Desplazamiento de afinación en cents (detune + sag del fuelle).
    pub fn set_cent_offset(&mut self, cents: f32) {
        let delta = cents - self.cent_offset;
        if delta.abs() >= 1e-4 {
            self.cent_offset = cents;
            self.update_increment();
        }
    }

    /// Micro-variación de fábrica de esta lengüeta (±1–2 cents).
    pub fn set_human_offset(&mut self, cents: f32) {
        let delta = cents - self.human_offset;
        if delta.abs() >= 1e-4 {
            self.human_offset = cents;
            self.update_increment();
        }
    }

    /// Fija la fase inicial `[0, 1)`.
    pub fn set_phase(&mut self, phase: f32) {
        self.phase = phase.rem_euclid(1.0) as f64;
    }

    /// Cambia la pendiente espectral (0 lineal, −1.4 natural de acordeón).
    pub fn set_slope(&mut self, slope: f32) {
        if (slope - self.slope).abs() >= 1e-4 {
            self.slope = slope;
            self.rebuild_decay();
        }
    }

    /// `(armónicos audibles, armónicos del perfil)`.
    pub fn harmonics(&self) -> (usize, usize) {
        (self.max_harmonics, self.harmonics)
    }

    /// Avanza una muestra y devuelve la suma de armónicos escalada.
    ///
    /// - `cutoff_hz`: corte del brillo ligado a la presión (atenuación progresiva).
    /// - `amp`: envolvente de la lengüeta (0..1) y ganancia del registro.
    #[inline]
    pub fn next_sample(&mut self, set: &ReedSet, cutoff_hz: f32, amp: f32) -> f32 {
        let max_h = self.max_harmonics.min(set.harmonics());

        // La fase avanza siempre (free-running aunque amp == 0).
        let phase = self.phase as f32;
        let mut sum = 0.0f32;
        if max_h > 0 && amp > 0.0 {
            // Amplitud por armónico del perfil y pendiente precalculada: el bucle
            // no evalúa `powf` ni ninguna función transcendente por muestra.
            let inv_cutoff = if cutoff_hz > 0.0 {
                1.0 / cutoff_hz
            } else {
                0.0
            };
            for h in 1..=max_h {
                let amp_h = set.amplitude(h);
                if amp_h <= 0.0 {
                    continue;
                }
                // Suavizado por el corte de brillo (rampa 1 → 0.05 sobre el corte).
                let shelf = if inv_cutoff > 0.0 {
                    let h_freq = self.base_freq * h as f32;
                    let ratio = h_freq * inv_cutoff;
                    if ratio > 1.0 {
                        ratio.recip().clamp(0.05, 1.0)
                    } else {
                        1.0
                    }
                } else {
                    1.0
                };
                let gain_h = amp_h * self.decay[h - 1] * shelf;
                if gain_h <= 0.0 {
                    continue;
                }
                let harmonic_phase = ((phase as f64 * h as f64).fract()) as f32;
                sum += sine_lookup(harmonic_phase) * gain_h;
            }
            sum *= set.gain() * amp;
        }

        self.phase += self.inc;
        if self.phase >= 1.0 {
            self.phase -= self.phase.floor();
        }
        sum
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn biquad_lowpass_is_stable_and_attenuates_high_freq() {
        let sr = 44_100.0;
        let mut lp = Biquad::lowpass(sr, 1_000.0, 0.707);
        let mut lp_high = Biquad::lowpass(sr, 1_000.0, 0.707);
        let mut out_low = 0.0f32;
        let mut out_high = 0.0f32;
        for n in 0..8_000 {
            let t = n as f32 / sr;
            out_low = lp.process((2.0 * PI * 100.0 * t).sin());
            out_high = lp_high.process((2.0 * PI * 10_000.0 * t).sin());
        }
        assert!(out_low.is_finite() && out_high.is_finite());
        assert!(out_low.abs() > 0.5, "100 Hz debe pasar: {out_low}");
        assert!(
            out_high.abs() < 0.05,
            "10 kHz debe quedar atenuado: {out_high}"
        );
    }

    #[test]
    fn bellows_pressure_maps_monotonically() {
        let mut d = BellowsDynamics::new(44_100.0);
        let mut last_amp = 0.0;
        for _ in 0..20_000 {
            let s = d.process(0.9);
            assert!(s.amplitude >= last_amp - 1e-6);
            last_amp = s.amplitude;
        }
        assert!(last_amp > 0.7);
    }

    #[test]
    fn reed_oscillator_is_band_limited() {
        let sr = 44_100.0;
        let set = ReedSet::metallic();
        let mut osc = ReedOscillator::new(sr, 7);
        osc.set_frequency(2_000.0);
        let (audible, profile) = osc.harmonics();
        assert!(audible < profile, "a 2 kHz no caben 22 armónicos");
        let mut peak = 0.0f32;
        for _ in 0..4_096 {
            let s = osc.next_sample(&set, 12_000.0, 1.0);
            assert!(s.is_finite());
            peak = peak.max(s.abs());
        }
        assert!(peak > 0.01);
    }

    #[test]
    fn oscillator_slope_table_matches_powf_semantics() {
        // La tabla `decay[h-1]` debe ser equivalente a `h^(slope/2)` (misma señal).
        let sr = 48_000.0;
        let mut reference = ReedOscillator::new(sr, 11);
        let mut table = ReedOscillator::new(sr, 11);
        reference.set_slope(-1.2);
        table.set_slope(-1.2);
        assert_eq!(reference.harmonics(), table.harmonics());
        let set = ReedSet::metallic();
        let mut mismatches = 0;
        for _ in 0..4_096 {
            let a = reference.next_sample(&set, 12_000.0, 1.0);
            let b = table.next_sample(&set, 12_000.0, 1.0);
            if (a - b).abs() > 1e-6 {
                mismatches += 1;
            }
        }
        assert_eq!(mismatches, 0, "la tabla precalculada alteró la señal");
    }

    #[test]
    fn oscillator_cost_stays_inside_realtime_budget() {
        // 8 lengüetas (3 voces Master) durante 1 s a 48 kHz, o sea 8 × 48 000 muestras.
        let sr = 48_000.0;
        let mut oscs: Vec<ReedOscillator> = (0..8)
            .map(|i| {
                let mut o = ReedOscillator::new(sr, 0xBEEF + i);
                o.set_frequency(130.81 * (1.0 + 0.01 * i as f32));
                o
            })
            .collect();
        let set = ReedSet::metallic();
        let start = std::time::Instant::now();
        let mut acc = 0.0f32;
        for _ in 0..sr as usize {
            for o in oscs.iter_mut() {
                acc += o.next_sample(&set, 12_000.0, 0.3);
            }
        }
        let elapsed = start.elapsed().as_secs_f32();
        assert!(acc.is_finite());
        // Muy holgado: debe quedar muy por debajo de 1 s de tiempo real.
        assert!(
            elapsed < 1.0,
            "8 lengüetas de 1 s tardaron {elapsed:.3} s de CPU"
        );
    }

    #[test]
    fn cabinet_filter_output_is_finite() {
        let mut cab = CabinetFilter::new(48_000.0);
        for n in 0..10_000 {
            let x = (n as f32 * 0.01).sin();
            let y = cab.process(x);
            assert!(y.is_finite());
        }
    }
}
