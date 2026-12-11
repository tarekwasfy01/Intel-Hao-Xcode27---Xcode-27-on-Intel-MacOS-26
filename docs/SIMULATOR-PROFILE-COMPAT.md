# CoreSimulator profile compatibility experiment

## Finding

The host currently has CoreSimulator 1051.54. Xcode 27 device profiles store
screen dimensions in `Contents/Resources/capabilities.plist` under
`capabilities.ScreenDimensionsCapability`, while this older host parser expects
legacy fields in the adjacent `profile.plist`:

| Legacy field | Value copied from the same Xcode 27 profile |
| --- | --- |
| `mainScreenWidth` | `main-screen-width` |
| `mainScreenHeight` | `main-screen-height` |
| `mainScreenScale` | `main-screen-scale` |
| `mainScreenWidthDPI` | `main-screen-pitch` |
| `mainScreenHeightDPI` | `main-screen-pitch` |

No device profile is borrowed from Xcode 26. The conversion only adds a legacy
field when the current profile provides a positive numeric source value and
does not overwrite a field that is already present.

## Local tool and recovery

`scripts/repair-xcode27-simulator-profile-compat.py` defaults to a read-only
dry run. It is not included in the public installer payload because simulator
support is still unverified.

```sh
/usr/bin/python3 scripts/repair-xcode27-simulator-profile-compat.py
sudo /usr/bin/python3 scripts/repair-xcode27-simulator-profile-compat.py --apply
sudo /usr/bin/python3 scripts/repair-xcode27-simulator-profile-compat.py --restore
```

The system apply/restore modes require CoreSimulator 1051.54, root, and Xcode,
Simulator, CoreSimulatorService, simdiskimaged and simctl to be stopped. Apply
keeps each original `profile.plist` in a dated hidden backup directory and
rolls back files if the operation fails. Restore defaults to the newest such
backup. Use the script's `--profiles-root` option for an isolated fixture; it
does not require root outside the system profile directory.

## Verification state (2026-12-11)

- Dry run found 124 Xcode 27 profiles with one or more missing legacy fields.
- A three-profile temporary copy passed dry-run, apply, field validation and
  restore checks. No system profiles were modified in this verification.
- The active CoreSimulatorService is unhealthy: native `simctl` reports an
  invalid service connection, cannot start simdiskimaged and cannot discover
  runtimes or device types. Passing `--profiles` cannot validate service
  discovery while that service is unavailable.
- Therefore this is a well-tested reversible compatibility transformation,
  not a confirmed simulator or iOS build fix. After applying on a test host,
  restart CoreSimulator and verify native `simctl list devicetypes`, runtime
  discovery, device creation/boot, then an Xcode 27 asset compile and build.

The local orchestrator `scripts/repair-local-intel-simulator.sh` now uses this
same-Xcode profile conversion instead of replacing device profiles with an
Xcode 26 donor set. It still uses the separate Xcode 26.5 framework overlay
for Intel host slices; that overlay remains experimental and excluded from
the public installer.
