#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/installer-python.sh"

# Usage-aware, resumable Hao AOT prewarming. Hao's HAO_AOT_USE records tell this
# worker which Xcode guest images actually incurred JIT work. It never rewrites
# Xcode. For library-validated Xcode, generated code belongs in Hao's trusted
# system cache; user-owned AOT code caches are intentionally not loaded there.

root="$(cd "$(dirname "$0")/.." && pwd)"
home=${HOME:?HOME is not set}
work="${INTEL_HAO_SUPPORT_DIR:-$home/Library/Application Support/Intel-Hao-Xcode27}"
logs="$home/Library/Logs/Intel-Hao-Xcode27"
state="$work/aot-state"
lock="$work/.aot-running"
attempts="$work/aot-attempts"
pause_requested="$work/aot-pause-requested"
cache=/private/var/db/hao
min_free_gb=${INTEL_HAO_AOT_MIN_FREE_GB:-8}
poll_seconds=${INTEL_HAO_AOT_POLL_SECONDS:-30}
batch_size=${INTEL_HAO_AOT_BATCH_SIZE:-6}

[[ "$min_free_gb" =~ ^[0-9]+$ ]] && (( min_free_gb >= 1 && min_free_gb <= 1024 )) || {
    echo "INTEL_HAO_AOT_MIN_FREE_GB must be an integer from 1 to 1024." >&2
    exit 64
}
[[ "$poll_seconds" =~ ^[0-9]+$ ]] && (( poll_seconds >= 10 && poll_seconds <= 3600 )) || {
    echo "INTEL_HAO_AOT_POLL_SECONDS must be an integer from 10 to 3600." >&2
    exit 64
}
[[ "$batch_size" =~ ^[0-9]+$ ]] && (( batch_size >= 1 && batch_size <= 100 )) || {
    echo "INTEL_HAO_AOT_BATCH_SIZE must be an integer from 1 to 100." >&2
    exit 64
}

mkdir -p "$work" "$logs"

write_state() {
    local value=$1 tmp="$state.tmp.$$"
    printf 'status=%s\ntime=%s\n' "$value" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" > "$tmp"
    mv -f "$tmp" "$state"
}

wait_for_next_pass() {
    local remaining=$1 chunk
    while (( remaining > 0 )); do
        [[ -e "$pause_requested" ]] && return 0
        chunk=$(( remaining > 5 ? 5 : remaining ))
        sleep "$chunk"
        remaining=$(( remaining - chunk ))
    done
}

resolve_inputs() {
    if [[ ! -f "$work/embedded-xcode-path" ]]; then
        echo "No completed Hao embedding record; install/embed Xcode before starting AOT." >&2
        return 69
    fi
    local xcode hao tool launcher guest_root guest_cxx build recorded_build runtime_id payload_runtime_id embedded_runtime
    local payload="$work/prebuilt-hao" payload_digest=""
    IFS= read -r xcode < "$work/embedded-xcode-path"
    [[ -d "$xcode/Contents/MacOS/HaoRuntime" && -x "$xcode/Contents/MacOS/Xcode" ]] || {
        echo "Recorded Xcode is missing or no longer contains Hao: $xcode" >&2
        return 69
    }
    if [[ -r "$work/hao-payload-digest" ]]; then
        IFS= read -r payload_digest < "$work/hao-payload-digest"
        [[ "$payload_digest" =~ ^[a-f0-9]{64}$ ]] || { echo "Invalid Hao payload marker." >&2; return 65; }
        payload="$work/hao-payloads/$payload_digest"
    fi
    hao="$payload/bin/hao"
    tool="$payload/tools/hao-aot-use"
    [[ -x "$hao" ]] || { echo "Hao executable not found: $hao" >&2; return 69; }
    [[ -f "$payload/lib/libhao.dylib" ]] || { echo "Hao runtime identity file is missing." >&2; return 69; }
    embedded_runtime="$xcode/Contents/MacOS/HaoRuntime/libhao.dylib"
    [[ -f "$embedded_runtime" ]] || { echo "Embedded Xcode Hao runtime is missing: $embedded_runtime" >&2; return 69; }
    payload_runtime_id=$(/usr/bin/shasum -a 256 "$payload/lib/libhao.dylib" | /usr/bin/awk '{print $1}')
    runtime_id=$(/usr/bin/shasum -a 256 "$embedded_runtime" | /usr/bin/awk '{print $1}')
    [[ "$payload_runtime_id" == "$runtime_id" ]] || {
        echo "AOT paused: the available hao CLI is linked to a different runtime than Xcode has embedded." >&2
        echo "Embedded runtime SHA-256: $runtime_id" >&2
        echo "Payload runtime SHA-256:  $payload_runtime_id" >&2
        echo "Install/embed a matching Hao payload before generating trusted caches; no cache files were written." >&2
        return 65
    }
    [[ -x "$tool" && -f "$payload/tools/hao_fat.py" && -f "$payload/tools/hao_root.py" ]] || {
        echo "This Hao payload lacks the usage collector. Rebuild/update the pinned Hao release before enabling automatic AOT." >&2
        return 69
    }
    build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$xcode/Contents/Info.plist" 2>/dev/null || true)
    recorded_build=$(/usr/bin/sed -n '2p' "$work/embedded-xcode-path")
    [[ -n "$recorded_build" && "$build" == "$recorded_build" ]] || {
        echo "Xcode build changed since embedding; refusing to generate mismatched caches." >&2
        return 65
    }
    launcher="/Applications/Xcode 27 via Hao.app"
    [[ -d "$launcher" ]] || launcher="$work/Xcode 27 via Hao.app"
    guest_root=${HAO_GUEST_ROOT:-}
    guest_cxx=${HAO_TEST_GUEST_LIBCXX:-}
    if [[ -z "$guest_root" && -f "$launcher/Contents/Resources/GuestRootPath.txt" ]]; then
        IFS= read -r guest_root < "$launcher/Contents/Resources/GuestRootPath.txt"
    fi
    if [[ -z "$guest_cxx" && -f "$launcher/Contents/Resources/GuestLibcxxPath.txt" ]]; then
        IFS= read -r guest_cxx < "$launcher/Contents/Resources/GuestLibcxxPath.txt"
    fi
    [[ -n "$guest_root" && -r "$guest_root/System/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e" ]] || {
        echo "The recorded arm64e guest sysroot is missing; Hao cannot resolve Xcode's guest imports." >&2
        return 69
    }
    printf '%s\n%s\n%s\n%s\n%s\n%s\n' "$xcode" "$hao" "$tool" "$guest_root" "$guest_cxx" "$runtime_id"
}

xcode_is_running() {
    local pid command
    while IFS= read -r pid; do
        [[ "$pid" =~ ^[0-9]+$ ]] || continue
        command=$(/bin/ps -p "$pid" -o command= 2>/dev/null || true)
        case "$command" in "$xcode/Contents/MacOS/Xcode"*) return 0 ;; esac
    done < <(/usr/bin/pgrep -x Xcode 2>/dev/null || true)
    return 1
}

collect_candidates() {
    local raw=$1 report=$2 list=$3 candidates=$4 xcode=$5 tool=$6 window=$7 runtime_id=$8
    /usr/bin/log show --last "$window" --style compact \
        --predicate 'subsystem == "com.hao" AND category == "use"' > "$raw" 2>> "$worker_log" || return 1
    installer_python "$tool" --report "$report" -o "$list" "$raw" >> "$worker_log" 2>&1 || return 1
    installer_python - "$report" "$xcode" "$guest_root" "$candidates" "$runtime_id" <<'PY'
import hashlib, json, os, sys
report_path, app, guest_root, out, runtime_id = sys.argv[1:]
app_roots = [os.path.realpath(app), os.path.realpath(guest_root)]
app_roots = [p.rstrip(os.sep) + os.sep for p in app_roots if p and p != os.sep]
system_roots = ["/System/Library/", "/Library/Apple/", "/Library/Developer/PrivateFrameworks/"]
try:
    rows = json.load(open(report_path, encoding="utf-8")).get("images", [])
except (OSError, ValueError):
    raise SystemExit(1)
seen = set()
with open(out, "w", encoding="utf-8") as f:
    for row in rows:
        if int(row.get("jit_blocks", 0)) <= 0:
            continue
        path = row.get("path", "")
        if not os.path.isfile(path):
            continue
        try:
            st = os.stat(path)
        except OSError:
            continue
        real_path = os.path.realpath(path)
        if any(real_path.startswith(root) for root in app_roots):
            pass
        elif any(real_path.startswith(root) for root in system_roots):
            if st.st_uid != 0:
                continue
        else:
            continue
        uuids = ",".join(sorted(row.get("uuids", [])))
        key_data = f"{runtime_id}\0{real_path}\0{uuids}\0{st.st_mtime_ns}\0{st.st_size}".encode()
        key = hashlib.sha256(key_data).hexdigest()
        if key in seen:
            continue
        seen.add(key)
        f.write(f"{key}\t{real_path}\n")
PY
}

if [[ "${1:-}" == "--worker" ]]; then
    shift
    xcode=${1:?missing Xcode path}
    hao=${2:?missing Hao path}
    tool=${3:?missing usage collector}
    guest_root=${4:?missing guest sysroot}
    guest_cxx=${5:-}
    worker_log=${6:?missing log path}
    runtime_id=${7:?missing Hao runtime identity}
    [[ -d "$lock" ]] || { echo "AOT worker lock disappeared before startup." >> "$worker_log"; exit 75; }
    printf '%s\n' "$$" > "$lock/pid"
    mkdir -p "$attempts"
    write_state running
    worker_cleanup() {
        local current
        current=$(/usr/bin/sed -n 's/^status=//p' "$state" 2>/dev/null || true)
        if [[ "$current" == running ]]; then
            write_state interrupted
            echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] AOT worker exited unexpectedly; completed cache entries are retained. Press resume to continue." >> "$worker_log"
        fi
        rm -rf "$lock"
    }
    trap worker_cleanup EXIT
    echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] Usage-aware Hao AOT worker started for $xcode." >> "$worker_log"
    echo "Hao image-use tracing is enabled by the launcher. Root-owned JIT-used images from Xcode, the guest root, and supported macOS developer system roots are queued." >> "$worker_log"
    echo "Generated-code cache: $cache (trusted root cache required for library-validated Xcode)." >> "$worker_log"

    idle_rounds=0
    first_pass=1
    while :; do
        if [[ -e "$pause_requested" ]]; then
            rm -f "$pause_requested"
            write_state paused
            echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] AOT paused by the user between images; completed cache entries are retained." >> "$worker_log"
            break
        fi
        if ! xcode_is_running; then
            (( idle_rounds += 1 ))
            if (( idle_rounds >= 3 )); then
                write_state idle
                echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] Xcode is not running; watcher paused. Start it and press Hao-AOT-Cache fortsetzen to collect later plugin activity." >> "$worker_log"
                break
            fi
            wait_for_next_pass "$poll_seconds"
            continue
        fi
        idle_rounds=0
        if ! /usr/bin/sudo -n -v 2>/dev/null; then
            write_state needs-authorization
            echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] Administrator authorization expired. Press Hao-AOT-Cache fortsetzen to authorize and resume; completed caches are retained." >> "$worker_log"
            break
        fi

        free_kb=$(/bin/df -Pk /private/var/db | /usr/bin/awk 'NR == 2 {print $4}')
        if [[ ! "$free_kb" =~ ^[0-9]+$ ]] || (( free_kb < min_free_gb * 1024 * 1024 )); then
            free_gb=${free_kb:-0}
            if [[ "$free_gb" =~ ^[0-9]+$ ]]; then free_gb=$(( free_gb / 1024 / 1024 )); fi
            write_state waiting-for-space
            echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] AOT paused: $free_gb GiB free under /private/var/db; ${min_free_gb} GiB reserve required. Free space and resume." >> "$worker_log"
            break
        fi

        raw="$work/aot-use-records.log"
        report="$work/aot-use-report.json"
        list="$work/aot-use-list.txt"
        candidates="$work/aot-candidates.tsv"
        if (( first_pass )); then window=2h; first_pass=0; else window=30m; fi
        if collect_candidates "$raw" "$report" "$list" "$candidates" "$xcode" "$tool" "$window" "$runtime_id"; then
            processed=0
            while IFS=$'\t' read -r key path; do
                if [[ -e "$pause_requested" ]]; then
                    rm -f "$pause_requested"
                    write_state paused
                    echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] AOT paused by the user between images; completed cache entries are retained." >> "$worker_log"
                    break
                fi
                [[ -n "$key" && -f "$path" ]] || continue
                marker="$attempts/$key.ok"
                failed="$attempts/$key.failed"
                [[ -e "$marker" ]] && continue
                if [[ -e "$failed" ]]; then
                    failed_mtime=$(/usr/bin/stat -f %m "$failed" 2>/dev/null || echo 0)
                    (( $(date +%s) - failed_mtime < 1800 )) && continue
                fi
                env_args=("HAO_GUEST_ROOT=$guest_root")
                if [[ -n "$guest_cxx" && -f "$guest_cxx" ]]; then env_args+=("HAO_TEST_GUEST_LIBCXX=$guest_cxx"); fi
                echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] AOT prewarm: $path" >> "$worker_log"
                if /usr/bin/nice -n 20 /usr/bin/sudo -n /usr/bin/env "${env_args[@]}" \
                    "$hao" --aot --cache "$cache" --cpu=baseline -- "$path" >> "$worker_log" 2>&1; then
                    : > "$marker"
                    rm -f "$failed"
                else
                    : > "$failed"
                    echo "AOT cache generation failed for this image; the current Xcode JIT path remains available." >> "$worker_log"
                fi
                (( processed += 1 ))
                (( processed >= batch_size )) && break
            done < "$candidates"
            [[ "$(/usr/bin/sed -n 's/^status=//p' "$state" 2>/dev/null || true)" != paused ]] || break
            echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] Pass complete; prewarmed $processed newly observed image(s). New JIT-use records are rescanned every ${poll_seconds}s while Xcode remains open." >> "$worker_log"
        else
            echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] No usable Hao image-use report yet; JIT fallback continues and the worker will rescan." >> "$worker_log"
        fi
        wait_for_next_pass "$poll_seconds"
    done
    exit 0
fi

if [[ "${1:-}" == "--pause" ]]; then
    if [[ -d "$lock" ]]; then
        : > "$pause_requested"
        echo "Pause requested; the current image will finish and completed cache entries will be retained."
        exit 0
    fi
    echo "No active Hao AOT worker found to pause."
    exit 0
fi

if [[ -d "$lock" ]]; then
    old_pid=$(cat "$lock/pid" 2>/dev/null || true)
    if [[ "$old_pid" =~ ^[0-9]+$ ]] && kill -0 "$old_pid" 2>/dev/null; then
        echo "Usage-aware Hao AOT is already running (PID $old_pid); the worker will collect later Xcode images too."
        exit 0
    fi
    lock_mtime=$(/usr/bin/stat -f %m "$lock" 2>/dev/null || echo 0)
    if [[ -z "$old_pid" ]] && (( $(date +%s) - lock_mtime < 120 )); then
        echo "A Hao AOT worker is initializing; try again shortly." >&2
        exit 75
    fi
    rm -rf "$lock"
fi

inputs=$(resolve_inputs)
xcode=$(printf '%s\n' "$inputs" | sed -n '1p')
hao=$(printf '%s\n' "$inputs" | sed -n '2p')
tool=$(printf '%s\n' "$inputs" | sed -n '3p')
guest_root=$(printf '%s\n' "$inputs" | sed -n '4p')
guest_cxx=$(printf '%s\n' "$inputs" | sed -n '5p')
runtime_id=$(printf '%s\n' "$inputs" | sed -n '6p')
worker_log=${INTEL_HAO_AOT_LOG:-"$logs/aot-$(date '+%Y%m%d-%H%M%S').log"}

mkdir "$lock" || { echo "Could not acquire AOT lock." >&2; exit 75; }
trap 'rm -rf "$lock"' EXIT
echo "Usage-aware Hao AOT will observe root-owned Xcode/system images that Xcode actually JIT-translates, then prewarm them at low priority (scan interval: ${poll_seconds}s)."
write_state authorizing
if [[ "${1:-}" == "--noninteractive" ]]; then
    if ! /usr/bin/sudo -n -v 2>/dev/null; then
        write_state needs-authorization
        echo "[Hao AOT] Waiting for authorization. Xcode is ready and uses JIT in the meantime."
        exit 77
    fi
else
    echo "Authorize the Hao AOT cache in Terminal."
    /usr/bin/sudo -v
fi
write_state starting
nohup /bin/bash "$0" --worker "$xcode" "$hao" "$tool" "$guest_root" "$guest_cxx" "$worker_log" "$runtime_id" \
    </dev/null >/dev/null 2>&1 &
worker=$!
trap - EXIT
echo "__AOT_WORKER_STARTED__"
echo "Usage-aware Hao AOT worker started (PID $worker)."
echo "Log: $worker_log"
echo "It pauses when Xcode closes, when administrator authorization expires, or when disk space is low."
