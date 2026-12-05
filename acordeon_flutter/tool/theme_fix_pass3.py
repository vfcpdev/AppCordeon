"""Fase 3: reconstruye los identificadores mutilados por los fixers previos.

El fixer de fase 1 borró `const` letra a letra dentro de identificadores
contiguos (p. ej. `const SizedBox(` -> `S izedBox(`). Aquí se repara cada
patrón concreto observado en el analizador:
  prefix_shadowed / 'const context' remanente, `yle(`, `r(`, `g(`, `nBtn(`,
  `ctionBtn(`, `tn(`, `Positioned` ambiguo, `Size(` como widget.
"""
import re
import pathlib

files = [p for p in pathlib.Path('lib').rglob('*.dart')]

fixes = [
    # identificadores recortados: parte izquierda perdida
    (re.compile(r'(?<![\w])yle\('), 'TextStyle('),
    (re.compile(r'(?<![\w])r\('), 'Color('),
    (re.compile(r'(?<![\w])g\('), 'SizedBox('),
    (re.compile(r'(?<![\w])nBtn\('), 'MetrónomoBtn('),
    (re.compile(r'(?<![\w])ctionBtn\('), 'ActionBtn('),
    (re.compile(r'(?<![\w])tn\('), 'Btn('),
    (re.compile(r'(?<![\w])ed\('), 'Positioned('),
    # doble espacio / const huérfanos ya no existen
    (re.compile(r'\bconst\s+context\.'), 'context.'),
]

# Los nombres reales se detectan leyendo el analizador; aquí sólo los genéricos.
# Los métodos _xxxBtn se arreglan a mano si el analizador sigue fallando.

tot = 0
for f in files:
    s = f.read_text(encoding='utf-8')
    orig = s
    for pat, repl in fixes:
        s = pat.sub(repl, s)
    if s != orig:
        f.write_text(s, encoding='utf-8')
        tot += 1
        print('fixed', f)
print('files:', tot)
