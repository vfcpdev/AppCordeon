import re
import pathlib

ANALYZE = pathlib.Path('tool/_analyze.txt')

err_re = re.compile(r"Undefined name 'context'.*?- ([^:]+):(\d+):(\d+)")
errors = []
for line in ANALYZE.read_text(encoding='utf-16', errors='ignore').splitlines():
    m = err_re.search(line)
    if m:
        path = m.group(1).replace('\\', '/')
        if 'lib/' in path:
            path = 'lib/' + path.split('lib/', 1)[1]
        errors.append((path, int(m.group(2))))

print('errors parsed:', len(errors))
sig_re = re.compile(r'^\s*(?:Widget|List<Widget>|Color|BoxDecoration|Widget\?|int|String|double|bool|List<Color|void)\s+(_\w+)\s*\(')

by_file = {}
for p, ln in errors:
    by_file.setdefault(p, []).append(ln)

for path, lines in sorted(by_file.items()):
    src_lines = pathlib.Path(path).read_text(encoding='utf-8').splitlines()
    for ln in sorted(set(lines)):
        found = False
        for i in range(ln - 1, max(0, ln - 300), -1):
            l = src_lines[i - 1]
            m = sig_re.match(l)
            if m:
                name = m.group(1)
                has_ctx = False
                j = i - 1
                depth = l.count('(') - l.count(')')
                while depth > 0 and j < len(src_lines) - 1:
                    j += 1
                    depth += src_lines[j].count('(') - src_lines[j].count(')')
                    if 'BuildContext' in src_lines[j]:
                        has_ctx = True
                if not has_ctx and 'BuildContext' not in l:
                    print(f'{path}:{ln} -> {name} (sig at line {i})')
                found = True
                break
        if not found:
            print(f'{path}:{ln} -> ?? (no signature found within 300 lines)')
