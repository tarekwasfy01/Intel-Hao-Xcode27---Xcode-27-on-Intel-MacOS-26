# Repository metadata

- Repository: `tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26`
- Project name: **Intel-Hao-Xcode27 — Xcode 27 on Intel macOS 26 Tahoe**
- Default branch: `main`
- Release state: experimental Alpha; do not publish a release before the USB
  acceptance test and Developer ID signing/notarization.

The repository contains the installer, the integrated Hao tree, the editable
NullMoth translator, the optional helper sources, and the maintainer build
scripts. Keep Apple Xcode, Apple packages,
SDKs, runtimes, restore images, dyld shared caches, user logs, crash reports,
credentials, and signing keys out of Git and release artifacts. The compiled
Hao payload is versioned independently from the editable source and pinned by
digest in the corresponding installer manifest.

The report indexing action ships as
[`docs/examples/process-xcode-report.yml`](examples/process-xcode-report.yml).
To activate it, copy it to `.github/workflows/process-xcode-report.yml` and
commit it with a GitHub identity allowed to manage Actions workflows.
