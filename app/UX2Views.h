#import <Cocoa/Cocoa.h>

@interface UX2DeviceView : NSView
@property (nonatomic, copy) NSString *source;
@property (nonatomic) BOOL rear;
@property (nonatomic) double leftDB;
@property (nonatomic) double rightDB;
@end

@interface UX2RoutingView : NSView
@property (nonatomic, copy) NSString *source;
@property (nonatomic, copy) NSString *mode;
@end

@interface UX2LevelView : NSView
@property (nonatomic) double doubleValue;
@property (nonatomic, copy) NSString *channelName;
@end
