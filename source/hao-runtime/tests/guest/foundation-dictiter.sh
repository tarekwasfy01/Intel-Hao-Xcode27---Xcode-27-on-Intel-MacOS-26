#!/bin/sh
# Regression for Foundation NSDictionary.Iterator.next(): Optional<(Any, Any)>
# is returned indirectly. Its value buffer needs the native metadata-sized
# Swift conversion; the row is intentionally resolved by exact symbol and
# Foundation image at runtime rather than pinned to one OS cache UUID.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
OUT=${OUT:-$(mktemp -d -t hao-foundation-dictiter)}
HAO=${HAO:-$repo/build/hao}
SWIFTC=${SWIFTC:-$(xcrun --find swiftc)}
SDK=${SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}
mkdir -p "$OUT"
for optimization in O Onone; do
    for arch in arm64e x86_64; do
        binary="$OUT/foundation-dictiter.$optimization.$arch"
        "$SWIFTC" -module-cache-path "$OUT/module-cache" -sdk "$SDK" -target "$arch-apple-macos26.0" \
            "-$optimization" "$here/foundation-dictiter.swift" -o "$binary"
        codesign -s - -f "$binary" >/dev/null 2>&1
    done
    "$OUT/foundation-dictiter.$optimization.x86_64" > "$OUT/native.out"
    HAO_NO_AOT=1 "$HAO" --allow-unsigned "$OUT/foundation-dictiter.$optimization.arm64e" > "$OUT/hao.out"
    cmp "$OUT/native.out" "$OUT/hao.out"
    grep -q '^alpha=42,beta=hello$' "$OUT/hao.out"
done
echo "foundation-dictiter: PASS"
