#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
unicorn=${1:-"$root/.work/unicorn-python/unicorn"}
[[ -f "$unicorn/include/unicorn/unicorn.h" && -f "$unicorn/lib/libunicorn.2.dylib" ]] || {
    echo "Usage: $0 /path/to/unicorn-package-directory" >&2
    exit 69
}
mkdir -p "$root/.work"
/usr/bin/clang -O2 -Wall -Wextra -I"$root/source/hao-runtime/include" \
    -I"$unicorn/include" "$root/source/hao-runtime/experimental/unicorn_leaf.c" \
    "$root/source/hao-runtime/experimental/unicorn_leaf_smoke.c" \
    "$unicorn/lib/libunicorn.2.dylib" -o "$root/.work/unicorn-leaf-smoke"
DYLD_LIBRARY_PATH="$unicorn/lib" "$root/.work/unicorn-leaf-smoke"
