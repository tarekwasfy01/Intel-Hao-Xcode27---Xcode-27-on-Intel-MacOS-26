#!/bin/bash
set -euo pipefail
root=${1:?Missing installer payload directory}
work="${HOME:?}/Library/Application Support/Intel-Hao-Xcode27"
while [[ -d "$work/.installer-running" ]]; do
    pid=$(/bin/cat "$work/.installer-running/pid" 2>/dev/null || true)
    if [[ "$pid" =~ ^[0-9]+$ ]] && ! kill -0 "$pid" 2>/dev/null; then break; fi
    /bin/sleep 3
done
echo "[NullMoth] Starting resumable ARM library provider scan."
# Executables have a separate cache and lock. Neither translation job
# replaces running Xcode tools or blocks the other job's progress.
/usr/bin/nice -n 15 /bin/bash "$root/scripts/translate-full.sh" --executables-only &
executables_pid=$!
trap 'kill "$executables_pid" 2>/dev/null || true' EXIT
source "$root/scripts/installer-python.sh"
if ! /usr/bin/nice -n 15 "$installer_python_bin" -B "$root/scripts/seed-nullmoth-prewarm.py"; then
    echo "[NullMoth] Library inventory failed; already queued entries remain available."
fi
wait "$executables_pid" || echo "[NullMoth] Executable scan stopped; cached results remain available."
trap - EXIT
