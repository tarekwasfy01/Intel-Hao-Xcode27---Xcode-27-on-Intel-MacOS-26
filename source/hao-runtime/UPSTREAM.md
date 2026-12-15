Upstream: https://github.com/lythka/hao-runtime

## Integration snapshot — 2026-12-15

Public upstream still resolved to `d25585f7d4ad1215953fc0ee2fe9876c339e5944`.
The integration patch has been regenerated against this commit and checked
with `git apply --check`. The current source includes fixes beyond the
published Beta 3 binary, which was retained by exact hash after successful
build tests.

Pinned upstream commit: d25585f7d4ad1215953fc0ee2fe9876c339e5944
Upstream main cloned and rechecked: 2026-12-13; it still resolves to the
same pinned commit. The fetched public branches are older (latest branch tip
observed: 2026-11-24); no upstream commits from 2026-12-12 were available.
The clone is retained under `.work/hao-runtime-upstream-20261213-retry` for
this comparison.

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
