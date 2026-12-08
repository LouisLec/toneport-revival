#import <Foundation/Foundation.h>
#import <xpc/xpc.h>
#include <stdio.h>
#include <string.h>

static const char *service = "io.toneport.revival.service";
static bool stringEquals(xpc_object_t reply,const char *key,const char *expected) {
    const char *value=xpc_dictionary_get_string(reply,key);
    return value && !strcmp(value,expected);
}
static bool validReply(xpc_object_t reply) {
    return reply && xpc_get_type(reply)==XPC_TYPE_DICTIONARY &&
        xpc_get_type(xpc_dictionary_get_value(reply,"ok"))==XPC_TYPE_BOOL;
}
static bool routingSupported(xpc_object_t reply) {
    if(!validReply(reply) || !xpc_dictionary_get_bool(reply,"ok")) return false;
    return stringEquals(reply,"channelMode","stereo") || stringEquals(reply,"channelMode","left-mono") ||
        stringEquals(reply,"channelMode","right-mono") || stringEquals(reply,"channelMode","swap");
}
static bool mic1Confirmed(xpc_object_t reply) {
    return routingSupported(reply) && stringEquals(reply,"source","mic") && stringEquals(reply,"channelMode","left-mono");
}
static xpc_object_t request(xpc_connection_t connection,xpc_object_t message) {
    dispatch_semaphore_t done=dispatch_semaphore_create(0);
    __block xpc_object_t received=nil;
    xpc_connection_send_message_with_reply(connection,message,dispatch_get_global_queue(QOS_CLASS_DEFAULT,0),^(xpc_object_t reply) {
        received=reply;
        dispatch_semaphore_signal(done);
    });
    if(dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC))) {
        fputs("Délai de réponse dépassé (5 s). Aucun réglage confirmé.\n",stderr);
        return nil;
    }
    if(xpc_get_type(received)==XPC_TYPE_ERROR) {
        fputs("Service TonePort Revival indisponible ou inaccessible. Installez le paquet actuel et réessayez depuis votre session macOS.\n",stderr);
        return nil;
    }
    return received;
}
static bool successful(xpc_object_t reply) {
    if(!validReply(reply)) {
        fputs("Réponse du service invalide ; aucun succès confirmé.\n",stderr); return false;
    }
    if(!xpc_dictionary_get_bool(reply,"ok")) {
        const char *error=xpc_dictionary_get_string(reply,"error");
        fprintf(stderr,"Le service refuse la demande : %s\n",error ?: "raison non fournie"); return false;
    }
    return true;
}
static void printStatus(xpc_object_t reply) {
    for(const char **key=(const char *[]) {"state","source","channelMode","meterSource",NULL};*key;key++) {
        const char *value=xpc_dictionary_get_string(reply,*key);
        printf("%s=%s\n",*key,value ?: "indisponible");
    }
    printf("connected=%s\n",xpc_dictionary_get_bool(reply,"connected")?"true":"false");
    if(!routingSupported(reply)) puts("L’ancien service ne propose pas le routage des canaux : mise à jour nécessaire.");
}
static int selfTest(void) {
    xpc_object_t old=xpc_dictionary_create(NULL,NULL,0);
    xpc_dictionary_set_bool(old,"ok",true); xpc_dictionary_set_string(old,"source","mic");
    if(routingSupported(old) || mic1Confirmed(old)) return 1;
    xpc_dictionary_set_string(old,"channelMode","stereo");
    if(!routingSupported(old) || mic1Confirmed(old)) return 2;
    xpc_dictionary_set_string(old,"channelMode","left-mono");
    if(!mic1Confirmed(old)) return 3;
    xpc_dictionary_set_string(old,"source","instrument");
    if(mic1Confirmed(old)) return 4;
    xpc_dictionary_set_string(old,"source","mic");
    xpc_dictionary_set_bool(old,"ok",false);
    if(mic1Confirmed(old)) return 5;
    xpc_dictionary_set_string(old,"ok","true");
    if(validReply(old) || routingSupported(old)) return 6;
    xpc_object_t empty=xpc_dictionary_create(NULL,NULL,0);
    if(validReply(empty)) return 7;
    puts("PASS: legacy/malformed/failed/mismatched replies cannot confirm microphone duplication; no service access.");
    return 0;
}
int main(int argc,char **argv) { @autoreleasepool {
    if(argc==2 && !strcmp(argv[1],"--self-test")) return selfTest();
    bool mutation=argc==2 && !strcmp(argv[1],"--mic1-dual");
    if(!mutation && !(argc==1 || (argc==2 && !strcmp(argv[1],"status")))) {
        fputs("Usage: ux2-control [status | --mic1-dual | --self-test]\n",stderr);return 2;
    }
    dispatch_queue_t queue=dispatch_queue_create("io.toneport.revival.control-cli",DISPATCH_QUEUE_SERIAL);
    xpc_connection_t connection=xpc_connection_create_mach_service(service,queue,XPC_CONNECTION_MACH_SERVICE_PRIVILEGED);
    xpc_connection_set_event_handler(connection,^(xpc_object_t event) { (void)event; });
    xpc_connection_resume(connection);
    xpc_object_t message=xpc_dictionary_create(NULL,NULL,0);xpc_dictionary_set_string(message,"op","status");
    xpc_object_t status=request(connection,message);
    int result=0;
    if(!status) result=1;
    else if(!successful(status)) result=4;
    else if(!mutation) printStatus(status);
    else if(!routingSupported(status)) {
        fputs("Ancien service détecté : installez TonePort Revival 0.2 ou ultérieur. Aucun réglage n’a été envoyé.\n",stderr);result=3;
    } else {
        xpc_object_t update=xpc_dictionary_create(NULL,NULL,0);
        xpc_dictionary_set_string(update,"op","set-settings");
        xpc_dictionary_set_string(update,"source","mic");
        xpc_dictionary_set_string(update,"channelMode","left-mono");
        xpc_object_t reply=request(connection,update);
        if(!reply) result=1;
        else if(!successful(reply)) result=4;
        else if(!mic1Confirmed(reply)) {
            fputs("Le service n’a pas confirmé micro + canal 1 dupliqué. Vérifiez les réglages avant de considérer le changement appliqué.\n",stderr);result=5;
        } else {
            printStatus(reply);
            puts("Réglage enregistré : microphone, canal 1 sur gauche + droite (mono dupliqué). La validation à l’écoute reste nécessaire.");
        }
    }
    xpc_connection_cancel(connection);
    return result;
} }
