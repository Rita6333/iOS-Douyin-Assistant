import struct, sys

PLATFORM_IOS = 2

def patch(path, minos=(15, 0, 0), sdk=(15, 0, 0)):
    d = bytearray(open(path, 'rb').read())
    # thin arm64 Mach-O only
    ncmds = struct.unpack_from('<I', d, 16)[0]
    off = 32
    patched = 0
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from('<II', d, off)
        if cmd == 0x32:  # LC_BUILD_VERSION
            platform, minos_v, sdk_v = struct.unpack_from('<III', d, off + 8)
            struct.pack_into('<I', d, off + 8, PLATFORM_IOS)
            m = (minos[0] << 16) | (minos[1] << 8) | minos[2]
            s = (sdk[0] << 16) | (sdk[1] << 8) | sdk[2]
            struct.pack_into('<II', d, off + 12, m, s)
            patched += 1
            print('LC_BUILD_VERSION at 0x%x: platform %d -> %d, minos %d.%d, sdk %d.%d'
                  % (off, platform, PLATFORM_IOS, minos[0], minos[1], sdk[0], sdk[1]))
        off += cmdsize
    if not patched:
        print('no LC_BUILD_VERSION found (already iOS?)')
    open(path, 'wb').write(d)

if __name__ == '__main__':
    patch(sys.argv[1])
