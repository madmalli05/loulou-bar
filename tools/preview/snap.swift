import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// The screenshot moment (src/MomentSnap.swift), proved offscreen: the view exactly as the app builds it (`SnapScene()`)
// and its wiring; the timeline on a virtual clock (one firm haptic at the flash, done exactly once at the right time
// with the screenshot early / on time / late / never, nothing after stop(), no timer before play() or after the end);
// the screenshot cut ONCE to the photo's pixels (aspect-filled, the middle kept); the clock at 60 fps; every cached
// picture at 2x or more even through a context and a window that report 1x, and never drawn bigger than its pixels;
// both hosts; a frame's cost at 60 fps (bitmap and a layer-backed window); stills of every phase at real size at 988
// and 572 pt; close-ups; a GIF.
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

// ============================================================ a real-looking screenshot: a desktop with readable windows
/// Her screen as the host hands it over (up to ~2000 px wide: 2000 x 1250 is a 13" screen at 1.39 px a point): a sunset
/// wallpaper, the menu bar with the clock, her lecture notes in a light window, a slide in a dark one, a message, the
/// dock. Any other size draws the same layout scaled.
func fakeScreenshot(w: Int = 2000, h: Int = 1250) -> CGImage {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let base = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    let cg = base.cgContext
    cg.translateBy(x: 0, y: CGFloat(h)); cg.scaleBy(x: CGFloat(w) / 2000, y: -CGFloat(h) / 1250)     // top-down, 2000 x 1250
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
    func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: NSColor, _ weight: NSFont.Weight = .regular) {
        (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
    }
    func fill(_ r: NSRect, _ c: NSColor, radius: CGFloat = 0) { c.setFill(); NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill() }
    // the wallpaper
    let sky = NSGradient(colors: [NSColor(srgbRed: 0.30, green: 0.22, blue: 0.62, alpha: 1), NSColor(srgbRed: 0.85, green: 0.42, blue: 0.62, alpha: 1),
                                  NSColor(srgbRed: 0.98, green: 0.62, blue: 0.40, alpha: 1)])!
    sky.draw(in: NSRect(x: 0, y: 0, width: 2000, height: 1250), angle: 90)
    // the menu bar
    fill(NSRect(x: 0, y: 0, width: 2000, height: 34), NSColor(white: 0.96, alpha: 0.9))
    text("", 22, 5, 19, .black)
    text("Notes", 62, 5, 18, .black, .bold)
    for (i, m) in ["File", "Edit", "Format", "View", "Window", "Help"].enumerated() { text(m, 140 + CGFloat(i) * 78, 5, 18, .black) }
    text("62%   Thu 22 Oct  22:41", 1720, 5, 18, .black)
    func window(_ r: NSRect, dark: Bool, title: String) {
        let sh = NSShadow(); sh.shadowBlurRadius = 30; sh.shadowOffset = NSSize(width: 0, height: -10); sh.shadowColor = NSColor.black.withAlphaComponent(0.45)
        NSGraphicsContext.saveGraphicsState(); sh.set()
        fill(r, dark ? NSColor(srgbRed: 0.12, green: 0.12, blue: 0.15, alpha: 1) : NSColor(white: 0.99, alpha: 1), radius: 14)
        NSGraphicsContext.restoreGraphicsState()
        fill(NSRect(x: r.minX, y: r.minY, width: r.width, height: 44), dark ? NSColor(srgbRed: 0.19, green: 0.19, blue: 0.23, alpha: 1) : NSColor(white: 0.92, alpha: 1), radius: 14)
        for (i, c) in [NSColor(srgbRed: 1, green: 0.37, blue: 0.34, alpha: 1), NSColor(srgbRed: 1, green: 0.74, blue: 0.18, alpha: 1),
                       NSColor(srgbRed: 0.16, green: 0.79, blue: 0.25, alpha: 1)].enumerated() {
            c.setFill(); NSBezierPath(ovalIn: NSRect(x: r.minX + 18 + CGFloat(i) * 26, y: r.minY + 14, width: 16, height: 16)).fill()
        }
        text(title, r.minX + 110, r.minY + 11, 18, dark ? NSColor(white: 0.85, alpha: 1) : NSColor(white: 0.3, alpha: 1), .semibold)
    }
    // her notes
    let notes = NSRect(x: 70, y: 80, width: 860, height: 1000)
    window(notes, dark: false, title: "Cardio — Lecture 7")
    let ink = NSColor(white: 0.12, alpha: 1), dim = NSColor(white: 0.35, alpha: 1)
    text("Heart sounds", notes.minX + 40, notes.minY + 70, 40, ink, .bold)
    let lines: [(String, Bool)] = [("S1  mitral + tricuspid close (\"lub\")", false), ("S2  aortic + pulmonary close (\"dub\")", false),
        ("S3  early diastole: think heart failure", false), ("S4  late diastole: a stiff ventricle", false), ("", false),
        ("Murmurs", true), ("Systolic:  AS, MR, VSD  (crescendo-decrescendo = AS)", false), ("Diastolic:  AR, MS  (opening snap = MS)", false),
        ("Radiates to the carotids?  ->  aortic stenosis", false), ("", false), ("To do", true), ("Read Guyton ch. 9 before Friday", false),
        ("Quiz Friday 9:00, room 204", false), ("Coffee with Rania after the lab", false)]
    var y = notes.minY + 140
    for (l, head) in lines {
        if !l.isEmpty { text(head ? l : "•  " + l, notes.minX + 40, y, head ? 30 : 24, head ? ink : dim, head ? .bold : .regular) }
        y += head ? 50 : 42
    }
    // the slide
    let slide = NSRect(x: 990, y: 110, width: 940, height: 760)
    window(slide, dark: true, title: "Physiology — Cardiac cycle.pdf")
    text("The cardiac cycle", slide.minX + 50, slide.minY + 80, 46, .white, .bold)
    text("Wiggers diagram: pressure and volume over one beat", slide.minX + 50, slide.minY + 150, 24, NSColor(white: 0.75, alpha: 1))
    let c = CGPoint(x: slide.minX + 250, y: slide.minY + 440)
    NSColor(srgbRed: 0.92, green: 0.20, blue: 0.30, alpha: 1).setFill()
    MascotArt.heartPath(center: c, size: 300).fill()
    NSColor(srgbRed: 0.35, green: 0.65, blue: 1, alpha: 1).setStroke()
    let trace = NSBezierPath(); trace.move(to: NSPoint(x: slide.minX + 470, y: slide.minY + 470))
    for i in 0...40 {
        let x = slide.minX + 470 + CGFloat(i) * 10
        let k = i % 10
        trace.line(to: NSPoint(x: x, y: slide.minY + 470 - (k == 4 ? 120 : (k == 5 ? -40 : (k == 7 ? 30 : 0)))))
    }
    trace.lineWidth = 6; trace.stroke()
    text("systole", slide.minX + 520, slide.minY + 560, 24, NSColor(white: 0.85, alpha: 1)); text("diastole", slide.minX + 720, slide.minY + 560, 24, NSColor(white: 0.85, alpha: 1))
    text("slide 14 of 32", slide.minX + 760, slide.maxY - 50, 20, NSColor(white: 0.55, alpha: 1))
    // a message
    let msg = NSRect(x: 1360, y: 920, width: 570, height: 120)
    fill(msg, NSColor(white: 1, alpha: 0.92), radius: 22)
    text("Ahmad", msg.minX + 26, msg.minY + 18, 22, ink, .bold)
    text("good luck tomorrow doctora ❤️", msg.minX + 26, msg.minY + 60, 24, dim)
    // the dock
    let dock = NSRect(x: 560, y: 1132, width: 880, height: 104)
    fill(dock, NSColor(white: 1, alpha: 0.35), radius: 28)
    let icons: [NSColor] = [NSColor(srgbRed: 0.2, green: 0.5, blue: 1, alpha: 1), NSColor(srgbRed: 1, green: 0.8, blue: 0.2, alpha: 1),
                            NSColor(srgbRed: 0.3, green: 0.85, blue: 0.4, alpha: 1), NSColor(srgbRed: 1, green: 0.35, blue: 0.4, alpha: 1),
                            NSColor(srgbRed: 0.7, green: 0.45, blue: 1, alpha: 1), NSColor(white: 0.92, alpha: 1)]
    for i in 0..<11 { fill(NSRect(x: dock.minX + 20 + CGFloat(i) * 78, y: dock.minY + 15, width: 72, height: 72), icons[i % icons.count], radius: 16) }
    NSGraphicsContext.restoreGraphicsState()
    return rep.cgImage!
}

/// A test card: top half red, bottom half blue (which way up the scan reads).
func halves(w: Int = 2000, h: Int = 1250) -> CGImage {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h / 2))       // bottom (CG is bottom-up)
    ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: h / 2, width: w, height: h - h / 2))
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
        // weak, not unowned: the harness spins the main run loop (for the off-main colour matching), and a view that
        // outlives its rig (in a window, or autoreleased) may get a real timer tick then; with the rig gone it is a no-op
        view.now = { [weak self] in self?.clock ?? 0 }
        view.random = seeded(seed)
        var comps = DateComponents(); comps.year = 2026; comps.month = 10; comps.day = 22; comps.hour = 22; comps.minute = 41
        let d = Calendar.current.date(from: comps)!
        view.date = { d }
        view.log = { [weak self] in self?.logs.append($0) }
        view.onHaptic = { [weak self] firm in guard let self else { return }; self.haptics.append((firm, self.clock - self.started)) }
    }
    var t: Double { clock - started }
    func play() { started = clock; view.play { [weak self] in guard let self else { return }; self.completions.append(self.clock - self.started) } }
    /// Runs frames until `t`; `at` hands the screenshot over when the clock passes it.
    func run(until end: Double, fps: Double = 60, image: CGImage? = nil, at: Double? = nil, jitter: ((Int) -> Double)? = nil) {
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
print("\nthe timeline (virtual clock, 60 fps):")
let afterImage = SnapTimeline.revealLength + SnapTimeline.scanTail          // her screenshot: fade in, scan, slide off
let selfieEnd = SnapTimeline.developTime + SnapTimeline.revealLength + SnapTimeline.selfieTail
func ends(_ r: Rig, at expected: Double, _ name: String) {
    let got = r.completions.first ?? -1
    check(name, r.completions.count == 1 && got >= expected - 1e-6 && got < expected + 1.0 / 60 + 1e-6 && !r.view.isPlaying,
          String(format: "(done %d time(s), at %.3f s, expected %.2f s; timer %@)", r.completions.count, got, expected, r.view.isPlaying ? "LEFT RUNNING" : "gone"))
}
do {
    // never: the selfie
    let never = Rig(); never.play()
    check("the flash: one firm haptic, at once", never.haptics.count == 1 && never.haptics[0].0 && never.haptics[0].1 == 0)
    check("a 60 fps timer while it plays", never.view.isPlaying && abs((never.view.frameInterval ?? 0) - 1.0 / 60) < 1e-9)
    never.run(until: SnapScene.maxDuration + 1)
    ends(never, at: selfieEnd, "no screenshot ever: the selfie develops at developTime (no scan), done once")
    check("...and it was the selfie", never.view.timeline.picture == .selfie)
    check("...still just the one haptic", never.haptics.count == 1)

    // before play
    let early = Rig(); early.view.show(image: screenshot); early.play()
    early.run(until: 16)
    let earlyEnd = SnapTimeline.landAt + SnapTimeline.minDevelop + afterImage
    ends(early, at: earlyEnd, "screenshot before the flash: it still develops first, done once")
    check("...her screenshot, cut once to the photo's pixels", early.view.timeline.picture == .screenshot &&
          early.view.photo?.width == SnapArt.photoPixels.w && early.view.photo?.height == SnapArt.photoPixels.h,
          "(\(early.view.photo?.width ?? 0) x \(early.view.photo?.height ?? 0) px)")

    // on time (~5 s after the shot, as macOS does)
    let onTime = Rig(); onTime.play()
    onTime.run(until: 16, image: screenshot, at: 4.9)
    let at = onTime.view.timeline.imageCameAt ?? -1
    ends(onTime, at: at + afterImage, String(format: "screenshot at %.2f s (macOS's ~5 s): fades in then, done once %.1f s later", at, afterImage))

    // during the flight
    let flying = Rig(); flying.play()
    flying.run(until: 16, image: screenshot, at: 0.8)
    ends(flying, at: earlyEnd, "screenshot while the photo is still flying: it develops for a while first")

    // just before developTime / just after it
    let edge = Rig(); edge.play(); edge.run(until: 16, image: screenshot, at: SnapTimeline.developTime - 0.05)
    let edgeAt = edge.view.timeline.imageCameAt ?? -1
    ends(edge, at: edgeAt + afterImage, String(format: "screenshot just before developTime (%.2f s): hers, scanned, done once", edgeAt))
    check("...the longest show there is: within maxDuration", (edge.completions.first ?? 99) <= SnapScene.maxDuration + 1.0 / 60,
          String(format: "(%.2f s of %.2f)", edge.completions.first ?? -1, SnapScene.maxDuration))
    let late = Rig(); late.play(); late.run(until: 16, image: screenshot, at: SnapTimeline.developTime + 0.6)
    ends(late, at: selfieEnd, "screenshot late (developTime + 0.6 s): the selfie stays, no scan, done once")
    check("...the late one was not used, and the log says so", late.view.timeline.picture == .selfie && late.view.photo == nil &&
          late.logs.contains { $0.contains("too late") })

    // a second screenshot does not replace the first
    let twice = Rig(); twice.play(); twice.run(until: 3, image: screenshot, at: 1)
    let first = twice.view.photo
    twice.view.show(image: fakeScreenshot(w: 400, h: 300)); twice.run(until: 16)
    check("a second screenshot does not replace the first", twice.view.photo === first && twice.completions.count == 1)

    // late, uneven frames
    let busy = Rig(); busy.play()
    busy.run(until: 16, image: screenshot, at: 5.0, jitter: { n in n % 7 == 3 ? 0.21 : (n % 5 == 0 ? 0.04 : 0) })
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
    s.run(until: 18, image: screenshot, at: 4)
    check("...no done, no haptic, the clock does not move after it", s.completions.isEmpty && s.haptics.count == hapticsAtStop && s.view.timeline.t == tAtStop,
          String(format: "(t stays %.2f s)", s.view.timeline.t))
    s.view.stop()
    check("...and a second stop() is harmless", s.completions.isEmpty)

    // play again from the start
    let again = Rig(); again.play(); again.run(until: 16); again.play(); again.run(until: 16)
    check("it can play again from the start (done once per play)", again.completions.count == 2 && again.haptics.count == 2)

    // the log: transitions only, nothing about the screenshot's content
    let lines = onTime.logs
    check("the log: a handful of transitions, nothing per frame", lines.count <= 5 && lines.allSatisfy { $0.hasPrefix("snap: ") }, "\(lines)")
    let frameCount = Int((onTime.completions.first ?? 0) * 60)
    print(String(format: "  frames while it plays: ~%d (60 fps for %.1f s with her screenshot at 4.9 s), then none", frameCount, onTime.completions.first ?? 0))
}

// ============================================================ 2b. the scan
print("\nthe scan (her screenshot across the whole bar):")
/// Runs a show frame by frame at 60 fps, drawing every frame into a small bitmap as the bar would, and records the scan
/// and, for every frame that drew a picture, the fewest bitmap pixels a bar point got (`densities`).
func scanRun(image: CGImage?, at: Double?, width W: CGFloat = 988) -> (rig: Rig, zooms: [CGFloat], pans: [CGFloat], slices: [CGSize?], densities: [CGFloat]) {
    let r = Rig(width: W); r.play()
    var zooms: [CGFloat] = [], pans: [CGFloat] = [], slices: [CGSize?] = [], densities: [CGFloat] = []
    var given = false
    let (_, g) = newSheet(Int(W * 2), 60)
    while r.view.isPlaying {
        r.clock += 1.0 / 60
        if let at, !given, r.t >= at { r.view.show(image: image); given = true }
        r.view.tick()
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        drawTopDown(g, origin: .zero, scale: 2, height: H) { r.view.draw(r.view.bounds) }
        NSGraphicsContext.restoreGraphicsState()
        if let d = r.view.lastDensity { densities.append(d) }
        if let sc = r.view.timeline.scan {
            zooms.append(sc.zoom); pans.append(sc.pan); slices.append(r.view.lastScanSlice)
        }
    }
    return (r, zooms, pans, slices, densities)
}
do {
    let run = scanRun(image: screenshot, at: 4.9)
    let v = run.rig.view
    let full = v.fullPhoto
    check("two renditions, cut once on arrival: the photo's crop and one as wide as the bar at 2x",
          v.photo?.width == SnapArt.photoPixels.w && full?.width == 1976 && full?.height == Int((1976.0 * 1250 / 2000).rounded()),
          "(\(full?.width ?? 0) x \(full?.height ?? 0) px for a 988 pt bar)")
    let scanFrames = run.zooms.filter { $0 == 1 }.count
    let expected = Int(SnapTimeline.scanLength * 60)
    check("it zooms out into the whole bar and scans for ~3.5 s", abs(scanFrames - expected) <= 2, "(\(scanFrames) frames at the whole bar)")
    let full1 = zip(run.zooms, run.pans).filter { $0.0 == 1 }.map { $0.1 }
    let monotone = zip(full1, full1.dropFirst()).allSatisfy { $0.1 >= $0.0 }
    check("the pan runs from the top of her screen to the bottom, never back", monotone && (full1.first ?? 1) < 0.01 && (full1.last ?? 0) > 0.99,
          String(format: "(from %.3f to %.3f)", full1.first ?? -1, full1.last ?? -1))
    let steps = zip(full1, full1.dropFirst()).map { ($0.1 - $0.0) * (CGFloat(full?.height ?? 0) / 2 - 30) }
    check("smoothly: at most ~3.5 pt a frame", (steps.max() ?? 99) < 3.75, String(format: "(fastest %.1f pt a frame at 60 fps)", steps.max() ?? -1))
    let drawn = run.slices.compactMap { $0 }
    let biggest = drawn.map { $0.height }.max() ?? 0
    check("every frame draws only the slice in view, never the whole image", !drawn.isEmpty && biggest <= 0.45 * CGFloat(full?.height ?? 0) &&
          drawn.filter { $0.height <= 70 }.count >= scanFrames,
          String(format: "(the biggest slice %.0f of %d rows; %d of %d scan frames use a slice of <= 70 rows)", biggest, full?.height ?? 0,
                 drawn.filter { $0.height <= 70 }.count, run.slices.count))
    check("the renditions are the same objects after the scan (nothing re-cut per frame)", v.fullPhoto === full)
    var overviewFrames = 0
    for (z, sl) in zip(run.zooms, run.slices) where z > 0 && z < 1 && sl == nil { overviewFrames += 1 }
    check("the zoom's first frames draw her whole screen from the overview (150 px tall for up to 75 pt), not a stretched photo",
          overviewFrames >= 2 && v.overviewPhoto?.height == 150 && v.overviewPhoto?.width == 240,
          "(\(overviewFrames) frames; overview \(v.overviewPhoto?.width ?? 0) x \(v.overviewPhoto?.height ?? 0) px)")
    let selfie = scanRun(image: nil, at: nil)
    check("no screenshot: no scan at all", selfie.zooms.isEmpty && selfie.rig.view.timeline.picture == .selfie)
    // never stretched: every frame that draws a picture (the photo, the selfie, the overview, a slice) gets at least
    // 2 bitmap pixels a point from it
    let worstHers = run.densities.min() ?? 0, worstSelfie = selfie.densities.min() ?? 0
    check("every frame draws its picture at 2 or more bitmap pixels a point (never a smaller bitmap stretched)",
          run.densities.count > 100 && selfie.densities.count > 50 && worstHers >= 2 - 1e-6 && worstSelfie >= 2 - 1e-6,
          String(format: "(the fewest: %.3f px/pt over %d frames with her screenshot, %.3f over %d with the selfie)",
                 worstHers, run.densities.count, worstSelfie, selfie.densities.count))
    let late = scanRun(image: screenshot, at: SnapTimeline.developTime + 0.6)
    check("a late screenshot: no scan either", late.zooms.isEmpty)
    // which way up: a red-over-blue card reads red at the top of the scan, blue at its end (each moment rendered on its own)
    func scanPixel(_ at: Double) -> NSColor {
        let r = Rig(); r.play(); r.run(until: at, image: halves(), at: 1)
        let rep = viewPixels(r.view, width: 988, flipped: true)
        return rep.colorAt(x: rep.pixelsWide / 2, y: 30)!
    }
    let s0 = SnapTimeline.landAt + SnapTimeline.minDevelop + SnapTimeline.revealLength + SnapTimeline.scanHold + SnapTimeline.zoomLength
    let first = scanPixel(s0 + 0.05), last = scanPixel(s0 + SnapTimeline.scanLength - 0.05)
    check("the scan starts at the top of her screen and ends at the bottom (not upside down)",
          first.redComponent > 0.5 && first.blueComponent < 0.3 && last.blueComponent > 0.5 && last.redComponent < 0.3,
          String(format: "(top: r %.2f b %.2f; bottom: r %.2f b %.2f)", first.redComponent, first.blueComponent, last.redComponent, last.blueComponent))
    // a narrower bar gets a narrower rendition; a small screenshot is never blown up
    let narrow = Rig(width: 572); narrow.view.show(image: screenshot)
    let small = Rig(); small.view.show(image: fakeScreenshot(w: 800, h: 500))
    check("572 pt: 1144 px wide; an 800 px screenshot stays 800 px", narrow.view.fullPhoto?.width == 1144 && small.view.fullPhoto?.width == 800)
    let t0 = CFAbsoluteTimeGetCurrent()
    for _ in 0..<5 { _ = SnapArt.fullWidth(screenshot, pixelsWide: 1976) }
    print(String(format: "  the full-width rendition of a 2000 px screenshot: %.1f ms, once", (CFAbsoluteTimeGetCurrent() - t0) / 5 * 1000))
}

// ============================================================ 2c. full resolution, whatever the context says
print("\nfull resolution (the Touch Bar is 2x; its context can report 1x):")
/// A window that reports whatever pixel density we tell it (the real bar's can say 1x).
final class ScaleWindow: NSWindow {
    var reported: CGFloat = 1
    override var backingScaleFactor: CGFloat { reported }
}
func hosted(_ v: NSView, reporting scale: CGFloat) -> ScaleWindow {
    let win = ScaleWindow(contentRect: NSRect(x: -3000, y: -3000, width: v.frame.width, height: H), styleMask: [.borderless], backing: .buffered, defer: true)
    win.reported = scale
    let root = NSView(frame: NSRect(x: 0, y: 0, width: v.frame.width, height: H))
    win.contentView = root
    root.addSubview(v)
    return win
}
do {
    // the cache built through a context AND a window that both report 1x
    let r = Rig()
    let win = hosted(r.view, reporting: 1)
    let (_, one) = newSheet(988, 30)                                   // a 1x context: one pixel a point
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = one
    let reported = one.cgContext.userSpaceToDeviceSpaceTransform.a
    let s1 = SnapArt.renderScale(window: r.view.window, context: one.cgContext)
    r.view.show(image: screenshot)
    NSGraphicsContext.restoreGraphicsState()
    let p = r.view.photo, f = r.view.fullPhoto, o = r.view.overviewPhoto
    check("cut through a 1x context in a 1x window: the photo still has 2x its points (or more)",
          reported == 1 && win.backingScaleFactor == 1 && s1 == 2 && CGFloat(p?.width ?? 0) >= 2 * SnapArt.photoSize.width
          && CGFloat(p?.height ?? 0) >= 2 * SnapArt.photoSize.height,
          String(format: "(context %.0fx, window %.0fx -> %.0fx: %d x %d px for %.0f x %.1f pt)", reported, win.backingScaleFactor, s1,
                 p?.width ?? 0, p?.height ?? 0, SnapArt.photoSize.width, SnapArt.photoSize.height))
    check("...the full-width one has 2x the bar's width, the overview 2x its 75 pt",
          CGFloat(f?.width ?? 0) >= 2 * r.view.bounds.width && CGFloat(o?.height ?? 0) >= 2 * SnapArt.overviewHeight,
          "(\(f?.width ?? 0) px for \(Int(r.view.bounds.width)) pt; overview \(o?.height ?? 0) px tall)")
    // the selfie, drawn ahead of time, through the same 1x context
    let sel = SnapArt.selfie(scale: SnapArt.renderScale(window: win, context: one.cgContext))
    check("...and the selfie: 2x its points too", CGFloat(sel?.width ?? 0) >= 2 * SnapArt.photoSize.width && CGFloat(sel?.height ?? 0) >= 2 * SnapArt.photoSize.height,
          "(\(sel?.width ?? 0) x \(sel?.height ?? 0) px)")
    // a frame drawn through the 1x context still draws the 2x picture at the photo's point size (not cut down to 1x)
    let rs = Rig(); rs.play(); rs.run(until: 9.0)                          // the selfie, held
    let ws = hosted(rs.view, reporting: 1)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = one
    drawTopDown(one, origin: .zero, scale: 1, height: H) { rs.view.draw(rs.view.bounds) }
    NSGraphicsContext.restoreGraphicsState()
    check("a frame drawn through the 1x context still uses the 2x selfie", (rs.view.lastDensity ?? 0) >= 2 - 1e-6,
          String(format: "(%.2f bitmap px a point)", rs.view.lastDensity ?? 0))
    rs.view.stop()                  // (its window keeps the view alive: no real timer may outlive the rig's clock)
    // more pixels when the window has them: 3x renditions (the full one never wider than her screenshot is)
    let r3 = Rig()
    let w3 = hosted(r3.view, reporting: 3)
    r3.view.show(image: screenshot)
    check("a window that says 3x gets 3x renditions", r3.view.photo?.width == 96 && r3.view.photo?.height == 56 &&
          r3.view.fullPhoto?.width == min(2964, screenshot.width) && r3.view.overviewPhoto?.height == 225 && r3.view.cutScale == 3,
          "(photo \(r3.view.photo?.width ?? 0) x \(r3.view.photo?.height ?? 0), full \(r3.view.fullPhoto?.width ?? 0), overview \(r3.view.overviewPhoto?.height ?? 0) px tall)")
    // and on the bar's own 2x: exactly what it always was
    let r2 = Rig(); let w2 = hosted(r2.view, reporting: 2); r2.view.show(image: screenshot)
    check("at 2x: the photo is exactly 64 x 37, the full one 1976 px (as before)", r2.view.photo?.width == SnapArt.photoPixels.w &&
          r2.view.photo?.height == SnapArt.photoPixels.h && r2.view.fullPhoto?.width == 1976)
    withExtendedLifetime([win, ws, w3, w2]) {}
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
    for t in [0.05, 0.2, 0.7, 1.2, 3.0, 5.4, 6.4, 7.3, 8.6, 10.5, 11.3, 12.2] {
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

    /// A layer-backed window like the bar's (Core Animation draws the view), with the view in it BEFORE the show, as on
    /// the bar: the screenshot then arrives while it is on screen.
    func layerHost(_ v: NSView) -> NSWindow {
        let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 988, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 988, height: 30)); root.wantsLayer = true
        win.contentView = root
        v.frame = root.bounds; root.addSubview(v)
        win.orderFrontRegardless()
        return win
    }
    /// Lets the main queue run until `done` (the off-main colour matching lands there), at most `limit` seconds.
    func spin(until done: () -> Bool, limit: Double = 3) -> Double {
        let t0 = CFAbsoluteTimeGetCurrent()
        while !done() && CFAbsoluteTimeGetCurrent() - t0 < limit { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005)) }
        return CFAbsoluteTimeGetCurrent() - t0
    }
    // the screenshot cut before the view is on the bar (makeItem does exactly that): sRGB, then matched to the bar's
    // colour space ONCE, off the main thread, long before the scan
    do {
        let r = Rig(); r.view.show(image: screenshot)
        let before = r.view.fullPhoto
        let win = layerHost(r.view)
        let barSpace = win.colorSpace?.cgColorSpace
        r.play(); r.run(until: 1.0)
        let waited = spin(until: { r.view.fullPhoto?.colorSpace == barSpace })
        let after = r.view.fullPhoto
        let needed = before?.colorSpace != barSpace
        check("cut before it was on the bar: the full rendition is matched to the bar's colour space off the main thread, once, before the scan",
              barSpace != nil && after?.colorSpace == barSpace && after?.width == before?.width && after?.height == before?.height
              && (needed ? after !== before : after === before) && r.view.timeline.t < (r.view.timeline.scanStart ?? 99) - 3,
              String(format: "(%@; in place %.0f ms after the first tick, the scan is %.1f s away)", needed ? "converted" : "already the bar's space",
                     waited * 1000, (r.view.timeline.scanStart ?? 0) - r.view.timeline.t))
        let swapped = r.view.fullPhoto
        r.run(until: 12.0)
        check("...and never again (the same rendition through the scan)", r.view.fullPhoto === swapped)
        r.view.stop(); r.view.removeFromSuperview()
        win.orderOut(nil)
    }
    // every phase, both ways: into a 2x bitmap, and the bar's way (a layer-backed window, drawn by Core Animation)
    var worstBitmap = 0.0, worstLayer = 0.0
    for (name, t, img) in [("the flash", 0.1, 4.9), ("the photo in flight", 0.75, 4.9), ("her picture fading in", 5.4, 4.9),
                           ("the zoom's first frames (overview)", 7.04, 4.9), ("zooming out", 7.3, 4.9), ("the scan", 9.0, 4.9),
                           ("the selfie, held", 9.0, nil)] as [(String, Double, Double?)] {
        let v = frame(t, image: img)
        let (_, g) = newSheet(988 * 2, 60)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        // the median frame (like drawcost.swift), so another process waking up does not count as the moment's cost
        var each: [Double] = []
        for _ in 0..<200 {
            let t0 = CACurrentMediaTime()
            drawTopDown(g, origin: .zero, scale: 2, height: H) { v.draw(v.bounds) }
            each.append((CACurrentMediaTime() - t0) * 1000)
        }
        NSGraphicsContext.restoreGraphicsState()
        let ms = each.sorted()[each.count / 2]
        let lr = Rig(width: 988, seed: 11)
        let win = layerHost(lr.view)
        lr.play(); lr.run(until: t, image: screenshot, at: img)
        _ = spin(until: { lr.view.fullPhoto == nil || lr.view.fullPhoto?.colorSpace == win.colorSpace?.cgColorSpace })
        let lv = lr.view
        lv.needsDisplay = true; lv.displayIfNeeded(); CATransaction.flush()
        var times: [Double] = []
        for _ in 0..<60 {
            lv.needsDisplay = true
            let t0 = CACurrentMediaTime()
            lv.displayIfNeeded(); CATransaction.flush()
            times.append((CACurrentMediaTime() - t0) * 1000)
        }
        times.sort()
        lv.stop(); lv.removeFromSuperview()
        win.orderOut(nil)
        let med = times[times.count / 2]
        worstBitmap = max(worstBitmap, ms); worstLayer = max(worstLayer, med)
        print(String(format: "  %@: median %.2f ms at 2x (%.1f%% of a core at 60 fps); layer-backed window (%.0fx) median %.2f ms (%.1f%%), worst %.2f ms",
                     name, ms, ms * 60 / 10, win.backingScaleFactor, med, med * 60 / 10, times.last!))
    }
    check("every phase costs under the ~5 ms a 60 fps frame may (16.7 ms there), both ways", worstBitmap < 5 && worstLayer < 5,
          String(format: "(the dearest: %.2f ms in a bitmap, %.2f ms through a layer)", worstBitmap, worstLayer))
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
    check("the photo's pixels are its points at 2x", SnapArt.photoPixels.w == Int(SnapArt.photoSize.width * 2) && SnapArt.photoPixels.h == Int(SnapArt.photoSize.height * 2)
          && SnapArt.photoPixels(atScale: 2) == SnapArt.photoPixels)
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
    ("6.40 s  developed in the photo: the mug hops, sparkles", 6.4, 4.9),
    ("7.25 s  SCAN: the photo zooms out into the whole bar", 7.25, 4.9),
    ("7.60 s  her screen as wide as the bar: the top (menu bar), the scanner's light at the reading edge", 7.6, 4.9),
    ("8.60 s  panning down: her notes, the slide", 8.6, 4.9),
    ("9.80 s  ...the message", 9.8, 4.9),
    ("10.95 s  the bottom: the dock", 10.95, 4.9),
    ("11.30 s  shrinking back into the photo", 11.3, 4.9),
    ("12.20 s  it slides off; the bar fades out", 12.2, 4.9),
    ("8.20 s  no screenshot by 7 s: the mug's selfie develops (no scan)", 8.2, nil),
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
    let ts: [(Double, Double?)] = [(0.16, 4.9), (0.75, 4.9), (3.8, 4.9), (6.4, 4.9), (7.6, 4.9), (8.6, 4.9), (9.8, 4.9), (10.95, 4.9), (9.0, nil)]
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
        ("just landed", 1.6, 4.9, 494, 56), ("sepia", 4.2, 4.9, 494, 56), ("her screenshot", 6.4, 4.9, 494, 56), ("the selfie", 9.0, nil, 494, 56),
        ("the scan, the middle of the bar", 8.6, 4.9, 494, 120)]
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
// The clock runs at 60 fps; a GIF cannot hold 60 fps (browsers slow delays under 0.02 s), so every second frame goes in.
func gif(width W: CGFloat, image at: Double?, _ out: String) -> Int {
    let r = Rig(width: W, seed: 11); r.play()
    var frames: [CGImage] = []
    var given = false
    var n = 0
    while r.view.isPlaying {
        r.clock += 1.0 / 60
        if let at, !given, r.t >= at { r.view.show(image: screenshot); given = true }
        r.view.tick()
        if n % 2 == 1 || !r.view.isPlaying { frames.append(viewPixels(r.view, width: W, flipped: true).cgImage!) }
        n += 1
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
