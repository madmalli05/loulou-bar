import Cocoa
import UniformTypeIdentifiers
_ = NSApplication.shared

// The mug's wardrobe, offscreen: every outfit with every mood, at the size the bar really shows it, in the greeting
// and in Mug Run; then the checks: nothing pokes out further than the plain mug's steam, both hosts agree, the tap
// zone, and the dress-up timeline (the new outfit at the top of the hop, sparkles gone, quiet again afterwards).

func drawTopDown(_ g: NSGraphicsContext, origin: CGPoint, scale s: CGFloat, height h: CGFloat,
                 flipped: Bool = true, _ body: () -> Void) {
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
func newSheet(_ w: Int, _ h: Int) -> (NSBitmapImageRep, NSGraphicsContext) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return (r, NSGraphicsContext(bitmapImageRep: r)!)
}
func label(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 14) {
    (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: NSColor(white: 0.85, alpha: 1)])
}
func P(_ o: MugOutfit, _ f: (inout MascotPose) -> Void = { _ in }) -> MascotPose { var p = MascotPose(); p.outfit = o; f(&p); return p }
func save(_ rep: NSBitmapImageRep, _ path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print("wrote \(path)")
}

let outPath = CommandLine.arguments[1]
func path(_ suffix: String) -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).png") }
var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}
let outfits = MugOutfit.allCases

// ------------------------------------------------------------ 1. the wardrobe, big
let moods: [(String, (inout MascotPose) -> Void)] = [
    ("awake", { _ in }), ("glance", { $0.look = 0.9 }), ("happy", { $0.mood = .happy }), ("excited", { $0.mood = .excited }),
    ("surprised", { $0.mood = .surprised }), ("sleepy", { $0.mood = .sleepy }), ("napping", { $0.mood = .asleep; $0.zStep = 1 }),
    ("hop", { $0.lift = 3.2; $0.squash = -0.4; $0.look = 0.6 })]
do {
    let s: CGFloat = 4, cw: CGFloat = 46, ch: CGFloat = 30, nameW: CGFloat = 150
    let W = Int(nameW + CGFloat(moods.count) * (cw * s + 8) + 8), H = Int(CGFloat(outfits.count) * (ch * s + 10) + 40)
    let (rep, g) = newSheet(W, H)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    for (j, m) in moods.enumerated() { label(m.0, nameW + CGFloat(j) * (cw * s + 8) + 6, CGFloat(H) - 26) }
    for (i, o) in outfits.enumerated() {
        let oy = CGFloat(H) - 36 - CGFloat(i + 1) * (ch * s + 10)
        label(o.name, 10, oy + ch * s / 2 - 8)
        for (j, m) in moods.enumerated() {
            let ox = nameW + CGFloat(j) * (cw * s + 8)
            drawTopDown(g, origin: CGPoint(x: ox, y: oy), scale: s, height: ch) {
                Palette.track.setFill(); NSRect(x: 0, y: 0, width: cw, height: ch).fill()
                Palette.accent.setFill(); NSRect(x: 0, y: 0, width: cw / 2, height: ch).fill()     // fill | track
                MascotArt.draw(P(o, m.1), feet: CGPoint(x: cw / 2, y: ch - 3.5), height: 17)
            }
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, outPath)
}

// --------------------------------- 2. the bar as the Touch Bar shows it (2x pixels, magnified 3x for the eye)
var keepAlive: [PomodoroEngine] = []
func makeBar(_ phase: PomodoroEngine.Phase, _ progress: Double, _ pose: MascotPose, caption: String? = nil,
             sparkle: CGFloat? = nil) -> PomodoroView {
    let e = PomodoroEngine()
    if phase == .work { e.start(.work, at: Date().addingTimeInterval(-progress * e.workLength)) }
    if phase == .rest { e.start(.rest, at: Date().addingTimeInterval(-progress * e.restLength)) }
    keepAlive.append(e)
    let v = PomodoroView()
    v.frame = NSRect(x: 0, y: 0, width: 330, height: 28)
    v.engine = e
    v.mascot.schedule = { _, _ in }
    v.mascot.frozenPose = pose
    v.mascot.frozenSparkleAge = sparkle
    if let c = caption { v.showCaption(c, for: 60) }
    return v
}
func barPixels(_ v: PomodoroView, flipped: Bool = true, scale: CGFloat = 2) -> NSBitmapImageRep {
    let (b, bg) = newSheet(Int(330 * scale), Int(28 * scale))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
    drawTopDown(bg, origin: .zero, scale: scale, height: 28, flipped: flipped) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: 330, height: 28).fill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 330, height: 28)).addClip()      // the real view clips to its bounds
        v.draw(v.bounds)
    }
    NSGraphicsContext.restoreGraphicsState()
    return b
}
do {
    let mag: CGFloat = 3, show: CGFloat = 250                       // the left 250pt of the 330pt bar
    let rowH = 28 * 2 * mag + 30
    let states: [(String, PomodoroEngine.Phase, Double, (inout MascotPose) -> Void, Bool)] = [
        ("idle, just picked", .idle, 0, { $0.mood = .happy }, true),
        ("focus 40%", .work, 0.40, { $0.look = 0.6 }, false)]
    let W = Int(CGFloat(states.count) * (show * 2 * mag + 20) + 20), H = Int(rowH * CGFloat(outfits.count) + 10)
    let (rep, g) = newSheet(W, H)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    for (i, o) in outfits.enumerated() {
        let y0 = CGFloat(H) - CGFloat(i + 1) * rowH
        for (j, st) in states.enumerated() {
            let v = makeBar(st.1, st.2, P(o, st.3), caption: st.4 ? o.name : nil)
            let px = barPixels(v)
            let ox = 20 + CGFloat(j) * (show * 2 * mag + 20)
            label("\(o.name): \(st.0)", ox, y0 + 28 * 2 * mag + 6, size: 13)
            if let crop = px.cgImage?.cropping(to: CGRect(x: 0, y: 0, width: show * 2, height: 56)) {
                g.cgContext.interpolationQuality = .none
                g.cgContext.draw(crop, in: CGRect(x: ox, y: y0, width: show * 2 * mag, height: 56 * mag))
            }
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, path("bar"))
}

// ----------------------------------------------- 3. in the greeting and in Mug Run
let ecgW = ECGGreetingView.preferredWidth, z = ECGGreetingView.mugZone
func greetingFrame(_ o: MugOutfit, t: Double, scale sc: CGFloat) -> CGImage? {
    Wardrobe.current = o
    let v = ECGGreetingView(); v.frame = NSRect(x: 0, y: 0, width: ecgW, height: 30)
    v.text = "Good morning, Loulou"; v.prepare(.welcome); v.seek(t)
    let (fr, fg) = newSheet(Int(ecgW * sc), Int(30 * sc))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
    let cg = fg.cgContext
    cg.translateBy(x: 0, y: 30 * sc); cg.scaleBy(x: sc, y: -sc)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
    NSColor.black.setFill(); NSRect(x: 0, y: 0, width: ecgW, height: 30).fill()
    v.draw(v.bounds)
    NSGraphicsContext.restoreGraphicsState()
    Wardrobe.current = .none
    return fr.cgImage?.cropping(to: CGRect(x: (ecgW - z) * sc, y: 0, width: z * sc, height: 30 * sc))   // the mug's zone
}
func gameEngine(apex: Bool) -> MugRunEngine {
    let e = MugRunEngine(width: MugRunView.preferredWidth)
    e.random = { 0.5 }
    e.debugSetRunTime(3)
    if apex {
        e.tap()
        var best: CGFloat = 0
        for _ in 0..<400 { e.step(1.0 / 960); if e.lift < best { break }; best = e.lift }
    }
    return e
}
func gameFrame(_ o: MugOutfit, apex: Bool, scale sc: CGFloat) -> CGImage? {
    Wardrobe.current = o
    let e = gameEngine(apex: apex)
    let W = e.width, H = MugRunEngine.height
    let (rep, g) = newSheet(Int(W * sc), Int(H * sc))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor.black.setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    drawTopDown(g, origin: .zero, scale: sc, height: H) { MugRunArt.draw(e, in: NSRect(x: 0, y: 0, width: W, height: H)) }
    NSGraphicsContext.restoreGraphicsState()
    Wardrobe.current = .none
    return rep.cgImage?.cropping(to: CGRect(x: 0, y: 0, width: 110 * sc, height: H * sc))
}
do {
    let sc: CGFloat = 6, gap: CGFloat = 14
    let colW = max(z, 110) * sc
    let W = Int(3 * (colW + gap) + 20), H = Int(CGFloat(outfits.count) * (30 * sc + 30) + 20)
    let (rep, g) = newSheet(W, H)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    for (i, o) in outfits.enumerated() {
        let y0 = CGFloat(H) - CGFloat(i + 1) * (30 * sc + 30)
        let shots: [(String, CGImage?, CGFloat)] = [
            ("greeting, waving", greetingFrame(o, t: 7.62, scale: sc), z * sc),
            ("Mug Run, running", gameFrame(o, apex: false, scale: sc), 110 * sc),
            ("Mug Run, top of the jump", gameFrame(o, apex: true, scale: sc), 110 * sc)]
        for (j, s) in shots.enumerated() {
            let ox = 10 + CGFloat(j) * (colW + gap)
            label("\(o.name): \(s.0)", ox, y0 + 30 * sc + 6, size: 13)
            if let img = s.1 { g.cgContext.draw(img, in: CGRect(x: ox, y: y0, width: s.2, height: 30 * sc)) }
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, path("places"))
}

// ------------------------------------------------------------------ 4. checks
print("\nchecks:")

// a. nothing pokes out further than the plain mug's steam does, wherever the mug is drawn
func topEdge(_ draw: () -> Void, canvas: CGFloat = 80, sc: CGFloat = 4) -> (top: Double, left: Double, right: Double) {
    let (b, bg) = newSheet(Int(canvas * sc), Int(canvas * sc))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
    drawTopDown(bg, origin: .zero, scale: sc, height: canvas) { draw() }
    NSGraphicsContext.restoreGraphicsState()
    var top = Int.max, left = Int.max, right = 0
    for y in 0..<b.pixelsHigh { for x in 0..<b.pixelsWide where b.bitmapData![y * b.bytesPerRow + x * 4 + 3] > 128 {
        top = min(top, y); left = min(left, x); right = max(right, x) } }
    return (Double(top) / Double(sc), Double(left) / Double(sc), Double(right + 1) / Double(sc))
}
struct Place { let name: String; let height: CGFloat; let lift: CGFloat; let squash: CGFloat }
let places = [Place(name: "pomodoro, hop apex", height: 17, lift: 3.2, squash: -0.4),
              Place(name: "greeting, hop apex", height: 18, lift: 3.2, squash: -0.4),
              Place(name: "Mug Run, jump apex", height: 11, lift: 14.9, squash: -0.28)]
for pl in places {
    let base = topEdge { MascotArt.draw(P(.none) { $0.lift = pl.lift; $0.squash = pl.squash; $0.mood = .excited }, feet: CGPoint(x: 40, y: 60), height: pl.height) }
    var worst = -99.0, worstName = ""
    for o in outfits where o != .none {
        for mood in [MascotMood.neutral, .excited, .happy, .asleep, .surprised] {
            let e = topEdge { MascotArt.draw(P(o) { $0.lift = pl.lift; $0.squash = pl.squash; $0.mood = mood; $0.zStep = 3 }, feet: CGPoint(x: 40, y: 60), height: pl.height) }
            // the nap's Z floats above everything on purpose (the plain mug's does too): judge the outfit, not the Z
            if mood == .asleep { continue }
            let over = base.top - e.top
            if over > worst { worst = over; worstName = "\(o.rawValue) \(mood)" }
        }
    }
    check("\(pl.name): no outfit reaches higher than the plain mug's steam", worst <= 0.3,
          String(format: "(highest: %@, %+.2f pt vs the steam)", worstName as NSString, worst))
}

// a2. the sparkles stay inside the bar, even with the mug at its far left end (where it stands while idle)
do {
    var minX = 99.0, minY = 99.0
    for age in stride(from: 0.0, through: 0.85, by: 0.02) {
        // the bar's top-left corner sits at (40, 26) on this canvas
        let e = topEdge { MascotArt.drawSparkles(age: CGFloat(age), feet: CGPoint(x: 40 + 16, y: 26 + 24.5)) }
        if e.top < 99 { minY = min(minY, e.top - 26); minX = min(minX, e.left - 40) }
    }
    check("the sparkles stay inside the bar's left end and under its top edge", minX >= 0 && minY >= 0,
          String(format: "(nearest: %.1f pt from the left edge, %.1f pt from the top)", minX, minY))
}

// b. both hosts draw the same picture
do {
    var worst = 0.0
    for o in outfits {
        for v in [makeBar(.idle, 0, P(o) { $0.mood = .happy }, caption: o.name, sparkle: 0.35),
                  makeBar(.work, 0.45, P(o) { $0.lift = 3.2; $0.squash = -0.4 })] {
            let a = barPixels(v, flipped: false), b = barPixels(v, flipped: true)
            let n = a.bytesPerRow * a.pixelsHigh
            var t = 0.0
            for k in 0..<n { t += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
            worst = max(worst, t / Double(n))
        }
    }
    check("bottom-up and top-down hosts draw the same bar for every outfit", worst < 1.0, String(format: "(worst mean difference %.4f / 255)", worst))
}

// c. where a tap counts as "on the mug"
do {
    let idle: CGFloat = 16                       // where it stands on the idle bar (r.minX + 16)
    check("idle: a tap on the mug's middle, its handle, its left edge", PomodoroView.onMug(16, mugAt: idle) && PomodoroView.onMug(26, mugAt: idle) && PomodoroView.onMug(3, mugAt: idle))
    check("idle: a tap just right of the mug or on 'Tap to focus' still starts a session", !PomodoroView.onMug(32, mugAt: idle) && !PomodoroView.onMug(165, mugAt: idle))
    check("running: the mug at 200 takes 186-214, the rest of the bar stops the session", PomodoroView.onMug(186, mugAt: 200) && PomodoroView.onMug(214, mugAt: 200) && !PomodoroView.onMug(184, mugAt: 200) && !PomodoroView.onMug(300, mugAt: 200))
}

// d. the wardrobe goes round
do {
    var o = MugOutfit.none, seen: [MugOutfit] = []
    for _ in 0..<outfits.count { seen.append(o); o = o.next }
    check("tapping goes through all \(outfits.count) and back to just coffee", o == .none && Set(seen).count == outfits.count,
          "(" + seen.map { $0.name }.joined(separator: " > ") + " > ...)")
    Wardrobe.enabled = false
    Wardrobe.current = .none
    Wardrobe.wear(.glasses)
    check("without --wardrobe nothing changes and nothing is saved", Wardrobe.current == .none)
}

// e. the dress-up timeline, in simulated time
final class World {
    var t = Date(timeIntervalSince1970: 1_800_000_000)
    var queue: [(Date, () -> Void)] = []
    var changes: [Date] = []
    func schedule(_ d: TimeInterval, _ f: @escaping () -> Void) { queue.append((t.addingTimeInterval(d), f)) }
    func run(for seconds: TimeInterval) {
        let end = t.addingTimeInterval(seconds)
        while let i = queue.indices.min(by: { queue[$0].0 < queue[$1].0 }), queue[i].0 <= end {
            let (when, f) = queue.remove(at: i); t = when; f()
        }
        t = end
    }
}
func animator(_ w: World, seed: UInt64) -> MascotAnimator {
    let a = MascotAnimator()
    var s = seed
    a.now = { w.t }
    a.schedule = { d, f in w.schedule(d, f) }
    a.random = { r in
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return r.lowerBound + (r.upperBound - r.lowerBound) * Double(s >> 11) / Double(1 << 53)
    }
    a.onChange = { w.changes.append(w.t) }
    return a
}
do {
    let w = World(); let a = animator(w, seed: 11)
    a.update(phase: .idle, progress: 0); a.follow(16); w.run(for: 3)
    let t0 = w.t
    a.dressUp(.headphones)
    w.run(for: 0.15)
    let before = a.currentPose.outfit
    w.run(for: 0.15)
    let after = a.currentPose.outfit, happyMid = a.currentPose.mood == .happy, sparkling = a.currentSparkleAge != nil
    w.run(for: 1.2)
    let sparkleGone = a.currentSparkleAge == nil, moodBack = a.currentPose.mood != .happy
    let busy = w.changes.filter { $0 >= t0 && $0 < t0.addingTimeInterval(1.1) }.count
    let n0 = w.changes.count
    w.run(for: 20)
    let calm = Double(w.changes.count - n0) / 20 * 60
    check("the new outfit goes on at the top of the hop, not before", before == .none && after == .headphones)
    check("it shows it off (happy, sparkling) and then settles", happyMid && sparkling && sparkleGone && moodBack)
    check("frames only during the hop and the sparkles", busy <= 36 && calm < 150,
          String(format: "(%d redraws in the first 1.1 s; then %.0f /min, as before)", busy, calm))
    a.paused = true
    a.dressUp(.gradCap)
    check("dressed while its bar is hidden: the outfit is simply on", a.currentPose.outfit == .gradCap || a.outfit == .gradCap)
    let n1 = w.changes.count; w.run(for: 60)
    check("paused: no redraws", w.changes.count - n1 <= 1)
}

// ------------------------------------- 5. a GIF: tap, tap, tap... through the whole wardrobe on the idle bar
do {
    let w = World(); let e = PomodoroEngine(); keepAlive.append(e)
    let v = PomodoroView(); v.frame = NSRect(x: 0, y: 0, width: 330, height: 28); v.engine = e
    let a = v.mascot
    var s: UInt64 = 5
    a.now = { w.t }
    a.schedule = { d, f in w.schedule(d, f) }
    a.random = { r in s = s &* 6364136223846793005 &+ 1442695040888963407
        return r.lowerBound + (r.upperBound - r.lowerBound) * Double(s >> 11) / Double(1 << 53) }
    _ = barPixels(v)
    w.run(for: 1)
    let fps = 30.0, segment = 1.5, show: CGFloat = 170, sc: CGFloat = 4
    var frames: [CGImage] = []
    var o = MugOutfit.none
    for seg in 0..<outfits.count {
        o = o.next
        a.dressUp(o); v.showCaption(o.name, for: 60)
        for f in 0..<Int(segment * fps) {
            if seg == outfits.count - 1 && f > Int(0.9 * fps) { break }
            w.run(for: 1 / fps)
            let px = barPixels(v, scale: sc)
            if let crop = px.cgImage?.cropping(to: CGRect(x: 0, y: 0, width: show * sc, height: 28 * sc)) { frames.append(crop) }
        }
    }
    let gif = outPath.replacingOccurrences(of: ".png", with: "-dressup.gif")
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: gif) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1 / fps]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
    print("wrote \(gif) (\(frames.count) frames)")
}

print(failures == 0 ? "\nWARDROBE OK" : "\n\(failures) CHECK(S) FAILED")
