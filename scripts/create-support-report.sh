#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/installer-python.sh"

out=${1:?usage: create-support-report.sh OUTPUT_DIRECTORY}
mkdir -p "$out"
stamp=$(date -u '+%Y%m%dT%H%M%SZ')
raw="$out/.support-report-$stamp.raw.md"
report="$out/Intel-Hao-Xcode27-report-$stamp.md"
support="$HOME/Library/Application Support/Intel-Hao-Xcode27"
logs="$HOME/Library/Logs/Intel-Hao-Xcode27"

{
    echo '# Intel-Hao-Xcode27 Support Report'
    echo
    echo "Generated (UTC): $stamp"
    echo
    echo '> Review this report before submitting. Private identifiers and home-directory names are redacted locally.'
    echo
    echo '## Host summary'
    echo '```text'
    printf 'macOS: '; /usr/bin/sw_vers -productVersion 2>&1 || true
    printf 'Build: '; /usr/bin/sw_vers -buildVersion 2>&1 || true
    printf 'Architecture: '; /usr/bin/uname -m 2>&1 || true
    printf 'Model: '; /usr/sbin/sysctl -n hw.model 2>&1 || true
    printf 'CPU: '; /usr/sbin/sysctl -n machdep.cpu.brand_string 2>&1 || true
    printf 'Boot ROM / firmware: '; /usr/sbin/system_profiler SPHardwareDataType 2>/dev/null | /usr/bin/awk -F': ' '/Boot ROM Version|System Firmware Version/ {print $2; exit}' || true
    printf 'SIP: '; /usr/bin/csrutil status 2>&1 || true
    printf 'Developer directory: '; /usr/bin/xcode-select -p 2>&1 || true
    printf 'Xcode version: '; /usr/bin/xcodebuild -version 2>&1 || true
    printf 'Disk space: '; /bin/df -h "$HOME" | /usr/bin/tail -n 1 2>&1 || true
    echo '```'
    echo
    echo '## Hardware and display details'
    echo '```text'
    /usr/sbin/system_profiler SPSoftwareDataType SPHardwareDataType SPDisplaysDataType SPPCIDataType SPUSBDataType SPThunderboltDataType SPAirPortDataType 2>&1 || true
    echo '```'
    echo
    echo '## Loaded third-party kernel extensions'
    echo '```text'
    /usr/bin/kmutil showloaded 2>&1 || true
    echo '```'
    echo
    echo '## Installer state'
    echo '```text'
    if [[ -d "$support" ]]; then
        for f in "$support/install-state" "$support/aot-state" "$support/embedded-xcode-path"; do
            if [[ -f "$f" ]]; then echo "--- $(basename "$f") ---"; /bin/cat "$f"; fi
        done
    else
        echo 'No installer support directory found.'
    fi
    echo '```'
    echo
    echo '## Complete installer logs'
    if [[ -d "$logs" ]]; then
        while IFS= read -r -d '' f; do
            echo
            echo "### $(basename "$f")"
            echo '```text'
            /bin/cat "$f"
            echo '```'
        done < <(/usr/bin/find "$logs" -type f -name '*.log' -print0)
    else
        echo 'No installer logs found.'
    fi
} > "$raw"

# Redact common personal and machine identifiers without modifying the source logs.
installer_python - "$raw" "$report" "$HOME" <<'PY'
import re, sys
src, dst, home = sys.argv[1:]
text = open(src, encoding='utf-8', errors='replace').read()
text = text.replace(home, '<HOME>')
text = re.sub(r'(?i)(serial(?:\s+number)?\s*[:=]\s*)[^\s,]+', r'\1<REDACTED>', text)
text = re.sub(r'(?i)(hardware\s+uuid\s*[:=]\s*)[^\s,]+', r'\1<REDACTED>', text)
text = re.sub(r'(?im)^(computer name|host name)\s*:\s*.+$', r'\1: <REDACTED>', text)
text = re.sub(r'\b(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}\b', '<MAC-REDACTED>', text)
text = re.sub(r'\b(?:\d{1,3}\.){3}\d{1,3}\b', '<IP-REDACTED>', text)
text = re.sub(r'\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b', '<EMAIL-REDACTED>', text, flags=re.I)
text = re.sub(r'(?i)(password|token|authorization|cookie)(\s*[:=]\s*)[^\s]+', r'\1\2<REDACTED>', text)
text = re.sub(r'(?i)([?&](?:token|access_token|auth|key|password)=)[^&\s]+', r'\1<REDACTED>', text)
open(dst, 'w', encoding='utf-8').write(text)
PY
/bin/rm -f "$raw"
echo "$report"
