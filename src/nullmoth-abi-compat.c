/*
 * NullMoth xlat2's standalone weak-import ABI bridge.
 *
 * These weak fallbacks mirror the optional hooks used by NullMoth's own
 * shim_comp.c and interp/host_facts.c. Hao loads this tiny x86_64 image into
 * the global namespace before an xlat2 provider so dyld can coalesce those
 * weak imports. This is a compatibility ABI layer; the optional a2x_* hooks
 * remain conservative no-ops unless a future Hao integration implements
 * their semantics explicitly.
 */
#include <dlfcn.h>
#include <stdint.h>

__attribute__((weak)) const unsigned long long *const __arm2x86_fixups_blob = 0;
__attribute__((weak)) __thread unsigned long __arm2x86_rfall[31];

__attribute__((weak)) int __arm2x86_sig_door(const char *name, unsigned long target,
        unsigned long *xs, unsigned char *vs, unsigned long sp)
{
    (void)name; (void)target; (void)xs; (void)vs; (void)sp;
    return 0;
}

__attribute__((weak)) int __arm2x86_sig_is_fixed(const char *name)
{
    (void)name;
    return 0;
}

__attribute__((weak)) int a2x_native_loader_call(unsigned long target, unsigned long *xs)
{
    (void)target; (void)xs;
    return 0;
}

__attribute__((weak)) unsigned char *a2x_pg_sealed;
__attribute__((weak)) unsigned long a2x_alias_delta;

__attribute__((weak)) void *a2x_native_imp_plan(unsigned long target, unsigned long selector)
{
    (void)target; (void)selector;
    return 0;
}

__attribute__((weak)) void a2x_call_native_imp(unsigned long target, void *plan)
{
    (void)target; (void)plan;
}

__attribute__((weak)) int a2x_swift_stack_prepare(const char *name, unsigned long target,
        const unsigned long *xs, const unsigned char *vs, unsigned long armsp, unsigned char *out)
{
    (void)name; (void)target; (void)xs; (void)vs; (void)armsp; (void)out;
    return 0;
}

__attribute__((weak)) const char *a64_native_name(unsigned long address)
{
    Dl_info info;
    return dladdr((const void *)(uintptr_t)address, &info) && info.dli_sname ? info.dli_sname : 0;
}
