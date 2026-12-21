"""Compares the zoo state of this PC (host file console) and PC 2 (network console). python compare.py [pc2 ip]"""
import subprocess, sys, os, re
here=os.path.dirname(os.path.abspath(__file__)); ip=sys.argv[1] if len(sys.argv)>1 else __import__('lanconf').PC2
def state(args):
    out=subprocess.run([sys.executable,os.path.join(here,'repl.py')]+args+[os.path.join(here,'dev','state.lua'),'6'],capture_output=True,text=True,encoding='utf8',errors='replace').stdout
    return dict(l[3:].split('=',1) for l in out.splitlines() if l.startswith('ST '))
a,b=state([]),state(['@'+ip])
if not a or not b: print('no state:', 'pc1' if not a else '', 'pc2' if not b else ''); sys.exit(1)
same=diff=0
import re
def pos(v):
    m=re.search(r'pos=([-\d.]+),([-\d.]+),([-\d.]+)',v); return [float(x) for x in m.groups()] if m else None
for k in sorted(set(a)|set(b)):
    va,vb=a.get(k,'<absent>'),b.get(k,'<absent>')
    if va==vb: same+=1; print('  =  %-46s %s'%(k[:46],va))
    else:
        pa,pb=pos(va),pos(vb)
        if pa and pb: print('      -> %.1f m apart'%(sum((x-y)**2 for x,y in zip(pa,pb))**.5))
        diff+=1; print(' DIFF %-46s PC1: %s\n      %-46s PC2: %s'%(k[:46],va,'',vb))
print('%d identical, %d different'%(same,diff))
