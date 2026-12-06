#!/bin/bash
set -euo pipefail

# Maintainer-only: build Hao and exact Xcode/Tahoe stub skeletons for a release.
root="$(cd "$(dirname "$0")/.." && pwd)"
xcode=${XCODE_APP_PATH:-}
[[ -d "$xcode" ]] || { echo "Set XCODE_APP_PATH to the exact Xcode app for this release." >&2; exit 64; }
vendored_source="${HAO_SOURCE_DIR:-"$root/third_party/hao-runtime"}"
base_commit=$(tr -d '\r\n' < "$root/patches/hao-runtime/BASE_COMMIT")
out=${HAO_RELEASE_STAGE:-"$root/dist/prebuilt-tahoe"}
jobs=${JOBS:-$(/usr/sbin/sysctl -n hw.ncpu)}

[[ -f "$vendored_source/Makefile" && -f "$vendored_source/src/nullmoth_exports.c" ]] || {
    echo "Missing integrated Hao source: $vendored_source" >&2
    exit 69
}
[[ ! -e "$out" ]] || { echo "Choose a fresh HAO_RELEASE_STAGE: $out" >&2; exit 73; }
mkdir -p "$root/.work"
work=$(mktemp -d "$root/.work/hao-source-build.XXXXXX")
trap 'rm -rf "$work"' EXIT
/usr/bin/rsync -a --exclude=.git --exclude=/build --exclude=.DS_Store --exclude=__pycache__ \
    "$vendored_source/" "$work/"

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
cp "$work/tools/hao-aot-use" "$out/tools/hao-aot-use"
chmod 755 "$out/tools/hao-aot-use"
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
python3 "$out/tools/hao-embed" --translate --out "$tmp_main" --stub "$out/bin/hao-stub" \
    --bundle-runtime HaoRuntime --save-skeletons "$out/skeletons" "$main"
rm -f "$tmp_main"
python3 "$out/tools/hao-embed" --scan "$xcode" > "$out/tmp/programs.absolute.txt"
"$root/scripts/list-xcode-universal-tools.sh" "$xcode" >> "$out/tmp/programs.absolute.txt"
python3 - "$out/tools/hao-embed" "$out/bin/hao-stub" "$out/skeletons" "$out/tmp" "$out/tmp/programs.absolute.txt" "$xcode" "$root/scripts/list-xcode-universal-tools.sh" <<'PY'
import os, subprocess, sys
embed, stub, skeletons, tempdir, listfile, xcode, universal_script = sys.argv[1:]
universal = set(subprocess.check_output([universal_script, xcode], text=True).splitlines())
with open(listfile) as f:
    for raw in f:
        program=raw.rstrip('\n')
        if not program: continue
        if not os.path.isabs(program): program=os.path.join(xcode,program)
        rel=os.path.relpath(os.path.join(xcode,'Contents/MacOS/HaoRuntime'),os.path.dirname(os.path.abspath(program)))
        output=os.path.join(tempdir,'program.tmp')
        translate = ['--translate'] if program in universal else []
        subprocess.run(['python3',embed,*translate,'--out',output,'--stub',stub,'--bundle-runtime',rel,
                        '--save-skeletons',skeletons,program],check=True)
        os.unlink(output)
PY
python3 - "$out" "$os_version" "$os_build" "$xcode_version" "$xcode_build" "$cache_uuid" "$base_commit" "$root" "${HAO_LOCAL_ALPHA:-NO}" <<'PY'
import hashlib,json,os,sys
out, osver, osbuild, xv, xb, cache, commit, root, local_alpha = sys.argv[1:]
patch=os.path.join(root,'patches/hao-runtime/xcode27-tahoe.patch')
with open(os.path.join(root,'releases/prebuilt-tahoe.json')) as handle:
    guest_cache=json.load(handle)['guest_cache']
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
m={'schema_version':1,'status':'alpha' if local_alpha == 'YES' else 'staged','target':{'architecture':'x86_64','macos_version':osver,'macos_build':osbuild},
   'xcode':{'version':xv,'build':xb},'cache':{'uuid':cache},'guest_cache':guest_cache,
   'hao':{'repository':'https://github.com/lythka/hao-runtime.git','base_commit':commit,
          'patch':'patches/hao-runtime/xcode27-tahoe.patch','patch_sha256':sha(patch)},
   'artifact':{'filename':None,'url':None,'sha256':None},'files_sha256':files,
   'release_note':'Staged locally. Do not mark released until end-to-end acceptance passes.'}
with open(os.path.join(out,'manifest.json'),'w') as f: json.dump(m,f,indent=2,sort_keys=True); f.write('\n')
PY

rm -rf "$out/tmp"
archive=${HAO_RELEASE_ARCHIVE:-"$root/dist/Intel-Hao-Xcode27-Hao-${os_build}-Xcode-${xcode_build}.tar.gz"}
mkdir -p "$root/dist"
tar -czf "$archive" -C "$out" .
/usr/bin/shasum -a 256 "$archive" > "$archive.sha256"
python3 - "$out/manifest.json" "$archive" <<'PY'
import hashlib
import json
import pathlib
import sys

manifest_path, archive = map(pathlib.Path, sys.argv[1:])
manifest = json.loads(manifest_path.read_text())
digest = hashlib.sha256()
with archive.open("rb") as stream:
    for block in iter(lambda: stream.read(1024 * 1024), b""):
        digest.update(block)
manifest["artifact"] = {"filename": archive.name, "url": None, "sha256": digest.hexdigest()}
archive.with_name(archive.name + ".manifest.json").write_text(
    json.dumps(manifest, indent=2, sort_keys=True) + "\n"
)
PY
echo "Staged prebuilt Hao release: $archive"
echo "Cache UUID: $cache_uuid; Xcode $xcode_version ($xcode_build); macOS $os_version ($os_build)"
echo "The artifact is not publishable until the matching install and Continue tests pass."
