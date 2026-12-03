# Licensing and distribution

## This repository

Original installer, launcher and documentation code is MIT-licensed. Hao
remains an upstream MIT project; this repository carries only a patch and
includes Hao's license notice.

## Apple software

This repository does not contain Xcode, macOS installers, internal Xcode
packages, SDKs, simulator runtimes, dyld shared caches, or Apple frameworks.
Users obtain Xcode through Apple's authenticated developer download flow.
Installer automation must not publish these Apple files or repack them into
GitHub releases.

## Other tools

`xcodes` and `ipsw` are independent open-source tools. A release package may
include their unmodified, pinned prebuilt binaries to avoid Homebrew and
per-machine tool downloads. Preserve upstream licenses and record source
versions and SHA-256 hashes in the release materials. `xcodes` uses Apple's
authenticated Xcode download flow; `ipsw` performs ranged extraction from
Apple's restore image. Neither Apple software nor Apple cache files may be
bundled or redistributed by this project. Keep the upstream [xcodes MIT
license](https://github.com/XcodesOrg/xcodes/blob/main/LICENSE) and the
`ipsw` MIT license available to users.

## Contributions and logs

Do not commit Xcode archives, `.app` bundles, package payloads, caches,
developer credentials, provisioning profiles, private keys, crash reports, or
unredacted support logs. Before opening an issue or pull request, remove
usernames, personal paths, Apple IDs, device identifiers, project names and
tokens.

