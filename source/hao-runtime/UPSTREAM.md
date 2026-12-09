Upstream: https://github.com/lythka/hao-runtime
Pinned upstream commit: d25585f7d4ad1215953fc0ee2fe9876c339e5944

This tree is the complete vendored Hao runtime source used by Intel-Hao-Xcode27,
with the project's Xcode 27 / macOS Tahoe integration applied in place. The
changes are also reproducible from the upstream commit with
`../../patches/hao-runtime/xcode27-tahoe.patch` (SHA-256 `b02179952559c7faf7ce27c3ceab100c4fd3778e19dabfea5248fd9bc2f548b1`); see the repository's technical
guide and licensing page for build provenance and component terms.

The repository retains local Xcode smoke-test fixtures under
`tests/xcode-fixtures/`. Generated build output and caches are not part of this
source snapshot.
