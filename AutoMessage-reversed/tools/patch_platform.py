#!/usr/bin/env python3
"""把 arm64-macos 的 Mach-O 改成 iOS 平台（LC_BUILD_VERSION.platform = 2）。

zig 0.13 的 -target 不认识 aarch64-ios，但 arm64 Mach-O 结构通用，
只有 LC_BUILD_VERSION 里的 platform/minos 需要改；越狱机上加载不看平台字段，
但要过 TrollFools / ESign 的注入校验就得是 iOS。
"""
import struct, sys

IOS = 2
MINOS = 0x000B0000     # iOS 11.0

def patch(path):
    d = bytearray(open(path, 'rb').read())
    if d[:4] != b'\xcf\xfa\xed\xfe':
        sys.exit('不是 64 位 Mach-O')
    ncmds = struct.unpack_from('<I', d, 16)[0]
    off = 32
    hit = 0
    for _ in range(ncmds):
        cmd, size = struct.unpack_from('<II', d, off)
        if cmd == 0x32:          # LC_BUILD_VERSION
            struct.pack_into('<I', d, off + 8,  IOS)     # platform
            struct.pack_into('<I', d, off + 12, MINOS)   # minos
            struct.pack_into('<I', d, off + 16, MINOS)   # sdk
            hit += 1
        elif cmd == 0x25:        # LC_VERSION_MIN_MACOSX -> 删掉，避免双平台声明打架
            pass
        off += size
    if not hit:
        sys.exit('没有 LC_BUILD_VERSION，无法打补丁')
    open(path, 'wb').write(d)
    print(f'platform -> iOS (patched {hit} LC_BUILD_VERSION)')

if __name__ == '__main__':
    patch(sys.argv[1])
