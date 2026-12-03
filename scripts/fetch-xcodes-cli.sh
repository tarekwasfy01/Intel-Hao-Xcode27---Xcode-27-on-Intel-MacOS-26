#!/bin/bash
set -euo pipefail

dest=${1:-"${HOME:?HOME is not set}/Library/Application Support/Intel-Hao-Xcode27/toolchain"}
version=2.2.1
url="https://github.com/XcodesOrg/xcodes/releases/download/$version/xcodes.zip"
expected_sha256=b7e60a095dcba4235a4634e6c996dbb7bbb65e3b580c79c3ed7eb5cf02e57ce3
expected_binary_sha256=a102fd8aa54dae6d92715f1c23746e11c95734aa15ce5a962181961bdfc76737

mkdir -p "$dest"
archive="$dest/xcodes-$version.zip"
/usr/bin/curl --fail --location --retry 3 --output "$archive" "$url"
actual_sha256=$(/usr/bin/shasum -a 256 "$archive" | /usr/bin/awk '{print $1}')
[[ "$actual_sha256" == "$expected_sha256" ]] || {
    rm -f "$archive"
    echo "Official xcodes archive checksum mismatch." >&2
    exit 65
}

binary="$dest/xcodes"
/usr/bin/python3 - "$archive" "$binary" <<'PY'
import pathlib, stat, sys, zipfile
archive, output = sys.argv[1:]
matches=[]
with zipfile.ZipFile(archive) as z:
    for info in z.infolist():
        path=pathlib.PurePosixPath(info.filename)
        if path.is_absolute() or '..' in path.parts:
            raise SystemExit('unsafe path in xcodes archive')
        mode=(info.external_attr >> 16) & 0xFFFF
        if stat.S_ISLNK(mode):
            raise SystemExit('symlink in xcodes archive')
        if not info.is_dir() and path.name == 'xcodes':
            matches.append(info)
    if len(matches) != 1:
        raise SystemExit('expected exactly one xcodes executable in the official archive')
    with z.open(matches[0]) as source, open(output, 'wb') as target:
        target.write(source.read())
PY
/bin/chmod 0755 "$binary"
actual_binary_sha256=$(/usr/bin/shasum -a 256 "$binary" | /usr/bin/awk '{print $1}')
[[ "$actual_binary_sha256" == "$expected_binary_sha256" ]] || {
    rm -f "$binary"
    echo "Official xcodes executable checksum mismatch." >&2
    exit 65
}
echo "$binary"
