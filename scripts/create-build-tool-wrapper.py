#!/usr/bin/env python3
"""Create a per-build tool wrapper that also works when Xcode uses env -i."""
import argparse
import os
from pathlib import Path
import shlex
import tempfile


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--directory", required=True)
    parser.add_argument("--tool", choices=("actool", "ibtool"), required=True)
    parser.add_argument("--scripts", required=True)
    parser.add_argument("--setting", action="append", default=[])
    args = parser.parse_args()
    allowed = {"INTEL_HAO_ACTOOL", "INTEL_HAO_ASSET_VERSION_CACHE", "HAO_GUEST_ROOT",
               "INTEL_HAO_JSC_USE_JIT", "INTEL_HAO_NATIVE_IB_DEVELOPER_DIR",
               "INTEL_HAO_TRANSLATED_IBTOOL", "INTEL_HAO_TRANSLATED_IB_RUNTIME", "INTEL_HAO_NATIVE_ACTOOL",
               "INTEL_HAO_NULLMOTH_EXECUTABLES"}
    lines = ["#!/bin/bash", "set -eu"]
    for setting in args.setting:
        key, sep, value = setting.partition("=")
        if not sep or key not in allowed:
            parser.error("unsupported setting")
        lines.append(f"export {key}={shlex.quote(value)}")
    lines.append("exec " + shlex.quote(str(Path(args.scripts).resolve() / args.tool)) + ' "$@"')
    directory = Path(args.directory)
    directory.mkdir(parents=True, exist_ok=True, mode=0o700)
    # Xcode identifies the tool's version format by its exact basename.
    tool_directory = Path(tempfile.mkdtemp(prefix=args.tool + "-", dir=directory))
    path = str(tool_directory / args.tool)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o700)
    with os.fdopen(fd, "w") as f:
        f.write("\n".join(lines) + "\n")
    os.chmod(path, 0o700)
    print(path)


if __name__ == "__main__":
    main()
