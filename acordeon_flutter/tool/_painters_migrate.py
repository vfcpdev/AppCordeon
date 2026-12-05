"""Migra SOLO el cuerpo de los CustomPainters de dos archivos grandes,
inyectando `final AppPalette palette;` y sustituyendo los literales de
superficie por roles. Los métodos build quedan intactos (conservan
context.palette si lo tuvieran; aquí no lo tienen aún).
"""
import io
import re

SLATE = {
    '0xFF0F172A': 'textPrimary', '0xFF1E293B': 'textPrimary',
    '0xFF334155': 'textSecondary', '0xFF475569': 'textSecondary',
    '0xFF64748B': 'textMuted', '0xFF94A3B8': 'textFaint',
    '0xFFCBD5E1': 'border', '0xFFE2E8F0': 'borderSubtle',
    '0xFFF8FAFC': 'surfaceMuted', '0xFFF1F5F9': 'surfaceSunken',
}
TINTS = {
    '0xFFEFF6FF': 'tintBlue', '0xFFE0F2FE': 'tintBlue', '0xFFF0F9FF': 'tintBlue',
    '0xFFECFDF5': 'tintGreen', '0xFFDCFCE7': 'tintGreen',
    '0xFFFEF3C7': 'tintAmber', '0xFFFEE2E2': 'tintRed', '0xFFF3E8FF': 'tintPurple',
}

FILES = {
    'lib/presentation/widgets/floating_timeline_compas_widget.dart': {
        'painter_class': '_TimelineBandPainter',
        'ctor_anchor': 'const _TimelineBandPainter({\n    required this.measures,',
        'ctor_new': 'const _TimelineBandPainter({\n    required this.palette,\n    required this.measures,',
        'call_anchor': 'painter: _TimelineBandPainter(\n                                                  measures: state.measures,',
        'call_new': 'painter: _TimelineBandPainter(\n                                                  palette: context.palette,\n                                                  measures: state.measures,',
    },
    'lib/presentation/widgets/score_viewer_dialog.dart': {
        'painter_class': '_SheetMusicPainter',
        'ctor_anchor': 'const _SheetMusicPainter({\n    required this.doc,',
        'ctor_new': 'const _SheetMusicPainter({\n    required this.palette,\n    required this.doc,',
        'call_anchor': 'painter: _SheetMusicPainter(\n                      doc: doc,',
        'call_new': 'painter: _SheetMusicPainter(\n                      palette: context.palette,\n                      doc: doc,',
    },
}

def sub_line(l: str) -> str:
    for hx, role in TINTS.items():
        l = l.replace(f'Color({hx})', f'palette.{role}')
    for hx, role in SLATE.items():
        l = l.replace(f'Color({hx})', f'palette.{role}')
    l = re.sub(r'Colors\.white\b(?!\d)', 'palette.surface', l)
    l = re.sub(r'Colors\.black(?:87|54|26)?\b', 'palette.shadow', l)
    return l

for path, cfg in FILES.items():
    s = io.open(path, encoding='utf-8').read()
    # localiza el cuerpo de la clase painter (desde su declaración hasta el siguiente 'class ' o EOF)
    cls = cfg['painter_class']
    start = s.index(f'class {cls} extends CustomPainter')
    nxt = s.find('\nclass ', start + 1)
    body_end = nxt if nxt != -1 else len(s)
    body = s[start:body_end]
    new_body = '\n'.join(sub_line(l) for l in body.split('\n'))
    s = s[:start] + new_body + s[body_end:]
    # constructor
    if cfg['ctor_anchor'] in s:
        s = s.replace(cfg['ctor_anchor'], cfg['ctor_new'], 1)
        # añadir el campo palette tras la primera llave de clase
        s = s.replace(f'class {cls} extends CustomPainter {{',
                      f'class {cls} extends CustomPainter {{\n  final AppPalette palette;', 1)
    if cfg['call_anchor'] in s:
        s = s.replace(cfg['call_anchor'], cfg['call_new'], 1)
    else:
        print('CALL ANCHOR NOT FOUND in', path)
    io.open(path, 'w', encoding='utf-8', newline='').write(s)
    print('migrated painter in', path)
