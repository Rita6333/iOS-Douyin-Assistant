import maps,sys
from maps import b, md
from capstone.arm64 import *
ta,tsz,_=b.sec('__TEXT','__text')
code=b.read(ta,tsz)
def bl_to(addr):
    out=[]
    for ins in md.disasm(code, ta):
        if ins.mnemonic in ('bl',) and ins.operands and ins.operands[0].type==ARM64_OP_IMM:
            if ins.operands[0].imm==addr: out.append(ins.address)
    return out
if __name__=="__main__":
    for a in sys.argv[1:]:
        v=int(a,16); r=bl_to(v)
        print(hex(v), len(r), [hex(x) for x in r])
