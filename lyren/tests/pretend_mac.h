// The Mac that pretend_mac.c plays. Its file is shared between the program and the test, which
// changes it while the program runs.
#include <stdint.h>

#define MOST_SENDS 4096
#define NITS_AT_MOST 400
#define MONITORS 8

struct pretend_monitor {
    uint32_t is_there;
    // With 2 its replies are broken, and with 3 each other one.
    uint32_t answers;
    uint32_t takes, hangs;
    uint32_t value, max;
    uint32_t reads, sends;
    // With a new one there is a new connection, and the one from before does not work any more.
    uint32_t era;
    // Two of one model can have the same, which then stands for none.
    uint32_t serial;
    char name[32];
    // With the number of all replies until then, from any monitor.
    struct { double at; uint32_t value, replies; } sent[MOST_SENDS];
};

struct pretend_mac {
    double nits, headroom;
    // The brightness slider, from 0 to 1. The light only follows it when the program sets it.
    double slider;
    uint32_t slides;
    uint32_t is_lid_open;
    // Then each look finds the light 4 nits further, up and down, so there is always something to send.
    uint32_t is_restless;
    // Requests to a monitor that were none of the two allowed ones, and wrong values for the slider.
    uint32_t wrong;
    struct pretend_monitor monitors[MONITORS];
};
