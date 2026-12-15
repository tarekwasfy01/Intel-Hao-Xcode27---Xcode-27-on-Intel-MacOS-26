#!/usr/bin/env python3
"""Small standard-library timeout wrapper for macOS test targets.

Supports ``timeout [-s SIGNAL] SECONDS COMMAND [ARGS...]``. The child runs in
its own process group so a timeout cannot leave compiler/test subprocesses
behind.
"""

from __future__ import annotations

import os
import signal
import subprocess
import sys


def main(argv: list[str]) -> int:
    if argv and argv[0] == "-s":
        if len(argv) < 4:
            print("usage: timeout.py [-s SIGNAL] SECONDS COMMAND [ARGS...]", file=sys.stderr)
            return 125
        signal_name, duration, command = argv[1], argv[2], argv[3:]
    else:
        if len(argv) < 2:
            print("usage: timeout.py [-s SIGNAL] SECONDS COMMAND [ARGS...]", file=sys.stderr)
            return 125
        signal_name, duration, command = "TERM", argv[0], argv[1:]
    try:
        sig = getattr(signal, "SIG" + signal_name.upper())
        seconds = float(duration)
    except (AttributeError, ValueError):
        print("timeout.py: invalid signal or duration", file=sys.stderr)
        return 125
    try:
        process = subprocess.Popen(command, start_new_session=True)
    except OSError as error:
        print(f"timeout.py: cannot start {command[0]}: {error}", file=sys.stderr)
        return 127
    try:
        return process.wait(timeout=seconds)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(process.pid, sig)
        except ProcessLookupError:
            pass
        process.wait()
        return 124


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
