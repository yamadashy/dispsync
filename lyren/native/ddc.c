// The part of monitor.lyr that is not Lyren: it carries one request to an external monitor
// and prints the reply. The calls take raw pointers, which Lyren would not check either, and
// so this stays a gate of its own in front of the monitor.
//
//   dispsync-ddc PORT 820110ac              asks for the brightness
//   dispsync-ddc PORT 84031000329a 0064     sets it, here to 50 of a maximum of 100
//
// PORT is dispext0 and so on, the rest are hexadecimal digits. It takes these two requests
// and no others, and compares them before it looks for a monitor. It never sends bytes from
// outside: it builds them again from the value. The maximum comes from the caller, which has
// just read it. Reading it here too would need the checks and tries of ddc.lyr again in C.
// It reports with its status:
//   0 done, with the reply to the first request in hexadecimal digits
//   1 a failed transfer   2 a refused request   3 no such port
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <ctype.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

// Private functions of IOKit, as in ExternalDisplay.swift.
extern CFTypeRef IOAVServiceCreateWithService(CFAllocatorRef allocator, io_service_t service);
extern IOReturn IOAVServiceReadI2C(CFTypeRef service, uint32_t chip, uint32_t address, void *data, uint32_t size);
extern IOReturn IOAVServiceWriteI2C(CFTypeRef service, uint32_t chip, uint32_t address, void *data, uint32_t size);

// "Get VCP Feature" (01) for the brightness (10), with its length and checksum.
static const uint8_t get_request[4] = {0x82, 0x01, 0x10, 0xAC};
static const char get_digits[] = "820110ac";

// The number in four hexadecimal digits, small letters only, or -1.
static int number_in(const char *digits) {
    int number = 0;
    for (int i = 0; i < 4; i++) {
        char c = digits[i];
        if (c >= '0' && c <= '9') number = number * 16 + c - '0';
        else if (c >= 'a' && c <= 'f') number = number * 16 + c - 'a' + 10;
        else return -1;
    }
    return number;
}

// Builds "Set VCP Feature" (03) for the brightness (10) from the value in the digits.
// Returns 0 unless the digits are exactly that request, for a value up to the maximum.
static int make_set(const char *digits, const char *maximum, uint8_t set[6]) {
    if (strlen(digits) != 12 || strlen(maximum) != 4) return 0;
    int value = number_in(digits + 6), max = number_in(maximum);
    if (value < 0 || max < 1 || value > max) return 0;
    uint8_t high = (uint8_t)(value >> 8), low = (uint8_t)value;
    uint8_t made[6] = {0x84, 0x03, 0x10, high, low, 0x6E ^ 0x51 ^ 0x84 ^ 0x03 ^ 0x10 ^ high ^ low};
    char text[13];
    for (int i = 0; i < 6; i++) snprintf(text + 2 * i, 3, "%02x", made[i]);
    if (strcmp(digits, text) != 0) return 0;
    memcpy(set, made, 6);
    return 1;
}

// Whether the service is the external one below this port. dispext1 is not dispext10.
static int is_at(io_service_t service, const char *port) {
    int found = 0;
    CFTypeRef location = IORegistryEntryCreateCFProperty(service, CFSTR("Location"), NULL, 0);
    CFStringRef path = IORegistryEntryCopyPath(service, kIOServicePlane);
    char text[4096];
    if (location && CFEqual(location, CFSTR("External")) && path && CFStringGetCString(path, text, sizeof text, kCFStringEncodingUTF8)) {
        const char *at = strstr(text, port);
        found = at && !isdigit((unsigned char)at[strlen(port)]);
    }
    if (location) CFRelease(location);
    if (path) CFRelease(path);
    return found;
}

static CFTypeRef service_at(const char *port) {
    io_iterator_t all = 0;
    if (IOServiceGetMatchingServices(0, IOServiceMatching("DCPAVServiceProxy"), &all)) return NULL;
    CFTypeRef found = NULL;
    for (io_service_t next; !found && (next = IOIteratorNext(all)); IOObjectRelease(next))
        if (is_at(next, port)) found = IOAVServiceCreateWithService(NULL, next);
    IOObjectRelease(all);
    return found;
}

// Sends a request twice, since a monitor sometimes misses the first one. This and the times
// are those of the Swift version.
static int send(CFTypeRef service, const uint8_t *request, uint32_t size) {
    for (int i = 0; i < 2; i++) {
        uint8_t copy[6];
        memcpy(copy, request, size);
        usleep(10000);
        if (IOAVServiceWriteI2C(service, 0x37, 0x51, copy, size)) return 0;
    }
    return 1;
}

int main(int count, char **words) {
    uint8_t set[6];
    int sets = count == 4;
    if (sets ? !make_set(words[2], words[3], set) : count != 3 || strcmp(words[2], get_digits) != 0) return 2;
    if (strncmp(words[1], "dispext", 7) != 0 || !isdigit((unsigned char)words[1][7])) return 3;
    alarm(3);  // ends this program if a transfer hangs, so that nobody waits for it forever
    CFTypeRef service = service_at(words[1]);
    if (!service) return 3;

    if (sets) return !send(service, set, sizeof set);
    if (!send(service, get_request, sizeof get_request)) return 1;
    usleep(50000);
    uint8_t reply[12] = {0};
    if (IOAVServiceReadI2C(service, 0x37, 0x51, reply, sizeof reply)) return 1;
    for (size_t i = 0; i < sizeof reply; i++) printf("%02x", reply[i]);
    printf("\n");
    return 0;
}
