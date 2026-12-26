#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
out=${1:-"$root/.work/browser-worker"}
mkdir -p "$out/worker-web"
out=$(cd "$out" && pwd)
export GOCACHE="$root/.work/go-browser-cache"
mkdir -p "$GOCACHE"
cd "$root/source/browser-worker"
go test ./...
GOOS=darwin GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -o "$out/hao-browser-worker" ./cmd/worker
GOOS=js GOARCH=wasm CGO_ENABLED=0 go build -trimpath -o "$out/worker-web/leaf.wasm" ./cmd/wasm
goroot=$(go env GOROOT)
wasm_exec="$goroot/lib/wasm/wasm_exec.js"
[[ -f "$wasm_exec" ]] || wasm_exec="$goroot/misc/wasm/wasm_exec.js"
cp "$wasm_exec" "$out/worker-web/wasm_exec.js"
cp "$root/source/browser-worker/GO-LICENSE.txt" "$root/source/browser-worker/GO-PATENTS.txt" "$out/"
cp "$root/source/browser-worker/web/"* "$out/worker-web/"
/usr/bin/clang -arch x86_64 -mmacosx-version-min=26.0 -O2 -dynamiclib \
    -I "$root/source/hao-runtime/include" "$root/source/hao-runtime/experimental/browser_leaf.c" \
    -o "$out/libhao_browser_leaf.dylib"
/usr/bin/codesign -s - -f "$out/libhao_browser_leaf.dylib"
echo "Browser worker built at $out"
