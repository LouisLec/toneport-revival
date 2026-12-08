#import <Foundation/Foundation.h>
NSDictionary *UX2DefaultSettings(void);
bool UX2ValidateSettings(NSDictionary *settings, NSError **error);
NSDictionary *UX2LoadSettings(NSString *path, NSError **error);
bool UX2SaveSettings(NSString *path, NSDictionary *settings, NSError **error);
