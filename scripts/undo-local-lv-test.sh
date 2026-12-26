#!/bin/bash
set -euo pipefail
[[ $(id -u) == 0 ]] || exit 1
backup=/private/var/tmp/hao-xcode-lv.nRMJvL/Xcode.original
main=/Applications/Xcode.app/Contents/MacOS/Xcode
helper=/Users/tarek/Desktop/AppleApps/Intel-Hao-Xcode27/scripts/repair-xcode-main-library-validation.py
[[ -f "$backup" && -f "$main" ]] || exit 1
if /bin/ps -axo comm= | /usr/bin/grep -Fx '/Applications/Xcode.app/Contents/MacOS/Xcode' >/dev/null; then
    echo "Xcode 26 is still running; original not restored." >&2
    exit 1
fi
/usr/bin/python3 - "$helper" "$backup" "$main" <<'PY'
import runpy,sys
module=runpy.run_path(sys.argv[1])
original=open(sys.argv[2],"rb").read()
current=open(sys.argv[3],"rb").read()
if module["corrected"](original) != current:
    raise SystemExit("Current executable differs from the specific test modification; refusing restore.")
PY
tmp=$(/usr/bin/mktemp /Applications/Xcode.app/Contents/MacOS/.Xcode-restore.XXXXXX)
trap 'rm -f "$tmp"' EXIT
/bin/cat "$backup" > "$tmp"
/usr/sbin/chown root:wheel "$tmp"
/bin/chmod 755 "$tmp"
/bin/mv -f "$tmp" "$main"
echo "Original Xcode 26 entry point restored."
