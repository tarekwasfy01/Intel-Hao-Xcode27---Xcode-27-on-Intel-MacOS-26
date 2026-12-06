
#include "a64_priv.h"

int a64_dp_imm(a64 *s, uint32_t i) {
    int sf = BIT(i, 31), rd = B(i, 4, 0), rn = B(i, 9, 5);

    switch (B(i, 25, 23)) {

    case 0: case 1: {
        uint64_t imm = sx(((uint64_t)B(i, 23, 5) << 2) | B(i, 30, 29), 21);

        wz(s, rd, BIT(i, 31) ? ((s->pc & ~0xfffULL) + (imm << 12)) : (s->pc + imm), 1);
        return A64_NEXT;
    }

    case 2: {
        if (BIT(i, 22) && B(i, 23, 22) == 3) return A64_UNDEF;
        int op = BIT(i, 30), S = BIT(i, 29);
        uint64_t imm = (uint64_t)B(i, 21, 10) << (BIT(i, 22) ? 12 : 0);
        uint64_t a = rsp(s, rn), r;

        if (op) r = a64_awc(s, a, trw(~imm, sf), 1, sf, S);
        else    r = a64_awc(s, a, trw(imm, sf), 0, sf, S);
        if (S) wz(s, rd, r, sf);
        else   wsp(s, rd, r, sf);
        return A64_NEXT;
    }

    case 3:
        return A64_UNDEF;

    case 4: {
        unsigned opc = B(i, 30, 29), N = BIT(i, 22);
        uint64_t m;
        if (!a64_bitmask(N, B(i, 15, 10), B(i, 21, 16), sf, &m)) return A64_UNDEF;
        uint64_t a = rz(s, rn), r;
        switch (opc) {
        case 0: r = a & m; break;
        case 1: r = a | m; break;
        case 2: r = a ^ m; break;
        default: r = a & m;
            r = trw(r, sf);
            setf(s, (int)(r >> (sf ? 63 : 31)), r == 0, 0, 0);
            wz(s, rd, r, sf);
            return A64_NEXT;
        }

        wsp(s, rd, r, sf);
        return A64_NEXT;
    }

    case 5: {
        unsigned opc = B(i, 30, 29), hw = B(i, 22, 21);
        if (!sf && (hw & 2)) return A64_UNDEF;
        uint64_t imm = (uint64_t)B(i, 20, 5) << (16 * hw);
        switch (opc) {
        case 0: wz(s, rd, trw(~imm, sf), sf); return A64_NEXT;
        case 2: wz(s, rd, imm, sf); return A64_NEXT;
        case 3: {
            uint64_t keep = ~(0xffffULL << (16 * hw));
            wz(s, rd, (rz(s, rd) & keep) | imm, sf);
            return A64_NEXT;
        }
        default: return A64_UNDEF;
        }
    }

    case 6: {
        unsigned opc = B(i, 30, 29), N = BIT(i, 22), immr = B(i, 21, 16), imms = B(i, 15, 10);
        unsigned d = sf ? 64 : 32;
        if (N != (unsigned)sf) return A64_UNDEF;
        if (immr >= d || imms >= d) return A64_UNDEF;
        uint64_t src = trw(rz(s, rn), sf);

        uint64_t bits, nbits;
        if (imms >= immr) { nbits = imms - immr + 1; bits = (src >> immr) & (nbits == 64 ? ~0ULL : ((1ULL << nbits) - 1)); }
        else              { nbits = imms + 1;       bits = src & (nbits == 64 ? ~0ULL : ((1ULL << nbits) - 1)); }
        unsigned pos = imms >= immr ? 0 : (d - immr);
        switch (opc) {
        case 0: {
            uint64_t r = trw(bits << pos, sf);
            unsigned top = pos + (unsigned)nbits;
            if (top < d) r = trw(sx(r, (int)top), sf);
            wz(s, rd, r, sf);
            return A64_NEXT;
        }
        case 1: {
            uint64_t fmask = (nbits == 64 ? ~0ULL : ((1ULL << nbits) - 1)) << pos;
            wz(s, rd, (trw(rz(s, rd), sf) & ~fmask) | ((bits << pos) & fmask), sf);
            return A64_NEXT;
        }
        case 2: wz(s, rd, bits << pos, sf); return A64_NEXT;
        default: return A64_UNDEF;
        }
    }

    default: {
        unsigned N = BIT(i, 22), o0 = BIT(i, 21), imms = B(i, 15, 10), rm = B(i, 20, 16);
        unsigned d = sf ? 64 : 32;
        if (B(i, 30, 29) || o0 || N != (unsigned)sf || imms >= d) return A64_UNDEF;
        uint64_t hi = trw(rz(s, rn), sf), lo = trw(rz(s, rm), sf), r;
        if (!imms) r = lo;
        else r = trw((lo >> imms) | (hi << (d - imms)), sf);
        wz(s, rd, r, sf);
        return A64_NEXT;
    }
    }
}
