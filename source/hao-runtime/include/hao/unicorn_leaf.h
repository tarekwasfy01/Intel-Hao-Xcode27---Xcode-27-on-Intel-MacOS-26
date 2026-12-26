#ifndef HAO_UNICORN_LEAF_H
#define HAO_UNICORN_LEAF_H
#include <stdint.h>
static inline int hao_unicorn_leaf_instruction(uint32_t insn)
{
    return (insn & 0x1f000000u) == 0x11000000u ||
           (insn & 0x1f800000u) == 0x12800000u ||
           (insn & 0x1f000000u) == 0x0a000000u ||
           (insn & 0x1f200000u) == 0x0b000000u;
}
#endif
