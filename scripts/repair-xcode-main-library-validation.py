#!/usr/bin/env python3
"""Restore the explicit LV flag on an ad-hoc Hao Xcode entry point.

Preserve the Hao-sealed special slots and the ARM slice. Only an existing
ad-hoc CodeDirectory is eligible; callers must verify the resulting signature.
"""
import argparse
import os
import struct
from pathlib import Path


def corrected(data):
    b = bytearray(data)
    if b[:4] != bytes.fromhex("cafebabe"):
        raise ValueError("expected a fat32 Xcode executable")
    count = struct.unpack_from(">I", b, 4)[0]
    if count > 32 or 8 + count * 20 > len(b):
        raise ValueError("invalid fat header")
    found = False
    for i in range(count):
        cpu, _, start, size, _ = struct.unpack_from(">IIIII", b, 8 + i * 20)
        if cpu != 0x01000007:
            continue
        if found or start + size > len(b):
            raise ValueError("invalid Intel slice")
        found = True
        m = b[start:start + size]
        if m[:4] != bytes.fromhex("cffaedfe"):
            raise ValueError("invalid Intel Mach-O")
        ncmds, cmdsize = struct.unpack_from("<II", m, 16)
        pos, end = 32, 32 + cmdsize
        if end > len(m) or ncmds > cmdsize // 8:
            raise ValueError("invalid load commands")
        sig = None
        for _ in range(ncmds):
            if pos + 8 > end:
                raise ValueError("truncated load command")
            cmd, length = struct.unpack_from("<II", m, pos)
            if length < 8 or pos + length > end:
                raise ValueError("invalid load command")
            if cmd == 0x1d:
                if sig is not None or length < 16:
                    raise ValueError("invalid signature command")
                sig = struct.unpack_from("<II", m, pos + 8)
            pos += length
        if sig is None:
            raise ValueError("missing signature")
        off, length = sig
        if off + length > len(m) or length < 12:
            raise ValueError("invalid signature range")
        magic, total, entries = struct.unpack_from(">III", m, off)
        if magic != 0xfade0cc0 or total > length or 12 + entries * 8 > total:
            raise ValueError("invalid signature blob")
        dirs = []
        for j in range(entries):
            typ, rel = struct.unpack_from(">II", m, off + 12 + j * 8)
            if typ == 0x10000:
                # codesign emits an empty CMS wrapper for ad-hoc signatures.
                if rel + 8 > total or struct.unpack_from(">II", m, off + rel) != (0xfade0b01, 8):
                    raise ValueError("refusing a CMS-signed executable")
            if typ == 0 or 0x1000 <= typ < 0x1006:
                if rel + 16 > total:
                    raise ValueError("invalid CodeDirectory")
                cmagic, clen, _, flags = struct.unpack_from(">IIII", m, off + rel)
                if cmagic != 0xfade0c02 or clen < 16 or rel + clen > total or not flags & 2:
                    raise ValueError("expected an ad-hoc CodeDirectory")
                dirs.append((start + off + rel + 12, flags))
        if not dirs:
            raise ValueError("no CodeDirectory")
        for pos, flags in dirs:
            struct.pack_into(">I", b, pos, flags | 0x2000)
    if not found:
        raise ValueError("no Intel slice")
    return bytes(b)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("executable", type=Path)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    original = args.executable.read_bytes()
    result = corrected(original)
    if args.output:
        # Never overwrite the source or an existing file.
        with args.output.open("xb") as f:
            f.write(result)
        os.chmod(args.output, 0o755)
    print("Explicit library validation already present." if result == original else
          "Explicit library validation added." if args.output else
          "Explicit library validation is missing (dry run).")
