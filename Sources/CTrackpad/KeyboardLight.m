#include "CTrackpad.h"
#import <Foundation/Foundation.h>
#import <objc/message.h>
#include <dlfcn.h>

// CoreBrightness only offers this as an Objective-C class.
static id client(uint64_t *keyboard) {
    static id client;
    static uint64_t identifier;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY);
        id candidate = [NSClassFromString(@"KeyboardBrightnessClient") new];
        SEL list = NSSelectorFromString(@"copyKeyboardBacklightIDs");
        if (![candidate respondsToSelector:list]
            || ![candidate respondsToSelector:NSSelectorFromString(@"brightnessForKeyboard:")]
            || ![candidate respondsToSelector:NSSelectorFromString(@"setBrightness:forKeyboard:")]) return;
        NSArray<NSNumber *> *keyboards = ((id (*)(id, SEL))objc_msgSend)(candidate, list);
        if (keyboards.count == 0) return;
        identifier = keyboards.firstObject.unsignedLongLongValue;
        client = candidate;
    });
    *keyboard = identifier;
    return client;
}

bool PBKeyboardLightGet(float *value) {
    uint64_t keyboard;
    id light = client(&keyboard);
    if (!light) return false;
    SEL suppressed = NSSelectorFromString(@"isBacklightSuppressedOnKeyboard:");
    if ([light respondsToSelector:suppressed]
        && ((BOOL (*)(id, SEL, uint64_t))objc_msgSend)(light, suppressed, keyboard)) return false;
    *value = ((float (*)(id, SEL, uint64_t))objc_msgSend)(light, NSSelectorFromString(@"brightnessForKeyboard:"), keyboard);
    return true;
}

bool PBKeyboardLightSet(float value) {
    uint64_t keyboard;
    id light = client(&keyboard);
    return light && ((BOOL (*)(id, SEL, float, uint64_t))objc_msgSend)(
        light, NSSelectorFromString(@"setBrightness:forKeyboard:"), value, keyboard);
}
