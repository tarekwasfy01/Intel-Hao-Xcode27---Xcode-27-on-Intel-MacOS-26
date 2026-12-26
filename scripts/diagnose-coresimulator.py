#!/usr/bin/env python3
"""Inspect CoreSimulator host/client compatibility without changing system services."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import signal
import subprocess

HOST = Path("/Library/Developer/PrivateFrameworks")


def run(argv, timeout=8, env=None, output_limit=12000):
    try:
        p = subprocess.Popen([str(x) for x in argv], stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, start_new_session=True, env=env)
    except OSError as e:
        return {"error": str(e)}
    try:
        out, err = p.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(p.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        try:
            out, err = p.communicate(timeout=2)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(p.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            out, err = p.communicate()
        return {"timeout": True, "stdout": out.decode(errors="replace")[-4000:],
                "stderr": err.decode(errors="replace")[-4000:]}
    stdout = out.decode(errors="replace")
    return {"exit": p.returncode, "stdout": stdout[-output_limit:] if output_limit else stdout,
            "stderr": err.decode(errors="replace")[-12000:]}


def bundle_version(path):
    try:
        with path.open("rb") as f:
            return str(plistlib.load(f).get("CFBundleVersion", ""))
    except (OSError, ValueError, plistlib.InvalidFileException):
        return None


def normalize_version(value):
    parts = (value or "").split(".")
    while len(parts) > 1 and parts[-1] == "0":
        parts.pop()
    return ".".join(parts)


def expected_version(wrapper):
    try:
        text = wrapper.read_text(errors="replace")[:32768]
    except OSError:
        return None
    match = re.search(r'^EXPECTED_VERSION="([^"]+)"', text, re.M)
    return match.group(1) if match else None


def inspect(xcode, probe=False):
    developer = xcode / "Contents/Developer"
    framework = HOST / "CoreSimulator.framework/Versions/A"
    version = bundle_version(framework / "Resources/Info.plist")
    expected = expected_version(developer / "usr/bin/simctl")
    report = {"xcode": str(xcode), "host_core_simulator_version": version,
              "client_expected_version": expected,
              "version_match": normalize_version(version) == normalize_version(expected)
              if version and expected else None,
              "host_core_device_version": bundle_version(HOST / "CoreDevice.framework/Versions/A/Resources/Info.plist"),
              "binaries": {}}
    for name in ("simctl", "simdiskimaged"):
        path = framework / "Resources/bin" / name
        report["binaries"][name] = {"path": str(path), "architectures":
            run(["/usr/bin/lipo", "-archs", path]) if path.exists() else None}
    report["jobs"] = {}
    for job in ("system/com.apple.CoreSimulator.simdiskimaged",
                f"user/{os.getuid()}/com.apple.CoreSimulator.CoreSimulatorService"):
        report["jobs"][job] = run(["/bin/launchctl", "print", job])
    if probe:
        env = dict(os.environ, DEVELOPER_DIR=str(developer))
        # Direct host simctl avoids xcrun's xcodebuild discovery recursion.
        query = run([framework / "Resources/bin/simctl", "list", "runtimes", "-j"],
                    timeout=30, env=env, output_limit=None)
        if query.get("exit") == 0:
            try:
                payload = json.loads(query["stdout"])
                query["runtimes"] = [
                    {k: item.get(k) for k in ("identifier", "name", "version", "buildversion", "isAvailable")}
                    for item in payload.get("runtimes", [])
                ]
                del query["stdout"]  # Device-type lists can be very large.
            except (ValueError, KeyError, TypeError):
                query["stdout"] = query.get("stdout", "")[-12000:]
        elif "stdout" in query:
            query["stdout"] = query["stdout"][-12000:]
        report["runtime_query"] = query
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--xcode", type=Path, default=Path("/Applications/Xcode-27.2.0.app"))
    parser.add_argument("--probe", action="store_true", help="also query host simctl (may start services)")
    args = parser.parse_args()
    print(json.dumps(inspect(args.xcode, args.probe), indent=2))


if __name__ == "__main__":
    main()
