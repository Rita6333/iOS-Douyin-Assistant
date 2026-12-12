#!/usr/bin/env python3
"""Verify the original runtime's ABI and its presence beside the host plugin."""
import argparse
import hashlib
import io
import json
from pathlib import Path
import struct
import tarfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = json.loads((ROOT / 'vendor/DySkin/manifest.json').read_text(encoding='utf-8'))
RUNTIME = ROOT / 'layout/Library/MobileSubstrate/DynamicLibraries/Douyin-Assistant' / MANIFEST['filename']
PACKAGE_DIRECTORY = None


class MachO:
    def __init__(self, data):
        self.data = data
        if self.u32(0) != 0xfeedfacf:
            raise ValueError('Expected a little endian 64 bit Mach-O')
        self.segments, self.sections, self.dependencies = [], {}, []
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
            offset += size

    def u32(self, offset):
        return struct.unpack_from('<I', self.data, offset)[0]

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


def deb_data(archive):
    """Read the data member of a Debian ar archive without executing its scripts."""
    blob = archive.read_bytes()
    if blob[:8] != b'!<arch>\n':
        raise ValueError(f'{archive.name} is not a Debian ar archive')
    offset = 8
    while offset + 60 <= len(blob):
        header = blob[offset:offset + 60]
        name = header[:16].decode().strip().rstrip('/')
        size = int(header[48:58])
        start = offset + 60
        if name.startswith('data.tar'):
            return tarfile.open(fileobj=io.BytesIO(blob[start:start + size]), mode='r:*')
        offset = start + size + size % 2
    raise ValueError(f'{archive.name} has no data archive')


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

    def test_companion_is_shipped_with_every_host(self):
        if PACKAGE_DIRECTORY is None:
            self.skipTest('release packages were not requested')
        folder = Path(PACKAGE_DIRECTORY)
        self.assertEqual((folder / MANIFEST['filename']).read_bytes(), self.data)
        self.assertTrue((folder / 'Douyin-Assistant.dylib').is_file())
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


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--packages', type=Path)
    args, remainder = parser.parse_known_args()
    PACKAGE_DIRECTORY = args.packages
    unittest.main(argv=[__file__, *remainder])
