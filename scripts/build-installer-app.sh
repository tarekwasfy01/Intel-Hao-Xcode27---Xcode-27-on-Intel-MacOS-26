#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
app=${1:-"$root/dist/Intel-Hao-Xcode27 Installer.app"}
contents="$app/Contents"
resources="$contents/Resources"

rm -rf "$app"
mkdir -p "$contents/MacOS" "$resources/InstallerPayload"
mkdir -p "$root/.work/swift-module-cache"
swiftc -parse-as-library -swift-version 5 -O -module-cache-path "$root/.work/swift-module-cache" \
    -framework SwiftUI -framework AppKit \
    "$root/installer/InstallerApp.swift" -o "$contents/MacOS/Intel-Hao-Xcode27-Installer"
ditto "$root/scripts" "$resources/InstallerPayload/scripts"
ditto "$root/releases" "$resources/InstallerPayload/releases"
ditto "$root/docs" "$resources/InstallerPayload/docs"
cat > "$contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Intel-Hao-Xcode27-Installer</string>
<key>CFBundleIdentifier</key><string>com.intelhaoxcode.installer</string>
<key>CFBundleName</key><string>Intel-Hao-Xcode27 Installer</string>
<key>CFBundleDisplayName</key><string>Intel-Hao-Xcode27 Installer</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSArchitecturePriority</key><array><string>x86_64</string></array>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Terminal is opened for interactive Apple and macOS authorization prompts.</string>
</dict></plist>
PLIST
printf 'APPL????' > "$contents/PkgInfo"
plutil -lint "$contents/Info.plist" >/dev/null
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "$app"
