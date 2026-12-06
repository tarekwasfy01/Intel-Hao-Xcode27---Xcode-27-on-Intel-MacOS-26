
#include <dlfcn.h>
#include "../a2x_diag.h"
#include "a64i.h"
#include <stdio.h>
#include <string.h>
#define A2X_VTAIL_IMPL
#include "vtail.h"
#include <stdlib.h>

static const struct { const char *name; int fmt_index; } VFMT[] = {
    {"printf", 0}, {"vprintf", -1},
    {"fprintf", 1}, {"dprintf", 1}, {"sprintf", 1},
    {"snprintf", 2},

    {"asprintf", 1},
    {"syslog", 1}, {"warn", 0}, {"warnx", 0}, {"err", 1}, {"errx", 1},

    {"NSLog", 0},
    {"scanf", 0}, {"fscanf", 1}, {"sscanf", 1},

    {"CFStringCreateWithFormat", 2}, {"CFStringAppendFormat", 2}, {"CFLog", 1},

    {"SCDynamicStoreKeyCreate", 1}, {"SCPreferencesPathKeyCreate", 1}, {"SCPrint", 2}, {"SCLog", 2},

    {"__snprintf_chk", 4}, {"__sprintf_chk", 3},
    {"snprintf_l", 3}, {"sprintf_l", 2}, {"asprintf_l", 2}, {"printf_l", 1}, {"fprintf_l", 2},
    {"errc", 2}, {"warnc", 1}, {"asl_log", 3}, {"xpc_string_create_with_format", 0},

    {"_os_log_simple", 6},

    {"DBLoggingLogWithFormat", 1},
    {0, 0}
};

static const struct { const char *name; int fmt_index; int obj; int scan; } VFMTG[] = {
#include "vfmt_gen.h"
    {0, 0, 0, 0}
};

static int vfmt_find(const char *n) {
    for (int k = 0; VFMT[k].name; k++) if (!strcmp(VFMT[k].name, n)) return VFMT[k].fmt_index;
    for (int k = 0; VFMTG[k].name; k++) if (!strcmp(VFMTG[k].name, n)) return VFMTG[k].fmt_index;
    return -2;
}

static int classify(const char *f, unsigned char *cls, int max) {
    int n = 0;
    for (; *f && n < max; f++) {
        if (*f != '%') continue;
        f++;
        if (*f == '%') continue;
        int is_double = 0, star = 0;
        for (; *f; f++) {
            if (*f == '*') { star++; continue; }
            if (strchr("-+ #'0123456789.hlLqjzZt", *f)) continue;
            if (strchr("eEfFgGaA", *f)) is_double = 1;
            break;
        }
        if (!*f) break;
        while (star-- > 0 && n < max) cls[n++] = 0;
        if (n < max) cls[n++] = (unsigned char)is_double;
    }
    return n;
}

static int fmt_is_object(const char *name) {
    static const char *const OBJFMT[] = { "NSLog", "CFStringCreateWithFormat", "CFStringAppendFormat", "CFLog",
                                          "SCDynamicStoreKeyCreate", "SCPreferencesPathKeyCreate", "SCPrint", "SCLog",
                                          "DBLoggingLogWithFormat", 0 };
    for (int k = 0; OBJFMT[k]; k++) if (!strcmp(OBJFMT[k], name)) return 1;
    for (int k = 0; VFMTG[k].name; k++) if (!strcmp(VFMTG[k].name, name)) return VFMTG[k].obj;
    return 0;
}

static int cfstring_to_c(const void *obj, char *buf, unsigned long len) {
    typedef unsigned char (*getcstr_t)(const void *, char *, long, unsigned int);
    static getcstr_t f;
    static int tried;
    if (!tried) { tried = 1; f = (getcstr_t)dlsym(RTLD_DEFAULT, "CFStringGetCString"); }
    if (!f) return 0;
    buf[0] = 0;
    return f(obj, buf, (long)len, 0x08000100u  ) && buf[0] != 0;
}

extern FILE *a2x_errf(void);
struct a64_x86va { unsigned gp_offset, fp_offset; void *overflow_arg_area, *reg_save_area; };
static const struct { const char *name; int idx; } VALIST[] = {
    { "CFStringAppendFormatAndArguments", 3 },
    { "CFStringCreateStringWithValidatedFormatAndArguments", 5 },
    { "CFStringCreateWithFormatAndArguments", 3 },
    { "CGColorConversionInfoCreateFromListWithArguments", 4 },
    { "NSLogv", 1 },
    { "__svfscanf", 2 },
    { "__vsnprintf_chk", 5 },
    { "__vsprintf_chk", 4 },

    { "_simple_vdprintf", 2 },
    { "_simple_vesprintf", 3 },
    { "_simple_vsnprintf", 3 },
    { "_simple_vsprintf", 2 },
    { "asl_vlog", 4 },
    { "dispatch_debugv", 2 },
    { "ippAddStringfv", 6 },
    { "ippSetStringfv", 4 },
    { "vAEBuildAppleEvent", 10 },
    { "vAEBuildDesc", 3 },
    { "vAEBuildParameters", 3 },
    { "vasprintf", 2 },
    { "vasprintf_l", 3 },
    { "vdprintf", 2 },
    { "vdprintf_l", 3 },
    { "verr", 2 },
    { "verrc", 3 },
    { "verrx", 2 },
    { "vfprintf", 2 },
    { "vfprintf_l", 3 },
    { "vfscanf", 2 },
    { "vfscanf_l", 3 },
    { "vfwprintf", 2 },
    { "vfwprintf_l", 3 },
    { "vfwscanf", 2 },
    { "vfwscanf_l", 3 },
    { "vprintf", 1 },
    { "vprintf_l", 2 },
    { "vscanf", 1 },
    { "vscanf_l", 2 },
    { "vsnprintf", 3 },
    { "vsnprintf_l", 4 },
    { "vsprintf", 2 },
    { "vsprintf_l", 3 },
    { "vsscanf", 2 },
    { "vsscanf_l", 3 },
    { "vswprintf", 3 },
    { "vswprintf_l", 4 },
    { "vswscanf", 2 },
    { "vswscanf_l", 3 },
    { "vsyslog", 2 },
    { "vwarn", 1 },
    { "vwarnc", 2 },
    { "vwarnx", 1 },
    { "vwprintf", 1 },
    { "vwprintf_l", 2 },
    { "vwscanf", 1 },
    { "vwscanf_l", 2 },
    { "xpc_string_create_with_format_and_arguments", 1 },
};
int a64_valist_fixup(const char *name, unsigned long *xs, struct a64_x86va *va) {
    const char *n = name[0] == '_' ? name + 1 : name;
    unsigned lo = 0, hi = sizeof VALIST / sizeof VALIST[0];
    while (lo < hi) {
        unsigned mid = (lo + hi) / 2;
        int c = strcmp(VALIST[mid].name, n);
        if (c == 0) {
            int i = VALIST[mid].idx;
            if (i >= 8) {

                fprintf(a2x_errf(), "[valist] %s: va_list is argument %d (on the stack), passed through unconverted\n", n, i);
                return 0;
            }
            if (!xs[i]) return 0;
            va->gp_offset = 48; va->fp_offset = 176;
            va->overflow_arg_area = (void *)(uintptr_t)xs[i]; va->reg_save_area = 0;
            xs[i] = (unsigned long)(uintptr_t)va;
            return 1;
        }
        if (c < 0) lo = mid + 1; else hi = mid;
    }
    return 0;
}

struct a64_cfgdate { int32_t year; int8_t month, day, hour, minute; double second; };
int a64_cfgreg_door(const char *name, unsigned long tgt, unsigned long *xs, unsigned char *vs) {
    const char *n = name[0] == '_' ? name + 1 : name;
    if (!strcmp(n, "CFGregorianDateGetAbsoluteTime")) {
        struct a64_cfgdate g;
        memcpy(&g, &xs[0], 8); memcpy(&g.second, &xs[1], 8);
        double r = ((double (*)(struct a64_cfgdate, const void *))(uintptr_t)tgt)(g, (const void *)(uintptr_t)xs[2]);
        memset(vs, 0, 16); memcpy(vs, &r, 8);
        return 1;
    }
    if (!strcmp(n, "CFAbsoluteTimeGetGregorianDate")) {
        double at; memcpy(&at, vs, 8);
        struct a64_cfgdate g = ((struct a64_cfgdate (*)(double, const void *))(uintptr_t)tgt)(at, (const void *)(uintptr_t)xs[0]);
        memcpy(&xs[0], &g, 8); memcpy(&xs[1], &g.second, 8);
        return 1;
    }
    return 0;
}

#define A64_VA_OVF_MAX 64
extern __thread unsigned long a64_va_ovf_buf[A64_VA_OVF_MAX];
extern __thread const unsigned long *a64_va_ovf;
int a64_variadic_fixup(const char *name, const a64 *s, unsigned long *xs, unsigned char *vs) {
    if (!name) return 0;
    if (name[0] == '_') name++;

    if (!strcmp(name, "syslog$DARWIN_EXTSN")) name = "syslog";

    if (!strcmp(name, "_NSDictionaryOfVariableBindings") || !strcmp(name, "NSDictionaryOfVariableBindings")) {
        const unsigned long *ol = (const unsigned long *)(uintptr_t)s->sp;
        int k = 0;
        while (k < 6 && ol[k]) k++;
        if (k == 6) {
            fprintf(stderr, "[xlat2] interp: %s object list longer than 6 values: NOT re-marshalled\n", name);
            return 0;
        }
        for (int j = 0; j <= k; j++) xs[2 + j] = ol[j];
        return 1;
    }

    {
        static const struct { const char *name; int nfixed, nvar; } VFIX[] = {
            {"open", 2, 1}, {"openat", 3, 1}, {"fcntl", 2, 1}, {"ioctl", 2, 1},
            {"shm_open", 2, 1}, {"sem_open", 2, 2}, {"semctl", 3, 1},
            {"open_dprotected_np", 4, 1}, {"openat_dprotected_np", 5, 1},

            {"sandbox_check_by_audit_token", 3, 3},
            {0, 0, 0}
        };
        size_t bl = strcspn(name, "$");
        for (int k = 0; VFIX[k].name; k++) {
            if (strlen(VFIX[k].name) != bl || strncmp(VFIX[k].name, name, bl)) continue;
            const unsigned long *va = (const unsigned long *)(uintptr_t)s->sp;
            for (int j = 0; j < VFIX[k].nvar && VFIX[k].nfixed + j < 6; j++) xs[VFIX[k].nfixed + j] = va[j];
            static int tf = -1;
            if (tf < 0) tf = getenv("ARM2X86_TRACE_INTERP") ? 1 : 0;
            if (tf) fprintf(stderr, "[xlat2] interp: %s fixed-arity variadic, %d slot(s) off the arm stack\n",
                            name, VFIX[k].nvar);
            return 1;
        }
    }
    int fi = vfmt_find(name);
    if (fi < 0) return 0;

    char objfmt[1024];
    const char *fmt;
    if (fmt_is_object(name)) {
        const void *o = (const void *)(uintptr_t)s->x[fi];
        if (!o || !cfstring_to_c(o, objfmt, sizeof objfmt)) return 0;
        fmt = objfmt;
    } else {
        fmt = (const char *)(uintptr_t)s->x[fi];
        if (!fmt) return 0;
    }

    unsigned char cls[32];
    int n = classify(fmt, cls, 32);
    if (!n) return 1;

    const unsigned long *va = (const unsigned long *)(uintptr_t)s->sp;
    int ngp = fi + 1;
    int nsse = 0;
    int novf = 0;
    for (int k = 0; k < n; k++) {
        unsigned long slot = va[k];
        if (cls[k]) {
            if (nsse < 8) { memset(vs + 16 * nsse, 0, 16); memcpy(vs + 16 * nsse, &slot, 8); nsse++; }
            else if (novf < A64_VA_OVF_MAX) a64_va_ovf_buf[novf++] = slot;
        } else {
            if (ngp < 8) xs[ngp++] = slot;
            else if (novf < A64_VA_OVF_MAX) a64_va_ovf_buf[novf++] = slot;
        }
    }
    if (novf) a64_va_ovf = a64_va_ovf_buf;
    static int tr = -1;
    if (tr < 0) tr = getenv("ARM2X86_TRACE_INTERP") ? 1 : 0;
    if (tr) fprintf(stderr, "[xlat2] interp: %s variadic, %d args (%d integer, %d floating) off the arm stack\n",
                    name, n, ngp - fi - 1, nsse);
    return 1;
}

#include "narrow8.h"
int a64_native_return_is_u8(const char *name) {
    if (!name) return 0;
    const char *n = name[0] == '_' ? name + 1 : name;
    unsigned lo = 0, hi = sizeof NARROW8 / sizeof NARROW8[0];
    while (lo < hi) {
        unsigned mid = lo + (hi - lo) / 2;
        int c = strcmp(NARROW8[mid], n);
        if (!c) return 1;
        if (c < 0) lo = mid + 1; else hi = mid;
    }
    return 0;
}
