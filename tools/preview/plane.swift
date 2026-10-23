import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// Ahmad's plane (src/MomentPlane.swift), proved offscreen: built exactly as the app builds it (PlaneNoteScene()) and
// wired; the timeline on a simulated clock for a short, a long and an Arabic note at 988 and 572 pt (done exactly once,
// at duration(for:), the haptic once as the envelope lands, no timer during a still stretch, nothing after the end or
// after stop()); a 60 fps frame clock while something moves; both hosts; the cached backdrop (the same picture, made
// once per play, at 2x or more even through a context that reports 1x); a frame's cost at 60 fps (bitmap and a
// layer-backed window); stills of every phase at real size; GIFs.   bash tools/preview.sh plane <out.png>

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
/// The real bar's situation: a context whose CTM says 1x, shown on a 2x display. A PDF page is exactly that: it reports
/// 1x while it records, and is rasterized later at whatever scale it is shown. Draws `body` (top-down, w x h points) into
/// one, then rasterizes the page at 2x. (PDF's own limits: a radial gradient with alpha drawn straight into it comes back
/// opaque, the night's lamp glows, so the checks below use daytime frames.)
func viaOneXRecording(width w: CGFloat, height h: CGFloat, _ body: () -> Void) -> (NSBitmapImageRep, CGFloat) {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: w, height: h)
    let pdf = CGContext(consumer: CGDataConsumer(data: data as CFMutableData)!, mediaBox: &box, nil)!
    pdf.beginPDFPage(nil)
    pdf.translateBy(x: 0, y: h); pdf.scaleBy(x: 1, y: -1)
    let reported = hypot(pdf.ctm.a, pdf.ctm.b)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: pdf, flipped: true)
    body()
    NSGraphicsContext.restoreGraphicsState()
    pdf.endPDFPage(); pdf.closePDF()
    let doc = CGPDFDocument(CGDataProvider(data: data as CFData)!)!
    let (b, g) = newSheet(Int(w * 2), Int(h * 2))
    g.cgContext.scaleBy(x: 2, y: 2)
    g.cgContext.drawPDFPage(doc.page(at: 1)!)
    return (b, reported)
}

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}

let H: CGFloat = 30
let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }

func cal(_ id: String) -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: id)!; return c }
func beirutTime(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
    cal("Asia/Beirut").date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
}
/// Her evening, his afternoon: Beirut 21:40 (night, a moon), Montreal 14:40 (day).
let evening = beirutTime(2026, 10, 22, 21, 40)
/// Her morning, his night: Beirut 08:10, Montreal 01:10.
let morning = beirutTime(2026, 10, 23, 8, 10)
/// Sunset in Beirut: Montreal late morning.
let sunset = beirutTime(2026, 10, 22, 17, 2)

let short = "Miss you ya Loulou! 💜"
let long = "Kifik ya Loulou? Good luck bel exam bokra, I know you'll smash it. Eat something before w ma tensi l mayy! Bhebbik ktir 💜 3a2belik doctora"
let arabic = "صباح الخير يا لولو! بالتوفيق بالامتحان اليوم، أنا كتير فخور فيكي 💜"
let notes: [(String, String)] = [("short", short), ("long", long), ("Arabic", arabic)]

/// A seeded random source.
func seeded(_ seed: UInt64) -> () -> CGFloat {
    var s = seed &* 2862933555777941757 &+ 3037000493
    return { s = s &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(Double(s >> 11) / Double(1 << 53)) }
}

/// A PlaneNoteScene built the app's way, on a simulated clock. run() ticks it the way its timers would: every frame
/// while its frame timer runs, and at the wake-up time across a still stretch.
final class Rig {
    var clock: CFTimeInterval = 500
    let view = PlaneNoteScene()
    var started: CFTimeInterval = 500
    var completions = 0
    var haptics: [(Bool, Double)] = []
    var logs: [String] = []
    var ticks = 0
    var stillTicks = 0          // ticks that came from a wake-up
    var timerless = 0           // simulated frames with no timer at all (should only happen after the end)
    init(_ message: String, width: CGFloat = 988, date: Date = evening, seed: UInt64 = 3) {
        view.frame = NSRect(x: 0, y: 0, width: width, height: H)
        view.message = message
        view.now = { [unowned self] in self.clock }
        view.date = { date }
        view.random = seeded(seed)
        view.log = { [unowned self] s in self.logs.append(s) }
        view.onHaptic = { [unowned self] firm in self.haptics.append((firm, self.clock - self.started)) }
    }
    func play() { started = clock; view.play { [unowned self] in self.completions += 1 } }
    var t: Double { clock - started }
    func run(until end: Double, fps: Double = PlaneNoteScene.fps, jitter: ((Int) -> Double)? = nil) {
        var n = 0
        while t < end - 1e-9 {          // (the clock is ~500 s: without the slack, rounding adds a second tick to a 1-frame run)
            clock += 1 / fps + (jitter?(n) ?? 0); n += 1
            if view.isTicking { view.tick(); ticks += 1 }
            else if let w = view.wakeAt, t >= w { view.tick(); ticks += 1; stillTicks += 1 }
            else if !view.hasTimer { timerless += 1 }
        }
    }
}

func pixels(_ v: PlaneNoteScene, flipped: Bool = true, scale: CGFloat = 2) -> NSBitmapImageRep {
    let W = v.bounds.width
    let (b, bg) = newSheet(Int(W * scale), Int(H * scale))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
    drawTopDown(bg, origin: .zero, scale: scale, height: H, flipped: flipped) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        v.draw(v.bounds)
    }
    NSGraphicsContext.restoreGraphicsState()
    return b
}

// ============================================================ 1. built the way the app builds it
print("wiring (built with PlaneNoteScene(), exactly as the app does):")
do {
    let v = PlaneNoteScene()
    let problem = tapViewWiringProblem(v)
    check("PlaneNoteScene() can take her taps", problem == nil, problem ?? "")
    check("it is the bar's size before the host sizes it", v.bounds.size == NSSize(width: 988, height: 30), "\(v.bounds.size)")
    check("top-down", v.isFlipped)
    var tapped = 0
    v.onTap = { tapped += 1 }
    _ = v.target?.perform(v.action, with: v)
    check("its action calls onTap (the host ends the moment)", tapped == 1)
    let m: MomentView = v
    check("it is a MomentView", m.framesDrawn == 0)
    check("no timer before play()", !v.hasTimer)
}

// ============================================================ 2. the timeline on a simulated clock
print("\nthe timeline (simulated clock):")
for (name, msg) in notes {
    for w in [988, 572] as [CGFloat] {
        let r = Rig(msg, width: w)
        let expect = PlaneNoteScene.duration(for: msg, width: w)
        r.play()
        check("\(name) note at \(Int(w)) pt: a 60 fps frame clock from the start", r.view.isTicking && PlaneNoteScene.fps == 60
              && abs((r.view.frameInterval ?? 0) - 1.0 / 60) < 1e-9, String(format: "(every %.4f s)", r.view.frameInterval ?? -1))
        var endedAt: Double?
        var stillFrames = 0, movingFrames = 0
        while r.t < expect + 2 {
            r.run(until: r.t + 1.0 / PlaneNoteScene.fps)
            if r.completions > 0 && endedAt == nil { endedAt = r.t }
            if r.view.isPlaying { if r.view.isTicking { movingFrames += 1 } else { stillFrames += 1 } }
        }
        let tl = r.view.timeline!
        check("\(name) at \(Int(w)) pt: done once, at duration(for:) (\(String(format: "%.1f", expect)) s)",
              r.completions == 1 && endedAt != nil && endedAt! >= expect - 1e-9 && endedAt! - expect < 2.5 / PlaneNoteScene.fps,   // the sim ticks in 1/60 s steps
              String(format: "(%d call(s), at %.2f s; %@)", r.completions, endedAt ?? -1, tl.overflow > 0 ? "slides \(Int(tl.overflow)) pt" : "fits"))
        check("\(name) at \(Int(w)) pt: one light haptic, as the envelope lands",
              r.haptics.count == 1 && r.haptics[0].0 == false && abs(r.haptics[0].1 - PlaneNoteTimeline.landAt) < 0.05,
              String(format: "(%d, at %.2f s)", r.haptics.count, r.haptics.first?.1 ?? -1))
        check("\(name) at \(Int(w)) pt: no timer at all once it has ended", !r.view.hasTimer && !r.view.isPlaying)
        check("\(name) at \(Int(w)) pt: no frame clock while the note just sits there (one wake-up instead)",
              stillFrames > Int(PlaneNoteScene.fps) && r.stillTicks >= 1 && r.stillTicks <= 2,      // over a second of 60 fps frames
              "(\(stillFrames) of \(stillFrames + movingFrames) frames still, \(r.stillTicks) wake-up(s))")
        let logOK = r.logs.first?.hasPrefix("plane: play at \(Int(w)) pt") == true && r.logs.contains("plane: envelope landed")
            && r.logs.last?.hasPrefix("plane: done,") == true && !r.logs.contains { $0.contains("Loulou") || $0.contains("لولو") }
        check("\(name) at \(Int(w)) pt: the log has the transitions, never the words", logOK, "\(r.logs.count) lines")
    }
}
do {
    // a long line: does it really read at 50 pt/s and hold its ends?
    let tl = PlaneNoteTimeline(message: long, width: 988)
    let speed = tl.overflow / CGFloat(tl.slideTo - tl.slideFrom)
    check("a long line slides at 50 pt/s, after a moment to start reading, with a moment at its end",
          tl.overflow > 0 && abs(speed - 50) < 0.01 && tl.slideFrom >= PlaneNoteTimeline.unrollTo + 1 && tl.fadeFrom - tl.slideTo >= 1.5,
          String(format: "(%.0f pt over, %.1f s of slide, %.1f s in all)", tl.overflow, tl.slideTo - tl.slideFrom, tl.length))
    let s = PlaneNoteTimeline(message: short, width: 988)
    check("a short line fits and stays ~3 s", s.overflow == 0 && abs(s.fadeFrom - s.slideTo - 3) < 0.01, String(format: "(%.1f s in all)", s.length))
    print(String(format: "  durations at 988 pt: short %.1f s, long %.1f s, Arabic %.1f s; at 572 pt: %.1f / %.1f / %.1f s",
                 PlaneNoteScene.duration(for: short), PlaneNoteScene.duration(for: long), PlaneNoteScene.duration(for: arabic),
                 PlaneNoteScene.duration(for: short, width: 572), PlaneNoteScene.duration(for: long, width: 572), PlaneNoteScene.duration(for: arabic, width: 572)))
    check("Arabic is laid out right to left", ECGGreetingView.isRightToLeft(PlaneNoteArt.text(arabic)) && !ECGGreetingView.isRightToLeft(PlaneNoteArt.text(long)))
    check("a note with line breaks is one line", PlaneNoteArt.clean("one\ntwo\n\n three ") == "one two three")
}
do {
    // stop() halfway: no done, no timers, no more haptics, and a stray tick moves nothing
    let r = Rig(long); r.play(); r.run(until: 2.0)
    r.view.stop()
    let e = r.view.elapsed
    r.run(until: 30)
    r.view.tick()
    check("stop() mid-flight: no done, no timer, no haptic, a stray tick moves nothing",
          r.completions == 0 && !r.view.hasTimer && r.haptics.isEmpty && r.view.elapsed == e && r.logs.last?.hasPrefix("plane: stopped") == true)
    // stop() while the note sits still (the wake-up is cancelled too)
    let s = Rig(short); s.play(); s.run(until: 6.0)
    let hadWake = s.view.wakeAt != nil
    s.view.stop(); s.run(until: 20)
    check("stop() while the note is read: the wake-up is cancelled, no done", hadWake && s.completions == 0 && !s.view.hasTimer)
    // late, uneven frames: still one haptic, one done
    let j = Rig(long); j.play()
    j.run(until: PlaneNoteScene.duration(for: long) + 1, fps: PlaneNoteScene.fps, jitter: { n in n % 7 == 3 ? 0.25 : 0 })
    check("late, uneven frames: one haptic, one done", j.haptics.count == 1 && j.completions == 1)
    let before = j.view.elapsed
    j.clock += 5; j.view.tick()
    check("a stray tick after the end does nothing", j.completions == 1 && j.view.elapsed == before)
    // play again from the start
    j.play(); j.run(until: PlaneNoteScene.duration(for: long) + 1)
    check("it can play again", j.completions == 2 && j.haptics.count == 2)
    // the still stretch is really still: the first and last pictures of it are the same pixels
    let q = Rig(short); q.play()
    q.run(until: PlaneNoteTimeline.calmAt + 0.05)
    let a = pixels(q.view)
    let tl = q.view.timeline!
    q.run(until: tl.fadeFrom - 0.05)
    let b = pixels(q.view)
    check("the picture does not change across the still stretch", meanDiff(a, b) == 0, String(format: "(%.4f)", meanDiff(a, b)))
}

// ============================================================ 3. both hosts, and the cost
print("\nhosts, the cached backdrop, resolution and cost:")
var bitmapMs = 0.0, layerMs: [(String, Double)] = []
func frameAt(_ msg: String, _ t: Double, width: CGFloat = 988, date: Date = evening) -> Rig {
    let r = Rig(msg, width: width, date: date); r.play(); r.run(until: t); return r
}
do {
    var worst = 0.0, apart = 999.0
    for (msg, t) in [(short, 0.6), (short, 2.0), (short, 3.5), (long, 4.4), (long, 8.0), (arabic, 6.0)] {
        let r = frameAt(msg, t)
        let a = pixels(r.view, flipped: false), b = pixels(r.view, flipped: true)
        worst = max(worst, meanDiff(a, b))
        let (fl, fg) = newSheet(b.pixelsWide, b.pixelsHigh)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
        fg.cgContext.translateBy(x: 0, y: CGFloat(b.pixelsHigh)); fg.cgContext.scaleBy(x: 1, y: -1)
        fg.cgContext.draw(b.cgImage!, in: CGRect(x: 0, y: 0, width: b.pixelsWide, height: b.pixelsHigh))
        NSGraphicsContext.restoreGraphicsState()
        apart = min(apart, meanDiff(b, fl))
    }
    check("the same picture on a bottom-up and a top-down host", worst < 0.5,
          String(format: "(worst mean difference %.4f / 255; upside down would be %.1f)", worst, apart))

    // the backdrop (sky, stars, sun or moon, clouds, the sea's body) is a cached image: the same picture as drawing it all
    var worstCache = 0.0
    for (msg, t, w) in [(short, 0.3, 988.0), (short, 1.8, 988), (short, 4.15, 988), (long, 9.5, 988), (arabic, 6.0, 572), (short, 2.0, 572)] as [(String, Double, CGFloat)] {
        let v = frameAt(msg, t, width: w).view
        let a = pixels(v)
        v.cachesBackdrop = false
        let b = pixels(v)
        v.cachesBackdrop = true
        worstCache = max(worstCache, meanDiff(a, b))
    }
    check("the cached backdrop = the full drawing (6 frames, 988 and 572 pt)", worstCache < 0.6, String(format: "(worst mean difference %.3f / 255)", worstCache))
    do {
        let r = Rig(short); r.play()
        var frames = 0
        while r.view.isPlaying { r.run(until: r.t + 1 / PlaneNoteScene.fps); _ = pixels(r.view); frames += 1 }
        let once = r.view.backdropRedraws
        r.view.date = { morning }
        r.play(); r.run(until: 0.5); _ = pixels(r.view)
        check("the backdrop is drawn ONCE for the whole moment (\(frames) frames at 60 fps), again for the next play at another time",
              once == 1 && r.view.backdropRedraws == 2, "(\(once), then \(r.view.backdropRedraws))")
    }
    // FULL RESOLUTION: cached at 2x or more whatever the context reports (the real bar's says 1x: v1.41.1's Two Cities
    // took its cache's scale from that and came out pixelated)
    do {
        let v = frameAt(short, 1.8).view
        _ = pixels(v, scale: 1)                                          // a bitmap context whose CTM says 1x
        let px = v.backdropPixelSize ?? .zero
        check("through a context that reports 1x, the cached backdrop is >= 2x its point size",
              (v.backdropScale ?? 0) >= 2 && px.width >= 2 * v.bounds.width && px.height >= 2 * H,
              "(scale \(v.backdropScale ?? 0); \(Int(px.width)) x \(Int(px.height)) px for \(Int(v.bounds.width)) x \(Int(H)) pt)")
        var worst = 0.0, reportedAll: CGFloat = 0
        for (msg, t) in [(short, 1.8), (short, 6.0), (short, 4.15)] {
            let f = frameAt(msg, t, date: sunset).view                  // day in both cities (see viaOneXRecording)
            let direct = pixels(f)
            let (shown, reported) = viaOneXRecording(width: f.bounds.width, height: H) {
                NSColor.black.setFill(); NSRect(x: 0, y: 0, width: f.bounds.width, height: H).fill()
                f.draw(f.bounds)
            }
            reportedAll = max(reportedAll, reported)
            worst = max(worst, meanDiff(shown, direct))
            if t == 1.8 { save(shown, path("1x-host")) }
        }
        // (the note's line is live text with a shadow: a PDF rasterizes it a little differently, ~0.4 on the frame that
        // shows it, ~0.01 on the others; a pixelated 1x cache, v1.41.1's Two Cities bug, measures ~6.6 the same way)
        check("the real bar's case (a context that says 1x, shown at 2x): the same sharp picture as drawing at 2x",
              reportedAll == 1 && worst < 1.0, String(format: "(context reports %.0fx; worst mean difference %.3f / 255 over 3 frames)", reportedAll, worst))
        let s3 = frameAt(short, 1.8).view
        _ = pixels(s3, scale: 3)
        check("drawn at 2x it is cached at 2x, at 3x at 3x (never below the context's own scale)",
              { let a = frameAt(short, 1.8).view; _ = pixels(a); return a.backdropScale == 2 }() && s3.backdropScale == 3)
    }

    // the busiest frame: the plane, its trail, clouds, both cities
    let r = frameAt(long, 2.2)
    let (_, g) = newSheet(988 * 2, 60)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    let n = 200, t0 = CFAbsoluteTimeGetCurrent()
    for _ in 0..<n { drawTopDown(g, origin: .zero, scale: 2, height: H) { r.view.draw(r.view.bounds) } }
    NSGraphicsContext.restoreGraphicsState()
    let ms = (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1000
    print(String(format: "  bitmap: %.2f ms a frame at 2x (mid-flight) -> %.1f%% of a core at %.0f fps, only while something moves",
                 ms, ms * PlaneNoteScene.fps / 10, PlaneNoteScene.fps))
    check("a frame costs well under a 60 fps budget", ms < 8, String(format: "(%.2f ms)", ms))
    bitmapMs = ms

    // the bar's way: in a layer-backed window, drawn by Core Animation
    for (what, t) in [("mid-flight", 2.2), ("the note sliding", 8.0)] {
        let v = frameAt(long, t).view
        let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 988, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
        root.wantsLayer = true
        win.contentView = root
        v.frame = root.bounds
        root.addSubview(v)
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
        print(String(format: "  layer-backed window, %@: median %.2f ms, worst %.2f ms -> %.1f%% of a core at %.0f fps (backdrop cached at %.0fx)",
                     what as NSString, times[20], times.last!, times[20] * PlaneNoteScene.fps / 10, PlaneNoteScene.fps, v.backdropScale ?? 0))
        check("layer-backed (\(what)) under 8 ms a frame", times[20] < 8)
        layerMs.append((what, times[20]))
        win.orderOut(nil)
    }
}

// ============================================================ 4. stills at real size (2x pixels, magnified 3x, nearest-neighbour)
func sheet(_ shots: [(String, PlaneNoteScene)], width W: CGFloat, mag: CGFloat, to file: String) {
    let rowH = H * 2 * mag + 30
    let (rep, g) = newSheet(Int(W * 2 * mag) + 40, Int(rowH * CGFloat(shots.count)) + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    for (i, s) in shots.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - CGFloat(i + 1) * rowH
        label(s.0, 20, y0 + H * 2 * mag + 6, size: 16)
        g.cgContext.draw(pixels(s.1).cgImage!, in: CGRect(x: 20, y: y0, width: W * 2 * mag, height: H * 2 * mag))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, file)
}
do {
    for w in [988, 572] as [CGFloat] {
        let phases: [(String, String, Double)] = [
            ("0.30 s  in from black: Montreal (right), Beirut (left), each under its own sky", short, 0.3),
            ("0.70 s  takeoff from Montreal, the envelope on its rope", short, 0.7),
            ("1.80 s  across the bar on its arc, the contrail behind", short, 1.8),
            ("3.10 s  over Beirut", short, 3.1),
            ("3.55 s  the envelope falls", short, 3.55),
            ("4.15 s  landed and open: a heart", short, 4.15),
            ("4.60 s  the letter unrolls", short, 4.6),
            ("6.00 s  the note (short)", short, 6.0),
            ("6.00 s  a long note: its start", long, 6.0),
            ("9.50 s  a long note sliding", long, 9.5),
            ("6.00 s  an Arabic note (right to left)", arabic, 6.0),
            ("the end: back to black", short, PlaneNoteScene.duration(for: short, width: w) - 0.15),
        ]
        sheet(phases.map { ($0.0, frameAt($0.1, $0.2, width: w).view) }, width: w, mag: w > 900 ? 2 : 3,
              to: path("phases-\(Int(w))"))
    }
    // other times of day
    sheet([("Beirut morning, Montreal night (mid-flight)", frameAt(short, 1.8, date: morning).view),
           ("Beirut morning: the note", frameAt(short, 6, date: morning).view),
           ("sunset in Beirut, Montreal late morning (mid-flight)", frameAt(short, 1.8, date: sunset).view),
           ("sunset in Beirut: the note", frameAt(arabic, 6, date: sunset).view)], width: 988, mag: 2, to: path("times"))

    // the two ends close up: real 2x pixels magnified 6x
    let r = frameAt(short, 6.0)
    let full = pixels(r.view)
    let zoom: CGFloat = 6, cw: CGFloat = 175
    let (close, cg) = newSheet(Int(cw * 2 * zoom) * 2 + 60, Int(H * 2 * zoom) + 50)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = cg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: close.pixelsWide, height: close.pixelsHigh).fill()
    cg.cgContext.interpolationQuality = .none
    let left = full.cgImage!.cropping(to: CGRect(x: 0, y: 0, width: cw * 2, height: H * 2))!
    let right = full.cgImage!.cropping(to: CGRect(x: (988 - cw) * 2, y: 0, width: cw * 2, height: H * 2))!
    cg.cgContext.draw(left, in: CGRect(x: 20, y: 10, width: cw * 2 * zoom, height: H * 2 * zoom))
    cg.cgContext.draw(right, in: CGRect(x: 40 + cw * 2 * zoom, y: 10, width: cw * 2 * zoom, height: H * 2 * zoom))
    label("Beirut (left end)", 20, H * 2 * zoom + 18, size: 18)
    label("Montreal (right end)", 40 + cw * 2 * zoom, H * 2 * zoom + 18, size: 18)
    NSGraphicsContext.restoreGraphicsState()
    save(close, path("cities"))

    // exactly the pixels the Touch Bar shows (2x), unmagnified
    let shots = [frameAt(short, 1.8).view, frameAt(short, 4.15).view, frameAt(long, 9.5).view, frameAt(arabic, 6).view]
    let (real, rg) = newSheet(988 * 2 + 20, (60 + 10) * shots.count + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = rg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: real.pixelsWide, height: real.pixelsHigh).fill()
    for (i, v) in shots.enumerated() {
        rg.cgContext.draw(pixels(v).cgImage!, in: CGRect(x: 10, y: CGFloat(real.pixelsHigh) - CGFloat(i + 1) * 70, width: 988 * 2, height: 60))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(real, path("real"))
}

// ============================================================ 5. GIFs: the whole moment (real 2x pixels)
// The scene runs at 60 fps; a GIF cannot (its delays are in 1/100 s and viewers slow anything under 2/100 s to 1/10 s), so
// it samples the same time-based picture at 30 fps.
func gif(_ msg: String, width: CGFloat, to file: String) -> Int {
    let r = Rig(msg, width: width); r.play()
    var frames: [CGImage] = []
    while r.view.isPlaying {
        r.clock += 1.0 / 30
        if r.view.isTicking || (r.view.wakeAt.map { r.t >= $0 } ?? false) { r.view.tick() }
        frames.append(pixels(r.view).cgImage!)
    }
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: file) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / 30]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
    return frames.count
}
print("\nGIFs: short \(gif(short, width: 988, to: path("short", "gif"))) frames, long \(gif(long, width: 988, to: path("long", "gif"))) frames, Arabic at 572 pt \(gif(arabic, width: 572, to: path("arabic-572", "gif"))) frames")

print(String(format: "\nCOST at %.0f fps while something moves: bitmap 2x %.2f ms a frame (%.1f%% of a core)", PlaneNoteScene.fps, bitmapMs, bitmapMs * PlaneNoteScene.fps / 10)
      + layerMs.map { String(format: "; layer-backed, %@: %.2f ms (%.1f%% of a core)", $0.0 as NSString, $0.1, $0.1 * PlaneNoteScene.fps / 10) }.joined())
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote \(outPath)-style files next to \(outPath)")
if failures > 0 { exit(1) }
