import struct, sys, math, collections
p = sys.argv[1]
f = open(p,'rb')
d = f.read(0x2000)
pe = struct.unpack_from('<I', d, 0x3c)[0]
nsec = struct.unpack_from('<H', d, pe+6)[0]
ts = struct.unpack_from('<I', d, pe+8)[0]
optsz = struct.unpack_from('<H', d, pe+20)[0]
opt = pe+24
magic = struct.unpack_from('<H', d, opt)[0]
ep = struct.unpack_from('<I', d, opt+16)[0]
base = struct.unpack_from('<Q', d, opt+24)[0]
print('timestamp',ts,'magic',hex(magic),'EP rva',hex(ep),'imagebase',hex(base), 'nsec', nsec)
dd = opt+112
dirs = [struct.unpack_from('<II', d, dd+i*8) for i in range(16)]
names=['export','import','rsrc','exception','security','reloc','debug','arch','gp','tls','loadcfg','boundimp','iat','delayimp','clr','res']
for n,(rva,sz) in zip(names,dirs): print('  dir',n,hex(rva),hex(sz))
secs=[]
so = opt+optsz
for i in range(nsec):
    name, vs, va, rs, ro = struct.unpack_from('<8sIIII', d, so+i*40)
    ch = struct.unpack_from('<I', d, so+i*40+36)[0]
    secs.append((name, vs, va, rs, ro, ch))
def ent(off, size, n=1<<20):
    if size==0: return 0
    f.seek(off + max(0,(size-n)//2)); b=f.read(min(n,size))
    c=collections.Counter(b); t=len(b)
    return -sum(v/t*math.log2(v/t) for v in c.values())
for name, vs, va, rs, ro, ch in secs:
    fl=''.join(x for x,m in (('R',0x40000000),('W',0x80000000),('X',0x20000000),('code',0x20),('idata',0x40),('udata',0x80)) if ch&m)
    print(repr(name), 'va',hex(va),'vsize',hex(vs),'raw',hex(ro),'rawsize',hex(rs),fl,'entropy(mid 1MB)=%.2f'%ent(ro,rs))
def rva2off(rva):
    for name, vs, va, rs, ro, ch in secs:
        if va<=rva<va+max(vs,rs): return ro+rva-va
    return None
# exports
erva,esz=dirs[0]
if erva:
    o=rva2off(erva); f.seek(o); e=f.read(40)
    nfun,nname=struct.unpack_from('<II',e,20); afun,aname,aord=struct.unpack_from('<III',e,28)
    print('exports: nfun',nfun,'nname',nname)
    f.seek(rva2off(aname)); nr=struct.unpack('<%dI'%nname,f.read(4*nname))
    out=[]
    for r in nr:
        f.seek(rva2off(r)); s=f.read(200).split(b'\0')[0].decode('latin1'); out.append(s)
    open(sys.argv[2],'w').write('\n'.join(out))
    print('first exports:',out[:15]); print('lua-ish:',[x for x in out if 'lua' in x.lower()][:20])
# imports
irva,isz=dirs[1]
if irva:
    o=rva2off(irva); i=0; dl=[]
    while True:
        f.seek(o+i*20); e=f.read(20); ilt,_,_,nm,iat=struct.unpack('<IIIII',e)
        if nm==0: break
        oo=rva2off(nm)
        if oo is None: dl.append('?%x'%nm); i+=1; continue
        f.seek(oo); dl.append(f.read(100).split(b'\0')[0].decode('latin1')); i+=1
        if i>300: break
    print('imports dlls:',dl)
