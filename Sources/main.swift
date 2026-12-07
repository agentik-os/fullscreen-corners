// FullscreenCorners — rounds the top-left and top-right corners of full-screen
// apps (just under the menu bar / notch strip) so they match the physical
// rounded bottom corners of the display. Black pixels = OLED pixels off.
// Invisible: no Dock icon, no menu bar icon, ignores the mouse, hidden from
// screenshots and screen recordings.

import AppKit

let domain = "com.agentik.fullscreen-corners"

struct Settings: Equatable {
    var radius: CGFloat = 12          // corner radius in points
    var continuous = true             // Apple "squircle" curve vs circular arc
    var onlyFullscreen = true         // false = also on normal desktops
    var enabled = true
    var displays = false              // round all 4 corners of displays without a notch

    static func load() -> Settings {
        let d = UserDefaults.standard   // bundle id == domain
        var s = Settings()
        if let r = d.object(forKey: "radius") as? NSNumber { s.radius = CGFloat(max(0, min(60, r.doubleValue))) }
        if let c = d.string(forKey: "curve") { s.continuous = c != "circular" }
        if let f = d.object(forKey: "onlyFullscreen") as? Bool { s.onlyFullscreen = f }
        if let e = d.object(forKey: "enabled") as? Bool { s.enabled = e }
        if let x = d.object(forKey: "displays") as? Bool { s.displays = x }
        return s
    }
}

// MARK: - Private CoreGraphics Services (space type per display)

private typealias MainConnFn = @convention(c) () -> Int32
private typealias CopySpacesFn = @convention(c) (Int32) -> Unmanaged<CFArray>?
private let cgs: (conn: Int32, copy: CopySpacesFn)? = {
    guard let h = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW),
          let a = dlsym(h, "CGSMainConnectionID"), let b = dlsym(h, "CGSCopyManagedDisplaySpaces") else { return nil }
    return (unsafeBitCast(a, to: MainConnFn.self)(), unsafeBitCast(b, to: CopySpacesFn.self))
}()

struct CurrentSpace { let id: Int; let fullscreen: Bool }

/// Current space of every display, keyed by display UUID. Type 4 = full-screen app space.
func currentSpaces() -> [String: CurrentSpace] {
    guard let cgs, let arr = cgs.copy(cgs.conn)?.takeRetainedValue() as? [[String: Any]] else { return [:] }
    var out: [String: CurrentSpace] = [:]
    for d in arr {
        guard let id = d["Display Identifier"] as? String, let cur = d["Current Space"] as? [String: Any],
              let sid = (cur["ManagedSpaceID"] as? Int) ?? (cur["id64"] as? Int) else { continue }
        out[id] = CurrentSpace(id: sid, fullscreen: (cur["type"] as? Int) == 4)
    }
    return out
}

/// Every space ID that still exists (to drop corners of closed full-screen spaces).
func allSpaceIDs() -> Set<Int> {
    guard let cgs, let arr = cgs.copy(cgs.conn)?.takeRetainedValue() as? [[String: Any]] else { return [] }
    var out = Set<Int>()
    for d in arr { for sp in (d["Spaces"] as? [[String: Any]]) ?? [] {
        if let i = (sp["ManagedSpaceID"] as? Int) ?? (sp["id64"] as? Int) { out.insert(i) } } }
    return out
}

extension NSScreen {
    var displayID: CGDirectDisplayID { (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) ?? 0 }
    var uuidString: String? {
        guard let u = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, u) as String
    }
}

// MARK: - Corner drawing

/// Extent of a corner along each edge: continuous curves start 1.528665 r
/// from the corner (same construction as UIKit / CALayer .continuous).
func cornerExtent(radius r: CGFloat, continuous: Bool) -> CGFloat { continuous ? ceil(1.52866483 * r) : ceil(r) }

final class CornerView: NSView {
    enum Side { case left, right, bottomLeft, bottomRight }
    let side: Side
    var radius: CGFloat = 12 { didSet { needsDisplay = true } }
    var continuous = true { didSet { needsDisplay = true } }

    init(side: Side) { self.side = side; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }   // y = 0 is the top edge

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        let r = radius
        guard r > 0 else { return }
        // Path of the black wedge for a TOP-RIGHT corner whose corner point is
        // (w, 0); mirrored horizontally for the left side.
        let w = bounds.width
        let path = CGMutablePath()
        if continuous {
            let k = 1.52866483 * r
            path.move(to: CGPoint(x: w - k, y: 0))
            path.addCurve(to: CGPoint(x: w - 0.66993427 * r, y: 0.06549600 * r),
                          control1: CGPoint(x: w - 1.08849323 * r, y: 0),
                          control2: CGPoint(x: w - 0.86840689 * r, y: 0))
            path.addLine(to: CGPoint(x: w - 0.63149399 * r, y: 0.07491100 * r))
            path.addCurve(to: CGPoint(x: w - 0.07491100 * r, y: 0.63149399 * r),
                          control1: CGPoint(x: w - 0.37282392 * r, y: 0.16905600 * r),
                          control2: CGPoint(x: w - 0.16905600 * r, y: 0.37282392 * r))
            path.addLine(to: CGPoint(x: w - 0.06549600 * r, y: 0.66993427 * r))
            path.addCurve(to: CGPoint(x: w, y: k),
                          control1: CGPoint(x: w, y: 0.86840689 * r),
                          control2: CGPoint(x: w, y: 1.08849323 * r))
        } else {
            path.move(to: CGPoint(x: w - r, y: 0))
            path.addArc(tangent1End: CGPoint(x: w, y: 0), tangent2End: CGPoint(x: w, y: r), radius: r)
            path.addLine(to: CGPoint(x: w, y: r))
        }
        path.addLine(to: CGPoint(x: w, y: 0))
        path.closeSubpath()
        // Note: the wedge is the region between the curve and the corner point.
        // For the arc case addArc draws the curve; the wedge closes via (w, 0).
        if side == .left || side == .bottomLeft {
            ctx.translateBy(x: w, y: 0)
            ctx.scaleBy(x: -1, y: 1)
        }
        if side == .bottomLeft || side == .bottomRight {
            ctx.translateBy(x: 0, y: bounds.height)
            ctx.scaleBy(x: 1, y: -1)
        }
        ctx.addPath(path)
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fillPath()
    }
}

// MARK: - Overlay windows

final class CornerWindow: NSPanel {
    let corner: CornerView
    init(side: CornerView.Side) {
        corner = CornerView(side: side)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        // Out of screenshots / recordings, unless FSC_CAPTURE=1 (demos, tests).
        sharingType = ProcessInfo.processInfo.environment["FSC_CAPTURE"] == "1" ? .readOnly : .none
        // Just below the menu bar (24): above every app window, below menus and popovers.
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) - 1)
        // Not .canJoinAllSpaces: each pair lives on ONE space, so it slides with that
        // space during swipes. .transient = hidden by Mission Control / Exposé.
        collectionBehavior = [.fullScreenAuxiliary, .transient, .ignoresCycle, .fullScreenDisallowsTiling]
        contentView = corner
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // AppKit pushes windows out from under the menu bar; corners must sit exactly where we put them.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// One pair of corners bound to one space (created while that space is active).
final class SpaceCorners {
    let left = CornerWindow(side: .left)
    let right = CornerWindow(side: .right)
    let displayID: CGDirectDisplayID
    var hidden = false
    init(displayID: CGDirectDisplayID) { self.displayID = displayID }

    func layout(on screen: NSScreen, top: CGFloat, settings s: Settings) {
        let e = cornerExtent(radius: s.radius, continuous: s.continuous)
        let f = screen.frame
        let y = f.maxY - top - e        // AppKit y is bottom-up
        for (w, x) in [(left, f.minX), (right, f.maxX - e)] {
            if w.corner.radius != s.radius { w.corner.radius = s.radius }
            if w.corner.continuous != s.continuous { w.corner.continuous = s.continuous }
            let frame = NSRect(x: x, y: y, width: e, height: e)
            if w.frame != frame { w.setFrame(frame, display: true) }
        }
    }
    /// Only ever called while this pair's space is the active one, so ordering
    /// in attaches the windows to that space.
    func orderIn() { left.orderFrontRegardless(); right.orderFrontRegardless(); hidden = false }
    func setHidden(_ h: Bool) {
        guard h != hidden else { return }
        hidden = h
        if h { left.orderOut(nil); right.orderOut(nil) } else { orderIn() }
    }
    func close() { left.orderOut(nil); right.orderOut(nil); left.close(); right.close() }
}

/// Four corners at the physical edges of a display without a notch (external
/// monitors, older Macs): on every space, above the menu bar.
final class DisplayCorners {
    let windows: [CornerWindow] = [.left, .right, .bottomLeft, .bottomRight].map { CornerWindow(side: $0) }
    init() {
        for w in windows {
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
        }
    }
    func show(on screen: NSScreen, settings s: Settings) {
        let e = cornerExtent(radius: s.radius, continuous: s.continuous)
        let f = screen.frame
        for w in windows {
            let x = (w.corner.side == .left || w.corner.side == .bottomLeft) ? f.minX : f.maxX - e
            let y = (w.corner.side == .left || w.corner.side == .right) ? f.maxY - e : f.minY
            if w.corner.radius != s.radius { w.corner.radius = s.radius }
            if w.corner.continuous != s.continuous { w.corner.continuous = s.continuous }
            let frame = NSRect(x: x, y: y, width: e, height: e)
            if w.frame != frame { w.setFrame(frame, display: true) }
            if !w.isVisible { w.orderFrontRegardless() }
        }
    }
    func close() { windows.forEach { $0.orderOut(nil); $0.close() } }
}

// MARK: - Controller

final class Controller: NSObject, NSApplicationDelegate {
    var pairs: [Int: SpaceCorners] = [:]       // keyed by space ID
    var displayCorners: [CGDirectDisplayID: DisplayCorners] = [:]
    var timer: Timer?
    var asleep = false

    func applicationDidFinishLaunching(_ n: Notification) {
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            ws.addObserver(self, selector: #selector(refreshSoon), name: name, object: nil)
        }
        ws.addObserver(self, selector: #selector(didSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshSoon),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(refreshSoon),
                                               name: NSNotification.Name("\(domain).reload"), object: nil)
        refresh()
    }

    @objc func didSleep() { asleep = true; setPolling(false) }

    @objc func refreshSoon() {
        asleep = false
        refresh()
        // Spaces finish their slide animation ~0.3 s after the notification.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.refresh() }
    }

    /// Polling only while corners are on screen (menu bar auto-hide, Dock overlays, settings edits).
    func setPolling(_ on: Bool) {
        if on, timer == nil {
            let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in self?.refresh() }
            t.tolerance = 0.5
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !on {
            timer?.invalidate(); timer = nil
        }
    }

    /// Top of the content area: below the menu bar / notch strip.
    func contentTop(for screen: NSScreen, windows: [[String: Any]]) -> CGFloat {
        let primaryH = NSScreen.screens.first?.frame.height ?? screen.frame.height
        // CG window coordinates are top-left based on the primary display.
        let sx = screen.frame.minX, sTop = primaryH - screen.frame.maxY, sw = screen.frame.width
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var menuBar: CGFloat = 0
        var appTop: CGFloat?
        for w in windows {
            guard let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let layer = w[kCGWindowLayer as String] as? Int else { continue }
            let x = b["X"] ?? 0, y = b["Y"] ?? 0, wd = b["Width"] ?? 0, h = b["Height"] ?? 0
            guard abs(x - sx) < 1, abs(wd - sw) < 1 else { continue }
            let owner = w[kCGWindowOwnerName as String] as? String
            if layer == Int(CGWindowLevelForKey(.mainMenuWindow)), owner == "Window Server", abs(y - sTop) < 1, h < 80 {
                menuBar = max(menuBar, h)
            }
            if layer == 0, let pid = w[kCGWindowOwnerPID as String] as? Int32, pid == frontPID, y - sTop >= 0, y - sTop < 100 {
                appTop = min(appTop ?? .greatestFiniteMagnitude, y - sTop)
            }
        }
        if let appTop { return appTop }
        return max(menuBar, screen.safeAreaInsets.top)
    }

    /// Mission Control / Launchpad fallback: a Dock window covering THIS screen.
    func dockOverlayVisible(on screen: NSScreen, windows: [[String: Any]]) -> Bool {
        let primaryH = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let sTop = primaryH - screen.frame.maxY
        return windows.contains { w in
            guard (w[kCGWindowOwnerName as String] as? String) == "Dock",
                  let layer = w[kCGWindowLayer as String] as? Int, layer > 0, layer != 20,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { return false }
            return abs((b["X"] ?? -1) - screen.frame.minX) < 1 && abs((b["Y"] ?? -1) - sTop) < 1
                && (b["Width"] ?? 0) >= screen.frame.width - 1 && (b["Height"] ?? 0) >= screen.frame.height - 1
        }
    }

    func refresh() {
        let s = Settings.load()
        let screens = NSScreen.screens
        let current = currentSpaces()

        // Drop pairs whose space was closed, or whose display is gone.
        let existing = allSpaceIDs()
        let liveDisplays = Set(screens.map(\.displayID))
        for (id, p) in pairs where (!existing.isEmpty && !existing.contains(id)) || !liveDisplays.contains(p.displayID) {
            p.close(); pairs[id] = nil
        }
        guard s.enabled else {
            pairs.values.forEach { $0.close() }; pairs.removeAll()
            displayCorners.values.forEach { $0.close() }; displayCorners.removeAll()
            setPolling(false); return
        }
        // Displays without a notch: optional rounded corners on all four edges.
        let flat = s.displays ? screens.filter { $0.safeAreaInsets.top == 0 } : []
        let flatIDs = Set(flat.map(\.displayID))
        for (id, d) in displayCorners where !flatIDs.contains(id) { d.close(); displayCorners[id] = nil }
        for screen in flat {
            let d = displayCorners[screen.displayID] ?? DisplayCorners()
            displayCorners[screen.displayID] = d
            d.show(on: screen, settings: s)
        }
        // Settings changes (radius, everywhere off) apply to pairs on other spaces too.
        let activeIDs = Set(current.values.map(\.id))
        for (id, p) in pairs where !activeIDs.contains(id) {
            if s.onlyFullscreen, current.values.first(where: { $0.id == id }) == nil,
               let screen = screens.first(where: { $0.displayID == p.displayID }) {
                p.layout(on: screen, top: max(screen.safeAreaInsets.top, 24), settings: s)
            }
        }

        var anyShown = false
        var windows: [[String: Any]]?
        for screen in screens {
            guard let uuid = screen.uuidString, let sp = current[uuid] else { continue }
            let wanted = (sp.fullscreen || !s.onlyFullscreen) && !flatIDs.contains(screen.displayID)
            if !wanted { if let p = pairs[sp.id] { p.close(); pairs[sp.id] = nil }; continue }
            if windows == nil {
                windows = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                           as? [[String: Any]]) ?? []
            }
            let isNew = pairs[sp.id] == nil
            let p = pairs[sp.id] ?? SpaceCorners(displayID: screen.displayID)
            pairs[sp.id] = p
            p.layout(on: screen, top: contentTop(for: screen, windows: windows!), settings: s)
            if isNew { p.orderIn() }
            p.setHidden(dockOverlayVisible(on: screen, windows: windows!))
            anyShown = true
        }
        setPolling(anyShown && !asleep)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)   // no Dock icon, no menu bar, never activates
let controller = Controller()
app.delegate = controller
app.run()
