#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
"$root/scripts/check-host.sh"

xcode=$(XCODE_VERSION=${XCODE_VERSION:-27.2} "$root/scripts/find-xcode.sh" 2>/dev/null) || {
    "$root/scripts/download-xcode.sh" >/dev/null
    xcode=$(XCODE_VERSION=${XCODE_VERSION:-27.2} "$root/scripts/find-xcode.sh")
}
prebuilt=$("$root/scripts/fetch-prebuilt-hao.sh")

cat <<EOF
This prototype will modify Xcode in place, install a launcher in /Applications,
and hide the original Xcode bundle. It does not create an Xcode backup.
Xcode: $xcode

Continue only if this exact Xcode/Tahoe build has a published Hao release.
EOF
[[ "${INTEL_HAO_CONFIRM_INSTALL:-}" == "YES" ]] || {
    echo "Set INTEL_HAO_CONFIRM_INSTALL=YES after reviewing the plan." >&2
    exit 64
}

"$root/scripts/embed-xcode.sh" "$xcode" "$prebuilt"
launcher="$root/dist/Xcode 27 via Hao.app"
LAUNCHER_BINARY="$prebuilt/bin/Launch" "$root/scripts/build-launcher.sh" "$xcode" "$launcher" >/dev/null

dest='/Applications/Xcode 27 via Hao.app'
sudo ditto "$launcher" "$dest"
codesign --verify --strict "$dest"
sudo chflags hidden "$xcode"
echo "Launcher installed at: $dest"
echo "Original Xcode hidden (not deleted): $xcode"
echo "Launch from Finder or scripts/launch-xcode.sh in a logged-in desktop session."

