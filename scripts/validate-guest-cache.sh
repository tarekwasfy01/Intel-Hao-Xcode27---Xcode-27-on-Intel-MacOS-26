#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/installer-python.sh"

root="$(cd "$(dirname "$0")/.." && pwd)"
cache=${1:?usage: $0 DYLD_SHARED_CACHE [MANIFEST]}
manifest=${2:-"$root/releases/prebuilt-tahoe.json"}
ipsw=${INTEL_HAO_IPSW:-"$root/tools/ipsw"}
[[ -x "$ipsw" ]] || ipsw="$root/installer/tools/ipsw"
[[ -r "$cache" && -x "$ipsw" ]] || { echo "Cache or pinned ipsw helper is missing." >&2; exit 69; }
expected=$(installer_python - "$manifest" <<'PY'
import json, re, sys
uuid=json.load(open(sys.argv[1])).get('guest_cache', {}).get('uuid', '')
if not re.fullmatch(r'[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}', uuid):
    raise SystemExit('manifest does not pin the expected guest-cache UUID')
print(uuid.upper())
PY
)
expected_hash=$(installer_python - "$root/releases/tools-lock.json" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))['ipsw']['executable_sha256'])
PY
)
actual_hash=$(/usr/bin/shasum -a 256 "$ipsw" | /usr/bin/awk '{print $1}')
[[ "$actual_hash" == "$expected_hash" ]] || { echo "Pinned ipsw helper checksum mismatch." >&2; exit 65; }
info=$("$ipsw" dyld info "$cache") || { echo "Guest cache is incomplete or unreadable." >&2; exit 65; }
if ! /usr/bin/grep -Fq "Cache UUID: $expected" <<<"$info"; then
    echo "Guest cache UUID does not match the pinned macOS build (expected $expected)." >&2
    exit 65
fi
echo "Validated arm64e guest cache UUID $expected: $cache"
