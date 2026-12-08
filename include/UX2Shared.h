#ifndef UX2_SHARED_H
#define UX2_SHARED_H
#include <stdint.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <string.h>
#define UX2_MACH_SERVICE "io.toneport.revival.service"
#define UX2_MAGIC 0x55583252u
#define UX2_ABI 2u
#define UX2_RATE 44100u
#define UX2_CHANNELS 2u
#define UX2_RING_FRAMES 65536u
#define UX2_RING_MASK (UX2_RING_FRAMES-1u)
// Shared anonymous memory transported with XPC; never world-readable POSIX shm.
// Header initialized once by the service; generation increments on reconnect.
// Frame stamps store absolute frame index + 1; zero means unavailable.
// All sample words atomic: overwrites cannot introduce a C data race.
typedef struct {
    _Atomic uint64_t stamp;
    _Atomic uint32_t left;
    _Atomic uint32_t right;
} UX2Frame;
typedef struct {
    uint32_t magic, abi, rate, capacity;
    _Atomic uint64_t generation;
    _Atomic uint32_t connected;
    _Atomic uint32_t source; // 0=mic(default),1=instrument,2=line,3=inst-mic
    _Atomic uint64_t input_write; // next absolute input frame, exclusive
    _Atomic uint64_t clock_frame; // hardware clock pair, guarded by clock_seq
    _Atomic uint64_t clock_host; // mach_absolute_time for clock_frame
    _Atomic uint64_t clock_seq;
    _Atomic uint64_t input_errors;
    _Atomic uint64_t output_underruns;
    _Atomic uint32_t input_peak_left;
    _Atomic uint32_t input_peak_right;
    _Atomic uint32_t output_peak_left;
    _Atomic uint32_t output_peak_right;
    _Atomic uint32_t meter_source; //0=input,1=output,2=off
    _Atomic uint32_t running_clients;
    UX2Frame input[UX2_RING_FRAMES];
    UX2Frame output[UX2_RING_FRAMES];
    _Atomic uint32_t channel_mode; // ABI 2: 0=stereo,1=left-mono,2=right-mono,3=swap
} UX2Shared;
static inline uint32_t ux2_float_bits(float x) { uint32_t b; memcpy(&b,&x,4); return b; }
static inline float ux2_bits_float(uint32_t b) { float x; memcpy(&x,&b,4); return x; }
static inline void ux2_frame_write(UX2Frame *ring,uint64_t n,float l,float r) {
    UX2Frame *f=&ring[n & UX2_RING_MASK];
    atomic_store_explicit(&f->stamp,0,memory_order_seq_cst);
    atomic_store_explicit(&f->left,ux2_float_bits(l),memory_order_seq_cst);
    atomic_store_explicit(&f->right,ux2_float_bits(r),memory_order_seq_cst);
    atomic_store_explicit(&f->stamp,n+1,memory_order_seq_cst);
}
static inline bool ux2_frame_read(const UX2Frame *ring,uint64_t n,float *l,float *r) {
    const UX2Frame *f=&ring[n & UX2_RING_MASK];
    uint64_t a=atomic_load_explicit(&f->stamp,memory_order_seq_cst);
    uint32_t x=atomic_load_explicit(&f->left,memory_order_seq_cst);
    uint32_t y=atomic_load_explicit(&f->right,memory_order_seq_cst);
    uint64_t b=atomic_load_explicit(&f->stamp,memory_order_seq_cst);
    if(a!=n+1 || b!=a) { *l=*r=0; return false; }
    *l=ux2_bits_float(x); *r=ux2_bits_float(y); return true;
}
#endif
