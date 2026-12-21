import os, sys, subprocess, concurrent.futures as cf
LD=r"H:\Planete zoo 2\third_party\cobra-tools\modules\formats\utils\luadec\luadec.exe"
root=r"H:\Planete zoo 2\lua_extract"
files=[os.path.join(d,f) for d,_,fs in os.walk(root) for f in fs if f.endswith('.luac')]
def run(p):
    out=p[:-1]
    for extra in ([],['-s']):
        try:
            r=subprocess.run([LD,*extra,p],capture_output=True,timeout=60)
        except subprocess.TimeoutExpired: continue
        if r.stdout:
            open(out,'wb').write(r.stdout)
            return (p, r.stdout.count(b'DECOMPILER ERROR'))
    return (p,-1)
with cf.ThreadPoolExecutor(12) as ex: res=list(ex.map(run,files))
clean=sum(1 for _,n in res if n==0); err=sum(1 for _,n in res if n>0); fail=[p for p,n in res if n<0]
print('total',len(res),'clean',clean,'with errors',err,'failed',len(fail)); print('\n'.join(fail[:40]))
