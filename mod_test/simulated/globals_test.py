"""A name used in a file of the mod before its own "local" line is another one, a global, and nil there: the wait before the planet hub never ran for
that reason (bLink, 28/12/2026). Every such name is looked for in what the compiler makes of each file.   python globals_test.py  (needs luac 5.3)"""
import glob, os, re, shutil, subprocess, sys, tempfile
DEV = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'dev')
LUAC = shutil.which('luac5.3') or shutil.which('luac')
if not LUAC: print('luac 5.3 is not here: not tested'); sys.exit(0)
def odd(path):
    src = open(path, encoding='utf8').read()
    r = subprocess.run([LUAC, '-l', '-p', path], capture_output=True, text=True)
    if r.returncode: return ['does not compile: ' + r.stderr.strip()]
    top = {}   # the names of the file itself, each with its line
    for i, l in enumerate(src.split('\n'), 1):
        m = re.match(r'local\s+(?:function\s+(\w+)|([\w\s,]+?)\s*(?:=|$|--))', l)
        if m:
            for n in ([m.group(1)] if m.group(1) else re.split(r'[\s,]+', m.group(2).strip())): top.setdefault(n, i)
    out = set()
    for m in re.finditer(r'\[(\d+)\]\s+[GS]ETTABUP\s+.*?; _ENV "(\w+)"', r.stdout):
        n, line = m.group(2), int(m.group(1))
        if n in top and line < top[n]: out.add('%s:%d uses %s, local since line %d' % (os.path.basename(path), line, n, top[n]))
    return sorted(out)
with tempfile.NamedTemporaryFile('w', suffix='.lua', delete=False) as f: f.write('local a = function() return late end\nlocal late = 1\n')
bad = odd(f.name); os.unlink(f.name); ok = len(bad) == 1
print(('PASS ' if ok else 'FAIL ') + 'the check sees such a name')
v = open(os.path.join(DEV, 'version.lua'), encoding='utf8').read().strip()
if not (v.startswith('return "') and v.endswith('"') and len(v) > 12): ok = False
print(('PASS ' if ok else 'FAIL ') + 'the version file says a version: ' + repr(v))
n = 0
for p in sorted(glob.glob(os.path.join(DEV, '*.lua'))):
    if os.path.basename(p).startswith('t_'): continue
    n += 1; r = odd(p)
    if r: ok = False; print('\n'.join('FAIL ' + x for x in r))
print(('PASS ' if ok else 'FAIL ') + '%d files' % n); print('1 / 1' if ok else '0 / 1'); sys.exit(not ok)
