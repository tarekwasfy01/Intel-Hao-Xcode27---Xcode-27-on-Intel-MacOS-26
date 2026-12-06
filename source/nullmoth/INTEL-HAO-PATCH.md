# Intel-Hao `xlat2.py` integration change

The bundled `xlat2.py` has two opt-in changes in `resolve_dep` and the
dependency loop:

1. If `ARM2X86_TRANSLATE_ABS_ARM64_DEPS=1`, an absolute Mach-O dependency path
   is resolved directly when the file exists.
2. The closure only translates an absolute dependency that contains an ARM64
   slice and lacks an x86_64 slice. Universal host frameworks remain native.

This covers category-bearing private frameworks referenced by an ARM-only
Simulator host binary. In the first `simctl list runtimes` attempt, the
translated main binary had not loaded CoreSimulatorUtilities, so Objective-C
could not find `sim_NonNullUTF8String`. The closure now places
CoreSimulatorUtilities and its ARM-only dependent images in NullMoth's own
translated bundle. The first closure link exposed a missing 24-byte
`NSHashEnumerator` indirect-result bridge. The local patch adds the AAPCS64
x8-result adapter alongside the upstream `NSEnumerateMapTable` adapter. That
allowed the full output to link and run `simctl --version`.

The next run exposed an Objective-C registration-order bug: categories in one
translated image can target classes defined in another image. The local patch
now registers classes for all images first, then resolves cross-image class
references and installs categories. This removed the `unknown class` abort.
The real `list runtimes` path now proceeds into `SimServiceContext`, but throws
while connecting to CoreSimulatorService. The CLI alone is not enough: the
separately translated XPC service still needs a launchd-compatible identity,
entitlements, dependency closure, and supported start path. The current output
is experimental and must not replace or register a system service.

The experimental simulator translation and the provider builder set the
environment variable for their own xlat2 runs. In
`lib/arm2x86/interp/host_facts.c`, the provider's
`a64_is_rf_callee` implementation is image-local. This keeps simultaneous
providers from consulting each other's return-fallthrough tables.
