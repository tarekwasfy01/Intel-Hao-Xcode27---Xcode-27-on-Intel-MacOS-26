# Build recovery

## Interface Builder routing

For CLI builds, set `INTEL_HAO_NATIVE_IB_DEVELOPER_DIR` to the Developer
directory of a separately installed Intel-capable Xcode. The wrapper probes
Xcode 27's `ibtool --version` under Hao with a bounded timeout. It caches the
result per runtime, tool and OS build, then uses the configured native tool
when the probe fails. Set `INTEL_HAO_IB_PROBE_TIMEOUT` to adjust the timeout
between 2 and 60 seconds. Remove `~/Library/Caches/Intel-Hao-Xcode27/ibtool-probe`
to force a new probe. Failed probes are retried after five minutes. Native tools
may not support newer storyboard features.
The probe does not establish full compilation compatibility, and the wrapper
never retries a compilation after it may have written outputs.

`INTEL_HAO_TRACE_XPC_SYNC=1` enables diagnostics for synchronous XPC calls
that cross the guest/native bridge. Calls made entirely inside native system
frameworks do not cross that bridge and will not appear in this trace.
The earlier `ibtoold` sample showed a synchronous XPC wait, and the system log
also showed CoreSimulator connections. The waiting peer has not been proven.

`scripts/xcodebuild-hao.sh` supervises explicit CLI build actions. A recognized
PIF transfer or build-service interruption triggers one fresh build. Project
build scripts may execute again. Archive, test, clean, export and unknown
failures are not retried. Set `INTEL_HAO_BUILD_RECOVERY=NO` to disable it.

## Architecture failures

When the build reports a concrete Xcode tool path with a bad CPU type, the
supervisor can request a repair. It checks that the tool is an ARM-only Apple
executable in an Xcode tool directory, that the Xcode and macOS builds match
the payload, and that the installed Hao libraries match the payload and host
cache. A failed check leaves the installation untouched.

If Xcode is open, the supervisor asks it to quit normally, then waits for
Xcode and its child tools to exit before continuing. Xcode can still show its
own save prompt for unsaved work. The repair then requests one macOS
administrator authorization to embed the tool. The helper checks again,
retains the original executable under
`/Library/Application Support/Intel-Hao-Xcode27/repair-backups`, and replaces
only that tool after validating the generated stub. After successful repair,
the supervisor relaunches Xcode and retries the same CLI build once. Set
`INTEL_HAO_ARCH_REPAIR=NO` to disable this path. Authorization may be canceled
or an incompatible signature can prevent repair.

The helper does not translate arbitrary project executables, bypass signature
checks or repair missing headers. GUI builds do not pass through this CLI
supervisor. A GUI build cannot be replayed reliably without its scheme,
destination and action.

## Runtime status

The source-built Beta 3.6 candidate remains diagnostic only. Its cache-bound
ABI tables failed the host-cache gate, and full builds did not pass. The
installer retains the previously tested Beta 3 runtime. A new runtime must
pass the cache and build gates before replacing it.

## SwiftPM host manifests

The handoff from the second Mac reported a Swift compiler host fault and a
separate `posix_spawn ... Bad CPU type` for a temporary package manifest.
SwiftPM must execute that manifest on Intel. The launcher and CLI build helper
now configure `SWIFT_EXEC_MANIFEST` when a native Intel toolchain is present.
The host helper selects an x86_64 target, matching host SDK and manifest
libraries. It leaves the application's selected SDK unchanged.

For a reproducible macOS package build, use

```bash
XCODE_APP_PATH="/Applications/Xcode-27.2.0.app" \
  scripts/swiftpm-hao.sh build --package-path /path/to/package --jobs 2
```

The helper uses native SwiftPM with the selected Xcode 27 target compiler and
SDK. It defaults to `x86_64-apple-macosx26.0`. Supply both `--sdk` and
`--triple` for another target. Use `--disable-sandbox` only for trusted
packages if sandbox setup fails. The optional native host toolchain is
discovered in Xcode.app or Command Line Tools. Set
`INTEL_HAO_NATIVE_DEVELOPER_DIR` to select another installation. No Xcode 26
files are bundled or copied into Xcode 27.

The local fixture passed with Xcode 27's compiler and SDK and a native
SwiftPM/manifest host. The Xcode GUI's propagation of the manifest setting
through its build services remains unverified. The original host fault in
Hao's native-call bridge was not reproduced with the locally installed
runtime. Direct Hao-only SwiftPM remains a separate issue. The handoff's
WebKit selector warnings were not shown to cause the build failure.

The launcher also starts background cache workers. Hao AOT prewarms eligible
images that were actually JIT translated. The NullMoth worker prepares
validated per-user providers for supported images. Both keep the ordinary
guest/JIT path when a cache entry is absent or rejected. These workers can
supplement caches; they cannot repair a runtime ABI fault or replace a runtime
library while Xcode is running.
