import maps, sys
from maps import b, md
from capstone.arm64 import *

def annot(ins, cur_adrp={}):
    txt = f"{ins.address:06x}  {ins.mnemonic:<8}{ins.op_str}"
    notes=[]
    for op in ins.operands:
        if op.type==ARM64_OP_IMM and ins.mnemonic in ('bl','b') :
            t=op.imm
            if t in maps.STUBS: notes.append("=> "+maps.STUBS[t])
            elif t in maps.OBJC: notes.append("=> msg "+str(maps.OBJC[t]))
            elif t in maps.METH: notes.append(f"=> -[{maps.METH[t][0]} {maps.METH[t][1]}]")
        if op.type==ARM64_OP_MEM:
            base=op.mem.base; disp=op.mem.disp
            if base==ARM64_REG_X0: key=None
    return txt, notes

def dis(start, end=None, n=None):
    ta,tsz,_=b.sec('__TEXT','__text')
    addr=start
    page=None
    regs={}
    out=[]
    count=0
    while True:
        if end and addr>=end: break
        if n and count>=n: break
        chunk=b.read(addr,4)
        if not chunk or len(chunk)<4: break
        for ins in md.disasm(chunk, addr):
            notes=[]
            if ins.mnemonic=='adrp':
                page=ins.operands[1].imm
                regs[ins.operands[0].reg]=page
            elif ins.mnemonic in ('ldr','add','ldur','str') and ins.operands:
                ops=ins.operands
                if len(ops)>1 and ops[1].type==ARM64_OP_MEM:
                    base=ops[1].mem.base; disp=ops[1].mem.disp
                    if base in regs:
                        vm=regs[base]+disp
                        if vm in maps.CFSTR: notes.append('"'+maps.CFSTR[vm][0][:70].replace('\n','\\n')+'"')
                        elif vm in maps.SELREFS: notes.append("sel:"+str(maps.SELREFS[vm]))
                        elif vm in maps.CLASSREFS: notes.append("cls:"+str(maps.CLASSREFS[vm]))
                        elif vm in maps.CLASSNAME: notes.append("class:"+maps.CLASSNAME[vm])
                        else:
                            # maybe pointer to something
                            pass
                        if ins.mnemonic in ('ldr','add') and ops[0].type==ARM64_OP_REG:
                            regs[ops[0].reg]=vm if ins.mnemonic=='add' else None
            if ins.mnemonic in ('bl','b') and ins.operands and ins.operands[0].type==ARM64_OP_IMM:
                t=ins.operands[0].imm
                if t in maps.STUBS: notes.append("=> "+maps.STUBS[t])
                elif t in maps.OBJC: notes.append("=> objc_msgSend "+str(maps.OBJC[t]))
                elif t in maps.METH: notes.append(f"=> -[{maps.METH[t][0]} {maps.METH[t][1]}]")
            s=f"{ins.address:06x}  {ins.mnemonic:<8}{ins.op_str}"
            if notes: s=s.ljust(52)+" ; "+" | ".join(notes)
            out.append(s)
            addr+=4; count+=1
        if not list(md.disasm(chunk, addr-4)): addr+=4; count+=1
    return "\n".join(out)

if __name__=="__main__":
    a=int(sys.argv[1],16)
    e=int(sys.argv[2],16) if len(sys.argv)>2 else None
    n=int(sys.argv[3]) if len(sys.argv)>3 else None
    print(dis(a,e,n))
