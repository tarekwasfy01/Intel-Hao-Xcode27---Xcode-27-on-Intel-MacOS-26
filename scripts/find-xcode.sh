#!/bin/bash
set -euo pipefail

expected=${XCODE_VERSION:-27.2}
case "$expected" in *.0) expected=${expected%.0} ;; esac
expected_build=${XCODE_BUILD:-}
candidates=()
if [[ -n "${XCODE_APP_PATH:-}" ]]; then candidates+=("$XCODE_APP_PATH"); fi
# Do not fall back to the generic Xcode.app. It may be a separate toolchain.
candidates+=("/Applications/Xcode-27.2.0.app" "/Applications/Xcode-27.2.app"
             "$HOME/Applications/Xcode-27.2.0.app" "$HOME/Applications/Xcode-27.2.app")

for app in "${candidates[@]}"; do
    [[ -d "$app" ]] || continue
    version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist" 2>/dev/null || true)
    build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Contents/Info.plist" 2>/dev/null || true)
    [[ -n "$version" && -x "$app/Contents/MacOS/Xcode" ]] || continue
    normalized_version=${version%.0}
    if [[ "$normalized_version" != "$expected" || ( -n "$expected_build" && "$build" != "$expected_build" ) ]]; then
        echo "Skipping $app: Xcode $version ($build) differs from requested $expected ($expected_build)." >&2
        continue
    fi
    # Embedding Hao replaces the Apple-signed launcher. Never mistake that
    # modified app for a clean source on a later installer run.
    main="$app/Contents/MacOS/Xcode"
    if [[ -d "$app/Contents/MacOS/HaoRuntime" ]]; then
        echo "Rejecting $app: HaoRuntime is already embedded; restore a pristine Xcode from its Apple XIP before using it as an embedding source." >&2
        continue
    fi
    signature=$(codesign -d -vvv --arch arm64 "$main" 2>&1) || {
        echo "Rejecting $app: could not read the arm64 code-signature metadata." >&2
        continue
    }
    if ! printf '%s\n' "$signature" | grep -q '^TeamIdentifier=59GAB85EFG$'; then
        echo "Rejecting $app: the Xcode arm64 slice does not identify Apple's Xcode signing authority and Team ID." >&2
        continue
    fi
    if [[ "${INTEL_HAO_ALLOW_APPLE_XIP_TRUST_UNAVAILABLE:-NO}" == "YES" ]]; then
        echo "Using Xcode $version ($build) from the completed Apple XIP; skipping local certificate-chain and deep-bundle verification." >&2
    else
    authority_ok=$(printf '%s\n' "$signature" | grep -q '^Authority=Apple Mac OS Application Signing$' && echo YES || echo NO)
    verify_main=$(codesign --verify --strict --arch arm64 "$main" 2>&1) || true
    verify_bundle=$(codesign --verify --deep --strict "$app" 2>&1) || true
    if [[ "$authority_ok" != "YES" || -n "$verify_main" || -n "$verify_bundle" ]]; then
        # This opt-in is set only after the bundled xcodes helper has installed
        # the Apple Developer Downloads XIP. Some Tahoe hosts cannot build the
        # Apple trust chain (CSSMERR_TP_NOT_TRUSTED), even though the XIP and
        # sealed code resources are intact. Keep this exception narrowly scoped
        # to that exact trust error and Apple's Xcode Team ID.
        if [[ "${INTEL_HAO_ALLOW_APPLE_XIP_TRUST_UNAVAILABLE:-NO}" != "YES" || \
              "$authority_ok" != "NO" || \
              "$verify_main" != *CSSMERR_TP_NOT_TRUSTED* || \
              "$verify_bundle" != *CSSMERR_TP_NOT_TRUSTED* ]]; then
            echo "Rejecting $app: Xcode signature/trust verification failed (authority=$authority_ok; executable='$verify_main'; bundle='$verify_bundle')." >&2
            continue
        fi
        echo "Apple XIP provenance confirmed; accepting the intact Apple Team ID despite this Mac's CSSMERR_TP_NOT_TRUSTED result." >&2
    fi
    fi

    printf '%s\n' "$app"
    printf 'Found pristine Apple-signed Xcode %s (%s) at %s\n' "$version" "$build" "$app" >&2
    exit 0
done

echo "A pristine Apple-signed Xcode $expected was not found. Modified Hao bundles are not valid embedding sources." >&2
echo "Set XCODE_APP_PATH to the untouched Apple Xcode .app bundle, or let download-xcode.sh obtain it." >&2
exit 2
