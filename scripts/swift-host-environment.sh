#!/bin/bash
# Select an optional native host toolchain for SwiftPM manifest evaluation.
# This never changes the selected Xcode SDK or installs another toolchain.
hao_configure_swift_host() {
    local guest="$1" native candidate compiler package
    [[ "${INTEL_HAO_NATIVE_MANIFEST:-YES}" == YES ]] || return 1
    [[ -z "${SWIFT_EXEC_MANIFEST:-}" ]] || return 0
    for candidate in "${INTEL_HAO_NATIVE_DEVELOPER_DIR:-}" \
        /Applications/Xcode.app/Contents/Developer /Library/Developer/CommandLineTools; do
        [[ -n "$candidate" && -d "$candidate" && "$candidate" != "$guest" ]] || continue
        native="$candidate"
        [[ ! -e "$native/../MacOS/HaoRuntime" ]] || continue
        compiler="$native/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc"
        package="$native/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift-package"
        if [[ ! -x "$compiler" ]]; then
            compiler="$native/usr/bin/swiftc"
            package="$native/usr/bin/swift-package"
        fi
        [[ -x "$compiler" && -x "$package" ]] || continue
        DEVELOPER_DIR="$native" /usr/bin/lipo "$compiler" -verify_arch x86_64 >/dev/null 2>&1 || continue
        DEVELOPER_DIR="$native" /usr/bin/lipo "$package" -verify_arch x86_64 >/dev/null 2>&1 || continue
        [[ -d "$native/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk" ||
           -d "$native/SDKs/MacOSX.sdk" ]] || continue
        export INTEL_HAO_MANIFEST_DEVELOPER_DIR="$native"
        export INTEL_HAO_GUEST_DEVELOPER_DIR="$guest"
        export SWIFT_EXEC_MANIFEST="$root/scripts/swift-manifest-host.sh"
        echo "[Hao SwiftPM] Native host manifest compiler: $compiler" >&2
        return 0
    done
    echo "[Hao SwiftPM] No native host compiler found; manifest compatibility fallback unavailable." >&2
    return 1
}
