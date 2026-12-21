"""Minimal parser/disassembler for Frontier Cobra Lua 5.3 bytecode (format 2: int4, size_t4?, Integer8, Number float4)."""
import struct
OPN="MOVE LOADK LOADKX LOADBOOL LOADNIL GETUPVAL GETTABUP GETTABLE SETTABUP SETUPVAL SETTABLE NEWTABLE SELF ADD SUB MUL MOD POW DIV IDIV BAND BOR BXOR SHL SHR UNM BNOT NOT LEN CONCAT JMP EQ LT LE TEST TESTSET CALL TAILCALL RETURN FORLOOP FORPREP TFORCALL TFORLOOP SETLIST CLOSURE VARARG EXTRAARG".split()
class R:
    def __init__(s,d,o=0): s.d=d; s.o=o
    def u8(s): v=s.d[s.o]; s.o+=1; return v
    def i32(s): v=struct.unpack_from('<i',s.d,s.o)[0]; s.o+=4; return v
    def u32(s): v=struct.unpack_from('<I',s.d,s.o)[0]; s.o+=4; return v
    def i64(s): v=struct.unpack_from('<q',s.d,s.o)[0]; s.o+=8; return v
    def f32(s): v=struct.unpack_from('<f',s.d,s.o)[0]; s.o+=4; return v
    def st(s):
        n=s.u8()
        if n==0xFF: n=s.u32()
        if n==0: return None
        v=s.d[s.o:s.o+n-1]; s.o+=n-1; return v.decode('latin1')
class Proto: pass
def func(r):
    p=Proto(); p.source=r.st(); p.line=r.i32(); p.lastline=r.i32(); p.nparams=r.u8(); p.vararg=r.u8(); p.maxstack=r.u8()
    n=r.i32(); assert 0<=n<5_000_000,('code',n); p.code=list(struct.unpack_from('<%dI'%n,r.d,r.o)); r.o+=4*n
    n=r.i32(); assert 0<=n<5_000_000,('k',n); p.k=[]
    for _ in range(n):
        t=r.u8()
        if t==0: p.k.append(None)
        elif t==1: p.k.append(bool(r.u8()))
        elif t==3: p.k.append(r.f32())
        elif t==0x13: p.k.append(r.i64())
        elif t in (4,0x14): p.k.append(r.st())
        elif t==9: p.k.append(('vec2',r.f32(),r.f32()))
        elif t==0xA: p.k.append(('vec3',r.f32(),r.f32(),r.f32()))
        elif t==0xB: p.k.append(('vec4',r.f32(),r.f32(),r.f32(),r.f32()))
        else: raise ValueError('const type %#x at %#x'%(t,r.o))
    n=r.i32(); p.upv=[(r.u8(),r.u8()) for _ in range(n)]
    n=r.i32(); assert 0<=n<100000; p.protos=[func(r) for _ in range(n)]
    n=r.i32(); p.lineinfo=list(struct.unpack_from('<%di'%n,r.d,r.o)); r.o+=4*n
    n=r.i32(); p.locvars=[(r.st(),r.i32(),r.i32()) for _ in range(n)]
    n=r.i32(); p.upnames=[r.st() for _ in range(n)]
    return p
def parse(d,o=0):
    r=R(d,o)
    assert d[o:o+4]==b'\x1bLua'
    r.o=o+4; ver=r.u8(); fmt=r.u8(); r.o+=6
    sizes=d[r.o:r.o+4]; r.o+=4
    r.o+=8+4  # LUAC_INT (8) LUAC_NUM (float)
    nup=r.u8()
    p=func(r); return p,r.o
def kstr(v):
    return repr(v) if isinstance(v,str) else str(v)
def dis(p,out,name='main',depth=0):
    ind='  '*depth
    out.append('%sfunction <%s> lines %d-%d params=%d vararg=%d upvalues=%s locals=%s'%(ind,name,p.line,p.lastline,p.nparams,p.vararg,p.upnames,[l[0] for l in p.locvars]))
    def RK(x): return ('K(%s)'%kstr(p.k[x-256])) if x>=256 else 'R%d'%x
    for pc,i in enumerate(p.code):
        op=i&0x3f; a=(i>>6)&0xff; c=(i>>14)&0x1ff; b=(i>>23)&0x1ff; bx=i>>14; sbx=bx-131071
        n=OPN[op] if op<len(OPN) else 'OP%d'%op
        ln=p.lineinfo[pc] if pc<len(p.lineinfo) else 0
        if n=='LOADK': t='R%d = %s'%(a,kstr(p.k[bx]))
        elif n=='GETTABUP': t='R%d = %s[%s]'%(a,p.upnames[b] if b<len(p.upnames) else 'U%d'%b,RK(c))
        elif n=='SETTABUP': t='%s[%s] = %s'%(p.upnames[a] if a<len(p.upnames) else 'U%d'%a,RK(b),RK(c))
        elif n=='GETTABLE': t='R%d = R%d[%s]'%(a,b,RK(c))
        elif n=='SETTABLE': t='R%d[%s] = %s'%(a,RK(b),RK(c))
        elif n=='SELF': t='R%d = R%d:%s'%(a,b,RK(c))
        elif n=='GETUPVAL': t='R%d = upv %s'%(a,p.upnames[b] if b<len(p.upnames) else b)
        elif n=='SETUPVAL': t='upv %s = R%d'%(p.upnames[b] if b<len(p.upnames) else b,a)
        elif n in('CALL','TAILCALL'): t='R%d(args=%d) -> %d'%(a,b-1,c-1)
        elif n=='CLOSURE': t='R%d = closure #%d'%(a,bx)
        elif n in('JMP','FORLOOP','FORPREP','TFORLOOP'): t='A=%d -> pc %d'%(a,pc+1+sbx)
        elif n in('EQ','LT','LE'): t='if (%s %s %s) ~= %d skip'%(RK(b),n,RK(c),a)
        elif n in('ADD','SUB','MUL','DIV','MOD','POW','IDIV','BAND','BOR','BXOR','SHL','SHR'): t='R%d = %s %s %s'%(a,RK(b),n,RK(c))
        else: t='A=%d B=%d C=%d'%(a,b,c)
        out.append('%s  [%d] L%d %-9s %s'%(ind,pc,ln,n,t))
    for j,q in enumerate(p.protos): dis(q,out,'%s.%d'%(name,j),depth+1)
