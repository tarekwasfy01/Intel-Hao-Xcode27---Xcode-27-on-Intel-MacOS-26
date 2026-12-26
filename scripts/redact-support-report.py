#!/usr/bin/env python3
"""Redact common personal and machine identifiers from a local support report."""
from __future__ import annotations

import re
import sys
from pathlib import Path


LABELS = re.compile(
    r"(?i)^(\s*(?:.*\b(?:serial(?:\s+number)?|seriennummer|"
    r"(?:hardware|platform|system|io\s*platform|domain)\s*uuid|"
    r"uid|provisioning\s+udid|udid|computer\s+name|computername|"
    r"host\s+name|hostname|user\s+name|username|benutzername|"
    r"account\s+name|apple\s*id|ssid|network\s+name|network\s+ssid|"
    r"wifi\s+name|wi-fi\s+name|router|boot\s+volume|volume\s+name|"
    r"home\s+directory|user\s+directory|benutzerverzeichnis)"
    r"(?:\s*\([^)]*\))?)\s*:\s*).*$"
)
SECRET = re.compile(
    r"(?i)(\b(?:password|passwd|token|access[_ -]?token|authorization|cookie|api[_ -]?key)\b"
    r"\s*[:=]\s*)(?:\"[^\"]*\"|'[^']*'|[^\s,;]+)"
)


def redact(text: str, home: str) -> str:
    if home:
        text = text.replace(home, "<HOME>")
    # Strip user components even when a report contains a path outside the
    # current account's home directory.
    text = re.sub(r"(?i)(?:file://)?/(?:Users|Benutzer)/[^/\s]+", "<USER-PATH>", text)
    lines = []
    for line in text.splitlines(keepends=True):
        lines.append(LABELS.sub(r"\1<REDACTED>", line.rstrip("\r\n")) + ("\n" if line.endswith("\n") else ""))
    text = "".join(lines)
    text = SECRET.sub(r"\1<REDACTED>", text)
    # A credential dump may put a value on the next indented line. Discard
    # that continuation block rather than trying to preserve its structure.
    text = re.sub(
        r"(?im)^(\s*(?:password|passwd|token|access[_ -]?token|authorization|cookie|api[_ -]?key)\s*[:=]\s*)\s*\n(?:[ \t]+.*\n?)+",
        r"\1<REDACTED>\n", text,
    )
    text = re.sub(r"\b(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}\b", "<MAC-REDACTED>", text)
    # Do not mistake firmware/build versions with five numeric components for
    # an IPv4 address (system_profiler prints both on adjacent lines).
    text = re.sub(r"(?<![\d.])(?:\d{1,3}\.){3}\d{1,3}(?![\d.])", "<IP-REDACTED>", text)
    text = re.sub(r"\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b", "<EMAIL-REDACTED>", text, flags=re.I)
    text = re.sub(r"([?&][A-Za-z0-9._~-]+=)[^&#\s]*", r"\1<REDACTED>", text)
    return text


def main() -> int:
    if len(sys.argv) != 4:
        print("usage: redact-support-report.py INPUT OUTPUT HOME", file=sys.stderr)
        return 2
    src, dst = map(Path, sys.argv[1:3])
    home = sys.argv[3]
    text = src.read_text(encoding="utf-8", errors="replace")
    dst.write_text(redact(text, str(home)), encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
