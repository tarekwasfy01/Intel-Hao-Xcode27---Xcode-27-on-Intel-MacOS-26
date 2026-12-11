#!/usr/bin/env python3
"""Run bounded, local probes against the Xcode selected by the installed launcher."""

import argparse
import concurrent.futures
import os
from pathlib import Path
import plistlib
import shutil
import signal
import subprocess
import tempfile
from xml.parsers.expat import ExpatError


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--launcher", type=Path, default=Path("/Applications/Xcode 27 via Hao.app"))
    parser.add_argument("--xcode-bundle", type=Path, help="test an isolated embedded Xcode bundle instead of the installed launcher")
    parser.add_argument("--guest-root", type=Path, help="Hao guest root (defaults to the launcher's configured guest root)")
    parser.add_argument("--timeout", type=int, default=45, help="seconds per probe (each timed-out process tree is stopped)")
    parser.add_argument("--without-providers", action="store_true", help="compare Hao with NullMoth providers disabled")
    parser.add_argument("--only", action="append", help="run only the named probe (may be repeated)")
    parser.add_argument("--storyboard", type=Path, help="compile this storyboard instead of the bundled minimal fixture")
    parser.add_argument("--asset-catalog", type=Path, help="probe a real project's asset catalog instead of the bundled minimal fixture")
    parser.add_argument("--include-project-build", action="store_true", help="also build the repository's minimal macOS app with xcodebuild")
    parser.add_argument("--include-ios-asset-compile", action="store_true", help="compile the selected asset catalog for generic iOS and verify Assets.car")
    parser.add_argument("--project-build-timeout", type=int, default=90, help="seconds allowed for the full app build")
    parser.add_argument("--configuration", choices=("Debug", "Release"), default="Debug", help="configuration for the fixture app build")
    args = parser.parse_args()
    if args.timeout <= 0:
        parser.error("--timeout must be positive")

    root = Path(__file__).resolve().parent.parent
    if args.xcode_bundle:
        bundle = args.xcode_bundle.resolve(strict=True)
        guest = str(args.guest_root or os.environ.get("HAO_GUEST_ROOT", ""))
    else:
        resources = args.launcher / "Contents/Resources"
        bundle = Path((resources / "TargetPath.txt").read_text().strip()).resolve(strict=True)
        guest = str(args.guest_root or Path((resources / "GuestRootPath.txt").read_text().strip()))
    if not guest or not Path(guest).is_dir():
        parser.error("The launcher's guest root is unavailable")
    runtime = bundle / "Contents/MacOS/HaoRuntime/libhao.dylib"
    if not runtime.is_file():
        parser.error("Launcher target has no embedded Hao runtime")
    with (bundle / "Contents/Info.plist").open("rb") as stream:
        version = plistlib.load(stream)
    developer = bundle / "Contents/Developer"
    tools = developer / "usr/bin"
    sdk = developer / "Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
    out = Path(tempfile.mkdtemp(prefix="xcode27-tools-"))
    if args.asset_catalog:
        assets = args.asset_catalog.resolve(strict=True)
    else:
        assets = out / "Assets.xcassets"
        shutil.copytree(root / "source/hao-runtime/tests/xcode-fixtures/Demo/Assets.xcassets", assets)
    env = dict(os.environ, DEVELOPER_DIR=str(developer), HAO_GUEST_ROOT=guest)
    env["DYLD_INSERT_LIBRARIES"] = str(runtime)
    # The release runtime compiles the Xcode 27 ibtoold compatibility bridge
    # behind this process-scoped runtime gate. Keep the smoke environment
    # aligned with the installer's launcher; without it, the bridge is never
    # exercised and actool/ibtoold results are not representative.
    # Allow A/B runs to disable the bridge without editing this script. A
    # diagnostic caller can also opt into HAO_VERBOSE to see which signature
    # plans and import resolutions were actually exercised.
    env.setdefault("HAO_XCODE27_IBTOOL_COMPAT", "1")
    env["HAO_NULLMOTH_CACHE"] = str(Path.home() / "Library/Application Support/Intel-Hao-Xcode27/nullmoth-runtime-cache")
    env["HAO_NULLMOTH_ENABLE_PROVIDERS"] = "0" if args.without_providers else "1"
    env["HAO_NULLMOTH_PREFER_PROVIDER"] = env["HAO_NULLMOTH_ENABLE_PROVIDERS"]
    clean_env = {"PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": str(Path.home())}
    print(f"Xcode {version['CFBundleShortVersionString']} ({version['CFBundleVersion']}): {bundle}", flush=True)
    print(f"Logs: {out}", flush=True)

    def probe(name, command, environment, expects_plist=False, expects_path=None, timeout=None):
        stdout_path, stderr_path = out / (name + ".stdout"), out / (name + ".stderr")
        with stdout_path.open("wb") as stdout, stderr_path.open("wb") as stderr:
            try:
                child = subprocess.Popen(command, env=environment, stdin=subprocess.DEVNULL,
                                         stdout=stdout, stderr=stderr, start_new_session=True)
            except OSError as error:
                stderr.write(f"{error}\n".encode())
                return name, f"could not start: {error.strerror}", False
            try:
                code = child.wait(timeout=timeout or args.timeout)
            except subprocess.TimeoutExpired:
                try:
                    os.killpg(child.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                child.wait()
                return name, "timeout", False
        if code:
            return name, f"exit {code}", False
        if expects_plist:
            try:
                plistlib.loads(stdout_path.read_bytes())
            except (plistlib.InvalidFileException, ValueError, ExpatError):
                return name, "invalid plist on stdout", False
        if expects_path is not None:
            expected_paths = expects_path if isinstance(expects_path, (list, tuple)) else (expects_path,)
            missing = [path for path in expected_paths if not path.exists()]
            if missing:
                return name, "exit 0 but output is missing: " + ", ".join(map(str, missing)), False
        return name, "OK", True

    probes = [
        ("xcodebuild-version", [tools / "xcodebuild", "-version"], env, False),
        ("altool-direct", [tools / "altool", "--version"], env, False),
        ("altool-xcrun", ["/usr/bin/xcrun", "--sdk", "macosx", "altool", "--version"], env, False),
        ("altool-find", [tools / "xcodebuild", "-sdk", sdk, "-find", "altool"], env, False),
        ("actool-version-configured", [tools / "actool", "--version", "--output-format", "xml1"], env, True),
        ("actool-version-clean-env", [tools / "actool", "--version", "--output-format", "xml1"], clean_env, True),
        ("actool-tags-configured", [tools / "actool", "--print-asset-tag-combinations", "--output-format", "xml1", assets], env, True),
        ("actool-tags-clean-env", [tools / "actool", "--print-asset-tag-combinations", "--output-format", "xml1", assets], clean_env, True),
        ("ibtool-version", [tools / "ibtool", "--version", "--output-format", "xml1"], env, True),
    ]
    if args.include_ios_asset_compile:
        ios_assets = out / "iOSAssetCatalog.app"
        ios_assets.mkdir(parents=True, exist_ok=True)
        probes.append(("actool-ios-asset-compile", [tools / "actool", assets, "--compile", ios_assets,
                       "--output-format", "human-readable-text", "--notices", "--warnings",
                       "--development-region", "en", "--target-device", "iphone", "--target-device", "ipad",
                       "--minimum-deployment-target", "18.0", "--platform", "iphoneos",
                       "--bundle-identifier", "org.hao.stress", "--compress-pngs",
                       "--enable-on-demand-resources", "YES"], env, False, ios_assets / "Assets.car"))
    storyboard = (args.storyboard or root / "source/hao-runtime/tests/xcode-fixtures/Demo/InterfaceBuilderProbe.storyboard").resolve()
    if not storyboard.is_file():
        parser.error(f"storyboard does not exist: {storyboard}")
    storyboard_output = out / "InterfaceBuilderProbe.storyboardc"
    probes.append(("ibtoold-storyboard-compile", [tools / "ibtool", "--compile", storyboard_output, storyboard], env, False, storyboard_output))
    if args.include_project_build:
        build_root = out / "InterfaceBuilderBuild"
        app = build_root / f"Build/Products/{args.configuration}/MinimalIBProbe.app"
        built_app = app / "Contents/MacOS/MinimalIBProbe"
        compiled_storyboard = app / "Contents/Resources/InterfaceBuilderProbe.storyboardc/NSViewController-probe-controller.nib"
        compiled_assets = app / "Contents/Resources/Assets.car"
        project = root / "source/hao-runtime/tests/xcode-fixtures/InterfaceBuilderProbe/MinimalIBProbe.xcodeproj"
        probes.append(("xcodebuild-storyboard-app-build", [tools / "xcodebuild", "-project", project,
                       "-scheme", "MinimalIBProbe", "-destination", "generic/platform=macOS",
                       "-configuration", args.configuration, "-derivedDataPath", build_root,
                       "-skipPackageUpdates", "-disableAutomaticPackageResolution",
                       "CODE_SIGNING_ALLOWED=NO", "ARCHS=x86_64", "build"],
                       env, False, [built_app, compiled_storyboard, compiled_assets], args.project_build_timeout))
    if args.only:
        names = {item[0] for item in probes}
        unknown = set(args.only) - names
        if unknown:
            parser.error("unknown probe name(s): " + ", ".join(sorted(unknown)))
        probes = [item for item in probes if item[0] in args.only]
    failed = False
    # Xcode tools share the ibtoold daemon and related per-user services.
    # Serial probes avoid manufacturing contention that does not occur in
    # the user's intended one-command workflow and make failures attributable.
    with concurrent.futures.ThreadPoolExecutor(max_workers=1) as executor:
        futures = [executor.submit(probe, *item) for item in probes]
        for future in concurrent.futures.as_completed(futures):
            name, result, ok = future.result()
            failed |= not ok
            print(f"{name}: {result}", flush=True)
    return int(failed)


if __name__ == "__main__":
    raise SystemExit(main())
