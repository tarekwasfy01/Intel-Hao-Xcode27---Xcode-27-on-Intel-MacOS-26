#!/bin/bash
set -euo pipefail

expected=${XCODE_VERSION:-27.2}
case "$expected" in *.0) expected=${expected%.0} ;; esac
candidates=()
if [[ -n "${XCODE_APP_PATH:-}" ]]; then candidates+=("$XCODE_APP_PATH"); fi
for app in "/Applications/Xcode-27.2"*.app "$HOME/Applications/Xcode-27.2"*.app; do
    [[ -d "$app" ]] && candidates+=("$app")
done
candidates+=("/Applications/Xcode.app" "$HOME/Applications/Xcode.app")

for app in "${candidates[@]}"; do
    [[ -d "$app" ]] || continue
    version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist" 2>/dev/null || true)
    build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Contents/Info.plist" 2>/dev/null || true)
    [[ "$version" == "$expected" && -x "$app/Contents/MacOS/Xcode" ]] || continue

    # Embedding Hao replaces the Apple-signed launcher. Never mistake that
    # modified app for a clean source on a later installer run.
    main="$app/Contents/MacOS/Xcode"
    signature=$(codesign -d -vvv --arch arm64 "$main" 2>&1) || continue
    printf '%s\n' "$signature" | grep -q '^Authority=Apple Mac OS Application Signing$' || continue
    printf '%s\n' "$signature" | grep -q '^TeamIdentifier=59GAB85EFG$' || continue
    codesign --verify --strict --arch arm64 "$main" >/dev/null 2>&1 || continue
    codesign --verify --deep --strict "$app" >/dev/null 2>&1 || continue

    printf '%s\n' "$app"
    printf 'Found pristine Apple-signed Xcode %s (%s) at %s\n' "$version" "$build" "$app" >&2
    exit 0
done

echo "A pristine Apple-signed Xcode $expected was not found. Modified Hao bundles are not valid embedding sources." >&2
echo "Set XCODE_APP_PATH to the untouched Apple Xcode .app bundle, or let download-xcode.sh obtain it." >&2
exit 2
