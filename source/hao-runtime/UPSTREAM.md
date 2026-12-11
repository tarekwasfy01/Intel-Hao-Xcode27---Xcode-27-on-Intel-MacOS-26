Upstream: https://github.com/lythka/hao-runtime
Pinned upstream commit: d25585f7d4ad1215953fc0ee2fe9876c339e5944
Upstream main rechecked: 2026-12-11; it resolves to the same pinned commit.

This tree is the complete vendored Hao runtime source used by Intel-Hao-Xcode27,
with the project's Xcode 27 / macOS Tahoe integration applied in place. The
integration patch is retained at
`../../patches/hao-runtime/xcode27-tahoe.patch` (SHA-256
`68b21aad4a5f10d57cbf678956ac1c8db30695cd906c23e520c68afb1e7bda96`). It was
regenerated from the pinned upstream tree and `git apply --check` passes against
that exact commit. Local Xcode smoke fixtures under `tests/xcode-fixtures/` are
maintainer test inputs and are not part of the upstream integration patch.

The current source builds with the project's Tahoe/Xcode 27 flags. Runtime
smoke tests still fail in Interface Builder startup, so this source and patch
are not release acceptance evidence. The complete integrated source tree here
is the buildable source of truth. See the repository's technical guide and
licensing page for provenance and component terms.

Generated build output and caches are not part of this source snapshot.
