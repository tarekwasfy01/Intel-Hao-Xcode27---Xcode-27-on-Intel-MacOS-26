#!/usr/bin/env python3
"""List macOS ARM64 executable images in an Xcode bundle as NUL records."""
import importlib.util
import os
import stat
import struct
import sys
from pathlib import Path

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location(
    "inventory", Path(__file__).with_name("inventory-xcode-mach-o.py"))
inventory = importlib.util.module_from_spec(spec)
spec.loader.exec_module(inventory)

if len(sys.argv) != 2 or not os.path.isdir(sys.argv[1]):
    raise SystemExit("Usage: scan-arm-xcode-executables.py Xcode.app/Contents")
count = 0
for base, dirs, names in os.walk(sys.argv[1], followlinks=False):
    dirs[:] = sorted(d for d in dirs if not os.path.islink(os.path.join(base, d)))
    for name in sorted(names):
        path = os.path.join(base, name)
        try:
            info = os.lstat(path)
            if not stat.S_ISREG(info.st_mode) or not info.st_mode & 0o111:
                continue
            slices = inventory.headers(path, info.st_size)
            if not any(cpu == inventory.ARM64 and kind == 2 for cpu, _, kind in slices):
                continue
            platforms = inventory.build_platforms(path)
            if platforms and not set(platforms).intersection({"macos", "maccatalyst"}):
                continue
        except (OSError, OverflowError, struct.error):
            continue
        sys.stdout.buffer.write(os.fsencode(path) + b"\0")
        count += 1
print(f"[NullMoth] Found {count} ARM64 host executable images.", file=sys.stderr)
