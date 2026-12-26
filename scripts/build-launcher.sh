#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
xcode=${1:-${XCODE_APP_PATH:-}}
dest=${2:-"$root/dist/Xcode 27 via Hao.app"}
launcher_binary=${LAUNCHER_BINARY:-}
[[ -d "$xcode" ]] || { echo "Usage: $0 /path/to/Xcode.app [launcher.app]" >&2; exit 64; }

contents="$dest/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
rm -rf "$contents/MacOS/HaoRuntime"
if [[ -n "$launcher_binary" ]]; then
    cp "$launcher_binary" "$contents/MacOS/Launch"
else
    clang -arch x86_64 -mmacosx-version-min=26.0 -O2 -Wall -Wextra -Werror \
        -o "$contents/MacOS/Launch" "$root/src/launcher.c"
fi
cp "$xcode/Contents/Resources/Xcode.icns" "$contents/Resources/Xcode.icns"
cp "$root/scripts/find-native-xcode26.sh" "$contents/Resources/find-native-xcode26.sh"
printf '%s\n' "$xcode" > "$contents/Resources/TargetPath.txt"
# Resolve the optional host compiler on the installation Mac. Keep the helper
# in the launcher so removing the installer does not break manifest evaluation.
source "$root/scripts/swift-host-environment.sh"
if hao_configure_swift_host "$xcode/Contents/Developer"; then
    if [[ -n "${INTEL_HAO_MANIFEST_DEVELOPER_DIR:-}" ]]; then
        printf '%s\n' "$INTEL_HAO_MANIFEST_DEVELOPER_DIR" > "$contents/Resources/NativeSwiftDeveloperDir.txt"
        cp "$root/scripts/swift-manifest-host.py" "$contents/Resources/swift-manifest-host.py"
        cat > "$contents/Resources/swift-manifest-host" <<'SH'
#!/bin/bash
exec /usr/bin/python3 -B "$(dirname "$0")/swift-manifest-host.py" "$@"
SH
        chmod 0755 "$contents/Resources/swift-manifest-host"
    fi
fi
if [[ -n "${GUEST_LIBCXX_PATH:-}" ]]; then
    [[ -f "$GUEST_LIBCXX_PATH" ]] || { echo "Guest libc++ file not found: $GUEST_LIBCXX_PATH" >&2; exit 2; }
    printf '%s\n' "$GUEST_LIBCXX_PATH" > "$contents/Resources/GuestLibcxxPath.txt"
fi
if [[ -n "${GUEST_ROOT_PATH:-}" ]]; then
    [[ -d "$GUEST_ROOT_PATH" ]] || { echo "Guest root directory not found: $GUEST_ROOT_PATH" >&2; exit 2; }
    printf '%s\n' "$GUEST_ROOT_PATH" > "$contents/Resources/GuestRootPath.txt"
fi
rm -f "$contents/Resources/GuestFrameworkRoot.txt"
if [[ -n "${GUEST_FRAMEWORK_ROOT_PATH:-}" ]]; then
    [[ -d "$GUEST_FRAMEWORK_ROOT_PATH" ]] || { echo "Guest framework root missing." >&2; exit 2; }
    printf '%s\n' "$GUEST_FRAMEWORK_ROOT_PATH" > "$contents/Resources/GuestFrameworkRoot.txt"
fi
printf 'APPL????' > "$contents/PkgInfo"
cat > "$contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Launch</string>
<key>CFBundleIconFile</key><string>Xcode.icns</string>
<key>CFBundleIdentifier</key><string>com.intelhaoxcode.xcode27-launcher</string>
<key>CFBundleName</key><string>Xcode 27 via Hao</string>
<key>CFBundleDisplayName</key><string>Xcode 27 via Hao</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
<key>LSArchitecturePriority</key><array><string>x86_64</string></array>
<key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
</dict></plist>
PLIST
plutil -lint "$contents/Info.plist" >/dev/null
codesign --force --sign - "$dest"
codesign --verify --strict "$dest"
echo "$dest"
