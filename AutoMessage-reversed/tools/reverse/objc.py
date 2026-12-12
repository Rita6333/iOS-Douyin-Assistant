from macho import Bin
import struct, json, sys

b = Bin("AutoMessagePlugin.dylib")

def sel_ref_decode(vm_field_addr, off):
    return (vm_field_addr + off) & 0xFFFFFFFFF

class Meta:
    def __init__(self):
        self.classes=[]
        a,s,f = b.sec('__DATA_CONST','__objc_classlist')
        self.parse_classes(a, s)

    def parse_classes(self, a, s):
        n = s//8
        for i in range(n):
            p = b.u64(a+i*8)
            if not p: continue
            data = b.u64(p+32)
            ro = data & ~7
            flags=b.u32(ro); iss=b.u32(ro+8)
            namep=b.u64(ro+24)
            bases=b.u64(ro+32)
            cname = b.cstr(namep) if namep else "?"
            info = {"addr":hex(p),"data":hex(data),"name":cname,"flags":hex(flags),"instance_size":iss}
            # superclass name
            sup = b.u64(p+8)
            if sup:
                sdata = b.u64(sup+32) & ~7
                sp=b.u64(sdata+24)
                info["super"]=b.cstr(sp) if sp else "?"
            # protocols
            info["methods"]=self.parse_methods(bases) if bases else []
            # ivars
            ivars = b.u64(ro+40)
            info["ivars"]=[]
            if ivars:
                cnt = b.u32(ivars+4); entsz=b.u32(ivars)&0xFFFF
                for k in range(cnt):
                    e = ivars+8+k*entsz
                    try:
                        offp = b.u64(e); nm=b.u64(e+8); tp=b.u64(e+16)
                        if offp>>0 and (offp & 0xFFFFFFFFF) < 0x100000:
                            info["ivars"].append({"name":b.cstr(nm),"type":b.cstr(tp),"off":hex(offp & 0xFFFFFFFFF)})
                    except Exception: pass
            self.classes.append(info)

    def parse_methods(self, ml):
        ent = b.u32(ml); cnt = b.u32(ml+4)
        relative = bool(ent & 0x80000000)
        size = ent & 0xFFFF
        out=[]
        for i in range(cnt):
            e = ml+8+i*size
            if relative:
                no,to,io = struct.unpack('<iii', b.read(e,12))
                sel_vm = (e+0+no) & 0xFFFFFFFFF
                tp_vm = (e+4+to) & 0xFFFFFFFFF
                imp = (e+8+io) & 0xFFFFFFFFF
                selp = b.u64(sel_vm & ~0) if True else 0
                # sel ref slot contains selref pointer
                selp = b.u64raw(sel_vm) & 0xFFFFFFFFF
                sel = b.cstr(selp) if selp else "?"
                types = b.cstr(tp_vm) if tp_vm else ""
            else:
                selp = b.u64(e); tp_vm=b.u64(e+8); imp=b.u64(e+16)
                sel = b.cstr(selp) if selp else "?"
                types = b.cstr(tp_vm) if tp_vm else ""
            out.append({"sel":sel,"types":types,"imp":hex(imp),"imp_raw":imp})
        return out

m = Meta()
print("classes", len(m.classes))
tot=0
for c in m.classes:
    tot += len(c["methods"])
print("methods", tot)
for c in m.classes[:8]:
    print(c["name"], c.get("super"), len(c["methods"]), c["ivars"][:3])
    for mm in c["methods"][:4]: print("   ", mm["sel"], mm["imp"], mm["types"])
json.dump(m.classes, open("classes.json","w"), indent=1)
