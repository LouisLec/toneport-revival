// SPDX-License-Identifier: MIT
// Non-destructive TonePort UX2 USB access probe. No vendor writes or resets.
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/usb/IOUSBLib.h>
#include <mach/mach_error.h>
#include <stdio.h>
#include <string.h>

static void report(const char *step, IOReturn result) {
    printf("%s: 0x%08x (%s)\n", step, (unsigned)result, mach_error_string(result));
}

static void number(CFMutableDictionaryRef dict, CFStringRef key, int value) {
    CFNumberRef n = CFNumberCreate(NULL, kCFNumberIntType, &value);
    CFDictionarySetValue(dict, key, n);
    CFRelease(n);
}

int main(int argc, char **argv) {
    if (argc > 2 || (argc == 2 && strcmp(argv[1], "--open") != 0)) {
        fprintf(stderr, "Usage: %s [--open]\n", argv[0]);
        return 2;
    }
    CFMutableDictionaryRef match = IOServiceMatching("IOUSBHostDevice");
    if (!match) return 1;
    number(match, CFSTR("idVendor"), 0x0e41);
    number(match, CFSTR("idProduct"), 0x4142);
    io_iterator_t iter = IO_OBJECT_NULL;
    IOReturn result = IOServiceGetMatchingServices(kIOMainPortDefault, match, &iter);
    if (result != kIOReturnSuccess) { report("Enumeration", result); return 1; }
    io_service_t service = IOIteratorNext(iter);
    IOObjectRelease(iter);
    if (!service) { puts("TonePort UX2 0e41:4142 absent from USB registry."); return 3; }
    puts("TonePort UX2 0e41:4142 present on USB.");
    IOCFPlugInInterface **plugin = NULL;
    SInt32 score = 0;
    result = IOCreatePlugInInterfaceForService(service, kIOUSBDeviceUserClientTypeID,
                                              kIOCFPlugInInterfaceID, &plugin, &score);
    IOObjectRelease(service);
    report("USB user client", result);
    if (result != kIOReturnSuccess || !plugin) return 4;
    IOUSBDeviceInterface **device = NULL;
    HRESULT hr = (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID),
                                            (LPVOID *)&device);
    IODestroyPlugInInterface(plugin);
    if (hr || !device) { fprintf(stderr, "QueryInterface: 0x%08x\n", (unsigned)hr); return 4; }
    UInt8 count = 0;
    result = (*device)->GetNumberOfConfigurations(device, &count);
    report("Read configuration count", result);
    int status = result == kIOReturnSuccess ? 0 : 5;
    for (UInt8 i = 0; !status && i < count; ++i) {
        IOUSBConfigurationDescriptorPtr config = NULL;
        result = (*device)->GetConfigurationDescriptorPtr(device, i, &config);
        if (result || !config) { report("Read descriptors", result); status = 5; break; }
        unsigned total = CFSwapInt16LittleToHost(config->wTotalLength);
        printf("Configuration %u, %u bytes\n", config->bConfigurationValue, total);
        const unsigned char *bytes = (const unsigned char *)config;
        for (unsigned offset = 0; offset + 2 <= total;) {
            unsigned len = bytes[offset];
            if (len < 2 || len > total - offset) { puts("Malformed descriptor"); status = 5; break; }
            printf("  descriptor:");
            for (unsigned j = 0; j < len; ++j) printf(" %02x", bytes[offset + j]);
            puts("");
            offset += len;
        }
    }
    if (argc == 2) {
        result = (*device)->USBDeviceOpen(device);
        report("USBDeviceOpen (no seize)", result);
        if (result == kIOReturnSuccess) {
            report("USBDeviceClose", (*device)->USBDeviceClose(device));
        } else status = 6;
    }
    (*device)->Release(device);
    return status;
}
