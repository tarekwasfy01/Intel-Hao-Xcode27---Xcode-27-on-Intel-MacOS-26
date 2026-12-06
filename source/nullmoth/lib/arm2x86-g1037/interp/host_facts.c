
#include <dlfcn.h>
#include <stdint.h>

extern void *const __arm2x86_rfcallees[];
extern const unsigned long __arm2x86_rfcallees_n;

__attribute__((weak)) int a64_is_rf_callee(unsigned long addr) {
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
