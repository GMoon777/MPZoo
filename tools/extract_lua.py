import sys, os, re, struct, ctypes, cobralua
dll=ctypes.CDLL(r"H:\SteamLibrary\steamapps\common\Planet Zoo 2\oo2core_9_win64.dll")
dec=dll.OodleLZ_Decompress; dec.restype=ctypes.c_longlong
dec.argtypes=[ctypes.c_char_p,ctypes.c_longlong,ctypes.c_char_p,ctypes.c_longlong,ctypes.c_int,ctypes.c_int,ctypes.c_int,ctypes.c_void_p,ctypes.c_longlong,ctypes.c_void_p,ctypes.c_void_p,ctypes.c_void_p,ctypes.c_longlong,ctypes.c_int]
def decompress(p):
    d=open(p,'rb').read(); tbl=d[:8*1024*1024]
    for m in re.finditer(rb'[\x8c\xcc][\x06\x0a\x0c]',d):
        off=m.start(); cs=len(d)-off; pat=struct.pack('<I',cs); i=tbl.find(pat)
        while i!=-1 and i<off:
            us=struct.unpack_from('<I',tbl,i+4)[0]
            if cs<us<cs*60:
                out=ctypes.create_string_buffer(us)
                if dec(d[off:],cs,out,us,1,0,0,None,0,None,None,None,0,3)==us: return out.raw
            i=tbl.find(pat,i+1)
    return None
src,outdir=sys.argv[1],sys.argv[2]
blob=decompress(src)
if blob is None: print('no stream',src); sys.exit()
ok=bad=0
for m in re.finditer(rb'\x1bLuaS\x02',blob):
    o=m.start()
    try: p,end=cobralua.parse(blob,o)
    except Exception as e: bad+=1; print('FAIL',hex(o),e); continue
    name=(p.source or 'nosrc_%x'%o).lstrip('@').replace('..\\','').replace('\\','/')
    path=os.path.join(outdir,name); os.makedirs(os.path.dirname(path),exist_ok=True)
    open(path+'c','wb').write(blob[o:end])
    out=[]; cobralua.dis(p,out); open(path+'.dis.txt','w',encoding='utf8').write('\n'.join(out)); ok+=1
print(src,'usize',len(blob),'lua ok',ok,'bad',bad)
