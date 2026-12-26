#!/usr/bin/env python3
"""Select translated Interface Builder or an explicitly configured native fallback.

The probe only requests the version. Never retry a compilation that may have
already written outputs. A successful probe does not guarantee storyboard support.
"""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time


def identity(path):
    stat = Path(path).stat()
    return [str(Path(path).resolve()), stat.st_size, stat.st_mtime_ns]


def main():
    translated = os.environ["INTEL_HAO_TRANSLATED_IBTOOL"]
    runtime = os.environ["INTEL_HAO_TRANSLATED_IB_RUNTIME"]
    native_dir = os.environ["INTEL_HAO_NATIVE_IB_DEVELOPER_DIR"]
    native = str(Path(native_dir) / "usr/bin/ibtool")
    timeout = max(2, min(60, int(os.environ.get("INTEL_HAO_IB_PROBE_TIMEOUT", "12"))))
    key = hashlib.sha256(json.dumps([
        identity(translated), identity(runtime), identity(native),
        subprocess.check_output(["/usr/bin/sw_vers", "-buildVersion"], text=True).strip(),
        os.environ.get("HAO_GUEST_ROOT", ""), timeout, 1,
    ], sort_keys=True).encode()).hexdigest()
    cache = Path(os.environ.get("INTEL_HAO_IB_CACHE") or
                 Path.home() / "Library/Caches/Intel-Hao-Xcode27/ibtool-probe")
    cache.mkdir(parents=True, exist_ok=True, mode=0o700)
    result = cache / (key + ".json")
    env = os.environ.copy()
    env["DYLD_INSERT_LIBRARIES"] = runtime
    env["DEVELOPER_DIR"] = str(Path(translated).parents[1])
    with (cache / (key + ".lock")).open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if result.exists():
            try:
                record = json.loads(result.read_text())
                outcome = record["outcome"]
                # Retry transient failures after five minutes.
                if outcome == "native" and time.time() - result.stat().st_mtime > 300:
                    outcome = None
            except (ValueError, KeyError):
                outcome = None
        else:
            outcome = None
        if outcome not in ("translated", "native"):
            with tempfile.TemporaryFile() as output:
                proc = subprocess.Popen(["/usr/bin/arch", "-x86_64", translated, "--version", "--output-format", "xml1"],
                                        env=env, stdin=subprocess.DEVNULL, stdout=output, stderr=output,
                                        start_new_session=True)
                try:
                    code = proc.wait(timeout=timeout)
                except subprocess.TimeoutExpired:
                    try:
                        os.killpg(proc.pid, signal.SIGTERM)
                    except ProcessLookupError:
                        pass
                    try:
                        proc.wait(timeout=2)
                    except subprocess.TimeoutExpired:
                        try:
                            os.killpg(proc.pid, signal.SIGKILL)
                        except ProcessLookupError:
                            pass
                        proc.wait()
                    code = 124
            outcome = "translated" if code == 0 else "native"
            with tempfile.NamedTemporaryFile(mode="w", dir=cache, delete=False) as tmp:
                json.dump({"outcome": outcome, "probe_exit": code}, tmp)
                temp_name = tmp.name
            os.replace(temp_name, result)
    if outcome == "translated":
        os.execve("/usr/bin/arch", ["arch", "-x86_64", translated, *sys.argv[1:]], env)
    print("[Hao] Translated ibtool version probe failed; using configured native Interface Builder.", file=sys.stderr)
    for name in ("DYLD_INSERT_LIBRARIES", "DYLD_VERSIONED_FRAMEWORK_PATH", "DYLD_FRAMEWORK_PATH", "DYLD_LIBRARY_PATH"):
        env.pop(name, None)
    env["DEVELOPER_DIR"] = native_dir
    os.execve(native, [native, *sys.argv[1:]], env)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        print(f"[Hao] Interface Builder routing failed: {error}", file=sys.stderr)
        sys.exit(69)
