import hashlib
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "supplement-hao-skeletons.py"


def fixture_pair(directory, key):
    header = struct.pack("<8I", 0xfeedfacf, 0x01000007, 3, 2, 1, 152, 0, 0)
    segment = bytearray(152)
    struct.pack_into("<II", segment, 0, 0x19, 152)
    segment[8:14] = b"__TEXT"
    struct.pack_into("<I", segment, 64, 1)
    segment[72:83] = b"__hao_slice"
    segment[88:94] = b"__TEXT"
    struct.pack_into("<Q", segment, 112, 4)
    struct.pack_into("<I", segment, 120, 184)
    (directory / (key + ".skel")).write_bytes(header + segment + bytes(4))
    (directory / (key + ".json")).write_text(json.dumps({"sections": [["__TEXT", "__hao_slice", 184, 4]]}))


class SupplementTests(unittest.TestCase):
    def test_missing_pairs_deduplicate_and_preserve_existing(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            source = root / "existing"
            source.mkdir()
            images = []
            for name, body in (("a", b"one"), ("duplicate", b"one"), ("b", b"two"), ("c", b"three")):
                image = root / name
                image.write_bytes(bytes.fromhex("cffaedfe") + body)
                images.append(image)
            key = hashlib.sha256(images[0].read_bytes()).hexdigest()
            fixture_pair(source, key)
            # A present but corrupt pair must be regenerated.
            bad_key = hashlib.sha256(images[2].read_bytes()).hexdigest()
            (source / (bad_key + ".skel")).write_text("broken")
            (source / (bad_key + ".json")).write_text("{}")
            fake = root / "embed.py"
            fake.write_text(f"""import hashlib, pathlib, sys
sys.path.insert(0, {str(Path(__file__).resolve().parent)!r})
from test_supplement_skeletons import fixture_pair
args = sys.argv
out = pathlib.Path(args[args.index('--save-skeletons') + 1])
key = hashlib.sha256(pathlib.Path(args[-1]).read_bytes()).hexdigest()
fixture_pair(out, key)
""")
            listing = root / "list"
            listing.write_text("\n".join(map(str, images)) + "\n")
            output = root / "output"
            result = subprocess.run([sys.executable, str(SCRIPT), str(fake), "stub", "cache",
                                     str(source), str(listing), str(output)], capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("Prepared 2", result.stderr)
            self.assertEqual((output / (key + ".skel")).read_bytes(), (source / (key + ".skel")).read_bytes())
            for image in images[2:]:
                digest = hashlib.sha256(image.read_bytes()).hexdigest()
                self.assertTrue((output / (digest + ".skel")).is_file())
            self.assertFalse((output / (bad_key + ".skel")).is_symlink())


if __name__ == "__main__":
    unittest.main()
