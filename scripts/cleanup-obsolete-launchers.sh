#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
home=${HOME:?HOME is not set}
keep=${1:-/Applications/Xcode 27 via Hao.app}
work=${INTEL_HAO_SUPPORT_DIR:-"$home/Library/Application Support/Intel-Hao-Xcode27"}
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

candidates=(
    "$home/Applications/Xcode 27 via Hao.app"
    "$root/dist/Xcode 27 via Hao.app"
    "$work/Xcode 27 via Hao.app"
)

for app in "${candidates[@]}"; do
    [[ "$app" != "$keep" && -e "$app" ]] || continue
    if [[ -d "$app" && "$(basename "$app")" == "Xcode 27 via Hao.app" ]]; then
        "$lsregister" -u "$app" >/dev/null 2>&1 || true
        rm -rf -- "$app"
        printf 'Removed obsolete launcher: %s\n' "$app"
    else
        printf 'Skipped non-launcher path: %s\n' "$app" >&2
        exit 65
    fi
done
