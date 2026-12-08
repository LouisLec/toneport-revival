#import <Cocoa/Cocoa.h>

typedef NS_OPTIONS(NSUInteger, UX2SelectedPort) {
    UX2Mic1=1<<0, UX2Mic2=1<<1, UX2Instrument=1<<2,
    UX2Line1=1<<3, UX2Line2=1<<4
};
// Physical source groups chosen in software; never a cable-presence detector.
FOUNDATION_EXPORT UX2SelectedPort UX2SelectedPorts(NSString *source, NSString *mode);
@interface UX2DeviceView : NSView
@property (nonatomic, copy) NSString *source;
@property (nonatomic) BOOL rear;
@property (nonatomic) BOOL connected;
@property (nonatomic, copy) NSString *mode;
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
