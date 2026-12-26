#include "hao/cpu.h"
#include <assert.h>
#include <stdio.h>

int hao_unicorn_leaf(hao_cpu *, const uint32_t *, size_t);

int main(void)
{
    hao_cpu cpu = {0};
    cpu.pc = 0x2000;
    cpu.x[0] = 41;
    cpu.flags = HAO_FL_BASE | HAO_FL_CF;
    const uint32_t add[] = {0x91000400}; /* add x0, x0, #1 */
    assert(hao_unicorn_leaf(&cpu, add, 1));
    assert(cpu.x[0] == 42 && cpu.pc == 0x2004);
    assert((cpu.flags & HAO_FL_CF) != 0);
    const uint32_t load[] = {0xf9400000}; /* ldr x0, [x0] */
    assert(!hao_unicorn_leaf(&cpu, load, 1));
    assert(cpu.x[0] == 42 && cpu.pc == 0x2004);
    cpu.x[0] = UINT64_MAX;
    const uint32_t adds[] = {0xb1000400}; /* adds x0, x0, #1 */
    assert(hao_unicorn_leaf(&cpu, adds, 1));
    assert(cpu.x[0] == 0 && (cpu.flags & HAO_FL_ZF) && !(cpu.flags & HAO_FL_CF));
    puts("Unicorn leaf smoke passed");
    return 0;
}
