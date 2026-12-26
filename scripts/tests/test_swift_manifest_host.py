import importlib.util
from pathlib import Path
import tempfile
import unittest

script = Path(__file__).resolve().parents[1] / "swift-manifest-host.py"
spec = importlib.util.spec_from_file_location("manifest_host", script)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class ManifestHostTests(unittest.TestCase):
    def test_selects_host_sdk_and_arch(self):
        with tempfile.TemporaryDirectory() as tmp:
            native = Path(tmp) / "Native"
            (native / "Toolchains/XcodeDefault.xctoolchain").mkdir(parents=True)
            sdk = native / "Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
            sdk.mkdir(parents=True)
            guest = Path("/Applications/Guest.app/Contents/Developer")
            api = str(guest / "Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/pm/ManifestAPI")
            result = module.manifest_args(
                ["-target", "arm64-apple-macosx27", "-sdk", "/guest/sdk", "-I", api,
                 "-package-description-version", "5.9.0", "/project/Package.swift"], native, guest)
            self.assertIn("x86_64-apple-macosx14.0", result)
            self.assertIn(str(sdk), result)
            self.assertIn(api.replace(str(guest), str(native)), result)
            self.assertIn("/project/Package.swift", result)

    def test_version_query_does_not_add_compile_flags(self):
        self.assertEqual(module.manifest_args(["-version"], Path("/native"), None), ["-version"])


if __name__ == "__main__":
    unittest.main()
