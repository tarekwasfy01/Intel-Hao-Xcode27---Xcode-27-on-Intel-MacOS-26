#!/bin/bash
set -euo pipefail

# Xcode's DVTStructuredLayoutKit documents this preference in its own
# diagnostic message as the opt-in for structured-layout cycle detection.
# It is a user preference because Xcode runs in the installing user's session.
domain=com.apple.dt.Xcode
key=DVTEnableStructureLayoutCycleDetection

defaults write "$domain" "$key" -bool YES
value=$(defaults read "$domain" "$key")
[[ "$value" == "1" || "$value" == "YES" ]] || {
    echo "Could not enable Xcode structured-layout cycle detection (value: $value)." >&2
    exit 1
}
echo "Enabled Xcode structured-layout cycle detection for the current user."
