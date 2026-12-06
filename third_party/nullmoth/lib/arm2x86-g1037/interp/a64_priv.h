
#pragma once
#include "a64i.h"
#include <string.h>

#define B(v, hi, lo) ((uint32_t)(((v) >> (lo)) & ((1u << ((hi) - (lo) + 1)) - 1)))
#define BIT(v, n)    (((v) >> (n)) & 1u)

static inline uint64_t sx(uint64_t v, int bits) { return (uint64_t)((int64_t)(v << (64 - bits)) >> (64 - bits)); }
static inline uint64_t trw(uint64_t v, int sf) { return sf ? v : (uint64_t)(uint32_t)v; }

static inline uint64_t rz(a64 *s, int r) { return r == 31 ? 0 : s->x[r]; }
static inline uint64_t rsp(a64 *s, int r) { return r == 31 ? s->sp : s->x[r]; }
static inline void wz(a64 *s, int r, uint64_t v, int sf) { if (r != 31) { s->x[r] = trw(v, sf); if (r == 6 || r == 7) s->argw |= (uint8_t)(1u << (r - 6)); } }
static inline void wsp(a64 *s, int r, uint64_t v, int sf) { v = trw(v, sf); if (r == 31) s->sp = v; else { s->x[r] = v; if (r == 6 || r == 7) s->argw |= (uint8_t)(1u << (r - 6)); } }

static inline void setf(a64 *s, int n, int z, int c, int v) {
    s->nzcv = ((uint64_t)(n & 1) << 31) | ((uint64_t)(z & 1) << 30) | ((uint64_t)(c & 1) << 29) | ((uint64_t)(v & 1) << 28);
}
static inline int fN(const a64 *s) { return (int)(s->nzcv >> 31) & 1; }
static inline int fZ(const a64 *s) { return (int)(s->nzcv >> 30) & 1; }
static inline int fC(const a64 *s) { return (int)(s->nzcv >> 29) & 1; }
static inline int fV(const a64 *s) { return (int)(s->nzcv >> 28) & 1; }

int a64_cond(const a64 *s, unsigned c);
uint64_t a64_awc(a64 *s, uint64_t a, uint64_t b, unsigned carry, int sf, int flags);
int a64_bitmask(unsigned N, unsigned imms, unsigned immr, int sf, uint64_t *wmask);
uint64_t a64_shift(uint64_t v, unsigned type, unsigned amt, int sf);
uint64_t a64_extend(uint64_t v, unsigned option, unsigned sh);

static inline uint64_t mld(uint64_t a, unsigned n) {
    uint64_t v = 0; memcpy(&v, (const void *)(uintptr_t)a, n); return v;
}
static inline void mst(uint64_t a, uint64_t v, unsigned n) { memcpy((void *)(uintptr_t)a, &v, n); }

static inline void vzw(a64 *s, int t, const void *p, unsigned n) { memset(s->v[t], 0, 16); memcpy(s->v[t], p, n); }
static inline uint64_t vrd(const a64 *s, int t, unsigned n) { uint64_t v = 0; memcpy(&v, s->v[t], n); return v; }

int a64_fpnan2f(float, float, float *);
int a64_fpnan2d(double, double, double *);

float  a64_vmaxf(float, float);    float  a64_vminf(float, float);
float  a64_vmaxnmf(float, float);  float  a64_vminnmf(float, float);
double a64_vmaxd(double, double);  double a64_vmind(double, double);
double a64_vmaxnmd(double, double); double a64_vminnmd(double, double);

uint64_t a64_rmw(uint64_t a, unsigned n, unsigned op, uint64_t v);
uint64_t a64_swp(uint64_t a, unsigned n, uint64_t v);
uint64_t a64_cas(uint64_t a, unsigned n, uint64_t expect, uint64_t nw);
int a64_casp(uint64_t a, unsigned n, uint64_t *e0, uint64_t *e1, uint64_t n0, uint64_t n1);

int a64_dp_imm(a64 *s, uint32_t i);
int a64_dp_reg(a64 *s, uint32_t i);
int a64_br_sys(a64 *s, uint32_t i);
int a64_ldst(a64 *s, uint32_t i);
int a64_ldstruct(a64 *s, uint32_t i);
int a64_fp(a64 *s, uint32_t i);
int a64_fpsc(a64 *s, uint32_t i);
int a64_simd(a64 *s, uint32_t i);
int a64_simd3(a64 *s, uint32_t i);
int a64_simdsh(a64 *s, uint32_t i);
int a64_simdfp(a64 *s, uint32_t i);
int a64_simdidx(a64 *s, uint32_t i);

uint64_t a64_frecpe(uint64_t bits, int n);
uint64_t a64_frsqrte(uint64_t bits, int n);

int a64_crypto(a64 *s, uint32_t i);
int a64_sha(a64 *s, uint32_t i);
