#include "hao/cpu.h"
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
int main(int argc, char **argv) {
    if (argc != 2) return 2;
    void *lib = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!lib) { fprintf(stderr, "%s\n", dlerror()); return 3; }
    int (*step)(hao_cpu *, const uint32_t *, size_t) = dlsym(lib, "hao_cpu_leaf");
    if (!step) return 4;
    hao_cpu cpu = {0};
    cpu.pc = 0x4000;
    cpu.flags = HAO_FL_BASE;
    uint32_t mov = 0xd2800500; /* mov x0, #40 */
    uint32_t add = 0x91000800; /* add x0, x0, #2 */
    if (!step(&cpu, &mov, 1) || cpu.x[0] != 40 || cpu.pc != 0x4004 ||
        !step(&cpu, &add, 1) || cpu.x[0] != 42 || cpu.pc != 0x4008) {
        fprintf(stderr, "Unexpected x0=%llu pc=%llx\n", (unsigned long long)cpu.x[0], (unsigned long long)cpu.pc);
        return 5;
    }
    puts("Dynarmic leaf smoke passed");
    return 0;
}
