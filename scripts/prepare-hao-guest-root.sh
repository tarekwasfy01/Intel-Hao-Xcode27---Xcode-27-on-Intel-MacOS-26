#!/bin/bash
set -euo pipefail

# Prepare a Hao guest root from a Maclator-style local sysroot. Apple files are
# never copied into this repository; this only creates symlinks in a user-owned
# directory so Hao can find the shared cache at its expected path.
src=${1:?usage: $0 MACLATOR_SYSROOT [OUTPUT_ROOT]}
out=${2:-"${HOME}/Library/Application Support/Intel-Hao-Xcode27/guest-root"}
main=$(find "$src" -type f -name 'dyld_shared_cache_arm64e' -print -quit)
[[ -r "$main" ]] || { echo "No dyld_shared_cache_arm64e found in $src" >&2; exit 64; }
src=$(cd "$(dirname "$main")" && pwd -P)
dest="$out/System/Cryptexes/OS/System/Library/dyld"
mkdir -p "$dest"
for f in "$src"/dyld_shared_cache_arm64e*; do
  [[ -f "$f" ]] || continue
  ln -sfn "$f" "$dest/$(basename "$f")"
done
printf '%s\n' "$out"
