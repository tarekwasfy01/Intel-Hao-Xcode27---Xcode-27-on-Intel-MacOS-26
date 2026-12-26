#!/usr/bin/env python3
"""Filter xcodes' cached release list to the Intel-compatible Xcode variant.

xcodes currently lists duplicate entries for some releases (Apple Silicon and
Universal) but its download command resolves the first matching version. On an
Intel host that can select the ARM-only XIP. Keep the matching Universal entry
for the requested version in xcodes' cache before calling `xcodes download`.
"""
from __future__ import annotations

import json
import os
import pathlib
import sys
import tempfile


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: select-xcodes-architecture.py CACHE_JSON VERSION", file=sys.stderr)
        return 64
    cache = pathlib.Path(sys.argv[1])
    requested = sys.argv[2]
    if not cache.is_file():
        print(f"xcodes release cache is missing: {cache}", file=sys.stderr)
        return 69

    try:
        entries = json.loads(cache.read_text(encoding="utf-8"))
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        print(f"cannot read xcodes release cache: {exc}", file=sys.stderr)
        return 65
    if not isinstance(entries, list):
        print("xcodes release cache has an unexpected format", file=sys.stderr)
        return 65

    def version_of(entry: object) -> str:
        if not isinstance(entry, dict):
            return ""
        identifier = entry.get("xcodeID")
        if not isinstance(identifier, dict):
            return ""
        value = identifier.get("version")
        return value if isinstance(value, str) else ""

    # Match the requested release prefix while preserving the full build ID;
    # e.g. 26.5 matches 26.5.0+17F42 but not 26.50.
    matches = [
        e for e in entries
        if version_of(e).startswith(requested + ".")
        and "-" not in version_of(e).split("+", 1)[0]
    ]
    if not matches:
        matches = [e for e in entries if version_of(e) == requested]
    intel = [
        e for e in matches
        if isinstance(e, dict)
        and isinstance(e.get("architectures"), list)
        and "x86_64" in e["architectures"]
    ]
    if not intel:
        print(f"No x86_64/Universal Xcode {requested} entry exists in the xcodes cache", file=sys.stderr)
        return 69
    if len(intel) == len(matches):
        print(f"Xcode {requested} cache entries already support x86_64")
        return 0

    # Keep every unrelated release intact, and replace only duplicate variants
    # of this exact Xcode release with its x86_64-capable entry or entries.
    matching_ids = {version_of(e) for e in matches}
    filtered: list[object] = []
    inserted = False
    for entry in entries:
        if version_of(entry) in matching_ids:
            if not inserted:
                filtered.extend(intel)
                inserted = True
            continue
        filtered.append(entry)

    backup = cache.with_suffix(cache.suffix + ".pre-intel-architecture")
    if not backup.exists():
        try:
            backup.write_bytes(cache.read_bytes())
        except OSError as exc:
            print(f"cannot preserve original xcodes release cache: {exc}", file=sys.stderr)
            return 73
    fd, temporary = tempfile.mkstemp(prefix=cache.name + ".", suffix=".tmp", dir=cache.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as output:
            json.dump(filtered, output, separators=(",", ":"))
            output.write("\n")
        os.chmod(temporary, cache.stat().st_mode & 0o777)
        os.replace(temporary, cache)
    except OSError as exc:
        try:
            os.unlink(temporary)
        except OSError:
            pass
        print(f"cannot write Intel-filtered xcodes cache: {exc}", file=sys.stderr)
        return 73

    print(f"Selected the Universal x86_64 Xcode {requested} archive in the xcodes release cache")
    print(f"Original cache preserved at: {backup}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
