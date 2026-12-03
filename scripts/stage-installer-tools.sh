#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
lock="$root/releases/tools-lock.json"
dest=${1:-"$root/installer/tools"}
licenses="$root/third_party/licenses"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/intel-hao-tools.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$dest" "$licenses"

read -r xcodes_version xcodes_license_url xcodes_license_hash ipsw_url ipsw_archive_hash ipsw_release_hash ipsw_hash ipsw_license_hash < <(/usr/bin/python3 - "$lock" <<'PY'
import json, sys
m=json.load(open(sys.argv[1]))
x, i=m['xcodes'], m['ipsw']
print(x['version'], x['license_url'], x['license_sha256'], i['url'], i['archive_sha256'], i['release_executable_sha256'], i['executable_sha256'], i['license_sha256'])
PY
)

"$root/scripts/fetch-xcodes-cli.sh" "$tmp/xcodes" >/dev/null
cp "$tmp/xcodes/xcodes" "$dest/xcodes"

ipsw_archive="$tmp/ipsw.tar.gz"
/usr/bin/curl --fail --location --retry 3 --output "$ipsw_archive" "$ipsw_url"
printf '%s  %s\n' "$ipsw_archive_hash" "$ipsw_archive" | /usr/bin/shasum -a 256 --check --status || {
    echo "Official ipsw release archive checksum mismatch." >&2
    exit 65
}
/usr/bin/python3 - "$ipsw_archive" "$tmp/ipsw" <<'PY'
import pathlib, sys, tarfile
archive, output=sys.argv[1:]
with tarfile.open(archive, 'r:gz') as tf:
    selected=[]
    for member in tf.getmembers():
        path=pathlib.PurePosixPath(member.name)
        if path.is_absolute() or '..' in path.parts or member.issym() or member.islnk():
            raise SystemExit('unsafe member in verified ipsw release archive')
        if path.as_posix() in ('ipsw', 'LICENSE'):
            if not member.isfile(): raise SystemExit('expected regular ipsw/license file')
            selected.append(member)
    if {pathlib.PurePosixPath(m.name).as_posix() for m in selected} != {'ipsw', 'LICENSE'}:
        raise SystemExit('ipsw release archive lacks executable or license')
    for member in selected:
        name=pathlib.PurePosixPath(member.name).name
        with tf.extractfile(member) as source, open(pathlib.Path(output).parent/name, 'wb') as target:
            target.write(source.read())
PY
actual_ipsw_release_hash=$(/usr/bin/shasum -a 256 "$tmp/ipsw" | /usr/bin/awk '{print $1}')
[[ "$actual_ipsw_release_hash" == "$ipsw_release_hash" ]] || { echo "Official ipsw executable checksum mismatch." >&2; exit 65; }
/usr/bin/lipo -thin x86_64 "$tmp/ipsw" -output "$tmp/ipsw-x86_64"
actual_ipsw_hash=$(/usr/bin/shasum -a 256 "$tmp/ipsw-x86_64" | /usr/bin/awk '{print $1}')
[[ "$actual_ipsw_hash" == "$ipsw_hash" ]] || { echo "Thinned ipsw executable checksum mismatch." >&2; exit 65; }
/bin/chmod 0755 "$tmp/ipsw-x86_64"
cp "$tmp/ipsw-x86_64" "$dest/ipsw"
cp "$tmp/LICENSE" "$licenses/ipsw-MIT.txt"

/usr/bin/curl --fail --location --retry 3 --output "$tmp/xcodes-LICENSE" "$xcodes_license_url"
actual_xcodes_license_hash=$(/usr/bin/shasum -a 256 "$tmp/xcodes-LICENSE" | /usr/bin/awk '{print $1}')
[[ "$actual_xcodes_license_hash" == "$xcodes_license_hash" ]] || { echo "Xcodes license hash mismatch." >&2; exit 65; }
cp "$tmp/xcodes-LICENSE" "$licenses/xcodes-MIT.txt"

echo "Staged pinned xcodes $xcodes_version and ipsw into $dest; no Homebrew used."
