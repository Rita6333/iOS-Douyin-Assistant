import maps, json, csv
from maps import b, md
from capstone.arm64 import *
hooks=json.load(open("hooks.json"))
# drop helper-internal class_addMethod sites
addm=set()
ta,tsz,_=b.sec('__TEXT','__text')
for ins in md.disasm(b.read(ta,tsz), ta):
    if ins.mnemonic=='bl' and ins.operands and maps.STUBS.get(ins.operands[0].imm)=='_class_addMethod':
        addm.add(ins.address)
real=[h for h in hooks if int(h["site"],16) not in addm and h["class"]]
seen=set(); out=[]
for h in real:
    k=(h["class"],h["sel"],h["repl"])
    if k in seen: continue
    seen.add(k); out.append(h)
print("raw",len(hooks),"real",len(real),"unique",len(out))
names={}
for h in out:
    r=int(h["repl"],16)
    mn=maps.METH.get(r)
    h["repl_sel"]=mn[1] if mn else None
    print(str(h["class"])[:58].ljust(60), str(h["sel"])[:58].ljust(60), h["repl"])
json.dump(out, open("hooks_final.json","w"), indent=1)
with open("hooks.csv","w",newline='') as f:
    w=csv.writer(f); w.writerow(["class","selector","replacement_imp","hook_site"])
    for h in out: w.writerow([h["class"],h["sel"],h["repl"],h["site"]])
