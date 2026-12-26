#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
runtime="${1:-$root/.work/beta4-runtime-releaseflags}"
plugin=$(/bin/bash "$root/scripts/build-integer-leaf-plugin.sh" | tail -1)
probe="$root/.work/integer-plugin/smoke"
/usr/bin/clang -arch x86_64 -O2 -Wall -Wextra -Werror \
    -I"$root/source/hao-runtime/include" \
    "$root/source/hao-runtime/experimental/integer_leaf_smoke.c" \
    -L"$runtime" -lhao -Wl,-rpath,"$runtime" -o "$probe"
"$probe" "$plugin"
