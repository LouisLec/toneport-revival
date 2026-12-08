// SPDX-License-Identifier: MIT
// Core Audio AudioServerPlugIn for the independently implemented UX2 service.
// Hardware I/O lives in the service. No HAL client API calls are made here.
#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreAudio/AudioHardware.h>
#include <CoreFoundation/CFPlugInCOM.h>
#include <dispatch/dispatch.h>
#include <xpc/xpc.h>
#include <mach/mach_time.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include "../include/UX2Shared.h"

enum { BOX=2, DEVICE=3, INPUT=4, OUTPUT=5, PERIOD=512, INPUT_SAFETY=1024,
       OUTPUT_SAFETY=4096, MAX_CLIENTS=128, MAX_IO=8192 };
static AudioServerPlugInDriverInterface gInterface;
static AudioServerPlugInDriverInterface *gInterfacePointer=&gInterface;
static AudioServerPlugInDriverRef gDriver=&gInterfacePointer;
static AudioServerPlugInHostRef gHost;
static _Atomic unsigned gReferences=1, gRunning=0;
static _Atomic(UX2Shared *) gMemory=NULL;
static _Atomic bool gAttached=false, gAlive=false;
static _Atomic uint64_t gMappingSerial=1;
static _Atomic bool gInputActive=true, gOutputActive=true;
static double gTicksPerFrame;
static pthread_mutex_t gClientMutex=PTHREAD_MUTEX_INITIALIZER;
static UInt32 gClients[MAX_CLIENTS];
static bool gClientUsed[MAX_CLIENTS];
#ifndef UX2_HAL_TEST
static dispatch_queue_t gQueue;
static xpc_connection_t gConnection;
static dispatch_source_t gTimer;
static bool gAttachPending;
static uint64_t gConnectionEpoch;
#endif
static bool object_valid(AudioObjectID o) { return o>=kAudioObjectPlugInObject && o<=OUTPUT; }
static bool driver_valid(AudioServerPlugInDriverRef d) { return d==gDriver; }
static AudioClassID object_class(AudioObjectID o) {
    switch(o) { case kAudioObjectPlugInObject:return kAudioPlugInClassID;
        case BOX:return kAudioBoxClassID; case DEVICE:return kAudioDeviceClassID;
        case INPUT:case OUTPUT:return kAudioStreamClassID; default:return 0; }
}
static AudioStreamBasicDescription format(void) {
    return (AudioStreamBasicDescription){.mSampleRate=UX2_RATE,.mFormatID=kAudioFormatLinearPCM,
        .mFormatFlags=kAudioFormatFlagsNativeFloatPacked,.mBytesPerPacket=8,.mFramesPerPacket=1,
        .mBytesPerFrame=8,.mChannelsPerFrame=2,.mBitsPerChannel=32};
}
static bool format_equal(const AudioStreamBasicDescription *f) {
    AudioStreamBasicDescription a=format();
    return f->mSampleRate==a.mSampleRate && f->mFormatID==a.mFormatID &&
        f->mFormatFlags==a.mFormatFlags && f->mBytesPerPacket==8 && f->mFramesPerPacket==1 &&
        f->mBytesPerFrame==8 && f->mChannelsPerFrame==2 && f->mBitsPerChannel==32;
}
static bool mapping_valid(const UX2Shared *m,size_t bytes) {
    return m && bytes>=sizeof(*m) && m->magic==UX2_MAGIC && m->abi==UX2_ABI &&
        m->rate==UX2_RATE && m->capacity==UX2_RING_FRAMES &&
        atomic_is_lock_free(&m->generation) && atomic_is_lock_free(&m->input[0].stamp) &&
        atomic_is_lock_free(&m->input[0].left);
}
static void notify(AudioObjectID o,AudioObjectPropertySelector selector) {
    if(gHost) { AudioObjectPropertyAddress a={selector,kAudioObjectPropertyScopeGlobal,kAudioObjectPropertyElementMain};
        gHost->PropertiesChanged(gHost,o,1,&a); }
}
static void refresh_alive(void) {
    UX2Shared *m=atomic_load_explicit(&gMemory,memory_order_acquire);
    bool alive=atomic_load(&gAttached) && m && atomic_load_explicit(&m->connected,memory_order_acquire);
    if(atomic_exchange(&gAlive,alive)!=alive) notify(DEVICE,kAudioDevicePropertyDeviceIsAlive);
}
#ifndef UX2_HAL_TEST
static void attach(void) {
    if(!gConnection || gAttachPending || atomic_load(&gAttached)) return;
    gAttachPending=true;
    uint64_t epoch=gConnectionEpoch;
    xpc_object_t request=xpc_dictionary_create(NULL,NULL,0);
    xpc_dictionary_set_string(request,"op","attach");
    xpc_connection_send_message_with_reply(gConnection,request,gQueue,^(xpc_object_t reply) {
        if(epoch!=gConnectionEpoch) return;
        gAttachPending=false;
        if(xpc_get_type(reply)!=XPC_TYPE_DICTIONARY || !xpc_dictionary_get_bool(reply,"ok") ||
            xpc_dictionary_get_uint64(reply,"abi")!=UX2_ABI) return;
        xpc_object_t memory=xpc_dictionary_get_value(reply,"memory");
        if(!memory || xpc_get_type(memory)!=XPC_TYPE_SHMEM) return;
        void *address=NULL; size_t length=xpc_shmem_map(memory,&address);
        if(!mapping_valid(address,length)) {
            if(address && length) mach_vm_deallocate(mach_task_self(),(mach_vm_address_t)address,length);
            return;
        }
        // Mappings are intentionally never unmapped after publication: a realtime
        // call can still hold an older pointer during service reconnection.
        atomic_store_explicit(&gMemory,address,memory_order_release);
        atomic_fetch_add(&gMappingSerial,1);
        atomic_store(&((UX2Shared *)address)->running_clients,atomic_load(&gRunning));
        atomic_store(&gAttached,true); refresh_alive();
    });
    xpc_release(request);
}
static void connect_service(void) {
    if(gConnection) return;
    gConnection=xpc_connection_create_mach_service(UX2_MACH_SERVICE,gQueue,XPC_CONNECTION_MACH_SERVICE_PRIVILEGED);
    if(!gConnection) return;
    xpc_connection_set_event_handler(gConnection,^(xpc_object_t event) {
        if(xpc_get_type(event)==XPC_TYPE_ERROR) {
            atomic_store(&gAttached,false); refresh_alive(); gAttachPending=false; ++gConnectionEpoch;
            if(event==XPC_ERROR_CONNECTION_INVALID) {
                xpc_connection_t old=gConnection; gConnection=NULL; xpc_release(old);
            }
        }
    });
    xpc_connection_resume(gConnection); attach();
}
#endif

typedef struct { unsigned char bytes[256]; UInt32 size; bool cf,settable,array; } Property;
static void value(Property *p,const void *v,size_t n) { p->size=(UInt32)n; if(n) memcpy(p->bytes,v,n); }
static void u32(Property *p,UInt32 v) { value(p,&v,sizeof v); }
static void string(Property *p,CFStringRef s) { value(p,&s,sizeof s); p->cf=true; }
static void object_list(Property *p,const AudioObjectID *ids,size_t count,UInt32 qsize,const void *q) {
    p->array=true;
    for(size_t i=0;i<count;++i) {
        bool match=qsize==0;
        if(q && qsize%sizeof(AudioClassID)==0) for(size_t j=0;j<qsize/sizeof(AudioClassID);++j) {
            AudioClassID cls; memcpy(&cls,(const char*)q+j*sizeof cls,sizeof cls);
            if(cls==kAudioObjectClassID || cls==object_class(ids[i])) match=true;
        }
        if(match) { memcpy(p->bytes+p->size,&ids[i],sizeof ids[i]); p->size+=sizeof ids[i]; }
    }
}
static OSStatus property(AudioObjectID o,const AudioObjectPropertyAddress *a,UInt32 qs,const void *q,Property *p) {
    memset(p,0,sizeof *p);
    if(!object_valid(o)) return kAudioHardwareBadObjectError;
    if(!a) return kAudioHardwareIllegalOperationError;
    if(a->mElement!=kAudioObjectPropertyElementMain) return kAudioHardwareUnknownPropertyError;
    bool global=a->mScope==kAudioObjectPropertyScopeGlobal;
    bool input=a->mScope==kAudioObjectPropertyScopeInput;
    bool output=a->mScope==kAudioObjectPropertyScopeOutput;
    if(!global && !(o==DEVICE && (input||output))) return kAudioHardwareUnknownPropertyError;
    if(global) switch(a->mSelector) {
        case kAudioObjectPropertyBaseClass:u32(p,kAudioObjectClassID);return noErr;
        case kAudioObjectPropertyClass:u32(p,object_class(o));return noErr;
        case kAudioObjectPropertyOwner:u32(p,o==kAudioObjectPlugInObject? kAudioObjectUnknown :
            (o==INPUT||o==OUTPUT? DEVICE:kAudioObjectPlugInObject));return noErr;
        case kAudioObjectPropertyName:string(p,o==INPUT?CFSTR("UX2 Input"):o==OUTPUT?CFSTR("UX2 Output"):
            o==BOX?CFSTR("TonePort UX2 Revival USB"):CFSTR("TonePort UX2 Revival"));return noErr;
        case kAudioObjectPropertyManufacturer:string(p,CFSTR("TonePort Revival"));return noErr;
        case kAudioObjectPropertyModelName:string(p,CFSTR("TonePort UX2"));return noErr;
        case kAudioObjectPropertyOwnedObjects: {
            if(qs && (!q || qs%sizeof(AudioClassID))) return kAudioHardwareBadPropertySizeError;
            AudioObjectID ids[2]; size_t n=0;
            if(o==kAudioObjectPlugInObject) { ids[n++]=BOX;ids[n++]=DEVICE; }
            else if(o==DEVICE) { ids[n++]=INPUT;ids[n++]=OUTPUT; }
            object_list(p,ids,n,qs,q);return noErr;
        }
        default:break;
    }
    if(o==kAudioObjectPlugInObject && global) switch(a->mSelector) {
        case kAudioPlugInPropertyBundleID:string(p,CFSTR("io.toneport.revival.driver"));return noErr;
        case kAudioPlugInPropertyResourceBundle:string(p,CFSTR(""));return noErr;
        case kAudioPlugInPropertyDeviceList:u32(p,DEVICE);p->array=true;return noErr;
        case kAudioPlugInPropertyBoxList:u32(p,BOX);p->array=true;return noErr;
        case kAudioPlugInPropertyClockDeviceList:p->array=true;return noErr;
        case kAudioPlugInPropertyTranslateUIDToDevice:
        case kAudioPlugInPropertyTranslateUIDToBox: {
            if(qs!=sizeof(CFStringRef)||!q) return kAudioHardwareBadPropertySizeError;
            CFStringRef uid;memcpy(&uid,q,sizeof uid);
            bool box=a->mSelector==kAudioPlugInPropertyTranslateUIDToBox;
            u32(p,uid && CFGetTypeID(uid)==CFStringGetTypeID() &&
                CFEqual(uid,box?CFSTR("io.toneport.revival.box"):CFSTR("io.toneport.revival.ux2"))?
                (box?BOX:DEVICE):kAudioObjectUnknown);return noErr;
        }
        default:break;
    }
    if(o==BOX && global) switch(a->mSelector) {
        case kAudioBoxPropertyBoxUID:string(p,CFSTR("io.toneport.revival.box"));return noErr;
        case kAudioBoxPropertyTransportType:u32(p,kAudioDeviceTransportTypeUSB);return noErr;
        case kAudioBoxPropertyHasAudio:case kAudioBoxPropertyAcquired:u32(p,1);return noErr;
        case kAudioBoxPropertyHasVideo:case kAudioBoxPropertyHasMIDI:
        case kAudioBoxPropertyIsProtected:case kAudioBoxPropertyAcquisitionFailed:u32(p,0);return noErr;
        case kAudioBoxPropertyDeviceList:u32(p,DEVICE);p->array=true;return noErr;
        case kAudioBoxPropertyClockDeviceList:p->array=true;return noErr;
        case kAudioObjectPropertyIdentify:u32(p,0);return noErr;
        case kAudioObjectPropertyFirmwareVersion:string(p,CFSTR("1"));return noErr;
        default:break;
    }
    if(o==DEVICE) {
        if(input||output) switch(a->mSelector) {
            case kAudioDevicePropertyDeviceCanBeDefaultDevice:
            case kAudioDevicePropertyDeviceCanBeDefaultSystemDevice:u32(p,1);return noErr;
            case kAudioDevicePropertyLatency:u32(p,0);return noErr;
            case kAudioDevicePropertySafetyOffset:u32(p,input?INPUT_SAFETY:OUTPUT_SAFETY);return noErr;
            case kAudioDevicePropertyPreferredChannelsForStereo: { UInt32 v[2]={1,2};value(p,v,sizeof v);return noErr; }
            case kAudioDevicePropertyPreferredChannelLayout: {
                AudioChannelLayout l={.mChannelLayoutTag=kAudioChannelLayoutTag_Stereo};
                value(p,&l,offsetof(AudioChannelLayout,mChannelDescriptions));return noErr;
            }
            case kAudioDevicePropertyStreams:u32(p,input?INPUT:OUTPUT);p->array=true;return noErr;
            case kAudioDevicePropertyStreamConfiguration: {
                AudioBufferList b={.mNumberBuffers=1,.mBuffers={{.mNumberChannels=2,.mDataByteSize=0,.mData=NULL}}};
                value(p,&b,sizeof b);return noErr;
            }
            case kAudioObjectPropertyOwnedObjects: { AudioObjectID id=input?INPUT:OUTPUT;
                if(qs&&(!q||qs%sizeof(AudioClassID))) return kAudioHardwareBadPropertySizeError;
                object_list(p,&id,1,qs,q);return noErr; }
            case kAudioObjectPropertyControlList:p->array=true;return noErr;
            default:break;
        }
        if(global) switch(a->mSelector) {
            case kAudioDevicePropertyDeviceUID:string(p,CFSTR("io.toneport.revival.ux2"));return noErr;
            case kAudioDevicePropertyModelUID:string(p,CFSTR("io.toneport.revival.model.ux2"));return noErr;
            case kAudioDevicePropertyTransportType:u32(p,kAudioDeviceTransportTypeUSB);return noErr;
            case kAudioDevicePropertyRelatedDevices:u32(p,DEVICE);p->array=true;return noErr;
            case kAudioDevicePropertyClockDomain:u32(p,0);return noErr;
            case kAudioDevicePropertyDeviceIsAlive:u32(p,atomic_load(&gAlive));return noErr;
            case kAudioDevicePropertyDeviceIsRunning:u32(p,atomic_load(&gRunning)>0);return noErr;
            case kAudioDevicePropertyIsHidden:u32(p,0);return noErr;
            case kAudioDevicePropertyZeroTimeStampPeriod:u32(p,PERIOD);return noErr;
            case kAudioDevicePropertyClockIsStable:u32(p,1);return noErr;
            case kAudioDevicePropertyStreams: { AudioObjectID v[2]={INPUT,OUTPUT};value(p,v,sizeof v);p->array=true;return noErr; }
            case kAudioObjectPropertyControlList:p->array=true;return noErr;
            case kAudioDevicePropertyNominalSampleRate: { Float64 rate=UX2_RATE;value(p,&rate,sizeof rate);p->settable=true;return noErr; }
            case kAudioDevicePropertyAvailableNominalSampleRates: { AudioValueRange r={UX2_RATE,UX2_RATE};value(p,&r,sizeof r);return noErr; }
            case kAudioDevicePropertyBufferFrameSize:u32(p,PERIOD);p->settable=true;return noErr;
            case kAudioDevicePropertyBufferFrameSizeRange: { AudioValueRange r={PERIOD,PERIOD};value(p,&r,sizeof r);return noErr; }
            default:break;
        }
    }
    if((o==INPUT||o==OUTPUT)&&global) switch(a->mSelector) {
        case kAudioStreamPropertyIsActive:u32(p,atomic_load(o==INPUT?&gInputActive:&gOutputActive));p->settable=true;return noErr;
        case kAudioStreamPropertyDirection:u32(p,o==INPUT);return noErr;
        case kAudioStreamPropertyTerminalType:u32(p,o==INPUT?kAudioStreamTerminalTypeMicrophone:kAudioStreamTerminalTypeLine);return noErr;
        case kAudioStreamPropertyStartingChannel:u32(p,1);return noErr;
        case kAudioStreamPropertyLatency:u32(p,0);return noErr;
        case kAudioStreamPropertyVirtualFormat:case kAudioStreamPropertyPhysicalFormat: {
            AudioStreamBasicDescription f=format();value(p,&f,sizeof f);p->settable=true;return noErr; }
        case kAudioStreamPropertyAvailableVirtualFormats:case kAudioStreamPropertyAvailablePhysicalFormats: {
            AudioStreamRangedDescription r={.mFormat=format(),.mSampleRateRange={UX2_RATE,UX2_RATE}};value(p,&r,sizeof r);return noErr; }
        default:break;
    }
    return kAudioHardwareUnknownPropertyError;
}
static HRESULT query(void *driver,REFIID uuid,LPVOID *out) {
    if(driver!=gDriver || !out) return E_POINTER; *out=NULL;
    CFUUIDRef id=CFUUIDCreateFromUUIDBytes(NULL,uuid); if(!id) return E_NOINTERFACE;
    bool ok=CFEqual(id,IUnknownUUID)||CFEqual(id,kAudioServerPlugInDriverInterfaceUUID);CFRelease(id);
    if(!ok)return E_NOINTERFACE;atomic_fetch_add(&gReferences,1);*out=gDriver;return S_OK;
}
static ULONG addref(void *d) { return d==gDriver?atomic_fetch_add(&gReferences,1)+1:0; }
static ULONG release(void *d) {
    if(d!=gDriver)return 0; unsigned old=atomic_load(&gReferences);
    while(old && !atomic_compare_exchange_weak(&gReferences,&old,old-1)){}return old?old-1:0;
}
static OSStatus initialize(AudioServerPlugInDriverRef d,AudioServerPlugInHostRef host) {
    if(!driver_valid(d)||!host)return kAudioHardwareIllegalOperationError;
    gHost=host;mach_timebase_info_data_t t;mach_timebase_info(&t);
    gTicksPerFrame=(1e9*(double)t.denom)/(UX2_RATE*(double)t.numer);
#ifndef UX2_HAL_TEST
    static dispatch_once_t once;
    dispatch_once(&once,^{
        gQueue=dispatch_queue_create("io.toneport.revival.hal",DISPATCH_QUEUE_SERIAL);
        gTimer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,gQueue);
        dispatch_source_set_timer(gTimer,dispatch_time(DISPATCH_TIME_NOW,0),NSEC_PER_SEC/4,NSEC_PER_MSEC*20);
        dispatch_source_set_event_handler(gTimer,^{connect_service();attach();refresh_alive();});
        dispatch_resume(gTimer);
    });
#endif
    return noErr;
}
static OSStatus create(AudioServerPlugInDriverRef d,CFDictionaryRef desc,const AudioServerPlugInClientInfo *c,AudioObjectID *o) {
    (void)d;(void)desc;(void)c;if(o)*o=kAudioObjectUnknown;return kAudioHardwareUnsupportedOperationError;
}
static OSStatus destroy(AudioServerPlugInDriverRef d,AudioObjectID o) { (void)d;(void)o;return kAudioHardwareUnsupportedOperationError; }
static OSStatus client(AudioServerPlugInDriverRef d,AudioObjectID o,const AudioServerPlugInClientInfo *c) {
    return driver_valid(d)&&o==DEVICE&&c?noErr:kAudioHardwareBadObjectError;
}
static OSStatus change(AudioServerPlugInDriverRef d,AudioObjectID o,UInt64 action,void *info) {
    (void)action;(void)info;return driver_valid(d)&&o==DEVICE?noErr:kAudioHardwareBadObjectError;
}
static Boolean has(AudioServerPlugInDriverRef d,AudioObjectID o,pid_t pid,const AudioObjectPropertyAddress *a) {
    (void)pid;Property p;
    // UID translations exist regardless of whether a qualifier was supplied for this query.
    CFStringRef uid=CFSTR("");
    bool translated=a&&(a->mSelector==kAudioPlugInPropertyTranslateUIDToDevice||a->mSelector==kAudioPlugInPropertyTranslateUIDToBox);
    return driver_valid(d)&&property(o,a,translated?sizeof uid:0,translated?&uid:NULL,&p)==noErr;
}
static OSStatus settable(AudioServerPlugInDriverRef d,AudioObjectID o,pid_t pid,const AudioObjectPropertyAddress *a,Boolean *out) {
    (void)pid;if(!out||!driver_valid(d))return kAudioHardwareIllegalOperationError;
    Property p;CFStringRef uid=CFSTR("");bool tr=a&&(a->mSelector==kAudioPlugInPropertyTranslateUIDToDevice||a->mSelector==kAudioPlugInPropertyTranslateUIDToBox);
    OSStatus e=property(o,a,tr?sizeof uid:0,tr?&uid:NULL,&p);if(!e)*out=p.settable;return e;
}
static OSStatus size(AudioServerPlugInDriverRef d,AudioObjectID o,pid_t pid,const AudioObjectPropertyAddress *a,UInt32 qs,const void *q,UInt32 *out) {
    (void)pid;if(!out||!driver_valid(d))return kAudioHardwareIllegalOperationError;
    Property p;OSStatus e=property(o,a,qs,q,&p);if(!e)*out=p.size;return e;
}
static OSStatus get(AudioServerPlugInDriverRef d,AudioObjectID o,pid_t pid,const AudioObjectPropertyAddress *a,UInt32 qs,const void *q,UInt32 n,UInt32 *actual,void *out) {
    (void)pid;if(!actual||!driver_valid(d))return kAudioHardwareIllegalOperationError;*actual=0;
    Property p;OSStatus e=property(o,a,qs,q,&p);if(e)return e;
    UInt32 copy=p.size;
    if(p.array) { if(copy>n)copy=n-(n%sizeof(AudioObjectID)); }
    else if(n<copy)return kAudioHardwareBadPropertySizeError;
    if(copy&&!out)return kAudioHardwareIllegalOperationError;
    if(p.cf){CFStringRef s;memcpy(&s,p.bytes,sizeof s);CFRetain(s);}
    if(copy)memcpy(out,p.bytes,copy);*actual=copy;return noErr;
}
static OSStatus set(AudioServerPlugInDriverRef d,AudioObjectID o,pid_t pid,const AudioObjectPropertyAddress *a,UInt32 qs,const void *q,UInt32 n,const void *in) {
    (void)pid;if(!driver_valid(d)||!in)return kAudioHardwareIllegalOperationError;
    Property p;OSStatus e=property(o,a,qs,q,&p);if(e)return e;
    if(!p.settable)return kAudioHardwareUnsupportedOperationError;
    if(n!=p.size)return kAudioHardwareBadPropertySizeError;
    if(a->mSelector==kAudioDevicePropertyNominalSampleRate) {Float64 v;memcpy(&v,in,sizeof v);return v==UX2_RATE?noErr:kAudioHardwareUnsupportedOperationError;}
    if(a->mSelector==kAudioDevicePropertyBufferFrameSize) {UInt32 v;memcpy(&v,in,sizeof v);return v==PERIOD?noErr:kAudioHardwareUnsupportedOperationError;}
    if(a->mSelector==kAudioStreamPropertyIsActive) {UInt32 v;memcpy(&v,in,sizeof v);if(v>1)return kAudioHardwareIllegalOperationError;
        _Atomic bool *active=o==INPUT?&gInputActive:&gOutputActive;
        if(atomic_exchange(active,v!=0)!=(v!=0))notify(o,a->mSelector);return noErr;}
    if(a->mSelector==kAudioStreamPropertyVirtualFormat||a->mSelector==kAudioStreamPropertyPhysicalFormat) {
        AudioStreamBasicDescription f;memcpy(&f,in,sizeof f);return format_equal(&f)?noErr:kAudioDeviceUnsupportedFormatError;}
    return kAudioHardwareUnsupportedOperationError;
}
static OSStatus start(AudioServerPlugInDriverRef d,AudioObjectID o,UInt32 clientID) {
    if(!driver_valid(d)||o!=DEVICE)return kAudioHardwareBadObjectError;
    if(!atomic_load(&gAlive))return kAudioHardwareNotRunningError;
    pthread_mutex_lock(&gClientMutex);int freeSlot=-1;
    for(unsigned i=0;i<MAX_CLIENTS;++i) {if(gClientUsed[i]&&gClients[i]==clientID){pthread_mutex_unlock(&gClientMutex);return noErr;}if(!gClientUsed[i]&&freeSlot<0)freeSlot=(int)i;}
    if(freeSlot<0){pthread_mutex_unlock(&gClientMutex);return kAudioHardwareIllegalOperationError;}
    gClientUsed[freeSlot]=true;gClients[freeSlot]=clientID;
    unsigned n=atomic_fetch_add(&gRunning,1)+1;UX2Shared *m=atomic_load(&gMemory);if(m)atomic_store(&m->running_clients,n);
    pthread_mutex_unlock(&gClientMutex);if(n==1)notify(DEVICE,kAudioDevicePropertyDeviceIsRunning);return noErr;
}
static OSStatus stop(AudioServerPlugInDriverRef d,AudioObjectID o,UInt32 clientID) {
    if(!driver_valid(d)||o!=DEVICE)return kAudioHardwareBadObjectError;
    pthread_mutex_lock(&gClientMutex);unsigned n=atomic_load(&gRunning);bool removed=false;
    for(unsigned i=0;i<MAX_CLIENTS;++i)if(gClientUsed[i]&&gClients[i]==clientID){gClientUsed[i]=false;n=atomic_fetch_sub(&gRunning,1)-1;removed=true;break;}
    UX2Shared *m=atomic_load(&gMemory);if(m)atomic_store(&m->running_clients,n);
    pthread_mutex_unlock(&gClientMutex);if(removed&&!n)notify(DEVICE,kAudioDevicePropertyDeviceIsRunning);return noErr;
}
static bool snapshot(UX2Shared *m,uint64_t *frame,uint64_t *host,uint64_t *generation) {
    for(unsigned i=0;i<8;++i) {
        uint64_t g=atomic_load_explicit(&m->generation,memory_order_acquire);
        uint64_t a=atomic_load_explicit(&m->clock_seq,memory_order_seq_cst);if(a&1)continue;
        uint64_t f=atomic_load_explicit(&m->clock_frame,memory_order_seq_cst);
        uint64_t h=atomic_load_explicit(&m->clock_host,memory_order_seq_cst);
        atomic_thread_fence(memory_order_acquire);
        uint64_t b=atomic_load_explicit(&m->clock_seq,memory_order_seq_cst);
        if(a==b && atomic_load_explicit(&m->generation,memory_order_acquire)==g && h) {*frame=f;*host=h;*generation=g;return true;}
    }return false;
}
static OSStatus timestamp(AudioServerPlugInDriverRef d,AudioObjectID o,UInt32 c,Float64 *sample,UInt64 *host,UInt64 *seed) {
    (void)c;if(!driver_valid(d)||o!=DEVICE)return kAudioHardwareBadObjectError;
    if(!sample||!host||!seed)return kAudioHardwareIllegalOperationError;
    uint64_t serial=atomic_load(&gMappingSerial);
    UX2Shared *m=atomic_load_explicit(&gMemory,memory_order_acquire);uint64_t f,h,g;
    if(!atomic_load(&gAttached)||!m||!atomic_load(&m->connected)||!snapshot(m,&f,&h,&g))return kAudioHardwareNotRunningError;
    if(serial!=atomic_load(&gMappingSerial)||m!=atomic_load(&gMemory)||!atomic_load(&gAttached)||!atomic_load(&m->connected))
        return kAudioHardwareNotRunningError;
    uint64_t boundary=f/PERIOD*PERIOD;double delta=(double)(f-boundary)*gTicksPerFrame;
    *sample=(Float64)boundary;*host=h>(uint64_t)delta?h-(uint64_t)delta:0;
    *seed=(serial<<32)^g;return noErr;
}
static OSStatus will(AudioServerPlugInDriverRef d,AudioObjectID o,UInt32 c,UInt32 operation,Boolean *yes,Boolean *inPlace) {
    (void)c;if(!driver_valid(d)||o!=DEVICE)return kAudioHardwareBadObjectError;
    if(!yes||!inPlace)return kAudioHardwareIllegalOperationError;
    *yes=operation==kAudioServerPlugInIOOperationReadInput||operation==kAudioServerPlugInIOOperationWriteMix;*inPlace=true;return noErr;
}
static OSStatus beginend(AudioServerPlugInDriverRef d,AudioObjectID o,UInt32 c,UInt32 op,UInt32 frames,const AudioServerPlugInIOCycleInfo *info) {
    (void)c;(void)op;(void)frames;(void)info;return driver_valid(d)&&o==DEVICE?noErr:kAudioHardwareBadObjectError;
}
static OSStatus io(AudioServerPlugInDriverRef d,AudioObjectID o,AudioObjectID stream,UInt32 clientID,UInt32 op,UInt32 frames,const AudioServerPlugInIOCycleInfo *info,void *buffer,void *secondary) {
    (void)clientID;(void)secondary;
    if(!driver_valid(d)||o!=DEVICE)return kAudioHardwareBadObjectError;
    bool input=op==kAudioServerPlugInIOOperationReadInput;
    if(!input&&op!=kAudioServerPlugInIOOperationWriteMix)return kAudioHardwareUnsupportedOperationError;
    if(stream!=(input?INPUT:OUTPUT))return kAudioHardwareBadObjectError;
    if(!info||(!buffer&&frames)||frames>MAX_IO)return kAudioHardwareIllegalOperationError;
    float *pcm=buffer;if(!frames)return noErr;
    const AudioTimeStamp *time=input?&info->mInputTime:&info->mOutputTime;
    if(!(time->mFlags&kAudioTimeStampSampleTimeValid)||!isfinite(time->mSampleTime)||
        time->mSampleTime<0 || time->mSampleTime>9007199254732800.0) {
        if(input)memset(pcm,0,(size_t)frames*8);return noErr;
    }
    uint64_t serial=atomic_load(&gMappingSerial);
    UX2Shared *m=atomic_load_explicit(&gMemory,memory_order_acquire);
    if(!m||!atomic_load(&gAttached)||!atomic_load_explicit(&m->connected,memory_order_acquire)||
        !atomic_load(input?&gInputActive:&gOutputActive)) {if(input)memset(pcm,0,(size_t)frames*8);return noErr;}
    uint64_t generation=atomic_load_explicit(&m->generation,memory_order_acquire);
    uint64_t first=(uint64_t)time->mSampleTime;
    for(UInt32 i=0;i<frames;++i) {
        if(input) ux2_frame_read(m->input,first+i,&pcm[2*i],&pcm[2*i+1]);
        else {float l=pcm[2*i],r=pcm[2*i+1];
            if(!isfinite(l))l=0;if(!isfinite(r))r=0;
            ux2_frame_write(m->output,first+i,fmaxf(-1,fminf(1,l)),fmaxf(-1,fminf(1,r)));}
    }
    if(input&&(generation!=atomic_load_explicit(&m->generation,memory_order_acquire)||!atomic_load(&m->connected)||
        serial!=atomic_load(&gMappingSerial)||m!=atomic_load(&gMemory)||!atomic_load(&gAttached)))
        memset(pcm,0,(size_t)frames*8);
    return noErr;
}
static AudioServerPlugInDriverInterface gInterface={
    ._reserved=NULL,.QueryInterface=query,.AddRef=addref,.Release=release,.Initialize=initialize,
    .CreateDevice=create,.DestroyDevice=destroy,.AddDeviceClient=client,.RemoveDeviceClient=client,
    .PerformDeviceConfigurationChange=change,.AbortDeviceConfigurationChange=change,
    .HasProperty=has,.IsPropertySettable=settable,.GetPropertyDataSize=size,.GetPropertyData=get,.SetPropertyData=set,
    .StartIO=start,.StopIO=stop,.GetZeroTimeStamp=timestamp,.WillDoIOOperation=will,
    .BeginIOOperation=beginend,.DoIOOperation=io,.EndIOOperation=beginend
};
__attribute__((visibility("default"))) void *UX2HALFactory(CFAllocatorRef allocator,CFUUIDRef type) {
    (void)allocator;if(!type||!CFEqual(type,kAudioServerPlugInTypeUUID))return NULL;return gDriver;
}
