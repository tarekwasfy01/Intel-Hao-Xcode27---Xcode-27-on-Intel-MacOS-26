#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/installer-python.sh"

root="$(cd "$(dirname "$0")/.." && pwd)"
manifest=${1:-"$root/releases/prebuilt-tahoe.json"}
dest=${2:-"$root/.work/prebuilt-hao"}
embedded=${3:-}

[[ -f "$manifest" ]] || {
    echo "No published prebuilt manifest exists yet: $manifest" >&2
    echo "A maintainer must build, review and publish a matching Hao release first." >&2
    exit 69
}

read -r sha256 filename url < <(installer_python - "$manifest" "$embedded" <<'PY'
import json, sys
import re
m=json.load(open(sys.argv[1]))
# Compatibility and release-eligibility fields are diagnostic metadata. The
# installer attempts the payload across version differences; artifact and full
# extracted-file SHA-256 checks below remain mandatory.
a=m.get('artifact', {})
url, digest, name = a.get('url'), a.get('sha256'), a.get('filename')
if ((not url and not sys.argv[2]) or not re.fullmatch(r'[0-9a-fA-F]{64}', digest or '') or
    not re.fullmatch(r'[A-Za-z0-9_.-]+', name or '')):
    raise SystemExit('manifest has incomplete or malformed artifact metadata')
print(digest, name, url or '')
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
        echo "Reusing verified Hao archive: $archive" >&2
    else
        echo "Incomplete Hao transfers resume from the existing .part file." >&2
        /usr/bin/curl --fail --location --retry 3 --continue-at - --output "$part" "$url"
        mv -f "$part" "$archive"
    fi
fi
printf '%s  %s\n' "$sha256" "$archive" | /usr/bin/shasum -a 256 --check --status || {
    echo "Hao artifact checksum mismatch; refusing to extract it." >&2
    echo "The downloaded archive is retained for diagnosis; remove $archive to force a fresh transfer." >&2
    exit 65
}
if ! installer_python - "$archive" <<'PY'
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
       -x "$dest/tools/hao-aot-use" && -f "$dest/tools/hao_fat.py" && -f "$dest/tools/hao_root.py" &&
       -d "$dest/skeletons" && -f "$dest/manifest.json" ]] || return 1
    installer_python - "$dest/manifest.json" "$manifest" <<'PY'
import hashlib, json, os, re, sys
actual, expected = (json.load(open(path)) for path in sys.argv[1:])
if actual.get('features', {}).get('swift_compat_helper'):
    for relative in ('lib/libhao_swift_compat.dylib', 'bin/libhao_swift_compat.dylib'):
        if relative not in actual.get('files_sha256', {}):
            raise SystemExit(f'Hao archive manifest is missing the Swift helper: {relative}')
if actual.get('features', {}).get('integer_leaf'):
    for relative in ('lib/libhao_integer_leaf.dylib', 'bin/libhao_integer_leaf.dylib'):
        if relative not in actual.get('files_sha256', {}):
            raise SystemExit(f'Hao archive manifest is missing the integer backend: {relative}')
# This archive may target another supported macOS/Xcode/cache profile. Those
# identities are surfaced in the install log and embedding regenerates local
# skeletons. The archive's exact file inventory below remains authoritative.

# The old identity-only check accepted a directory with a valid manifest and
# an almost-empty skeleton directory. Verify the archive's complete inventory
# before it can be reused for a destructive in-place Xcode embed.
inventory = actual.get('files_sha256')
if not isinstance(inventory, dict) or not inventory:
    raise SystemExit('Hao archive manifest has no file-integrity inventory')
expected_inventory = expected.get('files_sha256')
if expected_inventory and inventory != expected_inventory:
    raise SystemExit('Hao archive file inventory does not match the installer release manifest')
for rel, wanted in inventory.items():
    if (not isinstance(rel, str) or rel.startswith('/') or '..' in rel.split('/') or
            not re.fullmatch(r'[0-9a-fA-F]{64}', wanted or '')):
        raise SystemExit(f'invalid Hao archive inventory entry: {rel!r}')
    path = os.path.join(os.path.dirname(sys.argv[1]), rel)
    if not os.path.isfile(path) or os.path.islink(path):
        raise SystemExit(f'Hao archive file is missing or not regular: {rel}')
    digest = hashlib.sha256()
    with open(path, 'rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(block)
    if digest.hexdigest().lower() != wanted.lower():
        raise SystemExit(f'Hao archive file hash mismatch: {rel}')

skeleton_dir = os.path.join(os.path.dirname(sys.argv[1]), 'skeletons')
keys = {name[:-5] for name in os.listdir(skeleton_dir) if name.endswith('.skel')}
metadata = {name[:-5] for name in os.listdir(skeleton_dir) if name.endswith('.json')}
if not keys or keys != metadata:
    raise SystemExit(f'Hao skeleton inventory is empty or unpaired: {len(keys)} binaries, {len(metadata)} metadata files')
if any(f'skeletons/{key}.skel' not in inventory or f'skeletons/{key}.json' not in inventory for key in keys):
    raise SystemExit('Hao skeleton directory contains files missing from the archive manifest')
PY
}
if payload_is_valid; then
    echo "Validated Hao payload already extracted; reusing it." >&2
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
