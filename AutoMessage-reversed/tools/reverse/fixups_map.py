from macho import Bin
import struct
b=Bin("AutoMessagePlugin.dylib")
d=b.d
ncmds=struct.unpack_from('<I',d,16)[0]; off=32; dataoff=None
for _ in range(ncmds):
    cmd,size=struct.unpack_from('<II',d,off)
    if cmd==0x80000034: dataoff,datasize=struct.unpack_from('<II',d,off+8)
    off+=size
base=dataoff
ver,starts,imports,syms,icount,ifmt,smt=struct.unpack_from('<7I',d,base)
NAMES=[]
for i in range(icount):
    v=struct.unpack_from('<I',d,base+imports+i*4)[0]
    lib=v&0xFF; weak=(v>>8)&1; noff=(v>>9)&0x7FFFFF
    nm=d[base+syms+noff:d.index(b'\0',base+syms+noff)].decode()
    NAMES.append(nm)
def import_name(raw):
    if raw>>63:  # bind
        ordv = raw & 0xFFFF
        return NAMES[ordv] if ordv < len(NAMES) else None
    return None
