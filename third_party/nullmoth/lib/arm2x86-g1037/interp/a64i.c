
#include "a64_priv.h"

int a64_step(a64 *s, uint32_t i) {
    unsigned op0 = B(i, 28, 25);

    if ((op0 & 0xe) == 0x8) return a64_dp_imm(s, i);
    if ((op0 & 0xe) == 0xa) return a64_br_sys(s, i);
    if ((op0 & 0x5) == 0x4) return a64_ldst(s, i);
    if ((op0 & 0x7) == 0x5) return a64_dp_reg(s, i);
    if ((op0 & 0x7) == 0x7) return a64_fp(s, i);

    if (op0 == 0 && B(i, 31, 16) == 0) return A64_BRK;

    return A64_UNDEF;
}

const char *a64_event_name(int ev) {
    switch (ev) {
    case A64_NEXT:  return "next";
    case A64_JUMP:  return "jump";
    case A64_CALL:  return "call";
    case A64_RET:   return "ret";
    case A64_SVC:   return "svc";
    case A64_BRK:   return "trap";
    default:        return "unimplemented";
    }
}
