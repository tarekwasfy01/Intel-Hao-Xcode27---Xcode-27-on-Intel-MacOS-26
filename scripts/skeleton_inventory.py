"""Shared validation for generated Hao linker skeleton pairs."""
import hashlib
import json
from pathlib import Path
import struct


def image_key(path):
    digest = hashlib.sha256()
    with Path(path).open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def valid_pair(directory, key):
    """Reject incomplete or malformed linker output before reusing a cache."""
    try:
        directory = Path(directory)
        metadata = json.loads((directory / (key + ".json")).read_text())
        sections = metadata["sections"]
        if not isinstance(sections, list) or not sections:
            return False
        with (directory / (key + ".skel")).open("rb") as stream:
            header = stream.read(32)
            if len(header) != 32 or struct.unpack_from("<III", header) != (0xfeedfacf, 0x01000007, 3):
                return False
            stream.seek(0, 2)
            length = stream.tell()
            ncmds, command_size = struct.unpack_from("<II", header, 16)
            if command_size > length - 32 or ncmds > command_size // 8:
                return False
            stream.seek(32)
            commands = stream.read(command_size)
            actual = {}
            pos = 0
            for _ in range(ncmds):
                if pos + 8 > len(commands):
                    return False
                cmd, size = struct.unpack_from("<II", commands, pos)
                if size < 8 or pos + size > len(commands):
                    return False
                if cmd == 0x19:  # LC_SEGMENT_64
                    if size < 72:
                        return False
                    segment = commands[pos + 8:pos + 24].split(b"\0")[0].decode()
                    count = struct.unpack_from("<I", commands, pos + 64)[0]
                    if count > (size - 72) // 80:
                        return False
                    for index in range(count):
                        off = pos + 72 + 80 * index
                        name = commands[off:off + 16].split(b"\0")[0].decode()
                        section_size = struct.unpack_from("<Q", commands, off + 40)[0]
                        file_offset = struct.unpack_from("<I", commands, off + 48)[0]
                        actual[(segment, name)] = (file_offset, section_size)
                pos += size
            names, ranges = set(), []
            for segment, name, offset, size in sections:
                if not isinstance(segment, str) or not isinstance(name, str):
                    return False
                if type(offset) is not int or type(size) is not int:
                    return False
                if offset < 32 or size < 0 or offset + size > length or (segment, name) in names:
                    return False
                if actual.get((segment, name)) != (offset, size):
                    return False
                stream.seek(offset)
                remaining = size
                while remaining:
                    block = stream.read(min(remaining, 1024 * 1024))
                    if not block or any(block):
                        return False
                    remaining -= len(block)
                names.add((segment, name))
                if size:
                    ranges.append((offset, offset + size))
            ranges.sort()
            return all(a[1] <= b[0] for a, b in zip(ranges, ranges[1:]))
    except (OSError, ValueError, TypeError, KeyError, struct.error):
        return False
