#!/bin/bash
set -euo pipefail
[[ $(id -u) == 0 ]] || { echo "Run as administrator." >&2; exit 1; }
xcode=${1:-/Applications/Xcode.app}
main="$xcode/Contents/MacOS/Xcode"
helper="$(cd "$(dirname "$0")" && pwd)/repair-xcode-main-library-validation.py"
[[ -d "$xcode/Contents/MacOS/HaoRuntime" && -f "$main" ]] || { echo "Not a Hao Xcode bundle." >&2; exit 1; }
if /usr/bin/pgrep -x Xcode >/dev/null; then
    echo "Quit Xcode normally before repairing its executable." >&2
    exit 1
fi
work=$(/usr/bin/mktemp -d /private/var/tmp/hao-xcode-lv.XXXXXX)
chmod 700 "$work"
tmp=$(/usr/bin/mktemp "$xcode/Contents/MacOS/.Xcode-lv.XXXXXX")
trap 'rm -f "$tmp"' EXIT
/bin/cp -p "$main" "$work/Xcode.original"
/usr/bin/python3 "$helper" "$main" --output "$work/Xcode.corrected"
/bin/cat "$work/Xcode.corrected" > "$tmp"
/usr/sbin/chown root:wheel "$tmp"
/bin/chmod 755 "$tmp"
/bin/mv -f "$tmp" "$main"
signature=$(/usr/bin/codesign -d -vvv --arch x86_64 "$main" 2>&1 || true)
if [[ "$signature" != *"flags="*"library-validation"* ]]; then
    /bin/cp -p "$work/Xcode.original" "$main"
    echo "Flag verification failed; original restored." >&2
    exit 1
fi
echo "Explicit library-validation flag installed. Original saved at $work/Xcode.original"
echo "Open Xcode 27 via Hao and retry System Components."
