#!/usr/bin/env python3
"""Regression tests for the simulator profile migration policy."""
import contextlib
import importlib.util
import io
import pathlib
import plistlib
import tempfile
import unittest
from unittest import mock

SCRIPT = pathlib.Path(__file__).resolve().parents[1] / "repair-xcode27-simulator-profile-compat.py"
spec = importlib.util.spec_from_file_location("profile_compat", SCRIPT)
compat = importlib.util.module_from_spec(spec)
spec.loader.exec_module(compat)


class ProfilePolicyTests(unittest.TestCase):
    def test_versions(self):
        self.assertEqual(compat.profile_policy("1051.54"), "legacy")
        self.assertEqual(compat.profile_policy("1174.21"), "native")
        self.assertEqual(compat.profile_policy("1174.21.0"), "native")
        for version in (None, "", "1051.53", "1174.20", "invalid"):
            with self.subTest(version=version), self.assertRaises(SystemExit):
                compat.profile_policy(version)

    def test_native_host_skips_migration_even_when_services_are_running(self):
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            info = root / "Info.plist"
            info.write_bytes(plistlib.dumps({"CFBundleShortVersionString": "1174.21"}))
            for operation in ("--preflight", "--apply"):
                with self.subTest(operation=operation), \
                     mock.patch.object(compat, "DEFAULT_ROOT", root), \
                     mock.patch.object(compat, "HOST_FRAMEWORK_INFO", info), \
                     mock.patch.object(compat.os, "geteuid", return_value=0), \
                     mock.patch.object(compat, "ensure_quiescent", side_effect=AssertionError), \
                     mock.patch("sys.argv", [str(SCRIPT), "--profiles-root", str(root), operation]), \
                     contextlib.redirect_stdout(io.StringIO()) as output:
                    self.assertEqual(compat.main(), 0)
                    self.assertIn("legacy mapping skipped", output.getvalue())
                    self.assertEqual(list(root.iterdir()), [info])


if __name__ == "__main__":
    unittest.main()
