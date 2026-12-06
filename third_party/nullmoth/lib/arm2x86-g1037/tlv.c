
#include <pthread.h>
#include "a2x_diag.h"
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
struct img_tlv { unsigned long tdata, tdata_size, tsize; pthread_key_t key; };
static struct img_tlv g_tlv[16];
static int g_ntlv;

static inline void *tlv_slot(pthread_key_t k) {
#if defined(__x86_64__)
    void *v; __asm__("movq %%gs:(,%1,8), %0" : "=r"(v) : "r"((unsigned long)k)); return v;
#else
    return pthread_getspecific(k);
#endif
}
void *__arm2x86_tlv_get(unsigned long *desc) {
    struct img_tlv *t = &g_tlv[desc[1] & 15];
    char *b = tlv_slot(t->key);
    if (!b) {
        b = calloc(1, 16 + (t->tsize ? t->tsize : 1));
        if (!b) { fprintf(stderr, "[tlv] out of memory for a %lu-byte block\n", t->tsize); abort(); }
        b[1] = (char)(desc[1] & 15);
        if (t->tdata_size) memcpy(b + 16, (void *)t->tdata, t->tdata_size);
        pthread_setspecific(t->key, b);
    }
    return b + 16 + desc[2];
}

static pthread_key_t g_key_of[16];

unsigned long __arm2x86_tlv_keys[16];
static void tlv_block_free(void *v) {
    char *b = v;
    if (!b[0]) { b[0] = 1; pthread_setspecific(g_key_of[(unsigned char)b[1]], b); return; }
    free(b);
}

void __arm2x86_tlv_register(unsigned long vars, unsigned long nvars, unsigned long tdata, unsigned long tdata_size,
                            unsigned long tsize) {
    if (g_ntlv >= 16) { fprintf(stderr, "[tlv] more than 16 images with thread-locals\n"); abort(); }
    int idx = g_ntlv++;
    g_tlv[idx].tdata = tdata; g_tlv[idx].tdata_size = tdata_size; g_tlv[idx].tsize = tsize;
    if (pthread_key_create(&g_tlv[idx].key, tlv_block_free)) { fprintf(stderr, "[tlv] pthread_key_create failed\n"); abort(); }
    g_key_of[idx] = g_tlv[idx].key;
    __arm2x86_tlv_keys[idx] = (unsigned long)g_tlv[idx].key;
    for (unsigned long i = 0; i < nvars; i++) {
        unsigned long *d = (unsigned long *)(vars + 24 * i);
        d[0] = (unsigned long)&__arm2x86_tlv_get; d[1] = (unsigned long)idx;
    }
}
