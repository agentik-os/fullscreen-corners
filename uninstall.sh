#!/bin/zsh
# Stop FullscreenCorners and remove every trace.
LABEL="com.agentik.fullscreen-corners"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
rm -rf "$HOME/Applications/FullscreenCorners.app"
defaults delete "$LABEL" 2>/dev/null || true
echo "FullscreenCorners removed."
