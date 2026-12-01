#include "MTBridge.h"

#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <stdatomic.h>

typedef void *MTDeviceRef;
typedef int (*MTContactCallback)(MTDeviceRef, ESTouch *, int, double, int);

static CFMutableArrayRef (*pMTDeviceCreateList)(void);
static void (*pMTRegisterContactFrameCallback)(MTDeviceRef, MTContactCallback);
static void (*pMTUnregisterContactFrameCallback)(MTDeviceRef, MTContactCallback);
static int (*pMTDeviceStart)(MTDeviceRef, int);
static int (*pMTDeviceStop)(MTDeviceRef);
static bool (*pMTDeviceIsBuiltIn)(MTDeviceRef);
static int32_t (*pMTDeviceGetDeviceID)(MTDeviceRef, uint64_t *);

static CFTypeRef (*pMTActuatorCreateFromDeviceID)(uint64_t);
static int32_t (*pMTActuatorOpen)(CFTypeRef);
static int32_t (*pMTActuatorClose)(CFTypeRef);
static int32_t (*pMTActuatorActuate)(CFTypeRef, int32_t, uint32_t, float, float);

static int (*pDSGetBrightness)(uint32_t, float *);
static int (*pDSSetBrightness)(uint32_t, float);
static void (*pDSBrightnessChanged)(uint32_t, double);

static bool loaded = false;
static CFMutableArrayRef devices = NULL;
static CFMutableArrayRef started = NULL;
static CFTypeRef actuator = NULL;
static _Atomic(ESFrameHandler) frameHandler = NULL;

static void load(void) {
    if (loaded) return;
    loaded = true;

    void *mt = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW);
    if (mt) {
        pMTDeviceCreateList = dlsym(mt, "MTDeviceCreateList");
        pMTRegisterContactFrameCallback = dlsym(mt, "MTRegisterContactFrameCallback");
        pMTUnregisterContactFrameCallback = dlsym(mt, "MTUnregisterContactFrameCallback");
        pMTDeviceStart = dlsym(mt, "MTDeviceStart");
        pMTDeviceStop = dlsym(mt, "MTDeviceStop");
        pMTDeviceIsBuiltIn = dlsym(mt, "MTDeviceIsBuiltIn");
        pMTDeviceGetDeviceID = dlsym(mt, "MTDeviceGetDeviceID");
        pMTActuatorCreateFromDeviceID = dlsym(mt, "MTActuatorCreateFromDeviceID");
        pMTActuatorOpen = dlsym(mt, "MTActuatorOpen");
        pMTActuatorClose = dlsym(mt, "MTActuatorClose");
        pMTActuatorActuate = dlsym(mt, "MTActuatorActuate");
    }

    void *ds = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW);
    if (ds) {
        pDSGetBrightness = dlsym(ds, "DisplayServicesGetBrightness");
        pDSSetBrightness = dlsym(ds, "DisplayServicesSetBrightness");
        pDSBrightnessChanged = dlsym(ds, "DisplayServicesBrightnessChanged");
    }
}

static int contactCallback(MTDeviceRef device, ESTouch *touches, int count, double timestamp, int frame) {
    (void)device; (void)frame;
    ESFrameHandler handler = atomic_load(&frameHandler);
    if (handler) handler(touches, count, timestamp);
    return 0;
}

static void openActuator(MTDeviceRef device) {
    if (actuator || !pMTDeviceGetDeviceID || !pMTActuatorCreateFromDeviceID || !pMTActuatorOpen) return;
    uint64_t deviceID = 0;
    if (pMTDeviceGetDeviceID(device, &deviceID) != 0 || deviceID == 0) return;
    CFTypeRef a = pMTActuatorCreateFromDeviceID(deviceID);
    if (!a) return;
    if (pMTActuatorOpen(a) == 0) {
        actuator = a;
    } else {
        CFRelease(a);
    }
}

int32_t ESMultitouchStart(ESFrameHandler handler) {
    load();
    ESMultitouchStop();
    if (!pMTDeviceCreateList || !pMTRegisterContactFrameCallback || !pMTDeviceStart) return 0;

    atomic_store(&frameHandler, handler);
    devices = pMTDeviceCreateList();
    if (!devices) return 0;
    started = CFArrayCreateMutable(kCFAllocatorDefault, 0, NULL);

    CFIndex n = CFArrayGetCount(devices);
    for (CFIndex i = 0; i < n; i++) {
        MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(devices, i);
        if (pMTDeviceIsBuiltIn && !pMTDeviceIsBuiltIn(device)) continue;
        pMTRegisterContactFrameCallback(device, contactCallback);
        pMTDeviceStart(device, 0);
        CFArrayAppendValue(started, device);
        openActuator(device);
    }
    return (int32_t)CFArrayGetCount(started);
}

void ESMultitouchStop(void) {
    atomic_store(&frameHandler, NULL);
    if (started) {
        CFIndex n = CFArrayGetCount(started);
        for (CFIndex i = 0; i < n; i++) {
            MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(started, i);
            if (pMTUnregisterContactFrameCallback) pMTUnregisterContactFrameCallback(device, contactCallback);
            if (pMTDeviceStop) pMTDeviceStop(device);
        }
        CFRelease(started);
        started = NULL;
    }
    if (actuator) {
        if (pMTActuatorClose) pMTActuatorClose(actuator);
        CFRelease(actuator);
        actuator = NULL;
    }
    if (devices) {
        CFRelease(devices);
        devices = NULL;
    }
}

bool ESHapticActuate(int32_t actuationID) {
    if (!actuator || !pMTActuatorActuate) return false;
    return pMTActuatorActuate(actuator, actuationID, 0, 0.0f, 0.0f) == 0;
}

bool ESBrightnessGet(uint32_t displayID, float *value) {
    load();
    if (!pDSGetBrightness) return false;
    return pDSGetBrightness(displayID, value) == 0;
}

bool ESBrightnessSet(uint32_t displayID, float value) {
    load();
    if (!pDSSetBrightness) return false;
    bool ok = pDSSetBrightness(displayID, value) == 0;
    if (ok && pDSBrightnessChanged) pDSBrightnessChanged(displayID, (double)value);
    return ok;
}

void ESCursorAllowBackgroundHide(void) {
    typedef int32_t CGSConnectionID;
    CGSConnectionID (*defaultConnection)(void) = dlsym(RTLD_DEFAULT, "_CGSDefaultConnection");
    int32_t (*setProperty)(CGSConnectionID, CGSConnectionID, CFStringRef, CFTypeRef) =
        dlsym(RTLD_DEFAULT, "CGSSetConnectionProperty");
    if (!defaultConnection || !setProperty) return;
    CGSConnectionID cid = defaultConnection();
    setProperty(cid, cid, CFSTR("SetsCursorInBackground"), kCFBooleanTrue);
}
