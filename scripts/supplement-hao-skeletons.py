#!/usr/bin/env python3
"""Prepare missing linker skeletons before any Xcode image is modified."""
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def main():
    embed, stub, cache, source, paths, output = map(Path, sys.argv[1:])
    source, output = source.resolve(), output.resolve()
    missing = {}
    with paths.open() as stream:
        for line in stream:
            path = Path(line.rstrip("\n"))
            if not line.rstrip("\n"):
                continue
            data = path.read_bytes()
            if data[:4] not in (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf"):
                continue
            key = hashlib.sha256(data).hexdigest()
            if not all((source / (key + suffix)).is_file() for suffix in (".skel", ".json")):
                missing.setdefault(key, path)
    if not missing:
        print(source)
        return
    output.mkdir(mode=0o700, parents=True, exist_ok=False)
    print(f"Preparing {len(missing)} missing host-local Hao skeleton(s).", file=sys.stderr)
    for key, path in missing.items():
        with tempfile.TemporaryDirectory(prefix="hao-supplement-", dir=output.parent) as temp:
            result = subprocess.run(
                [sys.executable, str(embed), "--translate", "--keep-library-validation",
                 "--public-entitlements-only", "--x86-cache", str(cache), "--stub", str(stub),
                 "--bundle-runtime", "HaoRuntime", "--save-skeletons", str(output),
                 "--out", str(Path(temp) / "embedded"), str(path)],
                capture_output=True, text=True)
        if result.returncode or not all((output / (key + suffix)).is_file() for suffix in (".skel", ".json")):
            raise SystemExit(f"Cannot prepare skeleton for {path} ({key}): "
                             f"{result.stderr.strip()} {result.stdout.strip()}")
    for entry in source.iterdir():
        if entry.is_file() and entry.suffix in (".skel", ".json") and not (output / entry.name).exists():
            (output / entry.name).symlink_to(entry)
    print(output)


if __name__ == "__main__":
    main()
