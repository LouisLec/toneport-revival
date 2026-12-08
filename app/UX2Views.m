#import "UX2Views.h"
#import <math.h>

static NSColor *Ink(CGFloat white) { return [NSColor colorWithWhite:white alpha:1]; }
static void Text(NSString *text, NSRect r, CGFloat size, NSFontWeight weight, NSColor *color) {
    NSMutableParagraphStyle *paragraph=[NSMutableParagraphStyle new];
    paragraph.lineBreakMode=NSLineBreakByTruncatingTail;
    [text drawInRect:r withAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:size weight:weight],NSForegroundColorAttributeName:color,NSParagraphStyleAttributeName:paragraph}];
}
static void Rounded(NSRect r, CGFloat radius, NSColor *color) {
    [color setFill]; [[NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius] fill];
}
static void Jack(NSPoint center, CGFloat radius, BOOL xlr, BOOL active) {
    NSColor *ring=active?NSColor.systemPinkColor:Ink(0.55);
    if(active) Rounded(NSMakeRect(center.x-radius-5,center.y-radius-5,2*radius+10,2*radius+10),radius+5,[ring colorWithAlphaComponent:0.14]);
    [ring setFill]; [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(center.x-radius,center.y-radius,2*radius,2*radius)] fill];
    [Ink(0.09) setFill]; [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(center.x-radius+2,center.y-radius+2,2*radius-4,2*radius-4)] fill];
    if(xlr) {
        [Ink(0.60) setFill];
        for(int i=0;i<3;i++) {
            double angle=(-90+i*120)*M_PI/180;
            CGFloat px=center.x+cos(angle)*radius*0.43, py=center.y+sin(angle)*radius*0.43;
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(px-2,py-2,4,4)] fill];
        }
    } else {
        [Ink(0.3) setStroke]; NSBezierPath *inside=[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(center.x-4,center.y-4,8,8)]; inside.lineWidth=1; [inside stroke];
    }
}

@implementation UX2DeviceView
- (instancetype)initWithFrame:(NSRect)frame {
    self=[super initWithFrame:frame];
    if(self) { _leftDB=-60; _rightDB=-60; }
    return self;
}
- (void)setLeftDB:(double)value { _leftDB=isfinite(value)?fmax(-60,fmin(0,value)):-60; self.needsDisplay=YES; }
- (void)setRightDB:(double)value { _rightDB=isfinite(value)?fmax(-60,fmin(0,value)):-60; self.needsDisplay=YES; }
- (BOOL)isFlipped { return YES; }
- (NSSize)intrinsicContentSize { return NSMakeSize(540,245); }
- (BOOL)isAccessibilityElement { return YES; }
- (NSString *)accessibilityRole { return NSAccessibilityImageRole; }
- (NSString *)accessibilityLabel {
    return self.rear?@"Arrière simplifié : entrées ligne gauche et droite, sorties analogiques gauche et droite, Monitor In, S/PDIF et USB. Les volumes se règlent sur la carte.":@"Façade : microphones 1 et 2 en XLR, entrée instrument Norm ou Pad, sortie casque. Les deux prises instrument correspondent à une seule source.";
}
- (void)setSource:(NSString *)source { _source=[source copy]; self.needsDisplay=YES; }
- (void)setRear:(BOOL)rear { _rear=rear; self.needsDisplay=YES; }
- (void)viewDidChangeEffectiveAppearance { [super viewDidChangeEffectiveAppearance]; self.needsDisplay=YES; }
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    CGFloat scale=MIN(self.bounds.size.width/540.0,self.bounds.size.height/245.0);
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *transform=[NSAffineTransform transform];
    [transform translateXBy:(self.bounds.size.width-540*scale)/2 yBy:0]; [transform scaleBy:scale]; [transform concat];
    BOOL mic=[self.source isEqual:@"mic"]||[self.source isEqual:@"inst-mic"];
    BOOL instrument=[self.source isEqual:@"instrument"]||[self.source isEqual:@"inst-mic"];
    BOOL line=[self.source isEqual:@"line"];
    NSShadow *shadow=[NSShadow new];shadow.shadowColor=[NSColor.blackColor colorWithAlphaComponent:0.22];shadow.shadowBlurRadius=12;shadow.shadowOffset=NSMakeSize(0,-6);
    [NSGraphicsContext saveGraphicsState];[shadow set];
    NSBezierPath *front=[NSBezierPath bezierPath];
    [front moveToPoint:NSMakePoint(43,117)];[front lineToPoint:NSMakePoint(280,117)];
    [front curveToPoint:NSMakePoint(370,117) controlPoint1:NSMakePoint(304,85) controlPoint2:NSMakePoint(347,85)];
    [front curveToPoint:NSMakePoint(456,117) controlPoint1:NSMakePoint(392,85) controlPoint2:NSMakePoint(435,85)];
    [front lineToPoint:NSMakePoint(495,117)];[front curveToPoint:NSMakePoint(495,205) controlPoint1:NSMakePoint(541,117) controlPoint2:NSMakePoint(541,205)];
    [front lineToPoint:NSMakePoint(470,205)];[front lineToPoint:NSMakePoint(456,186)];
    [front curveToPoint:NSMakePoint(370,186) controlPoint1:NSMakePoint(432,208) controlPoint2:NSMakePoint(393,208)];
    [front curveToPoint:NSMakePoint(282,186) controlPoint1:NSMakePoint(347,208) controlPoint2:NSMakePoint(304,208)];
    [front lineToPoint:NSMakePoint(269,205)];[front lineToPoint:NSMakePoint(43,205)];
    [front curveToPoint:NSMakePoint(43,117) controlPoint1:NSMakePoint(-2,205) controlPoint2:NSMakePoint(-2,117)];[front closePath];
    [Ink(0.10) setFill];
    if(self.rear) Rounded(NSMakeRect(12,112,516,91),28,Ink(0.10));else [front fill];
    [NSGraphicsContext restoreGraphicsState];
    // Black top recedes behind the original red front, with raised chrome knobs.
    NSBezierPath *deck=[NSBezierPath bezierPath];
    [deck moveToPoint:NSMakePoint(13,123)];[deck lineToPoint:NSMakePoint(83,40)];
    [deck curveToPoint:NSMakePoint(103,30) controlPoint1:NSMakePoint(88,32) controlPoint2:NSMakePoint(94,30)];
    [deck lineToPoint:NSMakePoint(439,30)];[deck curveToPoint:NSMakePoint(456,41) controlPoint1:NSMakePoint(448,30) controlPoint2:NSMakePoint(452,34)];
    [deck lineToPoint:NSMakePoint(527,123)];[deck closePath];
    NSGradient *graphite=[[NSGradient alloc] initWithStartingColor:Ink(0.23) endingColor:Ink(0.10)];[graphite drawInBezierPath:deck angle:90];
    [Ink(0.32) setStroke];deck.lineWidth=1;[deck stroke];
    Text(@"LINE 6",NSMakeRect(250,44,72,17),11,NSFontWeightHeavy,Ink(0.51));
    const CGFloat knobX[]={110,174,443,421};const CGFloat knobY[]={70,70,68,42};
    for(int k=0;k<4;k++) {
        CGFloat x=knobX[k],y=knobY[k];
        [Ink(0.07) setFill];[[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x-14,y+3,28,13)] fill];
        NSGradient *metal=[[NSGradient alloc] initWithColorsAndLocations:Ink(0.8),0.0,Ink(0.26),0.16,Ink(0.87),0.36,Ink(0.34),0.56,Ink(0.73),0.76,Ink(0.20),1.0,nil];
        [metal drawInBezierPath:[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x-10,y-15,20,25) xRadius:3 yRadius:3] angle:0];
        NSGradient *cap=[[NSGradient alloc] initWithStartingColor:Ink(0.85) endingColor:Ink(0.43)];
        [cap drawInBezierPath:[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x-10,y-19,20,9)] angle:90];
    }
    if(!self.rear) {
        // A red enamel face with protruding circular meter surrounds, as on TonePort UX2.
        NSColor *red=[NSColor colorWithSRGBRed:0.56 green:0.075 blue:0.15 alpha:1];
        [Ink(0.28) setStroke];front.lineWidth=1.5;[front stroke];
        NSBezierPath *enamel=[front copy];NSAffineTransform *inset=[NSAffineTransform transform];
        [inset translateXBy:270 yBy:157];[inset scaleXBy:0.97 yBy:0.82];[inset translateXBy:-270 yBy:-157];[enamel transformUsingAffineTransform:inset];
        NSGradient *enamelPaint=[[NSGradient alloc] initWithStartingColor:[NSColor colorWithSRGBRed:0.68 green:0.13 blue:0.23 alpha:1] endingColor:red];
        [enamelPaint drawInBezierPath:enamel angle:90];
        for(int m=0;m<2;m++) {
            CGFloat cx=326+m*87,cy=150;
            [Ink(0.14) setFill];[[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(cx-46,cy-46,92,92)] fill];
            [red setFill];[[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(cx-41,cy-41,82,82)] fill];
            NSBezierPath *rim=[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(cx-38,cy-38,76,76)];
            NSGradient *rimLight=[[NSGradient alloc] initWithStartingColor:Ink(0.56) endingColor:Ink(0.08)];[rimLight drawInBezierPath:rim angle:90];
            NSBezierPath *face=[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(cx-35,cy-35,70,70)];
            NSGradient *amber=[[NSGradient alloc] initWithStartingColor:[NSColor colorWithSRGBRed:1 green:0.78 blue:0.31 alpha:1] endingColor:[NSColor colorWithSRGBRed:0.88 green:0.48 blue:0.12 alpha:1]];
            [amber drawInBezierPath:face angle:90];
            [NSGraphicsContext saveGraphicsState];[face addClip];
            Rounded(NSMakeRect(cx-38,cy+9,76,29),0,Ink(0.10));
            NSBezierPath *reflection=[NSBezierPath bezierPath];
            [reflection moveToPoint:NSMakePoint(cx-37,cy-25)];[reflection lineToPoint:NSMakePoint(cx+20,cy-37)];[reflection lineToPoint:NSMakePoint(cx-20,cy+8)];[reflection lineToPoint:NSMakePoint(cx-37,cy+8)];[reflection closePath];
            [[NSColor.whiteColor colorWithAlphaComponent:0.14] setFill];[reflection fill];
            for(int t=0;t<15;t++) {
                double a=(-155+t*110.0/14)*M_PI/180;
                NSBezierPath *tick=[NSBezierPath bezierPath];tick.lineWidth=t%2?0.45:0.8;
                [tick moveToPoint:NSMakePoint(cx+cos(a)*30,cy+9+sin(a)*33)];
                [tick lineToPoint:NSMakePoint(cx+cos(a)*27,cy+9+sin(a)*29)];
                [(t>11?[NSColor colorWithSRGBRed:0.62 green:0.04 blue:0.04 alpha:1]:Ink(0.22)) setStroke];[tick stroke];
            }
            double db=m==0?self.leftDB:self.rightDB;double a=(-155+(db+60)/60*110)*M_PI/180;
            NSBezierPath *needle=[NSBezierPath bezierPath];needle.lineWidth=1;
            [needle moveToPoint:NSMakePoint(cx,cy+9)];[needle lineToPoint:NSMakePoint(cx+cos(a)*28,cy+9+sin(a)*30)];
            [Ink(0.16) setStroke];[needle stroke];
            Text(m==0?@"G":@"D",NSMakeRect(cx-4,cy-9,15,12),8,NSFontWeightSemibold,Ink(0.28));
            Text(@"LINE 6",NSMakeRect(cx-20,cy+16,48,13),9,NSFontWeightHeavy,Ink(0.74));
            [NSGraphicsContext restoreGraphicsState];
        }
        Text(@"MICROPHONES",NSMakeRect(31,101,135,13),8,NSFontWeightSemibold,Ink(0.68));
        Text(@"INSTRUMENT",NSMakeRect(171,101,113,13),8,NSFontWeightSemibold,Ink(0.68));
        Text(@"PHONES",NSMakeRect(468,101,59,13),8,NSFontWeightSemibold,Ink(0.68));
        Jack(NSMakePoint(56,155),21,YES,mic);Jack(NSMakePoint(111,155),21,YES,mic);
        Jack(NSMakePoint(195,155),17,NO,instrument);Jack(NSMakePoint(244,155),17,NO,instrument);
        Jack(NSMakePoint(491,155),18,NO,NO);
        [Ink(0.04) setFill];[[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(146,157,12,12)] fill];
        Text(@"48V",NSMakeRect(141,136,28,12),7,NSFontWeightMedium,Ink(0.78));
        Text(@"1",NSMakeRect(54,181,20,12),8,NSFontWeightMedium,Ink(0.77));Text(@"2",NSMakeRect(109,181,20,12),8,NSFontWeightMedium,Ink(0.77));
        Text(@"NORM",NSMakeRect(180,127,39,12),7.5,NSFontWeightSemibold,Ink(0.84));Text(@"PAD",NSMakeRect(233,127,35,12),7.5,NSFontWeightSemibold,Ink(0.84));
        Text(@"FAÇADE",NSMakeRect(17,223,66,16),10,NSFontWeightSemibold,NSColor.secondaryLabelColor);
        Text(@"Aiguilles : entrée numérique G / D · commandes physiques illustrées",NSMakeRect(92,223,436,16),9,NSFontWeightRegular,NSColor.secondaryLabelColor);
    } else {
        NSGradient *rearRed=[[NSGradient alloc] initWithStartingColor:[NSColor colorWithSRGBRed:0.64 green:0.14 blue:0.22 alpha:1] endingColor:[NSColor colorWithSRGBRed:0.42 green:0.06 blue:0.12 alpha:1]];
        [rearRed drawInBezierPath:[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(20,120,500,74) xRadius:23 yRadius:23] angle:90];
        Text(@"ANALOG OUTS",NSMakeRect(32,101,93,15),7.5,NSFontWeightSemibold,Ink(0.70));
        Text(@"MONITOR IN",NSMakeRect(128,101,74,15),7.5,NSFontWeightSemibold,Ink(0.70));
        Text(@"S/PDIF",NSMakeRect(208,101,50,15),7.5,NSFontWeightSemibold,Ink(0.70));
        Text(@"USB",NSMakeRect(271,101,40,15),7.5,NSFontWeightSemibold,Ink(0.70));
        Text(@"FOOTSWITCHES",NSMakeRect(327,101,105,15),7.5,NSFontWeightSemibold,Ink(0.70));
        Text(@"LINE INPUTS",NSMakeRect(437,101,85,15),7.5,NSFontWeightSemibold,line?NSColor.systemPinkColor:Ink(0.70));
        Jack(NSMakePoint(52,155),14,NO,NO);Jack(NSMakePoint(97,155),14,NO,NO);
        Jack(NSMakePoint(162,155),14,NO,NO);Jack(NSMakePoint(227,155),10,NO,NO);
        Rounded(NSMakeRect(271,143,23,24),3,Ink(0.67));Rounded(NSMakeRect(274,146,17,18),1,Ink(0.10));
        Jack(NSMakePoint(349,155),14,NO,NO);Jack(NSMakePoint(394,155),14,NO,NO);
        Jack(NSMakePoint(455,155),14,NO,line);Jack(NSMakePoint(500,155),14,NO,line);
        NSArray *labels=@[@"1 / L",@"2 / R",@"Stéréo",@"OUT",@"1",@"2",@"1 / L",@"2 / R"];const CGFloat positions[]={40,85,146,215,346,391,443,488};
        for(NSUInteger i=0;i<labels.count;i++)Text(labels[i],NSMakeRect(positions[i],180,42,15),8,NSFontWeightMedium,Ink(0.79));
        Text(@"ARRIÈRE",NSMakeRect(17,223,66,16),10,NSFontWeightSemibold,NSColor.secondaryLabelColor);
        Text(@"Prises vues depuis l’arrière · pédales non gérées par Revival",NSMakeRect(106,223,416,16),9,NSFontWeightRegular,NSColor.secondaryLabelColor);
    }
    [NSGraphicsContext restoreGraphicsState];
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
