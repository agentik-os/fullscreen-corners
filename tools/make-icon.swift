// Draws the FullscreenCorners app icon and writes Resources/AppIcon.icns.
// Run: swift tools/make-icon.swift   (needs iconutil, part of macOS)
import AppKit

func hex(_ v: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
            blue: CGFloat(v & 0xFF) / 255, alpha: a)
}

/// Continuous ("squircle") rounded rect, same construction as CALayer .continuous.
func squircle(_ r: CGRect, _ rad: CGFloat, top: Bool = true, bottom: Bool = true) -> CGPath {
    // One corner as segments from the vertical edge to the horizontal edge, in
    // units of rad, for a corner at the origin with the rect toward +a/+b.
    typealias Seg = (to: (CGFloat, CGFloat), c1: (CGFloat, CGFloat)?, c2: (CGFloat, CGFloat)?)
    let start: (CGFloat, CGFloat) = (0, 1.52866483)
    let segs: [Seg] = [
        ((0.06549600, 0.66993427), (0, 1.08849323), (0, 0.86840689)),
        ((0.07491100, 0.63149399), nil, nil),
        ((0.63149399, 0.07491100), (0.16905600, 0.37282392), (0.37282392, 0.16905600)),
        ((0.66993427, 0.06549600), nil, nil),
        ((1.52866483, 0), (0.86840689, 0), (1.08849323, 0)),
    ]
    let p = CGMutablePath()
    var first = true
    // Counter-clockwise in y-up space: bottom-left, bottom-right, top-right, top-left.
    // Each corner: (corner point, x direction into rect, y direction into rect, swap order).
    let corners: [(CGPoint, CGFloat, CGFloat, Bool, Bool)] = [
        (CGPoint(x: r.minX, y: r.minY), 1, 1, false, bottom),
        (CGPoint(x: r.maxX, y: r.minY), -1, 1, true, bottom),
        (CGPoint(x: r.maxX, y: r.maxY), -1, -1, false, top),
        (CGPoint(x: r.minX, y: r.maxY), 1, -1, true, top),
    ]
    for (c, sx, sy, reverse, round) in corners {
        func pt(_ v: (CGFloat, CGFloat)) -> CGPoint {
            // forward: from vertical edge (a=0) to horizontal edge (b=0).
            CGPoint(x: c.x + sx * v.0 * rad, y: c.y + sy * v.1 * rad)
        }
        guard round else {
            if first { p.move(to: c); first = false } else { p.addLine(to: c) }
            continue
        }
        var pts: [(CGPoint, CGPoint?, CGPoint?)] = []   // (point, c1 to reach it, c2)
        var prev = start
        var chain: [((CGFloat, CGFloat), (CGFloat, CGFloat)?, (CGFloat, CGFloat)?, (CGFloat, CGFloat))] = []
        for sg in segs { chain.append((prev, sg.c1, sg.c2, sg.to)); prev = sg.to }
        if reverse {
            // walk from the horizontal edge back to the vertical edge
            let s0 = pt(chain.last!.3)
            if first { p.move(to: s0); first = false } else { p.addLine(to: s0) }
            for (from, c1, c2, _) in chain.reversed() {
                if let c1, let c2 { p.addCurve(to: pt(from), control1: pt(c2), control2: pt(c1)) } else { p.addLine(to: pt(from)) }
            }
        } else {
            let s0 = pt(start)
            if first { p.move(to: s0); first = false } else { p.addLine(to: s0) }
            for (_, c1, c2, to) in chain {
                if let c1, let c2 { p.addCurve(to: pt(to), control1: pt(c1), control2: pt(c2)) } else { p.addLine(to: pt(to)) }
            }
        }
        _ = pts
    }
    p.closeSubpath()
    return p
}

func draw(size px: Int) -> Data {
    let s = CGFloat(px) / 1024
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: s, y: s)
    // macOS icon grid: 824 pt body centred in 1024, continuous radius ~185.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: hex(0x000000, 0.28))
    ctx.addPath(squircle(body, 120)); ctx.setFillColor(hex(0x0B0B0C)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(squircle(body, 120)); ctx.clip()
    let grad = CGGradient(colorsSpace: cs, colors: [hex(0x232326), hex(0x0B0B0C)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    ctx.restoreGState()
    // Hairline rim.
    ctx.addPath(squircle(body.insetBy(dx: 1, dy: 1), 119)); ctx.setStrokeColor(hex(0xFFFFFF, 0.10))
    ctx.setLineWidth(2); ctx.strokePath()

    // The app content: a warm-white screen with all four corners rounded.
    let screen = CGRect(x: 212, y: 262, width: 600, height: 452)
    let rad: CGFloat = 64
    ctx.addPath(squircle(screen, rad)); ctx.setFillColor(hex(0xF6F5F3)); ctx.fillPath()
    // Notch strip above the screen, with the camera housing.
    let notch = CGMutablePath()
    notch.addRoundedRect(in: CGRect(x: 432, y: 690, width: 160, height: 58), cornerWidth: 22, cornerHeight: 22)
    ctx.addPath(notch); ctx.setFillColor(hex(0x0B0B0C)); ctx.fillPath()
    ctx.setFillColor(hex(0x2A2A2E)); ctx.fillEllipse(in: CGRect(x: 503, y: 706, width: 18, height: 18))
    // A few content lines, quiet.
    ctx.setFillColor(hex(0x0B0B0C, 0.14))
    for (i, w) in [360, 290, 330].enumerated() {
        let r = CGRect(x: 272, y: 600 - CGFloat(i) * 56, width: CGFloat(w), height: 20)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: 10, cornerHeight: 10, transform: nil)); ctx.fillPath()
    }
    // The feature: the two TOP corners, traced in the single accent colour.
    ctx.setStrokeColor(hex(0x4F6BFF)); ctx.setLineWidth(18); ctx.setLineCap(.round)
    let k = 1.52866483 * rad
    for left in [true, false] {
        let p = CGMutablePath()
        let cx = left ? screen.minX : screen.maxX, cy = screen.maxY, sx: CGFloat = left ? 1 : -1
        func pt(_ a: CGFloat, _ b: CGFloat) -> CGPoint { CGPoint(x: cx + sx * a * rad, y: cy - b * rad) }
        p.move(to: pt(0, 1.52866483 + 0.9))
        p.addLine(to: pt(0, 1.52866483))
        p.addCurve(to: pt(0.06549600, 0.66993427), control1: pt(0, 1.08849323), control2: pt(0, 0.86840689))
        p.addLine(to: pt(0.07491100, 0.63149399))
        p.addCurve(to: pt(0.63149399, 0.07491100), control1: pt(0.16905600, 0.37282392), control2: pt(0.37282392, 0.16905600))
        p.addLine(to: pt(0.66993427, 0.06549600))
        p.addCurve(to: pt(1.52866483, 0), control1: pt(0.86840689, 0), control2: pt(1.08849323, 0))
        p.addLine(to: pt(1.52866483 + 0.9, 0))
        _ = k
        ctx.addPath(p); ctx.strokePath()
    }
    let img = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: img)
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let set = root.appendingPathComponent("build/AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try draw(size: base).write(to: set.appendingPathComponent("icon_\(base)x\(base).png"))
    try draw(size: base * 2).write(to: set.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try draw(size: 1024).write(to: root.appendingPathComponent("docs/icon.png"))
let t = Process()
t.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
t.arguments = ["-c", "icns", set.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
try t.run(); t.waitUntilExit()
print(t.terminationStatus == 0 ? "Resources/AppIcon.icns + docs/icon.png" : "iconutil failed")
