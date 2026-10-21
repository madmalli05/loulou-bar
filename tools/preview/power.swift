import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared

// The battery monitor, rendered offscreen: every rhythm, the OFF GRID flash, the real globe bar around it,
// and an animated tour. Draws through a bottom-up AND a top-down host and compares the pixels.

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
    Row(name: "battery 4% (fibrillation, red)", make: { monitor(ps(4, mins: 8)) }),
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
        Beat(seconds: 2.5, state: ps(4, mins: 8), say: "battery 4%: fibrillation", event: false),
        Beat(seconds: 3.5, state: ps(4, ac: true, charging: true), say: "mains back, charging: paced", event: false),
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
            CGImageDestinationAddImage(dest, rep.cgImage!, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / fps]] as CFDictionary)
            frame += 1
        }
    }
    CGImageDestinationFinalize(dest)
}
print("wrote \(outPath), -bar.png and -tour.gif")
