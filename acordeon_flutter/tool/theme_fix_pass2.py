"""Fase 2b: limpia los `const context.palette...` restantes y los artefactos
generados por el primer fixer (identificadores recortados)."""
import re
import pathlib

TARGETS = list(pathlib.Path('lib').rglob('*.dart'))

# 1. `const context.palette.x` -> `context.palette.x`
pat_const_ctx = re.compile(r'\bconst\s+context\.palette\.')

# 2. Identificadores recortados por el fixer anterior:
#    `yle(`  era `TextStyle(`   (const TextStyle( -> const  + ...Style()
#    `r(`    era `Color(`       (const Color(     -> const  + Colo r()
#    `g(`    era `Size(` / otros
artifacts = [
    (re.compile(r'(?<![\w])yle\('), 'TextStyle('),
    (re.compile(r'(?<![\w])r\('), 'Color('),
    (re.compile(r'(?<![\w])g\('), 'Size('),
]

tot = 0
for f in TARGETS:
    s = f.read_text(encoding='utf-8')
    orig = s
    s = pat_const_ctx.sub('context.palette.', s)
    for pat, repl in artifacts:
        s = pat.sub(repl, s)
    if s != orig:
        f.write_text(s, encoding='utf-8')
        tot += 1
print('files fixed:', tot)
