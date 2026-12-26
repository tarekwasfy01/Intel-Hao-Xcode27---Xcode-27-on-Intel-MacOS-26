#!/usr/bin/env python3
"""Inventory Mach-O slices in an Xcode bundle without changing files."""
import argparse
import collections
import json
import os
import struct
import sys

THIN = {b'\xce\xfa\xed\xfe': '<', b'\xcf\xfa\xed\xfe': '<',
        b'\xfe\xed\xfa\xce': '>', b'\xfe\xed\xfa\xcf': '>'}
FAT = {b'\xca\xfe\xba\xbe': ('>', False), b'\xbe\xba\xfe\xca': ('<', False),
       b'\xca\xfe\xba\xbf': ('>', True), b'\xbf\xba\xfe\xca': ('<', True)}
ARM64, X86_64 = 0x0100000c, 0x01000007
TYPES = {2: 'executable', 6: 'dylib', 8: 'bundle', 11: 'kext', 1: 'object'}
PLATFORMS = {1: 'macos', 2: 'ios', 3: 'tvos', 4: 'watchos', 5: 'bridgeos',
             6: 'maccatalyst', 7: 'ios-simulator', 8: 'tvos-simulator',
             9: 'watchos-simulator', 10: 'driverkit', 11: 'visionos',
             12: 'visionos-simulator'}


def slice_header(stream, offset, size):
    if offset < 0 or size < 28:
        return None
    stream.seek(offset)
    header = stream.read(min(size, 32))
    endian = THIN.get(header[:4])
    if not endian or len(header) < 28:
        return None
    cpu, subtype, kind = struct.unpack_from(endian + 'III', header, 4)
    return cpu, subtype, kind


def headers(path, size):
    with open(path, 'rb') as stream:
        magic = stream.read(4)
        if magic in THIN:
            h = slice_header(stream, 0, size)
            return [h] if h else []
        if magic not in FAT:
            return []
        endian, wide = FAT[magic]
        count_data = stream.read(4)
        if len(count_data) != 4:
            return []
        count = struct.unpack(endian + 'I', count_data)[0]
        if not 0 < count <= 64:
            return []
        width = 32 if wide else 20
        entries = stream.read(count * width)
        if len(entries) != count * width:
            return []
        result = []
        for i in range(count):
            cpu, subtype = struct.unpack_from(endian + 'II', entries, i * width)
            offset, length = struct.unpack_from(endian + ('QQ' if wide else 'II'), entries, i * width + 8)
            if offset + length > size:
                return []
            h = slice_header(stream, offset, length)
            if not h or h[0] != cpu:
                return []
            result.append(h)
        return result


def has_hao_main(path):
    """Check the Intel slice for Hao runtime loads or a self-contained guest."""
    with open(path, 'rb') as stream:
        magic = stream.read(4)
        offset, size = 0, os.path.getsize(path)
        if magic in FAT:
            endian, wide = FAT[magic]
            count = struct.unpack(endian + 'I', stream.read(4))[0]
            width = 32 if wide else 20
            if not 0 < count <= 64:
                return False
            entries = stream.read(count * width)
            for i in range(count):
                cpu = struct.unpack_from(endian + 'I', entries, i * width)[0]
                if cpu == X86_64:
                    offset, size = struct.unpack_from(endian + ('QQ' if wide else 'II'), entries, i * width + 8)
                    break
            else:
                return False
        stream.seek(offset)
        header = stream.read(32)
        if header[:4] != b'\xcf\xfa\xed\xfe' or len(header) != 32:
            return False
        count, length = struct.unpack_from('<II', header, 16)
        if count > 65536 or length > size - 32:
            return False
        end = offset + 32 + length
        for _ in range(count):
            pos = stream.tell()
            if pos + 8 > end:
                return False
            command, command_size = struct.unpack('<II', stream.read(8))
            if command_size < 8 or pos + command_size > end:
                return False
            if command == 0x19 and command_size >= 24 and stream.read(16).rstrip(b'\0') == b'__HAO_MAIN':
                return True
            if command & 0x7fffffff == 0xc and command_size >= 24:
                name_offset = struct.unpack('<I', stream.read(4))[0]
                if 24 <= name_offset < command_size:
                    stream.seek(pos + name_offset)
                    name = stream.read(command_size - name_offset).split(b'\0', 1)[0]
                    if name.endswith(b'/libhao.dylib'):
                        return True
            stream.seek(pos + command_size)
    return False


def build_platforms(path):
    """Read platform load commands from each slice without loading the image."""
    found = set()
    with open(path, 'rb') as stream:
        magic = stream.read(4)
        offsets = [0]
        if magic in FAT:
            endian, wide = FAT[magic]
            count = struct.unpack(endian + 'I', stream.read(4))[0]
            if not 0 < count <= 64:
                return []
            width = 32 if wide else 20
            entries = stream.read(count * width)
            offsets = [struct.unpack_from(endian + ('Q' if wide else 'I'), entries, i * width + 8)[0]
                       for i in range(count)]
        for offset in offsets:
            stream.seek(offset)
            header = stream.read(32)
            endian = THIN.get(header[:4])
            if not endian or len(header) < 28:
                continue
            count, length = struct.unpack_from(endian + 'II', header, 16)
            header_size = 32 if header[:4] in (b'\xcf\xfa\xed\xfe', b'\xfe\xed\xfa\xcf') else 28
            if count > 65536 or length > 16 * 1024 * 1024:
                continue
            pos, end = offset + header_size, offset + header_size + length
            for _ in range(count):
                if pos + 8 > end:
                    break
                stream.seek(pos)
                command, width = struct.unpack(endian + 'II', stream.read(8))
                if width < 8 or pos + width > end:
                    break
                if command == 0x32 and width >= 24:  # LC_BUILD_VERSION
                    platform = struct.unpack(endian + 'I', stream.read(4))[0]
                    found.add(PLATFORMS.get(platform, f'platform-{platform}'))
                elif command in (0x24, 0x25, 0x2f, 0x30):  # legacy minimum versions
                    found.add({0x24: 'macos', 0x25: 'ios', 0x2f: 'tvos', 0x30: 'watchos'}[command])
                pos += width
    return sorted(found)


def inventory(root):
    for base, dirs, names in os.walk(root, followlinks=False):
        dirs[:] = sorted(d for d in dirs if not os.path.islink(os.path.join(base, d)))
        for name in sorted(names):
            path = os.path.join(base, name)
            try:
                if os.path.islink(path) or not os.path.isfile(path):
                    continue
                slices = headers(path, os.path.getsize(path))
            except (OSError, OverflowError, struct.error) as exc:
                print(f'Cannot inspect {path}: {exc}', file=sys.stderr)
                continue
            if not slices:
                continue
            cpus = {h[0] for h in slices}
            kinds = sorted({TYPES.get(h[2], f'mach-type-{h[2]}') for h in slices})
            architecture = ('arm-and-intel' if ARM64 in cpus and X86_64 in cpus else
                            'arm-only' if ARM64 in cpus else
                            'intel-only' if X86_64 in cpus else 'other')
            try:
                embedded = X86_64 in cpus and 'executable' in kinds and has_hao_main(path)
                platforms = build_platforms(path)
            except (OSError, OverflowError, struct.error):
                embedded = False
                platforms = []
            yield {'path': os.path.relpath(path, root), 'architecture': architecture,
                   'types': kinds, 'cpu_types': sorted(cpus), 'hao_embedded': embedded,
                   'platforms': platforms}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('bundle', help='Xcode.app or Contents directory')
    parser.add_argument('--output', help='Write JSON inventory to this path')
    parser.add_argument('--verify-list', help='Verify that each executable in this path list has Hao loads')
    args = parser.parse_args()
    root = os.path.abspath(args.bundle)
    if not os.path.isdir(root):
        parser.error('bundle directory does not exist')
    if args.verify_list:
        with open(args.verify_list) as stream:
            paths = [line.rstrip('\n') for line in stream if line.rstrip('\n')]
        failures = []
        for path in paths:
            try:
                if not has_hao_main(path):
                    failures.append(path)
            except (OSError, OverflowError, struct.error):
                failures.append(path)
        if failures:
            for path in failures:
                print(f'Missing Hao load in Intel executable: {path}', file=sys.stderr)
            raise SystemExit(1)
        print(f'Verified Hao loads in {len(paths)} executable paths.')
        return
    records = list(inventory(root))
    counts = collections.Counter((r['architecture'], ','.join(r['types'])) for r in records)
    report = {'root': root, 'counts': {f'{a}/{t}': n for (a, t), n in sorted(counts.items())},
              'hao_embedded_executables': sum(r['hao_embedded'] for r in records),
              'images': records}
    if args.output:
        with open(args.output, 'w') as stream:
            json.dump(report, stream, indent=2)
            stream.write('\n')
    print(json.dumps({**report['counts'], 'hao_embedded_executables': report['hao_embedded_executables']}, indent=2))


if __name__ == '__main__':
    main()
