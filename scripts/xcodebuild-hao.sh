#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
source "$root/scripts/installer-python.sh"
# A local Xcode 26 is optional. Its tools stay in their own bundle and use
# their matching frameworks. No Apple binaries are copied into the installer.
asset_backend=${INTEL_HAO_ASSET_BACKEND:-hao}
case "$asset_backend" in auto|xcode26|hao) ;; *) echo "Invalid INTEL_HAO_ASSET_BACKEND." >&2; exit 64 ;; esac
native_dev=${HAO_NATIVE_XCODE_DEVELOPER_DIR:-${HAO_NATIVE_ASSET_DEVELOPER_DIR:-${INTEL_HAO_NATIVE_IB_DEVELOPER_DIR:-}}}
if [[ "$asset_backend" != hao && -z "$native_dev" ]]; then
    if native_dev=$(/bin/bash "$root/scripts/find-native-xcode26.sh"); then
        export INTEL_HAO_NATIVE_IB_DEVELOPER_DIR="$native_dev"
    elif [[ "$asset_backend" == xcode26 ]]; then
        native_dev=$(INTEL_HAO_XCODE26_DOWNLOAD="${INTEL_HAO_XCODE26_DOWNLOAD:-YES}" \
            /bin/bash "$root/scripts/ensure-native-xcode26-tools.sh") || {
            echo "Could not prepare an Intel-capable Xcode 26 asset-tool fallback." >&2
            exit 69
        }
        export INTEL_HAO_NATIVE_IB_DEVELOPER_DIR="$native_dev"
    fi
fi
if [[ "$asset_backend" == hao ]]; then
    unset INTEL_HAO_NATIVE_IB_DEVELOPER_DIR HAO_NATIVE_XCODE_DEVELOPER_DIR HAO_NATIVE_ASSET_DEVELOPER_DIR
else
    if [[ -n "$native_dev" ]]; then
        export HAO_NATIVE_XCODE_DEVELOPER_DIR="$native_dev"
        export INTEL_HAO_NATIVE_IB_DEVELOPER_DIR="$native_dev"
    fi
fi
xcode=${XCODE_APP_PATH:-/Applications/Xcode-27.2.0.app}
if [[ "${INTEL_HAO_COREDEVICE_OVERLAY:-YES}" == YES && -z "${HAO_GUEST_FRAMEWORK_ROOT:-}" &&
      -f "$root/scripts/prepare-coredevice-client-overlay.sh" ]]; then
    if framework_overlay=$(/bin/bash "$root/scripts/prepare-coredevice-client-overlay.sh" "$xcode" --locate 2>/dev/null); then
        export HAO_GUEST_FRAMEWORK_ROOT="$framework_overlay"
        echo "[Hao CoreDevice] Using local client overlay: $framework_overlay" >&2
    fi
fi
work=${INTEL_HAO_SUPPORT_DIR:-"${HOME:?HOME is not set}/Library/Application Support/Intel-Hao-Xcode27"}
embedded_runtime="$xcode/Contents/MacOS/HaoRuntime/libhao.dylib"
hao=${HAO_BIN:-"$work/prebuilt-hao/bin/hao"}
if [[ -z "${HAO_BIN:-}" ]] && { [[ ! -x "$hao" ]] || ! /usr/bin/cmp -s "$embedded_runtime" "$(dirname "$hao")/libhao.dylib"; }; then
    for candidate in \
        "$work"/hao-payloads/*/bin/hao \
        "$root/.work/hao-runtime-xcode27/build/xcode27-tahoe/hao" \
        "$root/.work/hao-runtime-latest/build/hao"; do
        if [[ -x "$candidate" ]] && /usr/bin/cmp -s "$embedded_runtime" "$(dirname "$candidate")/libhao.dylib"; then
            hao=$candidate
            break
        fi
    done
fi
launcher=${HAO_LAUNCHER_APP_PATH:-'/Applications/Xcode 27 via Hao.app'}
binary="$xcode/Contents/Developer/usr/bin/xcodebuild"
[[ -x "$hao" ]] || { echo "Prebuilt Hao CLI is missing: $hao" >&2; exit 69; }
[[ -x "$binary" ]] || { echo "xcodebuild was not found: $binary" >&2; exit 69; }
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
# SwiftPM evaluates executable manifests on the physical host. Where available,
# use a native Intel compiler for that step while keeping the Xcode 27 SDK.
source "$root/scripts/swift-host-environment.sh"
hao_configure_swift_host "$xcode/Contents/Developer" || true
# Hao consumes this policy input only in translated actool/ibtoold processes;
# avoid changing JavaScriptCore behavior in Xcode or unrelated tools.
export INTEL_HAO_JSC_USE_JIT=${INTEL_HAO_JSC_USE_JIT:-0}
if [[ -z "${HAO_GUEST_ROOT:-}" && -f "$launcher/Contents/Resources/GuestRootPath.txt" ]]; then
    IFS= read -r HAO_GUEST_ROOT < "$launcher/Contents/Resources/GuestRootPath.txt"
    export HAO_GUEST_ROOT
fi
if [[ -n "${HAO_GUEST_ROOT:-}" ]]; then
    guest_cache_found=NO
    for relative_cache in \
        System/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e \
        System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e \
        System/Library/dyld/dyld_shared_cache_arm64e \
        Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e \
        Volumes/Preboot/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e \
        Library/dyld/dyld_shared_cache_arm64e; do
        if [[ -r "$HAO_GUEST_ROOT/$relative_cache" ]]; then guest_cache_found=YES; break; fi
    done
    if [[ "$guest_cache_found" != YES ]]; then
        echo "[Hao preflight] HAO_GUEST_ROOT does not contain an arm64e shared cache: $HAO_GUEST_ROOT" >&2
        echo "Select the extracted Apple guest volume root, not the directory containing test tools." >&2
        exit 65
    fi
fi
tool_wrappers=""
cleanup_tool_wrappers() {
    if [[ -n "$tool_wrappers" && -d "$tool_wrappers" ]]; then /bin/rm -rf -- "$tool_wrappers"; fi
}
trap cleanup_tool_wrappers EXIT
create_tool_wrapper() {
    local tool_name="" setting key value tool_dir
    local -a settings=()
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --tool) tool_name="$2"; shift 2 ;;
            --setting) settings+=("$2"); shift 2 ;;
            *) return 64 ;;
        esac
    done
    [[ "$tool_name" == actool || "$tool_name" == ibtool ]] || return 64
    tool_dir=$(mktemp -d "$tool_wrappers/$tool_name.XXXXXX")
    {
        printf '#!/bin/bash\nset -eu\n'
        for setting in "${settings[@]}"; do
            key=${setting%%=*}
            value=${setting#*=}
            case "$key" in
                HAO_NATIVE_XCODE_DEVELOPER_DIR|HAO_NATIVE_ASSET_DEVELOPER_DIR|INTEL_HAO_ACTOOL|INTEL_HAO_ASSET_VERSION_CACHE|HAO_GUEST_ROOT|INTEL_HAO_JSC_USE_JIT|INTEL_HAO_NATIVE_IB_DEVELOPER_DIR|INTEL_HAO_TRANSLATED_IBTOOL|INTEL_HAO_TRANSLATED_IB_RUNTIME|INTEL_HAO_NATIVE_ACTOOL|INTEL_HAO_NATIVE_ASSET_COMPILE|INTEL_HAO_IB_PREFER_TRANSLATED|INTEL_HAO_IB_CACHE|INTEL_HAO_NULLMOTH_EXECUTABLES|INTEL_HAO_XCODE26_FRAMEWORK_PATH) ;;
                *) return 64 ;;
            esac
            printf 'export %s=%q\n' "$key" "$value"
        done
        printf 'exec %q "$@"\n' "$root/scripts/$tool_name"
    } > "$tool_dir/$tool_name"
    chmod 700 "$tool_dir/$tool_name"
    printf '%s\n' "$tool_dir/$tool_name"
}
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
# If the Xcode 27 iOS platform plugin cannot initialize its CoreSimulator or
# CoreDevice client against the installed host services, a generic device-SDK
# build can be attempted without the iOS platform plugin. This is opt-in: the
# plugin also supplies device and signing integrations, so physical-device
# deployment must keep the normal plugin path.
case "${INTEL_HAO_IGNORE_IOS_PLATFORM_PLUGIN:-NO}" in
    YES)
        enable_ios_plugin=NO
        echo "[Hao preflight] Ignoring the iOS platform plugin by request; building SDK targets only." >&2
        ;;
    NO) ;;
    *) echo "INTEL_HAO_IGNORE_IOS_PLATFORM_PLUGIN must be YES or NO." >&2; exit 64 ;;
esac
if [[ "$has_build_action" == YES ]]; then
    tool_wrappers=$(mktemp -d "${TMPDIR:-/tmp}/intel-hao-tools.XXXXXX")
fi
if [[ "$has_build_action" == YES ]]; then
    INTEL_HAO_ASSET_VERSION_CACHE=${INTEL_HAO_ASSET_VERSION_CACHE:-"$tool_wrappers/asset-cache"}
    for arg in "$@"; do
        [[ "$arg" != ASSETCATALOG_EXEC=* ]] || { echo "Conflicting ASSETCATALOG_EXEC" >&2; exit 64; }
    done
    export INTEL_HAO_ASSET_VERSION_CACHE
    export INTEL_HAO_ACTOOL="$xcode/Contents/Developer/usr/bin/actool"
    native_actool=""
    if [[ -x "${INTEL_HAO_NATIVE_IB_DEVELOPER_DIR:-/nonexistent}/usr/bin/actool" ]]; then
        native_actool="$INTEL_HAO_NATIVE_IB_DEVELOPER_DIR/usr/bin/actool"
    fi
    native_framework_path="${INTEL_HAO_XCODE26_FRAMEWORK_PATH:-}"
    if [[ -n "$native_dev" && -z "$native_framework_path" ]]; then
        native_framework_path=$("$root/scripts/prepare-xcode26-private-framework-overlay.sh" "$native_dev")
        export INTEL_HAO_XCODE26_FRAMEWORK_PATH="$native_framework_path"
    fi
    asset_wrapper=$(create_tool_wrapper --tool actool \
        --setting "INTEL_HAO_NULLMOTH_EXECUTABLES=${INTEL_HAO_NULLMOTH_EXECUTABLES:-NO}" \
        --setting "INTEL_HAO_ACTOOL=$INTEL_HAO_ACTOOL" \
        --setting "INTEL_HAO_ASSET_VERSION_CACHE=$INTEL_HAO_ASSET_VERSION_CACHE" \
        --setting "HAO_GUEST_ROOT=${HAO_GUEST_ROOT:-}" \
        --setting "INTEL_HAO_JSC_USE_JIT=$INTEL_HAO_JSC_USE_JIT" \
        --setting "INTEL_HAO_NATIVE_ACTOOL=$native_actool" \
        --setting "INTEL_HAO_XCODE26_FRAMEWORK_PATH=$native_framework_path" \
        --setting "INTEL_HAO_NATIVE_ASSET_COMPILE=${INTEL_HAO_NATIVE_ASSET_COMPILE:-$([[ "$asset_backend" == xcode26 ]] && echo YES || echo NO)}")
    set -- "$@" "ASSETCATALOG_EXEC=$asset_wrapper" \
        "INTEL_HAO_ACTOOL=$INTEL_HAO_ACTOOL" \
        "INTEL_HAO_ASSET_VERSION_CACHE=$INTEL_HAO_ASSET_VERSION_CACHE"
fi
if [[ "$has_build_action" == YES && -n "${INTEL_HAO_NATIVE_IB_DEVELOPER_DIR:-}" ]]; then
    ib_developer_dir=${INTEL_HAO_NATIVE_IB_DEVELOPER_DIR:-}
    native_ibtool="$ib_developer_dir/usr/bin/ibtool"
    if [[ -n "$ib_developer_dir" && ( "$ib_developer_dir" != /* || ! -x "$native_ibtool" ) ]]; then
        echo "[Hao preflight] Set INTEL_HAO_NATIVE_IB_DEVELOPER_DIR to an absolute Developer directory containing ibtool." >&2
        exit 69
    fi
    for arg in "$@"; do
        if [[ "$arg" == IBC_EXEC=* ]]; then
            echo "[Hao preflight] Specify either IBC_EXEC or INTEL_HAO_NATIVE_IB_DEVELOPER_DIR." >&2
            exit 64
        fi
    done
    export INTEL_HAO_NATIVE_IB_DEVELOPER_DIR="$ib_developer_dir"
    export INTEL_HAO_TRANSLATED_IBTOOL="$xcode/Contents/Developer/usr/bin/ibtool"
    export INTEL_HAO_TRANSLATED_IB_RUNTIME="$embedded_runtime"
    ib_wrapper=$(create_tool_wrapper --tool ibtool \
        --setting "INTEL_HAO_NULLMOTH_EXECUTABLES=${INTEL_HAO_NULLMOTH_EXECUTABLES:-NO}" \
        --setting "INTEL_HAO_NATIVE_IB_DEVELOPER_DIR=$ib_developer_dir" \
        --setting "INTEL_HAO_XCODE26_FRAMEWORK_PATH=$native_framework_path" \
        --setting "INTEL_HAO_IB_PREFER_TRANSLATED=${INTEL_HAO_IB_PREFER_TRANSLATED:-YES}" \
        --setting "INTEL_HAO_IB_CACHE=${INTEL_HAO_ASSET_VERSION_CACHE:-$tool_wrappers}/ib-probe" \
        --setting "INTEL_HAO_TRANSLATED_IBTOOL=$INTEL_HAO_TRANSLATED_IBTOOL" \
        --setting "INTEL_HAO_TRANSLATED_IB_RUNTIME=$INTEL_HAO_TRANSLATED_IB_RUNTIME" \
        --setting "HAO_GUEST_ROOT=${HAO_GUEST_ROOT:-}" \
        --setting "INTEL_HAO_JSC_USE_JIT=$INTEL_HAO_JSC_USE_JIT")
    set -- "$@" "IBC_EXEC=$ib_wrapper"
    echo "[Hao preflight] Interface Builder will probe Hao and fall back to $native_ibtool if needed." >&2
fi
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
        if [[ -n "${HAO_GUEST_FRAMEWORK_ROOT:-}" ]]; then
            overlay_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' \
                "$HAO_GUEST_FRAMEWORK_ROOT$host_private/CoreDevice.framework/Versions/A/Resources/Info.plist" 2>/dev/null || true)
            if [[ -n "$overlay_version" && -n "$expected_coredevice_version" &&
                  "$(canonical_version "$overlay_version")" == "$(canonical_version "$expected_coredevice_version")" ]]; then
                echo "[Hao preflight] CoreDevice client overlay $overlay_version matches Xcode; host service remains $host_coredevice_version." >&2
                host_coredevice_version=""
            fi
        fi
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
if [[ "$has_build_action" == YES && "${INTEL_HAO_BUILD_RECOVERY:-YES}" == YES && -f "$root/scripts/recover-xcodebuild.py" ]]; then
    export INTEL_HAO_REPAIR_XCODE="$xcode"
    export INTEL_HAO_REPAIR_PAYLOAD="$(cd "$hao_dir/.." && pwd)"
    if [[ -f "$root/HaoEmbedTools/hao-embed" ]]; then
        export INTEL_HAO_REPAIR_EMBED="$root/HaoEmbedTools/hao-embed"
    else
        export INTEL_HAO_REPAIR_EMBED="$root/source/hao-runtime/tools/hao-embed"
    fi
    export INTEL_HAO_REPAIR_HELPER="$root/scripts/repair-xcode-tool-architecture.py"
    export INTEL_HAO_REPAIR_LAUNCH="$root/scripts/launch-xcode.sh"
    "$installer_python_bin" -B "$root/scripts/recover-xcodebuild.py" "$hao" --interp "$binary" "$@"
    exit $?
fi
"$hao" --interp "$binary" "$@"
