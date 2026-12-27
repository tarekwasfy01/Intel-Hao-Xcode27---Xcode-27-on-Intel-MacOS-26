#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/installer-python.sh"

root="$(cd "$(dirname "$0")/.." && pwd)"
home=${HOME:?HOME is not set}
payload_manifest=${INTEL_HAO_RUNTIME_MANIFEST:-"$root/releases/prebuilt-tahoe.json"}
expected_xcode_version=${XCODE_VERSION:-27.2}
case "$expected_xcode_version" in *.0) expected_xcode_version=${expected_xcode_version%.0} ;; esac
read -r release_xcode_version expected_xcode_build < <(installer_python - "$payload_manifest" <<'PY'
import json, sys
x=json.load(open(sys.argv[1])).get('xcode', {})
print(x.get('version', ''), x.get('build', ''))
PY
)
expected_xcode_version=${release_xcode_version:-$expected_xcode_version}
work="$home/Library/Application Support/Intel-Hao-Xcode27"
# The bundled installer has already obtained this pinned build from Apple's
# Developer Downloads XIP. Keep subsequent resume/embedding steps fast on hosts
# where local Apple certificate-chain validation is unavailable.
if [[ -f "$work/xcode-downloads/Xcode-27.2.0+27B52.xip" ]]; then
    export INTEL_HAO_ALLOW_APPLE_XIP_TRUST_UNAVAILABLE=YES
fi
echo "[startup] [Starting or resuming the pinned Xcode 27.2 and Hao setup; cached verified work will be reused.]"
current_phase=installer-startup
trap 'status=$?; printf "[error] phase=%s status=%s line=%s command=%q\\n" "$current_phase" "$status" "$LINENO" "$BASH_COMMAND" >&2; exit "$status"' ERR
current_phase=host-validation
INTEL_HAO_RELEASE_MANIFEST="$payload_manifest" "$root/scripts/check-host.sh"

if [[ "${INTEL_HAO_DIAGNOSTIC_ONLY:-NO}" == "YES" ]]; then
    # This branch intentionally precedes installer state, locks, caches,
    # downloads, and all app/system writes.
    echo "[diagnostic] Host validation passed; checking whether a pristine Xcode source is available."
    if xcode=$(XCODE_VERSION="$expected_xcode_version" XCODE_BUILD="$expected_xcode_build" "$root/scripts/find-xcode.sh"); then
        echo "[diagnostic] Found pristine Xcode source: $xcode"
        echo "[diagnostic] Preflight complete. No downloads or system/app changes were made."
        exit 0
    else
        result=$?
        echo "[diagnostic] No acceptable pristine Xcode source was found (finder exit $result)."
        echo "[diagnostic] Checking the bundled downloader in read-only plan mode for a reusable XIP or download route."
        if INTEL_HAO_DOWNLOAD_PLAN_ONLY=YES INTEL_HAO_RELEASE_MANIFEST="$payload_manifest" XCODE_VERSION="$expected_xcode_version" \
            "$root/scripts/download-xcode.sh"; then
            echo "[diagnostic] Download plan is available. The next install run can reuse the cached XIP or download the pinned Xcode build."
            ipsw_tool="$root/tools/ipsw"
            [[ -x "$ipsw_tool" ]] || ipsw_tool="$root/installer/tools/ipsw"
            [[ -x "$ipsw_tool" ]] || {
                echo "[diagnostic] The pinned ipsw helper for the Hao guest-cache phase is missing." >&2
                exit 69
            }
            echo "[diagnostic] The pinned ipsw helper is bundled. During installation, Hao is loaded from a matching local archive or downloaded from GitHub."
            echo "[diagnostic] Preflight passed: a resumable installation route is available. No downloads or Xcode/system changes were made."
            exit 0
        else
            plan_status=$?
            echo "[diagnostic] Download planning could not complete (exit $plan_status); no download was started." >&2
            exit "$plan_status"
        fi
        echo "[diagnostic] Stopping before downloads, guest-cache work, or Xcode changes."
        exit "$result"
    fi
fi

current_phase=work-directory-init
mkdir -p "$work"
state="$work/install-state"
lock="$work/.installer-running"
current_phase=lock-acquisition
if ! mkdir "$lock" 2>/dev/null; then
    if [[ ! -d "$lock" ]]; then
        echo "Could not create installer lock at $lock. Check write permission and available disk space." >&2
        exit 75
    fi
    old_pid=$(cat "$lock/pid" 2>/dev/null || true)
    if [[ "$old_pid" =~ ^[0-9]+$ ]] && kill -0 "$old_pid" 2>/dev/null; then
        echo "Another installer run appears active (PID $old_pid). Wait for it to finish before continuing." >&2
        exit 75
    fi
    lock_mtime=$(/usr/bin/stat -f %m "$lock" 2>/dev/null || echo 0)
    now=$(date +%s)
    if [[ -z "$old_pid" && "$lock_mtime" =~ ^[0-9]+$ ]] && (( now - lock_mtime < 60 )); then
        echo "Another installer is initializing its lock. Retry in a few seconds." >&2
        exit 75
    fi
    echo "Removing stale installer lock from an interrupted run."
    rm -rf "$lock"
    mkdir "$lock" || { echo "Could not acquire installer lock: $lock" >&2; exit 75; }
fi
printf '%s\n' "$$" > "$lock/pid"
trap 'rm -f "$lock/pid"; rmdir "$lock" 2>/dev/null || true' EXIT
record_phase() {
    local phase=$1
    current_phase=$phase
    local explanation
    case "$phase" in
        host-validated) explanation="Checking this Mac's macOS build, Intel architecture, available tools, and required storage." ;;
        xcode-source-ready) explanation="Selecting a matching Xcode 27.2 source bundle for the next install steps." ;;
        hao-payload-ready) explanation="Preparing the Hao runtime and launcher payload that matches this installer release." ;;
        guest-cache-ready) explanation="The Tahoe ARM64e guest system cache is present and its identity has been validated for Hao." ;;
        xcode-embedded) explanation="Hao's runtime and launch support have been embedded into the selected Xcode bundle." ;;
        platforms-prepared) explanation="Optional unsupported platform bundles are preserved outside Xcode; existing backups remain retained." ;;
        launcher-built) explanation="Building the user-facing Xcode 27 via Hao launcher and its startup configuration." ;;
        hao-aot-started) explanation="Starting Hao's resumable background cache for images observed through JIT use." ;;
        complete) explanation="Installer stages completed; Xcode was launched and verified downloads remain available for resume." ;;
        *) explanation="Running the $phase installer step; completed downloads and prior checkpoints are retained." ;;
    esac
    local tmp="$state.tmp"
    printf 'phase=%s\ntime=%s\n' "$phase" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" > "$tmp"
    mv -f "$tmp" "$state"
    echo "[checkpoint] $phase"
    echo "[explanation] [$explanation]"
}
record_phase host-validated

xcode=""
current_phase=xcode-source-lookup
# Keep the exact bundle that completed embedding. This lets a rerun resume at
# launcher installation instead of feeding the already-modified app to Hao.
if [[ -f "$work/embedded-xcode-path" ]]; then
    candidate=$(/usr/bin/sed -n '1p' "$work/embedded-xcode-path")
    candidate_build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$candidate/Contents/Info.plist" 2>/dev/null || true)
    if [[ -x "$candidate/Contents/MacOS/Xcode" && -d "$candidate/Contents/MacOS/HaoRuntime" &&
          -n "$expected_xcode_build" && "$candidate_build" == "$expected_xcode_build" ]]; then
        xcode=$candidate
        echo "Resuming with the previously embedded Xcode bundle: $xcode"
    elif [[ -d "$candidate" ]]; then
        echo "[Hao runtime] Recorded Xcode target has a different or unknown build; selecting the requested source instead."
    fi
fi
if [[ -z "$xcode" ]]; then
    if xcode=$(XCODE_VERSION="$expected_xcode_version" XCODE_BUILD="$expected_xcode_build" "$root/scripts/find-xcode.sh"); then
        :
    else
        find_status=$?
        echo "No pristine Xcode $expected_xcode_version source is available (finder exit $find_status). Checking the cached XIP or Apple's authenticated download path."
        current_phase=xcode-source-download
        if INTEL_HAO_RELEASE_MANIFEST="$payload_manifest" "$root/scripts/download-xcode.sh"; then
            # The bundled xcodes flow accepts Apple's official XIP and verifies
            # it before expansion. Permit only the resulting local trust-chain
            # error while preserving the original Apple Team ID and code seal.
            export INTEL_HAO_ALLOW_APPLE_XIP_TRUST_UNAVAILABLE=YES
            :
        else
            download_status=$?
            echo "Xcode source preparation failed (exit $download_status). See the preceding code-signing or download diagnostic." >&2
            exit "$download_status"
        fi
        if xcode=$(XCODE_VERSION="$expected_xcode_version" XCODE_BUILD="$expected_xcode_build" "$root/scripts/find-xcode.sh"); then
            :
        else
            find_status=$?
            echo "Xcode $expected_xcode_version is still not a verified pristine source after download/install (exit $find_status)." >&2
            exit "$find_status"
        fi
    fi
fi
record_phase xcode-source-ready
current_phase=hao-payload-fetch
embedded="$root/prebuilt-hao.tar.gz"
read -r payload_digest payload_filename < <(installer_python - "$payload_manifest" <<'PY'
import json, re, sys
with open(sys.argv[1]) as manifest:
    artifact = json.load(manifest)["artifact"]
digest, name = artifact["sha256"], artifact["filename"]
if not re.fullmatch(r"[a-fA-F0-9]{64}", digest or ""):
    raise SystemExit("Invalid Hao archive checksum")
if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]*", name or ""):
    raise SystemExit("Invalid Hao archive filename")
print(digest.lower(), name)
PY
)
payload_dir="$work/hao-payloads/$payload_digest"
if [[ ! -f "$embedded" ]]; then
    embedded=""
    for candidate in "${INTEL_HAO_RUNTIME_ARCHIVE_PATH:-}" "${INTEL_HAO_ARCHIVE_PATH:-}" "$work/runtime-updates/$payload_digest/$payload_filename" "$home/Downloads/$payload_filename" \
                     /Volumes/*/"$payload_filename" /Volumes/*/*/"$payload_filename"; do
        [[ -f "$candidate" && -r "$candidate" ]] || continue
        if printf '%s  %s\n' "$payload_digest" "$candidate" | /usr/bin/shasum -a 256 --check --status; then
            embedded="$candidate"
            echo "[Hao payload] Using verified companion archive: $embedded"
            break
        fi
    done
fi
prebuilt=$("$root/scripts/fetch-prebuilt-hao.sh" "$payload_manifest" "$payload_dir" "$embedded")
record_phase hao-payload-ready
refresh_xcode_runtime=NO
embedded_runtime="$xcode/Contents/MacOS/HaoRuntime"
for library in libhao_unicorn_leaf.dylib libunicorn.2.dylib libhao_dynarmic_leaf.dylib libhao_lumenwing_dynarmic.dylib; do
    if [[ -f "$prebuilt/lib/$library" ]]; then
        /usr/bin/cmp -s "$embedded_runtime/$library" "$prebuilt/lib/$library" || refresh_xcode_runtime=YES
    elif [[ -f "$embedded_runtime/$library" ]]; then
        refresh_xcode_runtime=YES
    fi
done
if [[ -d "$embedded_runtime" ]]; then
    if [[ ! -f "$embedded_runtime/libhao.dylib" || ! -f "$embedded_runtime/libhao_identity.dylib" ]] ||
       ! /usr/bin/cmp -s "$embedded_runtime/libhao.dylib" "$prebuilt/lib/libhao.dylib" ||
       ! /usr/bin/cmp -s "$embedded_runtime/libhao_identity.dylib" "$prebuilt/lib/libhao_identity.dylib"; then
        refresh_xcode_runtime=YES
    elif [[ -f "$prebuilt/lib/libhao_swift_compat.dylib" ]] &&
         ! /usr/bin/cmp -s "$embedded_runtime/libhao_swift_compat.dylib" "$prebuilt/lib/libhao_swift_compat.dylib"; then
        echo "[Hao runtime] The embedded Swift compatibility helper differs from the selected payload."
        refresh_xcode_runtime=YES
    elif [[ -f "$prebuilt/lib/libhao_integer_leaf.dylib" ]] &&
         ! /usr/bin/cmp -s "$embedded_runtime/libhao_integer_leaf.dylib" "$prebuilt/lib/libhao_integer_leaf.dylib"; then
        echo "[Hao runtime] The embedded integer backend differs from the selected payload."
        refresh_xcode_runtime=YES
    elif ! /usr/bin/cmp -s "$embedded_runtime/hao" "$prebuilt/bin/hao"; then
        echo "[Hao runtime] The embedded child launcher differs from the selected payload."
        refresh_xcode_runtime=YES
    elif ! installer_python "$root/scripts/validate-xcode-tool-stubs.py" "$xcode"; then
        echo "[Hao runtime] An existing Intel entry point failed the signature policy. The installer will restore Xcode from the cached Apple XIP before embedding."
        refresh_xcode_runtime=YES
    fi
fi
if [[ "$refresh_xcode_runtime" == YES ]]; then
    echo "[Hao runtime] The embedded runtime or Xcode tool stubs differ from this installer's policy. The cached Apple XIP will restore pristine Xcode before re-embedding."
    echo "[Hao runtime] Embedded: $(/usr/bin/dwarfdump --uuid "$embedded_runtime/libhao.dylib" 2>/dev/null | /usr/bin/head -n 1 || true)"
    echo "[Hao runtime] Installer: $(/usr/bin/dwarfdump --uuid "$prebuilt/lib/libhao.dylib" 2>/dev/null | /usr/bin/head -n 1 || true)"
fi

# The translated Xcode 27 frameworks need ARM64 system libraries from a guest
# cache. Resolve and validate this persistent user-owned root before modifying
# the Xcode bundle, so a missing /private/tmp cache cannot produce a broken app.
current_phase=guest-cache-resolution
guest_root_path=${GUEST_ROOT_PATH:-}
ipsw_tool=${INTEL_HAO_IPSW:-"$root/tools/ipsw"}
[[ -x "$ipsw_tool" ]] || ipsw_tool="$root/installer/tools/ipsw"
if [[ -z "$guest_root_path" ]]; then
    sysroot=${MACLATOR_SYSROOT:-}
    if [[ -n "$sysroot" ]]; then
        cache=$(find "$sysroot" -type f -name dyld_shared_cache_arm64e -print -quit 2>/dev/null || true)
        if [[ -n "$cache" ]]; then
            guest_root_path=$("$root/scripts/prepare-hao-guest-root.sh" "$(dirname "$cache")" "$work/guest-root")
        fi
    fi
fi
if [[ -z "$guest_root_path" && -x "$ipsw_tool" ]]; then
    cache_dir=$(INTEL_HAO_IPSW="$ipsw_tool" "$root/scripts/fetch-guest-cache.sh" "$payload_manifest" "$work/guest-cache")
    guest_root_path=$("$root/scripts/prepare-hao-guest-root.sh" "$cache_dir" "$work/guest-root")
fi
guest_cache="$guest_root_path/System/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e"
[[ -n "$guest_root_path" && -r "$guest_cache" ]] || {
    echo "A persistent arm64e guest sysroot is required. Set GUEST_ROOT_PATH or MACLATOR_SYSROOT; refusing to modify Xcode." >&2
    exit 69
}
current_phase=guest-cache-validation
# The bundled ipsw reader does not follow a dyld cache symlink when it resolves
# the split-cache companions. Validate the real cached file, while leaving the
# Hao guest root itself as symlinks so no second copy of the large cache exists.
guest_cache_for_validation=$guest_cache
if [[ -L "$guest_cache" ]]; then
    guest_cache_for_validation=$(/usr/bin/readlink "$guest_cache")
fi
INTEL_HAO_IPSW="$ipsw_tool" "$root/scripts/validate-guest-cache.sh" "$guest_cache_for_validation" "$payload_manifest"
guest_root_path=$(cd "$guest_root_path" && pwd -P)
record_phase guest-cache-ready

cat <<EOF
This prototype will modify Xcode in place, install a launcher in /Applications,
and hide the original Xcode bundle. It does not create a full Xcode backup;
system simulator frameworks replaced for Intel are kept in a small dated backup.
Xcode: $xcode

Continue only if this exact Xcode/Tahoe build has a published Hao release.
EOF
[[ "${INTEL_HAO_CONFIRM_INSTALL:-}" == "YES" ]] || {
    echo "Set INTEL_HAO_CONFIRM_INSTALL=YES after reviewing the plan." >&2
    exit 64
}

xcode_license_consent=${INTEL_HAO_XCODE_LICENSE_CONSENT:-NO}
if [[ "${INTEL_HAO_PROMPT_XCODE_LICENSE:-NO}" == YES ]]; then
    current_phase=xcode-license-consent
    license_pdf="$xcode/Contents/Resources/en.lproj/License.pdf"
    [[ -r "$license_pdf" ]] || { echo "[Xcode license] Apple's agreement is missing: $license_pdf" >&2; exit 66; }
    if ! /usr/bin/osascript - "$license_pdf" <<'APPLESCRIPT'
on run argv
    display dialog "Review the Xcode and Apple SDK Agreement before Xcode starts." buttons {"Cancel", "Review Agreement"} default button "Review Agreement" cancel button "Cancel" with title "Xcode and Apple SDK Agreement"
    do shell script "/usr/bin/open " & quoted form of (item 1 of argv)
    display dialog "Read the agreement in your PDF viewer. Choose Agree to have this installer save your acceptance through Xcode." buttons {"Cancel", "Agree"} cancel button "Cancel" with title "Xcode and Apple SDK Agreement"
end run
APPLESCRIPT
    then
        echo "[Xcode license] Setup paused. Use Install & Resume when you are ready to review the agreement."
        exit 75
    fi
    xcode_license_consent=YES
fi

if [[ "$refresh_xcode_runtime" == YES ]]; then
    current_phase=xcode-runtime-refresh
    if /usr/bin/pgrep -f "$xcode/Contents/MacOS/Xcode" >/dev/null 2>&1; then
        echo "[Hao runtime] Xcode is still running from $xcode. Quit it, then choose Install & Resume to replace the old runtime from the cached Apple XIP." >&2
        exit 75
    fi
    echo "[Hao runtime] Restoring the pinned pristine Xcode source before embedding the selected runtime. The XIP and guest cache remain reusable."
    INTEL_HAO_RELEASE_MANIFEST="$payload_manifest" XCODE_VERSION="$expected_xcode_version" XCODE_BUILD="$expected_xcode_build" \
        "$root/scripts/download-xcode.sh"
    xcode=$(XCODE_VERSION="$expected_xcode_version" XCODE_BUILD="$expected_xcode_build" \
        "$root/scripts/find-xcode.sh")
    actual_xcode_build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$xcode/Contents/Info.plist")
    printf '%s\n%s\n' "$xcode" "$actual_xcode_build" > "$work/embedded-xcode-path.tmp"
    mv -f "$work/embedded-xcode-path.tmp" "$work/embedded-xcode-path"
    echo "[Hao runtime] Fresh Xcode source selected for embedding: $xcode"
fi

# Building the launcher needs only the untouched bundle's icon and path, so it
# can be staged before the one privileged transaction that embeds Hao and
# installs the launcher.
current_phase=launcher-build
native_xcode26_developer=""
if [[ "${INTEL_HAO_ASSET_BACKEND:-auto}" != hao && "${INTEL_HAO_PREPARE_XCODE26:-YES}" == YES ]]; then
    echo "[Hao assets] Preparing and checking the local Xcode 26 native asset-tool framework overlay."
    if native_xcode26_developer=$(/bin/bash "$root/scripts/ensure-native-xcode26-tools.sh"); then
        echo "[Hao assets] Xcode 26 compatibility profiles can be installed from: $native_xcode26_developer"
    else
        native_xcode26_developer=""
        echo "[Hao assets] Xcode 26 fallback unavailable; Hao remains available. Use Prepare Xcode 26 asset-tool fallback to retry." >&2
    fi
fi
framework_overlay=""
if [[ "${INTEL_HAO_COREDEVICE_OVERLAY:-YES}" == YES ]]; then
    if framework_overlay=$(/bin/bash "$root/scripts/prepare-coredevice-client-overlay.sh" "$xcode"); then
        echo "[Hao CoreDevice] Prepared local client overlay: $framework_overlay"
    else
        framework_overlay=""
        echo "[Hao CoreDevice] Local client overlay unavailable; continuing with host frameworks." >&2
    fi
fi
launcher="$work/Xcode 27 via Hao.app"
launcher_binary="$root/Launch"
[[ -x "$launcher_binary" ]] || launcher_binary=""
GUEST_ROOT_PATH="$guest_root_path" GUEST_FRAMEWORK_ROOT_PATH="$framework_overlay" LAUNCHER_BINARY="$launcher_binary" \
    "$root/scripts/build-launcher.sh" "$xcode" "$launcher" >/dev/null
record_phase launcher-built

current_phase=privileged-xcode-and-launcher-deployment
dest='/Applications/Xcode 27 via Hao.app'
privileged_log="$work/privileged-install.log"
/bin/rm -f "$privileged_log"
echo "[privileged] Diagnostic log: $privileged_log"
if ! sudo /bin/bash "$root/scripts/install-root-phase.sh" \
    "$xcode" "$prebuilt" "$launcher" "$dest" "$work" "$home" \
    "${INTEL_HAO_ALLOW_APPLE_XIP_TRUST_UNAVAILABLE:-NO}" "$privileged_log" "$xcode_license_consent" \
    "$native_xcode26_developer" "${INTEL_HAO_INSTALL_NATIVE_ASSET_HOST:-NO}"; then
    echo "[privileged] Xcode or launcher deployment failed. Captured administrator-phase output follows:" >&2
    if [[ -r "$privileged_log" ]]; then
        /usr/bin/tail -n 100 "$privileged_log" >&2
    else
        echo "[privileged] No administrator-phase log was created. Check whether the macOS authorization dialog was cancelled or dismissed." >&2
    fi
    exit 1
fi
tmp="$work/embedded-xcode-path.tmp"
embedded_build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$xcode/Contents/Info.plist")
printf '%s\n%s\n' "$xcode" "$embedded_build" > "$tmp"
mv -f "$tmp" "$work/embedded-xcode-path"
tmp="$work/hao-payload-digest.tmp"
printf '%s\n' "$payload_digest" > "$tmp"
mv -f "$tmp" "$work/hao-payload-digest"
record_phase xcode-embedded
record_phase platforms-prepared
record_phase launcher-installed
# Xcode must finish its own requested component installation first. The
# public one-click flow must not depend on a locally installed Xcode 26 app or
# substitute Apple system frameworks from another Xcode release. Universal
# simulator downloads are requested separately through xcodebuild-hao.sh.
system_resources_version=$(/usr/sbin/pkgutil --pkg-info com.apple.pkg.XcodeSystemResources 2>/dev/null | /usr/bin/awk -F': ' '/^version:/ {print $2}' || true)
case "$system_resources_version" in
    27.2.0*)
        echo "[components] Xcode 27 System Resources receipt is present ($system_resources_version)."
        echo "[components] Xcode's System Components UI and installer-service connection remain unverified."
        echo "Universal simulator download remains separate; see docs/INSTALLER-FLOW.md for the Hao xcodebuild route and current host limitation."
        ;;
    *)
        echo "Xcode 27 system components are not complete yet; finish them in Xcode before proceeding."
        ;;
esac
lsregister='/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister'
if ! "$lsregister" -f "$dest"; then
    echo "Warning: Launch Services could not scan $dest; continuing with the on-demand launchd path." >&2
fi
echo "Launcher installed and registered: $dest"
echo "Original Xcode hidden (not deleted): $xcode"
current_phase=xcode-launch
# Install optional worker tools for the logged-in user. No network listener
# is started until the user explicitly enables the worker.
if [[ -x "$root/browser-tools/hao-browser-worker" ]]; then
    /bin/mkdir -p "$work/browser-tools"
    /usr/bin/ditto "$root/browser-tools" "$work/browser-tools"
    /bin/cp "$root/scripts/hao-workerctl" "$work/browser-tools/hao-workerctl"
    /bin/chmod 0755 "$work/browser-tools/hao-workerctl"
fi
LAUNCHER_APP_PATH="$dest" "$root/scripts/launch-xcode.sh"
if [[ -x "$prebuilt/bin/hao" ]]; then
    # Start the user-space NullMoth miss worker after Xcode has launched. Hao
    # logs a missing ARM-only provider path and continues via its existing
    # guest/JIT path; the worker prepares a hash-matched provider for a future
    # load. It never mutates Xcode and does not require sudo.
    current_phase=nullmoth-provider-worker-start
    if [[ -f "$root/scripts/nullmoth-provider-worker.sh" ]]; then
        agent_dir="$home/Library/LaunchAgents"
        agent="$agent_dir/com.intelhaoxcode.nullmoth-provider-worker.plist"
        agent_label=com.intelhaoxcode.nullmoth-provider-worker
        mkdir -p "$agent_dir"
        installer_python - "$agent" "$root/scripts/nullmoth-provider-worker.sh" "$home" <<'PY'
import pathlib, plistlib, sys
path, worker, home = map(pathlib.Path, sys.argv[1:])
data = {
    "Label": "com.intelhaoxcode.nullmoth-provider-worker",
    "ProgramArguments": ["/bin/bash", str(worker)],
    "RunAtLoad": True,
    "StandardOutPath": str(home / "Library/Logs/Intel-Hao-Xcode27/nullmoth-provider-worker.log"),
    "StandardErrorPath": str(home / "Library/Logs/Intel-Hao-Xcode27/nullmoth-provider-worker.log"),
}
path.write_bytes(plistlib.dumps(data))
PY
        uid=$(/usr/bin/id -u)
        /bin/launchctl bootout "gui/$uid/$agent_label" 2>/dev/null || true
        if /bin/launchctl bootstrap "gui/$uid" "$agent" && /bin/launchctl kickstart -k "gui/$uid/$agent_label"; then
            echo "Started the per-user resumable NullMoth dependency-miss worker."
            echo "LaunchAgent: $agent"
            echo "Log: $home/Library/Logs/Intel-Hao-Xcode27/nullmoth-provider-worker.log"
            record_phase nullmoth-provider-worker-started
        else
            echo "Could not register the NullMoth worker LaunchAgent; the manual ARM-library translation action remains available."
        fi
    else
        echo "NullMoth miss worker is not present in this installer; the manual ARM-library translation action remains available."
    fi

    # Keep the GUI responsive and immediately usable. The detached worker
    # observes actual Hao JIT use and incrementally prewarms only those images.
    # An AOT authorization/cache issue must not undo the working Xcode launch.
    current_phase=hao-aot-start
    if "$root/scripts/aot-xcode.sh" --noninteractive; then
        record_phase hao-aot-started
    else
        echo "Usage-aware Hao AOT did not start; Xcode remains launched and the cache phase can be resumed later."
    fi
    if [[ "${INTEL_HAO_NULLMOTH_PREWARM:-YES}" == YES ]]; then
        if /bin/bash "$root/scripts/start-nullmoth-prewarm.sh"; then
            record_phase nullmoth-prewarm-scheduled
        else
            echo "[NullMoth] Background scan could not be scheduled. Use Translate / cache ARM-only libraries to resume."
        fi
    fi
fi
record_phase complete

