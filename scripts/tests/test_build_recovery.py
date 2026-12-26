import importlib.util
import pathlib
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

SCRIPT = pathlib.Path(__file__).resolve().parents[1] / "recover-xcodebuild.py"
spec = importlib.util.spec_from_file_location("recovery", SCRIPT)
recovery = importlib.util.module_from_spec(spec)
spec.loader.exec_module(recovery)


class RecoveryTests(unittest.TestCase):
    def test_architecture_path_is_scoped(self):
        xcode = "/Applications/Xcode 27.app"
        tool = xcode + "/Contents/Developer/usr/bin/ibtoold"
        self.assertEqual(recovery.failed_tool(
            "hao: spawn failed with bad CPU type: " + tool +
            " (no verified embedded generation)", xcode), tool)
        self.assertEqual(recovery.failed_tool(
            "/bin/sh: line 3: " + tool + ": Bad CPU type in executable", xcode), tool)
        self.assertIsNone(recovery.failed_tool(
            "/tmp/ibtoold: Bad CPU type in executable", xcode))
        self.assertIsNone(recovery.failed_tool(
            "hao: spawn failed with bad CPU type: " + xcode +
            "/Contents/Developer/usr/bin/../../evil", xcode))

    def test_no_privileged_repair_without_configuration(self):
        with mock.patch.dict(recovery.os.environ, {}, clear=True), \
                mock.patch.object(recovery.subprocess, "run") as run:
            self.assertFalse(recovery.repair_architecture("Bad CPU type in executable"))
            run.assert_not_called()

    def test_failed_preflight_never_requests_admin(self):
        xcode = "/Applications/Xcode.app"
        config = {"INTEL_HAO_REPAIR_" + key: "/test" for key in
                  ("PAYLOAD", "EMBED", "HELPER", "LAUNCH")}
        config["INTEL_HAO_REPAIR_XCODE"] = xcode
        with mock.patch.dict(recovery.os.environ, config, clear=True), \
                mock.patch.object(recovery.subprocess, "run",
                                  return_value=mock.Mock(returncode=1)) as run:
            self.assertFalse(recovery.repair_architecture(
                xcode + "/Contents/Developer/usr/bin/foo: Bad CPU type in executable"))
            self.assertEqual(run.call_count, 1)

    def test_classification(self):
        self.assertIsNotNone(recovery.retry_reason(
            "Unable to initiate PIF transfer session (operation in progress)"))
        self.assertIsNotNone(recovery.retry_reason(
            "The build service could not create build operation: connection invalidated"))
        self.assertIsNone(recovery.retry_reason("Bad CPU type in executable"))
        self.assertIsNone(recovery.retry_reason("error: missing header"))

    def test_manifest_architecture_detection(self):
        self.assertTrue(recovery.manifest_arch_failure(
            "posix_spawn(/tmp/abc-package-manifest): Bad CPU type in executable"))
        self.assertTrue(recovery.manifest_arch_failure(
            "SwiftPM failed to spawn\n/tmp/abc-manifest: EBADARCH"))
        self.assertFalse(recovery.manifest_arch_failure(
            "/Applications/Xcode.app/usr/bin/ibtoold: Bad CPU type in executable"))
        self.assertFalse(recovery.manifest_arch_failure("manifest error: missing header"))
        self.assertTrue(recovery.manifest_arch_failure(
            "Error: /var/folders/xx/tmp-package-manifest: Bad CPU type in executable"))

    def test_manifest_repair_respects_opt_out(self):
        with mock.patch.dict(recovery.os.environ, {"INTEL_HAO_NATIVE_MANIFEST": "NO"}):
            self.assertIsNone(recovery.manifest_repair_environment())

    def test_manifest_repair_discovers_local_host(self):
        with mock.patch.dict(recovery.os.environ, {
            "DEVELOPER_DIR": "/Applications/Xcode-27.2.0.app/Contents/Developer"
        }, clear=True):
            env = recovery.manifest_repair_environment()
            if pathlib.Path("/Applications/Xcode.app/Contents/Developer").is_dir():
                self.assertIsNotNone(env)
                self.assertTrue(env["SWIFT_EXEC_MANIFEST"].endswith("swift-manifest-host.sh"))

    def test_long_build_log_still_triggers_manifest_repair(self):
        with tempfile.TemporaryDirectory() as directory:
            marker = pathlib.Path(directory) / "attempt"
            code = (
                "import os,pathlib,sys; p=pathlib.Path(sys.argv[1]); "
                "print('posix_spawn(/var/folders/tmp-manifest): Bad CPU type in executable'); "
                "[print('routine build progress') for _ in range(600)]; "
                "ok=bool(os.environ.get('SWIFT_EXEC_MANIFEST')); "
                "print('build complete' if ok else 'failed'); sys.exit(0 if ok else 1)"
            )
            host = pathlib.Path("/Applications/Xcode.app/Contents/Developer")
            guest = "/Applications/Xcode-27.2.0.app/Contents/Developer"
            env = dict(__import__("os").environ)
            env["DEVELOPER_DIR"] = guest
            if not host.is_dir():
                self.skipTest("No native Intel Swift toolchain is installed")
            with mock.patch.dict(recovery.os.environ, env, clear=True):
                if recovery.manifest_repair_environment() is None:
                    self.skipTest("No native Intel Swift toolchain is installed")
            for key in ("SWIFT_EXEC_MANIFEST", "INTEL_HAO_MANIFEST_DEVELOPER_DIR",
                        "INTEL_HAO_GUEST_DEVELOPER_DIR"):
                env.pop(key, None)
            with mock.patch.dict(recovery.os.environ, env, clear=True):
                result = subprocess.run(
                    [sys.executable, str(SCRIPT), sys.executable, "-c", code,
                     str(marker), "build"], capture_output=True, env=env)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn(b"native Intel SwiftPM manifest compiler", result.stderr)

    def test_retries_build_once(self):
        with tempfile.TemporaryDirectory() as directory:
            marker = pathlib.Path(directory) / "attempt"
            code = ("import pathlib,sys; p=pathlib.Path(sys.argv[1]); "
                    "exists=p.exists(); p.touch(); "
                    "print('ok' if exists else 'Unable to initiate PIF transfer session (operation in progress)'); "
                    "sys.exit(0 if exists else 1)")
            result = subprocess.run([sys.executable, str(SCRIPT), sys.executable,
                                     "-c", code, str(marker), "build"], capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn(b"Starting one fresh build", result.stderr)

    def test_does_not_retry_archive(self):
        with tempfile.TemporaryDirectory() as directory:
            marker = pathlib.Path(directory) / "attempt"
            code = ("import pathlib,sys; p=pathlib.Path(sys.argv[1]); "
                    "exists=p.exists(); p.touch(); "
                    "print('Unable to initiate PIF transfer session (operation in progress)'); "
                    "sys.exit(0 if exists else 1)")
            result = subprocess.run([sys.executable, str(SCRIPT), sys.executable,
                                     "-c", code, str(marker), "archive"], capture_output=True)
            self.assertEqual(result.returncode, 1)
            self.assertNotIn(b"Starting one fresh build", result.stderr)


if __name__ == "__main__":
    unittest.main()
