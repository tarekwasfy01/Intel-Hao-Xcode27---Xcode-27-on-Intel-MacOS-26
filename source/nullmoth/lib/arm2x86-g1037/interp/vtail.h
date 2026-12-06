
#ifndef A2X_VTAIL_H
#define A2X_VTAIL_H
#include <stdint.h>

int a2x_imp_is_variadic(const void *imp);

uint64_t a2x_region_room(uint64_t addr);

#ifdef A2X_VTAIL_IMPL
#include <mach/mach.h>
#include <mach/mach_vm.h>

uint64_t a2x_region_room(uint64_t addr) {
    mach_vm_address_t a = (mach_vm_address_t)addr; mach_vm_size_t sz = 0;
    vm_region_basic_info_data_64_t bi; mach_msg_type_number_t n = VM_REGION_BASIC_INFO_COUNT_64; mach_port_t ob;
    if (mach_vm_region(mach_task_self(), &a, &sz, VM_REGION_BASIC_INFO_64, (vm_region_info_t)&bi, &n, &ob) != KERN_SUCCESS)
        return 0;
    if (a > addr || !(bi.protection & VM_PROT_READ)) return 0;
    return a + sz - addr;
}

int a2x_imp_is_variadic(const void *imp) {
    if (!imp) return 0;
    uint64_t lim = a2x_region_room((uint64_t)(uintptr_t)imp);
    int win = lim < 192 ? (int)lim : 192;
    const unsigned char *b = (const unsigned char *)imp;
    for (int i = 0; i + 12 <= win; i++) {
        if (b[i] == 0xc3 || b[i] == 0xcc) break;
        if (b[i] != 0x84 || b[i + 1] != 0xc0) continue;
        int j = i + 2;
        if (b[j] == 0x74) j += 2;
        else if (b[j] == 0x0f && b[j + 1] == 0x84) j += 6;
        else continue;
        if (j + 3 > win) break;
        if (b[j] == 0x0f && (b[j + 1] == 0x29 || b[j + 1] == 0x11)) return 1;
        if (b[j] == 0x66 && b[j + 1] == 0x0f && (b[j + 2] == 0x29 || b[j + 2] == 0x11)) return 1;
        if (b[j] == 0xc5 && (b[j + 2] == 0x29 || b[j + 2] == 0x11)) return 1;
    }
    return 0;
}
#endif
#endif
