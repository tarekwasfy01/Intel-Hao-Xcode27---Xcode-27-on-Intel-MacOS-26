#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/installer-python.sh"

root="$(cd "$(dirname "$0")/.." && pwd)"
if [[ $# -ne 4 ]]; then
    echo "Usage: $0 GitHub-asset-URL SHA256 filename release-tag" >&2
    exit 64
fi
url=$1
sha256=$(printf '%s' "$2" | /usr/bin/tr '[:upper:]' '[:lower:]')
filename=$3
release_tag=$4
release_prefix='https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/releases/download/hao-'
[[ "$url" == "$release_prefix"* ]] || { echo "Runtime asset URL is not from this project's GitHub prereleases." >&2; exit 64; }
[[ "$filename" =~ ^Intel-Hao-Xcode27-Hao-[A-Za-z0-9_.-]+\.tar\.gz$ ]] || { echo "Invalid runtime archive filename." >&2; exit 64; }
[[ "${url##*/}" == "$filename" ]] || { echo "Runtime URL and asset filename do not match." >&2; exit 64; }
[[ "$sha256" =~ ^[0-9a-f]{64}$ ]] || { echo "GitHub did not provide a valid SHA-256 asset digest." >&2; exit 64; }
[[ "$release_tag" =~ ^hao-v[0-9A-Za-z.+-]+$ ]] || { echo "Invalid runtime prerelease tag." >&2; exit 64; }

support=${INTEL_HAO_RUNTIME_SUPPORT_DIR:-"${HOME:?HOME is not set}/Library/Application Support/Intel-Hao-Xcode27"}
runtime_dir="$support/runtime-updates/$sha256"
/bin/mkdir -p "$runtime_dir"
archive="$runtime_dir/$filename"
if [[ ! -f "$archive" ]] || ! printf '%s  %s\n' "$sha256" "$archive" | /usr/bin/shasum -a 256 --check --status; then
    part="$archive.part"
    echo "[runtime-update] Downloading $release_tag from the GitHub prerelease; GitHub's published SHA-256 will be checked before extraction."
    /usr/bin/curl --fail --location --retry 3 --continue-at - --output "$part" "$url"
    printf '%s  %s\n' "$sha256" "$part" | /usr/bin/shasum -a 256 --check --status || {
        echo "Runtime archive does not match GitHub's published asset digest; refusing to use it." >&2
        exit 65
    }
    /bin/mv -f "$part" "$archive"
else
    echo "[runtime-update] Reusing the cached runtime archive after its GitHub SHA-256 check."
fi

baseline="$root/releases/prebuilt-tahoe.json"
manifest="$runtime_dir/prebuilt-tahoe.json"
installer_python - "$archive" "$baseline" "$manifest" "$sha256" "$filename" "$url" "$release_tag" <<'PY'
import json, os, pathlib, re, sys, tarfile

archive_path, baseline_path, output_path, digest, filename, url, tag = sys.argv[1:]
with open(baseline_path, encoding='utf-8') as stream:
    baseline = json.load(stream)

def safe_rel(value):
    if not isinstance(value, str) or value.startswith('/') or '\\' in value:
        return False
    parts = pathlib.PurePosixPath(value).parts
    return bool(parts) and '..' not in parts

try:
    with tarfile.open(archive_path, 'r:gz') as package:
        members = package.getmembers()
        manifest_member = None
        for member in members:
            normalized = member.name.removeprefix('./')
            if not (member.isfile() or member.isdir()) or (
                    normalized not in ('', '.') and not safe_rel(normalized)) or (
                    normalized in ('', '.') and not member.isdir()):
                raise ValueError(f'unsafe runtime archive member: {member.name!r}')
            if normalized == 'manifest.json':
                if manifest_member is not None or not member.isfile():
                    raise ValueError('runtime archive has an ambiguous manifest.json')
                manifest_member = member
        if manifest_member is None:
            raise ValueError('runtime archive has no embedded manifest.json')
        stream = package.extractfile(manifest_member)
        if stream is None:
            raise ValueError('embedded runtime manifest cannot be read')
        actual = json.load(stream)
except Exception as error:
    raise SystemExit(f'Runtime archive structure is invalid: {error}')

print('[compatibility] Trying the selected GitHub runtime regardless of its declared macOS, Xcode, or cache identity.')
print('[compatibility] Runtime file inventory and downloaded archive SHA-256 are still enforced.')
inventory = actual.get('files_sha256')
if not isinstance(inventory, dict) or not inventory:
    raise SystemExit('Runtime manifest contains no file-integrity inventory.')
for rel, expected in inventory.items():
    if not safe_rel(rel) or not re.fullmatch(r'[0-9a-fA-F]{64}', expected or ''):
        raise SystemExit(f'Invalid runtime inventory entry: {rel!r}')

actual['artifact'] = {'filename': filename, 'sha256': digest, 'url': url}
actual['status'] = 'alpha'
actual['release_note'] = f'GitHub runtime prerelease {tag}; archive identity was checked against GitHub release asset SHA-256.'
path = pathlib.Path(output_path)
tmp = path.with_suffix('.tmp')
tmp.write_text(json.dumps(actual, indent=2) + '\n', encoding='utf-8')
os.replace(tmp, path)
PY

if [[ "${INTEL_HAO_RUNTIME_PREPARE_ONLY:-NO}" == YES ]]; then
    echo "[runtime-update] Prepared and validated the GitHub runtime without installing it: $manifest"
    exit 0
fi

selected="$support/selected-runtime-manifest.json"
/usr/bin/ditto "$manifest" "$selected.tmp"
/bin/mv -f "$selected.tmp" "$selected"
echo "[runtime-update] Compatible runtime manifest prepared and stored for resume: $selected"
INTEL_HAO_RUNTIME_MANIFEST="$selected" INTEL_HAO_RUNTIME_ARCHIVE_PATH="$archive" \
    /bin/bash "$root/scripts/install.sh"
