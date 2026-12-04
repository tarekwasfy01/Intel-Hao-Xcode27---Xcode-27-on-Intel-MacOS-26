#!/bin/bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
xcode="${1:-/Applications/Xcode-27.2.0.app}"
hao="${2:-$repo/.work/hao-runtime-xcode27}"
embed="$hao/tools/hao-embed"
stub="$hao/build/xcode27-tahoe-lv/hao-stub"
runtime="$xcode/Contents/MacOS/HaoRuntime"
log="${3:-/private/tmp/xcode27-remaining-embed.log}"
scan="${log%.log}.scan"

[[ -d "$xcode" && -x "$embed" && -x "$stub" ]] || { echo "Missing Xcode app, hao-embed, or built Hao stub." >&2; exit 69; }
[[ -f "$hao/build/xcode27-tahoe-lv/libhao.dylib" && -f "$hao/build/xcode27-tahoe-lv/libhao_identity.dylib" ]] || { echo "Hao runtime libraries are missing from the selected build." >&2; exit 69; }

umask 022
root_tmp="/private/tmp/intel-hao-xcode27-root-tmp"
mkdir -p "$root_tmp"
chmod 700 "$root_tmp"
export TMPDIR="$root_tmp"
mkdir -p "$runtime"
cp -f "$hao/build/xcode27-tahoe-lv/libhao.dylib" "$hao/build/xcode27-tahoe-lv/libhao_identity.dylib" "$runtime/"
python3 "$embed" --scan "$xcode" > "$scan"
printf 'Fresh scan: %s executables; jobs=%s; log=%s\n' "$(wc -l < "$scan" | tr -d ' ')" "${INTEL_HAO_EMBED_JOBS:-12}" "$log"

python3 - "$embed" "$stub" "$runtime" "$xcode" "$scan" "$log" <<'PY'
import concurrent.futures
import os
import subprocess
import sys
import threading

embed, stub, runtime, xcode, scan, log = sys.argv[1:]
jobs = max(1, int(os.environ.get("INTEL_HAO_EMBED_JOBS", "12")))
paths = []
with open(scan, encoding="utf-8") as f:
    for raw in f:
        p = raw.rstrip("\n")
        if p:
            paths.append(p if os.path.isabs(p) else os.path.join(xcode, p))

# Keep shared runtime directories and hard-linked files in one serial worker.
parent = list(range(len(paths)))
def find(i):
    while parent[i] != i:
        parent[i] = parent[parent[i]]
        i = parent[i]
    return i
def union(a, b):
    ra, rb = find(a), find(b)
    if ra != rb:
        parent[rb] = ra

seen_parent, seen_inode = {}, {}
for i, p in enumerate(paths):
    st = os.stat(p)
    for key, table in ((os.path.dirname(p), seen_parent), ((st.st_dev, st.st_ino), seen_inode)):
        if key in table:
            union(i, table[key])
        else:
            table[key] = i

groups = {}
for i, p in enumerate(paths):
    groups.setdefault(find(i), []).append(p)
units = list(groups.values())
lock = threading.Lock()
done = 0
failures = []
os.makedirs(os.path.dirname(log), exist_ok=True)
with open(log, "a", encoding="utf-8", buffering=1) as out:
    out.write(f"\n=== {len(paths)} scanned; {len(units)} safe groups; {jobs} workers ===\n")
    def run_group(group):
        results = []
        for program in group:
            rel = os.path.relpath(runtime, os.path.dirname(os.path.abspath(program)))
            cmd = ["python3", embed, "--in-place", "--stub", stub,
                   "--bundle-runtime", rel, program]
            p = subprocess.run(cmd, capture_output=True, text=True)
            results.append((program, p.returncode, p.stdout, p.stderr))
        return results
    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
        futures = [pool.submit(run_group, g) for g in units]
        for future in concurrent.futures.as_completed(futures):
            for program, rc, stdout, stderr in future.result():
                with lock:
                    done += 1
                    out.write(stdout)
                    if stderr:
                        out.write(stderr)
                    if rc:
                        failures.append(program)
                        out.write(f"FAIL ({rc}) {program}\n")
                    else:
                        out.write(f"PROGRESS {done}/{len(paths)}\n")
                    print(f"{done}/{len(paths)} {'FAIL' if rc else 'ok'} {program}", flush=True)

with open(log, "a", encoding="utf-8") as out:
    out.write(f"\n=== finished: {len(paths)-len(failures)}/{len(paths)} succeeded ===\n")
    for p in failures:
        out.write(f"FAILED_PATH {p}\n")
if failures:
    print(f"Embedding incomplete: {len(failures)} failures; see {log}", file=sys.stderr)
    sys.exit(1)
print(f"Embedded all {len(paths)} images. Log: {log}")
PY
