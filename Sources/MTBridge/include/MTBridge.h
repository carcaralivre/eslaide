// Thin C bridge over Apple's private MultitouchSupport and DisplayServices
// frameworks. Everything is resolved at runtime with dlopen/dlsym, so the app
// still launches (with the feature off) if a symbol ever disappears.

#ifndef MTBRIDGE_H
#define MTBRIDGE_H

#include <stdbool.h>
#include <stdint.h>

typedef struct { float x, y; } ESPoint;
typedef struct { ESPoint position, velocity; } ESVector;

/// One finger as reported by MultitouchSupport (96 bytes).
typedef struct {
    int32_t frame;
    double timestamp;
    int32_t identifier;
    int32_t state;      // 3 = make touch, 4 = touching, 5 = break touch
    int32_t fingerID;
    int32_t handID;
    ESVector normalized; // position 0…1, origin bottom-left
    float size;
    int32_t zero1;
    float angle;
    float majorAxis;
    float minorAxis;
    ESVector absolute;   // millimetres
    int32_t zero2[2];
    float density;
} ESTouch;

/// `device` is the index of the trackpad the frame came from (see ESMultitouchStart).
typedef void (*ESFrameHandler)(int32_t device, const ESTouch *touches, int32_t count, double timestamp);

/// Starts listening to every trackpad: the built-in one and any Magic Trackpad.
/// Mice with touch surfaces (Magic Mouse) are skipped. Returns the number of
/// trackpads started; they are numbered 0…n-1 in the frame handler.
int32_t ESMultitouchStart(ESFrameHandler handler);
void ESMultitouchStop(void);

/// Whether trackpad `device` is the built-in one.
bool ESMultitouchIsBuiltIn(int32_t device);

/// Number of multitouch devices macOS currently knows about (any kind), to
/// notice a trackpad being connected or disconnected.
int32_t ESMultitouchDeviceCount(void);

/// Fires the Taptic Engine of trackpad `device`. Returns false if it has none.
bool ESHapticActuate(int32_t device, int32_t actuationID);

/// Built-in display brightness, 0…1.
bool ESBrightnessGet(uint32_t displayID, float *value);
bool ESBrightnessSet(uint32_t displayID, float value);

/// Lets a background (menu bar) app hide the pointer.
void ESCursorAllowBackgroundHide(void);

#endif
