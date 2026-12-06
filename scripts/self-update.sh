#!/bin/bash
set -euo pipefail

pkg_url=${1:?usage: self-update.sh PACKAGE_URL SHA256 VERSION}
expected_sha=${2:?missing SHA-256}
version=${3:?missing version}
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9.-]+)?$ ]] || { echo "Invalid update version." >&2; exit 64; }
if [[ ! "$expected_sha" =~ ^[0-9a-fA-F]{64}$ ]]; then
    echo "[update-error] [GitHub release metadata did not provide a valid SHA-256 digest.]" >&2
    exit 64
fi
case "$pkg_url" in
    https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/releases/download/*) ;;
    *) echo "[update-error] [Only HTTPS assets hosted by GitHub are accepted.]" >&2; exit 64 ;;
esac

support="$HOME/Library/Application Support/Intel-Hao-Xcode27"
downloads="$support/updates"
mkdir -p "$downloads"
log="$HOME/Library/Logs/Intel-Hao-Xcode27/self-update-$version.log"
mkdir -p "$(dirname "$log")"
pkg="$downloads/Intel-Hao-Xcode27-Installer-$version.pkg"
temp="$pkg.part"
echo "[update-download] [Downloading the latest installer package v$version from the GitHub release asset.]" | tee -a "$log"
/usr/bin/curl --fail --location --retry 2 --connect-timeout 20 --output "$temp" "$pkg_url" 2>&1 | tee -a "$log"
actual=$(/usr/bin/shasum -a 256 "$temp" | /usr/bin/awk '{print $1}')
if [[ "$actual" != "$(printf '%s' "$expected_sha" | /usr/bin/tr 'A-F' 'a-f')" ]]; then
    /bin/rm -f "$temp"
    echo "[update-error] [The downloaded package SHA-256 did not match GitHub release metadata.]" | tee -a "$log" >&2
    exit 65
fi
/bin/mv -f "$temp" "$pkg"
signature=$(/usr/sbin/pkgutil --check-signature "$pkg")
/usr/bin/grep -Fq 'Developer ID Installer: Tarek Wasfy (9NND3237CS)' <<< "$signature" || {
    echo "[update-error] [Unexpected Developer ID Installer identity.]" >&2
    exit 65
}
/usr/sbin/spctl --assess --type install "$pkg"
echo "[update-install] [Installing the verified macOS installer package into /Applications using the macOS authorization dialog.]" | tee -a "$log"
sudo /usr/sbin/installer -pkg "$pkg" -target / 2>&1 | tee -a "$log"
app="/Applications/Intel-Hao-Xcode27 Installer.app"
if [[ -f "$support/embedded-xcode-path" ]]; then
    echo "[update-launcher] [Replacing the existing Xcode 27 via Hao launcher.]" | tee -a "$log"
    INTEL_HAO_CONFIRM_INSTALL=YES /bin/bash "$app/Contents/Resources/InstallerPayload/scripts/install.sh"
fi
echo "[update-launch] [Opening the newly installed Intel-Hao-Xcode27 Installer.]" | tee -a "$log"
/usr/bin/open -n "$app"
echo "[update-complete] [The new installer is running. The old installer can close now.]" | tee -a "$log"
