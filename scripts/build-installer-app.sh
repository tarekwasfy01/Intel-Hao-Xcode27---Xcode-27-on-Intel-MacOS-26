#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
app=${1:-"$root/dist/Intel-Hao-Xcode27 Installer.app"}
app_version=${INSTALLER_VERSION:-0.2.0-beta4}
bundle_identifier=${INSTALLER_BUNDLE_ID:-com.intelhaoxcode.installer}
app_sign_identity=${APP_SIGN_IDENTITY:-}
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

release_manifest=${INSTALLER_HAO_MANIFEST:-"$root/releases/prebuilt-tahoe.json"}
release_status=$(/usr/bin/python3 - "$release_manifest" <<'PY'
import json, sys
import os
m = json.load(open(sys.argv[1]))
if m.get('release_eligible') is False or m.get('compatible_with_host_cache') is False:
    local_diagnostic = (os.environ.get('INSTALLER_ALLOW_DIAGNOSTIC') == 'YES' and
        not os.environ.get('APP_SIGN_IDENTITY') and not os.environ.get('INSTALLER_IDENTITY'))
    signed_candidate = (os.environ.get('INSTALLER_ALLOW_DIAGNOSTIC_DISTRIBUTION') == 'YES' and
        os.environ.get('INSTALLER_EXTERNAL_HAO') == 'YES' and
        (m.get('artifact', {}).get('url') or '').startswith('https://github.com/tarekwasfy01/'))
    if not (local_diagnostic or signed_candidate):
        raise SystemExit('Diagnostic Hao requires a local test build or explicit external-runtime distribution opt-in.')
    if m.get('status') != 'alpha':
        raise SystemExit('Diagnostic local installer requires an alpha runtime archive.')
    print('Bundling explicitly authorized diagnostic Hao; compatibility remains unverified.', file=sys.stderr)
print(m.get('status', ''))
PY
)
archive=${HAO_PREBUILT_ARCHIVE:-}
external_hao=${INSTALLER_EXTERNAL_HAO:-NO}
if [[ "$release_status" == "released" || "$release_status" == "alpha" ]]; then
    [[ -f "$archive" ]] || {
        echo "HAO_PREBUILT_ARCHIVE must point to the matching released Hao archive." >&2
        exit 69
    }
    expected=$(/usr/bin/python3 - "$release_manifest" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))['artifact']['sha256'])
PY
)
    actual=$(/usr/bin/shasum -a 256 "$archive" | /usr/bin/awk '{print $1}')
    [[ "$actual" == "$expected" ]] || { echo "Hao archive checksum does not match the release manifest." >&2; exit 65; }
elif [[ -n "$archive" ]]; then
    echo "Refusing to bundle a Hao archive unless the manifest is alpha or released." >&2
    exit 65
fi

rm -rf "$app"
mkdir -p "$contents/MacOS" "$resources/InstallerPayload"
mkdir -p "$root/.work/swift-module-cache"
swiftc -parse-as-library -swift-version 5 -O -module-cache-path "$root/.work/swift-module-cache" \
    -framework SwiftUI -framework AppKit \
    "$root/installer/InstallerApp.swift" "$root/installer/InstallerVersionOrdering.swift" \
    "$root/installer/GitHubReleasePagination.swift" \
    "$root/installer/XcodeDownloadProgress.swift" \
    -o "$contents/MacOS/Intel-Hao-Xcode27-Installer"
icon_work="$root/.work/installer-icon"
mkdir -p "$icon_work"
swiftc -O -module-cache-path "$root/.work/swift-module-cache" -framework AppKit \
    "$root/installer/InstallerIcon.swift" -o "$icon_work/render-icon"
"$icon_work/render-icon" "$resources/InstallerLogo.png"
iconset="$icon_work/Intel-Hao-Xcode27.iconset"
rm -rf "$iconset"
mkdir -p "$iconset"
for spec in '16:16x16' '32:16x16@2x' '32:32x32' '64:32x32@2x' '128:128x128' '256:128x128@2x' '256:256x256' '512:256x256@2x' '512:512x512' '1024:512x512@2x'; do
    pixels=${spec%%:*}; name=${spec#*:}
    sips -s format png -z "$pixels" "$pixels" "$resources/InstallerLogo.png" --out "$iconset/icon_${name}.png" >/dev/null
done
/usr/bin/python3 - "$iconset" "$resources/AppIcon.icns" <<'PY'
import pathlib, struct, sys
root, output = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
entries = [(b'icp4', 'icon_16x16.png'), (b'icp5', 'icon_32x32.png'),
           (b'icp6', 'icon_32x32@2x.png'), (b'ic07', 'icon_128x128.png'),
           (b'ic08', 'icon_256x256.png'), (b'ic09', 'icon_512x512.png'),
           (b'ic10', 'icon_512x512@2x.png')]
chunks = []
for kind, name in entries:
    data = (root / name).read_bytes()
    chunks.append(struct.pack('>4sI', kind, len(data) + 8) + data)
payload = b''.join(chunks)
output.write_bytes(struct.pack('>4sI', b'icns', len(payload) + 8) + payload)
PY
# Bundle the optional browser worker and its native Hao adapter.
bash "$root/scripts/build-browser-worker.sh" "$resources/InstallerPayload/browser-tools"
# Include the optional CLI build supervisor alongside the installation scripts.
# Simulator boot remains outside the supported installation workflow.
payload_scripts=(
    hao-workerctl
    check-host.sh
    cleanup-obsolete-launchers.sh
    disable-unsupported-platforms.sh
    download-xcode.sh
    xcodes-native-download.py
    installer-python.sh
    embed-xcode.sh
    build-host-skeletons.py
    embed-xcode-image-set.py
    embed-xcode-selfcontained-swift-plugins.py
    fetch-guest-cache.sh
    fetch-prebuilt-hao.sh
    fetch-xcodes-cli.sh
    select-xcodes-architecture.py
    find-xcode.sh
    install.sh
    install-runtime-update.sh
    install-root-phase.sh
    xcodebuild-hao.sh
    ibtool
    ibtool-route.py
    find-native-xcode26.sh
    validate-xcode-target.sh
    ensure-native-xcode26-tools.sh
    prepare-xcode26-private-framework-overlay.sh
    run-native-xcode26-tool.sh
    prepare-coredevice-client-overlay.sh
    simctl-host.sh
    smoke-simulator-host.py
    run-simulator-smoke.sh
    smoke-build-matrix.py
    create-build-tool-wrapper.py
    actool
    actool-tag-cache.sh
    recover-xcodebuild.py
    repair-xcode-tool-architecture.py
    swift-manifest-host.py
    swift-manifest-host.sh
    swift-host-environment.sh
    swiftpm-hao.sh
    repair-xcode27-simulator-profile-compat.py
    install-xcode26-simulator-device-profiles.sh
    install-intel-simulator-host-frameworks.sh
    run-optional-simulator-profile-repair.sh
    launch-xcode.sh
    open-system-components-installer.sh
    prepare-hao-guest-root.sh
    validate-guest-cache.sh
    build-launcher.sh
    aot-xcode.sh
    create-support-report.sh
    redact-support-report.py
    self-update.sh
    translate-full.sh
    prepare-nullmoth-provider.sh
    nullmoth-provider-fingerprint.sh
    validate-xcode-tool-stubs.py
    validate-hao-embed-tools.py
    supplement-hao-skeletons.py
    skeleton_inventory.py
    scan-arm-only-dylibs.py
    scan-arm-xcode-executables.py
    seed-nullmoth-prewarm.py
    inventory-xcode-mach-o.py
    nullmoth-provider-worker.sh
    start-nullmoth-prewarm.sh
    nullmoth-prewarm-once.sh
    run-nullmoth-tool.sh
    list-xcode-universal-tools.sh
    list-xcode-universal-tools.py
    restore-unsupported-platforms.sh
    unhide-xcode.sh
)
mkdir -p "$resources/InstallerPayload/scripts/pkg"
for script in "${payload_scripts[@]}"; do
    [[ -f "$root/scripts/$script" ]] || { echo "Missing installer payload script: $script" >&2; exit 69; }
    cp "$root/scripts/$script" "$resources/InstallerPayload/scripts/$script"
done
mkdir -p "$resources/InstallerPayload/scripts/metadata"
cp "$root/scripts/metadata/actool-27.2-4de4397c.plist" "$resources/InstallerPayload/scripts/metadata/"
# Keep the embed policy in the installer source instead of inheriting an
# older hao-embed copy from a previously published runtime archive. The
# embedder is Python and these modules are its complete local dependencies.
hao_embed_tools="$resources/InstallerPayload/HaoEmbedTools"
mkdir -p "$hao_embed_tools"
for file in hao-embed hao_codesig.py hao_fat.py hao_root.py hao_macho.py stub_identity_gate.py; do
    [[ -f "$root/source/hao-runtime/tools/$file" ]] || {
        echo "Missing bundled Hao embed source: $root/source/hao-runtime/tools/$file" >&2
        exit 69
    }
    cp "$root/source/hao-runtime/tools/$file" "$hao_embed_tools/$file"
done
chmod 0755 "$hao_embed_tools/hao-embed"
# Check the exact embedder copy that will ship inside this app. This prevents
# a stale or incomplete installer payload from reaching AMFI's restricted-
# entitlement failure after the user has already modified Xcode.
/usr/bin/python3 "$root/source/hao-runtime/tests/tools/test_hao_embed_entitlements.py" \
    "$hao_embed_tools/hao-embed"
/usr/bin/python3 -I -B "$root/scripts/validate-hao-embed-tools.py" "$hao_embed_tools"
python_archive=${INSTALLER_PYTHON_ARCHIVE:-}
if [[ -n "$python_archive" ]]; then
    expected_python_sha=67787e702e1deee0e5b718668371b122ae3df669298890c47a5a1b03874b1607
    printf '%s  %s\n' "$expected_python_sha" "$python_archive" | /usr/bin/shasum -a 256 --check --status || {
        echo "The portable Intel Python archive does not match the pinned SHA-256." >&2
        exit 65
    }
    python_runtime="$resources/InstallerPayload/runtime"
    mkdir -p "$python_runtime"
    /usr/bin/tar -xzf "$python_archive" -C "$python_runtime"
    [[ -x "$python_runtime/python/bin/python3" ]] || { echo "Portable Python is missing its interpreter." >&2; exit 69; }
fi
nullmoth="$root/source/nullmoth"
if [[ -d "$nullmoth" ]]; then
    mkdir -p "$resources/InstallerPayload/upstream/nullmoth"
    ditto "$nullmoth" "$resources/InstallerPayload/upstream/nullmoth" \
        --norsrc --noextattr --noqtn
    find "$resources/InstallerPayload/upstream/nullmoth" -type d -name __pycache__ -prune -exec rm -rf {} +
    ditto "$root/source/nullmoth-liberator-beta12" \
        "$resources/InstallerPayload/upstream/nullmoth-liberator-beta12" \
        --norsrc --noextattr --noqtn
else
    echo "Bundled NullMoth source payload is missing: $nullmoth" >&2
    exit 69
fi
mkdir -p "$resources/InstallerPayload/src"
cp "$root/src/nullmoth-abi-compat.c" "$resources/InstallerPayload/src/nullmoth-abi-compat.c"
hao_source=${HAO_SOURCE_DIR:-"$root/source/hao-runtime"}
for file in nullmoth_exports.c nullmoth_exports.h; do
    [[ -f "$hao_source/src/$file" ]] || {
        echo "Build the patched Hao source first: missing $hao_source/src/$file" >&2
        exit 69
    }
    cp "$hao_source/src/$file" "$resources/InstallerPayload/src/$file"
done
cp "$root/scripts/nullmoth-provider-smoke.c" "$resources/InstallerPayload/scripts/"
cp "$root/scripts/pkg/postinstall" "$resources/InstallerPayload/scripts/pkg/postinstall"
# Compile the tiny native x86_64 launcher at release-build time. End users
# should not need Xcode command-line tools merely to install the launcher.
clang -arch x86_64 -mmacosx-version-min=26.0 -O2 -Wall -Wextra -Werror \
    -o "$resources/InstallerPayload/Launch" "$root/src/launcher.c"
chmod 0755 "$resources/InstallerPayload/Launch"
ditto "$root/releases" "$resources/InstallerPayload/releases"
cp "$release_manifest" "$resources/InstallerPayload/releases/prebuilt-tahoe.json"
ditto "$root/docs" "$resources/InstallerPayload/docs"
upstream_mcp="$root/third_party/local-workspace-mcp-upstream"
if [[ -d "$upstream_mcp" ]]; then
    /usr/bin/python3 - "$upstream_mcp" "$resources/InstallerPayload/upstream/Local-Workspace-MCP-Turbo" <<'PY'
import pathlib, shutil, sys
source, destination = map(pathlib.Path, sys.argv[1:])
excluded = {".git", "embedded/tunnel-client.exe", "embedded/app.ico", "rsrc_windows_amd64.syso", "config.json"}
for path in source.rglob("*"):
    rel = path.relative_to(source)
    rel_text = rel.as_posix()
    if any(part == ".git" for part in rel.parts) or rel_text in excluded or path.suffix.lower() in {".exe", ".syso"}:
        continue
    target = destination / rel
    if path.is_dir():
        target.mkdir(parents=True, exist_ok=True)
    elif path.is_file():
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(path, target)
PY
    command -v go >/dev/null 2>&1 || { echo "Go is required on the maintainer build machine to build the bundled local MCP sidecar." >&2; exit 69; }
    mcp_cache="$root/.work/go-build-cache"
    mkdir -p "$mcp_cache" "$resources/InstallerPayload/bin"
    (
        cd "$upstream_mcp"
        GOCACHE="$mcp_cache" GOPROXY=off GOOS=darwin GOARCH=amd64 \
            go build -trimpath -ldflags='-s -w' \
            -o "$resources/InstallerPayload/bin/local-workspace-mcp" .
    )
    chmod 0755 "$resources/InstallerPayload/bin/local-workspace-mcp"
fi
upstream_tunnel="$root/third_party/openai-tunnel-client"
if [[ -d "$upstream_tunnel" ]]; then
    /usr/bin/python3 - "$upstream_tunnel" "$resources/InstallerPayload/upstream/OpenAI-Tunnel-Client" <<'PY'
import pathlib, shutil, sys
source, destination = map(pathlib.Path, sys.argv[1:])
excluded_names = {".git", "node_modules", "vendor", "dist", "build", "coverage"}
excluded_suffixes = {".exe", ".dll", ".dylib", ".so", ".a", ".o", ".out", ".test", ".tgz", ".zip"}
for path in source.rglob("*"):
    rel = path.relative_to(source)
    if any(part in excluded_names for part in rel.parts):
        continue
    if path.is_file() and (path.suffix.lower() in excluded_suffixes or path.name.endswith(".syso")):
        continue
    target = destination / rel
    if path.is_dir():
        target.mkdir(parents=True, exist_ok=True)
    elif path.is_file():
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(path, target)
PY
    command -v go >/dev/null 2>&1 || { echo "Go is required on the maintainer build machine to build the bundled OpenAI tunnel client." >&2; exit 69; }
    tunnel_cache="$root/.work/go-tunnel-build-cache"
    tunnel_modules=${INSTALLER_GO_MODULE_CACHE:-"${GOMODCACHE:-$HOME/go/pkg/mod}"}
    tunnel_commit=$(awk '/^- Retrieved commit:/ {gsub(/`/, "", $4); print $4; exit}' "$upstream_tunnel/UPSTREAM.md")
    [[ "$tunnel_commit" =~ ^[0-9a-f]{40}$ ]] || { echo "Pinned OpenAI tunnel-client commit is missing from UPSTREAM.md." >&2; exit 65; }
    mkdir -p "$tunnel_cache" "$resources/InstallerPayload/bin"
    (
        cd "$upstream_tunnel"
        GOCACHE="$tunnel_cache" GOMODCACHE="$tunnel_modules" GOPROXY="${GOPROXY:-https://proxy.golang.org}" \
            GOOS=darwin GOARCH=amd64 go build -trimpath \
            -ldflags="-s -w -X github.com/openai/tunnel-client/pkg/version.GitSHA=$tunnel_commit" \
            -o "$resources/InstallerPayload/bin/openai-tunnel-client" ./cmd/client
    )
    chmod 0755 "$resources/InstallerPayload/bin/openai-tunnel-client"
fi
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
if [[ "$release_status" == "released" || "$release_status" == "alpha" ]]; then
    if [[ "$external_hao" != "YES" ]]; then
        cp "$archive" "$resources/InstallerPayload/prebuilt-hao.tar.gz"
    fi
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
cat > "$contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Intel-Hao-Xcode27-Installer</string>
<key>CFBundleIdentifier</key><string>$bundle_identifier</string>
<key>CFBundleName</key><string>Intel-Hao-Xcode27 Installer</string>
<key>CFBundleDisplayName</key><string>Intel-Hao-Xcode27 Installer</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>$app_version</string>
<key>CFBundleShortVersionString</key><string>$app_version</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleURLTypes</key><array><dict>
<key>CFBundleURLName</key><string>$bundle_identifier.mcp</string>
<key>CFBundleURLSchemes</key><array><string>intelhao</string></array>
</dict></array>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSArchitecturePriority</key><array><string>x86_64</string></array>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
printf 'APPL????' > "$contents/PkgInfo"
plutil -lint "$contents/Info.plist" >/dev/null
if [[ -n "$app_sign_identity" ]]; then
    case "$app_sign_identity" in
        "Developer ID Application:"*) ;;
        *) echo "APP_SIGN_IDENTITY must be an Apple Developer ID Application identity for direct distribution." >&2; exit 64 ;;
    esac
    security find-identity -v -p codesigning | grep -Fq "$app_sign_identity" || {
        echo "The requested Developer ID Application identity is not available in the keychain." >&2
        exit 69
    }
    payload="$resources/InstallerPayload"
    nullmoth_bundle="$payload/upstream/nullmoth"
    for binary in "$payload/Launch" "$payload/bin/local-workspace-mcp" "$payload/bin/openai-tunnel-client" \
        "$payload/browser-tools/hao-browser-worker" "$payload/browser-tools/libhao_browser_leaf.dylib" \
        "$payload/tools/xcodes" "$payload/tools/ipsw" "$nullmoth_bundle/bin/nm-arm-cpuid" \
        "$nullmoth_bundle"/llvm/bin/{llc,llvm-as,opt} "$nullmoth_bundle/llvm/lib/libLLVM.dylib" \
        "$nullmoth_bundle"/lib/arm2x86{,-g1037}/vendor/libc++.1.0.dylib; do
        [[ -f "$binary" ]] || continue
        codesign --force --options runtime --timestamp --sign "$app_sign_identity" "$binary"
        codesign --verify --strict "$binary"
    done
    # Upstream inputs were verified above. Record the signed copies' hashes
    # in the app before sealing its resources.
    /usr/bin/python3 - "$payload" <<'PY'
import hashlib, json, pathlib, sys

payload = pathlib.Path(sys.argv[1])
lock = payload / "releases/tools-lock.json"
tools = json.loads(lock.read_text())
for name in ("ipsw", "xcodes"):
    executable = payload / "tools" / name
    if executable.is_file():
        tools[name]["executable_sha256"] = hashlib.sha256(executable.read_bytes()).hexdigest()
lock.write_text(json.dumps(tools, indent=2) + "\n")

nullmoth = payload / "upstream/nullmoth"
checksums = nullmoth / "SHA256SUMS"
members = [line.split(maxsplit=1)[1] for line in checksums.read_text().splitlines() if line]
checksums.write_text("".join(
    f"{hashlib.sha256((nullmoth / name).read_bytes()).hexdigest()}  {name}\n"
    for name in members
))
PY
    if [[ -n "$python_archive" ]]; then
        export app_sign_identity
        /usr/bin/find "$python_runtime/python" -type f \( -name '*.dylib' -o -name '*.so' -o -path '*/bin/python3.12' \) -print0 |
            /usr/bin/xargs -0 -P 4 -n 1 /bin/bash -c '
                /usr/bin/codesign --force --options runtime --timestamp --sign "$app_sign_identity" "$1" &&
                /usr/bin/codesign --verify --strict "$1"
            ' sign-python
    fi
    codesign --force --options runtime --timestamp --sign "$app_sign_identity" "$app"
else
    codesign --force --sign - "$app"
fi
codesign --verify --strict "$app"
echo "$app"
