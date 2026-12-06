
#include <dlfcn.h>
#include <stdint.h>

extern void *const __arm2x86_rfcallees[];
extern const unsigned long __arm2x86_rfcallees_n;

/* Keep this image-local: different translated dylibs have distinct guest
 * return-fallthrough tables and must not coalesce through a process-global
 * weak fallback. */
int a64_is_rf_callee(unsigned long addr) {
    for (unsigned long k = 0; k < __arm2x86_rfcallees_n; k++)
        if ((unsigned long)(uintptr_t)__arm2x86_rfcallees[k] == addr) return 1;
    return 0;
}

__attribute__((weak)) const char *a64_native_name(unsigned long addr) {
    Dl_info in;

    if (!dladdr((const void *)(uintptr_t)addr, &in) || !in.dli_sname) return 0;
    return in.dli_sname;
}

__attribute__((weak)) __thread unsigned long __arm2x86_rfall[31];

__attribute__((weak)) int __arm2x86_sig_door(const char *name, unsigned long target,
        unsigned long *xs, unsigned char *vs, unsigned long sp) {
    (void)name; (void)target; (void)xs; (void)vs; (void)sp;
    return 0;
}

__attribute__((weak)) int a2x_native_loader_call(unsigned long target,unsigned long *xs) {
    (void)target;(void)xs;return 0;
}

__attribute__((weak)) int __arm2x86_sig_is_fixed(const char *name) {
    (void)name; return 0;
}

__attribute__((weak)) unsigned char *a2x_pg_sealed;
__attribute__((weak)) unsigned long a2x_alias_delta;

__attribute__((weak)) void *a2x_native_imp_plan(unsigned long target, unsigned long selector) {
    (void)target; (void)selector; return 0;
}

__attribute__((weak)) void a2x_call_native_imp(unsigned long target, void *plan) {
    (void)target; (void)plan;
}

__attribute__((weak)) int a2x_swift_stack_prepare(const char *name, unsigned long target,
        const unsigned long *xs, const unsigned char *vs, unsigned long armsp, unsigned char *out) {
    (void)name; (void)target; (void)xs; (void)vs; (void)armsp; (void)out;
    return 0;
}
