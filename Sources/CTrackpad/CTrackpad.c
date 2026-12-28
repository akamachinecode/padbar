#include "CTrackpad.h"
#include <dispatch/dispatch.h>
#include <dlfcn.h>

static void *load(const char *path, const char *symbol) {
    void *library = dlopen(path, RTLD_LAZY);
    return library ? dlsym(library, symbol) : NULL;
}

#define MULTITOUCH "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
#define MEDIA "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote"
#define DISPLAY "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"

// Looks a function up once and keeps it.
#define SYMBOL(path, name, result, ...)                          \
    static result (*name)(__VA_ARGS__);                          \
    static dispatch_once_t name##_once;                          \
    dispatch_once(&name##_once, ^{ name = load(path, #name); })

bool PBTrackpadAvailable(void) {
    SYMBOL(MULTITOUCH, MTDeviceCreateList, CFArrayRef, void);
    return MTDeviceCreateList != NULL;
}

CFArrayRef PBDeviceCreateList(void) {
    SYMBOL(MULTITOUCH, MTDeviceCreateList, CFArrayRef, void);
    CFArrayRef list = MTDeviceCreateList ? MTDeviceCreateList() : NULL;
    return list ? list : CFArrayCreate(NULL, NULL, 0, &kCFTypeArrayCallBacks);
}

void PBDeviceStart(PBDevice device, PBFrameCallback callback, void *context) {
    SYMBOL(MULTITOUCH, MTRegisterContactFrameCallbackWithRefcon, void, PBDevice, PBFrameCallback, void *);
    SYMBOL(MULTITOUCH, MTDeviceStart, int32_t, PBDevice, int);
    if (!MTRegisterContactFrameCallbackWithRefcon || !MTDeviceStart) return;
    MTRegisterContactFrameCallbackWithRefcon(device, callback, context);
    MTDeviceStart(device, 0);
}

void PBDeviceStop(PBDevice device, PBFrameCallback callback) {
    SYMBOL(MULTITOUCH, MTUnregisterContactFrameCallback, void, PBDevice, PBFrameCallback);
    SYMBOL(MULTITOUCH, MTDeviceStop, int32_t, PBDevice);
    if (MTUnregisterContactFrameCallback) MTUnregisterContactFrameCallback(device, callback);
    if (MTDeviceStop) MTDeviceStop(device);
}

bool PBDeviceIsBuiltIn(PBDevice device) {
    SYMBOL(MULTITOUCH, MTDeviceIsBuiltIn, bool, PBDevice);
    return MTDeviceIsBuiltIn && MTDeviceIsBuiltIn(device);
}

bool PBDeviceSize(PBDevice device, int32_t *width, int32_t *height) {
    SYMBOL(MULTITOUCH, MTDeviceGetSensorSurfaceDimensions, int32_t, PBDevice, int32_t *, int32_t *);
    return MTDeviceGetSensorSurfaceDimensions
        && MTDeviceGetSensorSurfaceDimensions(device, width, height) == 0 && *width > 0 && *height > 0;
}

CFTypeRef PBActuatorCreate(PBDevice device) {
    SYMBOL(MULTITOUCH, MTDeviceGetDeviceID, int32_t, PBDevice, uint64_t *);
    SYMBOL(MULTITOUCH, MTActuatorCreateFromDeviceID, CFTypeRef, uint64_t);
    SYMBOL(MULTITOUCH, MTActuatorOpen, int32_t, CFTypeRef);
    uint64_t identifier = 0;
    if (!MTDeviceGetDeviceID || !MTActuatorCreateFromDeviceID || !MTActuatorOpen) return NULL;
    if (MTDeviceGetDeviceID(device, &identifier) != 0) return NULL;
    CFTypeRef actuator = MTActuatorCreateFromDeviceID(identifier);
    if (actuator && MTActuatorOpen(actuator) != 0) {
        CFRelease(actuator);
        return NULL;
    }
    return actuator;
}

bool PBActuatorTap(CFTypeRef actuator, float amplitude) {
    SYMBOL(MULTITOUCH, MTActuatorActuate, int32_t, CFTypeRef, int32_t, uint32_t, float, float);
    // 6 is the click of the trackpad, the only pattern whose strength can be scaled this much.
    return actuator && MTActuatorActuate && MTActuatorActuate(actuator, 6, 0, amplitude, 0) == 0;
}

bool PBBrightnessAvailable(CGDirectDisplayID display) {
    SYMBOL(DISPLAY, DisplayServicesCanChangeBrightness, bool, CGDirectDisplayID);
    return DisplayServicesCanChangeBrightness && DisplayServicesCanChangeBrightness(display);
}

bool PBBrightnessGet(CGDirectDisplayID display, float *value) {
    SYMBOL(DISPLAY, DisplayServicesGetBrightness, int32_t, CGDirectDisplayID, float *);
    return DisplayServicesGetBrightness && DisplayServicesGetBrightness(display, value) == 0;
}

bool PBBrightnessSet(CGDirectDisplayID display, float value) {
    SYMBOL(DISPLAY, DisplayServicesSetBrightness, int32_t, CGDirectDisplayID, float);
    return DisplayServicesSetBrightness && DisplayServicesSetBrightness(display, value) == 0;
}

bool PBMediaCommand(unsigned command) {
    SYMBOL(MEDIA, MRMediaRemoteSendCommand, bool, unsigned, const void *);
    return MRMediaRemoteSendCommand && MRMediaRemoteSendCommand(command, NULL);
}

bool PBSeek(double seconds) {
    SYMBOL(MEDIA, MRMediaRemoteSetElapsedTime, void, double);
    if (!MRMediaRemoteSetElapsedTime) return false;
    MRMediaRemoteSetElapsedTime(seconds);
    return true;
}
