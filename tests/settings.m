#import "Settings.h"
#include <assert.h>
#include <sys/stat.h>
#include <unistd.h>
int main(void) { @autoreleasepool {
    char template[]="/tmp/ux2-settings-XXXXXX";
    char *dir=mkdtemp(template); assert(dir); chmod(dir,0700);
    NSString *path=[[NSString stringWithUTF8String:dir] stringByAppendingPathComponent:@"settings.json"];
    NSError *error=nil;
    assert([UX2LoadSettings(path,&error)[@"source"] isEqual:@"mic"]);
    for(NSString *source in @[@"instrument",@"line",@"inst-mic",@"mic"]) {
        NSDictionary *s=@{@"schema":@1,@"source":source,@"meterSource":@"output"};
        assert(UX2SaveSettings(path,s,&error));
        assert([UX2LoadSettings(path,&error) isEqual:s]); // newly read, not cached state
    }
    NSDictionary *saved=UX2LoadSettings(path,&error);
    assert(!UX2SaveSettings(path,@{@"schema":@1,@"source":@"bogus",@"meterSource":@"input"},&error));
    assert([UX2LoadSettings(path,NULL) isEqual:saved]);
    chmod(dir,0777);
    assert(!UX2SaveSettings(path,@{@"schema":@1,@"source":@"line",@"meterSource":@"off"},NULL));
    chmod(dir,0700);
    assert([UX2LoadSettings(path,NULL) isEqual:saved]);
    assert([@"{truncated" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
    assert(!UX2LoadSettings(path,&error)); // never silently replace corrupt settings
    unlink(path.fileSystemRepresentation);
    assert(symlink("/etc/passwd",path.fileSystemRepresentation)==0);
    assert(!UX2LoadSettings(path,&error));
    unlink(path.fileSystemRepresentation); rmdir(dir);
    puts("PASS: last choice survives reload, invalid/failed writes preserve it, corrupt and symlink files rejected.");
} }
