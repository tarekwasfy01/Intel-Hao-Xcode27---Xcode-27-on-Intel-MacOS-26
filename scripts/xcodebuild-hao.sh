#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
xcode=${XCODE_APP_PATH:-/Applications/Xcode-27.2.0.app}
hao=${HAO_BIN:-"$root/.work/prebuilt-hao/bin/hao"}
binary="$xcode/Contents/Developer/usr/bin/xcodebuild"
[[ -x "$hao" ]] || { echo "Prebuilt Hao CLI is missing: $hao" >&2; exit 69; }
[[ -x "$binary" ]] || { echo "xcodebuild was not found: $binary" >&2; exit 69; }
exec "$hao" --interp "$binary" "$@"
