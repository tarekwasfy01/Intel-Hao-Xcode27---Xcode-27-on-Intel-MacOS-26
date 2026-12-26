#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
source "$root/scripts/installer-python.sh"
exec "$installer_python_bin" -B "$root/scripts/swift-manifest-host.py" "$@"
