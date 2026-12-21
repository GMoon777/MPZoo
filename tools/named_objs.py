# List named kernel objects in this session's BaseNamedObjects (read-only), to spot a single-instance mutex.
import ctypes, sys
from ctypes import wintypes as w
ntdll=ctypes.WinDLL('ntdll'); k32=ctypes.WinDLL('kernel32')
class US(ctypes.Structure): _fields_=[('Length',w.USHORT),('MaximumLength',w.USHORT),('Buffer',ctypes.c_wchar_p)]
class OA(ctypes.Structure): _fields_=[('Length',w.ULONG),('RootDirectory',w.HANDLE),('ObjectName',ctypes.POINTER(US)),('Attributes',w.ULONG),('SD',ctypes.c_void_p),('SQOS',ctypes.c_void_p)]
class ODI(ctypes.Structure): _fields_=[('Name',US),('TypeName',US)]
sid=w.DWORD(); k32.ProcessIdToSessionId(k32.GetCurrentProcessId(),ctypes.byref(sid))
def listdir(path):
    name=US(len(path)*2,len(path)*2+2,path); oa=OA(ctypes.sizeof(OA),None,ctypes.pointer(name),0x40,None,None)
    h=w.HANDLE(); st=ntdll.NtOpenDirectoryObject(ctypes.byref(h),0x0001,ctypes.byref(oa))
    if st: print('open fail',path,hex(st&0xffffffff)); return []
    out=[]; ctx=w.ULONG(0); buf=ctypes.create_string_buffer(1<<16); rl=w.ULONG()
    while True:
        st=ntdll.NtQueryDirectoryObject(h,buf,len(buf),True,False,ctypes.byref(ctx),ctypes.byref(rl))
        if st: break
        e=ctypes.cast(buf,ctypes.POINTER(ODI)).contents
        out.append((e.TypeName.Buffer,e.Name.Buffer))
    return out
res=set()
for p in (r'\Sessions\%d\BaseNamedObjects'%sid.value, r'\BaseNamedObjects'):
    for t,n in listdir(p): res.add((p,t,n))
for x in sorted(res): print('|'.join(x))
