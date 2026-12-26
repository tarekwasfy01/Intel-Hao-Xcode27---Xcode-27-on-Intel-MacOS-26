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
expected_arch=$(installer_python - "$manifest" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))['target']['architecture'])
PY
)
[[ "$arch" == "$expected_arch" ]] || { echo "Runtime host architecture $arch is unsupported (expected $expected_arch)." >&2; exit 64; }

# Xcode discovery and the embedder depend on Apple's code-signature verifier.
# Fail before downloading/replacing Xcode if this host cannot validate even a
# sealed macOS platform binary; do not weaken signature checks as a fallback.
if signature_error=$(/usr/bin/codesign --verify --strict /bin/ls 2>&1); then
    echo "Apple code-signature verification: available"
else
    case "$signature_error" in
        *CSSMERR_TP_NOT_TRUSTED*)
            echo "[compatibility] Local Apple certificate-chain trust is unavailable (CSSMERR_TP_NOT_TRUSTED); continuing to the XIP-specific checks." >&2
            echo "The Xcode source must still come from Apple's XIP flow and pass the Xcode Team ID/resource checks before embedding." >&2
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
