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

`xcodes` is an independent open-source downloader. If it is not already
installed, the installer downloads the pinned upstream release into the user's
Application Support folder, checks the published SHA-256, and verifies its
code signature. The installer does not build or modify the xcodes binary.
Keep its upstream [MIT license](https://github.com/XcodesOrg/xcodes/blob/main/LICENSE)
notice available to users.

## Contributions and logs

Do not commit Xcode archives, `.app` bundles, package payloads, caches,
developer credentials, provisioning profiles, private keys, crash reports, or
unredacted support logs. Before opening an issue or pull request, remove
usernames, personal paths, Apple IDs, device identifiers, project names and
tokens.

