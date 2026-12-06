
#include "a64_priv.h"

int a64_fp(a64 *s, uint32_t i) {

    if (B(i, 31, 24) == 0xce
        || (B(i, 31, 24) == 0x4e && B(i, 23, 22) == 0 && B(i, 21, 17) == 0x14 && B(i, 11, 10) == 2)) {
        int r = a64_crypto(s, i);
        if (r != A64_UNDEF) return r;
    }
    if (B(i, 31, 24) == 0x5e) {
        int r = a64_sha(s, i);
        if (r != A64_UNDEF) return r;
    }
    if (!BIT(i, 28)) return a64_simd(s, i);
    if (BIT(i, 30) && !BIT(i, 31)) return a64_simd(s, i);
    return a64_fpsc(s, i);
}
