"""Logged two-PC play session.
python session.py start     restart both games, load "test animaux" on both, link them (PC 1 = host), start logging
python session.py status    one STATE line from each game
python session.py collect   copy both logs since the session start into logs/<date>/ (pc1.log, pc2.log, merged.log, compare.txt)"""
import subprocess, sys, os, time, re, datetime
here=os.path.dirname(os.path.abspath(__file__)); IP=__import__('lanconf').PC2; ME=__import__('lanconf').PC1; P=__import__('lanconf').USER+'@'+IP
D="H:/Planete zoo 2/mod_test/dev/"
def sh(a, **k): return subprocess.run(a,capture_output=True,text=True,encoding='utf8',errors='replace',**k)
def ssh(c): return sh(['ssh','-o','BatchMode=yes','-o','ConnectTimeout=8',P,c]).stdout
def lua(pc, code, wait=4):
    r=sh([sys.executable,os.path.join(here,'repl.py')]+(['@'+IP] if pc==2 else [])+[code,str(wait)]).stdout
    l=[x for x in r.splitlines() if 'cmd.lua ->' in x]; return l[-1].split('cmd.lua -> ',1)[1] if l else ''
def until(pc, code, want, sec, what):
    t=time.time()
    while time.time()-t<sec:
        r=lua(pc,code,3)
        if want in r: print('PC%d %s (%.0f s)'%(pc,what,time.time()-t)); return r
        time.sleep(4)
    sys.exit('PC%d: timeout waiting for %s; last answer: %s'%(pc,what,r))
OLD='--old' in sys.argv
def start():
    sh(['taskkill','/f','/im','PlanetZoo2.exe']); ssh('taskkill /f /im PlanetZoo2.exe'); time.sleep(6)
    print(sh(['bash',os.path.join(here,'deploy.sh')]).stdout.strip())
    subprocess.Popen([r'E:\Steam\steam.exe','-applaunch','3219030']); ssh('schtasks /run /tn PZ2Launch')
    load="return dofile('%sloadzoo.lua')"%D
    for pc in (1,2): until(pc,"return 'up'",'up',240,'game started')
    time.sleep(45)   # a load asked during the intro screens is accepted but ignored
    park="local ok,r=pcall(function() local W=api.world.GetWorldAPIs() return W.park:GetParkName()..'/'..#W.habitat:GetHabitats() end) return tostring(r)"
    if OLD:
        for pc in (1,2): until(pc,load,'load requested',60,'load requested')
        for pc in (1,2): until(pc,park,'test animaux/4',300,'zoo loaded')
        time.sleep(5)
        print('PC1', lua(1,"MPZ.bTestSafe=true MPZ.sCoopPeer=nil return dofile('%ssession.lua')"%D,5))
        print('PC2', lua(2,"MPZ.bTestSafe=true MPZ.sCoopPeer='%s' return dofile('%ssession.lua')"%(ME,D),5))
    else:
        # the real flow: only the host loads a zoo; the guest stays in the main menu and receives the host's zoo
        until(1,load,'load requested',60,'load requested')
        print('PC1', lua(1,"MPZ.bTestSafe=true MPZ.bNoRebase=%s return MPZ.Link.Start('host')"%('true' if '--norebase' in sys.argv else 'nil'),4))
        print('PC2', lua(2,"MPZ.bTestSafe=true return MPZ.Link.Start('guest','%s')"%ME,8))
        until(1,park,'test animaux/4',300,'zoo loaded')
        until(2,"return MPZ.Link.State()",'session=true',400,'guest synchronised')
        until(1,"return MPZ.Link.State()",'state=idle',60,'host idle')
        print('PC1', lua(1,"return MPZ.Link.State()",4)); print('PC2', lua(2,"return MPZ.Link.State()",4))
    time.sleep(2); status()
def status():
    for pc in (1,2): print('PC%d'%pc, lua(pc,"return MPZ.SessionState()",4))
def cut(text):
    i=text.rfind('SESSION start'); i=text.rfind('\n',0,i)+1 if i>=0 else 0; return text[i:]
def collect():
    d=os.path.join(here,'logs',datetime.datetime.now().strftime('%Y-%m-%d_%H%M')); os.makedirs(d,exist_ok=True)
    status()
    a=cut(open(os.path.join(here,'dev','out.log'),encoding='utf8',errors='replace').read())
    sh(['scp','-q','-o','BatchMode=yes',P+':H:/Planete zoo 2/mod_test/dev/out.log',os.path.join(d,'pc2_full.log')])
    f=os.path.join(d,'pc2_full.log'); b=cut(open(f,encoding='utf8',errors='replace').read()); os.remove(f)
    open(os.path.join(d,'pc1.log'),'w',encoding='utf8').write(a); open(os.path.join(d,'pc2.log'),'w',encoding='utf8').write(b)
    m=sorted([(l[:14],'PC1 '+l) for l in a.splitlines() if l.startswith('[')]+[(l[:14],'PC2 '+l) for l in b.splitlines() if l.startswith('[')])
    open(os.path.join(d,'merged.log'),'w',encoding='utf8').write('\n'.join(x[1] for x in m))
    c=sh([sys.executable,os.path.join(here,'compare.py'),IP]).stdout; open(os.path.join(d,'compare.txt'),'w',encoding='utf8').write(c)
    print('logs in',d,'| pc1 %d lines, pc2 %d lines'%(a.count('\n'),b.count('\n'))); print(c[-900:])
{'start':start,'status':status,'collect':collect}[sys.argv[1] if len(sys.argv)>1 else 'status']()
