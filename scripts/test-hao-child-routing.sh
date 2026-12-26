#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
build="${1:-$root/.work/beta4-runtime-releaseflags}"
build="$(cd "$build" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/private/tmp}/hao-child-route.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/XcodeFixture.app/Contents/Developer/usr/bin"
guest="$tmp/XcodeFixture.app/Contents/Developer/usr/bin/helper"
printf 'int main(int argc, char **argv) { return argc == 2 ? 42 : 1; }\n' > "$tmp/guest.c"
/usr/bin/clang -arch arm64 "$tmp/guest.c" -o "$guest"
/usr/bin/codesign -s - "$guest"
/usr/bin/clang -arch x86_64 "$root/source/hao-runtime/tests/spawn-pref/arm-cli-route.c" \
    -L"$build" -lhao -lhao_identity -Wl,-rpath,"$build" -o "$tmp/test"
"$tmp/test" "$guest"
/usr/bin/clang -arch arm64 "$root/source/hao-runtime/tests/spawn-pref/raw-exec.c" -o "$tmp/raw-exec"
/usr/bin/codesign -s - "$tmp/raw-exec"
set +e
"$build/hao" -- "$tmp/raw-exec" "$guest"
status=$?
set -e
if [[ "$status" != 42 ]]; then
    echo "Raw execve route failed: exit $status, expected 42" >&2
    exit 1
fi
echo "Raw execve route: PASS"
