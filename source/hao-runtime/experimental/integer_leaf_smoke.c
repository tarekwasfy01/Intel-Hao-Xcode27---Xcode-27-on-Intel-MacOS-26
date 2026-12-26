#include "hao/cpu.h"
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

static uint64_t state = 0x123456789abcdef0ull;
static uint64_t random_word(void)
{
    state ^= state << 13;
    state ^= state >> 7;
    state ^= state << 17;
    return state;
}

int main(int argc, char **argv)
{
    if (argc != 2) return 2;
    void *lib = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!lib) { fprintf(stderr, "%s\n", dlerror()); return 2; }
    int (*step)(hao_cpu *, const uint32_t *, size_t) = dlsym(lib, "hao_cpu_leaf");
    if (!step) return 2;
    for (unsigned i = 0; i < 100000; i++) {
        hao_cpu original = {0};
        for (unsigned r = 0; r < 32; r++) original.x[r] = random_word();
        original.pc = 0x1000;
        original.flags = HAO_FL_BASE | HAO_FL_CF;
        uint32_t word;
        if ((i & 3) == 1) {
            word = 0x11000000u | ((uint32_t)random_word() & 0xe07fffffu);
        } else if ((i & 3) >= 2) {
            unsigned sf = random_word() & 1;
            unsigned logical = (i & 3) == 2;
            unsigned shift = random_word() % (logical ? 4 : 3);
            unsigned amount = random_word() % (sf ? 64 : 32);
            word = (logical ? 0x0a000000u : 0x0b000000u) |
                   sf << 31 | ((uint32_t)random_word() & 0x60000000u) |
                   shift << 22 | (logical ? ((uint32_t)random_word() & 0x00200000u) : 0) |
                   ((uint32_t)random_word() & 0x001f03ffu) | amount << 10;
        } else {
            unsigned sf = random_word() & 1, opc = (unsigned[]){0, 2, 3}[random_word() % 3];
            unsigned hw = random_word() % (sf ? 4 : 2);
            word = 0x12800000u | sf << 31 | opc << 29 | hw << 21 |
                   ((uint32_t)random_word() & 0x1fffffu);
        }
        hao_cpu expected = original, actual = original;
        if (a64_exec(&expected, word, expected.pc) || !step(&actual, &word, 1) ||
            memcmp(expected.x, actual.x, sizeof(actual.x)) ||
            expected.pc != actual.pc || expected.flags != actual.flags) {
            fprintf(stderr, "Mismatch at %u: %08x\n", i, word);
            return 1;
        }
    }
    hao_cpu cpu = {0}, before = cpu;
    uint32_t invalid = 0xd503201f;
    if (step(&cpu, &invalid, 1) || memcmp(&cpu, &before, sizeof(cpu))) return 1;
    dlclose(lib);
    puts("PASS: 100000 integer instructions match Hao; unsupported input leaves state unchanged.");
    return 0;
}
