#import "CDisplayPrivate.h"
#import <dlfcn.h>

// MARK: - Symbol lookup

static void *Framework(const char *path) {
    return dlopen(path, RTLD_LAZY);
}

static void *SkyLight(void) {
    static void *handle;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ handle = Framework("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"); });
    return handle;
}

static void *DisplayServices(void) {
    static void *handle;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ handle = Framework("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"); });
    return handle;
}

/// Looks in SkyLight first, then everything already loaded (CoreGraphics re-exports many CGS symbols).
static void *Symbol(void *handle, const char *name) {
    void *sym = handle ? dlsym(handle, name) : NULL;
    return sym ? sym : dlsym(RTLD_DEFAULT, name);
}

// MARK: - IOAVService

extern IOReturn IOAVServiceCopyEDID(IOAVServiceRef service, CFDataRef _Nullable *_Nonnull edid);

CFDataRef SDAVServiceCopyEDID(IOAVServiceRef service) {
    CFDataRef edid = NULL;
    if (IOAVServiceCopyEDID(service, &edid) != kIOReturnSuccess) {
        if (edid) CFRelease(edid);
        return NULL;
    }
    return edid;
}

// MARK: - CGS modes

extern CGError CGSGetNumberOfDisplayModes(CGDirectDisplayID display, int *count);
extern CGError CGSGetDisplayModeDescriptionOfLength(CGDirectDisplayID display, int index, SDModeDescription *mode, int length);
extern CGError CGSGetCurrentDisplayMode(CGDirectDisplayID display, int *index);
extern CGError CGSConfigureDisplayMode(CGDisplayConfigRef config, CGDirectDisplayID display, int index);

_Static_assert(sizeof(SDModeDescription) == 0xD4, "CGS mode description must be 0xD4 bytes");

int32_t SDModeCount(CGDirectDisplayID display) {
    int count = 0;
    return CGSGetNumberOfDisplayModes(display, &count) == kCGErrorSuccess ? count : 0;
}

BOOL SDModeAt(CGDirectDisplayID display, int32_t index, SDModeDescription *out) {
    memset(out, 0, sizeof *out);
    return CGSGetDisplayModeDescriptionOfLength(display, index, out, (int)sizeof *out) == kCGErrorSuccess;
}

int32_t SDCurrentModeIndex(CGDirectDisplayID display) {
    int index = -1;
    return CGSGetCurrentDisplayMode(display, &index) == kCGErrorSuccess ? index : -1;
}

int32_t SDApplyModeIndex(CGDirectDisplayID display, int32_t index, BOOL permanently) {
    CGDisplayConfigRef config = NULL;
    CGError error = CGBeginDisplayConfiguration(&config);
    if (error != kCGErrorSuccess) return error;
    error = CGSConfigureDisplayMode(config, display, index);
    if (error != kCGErrorSuccess) {
        CGCancelDisplayConfiguration(config);
        return error;
    }
    return CGCompleteDisplayConfiguration(config, permanently ? kCGConfigurePermanently : kCGConfigureForSession);
}

// MARK: - Display enable / disable

typedef CGError (*SDEnableFn)(CGDisplayConfigRef, CGDirectDisplayID, bool);

static SDEnableFn EnableFn(void) {
    return (SDEnableFn)Symbol(SkyLight(), "CGSConfigureDisplayEnabled");
}

BOOL SDDisplayEnableAvailable(void) { return EnableFn() != NULL; }

int32_t SDSetDisplayEnabled(CGDirectDisplayID display, BOOL enabled, int32_t scope) {
    SDEnableFn fn = EnableFn();
    if (!fn) return kCGErrorNotImplemented;
    CGDisplayConfigRef config = NULL;
    CGError error = CGBeginDisplayConfiguration(&config);
    if (error != kCGErrorSuccess) return error;
    error = fn(config, display, enabled);
    if (error != kCGErrorSuccess) {
        CGCancelDisplayConfiguration(config);
        return error;
    }
    return CGCompleteDisplayConfiguration(config, (CGConfigureOption)scope);
}

// MARK: - HDR

typedef bool (*SDHDRQueryFn)(CGDirectDisplayID);
typedef int32_t (*SDHDRSetFn)(CGDirectDisplayID, bool, int32_t, int32_t);

BOOL SDHDRAvailable(void) {
    return Symbol(SkyLight(), "SLSDisplaySupportsHDRMode") && Symbol(SkyLight(), "SLSDisplayIsHDRModeEnabled") &&
           Symbol(SkyLight(), "SLSDisplaySetHDRModeEnabled");
}

BOOL SDDisplaySupportsHDR(CGDirectDisplayID display) {
    SDHDRQueryFn fn = (SDHDRQueryFn)Symbol(SkyLight(), "SLSDisplaySupportsHDRMode");
    return fn ? fn(display) : NO;
}

BOOL SDDisplayIsHDREnabled(CGDirectDisplayID display) {
    SDHDRQueryFn fn = (SDHDRQueryFn)Symbol(SkyLight(), "SLSDisplayIsHDRModeEnabled");
    return fn ? fn(display) : NO;
}

int32_t SDDisplaySetHDREnabled(CGDirectDisplayID display, BOOL enabled) {
    SDHDRSetFn fn = (SDHDRSetFn)Symbol(SkyLight(), "SLSDisplaySetHDRModeEnabled");
    return fn ? fn(display, enabled, 0, 0) : kCGErrorNotImplemented;
}

// MARK: - Native brightness (DisplayServices)

typedef bool (*SDCanChangeFn)(CGDirectDisplayID);
typedef int (*SDGetBrightnessFn)(CGDirectDisplayID, float *);
typedef int (*SDSetBrightnessFn)(CGDirectDisplayID, float);

BOOL SDNativeBrightnessAvailable(CGDirectDisplayID display) {
    SDCanChangeFn can = (SDCanChangeFn)Symbol(DisplayServices(), "DisplayServicesCanChangeBrightness");
    SDGetBrightnessFn get = (SDGetBrightnessFn)Symbol(DisplayServices(), "DisplayServicesGetBrightness");
    if (!can || !get || !can(display)) return NO;
    float value = -1;
    return get(display, &value) == 0 && value >= 0;
}

float SDNativeBrightness(CGDirectDisplayID display) {
    SDGetBrightnessFn get = (SDGetBrightnessFn)Symbol(DisplayServices(), "DisplayServicesGetBrightness");
    float value = -1;
    if (!get || get(display, &value) != 0) return -1;
    return value;
}

BOOL SDSetNativeBrightness(CGDirectDisplayID display, float value) {
    SDSetBrightnessFn set = (SDSetBrightnessFn)Symbol(DisplayServices(), "DisplayServicesSetBrightness");
    return set ? set(display, value) == 0 : NO;
}
