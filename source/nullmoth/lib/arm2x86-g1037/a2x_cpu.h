
#ifndef A2X_CPU_H
#define A2X_CPU_H
#include <stddef.h>
#include <stdint.h>

#define A2X_CPU_MSGRING 64
struct a2x_msgrec { void *sel, *rcls, *start; const void *rcv; int super; };

struct a2x_cpu {
    struct a2x_cpu *self;

    unsigned long *sp;
    unsigned long *xr;
    unsigned char *rf;
    unsigned long *native_target;
    unsigned long *interp_target;
    unsigned char *native_hint, *native_swift, *async_carry;

    unsigned msgring_n;
    struct a2x_msgrec msgring[A2X_CPU_MSGRING];
};

#ifdef __cplusplus
extern "C" {
#endif
extern unsigned long __arm2x86_cpu_key;
struct a2x_cpu *__arm2x86_cpu_slow(void);
#ifdef __cplusplus
}
#endif

static inline __attribute__((always_inline)) struct a2x_cpu *a2x_cpu(void) {
#if defined(__x86_64__)
    const unsigned long k = __arm2x86_cpu_key;
    struct a2x_cpu *c = 0;
    if (__builtin_expect(k != 0, 1)) __asm__("movq %%gs:(,%1,8), %0" : "=r"(c) : "r"(k));
    if (__builtin_expect(c != 0, 1)) return c;
#endif
    return __arm2x86_cpu_slow();
}
#define A2X_SP(c)   (*(c)->sp)
#define A2X_XR(c)   ((c)->xr)
#define A2X_RF(c)   ((c)->rf)
#define A2X_CRX(c, i) (((uint64_t *)(c)->rf)[i])
#define A2X_CRV(c, j) ((c)->rf + 80 + 16 * (j))

struct a2x_cpu_v2 {
    struct a2x_cpu_v2 *self;
    unsigned long sp;
    unsigned long fpcr;
    unsigned long native_target;
    unsigned long interp_target;
    unsigned char native_hint, native_swift, async_carry, pad0[5];
    unsigned long pad1[2];
    unsigned long xr[96] __attribute__((aligned(16)));
    unsigned char rf[208] __attribute__((aligned(16)));
};
_Static_assert(offsetof(struct a2x_cpu_v2, sp) == 8, "v2 sp");
_Static_assert(offsetof(struct a2x_cpu_v2, fpcr) == 16, "v2 fpcr");
_Static_assert(offsetof(struct a2x_cpu_v2, native_target) == 24, "v2 native_target");
_Static_assert(offsetof(struct a2x_cpu_v2, interp_target) == 32, "v2 interp_target");
_Static_assert(offsetof(struct a2x_cpu_v2, native_hint) == 40, "v2 hints");
_Static_assert(offsetof(struct a2x_cpu_v2, xr) == 64, "v2 xr");
_Static_assert(offsetof(struct a2x_cpu_v2, rf) == 832, "v2 rf");
#endif
