# Alternative CPU backends

The optional upstream candidate is Unicorn, reviewed at commit
`7c5db94191defc1e04a4f66f4eb1220903cba837`.
Its source was cloned separately for inspection. It is not part of the installer.

An experimental adapter lives in
`source/hao-runtime/experimental/unicorn_leaf.c`. It transfers integer
registers and flags for bounded sequences of selected register instructions.
It rejects memory and branch instructions and commits state only after
successful execution. The standalone smoke test passed with Unicorn 2.1.4
on Intel macOS, including flag updates and rejection of memory instructions.
Run `/bin/bash scripts/build-unicorn-leaf-smoke.sh /path/to/unicorn` with
the package directory containing `include` and `lib`.
Hao can load the experimental plugin in its interpreter path when
`INTEL_HAO_UNICORN_LEAF` points to its absolute path. Build it with
`/bin/bash scripts/build-unicorn-leaf-plugin.sh /path/to/unicorn`.
Unsupported instructions fall back to the Hao interpreter. The JIT path
continues to use Hao. The plugin and its library must remain available at
their build paths. Loading may be restricted by process library validation.

The Hao runtime and plugin build succeeded locally. The standalone smoke
passed. Full Xcode execution with the plugin has not been validated.
The adapter now reuses an engine per thread and invalidates translated code
after writing each instruction. This remains intended for diagnosis and
limited experiments. The direct `actool` and `ibtool` version probes timed
out after 20 seconds each with the adapter enabled. The small guest smoke
still passed. The full Xcode workload remains unverified.

## Optional race

Set `INTEL_HAO_UNICORN_LEAF` to the plugin path and
`INTEL_HAO_UNICORN_RACE=1` to run eligible interpreter instructions on
isolated CPU state in Hao and Unicorn. The first successful result is
committed. After a five millisecond wait, or when both workers fail, Hao
uses its normal interpreter. Only one race may remain active at a time.
Workers that exceed the deadline can continue until they return. The race
creates threads per instruction and is expensive. It does not cover JIT
blocks, memory operations or native calls. `INTEL_HAO_UNICORN_TRACE=1`
reports the first winner.

## Additional sources

Arm2x86 was cloned at `6b24c8687673562d598fd7654ec5fe5055dce285`.
Its Linux Makefile build failed on macOS because of `asm/prctl.h` and
ELF assembly directives. Porting the host interfaces and assembly is required.
It is not linked into Hao.

Remill was cloned at `66c488c9911fd9b368e4d0c9647d74239f8bba8b`.
It lifts instructions to LLVM bitcode. Its build requires LLVM and CMake.
It is not linked into Hao. Both clones are in the local `.work` directory.

NullMoth remains available through the existing library provider mechanism.
It cannot repair an individual failed instruction at the race boundary.

## Integration boundary

Unicorn exposes CPU execution, register access and memory mapping through
`include/unicorn/unicorn.h`. Hao owns Mach-O loading, dyld cache mapping,
Objective-C and Swift bridges, native calls, callbacks, and exception handling.
An emulator cannot replace those services by loading its library.

A possible experimental backend would execute bounded AArch64 blocks and
return register state to Hao at native call and callback boundaries. It needs
explicit handling of shared memory, executable page changes, ARM64e pointer
authentication, thread state, signals and synchronization. Switching engines
mid-block requires a complete state transfer. Start with isolated leaf
functions and keep Hao as the default until equivalent behavior is demonstrated.

QEMU TCG provides another CPU translation implementation. QEMU user mode
depends on supported operating system interfaces and does not provide a drop-in
macOS Mach-O process runtime for this project.

Review the upstream license files before redistributing any compiled library.
The existing Hao and NullMoth paths remain independent.

Sources

- https://github.com/unicorn-engine/unicorn
- https://www.qemu.org/docs/master/about/emulation.html

## Multiple experimental leaf backends

`INTEL_HAO_CPU_BACKENDS` accepts up to four colon-separated absolute
paths to trusted local dylibs exporting
`int hao_cpu_leaf(hao_cpu *, const uint32_t *, size_t)`.
The existing Unicorn adapter exports this entry point. Backends must reject
unsupported instructions without modifying state, operate only on the supplied
CPU copy, and return 1 for success or 0 for failure. The dispatcher currently
admits only the register instruction classes in `unicorn_leaf.h`.
With `INTEL_HAO_UNICORN_RACE=1`, Hao and the configured adapters race.
Without it, the first loaded adapter is used with Hao fallback.

This is an experimental interface, not a general Xcode translator. Plugins
execute native code in the Hao process. A faulty plugin can crash or corrupt
the process, and first completion does not establish semantic equivalence.
The second copy of the Unicorn adapter in the smoke test exercises dispatch
to multiple configured entries, not a second independent translator.

## Reference validation

Before committing a plugin result, Hao now executes the instruction on a
separate reference state and checks integer registers, PC, NZCV and all
remaining CPU fields. Mismatches are rejected and reported once. This
validation adds work and makes the experimental race unsuitable as a speed
benchmark. It cannot contain a native plugin crash or external side effect.

## Backend selection

Configured leaf backends participate in first valid result selection by
default. Set `INTEL_HAO_BACKEND_MODE=serial` to try them in order instead.
The optional `hao_cpu_leaf_eligible(uint32_t)` entry point filters instructions
before any race threads are started. Hao always remains available as fallback.
The older `INTEL_HAO_UNICORN_RACE=0` setting also selects serial mode when the
new setting is absent.

This selection covers register-only interpreter operations. Hao JIT blocks and
NullMoth library providers use separate loading paths. Running arbitrary
functions twice can duplicate file writes, callbacks and other side effects,
so those paths are not raced. Browser tasks have network latency and the local
Hao result will commonly arrive first.

## Bundled integer backend

The release build includes an independent native adapter for ADD/SUB immediate
and shifted register forms, logical shifted register forms, and MOVN/MOVZ/MOVK.
Set `INTEL_HAO_INTEGER_LEAF=1` to opt in and
`INTEL_HAO_BACKEND_TRACE=1` to log the loaded path. It is disabled by default
because reference validation and per-instruction racing can cost more than
the operation itself. It never handles memory, branches or native calls.
Run `/bin/bash scripts/test-integer-leaf-plugin.sh` after building Hao.
The test compares 100,000 generated instructions with Hao's interpreter.
