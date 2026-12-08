#import "UX2Views.h"
#import "Localization.h"
#import <math.h>

static void Text(NSString *text, NSRect r, CGFloat size, NSFontWeight weight, NSColor *color) {
    NSMutableParagraphStyle *paragraph=[NSMutableParagraphStyle new];
    paragraph.lineBreakMode=NSLineBreakByTruncatingTail;
    [text drawInRect:r withAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:size weight:weight],NSForegroundColorAttributeName:color,NSParagraphStyleAttributeName:paragraph}];
}
static void Rounded(NSRect r, CGFloat radius, NSColor *color) {
    [color setFill]; [[NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius] fill];
}
UX2SelectedPort UX2SelectedPorts(NSString *source, NSString *mode) {
    if([source isEqual:@"mic"]) return [mode isEqual:@"left-mono"]?UX2Mic1:[mode isEqual:@"right-mono"]?UX2Mic2:UX2Mic1|UX2Mic2;
    if([source isEqual:@"line"]) return [mode isEqual:@"left-mono"]?UX2Line1:[mode isEqual:@"right-mono"]?UX2Line2:UX2Line1|UX2Line2;
    if([source isEqual:@"instrument"]) return UX2Instrument;
    // Mixed-source channel assignment is not verified: mark the selected source group.
    if([source isEqual:@"inst-mic"]) return UX2Instrument|UX2Mic1;
    return 0;
}
static void MarkPort(NSRect imageRect, CGFloat scale, CGFloat x, CGFloat y, CGFloat radius, BOOL connected) {
    NSRect ring=NSMakeRect(imageRect.origin.x+(x-radius)*scale,imageRect.origin.y+(y-radius)*scale,2*radius*scale,2*radius*scale);
    NSBezierPath *path=[NSBezierPath bezierPathWithOvalInRect:ring];
    NSColor *color=NSColor.systemCyanColor;
    [[color colorWithAlphaComponent:connected?0.12:0.04] setFill];[path fill];
    [[NSColor.blackColor colorWithAlphaComponent:0.65] setStroke];path.lineWidth=4;[path stroke];
    [color setStroke];path.lineWidth=2;
    if(!connected) { CGFloat dash[]={4,3};[path setLineDash:dash count:2 phase:0]; }
    [path stroke];
}
@interface UX2DeviceView ()
@property NSImage *frontImage;
@property NSImage *rearImage;
@end

@implementation UX2DeviceView
- (instancetype)initWithFrame:(NSRect)frame {
    self=[super initWithFrame:frame];
    if(self) {
        _leftDB=_rightDB=-60;
        _frontImage=[[NSImage alloc] initWithContentsOfFile:[NSBundle.mainBundle pathForResource:@"ux2-front" ofType:@"png"]];
        _rearImage=[[NSImage alloc] initWithContentsOfFile:[NSBundle.mainBundle pathForResource:@"ux2-rear" ofType:@"png"]];
    }
    return self;
}
- (BOOL)isFlipped { return YES; }
- (NSSize)intrinsicContentSize { return NSMakeSize(600,330); }
- (BOOL)isAccessibilityElement { return YES; }
- (NSString *)accessibilityRole { return NSAccessibilityImageRole; }
- (NSString *)selectionDescription {
    if([self.source isEqual:@"mic"]) {
        if([self.mode isEqual:@"left-mono"]) return UX2L(@"Mic 1 → gauche + droite");
        if([self.mode isEqual:@"right-mono"]) return UX2L(@"Mic 2 → gauche + droite");
        return UX2L(@"Mic 1 + Mic 2 sélectionnés");
    }
    if([self.source isEqual:@"line"]) {
        if([self.mode isEqual:@"left-mono"]) return UX2L(@"Ligne 1 → gauche + droite");
        if([self.mode isEqual:@"right-mono"]) return UX2L(@"Ligne 2 → gauche + droite");
        return UX2L(@"Ligne 1 + Ligne 2 sélectionnées");
    }
    if([self.source isEqual:@"instrument"]) return UX2L(@"Instrument sélectionné · Norm ou Pad");
    if([self.source isEqual:@"inst-mic"]) return UX2L(@"Instrument + Mic 1 sélectionnés");
    return UX2L(@"Source non confirmée");
}
- (NSString *)accessibilityLabel {
    return [NSString stringWithFormat:UX2L(@"%@. %@. +48 V : état inconnu. Les prises entourées indiquent la configuration, pas les câbles branchés."),self.rear?UX2L(@"Arrière TonePort UX2"):UX2L(@"Façade TonePort UX2"),[self selectionDescription]];
}
- (void)setSource:(NSString *)source { _source=[source copy]; self.needsDisplay=YES; }
- (void)setMode:(NSString *)mode { _mode=[mode copy]; self.needsDisplay=YES; }
- (void)setConnected:(BOOL)connected { _connected=connected; self.needsDisplay=YES; }
- (void)setRear:(BOOL)value { _rear=value; self.needsDisplay=YES; }
- (void)setLeftDB:(double)value { _leftDB=isfinite(value)?fmax(-60,fmin(0,value)):-60; self.needsDisplay=YES; }
- (void)setRightDB:(double)value { _rightDB=isfinite(value)?fmax(-60,fmin(0,value)):-60; self.needsDisplay=YES; }
- (void)viewDidChangeEffectiveAppearance { [super viewDidChangeEffectiveAppearance]; self.needsDisplay=YES; }
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    NSImage *asset=self.rear?self.rearImage:self.frontImage;
    CGFloat width=self.bounds.size.width, height=self.bounds.size.height;
    if(!asset) {
        Text(UX2L(@"Visuel de l’interface indisponible"),NSMakeRect(18,30,width-36,30),13,NSFontWeightRegular,NSColor.secondaryLabelColor);
        return;
    }
    CGFloat scale=MIN((width-4)/1774.0,(height-58)/887.0);
    NSRect rect=NSMakeRect((width-1774*scale)/2,30,1774*scale,887*scale);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext.imageInterpolation=NSImageInterpolationHigh;
    [asset drawInRect:rect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
    UX2SelectedPort ports=UX2SelectedPorts(self.source,self.mode);
    if(!self.rear) {
        if(ports&UX2Mic1) MarkPort(rect,scale,211,587,76,self.connected);
        if(ports&UX2Mic2) MarkPort(rect,scale,379,587,76,self.connected);
        // Norm/Pad share one instrument input; software cannot detect which jack is used.
        if(ports&UX2Instrument) {
            MarkPort(rect,scale,606,595,68,self.connected);
            MarkPort(rect,scale,741,595,68,self.connected);
        }
        // Neutral '?' covers the baked red LED: no known 48V telemetry, never fake on/off.
        NSPoint lamp=NSMakePoint(rect.origin.x+498*scale,rect.origin.y+543*scale);
        NSRect lampRect=NSMakeRect(lamp.x-6,lamp.y-6,12,12);
        Rounded(lampRect,6,[NSColor colorWithWhite:0.22 alpha:1]);
        Text(@"?",NSMakeRect(lamp.x-3,lamp.y-5,8,11),9,NSFontWeightSemibold,NSColor.whiteColor);
    } else {
        if(ports&UX2Line1) MarkPort(rect,scale,1430,649,66,self.connected);
        if(ports&UX2Line2) MarkPort(rect,scale,1574,649,66,self.connected);
    }
    if(!self.rear) {
        // Calibration anchors for the authored 1774×887 asset, in top-left pixels.
        // These are software input indicators, not readings of the physical needles.
        const CGFloat pivotX[]={991,1292};
        for(int channel=0;channel<2;channel++) {
            double db=channel==0?self.leftDB:self.rightDB;
            double angle=(-145+(db+60)/60.0*110)*M_PI/180;
            NSPoint pivot=NSMakePoint(rect.origin.x+pivotX[channel]*scale,rect.origin.y+550*scale);
            NSPoint tip=NSMakePoint(pivot.x+cos(angle)*100*scale,pivot.y+sin(angle)*100*scale);
            NSBezierPath *needle=[NSBezierPath bezierPath];needle.lineWidth=MAX(0.7,2.4*scale);
            [needle moveToPoint:pivot];[needle lineToPoint:tip];
            [[NSColor colorWithSRGBRed:0.23 green:0.07 blue:0.03 alpha:0.95] setStroke];[needle stroke];
        }
    }
    [NSGraphicsContext restoreGraphicsState];
    Text([self selectionDescription],NSMakeRect(10,4,width-190,22),12,NSFontWeightMedium,NSColor.labelColor);
    Text(UX2L(@"+48 V · état inconnu"),NSMakeRect(width-172,5,162,20),11,NSFontWeightMedium,NSColor.secondaryLabelColor);
    NSString *caption=self.connected?UX2L(@"Contours : source sélectionnée, pas détection des câbles"):UX2L(@"Configuration mémorisée · carte déconnectée ou service indisponible");
    if(!self.rear && (ports&(UX2Line1|UX2Line2))) caption=UX2L(@"Entrées ligne sélectionnées : voir la face arrière");
    if(self.rear && (ports&(UX2Mic1|UX2Mic2|UX2Instrument))) caption=UX2L(@"Entrées sélectionnées en façade");
    Text(caption,NSMakeRect(10,height-20,width-20,18),10,NSFontWeightRegular,NSColor.secondaryLabelColor);
}
@end

@implementation UX2RoutingView
- (BOOL)isFlipped { return YES; }
- (NSSize)intrinsicContentSize { return NSMakeSize(540,110); }
- (BOOL)isAccessibilityElement { return YES; }
- (NSString *)accessibilityRole { return NSAccessibilityImageRole; }
- (void)setSource:(NSString *)source { _source=[source copy]; self.needsDisplay=YES; }
- (void)setMode:(NSString *)mode { _mode=[mode copy]; self.needsDisplay=YES; }
- (void)viewDidChangeEffectiveAppearance { [super viewDidChangeEffectiveAppearance]; self.needsDisplay=YES; }
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    CGFloat width=self.bounds.size.width, node=MIN(140,width*0.29), right=width-node;
    BOOL known=[@[@"stereo",@"left-mono",@"right-mono",@"swap"] containsObject:self.mode ?: @""];
    NSColor *accent=NSColor.controlAccentColor;
    for(NSUInteger i=0;i<2;i++) {
        CGFloat y=10+i*48;
        Rounded(NSMakeRect(0,y,node,32),9,[NSColor.quaternaryLabelColor colorWithAlphaComponent:0.07]);
        Rounded(NSMakeRect(right,y,node,32),9,[accent colorWithAlphaComponent:0.07]);
        Text(i==0?UX2L(@"Entrée 1"):UX2L(@"Entrée 2"),NSMakeRect(12,y+7,node-24,20),12,NSFontWeightMedium,NSColor.labelColor);
        Text(i==0?UX2L(@"Mac · gauche"):UX2L(@"Mac · droite"),NSMakeRect(right+12,y+7,node-24,20),12,NSFontWeightMedium,NSColor.labelColor);
        if(known) {
            NSUInteger from=[self.mode isEqual:@"left-mono"]?0:[self.mode isEqual:@"right-mono"]?1:[self.mode isEqual:@"swap"]?1-i:i;
            CGFloat start=26+from*48, end=y+16;
            NSBezierPath *wire=[NSBezierPath bezierPath]; wire.lineWidth=2; [accent setStroke];
            [wire moveToPoint:NSMakePoint(node+4,start)];
            [wire curveToPoint:NSMakePoint(right-7,end) controlPoint1:NSMakePoint(width*0.45,start) controlPoint2:NSMakePoint(width*0.55,end)]; [wire stroke];
            NSBezierPath *arrow=[NSBezierPath bezierPath]; arrow.lineWidth=2;
            [arrow moveToPoint:NSMakePoint(right-12,end-3)];[arrow lineToPoint:NSMakePoint(right-7,end)];[arrow lineToPoint:NSMakePoint(right-12,end+3)];[arrow stroke];
        }
    }
    if(!known) Text(UX2L(@"En attente"),NSMakeRect(node+15,39,width-2*node-25,20),11,NSFontWeightRegular,NSColor.secondaryLabelColor);
}
@end

@interface UX2LevelView ()
@property double heldPeak;
@property NSTimeInterval lastPeakTime;
@end
@implementation UX2LevelView
- (instancetype)initWithFrame:(NSRect)frame {
    self=[super initWithFrame:frame];
    if(self) { _doubleValue=-60; _heldPeak=-60; _channelName=@""; }
    return self;
}
- (BOOL)isFlipped { return YES; }
- (NSSize)intrinsicContentSize { return NSMakeSize(250,54); }
- (BOOL)isAccessibilityElement { return YES; }
- (NSString *)accessibilityRole { return NSAccessibilityLevelIndicatorRole; }
- (id)accessibilityValue { return self.doubleValue<=-60?UX2L(@"Silence"):[NSString stringWithFormat:UX2L(@"%.1f décibels pleine échelle"),self.doubleValue]; }
- (void)setChannelName:(NSString *)channelName { _channelName=[channelName copy]; self.accessibilityLabel=[UX2L(@"Niveau ") stringByAppendingString:channelName ?: @""];self.needsDisplay=YES; }
- (void)setDoubleValue:(double)value {
    _doubleValue=isfinite(value)?fmax(-60,fmin(0,value)):-60;
    NSTimeInterval now=NSDate.timeIntervalSinceReferenceDate;
    if(_doubleValue<=-60) { _heldPeak=-60; _lastPeakTime=now; }
    else if(_doubleValue>=_heldPeak || now-_lastPeakTime>1.5) { _heldPeak=_doubleValue; _lastPeakTime=now; }
    self.needsDisplay=YES;
}
- (void)viewDidChangeEffectiveAppearance { [super viewDidChangeEffectiveAppearance]; self.needsDisplay=YES; }
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    CGFloat w=self.bounds.size.width;
    NSString *number=self.doubleValue<=-60?@"−∞ dBFS":[NSString stringWithFormat:@"%.1f dBFS",self.doubleValue];
    Text(self.channelName ?: @"",NSMakeRect(0,0,w-100,18),11,NSFontWeightMedium,NSColor.secondaryLabelColor);
    NSMutableParagraphStyle *align=[NSMutableParagraphStyle new]; align.alignment=NSTextAlignmentRight;
    [number drawInRect:NSMakeRect(w-110,0,110,18) withAttributes:@{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightMedium],NSForegroundColorAttributeName:self.doubleValue>=-1?NSColor.systemRedColor:NSColor.labelColor,NSParagraphStyleAttributeName:align}];
    const NSUInteger segments=48; CGFloat gap=2, segment=(w-gap*(segments-1))/segments;
    for(NSUInteger i=0;i<segments;i++) {
        double threshold=-60+(i+1)*60.0/segments;
        NSColor *tint=threshold>-3?NSColor.systemRedColor:threshold>-12?NSColor.systemOrangeColor:NSColor.systemGreenColor;
        NSColor *color=threshold<=self.doubleValue?tint:[NSColor.quaternaryLabelColor colorWithAlphaComponent:0.18];
        Rounded(NSMakeRect(i*(segment+gap),23,segment,10),2,color);
    }
    if(self.heldPeak>-60) {
        CGFloat x=fmin(w-2,fmax(0,(self.heldPeak+60)/60*w));
        Rounded(NSMakeRect(x,21,2,14),1,NSColor.labelColor);
    }
    const int ticks[]={-60,-24,-12,-6,0};
    for(NSUInteger i=0;i<5;i++) {
        CGFloat x=(ticks[i]+60)/60.0*w;
        NSString *s=[NSString stringWithFormat:@"%d",ticks[i]];
        CGFloat tw=i==4?12:24;
        Text(s,NSMakeRect(fmin(w-tw,fmax(0,x-tw/2)),38,tw,13),9,NSFontWeightRegular,NSColor.tertiaryLabelColor);
    }
}
@end
