import re, pathlib, collections

root = pathlib.Path('lib/presentation')
tokens = ['Colors.white', '0xFFF1F5F9', '0xFFF8FAFC', '0xFFE2E8F0', '0xFFCBD5E1',
          '0xFF0F172A', '0xFF64748B', '0xFF334155', '0xFF475569', '0xFF94A3B8',
          '0xFF1E293B', 'Colors.black']
pat = re.compile('|'.join(re.escape(t) for t in tokens))

total = 0
const_same_line = 0
per_token = collections.Counter()
samples = collections.defaultdict(list)

for f in root.rglob('*.dart'):
    for i, line in enumerate(f.read_text(encoding='utf-8').splitlines(), 1):
        for m in pat.finditer(line):
            total += 1
            per_token[m.group(0)] += 1
            if 'const' in line:
                const_same_line += 1
            if len(samples[m.group(0)]) < 6:
                samples[m.group(0)].append(f'{f.name}:{i}: {line.strip()[:110]}')

print('total occurrences:', total, ' on a line with const:', const_same_line)
print(per_token)
for k, v in samples.items():
    print('\n==', k)
    for s in v:
        print('  ', s)
