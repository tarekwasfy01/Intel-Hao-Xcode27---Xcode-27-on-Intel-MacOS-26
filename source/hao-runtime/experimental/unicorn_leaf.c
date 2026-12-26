/* Optional register-only AArch64 leaf execution adapter.
 * The caller must retain ownership of dispatch and native transitions.
 * Only a small set of non-memory, non-branch instructions is accepted.
 */
#include "hao/cpu.h"
#include "hao/unicorn_leaf.h"
#include <unicorn/unicorn.h>
#include <unicorn/arm64.h>
#include <stdio.h>
#include <stdlib.h>
#include <pthread.h>

static pthread_once_t engine_once = PTHREAD_ONCE_INIT;
static pthread_key_t engine_key;
static int engine_key_ready;
static void close_engine(void *ptr) { if (ptr) uc_close((uc_engine *)ptr); }
static void init_engine_key(void) { engine_key_ready = pthread_key_create(&engine_key, close_engine) == 0; }

static uc_engine *thread_engine(void)
{
    pthread_once(&engine_once, init_engine_key);
    if (!engine_key_ready) return NULL;
    uc_engine *uc = pthread_getspecific(engine_key);
    if (uc) return uc;
    if (uc_open(UC_ARCH_ARM64, UC_MODE_ARM, &uc) != UC_ERR_OK) return NULL;
    if (uc_mem_map(uc, 0x10000, 4096, UC_PROT_ALL) != UC_ERR_OK ||
        pthread_setspecific(engine_key, uc) != 0) {
        uc_close(uc);
        return NULL;
    }
    return uc;
}

int hao_unicorn_leaf(hao_cpu *cpu, const uint32_t *words, size_t count)
{
    if (!cpu || !words || !count || count > 256 || (cpu->pc & 3) ||
        cpu->pc > UINT64_MAX - count * 4) return 0;
    for (size_t i = 0; i < count; i++) if (!hao_unicorn_leaf_instruction(words[i])) return 0;
    uc_engine *uc = thread_engine();
    if (!uc) return 0;
    /* A private code page prevents guest instructions accessing host memory. */
    const uint64_t base = 0x10000;
    int ok = uc_mem_write(uc, base, words, count * sizeof(*words)) == UC_ERR_OK &&
             uc_ctl_remove_cache(uc, base, base + 4096) == UC_ERR_OK;
    int regs[32] = { UC_ARM64_REG_X0 };
    for (int i = 0; i < 29; i++) regs[i] = UC_ARM64_REG_X0 + i;
    regs[29] = UC_ARM64_REG_X29;
    regs[30] = UC_ARM64_REG_X30;
    regs[31] = UC_ARM64_REG_SP;
    for (int i = 0; ok && i < 32; i++)
        ok = uc_reg_write(uc, regs[i], &cpu->x[i]) == UC_ERR_OK;
    uint64_t flags = cpu->flags;
    uint64_t nzcv = ((flags & HAO_FL_SF) ? 1ull << 31 : 0) |
                    ((flags & HAO_FL_ZF) ? 1ull << 30 : 0) |
                    ((flags & HAO_FL_CF) ? 0 : 1ull << 29) |
                    ((flags & HAO_FL_OF) ? 1ull << 28 : 0);
    if (ok) ok = uc_reg_write(uc, UC_ARM64_REG_NZCV, &nzcv) == UC_ERR_OK;
    if (ok) ok = uc_emu_start(uc, base, base + count * 4, 100000, count) == UC_ERR_OK;
    uint64_t end = 0, values[32];
    if (ok) ok = uc_reg_read(uc, UC_ARM64_REG_PC, &end) == UC_ERR_OK && end == base + count * 4;
    for (int i = 0; ok && i < 32; i++)
        ok = uc_reg_read(uc, regs[i], &values[i]) == UC_ERR_OK;
    if (ok) ok = uc_reg_read(uc, UC_ARM64_REG_NZCV, &nzcv) == UC_ERR_OK;
    if (!ok) return 0;
    for (int i = 0; i < 32; i++) cpu->x[i] = values[i];
    cpu->flags = HAO_FL_BASE | ((nzcv & (1ull << 31)) ? HAO_FL_SF : 0) |
                 ((nzcv & (1ull << 30)) ? HAO_FL_ZF : 0) |
                 ((nzcv & (1ull << 29)) ? 0 : HAO_FL_CF) |
                 ((nzcv & (1ull << 28)) ? HAO_FL_OF : 0);
    cpu->pc += count * 4;
    static int reported;
    if (getenv("INTEL_HAO_UNICORN_TRACE") &&
        !__atomic_exchange_n(&reported, 1, __ATOMIC_RELAXED))
        fprintf(stderr, "[Hao Unicorn] Executed a register-only instruction.\n");
    return 1;
}

/* Generic leaf backend ABI, also available to the multi-backend loader. */
int hao_cpu_leaf(hao_cpu *cpu, const uint32_t *words, size_t count)
{
    return hao_unicorn_leaf(cpu, words, count);
}
