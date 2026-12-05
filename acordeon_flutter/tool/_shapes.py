import re, pathlib, collections

root = pathlib.Path('lib')
pat = re.compile(r'Colors\.[a-zA-Z]+\b|Color\(0x[0-9A-Fa-f]{8}\)')
targets = {'Colors.white', 'Color(0xFFCBD5E1)', 'Color(0xFF64748B)', 'Color(0xFFE2E8F0)',
           'Color(0xFF0F172A)', 'Colors.black', 'Color(0xFFF1F5F9)', 'Color(0xFF94A3B8)',
           'Color(0xFFF8FAFC)', 'Color(0xFF475569)', 'Color(0xFF334155)', 'Color(0xFF1E293B)'}
shapes = collections.defaultdict(collections.Counter)
for f in root.rglob('*.dart'):
    for line in f.read_text(encoding='utf-8').splitlines():
        for m in pat.finditer(line):
            t = m.group(0)
            if t not in targets:
                continue
            shape = line.strip()
            shape = shape[:m.start()].strip() + ' <C> ' + line[m.end():].strip()
            shapes[t][shape[:120]] += 1

for t in targets:
    print(f'\n########## {t}  ({sum(shapes[t].values())})')
    for s, n in shapes[t].most_common(22):
        print(f'  {n:3} | {s}')
