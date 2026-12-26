/* Independent, side-effect-free AArch64 immediate integer backend.
 * Only integer register operations without memory or control flow are admitted. */
#include "hao/cpu.h"

int hao_cpu_leaf_eligible(uint32_t word)
{
    if ((word & 0x1f800000u) == 0x11000000u) return 1;
    if ((word & 0x1f000000u) == 0x0a000000u ||
        (word & 0x1f200000u) == 0x0b000000u) {
        unsigned sf = word >> 31, shift = (word >> 22) & 3, amount = (word >> 10) & 63;
        return (sf || amount < 32) &&
               ((word & 0x1f000000u) == 0x0a000000u || shift != 3);
    }
    if ((word & 0x1f800000u) != 0x12800000u) return 0;
    unsigned sf = word >> 31, opc = (word >> 29) & 3, hw = (word >> 21) & 3;
    return opc != 1 && (sf || hw < 2);
}

static uint64_t shifted(uint64_t x, unsigned sf, unsigned kind, unsigned amount)
{
    unsigned width = sf ? 64 : 32;
    uint64_t mask = sf ? UINT64_MAX : UINT32_MAX;
    x &= mask;
    if (!amount) return x;
    switch (kind) {
    case 0: return (x << amount) & mask;
    case 1: return x >> amount;
    case 2: return sf ? (uint64_t)((int64_t)x >> amount)
                      : (uint32_t)((int32_t)x >> amount);
    default: return ((x >> amount) | (x << (width - amount))) & mask;
    }
}

int hao_cpu_leaf(hao_cpu *cpu, const uint32_t *words, size_t count)
{
    if (!cpu || !words || !count || count > 256 || (cpu->pc & 3) ||
        cpu->pc > UINT64_MAX - count * 4) return 0;
    for (size_t i = 0; i < count; i++) if (!hao_cpu_leaf_eligible(words[i])) return 0;
    hao_cpu next = *cpu;
    for (size_t i = 0; i < count; i++) {
        uint32_t w = words[i];
        unsigned sf = w >> 31, rd = w & 31;
        uint64_t mask = sf ? UINT64_MAX : UINT32_MAX;
        if ((w & 0x1f800000u) == 0x11000000u) {
            unsigned rn = (w >> 5) & 31, sub = (w >> 30) & 1, set = (w >> 29) & 1;
            uint64_t a = next.x[rn] & mask;
            uint64_t b = (uint64_t)((w >> 10) & 4095) << (((w >> 22) & 1) * 12);
            uint64_t result = (sub ? a - b : a + b) & mask;
            if (set) {
                unsigned sign = sf ? 63 : 31;
                unsigned n = (result >> sign) & 1, z = result == 0;
                unsigned carry = sub ? a >= b : b > mask - a;
                uint64_t overflow_bits = sub ? ((a ^ b) & (a ^ result))
                                             : (~(a ^ b) & (a ^ result));
                unsigned overflow = (overflow_bits >> sign) & 1;
                hao_set_nzcv(&next, n << 3 | z << 2 | carry << 1 | overflow);
                if (rd != 31) next.x[rd] = result;
            } else next.x[rd] = result;
        } else if ((w & 0x1f000000u) == 0x0a000000u ||
                   (w & 0x1f200000u) == 0x0b000000u) {
            unsigned rn = (w >> 5) & 31, rm = (w >> 16) & 31;
            uint64_t a = rn == 31 ? 0 : next.x[rn] & mask;
            uint64_t b = shifted(rm == 31 ? 0 : next.x[rm], sf,
                                 (w >> 22) & 3, (w >> 10) & 63);
            unsigned set = (w >> 29) & 1;
            uint64_t result;
            if ((w & 0x1f000000u) == 0x0a000000u) {
                unsigned opc = (w >> 29) & 3;
                if ((w >> 21) & 1) b = ~b;
                result = (opc == 1 ? a | b : opc == 2 ? a ^ b : a & b) & mask;
                if (opc == 3) {
                    unsigned n = (result >> (sf ? 63 : 31)) & 1;
                    hao_set_nzcv(&next, n << 3 | (result == 0) << 2);
                }
            } else {
                unsigned sub = (w >> 30) & 1;
                result = (sub ? a - b : a + b) & mask;
                if (set) {
                    unsigned sign = sf ? 63 : 31;
                    unsigned carry = sub ? a >= b : b > mask - a;
                    uint64_t ov = sub ? ((a ^ b) & (a ^ result))
                                      : (~(a ^ b) & (a ^ result));
                    hao_set_nzcv(&next, ((result >> sign) & 1) << 3 |
                                 (result == 0) << 2 | carry << 1 | ((ov >> sign) & 1));
                }
            }
            if (rd != 31) next.x[rd] = result;
        } else {
            unsigned opc = (w >> 29) & 3, shift = ((w >> 21) & 3) * 16;
            uint64_t imm = (uint64_t)((w >> 5) & 65535) << shift;
            uint64_t result = opc == 0 ? ~imm : opc == 2 ? imm :
                              (next.x[rd] & ~(UINT64_C(65535) << shift)) | imm;
            if (rd != 31) next.x[rd] = result & mask;
        }
        next.pc += 4;
    }
    *cpu = next;
    return 1;
}
