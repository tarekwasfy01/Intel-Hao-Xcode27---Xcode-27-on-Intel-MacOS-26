#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/installer-python.sh"
root="$(cd "$(dirname "$0")/.." && pwd)"

app=${LAUNCHER_APP_PATH:-'/Applications/Xcode 27 via Hao.app'}
[[ -d "$app" ]] || { echo "Hao launcher not found: $app" >&2; exit 2; }
launcher="$app/Contents/MacOS/Launch"
[[ -x "$launcher" ]] || { echo "Hao launcher executable missing: $launcher" >&2; exit 2; }
lsregister='/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister'
if ! "$lsregister" -f "$app"; then
    # Launch Services may fail to scan an experimental app bundle on Tahoe
    # (observed -10822 from Spotlight). The registered GUI LaunchAgent remains
    # a valid launch path, so registration failure must not block CLI launch.
    echo "Warning: Launch Services could not scan $app; continuing with launchd." >&2
fi

# Xcode must be launched by launchd in the logged-in GUI bootstrap session.
# Starting it as a child of Terminal/Codex can abort during HIServices app
# registration. Keep this on-demand agent outside ~/Library/LaunchAgents so
# it does not start Xcode automatically at every login.
uid=$(/usr/bin/id -u)
domain="gui/$uid"
label='com.intelhaoxcode.xcode27'
work="${INTEL_HAO_SUPPORT_DIR:-${HOME:?HOME is not set}/Library/Application Support/Intel-Hao-Xcode27}"
mkdir -p "$work"
mkdir -p "${HOME:?HOME is not set}/Library/Logs/Intel-Hao-Xcode27"
plist="$work/$label.plist"
nullmoth_fingerprint=""
if [[ -x "$root/scripts/nullmoth-provider-fingerprint.sh" ]]; then
    if [[ -n "${INTEL_HAO_NULLMOTH_PAYLOAD:-}" ]]; then
        nullmoth_fingerprint=$(INTEL_HAO_NULLMOTH_PAYLOAD="$INTEL_HAO_NULLMOTH_PAYLOAD" \
            DEVELOPER_DIR="" \
            /bin/bash "$root/scripts/nullmoth-provider-fingerprint.sh")
    else
        nullmoth_fingerprint=$(DEVELOPER_DIR="" /bin/bash "$root/scripts/nullmoth-provider-fingerprint.sh")
    fi
fi

installer_python - "$plist" "$label" "$launcher" "$nullmoth_fingerprint" "$@" <<'PY'
import plistlib, sys
path, label, executable, nullmoth_fingerprint, *args = sys.argv[1:]
data = {
    'Label': label,
    'ProgramArguments': [executable, *args],
    'RunAtLoad': True,
    'KeepAlive': False,
    'StandardOutPath': __import__('os').path.expanduser('~/Library/Logs/Intel-Hao-Xcode27/launchd-start.log'),
    'StandardErrorPath': __import__('os').path.expanduser('~/Library/Logs/Intel-Hao-Xcode27/launchd-start.log'),
}
data['EnvironmentVariables'] = {
    'HAO_NULLMOTH_CACHE': __import__('os').path.expanduser('~/Library/Application Support/Intel-Hao-Xcode27/nullmoth-runtime-cache'),
    'HAO_NULLMOTH_MISS_QUEUE': __import__('os').path.expanduser('~/Library/Application Support/Intel-Hao-Xcode27/nullmoth-misses.tsv'),
    'HAO_NULLMOTH_ENABLE_PROVIDERS': '1',
    'HAO_NULLMOTH_PREFER_PROVIDER': '1',
    # Let the resumable AOT worker observe which signed Xcode images actually
    # incur JIT work. Hao restricts this switch to reporting; it does not
    # change translation, trust, or library-validation policy.
    'HAO_AOT_USE': __import__('os').environ.get('INTEL_HAO_AOT_USE', '1'),
    # Hao applies the JSC fallback only inside translated actool/ibtoold
    # processes. Keep the setting as a runtime policy input; do not disable
    # JavaScriptCore JIT globally for Xcode or unrelated child tools.
    'INTEL_HAO_JSC_USE_JIT': __import__('os').environ.get('INTEL_HAO_JSC_USE_JIT', '0'),
}
if nullmoth_fingerprint:
    data['EnvironmentVariables']['HAO_NULLMOTH_TOOL_FINGERPRINT'] = nullmoth_fingerprint
if __import__('os').environ.get('INTEL_HAO_DIAGNOSTICS') == 'YES':
    # Opt-in, low-volume diagnostics. Targeted runtime tracing is capped in
    # libhao; the launcher writes output to launcher.log.
    data['EnvironmentVariables'].update({'HAO_VERBOSE': '1', 'HAO_BRIDGE_STATS': '1'})
with open(path, 'wb') as f:
    plistlib.dump(data, f)
PY

if /bin/launchctl print "$domain/$label" >/dev/null 2>&1; then
    details=$(/bin/launchctl print "$domain/$label" 2>&1 || true)
    if printf '%s\n' "$details" | grep -q 'state = running'; then
        echo "Xcode via Hao is already running in $domain."
        exit 0
    fi
    # A loaded job keeps its old ProgramArguments even after its plist changes.
    # Unload an exited job before bootstrapping the updated no-project args.
    /bin/launchctl bootout "$domain/$label" >/dev/null 2>&1 || true
fi
/bin/launchctl bootstrap "$domain" "$plist"

echo "Started Xcode via Hao through launchd in $domain."
echo "LaunchAgent definition: $plist"
