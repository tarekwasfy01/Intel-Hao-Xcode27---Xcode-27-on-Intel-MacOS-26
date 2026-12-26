#!/usr/bin/env python3
"""Package an exact previously tested Hao build as a diagnostic-only archive.

Passing macOS/iOS builds and reusing compatible Xcode skeletons do not validate
the compiled-in ABI tables against the current host dyld cache. This helper
preserves the test evidence but must never promote a legacy payload to a
release-eligible runtime.
"""
import argparse
import hashlib
import json
import pathlib
import shutil
import subprocess
import tarfile


def sha(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def exports(path):
    return set(subprocess.check_output(
        ["/usr/bin/nm", "-gjU", str(path)], text=True).split())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("base", "runtime-build", "output", "archive", "mac-log", "ios-log"):
        parser.add_argument("--" + arg, required=True, type=pathlib.Path)
    parser.add_argument("--runtime-sha256", required=True)
    args = parser.parse_args()
    base, build, out, archive = args.base, args.runtime_build, args.output, args.archive
    if out.exists() or archive.exists():
        parser.error("output and archive must be new paths")
    manifest = json.loads((base / "manifest.json").read_text())
    if sha(build / "libhao.dylib") != args.runtime_sha256:
        parser.error("runtime hash differs from the tested build")
    for rel in ("hao", "hao-stub", "front/stub.o"):
        if sha(build / rel) != sha(base / "bin" / rel):
            parser.error("incompatible skeleton input: " + rel)
    if sha(build / "libhao_identity.dylib") != sha(base / "lib/libhao_identity.dylib"):
        parser.error("incompatible identity library")
    if exports(base / "lib/libhao.dylib") != exports(build / "libhao.dylib"):
        parser.error("runtime export set differs from skeleton generation runtime")
    evidence = {}
    for platform, path in (("macos", args.mac_log), ("ios", args.ios_log)):
        if "** BUILD SUCCEEDED **" not in path.read_text(errors="replace"):
            parser.error(f"{platform} log has no successful build")
        evidence[platform] = {"log_sha256": sha(path)}
    shutil.copytree(base, out)
    for folder in ("bin", "lib"):
        for name in ("libhao.dylib", "libhao_swift_compat.dylib"):
            shutil.copy2(build / name, out / folder / name)
    inventory = {str(p.relative_to(out)): sha(p) for p in out.rglob("*")
                 if p.is_file() and p != out / "manifest.json"}
    manifest.update({
        "status": "diagnostic",
        "release_eligible": False,
        "compatible_with_host_cache": False,
        "abi_tables": {"host_cache_uuid": manifest["cache"]["uuid"],
                       "host_cache_validation": "legacy-unverified"},
        "legacy_tested_runtime": {"libhao_sha256": args.runtime_sha256,
                                  "build_evidence": evidence},
        "files_sha256": inventory,
        "artifact": {"filename": archive.name, "sha256": None, "url": None},
        "release_note": "Diagnostic archive of an exact previously tested legacy runtime. "
                        "ABI tables remain unverified against the target host cache; "
                        "not eligible for distribution or automatic runtime updates.",
    })
    (out / "manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
    with tarfile.open(archive, "w:gz") as package:
        package.add(out, arcname=".")
    manifest["artifact"]["sha256"] = sha(archive)
    archive.with_name(archive.name + ".manifest.json").write_text(
        json.dumps(manifest, indent=2, sort_keys=True) + "\n")
    print(archive)


if __name__ == "__main__":
    main()
