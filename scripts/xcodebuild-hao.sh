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
export DEVELOPER_DIR=${DEVELOPER_DIR:-"$xcode/Contents/Developer"}
ignored_plugins=${DVT_PLUG_INS_TO_IGNORE:-}
enable_ios_plugin=${INTEL_HAO_ENABLE_IOS_PLUGIN:-NO}
for arg in "$@"; do
    case "$arg" in
        *platform=iOS*|*platform=iOS\ Simulator*|*iphoneos*|*iphonesimulator*)
            enable_ios_plugin=YES
            ;;
    esac
done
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
if [[ -z "${HAO_GUEST_ROOT:-}" && -f "$launcher/Contents/Resources/GuestRootPath.txt" ]]; then
    IFS= read -r HAO_GUEST_ROOT < "$launcher/Contents/Resources/GuestRootPath.txt"
    export HAO_GUEST_ROOT
fi
if [[ -z "${HAO_TEST_GUEST_LIBCXX:-}" && -f "$launcher/Contents/Resources/GuestLibcxxPath.txt" ]]; then
    IFS= read -r HAO_TEST_GUEST_LIBCXX < "$launcher/Contents/Resources/GuestLibcxxPath.txt"
    export HAO_TEST_GUEST_LIBCXX
fi
exec "$hao" --interp "$binary" "$@"
