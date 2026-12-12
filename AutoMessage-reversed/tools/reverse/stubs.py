from macho import Bin
import fixups_map as fm
from capstone import *
from capstone.arm64 import *
b=Bin("AutoMessagePlugin.dylib")
md=Cs(CS_ARCH_ARM64, CS_MODE_ARM); md.detail=True
got_a, got_sz, _ = b.sec('__DATA_CONST','__got')

def func_imports():
    a,sz,f = b.sec('__TEXT','__stubs')
    out={}
    for i in range(sz//12):
        addr=a+i*12
        ins=list(md.disasm(b.read(addr,12), addr))
        page=None; disp=None
        for x in ins:
            if x.mnemonic=='adrp': page=x.operands[1].imm
            if x.mnemonic=='ldr' and len(x.operands)>1 and x.operands[1].type==ARM64_OP_MEM:
                disp=x.operands[1].mem.disp
        slot=page+disp
        idx=(slot-got_a)//8
        raw=b.u64raw(got_a+idx*8)
        out[addr]=fm.import_name(raw) or f"got{idx}"
    return out

def objc_stubs():
    a,sz,f = b.sec('__TEXT','__objc_stubs')
    out={}
    n=sz//16
    for i in range(n):
        addr=a+i*16
        ins=list(md.disasm(b.read(addr,16), addr))
        page=None; disp=None; selref=None
        for x in ins:
            if x.mnemonic=='adrp': page=x.operands[1].imm
            if x.mnemonic=='ldr' and x.operands[1].type==ARM64_OP_MEM:
                if x.operands[0].reg==ARM64_REG_X1: selpage=page; seld=disp=x.operands[1].mem.disp
        out[addr]=None
    return out

if __name__=="__main__":
    im=func_imports()
    print(len(im))
    for k,v in im.items(): print(hex(k), v)
