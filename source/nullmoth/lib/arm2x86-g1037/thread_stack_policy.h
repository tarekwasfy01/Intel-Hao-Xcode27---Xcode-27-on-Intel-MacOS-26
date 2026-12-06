#ifndef ARM2X86_THREAD_STACK_POLICY_H
#define ARM2X86_THREAD_STACK_POLICY_H
#include <pthread.h>
#include <stddef.h>

#define ARM2X86_HOST_STACK_MIN (2UL << 20)
static int a2x_host_stack_attributes(const pthread_attr_t *original,
                                     pthread_attr_t *host) {
    int error;
    if (original) *host = *original;
    else if ((error = pthread_attr_init(host))) return error;
    void *address = NULL;
    size_t size = 0;
    if ((error = pthread_attr_getstackaddr(host, &address))) goto invalid;
    if (address) return 0;
    if ((error = pthread_attr_getstacksize(host, &size))) goto invalid;
    if (size < ARM2X86_HOST_STACK_MIN &&
        (error = pthread_attr_setstacksize(host, ARM2X86_HOST_STACK_MIN))) goto invalid;
    return 0;
invalid:
    pthread_attr_destroy(host);
    return error;
}
#endif
