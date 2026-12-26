#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/installer-python.sh"

root="$(cd "$(dirname "$0")/.." && pwd)"
home=${HOME:?HOME is not set}
work="$home/Library/Application Support/Intel-Hao-Xcode27"
mode=${1:-}
case "$mode" in
    ""|--include-experimental-simulator-tools|--executables-only) ;;
    *) echo "Usage: $0 [--executables-only|--include-experimental-simulator-tools]" >&2; exit 64 ;;
esac
state="$work/full-translation-state${mode:+-executables}"
if [[ -n "${INTEL_HAO_NULLMOTH_PAYLOAD:-}" ]]; then
    payload=$INTEL_HAO_NULLMOTH_PAYLOAD
elif [[ -d "$root/upstream/nullmoth" ]]; then
    payload="$root/upstream/nullmoth"
elif [[ -d "$root/source/nullmoth" ]]; then
    payload="$root/source/nullmoth"
else
    payload="$root/nullmoth"
fi
translator="$payload/lib/arm2x86/xlat2.py"
llvm="$payload/llvm/bin"
jobs=${INTEL_HAO_TRANSLATION_JOBS:-2}

[[ "$jobs" =~ ^[1-9][0-9]*$ ]] || { echo "INTEL_HAO_TRANSLATION_JOBS must be a positive integer." >&2; exit 64; }
[[ -x "$llvm/llc" && -x "$llvm/opt" && -f "$translator" && -f "$payload/LICENSE" ]] || {
    echo "The embedded NullMoth translation payload is incomplete. Phase 1 remains usable; rebuild the installer with the reviewed payload." >&2
    exit 69
}

xcode=""
if [[ -f "$work/embedded-xcode-path" ]]; then
    xcode=$(/usr/bin/sed -n '1p' "$work/embedded-xcode-path")
fi
if [[ -z "$xcode" || ! -d "$xcode/Contents/Developer" ]]; then
    xcode=$(XCODE_VERSION=${XCODE_VERSION:-27.2} "$root/scripts/find-xcode.sh" 2>/dev/null || true)
fi
[[ -n "$xcode" && -d "$xcode/Contents/Developer" ]] || { echo "Could not locate the Xcode 27 source bundle." >&2; exit 69; }

devdir=""
if [[ -d /Library/Developer/CommandLineTools ]]; then
    devdir=/Library/Developer/CommandLineTools
elif [[ -d "$xcode/Contents/Developer" ]]; then
    devdir="$xcode/Contents/Developer"
fi
[[ -n "$devdir" && -d "$devdir" ]] || {
    echo "Native Apple developer tools are required for Mach-O inspection and AOT linking; install Command Line Tools or use the selected Xcode 27 toolchain." >&2
    exit 69
}
export DEVELOPER_DIR="$devdir"
python=${INTEL_HAO_TRANSLATION_PYTHON:-}
if [[ -z "$python" ]]; then python=$(/usr/bin/which python3 2>/dev/null || true); fi
[[ -x "$python" ]] || { echo "Python 3 is unavailable in the selected Xcode/Command Line Tools." >&2; exit 69; }
python_version=$("$python" -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null || true)
if ! "$python" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 9) else 1)' 2>/dev/null; then
    echo "NullMoth translation requires Python 3.9 or newer; found ${python_version:-unknown} at $python." >&2
    exit 69
fi
export ARM2X86_LLVM="$llvm"
export PYTHONUNBUFFERED=1
native_toolchain="$devdir/Toolchains/XcodeDefault.xctoolchain/usr/bin"
resolve_native_tool() {
    local name=$1 candidate
    for candidate in "$devdir/usr/bin/$name" "$native_toolchain/$name"; do
        if [[ -x "$candidate" ]]; then printf '%s\n' "$candidate"; return 0; fi
    done
    /usr/bin/xcrun -f "$name" 2>/dev/null || true
}
native_lipo=$(resolve_native_tool lipo)
[[ -x "$native_lipo" ]] || { echo "No native lipo tool is available from the selected developer tools." >&2; exit 69; }
for tool in clang dyld_info codesign_allocate; do
    tool_path=$(resolve_native_tool "$tool")
    [[ -x "$tool_path" ]] || { echo "Required native tool is missing: $tool" >&2; exit 69; }
    if ! "$native_lipo" -archs "$tool_path" 2>/dev/null | /usr/bin/tr ' ' '\n' | /usr/bin/grep -qx x86_64; then
        echo "$tool is not runnable natively as x86_64: $tool_path" >&2
        echo "Phase 2 requires native Apple Mach-O inspection/link tools (prefer Command Line Tools); it does not install or borrow an Xcode 26 app." >&2
        exit 69
    fi
done

outroot="$work/translations"
mkdir -p "$outroot"
manifest="$outroot/translation-manifest${mode:+-executables}.tsv"
if [[ ! -f "$manifest" ]]; then
    printf 'target\tsource_sha256\tstatus\texception_status\toutput\tupdated_utc\n' > "$manifest"
fi
lock="$work/.translation-running"
if [[ "$mode" == --executables-only ]]; then lock="$work/.nullmoth-executables-running"; fi
if [[ -d "$work/.installer-running" ]]; then
    echo "Phase 1 is active. Wait for it to finish before starting Phase 2." >&2
    exit 75
fi
if ! mkdir "$lock" 2>/dev/null; then
    lock_pid=$(cat "$lock/pid" 2>/dev/null || true)
    lock_mtime=$(/usr/bin/stat -f %m "$lock" 2>/dev/null || echo 0)
    lock_age=$(( $(date +%s) - lock_mtime ))
    if [[ "$lock_pid" =~ ^[0-9]+$ ]] && kill -0 "$lock_pid" 2>/dev/null; then
        echo "A translation phase is active (PID $lock_pid): $lock" >&2
        exit 75
    elif [[ -n "$lock_pid" || $lock_age -ge 120 ]]; then
        echo "Removing stale translation lock (age ${lock_age}s, PID ${lock_pid:-missing})."
        rm -rf "$lock"
        mkdir "$lock" || { echo "Could not acquire translation lock after stale-lock cleanup." >&2; exit 75; }
    else
        echo "A translation phase is initializing; retry shortly: $lock" >&2
        exit 75
    fi
fi
printf '%s\n' "$$" > "$lock/pid"
trap 'rm -f "$lock/pid"; rmdir "$lock" 2>/dev/null || true' EXIT
framework=/Library/Developer/PrivateFrameworks/CoreSimulator.framework/Versions/A
simctl="$framework/Resources/bin/simctl"
service="$framework/XPCServices/com.apple.CoreSimulator.CoreSimulatorService.xpc/Contents/MacOS/com.apple.CoreSimulator.CoreSimulatorService"
if [[ ! -f "$service" ]]; then
    service=$(find "$framework" -type f \( -name CoreSimulatorService -o -name com.apple.CoreSimulator.CoreSimulatorService \) -print -quit 2>/dev/null || true)
fi

record() {
    local name=$1 source=$2 digest=$3 status=$4 output=$5 exception_status=${6:-not_reported}
    local tmp="$state.tmp"
    {
        printf 'updated=%s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
        printf 'xcode=%s\n' "$xcode"
        printf 'target=%s\nsource=%s\nsource_sha256=%s\nstatus=%s\noutput=%s\n' \
            "$name" "$source" "$digest" "$status" "$output"
    } > "$tmp"
    mv -f "$tmp" "$state"
    local manifest_tmp="$manifest.tmp"
    /usr/bin/awk -F '\t' -v target="$name" -v hash="$digest" \
        'NR == 1 || $1 != target || $2 != hash' "$manifest" > "$manifest_tmp"
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$name" "$digest" "$status" "$exception_status" "$output" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" >> "$manifest_tmp"
    mv -f "$manifest_tmp" "$manifest"
}

smoke_simctl() {
    local name=$1 source=$2 digest=$3 output=$4 exception_status=${5:-not_reported} result
    [[ "$name" == simctl ]] || return 0
    echo "[smoke] Running the translated universal simctl as x86_64 with --version. This checks the launcher/bootstrap only; it does not test CoreSimulatorService or runtime installation."
    if ! result=$(/usr/bin/arch -x86_64 "$output" --version 2>&1); then
        printf 'source=%s\nsource_sha256=%s\nstatus=simctl_smoke_failed\nexception_status=%s\noutput=%s\n' \
            "$source" "$digest" "$exception_status" "$output" > "$(dirname "$output")/status"
        record "$name" "$source" "$digest" simctl_smoke_failed "$output" "$exception_status"
        printf '%s\n' "$result" >&2
        echo "Translated simctl failed its x86_64 --version smoke check." >&2
        return 1
    fi
    printf '%s\n' "$result"
    printf 'source=%s\nsource_sha256=%s\nstatus=simctl_smoke_passed_pending_runtime_validation\nexception_status=%s\noutput=%s\n' \
        "$source" "$digest" "$exception_status" "$output" > "$(dirname "$output")/status"
    record "$name" "$source" "$digest" simctl_smoke_passed_pending_runtime_validation "$output" "$exception_status"
}

translate_one() {
    local name=$1 source=$2 digest output_dir output exception_status translation_log dwarf_count
    [[ -f "$source" ]] || { echo "Skipped missing target: $source"; return 0; }
    digest=$(/usr/bin/shasum -a 256 "$source" | /usr/bin/awk '{print $1}')
    output_dir="$outroot/$name/$digest"
    translation_log="$output_dir/translation.log"
    # xlat2 emits both a universal self-loading image and a thin .x86 slice.
    # The universal file carries the ARM slice and constructor that initializes
    # ARM_IMAGE/ARM_FIXUPS; invoking only the thin file bypasses that bootstrap.
    output="$output_dir/$(basename "$source")"
    local output_valid=YES
    if [[ "$mode" == --executables-only ]]; then
        output_valid=NO
        if [[ -f "$output" && -f "$output_dir/output.sha256" ]] &&
           [[ "$(/usr/bin/shasum -a 256 "$output" | /usr/bin/awk '{print $1}')" == "$(/bin/cat "$output_dir/output.sha256")" ]]; then
            output_valid=YES
        fi
    fi
    if [[ "$output_valid" == YES && -x "$output" && -f "$output_dir/source.sha256" && "$(cat "$output_dir/source.sha256")" == "$digest" ]]; then
        echo "[resume] $name already translated from the same source hash; keeping its validation state separate."
        dwarf_count=$(/usr/bin/sed -n 's/^eh:.*; \([0-9][0-9]*\) DWARF-unwind functions.*/\1/p' "$translation_log" 2>/dev/null | /usr/bin/awk '{n += $1} END {print n+0}')
        if [[ -f "$translation_log" ]] && /usr/bin/grep -q 'DWARF-unwind functions with a personality (LSDA in __eh_frame: NOT read)' "$translation_log"; then
            if (( dwarf_count > 0 )); then exception_status="unsupported_dwarf_lsda_count_$dwarf_count"; else exception_status="no_dwarf_lsda_count_reported; runtime_unverified"; fi
        else
            exception_status="exception_coverage_unknown; runtime_unverified"
        fi
        printf 'source=%s\nsource_sha256=%s\nstatus=translated_pending_runtime_validation\nexception_status=%s\noutput=%s\n' \
            "$source" "$digest" "$exception_status" "$output" > "$output_dir/status"
        record "$name" "$source" "$digest" translated_pending_runtime_validation "$output" "$exception_status"
        smoke_simctl "$name" "$source" "$digest" "$output" "$exception_status"
        return 0
    fi

    mkdir -p "$output_dir"
    echo "[translate] $name ($jobs workers; ARM-only absolute dependencies enabled)"
    record "$name" "$source" "$digest" translating "$output"
    if ! ARM2X86_TRANSLATE_ABS_ARM64_DEPS=1 "$python" -E -s "$translator" "$source" "$output_dir" "$jobs" 2>&1 | /usr/bin/tee "$translation_log"; then
        record "$name" "$source" "$digest" translation_failed "$output" "translation_failed; see translation.log"
        echo "Translation failed for $name; rerun this phase after resolving the logged issue." >&2
        return 1
    fi
    [[ -x "$output" ]] || { record "$name" "$source" "$digest" output_missing "$output"; echo "Translator did not produce universal output $output" >&2; return 1; }
    local archs
    archs=$("$native_lipo" -archs "$output" 2>/dev/null || true)
    [[ " $archs " == *" x86_64 "* && (" $archs " == *" arm64 "* || " $archs " == *" arm64e "*) ]] || {
        record "$name" "$source" "$digest" missing_bootstrap_architectures "$output"
        echo "Translator output lacks the x86_64 slice or ARM self-loading slice: $archs" >&2
        return 1
    }
    dwarf_count=$(/usr/bin/sed -n 's/^eh:.*; \([0-9][0-9]*\) DWARF-unwind functions.*/\1/p' "$translation_log" | /usr/bin/awk '{n += $1} END {print n+0}')
    if /usr/bin/grep -q 'DWARF-unwind functions with a personality (LSDA in __eh_frame: NOT read)' "$translation_log"; then
        if (( dwarf_count > 0 )); then exception_status="unsupported_dwarf_lsda_count_$dwarf_count"; else exception_status="no_dwarf_lsda_count_reported; runtime_unverified"; fi
    else
        exception_status="exception_coverage_unknown; runtime_unverified"
    fi
    printf '%s\n' "$digest" > "$output_dir/source.sha256.tmp"
    mv -f "$output_dir/source.sha256.tmp" "$output_dir/source.sha256"
    /usr/bin/shasum -a 256 "$output" | /usr/bin/awk '{print $1}' > "$output_dir/output.sha256"
    printf 'source=%s\nsource_sha256=%s\nstatus=translated_pending_runtime_validation\nexception_status=%s\noutput=%s\n' \
        "$source" "$digest" "$exception_status" "$output" > "$output_dir/status"
    record "$name" "$source" "$digest" translated_pending_runtime_validation "$output" "$exception_status"
    smoke_simctl "$name" "$source" "$digest" "$output" "$exception_status"
    echo "[pending-validation] $name output is cached at $output"
}

if [[ "$mode" == --executables-only ]]; then
    fingerprint=$(/bin/bash "$root/scripts/nullmoth-provider-fingerprint.sh")
    [[ "$fingerprint" =~ ^[0-9a-f]{64}$ ]] || { echo "Invalid translator fingerprint." >&2; exit 69; }
    min_free_gb=${INTEL_HAO_TRANSLATION_MIN_FREE_GB:-10}
    [[ "$min_free_gb" =~ ^[1-9][0-9]*$ ]] || exit 64
    seen=0 ready=0 failed=0
    while IFS= read -r -d '' candidate; do
        free_kb=$(/bin/df -Pk "$work" | /usr/bin/awk 'NR == 2 {print $4}')
        if [[ ! "$free_kb" =~ ^[0-9]+$ ]] || (( free_kb < min_free_gb * 1024 * 1024 )); then
            echo "[NullMoth] Paused for free space. Rerun --executables-only to resume."
            break
        fi
        seen=$((seen + 1))
        echo "[NullMoth executable $seen] $candidate"
        if translate_one "xcode-tools/$fingerprint" "$candidate"; then
            ready=$((ready + 1))
        else
            failed=$((failed + 1))
            echo "[NullMoth] Unsupported or failed executable; continuing with the next image."
        fi
    done < <("$python" "$root/scripts/scan-arm-xcode-executables.py" "$xcode/Contents")
    echo "[NullMoth] Executable scan finished or paused. Seen $seen, cached $ready, failed $failed. Outputs require separate runtime validation."
    exit 0
fi

echo "Phase 2 translates into the user cache only. It does not replace Xcode files, install system services, or claim XPC compatibility."
echo "Per-target status matrix: $manifest"
# Prepare providers for every ARM-only dylib in the selected Xcode bundle and
# the installed Developer private-framework tree. Hao matches each provider
# by the exact source hash after native dlopen fails; this is not a framework
# name allowlist. Failed/unsupported images are logged and do not stop the
# resumable scan or change Hao's normal guest/JIT fallback.
native_otool=$(resolve_native_tool otool)
[[ -x "$native_otool" ]] || { echo "Required native tool is missing: otool" >&2; exit 69; }
scanner="$root/scripts/scan-arm-only-dylibs.py"
[[ -f "$scanner" ]] || { echo "ARM-only Mach-O scanner is missing: $scanner" >&2; exit 69; }
cache="$work/nullmoth-runtime-cache"
mkdir -p "$cache"
provider_roots=(
    "$xcode/Contents"
    /Library/Developer/PrivateFrameworks
    /System/Library/PrivateFrameworks
    /System/Library/Frameworks
    /usr/lib
    /Library/Apple
)
provider_seen=0
provider_ready=0
provider_failed=0
provider_scan_complete=1
min_free_gb=${INTEL_HAO_TRANSLATION_MIN_FREE_GB:-10}
provider_manifest="$cache/provider-manifest.tsv"
[[ "$min_free_gb" =~ ^[1-9][0-9]*$ ]] || { echo "INTEL_HAO_TRANSLATION_MIN_FREE_GB must be a positive integer." >&2; exit 64; }
if [[ ! -f "$provider_manifest" ]]; then
    printf 'source_sha256\tstatus\tsource\tprovider\tupdated_utc\n' > "$provider_manifest"
fi
record_provider() {
    local digest=$1 status=$2 source=$3 provider="$cache/$1/provider.dylib"
    printf '%s\t%s\t%s\t%s\t%s\n' "$digest" "$status" "$source" "$provider" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" >> "$provider_manifest"
}
for provider_root in "${provider_roots[@]}"; do
    [[ -d "$provider_root" ]] || continue
    while IFS= read -r -d '' candidate; do
        [[ -f "$candidate" ]] || continue
        # Keep a generous reserve for macOS and stop cleanly so the scan can be
        # resumed. One cache item is only published after its own validation.
        free_kb=$(/bin/df -Pk "$work" | /usr/bin/awk 'NR == 2 {print $4}')
        if [[ ! "$free_kb" =~ ^[0-9]+$ ]] || (( free_kb < min_free_gb * 1024 * 1024 )); then
            echo "[providers] Pausing before the next image: less than ${min_free_gb} GiB remains on the cache volume. Completed providers are retained; rerun after freeing space."
            provider_scan_complete=0
            break
        fi
        provider_seen=$((provider_seen + 1))
        archs=$(/usr/bin/file -b "$candidate" 2>/dev/null || true)
        candidate_hash=$(/usr/bin/shasum -a 256 "$candidate" | /usr/bin/awk '{print $1}')
        echo "[provider $provider_seen] Preparing NullMoth x86_64 provider for $candidate (source architectures: $archs)."
        if HAO_NULLMOTH_CACHE="$work/nullmoth-runtime-cache" \
            "$root/scripts/prepare-nullmoth-provider.sh" "$candidate"; then
            provider_ready=$((provider_ready + 1))
            record_provider "$candidate_hash" ready "$candidate"
        else
            provider_failed=$((provider_failed + 1))
            record_provider "$candidate_hash" failed_or_unsupported "$candidate"
            echo "[provider $provider_seen] Translation failed or was unsupported; Hao's existing guest/JIT path remains available."
        fi
    done < <("$python" "$scanner" --null --host-only "$provider_root")
    (( provider_scan_complete == 1 )) || break
done
if (( provider_scan_complete == 1 )); then
    echo "[providers] Scan complete: $provider_seen ARM-only dylib candidates, $provider_ready prepared/reused, $provider_failed failed or unsupported."
else
    echo "[providers] Scan paused safely after $provider_seen candidate(s): $provider_ready prepared/reused, $provider_failed failed or unsupported. Run this phase again to resume."
fi
if [[ "${1:-}" == "--include-experimental-simulator-tools" ]]; then
    translate_one simctl "$simctl"
    if [[ -n "$service" ]]; then
        translate_one CoreSimulatorService "$service"
    else
        echo "[simulator] CoreSimulatorService executable not found under $framework."
    fi
fi
cat <<EOF

Translation phase finished. Xcode and Developer-framework dylib providers are stored under:
$work/nullmoth-runtime-cache
Hao checks the exact source hash and provider metadata before loading a provider.
Hao uses its normal guest/JIT path when a provider is absent or rejected.
The provider scan is resumable: completed hash-matched providers are reused.
EOF
