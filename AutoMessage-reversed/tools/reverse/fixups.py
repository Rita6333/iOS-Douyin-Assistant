from macho import Bin
import struct
b=Bin("AutoMessagePlugin.dylib")
d=b.d
ncmds=struct.unpack_from('<I',d,16)[0]; off=32
dataoff=datasize=None
for _ in range(ncmds):
    cmd,size=struct.unpack_from('<II',d,off)
    if cmd==0x80000034:
        dataoff,datasize=struct.unpack_from('<II',d,off+8)
    off+=size
print("chained fixups", dataoff, datasize)
base=dataoff
ver,starts,imports,syms,icount,ifmt,smt=struct.unpack_from('<7I',d,base)
print(ver,starts,imports,syms,icount,ifmt,smt)
names=[]
for i in range(icount):
    if ifmt==1:
        v=struct.unpack_from('<I',d,base+imports+i*4)[0]
        lib=v&0xFF; weak=(v>>8)&1; noff=(v>>9)&0x7FFFFF
        nm=d[base+syms+noff:d.index(b'\0',base+syms+noff)].decode()
        names.append((lib,weak,nm))
    elif ifmt==3:
        v,add=struct.unpack_from('<QQ',d,base+imports+i*16)
        lib=v&0xFFFF; weak=(v>>16)&1; noff=(v>>32)&0xFFFFFFFF
        nm=d[base+syms+noff:d.index(b'\0',base+syms+noff)].decode()
        names.append((lib,weak,nm,add))
print("imports",len(names))
for i,nm in enumerate(names): print(i,nm)
