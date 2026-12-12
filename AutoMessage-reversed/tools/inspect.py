#!/usr/bin/env python3
"""自检：平台字段、构造函数、类列表、未定义符号。"""
import struct, sys

def parse(path):
    d = open(path, 'rb').read()
    ncmds = struct.unpack_from('<I', d, 16)[0]
    off = 32
    secs, platform, undef = [], None, []
    symtab = None
    for _ in range(ncmds):
        cmd, size = struct.unpack_from('<II', d, off)
        if cmd == 0x19:
            nsects = struct.unpack_from('<I', d, off + 64)[0]
            so = off + 72
            for _ in range(nsects):
                sn = d[so:so + 16].rstrip(b'\0').decode()
                addr, sz = struct.unpack_from('<QQ', d, so + 32)
                secs.append((sn, addr, sz))
                so += 80
        elif cmd == 0x32:
            platform = struct.unpack_from('<I', d, off + 8)[0]
        elif cmd == 0x2:
            symtab = struct.unpack_from('<IIII', d, off + 8)
        off += size

    if symtab:
        symoff, nsyms, stroff, strsize = symtab
        for i in range(nsyms):
            e = symoff + i * 16
            strx, ntype = struct.unpack_from('<IB', d, e)
            if ntype & 0x01 and ntype & 0x0e == 0:   # N_UNDF
                end = d.index(b'\0', stroff + strx)
                undef.append(d[stroff + strx:end].decode())
    return secs, platform, sorted(set(undef))

if __name__ == '__main__':
    secs, plat, undef = parse(sys.argv[1])
    want = {'__mod_init_func', '__objc_classlist', '__objc_selrefs', '__text'}
    have = {s[0] for s in secs}
    print('platform:', {1: 'macOS', 2: 'iOS'}.get(plat, plat))
    print('sections:', ', '.join(sorted(have & want)))
    init = [s for s in secs if s[0] == '__mod_init_func']
    print('constructors:', (init[0][2] // 8) if init else 0)
    cls = [s for s in secs if s[0] == '__objc_classlist']
    print('classes:', (cls[0][2] // 8) if cls else 0)
    print('undefined symbols:', len(undef))
    for u in undef[:40]:
        print('  ', u)
