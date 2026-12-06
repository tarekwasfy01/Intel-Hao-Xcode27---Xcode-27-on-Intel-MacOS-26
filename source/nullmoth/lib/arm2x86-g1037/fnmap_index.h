
#include <stdint.h>
#include <limits.h>
static uint32_t *a2x_fn_index;
static size_t a2x_fn_index_mask;
static pthread_once_t a2x_fn_index_once=PTHREAD_ONCE_INIT;
static uint64_t a2x_fn_index_hash(uint64_t value){
    value^=value>>33;value*=UINT64_C(0xff51afd7ed558ccd);
    value^=value>>33;value*=UINT64_C(0xc4ceb9fe1a85ec53);
    return value^(value>>33);
}
static void a2x_fn_index_build(void){
    const unsigned long long n=__arm2x86_fnmap_n;
    if(!n||n>=UINT32_MAX||n>SIZE_MAX/8)return;
    size_t capacity=16;
    while(capacity<n*2){if(capacity>SIZE_MAX/2)return;capacity*=2;}
    uint32_t *index=calloc(capacity,sizeof*index);if(!index)return;
    const size_t mask=capacity-1;
    for(unsigned long long i=0;i<n;i++){
        size_t slot=(size_t)a2x_fn_index_hash(__arm2x86_fnmap[i].addr)&mask;
        while(index[slot]&&__arm2x86_fnmap[index[slot]-1].addr!=__arm2x86_fnmap[i].addr)slot=(slot+1)&mask;
        if(!index[slot])index[slot]=(uint32_t)i+1;
    }
    a2x_fn_index_mask=mask;a2x_fn_index=index;
}
static unsigned long long a2x_fn_index_find(unsigned long target){
    pthread_once(&a2x_fn_index_once,a2x_fn_index_build);
    if(a2x_fn_index){
        size_t slot=(size_t)a2x_fn_index_hash(target)&a2x_fn_index_mask;
        while(a2x_fn_index[slot]){
            const unsigned long long i=a2x_fn_index[slot]-1;
            if(__arm2x86_fnmap[i].addr==target)return i;
            slot=(slot+1)&a2x_fn_index_mask;
        }
        return __arm2x86_fnmap_n;
    }
    unsigned long long lo=0,hi=__arm2x86_fnmap_n;
    while(lo<hi){unsigned long long mid=lo+(hi-lo)/2;if(__arm2x86_fnmap[mid].addr<target)lo=mid+1;else hi=mid;}
    return lo;
}
