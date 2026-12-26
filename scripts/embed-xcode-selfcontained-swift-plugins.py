#!/usr/bin/env python3
"""Embed sandboxed Swift and asset tools with self-contained ARM images."""

import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tempfile


def run(command, *, capture=False):
    result = subprocess.run(command, text=True, capture_output=True)
    if result.returncode:
        detail = "\n".join(part.strip() for part in (result.stdout, result.stderr) if part.strip())
        raise RuntimeError(f"command failed ({result.returncode}): {' '.join(map(str, command))}\n{detail}")
    return result.stdout if capture else ""


def find_lipo(developer):
    candidates = (
        Path("/Library/Developer/CommandLineTools/usr/bin/lipo"),
        developer / "usr/bin/lipo",
        developer / "Toolchains/XcodeDefault.xctoolchain/usr/bin/lipo",
        Path("/usr/bin/lipo"),
    )
    return next((candidate for candidate in candidates if candidate.is_file()), None)


def find_otool(developer):
    configured = os.environ.get("INTEL_HAO_OTOOL")
    candidates = (
        Path(configured) if configured else None,
        developer / "Toolchains/XcodeDefault.xctoolchain/usr/bin/llvm-otool",
        Path("/Library/Developer/CommandLineTools/usr/bin/otool"),
        Path("/usr/bin/otool"),
    )
    return next((candidate for candidate in candidates if candidate and candidate.is_file()), None)


def main():
    if len(sys.argv) not in (5, 6):
        raise SystemExit("usage: embed-xcode-selfcontained-swift-plugins.py XCODE HAO-EMBED STUB RUNTIME [X86-CACHE-FILE]")
    xcode, embed, stub, runtime = map(Path, sys.argv[1:5])
    x86_cache = Path(sys.argv[5]) if len(sys.argv) == 6 else None
    developer = xcode / "Contents/Developer"
    for path in (developer, embed, stub, runtime):
        if not path.exists():
            raise SystemExit(f"required path does not exist: {path}")
    lipo = find_lipo(developer)
    if not lipo:
        raise SystemExit("lipo is unavailable; cannot inspect Swift plug-in server architectures")
    otool = find_otool(developer)
    if not otool:
        raise SystemExit("otool is unavailable; cannot validate Swift plug-in server load commands")

    # Swift can select the platform-specific server for either macOS or iOS.
    # Both need the embedded image when launched under the macro sandbox.
    asset_tools = [developer / "usr/bin" / name for name in ("actool", "ibtool", "ibtoold")]
    for program in asset_tools:
        if not program.is_file():
            raise SystemExit(f"required asset tool is missing: {program}")
    candidates = asset_tools + [
        developer / f"Platforms/{platform}.platform/Developer/usr/bin/swift-plugin-server"
        for platform in ("MacOSX", "iPhoneOS")
    ]

    updated = 0
    already_ready = 0
    without_arm_slice = 0
    unavailable = 0
    for program in candidates:
        if not program.exists():
            unavailable += 1
            print(f"SKIP (iOS platform or Swift plug-in server is not installed): {program}", flush=True)
            continue
        if program.is_symlink():
            resolved = program.resolve(strict=True)
            try:
                resolved.relative_to(xcode.resolve())
            except ValueError:
                raise SystemExit(f"refusing a Swift plug-in server symlink outside Xcode: {program} -> {resolved}")
            program = resolved
        if not program.is_file():
            raise SystemExit(f"Swift plug-in server is not a regular file: {program}")
        archs = set(run([lipo, "-archs", program], capture=True).split())
        if not ({"arm64", "arm64e"} & archs):
            without_arm_slice += 1
            print(f"SKIP (no ARM slice): {program}", flush=True)
            continue

        load_commands = run([otool, "-l", program], capture=True)
        if "__HAO_MAIN" in load_commands:
            already_ready += 1
            print(f"SKIP (already self-contained): {program}", flush=True)
            continue

        relative_runtime = os.path.relpath(runtime, program.parent)
        # Hao requires an output directory owned by the invoking user or root.
        # XIP extraction can leave Xcode directories owned by the login user
        # while this phase runs as root. Mirror the bundle in private staging
        # so the encoded @loader_path stays correct without relaxing that check.
        original = program.stat()
        with tempfile.TemporaryDirectory(prefix="hao-selfcontained-") as staging:
            staged = Path(staging) / program.relative_to(xcode)
            staged.parent.mkdir(parents=True, exist_ok=True)
            output = staged.with_name(staged.name + ".embedded")
            command = [sys.executable, str(embed), "--translate", "--self-contained",
                       "--public-entitlements-only", "--stub", str(stub), "--bundle-runtime", relative_runtime,
                       "-o", str(output), str(program)]
            if program.name in ("actool", "ibtool", "ibtoold"):
                command.insert(3, "--keep-library-validation")
            if x86_cache:
                command[3:3] = ["--x86-cache", str(x86_cache)]
            print(f"Embedding self-contained ARM image: {program}", flush=True)
            run(command)
            result_archs = set(run([lipo, "-archs", output], capture=True).split())
            if "x86_64" not in result_archs or not ({"arm64", "arm64e"} & result_archs):
                raise RuntimeError(f"unexpected architecture slices after embedding: {sorted(result_archs)}")
            if "__HAO_MAIN" not in run([otool, "-l", output], capture=True):
                raise RuntimeError("self-contained output is missing its __HAO_MAIN segment")
            fd = os.open(program, os.O_WRONLY | os.O_NOFOLLOW)
            with os.fdopen(fd, "wb") as target:
                current = os.fstat(target.fileno())
                if not stat.S_ISREG(current.st_mode) or (current.st_dev, current.st_ino) != (original.st_dev, original.st_ino):
                    raise RuntimeError(f"Xcode image changed during staging: {program}")
                with output.open("rb") as source:
                    shutil.copyfileobj(source, target)
                target.truncate()
                target.flush()
                os.fsync(target.fileno())
            updated += 1

    if not updated and not already_ready and not unavailable:
        raise SystemExit(
            "no compatible self-contained tool was embedded or already ready "
            f"({without_arm_slice} had no ARM slice)"
        )
    print(
        f"Embedded {updated} self-contained Xcode tool(s); "
        f"already ready {already_ready}; no ARM slice {without_arm_slice}; unavailable {unavailable}."
    )


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(f"Self-contained tool embedding failed: {error}", file=sys.stderr)
        raise SystemExit(1)
