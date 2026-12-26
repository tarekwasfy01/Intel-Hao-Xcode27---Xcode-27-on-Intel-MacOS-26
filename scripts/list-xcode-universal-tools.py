#!/usr/bin/env python3
"""List universal, launchable Xcode helpers that Hao may translate.

The scan covers the complete Xcode Contents tree. It intentionally excludes
framework/dylib images, symlinks, scripts, x86-only tools and malformed Mach-O
files. A candidate must be an executable Mach-O with an arm64/arm64e slice,
an x86_64 slice, and LC_MAIN. Those predicates match the images accepted by
hao-embed --translate; the normal Hao scan separately covers ARM-only images.
"""
from __future__ import annotations

import os
import re
import stat
import struct
import sys


MH_EXECUTE = 2
LC_MAIN = 0x80000028


def arm_slice(parts):
    # Keep the same ARM selection rule as hao-embed: prefer arm64e to arm64.
    arms = [((3 if sub & 0xFF000000 in (0, 0x80000000) else 2)
             if sub & 0x00FFFFFF == 2 else 1, payload)
            for cpu, sub, payload in parts if cpu == 0x0100000C]
    if not arms:
        return None
    return max(arms, key=lambda item: item[0])[1]


def is_launchable_universal(data, fat):
    parts = fat.slices(data)
    if not parts or not any(cpu == fat.CPU_X86_64 for cpu, _, _ in parts):
        return False
    arm = arm_slice(parts)
    if arm is None or len(arm) < 32 or int.from_bytes(arm[12:16], "little") != MH_EXECUTE:
        return False
    try:
        return any(cmd == LC_MAIN for cmd, _, _ in fat.load_commands(arm))
    except (ValueError, struct.error):
        return False


def native_bootstrap(path):
    # This Apple Python launcher explicitly requests its application's host
    # architecture when spawning Python.app. Keep its original Intel slice:
    # the child can still be Hao-embedded, and translating the launcher makes
    # its ARM preference fail with EBADARCH on Intel.
    parts = os.path.normpath(path).split(os.sep)
    return (len(parts) >= 5 and parts[-5] == "Python3.framework" and
            parts[-4] == "Versions" and parts[-2] == "bin" and
            re.fullmatch(r"python3(?:\.[0-9]+)*", parts[-1]) is not None)


def scan(root, tools_dir):
    sys.path.insert(0, tools_dir)
    import hao_fat

    found = []
    checked = 0
    for base, dirs, names in os.walk(root, followlinks=False):
        # Local installer/diagnostic staging can leave copies beside Xcode
        # tools. They are not Xcode subprocesses and must not enter the embed.
        dirs[:] = [name for name in dirs if not name.startswith(".hao-")
                   and not os.path.islink(os.path.join(base, name))]
        for name in names:
            path = os.path.join(base, name)
            try:
                info = os.lstat(path)
                if stat.S_ISLNK(info.st_mode) or not stat.S_ISREG(info.st_mode):
                    continue
                if not info.st_mode & 0o111 or info.st_size < 4096:
                    continue
                if native_bootstrap(path):
                    continue
                with open(path, "rb") as stream:
                    magic = stream.read(4)
                    if magic not in (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf"):
                        continue
                    stream.seek(0)
                    data = stream.read()
                checked += 1
                if is_launchable_universal(data, hao_fat):
                    found.append(path)
            except (OSError, ValueError, struct.error):
                continue
    print(f"[universal-scan] inspected {checked} executable Mach-O files across {root}; "
          f"found {len(found)} universal LC_MAIN programs.", file=sys.stderr)
    return sorted(found)


def main(argv):
    if len(argv) != 3:
        print("Usage: list-xcode-universal-tools.py XCODE_CONTENTS HAO_TOOLS_DIRECTORY", file=sys.stderr)
        return 64
    for path in scan(argv[1], argv[2]):
        print(path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
