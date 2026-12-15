#!/usr/bin/env python3
"""Embed iOS Swift's sandboxed plug-in server with its ARM image self-contained."""

import os
from pathlib import Path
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

    # Swift's generic iOS build invokes this platform helper under the macro
    # sandbox. Keep the compatibility change scoped to the proven path; the
    # other platform and toolchain copies are not needed for this build path.
    candidates = [developer / "Platforms/iPhoneOS.platform/Developer/usr/bin/swift-plugin-server"]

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
        fd, output_name = tempfile.mkstemp(prefix=f".{program.name}.hao-selfcontained-", dir=program.parent)
        os.close(fd)
        os.unlink(output_name)
        output = Path(output_name)
        command = [sys.executable, str(embed), "--translate", "--self-contained",
                   "--public-entitlements-only", "--stub", str(stub), "--bundle-runtime", relative_runtime,
                   "-o", str(output), str(program)]
        if x86_cache:
            command[3:3] = ["--x86-cache", str(x86_cache)]
        try:
            print(f"Embedding self-contained ARM image: {program}", flush=True)
            run(command)
            result_archs = set(run([lipo, "-archs", output], capture=True).split())
            if "x86_64" not in result_archs or not ({"arm64", "arm64e"} & result_archs):
                raise RuntimeError(f"unexpected architecture slices after embedding: {sorted(result_archs)}")
            if "__HAO_MAIN" not in run([otool, "-l", output], capture=True):
                raise RuntimeError("self-contained output is missing its __HAO_MAIN segment")
            os.replace(output, program)
            updated += 1
        finally:
            try:
                output.unlink()
            except FileNotFoundError:
                pass

    if not updated and not already_ready and not unavailable:
        raise SystemExit(
            "no compatible iOS Swift plug-in server was embedded or already ready "
            f"({without_arm_slice} had no ARM slice)"
        )
    print(
        f"Embedded {updated} self-contained iOS Swift plug-in server(s); "
        f"already ready {already_ready}; no ARM slice {without_arm_slice}; unavailable {unavailable}."
    )


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(f"Swift plug-in server embedding failed: {error}", file=sys.stderr)
        raise SystemExit(1)
