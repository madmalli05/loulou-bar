import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared

// The mode transition, both styles, rendered offscreen: every 60 fps frame at real pixels (magnified for the eye),
// the bar around it (books -> globe), GIFs in real time and in slow motion, both hosts, the frame cost, and the
// view's clock in virtual time (one completion, on time, no timer left behind).
//   bash tools/preview.sh transition out.png      writes out-ecg.png, out-neuron.png, out-*.gif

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
func writeGIF(_ frames: [CGImage], delay: Double, to path: String) {
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: delay]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
}
var failures = 0
func check(_ what: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok  " : "FAIL") \(what) \(detail)")
    if !ok { failures += 1 }
}

let W = ModeTransitionView.preferredWidth, H: CGFloat = 30
let outPath = CommandLine.arguments[1]
let fps = 60.0
let frameCount = Int((ModeTransitionView.duration * fps).rounded())          // 24 frames at 0.4 s
func moment(_ i: Int) -> CGFloat { CGFloat(Double(i) / fps / ModeTransitionView.duration) }

func view(_ style: ModeTransitionArt.Style, _ p: CGFloat) -> ModeTransitionView {
    let v = ModeTransitionView(); v.style = style; v.frozen = p; return v
}
/// The view at 2x (the bar's real pixels), through a top-down or a bottom-up host.
func pixels(_ v: NSView, flipped: Bool = true, width: CGFloat = W) -> NSBitmapImageRep {
    let (b, bg) = newSheet(Int(width * 2), Int(H * 2))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
    drawTopDown(bg, origin: .zero, scale: 2, height: H, flipped: flipped) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: width, height: H).fill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: width, height: H)).addClip()        // the real view clips to its bounds
        v.draw(v.bounds)
    }
    NSGraphicsContext.restoreGraphicsState()
    return b
}
func meanDiff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
    var total = 0.0; let n = a.bytesPerRow * a.pixelsHigh
    for k in 0..<n { total += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
    return total / Double(n)
}
/// Brightness of a frame: mean over all pixels (0...255), the share of pixels lit at all, and lit pixels in the top and
/// bottom 6pt bands left of the right-hand 60pt (row 0 of a bitmap is its TOP, so this tells up from down; the neuron's
/// terminal at the right end is up-down symmetric, so it is left out of that count).
func light(_ r: NSBitmapImageRep) -> (mean: Double, lit: Double, above: Int, below: Int) {
    var sum = 0.0, lit = 0, above = 0, below = 0
    for y in 0..<r.pixelsHigh {
        for x in 0..<r.pixelsWide {
            let p = r.bitmapData! + y * r.bytesPerRow + x * 4
            let v = max(Double(p[0]), Double(p[1]), Double(p[2]))
            sum += v
            if v > 24 { lit += 1; if x < r.pixelsWide - 120 { if y < 12 { above += 1 } else if y >= r.pixelsHigh - 12 { below += 1 } } }
        }
    }
    let n = Double(r.pixelsWide * r.pixelsHigh)
    return (sum / n, Double(lit) / n, above, below)
}

// ---- 1. every frame the bar will show, at its real pixels, magnified 2x with nearest-neighbour for the eye
for style in ModeTransitionArt.Style.allCases {
    let mag: CGFloat = 2
    let rowH = H * 2 * mag + 26
    let shown = Array(stride(from: 1, through: frameCount, by: 2))
    let (rep, g) = newSheet(Int(W * 2 * mag) + 40, Int(rowH * CGFloat(shown.count)) + 20)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    for (row, i) in shown.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - 10 - CGFloat(row + 1) * rowH
        let px = pixels(view(style, moment(i)))
        g.cgContext.draw(px.cgImage!, in: CGRect(x: 20, y: y0, width: W * 2 * mag, height: H * 2 * mag))
        label(String(format: "%@  frame %d of %d  (%.0f ms)", style.rawValue, i, frameCount, Double(i) / fps * 1000), 20, y0 + H * 2 * mag + 5)
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, outPath.replacingOccurrences(of: ".png", with: "-\(style.rawValue).png"))
}

// ---- 2. the bar around it: books (the pomodoro) -> transition -> globe (power + sky), at the bar's real pixels
let strip: CGFloat = 190, gapS: CGFloat = 8, barShown: CGFloat = 800
let pomodoro = PomodoroEngine()                                     // the view holds its engine weakly
let fromBar: PomodoroView = {
    let v = PomodoroView(); v.frame = NSRect(x: 0, y: 0, width: 330, height: 28); v.engine = pomodoro
    v.mascot.schedule = { _, _ in }
    var pose = MascotPose(); pose.mood = .happy
    v.mascot.frozenPose = pose
    return v
}()
let power: PowerMonitorView = {
    let v = PowerMonitorView(); v.frame = NSRect(x: 0, y: 0, width: PowerMonitorView.preferredWidth, height: H)
    v.power = PowerState(percent: 100, onAC: true, charging: false, minutesRemaining: nil)
    var t = 0.0; while t < 3 { v.step(1.0 / 30); t += 1.0 / 30 }
    return v
}()
let sky: SkyView = { let v = SkyView(); v.frame = NSRect(x: 0, y: 0, width: SkyView.preferredWidth, height: H); return v }()

enum Content { case from, transition(ModeTransitionView), to }
func bar(_ c: Content, scale sc: CGFloat = 2) -> CGImage {
    let (rep, g) = newSheet(Int(barShown * sc), Int(H * sc))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    drawTopDown(g, origin: .zero, scale: sc, height: H) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: barShown, height: H).fill()
        // the mode slide (a sketch of it: it is an NSScrubber and does not draw offscreen), 190pt of 42pt cells:
        // 📚 selected before, then slid along one cell with 🌍 selected
        let after = { if case .to = c { return true } else { return false } }()
        let modes = after ? ["📅", "💊", "🧪", "🌍", "🎮"] : ["📚", "📅", "💊", "🧪", "🌍"]
        let selected = after ? 3 : 0
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: strip, height: H)).addClip()
        for (i, m) in modes.enumerated() {
            let cell = NSRect(x: CGFloat(i) * 42 + 2, y: 0, width: 40, height: H)
            if i == selected { NSColor.white.withAlphaComponent(0.22).setFill(); NSBezierPath(roundedRect: cell, xRadius: 6, yRadius: 6).fill() }
            (m as NSString).draw(at: NSPoint(x: cell.minX + 8, y: 3), withAttributes: [.font: NSFont.systemFont(ofSize: 20)])
        }
        NSGraphicsContext.restoreGraphicsState()
        let ctx = NSGraphicsContext.current!.cgContext
        func place(_ v: NSView, _ x: CGFloat, _ y: CGFloat = 0) {
            ctx.saveGState(); ctx.translateBy(x: x, y: y)
            NSBezierPath(rect: v.bounds).addClip()
            v.draw(v.bounds)
            ctx.restoreGState()
        }
        let x0 = strip + gapS
        switch c {
        case .from: place(fromBar, x0, 1)
        case .transition(let t): place(t, x0)
        case .to:
            place(power, x0)
            place(sky, x0 + PowerMonitorView.preferredWidth + gapS)
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.cgImage!
}

for style in ModeTransitionArt.Style.allCases {
    // real time. A GIF counts in hundredths of a second and browsers slow anything under 2 to a crawl, so the real
    // 60 fps timeline is sampled at 50 fps (exact timing, 50 of the bar's 60 frames a second)
    var frames: [CGImage] = []
    for _ in 0..<25 { frames.append(bar(.from)) }
    for i in 0..<Int(ModeTransitionView.duration * 50) { frames.append(bar(.transition(view(style, CGFloat(Double(i) / 50 / ModeTransitionView.duration))))) }
    for _ in 0..<35 { frames.append(bar(.to)) }
    writeGIF(frames, delay: 0.02, to: outPath.replacingOccurrences(of: ".png", with: "-\(style.rawValue).gif"))
    // slow motion: every one of the bar's 60 fps frames, 5x slower
    frames = [bar(.from), bar(.from), bar(.from)]
    for i in 0...frameCount { frames.append(bar(.transition(view(style, moment(i))))) }
    frames += [bar(.to), bar(.to), bar(.to), bar(.to), bar(.to)]
    writeGIF(frames, delay: 5.0 / fps, to: outPath.replacingOccurrences(of: ".png", with: "-\(style.rawValue)-slow.gif"))
}
do {
    // one still of the bar mid-transition per style, for a quick look
    let mag: CGFloat = 1.5, rowH = H * 2 * mag + 26
    let picks: [(ModeTransitionArt.Style, Int)] = [(.ecg, 4), (.ecg, 10), (.ecg, 17), (.neuron, 6), (.neuron, 13), (.neuron, 19)]
    let (rep, g) = newSheet(Int(barShown * 2 * mag) + 40, Int(rowH * CGFloat(picks.count + 2)) + 20)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    let rows: [(String, CGImage)] = [("books, before the switch", bar(.from))]
        + picks.map { (String(format: "%@ at %.0f ms", $0.0.rawValue, Double($0.1) / fps * 1000), bar(.transition(view($0.0, moment($0.1))))) }
        + [("globe, after it", bar(.to))]
    for (row, r) in rows.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - 10 - CGFloat(row + 1) * rowH
        g.cgContext.draw(r.1, in: CGRect(x: 20, y: y0, width: barShown * 2 * mag, height: H * 2 * mag))
        label(r.0, 20, y0 + H * 2 * mag + 5)
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, outPath)
}

// ---- 3. checks: both hosts, up is up, starts and ends on black, no jolt, frame cost
for style in ModeTransitionArt.Style.allCases {
    print("\(style):")
    var worst = 0.0
    for p: CGFloat in [0.1, 0.3, 0.5, 0.62, 0.8, 0.9] {
        let v = view(style, p)
        worst = max(worst, meanDiff(pixels(v, flipped: false), pixels(v, flipped: true)))
    }
    check("the same picture through a bottom-up and a top-down host", worst < 0.01, String(format: "(worst mean difference %.4f / 255)", worst))
    let curve = (0...frameCount).map { light(pixels(view(style, moment($0)))) }
    // up is up: the R spike (ecg) and the leaps over the sheaths (neuron) reach into the top band; nothing that tall goes down
    let up = curve.map { $0.above }.reduce(0, +), down = curve.map { $0.below }.reduce(0, +)
    check("the spike / the leap goes UP (top 6pt lit, bottom 6pt much less)", up > 3 * max(1, down), "(\(up) lit pixels in the top band over all frames, \(down) in the bottom)")
    check("frame 0 and the last frame are black (it starts and ends on nothing)", curve.first!.lit == 0 && curve.last!.lit == 0)
    // a frame is 1/60 s whatever the length, so a shorter transition moves further in each one: the limits for one
    // frame scale with it (they were set at 0.4 s; at 0.32 s each frame covers 25% more of the animation)
    let perFrame = 0.4 / ModeTransitionView.duration
    check("the first frame is quiet (nothing jarring appears at once)", curve[1].lit < 0.05 * perFrame,
          String(format: "(%.1f%% of pixels lit, limit %.1f%%)", curve[1].lit * 100, 5 * perFrame))
    let jolts = zip(curve, curve.dropFirst()).map { abs($0.1.mean - $0.0.mean) }
    let peak = curve.map { $0.mean }.max()!
    check("no frame jumps in brightness (under a third of the peak, per 0.4 s of animation)", jolts.max()! < peak / 3 * perFrame,
          String(format: "(largest change %.2f between frames, peak %.2f, in mean / 255)", jolts.max()!, peak))
    print("  brightness by frame: " + curve.map { String(format: "%.1f", $0.mean) }.joined(separator: " "))
    // cost: every frame of the transition drawn at 2x, many times
    let (_, g) = newSheet(Int(W * 2), Int(H * 2))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    let views = (0...frameCount).map { view(style, moment($0)) }
    let rounds = 20
    let t0 = CFAbsoluteTimeGetCurrent()
    for _ in 0..<rounds { for v in views { drawTopDown(g, origin: .zero, scale: 2, height: H) { v.draw(v.bounds) } } }
    let ms = (CFAbsoluteTimeGetCurrent() - t0) / Double(rounds * views.count) * 1000
    NSGraphicsContext.restoreGraphicsState()
    check("a frame is cheap", ms < 4, String(format: "(%.2f ms a frame = %.0f%% of a core for the %.1f s it plays, nothing before or after)",
                                                  ms, ms * fps / 10, ModeTransitionView.duration))
}

// ---- 4. the view's own clock, in virtual time: one completion, on time, and no timer afterwards
print("timeline:")
do {
    var now = 100.0
    let v = ModeTransitionView(); v.frame = NSRect(x: 0, y: 0, width: W, height: H); v.clock = { now }
    var calls: [Double] = []
    v.play { calls.append(now) }
    check("playing: it has a frame timer", v.isPlaying)
    var ticks = 0, drawn = 0
    while now < 101 {
        now += 1 / fps
        if v.isPlaying { ticks += 1; v.tick(); if v.isPlaying { _ = pixels(v); drawn += 1 } }          // the bar redraws after each tick
    }
    check("the completion is called exactly once", calls.count == 1)
    let at = (calls.first ?? 0) - 100
    check("... at the end, within a frame", at >= ModeTransitionView.duration - 0.002 && at < ModeTransitionView.duration + 1 / fps + 1e-9, String(format: "(at %.3f s, after %d ticks, %d frames drawn)", at, ticks, drawn))
    check("afterwards: no timer, nothing drawn", !v.isPlaying && light(pixels(v)).lit == 0)
    v.tick(); v.tick()
    check("stray ticks after the end do nothing", calls.count == 1)

    // she switches again: cancel, or a new play() replaces the old one; only the newest completion ever runs
    var a = 0, b = 0
    now = 200
    v.play { a += 1 }
    now += 0.2; v.tick()
    v.cancel()
    check("cancelled half way: no completion, no timer", a == 0 && !v.isPlaying)
    v.play { a += 1 }
    now += 0.2; v.tick()
    v.play { b += 1 }
    while now < 201 { now += 1 / fps; v.tick() }
    check("a play() over a playing one: the first never completes, the second does once", a == 0 && b == 1 && !v.isPlaying)
}

print(failures == 0 ? "\nTRANSITION OK" : "\n\(failures) CHECK(S) FAILED")
print("wrote \(outPath), -ecg.png, -neuron.png, -ecg.gif, -neuron.gif, -ecg-slow.gif, -neuron-slow.gif")
