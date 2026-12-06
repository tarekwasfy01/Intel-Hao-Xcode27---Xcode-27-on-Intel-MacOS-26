#!/usr/bin/env python3
"""Store reviewed diagnostic issue bodies and rebuild public, aggregate matrices."""
import json
import pathlib
import re
import sys
import urllib.request
import os

root = pathlib.Path(__file__).resolve().parents[1]
event_path = pathlib.Path(sys.argv[1])
event = json.loads(event_path.read_text(encoding="utf-8"))
issue = event.get("issue", {})
title = issue.get("title", "")
body = issue.get("body") or ""

def set_stored(value):
    output_path = os.environ.get("GITHUB_OUTPUT")
    if output_path:
        with open(output_path, "a", encoding="utf-8") as output:
            output.write(f"stored={value}\n")

if not title.startswith("[Xcode Report]"):
    print("Not an Xcode diagnostic report; no files changed.")
    set_stored("false")
    sys.exit(0)
report_text = body
part_pattern = re.compile(r"(?m)^<!-- INTEL_HAO_REPORT_PART:(\d+)/(\d+) -->\s*$")
first_part = part_pattern.search(body)
if first_part:
    total = int(first_part.group(2))
    def content_after_marker(text, match):
        content = text[:match.start()] + text[match.end():]
        return content.removeprefix("\r\n").removeprefix("\n")

    parts = {int(first_part.group(1)): content_after_marker(body, first_part)}
    token = os.environ.get("GITHUB_TOKEN")
    repository = os.environ.get("GITHUB_REPOSITORY", "tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26")
    if token:
        page = 1
        while True:
            url = f"https://api.github.com/repos/{repository}/issues/{int(issue.get('number', 0))}/comments?per_page=100&page={page}"
            request = urllib.request.Request(url, headers={
                "Accept": "application/vnd.github+json",
                "Authorization": f"Bearer {token}",
                "User-Agent": "Intel-Hao-Xcode27-report-processor",
            })
            with urllib.request.urlopen(request, timeout=30) as response:
                comments = json.loads(response.read().decode("utf-8"))
                has_next = 'rel="next"' in response.headers.get("Link", "")
            for comment in comments:
                comment_body = comment.get("body") or ""
                match = part_pattern.search(comment_body)
                if match and int(match.group(2)) == total:
                    parts[int(match.group(1))] = content_after_marker(comment_body, match)
            if not has_next:
                break
            page += 1
    missing = [number for number in range(1, total + 1) if number not in parts]
    if missing:
        print(f"Waiting for report comment parts: {missing}; no partial report stored.")
        set_stored("false")
        sys.exit(0)
    report_text = "".join(parts[number] for number in range(1, total + 1))
if "# Intel-Hao-Xcode27 Support Report" not in report_text:
    print("The issue body does not contain a complete inline Xcode report; no files changed.")
    set_stored("false")
    sys.exit(0)

incoming = root / "reports" / "incoming"
incoming.mkdir(parents=True, exist_ok=True)
issue_number = int(issue.get("number", 0))
target = incoming / f"issue-{issue_number}.md"
target.write_text(report_text.rstrip() + "\n", encoding="utf-8")

reports = sorted(incoming.glob("issue-*.md"))
phase_counts: dict[str, int] = {}
environment: dict[str, set[str]] = {"macOS": set(), "Build": set(), "Architecture": set(), "Model": set()}
rows = []
for path in reports:
    text = path.read_text(encoding="utf-8", errors="replace")
    phases = re.findall(r"(?m)^\[error\]\s+phase=([A-Za-z0-9_.-]+)", text)
    for phase in set(phases):
        phase_counts[phase] = phase_counts.get(phase, 0) + 1
    for key, pattern in {
        "macOS": r"(?m)^macOS:\s*(.+)$",
        "Build": r"(?m)^Build:\s*(.+)$",
        "Architecture": r"(?m)^Architecture:\s*(.+)$",
        "Model": r"(?m)^Model:\s*(.+)$",
    }.items():
        match = re.search(pattern, text)
        if match:
            value = match.group(1).strip()
            if value and len(value) < 120:
                value = re.sub(r"[`|<>\r\n]", "", value)
                environment[key].add(value)
    number_match = re.search(r"issue-(\d+)(?:-|\.md)", path.name)
    link = f"[#{number_match.group(1)}](https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/issues/{number_match.group(1)})" if number_match else path.name
    rows.append((path.name, link, bool(phases)))

error_lines = ["# Diagnostic Error Matrix", "", "Generated from submitted public support reports. Counts are reports containing the phase, not confirmed unique defects.", "", f"Reports indexed: {len(reports)}", "", "| Installer phase | Reports |", "|---|---:|"]
if phase_counts:
    error_lines.extend(f"| `{name}` | {count} |" for name, count in sorted(phase_counts.items(), key=lambda item: (-item[1], item[0])))
else:
    error_lines.append("| No installer phase errors reported | 0 |")
error_lines += ["", "## Submitted reports", "", "| Report file | Contains phase error |", "|---|---|"]
error_lines.extend(f"| [{name}]({link}) | {'Yes' if failed else 'No'} |" for name, link, failed in rows)
(root / "reports" / "ERROR-MATRIX.md").write_text("\n".join(error_lines) + "\n", encoding="utf-8")

info_lines = ["# Diagnostic Information Matrix", "", "Aggregated environment values from user-submitted reports. Values may be incomplete or redacted.", "", f"Reports indexed: {len(reports)}"]
for key, values in environment.items():
    info_lines += ["", f"## {key}", ""]
    info_lines.extend(f"- `{value}`" for value in sorted(values))
    if not values:
        info_lines.append("- No value recorded")
(root / "reports" / "INFO-MATRIX.md").write_text("\n".join(info_lines) + "\n", encoding="utf-8")
set_stored("true")
print(f"Stored {target.relative_to(root)}; indexed {len(reports)} reports.")
