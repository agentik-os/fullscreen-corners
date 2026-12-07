<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/hero-dark.png">
    <img src="docs/hero-light.png" alt="FullscreenCorners: rounded top corners for full-screen apps" width="100%">
  </picture>
</p>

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

That builds the app into `~/Applications/FullscreenCorners.app` and starts it at login. There's nothing to click: it has no window, no Dock icon and no menu bar icon.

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

- It watches which Space is active on each display. When it's a full-screen app Space, it places two borderless, click-through windows (one per top corner) just under the menu bar, at the window level right below the menu bar, so menus and popovers still draw on top.
- Each corner is a black wedge cut with Apple's continuous corner curve (the same shape as `CALayer.cornerCurve = .continuous`).
- The corners belong to that Space, so they slide with it when you swipe between Spaces, and Mission Control hides them.
- They're excluded from screenshots and screen recordings (`sharingType = .none`). Set `FSC_CAPTURE=1` to record a demo.
- It wakes up on Space, app, display and wake events, and only polls (every 1.5 s) while corners are shown. Measured idle cost: about 0.1% CPU.

It uses one private CoreGraphics call, `CGSCopyManagedDisplaySpaces`, to tell full-screen Spaces apart. There's no public API for that. If a future macOS removes it, the corners simply stop showing; nothing else is affected.

## Uninstall

```sh
./uninstall.sh
```

Removes the app, the LaunchAgent and the settings.

## License

MIT. See [LICENSE](LICENSE).

Made by [Agentik OS](https://agentik-os.com).
