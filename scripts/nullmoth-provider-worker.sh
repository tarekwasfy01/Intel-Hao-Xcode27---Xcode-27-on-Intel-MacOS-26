#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/installer-python.sh"

# Incremental, user-space NullMoth translation worker. Hao queues ARM-only
# dependency misses while immediately retaining its normal guest/JIT path.
# This worker translates one validated library at a time; Xcode is never
# blocked waiting for it and no Xcode/system file is replaced.

root="$(cd "$(dirname "$0")/.." && pwd)"
home=${HOME:?HOME is not set}
work="$home/Library/Application Support/Intel-Hao-Xcode27"
cache="$work/nullmoth-runtime-cache"
queue="$work/nullmoth-misses.tsv"
prewarm_queue="$work/nullmoth-prewarm-queue"
log_dir="$home/Library/Logs/Intel-Hao-Xcode27"
worker_log="$log_dir/nullmoth-provider-worker.log"
lock="$work/.nullmoth-provider-worker-running"
attempts="$work/nullmoth-provider-attempts"
manifest="$cache/provider-manifest.tsv"
translation_lock="$work/.translation-running"
active_batch=""
min_free_gb=${INTEL_HAO_TRANSLATION_MIN_FREE_GB:-10}
failed_retry_seconds=${INTEL_HAO_NULLMOTH_FAILED_RETRY_SECONDS:-21600}
xcode=""
if [[ -f "$work/embedded-xcode-path" ]]; then
    xcode=$(/usr/bin/sed -n '1p' "$work/embedded-xcode-path")
    xcode=$(installer_python -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$xcode")
fi

nullmoth_payload=${INTEL_HAO_NULLMOTH_PAYLOAD:-}
if [[ -z "$nullmoth_payload" ]]; then
    if [[ -d "$root/upstream/nullmoth" ]]; then nullmoth_payload="$root/upstream/nullmoth"
    elif [[ -d "$root/source/nullmoth" ]]; then nullmoth_payload="$root/source/nullmoth"
    else nullmoth_payload="$root/nullmoth"; fi
fi

[[ "$min_free_gb" =~ ^[1-9][0-9]*$ ]] || exit 64
[[ "$failed_retry_seconds" =~ ^[0-9]+$ ]] || exit 64
mkdir -p "$work" "$cache" "$log_dir" "$attempts"
if [[ ! -f "$manifest" ]]; then
    printf 'source_sha256\tstatus\tsource\tprovider\tupdated_utc\n' > "$manifest"
fi
if ! mkdir "$lock" 2>/dev/null; then
    pid=$(cat "$lock/pid" 2>/dev/null || true)
    mtime=$(/usr/bin/stat -f %m "$lock" 2>/dev/null || echo 0)
    age=$(( $(date +%s) - mtime ))
    if [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null; then exit 0; fi
    if [[ -n "$pid" || $age -ge 120 ]]; then rm -rf "$lock"; mkdir "$lock" || exit 75
    else exit 75; fi
fi
printf '%s\n' "$$" > "$lock/pid"
cleanup() {
    translation_pid=$(cat "$translation_lock/pid" 2>/dev/null || true)
    if [[ "$translation_pid" == "$$" ]]; then rm -f "$translation_lock/pid"; rmdir "$translation_lock" 2>/dev/null || true; fi
    if [[ -n "$active_batch" && -s "$active_batch" ]]; then
        cat "$active_batch" >> "$queue" 2>/dev/null || true
        rm -f "$active_batch"
    fi
    rm -f "$lock/pid"
    rmdir "$lock" 2>/dev/null || true
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# A forced stop can leave a batch after it was atomically removed from the
# public queue. Put those paths back before consuming new work so interrupted
# translations resume rather than disappearing.
for stale_batch in "$work"/.nullmoth-misses-*.tsv; do
    [[ -f "$stale_batch" ]] || continue
    cat "$stale_batch" >> "$queue"
    rm -f "$stale_batch"
done

allowed_source() {
    local path=$1 canonical
    canonical=$(installer_python -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$path") || return 1
    case "$canonical" in
        "$xcode"/Contents/*|/Library/Developer/PrivateFrameworks/*|/System/Library/*|/usr/lib/*|/Library/Apple/*)
            printf '%s\n' "$canonical"; return 0 ;;
        *) return 1 ;;
    esac
}

# Failed providers are retryable after a bounded backoff or immediately when
# the NullMoth translator/provider bridge changes. This prevents a transient
# toolchain issue from permanently poisoning a source-hash attempt marker.
tool_fingerprint=$(INTEL_HAO_NULLMOTH_PAYLOAD="$nullmoth_payload" \
    DEVELOPER_DIR="${DEVELOPER_DIR:-}" "/bin/bash" "$root/scripts/nullmoth-provider-fingerprint.sh")
[[ "$tool_fingerprint" =~ ^[0-9a-f]{64}$ ]] || exit 69

echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] NullMoth miss worker started; one image at a time, cache reserve ${min_free_gb} GiB." >> "$worker_log"
while :; do
    if [[ -d "$translation_lock" ]]; then
        translation_pid=$(cat "$translation_lock/pid" 2>/dev/null || true)
        translation_mtime=$(/usr/bin/stat -f %m "$translation_lock" 2>/dev/null || echo 0)
        translation_age=$(( $(date +%s) - translation_mtime ))
        if [[ "$translation_pid" =~ ^[0-9]+$ ]] && kill -0 "$translation_pid" 2>/dev/null; then
            sleep 10; continue
        elif [[ -z "$translation_pid" && $translation_age -lt 120 ]]; then
            sleep 10; continue
        else
            rm -rf "$translation_lock"
        fi
    fi
    batch="$work/.nullmoth-misses-$$.tsv"
    if [[ -s "$queue" ]]; then
        if ! /bin/mv "$queue" "$batch" 2>/dev/null; then sleep 2; continue; fi
    else
        # Live misses take priority. Consume one prewarm item at a time so
        # newly observed dependencies can run between background translations.
        item=$(/usr/bin/find "$prewarm_queue" -maxdepth 1 -type f -name '*.tsv' -print -quit 2>/dev/null || true)
        if [[ -n "$item" ]]; then
            if ! /bin/mv "$item" "$batch" 2>/dev/null; then sleep 2; continue; fi
        else
        # This is also installed as a per-user LaunchAgent so it can observe
        # later Xcode launches and process queued dependencies after restarts.
        sleep 15
        continue
        fi
    fi
    active_batch="$batch"
    unique_batch="$batch.unique"
    /usr/bin/awk 'NF && !seen[$0]++' "$batch" > "$unique_batch"
    /bin/mv "$unique_batch" "$batch"
    while IFS= read -r source; do
        [[ -n "$source" ]] || continue
        canonical=$(allowed_source "$source") || {
            echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] Rejected out-of-scope queued path: $source" >> "$worker_log"
            continue
        }
        actual_hash=$(/usr/bin/shasum -a 256 "$canonical" 2>/dev/null | /usr/bin/awk '{print $1}')
        [[ "$actual_hash" =~ ^[0-9a-f]{64}$ ]] || continue
        expected_hash=$actual_hash
        status_file="$attempts/$expected_hash"
        provider="$cache/$expected_hash/provider.meta"
        provider_binary="$cache/$expected_hash/provider.dylib"
        abi_binary="$cache/$expected_hash/abi-compat.dylib"
        provider_hash=$(/usr/bin/shasum -a 256 "$provider_binary" 2>/dev/null | /usr/bin/awk '{print $1}' || true)
        abi_hash=$(/usr/bin/shasum -a 256 "$abi_binary" 2>/dev/null | /usr/bin/awk '{print $1}' || true)
        if [[ -f "$provider" && -f "$provider_binary" && -f "$abi_binary" &&
              -d "$cache/$expected_hash/MacOS-arm2x86" &&
              "$provider_hash" =~ ^[0-9a-f]{64}$ && "$abi_hash" =~ ^[0-9a-f]{64}$ ]] &&
           /usr/bin/grep -qx 'format=NullMoth-xlat2-dylib-v5' "$provider" &&
           /usr/bin/grep -qx 'status=ready' "$provider" &&
           /usr/bin/grep -qx "source_sha256=$expected_hash" "$provider" &&
           /usr/bin/grep -qx "tool_fingerprint=$tool_fingerprint" "$provider" &&
           /usr/bin/grep -qx "provider_sha256=$provider_hash" "$provider" &&
           /usr/bin/grep -qx "abi_sha256=$abi_hash" "$provider" &&
           /usr/bin/grep -qx 'translated_swift_async_count=0' "$provider" &&
           /usr/bin/grep -qx 'translated_swiftcc_count=0' "$provider"; then
            echo "ready" > "$status_file"
            printf '%s\t%s\t%s\t%s\t%s\n' "$expected_hash" ready "$canonical" "$cache/$expected_hash/provider.dylib" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" >> "$manifest"
            continue
        fi
        if [[ -f "$provider" && -f "$provider_binary" && -f "$abi_binary" &&
              -d "$cache/$expected_hash/MacOS-arm2x86" &&
              "$provider_hash" =~ ^[0-9a-f]{64}$ && "$abi_hash" =~ ^[0-9a-f]{64}$ ]] &&
           /usr/bin/grep -qx 'format=NullMoth-xlat2-dylib-v5' "$provider" &&
           /usr/bin/grep -qx 'status=ready' "$provider" &&
           /usr/bin/grep -qx "source_sha256=$expected_hash" "$provider" &&
           /usr/bin/grep -qx "tool_fingerprint=$tool_fingerprint" "$provider" &&
           /usr/bin/grep -qx "provider_sha256=$provider_hash" "$provider" &&
           /usr/bin/grep -qx "abi_sha256=$abi_hash" "$provider" &&
           { /usr/bin/grep -qx 'translated_swift_async_count=[1-9][0-9]*' "$provider" ||
             /usr/bin/grep -qx 'translated_swiftcc_count=[1-9][0-9]*' "$provider"; }; then
            printf 'unsupported|%s|%s\n' "$tool_fingerprint" "$(/bin/date +%s)" > "$status_file"
            printf '%s\t%s\t%s\t%s\t%s\n' "$expected_hash" unsupported "$canonical" "$provider_binary" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" >> "$manifest"
            echo "[$(/bin/date -u '+%Y-%m-%dT%H:%M:%SZ')] Kept $canonical on Hao guest/JIT: cached NullMoth provider uses unsupported Swift calling conventions; retranslating cannot change that." >> "$worker_log"
            continue
        fi
        if [[ -f "$status_file" ]]; then
            IFS='|' read -r previous_status previous_fingerprint previous_time < "$status_file" || true
            now_epoch=$(/bin/date +%s)
            if [[ "$previous_status" == failed || "$previous_status" == unsupported ]] &&
               [[ "$previous_fingerprint" == "$tool_fingerprint" &&
                  "$previous_time" =~ ^[0-9]+$ ]] &&
               (( now_epoch >= previous_time && now_epoch - previous_time < failed_retry_seconds )); then
                echo "[$(/bin/date -u '+%Y-%m-%dT%H:%M:%SZ')] Holding retry for $canonical until NullMoth tools change or the ${failed_retry_seconds}s backoff expires." >> "$worker_log"
                continue
            fi
        fi
        free_kb=$(/bin/df -Pk "$work" | /usr/bin/awk 'NR == 2 {print $4}')
        if [[ ! "$free_kb" =~ ^[0-9]+$ ]] || (( free_kb < min_free_gb * 1024 * 1024 )); then
            echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] Paused for disk space before $canonical; need ${min_free_gb} GiB free." >> "$worker_log"
            # Retain this and remaining work for the next worker session.
            cat "$batch" >> "$queue"
            /bin/sleep 30
            break
        fi
        if ! mkdir "$translation_lock" 2>/dev/null; then
            cat "$batch" >> "$queue"
            break
        fi
        printf '%s\n' "$$" > "$translation_lock/pid"
        echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] Preparing provider for $canonical" >> "$worker_log"
        if INTEL_HAO_TRANSLATION_JOBS=1 HAO_NULLMOTH_CACHE="$cache" \
            INTEL_HAO_NULLMOTH_TOOL_FINGERPRINT="$tool_fingerprint" \
            /usr/bin/nice -n 20 /bin/bash "$root/scripts/prepare-nullmoth-provider.sh" "$canonical" >> "$worker_log" 2>&1; then
            printf 'ready|%s|%s\n' "$tool_fingerprint" "$(/bin/date +%s)" > "$status_file"
            provider_status=ready
        else
            printf 'failed|%s|%s\n' "$tool_fingerprint" "$(/bin/date +%s)" > "$status_file"
            provider_status=failed_or_unsupported
            echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] Translation unavailable for $canonical; Hao continues using guest/JIT." >> "$worker_log"
        fi
        printf '%s\t%s\t%s\t%s\t%s\n' "$expected_hash" "$provider_status" "$canonical" "$cache/$expected_hash/provider.dylib" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" >> "$manifest"
        rm -f "$translation_lock/pid"
        rmdir "$translation_lock" 2>/dev/null || true
    done < "$batch"
    /bin/rm -f "$batch"
    active_batch=""
done
echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] NullMoth miss worker stopped." >> "$worker_log"
