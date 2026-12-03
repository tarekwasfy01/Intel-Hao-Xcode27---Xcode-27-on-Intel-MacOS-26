#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
version=${XCODE_VERSION:-27.2.0}

if "$root/scripts/find-xcode.sh" >/dev/null 2>&1; then
    "$root/scripts/find-xcode.sh"
    exit 0
fi

bundled_xcodes="$root/tools/xcodes"
[[ -x "$bundled_xcodes" ]] || bundled_xcodes="$root/installer/tools/xcodes"
if [[ -x "$bundled_xcodes" ]]; then
    xcodes_command="$bundled_xcodes"
    expected=$(/usr/bin/python3 - "$root/releases/tools-lock.json" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))['xcodes']['executable_sha256'])
PY
)
    actual=$(/usr/bin/shasum -a 256 "$xcodes_command" | /usr/bin/awk '{print $1}')
    [[ "$actual" == "$expected" ]] || { echo "Bundled xcodes checksum mismatch." >&2; exit 65; }
elif command -v xcodes >/dev/null 2>&1; then
    xcodes_command=$(command -v xcodes)
else
    work="${HOME:?HOME is not set}/Library/Application Support/Intel-Hao-Xcode27/toolchain"
    xcodes_command=$("$root/scripts/fetch-xcodes-cli.sh" "$work")
fi

echo "Downloading Xcode $version through the official xcodes release. Apple account authentication runs in Terminal."
"$xcodes_command" install "$version"
XCODE_VERSION=${version%.*} "$root/scripts/find-xcode.sh"
