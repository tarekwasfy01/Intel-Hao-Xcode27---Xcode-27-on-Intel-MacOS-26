#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
manifest=${1:-"$root/releases/prebuilt-tahoe.json"}
dest=${2:-"$root/.work/prebuilt-hao"}
embedded=${3:-}

[[ -f "$manifest" ]] || {
    echo "No published prebuilt manifest exists yet: $manifest" >&2
    echo "A maintainer must build, review and publish a matching Hao release first." >&2
    exit 69
}

read -r url sha256 filename < <(/usr/bin/python3 - "$manifest" <<'PY'
import json, sys
import re
m=json.load(open(sys.argv[1]))
if m.get('status') != 'released':
    raise SystemExit('prebuilt manifest is not marked released')
a=m.get('artifact', {})
url, digest, name = a.get('url'), a.get('sha256'), a.get('filename')
if (not url or not re.fullmatch(r'[0-9a-fA-F]{64}', digest or '') or
    not re.fullmatch(r'[A-Za-z0-9_.-]+', name or '')):
    raise SystemExit('manifest has incomplete or malformed artifact metadata')
print(url, digest, name)
PY
)

mkdir -p "$dest"
archive="$dest/$filename"
if [[ -n "$embedded" ]]; then
    [[ -f "$embedded" ]] || { echo "Bundled Hao release archive is missing: $embedded" >&2; exit 69; }
    if [[ "$embedded" != "$archive" ]]; then
        tmp="$archive.part"
        cp "$embedded" "$tmp"
        mv -f "$tmp" "$archive"
    fi
else
    part="$archive.part"
    if [[ -f "$archive" ]] && printf '%s  %s\n' "$sha256" "$archive" | /usr/bin/shasum -a 256 --check --status; then
        echo "Reusing verified Hao archive: $archive"
    else
        echo "Incomplete Hao transfers resume from the existing .part file."
        /usr/bin/curl --fail --location --retry 3 --continue-at - --output "$part" "$url"
        mv -f "$part" "$archive"
    fi
fi
printf '%s  %s\n' "$sha256" "$archive" | /usr/bin/shasum -a 256 --check --status || {
    echo "Hao artifact checksum mismatch; refusing to extract it." >&2
    echo "The downloaded archive is retained for diagnosis; remove $archive to force a fresh transfer." >&2
    exit 65
}
if ! /usr/bin/python3 - "$archive" <<'PY'
import pathlib, sys, tarfile
with tarfile.open(sys.argv[1], 'r:gz') as archive:
    for member in archive.getmembers():
        path=pathlib.PurePosixPath(member.name)
        if path.is_absolute() or '..' in path.parts:
            raise SystemExit(1)
        if not (member.isfile() or member.isdir()):
            raise SystemExit(1)
PY
then
    echo "Hao archive contains an unsafe path; refusing to extract it." >&2
    exit 65
fi
payload_is_valid() {
    [[ -x "$dest/bin/hao" && -f "$dest/bin/hao-stub" && -f "$dest/lib/libhao.dylib" &&
       -f "$dest/lib/libhao_identity.dylib" && -f "$dest/tools/hao-embed" &&
       -d "$dest/skeletons" && -f "$dest/manifest.json" ]] || return 1
    /usr/bin/python3 - "$dest/manifest.json" "$manifest" <<'PY'
import json, sys
actual, expected = (json.load(open(path)) for path in sys.argv[1:])
for group, keys in {
    'target': ('macos_version', 'macos_build'),
    'xcode': ('version', 'build'),
    'cache': ('uuid',),
}.items():
    if any(actual.get(group, {}).get(key) != expected.get(group, {}).get(key) for key in keys):
        raise SystemExit(1)
PY
}
if payload_is_valid; then
    echo "Validated Hao payload already extracted; reusing it."
else
    staging="$dest/.extracting"
    rm -rf "$staging"
    mkdir -p "$staging"
    /usr/bin/tar -xzf "$archive" -C "$staging"
    # Replace only the extracted payload after extraction has completed.
    # A failed extract therefore leaves the previous payload and archive intact.
    rm -rf "$dest/bin" "$dest/lib" "$dest/tools" "$dest/skeletons" "$dest/manifest.json"
    find "$staging" -mindepth 1 -maxdepth 1 -exec mv {} "$dest/" \;
    rmdir "$staging"
    payload_is_valid || { echo "Extracted Hao payload is incomplete or does not match the release manifest." >&2; exit 65; }
fi
echo "$dest"
