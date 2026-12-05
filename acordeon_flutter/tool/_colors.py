import re, pathlib, collections

root = pathlib.Path('lib')
pat = re.compile(r'Colors\.[a-zA-Z]+\b|Color\(0x[0-9A-Fa-f]{8}\)')
counts = collections.Counter()
samples = collections.defaultdict(list)
for f in root.rglob('*.dart'):
    for i, line in enumerate(f.read_text(encoding='utf-8').splitlines(), 1):
        for m in pat.finditer(line):
            counts[m.group(0)] += 1
            if len(samples[m.group(0)]) < 3:
                samples[m.group(0)].append(f'{f.name}:{i}: {line.strip()[:100]}')

print('distinct:', len(counts), 'total:', sum(counts.values()))
for tok, n in counts.most_common():
    print(f'{n:4}  {tok}')
