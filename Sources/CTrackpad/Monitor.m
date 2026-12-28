#include "CTrackpad.h"
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#include <dlfcn.h>
#include <unistd.h>

// DDC/CI, the way external displays take orders: short messages over the I2C line of the cable.
// Apple Silicon reaches it through IOAVService, as m1ddc and MonitorControl do.
enum { Chip = 0x37, Host = 0x51, Write = Chip << 1 };

static CFTypeRef (*create)(CFAllocatorRef, io_service_t);
static IOReturn (*readI2C)(CFTypeRef, uint32_t chip, uint32_t offset, void *buffer, uint32_t size);
static IOReturn (*writeI2C)(CFTypeRef, uint32_t chip, uint32_t offset, const void *buffer, uint32_t size);
static IOReturn (*copyEDID)(CFTypeRef, CFDataRef *);
static CFDictionaryRef (*displayInfo)(CGDirectDisplayID);

static bool load(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY);
        void *core = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY);
        create = dlsym(iokit, "IOAVServiceCreateWithService");
        readI2C = dlsym(iokit, "IOAVServiceReadI2C");
        writeI2C = dlsym(iokit, "IOAVServiceWriteI2C");
        copyEDID = dlsym(iokit, "IOAVServiceCopyEDID");
        displayInfo = dlsym(core, "CoreDisplay_DisplayCreateInfoDictionary");
    });
    return create && readI2C && writeI2C && displayInfo;
}

CFTypeRef PBMonitorCreate(CGDirectDisplayID display) {
    if (CGDisplayIsBuiltin(display) || !load()) return NULL;
    NSDictionary *info = CFBridgingRelease(displayInfo(display));
    NSString *location = info[@"IODisplayLocation"];
    if (![location isKindOfClass:NSString.class]) return NULL;

    // The registry lists the output of each display and, after it, its line.
    CFTypeRef monitor = NULL;
    bool isOurs = false;
    io_iterator_t entries = 0;
    if (IORegistryCreateIterator(kIOMainPortDefault, kIOServicePlane, kIORegistryIterateRecursively, &entries) != KERN_SUCCESS) return NULL;
    for (io_service_t entry; !monitor && (entry = IOIteratorNext(entries)); IOObjectRelease(entry)) {
        io_name_t name;
        if (IORegistryEntryGetName(entry, name) != KERN_SUCCESS) continue;
        if (strstr(name, "AppleCLCD2") || strstr(name, "IOMobileFramebufferShim")) {
            io_string_t path = "";
            IORegistryEntryGetPath(entry, kIOServicePlane, path);
            isOurs = [location isEqualToString:@(path)];
        } else if (isOurs && strcmp(name, "DCPAVServiceProxy") == 0) {
            id place = CFBridgingRelease(IORegistryEntryCreateCFProperty(entry, CFSTR("Location"), kCFAllocatorDefault, 0));
            if ([place isEqual:@"External"]) monitor = create(kCFAllocatorDefault, entry);
        }
    }
    IOObjectRelease(entries);
    return monitor;
}

bool PBMonitorIdentity(CFTypeRef monitor, uint8_t bytes[16]) {
    CFDataRef edid = NULL;
    if (!copyEDID || copyEDID(monitor, &edid) != kIOReturnSuccess || !edid) return false;
    // Right after the eight fixed bytes every EDID starts with.
    bool isWhole = CFDataGetLength(edid) >= 24;
    if (isWhole) CFDataGetBytes(edid, CFRangeMake(8, 16), bytes);
    CFRelease(edid);
    return isWhole;
}

static uint8_t checksum(uint8_t start, const uint8_t *bytes, size_t count) {
    for (size_t i = 0; i < count; i++) start ^= bytes[i];
    return start;
}

void PBMonitorAskMessage(uint8_t code, uint8_t m[4]) {
    m[0] = 0x82; m[1] = 0x01; m[2] = code;
    m[3] = checksum(Write ^ Host, m, 3);
}

void PBMonitorSetMessage(uint8_t code, uint16_t value, uint8_t m[6]) {
    m[0] = 0x84; m[1] = 0x03; m[2] = code; m[3] = value >> 8; m[4] = value & 0xff;
    m[5] = checksum(Write ^ Host, m, 5);
}

bool PBMonitorReadAnswer(const uint8_t a[11], uint8_t code, uint16_t *value, uint16_t *max) {
    // Some displays put the address in place of the length; their checksum is still over the length.
    if (a[0] != Write || (a[1] != 0x88 && a[1] != Host) || a[2] != 0x02 || a[3] != 0 || a[4] != code) return false;
    if (checksum(0x50 ^ Write ^ 0x88, a + 2, 8) != a[10]) return false;
    *max = a[6] << 8 | a[7];
    *value = a[8] << 8 | a[9];
    return *max > 0;
}

bool PBMonitorGet(CFTypeRef monitor, uint8_t code, uint16_t *value, uint16_t *max) {
    uint8_t message[4];
    PBMonitorAskMessage(code, message);
    for (int attempt = 0; attempt < 4; attempt++) {
        usleep(10000);
        if (writeI2C(monitor, Chip, Host, message, sizeof message)) continue;
        usleep(50000);
        uint8_t answer[12] = {0};
        if (!readI2C(monitor, Chip, Host, answer, sizeof answer) && PBMonitorReadAnswer(answer, code, value, max)) return true;
    }
    return false;
}

bool PBMonitorSet(CFTypeRef monitor, uint8_t code, uint16_t value) {
    uint8_t message[6];
    PBMonitorSetMessage(code, value, message);
    bool isSent = false;
    // Sent twice: displays lose messages now and then, and nothing says so.
    for (int time = 0; time < 2; time++) {
        usleep(10000);
        isSent = writeI2C(monitor, Chip, Host, message, sizeof message) == kIOReturnSuccess || isSent;
    }
    return isSent;
}
