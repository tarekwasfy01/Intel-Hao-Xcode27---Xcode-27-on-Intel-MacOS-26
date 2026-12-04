#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
xcode=${1:-${XCODE_APP_PATH:-}}
prebuilt=${2:-"$root/.work/prebuilt-hao"}
manifest="$prebuilt/manifest.json"
[[ -d "$xcode" ]] || { echo "Usage: $0 /path/to/Xcode.app [prebuilt-Hao-directory]" >&2; exit 64; }
[[ -f "$manifest" ]] || { echo "Prebuilt manifest missing: $manifest" >&2; exit 69; }
embed=${HAO_EMBED_TOOL:-"$prebuilt/tools/hao-embed"}
stub="$prebuilt/bin/hao-stub"
[[ -x "$prebuilt/bin/hao" && -f "$stub" && -f "$embed" ]] || {
    echo "Verified prebuilt Hao package not found at $prebuilt" >&2; exit 69;
}
python3 "$embed" --help 2>&1 | grep -q -- '--keep-library-validation' || {
    echo "This Xcode install requires the patched Hao embedder with --keep-library-validation." >&2
    echo "Rebuild the prebuilt Hao payload from patches/hao-runtime/xcode27-tahoe.patch first." >&2
    exit 69
}

read -r expected_os expected_os_build expected_xcode expected_xcode_build expected_cache < <(/usr/bin/python3 - "$manifest" <<'PY'
import json, os, sys
m=json.load(open(sys.argv[1]))
status=m.get('status')
if status != 'released' and not (status == 'staged' and os.environ.get('INTEL_HAO_ALLOW_STAGED') == 'YES'):
    raise SystemExit('Hao package manifest is not released (set INTEL_HAO_ALLOW_STAGED=YES only for a local staged-build experiment)')
print(m['target']['macos_version'], m['target']['macos_build'], m['xcode']['version'],
      m['xcode']['build'], m['cache']['uuid'])
PY
)
os_version=$(/usr/bin/sw_vers -productVersion)
os_build=$(/usr/bin/sw_vers -buildVersion)
xcode_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$xcode/Contents/Info.plist")
xcode_build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$xcode/Contents/Info.plist")
[[ "$os_version" == "$expected_os" && "$os_build" == "$expected_os_build" ]] || {
    echo "No matching Hao skeletons for macOS $os_version ($os_build)." >&2; exit 65;
}
[[ "$xcode_version" == "$expected_xcode" && "$xcode_build" == "$expected_xcode_build" ]] || {
    echo "No matching Hao skeletons for Xcode $xcode_version ($xcode_build)." >&2; exit 65;
}

cache_dir=$(/usr/bin/python3 - <<'PY'
import os, sys
dirs=('/System/Volumes/Preboot/Cryptexes/Rosetta/System/Library/dyld',
      '/System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld', '/System/Library/dyld')
names=('dyld_shared_cache_x86_64','dyld_shared_cache_x86_64h')
for d in dirs:
    if any(os.path.isfile(os.path.join(d,n)) for n in names):
        print(d)
        break
PY
)
[[ -n "$cache_dir" ]] || { echo "No x86_64/x86_64h dyld cache found." >&2; exit 69; }
actual_cache=$(/usr/bin/python3 - "$prebuilt/tools" "$cache_dir" <<'PY'
import os, sys
sys.path.insert(0,sys.argv[1])
import hao_macho
for name in ('dyld_shared_cache_x86_64','dyld_shared_cache_x86_64h'):
    p=os.path.join(sys.argv[2],name)
    if os.path.isfile(p):
        print(hao_macho.Cache(p).uuid)
        break
PY
)
[[ "$actual_cache" == "$expected_cache" ]] || {
    echo "Shared-cache UUID mismatch: found $actual_cache; skeletons require $expected_cache." >&2; exit 65;
}

skeletons="$prebuilt/skeletons"
[[ -d "$skeletons" ]] || { echo "Stub skeletons missing: $skeletons" >&2; exit 69; }
main="$xcode/Contents/MacOS/Xcode"
# Embedding is destructive to the original executable signature. Refuse to
# translate an already embedded/ad-hoc Xcode again: the source Apple signature
# and its privileged-service entitlements cannot be recovered from that stub.
arm_signature=$(codesign -d -vvv --arch arm64 "$main" 2>&1) || {
    echo "Cannot inspect the original arm64 Xcode signature; refusing in-place embedding." >&2
    exit 65
}
if ! printf '%s\n' "$arm_signature" | grep -q '^Authority=Apple Mac OS Application Signing$' || \
   ! printf '%s\n' "$arm_signature" | grep -q '^TeamIdentifier=59GAB85EFG$' || \
   ! codesign --verify --strict --arch arm64 "$main" >/dev/null 2>&1; then
    echo "Xcode's arm64 executable is not the intact Apple-signed source (expected Apple Mac OS Application Signing, TeamIdentifier 59GAB85EFG)." >&2
    echo "Restore Xcode from Apple's official download before embedding; this prevents repeat embedding from dropping original entitlements." >&2
    exit 65
fi

# Perform all source validation before changing anything inside Xcode.app.
runtime="$xcode/Contents/MacOS/HaoRuntime"
mkdir -p "$runtime"
cp "$prebuilt/lib/libhao.dylib" "$prebuilt/lib/libhao_identity.dylib" "$runtime/"

python3 "$embed" --translate --in-place --keep-library-validation --stub "$stub" --bundle-runtime HaoRuntime \
    --skeletons "$skeletons" "$main"
python3 - "$main" <<'PY'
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
if not entitlements.get("com.apple.security.cs.allow-jit"):
    raise SystemExit("embedded Xcode stub lacks Hao's allow-jit entitlement")
v=subprocess.run(["codesign", "-d", "-vvv", "--arch", "x86_64", path], capture_output=True, text=True)
if v.returncode or "flags=" not in v.stderr or "runtime" not in v.stderr:
    raise SystemExit("embedded Xcode stub is missing its Hardened Runtime signature")
PY

list=$(mktemp "${TMPDIR:-/tmp}/intel-hao-xcode27-scan.XXXXXX")
trap 'rm -f "$list"' EXIT
python3 "$embed" --scan "$xcode" > "$list"
count=$(python3 - "$embed" "$stub" "$skeletons" "$runtime" "$xcode" "$list" <<'PY'
import concurrent.futures, os, subprocess, sys
embed, stub, skeletons, runtime, xcode, listfile = sys.argv[1:]
groups={}
with open(listfile) as f:
    for raw in f:
        program=raw.rstrip('\n')
        if not program: continue
        if not os.path.isabs(program): program=os.path.join(xcode,program)
        rel=os.path.relpath(runtime,os.path.dirname(os.path.abspath(program)))
        st=os.stat(program)
        groups.setdefault((st.st_dev,st.st_ino),[]).append((program,rel))

def embed_group(items):
    output=[]
    for program, rel in items:
        p=subprocess.run(['python3',embed,'--in-place','--stub',stub,'--bundle-runtime',rel,
                          '--skeletons',skeletons,program],capture_output=True,text=True)
        if p.returncode:
            raise RuntimeError(f"{program}: {p.stderr.strip() or p.stdout.strip()}")
        output.append(p.stdout.strip())
    return output

jobs=max(1,int(os.environ.get('INTEL_HAO_EMBED_JOBS','12')))
with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
    results=list(pool.map(embed_group,groups.values()))
for group in results:
    for line in group:
        if line: print(line)
print(sum(map(len,groups.values())))
PY
)
echo "Embedded the universal Xcode launcher and $count ARM-only program images."
echo "This records preparation only; full acceptance remains pending."
