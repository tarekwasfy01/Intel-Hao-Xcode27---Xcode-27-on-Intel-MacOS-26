#!/bin/bash
set -euo pipefail

os_version=$(/usr/bin/sw_vers -productVersion)
arch=$(/usr/bin/uname -m)
major=${os_version%%.*}

printf 'macOS: %s\nArchitecture: %s\n' "$os_version" "$arch"
[[ "$arch" == "x86_64" ]] || { echo "This release targets Intel x86_64 hosts." >&2; exit 64; }
[[ "$major" == "26" ]] || { echo "This release targets macOS Tahoe 26." >&2; exit 64; }

if /usr/sbin/sysctl -n hw.optional.avx1_0 >/dev/null 2>&1; then
    avx=$(/usr/sbin/sysctl -n hw.optional.avx1_0)
    [[ "$avx" == "1" ]] || { echo "Hao requires AVX; this CPU reports no AVX support." >&2; exit 64; }
else
    echo "Warning: could not read AVX capability; runtime compatibility remains unverified." >&2
fi
