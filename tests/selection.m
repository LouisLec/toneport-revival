#import "../app/UX2Views.h"
#include <assert.h>
int main(void) { @autoreleasepool {
    assert(UX2SelectedPorts(nil,nil)==0);
    assert(UX2SelectedPorts(@"unknown",@"left-mono")==0);
    assert(UX2SelectedPorts(@"mic",nil)==(UX2Mic1|UX2Mic2));
    assert(UX2SelectedPorts(@"mic",@"stereo")== (UX2Mic1|UX2Mic2));
    assert(UX2SelectedPorts(@"mic",@"left-mono")==UX2Mic1);
    assert(UX2SelectedPorts(@"mic",@"right-mono")==UX2Mic2);
    assert(UX2SelectedPorts(@"mic",@"swap")== (UX2Mic1|UX2Mic2));
    assert(UX2SelectedPorts(@"line",@"stereo")== (UX2Line1|UX2Line2));
    assert(UX2SelectedPorts(@"line",@"left-mono")==UX2Line1);
    assert(UX2SelectedPorts(@"line",@"right-mono")==UX2Line2);
    assert(UX2SelectedPorts(@"instrument",@"left-mono")==UX2Instrument);
    assert(UX2SelectedPorts(@"inst-mic",@"right-mono")== (UX2Instrument|UX2Mic1));
    puts("PASS: selected source groups and mono routing; unknown source has no highlight, Norm/Pad stays a group.");
} }
