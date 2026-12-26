#!/usr/bin/env python3
"""Supervise a managed CLI build. Repairs require a verified tool and consent."""
import collections
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import time


def xcode_processes_running(xcode):
    root = str(Path(xcode).resolve()) + "/"
    try:
        processes = subprocess.run(["/bin/ps", "-axo", "command="], capture_output=True,
                                   text=True, check=True, timeout=10).stdout.splitlines()
    except (OSError, subprocess.SubprocessError):
        return True
    return any(line.strip().startswith(root) for line in processes)


def wait_for_xcode_exit(xcode, timeout=90, interval=1):
    deadline = time.monotonic() + timeout
    while xcode_processes_running(xcode):
        if time.monotonic() >= deadline:
            return False
        time.sleep(interval)
    return True


def failed_tool(output, xcode):
    """Accept only a concrete tool path reported by an architecture error."""
    if not xcode or not re.search(r"bad cpu type|ebadarch", output, re.I):
        return None
    root = Path(xcode)
    roots = (root / "Contents/Developer/usr/bin",
             root / "Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin")
    for line in output.splitlines():
        match = re.search(r"hao: spawn failed with bad CPU type: (.+?)(?: \((?:no verified|recorded).*)?$", line, re.I)
        if not match:
            match = re.search(re.escape(str(root)) + r"/[^:\r\n]+(?=:\s*bad cpu type in executable)", line, re.I)
            if match:
                path = Path(match.group(0))
                if path.parent in roots and ".." not in path.parts:
                    return str(path)
                continue
        if match:
            path = Path(match.group(1).strip())
            if path.is_absolute() and path.parent in roots and ".." not in path.parts:
                return str(path)
    return None


def repair_architecture(output):
    """Request a normal macOS authorization only after an unprivileged check."""
    keys = ("XCODE", "PAYLOAD", "EMBED", "HELPER", "LAUNCH")
    config = {key: os.environ.get("INTEL_HAO_REPAIR_" + key, "") for key in keys}
    if not all(config.values()) or os.environ.get("INTEL_HAO_ARCH_REPAIR", "YES") != "YES":
        return False
    tool = failed_tool(output, config["XCODE"])
    if not tool:
        return False
    command = [sys.executable, "-B", config["HELPER"], config["XCODE"], tool,
               config["PAYLOAD"], config["EMBED"]]
    restart = False
    try:
        check = subprocess.run(command, timeout=90)
        if check.returncode:
            return False
        # Never force-quit Xcode or discard unsaved documents.
        running = xcode_processes_running(config["XCODE"])
        if running:
            print("[Hao recovery] Asking Xcode to close normally before repair.", file=sys.stderr)
            quit_script = 'on run argv\n tell application (POSIX file (item 1 of argv)) to quit\nend run'
            if subprocess.run(["/usr/bin/osascript", "-e", quit_script, config["XCODE"]],
                              capture_output=True, timeout=60).returncode:
                return False
            restart = True
            if not wait_for_xcode_exit(config["XCODE"]):
                print("[Hao recovery] Xcode or one of its tools stayed open; repair was not started.",
                      file=sys.stderr)
                return False
        # The privileged helper independently rechecks files and running processes.
        privileged = command[:3] + ["--apply"] + command[3:]
        script = ('on run argv\n do shell script (item 1 of argv) with administrator privileges '
                  'with prompt "Repair the verified Xcode tool for Intel?"\nend run')
        result = subprocess.run(["/usr/bin/osascript", "-e", script, shlex.join(privileged)],
                                timeout=300)
        return result.returncode == 0
    except (OSError, subprocess.SubprocessError) as exc:
        print(f"[Hao recovery] Architecture repair failed: {exc}", file=sys.stderr)
        return False
    finally:
        if restart:
            try:
                subprocess.run(["/bin/bash", config["LAUNCH"]], timeout=60, check=False)
            except (OSError, subprocess.SubprocessError) as exc:
                print(f"[Hao recovery] Could not restart Xcode: {exc}", file=sys.stderr)


def manifest_arch_failure(output):
    """Match SwiftPM executing a host manifest, not an arbitrary bad CPU tool."""
    lines = output.lower().splitlines()
    for index, line in enumerate(lines):
        if "bad cpu type" not in line and "ebadarch" not in line:
            continue
        nearby = "\n".join(lines[max(0, index - 3):index + 2])
        if ("manifest" in nearby and
                ("spawn" in nearby or "swiftpm" in nearby or
                 "/var/folders/" in nearby or "/tmp/" in nearby)):
            return True
    return False


def manifest_repair_environment():
    """Find a native manifest host without changing the project's target SDK."""
    if os.environ.get("INTEL_HAO_NATIVE_MANIFEST", "YES") != "YES":
        return None
    root = Path(__file__).resolve().parents[1]
    guest = os.environ.get("DEVELOPER_DIR", "")
    if not guest or not (root / "scripts/swift-host-environment.sh").is_file():
        return None
    # Ask the same discovery code used at launch. An existing setting may be
    # stale, so select a fresh compiler for this recovery attempt.
    env = os.environ.copy()
    for key in ("SWIFT_EXEC_MANIFEST", "INTEL_HAO_MANIFEST_DEVELOPER_DIR",
                "INTEL_HAO_GUEST_DEVELOPER_DIR"):
        env.pop(key, None)
    command = ["/bin/bash", "-c",
               'root="$1"; source "$root/scripts/swift-host-environment.sh"; '
               'hao_configure_swift_host "$2" || exit 69; /usr/bin/env -0',
               "hao-recovery", str(root), guest]
    try:
        result = subprocess.run(command, env=env, stdout=subprocess.PIPE,
                                stderr=subprocess.PIPE, timeout=15)
        if result.returncode:
            return None
        values = dict(item.split(b"=", 1) for item in result.stdout.split(b"\0")
                      if b"=" in item)
        for key in ("SWIFT_EXEC_MANIFEST", "INTEL_HAO_MANIFEST_DEVELOPER_DIR",
                    "INTEL_HAO_GUEST_DEVELOPER_DIR"):
            if key.encode() not in values:
                return None
            env[key] = os.fsdecode(values[key.encode()])
        # A retry with identical settings cannot repair the failure.
        if all(env.get(key) == os.environ.get(key) for key in
               ("SWIFT_EXEC_MANIFEST", "INTEL_HAO_MANIFEST_DEVELOPER_DIR",
                "INTEL_HAO_GUEST_DEVELOPER_DIR")):
            return None
        return env
    except (OSError, subprocess.SubprocessError, ValueError):
        return None


def retry_reason(output):
    text = output.lower()
    if "bad cpu type" in text or "ebadarch" in text:
        return None  # An architecture mismatch needs a different executable.
    if "unable to initiate pif transfer session (operation in progress)" in text:
        return "PIF transfer session was still in progress"
    if ("the build service could not create build operation" in text and
            "connection" in text and
            re.search(r"invalidated|interrupted|lost", text)):
        return "build-service connection was interrupted"
    return None


def main(argv):
    if not argv:
        print("usage: recover-xcodebuild.py COMMAND [ARG ...]", file=sys.stderr)
        return 64
    # Archive, export, test and discovery commands can have external effects.
    retry = ("build" in argv[1:] and not any(
        arg in ("archive", "test", "test-without-building", "build-for-testing",
                "-exportArchive", "-resolvePackageDependencies", "-list", "clean")
        for arg in argv[1:]) and os.environ.get("INTEL_HAO_BUILD_RECOVERY", "YES") == "YES")
    build_env = None
    for attempt in range(2 if retry else 1):
        tail = collections.deque(maxlen=400)
        manifest_failure_seen = False
        try:
            process = subprocess.Popen(argv, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=build_env)
        except OSError as exc:
            print(f"[Hao recovery] Could not start build: {exc}", file=sys.stderr)
            return 126
        try:
            for line in iter(process.stdout.readline, b""):
                sys.stdout.buffer.write(line)
                sys.stdout.buffer.flush()
                tail.append(line[-8192:])
                if manifest_arch_failure(line.decode("utf-8", "replace")):
                    manifest_failure_seen = True
            code = process.wait()
        except KeyboardInterrupt:
            process.terminate()
            process.wait()
            return 130
        finally:
            process.stdout.close()
        output = b"".join(tail).decode("utf-8", "replace")
        reason = retry_reason(output) if code else None
        if code and (manifest_failure_seen or manifest_arch_failure(output)):
            if attempt == 0 and retry:
                repaired_env = manifest_repair_environment()
                if repaired_env is not None:
                    print("[Hao recovery] Retrying once with a native Intel SwiftPM manifest compiler.",
                          file=sys.stderr, flush=True)
                    build_env = repaired_env
                    continue
            print("[Hao recovery] SwiftPM host manifest has the wrong architecture. "
                  "A native Intel Swift toolchain and SWIFT_EXEC_MANIFEST are required; "
                  "see scripts/swiftpm-hao.sh.", file=sys.stderr, flush=True)
        if attempt == 0 and retry and code and not reason and repair_architecture(output):
            print("[Hao recovery] Tool repaired. Retrying the build once; project scripts may run again.",
                  file=sys.stderr, flush=True)
            continue
        if attempt == 0 and retry and reason:
            print(f"[Hao recovery] {reason}. Starting one fresh build in 3 seconds; "
                  "project build scripts may run again.", file=sys.stderr, flush=True)
            time.sleep(3)
            continue
        return code if code >= 0 else 128 - code
    return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
