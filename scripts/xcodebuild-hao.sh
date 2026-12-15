#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
xcode=${XCODE_APP_PATH:-/Applications/Xcode-27.2.0.app}
work=${INTEL_HAO_SUPPORT_DIR:-"${HOME:?HOME is not set}/Library/Application Support/Intel-Hao-Xcode27"}
hao=${HAO_BIN:-"$work/prebuilt-hao/bin/hao"}
if [[ -z "${HAO_BIN:-}" && ! -x "$hao" ]]; then
    for candidate in \
        "$root/.work/hao-runtime-xcode27/build/xcode27-tahoe/hao" \
        "$root/.work/hao-runtime-latest/build/hao"; do
        if [[ -x "$candidate" ]]; then
            hao=$candidate
            break
        fi
    done
fi
launcher=${HAO_LAUNCHER_APP_PATH:-'/Applications/Xcode 27 via Hao.app'}
binary="$xcode/Contents/Developer/usr/bin/xcodebuild"
[[ -x "$hao" ]] || { echo "Prebuilt Hao CLI is missing: $hao" >&2; exit 69; }
[[ -x "$binary" ]] || { echo "xcodebuild was not found: $binary" >&2; exit 69; }
embedded_runtime="$xcode/Contents/MacOS/HaoRuntime/libhao.dylib"
hao_dir=$(cd "$(dirname "$hao")" && pwd)
if [[ -f "$hao_dir/../lib/libhao.dylib" ]]; then
    hao_runtime=$(cd "$hao_dir/../lib" && pwd)/libhao.dylib
elif [[ -f "$hao_dir/libhao.dylib" ]]; then
    hao_runtime="$hao_dir/libhao.dylib"
else
    echo "Cannot locate the libhao.dylib paired with $hao; choose a complete Hao payload." >&2
    exit 69
fi
[[ -f "$embedded_runtime" && -f "$hao_runtime" ]] || {
    echo "The selected Xcode or Hao runtime library is missing." >&2
    exit 69
}
embedded_hash=$(/usr/bin/shasum -a 256 "$embedded_runtime" | /usr/bin/awk '{print $1}')
cli_hash=$(/usr/bin/shasum -a 256 "$hao_runtime" | /usr/bin/awk '{print $1}')
[[ "$embedded_hash" == "$cli_hash" ]] || {
    echo "Hao CLI/runtime mismatch; refusing to run xcodebuild with a different translator than Xcode embeds." >&2
    echo "Xcode runtime SHA-256: $embedded_hash" >&2
    echo "CLI runtime SHA-256:   $cli_hash ($hao_runtime)" >&2
    echo "Install or select a matching Hao payload before retrying." >&2
    exit 65
}
export DEVELOPER_DIR=${DEVELOPER_DIR:-"$xcode/Contents/Developer"}
# Hao consumes this policy input only in translated actool/ibtoold processes;
# avoid changing JavaScriptCore behavior in Xcode or unrelated tools.
export INTEL_HAO_JSC_USE_JIT=${INTEL_HAO_JSC_USE_JIT:-0}
ignored_plugins=${DVT_PLUG_INS_TO_IGNORE:-}
enable_ios_plugin=${INTEL_HAO_ENABLE_IOS_PLUGIN:-NO}
sdk_kind=""
has_destination=NO
has_build_action=NO
for arg in "$@"; do
    case "$arg" in
        -destination|-destination=*)
            has_destination=YES
            ;;
        -sdk)
            # The value is handled by the next argument below.
            ;;
        -sdk=iphoneos*|iphoneos*)
            sdk_kind=iphoneos
            enable_ios_plugin=YES
            ;;
        -sdk=iphonesimulator*|iphonesimulator*)
            sdk_kind=iphonesimulator
            enable_ios_plugin=YES
            ;;
        build|archive)
            has_build_action=YES
            ;;
        *platform=iOS*|*platform=iOS\ Simulator*)
            enable_ios_plugin=YES
            ;;
    esac
done
# SDK-only builds must not let Xcode pick an arbitrary device or simulator
# destination. A generic destination builds the requested SDK without booting
# a simulator; callers can still select a concrete device explicitly.
if [[ "$has_destination" != YES && "$has_build_action" == YES && -n "$sdk_kind" ]]; then
    case "$sdk_kind" in
        iphoneos) set -- "$@" -destination generic/platform=iOS ;;
        iphonesimulator) set -- "$@" -destination 'generic/platform=iOS Simulator' ;;
    esac
fi
if [[ "$has_build_action" == YES && "${INTEL_HAO_DISABLE_SWIFT_PLUGIN_SANDBOX:-NO}" == YES ]]; then
    # SwiftUI macro builds otherwise spawn swift-plugin-server through
    # sandbox-exec. On Intel/Hao, the translator's executable descriptor path
    # is not available in every CLI launch context. Keep this explicit opt-in:
    # disabling the plugin sandbox is only appropriate for trusted projects
    # and trusted compiler plugins/macros.
    set -- "$@" 'OTHER_SWIFT_FLAGS=$(inherited) -Xfrontend -disable-sandbox'
    echo "[Hao preflight] Swift compiler plugin sandbox disabled for this build by explicit opt-in." >&2
fi
# Explicit SDK module scanning (SwiftExplicitDependencyGeneratePcm) can stall
# indefinitely under Hao on Intel, even when the SDK cache is populated. The
# legacy Clang module path completed the real ChemSplash iOS build, including
# actool and storyboard compilation. Apply this compatibility setting to
# builds by default; allow projects/users to opt back in to explicit modules.
if [[ "$has_build_action" == YES ]]; then
    case "${SWIFT_ENABLE_EXPLICIT_MODULES:-}" in
        "")
            set -- "$@" SWIFT_ENABLE_EXPLICIT_MODULES=NO
            echo "[Hao preflight] Swift explicit SDK modules disabled for this build; set SWIFT_ENABLE_EXPLICIT_MODULES=YES to override." >&2
            ;;
    esac
fi
case ",$ignored_plugins," in
    *,com.apple.dt.IDEVisionSupportCore,*) ;;
    *)
        if [[ -n "$ignored_plugins" ]]; then
            ignored_plugins+=",com.apple.dt.IDEVisionSupportCore"
        else
            ignored_plugins='com.apple.dt.IDEVisionSupportCore'
        fi
        ;;
esac
if [[ "$enable_ios_plugin" != "YES" ]]; then
    case ",$ignored_plugins," in
        *,com.apple.dt.IDEiOSPlatformSupportCore,*) ;;
        *)
            if [[ -n "$ignored_plugins" ]]; then
                ignored_plugins+=",com.apple.dt.IDEiOSPlatformSupportCore"
            else
                ignored_plugins='com.apple.dt.IDEiOSPlatformSupportCore'
            fi
            ;;
    esac
else
    filtered_plugins=""
    IFS=',' read -r -a plugin_entries <<< "$ignored_plugins"
    for plugin in "${plugin_entries[@]}"; do
        [[ -z "$plugin" || "$plugin" == "com.apple.dt.IDEiOSPlatformSupportCore" ]] && continue
        if [[ -n "$filtered_plugins" ]]; then
            filtered_plugins+=",$plugin"
        else
            filtered_plugins=$plugin
        fi
    done
    ignored_plugins=$filtered_plugins
fi
export DVT_PLUG_INS_TO_IGNORE="$ignored_plugins"

# Xcode queries CoreSimulator during build setup, even for generic SDK
# destinations. On Intel, launchd cannot start an arm64e-only simdiskimaged.
# Surface that host condition before xcodebuild spends time retrying XPC; do
# not try to replace or launch a system service from this unprivileged wrapper.
if [[ "$(/usr/bin/uname -m 2>/dev/null || true)" == x86_64 ]]; then
    simulator_disk_image="/Library/Developer/PrivateFrameworks/CoreSimulator.framework/Resources/bin/simdiskimaged"
    if [[ -x "$simulator_disk_image" ]]; then
        simulator_binary_info=$(/usr/bin/file -b "$simulator_disk_image" 2>/dev/null || true)
        case "$simulator_binary_info" in
            *x86_64*) ;;
            *)
                simulator_job=$(/bin/launchctl print system/com.apple.CoreSimulator.simdiskimaged 2>/dev/null || true)
                if [[ "$simulator_job" == *"spawn failed"* || "$simulator_job" == *"spawn scheduled"* ]]; then
                    simulator_exit=$(printf '%s\n' "$simulator_job" | /usr/bin/grep -m1 'last exit code' || true)
                    echo "[Hao preflight] CoreSimulator host service is unavailable on this Intel Mac: simdiskimaged is '${simulator_binary_info:-unknown binary type}' (no x86_64); ${simulator_exit:-launchd reports a failed spawn}. Xcode may stall during destination discovery even for generic builds. Repair the host simulator frameworks, then retry." >&2
                fi
                ;;
        esac
    fi

    # A universal service can still be too old for this Xcode. The wrapper
    # guard and DVTCoreDeviceCore's linked version expose the expected host
    # framework versions without starting Xcode or changing system files.
    canonical_version() {
        local value=$1
        while [[ "$value" == *.0 ]]; do value=${value%.0}; done
        printf '%s' "$value"
    }
    host_private=/Library/Developer/PrivateFrameworks
    host_sim_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' \
        "$host_private/CoreSimulator.framework/Versions/A/Resources/Info.plist" 2>/dev/null || true)
    simctl_wrapper="$DEVELOPER_DIR/usr/bin/simctl"
    expected_sim_version=$(/usr/bin/sed -nE 's/^EXPECTED_VERSION="([^"]+)".*/\1/p' \
        "$simctl_wrapper" 2>/dev/null | /usr/bin/head -n 1)
    if [[ -n "$host_sim_version" && -n "$expected_sim_version" &&
          "$(canonical_version "$host_sim_version")" != "$(canonical_version "$expected_sim_version")" ]]; then
        echo "[Hao preflight] CoreSimulator host version $host_sim_version does not match Xcode's expected $expected_sim_version; Xcode may disable simulator discovery or stall during build initialization." >&2
    fi

    coredevice_client="$xcode/Contents/SharedFrameworks/DVTCoreDeviceCore.framework/Versions/A/DVTCoreDeviceCore"
    if [[ -f "$coredevice_client" ]]; then
        # This is diagnostic only: `otool` can print usable load commands and
        # still return non-zero for a partially understood Mach-O. Capture it
        # before parsing so `pipefail` cannot discard the version string.
        macho_inspector="$xcode/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/llvm-otool"
        if [[ ! -x "$macho_inspector" ]]; then macho_inspector=/usr/bin/otool; fi
        coredevice_load_commands=$("$macho_inspector" -L "$coredevice_client" 2>/dev/null || true)
        expected_coredevice_version=$(printf '%s\n' "$coredevice_load_commands" |
            /usr/bin/sed -nE '/CoreDevice\.framework/{s/.*current version ([0-9.]+)\).*/\1/p;}')
        host_coredevice_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' \
            "$host_private/CoreDevice.framework/Versions/A/Resources/Info.plist" 2>/dev/null || true)
        if [[ -n "$host_coredevice_version" && -n "$expected_coredevice_version" &&
              "$(canonical_version "$host_coredevice_version")" != "$(canonical_version "$expected_coredevice_version")" ]]; then
            echo "[Hao preflight] CoreDevice host version $host_coredevice_version does not match Xcode's linked $expected_coredevice_version; translated Xcode services may report unresolved CoreDevice imports." >&2
        fi
    fi
fi

if [[ -z "${HAO_GUEST_ROOT:-}" && -f "$launcher/Contents/Resources/GuestRootPath.txt" ]]; then
    IFS= read -r HAO_GUEST_ROOT < "$launcher/Contents/Resources/GuestRootPath.txt"
    export HAO_GUEST_ROOT
fi
if [[ -z "${HAO_TEST_GUEST_LIBCXX:-}" && -f "$launcher/Contents/Resources/GuestLibcxxPath.txt" ]]; then
    IFS= read -r HAO_TEST_GUEST_LIBCXX < "$launcher/Contents/Resources/GuestLibcxxPath.txt"
    export HAO_TEST_GUEST_LIBCXX
fi
exec "$hao" --interp "$binary" "$@"
