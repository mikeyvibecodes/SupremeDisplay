#import "CDisplayPrivate.h"
#import <dlfcn.h>

extern IOReturn IOAVServiceCopyEDID(IOAVServiceRef service, CFDataRef _Nullable *_Nonnull edid);

CFDataRef SDAVServiceCopyEDID(IOAVServiceRef service) {
    CFDataRef edid = NULL;
    if (IOAVServiceCopyEDID(service, &edid) != kIOReturnSuccess) {
        if (edid) CFRelease(edid);
        return NULL;
    }
    return edid;
}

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

typedef bool (*SDHDRQueryFn)(CGDirectDisplayID);
typedef int32_t (*SDHDRSetFn)(CGDirectDisplayID, bool, int32_t, int32_t);

static void *SkyLight(void) {
    static void *handle;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
    });
    return handle;
}

static void *SkyLightSymbol(const char *name) {
    void *h = SkyLight();
    return h ? dlsym(h, name) : NULL;
}

BOOL SDHDRAvailable(void) {
    return SkyLightSymbol("SLSDisplaySupportsHDRMode") && SkyLightSymbol("SLSDisplayIsHDRModeEnabled") &&
           SkyLightSymbol("SLSDisplaySetHDRModeEnabled");
}

BOOL SDDisplaySupportsHDR(CGDirectDisplayID display) {
    SDHDRQueryFn fn = (SDHDRQueryFn)SkyLightSymbol("SLSDisplaySupportsHDRMode");
    return fn ? fn(display) : NO;
}

BOOL SDDisplayIsHDREnabled(CGDirectDisplayID display) {
    SDHDRQueryFn fn = (SDHDRQueryFn)SkyLightSymbol("SLSDisplayIsHDRModeEnabled");
    return fn ? fn(display) : NO;
}

int32_t SDDisplaySetHDREnabled(CGDirectDisplayID display, BOOL enabled) {
    SDHDRSetFn fn = (SDHDRSetFn)SkyLightSymbol("SLSDisplaySetHDRModeEnabled");
    return fn ? fn(display, enabled, 0, 0) : kCGErrorNotImplemented;
}
