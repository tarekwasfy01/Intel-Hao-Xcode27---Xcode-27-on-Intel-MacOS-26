# x86Sim and Simbox port assessment

Status: architecture review only; neither upstream has been copied, built, or
integrated into the installer.

## Findings

### x86Sim

x86Sim runs Apple's arm64 simulator runtimes on Linux. Its architecture is not
just a CPU translator: it combines a Linux-hosted Darling environment, a
Mach/XNU compatibility layer, `launchd_sim`, a dynarmic-based ARM64 JIT, and
replacement host services for display, input, networking, graphics and
cross-process surfaces. The project documents its build as Linux-only and
describes Linux system services and Vulkan in its host architecture.

This is not a drop-in source of macOS x86_64 simulator binaries. Hao translates
ARM Mach-O programs for macOS and integrates with Darwin's loader, frameworks,
signing and XPC. x86Sim's ARM translator is part of an ELF/Linux + Darling
system. Reusing its translator alone would not provide its simulator service
layer, while porting the whole stack would require replacing the Linux system
integration, Darling assumptions, graphics backend and process/service model.
That is a separate simulator implementation, not a practical installer
fallback patch.

The upstream project identifies its source as GPL-3.0-or-later. Keep it as a
separate optional project if it is ever evaluated; do not merge its code into
the MIT-licensed installer/runtime or ship its source as part of that product
without an explicit GPL distribution and compatibility review.

### Simbox

Simbox v0.5.0 (published 2026-12-24) provides an Intel macOS wheel and a
standalone `x86_64-apple-darwin` executable. The release metadata lists these
SHA-256 digests:

| Artifact | SHA-256 |
| --- | --- |
| `simbox-0.5.0-py3-none-macosx_10_12_x86_64.whl` | `7ac851993832ee0031686ca511098f8d6a2838f3a5660228321320863b0d00f4` |
| `simbox-x86_64-apple-darwin` | `bc41cb46b052aafad665ed6a5eaec018f675df33bb8458565606d8aa1084fb23` |

This establishes that Simbox's orchestration/verification CLI can be installed
on Intel macOS. Its Linux simulator backend delegates to x86Sim, while
`mac-native` routes work to a Mac and uses that Mac's native Apple tooling.
The upstream capability table marks both `mac-native` and `linux-x86sim` as
awaiting live sign-off. Simbox does not translate Mach-O code and does not
provide a replacement CoreSimulator service for this Xcode installation.
Running its macOS wheel locally therefore still depends on the host's current
CoreSimulator behavior; routing work to another Mac is a separate, optional
workflow requiring a configured Simbox console and paired worker.

Simbox is MIT-licensed. A future integration can offer it as a separate,
optional test-orchestration component, with the upstream license and pinned
artifact digest retained. It must not be presented as a local simulator fix.
The current assessment did not download, execute, or bundle either binary, and
no backend was tested against this Xcode installation.

## Recommended architecture for this project

1. Keep Hao's Xcode embedding path responsible for ARM-only and universal
   executable process images inside Xcode. This is the path used by
   `xcodebuild`, asset compilers, Swift tools and other bundled programs.
2. Keep NullMoth as a separate, opt-in provider for translated libraries only
   where its ABI and export coverage are validated. It does not replace
   process startup, XPC service identity, or CoreSimulator's host services.
3. Treat Simulator as its own subsystem. A local macOS x86_64 port would need
   to make the actual CoreSimulator host-service graph work or implement a
   Darwin-native simulator service layer. Neither x86Sim's Linux stack nor
   Simbox's orchestration layer supplies that port.
4. If a separate simulator backend is explored, prototype it outside the
   installer first and keep backend boundaries explicit. Do not mix its
   binaries or caches with Hao's Xcode stubs or NullMoth provider cache.

## Verification still required

- No x86Sim source or binary was built for macOS x86_64.
- Simbox v0.5.0 publishes a macOS x86_64 wheel and standalone binary with the
  release digests listed above; neither was downloaded or run here.
- No Simbox backend was run against this Mac or this Xcode installation.
- No iOS runtime was installed or booted as part of this review.
- This assessment does not change the current Simulator support status.

## Upstream references

- [x86Sim README](https://github.com/x86sim/x86sim)
- [x86Sim architecture](https://github.com/x86sim/x86sim/blob/main/docs/ARCHITECTURE.md)
- [x86Sim license](https://github.com/x86sim/x86sim/blob/main/LICENSE)
- [Simbox README](https://github.com/anshpay/simbox)
- [Simbox backend limits and status](https://github.com/anshpay/simbox/blob/main/docs/PARITY.md)
- [Simbox license](https://github.com/anshpay/simbox/blob/main/LICENSE)
