#include "CTrackpad.h"
#import <Foundation/Foundation.h>
#import <objc/message.h>
#include <dlfcn.h>

// CBBlueLightClient's status. Only `enabled` matters here; the rest is for its size.
typedef struct {
    BOOL active, enabled, sunSchedulePermitted;
    int mode;
    struct { struct { int hour, minute; } from, to; } schedule;
    unsigned long long disableFlags;
    BOOL available;
    char spare[64];
} Status;

static id client(void) {
    static id client;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY);
        id candidate = [NSClassFromString(@"CBBlueLightClient") new];
        for (NSString *name in @[@"getBlueLightStatus:", @"getStrength:", @"setStrength:commit:", @"setEnabled:"]) {
            if (![candidate respondsToSelector:NSSelectorFromString(name)]) return;
        }
        client = candidate;
    });
    return client;
}

bool PBWarmthGet(float *value) {
    id light = client();
    Status status = {0};
    if (!light || !((BOOL (*)(id, SEL, Status *))objc_msgSend)(light, NSSelectorFromString(@"getBlueLightStatus:"), &status)) return false;
    *value = 0;
    return !status.enabled || ((BOOL (*)(id, SEL, float *))objc_msgSend)(light, NSSelectorFromString(@"getStrength:"), value);
}

bool PBWarmthSet(float value) {
    id light = client();
    if (!light) return false;
    // At zero it is turned off and keeps the strength it had, as the switch in Settings does.
    if (value > 0) ((BOOL (*)(id, SEL, float, BOOL))objc_msgSend)(light, NSSelectorFromString(@"setStrength:commit:"), value, YES);
    Status status = {0};
    ((BOOL (*)(id, SEL, Status *))objc_msgSend)(light, NSSelectorFromString(@"getBlueLightStatus:"), &status);
    if (status.enabled == (value > 0)) return true;
    return ((BOOL (*)(id, SEL, BOOL))objc_msgSend)(light, NSSelectorFromString(@"setEnabled:"), value > 0);
}
