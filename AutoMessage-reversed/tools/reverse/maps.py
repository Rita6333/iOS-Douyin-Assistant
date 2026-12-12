from macho import Bin
import fixups_map as fm
from capstone import *
from capstone.arm64 import *
import json, struct
b=Bin("AutoMessagePlugin.dylib")
md=Cs(CS_ARCH_ARM64, CS_MODE_ARM); md.detail=True

# --- imports via got
got_a, got_sz, _ = b.sec('__DATA_CONST','__got')
STUBS={}
a,sz,_=b.sec('__TEXT','__stubs')
for i in range(sz//12):
    addr=a+i*12
    page=disp=None
    for x in md.disasm(b.read(addr,12), addr):
        if x.mnemonic=='adrp': page=x.operands[1].imm
        elif x.mnemonic=='ldr' and x.operands[1].type==ARM64_OP_MEM: disp=x.operands[1].mem.disp
    slot=page+disp; idx=(slot-got_a)//8
    STUBS[addr]=fm.import_name(b.u64raw(got_a+idx*8)) or f"got{idx}"

# --- objc selref stubs
OBJC={}
a,sz,_=b.sec('__TEXT','__objc_stubs')
for i in range(sz//16):
    addr=a+i*16
    page=disp=None; ok=False
    for x in md.disasm(b.read(addr,16), addr):
        if x.mnemonic=='adrp' and x.operands[0].reg==ARM64_REG_X1: page=x.operands[1].imm
        elif x.mnemonic=='ldr' and x.operands[0].reg==ARM64_REG_X1 and x.operands[1].type==ARM64_OP_MEM:
            if page is not None:
                disp=x.operands[1].mem.disp; ok=True
    if ok and page is not None:
        sel_vm=(page+disp)&0xFFFFFFFFF
        selp=b.u64raw(sel_vm)&0xFFFFFFFFF
        OBJC[addr]=b.cstr(selp) if selp else None
    else:
        OBJC[addr]=None

# --- selrefs
SELREFS={}
a,sz,_=b.sec('__DATA','__objc_selrefs')
for i in range(sz//8):
    addr=a+i*8
    p=b.u64raw(addr)&0xFFFFFFFFF
    SELREFS[addr]=b.cstr(p) if p else None

# --- class names from objc_data
CLASSNAME={}
a,sz,_=b.sec('__DATA_CONST','__objc_classlist')
for i in range(sz//8):
    p=b.u64raw(a+i*8)&0xFFFFFFFFF
    if p:
        ro=b.u64(p+32)&~7
        nm=b.u64(ro+24)
        CLASSNAME[p]=b.cstr(nm) if nm else "?"

# --- method index by imp
CLASSES=json.load(open("classes.json"))
METH={}
for c in CLASSES:
    for m in c["methods"]:
        METH[int(m["imp"],16)]=(c["name"], m["sel"])

# --- classrefs
CLASSREFS={}
a,sz,_=b.sec('__DATA','__objc_classrefs')
for i in range(sz//8):
    addr=a+i*8
    raw=b.u64raw(addr)
    if raw>>63:
        CLASSREFS[addr]=fm.NAMES[raw & 0xFFFF]
    else:
        t=raw & 0xFFFFFFFFF
        CLASSREFS[addr]=CLASSNAME.get(t)

# --- cfstrings
CFSTR={}
a,sz,_=b.sec('__DATA_CONST','__cfstring')
for i in range(sz//32):
    addr=a+i*32
    flag=b.u64raw(addr+8)
    cp=b.u64raw(addr+16)&0xFFFFFFFFF
    length=b.u64raw(addr+24)
    ptr=cp
    if ptr and 0 < ptr < 0xc8000:
        ua,us_,uf = b.sec('__TEXT','__ustring')
        if ua <= ptr < ua+us_:
            raw=b.read(ptr, length*2)
            s=raw.decode('utf-16-le','replace')
        else:
            s=b.cstr(ptr)
        CFSTR[addr]=(s, length)

