# Hao integration

## Upstream source

- Repository: <https://github.com/lythka/hao-runtime>
- Base commit: see `patches/hao-runtime/BASE_COMMIT`.
- License: MIT; full license text is in `third_party/licenses/hao-runtime-MIT.txt`.
- Local modifications: `patches/hao-runtime/xcode27-tahoe.patch`.

The patch is a reviewable delta, not a copy of the complete Hao project. The
installer checks out the pinned base before applying it.

## What embedding must cover

Xcode's main executable is universal, so the installer uses Hao's
`--translate --in-place` mode for its existing x86_64 slice. Other
ARM-only executables in Xcode's bundle, including helper and XPC executables,
must be found by `hao-embed --scan` and embedded individually. Each stub must
load Hao from a path inside the Xcode bundle, not from a developer's checkout
or the system's `/usr/lib/hao`.

The x86_64 or x86_64h dyld cache of the target macOS release helps Hao determine
which native dependencies to link into each stub. The cache's UUID should be
recorded in the installation log. Neither the cache nor its subcache files are
redistributed.

## Build inputs and alternatives

1. Apple's Command Line Tools already installed on the host.
2. Xcode 26 selected as the build toolchain, if installed.
3. Stop with a clear message if neither provides a suitable Apple clang and
   macOS SDK. The installer must not download a random LLVM build as a fallback.

The Hao build target is macOS 26. The initial prototype uses `make` and the
local SDK; it does not install HaoExec, patch the System volume, change SIP,
change NVRAM, or spoof hardware identity.

## Runtime dependencies still to solve

The working experiment has used an explicitly supplied guest ARM64 libc++
file through Hao's `HAO_TEST_GUEST_LIBCXX` development override. That file is
not included here. A distributable installer needs a documented, lawful way
to obtain the needed guest runtime locally from the user's own Apple software,
or the override must be removed after the upstream Hao path works. Do not copy
NullMoth build outputs, Apple OS libraries, or caches into the public repo.

## Current implementation steps

End users receive prebuilt Hao artifacts from a versioned GitHub Release and
verify the checked-in SHA-256 manifest. They do not compile Hao. Maintainers
use `scripts/build-hao-release.sh` to build Hao from the pinned source, apply
the patch, generate the supported skeleton set and package the release.

At install time, the embedder fills a matching skeleton with bytes from the
user's own Xcode files. The skeleton set contains no Apple executable bytes;
it is invalid for any Xcode build, Tahoe build or shared-cache UUID that does
not match its manifest. A local-linker fallback is separate and requires the
target machine's matching shared cache and Apple linker.

The embedding and launcher scripts are prototype automation; inspect their
code and `docs/STATUS.md` before running them. No end-to-end installation has
passed yet.

