// The Mac that pretend_mac.c plays. Its file is shared between the program and the test, which
// changes it while the program runs.
#include <stdint.h>

#define MOST_SENDS 4096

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
    uint32_t is_lid_open;
    // Requests that were none of the two allowed ones.
    uint32_t wrong;
    struct pretend_monitor monitors[2];
};
