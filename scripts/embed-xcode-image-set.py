#!/usr/bin/env python3
"""Embed one scanned Xcode image set without processing hard links twice.

hao-embed --in-place keeps the source inode, so embedding one hard-linked path
also changes every alias. The caller supplies the path list produced by
hao-embed --scan or list-xcode-universal-tools.sh.
"""
import argparse
import concurrent.futures
import os
import shutil
import subprocess
import sys
import tempfile


def embed_command(args, relative_runtime):
    # The same validation policy applies to ARM-only helpers and universal
    # tools. Some helpers launch XPC children even when they have no Intel slice.
    command = [sys.executable, args.embed, "--in-place", "--stub", args.stub,
               "--bundle-runtime", relative_runtime, "--skeletons", args.skeletons,
               "--public-entitlements-only", "--keep-library-validation", "--translate"]
    if args.x86_cache:
        command += ["--x86-cache", args.x86_cache]
    return command


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--x86-cache", help="exact host dyld cache file selected for this Hao payload")
    parser.add_argument("--translate", action="store_true")
    parser.add_argument("embed")
    parser.add_argument("stub")
    parser.add_argument("skeletons")
    parser.add_argument("runtime")
    parser.add_argument("listfile")
    args = parser.parse_args()

    groups = {}
    with open(args.listfile, encoding="utf-8") as stream:
        for raw in stream:
            path = raw.rstrip("\n")
            if not path:
                continue
            path = os.path.abspath(path)
            if os.path.islink(path) or not os.path.isfile(path):
                raise SystemExit(f"Refusing a missing or symbolic-link Xcode image: {path}")
            stat = os.stat(path)
            rel = os.path.relpath(args.runtime, os.path.dirname(path))
            group = groups.setdefault((stat.st_dev, stat.st_ino), {})
            group[path] = rel

    tasks = []
    split_count = 0
    for aliases in groups.values():
        relpaths = set(aliases.values())
        if len(relpaths) == 1:
            # One in-place call changes every hard link to this inode.
            tasks.append((next(iter(aliases.items())),))
            continue

        # A single inode cannot contain two different @loader_path runtime
        # paths. Split these aliases before any embedding so each executable
        # gets a stub with the path that is valid from its own directory.
        for path, rel in aliases.items():
            directory = os.path.dirname(path)
            fd, temporary = tempfile.mkstemp(prefix=".hao-image-", dir=directory)
            os.close(fd)
            try:
                shutil.copy2(path, temporary, follow_symlinks=False)
                os.replace(temporary, path)
            except BaseException:
                try:
                    os.unlink(temporary)
                except OSError:
                    pass
                raise
            tasks.append(((path, rel),))
            split_count += 1

    def embed_one(task):
        (path, rel), = task
        command = embed_command(args, rel)
        result = subprocess.run(command + [path], capture_output=True, text=True)
        if result.returncode:
            detail = result.stderr.strip() or result.stdout.strip() or f"exit {result.returncode}"
            raise RuntimeError(f"{path}: {detail}")
        if not any(line.startswith(("ok\t", "translated\t")) for line in result.stdout.splitlines()):
            raise RuntimeError(f"{path}: Hao did not embed this image: {result.stdout.strip()}")
        check = subprocess.run(
            ["/usr/bin/codesign", "-d", "--arch", "x86_64", "--entitlements", "-", "--xml", path],
            capture_output=True,
        )
        blob = check.stdout
        start = blob.find(b"<?xml")
        if check.returncode or start < 0:
            raise RuntimeError(f"{path}: generated Intel stub has no readable entitlement plist")
        import plistlib
        entitlements = plistlib.loads(blob[start:])
        if entitlements.get("com.apple.security.cs.disable-library-validation"):
            raise RuntimeError(f"{path}: generated Intel stub has DisableLV; Xcode tools that launch XPC children must retain library validation")
        if not entitlements.get("com.apple.security.cs.allow-jit"):
            raise RuntimeError(f"{path}: generated Intel stub lacks Hao's allow-jit entitlement")
        restricted = [key for key in entitlements
                      if not key.startswith("com.apple.security.") or ".private." in key]
        if restricted:
            raise RuntimeError(f"{path}: generated Intel stub still claims restricted entitlements: "
                               + ", ".join(sorted(restricted)))
        return result.stdout.strip()

    jobs = max(1, int(os.environ.get("INTEL_HAO_EMBED_JOBS", "12")))
    total = len(tasks)
    print(f"[embedding] Starting {total} image groups with {jobs} workers.", file=sys.stderr, flush=True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
        futures = [pool.submit(embed_one, task) for task in tasks]
        for completed, future in enumerate(concurrent.futures.as_completed(futures), 1):
            output = future.result()
            if output:
                print(output, file=sys.stderr, flush=True)
            print(f"[embedding] {completed}/{total} ({100 * completed // total}%)",
                  file=sys.stderr, flush=True)
    if split_count:
        print(f"Split {split_count} hard-linked images with different Hao runtime paths.", file=sys.stderr)
    print(len(tasks))


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"Xcode image embedding failed: {exc}", file=sys.stderr)
        raise SystemExit(1)
