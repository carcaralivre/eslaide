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

typedef void (*ESFrameHandler)(const ESTouch *touches, int32_t count, double timestamp);

/// Starts listening to every built-in trackpad. Returns the number of devices started.
int32_t ESMultitouchStart(ESFrameHandler handler);
void ESMultitouchStop(void);

/// Fires the trackpad's Taptic Engine. Returns false if no actuator is available.
bool ESHapticActuate(int32_t actuationID);

/// Built-in display brightness, 0…1.
bool ESBrightnessGet(uint32_t displayID, float *value);
bool ESBrightnessSet(uint32_t displayID, float value);

/// Lets a background (menu bar) app hide the pointer.
void ESCursorAllowBackgroundHide(void);

#endif
