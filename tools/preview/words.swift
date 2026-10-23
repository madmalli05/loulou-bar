import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// The secret words, proved offscreen (src/MomentWords.swift): the word list (every trigger, any case, Arabic with and
// without its marks, no hits inside other words), the view exactly as the app builds it (`WordScene()`, wired for
// taps), each show's timeline on a simulated clock (done exactly once at its end, every haptic once even with late
// frames, nothing after stop(), no timer before play() or after the end, the log never names the word), a real run on
// the main run loop (the timer fires in .common at ~60 fps and stops by itself), the captions inside the bar and clear
// of the characters at 572-1000 pt, both hosts drawing the same pixels, the cached scenery at full resolution (never
// under 2x, even through a context that reports 1x) and the same picture as painting it straight in, the frame cost at
// 60 fps (bitmap and layer-backed window), stills at real size at 988 and 572 pt and a GIF of each show.
//   bash tools/preview.sh words /path/out.png

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}
func newSheet(_ w: Int, _ h: Int) -> (NSBitmapImageRep, NSGraphicsContext) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return (r, NSGraphicsContext(bitmapImageRep: r)!)
}
/// A view drawn the way the bar draws it: through its own draw(), in a host that is flipped or not, at 2x.
func renderView(_ v: NSView, flipped: Bool, scale: CGFloat = 2) -> NSBitmapImageRep {
    let W = v.bounds.width, H = v.bounds.height
    let (rep, g) = newSheet(Int(W * scale), Int(H * scale))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor.black.setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    let cg = g.cgContext
    cg.saveGState()
    cg.scaleBy(x: scale, y: scale)
    if flipped { cg.translateBy(x: 0, y: H); cg.scaleBy(x: 1, y: -1) }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: flipped)
    v.draw(v.bounds)
    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}
func meanDiff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
    var total = 0.0; let n = a.bytesPerRow * a.pixelsHigh
    for k in 0..<n { total += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
    return total / Double(n)
}
/// The largest difference in any channel of any pixel, 0 ... 255.
func maxDiff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Int {
    var m = 0; let n = a.bytesPerRow * a.pixelsHigh
    for k in 0..<n { m = max(m, abs(Int(a.bitmapData![k]) - Int(b.bitmapData![k]))) }
    return m
}
/// The same picture moved `dx`, `dy` pixels (what a cache put back a pixel off would look like).
func shifted(_ a: NSBitmapImageRep, _ dx: CGFloat, _ dy: CGFloat) -> NSBitmapImageRep {
    let (s, g) = newSheet(a.pixelsWide, a.pixelsHigh)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    g.cgContext.draw(a.cgImage!, in: CGRect(x: dx, y: dy, width: CGFloat(a.pixelsWide), height: CGFloat(a.pixelsHigh)))
    NSGraphicsContext.restoreGraphicsState()
    return s
}
func upsideDown(_ a: NSBitmapImageRep) -> NSBitmapImageRep {
    let (fl, fg) = newSheet(a.pixelsWide, a.pixelsHigh)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
    fg.cgContext.translateBy(x: 0, y: CGFloat(a.pixelsHigh)); fg.cgContext.scaleBy(x: 1, y: -1)
    fg.cgContext.draw(a.cgImage!, in: CGRect(x: 0, y: 0, width: a.pixelsWide, height: a.pixelsHigh))
    NSGraphicsContext.restoreGraphicsState()
    return fl
}
func savePNG(_ rep: NSBitmapImageRep, _ path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
func label(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 13) {
    (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: NSColor(white: 0.85, alpha: 1)])
}
/// A seeded random source, so every run throws the same confetti.
func seeded(_ seed: UInt64) -> () -> CGFloat {
    var s = seed &* 2862933555777941757 &+ 3037000493
    return { s = s &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(Double(s >> 11) / Double(1 << 53)) }
}
func writeGIF(_ frames: [CGImage], _ path: String, fps: Double = 30) {
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / fps]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
}

let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }

/// A WordScene built the app's way, on a virtual clock. tick() is called by hand; the real timer never fires because
/// the run loop never runs here.
final class Rig {
    var clock: CFTimeInterval = 100
    var started: CFTimeInterval = 100
    let view = WordScene()
    var haptics: [(firm: Bool, at: Double)] = []
    var dones: [Double] = []
    var logs: [String] = []
    init(_ show: WordShow, width: CGFloat = 988, seed: UInt64 = 7) {
        view.frame = NSRect(x: 0, y: 0, width: width, height: 30)
        view.show = show
        view.now = { [unowned self] in self.clock }
        view.random = seeded(seed)
        view.log = { [unowned self] in self.logs.append($0) }
        view.onHaptic = { [unowned self] f in self.haptics.append((f, self.clock - self.started)) }
    }
    func play() { started = clock; view.play { [unowned self] in self.dones.append(self.clock - self.started) } }
    /// A rig left half-way must not leave its view's timer in the run loop (the real run below would fire it).
    deinit { view.log = { _ in }; view.onHaptic = nil; view.stop() }
    func run(until t: Double, fps: Double = 60, jitter: ((Int) -> Double)? = nil) {
        var n = 0
        while clock - started < t - 1e-9 {
            clock += 1 / fps + (jitter?(n) ?? 0)
            view.tick(); n += 1
        }
    }
}

// ============================================================ 1. the word list
print("1. the words")
do {
    let cases: [(String, WordShow?)] = [
        ("yalla", .dabke), ("Yalla", .dabke), ("YALLA", .dabke), ("yAlLa", .dabke), ("yallah", .dabke), ("Yalla!", .dabke),
        ("(yalla)", .dabke), (" yalla ", .dabke), ("يلا", .dabke), ("يلّا", .dabke), ("يـلا", .dabke), ("يللا", .dabke),
        ("mabrouk", .mabrouk), ("Mabrouk", .mabrouk), ("MABROOK", .mabrouk), ("mabruk", .mabrouk), ("مبروك", .mabrouk),
        ("مَبْرُوك", .mabrouk), ("Mabrouk!!", .mabrouk),
        ("ahweh", .ahweh), ("Ahweh", .ahweh), ("ahwe", .ahweh), ("2ahwe", .ahweh), ("2AHWE", .ahweh), ("2ahweh", .ahweh),
        ("قهوة", .ahweh), ("قهوه", .ahweh), ("قَهْوَة", .ahweh), ("ahwe?", .ahweh),
        // never inside other words, never part of one
        ("yallas", nil), ("ayalla", nil), ("yal", nil), ("yalla yalla", nil), ("yallayalla", nil), ("halla", nil),
        ("ya-lla", nil), ("mabroukat", nil), ("mabrou", nil), ("mmabrouk", nil), ("ahwehji", nil), ("ahw", nil),
        ("2ahwet", nil), ("ahwe2", nil), ("coffee", nil), ("qahwa", nil), ("قهوتي", nil), ("مبروكين", nil), ("يلاه", nil),
        ("", nil), ("   ", nil), ("!!", nil), ("2", nil), ("hello", nil), ("dabke", nil),
    ]
    var wrong: [String] = []
    for (w, want) in cases where WordShow.show(for: w) != want {
        wrong.append("\"\(w)\" -> \(WordShow.show(for: w).map { $0.rawValue } ?? "nil") (want \(want.map { $0.rawValue } ?? "nil"))")
    }
    check("\(cases.count) words: triggers in any case, Arabic with and without marks, and no false hits", wrong.isEmpty,
          wrong.joined(separator: "; "))
    var own = true, total = 0
    for s in WordShow.allCases {
        for w in s.triggers { total += 1; if WordShow.show(for: w) != s { own = false } }
    }
    check("every trigger starts its own show, none is claimed twice", own && WordShow.lookup.count == total,
          "(\(total) triggers, \(WordShow.lookup.count) distinct)")
    let latin = WordShow.allCases.flatMap { $0.triggers }.filter { $0.unicodeScalars.allSatisfy { $0.isASCII } }
    check("the Latin triggers are lowercase", latin.allSatisfy { $0 == $0.lowercased() }, "(\(latin.joined(separator: ", ")))")
    let arabic = WordShow.allCases.map { s in s.triggers.contains { $0.unicodeScalars.contains { (0x0600...0x06FF).contains($0.value) } } }
    check("each show has an Arabic-script trigger", !arabic.contains(false))
    print("  the list: " + WordShow.allCases.map { "\($0.rawValue): \($0.triggers.joined(separator: " / "))" }.joined(separator: "   "))
    print("  the longest trigger is \(WordShow.longestTrigger) characters")
}

// ============================================================ 2. built exactly as the app builds it
print("\n2. the view the app gets from WordScene()")
do {
    let v = WordScene()
    check("WordScene() is wired for taps", tapViewWiringProblem(v) == nil, tapViewWiringProblem(v) ?? "")
    check("988 x 30, top-down, a MomentScene", v.frame.size == NSSize(width: 988, height: 30) && v.isFlipped && (v as AnyObject) is MomentScene)
    var taps = 0
    v.onTap = { taps += 1 }
    _ = v.target?.perform(v.action, with: v)
    check("its action reaches onTap", taps == 1)
    check("no timer before play()", !v.isPlaying)
    check("the clock runs at 60 fps", CelebrationPlayer.fps == 60, "(\(CelebrationPlayer.fps))")
    for s in WordShow.allCases {
        let v = WordScene(); v.show = s
        check("\(s.rawValue): duration \(s.length) s, about 3 s", v.duration == s.length && s.length >= 2.8 && s.length <= 3.6)
    }
}

// ============================================================ 3. the timelines on a simulated clock
print("\n3. timelines (simulated clock)")
for s in WordShow.allCases {
    let plan = WordArt.plan(s)
    let r = Rig(s); r.play()
    check("\(s.rawValue): playing after play()", r.view.isPlaying)
    r.run(until: s.length + 1)
    let frameLate = 1.0 / 60 + 1e-6
    check("\(s.rawValue): done exactly once, within a frame of \(s.length) s", r.dones.count == 1 && r.dones[0] >= s.length - 1e-9 && r.dones[0] < s.length + frameLate,
          String(format: "(%d call(s), at %.3f s)", r.dones.count, r.dones.first ?? -1))
    check("\(s.rawValue): no timer after the end", !r.view.isPlaying)
    let want = plan.haptics.map { $0.firm }
    let late = zip(r.haptics, plan.haptics).map { $0.0.at - $0.1.at }.max() ?? 0
    check("\(s.rawValue): every haptic once, in order, within a frame", r.haptics.map { $0.firm } == want && late >= 0 && late < frameLate,
          "(\(r.haptics.count) haptics: \(r.haptics.map { $0.firm ? "firm" : "light" }.joined(separator: " ")), worst \(Int(late * 1000)) ms late)")
    check("\(s.rawValue): every cue after the first frame and before the end",
          plan.haptics.allSatisfy { $0.at > 0 && $0.at < s.length } && plan.bursts.allSatisfy { $0.at > 0 && $0.at < s.length })
    check("\(s.rawValue): the confetti is gone by the end", r.view.timeline.confetti.isEmpty, "(\(r.view.timeline.confetti.count) left)")
    // a stray tick after the end does nothing
    r.clock += 3; r.view.tick()
    check("\(s.rawValue): a stray tick after the end does nothing", r.dones.count == 1 && r.haptics.count == want.count)

    // late, uneven frames (a busy Mac)
    let j = Rig(s); j.play()
    j.run(until: s.length + 1, jitter: { n in n % 7 == 3 ? 0.21 : (n % 5 == 0 ? 0.04 : 0) })
    check("\(s.rawValue): late, uneven frames: still each haptic once, one done", j.haptics.map { $0.firm } == want && j.dones.count == 1)

    // stop() halfway: no done, no haptic, no timer, and later ticks change nothing
    let h = Rig(s); h.play(); h.run(until: s.length * 0.45)
    let before = h.haptics.count
    h.view.stop()
    let wasStopped = !h.view.isPlaying
    h.run(until: s.length + 2)
    check("\(s.rawValue): stop() halfway: no done, no more haptics, no timer", wasStopped && h.dones.isEmpty && h.haptics.count == before && !h.view.isPlaying,
          "(\(h.haptics.count) haptics, \(h.dones.count) done)")
    // drawing after stop() is not counted as a frame on the bar
    let fd = h.view.framesDrawn
    _ = renderView(h.view, flipped: true)
    check("\(s.rawValue): a frame drawn after stop() is not counted", h.view.framesDrawn == fd)
    // it plays again from the start
    h.play(); h.run(until: s.length + 0.5)
    check("\(s.rawValue): it plays again from the start", h.dones.count == 1 && h.haptics.count == before + want.count)

    // the log: start and end only, and never the word she typed beyond the show's name
    let triggers = Set(WordShow.allCases.flatMap { $0.triggers }).subtracting([s.rawValue])
    let words = Set(r.logs.flatMap { $0.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted) })
    check("\(s.rawValue): two log lines, the show's name only", r.logs.count == 2 && words.isDisjoint(with: triggers) && r.logs.allSatisfy { $0.hasPrefix("words: \(s.rawValue) ") },
          "(\(r.logs.joined(separator: " | ")))")
    check("\(s.rawValue): a stopped show logs that it stopped", h.logs.contains { $0.contains("stopped") })
}

// ============================================================ 4. a real run on the main run loop
print("\n4. a real run (the timer on the main run loop)")
for s in WordShow.allCases {
    let v = WordScene()
    v.show = s
    v.log = { _ in }
    var done = 0, ticks = 0
    let realNow = v.now
    v.now = { ticks += 1; return realNow() }
    let t0 = CACurrentMediaTime()
    v.play { done += 1 }
    var mode = 0
    while CACurrentMediaTime() - t0 < s.length + 0.6 {
        // alternate the modes: the timer is in .common, so it must keep ticking while a touch is tracked
        _ = RunLoop.main.run(mode: mode % 2 == 0 ? .default : .eventTracking, before: Date(timeIntervalSinceNow: 0.05))
        mode += 1
    }
    let fps = Double(ticks) / s.length
    check("\(s.rawValue): done once by itself, timer gone, ~60 fps and no more (also in the event-tracking mode)",
          done == 1 && !v.isPlaying && fps <= 63 && fps > 40, String(format: "(%d tick(s), %.1f per second)", ticks, fps))
}

// ============================================================ 5. layout at the widths the bar can give
print("\n5. layout")
for w in [572, 760, 988, 1000] as [CGFloat] {
    // the dabke's card clear of the line at its furthest, inside the bar
    let d = WordArt.dabkeCard(width: w).rect
    let lineRight = WordArt.dabkeHead(width: w, t: 99) + 14
    let dFits = WordArt.lineWidth(WordShow.dabke.title, WordArt.dabkeCard(width: w).font) <= d.width - 14 + 0.5
    check("\(Int(w)) pt: Yalla! inside the bar, whole, clear of the dabke line", d.minX > lineRight && d.maxX <= w - 4 && dFits,
          String(format: "(line to x %.0f, card %.0f-%.0f)", lineRight, d.minX, d.maxX))
    let m = WordArt.mabroukCard(width: w).rect
    check("\(Int(w)) pt: Mabrouk! centred, the mug and the doctor beside it on the bar", m.minX - 22 - 14 > 0 && m.maxX + 20 + 14 < w,
          String(format: "(card %.0f-%.0f)", m.minX, m.maxX))
    let a = WordArt.ahwehCard(width: w).rect
    let mugX = WordArt.ahwehMugX(width: w)
    var top = CGFloat.infinity
    for k in 0...100 { top = min(top, WordArt.ahwehStream(width: w, s: CGFloat(k) / 100).y) }
    check("\(Int(w)) pt: Ahweh beside the mug, inside the bar; the stream's arc under the top edge", a.minX > mugX + 14 && a.maxX <= w - 4 && top - 2.2 > 0,
          String(format: "(mug at %.0f, card %.0f-%.0f, the stream's top %.1f pt)", mugX, a.minX, a.maxX, top - 2.2))
}
extension WordArt { static func lineWidth(_ s: String, _ f: NSFont) -> CGFloat { CelebrationArt.lineWidth(s, f) } }

// ============================================================ 6. both hosts, and the cost of a frame
print("\n6. hosts and cost")
func frame(_ s: WordShow, at t: Double, width: CGFloat = 988, seed: UInt64 = 11, outfit: MugOutfit = .none) -> WordScene {
    Wardrobe.current = outfit
    let r = Rig(s, width: width, seed: seed); r.play(); r.run(until: t)
    Wardrobe.current = .none
    return r.view
}
for s in WordShow.allCases {
    var worst = 0.0, apart = 999.0
    for k in 1...6 {
        let v = frame(s, at: s.length * Double(k) / 7)
        let a = renderView(v, flipped: false), b = renderView(v, flipped: true)
        worst = max(worst, meanDiff(a, b))
        apart = min(apart, meanDiff(b, upsideDown(b)))
    }
    check("\(s.rawValue): the same picture on a bottom-up and a top-down host", worst < 0.05 && apart > 2,
          String(format: "(worst mean difference %.4f / 255; upside down would be %.1f)", worst, apart))
}
do {
    // bitmap at 2x, the busiest moments (the scenery is painted on the first frame, then put back: timed apart)
    for (s, t) in [(WordShow.dabke, 1.40), (.mabrouk, 0.9), (.ahweh, 1.6)] {
        let v = frame(s, at: t)
        let (_, g) = newSheet(Int(988 * 2), 60)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        g.cgContext.scaleBy(x: 2, y: 2)
        let f0 = CFAbsoluteTimeGetCurrent()
        v.draw(v.bounds)
        let first = (CFAbsoluteTimeGetCurrent() - f0) * 1000
        let n = 120, t0 = CFAbsoluteTimeGetCurrent()
        for _ in 0..<n { v.draw(v.bounds) }
        NSGraphicsContext.restoreGraphicsState()
        let ms = (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1000
        print(String(format: "  %@: %.2f ms a frame at 2x (busiest) -> about %.0f%% of a core at 60 fps, for %.1f s, then nothing (the first frame, painting the scenery: %.2f ms)",
                     s.rawValue as NSString, ms, ms * 60 / 10, s.length, first))
        check("\(s.rawValue): a frame costs under 8 ms at 2x", ms < 8)
        check("\(s.rawValue): within the ~5 ms a frame budget at 60 fps (bitmap, 2x)", ms < 5, String(format: "(%.2f ms)", ms))
    }
    // through a layer-backed window, the way the bar draws it (tools/preview/drawcost.swift)
    for (s, t) in [(WordShow.dabke, 1.40), (.mabrouk, 0.9), (.ahweh, 1.6)] {
        let v = frame(s, at: t)
        let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 988, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 988, height: 30)); root.wantsLayer = true
        win.contentView = root; v.frame = root.bounds; root.addSubview(v)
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
        print(String(format: "  %@ through a layer-backed window: median %.2f ms (~%.0f%% of a core at 60 fps), worst %.2f ms",
                     s.rawValue as NSString, times[20], times[20] * 6, times.last!))
        check("\(s.rawValue): layer-backed median under 12 ms", times[20] < 12)
        check("\(s.rawValue): layer-backed median within the ~5 ms budget at 60 fps", times[20] < 5, String(format: "(%.2f ms)", times[20]))
        let layer = v.scenery.cached(s.rawValue)
        check("\(s.rawValue): through the window the scenery is cached at 2x or more (window \(v.window?.backingScaleFactor ?? 0)x)",
              layer.map { CGFloat($0.image.width) >= 2 * $0.points.width && CGFloat($0.image.height) >= 2 * $0.points.height } ?? false,
              layer.map { "(\($0.image.width) x \($0.image.height) px for \(Int($0.points.width)) x \(Int($0.points.height)) pt)" } ?? "(nothing cached)")
        win.orderOut(nil)
    }
}

// ============================================================ 6b. the cached scenery at full resolution
print("\n6b. the scenery cache (full resolution)")
do {
    for s in WordShow.allCases {
        // built the app's way, drawn through a context that reports 1x (as the real bar's can): still 2x pixels
        let v = frame(s, at: s.length * 0.4)
        check("\(s.rawValue): nothing cached before the first frame", v.scenery.cached(s.rawValue) == nil && v.scenery.builds == 0)
        _ = renderView(v, flipped: true, scale: 1)
        let one = v.scenery.cached(s.rawValue)
        check("\(s.rawValue): drawn through a 1x context, the scenery is cached at >= 2x its point size",
              one.map { CGFloat($0.image.width) >= 2 * $0.points.width && CGFloat($0.image.height) >= 2 * $0.points.height && $0.points.width == 988 } ?? false,
              one.map { "(\($0.image.width) x \($0.image.height) px for \(Int($0.points.width)) x \(Int($0.points.height)) pt)" } ?? "(nothing cached)")
        // the same bitmap serves 2x frames; a 3x context gets a finer one; a narrower bar gets its own
        for _ in 0..<3 { _ = renderView(v, flipped: false); _ = renderView(v, flipped: true) }
        let twice = v.scenery.builds
        _ = renderView(v, flipped: true, scale: 3)
        let three = v.scenery.cached(s.rawValue)
        check("\(s.rawValue): painted once for every 2x frame, again only for a finer context (3x: \(three.map { $0.image.width } ?? 0) px)",
              twice == 1 && v.scenery.builds == 2 && (three.map { CGFloat($0.image.width) >= 3 * $0.points.width } ?? false))
        // cached or painted straight in: the same picture, at 2x and at 1x
        for scale in [2, 1] as [CGFloat] {
            let sc = CelebrationScenery()
            func art(_ cache: CelebrationScenery?) -> NSBitmapImageRep {
                let (rep, g) = newSheet(Int(988 * scale), Int(30 * scale))
                NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
                let cg = g.cgContext
                cg.scaleBy(x: scale, y: scale); cg.translateBy(x: 0, y: 30); cg.scaleBy(x: 1, y: -1)
                NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
                WordArt.draw(s, v.timeline, outfit: .none, headphones: false, in: NSRect(x: 0, y: 0, width: 988, height: 30), scenery: cache)
                NSGraphicsContext.restoreGraphicsState()
                return rep
            }
            _ = art(sc)
            let cached = art(sc), direct = art(nil)
            let d = meanDiff(cached, direct), m = maxDiff(cached, direct)
            let off = min(meanDiff(cached, shifted(direct, 1, 0)), meanDiff(cached, shifted(direct, 0, 1)))
            // at 2x: the same pixels. Through a 1x context the 2x bitmap is filtered down (high quality), which softens hard
            // edges (a floor's top, the pennants) by a pixel where painting at 1x does not: so there, the proof is that it is
            // the same picture in the same place, far closer than the picture one pixel off
            check("\(s.rawValue): at \(Int(scale))x the cached scenery is the same picture as painting it straight in",
                  scale == 2 ? (d < 0.02 && m <= 3) : (d < 2.5 && d < off / 2),
                  String(format: "(mean difference %.4f / 255, at most %d; one pixel off would be %.2f)", d, m, off))
        }
    }
}

// ============================================================ 7. stills at real size
print("\n7. stills")
let shots: [(WordShow, Double, String)] = [
    (.dabke, 0.22, "dabke 0.22 s: in from black, Yalla! pops"), (.dabke, 1.02, "dabke 1.02 s: the kick"),
    (.dabke, 1.43, "dabke 1.43 s: STOMP (dust, the floor ripples out)"), (.dabke, 2.55, "dabke 2.55 s: second bar, stepping on"),
    (.mabrouk, 0.25, "mabrouk 0.25 s: first rockets"), (.mabrouk, 0.75, "mabrouk 0.75 s: Mabrouk! with confetti"),
    (.mabrouk, 1.6, "mabrouk 1.6 s: fireworks all along the bar"), (.mabrouk, 2.6, "mabrouk 2.6 s: the last ones"),
    (.ahweh, 0.45, "ahweh 0.45 s: the rakweh tips"), (.ahweh, 0.85, "ahweh 0.85 s: the stream crosses the bar"),
    (.ahweh, 1.7, "ahweh 1.7 s: pouring, hearts of steam"), (.ahweh, 2.4, "ahweh 2.4 s: the last of it; the mug beams"),
]
for (w, name) in [(988 as CGFloat, "988"), (572, "572")] {
    let rowH = 60 + 26
    let (sheet, g) = newSheet(Int(w * 2) + 20, rowH * shots.count + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.12, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: sheet.pixelsWide, height: sheet.pixelsHigh).fill()
    for (i, s) in shots.enumerated() {
        let y0 = CGFloat(sheet.pixelsHigh - (i + 1) * rowH)
        label(s.2, 10, y0 + 62, size: 14)
        g.cgContext.draw(renderView(frame(s.0, at: s.1, width: w), flipped: true).cgImage!, in: CGRect(x: 10, y: y0, width: w * 2, height: 60))
    }
    NSGraphicsContext.restoreGraphicsState()
    savePNG(sheet, path("sheet-\(name)"))
}
// close-ups: a region of the bar at real 2x pixels, magnified 4x nearest-neighbour
func closeUp(_ v: WordScene, x0: CGFloat, width cw: CGFloat, zoom: CGFloat = 4) -> NSBitmapImageRep {
    let full = renderView(v, flipped: true)
    let crop = full.cgImage!.cropping(to: CGRect(x: x0 * 2, y: 0, width: cw * 2, height: 60))!
    let (out, g) = newSheet(Int(cw * 2 * zoom), Int(60 * zoom))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    g.cgContext.interpolationQuality = .none
    g.cgContext.draw(crop, in: CGRect(x: 0, y: 0, width: cw * 2 * zoom, height: 60 * zoom))
    NSGraphicsContext.restoreGraphicsState()
    return out
}
do {
    let w: CGFloat = 988
    let head = WordArt.dabkeHead(width: w, t: 1.43)
    savePNG(closeUp(frame(.dabke, at: 1.43), x0: head - 110, width: 150), path("zoom-dabke"))
    savePNG(closeUp(frame(.dabke, at: 1.02, outfit: .gradCap), x0: head - 110, width: 150), path("zoom-dabke-gradcap"))
    let m = WordArt.mabroukCard(width: w).rect
    savePNG(closeUp(frame(.mabrouk, at: 1.0), x0: m.minX - 40, width: m.width + 80), path("zoom-mabrouk"))
    savePNG(closeUp(frame(.ahweh, at: 0.9), x0: 0, width: 150), path("zoom-ahweh-pot"))
    savePNG(closeUp(frame(.ahweh, at: 1.9), x0: WordArt.ahwehMugX(width: w) - 40, width: 160), path("zoom-ahweh-mug"))
}

// ============================================================ 8. GIFs
print("\n8. GIFs")
// the show ticks at 60 fps; a GIF cannot hold 60 (browsers slow delays under 2/100 s right down), so every other frame
for s in WordShow.allCases {
    let r = Rig(s, seed: 11); r.play()
    var frames: [CGImage] = []
    frames.append(renderView(r.view, flipped: true).cgImage!)
    var n = 0
    while r.view.isPlaying {
        r.clock += 1.0 / 60; r.view.tick(); n += 1
        if n % 2 == 0 || !r.view.isPlaying { frames.append(renderView(r.view, flipped: true).cgImage!) }
    }
    writeGIF(frames, path(s.rawValue, "gif"))
    print("  \(s.rawValue): \(n) ticks at 60 fps, \(frames.count) frames in the GIF at 30 fps")
}

print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote \(path("sheet-988")), -sheet-572.png, -zoom-*.png, -dabke.gif, -mabrouk.gif, -ahweh.gif")
if failures > 0 { exit(1) }
