
#ifndef A2X_VTAIL_H
#define A2X_VTAIL_H
#include <stdint.h>

int a2x_imp_is_variadic(const void *imp);

int a2x_c_vtail_nfixed(const void *fn);

uint64_t a2x_region_room(uint64_t addr);

#ifdef A2X_VTAIL_IMPL
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <dlfcn.h>

uint64_t a2x_region_room(uint64_t addr) {
    mach_vm_address_t a = (mach_vm_address_t)addr; mach_vm_size_t sz = 0;
    vm_region_basic_info_data_64_t bi; mach_msg_type_number_t n = VM_REGION_BASIC_INFO_COUNT_64; mach_port_t ob = MACH_PORT_NULL;
    if (mach_vm_region(mach_task_self(), &a, &sz, VM_REGION_BASIC_INFO_64, (vm_region_info_t)&bi, &n, &ob) != KERN_SUCCESS)
        return 0;
    if (ob != MACH_PORT_NULL) mach_port_deallocate(mach_task_self(), ob);
    if (a > addr || !(bi.protection & VM_PROT_READ)) return 0;
    return a + sz - addr;
}

int a2x_imp_is_variadic(const void *imp) {
    if (!imp) return 0;
    uint64_t lim = a2x_region_room((uint64_t)(uintptr_t)imp);
    int win = lim < 192 ? (int)lim : 192;
    const unsigned char *b = (const unsigned char *)imp;
    for (int i = 0; i + 12 <= win; i++) {

        if ((b[i] == 0xcc && b[i + 1] == 0xcc)
            || (b[i] == 0xc3 && (b[i + 1] == 0xcc || b[i + 1] == 0x90 || b[i + 1] == 0x55
                                 || (b[i + 1] == 0x66 && b[i + 2] == 0x90) || (b[i + 1] == 0x0f && b[i + 2] == 0x1f))))
            break;
        if (b[i] != 0x84 || b[i + 1] != 0xc0) continue;
        int j = i + 2;
        if (b[j] == 0x74) j += 2;
        else if (b[j] == 0x0f && b[j + 1] == 0x84) j += 6;
        else continue;
        if (j + 3 > win) break;
        int mr = -1;
        if (j + 3 <= win && b[j] == 0x0f && (b[j + 1] == 0x29 || b[j + 1] == 0x11)) mr = j + 2;
        if (j + 4 <= win && b[j] == 0x66 && b[j + 1] == 0x0f &&
            (b[j + 2] == 0x29 || b[j + 2] == 0x11 || b[j + 2] == 0x7f)) mr = j + 3;
        if (j + 4 <= win && b[j] == 0xf3 && b[j + 1] == 0x0f && b[j + 2] == 0x7f) mr = j + 3;
        if (j + 4 <= win && b[j] == 0xc5 && (b[j + 1] & 0xfc) == 0xf8) {
            unsigned pp = b[j + 1] & 3, op = b[j + 2];
            if (((op == 0x29 || op == 0x11) && pp <= 1) || (op == 0x7f && (pp == 1 || pp == 2))) mr = j + 3;
        }

        if (mr >= 0 && (b[mr] >> 6) != 3 && ((b[mr] >> 3) & 7) == 0) {

            Dl_info start, guard;
            if (dladdr(imp, &start) && dladdr(b + i, &guard) &&
                start.dli_saddr && guard.dli_saddr &&
                start.dli_saddr != guard.dli_saddr) return 0;
            return 1;
        }
    }
    return 0;
}

int a2x_c_vtail_nfixed(const void *fn) {
    if (!a2x_imp_is_variadic(fn)) return -1;
    uint64_t lim = a2x_region_room((uint64_t)(uintptr_t)fn);
    int win = lim < 192 ? (int)lim : 192;
    const unsigned char *b = (const unsigned char *)fn;

    int nst = 0, sk[24], sb[24]; long sd[24];
    for (int i = 0; i + 8 <= win; i++) {
        if (b[i] == 0x84 && b[i + 1] == 0xc0) break;
        if ((b[i] & 0xfa) != 0x48 || b[i + 1] != 0x89) continue;
        unsigned m = b[i + 2], mod = m >> 6, reg = (m >> 3) & 7, rm = m & 7, rexr = (b[i] >> 2) & 1, rexb = b[i] & 1;
        int k = -1;
        if (!rexr) k = reg == 7 ? 0 : reg == 6 ? 1 : reg == 2 ? 2 : reg == 1 ? 3 : -1;
        else       k = reg == 0 ? 4 : reg == 1 ? 5 : -1;
        if (k < 0 || mod == 3 || (mod == 0 && rm == 5)) continue;
        int o = i + 3;
        if (rm == 4) { if (b[i + 3] != 0x24) continue; o++; }
        int bs = (int)(rm | rexb << 3);
        long d = mod == 0 ? 0 : mod == 1 ? (long)(signed char)b[o] : (long)(int32_t)(b[o] | b[o + 1] << 8 | b[o + 2] << 16 | (uint32_t)b[o + 3] << 24);
        if (nst < 24) { sk[nst] = k; sb[nst] = bs; sd[nst] = d; nst++; }
    }
    int r9b = -1;
    for (int j = 0; j < nst; j++) if (sk[j] == 5) { r9b = sb[j]; break; }
    if (r9b < 0) return -1;
    long disp[6]; int have[6] = {0, 0, 0, 0, 0, 0};
    for (int j = 0; j < nst; j++) if (sb[j] == r9b && !have[sk[j]]) { have[sk[j]] = 1; disp[sk[j]] = sd[j]; }
    int nf = 5;
    while (nf > 0 && have[nf - 1] && disp[nf - 1] == disp[5] - 8L * (5 - (nf - 1))) nf--;
    return nf;
}
#endif
#endif
