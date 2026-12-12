# Auditoría: independencia y vinculación de Acordeón 1 y 2

**Fecha:** 2026-12-12  
**Alcance:** comportamiento de independencia/vinculación entre los dos acordeones en la aplicación Flutter activa: estado, diapasón, compás, detector, escalas, audio y bajos. Se revisaron también los contratos y pruebas existentes. No es una auditoría de seguridad ni una revisión exhaustiva del DSP Rust.

## Resumen ejecutivo

El proyecto ya cuenta con modos **Independencia**, **Réplica** y **Traslación**, y separa efectivamente algunos datos de A1 y A2: afinación, fuelle, volumen en el estado, acorde libre, selección del compás y parte del detector. Hay pruebas que cubren esas separaciones.

Sin embargo, la independencia todavía no es integral. El estado está dividido entre `AccordionPanelState` y numerosos campos globales/legacy de `AccordionSimulatorState`; varias rutas de ejecución y selectores consumen datos de A1 incluso cuando se les solicita operar sobre A2. Los problemas más concretos son la reproducción del compás independiente de A2, el volumen maestro único del sintetizador y la proyección visual del detector. Las escalas, el ritmo de bajos y el análisis/coupling de audio también siguen siendo globales o están desactivados para A2 independiente.

**Conclusión inicial:** el modo existente aislaba varios controles, pero no ofrecía un contrato consistente de “todo independiente” frente a “todo vinculado”.

## Progreso de implementación

Se adoptó como contrato operativo que Independencia conserva estado y ejecución propios por panel; Réplica proyecta la digitación física, y Traslación proyecta el contenido musical con digitación de A2. Los vínculos de volumen, transporte y análisis siguen siendo explícitos y no se consideran resueltos por cambiar el modo del instrumento.

| Dominio | Estado tras los cambios | Pendiente |
|---|---|---|
| Compás A2 | Cuadrícula, selección, silencios, firma de tiempo y asignación masiva consultan el estado efectivo del panel; la reproducción usa esa cuadrícula. | El ritmo de bajos aún no tiene estado/ejecución propios. |
| Detector | El provider de proyección recibe el panel objetivo y selecciona sus propios botones/modo/resultado. | Revisar por separado las interacciones con el modo N/A global. |
| Escalas | Tonalidad, diapasón, octavas, rango, velocidad, paso activo, resaltado y temporizador de escala son por panel en Independencia. La UI de A2 ya no la deshabilita. | Validar interacción con patrones y análisis por pista cuando se implementen. |
| Ritmo de bajos | Sin cambios de independencia en biblioteca, patrón seleccionado, BPM, captura ni reproducción. | Requiere estado y voz de audio propios por panel. |
| Volumen sintetizado y audio/análisis | Las notas, apagados y ganancia/mute del sintetizador se enrutan por panel en Web Audio y Rust/FFI; la DLL de Windows del proyecto ya exporta la API. | Análisis, acoplamiento y transporte por pista siguen compartidos o bajo vínculos explícitos separados. |
| Modelo de vínculo | Se conserva el modelo actual de modos y banderas; no se migró la fuente de verdad legacy. | Consolidación gradual después de separar los dominios activos. |

El trabajo actual resuelve H-01, H-02, H-03 y H-04, y una parte de H-05. No constituye todavía una garantía integral de independencia de audio: patrones de bajos, H-06 y H-07 permanecen abiertos.

## Modelo actual observado

- `AccordionSimulatorState` contiene flags de modo (`isIndependentA2Active`, `isReplicaA2Active`, `isTransposeA2Active`) y estado específico de algunos dominios. `panelFor` y `copyWithPanel` traducen entre `AccordionPanelState` y campos legacy; no todos los datos viven en el panel. Ver [accordion_controller.dart](acordeon_flutter/lib/presentation/controllers/accordion_controller.dart#L223) y [accordion_panel_state.dart](acordeon_flutter/lib/domain/models/accordion_panel_state.dart#L1).
- La fachada `accordionSimulatorProvider` sirve ambos paneles, pero el controlador conserva gran parte de la lógica en un único archivo. [SPEC-001](specs/SPEC-001-modularizacion-controlador-facade.md) declara la modularización completada; el archivo actual supera las 10 mil líneas, por lo que esa documentación ya no describe con precisión el estado ni el grado de delegación.
- “Vinculación” no es una sola opción: existen modos de instrumento, `syncDiapason`, sincronización de volumen, `isDualAudioSynced`, acoplamiento audio-compás y sincronización de borrado. Cada uno tiene ámbito distinto y no todos se activan al cambiar de modo.
- El motor de síntesis expuesto por el provider es único (`AudioEngine`); los reproductores de archivos sí tienen slots separados. Ver [providers.dart](acordeon_flutter/lib/core/di/providers.dart#L1) y [audio_engine_bridge.dart](acordeon_flutter/lib/core/audio/audio_engine_bridge.dart#L1).

## Matriz de independencia por dominio

| Dominio | Estado actual | Evaluación |
|---|---|---|
| Afinación y botones físicos | `tuning1`/`tuning2` y datos de botones separados; Réplica/Traslación proyectan acciones de A1 sobre A2. | Parcialmente consistente. |
| Acorde libre y fuelle | Hay valores propios para A2 y reglas de proyección en modos vinculados. | Parcial: el modo N/A del UI también usa un provider global. |
| Compás y selección | A2 puede conservar su `compasGrid`, selección e historial al independizarse. | Aislamiento de edición existente; la ejecución no consume siempre esa cuadrícula. |
| Detector | Estado A1/A2 guardado por separado. | Proyección de pitch classes aún lee el detector global de A1. |
| Escalas | Hay un contador de octavas A2, pero la reproducción y varios parámetros consultan afinación/tonalidad globales; la UI deshabilita la escala en A2 independiente. | No hay escala independiente operativa para A2. |
| Audio | Audio 1 y Audio 2 tienen reproductores/tiempos separados y existe sincronización dual. El análisis y el acoplamiento armónico permanecen principalmente globales. | Parcial; sincronización de transporte no equivale a independencia del análisis o del compás. |
| Volumen sintetizado | El estado conserva `volume1`/`volume2`, pero ambos llaman al volumen maestro del mismo `AudioEngine`. | No aislado en reproducción sintetizada. |
| Bajos y patrones rítmicos | La afinación de botones de bajos se calcula por instrumento; patrones, selección, BPM, captura y metrónomo son estado único. | El panel físico distingue A1/A2; la ejecución/edición rítmica no. |

## Hallazgos

### H-01 — La reproducción del compás A2 independiente consulta la cuadrícula de A1

**Prioridad: Alta (P1) · Estado: resuelto**

`_playBeatChord` recibe `accordionNumber`, pero obtiene la fila de `state.measures` y usa selección marcada, compases silenciados y acoplamiento globales. En cambio, la edición de A2 independiente guarda su progreso en `panel2.compasGrid`. El timer sí puede pasar a `_playBeatChord` la selección propia de A2, pero eso no cambia la fuente de las notas: puede reproducirse el contenido de A1 en la posición de A2.

**Impacto:** la independencia se mantiene al editar/mostrar, pero puede fallar al escuchar; el usuario puede creer que su compás propio no se guardó o escuchar acordes ajenos.

**Evidencia:** [accordion_controller.dart](acordeon_flutter/lib/presentation/controllers/accordion_controller.dart#L3891), [línea 3926](acordeon_flutter/lib/presentation/controllers/accordion_controller.dart#L3926), [línea 4287](acordeon_flutter/lib/presentation/controllers/accordion_controller.dart#L4287). La prueba de aislamiento actual valida conservación y edición, no una reproducción con dos progresiones distintas: [independent_a2_compas_isolation_test.dart](acordeon_flutter/test/independent_a2_compas_isolation_test.dart).

**Resolución:** la ejecución y edición del compás ahora resuelven un `CompasGridState` efectivo para el panel, incluidas marcas, silencios, firma de tiempo y asignación múltiple. Se añadió una prueba que ejecuta acordes distintos y confirma los MIDI de A2.

### H-02 — El volumen del sintetizador no es independiente por panel

**Prioridad: Alta (P1) · Estado: resuelto para el sintetizador por panel**

La implementación anterior aplicaba un volumen maestro a ambos paneles. Ahora `PanelAudioEngine` enruta nota, apagado y volumen/mute por acordeón; Web Audio usa buses de ganancia y el sintetizador Rust reserva voces por panel. La DLL versionada de Windows se reconstruyó con los exports nuevos. El enlace `syncVolume` sigue siendo una opción explícita independiente del modo de acordeón; las pruebas de aislamiento lo desactivan antes de comprobar volúmenes separados.

**Evidencia:** [accordion_controller.dart](acordeon_flutter/lib/presentation/controllers/accordion_controller.dart#L3609), [audio_engine_bridge.dart](acordeon_flutter/lib/core/audio/audio_engine_bridge.dart#L1).

**Criterio pendiente:** confirmar en ejecución la mezcla de dos acordes simultáneos en Web Audio y Windows, y aplicar/validar el bus de panel en las futuras voces de ritmo de bajos. Mantener el enlace de volumen como política opcional explícita.

### H-03 — El selector de tonos del diapasón A2 consume el detector de A1

**Prioridad: Alta (P1) · Estado: resuelto**

Aunque el estado y las acciones del detector guardan `detectorMode2`, `detectorSelectedButtons2` y `detectedChord2`, `activeChordPitchClassesProvider(2)` observa `detectorMode`, `detectorSelectedButtons` y `detectedChord` sin seleccionar los campos del acordeón solicitado. Como el diapasón utiliza ese provider, el detector de A2 no proyecta necesariamente su propio resultado y el de A1 puede aparecer en A2.

**Impacto:** el estado interno pasa pruebas de independencia, pero el resultado visible no sigue ese aislamiento.

**Evidencia:** estado por acordeón en [accordion_controller.dart](acordeon_flutter/lib/presentation/controllers/accordion_controller.dart#L317) y selector compartido en [línea 10926](acordeon_flutter/lib/presentation/controllers/accordion_controller.dart#L10926). El test actual comprueba que los campos A1/A2 se actualizan por separado, no el provider visual de A2: [accordion_independence_split_test.dart](acordeon_flutter/test/accordion_independence_split_test.dart).

**Resolución:** el selector de pitch classes toma el modo, botones y resultado del panel efectivo. La prueba de independencia verifica que la proyección de A2 contiene sus clases de tono y no consume el detector de A1.

### H-04 — Escala de A2 independiente no está implementada como dominio propio

**Prioridad: Media (P2) · Estado: resuelto**

La interfaz deshabilita explícitamente la escala de A2 independiente. Aunque existe `scaleOctaveCount2`, `getScaleMidiSequence`, `setScaleOctaveCount` y `playScaleSequence` no reciben un acordeón objetivo y usan tonalidad/afinación de A1; el estado de reproducción e índice de escala también son globales.

**Evidencia:** [measure_grid_widget.dart](acordeon_flutter/lib/presentation/widgets/measure_grid_widget.dart#L1340), [línea 4683](acordeon_flutter/lib/presentation/widgets/measure_grid_widget.dart#L4683), y [accordion_controller.dart](acordeon_flutter/lib/presentation/controllers/accordion_controller.dart#L8638), [línea 8730](acordeon_flutter/lib/presentation/controllers/accordion_controller.dart#L8730), [línea 8904](acordeon_flutter/lib/presentation/controllers/accordion_controller.dart#L8904).

**Resolución:** tonalidad, diapasón, octavas, rango, velocidad, reproducción, temporizador, nota de vista previa y resaltado se resuelven para el panel. El widget permite ejecutar la escala de A2 independiente y ofrece sus propios controles. Se agregó una prueba que valida la ejecución y la velocidad sin modificar A1.

### H-05 — Ritmo de bajos y parámetros de compás son globales

**Prioridad: Media (P2) · Estado: parcial**

La cuadrícula principal ya es susceptible de ser propia para A2, pero `compasTimeSignature`, biblioteca/selección de patrones, BPM de bajos, captura y metrónomo viven una sola vez en `AccordionSimulatorState`. La captura y varios widgets consultan `bassData1`; el panel físico de bajos sí dispone de `bassData2`, pero eso no hace que el ritmo guardado o reproducido pertenezca a A2.

**Impacto:** un modo independiente no puede conservar necesariamente dos configuraciones de ritmo, firma de tiempo y patrones con selección/reproducción separadas.

**Evidencia:** campos globales en [accordion_controller.dart](acordeon_flutter/lib/presentation/controllers/accordion_controller.dart#L599), [línea 675](acordeon_flutter/lib/presentation/controllers/accordion_controller.dart#L675); captura en [bass_rhythm_capture_dialog.dart](acordeon_flutter/lib/presentation/widgets/bass_rhythm_capture_dialog.dart#L161); generación de firma de tiempo en [línea 8727](acordeon_flutter/lib/presentation/controllers/accordion_controller.dart#L8727).

**Resolución parcial:** firma de tiempo del compás, silencios y modo de asignación múltiple ya viven por cuadrícula. **Pendiente:** incluir patrón activo, biblioteca/edición, BPM, captura y metrónomo en estado propio; la reproducción debe recibir el instrumento destino y su mezcla.

### H-06 — Análisis y acoplamiento de audio no siguen una política por panel

**Prioridad: Media (P2) · Estado: confirmado parcialmente**

Existen pistas/tiempos de Audio 1 y Audio 2, pero el informe de análisis (`audioReport`) y `isAudioCoupled` son únicos. La ruta de acordes de `_playBeatChord` usa ese informe y el tiempo del audio principal como fallback. A su vez, la sincronización de reproducción dual es una bandera distinta del modo Independencia/Traslación/Réplica.

**Impacto:** “reproducir ambos audios a la vez” no implica que cada compás utilice el análisis, tempo, marcas ni acoplamiento de su propio archivo.

**Evidencia:** campos en [accordion_controller.dart](acordeon_flutter/lib/presentation/controllers/accordion_controller.dart#L566), [línea 642](acordeon_flutter/lib/presentation/controllers/accordion_controller.dart#L642), y fallback armónico en [línea 3966](acordeon_flutter/lib/presentation/controllers/accordion_controller.dart#L3966).

**Recomendación:** separar estado de pista, análisis, acoplamiento y reloj por instrumento; definir aparte si “sincronizar audio” enlaza play/pause, posición, tempo, análisis o una combinación elegible.

### H-07 — La política de vínculo está distribuida en varios booleanos y la fuente de verdad está duplicada

**Prioridad: Media (P2) · Riesgo de evolución**

Los modos de instrumento conviven con banderas independientes para volumen, diapasón-compás, audio dual y borrado. Esto permite que cada componente decida su propia interpretación del vínculo. Además, `AccordionPanelState` coexiste con campos legacy/globales y algunas operaciones actualizan una representación sin que los consumidores de reproducción/UI usen la otra. La especificación de modularización también describe como completado un objetivo que el controlador actual no refleja plenamente.

**Recomendación:** documentar una matriz única por dominio y conservar un único dato fuente por panel. Los enlaces deben ser políticas explícitas y predecibles, no copiar estado de forma implícita al cambiar de modo.

## Plan de implementación propuesto

### Fase 0 — Contrato de producto y línea base

1. Acordar la matriz de comportamiento por modo y dominio. Base sugerida:
   - **Independencia:** cada panel conserva configuración, edición y reproducción; una acción en A1 no muta A2.
   - **Réplica:** A2 reproduce la misma digitación física/gesto, interpretada con su propio instrumento y afinación.
   - **Traslación:** A2 reproduce el mismo contenido musical con digitación de su propio instrumento.
   - Enlaces de volumen, transporte, compás y audio se mantienen como opciones explícitas separadas cuando no sean inherentes al modo.
2. Registrar el resultado esperado al entrar/salir de cada modo: conservar datos propios, proyectar temporalmente la fuente, y restaurar el estado independiente al desvincular.
3. Investigar y estabilizar las fallas actuales de la suite completa antes de usarla como puerta de regresión.

**Salida:** tabla de contrato revisada y tests de caracterización; decisión explícita de qué datos se preservan y cuáles se proyectan al cambiar de modo.

### Fase 1 — Corregir incoherencias con el estado independiente ya existente

1. Parametrizar los selectores del diapasón para que detector y acorde activo usen el panel solicitado.
2. Corregir la reproducción de A2 para tomar cuadrícula, selección, marcas y silencios de su fuente efectiva.
3. Añadir tests de regresión con progresiones A1/A2 distintas y comprobar tanto la selección como las notas realmente enviadas al motor.

**Salida:** A2 independiente puede editar, mostrar y reproducir un compás distinto sin alterar A1.

### Fase 2 — Completar el estado de ejecución por panel

1. Llevar la escala al ámbito de panel: tonalidad, afinación, rango/octavas, velocidad, step activo, timer y botones resaltados.
2. Desacoplar el modo N/A de solo-nota del provider global, manteniendo la compatibilidad con los widgets actuales.
3. Incorporar ritmo de bajos, patrón seleccionado, BPM, captura, metrónomo y firma de tiempo en estado por instrumento.

**Salida:** pruebas A1/A2 de escala y bajo/ritmo que muestran independencia y proyección correcta en los dos modos vinculados.

### Fase 3 — Audio y mezcla

1. Separar estado de transporte/análisis por pista y definir las relaciones entre Audio 1, Audio 2, compás y detector.
2. Añadir ganancia/mute por instrumento al sintetizador y asegurar que ajustar A2 no cambia la salida de A1.
3. Formalizar el alcance de “Sincronizar audios” (play/pause, seek, BPM u opciones separadas) sin confundirlo con el modo de vínculo de los acordeones.
4. Mantener interfaces y adaptadores web/stub/IO compatibles; verificar el camino Flutter/Rust que corresponda a cada plataforma.

**Salida:** pruebas con dos pistas y dos compases distintos, volúmenes independientes, y combinaciones explícitas de audio vinculado/no vinculado.

### Fase 4 — Consolidar el modelo y migrar la UI

1. Usar `AccordionPanelState` como fuente de verdad para datos verdaderamente propios del panel; retirar duplicados legacy gradualmente con cambios pequeños y compatibilidad temporal.
2. Centralizar la resolución de “estado efectivo” por dominio para no repetir condiciones de independencia/réplica/traslación en controladores y widgets.
3. Actualizar SPEC-001 y documentación de usuario/arquitectura con el comportamiento ya validado.

**Salida:** transiciones de modo idempotentes, sin pérdida de borradores propios, una sola fuente por estado y pruebas completas verdes.

## Pruebas y criterios de aceptación

- En Independencia, cambiar en A1 y A2 por separado: afinación, fuelle, acorde libre, detector, compás, escala, patrón/BPM de bajos, volumen/mute y pista/análisis de audio. Ningún cambio debe mutar el otro panel.
- En Réplica y Traslación, probar las proyecciones físicas/musicales sin sobrescribir los ajustes propios que deban restaurarse al volver a Independencia.
- Reproducir compases deliberadamente distintos en A1 y A2; comprobar los MIDI/sonidos y el estado visual de cada uno.
- Cambiar volumen A2 con A1 sonando y verificar que A1 conserva su nivel cuando la sincronización de volumen está apagada.
- Ejecutar `flutter analyze lib` y la suite completa desde `acordeon_flutter/`. Las pruebas de interfaz deben incluir dimensiones/keys estables y evitar falsos negativos por layout.

## Verificación

- `flutter analyze lib`: **correcto**, sin issues.
- Pruebas focalizadas `accordion_independence_split_test.dart`, `independent_a2_compas_isolation_test.dart` y `tras_and_independent_playback_test.dart`: **32 pasaron**.
- Línea base previa a la implementación: `flutter test` completo **falló** (**385 pasaron, 42 fallaron**). Los fallos aparecieron en varios grupos de UI/audio y no se atribuyen a estos cambios sin triage.
- Durante la implementación, `flutter analyze lib test\accordion_independent_behavior_test.dart`: **correcto**, sin issues.
- Pruebas focalizadas de independencia, compás y proyección: **36 pasaron**.
- Tras integrar los cambios, `flutter analyze lib test\accordion_independent_behavior_test.dart`: **correcto**, sin issues.
- Tras integrar los cambios, `flutter test` completo: **390 pasaron, 42 fallaron**. Se mantiene el mismo número de fallos que en la línea base; los tests nuevos de independencia pasan. La suite completa sigue sin estar verde y esos 42 fallos preexistentes requieren triage.
- Fase de mezcla por panel: `cargo test` **32 pasaron**; `cargo build --release --lib` **correcto** y se verificaron los cuatro exports FFI de notas/apagados/volumen por panel.
- DLL Windows versionada: reconstruida desde `target\release`; el camino de pruebas ya no debe depender de la DLL antigua sin exports.
- Prueba `accordion_independent_behavior_test.dart`: **5 pasaron** tras hacer explícito que `syncVolume` esté desactivado en el caso de independencia.
