#!/bin/bash
set -euo pipefail

app=${LAUNCHER_APP_PATH:-'/Applications/Xcode 27 via Hao.app'}
[[ -d "$app" ]] || { echo "Hao launcher not found: $app" >&2; exit 2; }
lsregister='/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister'
"$lsregister" -f "$app"
exec /usr/bin/open -n -a "$app" --args "$@"
