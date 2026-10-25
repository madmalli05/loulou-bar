import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// The battery monitor, rendered offscreen: every rhythm, the OFF GRID flash, the real globe bar around it,
// an animated tour, CODE BLUE and its revive, and the typing heartbeat. Draws through a bottom-up AND a
// top-down host and compares the pixels. Its clock: 60 fps only while the globe bar is on screen (the
// simulations below step it in 60 fps frames), and what a frame costs in a 2x bitmap and through a
// layer-backed window. FRAMES=<dir> also writes every tour frame as a PNG (GIF palettes shift with the
// content, so before/after proofs compare these instead). Then the COMPACT tile (100 pt, the crowded globe bar's):
// the narrower trace's columns, more than a beat on screen, every readout whole inside the tile, nothing drawn
// outside it, both hosts, stills, and the compact globe bar in her 346 pt room.

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}
/// One frame drawn the bar's way: the view in a layer-backed window, drawn by Core Animation (AppKit records the
/// drawing and plays it into the layer), as tools/preview/drawcost.swift measures the games.
func layerBackedCost(_ v: NSView, width: CGFloat, frames: Int = 120, prepare: (Int) -> Void) -> (median: Double, worst: Double, backing: CGFloat) {
    let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: width, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
    let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 30))
    root.wantsLayer = true
    win.contentView = root
    v.frame = root.bounds
    root.addSubview(v)
    win.orderFrontRegardless()
    v.needsDisplay = true; v.displayIfNeeded(); CATransaction.flush()
    var times: [Double] = []
    for i in 0..<frames {
        prepare(i)
        v.needsDisplay = true
        let t0 = CACurrentMediaTime()
        v.displayIfNeeded()
        CATransaction.flush()
        times.append((CACurrentMediaTime() - t0) * 1000)
    }
    let backing = win.backingScaleFactor
    win.orderOut(nil); v.removeFromSuperview()
    times.sort()
    return (times[times.count / 2], times.last!, backing)
}
/// Percent of one core for a frame of `ms` at 60 fps.
func core60(_ ms: Double) -> Double { ms * 60 / 10 }
/// One frame of the monitor's clock.
let frameDt = 1.0 / 60

func newSheet(_ w: Int, _ h: Int) -> (NSBitmapImageRep, NSGraphicsContext) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return (r, NSGraphicsContext(bitmapImageRep: r)!)
}
func label(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 13) {
    (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: NSColor(white: 0.85, alpha: 1)])
}
func drawTopDown(_ g: NSGraphicsContext, origin: CGPoint, scale s: CGFloat, height h: CGFloat, flipped: Bool = true, _ body: () -> Void) {
    let cg = g.cgContext
    cg.saveGState()
    if flipped { cg.translateBy(x: origin.x, y: origin.y + h * s); cg.scaleBy(x: s, y: -s) }
    else       { cg.translateBy(x: origin.x, y: origin.y);         cg.scaleBy(x: s, y: s) }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: flipped)
    body()
    NSGraphicsContext.restoreGraphicsState()
    cg.restoreGState()
}

let outPath = CommandLine.arguments[1]
let W = PowerMonitorView.preferredWidth, H: CGFloat = 30

// ---- 0. the footprint this replaces
let oldFont = NSFont.systemFont(ofSize: 15, weight: .medium)
var widest: CGFloat = 0
for s in ["🔋 62% · 3h12m", "🔋 100% · 10h30m", "🪫 12% · 0h45m", "⚡️ 100%", "🔌 100%", "🔋 8%"] {
    let w = (s as NSString).size(withAttributes: [.font: oldFont]).width
    widest = max(widest, w)
    print(String(format: "  old text %-20@ %5.1f pt", s as NSString, w))
}
let typical = ("🔋 62% · 3h12m" as NSString).size(withAttributes: [.font: oldFont]).width
print(String(format: "new tile width %.0f pt vs old text: typical %.0f pt, widest %.0f pt -> %@", W, typical, widest,
             W <= widest + 1 ? "NO WIDER THAN THE WIDEST TEXT IT REPLACES (the bar already coped with that)" : "WIDER THAN ANYTHING THE BAR HAS HELD: CHECK IT"))
check("no wider than the widest text it replaces", W <= widest + 1, String(format: "(%.0f pt vs %.0f pt)", W, widest))

// ---- the view and its clock
print("the view and its clock:")
do {
    check("PowerMonitorView() is wired like every view on the bar", tapViewWiringProblem(PowerMonitorView()) == nil, tapViewWiringProblem(PowerMonitorView()) ?? "")
    let v = PowerMonitorView()
    check("paused (the globe bar is not on screen): no timer", v.frameInterval == nil)
    v.paused = false
    check("on screen: a 60 fps timer", v.frameInterval.map { abs($0 - 1.0 / 60) < 1e-9 } ?? false,
          v.frameInterval.map { String(format: "(every %.2f ms)", $0 * 1000) } ?? "(none)")
    let before = v.timerFires, t0 = v.time
    RunLoop.main.run(until: Date().addingTimeInterval(1.0))
    let fired = v.timerFires - before
    check("a real second on the main run loop: ~60 frames, the sweep 1 s along (by the clock, not the frame count)",
          (50...61).contains(fired) && abs(v.time - t0 - 1) < 0.1, String(format: "(%d frames, monitor clock +%.2f s)", fired, v.time - t0))
    v.paused = true
    let after = v.timerFires
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    check("paused again: the timer is gone and stays quiet", v.frameInterval == nil && v.timerFires == after)
    // the same seconds in 30 fps or 60 fps frames: the same picture (the trace is written by time, not per frame)
    func swept(_ fps: Double) -> PowerMonitorView {
        let m = PowerMonitorView(); m.frame = NSRect(x: 0, y: 0, width: W, height: H)
        m.power = PowerState(percent: 82, onAC: false, charging: false, minutesRemaining: 252)
        for _ in 0..<Int(3.0 * fps) { m.step(1 / fps) }
        return m
    }
    let a = swept(30), b = swept(60)
    func px(_ m: PowerMonitorView) -> NSBitmapImageRep {
        let (r, g) = newSheet(Int(W * 2), Int(H * 2))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        drawTopDown(g, origin: .zero, scale: 2, height: H) { NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill(); m.draw(m.bounds) }
        NSGraphicsContext.restoreGraphicsState()
        return r
    }
    let pa = px(a), pb = px(b)
    var diff = 0.0
    for k in 0..<(pa.bytesPerRow * pa.pixelsHigh) { diff += abs(Double(pa.bitmapData![k]) - Double(pb.bitmapData![k])) }
    diff /= Double(pa.bytesPerRow * pa.pixelsHigh)
    check("3 s in 30 fps or 60 fps frames: the same moment, the same trace (nothing speeds up)", abs(a.time - b.time) < 1e-6 && diff < 0.5,
          String(format: "(clock %.3f s vs %.3f s, mean pixel difference %.4f / 255)", a.time, b.time, diff))
}

// ---- helpers
func monitor(_ st: PowerState, warm: Double = 4.0) -> PowerMonitorView {
    let v = PowerMonitorView()
    v.frame = NSRect(x: 0, y: 0, width: W, height: H)
    v.power = st
    var t = 0.0
    while t < warm { v.step(frameDt); t += frameDt }
    return v
}
func ps(_ pct: Int, ac: Bool = false, charging: Bool = false, mins: Int? = nil) -> PowerState {
    PowerState(percent: pct, onAC: ac, charging: charging, minutesRemaining: mins)
}

// ---- 1. every rhythm, big, on the bar's black
struct Row { let name: String; let make: () -> PowerMonitorView }
let rows: [Row] = [
    Row(name: "on mains, full (calm sinus, 62 bpm)", make: { monitor(ps(100, ac: true)) }),
    Row(name: "charging, 45% (paced: blue spike before each beat)", make: { monitor(ps(45, ac: true, charging: true)) }),
    Row(name: "battery 82% (sinus, 71 bpm)", make: { monitor(ps(82, mins: 252)) }),
    Row(name: "battery 48% (sinus, 88 bpm)", make: { monitor(ps(48, mins: 141)) }),
    Row(name: "battery 27% (tachycardia, amber, 104 bpm)", make: { monitor(ps(27, mins: 62)) }),
    Row(name: "battery 12% (fast and wide, ST up, red, 128 bpm)", make: { monitor(ps(12, mins: 24)) }),
    Row(name: "battery 4%: CODE BLUE (the fibrillation has died away to a flat line)", make: { monitor(ps(4, mins: 8)) }),
    Row(name: "MAINS LOST, flash on (0.1 s)", make: { let v = monitor(ps(100, mins: 300)); v.offGrid(); v.step(0.1); return v }),
    Row(name: "MAINS LOST, flash off (0.3 s): trace has gone flat", make: { let v = monitor(ps(100, mins: 300)); v.offGrid(); v.step(0.3); return v }),
    Row(name: "after the alarm (5 s): back to a sinus rhythm", make: { let v = monitor(ps(100, mins: 300)); v.offGrid(); v.step(Double(PowerMonitorView.alarmLength) + 0.5); return v }),
]
var worstDiff = 0.0
do {
    let big: CGFloat = 8, labelW: CGFloat = 0
    let rowH = H * big + 30
    let (rep, g) = newSheet(Int(W * big + 40), Int(rowH * CGFloat(rows.count) + 16))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.04, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    for (i, r) in rows.enumerated() {
        let v = r.make()
        let y0 = CGFloat(rep.pixelsHigh) - 8 - CGFloat(i + 1) * rowH + 8
        label(r.name, 20 + labelW, y0 + H * big + 6)
        drawTopDown(g, origin: CGPoint(x: 20, y: y0), scale: big, height: H) {
            NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
            v.draw(v.bounds)
        }
        // orientation guard: bottom-up and top-down hosts must agree
        func pixels(_ flipped: Bool) -> NSBitmapImageRep {
            let (b, bg) = newSheet(Int(W * 3), Int(H * 3))
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
            drawTopDown(bg, origin: .zero, scale: 3, height: H, flipped: flipped) {
                NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
                v.draw(v.bounds)
            }
            NSGraphicsContext.restoreGraphicsState()
            return b
        }
        let a = pixels(false), b = pixels(true)
        let n = a.bytesPerRow * a.pixelsHigh
        var t = 0.0
        for k in 0..<n { t += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
        worstDiff = max(worstDiff, t / Double(n))
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
}
print(String(format: "orientation check, %d states: worst mean pixel difference %.4f / 255 -> %@", rows.count, worstDiff,
             worstDiff < 1.0 ? "SAME PICTURE ON BOTH HOSTS" : "HOSTS DISAGREE"))
check("every rhythm: the same picture on both hosts", worstDiff < 1.0, String(format: "(%.4f / 255)", worstDiff))

// ---- 2. the real globe bar around it: before (text) and after (monitor)
func globeBar(_ g: NSGraphicsContext, origin: CGPoint, scale: CGFloat, power: PowerState, newLook: Bool, name: String) {
    let barW: CGFloat = 640
    label(name, origin.x, origin.y + H * scale + 4, size: 12)
    drawTopDown(g, origin: origin, scale: scale, height: H) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: barW, height: H).fill()
        var x: CGFloat = 0
        // mode button
        NSColor.white.withAlphaComponent(0.14).setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: 0, width: 38, height: H), xRadius: 6, yRadius: 6).fill()
        ("🌍" as NSString).draw(at: NSPoint(x: x + 8, y: 4), withAttributes: [.font: NSFont.systemFont(ofSize: 18)])
        x += 38 + 8
        // greeting text
        let gf = NSFont.systemFont(ofSize: 18, weight: .semibold)
        let gt = Greeting.text(hour: 9) as NSString
        gt.draw(at: NSPoint(x: x, y: (H - gf.boundingRectForFont.height) / 2), withAttributes: [.font: gf, .foregroundColor: Palette.text])
        x += gt.size(withAttributes: [.font: gf]).width + 8
        // power
        if newLook {
            let v = monitor(power, warm: 4)
            v.frame = NSRect(x: x, y: 0, width: W, height: H)
            drawTopDown(g, origin: .zero, scale: 1, height: H) {}
            let cg = NSGraphicsContext.current!.cgContext
            cg.saveGState(); cg.translateBy(x: x, y: 0)
            v.draw(NSRect(x: 0, y: 0, width: W, height: H))
            cg.restoreGState()
            x += W + 8
        } else {
            let f = NSFont.systemFont(ofSize: 15, weight: .medium)
            let t = power.display as NSString
            t.draw(at: NSPoint(x: x, y: (H - f.boundingRectForFont.height) / 2), withAttributes: [.font: f, .foregroundColor: power.color])
            x += t.size(withAttributes: [.font: f]).width + 8
        }
        // sky
        let sv = SkyView(); sv.frame = NSRect(x: 0, y: 0, width: SkyView.preferredWidth, height: H)
        let cg = NSGraphicsContext.current!.cgContext
        cg.saveGState(); cg.translateBy(x: x, y: 0)
        sv.draw(sv.bounds)
        cg.restoreGState()
        x += SkyView.preferredWidth
        // close box, far right
        let cx = barW - 36
        NSColor.white.withAlphaComponent(0.14).setFill()
        NSBezierPath(roundedRect: NSRect(x: cx, y: 0, width: 36, height: H), xRadius: 6, yRadius: 6).fill()
        ("✕" as NSString).draw(at: NSPoint(x: cx + 11, y: 6), withAttributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: Palette.text])
        print(String(format: "  %@: items end at %.0f pt of the %.0f pt strip", name as NSString, x, barW))
    }
}
do {
    let sc: CGFloat = 3
    let (rep, g) = newSheet(Int(640 * sc + 40), Int((H * sc + 28) * 6 + 20))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    let items: [(String, PowerState)] = [("battery 62%, 3h12m", ps(62, mins: 192)), ("battery 14% (red)", ps(14, mins: 20)), ("charging 45%", ps(45, ac: true, charging: true))]
    var row = 0
    for (n, p) in items {
        for newLook in [false, true] {
            let y0 = CGFloat(rep.pixelsHigh) - 10 - CGFloat(row + 1) * (H * sc + 28)
            globeBar(g, origin: CGPoint(x: 20, y: y0), scale: sc, power: p, newLook: newLook, name: "\(n) - \(newLook ? "NEW: monitor" : "now: text")")
            row += 1
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath.replacingOccurrences(of: ".png", with: "-bar.png")))
}

// ---- 3. an animated tour: calm on mains, the power cut, then draining through every rhythm, then plugged back in
do {
    struct Beat { let seconds: Double; let state: PowerState; let say: String; let event: Bool }
    let tour: [Beat] = [
        Beat(seconds: 2.5, state: ps(100, ac: true), say: "on mains, 100%: calm", event: false),
        Beat(seconds: 5.0, state: ps(100, mins: 300), say: "THE POWER CUTS: OFF GRID", event: true),
        Beat(seconds: 2.5, state: ps(82, mins: 252), say: "battery 82%", event: false),
        Beat(seconds: 2.5, state: ps(48, mins: 141), say: "battery 48%", event: false),
        Beat(seconds: 2.5, state: ps(27, mins: 62), say: "battery 27%: tachycardia", event: false),
        Beat(seconds: 2.5, state: ps(12, mins: 24), say: "battery 12%: fast, wide, ST up", event: false),
        Beat(seconds: 4.5, state: ps(4, mins: 8), say: "battery 4%: fibrillation dies away: CODE BLUE", event: false),
        Beat(seconds: 7.0, state: ps(4, ac: true, charging: true), say: "mains back: Clear!, shock, ROSC, charging", event: false),
        Beat(seconds: 2.5, state: ps(45, ac: true, charging: true), say: "charging 45%", event: false),
    ]
    let fps = 15.0, sc: CGFloat = 4
    let total = tour.reduce(0) { $0 + $1.seconds }
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outPath.replacingOccurrences(of: ".png", with: "-tour.gif")) as CFURL,
                                               UTType.gif.identifier as CFString, Int(total * fps), nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    let v = PowerMonitorView(); v.frame = NSRect(x: 0, y: 0, width: W, height: H)
    v.power = tour[0].state
    var frame = 0
    for b in tour {
        v.power = b.state
        if b.event { v.offGrid() }
        let n = Int(b.seconds * fps)
        for _ in 0..<n {
            for _ in 0..<4 { v.step(frameDt) }                       // four 60 fps ticks per 15 fps GIF frame
            let (rep, g) = newSheet(Int(W * sc) + 40, Int(H * sc) + 50)
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
            NSColor.black.setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
            label(b.say, 20, CGFloat(H) * sc + 26)
            drawTopDown(g, origin: CGPoint(x: 20, y: 10), scale: sc, height: H) { v.draw(v.bounds) }
            NSGraphicsContext.restoreGraphicsState()
            if let d = ProcessInfo.processInfo.environment["FRAMES"] {
                try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: d + String(format: "/f%04d.png", frame)))
            }
            CGImageDestinationAddImage(dest, rep.cgImage!, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / fps]] as CFDictionary)
            frame += 1
        }
    }
    CGImageDestinationFinalize(dest)
}
// =========================================================================== CODE BLUE and the typing heartbeat

func pathFor(_ suffix: String) -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix)") }
func render(_ v: PowerMonitorView, scale: CGFloat, flipped: Bool = true) -> NSBitmapImageRep {
    let (b, bg) = newSheet(Int(W * scale), Int(H * scale))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
    drawTopDown(bg, origin: .zero, scale: scale, height: H, flipped: flipped) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        v.draw(v.bounds)
    }
    NSGraphicsContext.restoreGraphicsState()
    return b
}
func meanDiff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
    let n = a.bytesPerRow * a.pixelsHigh
    var t = 0.0
    for k in 0..<n { t += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
    return t / Double(n)
}
var newWorst = 0.0
func checkHosts(_ v: PowerMonitorView) { newWorst = max(newWorst, meanDiff(render(v, scale: 3, flipped: false), render(v, scale: 3, flipped: true))) }
func run(_ v: PowerMonitorView, _ seconds: Double) { var t = 0.0; while t < seconds - 1e-9 { v.step(frameDt); t += frameDt } }
/// Step until the code blue breath (0.8 Hz) is at `phase` (0 = dim, 0.5 = bright).
func runToBreath(_ v: PowerMonitorView, _ phase: Double) { while abs((v.time * 0.8 - phase).truncatingRemainder(dividingBy: 1)) > 0.03 { v.step(frameDt) } }

/// A sheet of states at REAL size: drawn at 2x pixels, then magnified 4x with nearest-neighbour.
func realSizeSheet(_ states: [(String, PowerMonitorView)], to file: String) {
    let mag: CGFloat = 4, cw = W * 2 * mag + 30, ch = H * 2 * mag + 30, cols = 2
    let rows = (states.count + cols - 1) / cols
    let (rep, g) = newSheet(Int(CGFloat(cols) * cw + 20), Int(CGFloat(rows) * ch + 16))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    for (i, (name, v)) in states.enumerated() {
        let ox = 20 + CGFloat(i % cols) * cw, oy = CGFloat(rep.pixelsHigh) - 8 - CGFloat(i / cols + 1) * ch
        label(name, ox, oy + H * 2 * mag + 6, size: 13)
        g.cgContext.interpolationQuality = .none
        g.cgContext.draw(render(v, scale: 2).cgImage!, in: CGRect(x: ox, y: oy, width: W * 2 * mag, height: H * 2 * mag))
        checkHosts(v)
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: pathFor(file)))
}

final class GIF {
    let dest: CGImageDestination, fps: Double
    init(_ file: String, frames: Int, fps: Double) {
        self.fps = fps
        dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: pathFor(file)) as CFURL, UTType.gif.identifier as CFString, frames, nil)!
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    }
    func add(_ v: PowerMonitorView, _ say: String) {
        let sc: CGFloat = 4
        let (rep, g) = newSheet(Int(W * sc) + 40, Int(H * sc) + 50)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
        label(say, 20, H * sc + 26)
        drawTopDown(g, origin: CGPoint(x: 20, y: 10), scale: sc, height: H) { v.draw(v.bounds) }
        NSGraphicsContext.restoreGraphicsState()
        CGImageDestinationAddImage(dest, rep.cgImage!, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / fps]] as CFDictionary)
    }
    func finish() { if !CGImageDestinationFinalize(dest) { print("GIF NOT WRITTEN") } }
}

func newMonitor(_ st: PowerState, log: @escaping (String) -> Void = { _ in }) -> PowerMonitorView {
    let v = PowerMonitorView()
    v.frame = NSRect(x: 0, y: 0, width: W, height: H)
    v.log = log
    v.power = st
    return v
}
let clear = PowerMonitorView.clearLength

// ---- 4. code blue and the revive, at real size
var logs: [String] = []
do {
    var states: [(String, PowerMonitorView)] = []
    func codeBlue(after s: Double) -> PowerMonitorView {
        let v = newMonitor(ps(12, mins: 24)); run(v, 4); v.power = ps(5, mins: 10); run(v, s); return v
    }
    states.append(("12% -> 5%: code blue, 0.5 s: the fibrillation...", codeBlue(after: 0.5)))
    states.append(("... dies away (2 s)", codeBlue(after: 2.0)))
    let dim = codeBlue(after: 4); runToBreath(dim, 0)
    states.append(("asystole, CODE BLUE breathing (dim)", dim))
    let bright = codeBlue(after: 4); runToBreath(bright, 0.5)
    states.append(("asystole, CODE BLUE breathing (bright)", bright))
    func revive(at t: Double) -> PowerMonitorView {
        let v = newMonitor(ps(12, mins: 24)); run(v, 2); v.power = ps(4, mins: 8); run(v, 4)
        v.power = ps(4, ac: true, charging: true); run(v, t); return v
    }
    for (name, t) in [("mains back: Clear! (0.3 s)", 0.3), ("Clear! charged (1.9 s)", 1.9), ("SHOCK: the flash (+0.07 s)", clear + 0.07),
                      ("the spike, flash draining (+0.3 s)", clear + 0.3), ("sinus + ROSC (+1.3 s)", clear + 1.3),
                      ("ROSC (+2.7 s)", clear + 2.7), ("then the charging monitor (+4 s)", clear + 4.0)] {
        states.append((name, revive(at: t)))
    }
    realSizeSheet(states, to: "codeblue.png")

    // the whole thing as a GIF, and its log
    let fps = 15.0
    let gif = GIF("revive.gif", frames: Int(15 * fps), fps: fps)
    let v = newMonitor(ps(7, mins: 14), log: { logs.append($0) })
    let script: [(Double, PowerState, String)] = [(1.5, ps(7, mins: 14), "battery 7%: fast, wide"),
                                                  (5.0, ps(5, mins: 10), "5%, unplugged: CODE BLUE"),
                                                  (2.0, ps(5, ac: true, charging: true), "she plugs in: Clear!"),
                                                  (4.0, ps(5, ac: true, charging: true), "shock, ROSC"),
                                                  (2.5, ps(5, ac: true, charging: true), "charging")]
    for (secs, st, say) in script {
        v.power = st
        for _ in 0..<Int(secs * fps) { for _ in 0..<4 { v.step(frameDt) }; gif.add(v, say) }      // four 60 fps ticks a GIF frame
    }
    gif.finish()
}
let expected = ["code blue: 5%, unplugged", "code blue: mains back, revive: Clear!", "code blue: shock", "code blue: ROSC over, charging"]
print("revive log: \(logs) -> \(logs == expected ? "AS DESIGNED" : "UNEXPECTED")")
check("the revive logs exactly as designed", logs == expected)

// a mains flip she never saw (the bar was closed) must not replay the defibrillator when the bar opens again
do {
    var l: [String] = []
    let v = newMonitor(ps(4, mins: 8), log: { l.append($0) })
    v.paused = false; run(v, 2); v.paused = true                    // seen, then the bar closes
    v.power = ps(4, ac: true, charging: true)                       // plugged in while closed
    v.paused = false; run(v, 1); v.paused = true
    let ok = !l.contains { $0.contains("revive: Clear!") } && l.contains { $0.contains("no revive") }
    print("mains back while the bar was closed: \(l.last ?? "-") -> \(ok ? "NO STALE REVIVE" : "REVIVED LATE: CHECK IT")")
    check("mains back while the bar was closed: no stale revive", ok)
}
// a loose plug: unplugged again during "Clear!" must stop the revive (no shock) and give the battery its own picture back
do {
    var l: [String] = []
    let v = newMonitor(ps(4, mins: 8), log: { l.append($0) })
    run(v, 4); v.power = ps(4, ac: true, charging: true); run(v, 1)
    v.power = ps(4, mins: 8); v.offGrid(); run(v, 6)
    let clean = newMonitor(ps(4, mins: 8)); run(clean, 4)
    let ok = l.contains { $0.contains("revive stopped") } && !l.contains("code blue: shock")
    let again = meanDiff(render(v, scale: 2), render(clean, scale: 2)) < 1
    print("unplugged again mid-revive: \(ok ? "REVIVE STOPPED, NO SHOCK" : "REVIVE KEPT GOING: CHECK IT"), then \(again ? "CODE BLUE AGAIN" : "NOT CODE BLUE")")
    check("unplugged again mid-revive: revive stopped, no shock, code blue again", ok && again)
}

// ---- 5. the typing heartbeat
/// A typist: deterministic key times about 5.5 keys a second (~66 wpm), with a typo fixed by backspace.
let typed = Array("The heart has 4 chambers. Atrai\u{8}\u{8}ia and ventricles\n")
func kind(_ c: Character) -> PowerMonitorView.Keystroke {
    if c == "\u{8}" { return .backspace }
    if c == "\n" { return .enter }
    if c == " " { return .space }
    return c.isNumber ? .digit : .letter
}
func typist(from t0: Double) -> [(Double, PowerMonitorView.Keystroke)] {
    var t = t0, out: [(Double, PowerMonitorView.Keystroke)] = []
    for (i, c) in typed.enumerated() {
        out.append((t, kind(c)))
        t += 0.182 + 0.05 * sin(Double(i) * 1.7)                    // a little uneven, like hands
    }
    return out
}
/// Advance one 60 fps frame, delivering the keys that fell inside it (several keys in one frame are coalesced).
func frame(_ v: PowerMonitorView, _ keys: inout [(Double, PowerMonitorView.Keystroke)], _ clock: inout Double) {
    clock += frameDt
    while let k = keys.first, k.0 <= clock { v.keystroke(k.1); keys.removeFirst() }
    v.step(frameDt)
}
do {
    // stills: blips over each rhythm, mid-sentence
    var states: [(String, PowerMonitorView)] = []
    for (name, st) in [("on mains", ps(100, ac: true)), ("battery 82%", ps(82, mins: 252)), ("battery 27%", ps(27, mins: 62)),
                       ("battery 12%", ps(12, mins: 24)), ("CODE BLUE 4%: no blips, the runtime stays", ps(4, mins: 8)), ("charging 45%", ps(45, ac: true, charging: true))] {
        let v = newMonitor(st); v.paused = false; run(v, 4)
        var keys = typist(from: v.time), clock = v.time
        let end = v.time + 4.4
        while v.time < end { frame(v, &keys, &clock) }
        states.append(("typing, \(name)", v))
    }
    // every kind of key alone, between the beats of a calm rhythm, so each shape can be judged
    for (name, k) in [("letter: small QRS", PowerMonitorView.Keystroke.letter), ("space: small P wave", .space), ("enter: big beat", .enter),
                      ("backspace: upside down", .backspace), ("digit: narrow spike", .digit)] {
        let v = newMonitor(ps(100, ac: true)); v.paused = false; run(v, 4)
        run(v, 0.42)                                                    // into the flat stretch after a beat (62 bpm)
        for _ in 0..<3 { v.keystroke(k); run(v, 0.12) }
        run(v, 0.05)
        states.append(("\(name) (x3, on mains)", v))
    }
    realSizeSheet(states, to: "typing.png")

    // the GIF: typing over each rhythm, and once a 3 s pause brings the runtime back
    let fps = 15.0
    let gif = GIF("typing.gif", frames: Int(6 * 9 * fps) + 6, fps: fps)
    for (name, st) in [("on mains", ps(100, ac: true)), ("battery 82%", ps(82, mins: 252)), ("battery 27%", ps(27, mins: 62)),
                       ("battery 12%", ps(12, mins: 24)), ("CODE BLUE 4%", ps(4, mins: 8)), ("charging 45%", ps(45, ac: true, charging: true))] {
        let v = newMonitor(st); v.paused = false; run(v, 3)
        var keys = typist(from: v.time + 0.3), clock = v.time
        let t0 = v.time
        while v.time < t0 + 9.0 {
            for _ in 0..<4 { frame(v, &keys, &clock) }               // four 60 fps frames a GIF frame
            let say = v.typingWPM.map { "typing, \(name): \($0) wpm" } ?? (keys.isEmpty ? "\(name): stopped, the runtime is back" : "\(name)")
            gif.add(v, say)
        }
    }
    gif.finish()
}

// typing checks
do {
    // the rate: this typist is ~5.5 keys/s = ~66 wpm
    let v = newMonitor(ps(82, mins: 252)); v.paused = false; run(v, 1)
    var keys = typist(from: v.time), clock = v.time
    var readings: [Int] = [], firstAt = -1.0
    let start = v.time
    while !keys.isEmpty {
        frame(v, &keys, &clock)
        if let w = v.typingWPM { readings.append(w); if firstAt < 0 { firstAt = v.time - start } }
    }
    let late = readings.suffix(60)
    print("wpm readout for a ~66 wpm typist: first shows \(readings.first ?? 0) wpm, \(String(format: "%.1f", firstAt)) s after her first key, settles at \(late.min() ?? 0)-\(late.max() ?? 0) wpm")
    check("a ~66 wpm typist reads ~66 wpm, from her first second", firstAt >= 0 && firstAt < 1.5 && (late.min() ?? 0) >= 60 && (late.max() ?? 999) <= 72,
          "(first \(readings.first ?? 0) wpm at \(String(format: "%.1f", firstAt)) s, settles at \(late.min() ?? 0)-\(late.max() ?? 0))")
    run(v, 3.1)
    print("3.1 s after the last key: readout \(v.typingWPM.map(String.init) ?? "gone, runtime back")")
    check("3.1 s after the last key: the runtime is back", v.typingWPM == nil)

    // one stray key (space to pause a video) is a blip, not typing: no rate replaces the runtime
    let stray = newMonitor(ps(82, mins: 252)); stray.paused = false; run(stray, 2)
    stray.keystroke(.space); var shown = false
    for _ in 0..<240 { stray.step(frameDt); if stray.typingWPM != nil { shown = true } }
    print("one stray key: \(shown ? "A RATE WAS SHOWN: CHECK IT" : "no rate shown, the runtime stays")")
    check("one stray key: no rate shown", !shown)

    // paused (bar not on screen): keys must change nothing at all
    let a = newMonitor(ps(82, mins: 252)), b = newMonitor(ps(82, mins: 252))
    run(a, 4); run(b, 4)
    for _ in 0..<200 { a.keystroke(.letter); a.keystroke(.enter) }
    run(a, 1); run(b, 1)
    let same = meanDiff(render(a, scale: 2), render(b, scale: 2)) == 0
    print("200 key pairs while paused: \(same ? "PIXEL-IDENTICAL TO NO TYPING (nothing queued, nothing drawn)" : "TYPING LEAKED THROUGH A PAUSE")")
    check("keys while paused change nothing", same)
}

// ---- 6. frame cost at 60 fps: drawing at 2x, as the real bar does, and the bar's way (a layer-backed window)
var costLine = ""
do {
    // 6 keys a second while typing (a key every 10th frame, every third key a space)
    func press(_ v: PowerMonitorView, _ i: Int) { if i % 10 == 0 { v.keystroke(i % 30 == 0 ? .space : .letter) } }
    func cost(_ v: PowerMonitorView, keys: Bool = false) -> Double {
        let (_, g) = newSheet(Int(W * 2), Int(H * 2))
        var total = 0.0
        for i in 0..<300 {
            if keys { press(v, i) }
            v.step(frameDt)
            let t0 = CACurrentMediaTime()
            drawTopDown(g, origin: .zero, scale: 2, height: H) { v.draw(v.bounds) }
            total += CACurrentMediaTime() - t0
        }
        return total / 300 * 1000
    }
    func monitors() -> [PowerMonitorView] {
        let normal = newMonitor(ps(82, mins: 252)); run(normal, 4)
        let blue = newMonitor(ps(4, mins: 8)); run(blue, 4)
        let typing = newMonitor(ps(82, mins: 252)); typing.paused = false; run(typing, 4)
        let rev = newMonitor(ps(4, mins: 8)); run(rev, 4); rev.power = ps(4, ac: true, charging: true)
        return [normal, blue, typing, rev]
    }
    let m = monitors()
    let (n, cb, ty, rv) = (cost(m[0]), cost(m[1]), cost(m[2], keys: true), cost(m[3]))
    print(String(format: "frame cost at 2x: normal %.2f ms, code blue %.2f ms, typing %.2f ms, revive %.2f ms (x 60 fps = %.1f%% of a core at worst), only while the globe bar is on screen",
                 n, cb, ty, rv, core60(max(n, cb, ty, rv))))
    let l = monitors()
    let layered = l.enumerated().map { (k, v) in layerBackedCost(v, width: W) { i in if k == 2 { press(v, i) }; v.step(frameDt) } }
    let lw = layered.map { $0.median }.max()!
    print(String(format: "frame cost, layer-backed window (%.0fx, median): normal %.2f ms, code blue %.2f ms, typing %.2f ms, revive %.2f ms (x 60 fps = %.1f%% of a core at worst)",
                 layered[0].backing, layered[0].median, layered[1].median, layered[2].median, layered[3].median, core60(lw)))
    let worst = max(n, cb, ty, rv, lw)
    costLine = String(format: "worst %.2f ms in a 2x bitmap, %.2f ms layer-backed -> %.1f%% of a core at 60 fps, only while the globe bar is on screen",
                      max(n, cb, ty, rv), lw, core60(worst))
    check("a frame costs well under 5 ms, both ways", worst < 5, String(format: "(%.2f ms)", worst))
}


// =========================================================================== 7. the compact tile (100 pt)
print("7. the compact tile (\(Int(PowerMonitorView.compactWidth)) pt, the crowded globe bar's)")
let CW = PowerMonitorView.compactWidth
func compactMonitor(_ st: PowerState) -> PowerMonitorView {
    let v = PowerMonitorView()
    v.compact = true
    v.frame = NSRect(x: 0, y: 0, width: CW, height: H)
    v.log = { _ in }
    v.recordsText = true
    v.power = st
    return v
}
/// Draws `v` (its own width) at `scale` into a bitmap `extra` pt wider than the view, top-down or bottom-up.
func renderAt(_ v: PowerMonitorView, scale: CGFloat, extra: CGFloat = 0, flipped: Bool = true) -> NSBitmapImageRep {
    let w = v.bounds.width
    let (b, bg) = newSheet(Int((w + extra) * scale), Int(H * scale))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
    NSColor.black.setFill(); NSRect(x: 0, y: 0, width: b.pixelsWide, height: b.pixelsHigh).fill()
    drawTopDown(bg, origin: .zero, scale: scale, height: H, flipped: flipped) { v.draw(v.bounds) }
    NSGraphicsContext.restoreGraphicsState()
    return b
}
do {
    let v = PowerMonitorView(); v.compact = true
    check("PowerMonitorView() made compact is still wired like every view on the bar", tapViewWiringProblem(v) == nil)
    let classic = PowerMonitorView()
    check("the classic tile is untouched: a 58 pt trace of 116 half-point columns at 38 pt/s",
          classic.traceColumns == 116 && classic.traceRange == 6...64 && classic.geometry == .classic && classic.readoutX == 71)
    let g = v.geometry
    check("compact: the buffer follows the narrower trace (one column per half point)",
          v.traceColumns == Int(g.width * 2) && v.traceRange.upperBound - v.traceRange.lowerBound == g.width,
          String(format: "(%.0f pt, %d columns, x %.0f...%.0f)", g.width, v.traceColumns, v.traceRange.lowerBound, v.traceRange.upperBound))
    // column c is drawn at traceX0 + c / 2; the write head's dot (radius 3) must stay clear of the readout
    let lastX = v.traceRange.lowerBound + CGFloat(v.traceColumns - 1) / 2
    check("compact: the last column and the write head's dot stay left of the readout", lastX <= v.traceRange.upperBound && lastX + 3 < v.readoutX,
          String(format: "(last column at %.1f, dot to %.1f, readout from %.0f)", lastX, lastX + 3, v.readoutX))
    let window = Double(g.cols - g.gapCols) / 2 / Double(g.speed)
    let cw = Double(PowerMonitorView.TraceGeometry.classic.cols - PowerMonitorView.TraceGeometry.classic.gapCols) / 2 / Double(PowerMonitorView.TraceGeometry.classic.speed)
    check("compact: the trace on screen holds more than one beat at the slowest rate (62 bpm)", window > 60.0 / 62,
          String(format: "(%.2f s on screen at %.0f pt/s vs %.2f s for a beat; classic %.2f s)", window, g.speed, 60.0 / 62, cw))
    let gapT = Double(g.gapCols) / 2 / Double(g.speed), gapC = Double(PowerMonitorView.TraceGeometry.classic.gapCols) / 2 / Double(PowerMonitorView.TraceGeometry.classic.speed)
    let hotT = Double(g.hotCols) / 2 / Double(g.speed), hotC = Double(PowerMonitorView.TraceGeometry.classic.hotCols) / 2 / Double(PowerMonitorView.TraceGeometry.classic.speed)
    check("compact: the erased gap and the hot run last about as long as on the classic tile", abs(gapT / gapC - 1) < 0.15 && abs(hotT / hotC - 1) < 0.15,
          String(format: "(gap %.2f s vs %.2f s, hot run %.2f s vs %.2f s)", gapT, gapC, hotT, hotC))
    // compact set back off: the classic trace again, from a clean start
    let back = PowerMonitorView(); back.compact = true; back.compact = false
    check("compact switched back off: the classic geometry and buffer again", back.geometry == .classic && back.traceColumns == 116)
}

/// Every state the tile can show, made compact (or classic, to hold the same rule to the old tile).
func readoutStates(_ make: @escaping (PowerState) -> PowerMonitorView) -> [(String, PowerMonitorView)] {
    var out: [(String, PowerMonitorView)] = []
    func add(_ name: String, _ v: PowerMonitorView) { out.append((name, v)) }
    add("on mains, 100%", { let v = make(ps(100, ac: true)); run(v, 4); return v }())
    add("charging, 100%", { let v = make(ps(100, ac: true, charging: true)); run(v, 4); return v }())
    add("charging, 45%", { let v = make(ps(45, ac: true, charging: true)); run(v, 4); return v }())
    add("battery 100%, 99h59m", { let v = make(ps(100, mins: 5999)); run(v, 4); return v }())
    add("battery 82%, 4h12m", { let v = make(ps(82, mins: 252)); run(v, 4); return v }())
    add("battery 60%, no estimate yet: on battery", { let v = make(ps(60)); run(v, 4); return v }())
    add("battery 27%, 1h02m", { let v = make(ps(27, mins: 62)); run(v, 4); return v }())
    add("battery 12%, 0h24m", { let v = make(ps(12, mins: 24)); run(v, 4); return v }())
    add("CODE BLUE 4%, 0h08m (dim)", { let v = make(ps(12, mins: 24)); run(v, 2); v.power = ps(4, mins: 8); run(v, 4); runToBreath(v, 0); return v }())
    add("CODE BLUE 5%, on battery (bright)", { let v = make(ps(12, mins: 24)); run(v, 2); v.power = ps(5); run(v, 4); runToBreath(v, 0.5); return v }())
    add("CODE BLUE, typing: no wpm, the runtime stays", { let v = make(ps(12, mins: 24)); v.paused = false; run(v, 2); v.power = ps(4, mins: 8); run(v, 4)
        for _ in 0..<12 { v.keystroke(.letter); v.step(0.05) }; return v }())
    add("MAINS LOST, OFF GRID (flash on)", { let v = make(ps(100, mins: 300)); run(v, 3); v.offGrid(); v.step(0.1); return v }())
    add("MAINS LOST, OFF GRID (flash off)", { let v = make(ps(100, mins: 300)); run(v, 3); v.offGrid(); v.step(0.3); return v }())
    add("typing, 66 wpm", { let v = make(ps(82, mins: 252)); v.paused = false; run(v, 2)
        var keys = typist(from: v.time), clock = v.time; let end = v.time + 4.4; while v.time < end { frame(v, &keys, &clock) }; return v }())
    add("typing, 199 wpm (the most it shows)", { let v = make(ps(100, ac: true)); v.paused = false; run(v, 2)
        for _ in 0..<12 { v.keystroke(.letter); v.step(0.02) }; v.step(0.5); return v }())
    // Clear! pulses up to 7% bigger: take the frame where it is biggest
    add("Clear! at its biggest", { () -> PowerMonitorView in
        var best: PowerMonitorView? = nil, bestW: CGFloat = 0
        for k in 0..<36 {
            let v = make(ps(12, mins: 24)); run(v, 2); v.power = ps(4, mins: 8); run(v, 4); v.power = ps(4, ac: true, charging: true)
            run(v, 0.3 + Double(k) * 0.045)
            _ = renderAt(v, scale: 1)
            let r = v.textDrawn.filter { $0.text == "Clear!" || $0.text == "⚡" }.reduce(NSRect.null) { $0.union($1.rect) }
            if r.width > bestW { bestW = r.width; best = v }
        }
        return best!
    }())
    add("ROSC", { let v = make(ps(12, mins: 24)); run(v, 2); v.power = ps(4, mins: 8); run(v, 4); v.power = ps(4, ac: true, charging: true)
        run(v, PowerMonitorView.clearLength + 1.3); return v }())
    return out
}
let compactStates = readoutStates(compactMonitor)
do {
    let typed199 = compactStates.first { $0.0.hasPrefix("typing, 199") }!.1
    check("the widest readout really is up: \(typed199.typingWPM.map { "\($0) wpm" } ?? "none")", typed199.typingWPM == 199)
    var worstRight: (CGFloat, String) = (0, ""), outside = 0, bad: [String] = [], hostsWorst = 0.0
    for (name, v) in compactStates {
        let rep = renderAt(v, scale: 3, extra: 20)            // also lays its text out (recordsText)
        let w = v.bounds.width
        // 1. every piece of text whole inside the tile, clear of its 1 pt border (the tile is inset 0.5, stroked 1)
        for t in v.textDrawn {
            if t.rect.minX < 1 || t.rect.maxX > w - 1 { bad.append("\(name): '\(t.text)' at \(Int(t.rect.minX))...\(String(format: "%.1f", t.rect.maxX))") }
            if t.rect.maxX > worstRight.0 { worstRight = (t.rect.maxX, "'\(t.text)' (\(name))") }
        }
        // 2. the readout beside the trace (never over it); CODE / BLUE over the trace (never over the readout)
        for t in v.textDrawn where ["%", "⌨", "ROSC", "✓"].contains(t.text) || t.text.hasSuffix("wpm") || t.text.first?.isNumber == true
            || ["on mains", "charging", "on battery"].contains(t.text) || t.text.contains("h") && t.text.hasSuffix("m") {
            if t.rect.minX < v.readoutX - 1 { bad.append("\(name): '\(t.text)' starts at \(t.rect.minX), over the trace") }
        }
        for t in v.textDrawn where t.text == "CODE" || t.text == "BLUE" || t.text == "CODE BLUE" {
            if t.rect.maxX > v.readoutX - 2 { bad.append("\(name): '\(t.text)' reaches \(t.rect.maxX), into the readout") }
        }
        for t in v.textDrawn where t.text == "OFF GRID" {
            if t.rect.minX < v.traceRange.upperBound { bad.append("\(name): OFF GRID over the trace") }
        }
        if v.textDrawn.isEmpty { bad.append("\(name): no text recorded") }
        // 3. nothing at all drawn outside the view (the glow, the dot, a halo)
        for y in 0..<rep.pixelsHigh { for x in Int(w * 3)..<rep.pixelsWide {
            let c = rep.colorAt(x: x, y: y)!; if c.redComponent + c.greenComponent + c.blueComponent > 0.03 { outside += 1 }
        } }
        hostsWorst = max(hostsWorst, meanDiff(renderAt(v, scale: 3, flipped: false), renderAt(v, scale: 3, flipped: true)))
    }
    check("compact: every readout it can show is whole inside the 100 pt tile, at its own size (\(compactStates.count) states)", bad.isEmpty,
          bad.isEmpty ? String(format: "(the widest ends at %.1f of %.0f pt: %@)", worstRight.0, CW, worstRight.1) : bad.joined(separator: "; "))
    check("compact: nothing drawn outside the tile", outside == 0, "(\(outside) pixels)")
    check("compact: the same picture on both hosts", hostsWorst < 1.0, String(format: "(%.4f / 255)", hostsWorst))
    // the same rule holds on the classic tile (its readout is where it always was)
    let classicBad = readoutStates({ st in let v = newMonitor(st); v.recordsText = true; return v }).flatMap { (name, v) -> [String] in
        _ = renderAt(v, scale: 1)
        return v.textDrawn.filter { $0.rect.minX < 1 || $0.rect.maxX > W - 1 }.map { "\(name): '\($0.text)' to \(String(format: "%.1f", $0.rect.maxX))" }
    }
    check("classic: the same readouts are whole inside the 132 pt tile too", classicBad.isEmpty, classicBad.joined(separator: "; "))
    // the code blue words on the narrow trace: stacked, each centred on it
    let cb = compactStates.first { $0.0.hasPrefix("CODE BLUE 4%") }!.1
    let words = cb.textDrawn.filter { $0.text == "CODE" || $0.text == "BLUE" }
    let mid = (cb.traceRange.lowerBound + cb.traceRange.upperBound) / 2
    check("compact code blue: CODE over BLUE, centred on the trace", words.count == 2 && words[0].rect.minY < words[1].rect.minY
          && words.allSatisfy { abs($0.rect.midX - mid) < 0.5 }, words.map { "\($0.text) \(String(format: "%.1f...%.1f", $0.rect.minX, $0.rect.maxX))" }.joined(separator: ", "))
}
do {
    // stills at real size (2x pixels, magnified 4x), and the compact tile beside the classic one
    let mag: CGFloat = 4, cw = CW * 2 * mag + 30, ch = H * 2 * mag + 30, cols = 2
    let rows = (compactStates.count + cols - 1) / cols
    let (rep, g) = newSheet(Int(CGFloat(cols) * cw + 20), Int(CGFloat(rows) * ch + 16))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    for (i, (name, v)) in compactStates.enumerated() {
        let ox = 20 + CGFloat(i % cols) * cw, oy = CGFloat(rep.pixelsHigh) - 8 - CGFloat(i / cols + 1) * ch
        label(name, ox, oy + H * 2 * mag + 6, size: 13)
        g.cgContext.interpolationQuality = .none
        g.cgContext.draw(renderAt(v, scale: 2).cgImage!, in: CGRect(x: ox, y: oy, width: CW * 2 * mag, height: H * 2 * mag))
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: pathFor("compact.png")))
}
do {
    // the compact globe bar in her 346 pt room, every greeting: the mode slide, a small space, then greeting, monitor and
    // sky with no small spaces between them, the close box. ASSUMED: the bar adds no gap of its own between items and a
    // small space is 8 pt (the real bar's own spacing is what the "globe bar:" log line reports).
    let room: CGFloat = 346, slide: CGFloat = 190, sc: CGFloat = 3, barW = slide + room + 36
    let (rep, g) = newSheet(Int(barW * sc + 40), Int((H * sc + 30) * 4 + 20))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    for (i, text) in Greeting.all.enumerated() {
        let oy = CGFloat(rep.pixelsHigh) - 10 - CGFloat(i + 1) * (H * sc + 30)
        let gf = NSFont.systemFont(ofSize: 18, weight: .semibold)
        let gw = ceil((text as NSString).size(withAttributes: [.font: gf]).width) + 4          // the label's own ~4 pt
        let used = 8 + gw + CW + SkyView.compactWidth
        label("\(text): 8 + \(Int(gw)) + \(Int(CW)) + \(Int(SkyView.compactWidth)) = \(Int(used)) of \(Int(room)) pt (\(Int(room - used)) to spare, before any gaps the bar adds)", 20, oy + H * sc + 6, size: 12)
        drawTopDown(g, origin: CGPoint(x: 20, y: oy), scale: sc, height: H) {
            NSColor.black.setFill(); NSRect(x: 0, y: 0, width: barW, height: H).fill()
            NSColor.white.withAlphaComponent(0.14).setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: slide, height: H), xRadius: 6, yRadius: 6).fill()
            ("🌍 ✨ 🧠 🐞" as NSString).draw(at: NSPoint(x: 10, y: 4), withAttributes: [.font: NSFont.systemFont(ofSize: 18)])
            var x = slide + 8
            (text as NSString).draw(at: NSPoint(x: x + 2, y: (H - gf.boundingRectForFont.height) / 2), withAttributes: [.font: gf, .foregroundColor: Palette.text])
            x += gw
            let m = compactMonitor(ps(81, mins: 1200)); run(m, 3)
            let cg = NSGraphicsContext.current!.cgContext
            cg.saveGState(); cg.translateBy(x: x, y: 0); m.draw(m.bounds); cg.restoreGState()
            x += CW
            let sv = SkyView(); sv.frame = NSRect(x: 0, y: 0, width: SkyView.compactWidth, height: H)
            cg.saveGState(); cg.translateBy(x: x, y: 0); sv.draw(sv.bounds); cg.restoreGState()
            NSColor.white.withAlphaComponent(0.14).setFill()
            NSBezierPath(roundedRect: NSRect(x: slide + room, y: 0, width: 36, height: H), xRadius: 6, yRadius: 6).fill()
            ("✕" as NSString).draw(at: NSPoint(x: slide + room + 11, y: 6), withAttributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: Palette.text])
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: pathFor("compact-bar.png")))
}

print(String(format: "orientation check, code blue + typing stills: worst mean pixel difference %.4f / 255 -> %@", newWorst,
             newWorst < 1.0 ? "SAME PICTURE ON BOTH HOSTS" : "HOSTS DISAGREE"))
check("code blue and typing stills: the same picture on both hosts", newWorst < 1.0, String(format: "(%.4f / 255)", newWorst))
print("\nframe cost: " + costLine)
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED"))
print("wrote \(outPath), -bar.png, -tour.gif, -codeblue.png, -revive.gif, -typing.png, -typing.gif, -compact.png, -compact-bar.png")
if failures > 0 { exit(1) }
