import importlib.util
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "embed-xcode-selfcontained-swift-plugins.py"
spec = importlib.util.spec_from_file_location("selfcontained", SCRIPT)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class StagingTest(unittest.TestCase):
    def test_output_is_staged_and_original_path_is_preserved(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            xcode = root / "Xcode.app"
            program = xcode / "Contents/Developer/usr/bin/actool"
            program.parent.mkdir(parents=True)
            program.write_bytes(b"original")
            for name in ("ibtool", "ibtoold"):
                (program.parent / name).touch()
            runtime = xcode / "Contents/MacOS/HaoRuntime"
            runtime.mkdir(parents=True)
            embed, stub = root / "embed", root / "stub"
            embed.touch()
            stub.touch()

            def run(command, *, capture=False):
                if command[0] == "lipo":
                    return "x86_64 arm64" if Path(command[-1]).name.startswith("actool") else "x86_64"
                if command[0] == "otool":
                    return "__HAO_MAIN" if str(command[-1]).endswith(".embedded") else ""
                output = Path(command[command.index("-o") + 1])
                self.assertEqual(Path(command[-1]), program)
                self.assertNotEqual(output.parent, program.parent)
                self.assertEqual(command[command.index("--bundle-runtime") + 1],
                                 "../../../MacOS/HaoRuntime")
                output.write_bytes(b"embedded")
                return ""

            with patch.object(module, "run", side_effect=run), \
                 patch.object(module, "find_lipo", return_value="lipo"), \
                 patch.object(module, "find_otool", return_value="otool"), \
                 patch.object(sys, "argv", [str(SCRIPT), str(xcode), str(embed), str(stub), str(runtime)]):
                module.main()
            self.assertEqual(program.read_bytes(), b"embedded")


if __name__ == "__main__":
    unittest.main()
