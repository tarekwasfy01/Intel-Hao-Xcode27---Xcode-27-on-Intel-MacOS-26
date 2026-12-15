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
"$SWIFTC" -module-cache-path "$OUT/module-cache" -sdk "$SDK" -target arm64e-apple-macos26.0 \
    -O "$here/foundation-dictiter.swift" -o "$OUT/foundation-dictiter.arm64e"
"$SWIFTC" -module-cache-path "$OUT/module-cache" -sdk "$SDK" -target x86_64-apple-macos26.0 \
    -O "$here/foundation-dictiter.swift" -o "$OUT/foundation-dictiter.x86_64"
codesign -s - -f "$OUT/foundation-dictiter.arm64e" >/dev/null 2>&1
codesign -s - -f "$OUT/foundation-dictiter.x86_64" >/dev/null 2>&1
"$OUT/foundation-dictiter.x86_64" > "$OUT/native.out"
HAO_NO_AOT=1 "$HAO" --allow-unsigned "$OUT/foundation-dictiter.arm64e" > "$OUT/hao.out"
cmp "$OUT/native.out" "$OUT/hao.out"
grep -q '^alpha=42,beta=hello$' "$OUT/hao.out"
echo "foundation-dictiter: PASS"
