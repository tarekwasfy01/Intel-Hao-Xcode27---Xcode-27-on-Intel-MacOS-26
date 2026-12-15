#!/usr/bin/env python3
"""Capture a short privileged sample of the ibtoold launched by ibtool.

Usage: python3 diagnose-ibtoold-sample.py Xcode.app libhao.dylib GUEST_ROOT
Only the selected ibtool process group is terminated after the capture.
Run as the logged-in user; this script requests sudo only for `sample(1)`.
"""

from __future__ import annotations

import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile
import time


def main() -> int:
    if os.geteuid() == 0:
        print(
            "Do not run this diagnostic with sudo. Run it as your logged-in user; "
            "the script requests administrator authorization only for sample(1).",
            file=sys.stderr,
        )
        return 77
    if len(sys.argv) != 4:
        print(f"Usage: {Path(sys.argv[0]).name} Xcode.app libhao.dylib GUEST_ROOT", file=sys.stderr)
        return 64

    bundle, runtime, guest = (Path(arg).expanduser().resolve(strict=True) for arg in sys.argv[1:])
    ibtool = bundle / "Contents/Developer/usr/bin/ibtool"
    if not ibtool.is_file():
        print(f"Missing ibtool: {ibtool}", file=sys.stderr)
        return 69

    # sample(1) needs task-port access to this process on current macOS builds.
    # Cache one authorization for the sample command; never run ibtool as root.
    auth = subprocess.run(["/usr/bin/sudo", "-v"])
    if auth.returncode:
        return auth.returncode

    log_dir = Path(tempfile.mkdtemp(prefix="hao-ibtoold-sample-"))
    stderr_path = log_dir / "ibtool.stderr"
    sample_path = log_dir / "ibtoold.sample.txt"
    env = os.environ.copy()
    env.update({
        "DEVELOPER_DIR": str(bundle / "Contents/Developer"),
        "HAO_GUEST_ROOT": str(guest),
        "DYLD_INSERT_LIBRARIES": str(runtime),
        "INTEL_HAO_JSC_USE_JIT": "0",
        "HAO_XCODE27_IBTOOL_COMPAT": "1",
        "HAO_NULLMOTH_ENABLE_PROVIDERS": "0",
        "HAO_NULLMOTH_PREFER_PROVIDER": "0",
        "HAO_VERBOSE": "1",
    })

    with stderr_path.open("wb") as stderr:
        child = subprocess.Popen(
            ["/usr/bin/arch", "-x86_64", str(ibtool), "--version", "--output-format", "xml1"],
            env=env, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
            stderr=stderr, start_new_session=True,
        )
        deadline = time.monotonic() + 30
        service_pid: str | None = None
        while time.monotonic() < deadline and child.poll() is None:
            time.sleep(0.25)
            log_text = stderr_path.read_text(errors="replace")
            matches = re.findall(r"hao\[ibtoold:(\d+)\]", log_text)
            if matches:
                service_pid = matches[-1]
                break

        try:
            if service_pid:
                print(f"Sampling ibtoold PID {service_pid}; this may take 5 seconds.", flush=True)
                sample = subprocess.run(
                    ["/usr/bin/sudo", "-n", "/usr/bin/sample", service_pid, "5", "-file", str(sample_path)],
                    capture_output=True, text=True, timeout=12,
                )
                if sample.returncode:
                    print(sample.stderr.strip() or f"sample exited {sample.returncode}", file=sys.stderr)
            else:
                print("ibtoold did not announce a PID before the 30-second limit.", file=sys.stderr)
        finally:
            if child.poll() is None:
                try:
                    os.killpg(child.pid, signal.SIGTERM)
                    child.wait(timeout=3)
                except (ProcessLookupError, subprocess.TimeoutExpired):
                    try:
                        os.killpg(child.pid, signal.SIGKILL)
                    except ProcessLookupError:
                        pass
                    child.wait()

    print(f"ibtool exit: {child.returncode}")
    print(f"ibtool log: {stderr_path}")
    if sample_path.is_file():
        print(f"ibtoold sample: {sample_path}")
    return 0 if sample_path.is_file() else 1


if __name__ == "__main__":
    raise SystemExit(main())
