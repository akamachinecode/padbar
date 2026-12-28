// The private macOS APIs Padbar needs, loaded at run time. If one is missing in a future macOS,
// the matching function reports failure instead of keeping the app from starting.
#pragma once
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdbool.h>
#include <stdint.h>

typedef struct { float x, y; } PBPoint;
typedef struct { PBPoint position, velocity; } PBVector;

// One contact, as MultitouchSupport.framework lays it out (community reverse engineering).
typedef struct {
    int32_t frame;
    double timestamp;
    int32_t identifier;
    int32_t state;            // 3 = making touch, 4 = touching, 5+ = lifting
    int32_t fingerID;
    int32_t handID;
    PBVector normalized;      // 0...1, origin at the bottom left
    float total;
    int32_t pressure;
    float angle;
    float majorAxis;          // millimetres
    float minorAxis;
    PBVector absolute;
    int32_t unknown[2];
    float density;
} PBTouch;

_Static_assert(sizeof(PBTouch) == 96, "MTTouch is 96 bytes");

typedef void *PBDevice;
typedef void (*PBFrameCallback)(PBDevice device, const PBTouch *touches, size_t count,
                                double timestamp, size_t frame, void *context);

bool PBTrackpadAvailable(void);
/// Every multitouch device. The array owns the devices.
CFArrayRef PBDeviceCreateList(void) CF_RETURNS_RETAINED;
void PBDeviceStart(PBDevice device, PBFrameCallback callback, void *context);
void PBDeviceStop(PBDevice device, PBFrameCallback callback);
bool PBDeviceIsBuiltIn(PBDevice device);
/// Surface size in hundredths of a millimetre.
bool PBDeviceSize(PBDevice device, int32_t *width, int32_t *height);

/// Opens the haptic motor of a device, or returns NULL.
CFTypeRef PBActuatorCreate(PBDevice device) CF_RETURNS_RETAINED;
/// `amplitude` scales the tap: 1 is the one the system uses. Blocks for about 3 ms.
bool PBActuatorTap(CFTypeRef actuator, float amplitude);

bool PBBrightnessAvailable(CGDirectDisplayID display);
bool PBBrightnessGet(CGDirectDisplayID display, float *value);
bool PBBrightnessSet(CGDirectDisplayID display, float value);

/// The light under the keys, 0...1. Fails when the Mac has none, or macOS keeps it off in a bright room.
bool PBKeyboardLightGet(float *value);
bool PBKeyboardLightSet(float value);

/// Moves what is playing, in any app, to this second.
bool PBSeek(double seconds);
/// Play or pause is 2, next 4 and previous 5.
bool PBMediaCommand(unsigned command);

/// How warm Night Shift makes the screen, 0...1; 0 is off.
bool PBWarmthGet(float *value);
bool PBWarmthSet(float value);

/// The line to an external display for sending it orders (DDC/CI), or NULL.
CFTypeRef PBMonitorCreate(CGDirectDisplayID display) CF_RETURNS_RETAINED;
/// What the display says of itself: maker, model, serial number and date.
bool PBMonitorIdentity(CFTypeRef monitor, uint8_t bytes[16]);
enum { PBMonitorBrightness = 0x10, PBMonitorVolume = 0x62 };
/// Both take tens of milliseconds, and many displays do not answer at all.
bool PBMonitorGet(CFTypeRef monitor, uint8_t code, uint16_t *value, uint16_t *max);
bool PBMonitorSet(CFTypeRef monitor, uint8_t code, uint16_t value);

// The messages themselves, apart so they can be tested without a display.
void PBMonitorAskMessage(uint8_t code, uint8_t message[4]);
void PBMonitorSetMessage(uint8_t code, uint16_t value, uint8_t message[6]);
bool PBMonitorReadAnswer(const uint8_t answer[11], uint8_t code, uint16_t *value, uint16_t *max);
