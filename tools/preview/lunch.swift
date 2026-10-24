import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// Sunday lunch, proved offscreen (src/FamilyLunch.swift): both views exactly as the app builds them (`SundayLunchScene()`,
// `SundayLunchView()`, wired for taps); the moment on a simulated clock (done once at its end, every haptic once even with
// late frames, nothing after stop(), plays again, two log lines and nothing personal in them); the script itself (who
// is where when, the dishes travel from hand to hand with the hands really meeting, every hand within reach and never
// clamped by FamilyArt, no tall dish in front of a face, everyone back at the table and every dish down at the end, the
// bubbles inside the bar, the layout at 572-1000 pt); the ongoing lunch's input on a simulated clock (taps by touch and
// by release only, de-duped; a DRAG slides a dish; a tap on a dish passes it; the grill, more food, the toast, the ‹; the
// siesta holds still with no timer and a touch wakes it; a long random afternoon loses nothing); a real run on the main
// run loop at ~60 fps; both hosts drawing the same pixels; the frame cost at 60 fps (2x bitmap and a layer-backed
// window); the cached layers and sprites at >= 2x even through a 1x context and the same picture as painting straight
// in; stills of every state at real 2x size at 988 and 572 pt, close-ups, GIFs.
//   bash tools/preview.sh lunch /path/out.png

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
func renderView(_ v: NSView, flipped: Bool = true, scale: CGFloat = 2) -> NSBitmapImageRep {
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
/// Pure drawing at 2x, top-down, `w` x `h` points.
func drawTopDown(_ w: CGFloat, _ h: CGFloat = 30, scale: CGFloat = 2, _ body: () -> Void) -> NSBitmapImageRep {
    let (rep, g) = newSheet(Int(w * scale), Int(h * scale))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    let cg = g.cgContext
    cg.scaleBy(x: scale, y: scale); cg.translateBy(x: 0, y: h); cg.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
    body()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}
func meanDiff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
    var total = 0.0; let n = a.bytesPerRow * a.pixelsHigh
    for k in 0..<n { total += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
    return total / Double(n)
}
func maxDiff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Int {
    var m = 0; let n = a.bytesPerRow * a.pixelsHigh
    for k in 0..<n { m = max(m, abs(Int(a.bitmapData![k]) - Int(b.bitmapData![k]))) }
    return m
}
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
func seeded(_ seed: UInt64) -> () -> CGFloat {
    var s = seed &* 2862933555777941757 &+ 3037000493
    return { s = s &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(Double(s >> 11) / Double(1 << 53)) }
}
func writeGIF(_ frames: [CGImage], _ path: String, fps: Double) {
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / fps]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
}
/// A stretch of a 2x render, magnified nearest-neighbour (every real pixel a block).
func closeUp(_ full: NSBitmapImageRep, x0: CGFloat, width cw: CGFloat, zoom: CGFloat = 4) -> NSBitmapImageRep {
    let x = max(0, min(CGFloat(full.pixelsWide) / 2 - cw, x0))
    let crop = full.cgImage!.cropping(to: CGRect(x: x * 2, y: 0, width: cw * 2, height: 60))!
    let (out, g) = newSheet(Int(cw * 2 * zoom), Int(60 * zoom))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    g.cgContext.interpolationQuality = .none
    g.cgContext.draw(crop, in: CGRect(x: 0, y: 0, width: cw * 2 * zoom, height: 60 * zoom))
    NSGraphicsContext.restoreGraphicsState()
    return out
}
func crop(_ full: NSBitmapImageRep, x0: CGFloat, width cw: CGFloat) -> CGImage {
    let x = max(0, min(CGFloat(full.pixelsWide) / 2 - cw, x0))
    return full.cgImage!.cropping(to: CGRect(x: x * 2, y: 0, width: cw * 2, height: 60))!
}
/// One figure alone (as the scene draws it), at 4x, for comparing hand positions.
func figureAlone(_ F: LunchFigure, front: CGPoint?, back: CGPoint?) -> NSBitmapImageRep {
    drawTopDown(70, 34, scale: 4) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.translateBy(x: 35 - F.x, y: 0)
        FamilyArt.draw(F.member, pose: F.pose, feet: F.feet, t: F.poseT, facing: F.facing, walking: F.walking,
                       seated: F.seated, prop: F.prop, frontHand: front, backHand: back)
    }
}

let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }
let names = FamilyMember.allCases.map(\.name)

/// The moment, built the app's way, on a virtual clock (the run loop never runs here, so the real timer never fires).
final class MomentRig {
    var clock: CFTimeInterval = 100
    var started: CFTimeInterval = 100
    let view = SundayLunchScene()
    var haptics: [(firm: Bool, at: Double)] = []
    var dones: [Double] = []
    var logs: [String] = []
    var taps = 0
    init(width: CGFloat = 988) {
        view.frame = NSRect(x: 0, y: 0, width: width, height: 30)
        view.now = { [unowned self] in self.clock }
        view.log = { [unowned self] in self.logs.append($0) }
        view.onHaptic = { [unowned self] f in self.haptics.append((f, self.clock - self.started)) }
        view.onTap = { [unowned self] in self.taps += 1 }
    }
    func play() { started = clock; view.play { [unowned self] in self.dones.append(self.clock - self.started) } }
    deinit { view.log = { _ in }; view.onHaptic = nil; view.stop() }
    func run(until t: Double, fps: Double = 60, jitter: ((Int) -> Double)? = nil) {
        var n = 0
        while clock - started < t - 1e-9 {
            clock += 1 / fps + (jitter?(n) ?? 0)
            view.tick(); n += 1
        }
    }
}
func momentAt(_ t: Double, width: CGFloat = 988) -> MomentRig {
    let r = MomentRig(width: width); r.play(); r.run(until: t); return r
}

/// The ongoing lunch, built the app's way, on a virtual clock.
final class ViewRig {
    var clock: CFTimeInterval = 500
    let view = SundayLunchView()
    var haptics: [(firm: Bool, at: Double)] = []
    var exits = 0, touches = 0
    var logs: [String] = []
    init(width: CGFloat = 988, seed: UInt64 = 3) {
        view.frame = NSRect(x: 0, y: 0, width: width, height: 30)
        view.now = { [unowned self] in self.clock }
        view.random = seeded(seed)
        view.log = { [unowned self] in self.logs.append($0) }
        view.onHaptic = { [unowned self] f in self.haptics.append((f, self.clock)) }
        view.onExit = { [unowned self] in self.exits += 1 }
        view.onTouch = { [unowned self] in self.touches += 1 }
    }
    deinit { view.log = { _ in }; view.paused = true }
    var t: Double { view.stageTime }
    func run(_ seconds: Double, fps: Double = 60) {
        let end = clock + seconds
        while clock < end - 1e-9 { clock += 1 / fps; if view.isTicking { view.tick() } }
    }
    func tapTouch(_ x: CGFloat, id: Int = 1) {
        view.touchDown([(x: x, id: AnyHashable(id))])
        clock += 0.08
        view.touchUp([(x: x, id: AnyHashable(id))], cancelled: false)
        clock += 0.05
        view.release(atX: x)
    }
    func tapRelease(_ x: CGFloat) { view.release(atX: x) }
    /// The family has a life of its own: wait (at most `limit` s) until these are all at their places with nothing planned.
    func waitFree(_ who: [FamilyMember] = LunchLayout.order, limit: Double = 20) {
        var waited = 0.0
        while waited < limit && !who.allSatisfy({ view.stage.isFree($0, at: t) }) { run(0.1); waited += 0.1 }
    }
}

// ============================================================ 1. built exactly as the app builds them
print("1. the views the app gets from SundayLunchScene() and SundayLunchView()")
do {
    let m = SundayLunchScene()
    check("SundayLunchScene() is wired for taps", tapViewWiringProblem(m) == nil, tapViewWiringProblem(m) ?? "")
    var taps = 0
    m.onTap = { taps += 1 }
    _ = m.target?.perform(m.action, with: m)
    check("SundayLunchScene(): 988 x 30, top-down, its action reaches onTap, no timer before play()",
          m.frame.size == NSSize(width: 988, height: 30) && m.isFlipped && taps == 1 && !m.isPlaying)
    let v = SundayLunchView()
    check("SundayLunchView() is wired for taps", tapViewWiringProblem(v) == nil && gameWiringProblem(v) == nil, tapViewWiringProblem(v) ?? "")
    var exits = 0
    v.onExit = { exits += 1 }
    v.log = { _ in }
    check("SundayLunchView(): 988 x 30, top-down, asks for the touches themselves, paused and no timer at first",
          v.frame.size == NSSize(width: 988, height: 30) && v.isFlipped && v.allowedTouchTypes.contains(.direct) && v.paused && !v.isTicking && v.framesDrawn == 0)
    v.release(atX: 10)
    check("its ‹ (the first 28 pt) calls onExit", exits == 1)
    v.paused = true
    check("both run at 60 fps", CelebrationPlayer.fps == 60 && SundayLunchView.fps == 60)
}

// ============================================================ 2. the moment on a simulated clock
print("\n2. the moment (simulated clock)")
let length = SundayLunchScene().duration
do {
    check("about 14 s", length > 13.5 && length < 15.2, String(format: "(%.2f s)", length))
    let r = MomentRig(); r.play()
    check("playing after play()", r.view.isPlaying)
    r.run(until: length + 1)
    let late = 1.0 / 60 + 1e-6
    check("done exactly once, within a frame of the end, no timer after", r.dones.count == 1 && r.dones[0] >= length - 1e-9 && r.dones[0] < length + late && !r.view.isPlaying,
          String(format: "(%d call(s), at %.3f s)", r.dones.count, r.dones.first ?? -1))
    let plan = r.view.stage.haptics
    let want = plan.map(\.firm)
    let worst = zip(r.haptics, plan).map { $0.0.at - $0.1.t }.max() ?? 0
    check("haptics: the pot's thump, Loulou's arrival (two), a FIRM one on the clink; each once, in order, within a frame",
          want == [false, false, false, true] && r.haptics.map(\.firm) == want && worst >= 0 && worst < late,
          "(\(r.haptics.map { String(format: "%@ %.2f s", $0.firm ? "firm" : "light", $0.at) }.joined(separator: ", ")))")
    r.clock += 3; r.view.tick()
    check("a stray tick after the end does nothing", r.dones.count == 1 && r.haptics.count == want.count)
    check("two log lines, 'lunch: ...', nobody's name in them", r.logs.count == 2 && r.logs.allSatisfy { l in l.hasPrefix("lunch: ") && !names.contains { l.contains($0) } },
          "(\(r.logs.joined(separator: " | ")))")
    let j = MomentRig(); j.play()
    j.run(until: length + 1, jitter: { n in n % 7 == 3 ? 0.21 : (n % 5 == 0 ? 0.04 : 0) })
    check("late, uneven frames: still each haptic once, one done", j.haptics.map(\.firm) == want && j.dones.count == 1)
    let h = MomentRig(); h.play(); h.run(until: length * 0.45)
    let before = h.haptics.count
    h.view.stop()
    let stopped = !h.view.isPlaying
    h.run(until: length + 2)
    let fd = h.view.framesDrawn
    _ = renderView(h.view)
    check("stop() halfway: no done, no more haptics, no timer, later frames not counted",
          stopped && h.dones.isEmpty && h.haptics.count == before && !h.view.isPlaying && h.view.framesDrawn == fd)
    h.play(); h.run(until: length + 0.5)
    check("it plays again from the start", h.dones.count == 1 && h.haptics.count == before + want.count)
}

// ============================================================ 3. the script
print("\n3. the script: who is where, the dishes from hand to hand")
do {
    let r = MomentRig(); r.play()
    let s = r.view.stage
    let L = s.layout, o = L.origin
    func doing(_ m: FamilyMember, _ t: Double) -> LunchAct.Doing { s.act(m, at: t).doing }
    func isPose(_ m: FamilyMember, _ t: Double, _ p: FamilyPose) -> Bool {
        let F = s.figure(m, at: t); return F.pose == p
    }
    let pot = s.items.first { $0.dish == .mloukhiyeh }!.id, riz = s.items.first { $0.dish == .riz }!.id
    let mashawi = s.items.first { $0.dish == .mashawi }!.id, knafeh = s.items.first { $0.dish == .knafeh }!.id
    let tab = s.items.first { $0.dish == .tabbouleh }!.id
    let f02 = s.figure(.mama, at: 0.2)
    check("0.2 s: Mama in the doorway with the riz a djej; Ahmad and Loulou still inside; Baba at the grill",
          abs(f02.x - L.door) < 0.5 && f02.held?.item == riz && f02.alpha < 1 && s.figure(.ahmad, at: 0.2).alpha == 0 &&
          s.figure(.loulou, at: 0.2).alpha == 0 && { if case .grill = doing(.baba, 0.2) { return true }; return false }())
    let potDown = s.items[pot].places.first { if case .table = $0.place { return true }; return false }?.t ?? -1
    check("Ahmad carries the pot out of the door, sets it down by ~4 s (the thump), then flexes",
          s.place(pot, at: 2.0) == .held(.ahmad) && abs(potDown - s.haptics[0].t) < 1e-9 && potDown < 4.2 &&
          s.tableX(pot, at: 4.5).map { abs($0 - (o + 57.5)) < 0.01 } == true && isPose(.ahmad, 5.6, .flex) && !s.figure(.ahmad, at: 5.6).seated,
          String(format: "(down at %.2f s)", potDown))
    check("Yasso flips her curls; Mama waves", isPose(.yasso, 1.5, .hairFlip) && isPose(.mama, 3.5, .wave))
    check("Baba grills, takes the mashawi off and brings it (the grill empty after)",
          s.place(mashawi, at: 3.4) == .held(.baba) && s.tableX(mashawi, at: 5).map { abs($0 - (o + 109.75)) < 0.01 } == true && !s.grillLoaded(at: 4) && s.grillLoaded(at: 1))
    let arrive = s.items[knafeh].places.first { $0.place == .held(.loulou) }!.t
    let cheering = [FamilyMember.yasso, .mama, .ahmad, .baba].allSatisfy { isPose($0, arrive + 0.9, .cheer) && s.figure($0, at: arrive + 0.9).seated }
    check("Loulou arrives late (after 6 s) at the door with knafeh; the four at the table cheer; 'Loulou!' over Yasso",
          arrive > 6 && abs(s.figure(.loulou, at: arrive + 0.1).x - L.door) < 0.5 && cheering &&
          s.bubbles.contains { $0.text == "Loulou!" && $0.from <= arrive + 0.9 && $0.until > arrive + 0.9 },
          String(format: "(at %.2f s)", arrive))
    // the tabbouleh: Ahmad -> Loulou -> Mama, and at each change of hands the two hands meet
    let holders = s.items[tab].places.compactMap { e -> (FamilyMember, Double)? in if case .held(let m) = e.place { return (m, e.t) }; return nil }
    check("the tabbouleh goes Ahmad, Loulou, Mama, and down by the door", holders.map(\.0) == [.ahmad, .loulou, .mama] &&
          s.tableX(tab, at: length).map { abs($0 - L.door) < 0.6 } == true)
    var gap: CGFloat = 0
    for (i, (m, t)) in holders.enumerated() where i > 0 {
        let a = s.figure(holders[i - 1].0, at: t - 1e-6), b = s.figure(m, at: t + 1e-6)
        if let ha = a.front, let hb = b.front { gap = max(gap, hypot(ha.x - hb.x, ha.y - hb.y)) } else { gap = 99 }
    }
    check("at each hand-off the giver's and the receiver's hands meet (within 1.5 pt)", gap < 1.5, String(format: "(worst %.2f pt apart)", gap))
    // every frame: hands within reach, no tall dish in front of a face
    var short: CGFloat = 0, shortAt = 0.0, faceHit = ""
    var t = 0.0
    while t <= length {
        for m in LunchLayout.order {
            let F = s.figure(m, at: t)
            if F.shortfall > short { short = F.shortfall; shortAt = t }
            if F.seated && !F.sinking {
                for it in s.items where it.dish.height > 3.05 {
                    if let ix = s.tableX(it.id, at: t), abs(ix - F.x) < it.dish.halfWidth + 3.8 { faceHit = "\(it.dish.rawValue) before \(m.name) at \(t)" }
                }
            }
        }
        t += 1.0 / 60
    }
    check("every hand reaches its dish in every frame (no hand stops short of what it holds)", short < 0.8, String(format: "(at most %.2f pt short, at %.2f s)", short, shortAt))
    check("no tall dish ever stands in front of a face", faceHit.isEmpty, faceHit)
    // FamilyArt never clamps a hand the stage sent: pushing each target 0.6 pt further moves the hand (sampled every 0.2 s)
    var samples = 0, clamped = [String]()
    t = 0.1
    while t <= length {
        for m in LunchLayout.order {
            let F = s.figure(m, at: t)
            guard F.alpha > 0.5, F.front != nil || F.back != nil else { continue }
            func push(_ p: CGPoint?, _ side: FamilyHand) -> CGPoint? {
                guard let p else { return nil }
                let j = LunchStage.joint(F, side), d = max(0.01, hypot(p.x - j.x, p.y - j.y))
                return CGPoint(x: p.x + (p.x - j.x) / d * 0.6, y: p.y + (p.y - j.y) / d * 0.6)
            }
            let a = figureAlone(F, front: F.front, back: F.back)
            if F.front != nil, maxDiff(a, figureAlone(F, front: push(F.front, .front), back: F.back)) == 0 { clamped.append(String(format: "%@ front %.1f", m.name, t)) }
            if F.back != nil, maxDiff(a, figureAlone(F, front: F.front, back: push(F.back, .back))) == 0 { clamped.append(String(format: "%@ back %.1f", m.name, t)) }
            samples += 1
        }
        t += 0.2
    }
    check("FamilyArt never had to stop a hand short (\(samples) hands sampled)", clamped.isEmpty, clamped.prefix(6).joined(separator: ", "))
    // the toast
    let clink = s.haptics.last!.t
    let raised = LunchLayout.order.allSatisfy { m in
        let F = s.figure(m, at: clink)
        return F.held.map { s.items[$0.item].dish == .glass && $0.base.y < LunchArt.tableTop - 4 } ?? false
    }
    check("on the clink all five hold their lemonade up; 'Sahtein!'; sparkles over the glasses", raised &&
          s.bubbles.contains { $0.text == "Sahtein!" && $0.from <= clink && $0.until > clink } && s.bursts.count == 5)
    // the end
    let endOK = LunchLayout.order.allSatisfy { s.isFree($0, at: length) && s.figure($0, at: length).seated && abs(s.figure($0, at: length).x - L.seat($0)) < 0.01 }
    let glassesBack = LunchLayout.order.allSatisfy { m in s.tableX(s.glasses[m]!, at: length).map { abs($0 - LunchStage.glassSpot(m, L)) < 0.01 } ?? false }
    let dishesDown = s.items.allSatisfy { s.tableX($0.id, at: length) != nil }
    check("at the end everyone is at their place eating, every glass back, every dish on the table", endOK && glassesBack && dishesDown &&
          s.tableX(riz, at: length).map { abs($0 - (o + 11)) < 0.01 } == true && s.tableX(knafeh, at: length).map { abs($0 - L.seat(.loulou)) < 0.01 } == true)
    // the bubbles stay inside the bar at every width
    var inside = true
    for w in [572, 760, 988, 1000] as [CGFloat] {
        let st = LunchStage.sundayMoment(layout: LunchLayout(width: w, left: 0)).stage
        for b in st.bubbles {
            let br = LunchArt.bubbleRect(b.text, x: b.x, width: w)
            if br.minX < 2 || br.maxX > w - 2 || br.minY < 0 || br.maxY > 9 { inside = false }
        }
    }
    check("every bubble inside the bar at 572, 760, 988 and 1000 pt", inside)
    for w in [572, 988, 1000] as [CGFloat] {
        for left in [0, 28] as [CGFloat] {
            let l = LunchLayout(width: w, left: left)
            check("\(Int(w)) pt\(left > 0 ? " (after the ‹)" : ""): the family, the door and the grill in the middle, the table end to end",
                  l.familyTable.lowerBound > left + 2.5 && l.familyTable.upperBound < w - 2.5 && l.facade.lowerBound > left &&
                  abs((l.seat(.yasso) - 12 + l.grill + 14) / 2 - (left + w) / 2) < 1 && l.table.lowerBound == left + 2.5,
                  String(format: "(family %.0f-%.0f, table %.0f-%.0f)", l.familyTable.lowerBound, l.familyTable.upperBound, l.table.lowerBound, l.table.upperBound))
        }
    }
    check("the moment's timing does not depend on the width", abs(LunchStage.sundayMoment(layout: LunchLayout(width: 572, left: 0)).length - length) < 1e-9)
}

// ============================================================ 4. the ongoing lunch (simulated clock)
print("\n4. the ongoing lunch: taps, drags, the siesta (simulated clock)")
do {
    let r = ViewRig()
    check("paused: no timer", !r.view.isTicking)
    r.view.paused = false
    check("shown: a 60 fps clock", r.view.isTicking && abs((r.view.frameInterval ?? 0) - 1.0 / 60) < 1e-9)
    r.run(1)
    r.view.paused = true
    check("paused again: no timer; 'lunch: open at 988 pt' and 'lunch: closed' in the log", !r.view.isTicking &&
          r.logs.contains("lunch: open at 988 pt") && r.logs.contains { $0.hasPrefix("lunch: closed") })
    r.view.paused = false
    let s = r.view.stage, l = s.layout
    // release-only taps (the touches never come)
    r.tapRelease(l.seat(.ahmad))
    check("a tap that arrives only as a release: Ahmad flexes (once), a light haptic", r.view.stage.figure(.ahmad, at: r.t + 0.3).pose == .flex && r.view.taps == 1 && r.haptics.last.map { !$0.firm } == true)
    r.run(4)
    // touches + the release that follows: one action
    r.waitFree([.yasso])
    let n0 = r.view.taps
    r.tapTouch(l.seat(.yasso))
    check("a tap by touch, then its release: Yasso flips her curls, acted on once", r.view.stage.figure(.yasso, at: r.t + 0.3).pose == .hairFlip && r.view.taps == n0 + 1)
    r.run(4)
    for m in [FamilyMember.baba, .mama, .loulou] {
        r.waitFree([m])
        r.tapTouch(l.seat(m))
        let p = r.view.stage.figure(m, at: r.t + 0.3).pose
        check("a tap on \(m.name): \(m.signature.rawValue)", p == m.signature, "(\(p.rawValue))")
        r.run(3.5)
    }
    // a drag: finger on the pot, moved 60 pt, lifted, then the release action
    let pot = s.items.first { $0.dish == .mloukhiyeh }!.id
    r.waitFree()
    let x0 = s.tableX(pot, at: r.t)!
    let taps0 = r.view.taps
    r.view.touchDown([(x: x0 + 1, id: AnyHashable(7))])
    for k in 1...30 { r.clock += 1.0 / 60; r.view.touchMoved([(x: x0 + 1 + CGFloat(k) * 2, id: AnyHashable(7))]); r.view.tick() }
    let during = s.place(pot, at: r.t)
    r.view.touchUp([(x: x0 + 61, id: AnyHashable(7))], cancelled: false)
    r.clock += 0.05
    r.view.release(atX: x0 + 61)
    let landed = s.tableX(pot, at: r.t)
    check("a DRAG: the pot lifts, follows the finger 60 pt along the table and lands there; the release after it does nothing",
          during == .dragged && landed.map { abs($0 - (x0 + 60)) < 0.6 } == true && r.view.drags == 1 && r.view.taps == taps0,
          String(format: "(from %.1f to %.1f)", x0, landed ?? -1))
    r.run(3)
    // a finger that hardly moves on a dish is a tap: the dish goes down the table
    let riz = s.items.first { $0.dish == .riz }!.id
    r.waitFree()
    let rx = s.tableX(riz, at: r.t)!
    r.view.touchDown([(x: rx, id: AnyHashable(8))])
    r.view.touchMoved([(x: rx + 2, id: AnyHashable(8))])
    r.clock += 0.08
    r.view.touchUp([(x: rx + 2, id: AnyHashable(8))], cancelled: false)
    let passer = s.items[riz].places.last { if case .held = $0.place { return true }; return false }
    r.run(7)
    let rx2 = s.tableX(riz, at: r.t)
    check("a tap on the riz (the finger moved 2 pt: still a tap): it goes hand to hand and lands further down",
          passer != nil && rx2.map { abs($0 - rx) > 15 } == true && r.view.drags == 1, String(format: "(from %.1f to %.1f)", rx, rx2 ?? -1))
    // the grill, more food, the toast
    r.tapTouch(l.grill)
    r.run(0.25)
    check("a tap on the grill: the coals flare", s.flare(at: r.t) > 0.5, String(format: "(%.2f)", s.flare(at: r.t)))
    r.run(3)
    r.waitFree([.mama])
    let count0 = s.items.count
    r.tapTouch(l.left + 12)
    r.run(7)
    let added = s.items.count == count0 + 1 ? s.tableX(count0, at: r.t) : nil
    check("a tap at the left end: Mama goes in and brings another dish to the table", added != nil && s.isFree(.mama, at: r.t),
          added.map { String(format: "(%@ at %.1f)", s.items[count0].dish.rawValue, $0) } ?? "")
    r.run(2)
    r.waitFree()
    let firm0 = r.haptics.filter(\.firm).count
    r.tapTouch(l.width - 20)
    r.run(1.2)
    check("a tap at the right end: everyone toasts, a firm haptic on the clink", r.haptics.filter(\.firm).count == firm0 + 1 && s.bubbles.last?.text == "Sahtein!")
    r.run(3)
    // the ‹ by touch: once
    let e0 = r.exits
    r.tapTouch(10)
    check("the ‹ by touch and its release: onExit once", r.exits == e0 + 1)
    // the siesta: once all five are back at their places after 75 s untouched
    r.run(SundayLunchView.siestaAfter)
    var waited = 0.0
    while !r.logs.contains(where: { $0.contains("dozes off") }) && waited < 15 { r.run(0.1); waited += 0.1 }
    r.run(2.0)          // they nod off one after the other, 0.45 s apart
    let dozing = LunchLayout.order.allSatisfy { r.view.stage.isDozing($0, at: r.t) || r.view.stage.figure($0, at: r.t).pose == .yawn }
    r.run(8)
    let still = r.view.isStill && !r.view.isTicking
    let t0 = r.view.stageTime
    r.clock += 20
    check("untouched for \(Int(SundayLunchView.siestaAfter)) s the family yawns and dozes off", dozing)
    check("then the picture holds still: no timer, the family's time stops", still && r.view.stageTime == t0 && r.logs.contains { $0.contains("holds still") })
    r.tapTouch(400)
    let awake = LunchLayout.order.allSatisfy { r.view.stage.figure($0, at: r.t + 0.3).pose == .cheer }
    check("a touch wakes everyone (a little jolt in every chair), the clock runs again", awake && r.view.isTicking && !r.view.isStill && r.logs.contains("lunch: awake"))
    r.view.paused = true
    check("never a timer while paused", !r.view.isTicking)
}
do {
    // paused in the middle of a drag: the dish is put down
    let r = ViewRig()
    r.view.paused = false
    let s = r.view.stage
    let id = s.items.first { $0.dish == .knafeh }!.id
    let x = s.tableX(id, at: r.t)!
    r.view.touchDown([(x: x, id: AnyHashable(1))])
    r.view.touchMoved([(x: x + 20, id: AnyHashable(1))])
    r.view.paused = true
    check("paused in the middle of a drag: the dish is put down where it was, no timer", s.dragging == nil && s.tableX(id, at: r.t) != nil && !r.view.isTicking)
}
do {
    // a long afternoon of random taps (every 20-40 s, so no siesta): nothing lost, nobody stuck
    let r = ViewRig(seed: 11)
    r.view.paused = false
    let rnd = seeded(99)
    var kinds = Set<String>()
    var events = 0
    for _ in 0..<40 {
        r.run(10 + Double(rnd()) * 25)
        let x = 30 + rnd() * (r.view.bounds.width - 32)
        r.tapTouch(x)
        for m in LunchLayout.order { if case .pose(let p) = r.view.stage.act(m, at: r.t + 0.2).doing { kinds.insert(p.rawValue) } }
        events += 1
    }
    r.run(20)
    let s = r.view.stage
    let lost = s.items.filter { s.tableX($0.id, at: r.t) == nil }
    // whatever they are doing right now, every plan ends back at their place, eating (or dozing)
    let stuck = LunchLayout.order.filter { m in
        guard let last = s.plans[m]?.last, last.end == .infinity else { return true }
        switch last.doing { case .eat, .doze: return abs(last.x - s.layout.seat(m)) > 0.01 || !last.seated; default: return true }
    }
    let onTable = s.items.compactMap { s.tableX($0.id, at: r.t) }.allSatisfy { s.layout.table.contains($0) }
    check("a long afternoon (\(events) taps, ~\(Int(r.view.stageTime / 60)) min): every dish on the table, everyone back at their place",
          lost.isEmpty && stuck.isEmpty && onTable, "(\(s.items.count) dishes; lost \(lost.map(\.dish.rawValue)), stuck \(stuck.map(\.name)))")
    check("the family had their own life meanwhile (their moves: \(kinds.sorted().joined(separator: ", ")))", kinds.count >= 4)
    r.view.paused = true
}

// ============================================================ 5. a real run on the main run loop
print("\n5. a real run (the timers on the main run loop)")
do {
    let v = SundayLunchScene()
    v.log = { _ in }
    var done = 0, ticks = 0
    let realNow = v.now
    v.now = { ticks += 1; return realNow() }
    let t0 = CACurrentMediaTime()
    v.play { done += 1 }
    var mode = 0
    while CACurrentMediaTime() - t0 < v.duration + 0.6 {
        _ = RunLoop.main.run(mode: mode % 2 == 0 ? .default : .eventTracking, before: Date(timeIntervalSinceNow: 0.05))
        mode += 1
    }
    let fps = Double(ticks) / v.duration
    check("the moment: done once by itself, timer gone, ~60 fps and no more (also in the event-tracking mode)",
          done == 1 && !v.isPlaying && fps <= 63 && fps > 40, String(format: "(%d ticks, %.1f per second)", ticks, fps))
    let w = SundayLunchView()
    w.log = { _ in }
    var wt = 0
    let wn = w.now
    w.now = { wt += 1; return wn() }
    w.paused = false
    let t1 = CACurrentMediaTime()
    while CACurrentMediaTime() - t1 < 1.5 {
        _ = RunLoop.main.run(mode: mode % 2 == 0 ? .default : .eventTracking, before: Date(timeIntervalSinceNow: 0.05)); mode += 1
    }
    w.paused = true
    let before = wt
    let t2 = CACurrentMediaTime()
    while CACurrentMediaTime() - t2 < 0.5 { _ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05)) }
    check("the ongoing lunch: ~60 fps while shown, nothing at all once paused", Double(wt) / 1.5 > 40 && Double(wt) / 1.5 < 66 && wt == before,
          String(format: "(%.1f ticks a second shown, %d after pausing)", Double(wt) / 1.5, wt - before))
}

// ============================================================ 6. both hosts
print("\n6. both hosts")
do {
    var worst = 0.0, apart = 999.0
    for k in 1...6 {
        let v = momentAt(length * Double(k) / 7).view
        let a = renderView(v, flipped: false), b = renderView(v, flipped: true)
        worst = max(worst, meanDiff(a, b)); apart = min(apart, meanDiff(b, upsideDown(b)))
    }
    check("the moment: the same picture on a bottom-up and a top-down host", worst < 0.05 && apart > 2,
          String(format: "(worst mean difference %.4f / 255; upside down would be %.1f)", worst, apart))
    let r = ViewRig(); r.view.paused = false; r.run(2); r.tapTouch(r.view.stage.layout.seat(.baba)); r.run(0.6)
    let a = renderView(r.view, flipped: false), b = renderView(r.view, flipped: true)
    check("the ongoing lunch: the same picture on both hosts", meanDiff(a, b) < 0.05 && meanDiff(b, upsideDown(b)) > 2,
          String(format: "(%.4f)", meanDiff(a, b)))
    r.view.paused = true
}

// ============================================================ 7. the cost of a frame
print("\n7. the cost of a frame at 60 fps")
func cost(_ name: String, _ v: NSView) {
    let (_, g) = newSheet(Int(v.bounds.width * 2), 60)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    g.cgContext.scaleBy(x: 2, y: 2)
    v.draw(v.bounds)
    let n = 60, t0 = CFAbsoluteTimeGetCurrent()
    for _ in 0..<n { v.draw(v.bounds) }
    NSGraphicsContext.restoreGraphicsState()
    let ms = (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1000
    let w = v.bounds.width
    let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: w, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
    let root = NSView(frame: NSRect(x: 0, y: 0, width: w, height: 30)); root.wantsLayer = true
    win.contentView = root; v.frame = root.bounds; root.addSubview(v)
    win.orderFrontRegardless()
    v.needsDisplay = true; v.displayIfNeeded(); CATransaction.flush()
    var times: [Double] = []
    for _ in 0..<60 {
        v.needsDisplay = true
        let t1 = CACurrentMediaTime()
        v.displayIfNeeded(); CATransaction.flush()
        times.append((CACurrentMediaTime() - t1) * 1000)
    }
    times.sort()
    let med = times[30]
    win.orderOut(nil)
    v.removeFromSuperview()
    print(String(format: "  %-34@ %5.2f ms at 2x (~%2.0f%% of a core at 60 fps); layer-backed window median %5.2f ms, 90th %5.2f ms",
                 name as NSString, ms, ms * 6, med, times[54]))
    check("\(name): within the ~5 ms a frame budget (2x bitmap and layer-backed median)", ms < 5 && med < 5, String(format: "(%.2f / %.2f ms)", ms, med))
}
for t in [0.9, 1.7, 3.4, 5.4, 7.6, 10.5, 12.9] { let r = momentAt(t); cost(String(format: "the moment at %.1f s", t), r.view); r.view.stop() }
do {
    let r = ViewRig(); r.view.paused = false; r.run(3)
    cost("the ongoing lunch, eating", r.view)
    let s = r.view.stage
    let id = s.items.first { $0.dish == .riz }!.id, x = s.tableX(id, at: r.t)!
    r.view.touchDown([(x: x, id: AnyHashable(1))]); r.view.touchMoved([(x: x + 30, id: AnyHashable(1))])
    cost("the ongoing lunch, a dish dragged", r.view)
    r.view.touchUp([(x: x + 30, id: AnyHashable(1))], cancelled: false)
    r.tapTouch(s.layout.left + 10 + 4); r.run(4.3)
    cost("the ongoing lunch, Mama carrying", r.view)
    r.view.paused = true
}

// ============================================================ 8. caches at full resolution
print("\n8. the cached layers and sprites (full resolution)")
do {
    let r = momentAt(5.0)
    let v = r.view
    check("nothing cached before the first frame", LunchArt.layerKeys.allSatisfy { v.scenery.cached($0) == nil } && v.scenery.builds == 0)
    // drawn through a context that reports 1x (as the real bar's can): still 2x pixels
    _ = renderView(v, flipped: true, scale: 1)
    for k in LunchArt.layerKeys {
        let one = v.scenery.cached(k)
        check("drawn through a 1x context, '\(k)' is cached at >= 2x its point size",
              one.map { CGFloat($0.image.width) >= 2 * $0.points.width && CGFloat($0.image.height) >= 2 * $0.points.height && $0.points.width == 988 } ?? false,
              one.map { "(\($0.image.width) x \($0.image.height) px for \(Int($0.points.width)) x \(Int($0.points.height)) pt)" } ?? "(nothing cached)")
    }
    var spriteOK = true, spriteDetail = ""
    for name in ["dish.mloukhiyeh", "dish.riz", "dish.knafeh", "dish.glass", "grill.box"] {
        guard let info = LunchArt.spriteInfo(name) else { spriteOK = false; spriteDetail += " \(name): none"; continue }
        if info.pixels.width < 2 * info.points.width || info.scale < 4 { spriteOK = false }
        spriteDetail += String(format: " %@ %.0fx", name, info.scale)
    }
    check("the dish and grill sprites are painted at twice the device scale, never under 4 px a point", spriteOK, "(\(spriteDetail.trimmingCharacters(in: .whitespaces)))")
    for _ in 0..<3 { _ = renderView(v, flipped: false); _ = renderView(v, flipped: true) }
    let builds = v.scenery.builds
    let sprites0 = LunchArt.spriteBuilds
    for _ in 0..<3 { _ = renderView(v) }
    _ = renderView(v, flipped: true, scale: 3)
    let three = v.scenery.cached("lunch.balcony")
    check("each layer painted once for every 2x frame, again only for a finer context (3x: \(three.map { $0.image.width } ?? 0) px)",
          builds == LunchArt.layerKeys.count && v.scenery.builds == 2 * LunchArt.layerKeys.count && (three.map { CGFloat($0.image.width) >= 3 * $0.points.width } ?? false))
    check("sprites are not painted again frame after frame", LunchArt.spriteBuilds - sprites0 < 40, "(\(LunchArt.spriteBuilds - sprites0) for a 3x context)")
    // cached or painted straight in: the same picture
    let st = v.stage
    func scene(_ cache: CelebrationScenery?, sprites: Bool, scale: CGFloat = 2) -> NSBitmapImageRep {
        LunchArt.usesSprites = sprites
        defer { LunchArt.usesSprites = true }
        return drawTopDown(988, scale: scale) { LunchArt.drawScene(st, at: 5.0, in: NSRect(x: 0, y: 0, width: 988, height: 30), scenery: cache) }
    }
    let sc = CelebrationScenery()
    _ = scene(sc, sprites: false)
    let cached = scene(sc, sprites: false), direct = scene(nil, sprites: false)
    let d = meanDiff(cached, direct), m = maxDiff(cached, direct)
    let off1 = min(meanDiff(cached, shifted(direct, 1, 0)), meanDiff(cached, shifted(direct, 0, 1)))
    // (the cache is 8-bit premultiplied: its soft edges round a few levels apart from painting them straight in)
    check("at 2x the cached layers are the same picture as painting straight in", d < 0.1 && m <= 8 && d < off1 / 50,
          String(format: "(mean %.4f / 255, at most %d; one pixel off would be %.2f)", d, m, off1))
    let withSprites = scene(nil, sprites: true)
    let ds = meanDiff(withSprites, direct)
    let off = min(meanDiff(withSprites, shifted(direct, 1, 0)), meanDiff(withSprites, shifted(direct, 0, 1)))
    check("the sprites are the same picture as painting the dishes straight in (far closer than one pixel off)", ds < 0.6 && ds < off / 3,
          String(format: "(mean %.3f / 255; one pixel off would be %.2f)", ds, off))
    r.view.stop()
}

// ============================================================ 9. no timer when nothing moves
print("\n9. timers")
do {
    let m = SundayLunchScene()
    check("the moment: no timer before play()", !m.isPlaying)
    let r = momentAt(length + 0.5)
    check("the moment: no timer once it is over", !r.view.isPlaying && r.dones.count == 1)
    let v = ViewRig()
    check("the ongoing lunch: no timer until it is shown", !v.view.isTicking)
    v.view.paused = false
    v.run(SundayLunchView.siestaAfter + 12)
    check("the ongoing lunch: no timer in the siesta's still picture", v.view.isStill && !v.view.isTicking)
    v.view.paused = true
    v.view.paused = false
    check("shown again while still: still no timer (until she touches it)", v.view.isStill && !v.view.isTicking)
    v.view.paused = true
}

// ============================================================ 10. stills, close-ups, GIFs
print("\n10. stills")
let momentShots: [(Double, String)] = [
    (0.3, "0.3 s: Mama comes out of the door with the riz a djej"), (1.0, "1.0 s: she carries it to the table; Baba grills"),
    (1.8, "1.8 s: Ahmad brings the giant pot of mloukhiyeh; Yasso flips her curls"), (2.9, "2.9 s: Mama waves him on: 'Yalla!'"),
    (3.8, "3.8 s: the pot lands (a thump); Baba takes the mashawi off the grill"), (5.6, "5.6 s: Ahmad flexes, Baba brings the mashawi and sits"),
    (6.4, "6.4 s: Baba laughs"), (6.95, "6.95 s: Loulou, late, in the doorway with knafeh"), (7.7, "7.7 s: 'Loulou!': everyone cheers"),
    (8.6, "8.6 s: she puts the knafeh down"), (9.5, "9.5 s: Ahmad takes the tabbouleh"), (10.15, "10.15 s: ... to Loulou"),
    (10.9, "10.9 s: ... to Mama"), (11.7, "11.7 s: Mama puts it down by the door; Baba laughs"), (12.9, "12.9 s: 'Sahtein!': the lemonade raised"),
    (13.2, "13.2 s: the clink"), (14.2, "14.2 s: back to eating"),
]
for (w, name) in [(988 as CGFloat, "988"), (572, "572")] {
    let rowH = 60 + 26
    let (sheet, g) = newSheet(Int(w * 2) + 20, rowH * momentShots.count + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.12, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: sheet.pixelsWide, height: sheet.pixelsHigh).fill()
    for (i, s) in momentShots.enumerated() {
        let y0 = CGFloat(sheet.pixelsHigh - (i + 1) * rowH)
        label("the moment, " + s.1, 10, y0 + 62, size: 14)
        let r = momentAt(s.0, width: w)
        g.cgContext.draw(renderView(r.view).cgImage!, in: CGRect(x: 10, y: y0, width: w * 2, height: 60))
    }
    NSGraphicsContext.restoreGraphicsState()
    savePNG(sheet, path("moment-\(name)"))
}
// the family's stretch, magnified: the real pixels
do {
    let picks: [(Double, String)] = [(1.8, "carry"), (5.6, "flex"), (7.7, "cheer"), (10.15, "pass"), (12.9, "toast")]
    let zoom: CGFloat = 3, cw: CGFloat = 190
    let (sheet, g) = newSheet(Int(cw * 2 * zoom), Int(60 * zoom + 30) * picks.count)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.12, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: sheet.pixelsWide, height: sheet.pixelsHigh).fill()
    for (i, p) in picks.enumerated() {
        let r = momentAt(p.0)
        let full = renderView(r.view)
        let z = closeUp(full, x0: r.view.stage.layout.origin - 40, width: cw, zoom: zoom)
        let y0 = CGFloat(sheet.pixelsHigh) - CGFloat(i + 1) * (60 * zoom + 30)
        label(String(format: "%.2f s (%@), 2x pixels magnified 3x", p.0, p.1), 10, y0 + 60 * zoom + 6, size: 16)
        g.cgContext.draw(z.cgImage!, in: CGRect(x: 0, y: y0, width: cw * 2 * zoom, height: 60 * zoom))
    }
    NSGraphicsContext.restoreGraphicsState()
    savePNG(sheet, path("moment-zoom"))
    let r = momentAt(2.0)
    let full = renderView(r.view)
    savePNG(closeUp(full, x0: 30, width: 200, zoom: 3), path("zoom-left-table"))
    savePNG(closeUp(full, x0: 988 - 230, width: 200, zoom: 3), path("zoom-right-table"))
}
// the ongoing lunch, state by state
do {
    let r = ViewRig(seed: 5)
    r.view.paused = false
    r.run(1.5)
    let s = r.view.stage, l = s.layout
    var shots: [(String, NSBitmapImageRep)] = [("the ongoing lunch: everyone eating", renderView(r.view))]
    for m in [FamilyMember.ahmad, .yasso, .baba, .mama, .loulou] {
        r.tapTouch(l.seat(m)); r.run(0.55)
        shots.append(("a tap on \(m.name): \(m.signature.rawValue)", renderView(r.view)))
        r.run(3)
    }
    let pot = s.items.first { $0.dish == .mloukhiyeh }!.id, px = s.tableX(pot, at: r.t)!
    r.view.touchDown([(x: px, id: AnyHashable(3))])
    for k in 1...20 { r.clock += 1.0 / 60; r.view.touchMoved([(x: px + CGFloat(k) * 2.5, id: AnyHashable(3))]); r.view.tick() }
    shots.append(("a DRAG: the pot slides along the table under her finger", renderView(r.view)))
    r.view.touchUp([(x: px + 50, id: AnyHashable(3))], cancelled: false); r.run(0.5)
    shots.append(("let go: it lands, whoever it lands by cheers 'Sahtein!'", renderView(r.view)))
    r.run(3)
    let kn = s.items.first { $0.dish == .knafeh }!.id
    r.tapTouch(s.tableX(kn, at: r.t)!); r.run(1.05)
    shots.append(("a tap on the knafeh: hand to hand down the table", renderView(r.view)))
    r.run(6)
    r.tapTouch(l.grill); r.run(0.3)
    shots.append(("a tap on the grill: the coals flare, Baba laughs", renderView(r.view)))
    r.run(3)
    r.tapTouch(l.left + 14); r.run(3.6)
    shots.append(("a tap at the left end: Mama brings more", renderView(r.view)))
    r.run(5)
    r.tapTouch(l.width - 16); r.run(0.65)
    shots.append(("a tap at the right end: a toast", renderView(r.view)))
    r.run(SundayLunchView.siestaAfter + 12)
    shots.append(("left alone: the siesta (a still picture, no timer)", renderView(r.view)))
    for (w, name) in [(988 as CGFloat, "988")] {
        let rowH = 60 + 26
        let (sheet, g) = newSheet(Int(w * 2) + 20, rowH * shots.count + 10)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        NSColor(white: 0.12, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: sheet.pixelsWide, height: sheet.pixelsHigh).fill()
        for (i, sh) in shots.enumerated() {
            let y0 = CGFloat(sheet.pixelsHigh - (i + 1) * rowH)
            label(sh.0, 10, y0 + 62, size: 14)
            g.cgContext.draw(sh.1.cgImage!, in: CGRect(x: 10, y: y0, width: w * 2, height: 60))
        }
        NSGraphicsContext.restoreGraphicsState()
        savePNG(sheet, path("view-\(name)"))
    }
    let zoom: CGFloat = 3, cw: CGFloat = 200
    let (zs, zg) = newSheet(Int(cw * 2 * zoom), Int(60 * zoom + 30) * shots.count)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = zg
    NSColor(white: 0.12, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: zs.pixelsWide, height: zs.pixelsHigh).fill()
    for (i, sh) in shots.enumerated() {
        let y0 = CGFloat(zs.pixelsHigh) - CGFloat(i + 1) * (60 * zoom + 30)
        label(sh.0, 10, y0 + 60 * zoom + 6, size: 16)
        zg.cgContext.draw(closeUp(sh.1, x0: l.origin - 45, width: cw, zoom: zoom).cgImage!, in: CGRect(x: 0, y: y0, width: cw * 2 * zoom, height: 60 * zoom))
    }
    NSGraphicsContext.restoreGraphicsState()
    savePNG(zs, path("view-zoom"))
    r.view.paused = true
    let n = ViewRig(width: 572); n.view.paused = false; n.run(2); n.tapTouch(n.view.stage.layout.seat(.ahmad)); n.run(0.6)
    savePNG(renderView(n.view), path("view-572"))
    n.view.paused = true
}

print("\n11. GIFs")
do {
    // the moment: the whole bar at 15 fps, the family's stretch at 30 fps (a GIF cannot hold 60)
    let r = MomentRig(); r.play()
    let o = r.view.stage.layout.origin
    var whole: [CGImage] = [], close: [CGImage] = []
    var n = 0
    while r.view.isPlaying {
        r.clock += 1.0 / 60; r.view.tick(); n += 1
        if n % 2 == 0 {
            let full = renderView(r.view)
            close.append(crop(full, x0: o - 45, width: 200))
            if n % 4 == 0 { whole.append(full.cgImage!) }
        }
    }
    writeGIF(whole, path("moment", "gif"), fps: 15)
    writeGIF(close, path("moment-family", "gif"), fps: 30)
    let r5 = MomentRig(width: 572); r5.play()
    var f5: [CGImage] = []
    n = 0
    while r5.view.isPlaying { r5.clock += 1.0 / 60; r5.view.tick(); n += 1; if n % 4 == 0 { f5.append(renderView(r5.view).cgImage!) } }
    writeGIF(f5, path("moment-572", "gif"), fps: 15)
    print("  the moment: \(n) ticks at 60 fps; GIFs of the whole bar (15 fps, 988 and 572 pt) and the family's stretch (30 fps)")
    // the ongoing lunch: taps, a drag, the grill, a toast
    let v = ViewRig(seed: 8); v.view.paused = false
    let s = v.view.stage, l = s.layout
    var frames: [CGImage] = []
    func film(_ seconds: Double) {
        let end = v.clock + seconds
        var k = 0
        while v.clock < end { v.run(1.0 / 60); k += 1; if k % 2 == 0 { frames.append(crop(renderView(v.view), x0: l.origin - 45, width: 200)) } }
    }
    film(1)
    v.tapTouch(l.seat(.ahmad)); film(2.5)
    let pot = s.items.first { $0.dish == .mloukhiyeh }!.id, px = s.tableX(pot, at: v.t)!
    v.view.touchDown([(x: px, id: AnyHashable(4))])
    for k in 1...40 { v.clock += 1.0 / 60; v.view.touchMoved([(x: px + CGFloat(k) * 1.2, id: AnyHashable(4))]); v.view.tick(); if k % 2 == 0 { frames.append(crop(renderView(v.view), x0: l.origin - 45, width: 200)) } }
    v.view.touchUp([(x: px + 48, id: AnyHashable(4))], cancelled: false); film(1.6)
    v.tapTouch(l.seat(.yasso)); film(2.5)
    v.tapTouch(s.tableX(s.items.first { $0.dish == .riz }!.id, at: v.t)!); film(4.5)
    v.tapTouch(l.grill); film(2)
    v.tapTouch(l.width - 16); film(2.2)
    writeGIF(frames, path("view", "gif"), fps: 30)
    print("  the ongoing lunch: \(frames.count) frames (a flex, a drag, a hair flip, a dish passed, the grill, a toast)")
    v.view.paused = true
}

print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") +
      "\nwrote \(path("moment-988")), -moment-572.png, -moment-zoom.png, -view-988.png, -view-zoom.png, -view-572.png, -zoom-*.png and GIFs")
if failures > 0 { exit(1) }
