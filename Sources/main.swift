// FullscreenCorners — rounds the top-left and top-right corners of full-screen
// apps (just under the menu bar / notch strip) so they match the physical
// rounded bottom corners of the display. Black pixels = OLED pixels off.
// Invisible: no Dock icon, no menu bar icon, ignores the mouse, hidden from
// screenshots and screen recordings. Corners are created for every full-screen
// space at once and pinned to it, so they never depend on which app has focus.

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
private typealias SpacesForWindowsFn = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
private typealias WindowsSpacesFn = @convention(c) (Int32, CFArray, CFArray) -> Void

private struct CGS {
    let conn: Int32
    let copy: CopySpacesFn
    let spacesFor: SpacesForWindowsFn?
    let add: WindowsSpacesFn?
    let remove: WindowsSpacesFn?
}
private let cgs: CGS? = {
    guard let h = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW),
          let a = dlsym(h, "CGSMainConnectionID"), let b = dlsym(h, "CGSCopyManagedDisplaySpaces") else { return nil }
    return CGS(conn: unsafeBitCast(a, to: MainConnFn.self)(),
               copy: unsafeBitCast(b, to: CopySpacesFn.self),
               spacesFor: dlsym(h, "CGSCopySpacesForWindows").map { unsafeBitCast($0, to: SpacesForWindowsFn.self) },
               add: dlsym(h, "CGSAddWindowsToSpaces").map { unsafeBitCast($0, to: WindowsSpacesFn.self) },
               remove: dlsym(h, "CGSRemoveWindowsFromSpaces").map { unsafeBitCast($0, to: WindowsSpacesFn.self) })
}()

/// One space of one display. Type 4 = full-screen app space (single app or Split View).
struct SpaceInfo {
    let id: Int
    let display: String        // display UUID
    let fullscreen: Bool
    let current: Bool
    let pids: Set<pid_t>       // apps that own a full-screen space
}

/// Every space of every display, in Mission Control order.
func managedSpaces() -> [SpaceInfo] {
    guard let cgs, let arr = cgs.copy(cgs.conn)?.takeRetainedValue() as? [[String: Any]] else { return [] }
    var out: [SpaceInfo] = []
    for d in arr {
        guard let display = d["Display Identifier"] as? String else { continue }
        let cur = d["Current Space"] as? [String: Any]
        let curID = (cur?["ManagedSpaceID"] as? Int) ?? (cur?["id64"] as? Int)
        for sp in (d["Spaces"] as? [[String: Any]]) ?? [] {
            guard let id = (sp["ManagedSpaceID"] as? Int) ?? (sp["id64"] as? Int) else { continue }
            var pids = Set<pid_t>()
            if let p = sp["pid"] as? Int { pids.insert(pid_t(p)) }
            let tiles = ((sp["TileLayoutManager"] as? [String: Any])?["TileSpaces"] as? [[String: Any]]) ?? []
            for t in tiles { if let p = t["pid"] as? Int { pids.insert(pid_t(p)) } }
            out.append(SpaceInfo(id: id, display: display, fullscreen: (sp["type"] as? Int) == 4,
                                 current: id == curID, pids: pids))
        }
    }
    return out
}

/// Spaces a window of ours is attached to.
func spaces(ofWindow id: Int) -> [Int] {
    guard let cgs, let f = cgs.spacesFor else { return [] }
    return (f(cgs.conn, 0x7, [id] as CFArray)?.takeRetainedValue() as? [Int]) ?? []
}

/// Attach our own windows to exactly one space, whether or not it is the active one.
/// Returns false when the window server does not offer the call.
@discardableResult
func pin(windows ids: [Int], to space: Int) -> Bool {
    guard let cgs, let add = cgs.add, let remove = cgs.remove else { return false }
    for id in ids {
        let now = spaces(ofWindow: id)
        if now == [space] { continue }
        add(cgs.conn, [id] as CFArray, [space] as CFArray)
        let stale = now.filter { $0 != space }
        if !stale.isEmpty { remove(cgs.conn, [id] as CFArray, stale as CFArray) }
    }
    return true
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

/// One pair of corners pinned to one space. Pairs exist for every full-screen
/// space at once, so the corners are already in place when that space appears,
/// whichever app has the focus.
final class SpaceCorners {
    let left = CornerWindow(side: .left)
    let right = CornerWindow(side: .right)
    let spaceID: Int
    var displayID: CGDirectDisplayID
    var hidden = false
    private var ordered = false
    init(spaceID: Int, displayID: CGDirectDisplayID) { self.spaceID = spaceID; self.displayID = displayID }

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

    /// Order the windows in (invisible) and attach them to this pair's space.
    /// Checked on every refresh: a window that drifted to another space is moved back.
    func attach() {
        if !ordered {
            for w in [left, right] { w.alphaValue = 0; w.orderFrontRegardless() }
            ordered = true
        }
        pin(windows: [left.windowNumber, right.windowNumber], to: spaceID)
        let a: CGFloat = hidden ? 0 : 1
        for w in [left, right] where w.alphaValue != a { w.alphaValue = a }
    }
    func setHidden(_ h: Bool) {
        guard h != hidden else { return }
        hidden = h
        let a: CGFloat = h ? 0 : 1
        for w in [left, right] { w.alphaValue = a }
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
    var lastTop: [CGDirectDisplayID: CGFloat] = [:]   // last measured content top per display
    var timer: Timer?
    var pollInterval: TimeInterval = 0
    var asleep = false

    func applicationDidFinishLaunching(_ n: Notification) {
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            ws.addObserver(self, selector: #selector(refreshSoon), name: name, object: nil)
        }
        ws.addObserver(self, selector: #selector(didSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshSoon),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(refreshSoon),
                                               name: NSNotification.Name("\(domain).reload"), object: nil)
        refresh()
    }

    @objc func didSleep() { asleep = true; setPolling(0) }

    @objc func refreshSoon() {
        asleep = false
        refresh()
        // Spaces finish their slide animation ~0.3 s after the notification.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.refresh() }
    }

    /// Fast polling while a full-screen space is on screen (menu bar reveal, Dock
    /// overlays), slow polling otherwise (new full-screen spaces, settings edits).
    func setPolling(_ interval: TimeInterval) {
        guard interval != pollInterval else { return }
        timer?.invalidate(); timer = nil
        pollInterval = interval
        guard interval > 0 else { return }
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.refresh() }
        t.tolerance = interval / 3
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Menu bar height of a display (the black strip of a full-screen space on a notched Mac).
    func menuBarHeight(_ screen: NSScreen) -> CGFloat {
        let gap = screen.frame.maxY - screen.visibleFrame.maxY
        return max(gap > 0 && gap < 100 ? gap : 0, screen.safeAreaInsets.top)
    }

    /// Top of the content area of a space: where its app windows start, below
    /// the menu bar / notch strip. Measured from the apps that own the space,
    /// not from the frontmost app, so the result does not depend on focus.
    func contentTop(for screen: NSScreen, space: SpaceInfo, windows: [[String: Any]]) -> CGFloat {
        let primaryH = NSScreen.screens.first?.frame.height ?? screen.frame.height
        // CG window coordinates are top-left based on the primary display. Windows of
        // inactive spaces keep their y but are shifted sideways, so x is not checked.
        let sTop = primaryH - screen.frame.maxY
        let pids = space.fullscreen ? space.pids
                                    : Set([NSWorkspace.shared.frontmostApplication?.processIdentifier].compactMap { $0 })
        var top: CGFloat?
        for w in windows {
            guard let pid = w[kCGWindowOwnerPID as String] as? Int32, pids.contains(pid),
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            let y = (b["Y"] ?? 0) - sTop, wd = b["Width"] ?? 0, h = b["Height"] ?? 0
            // A full-screen (or Split View) window: tall, wide, starting in the top strip.
            guard h >= screen.frame.height * 0.6, wd >= screen.frame.width * 0.25, y >= 0, y < 120 else { continue }
            top = min(top ?? .greatestFiniteMagnitude, y)
        }
        if space.fullscreen {
            if let top { lastTop[screen.displayID] = top; return top }
            return lastTop[screen.displayID] ?? menuBarHeight(screen)
        }
        // Normal desktop ("everywhere" mode): below the menu bar.
        return menuBarHeight(screen)
    }

    /// Mission Control / Launchpad fallback: a Dock window covering THIS screen.
    func dockOverlayVisible(on screen: NSScreen, windows: [[String: Any]]) -> Bool {
        let primaryH = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let sTop = primaryH - screen.frame.maxY
        return windows.contains { w in
            guard (w[kCGWindowOwnerName as String] as? String) == "Dock",
                  (w[kCGWindowIsOnscreen as String] as? Bool) == true,
                  let layer = w[kCGWindowLayer as String] as? Int, layer > 0, layer != 20,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { return false }
            return abs((b["X"] ?? -1) - screen.frame.minX) < 1 && abs((b["Y"] ?? -1) - sTop) < 1
                && (b["Width"] ?? 0) >= screen.frame.width - 1 && (b["Height"] ?? 0) >= screen.frame.height - 1
        }
    }

    func refresh() {
        let s = Settings.load()
        let screens = NSScreen.screens
        guard s.enabled else {
            pairs.values.forEach { $0.close() }; pairs.removeAll()
            displayCorners.values.forEach { $0.close() }; displayCorners.removeAll()
            setPolling(asleep ? 0 : 5); return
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

        // Which spaces get corners: every full-screen space of every notched display,
        // plus normal desktops in "everywhere" mode. All of them, not only the visible ones.
        let byUUID = Dictionary(screens.compactMap { sc in sc.uuidString.map { ($0, sc) } }, uniquingKeysWith: { a, _ in a })
        var wanted: [(SpaceInfo, NSScreen)] = []
        for sp in managedSpaces() {
            guard let screen = byUUID[sp.display], !flatIDs.contains(screen.displayID),
                  sp.fullscreen || !s.onlyFullscreen else { continue }
            wanted.append((sp, screen))
        }
        let wantedIDs = Set(wanted.map(\.0.id))
        for (id, p) in pairs where !wantedIDs.contains(id) { p.close(); pairs[id] = nil }
        guard !wanted.isEmpty else { setPolling(asleep ? 0 : 5); return }

        let windows = (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
                       as? [[String: Any]]) ?? []
        var fullscreenOnScreen = false
        for (sp, screen) in wanted {
            let p = pairs[sp.id] ?? SpaceCorners(spaceID: sp.id, displayID: screen.displayID)
            pairs[sp.id] = p
            p.displayID = screen.displayID
            p.layout(on: screen, top: contentTop(for: screen, space: sp, windows: windows), settings: s)
            if sp.current { p.setHidden(dockOverlayVisible(on: screen, windows: windows)) }
            p.attach()
            if sp.current { fullscreenOnScreen = true }
        }
        setPolling(asleep ? 0 : (fullscreenOnScreen ? 1.5 : 5))
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)   // no Dock icon, no menu bar, never activates
let controller = Controller()
app.delegate = controller
app.run()
