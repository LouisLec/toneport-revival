// In-process HAL contract tests, independent of hardware and coreaudiod.
#define UX2_HAL_TEST 1
#include "../driver/UX2HAL.c"
#include <assert.h>
#include <stdio.h>
static unsigned notifications;
static OSStatus changed(AudioServerPlugInHostRef h,AudioObjectID o,UInt32 n,const AudioObjectPropertyAddress *a) {
    (void)h;assert(object_valid(o));assert(n&&a);++notifications;return noErr;
}
static AudioObjectPropertyAddress address(UInt32 selector,UInt32 scope) {
    return (AudioObjectPropertyAddress){selector,scope,kAudioObjectPropertyElementMain};
}
static void property_tests(void) {
    struct { AudioObjectID object; UInt32 selector,scope,bytes; } cases[]={
        {1,kAudioObjectPropertyOwnedObjects,kAudioObjectPropertyScopeGlobal,8},
        {1,kAudioPlugInPropertyDeviceList,kAudioObjectPropertyScopeGlobal,4},
        {1,kAudioPlugInPropertyBoxList,kAudioObjectPropertyScopeGlobal,4},
        {2,kAudioBoxPropertyAcquired,kAudioObjectPropertyScopeGlobal,4},
        {2,kAudioBoxPropertyDeviceList,kAudioObjectPropertyScopeGlobal,4},
        {3,kAudioDevicePropertyStreams,kAudioObjectPropertyScopeGlobal,8},
        {3,kAudioDevicePropertyStreams,kAudioObjectPropertyScopeInput,4},
        {3,kAudioDevicePropertyStreams,kAudioObjectPropertyScopeOutput,4},
        {3,kAudioDevicePropertyStreamConfiguration,kAudioObjectPropertyScopeInput,sizeof(AudioBufferList)},
        {3,kAudioDevicePropertyNominalSampleRate,kAudioObjectPropertyScopeGlobal,8},
        {3,kAudioDevicePropertyAvailableNominalSampleRates,kAudioObjectPropertyScopeGlobal,sizeof(AudioValueRange)},
        {3,kAudioDevicePropertyPreferredChannelLayout,kAudioObjectPropertyScopeOutput,offsetof(AudioChannelLayout,mChannelDescriptions)},
        {4,kAudioStreamPropertyVirtualFormat,kAudioObjectPropertyScopeGlobal,sizeof(AudioStreamBasicDescription)},
        {5,kAudioStreamPropertyAvailablePhysicalFormats,kAudioObjectPropertyScopeGlobal,sizeof(AudioStreamRangedDescription)},
    };
    for(size_t i=0;i<sizeof cases/sizeof cases[0];++i) {
        AudioObjectPropertyAddress a=address(cases[i].selector,cases[i].scope);UInt32 bytes=0,actual=0;
        assert(has(gDriver,cases[i].object,0,&a));
        assert(size(gDriver,cases[i].object,0,&a,0,NULL,&bytes)==noErr&&bytes==cases[i].bytes);
        unsigned char data[256]={0};
        assert(get(gDriver,cases[i].object,0,&a,0,NULL,sizeof data,&actual,data)==noErr&&actual==bytes);
    }
    AudioObjectPropertyAddress a=address(kAudioDevicePropertyNominalSampleRate,kAudioObjectPropertyScopeInput);
    assert(!has(gDriver,DEVICE,0,&a));UInt32 bytes=99;
    assert(size(gDriver,DEVICE,0,&a,0,NULL,&bytes)==kAudioHardwareUnknownPropertyError);
    a=address(kAudioStreamPropertyDirection,kAudioObjectPropertyScopeOutput);
    assert(!has(gDriver,INPUT,0,&a));
    a=address(kAudioObjectPropertyName,kAudioObjectPropertyScopeGlobal);a.mElement=7;
    assert(!has(gDriver,DEVICE,0,&a));
    a=address('nope',kAudioObjectPropertyScopeGlobal);
    assert(!has(gDriver,DEVICE,0,&a));
    assert(size(gDriver,999,0,&a,0,NULL,&bytes)==kAudioHardwareBadObjectError);
    a=address(kAudioDevicePropertyNominalSampleRate,kAudioObjectPropertyScopeGlobal);
    unsigned char data[32]={0};UInt32 actual=99;
    assert(get(gDriver,DEVICE,0,&a,0,NULL,1,&actual,data)==kAudioHardwareBadPropertySizeError&&actual==0);
    assert(get(gDriver,DEVICE,0,&a,0,NULL,8,&actual,NULL)==kAudioHardwareIllegalOperationError);
    Float64 rate=48000;
    assert(set(gDriver,DEVICE,0,&a,0,NULL,sizeof rate,&rate)==kAudioHardwareUnsupportedOperationError);
    rate=44100;assert(set(gDriver,DEVICE,0,&a,0,NULL,sizeof rate,&rate)==noErr);
    a=address(kAudioObjectPropertyOwnedObjects,kAudioObjectPropertyScopeGlobal);
    AudioClassID qualifier=kAudioStreamClassID;AudioObjectID ids[2];
    assert(get(gDriver,DEVICE,0,&a,sizeof qualifier,&qualifier,sizeof ids,&actual,ids)==noErr&&actual==8&&ids[0]==INPUT&&ids[1]==OUTPUT);
    qualifier=kAudioBoxClassID;
    assert(size(gDriver,DEVICE,0,&a,sizeof qualifier,&qualifier,&bytes)==noErr&&bytes==0);
    assert(size(gDriver,DEVICE,0,&a,1,&qualifier,&bytes)==kAudioHardwareBadPropertySizeError);
    a=address(kAudioPlugInPropertyDeviceList,kAudioObjectPropertyScopeGlobal);
    assert(get(gDriver,1,0,&a,0,NULL,0,&actual,NULL)==noErr&&actual==0);
    a=address(kAudioObjectPropertyName,kAudioObjectPropertyScopeGlobal);CFStringRef name=NULL;
    assert(get(gDriver,DEVICE,0,&a,0,NULL,sizeof name,&actual,&name)==noErr&&name);
    assert(CFEqual(name,CFSTR("TonePort UX2 Revival")));CFRelease(name);
    a=address(kAudioPlugInPropertyTranslateUIDToDevice,kAudioObjectPropertyScopeGlobal);
    assert(has(gDriver,1,0,&a));CFStringRef uid=CFSTR("io.toneport.revival.ux2");AudioObjectID id=0;
    assert(get(gDriver,1,0,&a,sizeof uid,&uid,sizeof id,&actual,&id)==noErr&&id==DEVICE);
    uid=CFSTR("missing");assert(get(gDriver,1,0,&a,sizeof uid,&uid,sizeof id,&actual,&id)==noErr&&id==0);
    assert(size(gDriver,1,0,&a,0,NULL,&bytes)==kAudioHardwareBadPropertySizeError);
    a=address(kAudioStreamPropertyPhysicalFormat,kAudioObjectPropertyScopeGlobal);
    AudioStreamBasicDescription f=format();assert(set(gDriver,INPUT,0,&a,0,NULL,sizeof f,&f)==noErr);
    f.mChannelsPerFrame=1;assert(set(gDriver,INPUT,0,&a,0,NULL,sizeof f,&f)==kAudioDeviceUnsupportedFormatError);
    a=address(kAudioDevicePropertySafetyOffset,kAudioObjectPropertyScopeOutput);UInt32 offset=0;
    assert(get(gDriver,DEVICE,0,&a,0,NULL,sizeof offset,&actual,&offset)==noErr&&offset==4096);
    assert(set(gDriver,DEVICE,0,&a,0,NULL,sizeof offset,&offset)==kAudioHardwareUnsupportedOperationError);
}
int main(void) {
    AudioServerPlugInHostInterface host={.PropertiesChanged=changed};
    assert(UX2HALFactory(NULL,kAudioServerPlugInTypeUUID)==gDriver);
    assert(UX2HALFactory(NULL,kAudioServerPlugInDriverInterfaceUUID)==NULL);
    void *found=NULL;assert(query(gDriver,CFUUIDGetUUIDBytes(kAudioServerPlugInDriverInterfaceUUID),&found)==S_OK&&found==gDriver);
    assert(initialize(gDriver,&host)==noErr);
    property_tests();
    UX2Shared *m=calloc(1,sizeof *m);assert(m);
    m->magic=UX2_MAGIC;m->abi=UX2_ABI;m->rate=UX2_RATE;m->capacity=UX2_RING_FRAMES;
    assert(mapping_valid(m,sizeof *m));assert(!mapping_valid(m,sizeof *m-1));
    m->abi=1;assert(!mapping_valid(m,sizeof *m)); // Reject the installed ABI 1 service.
    m->abi=UX2_ABI+1;assert(!mapping_valid(m,sizeof *m));m->abi=UX2_ABI;
    assert(start(gDriver,DEVICE,10)==kAudioHardwareNotRunningError);
    atomic_store(&gMemory,m);atomic_store(&gAttached,true);atomic_store(&m->generation,7);
    atomic_store(&m->connected,1);refresh_alive();assert(atomic_load(&gAlive));
    assert(start(gDriver,DEVICE,10)==noErr);assert(start(gDriver,DEVICE,10)==noErr);
    assert(start(gDriver,DEVICE,11)==noErr);assert(atomic_load(&gRunning)==2);
    assert(atomic_load(&m->running_clients)==2);
    assert(stop(gDriver,DEVICE,10)==noErr);assert(stop(gDriver,DEVICE,10)==noErr);
    assert(atomic_load(&gRunning)==1);
    UInt64 now=mach_absolute_time();atomic_store(&m->clock_frame,1500);atomic_store(&m->clock_host,now);
    Float64 sample;UInt64 h,seed;
    assert(timestamp(gDriver,DEVICE,11,&sample,&h,&seed)==noErr&&sample==1024&&h<=now);
    assert(now-h==(uint64_t)(476*gTicksPerFrame));UInt64 oldseed=seed;
    atomic_store(&m->clock_seq,1);
    assert(timestamp(gDriver,DEVICE,11,&sample,&h,&seed)==kAudioHardwareNotRunningError);
    atomic_store(&m->clock_seq,2);atomic_store(&m->generation,8);
    atomic_store(&m->clock_frame,UX2_RING_FRAMES*2+1500);
    assert(timestamp(gDriver,DEVICE,11,&sample,&h,&seed)==noErr&&seed!=oldseed);
    Boolean yes=false,inPlace=false;
    assert(will(gDriver,DEVICE,11,kAudioServerPlugInIOOperationReadInput,&yes,&inPlace)==noErr&&yes&&inPlace);
    assert(will(gDriver,DEVICE,11,kAudioServerPlugInIOOperationWriteMix,&yes,&inPlace)==noErr&&yes);
    assert(will(gDriver,DEVICE,11,'none',&yes,&inPlace)==noErr&&!yes);
    AudioServerPlugInIOCycleInfo cycle={0};
    cycle.mInputTime.mSampleTime=100;cycle.mInputTime.mFlags=kAudioTimeStampSampleTimeValid;
    cycle.mOutputTime.mSampleTime=5000;cycle.mOutputTime.mFlags=kAudioTimeStampSampleTimeValid;
    float pcm[16];for(unsigned i=0;i<16;++i)pcm[i]=99;
    ux2_frame_write(m->input,100,0.25f,-0.5f);ux2_frame_write(m->input,101,0.75f,1.0f);
    assert(io(gDriver,DEVICE,INPUT,11,kAudioServerPlugInIOOperationReadInput,8,&cycle,pcm,NULL)==noErr);
    assert(pcm[0]==0.25f&&pcm[1]==-0.5f&&pcm[2]==0.75f&&pcm[3]==1);
    for(unsigned i=4;i<16;++i)assert(pcm[i]==0);
    // Same timestamp produces identical input for another client; no destructive cursor.
    float again[16];assert(io(gDriver,DEVICE,INPUT,12,kAudioServerPlugInIOOperationReadInput,8,&cycle,again,NULL)==noErr);
    assert(memcmp(again,pcm,sizeof pcm)==0);
    pcm[0]=0.5f;pcm[1]=-0.25f;pcm[2]=NAN;pcm[3]=3;
    assert(io(gDriver,DEVICE,OUTPUT,11,kAudioServerPlugInIOOperationWriteMix,8,&cycle,pcm,NULL)==noErr);
    float l,r;assert(ux2_frame_read(m->output,5000,&l,&r)&&l==0.5f&&r==-0.25f);
    assert(ux2_frame_read(m->output,5001,&l,&r)&&l==0&&r==1);
    assert(!ux2_frame_read(m->output,5000+UX2_RING_FRAMES,&l,&r));
    // Missing/stale input is silenced, including after overwrite of same ring slot.
    ux2_frame_write(m->input,100+UX2_RING_FRAMES,0.9f,0.9f);
    assert(io(gDriver,DEVICE,INPUT,11,kAudioServerPlugInIOOperationReadInput,1,&cycle,pcm,NULL)==noErr&&pcm[0]==0&&pcm[1]==0);
    cycle.mInputTime.mSampleTime=-1;pcm[0]=5;pcm[1]=5;
    assert(io(gDriver,DEVICE,INPUT,11,kAudioServerPlugInIOOperationReadInput,1,&cycle,pcm,NULL)==noErr&&pcm[0]==0);
    assert(io(gDriver,DEVICE,OUTPUT,11,kAudioServerPlugInIOOperationReadInput,1,&cycle,pcm,NULL)==kAudioHardwareBadObjectError);
    assert(io(gDriver,DEVICE,INPUT,11,kAudioServerPlugInIOOperationReadInput,MAX_IO+1,&cycle,pcm,NULL)==kAudioHardwareIllegalOperationError);
    atomic_store(&m->connected,0);refresh_alive();assert(!atomic_load(&gAlive));
    cycle.mInputTime.mSampleTime=101;pcm[0]=5;
    assert(io(gDriver,DEVICE,INPUT,11,kAudioServerPlugInIOOperationReadInput,1,&cycle,pcm,NULL)==noErr&&pcm[0]==0);
    assert(stop(gDriver,DEVICE,11)==noErr&&atomic_load(&gRunning)==0&&atomic_load(&m->running_clients)==0);
    // Repeated start/stop cycles do not leak running count.
    atomic_store(&m->connected,1);refresh_alive();
    for(unsigned i=0;i<100;++i){assert(start(gDriver,DEVICE,1)==noErr);assert(stop(gDriver,DEVICE,1)==noErr);}
    assert(!atomic_load(&gRunning));assert(notifications>=205);
    atomic_store(&gMemory,NULL);atomic_store(&gAttached,false);free(m);
    puts("PASS: HAL object/property contracts, formats, bounded clock snapshots, multi-client timestamp input, output, disconnect and start/stop.");
    return 0;
}
