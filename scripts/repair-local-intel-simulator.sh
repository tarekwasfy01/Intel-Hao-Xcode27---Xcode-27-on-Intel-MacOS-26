#!/bin/bash
set -euo pipefail

if [[ "$(/usr/bin/id -u)" != 0 ]]; then
    echo "Run this local simulator repair through sudo." >&2
    exit 77
fi

script_dir="$(cd "$(/usr/bin/dirname "$0")" && /bin/pwd)"
source_xcode="${1:-${XCODE26_APP_PATH:-/Applications/Xcode.app}}"

/bin/bash "$script_dir/install-intel-simulator-host-frameworks.sh" "$source_xcode"
/bin/bash "$script_dir/install-xcode26-simulator-device-profiles.sh" "$source_xcode"
/bin/bash "$script_dir/patch-xcode27-simulator-version-guards.sh" "${XCODE27_APP_PATH:-/Applications/Xcode-27.2.0.app}"

echo "Local Intel simulator host repair complete. Start Xcode 27 only after the native Intel simctl check succeeds."
