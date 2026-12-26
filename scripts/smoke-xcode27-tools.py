#!/usr/bin/env python3
"""Run bounded, local probes against the Xcode selected by the installed launcher."""

import argparse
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
    parser.add_argument("--hao-runtime", type=Path, help="test an alternate libhao.dylib without modifying the selected Xcode bundle")
    parser.add_argument("--guest-root", type=Path, help="Hao guest root (defaults to the launcher's configured guest root)")
    parser.add_argument("--timeout", type=int, default=45, help="seconds per probe (each timed-out process tree is stopped)")
    parser.add_argument("--asset-timeout", type=int, default=240, help="seconds for actool and Interface Builder probes, including cold JIT startup")
    parser.add_argument("--without-providers", action="store_true", help="compare Hao with NullMoth providers disabled")
    parser.add_argument("--only", action="append", help="run only the named probe (may be repeated)")
    parser.add_argument("--storyboard", type=Path, help="compile this storyboard instead of the bundled minimal fixture")
    parser.add_argument("--asset-catalog", type=Path, help="probe a real project's asset catalog instead of the bundled minimal fixture")
    parser.add_argument("--app-icon", help="pass the target's ASSETCATALOG_COMPILER_APPICON_NAME to the iOS asset compile probe")
    parser.add_argument("--include-project-build", action="store_true", help="also build the repository's minimal macOS app with xcodebuild")
    parser.add_argument("--include-ios-asset-compile", action="store_true", help="compile the selected asset catalog for generic iOS and verify Assets.car")
    parser.add_argument("--project-build-timeout", type=int, default=90, help="seconds allowed for the full app build")
    parser.add_argument("--configuration", choices=("Debug", "Release"), default="Debug", help="configuration for the fixture app build")
    parser.add_argument("--include-direct-compiler-smokes", action="store_true",
                        help="compile C, Swift and SwiftUI fixtures directly through the paired Hao CLI")
    parser.add_argument("--hao-cli", type=Path, help="paired Hao CLI (defaults to hao beside the selected runtime)")
    args = parser.parse_args()
    if args.timeout <= 0 or args.asset_timeout <= 0 or args.project_build_timeout <= 0:
        parser.error("timeouts must be positive")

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
    runtime = (args.hao_runtime.resolve(strict=True) if args.hao_runtime else
               bundle / "Contents/MacOS/HaoRuntime/libhao.dylib")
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
    # Hao applies the JSC policy only to translated actool/ibtoold processes.
    # Keep Xcode and unrelated child tools on their default JavaScriptCore JIT.
    env.setdefault("INTEL_HAO_JSC_USE_JIT", "0")
    # The release runtime compiles the Xcode 27 ibtoold compatibility bridge
    # behind this process-scoped runtime gate. Keep the smoke environment
    # aligned with the installer's launcher; without it, the bridge is never
    # exercised and actool/ibtoold results are not representative.
    # Allow A/B runs to disable the bridge without editing this script. A
    # diagnostic caller can also opt into HAO_VERBOSE to see which signature
    # plans and import resolutions were actually exercised.
    env.setdefault("HAO_XCODE27_IBTOOL_COMPAT", "1")
    # Allow isolated provider caches during local smoke tests; production
    # defaults to the per-user cache used by the launcher.
    env.setdefault("HAO_NULLMOTH_CACHE", str(Path.home() / "Library/Application Support/Intel-Hao-Xcode27/nullmoth-runtime-cache"))
    env["HAO_NULLMOTH_ENABLE_PROVIDERS"] = "0" if args.without_providers else "1"
    env["HAO_NULLMOTH_PREFER_PROVIDER"] = env["HAO_NULLMOTH_ENABLE_PROVIDERS"]
    # Match scripts/xcodebuild-hao.sh for a generic macOS build: Xcode's
    # unrelated iOS/visionOS plug-ins otherwise initialize CoreSimulator and
    # can stall the build before CreateBuildOperation on Intel hosts. Keep
    # caller-specified ignores and append only the unsupported plug-ins that
    # the production wrapper also filters for non-iOS builds.
    build_env = dict(env)
    ignored_plugins = [entry for entry in build_env.get("DVT_PLUG_INS_TO_IGNORE", "").split(",") if entry]
    for plugin in ("com.apple.dt.IDEVisionSupportCore", "com.apple.dt.IDEiOSPlatformSupportCore"):
        if plugin not in ignored_plugins:
            ignored_plugins.append(plugin)
    build_env["DVT_PLUG_INS_TO_IGNORE"] = ",".join(ignored_plugins)
    clean_env = {"PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": str(Path.home())}
    print(f"Xcode {version['CFBundleShortVersionString']} ({version['CFBundleVersion']}): {bundle}", flush=True)
    print(f"Logs: {out}", flush=True)

    def probe(name, command, environment, expects_plist=False, expects_path=None, timeout=None):
        if timeout is None and name.startswith(("actool-", "ibtool-", "ibtoold-")):
            timeout = args.asset_timeout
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
                    os.killpg(child.pid, signal.SIGTERM)
                except ProcessLookupError:
                    pass
                try:
                    child.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    try:
                        os.killpg(child.pid, signal.SIGKILL)
                    except ProcessLookupError:
                        pass
                    child.wait()
                return name, f"timeout after {timeout or args.timeout}s (process group stopped)", False
            except KeyboardInterrupt:
                try:
                    os.killpg(child.pid, signal.SIGTERM)
                except ProcessLookupError:
                    pass
                try:
                    child.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    try:
                        os.killpg(child.pid, signal.SIGKILL)
                    except ProcessLookupError:
                        pass
                    child.wait()
                raise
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
    if args.include_direct_compiler_smokes:
        hao_cli = (args.hao_cli.resolve(strict=True) if args.hao_cli else runtime.parent / "hao")
        if not hao_cli.is_file() or not os.access(hao_cli, os.X_OK):
            parser.error(f"paired Hao CLI is unavailable: {hao_cli}; pass --hao-cli")
        clang = bundle / "Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/clang"
        swiftc = bundle / "Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc"
        ios_sdk = bundle / "Contents/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk"
        if not clang.is_file() or not swiftc.is_file():
            parser.error("Xcode's default toolchain does not contain clang and swiftc")
        if not ios_sdk.is_dir():
            parser.error(f"Xcode iPhoneOS SDK is unavailable: {ios_sdk}")
        direct_env = dict(env)
        # The CLI starts the selected guest compiler itself; do not inject the
        # same runtime into the native Hao host process a second time.
        direct_env.pop("DYLD_INSERT_LIBRARIES", None)
        direct_env.update({
            "HAO_NO_AOT": "1",
            "HAO_NULLMOTH_ENABLE_PROVIDERS": "0",
            "HAO_NULLMOTH_PREFER_PROVIDER": "0",
            "INTEL_HAO_JSC_USE_JIT": "0",
            "CLANG_MODULE_CACHE_PATH": str(out / "ModuleCache"),
        })
        (out / "ModuleCache").mkdir(mode=0o700)
        c_source = out / "DirectCompilerProbe.c"
        swift_source = out / "DirectCompilerProbe.swift"
        swiftui_source = out / "DirectSwiftUIProbe.swift"
        ios_source = out / "DirectIOSSwiftUIProbe.swift"
        c_source.write_text("int main(void) { return 27; }\n")
        swift_source.write_text(
            'import Foundation\nprint("Hao Swift compiler probe", ProcessInfo.processInfo.processName)\n')
        swiftui_source.write_text(
            'import SwiftUI\n@main struct ProbeApp: App { '
            'var body: some Scene { WindowGroup { Text("Hao SwiftUI compiler probe") } } }\n')
        ios_source.write_text(
            'import SwiftUI\npublic struct ProbeView: View {\n public init() {}\n '
            'public var body: some View { Text("Hao iOS SDK compiler probe") }\n}\n')
        probes.extend([
            ("swiftc-version", [swiftc, "-version"], direct_env, False),
            ("swift-frontend-version", [swiftc.parent / "swift-frontend", "-version"], direct_env, False),
            ("direct-clang-object-build", [hao_cli, "--interp", clang, "-target", "x86_64-apple-macos26",
             "-isysroot", sdk, "-c", c_source, "-o", out / "DirectCompilerProbe.o"],
             direct_env, False, out / "DirectCompilerProbe.o"),
            ("direct-swift-foundation-build", [hao_cli, "--interp", swiftc, "-target", "x86_64-apple-macosx26.0",
             "-sdk", sdk, swift_source, "-o", out / "DirectSwiftCompilerProbe"],
             direct_env, False, out / "DirectSwiftCompilerProbe"),
            ("direct-swiftui-build", [hao_cli, "--interp", swiftc, "-target", "x86_64-apple-macosx26.0",
             "-sdk", sdk, "-parse-as-library", swiftui_source, "-o", out / "DirectSwiftUIProbe"],
             direct_env, False, out / "DirectSwiftUIProbe"),
            ("direct-ios-swiftui-library-build", [hao_cli, "--interp", swiftc, "-target", "arm64-apple-ios27.0",
             "-sdk", ios_sdk, "-parse-as-library", "-emit-library", ios_source,
             "-o", out / "libDirectIOSSwiftUIProbe.dylib"],
             direct_env, False, out / "libDirectIOSSwiftUIProbe.dylib"),
        ])
    if args.include_ios_asset_compile:
        ios_assets = out / "iOSAssetCatalog.app"
        ios_assets.mkdir(parents=True, exist_ok=True)
        partial_info = out / "assetcatalog_generated_info.plist"
        asset_compile = [tools / "actool", assets, "--compile", ios_assets,
                       "--output-format", "human-readable-text", "--notices", "--warnings",
                       "--output-partial-info-plist", partial_info,
                       "--development-region", "en", "--target-device", "iphone", "--target-device", "ipad",
                       "--minimum-deployment-target", "18.0", "--platform", "iphoneos",
                       "--bundle-identifier", "org.hao.stress", "--compress-pngs",
                       "--enable-on-demand-resources", "YES"]
        if args.app_icon:
            asset_compile.extend(["--app-icon", args.app_icon])
        probes.append(("actool-ios-asset-compile", asset_compile, env, False, ios_assets / "Assets.car"))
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
                       build_env, False, [built_app, compiled_storyboard, compiled_assets], args.project_build_timeout))
    if args.only:
        names = {item[0] for item in probes}
        unknown = set(args.only) - names
        if unknown:
            parser.error("unknown probe name(s): " + ", ".join(sorted(unknown)))
        probes = [item for item in probes if item[0] in args.only]
    failed = False
    # Xcode tools share ibtoold and per-user services. Run serially and keep
    # process-group ownership in this thread so Ctrl-C can always clean up.
    for item in probes:
        name, result, ok = probe(*item)
        failed |= not ok
        print(f"{name}: {result}", flush=True)
    return int(failed)


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except KeyboardInterrupt:
        print("\nSmoke run interrupted; the active probe process group was stopped.", file=os.sys.stderr)
        raise SystemExit(130)
