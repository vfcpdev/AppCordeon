"""Fase 2: limpia `const` inválidos tras la migración a palette."""
import re
import pathlib

TARGETS = [
    pathlib.Path('lib/presentation/widgets'),
    pathlib.Path('lib/presentation/screens'),
]

CONST_WORD = re.compile(r'\bconst\s+')

def find_body_end(text: str, start: int) -> int:
    """Devuelve el índice tras el paréntesis/corchete balanceado que abre en start."""
    opener = text[start]
    close = ')' if opener == '(' else ']'
    depth = 0
    i = start
    while i < len(text):
        c = text[i]
        if c == opener:
            depth += 1
        elif c == close:
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    return start

def fix(text: str) -> str:
    changed = True
    while changed:
        changed = False
        for m in list(CONST_WORD.finditer(text)):
            # tras `const` debe venir identificador + opcional <> + ( | [
            rest = text[m.end():]
            idm = re.match(r'[\w<>?,\s\.]*?[\(\[]', rest)
            if not idm:
                continue
            open_idx = m.end() + idm.end() - 1
            end = find_body_end(text, open_idx)
            body = text[open_idx:end]
            if ('palette' in body) or ('context.' in body):
                text = text[:m.start()] + text[m.end():]
                changed = True
    return text

total = 0
for folder in TARGETS:
    for f in sorted(folder.glob('*.dart')):
        src = f.read_text(encoding='utf-8')
        new = fix(src)
        if new != src:
            f.write_text(new, encoding='utf-8')
            total += 1
print('files fixed:', total)
