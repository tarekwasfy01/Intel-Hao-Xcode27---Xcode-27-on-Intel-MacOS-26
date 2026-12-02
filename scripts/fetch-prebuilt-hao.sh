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
    if [[ "$embedded" != "$archive" ]]; then cp "$embedded" "$archive"; fi
else
    /usr/bin/curl --fail --location --retry 3 --output "$archive" "$url"
fi
printf '%s  %s\n' "$sha256" "$archive" | /usr/bin/shasum -a 256 --check --status || {
    rm -f "$archive"
    echo "Hao artifact checksum mismatch; refusing to extract it." >&2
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
    rm -f "$archive"
    echo "Hao archive contains an unsafe path; refusing to extract it." >&2
    exit 65
fi
/usr/bin/tar -xzf "$archive" -C "$dest"
echo "$dest"
