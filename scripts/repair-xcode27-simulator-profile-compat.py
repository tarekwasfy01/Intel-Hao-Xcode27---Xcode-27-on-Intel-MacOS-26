#!/usr/bin/env python3
"""Back up, add legacy screen fields to Xcode 27 simulator profiles, or restore.

CoreSimulator 1051.54 reads screen dimensions from profile.plist. Xcode 27
stores the same values in capabilities.plist. This compatibility step copies
only values present in each profile; it does not depend on Xcode 26 payloads.
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import pathlib
import plistlib
import re
import shutil
import stat
import subprocess
import sys
import tempfile

DEFAULT_ROOT = pathlib.Path("/Library/Developer/CoreSimulator/Profiles/DeviceTypes")
HOST_FRAMEWORK_INFO = pathlib.Path(
    "/Library/Developer/PrivateFrameworks/CoreSimulator.framework/Versions/A/Resources/Info.plist"
)
ACTIVE_PROCESSES = ("Xcode", "CoreSimulatorService", "simdiskimaged", "Simulator", "simctl")


def profile_policy(version: object) -> str:
    """Only apply the legacy schema conversion to the host it was tested on."""
    if not isinstance(version, str) or not re.fullmatch(r"\d+(?:\.\d+)*", version):
        fail(f"Cannot identify the CoreSimulator framework version: {version!r}.", 65)
    parts = tuple(int(part) for part in version.split("."))
    if parts[:2] == (1051, 54):
        return "legacy"
    if parts[:2] >= (1174, 21):
        return "native"
    fail(f"Unsupported CoreSimulator version {version!r}; no profile changes were made.", 65)


def fail(message: str, code: int = 1) -> "NoReturn":
    print(message, file=sys.stderr)
    raise SystemExit(code)


def ensure_quiescent() -> None:
    for name in ACTIVE_PROCESSES:
        result = subprocess.run(["/usr/bin/killall", "-0", name], capture_output=True)
        if result.returncode == 0:
            fail(f"{name} is running; close Xcode and simulator services before changing profiles.", 75)
        if result.returncode != 1:
            fail(f"Could not confirm {name} is stopped (killall status {result.returncode}).", 75)


def load_plist(path: pathlib.Path) -> dict:
    try:
        with path.open("rb") as stream:
            value = plistlib.load(stream)
    except Exception as exc:
        fail(f"Cannot read plist {path}: {exc}", 65)
    if not isinstance(value, dict):
        fail(f"Expected a dictionary plist: {path}", 65)
    return value


def profile_candidates(root: pathlib.Path):
    yield from sorted(root.glob("*.simdevicetype/Contents/Resources/profile.plist"))


def additions(profile: pathlib.Path) -> dict:
    current = profile.with_name("capabilities.plist")
    if not current.is_file():
        return {}
    profile_data = load_plist(profile)
    current_data = load_plist(current)
    capabilities = current_data.get("capabilities", {})
    if not isinstance(capabilities, dict):
        return {}
    # Xcode 27 profiles commonly store ScreenDimensionsCapability values as
    # numeric strings (for example "1920"), while older profiles use a
    # capabilities.displays record with numeric values. Merge both sources
    # field by field so an incomplete ScreenDimensionsCapability dictionary
    # does not mask valid display data.
    screen = capabilities.get("ScreenDimensionsCapability", {})
    if not isinstance(screen, dict):
        screen = {}
    displays = capabilities.get("displays", [])
    if not isinstance(displays, list):
        displays = []
    primary = next((item for item in displays if isinstance(item, dict)
                    and item.get("deviceName") == "primary"), None)
    if primary is None:
        primary = next((item for item in displays if isinstance(item, dict)
                        and item.get("displayType") == "integrated"), None)
    if primary is None:
        primary = next((item for item in displays if isinstance(item, dict)), {})

    values = {
        "mainScreenWidth": (screen.get("main-screen-width"), primary.get("width")),
        "mainScreenHeight": (screen.get("main-screen-height"), primary.get("height")),
        "mainScreenScale": (screen.get("main-screen-scale"), primary.get("scale")),
        "mainScreenWidthDPI": (screen.get("main-screen-pitch"), primary.get("hdpi")),
        "mainScreenHeightDPI": (screen.get("main-screen-pitch"), primary.get("vdpi")),
    }

    def positive_number(value):
        if isinstance(value, bool):
            return None
        if isinstance(value, (int, float)):
            number = value
        elif isinstance(value, str):
            try:
                number = float(value.strip())
            except ValueError:
                return None
        else:
            return None
        if number <= 0:
            return None
        return int(number) if int(number) == number else number

    result = {}
    for legacy, candidates in values.items():
        existing = positive_number(profile_data.get(legacy))
        if existing is not None:
            continue
        for candidate in candidates:
            value = positive_number(candidate)
            if value is not None:
                result[legacy] = value
                break
    return result


def atomic_write(profile: pathlib.Path, data: dict) -> None:
    old_stat = profile.stat()
    fd, temp_name = tempfile.mkstemp(prefix=".profile-compat-", dir=profile.parent)
    try:
        with os.fdopen(fd, "wb") as stream:
            plistlib.dump(data, stream, fmt=plistlib.FMT_XML, sort_keys=True)
            stream.flush()
            os.fsync(stream.fileno())
        os.chmod(temp_name, stat.S_IMODE(old_stat.st_mode))
        os.chown(temp_name, old_stat.st_uid, old_stat.st_gid)
        os.replace(temp_name, profile)
    finally:
        try:
            os.unlink(temp_name)
        except FileNotFoundError:
            pass


def restore(backup: pathlib.Path, root: pathlib.Path) -> None:
    manifest_path = backup / "manifest.json"
    if not manifest_path.is_file():
        fail(f"Profile backup manifest is missing: {manifest_path}", 69)
    manifest = json.loads(manifest_path.read_text())
    if manifest.get("root") != str(root):
        fail(f"Backup belongs to a different profile root: {manifest.get('root')}", 65)
    for item in manifest.get("files", []):
        target = root / item["relative"]
        source = backup / "files" / item["backup"]
        if not target.parent.is_dir() or not source.is_file():
            fail(f"Cannot restore profile file: {target}", 69)
        shutil.copy2(source, target)
        if os.geteuid() == 0:
            os.chown(target, item["uid"], item["gid"])
    print(f"Restored {len(manifest.get('files', []))} profile files from {backup}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profiles-root", type=pathlib.Path, default=DEFAULT_ROOT)
    parser.add_argument("--legacy-asset-profiles", action="store_true",
                        help="also populate legacy screen fields for the Xcode 26 asset fallback")
    operation = parser.add_mutually_exclusive_group()
    operation.add_argument("--preflight", action="store_true",
                           help="check system profile host and simulator quiescence without changing files")
    operation.add_argument("--apply", action="store_true", help="write changes; default is a dry run")
    operation.add_argument("--verify", action="store_true",
                           help="verify the host-specific policy without changing files")
    operation.add_argument("--restore", nargs="?", const=pathlib.Path("AUTO"), type=pathlib.Path,
                           help="restore files from a dated backup (defaults to latest backup)")
    args = parser.parse_args()
    root = args.profiles_root.resolve()
    if not root.is_dir():
        fail(f"Simulator profile directory not found: {root}", 69)
    system_target = root == DEFAULT_ROOT.resolve()
    if system_target:
        if (args.preflight or args.apply or args.restore) and os.geteuid() != 0:
            fail("System profile operations require sudo. No change was made.", 77)
        version = load_plist(HOST_FRAMEWORK_INFO).get("CFBundleShortVersionString")
        policy = profile_policy(version)
        if policy == "native" and not args.restore and not args.legacy_asset_profiles:
            print(f"CoreSimulator {version} uses the current profile schema; legacy mapping skipped.")
            if not args.preflight:
                print("Profiles needing legacy screen fields: 0")
                print("No profile changes are needed.")
            return 0
        if args.preflight or args.apply or args.restore:
            ensure_quiescent()
    if args.preflight:
        if not system_target:
            fail("--preflight is only valid for the system profile directory.", 64)
        print("CoreSimulator profile repair preflight passed; no files were changed.")
        return 0
    if args.restore:
        backup = args.restore
        if str(backup) == "AUTO":
            candidates = sorted(root.glob(".Intel-Hao-Xcode27-profile-schema-*"))
            if not candidates:
                fail("No Xcode 27 profile compatibility backup found.", 69)
            backup = candidates[-1]
        restore(backup.resolve(), root)
        return 0

    changes = []
    for profile in profile_candidates(root):
        added = additions(profile)
        if added:
            changes.append((profile, added))
    print(f"Profiles needing legacy screen fields: {len(changes)}")
    if not changes:
        print("No profile changes are needed.")
        return 0
    if args.verify:
        fail("Legacy profile verification found missing screen fields.", 69)
    if not args.apply:
        print("Dry run only. Re-run with --apply to create a backup and write these fields.")
        for profile, fields in changes[:8]:
            print(f"  {profile.parent.parent.parent.name}: {', '.join(sorted(fields))}")
        if len(changes) > 8:
            print(f"  … and {len(changes) - 8} more")
        return 0

    stamp = dt.datetime.now().strftime("%Y%m%d%H%M%S")
    backup = root / f".Intel-Hao-Xcode27-profile-schema-{stamp}"
    backup_files = backup / "files"
    backup_files.mkdir(parents=True, mode=0o700)
    manifest = {"root": str(root), "host_framework_version": None, "files": []}
    if system_target:
        manifest["host_framework_version"] = load_plist(HOST_FRAMEWORK_INFO).get("CFBundleShortVersionString")
    try:
        for profile, fields in changes:
            rel = str(profile.relative_to(root))
            flat_name = f"{len(manifest['files']):04d}.profile.plist"
            shutil.copy2(profile, backup_files / flat_name)
            st = profile.stat()
            manifest["files"].append({"relative": rel, "backup": flat_name, "uid": st.st_uid, "gid": st.st_gid})
            data = load_plist(profile)
            data.update(fields)
            atomic_write(profile, data)
        (backup / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    except BaseException:
        for item in manifest["files"]:
            target = root / item["relative"]
            source = backup_files / item["backup"]
            if source.is_file():
                shutil.copy2(source, target)
                if os.geteuid() == 0:
                    os.chown(target, item["uid"], item["gid"])
        shutil.rmtree(backup, ignore_errors=True)
        raise
    print(f"Added legacy screen fields to {len(changes)} profiles.")
    print(f"Original profile files retained at: {backup}")
    print("Restart CoreSimulator before checking device discovery.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
