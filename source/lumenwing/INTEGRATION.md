# Lumenwing upstream

Based on Lumenwing by preinfection (https://github.com/preinfection/lumenwing).

The upstream source is preserved at the commit in UPSTREAM-COMMIT.
See LICENSE for attribution and third-party terms. Its WSL kernel,
launchd and XPC implementations depend on Linux process and filesystem
semantics. They cannot be loaded as macOS libraries. Hao continues to use
native macOS services. The upstream tree is available for porting individual
components. No Windows or Linux service stub is enabled in the host runtime.

The existing Hao Unicorn leaf adapter can be bundled by setting
`HAO_UNICORN_PREFIX` to a macOS x86_64 Unicorn installation when building
the release. The release script copies and signs the library and adapter.
The installer checks both files against the selected payload. Hao loads
the adjacent adapter automatically when present. Set
`INTEL_HAO_BUNDLED_UNICORN=0` to disable it.

This adapter executes admitted register-only instructions. It does not
implement Lumenwing's Linux kernel or its Dynarmic backend.

## Experimental native Dynarmic adapter

A macOS x86_64 port can be built with `scripts/fetch-dynarmic-source.sh`
and `scripts/build-lumenwing-dynarmic.sh`. The latter requires CMake,
Boost headers, and Unicorn headers. Set BOOST_ROOT, CMAKE, DYNARMIC_SOURCE
and UNICORN_INCLUDE to override local paths. Dynarmic is pinned to
a46601580d5512d324104f985b5f0209dc980ddc. The build script adapts the
upstream shim for Darwin and keeps upstream sources unmodified.

The resulting plugin passed a two-instruction register-only smoke test.
Set HAO_DYNARMIC_PLUGIN_DIR to the generated plugin directory when building
a Hao release with HAO_UNICORN_PREFIX. The installer preserves both
libraries. Set INTEL_HAO_BUNDLED_DYNARMIC=1 to opt in at runtime.
The existing reference comparison remains mandatory. This adapter currently
participates in the interpreter leaf path; JIT blocks and native process
routing still belong to Hao. Full Xcode builds and concurrent exception
handling have not been validated for this backend. It is not a replacement
for macOS XPC or CoreSimulator.
