import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared

// The battery monitor, rendered offscreen: every rhythm, the OFF GRID flash, the real globe bar around it,
// an animated tour, CODE BLUE and its revive, and the typing heartbeat. Draws through a bottom-up AND a
// top-down host and compares the pixels. FRAMES=<dir> also writes every tour frame as a PNG (GIF palettes
// shift with the content, so before/after proofs compare these instead).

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

// ---- helpers
func monitor(_ st: PowerState, warm: Double = 4.0) -> PowerMonitorView {
    let v = PowerMonitorView()
    v.frame = NSRect(x: 0, y: 0, width: W, height: H)
    v.power = st
    var t = 0.0
    while t < warm { v.step(1.0 / 30); t += 1.0 / 30 }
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
        let gt = "☀️  Good morning, Loulou" as NSString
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
            for _ in 0..<2 { v.step(1.0 / 30) }                      // two 30fps ticks per 15fps GIF frame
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
func run(_ v: PowerMonitorView, _ seconds: Double) { var t = 0.0; while t < seconds - 1e-9 { v.step(1.0 / 30); t += 1.0 / 30 } }
/// Step until the code blue breath (0.8 Hz) is at `phase` (0 = dim, 0.5 = bright).
func runToBreath(_ v: PowerMonitorView, _ phase: Double) { while abs((v.time * 0.8 - phase).truncatingRemainder(dividingBy: 1)) > 0.03 { v.step(1.0 / 30) } }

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
        for _ in 0..<Int(secs * fps) { v.step(1.0 / 30); v.step(1.0 / 30); gif.add(v, say) }
    }
    gif.finish()
}
let expected = ["code blue: 5%, unplugged", "code blue: mains back, revive: Clear!", "code blue: shock", "code blue: ROSC over, charging"]
print("revive log: \(logs) -> \(logs == expected ? "AS DESIGNED" : "UNEXPECTED")")

// a mains flip she never saw (the bar was closed) must not replay the defibrillator when the bar opens again
do {
    var l: [String] = []
    let v = newMonitor(ps(4, mins: 8), log: { l.append($0) })
    v.paused = false; run(v, 2); v.paused = true                    // seen, then the bar closes
    v.power = ps(4, ac: true, charging: true)                       // plugged in while closed
    v.paused = false; run(v, 1); v.paused = true
    let ok = !l.contains { $0.contains("revive: Clear!") } && l.contains { $0.contains("no revive") }
    print("mains back while the bar was closed: \(l.last ?? "-") -> \(ok ? "NO STALE REVIVE" : "REVIVED LATE: CHECK IT")")
}
// a loose plug: unplugged again during "Clear!" must stop the revive (no shock) and give the battery its own picture back
do {
    var l: [String] = []
    let v = newMonitor(ps(4, mins: 8), log: { l.append($0) })
    run(v, 4); v.power = ps(4, ac: true, charging: true); run(v, 1)
    v.power = ps(4, mins: 8); v.offGrid(); run(v, 6)
    let clean = newMonitor(ps(4, mins: 8)); run(clean, 4)
    let ok = l.contains { $0.contains("revive stopped") } && !l.contains("code blue: shock")
    print("unplugged again mid-revive: \(ok ? "REVIVE STOPPED, NO SHOCK" : "REVIVE KEPT GOING: CHECK IT"), then \(meanDiff(render(v, scale: 2), render(clean, scale: 2)) < 1 ? "CODE BLUE AGAIN" : "NOT CODE BLUE")")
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
/// Advance one 30 fps frame, delivering the keys that fell inside it (several keys in one frame are coalesced).
func frame(_ v: PowerMonitorView, _ keys: inout [(Double, PowerMonitorView.Keystroke)], _ clock: inout Double) {
    clock += 1.0 / 30
    while let k = keys.first, k.0 <= clock { v.keystroke(k.1); keys.removeFirst() }
    v.step(1.0 / 30)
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
            frame(v, &keys, &clock); frame(v, &keys, &clock)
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
    run(v, 3.1)
    print("3.1 s after the last key: readout \(v.typingWPM.map(String.init) ?? "gone, runtime back")")

    // one stray key (space to pause a video) is a blip, not typing: no rate replaces the runtime
    let stray = newMonitor(ps(82, mins: 252)); stray.paused = false; run(stray, 2)
    stray.keystroke(.space); var shown = false
    for _ in 0..<120 { stray.step(1.0 / 30); if stray.typingWPM != nil { shown = true } }
    print("one stray key: \(shown ? "A RATE WAS SHOWN: CHECK IT" : "no rate shown, the runtime stays")")

    // paused (bar not on screen): keys must change nothing at all
    let a = newMonitor(ps(82, mins: 252)), b = newMonitor(ps(82, mins: 252))
    run(a, 4); run(b, 4)
    for _ in 0..<200 { a.keystroke(.letter); a.keystroke(.enter) }
    run(a, 1); run(b, 1)
    print("200 key pairs while paused: \(meanDiff(render(a, scale: 2), render(b, scale: 2)) == 0 ? "PIXEL-IDENTICAL TO NO TYPING (nothing queued, nothing drawn)" : "TYPING LEAKED THROUGH A PAUSE")")
}

// ---- 6. frame cost (drawing at 2x, as the real bar does)
do {
    func cost(_ v: PowerMonitorView, keys: Bool = false) -> Double {
        let (_, g) = newSheet(Int(W * 2), Int(H * 2))
        var total = 0.0
        for i in 0..<300 {
            if keys && i % 5 == 0 { v.keystroke(i % 15 == 0 ? .space : .letter) }
            v.step(1.0 / 30)
            let t0 = CACurrentMediaTime()
            drawTopDown(g, origin: .zero, scale: 2, height: H) { v.draw(v.bounds) }
            total += CACurrentMediaTime() - t0
        }
        return total / 300 * 1000
    }
    let normal = newMonitor(ps(82, mins: 252)); run(normal, 4)
    let blue = newMonitor(ps(4, mins: 8)); run(blue, 4)
    let typing = newMonitor(ps(82, mins: 252)); typing.paused = false; run(typing, 4)
    let rev = newMonitor(ps(4, mins: 8)); run(rev, 4); rev.power = ps(4, ac: true, charging: true)
    let (n, cb, ty, rv) = (cost(normal), cost(blue), cost(typing, keys: true), cost(rev))
    print(String(format: "frame cost at 2x: normal %.2f ms, code blue %.2f ms, typing %.2f ms, revive %.2f ms (x 30 fps = %.1f%% of a core at worst), only while the globe bar is on screen",
                 n, cb, ty, rv, max(n, cb, ty, rv) * 30 / 10))
}

print(String(format: "orientation check, code blue + typing stills: worst mean pixel difference %.4f / 255 -> %@", newWorst,
             newWorst < 1.0 ? "SAME PICTURE ON BOTH HOSTS" : "HOSTS DISAGREE"))
print("wrote \(outPath), -bar.png, -tour.gif, -codeblue.png, -revive.gif, -typing.png, -typing.gif")
