#!/usr/bin/env python3
"""Verify the original runtime's ABI and its presence beside the host plugin."""
import argparse
import hashlib
import io
import json
from pathlib import Path
import plistlib
import re
import struct
import tarfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = json.loads((ROOT / 'vendor/DySkin/manifest.json').read_text(encoding='utf-8'))
RUNTIME = ROOT / 'layout/Library/MobileSubstrate/DynamicLibraries/Douyin-Assistant' / MANIFEST['filename']
DYINS_SOURCE = ROOT / 'DYins-reversed/prebuilt/DYins.dylib'
DYINS_SOURCE_SHA256 = '13fbd7df0a6843cd692041082be9531db10fd691a6c7d14a3dc82e50cf0d5c83'
DYINS_PAYLOAD_SHA256 = 'bff3e9ec188234c49932bf80a8b51835025f502ffa2f6ca173666cde68b2fe74'
DYINS_SIGNATURE_OFFSET = 0x125d0
PACKAGE_DIRECTORY = None
PACKAGE_VERSION = None
PACKAGE_ARCHITECTURES = {'arm-rootful': 'iphoneos-arm', 'arm64-rootless': 'iphoneos-arm64',
                         'arm64e-roothide': 'iphoneos-arm64e'}


class MachO:
    def __init__(self, data):
        self.data = data
        if self.u32(0) != 0xfeedfacf:
            raise ValueError('Expected a little endian 64 bit Mach-O')
        self.segments, self.sections, self.dependencies = [], {}, []
        self.platform, self.minimum = None, None
        offset = 32
        for _ in range(self.u32(16)):
            command, size = struct.unpack_from('<II', data, offset)
            if command == 0x19:
                address, _, file_offset, file_size = struct.unpack_from('<QQQQ', data, offset + 24)
                self.segments.append((address, file_offset, file_size))
                for index in range(self.u32(offset + 64)):
                    section = offset + 72 + index * 80
                    name = data[section:section + 16].rstrip(b'\0').decode()
                    va, length = struct.unpack_from('<QQ', data, section + 32)
                    self.sections[name] = (va, length, self.u32(section + 48))
            elif command in (0xc, 0x80000018, 0x8000001f):
                start = offset + self.u32(offset + 8)
                self.dependencies.append(data[start:data.index(b'\0', start)].decode())
            elif command == 0x32:
                self.platform, self.minimum = struct.unpack_from('<II', data, offset + 8)
            offset += size

    def u32(self, offset):
        return struct.unpack_from('<I', self.data, offset)[0]

    def commands(self):
        offset, end = 32, 32 + self.u32(20)
        for _ in range(self.u32(16)):
            command, size = struct.unpack_from('<II', self.data, offset)
            if size < 8 or size % 8 or offset + size > end:
                raise ValueError('Invalid Mach-O load command')
            yield command, offset
            offset += size
        if offset != end:
            raise ValueError('Invalid Mach-O load command size')

    def offset(self, address):
        for va, file_offset, file_size in self.segments:
            if va <= address < va + file_size:
                return file_offset + address - va
        raise ValueError(f'Unmapped virtual address {address:#x}')

    def pointer(self, address):
        value = struct.unpack_from('<Q', self.data, self.offset(address))[0]
        return value if value >> 63 else value & 0xfffffffff

    def string(self, address):
        offset = self.offset(address)
        return self.data[offset:self.data.index(b'\0', offset)].decode()

    def methods(self, address):
        if not address:
            return {}
        flags, count = struct.unpack_from('<II', self.data, self.offset(address))
        result = {}
        for index in range(count):
            entry = address + 8 + index * (flags & 0xffff)
            if flags & 0x80000000:
                name, types, _ = struct.unpack_from('<iii', self.data, self.offset(entry))
                selector = entry + name
                if not flags & 0x40000000:
                    selector = self.pointer(selector)
                result[self.string(selector)] = self.string(entry + 4 + types)
            else:
                result[self.string(self.pointer(entry))] = self.string(self.pointer(entry + 8))
        return result

    def class_info(self, address):
        ro = self.pointer(address + 32) & ~7
        return self.string(self.pointer(ro + 24)), self.methods(self.pointer(ro + 32))

    def classes(self):
        address, size, _ = self.sections['__objc_classlist']
        result = {}
        for index in range(size // 8):
            cls = self.pointer(address + index * 8)
            name, instance = self.class_info(cls)
            _, meta = self.class_info(self.pointer(cls))
            result[name] = {'instance': instance, 'class': meta}
        return result


def deb_data(archive, member='data.tar'):
    """Read a tar member of a Debian ar archive without executing its scripts."""
    blob = archive.read_bytes()
    if blob[:8] != b'!<arch>\n':
        raise ValueError(f'{archive.name} is not a Debian ar archive')
    offset = 8
    while offset + 60 <= len(blob):
        header = blob[offset:offset + 60]
        name = header[:16].decode().strip().rstrip('/')
        size = int(header[48:58])
        start = offset + 60
        if name.startswith(member):
            return tarfile.open(fileobj=io.BytesIO(blob[start:start + size]), mode='r:*')
        offset = start + size + size % 2
    raise ValueError(f'{archive.name} has no {member} archive')


def verify_dyins(data, signed=True):
    image = MachO(data)
    if (image.u32(4), image.u32(8), image.u32(12), image.platform, image.minimum) != (0x100000c, 0, 6, 2, 15 << 16):
        raise ValueError('Unexpected DYins Mach-O platform or architecture')
    signature = linkedit = None
    for command, offset in image.commands():
        if command == 0x1d:
            if signature is not None:
                raise ValueError('Duplicate DYins signature command')
            signature = offset
        if command == 0x19 and data[offset + 8:offset + 24].rstrip(b'\0') == b'__LINKEDIT':
            if linkedit is not None:
                raise ValueError('Duplicate DYins __LINKEDIT segment')
            linkedit = offset
    if signature is None or linkedit is None:
        raise ValueError('Missing DYins signature command or __LINKEDIT')
    start, size = struct.unpack_from('<II', data, signature + 8)
    vm_size, file_offset, file_size = struct.unpack_from('<QQQ', data, linkedit + 32)
    if start != DYINS_SIGNATURE_OFFSET or start + size != len(data) or not size or \
            not file_offset < start or file_size != len(data) - file_offset or not file_size <= vm_size <= 2 * 1024 * 1024:
        raise ValueError('Unexpected DYins terminal signature extent')
    payload = bytearray(data[:start])
    struct.pack_into('<Q', payload, linkedit + 32, 0)
    struct.pack_into('<Q', payload, linkedit + 48, 0)
    struct.pack_into('<I', payload, signature + 12, 0)
    if hashlib.sha256(payload).hexdigest() != DYINS_PAYLOAD_SHA256:
        raise ValueError('DYins immutable payload differs from recovered source image')
    if not signed:
        return
    blob = data[start:]
    magic, length, count = struct.unpack_from('>III', blob)
    if magic != 0xfade0cc0 or not 12 + count * 8 <= length <= len(blob):
        raise ValueError('Invalid DYins signing superblob')
    valid = False
    for index in range(count):
        slot, directory = struct.unpack_from('>II', blob, 12 + index * 8)
        if slot != 0 and not 0x1000 <= slot < 0x1005:
            continue
        if directory + 44 > length:
            raise ValueError('Truncated DYins CodeDirectory')
        magic, size, _, _, hashes, _, _, pages, limit = struct.unpack_from('>9I', blob, directory)
        hash_size, hash_type, _, page_shift = struct.unpack_from('>4B', blob, directory + 36)
        algorithm = {1: hashlib.sha1, 2: hashlib.sha256, 3: hashlib.sha256, 4: hashlib.sha384}.get(hash_type)
        if magic != 0xfade0c02 or not algorithm or not 12 <= page_shift <= 16 or limit != start or \
                not 44 <= hashes <= size or not 0 < hash_size <= algorithm().digest_size or directory + size > length:
            raise ValueError('Unsupported DYins CodeDirectory')
        page_size = 1 << page_shift
        if pages != (start + page_size - 1) // page_size or hashes + pages * hash_size > size:
            raise ValueError('Invalid DYins signing page metadata')
        for page in range(pages):
            expected = algorithm(data[page * page_size:min((page + 1) * page_size, start)]).digest()[:hash_size]
            position = directory + hashes + page * hash_size
            if expected != blob[position:position + hash_size]:
                raise ValueError(f'DYins CodeDirectory page {page} hash mismatch')
        valid = True
    if not valid:
        raise ValueError('DYins has no verifiable CodeDirectory')


class RuntimeContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.data = RUNTIME.read_bytes()
        cls.image = MachO(cls.data)
        cls.classes = cls.image.classes()

    def test_original_binary_is_unmodified(self):
        self.assertEqual(len(self.data), MANIFEST['size'])
        self.assertEqual(hashlib.sha256(self.data).hexdigest(), MANIFEST['sha256'])
        self.assertEqual(self.image.u32(4), 0x100000c)  # arm64, also usable on arm64e devices
        self.assertEqual(self.image.u32(12), 6)  # MH_DYLIB
        self.assertEqual((self.image.platform, self.image.minimum), (2, 14 << 16))

    def test_actual_constructors_and_system_dependencies(self):
        _, size, offset = self.image.sections['__init_offsets']
        self.assertEqual(struct.unpack_from('<' + 'I' * (size // 4), self.data, offset),
                         (0x1ebd4, 0x28414, 0x2a19c))
        self.assertTrue(self.image.dependencies)
        for dependency in self.image.dependencies:
            self.assertTrue(dependency.startswith(('/System/Library/', '/usr/lib/')), dependency)

    def test_config_bridge_uses_real_typed_methods(self):
        config = self.classes['_C7d3b1001']
        self.assertEqual(config['class']['shared'], '@16@0:8')
        for setter in ('setEnabled:', 'setProfileGlassEnabled:', 'setInAppBannerGlassEnabled:',
                       'setChatGlassEnabled:', 'setChatMessageStyleEnabled:', 'setHomeRailAutoCollapse:',
                       'setHomeRailGlassEnabled:', 'setHomeGlassEnabled:', 'setHomeDockEnabled:',
                       'setFloatingTabBarEnabled:'):
            self.assertEqual(config['instance'][setter], 'v20@0:8B16')
        self.assertEqual(config['instance']['setProfileMode:'], 'v24@0:8q16')
        self.assertEqual(config['instance']['userDetailStyle'], 'q16@0:8')
        for getter in ('enabled', 'profileGlassEnabled', 'chatGlassEnabled', 'chatMessageStyleEnabled'):
            self.assertEqual(config['instance'][getter], 'B16@0:8')

    def test_original_components_and_settings_entry(self):
        for cls in ('_Cdc218910', '_Cf41b67d8'):
            self.assertEqual(self.classes[cls]['class']['shared'], '@16@0:8')
        self.assertEqual(self.classes['_C3c926b54']['class']['_m3cd4c196:'], 'v24@0:8@16')
        settings = self.classes['_C3c926b54']['instance']
        self.assertEqual(settings['setCurrentTab:'], 'v24@0:8q16')
        self.assertEqual(settings['setPreviewChatWhenInMessageTab:'], 'v20@0:8B16')
        for method in ('_m09264d97:', '_mf171e0ce:'):
            self.assertEqual(settings[method], 'v20@0:8B16')
        self.assertIn('editorialHeaderView', self.classes['_Cdc218910']['instance'])
        self.assertIn('overlayView', self.classes['_Cf41b67d8']['instance'])
        for method in ('avatarControl', 'editPillCard', 'statsCard'):
            self.assertIn(method, self.classes['_C06c749aa']['instance'])
        for method in ('interactButton', 'interactBadgeLabel', 'backgroundView'):
            self.assertIn(method, self.classes['_C4b7992d3']['instance'])
        chat = self.classes['_Cb61765d5']
        self.assertEqual(chat['instance']['initWithBaseVC:'], '@24@0:8@16')
        for method in ('backgroundView', 'editorialNavBar', 'inputVC', 'inputBgComponent', 'timelineAxisLine'):
            self.assertIn(method, chat['instance'])

    def test_dyins_recovered_source_and_scope(self):
        data = DYINS_SOURCE.read_bytes()
        self.assertEqual(hashlib.sha256(data).hexdigest(), DYINS_SOURCE_SHA256)
        verify_dyins(data, signed=False)
        source_plist = (DYINS_SOURCE.parents[1] / 'DYins.plist').read_text(encoding='utf-8')
        self.assertEqual(re.findall(r'"([^"\n]+)"', source_plist), ['com.ss.iphone.ugc.Aweme'])
        self.assertNotIn('Executables', source_plist)

    def test_companion_is_shipped_with_every_host(self):
        if PACKAGE_DIRECTORY is None:
            self.skipTest('release packages were not requested')
        folder = Path(PACKAGE_DIRECTORY)
        self.assertEqual((folder / MANIFEST['filename']).read_bytes(), self.data)
        standalone = (folder / 'Douyin-Assistant.dylib').read_bytes()
        self.check_host_slices(standalone)
        expected_filter = plistlib.loads((ROOT / 'DYKiller.plist').read_bytes())
        control_source = (ROOT / 'control').read_text(encoding='utf-8')
        source_version = next(line.split(':', 1)[1].strip() for line in control_source.splitlines() if line.startswith('Version:'))
        version = PACKAGE_VERSION or source_version
        has_dyins = tuple(map(int, version.split('.'))) >= (0, 8, 21)
        standalone_dyins = (folder / 'DYins.dylib').read_bytes() if has_dyins else None
        if standalone_dyins is not None:
            verify_dyins(standalone_dyins)
        debs = list(folder.glob('*.deb'))
        self.assertEqual(len(debs), 3)
        for deb in debs:
            with self.subTest(package=deb.name), deb_data(deb) as archive:
                files = [member for member in archive.getmembers() if member.isfile()]
                companions = [member for member in files if Path(member.name).name == MANIFEST['filename']]
                hosts = [member for member in files if Path(member.name).name in ('DYKiller.dylib', 'Douyin-Assistant.dylib')]
                self.assertEqual(len(companions), 1)
                self.assertEqual(len(hosts), 1)
                self.assertEqual(Path(companions[0].name).parent, Path(hosts[0].name).parent / 'Douyin-Assistant')
                self.assertEqual(archive.extractfile(companions[0]).read(), self.data)
                scheme = next(scheme for scheme in PACKAGE_ARCHITECTURES if deb.name.endswith(f'_{scheme}.deb'))
                self.assertEqual(deb.name, f'Douyin-Assistant_{version}_{scheme}.deb')
                host_dir = Path(hosts[0].name).parent
                expected_dir = Path('Library/MobileSubstrate/DynamicLibraries')
                if scheme == 'arm64-rootless':
                    expected_dir = Path('var/jb') / expected_dir
                self.assertEqual(host_dir, expected_dir)
                filters = [file for file in files if Path(file.name) == host_dir / 'DYKiller.plist']
                self.assertEqual(len(filters), 1)
                self.assertEqual(plistlib.loads(archive.extractfile(filters[0]).read()), expected_filter)
                self.assertEqual(len(files), 4 if has_dyins else 3)
                if has_dyins:
                    dyins = [file for file in files if Path(file.name) == host_dir / 'Douyin-Assistant' / 'DYins.dylib']
                    self.assertEqual(len(dyins), 1)
                    payload = archive.extractfile(dyins[0]).read()
                    verify_dyins(payload)
                    if scheme == 'arm-rootful':
                        self.assertEqual(payload, standalone_dyins)
                host = archive.extractfile(hosts[0]).read()
                self.check_host_slices(host)
                if scheme == 'arm-rootful':
                    self.assertEqual(hashlib.sha256(host).digest(), hashlib.sha256(standalone).digest())
                with deb_data(deb, 'control.tar') as control_archive:
                    control = next(file for file in control_archive if file.isfile() and Path(file.name) == Path('control'))
                    fields = dict(line.split(': ', 1) for line in control_archive.extractfile(control).read().decode().splitlines()
                                  if ': ' in line and not line.startswith(' '))
                    self.assertEqual(fields['Version'], version)
                    self.assertEqual(fields['Architecture'], PACKAGE_ARCHITECTURES[scheme])
                    self.assertEqual(fields['Package'], 'com.hierarch.dykiller')
                    self.assertIn('firmware (>= 14.0)', fields['Depends'])
                    self.assertIn('mobilesubstrate', fields['Depends'])

    def check_host_slices(self, data):
        magic, count = struct.unpack_from('>II', data)
        self.assertIn(magic, (0xcafebabe, 0xcafebabf))
        self.assertEqual(count, 2)
        subtypes = set()
        wide = magic == 0xcafebabf
        for index in range(count):
            cpu, subtype, offset, size = struct.unpack_from('>IIQQ' if wide else '>IIII', data, 8 + index * (32 if wide else 20))
            self.assertEqual(cpu, 0x100000c)
            self.assertLessEqual(offset + size, len(data))
            image = MachO(data[offset:offset + size])
            self.assertEqual(image.u32(4), cpu)
            self.assertEqual(image.u32(8), subtype)
            subtypes.add(subtype & 0xff)
            self.assertEqual(image.u32(12), 6)
            self.assertEqual((image.platform, image.minimum), (2, 14 << 16))
            self.assertTrue(any(Path(dependency).name == 'Foundation' for dependency in image.dependencies))
            self.assertFalse(any(source in dependency.lower() for dependency in image.dependencies
                                 for source in ('dyskin', 'dyins', 'dytcs')))
        self.assertEqual(subtypes, {0, 2})


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--packages', type=Path)
    parser.add_argument('--version', help='expected package version for historical artifacts')
    parser.add_argument('--dyins-image', type=Path, help='check a newly signed staging image before packaging')
    args, remainder = parser.parse_known_args()
    if args.dyins_image:
        try:
            verify_dyins(args.dyins_image.read_bytes())
        except (OSError, ValueError, struct.error) as error:
            parser.exit(1, f'{args.dyins_image}: {error}\n')
        print('Verified DYins payload and code signature page hashes.')
        raise SystemExit(0)
    PACKAGE_DIRECTORY = args.packages
    PACKAGE_VERSION = args.version
    unittest.main(argv=[__file__, *remainder])
