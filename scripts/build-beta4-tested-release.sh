#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
manifest="$root/releases/prebuilt-tahoe-beta4-build-tested.json"
version=0.2.0-beta4-build-tested
app="$root/dist/Intel-Hao-Xcode27 Installer beta4-build-tested External DeveloperID.app"
pkg="$root/dist/Intel-Hao-Xcode27-Installer-${version}-DeveloperID.pkg"
archive="$root/dist/github-runtime-beta4/Intel-Hao-Xcode27-Hao-beta4-build-tested.tar.gz"

[[ ! -e "$app" && ! -e "$pkg" && ! -e "${pkg%.pkg}.app.zip" ]] || {
    echo "Release outputs already exist. Move them aside before rebuilding." >&2
    exit 73
}
: "${APP_SIGN_IDENTITY:?Set the Developer ID Application identity}"
: "${INSTALLER_IDENTITY:?Set the Developer ID Installer identity}"
mkdir -p "$(dirname "$archive")"
if [[ ! -f "$archive" ]]; then
    url=$(/usr/bin/python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["artifact"]["url"])' "$manifest")
    /usr/bin/curl --fail --location --retry 3 --continue-at - --output "$archive.part" "$url"
    /bin/mv "$archive.part" "$archive"
fi
/usr/bin/python3 - "$manifest" "$archive" <<'PY'
import hashlib, json, pathlib, sys
expected = json.load(open(sys.argv[1]))["artifact"]["sha256"]
if hashlib.sha256(pathlib.Path(sys.argv[2]).read_bytes()).hexdigest() != expected:
    raise SystemExit("Runtime archive does not match the release manifest.")
PY
export INSTALLER_ALLOW_DIAGNOSTIC_DISTRIBUTION=YES INSTALLER_EXTERNAL_HAO=YES
export INSTALLER_HAO_MANIFEST="$manifest" HAO_PREBUILT_ARCHIVE="$archive"
export PKG_VERSION="$version" INSTALLER_APP_PATH="$app"
exec /bin/bash "$root/scripts/build-notarized-release.sh" "$pkg"
