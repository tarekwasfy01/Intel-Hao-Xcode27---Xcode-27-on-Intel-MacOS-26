#!/bin/bash
set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1

# Maintainer-only: build Hao and exact Xcode/Tahoe stub skeletons for a release.
root="$(cd "$(dirname "$0")/.." && pwd)"
xcode=${XCODE_APP_PATH:-}
[[ -d "$xcode" ]] || { echo "Set XCODE_APP_PATH to the exact Xcode app for this release." >&2; exit 64; }
vendored_source="${HAO_SOURCE_DIR:-"$root/source/hao-runtime"}"
base_commit=$(tr -d '\r\n' < "$root/patches/hao-runtime/BASE_COMMIT")
out=${HAO_RELEASE_STAGE:-"$root/dist/prebuilt-tahoe"}
jobs=${JOBS:-$(/usr/sbin/sysctl -n hw.ncpu 2>/dev/null || /usr/bin/getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)}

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

# The compiled-in ABI tables in Hao are generated against one exact native
# dyld shared cache. Do this before compiling or generating Xcode skeletons:
# a runtime that merely compiles against a different cache can still call
# native Swift/Objective-C APIs with the wrong layouts.
cache_input=${X86_CACHE_DIR:-}
cache_file=$(/usr/bin/python3 - "$cache_input" <<'PY'
import os,sys
given=sys.argv[1]
names=('dyld_shared_cache_x86_64','dyld_shared_cache_x86_64h')
if given and os.path.isfile(given) and os.path.basename(given) in names:
    print(os.path.realpath(given))
    raise SystemExit
dirs=(given,) if given else (
    '/System/Volumes/Preboot/Cryptexes/Rosetta/System/Library/dyld',
    '/System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld', '/System/Library/dyld')
for d in dirs:
    for name in names:
        path=os.path.join(d,name)
        if os.path.isfile(path):
            print(os.path.realpath(path))
            raise SystemExit
PY
)
[[ -n "$cache_file" ]] || { echo "No target x86_64/x86_64h shared cache found." >&2; exit 69; }
cache_info=$(/usr/bin/python3 - "$vendored_source/tools" "$cache_file" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import hao_macho
cache = hao_macho.Cache(sys.argv[2])
magic = bytes(cache.files[0][:16]).split(b'\0')[0].decode('ascii', 'replace')
arch = magic.split()[-1]
if arch not in ('x86_64', 'x86_64h'):
    raise SystemExit('selected native cache is not x86_64/x86_64h: ' + magic)
print(arch, cache.uuid)
PY
)
read -r cache_arch cache_uuid <<< "$cache_info"
echo "Selected native cache: architecture=$cache_arch UUID=$cache_uuid path=$cache_file"
if [[ "$cache_arch" == x86_64 ]]; then
    echo "Plain x86_64 cache detected (no x86_64h slice); this is a supported Intel CPU subtype."
fi
echo "Checking Hao's generated ABI tables against the selected host dyld cache."
abi_table_validation=passed
if ! python3 "$vendored_source/tools/hao_catalog_gate.py" "$cache_file"; then
    if [[ "${HAO_ALLOW_UNVERIFIED_ABI_TABLES:-NO}" == YES && "${HAO_LOCAL_ALPHA:-NO}" == YES ]]; then
        abi_table_validation=unverified-cache-mismatch
        echo "WARNING: continuing with existing ABI tables for a local diagnostic alpha only."
        echo "The resulting manifest will mark the payload incompatible and ineligible for release."
    else
        echo "Hao release blocked: the runtime's cache-bound ABI tables do not match this host cache." >&2
        echo "For scoped local testing only, set both HAO_ALLOW_UNVERIFIED_ABI_TABLES=YES and HAO_LOCAL_ALPHA=YES." >&2
        echo "This does not regenerate tables or validate ABI compatibility." >&2
        exit 65
    fi
fi

compat_flags=()
if [[ "${HAO_ENABLE_XCODE27_IBTOOL_COMPAT:-YES}" == YES ]]; then
    compat_flags+=(XCODE27_IBTOOL_COMPAT=1)
fi
make -C "$work" -j"$jobs" B=build/xcode27-tahoe MACOS_MIN=26.0 \
    ALLOW_SIGNED_GUEST_ROOT_WITH_LV=1 QUARANTINE_UNCERTIFIED_SWIFT_STORAGE=1 \
    XCODE27_SETTINGS_NIL_RING=1 ${compat_flags[@]+"${compat_flags[@]}"}
mkdir -p "$out/bin/front" "$out/lib" "$out/tools" "$out/skeletons" "$out/tmp"
cp "$work/build/xcode27-tahoe/hao" "$out/bin/hao"
cp "$work/build/xcode27-tahoe/hao-stub" "$out/bin/hao-stub"
cp "$work/build/xcode27-tahoe/front/stub.o" "$out/bin/front/stub.o"
cp "$work/build/xcode27-tahoe/libhao.dylib" "$out/lib/libhao.dylib"
cp "$work/build/xcode27-tahoe/libhao_identity.dylib" "$out/lib/libhao_identity.dylib"
cp "$work/build/xcode27-tahoe/libhao_swift_compat.dylib" "$out/lib/libhao_swift_compat.dylib"
cp "$work/build/xcode27-tahoe/libhao.dylib" "$out/bin/libhao.dylib"
cp "$work/build/xcode27-tahoe/libhao_identity.dylib" "$out/bin/libhao_identity.dylib"
cp "$work/build/xcode27-tahoe/libhao_swift_compat.dylib" "$out/bin/libhao_swift_compat.dylib"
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
main="$xcode/Contents/MacOS/Xcode"
tmp_main="$out/tmp/Xcode-main.tmp"
reuse_skeletons=${HAO_REUSE_SKELETONS_FROM:-}
if [[ -n "$reuse_skeletons" ]]; then
    python3 - "$reuse_skeletons" "$out" "$os_build" "$xcode_version" "$xcode_build" "$cache_uuid" <<'PY'
import hashlib, json, os, shutil, subprocess, sys
source, out, osbuild, xcode_version, xcode_build, cache_uuid = sys.argv[1:]
manifest_path=os.path.join(source, 'manifest.json')
old=json.load(open(manifest_path))
expected={'target': ('macos_build', osbuild), 'xcode': ('build', xcode_build)}
for section, (key, value) in expected.items():
    actual=old[section].get(key)
    if actual != value:
        raise SystemExit(f"cached skeletons target {section}.{key}={actual!r}, requested {value!r}")
if old['xcode'].get('version') != xcode_version:
    raise SystemExit('cached skeleton Xcode version does not match this build')
if old['cache'].get('uuid') != cache_uuid:
    raise SystemExit('cached skeleton dyld-cache UUID does not match the selected host cache')

def sha(path):
    h=hashlib.sha256()
    with open(path,'rb') as f:
        for b in iter(lambda:f.read(1024*1024),b''): h.update(b)
    return h.hexdigest()

for relative in ('bin/hao-stub', 'bin/front/stub.o', 'lib/libhao_identity.dylib'):
    wanted=old.get('files_sha256',{}).get(relative)
    current=os.path.join(out,relative)
    if not wanted or sha(current) != wanted:
        raise SystemExit(f"cannot reuse skeletons: linker input changed: {relative}")
old_exports=set(subprocess.check_output(['nm','-gjU',os.path.join(source,'lib/libhao.dylib')],text=True).split())
new_exports=set(subprocess.check_output(['nm','-gjU',os.path.join(out,'lib/libhao.dylib')],text=True).split())
missing_exports = old_exports - new_exports
if missing_exports:
    raise SystemExit('cannot reuse skeletons: libhao removed exported symbols: ' +
                     ', '.join(sorted(missing_exports)))
# New exports do not remove the two-level symbols used by the unchanged
# stub and identity library. The cache and all stub inputs are still checked
# above, and the resulting payload requires end-to-end testing.
if new_exports - old_exports and os.environ.get('HAO_LOCAL_ALPHA') != 'YES':
    raise SystemExit('cannot reuse skeletons with additional exports for a release; regenerate skeletons')
if new_exports - old_exports:
    print(f"libhao adds {len(new_exports - old_exports)} exports; existing stub inputs are unchanged.")
old_dir=os.path.join(source,'skeletons')
skels={n[:-5] for n in os.listdir(old_dir) if n.endswith('.skel')}
metadata={n[:-5] for n in os.listdir(old_dir) if n.endswith('.json')}
if not skels or skels != metadata:
    raise SystemExit('cached skeleton inventory is empty or has unpaired files')
shutil.copytree(old_dir,os.path.join(out,'skeletons'),dirs_exist_ok=True)
print(f"Reused {len(skels)} skeleton pairs after verifying Xcode, cache, stub inputs, and libhao exports.")
PY
else
    python3 "$out/tools/hao-embed" --translate --public-entitlements-only --x86-cache "$cache_file" --out "$tmp_main" --stub "$out/bin/hao-stub" \
        --bundle-runtime HaoRuntime --save-skeletons "$out/skeletons" "$main"
    rm -f "$tmp_main"
    # --scan ROOT is a dedicated listing mode, not the normal --stubs mode;
    # it intentionally takes no --x86-cache argument.
    python3 "$out/tools/hao-embed" --scan "$xcode" > "$out/tmp/programs.absolute.txt"
    "$root/scripts/list-xcode-universal-tools.sh" "$xcode" >> "$out/tmp/programs.absolute.txt"
    python3 - "$out/tools/hao-embed" "$out/bin/hao-stub" "$out/skeletons" "$out/tmp" "$out/tmp/programs.absolute.txt" "$xcode" "$root/scripts/list-xcode-universal-tools.sh" "$cache_file" <<'PY'
import os, subprocess, sys
embed, stub, skeletons, tempdir, listfile, xcode, universal_script, cache_file = sys.argv[1:]
universal = set(subprocess.check_output([universal_script, xcode], text=True).splitlines())
with open(listfile) as f:
    for raw in f:
        program=raw.rstrip('\n')
        if not program: continue
        if not os.path.isabs(program): program=os.path.join(xcode,program)
        rel=os.path.relpath(os.path.join(xcode,'Contents/MacOS/HaoRuntime'),os.path.dirname(os.path.abspath(program)))
        output=os.path.join(tempdir,'program.tmp')
        translate = ['--translate'] if program in universal else []
        subprocess.run(['python3',embed,*translate,'--public-entitlements-only','--x86-cache',cache_file,'--out',output,'--stub',stub,'--bundle-runtime',rel,
                        '--save-skeletons',skeletons,program],check=True)
        os.unlink(output)
PY
fi
python3 - "$out" "$os_version" "$os_build" "$xcode_version" "$xcode_build" "$cache_uuid" "$base_commit" "$root" "${HAO_LOCAL_ALPHA:-NO}" "$abi_table_validation" "${HAO_RELEASE_ACCEPTED:-NO}" <<'PY'
import hashlib,json,os,sys
out, osver, osbuild, xv, xb, cache, commit, root, local_alpha, abi_table_validation, accepted = sys.argv[1:]
ibtool_compat = os.environ.get('HAO_ENABLE_XCODE27_IBTOOL_COMPAT', 'YES') == 'YES'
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
   'skeletons':{'pairs':sum(1 for name in os.listdir(os.path.join(out,'skeletons')) if name.endswith('.skel')),
                'source':'local-xcode-generation' if not os.environ.get('HAO_REUSE_SKELETONS_FROM') else 'validated-cache-reuse'},
   'features':{'xcode27_ibtoold_compat':ibtool_compat,'swift_compat_helper':True},
   'abi_tables':{'host_cache_validation':abi_table_validation,'host_cache_uuid':cache},
   'compatible_with_host_cache':abi_table_validation == 'passed',
   'release_eligible':accepted == 'YES' and abi_table_validation == 'passed',
   'hao':{'repository':'https://github.com/lythka/hao-runtime.git','base_commit':commit,
          'patch':'patches/hao-runtime/xcode27-tahoe.patch','patch_sha256':sha(patch)},
   'artifact':{'filename':None,'url':None,'sha256':None},'files_sha256':files,
   'release_note':'Staged locally. Do not mark released until end-to-end acceptance passes.'}
if m['release_eligible']:
    m['status']='alpha'
    m['release_note']='Maintainer marked the validated runtime as accepted after end-to-end testing.'
elif abi_table_validation != 'passed':
    m['compatible_with_host_cache']=False
    m['release_eligible']=False
    m['release_note']='Local diagnostic alpha only: existing ABI tables did not validate against the host cache. Not for distribution.'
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
