#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
source "$root/scripts/installer-python.sh"
installer_python -B "$root/scripts/smoke-simulator-host.py" "$@"
