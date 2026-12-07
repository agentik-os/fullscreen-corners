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
mkdir -p "$APP/Contents/MacOS"
cp build/FullscreenCorners "$APP/Contents/MacOS/FullscreenCorners"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$LABEL</string>
  <key>CFBundleName</key><string>FullscreenCorners</string>
  <key>CFBundleExecutable</key><string>FullscreenCorners</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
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
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ProcessType</key><string>Adaptive</string>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
</dict></plist>
PL
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "Installed and running: $APP"
