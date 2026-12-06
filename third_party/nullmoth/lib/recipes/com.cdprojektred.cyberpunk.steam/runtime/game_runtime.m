
#import <Foundation/Foundation.h>
#import <AVFAudio/AVFAudio.h>
#include <objc/runtime.h>
#include <dlfcn.h>
#include <limits.h>
#include <libgen.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int debug_on(void) {
    static int v = -1;
    if (v < 0) { const char *e = getenv("NM_ARM_DEBUG"); v = e && *e && *e != '0'; }
    return v;
}
#define NOTE(...) do { if (debug_on()) fprintf(stderr, __VA_ARGS__); } while (0)

static void *stack_descriptor;
static void (*ensure_stack)(void);
static void *(*stack_address)(void *);
static _Atomic unsigned long restored;

static BOOL resolve_stack(void) {
    stack_descriptor = dlsym(RTLD_DEFAULT, "__arm_sp");
    ensure_stack = dlsym(RTLD_DEFAULT, "__arm2x86_ensure_stack");
    if (!stack_descriptor || !ensure_stack) return NO;
    stack_address = *(void *(**)(void *))stack_descriptor;
    Dl_info info = {0};
    return stack_address && dladdr((void *)stack_address, &info) && info.dli_sname && strstr(info.dli_sname, "tlv");
}

static AVAudioSourceNodeRenderBlock guarded(AVAudioSourceNodeRenderBlock original) {
    if (!original || !stack_address) return original;
    return ^OSStatus(BOOL *silence, const AudioTimeStamp *time, AVAudioFrameCount count, AudioBufferList *data) {
        ensure_stack();
        uint64_t *sp = stack_address(stack_descriptor), saved = *sp;
        @try { return original(silence, time, count, data); }
        @finally {
            uint64_t after = *sp;
            *sp = saved;
            if (after != saved) {
                unsigned long n = atomic_fetch_add(&restored, 1) + 1;
                if (n <= 8) NOTE("[game] audio stack restored, callback %lu drift %lld\n", n, (long long)(saved - after));
            }
        }
    };
}

static id (*old_init)(id, SEL, AVAudioSourceNodeRenderBlock);
static id (*old_format_init)(id, SEL, AVAudioFormat *, AVAudioSourceNodeRenderBlock);
static id fixed_init(id self, SEL sel, AVAudioSourceNodeRenderBlock b) { return old_init(self, sel, guarded(b)); }
static id fixed_format_init(id self, SEL sel, AVAudioFormat *f, AVAudioSourceNodeRenderBlock b) {
    return old_format_init(self, sel, f, guarded(b));
}

static NSArray *modules;
static __thread char local_error[512];
static __thread int has_error;

static NSString *uuid_of(const void *bytes, size_t len) {
    if (len < sizeof(struct mach_header_64)) return nil;
    const struct mach_header_64 *h = bytes;
    if (h->magic != MH_MAGIC_64 || h->cputype != CPU_TYPE_ARM64) return nil;
    size_t pos = sizeof *h;
    for (uint32_t i = 0; i < h->ncmds; i++) {
        if (pos + sizeof(struct load_command) > len) return nil;
        const struct load_command *c = (const void *)((const char *)bytes + pos);
        if (c->cmdsize < 8 || pos + c->cmdsize > len) return nil;
        if (c->cmd == LC_UUID) {
            if (c->cmdsize < 24) return nil;
            const unsigned char *p = (const unsigned char *)c + 8;
            NSMutableString *s = [NSMutableString string];
            for (int j = 0; j < 16; j++) [s appendFormat:@"%02x", p[j]];
            return s;
        }
        pos += c->cmdsize;
    }
    return nil;
}

static BOOL read_mapped(uint64_t base, void *out, size_t n) {
    mach_vm_size_t got = 0;
    return mach_vm_read_overwrite(mach_task_self(), base, n, (mach_vm_address_t)out, &got) == KERN_SUCCESS && got == n;
}

static NSString *exe_dir(void) {
    char p[PATH_MAX], r[PATH_MAX];
    uint32_t n = sizeof p;
    if (_NSGetExecutablePath(p, &n) || !realpath(p, r)) return nil;
    return [[NSString stringWithUTF8String:r] stringByDeletingLastPathComponent];
}

static void load_modules(void) {
    if (!dlsym(RTLD_DEFAULT, "__arm2x86_fnmap")) return;
    NSString *dir = exe_dir();
    NSString *cfg = dir ? [dir stringByAppendingPathComponent:@"../Resources/nm-arm/mapped-dylibs.json"] : nil;
    NSData *d = cfg ? [NSData dataWithContentsOfFile:cfg] : nil;
    NSArray *a = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
    NSMutableArray *ok = [NSMutableArray array];
    for (NSDictionary *m0 in a) {
        NSMutableDictionary *m = [m0 mutableCopy];
        NSString *src = [[dir stringByAppendingPathComponent:m[@"path"]] stringByStandardizingPath];
        m[@"source"] = src;
        NSData *file = [NSData dataWithContentsOfFile:src options:NSDataReadingMappedIfSafe error:nil];
        NSString *u = nil;
        if (file.length >= 8 && OSSwapBigToHostInt32(*(const uint32_t *)file.bytes) == 0xCAFEBABE) {

            const unsigned char *b = file.bytes;
            uint32_t n = OSSwapBigToHostInt32(*(const uint32_t *)(b + 4));
            for (uint32_t i = 0; i < n && 8 + 20 * (i + 1) <= file.length; i++) {
                const uint32_t *fa = (const uint32_t *)(b + 8 + 20 * i);
                if (OSSwapBigToHostInt32(fa[0]) == CPU_TYPE_ARM64) {
                    uint32_t off = OSSwapBigToHostInt32(fa[2]), sz = OSSwapBigToHostInt32(fa[3]);
                    if ((uint64_t)off + sz <= file.length) u = uuid_of(b + off, sz);
                }
            }
        } else {
            u = uuid_of(file.bytes, file.length);
        }
        if (![m[@"uuid"] isEqual:u]) { NOTE("[game] mapped library %s: file identity differs, ignored\n", [m[@"name"] UTF8String]); continue; }
        [ok addObject:m];
        NOTE("[game] mapped library %s ready, %lu exports\n", [m[@"name"] UTF8String], (unsigned long)[m[@"exports"] count]);
    }
    modules = [ok copy];
}

static NSDictionary *module_of(void *h) {
    for (NSDictionary *m in modules) if ((__bridge void *)m == h) return m;
    return nil;
}

static void *mapped_open(const char *path, int flags) {
    void *r = dlopen(path, flags);
    if (r || !path || !modules.count) return r;
    @autoreleasepool {
        NSString *p = [NSString stringWithUTF8String:path];
        for (NSDictionary *m in modules) {
            if (![p.lastPathComponent isEqual:m[@"name"]]) continue;
            if (p.isAbsolutePath && ![[p stringByResolvingSymlinksInPath] isEqual:[m[@"source"] stringByResolvingSymlinksInPath]]) continue;
            unsigned char header[4096];
            uint64_t base = [m[@"base"] unsignedLongLongValue];
            if (!read_mapped(base, header, sizeof header) || ![m[@"uuid"] isEqual:uuid_of(header, sizeof header)]) {
                NOTE("[game] mapped library %s: mapped image identity differs, not used\n", [m[@"name"] UTF8String]);
                continue;
            }
            (void)dlerror();
            has_error = 0;
            NOTE("[game] dlopen %s answered from the translated image\n", [m[@"name"] UTF8String]);
            return (__bridge void *)m;
        }
    }
    return r;
}

static void *mapped_symbol(void *h, const char *name) {
    NSDictionary *m = module_of(h);
    if (!m) return dlsym(h, name);
    @autoreleasepool {
        NSNumber *n = name ? m[@"exports"][[NSString stringWithUTF8String:name]] : nil;
        if (n) { has_error = 0; return (void *)(uintptr_t)n.unsignedLongLongValue; }
        snprintf(local_error, sizeof local_error, "Mapped library has no exported symbol: %s", name ? name : "(null)");
        has_error = 1;
        return NULL;
    }
}

static int mapped_close(void *h) {
    if (module_of(h)) { has_error = 0; return 0; }
    return dlclose(h);
}

static char *mapped_error(void) {
    if (has_error) { has_error = 0; return local_error; }
    return dlerror();
}

static _Atomic uint64_t generation = 1;
typedef struct { Class cls; SEL sel; Method method; uint64_t gen; } CacheEntry;
static _Thread_local CacheEntry entries[256];
static int cache_on = 1;

static Method cached_method(Class cls, SEL sel) {
    if (!cache_on || !cls || !sel) return class_getInstanceMethod(cls, sel);
    uintptr_t a = (uintptr_t)cls, b = (uintptr_t)(void *)sel;
    CacheEntry *e = &entries[((a >> 4) ^ (b >> 3) ^ (b >> 11)) & 255];
    uint64_t g = atomic_load_explicit(&generation, memory_order_acquire);
    if (e->cls == cls && e->sel == sel && e->gen == g) return e->method;
    Method m = class_getInstanceMethod(cls, sel);
    if (m && strncmp(class_getName(cls), "NVMTL", 5) == 0) *e = (CacheEntry){cls, sel, m, g};
    return m;
}
static void bump(void) { atomic_fetch_add_explicit(&generation, 1, memory_order_release); }
static BOOL add_method(Class c, SEL s, IMP f, const char *t) { BOOL ok = class_addMethod(c, s, f, t); if (ok) bump(); return ok; }
static IMP replace_method(Class c, SEL s, IMP f, const char *t) { IMP o = class_replaceMethod(c, s, f, t); bump(); return o; }
static IMP set_implementation(Method m, IMP f) { IMP o = method_setImplementation(m, f); bump(); return o; }
static void exchange_methods(Method a, Method b) { method_exchangeImplementations(a, b); bump(); }
static void dispose_class(Class c) { bump(); objc_disposeClassPair(c); bump(); }

#define INTERPOSE(n, o) __attribute__((used)) static const struct { const void *a, *b; } ip_##o \
    __attribute__((section("__DATA,__interpose"))) = {(const void *)(n), (const void *)(o)};
INTERPOSE(mapped_open, dlopen)
INTERPOSE(mapped_symbol, dlsym)
INTERPOSE(mapped_close, dlclose)
INTERPOSE(mapped_error, dlerror)
INTERPOSE(cached_method, class_getInstanceMethod)
INTERPOSE(add_method, class_addMethod)
INTERPOSE(replace_method, class_replaceMethod)
INTERPOSE(set_implementation, method_setImplementation)
INTERPOSE(exchange_methods, method_exchangeImplementations)
INTERPOSE(dispose_class, objc_disposeClassPair)

__attribute__((constructor)) static void game_runtime_start(void) {
    @autoreleasepool {
#ifdef NM_STEAM_APPID

        setenv("SteamAppId", NM_STEAM_APPID, 0);
        setenv("SteamGameId", NM_STEAM_APPID, 0);
#endif
        cache_on = getenv("NVMTL_METHOD_CACHE_DISABLE") == NULL;
        load_modules();
        if (!resolve_stack()) { NOTE("[game] audio stack fix inactive: runtime stack symbols unavailable\n"); return; }
        Class c = NSClassFromString(@"AVAudioSourceNode");
        Method a = class_getInstanceMethod(c, @selector(initWithRenderBlock:));
        Method b = class_getInstanceMethod(c, @selector(initWithFormat:renderBlock:));
        if (a) old_init = (void *)method_setImplementation(a, (IMP)fixed_init);
        if (b) old_format_init = (void *)method_setImplementation(b, (IMP)fixed_format_init);
        NOTE("[game] audio stack fix on %u initializers, method cache %s\n", (a != NULL) + (b != NULL), cache_on ? "on" : "off");
    }
}
