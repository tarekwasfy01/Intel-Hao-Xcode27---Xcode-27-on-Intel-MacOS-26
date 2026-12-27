#!/bin/bash
set -euo pipefail

if [[ $# -lt 7 || $# -gt 11 ]]; then
    echo "Usage: $0 Xcode.app prebuilt-Hao launcher.app destination.app support-directory home-directory trust-unavailable [diagnostic-log] [license-consent] [Xcode26-Developer-dir]" >&2
    exit 64
fi

xcode=$1
prebuilt=$2
launcher=$3
destination=$4
support=$5
user_home=$6
trust_unavailable=${7:-NO}
diagnostic_log=${8:-}
license_consent=${9:-NO}
xcode26_developer=${10:-}
payload="$(cd "$(dirname "$0")/.." && pwd)"

export HOME="$user_home"
export INTEL_HAO_SUPPORT_DIR="$support"
export PYTHONDONTWRITEBYTECODE=1
# The privileged phase runs through Authorization Services, whose sanitized
# environment does not inherit the Launcher's PATH. Select the bundled Python
# here so helper subprocesses inside embed-xcode.sh (including its python3
# workers) resolve to the signed installer runtime instead of a missing or
# mismatched system interpreter.
source "$payload/scripts/installer-python.sh"
/bin/bash "$payload/scripts/validate-xcode-target.sh" "$xcode" "$prebuilt/manifest.json"
if [[ -n "$diagnostic_log" ]]; then
    /bin/mkdir -p "$(/usr/bin/dirname "$diagnostic_log")"
    /usr/bin/touch "$diagnostic_log"
    /bin/chmod 644 "$diagnostic_log"
    exec > >(/usr/bin/tee -a "$diagnostic_log") 2>&1
fi

# Keep every mutation of /Applications and the protected Xcode bundle in one
# Authorization Services request. The private work directory is removed even
# if Hao embedding or launcher deployment fails partway through.
runtime="$xcode/Contents/MacOS/HaoRuntime"
embedded_marker="$support/embedded-xcode-path"
expected_build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$xcode/Contents/Info.plist")
embedded_ok=NO
runtime_matches_payload=NO
if [[ -f "$runtime/libhao.dylib" && -f "$runtime/libhao_identity.dylib" &&
      -f "$prebuilt/lib/libhao.dylib" && -f "$prebuilt/lib/libhao_identity.dylib" ]] &&
   /usr/bin/cmp -s "$runtime/libhao.dylib" "$prebuilt/lib/libhao.dylib" &&
   /usr/bin/cmp -s "$runtime/libhao_identity.dylib" "$prebuilt/lib/libhao_identity.dylib"; then
    runtime_matches_payload=YES
fi
if [[ -f "$prebuilt/lib/libhao_swift_compat.dylib" ]] &&
   ! /usr/bin/cmp -s "$runtime/libhao_swift_compat.dylib" "$prebuilt/lib/libhao_swift_compat.dylib"; then
    runtime_matches_payload=NO
fi
if [[ -f "$prebuilt/lib/libhao_integer_leaf.dylib" ]] &&
   ! /usr/bin/cmp -s "$runtime/libhao_integer_leaf.dylib" "$prebuilt/lib/libhao_integer_leaf.dylib"; then
    runtime_matches_payload=NO
fi
for library in libhao_unicorn_leaf.dylib libunicorn.2.dylib libhao_dynarmic_leaf.dylib libhao_lumenwing_dynarmic.dylib; do
    if [[ -f "$prebuilt/lib/$library" ]]; then
        /usr/bin/cmp -s "$runtime/$library" "$prebuilt/lib/$library" || runtime_matches_payload=NO
    elif [[ -f "$runtime/$library" ]]; then
        runtime_matches_payload=NO
    fi
done
if [[ -f "$prebuilt/bin/hao" ]] && ! /usr/bin/cmp -s "$runtime/hao" "$prebuilt/bin/hao"; then
    runtime_matches_payload=NO
fi
tool_stubs_match_policy=NO
if [[ -d "$runtime" ]] && installer_python "$payload/scripts/validate-xcode-tool-stubs.py" "$xcode"; then
    tool_stubs_match_policy=YES
fi
if [[ -d "$runtime" && -f "$embedded_marker" ]]; then
    marker_path=$(sed -n '1p' "$embedded_marker")
    archs=$(/usr/bin/lipo -archs "$xcode/Contents/MacOS/Xcode" 2>/dev/null || true)
    if [[ "$marker_path" == "$xcode" &&
          "$runtime_matches_payload" == YES &&
          "$tool_stubs_match_policy" == YES &&
          "$archs" == *x86_64* ]]; then
        embedded_ok=YES
    fi
fi
if [[ -d "$runtime" && "$embedded_ok" != YES ]]; then
    if [[ "$runtime_matches_payload" != YES ]]; then
        echo "[privileged] The embedded Hao runtime does not match the installer's selected payload: $runtime" >&2
        echo "[privileged] Refusing to launch Xcode with a stale runtime. Resume must restore pristine Xcode from the cached Apple XIP, then embed this payload." >&2
    elif [[ "$tool_stubs_match_policy" != YES ]]; then
        echo "[privileged] An Xcode Intel entry point failed the required signature policy." >&2
        echo "[privileged] Refusing to accept this existing embed; resume must restore pristine Xcode and re-embed the developer tools." >&2
    else
        echo "[privileged] Found an incomplete or unrecorded HaoRuntime in $xcode. Refusing to treat it as a completed embed. Resume must restore Xcode from the cached Apple XIP first." >&2
    fi
    exit 73
fi

if [[ "$embedded_ok" != YES ]]; then
    tmp=$(/usr/bin/mktemp -d /private/var/tmp/intel-hao-xcode27-embed.XXXXXX)
    /bin/chmod 700 "$tmp"
    trap '/bin/rm -rf "$tmp"' EXIT
    TMPDIR="$tmp" INTEL_HAO_ALLOW_APPLE_XIP_TRUST_UNAVAILABLE="$trust_unavailable" \
        /bin/bash "$payload/scripts/embed-xcode.sh" "$xcode" "$prebuilt"
    /usr/bin/cmp -s "$runtime/libhao.dylib" "$prebuilt/lib/libhao.dylib" || {
        echo "[privileged] Embedded libhao.dylib differs from the selected installer payload." >&2
        exit 65
    }
    /usr/bin/cmp -s "$runtime/libhao_identity.dylib" "$prebuilt/lib/libhao_identity.dylib" || {
        echo "[privileged] Embedded libhao_identity.dylib differs from the selected installer payload." >&2
        exit 65
    }
    if [[ -f "$prebuilt/lib/libhao_swift_compat.dylib" ]]; then
        /usr/bin/cmp -s "$runtime/libhao_swift_compat.dylib" "$prebuilt/lib/libhao_swift_compat.dylib" || {
            echo "[privileged] Embedded Swift compatibility helper differs from the payload." >&2
            exit 65
        }
    fi
    if [[ -f "$prebuilt/lib/libhao_integer_leaf.dylib" ]]; then
        /usr/bin/cmp -s "$runtime/libhao_integer_leaf.dylib" "$prebuilt/lib/libhao_integer_leaf.dylib" || exit 65
    fi
    for library in libhao_unicorn_leaf.dylib libunicorn.2.dylib libhao_dynarmic_leaf.dylib libhao_lumenwing_dynarmic.dylib; do
        if [[ -f "$prebuilt/lib/$library" ]]; then
            /usr/bin/cmp -s "$runtime/$library" "$prebuilt/lib/$library" || exit 65
        fi
    done
    /usr/bin/cmp -s "$runtime/hao" "$prebuilt/bin/hao" || exit 65
    installer_python "$payload/scripts/validate-xcode-tool-stubs.py" "$xcode"
    # Embedding is complete even if a later profile or launcher step fails.
    # Record it now so a retry can reuse the verified bundle.
    marker_tmp=$(/usr/bin/mktemp "$support/.embedded-xcode-path.XXXXXX")
    /usr/bin/printf '%s\n%s\n' "$xcode" "$expected_build" > "$marker_tmp"
    /usr/sbin/chown "$(/usr/bin/stat -f '%u:%g' "$user_home")" "$marker_tmp"
    /bin/chmod 644 "$marker_tmp"
    /bin/mv -f "$marker_tmp" "$embedded_marker"
    /bin/rm -rf "$tmp"
    trap - EXIT
    echo "[privileged] Hao embedding completed."
else
    echo "[privileged] A completed Hao embed for this exact Xcode build is recorded; keeping the existing runtime."
fi

# Simulator profile repair is an optional development feature. It must not be
# a prerequisite for installing Xcode or producing macOS/iOS device builds.
/bin/bash "$payload/scripts/run-optional-simulator-profile-repair.sh" \
    "$payload/scripts/repair-xcode27-simulator-profile-compat.py"

# Retain the matching legacy device profiles used by the successful
# Hao device build. Host framework replacement remains explicitly optional.
if [[ -n "$xcode26_developer" && -x "$xcode26_developer/usr/bin/actool" ]]; then
    xcode26_app=$(cd "$xcode26_developer/../.." && pwd)
    host_ready=NO
    if [[ "${11:-NO}" == YES ]]; then
        echo "[simulator-host] Optional Intel host framework repair requested."
        if /bin/bash "$payload/scripts/install-intel-simulator-host-frameworks.sh" "$xcode26_app"; then
            host_ready=YES
        else
            echo "[simulator-host] Host repair deferred or failed; close Xcode and Simulator before retrying." >&2
        fi
    fi
    echo "[privileged] Installing matching legacy device profiles from $xcode26_app."
    /bin/bash "$payload/scripts/install-xcode26-simulator-device-profiles.sh" "$xcode26_app"
    source "$payload/scripts/installer-python.sh"
    installer_python "$payload/scripts/repair-xcode27-simulator-profile-compat.py" --legacy-asset-profiles --apply
    installer_python "$payload/scripts/repair-xcode27-simulator-profile-compat.py" --legacy-asset-profiles --verify
    if [[ "$host_ready" == YES ]]; then
        if /bin/launchctl print system/com.apple.CoreSimulator.simdiskimaged >/dev/null 2>&1; then
            /bin/launchctl kickstart -k system/com.apple.CoreSimulator.simdiskimaged || true
        fi
    fi
else
    echo "[Hao assets] No Xcode 26 profile source was prepared; keeping existing profiles." >&2
fi

/bin/mkdir -p "$support/disabled-platforms"
/bin/bash "$payload/scripts/disable-unsupported-platforms.sh" \
    "$xcode" "$support/disabled-platforms"

launcher_stage=$(/usr/bin/mktemp -d "$(dirname "$destination")/.intel-hao-launcher.XXXXXX")
trap '/bin/rm -rf "$launcher_stage"' EXIT
/usr/bin/ditto "$launcher" "$launcher_stage/new.app"
/usr/bin/codesign --verify --strict "$launcher_stage/new.app"
if [[ -e "$destination" ]]; then
    launcher_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$destination/Contents/Info.plist")
    [[ "$launcher_id" == com.intelhaoxcode.xcode27-launcher ]] || {
        echo "[privileged] The destination belongs to a different application: $destination" >&2
        exit 65
    }
    /bin/mv "$destination" "$launcher_stage/previous.app"
fi
if ! /bin/mv "$launcher_stage/new.app" "$destination"; then
    if [[ -d "$launcher_stage/previous.app" ]]; then
        if ! /bin/mv "$launcher_stage/previous.app" "$destination"; then
            trap - EXIT
            echo "[privileged] Previous launcher retained at: $launcher_stage/previous.app" >&2
        fi
    fi
    exit 73
fi
/bin/bash "$payload/scripts/cleanup-obsolete-launchers.sh" "$destination"
/usr/bin/codesign --verify --strict "$destination"
if ! /usr/bin/chflags hidden "$xcode"; then
    echo "[privileged] The launcher was installed. Finder could not hide the original Xcode bundle." >&2
fi

if [[ "$license_consent" == YES ]]; then
    echo "[Xcode license] Saving your acceptance with the embedded Xcode 27 xcodebuild."
    if installer_python - "$xcode/Contents/Developer" <<'PY'
import os
import subprocess
import sys

developer = sys.argv[1]
command = [os.path.join(developer, "usr/bin/xcodebuild"), "-license", "accept"]
try:
    result = subprocess.run(
        command, env={**os.environ, "DEVELOPER_DIR": developer},
        stdin=subprocess.DEVNULL, timeout=120,
    )
except (OSError, subprocess.TimeoutExpired) as exc:
    print(f"[Xcode license] {exc}", file=sys.stderr)
    raise SystemExit(1)
raise SystemExit(result.returncode)
PY
    then
        echo "[Xcode license] Xcode saved your acceptance."
    else
        echo "[Xcode license] Xcode could not save your acceptance. The agreement may still appear at startup." >&2
    fi
fi

echo "[privileged] Xcode platform handling and launcher installation completed."
