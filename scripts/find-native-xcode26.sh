#!/bin/bash
# Locate a separately installed Xcode 26. Never use a Hao-modified bundle.
set -euo pipefail
support=${INTEL_HAO_SUPPORT_DIR:-"${HOME:?HOME is not set}/Library/Application Support/Intel-Hao-Xcode27"}
cache_dir=${INTEL_HAO_XCODE26_CACHE_DIR:-"$support/xcode26-installations"}
for app in "${INTEL_HAO_XCODE26_APP:-}" /Applications/Xcode.app /Applications/Xcode-26*.app /Applications/Xcode_26*.app \
           "$HOME"/Applications/Xcode.app "$HOME"/Applications/Xcode-26*.app "$HOME"/Applications/Xcode_26*.app \
           "$cache_dir"/Xcode.app "$cache_dir"/Xcode-26*.app "$cache_dir"/Xcode_26*.app; do
    [[ -n "$app" && -f "$app/Contents/Info.plist" ]] || continue
    [[ ! -e "$app/Contents/MacOS/HaoRuntime" ]] || continue
    version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist" 2>/dev/null || true)
    [[ "$version" == 26.* || "$version" == 26 ]] || continue
    dev="$app/Contents/Developer"
    for tool in actool ibtool ibtoold; do
        [[ -x "$dev/usr/bin/$tool" ]] && /usr/bin/lipo "$dev/usr/bin/$tool" -verify_arch x86_64 >/dev/null 2>&1 || continue 2
    done
    stat_cache="$dev/Toolchains/XcodeDefault.xctoolchain/usr/bin/clang-stat-cache"
    [[ -x "$stat_cache" ]] && /usr/bin/lipo "$stat_cache" -verify_arch x86_64 >/dev/null 2>&1 || continue
    printf '%s\n' "$dev"
    exit 0
done
exit 1
