#!/usr/bin/env python3
"""Compare Hao interpreter and optional Unicorn on a small ARM64 guest."""
import os
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parent.parent
hao = Path(sys.argv[1]).resolve()
plugin = Path(sys.argv[2]).resolve()
work = root / ".work"
work.mkdir(exist_ok=True)
guest = work / "unicorn-guest-smoke"
subprocess.run(["/usr/bin/clang", "-arch", "arm64", "-O1",
                str(root / "source/hao-runtime/experimental/unicorn_guest_smoke.c"),
                "-o", str(guest)], check=True)
subprocess.run(["/usr/bin/codesign", "--force", "--sign", "-", str(guest)], check=True)
base = os.environ.copy()
base.pop("INTEL_HAO_UNICORN_LEAF", None)
base.pop("INTEL_HAO_UNICORN_TRACE", None)
base.pop("INTEL_HAO_CPU_BACKENDS", None)
for mode in ("hao", "unicorn", "generic"):
    enabled = mode != "hao"
    env = base.copy()
    if mode == "unicorn":
        env.update(INTEL_HAO_UNICORN_LEAF=str(plugin), INTEL_HAO_UNICORN_TRACE="1")
    elif mode == "generic":
        env.update(INTEL_HAO_CPU_BACKENDS=f"{plugin}:{plugin}", INTEL_HAO_UNICORN_TRACE="1")
    result = subprocess.run([str(hao), "--interp", "--allow-unsigned", str(guest)],
                            env=env, capture_output=True, text=True, timeout=20)
    marker = "[Hao race]" if env.get("INTEL_HAO_UNICORN_RACE") == "1" else "[Hao Unicorn] Executed"
    if result.returncode != 42 or (enabled and marker not in result.stderr):
        raise SystemExit(f"Smoke failed mode={mode} exit={result.returncode}: {result.stderr}")
print("Hao and Unicorn guest smoke passed")
