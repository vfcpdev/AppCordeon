# Prompt: Desarrollo de un Sintetizador de Acordeón Realista en Rust (DSP)

Actúa como un **Ingeniero Senior de Audio DSP (Digital Signal Processing) y Desarrollador Experto en Rust**. Tu objetivo es escribir y optimizar un motor de síntesis de audio en Rust que emule con la mayor fidelidad acústica posible el sonido de un **acordeón real**, cubriendo tanto la ejecución de **notas individuales** como la riqueza armónica y el comportamiento físico de los **acordes**.

---

## 1. Requisitos Acústicos y Físicos del Acordeón
Para que el sonido no suene como un sintetizador genérico (onda sierra o cuadrada simple), debes modelar las siguientes características físicas del instrumento:

1. **Lengüetas Libres (Free Reeds):**
   - El sonido nace de la vibración de lengüetas metálicas excitadas por flujo de aire.
   - Genera una forma de onda rica en armónicos pares e impares, asimétrica, similar a una combinación filtrada de onda sierra y pulso estrecho, con un ligero "zumbido" metálico característico en los armónicos medios-altos ($1.5\text{ kHz} - 4\text{ kHz}$).

2. **Voces Múltiples y Desafinación *Musette* (Tremolo Acústico):**
   - Un acordeón real rara vez usa una sola lengüeta por nota. Implementa un sistema de múltiples osciladores por voz (registros):
     - **Clarinete (8'):** Frecuencia fundamental ($f_0$).
     - **Bandon/Fagot (16'):** Una octava abajo ($f_0 / 2$).
     - **Piccolo (4'):** Una octava arriba ($f_0 \times 2$).
     - **Violín / Celeste (8'+):** Ligeramente desafinado respecto a $f_0$ (entre $+5$ y $+20$ cents, variable según la frecuencia) para crear el batimiento acústico (*beating*) natural del acordeón.
   - *Nota crítica:* La desafinación no debe ser constante en cents en todo el teclado; en los registros graves debe ser más sutil para evitar embarrar el sonido, y más pronunciada en los registros medios-agudos.

3. **Dinámica del Fuelle (Expresión y Timbre):**
   - La presión del fuelle no solo controla la amplitud (volumen), sino también el **brillo (contenido armónico)** y una **micro-desafinación por presión** (las lengüetas libres tienden a bajar ligeramente su afinación cuando la presión del aire es muy alta).
   - Implementa una envolvente ADSR suavizada con curvas logarítmicas/exponenciales donde el *Attack* tenga un ligero retardo mecánico ($15\text{ ms} - 40\text{ ms}$) simulando la inercia de la lengüeta al empezar a vibrar, y un *Release* corto ($30\text{ ms} - 80\text{ ms}$) con amortiguación rápida al cerrar la válvula.

4. **Resonancia de la Caja y Ruido Mecánico:**
   - Añade un **filtro paso banda o formante** sutil para simular la resonancia de la caja de madera y el cassotto (cámara de resonancia interna) que suaviza las frecuencias extremadamente agudas y da cuerpo cálido.
   - Opcional pero recomendado: un sutil ruido de aire filtrado (ruido rosa/blanco pasado por un filtro paso banda dinámico ligado a la presión del fuelle) y un micro-clic mecánico al presionar/soltar teclas o botones.

---

## 2. Manejo de Notas Individuales vs. Acordes (Polifonía)
Cuando se tocan acordes (especialmente en los bajos/acordes Stradella o acordes en el teclado derecho):

1. **Compresión Natural del Aire (Air Starvation / Sag):**
   - En un acordeón real, si se presionan 4 o 5 notas simultáneamente con la misma fuerza en el fuelle, el flujo de aire se reparte entre más lengüetas.
   - Implementa una reducción dinámica sutil de la ganancia individual y del brillo por cada voz activa simultáneamente (una especie de compresor/limitador físico basado en el número de válvulas abiertas), evitando el *clipping* digital y logrando que los acordes suenen cohesivos y orgánicos.

2. **Fase Independiente y Variación Orgánica:**
   - Cada nota del acorde debe iniciar con una fase aleatoria o libre (*free-running oscillators*), nunca sincronizadas a cero, para evitar efectos de *flanger* artificiales.
   - Aplica una micro-variación aleatoria ($\pm 1\text{ a } 2\text{ cents}$) por cada lengüeta individual para simular imperfecciones de fabricación humana.

3. **Separación de Registros (Mano Derecha vs. Bajos/Acordes):**
   - Si se simulan los bajos/acordes de la mano izquierda, dales mayor peso en los armónicos graves ($80\text{ Hz} - 300\text{ Hz}$) y un ataque ligeramente más contundente, manteniendo claridad para no opacar la melodía.

---

## 3. Especificaciones Técnicas en Rust
1. **Arquitectura y Rendimiento:**
   - Escribe código limpio, idiomático, libre de asignaciones de memoria (*zero-allocation*) dentro del *audio callback* en tiempo real.
   - Usa aritmética de punto flotante (`f32` o `f64` para los acumuladores de fase y filtros para evitar pérdida de precisión).
   - Utiliza tablas de búsqueda (*wavetables* con interpolación lineal o cúbica) o síntesis aditiva/band-limited (como PolyBLEP) para evitar el *aliasing* en frecuencias altas.

2. **Estructura del Código Esperada:**
   - Estructuras claras: `ReedOscillator`, `AccordionVoice`, `BellowsDynamics`, `CabinetFilter` y `AccordionSynth`.
   - Implementación de un mezclador polifónico con un limitador suave (*soft-clipping* tipo `tanh`) en la salida maestra para emular la saturación acústica cálida.
   - Documenta los parámetros clave (frecuencias de corte, valores de *detune*, tiempos de envolvente) para que puedan ajustarse fácilmente.

3. **Salida:**
   - Entrega el código en Rust listo para compilar (puedes usar `cpal` o `rodio` si necesitas un ejemplo de reproducción, o mantener el motor DSP puro y desacoplado de la salida de hardware).
   - Incluye un pequeño ejemplo en `main.rs` que demuestre tocando primero una **nota individual** con expresión de fuelle, y luego un **acorde mayor/menor** completo para validar la riqueza armónica y la ausencia de saturación.