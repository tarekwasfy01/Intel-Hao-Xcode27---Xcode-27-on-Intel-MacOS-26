#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/installer-python.sh"

root="$(cd "$(dirname "$0")/.." && pwd)"
xcode=${1:-${XCODE_APP_PATH:-}}
prebuilt=${2:-"$root/.work/prebuilt-hao"}
manifest="$prebuilt/manifest.json"
[[ -d "$xcode" ]] || { echo "Usage: $0 /path/to/Xcode.app [prebuilt-Hao-directory]" >&2; exit 64; }
[[ -f "$manifest" ]] || { echo "Prebuilt manifest missing: $manifest" >&2; exit 69; }
/bin/bash "$root/scripts/validate-xcode-target.sh" "$xcode" "$manifest"
developer="$xcode/Contents/Developer"

# Hao relinks x86_64 stubs while Xcode is still pristine. Xcode's shims can
# resolve through an unrelated xcode-select target, and Xcode 27's linker may
# abort on Intel. Choose an Apple toolchain and SDK explicitly, then smoke-link
# before any Xcode file is changed. Command Line Tools are independent of
# Xcode 26 and are preferred; Xcode 27 is a fallback only if its linker passes.
toolchain_bin=""
toolchain_sdk=""
for candidate_bin in \
    /Library/Developer/CommandLineTools/usr/bin \
    "$developer/Toolchains/XcodeDefault.xctoolchain/usr/bin"; do
    candidate_sdk=""
    if [[ "$candidate_bin" == /Library/Developer/CommandLineTools/* ]]; then
        candidate_sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk
    else
        candidate_sdk="$developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
    fi
    [[ -x "$candidate_bin/clang" && -x "$candidate_bin/ld" && -d "$candidate_sdk" ]] || continue
    /usr/bin/lipo -archs "$candidate_bin/clang" 2>/dev/null | /usr/bin/grep -qw x86_64 || continue
    /usr/bin/lipo -archs "$candidate_bin/ld" 2>/dev/null | /usr/bin/grep -qw x86_64 || continue
    probe_dir=$(mktemp -d "${TMPDIR:-/tmp}/intel-hao-linker-probe.XXXXXX")
    printf 'int main(void) { return 0; }\n' > "$probe_dir/probe.c"
    if SDKROOT="$candidate_sdk" PATH="$candidate_bin:$PATH" \
       "$candidate_bin/clang" -arch x86_64 -mmacosx-version-min=10.13 \
       "$probe_dir/probe.c" -o "$probe_dir/probe" >/dev/null 2>&1; then
        toolchain_bin=$candidate_bin
        toolchain_sdk=$candidate_sdk
        rm -rf "$probe_dir"
        break
    fi
    rm -rf "$probe_dir"
done
if [[ -z "$toolchain_bin" ]]; then
    echo "No native Intel Apple linker passed the smoke test. Install Apple's Command Line Tools, then resume; Xcode 27 will remain unchanged." >&2
    exit 69
fi
export PATH="$toolchain_bin:$PATH"
export SDKROOT="$toolchain_sdk"
if [[ -x "$developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/llvm-otool" ]]; then
    export INTEL_HAO_OTOOL="$developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/llvm-otool"
fi
echo "Using smoke-tested x86_64 linker: $toolchain_bin (SDK: $toolchain_sdk)"
if [[ -n "${HAO_EMBED_TOOL:-}" ]]; then
    embed=$HAO_EMBED_TOOL
elif [[ -x "$root/HaoEmbedTools/hao-embed" ]]; then
    embed="$root/HaoEmbedTools/hao-embed"
elif [[ -x "$root/source/hao-runtime/tools/hao-embed" ]]; then
    embed="$root/source/hao-runtime/tools/hao-embed"
else
    embed="$prebuilt/tools/hao-embed"
fi
echo "Using Hao embedder: $embed"
installer_python "$root/scripts/validate-hao-embed-tools.py" "$(dirname "$embed")"
stub="$prebuilt/bin/hao-stub"
[[ -x "$prebuilt/bin/hao" && -f "$stub" && -f "$embed" ]] || {
    echo "Verified prebuilt Hao package not found at $prebuilt" >&2; exit 69;
}
installer_python "$embed" --help 2>&1 | grep -q -- '--keep-library-validation' || {
    echo "This Xcode install requires the patched Hao embedder with --keep-library-validation." >&2
    echo "Rebuild the prebuilt Hao payload from patches/hao-runtime/xcode27-tahoe.patch first." >&2
    exit 69
}
installer_python "$embed" --help 2>&1 | grep -q -- '--public-entitlements-only' || {
    echo "The selected Hao embedder cannot remove Apple-restricted entitlements from ad-hoc stubs." >&2
    echo "Rebuild the installer app with its bundled HaoEmbedTools before modifying Xcode." >&2
    exit 69
}
installer_python "$embed" --help 2>&1 | grep -q -- '--xcode-system-installer' || {
    echo "The selected Hao embedder cannot preserve Xcode's system installer entitlement." >&2
    echo "Rebuild the installer app with the current HaoEmbedTools before modifying Xcode." >&2
    exit 69
}

expected_cache=$(installer_python - "$manifest" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))['cache']['uuid'])
PY
)

cache_result=$(installer_python - "$prebuilt/tools" "$expected_cache" <<'PY'
import json, os, sys
sys.path.insert(0,sys.argv[1])
import hao_macho
expected=sys.argv[2]
dirs=('/System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld',
      '/System/Library/dyld', '/System/Volumes/Preboot/Cryptexes/Rosetta/System/Library/dyld')
names=('dyld_shared_cache_x86_64','dyld_shared_cache_x86_64h')
found=[]
for d in dirs:
    for name in names:
        path=os.path.join(d,name)
        if not os.path.isfile(path):
            continue
        uuid=hao_macho.Cache(path).uuid
        found.append((path,uuid))
        if uuid==expected:
            print('MATCH\t'+os.path.realpath(path)+'\t'+uuid)
            raise SystemExit
if not found:
    print('MISSING\tNo x86_64/x86_64h dyld cache was found.')
else:
    # Prefer the plain baseline cache on an Intel host. It is the only flavor
    # on pre-Haswell CPUs and avoids accidentally selecting x86_64h when both
    # are present. UUID mismatch is handled by building host-local skeletons.
    path,uuid=found[0]
    print('MISMATCH\t'+os.path.realpath(path)+'\t'+uuid)
PY
)
IFS=$'\t' read -r cache_state selected_cache cache_detail <<< "$cache_result"
[[ "$cache_state" != MISSING ]] || { echo "$selected_cache" >&2; exit 69; }
regenerate_skeletons=NO
if [[ "$cache_state" == MATCH ]]; then
    echo "Selected the host dyld cache matching the Hao payload: $(basename "$selected_cache") ($expected_cache)."
else
    regenerate_skeletons=YES
    echo "Host cache UUID differs from the release profile ($expected_cache vs ${cache_detail:-unknown})."
    echo "Building a local skeleton profile from this Mac's $(basename "$selected_cache") before changing Xcode."
fi

skeletons="$prebuilt/skeletons"
main="$xcode/Contents/MacOS/Xcode"

# Do a read-only coverage pass before creating HaoRuntime or touching any
# executable. A missed image used to be discovered halfway through the
# parallel in-place embed, leaving Xcode partially translated and making a
# resume fail again on the newly changed image hash.
scan_dir=$(mktemp -d "${TMPDIR:-/tmp}/intel-hao-xcode27-scan.XXXXXX")
trap 'rm -rf "$scan_dir"' EXIT
list="$scan_dir/arm-only"
universal_tools="$scan_dir/universal"
asset_tools="$scan_dir/asset-tools"
coverage_list="$scan_dir/coverage"
selected_cache_dir="$scan_dir/selected-host-cache"
/bin/mkdir -m 700 "$selected_cache_dir"
/bin/ln -s "$selected_cache" "$selected_cache_dir/$(basename "$selected_cache")"
# Use these same lists for embedding. Rescanning would classify previously
# embedded ARM-only tools such as Create ML as original universal binaries.
installer_python "$embed" --scan "$xcode" > "$list"
"$root/scripts/list-xcode-universal-tools.sh" "$xcode" "$(dirname "$embed")" > "$universal_tools"
# Xcode's asset pipeline and other bundled helper processes live outside
# Contents/Applications. Scan the entire bundle for actual universal LC_MAIN
# executables so those process images are covered alongside Hao's ARM-only
# scan. Frameworks/dylibs and non-launchable Mach-O files are excluded by the
# scanner; duplicate hard-linked paths remain listed for safe unlinking.
: > "$asset_tools"
for tool in actool ibtool ibtoold; do
    path="$developer/usr/bin/$tool"
    [[ -f "$path" && ! -L "$path" ]] || { echo "Required Xcode asset tool missing or symlinked: $path" >&2; exit 69; }
    printf '%s\n' "$path" >> "$asset_tools"
done
{ printf '%s\n' "$main"; cat "$list" "$universal_tools" "$asset_tools"; } | /usr/bin/sort -u > "$coverage_list"
echo "Xcode image inventory: $(/usr/bin/wc -l < "$list" | /usr/bin/tr -d ' ') ARM-only programs, $(/usr/bin/wc -l < "$universal_tools" | /usr/bin/tr -d ' ') universal launchable programs, $(/usr/bin/wc -l < "$asset_tools" | /usr/bin/tr -d ' ') required asset-tool paths."
image_list="$scan_dir/images"
installer_python - "$main" "$list" "$universal_tools" "$asset_tools" > "$image_list" <<'PY'
import os, sys
main = os.path.realpath(sys.argv[1])
paths = set()
for listing in sys.argv[2:]:
    with open(listing) as stream:
        paths.update(line.rstrip('\n') for line in stream if line.rstrip('\n'))
for path in sorted(paths):
    if os.path.realpath(path) != main:
        print(path)
PY
if [[ "$regenerate_skeletons" == YES ]]; then
    skeletons="$scan_dir/host-skeletons"
    /bin/mkdir -m 700 "$skeletons"
    echo "Generating cache-specific Hao linker skeletons for the Xcode images on this host."
    installer_python "$root/scripts/build-host-skeletons.py" \
        "$embed" "$stub" "$skeletons" "$xcode" "$selected_cache_dir" "$main" "$list" "$universal_tools" "$asset_tools"
fi
[[ -d "$skeletons" ]] || { echo "Stub skeletons missing: $skeletons" >&2; exit 69; }
skeletons=$(installer_python "$root/scripts/supplement-hao-skeletons.py" \
    "$embed" "$stub" "$selected_cache_dir" "$skeletons" "$coverage_list" "$scan_dir/supplemental-skeletons")
installer_python - "$prebuilt/tools" "$skeletons" "$coverage_list" <<'PY'
import hashlib, os, sys
sys.path.insert(0, sys.argv[1])
import hao_fat

skeletons, listfile = sys.argv[2:]
missing = []
seen = set()
with open(listfile, encoding='utf-8') as stream:
    for raw in stream:
        path = raw.rstrip('\n')
        if not path:
            continue
        real = os.path.realpath(path)
        if real in seen:
            continue
        seen.add(real)
        try:
            with open(path, 'rb') as image:
                data = image.read()
        except OSError as exc:
            missing.append((path, 'unreadable image', str(exc)))
            continue
        if not hao_fat.slices(data):
            continue
        key = hashlib.sha256(data).hexdigest()
        if not (os.path.isfile(os.path.join(skeletons, key + '.skel')) and
                os.path.isfile(os.path.join(skeletons, key + '.json'))):
            missing.append((path, key, 'matching .skel/.json pair is absent'))
if missing:
    print('Hao skeleton coverage check failed before modifying Xcode:', file=sys.stderr)
    for path, key, reason in missing:
        print(f'  {path}: {reason} ({key})', file=sys.stderr)
    print('Restore this Xcode from the cached Apple XIP or rebuild the Hao payload against this exact Xcode image set.', file=sys.stderr)
    raise SystemExit(65)
print(f'Validated Hao skeleton coverage for {len(seen)} candidate Xcode image paths.')
PY

# Embedding is destructive to the original executable signature. Refuse to
# translate an already embedded/ad-hoc Xcode again: the source Apple signature
# and its privileged-service entitlements cannot be recovered from that stub.
arm_signature=$(codesign -d -vvv --arch arm64 "$main" 2>&1) || {
    echo "Cannot inspect the original arm64 Xcode signature; refusing in-place embedding." >&2
    exit 65
}
if ! printf '%s\n' "$arm_signature" | grep -q '^TeamIdentifier=59GAB85EFG$'; then
    echo "Xcode's arm64 executable does not carry Apple's Xcode Team ID (59GAB85EFG)." >&2
    echo "Restore Xcode from Apple's official download before embedding; this prevents repeat embedding from dropping original entitlements." >&2
    exit 65
fi
if [[ "${INTEL_HAO_ALLOW_APPLE_XIP_TRUST_UNAVAILABLE:-NO}" == "YES" ]]; then
    echo "Using the official Apple XIP source; skipping local certificate-chain verification."
elif ! printf '%s\n' "$arm_signature" | grep -q '^Authority=Apple Mac OS Application Signing$'; then
    arm_verify=$(codesign --verify --strict --arch arm64 "$main" 2>&1) || {
        echo "Xcode's arm64 signature could not be verified: $arm_verify" >&2
        exit 65
    }
fi

# Perform all source validation before changing anything inside Xcode.app.
# Separate hard-linked paths before embedding. An in-place write to one alias
# otherwise changes another candidate's hash before its skeleton is used.
installer_python - "$coverage_list" <<'PY'
import os, subprocess, sys, tempfile
with open(sys.argv[1]) as stream:
    paths = [line.rstrip('\n') for line in stream if line.rstrip('\n')]
for path in paths:
    info = os.stat(path)
    if info.st_nlink <= 1:
        continue
    fd, temp = tempfile.mkstemp(prefix=".hao-unlink-", dir=os.path.dirname(path))
    os.close(fd)
    try:
        subprocess.run(["/bin/cp", "-p", path, temp], check=True)
        os.replace(temp, path)
    finally:
        if os.path.exists(temp):
            os.unlink(temp)
PY
runtime="$xcode/Contents/MacOS/HaoRuntime"
mkdir -p "$runtime"
cp "$prebuilt/lib/libhao.dylib" "$prebuilt/lib/libhao_identity.dylib" "$runtime/"
cp "$prebuilt/bin/hao" "$runtime/hao"
if [[ -f "$prebuilt/lib/libhao_swift_compat.dylib" ]]; then
    cp "$prebuilt/lib/libhao_swift_compat.dylib" "$runtime/"
fi
if [[ -f "$prebuilt/lib/libhao_integer_leaf.dylib" ]]; then
    cp "$prebuilt/lib/libhao_integer_leaf.dylib" "$runtime/"
fi
for library in libhao_unicorn_leaf.dylib libunicorn.2.dylib libhao_dynarmic_leaf.dylib libhao_lumenwing_dynarmic.dylib; do
    if [[ -f "$prebuilt/lib/$library" ]]; then
        cp "$prebuilt/lib/$library" "$runtime/"
    fi
done

installer_python "$embed" --translate --in-place --keep-library-validation --public-entitlements-only --xcode-system-installer --x86-cache "$selected_cache_dir" --stub "$stub" --bundle-runtime HaoRuntime \
    --skeletons "$skeletons" "$main"
installer_python - "$main" <<'PY'
import plistlib, subprocess, sys
path=sys.argv[1]
r=subprocess.run(["codesign", "-d", "--arch", "x86_64", "--entitlements", "-", "--xml", path],
                 capture_output=True)
blob=r.stdout
start=blob.find(b"<?xml")
if r.returncode or start < 0:
    raise SystemExit("embedded Xcode stub has no readable x86_64 entitlement plist")
try:
    entitlements=plistlib.loads(blob[start:])
except Exception as exc:
    raise SystemExit(f"embedded Xcode stub entitlement plist is invalid: {exc}")
if entitlements.get("com.apple.security.cs.disable-library-validation"):
    raise SystemExit("embedded Xcode stub still has DisableLV; refusing installer flow")
installer_key="com.apple.private.system_installd.connection"
bad=[key for key in entitlements if (not key.startswith("com.apple.security.") or ".private." in key)
     and key != installer_key]
if bad:
    raise SystemExit("embedded Xcode stub still claims AMFI-restricted entitlements: " + ", ".join(sorted(bad)))
if installer_key not in entitlements:
    raise SystemExit("embedded Xcode stub lost its system_installd connection entitlement; Components installation would be denied")
if not entitlements.get("com.apple.security.cs.allow-jit"):
    raise SystemExit("embedded Xcode stub lacks Hao's allow-jit entitlement")
v=subprocess.run(["codesign", "-d", "-vvv", "--arch", "x86_64", path], capture_output=True, text=True)
if v.returncode or "flags=" not in v.stderr or "runtime" not in v.stderr:
    raise SystemExit("embedded Xcode stub is missing its Hardened Runtime signature")
PY

count=$(installer_python "$root/scripts/embed-xcode-image-set.py" --translate \
    --x86-cache "$selected_cache_dir" "$embed" "$stub" "$skeletons" "$runtime" "$image_list")
echo "Embedded $count Xcode program images and developer tools with library validation retained."
installer_python "$root/scripts/validate-xcode-tool-stubs.py" "$xcode"

# Swift invokes macro plug-in servers under a sandbox that permits executing
# their path but can deny Hao's attempt to reopen that same path. Self-contained
# stubs carry the signed ARM image in __HAO_MAIN, so Hao can initialize from the
# kernel-mapped image without reopening the executable.
installer_python "$root/scripts/embed-xcode-selfcontained-swift-plugins.py" \
    "$xcode" "$embed" "$stub" "$runtime" "$selected_cache_dir"
installer_python "$root/scripts/validate-xcode-tool-stubs.py" "$xcode"
# Check every scanned executable after embedding, including hard-linked paths
# and helpers outside Contents/Developer. The full bundle scan is available
# separately for auditing libraries and plugins.
installer_python "$root/scripts/inventory-xcode-mach-o.py" "$xcode/Contents" --verify-list "$coverage_list"
echo "This records preparation only; full acceptance remains pending."
