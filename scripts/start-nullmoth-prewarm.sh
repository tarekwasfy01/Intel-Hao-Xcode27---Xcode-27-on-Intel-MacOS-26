#!/bin/bash
set -euo pipefail

# Run the existing resumable provider scan after the installer releases its
# lock. Keep it independent of the GUI's output pipe and process lifetime.
root="$(cd "$(dirname "$0")/.." && pwd)"
work="${HOME:?}/Library/Application Support/Intel-Hao-Xcode27"
logs="$HOME/Library/Logs/Intel-Hao-Xcode27"
mkdir -p "$work" "$logs"
label=com.intelhaoxcode.nullmoth-prewarm
uid=$(/usr/bin/id -u)
agent="$work/$label.plist"
if /bin/launchctl print "gui/$uid/$label" >/dev/null 2>&1; then
    previous=$(/usr/libexec/PlistBuddy -c 'Print :ProgramArguments:2' "$agent" 2>/dev/null || true)
    if [[ "$previous" == "$root" ]]; then
        /bin/launchctl kickstart "gui/$uid/$label"
        echo "[NullMoth] Background prewarming is already registered or has resumed."
        exit 0
    fi
    /bin/launchctl bootout "gui/$uid/$label"
fi
/usr/bin/plutil -create xml1 "$agent"
/usr/libexec/PlistBuddy -c "Add :Label string $label" "$agent"
/usr/libexec/PlistBuddy -c 'Add :ProgramArguments array' "$agent"
/usr/libexec/PlistBuddy -c 'Add :ProgramArguments:0 string /bin/bash' "$agent"
/usr/libexec/PlistBuddy -c "Add :ProgramArguments:1 string $root/scripts/nullmoth-prewarm-once.sh" "$agent"
/usr/libexec/PlistBuddy -c "Add :ProgramArguments:2 string $root" "$agent"
/usr/libexec/PlistBuddy -c 'Add :RunAtLoad bool true' "$agent"
/usr/libexec/PlistBuddy -c "Add :StandardOutPath string $logs/nullmoth-prewarm.log" "$agent"
/usr/libexec/PlistBuddy -c "Add :StandardErrorPath string $logs/nullmoth-prewarm.log" "$agent"
/bin/launchctl bootstrap "gui/$uid" "$agent"
echo "[NullMoth] Background provider scan scheduled. Log: $logs/nullmoth-prewarm.log"
