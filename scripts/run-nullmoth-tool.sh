#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
source "$root/scripts/installer-python.sh"
source=${1:?Usage: run-nullmoth-tool.sh /path/to/embedded/tool [arguments]}
shift
source=$(cd "$(dirname "$source")" && pwd -P)/$(basename "$source")
[[ -f "$source" && -x "$source" ]] || { echo "Tool not found: $source" >&2; exit 66; }
work="${HOME:?}/Library/Application Support/Intel-Hao-Xcode27"
fingerprint=$(/bin/bash "$root/scripts/nullmoth-provider-fingerprint.sh")
digest=$(/usr/bin/shasum -a 256 "$source" | /usr/bin/awk '{print $1}')
dir="$work/translations/xcode-tools/$fingerprint/$digest"
output="$dir/$(basename "$source")"
if [[ -x "$output" && -f "$dir/source.sha256" && -f "$dir/output.sha256" &&
      "$(/bin/cat "$dir/source.sha256")" == "$digest" &&
      "$(/usr/bin/shasum -a 256 "$output" | /usr/bin/awk '{print $1}')" == "$(/bin/cat "$dir/output.sha256")" ]]; then
    echo "[NullMoth] Using cached tool: $source" >&2
    unset DYLD_INSERT_LIBRARIES DYLD_VERSIONED_FRAMEWORK_PATH DYLD_FRAMEWORK_PATH DYLD_LIBRARY_PATH
    exec /usr/bin/arch -x86_64 "$output" "$@"
fi
# The original embedded Xcode tool retains its normal Hao/JIT startup path.
echo "[NullMoth] No matching cached tool; using embedded Xcode tool." >&2
exec /usr/bin/arch -x86_64 "$source" "$@"
