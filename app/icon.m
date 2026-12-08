// Original vector icon, rendered offscreen at build time; no external artwork.
#import <Cocoa/Cocoa.h>
#include <math.h>
static NSColor *gray(CGFloat w) { return [NSColor colorWithWhite:w alpha:1]; }
static void roundFill(NSRect r,CGFloat radius,NSColor *color) {
    [color setFill]; [[NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius] fill];
}
int main(int argc,const char *argv[]) { @autoreleasepool {
    if(argc!=2) return 1;
    int sizes[]={16,32,128,256,512};
    for(int i=0;i<5;i++) for(int retina=1;retina<=2;retina++) {
        int px=sizes[i]*retina;
        NSBitmapImageRep *rep=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:px pixelsHigh:px bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        NSGraphicsContext *context=[NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
        [NSGraphicsContext saveGraphicsState]; [NSGraphicsContext setCurrentContext:context];
        NSAffineTransform *transform=[NSAffineTransform transform];[transform scaleBy:px/1024.0];[transform concat];
        NSShadow *shadow=[NSShadow new];shadow.shadowColor=[NSColor.blackColor colorWithAlphaComponent:.25];shadow.shadowBlurRadius=24;shadow.shadowOffset=NSMakeSize(0,-12);
        [NSGraphicsContext saveGraphicsState];[shadow set];roundFill(NSMakeRect(64,64,896,896),190,gray(.16));[NSGraphicsContext restoreGraphicsState];
        NSBezierPath *body=[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(64,64,896,896) xRadius:190 yRadius:190];
        NSGradient *metal=[[NSGradient alloc] initWithStartingColor:gray(.27) endingColor:gray(.08)];[metal drawInBezierPath:body angle:-90];
        [gray(.42) setStroke];body.lineWidth=3;[body stroke];
        roundFill(NSMakeRect(108,210,808,490),105,[NSColor colorWithSRGBRed:.55 green:.06 blue:.15 alpha:1]);
        for(int m=0;m<2;m++) {
            CGFloat x=320+m*384,y=474;
            [gray(.045) setFill];[[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x-171,y-171,342,342)] fill];
            NSBezierPath *face=[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x-151,y-151,302,302)];
            NSGradient *amber=[[NSGradient alloc] initWithStartingColor:[NSColor colorWithSRGBRed:1 green:.86 blue:.53 alpha:1] endingColor:[NSColor colorWithSRGBRed:.95 green:.55 blue:.16 alpha:1]];[amber drawInBezierPath:face angle:-90];
            for(int t=0;t<13;t++) {
                double a=(25+t*130.0/12)*M_PI/180;
                NSBezierPath *tick=[NSBezierPath bezierPath];tick.lineWidth=5;
                [tick moveToPoint:NSMakePoint(x+cos(a)*123,y-20+sin(a)*123)];[tick lineToPoint:NSMakePoint(x+cos(a)*109,y-20+sin(a)*109)];[gray(.23) setStroke];[tick stroke];
            }
            double angle=(m?72:113)*M_PI/180;
            NSBezierPath *needle=[NSBezierPath bezierPath];needle.lineWidth=7;[needle moveToPoint:NSMakePoint(x,y-48)];[needle lineToPoint:NSMakePoint(x+cos(angle)*116,y-20+sin(angle)*116)];[[NSColor colorWithSRGBRed:.55 green:.03 blue:.05 alpha:1] setStroke];[needle stroke];
            [gray(.1) setFill];[[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x-13,y-61,26,26)] fill];
        }
        roundFill(NSMakeRect(400,787,224,12),6,gray(.6));
        [NSGraphicsContext restoreGraphicsState];
        NSString *name=[NSString stringWithFormat:@"icon_%dx%d%@.png",sizes[i],sizes[i],retina==2?@"@2x":@""];
        NSString *path=[[NSString stringWithUTF8String:argv[1]] stringByAppendingPathComponent:name];
        if(![[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES])return 2;
    }
    return 0;
} }
