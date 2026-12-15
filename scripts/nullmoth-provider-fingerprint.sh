#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
source "$root/scripts/installer-python.sh"
payload=${INTEL_HAO_NULLMOTH_PAYLOAD:-}
if [[ -z "$payload" ]]; then
    if [[ -d "$root/upstream/nullmoth" ]]; then payload="$root/upstream/nullmoth"
    elif [[ -d "$root/source/nullmoth" ]]; then payload="$root/source/nullmoth"
    else payload="$root/nullmoth"; fi
fi
export_source="$root/src"
if [[ ! -f "$export_source/nullmoth_exports.c" ]]; then
    export_source="${HAO_SOURCE_DIR:-$root/source/hao-runtime}/src"
fi
source_inputs=(
    "$root/scripts/prepare-nullmoth-provider.sh"
    "$root/scripts/nullmoth-provider-fingerprint.sh"
    "$payload/SHA256SUMS"
    "$payload/lib/arm2x86/xlat2.py"
    "$payload/lib/arm2x86/xlat.py"
    "$payload/lib/arm2x86/arm2x86.py"
    "$payload/lib/arm2x86/abi_scan.py"
    "$root/src/nullmoth-abi-compat.c"
    "$export_source/nullmoth_exports.c"
    "$export_source/nullmoth_exports.h"
    "$root/scripts/nullmoth-provider-smoke.c"
)
binary_inputs=(
    "$payload/llvm/bin/llc"
    "$payload/llvm/bin/opt"
    "$payload/llvm/bin/llvm-as"
    "$payload/llvm/lib/libLLVM.dylib"
)
xcode="${XCODE_APP_PATH:-}"
marker="${HOME:?HOME is not set}/Library/Application Support/Intel-Hao-Xcode27/embedded-xcode-path"
if [[ -f "$marker" ]]; then xcode=$(/usr/bin/sed -n '1p' "$marker"); fi
runtime="$xcode/Contents/MacOS/HaoRuntime/libhao.dylib"
if [[ -f "$runtime" ]]; then binary_inputs+=("$runtime"); fi
for input in "${source_inputs[@]}" "${binary_inputs[@]}"; do
    [[ -f "$input" ]] || { echo "Missing NullMoth fingerprint input: $input" >&2; exit 69; }
done

devdir=${DEVELOPER_DIR:-}
if [[ ! -d "$devdir" ]]; then
    if [[ -d /Library/Developer/CommandLineTools ]]; then devdir=/Library/Developer/CommandLineTools
    else
        xcode=""
        marker="${HOME:?HOME is not set}/Library/Application Support/Intel-Hao-Xcode27/embedded-xcode-path"
        if [[ -f "$marker" ]]; then xcode=$(/usr/bin/sed -n '1p' "$marker"); fi
        devdir="$xcode/Contents/Developer"
    fi
fi
compiler_path=""
for candidate in "$devdir/usr/bin/clang" "$devdir/Toolchains/XcodeDefault.xctoolchain/usr/bin/clang"; do
    if [[ -x "$candidate" ]]; then compiler_path="$candidate"; break; fi
done
python_path=${INTEL_HAO_TRANSLATION_PYTHON:-/usr/bin/python3}
[[ -x "$python_path" ]] || python_path=/usr/bin/python3

{
    for input in "${source_inputs[@]}"; do
        printf 'input=%s\n' "$input"
        /usr/bin/shasum -a 256 "$input"
    done
    for input in "${binary_inputs[@]}"; do
        printf 'binary=%s ' "$input"
        /usr/bin/stat -f '%m:%c:%z' "$input"
    done
    printf 'python=%s ' "$python_path"
    /usr/bin/stat -f '%m:%c:%z' "$python_path"
    "$python_path" --version 2>&1
    # Never execute Xcode's guest clang from the native LaunchAgent.
    if [[ -n "$compiler_path" ]]; then
        printf 'compiler=%s ' "$compiler_path"
        /usr/bin/stat -f '%m:%c:%z' "$compiler_path"
    else
        printf 'compiler=unavailable\n'
    fi
} | /usr/bin/shasum -a 256 | /usr/bin/awk '{print $1}'
