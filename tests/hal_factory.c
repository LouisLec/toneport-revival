// Exercise the real compiled bundle's exported factory and interface via dlopen.
#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreFoundation/CFPlugInCOM.h>
#include <dlfcn.h>
#include <stdio.h>
#include <assert.h>
int main(int argc,char **argv) {
    if(argc!=2)return 2;
    void *bundle=dlopen(argv[1],RTLD_NOW|RTLD_LOCAL);
    if(!bundle){fprintf(stderr,"%s\n",dlerror());return 1;}
    void *(*factory)(CFAllocatorRef,CFUUIDRef)=dlsym(bundle,"UX2HALFactory");assert(factory);
    AudioServerPlugInDriverRef d=factory(NULL,kAudioServerPlugInTypeUUID);assert(d&&*d);
    void *v=NULL;assert((*d)->QueryInterface(d,CFUUIDGetUUIDBytes(kAudioServerPlugInDriverInterfaceUUID),&v)==S_OK&&v==d);
    AudioObjectPropertyAddress a={kAudioPlugInPropertyDeviceList,kAudioObjectPropertyScopeGlobal,kAudioObjectPropertyElementMain};
    UInt32 bytes=0,actual=0;AudioObjectID id=0;
    assert((*d)->GetPropertyDataSize(d,kAudioObjectPlugInObject,0,&a,0,NULL,&bytes)==noErr&&bytes==sizeof id);
    assert((*d)->GetPropertyData(d,kAudioObjectPlugInObject,0,&a,0,NULL,sizeof id,&actual,&id)==noErr&&id==3);
    (*d)->Release(d);dlclose(bundle);
    puts("PASS: real bundle dlopen, exported factory, QueryInterface and device enumeration (not coreaudiod installation).");
    return 0;
}
