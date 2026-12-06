#!/bin/bash
set -euo pipefail

if [[ "$(/usr/bin/id -u)" != 0 ]]; then
    echo "Run this system-framework step through sudo." >&2
    exit 77
fi

source_xcode="${1:-${XCODE26_APP_PATH:-/Applications/Xcode.app}}"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$source_xcode/Contents/Info.plist" 2>/dev/null || true)
build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$source_xcode/Contents/Info.plist" 2>/dev/null || true)
[[ "$version" == 26.5 && -n "$build" ]] || {
    echo "Need the installed Xcode 26.5 app as a local source; found $version ($build) at $source_xcode." >&2
    exit 65
}

# Do not update frameworks while Xcode or its simulator service may be using
# them. A completed simulator download can be retried after the next launch.
for process_name in Xcode CoreSimulatorService simdiskimaged Simulator simctl; do
    # pgrep can fail on this host when sysmond is unavailable, even when the
    # process inventory is otherwise usable. The script runs as root, so a
    # signal-0 check can safely inspect all owners without sending a signal.
    if /usr/bin/killall -0 "$process_name" >/dev/null 2>&1; then
        process_status=0
    else
        process_status=$?
    fi
    if [[ "$process_status" == 0 ]]; then
        echo "$process_name is still running. Quit Xcode and wait for simulator services to exit first." >&2
        exit 75
    elif [[ "$process_status" != 1 ]]; then
        echo "Could not confirm that $process_name is stopped (pgrep status $process_status); refusing system framework changes." >&2
        exit 75
    fi
done

pkg="$source_xcode/Contents/Resources/Packages/XcodeSystemResources.pkg"
[[ -f "$pkg" ]] || { echo "Xcode 26.5 System Resources package missing: $pkg" >&2; exit 69; }
private=/Library/Developer/PrivateFrameworks
[[ -d "$private" ]] || { echo "Developer private-framework directory missing: $private" >&2; exit 69; }
package_hash=$(/usr/bin/shasum -a 256 "$pkg" | /usr/bin/awk '{print $1}')
names=(CoreSimulator CoreDevice CoreDeviceUtilities ROCKit DVTDownloads)

tmp=$(/usr/bin/mktemp -d /private/tmp/intel-hao-simulator-host.XXXXXX)
stage=$(/usr/bin/mktemp -d "$private/.Intel-Hao-Xcode27-stage.XXXXXX")
backup="$private/.Intel-Hao-Xcode27-originals-$(/bin/date +%Y%m%d%H%M%S)"
marker="$private/.Intel-Hao-Xcode27-simulator-host.json"
committed=0
marker_written=0
rollback() {
    status=$?
    if [[ "$committed" != 1 && -d "$backup" ]]; then
        for name in DVTDownloads ROCKit CoreDeviceUtilities CoreDevice CoreSimulator; do
            live="$private/$name.framework"
            saved="$backup/$name.framework"
            if [[ -e "$saved" ]]; then
                /bin/rm -rf "$live"
                /bin/mv "$saved" "$live"
            fi
        done
    fi
    if [[ "$committed" != 1 && "$marker_written" == 1 ]]; then
        /bin/rm -f "$marker" "$marker.tmp"
    fi
    /bin/rm -rf "$tmp" "$stage"
    exit "$status"
}
trap rollback EXIT INT TERM

if [[ -f "$marker" ]] && /usr/bin/python3 - "$marker" "$package_hash" <<'PY'
import json, sys
try: ok=json.load(open(sys.argv[1])).get('source_package_sha256') == sys.argv[2]
except Exception: ok=False
raise SystemExit(0 if ok else 1)
PY
then
    ready=1
    for name in "${names[@]}"; do
        archs=$(/usr/bin/lipo -archs "$private/$name.framework/Versions/A/$name" 2>/dev/null || true)
        [[ " $archs " == *" x86_64 "* && " $archs " == *" arm64e "* ]] || ready=0
    done
    if [[ "$ready" == 1 ]]; then
        service="$private/CoreSimulator.framework/Versions/A/XPCServices/com.apple.CoreSimulator.CoreSimulatorService.xpc/Contents/MacOS/com.apple.CoreSimulator.CoreSimulatorService"
        archs=$(/usr/bin/lipo -archs "$service" 2>/dev/null || true)
        if [[ " $archs " == *" x86_64 "* && " $archs " == *" arm64e "* ]]; then
            committed=1
            echo "Xcode 26.5 Intel-capable simulator host frameworks are already installed."
            exit 0
        fi
    fi
fi

# A marker from a prior attempt is not proof the system files are still
# universal: Xcode's component installer can replace them after the marker was
# written. Remove any stale marker before starting a fresh transaction.
/bin/rm -f "$marker" "$marker.tmp"

expanded="$tmp/expanded"
/usr/sbin/pkgutil --expand-full "$pkg" "$expanded"
payload="$expanded/Payload/Library/Developer/PrivateFrameworks"

verify_intel_binary() {
    name=$1
    binary=$2
    [[ -f "$binary" ]] || { echo "Missing $name binary: $binary" >&2; return 1; }
    archs=$(/usr/bin/lipo -archs "$binary")
    [[ " $archs " == *" x86_64 "* ]] || { echo "$name has no Intel x86_64 slice: $archs" >&2; return 1; }
    [[ " $archs " == *" arm64e "* ]] || { echo "$name is missing the preserved arm64e slice: $archs" >&2; return 1; }
    details=$(/usr/bin/codesign -d -vvv --arch x86_64 "$binary" 2>&1 || true)
    printf '%s\n' "$details" | /usr/bin/grep -q '^TeamIdentifier=59GAB85EFG$' || {
        echo "$name x86_64 slice is not signed by Apple's Xcode team." >&2
        return 1
    }
    signature_status=0
    signature=$(/usr/bin/codesign --verify --deep --strict --arch x86_64 "$binary" 2>&1) || signature_status=$?
    if [[ "$signature_status" != 0 ]]; then
        case "$signature" in
            *CSSMERR_TP_NOT_TRUSTED*) ;;
            *) echo "$name x86_64 code signature failed structural verification: $signature" >&2; return 1 ;;
        esac
    fi
}

for name in "${names[@]}"; do
    framework="$payload/$name.framework"
    [[ -d "$framework" ]] || { echo "$name.framework is absent from Xcode 26.5 payload." >&2; exit 69; }
    /usr/bin/ditto "$framework" "$stage/$name.framework"
    verify_intel_binary "$name" "$stage/$name.framework/Versions/A/$name"
done
service="$stage/CoreSimulator.framework/Versions/A/XPCServices/com.apple.CoreSimulator.CoreSimulatorService.xpc/Contents/MacOS/com.apple.CoreSimulator.CoreSimulatorService"
verify_intel_binary CoreSimulatorService "$service"

# Xcode 27's pkg receipt stays installed. Only these versioned host
# frameworks are swapped; the Xcode 26.5 originals remain in the dated folder.
/bin/mkdir -m 700 "$backup"
for name in "${names[@]}"; do
    live="$private/$name.framework"
    saved="$backup/$name.framework"
    [[ -d "$live" ]] || { echo "Expected existing framework missing: $live" >&2; exit 69; }
    /bin/mv "$live" "$saved"
    /bin/mv "$stage/$name.framework" "$live"
    /usr/sbin/chown -Rh root:wheel "$live"
done

/usr/bin/python3 - "$marker" "$source_xcode" "$build" "$package_hash" "$backup" <<'PY'
import json, os, sys
path, source, build, digest, backup=sys.argv[1:]
data={
    'schema_version': 1,
    'source_xcode': os.path.realpath(source),
    'source_xcode_version': '26.5',
    'source_xcode_build': build,
    'source_package_sha256': digest,
    'replaced_frameworks': ['CoreSimulator', 'CoreDevice', 'CoreDeviceUtilities', 'ROCKit', 'DVTDownloads'],
    'backup_directory': backup,
    'architecture': 'x86_64 arm64e',
    'xcode27_component_receipt_changed': False,
}
with open(path+'.tmp','w') as f: json.dump(data,f,indent=2); f.write('\n')
os.replace(path+'.tmp',path)
PY
marker_written=1
for name in "${names[@]}"; do
    verify_intel_binary "$name" "$private/$name.framework/Versions/A/$name"
done
verify_intel_binary CoreSimulatorService "$private/CoreSimulator.framework/Versions/A/XPCServices/com.apple.CoreSimulator.CoreSimulatorService.xpc/Contents/MacOS/com.apple.CoreSimulator.CoreSimulatorService"

committed=1
echo "Installed Xcode 26.5 Intel-capable simulator host frameworks."
echo "The Xcode 27 System Resources receipt was left unchanged."
echo "Original system frameworks retained at: $backup"
