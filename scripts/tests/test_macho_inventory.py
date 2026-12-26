import importlib.util
import pathlib
import struct
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]


def load(name):
    spec = importlib.util.spec_from_file_location(name, ROOT / 'scripts' / (name + '.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


inventory = load('inventory-xcode-mach-o')
dylibs = load('scan-arm-only-dylibs')


def thin(cpu, kind=6):
    return struct.pack('<IIIIIIII', 0xfeedfacf, cpu, 0, kind, 0, 0, 0, 0)


class MachOInventoryTests(unittest.TestCase):
    def test_fat_architecture_table_survives_slice_seeks(self):
        arm, intel = inventory.ARM64, inventory.X86_64
        data = (struct.pack('>II', 0xcafebabe, 2) +
                struct.pack('>IIIII', arm, 0, 48, 32, 0) +
                struct.pack('>IIIII', intel, 0, 80, 32, 0) + thin(arm) + thin(intel))
        with tempfile.TemporaryDirectory() as directory:
            path = pathlib.Path(directory) / 'extensionless'
            path.write_bytes(data)
            self.assertEqual(dylibs.dylib_arches(path), {arm, intel})
            record = list(inventory.inventory(directory))[0]
            self.assertEqual(record['architecture'], 'arm-and-intel')
            self.assertEqual(record['types'], ['dylib'])

    def test_extensionless_arm_library(self):
        with tempfile.TemporaryDirectory() as directory:
            path = pathlib.Path(directory) / 'Library'
            path.write_bytes(thin(inventory.ARM64))
            self.assertTrue(dylibs.eligible_path(path))
            self.assertEqual(dylibs.dylib_arches(path), {inventory.ARM64})
            self.assertEqual(list(inventory.inventory(directory))[0]['architecture'], 'arm-only')

    def test_truncated_fat_is_ignored(self):
        with tempfile.TemporaryDirectory() as directory:
            path = pathlib.Path(directory) / 'broken'
            path.write_bytes(struct.pack('>II', 0xcafebabe, 2) + b'bad')
            self.assertEqual(dylibs.dylib_arches(path), set())
            self.assertEqual(list(inventory.inventory(directory)), [])

    def test_build_platform_is_read_from_load_commands(self):
        header = struct.pack('<IIIIIIII', 0xfeedfacf, inventory.ARM64, 0, 6, 1, 24, 0, 0)
        command = struct.pack('<IIIIII', 0x32, 24, 7, 0, 0, 0)
        with tempfile.TemporaryDirectory() as directory:
            path = pathlib.Path(directory) / 'Library'
            path.write_bytes(header + command)
            self.assertEqual(inventory.build_platforms(path), ['ios-simulator'])
