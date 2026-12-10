#!/bin/zsh
# Builds SupremeDisplay.app (release, arm64), ad-hoc signs it, and with
# --install copies it to /Applications and (re)launches it; --dmg also
# packages it as build/SupremeDisplay-<version>.dmg.
set -euo pipefail
cd "$(dirname "$0")/.."

APP=build/SupremeDisplay.app
swift build -c release --arch arm64
BIN=$(swift build -c release --arch arm64 --show-bin-path)/SupremeDisplay

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SupremeDisplay"
cp Resources/Info.plist "$APP/Contents/Info.plist"

if [[ ! -f build/AppIcon.icns ]]; then
  swift scripts/make-icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - --timestamp=none "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--dmg" ]]; then
  VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
  DMG="build/SupremeDisplay-$VERSION.dmg"
  STAGE=$(mktemp -d)
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  rm -f "$DMG"
  hdiutil create -volname "SupremeDisplay" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
  rm -rf "$STAGE"
  echo "Built $DMG"
fi

if [[ "${1:-}" == "--install" ]]; then
  pkill -x SupremeDisplay 2>/dev/null || true
  rm -rf /Applications/SupremeDisplay.app
  cp -R "$APP" /Applications/
  # Make LaunchServices (and the login item) resolve to the installed copy.
  LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  "$LSREGISTER" -u "$APP" 2>/dev/null || true
  "$LSREGISTER" -f /Applications/SupremeDisplay.app
  /Applications/SupremeDisplay.app/Contents/MacOS/SupremeDisplay login
  open /Applications/SupremeDisplay.app
  echo "Installed and launched /Applications/SupremeDisplay.app"
fi
