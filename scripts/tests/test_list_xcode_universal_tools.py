import importlib.util
import os
import pathlib
import struct
import tempfile
import unittest


ROOT = pathlib.Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("xcode_universal_scan", ROOT / "scripts/list-xcode-universal-tools.py")
SCAN = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SCAN)


def executable(cpu, main=True, filetype=2):
    commands = struct.pack("<IIQQ", 0x80000028, 24, 0x1000, 0) if main else b""
    header = struct.pack("<IIIIIIII", 0xFEEDFACF, cpu, 2, filetype,
                         1 if main else 0, len(commands), 0, 0)
    return (header + commands).ljust(4096, b"\0")


class UniversalXcodeScanTests(unittest.TestCase):
    def test_selects_launchable_universal_images_only_and_keeps_each_path(self):
        import sys
        sys.path.insert(0, str(ROOT / "source/hao-runtime/tools"))
        import hao_fat

        universal = hao_fat.build([
            (hao_fat.CPU_X86_64, 3, executable(hao_fat.CPU_X86_64)),
            (hao_fat.CPU_ARM64, 0, executable(hao_fat.CPU_ARM64)),
        ])
        arm_only = executable(hao_fat.CPU_ARM64)
        universal_dylib = hao_fat.build([
            (hao_fat.CPU_X86_64, 3, executable(hao_fat.CPU_X86_64, filetype=6)),
            (hao_fat.CPU_ARM64, 0, executable(hao_fat.CPU_ARM64, filetype=6)),
        ])
        universal_no_main = hao_fat.build([
            (hao_fat.CPU_X86_64, 3, executable(hao_fat.CPU_X86_64, main=False)),
            (hao_fat.CPU_ARM64, 0, executable(hao_fat.CPU_ARM64, main=False)),
        ])
        x86_only = executable(hao_fat.CPU_X86_64)
        with tempfile.TemporaryDirectory() as temp:
            root = pathlib.Path(temp) / "Xcode/Contents"
            root.mkdir(parents=True)
            paths = {
                "universal": root / "Developer/usr/bin/helper",
                "hardlink": root / "Applications/Xcode.app/Contents/MacOS/helper-copy",
                "arm-only": root / "Developer/usr/bin/arm-only",
                "dylib": root / "Frameworks/Helper.framework/Helper",
                "no-main": root / "Applications/NoMain.app/Contents/MacOS/NoMain",
                "x86-only": root / "Developer/usr/bin/x86-only",
                "backup": root / "Developer/usr/bin/.hao-test-backup/helper",
            }
            for name in ("universal", "hardlink", "arm-only", "dylib", "no-main", "x86-only", "backup"):
                paths[name].parent.mkdir(parents=True, exist_ok=True)
            paths["universal"].write_bytes(universal)
            os.chmod(paths["universal"], 0o755)
            os.link(paths["universal"], paths["hardlink"])
            paths["arm-only"].write_bytes(arm_only)
            paths["dylib"].write_bytes(universal_dylib)
            paths["no-main"].write_bytes(universal_no_main)
            paths["x86-only"].write_bytes(x86_only)
            paths["backup"].write_bytes(universal)
            for name in ("arm-only", "dylib", "no-main", "x86-only", "backup"):
                os.chmod(paths[name], 0o755)
            (root / "Developer/usr/bin/symlinked-helper").symlink_to(paths["universal"])

            result = SCAN.scan(str(root), str(ROOT / "source/hao-runtime/tools"))
            self.assertEqual(result, sorted([str(paths["universal"]), str(paths["hardlink"])]))


    def test_native_python_bootstrap_only(self):
        self.assertTrue(SCAN.native_bootstrap('/Xcode.app/Contents/Developer/Library/Frameworks/Python3.framework/Versions/3.9/bin/python3.9'))
        self.assertFalse(SCAN.native_bootstrap('/Xcode.app/Contents/Developer/usr/bin/python3.9'))
        self.assertFalse(SCAN.native_bootstrap('/Xcode.app/Contents/Developer/Library/Frameworks/Python3.framework/Versions/3.9/Resources/Python.app/Contents/MacOS/Python'))


if __name__ == "__main__":
    unittest.main()
