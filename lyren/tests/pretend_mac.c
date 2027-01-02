// Plays the Mac for the program in sync.lyr: its displays with the brightness slider, the I/O
// Registry, and the monitors behind I2C. Linked into the program in front of the frameworks, so
// it cannot reach a monitor or the real slider whatever it does. Only pretend_build.sh uses this, and looks at the imports of what comes out.
#include "pretend_mac.h"
#include <CoreFoundation/CoreFoundation.h>
#include <fcntl.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

static struct pretend_mac *mac;

static double now(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e9; }

__attribute__((constructor)) static void open_mac(void) {
    const char *path = getenv("PRETEND_MAC");
    int file = path ? open(path, O_RDWR) : -1;
    if (file >= 0) mac = mmap(NULL, sizeof *mac, PROT_READ | PROT_WRITE, MAP_SHARED, file, 0);
    if (file < 0 || mac == MAP_FAILED) {
        fprintf(stderr, "pretend_mac: no file in PRETEND_MAC\n");
        _exit(9);
    }
}

// The monitors.

struct handle { struct pretend_monitor *monitor; uint32_t era; };

static struct pretend_monitor *monitor_of(uint32_t proxy);

CFTypeRef IOAVServiceCreateWithService(CFAllocatorRef allocator, uint32_t proxy) {
    struct handle handle = {monitor_of(proxy), proxy / 100};
    return CFDataCreate(allocator, (void *)&handle, sizeof handle);
}

// Nothing if the handle does not work any more.
static struct pretend_monitor *behind(CFTypeRef handle) {
    const struct handle *it = (void *)CFDataGetBytePtr(handle);
    return it->era == it->monitor->era ? it->monitor : NULL;
}

static uint8_t sum(uint8_t start, const uint8_t *data, int count) {
    for (int i = 0; i < count; i++) start ^= data[i];
    return start;
}

static uint32_t all_replies(void) {
    uint32_t count = 0;
    for (int i = 0; i < MONITORS; i++) count += mac->monitors[i].reads;
    return count;
}

int32_t IOAVServiceWriteI2C(CFTypeRef handle, uint32_t chip, uint32_t address, void *buffer, uint32_t length) {
    struct pretend_monitor *monitor = behind(handle);
    const uint8_t *data = buffer;
    if (!monitor) return -536870212;
    while (monitor->hangs) sleep(1);
    if (!monitor->is_there || !monitor->answers) return -536870212;
    static const uint8_t ask[] = {0x82, 0x01, 0x10, 0xAC};
    if (chip == 0x37 && address == 0x51 && length == sizeof ask && !memcmp(data, ask, sizeof ask)) return 0;
    uint32_t value = length == 6 ? data[3] << 8 | data[4] : 0;
    if (chip != 0x37 || address != 0x51 || length != 6 || data[0] != 0x84 || data[1] != 3 || data[2] != 0x10
        || data[5] != sum(0x6E ^ 0x51, data, 5) || value > monitor->max) {
        mac->wrong++;
        return -536870212;
    }
    // Each request comes twice. The second one is no other change.
    if (monitor->sends % 2 == 0) {
        uint32_t n = monitor->sends / 2 % MOST_SENDS;
        monitor->sent[n].at = now();
        monitor->sent[n].value = value;
        monitor->sent[n].replies = all_replies();
    }
    monitor->sends++;
    if (monitor->takes) monitor->value = value;
    return 0;
}

int32_t IOAVServiceReadI2C(CFTypeRef handle, uint32_t chip, uint32_t address, void *buffer, uint32_t length) {
    struct pretend_monitor *monitor = behind(handle);
    if (chip != 0x37 || address != 0x51 || length != 12) { mac->wrong++; return -536870212; }
    if (!monitor || !monitor->is_there || !monitor->answers) return -536870212;
    monitor->reads++;
    uint8_t reply[12] = {0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, monitor->max >> 8, monitor->max, monitor->value >> 8, monitor->value};
    reply[10] = sum(0x50, reply, 10) ^ (monitor->answers == 2 || (monitor->answers == 3 && monitor->reads % 2));
    memcpy(buffer, reply, sizeof reply);
    return 0;
}

// The displays. The built-in one is 1, and the others are from 2 on.

int32_t CGGetOnlineDisplayList(uint32_t most, uint32_t *ids, uint32_t *count) {
    (void)most;
    *count = 0;
    if (mac->is_lid_open) ids[(*count)++] = 1;
    for (int i = 0; i < MONITORS; i++) if (mac->monitors[i].is_there) ids[(*count)++] = 2 + i;
    return 0;
}
uint32_t CGDisplayIsBuiltin(uint32_t id) { return id == 1; }
uint32_t CGDisplayIsOnline(uint32_t id) { return id == 1 ? mac->is_lid_open : mac->monitors[id - 2].is_there; }
int32_t DisplayServicesGetBrightness(uint32_t id, float *value) {
    if (id != 1 || !mac->is_lid_open || !(mac->slider >= 0)) return -1;
    *value = mac->slider;
    return 0;
}
int32_t DisplayServicesSetBrightness(uint32_t id, float value) {
    if (id != 1 || !mac->is_lid_open || !(value >= 0 && value <= 1)) { mac->wrong++; return -1; }
    mac->slides++;
    mac->slider = value;
    mac->nits = value * NITS_AT_MOST;
    return 0;
}
float CoreDisplay_Display_GetCurrentHeadroom(uint32_t id) { (void)id; return mac->headroom; }

// The I/O Registry. Entry 1 is the built-in display and 2 its connection. 10 to 17 are the
// monitors, and 20 to 27 their connections, with 100 more for each new era. Above 100 there
// are lists, which give the entries from the one in their last two digits on.

static struct pretend_monitor *monitor_of(uint32_t proxy) { return &mac->monitors[proxy % 10]; }

static int is_gone(uint32_t entry) { return entry >= 10 && !mac->monitors[entry % 10].is_there; }

CFMutableDictionaryRef IOServiceMatching(const char *name) {
    CFMutableDictionaryRef wish = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    CFDictionarySetValue(wish, "connections", strcmp(name, "DCPAVServiceProxy") ? NULL : wish);
    return wish;
}
static uint32_t lists[16];
int32_t IOServiceGetMatchingServices(uint32_t port, CFDictionaryRef wish, uint32_t *all) {
    (void)port;
    static uint32_t count;
    *all = 100 + count;
    lists[count++ % 16] = CFDictionaryGetCountOfValue(wish, wish) ? 2 : 1;
    count %= 16;
    CFRelease(wish);
    return 0;
}
uint32_t IOIteratorNext(uint32_t all) {
    uint32_t *next = &lists[all - 100], found;
    do {
        found = *next;
        *next = found < 10 ? found * 10 : found % 10 < MONITORS - 1 ? found + 1 : 0;
    } while (found && is_gone(found));
    return found < 20 ? found : found + 100 * mac->monitors[found % 10].era;
}
int32_t IOObjectRelease(uint32_t entry) { (void)entry; return 0; }
CFStringRef IORegistryEntryCopyPath(uint32_t entry, const char *plane) {
    (void)plane;
    if (is_gone(entry)) return NULL;
    return entry < 10
        ? CFStringCreateWithFormat(NULL, NULL, CFSTR("IOService:/arm-io/disp0@88000000/%u"), entry)
        : CFStringCreateWithFormat(NULL, NULL, CFSTR("IOService:/arm-io/dispext%u@%u/x"), 1 + entry % 10 * 9, entry);
}
CFTypeRef IORegistryEntryCreateCFProperty(uint32_t entry, CFStringRef key, CFAllocatorRef allocator, uint32_t options) {
    (void)allocator, (void)options;
    if (is_gone(entry)) return NULL;
    if (CFEqual(key, CFSTR("Location"))) return CFRetain(entry == 2 ? CFSTR("Embedded") : CFSTR("External"));
    if (entry == 1 && CFEqual(key, CFSTR("IOMFBBrightnessLevel"))) {
        static int step = 4;
        if (mac->is_restless) {
            if (mac->nits + step < 0 || mac->nits + step > NITS_AT_MOST) step = -step;
            mac->nits += step;
        }
        int64_t level = llround(mac->nits * mac->headroom * 65536);
        return CFNumberCreate(NULL, kCFNumberSInt64Type, &level);
    }
    if (entry < 10) return NULL;
    if (CFEqual(key, CFSTR("EDID UUID"))) return CFStringCreateWithFormat(NULL, NULL, CFSTR("UUID-%u"), mac->monitors[entry % 10].serial);
    if (!CFEqual(key, CFSTR("DisplayAttributes"))) return NULL;
    int64_t number = mac->monitors[entry % 10].serial;
    const void *keys[] = {CFSTR("ProductName"), CFSTR("ManufacturerID"), CFSTR("SerialNumber")};
    const void *values[] = {
        CFStringCreateWithCString(NULL, mac->monitors[entry % 10].name, kCFStringEncodingUTF8), CFSTR("PRT"),
        CFNumberCreate(NULL, kCFNumberSInt64Type, &number)};
    const void *product = CFDictionaryCreate(NULL, keys, values, 3, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    const void *name = CFSTR("ProductAttributes");
    return CFDictionaryCreate(NULL, &name, &product, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
}
