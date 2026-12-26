#!/bin/bash
set -euo pipefail

if [[ "${INTEL_HAO_REPAIR_SIMULATOR_PROFILES:-NO}" != YES ]]; then
    echo "[simulator-profiles] Skipped; simulator profile repair is independent of Xcode installation and device builds."
    echo "[simulator-profiles] Set INTEL_HAO_REPAIR_SIMULATOR_PROFILES=YES only for an explicitly requested simulator repair."
    exit 0
fi
[[ $# == 1 && -f "$1" ]] || { echo "Simulator profile repair helper is missing." >&2; exit 64; }
source "$(dirname "$0")/installer-python.sh"
repair=$1
echo "[simulator-profiles] Running the explicitly requested profile preflight."
installer_python "$repair" --preflight
echo "[simulator-profiles] Applying the optional profile repair."
installer_python "$repair" --apply
if ! profile_status=$(installer_python "$repair" --verify); then
    echo "[simulator-profiles] Profile verification failed." >&2
    exit 69
fi
echo "$profile_status"
if ! /usr/bin/printf '%s\n' "$profile_status" | /usr/bin/grep -q '^Profiles needing legacy screen fields: 0$'; then
    echo "[simulator-profiles] Profile verification found fields still missing." >&2
    exit 69
fi
