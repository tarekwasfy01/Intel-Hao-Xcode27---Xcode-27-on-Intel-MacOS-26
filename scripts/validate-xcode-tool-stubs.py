#!/usr/bin/env python3
"""Validate the Hao x86_64 stubs for Xcode's asset tools."""

import plistlib
import subprocess
import sys
from pathlib import Path


def run(*args):
    return subprocess.run(args, capture_output=True, text=False)


def fail(message):
    print(message, file=sys.stderr)
    raise SystemExit(1)


if len(sys.argv) != 2:
    fail(f"Usage: {Path(sys.argv[0]).name} Xcode.app")

xcode = Path(sys.argv[1])
developer_tools = xcode / "Contents/Developer/usr/bin"
expected_loads = (
    "@loader_path/../../../MacOS/HaoRuntime/libhao.dylib",
    "@loader_path/../../../MacOS/HaoRuntime/libhao_identity.dylib",
)

for name in ("actool", "ibtool", "ibtoold"):
    tool = developer_tools / name
    if not tool.is_file():
        fail(f"Missing Xcode asset tool: {tool}")

    signature = run("/usr/bin/codesign", "-d", "--arch", "x86_64",
                    "--entitlements", "-", "--xml", str(tool))
    xml_start = signature.stdout.find(b"<?xml")
    if signature.returncode or xml_start < 0:
        fail(f"{tool}: x86_64 Hao stub has no readable entitlement plist")
    try:
        entitlements = plistlib.loads(signature.stdout[xml_start:])
    except Exception as exc:
        fail(f"{tool}: invalid x86_64 entitlement plist: {exc}")
    if entitlements.get("com.apple.security.cs.disable-library-validation"):
        fail(f"{tool}: x86_64 stub has DisableLV; XPC child startup is not supported")
    if not entitlements.get("com.apple.security.cs.allow-jit"):
        fail(f"{tool}: x86_64 stub is missing Hao's allow-jit entitlement")

    details = run("/usr/bin/codesign", "-d", "-vvv", "--arch", "x86_64", str(tool))
    if details.returncode or b"flags=" not in details.stderr or b"runtime" not in details.stderr:
        fail(f"{tool}: x86_64 stub is missing its Hardened Runtime signature")

    loads = run("/usr/bin/otool", "-arch", "x86_64", "-L", str(tool))
    if loads.returncode:
        fail(f"{tool}: cannot inspect x86_64 load commands")
    load_text = loads.stdout.decode("utf-8", "replace")
    missing = [load for load in expected_loads if load not in load_text]
    if missing:
        fail(f"{tool}: x86_64 slice is not linked to the embedded Hao runtime: " + ", ".join(missing))

print("Xcode asset-tool stubs are Hao-embedded, hardened, and retain library validation.")
