#!/bin/bash
set -euo pipefail

if [[ "$(/usr/bin/id -u)" != 0 ]]; then
    echo "Run this local simulator restore through sudo." >&2
    exit 77
fi

script_dir="$(cd "$(/usr/bin/dirname "$0")" && /bin/pwd)"
/bin/bash "$script_dir/restore-xcode27-simulator-version-guards.sh"
/bin/bash "$script_dir/restore-xcode27-simulator-device-profiles.sh"
/bin/bash "$script_dir/restore-xcode27-simulator-host-frameworks.sh"

echo "Local Intel simulator host files restored."
