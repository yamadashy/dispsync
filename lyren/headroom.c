// The part of the Lyren version that is not Lyren. Prints the HDR headroom of the built-in
// display times 2^23, so that every float from 1 up is a whole number. Only reads.
//
// Lyren calls C with integers only and links nothing but libSystem, and this function
// returns a float and is in a framework. It is the one that the Swift version asks.
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>

extern float CoreDisplay_Display_GetCurrentHeadroom(CGDirectDisplayID display);

int main(void) {
    CGDirectDisplayID displays[16];
    uint32_t count = 0;
    CGGetOnlineDisplayList(16, displays, &count);
    for (uint32_t i = 0; i < count; i++) {
        if (!CGDisplayIsBuiltin(displays[i])) continue;
        double headroom = CoreDisplay_Display_GetCurrentHeadroom(displays[i]);
        if (!isfinite(headroom) || headroom < 0) return 2;
        printf("%.0f\n", headroom * 8388608);
        return 0;
    }
    return 1;  // no built-in display is online
}
