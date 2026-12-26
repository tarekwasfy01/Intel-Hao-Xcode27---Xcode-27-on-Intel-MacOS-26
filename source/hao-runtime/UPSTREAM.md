Upstream: https://github.com/lythka/hao-runtime

## Integration snapshot — 2026-12-26

The public `main` branch was freshly cloned on 2026-12-26 and still resolves to
`d25585f7d4ad1215953fc0ee2fe9876c339e5944` (upstream commit date 2026-12-08).
There are no newer Hao runtime commits to merge at this time. The integration
patch remains based on this exact commit.
The integration patch has been regenerated against this commit and checked
with `git apply --check`. The current source includes fixes beyond the
published Beta 3 binary, which was retained by exact hash after successful
build tests.

Pinned upstream commit: d25585f7d4ad1215953fc0ee2fe9876c339e5944
Upstream main cloned and rechecked: 2026-12-26; it still resolves to the same
pinned commit. No upstream code delta was available to import.

This tree is the complete vendored Hao runtime source used by Intel-Hao-Xcode27,
with the Xcode 27 / macOS Tahoe integration applied in place. The integration
patch at `../../patches/hao-runtime/xcode27-tahoe.patch` is generated against
the pinned upstream commit above. It includes local integration and test changes.
Build output and Python bytecode are excluded.

The current source builds with the project's Tahoe/Xcode 27 flags. The
native dlsym path checks published guest handles without taking the loader
lock for native handles. This addresses a lock inversion observed in an
ibtoold sample involving dyld's Metal driver initialization. Full build
results and remaining limitations are recorded in the repository status
documentation. A successful build on this host does not establish support
for every host cache or a release acceptance result.

Generated build output and caches are not part of this source snapshot.

The current integration also routes eligible embedded Xcode child tools to
hash-matched NullMoth executable cache entries. The matching patch is kept in
`patches/hao-runtime/xcode27-tahoe.patch` at the repository root. The runtime
must be rebuilt and embedded before this routing is available in Xcode.
See `docs/HAO-INTEGRATION.md` at the repository root for limitations and
the opt-out setting. A successful spawn does not verify a tool's output.

## Local native asset-tool entry route — 2026-12-26

The Xcode 27 embedded actool, ibtool and ibtoold can enter the Hao stub
directly, without first passing through a translated parent's spawn hook.
hao_self_main now checks that direct-entry case and starts the matching tool
from the local Xcode 26 Developer directory. The native child receives a
sanitized environment and the matching DEVELOPER_DIR. Spawn-time routing
remains available for later children. Both routes are limited to these three
tool names under an Xcode bundle, and are disabled for privileged or altered
identity processes.

The integration patch was regenerated against the pinned upstream commit and
passes git apply --check on the pristine upstream tree. Runtime child-route
tests pass. With freshly rebound tool stubs, actool --version,
actool --print-asset-tag-combinations, and ibtool --version returned
successfully; an iOS device asset compile also produced Assets.car during
the external smoke run. This does not resolve the host CoreSimulator service
version mismatch, so a complete Xcode 27 project build remains unverified.

## Native clang stat cache route — 2026-12-26

The explicit native Xcode tool allowlist now includes the Xcode 27
clang-stat-cache path. The native Xcode 26.5 tool processed the Xcode 27.2
macOS SDK in about five seconds and wrote the expected stat cache. This
addresses the tool phase that stalled the bounded macOS fixture build. The
route uses the same user-session selected Xcode 26 Developer directory,
sanitized environment and privilege checks as the asset tool fallback.


A minimal macOS project containing an asset catalog and storyboard built
end-to-end with the assets4 candidate on the local Intel host. Xcode 27.2
provided the SDK/compiler; the native Xcode 26.5 fallback handled
clang-stat-cache, actool, and ibtool. The build returned `BUILD SUCCEEDED`.
The runtime remains a diagnostic candidate because the cache-derived ABI table
validation is not established for the current host; see the test report.

## Patch regeneration and verification — 2026-12-26

The public Hao HEAD was rechecked at the pinned revision above. The integration
patch was regenerated from the current vendored source using
`scripts/regenerate-hao-patch.py` and passed `git apply --check` against that
revision. The patch includes local source and test changes. The runtime
archive selected by the installer remains independently versioned.
