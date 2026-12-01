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
static int32_t (*pMTDeviceGetFamilyID)(MTDeviceRef, int32_t *);
static int32_t (*pMTDeviceGetSensorSurfaceDimensions)(MTDeviceRef, int32_t *, int32_t *);

static CFTypeRef (*pMTActuatorCreateFromDeviceID)(uint64_t);
static int32_t (*pMTActuatorOpen)(CFTypeRef);
static int32_t (*pMTActuatorClose)(CFTypeRef);
static int32_t (*pMTActuatorActuate)(CFTypeRef, int32_t, uint32_t, float, float);

static int (*pDSGetBrightness)(uint32_t, float *);
static int (*pDSSetBrightness)(uint32_t, float);
static void (*pDSBrightnessChanged)(uint32_t, double);

#define ES_MAX_DEVICES 8

static bool loaded = false;
static CFMutableArrayRef devices = NULL;
static MTDeviceRef started[ES_MAX_DEVICES];
static bool startedBuiltIn[ES_MAX_DEVICES];
static CFTypeRef actuators[ES_MAX_DEVICES];
static _Atomic int32_t startedCount = 0;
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
        pMTDeviceGetFamilyID = dlsym(mt, "MTDeviceGetFamilyID");
        pMTDeviceGetSensorSurfaceDimensions = dlsym(mt, "MTDeviceGetSensorSurfaceDimensions");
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
    (void)frame;
    ESFrameHandler handler = atomic_load(&frameHandler);
    if (!handler) return 0;
    int32_t n = atomic_load(&startedCount);
    for (int32_t i = 0; i < n; i++) {
        if (started[i] == device) {
            handler(i, touches, count, timestamp);
            break;
        }
    }
    return 0;
}

/// Trackpads are wider than tall; a Magic Mouse's touch surface is taller than wide.
static bool isTrackpad(MTDeviceRef device) {
    if (pMTDeviceIsBuiltIn && pMTDeviceIsBuiltIn(device)) return true;
    if (pMTDeviceGetSensorSurfaceDimensions) {
        int32_t w = 0, h = 0;
        if (pMTDeviceGetSensorSurfaceDimensions(device, &w, &h) == 0 && w > 0 && h > 0) return w > h;
    }
    if (pMTDeviceGetFamilyID) {
        int32_t family = 0;
        // 112/113: Magic Mouse.
        if (pMTDeviceGetFamilyID(device, &family) == 0) return family != 112 && family != 113;
    }
    return false;
}

static CFTypeRef openActuator(MTDeviceRef device) {
    if (!pMTDeviceGetDeviceID || !pMTActuatorCreateFromDeviceID || !pMTActuatorOpen) return NULL;
    uint64_t deviceID = 0;
    if (pMTDeviceGetDeviceID(device, &deviceID) != 0 || deviceID == 0) return NULL;
    CFTypeRef a = pMTActuatorCreateFromDeviceID(deviceID);
    if (!a) return NULL;
    if (pMTActuatorOpen(a) == 0) return a;
    CFRelease(a);
    return NULL;
}

int32_t ESMultitouchStart(ESFrameHandler handler) {
    load();
    ESMultitouchStop();
    if (!pMTDeviceCreateList || !pMTRegisterContactFrameCallback || !pMTDeviceStart) return 0;

    devices = pMTDeviceCreateList();
    if (!devices) return 0;

    int32_t n = 0;
    CFIndex total = CFArrayGetCount(devices);
    for (CFIndex i = 0; i < total && n < ES_MAX_DEVICES; i++) {
        MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(devices, i);
        if (!isTrackpad(device)) continue;
        started[n] = device;
        startedBuiltIn[n] = pMTDeviceIsBuiltIn ? pMTDeviceIsBuiltIn(device) : true;
        actuators[n] = openActuator(device);
        n++;
    }
    atomic_store(&startedCount, n);
    atomic_store(&frameHandler, handler);
    for (int32_t i = 0; i < n; i++) {
        pMTRegisterContactFrameCallback(started[i], contactCallback);
        pMTDeviceStart(started[i], 0);
    }
    return n;
}

void ESMultitouchStop(void) {
    atomic_store(&frameHandler, NULL);
    int32_t n = atomic_load(&startedCount);
    for (int32_t i = 0; i < n; i++) {
        if (pMTUnregisterContactFrameCallback) pMTUnregisterContactFrameCallback(started[i], contactCallback);
        if (pMTDeviceStop) pMTDeviceStop(started[i]);
        if (actuators[i]) {
            if (pMTActuatorClose) pMTActuatorClose(actuators[i]);
            CFRelease(actuators[i]);
            actuators[i] = NULL;
        }
        started[i] = NULL;
    }
    atomic_store(&startedCount, 0);
    if (devices) {
        CFRelease(devices);
        devices = NULL;
    }
}

bool ESMultitouchIsBuiltIn(int32_t device) {
    if (device < 0 || device >= atomic_load(&startedCount)) return false;
    return startedBuiltIn[device];
}

int32_t ESMultitouchDeviceCount(void) {
    load();
    if (!pMTDeviceCreateList) return 0;
    CFMutableArrayRef list = pMTDeviceCreateList();
    if (!list) return 0;
    int32_t n = (int32_t)CFArrayGetCount(list);
    CFRelease(list);
    return n;
}

bool ESHapticActuate(int32_t device, int32_t actuationID) {
    if (device < 0 || device >= atomic_load(&startedCount)) return false;
    CFTypeRef a = actuators[device];
    if (!a || !pMTActuatorActuate) return false;
    return pMTActuatorActuate(a, actuationID, 0, 0.0f, 0.0f) == 0;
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
