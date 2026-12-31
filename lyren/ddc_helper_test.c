// The tests of ddc.c, with a pretended IOKit. This is linked without the real one, so it
// cannot reach a monitor whatever ddc.c does. test_monitor.sh builds and runs it.
#define main helper
#define usleep pretend_usleep
#include <unistd.h>
#include "ddc.c"
#undef main
#include <stdlib.h>

static char done[256];  // what the helper did, in order
static int writes, failing_write, failing_read;

static void note(const char *what) { strlcat(done, what, sizeof done); }

int pretend_usleep(useconds_t time) {
    char text[32];
    snprintf(text, sizeof text, "wait %u, ", time);
    note(text);
    return 0;
}

// Three services: the built-in display, dispext10, and dispext1.
static const char *paths[] = {
    "IOService:/arm-io/disp0/disp0:dcpav-service-epic:0/DCPAVServiceProxy",
    "IOService:/arm-io/dispext10/dispext10:dcpav-service-epic:0/DCPAVServiceProxy",
    "IOService:/arm-io/dispext1/dispext1:dcpav-service-epic:0/DCPAVServiceProxy",
};
static io_service_t upcoming;
CFMutableDictionaryRef IOServiceMatching(const char *name) { (void)name; return NULL; }
kern_return_t IOServiceGetMatchingServices(mach_port_t port, CFDictionaryRef dictionary, io_iterator_t *all) {
    (void)port, (void)dictionary;
    upcoming = 1;
    *all = 99;
    return 0;
}
io_object_t IOIteratorNext(io_iterator_t all) { (void)all; return upcoming <= 3 ? upcoming++ : 0; }
kern_return_t IOObjectRelease(io_object_t object) { (void)object; return 0; }
CFTypeRef IORegistryEntryCreateCFProperty(io_registry_entry_t entry, CFStringRef key, CFAllocatorRef allocator, IOOptionBits options) {
    (void)key, (void)allocator, (void)options;
    return CFRetain(entry == 1 ? CFSTR("Embedded") : CFSTR("External"));
}
CFStringRef IORegistryEntryCopyPath(io_registry_entry_t entry, const io_name_t plane) {
    (void)plane;
    return CFStringCreateWithCString(NULL, paths[entry - 1], kCFStringEncodingUTF8);
}
CFTypeRef IOAVServiceCreateWithService(CFAllocatorRef allocator, io_service_t service) {
    (void)allocator;
    char text[32];
    snprintf(text, sizeof text, "open %u, ", service);
    note(text);
    return CFRetain(CFSTR("service"));
}
IOReturn IOAVServiceWriteI2C(CFTypeRef service, uint32_t chip, uint32_t address, void *data, uint32_t size) {
    (void)service;
    char text[64];
    snprintf(text, sizeof text, "write %x %x ", chip, address);
    note(text);
    for (uint32_t i = 0; i < size; i++) { snprintf(text, sizeof text, "%02x", ((uint8_t *)data)[i]); note(text); }
    note(", ");
    return ++writes == failing_write;
}
IOReturn IOAVServiceReadI2C(CFTypeRef service, uint32_t chip, uint32_t address, void *data, uint32_t size) {
    (void)service;
    char text[64];
    snprintf(text, sizeof text, "read %x %x %u", chip, address, size);
    note(text);
    for (uint32_t i = 0; i < size; i++) ((uint8_t *)data)[i] = (uint8_t)(0xA0 + i);
    return failing_read;
}

static int ask(const char *port, const char *digits) {
    char *words[] = {"dispsync-ddc", (char *)port, (char *)digits, NULL};
    done[0] = 0;
    writes = 0;
    return helper(3, words);
}

static void check(int right, const char *what) {
    if (right) return;
    fprintf(stderr, "FAIL %s: %s\n", what, done);
    exit(1);
}

static long refused;
static void refuse(const uint8_t *bytes, int size) {
    char digits[32] = "";
    for (int i = 0; i < size; i++) snprintf(digits + 2 * i, 3, "%02x", bytes[i]);
    check(ask("dispext1", digits) == 2 && !done[0], digits);
    refused++;
}

int main(void) {
    // Anything but the one request is refused before a service is even looked for: one or
    // two other bytes, other lengths, and every request that sets the brightness.
    uint8_t bytes[8] = {0};
    memcpy(bytes, request, 4);
    for (int a = 0; a < 4; a++) for (int b = a; b < 4; b++)
        for (int x = 0; x < 256; x++) for (int y = 0; y < 256; y++) {
            memcpy(bytes, request, 4);
            bytes[a] = (uint8_t)x;
            bytes[b] = (uint8_t)y;
            if (memcmp(bytes, request, 4) != 0) refuse(bytes, 4);
        }
    memcpy(bytes, request, 4);
    for (int size = 0; size <= 8; size++) if (size != 4) refuse(bytes, size);
    for (int value = 0; value < 65536; value++) {
        uint8_t set[6] = {0x84, 0x03, 0x10, (uint8_t)(value >> 8), (uint8_t)value, 0};
        set[5] = 0x6E ^ 0x51 ^ set[0] ^ set[1] ^ set[2] ^ set[3] ^ set[4];
        refuse(set, 6);
    }
    char *words[] = {"dispsync-ddc", "dispext1", "820110ac", "8403100000a8", NULL};
    done[0] = 0;
    check(helper(4, words) == 2 && helper(2, words) == 2 && helper(1, words) == 2 && !done[0], "a wrong number of words");
    check(ask("dispext1", "820110AC") == 2 && ask("dispext1", " 820110ac") == 2 && !done[0], "another spelling");

    // The one request, with the times of the Swift version, and the right port.
    check(ask("dispext1", "820110ac") == 0 && !strcmp(done,
        "open 3, wait 10000, write 37 51 820110ac, wait 10000, write 37 51 820110ac, wait 50000, read 37 51 12"), "the request");
    check(ask("dispext10", "820110ac") == 0 && strstr(done, "open 2, "), "the port dispext10");
    const char *absent[] = {"dispext0", "dispext", "disp0", "", "dispext100", "x"};
    for (int i = 0; i < 6; i++) check(ask(absent[i], "820110ac") == 3 && !done[0], absent[i]);

    failing_write = 1;
    check(ask("dispext1", "820110ac") == 1 && writes == 1, "a failed first write");
    failing_write = 2;
    check(ask("dispext1", "820110ac") == 1 && writes == 2 && !strstr(done, "read"), "a failed second write");
    failing_write = 0;
    failing_read = 1;
    check(ask("dispext1", "820110ac") == 1, "a failed read");
    fprintf(stderr, "ok: the helper refused %ld other inputs and sent only the one that reads\n", refused);
}
