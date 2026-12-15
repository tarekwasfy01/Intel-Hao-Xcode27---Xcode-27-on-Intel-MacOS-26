#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
app=${1:-"$root/dist/Intel-Hao-Xcode27 Installer.app"}
version=${PKG_VERSION:-0.2.0-beta3.5}
out=${2:-"$root/dist/Intel-Hao-Xcode27-Installer-$version.pkg"}
[[ ! -e "$out" ]] || { echo "Output already exists; choose a fresh package path: $out" >&2; exit 73; }
if [[ "${SKIP_APP_BUILD:-NO}" != "YES" ]]; then
    INSTALLER_VERSION="$version" APP_SIGN_IDENTITY="${APP_SIGN_IDENTITY:-}" "$root/scripts/build-installer-app.sh" "$app" >/dev/null
else
    [[ -d "$app" ]] || { echo "Installer app missing: $app" >&2; exit 69; }
fi
[[ -n "${INSTALLER_IDENTITY:-}" || "${ALLOW_UNSIGNED_PKG:-}" == "YES" ]] || {
    echo "Set INSTALLER_IDENTITY for a signed release, or ALLOW_UNSIGNED_PKG=YES for a local development package." >&2
    exit 64
}
if [[ -n "${INSTALLER_IDENTITY:-}" ]]; then
    case "$INSTALLER_IDENTITY" in
        "Developer ID Installer:"*) ;;
        *) echo "INSTALLER_IDENTITY must be an Apple Developer ID Installer identity for direct distribution." >&2; exit 64 ;;
    esac
    [[ -n "${APP_SIGN_IDENTITY:-}" ]] || {
        echo "Set APP_SIGN_IDENTITY to a matching Developer ID Application identity as well." >&2
        exit 64
    }
    security find-identity -v | grep -Fq "$INSTALLER_IDENTITY" || {
        echo "The requested Developer ID Installer identity is not available in the keychain." >&2
        exit 69
    }
fi

stage=$(mktemp -d "${TMPDIR:-/tmp}/intel-hao-xcode27-pkg.XXXXXX")
component_plist="${stage}.components.plist"
trap 'rm -rf "$stage" "$component_plist"' EXIT
mkdir -p "$stage/Applications"
ditto "$app" "$stage/Applications/Intel-Hao-Xcode27 Installer.app"

# pkgbuild infers app bundles as relocatable by default. On machines that have
# launched an older copy from the build directory, PackageKit can then install
# this payload into that stale registered location instead of /Applications.
# Pin the component to the package's declared install location.
pkgbuild --analyze --root "$stage" "$component_plist" >/dev/null
/usr/libexec/PlistBuddy -c 'Set :0:BundleIsRelocatable false' "$component_plist"

args=(--root "$stage" --component-plist "$component_plist" --scripts "$root/scripts/pkg" --identifier com.intelhaoxcode.installer.pkg --version "$version" --install-location /)
if [[ -n "${INSTALLER_IDENTITY:-}" ]]; then args+=(--sign "$INSTALLER_IDENTITY"); fi
pkgbuild "${args[@]}" "$out"
echo "$out"

