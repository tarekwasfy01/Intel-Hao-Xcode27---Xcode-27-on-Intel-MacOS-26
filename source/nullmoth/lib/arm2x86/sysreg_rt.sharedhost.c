
extern _Thread_local unsigned long __arm_tpidr2;

#include <stdio.h>
#include "a2x_diag.h"
#include <stdlib.h>
extern unsigned long __arm_tsd_off;
__attribute__((constructor(90))) static void arm2x86_find_tsd(void) {
    unsigned long self, errp, port;
    __asm__ volatile("movq %%gs:0, %0" : "=r"(self));
    __asm__ volatile("movq %%gs:8, %0" : "=r"(errp));
    __asm__ volatile("movq %%gs:0x18, %0" : "=r"(port));
    const unsigned long *p = (const unsigned long *)self;
    for (unsigned i = 0; i < 1024; i++)
        if (p[i] == self && p[i + 1] == errp && p[i + 3] == port) { __arm_tsd_off = i * 8; return; }
    fprintf(stderr, "FATAL: arm2x86 could not locate the TSD array inside pthread_self %#lx\n", self);
    abort();
}

extern _Thread_local unsigned long __arm_svcr;

extern _Thread_local unsigned long __arm_sprr;

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>

void __arm2x86_nofeature(unsigned long addr, unsigned long id) {
    static const char *nm[] = {"?", "TINDEX_EL0", "tchangef", "tchangeb", "S3_4_C15_C2_7 (APRR)",

                               "SVE_B16B16 bfmax/bfmin/bfmul", "SME2p1 movaz", "SME MOP4 fmop4a/usmop4s"};
    fprintf(stderr, "FATAL: __arm2x86_nofeature: %s at 0x%lx — no silicon this translator targets "
            "has it, so this path is unreachable unless the caller's feature gate failed\n",
            nm[id < 8 ? id : 0], addr);
    abort();
}

__asm__(
    ".text\n.globl ___arm2x86_syscall_x86\n___arm2x86_syscall_x86:\n"
    "  pushq %rbx\n  pushq %r12\n  subq $40, %rsp\n"
    "  movq %rsi, %rbx\n  movq %rdx, %r12\n  movq %rdi, %rax\n"
    "  movq 48(%rbx), %rcx\n  movq %rcx, 8(%rsp)\n"
    "  movq 56(%rbx), %rcx\n  movq %rcx, 16(%rsp)\n"
    "  movq 64(%rbx), %rcx\n  movq %rcx, 24(%rsp)\n"
    "  movq 0(%rbx), %rdi\n  movq 8(%rbx), %rsi\n  movq 16(%rbx), %rdx\n"
    "  movq 24(%rbx), %r10\n  movq 32(%rbx), %r8\n  movq 40(%rbx), %r9\n"
    "  syscall\n"
    "  setc %cl\n  movzbq %cl, %rcx\n"
    "  movq %rax, 0(%r12)\n  movq %rdx, 8(%r12)\n  movq %rcx, 16(%r12)\n"
    "  addq $40, %rsp\n  popq %r12\n  popq %rbx\n  ret\n");
void __arm2x86_syscall_x86(unsigned long eax, const unsigned long *args, unsigned long *out);

#include <sys/syscall.h>
static void svc_refuse(unsigned long addr, int n, const char *why) {
    fprintf(stderr, "FATAL: __arm2x86_svc at 0x%lx: syscall %d refused — %s\n", addr, n, why);
    abort();
}
#ifdef R39_NOCLASS
#define BSD_CLASS 0UL
#define MACH_CLASS 0UL
#else
#define BSD_CLASS 0x2000000UL
#define MACH_CLASS 0x1000000UL
#endif

unsigned long __arm2x86_svc(unsigned long x16, unsigned long *a, unsigned long c, unsigned long addr) {
    int n = (int)x16;
    unsigned long out[3];
    if (n == (int)0x80000000)
        svc_refuse(addr, n, "arm64 machdep call (TLS base etc.) has no x86 equivalent here");
    if (n < 0) {
        __arm2x86_syscall_x86(MACH_CLASS | (unsigned)(-n), a, out);
        a[0] = out[0];
        return c;
    }

    int real = n == SYS_syscall ? (int)a[0] : n;
    switch (real) {
    case SYS_syscall:            svc_refuse(addr, real, "doubly indirect syscall");
    case SYS_sigaction:          svc_refuse(addr, n, "sigaction installs an ARM handler address");
    case SYS_sigreturn:          svc_refuse(addr, n, "sigreturn restores an ARM thread state");
    case SYS_bsdthread_create:   svc_refuse(addr, n, "bsdthread_create starts a thread at an ARM address");
    case SYS_bsdthread_register: svc_refuse(addr, n, "bsdthread_register registers ARM thread entry points");
    }
    __arm2x86_syscall_x86(BSD_CLASS | (unsigned)n, a, out);

    a[0] = out[0];
    a[1] = out[2] ? 0 : out[1];
    return out[2];
}
