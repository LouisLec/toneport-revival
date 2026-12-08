#import "Settings.h"
#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
static void fail(NSError **error, NSString *message) {
    if(error) *error=[NSError errorWithDomain:@"TonePort.Settings" code:1
                                   userInfo:@{NSLocalizedDescriptionKey:message}];
}
NSDictionary *UX2DefaultSettings(void) {
    return @{@"schema":@1,@"source":@"mic",@"meterSource":@"input",@"channelMode":@"stereo"};
}
bool UX2ValidateSettings(NSDictionary *s,NSError **error) {
    if(![s isKindOfClass:NSDictionary.class] || ![s[@"schema"] isEqual:@1] ||
       ![@[@"mic",@"instrument",@"line",@"inst-mic"] containsObject:s[@"source"] ?: @""] ||
       ![@[@"input",@"output",@"off"] containsObject:s[@"meterSource"] ?: @""] ||
       (s[@"channelMode"] && ![@[@"stereo",@"left-mono",@"right-mono",@"swap"] containsObject:s[@"channelMode"]])) {
        fail(error,@"Les préférences enregistrées sont invalides. Choisissez à nouveau votre configuration."); return false;
    }
    return true;
}
NSDictionary *UX2LoadSettings(NSString *path,NSError **error) {
    int fd=open(path.fileSystemRepresentation,O_RDONLY|O_NOFOLLOW|O_CLOEXEC);
    if(fd<0) {
        if(errno==ENOENT) return UX2DefaultSettings();
        fail(error,@"Impossible de lire les préférences."); return nil;
    }
    struct stat st;
    if(fstat(fd,&st) || !S_ISREG(st.st_mode) || st.st_size<1 || st.st_size>16384) {
        close(fd); fail(error,@"Fichier de préférences invalide."); return nil;
    }
    NSMutableData *data=[NSMutableData dataWithLength:(NSUInteger)st.st_size];
    size_t pos=0; ssize_t got;
    while(pos<data.length) {
        got=read(fd,(char *)data.mutableBytes+pos,data.length-pos);
        if(got<0 && errno==EINTR) continue;
        if(got<=0) break; pos+=(size_t)got;
    }
    close(fd);
    if(pos!=data.length) { fail(error,@"Lecture incomplète des préférences."); return nil; }
    id result=[NSJSONSerialization JSONObjectWithData:data options:0 error:error];
    if(!result || !UX2ValidateSettings(result,error)) return nil;
    NSMutableDictionary *normalized=[result mutableCopy];
    if(!normalized[@"channelMode"]) normalized[@"channelMode"]=@"stereo";
    return [normalized copy];
}
bool UX2SaveSettings(NSString *path,NSDictionary *settings,NSError **error) {
    if(!UX2ValidateSettings(settings,error)) return false;
    NSMutableDictionary *normalized=[settings mutableCopy];
    if(!normalized[@"channelMode"]) normalized[@"channelMode"]=@"stereo";
    NSData *data=[NSJSONSerialization dataWithJSONObject:normalized options:NSJSONWritingPrettyPrinted error:error];
    if(!data) return false;
    NSString *parent=path.stringByDeletingLastPathComponent;
    struct stat st;
    if(lstat(parent.fileSystemRepresentation,&st) || !S_ISDIR(st.st_mode) || st.st_uid!=geteuid() || (st.st_mode&0022)) {
        fail(error,@"Le dossier de préférences doit appartenir au service et ne pas être modifiable par d’autres comptes."); return false;
    }
    NSString *temporary=[parent stringByAppendingPathComponent:[@".settings-" stringByAppendingString:NSUUID.UUID.UUIDString]];
    int fd=open(temporary.fileSystemRepresentation,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0600);
    if(fd<0) { fail(error,@"Impossible de créer les préférences temporaires."); return false; }
    size_t pos=0; bool ok=true;
    while(pos<data.length) {
        ssize_t n=write(fd,(const char*)data.bytes+pos,data.length-pos);
        if(n<0 && errno==EINTR) continue;
        if(n<=0) {ok=false;break;} pos+=(size_t)n;
    }
    if(fsync(fd)) ok=false;
    if(close(fd)) ok=false;
    if(ok && rename(temporary.fileSystemRepresentation,path.fileSystemRepresentation)) ok=false;
    if(!ok) { unlink(temporary.fileSystemRepresentation); fail(error,@"Échec de sauvegarde : l’ancienne configuration est conservée."); return false; }
    int directory=open(parent.fileSystemRepresentation,O_RDONLY|O_CLOEXEC);
    if(directory<0) { fail(error,@"Les préférences ont été remplacées, mais leur sauvegarde durable n’a pas pu être confirmée."); return false; }
    int synced=fsync(directory); close(directory);
    if(synced) { fail(error,@"Les préférences ont été remplacées, mais leur synchronisation sur disque a échoué."); return false; }
    return true;
}
