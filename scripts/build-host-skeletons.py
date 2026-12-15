#!/usr/bin/env python3
"""Build Xcode embed skeletons against this Mac's exact native dyld cache.

This is the safe fallback for a host whose cache UUID differs from the
maintainer's prebuilt profile. It writes temporary outputs only; Xcode is not
modified. The caller must complete coverage validation before embedding.
"""

from __future__ import annotations

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def read_paths(path: Path) -> list[Path]:
    return [Path(line) for line in path.read_text().splitlines() if line]


def main() -> int:
    if len(sys.argv) != 10:
        raise SystemExit(
            "usage: build-host-skeletons.py EMBED STUB SKELETONS XCODE "
            "HOST-CACHE-DIR MAIN ARM-ONLY-LIST UNIVERSAL-LIST ASSET-TOOLS-LIST"
        )
    embed, stub, skeletons, xcode, cache, main_image, arm_list, universal_list, asset_tools_list = map(Path, sys.argv[1:])
    for path in (embed, stub, xcode, cache, main_image, arm_list, universal_list, asset_tools_list):
        if not path.exists():
            raise SystemExit(f"required path does not exist: {path}")
    skeletons.mkdir(mode=0o700, parents=True, exist_ok=True)
    programs = [main_image, *read_paths(arm_list), *read_paths(universal_list), *read_paths(asset_tools_list)]
    universal = {p.resolve() for p in (*read_paths(universal_list), *read_paths(asset_tools_list))}
    runtime = xcode / "Contents/MacOS/HaoRuntime"
    environment = os.environ.copy()
    # Prefer the OS-installed Command Line Tools: Xcode 27's own clang may be
    # an ARM guest executable, which cannot bootstrap its own embed profile.
    # Fall back to the Xcode toolchain only if it has a native Intel slice.
    candidates = [
        (Path("/Library/Developer/CommandLineTools"),
         Path("/Library/Developer/CommandLineTools/usr/bin"),
         Path("/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk")),
        (xcode / "Contents/Developer",
         xcode / "Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin",
         xcode / "Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"),
    ]
    toolchain_root = toolchain_bin = sdk = None
    rejected = []
    for candidate_root, candidate_bin, candidate_sdk in candidates:
        clang = candidate_bin / "clang"
        linker = candidate_bin / "ld"
        if not clang.is_file() or not linker.is_file():
            rejected.append(f"missing clang/ld in {candidate_bin}")
            continue
        archs = subprocess.run(["/usr/bin/lipo", "-archs", str(clang)], text=True,
                               capture_output=True, check=True).stdout.split()
        if "x86_64" not in archs:
            rejected.append(f"no x86_64 clang slice in {clang} ({' '.join(archs)})")
            continue
        toolchain_root, toolchain_bin, sdk = candidate_root, candidate_bin, candidate_sdk
        break
    if toolchain_bin is None:
        raise SystemExit("No native x86_64 Apple linker toolchain is available: " + "; ".join(rejected))
    environment["PATH"] = f"{toolchain_bin}:/usr/bin:/bin:/usr/sbin:/sbin"
    environment["DEVELOPER_DIR"] = str(toolchain_root)
    if sdk.is_dir():
        environment["SDKROOT"] = str(sdk)
    completed = 0
    failures: list[tuple[Path, str]] = []

    for index, program in enumerate(programs, 1):
        program = program.resolve()
        rel_runtime = os.path.relpath(runtime, program.parent)
        command = [
            sys.executable,
            str(embed),
            "--x86-cache",
            str(cache),
            "--stub",
            str(stub),
            "--bundle-runtime",
            rel_runtime,
            "--public-entitlements-only",
            "--save-skeletons",
            str(skeletons),
        ]
        if program == main_image.resolve() or program in universal:
            command.append("--translate")
        if program == main_image.resolve():
            command.append("--keep-library-validation")
        with tempfile.TemporaryDirectory(prefix="hao-host-skeleton-", dir=skeletons) as work:
            output = Path(work) / "embedded-image"
            command += ["--out", str(output), str(program)]
            result = subprocess.run(command, text=True, capture_output=True, env=environment)
        if result.returncode:
            detail = (result.stdout + result.stderr).strip()
            failures.append((program, detail[-1200:]))
        else:
            completed += 1
        if index % 20 == 0 or index == len(programs):
            print(f"Host skeleton generation: {index}/{len(programs)} images visited; {completed} linked.", flush=True)

    if failures:
        print(f"Could not build host-specific skeletons for {len(failures)} image(s):", file=sys.stderr)
        for program, detail in failures[:20]:
            print(f"  {program}: {detail or 'embedder exited unsuccessfully'}", file=sys.stderr)
        if len(failures) > 20:
            print(f"  ... and {len(failures) - 20} more", file=sys.stderr)
        return 1
    if completed == 0:
        raise SystemExit("no cache-specific skeletons were produced")
    print(f"Generated {completed} local linker skeletons for cache {cache}.", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
