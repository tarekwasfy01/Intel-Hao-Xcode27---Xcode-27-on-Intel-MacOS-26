
#include "a64_priv.h"

static uint32_t crc32_step(uint32_t acc, uint64_t val, unsigned bytes, uint32_t poly) {
    for (unsigned k = 0; k < bytes; k++) {
        acc ^= (uint32_t)((val >> (8 * k)) & 0xff);
        for (int b = 0; b < 8; b++) acc = (acc >> 1) ^ (poly & (uint32_t)(-(int32_t)(acc & 1)));
    }
    return acc;
}

int a64_dp_reg(a64 *s, uint32_t i) {
    int sf = BIT(i, 31);
    unsigned rd = B(i, 4, 0), rn = B(i, 9, 5), rm = B(i, 20, 16);
    unsigned d = sf ? 64 : 32;

    if (B(i, 28, 24) == 0x0a) {
        unsigned opc = B(i, 30, 29), sh = B(i, 23, 22), N = BIT(i, 21), amt = B(i, 15, 10);
        if (!sf && amt >= 32) return A64_UNDEF;
        uint64_t b = a64_shift(rz(s, rm), sh, amt, sf);
        if (N) b = trw(~b, sf);
        uint64_t a = rz(s, rn), r;
        switch (opc) {
        case 0: r = a & b; break;
        case 1: r = a | b; break;
        case 2: r = a ^ b; break;
        default:
            r = trw(a & b, sf);
            setf(s, (int)(r >> (d - 1)), r == 0, 0, 0);
            wz(s, rd, r, sf);
            return A64_NEXT;
        }
        wz(s, rd, r, sf);
        return A64_NEXT;
    }

    if (B(i, 28, 24) == 0x0b) {
        int op = BIT(i, 30), S = BIT(i, 29);
        uint64_t a, b, r;
        if (!BIT(i, 21)) {
            unsigned sh = B(i, 23, 22), amt = B(i, 15, 10);
            if (sh == 3 || (!sf && amt >= 32)) return A64_UNDEF;
            a = rz(s, rn);
            b = a64_shift(rz(s, rm), sh, amt, sf);
        } else {
            unsigned option = B(i, 15, 13), imm3 = B(i, 12, 10);
            if (B(i, 23, 22) || imm3 > 4) return A64_UNDEF;

            a = rsp(s, rn);
            b = trw(a64_extend(rz(s, rm), option, imm3), sf);
        }
        if (op) r = a64_awc(s, a, trw(~b, sf), 1, sf, S);
        else    r = a64_awc(s, a, b, 0, sf, S);
        if (S) wz(s, rd, r, sf);
        else   wsp(s, rd, r, sf);
        return A64_NEXT;
    }

    if (B(i, 28, 21) == 0xd0 && B(i, 15, 10) == 0) {
        int op = BIT(i, 30), S = BIT(i, 29);
        uint64_t a = rz(s, rn), b = rz(s, rm);
        uint64_t r = op ? a64_awc(s, a, trw(~b, sf), (unsigned)fC(s), sf, S)
                        : a64_awc(s, a, b, (unsigned)fC(s), sf, S);
        wz(s, rd, r, sf);
        return A64_NEXT;
    }

    if (B(i, 28, 21) == 0xd2 && !BIT(i, 10) && BIT(i, 29)) {
        unsigned cond = B(i, 15, 12);
        uint64_t a = rz(s, rn);
        uint64_t b = BIT(i, 11) ? (uint64_t)B(i, 20, 16) : rz(s, rm);
        if (a64_cond(s, cond)) {
            if (BIT(i, 30)) a64_awc(s, a, trw(~b, sf), 1, sf, 1);
            else            a64_awc(s, a, b, 0, sf, 1);
        } else {

            unsigned nz = B(i, 3, 0);
            setf(s, (int)BIT(nz, 3), (int)BIT(nz, 2), (int)BIT(nz, 1), (int)BIT(nz, 0));
        }
        return A64_NEXT;
    }

    if (B(i, 28, 21) == 0xd4 && !BIT(i, 29)) {
        unsigned op2 = B(i, 11, 10), cond = B(i, 15, 12);
        if (op2 > 1) return A64_UNDEF;
        uint64_t r;
        if (a64_cond(s, cond)) r = rz(s, rn);
        else {
            uint64_t m = rz(s, rm);
            if (BIT(i, 30)) m = op2 ? trw(~m + 1, sf) : trw(~m, sf);
            else if (op2)   m = m + 1;
            r = m;
        }
        wz(s, rd, r, sf);
        return A64_NEXT;
    }

    if (B(i, 28, 24) == 0x1b) {
        unsigned op31 = B(i, 23, 21), o0 = BIT(i, 15), ra = B(i, 14, 10);
        if (B(i, 30, 29)) return A64_UNDEF;
        uint64_t n = rz(s, rn), m = rz(s, rm), acc = rz(s, ra);
        switch (op31) {
        case 0: {
            uint64_t p = trw(trw(n, sf) * trw(m, sf), sf);
            wz(s, rd, o0 ? acc - p : acc + p, sf);
            return A64_NEXT;
        }
        case 1: {
            if (!sf) return A64_UNDEF;
            int64_t p = (int64_t)(int32_t)(uint32_t)n * (int64_t)(int32_t)(uint32_t)m;
            wz(s, rd, o0 ? acc - (uint64_t)p : acc + (uint64_t)p, 1);
            return A64_NEXT;
        }
        case 2: {
            if (!sf || o0) return A64_UNDEF;
            __int128 p = (__int128)(int64_t)n * (__int128)(int64_t)m;
            wz(s, rd, (uint64_t)(p >> 64), 1);
            return A64_NEXT;
        }
        case 5: {
            if (!sf) return A64_UNDEF;
            uint64_t p = (uint64_t)(uint32_t)n * (uint64_t)(uint32_t)m;
            wz(s, rd, o0 ? acc - p : acc + p, 1);
            return A64_NEXT;
        }
        case 6: {
            if (!sf || o0) return A64_UNDEF;
            unsigned __int128 p = (unsigned __int128)n * m;
            wz(s, rd, (uint64_t)(p >> 64), 1);
            return A64_NEXT;
        }
        default: return A64_UNDEF;
        }
    }

    if (B(i, 30, 21) == 0x0d6) {
        unsigned opcode = B(i, 15, 10);
        if (BIT(i, 29)) return A64_UNDEF;
        uint64_t n = trw(rz(s, rn), sf), m = trw(rz(s, rm), sf);
        switch (opcode) {
        case 0x02:
            wz(s, rd, m == 0 ? 0 : (sf ? n / m : (uint64_t)((uint32_t)n / (uint32_t)m)), sf);
            return A64_NEXT;
        case 0x03: {
            if (m == 0) { wz(s, rd, 0, sf); return A64_NEXT; }
            if (sf) {
                int64_t a = (int64_t)n, b = (int64_t)m;
                wz(s, rd, (a == INT64_MIN && b == -1) ? (uint64_t)INT64_MIN : (uint64_t)(a / b), 1);
            } else {
                int32_t a = (int32_t)(uint32_t)n, b = (int32_t)(uint32_t)m;
                wz(s, rd, (uint64_t)(uint32_t)((a == INT32_MIN && b == -1) ? INT32_MIN : a / b), 0);
            }
            return A64_NEXT;
        }

        case 0x08: wz(s, rd, a64_shift(n, 0, (unsigned)(m & (d - 1)), sf), sf); return A64_NEXT;
        case 0x09: wz(s, rd, a64_shift(n, 1, (unsigned)(m & (d - 1)), sf), sf); return A64_NEXT;
        case 0x0a: wz(s, rd, a64_shift(n, 2, (unsigned)(m & (d - 1)), sf), sf); return A64_NEXT;
        case 0x0b: wz(s, rd, a64_shift(n, 3, (unsigned)(m & (d - 1)), sf), sf); return A64_NEXT;
        case 0x10: case 0x11: case 0x12: case 0x13:
        case 0x14: case 0x15: case 0x16: case 0x17: {
            unsigned sz = opcode & 3;
            if ((sz == 3) != (unsigned)sf) return A64_UNDEF;
            uint32_t poly = (opcode & 4) ? 0x82f63b78u : 0xedb88320u;
            wz(s, rd, crc32_step((uint32_t)rz(s, rn), m, 1u << sz, poly), 0);
            return A64_NEXT;
        }

        case 0x18: wz(s, rd, sf ? ((int64_t)n > (int64_t)m ? n : m)
                                : (uint64_t)(uint32_t)((int32_t)(uint32_t)n > (int32_t)(uint32_t)m ? n : m), sf); return A64_NEXT;
        case 0x19: wz(s, rd, n > m ? n : m, sf); return A64_NEXT;
        case 0x1a: wz(s, rd, sf ? ((int64_t)n < (int64_t)m ? n : m)
                                : (uint64_t)(uint32_t)((int32_t)(uint32_t)n < (int32_t)(uint32_t)m ? n : m), sf); return A64_NEXT;
        case 0x1b: wz(s, rd, n < m ? n : m, sf); return A64_NEXT;
        default: return A64_UNDEF;
        }
    }

    if (B(i, 30, 21) == 0x2d6) {
        unsigned opcode2 = B(i, 20, 16), opcode = B(i, 15, 10);
        if (BIT(i, 29)) return A64_UNDEF;
        if (opcode2 == 1) {

            if (opcode <= 0x11) return A64_NEXT;
            return A64_UNDEF;
        }
        if (opcode2) return A64_UNDEF;
        uint64_t n = trw(rz(s, rn), sf);
        switch (opcode) {
        case 0x00: {
            uint64_t r = 0;
            for (unsigned k = 0; k < d; k++) if ((n >> k) & 1) r |= 1ULL << (d - 1 - k);
            wz(s, rd, r, sf);
            return A64_NEXT;
        }
        case 0x01: {
            uint64_t r = 0;
            for (unsigned k = 0; k < d; k += 16) {
                uint64_t h = (n >> k) & 0xffff;
                r |= (((h >> 8) & 0xff) | ((h & 0xff) << 8)) << k;
            }
            wz(s, rd, r, sf);
            return A64_NEXT;
        }
        case 0x02:
            if (sf) {
                uint64_t r = 0;
                for (unsigned k = 0; k < 64; k += 32) r |= (uint64_t)__builtin_bswap32((uint32_t)(n >> k)) << k;
                wz(s, rd, r, 1);
            } else wz(s, rd, __builtin_bswap32((uint32_t)n), 0);
            return A64_NEXT;
        case 0x03:
            if (!sf) return A64_UNDEF;
            wz(s, rd, __builtin_bswap64(n), 1);
            return A64_NEXT;
        case 0x04:
            wz(s, rd, n == 0 ? d : (uint64_t)(sf ? __builtin_clzll(n) : __builtin_clz((uint32_t)n)), sf);
            return A64_NEXT;
        case 0x05: {
            uint64_t v = n ^ (n >> 1);
            v = trw(v, sf) & (d == 64 ? ~(1ULL << 63) : 0x7fffffffULL);
            wz(s, rd, v == 0 ? d - 1 : (uint64_t)((sf ? __builtin_clzll(v) : __builtin_clz((uint32_t)v)) - 1), sf);
            return A64_NEXT;
        }
        case 0x06:
            wz(s, rd, n == 0 ? d : (uint64_t)(sf ? __builtin_ctzll(n) : __builtin_ctz((uint32_t)n)), sf);
            return A64_NEXT;
        case 0x07:
            wz(s, rd, (uint64_t)(sf ? __builtin_popcountll(n) : __builtin_popcount((uint32_t)n)), sf);
            return A64_NEXT;
        case 0x08:
            wz(s, rd, sf ? ((int64_t)n < 0 ? (uint64_t)(-(int64_t)n) : n)
                         : (uint64_t)(uint32_t)((int32_t)(uint32_t)n < 0 ? -(int32_t)(uint32_t)n : (int32_t)(uint32_t)n), sf);
            return A64_NEXT;
        default: return A64_UNDEF;
        }
    }

    return A64_UNDEF;
}
