#!/usr/bin/env python3
"""Queue eligible library paths for the existing per-user NullMoth worker."""
import argparse
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--work", type=Path, default=Path.home() / "Library/Application Support/Intel-Hao-Xcode27")
parser.add_argument("--xcode", type=Path)
parser.add_argument("--xcode-only", action="store_true", help="omit system framework roots")
args = parser.parse_args()
root = Path(__file__).resolve().parent
work = args.work
if args.xcode:
    xcode = args.xcode.resolve()
else:
    marker = work / "embedded-xcode-path"
    with marker.open() as stream:
        xcode = Path(stream.readline().strip()).resolve()
if not (xcode / "Contents/Developer").is_dir():
    raise SystemExit("Selected Xcode bundle is unavailable.")
queue = work / "nullmoth-prewarm-queue"
queue.mkdir(parents=True, exist_ok=True, mode=0o700)
roots = [xcode / "Contents"]
if not args.xcode_only:
    roots.extend([Path("/Library/Developer/PrivateFrameworks"),
                  Path("/System/Library/PrivateFrameworks"), Path("/System/Library/Frameworks"),
                  Path("/usr/lib"), Path("/Library/Apple")])
count = 0
for directory in roots:
    if not directory.is_dir():
        continue
    print(f"[NullMoth] Scanning {directory}", flush=True)
    with tempfile.TemporaryFile() as output:
        subprocess.run([sys.executable, "-B", str(root / "scan-arm-only-dylibs.py"),
                        "--null", "--host-only", str(directory)], stdout=output, check=True)
        output.seek(0)
        pending = b""
        while chunk := output.read(65536):
            records = (pending + chunk).split(b"\0")
            pending = records.pop()
            for path in records:
                if not path or b"\n" in path:
                    continue
                name = hashlib.sha256(path).hexdigest() + ".tsv"
                # Publish complete records atomically. The worker may consume
                # an entry as soon as it appears in the queue.
                with tempfile.NamedTemporaryFile(dir=work) as stream:
                    stream.write(path + b"\n")
                    stream.flush()
                    try:
                        os.link(stream.name, queue / name)
                    except FileExistsError:
                        continue
                count += 1
print(f"[NullMoth] Queued {count} library paths for background preparation.", flush=True)
