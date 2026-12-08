#import <Foundation/Foundation.h>
#include <xpc/xpc.h>
#include <dispatch/dispatch.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <pwd.h>
#include <pthread.h>
#include <signal.h>
#include <unistd.h>
#include <math.h>
#import "Settings.h"
#include "UX2Engine.h"
static UX2Shared *shared;
static xpc_object_t memoryObject;
static dispatch_queue_t controlQueue;
static NSDictionary *settings;
static NSString *settingsPath;
static NSString *state=@"starting", *message=@"Démarrage du service";
static _Atomic bool stopping, settingsReady;
static uid_t audioUID=(uid_t)-1;
static pthread_t engineThread;
static xpc_connection_t listener;
static dispatch_source_t terminateSignal, interruptSignal;
static uint32_t sourceIndex(NSString *source) {
    return (uint32_t)[@[@"mic",@"instrument",@"line",@"inst-mic"] indexOfObject:source];
}
static void publishSettings(void) {
    atomic_store(&shared->source,sourceIndex(settings[@"source"]));
    uint32_t meter=(uint32_t)[@[@"input",@"output",@"off"] indexOfObject:settings[@"meterSource"]];
    atomic_store(&shared->meter_source,meter);
    uint32_t channelMode=(uint32_t)[@[@"stereo",@"left-mono",@"right-mono",@"swap"] indexOfObject:settings[@"channelMode"]];
    atomic_store(&shared->channel_mode,channelMode);
    atomic_store(&settingsReady,true);
}
static uid_t consoleUID(void) {
    struct stat s; return stat("/dev/console",&s)==0?s.st_uid:(uid_t)-1;
}
static double peak(_Atomic uint32_t *p) {
    float f=ux2_bits_float(atomic_load(p)); return isfinite(f)?fmax(0,fmin(1,f)):0;
}
static void statusReply(xpc_object_t reply) {
    xpc_dictionary_set_bool(reply,"ok",true);
    xpc_dictionary_set_string(reply,"state",state.UTF8String);
    xpc_dictionary_set_string(reply,"message",message.UTF8String);
    xpc_dictionary_set_string(reply,"source",[settings[@"source"] UTF8String]);
    xpc_dictionary_set_string(reply,"meterSource",[settings[@"meterSource"] UTF8String]);
    xpc_dictionary_set_string(reply,"channelMode",[settings[@"channelMode"] UTF8String]);
    xpc_dictionary_set_bool(reply,"connected",atomic_load(&shared->connected)!=0);
    xpc_dictionary_set_uint64(reply,"generation",atomic_load(&shared->generation));
    xpc_dictionary_set_uint64(reply,"inputErrors",atomic_load(&shared->input_errors));
    xpc_dictionary_set_uint64(reply,"outputUnderruns",atomic_load(&shared->output_underruns));
    xpc_dictionary_set_double(reply,"inputPeakLeft",peak(&shared->input_peak_left));
    xpc_dictionary_set_double(reply,"inputPeakRight",peak(&shared->input_peak_right));
}
static void errorReply(xpc_object_t reply,NSString *reason) {
    statusReply(reply);
    xpc_dictionary_set_bool(reply,"ok",false);
    xpc_dictionary_set_string(reply,"error",reason.UTF8String);
    xpc_dictionary_set_string(reply,"message",reason.UTF8String);
}
static void handle(xpc_connection_t peer,xpc_object_t event) {
    if(xpc_get_type(event)!=XPC_TYPE_DICTIONARY) return;
    xpc_object_t reply=xpc_dictionary_create_reply(event);
    if(!reply) return;
    uid_t uid=xpc_connection_get_euid(peer);
    uid_t console=consoleUID();
    bool user=uid==0 || (console!=0 && console!=(uid_t)-1 && uid==console);
    bool audio=uid==0 || (audioUID!=(uid_t)-1 && uid==audioUID);
    const char *op=xpc_dictionary_get_string(event,"op");
    if(!op || (!user&&!audio)) {
        xpc_dictionary_set_bool(reply,"ok",false);
        xpc_dictionary_set_string(reply,"error","Accès refusé.");
    } else if(!strcmp(op,"status")) {
        statusReply(reply);
    } else if(!strcmp(op,"attach") && audio) {
        statusReply(reply);
        xpc_dictionary_set_value(reply,"memory",memoryObject);
        xpc_dictionary_set_uint64(reply,"abi",UX2_ABI);
    } else if(!strcmp(op,"set-settings") && user) {
        NSMutableDictionary *next=[settings mutableCopy];
        bool invalid=false;
        for(NSString *key in @[@"source",@"meterSource",@"channelMode"]) {
            xpc_object_t value=xpc_dictionary_get_value(event,key.UTF8String);
            if(!value) continue;
            if(xpc_get_type(value)!=XPC_TYPE_STRING) { invalid=true; break; }
            NSString *text=[NSString stringWithUTF8String:xpc_string_get_string_ptr(value)];
            if(!text) {invalid=true;break;} next[key]=text;
        }
        NSError *error=nil;
        if(invalid || !UX2ValidateSettings(next,&error)) errorReply(reply,error.localizedDescription ?: @"Configuration invalide.");
        else if(!UX2SaveSettings(settingsPath,next,&error)) errorReply(reply,error.localizedDescription);
        else { settings=[next copy]; publishSettings(); statusReply(reply); }
    } else errorReply(reply,@"Commande inconnue ou non autorisée.");
    xpc_connection_send_message(peer,reply);
}
static void engineStatus(void *context,const char *s,const char *m) {
    (void)context;
    @autoreleasepool {
        NSString *newState=[NSString stringWithUTF8String:s ?: "error"] ?: @"error";
        NSString *newMessage=[NSString stringWithUTF8String:m ?: ""] ?: @"";
        dispatch_async(controlQueue,^{state=newState; message=newMessage;});
    }
}
static void *engineMain(void *unused) {
    (void)unused;
    while(!atomic_load(&stopping) && !atomic_load(&settingsReady)) usleep(100000);
    if(!atomic_load(&stopping)) {
        int result=ux2_engine_run(shared,&stopping,engineStatus,NULL);
        if(!atomic_load(&stopping)) {
            // A failed USB drain must end the process to release kernel mappings.
            // launchd restarts us with bounded throttling and persisted choices.
            fprintf(stderr,"USB engine ended unexpectedly (%d); restarting through launchd.\n",result);
            _exit(1);
        }
    }
    return NULL;
}
static bool initMemory(void) {
    shared=mmap(NULL,sizeof(*shared),PROT_READ|PROT_WRITE,MAP_SHARED|MAP_ANON,-1,0);
    if(shared==MAP_FAILED) return false;
    memset(shared,0,sizeof(*shared));
    shared->magic=UX2_MAGIC; shared->abi=UX2_ABI; shared->rate=UX2_RATE; shared->capacity=UX2_RING_FRAMES;
    if(!atomic_is_lock_free(&shared->input_write) || !atomic_is_lock_free(&shared->input[0].left)) return false;
    memoryObject=xpc_shmem_create(shared,sizeof(*shared));
    return memoryObject!=NULL;
}
int main(int argc,char **argv) { @autoreleasepool {
    if(argc==3 && !strcmp(argv[1],"--check-settings")) {
        NSError *e=nil; NSDictionary *s=UX2LoadSettings([NSString stringWithUTF8String:argv[2]],&e);
        if(!s) {fprintf(stderr,"%s\n",e.localizedDescription.UTF8String); return 1;}
        printf("source=%s meterSource=%s channelMode=%s\n",[s[@"source"] UTF8String],[s[@"meterSource"] UTF8String],[s[@"channelMode"] UTF8String]); return 0;
    }
    if(argc!=1) {fputs("Usage: toneport-service [--check-settings PATH]\n",stderr); return 2;}
    settingsPath=@"/Library/Application Support/TonePort Revival/settings.json";
    NSError *error=nil;
    settings=UX2LoadSettings(settingsPath,&error);
    bool valid=settings!=nil;
    if(!settings) {settings=UX2DefaultSettings();state=@"settings-error";message=error.localizedDescription;}
    if(!initMemory()) {fputs("Cannot allocate shared audio memory\n",stderr);return 1;}
    if(valid) publishSettings();
    struct passwd *pw=getpwnam("_coreaudiod"); if(pw) audioUID=pw->pw_uid;
    controlQueue=dispatch_queue_create("io.toneport.revival.control",DISPATCH_QUEUE_SERIAL);
    listener=xpc_connection_create_mach_service(UX2_MACH_SERVICE,controlQueue,XPC_CONNECTION_MACH_SERVICE_LISTENER);
    if(!listener) {fputs("Cannot create launchd XPC listener\n",stderr);return 1;}
    xpc_connection_set_event_handler(listener,^(xpc_object_t event) {
        if(xpc_get_type(event)==XPC_TYPE_CONNECTION) {
            xpc_connection_t peer=(xpc_connection_t)event;
            xpc_connection_set_target_queue(peer,controlQueue);
            xpc_connection_set_event_handler(peer,^(xpc_object_t request){@autoreleasepool{
                if(request==XPC_ERROR_CONNECTION_INVALID) {
                    // Break the event-handler/connection retain cycle on disconnect.
                    xpc_connection_set_event_handler(peer,^(xpc_object_t ignored){(void)ignored;});
                } else handle(peer,request);
            }});
            xpc_connection_resume(peer);
        }
    });
    if(pthread_create(&engineThread,NULL,engineMain,NULL)) return 1;
    signal(SIGTERM,SIG_IGN); signal(SIGINT,SIG_IGN);
    terminateSignal=dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL,SIGTERM,0,controlQueue);
    interruptSignal=dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL,SIGINT,0,controlQueue);
    void (^shutdown)(void)=^{atomic_store(&stopping,true);pthread_join(engineThread,NULL);exit(0);};
    dispatch_source_set_event_handler(terminateSignal,shutdown); dispatch_source_set_event_handler(interruptSignal,shutdown);
    dispatch_resume(terminateSignal); dispatch_resume(interruptSignal); xpc_connection_resume(listener);
    dispatch_main();
} }
