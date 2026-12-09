#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/installer-python.sh"

os_version=$(/usr/bin/sw_vers -productVersion)
os_build=$(/usr/bin/sw_vers -buildVersion)
arch=$(/usr/bin/uname -m)

printf 'macOS: %s (%s)\nArchitecture: %s\n' "$os_version" "$os_build" "$arch"
[[ "$arch" == "x86_64" ]] || { echo "This release targets Intel x86_64 hosts." >&2; exit 64; }

root="$(cd "$(dirname "$0")/.." && pwd)"
manifest=${INTEL_HAO_RELEASE_MANIFEST:-"$root/releases/prebuilt-tahoe.json"}
[[ -f "$manifest" ]] || { echo "Release manifest is missing: $manifest" >&2; exit 69; }
read -r expected_version expected_build expected_arch < <(installer_python - "$manifest" <<'PY'
import json, sys
m=json.load(open(sys.argv[1]))
if m.get('status') not in ('alpha', 'released'):
    raise SystemExit('release manifest is not marked alpha or released')
t=m.get('target', {})
print(t.get('macos_version', ''), t.get('macos_build', ''), t.get('architecture', ''))
PY
)
[[ "$os_version" == "$expected_version" && "$os_build" == "$expected_build" && "$arch" == "$expected_arch" ]] || {
    echo "This payload targets macOS $expected_version build $expected_build on $expected_arch; this host is $os_version build $os_build on $arch." >&2
    echo "Stopping before large downloads or changes to Xcode." >&2
    exit 64
}

# Xcode discovery and the embedder depend on Apple's code-signature verifier.
# Fail before downloading/replacing Xcode if this host cannot validate even a
# sealed macOS platform binary; do not weaken signature checks as a fallback.
if signature_error=$(/usr/bin/codesign --verify --strict /bin/ls 2>&1); then
    echo "Apple code-signature verification: available"
else
    case "$signature_error" in
        *CSSMERR_TP_NOT_TRUSTED*)
            echo "Apple code-signature trust is unavailable on this host (CSSMERR_TP_NOT_TRUSTED)." >&2
            echo "The installer stopped before downloading or replacing Xcode. Repair/restart macOS trust services, then rerun preflight." >&2
            exit 65
            ;;
        *)
            echo "Could not verify the sealed macOS platform binary /bin/ls: $signature_error" >&2
            echo "The installer stopped before downloading or replacing Xcode." >&2
            exit 65
            ;;
    esac
fi

if /usr/sbin/sysctl -n hw.optional.avx1_0 >/dev/null 2>&1; then
    avx=$(/usr/sbin/sysctl -n hw.optional.avx1_0)
    [[ "$avx" == "1" ]] || { echo "Hao requires AVX; this CPU reports no AVX support." >&2; exit 64; }
else
    echo "Warning: could not read AVX capability; runtime compatibility remains unverified." >&2
fi
