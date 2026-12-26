#!/bin/bash
set -euo pipefail
xcode=${1:?Xcode bundle required}
manifest=${2:?Hao manifest required}
source "$(dirname "$0")/installer-python.sh"
installer_python - "$xcode" "$manifest" <<'PY'
import json, pathlib, plistlib, sys
app, manifest = map(pathlib.Path, sys.argv[1:])
with (app / "Contents/Info.plist").open("rb") as f:
    info = plistlib.load(f)
if info.get("CFBundleIdentifier") != "com.apple.dt.Xcode":
    raise SystemExit(f"Refusing to modify {app}: not an Xcode bundle.")
if not (app / "Contents/MacOS/Xcode").is_file():
    raise SystemExit(f"Xcode executable missing: {app}")
print(f"[target] Xcode bundle selected: {app}")
PY
