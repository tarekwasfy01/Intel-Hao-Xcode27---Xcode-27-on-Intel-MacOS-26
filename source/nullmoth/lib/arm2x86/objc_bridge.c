
#include <stdio.h>
#include "a2x_diag.h"
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <pthread.h>
#include <sys/mman.h>
#include <unistd.h>
#include <objc/runtime.h>
extern FILE *a2x_errf(void);
#include <objc/message.h>
#include <ffi/ffi.h>
#include <dlfcn.h>

extern __thread unsigned long __arm_sp;
__thread unsigned char __arm2x86_rf[208] __attribute__((aligned(16)));
extern unsigned long __arm_text_base, __arm_text_size;
unsigned long __arm2x86_cb(unsigned long fn);
extern void NSGetSizeAndAlignment(const char *, unsigned long *, unsigned long *);
extern void objc_msgSendSuper2(void); extern void objc_msgSendSuper2_stret(void);

static void die2(const char *m, const char *a) { fprintf(a2x_errf(), "FATAL: objc_bridge: %s %s\n", m, a ? a : ""); abort(); }
static const char *a2x_diag_class, *a2x_diag_selector, *a2x_diag_encoding;
#define RX(i) (((uint64_t *)__arm2x86_rf)[i])
#define RV(j) (__arm2x86_rf + 80 + 16 * (j))

static const char *skipq(const char *t) { while (*t && strchr("rnNoORVA", *t)) t++; return t; }

struct tcache { struct tcache *next; char *enc; ffi_type *t; };
static struct tcache *gT; static pthread_mutex_t gTm = PTHREAD_MUTEX_INITIALIZER;
static const char *parse_type(const char *t, ffi_type **out);
static const char *skip_type(const char *t);
static int hfa(ffi_type *t, int *isd);

struct uinfo { struct uinfo *next; ffi_type *t; int nh, isd; };
static struct uinfo *gU;
static struct uinfo *ufind(ffi_type *t) {
    for (struct uinfo *u = __atomic_load_n(&gU, __ATOMIC_ACQUIRE); u; u = u->next) if (u->t == t) return u;
    return NULL;
}

static void lay(ffi_type *t) {
    if (t->type != FFI_TYPE_STRUCT || t->size || !t->elements) return;
    size_t off = 0, al = 1;
    for (ffi_type **e = t->elements; *e; e++) {
        lay(*e); size_t a = (*e)->alignment ? (*e)->alignment : 1;
        off = (off + a - 1) & ~(a - 1); off += (*e)->size; if (a > al) al = a;
    }
    __atomic_store_n(&t->alignment, (unsigned short)al, __ATOMIC_RELAXED);
    __atomic_store_n(&t->size, (off + al - 1) & ~(al - 1), __ATOMIC_RELEASE);
}

static void mark(ffi_type *t, size_t off, unsigned char *cls, size_t nch, size_t A) {
    if (t->type == FFI_TYPE_STRUCT) {
        size_t o = off;
        for (ffi_type **e = t->elements; e && *e; e++) {
            size_t a = (*e)->alignment ? (*e)->alignment : 1;
            o = (o + a - 1) & ~(a - 1); mark(*e, o, cls, nch, A); o += (*e)->size;
        }
        return;
    }
    if (!t->size) return;
    unsigned char c = (t->type == FFI_TYPE_FLOAT || t->type == FFI_TYPE_DOUBLE) ? 1 : 2;
    for (size_t b = off / A; b <= (off + t->size - 1) / A && b < nch; b++) if (cls[b] < c) cls[b] = c;
}

static const char *enc_end(const char *t) {
    int d = 0;
    do {
        if (!*t) return t;
        if (*t == '"') { t++; while (*t && *t != '"') t++; if (!*t) return t; }
        else if (*t == '(' || *t == '{' || *t == '[') d++;
        else if (*t == ')' || *t == '}' || *t == ']') d--;
        t++;
    } while (d > 0);
    return t;
}

static const char *skip_block_sig(const char *t) {
    if (*t != '<') return t;
    int depth = 0;
    for (; *t; t++) {
        if (*t == '"') { t++; while (*t && *t != '"') t++; if (!*t) return t; continue; }
        if (*t == '<') depth++;
        else if (*t == '>' && --depth == 0) return t + 1;
    }
    return t;
}
static const char *skip_type(const char *t) {
    t = skipq(t);
    switch (*t) {
    case 0: return t;
    case '{': case '(': case '[': return enc_end(t);
    case '^': return skip_type(t + 1);
    case 'b': t++; while (*t >= '0' && *t <= '9') t++; return t;
    case '@': t++; if (*t == '?') return skip_block_sig(t + 1);
        if (*t == '"') { t++; while (*t && *t != '"') t++; if (*t) t++; }
        return t;
    default: return t + 1;
    }
}
static const char *parse_union(const char *t, ffi_type **out) {
    const char *start = t, *end = enc_end(t); size_t len = (size_t)(end - start);
    pthread_mutex_lock(&gTm);
    for (struct tcache *c = gT; c; c = c->next)
        if (strlen(c->enc) == len && !memcmp(c->enc, start, len)) { *out = c->t; pthread_mutex_unlock(&gTm); return end; }
    pthread_mutex_unlock(&gTm);
    const char *p = t + 1;
    while (*p && *p != '=' && *p != ')') p++;
    if (*p == '=') p++;
    ffi_type *mt[128]; size_t mn[128]; int nm = 0;
    while (*p && *p != ')') {
        if (nm >= 128) die2("union with > 128 members", start);
        size_t cnt = 1; ffi_type *et;
        if (*p == '[') {
            const char *q = p + 1; cnt = 0;
            while (*q >= '0' && *q <= '9') cnt = cnt * 10 + (size_t)(*q++ - '0');
            q = parse_type(q, &et); if (*q == ']') q++; p = q;
        } else p = parse_type(p, &et);
        lay(et); mt[nm] = et; mn[nm] = cnt; nm++;
    }
    size_t sz = 0, A = 1;
    for (int i = 0; i < nm; i++) {
        size_t s = mt[i]->size * mn[i], a = mt[i]->alignment ? mt[i]->alignment : 1;
        if (s > sz) sz = s;
        if (a > A) A = a;
    }
    if (A > 8) die2("union member aligned beyond 8 bytes (long double / vector: not bridged)", start);
    sz = (sz + A - 1) & ~(A - 1);
    size_t nch = sz / A; unsigned char *cls = calloc(nch ? nch : 1, 1);
    for (int i = 0; i < nm; i++) for (size_t k = 0; k < mn[i]; k++) mark(mt[i], k * mt[i]->size, cls, nch, A);
    int isd = -1, nh = 0, ok = nm > 0;
    for (int i = 0; i < nm && ok; i++) { int h = hfa(mt[i], &isd); if (h <= 0) ok = 0; else if ((size_t)h * mn[i] > (size_t)nh) nh = h * (int)mn[i]; }
    if (!ok || nh < 1 || nh > 4 || sz != (size_t)nh * (isd ? 8 : 4)) nh = 0;
    ffi_type **els = calloc(nch + 1, sizeof *els);
    for (size_t b = 0; b < nch; b++) {
        if (cls[b] == 1) {
            if (A < 4) die2("union float chunk narrower than 4 bytes (impossible encoding)", start);
            els[b] = A == 8 ? &ffi_type_double : &ffi_type_float;
        } else els[b] = A == 8 ? &ffi_type_uint64 : A == 4 ? &ffi_type_uint32 : A == 2 ? &ffi_type_uint16 : &ffi_type_uint8;
    }
    free(cls);
    ffi_type *st = calloc(1, sizeof *st); st->type = FFI_TYPE_STRUCT; st->elements = els;
    if (nch) lay(st);
    struct uinfo *u = calloc(1, sizeof *u); u->t = st; u->nh = nh; u->isd = isd;
    pthread_mutex_lock(&gTm);
    for (struct tcache *c = gT; c; c = c->next)
        if (strlen(c->enc) == len && !memcmp(c->enc, start, len)) { *out = c->t; pthread_mutex_unlock(&gTm); free(els); free(st); free(u); return end; }
    u->next = gU; __atomic_store_n(&gU, u, __ATOMIC_RELEASE);
    struct tcache *c = calloc(1, sizeof *c); c->enc = strndup(start, len); c->t = st; c->next = gT; gT = c;
    pthread_mutex_unlock(&gTm);
    *out = st; return end;
}
static const char *parse_type(const char *t, ffi_type **out) {
    t = skipq(t);
    switch (*t) {
    case 'c': *out = &ffi_type_sint8; return t + 1;   case 'C': *out = &ffi_type_uint8; return t + 1;
    case 'B': *out = &ffi_type_uint8; return t + 1;
    case 's': *out = &ffi_type_sint16; return t + 1;  case 'S': *out = &ffi_type_uint16; return t + 1;
    case 'i': *out = &ffi_type_sint32; return t + 1;  case 'I': *out = &ffi_type_uint32; return t + 1;
    case 'l': case 'q': *out = &ffi_type_sint64; return t + 1;
    case 'L': case 'Q': *out = &ffi_type_uint64; return t + 1;
    case 'f': *out = &ffi_type_float; return t + 1;   case 'd': *out = &ffi_type_double; return t + 1;
    case 'v': *out = &ffi_type_void; return t + 1;
    case '*': case '#': case ':': *out = &ffi_type_pointer; return t + 1;
    case '@': *out = &ffi_type_pointer; t++;
        if (*t == '?') t = skip_block_sig(t + 1);
        else if (*t == '"') { t++; while (*t && *t != '"') t++; if (*t) t++; }
        return t;
    case '^': *out = &ffi_type_pointer; return skip_type(t + 1);
    case '?': *out = &ffi_type_pointer; return t + 1;
    case '[': {
        *out = &ffi_type_pointer; t++; while (*t >= '0' && *t <= '9') t++; t = skip_type(t); return *t == ']' ? t + 1 : t; }
    case '{': {
        const char *start = t, *p = t + 1;
        while (*p && *p != '=' && *p != '}') p++;
        if (*p == '=') p++;

        int cap = 32, n = 0; ffi_type **el = malloc((size_t)cap * sizeof *el);
        if (!el) die2("out of memory parsing struct", start);
        while (*p && *p != '}') {
            if (n + 1 >= cap) { cap *= 2; el = realloc(el, (size_t)cap * sizeof *el); if (!el) die2("out of memory parsing struct", start); }

            if (*p == '[') {
                const char *q = p + 1; int cnt = 0;
                while (*q >= '0' && *q <= '9') cnt = cnt * 10 + (*q++ - '0');
                ffi_type *et;
                /* CoreThemeDefinition emits {?=[4]} for its four 16-byte
                   opaque transformation columns. The element encoding is
                   omitted by Apple's metadata, so accept only this exact
                   struct shape and model each column as an opaque 16-byte
                   ABI unit. Other incomplete array encodings remain errors. */
                if (p == start + 3 && cnt == 4 && *q == ']' && q[1] == '}') {
                    et = &ffi_type_longdouble;
                } else {
                    q = parse_type(q, &et);
                }
                if (*q == ']') q++;
                if (cnt > (1 << 20)) die2("struct array member too large to bridge", start);
                if (n + cnt + 1 >= cap) { while (n + cnt + 1 >= cap) cap *= 2; el = realloc(el, (size_t)cap * sizeof *el); if (!el) die2("out of memory parsing struct", start); }
                for (int k = 0; k < cnt; k++) el[n++] = et;
                p = q; continue;
            }

            if (*p == 'b') {
                unsigned bits = 0;
                while (*p == 'b') { p++; unsigned w = 0; while (*p >= '0' && *p <= '9') w = w * 10 + (unsigned)(*p++ - '0'); bits += w; }
                while (bits) {
                    ffi_type *it = bits > 32 ? &ffi_type_uint64 : bits > 16 ? &ffi_type_uint32 : bits > 8 ? &ffi_type_uint16 : &ffi_type_uint8;
                    unsigned take = bits > 64 ? 64 : bits > 32 ? bits : bits > 16 ? bits : bits > 8 ? bits : bits;
                    if (n + 1 >= cap) { cap *= 2; el = realloc(el, (size_t)cap * sizeof *el); if (!el) die2("out of memory parsing struct", start); }
                    el[n++] = it; bits -= take;
                }
                continue;
            }
            p = parse_type(p, &el[n++]);
        }
        if (*p == '}') p++;
        size_t len = (size_t)(p - start);
        pthread_mutex_lock(&gTm);
        for (struct tcache *c = gT; c; c = c->next) if (strlen(c->enc) == len && !memcmp(c->enc, start, len)) { *out = c->t; pthread_mutex_unlock(&gTm); free(el); return p; }
        ffi_type *st = calloc(1, sizeof *st); ffi_type **els = calloc((size_t)n + 1, sizeof *els);
        memcpy(els, el, (size_t)n * sizeof *els); free(el); st->type = FFI_TYPE_STRUCT; st->elements = els;
        struct tcache *c = calloc(1, sizeof *c); c->enc = strndup(start, len); c->t = st; c->next = gT; gT = c;
        pthread_mutex_unlock(&gTm);
        *out = st; return p; }
    case '(': return parse_union(t, out);
    case 'b': {
        unsigned bits = 0;
        while (*t == 'b') { t++; unsigned w = 0; while (*t >= '0' && *t <= '9') w = w * 10 + (unsigned)(*t++ - '0'); bits += w; }
        if (bits > 64) die2("bitfield run wider than 64 bits outside a struct", t);
        *out = bits > 32 ? &ffi_type_uint64 : bits > 16 ? &ffi_type_uint32 : bits > 8 ? &ffi_type_uint16 : &ffi_type_uint8;
        return t; }
    case 'D': die2("long double argument (arm64 double, x86 80-bit — not bridged)", t);
    }
    fprintf(a2x_errf(), "objc_bridge: parser context class=%s selector=%s full_encoding=%s offset=%td unexpected_tail=%s\n",
            a2x_diag_class ? a2x_diag_class : "(unknown)",
            a2x_diag_selector ? a2x_diag_selector : "(unknown)",
            a2x_diag_encoding ? a2x_diag_encoding : "(unknown)",
            a2x_diag_encoding && t >= a2x_diag_encoding ? t - a2x_diag_encoding : (ptrdiff_t)-1,
            t ? t : "(null)");
    fflush(a2x_errf());
    die2("unknown type encoding", t); return t;
}

static int hfa(ffi_type *t, int *isd) {
    if (t->type == FFI_TYPE_FLOAT || t->type == FFI_TYPE_DOUBLE) { int d = t->type == FFI_TYPE_DOUBLE;
        if (*isd < 0) *isd = d; return *isd == d ? 1 : -100; }
    if (t->type != FFI_TYPE_STRUCT) return -100;
    struct uinfo *u = ufind(t);
    if (u) { if (!u->nh) return -100; if (*isd < 0) *isd = u->isd; return *isd == u->isd ? u->nh : -100; }
    int n = 0; for (ffi_type **e = t->elements; *e; e++) n += hfa(*e, isd);
    return n;
}

static int hfa4(ffi_type *t, int *isd) {
    int n = hfa(t, isd);
    if (n < 1 || n > 4) return 0;
    if (t->size != (size_t)n * (*isd ? 8 : 4)) return 0;
    return n;
}
static void hfa_leaves(ffi_type *t, unsigned char *base, size_t *off, unsigned char **leaf, int *k) {
    if (t->type == FFI_TYPE_STRUCT) {
        for (ffi_type **e = t->elements; *e; e++) hfa_leaves(*e, base, off, leaf, k);
        return;
    }
    *off = (*off + t->alignment - 1) & ~(size_t)(t->alignment - 1);
    leaf[(*k)++] = base + *off; *off += t->size;
}

struct blk_desc { unsigned long reserved, size; unsigned long copy, dispose; };
struct blk { void *isa; int flags, reserved; unsigned long invoke; struct blk_desc *desc; };
static int in_text(unsigned long a) { return a >= __arm_text_base && a < __arm_text_base + __arm_text_size; }
static void make_writable(void *p, size_t n) {
    unsigned long ps = (unsigned long)sysconf(_SC_PAGESIZE), a = (unsigned long)p & ~(ps - 1);
    mprotect((void *)a, ((unsigned long)p + n - a + ps - 1) & ~(ps - 1), PROT_READ | PROT_WRITE);
}

void *__arm2x86_blk(void *b0) {
    struct blk *b = b0;
    if (!b || !in_text(b->invoke)) return b0;

    { static int tr = -1; if (tr < 0) tr = getenv("ARM2X86_TRACE_CB") ? 1 : 0;
      if (tr) fprintf(a2x_errf(), "[blk] wrap block=%p invoke=0x%lx flags=0x%x\n", b0, b->invoke, b->flags); }
    make_writable(&b->invoke, 8);
    b->invoke = __arm2x86_cb(b->invoke);
    if ((b->flags & (1 << 25)) && b->desc && (in_text(b->desc->copy) || in_text(b->desc->dispose))) {
        make_writable(b->desc, sizeof *b->desc);
        b->desc->copy = __arm2x86_cb(b->desc->copy); b->desc->dispose = __arm2x86_cb(b->desc->dispose);
    }
    return b0;
}

struct a2x_byref {
    void *isa;
    struct a2x_byref *forwarding;
    int32_t flags, size;
};
struct a2x_byref_helpers { unsigned long keep, destroy; };
static void a2x_prepare_byref(const void *object) {
    struct a2x_byref *b = (struct a2x_byref *)object;
    if (!b) return;
    b = b->forwarding;
    if (!b || !(b->flags & (1 << 25))) return;
    if (b->size < (int32_t)(sizeof *b + sizeof(struct a2x_byref_helpers)))
        die2("invalid byref helper header", NULL);
    struct a2x_byref_helpers *h = (void *)(b + 1);
    unsigned long *slots[] = { &h->keep, &h->destroy };
    for (int i = 0; i < 2; ++i) {
        unsigned long old = __atomic_load_n(slots[i], __ATOMIC_ACQUIRE);
        if (in_text(old)) {
            unsigned long native = __arm2x86_cb(old);
            __atomic_compare_exchange_n(slots[i], &old, native, 0,
                                       __ATOMIC_RELEASE, __ATOMIC_RELAXED);
        }
    }
}
static pthread_once_t a2x_block_runtime_once = PTHREAD_ONCE_INIT;
static void (*a2x_real_assign)(void *, const void *, int);
static void (*a2x_real_dispose)(const void *, int);
static void *(*a2x_real_copy)(const void *);
static void (*a2x_real_release)(const void *);
static void a2x_resolve_block_runtime(void) {
    a2x_real_assign = dlsym(RTLD_NEXT, "_Block_object_assign");
    a2x_real_dispose = dlsym(RTLD_NEXT, "_Block_object_dispose");
    a2x_real_copy = dlsym(RTLD_NEXT, "_Block_copy");
    a2x_real_release = dlsym(RTLD_NEXT, "_Block_release");
    if (!a2x_real_assign || !a2x_real_dispose || !a2x_real_copy || !a2x_real_release)
        die2("native block runtime unavailable", NULL);
}
void *_Block_copy(const void *block) {
    pthread_once(&a2x_block_runtime_once, a2x_resolve_block_runtime);
    return a2x_real_copy(__arm2x86_blk((void *)block));
}

extern void *_NSConcreteStackBlock[], *_NSConcreteMallocBlock[], *_NSConcreteGlobalBlock[];
static int a2x_is_block(uint64_t v) {
    if (v < 4096 || (v & 7)) return 0;
    void *isa = *(void **)v;
    return isa == (void *)_NSConcreteStackBlock || isa == (void *)_NSConcreteMallocBlock || isa == (void *)_NSConcreteGlobalBlock;
}
extern id objc_retainBlock(id);
id __arm2x86_objc_retainBlock(id b) { return objc_retainBlock((id)__arm2x86_blk((void *)b)); }
void _Block_release(const void *block) {
    pthread_once(&a2x_block_runtime_once, a2x_resolve_block_runtime);
    a2x_real_release(__arm2x86_blk((void *)block));
}
void _Block_object_assign(void *dest, const void *object, int flags) {
    pthread_once(&a2x_block_runtime_once, a2x_resolve_block_runtime);
    if ((flags & 15) == 8) a2x_prepare_byref(object);
    else if ((flags & 15) == 7) object = __arm2x86_blk((void *)object);
    a2x_real_assign(dest, object, flags);
}
void _Block_object_dispose(const void *object, int flags) {
    pthread_once(&a2x_block_runtime_once, a2x_resolve_block_runtime);
    if ((flags & 15) == 8) a2x_prepare_byref(object);
    a2x_real_dispose(object, flags);
}

unsigned long __arm2x86_mapcls(unsigned long a);

static unsigned long a2x_twin_guest_addr(Class c);

#include <stdarg.h>
static void arm_va2(va_list ap) { ap[0].gp_offset = 48; ap[0].fp_offset = 176; ap[0].overflow_arg_area = (void *)__arm_sp; ap[0].reg_save_area = NULL; }
static id msg(id r, const char *s) { return ((id (*)(id, SEL))objc_msgSend)(r, sel_registerName(s)); }

static const char *const A2X_VARSELS[] = {
    "stringWithFormat:", "initWithFormat:", "localizedStringWithFormat:", "stringByAppendingFormat:",
    "appendFormat:", "predicateWithFormat:", "raise:format:", "arrayWithObjects:", "setWithObjects:",
    "initWithObjects:", "orderedSetWithObjects:", "dictionaryWithObjectsAndKeys:", "initWithObjectsAndKeys:",
};
#define A2X_NVARSEL ((int)(sizeof A2X_VARSELS / sizeof A2X_VARSELS[0]))
static SEL a2x_varsel[A2X_NVARSEL];
static int a2x_varsel_ready;

__attribute__((noinline)) static int var_send(void) {
    if (!__atomic_load_n(&a2x_varsel_ready, __ATOMIC_ACQUIRE)) {
        for (int i = 0; i < A2X_NVARSEL; i++) a2x_varsel[i] = sel_registerName(A2X_VARSELS[i]);
        __atomic_store_n(&a2x_varsel_ready, 1, __ATOMIC_RELEASE);
    }
    { SEL s = (SEL)RX(1); int i = 0;
      while (i < A2X_NVARSEL && s != a2x_varsel[i]) i++;
      if (i == A2X_NVARSEL) return 0; }
    id self = (id)__arm2x86_mapcls(RX(0)); const char *sn = sel_getName((SEL)RX(1)); id r = nil; va_list ap;
    if (!self) return 0;
    #define FMT_INIT(obj) ((id (*)(id, SEL, id, va_list))objc_msgSend)(obj, sel_registerName("initWithFormat:arguments:"), (id)RX(2), ap)
    if (!strcmp(sn, "stringWithFormat:")) { arm_va2(ap); r = msg(FMT_INIT(msg(self, "alloc")), "autorelease"); }
    else if (!strcmp(sn, "initWithFormat:")) { arm_va2(ap); r = FMT_INIT(self); }
    else if (!strcmp(sn, "localizedStringWithFormat:")) { arm_va2(ap);
        r = ((id (*)(id, SEL, id, id, va_list))objc_msgSend)(msg(self, "alloc"), sel_registerName("initWithFormat:locale:arguments:"),
                                                           (id)RX(2), msg((id)objc_getClass("NSLocale"), "currentLocale"), ap);
        r = msg(r, "autorelease"); }
    else if (!strcmp(sn, "stringByAppendingFormat:")) { arm_va2(ap); id t = FMT_INIT(msg((id)objc_getClass("NSString"), "alloc"));
        r = ((id (*)(id, SEL, id))objc_msgSend)(self, sel_registerName("stringByAppendingString:"), msg(t, "autorelease")); }
    else if (!strcmp(sn, "appendFormat:")) { arm_va2(ap); id t = FMT_INIT(msg((id)objc_getClass("NSString"), "alloc"));
        ((void (*)(id, SEL, id))objc_msgSend)(self, sel_registerName("appendString:"), msg(t, "autorelease")); }
    else if (!strcmp(sn, "predicateWithFormat:")) { arm_va2(ap);
        r = ((id (*)(id, SEL, id, va_list))objc_msgSend)(self, sel_registerName("predicateWithFormat:arguments:"), (id)RX(2), ap); }
    else if (!strcmp(sn, "raise:format:")) { arm_va2(ap);
        ((void (*)(id, SEL, id, id, va_list))objc_msgSend)(self, sel_registerName("raise:format:arguments:"), (id)RX(2), (id)RX(3), ap); }
    else if (!strcmp(sn, "arrayWithObjects:") || !strcmp(sn, "setWithObjects:") || !strcmp(sn, "initWithObjects:") ||
             !strcmp(sn, "orderedSetWithObjects:")) {
        unsigned long n = 0; id first = (id)RX(2), o = first;
        unsigned long *st = (unsigned long *)__arm_sp;
        while (o && n < 4096) { n++; o = (id)st[n - 1]; }
        id *objs = (id *)__builtin_alloca((n ? n : 1) * sizeof *objs);
        if (n) objs[0] = first;
        for (unsigned long i = 1; i < n; i++) objs[i] = (id)st[i - 1];
        const char *cs = !strcmp(sn, "initWithObjects:") ? "initWithObjects:count:" :
                         !strcmp(sn, "setWithObjects:") ? "setWithObjects:count:" :
                         !strcmp(sn, "orderedSetWithObjects:") ? "orderedSetWithObjects:count:" : "arrayWithObjects:count:";
        r = ((id (*)(id, SEL, id *, unsigned long))objc_msgSend)(self, sel_registerName(cs), objs, n); }
    else if (!strcmp(sn, "dictionaryWithObjectsAndKeys:") || !strcmp(sn, "initWithObjectsAndKeys:")) {
        unsigned long n = 0; unsigned long *st = (unsigned long *)__arm_sp;
        id first = (id)RX(2), v = first;
        while (v && n < 2048) { n++; v = (id)st[2 * n - 1]; }
        id *vals = (id *)__builtin_alloca((n ? n : 1) * sizeof *vals);
        id *keys = (id *)__builtin_alloca((n ? n : 1) * sizeof *keys);
        for (unsigned long i = 0; i < n; i++) {
            vals[i] = i ? (id)st[2 * i - 1] : first;
            keys[i] = (id)st[2 * i];
        }
        r = ((id (*)(id, SEL, id *, id *, unsigned long))objc_msgSend)(self, sel_registerName(
                !strcmp(sn, "initWithObjectsAndKeys:") ? "initWithObjects:forKeys:count:" : "dictionaryWithObjects:forKeys:count:"),
                vals, keys, n); }
    else return 0;
    RX(0) = (uint64_t)r; return 1;
}

static int gpu_as_m4(SEL sel, uint64_t fam, uint64_t *out) {
    static int on = -1; static SEL sf;
    if (on < 0) { on = getenv("ARM2X86_GPU_AS_M4") != 0; sf = sel_registerName("supportsFamily:");
                  if (on) fprintf(a2x_errf(), "[xlat2] GPU families answered AS THE M4 (ARM2X86_GPU_AS_M4, bring-up only)\n"); }
    if (!on || sel != sf) return 0;
    *out = (fam >= 1001 && fam <= 1009) || fam == 2001 || fam == 2002 || (fam >= 3001 && fam <= 3003) || fam == 5001 || fam == 5002;
    return 1;
}

static const char *a2x_clsname(const void *p) {
    uintptr_t v = (uintptr_t)p;
    if (!v) return "(nil)";
    if (v & 1) return "(tagged: low bit, x86_64 form)";
    if (v >> 63) return "(tagged: high bit, arm64 form)";
    if (v & 7) return "(misaligned)";
    if (v < 0x1000) return "(not a pointer)";
    Class c = object_getClass((id)p);
    if (!c || ((uintptr_t)c & 7) || (uintptr_t)c < 0x1000) return "(no class)";
    return class_getName(c);
}
#define A2X_MSGRING 64

static struct { SEL sel; Class rcls; Class start; const void *rcv; int super; } g_msgring[A2X_MSGRING];
static unsigned g_msgring_n;
void a2x_dump_msgring(void) {
    unsigned n = g_msgring_n < A2X_MSGRING ? g_msgring_n : A2X_MSGRING;
    if (!n) { fprintf(a2x_errf(), "[xlat2]   no ObjC messages recorded\n"); return; }
    fprintf(a2x_errf(), "[xlat2]   last %u ObjC messages (newest first):\n", n);
    for (unsigned i = 0; i < n; i++) {
        unsigned k = (g_msgring_n - 1 - i) % A2X_MSGRING;

        const char *cname = g_msgring[k].rcls ? class_getName(g_msgring[k].rcls) : a2x_clsname(g_msgring[k].rcv);
        const char *sname = g_msgring[k].sel ? sel_getName(g_msgring[k].sel) : "?";
        const char *start = g_msgring[k].start ? class_getName(g_msgring[k].start) : 0;
        fprintf(a2x_errf(), "[xlat2]     %2u %s[%s %s]  receiver=%p%s%s\n", i, g_msgring[k].super ? "super " : "",
                cname ? cname : "?", sname, g_msgring[k].rcv,
                start ? "  lookup starts at " : "", start ? start : "");
    }
}

static __thread int a2x_sret_via_x8;

#define A2X_PLANS 4096
#define A2X_PLAN_PROBE 8
#define A2X_MAX_ARGS 128
struct a2x_plan {
    Class cls; SEL sel;
    char *types;
    ffi_type *rt; int na; int simple;
    int bigpat;
    ffi_type *at[A2X_MAX_ARGS]; const char *aenc[A2X_MAX_ARGS];

    unsigned char abytes[A2X_MAX_ARGS];
    unsigned char xform[A2X_MAX_ARGS];
    ffi_cif cif;
};
static struct a2x_plan *g_plans[A2X_PLANS];
static pthread_mutex_t g_planm = PTHREAD_MUTEX_INITIALIZER;

static unsigned a2x_plan_hash(Class cls, SEL sel) {
    uint64_t h = (uint64_t)(uintptr_t)cls * 0x9E3779B97F4A7C15ULL ^ (uint64_t)(uintptr_t)sel * 0xC2B2AE3D27D4EB4FULL;
    return (unsigned)((h >> 32) ^ h);
}

static struct a2x_plan *a2x_plan_find(Class cls, SEL sel) {
    unsigned h = a2x_plan_hash(cls, sel);
    for (unsigned i = 0; i < A2X_PLAN_PROBE; i++) {
        struct a2x_plan *p = __atomic_load_n(&g_plans[(h + i) & (A2X_PLANS - 1)], __ATOMIC_ACQUIRE);
        if (!p) return 0;
        if (p->cls == cls && p->sel == sel) return p;
    }
    return 0;
}

enum { A2X_BIG_S24_S24 = 1, A2X_BIG_S24, A2X_BIG_S32, A2X_BIG_S48 };
typedef struct { uint64_t w[3]; } a2x_s24;
typedef struct { uint64_t w[4]; } a2x_s32;
typedef struct { uint64_t w[6]; } a2x_s48;

static int a2x_int_class(ffi_type *t) {
    switch (t->type) {
    case FFI_TYPE_INT: case FFI_TYPE_SINT8: case FFI_TYPE_UINT8: case FFI_TYPE_SINT16: case FFI_TYPE_UINT16:
    case FFI_TYPE_SINT32: case FFI_TYPE_UINT32: case FFI_TYPE_SINT64: case FFI_TYPE_UINT64: case FFI_TYPE_POINTER:
        return 1;
    default: return 0;
    }
}

static struct a2x_plan *a2x_plan_add(Class cls, SEL sel, const char *types) {
    struct a2x_plan *p = (struct a2x_plan *)calloc(1, sizeof *p);
    if (!p) return 0;
    p->cls = cls; p->sel = sel;
    if (!(p->types = strdup(types))) { free(p); return 0; }
    const char *t = p->types;
    t = parse_type(t, &p->rt); while (*t >= '0' && *t <= '9') t++;
    while (*t) {
        if (p->na == A2X_MAX_ARGS) { free(p->types); free(p); return 0; }
        p->aenc[p->na] = skipq(t); t = parse_type(t, &p->at[p->na]);
        while (*t >= '0' && *t <= '9') t++; p->na++;
    }
    if (p->na < 2 || ffi_prep_cif(&p->cif, FFI_DEFAULT_ABI, (unsigned)p->na, p->rt, p->at) != FFI_OK) {
        free(p->types); free(p); return 0;
    }
    p->simple = p->na <= 8 && (p->rt->type == FFI_TYPE_VOID || a2x_int_class(p->rt));
    for (int i = 0; i < p->na; i++) {
        size_t sz = p->at[i]->size;
        p->abytes[i] = (unsigned char)(sz > 8 ? 8 : (sz ? sz : 8));
        const char *e = p->aenc[i];

        if (e[0] == '@' && e[1] == '?') p->xform[i] = 1;
        else if (e[0] == '@') p->xform[i] = (i >= 2) ? 3 : 2;
        else if (e[0] == '#' && i >= 2) p->xform[i] = 4;
        else p->xform[i] = 0;
        if (!a2x_int_class(p->at[i])) p->simple = 0;

        if (!strncmp(e, "[1{__va_list_tag", 16) || !strncmp(e, "^{__va_list_tag", 15)) p->simple = 0;
    }

    if (p->na >= 3 && p->na <= 4 && !p->simple && (p->rt->type == FFI_TYPE_VOID || a2x_int_class(p->rt))
        && a2x_int_class(p->at[0]) && a2x_int_class(p->at[1])) {
        size_t s2 = p->at[2]->size, s3 = p->na == 4 ? p->at[3]->size : 0;

        int isd2 = -1, isd3 = -1;
        int big2 = p->at[2]->type == FFI_TYPE_STRUCT && p->at[2]->alignment <= 8 && !(s2 & 7) && !hfa4(p->at[2], &isd2);
        int big3 = p->na == 4 && p->at[3]->type == FFI_TYPE_STRUCT && p->at[3]->alignment <= 8 && !(s3 & 7)
                   && !hfa4(p->at[3], &isd3);
        if (p->na == 4 && big2 && big3 && s2 == 24 && s3 == 24) p->bigpat = A2X_BIG_S24_S24;
        else if (p->na == 3 && big2 && s2 == 24) p->bigpat = A2X_BIG_S24;
        else if (p->na == 3 && big2 && s2 == 32) p->bigpat = A2X_BIG_S32;
        else if (p->na == 3 && big2 && s2 == 48) p->bigpat = A2X_BIG_S48;
    }

    unsigned h = a2x_plan_hash(cls, sel);
    pthread_mutex_lock(&g_planm);
    for (unsigned i = 0; i < A2X_PLAN_PROBE; i++) {
        struct a2x_plan **slot = &g_plans[(h + i) & (A2X_PLANS - 1)];
        if (*slot) {
            if ((*slot)->cls == cls && (*slot)->sel == sel) {
                struct a2x_plan *won = *slot;
                pthread_mutex_unlock(&g_planm);
                free(p->types); free(p);
                return won;
            }
            continue;
        }
        __atomic_store_n(slot, p, __ATOMIC_RELEASE);
        pthread_mutex_unlock(&g_planm);
        return p;
    }
    pthread_mutex_unlock(&g_planm);
    free(p->types); free(p);
    return 0;
}

static void msg_send(int super) {
    { uint64_t r_; if (!super && RX(0) && gpu_as_m4((SEL)RX(1), RX(2), &r_)) { RX(0) = r_; return; } }
    if (!super && var_send()) return;
    uint64_t x0 = RX(0); SEL sel = (SEL)RX(1); struct objc_super sup_copy;
    if (!x0) { RX(0) = 0; RX(1) = 0; memset(RV(0), 0, 64); return; }
    Class cls; Method m; struct a2x_plan *pl = 0;
    if (super) { struct objc_super *sp = (struct objc_super *)x0;
                 sup_copy.receiver = (id)__arm2x86_mapcls((unsigned long)sp->receiver);
                 sup_copy.super_class = (Class)__arm2x86_mapcls((unsigned long)sp->super_class);
                 RX(0) = (uint64_t)&sup_copy;

                 if (!sup_copy.super_class) die2("super send with a NULL super_class (its __objc_superrefs slot was "
                                                 "never filled) — super would restart at the receiver", sel_getName(sel));
                 cls = class_getSuperclass(sup_copy.super_class);

                 if (sup_copy.super_class) {
                     const uintptr_t *w = (const uintptr_t *)sup_copy.super_class;
                     if (!((uintptr_t)w & 7) && w[0] == 0x305 && w[1] && !(w[1] & 7)) {
                         static int said;
                         if (said < 4) { said++;
                             fprintf(a2x_errf(), "objc_bridge: [super %s]: super_class %p is a Swift ObjCClassWrapper "
                                     "(objc_allocateClassPair cannot carry Swift metadata) — unwrapping to the class %p\n",
                                     sel_getName(sel), (void *)w, (void *)w[1]); }
                         sup_copy.super_class = (Class)w[1];
                         cls = class_getSuperclass(sup_copy.super_class);
                         m = cls ? class_getInstanceMethod(cls, sel) : 0;
                     }
                 }

                 {
                     Class rcls = sup_copy.receiver ? object_getClass((id)sup_copy.receiver) : Nil;

                     int bad = !cls, reachable = 0;
                     unsigned long sg = a2x_twin_guest_addr(sup_copy.super_class);
                     if (!sg) sg = (unsigned long)sup_copy.super_class;
                     for (Class k = rcls; k; k = class_getSuperclass(k)) {
                         unsigned long kg = a2x_twin_guest_addr(k);
                         if (!kg) kg = (unsigned long)k;
                         if (k == sup_copy.super_class || kg == sg) { reachable = 1; break; }
                     }
                     if (!reachable) bad = 1;
                     if (bad || cls == rcls) {
                         static int said;
                         if (said < 8) { said++;
                             fprintf(a2x_errf(), "objc_bridge: [super %s]: the __objc_superrefs slot holds %p, which is not "
                                     "this receiver's superclass — starting from %s's superclass instead\n",
                                     sel_getName(sel), (void *)sup_copy.super_class, rcls ? class_getName(rcls) : "?");

                             Class sl = sup_copy.super_class;
                             const char *sn = sl ? class_getName(sl) : "(nil)";
                             fprintf(a2x_errf(),
                                     "  slot      %p name=%-26s size=%-5lu byname=%p %s twin_of_guest=0x%lx\n",
                                     (void *)sl, sn, sl ? (unsigned long)class_getInstanceSize(sl) : 0UL,
                                     (void *)objc_getClass(sn),
                                     (sl && objc_getClass(sn) == sl) ? "(SAME)" : "(DIFFERENT!)",
                                     sl ? a2x_twin_guest_addr(sl) : 0UL);
                             fprintf(a2x_errf(), "  receiver  %p class=%p %s\n",
                                     (void *)sup_copy.receiver, (void *)rcls, rcls ? class_getName(rcls) : "?");
                             for (Class k = rcls; k; k = class_getSuperclass(k))
                                 fprintf(a2x_errf(), "    chain   %p %-26s size=%-5lu twin_of_guest=0x%lx%s\n",
                                         (void *)k, class_getName(k), (unsigned long)class_getInstanceSize(k),
                                         a2x_twin_guest_addr(k), k == sl ? "   <== THE SLOT" : "");
                         }

                         if (a2x_twin_guest_addr(sup_copy.super_class)) {
                             fprintf(a2x_errf(), "  -> KEEPING the slot: it is our twin of guest class 0x%lx, so the "
                                     "reachability miss is a representation mismatch, not a bad slot\n",
                                     a2x_twin_guest_addr(sup_copy.super_class));
                         } else if (rcls) {
                             fprintf(a2x_errf(), "  -> the slot is NOT a known class; falling back to %s's superclass %s. "
                                     "If this receiver is a SUBCLASS of the sending class this runs the WRONG init.\n",
                                     class_getName(rcls),
                                     class_getSuperclass(rcls) ? class_getName(class_getSuperclass(rcls)) : "(nil)");
                             sup_copy.super_class = rcls; cls = class_getSuperclass(rcls);
                             m = cls ? class_getInstanceMethod(cls, sel) : 0;
                         }
                     }
                 }
                 if (cls == sup_copy.super_class) {
                     static int said;
                     if (!said++) fprintf(a2x_errf(), "objc_bridge: %s is its OWN superclass — every `super` send on it "
                                          "recurses forever (first seen on %s)\n",
                                          class_getName(sup_copy.super_class), sel_getName(sel));
                 }

                 m = cls ? class_getInstanceMethod(cls, sel) : 0; }
    else { x0 = __arm2x86_mapcls(x0); RX(0) = x0; cls = object_getClass((id)x0);

           pl = a2x_plan_find(cls, sel); m = pl ? 0 : class_getInstanceMethod(cls, sel); }
    { unsigned k = g_msgring_n++ % A2X_MSGRING;

      const void *rcv = super ? (const void *)sup_copy.receiver : (const void *)x0;

      g_msgring[k].sel = sel; g_msgring[k].super = super;
      g_msgring[k].rcls = super ? object_getClass((id)sup_copy.receiver) : cls;
      g_msgring[k].start = super ? cls : (Class)0;
      g_msgring[k].rcv = rcv; }

    uint64_t *const a2x_rfx = (uint64_t *)__arm2x86_rf;
    unsigned char *const a2x_rfv = __arm2x86_rf + 80;
#undef RX
#undef RV
#define RX(i) (a2x_rfx[i])
#define RV(j) (a2x_rfv + 16 * (j))

    ffi_type *rt = 0; int na = 0; ffi_type *const *at = 0; const char *const *aenc = 0; ffi_cif *cif = 0;
    const char *sig = 0;
    ffi_type *at_l[A2X_MAX_ARGS]; const char *aenc_l[A2X_MAX_ARGS]; ffi_cif cif_l;
    if (!pl) {
    char tbuf[512]; char *types = tbuf; size_t tcap = sizeof tbuf; types[0] = 0;
    if (m) {
        const char *te = method_getTypeEncoding(m);
        if (te) {
            size_t tl = strlen(te);
            if (tl >= tcap) { tcap = tl + 1; types = (char *)__builtin_alloca(tcap); }
            memcpy(types, te, tl + 1);
        }
    }

    if (!types[0] && !super) {
        id tgt = ((id (*)(id, SEL, SEL))objc_msgSend)((id)x0, sel_registerName("forwardingTargetForSelector:"), sel);
        if (tgt && tgt != (id)x0) {
            Method fm = class_getInstanceMethod(object_getClass(tgt), sel);
            const char *te = fm ? method_getTypeEncoding(fm) : 0;
            if (te) {
                size_t tl = strlen(te);
                if (tl >= tcap) { tcap = tl + 1; types = (char *)__builtin_alloca(tcap); }
                memcpy(types, te, tl + 1);
            }
        }
    }

    if (!types[0] && !super) {
        id signature = ((id (*)(id, SEL, SEL))objc_msgSend)(
            (id)x0, sel_registerName("methodSignatureForSelector:"), sel);
        if (signature) {
            const char *ret_type = ((const char *(*)(id, SEL))objc_msgSend)(
                signature, sel_registerName("methodReturnType"));
            unsigned long count = ((unsigned long (*)(id, SEL))objc_msgSend)(
                signature, sel_registerName("numberOfArguments"));
            if (count > A2X_MAX_ARGS) die2("too many forwarded arguments", sel_getName(sel));
            if (!ret_type) die2("invalid forwarded return encoding", sel_getName(sel));

            size_t need = strlen(ret_type) + 1;
            for (unsigned long i = 0; i < count; ++i) {
                const char *arg_type = ((const char *(*)(id, SEL, unsigned long))objc_msgSend)(
                    signature, sel_registerName("getArgumentTypeAtIndex:"), i);
                if (!arg_type) die2("invalid forwarded argument encoding", sel_getName(sel));
                need += strlen(arg_type);
            }
            if (need > tcap) { tcap = need; types = (char *)__builtin_alloca(tcap); }
            strcpy(types, ret_type);
            size_t used = strlen(types);
            for (unsigned long i = 0; i < count; ++i) {
                const char *arg_type = ((const char *(*)(id, SEL, unsigned long))objc_msgSend)(
                    signature, sel_registerName("getArgumentTypeAtIndex:"), i);
                size_t al = strlen(arg_type);
                if (al >= tcap - used) die2("forwarded encoding changed while it was copied", sel_getName(sel));
                memcpy(types + used, arg_type, al + 1);
                used += al;
            }
        }
    }
    if (!types[0]) die2("no method / type encoding for selector", sel_getName(sel));

    const char *t = types; t = parse_type(t, &rt); while (*t >= '0' && *t <= '9') t++;
    while (*t) { if (na == A2X_MAX_ARGS) die2("too many arguments", sel_getName(sel)); aenc_l[na] = skipq(t); t = parse_type(t, &at_l[na]);
                 while (*t >= '0' && *t <= '9') t++; na++; }
    if (na < 2) die2("encoding has no self/_cmd", types);
    sig = types;
    if (m && !super) pl = a2x_plan_add(cls, sel, types);
    if (!pl) {
        if (ffi_prep_cif(&cif_l, FFI_DEFAULT_ABI, (unsigned)na, rt, at_l) != FFI_OK) die2("ffi_prep_cif refused", types);
        at = at_l; aenc = aenc_l; cif = &cif_l;
    }
    }
    if (pl) { rt = pl->rt; na = pl->na; at = pl->at; aenc = pl->aenc; cif = &pl->cif; sig = pl->types; }

    if (pl && pl->bigpat) {
        uint64_t self_ = RX(0), cmd = RX(1);
        if (pl->xform[0] == 2 && a2x_is_block(self_)) self_ = (uint64_t)__arm2x86_blk((void *)self_);
        void (*sfn)(void) = super ? (void (*)(void))objc_msgSendSuper2 : (void (*)(void))objc_msgSend;
        uint64_t r;
        switch (pl->bigpat) {
        case A2X_BIG_S24_S24: r = ((uint64_t (*)(uint64_t, uint64_t, a2x_s24, a2x_s24))sfn)
                                  (self_, cmd, *(const a2x_s24 *)RX(2), *(const a2x_s24 *)RX(3)); break;
        case A2X_BIG_S24: r = ((uint64_t (*)(uint64_t, uint64_t, a2x_s24))sfn)(self_, cmd, *(const a2x_s24 *)RX(2)); break;
        case A2X_BIG_S32: r = ((uint64_t (*)(uint64_t, uint64_t, a2x_s32))sfn)(self_, cmd, *(const a2x_s32 *)RX(2)); break;
        case A2X_BIG_S48: r = ((uint64_t (*)(uint64_t, uint64_t, a2x_s48))sfn)(self_, cmd, *(const a2x_s48 *)RX(2)); break;
        default: r = 0; die2("a struct plan with an impossible shape", sel_getName(sel));
        }
        if (rt->type == FFI_TYPE_VOID) return;
        uint64_t rv = 0;
        switch (rt->type) {
        case FFI_TYPE_SINT8:  rv = (uint64_t)(int64_t)(int8_t)r; break;   case FFI_TYPE_UINT8:  rv = (uint8_t)r; break;
        case FFI_TYPE_SINT16: rv = (uint64_t)(int64_t)(int16_t)r; break;  case FFI_TYPE_UINT16: rv = (uint16_t)r; break;
        case FFI_TYPE_SINT32: rv = (uint64_t)(int64_t)(int32_t)r; break;  case FFI_TYPE_UINT32: rv = (uint32_t)r; break;
        default: rv = r;
        }
        RX(0) = rv;
        return;
    }
    if (pl && pl->simple) {
        uint64_t a[8] = {0};
        int ngrn = 0; unsigned long nsaa = __arm_sp;
        for (int i = 0; i < na; i++) {
            size_t sz = pl->abytes[i];
            uint64_t v;
            if (ngrn < 8) v = RX(ngrn++);
            else {
                nsaa = (nsaa + sz - 1) & ~(unsigned long)(sz - 1);
                v = 0; memcpy(&v, (void *)nsaa, sz); nsaa += sz;
            }

            if (sz < 8) v &= (1ULL << (sz * 8)) - 1ULL;
            switch (pl->xform[i]) {
            case 1: v = (uint64_t)__arm2x86_blk((void *)v); break;
            case 2: if (a2x_is_block(v)) v = (uint64_t)__arm2x86_blk((void *)v); break;
            case 3: if (a2x_is_block(v)) v = (uint64_t)__arm2x86_blk((void *)v);
                    else v = __arm2x86_mapcls(v); break;
            case 4: v = __arm2x86_mapcls(v); break;
            default: break;
            }
            a[i] = v;
        }

        void (*sfn)(void) = super ? (void (*)(void))objc_msgSendSuper2 : (void (*)(void))objc_msgSend;
        uint64_t r;
        switch (na) {
        case 2: r = ((uint64_t (*)(uint64_t, uint64_t, ...))sfn)(a[0], a[1]); break;
        case 3: r = ((uint64_t (*)(uint64_t, uint64_t, uint64_t, ...))sfn)(a[0], a[1], a[2]); break;
        case 4: r = ((uint64_t (*)(uint64_t, uint64_t, uint64_t, uint64_t, ...))sfn)(a[0], a[1], a[2], a[3]); break;
        case 5: r = ((uint64_t (*)(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, ...))sfn)
                        (a[0], a[1], a[2], a[3], a[4]); break;
        case 6: r = ((uint64_t (*)(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, ...))sfn)
                        (a[0], a[1], a[2], a[3], a[4], a[5]); break;
        case 7: r = ((uint64_t (*)(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, ...))sfn)
                        (a[0], a[1], a[2], a[3], a[4], a[5], a[6]); break;
        case 8: r = ((uint64_t (*)(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t,
                                   uint64_t, ...))sfn)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7]); break;
        default: r = 0; die2("a simple plan with an impossible argument count", sel_getName(sel));
        }
        if (rt->type == FFI_TYPE_VOID) return;

        uint64_t rv = 0;
        switch (rt->type) {
        case FFI_TYPE_SINT8:  rv = (uint64_t)(int64_t)(int8_t)r; break;   case FFI_TYPE_UINT8:  rv = (uint8_t)r; break;
        case FFI_TYPE_SINT16: rv = (uint64_t)(int64_t)(int16_t)r; break;  case FFI_TYPE_UINT16: rv = (uint16_t)r; break;
        case FFI_TYPE_SINT32: rv = (uint64_t)(int64_t)(int32_t)r; break;  case FFI_TYPE_UINT32: rv = (uint32_t)r; break;
        default: rv = r;
        }
        RX(0) = rv;
        return;
    }

    size_t need = 0;
    for (int i = 0; i < na; i++) need += ((at[i]->size < 8 ? 8 : at[i]->size) + 15 + 32) & ~15UL;
    if (need > 65536) die2("arguments larger than 64 KiB in total", sig);
    unsigned char *arena = (unsigned char *)(((uintptr_t)__builtin_alloca(need + 15) + 15) & ~(uintptr_t)15);
    memset(arena, 0, need);
    unsigned char *store[A2X_MAX_ARGS]; void *av[A2X_MAX_ARGS];
    { size_t o = 0; for (int i = 0; i < na; i++) { store[i] = arena + o; o += ((at[i]->size < 8 ? 8 : at[i]->size) + 15 + 32) & ~15UL; } }
    int ngrn = 0, nsrn = 0; unsigned long nsaa = __arm_sp;
    for (int i = 0; i < na; i++) {
        ffi_type *ty = at[i]; size_t sz = ty->size, al = ty->alignment ? ty->alignment : 1;
        av[i] = store[i];
        int isd = -1, nh = (ty->type == FFI_TYPE_STRUCT) ? hfa4(ty, &isd) : 0;
        if (ty->type == FFI_TYPE_FLOAT || ty->type == FFI_TYPE_DOUBLE) {
            if (nsrn < 8) memcpy(store[i], RV(nsrn++), sz);
            else { nsaa = (nsaa + sz - 1) & ~(sz - 1); memcpy(store[i], (void *)nsaa, sz); nsaa += sz; }
        } else if (nh >= 1 && nh <= 4) {
            unsigned char *leaf[4]; size_t off = 0; int k = 0; hfa_leaves(ty, store[i], &off, leaf, &k);
            size_t ls = isd ? 8 : 4;
            if (nsrn + nh <= 8) for (int j = 0; j < nh; j++) memcpy(leaf[j], RV(nsrn++), ls);
            else { nsrn = 8; nsaa = (nsaa + al - 1) & ~(al - 1); memcpy(store[i], (void *)nsaa, sz); nsaa += (sz + 7) & ~7UL; }
        } else if (ty->type == FFI_TYPE_STRUCT && sz > 16) {
            void *src = (void *)(ngrn < 8 ? RX(ngrn++) : *(uint64_t *)(nsaa = (nsaa + 7) & ~7UL, nsaa += 8, nsaa - 8));
            memcpy(store[i], src, sz);
        } else if (ty->type == FFI_TYPE_STRUCT) {
            int w = (int)((sz + 7) / 8);
            if (ngrn + w <= 8) { memcpy(store[i], &RX(ngrn), sz); ngrn += w; }
            else { ngrn = 8; nsaa = (nsaa + al - 1) & ~(al - 1); memcpy(store[i], (void *)nsaa, sz); nsaa += (sz + 7) & ~7UL; }
        } else {
            uint64_t v;
            if (ngrn < 8) v = RX(ngrn++);
            else { nsaa = (nsaa + sz - 1) & ~(sz - 1); v = 0; memcpy(&v, (void *)nsaa, sz); nsaa += sz; }
            if (aenc[i][0] == '@' && aenc[i][1] == '?') v = (uint64_t)__arm2x86_blk((void *)v);
            else if (aenc[i][0] == '@' && a2x_is_block(v)) v = (uint64_t)__arm2x86_blk((void *)v);
            else if (i >= 2 && (aenc[i][0] == '@' || aenc[i][0] == '#')) v = __arm2x86_mapcls(v);

            if (!strncmp(aenc[i], "[1{__va_list_tag", 16) || !strncmp(aenc[i], "^{__va_list_tag", 15)) {
                struct { uint32_t gp, fp; void *ovf, *reg; } *xv = (void *)(store[i] + 16);
                xv->gp = 48; xv->fp = 304; xv->ovf = (void *)v; xv->reg = NULL; v = (uint64_t)xv;
            }
            memcpy(store[i], &v, sz);
        }
    }

    int stret = rt->type == FFI_TYPE_STRUCT && rt->size > 16;
    void (*fn)(void) = super ? (stret ? (void (*)(void))objc_msgSendSuper2_stret : (void (*)(void))objc_msgSendSuper2)
                             : (stret ? (void (*)(void))objc_msgSend_stret : (void (*)(void))objc_msgSend);

    size_t rsz = rt->size < 16 ? 16 : (rt->size + 15) & ~15UL;
    if (rsz > 65536) die2("return larger than 64 KiB", sig);
    unsigned char *ret = (unsigned char *)(((uintptr_t)__builtin_alloca(rsz + 15) + 15) & ~(uintptr_t)15);
    memset(ret, 0, rsz);
    a2x_sret_via_x8 = 0;
    uint64_t caller_x8 = RX(8);

    ffi_call(cif, fn, ret, av);

    if (rt->type == FFI_TYPE_VOID) return;
    int isd = -1, nh = (rt->type == FFI_TYPE_STRUCT) ? hfa4(rt, &isd) : 0;
    if (rt->type == FFI_TYPE_FLOAT || rt->type == FFI_TYPE_DOUBLE) { memset(RV(0), 0, 16); memcpy(RV(0), ret, rt->size); }
    else if (nh >= 1 && nh <= 4) {
        unsigned char *leaf[4]; size_t off = 0; int k = 0; hfa_leaves(rt, ret, &off, leaf, &k);
        for (int j = 0; j < nh; j++) { memset(RV(j), 0, 16); memcpy(RV(j), leaf[j], isd ? 8 : 4); }
    } else if (rt->type == FFI_TYPE_STRUCT && rt->size > 16) memcpy((void *)RX(8), ret, rt->size);
    else if (rt->type == FFI_TYPE_STRUCT && a2x_sret_via_x8) {

        if (!caller_x8 || (caller_x8 & 7)) {
            static int said; if (!said) { said = 1;
                fprintf(a2x_errf(), "objc_bridge: %s returns in memory but the caller's x8 is 0x%llx -- the "
                        "result is dropped. The caller did not supply an indirect-result buffer.\n",
                        sig, (unsigned long long)caller_x8); }
        } else memcpy((void *)caller_x8, ret, rt->size);
        RX(0) = caller_x8; RX(1) = 0;
    }
    else if (rt->type == FFI_TYPE_STRUCT) { RX(0) = 0; RX(1) = 0; memcpy(&RX(0), ret, rt->size); }
    else {
        uint64_t v = 0;
        switch (rt->type) {
        case FFI_TYPE_SINT8: v = (uint64_t)(int64_t)*(int8_t *)ret; break;   case FFI_TYPE_UINT8: v = *(uint8_t *)ret; break;
        case FFI_TYPE_SINT16: v = (uint64_t)(int64_t)*(int16_t *)ret; break; case FFI_TYPE_UINT16: v = *(uint16_t *)ret; break;
        case FFI_TYPE_SINT32: v = (uint64_t)(int64_t)*(int32_t *)ret; break; case FFI_TYPE_UINT32: v = *(uint32_t *)ret; break;
        default: memcpy(&v, ret, 8);
        }
        RX(0) = v;
    }
}

#undef RX
#undef RV
#define RX(i) (((uint64_t *)__arm2x86_rf)[i])
#define RV(j) (__arm2x86_rf + 80 + 16 * (j))
void __arm2x86_objc_msgSend(void) { msg_send(0); }
void __arm2x86_objc_msgSendSuper2(void) { msg_send(1); }

#include <dlfcn.h>
typedef struct { double x, y; } a2x_p2; typedef struct { double x, y, w, h; } a2x_r4;
typedef struct { float lo, hi, pref; } a2x_f3; typedef struct { long loc, len; } a2x_cfr;
#define A2X_RX(i) (((uint64_t *)__arm2x86_rf)[i])

extern __thread unsigned long __arm_xr[96];
#define A2X_XRV(j) (*(double *)((char *)__arm_xr + 256 + 16 * (j)))
#define A2X_VD(j) (*(double *)(__arm2x86_rf + 80 + 16 * (j)))
#define A2X_VF(j) (*(float *)(__arm2x86_rf + 80 + 16 * (j)))
static void *a2x_need(const char *s) { void *p = dlsym(RTLD_DEFAULT, s); if (!p) { fprintf(a2x_errf(), "[abi] %s not found\n", s); abort(); } return p; }

uint64_t __arm2x86_bool_os_feature_enabled_impl(const char *domain,const char *feature) {
    static _Bool (*native)(const char *,const char *);
    if (!native) native=(_Bool (*)(const char *,const char *))dlsym(RTLD_DEFAULT,"_os_feature_enabled_impl");
    if (!native) abort();
    return (uint64_t)native(domain,feature);
}

void __arm2x86_abi_CGSServerOperationState(void) {
    static uint8_t (*f)(uint32_t);
    if (!f) f = a2x_need("CGSServerOperationState");
    A2X_RX(0) = f((uint32_t)A2X_RX(0));
}
void __arm2x86_abi_CFStringGetBytes(void) {
    static long (*f)(const void *, a2x_cfr, uint32_t, unsigned char, unsigned char, unsigned char *, long, long *);
    if (!f) f = a2x_need("CFStringGetBytes");
    a2x_cfr r = { (long)A2X_RX(1), (long)A2X_RX(2) }; long *used = *(long **)__arm_sp;
    A2X_RX(0) = (uint64_t)f((const void *)A2X_RX(0), r, (uint32_t)A2X_RX(3), (unsigned char)A2X_RX(4), (unsigned char)A2X_RX(5),
                            (unsigned char *)A2X_RX(6), (long)A2X_RX(7), used);
}
void __arm2x86_abi_CGDisplayBounds(void) {
    static a2x_r4 (*f)(uint32_t); if (!f) f = a2x_need("CGDisplayBounds");
    a2x_r4 r = f((uint32_t)A2X_RX(0)); memset(__arm2x86_rf + 80, 0, 64);
    A2X_VD(0) = r.x; A2X_VD(1) = r.y; A2X_VD(2) = r.w; A2X_VD(3) = r.h;
    A2X_XRV(1) = r.y; A2X_XRV(2) = r.w; A2X_XRV(3) = r.h;

    if (getenv("ARM2X86_SHIM_VERBOSE"))
        fprintf(a2x_errf(), "[abi] CGDisplayBounds(0x%x) -> %g %g %g %g  x8=0x%llx caller=%p\n",
                (uint32_t)A2X_RX(0), r.x, r.y, r.w, r.h, (unsigned long long)A2X_RX(8), __builtin_return_address(0));
}

#define A2X_RECT_OF_PTR(name)                                                   \
void __arm2x86_abi_##name(void) {                                               \
    static a2x_r4 (*f)(void *, long); if (!f) f = a2x_need(#name);              \
    a2x_r4 r = f((void *)A2X_RX(0), (long)A2X_RX(1));                          \
    memset(__arm2x86_rf + 80, 0, 64);                                         \
    A2X_VD(0) = r.x; A2X_VD(1) = r.y; A2X_VD(2) = r.w; A2X_VD(3) = r.h;         \
    A2X_XRV(1) = r.y; A2X_XRV(2) = r.w; A2X_XRV(3) = r.h;                       \
}

#define A2X_OPT1(nm)                                                                   \
    void __arm2x86_abi_##nm(void) {                                                    \
        static unsigned long (*f)(unsigned long); if (!f) f = a2x_need(#nm);           \
        A2X_RX(0) = (uint64_t)f(__arm2x86_mapcls(A2X_RX(0)));                          \
    }
A2X_OPT1(objc_opt_self)
A2X_OPT1(objc_opt_class)
A2X_OPT1(objc_opt_new)

A2X_OPT1(objc_alloc)
A2X_OPT1(objc_alloc_init)
A2X_OPT1(objc_allocWithZone)
void __arm2x86_abi_objc_opt_isKindOfClass(void) {
    static unsigned long (*f)(unsigned long, unsigned long); if (!f) f = a2x_need("objc_opt_isKindOfClass");
    A2X_RX(0) = (uint64_t)f(__arm2x86_mapcls(A2X_RX(0)), __arm2x86_mapcls(A2X_RX(1)));
}
void __arm2x86_abi_objc_opt_respondsToSelector(void) {
    static unsigned long (*f)(unsigned long, unsigned long); if (!f) f = a2x_need("objc_opt_respondsToSelector");
    A2X_RX(0) = (uint64_t)f(__arm2x86_mapcls(A2X_RX(0)), A2X_RX(1));
}
typedef struct { uint64_t lo, hi; } a2x_b16;
void __arm2x86_abi_CFUUIDGetUUIDBytes(void) {
    static a2x_b16 (*f)(const void *); if (!f) f = a2x_need("CFUUIDGetUUIDBytes");
    a2x_b16 r = f((const void *)A2X_RX(0));
    A2X_RX(0) = r.lo; A2X_RX(1) = r.hi;
}
void __arm2x86_abi_CFUUIDCreateFromUUIDBytes(void) {
    static void *(*f)(const void *, a2x_b16); if (!f) f = a2x_need("CFUUIDCreateFromUUIDBytes");
    a2x_b16 b = { A2X_RX(1), A2X_RX(2) };
    A2X_RX(0) = (uint64_t)f((const void *)A2X_RX(0), b);
}
A2X_RECT_OF_PTR(SLSManagedDisplayIteratorGetBounds)
A2X_RECT_OF_PTR(SLSWindowIteratorGetBounds)
A2X_RECT_OF_PTR(SLSWindowIteratorGetScreenRect)
A2X_RECT_OF_PTR(SLSWindowIteratorGetFrameBounds)
A2X_RECT_OF_PTR(SLSWindowIteratorGetLastNonEmptyFrameBounds)

#define A2X_RECT(j) ((a2x_r4){ A2X_VD(j), A2X_VD((j) + 1), A2X_VD((j) + 2), A2X_VD((j) + 3) })
#define A2X_PUT_RECT(r) do { memset(__arm2x86_rf + 80, 0, 64);                                  \
    A2X_VD(0) = (r).x; A2X_VD(1) = (r).y; A2X_VD(2) = (r).w; A2X_VD(3) = (r).h;                 \
    A2X_XRV(1) = (r).y; A2X_XRV(2) = (r).w; A2X_XRV(3) = (r).h; } while (0)

#define A2X_D_OF_RECT(name)                                                                     \
void __arm2x86_abi_##name(void) {                                                               \
    static double (*f)(a2x_r4); if (!f) f = a2x_need(#name);                                    \
    double d = f(A2X_RECT(0)); A2X_VD(0) = d;                                                   \
}
A2X_D_OF_RECT(CGRectGetWidth)  A2X_D_OF_RECT(CGRectGetHeight)
A2X_D_OF_RECT(CGRectGetMinX)   A2X_D_OF_RECT(CGRectGetMinY)
A2X_D_OF_RECT(CGRectGetMaxX)   A2X_D_OF_RECT(CGRectGetMaxY)
A2X_D_OF_RECT(CGRectGetMidX)   A2X_D_OF_RECT(CGRectGetMidY)

#define A2X_B_OF_RECT(name)                                                                     \
void __arm2x86_abi_##name(void) {                                                               \
    static int (*f)(a2x_r4); if (!f) f = a2x_need(#name);                                       \
    A2X_RX(0) = (uint64_t)(unsigned char)!!f(A2X_RECT(0));                                      \
}
A2X_B_OF_RECT(CGRectIsEmpty)  A2X_B_OF_RECT(CGRectIsNull)  A2X_B_OF_RECT(CGRectIsInfinite)

#define A2X_B_OF_2RECT(name)                                                                    \
void __arm2x86_abi_##name(void) {                                                               \
    static int (*f)(a2x_r4, a2x_r4); if (!f) f = a2x_need(#name);                               \
    A2X_RX(0) = (uint64_t)(unsigned char)!!f(A2X_RECT(0), A2X_RECT(4));                         \
}
A2X_B_OF_2RECT(CGRectContainsRect)  A2X_B_OF_2RECT(CGRectIntersectsRect)

#define A2X_R_OF_2RECT(name)                                                                    \
void __arm2x86_abi_##name(void) {                                                               \
    static a2x_r4 (*f)(a2x_r4, a2x_r4); if (!f) f = a2x_need(#name);                            \
    a2x_r4 r = f(A2X_RECT(0), A2X_RECT(4)); A2X_PUT_RECT(r);                                    \
}
A2X_R_OF_2RECT(CGRectIntersection)  A2X_R_OF_2RECT(CGRectUnion)

#define A2X_R_OF_RECT_DD(name)                                                                  \
void __arm2x86_abi_##name(void) {                                                               \
    static a2x_r4 (*f)(a2x_r4, double, double); if (!f) f = a2x_need(#name);                    \
    a2x_r4 q = A2X_RECT(0); double a = A2X_VD(4), b = A2X_VD(5);                                \
    a2x_r4 r = f(q, a, b); A2X_PUT_RECT(r);                                                     \
}
A2X_R_OF_RECT_DD(CGRectInset)  A2X_R_OF_RECT_DD(CGRectOffset)

void __arm2x86_abi_CGRectIntegral(void) {
    static a2x_r4 (*f)(a2x_r4); if (!f) f = a2x_need("CGRectIntegral");
    a2x_r4 r = f(A2X_RECT(0)); A2X_PUT_RECT(r);
}
void __arm2x86_abi_CGRectContainsPoint(void) {
    static int (*f)(a2x_r4, a2x_p2); if (!f) f = a2x_need("CGRectContainsPoint");
    a2x_p2 p = { A2X_VD(4), A2X_VD(5) };
    A2X_RX(0) = (uint64_t)(unsigned char)!!f(A2X_RECT(0), p);
}

#define A2X_CTX_RECT(name)                                                                      \
void __arm2x86_abi_##name(void) {                                                               \
    static void (*f)(void *, a2x_r4); if (!f) f = a2x_need(#name);                              \
    f((void *)A2X_RX(0), A2X_RECT(0));                                                          \
}
A2X_CTX_RECT(CGContextFillRect)  A2X_CTX_RECT(CGContextClearRect)  A2X_CTX_RECT(CGContextClipToRect)

void __arm2x86_abi_CGContextDrawImage(void) {
    static void (*f)(void *, a2x_r4, void *); if (!f) f = a2x_need("CGContextDrawImage");
    f((void *)A2X_RX(0), A2X_RECT(0), (void *)A2X_RX(1));
}
void __arm2x86_abi_CGEventGetLocation(void) {
    static a2x_p2 (*f)(void *); if (!f) f = a2x_need("CGEventGetLocation");
    a2x_p2 p = f((void *)A2X_RX(0)); memset(__arm2x86_rf + 80, 0, 32);
    A2X_VD(0) = p.x; A2X_VD(1) = p.y; A2X_XRV(1) = p.y;
}
void __arm2x86_abi_CGEventSetLocation(void) {
    static void (*f)(void *, a2x_p2); if (!f) f = a2x_need("CGEventSetLocation");
    a2x_p2 p = { A2X_VD(0), A2X_VD(1) };
    f((void *)A2X_RX(0), p);
}
void __arm2x86_abi_CGGetDisplaysWithRect(void) {
    static int (*f)(a2x_r4, uint32_t, uint32_t *, uint32_t *); if (!f) f = a2x_need("CGGetDisplaysWithRect");
    A2X_RX(0) = (uint64_t)(uint32_t)f(A2X_RECT(0), (uint32_t)A2X_RX(0), (uint32_t *)A2X_RX(1), (uint32_t *)A2X_RX(2));
}
void __arm2x86_abi_CGGetDisplaysWithPoint(void) {
    static int (*f)(a2x_p2, uint32_t, uint32_t *, uint32_t *); if (!f) f = a2x_need("CGGetDisplaysWithPoint");
    a2x_p2 p = { A2X_VD(0), A2X_VD(1) };
    A2X_RX(0) = (uint64_t)(uint32_t)f(p, (uint32_t)A2X_RX(0), (uint32_t *)A2X_RX(1), (uint32_t *)A2X_RX(2));
}

#define A2X_XRX1(v) (__arm_xr[1] = (unsigned long)(v))

extern unsigned long __arm2x86_cb(unsigned long fn);
void __arm2x86_abi_swift_once(void) {
    static void (*f)(long *, void (*)(void *), void *); if (!f) f = a2x_need("swift_once");
    f((long *)A2X_RX(0), (void (*)(void *))__arm2x86_cb(A2X_RX(1)), (void *)A2X_RX(2));
}
#include "abi_structs_gen.c"

// Foundation's NSMapEnumerator has three pointer-sized fields. ARM64
// callers pass the destination for this indirect result in x8.
struct a2x_map_enumerator {
    unsigned long primary_index;
    unsigned long secondary_index;
    void *bucket;
};

// Foundation's NSHashEnumerator uses the same indirect-result ABI layout.
// ARM64 returns this 24-byte value through the caller-provided x8 pointer.
struct a2x_hash_enumerator {
    unsigned long primary_index;
    unsigned long secondary_index;
    void *bucket;
};

void __arm2x86_abi_gen_NSEnumerateHashTable(void) {
    struct a2x_hash_enumerator (*enumerate)(void *) = a2x_need("NSEnumerateHashTable");
    struct a2x_hash_enumerator result = enumerate((void *)A2X_RX(0));
    memcpy((void *)A2X_RX(8), &result, sizeof result);
}

void __arm2x86_abi_gen_NSEnumerateMapTable(void) {
    struct a2x_map_enumerator (*enumerate)(void *) = a2x_need("NSEnumerateMapTable");
    struct a2x_map_enumerator result = enumerate((void *)A2X_RX(0));
    memcpy((void *)A2X_RX(8), &result, sizeof result);
}

void __arm2x86_abi_NSPointInRect(void) {
    static signed char (*f)(a2x_p2, a2x_r4); if (!f) f = a2x_need("NSPointInRect");
    a2x_p2 p = { A2X_VD(0), A2X_VD(1) }; a2x_r4 r = { A2X_VD(2), A2X_VD(3), A2X_VD(4), A2X_VD(5) };
    A2X_RX(0) = (uint64_t)(unsigned char)f(p, r);
}
void __arm2x86_abi_CAFrameRateRangeMake(void) {
    static a2x_f3 (*f)(float, float, float); if (!f) f = a2x_need("CAFrameRateRangeMake");
    a2x_f3 r = f(A2X_VF(0), A2X_VF(1), A2X_VF(2)); memset(__arm2x86_rf + 80, 0, 48);
    A2X_VF(0) = r.lo; A2X_VF(1) = r.hi; A2X_VF(2) = r.pref;
}

#include <stdint.h>
void __arm2x86_abi_SSLGetSupportedCiphers(void) {
    static int (*f)(void *, uint32_t *, size_t *); if (!f) f = a2x_need("SSLGetSupportedCiphers");
    uint16_t *out = (uint16_t *)A2X_RX(1); size_t *num = (size_t *)A2X_RX(2), cap = num ? *num : 0;
    uint32_t *wide = calloc(cap ? cap : 1, sizeof *wide);
    int st = f((void *)A2X_RX(0), out ? wide : 0, num);
    if (out && num) for (size_t i = 0; i < *num && i < cap; i++) out[i] = (uint16_t)wide[i];
    free(wide); A2X_RX(0) = (uint64_t)(int64_t)st;
}
void __arm2x86_abi_SSLSetEnabledCiphers(void) {
    static int (*f)(void *, const uint32_t *, size_t); if (!f) f = a2x_need("SSLSetEnabledCiphers");
    const uint16_t *in = (const uint16_t *)A2X_RX(1); size_t n = (size_t)A2X_RX(2);
    uint32_t *wide = calloc(n ? n : 1, sizeof *wide);
    for (size_t i = 0; in && i < n; i++) wide[i] = in[i];
    int st = f((void *)A2X_RX(0), in ? wide : 0, n); free(wide); A2X_RX(0) = (uint64_t)(int64_t)st;
}
void __arm2x86_abi_SSLGetNegotiatedCipher(void) {
    static int (*f)(void *, uint32_t *); if (!f) f = a2x_need("SSLGetNegotiatedCipher");
    uint16_t *out = (uint16_t *)A2X_RX(1); uint32_t w = 0;
    int st = f((void *)A2X_RX(0), out ? &w : 0); if (out) *out = (uint16_t)w; A2X_RX(0) = (uint64_t)(int64_t)st;
}

#include <curl/curl.h>
void __arm2x86_abi_curl_easy_setopt(void) {
    static CURLcode (*f)(CURL *, CURLoption, ...); if (!f) f = a2x_need("curl_easy_setopt");
    long opt = (long)(int32_t)A2X_RX(1); unsigned long v = *(unsigned long *)__arm_sp;
    if (opt >= CURLOPTTYPE_FUNCTIONPOINT && opt < CURLOPTTYPE_OFF_T) v = __arm2x86_cb(v);
    A2X_RX(0) = (uint64_t)(uint32_t)f((CURL *)A2X_RX(0), (CURLoption)opt, v);
}
void __arm2x86_abi_curl_easy_getinfo(void) {
    static CURLcode (*f)(CURL *, CURLINFO, ...); if (!f) f = a2x_need("curl_easy_getinfo");
    A2X_RX(0) = (uint64_t)(uint32_t)f((CURL *)A2X_RX(0), (CURLINFO)(int32_t)A2X_RX(1), *(void **)__arm_sp);
}

void __arm2x86_abi_availability_version_check(void) {
    static _Bool (*f)(uint32_t, const void *); if (!f) f = a2x_need("_availability_version_check");
    A2X_RX(0) = f((uint32_t)A2X_RX(0), (const void *)A2X_RX(1)) ? 1 : 0;
}

typedef struct { int64_t value; int32_t timescale; uint32_t flags; int64_t epoch; } a2x_cmtime;
typedef struct { double a, b, c, d, tx, ty; } a2x_xform;
void __arm2x86_abi_CMTimeGetSeconds(void) {
    static double (*f)(a2x_cmtime); if (!f) f = a2x_need("CMTimeGetSeconds");
    double r = f(*(a2x_cmtime *)A2X_RX(0)); memset(__arm2x86_rf + 80, 0, 16); A2X_VD(0) = r;
}
void __arm2x86_abi_CMTimeAdd(void) {
    static a2x_cmtime (*f)(a2x_cmtime, a2x_cmtime); if (!f) f = a2x_need("CMTimeAdd");
    *(a2x_cmtime *)A2X_RX(8) = f(*(a2x_cmtime *)A2X_RX(0), *(a2x_cmtime *)A2X_RX(1));
}
void __arm2x86_abi_CGAffineTransformEqualToTransform(void) {
    static _Bool (*f)(a2x_xform, a2x_xform); if (!f) f = a2x_need("CGAffineTransformEqualToTransform");
    A2X_RX(0) = f(*(a2x_xform *)A2X_RX(0), *(a2x_xform *)A2X_RX(1)) ? 1 : 0;
}
void __arm2x86_abi_CGRectEqualToRect(void) {
    static _Bool (*f)(a2x_r4, a2x_r4); if (!f) f = a2x_need("CGRectEqualToRect");
    a2x_r4 a = { A2X_VD(0), A2X_VD(1), A2X_VD(2), A2X_VD(3) }, b = { A2X_VD(4), A2X_VD(5), A2X_VD(6), A2X_VD(7) };
    A2X_RX(0) = f(a, b) ? 1 : 0;
}
extern void __arm2x86_call_rf(unsigned long imp);
void __arm2x86_ensure_stack(void);
struct imp_ctx { unsigned long imp; ffi_cif cif; ffi_type *at[A2X_MAX_ARGS]; const char *aenc[A2X_MAX_ARGS]; int na; ffi_type *rt; char *types; };

static void imp_handler(ffi_cif *cif, void *ret, void **args, void *ud) {
    struct imp_ctx *c = ud; (void)cif;
    __arm2x86_ensure_stack();
    unsigned char saved[208] __attribute__((aligned(16))); memcpy(saved, __arm2x86_rf, sizeof saved);
    memset(__arm2x86_rf, 0, sizeof saved);
    unsigned long sp0 = __arm_sp;

    int ngrn = 0, nsrn = 0; unsigned char stk[512] __attribute__((aligned(16))); size_t ns = 0;
    for (int i = 0; i < c->na; i++) {
        ffi_type *ty = c->at[i]; size_t sz = ty->size, al = ty->alignment ? ty->alignment : 1;
        int isd = -1, nh = (ty->type == FFI_TYPE_STRUCT) ? hfa4(ty, &isd) : 0;
        if (ty->type == FFI_TYPE_FLOAT || ty->type == FFI_TYPE_DOUBLE) {
            if (nsrn < 8) memcpy(RV(nsrn++), args[i], sz);
            else { ns = (ns + sz - 1) & ~(sz - 1); memcpy(stk + ns, args[i], sz); ns += sz; }
        } else if (nh >= 1 && nh <= 4) {
            unsigned char *leaf[4]; size_t off = 0; int k = 0; hfa_leaves(ty, args[i], &off, leaf, &k);
            if (nsrn + nh <= 8) for (int j = 0; j < nh; j++) memcpy(RV(nsrn++), leaf[j], isd ? 8 : 4);
            else { nsrn = 8; ns = (ns + al - 1) & ~(al - 1); memcpy(stk + ns, args[i], sz); ns += (sz + 7) & ~7UL; }
        } else if (ty->type == FFI_TYPE_STRUCT && sz > 16) {
            void *cp = malloc(sz); memcpy(cp, args[i], sz);
            uint64_t v = (uint64_t)cp;
            if (ngrn < 8) RX(ngrn++) = v; else { ns = (ns + 7) & ~7UL; memcpy(stk + ns, &v, 8); ns += 8; }
        } else if (ty->type == FFI_TYPE_STRUCT) {
            int w = (int)((sz + 7) / 8);
            if (ngrn + w <= 8) { memcpy(&RX(ngrn), args[i], sz); ngrn += w; }
            else { ngrn = 8; ns = (ns + al - 1) & ~(al - 1); memcpy(stk + ns, args[i], sz); ns += (sz + 7) & ~7UL; }
        } else {
            uint64_t v = 0;
            switch (ty->type) {
            case FFI_TYPE_SINT8: v = (uint64_t)(int64_t)*(int8_t *)args[i]; break;  case FFI_TYPE_UINT8: v = *(uint8_t *)args[i]; break;
            case FFI_TYPE_SINT16: v = (uint64_t)(int64_t)*(int16_t *)args[i]; break; case FFI_TYPE_UINT16: v = *(uint16_t *)args[i]; break;
            case FFI_TYPE_SINT32: v = (uint64_t)(int64_t)*(int32_t *)args[i]; break; case FFI_TYPE_UINT32: v = *(uint32_t *)args[i]; break;
            default: memcpy(&v, args[i], 8);
            }
            if (ngrn < 8) RX(ngrn++) = v; else { ns = (ns + sz - 1) & ~(sz - 1); memcpy(stk + ns, &v, sz); ns += sz; }
        }
        if (ns > sizeof stk - 64) die2("more than 448 bytes of stack arguments", c->types);
    }
    if (ns) { unsigned long sp = (sp0 - ns) & ~15UL; memcpy((void *)sp, stk, ns); __arm_sp = sp; }

    int sret = 0;
    static const unsigned char A2X_SRET_POISON[16] = {
        0xA5, 0xC3, 0x5E, 0x11, 0xD0, 0x6B, 0x47, 0x92, 0xA5, 0xC3, 0x5E, 0x11, 0xD0, 0x6B, 0x47, 0x92 };
    unsigned char sbuf[16] __attribute__((aligned(16)));
    if (c->rt->type == FFI_TYPE_STRUCT) { int isd_ = -1, nh_ = hfa4(c->rt, &isd_);
        if (!(nh_ >= 1 && nh_ <= 4)) {
            if (c->rt->size > 16) { RX(8) = (uint64_t)ret; sret = 1; }
            else { memcpy(sbuf, A2X_SRET_POISON, sizeof sbuf); RX(8) = (uint64_t)sbuf; sret = 2; }
        } }
    __arm2x86_call_rf(c->imp);
    __arm_sp = sp0;
    ffi_type *rt = c->rt;
    if (rt->type != FFI_TYPE_VOID) {
        if (rt->type == FFI_TYPE_FLOAT || rt->type == FFI_TYPE_DOUBLE) memcpy(ret, RV(0), rt->size);
        else if (rt->type == FFI_TYPE_STRUCT) {
            int isd = -1, nh = hfa4(rt, &isd);
            if (nh >= 1 && nh <= 4) {
                unsigned char *leaf[4]; size_t off = 0; int k = 0; hfa_leaves(rt, ret, &off, leaf, &k);
                for (int j = 0; j < nh; j++) memcpy(leaf[j], RV(j), isd ? 8 : 4);
            } else if (sret == 1) {

                a2x_sret_via_x8 = 1;
            } else if (sret == 2 && (memcmp(sbuf, A2X_SRET_POISON, rt->size) != 0 || RX(0) == (uint64_t)sbuf)) {
                memcpy(ret, sbuf, rt->size);
                a2x_sret_via_x8 = 1;
            } else {
                a2x_sret_via_x8 = 0;
                memcpy(ret, &RX(0), rt->size > 8 ? 8 : rt->size);
                if (rt->size > 8) memcpy((unsigned char *)ret + 8, &RX(1), rt->size - 8);
            }
        } else { ffi_arg v = (ffi_arg)RX(0); memcpy(ret, &v, sizeof v); }
    }
    memcpy(__arm2x86_rf, saved, sizeof saved);
}

struct atx { unsigned long fn, obj; };
extern int __cxa_atexit(void (*)(void *), void *, void *);
static void atx_run(void *p) {
    struct atx *r = p;
    __arm2x86_ensure_stack();
    unsigned char saved[208] __attribute__((aligned(16))); memcpy(saved, __arm2x86_rf, sizeof saved);
    memset(__arm2x86_rf, 0, sizeof saved); RX(0) = r->obj;
    __arm2x86_call_rf(r->fn);
    memcpy(__arm2x86_rf, saved, sizeof saved);
    free(r);
}
int __arm2x86_cxa_atexit(unsigned long fn, unsigned long obj, unsigned long dso) {
    if (!in_text(fn)) return __cxa_atexit((void (*)(void *))fn, (void *)obj, (void *)dso);
    struct atx *r = malloc(sizeof *r);
    if (!r) { fprintf(a2x_errf(), "FATAL: [xlat] __cxa_atexit record: out of memory\n"); abort(); }
    r->fn = fn; r->obj = obj;
    return __cxa_atexit(atx_run, r, (void *)dso);
}

#include <errno.h>

#define A2X_ARENAS 64
static struct { char *base; size_t used; } gArena[A2X_ARENAS];
static int gNArena;
static ffi_closure *a2x_closure_alloc(void **code) {
    static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
    static char *arena; static size_t used, cap;
    const size_t sz = (sizeof(ffi_closure) + 15) & ~(size_t)15;
    pthread_mutex_lock(&mu);
    if (!arena || used + sz > cap) {
        size_t n = 1 << 20;
        void *m = mmap(NULL, n, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANON | MAP_JIT, -1, 0);
        if (m == MAP_FAILED) {
            int e = errno; pthread_mutex_unlock(&mu);
            ffi_closure *f = ffi_closure_alloc(sizeof(ffi_closure), code);
            if (!f) fprintf(a2x_errf(), "objc_bridge: MAP_JIT closure arena refused (errno %d) and libffi's allocator too\n", e);
            return f;
        }
        arena = m; used = 0; cap = n;
        if (gNArena < A2X_ARENAS) { gArena[gNArena].base = arena; gNArena++; }
        else fprintf(a2x_errf(), "objc_bridge: more than %d closure arenas — an IMP called from translated "
                                 "code will not be recognised\n", A2X_ARENAS);
    }
    ffi_closure *c = (ffi_closure *)(arena + used); used += sz;

    if (gNArena && gArena[gNArena - 1].base == arena) gArena[gNArena - 1].used = used;
    pthread_mutex_unlock(&mu);
    *code = c;
    return c;
}

unsigned long __arm2x86_objc_imp_target(unsigned long t) {
    if (!t || (t & 15)) return 0;
    for (int i = 0; i < gNArena; i++) {
        char *b = gArena[i].base;
        if (!b || t < (unsigned long)b || t >= (unsigned long)b + gArena[i].used) continue;
        ffi_closure *cl = (ffi_closure *)t;
        if (cl->fun != imp_handler) return 0;
        struct imp_ctx *c = cl->user_data;
        return c ? c->imp : 0;
    }
    return 0;
}

static IMP make_imp(unsigned long armimp, const char *types, const char *selname) {
    struct imp_ctx *c = calloc(1, sizeof *c); c->imp = armimp;

    c->types = strdup(types);
    const char *t = parse_type(c->types, &c->rt); while (*t >= '0' && *t <= '9') t++;
    while (*t) { if (c->na == A2X_MAX_ARGS) die2("too many arguments", selname); c->aenc[c->na] = skipq(t); t = parse_type(t, &c->at[c->na]);
                 while (*t >= '0' && *t <= '9') t++; c->na++; }

    if (ffi_prep_cif(&c->cif, FFI_DEFAULT_ABI, (unsigned)c->na, c->rt, c->at) != FFI_OK) die2("ffi_prep_cif (closure)", selname);
    void *code = NULL; ffi_closure *cl = a2x_closure_alloc(&code);
    if (!cl || ffi_prep_closure_loc(cl, &c->cif, imp_handler, c, code) != FFI_OK) die2("ffi closure", selname);
    return (IMP)code;
}

static int a2x_is_cxx_structor(const char *sel, int *is_ctor) {
    if (!sel || sel[0] != '.') return 0;
    if (!strcmp(sel, ".cxx_construct")) { *is_ctor = 1; return 1; }
    if (!strcmp(sel, ".cxx_destruct"))  { *is_ctor = 0; return 1; }
    return 0;
}

struct a2x_ctor_ent { Class c; IMP f; char warned; };
static struct a2x_ctor_ent *gCtor; static unsigned long gCtorCap, gCtorN;
static unsigned long ctor_slot(Class c, unsigned long cap) { return ((unsigned long)(void *)c >> 4) & (cap - 1); }
static void ctor_put(Class c, IMP f) {
    if (!c || !f) return;
    if (gCtorN * 2 + 2 > gCtorCap) {
        unsigned long ncap = gCtorCap ? gCtorCap * 2 : 1024;
        void *n = calloc(ncap, sizeof *gCtor);
        if (!n) { fprintf(a2x_errf(), "FATAL: objc_bridge: out of memory for the C++ constructor table\n"); abort(); }
        struct a2x_ctor_ent *old = gCtor; unsigned long ocap = gCtorCap;
        gCtor = n; gCtorCap = ncap;
        for (unsigned long i = 0; i < ocap; i++) if (old[i].c) {
            unsigned long s = ctor_slot(old[i].c, ncap);
            while (gCtor[s].c) s = (s + 1) & (ncap - 1);
            gCtor[s] = old[i];
        }
        free(old);
    }
    unsigned long s = ctor_slot(c, gCtorCap);
    while (gCtor[s].c && gCtor[s].c != c) s = (s + 1) & (gCtorCap - 1);
    if (!gCtor[s].c) gCtorN++;
    gCtor[s].c = c; gCtor[s].f = f;
}
static struct a2x_ctor_ent *ctor_ent(Class c) {
    if (!gCtorCap || !c) return 0;
    unsigned long s = ctor_slot(c, gCtorCap);
    while (gCtor[s].c) { if (gCtor[s].c == c) return &gCtor[s]; s = (s + 1) & (gCtorCap - 1); }
    return 0;
}
static IMP ctor_get(Class c) { struct a2x_ctor_ent *e = ctor_ent(c); return e ? e->f : 0; }

static void a2x_cxx_construct_chain(id obj, Class c) {
    if (!c) return;
    a2x_cxx_construct_chain(obj, class_getSuperclass(c));
    IMP f = ctor_get(c);
    if (f) ((id (*)(id, SEL))f)(obj, sel_registerName(".cxx_construct"));
}

static id a2x_alloc_with_zone(Class self_, SEL _cmd, void *zone) {
    IMP sup = 0;
    for (Class k = class_getSuperclass(self_); k; k = class_getSuperclass(k)) {
        IMP f = class_getMethodImplementation(object_getClass((id)k), _cmd);
        if (f && f != (IMP)a2x_alloc_with_zone) { sup = f; break; }
    }
    id o = sup ? ((id (*)(Class, SEL, void *))sup)(self_, _cmd, zone) : class_createInstance(self_, 0);
    if (!o) return o;
    Class got = object_getClass(o);
    int mine = 0;
    for (Class k = got; k; k = class_getSuperclass(k)) if (k == self_) { mine = 1; break; }
    if (mine) a2x_cxx_construct_chain(o, self_);
    else {
        struct a2x_ctor_ent *e = ctor_ent(self_);
        if (e && !e->warned) { e->warned = 1;
            fprintf(a2x_errf(), "objc_bridge: +allocWithZone: for %s returned a %s, so %s's C++ ivars are left "
                    "unconstructed (a class cluster placeholder)\n",
                    class_getName(self_), class_getName(got), class_getName(self_)); }
    }
    return o;
}

static void add_methods(Class cls, unsigned long ml, int replace, IMP *cxx_ctor_out) {
    if (!ml) return;
    uint32_t ef = *(uint32_t *)ml, n = *(uint32_t *)(ml + 4), es = ef & 0xFFFC;
    for (uint32_t i = 0; i < n; i++) {
        unsigned long e = ml + 8 + (unsigned long)i * es; SEL sel; const char *types; unsigned long imp;
        if (ef & 0x80000000u) {
            int32_t no = *(int32_t *)e, to = *(int32_t *)(e + 4), io = *(int32_t *)(e + 8);
            sel = *(SEL *)(e + no); types = (const char *)(e + 4 + to); imp = e + 8 + io;
        } else {
            sel = sel_registerName(*(const char **)e); types = *(const char **)(e + 8); imp = *(unsigned long *)(e + 16);
        }
        const char *sn = sel_getName(sel);
        a2x_diag_class = class_getName(cls); a2x_diag_selector = sn; a2x_diag_encoding = types;
        int is_ctor = 0;
        IMP ni = make_imp(imp, types, sn);
        a2x_diag_class = a2x_diag_selector = a2x_diag_encoding = NULL;
        if (a2x_is_cxx_structor(sn, &is_ctor)) {

            if (is_ctor && cxx_ctor_out) *cxx_ctor_out = ni;
            continue;
        }
        if (replace) class_replaceMethod(cls, sel, ni, types); else class_addMethod(cls, sel, ni, types);
    }
}

struct armcls { unsigned long a; Class n; int pending; unsigned long bits0; };
static struct armcls *gCls; static unsigned long gNCls;
struct a2x_pending_objc_image {
    unsigned long categories, category_count;
    unsigned long classrefs, classref_count;
    unsigned long superrefs, superref_count;
};
static struct a2x_pending_objc_image *gObjcImages;
static unsigned long gNObjcImages, gCObjcImages;

static void a2x_realize_now(struct armcls *e) {
    static Class (*rfs)(Class, void *); static int looked;
    static int busy;
    if (!e->pending || busy) return;
    if (!looked) { looked = 1; rfs = (Class (*)(Class, void *))dlsym(RTLD_DEFAULT, "_objc_realizeClassFromSwift"); }
    if (!rfs) { e->pending = 0; return; }
    e->pending = 0; busy = 1;
    rfs(e->n, 0);
    busy = 0;
}

static const char *a2x_cls_name_unrealized(unsigned long c) {
    unsigned long ro = *(unsigned long *)(c + 0x20) & 0x00007FFFFFFFFFF8UL;
    return ro ? *(const char **)(ro + 24) : 0;
}
static BOOL (*a2x_old_getclass_hook)(const char *, Class *);
static BOOL a2x_getclass_hook(const char *name, Class *out) {
    if (name) for (unsigned long i = 0; i < gNCls; i++)
        if (gCls[i].pending && gCls[i].bits0) {
            const char *n = a2x_cls_name_unrealized(gCls[i].a);
            if (n && !strcmp(n, name)) {
                a2x_realize_now(&gCls[i]);
                *out = gCls[i].n;
                fprintf(a2x_errf(), "objc_bridge: native lookup of Swift class %s -> realized on demand (%p)\n", name, (void *)*out);
                return YES;
            }
        }
    return a2x_old_getclass_hook ? a2x_old_getclass_hook(name, out) : NO;
}
static void a2x_install_getclass_hook(void) {
    static int done; if (done) return; done = 1;
    void (*set)(BOOL (*)(const char *, Class *), BOOL (**)(const char *, Class *)) =
        (void (*)(BOOL (*)(const char *, Class *), BOOL (**)(const char *, Class *)))dlsym(RTLD_DEFAULT, "objc_setHook_getClass");
    if (!set) { fprintf(a2x_errf(), "objc_bridge: objc_setHook_getClass is absent — a Swift class is invisible to a native "
                        "lookup by name until it is first used by translated code\n"); return; }
    set(a2x_getclass_hook, &a2x_old_getclass_hook);
}
static Class mapcls(unsigned long a) {
    for (unsigned long i = 0; i < gNCls; i++)
        if (gCls[i].a == a) { if (gCls[i].pending) a2x_realize_now(&gCls[i]); return gCls[i].n; }
    return (Class)a;
}
static int is_arm(unsigned long a) { return a >= __arm_text_base && a < __arm_text_base + (1UL << 32); }
unsigned long __arm2x86_mapcls(unsigned long a) { if (!is_arm(a)) return a; return (unsigned long)mapcls(a); }
static unsigned long a2x_twin_guest_addr(Class c) {
    for (unsigned long i = 0; i < gNCls; i++) if (gCls[i].n == c) return gCls[i].a;
    return 0;
}

static int a2x_guest_swift_class(unsigned long c) {
    if (!c || (c & 7)) return 0;
    for (unsigned long i = 0; i < gNCls; i++)
        if ((unsigned long)gCls[i].n == c)
            return (*(unsigned long *)(gCls[i].a + 0x20) & 3) != 0;
    return 0;
}
void __arm2x86_abi_swift_getObjCClassMetadata(void) {
    unsigned long c = __arm2x86_mapcls(A2X_RX(0));
    if (a2x_guest_swift_class(c)) { A2X_RX(0) = c; return; }
    static unsigned long (*f)(unsigned long); if (!f) f = a2x_need("swift_getObjCClassMetadata");
    A2X_RX(0) = f(c);
}

typedef struct { unsigned long w0, w1; } a2x_w2;

static int a2x_readable(const void *p) {
    char v = 0;
    uintptr_t pg = (uintptr_t)p & ~(uintptr_t)0xFFF;
    return p && mincore((void *)pg, 0x1000, &v) == 0 && (v & MINCORE_INCORE);
}
static void a2x_ucm(const char *nm, void *fp) {
    unsigned long self_ = A2X_RX(0), fl = A2X_RX(1), n = A2X_RX(2), fts = A2X_RX(3), fos = A2X_RX(4);
    static int said;
    if (said < 4) {
        said++;
        fprintf(a2x_errf(), "objc_bridge: %s(self=%#lx flags=%#lx numFields=%lu fieldTypes=%#lx fieldOffsets=%#lx)\n",
                nm, self_, fl, n, fts, fos);
        if (self_ > 0x1000 && !(self_ & 7) && a2x_readable((void *)(self_ - 8)))
            fprintf(a2x_errf(), "    self vwt(-8)=%#lx  descriptor(+0x40)=%#lx\n",
                    *(unsigned long *)(self_ - 8), *(unsigned long *)(self_ + 0x40));
            {
                unsigned long sup_ = *(unsigned long *)(self_ + 8);
                fprintf(a2x_errf(), "    self->Superclass(+8)=%#lx%s\n", sup_,
                        (sup_ < 0x10000 || (sup_ & 7)) ? "   <== NOT A CLASS POINTER" : "");
                if (sup_ > 0x10000 && !(sup_ & 7) && a2x_readable((void *)sup_))
                    fprintf(a2x_errf(), "        super: isa=%#lx superclass=%#lx vwt(-8)=%#lx\n",
                            *(unsigned long *)sup_, *(unsigned long *)(sup_ + 8),
                            a2x_readable((void *)(sup_ - 8)) ? *(unsigned long *)(sup_ - 8) : 0xdeadUL);
                else
                    fprintf(a2x_errf(), "        super is NOT READABLE\n");
            }
        if (fts > 0x1000 && !(fts & 7) && n && n < 64 && a2x_readable((void *)fts))
            for (unsigned long i = 0; i < n + 3; i++) {
                unsigned long t = ((unsigned long *)fts)[i];
                fprintf(a2x_errf(), "    fieldTypes[%lu]%s = %#lx%s\n", i, i >= n ? " (PAST THE END)" : "", t,
                        (t < 0x10000 || (t & 7)) ? "   <== NOT A POINTER" : "");
                if (t > 0x10000 && !(t & 7) && a2x_readable((void *)t)) {
                    unsigned long sz = ((unsigned long *)t)[0], st = ((unsigned long *)t)[1];
                    unsigned fl = ((unsigned *)t)[4], xi = ((unsigned *)t)[5];
                    fprintf(a2x_errf(), "        size=%#lx stride=%#lx flags=%#010x xi=%#x%s\n", sz, st, fl, xi,
                            (fl & 0x00400000u) ? "   <== Incomplete" : "");
                }
            }
    }

    unsigned long *bw = 0, saved = 0;
    for (unsigned long i = 0; i < gNCls; i++)
        if (gCls[i].a == self_ && gCls[i].bits0 && !gCls[i].pending && (unsigned long)gCls[i].n == self_) {
            bw = (unsigned long *)(self_ + 0x20);
            if ((*bw & 0x00007FFFFFFFFFF8UL) != (gCls[i].bits0 & 0x00007FFFFFFFFFF8UL)) { saved = *bw; *bw = gCls[i].bits0; }
            else bw = 0;
            break;
        }
    a2x_w2 r = ((a2x_w2 (*)(unsigned long, unsigned long, unsigned long, unsigned long, unsigned long))fp)
               (self_, fl, n, fts, fos);
    if (bw) *bw = saved;
    A2X_RX(0) = r.w0; A2X_RX(1) = r.w1;
}
void __arm2x86_abi_swift_updateClassMetadata(void) {
    static void *f; if (!f) f = a2x_need("swift_updateClassMetadata");
    a2x_ucm("swift_updateClassMetadata", f);
}
void __arm2x86_abi_swift_updateClassMetadata2(void) {
    static void *f; if (!f) f = a2x_need("swift_updateClassMetadata2");
    a2x_ucm("swift_updateClassMetadata2", f);
}
void __arm2x86_abi_swift_getObjectType(void) {
    unsigned long o = __arm2x86_mapcls(A2X_RX(0));
    if (o > 0x1000 && !(o & 7)) {
        Class k = object_getClass((id)o);
        if (a2x_guest_swift_class((unsigned long)k)) { A2X_RX(0) = (unsigned long)k; return; }
    }
    static unsigned long (*f)(unsigned long); if (!f) f = a2x_need("swift_getObjectType");
    A2X_RX(0) = f(o);
}
void __arm2x86_abi_swift_getObjCClassFromMetadata(void) {
    unsigned long m = __arm2x86_mapcls(A2X_RX(0));
    if (a2x_guest_swift_class(m)) { A2X_RX(0) = m; return; }
    static unsigned long (*f)(unsigned long); if (!f) f = a2x_need("swift_getObjCClassFromMetadata");
    A2X_RX(0) = f(m);
}
#define RO(c) ((*(unsigned long *)((c) + 32)) & 0x00007ffffffffff8UL)

static void a2x_proto_methods(Protocol *pr, unsigned long ml, BOOL req, BOOL inst) {
    if (!ml) return;
    uint32_t ef = *(uint32_t *)ml, n = *(uint32_t *)(ml + 4), es = ef & 0xFFFC;
    for (uint32_t i = 0; i < n; i++) {
        unsigned long e = ml + 8 + (unsigned long)i * es; const char *name, *types;
        if (ef & 0x80000000u) {
            int32_t no = *(int32_t *)e, to = *(int32_t *)(e + 4);
            name = sel_getName(*(SEL *)(e + no)); types = (const char *)(e + 4 + to);
        } else { name = *(const char **)e; types = *(const char **)(e + 8); }
        if (name && types) protocol_addMethodDescription(pr, sel_registerName(name), types, req, inst);
    }
}
static Protocol *a2x_map_protocol(unsigned long p, int depth) {
    if (!p || depth > 32) return 0;
    const char *name = *(const char **)(p + 8);
    if (!name) return 0;
    Protocol *pr = objc_getProtocol(name);
    if (pr) return pr;
    pr = objc_allocateProtocol(name);
    if (!pr) return objc_getProtocol(name);
    unsigned long pl = *(unsigned long *)(p + 16);
    if (pl) {
        unsigned long n = *(unsigned long *)pl;
        for (unsigned long k = 0; k < n; k++) {
            Protocol *s = a2x_map_protocol(((unsigned long *)(pl + 8))[k], depth + 1);
            if (s) protocol_addProtocol(pr, s);
        }
    }
    a2x_proto_methods(pr, *(unsigned long *)(p + 24), YES, YES);
    a2x_proto_methods(pr, *(unsigned long *)(p + 32), YES, NO);
    a2x_proto_methods(pr, *(unsigned long *)(p + 40), NO, YES);
    a2x_proto_methods(pr, *(unsigned long *)(p + 48), NO, NO);
    objc_registerProtocol(pr);
    return pr;
}
void __arm2x86_objc_protocols(unsigned long pl, unsigned long npl, unsigned long refs, unsigned long nrefs) {
    unsigned long made = 0, fixed = 0;
    for (unsigned long i = 0; i < npl; i++) if (a2x_map_protocol(((unsigned long *)pl)[i], 0)) made++;
    for (unsigned long i = 0; i < nrefs; i++) {
        unsigned long *slot = (unsigned long *)refs + i;
        Protocol *pr = a2x_map_protocol(*slot, 0);
        if (pr && (unsigned long)pr != *slot) { *slot = (unsigned long)pr; fixed++; }
    }
    if (getenv("ARM2X86_TRACE_OBJC"))
        fprintf(a2x_errf(), "objc_bridge: %lu of %lu guest protocols mapped, %lu of %lu protorefs rewritten\n", made, npl, fixed, nrefs);
}
void __arm2x86_objc_register(unsigned long cl, unsigned long ncl, unsigned long cat, unsigned long ncat,
                             unsigned long refs, unsigned long nrefs, unsigned long srefs, unsigned long nsrefs) {

    if (!gCls) gCls = calloc(2, sizeof *gCls);
    const unsigned long first = gNCls;
    int progress = 1; unsigned long done = 0;
    while (done < ncl && progress) {
        progress = 0;
        for (unsigned long i = 0; i < ncl; i++) {
            unsigned long c = ((unsigned long *)cl)[i]; int seen = 0;
            for (unsigned long k = 0; k < gNCls; k++) if (gCls[k].a == c) seen = 1;
            if (seen) continue;
            unsigned long sup = *(unsigned long *)(c + 8);

            if (sup && is_arm(sup)) {
                int built = 0;
                for (unsigned long k = 0; k < gNCls; k++) if (gCls[k].a == sup) { built = 1; break; }
                if (!built) continue;
            }
            unsigned long ro = RO(c), mro = RO(*(unsigned long *)c);
            const char *name = *(const char **)(ro + 24);

            if (!sup) fprintf(a2x_errf(), "objc_bridge: %s has a NULL superclass slot — registering it as a ROOT class. If it"
                              " is not genuinely a root class, its superclass bind had not been applied yet.\n", name);

            uint32_t gclsz = 0;
            {   unsigned long dataw = *(unsigned long *)(c + 0x20);
                if (dataw & 3) { uint32_t sz = *(uint32_t *)(c + 0x38);
                    if (sz > 0x28 && sz < 0x4000) gclsz = sz; } }

            Class ns = Nil;
            int realized = 0;
            int pending_realize = 0;
            IMP cxxctor = 0;
            if (gclsz) {
                static Class (*rfs)(Class, void *); static int looked;
                if (!looked) { looked = 1; rfs = (Class (*)(Class, void *))dlsym(RTLD_DEFAULT, "_objc_realizeClassFromSwift"); }
                if (rfs) {

                    if (sup) { make_writable((void *)(c + 8), 8); *(unsigned long *)(c + 8) = (unsigned long)mapcls(sup); }
                    ns = (Class)c; realized = 1; pending_realize = 1;
                    a2x_install_getclass_hook();
                } else {
                    static int said;
                    if (!said) { said = 1;
                        fprintf(a2x_errf(), "objc_bridge: _objc_realizeClassFromSwift is absent — Swift classes are being "
                                "rebuilt instead, so their metadata prefix and stable-ABI bit are missing\n"); }
                }
            }

            if (!realized && name && !getenv("ARM2X86_NO_INPLACE")) {
                static Class (*readpair)(Class, const void *); static int rp_looked;
                if (!rp_looked) { rp_looked = 1;
                    readpair = (Class (*)(Class, const void *))dlsym(RTLD_DEFAULT, "objc_readClassPair"); }
                char expsym[512];
                snprintf(expsym, sizeof expsym, "OBJC_CLASS_$_%s", name);
                if (readpair && dlsym(RTLD_DEFAULT, expsym) == (void *)c) {

                    if (sup) { make_writable((void *)(c + 8), 8); *(unsigned long *)(c + 8) = (unsigned long)mapcls(sup); }
                    make_writable((void *)c, 0x28);
                    static const struct { uint32_t version, flags; } a2x_ii = { 0, 0 };
                    Class got = readpair((Class)c, &a2x_ii);
                    if (got) {
                        ns = got; realized = 1;
                        fprintf(a2x_errf(), "objc_bridge: %s is EXPORTED — registered IN PLACE at its guest address "
                                "%p, so a native consumer of _OBJC_CLASS_$_%s binds to the live class\n",
                                name, (void *)c, name);
                    } else {
                        fprintf(a2x_errf(), "objc_bridge: %s is exported but objc_readClassPair REFUSED the guest "
                                "record — falling back to a twin, so a native consumer of _OBJC_CLASS_$_%s will "
                                "bind to an UNREGISTERED struct\n", name, name);
                    }
                }
            }
            if (!realized) {
            ns = objc_allocateClassPair(sup ? mapcls(sup) : Nil, name, gclsz ? gclsz - 0x28 : 0);

            if (!ns && objc_getClass(name)) {
                char alt[512];
                for (int k = 1; !ns && k < 100; k++) {
                    snprintf(alt, sizeof alt, "%s.arm2x86.%d", name, k);
                    ns = objc_allocateClassPair(sup ? mapcls(sup) : Nil, alt, gclsz ? gclsz - 0x28 : 0);
                }
                if (ns) fprintf(a2x_errf(), "objc[%d]: Class %s is implemented in both a native image and the translated "
                                "program. The program's own references use its copy (registered as %s).\n",
                                getpid(), name, class_getName(ns));
            }
            if (!ns) die2("objc_allocateClassPair refused (name taken?)", name);
            unsigned long iv = *(unsigned long *)(ro + 48);
            if (iv) { uint32_t es = *(uint32_t *)iv, n = *(uint32_t *)(iv + 4);
                for (uint32_t k = 0; k < n; k++) { unsigned long e = iv + 8 + (unsigned long)k * es;
                    uint32_t al = *(uint32_t *)(e + 24), sz = *(uint32_t *)(e + 28);
                    class_addIvar(ns, *(const char **)(e + 8), sz, (uint8_t)(al == 0xFFFFFFFFu ? 3 : al), *(const char **)(e + 16)); } }
            add_methods(ns, *(unsigned long *)(ro + 32), 0, &cxxctor);
            add_methods(object_getClass((id)ns), *(unsigned long *)(mro + 32), 0, 0);
            unsigned long pl = *(unsigned long *)(ro + 40);
            if (pl) { unsigned long n = *(unsigned long *)pl;
                for (unsigned long k = 0; k < n; k++) { unsigned long p = ((unsigned long *)(pl + 8))[k];

                    if (!p) continue;
                    const char *pn = *(const char **)(p + 8);
                    Protocol *pr = pn ? objc_getProtocol(pn) : 0; if (pr) class_addProtocol(ns, pr); } }

            { unsigned long il = *(unsigned long *)(ro + 16), wl = *(unsigned long *)(ro + 56);
              if (il) class_setIvarLayout(ns, (const uint8_t *)il);
              if (wl) class_setWeakIvarLayout(ns, (const uint8_t *)wl);
              if (*(uint32_t *)ro & 0x80u) {
                  unsigned long rw = *(unsigned long *)((char *)ns + 32) & 0x00007ffffffffff8ul;
                  unsigned long nro = rw ? *(unsigned long *)(rw + 8) : 0;
                  if (nro & 1) nro = *(unsigned long *)(nro & ~1ul);
                  if (nro) { make_writable((void *)nro, 4); *(uint32_t *)nro |= 0x80u; }
                  else fprintf(a2x_errf(), "objc_bridge: %s - cannot set RO_IS_ARC (ro=%#lx)\n", class_getName(ns), nro); } }
            objc_registerClassPair(ns);

            if (gclsz) memcpy((char *)ns + 0x28, (const char *)(c + 0x28), gclsz - 0x28);

            if (iv) { uint32_t es = *(uint32_t *)iv, n = *(uint32_t *)(iv + 4);
                for (uint32_t k = 0; k < n; k++) { unsigned long e = iv + 8 + (unsigned long)k * es;
                    const char *ivn = *(const char **)(e + 8);
                    Ivar v = class_getInstanceVariable(ns, ivn);
                    int32_t *off = *(int32_t **)e;
                    if (!v || !off) {
                        fprintf(a2x_errf(), "objc_bridge: %s.%s — %s; its offset variable is left as found\n",
                                class_getName(ns), ivn ? ivn : "(unnamed)",
                                !v ? "class_addIvar did not take this ivar" : "no offset variable in the image");
                        continue;
                    }
                    make_writable(off, 4); *off = (int32_t)ivar_getOffset(v); } }
            }

            if (cxxctor) {
                ctor_put(ns, cxxctor);
                class_addMethod(object_getClass((id)ns), sel_registerName("allocWithZone:"),
                                (IMP)a2x_alloc_with_zone, "@@:^v");
            }
            gCls[gNCls].pending = pending_realize;
            gCls[gNCls].bits0 = pending_realize ? *(unsigned long *)(c + 0x20) : 0;
            gCls[gNCls].a = c; gCls[gNCls].n = ns; gNCls++; gCls[gNCls].a = *(unsigned long *)c;
            gCls[gNCls].n = object_getClass((id)ns); gCls[gNCls].pending = 0; gCls[gNCls].bits0 = 0; gNCls++; gCls = realloc(gCls, (gNCls + 2) * sizeof *gCls);
            done++; progress = 1;
        }
    }
    if (done < ncl) die2("a class's superclass never resolved", "");
    if (ncat || nrefs || nsrefs) {
        if (gNObjcImages == gCObjcImages) {
            unsigned long cap = gCObjcImages ? gCObjcImages * 2 : 16;
            void *p = realloc(gObjcImages, cap * sizeof *gObjcImages);
            if (!p) die2("out of memory saving Objective-C image metadata", "");
            gObjcImages = p; gCObjcImages = cap;
        }
        gObjcImages[gNObjcImages++] = (struct a2x_pending_objc_image){ cat, ncat, refs, nrefs, srefs, nsrefs };
    }

    if (getenv("ARM2X86_CLSDUMP")) {
        unsigned int nall = 0; Class *all = objc_copyClassList(&nall);
        unsigned long inplace = 0, inplace_reg = 0, inplace_cls = 0, inplace_meta = 0, twinned = 0, dup = 0, tot = 0;
        for (unsigned long i = first; i < gNCls; i++) {
            if (!gCls[i].n) continue;
            tot++;
            int is_inplace = (gCls[i].n == (Class)gCls[i].a), guest_registered = 0;
            for (unsigned int k = 0; k < nall; k++)
                if (all[k] == (Class)gCls[i].a) { guest_registered = 1; break; }

            if (is_inplace) {
                inplace++;
                if (class_isMetaClass(gCls[i].n)) inplace_meta++;
                else { inplace_cls++;
                       if (guest_registered) inplace_reg++;
                       else fprintf(a2x_errf(), "  UNLISTED  %-26s guest=0x%lx in place but NOT in "
                                    "objc_copyClassList\n", class_getName(gCls[i].n), gCls[i].a); }
            }
            else twinned++;
            if (!is_inplace && guest_registered) {
                dup++;
                if (dup <= 12) {
                    const char *nm = class_getName(gCls[i].n);
                    fprintf(a2x_errf(), "  DUP  %-28s guest=0x%-11lx twin=%p byname=%p %s\n",
                            nm, gCls[i].a, (void *)gCls[i].n, (void *)objc_getClass(nm),
                            objc_getClass(nm) == gCls[i].n ? "(name->twin)" : "(name->the OTHER one)");
                }
            }
        }
        fprintf(a2x_errf(), "objc_bridge: CLSDUMP %lu guest classes: %lu in place (%lu real classes, %lu CONFIRMED listed; %lu metaclasses, never listed), %lu twinned, "
                "**%lu DUPLICATE** (twin AND guest address both registered)\n", tot, inplace, inplace_cls, inplace_reg, inplace_meta, twinned, dup);
        free(all);
    }

    if (getenv("ARM2X86_EAGER_REALIZE"))
        for (unsigned long i = first; i < gNCls; i++)
            if (gCls[i].pending) a2x_realize_now(&gCls[i]);

    for (unsigned long i = first; i < gNCls; i += 2) {
        Class c = gCls[i].n; unsigned int n = 0; Method *ms = class_copyMethodList(object_getClass((id)c), &n);
        for (unsigned int k = 0; k < n; k++) if (method_getName(ms[k]) == sel_registerName("load")) {
            ((void (*)(id, SEL))objc_msgSend)((id)c, sel_registerName("load")); break; }
        free(ms);
    }
}

// Translated bundles may have Objective-C references and categories that point
// into a different translated image. Resolve these only after every image's
// classes have been registered in the complete guest-to-host class map.
void __arm2x86_objc_register_categories(void) {
    for (unsigned long j = 0; j < gNObjcImages; j++) {
        struct a2x_pending_objc_image *image = &gObjcImages[j];
        for (unsigned long i = 0; i < image->classref_count; i++) {
            unsigned long *r = (unsigned long *)image->classrefs + i;
            if (is_arm(*r)) { make_writable(r, 8); *r = (unsigned long)mapcls(*r); }
        }
        unsigned long zero = 0;
        for (unsigned long i = 0; i < image->superref_count; i++) {
            unsigned long *r = (unsigned long *)image->superrefs + i;
            if (!*r) { zero++; continue; }
            if (is_arm(*r)) { make_writable(r, 8); *r = (unsigned long)mapcls(*r); }
        }
        if (zero) fprintf(a2x_errf(), "objc_bridge: %lu of %lu __objc_superrefs slots are NULL — every `super` send through one"
                          " of them restarts at the receiver and recurses forever\n", zero, image->superref_count);
    }
    for (unsigned long j = 0; j < gNObjcImages; j++) {
        unsigned long cat = gObjcImages[j].categories, ncat = gObjcImages[j].category_count;
        for (unsigned long i = 0; i < ncat; i++) {
            unsigned long ct = ((unsigned long *)cat)[i]; Class tc = mapcls(*(unsigned long *)(ct + 8));
            if (!tc) continue;
            for (unsigned long k = 0; k < gNCls; k++)
                if (gCls[k].n == tc && gCls[k].pending) { a2x_realize_now(&gCls[k]); break; }
            add_methods(tc, *(unsigned long *)(ct + 16), 1, 0);
            add_methods(object_getClass((id)tc), *(unsigned long *)(ct + 24), 1, 0);
        }
    }
}
