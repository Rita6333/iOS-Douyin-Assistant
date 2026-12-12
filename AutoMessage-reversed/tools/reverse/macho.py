import struct, sys
class Bin:
    def __init__(self, path):
        self.d = open(path,'rb').read()
        self.segs=[]
        # parse load commands
        ncmds = struct.unpack_from('<I', self.d, 16)[0]
        off = 32
        for _ in range(ncmds):
            cmd, size = struct.unpack_from('<II', self.d, off)
            if cmd == 0x19: # LC_SEGMENT_64
                name = self.d[off+8:off+24].rstrip(b'\0').decode()
                vm, vs, fo, fs = struct.unpack_from('<QQQQ', self.d, off+24)
                nsects = struct.unpack_from('<I', self.d, off+64)[0]
                secs=[]
                so = off+72
                for i in range(nsects):
                    sn = self.d[so:so+16].rstrip(b'\0').decode()
                    sg = self.d[so+16:so+32].rstrip(b'\0').decode()
                    addr, size_ = struct.unpack_from('<QQ', self.d, so+32)
                    foff = struct.unpack_from('<I', self.d, so+48)[0]
                    secs.append((sg,sn,addr,size_,foff))
                    so += 80
                self.segs.append((name,vm,vs,fo,fs,secs))
            elif cmd == 0x2 or cmd == 0x1f7: # LC_SYMTAB / LC_DYLD_INFO
                pass
            off += size
        self.secmap = {}
        for name,vm,vs,fo,fs,secs in self.segs:
            for sg,sn,addr,size_,foff in secs:
                self.secmap[(sg,sn)] = (addr,size_,foff)
    def read(self, vm, n):
        for name,vms,vs,fo,fs,secs in self.segs:
            if vms <= vm < vms+vs:
                return self.d[fo + (vm-vms): fo + (vm-vms) + n]
        return None
    def u64raw(self, vm): return struct.unpack('<Q', self.read(vm,8))[0]
    def u64(self, vm):
        v = self.u64raw(vm)
        if v == 0: return 0
        # decode chained fixup pointer
        if v >> 63:  # bind
            return None
        t = v & 0xFFFFFFFFF
        return t
    def u32(self, vm): return struct.unpack('<I', self.read(vm,4))[0]
    def u16(self, vm): return struct.unpack('<H', self.read(vm,2))[0]
    def i32(self, vm): return struct.unpack('<i', self.read(vm,4))[0]
    def cstr(self, vm):
        out=b''
        while True:
            ch = self.read(vm+len(out),1)
            if not ch or ch==b'\0': break
            out+=ch
        return out.decode('utf-8','replace')
    def sec(self, sg, sn): return self.secmap[(sg,sn)]
    def within(self, vm, sg, sn):
        a,s,f = self.sec(sg,sn)
        return a <= vm < a+s
