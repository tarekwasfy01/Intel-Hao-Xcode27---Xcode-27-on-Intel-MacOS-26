#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
app=${1:-"$root/dist/Intel-Hao-Xcode27 Installer.app"}
version=${PKG_VERSION:-0.1.0}
out=${2:-"$root/dist/Intel-Hao-Xcode27-Installer-$version.pkg"}
[[ ! -e "$out" ]] || { echo "Output already exists; choose a fresh package path: $out" >&2; exit 73; }
if [[ "${SKIP_APP_BUILD:-NO}" != "YES" ]]; then
    "$root/scripts/build-installer-app.sh" "$app" >/dev/null
else
    [[ -d "$app" ]] || { echo "Installer app missing: $app" >&2; exit 69; }
fi
[[ -n "${INSTALLER_IDENTITY:-}" || "${ALLOW_UNSIGNED_PKG:-}" == "YES" ]] || {
    echo "Set INSTALLER_IDENTITY for a signed release, or ALLOW_UNSIGNED_PKG=YES for a local development package." >&2
    exit 64
}

stage=$(mktemp -d "${TMPDIR:-/tmp}/intel-hao-xcode27-pkg.XXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/Applications"
ditto "$app" "$stage/Applications/Intel-Hao-Xcode27 Installer.app"

args=(--root "$stage" --scripts "$root/scripts/pkg" --identifier com.intelhaoxcode.installer.pkg --version "$version" --install-location /)
if [[ -n "${INSTALLER_IDENTITY:-}" ]]; then args+=(--sign "$INSTALLER_IDENTITY"); fi
pkgbuild "${args[@]}" "$out"
echo "$out"

