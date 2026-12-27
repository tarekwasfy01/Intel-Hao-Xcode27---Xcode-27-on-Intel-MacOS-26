#!/bin/bash
set -euo pipefail
developer_dir=${1:?Usage: run-native-xcode26-tool.sh DEVELOPER_DIR TOOL [ARGS...]}
tool=${2:?Usage: run-native-xcode26-tool.sh DEVELOPER_DIR TOOL [ARGS...]}
shift 2
case "$tool" in actool|ibtool) ;; *) echo "Unsupported native Xcode 26 tool: $tool" >&2; exit 64 ;; esac
binary="$developer_dir/usr/bin/$tool"
[[ -x "$binary" ]] || { echo "Missing Xcode 26 $tool: $binary" >&2; exit 69; }
framework_path=${INTEL_HAO_XCODE26_FRAMEWORK_PATH:-}
if [[ -z "$framework_path" ]]; then
    framework_path=$("$(dirname "$0")/prepare-xcode26-private-framework-overlay.sh" "$developer_dir")
fi
unset DYLD_INSERT_LIBRARIES DYLD_VERSIONED_FRAMEWORK_PATH DYLD_FRAMEWORK_PATH DYLD_LIBRARY_PATH
export DEVELOPER_DIR="$developer_dir"
export DYLD_FRAMEWORK_PATH="$framework_path"
echo "[Hao asset routing] Using Xcode 26 $tool with its matching user-local private framework overlay." >&2
exec /usr/bin/arch -x86_64 "$binary" "$@"
