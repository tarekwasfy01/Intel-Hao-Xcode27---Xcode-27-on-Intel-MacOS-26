#!/bin/bash
set -euo pipefail

root=${1:?Usage: list-xcode-universal-tools.sh /path/to/Xcode.app [hao-tools-directory]}
tools=${2:?Usage: list-xcode-universal-tools.sh /path/to/Xcode.app [hao-tools-directory]}
script_dir=$(cd "$(dirname "$0")" && pwd)
source "$script_dir/installer-python.sh"

[[ -d "$root/Contents" ]] || { echo "Xcode bundle contents are missing: $root" >&2; exit 69; }
installer_python "$script_dir/list-xcode-universal-tools.py" "$root/Contents" "$tools"
