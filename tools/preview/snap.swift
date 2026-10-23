import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// The screenshot moment (src/MomentSnap.swift), proved offscreen: the view exactly as the app builds it (`SnapScene()`)
// and its wiring; the timeline on a virtual clock (one firm haptic at the flash, done exactly once at the right time
// with the screenshot early / on time / late / never, nothing after stop(), no timer before play() or after the end);
// the screenshot cut ONCE to the photo's pixels (aspect-filled, the middle kept); both hosts; a frame's cost (bitmap and
// a layer-backed window); stills of every phase at real size at 988 and 572 pt; close-ups; a GIF.
//   bash tools/preview.sh snap /path/out.png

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

// ============================================================ a real-looking screenshot: a desktop with windows
/// Her screen, as macOS would save it (2880 x 1800 px, a 13" Retina): a sunset wallpaper, the menu bar, a lecture in a
/// dark window (a big red heart diagram), notes in a light one, the dock.
func fakeScreenshot(w: Int = 2880, h: Int = 1800) -> CGImage {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let W = CGFloat(w), Hh = CGFloat(h)
    // CG is bottom-up here: y = 0 is the bottom of her screen
    let sky = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [
        CGColor(srgbRed: 0.98, green: 0.62, blue: 0.40, alpha: 1), CGColor(srgbRed: 0.85, green: 0.42, blue: 0.62, alpha: 1),
        CGColor(srgbRed: 0.30, green: 0.22, blue: 0.62, alpha: 1)] as CFArray, locations: [0, 0.45, 1])!
    ctx.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: Hh), options: [])
    // the menu bar
    ctx.setFillColor(CGColor(gray: 0.95, alpha: 0.85)); ctx.fill(CGRect(x: 0, y: Hh - 50, width: W, height: 50))
    ctx.setFillColor(CGColor(gray: 0.2, alpha: 1))
    for (i, x) in [40.0, 140, 260, 380, 500].enumerated() { ctx.fill(CGRect(x: x, y: Hh - 33, width: i == 0 ? 40 : 90, height: 16)) }
    // a light notes window on the left
    func window(_ r: CGRect, dark: Bool) {
        ctx.setShadow(offset: CGSize(width: 0, height: -20), blur: 60, color: CGColor(gray: 0, alpha: 0.45))
        ctx.setFillColor(dark ? CGColor(srgbRed: 0.13, green: 0.13, blue: 0.16, alpha: 1) : CGColor(gray: 0.99, alpha: 1))
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: 22, cornerHeight: 22, transform: nil)); ctx.fillPath()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        ctx.setFillColor(dark ? CGColor(srgbRed: 0.20, green: 0.20, blue: 0.24, alpha: 1) : CGColor(gray: 0.92, alpha: 1))
        ctx.fill(CGRect(x: r.minX, y: r.maxY - 70, width: r.width, height: 50))
        for (i, c) in [CGColor(srgbRed: 1, green: 0.37, blue: 0.34, alpha: 1), CGColor(srgbRed: 1, green: 0.74, blue: 0.18, alpha: 1),
                       CGColor(srgbRed: 0.16, green: 0.79, blue: 0.25, alpha: 1)].enumerated() {
            ctx.setFillColor(c); ctx.fillEllipse(in: CGRect(x: r.minX + 26 + CGFloat(i) * 40, y: r.maxY - 46, width: 24, height: 24))
        }
    }
    let notes = CGRect(x: 160, y: 300, width: 1050, height: 1200)
    window(notes, dark: false)
    ctx.setFillColor(CGColor(gray: 0.15, alpha: 1)); ctx.fill(CGRect(x: notes.minX + 70, y: notes.maxY - 170, width: 520, height: 46))
    for i in 0..<14 {
        ctx.setFillColor(CGColor(gray: 0.55, alpha: 1))
        ctx.fill(CGRect(x: notes.minX + 70, y: notes.maxY - 260 - CGFloat(i) * 62, width: CGFloat([820, 760, 880, 640, 800, 700, 860][i % 7]), height: 22))
    }
    // a dark lecture window on the right with a big red heart diagram
    let slides = CGRect(x: 1320, y: 260, width: 1420, height: 1260)
    window(slides, dark: true)
    ctx.setFillColor(CGColor(gray: 0.95, alpha: 1)); ctx.fill(CGRect(x: slides.minX + 80, y: slides.maxY - 180, width: 700, height: 56))
    let c = CGPoint(x: slides.midX, y: slides.midY - 60)
    ctx.setFillColor(CGColor(srgbRed: 0.92, green: 0.20, blue: 0.30, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: c.x - 330, y: c.y - 60, width: 360, height: 360))
    ctx.fillEllipse(in: CGRect(x: c.x - 30, y: c.y - 60, width: 360, height: 360))
    ctx.move(to: CGPoint(x: c.x - 320, y: c.y + 60)); ctx.addLine(to: CGPoint(x: c.x + 320, y: c.y + 60)); ctx.addLine(to: CGPoint(x: c.x, y: c.y - 400)); ctx.fillPath()
    ctx.setStrokeColor(CGColor(srgbRed: 0.35, green: 0.65, blue: 1, alpha: 1)); ctx.setLineWidth(40)
    ctx.move(to: CGPoint(x: c.x - 80, y: c.y + 230)); ctx.addCurve(to: CGPoint(x: c.x - 160, y: c.y + 470), control1: CGPoint(x: c.x - 90, y: c.y + 330), control2: CGPoint(x: c.x - 200, y: c.y + 380)); ctx.strokePath()
    // the dock
    ctx.setFillColor(CGColor(gray: 1, alpha: 0.35))
    let dock = CGRect(x: W / 2 - 620, y: 18, width: 1240, height: 150)
    ctx.addPath(CGPath(roundedRect: dock, cornerWidth: 40, cornerHeight: 40, transform: nil)); ctx.fillPath()
    let icons: [CGColor] = [CGColor(srgbRed: 0.2, green: 0.5, blue: 1, alpha: 1), CGColor(srgbRed: 1, green: 0.8, blue: 0.2, alpha: 1),
                            CGColor(srgbRed: 0.3, green: 0.85, blue: 0.4, alpha: 1), CGColor(srgbRed: 1, green: 0.35, blue: 0.4, alpha: 1),
                            CGColor(srgbRed: 0.7, green: 0.45, blue: 1, alpha: 1), CGColor(gray: 0.9, alpha: 1)]
    for i in 0..<10 {
        ctx.setFillColor(icons[i % icons.count])
        ctx.addPath(CGPath(roundedRect: CGRect(x: dock.minX + 30 + CGFloat(i) * 120, y: dock.minY + 22, width: 104, height: 104), cornerWidth: 24, cornerHeight: 24, transform: nil))
        ctx.fillPath()
    }
    return ctx.makeImage()!
}

// ============================================================ the rig: a SnapScene on a virtual clock
final class Rig {
    var clock: CFTimeInterval = 100
    let view: SnapScene
    var completions: [Double] = []
    var haptics: [(Bool, Double)] = []
    var logs: [String] = []
    var started: CFTimeInterval = 100
    init(width: CGFloat = 988, seed: UInt64 = 7) {
        view = SnapScene()
        view.frame = NSRect(x: 0, y: 0, width: width, height: H)
        view.now = { [unowned self] in self.clock }
        view.random = seeded(seed)
        var comps = DateComponents(); comps.year = 2026; comps.month = 10; comps.day = 22; comps.hour = 22; comps.minute = 41
        let d = Calendar.current.date(from: comps)!
        view.date = { d }
        view.log = { [unowned self] in self.logs.append($0) }
        view.onHaptic = { [unowned self] firm in self.haptics.append((firm, self.clock - self.started)) }
    }
    var t: Double { clock - started }
    func play() { started = clock; view.play { [unowned self] in self.completions.append(self.clock - self.started) } }
    /// Runs frames until `t`; `at` hands the screenshot over when the clock passes it.
    func run(until end: Double, fps: Double = 30, image: CGImage? = nil, at: Double? = nil, jitter: ((Int) -> Double)? = nil) {
        var n = 0
        var given = false
        while clock - started < end {
            clock += 1 / fps + (jitter?(n) ?? 0)
            if let at, !given, clock - started >= at { view.show(image: image); given = true }
            view.tick(); n += 1
        }
    }
}

let screenshot = fakeScreenshot()

// ============================================================ 1. the view as the app builds it
print("the view, as the app builds it (`SnapScene()`):")
do {
    let v = SnapScene()
    check("SnapScene() is wired to take her taps", tapViewWiringProblem(v) == nil, tapViewWiringProblem(v) ?? "")
    check("it is the whole bar's height, 988 pt wide until sized", v.frame.size == NSSize(width: 988, height: 30), "\(v.frame.size)")
    check("no timer before play()", !v.isPlaying && v.frameInterval == nil)
    var tapped = 0
    v.onTap = { tapped += 1 }
    _ = v.target?.perform(v.action, with: v)
    check("a tap reaches onTap (through the button's own action)", tapped == 1)
    check("it is a MomentScene", (v as NSView) is MomentView)
    print(String(format: "  developTime %.1f s, maxDuration %.1f s", SnapScene.developTime, SnapScene.maxDuration))
}

// ============================================================ 2. the timeline on a virtual clock
print("\nthe timeline (virtual clock, 30 fps):")
let afterImage = SnapTimeline.revealLength + SnapTimeline.holdLength + SnapTimeline.exitLength
func ends(_ r: Rig, at expected: Double, _ name: String) {
    let got = r.completions.first ?? -1
    check(name, r.completions.count == 1 && got >= expected - 1e-6 && got < expected + 1.0 / 30 + 1e-6 && !r.view.isPlaying,
          String(format: "(done %d time(s), at %.3f s, expected %.2f s; timer %@)", r.completions.count, got, expected, r.view.isPlaying ? "LEFT RUNNING" : "gone"))
}
do {
    // never: the selfie
    let never = Rig(); never.play()
    check("the flash: one firm haptic, at once", never.haptics.count == 1 && never.haptics[0].0 && never.haptics[0].1 == 0)
    check("a 30 fps timer while it plays", never.view.isPlaying && abs((never.view.frameInterval ?? 0) - 1.0 / 30) < 1e-9)
    never.run(until: SnapScene.maxDuration + 1)
    ends(never, at: SnapScene.maxDuration, "no screenshot ever: the selfie develops at developTime, done once at maxDuration")
    check("...and it was the selfie", never.view.timeline.picture == .selfie)
    check("...still just the one haptic", never.haptics.count == 1)

    // before play
    let early = Rig(); early.view.show(image: screenshot); early.play()
    early.run(until: 12)
    let earlyEnd = SnapTimeline.landAt + SnapTimeline.minDevelop + afterImage
    ends(early, at: earlyEnd, "screenshot before the flash: it still develops first, done once")
    check("...her screenshot, cut once to the photo's pixels", early.view.timeline.picture == .screenshot &&
          early.view.photo?.width == SnapArt.photoPixels.w && early.view.photo?.height == SnapArt.photoPixels.h,
          "(\(early.view.photo?.width ?? 0) x \(early.view.photo?.height ?? 0) px)")

    // on time (~5 s after the shot, as macOS does)
    let onTime = Rig(); onTime.play()
    onTime.run(until: 12, image: screenshot, at: 4.9)
    let at = onTime.view.timeline.imageCameAt ?? -1
    ends(onTime, at: at + afterImage, String(format: "screenshot at %.2f s (macOS's ~5 s): fades in then, done once %.1f s later", at, afterImage))

    // during the flight
    let flying = Rig(); flying.play()
    flying.run(until: 12, image: screenshot, at: 0.8)
    ends(flying, at: earlyEnd, "screenshot while the photo is still flying: it develops for a while first")

    // just before developTime / just after it
    let edge = Rig(); edge.play(); edge.run(until: 12, image: screenshot, at: SnapTimeline.developTime - 0.05)
    check("screenshot just before developTime: it is hers", edge.view.timeline.picture == .screenshot && edge.completions.count == 1)
    let late = Rig(); late.play(); late.run(until: 12, image: screenshot, at: 6.2)
    ends(late, at: SnapScene.maxDuration, "screenshot late (6.2 s): the selfie stays, done once at maxDuration")
    check("...the late one was not used, and the log says so", late.view.timeline.picture == .selfie && late.view.photo == nil &&
          late.logs.contains { $0.contains("too late") })

    // a second screenshot does not replace the first
    let twice = Rig(); twice.play(); twice.run(until: 3, image: screenshot, at: 1)
    let first = twice.view.photo
    twice.view.show(image: fakeScreenshot(w: 400, h: 300)); twice.run(until: 12)
    check("a second screenshot does not replace the first", twice.view.photo === first && twice.completions.count == 1)

    // late, uneven frames
    let busy = Rig(); busy.play()
    busy.run(until: 12, image: screenshot, at: 5.0, jitter: { n in n % 7 == 3 ? 0.21 : (n % 5 == 0 ? 0.04 : 0) })
    check("with late, uneven frames: done once, timer gone", busy.completions.count == 1 && !busy.view.isPlaying)

    // nothing after the end
    let frames = onTime.view.framesDrawn
    onTime.clock += 5; onTime.view.tick()
    check("a stray tick after the end does nothing", onTime.completions.count == 1 && onTime.haptics.count == 1 && !onTime.view.isPlaying)
    _ = frames

    // stop(): no done, no timer, nothing after it
    let s = Rig(); s.play(); s.run(until: 3.2)
    s.view.stop()
    let hapticsAtStop = s.haptics.count, tAtStop = s.view.timeline.t
    check("stop() halfway: the timer is gone at once", !s.view.isPlaying && s.view.frameInterval == nil)
    s.run(until: 14, image: screenshot, at: 4)
    check("...no done, no haptic, the clock does not move after it", s.completions.isEmpty && s.haptics.count == hapticsAtStop && s.view.timeline.t == tAtStop,
          String(format: "(t stays %.2f s)", s.view.timeline.t))
    s.view.stop()
    check("...and a second stop() is harmless", s.completions.isEmpty)

    // play again from the start
    let again = Rig(); again.play(); again.run(until: 12); again.play(); again.run(until: 12)
    check("it can play again from the start (done once per play)", again.completions.count == 2 && again.haptics.count == 2)

    // the log: transitions only, nothing about the screenshot's content
    let lines = onTime.logs
    check("the log: a handful of transitions, nothing per frame", lines.count <= 4 && lines.allSatisfy { $0.hasPrefix("snap: ") }, "\(lines)")
    let frameCount = Int((onTime.completions.first ?? 0) * 30)
    print(String(format: "  frames while it plays: ~%d (30 fps for %.1f s with her screenshot at 4.9 s), then none", frameCount, onTime.completions.first ?? 0))
}

// ============================================================ 3. the screenshot is cut once, aspect-filled, the middle kept
print("\nthe screenshot, cut once:")
do {
    // a wide test card: red outside the photo's aspect, green inside it -> no red may survive
    let tw = 1000, th = 300
    let target = CGFloat(SnapArt.photoPixels.w) / CGFloat(SnapArt.photoPixels.h)
    let keep = CGFloat(th) * target
    let ctx = CGContext(data: nil, width: tw, height: th, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: tw, height: th))
    ctx.setFillColor(CGColor(srgbRed: 0, green: 0.8, blue: 0, alpha: 1)); ctx.fill(CGRect(x: (CGFloat(tw) - keep) / 2 + 2, y: 0, width: keep - 4, height: CGFloat(th)))
    let card = ctx.makeImage()!
    let cut = SnapArt.cut(card)!
    let rep = NSBitmapImageRep(cgImage: cut)
    var red = 0
    for y in 0..<rep.pixelsHigh { for x in 1..<(rep.pixelsWide - 1) { if let c = rep.colorAt(x: x, y: y), c.redComponent > 0.5 { red += 1 } } }
    check("a wide image keeps its middle (aspect-fill, centre-crop)", red == 0 && rep.pixelsWide == SnapArt.photoPixels.w, "(\(red) red pixels inside)")
    let tall = SnapArt.cut(fakeScreenshot(w: 600, h: 1400))
    check("a tall one too, at the same pixels", tall?.width == SnapArt.photoPixels.w && tall?.height == SnapArt.photoPixels.h)
    // what it costs, once
    let big = fakeScreenshot(w: 5120, h: 3200)
    let t0 = CFAbsoluteTimeGetCurrent()
    let n = 5
    for _ in 0..<n { _ = SnapArt.cut(big) }
    let ms = (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1000
    check("a 5K screenshot is cut in well under a frame budget's worth of seconds", ms < 150, String(format: "(%.1f ms, once per screenshot)", ms))
}

// ============================================================ 4. both hosts, and a frame's cost
print("\nhosts and cost:")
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
func frame(_ t: Double, width W: CGFloat = 988, image at: Double? = 4.9, seed: UInt64 = 11) -> SnapScene {
    let r = Rig(width: W, seed: seed)
    if let at, at < 0 { r.view.show(image: screenshot) }
    r.play(); r.run(until: t, image: screenshot, at: at.flatMap { $0 >= 0 ? $0 : nil })
    return r.view
}
do {
    var worst = 0.0, flippedApart = 999.0
    for t in [0.05, 0.2, 0.7, 1.2, 3.0, 5.4, 6.4, 8.1] {
        let v = frame(t)
        let a = viewPixels(v, width: 988, flipped: false), b = viewPixels(v, width: 988, flipped: true)
        worst = max(worst, meanDiff(a, b))
        let (fl, fg) = newSheet(988 * 2, 60)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
        fg.cgContext.translateBy(x: 0, y: 60); fg.cgContext.scaleBy(x: 1, y: -1)
        fg.cgContext.draw(b.cgImage!, in: CGRect(x: 0, y: 0, width: 988 * 2, height: 60))
        NSGraphicsContext.restoreGraphicsState()
        if t >= 0.7 { flippedApart = min(flippedApart, meanDiff(b, fl)) }    // (the flash is white either way up)
    }
    check("the same picture on a bottom-up and a top-down host", worst < 0.5,
          String(format: "(worst mean difference %.4f / 255; upside down would be %.1f)", worst, flippedApart))

    // the busiest moment: the photo in flight over the afterimages; and the picture fading in with sparkles
    for (name, t) in [("the photo in flight", 0.75), ("her picture fading in", 5.4), ("held, sparkles", 6.5)] {
        let v = frame(t)
        let (_, g) = newSheet(988 * 2, 60)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        let n = 200, t0 = CFAbsoluteTimeGetCurrent()
        for _ in 0..<n { drawTopDown(g, origin: .zero, scale: 2, height: H) { v.draw(v.bounds) } }
        NSGraphicsContext.restoreGraphicsState()
        let ms = (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1000
        print(String(format: "  frame cost, %@: %.2f ms at 2x -> about %.1f%% of a core at 30 fps", name, ms, ms * 30 / 10))
    }
    // the bar's way: a layer-backed window, drawn by Core Animation
    let v = frame(5.4)
    let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 988, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 988, height: 30)); root.wantsLayer = true
    win.contentView = root
    v.frame = root.bounds; root.addSubview(v)
    win.orderFrontRegardless()
    v.needsDisplay = true; v.displayIfNeeded(); CATransaction.flush()
    var times: [Double] = []
    for _ in 0..<40 {
        v.needsDisplay = true
        let t0 = CACurrentMediaTime()
        v.displayIfNeeded(); CATransaction.flush()
        times.append((CACurrentMediaTime() - t0) * 1000)
    }
    times.sort()
    print(String(format: "  through a layer-backed window (the bar's way): median %.2f ms, worst %.2f ms", times[times.count / 2], times.last!))
    check("a frame through a layer-backed window costs well under the 33 ms a frame has", times[times.count / 2] < 12)
    win.orderOut(nil)
}

// ============================================================ 5. the photo stays on the bar
print("\nthe layout:")
do {
    for w in [988, 572, 1000] as [CGFloat] {
        let fs = SnapArt.frameSize
        let c = SnapArt.restCentre(width: w)
        let a = abs(SnapArt.restAngle)
        let halfH = (fs.height * cos(a) + fs.width * sin(a)) / 2
        let top = c.y - halfH, bottom = c.y + halfH
        let cam = SnapArt.cameraCentre(SnapTimeline())
        check("at \(Int(w)) pt: the resting photo is inside the bar, clear of the mug and camera", top >= 0 && bottom <= H && c.x - fs.width / 2 > SnapArt.mugX + 16 && cam.x - 6.2 >= 0,
              String(format: "(photo y %.1f-%.1f, x from %.0f; camera from x %.1f)", top, bottom, c.x - fs.width / 2, cam.x - 6.2))
    }
    // the caption fits on its border
    let font = SnapArt.captionFont(size: 6.6)
    let cw = ("22:41" as NSString).size(withAttributes: [.font: font]).width + ("📸" as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 4.6)]).width + 1.2
    check("the caption fits on the bottom border", cw < SnapArt.frameSize.width - 3, String(format: "(%.1f of %.1f pt, %@)", cw, SnapArt.frameSize.width, font.fontName))
    check("the photo's pixels are its points at 2x", SnapArt.photoPixels.w == Int(SnapArt.photoSize.width * 2) && SnapArt.photoPixels.h == Int(SnapArt.photoSize.height * 2))
}

// ============================================================ 6. stills at real size (2x pixels, magnified 3x nearest-neighbour)
let shots: [(String, Double, Double?)] = [
    ("0.03 s  the flash: the whole bar white", 0.03, 4.9),
    ("0.16 s  ...fading as a wave from left to right (the mug squints)", 0.16, 4.9),
    ("0.30 s  afterimages; the photo leaves the camera", 0.30, 4.9),
    ("0.75 s  the photo skids to the middle", 0.75, 4.9),
    ("1.70 s  landed: dark grey-blue", 1.7, 4.9),
    ("3.80 s  developing: warming through sepia", 3.8, 4.9),
    ("5.40 s  her screenshot (came at 4.9 s) fading in", 5.4, 4.9),
    ("6.60 s  developed: the mug hops, sparkles", 6.6, 4.9),
    ("8.15 s  held", 8.15, 4.9),
    ("8.45 s  it slides off; the bar fades out", 8.45, 4.9),
    ("6.40 s  no screenshot by 5.5 s: the mug's selfie develops", 6.4, nil),
    ("7.20 s  the selfie, developed", 7.2, nil),
]
func sheet(width W: CGFloat, _ out: String) {
    let mag: CGFloat = 3, rowH = H * 2 * mag + 30
    let (rep, g) = newSheet(Int(W * 2 * mag) + 40, Int(rowH * CGFloat(shots.count)) + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    for (i, s) in shots.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - CGFloat(i + 1) * rowH
        label(s.0, 20, y0 + H * 2 * mag + 6, size: 16)
        let v = frame(s.1, width: W, image: s.2)
        g.cgContext.draw(viewPixels(v, width: W, flipped: true).cgImage!, in: CGRect(x: 20, y: y0, width: W * 2 * mag, height: H * 2 * mag))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, out)
}
sheet(width: 988, outPath)
sheet(width: 572, path("572"))

// the whole bar at exactly the Touch Bar's pixels (2x), unmagnified
do {
    let ts: [(Double, Double?)] = [(0.16, 4.9), (0.75, 4.9), (3.8, 4.9), (6.6, 4.9), (7.2, nil)]
    let (real, rg) = newSheet(988 * 2 + 20, Int(H * 2 + 10) * ts.count + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = rg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: real.pixelsWide, height: real.pixelsHigh).fill()
    for (i, t) in ts.enumerated() {
        rg.cgContext.draw(viewPixels(frame(t.0, image: t.1), width: 988, flipped: true).cgImage!,
                          in: CGRect(x: 10, y: CGFloat(real.pixelsHigh) - 10 - CGFloat(i + 1) * (H * 2 + 10), width: 988 * 2, height: H * 2))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(real, path("real"))
}

// close-ups: the mug and its camera, the photo developing (real 2x pixels magnified 6x)
do {
    let shotsC: [(String, Double, Double?, CGFloat, CGFloat)] = [
        ("cheese!", 0.0, 4.9, 26, 60), ("flash: it squints", 0.12, 4.9, 26, 60), ("waiting for it", 3.0, 4.9, 26, 60),
        ("just landed", 1.6, 4.9, 494, 56), ("sepia", 4.2, 4.9, 494, 56), ("her screenshot", 6.6, 4.9, 494, 56), ("the selfie", 7.3, nil, 494, 56)]
    let zoom: CGFloat = 6
    let widths = shotsC.map { $0.4 * 2 * zoom + 16 }
    let (close, cg) = newSheet(Int(widths.reduce(16, +)), Int(H * 2 * zoom) + 40)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = cg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: close.pixelsWide, height: close.pixelsHigh).fill()
    cg.cgContext.interpolationQuality = .none
    var ox: CGFloat = 16
    for s in shotsC {
        let full = viewPixels(frame(s.1, image: s.2), width: 988, flipped: true)
        let crop = full.cgImage!.cropping(to: CGRect(x: (s.3 - s.4 / 2) * 2, y: 0, width: s.4 * 2, height: H * 2))!
        cg.cgContext.draw(crop, in: CGRect(x: ox, y: 10, width: s.4 * 2 * zoom, height: H * 2 * zoom))
        label(s.0, ox, H * 2 * zoom + 16, size: 16)
        ox += s.4 * 2 * zoom + 16
    }
    NSGraphicsContext.restoreGraphicsState()
    save(close, path("close"))
}

// ============================================================ 7. the show as GIFs (real 2x pixels)
func gif(width W: CGFloat, image at: Double?, _ out: String) -> Int {
    let r = Rig(width: W, seed: 11); r.play()
    var frames: [CGImage] = []
    var given = false
    while r.view.isPlaying {
        r.clock += 1.0 / 30
        if let at, !given, r.t >= at { r.view.show(image: screenshot); given = true }
        r.view.tick()
        frames.append(viewPixels(r.view, width: W, flipped: true).cgImage!)
    }
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / 30]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
    return frames.count
}
let g1 = gif(width: 988, image: 4.9, path("show", "gif"))
let g2 = gif(width: 572, image: nil, path("selfie-572", "gif"))
print("\nGIFs: \(g1) frames (her screenshot at 4.9 s, 988 pt), \(g2) frames (no screenshot: the selfie, 572 pt)")

print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote \(outPath), -572.png, -real.png, -close.png, -show.gif, -selfie-572.gif")
if failures > 0 { exit(1) }
