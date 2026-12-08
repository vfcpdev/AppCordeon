# Feature Futuro: Extracción de Melodía desde Audio y Replicación en Diapasón 1

> **Estado**: Planificado / Pendiente de implementación.  
> **Motor base existente**: `acordeon_engine/src/audio_analysis/melody_transcriber.rs` (`transcribe_accordion_melody`).

---

## Contexto Técnico Actual
- **Ya implementado en Rust**: `melody_transcriber.rs` extrae `TranscribedAccordionNote` (`start_time`, `end_time`, `primary_midi`, `secondary_midi`, `bellows_dir`, `button_label`) con supresión vocal opcional y ajuste de afinación.
- **Brecha actual**: la salida solo se exporta como string MusicXML para `ScoreViewerDialog`, sin exponer eventos estructurados hacia Dart ni sincronizarlos con `trebleData1` durante la reproducción.

---

## Plan de Implementación

### 1. Exportar eventos melódicos desde Rust → Dart (`FFI / JSON`)
- **Archivos**:
  - `acordeon_engine/src/audio_analysis/mod.rs`
  - `acordeon_engine/src/lib.rs`
  - `acordeon_flutter/lib/core/audio/acordeon_engine_ffi_io.dart` y `acordeon_engine_ffi_stub.dart`
  - `acordeon_flutter/lib/core/audio/rust_audio_analyzer.dart`
- **Tareas**:
  - Exportar `acordeon_extract_melody_events_ffi` devolviendo JSON:
    `[{ startTime, endTime, primaryMidi, secondaryMidi, bellows, row, btnIndex }]`.
  - Crear el modelo Dart `MelodyNoteEvent` en `lib/domain/models/`.

### 2. Mapeador de eventos melódicos a botones de `trebleData1`
- **Archivo**: `acordeon_flutter/lib/domain/theory/melody_diapason_mapper.dart`
- **Tareas**:
  - Resolver cada `MelodyNoteEvent` sobre `state.trebleData1` según `tuning1`, priorizando coincidencia exacta de `row` + `btnIndex` + `bellows` cuando el MIDI coincide, con fallback por MIDI real y cercanía ergonómica si la afinación difiere.

### 3. Replicación sincronizada en `AccordionController`
- **Archivo**: `acordeon_flutter/lib/presentation/controllers/accordion_controller.dart`
- **Tareas**:
  - Añadir a `AccordionSimulatorState`: `extractedMelodyEvents`, `isMelodyReplicationActive` y `playMelodySynthOnD1`.
  - Método `extractMelodyForDiapason1({bool vocalSuppression = true})`.
  - En `_playbackTimer` y `seekAudio`, activar/desactivar `a1_<buttonId>` en `activeButtons`, sincronizar `bellows1` y disparar `noteOn`/`noteOff` en `_audioBridge` si `playMelodySynthOnD1` está activo.
  - Aprovechar `Sincronizar Acordeones` y `2da Voz` para que el Diapasón 2 replique o armonice automáticamente la melodía en vivo.

### 4. Controles UI y Pruebas
- **Archivos**:
  - `acordeon_flutter/lib/presentation/widgets/audio_hub_dialog.dart`: botón **Extraer Melodía → D1** (con toggle de supresión vocal).
  - `acordeon_flutter/lib/presentation/widgets/measure_grid_widget.dart`: toggle rápido **Replicar Melodía** y opción de sintetizador D1 en la barra de transporte.
  - Pruebas unitarias en Rust y Flutter validando extracción JSON, mapeo a `trebleData1` y encendido/apagado de botones según `currentAudioTime`.
