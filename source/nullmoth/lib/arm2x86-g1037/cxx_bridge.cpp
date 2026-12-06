
#include <dlfcn.h>
#include "a2x_diag.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
extern "C" __thread unsigned char __arm2x86_rf[208];

#include "a2x_cpu.h"
#define RX(i) A2X_CRX(a2x_cpu(), i)
static void *need(const char *sym) {
    void *p = dlsym(RTLD_DEFAULT, sym);
    if (!p) { fprintf(stderr, "[cxx_bridge] %s not found in the native libc++\n", sym); abort(); }
    return p;
}
struct SV { const char *p; uint64_t n; };

#define SRET_MEMBER(NAME, SYM) extern "C" void NAME(void) { static void *(*f)(void *, void *); \
    if (!f) f = (void *(*)(void *, void *))need(SYM); f((void *)RX(8), (void *)RX(0)); RX(0) = RX(8); }

#define SV_MEMBER(NAME, SYM) extern "C" void NAME(void) { static SV (*f)(void *); \
    if (!f) f = (SV (*)(void *))need(SYM); SV r = f((void *)RX(0)); RX(0) = (uint64_t)r.p; RX(1) = r.n; }
SRET_MEMBER(__arm2x86_cxx_stringbuf_str, "_ZNKSt3__115basic_stringbufIcNS_11char_traitsIcEENS_9allocatorIcEEE3strEv")
SRET_MEMBER(__arm2x86_cxx_ios_getloc, "_ZNKSt3__18ios_base6getlocEv")
SV_MEMBER(__arm2x86_cxx_path_parent_path, "_ZNKSt3__14__fs10filesystem4path13__parent_pathEv")
SV_MEMBER(__arm2x86_cxx_path_stem, "_ZNKSt3__14__fs10filesystem4path6__stemEv")

extern "C" void __arm2x86_cxx_to_string_u(void) {
    static void *(*f)(void *, unsigned);
    if (!f) f = (void *(*)(void *, unsigned))need("_ZNSt3__19to_stringEj");
    f((void *)RX(8), (unsigned)RX(0)); RX(0) = RX(8);
}

extern "C" void __arm2x86_sls_display_get_timing(void) {
    static void (*f)(void *, uint64_t, uint64_t);
    if (!f) { f = (void (*)(void *, uint64_t, uint64_t))dlsym(RTLD_DEFAULT, "SLSDisplayGetTiming");
              if (!f) { fprintf(stderr, "[cxx_bridge] SLSDisplayGetTiming not found in SkyLight\n"); abort(); } }
    f((void *)RX(8), RX(0), RX(1)); RX(0) = RX(8);
}

#define TO_STRING_X(NAME, SYM, T) extern "C" void NAME(void) { static void *(*f)(void *, T); \
    if (!f) f = (void *(*)(void *, T))need(SYM); f((void *)RX(8), (T)RX(0)); RX(0) = RX(8); }
#define TO_STRING_V(NAME, SYM, T) extern "C" void NAME(void) { static void *(*f)(void *, T); \
    if (!f) f = (void *(*)(void *, T))need(SYM); f((void *)RX(8), *(T *)(__arm2x86_rf + 80)); RX(0) = RX(8); }
TO_STRING_X(__arm2x86_cxx_to_string_i, "_ZNSt3__19to_stringEi", int)
TO_STRING_X(__arm2x86_cxx_to_string_l, "_ZNSt3__19to_stringEl", long)
TO_STRING_X(__arm2x86_cxx_to_string_m, "_ZNSt3__19to_stringEm", unsigned long)
TO_STRING_X(__arm2x86_cxx_to_string_x, "_ZNSt3__19to_stringEx", long long)
TO_STRING_X(__arm2x86_cxx_to_string_y, "_ZNSt3__19to_stringEy", unsigned long long)
TO_STRING_V(__arm2x86_cxx_to_string_f, "_ZNSt3__19to_stringEf", float)
TO_STRING_V(__arm2x86_cxx_to_string_d, "_ZNSt3__19to_stringEd", double)

#include <math.h>
#define RV(j) A2X_CRV(a2x_cpu(), j)
#define SINCOS_D(NAME, S, C) extern "C" void NAME(void) { double x; memcpy(&x, RV(0), 8); double s = S(x), c = C(x); \
    memset(RV(0), 0, 32); memcpy(RV(0), &s, 8); memcpy(RV(1), &c, 8); }
#define SINCOS_F(NAME, S, C) extern "C" void NAME(void) { float x; memcpy(&x, RV(0), 4); float s = S(x), c = C(x); \
    memset(RV(0), 0, 32); memcpy(RV(0), &s, 4); memcpy(RV(1), &c, 4); }
extern "C" double __sinpi(double); extern "C" double __cospi(double); extern "C" float __sinpif(float); extern "C" float __cospif(float);
SINCOS_D(__arm2x86_sincos_stret, sin, cos)
SINCOS_F(__arm2x86_sincosf_stret, sinf, cosf)
SINCOS_D(__arm2x86_sincospi_stret, __sinpi, __cospi)
SINCOS_F(__arm2x86_sincospif_stret, __sinpif, __cospif)

extern "C" void *objc_retain(void *); extern "C" void objc_release(void *);

extern "C" void __arm2x86_objc_retain_xin(void) { RX(0) = (uint64_t)objc_retain((void *)RX(0)); }
extern "C" void __arm2x86_objc_release_xin(void) { uint64_t o = RX(0); objc_release((void *)o); RX(0) = o; }

static void *(*swift_retain_fn(void))(void *) { static void *(*f)(void *); if (!f) f = (void *(*)(void *))need("swift_retain"); return f; }
static void (*swift_release_fn(void))(void *) { static void (*f)(void *); if (!f) f = (void (*)(void *))need("swift_release"); return f; }
extern "C" void __arm2x86_swift_retain_xin(void) { RX(0) = (uint64_t)swift_retain_fn()((void *)RX(0)); }
extern "C" void __arm2x86_swift_release_xin(void) { uint64_t o = RX(0); swift_release_fn()((void *)o); RX(0) = o; }

extern "C" void __arm2x86_cxx_plus_cstr_string(void) {
    static void *(*f)(void *, const char *, const void *);
    if (!f) f = (void *(*)(void *, const char *, const void *))
        need("_ZNSt3__1plIcNS_11char_traitsIcEENS_9allocatorIcEEEENS_12basic_stringIT_T0_T1_EEPKS6_RKS9_");
    f((void *)RX(8), (const char *)RX(0), (const void *)RX(1)); RX(0) = RX(8);
}

#include <typeinfo>
extern "C" unsigned long __arm2x86_cb(unsigned long fn);
extern "C" void __arm2x86_cxa_throw(void *obj, std::type_info *ti, void (*dest)(void *)) {
    dest = (void (*)(void *))__arm2x86_cb((unsigned long)dest);
    static void (*real)(void *, std::type_info *, void (*)(void *));
    if (!real) real = (void (*)(void *, std::type_info *, void (*)(void *)))need("__cxa_throw");

    fprintf(stderr, "[xlat2] C++ exception thrown from translated code: %s\n",
            ti ? (const char *)((uintptr_t)ti->name() & ~(1ULL << 63)) : "?");
    real(obj, ti, dest);
}
