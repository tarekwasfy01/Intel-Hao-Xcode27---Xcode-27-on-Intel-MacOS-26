#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/installer-python.sh"

# Build one NullMoth xlat2 dynamic-library provider for Hao's native dependency
# resolver. This is distinct from Hao's HAOAOT2 cache and translated executable
# bundles. Hao consumes only completed, hash-matched providers whose callable
# exports pass the shared x86_64 Mach-O export-trie smoke gate.

root="$(cd "$(dirname "$0")/.." && pwd)"
source=${1:?Usage: prepare-nullmoth-provider.sh /absolute/path/to/arm64.dylib}
[[ -f "$source" ]] || { echo "Provider source is not a file: $source" >&2; exit 66; }
source="$(installer_python -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$source")"
payload=${INTEL_HAO_NULLMOTH_PAYLOAD:-}
if [[ -z "$payload" ]]; then
    if [[ -d "$root/upstream/nullmoth" ]]; then payload="$root/upstream/nullmoth"
    elif [[ -d "$root/source/nullmoth" ]]; then payload="$root/source/nullmoth"
    else payload="$root/nullmoth"; fi
fi
translator="$payload/lib/arm2x86/xlat2.py"
llvm="$payload/llvm/bin"
abi_source="$root/src/nullmoth-abi-compat.c"
[[ -f "$translator" && -x "$llvm/llc" && -x "$llvm/opt" ]] || {
    echo "Embedded NullMoth xlat2 payload is incomplete: $payload" >&2; exit 69;
}

xcode=""
if [[ -f "$HOME/Library/Application Support/Intel-Hao-Xcode27/embedded-xcode-path" ]]; then
    IFS= read -r xcode < "$HOME/Library/Application Support/Intel-Hao-Xcode27/embedded-xcode-path"
fi
if [[ -z "$xcode" || ! -d "$xcode/Contents/Developer" ]]; then
    xcode=$(XCODE_VERSION=${XCODE_VERSION:-27.2} "$root/scripts/find-xcode.sh" 2>/dev/null || true)
fi
devdir="${DEVELOPER_DIR:-}"
[[ -d "$devdir" ]] || devdir=/Library/Developer/CommandLineTools
[[ -d "$devdir" ]] || devdir="$xcode/Contents/Developer"
[[ -d "$devdir" ]] || { echo "Xcode or Command Line Tools are required to build a NullMoth provider." >&2; exit 69; }
export DEVELOPER_DIR="$devdir"
export ARM2X86_LLVM="$llvm"
export PYTHONUNBUFFERED=1
python=${INTEL_HAO_TRANSLATION_PYTHON:-}
if [[ -z "$python" || ! -x "$python" ]]; then python=$(/usr/bin/which python3 2>/dev/null || true); fi
[[ -x "$python" ]] || { echo "Python 3 is unavailable." >&2; exit 69; }
"$python" -c 'import sys; sys.exit(0 if sys.version_info >= (3,9) else 1)' || {
    echo "NullMoth xlat2 requires Python 3.9 or newer." >&2; exit 69;
}
# Resolve native tools from the selected developer directory directly. Calling
# xcrun here can delegate discovery to the active Xcode's xcodebuild -find;
# that is broken on a Hao-translated Xcode and can crash before xlat2 starts.
toolchain="$devdir/Toolchains/XcodeDefault.xctoolchain/usr/bin"
resolve_tool() {
    local name=$1 candidate
    for candidate in "$devdir/usr/bin/$name" "$toolchain/$name"; do
        if [[ -x "$candidate" ]]; then printf '%s\n' "$candidate"; return 0; fi
    done
    /usr/bin/xcrun -f "$name" 2>/dev/null || true
}
lipo=$(resolve_tool lipo)
otool=$(resolve_tool otool)
clang=$(resolve_tool clang)
nm=$(resolve_tool nm)
sdk=""
for candidate in "$devdir/SDKs/MacOSX.sdk" "$devdir/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"; do
    if [[ -d "$candidate" ]]; then sdk=$candidate; break; fi
done
if [[ -z "$sdk" ]]; then sdk=$(/usr/bin/xcrun --show-sdk-path 2>/dev/null || true); fi
[[ -x "$lipo" && -x "$otool" && -x "$clang" && -x "$nm" && -f "$abi_source" ]] || { echo "Native lipo, otool, nm, clang, or NullMoth ABI bridge source is missing." >&2; exit 69; }
[[ -d "$sdk" ]] || { echo "Native macOS SDK is missing from the selected developer tools." >&2; exit 69; }
tool_fingerprint=${INTEL_HAO_NULLMOTH_TOOL_FINGERPRINT:-}
if [[ -z "$tool_fingerprint" ]]; then
    tool_fingerprint=$(INTEL_HAO_NULLMOTH_PAYLOAD="$payload" DEVELOPER_DIR="$devdir" \
        /bin/bash "$root/scripts/nullmoth-provider-fingerprint.sh")
fi
[[ "$tool_fingerprint" =~ ^[0-9a-f]{64}$ ]] || { echo "Could not identify the NullMoth translation toolchain." >&2; exit 69; }
archs=$("$lipo" -archs "$source" 2>/dev/null || true)
if [[ " $archs " == *" x86_64 "* ]]; then
    echo "Native x86_64 slice already exists; Hao will use the original library."
    exit 0
fi
[[ " $archs " == *" arm64 "* || " $archs " == *" arm64e "* ]] || {
    echo "Source has no ARM64 slice: $source ($archs)" >&2; exit 65;
}
"$otool" -hv "$source" 2>/dev/null | /usr/bin/grep -q 'DYLIB' || {
    echo "NullMoth Hao providers must be Mach-O dynamic libraries, not executables or bundles." >&2; exit 65;
}

digest=$(/usr/bin/shasum -a 256 "$source" | /usr/bin/awk '{print $1}')
cache=${HAO_NULLMOTH_CACHE:-"$HOME/Library/Application Support/Intel-Hao-Xcode27/nullmoth-runtime-cache"}
mkdir -p "$cache"
cache=$(installer_python -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$cache")
dest="$cache/$digest"
if [[ -e "$dest" ]]; then
    existing_provider_hash=$(/usr/bin/shasum -a 256 "$dest/provider.dylib" 2>/dev/null | /usr/bin/awk '{print $1}' || true)
    if [[ -f "$dest/provider.meta" && -f "$dest/provider.dylib" && -f "$dest/abi-compat.dylib" ]] &&
       /usr/bin/grep -qx 'format=NullMoth-xlat2-dylib-v5' "$dest/provider.meta" &&
       [[ -d "$dest/MacOS-arm2x86" ]] &&
       /usr/bin/grep -qx "source_sha256=$digest" "$dest/provider.meta" &&
       /usr/bin/grep -qx "tool_fingerprint=$tool_fingerprint" "$dest/provider.meta" &&
       /usr/bin/grep -qx "provider_sha256=$existing_provider_hash" "$dest/provider.meta" &&
       /usr/bin/grep -qx "abi_sha256=$(/usr/bin/shasum -a 256 "$dest/abi-compat.dylib" | /usr/bin/awk '{print $1}')" "$dest/provider.meta" &&
       /usr/bin/grep -qx 'status=ready' "$dest/provider.meta"; then
        echo "Matching NullMoth provider already exists: $dest/provider.dylib"
        exit 0
    fi
    backup="$dest.incomplete-$(/bin/date -u '+%Y%m%dT%H%M%SZ')"
    [[ ! -e "$backup" && ! -L "$backup" ]] || { echo "Provider backup path already exists: $backup" >&2; exit 73; }
    mv "$dest" "$backup"
    echo "Preserved incomplete provider cache at $backup; rebuilding it."
fi

bundle_base=$(installer_python - "$cache" "$digest" <<'PY'
import pathlib, re, sys
root, digest = pathlib.Path(sys.argv[1]), sys.argv[2]
used = set()
for meta in root.glob('*/provider.meta'):
    try: text = meta.read_text()
    except OSError: continue
    if 'format=NullMoth-xlat2-dylib-v5\n' not in text or 'status=ready\n' not in text:
        continue
    match = re.search(r'^bundle_base=(0x[0-9a-fA-F]+)$', text, re.M)
    if match: used.add(int(match.group(1), 16))
seed = int(digest[:4], 16)
origin, stride = 0x200000000, 0x40000000
for offset in range(65536):
    base = origin + ((seed + offset) & 0xffff) * stride
    if base not in used:
        print(hex(base))
        break
else:
    raise SystemExit('all NullMoth guest address slots are already allocated')
PY
)

umask 077
stage=$(/usr/bin/mktemp -d "$cache/.provider-$digest.XXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/work"
jobs=${INTEL_HAO_TRANSLATION_JOBS:-2}
[[ "$jobs" =~ ^[1-9][0-9]*$ ]] || { echo "INTEL_HAO_TRANSLATION_JOBS must be positive." >&2; exit 64; }
echo "[NullMoth provider] Translating ARM-only dynamic library: $source (guest base $bundle_base)"
if ! ARM2X86_BUNDLE_BASE="$bundle_base" ARM2X86_TRANSLATE_ABS_ARM64_DEPS=1 /usr/bin/nice -n 15 \
    "$python" -E -s "$translator" "$source" "$stage/work" "$jobs" 2>&1 | /usr/bin/tee "$stage/translation.log"; then
    echo "NullMoth provider translation failed; no cache entry was published." >&2
    exit 1
fi
if ! installer_python - "$stage/translation.log" <<'PY'
import pathlib, re, sys
s = pathlib.Path(sys.argv[1]).read_text(errors='replace')
matches = re.findall(r'address space 0x([0-9a-fA-F]+)\.\.0x([0-9a-fA-F]+)', s)
if not matches:
    raise SystemExit('NullMoth did not report its guest address range')
lo, hi = (int(x, 16) for x in matches[-1])
if hi <= lo or hi - lo > 0x40000000:
    raise SystemExit(f'provider guest range does not fit its 1 GiB slot: 0x{lo:x}..0x{hi:x}')
PY
then
    echo "NullMoth provider address allocation failed; no cache entry was published." >&2
    exit 65
fi
swiftcc_counts=$(installer_python - "$stage/translation.log" <<'PY'
import pathlib, re, sys
s = pathlib.Path(sys.argv[1]).read_text(errors='replace')
m = re.search(r'^stub cc: (\d+) Swift ASYNC \(swifttailcc\) \+ (\d+) Swift \(swiftcc\)', s, re.M)
if not m:
    raise SystemExit('NullMoth did not report Swift calling-convention coverage')
print(f'translated_swift_async_count={m.group(1)}')
print(f'translated_swiftcc_count={m.group(2)}')
PY
) || { echo "NullMoth calling-convention report missing; refusing to publish provider." >&2; exit 65; }
output="$stage/work/$(basename "$source")"
[[ -f "$output" ]] || { echo "NullMoth did not produce $output" >&2; exit 1; }
out_archs=$("$lipo" -archs "$output" 2>/dev/null || true)
[[ " $out_archs " == *" x86_64 "* ]] || { echo "Provider lacks x86_64 slice: $out_archs" >&2; exit 65; }
thin="$stage/provider.x86_64"
"$lipo" "$output" -thin x86_64 -output "$thin"
"$otool" -hv "$thin" 2>/dev/null | /usr/bin/grep -q 'DYLIB' || {
    echo "Translated provider is not a loadable x86_64 dynamic library." >&2; exit 65;
}
cp "$output" "$stage/provider.dylib"
# xlat2 emits weak-import hooks that dyld expects to coalesce from a globally
# loaded image. Hao preloads this conservative ABI bridge before the provider.
"$clang" -arch x86_64 -isysroot "$sdk" -mmacosx-version-min=26.0 -O2 -Wall -Wextra -Werror \
    -dynamiclib -Wl,-install_name,@rpath/NullMothABICompat.dylib \
    "$abi_source" -o "$stage/abi-compat.dylib"
# Xcode's embedded x86_64 stub retains library validation. A Mach-O without a
# CodeDirectory is rejected by dyld before either provider initializer runs.
# Ad-hoc signatures add a cdhash without claiming Apple's signing identity.
/usr/bin/codesign --force --sign - --timestamp=none "$stage/abi-compat.dylib"
/usr/bin/codesign --force --sign - --timestamp=none "$stage/provider.dylib"
# xlat2 providers self-load translated dependency images from this sibling
# directory at constructor time. Keep that closure beside provider.dylib.
if [[ -d "$stage/work/MacOS-arm2x86" ]]; then
    cp -R "$stage/work/MacOS-arm2x86" "$stage/MacOS-arm2x86"
else
    echo "NullMoth output is missing its MacOS-arm2x86 dependency closure." >&2
    exit 65
fi
provider_digest=$(/usr/bin/shasum -a 256 "$stage/provider.dylib" | /usr/bin/awk '{print $1}')
abi_digest=$(/usr/bin/shasum -a 256 "$stage/abi-compat.dylib" | /usr/bin/awk '{print $1}')
{
    echo 'format=NullMoth-xlat2-dylib-v5'
    echo "source_sha256=$digest"
    echo "tool_fingerprint=$tool_fingerprint"
    echo "provider_sha256=$provider_digest"
    echo "abi_sha256=$abi_digest"
    printf '%s\n' "$swiftcc_counts"
    echo "bundle_base=$bundle_base"
    echo "status=ready"
} > "$stage/provider.meta"
# Hao uses the provider's export trie directly because dyld dlsym does not
# expose xlat2's generated wrapper exports on the target OS. Validate callable
# source exports through the same shared trie lookup used by the runtime.
"$nm" -gU "$source" > "$stage/source-nm.txt" 2> "$stage/export-scan.log" || {
    echo "Could not enumerate source symbols with nm; refusing to publish an unverified provider." >&2
    cat "$stage/export-scan.log" >&2
    exit 65
}
installer_python - "$stage/source-nm.txt" "$stage/provider-symbols.txt" <<'PY'
import re, sys
names = []
for line in open(sys.argv[1], errors='replace'):
    match = re.match(r'^\s*[0-9a-fA-F]+\s+[Tt]\s+(\S+)', line)
    if not match: continue
    name = match.group(1)
    if name.startswith('_'): name = name[1:]
    if name and name not in names: names.append(name)
if not names:
    raise SystemExit('Source has no externally defined text symbols to bind')
open(sys.argv[2], 'w').write(''.join(name + '\n' for name in names))
PY
export_source="$root/src"
if [[ ! -f "$export_source/nullmoth_exports.c" ]]; then
    export_source="${HAO_SOURCE_DIR:-"$root/source/hao-runtime"}/src"
fi
"$clang" -arch x86_64 -isysroot "$sdk" -mmacosx-version-min=26.0 \
    -I"$export_source" "$export_source/nullmoth_exports.c" \
    "$root/scripts/nullmoth-provider-smoke.c" -o "$stage/export-smoke"
if ! "$stage/export-smoke" "$stage/abi-compat.dylib" "$stage/provider.dylib" "$stage/provider-symbols.txt"; then
    echo "NullMoth provider failed Hao export-trie validation; cache entry was not published." >&2
    exit 65
fi
rm -rf "$stage/work" "$stage/provider.x86_64" "$stage/translation.log" "$stage/export-scan.log" "$stage/source-nm.txt" "$stage/export-smoke" "$stage/provider-symbols.txt"
chmod -R go-w "$stage"
mv "$stage" "$dest"
trap - EXIT
echo "[NullMoth provider] Published hash-bound provider: $dest/provider.dylib"
echo "Hao will try it after native dlopen fails and fall back to its normal ARM/JIT loader if it cannot be loaded."
