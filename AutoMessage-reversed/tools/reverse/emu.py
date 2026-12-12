import maps, json
from maps import b, md
from capstone.arm64 import *
ta,tsz,_=b.sec('__TEXT','__text')
INS=list(md.disasm(b.read(ta,tsz), ta))
CALLER_SAVED=[ARM64_REG_X0,ARM64_REG_X1,ARM64_REG_X2,ARM64_REG_X3,ARM64_REG_X4,ARM64_REG_X5,ARM64_REG_X6,ARM64_REG_X7,ARM64_REG_X8,ARM64_REG_X9,ARM64_REG_X10,ARM64_REG_X11,ARM64_REG_X12,ARM64_REG_X13,ARM64_REG_X14,ARM64_REG_X15,ARM64_REG_X16,ARM64_REG_X17,ARM64_REG_X18]

def cstr_at(vm):
    try:
        s=b.cstr(vm)
        return s if s and all(31<ord(ch)<127 or ord(ch)>127 for ch in s) else None
    except Exception: return None

regs={}
def clear(): 
    regs.clear()

def val(r):
    v=regs.get(r)
    return v[1] if v and v[0] in ('val',) else None

hooks=[]
classes_seen={}
for ins in INS:
    m=ins.mnemonic; ops=ins.operands
    if m=='adrp': regs[ops[0].reg]=('page', ops[1].imm)
    elif m=='add' and len(ops)==3 and ops[1].type==ARM64_OP_REG and ops[2].type==ARM64_OP_IMM:
        p=regs.get(ops[1].reg)
        if p: regs[ops[0].reg]=('val', p[1]+ops[2].imm)
        else: regs[ops[0].reg]=None
    elif m in ('ldr','ldur') and len(ops)==2 and ops[1].type==ARM64_OP_MEM:
        p=regs.get(ops[1].mem.base)
        if p and p[0]=='page': regs[ops[0].reg]=('val', p[1]+ops[1].mem.disp)
        else: regs[ops[0].reg]=None
    elif m=='mov' and len(ops)==2:
        if ops[1].type==ARM64_OP_REG: regs[ops[0].reg]=regs.get(ops[1].reg)
        elif ops[1].type==ARM64_OP_IMM: regs[ops[0].reg]=('imm', ops[1].imm)
        else: regs[ops[0].reg]=None
    elif m in ('bl','blr'):
        t=ops[0].imm if ops and ops[0].type==ARM64_OP_IMM else None
        fn=maps.STUBS.get(t) if t else None
        x0=val(ARM64_REG_X0); x1=val(ARM64_REG_X1); x2=val(ARM64_REG_X2); x3=val(ARM64_REG_X3)
        if fn=='_objc_getClass' and x0:
            nm=cstr_at(x0)
            for r in CALLER_SAVED: regs[r]=None
            regs[ARM64_REG_X0]=('class', nm)
            continue
        if fn=='_NSClassFromString' and x0:
            # x0 is NSString const
            cf=maps.CFSTR.get(x0)
            for r in CALLER_SAVED: regs[r]=None
            regs[ARM64_REG_X0]=('class', cf[0] if cf else None)
            continue
        # hook helper call?
        if x1 and x1 in maps.SELREFS and x2:
            hooks.append({"site":hex(ins.address),"call":hex(t) if t else None,
                          "class":regs.get(ARM64_REG_X0) and regs[ARM64_REG_X0][0]=='class' and regs[ARM64_REG_X0][1],
                          "sel":maps.SELREFS[x1],"repl":hex(x2),"orig":hex(x3) if x3 else None})
        for r in CALLER_SAVED: regs[r]=None
    elif m in ('ret',):
        clear()
    elif m=='b' and ops and ops[0].type==ARM64_OP_IMM:
        t=ops[0].imm
        # tail call to helper: record if pattern
        x1=val(ARM64_REG_X1); x2=val(ARM64_REG_X2)
        if x1 and x1 in maps.SELREFS and x2:
            c=regs.get(ARM64_REG_X0)
            hooks.append({"site":hex(ins.address),"call":hex(t),"class":c[1] if c and c[0]=='class' else None,
                          "sel":maps.SELREFS[x1],"repl":hex(x2),"orig":hex(val(ARM64_REG_X3)) if val(ARM64_REG_X3) else None})
        if maps.STUBS.get(t) is None and t not in maps.OBJC:
            pass
        else:
            for r in CALLER_SAVED: regs[r]=None
print(len(hooks))
for h in hooks: print(h["site"], h["class"], h["sel"], h["repl"])
json.dump(hooks, open("hooks.json","w"), indent=1)
