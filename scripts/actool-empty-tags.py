#!/usr/bin/env python3
"""Emit an empty tag combination plist only for catalogs without tag metadata."""
import json
import pathlib
import plistlib
import sys


def has_tags(value):
    if isinstance(value, dict):
        return any("tag" in key.lower() or has_tags(item) for key, item in value.items())
    if isinstance(value, list):
        return any(has_tags(item) for item in value)
    return False


catalog = pathlib.Path(sys.argv[1])
try:
    manifests = list(catalog.rglob("Contents.json"))
    if not catalog.is_dir() or not manifests:
        sys.exit(1)
    for manifest in manifests:
        if has_tags(json.loads(manifest.read_text())):
            sys.exit(1)
except (OSError, ValueError, TypeError):
    sys.exit(1)
plistlib.dump({"com.apple.actool.asset-tag-combinations": []}, sys.stdout.buffer)
