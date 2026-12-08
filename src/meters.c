// Experimental UX2 needle control; request fields recovered from the installed
// Line6AudioUniversal 1.0.0 SetUSBMeters function. See research/meters.md.
// No enable, reset, seize, firmware write, or previous-position restoration.
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/usb/IOUSBLib.h>
#include <mach/mach_error.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>

static void usage(const char *name) {
    printf("Experimental TonePort UX2 needle control (calibration unverified).\n"
           "Usage: %s --raw LEFT RIGHT [--dry-run]\n"
           "       %s --off [--dry-run]\n"
           "       %s --self-test\n"
           "Raw positions are decimal bytes 0..255, not dB. Channel order needs\n"
           "visual verification. --off sends 0,0; it does not power off the UX2.\n"
           "Default/help sends nothing. Previous positions are not restored.\n",
           name, name, name);
}

static bool byte_argument(const char *s, unsigned char *out) {
    if (!*s) return false;
    unsigned value = 0;
    for (const char *p = s; *p; ++p) {
        if (*p < '0' || *p > '9') return false;
        value = value * 10 + (unsigned)(*p - '0');
        if (value > 255) return false;
    }
    *out = (unsigned char)value;
    return true;
}

static IOUSBDevRequest packet(unsigned char first, unsigned char second) {
    IOUSBDevRequest r = {0};
    r.bmRequestType = 0x40;
    r.bRequest = 0x67;
    r.wValue = 0x0601;
    r.wIndex = (UInt16)(first | ((UInt16)second << 8));
    return r;
}

static int self_test(void) {
    unsigned char byte = 0;
    const char *invalid[] = {"", "-1", "+1", "256", "99999999999999999", "12x", " 1"};
    for (unsigned i = 0; i < sizeof(invalid)/sizeof(invalid[0]); ++i)
        if (byte_argument(invalid[i], &byte)) return 1;
    if (!byte_argument("255", &byte) || byte != 255 ||
        !byte_argument("0", &byte) || byte != 0) return 1;
    IOUSBDevRequest r = packet(0x12, 0x34);
    if (r.bmRequestType != 0x40 || r.bRequest != 0x67 || r.wValue != 0x0601 ||
        r.wIndex != 0x3412 || r.wLength || r.pData || r.wLenDone) return 1;
    puts("PASS: decimal byte bounds and vendor setup packet. No USB access.");
    return 0;
}

static void report(const char *step, IOReturn result) {
    fprintf(stderr, "%s: 0x%08x (%s)\n", step, (unsigned)result, mach_error_string(result));
}

static bool number(CFMutableDictionaryRef d, CFStringRef key, int value) {
    CFNumberRef n = CFNumberCreate(NULL, kCFNumberIntType, &value);
    if (!n) return false;
    CFDictionarySetValue(d, key, n);
    CFRelease(n);
    return true;
}

static int send_packet(IOUSBDevRequest *r) {
    CFMutableDictionaryRef match = IOServiceMatching("IOUSBHostDevice");
    if (!match) return 1;
    if (!number(match, CFSTR("idVendor"), 0x0e41) ||
        !number(match, CFSTR("idProduct"), 0x4142)) {
        CFRelease(match);
        return 1;
    }
    io_iterator_t iter = IO_OBJECT_NULL;
    IOReturn result = IOServiceGetMatchingServices(kIOMainPortDefault, match, &iter);
    if (result) { report("Enumeration", result); return 1; }
    io_service_t service = IOIteratorNext(iter);
    io_service_t another = IOIteratorNext(iter);
    IOObjectRelease(iter);
    if (another) {
        IOObjectRelease(another);
        IOObjectRelease(service);
        fputs("More than one UX2: refusing ambiguous hardware target.\n", stderr);
        return 3;
    }
    if (!service) { fputs("TonePort UX2 0e41:4142 not found.\n", stderr); return 3; }
    IOCFPlugInInterface **plugin = NULL;
    SInt32 score = 0;
    result = IOCreatePlugInInterfaceForService(service, kIOUSBDeviceUserClientTypeID,
                                              kIOCFPlugInInterfaceID, &plugin, &score);
    IOObjectRelease(service);
    if (result || !plugin) { report("USB user client", result); return 4; }
    IOUSBDeviceInterface **device = NULL;
    HRESULT hr = (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID),
                                          (LPVOID *)&device);
    IODestroyPlugInInterface(plugin);
    if (hr || !device) {
        fprintf(stderr, "QueryInterface: 0x%08x\n", (unsigned)hr);
        return 4;
    }
    result = (*device)->USBDeviceOpen(device);
    if (result) {
        report("USBDeviceOpen (no seize)", result);
        (*device)->Release(device);
        return 5;
    }
    result = (*device)->DeviceRequest(device, r);
    report("Needle command", result);
    IOReturn closed = (*device)->USBDeviceClose(device);
    (*device)->Release(device);
    if (closed) report("USBDeviceClose", closed);
    if (result || closed) return 6;
    puts("Command accepted. Verify physical needles; audio streaming was not tested.");
    return 0;
}

int main(int argc, char **argv) {
    if (argc == 1 || (argc == 2 && !strcmp(argv[1], "--help"))) {
        usage(argv[0]);
        return 0;
    }
    if (argc == 2 && !strcmp(argv[1], "--self-test")) return self_test();
    bool dry_run = false;
    unsigned char first = 0, second = 0;
    int consumed = 0;
    if (argc >= 4 && !strcmp(argv[1], "--raw") &&
        byte_argument(argv[2], &first) && byte_argument(argv[3], &second)) {
        consumed = 4;
    } else if (argc >= 2 && !strcmp(argv[1], "--off")) consumed = 2;
    if (consumed && argc == consumed + 1 && !strcmp(argv[consumed], "--dry-run")) {
        dry_run = true;
        ++consumed;
    }
    if (!consumed || consumed != argc) { usage(argv[0]); return 2; }
    IOUSBDevRequest r = packet(first, second);
    printf("%s: USB 0e41:4142, type=0x40 request=0x67 value=0x0601 index=0x%04x length=0\n",
           dry_run ? "DRY RUN" : "EXPERIMENTAL", r.wIndex);
    printf("Raw needle values: %u, %u. Previous positions will not be restored.\n", first, second);
    fflush(stdout);
    return dry_run ? 0 : send_packet(&r);
}
