#!/bin/bash
set -euo pipefail

xcode=${1:-${XCODE_APP_PATH:-/Applications/Xcode-27.2.0.app}}
[[ -d "$xcode" ]] || { echo "Xcode bundle not found: $xcode" >&2; exit 2; }
sudo chflags nohidden "$xcode"
echo "Xcode is visible again: $xcode"
