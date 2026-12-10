# Security & Privacy

## What SupremeDisplay does

- Changes display settings: resolution, refresh rate, HDR, the gamma table (software brightness), and the built-in screen's on/off state.
- Talks to monitors over DDC/CI (brightness, contrast, volume, input).
- Optionally reads the **keyboard brightness keys**, through a macOS event tap that needs the **Accessibility** permission. It only acts on the two brightness keys; every other key passes through untouched and is never stored or logged.

## What it does not do

- No internet access (there's no networking code), no analytics, no crash reporting, no accounts.
- It doesn't read your screen contents, files or other keystrokes.
- It doesn't need admin rights and installs nothing outside its own app and preferences.

Settings are stored locally under `com.mikeyvibecodes.supremedisplay`.

## Private APIs

Like BetterDisplay, MonitorControl and Lunar, SupremeDisplay uses undocumented macOS APIs (CGS display modes, SkyLight HDR, IOAVService DDC, DisplayServices, `CGSConfigureDisplayEnabled`). They're declared in [`Sources/CDisplayPrivate`](Sources/CDisplayPrivate) and, where possible, looked up at runtime, so a future macOS without one disables that feature instead of crashing.

## Reporting a security issue

Please **don't** open a public issue. Use GitHub's
[private vulnerability reporting](https://github.com/mikeyvibecodes/SupremeDisplay/security/advisories/new).
