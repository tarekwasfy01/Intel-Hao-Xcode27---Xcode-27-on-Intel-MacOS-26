# Homebrew cask

The cask lives in this repository; no separate tap repository is required.
It installs the signed and notarized installer PKG. The installer then fetches
and prepares Xcode and the Hao payload.

```sh
brew tap --custom-remote=https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26.git \
  tarekwasfy01/intel-hao-xcode27
brew install --cask tarekwasfy01/intel-hao-xcode27/intel-hao-xcode27
```

The cask URL uses GitHub's `releases/latest/download` redirect and a fixed
asset name. Every installer release intended for Homebrew must include the
versioned PKG plus a byte-identical copy named
`Intel-Hao-Xcode27-Installer-latest-DeveloperID.pkg`. GitHub then redirects
the cask to the alias attached to its latest non-prerelease release. Homebrew
uses `sha256 :no_check` because the bytes behind this mutable URL change with
each release; the package itself remains Developer ID signed and notarized.
After a new release is published, users run `brew update` and
`brew upgrade --cask intel-hao-xcode27` to fetch it.

The cask is Intel-only. It installs the installer app in `/Applications`;
removing the cask removes that app and its package receipt. It leaves installed
Xcode bundles and the user's support caches alone.
