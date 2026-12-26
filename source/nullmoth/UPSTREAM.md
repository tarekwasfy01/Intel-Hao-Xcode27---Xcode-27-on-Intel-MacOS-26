# NullMoth ARM translator payload

## Upstream comparison — 2026-12-25

Liberator Beta 12 (`3c1fa1ea494ca7741d9ece97d4ffa7e58b7acce8`, 2026-12-16)
was freshly cloned and compared. Its current `source/translator` and upstream
license/notices are vendored under `source/nullmoth-liberator-beta12/` for
source review.
Selected fixes already present in the active provider include one-slice FAT
Mach-O detection, weak-import/fixup parsing, and handling SDK-unavailable C
symbols when determining x86 symbol aliases. The active `lib/arm2x86` remains
the tested, complete offline provider snapshot with the Intel-Hao absolute
dependency-closure patch.

The Beta 12 translator tree is not a drop-in replacement: it imports helper
modules (`split_fns`, `abi_scan`, and `eh`) that are not in its published
`source/translator` directory, while the active offline package carries its
own versions, runtime shims, and provider interface. The full Beta 12 translator
has therefore been preserved for review but is not selected by the installer
until those interfaces and the resulting provider are tested end to end.
This avoids silently replacing the working provider with an incomplete source
set. Upstream license and notices are retained beside the snapshot.


- Project: [NullMoth Liberator](https://github.com/nullmoth/liberator)
- Component: `nm-arm` / `arm2x86`
- Imported payload version: `2.7.0`
- Upstream license: PolyForm Noncommercial License 1.0.0; see `LICENSE`.
- Dependency notices: `NOTICE` and `licenses/`.

This directory is the editable translator snapshot used by the installer.
It contains the translator source and the pinned prebuilt x86_64 LLVM tools.
The installer invokes the Python 3 interpreter and Mach-O tools available
from Xcode or Command Line Tools on the target Mac.

## Editing and rebuilding

- Start with `lib/arm2x86/xlat2.py` for image loading, dependency rebasing,
  lifting, and linking. Its sibling Python modules, C/C++ shims and
  `interp/` sources are part of the same snapshot.
- The project scripts `scripts/prepare-nullmoth-provider.sh` and
  `scripts/translate-full.sh` invoke this source directly in a repository
  checkout. The installer builder copies the directory into
  `Contents/Resources/InstallerPayload/upstream/nullmoth`.
- Refresh the affected entries in `SHA256SUMS` after source edits and rebuild
  the installer app. Published providers are keyed by the original input
  image hash and the metadata format. Build with a fresh
  `HAO_NULLMOTH_CACHE` when testing translator changes against previously
  translated inputs.

## Intel-Hao local change

`lib/arm2x86/xlat2.py` has an opt-in dependency-closure change documented in
`INTEL-HAO-PATCH.md`. It allows the Simulator `simctl` experiment to include
absolute ARM-only dylib dependencies (for example CoreSimulatorUtilities) in
the same NullMoth bundle, while leaving any dependency with an x86_64 slice to
the native host. The feature is off unless
`ARM2X86_TRANSLATE_ABS_ARM64_DEPS=1` is set. This does not adapt NullMoth output
to Hao's cache format, replace Apple system files, or establish launchd/XPC
service compatibility.

`SHA256SUMS` records the bundled payload hashes; the `xlat2.py` entry reflects
the Intel-Hao-modified file. The original source version remains identified by
`VERSION`; this repo does not claim an upstream commit hash for the local
package snapshot.

## Earlier upstream comparison (2026-12-05)

The public Liberator repository was reviewed at commit `ea74e99` (Beta 8). Its
2.7.2 changelog describes exception-continuation and older-DWARF fixes for the
live interpreter. They are not a drop-in update for this repository's separate
offline `xlat2` translator. The reviewed upstream `source/translator/xlat2.py`
still documents exception unwinding through translated frames as unsupported
and its compact-unwind parser still does not read DWARF-mode LSDA. Keep the
simctl output marked experimental until an AOT-specific exception bridge is
implemented and demonstrated.

## Local function boundary recovery

The local xlat2 fallback can now recover dylib function boundaries from text
symbols and direct calls when both LC_FUNCTION_STARTS and LC_MAIN are absent.
It still rejects an image with no recoverable boundaries. The
AccessibilitySupport reexport shim exercised this rejection in the local
provider test. No provider was published for it. SHA256SUMS covers the modified
file. This recovery requires further execution testing before release.
