#!/bin/zsh
# Build FullscreenCorners.app, install it in ~/Applications and start it at login (hidden).
set -euo pipefail
cd "${0:A:h}"
APP="$HOME/Applications/FullscreenCorners.app"
LABEL="com.agentik.fullscreen-corners"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

mkdir -p build "$HOME/Applications" "$HOME/Library/LaunchAgents"
swiftc -O -swift-version 5 -target arm64-apple-macos14 Sources/main.swift -o build/FullscreenCorners

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp build/FullscreenCorners "$APP/Contents/MacOS/FullscreenCorners"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$LABEL</string>
  <key>CFBundleName</key><string>FullscreenCorners</string>
  <key>CFBundleDisplayName</key><string>Fullscreen Corners</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleExecutable</key><string>FullscreenCorners</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.1</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>LSBackgroundOnly</key><true/>
</dict></plist>
PL
codesign --force --sign - "$APP" >/dev/null 2>&1

cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$APP/Contents/MacOS/FullscreenCorners</string></array>
  <key>AssociatedBundleIdentifiers</key><string>$LABEL</string>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ProcessType</key><string>Adaptive</string>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
</dict></plist>
PL
launchctl bootstrap "gui/$(id -u)" "$PLIST"
# Register with LaunchServices so Finder, Spotlight and Login Items show the icon.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f -R -trusted "$APP" || true
touch "$APP"
echo "Installed and running: $APP (starts at every login, in the background)"
