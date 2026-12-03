#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
app=${1:-"$root/dist/Intel-Hao-Xcode27 Installer.app"}
if [[ "$app" != /* ]]; then app="$root/$app"; fi
mkdir -p "$(dirname "$app")"
app_parent=$(cd "$(dirname "$app")" && pwd -P)
dist_parent=$(cd "$root/dist" 2>/dev/null && pwd -P || true)
[[ -n "$dist_parent" && "$app_parent" == "$dist_parent" && "$(basename "$app")" != "." ]] || {
    echo "Installer app output must be a direct child of $root/dist" >&2
    exit 64
}
app="$app_parent/$(basename "$app")"
contents="$app/Contents"
resources="$contents/Resources"

release_status=$(/usr/bin/python3 - "$root/releases/prebuilt-tahoe.json" <<'PY'
import json, sys
print(json.load(open(sys.argv[1])).get('status', ''))
PY
)
archive=${HAO_PREBUILT_ARCHIVE:-}
if [[ "$release_status" == "released" ]]; then
    [[ -f "$archive" ]] || {
        echo "HAO_PREBUILT_ARCHIVE must point to the matching released Hao archive." >&2
        exit 69
    }
    expected=$(/usr/bin/python3 - "$root/releases/prebuilt-tahoe.json" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))['artifact']['sha256'])
PY
)
    actual=$(/usr/bin/shasum -a 256 "$archive" | /usr/bin/awk '{print $1}')
    [[ "$actual" == "$expected" ]] || { echo "Hao archive checksum does not match the release manifest." >&2; exit 65; }
elif [[ -n "$archive" ]]; then
    echo "Refusing to bundle an Hao archive while the release manifest is not released." >&2
    exit 65
fi

rm -rf "$app"
mkdir -p "$contents/MacOS" "$resources/InstallerPayload"
mkdir -p "$root/.work/swift-module-cache"
swiftc -parse-as-library -swift-version 5 -O -module-cache-path "$root/.work/swift-module-cache" \
    -framework SwiftUI -framework AppKit \
    "$root/installer/InstallerApp.swift" -o "$contents/MacOS/Intel-Hao-Xcode27-Installer"
ditto "$root/scripts" "$resources/InstallerPayload/scripts"
ditto "$root/releases" "$resources/InstallerPayload/releases"
ditto "$root/docs" "$resources/InstallerPayload/docs"
if [[ -d "$root/third_party/licenses" ]]; then
    ditto "$root/third_party/licenses" "$resources/InstallerPayload/licenses"
fi
tool_dir=${INSTALLER_TOOLS_DIR:-"$root/installer/tools"}
if [[ -d "$tool_dir" ]]; then
    mkdir -p "$resources/InstallerPayload/tools"
    for tool in xcodes ipsw; do
        if [[ -x "$tool_dir/$tool" ]]; then cp "$tool_dir/$tool" "$resources/InstallerPayload/tools/$tool"; fi
    done
fi
if [[ "$release_status" == "released" ]]; then
    cp "$archive" "$resources/InstallerPayload/prebuilt-hao.tar.gz"
    for tool in xcodes ipsw; do
        [[ -x "$resources/InstallerPayload/tools/$tool" ]] || {
            echo "Release installer must bundle the pinned $tool helper in installer/tools/." >&2
            exit 69
        }
        expected=$(/usr/bin/python3 - "$root/releases/tools-lock.json" "$tool" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))[sys.argv[2]]['executable_sha256'])
PY
)
        actual=$(/usr/bin/shasum -a 256 "$resources/InstallerPayload/tools/$tool" | /usr/bin/awk '{print $1}')
        [[ "$actual" == "$expected" ]] || { echo "$tool checksum does not match releases/tools-lock.json." >&2; exit 65; }
    done
fi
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
if [[ -n "${APP_SIGN_IDENTITY:-}" ]]; then
    codesign --force --options runtime --timestamp --sign "$APP_SIGN_IDENTITY" "$app"
else
    codesign --force --sign - "$app"
fi
codesign --verify --strict "$app"
echo "$app"
