import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// The secret disco, proved offscreen: the five-tap combo, the beat timeline in virtual time (every beat once, even
// with late frames), that the clock runs at 60 fps only while it plays, stops by itself and calls back once, both
// hosts, a frame's cost (in a 2x bitmap and through a layer-backed window, at 572 pt and her bar's 988 pt), the mug
// and its shades at real size, stills of the whole bar and an animated GIF of the whole show.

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

let W = DiscoView.preferredWidth, H: CGFloat = 30
var costLine = ""
let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }

/// A seeded random source, so every run throws the same confetti.
func seeded(_ seed: UInt64) -> () -> CGFloat {
    var s = seed &* 2862933555777941757 &+ 3037000493
    return { s = s &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(Double(s >> 11) / Double(1 << 53)) }
}

/// A DiscoView on a virtual clock. `frames` = the moments tick() runs at.
final class Rig {
    var clock: CFTimeInterval = 100
    let view = DiscoView()
    var beats: [(Int, Double)] = []
    var completions = 0
    var started: CFTimeInterval = 100
    init(seed: UInt64 = 7) {
        view.now = { [unowned self] in self.clock }
        view.scene.random = seeded(seed)
        view.onBeat = { [unowned self] i in self.beats.append((i, self.clock - 100)) }
    }
    func play() { started = clock; view.play { [unowned self] in self.completions += 1 } }
    func run(until t: Double, fps: Double = 60, jitter: ((Int) -> Double)? = nil) {
        var n = 0
        while clock - started < t {
            clock += 1 / fps + (jitter?(n) ?? 0)
            view.tick(); n += 1
        }
    }
}

// ============================================================ 1. the five-tap combo
print("the five-tap combo (5 taps inside 2 s):")
do {
    var c = TapCombo()
    let quick = [0.0, 0.3, 0.6, 0.9, 1.2].map { c.register(at: $0) }
    check("five quick taps: only the fifth fires", quick == [false, false, false, false, true], "\(quick)")
    check("it starts over after firing", c.streak == 0)
    let again = [1.4, 1.6, 1.8, 2.0].map { c.register(at: $0) }
    check("four more taps right after do not fire again", again == [false, false, false, false] && c.streak == 4, "(streak \(c.streak))")

    var slow = TapCombo()
    let s = stride(from: 0.0, through: 9.0, by: 1.0).map { slow.register(at: $0) }
    check("a tap a second (her normal use) never fires", !s.contains(true), "(streak stays \(slow.streak))")

    var edge = TapCombo()
    let e = [0.0, 0.5, 1.0, 1.5, 2.0].map { edge.register(at: $0) }
    check("5 taps spanning exactly 2.0 s fire", e.last == true)

    var late = TapCombo()
    let l = [0.0, 0.6, 1.2, 1.8, 2.4].map { late.register(at: $0) }
    check("5 taps spanning 2.4 s do not", l.last == false, "(streak \(late.streak))")
    check("...but one more quick tap makes the last five fit", late.register(at: 2.5))

    var lone = TapCombo()
    _ = lone.register(at: 0); _ = lone.register(at: 0.4)
    let afterPause = lone.register(at: 5)
    check("a pause forgets the taps before it", !afterPause && lone.streak == 1, "(streak \(lone.streak))")
}

// ============================================================ 1b. the view and its clock
print("\nthe view and its clock:")
do {
    check("DiscoView() is wired for Touch Bar taps", tapViewWiringProblem(DiscoView()) == nil, tapViewWiringProblem(DiscoView()) ?? "")
    let v = DiscoView()
    check("before it plays: no timer", v.frameInterval == nil)
    var done = 0
    v.play { done += 1 }
    check("playing: a 60 fps timer", v.frameInterval.map { abs($0 - 1.0 / 60) < 1e-9 } ?? false,
          v.frameInterval.map { String(format: "(every %.2f ms)", $0 * 1000) } ?? "(none)")
    let before = v.timerFires
    RunLoop.main.run(until: Date().addingTimeInterval(1.0))
    let fired = v.timerFires - before
    check("a real second on the main run loop: ~60 frames, the show 1 s along", (50...61).contains(fired) && abs(v.scene.t - 1) < 0.1,
          String(format: "(%d frames, scene at %.2f s)", fired, v.scene.t))
    v.stop()
    let after = v.timerFires
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    check("stopped: the timer is gone and stays quiet", v.frameInterval == nil && v.timerFires == after && done == 0)
    // finished: the clock stops by itself (virtual time, so this does not take 13 s)
    let r = Rig(); r.play(); r.run(until: DiscoScene.length + 0.5)
    check("finished: no timer", r.view.frameInterval == nil && !r.view.isPlaying)
}

// ============================================================ 2. the timeline in virtual time
print("\nthe timeline (virtual clock, 60 fps):")
do {
    let r = Rig(); r.play()
    var confettiAt: [Double: Int] = [:]
    var maxPieces = 0
    let reveal = DiscoScene.reveal, encore = DiscoScene.encore, end = DiscoScene.length
    while r.clock - 100 < end + 1 {
        r.clock += 1.0 / 60; r.view.tick()
        let t = r.view.scene.t
        for m in [0.45, 0.55, reveal - 0.05, reveal + 0.05, encore + 0.05, end - 0.01] where abs(t - m) < 1.0 / 120 { confettiAt[m] = r.view.scene.confetti.count }
        maxPieces = max(maxPieces, r.view.scene.confetti.count)
    }
    let idx = r.beats.map { $0.0 }
    check("\(DiscoScene.beats) beats, each once, in order", idx == Array(0..<DiscoScene.beats), "\(idx.count) beats")
    let late = r.beats.map { b in b.1 - (DiscoScene.firstBeat + Double(b.0) * DiscoScene.beatLength) }.max() ?? 99
    check("each beat fires within one frame of its time", late >= 0 && late < 1.0 / 60 + 1e-9, String(format: "(worst %.1f ms late)", late * 1000))
    check("confetti from the ball on the first beat", (confettiAt[0.45] ?? -1) == 0 && (confettiAt[0.55] ?? 0) > 20,
          "(\(confettiAt[0.45] ?? -1) before, \(confettiAt[0.55] ?? -1) after)")
    check("confetti over the note when it appears", (confettiAt[reveal + 0.05] ?? 0) >= 50, "(\(confettiAt[reveal + 0.05] ?? -1) pieces)")
    check("...and again when it comes back over the fireworks", (confettiAt[encore + 0.05] ?? 0) >= 50, "(\(confettiAt[encore + 0.05] ?? -1) pieces)")
    check("all confetti gone before the end", (confettiAt[end - 0.01] ?? 1) == 0)
    check("the clock stopped by itself, and called back once", !r.view.isPlaying && r.completions == 1,
          "(playing \(r.view.isPlaying), \(r.completions) callback(s))")

    // late, uneven frames (a busy Mac): still every beat exactly once, and still one callback
    let j = Rig(); j.play()
    j.run(until: DiscoScene.length + 1, fps: 60, jitter: { n in n % 7 == 3 ? 0.21 : (n % 5 == 0 ? 0.04 : 0) })
    check("with late, uneven frames: still every beat once, one callback", j.beats.map { $0.0 } == Array(0..<DiscoScene.beats) && j.completions == 1)

    // ticks after the end change nothing; stop() cancels the callback
    j.clock += 5; j.view.tick()
    check("a stray tick after the end does nothing", j.completions == 1 && j.beats.count == DiscoScene.beats)
    let s = Rig(); s.play(); s.run(until: 3); s.view.stop(); s.run(until: DiscoScene.length + 2)
    check("stop() halfway: no more beats, no callback", s.completions == 0 && s.beats.count == 6 && !s.view.isPlaying,
          "(\(s.beats.count) beats, \(s.completions) callbacks)")
    // replay from the start works (the scene restarts)
    j.play(); j.run(until: DiscoScene.length + 1)
    check("it can play again from the start", j.completions == 2 && j.beats.count == 2 * DiscoScene.beats)

    // the timeline is the clock's, not the frame count's: at 30 fps or 60 the show is the same length, and
    // every beat lands at the same moment (within a frame)
    let half = Rig(); half.play(); half.run(until: DiscoScene.length + 1, fps: 30)
    let full = Rig(); full.play(); full.run(until: DiscoScene.length + 1, fps: 60)
    let beatGap = zip(half.beats, full.beats).map { abs($0.1 - $1.1) }.max() ?? 99
    check("the same show at 30 fps and 60 fps: nothing speeds up", half.beats.count == full.beats.count && beatGap < 1.0 / 30 + 1e-9 && half.completions == 1 && full.completions == 1,
          String(format: "(beats at most %.1f ms apart)", beatGap * 1000))

    let frames = Int((DiscoScene.length * 60).rounded())
    print(String(format: "  frames while it plays: ~%d (60 fps for %.0f s), then none", frames, DiscoScene.length))
}

// ============================================================ 3. the note fits, whatever the bar gives it
print("\nthe note:")
do {
    func textWidth(_ s: String, _ f: NSFont) -> CGFloat { (s as NSString).size(withAttributes: [.font: f]).width }
    for w in [W, 520, 640] as [CGFloat] {
        let (r, f) = DiscoArt.card(DiscoScene().message, width: w)
        let ball = DiscoArt.ballCentre(width: w)
        let whole = textWidth(DiscoScene().message, f) <= r.width - 12 + 0.5     // the rect is rounded to whole points
        check("at \(Int(w)) pt: inside the bar, clear of the ball, the whole text in the pill",
              r.minX > ball.x + DiscoArt.ballRadius + 2 && r.maxX <= w - 4 && whole,
              String(format: "(x %.0f-%.0f, font %.1f pt)", r.minX, r.maxX, f.pointSize))
    }
    // a text too long even at 9 pt: the pill stays on the bar and the text is cut short inside it (no white text past the pill)
    let long = "✨ You found the secret, Loulou! Ahmad says hi from Montreal and loves you 💜"
    let (r, f) = DiscoArt.card(long, width: W)
    let lr = Rig(seed: 5); lr.view.message = long; lr.play(); lr.run(until: 6.2)    // after the confetti has gone
    let (pix, pg) = newSheet(Int(W * 2), Int(H * 2))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = pg
    drawTopDown(pg, origin: .zero, scale: 2, height: H) { lr.view.draw(lr.view.bounds) }
    NSGraphicsContext.restoreGraphicsState()
    var spill = 0
    for y in Int(r.minY * 2)..<Int(r.maxY * 2) {
        for x in Int((r.maxX + 1) * 2)..<pix.pixelsWide {
            let c = pix.colorAt(x: x, y: y)!
            if c.redComponent > 0.85 && c.greenComponent > 0.85 && c.blueComponent > 0.85 { spill += 1 }
        }
    }
    check("a much longer text shrinks, then is cut short inside the pill", r.maxX <= W - 4 && spill == 0,
          String(format: "(font %.1f pt, needs %.0f pt of %.0f; %d white pixels past the pill)", f.pointSize, textWidth(long, f), r.width - 12, spill))
    let (mr, _) = DiscoArt.card(DiscoScene().message, width: W)
    let s = DiscoScene()
    var mugRight: CGFloat = 0
    for k in 0..<Int(DiscoScene.time(ofBeat: DiscoScene.dabkeBeat) * 60) { s.advance(to: Double(k) / 60); mugRight = max(mugRight, DiscoArt.dancer(s, width: W).feet.x + 14) }
    check("the dancing mug never reaches the ball or the note", mugRight < DiscoArt.ballCentre(width: W).x - DiscoArt.ballRadius && mugRight < mr.minX,
          String(format: "(mug's right edge at most %.0f pt)", mugRight))
}

// ============================================================ 3b. the dabke line stays clear of the note
do {
    for w in [W, 1000] as [CGFloat] {
        let card = DiscoArt.card(DiscoScene().message, width: w).rect
        let head = max(DiscoArt.doctorX(width: w), min(w * 0.62, card.minX - 26))
        check("at \(Int(w)) pt: the dabke ends with the doctor clear of the note", head + 12 < card.minX,
              String(format: "(her raised arm by x %.0f, the note from x %.0f)", head + 12, card.minX))
    }
}

// ============================================================ 4. the dancer: never above the bar's top edge
do {
    // the mug with shades at every frame, unclipped on a transparent sheet: find the highest painted pixel
    let s = DiscoScene()
    var top = CGFloat.infinity, when = 0.0
    let sc: CGFloat = 2, pad: CGFloat = 20
    for k in 0..<Int(DiscoScene.time(ofBeat: DiscoScene.dabkeBeat) * 60) {
        s.advance(to: Double(k) / 60)
        let (pose, feet, drop) = DiscoArt.dancer(s, width: W)
        guard drop == 0 else { continue }                       // the shades dropping on start above the bar, on purpose
        let (rep, g) = newSheet(Int(60 * sc), Int((H + pad) * sc))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        drawTopDown(g, origin: .zero, scale: sc, height: H + pad) {
            let f = CGPoint(x: 30, y: feet.y + pad)
            MascotArt.draw(pose, feet: f, height: DiscoArt.mugHeight)
            DiscoArt.drawSunglasses(pose: pose, feet: f, height: DiscoArt.mugHeight, drop: 0)
        }
        NSGraphicsContext.restoreGraphicsState()
        let data = rep.bitmapData!
        rowLoop: for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide where data[y * rep.bytesPerRow + x * 4 + 3] > 40 {
                let pt = CGFloat(y) / sc - pad
                if pt < top { top = pt; when = s.t }
                break rowLoop
            }
        }
    }
    check("the dancing mug (hop, stretch, steam) stays under the bar's top edge", top >= 0,
          String(format: "(highest pixel %.1f pt from the top, at %.2f s)", top, when))
}

// ============================================================ 4b. the doctor (party hat, arms up) under the top edge too
do {
    var top = CGFloat.infinity, worst = ""
    let sc: CGFloat = 2, pad: CGFloat = 20
    for (dance, name) in [(DoctorArt.Dance.disco, "disco"), (.dabkeLead, "dabke"), (.cheer, "cheer")] {
        for k in 0..<48 {
            let t = Double(k) / 24, beat = k / 12, phase = CGFloat(k % 12) / 12
            let (rep, g) = newSheet(Int(60 * sc), Int((H + pad) * sc))
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
            drawTopDown(g, origin: .zero, scale: sc, height: H + pad) {
                DoctorArt.drawDancer(dance, x: 30, feet: DiscoArt.floorTop + 3.6 + pad, t: t, beat: beat, phase: phase)
            }
            NSGraphicsContext.restoreGraphicsState()
            let data = rep.bitmapData!
            rowLoop: for y in 0..<rep.pixelsHigh {
                for x in 0..<rep.pixelsWide where data[y * rep.bytesPerRow + x * 4 + 3] > 40 {
                    let pt = CGFloat(y) / sc - pad
                    if pt < top { top = pt; worst = name }
                    break rowLoop
                }
            }
        }
    }
    check("the doctor (hat, raised arms, handkerchief) stays under the bar's top edge", top >= 0,
          String(format: "(highest pixel %.1f pt from the top, %@)", top, worst))
}

// ============================================================ 5. both hosts, and a frame's cost
print("\nhosts and cost:")
func viewPixels(_ v: DiscoView, flipped: Bool, scale: CGFloat = 2) -> NSBitmapImageRep {
    let (b, bg) = newSheet(Int(W * scale), Int(H * scale))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
    drawTopDown(bg, origin: .zero, scale: scale, height: H, flipped: flipped) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        v.draw(v.bounds)
    }
    NSGraphicsContext.restoreGraphicsState()
    return b
}
do {
    var worst = 0.0, flippedApart = 999.0
    for t in [0.3, 1.1, 2.6, 4.2, 5.5, 7.1, 8.4, 9.9, 11.2, 12.1] {
        let r = Rig(seed: 3); r.play(); r.run(until: t)
        let a = viewPixels(r.view, flipped: false), b = viewPixels(r.view, flipped: true)
        worst = max(worst, meanDiff(a, b))
        // and how far apart a picture and its upside-down self are, to show the comparison would catch a flip
        let (fl, fg) = newSheet(Int(W * 2), Int(H * 2))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
        fg.cgContext.translateBy(x: 0, y: H * 2); fg.cgContext.scaleBy(x: 1, y: -1)
        fg.cgContext.draw(b.cgImage!, in: CGRect(x: 0, y: 0, width: W * 2, height: H * 2))
        NSGraphicsContext.restoreGraphicsState()
        flippedApart = min(flippedApart, meanDiff(b, fl))
    }
    check("the same picture on a bottom-up and a top-down host", worst < 0.5,
          String(format: "(worst mean difference %.4f / 255; upside down would be %.1f)", worst, flippedApart))

    // the pre-drawn layers (the wall, the floor's tiles for the beat, the note once it has popped in) must give the
    // same picture as drawing everything in full, at every stage of the show
    var layerWorst = 0.0, layerFlip = 999.0
    for t in [0.2, 1.37, 3.1, 4.6, 6.3, 7.3, 8.05, 9.9, 11.2, 12.7] {
        let r = Rig(seed: 3); r.play(); r.run(until: t)
        let cached = viewPixels(r.view, flipped: true)
        DiscoArt.usesLayers = false
        let full = viewPixels(r.view, flipped: true), fullUp = viewPixels(r.view, flipped: false)
        DiscoArt.usesLayers = true
        layerWorst = max(layerWorst, meanDiff(cached, full))
        let (fl, fg) = newSheet(Int(W * 2), Int(H * 2))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
        fg.cgContext.translateBy(x: 0, y: H * 2); fg.cgContext.scaleBy(x: 1, y: -1)
        fg.cgContext.draw(fullUp.cgImage!, in: CGRect(x: 0, y: 0, width: W * 2, height: H * 2))
        NSGraphicsContext.restoreGraphicsState()
        layerFlip = min(layerFlip, meanDiff(full, fl))
    }
    check("pre-drawn layers: the same picture as drawing it all in full", layerWorst < 0.5,
          String(format: "(worst mean difference %.4f / 255; upside down would be %.1f)", layerWorst, layerFlip))
    // full resolution: layers built through a context that reports 1x are still 2x (a width not drawn yet, so they
    // are built here; at 4.0 s the beat is lit and the note has popped in, so every layer is in use)
    do {
        let lw: CGFloat = 700
        let r = Rig(seed: 3); r.view.frame = NSRect(x: 0, y: 0, width: lw, height: H); r.play(); r.run(until: 4.0)
        let (_, g1) = newSheet(Int(lw), Int(H))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g1
        drawTopDown(g1, origin: .zero, scale: 1, height: H) { r.view.draw(r.view.bounds) }
        NSGraphicsContext.restoreGraphicsState()
        let ls = DiscoArt.cachedLayers
        let ok = ls.count == 4 && ls.allSatisfy { CGFloat($0.image.width) >= 2 * $0.points.width - 0.01 && CGFloat($0.image.height) >= 2 * $0.points.height - 0.01 }
        check("built through a 1x context: every pre-drawn layer is at least 2x", ok,
              "(" + ls.map { String(format: "%@ %.0fx%.0f pt -> %dx%d px", $0.slot, $0.points.width, $0.points.height, $0.image.width, $0.image.height) }.joined(separator: ", ") + ")")
        check("the scale rule: max(2, the window's, the context's)",
              DiscoArt.cacheScale(context: 1, backing: nil) == 2 && DiscoArt.cacheScale(context: 1, backing: 1) == 2 &&
              DiscoArt.cacheScale(context: 1, backing: 3) == 3 && DiscoArt.cacheScale(context: 2.5, backing: 2) == 2.5)
    }

    // the busiest moments of each act: the note up over the disco with confetti flying, the dabke line stomping,
    // the fireworks with the note back and its confetti; at the 572 pt it starts at and the 988 pt of her bar
    let moments: [(String, Double)] = [("disco + note", 2.7), ("dabke stomp", 8.05), ("fireworks + note", 10.9)]
    var worstBitmap = 0.0, worstLayer = 0.0, layerBacking: CGFloat = 0
    for bw in [W, 988] as [CGFloat] {
        var parts: [String] = []
        for (name, at) in moments {
            let r = Rig(seed: 3); r.view.frame = NSRect(x: 0, y: 0, width: bw, height: H); r.play(); r.run(until: at)
            let (_, g) = newSheet(Int(bw * 2), Int(H * 2))
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
            let n = 120, t0 = CFAbsoluteTimeGetCurrent()
            for _ in 0..<n { drawTopDown(g, origin: .zero, scale: 2, height: H) { r.view.draw(r.view.bounds) } }
            NSGraphicsContext.restoreGraphicsState()
            let ms = (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1000
            // the bar's way: the show running on (60 fps steps) in a layer-backed window. Three rounds from the same
            // moment, keeping the lowest median: what the frame costs, not what a busy Mac (other builds, a virus
            // scan) happened to steal from one round
            let l = (0..<3).map { _ -> (median: Double, worst: Double, backing: CGFloat) in
                let q = Rig(seed: 3); q.view.frame = NSRect(x: 0, y: 0, width: bw, height: H); q.play(); q.run(until: at)
                return layerBackedCost(q.view, width: bw) { _ in q.clock += 1.0 / 60; q.view.tick() }
            }.min { $0.median < $1.median }!
            worstBitmap = max(worstBitmap, ms); worstLayer = max(worstLayer, l.median); layerBacking = l.backing
            parts.append(String(format: "%@ %.2f / %.2f ms", name, ms, l.median))
        }
        print(String(format: "  at %.0f pt (2x bitmap / layer-backed %.0fx, median): ", bw, layerBacking) + parts.joined(separator: ", "))
    }
    costLine = String(format: "busiest frame %.2f ms in a 2x bitmap, %.2f ms layer-backed (median) -> %.1f%% of a core at 60 fps, for the 13 s show only",
                      worstBitmap, worstLayer, core60(max(worstBitmap, worstLayer)))
    print("  frame cost: " + costLine)
    check("the busiest frame costs under 5 ms, both ways, even at 988 pt", max(worstBitmap, worstLayer) < 5,
          String(format: "(%.2f ms)", max(worstBitmap, worstLayer)))
}

// ============================================================ 6. stills at real size (2x pixels, magnified 3x with nearest-neighbour)
func frameImage(at t: Double, scale: CGFloat = 2, seed: UInt64 = 11) -> NSBitmapImageRep {
    let r = Rig(seed: seed); r.play(); r.run(until: t)
    return viewPixels(r.view, flipped: true, scale: scale)
}
do {
    let shots: [(String, Double)] = [
        ("0.25 s  the ball drops in; the mug stares, its shades on their way down", 0.25),
        ("0.62 s  first beat: lights on, confetti from the ball", 0.62),
        ("2.35 s  dancing (hop to the right), floor lit on the beat", 2.35),
        ("2.75 s  every other bar: the disco point", 2.75),
        ("4.12 s  halfway: Ahmad's note pops up with confetti", 4.12),
        ("5.30 s  the note stays, sparkles at its corners", 5.30),
        ("7.20 s  last beat: the final pose", 7.20),
        ("7.75 s  fading back to black", 7.75),
    ]
    let mag: CGFloat = 3, rowH = H * 2 * mag + 30
    let sw = Int(W * 2 * mag) + 40
    let (rep, g) = newSheet(sw, Int(rowH * CGFloat(shots.count)) + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    for (i, s) in shots.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - CGFloat(i + 1) * rowH
        label(s.0, 20, y0 + H * 2 * mag + 6, size: 16)
        g.cgContext.draw(frameImage(at: s.1).cgImage!, in: CGRect(x: 20, y: y0, width: W * 2 * mag, height: H * 2 * mag))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, outPath)

    // the whole bar at exactly the pixels the Touch Bar shows (2x), unmagnified
    let (real, rg) = newSheet(Int(W * 2) + 20, Int(H * 2) * 3 + 40)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = rg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: real.pixelsWide, height: real.pixelsHigh).fill()
    for (i, t) in [2.75, 4.6, 7.2].enumerated() {
        rg.cgContext.draw(frameImage(at: t).cgImage!, in: CGRect(x: 10, y: CGFloat(real.pixelsHigh) - 10 - CGFloat(i + 1) * (H * 2 + 10), width: W * 2, height: H * 2))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(real, path("real"))

    // the mug in its shades, close up: real size (2x) magnified 6x
    let poses: [(String, Double)] = [("shades dropping", 0.3), ("on the beat (squash)", 1.02), ("mid-hop", 1.25),
                                     ("happy", 1.75), ("disco point", 2.62), ("final pose", 7.3)]
    let cw: CGFloat = 46, zoom: CGFloat = 6
    let (close, cg) = newSheet(Int(CGFloat(poses.count) * (cw * 2 * zoom + 16)) + 16, Int(H * 2 * zoom) + 40)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = cg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: close.pixelsWide, height: close.pixelsHigh).fill()
    cg.cgContext.interpolationQuality = .none
    for (i, p) in poses.enumerated() {
        let r = Rig(seed: 11); r.play(); r.run(until: p.1)
        let feetX = DiscoArt.dancer(r.view.scene, width: W).feet.x
        let full = viewPixels(r.view, flipped: true)
        let crop = full.cgImage!.cropping(to: CGRect(x: (feetX - cw / 2) * 2, y: 0, width: cw * 2, height: H * 2))!
        let ox = 16 + CGFloat(i) * (cw * 2 * zoom + 16)
        cg.cgContext.draw(crop, in: CGRect(x: ox, y: 10, width: cw * 2 * zoom, height: H * 2 * zoom))
        label(p.0, ox, H * 2 * zoom + 16, size: 16)
    }
    NSGraphicsContext.restoreGraphicsState()
    save(close, path("mug"))
}

// ============================================================ 7. the whole scene as a GIF (real 2x pixels; the show runs at
// 60 fps, the GIF keeps every other frame: a GIF cannot show 60)
do {
    let r = Rig(seed: 11); r.play()
    var frames: [CGImage] = []
    var n = 0
    while r.view.isPlaying {
        r.clock += 1.0 / 60; r.view.tick(); n += 1
        if n % 2 == 1 { frames.append(viewPixels(r.view, flipped: true).cgImage!) }
    }
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path("scene", "gif")) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / 30]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
    print("\nGIF: \(frames.count) frames")
}

print("\nframe cost: " + costLine)
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote \(outPath), -real.png, -mug.png and -scene.gif")
if failures > 0 { exit(1) }
