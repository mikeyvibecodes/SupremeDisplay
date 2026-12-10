#!/bin/zsh
# Builds SupremeDisplay.app (universal: Apple silicon + Intel) and ad-hoc signs it.
#
#   ./scripts/build.sh             build into build/SupremeDisplay.app
#   ./scripts/build.sh --install   build, copy to /Applications and (re)launch it
#   ./scripts/build.sh --release   build plus build/SupremeDisplay.dmg and .zip
set -euo pipefail
cd "$(dirname "$0")/.."

# Universal builds need Xcode's build system; fall back to arm64 with the Command Line Tools.
if [[ -d /Applications/Xcode.app ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
  ARCHS=(--arch arm64 --arch x86_64)
else
  ARCHS=(--arch arm64)
fi

APP=build/SupremeDisplay.app
echo "→ Compiling (${ARCHS[*]})"
# Keep the builder's folder paths (and so their username) out of the app.
PRIVACY=(-Xswiftc -file-prefix-map -Xswiftc "$PWD=." -Xcc "-ffile-prefix-map=$PWD=.")
swift build -c release "${ARCHS[@]}" "${PRIVACY[@]}" 2>&1 | grep -vE "x86_64 architecture is deprecated" | tail -1
BIN=$(swift build -c release "${ARCHS[@]}" "${PRIVACY[@]}" --show-bin-path)/SupremeDisplay

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SupremeDisplay"
strip -S -x "$APP/Contents/MacOS/SupremeDisplay"  # debug symbols also hold build paths
cp Resources/Info.plist "$APP/Contents/Info.plist"

if [[ ! -f build/AppIcon.icns || scripts/make-icon.swift -nt build/AppIcon.icns ]]; then
  echo "→ Making the app icon"
  rm -rf build/AppIcon.iconset
  swift scripts/make-icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - --timestamp=none "$APP"
echo "✓ Built $APP"

case "${1:-}" in
  --install)
    # Quit gracefully so the running copy restores gamma and the MacBook screen.
    osascript -e 'quit app "SupremeDisplay"' 2>/dev/null || true
    sleep 1
    pkill -x SupremeDisplay 2>/dev/null || true
    rm -rf /Applications/SupremeDisplay.app
    cp -R "$APP" /Applications/
    # A new build is a new app to macOS: clear its old Accessibility entry so the switch works.
    tccutil reset Accessibility com.mikeyvibecodes.supremedisplay >/dev/null 2>&1 || true
    # Make LaunchServices (and the login item) resolve to the installed copy.
    LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    "$LSREGISTER" -u "$APP" 2>/dev/null || true
    "$LSREGISTER" -f /Applications/SupremeDisplay.app
    /Applications/SupremeDisplay.app/Contents/MacOS/SupremeDisplay login >/dev/null
    open /Applications/SupremeDisplay.app
    echo "✓ Installed and launched /Applications/SupremeDisplay.app"
    ;;
  --release)
    ditto -c -k --keepParent "$APP" build/SupremeDisplay.zip
    STAGE=$(mktemp -d)
    cp -R "$APP" "$STAGE/"
    ln -s /Applications "$STAGE/Applications"
    hdiutil create -volname "SupremeDisplay" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov build/SupremeDisplay.dmg >/dev/null
    rm -rf "$STAGE"
    echo "✓ Created build/SupremeDisplay.dmg and build/SupremeDisplay.zip"
    ;;
esac
