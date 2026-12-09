# GUÍA DE DISEÑO Y ARQUITECTURA VISUAL: ACORDEÓN DIATÓNICO PRO
**Versión:** 2.1  
**Ubicación:** `d:/Documents/SideProjects/Acordeón/design.md`  
**Propósito:** Preservar la integridad visual, funcionalidad del diapasón y coherencia de diseño en todas las iteraciones futuras.

---

## 1. PRINCIPIO FUNDAMENTAL: PRESERVACIÓN PERMANENTE DE LOS DIAPASONES

> [!IMPORTANT]
> **REGLA DE ORO DE LA INTERFAZ:**  
> Los diapasones de botones (Diapasón Principal `#diapason` y Diapasón Secundario/Comparativo `#secondaryDiapason`) son el núcleo visual y pedagógico de la aplicación.
> 
> 1. **NUNCA** deben desmontarse del DOM, desvincularse de sus listeners ni ser destruidos por limpiezas de contenedores secundarios.
> 2. **NUNCA** deben quedar permanentemente ocultos por overlays o modales que no puedan cerrarse con un solo clic o con la tecla `Escape`.
> 3. Al reproducir una pista de audio, partitura o compás, los botones del diapasón **deben iluminarse y sincronizarse** en tiempo real.
> 4. Cualquier aumento en la cantidad de compases mostrados debe realizarse preferentemente **en línea (ajustando la altura del contenedor en Columna 2)** antes de requerir un modo de pantalla completa que cubra el acordeón.

---

## 2. ARQUITECTURA DEL LAYOUT EN DOS COLUMNAS

La aplicación utiliza un layout maestro responsivo de 2 columnas principales (`app-layout`):

```
+---------------------------------------------------------------------------------------------------+
| HEADER GLOBAL: Tonalidad, Afinación, Modo Fuelle, Notación (Latina/Alemana), Modo Espejo          |
+-------------------------------------------------+-------------------------------------------------+
| COLUMNA 1: DIAPASONES & DIGITACIÓN              | COLUMNA 2: REPRODUCTOR MP3 & CUADRÍCULA         |
|                                                 |                                                 |
| 1. Barra de Escalas & Grados Diatónicos         | 1. Zona de Carga (Drag & Drop / Selector MP3)   |
| 2. Diapasón 1: Principal (31 botones / 3 filas) | 2. Tarjeta de Tonalidad Detectada & BPM         |
| 3. Diapasón 2: Comparativo (ON/OFF)             | 3. Cuadrícula de Acordes (Compases 4/4):        |
| 4. Módulo de Armonía Diatónica (I - IV - V)     |    - Cabecera: Título + [✓] [+] [Acoplar] [⋮]   |
| 5. Barra Lateral de Acordes & Arpegios          |    - Contenedor de Compases (Altura dinámica)   |
|                                                 | 4. Controles de Transporte, Metrónomo & Pitch   |
+-------------------------------------------------+-------------------------------------------------+
```

---

## 3. ESPECIFICACIÓN: BOTÓN ACOPLAR / DESACOPLAR (`btnUndockChordGrid`)

### Problema Resuelto
Anteriormente, el botón sufría desbordamiento de ancho (`width: 24px` forzado por estilos genéricos de botones de acción), provocando que la palabra *"Desacoplar"* se recortara antiestéticamente a `"...sac pla"`. Adicionalmente, el modo desacoplado tomaba toda la pantalla (`100vw x 100vh`) sin dejar visible el diapasón.

### Especificación de Diseño
1. **Clase CSS:** `.btn-action.btn-undock-toggle`
   - Ancho flexible automático (`width: auto !important; min-width: 28px; height: 22px;`).
   - Padding horizontal óptimo (`padding: 0 7px;`) y `white-space: nowrap;`.
   - Colores: Azul primario profesional (`#0284c7`), texto blanco en negrita (`font-weight: 700`).
   - Al estar en modo desacoplado activo, cambia a estilo sutil pizarra (`#475569`) con clase `.is-active`.
2. **Comportamiento Responsivo:**
   - En pantallas muy estrechas o móviles (`max-width: 480px`), la etiqueta de texto se oculta automáticamente (`.btn-undock-text { display: none; }`) dejando el ícono centrado sin distorsionar la barra.
3. **Estados Visuales:**
   - **Acoplado (Predeterminado):** Ícono `fas fa-up-right-and-down-left-from-center` | Texto: `Desacoplar` | Tooltip: `Desacoplar a ventana completa para ver más compases (F / Doble clic)`.
   - **Desacoplado:** Ícono `fas fa-down-left-and-up-right-to-center` | Texto: `Acoplar` | Tooltip: `Acoplar / Salir de ventana completa (Esc)`.
4. **Cierre y Restauración Segura:**
   - Se puede alternar con: clic en el botón, doble clic en la barra de cabecera o pulsando la tecla `Escape`.
   - Al volver al modo acoplado, el scroll y el estado del diapasón permanecen 100% operativos.

---

## 4. ESPECIFICACIÓN: CONTROL KEBAB (`⋮`) Y ALTURA DE CUADRÍCULA

Para evitar la sobrecarga visual de botones en la cabecera de la cuadrícula y permitir ver más compases **sin perder de vista los diapasones**, se implementa un **Control Kebab (`btnGridKebab`)** con menú desplegable.

```
CABECERA DE LA CUADRÍCULA:
[田 CUADRÍCULA DE ACORDES (4/4)]               [✓] [+] [⤢ Desacoplar] [⋮]
                                                                        |
                                         +------------------------------+
                                         | ↕ ALTURA / FILAS VISIBLES    |
                                         | ✓ 3 Filas (156px) - Compacto |
                                         |   4 Filas (208px)            |
                                         |   6 Filas (312px)            |
                                         |   8 Filas (416px)            |
                                         |   Todas las filas (Auto)     |
                                         |   Personalizar filas...      |
                                         | ---------------------------- |
                                         | 🔧 HERRAMIENTAS              |
                                         |   Cargar / Importar CSV...   |
                                         |   Guardar / Exportar CSV...  |
                                         |   Digitar progresión...      |
                                         | ---------------------------- |
                                         | 🗑 Borrar todos los acordes  |
                                         +------------------------------+
```

### Opciones de Altura Dinámica de la Cuadrícula:
Cada fila de compás tiene una altura calculada de ~52px (compás + 4 pulsos + márgenes):
- **3 Filas:** Altura máxima `156px` (modo compacto por defecto, deja el reproductor y diapasón totalmente visibles sin necesidad de scroll en pantallas estándar).
- **4 Filas:** Altura máxima `208px`.
- **6 Filas:** Altura máxima `312px` (ideal para seguir canciones completas con 24 compases).
- **8 Filas:** Altura máxima `416px` (sesiones intensivas de transcripción).
- **Todas las Filas:** Altura `none` (auto-expandible; el contenedor se expande según la cantidad total de compases generados).
- **Personalizar Filas:** Abre el modal numérico existente para introducir cualquier valor entre 1 y 99.

### Transición Suave y Persistencia:
- La propiedad `max-height` en `#audioMeasureGridContainer` incluye una transición CSS fluida:
  ```css
  .chord-measure-grid {
      transition: max-height 0.25s cubic-bezier(0.16, 1, 0.3, 1);
  }
  ```
- La selección del usuario se guarda automáticamente en `localStorage` con la clave `acordeon_grid_rows` para conservarse en futuras visitas.

---

## 5. DIRECTRICES DE CALIDAD PARA MODIFICACIONES FUTURAS

1. **No saturar la barra de herramientas:** Si se agrega una nueva funcionalidad a la cuadrícula, agréguela como una opción dentro del menú kebab, nunca como un botón suelto adicional en la barra superior.
2. **Verificación de Diapasones:** Antes de confirmar cualquier cambio en los controladores o vistas, verificar que:
   - El diapasón primario responda a clics izquierdos (Cerrar) y derechos (Abrir).
   - El 2do diapasón (si está activo) se actualice coherentemente.
   - La reproducción de compases ilumine las notas correspondientes en el acordeón.
3. **Compatibilidad hacia atrás de IDs del DOM:** Los IDs históricos (`btnExportChordsCsv`, `btnImportChordsCsv`, etc.) deben mantenerse presentes en el DOM para evitar errores `null` en scripts o extensiones existentes.
