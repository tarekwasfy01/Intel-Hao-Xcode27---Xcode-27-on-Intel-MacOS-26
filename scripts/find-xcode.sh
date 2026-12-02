#!/bin/bash
set -euo pipefail

expected=${XCODE_VERSION:-27.2}
candidates=()
if [[ -n "${XCODE_APP_PATH:-}" ]]; then candidates+=("$XCODE_APP_PATH"); fi
candidates+=("/Applications/Xcode-27.2.0.app" "/Applications/Xcode.app")

for app in "${candidates[@]}"; do
    [[ -d "$app" ]] || continue
    version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist" 2>/dev/null || true)
    build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Contents/Info.plist" 2>/dev/null || true)
    if [[ "$version" == "$expected" && -x "$app/Contents/MacOS/Xcode" ]]; then
        printf '%s\n' "$app"
        printf 'Found Xcode %s (%s) at %s\n' "$version" "$build" "$app" >&2
        exit 0
    fi
done

echo "Xcode $expected was not found. Set XCODE_APP_PATH to its .app bundle." >&2
exit 2
