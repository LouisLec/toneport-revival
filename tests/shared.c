#include "UX2Shared.h"
#include <assert.h>
#include <pthread.h>
#include <stdlib.h>
#include <stdio.h>
#include <sys/mman.h>
#include <xpc/xpc.h>
static UX2Frame *ring;
static _Atomic bool done;
static void *writer(void *unused) {
    (void)unused;
    for(uint64_t n=0;n<UX2_RING_FRAMES*8;n++) ux2_frame_write(ring,n,(float)n,-(float)n);
    atomic_store(&done,true); return NULL;
}
int main(void) {
    UX2Shared *s=mmap(NULL,sizeof(*s),PROT_READ|PROT_WRITE,MAP_SHARED|MAP_ANON,-1,0);
    assert(s!=MAP_FAILED); memset(s,0,sizeof(*s)); ring=s->input;
    float l,r;
    assert(!ux2_frame_read(ring,0,&l,&r) && l==0 && r==0);
    ux2_frame_write(ring,0,-0.5f,0.25f);
    assert(ux2_frame_read(ring,0,&l,&r) && l==-0.5f && r==0.25f);
    ux2_frame_write(ring,UX2_RING_FRAMES,0.75f,-0.25f);
    assert(!ux2_frame_read(ring,0,&l,&r));
    assert(ux2_frame_read(ring,UX2_RING_FRAMES,&l,&r) && l==0.75f && r==-0.25f);
    xpc_object_t box=xpc_shmem_create(s,sizeof(*s)); assert(box);
    void *other=NULL; size_t length=xpc_shmem_map(box,&other); assert(length>=sizeof(*s));
    ux2_frame_write(((UX2Shared *)other)->output,48,0.125f,-0.125f);
    assert(ux2_frame_read(s->output,48,&l,&r) && l==0.125f && r==-0.125f);
    for(size_t i=0;i<UX2_RING_FRAMES;i++) atomic_store(&ring[i].stamp,0);
    pthread_t thread; assert(pthread_create(&thread,NULL,writer,NULL)==0);
    uint64_t n=0; size_t successes=0;
    while(!atomic_load(&done)) {
        if(ux2_frame_read(ring,n,&l,&r)) { assert(l==(float)n && r==-(float)n); successes++; }
        n=(n+97)%(UX2_RING_FRAMES*8);
    }
    pthread_join(thread,NULL);
    assert(ux2_frame_read(ring,UX2_RING_FRAMES*8-1,&l,&r));
    munmap(other,length); xpc_release(box); munmap(s,sizeof(*s));
    printf("PASS: missing/stale frames silence, wraparound, real XPC mapping, concurrent frames coherent (%zu reads).\n",successes);
}
