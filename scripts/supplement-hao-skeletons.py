#!/usr/bin/env python3
"""Prepare missing linker skeletons before any Xcode image is modified."""
from concurrent.futures import ThreadPoolExecutor, as_completed
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from skeleton_inventory import image_key, valid_pair


def main():
    embed, stub, cache, source, paths, output = map(Path, sys.argv[1:])
    source, output = source.resolve(), output.resolve()
    missing = {}
    with paths.open() as stream:
        for line in stream:
            path = Path(line.rstrip("\n"))
            if not line.rstrip("\n"):
                continue
            with path.open("rb") as image:
                if image.read(4) not in (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf"):
                    continue
            key = image_key(path)
            if not valid_pair(source, key):
                missing.setdefault(key, path)
    if not missing:
        print(source)
        return
    output.mkdir(mode=0o700, parents=True, exist_ok=False)
    print(f"Preparing {len(missing)} missing host-local Hao skeleton(s).", file=sys.stderr)
    def generate(item):
        key, path = item
        with tempfile.TemporaryDirectory(prefix="hao-supplement-", dir=output.parent) as temp:
            result = subprocess.run(
                [sys.executable, str(embed), "--translate", "--keep-library-validation",
                 "--public-entitlements-only", "--x86-cache", str(cache), "--stub", str(stub),
                 "--bundle-runtime", "HaoRuntime", "--save-skeletons", str(output),
                 "--out", str(Path(temp) / "embedded"), str(path)],
                capture_output=True, text=True)
        if result.returncode or not valid_pair(output, key):
            return f"{path} ({key}): {result.stderr.strip()} {result.stdout.strip()}"
        return None

    # Each distinct image hash has its own output pair. The embedder publishes
    # files by atomic rename, so independent linker jobs can share this directory.
    try:
        workers = max(1, min(4, int(os.environ.get("HAO_SKELETON_JOBS", "2"))))
    except ValueError:
        raise SystemExit("HAO_SKELETON_JOBS must be an integer")
    failures = []
    with ThreadPoolExecutor(max_workers=workers) as pool:
        futures = [pool.submit(generate, item) for item in missing.items()]
        for future in as_completed(futures):
            failure = future.result()
            if failure:
                failures.append(failure)
    if failures:
        raise SystemExit("Cannot prepare host-local skeletons:\n" + "\n".join(failures))
    print(f"Prepared {len(missing)} host-local skeleton pairs.", file=sys.stderr)
    for entry in source.iterdir():
        if entry.is_file() and entry.suffix in (".skel", ".json") and entry.stem not in missing and not (output / entry.name).exists():
            (output / entry.name).symlink_to(entry)
    print(output)


if __name__ == "__main__":
    main()
