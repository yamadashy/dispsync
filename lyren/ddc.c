// The part of monitor.lyr that is not Lyren: it carries one request to an external monitor
// and prints the reply. Lyren cannot do this, since the calls take pointers and are in a
// framework.
//
//   dispsync-ddc PORT REQUEST     PORT is dispext0 and so on, REQUEST hexadecimal digits
//
// It can only read. The one request that it takes asks for the brightness, and it sends its
// own constant copy of that one, never bytes from outside. It reports with its status:
//   0 a reply, in hexadecimal digits   1 a failed transfer   2 a refused request   3 no such port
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
static const uint8_t request[4] = {0x82, 0x01, 0x10, 0xAC};
static const char request_digits[] = "820110ac";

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

int main(int count, char **words) {
    if (count != 3 || strcmp(words[2], request_digits) != 0) return 2;
    if (strncmp(words[1], "dispext", 7) != 0 || !isdigit((unsigned char)words[1][7])) return 3;
    CFTypeRef service = service_at(words[1]);
    if (!service) return 3;

    // The times are those of the Swift version, and so is sending twice, since a monitor
    // sometimes misses the first one.
    for (int i = 0; i < 2; i++) {
        uint8_t copy[sizeof request];
        memcpy(copy, request, sizeof request);
        usleep(10000);
        if (IOAVServiceWriteI2C(service, 0x37, 0x51, copy, sizeof copy)) return 1;
    }
    usleep(50000);
    uint8_t reply[12] = {0};
    if (IOAVServiceReadI2C(service, 0x37, 0x51, reply, sizeof reply)) return 1;
    for (size_t i = 0; i < sizeof reply; i++) printf("%02x", reply[i]);
    printf("\n");
    return 0;
}
