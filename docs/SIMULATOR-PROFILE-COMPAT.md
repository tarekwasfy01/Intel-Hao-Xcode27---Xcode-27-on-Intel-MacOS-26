# CoreSimulator profile compatibility experiment

For normal simulator testing, we recommend the separate
[Xcode 26 workflow](SIMULATOR-WORKAROUND.md). The profile repairs below are
experimental and do not establish Xcode 27 Simulator support.

## Host version selection — 2026-12-15

The installer applies the legacy screen-field migration only to CoreSimulator
1051.54. For 1174.21 and newer, it preserves native profiles and skips the
legacy migration. Preflight, apply, verification and dry-run use the same
policy. Earlier installers could apply the native policy and then incorrectly
verify against legacy fields, reporting missing fields after a successful
no-op. Unrecognized intermediate versions stop safely with a
diagnostic. The native path does not require simulator processes to be idle
because it makes no profile changes. Run
`python3 scripts/tests/test_simulator_profile_policy.py` for policy regression
tests. This check does not establish Simulator boot compatibility.

# CoreSimulator profile compatibility experiment

## Finding

The host currently has CoreSimulator 1051.54. Device profiles can store screen
dimensions in `Contents/Resources/capabilities.plist` under
`capabilities.ScreenDimensionsCapability`; older profile records instead use
`capabilities.displays`. The host parser expects legacy fields in the adjacent
`profile.plist`, so the repair reads both formats:

| Legacy field | Value copied from the same Xcode 27 profile |
| --- | --- |
| `mainScreenWidth` | `main-screen-width` |
| `mainScreenHeight` | `main-screen-height` |
| `mainScreenScale` | `main-screen-scale` |
| `mainScreenWidthDPI` | `main-screen-pitch`, or primary display `hdpi` |
| `mainScreenHeightDPI` | `main-screen-pitch`, or primary display `vdpi` |

No device profile is borrowed from Xcode 26. The conversion only adds a legacy
field when the current profile provides a positive numeric source value. It
accepts both numbers and numeric strings, and replaces only missing or invalid
legacy values; valid existing values are preserved.

## Installer integration and recovery

`scripts/repair-xcode27-simulator-profile-compat.py` defaults to a read-only
dry run and is bundled in the installer. During the single privileged
deployment phase, the installer checks host readiness before touching Xcode,
then applies it before launching Xcode. This only
addresses profile metadata discovery; it does not claim that simulator
runtime installation or device boot works.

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

- The first system run added fields to 124 profiles, and a subsequent run
  reported eight more changed. A follow-up `simctl` pass still reported missing
  fields: those profiles stored dimensions as numeric strings, which the first
  parser did not convert. The helper now parses numeric strings and validates
  existing values rather than trusting key presence. Reapply the corrected
  helper before post-fix verification.
- A two-profile fixture matching the numeric-string Xcode profile schema
  passed dry-run, apply, positive-value validation, zero-pending dry-run and
  restore checks. After restore, the dry-run correctly detects both fixtures
  again.
- Native `simctl` still reports an invalid CoreSimulatorService connection,
  cannot start simdiskimaged and cannot discover runtimes or device types. Its
  log also says it cannot write to the user's CoreSimulator log directory in
  this execution context. Service health therefore remains unverified.
- Therefore this is a fixture-validated reversible compatibility
  transformation, not a confirmed simulator or iOS build fix. After applying,
  restart CoreSimulator and verify native `simctl list devicetypes`, runtime
  discovery, device creation/boot, then an Xcode 27 asset compile and build.

The local orchestrator `scripts/repair-local-intel-simulator.sh` uses this
same-Xcode profile conversion instead of replacing device profiles with an
Xcode 26 donor set. It still uses a separate Xcode 26.5 framework overlay for
Intel host slices; that overlay remains experimental and excluded from the
public installer.

## Further proposals

See [Simulator fallback proposals](SIMULATOR-FALLBACK-IDEAS.md) for GUI routing,
native export/import and alternative workflows.
