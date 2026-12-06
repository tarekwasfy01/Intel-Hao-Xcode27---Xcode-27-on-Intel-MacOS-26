#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/installer-python.sh"

root="$(cd "$(dirname "$0")/.." && pwd)"
manifest=${1:-"$root/releases/prebuilt-tahoe.json"}
dest=${2:-"${HOME:?HOME is not set}/Library/Application Support/Intel-Hao-Xcode27/guest-cache"}
ipsw=${INTEL_HAO_IPSW:-"$root/tools/ipsw"}
[[ -x "$ipsw" ]] || ipsw="$root/installer/tools/ipsw"

[[ -x "$ipsw" ]] || {
    echo "The packaged ipsw helper is missing. This installer does not use Homebrew." >&2
    echo "Rebuild the release package with the pinned ipsw helper in installer/tools/." >&2
    exit 69
}
expected_ipsw=$(installer_python - "$root/releases/tools-lock.json" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))['ipsw']['executable_sha256'])
PY
)
actual_ipsw=$(/usr/bin/shasum -a 256 "$ipsw" | /usr/bin/awk '{print $1}')
[[ "$actual_ipsw" == "$expected_ipsw" ]] || { echo "Bundled ipsw checksum mismatch." >&2; exit 65; }
read -r build device arch expected_uuid < <(installer_python - "$manifest" <<'PY'
import json, re, sys
m=json.load(open(sys.argv[1]))
c=m.get('guest_cache', {})
build, device, arch, uuid=c.get('build'), c.get('device'), c.get('architecture'), c.get('uuid')
if (not re.fullmatch(r'[0-9A-Za-z]+', build or '') or
    not re.fullmatch(r'Mac[0-9]+,[0-9]+', device or '') or arch != 'arm64e' or
    not re.fullmatch(r'[0-9A-Fa-f-]{36}', uuid or '')):
    raise SystemExit('manifest must pin a macOS build, Mac device, arm64e cache, and UUID')
print(build, device, arch, uuid.upper())
PY
)
mkdir -p "$dest"
lock="$dest/.fetch-$build-$device.lock"
mkdir "$lock" 2>/dev/null || { echo "A guest-cache fetch is already running: $lock" >&2; exit 75; }
trap 'rmdir "$lock" 2>/dev/null || true' EXIT
cache_root="$dest/${build}__${device}"
cache="$cache_root/System/Library/dyld/dyld_shared_cache_$arch"
complete="$cache_root/.intel-hao-cache-complete"
if [[ -r "$cache" ]] && ! find "$cache_root" -type f -name '.ipsw-*.tmp' -print -quit | /usr/bin/grep -q .; then
    if INTEL_HAO_IPSW="$ipsw" "$root/scripts/validate-guest-cache.sh" "$cache" "$manifest" >/dev/null 2>&1; then
        printf '%s %s %s\n' "$build" "$device" "$arch" > "$complete"
        echo "Verified guest cache already exists: $cache_root" >&2
        printf '%s\n' "$cache_root/System/Library/dyld"
        exit 0
    fi
fi

if [[ -d "$cache_root" ]]; then
    # ipsw publishes completed output files atomically and leaves them in place
    # when another file fails. Keep those completed files for the next run.
    # An interrupted in-progress output is not guaranteed to resume by byte.
    rm -f "$complete"
    echo "Reusing completed guest-cache files from the previous extraction attempt." >&2
    partial_store="$dest/.interrupted-partials/$build/$device"
    while IFS= read -r -d '' partial; do
        relative=${partial#"$cache_root"/}
        mkdir -p "$partial_store/$(dirname "$relative")"
        mv "$partial" "$partial_store/$relative"
        echo "Preserved incomplete extraction output (not byte-resumable): $partial_store/$relative" >&2
    done < <(find "$cache_root" -type f -name '.ipsw-*.tmp' -print0)
fi
echo "Fetching Apple's macOS $build $arch cache via ranged APFS reads; the full IPSW and full disk image are not saved." >&2
url=$("$ipsw" download ipsw --macos --build "$build" --urls | /usr/bin/grep -E '^https://updates\.cdn-apple\.com/' | /usr/bin/head -n 1)
[[ -n "$url" ]] || { echo "Could not resolve the official Apple restore URL for $build." >&2; exit 69; }
pattern='^/System/Library/(dyld/dyld_shared_cache_arm64e(\..*)?|Caches/com\.apple\.dyld/dyld_shared_cache_arm64e(\..*)?)$'
"$ipsw" extract --remote --files --ranged --ranged-dmg sys --device "$device" \
    --pattern "$pattern" --output "$dest" "$url" >&2
[[ -r "$cache" ]] || { echo "Remote extraction completed without the expected cache." >&2; exit 65; }
INTEL_HAO_IPSW="$ipsw" "$root/scripts/validate-guest-cache.sh" "$cache" "$manifest" >&2
if find "$cache_root" -type f -name '.ipsw-*.tmp' -print -quit | /usr/bin/grep -q .; then
    echo "A partial ipsw temporary file remains; cache is not marked complete." >&2
    exit 65
fi
printf '%s %s %s\n' "$build" "$device" "$arch" > "$complete"
printf '%s\n' "$(dirname "$cache")"
