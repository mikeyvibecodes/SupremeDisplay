# Contributing to SupremeDisplay

Thanks for helping! Bug reports from different monitors are especially valuable: every display behaves a little differently.

## Reporting a bug

Open an [issue](https://github.com/mikeyvibecodes/SupremeDisplay/issues/new/choose) and include the output of:

```sh
SD=/Applications/SupremeDisplay.app/Contents/MacOS/SupremeDisplay
$SD list
$SD status
$SD ddc
```

Also include your macOS version and Mac model, and how the monitor is connected (direct cable, hub, adapter).

## Making a change

1. Fork and branch: `git checkout -b my-change`
2. Build, install and try it:
   ```sh
   ./scripts/build.sh --install
   ```
   Each new build needs the Accessibility permission again for the brightness keys. `--install` clears the old entry.
3. Run the tests:
   ```sh
   DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
   ```
4. Check the UI renders well in light and dark:
   ```sh
   .build/debug/SupremeDisplay snapshot /tmp/panel.png
   ```
5. Open a pull request saying **what** changed, **why**, and **which displays** you tested on.

## Ground rules

- **Never leave the user without a screen.** Anything that turns a display off or dims it must have a way back (unplug, quit, shortcut).
- **Read-only commands stay read-only.** `list`, `status`, `modes`, `ddc` and `snapshot` must not change anything.
- **Private APIs go through `CDisplayPrivate`** and are resolved with `dlsym` where possible, so a missing symbol disables a feature instead of crashing.
- **No polling** beyond the existing 4-second gamma watchdog; react to system notifications.
- **Plain words in the UI.** "Keep it this way", not "Enable configuration enforcement".
- Pure logic (mode matching, DDC packets, brightness maths) belongs in testable types with tests.

## Code layout

| Folder | What's there |
|---|---|
| `Sources/CDisplayPrivate` | Private API declarations and small C helpers |
| `Sources/SupremeDisplay/Core` | `DisplayManager` (all displays), `DisplayState` (one display), modes, DDC, brightness, settings |
| `Sources/SupremeDisplay/Input` | Brightness-key event tap, Carbon shortcuts |
| `Sources/SupremeDisplay/UI` | Menu-bar panel, brightness overlay |
| `Sources/SupremeDisplay/App` | App delegate, command line |

## Releasing (maintainers)

1. Bump `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`.
2. Add a [`CHANGELOG.md`](CHANGELOG.md) entry.
3. `./scripts/build.sh --release`
4. `gh release create vX.Y.Z build/SupremeDisplay.dmg build/SupremeDisplay.zip --title "SupremeDisplay vX.Y.Z" --notes-file <notes>`
