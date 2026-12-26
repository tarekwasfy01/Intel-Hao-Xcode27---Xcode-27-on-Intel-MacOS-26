#!/usr/bin/env python3
"""Compile SwiftPM manifests for the real Intel host with a native toolchain."""
import os
from pathlib import Path
import sys


def manifest_args(args, native, guest):
    sdk = native / "Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
    if not sdk.is_dir():
        sdk = native / "SDKs/MacOSX.sdk"  # Command Line Tools
    swift_resources = native / "Toolchains/XcodeDefault.xctoolchain/usr/lib/swift"
    if not swift_resources.is_dir():
        swift_resources = native / "usr/lib/swift"
    result = []
    i = 0
    while i < len(args):
        arg = args[i]
        if arg in ("-sdk", "-target", "-resource-dir") and i + 1 < len(args):
            value = {"-sdk": str(sdk), "-target": "x86_64-apple-macosx14.0",
                     "-resource-dir": str(swift_resources)}[arg]
            result.extend((arg, value))
            i += 2
            continue
        # ManifestAPI, its rpath and host plugin paths must match the compiler.
        if guest and str(arg).startswith(str(guest) + "/"):
            toolchain = str(guest / "Toolchains/XcodeDefault.xctoolchain")
            native_toolchain = native / "Toolchains/XcodeDefault.xctoolchain"
            if not native_toolchain.is_dir() and arg.startswith(toolchain + "/"):
                arg = str(native) + arg[len(toolchain):]
            else:
                arg = arg.replace(str(guest), str(native), 1)
        result.append(arg)
        i += 1
    if "-target" not in result and not any(a in result for a in ("-version", "-print-target-info", "--version")):
        result.extend(("-target", "x86_64-apple-macosx14.0"))
    if "-sdk" not in result and not any(a in result for a in ("-version", "-print-target-info", "--version")):
        result.extend(("-sdk", str(sdk)))
    return result


def main():
    native = Path(os.environ.get("INTEL_HAO_MANIFEST_DEVELOPER_DIR", ""))
    if not native.is_absolute():
        sys.exit("Set INTEL_HAO_MANIFEST_DEVELOPER_DIR to a native Intel developer directory")
    compiler = native / "Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc"
    if not compiler.is_file():
        compiler = native / "usr/bin/swiftc"
    if not compiler.is_file():
        sys.exit("Native Swift compiler not found: " + str(compiler))
    guest = Path(os.environ["INTEL_HAO_GUEST_DEVELOPER_DIR"]) if os.environ.get("INTEL_HAO_GUEST_DEVELOPER_DIR") else None
    env = os.environ.copy()
    env["DEVELOPER_DIR"] = str(native)
    for key in ("SWIFT_EXEC", "SWIFT_EXEC_MANIFEST", "DYLD_INSERT_LIBRARIES"):
        env.pop(key, None)
    os.execve(compiler, [str(compiler), *manifest_args(sys.argv[1:], native, guest)], env)


if __name__ == "__main__":
    main()
