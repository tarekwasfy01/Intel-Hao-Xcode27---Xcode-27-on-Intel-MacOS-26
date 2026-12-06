
#pragma once
#include <stdint.h>

typedef struct a64 {
    uint64_t x[31];
    uint64_t sp;
    uint64_t pc;
    uint64_t nzcv;
    uint64_t fpcr, fpsr;
    _Alignas(16) uint8_t v[32][16];
    uint64_t tsd;
    uint64_t tpidr2;
    uint64_t (*cntvct)(void);

    uint64_t excl_addr, excl_val[2];
    int excl_size;
    int excl_pair;

    uint8_t argw;
} a64;

enum {
    A64_NEXT = 0,
    A64_JUMP,
    A64_CALL,
    A64_RET,
    A64_SVC,
    A64_BRK,
    A64_UNDEF,
};

int a64_step(a64 *s, uint32_t insn);
const char *a64_event_name(int ev);
