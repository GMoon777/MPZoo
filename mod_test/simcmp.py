"""Compares the simulation state of the two games (dev/sim.lua), without any UI.
  python simcmp.py            -> one comparison
  python simcmp.py 60 3       -> a comparison every 60 s, 3 times (to see the drift)"""
import subprocess, sys, time, os, re
D = "H:/Planete zoo 2/mod_test/dev/"
HERE = os.path.dirname(os.path.abspath(__file__))
def read(host):
    a = [sys.executable, os.path.join(HERE, 'repl.py')] + ([host] if host else []) + ["return dofile('%ssim.lua')" % D, '6']
    out = subprocess.run(a, capture_output=True, text=True, encoding='utf8', errors='replace').stdout
    return dict(m.groups() for m in re.finditer(r'^SIM ([^=]+)=(.*)$', out, re.M))
def group(k): return k.split('.')[0]
def once():
    a, b = read(None), read('@' + __import__('lanconf').PC2)
    if not a or not b: print('no answer: PC1 %d keys, PC2 %d keys' % (len(a), len(b))); return
    same, diff = {}, []
    for k in sorted(set(a) | set(b)):
        if a.get(k) == b.get(k): same[group(k)] = same.get(group(k), 0) + 1
        else: diff.append((k, a.get(k, '-'), b.get(k, '-')))
    print(time.strftime('%H:%M:%S'), 'identical: %d keys, different: %d' % (sum(same.values()), len(diff)))
    for k, x, y in diff: print('  %-34s PC1=%-16s PC2=%s' % (k, x, y))
n = int(sys.argv[2]) if len(sys.argv) > 2 else 1
for i in range(n):
    once()
    if i < n - 1: time.sleep(float(sys.argv[1]))
