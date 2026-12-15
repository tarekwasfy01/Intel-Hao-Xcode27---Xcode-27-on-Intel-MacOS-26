#!/bin/bash
# Run once as root to apply and verify the reversible Xcode 27 profile repair.
set -euo pipefail

if [[ "${EUID:-$(/usr/bin/id -u)}" -ne 0 ]]; then
    echo "Run this script once with sudo: sudo /bin/bash $0" >&2
    exit 77
fi

root="$(cd "$(dirname "$0")/.." && pwd -P)"
helper="$root/scripts/repair-xcode27-simulator-profile-compat.py"
log="/private/tmp/intel-hao-simulator-profile-repair-$(/bin/date +%Y%m%d-%H%M%S).log"

exec > >(/usr/bin/tee -a "$log") 2>&1

echo "[debug] Intel Hao Xcode 27 simulator profile repair"
echo "[debug] Started: $(/bin/date)"
echo "[debug] Host: $(/usr/bin/sw_vers -productVersion) ($(/usr/bin/sw_vers -buildVersion)), $(/usr/bin/uname -m)"
echo "[debug] Helper: $helper"
echo "[debug] Log: $log"

if [[ ! -f "$helper" ]]; then
    echo "[error] Repair helper not found: $helper" >&2
    exit 69
fi

# --preflight is read-only and refuses to proceed unless the expected host
# framework is present and CoreSimulator/Xcode processes are quiescent.
/usr/bin/python3 "$helper" --preflight

# --apply makes a dated rollback copy before editing any profile plist.
/usr/bin/python3 "$helper" --apply

# A zero-change dry run confirms the new schema mapping left no known profile
# fields outstanding. It does not assert that CoreSimulator itself is healthy.
remaining=$(/usr/bin/python3 "$helper")
printf '%s\n' "$remaining"
if /usr/bin/printf '%s\n' "$remaining" | /usr/bin/grep -q '^Profiles needing legacy screen fields: 0$'; then
    echo "[result] Profile repair applied and dry-run reports no remaining profile fields."
else
    echo "[error] Profile repair did not converge; see the dry-run output above." >&2
    exit 1
fi

echo "[result] Log saved at: $log"
echo "[next] Restart CoreSimulator, then check device-type/runtime discovery and run an Xcode 27 build."
