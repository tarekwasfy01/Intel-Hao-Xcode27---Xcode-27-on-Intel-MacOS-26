#!/usr/bin/env python3
"""Quickly enumerate ARM-only Mach-O dylibs without spawning lipo per file.

The scanner reads only Mach-O headers. It does not modify inputs. With --null,
candidate paths are emitted as NUL-delimited records on stdout and a summary
is written to stderr. --host-only excludes known non-macOS build platforms.
"""

from __future__ import annotations

import os
import importlib.util
import struct
import sys
from pathlib import Path

MH_DYLIB = 6
CPU_TYPE_X86 = 7
CPU_TYPE_X86_64 = 0x01000007
CPU_TYPE_ARM = 12
CPU_TYPE_ARM64 = 0x0100000C

THIN = {
    b"\xce\xfa\xed\xfe": ("<", False),  # MH_MAGIC
    b"\xcf\xfa\xed\xfe": ("<", True),   # MH_MAGIC_64
    b"\xfe\xed\xfa\xce": (">", False),  # MH_CIGAM
    b"\xfe\xed\xfa\xcf": (">", True),   # MH_CIGAM_64
}
FAT = {
    b"\xca\xfe\xba\xbe": (">", False),
    b"\xbe\xba\xfe\xca": ("<", False),
    b"\xca\xfe\xba\xbf": (">", True),
    b"\xbf\xba\xfe\xca": ("<", True),
}


def header_at(stream, offset=0):
    stream.seek(offset)
    header = stream.read(32)
    magic = header[:4]
    if magic not in THIN:
        return None
    endian, is64 = THIN[magic]
    if len(header) < 32 or struct.unpack_from(endian + "I", header, 12)[0] != MH_DYLIB:
        return None
    cputype = struct.unpack_from(endian + "I", header, 4)[0]
    return cputype, is64


def dylib_arches(path):
    try:
        with open(path, "rb") as stream:
            magic = stream.read(4)
            if magic in THIN:
                result = header_at(stream)
                if result is None:
                    return set()
                return {result[0]}
            if magic not in FAT:
                return set()
            endian, is64 = FAT[magic]
            count_raw = stream.read(4)
            if len(count_raw) != 4:
                return set()
            count = struct.unpack(endian + "I", count_raw)[0]
            if count == 0 or count > 64:
                return set()
            entry_size = 32 if is64 else 20
            result = set()
            # header_at seeks into a slice. Read the entire fat architecture
            # table first so subsequent entries are not read from that slice.
            entries = stream.read(count * entry_size)
            if len(entries) != count * entry_size:
                return set()
            for index in range(count):
                entry = entries[index * entry_size:(index + 1) * entry_size]
                cputype = struct.unpack_from(endian + "I", entry, 0)[0]
                offset = struct.unpack_from(endian + ("Q" if is64 else "I"), entry, 8)[0]
                thin = header_at(stream, offset)
                if thin is None or thin[0] != cputype:
                    return set()
                result.add(cputype)
            return result
    except (OSError, OverflowError, struct.error):
        return set()


def eligible_path(path: Path) -> bool:
    # Mach-O dylibs may be extensionless, including framework binaries and
    # private tool dependencies. The header determines eligibility.
    return not path.is_symlink() and path.is_file()


def main(argv):
    roots = [Path(arg) for arg in argv if arg not in ("--null", "--host-only")]
    null_output = "--null" in argv
    host_only = "--host-only" in argv
    if host_only:
        sys.dont_write_bytecode = True
        spec = importlib.util.spec_from_file_location(
            "hao_inventory", Path(__file__).with_name("inventory-xcode-mach-o.py"))
        inventory = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(inventory)
    found = scanned = 0
    out = sys.stdout.buffer
    for root in roots:
        if not root.is_dir():
            continue
        for directory, _, filenames in os.walk(root, followlinks=False):
            base = Path(directory)
            for filename in filenames:
                path = base / filename
                if not eligible_path(path):
                    continue
                archs = dylib_arches(path)
                if archs:
                    scanned += 1
                if (CPU_TYPE_ARM in archs or CPU_TYPE_ARM64 in archs) and not (
                    CPU_TYPE_X86 in archs or CPU_TYPE_X86_64 in archs
                ):
                    if host_only:
                        try:
                            platforms = set(inventory.build_platforms(path))
                        except (OSError, OverflowError, struct.error):
                            platforms = set()
                        # Unknown platform metadata stays eligible for diagnosis.
                        # SDK and simulator binaries are target artifacts.
                        if platforms and not platforms.intersection({"macos", "maccatalyst"}):
                            continue
                    out.write(os.fsencode(path))
                    out.write(b"\0" if null_output else b"\n")
                    found += 1
    print(f"[Mach-O scan] inspected {scanned} dylib paths; {found} ARM-only candidates found.", file=sys.stderr)


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except BrokenPipeError:
        # A caller may intentionally stop a broad scan between candidates.
        # Avoid a noisy traceback; already published providers remain valid.
        try:
            sys.stdout.close()
        except OSError:
            pass
        raise SystemExit(0)
