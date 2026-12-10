# Changelog

All notable changes to SupremeDisplay are listed here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org/).

## [1.0.2] - 2026-12-10

### Added
- **Default for display**: the size picker has a one-click option for the size macOS ships with (for example 1470 × 956 on a MacBook Air), and the default size is labelled in the list.

### Fixed
- The panel now always closes when you click outside it.
- The brightness slider no longer turns orange at 100%, and snaps to exactly 100% when you drag close to it.

## [1.0.1] - 2026-12-10

### Fixed
- The MacBook screen now comes back when you unplug the monitor while it's switched off. macOS adds a placeholder display at that moment, which was mistaken for a monitor.

## [1.0.0] - 2026-12-10

First public release, rebuilt from a single-monitor personal tool.

### Added
- **Any display, any number of displays**, each with its own remembered settings.
- **Size and refresh pickers** listing every mode macOS generates, including hidden sharp (HiDPI) ones.
- **Keep it this way**: locks size, refresh rate and HDR, and restores them after sleep, replugging and macOS changes.
- **HDR** switch.
- **Brightness** per display through DDC, the MacBook backlight, or software dimming.
- **Dim to black** (0%) and **extra brightness** above 100% using HDR headroom.
- **Brightness keys** control the screen under the mouse, with an on-screen indicator.
- **Shortcuts**: ⌃⌥⌘↑/↓ brightness, ⌃⌥⌘B turns the MacBook screen off and back on.
- **Turn off the MacBook screen** without closing the lid, with safety rules (comes back on unplug, quit, or shortcut).
- **Monitor controls** over DDC: contrast, volume, mute, input switching.
- **Presets** per display.
- Experimental **XDR extra brightness** for MacBook Pro screens.
- Command line: `list`, `status`, `modes`, `set`, `hdr`, `ddc`, `macbook`, `snapshot`, `login`.
- Settings from the earlier single-monitor build are imported automatically.
- Log file at `~/Library/Logs/SupremeDisplay.log`.
- New app icon and menu-bar icon. Universal build (Apple silicon + Intel).

[1.0.2]: https://github.com/mikeyvibecodes/SupremeDisplay/releases/tag/v1.0.2
[1.0.1]: https://github.com/mikeyvibecodes/SupremeDisplay/releases/tag/v1.0.1
[1.0.0]: https://github.com/mikeyvibecodes/SupremeDisplay/releases/tag/v1.0.0
