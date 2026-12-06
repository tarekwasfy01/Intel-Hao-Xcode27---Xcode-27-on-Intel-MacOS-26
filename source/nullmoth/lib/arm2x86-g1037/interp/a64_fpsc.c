
#include "a64_priv.h"
#include <math.h>

typedef _Float16 f16;

static inline f16    rh(const a64 *s, int r) { f16 v; memcpy(&v, s->v[r], 2); return v; }
static inline float  rf(const a64 *s, int r) { float v; memcpy(&v, s->v[r], 4); return v; }
static inline double rdd(const a64 *s, int r) { double v; memcpy(&v, s->v[r], 8); return v; }
static inline void   wh(a64 *s, int r, f16 v) { vzw(s, r, &v, 2); }
static inline void   wf(a64 *s, int r, float v) { vzw(s, r, &v, 4); }
static inline void   wd(a64 *s, int r, double v) { vzw(s, r, &v, 8); }

static void fpcmp(a64 *s, double a, double b) {
    if (isnan(a) || isnan(b)) setf(s, 0, 0, 1, 1);
    else if (a == b) setf(s, 0, 1, 1, 0);
    else if (a < b)  setf(s, 1, 0, 0, 0);
    else             setf(s, 0, 0, 1, 0);
}

static uint64_t sat_s(double r, int bits) {
    if (isnan(r)) return 0;
    if (bits == 64) {
        if (r >= 9223372036854775808.0) return (uint64_t)INT64_MAX;
        if (r < -9223372036854775808.0) return (uint64_t)INT64_MIN;
        return (uint64_t)(int64_t)r;
    }
    if (r >= 2147483648.0) return (uint64_t)(uint32_t)INT32_MAX;
    if (r < -2147483648.0) return (uint64_t)(uint32_t)INT32_MIN;
    return (uint64_t)(uint32_t)(int32_t)r;
}
static uint64_t sat_u(double r, int bits) {
    if (isnan(r) || r <= 0.0) return 0;
    if (bits == 64) {
        if (r >= 18446744073709551616.0) return UINT64_MAX;
        return (uint64_t)r;
    }
    if (r >= 4294967296.0) return (uint64_t)UINT32_MAX;
    return (uint64_t)(uint32_t)r;
}

static double rnd(double v, unsigned mode) {
    switch (mode) {
    case 0: return __builtin_roundeven(v);
    case 1: return __builtin_ceil(v);
    case 2: return __builtin_floor(v);
    case 3: return __builtin_trunc(v);
    default: return __builtin_round(v);
    }
}

int a64_fpsc(a64 *s, uint32_t i) {
    unsigned rd = B(i, 4, 0), rn = B(i, 9, 5), rm = B(i, 20, 16), type = B(i, 23, 22);
    int sf = BIT(i, 31);

    if (BIT(i, 29)) return A64_UNDEF;

    if (B(i, 28, 24) == 0x1f) {
        unsigned ra = B(i, 14, 10), o1 = BIT(i, 21), o0 = BIT(i, 15);
        if (sf) return A64_UNDEF;

        int negp = (int)(o0 ^ o1), nega = (int)o1;

        switch (type) {
        case 0: { float a = rf(s, rn), b = rf(s, rm), c = rf(s, ra);
            wf(s, rd, fmaf(negp ? -a : a, b, nega ? -c : c)); return A64_NEXT; }
        case 1: { double a = rdd(s, rn), b = rdd(s, rm), c = rdd(s, ra);
            wd(s, rd, fma(negp ? -a : a, b, nega ? -c : c)); return A64_NEXT; }
        case 3: {
            double a = (double)rh(s, rn), b = (double)rh(s, rm), c = (double)rh(s, ra);
            wh(s, rd, (f16)((negp ? -a : a) * b + (nega ? -c : c))); return A64_NEXT; }
        default: return A64_UNDEF;
        }
    }

    if (B(i, 28, 24) != 0x1e) return A64_UNDEF;

    if (!BIT(i, 21)) {
        unsigned rmode = B(i, 20, 19), opcode = B(i, 18, 16), scale = B(i, 15, 10);
        unsigned fbits = 64 - scale;
        if (!sf && scale < 32) return A64_UNDEF;
        double mul = ldexp(1.0, (int)fbits);
        if (rmode == 0 && (opcode == 2 || opcode == 3)) {
            double v = (opcode == 2
                        ? (double)(sf ? (int64_t)rz(s, rn) : (int64_t)(int32_t)(uint32_t)rz(s, rn))
                        : (double)(sf ? rz(s, rn) : (uint64_t)(uint32_t)rz(s, rn))) / mul;
            if (type == 0) wf(s, rd, (float)v);
            else if (type == 1) wd(s, rd, v);
            else if (type == 3) wh(s, rd, (f16)v);
            else return A64_UNDEF;
            return A64_NEXT;
        }
        if (rmode == 3 && opcode <= 1) {
            if (type == 2) return A64_UNDEF;
            double v = type == 0 ? (double)rf(s, rn) : type == 1 ? rdd(s, rn) : (double)rh(s, rn);
            v = __builtin_trunc(v * mul);
            wz(s, rd, opcode ? sat_u(v, sf ? 64 : 32) : sat_s(v, sf ? 64 : 32), sf);
            return A64_NEXT;
        }
        return A64_UNDEF;
    }

    if (BIT(i, 14) && !B(i, 13, 10)) {
        unsigned opcode = B(i, 20, 15);
        if (sf) return A64_UNDEF;
        if (opcode >= 4 && opcode <= 7) {
            unsigned dt = opcode & 3;
            if (dt == type || dt == 2 || type == 2) return A64_UNDEF;
            double v = type == 0 ? (double)rf(s, rn) : type == 1 ? rdd(s, rn) : (double)rh(s, rn);
            if (dt == 0) wf(s, rd, (float)v);
            else if (dt == 1) wd(s, rd, v);
            else wh(s, rd, (f16)v);
            return A64_NEXT;
        }
#define ONE_SRC(T, RD, WR, ABS_, SQRT_)                                               \
        do { T v = RD(s, rn), r;                                                      \
            switch (opcode) {                                                         \
            case 0x00: r = v; break;                                        \
            case 0x01: r = ABS_(v); break;                                  \
            case 0x02: r = -v; break;                                       \
            case 0x03: r = SQRT_(v); break;                                 \
            case 0x08: r = (T)__builtin_roundeven((double)v); break;       \
            case 0x09: r = (T)__builtin_ceil((double)v); break;            \
            case 0x0a: r = (T)__builtin_floor((double)v); break;           \
            case 0x0b: r = (T)__builtin_trunc((double)v); break;           \
            case 0x0c: r = (T)__builtin_round((double)v); break;           \
            case 0x0e: r = (T)rint((double)v); break;                      \
            case 0x0f: r = (T)nearbyint((double)v); break;                 \
            default: return A64_UNDEF;                                                \
            }                                                                         \
            WR(s, rd, r); return A64_NEXT; } while (0)
        switch (type) {
        case 0: ONE_SRC(float, rf, wf, fabsf, sqrtf);
        case 1: ONE_SRC(double, rdd, wd, fabs, sqrt);
        case 3: ONE_SRC(f16, rh, wh, __builtin_fabsf16, (f16)sqrt);
        default: return A64_UNDEF;
        }
#undef ONE_SRC
    }

    if (BIT(i, 13) && !B(i, 12, 10)) {
        unsigned opcode2 = B(i, 4, 0);
        if (sf || (opcode2 & 7) || type == 2) return A64_UNDEF;
        int zero = (int)BIT(i, 3);
        double a = type == 0 ? (double)rf(s, rn) : type == 1 ? rdd(s, rn) : (double)rh(s, rn);
        double b = zero ? 0.0 : (type == 0 ? (double)rf(s, rm) : type == 1 ? rdd(s, rm) : (double)rh(s, rm));
        fpcmp(s, a, b);
        return A64_NEXT;
    }

    if (BIT(i, 12) && !B(i, 11, 10)) {
        unsigned imm8 = B(i, 20, 13);
        if (sf || B(i, 9, 5)) return A64_UNDEF;

        unsigned sign = BIT(imm8, 7), exp3 = B(imm8, 6, 4), man4 = B(imm8, 3, 0);
        double v = ldexp((double)(man4 + 16) / 16.0, (int)(exp3 ^ 4) - 3);
        if (sign) v = -v;
        if (type == 0) wf(s, rd, (float)v);
        else if (type == 1) wd(s, rd, v);
        else if (type == 3) wh(s, rd, (f16)v);
        else return A64_UNDEF;
        return A64_NEXT;
    }

    switch (B(i, 11, 10)) {
    case 1:
        if (sf || type == 2) return A64_UNDEF;
        if (a64_cond(s, B(i, 15, 12))) {
            double a = type == 0 ? (double)rf(s, rn) : type == 1 ? rdd(s, rn) : (double)rh(s, rn);
            double b = type == 0 ? (double)rf(s, rm) : type == 1 ? rdd(s, rm) : (double)rh(s, rm);
            fpcmp(s, a, b);
        } else {
            unsigned nz = B(i, 3, 0);
            setf(s, (int)BIT(nz, 3), (int)BIT(nz, 2), (int)BIT(nz, 1), (int)BIT(nz, 0));
        }
        return A64_NEXT;

    case 2: {
        unsigned opcode = B(i, 15, 12);
        if (sf) return A64_UNDEF;
#define TWO_SRC(T, RD, WR, MAX_, MIN_, MAXNM_, MINNM_)                                                            \
        do { T a = RD(s, rn), b = RD(s, rm), r;                                       \
            switch (opcode) {                                                         \
            case 0: r = a * b; break;                                                 \
            case 1: r = a / b; break;                                                 \
            case 2: r = a + b; break;                                                 \
            case 3: r = a - b; break;                                                 \
            case 4: r = MAX_(a, b); break;                                           \
            case 5: r = MIN_(a, b); break;                                            \
            case 6: r = MAXNM_(a, b); break;                                           \
            case 7: r = MINNM_(a, b); break;                                            \
            case 8: r = -(a * b); break;                                    \
            default: return A64_UNDEF;                                                \
            }                                                                         \
            WR(s, rd, r); return A64_NEXT; } while (0)
        switch (type) {
        case 0: TWO_SRC(float, rf, wf, a64_vmaxf, a64_vminf, a64_vmaxnmf, a64_vminnmf);
        case 1: TWO_SRC(double, rdd, wd, a64_vmaxd, a64_vmind, a64_vmaxnmd, a64_vminnmd);

        case 3: TWO_SRC(f16, rh, wh, (f16)a64_vmaxd, (f16)a64_vmind, (f16)a64_vmaxnmd, (f16)a64_vminnmd);
        default: return A64_UNDEF;
        }
#undef TWO_SRC
    }

    case 3:
        if (sf) return A64_UNDEF;
        else {
            unsigned src = a64_cond(s, B(i, 15, 12)) ? rn : rm;
            switch (type) {
            case 0: wf(s, rd, rf(s, src)); return A64_NEXT;
            case 1: wd(s, rd, rdd(s, src)); return A64_NEXT;
            case 3: wh(s, rd, rh(s, src)); return A64_NEXT;
            default: return A64_UNDEF;
            }
        }

    default: break;
    }

    if (!B(i, 15, 10)) {
        unsigned rmode = B(i, 20, 19), opcode = B(i, 18, 16);

        if (rmode == 0 && opcode >= 6) {
            int to_gpr = (opcode == 6);
            if (type == 0 && !sf) {
                if (to_gpr) { uint32_t b; memcpy(&b, s->v[rn], 4); wz(s, rd, b, 0); }
                else { uint32_t b = (uint32_t)rz(s, rn); vzw(s, (int)rd, &b, 4); }
                return A64_NEXT;
            }
            if (type == 1 && sf) {
                if (to_gpr) { uint64_t b; memcpy(&b, s->v[rn], 8); wz(s, rd, b, 1); }
                else { uint64_t b = rz(s, rn); vzw(s, (int)rd, &b, 8); }
                return A64_NEXT;
            }
            if (type == 3) {

                if (to_gpr) { uint16_t b; memcpy(&b, s->v[rn], 2); wz(s, rd, b, sf); }
                else { uint16_t b = (uint16_t)rz(s, rn); vzw(s, (int)rd, &b, 2); }
                return A64_NEXT;
            }
            return A64_UNDEF;
        }
        if (rmode == 1 && opcode >= 6 && type == 2 && sf) {

            if (opcode == 6) { uint64_t b; memcpy(&b, s->v[rn] + 8, 8); wz(s, rd, b, 1); }
            else { uint64_t b = rz(s, rn); memcpy(s->v[rd] + 8, &b, 8); }
            return A64_NEXT;
        }

        if (opcode == 2 || opcode == 3) {
            if (rmode) return A64_UNDEF;
            double v = opcode == 2
                     ? (double)(sf ? (int64_t)rz(s, rn) : (int64_t)(int32_t)(uint32_t)rz(s, rn))
                     : (double)(sf ? rz(s, rn) : (uint64_t)(uint32_t)rz(s, rn));
            if (type == 0) wf(s, rd, (float)v);
            else if (type == 1) wd(s, rd, v);
            else if (type == 3) wh(s, rd, (f16)v);
            else return A64_UNDEF;
            return A64_NEXT;
        }

        if (opcode <= 1 || opcode == 4 || opcode == 5) {
            if (type == 2) return A64_UNDEF;
            double v = type == 0 ? (double)rf(s, rn) : type == 1 ? rdd(s, rn) : (double)rh(s, rn);
            unsigned mode;
            int uns;
            if (opcode >= 4) { if (rmode) return A64_UNDEF; mode = 4; uns = (int)(opcode & 1); }
            else { mode = rmode; uns = (int)(opcode & 1); }
            v = rnd(v, mode);
            wz(s, rd, uns ? sat_u(v, sf ? 64 : 32) : sat_s(v, sf ? 64 : 32), sf);
            return A64_NEXT;
        }
        return A64_UNDEF;
    }

    return A64_UNDEF;
}
