// SPDX-License-Identifier: GPL-2.0-only
// Experimental TonePort UX2 capture, macOS user-space IOKit transport.
// USB initialization protocol adapted from Linux sound/usb/line6/{toneport,driver}.c
// Copyright (C) 2004-2010 Markus Grabner, Emil Myhrman (upstream protocol implementation).
// This is not a Core Audio driver. The OUT stream contains digital silence only.
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/usb/IOUSBLib.h>
#include <mach/mach_error.h>
#include <errno.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

enum { PACKET = 188, OUT_PACKET = 180, BLOCK = 32, QUEUE = 8, RATE = 44100,
       STARTUP_FRAMES = 500 };
typedef struct { bool started; size_t leading, packets, bytes; } PacketState;
typedef struct Capture Capture;
typedef struct {
    Capture *owner;
    UInt64 start;
    UInt32 count;
    IOUSBIsocFrame frames[BLOCK];
    IOUSBIsocFrame out_frames[BLOCK];
    unsigned char data[BLOCK * PACKET];
    unsigned char silence[BLOCK * OUT_PACKET];
    size_t index;
    bool submitted, completed, out_submitted, out_completed;
    IOReturn result, out_result;
} Transfer;
struct Capture {
    IOUSBInterfaceInterface **usb;
    Transfer *transfers;
    size_t count, next, pending, validated;
    UInt8 pipe, out_pipe;
    PacketState input;
    bool stopping, failed;
};
static volatile sig_atomic_t interrupted;
static void stop_signal(int sig) { (void)sig; interrupted = 1; }
static bool check(const char *step, IOReturn r) {
    printf("%s: 0x%08x (%s)\n", step, (unsigned)r, mach_error_string(r));
    return r == kIOReturnSuccess;
}
static bool acceptable(IOReturn r) {
    // A short isochronous packet is expected: request 188, usually receive 176/180.
    return r == kIOReturnSuccess || r == kIOReturnUnderrun;
}
static bool valid_packet(const IOUSBIsocFrame *f) {
    return acceptable(f->frStatus) && f->frActCount > 0 &&
           f->frActCount <= PACKET && f->frActCount % 4 == 0;
}
// Return 1 for PCM, 0 for bounded initial empty frames, -1 for a real gap/error.
static int classify_packet(PacketState *s, const IOUSBIsocFrame *f) {
    if (valid_packet(f)) {
        s->started = true; ++s->packets; s->bytes += f->frActCount; return 1;
    }
    if (acceptable(f->frStatus) && f->frActCount == 0 && !s->started &&
        s->leading < STARTUP_FRAMES) { ++s->leading; return 0; }
    return -1;
}
static UInt16 output_length(size_t frame) {
    // Fractional cadence follows the absolute stream offset, never the block offset.
    return (UInt16)((((frame + 1) * RATE / 1000) - (frame * RATE / 1000)) * 4);
}
static void prepare_packets(Transfer *t) {
    for (UInt32 i = 0; i < t->count; ++i) {
        t->frames[i].frReqCount = PACKET;
        t->out_frames[i].frReqCount = output_length(t->index * BLOCK + i);
    }
}
static void put16(unsigned char *p, uint16_t n) { p[0] = n; p[1] = n >> 8; }
static void put32(unsigned char *p, uint32_t n) {
    for (unsigned i = 0; i < 4; ++i) p[i] = n >> (i * 8);
}
static bool header(FILE *file, uint32_t bytes) {
    unsigned char h[44] = {0};
    memcpy(h, "RIFF", 4); put32(h + 4, bytes + 36); memcpy(h + 8, "WAVEfmt ", 8);
    put32(h + 16, 16); put16(h + 20, 1); put16(h + 22, 2);
    put32(h + 24, RATE); put32(h + 28, RATE * 4); put16(h + 32, 4);
    put16(h + 34, 16); memcpy(h + 36, "data", 4); put32(h + 40, bytes);
    return fwrite(h, 1, sizeof h, file) == sizeof h;
}
static bool write_transfer(FILE *file, const Transfer *t, PacketState *state,
                           uint32_t *written, uint32_t limit) {
    for (UInt32 j = 0; j < t->count; ++j) {
        int kind = classify_packet(state, &t->frames[j]);
        if (kind < 0) return false;
        if (kind == 0) continue;
        size_t n = t->frames[j].frActCount;
        if (n > limit - *written) n = limit - *written;
        // IOKit places each packet at the sum of the preceding requested lengths.
        // Actual lengths may be shorter; never copy the unused trailing bytes.
        if (fwrite(t->data + j * PACKET, 1, n, file) != n) return false;
        *written += (uint32_t)n;
    }
    return true;
}
static IOReturn control(IOUSBDeviceInterface182 **d, UInt8 direction, UInt16 value,
                        UInt16 index, void *data, UInt16 length) {
    IOUSBDevRequestTO req = {0};
    req.bmRequestType = direction | 0x40; req.bRequest = 0x67;
    req.wValue = value; req.wIndex = index; req.wLength = length; req.pData = data;
    req.noDataTimeout = 1000; req.completionTimeout = 1000;
    IOReturn r = (*d)->DeviceRequestTO(d, &req);
    if (!r && req.wLenDone != length) return kIOReturnUnderrun;
    return r;
}
static bool initialize(IOUSBDeviceInterface182 **d, UInt16 source) {
    uint32_t now = CFSwapInt32HostToLittle((uint32_t)time(NULL));
    if (!check("Write device time (0x80c6)", control(d, 0, 0x22, 0x80c6, &now, 4))) return false;
    unsigned char status = 0xff;
    for (unsigned i = 0; i < 50 && status == 0xff; ++i) {
        struct timespec delay = {0, 2000000}; nanosleep(&delay, NULL);
        IOReturn r = control(d, 0x80, 0x12, 0, &status, 1);
        if (r) { check("Read write status", r); return false; }
    }
    if (status != 0) { fprintf(stderr, "Device write status: 0x%02x\n", status); return false; }
    if (!check("Enable device", control(d, 0, 0x0301, 0, NULL, 0))) return false;
    if (!check("Select input", control(d, 0, source, 0, NULL, 0))) return false;
    struct timespec delay = {1, 0}; nanosleep(&delay, NULL);
    return true;
}
static void set_number(CFMutableDictionaryRef dict, CFStringRef key, int value) {
    CFNumberRef n = CFNumberCreate(NULL, kCFNumberIntType, &value);
    CFDictionarySetValue(dict, key, n); CFRelease(n);
}
static void *usb_interface(io_service_t service, CFUUIDRef client, CFUUIDRef uuid) {
    IOCFPlugInInterface **plugin = NULL; SInt32 score = 0; void *result = NULL;
    IOReturn r = IOCreatePlugInInterfaceForService(service, client, kIOCFPlugInInterfaceID,
                                                  &plugin, &score);
    if (!check("Create USB client", r) || !plugin) return NULL;
    HRESULT hr = (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(uuid), &result);
    IODestroyPlugInInterface(plugin);
    if (hr) { fprintf(stderr, "QueryInterface failed: 0x%08x\n", (unsigned)hr); return NULL; }
    return result;
}
static void submit_next(Capture *c);
static void completed_in(void *ref, IOReturn result, void *arg) {
    (void)arg;
    Transfer *t = ref; Capture *c = t->owner;
    t->completed = true; t->result = result; --c->pending;
    if (!c->stopping && !acceptable(result)) {
        check("Isochronous completion", result); c->failed = true; c->stopping = true;
    }
    if (!c->stopping) {
        // Validate in scheduled order even if completion notifications arrive out of order.
        while (c->validated < c->count && c->transfers[c->validated].completed && !c->stopping) {
            Transfer *ready = &c->transfers[c->validated++];
            for (UInt32 i = 0; i < ready->count; ++i) {
                if (classify_packet(&c->input, &ready->frames[i]) < 0) {
                    fprintf(stderr, "Invalid IN packet at USB frame %llu: status=0x%08x length=%u; "
                            "leading-empty=%zu data-packets=%zu\n", ready->start + i,
                            (unsigned)ready->frames[i].frStatus, ready->frames[i].frActCount,
                            c->input.leading, c->input.packets);
                    c->failed = true; c->stopping = true; break;
                }
            }
        }
    }
    if (!c->stopping && t->out_completed) submit_next(c);
}
static void completed_out(void *ref, IOReturn result, void *arg) {
    (void)arg;
    Transfer *t = ref; Capture *c = t->owner;
    t->out_completed = true; t->out_result = result; --c->pending;
    if (!c->stopping && !acceptable(result)) {
        check("Silent OUT completion", result); c->failed = true; c->stopping = true;
    }
    if (!c->stopping) {
        for (UInt32 i = 0; i < t->count; ++i) {
            IOUSBIsocFrame *f = &t->out_frames[i];
            if (!acceptable(f->frStatus) || f->frActCount != f->frReqCount) {
                fprintf(stderr, "Invalid OUT packet at USB frame %llu: status=0x%08x sent=%u expected=%u\n",
                        t->start + i, (unsigned)f->frStatus, f->frActCount, f->frReqCount);
                c->failed = true; c->stopping = true; break;
            }
        }
    }
    if (!c->stopping && t->completed) submit_next(c);
}
static void submit_next(Capture *c) {
    if (c->next == c->count || c->stopping) return;
    Transfer *t = &c->transfers[c->next++];
    prepare_packets(t);
    // Both endpoints start on the same USB frame. Zero-filled OUT buffers carry silence.
    IOReturn r = (*c->usb)->WriteIsochPipeAsync(c->usb, c->out_pipe, t->silence, t->start,
                                               t->count, t->out_frames, completed_out, t);
    if (r) { check("Submit silent output", r); c->failed = true; c->stopping = true; return; }
    t->out_submitted = true; ++c->pending;
    r = (*c->usb)->ReadIsochPipeAsync(c->usb, c->pipe, t->data, t->start,
                                     t->count, t->frames, completed_in, t);
    if (r) { check("Submit isochronous read", r); c->failed = true; c->stopping = true; }
    else { t->submitted = true; ++c->pending; }
}
static void diagnostics(const Capture *c) {
    size_t success = 0, nonempty = 0, empty = 0, errors = 0, bytes = 0, out_errors = 0;
    size_t in_completion_errors = 0, out_completion_errors = 0;
    UInt16 first[8] = {0}; unsigned first_count = 0;
    for (size_t i = 0; i < c->count; ++i) {
        const Transfer *t = &c->transfers[i];
        if (t->completed) {
            if (!acceptable(t->result)) ++in_completion_errors;
            for (UInt32 j = 0; j < t->count; ++j) {
                const IOUSBIsocFrame *f = &t->frames[j];
                if (acceptable(f->frStatus)) ++success;
                if (valid_packet(f)) {
                    ++nonempty; bytes += f->frActCount;
                    if (first_count < 8) first[first_count++] = f->frActCount;
                } else if (acceptable(f->frStatus) && f->frActCount == 0) ++empty;
                else ++errors;
            }
        }
        if (t->out_completed) {
            if (!acceptable(t->out_result)) ++out_completion_errors;
            for (UInt32 j = 0; j < t->count; ++j) {
                const IOUSBIsocFrame *f = &t->out_frames[j];
                if (!acceptable(f->frStatus) || f->frActCount != f->frReqCount) ++out_errors;
            }
        }
    }
    printf("IN diagnostics: accepted-status=%zu nonempty=%zu empty=%zu error=%zu payload-bytes=%zu; "
           "leading-empty=%zu; OUT packet-errors=%zu\n", success, nonempty, empty, errors, bytes,
           c->input.leading, out_errors);
    printf("Transfer completion errors: IN=%zu OUT=%zu (includes cancellation after failure).\n",
           in_completion_errors, out_completion_errors);
    printf("First nonempty IN lengths:");
    for (unsigned i = 0; i < first_count; ++i) printf(" %u", first[i]);
    puts(first_count ? "" : " none (no PCM received; this is not microphone silence)");
}
static int self_test(void) {
    IOUSBIsocFrame f = {0}; f.frActCount = 176;
    if (!valid_packet(&f)) return 1;
    f.frActCount = 180; f.frStatus = kIOReturnUnderrun;
    if (!valid_packet(&f)) return 1;
    f.frActCount = 189; if (valid_packet(&f)) return 1;
    f.frActCount = 177; if (valid_packet(&f)) return 1;
    f.frActCount = 0; if (valid_packet(&f)) return 1;
    f.frActCount = 176; f.frStatus = kIOReturnNoDevice; if (valid_packet(&f)) return 1;
    FILE *fout = tmpfile(); if (!fout) return 1;
    if (!header(fout, 176400)) { fclose(fout); return 1; }
    rewind(fout); unsigned char h[44];
    bool ok = fread(h, 1, 44, fout) == 44 && !memcmp(h, "RIFF", 4) &&
              !memcmp(h + 8, "WAVEfmt ", 8) && h[22] == 2 && h[34] == 16 &&
              h[24] == 0x44 && h[25] == 0xac && h[40] == 0x10 && h[41] == 0xb1 && h[42] == 2;
    fclose(fout);
    // Two variable-length packets with non-audio padding between them.
    // This catches accidentally copying 188 bytes/packet or using packed input offsets.
    Transfer t = {0}; t.count = 2;
    t.frames[0].frActCount = 176; t.frames[1].frActCount = 180;
    memset(t.data, 0xee, sizeof t.data);
    memset(t.data, 0x11, 176); memset(t.data + PACKET, 0x22, 180);
    fout = tmpfile(); if (!fout) return 1;
    uint32_t written = 0;
    PacketState state = {0};
    ok = ok && write_transfer(fout, &t, &state, &written, UINT32_MAX) && written == 356;
    rewind(fout); unsigned char packed[356];
    ok = ok && fread(packed, 1, sizeof packed, fout) == sizeof packed;
    if (ok) {
        for (size_t i = 0; i < sizeof packed; ++i)
            if (packed[i] != (i < 176 ? 0x11 : 0x22)) ok = false;
    }
    fclose(fout);
    // At 44.1 kHz each group of 10 USB frames must carry exactly 441 stereo samples.
    size_t total_bytes = 0;
    for (size_t i = 0; i < 1000; ++i) {
        UInt16 length = output_length(i);
        if (length != 176 && length != 180) ok = false;
        total_bytes += length;
    }
    ok = ok && total_bytes == 176400 && output_length(31) == 176 &&
         output_length(32) == 176 && output_length(39) == 180 && output_length(63) == 176;
    total_bytes = 0;
    for (size_t block = 0; block < 10; ++block) {
        t.index = block; t.count = BLOCK; prepare_packets(&t);
        for (UInt32 j = 0; j < BLOCK; ++j) total_bytes += t.out_frames[j].frReqCount;
    }
    ok = ok && total_bytes == 56448;
    // Leading empties are allowed only before first data, and only for 500 ms.
    state = (PacketState){0}; f.frActCount = 0; f.frStatus = kIOReturnUnderrun;
    for (size_t i = 0; i < STARTUP_FRAMES; ++i) if (classify_packet(&state, &f) != 0) ok = false;
    ok = ok && classify_packet(&state, &f) == -1;
    state = (PacketState){0};
    ok = ok && classify_packet(&state, &f) == 0;
    f.frActCount = 176; ok = ok && classify_packet(&state, &f) == 1;
    f.frActCount = 0; ok = ok && classify_packet(&state, &f) == -1;
    // Wave assembly skips startup empties, trims to requested length, and rejects later gaps.
    memset(&t, 0, sizeof t); t.count = 3;
    t.frames[0].frStatus = kIOReturnUnderrun;
    t.frames[1].frActCount = 176; t.frames[2].frActCount = 180;
    state = (PacketState){0}; written = 0; fout = tmpfile(); if (!fout) return 1;
    ok = ok && write_transfer(fout, &t, &state, &written, 200) && written == 200 && state.leading == 1;
    t.count = 1; ok = ok && !write_transfer(fout, &t, &state, &written, 200);
    fclose(fout);
    puts(ok ? "Offline packet/packing/WAV/duplex-cadence/startup tests passed." : "Offline tests failed.");
    return ok ? 0 : 1;
}
int main(int argc, char **argv) {
    if (argc == 2 && !strcmp(argv[1], "--self-test")) return self_test();
    if (argc != 5 || strcmp(argv[1], "--capture")) {
        fprintf(stderr, "Experimental UX2 capture (silent USB playback, no Core Audio device).\n"
                "Usage: %s --capture instrument|mic|line|inst-mic SECONDS NEW.wav\n"
                "       %s --self-test\nSeconds: 1..30. Output must not exist.\n"
                "Activates USB configuration 1 if unconfigured; enable/input selection persist until reconfigured or unplugged.\n"
                "Restores the original USB alternate setting on exit.\n", argv[0], argv[0]);
        return 2;
    }
    UInt16 source = 0;
    if (!strcmp(argv[2], "instrument")) source = 0x0b01;
    else if (!strcmp(argv[2], "mic")) source = 0x0a01;
    else if (!strcmp(argv[2], "line")) source = 0x0801;
    else if (!strcmp(argv[2], "inst-mic")) source = 0x0901;
    char *end = NULL; errno = 0; long seconds = strtol(argv[3], &end, 10);
    if (!source || errno || !end || *end || seconds < 1 || seconds > 30) return 2;
    fprintf(stderr, "Experimental hardware capture: enabling UX2 and selecting %s.\n"
            "Enable/input selection persist until reconfigured or unplugged; USB alternate setting is restored.\n"
            "Experimental duplex mode: OUT sends digital silence; initial empty IN allowed for at most 500 ms.\n", argv[2]);
    FILE *file = fopen(argv[4], "wbx");
    if (!file) { perror("Create new WAV"); return 2; }
    bool device_open = false, interface_open = false, alt_changed = false;
    bool original_alt_known = false; UInt8 original_alt = 0;
    IOUSBDeviceInterface182 **device = NULL;
    IOUSBInterfaceInterface **interface = NULL;
    CFRunLoopSourceRef events = NULL;
    int status = 1; uint32_t written = 0; Capture c = {0};
    signal(SIGINT, stop_signal); signal(SIGTERM, stop_signal);
    if (!header(file, 0)) goto cleanup;
    CFMutableDictionaryRef match = IOServiceMatching("IOUSBHostDevice");
    if (!match) goto cleanup;
    set_number(match, CFSTR("idVendor"), 0x0e41); set_number(match, CFSTR("idProduct"), 0x4142);
    io_iterator_t devices = IO_OBJECT_NULL;
    if (!check("Find UX2 devices", IOServiceGetMatchingServices(kIOMainPortDefault, match, &devices))) goto cleanup;
    io_service_t service = IOIteratorNext(devices);
    if (!service) {
        IOObjectRelease(devices);
        fprintf(stderr, "TonePort UX2 not present.\n"); goto cleanup;
    }
    io_service_t extra = IOIteratorNext(devices);
    IOObjectRelease(devices);
    if (extra) {
        IOObjectRelease(extra); IOObjectRelease(service);
        fprintf(stderr, "Multiple TonePort UX2 devices found; connect only the intended device.\n"); goto cleanup;
    }
    device = usb_interface(service, kIOUSBDeviceUserClientTypeID, kIOUSBDeviceInterfaceID182);
    IOObjectRelease(service); if (!device) goto cleanup;
    if (!check("Open device (no seize)", (*device)->USBDeviceOpen(device))) goto cleanup;
    device_open = true;
    UInt8 speed = 0;
    if (!check("Read USB speed", (*device)->GetDeviceSpeed(device, &speed))) goto cleanup;
    if (speed != kUSBDeviceSpeedFull) {
        fprintf(stderr, "Expected full-speed USB (1 ms frames), got speed code %u.\n", speed); goto cleanup;
    }
    UInt8 config = 0;
    if (!check("Get configuration", (*device)->GetConfiguration(device, &config))) goto cleanup;
    printf("Active USB configuration: %u\n", config);
    if (config == 0) {
        // With the vendor kernel driver absent, enumeration alone leaves this
        // device unconfigured. Select the descriptor's configuration before
        // enumerating interfaces. Do not reset a device already configured.
        IOUSBConfigurationDescriptorPtr descriptor = NULL;
        if (!check("Read configuration descriptor", (*device)->GetConfigurationDescriptorPtr(device, 0, &descriptor))) goto cleanup;
        if (!descriptor || descriptor->bConfigurationValue != 1) {
            fprintf(stderr, "Expected UX2 configuration descriptor 1; stopping.\n"); goto cleanup;
        }
        if (!check("Activate USB configuration 1", (*device)->SetConfiguration(device, 1))) goto cleanup;
        if (!check("Verify configuration", (*device)->GetConfiguration(device, &config))) goto cleanup;
        printf("Active USB configuration after activation: %u\n", config);
    }
    if (config != 1) { fprintf(stderr, "Expected configuration 1, got %u; stopping.\n", config); goto cleanup; }
    IOUSBFindInterfaceRequest find = {kIOUSBFindInterfaceDontCare, kIOUSBFindInterfaceDontCare,
                                     kIOUSBFindInterfaceDontCare, kIOUSBFindInterfaceDontCare};
    io_iterator_t iter = IO_OBJECT_NULL;
    if (!check("Enumerate interfaces", (*device)->CreateInterfaceIterator(device, &find, &iter))) goto cleanup;
    while ((service = IOIteratorNext(iter))) {
        IOUSBInterfaceInterface **candidate = usb_interface(service, kIOUSBInterfaceUserClientTypeID,
                                                             kIOUSBInterfaceInterfaceID);
        IOObjectRelease(service); if (!candidate) continue;
        UInt8 number = 255;
        IOReturn r = (*candidate)->GetInterfaceNumber(candidate, &number);
        if (!r && number == 0) { interface = candidate; break; }
        (*candidate)->Release(candidate);
    }
    IOObjectRelease(iter); if (!interface) goto cleanup;
    if (!check("Open audio interface", (*interface)->USBInterfaceOpen(interface))) goto cleanup;
    interface_open = true;
    if (!check("Read alternate setting", (*interface)->GetAlternateSetting(interface, &original_alt))) goto cleanup;
    original_alt_known = true;
    if (!check("Select alternate setting 2", (*interface)->SetAlternateInterface(interface, 2))) goto cleanup;
    alt_changed = true;
    UInt8 endpoints = 0;
    if (!check("Get endpoints", (*interface)->GetNumEndpoints(interface, &endpoints))) goto cleanup;
    for (UInt8 p = 1; p <= endpoints; ++p) {
        UInt8 direction, number, type, interval; UInt16 max;
        if (!check("Read endpoint", (*interface)->GetPipeProperties(interface, p, &direction, &number,
                                                                      &type, &max, &interval))) goto cleanup;
        printf("Pipe %u: direction=%u endpoint=%u type=%u max=%u interval=%u\n",
               p, direction, number, type, max, interval);
        if (direction == kUSBIn && number == 2 && type == kUSBIsoc && max == PACKET && interval == 1) c.pipe = p;
        if (direction == kUSBOut && number == 1 && type == kUSBIsoc && max == OUT_PACKET && interval == 1) c.out_pipe = p;
    }
    if (!c.pipe) { fprintf(stderr, "Expected isochronous IN endpoint 0x82/188 bytes not found.\n"); goto cleanup; }
    if (!c.out_pipe) { fprintf(stderr, "Expected isochronous OUT endpoint 0x01/180 bytes not found.\n"); goto cleanup; }
    if (!initialize(device, source)) goto cleanup;
    if (interrupted) goto cleanup;
    if (!check("Create async source", (*interface)->CreateInterfaceAsyncEventSource(interface, &events))) goto cleanup;
    CFRunLoopAddSource(CFRunLoopGetCurrent(), events, kCFRunLoopDefaultMode);
    c.usb = interface; size_t total = (size_t)seconds * 1000 + STARTUP_FRAMES;
    c.count = (total + BLOCK - 1) / BLOCK;
    c.transfers = calloc(c.count, sizeof *c.transfers); if (!c.transfers) goto cleanup;
    UInt64 start = 0; AbsoluteTime when;
    if (!check("Get bus frame", (*interface)->GetBusFrameNumber(interface, &start, &when))) goto cleanup;
    start += 64;
    for (size_t i = 0; i < c.count; ++i) {
        Transfer *t = &c.transfers[i]; t->owner = &c; t->index = i; t->start = start + i * BLOCK;
        t->count = (UInt32)((total - i * BLOCK < BLOCK) ? total - i * BLOCK : BLOCK);
    }
    puts("Recording experimentally; play the selected input now. OUT transmits digital silence only.");
    for (unsigned i = 0; i < QUEUE; ++i) submit_next(&c);
    CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + seconds + 5;
    while (c.pending && !c.stopping && !interrupted && CFAbsoluteTimeGetCurrent() < deadline)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, true);
    if (interrupted || c.pending || c.failed || c.next != c.count) {
        fprintf(stderr, "Capture interrupted, failed or timed out; WAV may be partial.\n");
        c.failed = true;
    }
    c.stopping = true;
    if (c.pending) {
        check("Abort capture pipe", (*interface)->AbortPipe(interface, c.pipe));
        check("Abort silent output pipe", (*interface)->AbortPipe(interface, c.out_pipe));
        deadline = CFAbsoluteTimeGetCurrent() + 2;
        while (c.pending && CFAbsoluteTimeGetCurrent() < deadline)
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, true);
    }
    diagnostics(&c);
    // Serialize by scheduled frame, independent of callback completion order.
    PacketState file_state = {0}; uint32_t target = (uint32_t)seconds * RATE * 4;
    for (size_t i = 0; i < c.count; ++i) {
        Transfer *t = &c.transfers[i];
        if (!t->completed || !acceptable(t->result)) break;
        if (!write_transfer(file, t, &file_state, &written, target)) {
            fprintf(stderr, "Invalid packet or output write failed.\n");
            c.failed = true; goto finish_wav;
        }
    }
finish_wav:
    if (written == 0) c.failed = true;
    if (!c.failed && written != (uint32_t)seconds * RATE * 4) {
        fprintf(stderr, "Unexpected sample count for requested duration.\n"); c.failed = true;
    }
    status = c.failed ? 1 : 0;
cleanup:
    if (interface_open) {
        if (c.pending) {
            c.stopping = true;
            (*interface)->AbortPipe(interface, c.pipe);
            (*interface)->AbortPipe(interface, c.out_pipe);
        }
        if (alt_changed && original_alt_known &&
            !check("Restore alternate setting", (*interface)->SetAlternateInterface(interface, original_alt))) status = 1;
        if (!check("Close audio interface", (*interface)->USBInterfaceClose(interface))) status = 1;
    }
    if (events) {
        CFRunLoopRemoveSource(CFRunLoopGetCurrent(), events, kCFRunLoopDefaultMode);
        CFRelease(events);
    }
    if (interface) (*interface)->Release(interface);
    if (device_open && !check("Close device", (*device)->USBDeviceClose(device))) status = 1;
    if (device) (*device)->Release(device);
    // If cancellation did not complete, retain buffers until process teardown.
    // They must never be freed while kernel asynchronous I/O may still reference them.
    if (!c.pending) free(c.transfers);
    else { fprintf(stderr, "%zu outstanding callbacks at close; retaining buffers until exit.\n", c.pending); status = 1; }
    if (fseek(file, 0, SEEK_SET) || !header(file, written)) status = 1;
    if (fclose(file)) status = 1;
    printf("WAV: %s, %u stereo frames (%.3f s). %s\n", argv[4], written / 4,
           written / (4.0 * RATE), status ? "INCOMPLETE / NOT VALIDATED" : "USB capture complete; listen to validate audio.");
    return status;
}
