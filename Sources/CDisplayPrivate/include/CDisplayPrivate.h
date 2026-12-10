// Private macOS display APIs used by SupremeDisplay.
//
// None of these are public SDK API. They are the same entry points used by
// BetterDisplay, MonitorControl, Lunar and m1ddc. Everything except the
// IOAVService and CGS mode calls is resolved with dlsym, so a symbol missing
// on a future macOS degrades to "unavailable" instead of a launch crash.

#ifndef CDISPLAYPRIVATE_H
#define CDISPLAYPRIVATE_H

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <IOKit/IOKitLib.h>

NS_ASSUME_NONNULL_BEGIN

// MARK: - IOAVService (DDC/CI over the Apple Silicon display pipe, IOKit)

typedef CFTypeRef IOAVServiceRef;

/// Creates an AV service for a `DCPAVServiceProxy` registry entry. +1 retained.
CF_RETURNS_RETAINED IOAVServiceRef _Nullable IOAVServiceCreateWithService(CFAllocatorRef _Nullable allocator, io_service_t service);
IOReturn IOAVServiceReadI2C(IOAVServiceRef service, uint32_t chipAddress, uint32_t offset, void *outputBuffer, uint32_t outputBufferSize);
IOReturn IOAVServiceWriteI2C(IOAVServiceRef service, uint32_t chipAddress, uint32_t dataAddress, const void *inputBuffer, uint32_t inputBufferSize);

/// Copies the EDID seen by this AV service, or NULL.
CF_RETURNS_RETAINED CFDataRef _Nullable SDAVServiceCopyEDID(IOAVServiceRef service);

// MARK: - CGS display modes (CoreGraphics)
//
// The public CGDisplayCopyAllDisplayModes hides scaled HiDPI modes that macOS
// generates but flags as not-for-UI (often the sharpest ones). The CGS list
// exposes every mode by index, and CGSConfigureDisplayMode can select any.

/// One CGS mode description (0xD4 bytes).
typedef struct {
    uint32_t modeNumber;
    uint32_t flags;
    uint32_t width;
    uint32_t height;
    uint32_t depth;
    uint32_t reserved1[42];
    uint16_t reserved2;
    uint16_t refreshRate;
    uint32_t reserved3[4];
    float density;
} SDModeDescription;

int32_t SDModeCount(CGDirectDisplayID display);
/// Fills `out` for mode `index`; returns NO on error.
BOOL SDModeAt(CGDirectDisplayID display, int32_t index, SDModeDescription *out);
/// The CGS index of the current mode, or -1.
int32_t SDCurrentModeIndex(CGDirectDisplayID display);
/// Switches one display to CGS mode `index`. Returns a CGError (0 = success).
int32_t SDApplyModeIndex(CGDirectDisplayID display, int32_t index, BOOL permanently);

// MARK: - Turning a display off and on (CGSConfigureDisplayEnabled)

/// YES when this macOS offers the call.
BOOL SDDisplayEnableAvailable(void);
/// Disables or re-enables a display, like unplugging it. `scope` is a
/// CGConfigureOption (0 = for this app only, 1 = for the session).
/// Returns a CGError (0 = success).
int32_t SDSetDisplayEnabled(CGDirectDisplayID display, BOOL enabled, int32_t scope);

// MARK: - SkyLight HDR (all return NO / non-zero when unavailable)

BOOL SDHDRAvailable(void);
BOOL SDDisplaySupportsHDR(CGDirectDisplayID display);
BOOL SDDisplayIsHDREnabled(CGDirectDisplayID display);
/// Returns 0 (kCGErrorSuccess) on success.
int32_t SDDisplaySetHDREnabled(CGDirectDisplayID display, BOOL enabled);

// MARK: - DisplayServices (built-in panel brightness)

BOOL SDNativeBrightnessAvailable(CGDirectDisplayID display);
/// 0...1, or a negative value on error.
float SDNativeBrightness(CGDirectDisplayID display);
BOOL SDSetNativeBrightness(CGDirectDisplayID display, float value);

NS_ASSUME_NONNULL_END

#endif
