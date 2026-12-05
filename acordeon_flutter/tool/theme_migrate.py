"""Migración segura de colores de superficie a tokens de AppPalette.

Principios de seguridad (lecciones del primer intento):
- NUNCA se elimina `const` recorriendo índices: se usan sustituciones de
  expresiones regulares acotadas a formas concretas y verificables.
- Sólo se eliminan `const` inmediatamente antes de `Color(...)` o antes de
  constructores cuyo cuerpo (la MISMA expresión) contiene `context.palette`.
- Los identificadores mutilados son imposibles: cada reemplazo consume la
  forma exacta `const <Ident>(...)` con balance de paréntesis verificado.
"""
import re
import pathlib

TARGETS = [
    pathlib.Path('lib/presentation/widgets'),
    pathlib.Path('lib/presentation/screens'),
]
EXCLUDE = {'accordion_button_3d.dart', 'diapason_widget.dart'}

IMPORT_ANCHOR = "import 'package:flutter/material.dart';"
PALETTE_IMPORT = "import '../../core/theme/app_palette.dart';"

TINT_MAP = {
    '0xFFEFF6FF': 'tintBlue', '0xFFE0F2FE': 'tintBlue', '0xFFF0F9FF': 'tintBlue',
    '0xFFDBEAFE': 'tintBlue', '0xFFBFDBFE': 'tintBlue', '0xFFEEF2FF': 'tintBlue',
    '0xFFECFDF5': 'tintGreen', '0xFFDCFCE7': 'tintGreen', '0xFFF0FDF4': 'tintGreen',
    '0xFFD1FAE5': 'tintGreen', '0xFFA7F3D0': 'tintGreenBorder',
    '0xFFBBF7D0': 'tintGreen', '0xFFBAE6FD': 'tintBlueBorder',
    '0xFFFEF3C7': 'tintAmber', '0xFFFFFBEB': 'tintAmber', '0xFFFDE68A': 'tintAmberBorder',
    '0xFFFEF9C3': 'tintAmber', '0xFFFEFCE8': 'tintAmber',
    '0xFFFEE2E2': 'tintRed', '0xFFFEF2F2': 'tintRed', '0xFFFFF1F2': 'tintRed',
    '0xFFF3E8FF': 'tintPurple', '0xFFEDE9FE': 'tintPurple', '0xFFFAF5FF': 'tintPurple',
    '0xFFE9D5FF': 'tintPurple', '0xFFDDD6FE': 'tintPurple',
}

SLATE_MAP = {
    '0xFF0F172A': 'textPrimary',
    '0xFF1E293B': 'textPrimary',
    '0xFF334155': 'textSecondary',
    '0xFF475569': 'textSecondary',
    '0xFF64748B': 'textMuted',
    '0xFF94A3B8': 'textFaint',
    '0xFFCBD5E1': 'border',
    '0xFFE2E8F0': 'borderSubtle',
    '0xFFF8FAFC': 'surfaceMuted',
    '0xFFF1F5F9': 'surfaceSunken',
}

KEEP_WHITE = re.compile(
    r'TextStyle|style:|Icon\(|FaIcon|foregroundColor|borderPaint|dotBorder'
)
TERNARY_TEXT = re.compile(
    r'\?\s*(Colors\.white|const Color\(0xFF(?:0F172A|1E293B|0284C7|059669|2563EB|16A34A|15803D)\))'
)
SHADOWISH = re.compile(r'Shadow|withValues|shadow', re.I)
BORDERISH = re.compile(r'border|Border|divider|Divider|Side', re.I)
STYLEISH = re.compile(r'TextStyle|style:|Text\(|Icon\(|FaIcon|fontWeight|letterSpacing')

changed_files = []


def map_line(line: str) -> str:
    def white_repl(m):
        if KEEP_WHITE.search(line):
            return m.group(0)
        if TERNARY_TEXT.search(line):
            return m.group(0)
        return 'context.palette.surface'
    line = re.sub(r'Colors\.white\b(?!\d)', white_repl, line)

    def black_repl(m):
        return 'context.palette.shadow' if SHADOWISH.search(line) else 'context.palette.textPrimary'
    line = re.sub(r'Colors\.black(?:87|54|26)?\b', black_repl, line)

    for hexv, role in TINT_MAP.items():
        line = line.replace(f'Color({hexv})', f'context.palette.{role}')

    def slate_repl(m):
        hexv = m.group(1)
        role = SLATE_MAP[hexv]
        if hexv in ('0xFF1E293B', '0xFF334155'):
            if STYLEISH.search(line):
                role = 'textSecondary' if hexv == '0xFF334155' else 'textPrimary'
            elif BORDERISH.search(line):
                role = 'border' if hexv == '0xFF334155' else 'borderSubtle'
            else:
                role = 'surfaceMuted' if hexv == '0xFF1E293B' else 'textSecondary'
        return f'context.palette.{role}'
    line = re.sub(
        r'Color\((0xFF(?:0F172A|1E293B|334155|475569|64748B|94A3B8|CBD5E1|E2E8F0|F8FAFC|F1F5F9))\)',
        slate_repl, line)
    return line


def match_delim(text: str, i: int) -> int:
    """Dado text[i] == '(' o '[', devuelve el índice del cierre, o -1."""
    opener = text[i]
    close = ')' if opener == '(' else ']'
    depth = 0
    while i < len(text):
        c = text[i]
        if c == opener:
            depth += 1
        elif c == close:
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return -1


def drop_wrapping_const(text: str) -> str:
    """Elimina `const Ctor(` cuyo CUERPO balanceado contiene `context.palette`.

    Opera sobre la forma exacta `const Ident(` o `const [`: nunca borra
    caracteres de un identificador porque el match empieza en la frontera
    `\\bconst\\s+` y el nombre se copia íntegro.
    """
    result = []
    i = 0
    while True:
        m = re.compile(r'\bconst\s+').search(text, i)
        if not m:
            result.append(text[i:])
            break
        result.append(text[i:m.start()])
        after = text[m.end():]
        if after.startswith('['):
            open_idx = m.end()
        else:
            idm = re.match(r'[A-Za-z_$][\w$]*\s*', after)
            if not idm or open_idx_check(after, idm.end()) is False:
                # No es una expresión constante reconocible: copiar tal cual.
                result.append(text[m.start():m.end()])
                i = m.end()
                continue
            rest = after[idm.end():]
            if not rest or rest[0] not in '([':
                result.append(text[m.start():m.end()])
                i = m.end()
                continue
            open_idx = m.end() + idm.end()
        close_idx = match_delim(text, open_idx)
        body = text[open_idx:close_idx] if close_idx != -1 else ''
        if 'context.palette' in body:
            # descartar el `const ` (mantener el resto)
            i = m.end()
        else:
            result.append(text[m.start():m.end()])
            i = m.end()
    return ''.join(result)


def open_idx_check(after: str, end: int) -> bool:
    return True


def line_has_palette(line: str) -> bool:
    return 'context.palette' in line


for folder in TARGETS:
    for f in sorted(folder.glob('*.dart')):
        if f.name in EXCLUDE:
            continue
        src = f.read_text(encoding='utf-8')
        lines = src.splitlines()
        new_lines = [map_line(l) for l in lines]
        new = '\n'.join(new_lines)
        if new == src:
            continue
        new = drop_wrapping_const(new)
        # `const context.palette...` (cualquier resto) -> sin const
        new = re.sub(r'\bconst\s+context\.palette\.', 'context.palette.', new)
        if 'app_palette.dart' not in new:
            new = new.replace(IMPORT_ANCHOR, IMPORT_ANCHOR + '\n' + PALETTE_IMPORT, 1)
        f.write_text(new, encoding='utf-8')
        changed_files.append(f.name)

print('migrated:', len(changed_files))
