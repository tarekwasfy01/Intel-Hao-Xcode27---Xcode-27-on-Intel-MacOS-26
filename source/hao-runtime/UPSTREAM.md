Upstream: https://github.com/lythka/hao-runtime
Pinned upstream commit: d25585f7d4ad1215953fc0ee2fe9876c339e5944

This tree is the complete vendored Hao runtime source used by Intel-Hao-Xcode27,
with the project's Xcode 27 / macOS Tahoe integration applied in place. The
integration patch is retained at
`../../patches/hao-runtime/xcode27-tahoe.patch` (SHA-256
`556bdf33f5670a52d6637750e649d40c99e62a81f7a101e40635ffe766b99cfc`) for
review and provenance. Reapplying it to the pinned upstream commit has not
been validated in this checkout because that commit is not available in the
local Git object store; the complete integrated source tree here is the
buildable source of truth. See the repository's technical guide and licensing
page for provenance and component terms.

The repository retains local Xcode smoke-test fixtures under
`tests/xcode-fixtures/`. Generated build output and caches are not part of this
source snapshot.
