
#include "a64_priv.h"

int a64_cond(const a64 *s, unsigned c) {
    int r;
    switch (c >> 1) {
    case 0: r = fZ(s); break;
    case 1: r = fC(s); break;
    case 2: r = fN(s); break;
    case 3: r = fV(s); break;
    case 4: r = fC(s) && !fZ(s); break;
    case 5: r = fN(s) == fV(s); break;
    case 6: r = fN(s) == fV(s) && !fZ(s); break;
    default: r = 1; break;
    }

    if ((c & 1) && c != 15) r = !r;
    return r;
}

uint64_t a64_awc(a64 *s, uint64_t a, uint64_t b, unsigned carry, int sf, int flags) {
    if (sf) {
        unsigned __int128 u = (unsigned __int128)a + (unsigned __int128)b + carry;
        uint64_t r = (uint64_t)u;
        if (flags) setf(s, (int)(r >> 63), r == 0, (int)(u >> 64), (int)((~(a ^ b) & (a ^ r)) >> 63));
        return r;
    }
    uint32_t A = (uint32_t)a, Bv = (uint32_t)b;
    uint64_t u = (uint64_t)A + Bv + carry;
    uint32_t r = (uint32_t)u;
    if (flags) setf(s, (int)(r >> 31), r == 0, (int)(u >> 32), (int)((~(A ^ Bv) & (A ^ r)) >> 31));
    return r;
}

int a64_bitmask(unsigned N, unsigned imms, unsigned immr, int sf, uint64_t *wmask) {
    unsigned x = (N << 6) | (~imms & 0x3f);
    if (!x) return 0;
    int len = 31 - __builtin_clz(x);
    if (len < 1) return 0;
    if (!sf && N) return 0;
    unsigned esize = 1u << len, levels = esize - 1, S = imms & levels, R = immr & levels;
    if (S == levels) return 0;
    uint64_t emask = esize == 64 ? ~0ULL : ((1ULL << esize) - 1);
    uint64_t welem = (S + 1) == 64 ? ~0ULL : ((1ULL << (S + 1)) - 1);
    uint64_t e = R ? (((welem >> R) | (welem << (esize - R))) & emask) : welem;
    uint64_t w = 0;
    for (unsigned k = 0; k < 64; k += esize) w |= e << k;
    *wmask = sf ? w : (uint64_t)(uint32_t)w;
    return 1;
}

uint64_t a64_shift(uint64_t v, unsigned type, unsigned amt, int sf) {
    unsigned d = sf ? 64 : 32;
    v = trw(v, sf);
    amt &= d - 1;
    if (!amt) return v;
    switch (type) {
    case 0: return trw(v << amt, sf);
    case 1: return sf ? (v >> amt) : (uint64_t)((uint32_t)v >> amt);
    case 2: return sf ? (uint64_t)((int64_t)v >> amt)
                      : (uint64_t)(uint32_t)((int32_t)(uint32_t)v >> amt);
    default: return sf ? ((v >> amt) | (v << (64 - amt)))
                       : (uint64_t)(uint32_t)(((uint32_t)v >> amt) | ((uint32_t)v << (32 - amt)));
    }
}

uint64_t a64_extend(uint64_t v, unsigned option, unsigned sh) {
    switch (option) {
    case 0: v = (uint8_t)v; break;
    case 1: v = (uint16_t)v; break;
    case 2: v = (uint32_t)v; break;
    case 3: break;
    case 4: v = sx(v, 8); break;
    case 5: v = sx(v, 16); break;
    case 6: v = sx(v, 32); break;
    default: break;
    }
    return v << sh;
}

typedef int8_t s8_t; typedef int16_t s16_t; typedef int32_t s32_t; typedef int64_t s64_t;

#define RMW_BODY(T, ST)                                                                     \
    do {                                                                                    \
        T *p = (T *)(uintptr_t)a, x = (T)v, old;                                            \
        switch (op) {                                                                       \
        case 0: old = __atomic_fetch_add(p, x, __ATOMIC_SEQ_CST); break;                    \
        case 1: old = __atomic_fetch_and(p, (T)~x, __ATOMIC_SEQ_CST); break;         \
        case 2: old = __atomic_fetch_xor(p, x, __ATOMIC_SEQ_CST); break;                    \
        case 3: old = __atomic_fetch_or(p, x, __ATOMIC_SEQ_CST); break;                     \
        default: {                                                                          \
            old = __atomic_load_n(p, __ATOMIC_SEQ_CST);                                     \
            T nw;                                                                           \
            do {                                                                            \
                switch (op) {                                                               \
                case 4: nw = (ST)old > (ST)x ? old : x; break;                     \
                case 5: nw = (ST)old < (ST)x ? old : x; break;                     \
                case 6: nw = old > x ? old : x; break;                             \
                default: nw = old < x ? old : x; break;                            \
                }                                                                           \
            } while (!__atomic_compare_exchange_n(p, &old, nw, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST)); \
        }                                                                                   \
        }                                                                                   \
        return (uint64_t)(T)old;                                                            \
    } while (0)

uint64_t a64_rmw(uint64_t a, unsigned n, unsigned op, uint64_t v) {
    switch (n) {
    case 1: RMW_BODY(uint8_t, s8_t);
    case 2: RMW_BODY(uint16_t, s16_t);
    case 4: RMW_BODY(uint32_t, s32_t);
    default: RMW_BODY(uint64_t, s64_t);
    }
}
#undef RMW_BODY

uint64_t a64_swp(uint64_t a, unsigned n, uint64_t v) {
    switch (n) {
    case 1: return __atomic_exchange_n((uint8_t *)(uintptr_t)a, (uint8_t)v, __ATOMIC_SEQ_CST);
    case 2: return __atomic_exchange_n((uint16_t *)(uintptr_t)a, (uint16_t)v, __ATOMIC_SEQ_CST);
    case 4: return __atomic_exchange_n((uint32_t *)(uintptr_t)a, (uint32_t)v, __ATOMIC_SEQ_CST);
    default: return __atomic_exchange_n((uint64_t *)(uintptr_t)a, v, __ATOMIC_SEQ_CST);
    }
}

uint64_t a64_cas(uint64_t a, unsigned n, uint64_t expect, uint64_t nw) {
    switch (n) {
    case 1: { uint8_t e = (uint8_t)expect;
        __atomic_compare_exchange_n((uint8_t *)(uintptr_t)a, &e, (uint8_t)nw, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST); return e; }
    case 2: { uint16_t e = (uint16_t)expect;
        __atomic_compare_exchange_n((uint16_t *)(uintptr_t)a, &e, (uint16_t)nw, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST); return e; }
    case 4: { uint32_t e = (uint32_t)expect;
        __atomic_compare_exchange_n((uint32_t *)(uintptr_t)a, &e, (uint32_t)nw, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST); return e; }
    default: { uint64_t e = expect;
        __atomic_compare_exchange_n((uint64_t *)(uintptr_t)a, &e, nw, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST); return e; }
    }
}

int a64_casp(uint64_t a, unsigned n, uint64_t *e0, uint64_t *e1, uint64_t n0, uint64_t n1) {
    if (n == 4) {
        uint64_t e = ((*e0) & 0xffffffffULL) | ((*e1) << 32);
        uint64_t w = (n0 & 0xffffffffULL) | (n1 << 32);
        int ok = __atomic_compare_exchange_n((uint64_t *)(uintptr_t)a, &e, w, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
        *e0 = (uint32_t)e; *e1 = (uint32_t)(e >> 32);
        return ok;
    }
    unsigned __int128 e = ((unsigned __int128)*e1 << 64) | *e0;
    unsigned __int128 w = ((unsigned __int128)n1 << 64) | n0;
    int ok = __atomic_compare_exchange_n((unsigned __int128 *)(uintptr_t)a, &e, w, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
    *e0 = (uint64_t)e; *e1 = (uint64_t)(e >> 64);
    return ok;
}

static int snan_f(float v) {
    uint32_t u; memcpy(&u, &v, 4);
    return (u & 0x7f800000u) == 0x7f800000u && (u & 0x7fffffu) && !(u & 0x400000u);
}
static int snan_d(double v) {
    uint64_t u; memcpy(&u, &v, 8);
    return (u & 0x7ff0000000000000ULL) == 0x7ff0000000000000ULL
        && (u & 0x000fffffffffffffULL) && !(u & 0x0008000000000000ULL);
}

static float qt_f(float v) { uint32_t u; memcpy(&u, &v, 4); u |= 0x00400000u; memcpy(&v, &u, 4); return v; }
static double qt_d(double v) { uint64_t u; memcpy(&u, &v, 8); u |= 0x0008000000000000ULL; memcpy(&v, &u, 8); return v; }

int a64_fpnan2f(float a, float b, float *out) {
    if (snan_f(a)) { *out = qt_f(a); return 1; }
    if (snan_f(b)) { *out = qt_f(b); return 1; }
    if (__builtin_isnan(a)) { *out = a; return 1; }
    if (__builtin_isnan(b)) { *out = b; return 1; }
    return 0;
}
int a64_fpnan2d(double a, double b, double *out) {
    if (snan_d(a)) { *out = qt_d(a); return 1; }
    if (snan_d(b)) { *out = qt_d(b); return 1; }
    if (__builtin_isnan(a)) { *out = a; return 1; }
    if (__builtin_isnan(b)) { *out = b; return 1; }
    return 0;
}

#define MINMAX(T, SUF)                                                                              \
T a64_vmax##SUF(T a, T b) {                                                                         \
    T n_;                                                                                           \
    if (a64_fpnan2##SUF(a, b, &n_)) return n_;                                                      \
    if (a > b) return a;                                                                            \
    if (a < b) return b;                                                                            \
    return __builtin_signbit(a) ? b : a;                                                            \
}                                                                                                   \
T a64_vmin##SUF(T a, T b) {                                                                         \
    T n_;                                                                                           \
    if (a64_fpnan2##SUF(a, b, &n_)) return n_;                                                      \
    if (a < b) return a;                                                                            \
    if (a > b) return b;                                                                            \
    return __builtin_signbit(a) ? a : b;                                                            \
}                                                                                                   \
T a64_vmaxnm##SUF(T a, T b) {                                                                       \
    if (snan_##SUF(a) || snan_##SUF(b)) return a64_vmax##SUF(a, b);     \
    if (__builtin_isnan(a)) return b;                                                               \
    if (__builtin_isnan(b)) return a;                                                               \
    return a64_vmax##SUF(a, b);                                                                     \
}                                                                                                   \
T a64_vminnm##SUF(T a, T b) {                                                                       \
    if (snan_##SUF(a) || snan_##SUF(b)) return a64_vmin##SUF(a, b);                                 \
    if (__builtin_isnan(a)) return b;                                                               \
    if (__builtin_isnan(b)) return a;                                                               \
    return a64_vmin##SUF(a, b);                                                                     \
}
MINMAX(float, f)
MINMAX(double, d)
