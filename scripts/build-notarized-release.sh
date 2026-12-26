#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
version=${PKG_VERSION:-0.2.0-beta4}
pkg=${1:-"$root/dist/Intel-Hao-Xcode27-Installer-$version.pkg"}
app=${INSTALLER_APP_PATH:-"$root/dist/Intel-Hao-Xcode27 Installer.app"}
app_zip="${pkg%.pkg}.app.zip"

: "${APP_SIGN_IDENTITY:?Set APP_SIGN_IDENTITY to the Developer ID Application certificate name}"
: "${INSTALLER_IDENTITY:?Set INSTALLER_IDENTITY to the Developer ID Installer certificate name}"
if [[ -n "${NOTARY_KEY_PATH:-}" ]]; then
    : "${NOTARY_KEY_ID:?Set NOTARY_KEY_ID}"
    : "${NOTARY_ISSUER:?Set NOTARY_ISSUER}"
    notary_auth=(--key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER")
else
    : "${NOTARY_PROFILE:?Set NOTARY_PROFILE or configure the App Store Connect API key}"
    notary_auth=(--keychain-profile "$NOTARY_PROFILE")
fi

case "$APP_SIGN_IDENTITY" in "Developer ID Application:"*) ;; *) echo "APP_SIGN_IDENTITY must be Developer ID Application." >&2; exit 64 ;; esac
case "$INSTALLER_IDENTITY" in "Developer ID Installer:"*) ;; *) echo "INSTALLER_IDENTITY must be Developer ID Installer." >&2; exit 64 ;; esac
[[ ! -e "$app_zip" ]] || { echo "App ZIP already exists: $app_zip" >&2; exit 73; }

INSTALLER_VERSION="$version" \
INSTALLER_EXTERNAL_HAO="${INSTALLER_EXTERNAL_HAO:-YES}" \
APP_SIGN_IDENTITY="$APP_SIGN_IDENTITY" \
INSTALLER_IDENTITY="$INSTALLER_IDENTITY" \
ALLOW_UNSIGNED_PKG=NO \
"$root/scripts/build-installer-app.sh" "$app"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/intel-hao-notary.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$app" "$tmp/installer.app.zip"
xcrun notarytool submit "$tmp/installer.app.zip" "${notary_auth[@]}" --wait
xcrun stapler staple "$app"
xcrun stapler validate "$app"
spctl --assess --type execute --verbose "$app"

SKIP_APP_BUILD=YES ALLOW_UNSIGNED_PKG=NO PKG_VERSION="$version" \
"$root/scripts/package-installer-pkg.sh" "$app" "$pkg"
xcrun notarytool submit "$pkg" "${notary_auth[@]}" --wait
xcrun stapler staple "$pkg"
xcrun stapler validate "$pkg"
pkgutil --check-signature "$pkg"
spctl --assess --type install --verbose "$pkg"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$app" "$app_zip"
/usr/bin/shasum -a 256 "$app_zip" "$pkg" > "${pkg%.pkg}.sha256"
echo "Signed and notarized installer app: $app_zip"
echo "Signed and notarized installer package: $pkg"
