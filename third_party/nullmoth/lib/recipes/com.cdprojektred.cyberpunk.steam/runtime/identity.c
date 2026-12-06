
#include <errno.h>
#include <string.h>
#include <stdlib.h>
#include <unistd.h>
#include <sys/mman.h>
#include <sys/sysctl.h>
#include <sys/utsname.h>
#include <pthread.h>
#include "identity_gen.h"
#define NID (sizeof kId / sizeof kId[0])
#define ARM_PAGE 16384UL
static const struct idrow *find(const char *k) { for (unsigned i = 0; i < NID; i++) if (!strcmp(kId[i].k, k)) return &kId[i]; return 0; }
static int answer(const struct idrow *r, void *old, size_t *oldlen, void *newp) {
    if (newp) { errno = EPERM; return -1; }
    if (r->t == '-') { errno = ENOENT; return -1; }
    if (r->t == 'S') { size_t n = strlen(r->s) + 1;
        if (old) { if (!oldlen || *oldlen < n) { errno = ENOMEM; return -1; } memcpy(old, r->s, n); }
        if (oldlen) *oldlen = n; return 0; }
    size_t n = r->t == 'Q' ? 8 : 4;
    if (old) { if (!oldlen || *oldlen < n) { errno = ENOMEM; return -1; }
        if (n == 8) { long long v = r->i; memcpy(old, &v, 8); } else { int v = (int)r->i; memcpy(old, &v, 4); } }
    if (oldlen) *oldlen = n; return 0;
}
int __arm2x86_id_sysctlbyname(const char *name, void *old, size_t *oldlen, void *newp, size_t newlen) {
    const struct idrow *r = name ? find(name) : 0;
    if (r) return answer(r, old, oldlen, newp);
    return sysctlbyname(name, old, oldlen, newp, newlen);
}
int __arm2x86_id_sysctlnametomib(const char *name, int *mib, size_t *sz) {
    const struct idrow *r = name ? find(name) : 0;
    if (r && sysctlnametomib(name, mib, sz) != 0) { if (!sz || *sz < 1) { errno = ENOMEM; return -1; }
        mib[0] = 0x7f00 + (int)(r - kId); *sz = 1; return 0; }
    return sysctlnametomib(name, mib, sz);
}

static int identity_brand_mib[CTL_MAXNAME];
static size_t identity_brand_mib_count;
static pthread_once_t identity_brand_once = PTHREAD_ONCE_INIT;
static void identity_find_brand_mib(void) {
    size_t count = CTL_MAXNAME;
    if (!sysctlnametomib("machdep.cpu.brand_string", identity_brand_mib, &count)) identity_brand_mib_count = count;
}
int __arm2x86_id_sysctl(int *mib, unsigned n, void *old, size_t *oldlen, void *newp, size_t newlen) {
    if (n == 1 && mib[0] >= 0x7f00 && mib[0] < 0x7f00 + (int)NID) return answer(&kId[mib[0] - 0x7f00], old, oldlen, newp);
    if (n == 2 && mib[0] == CTL_HW) {
        const char *k = mib[1] == HW_MACHINE ? "hw.machine" : mib[1] == HW_MODEL ? "hw.model" : mib[1] == HW_PAGESIZE ? "hw.pagesize" :
                        mib[1] == HW_CACHELINE ? "hw.cachelinesize" : mib[1] == HW_L1ICACHESIZE ? "hw.l1icachesize" :
                        mib[1] == HW_L1DCACHESIZE ? "hw.l1dcachesize" : mib[1] == HW_L2CACHESIZE ? "hw.l2cachesize" : 0;
        const struct idrow *r = k ? find(k) : 0;
        if (r) return answer(r, old, oldlen, newp);
    }
    pthread_once(&identity_brand_once, identity_find_brand_mib);
    if (identity_brand_mib_count && n == identity_brand_mib_count &&
        !memcmp(mib, identity_brand_mib, n * sizeof *mib))
        return answer(find("machdep.cpu.brand_string"), old, oldlen, newp);
    return sysctl(mib, n, old, oldlen, newp, newlen);
}
int __arm2x86_id_uname(struct utsname *u) {
    int rc = uname(u); if (rc) return rc;
    strlcpy(u->machine, "arm64", sizeof u->machine);
    char *p = strstr(u->version, "RELEASE_X86_64");
    if (p) { *p = 0; strlcat(u->version, "RELEASE_ARM64_T6020", sizeof u->version); }
    return 0;
}
int __arm2x86_id_getpagesize(void) { return (int)ARM_PAGE; }
long __arm2x86_id_sysconf(int name) { if (name == _SC_PAGESIZE) return (long)ARM_PAGE; return sysconf(name); }

#define ARM_ROUND(n) (((size_t)(n) + ARM_PAGE - 1) & ~(size_t)(ARM_PAGE - 1))
static void *page_reserve(size_t want, int prot, int flags) {
    size_t len = ARM_ROUND(want), big = len + ARM_PAGE;
    char *p = mmap(0, big, prot, (flags & ~MAP_FIXED) | MAP_ANON | MAP_PRIVATE, -1, 0); if (p == MAP_FAILED) return p;
    char *a = (char *)(((unsigned long)p + ARM_PAGE - 1) & ~(ARM_PAGE - 1));
    if (a > p) munmap(p, (size_t)(a - p));
    if (p + big > a + len) munmap(a + len, (size_t)(p + big - (a + len)));
    return a;
}
void *__arm2x86_id_mmap(void *addr, size_t len, int prot, int flags, int fd, off_t off) {
    if (addr || (flags & MAP_FIXED) || !len) return mmap(addr, len, prot, flags, fd, off);
    if (fd == -1 && (flags & MAP_ANON)) return page_reserve(len, prot, flags);

    char *a = page_reserve(len, prot, MAP_PRIVATE); if (a == MAP_FAILED) return a;
    void *f = mmap(a, len, prot, flags | MAP_FIXED, fd, off);
    if (f == MAP_FAILED) { int e = errno; munmap(a, ARM_ROUND(len)); errno = e; }
    return f;
}
int __arm2x86_id_munmap(void *addr, size_t len) { return munmap(addr, ARM_ROUND(len)); }
int __arm2x86_id_mprotect(void *addr, size_t len, int prot) { return mprotect(addr, ARM_ROUND(len), prot); }
int __arm2x86_id_madvise(void *addr, size_t len, int advice) { return madvise(addr, ARM_ROUND(len), advice); }

#include <mach/mach.h>
#include <mach/thread_policy.h>
kern_return_t __arm2x86_id_thread_policy_set(thread_act_t t, thread_policy_flavor_t f, thread_policy_t p, mach_msg_type_number_t n) {
    if (f == THREAD_AFFINITY_POLICY) return KERN_NOT_SUPPORTED;
    return thread_policy_set(t, f, p, n);
}

unsigned long __arm2x86_id_vm_page_size = ARM_PAGE, __arm2x86_id_vm_page_mask = ARM_PAGE - 1;
int __arm2x86_id_vm_page_shift = 14;
