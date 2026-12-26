#!/usr/bin/env python3
"""Compare public upstream HEADs with the reviewed snapshot. Never modifies sources."""
import concurrent.futures
import json
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
snapshot = json.loads((root / "docs/upstream-snapshot.json").read_text())

def check(project):
    try:
        result = subprocess.run(
            ["git", "ls-remote", project["url"] + ".git", "HEAD"],
            capture_output=True, text=True, timeout=30, check=True)
        head = result.stdout.split()[0]
        return project["name"], head, head == project["head"]
    except (OSError, subprocess.SubprocessError, IndexError):
        return project["name"], "unavailable", False

with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
    results = list(pool.map(check, snapshot["projects"]))
for name, head, matches in results:
    print(f"{'MATCH' if matches else 'REVIEW'} {name}: {head}")
sys.exit(0 if all(row[2] for row in results) else 1)
