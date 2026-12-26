#!/usr/bin/env python3
"""Build-independent install/launch smoke test on a disposable host simulator."""
import argparse
import json
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import uuid

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--app", type=Path, required=True)
parser.add_argument("--runtime", help="CoreSimulator runtime identifier; defaults to newest available iOS")
parser.add_argument("--device", default="iPhone 17 Pro", help="Device type name")
args = parser.parse_args()
app = args.app.resolve()
with (app / "Info.plist").open("rb") as stream:
    bundle_id = plistlib.load(stream)["CFBundleIdentifier"]
sim = Path(__file__).resolve().with_name("simctl-host.sh")


def run(*arguments, timeout=60):
    return subprocess.run([str(sim), *arguments], text=True, capture_output=True,
                          timeout=timeout, check=True).stdout.strip()


runtimes = json.loads(run("list", "runtimes", "-j"))["runtimes"]
available = [r for r in runtimes if r.get("isAvailable") and
             ".iOS-" in r["identifier"]]
if args.runtime:
    runtime = next((r for r in available if r["identifier"] == args.runtime), None)
else:
    runtime = max(available, key=lambda r: tuple(int(n) for n in re.findall(r"\d+", r["version"])), default=None)
if not runtime:
    sys.exit("No matching available iOS runtime.")
types = json.loads(run("list", "devicetypes", "-j"))["devicetypes"]
device_type = next((t for t in types if t["name"] == args.device), None)
if not device_type:
    sys.exit("No matching device type.")

device = None
try:
    candidate = run("create", "Hao smoke " + uuid.uuid4().hex[:8],
                    device_type["identifier"], runtime["identifier"])
    # Only a successfully created UUID may be passed to cleanup.
    device = str(uuid.UUID(candidate))
    print("Created temporary device", device, flush=True)
    run("boot", device)
    run("bootstatus", device, "-b", timeout=180)
    run("install", device, str(app), timeout=120)
    print("Launch:", run("launch", device, bundle_id), flush=True)
finally:
    if device:
        for action in ("shutdown", "delete"):
            try:
                run(action, device, timeout=60)
                print(action, device, flush=True)
            except (subprocess.SubprocessError, OSError) as exc:
                print(f"Cleanup {action} failed for {device}: {exc}", file=sys.stderr)
