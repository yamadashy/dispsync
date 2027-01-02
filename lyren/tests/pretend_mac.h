// The Mac that pretend_mac.c plays. Its file is shared between the program and the test, which
// changes it while the program runs.
#include <stdint.h>

#define MOST_SENDS 4096
#define NITS_AT_MOST 400

struct pretend_monitor {
    uint32_t is_there;
    // With 2 its replies are broken.
    uint32_t answers;
    uint32_t takes, hangs;
    uint32_t value, max;
    uint32_t reads, sends;
    // With a new one there is a new connection, and the one from before does not work any more.
    uint32_t era;
    char name[32];
    struct { double at; uint32_t value; } sent[MOST_SENDS];
};

struct pretend_mac {
    double nits, headroom;
    // The brightness slider, from 0 to 1. The light only follows it when the program sets it.
    double slider;
    uint32_t slides;
    uint32_t is_lid_open;
    // Requests to a monitor that were none of the two allowed ones, and wrong values for the slider.
    uint32_t wrong;
    struct pretend_monitor monitors[2];
};
