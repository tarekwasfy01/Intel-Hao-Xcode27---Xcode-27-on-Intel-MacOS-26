
#include "a64_priv.h"

static inline uint64_t strip(uint64_t v) { return v; }

#define SR(op0, op1, crn, crm, op2) (((op0) << 16) | ((op1) << 13) | ((crn) << 9) | ((crm) << 5) | (op2))

int a64_br_sys(a64 *s, uint32_t i) {

    if (B(i, 30, 26) == 0x05) {
        uint64_t t = s->pc + (sx(B(i, 25, 0), 26) << 2);
        if (BIT(i, 31)) { s->x[30] = s->pc + 4; s->pc = t; return A64_CALL; }
        s->pc = t;
        return A64_JUMP;
    }

    if (B(i, 30, 25) == 0x1a) {
        int sf = BIT(i, 31);
        uint64_t v = trw(rz(s, B(i, 4, 0)), sf);
        int nz = BIT(i, 24);
        if ((nz && v) || (!nz && !v)) { s->pc += sx(B(i, 23, 5), 19) << 2; return A64_JUMP; }
        return A64_NEXT;
    }

    if (B(i, 30, 25) == 0x1b) {
        unsigned bit = (BIT(i, 31) << 5) | B(i, 23, 19);
        uint64_t v = rz(s, B(i, 4, 0));
        int set = (int)((v >> bit) & 1), nz = BIT(i, 24);
        if (set == nz) { s->pc += sx(B(i, 18, 5), 14) << 2; return A64_JUMP; }
        return A64_NEXT;
    }

    if (B(i, 31, 25) == 0x2a) {
        if (BIT(i, 4)) return A64_UNDEF;
        if (a64_cond(s, B(i, 3, 0))) { s->pc += sx(B(i, 23, 5), 19) << 2; return A64_JUMP; }
        return A64_NEXT;
    }

    if (B(i, 31, 24) == 0xd4) {
        unsigned opc = B(i, 23, 21), ll = B(i, 1, 0);
        if (opc == 0 && ll == 1) { s->pc += 4; return A64_SVC; }
        if ((opc == 1 || opc == 2) && ll == 0) return A64_BRK;
        return A64_UNDEF;
    }

    if (B(i, 31, 25) == 0x6b) {
        unsigned opc = B(i, 24, 21), op2 = B(i, 20, 16), op3 = B(i, 15, 10), rn = B(i, 9, 5), op4 = B(i, 4, 0);
        int auth = (op3 == 2 || op3 == 3);
        if (op2 != 0x1f) return A64_UNDEF;
        if (!auth && op3 != 0) return A64_UNDEF;
        switch (opc) {
        case 0:
            if (op4 != (auth ? 0x1f : 0)) return A64_UNDEF;
            s->pc = strip(rz(s, rn));
            return A64_JUMP;
        case 1: {
            if (op4 != (auth ? 0x1f : 0)) return A64_UNDEF;
            uint64_t t = strip(rz(s, rn));
            s->x[30] = s->pc + 4; s->pc = t;
            return A64_CALL;
        }
        case 2:
            if (auth) { if (rn != 0x1f || op4 != 0x1f) return A64_UNDEF; s->pc = strip(s->x[30]); }
            else      { if (op4 != 0) return A64_UNDEF;              s->pc = strip(rz(s, rn)); }
            return A64_RET;
        case 8:
            if (!auth) return A64_UNDEF;
            s->pc = strip(rz(s, rn));
            return A64_JUMP;
        case 9: {
            if (!auth) return A64_UNDEF;
            uint64_t t = strip(rz(s, rn));
            s->x[30] = s->pc + 4; s->pc = t;
            return A64_CALL;
        }
        default: return A64_UNDEF;
        }
    }

    if (B(i, 31, 22) == 0x354) {
        unsigned L = BIT(i, 21), op0 = B(i, 20, 19), op1 = B(i, 18, 16);
        unsigned crn = B(i, 15, 12), crm = B(i, 11, 8), op2 = B(i, 7, 5), rt = B(i, 4, 0);

        if (op0 == 0 && rt == 0x1f) {

            if (crn == 2) return A64_NEXT;
            if (crn == 3) {
                if (op2 == 2) { s->excl_size = 0; return A64_NEXT; }

                if (op2 >= 4) return A64_NEXT;
                return A64_UNDEF;
            }
            if (crn == 4) {

                if (op1 == 0 && op2 == 1) { s->nzcv ^= 1ULL << 29; return A64_NEXT; }
                return A64_UNDEF;
            }
            return A64_UNDEF;
        }

        if (op0 == 1 && !L) {

            if (op1 == 3 && crn == 7 && crm == 4 && op2 == 1) {
                uint64_t a = rz(s, rt) & ~63ULL;
                memset((void *)(uintptr_t)a, 0, 64);
                return A64_NEXT;
            }
            if (crn == 7 || crn == 8) return A64_NEXT;
            return A64_UNDEF;
        }

        if (op0 >= 2) {
            unsigned r = SR(op0, op1, crn, crm, op2);
            if (L) {
                switch (r) {
                case SR(3, 3, 13, 0, 3):
                case SR(3, 3, 13, 0, 2):

                    wz(s, rt, s->tsd, 1); return A64_NEXT;
                case SR(3, 3, 13, 0, 5): wz(s, rt, s->tpidr2, 1); return A64_NEXT;
                case SR(3, 3, 4, 2, 0):  wz(s, rt, s->nzcv, 1); return A64_NEXT;
                case SR(3, 3, 4, 4, 0):  wz(s, rt, s->fpcr, 1); return A64_NEXT;
                case SR(3, 3, 4, 4, 1):  wz(s, rt, s->fpsr, 1); return A64_NEXT;
                case SR(3, 3, 14, 0, 0): wz(s, rt, 24000000, 1); return A64_NEXT;
                case SR(3, 3, 14, 0, 2):
                    if (!s->cntvct) return A64_UNDEF;
                    wz(s, rt, s->cntvct(), 1); return A64_NEXT;

                case SR(3, 3, 0, 0, 1):  wz(s, rt, 0x8444c004, 1); return A64_NEXT;
                case SR(3, 3, 0, 0, 7):  wz(s, rt, 4, 1); return A64_NEXT;
                default: return A64_UNDEF;
                }
            }
            switch (r) {
            case SR(3, 3, 4, 2, 0): s->nzcv = rz(s, rt) & 0xf0000000ULL; return A64_NEXT;
            case SR(3, 3, 4, 4, 0): s->fpcr = rz(s, rt); return A64_NEXT;
            case SR(3, 3, 4, 4, 1): s->fpsr = rz(s, rt); return A64_NEXT;
            case SR(3, 3, 13, 0, 5): s->tpidr2 = rz(s, rt); return A64_NEXT;
            default: return A64_UNDEF;
            }
        }
        return A64_UNDEF;
    }

    return A64_UNDEF;
}
