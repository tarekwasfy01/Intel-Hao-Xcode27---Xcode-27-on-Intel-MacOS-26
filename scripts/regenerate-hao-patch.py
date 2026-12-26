#!/usr/bin/env python3
"""Recreate the integration patch from a clean upstream Git revision.

Usage: regenerate-hao-patch.py /path/to/hao-upstream COMMIT
Only tracked and non-ignored project source files are included. The temporary
checkout is isolated from the working tree and the upstream repository.
"""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
source = root / "source/hao-runtime"
upstream, revision = sys.argv[1:]

def git(directory, *args):
    return subprocess.check_output(["git", "-C", str(directory), *args])

files = git(root, "ls-files", "-z", "--cached", "--others", "--exclude-standard",
            "--", "source/hao-runtime").split(b"\0")
with tempfile.TemporaryDirectory(prefix="hao-patch-", dir="/private/tmp") as tmp:
    checkout = Path(tmp) / "checkout"
    subprocess.run(["git", "clone", "--quiet", "--no-hardlinks", "--no-checkout",
                    str(Path(upstream).resolve()), str(checkout)], check=True)
    subprocess.run(["git", "-C", str(checkout), "checkout", "--quiet", "--detach",
                    revision], check=True)
    for path in checkout.iterdir():
        if path.name == ".git":
            continue
        if path.is_dir() and not path.is_symlink():
            shutil.rmtree(path)
        else:
            path.unlink()
    prefix = b"source/hao-runtime/"
    for entry in files:
        if not entry.startswith(prefix):
            continue
        relative = os.fsdecode(entry[len(prefix):])
        src, dst = source / relative, checkout / relative
        if not src.exists() and not src.is_symlink():
            continue
        dst.parent.mkdir(parents=True, exist_ok=True)
        if src.is_symlink():
            dst.symlink_to(os.readlink(src))
        else:
            shutil.copy2(src, dst)
    subprocess.run(["git", "-C", str(checkout), "add", "-A", "-f"], check=True)
    patch = git(checkout, "diff", "--cached", "--binary", "--full-index", "HEAD")
    destination = root / "patches/hao-runtime/xcode27-tahoe.patch"
    destination.write_bytes(patch)
    print(f"Wrote {len(patch)} bytes to {destination}")
