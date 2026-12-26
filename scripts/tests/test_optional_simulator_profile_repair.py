import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HELPER = ROOT / "scripts/run-optional-simulator-profile-repair.sh"


class OptionalSimulatorProfileRepairTests(unittest.TestCase):
    def test_default_install_path_skips_all_profile_mutations(self):
        with tempfile.TemporaryDirectory() as temporary:
            marker = Path(temporary) / "called"
            fake = Path(temporary) / "repair.py"
            fake.write_text(
                "from pathlib import Path\n"
                f"Path({str(marker)!r}).write_text('called')\n"
                "raise SystemExit(90)\n"
            )
            result = subprocess.run(
                ["/bin/bash", str(HELPER), str(fake)], text=True,
                capture_output=True, check=True,
                env={**os.environ, "INTEL_HAO_REPAIR_SIMULATOR_PROFILES": "NO"},
            )
            self.assertIn("Skipped", result.stdout)
            self.assertFalse(marker.exists())

    def test_opt_in_runs_preflight_apply_and_verify(self):
        with tempfile.TemporaryDirectory() as temporary:
            calls = Path(temporary) / "calls"
            fake = Path(temporary) / "repair.py"
            fake.write_text(
                "import sys\n"
                f"open({str(calls)!r}, 'a').write(sys.argv[1] + '\\n')\n"
                "if sys.argv[1] == '--verify': print('Profiles needing legacy screen fields: 0')\n"
            )
            subprocess.run(
                ["/bin/bash", str(HELPER), str(fake)], text=True,
                capture_output=True, check=True,
                env={**os.environ, "INTEL_HAO_REPAIR_SIMULATOR_PROFILES": "YES"},
            )
            self.assertEqual(calls.read_text().splitlines(), ["--preflight", "--apply", "--verify"])


if __name__ == "__main__":
    unittest.main()
