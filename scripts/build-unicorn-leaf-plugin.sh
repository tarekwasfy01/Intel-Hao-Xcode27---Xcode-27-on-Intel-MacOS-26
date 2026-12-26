#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
unicorn=${1:-"$root/.work/unicorn-python/unicorn"}
unicorn=$(cd "$unicorn" && pwd)
[[ -f "$unicorn/include/unicorn/unicorn.h" && -f "$unicorn/lib/libunicorn.2.dylib" ]] || exit 69
mkdir -p "$root/.work/unicorn-plugin"
/usr/bin/clang -arch x86_64 -O2 -dynamiclib -I"$root/source/hao-runtime/include" \
    -I"$unicorn/include" "$root/source/hao-runtime/experimental/unicorn_leaf.c" \
    "$unicorn/lib/libunicorn.2.dylib" -Wl,-rpath,"$unicorn/lib" \
    -o "$root/.work/unicorn-plugin/libhao_unicorn_leaf.dylib"
/usr/bin/codesign --force --sign - "$root/.work/unicorn-plugin/libhao_unicorn_leaf.dylib"
