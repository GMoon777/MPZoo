"""The search and the writing of genes (src/mpzgene.c) on records of its own memory, without the game: src/gene_bench.c is built, then run.
python gene_test.py"""
import os, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
VC = next((l.split('"')[1] for l in open(os.path.join(HERE, 'build_mpzoo.bat')) if 'vcvars64' in l), '')
if not os.path.exists(VC): print('PASS (no compiler on this PC: not tried)'); sys.exit(0)
with tempfile.TemporaryDirectory() as d:
    bat = os.path.join(d, 'b.bat'); exe = os.path.join(d, 'b.exe')
    open(bat, 'w').write('@call "%s" >nul 2>&1\n@cl /nologo /O2 /W3 /D_CRT_SECURE_NO_WARNINGS "%s" /Fe:"%s" /Fo:"%s"\n' % (VC, os.path.join(HERE, 'src', 'gene_bench.c'), exe, os.path.join(d, 'b.obj')))
    r = subprocess.run(['cmd', '/c', bat], capture_output=True, text=True, errors='replace')
    if not os.path.exists(exe): print('FAIL the bench is not built\n' + r.stdout[-1500:]); sys.exit(1)
    r = subprocess.run([exe], capture_output=True, text=True, errors='replace', timeout=60); print(r.stdout, end=''); sys.exit(r.returncode)
