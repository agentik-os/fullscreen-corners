<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/hero-dark.png">
    <img src="docs/hero-light.png" alt="FullscreenCorners: rounded top corners for full-screen apps" width="100%">
  </picture>
</p>

<p align="center"><img src="docs/icon.png" alt="FullscreenCorners app icon" width="128"></p>

# FullscreenCorners

**Rounded top corners for full-screen apps on Macs with a notch.**

On a MacBook with a notch, a full-screen app sits under a black strip. Its two top corners are square, while the display's bottom corners are rounded. FullscreenCorners draws two tiny black corners at the top of the app. On OLED, black pixels are off, so the app reads as one rounded screen. On mini-LED they're near-black.

Free, MIT, one Swift file, no dependencies.

<p align="center"><img src="docs/demo.gif" alt="The top corner of a full-screen app turning from square to rounded" width="80%"></p>

## Before and after

| Before | After |
|---|---|
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/before-dark.png"><img src="docs/before.png" alt="Full-screen browser with square top corners"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/after-dark.png"><img src="docs/after.png" alt="Full-screen browser with rounded top corners"></picture> |

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/corner-zoom-dark.png"><img src="docs/corner-zoom.png" alt="Close-up of the top-left corner, before and after"></picture>

<sub>Images are rendered from the real geometry of an OLED MacBook Pro (54 pt notch strip, 12 pt corner radius). Real screenshots can't show the corners, because they're excluded from screen captures on purpose.</sub>

## Install

Needs macOS 14 or later and the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/agentik-os/fullscreen-corners.git
cd fullscreen-corners
./install.sh
```

That builds the app into `~/Applications/FullscreenCorners.app`, starts it now, and starts it again at every login, in the background (a LaunchAgent with `RunAtLoad` and `KeepAlive`, so it also restarts if it ever quits). There's nothing to click: it has no window, no Dock icon and no menu bar icon. It shows up with its icon in System Settings > General > Login Items.

## Tune it

```sh
./corners radius 14        # corner radius in points (0-60, default 12)
./corners curve circular   # or continuous (Apple's squircle curve, default)
./corners everywhere on    # also round normal desktops, not only full screen
./corners displays on      # beta: round all 4 corners of displays without a notch (external monitors)
./corners off              # pause / ./corners on to resume
./corners status
```

Changes apply within a second. Match the radius to your display's bottom corners by eye.

## How it works

- It reads every Space of every display. For **each** full-screen app Space (one app or Split View), it creates two borderless, click-through windows, one per top corner, and pins them to that Space. They sit just under the menu bar strip, at the window level right below the menu bar, so menus and popovers still draw on top.
- The corners exist on every full-screen Space at once, so they're already in place when you swipe to one. They don't depend on which app has focus or where you last clicked.
- The top edge is measured from the windows of the app that owns each Space, not from the frontmost app, so the corners stay aligned with the content when another app is focused.
- Each corner is a black wedge cut with Apple's continuous corner curve (the same shape as `CALayer.cornerCurve = .continuous`).
- The corners belong to their Space, so they slide with it when you swipe, and they hide during Mission Control and Launchpad.
- They're excluded from screenshots and screen recordings (`sharingType = .none`). Set `FSC_CAPTURE=1` to record a demo.
- It wakes up on Space, app, display and wake events, polls every 1.5 s while a full-screen Space is on screen and every 5 s otherwise, and stops while the displays sleep.

It uses private CoreGraphics calls, because there's no public API for Spaces: `CGSCopyManagedDisplaySpaces` to find full-screen Spaces, and `CGSCopySpacesForWindows`, `CGSAddWindowsToSpaces` and `CGSRemoveWindowsFromSpaces` to pin its own windows to them. If a future macOS removes them, the corners simply stop showing; nothing else is affected.

The app icon is drawn in code: `swift tools/make-icon.swift` rebuilds `Resources/AppIcon.icns` and `docs/icon.png`.

## Uninstall

```sh
./uninstall.sh
```

Removes the app, the LaunchAgent and the settings.

## License

MIT. See [LICENSE](LICENSE).

Made by [Agentik OS](https://agentik-os.com).
