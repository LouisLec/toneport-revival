// SPDX-License-Identifier: GPL-2.0-only
// Userspace TonePort UX2 engine. USB initialization is based on Linux
// sound/usb/line6/{toneport,driver,playback}.c (Markus Grabner, Emil Myhrman).
// Needle request recovered independently from installed Line6AudioUniversal;
// see research/meters.md. No EEPROM/calibration writes are performed.
#include "UX2Engine.h"
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/usb/IOUSBLib.h>
#include <mach/mach_time.h>
#include <mach/mach_error.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

enum { IN_BYTES = 188, OUT_BYTES = 180, USB_FRAMES = 8, QUEUE_DEPTH = 8,
       STARTUP_LIMIT = 500, METER_INTERVAL_MS = 40 };
typedef struct Engine Engine;
typedef struct {
    Engine *engine;
    uint64_t sequence, bus_start;
    IOUSBIsocFrame input[USB_FRAMES], output[USB_FRAMES];
    unsigned char input_data[USB_FRAMES * IN_BYTES];
    unsigned char output_data[USB_FRAMES * OUT_BYTES];
    bool input_submitted, output_submitted, input_done, output_done, processed;
    IOReturn input_result, output_result;
} Slot;
struct Engine {
    UX2Shared *shared;
    _Atomic bool *stop;
    UX2EngineStatus report;
    void *context;
    IOUSBDeviceInterface182 **device;
    IOUSBInterfaceInterface **usb;
    CFRunLoopSourceRef events;
    bool device_open, interface_open, changed_alt, failed, stopping, connected;
    bool output_timeline, meter_failed;
    UInt8 original_alt, input_pipe, output_pipe;
    Slot slots[QUEUE_DEPTH];
    size_t pending;
    uint64_t next_sequence, process_sequence, recycle_sequence;
    uint64_t bus_start, input_end_bus, input_next, output_next, base;
    uint64_t last_progress_host, next_meter_host, clock_tick;
    unsigned startup_empty, applied_source;
    float input_peak[2], output_peak[2];
    double ticks_per_ms;
};

static bool stopped(const Engine *e) { return atomic_load_explicit(e->stop, memory_order_relaxed); }
static void report_status(Engine *e, const char *state, const char *message) {
    if (e->report) e->report(e->context, state, message);
}
static void fail(Engine *e, const char *step, IOReturn r) {
    if (e->failed || e->stopping) return;
    char message[240];
    snprintf(message, sizeof message, "%s: 0x%08x (%s)", step, (unsigned)r, mach_error_string(r));
    e->failed = true;
    report_status(e, "reconnecting", message);
}
static bool success(Engine *e, const char *step, IOReturn r) {
    if (r == kIOReturnSuccess) return true;
    fail(e, step, r); return false;
}
static bool acceptable(IOReturn r) { return r == kIOReturnSuccess || r == kIOReturnUnderrun; }
static bool sample_packet(const IOUSBIsocFrame *f) {
    // Alternate2 output supports <=45 stereo samples per millisecond. Capture
    // allows188 bytes in the descriptor; use actual lengths, without a header.
    return acceptable(f->frStatus) && f->frActCount &&
           f->frActCount <= OUT_BYTES && f->frActCount % 4 == 0;
}
static UInt16 initial_packet_length(uint64_t usb_frame) {
    return (UInt16)((((usb_frame + 1) * UX2_RATE / 1000) -
                      (usb_frame * UX2_RATE / 1000)) * 4);
}
static uint16_t source_command(unsigned source) {
    static const uint16_t commands[] = {0x0a01, 0x0b01, 0x0801, 0x0901};
    return source < 4 ? commands[source] : 0;
}
static int16_t float_to_pcm(float value) {
    if (!isfinite(value)) return 0;
    if (value >= 1.0f) return INT16_MAX;
    if (value <= -1.0f) return INT16_MIN;
    long rounded = lrintf(value * 32768.0f);
    if (rounded > INT16_MAX) return INT16_MAX;
    if (rounded < INT16_MIN) return INT16_MIN;
    return (int16_t)rounded;
}
static float pcm_to_float(const unsigned char *p) {
    uint16_t u = (uint16_t)p[0] | ((uint16_t)p[1] << 8);
    int32_t signed_value = u >= 32768 ? (int32_t)u - 65536 : u;
    return (float)signed_value / 32768.0f;
}
static void encode_pcm(unsigned char *p, float value) {
    uint16_t u = (uint16_t)float_to_pcm(value); p[0] = (unsigned char)u; p[1] = (unsigned char)(u >> 8);
}
static unsigned char needle(float peak) {
    // Recovered fallback calibration128/255; never write hardware calibration.
    if (!isfinite(peak) || peak <= 0) return 0;
    float db = 20.0f * log10f(fminf(peak, 1.0f));
    db = fmaxf(db, -120.0f);
    float q = -120.0f * powf(db / -120.0f, 0.7070000171661377f);
    float raw = q > -40.0f ? (q + 40.0f) * 127.0f / 40.0f + 128.0f :
                            (q + 80.0f) * 128.0f / 40.0f;
    return (unsigned char)fminf(255.0f, fmaxf(0.0f, raw));
}
static IOReturn control(Engine *e, UInt8 direction, UInt16 value, UInt16 index,
                        void *data, UInt16 length) {
    IOUSBDevRequestTO r = {0};
    r.bmRequestType = direction | 0x40; r.bRequest = 0x67;
    r.wValue = value; r.wIndex = index; r.wLength = length; r.pData = data;
    // Bound a bad control transaction: this worker also services USB completions.
    r.noDataTimeout = 20; r.completionTimeout = 40;
    IOReturn result = (*e->device)->DeviceRequestTO(e->device, &r);
    return !result && r.wLenDone != length ? kIOReturnUnderrun : result;
}
static void delay_ms(Engine *e, unsigned ms) {
    struct timespec delay = {0, 10000000};
    for (unsigned i = 0; i < ms && !stopped(e); i += 10) nanosleep(&delay, NULL);
}
static bool select_source(Engine *e) {
    unsigned choice = atomic_load_explicit(&e->shared->source, memory_order_acquire);
    uint16_t command = source_command(choice);
    if (!command) { fail(e, "Invalid saved input source", kIOReturnBadArgument); return false; }
    if (choice == e->applied_source) return true;
    if (!success(e, "Select saved input source", control(e, 0, command, 0, NULL, 0))) return false;
    e->applied_source = choice;
    return true;
}
static bool initialize(Engine *e) {
    uint32_t now = CFSwapInt32HostToLittle((uint32_t)time(NULL));
    if (!success(e, "Synchronize device clock", control(e, 0, 0x22, 0x80c6, &now, 4))) return false;
    unsigned char status = 0xff;
    for (unsigned i = 0; i < 50 && status == 0xff && !stopped(e); ++i) {
        struct timespec pause = {0, 2000000}; nanosleep(&pause, NULL);
        if (!success(e, "Read initialization status", control(e, 0x80, 0x12, 0, &status, 1))) return false;
    }
    if (stopped(e)) return false;
    if (status != 0) { fail(e, "Initialization status", kIOReturnNotReady); return false; }
    if (!success(e, "Enable UX2", control(e, 0, 0x0301, 0, NULL, 0))) return false;
    if (!select_source(e)) return false;
    delay_ms(e, 1000);
    return !stopped(e);
}
static bool number(CFMutableDictionaryRef d, CFStringRef key, int value) {
    CFNumberRef n = CFNumberCreate(NULL, kCFNumberIntType, &value);
    if (!n) return false;
    CFDictionarySetValue(d, key, n); CFRelease(n); return true;
}
static void *interface_for(Engine *e, io_service_t service, CFUUIDRef client, CFUUIDRef uuid) {
    IOCFPlugInInterface **plugin = NULL; SInt32 score = 0; void *result = NULL;
    IOReturn r = IOCreatePlugInInterfaceForService(service, client, kIOCFPlugInInterfaceID, &plugin, &score);
    if (!success(e, "Create USB client", r) || !plugin) return NULL;
    HRESULT hr = (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(uuid), &result);
    IODestroyPlugInInterface(plugin);
    if (hr || !result) { fail(e, "USB QueryInterface", kIOReturnUnsupported); return NULL; }
    return result;
}
static bool open_device(Engine *e) {
    CFMutableDictionaryRef match = IOServiceMatching("IOUSBHostDevice");
    if (!match) { fail(e, "Allocate USB match", kIOReturnNoMemory); return false; }
    if (!number(match, CFSTR("idVendor"), 0x0e41) || !number(match, CFSTR("idProduct"), 0x4142)) {
        CFRelease(match); fail(e, "Allocate USB identifier", kIOReturnNoMemory); return false;
    }
    io_iterator_t iter = IO_OBJECT_NULL;
    if (!success(e, "Find TonePort UX2", IOServiceGetMatchingServices(kIOMainPortDefault, match, &iter))) return false;
    io_service_t service = IOIteratorNext(iter), other = IOIteratorNext(iter);
    IOObjectRelease(iter);
    if (other) {
        IOObjectRelease(other); if (service) IOObjectRelease(service);
        report_status(e, "disconnected", "Multiple TonePort UX2 devices: connect only the intended interface."); return false;
    }
    if (!service) { report_status(e, "disconnected", "Connect the TonePort UX2."); return false; }
    e->device = interface_for(e, service, kIOUSBDeviceUserClientTypeID, kIOUSBDeviceInterfaceID182);
    IOObjectRelease(service); if (!e->device) return false;
    if (!success(e, "Open UX2 (no forced seize)", (*e->device)->USBDeviceOpen(e->device))) return false;
    e->device_open = true;
    UInt8 speed = 0, configuration = 0;
    if (!success(e, "Read USB speed", (*e->device)->GetDeviceSpeed(e->device, &speed))) return false;
    if (speed != kUSBDeviceSpeedFull) { fail(e, "Expected full-speed USB", kIOReturnUnsupported); return false; }
    if (!success(e, "Read USB configuration", (*e->device)->GetConfiguration(e->device, &configuration))) return false;
    if (configuration == 0) {
        IOUSBConfigurationDescriptorPtr descriptor = NULL;
        if (!success(e, "Read UX2 descriptor", (*e->device)->GetConfigurationDescriptorPtr(e->device, 0, &descriptor))) return false;
        if (!descriptor || descriptor->bConfigurationValue != 1) { fail(e, "Unexpected UX2 descriptor", kIOReturnUnsupported); return false; }
        if (!success(e, "Activate UX2 configuration", (*e->device)->SetConfiguration(e->device, 1))) return false;
        if (!success(e, "Verify configuration", (*e->device)->GetConfiguration(e->device, &configuration))) return false;
    }
    if (configuration != 1) { fail(e, "Unexpected USB configuration", kIOReturnUnsupported); return false; }
    IOUSBFindInterfaceRequest find = {kIOUSBFindInterfaceDontCare, kIOUSBFindInterfaceDontCare,
                                     kIOUSBFindInterfaceDontCare, kIOUSBFindInterfaceDontCare};
    if (!success(e, "Find audio interface", (*e->device)->CreateInterfaceIterator(e->device, &find, &iter))) return false;
    while ((service = IOIteratorNext(iter))) {
        IOUSBInterfaceInterface **candidate = interface_for(e, service, kIOUSBInterfaceUserClientTypeID,
                                                            kIOUSBInterfaceInterfaceID);
        IOObjectRelease(service);
        if (!candidate) break;
        UInt8 n = 255;
        IOReturn r = (*candidate)->GetInterfaceNumber(candidate, &n);
        if (!r && n == 0) { e->usb = candidate; break; }
        (*candidate)->Release(candidate);
    }
    IOObjectRelease(iter);
    if (!e->usb) { fail(e, "Audio interface0 unavailable", kIOReturnNotFound); return false; }
    if (!success(e, "Open audio interface", (*e->usb)->USBInterfaceOpen(e->usb))) return false;
    e->interface_open = true;
    if (!success(e, "Read alternate setting", (*e->usb)->GetAlternateSetting(e->usb, &e->original_alt))) return false;
    if (!success(e, "Select 44.1k/16-bit stream", (*e->usb)->SetAlternateInterface(e->usb, 2))) return false;
    e->changed_alt = true;
    UInt8 count = 0;
    if (!success(e, "Read endpoint count", (*e->usb)->GetNumEndpoints(e->usb, &count))) return false;
    for (unsigned p = 1; p <= count; ++p) {
        UInt8 direction, n, type, interval; UInt16 maximum;
        if (!success(e, "Read audio endpoint", (*e->usb)->GetPipeProperties(e->usb, (UInt8)p,
                     &direction, &n, &type, &maximum, &interval))) return false;
        if (type != kUSBIsoc || interval != 1) continue;
        if (direction == kUSBIn && n == 2 && maximum == IN_BYTES) e->input_pipe = (UInt8)p;
        if (direction == kUSBOut && n == 1 && maximum == OUT_BYTES) e->output_pipe = (UInt8)p;
    }
    if (!e->input_pipe || !e->output_pipe) { fail(e, "Unexpected audio endpoint layout", kIOReturnUnsupported); return false; }
    return initialize(e);
}
static void input_completed(void *ref, IOReturn result, void *arg) {
    (void)arg; Slot *s = ref; s->input_done = true; s->input_result = result; --s->engine->pending;
}
static void output_completed(void *ref, IOReturn result, void *arg) {
    (void)arg; Slot *s = ref; s->output_done = true; s->output_result = result; --s->engine->pending;
}
static uint64_t fill_output(Engine *e, unsigned char *out, unsigned frames) {
    uint64_t misses = 0;
    for (unsigned i = 0; i < frames; ++i) {
        float left = 0, right = 0;
        if (e->output_timeline) {
            if (!ux2_frame_read(e->shared->output, e->output_next, &left, &right)) ++misses;
            ++e->output_next;
        }
        int16_t l = float_to_pcm(left), r = float_to_pcm(right);
        encode_pcm(out + i * 4, left); encode_pcm(out + i * 4 + 2, right);
        e->output_peak[0] = fmaxf(e->output_peak[0], fabsf((float)l / 32768.0f));
        e->output_peak[1] = fmaxf(e->output_peak[1], fabsf((float)r / 32768.0f));
    }
    return misses;
}
static bool submit(Engine *e, Slot *s, bool reuse) {
    UInt16 lengths[USB_FRAMES];
    // Mirror each completed input block once, in chronological order. This
    // follows the hardware cadence rather than accumulating host-clock drift.
    for (unsigned i = 0; i < USB_FRAMES; ++i)
        lengths[i] = reuse && sample_packet(&s->input[i]) ? s->input[i].frActCount :
                     initial_packet_length(e->next_sequence * USB_FRAMES + i);
    memset(s, 0, sizeof *s); s->engine = e; s->sequence = e->next_sequence++;
    s->bus_start = e->bus_start + s->sequence * USB_FRAMES;
    if (e->connected && !e->output_timeline) {
        // First output packets queued before input starts are silent. Once an
        // input origin exists, attach future USB frames to that absolute timeline.
        uint64_t future = (s->bus_start - e->bus_start) * UX2_RATE / 1000;
        uint64_t observed = (e->input_end_bus - e->bus_start) * UX2_RATE / 1000;
        e->output_next = e->input_next + (future > observed ? future - observed : 0);
        e->output_timeline = true;
    }
    size_t offset = 0; uint64_t misses = 0;
    for (unsigned i = 0; i < USB_FRAMES; ++i) {
        s->input[i].frReqCount = IN_BYTES; s->output[i].frReqCount = lengths[i];
        misses += fill_output(e, s->output_data + offset, lengths[i] / 4);
        offset += lengths[i];
    }
    if (atomic_load_explicit(&e->shared->running_clients, memory_order_relaxed))
        atomic_fetch_add_explicit(&e->shared->output_underruns, misses, memory_order_relaxed);
    IOReturn r = (*e->usb)->WriteIsochPipeAsync(e->usb, e->output_pipe, s->output_data,
                    s->bus_start, USB_FRAMES, s->output, output_completed, s);
    if (!success(e, "Queue audio output", r)) return false;
    s->output_submitted = true; ++e->pending;
    r = (*e->usb)->ReadIsochPipeAsync(e->usb, e->input_pipe, s->input_data, s->bus_start,
                                    USB_FRAMES, s->input, input_completed, s);
    if (!success(e, "Queue audio input", r)) return false;
    s->input_submitted = true; ++e->pending;
    return true;
}
static void publish_clock(Engine *e, uint64_t frame, uint64_t host) {
    // One writer. All fields are atomic so readers can retry the seqlock without
    // C data races. Never clear the rings while HAL clients may access them.
    atomic_fetch_add_explicit(&e->shared->clock_seq, 1, memory_order_seq_cst);
    atomic_store_explicit(&e->shared->clock_frame, frame, memory_order_seq_cst);
    atomic_store_explicit(&e->shared->clock_host, host, memory_order_seq_cst);
    atomic_fetch_add_explicit(&e->shared->clock_seq, 1, memory_order_seq_cst);
}
static void publish_input_sample(Engine *e, unsigned mode, float left, float right) {
    switch (mode) {
        case 1: right = left; break;
        case 2: left = right; break;
        case 3: { float temporary = left; left = right; right = temporary; break; }
        default: break; // Stereo also safely handles an unexpected mode.
    }
    ux2_frame_write(e->shared->input, e->input_next++, left, right);
    e->input_peak[0] = fmaxf(e->input_peak[0], fabsf(left));
    e->input_peak[1] = fmaxf(e->input_peak[1], fabsf(right));
}
static bool read_input(Engine *e, Slot *s) {
    // One routing choice per USB block, without allocating or issuing USB commands.
    unsigned mode = atomic_load_explicit(&e->shared->channel_mode, memory_order_acquire);
    if (!acceptable(s->input_result)) { fail(e, "Audio input completion", s->input_result); return false; }
    for (unsigned i = 0; i < USB_FRAMES; ++i) {
        IOUSBIsocFrame *f = &s->input[i];
        if (!sample_packet(f)) {
            if (!e->connected && acceptable(f->frStatus) && !f->frActCount &&
                e->startup_empty < STARTUP_LIMIT) { ++e->startup_empty; continue; }
            atomic_fetch_add_explicit(&e->shared->input_errors, 1, memory_order_relaxed);
            fail(e, "Missing/invalid audio input packet", f->frStatus ? f->frStatus : kIOReturnUnderrun);
            return false;
        }
        const unsigned char *bytes = s->input_data + i * IN_BYTES;
        for (unsigned offset = 0; offset < f->frActCount; offset += 4) {
            float left = pcm_to_float(bytes + offset), right = pcm_to_float(bytes + offset + 2);
            publish_input_sample(e, mode, left, right);
        }
        // Locally mark connection as soon as the first PCM packet arrives so
        // subsequent zero packets in this same block are rejected.
        e->connected = true;
    }
    e->input_end_bus = s->bus_start + USB_FRAMES;
    if (e->connected) {
        UInt64 bus; AbsoluteTime timestamp;
        if (!success(e, "Read hardware clock", (*e->usb)->GetBusFrameNumber(e->usb, &bus, &timestamp))) return false;
        uint64_t host; _Static_assert(sizeof host == sizeof timestamp, "AbsoluteTime size");
        memcpy(&host, &timestamp, sizeof host);
        double delta = ((double)e->input_end_bus - (double)bus) * e->ticks_per_ms;
        uint64_t end_host = delta < 0 && (double)host < -delta ? 0 : (uint64_t)((double)host + delta);
        // USB time refers to the end of the actual PCM block, not callback time.
        if (end_host <= e->clock_tick) { fail(e, "Hardware clock discontinuity", kIOReturnNotReady); return false; }
        e->clock_tick = end_host;
        atomic_store_explicit(&e->shared->input_write, e->input_next, memory_order_release);
        publish_clock(e, e->input_next, end_host);
        if (!atomic_exchange_explicit(&e->shared->connected, 1, memory_order_release))
            report_status(e, "running", "TonePort UX2: 44.1 kHz stereo input and output.");
    }
    e->last_progress_host = mach_absolute_time();
    s->processed = true; return true;
}
static Slot *slot_for(Engine *e, uint64_t sequence) {
    for (unsigned i = 0; i < QUEUE_DEPTH; ++i)
        if (e->slots[i].sequence == sequence) return &e->slots[i];
    return NULL;
}
static bool pump(Engine *e) {
    Slot *s;
    while ((s = slot_for(e, e->process_sequence)) && s->input_done && !s->processed) {
        if (!read_input(e, s)) return false;
        ++e->process_sequence;
    }
    while ((s = slot_for(e, e->recycle_sequence)) && s->processed && s->output_done) {
        if (!acceptable(s->output_result)) { fail(e, "Audio output completion", s->output_result); return false; }
        for (unsigned i = 0; i < USB_FRAMES; ++i) {
            IOUSBIsocFrame *f = &s->output[i];
            if (!acceptable(f->frStatus) || f->frActCount != f->frReqCount) {
                fail(e, "Incomplete audio output packet", f->frStatus ? f->frStatus : kIOReturnUnderrun); return false;
            }
        }
        ++e->recycle_sequence;
        if (!submit(e, s, true)) return false;
    }
    return true;
}
static void update_meters(Engine *e) {
    uint64_t now = mach_absolute_time();
    if (now < e->next_meter_host) return;
    e->next_meter_host = now + (uint64_t)(METER_INTERVAL_MS * e->ticks_per_ms);
    atomic_store_explicit(&e->shared->input_peak_left, ux2_float_bits(e->input_peak[0]), memory_order_relaxed);
    atomic_store_explicit(&e->shared->input_peak_right, ux2_float_bits(e->input_peak[1]), memory_order_relaxed);
    atomic_store_explicit(&e->shared->output_peak_left, ux2_float_bits(e->output_peak[0]), memory_order_relaxed);
    atomic_store_explicit(&e->shared->output_peak_right, ux2_float_bits(e->output_peak[1]), memory_order_relaxed);
    unsigned source = atomic_load_explicit(&e->shared->meter_source, memory_order_acquire);
    unsigned char left = 0, right = 0;
    if (source < 2) {
        float *peaks = source == 0 ? e->input_peak : e->output_peak;
        left = needle(peaks[0]); right = needle(peaks[1]);
    }
    e->input_peak[0] = e->input_peak[1] = e->output_peak[0] = e->output_peak[1] = 0;
    if (!e->meter_failed) {
        IOReturn r = control(e, 0, 0x0601, (UInt16)(left | ((UInt16)right << 8)), NULL, 0);
        if (r) {
            e->meter_failed = true;
            report_status(e, "running", "Audio running; hardware meter control unavailable until reconnect.");
        }
    }
}
static bool close_device(Engine *e) {
    e->stopping = true;
    atomic_store_explicit(&e->shared->connected, 0, memory_order_release);
    if (e->interface_open && e->pending) {
        (*e->usb)->AbortPipe(e->usb, e->input_pipe);
        (*e->usb)->AbortPipe(e->usb, e->output_pipe);
        uint64_t deadline = mach_absolute_time() + (uint64_t)(2000 * e->ticks_per_ms);
        while (e->pending && mach_absolute_time() < deadline)
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, true);
    }
    if (e->device_open && !e->failed) (void)control(e, 0, 0x0601, 0, NULL, 0);
    if (e->interface_open) {
        if (e->changed_alt) (*e->usb)->SetAlternateInterface(e->usb, e->original_alt);
        (*e->usb)->USBInterfaceClose(e->usb);
    }
    if (e->events) {
        CFRunLoopRemoveSource(CFRunLoopGetCurrent(), e->events, kCFRunLoopDefaultMode);
        CFRelease(e->events);
    }
    if (e->usb) (*e->usb)->Release(e->usb);
    if (e->device_open) (*e->device)->USBDeviceClose(e->device);
    if (e->device) (*e->device)->Release(e->device);
    atomic_store_explicit(&e->shared->input_peak_left, 0, memory_order_relaxed);
    atomic_store_explicit(&e->shared->input_peak_right, 0, memory_order_relaxed);
    atomic_store_explicit(&e->shared->output_peak_left, 0, memory_order_relaxed);
    atomic_store_explicit(&e->shared->output_peak_right, 0, memory_order_relaxed);
    // Never free a refcon/buffer while the kernel may still reference it. Stop
    // this worker permanently on failed draining rather than leak every retry.
    if (e->pending) {
        report_status(e, "error", "USB callbacks did not drain; restart the service before reconnecting."); return false;
    }
    return true;
}
int ux2_engine_run(UX2Shared *shared, _Atomic bool *stop, UX2EngineStatus report, void *context) {
    if (!shared || !stop || shared->magic != UX2_MAGIC || shared->abi != UX2_ABI ||
        shared->rate != UX2_RATE || shared->capacity != UX2_RING_FRAMES) return 1;
    mach_timebase_info_data_t timebase;
    if (mach_timebase_info(&timebase) != KERN_SUCCESS || !timebase.numer) return 1;
    bool first = atomic_load_explicit(&shared->generation, memory_order_acquire) == 0;
    while (!atomic_load_explicit(stop, memory_order_relaxed)) {
        Engine *e = calloc(1, sizeof *e); if (!e) return 1;
        e->shared = shared; e->stop = stop; e->report = report; e->context = context;
        e->ticks_per_ms = 1000000.0 * timebase.denom / timebase.numer;
        e->applied_source = UINT32_MAX;
        report_status(e, "connecting", "Opening the TonePort UX2 with saved settings.");
        if (open_device(e)) {
            atomic_store_explicit(&shared->connected, 0, memory_order_release);
            e->base = first ? 0 : atomic_load_explicit(&shared->input_write, memory_order_acquire) + 2 * UX2_RING_FRAMES;
            first = false; e->input_next = e->base;
            atomic_store_explicit(&shared->input_write, e->base, memory_order_release);
            atomic_fetch_add_explicit(&shared->generation, 1, memory_order_acq_rel);
            publish_clock(e, e->base, mach_absolute_time());
            if (success(e, "Create audio event source", (*e->usb)->CreateInterfaceAsyncEventSource(e->usb, &e->events))) {
                CFRunLoopAddSource(CFRunLoopGetCurrent(), e->events, kCFRunLoopDefaultMode);
                UInt64 bus; AbsoluteTime timestamp;
                if (success(e, "Read initial hardware clock", (*e->usb)->GetBusFrameNumber(e->usb, &bus, &timestamp))) {
                    e->bus_start = bus + 32; e->last_progress_host = mach_absolute_time();
                    for (unsigned i = 0; i < QUEUE_DEPTH && !e->failed; ++i) submit(e, &e->slots[i], false);
                    while (!stopped(e) && !e->failed) {
                        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.002, true);
                        if (!pump(e) || !select_source(e)) break;
                        if (e->connected) update_meters(e);
                        if (mach_absolute_time() - e->last_progress_host > 1000 * e->ticks_per_ms)
                            fail(e, "USB stream stopped responding", kIOReturnTimeout);
                    }
                }
            }
        }
        bool drained = close_device(e);
        if (!drained) return 1; // Intentionally retain e's pending buffers until process exit.
        if (!stopped(e)) delay_ms(e, 1000);
        free(e);
    }
    if (report) report(context, "stopped", "Audio engine stopped.");
    return 0;
}

static IOReturn test_bus_frame(void *unused, UInt64 *frame, AbsoluteTime *time) {
    (void)unused;
    *frame=0;
    uint64_t host=100000;
    memcpy(time,&host,sizeof host);
    return kIOReturnSuccess;
}
int ux2_engine_self_test(void) {
    // Real conversion seams: known extreme values, nonfinite output, endian bytes.
    if (float_to_pcm(NAN) || float_to_pcm(INFINITY) || float_to_pcm(-INFINITY) ||
        float_to_pcm(2) != 32767 || float_to_pcm(-2) != -32768 ||
        float_to_pcm(0.5f) != 16384 || float_to_pcm(-0.5f) != -16384 ||
        float_to_pcm(nextafterf(1.0f, 0.0f)) != INT16_MAX ||
        float_to_pcm(32767.5f/32768.0f) != INT16_MAX) return 1;
    unsigned char bytes[4]; encode_pcm(bytes, -1); encode_pcm(bytes + 2, 0.5f);
    if (bytes[0] || bytes[1] != 128 || bytes[2] || bytes[3] != 64 ||
        pcm_to_float(bytes) != -1 || pcm_to_float(bytes + 2) != 0.5f) return 2;
    uint64_t length = 0;
    for (unsigned i = 0; i < 1000; ++i) {
        UInt16 n = initial_packet_length(i); if (n != 176 && n != 180) return 3;
        length += n;
    }
    if (length != UX2_RATE * 4 || source_command(0) != 0x0a01 || source_command(1) != 0x0b01 ||
        source_command(2) != 0x0801 || source_command(3) != 0x0901 || source_command(4)) return 4;
    if (needle(0) || needle(NAN) || needle(-1) || needle(1) != 255 || needle(0.5f) >= 255) return 5;
    UX2Shared *shared = calloc(1, sizeof *shared); if (!shared) return 6;
    Engine e = {.shared = shared, .output_timeline = true, .output_next = 12};
    ux2_frame_write(shared->output, 12, 0.5f, -1);
    ux2_frame_write(shared->output, 13, NAN, 2);
    unsigned char output[12];
    uint64_t missing = fill_output(&e, output, 3);
    if (missing != 1 || e.output_next != 15 || pcm_to_float(output) != 0.5f ||
        pcm_to_float(output + 2) != -1 || pcm_to_float(output + 4) != 0 ||
        pcm_to_float(output + 6) != 32767.0f/32768 || pcm_to_float(output + 8) != 0 ||
        pcm_to_float(output + 10) != 0) { free(shared); return 7; }
    // An old generation's stamp at the same ring position must never replay.
    e.output_next = 12 + 2 * UX2_RING_FRAMES;
    if (fill_output(&e, output, 1) != 1 || pcm_to_float(output) != 0) { free(shared); return 8; }
    publish_clock(&e, 1234, 5678);
    if ((atomic_load(&shared->clock_seq) & 1) || atomic_load(&shared->clock_frame) != 1234 ||
        atomic_load(&shared->clock_host) != 5678) { free(shared); return 9; }
    // Exercise the same PCM -> routed ring/peak publication path used by capture.
    const float expected[4][2] = {{-0.25f,0.75f},{-0.25f,-0.25f},{0.75f,0.75f},{0.75f,-0.25f}};
    for (unsigned mode=0; mode<4; ++mode) {
        e.input_peak[0]=e.input_peak[1]=0;
        uint64_t frame=e.input_next;
        publish_input_sample(&e,mode,-0.25f,0.75f);
        float left,right;
        if (!ux2_frame_read(shared->input,frame,&left,&right) ||
            left!=expected[mode][0] || right!=expected[mode][1] ||
            e.input_peak[0]!=fabsf(left) || e.input_peak[1]!=fabsf(right)) { free(shared); return 10; }
    }
    // Exercise live changes through real packet decoding, with only the clock USB
    // call stubbed. Each successive block observes the updated atomic setting.
    IOUSBInterfaceInterface fakeUSB={.GetBusFrameNumber=test_bus_frame};
    IOUSBInterfaceInterface *fakeUSBPointer=&fakeUSB;
    e.usb=&fakeUSBPointer; e.ticks_per_ms=1000; e.clock_tick=0;
    Slot capture={.input_result=kIOReturnSuccess};
    for (unsigned packet=0; packet<USB_FRAMES; ++packet) {
        capture.input[packet].frActCount=4;
        capture.input[packet].frStatus=kIOReturnSuccess;
        encode_pcm(capture.input_data+packet*IN_BYTES,-0.25f);
        encode_pcm(capture.input_data+packet*IN_BYTES+2,0.75f);
    }
    const unsigned changes[]={0,1,2,3,0};
    for (unsigned block=0; block<sizeof changes/sizeof changes[0]; ++block) {
        unsigned mode=changes[block];
        atomic_store(&shared->channel_mode,mode);
        e.input_peak[0]=e.input_peak[1]=0;
        capture.bus_start=block*USB_FRAMES;
        uint64_t first=e.input_next;
        if (!read_input(&e,&capture) || e.input_next!=first+USB_FRAMES ||
            atomic_load(&shared->input_write)!=e.input_next) { free(shared); return 11; }
        for (unsigned packet=0; packet<USB_FRAMES; ++packet) {
            float left,right;
            if (!ux2_frame_read(shared->input,first+packet,&left,&right) ||
                left!=expected[mode][0] || right!=expected[mode][1]) { free(shared); return 12; }
        }
        if (e.input_peak[0]!=fabsf(expected[mode][0]) ||
            e.input_peak[1]!=fabsf(expected[mode][1])) { free(shared); return 13; }
    }
    free(shared); return 0;
}
