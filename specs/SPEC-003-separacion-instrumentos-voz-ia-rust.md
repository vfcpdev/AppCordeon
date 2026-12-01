# SPEC-003 (Informe / Propuesta): Separación de Instrumentos y Voz en la Canción con IA mediante Rust

- **Estado:** Borrador de análisis — *solo informe, sin implementación*
- **Nivel SDD:** Nivel 1 (*Exploratoria*)
- **Fecha:** 2026-12-01
- **Módulos que se afectarían:** `acordeon_engine/src/ffi.rs` (nuevo), `acordeon_engine/src/separator/` (nuevo), `acordeon_engine/Cargo.toml`, `acordeon_flutter/lib/core/audio/` (`separator_*`, `acordeon_engine_ffi_io.dart`), `lib/domain/models/audio_analysis_models.dart`, `lib/presentation/controllers/` (`stem_mixer_controller.dart`, `track_info_card_widget.dart`), `android/app/build.gradle.kts`

---

## 1. Objetivo

Añadir a la app la capacidad de **separar una canción cargada en sus pistas (stems)**: voz, batería, bajo y "otros" instrumentos, para que el usuario pueda:

1. Escuchar el acompañamiento **sin la voz** (karaoke / práctica).
2. Escuchar la melodía/canto aislado (transcripción, afinación).
3. Silenciar o atenuar el acordeón/teclado de la grabación y **tocarlo él mismo** sobre el resto de la pista.
4. Alimentar el análisis armónico (tonalidad, acordes, BPM) con una señal **más limpia**.

La inferencia pesada se ejecutaría **en Rust**, alineado con la arquitectura ya existente (`acordeon_engine` expuesto por C ABI y consumido desde Dart vía `dart:ffi`).

---

## 2. Estado actual del repositorio (punto de partida real)

| Pieza | Situación hoy |
|---|---|
| `acordeon_engine` (Rust) | Crate con `cdylib/rlib/staticlib`; decodificador `symphonia`; DSP multirresolución (HPCP + Viterbi) con C ABI en `src/lib.rs`. No transporta audio hacia Dart salvo JSON de análisis. |
| Puente Dart | `lib/core/audio/acordeon_engine_ffi_io.dart` enlaza la DLL por `DynamicLibrary.open`, con `alloc_buffer`/`free_buffer` propios de Rust para evitar el bug de heap de Dart 3.12 y *buffers* compartidos reutilizables. |
| Selección de implementación | `rust_audio_analyzer.dart` usa Rust primero y degrada a `AudioAnalyzerService` (Dart puro) en web. |
| Web | Web Audio (`web_audio_synth`, `web_audio_decoder`) es el único motor 100 % funcional en navegador; **no hay WASM del crate** todavía. |
| Android | Prefijado (`android/`, `minSdk = flutter.minSdkVersion`, `ndkVersion = flutter.ndkVersion`) pero **no hay compilación del `.so` de Rust** integrada en Gradle. |
| Reproducción | `AudioFilePlayer.load(bytes, mime)` reproduce un único blob (web: `<audio>`; Windows: MCI). No hay mezclador multi-pista. |
| Tests | ~10 archivos Dart + `cargo test --release` para el DSP. `flutter_tester` corrompe heap en llamadas FFI largas → los tests de Rust se hacen en `cargo`. |

**Conclusión del diagnóstico:** el 90 % del andamiaje (ABI, buffers, fallback, DI) ya existe; lo que falta es (a) un *backend* de separación por IA dentro del crate, (b) una forma de **entregar 4 pistas PCM** al Dart, y (c) un reproductor/mezclador multipista en el cliente.

---

## 3. Tecnología candidata: ¿cómo se separa voz/instrumentos con IA?

### 3.1 Familias de modelos

| Familia | Salida | Calidad típica | Peso / coste |
|---|---|---|---|
| **Demucs / HTDemucs** (Meta) | 4 stems (voz, batería, bajo, otros); variante `htdemucs_6s` añade guitarra y piano | Estado del arte en calidad percibida; referencia en MusDB | ~200 MB, secuencial, no realtime en CPU |
| **Open-Unmix (UMX)** | 4 stems (LSTM por fuente) | Buena, muy ligera | ~30 MB, apto para móvil |
| **MDX-Net / SCNet / Roformer (mel-band)** | 2–6 stems | Mejor SDR en benchmarks tipo MVSep, pero más pesados | 100 MB – 1 GB+ |
| **Spleeter (Deezer)** | 2/4/5 stems | Rápido (TF), calidad inferior a Demucs | ~100 MB |

Un crate de Rust ya existente, [`stem-splitter-core`](https://lib.rs/crates/stem-splitter-core), envuelve **HTDemucs vía ONNX Runtime** y sirve de referencia de arquitectura: modelo de ~209 MB, ventana de 343 980 muestras (~7,8 s) con *hop* al 50 %, entrada remuestreada a 44,1 kHz, salida de 4 stems en WAV, con *callback* de progreso y caché de modelo con verificación SHA-256.

> Nota legal: el repo del modelo ONNX (`gentij/htdemucs-ort`) **no publica model card ni licencia explícita** (solo `htdemucs.ort` y `manifest.json`, ~210 MB). Antes de distribuirlo hay que verificar la licencia del modelo original (Demucs es MIT) y la del archivo ONNX concreto, o exportar el ONNX nosotros mismos.

### 3.2 Stack de inferencia en Rust (este es el punto crítico de decisión)

| Opción | Ventajas | Riesgos / coste |
|---|---|---|
| **`ort` (ONNX Runtime)** — p. ej. `stem-splitter-core` | Es lo que usa la referencia; EPs: CUDA, DirectML, CoreML, XNNPACK, oneDNN; se puede enlazar estático o `load-dynamic` | Peso: "~23–45 MB" de crates y 680K SLoC de dependencias; necesita **prebuilt de ONNX Runtime por plataforma** (Windows x64, Android arm64-v8a/armeabi-v7a, WASM); en web la ruta ONNX Runtime-WASM es otro binario a mantener |
| **`tract-onnx`** (Sonos, Rust puro) | *No* enlaza C++; cross-compila trivial a Android arm64 e incluso WASM; misma API de ONNX; cero *runtime* externo | Hay que validar que soporte todas las ops del grafo HTDemucs (convoluciones, STFT, transformers); rendimiento menor que ORT con EPs |
| **`candle` / `burn`** | Rust puro, buen soporte WASM (burn + wgpu) | Requiere reimplementar y validar el modelo; más trabajo de ingería, no hay "drop-in" |
| **Servicio externo** (API de separación) | Cero peso en el cliente | Dependencia de red, coste, privacidad de la canción del usuario. **Descartado para la app** |

**Recomendación:** adoptar `ort` para escritorio/Android de la **Fase 2** y evaluar `tract` como camino a WASM en una fase posterior, detrás de una *feature flag* de Cargo, de modo que el crate siga compilando sin IA si el modelo no está presente.

### 3.3 ¿Realtime o post-proceso?

Separar en tiempo real en un móvil es inviable: el modelo procesa en *ventanas* de ~8 s y en CPU va por debajo del factor 1× (varias veces más lento que el tiempo real). Por tanto:

- **Modo estándar:** botón "Separar pistas" → progreso (%) → 4 archivos PCM en memoria o en disco.
- **Modo "ya dividido":** si el usuario vuelve a cargar la misma canción, reutilizar por *hash* de los bytes (caché).

---

## 4. Diseño propuesto

### 4.1 Backend Rust (nuevo módulo `separator`)

```
acordeon_engine/
├── src/
│   ├── lib.rs                  # en la práctica, mover FFI a src/ffi.rs (ver §5)
│   ├── audio_analysis/         # existente, sin tocar
│   └── separator/              # NUEVO  (feature = "ai-separation", default = off)
│       ├── mod.rs              # SourceSeparator: trait + orquestación
│       ├── model.rs            # resolución/carga del ONNX (memory-map, checksum)
│       ├── onnx_backend.rs     # implementación con `ort`
│       ├── chunker.rs          # ventanas 50 % overlap + suma con ventana de crossfade
│       ├── resampler.rs        # 44,1 kHz ida/vuelta (reutiliza el FIR de chroma.rs)
│       ├── pcm_io.rs           # reutiliza `decode_audio_bytes` de audio_analysis/decoder.rs
│       └── writer.rs           # WAV float32 o entrega vía buffers FFI
└── Cargo.toml
```

Contrato de alto nivel:

```rust
pub enum Stem { Vocals, Drums, Bass, Other }

pub struct SeparationOptions {
    pub stems: Vec<Stem>,
    pub chunk_seconds: f32,      // por defecto 7.8
    pub overlap: f32,            // 0.5
    pub force_cpu: bool,
}

pub trait SourceSeparator {
    fn separate(
        &self,
        samples: &[f32],
        sample_rate: f32,
        opts: &SeparationOptions,
        on_progress: &mut dyn FnMut(f32),   // 0.0..=1.0
    ) -> Result<PcmStems, SeparationError>;
}
```

### 4.2 Nueva superficie FFI (C ABI en `lib.rs`)

Se mantienen los convenios actuales: **estado opaco gestionado por Rust**, JSON para metadatos, buffers de Rust para audio, y `catch_unwind` en todos los `extern "C"`.

| Símbolo | Firma | Semántica (Hoare) |
|---|---|---|
| `acordeon_separation_available` | `() -> u8` | {P}: ninguna. {Q}: 1 si el backend y el modelo están listos, 0 si no (el cliente degrada sin error). |
| `acordeon_separate_encoded_ffi` | `(bytes: *const u8, len: usize, job_id_out: *mut u64) -> *mut c_char` | {P}: `!bytes.is_null() && len ≥ 16`. {Q}: devuelve JSON `{jobId, sampleRate, duration, stems:[...]}` o `{"error":...}`. |
| `acordeon_separation_progress_ffi` | `(job_id: u64) -> *mut c_char` | {P}: `job_id` válido. {Q}: `{stage, progress, message}`. |
| `acordeon_separation_extract_ffi` | `(job_id: u64, stem: u32, out_ptr: *mut f32, out_len: usize) -> usize` | {P}: `out_len ≥ 1 && out_ptr % 4 == 0`. {Q}: nº de muestras copiadas ≤ `out_len`; 0 si no cabe. |
| `acordeon_separation_free_ffi` | `(job_id: u64)` | {P}: —. {Q}: RAM del job liberada; idempotente. |

**Alternativa sin copia:** reutilizar `acordeon_alloc_buffer`/`acordeon_free_buffer` con punteros *propiedad de Rust por stem*, evitando un buffer de 4 × duración × 4 bytes (una canción de 4 min = ~168 MB para 4 stems, ver §7).

**Hilos:** la separación **nunca** debe ejecutarse en el hilo UI de Flutter. Dart ya tiene `Isolate.run` y `NativeCallable`; **no** se debe usar `NativeCallable.isolateLocal` con bloqueo. Se mantendrá el patrón actual: llamada bloqueante dentro de un Isolate de Dart (`compute`/`Isolate.run`) que hace el FFI y devuelve los `Float32List`.

### 4.3 Contrato Dart

```dart
// lib/core/audio/stem_separator.dart  (interface + conditional import)
abstract class StemSeparator {
  bool get isAvailable;
  Future<StemSet?> separate(Uint8List bytes, {void Function(double) onProgress});
}

// domain/models/stem_models.dart
enum StemKind { vocals, drums, bass, other }

class StemSet {
  final int sampleRate;
  final Map<StemKind, Float32List> stems;
  Float32List mixed(List<double> gains); // para exportar la mezcla
}
```

* `stem_separator_web.dart` → devuelve `null` + aviso "separe sus pistas en la versión de escritorio/Android".
* `stem_separator_io.dart` → `AcordeonEngineFFI.separate(...)` + fallback `null`.
* Registro en `lib/core/di/providers.dart` como `stemSeparatorProvider` (único *composition root*, igual que `audioAnalyzerProvider`).

### 4.4 Reproducción multipista (escritorio y Android)

`AudioFilePlayer` actual solo sabe reproducir **un** blob. Opciones:

1. **Mínima:** al elegir un stem, reutilizar el player existente con **un WAV sintetizado en memoria** por selección. Simple, cero cambios de plataforma, pero la mezcla "todas menos voz" hay que pre-mezclarla en Rust (trivial: suma pesada de los 3 stems restantes).
2. **Buena (recomendada):** nueva interfaz `StemMixerPlayer` con 4 ganancias independientes.

| Plataforma | Implementación |
|---|---|
| Web | Un `<audio>` por stem sincronizado con `HTMLMediaElement.currentTime` común, o mejor: 4 `AudioBufferSourceNode` + `GainNode` en un mismo `AudioContext` (esto ya es el dominio de `web_audio_synth`) |
| Windows | Ya se usa **MCI** → 4 alias MCI con `setaudio … volume to N` y `seek` conjunto, o migrar a WASAPI vía `cpal` (ya es dependencia de `acordeon_engine`, aunque hoy solo para el sintetizador) |
| Android | Igual problema que Windows: hoy el player es un *stub* → usar `MediaPlayer` nativo por stem o `AudioTrack` con mezcla en Dart/Rust |

Esto **duplica** el esfuerzo de audio si se quieren 4 stems independientes en Android. De ahí la propuesta de entregar también, desde Rust, una pista derivada **"instrumental" (mezcla sin voz)** y **"voz"**: cubre el 80 % de los casos de uso con **dos** pistas y una sola interfaz nueva.

### 4.5 Integración con el flujo actual

- `TrackInfoCardWidget` (barra de la canción, hoy: Tono/BPM/Cargar Acordes/Sincronizado) gana un badge **"Separar pistas"** con progreso y una fila de *toggles* `Voz · Batería · Bajo · Otros`.
- `AccordionSimulatorState` añade campos **opcionales con default** (crítico: los tests construyen el estado con muchos `required`, ver §8): `SeparationState? separation`.
- Al terminar la separación se puede **re-ejecutar el análisis armónico** (`acordeon_analyze_audio_ffi`) sobre el stem "otros+bajo" para mejorar acordes, y sobre "voz" para la melodía. Como el caché de análisis en Rust es de **un solo último archivo**, la re-ejecución debe decidir explícitamente qué queda en caché (ver §6, riesgo R-4).
- Persistencia opcional del mapa de stems como JSON (solo metadatos y rutas) **sin tocar el formato de compases** ni el *memento* de la cuadrícula.

---

## 5. Plan de implementación por fases

| Fase | Alcance | Entregable verificable |
|---|---|---|
| **F0 — Spike técnico (1–2 días)** | Crear un `examples/separate.rs` en el crate que cargue un MP3 de `specs/`/raíz y lo separe con `stem-splitter-core` o `ort` + ONNX, **sin tocar la app**. Medir: tiempo por canción de 3:30 en Windows CPU, RSS pico. | Salida: tabla *tiempo (s) × RAM × calidad subjetiva* para HTDemucs y, si es viable, UMX. **Go/No-Go.** |
| **F1 — Backend Rust nativo (escritorio)** | `separator/` con feature `ai-separation`, FFI §4.2, progreso por *polling*, extracción de stems a buffers. | `cargo test --release` con un WAV sintético (voz 440 Hz + bajo 110 Hz) comprobando que el stem "bass" concentra energía bajo 250 Hz. |
| **F2 — UI mínima Dart (Windows)** | `StemSeparator` IO + badge "Separar pistas" + toggles → reproducir "instrumental" pre-mezclado. | `flutter run -d windows`: se carga MP3, se separa con barra de progreso y suena sin voz. Tests de controller con `FakeStemSeparator`. |
| **F3 — Mejora de análisis** | Re-análisis armónico sobre stems; comparación A/B de acordes con la pista original. | Test de regresión: los acordes detectados sobre "otros" no empeoran el F1 actual sobre la mezcla. |
| **F4 — Android** | `cargo ndk` → `libacordeon_engine.so` para `arm64-v8a` (+ `armeabi-v7a`), copiado a `android/app/src/main/jniLibs`, carga en `acordeon_engine_ffi_io.dart`; OPPO/Neo fuera del APK (descarga la primera vez). | `flutter run -d <android>` en dispositivo real. |
| **F5 (opcional) — Web** | Evaluar `tract` (Rust puro) o ONNX Runtime Web compilado a WASM. Decidir según el coste de descarga en navegador (~10–40 MB de WASM + modelo ~200 MB en OPFS). | Página que separe a 30 s de audio en < X s, o decisión explícita de no soportar web. |

> Regla de la casa que se respeta en todas las fases: *verificación = `flutter analyze` → `flutter test`* y `cargo test --release` para Rust; nada de commitear binarios o modelos al repositorio (`.gitignore` ya excluye `acordeon_engine/target/`).

---

## 6. Riesgos y mitigaciones

| ID | Riesgo | Prob. | Impacto | Mitigación |
|---|---|---|---|---|
| R-1 | **Tamaño del modelo** (~209 MB) inviable dentro de un APK | Alta | Alto | No incluir en el APK; descargar a `path_provider` con checksum SHA-256 y *resume*; caché por hash; modo previo al build en escritorio |
| R-2 | **Licencia** no declarada del `.onnx` | Media | Alto (legal / distribución) | Exportar el ONNX nosotros (Demucs es MIT), o verificar licencia antes de publicar |
| R-3 | **Rendimiento** en Android/CPU (modelo secuencial, ventanas de 7,8 s) | Alta | Medio | Etiquetar como operación "de fondo", mostrar progreso, permitir cancelar; ofrecer UMX (~30 MB) como perfil "rápido" |
| R-4 | **Caché de análisis de un solo archivo** en Rust haría inconsistente el "re-analizar stems" | Media | Medio | Añadir `cache_key: Option<&str>` o `acordeon_detect_beat_chords_cached_ffi(job, stem)`; por defecto, el caché sigue siendo de la mezcla original |
| R-5 | **WASM/web** con ONNX Runtime es otro binario a mantener | Alta | Medio (solo web) | Dejar web fuera de alcance en F1–F4; validar `tract` en F5 |
| R-6 | **Memoria**: 4 stems × duración × 4 B (4:00 → ~168 MB) más el modelo (~250 MB en RAM) en un móvil de gama media | Media | Alto | Escribir stems a WAV en disco y extraerlos parcialmente; no tener los 4 en RAM a la vez; `i16` o `f16` si la calidad lo permite |
| R-7 | **Artefactos / clics** en las uniones de ventana (50 % overlap mal sumado) | Media | Medio | Crossfade en el dominio temporal con Hann complementaria; test de reconstrucción: suma de stems ≈ mezcla (±1 LSB) |
| R-8 | **Regresión en tests** al añadir campos al estado | Media | Bajo | Campos `SeparationState?` opcionales con default (`this.separation`), patrón ya exigido por AGENTS.md |
| R-9 | **FFI en `flutter_tester`** (heap corruption conocida) | Alta | Bajo | Tests Dart con fakes; la separación real se cubre en `cargo test` y en dispositivo |

---

## 7. Estimación de esfuerzo

| Fase | Días (persona) | Notas |
|---|---|---|
| F0 spike | 1–2 | El más importante: decide todo lo demás |
| F1 backend Rust | 4–6 | FFI + chunker + resampler + tests |
| F2 UI + reproducción mínimo | 3–4 | Mundo Windows |
| F3 mejora de análisis | 2–3 | Depende de F1 |
| F4 Android | 4–6 | Build NDK + integración Gradle + memoria |
| F5 web (opcional) | 5–10 | Incierto |
| **Total hasta F4** | **~14–21 días** | Sin contar descarga/licencia del modelo |

---

## 8. Impacto en la arquitectura existente

1. **Convención de capas intacta:** el nuevo backend vive en `acordeon_engine` (no se duplica DSP en Dart); el cliente lo consume por una interfaz nueva y `providers.dart` sigue siendo el único *composition root*.
2. **`AccordionSimulatorNotifier` (≈5 000 líneas)** no debe crecer: la separación se aísla en un `StemMixerController`/`StemSeparationController` sub-controlador, como ya se hizo en SPEC-001 (fachada + sub-controladores).
3. **`AudioFilePlayer` no se sustituye**: se añade una interfaz paralela (`StemMixerPlayer`) con implementación por plataforma, conservando el patrón *conditional import* (`_web` / `_io` / `_stub`) que exige el código actual.
4. **Web**: por contrato de degradación, `StemSeparator.isAvailable == false` y la UI oculta la opción (no debe romper el `flutter test` ni el `flutter run -d chrome`).
5. **Nada se escribe en `Cargo.lock` ni se añaden binarios** a commits `feat:` (convención del repo).

---

## 9. Recomendación

1. **Sí hacer F0 ya**: 1–2 días para medir tiempo/RAM reales con `stem-splitter-core` sobre una canción de ejemplo. Sin esa medida, cualquier estimación de Android o web es especulación.
2. Si F0 es Go → **F1 + F2 solo en Windows** con pistas derivadas **"voz" e "instrumental"** (no 4 stems independientes). Es el mayor valor por menor riesgo (karaoke + tocar el acordeón sobre la pista).
3. **Android (F4) después de F2**, con descarga del modelo en el primer uso y WAV en disco.
4. **Web:** fuera de alcance hasta F5; si se necesita, evaluar `tract` (Rust puro, WASM) antes que ONNX Runtime WASM.
5. No presentar la separación como "tiempo real": es un proceso de fondo con progreso y cancelación.

---

## 10. Referencias

- [`stem-splitter-core` — Rust + ONNX Runtime + HTDemucs, 4 stems, ventana 343 980 muestras, hop 50 %, modelo ~209 MB](https://lib.rs/crates/stem-splitter-core)
- [Demucs (Meta) — modelos `htdemucs`, `htdemucs_ft`, `htdemucs_6s` (piano/guitarra)](https://github.com/facebookresearch/demucs)
- [Repositorio del modelo ONNX `gentij/htdemucs-ort` (~209 MB, sin tarjeta/licencia declarada)](https://huggingface.co/gentij/htdemucs-ort)
- [`ort` — bindings Rust de ONNX Runtime; backends alternativos (candle, burn, tract)](https://ort.pyke.io/)
- [`tract` — inferencia ONNX/TF en Rust puro, cross-compilación y WASM](https://docs.rs/tract-core/latest/tract_core/)
- [Comparativa de calidad SDR de modelos de separación (MVSep), incl. Demucs4HT 6 stems](https://mvsep.com/zh/algorithms)
