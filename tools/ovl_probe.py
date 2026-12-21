import struct, sys, ctypes, re
p=sys.argv[1]
d=open(p,'rb').read()
(fres,vf,ver,bs,sb,uv,z,len_names,z2,num_aux,num_inc,num_mimes,num_files,num_files2,num_deps,num_arch,num_pg,num_pools,num_datas,num_bufs,num_sf,z3,z4,z5,len_an,nf3,len_tn,num_trip)=struct.unpack_from('<4sBBBBIIIIIHHIIIIIIIIIIIIIIII',d,0)
print(dict(ver=ver,uv=uv,len_names=len_names,num_aux=num_aux,num_inc=num_inc,num_mimes=num_mimes,num_files=num_files,num_deps=num_deps,num_arch=num_arch,num_pools=num_pools,num_datas=num_datas,num_bufs=num_bufs,len_an=len_an,len_tn=len_tn,num_trip=num_trip))
names=d[0x90:0x90+len_names]
nl=names.split(b'\0')
print('names sample:',[n.decode('latin1') for n in nl[:40]])
print('lua-ish names:',len([n for n in nl if b'.' in n]), [n.decode() for n in nl if n.startswith(b':')][:100])
print('filesize',len(d),'names end',hex(0x90+len_names))
# find oodle-like stream: look for candidates of (compressed_size, uncompressed_size) near end of tables
dll=ctypes.CDLL(r"H:\SteamLibrary\steamapps\common\Planet Zoo 2\oo2core_9_win64.dll")
dec=dll.OodleLZ_Decompress; dec.restype=ctypes.c_longlong
dec.argtypes=[ctypes.c_char_p,ctypes.c_longlong,ctypes.c_char_p,ctypes.c_longlong,ctypes.c_int,ctypes.c_int,ctypes.c_int,ctypes.c_void_p,ctypes.c_longlong,ctypes.c_void_p,ctypes.c_void_p,ctypes.c_void_p,ctypes.c_longlong,ctypes.c_int]
# brute: for each offset where byte0 in (0x8c,0xcc) and byte1 in (6,0xa,0xc) try; need sizes: scan header region for uint32 pairs (csize, usize) where offset+csize==len(d)
tbl=d[:min(len(d),4*1024*1024)]
found=False
for off in [m.start() for m in re.finditer(rb'[\x8c\xcc][\x06\x0a\x0c]',d)][:20000]:
    cs=len(d)-off
    pat=struct.pack('<I',cs)
    i=tbl.find(pat)
    while i!=-1 and i<off:
        us=struct.unpack_from('<I',tbl,i+4)[0]
        if cs<us<cs*40:
            out=ctypes.create_string_buffer(us)
            r=dec(d[off:],cs,out,us,1,0,0,None,0,None,None,None,0,3)
            if r==us:
                print('DECOMPRESSED: off',hex(off),'csize',cs,'usize',us,'entry at',hex(i))
                open(sys.argv[2],'wb').write(out.raw); found=True; break
        i=tbl.find(pat,i+1)
    if found: break
print('found',found)
