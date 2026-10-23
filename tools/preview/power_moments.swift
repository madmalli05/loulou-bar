import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// The three power moments (src/MomentPower.swift), proved offscreen: each view exactly as the app builds it
// (`PowerSurgeScene()`, `FullChargeScene()`, `CodeBlueCableScene()`) and its wiring; each timeline on a virtual clock
// (done exactly once at its length, the haptics, nothing after stop(), no timer before play() or after the end, late
// frames) with the clock at 60 fps; drawn live at the context's pixels (no picture cached, so nothing can stay at 1x);
// both hosts; a frame's cost at 60 fps (bitmap and a layer-backed window); stills of every phase at real size at 988
// and 572 pt; close-ups; a GIF of each.
//   bash tools/preview.sh power_moments /path/out.png

func newSheet(_ w: Int, _ h: Int) -> (NSBitmapImageRep, NSGraphicsContext) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return (r, NSGraphicsContext(bitmapImageRep: r)!)
}
func label(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 12) {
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
func save(_ rep: NSBitmapImageRep, _ path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
func meanDiff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
    var total = 0.0; let n = a.bytesPerRow * a.pixelsHigh
    for k in 0..<n { total += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
    return total / Double(n)
}

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}

let H: CGFloat = 30
let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }

func seeded(_ seed: UInt64) -> () -> CGFloat {
    var s = seed &* 2862933555777941757 &+ 3037000493
    return { s = s &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(Double(s >> 11) / Double(1 << 53)) }
}

enum Kind: String, CaseIterable { case surge, full, codeBlue }

extension Kind {
    /// Exactly as the app builds them.
    func make() -> PowerMomentView {
        switch self {
        case .surge: return PowerSurgeScene()
        case .full: return FullChargeScene()
        case .codeBlue: return CodeBlueCableScene()
        }
    }
    var length: Double {
        switch self {
        case .surge: return PowerSurgeScene.length
        case .full: return FullChargeScene.length
        case .codeBlue: return CodeBlueCableScene.length
        }
    }
    var title: String {
        switch self {
        case .surge: return "PowerSurgeScene (the charger went in)"
        case .full: return "FullChargeScene (100%)"
        case .codeBlue: return "CodeBlueCableScene (5%, unplugged)"
        }
    }
}

final class Rig {
    var clock: CFTimeInterval = 100
    let view: PowerMomentView
    var completions: [Double] = []
    var haptics: [(Bool, Double)] = []
    var logs: [String] = []
    var started: CFTimeInterval = 100
    init(_ kind: Kind, width: CGFloat = 988, seed: UInt64 = 7, percent: Int? = nil) {
        view = kind.make()
        view.frame = NSRect(x: 0, y: 0, width: width, height: H)
        view.now = { [unowned self] in self.clock }
        view.random = seeded(seed)
        view.log = { [unowned self] in self.logs.append($0) }
        view.onHaptic = { [unowned self] firm in self.haptics.append((firm, self.clock - self.started)) }
        if let p = percent { (view as? CodeBlueCableScene)?.percent = p; (view as? PowerSurgeScene)?.percent = p }
    }
    var t: Double { clock - started }
    func play() { started = clock; view.play { [unowned self] in self.completions.append(self.clock - self.started) } }
    func run(until end: Double, fps: Double = 60, jitter: ((Int) -> Double)? = nil) {
        var n = 0
        while clock - started < end { clock += 1 / fps + (jitter?(n) ?? 0); view.tick(); n += 1 }
    }
}

// ============================================================ 1. each view as the app builds it
print("the views, as the app builds them:")
for k in Kind.allCases {
    let v = k.make()
    check("\(type(of: v))() is wired to take her taps", tapViewWiringProblem(v) == nil, tapViewWiringProblem(v) ?? "")
    check("...the whole bar's height, 988 pt until sized; no timer before play()", v.frame.size == NSSize(width: 988, height: 30) && !v.isPlaying && v.frameInterval == nil)
    var tapped = 0
    v.onTap = { tapped += 1 }
    _ = v.target?.perform(v.action, with: v)
    check("...a tap reaches onTap", tapped == 1)
}

// ============================================================ 2. the timelines on a virtual clock
print("\nthe timelines (virtual clock, 60 fps):")
for k in Kind.allCases {
    print(" \(k.title), \(k.length) s:")
    let r = Rig(k); r.play()
    check("a 60 fps timer while it plays", r.view.isPlaying && abs((r.view.frameInterval ?? 0) - 1.0 / 60) < 1e-9)
    r.run(until: k.length + 1)
    let got = r.completions.first ?? -1
    check("done exactly once, at \(k.length) s, and the timer is gone", r.completions.count == 1 && got >= k.length - 1e-9 && got < k.length + 1.0 / 60 + 1e-9 && !r.view.isPlaying,
          String(format: "(done %d time(s), at %.3f s)", r.completions.count, got))
    switch k {
    case .surge:
        check("one FIRM haptic, at the zap", r.haptics.count == 1 && r.haptics[0].0 && abs(r.haptics[0].1 - PowerSurgeTimeline.zap) < 1.0 / 60 + 1e-9,
              String(format: "(%d, at %.3f s)", r.haptics.count, r.haptics.first?.1 ?? -1))
        let j = (r.view as! PowerSurgeScene).timeline.joltAt
        check("the bolt reaches the mug in the middle between the zap and the battery", j > PowerSurgeTimeline.zap && j < PowerSurgeTimeline.zapArrive, String(format: "(%.3f s)", j))
    case .full:
        check("one light haptic, as the last segment lights", r.haptics.count == 1 && !r.haptics[0].0, "(\(r.haptics.count))")
    case .codeBlue:
        check("one light haptic, when the cable runs out", r.haptics.count == 1 && !r.haptics[0].0 && abs(r.haptics[0].1 - CodeBlueCableTimeline.yank) < 1.0 / 60 + 1e-9)
        check("EXACTLY 5 s", CodeBlueCableScene.length == 5.0)
    }
    // late, uneven frames
    let busy = Rig(k); busy.play()
    busy.run(until: k.length + 1, jitter: { n in n % 7 == 3 ? 0.21 : (n % 5 == 0 ? 0.04 : 0) })
    check("with late, uneven frames: done once, the same haptics", busy.completions.count == 1 && busy.haptics.count == r.haptics.count && !busy.view.isPlaying)
    // after the end
    r.clock += 5; r.view.tick()
    check("a stray tick after the end does nothing", r.completions.count == 1 && r.haptics.count == busy.haptics.count)
    // stop(): halfway through, before any haptic for the surge too
    let s = Rig(k); s.play(); s.run(until: k == .surge ? 0.2 : k.length / 2)
    let hs = s.haptics.count
    s.view.stop()
    check("stop() halfway: the timer is gone at once", !s.view.isPlaying && s.view.frameInterval == nil)
    s.run(until: k.length + 2)
    check("...no done and no haptic after it", s.completions.isEmpty && s.haptics.count == hs)
    // again
    let a = Rig(k); a.play(); a.run(until: k.length + 0.5); a.play(); a.run(until: k.length + 0.5)
    check("it can play again from the start (done once per play)", a.completions.count == 2)
    check("the log: transitions only", r.logs.count <= 3 && r.logs.allSatisfy { !$0.isEmpty }, "\(r.logs)")
}

// ============================================================ 3. the layout fits, whatever width the bar gives
print("\nthe layout:")
for w in [988, 572, 1000] as [CGFloat] {
    let br = PowerSurgeArt.batteryRect(width: w)
    let labelEnd = br.maxX + 12 + PowerMomentArt.textWidth("⚡ Charging  100%", size: 13)
    let mug = PowerSurgeArt.mugFeet(width: w).x
    check("at \(Int(w)) pt, the surge: the label clears the mug, the socket is on the bar", labelEnd < mug - 16 && PowerSurgeArt.socketX(width: w) + 7 < w - 20,
          String(format: "(label to %.0f, mug from %.0f)", labelEnd, mug - 16))
    let L = FullChargeArt.layout(width: w)
    check("at \(Int(w)) pt, full charge: the group is centred and inside the bar", L.mugFeet.x - 20 > 0 && L.labelX + L.labelWidth < w - 10,
          String(format: "(x %.0f-%.0f)", L.mugFeet.x - 20, L.labelX + L.labelWidth))
    let cb = CodeBlueCableArt.batteryRect(width: w)
    let bubbleEnd = cb.maxX + 9 + PowerMomentArt.textWidth(CodeBlueCableArt.bubbleText, size: CodeBlueCableArt.bubbleSize) + 14
    check("at \(Int(w)) pt, code blue: the battery and its bubble fit", bubbleEnd < w - 20, String(format: "(to %.0f)", bubbleEnd))
}
do {
    // the doctor runs left all the way to her stop, then is yanked back and strains; her plug ends short of the socket
    var x = CGFloat.infinity, monotone = true
    for i in 0...Int(CodeBlueCableTimeline.yank * 60) {
        let nx = CodeBlueCableArt.doctorX(Double(i) / 60, width: 988)
        if nx > x + 1e-6 { monotone = false }
        x = nx
    }
    let hand = CodeBlueCableArt.hand(4.5, width: 988)
    let gap = hand.x - 4.8 - CodeBlueCableArt.socket.maxX
    check("the doctor runs only left until the cable runs out, then strains short of the socket", monotone && gap > 8 && gap < 40,
          String(format: "(her plug's prongs %.0f pt from the socket at the end)", gap))
    let speed = (988 + 16 - CodeBlueCableArt.stopX) / CGFloat(CodeBlueCableTimeline.yank - CodeBlueCableTimeline.enter)
    print(String(format: "  her sprint: %.0f pt/s at 988 pt, %.0f pt/s at 572", speed, (572 + 16 - CodeBlueCableArt.stopX) / CGFloat(CodeBlueCableTimeline.yank - CodeBlueCableTimeline.enter)))
}

// ============================================================ 4. full resolution, both hosts, and a frame's cost
func viewPixels(_ v: NSView, width W: CGFloat, flipped: Bool, scale: CGFloat = 2) -> NSBitmapImageRep {
    let (b, bg) = newSheet(Int(W * scale), Int(H * scale))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
    drawTopDown(bg, origin: .zero, scale: scale, height: H, flipped: flipped) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        v.draw(v.bounds)
    }
    NSGraphicsContext.restoreGraphicsState()
    return b
}
func frame(_ k: Kind, _ t: Double, width W: CGFloat = 988, seed: UInt64 = 11, percent: Int? = nil) -> PowerMomentView {
    let r = Rig(k, width: W, seed: seed, percent: percent ?? (k == .codeBlue ? 4 : nil))
    r.play(); r.run(until: t)
    return r.view
}
// full resolution: nothing is cached, every frame is drawn live at the context's pixels. Proof: a view that drew a frame
// through a context that reports 1x first (where a cache would be cut at 1x) draws the next frame at 2x exactly like a
// view that never saw 1x, and that 2x frame carries real 2x detail (it is far from the 1x frame blown up).
print("\nfull resolution (the Touch Bar is 2x; its context can report 1x):")
for k in Kind.allCases {
    let t: Double = k == .surge ? 0.55 : (k == .full ? 1.3 : 1.5)
    let a = frame(k, t)
    let oneX = viewPixels(a, width: 988, flipped: true, scale: 1)
    let after = viewPixels(a, width: 988, flipped: true)
    let fresh = viewPixels(frame(k, t), width: 988, flipped: true)
    let (up, ug) = newSheet(988 * 2, 60)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ug
    ug.cgContext.interpolationQuality = .high
    ug.cgContext.draw(oneX.cgImage!, in: CGRect(x: 0, y: 0, width: 988 * 2, height: 60))
    NSGraphicsContext.restoreGraphicsState()
    let same = meanDiff(after, fresh), detail = meanDiff(fresh, up)
    check("\(k.rawValue): after a 1x frame, the 2x frame is the same as one that never saw 1x, with real 2x detail",
          same == 0 && detail > 0.5 && after.pixelsWide == 2 * 988,
          String(format: "(difference %.4f; vs the 1x frame blown up %.2f / 255)", same, detail))
}

print("\nhosts and cost:")
for k in Kind.allCases {
    var worst = 0.0, apart = 999.0
    for f in [0.2, 0.35, 0.5, 0.65, 0.8] {
        let v = frame(k, k.length * f)
        let a = viewPixels(v, width: 988, flipped: false), b = viewPixels(v, width: 988, flipped: true)
        worst = max(worst, meanDiff(a, b))
        let (fl, fg) = newSheet(988 * 2, 60)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
        fg.cgContext.translateBy(x: 0, y: 60); fg.cgContext.scaleBy(x: 1, y: -1)
        fg.cgContext.draw(b.cgImage!, in: CGRect(x: 0, y: 0, width: 988 * 2, height: 60))
        NSGraphicsContext.restoreGraphicsState()
        apart = min(apart, meanDiff(b, fl))
    }
    check("\(k.rawValue): the same picture on a bottom-up and a top-down host", worst < 0.5,
          String(format: "(worst mean difference %.4f / 255; upside down would be %.1f)", worst, apart))
    // the busiest moment
    let busiest: Double = k == .surge ? 0.55 : (k == .full ? 1.3 : 1.5)
    let v = frame(k, busiest)
    let (_, g) = newSheet(988 * 2, 60)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    // the median frame (like drawcost.swift), so another process waking up does not count as the moment's cost
    var each: [Double] = []
    for _ in 0..<150 {
        let t0 = CACurrentMediaTime()
        drawTopDown(g, origin: .zero, scale: 2, height: H) { v.draw(v.bounds) }
        each.append((CACurrentMediaTime() - t0) * 1000)
    }
    NSGraphicsContext.restoreGraphicsState()
    let ms = each.sorted()[each.count / 2]
    // the bar's way
    let lv = frame(k, busiest)
    let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 988, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 988, height: 30)); root.wantsLayer = true
    win.contentView = root
    lv.frame = root.bounds; root.addSubview(lv)
    win.orderFrontRegardless()
    lv.needsDisplay = true; lv.displayIfNeeded(); CATransaction.flush()
    var times: [Double] = []
    for _ in 0..<40 {
        lv.needsDisplay = true
        let t0 = CACurrentMediaTime()
        lv.displayIfNeeded(); CATransaction.flush()
        times.append((CACurrentMediaTime() - t0) * 1000)
    }
    times.sort()
    win.orderOut(nil)
    let med = times[times.count / 2]
    print(String(format: "  %@ at its busiest (%.2f s): median %.2f ms at 2x (~%.1f%% of a core at 60 fps); layer-backed window (%.0fx) median %.2f ms (~%.1f%%), worst %.2f ms",
                 k.rawValue, busiest, ms, ms * 60 / 10, win.backingScaleFactor, med, med * 60 / 10, times.last!))
    check("\(k.rawValue): a frame costs under the ~5 ms a 60 fps frame may (16.7 ms there), both ways", ms < 5 && med < 5)
}

// ============================================================ 5. stills at real size (2x pixels, magnified 3x nearest-neighbour)
let shots: [Kind: [(String, Double)]] = [
    .surge: [("0.20 s  the plug slides in from the right end", 0.2), ("0.42 s  ZAP: the bolt leaves the plug, a flash", 0.42),
             ("0.50 s  ...through the mug in the middle (jolted)", 0.5), ("0.62 s  it reaches the battery; sparks", 0.62),
             ("0.90 s  steam on end, the battery filling", 0.9), ("1.50 s  a grin and a hop; ⚡ Charging", 1.5),
             ("2.30 s  charged up, a light runs across the battery", 2.3), ("2.85 s  fading out", 2.85)],
    .full: [("0.20 s  four segments...", 0.2), ("0.40 s  ...the fifth pops in, a green wave down the bar", 0.4),
            ("0.75 s  out come the arms (hop)", 0.75), ("1.27 s  FLEX (biceps pump, sparkles)", 1.27),
            ("1.87 s  flex with a wink", 1.87), ("2.47 s  flex", 2.47), ("3.30 s  fading out", 3.3)],
    .codeBlue: [("0.30 s  code blue: the alarm, the battery blinking red, \"Plug me in!\"", 0.3), ("0.70 s  the doctor sprints in from the right with the cable", 0.7),
                ("1.60 s  sweating, the cable trailing", 1.6), ("2.80 s  nearly there...", 2.8),
                ("3.62 s  YANK: the cable runs out", 3.62), ("4.30 s  straining, a hand's width short", 4.3), ("4.85 s  fading out (exactly 5 s)", 4.85)],
]
func sheet(_ k: Kind, width W: CGFloat, _ out: String) {
    let list = shots[k]!
    let mag: CGFloat = 3, rowH = H * 2 * mag + 30
    let (rep, g) = newSheet(Int(W * 2 * mag) + 40, Int(rowH * CGFloat(list.count)) + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    for (i, s) in list.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - CGFloat(i + 1) * rowH
        label(s.0, 20, y0 + H * 2 * mag + 6, size: 16)
        g.cgContext.draw(viewPixels(frame(k, s.1, width: W), width: W, flipped: true).cgImage!, in: CGRect(x: 20, y: y0, width: W * 2 * mag, height: H * 2 * mag))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, out)
}
for k in Kind.allCases {
    sheet(k, width: 988, path(k.rawValue))
    sheet(k, width: 572, path(k.rawValue + "-572"))
}

// the whole bar at the Touch Bar's own pixels (2x), unmagnified: one frame of each
do {
    let ts: [(Kind, Double)] = [(.surge, 0.5), (.surge, 1.5), (.full, 1.27), (.codeBlue, 1.6), (.codeBlue, 4.3)]
    let (real, rg) = newSheet(988 * 2 + 20, Int(H * 2 + 10) * ts.count + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = rg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: real.pixelsWide, height: real.pixelsHigh).fill()
    for (i, s) in ts.enumerated() {
        rg.cgContext.draw(viewPixels(frame(s.0, s.1), width: 988, flipped: true).cgImage!,
                          in: CGRect(x: 10, y: CGFloat(real.pixelsHigh) - 10 - CGFloat(i + 1) * (H * 2 + 10), width: 988 * 2, height: H * 2))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(real, path("real"))
}

// close-ups (2x pixels magnified 6x)
do {
    let L = FullChargeArt.layout(width: 988)
    let cs: [(String, Kind, Double, CGFloat, CGFloat)] = [
        ("surge: jolted", .surge, 0.52, 494, 60), ("surge: grin", .surge, 1.45, 494, 60), ("surge: battery", .surge, 1.5, 60, 110),
        ("full: flex", .full, 1.27, L.mugFeet.x + 20, 110), ("full: wink", .full, 1.87, L.mugFeet.x - 4, 60),
        ("code blue: running", .codeBlue, 2.6, CodeBlueCableArt.doctorX(2.6, width: 988) + 10, 70),
        ("code blue: short!", .codeBlue, 4.3, 70, 140)]
    let zoom: CGFloat = 6
    let (close, cg) = newSheet(Int(cs.map { $0.4 * 2 * zoom + 16 }.reduce(16, +)), Int(H * 2 * zoom) + 40)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = cg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: close.pixelsWide, height: close.pixelsHigh).fill()
    cg.cgContext.interpolationQuality = .none
    var ox: CGFloat = 16
    for c in cs {
        let full = viewPixels(frame(c.1, c.2), width: 988, flipped: true)
        let crop = full.cgImage!.cropping(to: CGRect(x: max(0, c.3 - c.4 / 2) * 2, y: 0, width: c.4 * 2, height: H * 2))!
        cg.cgContext.draw(crop, in: CGRect(x: ox, y: 10, width: c.4 * 2 * zoom, height: H * 2 * zoom))
        label(c.0, ox, H * 2 * zoom + 16, size: 16)
        ox += c.4 * 2 * zoom + 16
    }
    NSGraphicsContext.restoreGraphicsState()
    save(close, path("close"))
}

// ============================================================ 6. a GIF of each (real 2x pixels)
// The clock runs at 60 fps; a GIF cannot hold 60 fps (browsers slow delays under 0.02 s), so every second frame goes in.
var gifInfo: [String] = []
for k in Kind.allCases {
    let r = Rig(k, seed: 11, percent: k == .codeBlue ? 4 : nil); r.play()
    var frames: [CGImage] = []
    var n = 0
    while r.view.isPlaying {
        r.clock += 1.0 / 60; r.view.tick()
        if n % 2 == 1 || !r.view.isPlaying { frames.append(viewPixels(r.view, width: 988, flipped: true).cgImage!) }
        n += 1
    }
    let out = path(k.rawValue, "gif")
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / 30]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
    gifInfo.append("\(k.rawValue) \(frames.count) frames")
}
print("\nGIFs: " + gifInfo.joined(separator: ", "))

print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote \(outPath.replacingOccurrences(of: ".png", with: "-<surge|full|codeBlue>[-572].png")), -real.png, -close.png and a GIF of each")
if failures > 0 { exit(1) }
