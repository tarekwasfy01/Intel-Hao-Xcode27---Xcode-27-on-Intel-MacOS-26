#!/bin/bash
set -euo pipefail

# Maintainer-only: build Hao and exact Xcode/Tahoe stub skeletons for a release.
root="$(cd "$(dirname "$0")/.." && pwd)"
xcode=${XCODE_APP_PATH:-}
[[ -d "$xcode" ]] || { echo "Set XCODE_APP_PATH to the exact Xcode app for this release." >&2; exit 64; }
source_repo=${HAO_SOURCE_REPO:-https://github.com/lythka/hao-runtime.git}
base_commit=$(tr -d '\r\n' < "$root/patches/hao-runtime/BASE_COMMIT")
patch="$root/patches/hao-runtime/xcode27-tahoe.patch"
work=${HAO_BUILD_WORKDIR:-"$root/.work/hao-runtime-release"}
out=${HAO_RELEASE_STAGE:-"$root/dist/prebuilt-tahoe"}
jobs=${JOBS:-$(/usr/sbin/sysctl -n hw.ncpu)}

if [[ -e "$out" ]]; then
    echo "Release stage already exists; choose a fresh HAO_RELEASE_STAGE: $out" >&2
    exit 73
fi
if ! git -C "$work" rev-parse --git-dir >/dev/null 2>&1; then
    if [[ -e "$work" ]] && [[ -n "$(ls -A "$work")" ]]; then
        echo "Build workdir exists but is not a Git checkout: $work" >&2
        exit 73
    fi
    mkdir -p "$(dirname "$work")"
    git clone --filter=blob:none --no-checkout "$source_repo" "$work"
    git -C "$work" fetch --depth 1 origin "$base_commit"
    git -C "$work" checkout --detach "$base_commit"
fi
actual=$(git -C "$work" rev-parse HEAD)
[[ "$actual" == "$base_commit" ]] || { echo "Wrong Hao source commit: $actual" >&2; exit 65; }
if git -C "$work" apply --reverse --check "$patch" >/dev/null 2>&1; then
    echo "Hao patch already applied."
elif git -C "$work" apply --check "$patch" >/dev/null 2>&1; then
    git -C "$work" apply "$patch"
else
    echo "Pinned Hao source does not accept the checked-in patch." >&2
    exit 65
fi

make -C "$work" -j"$jobs" B=build/xcode27-tahoe MACOS_MIN=26.0 \
    ALLOW_SIGNED_GUEST_ROOT_WITH_LV=1 QUARANTINE_UNCERTIFIED_SWIFT_STORAGE=1 \
    XCODE27_SETTINGS_NIL_RING=1
mkdir -p "$out/bin/front" "$out/lib" "$out/tools" "$out/skeletons" "$out/tmp"
cp "$work/build/xcode27-tahoe/hao" "$out/bin/hao"
cp "$work/build/xcode27-tahoe/hao-stub" "$out/bin/hao-stub"
cp "$work/build/xcode27-tahoe/front/stub.o" "$out/bin/front/stub.o"
cp "$work/build/xcode27-tahoe/libhao.dylib" "$out/lib/libhao.dylib"
cp "$work/build/xcode27-tahoe/libhao_identity.dylib" "$out/lib/libhao_identity.dylib"
cp "$work/build/xcode27-tahoe/libhao.dylib" "$out/bin/libhao.dylib"
cp "$work/build/xcode27-tahoe/libhao_identity.dylib" "$out/bin/libhao_identity.dylib"
cp "$work/tools/hao-embed" "$out/tools/hao-embed"
for module in hao_macho.py hao_fat.py hao_root.py hao_codesig.py stub_identity_gate.py; do
    cp "$work/tools/$module" "$out/tools/$module"
done
cp "$root/src/launcher.c" "$out/tools/launcher.c"
clang -arch x86_64 -mmacosx-version-min=26.0 -O2 -Wall -Wextra -Werror \
    -o "$out/bin/Launch" "$root/src/launcher.c"

os_version=$(/usr/bin/sw_vers -productVersion)
os_build=$(/usr/bin/sw_vers -buildVersion)
xcode_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$xcode/Contents/Info.plist")
xcode_build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$xcode/Contents/Info.plist")
cache_dir=${X86_CACHE_DIR:-}
if [[ -z "$cache_dir" ]]; then
    cache_dir=$(/usr/bin/python3 - <<'PY'
import os
dirs=('/System/Volumes/Preboot/Cryptexes/Rosetta/System/Library/dyld',
      '/System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld', '/System/Library/dyld')
names=('dyld_shared_cache_x86_64','dyld_shared_cache_x86_64h')
for d in dirs:
    if any(os.path.isfile(os.path.join(d,n)) for n in names):
        print(d)
        break
PY
)
fi
[[ -n "$cache_dir" ]] || { echo "No target x86 shared cache found." >&2; exit 69; }
cache_uuid=$(/usr/bin/python3 - "$out/tools" "$cache_dir" <<'PY'
import os,sys
sys.path.insert(0,sys.argv[1])
import hao_macho
for name in ('dyld_shared_cache_x86_64','dyld_shared_cache_x86_64h'):
    p=os.path.join(sys.argv[2],name)
    if os.path.isfile(p):
        print(hao_macho.Cache(p).uuid)
        break
PY
)

main="$xcode/Contents/MacOS/Xcode"
tmp_main="$out/tmp/Xcode-main.tmp"
trap 'rm -f "$tmp_main"' EXIT
python3 "$out/tools/hao-embed" --translate --out "$tmp_main" --stub "$out/bin/hao-stub" \
    --bundle-runtime HaoRuntime --save-skeletons "$out/skeletons" "$main"
rm -f "$tmp_main"
python3 "$out/tools/hao-embed" --scan "$xcode" > "$out/tmp/programs.absolute.txt"
python3 - "$out/tools/hao-embed" "$out/bin/hao-stub" "$out/skeletons" "$out/tmp" "$out/tmp/programs.absolute.txt" "$xcode" <<'PY'
import os, subprocess, sys
embed, stub, skeletons, tempdir, listfile, xcode = sys.argv[1:]
with open(listfile) as f:
    for raw in f:
        program=raw.rstrip('\n')
        if not program: continue
        if not os.path.isabs(program): program=os.path.join(xcode,program)
        rel=os.path.relpath(os.path.join(xcode,'Contents/MacOS/HaoRuntime'),os.path.dirname(os.path.abspath(program)))
        output=os.path.join(tempdir,'program.tmp')
        subprocess.run(['python3',embed,'--out',output,'--stub',stub,'--bundle-runtime',rel,
                        '--save-skeletons',skeletons,program],check=True)
        os.unlink(output)
PY
python3 - "$out" "$os_version" "$os_build" "$xcode_version" "$xcode_build" "$cache_uuid" "$base_commit" "$root" <<'PY'
import hashlib,json,os,sys
out, osver, osbuild, xv, xb, cache, commit, root = sys.argv[1:]
patch=os.path.join(root,'patches/hao-runtime/xcode27-tahoe.patch')
def sha(path):
    h=hashlib.sha256()
    with open(path,'rb') as f:
        for b in iter(lambda:f.read(1024*1024),b''): h.update(b)
    return h.hexdigest()
files={}
for base, dirs, names in os.walk(out):
    dirs[:] = [d for d in dirs if d != 'tmp']
    for name in names:
        p=os.path.join(base,name)
        files[os.path.relpath(p,out)]=sha(p)
m={'schema_version':1,'status':'staged','target':{'architecture':'x86_64','macos_version':osver,'macos_build':osbuild},
   'xcode':{'version':xv,'build':xb},'cache':{'uuid':cache},
   'hao':{'repository':'https://github.com/lythka/hao-runtime.git','base_commit':commit,
          'patch':'patches/hao-runtime/xcode27-tahoe.patch','patch_sha256':sha(patch)},
   'artifact':{'filename':None,'url':None,'sha256':None},'files_sha256':files,
   'release_note':'Staged locally. Do not mark released until end-to-end acceptance passes.'}
with open(os.path.join(out,'manifest.json'),'w') as f: json.dump(m,f,indent=2,sort_keys=True); f.write('\n')
PY

rm -rf "$out/tmp"
archive="$root/dist/Intel-Hao-Xcode27-Hao-${os_build}-Xcode-${xcode_build}.tar.gz"
mkdir -p "$root/dist"
tar -czf "$archive" -C "$out" .
/usr/bin/shasum -a 256 "$archive" > "$archive.sha256"
echo "Staged prebuilt Hao release: $archive"
echo "Cache UUID: $cache_uuid; Xcode $xcode_version ($xcode_build); macOS $os_version ($os_build)"
echo "The artifact is not publishable until the matching install and Continue tests pass."
