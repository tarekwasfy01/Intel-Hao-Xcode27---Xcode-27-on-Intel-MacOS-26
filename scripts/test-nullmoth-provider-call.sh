#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
devdir=${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}
export DEVELOPER_DIR="$devdir"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
clang=$(/usr/bin/xcrun --find clang)
scratch=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/hao-nullmoth-call.XXXXXX")
scratch=$(cd "$scratch" && pwd -P)
trap '/bin/rm -rf "$scratch"' EXIT

cat > "$scratch/fixture.c" <<'EOF'
int hao_smoke_add(int a, int b) { return a + b; }
EOF
"$clang" -arch arm64 -isysroot "$sdk" -dynamiclib \
    -Wl,-install_name,"$scratch/libfixture.dylib" "$scratch/fixture.c" -o "$scratch/libfixture.dylib"
HAO_NULLMOTH_CACHE="$scratch/cache" INTEL_HAO_TRANSLATION_JOBS=2 \
    /bin/bash "$root/scripts/prepare-nullmoth-provider.sh" "$scratch/libfixture.dylib"
provider=$(/usr/bin/find "$scratch/cache" -name provider.dylib -print -quit)
[[ -n "$provider" ]] || { echo "No provider was published." >&2; exit 1; }
cat > "$scratch/call.c" <<'EOF'
#include "nullmoth_exports.h"
#include <dlfcn.h>
#include <stdio.h>
int main(int argc, char **argv) {
    if (argc != 3 || !dlopen(argv[1], RTLD_LAZY | RTLD_GLOBAL) ||
        !dlopen(argv[2], RTLD_LAZY | RTLD_GLOBAL)) return 2;
    void *entry = NULL;
    if (!hao_nullmoth_export(argv[2], "hao_smoke_add", &entry) || !entry) return 3;
    int result = ((int (*)(int, int))entry)(19, 23);
    printf("Translated function returned %d\n", result);
    return result == 42 ? 0 : 4;
}
EOF
"$clang" -arch x86_64 -isysroot "$sdk" -I "$root/source/hao-runtime/src" \
    "$root/source/hao-runtime/src/nullmoth_exports.c" "$scratch/call.c" -o "$scratch/call"
"$scratch/call" "$(dirname "$provider")/abi-compat.dylib" "$provider"
