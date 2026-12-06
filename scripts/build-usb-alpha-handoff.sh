#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
if [[ -n "${HANDOFF_VERSION:-}" ]]; then
    version=$HANDOFF_VERSION
    pkg=${1:-"$root/dist/Intel-Hao-Xcode27-Installer-$version.pkg"}
elif [[ -n "${1:-}" ]]; then
    pkg=$1
    filename=${pkg##*/}
    [[ "$filename" == Intel-Hao-Xcode27-Installer-*.pkg ]] || {
        echo "Could not derive the handoff version from installer package name: $filename" >&2
        exit 64
    }
    version=${filename#Intel-Hao-Xcode27-Installer-}
    version=${version%.pkg}
else
    pkg=$(ls -t "$root"/dist/Intel-Hao-Xcode27-Installer-*.pkg 2>/dev/null | head -n 1 || true)
    [[ -n "$pkg" ]] || { echo "No installer PKG exists under $root/dist." >&2; exit 69; }
    filename=${pkg##*/}
    version=${filename#Intel-Hao-Xcode27-Installer-}
    version=${version%.pkg}
fi
out=${2:-"$root/dist/Intel-Hao-Xcode27-USB-$version"}
[[ -f "$pkg" ]] || { echo "Installer PKG is missing: $pkg" >&2; exit 69; }
[[ ! -e "$out" ]] || { echo "Choose a fresh handoff output directory: $out" >&2; exit 73; }

stage=$(mktemp -d "${TMPDIR:-/tmp}/intel-hao-usb-handoff.XXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/source" "$out"

python3 - "$root" "$stage/source" <<'PY'
import os, shutil, subprocess, sys
root, dest = map(os.path.realpath, sys.argv[1:])
raw = subprocess.check_output(
    ["git", "-C", root, "ls-files", "-z", "--cached", "--others", "--exclude-standard"]
)
excluded = {
    "scripts/install-intel-simulator-host-frameworks.sh",
    "scripts/install-xcode26-simulator-device-profiles.sh",
    "scripts/patch-xcode27-simulator-version-guards.sh",
    "scripts/repair-local-intel-simulator.sh",
    "scripts/restore-local-intel-simulator.sh",
    "scripts/restore-xcode27-simulator-device-profiles.sh",
    "scripts/restore-xcode27-simulator-host-frameworks.sh",
    "scripts/restore-xcode27-simulator-version-guards.sh",
}
paths = sorted({p.decode() for p in raw.split(b"\0") if p})
for rel in paths:
    if rel in excluded or rel.startswith((".git/", ".work/", "dist/", "installer/tools/")):
        continue
    src = os.path.join(root, rel)
    dst = os.path.join(dest, rel)
    if os.path.islink(src):
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        os.symlink(os.readlink(src), dst)
    elif os.path.isfile(src):
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.copy2(src, dst)
PY

cp "$pkg" "$out/Intel-Hao-Xcode27-Installer-$version.pkg"
sed "s/0.2.0-alpha1/$version/g" "$root/docs/USB-ALPHA-HANDOFF.md" > "$out/README-USB-TEST.md"
tar -czf "$out/Intel-Hao-Xcode27-source-$version.tar.gz" -C "$stage/source" .
(
    cd "$out"
    shasum -a 256 \
        "Intel-Hao-Xcode27-Installer-$version.pkg" \
        "Intel-Hao-Xcode27-source-$version.tar.gz" > SHA256SUMS
)
echo "USB handoff ready: $out"
cat "$out/SHA256SUMS"
