<div align="center">

<img src="docs/logo-1024.png" width="160" alt="SupremeDisplay logo: a monitor going from blurry to sharp, with a sparkle">

# SupremeDisplay

**Make every display sharper, brighter and easier to control, from your menu bar.**

A free, open-source macOS app with the display features people use most: hidden sharp (HiDPI) resolutions, HDR, brightness keys for external monitors, extra brightness, dim-to-black, and turning the MacBook screen off.

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)](#requirements)
[![Swift](https://img.shields.io/badge/Swift%206-SwiftUI-F05138?logo=swift&logoColor=white)](Sources/SupremeDisplay)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Download](https://img.shields.io/github/v/release/mikeyvibecodes/SupremeDisplay?label=Download&color=7c3aed)](https://github.com/mikeyvibecodes/SupremeDisplay/releases/latest)

[Download](https://github.com/mikeyvibecodes/SupremeDisplay/releases/latest) · [Features](#features) · [Keyboard](#keyboard) · [Help](#troubleshooting)

</div>

---

## Features

| | What you get |
|---|---|
| ✦ **Sharp resolutions** | macOS hides many of the sharpest "rendered at 2×" (HiDPI) sizes. SupremeDisplay lists **all** of them, so text looks crisp at the size you like. |
| 🔒 **Keep it this way** | Locks the size, refresh rate and HDR. If macOS changes them after sleep, replugging or an update, they're put back within a second. |
| ☀️ **Brightness for every monitor** | One slider per display. It uses the monitor's own brightness when it supports DDC, and software dimming when it doesn't (for example behind many USB-C hubs). |
| ⌨️ **Brightness keys work on monitors** | The keyboard brightness keys change **whichever screen your mouse is on**, with an on-screen indicator. |
| 🌑 **Dim to black** | Go below the monitor's minimum, all the way to 0%. |
| 🔆 **Extra brightness** | With HDR on, go **above 100%** (up to 200%) using the display's HDR headroom. |
| 💻 **Turn off the MacBook screen** | Switch the built-in screen off **without closing the lid**. Windows move to your monitor. It comes back by itself when you unplug the monitor. |
| 🎛️ **Monitor controls** | On monitors that support DDC: contrast, volume and mute, and **input switching** (HDMI, DisplayPort, USB-C). |
| 💾 **Presets** | Save a display's size, HDR and brightness under a name ("Movies", "Coding") and switch back in one click. |
| 🖥️ **Any number of displays** | Each display keeps its own settings, remembered across reconnects. |
| Aa **Crisp text** | Optional thinner, sharper text rendering. |

> **Experimental:** extra brightness on MacBook Pro XDR screens. It's built and switched on automatically when the screen reports XDR headroom, but hasn't been tested on real XDR hardware yet. [Feedback welcome](https://github.com/mikeyvibecodes/SupremeDisplay/issues).

---

## Install

### 1. Download

1. Go to the [**latest release**](https://github.com/mikeyvibecodes/SupremeDisplay/releases/latest) and download **`SupremeDisplay.dmg`**.
2. Open it and drag **SupremeDisplay** onto **Applications**.

### 2. Open it the first time

SupremeDisplay is free and not from the App Store, so macOS asks you to confirm once:

1. Open **SupremeDisplay** from Applications. macOS says it can't verify it. Click **Done**.
2. Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.

<details>
<summary>Prefer Terminal?</summary>

```sh
xattr -dr com.apple.quarantine /Applications/SupremeDisplay.app && open /Applications/SupremeDisplay.app
```
</details>

### 3. Allow the brightness keys (optional)

To let the keyboard brightness keys control your monitors, macOS needs your OK:

1. Click the menu-bar icon → **Allow…** next to *"Needs permission to read the keys"*.
2. Turn on **SupremeDisplay** in **Privacy & Security → Accessibility**.

It starts working within a few seconds, with no restart needed. Everything else works without this permission.

---

## How to use

Click the icon in the menu bar (a monitor with a sparkle). If you have more than one display, pick one at the top.

| Section | What it does |
|---|---|
| **Size** | Every size macOS offers. **Default for display** (top of the list) goes back to the size your Mac shipped with. The **Sharp** group is rendered at 2× and looks crispest. ✦ marks a sharp size. |
| **Refresh** | Refresh rates available at that size. |
| **HDR** | Turns HDR on or off (displays that support it). |
| **Keep it this way** | Locks size, refresh and HDR. The top-right badge says **Locked** when everything matches. |
| **Brightness** | 0% is black. Above 100% (orange) uses HDR headroom. The line below says how brightness is controlled. |
| **Monitor controls** | Contrast, volume, mute and input, when your monitor supports DDC. |
| **Presets** | **Save current** stores size, HDR and brightness. Click a preset to apply it. Hover to delete. |
| **Turn off MacBook screen** | Switches the built-in screen off while a monitor is connected. |
| **Brightness keys control monitors** | Keys change the screen under your mouse. Over the MacBook screen they work as normal. |
| **Crisp text** | Thinner, sharper letters. Apps pick it up when reopened. |
| **Re-apply** | Applies the saved settings again right now. |

---

## Keyboard

| Keys | What happens |
|---|---|
| **Brightness keys** (F1/F2, or 🔅🔆) | Change the brightness of the screen under the mouse. Needs the [permission](#3-allow-the-brightness-keys-optional). |
| **⌃ ⌥ ⌘ ↑** / **⌃ ⌥ ⌘ ↓** | Brightness up/down on the screen under the mouse. **Always works**, no permission needed, including on the MacBook screen. |
| **⌃ ⌥ ⌘ B** | **Turns the MacBook screen off**, press again to **bring it back**. Turning off needs a monitor connected. |

---

## 💻 Turning off the MacBook screen

Turn on **Turn off MacBook screen**. macOS treats the built-in screen as unplugged: windows and the menu bar move to your monitor, and nothing can open on the MacBook screen.

It's designed so you can never end up without a screen:

| Safety rule | |
|---|---|
| Only allowed while another display is connected | ✅ |
| Comes back **automatically when you unplug** the last monitor | ✅ |
| Comes back when you **quit** SupremeDisplay | ✅ |
| **⌃⌥⌘B** brings it back any time (same key turns it off) | ✅ |
| A closed lid is left alone | ✅ |

> Using [BringHere](https://github.com/mikeyvibecodes/BringHere) to keep apps off the MacBook screen? This switch does it at the source.

---

## Requirements

- macOS 14 Sonoma or newer
- Apple silicon or Intel Mac. Monitor hardware controls (DDC) need **Apple silicon**; everything else works on both.

## Troubleshooting

<details>
<summary><b>My screen went black</b></summary>

You've probably dimmed to 0%. Put the mouse on that screen and press **⌃⌥⌘↑** a few times. Quitting SupremeDisplay also resets the screen.
</details>

<details>
<summary><b>The MacBook screen stays off</b></summary>

Press **⌃⌥⌘B**. If SupremeDisplay isn't running, unplug the monitor, or run:

```sh
/Applications/SupremeDisplay.app/Contents/MacOS/SupremeDisplay macbook on
```
Closing and opening the lid, or restarting, also brings it back.
</details>

<details>
<summary><b>Brightness says "Software dimming" and there's no volume or input</b></summary>

Your monitor isn't answering DDC. Common reasons:

- The cable goes through a **USB-C hub or adapter** that blocks DDC (many do, especially HDMI ones). A direct USB-C → DisplayPort or USB-C → HDMI cable usually fixes it.
- **DDC/CI is turned off** in the monitor's own menu.
- It's an Intel Mac (DDC isn't supported there yet).

Software dimming still works, including dim-to-black and extra brightness.
</details>

<details>
<summary><b>The brightness keys don't change my monitor</b></summary>

- Check **Brightness keys control monitors** is on and there's no *"Needs permission"* warning.
- After an **update**, macOS may need the permission again. Remove SupremeDisplay from **Privacy & Security → Accessibility** with **–**, then click **Allow…** again.
- Third-party keyboards often don't have brightness keys. Use **⌃⌥⌘↑ / ↓**.
</details>

<details>
<summary><b>A size I want isn't in the list</b></summary>

SupremeDisplay shows every mode macOS generates for your display, including the hidden ones. Creating brand-new sharp sizes is planned for v2 (see the [roadmap](#roadmap)).
</details>

<details>
<summary><b>"macOS keeps changing it back; paused for a minute"</b></summary>

The display refused the locked setting several times in a row, so the lock backs off for a minute to avoid flickering, then tries again by itself. To retry now, click **Re-apply**.
</details>

<details>
<summary><b>Something else is wrong</b></summary>

SupremeDisplay writes what it does to a log file. Attach it to a [bug report](https://github.com/mikeyvibecodes/SupremeDisplay/issues/new/choose):

```sh
open ~/Library/Logs/SupremeDisplay.log
```
</details>

## Command line

The app doubles as a command-line tool, handy for scripts and troubleshooting:

```sh
SD=/Applications/SupremeDisplay.app/Contents/MacOS/SupremeDisplay
$SD list                       # every connected display
$SD status                     # mode, HDR, brightness, link (first external display)
$SD modes "LG"                 # every size, including hidden sharp ones
$SD set 2048x864@100           # switch size once (sharp; add "standard" for non-HiDPI)
$SD hdr on                     # read or set HDR
$SD ddc                        # read the monitor's own controls
$SD macbook off                # turn the MacBook screen off/on
```

`[display]` can be part of a name or a display ID. Default: the first external display.

## Privacy & security

- **No internet access**, no analytics, no accounts.
- **Accessibility** permission is only used to read the two brightness keys (and only if you turn that on).
- SupremeDisplay uses **private macOS APIs** (the same ones BetterDisplay, MonitorControl and Lunar use) for hidden modes, HDR, DDC and the MacBook screen. They're looked up safely, so on a future macOS a missing one turns that feature off instead of crashing.

Details: [SECURITY.md](SECURITY.md).

---

## Build from source

Needs Xcode or the Command Line Tools (Xcode is required for the universal build and the tests).

```sh
git clone https://github.com/mikeyvibecodes/SupremeDisplay.git
cd SupremeDisplay
./scripts/build.sh --install     # build, install to /Applications, launch
```

| Command | Result |
|---|---|
| `./scripts/build.sh` | `build/SupremeDisplay.app` (universal with Xcode, else Apple silicon) |
| `./scripts/build.sh --install` | Builds, installs, relaunches |
| `./scripts/build.sh --release` | Also `build/SupremeDisplay.dmg` and `.zip` |
| `swift test` | Unit tests (with Xcode: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test`) |
| `SupremeDisplay snapshot panel.png` | Renders the panel (light and dark) for UI checks |

### How it works

| Feature | How |
|---|---|
| Hidden sharp modes | Private CGS mode list (`CGSGetDisplayModeDescriptionOfLength`) and `CGSConfigureDisplayMode` |
| Lock | Display reconfiguration callback, wake and screen notifications; at most 4 automatic fixes a minute per display |
| HDR | SkyLight `SLSDisplaySetHDRModeEnabled` |
| DDC/CI | `IOAVService` I²C on `DCPAVServiceProxy`, matched to the display by EDID |
| Software dimming and boost | Gamma table scaled in linear light; above 100% lands in EDR headroom |
| MacBook backlight | DisplayServices `DisplayServicesSetBrightness` |
| MacBook screen off | `CGSConfigureDisplayEnabled` (session-scoped, with the safety rules above) |
| Brightness keys | Session event tap on `NX_SYSDEFINED` brightness events |
| Shortcuts | Carbon `RegisterEventHotKey` (no permission needed) |

### Project layout

```
SupremeDisplay/
├── Sources/
│   ├── CDisplayPrivate/          # private API declarations (Objective-C)
│   └── SupremeDisplay/
│       ├── App/                  # app delegate, command line
│       ├── Core/                 # displays, modes, brightness, DDC, settings
│       ├── Input/                # brightness keys, shortcuts
│       └── UI/                   # menu-bar panel, brightness overlay
├── Tests/                        # unit tests (Swift Testing)
├── Resources/Info.plist
├── scripts/                      # build.sh, make-icon.swift
└── docs/logo-1024.png
```

## Roadmap

- [ ] **v2:** create new sharp (HiDPI) sizes for monitors where macOS offers none (virtual-display technique)
- [ ] Custom shortcuts
- [ ] Brightness sync across displays
- [ ] Signed and notarized builds (no "Open Anyway" step)

## Related

- **[BringHere](https://github.com/mikeyvibecodes/BringHere)**: moves apps off the MacBook screen and onto your monitor.
- **[Lidless](https://github.com/mikeyvibecodes/Lidless)**: keeps using your monitor with the MacBook lid closed, even on battery.

## Contributing

Bug reports, ideas and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE). Not affiliated with BetterDisplay or Apple.
