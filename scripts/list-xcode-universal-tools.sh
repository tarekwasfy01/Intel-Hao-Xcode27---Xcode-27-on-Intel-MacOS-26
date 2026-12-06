#!/bin/bash
set -euo pipefail

xcode=${1:?Usage: list-xcode-universal-tools.sh /path/to/Xcode.app [lipo]}
lipo=${2:-}
if [[ -z "$lipo" ]]; then
    developer="$xcode/Contents/Developer"
    for candidate in \
        /Library/Developer/CommandLineTools/usr/bin/lipo \
        "$developer/usr/bin/lipo" \
        "$developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/lipo"; do
        if [[ -x "$candidate" ]]; then lipo=$candidate; break; fi
    done
fi
root="$xcode/Contents/Applications"
[[ -d "$root" && -x "$lipo" ]] || { echo "Xcode Applications or lipo is unavailable." >&2; exit 69; }

# These user-facing developer apps and their bundled helpers can contain both
# architectures while depending on ARM-only private frameworks. Hao's normal
# --scan intentionally reports only ARM-only executables, so discover these
# universal executables separately and translate their ARM image into a Hao
# stub for Intel.
while IFS= read -r -d '' candidate; do
    archs=$("$lipo" -archs "$candidate" 2>/dev/null || true)
    [[ " $archs " == *" x86_64 "* ]] || continue
    [[ " $archs " == *" arm64 "* || " $archs " == *" arm64e "* ]] || continue
    printf '%s\n' "$candidate"
done < <(/usr/bin/find "$root" -type f -perm -111 -print0 2>/dev/null)
