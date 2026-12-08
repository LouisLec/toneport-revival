#import "UX2Views.h"
#import <math.h>

static void Text(NSString *text, NSRect r, CGFloat size, NSFontWeight weight, NSColor *color) {
    NSMutableParagraphStyle *paragraph=[NSMutableParagraphStyle new];
    paragraph.lineBreakMode=NSLineBreakByTruncatingTail;
    [text drawInRect:r withAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:size weight:weight],NSForegroundColorAttributeName:color,NSParagraphStyleAttributeName:paragraph}];
}
static void Rounded(NSRect r, CGFloat radius, NSColor *color) {
    [color setFill]; [[NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius] fill];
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
- (NSString *)accessibilityLabel {
    return self.rear?@"Arrière de la TonePort UX2 : sorties analogiques, Monitor In, S/PDIF, USB, pédales et entrées ligne.":@"Façade rouge TonePort UX2 : deux microphones XLR, Norm et Pad, deux vu-mètres et casque. Les aiguilles à l’écran indiquent les niveaux numériques reçus.";
}
- (void)setSource:(NSString *)source { _source=[source copy]; self.needsDisplay=YES; }
- (void)setRear:(BOOL)value { _rear=value; self.needsDisplay=YES; }
- (void)setLeftDB:(double)value { _leftDB=isfinite(value)?fmax(-60,fmin(0,value)):-60; self.needsDisplay=YES; }
- (void)setRightDB:(double)value { _rightDB=isfinite(value)?fmax(-60,fmin(0,value)):-60; self.needsDisplay=YES; }
- (void)viewDidChangeEffectiveAppearance { [super viewDidChangeEffectiveAppearance]; self.needsDisplay=YES; }
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    NSImage *asset=self.rear?self.rearImage:self.frontImage;
    CGFloat width=self.bounds.size.width, height=self.bounds.size.height;
    if(!asset) {
        Text(@"Visuel de l’interface indisponible",NSMakeRect(18,30,width-36,30),13,NSFontWeightRegular,NSColor.secondaryLabelColor);
        return;
    }
    CGFloat scale=MIN((width-4)/1774.0,(height-30)/887.0);
    NSRect rect=NSMakeRect((width-1774*scale)/2,4,1774*scale,887*scale);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext.imageInterpolation=NSImageInterpolationHigh;
    [asset drawInRect:rect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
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
    NSString *caption=self.rear?@"Connexions arrière · volumes et commandes sur la carte":@"Aiguilles : entrée numérique G / D · commandes physiques illustrées";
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
        Text(i==0?@"Entrée 1":@"Entrée 2",NSMakeRect(12,y+7,node-24,20),12,NSFontWeightMedium,NSColor.labelColor);
        Text(i==0?@"Mac · gauche":@"Mac · droite",NSMakeRect(right+12,y+7,node-24,20),12,NSFontWeightMedium,NSColor.labelColor);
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
    if(!known) Text(@"En attente",NSMakeRect(node+15,39,width-2*node-25,20),11,NSFontWeightRegular,NSColor.secondaryLabelColor);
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
- (id)accessibilityValue { return self.doubleValue<=-60?@"Silence":[NSString stringWithFormat:@"%.1f décibels pleine échelle",self.doubleValue]; }
- (void)setChannelName:(NSString *)channelName { _channelName=[channelName copy]; self.accessibilityLabel=[@"Niveau " stringByAppendingString:channelName ?: @""];self.needsDisplay=YES; }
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
