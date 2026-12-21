"""Send a Lua chunk to a running game and print what it logs.
  python repl.py "<lua>"|file.lua [wait]            -> this PC, through dev\\cmd.lua (file)
  python repl.py @host "<lua>"|file.lua [wait]      -> another PC, through the mod's network console (port 47801)"""
import sys, time, os, socket, struct
d=os.path.join(os.path.dirname(os.path.abspath(__file__)),'dev')
args=sys.argv[1:]; host=None
if args and args[0].startswith('@'): host=args.pop(0)[1:]
if not host and os.environ.get('MPZ_PC1'): host=os.environ['MPZ_PC1']   # this PC through the network console too (release layout: no dev\cmd.lua)
code=open(args[0],encoding='utf8').read() if os.path.isfile(args[0]) else args[0]
wait=float(args[1]) if len(args)>1 else 8
if host:
    tok=open(os.path.join(d,'token.txt')).read().strip()
    s=socket.create_connection((host,47801),timeout=5); b=(tok+'\n'+code).encode('utf8'); s.sendall(struct.pack('<I',len(b))+b)
    s.settimeout(0.25); t=time.time(); data=b''; seen=None
    while time.time()-t<wait:
        try:
            c=s.recv(65536)
            if not c: break
            data+=c
        except socket.timeout: pass
        if b'cmd.lua' in data and seen is None: seen=time.time()
        if seen and time.time()-seen>0.4: break
    s.close(); print(data.decode('utf8','replace'),end='')
    if seen is None: print('(no reply)')
    sys.exit()
out=os.path.join(d,'out.log'); start=os.path.getsize(out) if os.path.exists(out) else 0
tmp=os.path.join(d,'cmd.tmp'); open(tmp,'w',encoding='utf8').write(code); os.replace(tmp,os.path.join(d,'cmd.lua'))
t=time.time(); seen=False
while time.time()-t<wait:
    time.sleep(0.25)
    if os.path.getsize(out)>start:
        data=open(out,'rb').read()[start:].decode('utf8','replace')
        if 'cmd.lua' in data: seen=True; break
print(open(out,'rb').read()[start:].decode('utf8','replace') if os.path.exists(out) else '', end='')
if not seen: print('(no reply)')
