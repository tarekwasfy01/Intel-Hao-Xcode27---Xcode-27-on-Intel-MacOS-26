
#include <curl/curl.h>
#include "a2x_diag.h"
#include <dlfcn.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern unsigned long __arm2x86_cb(unsigned long);

extern __thread unsigned char __arm2x86_rf[208];
extern __thread unsigned long __arm_xr[96], __arm_sp;
struct a2x_callback_context {
    unsigned char rf[208] __attribute__((aligned(16)));
    unsigned long xr[96];
    unsigned long sp;
};
_Static_assert(sizeof(struct a2x_callback_context) == 992,
               "generated callback context layout mismatch");
void __arm2x86_callback_save(void *storage) {
    struct a2x_callback_context *state = storage;
    memcpy(state->rf, __arm2x86_rf, sizeof state->rf);
    memcpy(state->xr, __arm_xr, sizeof state->xr);
    state->sp = __arm_sp;
}
void __arm2x86_callback_restore(const void *storage) {
    const struct a2x_callback_context *state = storage;
    memcpy(__arm2x86_rf, state->rf, sizeof state->rf);
    memcpy(__arm_xr, state->xr, sizeof state->xr);
    __arm_sp = state->sp;
}

typedef CURLcode (*curl_memory_init)(long, curl_malloc_callback,
                                    curl_free_callback, curl_realloc_callback,
                                    curl_strdup_callback, curl_calloc_callback);
static curl_memory_init real_curl_memory_init;
static pthread_once_t curl_memory_once = PTHREAD_ONCE_INIT;

static void resolve_curl_memory_init(void) {

    void *library = dlopen("/usr/lib/libcurl.4.dylib",
                           RTLD_LAZY | RTLD_LOCAL | RTLD_FIRST);
    if (library)
        real_curl_memory_init = (curl_memory_init)dlsym(library,
                                                       "curl_global_init_mem");
    if (!real_curl_memory_init) {
        fprintf(stderr, "FATAL: callback_bridge: native curl_global_init_mem unavailable\n");
        abort();
    }
}

CURLcode curl_global_init_mem(long flags, curl_malloc_callback malloc_cb,
                             curl_free_callback free_cb,
                             curl_realloc_callback realloc_cb,
                             curl_strdup_callback strdup_cb,
                             curl_calloc_callback calloc_cb) {
    pthread_once(&curl_memory_once, resolve_curl_memory_init);
    malloc_cb = (curl_malloc_callback)__arm2x86_cb((unsigned long)malloc_cb);
    free_cb = (curl_free_callback)__arm2x86_cb((unsigned long)free_cb);
    realloc_cb = (curl_realloc_callback)__arm2x86_cb((unsigned long)realloc_cb);
    strdup_cb = (curl_strdup_callback)__arm2x86_cb((unsigned long)strdup_cb);
    calloc_cb = (curl_calloc_callback)__arm2x86_cb((unsigned long)calloc_cb);
    return real_curl_memory_init(flags, malloc_cb, free_cb, realloc_cb,
                                 strdup_cb, calloc_cb);
}
