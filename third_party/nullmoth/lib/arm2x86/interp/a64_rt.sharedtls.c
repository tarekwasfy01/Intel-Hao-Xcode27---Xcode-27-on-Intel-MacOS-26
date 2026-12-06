
#include "a64i.h"
#include "../a2x_diag.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <unistd.h>
#include <execinfo.h>

extern unsigned long __arm_text_base, __arm_text_size;
extern unsigned char *a2x_pg_sealed;
extern unsigned long a2x_alias_delta;
extern __thread unsigned long __arm_sp;
extern __thread unsigned long __arm_xr[96];
extern unsigned long __arm_tsd_off;
extern unsigned long __arm2x86_svc(unsigned long x16, unsigned long *a, unsigned long c, unsigned long addr);
extern FILE *a2x_errf(void);
extern int __arm2x86_sig_door(const char *, unsigned long, unsigned long *, unsigned char *, unsigned long);

extern __thread unsigned long a64_cur_pc;
extern __thread uint32_t a64_cur_insn;
extern __thread const a64 *a64_cur_state;

#define A64_RET_SENTINEL 0x0000dead5a2cbeefULL

#define A64_MAX_STEPS 400000000ULL

static unsigned long long a64_max_steps(void) {
    static unsigned long long v;
    if (!v) {
        const char *e = getenv("ARM2X86_INTERP_MAX_STEPS");
        unsigned long long n = e ? strtoull(e, 0, 10) : 0;
        v = n ? n : A64_MAX_STEPS;
    }
    return v;
}

static inline void a64_mark_argregs(unsigned long *s6, unsigned long *s7, a64 *st) {
    *s6 = st->x[6]; *s7 = st->x[7];

    st->argw = 0;
}

enum { RT_OK = 0, RT_LEFT_IMAGE = 1, RT_UNIMPL = 2, RT_TRAP = 3, RT_BUDGET = 4 };

static inline int in_arm_text(unsigned long a) {
    return __arm_text_base && a >= __arm_text_base && a < __arm_text_base + __arm_text_size;
}

int __arm2x86_interp_run(unsigned long target, unsigned long *xs, unsigned char *vs) {

    extern __thread unsigned char __arm2x86_rf[208];
    extern __thread unsigned long __arm2x86_rfall[31];
    _Alignas(16) unsigned char enclosing_rf[208];
    unsigned long enclosing_rfall[31];
    memcpy(enclosing_rf, __arm2x86_rf, sizeof enclosing_rf);
    memcpy(enclosing_rfall, __arm2x86_rfall, sizeof enclosing_rfall);
    a64 s;
    memset(&s, 0, sizeof s);
    memcpy(s.x, xs, 31 * sizeof(unsigned long));
    s.sp = xs[31];
    memcpy(s.v, vs, sizeof s.v);
    s.pc = target;
    s.x[30] = A64_RET_SENTINEL;

    const a64 *prev_state = a64_cur_state;
    unsigned long prev_pc = a64_cur_pc;
    uint32_t prev_insn = a64_cur_insn;

    unsigned long a64_s6 = s.x[6], a64_s7 = s.x[7];

    unsigned long self = 0;
    __asm__ volatile("movq %%gs:0, %0" : "=r"(self));
    s.tsd = self + __arm_tsd_off;

    extern void *const __arm2x86_interp_native_p;
    void (*ncall)(unsigned long, unsigned long *, unsigned char *, unsigned long) =
        (void (*)(unsigned long, unsigned long *, unsigned char *, unsigned long))__arm2x86_interp_native_p;

    int rc = RT_OK;
    unsigned long long steps = 0;
    unsigned long long ncalls = 0;
    unsigned long fault_at = 0;
    uint32_t fault_insn = 0;

    for (;;) {
        if (++steps > a64_max_steps()) { rc = RT_BUDGET; fault_at = s.pc; break; }
        if (!in_arm_text(s.pc)) { rc = RT_LEFT_IMAGE; fault_at = s.pc; break; }
        uint32_t insn;
        unsigned long fpc = s.pc;
        if (a2x_pg_sealed && fpc - 0x100000000UL < 0x80000000UL && a2x_pg_sealed[(fpc - 0x100000000UL) >> 12]) fpc += a2x_alias_delta;
        memcpy(&insn, (const void *)(uintptr_t)fpc, 4);
        a64_cur_pc = s.pc; a64_cur_insn = insn; a64_cur_state = &s;

        static long long tsteps = -1;
        if (tsteps < 0) {
            const char *e = getenv("ARM2X86_INTERP_STEPS"); tsteps = e ? atoll(e) : 0;

            FILE *sf = (!e && getppid() == 1) ? fopen("/usr/libexec/a2x/steps", "r") : NULL;
            if (sf) { long long n = 0; char nm[64] = "";
                      if (fscanf(sf, "%lld %63s", &n, nm) == 2 && !strcmp(nm, getprogname())) tsteps = n;
                      fclose(sf); }
        }
        if ((long long)steps <= tsteps)
            fprintf(a2x_errf(), "[step %4llu] 0x%lx  %08x  x0=%lx x1=%lx x16=%lx sp=%lx lr=%lx\n",
                    steps, s.pc, insn, s.x[0], s.x[1], s.x[16], s.sp, s.x[30]);

        static int nwatch = -1;
        static unsigned long wpc[16];
        static int whits;
        if (nwatch < 0) {
            nwatch = 0;
            char wb[512] = "";
            const char *e = getenv("ARM2X86_INTERP_WATCH");
            if (e) snprintf(wb, sizeof wb, "%s", e);
            else if (getppid() == 1) {
                FILE *wf = fopen("/usr/libexec/a2x/watch", "r");
                char nm[64] = "";
                if (wf) {
                    if (fscanf(wf, "%63s", nm) == 1 && !strcmp(nm, getprogname()) && !fgets(wb, sizeof wb, wf)) wb[0] = 0;
                    fclose(wf);
                }
            }
            char *sv = NULL;
            for (char *t = strtok_r(wb, ", \n", &sv); t && nwatch < 16; t = strtok_r(NULL, ", \n", &sv))
                wpc[nwatch++] = strtoul(t, NULL, 16);
            if (nwatch) fprintf(a2x_errf(), "[watch] %d pc(s) armed in %s\n", nwatch, getprogname());
        }
        if (nwatch && whits < 64)
            for (int wi = 0; wi < nwatch; wi++)
                if (wpc[wi] == s.pc) {
                    whits++;
                    fprintf(a2x_errf(), "[watch] 0x%lx  x0=%lx x1=%lx errno=%d lr=%lx\n", s.pc, s.x[0], s.x[1], errno, s.x[30]);
                    break;
                }
        int ev = a64_step(&s, insn);
        switch (ev) {
        case A64_NEXT:
            s.pc += 4;
            continue;
        case A64_JUMP:
        case A64_CALL:

            if (!in_arm_text(s.pc)) {
                extern unsigned long __arm2x86_objc_imp_target(unsigned long);
                unsigned long guest = __arm2x86_objc_imp_target(s.pc);
                if (guest && in_arm_text(guest)) s.pc = guest;
            }
            if (!in_arm_text(s.pc)) {

                if (!ncall) { rc = RT_LEFT_IMAGE; fault_at = s.pc; goto done; }
                unsigned long xs2[32];
                memcpy(xs2, s.x, 31 * sizeof(unsigned long));
                xs2[31] = s.sp;
                unsigned long tgt = s.pc;

                extern const char *a64_native_name(unsigned long addr);
                extern int a64_variadic_fixup(const char *name, const a64 *st,
                                              unsigned long *xsp, unsigned char *vsp);
                const char *nm = a64_native_name(tgt);

                if (nm && (!strcmp(nm, "__chkstk_darwin") ||
                           !strcmp(nm, "___chkstk_darwin"))) {
                    if (s.x[9] > s.sp) {
                        rc = RT_TRAP; fault_at = s.pc; goto done;
                    }
                    unsigned long low = s.sp - s.x[9];
                    for (unsigned long p = s.sp; p > low;) {
                        p -= p - low > 4096 ? 4096 : p - low;
                        (void)*(volatile const unsigned char *)(uintptr_t)p;
                    }
                    ncalls++;
                    s.pc = s.x[30];
                    if (s.pc == A64_RET_SENTINEL) goto done;
                    continue;
                }

                extern int a64_is_rf_callee(unsigned long addr);
                extern __thread unsigned char __arm2x86_rf[208];
                extern void *a2x_native_imp_plan(unsigned long, unsigned long);
                extern void a2x_call_native_imp(unsigned long, void *);
                void *imp_plan = a2x_native_imp_plan(tgt, s.x[1]);
                if (imp_plan || a64_is_rf_callee(tgt)) {
                    unsigned long *rf = (unsigned long *)__arm2x86_rf;
                    for (int k = 0; k <= 8; k++) rf[k] = s.x[k];

                    extern __thread unsigned long __arm2x86_rfall[31];
                    memcpy(__arm2x86_rfall, s.x, 31 * sizeof(unsigned long));
                    for (int j = 0; j < 8; j++) memcpy(__arm2x86_rf + 80 + 16 * j, s.v[j], 16);
                    __arm_sp = s.sp;
                    if (imp_plan) a2x_call_native_imp(tgt, imp_plan);
                    else ((void (*)(void))(uintptr_t)tgt)();

                    s.x[0] = rf[0];
                    s.x[1] = rf[1];
                    for (int j = 0; j < 4; j++) memcpy(s.v[j], __arm2x86_rf + 80 + 16 * j, 16);
                    a64_mark_argregs(&a64_s6, &a64_s7, &s);
                    s.pc = s.x[30];
                    if (s.pc == A64_RET_SENTINEL) goto done;
                    ncalls++;
                    continue;
                }

                struct a64_x86va { unsigned g, f; void *o, *r; } va_x86;
                extern int a64_valist_fixup(const char *, unsigned long *, struct a64_x86va *);
                if (nm) a64_valist_fixup(nm, xs2, &va_x86);
                extern int a2x_native_loader_call(unsigned long,unsigned long *);
                if(a2x_native_loader_call(tgt,xs2)) {
                    ncalls++;s.x[0]=xs2[0];
                    a64_mark_argregs(&a64_s6,&a64_s7,&s);s.pc=s.x[30];
                    if(s.pc==A64_RET_SENTINEL)goto done;
                    continue;
                }
                extern int a64_cfgreg_door(const char *, unsigned long, unsigned long *, unsigned char *);
                if (nm && a64_cfgreg_door(nm, tgt, xs2, (unsigned char *)s.v)) {
                    ncalls++;
                    s.x[0] = xs2[0]; s.x[1] = xs2[1];
                    a64_mark_argregs(&a64_s6, &a64_s7, &s);
                    s.pc = s.x[30];
                    if (s.pc == A64_RET_SENTINEL) goto done;
                    continue;
                }

                __arm_sp = s.sp;
                if (nm && __arm2x86_sig_door(nm, tgt, xs2, (unsigned char *)s.v, s.sp)) {
                    ncalls++;
                    s.x[0] = xs2[0];
                    a64_mark_argregs(&a64_s6, &a64_s7, &s);
                    s.pc = s.x[30];
                    if (s.pc == A64_RET_SENTINEL) goto done;
                    continue;
                }

                extern void __arm2x86_swift_door(unsigned long, unsigned long *, unsigned char *,
                                                 unsigned long, unsigned long);
                int swiftcall = nm && (nm[0] == '$' ? nm[1] == 's'
                                                    : (nm[0] == '_' && nm[1] == '$' && nm[2] == 's'));

                if (!nm) {
                    static int unn = -1;
                    if (unn < 0) unn = getenv("ARM2X86_UNNAMED_C") ? 0 : 1;
                    swiftcall = unn;
                    if (getenv("ARM2X86_TRACE_UNNAMED")) fprintf(a2x_errf(), "[unnamed] native 0x%lx from 0x%lx x20=%lx x8=%lx -> %s door\n", tgt, s.pc - 0, s.x[20], s.x[8], swiftcall ? "swift" : "C");
                }
                if (nm && !swiftcall) {
                    const char *b = nm[0] == '_' && nm[1] == 's' && nm[2] == 'w' ? nm + 1 : nm;
                    swiftcall = !strncmp(b, "swift_getAtKeyPath", 18) || !strncmp(b, "swift_setAt", 11)
                             || !strncmp(b, "swift_modifyAt", 14)

                             || !strcmp(b, "swift_task_switch")

                             || !strcmp(b, "swift_continuation_await")
                             || !strncmp(b, "swift_task_future_wait", 22)
                             || !strncmp(b, "swift_asyncLet_get", 18) || !strncmp(b, "swift_asyncLet_wait", 19)
                             || !strncmp(b, "swift_asyncLet_consume", 22) || !strcmp(b, "swift_asyncLet_finish")
                             || !strncmp(b, "swift_taskGroup_wait_next", 25);
                }
                if (swiftcall) {

                    unsigned long nint = (s.argw & 2) ? 8 : ((s.argw & 1) ? 7 : 6); (void)a64_s6; (void)a64_s7;
                    extern int a2x_swift_stack_prepare(const char *, unsigned long, const unsigned long *,
                                                       const unsigned char *, unsigned long, unsigned char *);
                    _Alignas(16) unsigned char native_stack[512];
                    if (nm && a2x_swift_stack_prepare(nm, tgt, xs2, (unsigned char *)s.v, s.sp, native_stack))
                        __arm2x86_swift_door(tgt, xs2, (unsigned char *)s.v, (unsigned long)native_stack, 6);
                    else
                        __arm2x86_swift_door(tgt, xs2, (unsigned char *)s.v, s.sp, nint);
                    s.x[21] = xs2[21];
                    s.x[2] = xs2[2]; s.x[3] = xs2[3];
                } else {
                    extern __thread const unsigned long *a64_va_ovf;
                    extern int a2x_c_vtail_nfixed(const void *);
                    extern int __arm2x86_sig_is_fixed(const char *);
                    a64_va_ovf = 0;
                    int fixed = nm ? a64_variadic_fixup(nm, &s, xs2, (unsigned char *)s.v) : 0;
                    unsigned long call_sp = a64_va_ovf ? (unsigned long)(uintptr_t)a64_va_ovf : s.sp;
                    a64_va_ovf = 0;

                    if (nm && !fixed && !__arm2x86_sig_is_fixed(nm)) {
                        int nf = a2x_c_vtail_nfixed((const void *)(uintptr_t)tgt);
                        if (nf >= 0 && nf <= 5) {
                            const unsigned long *tail = (const unsigned long *)(uintptr_t)s.sp;
                            for (int j = nf; j < 8; j++) xs2[j] = tail[j - nf];
                            call_sp = s.sp + (8 - nf) * sizeof(unsigned long);
                        }
                    }
                    __arm_sp = call_sp;
                    ncall(tgt, xs2, (unsigned char *)s.v, call_sp);
                    extern int a64_native_return_is_u8(const char *);
                    if (a64_native_return_is_u8(nm)) xs2[0] &= 0xff;
                }
                ncalls++;
                s.x[0] = xs2[0]; s.x[1] = xs2[1];
                a64_mark_argregs(&a64_s6, &a64_s7, &s);
                if (ev == A64_CALL) { s.pc = s.x[30]; }
                else {
                    s.pc = s.x[30];
                    if (s.pc == A64_RET_SENTINEL) goto done;
                }
                if (s.pc == A64_RET_SENTINEL) goto done;
                continue;
            }
            continue;
        case A64_RET:

            if (s.pc == A64_RET_SENTINEL) goto done;
            continue;
        case A64_SVC: {
            unsigned long a[9];
            for (int k = 0; k < 9; k++) a[k] = s.x[k];
            unsigned long r = __arm2x86_svc(s.x[16], a, 0, s.pc - 4);
            s.x[0] = a[0]; s.x[1] = a[1];
            (void)r;
            continue;
        }
        case A64_BRK:
            rc = RT_TRAP; fault_at = s.pc; fault_insn = insn;
            goto done;
        default:
            rc = RT_UNIMPL; fault_at = s.pc; fault_insn = insn;
            goto done;
        }
    }
done:
    memcpy(__arm2x86_rf, enclosing_rf, sizeof enclosing_rf);
    memcpy(__arm2x86_rfall, enclosing_rfall, sizeof enclosing_rfall);
    a64_cur_state = prev_state; a64_cur_pc = prev_pc; a64_cur_insn = prev_insn;
    if (rc == RT_OK) {
        memcpy(xs, s.x, 31 * sizeof(unsigned long));
        xs[31] = s.sp;
        memcpy(vs, s.v, sizeof s.v);

        static int tr = -1;
        if (tr < 0) tr = getenv("ARM2X86_TRACE_INTERP") ? 1 : 0;
        if (tr) fprintf(a2x_errf(), "[xlat2] interp: ran 0x%lx to completion in %llu instructions, "
                        "%llu native calls\n", target, steps, ncalls);
        return RT_OK;
    }

    const char *why = rc == RT_LEFT_IMAGE ? "branched out of the translated images"
                    : rc == RT_UNIMPL ? "instruction not implemented by the interpreter"
                    : rc == RT_TRAP ? "trap (brk/udf)"
                    : "ran past the instruction budget";
    fprintf(a2x_errf(), "[xlat2] interp: %s at 0x%lx", why, fault_at);
    if (fault_insn) fprintf(a2x_errf(), " (insn 0x%08x)", fault_insn);
    fprintf(a2x_errf(), ", entered at 0x%lx after %llu steps\n", target, steps);
    return rc;
}

extern __thread unsigned long __arm2x86_interp_target;

unsigned long __arm2x86_interp_force(void) {
    static unsigned long v = 1;
    if (v == 1) {
        const char *e = getenv("ARM2X86_INTERP_FORCE");
        v = e ? strtoul(e, 0, 16) : 0;
    }
    return v;
}

int __arm2x86_interp_enabled(void) {
    static int v = -1;
    if (v < 0) { const char *e = getenv("ARM2X86_INTERP"); v = (e && e[0] == '1') ? 1 : 0; }
    return v;
}

void __arm2x86_interp_failed(unsigned long target) {
    fprintf(a2x_errf(), "__arm2x86_interp: refused 0x%lx\n  called from (innermost first):\n", target);
    void *bt[24];
    int n = backtrace(bt, 24);
    backtrace_symbols_fd(bt, n < 8 ? n : 8, 2);
    abort();
}
