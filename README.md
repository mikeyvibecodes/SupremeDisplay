# SupremeDisplay

A tiny menu bar app that keeps one specific monitor, an **LG ULTRAWIDE (2560×1080, 100 Hz)** on a
MacBook Air M4, as sharp as macOS can make it. It replaces the parts of BetterDisplay this setup used.
The MacBook's own screen is never touched.

## What it does

| | |
|---|---|
| **Locks "looks like 2048×864" HiDPI** | 4096×1728 rendering downsampled to the panel. Same UI size as before, and the sharpest possible at that size (4096 px is the widest framebuffer this display pipe takes). |
| **Sharp text preset (default)** | HDR off at 100 Hz: full-range RGB 4:4:4, the sharpest text this link can carry. With Night Shift on, SDR shows its warm tint more strongly than HDR does. |
| **HDR preset** | HDR on at 100 Hz (what BetterDisplay ran). Over the hub, colour detail travels as YCbCr 4:2:2. |
| **HDR, full colour preset** | HDR on at 75 Hz: the fastest rate at which this link carries HDR as full RGB 10-bit. |
| **Self-healing** | Re-applies the mode and HDR state after sleep/wake, replugs, and any macOS display change (capped at 4 fixes/min so it can't flicker-loop). |
| **Brightness 15–200 %** | Uses DDC/CI if the monitor answers; otherwise the gamma table. Above 100 % (HDR presets only) it brightens into the LG's HDR headroom (2.48× reported, capped at 200 %). Scaling is in linear light so highlights don't clip; a watchdog re-applies it if macOS resets the table. Night Shift is unaffected. |
| **Crisp text toggle** | Font smoothing off (already the setting on this Mac). |
| **Open at login** | Registered with `SMAppService`. |

## How it works (the non-obvious parts)

- **Hidden HiDPI modes.** macOS generates 2048×864 HiDPI for the LG but flags it hidden, so
  `CGDisplayCopyAllDisplayModes` never lists it. The app reads the full mode list with the private
  CGS mode API (`CGSGetNumberOfDisplayModes` / `CGSGetDisplayModeDescriptionOfLength`) and switches with
  `CGSConfigureDisplayMode`. No system override files or admin rights are needed.
- **Brightness above 100 %**: with HDR on, gamma-table values above 1.0 land in the EDR headroom. The table is built as `(x^2.2 · gain)^(1/2.2)`.
- **HDR** is toggled through SkyLight's `SLSDisplaySetHDRModeEnabled` (resolved with `dlsym`).
- **DDC/CI** goes through `IOAVService` on the `DCPAVServiceProxy` for the external display. It is
  matched by EDID vendor and product.
- **Link facts** shown in the panel come from the `IOPortTransportStateDisplayPort` registry entry.

## Hardware notes (measured)

The LG is connected through a generic USB-C hub's **HDMI** port. The hub gives DisplayPort only
2 lanes at HBR2 (5.4 Gbps) into a DP→HDMI converter, and that converter blocks DDC. A direct
**USB-C → DisplayPort** cable (or USB-C → HDMI 2.0) would give 4 lanes, RGB 10-bit at 100 Hz, HDR
without chroma subsampling, and working hardware brightness and volume. The app picks all of that
up automatically.

## Build & install

Requires only Xcode's Command Line Tools (Swift 6).

```sh
./scripts/build.sh            # build/SupremeDisplay.app
./scripts/build.sh --install  # copy to /Applications, register login item, launch
```

Tests (Swift Testing; with only Command Line Tools installed, the framework paths are needed):

```sh
F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
L=/Library/Developer/CommandLineTools/Library/Developer/usr/lib
swift test -Xswiftc -F -Xswiftc $F -Xlinker -F -Xlinker $F -Xlinker -rpath -Xlinker $F -Xlinker -rpath -Xlinker $L
```

## Command line

```sh
SD=/Applications/SupremeDisplay.app/Contents/MacOS/SupremeDisplay
$SD status            # mode, HDR, link, lock status
$SD modes             # every mode macOS generates for the LG (incl. hidden HiDPI)
$SD apply sharp       # or: hdr | hdrFullColour
$SD hdr [on|off]
$SD ddc               # probe hardware controls
$SD login [off]       # (re)register as login item
$SD snapshot out.png  # render the panel
```

## Layout

```
Sources/CDisplayPrivate/   private API declarations + small ObjC shims (CGS modes, IOAVService, SkyLight HDR)
Sources/SupremeDisplay/
  Core/LGProfile.swift       the monitor's identity, measured facts, presets
  Core/Models.swift          ModeInfo / ModeTarget / ModeMatcher (pure, tested)
  Core/Displays.swift        CGS mode list + apply, HDR, DP link info
  Core/DDC.swift             DDC/CI packets (tested) + IOAVService channel
  Core/DisplayController.swift  the lock: events → enforce → verify
  Core/System.swift          software dimming, font smoothing, login item, settings
  UI/PanelView.swift         SwiftUI menu bar panel
  App/                       AppKit status item shell, CLI, entry point
```
