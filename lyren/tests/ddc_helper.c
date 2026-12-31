// The tests of ddc.c, with a pretended IOKit. This is linked without the real one, so it
// cannot reach a monitor whatever ddc.c does. monitor.sh builds and runs it.
#define main helper
#define usleep pretend_usleep
#define alarm pretend_alarm
#define send send_request
#include <unistd.h>
#include "../native/ddc.c"
#undef main
#undef send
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

unsigned pretend_alarm(unsigned seconds) {
    char text[32];
    snprintf(text, sizeof text, "alarm %u, ", seconds);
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

static int ask(const char *port, const char *digits, const char *maximum) {
    char *words[] = {"dispsync-ddc", (char *)port, (char *)digits, (char *)maximum, NULL};
    done[0] = 0;
    writes = 0;
    return helper(maximum ? 4 : 3, words);
}

static void check(int right, const char *what) {
    if (right) return;
    fprintf(stderr, "FAIL %s: %s\n", what, done);
    exit(1);
}

// Refused means that it did nothing at all, not even look for a service.
static long refused;
static void refuse_text(const char *digits, const char *maximum) {
    check(ask("dispext1", digits, maximum) == 2 && !done[0], digits);
    refused++;
}

static void digits_of(const uint8_t *bytes, int size, char *digits) {
    static const char all[] = "0123456789abcdef";
    for (int i = 0; i < size; i++) { *digits++ = all[bytes[i] >> 4]; *digits++ = all[bytes[i] & 15]; }
    *digits = 0;
}

// Without a maximum and with the highest one.
static void refuse(const uint8_t *bytes, int size) {
    char digits[64];
    digits_of(bytes, size, digits);
    refuse_text(digits, NULL);
    refuse_text(digits, "ffff");
}

static void set_checksum(uint8_t *set, int size) {
    set[size - 1] = 0x6E ^ 0x51;
    for (int i = 0; i < size - 1; i++) set[size - 1] ^= set[i];
}

static const char *set_done(const char *digits) {
    static char text[256];
    snprintf(text, sizeof text, "alarm 3, open 3, wait 10000, write 37 51 %s, wait 10000, write 37 51 %s, ", digits, digits);
    return text;
}

int main(void) {
    // The request that reads, damaged: one or two other bytes, and other lengths.
    uint8_t bytes[16] = {0};
    for (int a = 0; a < 4; a++) for (int b = a; b < 4; b++)
        for (int x = 0; x < 256; x++) for (int y = 0; y < 256; y++) {
            memcpy(bytes, get_request, 4);
            bytes[a] = (uint8_t)x;
            bytes[b] = (uint8_t)y;
            if (memcmp(bytes, get_request, 4) != 0) refuse(bytes, 4);
        }
    memcpy(bytes, get_request, 4);
    for (int size = 0; size <= 8; size++) if (size != 4) refuse(bytes, size);

    // Reading with a maximum, and setting without one.
    refuse_text("820110ac", "0064");
    refuse_text("84031000329a", NULL);

    // Every value: sent as it is with itself as the maximum, and refused with one less.
    char digits[64], maximum[8];
    for (int value = 0; value < 65536; value++) {
        uint8_t set[6] = {0x84, 0x03, 0x10, (uint8_t)(value >> 8), (uint8_t)value, 0};
        set_checksum(set, 6);
        digits_of(set, 6, digits);
        snprintf(maximum, sizeof maximum, "%04x", value);
        if (value > 0) {
            check(ask("dispext1", digits, maximum) == 0 && !strcmp(done, set_done(digits)), digits);
            snprintf(maximum, sizeof maximum, "%04x", value - 1);
        }
        refuse_text(digits, maximum);
        check(ask("dispext1", digits, "ffff") == 0 && !strcmp(done, set_done(digits)), digits);
        // Every wrong checksum of a few values, and one of each other.
        for (int x = 1; x < (value % 1000 == 50 ? 256 : 2); x++) {
            uint8_t wrong[6];
            memcpy(wrong, set, 6);
            wrong[5] ^= (uint8_t)x;
            refuse(wrong, 6);
        }
    }

    // Every other code, each with a right checksum and several values. Also as a request that
    // reads, and in every place of the header with every byte.
    int values[] = {0, 1, 50, 100, 255, 256, 65535};
    for (int code = 0; code < 256; code++) for (int i = 0; i < 7; i++) {
        uint8_t set[6] = {0x84, 0x03, (uint8_t)code, (uint8_t)(values[i] >> 8), (uint8_t)values[i], 0};
        set_checksum(set, 6);
        if (code != 0x10) refuse(set, 6);
        for (int place = 0; place < 2; place++) {
            uint8_t other[6] = {0x84, 0x03, 0x10, set[3], set[4], 0};
            if (other[place] == code) continue;
            other[place] = (uint8_t)code;
            set_checksum(other, 6);
            refuse(other, 6);
        }
        uint8_t get[4] = {0x82, 0x01, (uint8_t)code, 0};
        set_checksum(get, 4);
        if (code != 0x10) refuse(get, 4);
    }

    // The request for 50, damaged: one or two other bytes. Those that are a request for
    // another value all the same are counted, and are the ones that differ in the value and
    // the checksum, or in both bytes of the value.
    const uint8_t fifty[6] = {0x84, 0x03, 0x10, 0x00, 0x32, 0x9A};
    long valid = 0;
    for (int a = 0; a < 6; a++) for (int b = a + 1; b < 6; b++)
        for (int x = 0; x < 256; x++) for (int y = 0; y < 256; y++) {
            memcpy(bytes, fifty, 6);
            bytes[a] = (uint8_t)x;
            bytes[b] = (uint8_t)y;
            uint8_t right[6];
            memcpy(right, bytes, 6);
            set_checksum(right, 6);
            if (!memcmp(bytes, fifty, 3) && !memcmp(bytes, right, 6)) { valid++; continue; }
            refuse(bytes, 6);
        }
    // 256 for each of those three pairs of places, and the request itself in the other 12.
    check(valid == 3 * 256 + 12, "the number of requests that are right all the same");

    // Other lengths: cut off, longer, and with a right checksum for the length. The last one
    // is "Save Current Settings".
    for (int size = 1; size <= 12; size++) {
        if (size == 6) continue;
        memset(bytes, 0, sizeof bytes);
        memcpy(bytes, fifty, 6);
        refuse(bytes, size);
        set_checksum(bytes, size);
        refuse(bytes, size);
        bytes[0] = (uint8_t)(0x80 + size - 2);
        set_checksum(bytes, size);
        refuse(bytes, size);
    }
    uint8_t save[3] = {0x81, 0x0C, 0};
    set_checksum(save, 3);
    refuse(save, 3);

    // Other spellings of the request and of the maximum.
    const char *spelled[] = {"84031000329A", " 84031000329a", "84031000329a ", "0x84031000329a", "8403100032 9a",
        "84031000329", "84031000329a0", "8403100g329a", "84031000329a84031000329a", "840310+0329a", "840310 0329a", ""};
    for (int i = 0; i < 12; i++) refuse_text(spelled[i], "0064");
    const char *maxima[] = {"0000", "64", "100", "00064", "0064 ", " 064", "0x64", "+064", "-064", "006G", "00FF", ""};
    for (int i = 0; i < 12; i++) { refuse_text("84031000329a", maxima[i]); refuse_text("8403100000a8", maxima[i]); }
    refuse_text("820110AC", NULL);
    refuse_text(" 820110ac", NULL);
    char *words[] = {"dispsync-ddc", "dispext1", "84031000329a", "0064", "0064", NULL};
    done[0] = 0;
    check(helper(5, words) == 2 && helper(2, words) == 2 && helper(1, words) == 2 && !done[0], "a wrong number of words");

    // Both requests, with the times of the Swift version, and the right port.
    check(ask("dispext1", "820110ac", NULL) == 0 && !strcmp(done,
        "alarm 3, open 3, wait 10000, write 37 51 820110ac, wait 10000, write 37 51 820110ac, wait 50000, read 37 51 12"),
        "the request that reads");
    check(ask("dispext1", "84031000329a", "0064") == 0 && !strcmp(done, set_done("84031000329a")), "the request that sets");
    check(ask("dispext10", "820110ac", NULL) == 0 && strstr(done, "open 2, "), "the port dispext10");
    check(ask("dispext10", "84031000329a", "0064") == 0 && strstr(done, "open 2, "), "the port dispext10 to set");
    const char *absent[] = {"dispext0", "dispext", "disp0", "", "dispext100", "x"};
    for (int i = 0; i < 6; i++) {
        check(ask(absent[i], "820110ac", NULL) == 3 && !strstr(done, "open"), absent[i]);
        check(ask(absent[i], "84031000329a", "0064") == 3 && !strstr(done, "open"), absent[i]);
    }

    for (int sets = 0; sets < 2; sets++) {
        const char *request = sets ? "84031000329a" : "820110ac", *most = sets ? "0064" : NULL;
        failing_write = 1;
        check(ask("dispext1", request, most) == 1 && writes == 1, "a failed first write");
        failing_write = 2;
        check(ask("dispext1", request, most) == 1 && writes == 2 && !strstr(done, "read"), "a failed second write");
        failing_write = 0;
    }
    failing_read = 1;
    check(ask("dispext1", "820110ac", NULL) == 1, "a failed read");
    fprintf(stderr, "ok: the helper refused %ld other inputs, and sent only the two requests for the brightness\n", refused);
}
