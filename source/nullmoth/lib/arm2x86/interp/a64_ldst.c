
#include "a64_priv.h"

static void ldwrite(a64 *s, unsigned rt, uint64_t v, unsigned nbytes, int sign, int to64) {
    if (sign) {
        v = sx(v, (int)nbytes * 8);
        wz(s, rt, v, to64);
    } else {
        wz(s, rt, v, nbytes == 8);
    }
}

int a64_ldst(a64 *s, uint32_t i) {
    unsigned rt = B(i, 4, 0), rn = B(i, 9, 5);

    if (B(i, 29, 24) == 0x08) {
        unsigned size = B(i, 31, 30), o2 = BIT(i, 23), L = BIT(i, 22), o1 = BIT(i, 21);
        unsigned rs = B(i, 20, 16), rt2 = B(i, 14, 10);

        unsigned n = 1u << size;
        uint64_t a = rsp(s, rn);

        if (!o2 && !o1) {
            if (rs != 0x1f && L) return A64_UNDEF;
            if (L) {
                uint64_t v = mld(a, n);
                s->excl_addr = a; s->excl_val[0] = v; s->excl_size = (int)n; s->excl_pair = 0;
                ldwrite(s, rt, v, n, 0, 0);
                return A64_NEXT;
            }

            int ok = 0;
            if (s->excl_size == (int)n && s->excl_addr == a && !s->excl_pair)
                ok = a64_cas(a, n, s->excl_val[0], trw(rz(s, rt), size == 3)) == s->excl_val[0];
            s->excl_size = 0;
            wz(s, rs, ok ? 0 : 1, 0);
            return A64_NEXT;
        }

        if (!o2 && o1) {
            if (BIT(i, 31)) {
                if (size < 2) return A64_UNDEF;
                if (L) {
                    uint64_t v0 = mld(a, n), v1 = mld(a + n, n);
                    s->excl_addr = a; s->excl_val[0] = v0; s->excl_val[1] = v1;
                    s->excl_size = (int)n; s->excl_pair = 1;
                    ldwrite(s, rt, v0, n, 0, 0);
                    ldwrite(s, rt2, v1, n, 0, 0);
                    return A64_NEXT;
                }
                int ok = 0;
                if (s->excl_size == (int)n && s->excl_addr == a && s->excl_pair) {
                    uint64_t e0 = s->excl_val[0], e1 = s->excl_val[1];
                    ok = a64_casp(a, n, &e0, &e1, trw(rz(s, rt), size == 3), trw(rz(s, rt2), size == 3));
                }
                s->excl_size = 0;
                wz(s, rs, ok ? 0 : 1, 0);
                return A64_NEXT;
            }

            if (rt2 != 0x1f || (rs & 1) || (rt & 1)) return A64_UNDEF;
            unsigned pn = BIT(i, 30) ? 8 : 4;
            uint64_t e0 = trw(rz(s, rs), pn == 8), e1 = trw(rz(s, rs + 1), pn == 8);
            a64_casp(a, pn, &e0, &e1, trw(rz(s, rt), pn == 8), trw(rz(s, rt + 1), pn == 8));
            wz(s, rs, e0, pn == 8); wz(s, rs + 1, e1, pn == 8);
            return A64_NEXT;
        }

        if (o2 && !o1) {
            if (rs != 0x1f || rt2 != 0x1f) return A64_UNDEF;
            if (L) { ldwrite(s, rt, mld(a, n), n, 0, 0); return A64_NEXT; }
            mst(a, trw(rz(s, rt), size == 3), n);
            return A64_NEXT;
        }

        if (rt2 != 0x1f) return A64_UNDEF;
        uint64_t old = a64_cas(a, n, trw(rz(s, rs), size == 3), trw(rz(s, rt), size == 3));
        ldwrite(s, rs, old, n, 0, 0);
        return A64_NEXT;
    }

    if (B(i, 29, 27) == 0x03 && B(i, 25, 24) == 0) {
        unsigned opc = B(i, 31, 30), V = BIT(i, 26);
        uint64_t a = s->pc + (sx(B(i, 23, 5), 19) << 2);
        if (V) {
            unsigned n = 4u << opc;
            if (opc > 2) return A64_UNDEF;
            vzw(s, (int)rt, (const void *)(uintptr_t)a, n);
            return A64_NEXT;
        }
        switch (opc) {
        case 0: ldwrite(s, rt, mld(a, 4), 4, 0, 0); return A64_NEXT;
        case 1: ldwrite(s, rt, mld(a, 8), 8, 0, 1); return A64_NEXT;
        case 2: ldwrite(s, rt, mld(a, 4), 4, 1, 1); return A64_NEXT;
        default: return A64_NEXT;
        }
    }

    if (B(i, 29, 27) == 0x05) {
        unsigned opc = B(i, 31, 30), V = BIT(i, 26), form = B(i, 25, 23), L = BIT(i, 22);
        unsigned rt2 = B(i, 14, 10);
        int64_t imm7 = (int64_t)sx(B(i, 21, 15), 7);
        unsigned n, scale;
        int sign = 0;
        if (V) { if (opc > 2) return A64_UNDEF; scale = 2 + opc; n = 1u << scale; }
        else {
            switch (opc) {
            case 0: scale = 2; n = 4; break;
            case 1: scale = 2; n = 4; sign = 1; break;
            case 2: scale = 3; n = 8; break;
            default: return A64_UNDEF;
            }
            if (sign && !L) return A64_UNDEF;
        }
        uint64_t base = rsp(s, rn), off = (uint64_t)(imm7 << scale), a;
        switch (form) {
        case 0: case 2: a = base + off; break;
        case 1: a = base; break;
        case 3: a = base + off; break;
        default: return A64_UNDEF;
        }
        if (V) {
            if (L) { vzw(s, (int)rt, (const void *)(uintptr_t)a, n);
                     vzw(s, (int)rt2, (const void *)(uintptr_t)(a + n), n); }
            else   { memcpy((void *)(uintptr_t)a, s->v[rt], n);
                     memcpy((void *)(uintptr_t)(a + n), s->v[rt2], n); }
        } else if (L) {

            uint64_t v0 = mld(a, n), v1 = mld(a + n, n);
            ldwrite(s, rt, v0, n, sign, 1);
            ldwrite(s, rt2, v1, n, sign, 1);
        } else {
            mst(a, trw(rz(s, rt), n == 8), n);
            mst(a + n, trw(rz(s, rt2), n == 8), n);
        }
        if (form == 1 || form == 3) wsp(s, rn, base + off, 1);
        return A64_NEXT;
    }

    if (B(i, 29, 24) == 0x19 && !BIT(i, 26) && !BIT(i, 21) && B(i, 11, 10) == 0) {
        unsigned size = B(i, 31, 30), opc = B(i, 23, 22), n = 1u << size;
        uint64_t a = rsp(s, rn) + (uint64_t)(int64_t)sx(B(i, 20, 12), 9);
        switch (opc) {
        case 0: mst(a, trw(rz(s, rt), size == 3), n); break;
        case 1: ldwrite(s, rt, mld(a, n), n, 0, 0); break;
        case 2: if (size == 3) return A64_UNDEF; ldwrite(s, rt, mld(a, n), n, 1, 1); break;
        default: if (size >= 2) return A64_UNDEF; ldwrite(s, rt, mld(a, n), n, 1, 0); break;
        }
        return A64_NEXT;
    }

    if (B(i, 29, 27) == 0x07) {
        unsigned size = B(i, 31, 30), V = BIT(i, 26), opc = B(i, 23, 22);

        if (!V && B(i, 25, 24) == 0 && BIT(i, 21) && B(i, 11, 10) == 0) {
            unsigned n = 1u << size, rs = B(i, 20, 16), o3 = BIT(i, 15), aop = B(i, 14, 12);
            uint64_t addr = rsp(s, rn);
            if (!o3) {
                ldwrite(s, rt, a64_rmw(addr, n, aop, trw(rz(s, rs), size == 3)), n, 0, 0);
                return A64_NEXT;
            }
            if (aop == 0) {
                ldwrite(s, rt, a64_swp(addr, n, trw(rz(s, rs), size == 3)), n, 0, 0);
                return A64_NEXT;
            }
            if (aop == 4 && rs == 0x1f && BIT(i, 23) && !BIT(i, 22)) {
                ldwrite(s, rt, mld(addr, n), n, 0, 0);
                return A64_NEXT;
            }
            return A64_UNDEF;
        }

        unsigned n, scale;
        int is_load, sign = 0, to64 = 1, prfm = 0;
        if (V) {
            scale = ((opc & 2) << 1) | size;
            if (scale > 4) return A64_UNDEF;
            n = 1u << scale;
            is_load = (int)(opc & 1);
        } else {
            scale = size; n = 1u << size;
            switch (opc) {
            case 0: is_load = 0; break;
            case 1: is_load = 1; break;
            case 2:
                if (size == 3) { is_load = 1; prfm = 1; }
                else { is_load = 1; sign = 1; to64 = 1; }
                break;
            default:
                if (size >= 2) return A64_UNDEF;
                is_load = 1; sign = 1; to64 = 0; break;
            }
        }

        uint64_t a, base = rsp(s, rn);
        int wb = 0;
        uint64_t wbval = 0;

        if (B(i, 25, 24) == 1) {
            a = base + ((uint64_t)B(i, 21, 10) << scale);
        } else if (B(i, 25, 24) == 0) {
            if (!BIT(i, 21)) {
                int64_t imm9 = (int64_t)sx(B(i, 20, 12), 9);
                switch (B(i, 11, 10)) {
                case 0: a = base + (uint64_t)imm9; break;
                case 1: a = base; wb = 1; wbval = base + (uint64_t)imm9; break;
                case 2: a = base + (uint64_t)imm9; break;
                default: a = base + (uint64_t)imm9; wb = 1; wbval = a; break;
                }
            } else if (B(i, 11, 10) == 2) {
                unsigned option = B(i, 15, 13), S = BIT(i, 12);
                if ((option & 3) != 2 && (option & 3) != 3) return A64_UNDEF;
                a = base + a64_extend(rz(s, B(i, 20, 16)), option, S ? scale : 0);
            } else return A64_UNDEF;
        } else return A64_UNDEF;

        if (prfm) { if (wb) wsp(s, rn, wbval, 1); return A64_NEXT; }

        if (V) {
            if (is_load) vzw(s, (int)rt, (const void *)(uintptr_t)a, n);
            else memcpy((void *)(uintptr_t)a, s->v[rt], n);
        } else if (is_load) {
            ldwrite(s, rt, mld(a, n), n, sign, to64);
        } else {
            mst(a, trw(rz(s, rt), n == 8), n);
        }
        if (wb) wsp(s, rn, wbval, 1);
        return A64_NEXT;
    }

    return a64_ldstruct(s, i);
}
