#include "UX2Engine.h"
#include <stdio.h>
int main(void) {
    int result = ux2_engine_self_test();
    if (result) fprintf(stderr, "Engine offline test failed at case %d.\n", result);
    else puts("Engine PCM/conversion/cadence/source/meter/ring/clock tests passed; no USB I/O.");
    return result;
}
