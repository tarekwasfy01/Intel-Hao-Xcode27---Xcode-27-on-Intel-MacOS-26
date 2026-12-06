
#include <stdatomic.h>
#include "a2x_diag.h"
#include <stdio.h>
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/mman.h>
#include <execinfo.h>
#include <math.h>

static int shim_verbose(void) {
    static int v = -1;
    if (v < 0) { const char *e = getenv("ARM2X86_SHIM_VERBOSE"), *d = getenv("NM_ARM_DEBUG"); v = (e && *e && *e != '0') || (d && *d && *d != '0'); }
    return v;
}
#include <time.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <signal.h>
#include <pthread.h>
#include <libunwind.h>

__attribute__((weak)) char *const __arm2x86_rsv_base = 0;
__attribute__((weak)) const unsigned long __arm2x86_rsv_len = 0;
static void claim(unsigned long long lo, size_t len, const char *what) {
    if (__arm2x86_rsv_base && __arm2x86_rsv_len) {
        unsigned long long r0 = (unsigned long long)(uintptr_t)__arm2x86_rsv_base;
        if (lo >= r0 && lo + len <= r0 + __arm2x86_rsv_len) return;
    }
    mach_vm_address_t a = (mach_vm_address_t)lo;
    kern_return_t kr = mach_vm_allocate(mach_task_self(), &a, (mach_vm_size_t)len, VM_FLAGS_FIXED);
    if (kr != KERN_SUCCESS) {

        unsigned long long cur = lo, end = lo + len;
        mach_vm_address_t ra = 0; mach_vm_size_t rs = 0; natural_t depth = 0;
        vm_region_submap_info_data_64_t si; kern_return_t rk = KERN_SUCCESS;
        while (cur < end) {
            depth = 0;
            for (;;) {
                mach_msg_type_number_t cnt = VM_REGION_SUBMAP_INFO_COUNT_64;
                ra = (mach_vm_address_t)cur;
                rk = mach_vm_region_recurse(mach_task_self(), &ra, &rs, &depth, (vm_region_recurse_info_t)&si, &cnt);
                if (rk != KERN_SUCCESS || !si.is_submap) break;
                depth++;
            }
            if (rk != KERN_SUCCESS || ra > cur || si.share_mode != SM_EMPTY) break;
            cur = ra + rs;
        }
        if (cur >= end) return;
        fprintf(stderr, "[shim] claim %s: stops at 0x%llx — leaf 0x%llx+0x%llx share_mode %d user_tag %u rk=%d\n",
                what, cur, (unsigned long long)ra, (unsigned long long)rs,
                rk == KERN_SUCCESS ? si.share_mode : -1, rk == KERN_SUCCESS ? si.user_tag : 0, rk);
        fprintf(stderr, "FATAL: %s 0x%llx+%zu is already mapped in this process (kr=%d) — "
                        "refusing to MAP_FIXED over it\n", what, lo, len, kr);
        abort();
    }
}

#define MH_MAGIC_64  0xfeedfacfu
#define LC_SEGMENT_64 0x19u

__thread unsigned long __arm_sp;

__thread unsigned long __arm_fpcr;

void __arm2x86_trace(unsigned long pc, unsigned long x0, unsigned long x1, unsigned long x8, unsigned long x9, unsigned long x19,
                     unsigned long x20, unsigned long x21, unsigned long x22, unsigned long x23, unsigned long x30, unsigned long sp) {
    static unsigned long n;
    if (n++ > 20000) return;
    fprintf(stderr, "[trace] %lx x0=%lx x1=%lx x8=%lx x9=%lx x19=%lx x20=%lx x21=%lx x22=%lx x23=%lx x30=%lx sp=%lx\n",
            pc, x0, x1, x8, x9, x19, x20, x21, x22, x23, x30, sp);
}
void __arm2x86_set_fpcr(unsigned long v) {
    static const unsigned rc[4] = {0x0000u, 0x4000u, 0x2000u, 0x6000u};
    unsigned m; __asm__ volatile("stmxcsr %0" : "=m"(m));
    m &= ~(0x8040u | 0x6000u);
    if (v & (1UL << 24)) m |= 0x8040u;
    m |= rc[(v >> 22) & 3];
    __asm__ volatile("ldmxcsr %0" :: "m"(m));
}

unsigned long __arm2x86_cntpct(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }

__thread unsigned long __arm_xr[96] __attribute__((aligned(16)));

#define STACK_SZ (8UL << 20)

unsigned long __arm_text_base;
unsigned long __arm_text_size;

static void die(const char *m) { fprintf(stderr, "FATAL: %s\n", m); abort(); }

#include <mach-o/dyld.h>
extern const struct mach_header *dyld_image_header_containing_address(const void *addr);
static int bt_own(unsigned long ip) { return dyld_image_header_containing_address((const void *)ip) == _dyld_get_image_header(0); }

static const char *own_name(void) {
    const char *p = _dyld_get_image_name(0);
    if (!p) return "/<this image>(atos)";
    const char *b = strrchr(p, '/');
    return b ? b : p;
}

static FILE *g_errf;
static unsigned long a2x_cbarg_raw(unsigned long v);
static int mincore_ok(void *p) {

    char v = 0; unsigned long pg = (unsigned long)p & ~4095UL;
    return mincore((void *)pg, 4096, &v) == 0 && (v & MINCORE_INCORE);
}

struct a2x_ent { unsigned long long addr; void *fn; };
extern const struct a2x_ent __arm2x86_fnmap[];
extern const unsigned long long __arm2x86_fnmap_n;
static void crash_bt(int sig, siginfo_t *si, void *ucv) {
    ucontext_t *uc = (ucontext_t *)ucv; unw_context_t ctx; unw_cursor_t cur;

    if (sig == SIGBUS || sig == SIGSEGV) {
        unsigned long rip = uc->uc_mcontext->__ss.__rip;
        if (rip == (unsigned long)si->si_addr) {
            unsigned long door = a2x_cbarg_raw(rip);

            if (getenv("ARM2X86_TRACE_CB"))
                fprintf(g_errf ? g_errf : stderr, "[cb] native called guest 0x%lx -> %s\n",
                        rip, door != rip ? "recovered" : "NO FNMAP ENTRY");
            if (door != rip) { uc->uc_mcontext->__ss.__rip = door; return; }
        }
    }

    static _Thread_local int a2x_in_report;
    if (a2x_in_report) _exit(128 + sig);
    a2x_in_report = 1;
    memset(&ctx, 0, sizeof ctx); memcpy(&ctx, &uc->uc_mcontext->__ss, sizeof uc->uc_mcontext->__ss);
    fprintf(g_errf ? g_errf : stderr, "[xlat2] CRASH signal %d at rip %p, fault address %p, rsp %p\n", sig, (void *)uc->uc_mcontext->__ss.__rip,
            si->si_addr, (void *)uc->uc_mcontext->__ss.__rsp);

    fprintf(g_errf ? g_errf : stderr,
            "[xlat2]   rax=%016llx rbx=%016llx rcx=%016llx rdx=%016llx\n"
            "[xlat2]   rsi=%016llx rdi=%016llx rbp=%016llx  r8=%016llx\n"
            "[xlat2]    r9=%016llx r10=%016llx r11=%016llx r12=%016llx\n"
            "[xlat2]   r13=%016llx r14=%016llx r15=%016llx\n",
            (unsigned long long)uc->uc_mcontext->__ss.__rax, (unsigned long long)uc->uc_mcontext->__ss.__rbx,
            (unsigned long long)uc->uc_mcontext->__ss.__rcx, (unsigned long long)uc->uc_mcontext->__ss.__rdx,
            (unsigned long long)uc->uc_mcontext->__ss.__rsi, (unsigned long long)uc->uc_mcontext->__ss.__rdi,
            (unsigned long long)uc->uc_mcontext->__ss.__rbp, (unsigned long long)uc->uc_mcontext->__ss.__r8,
            (unsigned long long)uc->uc_mcontext->__ss.__r9,  (unsigned long long)uc->uc_mcontext->__ss.__r10,
            (unsigned long long)uc->uc_mcontext->__ss.__r11, (unsigned long long)uc->uc_mcontext->__ss.__r12,
            (unsigned long long)uc->uc_mcontext->__ss.__r13, (unsigned long long)uc->uc_mcontext->__ss.__r14,
            (unsigned long long)uc->uc_mcontext->__ss.__r15);

    {
        Dl_info wdi;
        const char *wsym = (dladdr((void *)uc->uc_mcontext->__ss.__rip, &wdi) && wdi.dli_sname)
                           ? wdi.dli_sname : "";
        if (strstr(wsym, "weak_") || strstr(wsym, "Weak")) {
            unsigned long long wcand[2] = { (unsigned long long)uc->uc_mcontext->__ss.__r14,
                                            (unsigned long long)uc->uc_mcontext->__ss.__rcx };
            const char *wname[2] = { "r14", "rcx" };
            int wc;
            for (wc = 0; wc < 2; wc++) {
                unsigned long wb = (unsigned long)wcand[wc];
                fprintf(g_errf ? g_errf : stderr,
                        "[xlat2]   weakdump %s=0x%lx  (faulting symbol %s)\n", wname[wc], wb, wsym);
                if (!wb || (wb & 7)) { fprintf(g_errf ? g_errf : stderr,
                        "[xlat2]     not an aligned pointer, skipped\n"); continue; }
                if (wc == 1 && wcand[1] == wcand[0]) { fprintf(g_errf ? g_errf : stderr,
                        "[xlat2]     same as r14, not repeated\n"); continue; }
                int woff;
                for (woff = 0; woff < 512; woff += 64) {
                    unsigned long long *wq = (unsigned long long *)(wb + woff);
                    if (!mincore_ok((void *)(wb + woff))) {
                        fprintf(g_errf ? g_errf : stderr, "[xlat2]     +0x%03x unreadable\n", woff);
                        break;
                    }
                    fprintf(g_errf ? g_errf : stderr,
                        "[xlat2]     +0x%03x %016llx %016llx %016llx %016llx %016llx %016llx %016llx %016llx\n",
                        woff, wq[0], wq[1], wq[2], wq[3], wq[4], wq[5], wq[6], wq[7]);
                }

                if (mincore_ok((void *)wb)) {
                    unsigned long long d0 = *(unsigned long long *)wb;
                    unsigned long ref = (unsigned long)(0ULL - d0);
                    unsigned long long isa = (ref > 0x1000 && !(ref & 7) && mincore_ok((void *)ref))
                                             ? (*(unsigned long long *)ref & 0x00007ffffffffff8ULL) : 0;
                    fprintf(g_errf ? g_errf : stderr,
                        "[xlat2]     disguised referent = 0x%lx  its masked isa = 0x%llx%s\n",
                        ref, isa, isa ? "" : "  (unreadable - probably NOT a weak_entry_t)");
                }
            }
        }
    }

    {
        unsigned long fa = (unsigned long)si->si_addr;
        thread_act_array_t tlist = 0; mach_msg_type_number_t tn = 0;
        if (fa && task_threads(mach_task_self(), &tlist, &tn) == KERN_SUCCESS) {
            int owner = 0; unsigned i;
            fprintf(g_errf ? g_errf : stderr,
                    "[xlat2]   live threads at crash time: %u\n", (unsigned)tn);
            for (i = 0; i < (unsigned)tn; i++) {
                pthread_t pt = pthread_from_mach_thread_np(tlist[i]);
                if (!pt) { fprintf(g_errf ? g_errf : stderr,
                        "[xlat2]     mach thread %u: no pthread (not a pthread)\n", tlist[i]); continue; }
                unsigned long hi = (unsigned long)pthread_get_stackaddr_np(pt);
                unsigned long lo = hi - (unsigned long)pthread_get_stacksize_np(pt);
                int has = (fa >= lo && fa < hi);
                if (has) owner = 1;
                fprintf(g_errf ? g_errf : stderr,
                        "[xlat2]     thread %-6u stack 0x%lx..0x%lx (%lu KB)%s\n",
                        tlist[i], lo, hi, (hi - lo) / 1024,
                        has ? "   <== CONTAINS THE FAULT ADDRESS" : "");
            }
            fprintf(g_errf ? g_errf : stderr,
                    "[xlat2]   VERDICT: fault address %p is %s a live thread's stack%s\n",
                    (void *)fa, owner ? "INSIDE" : "NOT inside ANY",
                    owner ? "  (so the frame's thread still exists - a scribble, not an abandoned frame)"
                          : "  (so its thread has EXITED and the stack was unmapped - abandoned frame confirmed)");
            vm_deallocate(mach_task_self(), (vm_address_t)tlist, tn * sizeof(*tlist));
        }
    }

    {
        unsigned long long rdi_ = uc->uc_mcontext->__ss.__rdi;
        if (rdi_ > 0x1000 && !(rdi_ & 7)) {

            if (!mincore_ok((void *)rdi_)) goto no_class;
            fprintf(g_errf ? g_errf : stderr,
                    "[xlat2]   rdi as metadata: kind=0x%llx isa/super=0x%llx descriptor(+0x40)=0x%llx ro(+0x20)=0x%llx\n",
                    *(unsigned long long *)rdi_, *(unsigned long long *)(rdi_ + 8),
                    *(unsigned long long *)(rdi_ + 0x40), *(unsigned long long *)(rdi_ + 0x20));

            {
                unsigned long long vwt = mincore_ok((void *)(rdi_ - 8)) ? *(unsigned long long *)(rdi_ - 8) : 0xdeadULL;
                unsigned long long g0  = mincore_ok((void *)(rdi_ + 0x10)) ? *(unsigned long long *)(rdi_ + 0x10) : 0xdeadULL;
                unsigned long long g0v = (g0 > 0x1000 && !(g0 & 7) && mincore_ok((void *)(g0 - 8)))
                                         ? *(unsigned long long *)(g0 - 8) : 0xdeadULL;
                fprintf(g_errf ? g_errf : stderr,
                        "[xlat2]   rdi vwt(-8)=0x%llx  generic_arg0(+0x10)=0x%llx  its vwt(-8)=0x%llx%s\n",
                        vwt, g0, g0v, g0v == 0 ? "   <== NULL VALUE WITNESS TABLE" : "");
            }
        }
no_class: ;
    }

    const unsigned long *safe_sp = (const unsigned long *)uc->uc_mcontext->__ss.__rsp;
    {
        const size_t pg = 4096;
        unsigned long p = (unsigned long)safe_sp & ~(unsigned long)(pg - 1);
        char vec = 0; int ok = 0;
        for (int tries = 0; tries < 4096; tries++, p += pg) {

            vec = 0;
            if (mincore((void *)p, pg, &vec) == 0 && (vec & 1)) { ok = 1; break; }
        }
        if (!ok) {
            fprintf(g_errf ? g_errf : stderr, "[xlat2]   rsp %p is unmapped and no mapped page within 16 MB above it"
                    " — stack overflow, no scan possible\n", (void *)uc->uc_mcontext->__ss.__rsp);
            safe_sp = 0;
        } else if (p != ((unsigned long)safe_sp & ~(unsigned long)(pg - 1))) {
            fprintf(g_errf ? g_errf : stderr, "[xlat2]   rsp %p is PAST THE GUARD PAGE (stack overflow); first mapped"
                    " page is %p, scanning from there\n", (void *)uc->uc_mcontext->__ss.__rsp, (void *)p);
            safe_sp = (const unsigned long *)p;
        }
    }
    int nframes = 0;

    if (safe_sp == (const unsigned long *)uc->uc_mcontext->__ss.__rsp && unw_init_local(&cur, &ctx) == 0)
        for (int i = 0; i < 48; i++) {
            unw_word_t ip = 0, sp = 0, off = 0; char nm[160] = ""; Dl_info di;
            unw_get_reg(&cur, UNW_REG_IP, &ip); unw_get_reg(&cur, UNW_REG_SP, &sp);
            const char *im = 0;
            if (bt_own(ip)) im = own_name();
            else { unw_get_proc_name(&cur, nm, sizeof nm, &off); im = dladdr((void *)ip, &di) && di.dli_fname ? strrchr(di.dli_fname, '/') : 0; }
            fprintf(g_errf ? g_errf : stderr, "[xlat2]   #%-2d %p sp %p  %s+0x%lx  %s\n", i, (void *)ip, (void *)sp, nm, (unsigned long)off, im ? im + 1 : "?");
            nframes++;
            if (unw_step(&cur) <= 0) break;
        }

    if (nframes <= 1 && safe_sp) {
        const unsigned long *sp = safe_sp;
        fprintf(g_errf ? g_errf : stderr, "[xlat2]   unwind stopped at %d frame(s) — scanning the stack for return addresses\n", nframes);
        for (int i = 0, shown = 0; i < 256 && shown < 16; i++) {
            unsigned long v = sp[i];
            if (v < 0x1000) continue;
            Dl_info di;
            if (bt_own(v))
                fprintf(g_errf ? g_errf : stderr, "[xlat2]   s%-2d [rsp+0x%03x] %p  %s\n", shown++, i * 8, (void *)v, own_name() + 1);
            else if (dladdr((void *)v, &di) && di.dli_fname) {
                const char *b = strrchr(di.dli_fname, '/');
                fprintf(g_errf ? g_errf : stderr, "[xlat2]   s%-2d [rsp+0x%03x] %p  %s+0x%lx  %s\n", shown++, i * 8, (void *)v,
                        di.dli_sname ? di.dli_sname : "?", di.dli_saddr ? v - (unsigned long)di.dli_saddr : 0UL, b ? b + 1 : di.dli_fname);
            }
        }
    }

    {
        unsigned long fa = (unsigned long)si->si_addr, rsp_ = uc->uc_mcontext->__ss.__rsp;
        if (safe_sp && fa + 4096 >= rsp_ && fa <= rsp_ + 4096) {
            const unsigned long *sp = safe_sp;
            static unsigned long seen[64]; static unsigned cnt[64]; int n = 0;
            fprintf(g_errf ? g_errf : stderr, "[xlat2]   STACK EXHAUSTED (fault %p is at rsp %p) — counting repeated frames\n",
                    (void *)fa, (void *)rsp_);
            for (int i = 0; i < 65536; i++) {
                unsigned long v = sp[i];
                if (v < 0x1000 || !bt_own(v)) continue;
                int k = 0; for (; k < n; k++) if (seen[k] == v) { cnt[k]++; break; }
                if (k == n && n < 64) { seen[n] = v; cnt[n] = 1; n++; }
            }
            for (int r = 0; r < 8; r++) {
                int best = -1; for (int k = 0; k < n; k++) if (cnt[k] && (best < 0 || cnt[k] > cnt[best])) best = k;
                if (best < 0 || cnt[best] < 2) break;

                unsigned long arm = 0;
                for (unsigned long long k = 0; k < __arm2x86_fnmap_n; k++)
                    if ((unsigned long)__arm2x86_fnmap[k].fn == seen[best]) { arm = __arm2x86_fnmap[k].addr; break; }
                if (arm) fprintf(g_errf ? g_errf : stderr, "[xlat2]   repeat x%-6u %p  fn_%lx (exact entry)\n",
                                 cnt[best], (void *)seen[best], arm);
                else fprintf(g_errf ? g_errf : stderr, "[xlat2]   repeat x%-6u %p  (inside a function, not an entry —"
                             " symbolize with llvm-nm on the x86_64 slice)\n", cnt[best], (void *)seen[best]);
                cnt[best] = 0;
            }
        }
    }

    {
        unsigned long rip_ = uc->uc_mcontext->__ss.__rip;
        if (rip_ > 0x1000 && mincore_ok((void *)(rip_ & ~0xFFFUL))) {
            fprintf(g_errf ? g_errf : stderr, "[xlat2]   bytes at rip-0x1c0 (disassemble off-box):\n[xlat2]    ");
            for (int k = -0x1c0; k < 0x20; k++)
                fprintf(g_errf ? g_errf : stderr, "%02x", ((unsigned char *)rip_)[k]);
            fprintf(g_errf ? g_errf : stderr, "\n[xlat2]   (rip is at byte 0x1c0 of that run)\n");
        }
    }
    { extern void a2x_dump_msgring(void); a2x_dump_msgring(); }
    signal(sig, SIG_DFL);
}

static void exit_bt(void) {
    unw_context_t ctx; unw_cursor_t cur; unw_getcontext(&ctx);
    fprintf(g_errf ? g_errf : stderr, "[xlat2] EXIT backtrace (ARM2X86_EXITBT)\n");
    { extern void a2x_dump_msgring(void); a2x_dump_msgring(); }
    if (unw_init_local(&cur, &ctx) == 0)
        for (int i = 0; i < 40; i++) {
            unw_word_t ip = 0, off = 0; char nm[160] = ""; Dl_info di;
            unw_get_reg(&cur, UNW_REG_IP, &ip);
            const char *im = 0;
            if (bt_own(ip)) im = own_name();
            else { unw_get_proc_name(&cur, nm, sizeof nm, &off); im = dladdr((void *)ip, &di) && di.dli_fname ? strrchr(di.dli_fname, '/') : 0; }
            fprintf(g_errf ? g_errf : stderr, "[xlat2]   #%-2d %p  %s+0x%lx  %s\n", i, (void *)ip, nm, (unsigned long)off, im ? im + 1 : "?");
            if (unw_step(&cur) <= 0) break;
        }
}

#include <errno.h>
#include "thread_stack_policy.h"
struct a2x_tboot { void *(*fn)(void *); void *arg; };
static void *a2x_tboot_fn(void *p) {
    struct a2x_tboot b = *(struct a2x_tboot *)p; free(p);
    stack_t ss = { .ss_sp = malloc(1 << 16), .ss_size = 1 << 16, .ss_flags = 0 }; if (ss.ss_sp) sigaltstack(&ss, 0);
    return b.fn(b.arg);
}
int __arm2x86_pthread_create(pthread_t *t, const pthread_attr_t *a, void *(*fn)(void *), void *arg) {
    pthread_attr_t at;
    int rc = a2x_host_stack_attributes(a, &at);
    if (rc) return rc;
    struct a2x_tboot *b = malloc(sizeof *b);
    if (!b) { pthread_attr_destroy(&at); return ENOMEM; }
    b->fn = fn; b->arg = arg;
    rc = pthread_create(t, &at, a2x_tboot_fn, b);
    pthread_attr_destroy(&at);
    if (rc) free(b);
    return rc;
}

static int a2x_diag_all = -1;
static int a2x_diag_dying;
static char a2x_diag_buf[2048];
static size_t a2x_diag_n;
static int a2x_diag_fatal_line(const char *s) {
    static const char *const pre[] = {"FATAL", "__arm2x86_", "[xlat2] CRASH", "[tlv]", "[cxx_bridge]", "[abi] ", 0};
    for (int i = 0; pre[i]; i++) if (!strncmp(s, pre[i], strlen(pre[i]))) return 1;
    return strstr(s, "nothing to run") != 0;
}
static void a2x_diag_flush_line(void) {
    a2x_diag_buf[a2x_diag_n] = 0;
    if (a2x_diag_all || a2x_diag_dying || a2x_diag_fatal_line(a2x_diag_buf)) {
        if (!a2x_diag_all) a2x_diag_dying = 1;
        size_t off = 0;
        while (off < a2x_diag_n) { ssize_t w = write(2, a2x_diag_buf + off, a2x_diag_n - off); if (w <= 0) break; off += (size_t)w; }
    }
    a2x_diag_n = 0;
}
static int a2x_diag_write(void *cookie, const char *b, int n) {
    (void)cookie;
    for (int i = 0; i < n; i++) {
        a2x_diag_buf[a2x_diag_n++] = b[i];
        if (b[i] == '\n' || a2x_diag_n == sizeof a2x_diag_buf - 1) a2x_diag_flush_line();
    }
    return n;
}
static FILE *a2x_diag_f;
static void a2x_diag_open(void) {
    const char *e = getenv("NM_ARM_DEBUG"), *v = getenv("ARM2X86_SHIM_VERBOSE");
    a2x_diag_all = (e && *e && *e != '0') || (v && *v && *v != '0');
    if (!a2x_diag_all) {
        a2x_diag_f = funopen(0, 0, a2x_diag_write, 0, 0);
        if (a2x_diag_f) setvbuf(a2x_diag_f, 0, _IONBF, 0);
    }
}
FILE *a2x_diag_stream(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, a2x_diag_open);
    return a2x_diag_f ? a2x_diag_f : __stderrp;
}
FILE *a2x_errf(void) { return g_errf ? g_errf : stderr; }

void crash_bt_install(void) {

    { const char *ef = getenv("ARM2X86_ERRFILE");
      if (ef && *ef) { g_errf = fopen(ef, "a"); if (g_errf) setvbuf(g_errf, 0, _IONBF, 0); } }
    if (!g_errf) { int fd = dup(2); if (fd >= 0) { g_errf = fdopen(fd, "w"); if (g_errf) setvbuf(g_errf, 0, _IONBF, 0); } }
    if (getenv("ARM2X86_EXITBT")) atexit(exit_bt);
    static char alt[256 * 1024]; stack_t ss = { .ss_sp = alt, .ss_size = sizeof alt, .ss_flags = 0 };
    if (sigaltstack(&ss, 0) != 0) { perror("[xlat2] sigaltstack"); return; }
    struct sigaction sa; memset(&sa, 0, sizeof sa); sa.sa_sigaction = crash_bt; sa.sa_flags = SA_SIGINFO | SA_ONSTACK;
    sigemptyset(&sa.sa_mask);

    int sigs[] = { SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGABRT, SIGTRAP };
    for (unsigned i = 0; i < sizeof sigs / sizeof sigs[0]; i++) sigaction(sigs[i], &sa, 0);
}

static void load_image(const char *img, const char *fxp, const char *pgp);

static char *field(const char *list, int k) {
    if (!list) return NULL;
    const char *p = list;
    for (int i = 0; i < k; i++) { p = strchr(p, ':'); if (!p) return NULL; p++; }
    const char *e = strchr(p, ':'); size_t n = e ? (size_t)(e - p) : strlen(p);
    char *r = (char *)malloc(n + 1); if (!r) die("malloc field");
    memcpy(r, p, n); r[n] = 0; return r;
}

#define CPG_BASE 0xFFFFFC000UL
#define CPG_LEN  0x4000UL
struct cpg_fld { unsigned long off; unsigned char size; unsigned long long val; };
/* CPG_TABLE_BEGIN */
static const struct cpg_fld cpg_tab[] = {
    { 0x010, 8, 0x00ULL },
    { 0x030, 4, 0x00000000ULL },
    { 0x104, 4, 0x00000001ULL },
    { 0x10c, 1, 0x00ULL },
    { 0x110, 8, 0x00ULL },
    { 0x118, 8, 0x00ULL },
    { 0x3f3c, 4, 0x00ULL },
    { 0x3fff, 1, 0x00ULL },
    { 0x39af, 1, 0x00ULL },
    { 0x3ffe, 1, 0x00ULL },
};
/* CPG_TABLE_END */

__attribute__((constructor(101)))
static void commpage_init(void) {

    {
        char sig[16];
        mach_vm_size_t got = 0;
        if (mach_vm_read_overwrite(mach_task_self(), (mach_vm_address_t)CPG_BASE, sizeof sig,
                                   (mach_vm_address_t)sig, &got) == KERN_SUCCESS
            && got == sizeof sig && memcmp(sig, "commpage 64-bit", sizeof sig) == 0) return;
    }

    void *p = mmap((void *)CPG_BASE, CPG_LEN, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
    if (p != (void *)CPG_BASE) {

        fprintf(stderr, "[xlat2] COMMPAGE: wanted 0x%lx, got %p (%s) — every guest read of the arm64 "
                        "commpage will fault\n", CPG_BASE, p, strerror(errno));
        if (p != MAP_FAILED) munmap(p, CPG_LEN);
        return;
    }
    memset(p, 0, CPG_LEN);
    memcpy(p, "commpage 64-bit", 16);
    for (unsigned i = 0; i < sizeof cpg_tab / sizeof cpg_tab[0]; i++) {
        void *d = (char *)p + cpg_tab[i].off;
        unsigned long long v = cpg_tab[i].val;
        switch (cpg_tab[i].size) {
            case 1:  *(volatile unsigned char *)d      = (unsigned char)v;  break;
            case 2:  *(volatile unsigned short *)d     = (unsigned short)v; break;
            case 4:  *(volatile unsigned *)d           = (unsigned)v;       break;
            default: *(volatile unsigned long long *)d = v;                 break;
        }
    }

    if (mprotect(p, CPG_LEN, PROT_READ) != 0) perror("[xlat2] COMMPAGE mprotect");
}

extern int __arm2x86_self_mapped;

extern void __arm2x86_ensure_stack(void);

__attribute__((constructor(89)))
static void boot_early(void) {
    crash_bt_install();
    __arm2x86_ensure_stack();
}

__attribute__((constructor))
static void boot(void) {
    crash_bt_install();

    if (getenv("ARM2X86_NO_EXCLUSIVITY")) {
        void *h = dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_LAZY);
        char *flag = h ? (char *)dlsym(h, "_swift_disableExclusivityChecking") : 0;
        if (flag) { *flag = 1; fprintf(a2x_errf(), "[xlat2] exclusivity checking DISABLED (diagnostic)\n"); }
        else fprintf(a2x_errf(), "[xlat2] ARM2X86_NO_EXCLUSIVITY: symbol not found, nothing disabled\n");
    }
    __arm2x86_ensure_stack();

    if (__arm2x86_self_mapped) return;
    const char *imgs = getenv("ARM_IMAGE");
    if (!imgs) die("ARM_IMAGE is not set — the loader does not guess an image");
    int nimg = 1;
    for (const char *q = imgs; *q; q++) nimg += (*q == ':');
    for (int k = 0; k < nimg; k++) {
        char *img = field(imgs, k);
        if (!img || !*img) die("empty ARM_IMAGE field");
        load_image(img, field(getenv("ARM_FIXUPS"), k), field(getenv("ARM_PAGES"), k));
    }

    unsetenv("ARM_IMAGE"); unsetenv("ARM_FIXUPS"); unsetenv("ARM_PAGES");
}

__attribute__((weak)) const unsigned long long *const __arm2x86_fixups_blob = 0;
__attribute__((weak)) const unsigned long long *const *const __arm2x86_fixups_blobs = 0;

void __arm2x86_load_one(const char *img, const char *fxp, const char *pgp);
static void load_image(const char *img, const char *fxp, const char *pgp);
int __arm2x86_self_mapped;
void __arm2x86_load_one(const char *img, const char *fxp, const char *pgp) { load_image(img, fxp, pgp); __arm2x86_self_mapped = 1; }

void __arm2x86_load_list(const char *imgs, const char *fxs, const char *pgs) {
    if (!imgs || !*imgs) die("__arm2x86_load_list: no image list");
    int nimg = 1;
    for (const char *q = imgs; *q; q++) nimg += (*q == ':');
    for (int k = 0; k < nimg; k++) {
        char *img = field(imgs, k);
        if (!img || !*img) die("empty image field in the bundle's own list");
        load_image(img, field(fxs, k), field(pgs, k));
    }
    __arm2x86_self_mapped = 1;
}
static void load_image(const char *img, const char *fxp, const char *pgp) {
    unsigned long long slice = 0; char ipath[1024];
    { const char *at = strrchr(img, '@'); if (at && at != img) { size_t n = (size_t)(at - img);
        if (n >= sizeof ipath) die("image path too long"); memcpy(ipath, img, n); ipath[n] = 0;
        slice = strtoull(at + 1, NULL, 0); img = ipath; } }
    int fd = open(img, O_RDONLY);
    if (fd < 0) { fprintf(stderr, "FATAL: cannot open image %s\n", img); abort(); }

    uint32_t hdr[8];
    if (pread(fd, hdr, sizeof hdr, (off_t)slice) != (ssize_t)sizeof hdr) die("short read of mach header");
    if (hdr[0] != MH_MAGIC_64) die("not a 64-bit little-endian Mach-O");
    uint32_t ncmds = hdr[4], sizeofcmds = hdr[5];
    unsigned char *lc = (unsigned char *)malloc(sizeofcmds);
    if (!lc) die("malloc load commands");
    if (pread(fd, lc, sizeofcmds, (off_t)(slice + 32)) != (ssize_t)sizeofcmds) die("short read of load commands");

    unsigned long ps = (unsigned long)sysconf(_SC_PAGESIZE);
    if (ps == 0 || (ps & (ps - 1))) die("bad pagesize");

    int nseg = 0;
    struct { unsigned long long flo; size_t len; int ro; } prot[16];
    int nprot = 0;
    for (uint32_t i = 0, o = 0; i < ncmds && o + 8 <= sizeofcmds; i++) {
        uint32_t cmd, sz;
        memcpy(&cmd, lc + o, 4); memcpy(&sz, lc + o + 4, 4);
        if (sz == 0) die("zero-length load command");
        if (cmd != LC_SEGMENT_64 || o + 72 > sizeofcmds) { o += sz; continue; }
        char nm[17]; memcpy(nm, lc + o + 8, 16); nm[16] = 0;
        unsigned long long vmaddr, vmsize, fileoff, filesize;
        memcpy(&vmaddr,   lc + o + 24, 8);
        memcpy(&vmsize,   lc + o + 32, 8);
        memcpy(&fileoff,  lc + o + 40, 8);
        memcpy(&filesize, lc + o + 48, 8);
        o += sz;

        if (!strcmp(nm, "__LINKEDIT") || !strcmp(nm, "__PAGEZERO") || vmsize == 0) continue;

        int is_text = !strcmp(nm, "__TEXT");

        if (is_text) {
            unsigned long lo = (unsigned long)vmaddr, hi = lo + (unsigned long)filesize;
            if (!__arm_text_base) { __arm_text_base = lo; __arm_text_size = hi - lo; }
            else {
                unsigned long end = __arm_text_base + __arm_text_size;
                if (lo < __arm_text_base) __arm_text_base = lo;
                if (hi > end) end = hi;
                __arm_text_size = end - __arm_text_base;
            }
        }

        unsigned long long flo = vmaddr & ~(unsigned long long)(ps - 1);
        unsigned long long slack = vmaddr - flo;
        size_t len = (size_t)((slack + vmsize + ps - 1) & ~(unsigned long long)(ps - 1));
        claim(flo, len, nm);
        void *p = mmap((void *)(uintptr_t)flo, len, PROT_READ | PROT_WRITE,
                       MAP_PRIVATE | MAP_ANON | MAP_FIXED, -1, 0);
        if (p == MAP_FAILED || (unsigned long long)(uintptr_t)p != flo) {
            fprintf(stderr, "FATAL: MAP_FIXED %s 0x%llx len %zu (pagesize %lu) failed\n",
                    nm, flo, len, ps);
            abort();
        }
        if (filesize) {
            unsigned char *tmp = (unsigned char *)malloc((size_t)filesize);
            if (!tmp) die("malloc segment");
            ssize_t got = pread(fd, tmp, (size_t)filesize, (off_t)(slice + fileoff));
            if (got != (ssize_t)filesize) {
                fprintf(stderr, "FATAL: short read of %s from %s: %zd of %llu\n",
                        nm, img, got, filesize);
                abort();
            }
            memcpy((void *)(uintptr_t)vmaddr, tmp, (size_t)filesize);
            free(tmp);
        }

        if (nprot < 16) {

            prot[nprot].flo = flo; prot[nprot].len = len;
            prot[nprot].ro = is_text || !strcmp(nm, "__DATA_CONST") || !strcmp(nm, "__AUTH_CONST");
            nprot++;
        }
        nseg++;
        if (shim_verbose()) fprintf(stderr, "[shim]   %-14s 0x%llx..0x%llx  vm=%llu file=%llu  (floor 0x%llx, %zu bytes)\n",
                nm, vmaddr, vmaddr + vmsize, vmsize, filesize, flo, len);
    }
    free(lc);
    close(fd);
    if (!__arm_text_base) die("no LC_SEGMENT_64 __TEXT in the image");
    if (nseg < 1) die("no segments mapped");

    unsigned long long nfix = 0;

    if (fxp && !strncmp(fxp, "@embedded", 9) && fxp[9] >= '0' && fxp[9] <= '9') {
        if (!__arm2x86_fixups_blobs) die("ARM_FIXUPS=@embedded<k> but this host carries no per-image fixup tables");
        const unsigned long long *bl = __arm2x86_fixups_blobs[strtoul(fxp + 9, NULL, 10)];
        nfix = bl[0];
        for (unsigned long long k = 0; k < nfix; k++) memcpy((void *)(uintptr_t)bl[1 + 2 * k], &bl[2 + 2 * k], 8);
    } else if (fxp && !strcmp(fxp, "@embedded")) {
        if (!__arm2x86_fixups_blob) die("ARM_FIXUPS=@embedded but this host carries no fixup table");
        nfix = __arm2x86_fixups_blob[0];
        for (unsigned long long k = 0; k < nfix; k++)
            memcpy((void *)(uintptr_t)__arm2x86_fixups_blob[1 + 2 * k], &__arm2x86_fixups_blob[2 + 2 * k], 8);
    } else if (fxp && *fxp) {
        int ffd = open(fxp, O_RDONLY);
        if (ffd < 0) { fprintf(stderr, "FATAL: cannot open ARM_FIXUPS %s\n", fxp); abort(); }
        if (pread(ffd, &nfix, 8, 0) != 8) die("short read of fixup count");
        for (unsigned long long k = 0; k < nfix; k++) {
            unsigned long long rec[2];
            if (pread(ffd, rec, 16, (off_t)(8 + 16 * k)) != 16) die("short read of fixup record");
            memcpy((void *)(uintptr_t)rec[0], &rec[1], 8);
        }
        close(ffd);
    } else if (nseg > 1) {
        die("image has data segments but ARM_FIXUPS is not set — its pointer words would be raw chained-fixup bits");
    }

    unsigned long long npg = 0;
    if (pgp && *pgp) {
        int pfd = open(pgp, O_RDONLY);
        if (pfd < 0) { fprintf(stderr, "FATAL: cannot open ARM_PAGES %s\n", pgp); abort(); }
        if (pread(pfd, &npg, 8, 0) != 8) die("short read of import-page count");
        off_t at = 8;
        for (unsigned long long k = 0; k < npg; k++) {
            unsigned long long hd[2];
            if (pread(pfd, hd, 16, at) != 16) die("short read of import-page header");
            at += 16;
            unsigned long long base = hd[0]; size_t blen = (size_t)hd[1];
            if (base & (ps - 1)) die("import page is not aligned to the runtime pagesize");
            unsigned char *buf = (unsigned char *)malloc(blen);
            if (!buf) die("malloc import page");
            if (pread(pfd, buf, blen, at) != (ssize_t)blen) die("short read of import-page body");
            at += (off_t)blen;
            size_t mlen = (blen + ps - 1) & ~(ps - 1);

            {
                static unsigned long long seen_b[256]; static size_t seen_l[256]; static int nseen;
                int dup = 0;
                for (int j = 0; j < nseen; j++)
                    if (seen_b[j] == base && seen_l[j] == mlen) {
                        if (memcmp((void *)(uintptr_t)base, buf, blen) != 0) {
                            fprintf(stderr, "FATAL: import page 0x%llx is mapped by an earlier image "
                                    "with DIFFERENT bytes (%s)\n", base, img);
                            abort();
                        }
                        dup = 1; break;
                    }
                if (dup) { free(buf); if (shim_verbose()) fprintf(stderr, "[shim] %s · import page 0x%llx shared, identical\n", img, base); continue; }
                if (nseen == 256) die("more than 256 import pages");
                seen_b[nseen] = base; seen_l[nseen] = mlen; nseen++;
            }
            claim(base, mlen, "import page");
            void *q = mmap((void *)(uintptr_t)base, mlen, PROT_READ | PROT_WRITE,
                           MAP_PRIVATE | MAP_ANON | MAP_FIXED, -1, 0);
            if (q == MAP_FAILED || (unsigned long long)(uintptr_t)q != base) {
                fprintf(stderr, "FATAL: MAP_FIXED import page 0x%llx len %zu failed\n", base, mlen);
                abort();
            }
            memcpy(q, buf, blen); free(buf);

            if (mprotect(q, mlen, PROT_READ) != 0) { perror("mprotect import page"); abort(); }
        }
        close(pfd);
    }

    for (int k = 0; k < nprot; k++)
        if (prot[k].ro && mprotect((void *)(uintptr_t)prot[k].flo, prot[k].len, PROT_READ) != 0) {
            perror("mprotect"); abort();
        }

    if (shim_verbose()) fprintf(stderr, "[shim] %s · pagesize %lu · %d segment(s) · %llu rebase(s) · "
                    "%llu import page(s)%s\n",
            img, ps, nseg, nfix, npg, (pgp && *pgp) ? "" : " (ARM_PAGES unset)");
}

double __arm2x86_log2l(double x) { return log2(x); }

unsigned long __arm2x86_chkstk_darwin(unsigned long a0, unsigned long a1, unsigned long a2,
                                      unsigned long a3, unsigned long a4, unsigned long a5,
                                      unsigned long a6, unsigned long a7) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7;
    return a0;
}

void __arm2x86_unimplemented(unsigned long addr) {
    fprintf(stderr, "__arm2x86_unimplemented: untranslated target 0x%lx\n", addr);
    abort();
}
void __arm2x86_trap(unsigned long addr) {
    fprintf(stderr, "__arm2x86_trap: original code trapped at 0x%lx\n", addr);
    abort();
}

extern const struct mach_header *dyld_image_header_containing_address(const void *addr);

__attribute__((weak)) unsigned long __arm2x86_cb_unwrap(unsigned long t) { return t; }

__attribute__((weak)) unsigned long __arm2x86_objc_imp_target(unsigned long t) { (void)t; return 0; }

__thread unsigned long __arm2x86_native_target;
__attribute__((weak)) void *const __arm2x86_native_adapter_p = 0;

__attribute__((weak)) void *const __arm2x86_interp_entry_p = 0;
extern __thread unsigned long __arm2x86_interp_target;
extern int __arm2x86_interp_enabled(void);
extern unsigned long __arm2x86_interp_force(void);

__attribute__((constructor(103)))
static void a2x_interp_report(void) {
    if (getenv("ARM2X86_TRACE_INTERP"))
        fprintf(a2x_errf(), "[xlat2] interp: door %p force 0x%lx enabled %d\n",
                __arm2x86_interp_entry_p, __arm2x86_interp_force(), __arm2x86_interp_enabled());
}

__thread unsigned char __arm2x86_native_hint, __arm2x86_native_swift;

__thread unsigned char __arm2x86_async_carry;

#include "a2x_cpu.h"
extern __thread unsigned char __arm2x86_rf[208];
unsigned long __arm2x86_cpu_key = 0;
static pthread_once_t a2x_cpu_once = PTHREAD_ONCE_INIT;
static void a2x_cpu_free(void *v) {
    struct a2x_cpu *c = v;
    if (c && c->self == c) { c->self = 0; free(c); }
}
static void a2x_cpu_key_make(void) {
    pthread_key_t k;
    if (pthread_key_create(&k, a2x_cpu_free)) { fprintf(stderr, "FATAL: [xlat2] cpu block: pthread_key_create failed\n"); abort(); }

    if (!k) { fprintf(stderr, "FATAL: [xlat2] cpu block: pthread key 0 cannot be told from 'no key'\n"); abort(); }
    __atomic_store_n(&__arm2x86_cpu_key, (unsigned long)k, __ATOMIC_RELEASE);
}
__attribute__((noinline)) struct a2x_cpu *__arm2x86_cpu_slow(void) {
    pthread_once(&a2x_cpu_once, a2x_cpu_key_make);
    const pthread_key_t k = (pthread_key_t)__atomic_load_n(&__arm2x86_cpu_key, __ATOMIC_ACQUIRE);
    struct a2x_cpu *c = pthread_getspecific(k);
    if (c) return c;
    c = calloc(1, sizeof *c);
    if (!c) { fprintf(stderr, "FATAL: [xlat2] cpu block: out of memory\n"); abort(); }
    c->self = c;
    c->sp = &__arm_sp; c->xr = __arm_xr; c->rf = __arm2x86_rf;
    c->native_target = &__arm2x86_native_target; c->interp_target = &__arm2x86_interp_target;
    c->native_hint = &__arm2x86_native_hint; c->native_swift = &__arm2x86_native_swift;
    c->async_carry = &__arm2x86_async_carry;
    if (pthread_setspecific(k, c)) { fprintf(stderr, "FATAL: [xlat2] cpu block: pthread_setspecific failed\n"); abort(); }
    return c;
}
__attribute__((constructor(101))) static void a2x_cpu_boot(void) { (void)__arm2x86_cpu_slow(); }
static unsigned long a2x_swimg[512];
static int a2x_image_is_swift(const struct mach_header_64 *mh) {
    unsigned long h = (unsigned long)mh, k = (h >> 12) & 511;
    for (unsigned i = 0; i < 512; i++, k = (k + 1) & 511) {
        unsigned long v = __atomic_load_n(&a2x_swimg[k], __ATOMIC_ACQUIRE);
        if (!v) break;
        if ((v & ~4095UL) == h) return (v & 2) != 0;
    }
    int sw = 0;
    if (mh->magic == 0xfeedfacfu) {
        const unsigned char *lc = (const unsigned char *)(mh + 1);
        for (unsigned i = 0; i < mh->ncmds && !sw; i++) {
            const struct load_command *c = (const struct load_command *)lc;
            if (c->cmd == LC_SEGMENT_64) {
                const struct segment_command_64 *sg = (const struct segment_command_64 *)c;
                const struct section_64 *se = (const struct section_64 *)(sg + 1);
                for (unsigned j = 0; j < sg->nsects; j++)
                    if (!strncmp(se[j].sectname, "__swift5_", 9)) { sw = 1; break; }
            }
            lc += c->cmdsize;
        }
    }

    k = (h >> 12) & 511;
    for (unsigned i = 0; i < 512; i++, k = (k + 1) & 511) {
        unsigned long z = 0;
        if (__atomic_compare_exchange_n(&a2x_swimg[k], &z, h | 1 | (sw ? 2 : 0), 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) break;
        if ((z & ~4095UL) == h) break;
    }
    return sw;
}

void __arm2x86_swift_register(unsigned long proto, unsigned long nproto, unsigned long types, unsigned long ntypes,
                              unsigned long protos, unsigned long nprotos) {
    typedef void (*reg_t)(const void *, const void *);
    reg_t rc = (reg_t)dlsym(RTLD_DEFAULT, "swift_registerProtocolConformances");
    reg_t rt = (reg_t)dlsym(RTLD_DEFAULT, "swift_registerTypeMetadataRecords");
    reg_t rp = (reg_t)dlsym(RTLD_DEFAULT, "swift_registerProtocols");
    if (!rc || !rt || !rp) {
        fprintf(stderr, "[xlat2] Swift runtime not loaded: %lu conformance / %lu type / %lu protocol records of the guest "
                "image NOT registered\n", nproto / 4, ntypes / 4, nprotos / 4);
        return;
    }
    if (nprotos) rp((const void *)protos, (const void *)(protos + nprotos));
    if (ntypes) rt((const void *)types, (const void *)(types + ntypes));
    if (nproto) rc((const void *)proto, (const void *)(proto + nproto));
    if (shim_verbose()) fprintf(stderr, "[shim] swift: registered %lu conformances, %lu types, %lu protocols\n",
                                nproto / 4, ntypes / 4, nprotos / 4);
}

void __arm2x86_stack_args(unsigned long sp, unsigned long *out) {
    if (!sp) { memset(out, 0, 128); return; }
    unsigned long pg = (sp | 4095UL) + 1;
    if ((sp & 4095UL) && sp + 128 <= pg) { memcpy(out, (const void *)sp, 128); return; }
    mach_vm_size_t got = 0;
    if (mach_vm_read_overwrite(mach_task_self(), sp, 128, (mach_vm_address_t)out, &got) == KERN_SUCCESS && got == 128) return;
    memset(out, 0, 128);
    if (sp & 4095UL) memcpy(out, (const void *)sp, pg - sp);
}

__attribute__((weak)) unsigned long __arm2x86_cb(unsigned long fn) { return fn; }

extern void *_NSConcreteStackBlock[] __attribute__((weak_import));
extern void *_NSConcreteMallocBlock[] __attribute__((weak_import));
extern void *_NSConcreteGlobalBlock[] __attribute__((weak_import));
#define A2X_BLOCK_HAS_COPY_DISPOSE (1 << 25)
struct a2x_block { void *isa; volatile int flags; int reserved; void *invoke; void *descriptor; };
struct a2x_desc2 { unsigned long reserved; unsigned long size; void *copy; void *dispose; };
static struct { void *orig; void *copy; } a2x_desc_seen[256];
static unsigned a2x_desc_n;
static unsigned long a2x_cbarg_raw(unsigned long v);

static void *a2x_wrap_descriptor(void *d, int has_cd) {
    if (!d || !has_cd) return d;
    for (unsigned i = 0; i < a2x_desc_n; i++) if (a2x_desc_seen[i].orig == d) return a2x_desc_seen[i].copy;
    struct a2x_desc2 *o = (struct a2x_desc2 *)d;
    unsigned long c = a2x_cbarg_raw((unsigned long)o->copy), p = a2x_cbarg_raw((unsigned long)o->dispose);
    if (c == (unsigned long)o->copy && p == (unsigned long)o->dispose) return d;
    struct a2x_desc2 *n = (struct a2x_desc2 *)malloc(sizeof *n);
    if (!n) return d;
    *n = *o; n->copy = (void *)c; n->dispose = (void *)p;
    if (a2x_desc_n < sizeof a2x_desc_seen / sizeof *a2x_desc_seen) {
        a2x_desc_seen[a2x_desc_n].orig = d; a2x_desc_seen[a2x_desc_n].copy = n; a2x_desc_n++;
    }
    return n;
}

__attribute__((unused)) static unsigned long a2x_fix_block(unsigned long v) {
    struct a2x_block *b = (struct a2x_block *)v;
    void *isa = b->isa;
    int known = (&_NSConcreteStackBlock && isa == (void *)_NSConcreteStackBlock)
             || (&_NSConcreteMallocBlock && isa == (void *)_NSConcreteMallocBlock)
             || (&_NSConcreteGlobalBlock && isa == (void *)_NSConcreteGlobalBlock);
    if (!known) return v;
    unsigned long inv = a2x_cbarg_raw((unsigned long)b->invoke);
    if (inv != (unsigned long)b->invoke) b->invoke = (void *)inv;
    b->descriptor = a2x_wrap_descriptor(b->descriptor, (b->flags & A2X_BLOCK_HAS_COPY_DISPOSE) != 0);
    return v;
}

unsigned long __arm2x86_cbarg(unsigned long v) {
    return a2x_cbarg_raw(v);
}

unsigned long __arm2x86_async_ctx(unsigned long ctx) {

    if (ctx < 0x1000 || (ctx & 7)) return 0;
    if (ctx >= 0x800000000000UL) return 0;
    if (!mincore_ok((void *)(ctx + 8))) return 0;
    volatile unsigned long *slot = (volatile unsigned long *)(ctx + 8);
    unsigned long r = *slot;
    if (r < 0x100000000UL || r >= 0x800000000000UL) return 0;
    unsigned long c = a2x_cbarg_raw(r);
    static int tr = -1;
    if (tr < 0) tr = getenv("ARM2X86_TRACE_CB") ? 1 : 0;
    if (tr) fprintf(stderr, "[async %x] ctx=0x%lx parent=0x%lx resume=0x%lx -> 0x%lx\n", (unsigned)(((unsigned long)pthread_self() >> 12) & 0xfff), ctx, ((unsigned long *)ctx)[0], r, c);
    if (c != r) *slot = c;
    return 1;
}

static unsigned long a2x_cbarg_raw(unsigned long v) {
    if (!v || !__arm_text_base || v < __arm_text_base || v >= __arm_text_base + __arm_text_size) return v;
    unsigned long long lo = 0, hi = __arm2x86_fnmap_n;
    while (lo < hi) {
        unsigned long long mid = lo + (hi - lo) / 2;
        if (__arm2x86_fnmap[mid].addr < v) lo = mid + 1; else hi = mid;
    }
    if (lo >= __arm2x86_fnmap_n || __arm2x86_fnmap[lo].addr != v) return v;
    return __arm2x86_cb(v);
}

#include "fnmap_index.h"
#define A2X_LCACHE_BITS 16
static _Atomic unsigned int a2x_lcache[1u << A2X_LCACHE_BITS];
static inline unsigned a2x_lhash(unsigned long t) {

    unsigned long long h = (unsigned long long)t * 0x9E3779B97F4A7C15ull;
    return (unsigned)(h >> (64 - A2X_LCACHE_BITS));
}

#define A2X_NCACHE_BITS 12
static _Atomic unsigned long long a2x_ncache[1u << A2X_NCACHE_BITS];
static inline unsigned a2x_nhash(unsigned long t) {
    return (unsigned)(((unsigned long long)t * 0x9E3779B97F4A7C15ull) >> (64 - A2X_NCACHE_BITS));
}
static void a2x_ncache_flush(const struct mach_header *mh, intptr_t slide) {
    (void)mh; (void)slide;
    for (unsigned i = 0; i < (1u << A2X_NCACHE_BITS); i++) atomic_store_explicit(&a2x_ncache[i], 0, memory_order_relaxed);
}
static pthread_once_t a2x_ncache_once = PTHREAD_ONCE_INIT;
static void a2x_ncache_arm(void) { _dyld_register_func_for_remove_image(a2x_ncache_flush); }
static int a2x_ncache_off = -1;

static inline unsigned long long a2x_ncache_get(unsigned long t) {
    if (t >> 47) return 0;
    const unsigned long long w = atomic_load_explicit(&a2x_ncache[a2x_nhash(t)], memory_order_relaxed);
    return (w >> 63) && (w & ((1ull << 62) - 1)) == t ? w : 0;
}
static inline void a2x_ncache_put(unsigned long t, int swift) {
    if (t >> 47) return;
    pthread_once(&a2x_ncache_once, a2x_ncache_arm);
    atomic_store_explicit(&a2x_ncache[a2x_nhash(t)], (1ull << 63) | ((unsigned long long)(swift != 0) << 62) | t,
                          memory_order_relaxed);
}

void *__arm2x86_lookup(unsigned long t) {

    if (__arm2x86_interp_entry_p && t && t == __arm2x86_interp_force()) {
        __arm2x86_interp_target = t;
        return __arm2x86_interp_entry_p;
    }
    static int a2x_ltr = -1;
    if (a2x_ltr < 0) a2x_ltr = getenv("ARM2X86_TRACE_LOOKUP") ? 1 : 0;
    if (a2x_ltr) fprintf(stderr, "[lookup %x] t=0x%lx hint=%d\n", (unsigned)(((unsigned long)pthread_self() >> 12) & 0xfff), t, __arm2x86_native_hint);
    t = __arm2x86_cb_unwrap(t);

    const unsigned a2x_lh = a2x_lhash(t);
    {
        const unsigned int memo = atomic_load_explicit(&a2x_lcache[a2x_lh], memory_order_relaxed);
        if (memo && (unsigned long long)(memo - 1) < __arm2x86_fnmap_n
            && __arm2x86_fnmap[memo - 1].addr == t)
            return __arm2x86_fnmap[memo - 1].fn;
    }
    if (a2x_ncache_off < 0) a2x_ncache_off = getenv("ARM2X86_NO_NCACHE") ? 1 : 0;
    if (!a2x_ncache_off && __arm2x86_native_adapter_p) {
        const unsigned long long w = a2x_ncache_get(t);
        if (w) {
            struct a2x_cpu *c = a2x_cpu();
            *c->native_target = t; *c->native_swift = (unsigned char)((w >> 62) & 1);
            return __arm2x86_native_adapter_p;
        }
    }

    unsigned long long lo = a2x_fn_index_find(t);
    if (lo < __arm2x86_fnmap_n && __arm2x86_fnmap[lo].addr == t)
        atomic_store_explicit(&a2x_lcache[a2x_lh], (unsigned int)(lo + 1), memory_order_relaxed);
    if (lo >= __arm2x86_fnmap_n || __arm2x86_fnmap[lo].addr != t) {

        unsigned long impt = __arm2x86_objc_imp_target(t);
        if (impt && impt != t) return __arm2x86_lookup(impt);

        if (t && __arm2x86_native_adapter_p && !(__arm2x86_rsv_base && t >= (unsigned long)__arm2x86_rsv_base
              && t < (unsigned long)__arm2x86_rsv_base + __arm2x86_rsv_len)) {

            const void *mh_ = dyld_image_header_containing_address((const void *)t);
            if (mh_) {
                struct a2x_cpu *c = a2x_cpu();
                const int sw = a2x_image_is_swift((const struct mach_header_64 *)mh_);
                *c->native_target = t; *c->native_swift = (unsigned char)sw;
                if (!a2x_ncache_off) a2x_ncache_put(t, sw);
                return __arm2x86_native_adapter_p;
            }
        }

        if (t && __arm_text_base && t >= __arm_text_base && t < __arm_text_base + __arm_text_size
            && __arm2x86_interp_entry_p && __arm2x86_interp_enabled()) {
            __arm2x86_interp_target = t;
            return __arm2x86_interp_entry_p;
        }

        fprintf(stderr, "__arm2x86_dispatch: no entry for 0x%lx in a %llu-entry map\n",
                t, __arm2x86_fnmap_n);
        void *bt[24];
        int nbt = backtrace(bt, 24);
        fprintf(stderr, "  called from (innermost first):\n");
        backtrace_symbols_fd(bt, nbt < 8 ? nbt : 8, 2);
        abort();
    }
    { struct a2x_cpu *c = a2x_cpu();
      *c->native_hint = 0;
      *c->async_carry = 0; }
    return __arm2x86_fnmap[lo].fn;
}

__attribute__((weak)) const int __arm2x86_ic_abi = 1;

#define A2X_ICP_BITS 16
static struct { _Atomic unsigned long long *site; unsigned long t; unsigned long long n; unsigned char native; } a2x_icp[1u << A2X_ICP_BITS];
static pthread_mutex_t a2x_icp_mu = PTHREAD_MUTEX_INITIALIZER;
static unsigned long a2x_icp_lost;
static int a2x_icp_cmp(const void *a, const void *b) {
    const unsigned long long x = ((const unsigned long long *)a)[2], y = ((const unsigned long long *)b)[2];
    return x < y ? 1 : x > y ? -1 : 0;
}
static void a2x_icp_dump(void) {
    const char *p = getenv("ARM2X86_IC_DUMP");
    FILE *o = (p && p[0] == '/') ? fopen(p, "w") : 0; if (!o) o = stderr;
    pthread_mutex_lock(&a2x_icp_mu);
    qsort(a2x_icp, 1u << A2X_ICP_BITS, sizeof a2x_icp[0], a2x_icp_cmp);
    unsigned long long tot = 0; unsigned used = 0;
    for (unsigned i = 0; i < (1u << A2X_ICP_BITS) && a2x_icp[i].n; i++) { tot += a2x_icp[i].n; used++; }
    fprintf(o, "[ic-dump] %u (site, target) pairs, %llu calls, %lu not recorded (table full)\n", used, tot, a2x_icp_lost);
    for (unsigned i = 0; i < used; i++)
        fprintf(o, "[ic-dump] site %p target 0x%lx calls %llu %s\n", (void *)a2x_icp[i].site, a2x_icp[i].t, a2x_icp[i].n,
                a2x_icp[i].native ? "native" : "translated");
    pthread_mutex_unlock(&a2x_icp_mu);
    if (o != stderr) fclose(o);
}
static void a2x_icp_count(_Atomic unsigned long long *ic, unsigned long t, int native) {
    unsigned long long h = ((unsigned long long)(uintptr_t)ic * 0x9E3779B97F4A7C15ull) ^ ((unsigned long long)t * 0xC2B2AE3D27D4EB4Full);
    unsigned k = (unsigned)(h >> (64 - A2X_ICP_BITS));
    pthread_mutex_lock(&a2x_icp_mu);
    for (unsigned i = 0; i < 64; i++, k = (k + 1) & ((1u << A2X_ICP_BITS) - 1)) {
        if (!a2x_icp[k].n) { a2x_icp[k].site = ic; a2x_icp[k].t = t; a2x_icp[k].native = (unsigned char)native; a2x_icp[k].n = 1; goto done; }
        if (a2x_icp[k].site == ic && a2x_icp[k].t == t) { a2x_icp[k].n++; goto done; }
    }
    a2x_icp_lost++;
done:
    pthread_mutex_unlock(&a2x_icp_mu);
}
void *__arm2x86_lookup_ic(unsigned long t, _Atomic unsigned long long *ic) {
    void *f = __arm2x86_lookup(t);
    static int a2x_ictr = -1, a2x_icabi = 1;
    if (a2x_ictr < 0) {
        a2x_icabi = *(const volatile int *)&__arm2x86_ic_abi;
        a2x_ictr = getenv("ARM2X86_IC_DUMP") ? 2 : getenv("ARM2X86_TRACE_LOOKUP") || getenv("ARM2X86_NO_IC") ? 1 : 0;
        if (a2x_ictr == 2) atexit(a2x_icp_dump);
    }
    if (a2x_ictr == 2 && ic) a2x_icp_count(ic, t, f == __arm2x86_native_adapter_p);
    if (!ic || a2x_ictr || t < 4 || (t & 3) || t >= (1ull << 34)) return f;
    const unsigned long long cur = atomic_load_explicit(ic, memory_order_relaxed);
    if (cur && (__builtin_ia32_rdtsc() & 15)) return f;
    if (a2x_icabi >= 2 && f == __arm2x86_native_adapter_p && __arm2x86_native_adapter_p) {

        struct a2x_cpu *c = a2x_cpu();
        if (*c->native_target != t) return f;
        atomic_store_explicit(ic, ((unsigned long long)(t >> 2) << 32) | 1ull | ((unsigned long long)(*c->native_swift & 1) << 1),
                              memory_order_relaxed);
        return f;
    }
    const unsigned long long i = a2x_fn_index_find(t);
    if (i >= __arm2x86_fnmap_n || __arm2x86_fnmap[i].addr != t || __arm2x86_fnmap[i].fn != f) return f;
    const long long d = (long long)((const char *)f - (const char *)(void *)__arm2x86_lookup);
    if (d < INT32_MIN || d > INT32_MAX) return f;
    if (a2x_icabi >= 2 && (d & 3)) return f;
    atomic_store_explicit(ic, ((unsigned long long)(t >> 2) << 32) | (unsigned long long)(unsigned int)(int)d,
                          memory_order_relaxed);
    return f;
}

#if defined(__x86_64__)
static const unsigned char a2x_rb_anchor[] = {
    0x81,0xe1,0xff,0x9f,0xff,0xff,
    0x01,0xc8,
    0x05,0x00,0x40,0x00,0x00
};
#define A2X_RB_IMM 10

static void a2x_rb_patch(const struct mach_header *mh_, intptr_t slide) {
    (void)slide;
    Dl_info di;
    if (!dladdr((const void *)mh_, &di) || !di.dli_fname) return;
    if (!strstr(di.dli_fname, "/RenderBox.framework/")) return;

    const struct mach_header_64 *mh = (const struct mach_header_64 *)mh_;
    const unsigned char *text = (const unsigned char *)mh;
    unsigned long long tsize = 0;
    {
        const struct load_command *lc = (const struct load_command *)(mh + 1);
        for (unsigned i = 0; i < mh->ncmds; i++) {
            if (lc->cmd == LC_SEGMENT_64) {
                const struct segment_command_64 *sg = (const struct segment_command_64 *)lc;
                if (strcmp(sg->segname, "__TEXT") == 0) { tsize = sg->vmsize; break; }
            }
            lc = (const struct load_command *)((uintptr_t)lc + lc->cmdsize);
        }
    }
    if (!tsize) { fprintf(a2x_errf(), "[xlat2] RenderBox: no __TEXT, leaving it alone\n"); return; }

    const unsigned char *hit = 0; int n = 0;
    for (unsigned long long o = 0; o + sizeof a2x_rb_anchor <= tsize; o++)
        if (memcmp(text + o, a2x_rb_anchor, sizeof a2x_rb_anchor) == 0) { hit = text + o; n++; }
    if (n != 1) { if (shim_verbose()) fprintf(a2x_errf(), "[xlat2] RenderBox: framebuffer-read anchor found %d times, "
                                  "not patching (RenderBox changed?)\n", n); return; }
    unsigned char *tgt = (unsigned char *)hit + A2X_RB_IMM;
    if (*tgt != 0x40) { fprintf(a2x_errf(), "[xlat2] RenderBox: immediate is 0x%02x, not patching\n", *tgt); return; }

    uintptr_t pg = (uintptr_t)tgt & ~(uintptr_t)(getpagesize() - 1);

    kern_return_t kr = vm_protect(mach_task_self(), pg, getpagesize(), 0,
                                  VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
    if (kr != KERN_SUCCESS) { fprintf(a2x_errf(), "[xlat2] RenderBox: vm_protect rw failed (%d), not patching\n", kr); return; }
    *tgt = 0x00;
    vm_protect(mach_task_self(), pg, getpagesize(), 0, VM_PROT_READ | VM_PROT_EXECUTE);

    if (getenv("ARM2X86_TRACE_RB"))
        fprintf(a2x_errf(), "[xlat2] RenderBox: framebuffer-read flag cleared; shaders take the dest_tex path\n");
}

__attribute__((constructor(102)))
static void a2x_rb_compat(void) {
    const char *off = getenv("ARM2X86_RB_FBREAD");
    if (off && off[0] == '1') return;

    setenv("RB_UBER_SHADER", "0", 0);

    _dyld_register_func_for_add_image(a2x_rb_patch);
}

static const unsigned char a2x_qc_anchor[] = {
    0x49,0x89,0xf7, 0x48,0x8b,0x06,
    0x48,0x8b,0xb8,0x80,0x02,0x00,0x00,
    0x31,0xdb, 0x48,0x85,0xff, 0x74,0x47,
    0x48,0x8b,0x07, 0xff,0x50,0x10,
    0x48,0x85,0xc0, 0x74,0x3c,
    0x48,0x8b,0x08, 0x48,0x89,0xc7,
    0xff,0x91,0xe0,0x03,0x00,0x00,
    0x84,0xc0
};
#define A2X_QC_SITE 31

static void a2x_qc_patch(const struct mach_header *mh_, intptr_t slide) {
    (void)slide;
    Dl_info di;
    if (!dladdr((const void *)mh_, &di) || !di.dli_fname) return;
    if (!strstr(di.dli_fname, "/QuartzCore.framework/")) return;

    const struct mach_header_64 *mh = (const struct mach_header_64 *)mh_;
    const unsigned char *text = (const unsigned char *)mh;
    unsigned long long tsize = 0;
    {
        const struct load_command *lc = (const struct load_command *)(mh + 1);
        for (unsigned i = 0; i < mh->ncmds; i++) {
            if (lc->cmd == LC_SEGMENT_64) {
                const struct segment_command_64 *sg = (const struct segment_command_64 *)lc;
                if (strcmp(sg->segname, "__TEXT") == 0) { tsize = sg->vmsize; break; }
            }
            lc = (const struct load_command *)((uintptr_t)lc + lc->cmdsize);
        }
    }
    if (!tsize) { fprintf(a2x_errf(), "[xlat2] QuartzCore: no __TEXT, leaving it alone\n"); return; }

    const unsigned char *hit = 0; int n = 0;
    for (unsigned long long o = 0; o + sizeof a2x_qc_anchor <= tsize; o++)
        if (memcmp(text + o, a2x_qc_anchor, sizeof a2x_qc_anchor) == 0) { hit = text + o; n++; }
    if (n == 0) {
        int done = 0;
        for (unsigned long long o = 0; o + sizeof a2x_qc_anchor <= tsize; o++)
            if (memcmp(text + o, a2x_qc_anchor, A2X_QC_SITE) == 0 && text[o + A2X_QC_SITE] == 0xe8) done++;
        if (done == 1) return;
    }
    if (n != 1) { if (shim_verbose()) fprintf(a2x_errf(), "[xlat2] QuartzCore: inverse-colour anchor found %d times, "
                                  "not patching (QuartzCore changed?)\n", n); return; }

    const unsigned char *rdo = (const unsigned char *)dlsym(RTLD_DEFAULT, "CARenderOGLRenderDisplayWithOptions");
    uintptr_t vtd = 0; int nl = 0;
    for (int o = 0; rdo && o < 0x80; o++)
        if (rdo[o] == 0x48 && rdo[o + 1] == 0x8d && rdo[o + 2] == 0x15) {
            int32_t d; memcpy(&d, rdo + o + 3, 4); vtd = (uintptr_t)(rdo + o + 7) + d; nl++;
        }
    if (nl != 1) { fprintf(a2x_errf(), "[xlat2] QuartzCore: VTableDisplay lea found %d times, not patching\n", nl); return; }

    unsigned char *site = (unsigned char *)hit + A2X_QC_SITE;
    vm_address_t tr = 0; size_t pgsz = getpagesize();
    for (long step = 1; step < 120 && !tr; step++)
        for (int dir = -1; dir <= 1 && !tr; dir += 2) {
            vm_address_t a = ((uintptr_t)site & ~(uintptr_t)(pgsz - 1)) + dir * step * (16L << 20);
            if (vm_allocate(mach_task_self(), &a, pgsz, VM_FLAGS_FIXED) == KERN_SUCCESS) tr = a;
        }
    if (!tr) { fprintf(a2x_errf(), "[xlat2] QuartzCore: no page within rel32 of the site, not patching\n"); return; }

    unsigned char t[64]; int k = 0;
    static const unsigned char head[] = { 0x4d,0x8b,0x1f,
                                          0x4d,0x8b,0x9b,0x80,0x02,0x00,0x00,
                                          0x4d,0x8b,0x1b,
                                          0x49,0xba };
    memcpy(t + k, head, sizeof head); k += sizeof head;
    memcpy(t + k, &vtd, 8); k += 8;
    static const unsigned char tail[] = { 0x4d,0x39,0xd3,
                                          0x74,0x0c,
                                          0x48,0x89,0xc7,
                                          0x48,0x8b,0x08,
                                          0xff,0xa1,0xe0,0x03,0x00,0x00,
                                          0x31,0xc0, 0xc3 };
    memcpy(t + k, tail, sizeof tail); k += sizeof tail;
    memcpy((void *)tr, t, k);
    vm_protect(mach_task_self(), tr, pgsz, 0, VM_PROT_READ | VM_PROT_EXECUTE);

    unsigned char p[12] = { 0xe8, 0,0,0,0, 0x0f,0x1f,0x80,0x00,0x00,0x00,0x00 };
    int32_t rel = (int32_t)((intptr_t)tr - (intptr_t)(site + 5)); memcpy(p + 1, &rel, 4);
    uintptr_t pg = (uintptr_t)site & ~(uintptr_t)(pgsz - 1);
    size_t span = (((uintptr_t)site + sizeof p - 1) & ~(uintptr_t)(pgsz - 1)) - pg + pgsz;
    kern_return_t kr = vm_protect(mach_task_self(), pg, span, 0, VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
    if (kr != KERN_SUCCESS) { fprintf(a2x_errf(), "[xlat2] QuartzCore: vm_protect rw failed (%d), not patching\n", kr); return; }
    memcpy(site, p, sizeof p);
    vm_protect(mach_task_self(), pg, span, 0, VM_PROT_READ | VM_PROT_EXECUTE);
    if (getenv("ARM2X86_TRACE_QC"))
        fprintf(a2x_errf(), "[xlat2] QuartzCore: inverse-colour query guarded for VTableDisplay (vtable %p, tramp %p)\n",
                (void *)vtd, (void *)tr);
}

__attribute__((constructor(102)))
static void a2x_qc_compat(void) {
    const char *off = getenv("ARM2X86_QC_INVERT");
    if (off && off[0] == '1') return;
    _dyld_register_func_for_add_image(a2x_qc_patch);
}
#endif
