#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
output="${1:-$root/.work/integer-plugin}"
mkdir -p "$output"
/usr/bin/clang -arch x86_64 -O2 -Wall -Wextra -Werror -dynamiclib \
    -I"$root/source/hao-runtime/include" \
    "$root/source/hao-runtime/experimental/integer_leaf.c" \
    -o "$output/libhao_integer_leaf.dylib"
/usr/bin/codesign --force --sign - "$output/libhao_integer_leaf.dylib"
printf '%s\n' "$output/libhao_integer_leaf.dylib"
