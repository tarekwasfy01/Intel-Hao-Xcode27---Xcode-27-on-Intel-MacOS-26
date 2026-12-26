#include "hao/cpu.h"
#include "hao/unicorn_leaf.h"
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/time.h>
#include <unistd.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <errno.h>

/* Experimental local Unix socket adapter. All results are checked by Hao. */
static int transfer(int fd, void *buf, size_t n, int writing) {
    unsigned char *p=buf;
    while(n) {
        ssize_t k=writing ? send(fd,p,n,0) : recv(fd,p,n,0);
        if(k<0 && errno==EINTR) continue;
        if(k<=0) return 0;
        p+=k; n-=(size_t)k;
    }
    return 1;
}
/* Called by Hao before starting a race. Sampling here avoids creating
 * workers for the other instructions. */
int hao_cpu_leaf_eligible(uint32_t instruction) {
    static unsigned long long eligible;
    if (!hao_unicorn_leaf_instruction(instruction)) return 0;
    return (__atomic_fetch_add(&eligible, 1, __ATOMIC_RELAXED) & 4095u) == 0;
}
int hao_cpu_leaf(hao_cpu *cpu, const uint32_t *words, size_t count) {
    if(!cpu || !words || count!=1 || !hao_unicorn_leaf_instruction(words[0])) return 0;
    const char *path=getenv("INTEL_HAO_BROWSER_SOCKET");
    struct sockaddr_un addr={0};
    if(!path || path[0]!='/' || strlen(path)>=sizeof(addr.sun_path)) return 0;
    addr.sun_family=AF_UNIX; strcpy(addr.sun_path,path);
    int fd=socket(AF_UNIX,SOCK_STREAM,0); if(fd<0) return 0;
    int yes=1; setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&yes,sizeof(yes));
    struct timeval timeout={0,50000};
    setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&timeout,sizeof(timeout));
    setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&timeout,sizeof(timeout));
    unsigned char wire[276];
    memcpy(wire,words,4); memcpy(wire+4,&cpu->pc,8);
    memcpy(wire+12,&cpu->flags,8); memcpy(wire+20,cpu->x,256);
    int ok=connect(fd,(struct sockaddr *)&addr,sizeof(addr))==0 &&
        transfer(fd,wire,sizeof(wire),1) && transfer(fd,wire,sizeof(wire),0);
    close(fd);
    if(!ok || memcmp(wire,words,4)) return 0;
    memcpy(&cpu->pc,wire+4,8); memcpy(&cpu->flags,wire+12,8);
    memcpy(cpu->x,wire+20,256);
    return 1;
}
