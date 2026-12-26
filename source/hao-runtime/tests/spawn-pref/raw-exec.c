#include <sys/syscall.h>
extern char **environ;

int main(int argc, char **argv)
{
    if (argc != 2) return 2;
    char *args[] = {"raw-child", "argument", 0};
    register const char *x0 __asm__("x0") = argv[1];
    register char **x1 __asm__("x1") = args;
    register char **x2 __asm__("x2") = environ;
    register long x16 __asm__("x16") = SYS_execve;
    unsigned failed;
    __asm__ volatile("svc #0x80\n cset %w1, cs"
        : "+r"(x0), "=r"(failed) : "r"(x1), "r"(x2), "r"(x16) : "memory", "cc");
    return failed ? (int)(unsigned long)x0 : 99;
}
