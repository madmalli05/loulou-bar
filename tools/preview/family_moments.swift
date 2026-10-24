import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// The family moments, proved offscreen (src/FamilyMoments.swift): FamilyDabkeScene (after her 4th pomodoro) and
// GoodNightScene (her bedtime), each exactly as the app builds it (`FamilyDabkeScene()`, `GoodNightScene()`, wired for
// taps), each timeline on a simulated clock (done exactly once at its end, every haptic once even with late frames, a
// FIRM one on every stomp, nothing after stop(), no timer before play() or after the end, the log never carries a name
// or a line), the dabke's beat and travel and held hands, the good night's script (everyone says good night in turn,
// yawns, walks to bed, the lamps go out one by one, Loulou last, no bubble ever over anyone's face), a real run on the
// main run loop at ~60 fps, the layout at 572-1000 pt, nothing above the bar's top edge, both hosts drawing the same
// pixels, the frame cost at 60 fps (2x bitmap and layer-backed window), the cached terrace / house / sleepers at full
// resolution (never under 2x, even through a context that reports 1x) and the same picture as painting it straight in,
// stills at real size and a GIF of each.
//   bash tools/preview.sh family_moments /path/out.png        (FM_QUICK=1: stills and GIFs only)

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
/// Pure drawing, top-down, at 2x, on a transparent sheet with `pad` points of room above the bar.
func drawLoose(width w: CGFloat, pad: CGFloat, _ body: () -> Void) -> NSBitmapImageRep {
    let (rep, g) = newSheet(Int(w * 2), Int((30 + pad) * 2))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    let cg = g.cgContext
    cg.scaleBy(x: 2, y: 2); cg.translateBy(x: 0, y: 30 + pad); cg.scaleBy(x: 1, y: -1); cg.translateBy(x: 0, y: pad)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
    body()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}
/// The highest painted pixel, in points from the bar's top edge (negative: above it).
func highest(_ rep: NSBitmapImageRep, pad: CGFloat) -> CGFloat {
    let d = rep.bitmapData!
    for y in 0..<rep.pixelsHigh {
        for x in 0..<rep.pixelsWide where d[y * rep.bytesPerRow + x * 4 + 3] > 40 { return CGFloat(y) / 2 - pad }
    }
    return .infinity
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
func closeUp(_ v: NSView, x0: CGFloat, width cw: CGFloat, zoom: CGFloat = 4) -> NSBitmapImageRep {
    let full = renderView(v, flipped: true)
    let crop = full.cgImage!.cropping(to: CGRect(x: max(0, x0) * 2, y: 0, width: cw * 2, height: 60))!
    let (out, g) = newSheet(Int(cw * 2 * zoom), Int(60 * zoom))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    g.cgContext.interpolationQuality = .none
    g.cgContext.draw(crop, in: CGRect(x: 0, y: 0, width: cw * 2 * zoom, height: 60 * zoom))
    NSGraphicsContext.restoreGraphicsState()
    return out
}

let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }
let quick = ProcessInfo.processInfo.environment["FM_QUICK"] != nil

/// What the harness needs from each view (both have it).
protocol Rigged: NSView, MomentScene {
    var now: () -> CFTimeInterval { get set }
    var random: () -> CGFloat { get set }
    var log: (String) -> Void { get set }
    var isPlaying: Bool { get }
    var timeline: CelebrationTimeline { get }
    var scenery: CelebrationScenery { get }
    var duration: Double { get }
    func tick()
}
extension FamilyDabkeScene: Rigged {}
extension GoodNightScene: Rigged {}

/// A view built the app's way, on a virtual clock (the run loop never runs here, so the real timer never fires).
final class Rig {
    var clock: CFTimeInterval = 100
    var started: CFTimeInterval = 100
    let view: any Rigged
    var haptics: [(firm: Bool, at: Double)] = []
    var dones: [Double] = []
    var logs: [String] = []
    init(_ v: any Rigged, width: CGFloat = 988, seed: UInt64 = 7) {
        view = v
        view.frame = NSRect(x: 0, y: 0, width: width, height: 30)
        view.now = { [unowned self] in self.clock }
        view.random = seeded(seed)
        view.log = { [unowned self] in self.logs.append($0) }
        view.onHaptic = { [unowned self] f in self.haptics.append((f, self.clock - self.started)) }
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

struct Config {
    let name: String
    let make: () -> any Rigged
}
let configs: [Config] = [
    Config(name: "dabke") { FamilyDabkeScene() },
    Config(name: "dabke, 8 sessions") { let v = FamilyDabkeScene(); v.sessions = 8; return v },
    Config(name: "good night") { GoodNightScene() },
]
func rig(_ c: Config, width: CGFloat = 988, seed: UInt64 = 7) -> Rig { Rig(c.make(), width: width, seed: seed) }
func frameAt(_ c: Config, _ t: Double, width: CGFloat = 988, outfit: MugOutfit = .none) -> NSView {
    Wardrobe.current = outfit
    let r = rig(c, width: width, seed: 11); r.play(); r.run(until: t)
    Wardrobe.current = .none
    return r.view
}
let widths: [CGFloat] = [572, 760, 988, 1000]

if !quick {

// ============================================================ 1. built exactly as the app builds them
print("1. the views the app gets from FamilyDabkeScene() and GoodNightScene()")
do {
    let views: [(String, NSView & MomentScene)] = [("FamilyDabkeScene()", FamilyDabkeScene()), ("GoodNightScene()", GoodNightScene())]
    for (name, v) in views {
        check("\(name) is wired for taps", tapViewWiringProblem(v) == nil, tapViewWiringProblem(v) ?? "")
        var taps = 0
        v.onTap = { taps += 1 }
        _ = (v as! NSButton).target?.perform((v as! NSButton).action, with: v)
        check("\(name): 988 x 30, top-down; its action reaches onTap; no timer yet",
              v.frame.size == NSSize(width: 988, height: 30) && v.isFlipped && taps == 1 && !(v as! any Rigged).isPlaying)
    }
    check("durations: the dabke 9.4 s, good night 14.4 s", FamilyDabkeScene().duration == 9.4 && GoodNightScene().duration == 14.4)
    check("the default caption counts 4 sessions, `sessions` changes it",
          FamilyDabkeScene().sessions == 4 && FamilyDabkeArt.caption(4) == "Mabrouk Loulou! 4 sessions 🎉" && FamilyDabkeArt.caption(8).contains("8 sessions"))
    check("the clock runs at 60 fps", CelebrationPlayer.fps == 60, "(\(CelebrationPlayer.fps))")
}

// ============================================================ 2. the timelines on a simulated clock
print("\n2. timelines (simulated clock)")
let privateWords = FamilyMember.allCases.map(\.name) + GoodNightArt.lines.map(\.text) + ["Mabrouk", "sessions", "kheir", "Yalla"]
for c in configs {
    let r = rig(c)
    let length = r.view.duration
    r.play()
    let plan = r.view.timeline.plan
    check("\(c.name): playing after play(), \(String(format: "%.1f", length)) s", r.view.isPlaying && abs(plan.length - length) < 1e-9)
    r.run(until: length + 1)
    let frameLate = 1.0 / 60 + 1e-6
    check("\(c.name): done exactly once, within a frame of the end, no timer after", r.dones.count == 1 && r.dones[0] >= length - 1e-9 && r.dones[0] < length + frameLate && !r.view.isPlaying,
          String(format: "(%d call(s), at %.3f s)", r.dones.count, r.dones.first ?? -1))
    let want = plan.haptics.map { $0.firm }
    let late = zip(r.haptics, plan.haptics).map { $0.0.at - $0.1.at }.max() ?? 0
    check("\(c.name): every haptic once, in order, within a frame", r.haptics.map { $0.firm } == want && late >= 0 && late < frameLate,
          "(\(r.haptics.map { $0.firm ? "firm" : "light" }.joined(separator: " ")), worst \(Int(late * 1000)) ms late)")
    // the dabke's last burst comes with the cheer, ~1 s from the end: its confetti is still falling as the show fades to black
    check("\(c.name): every cue after the first frame and before the fade-out; a new play starts with no confetti",
          plan.haptics.allSatisfy { $0.at > 0 && $0.at < length - 0.5 } && plan.bursts.allSatisfy { $0.at > 0 && $0.at < length - 0.5 })
    r.clock += 3; r.view.tick()
    check("\(c.name): a stray tick after the end does nothing", r.dones.count == 1 && r.haptics.count == want.count)

    let j = rig(c); j.play()
    j.run(until: length + 1, jitter: { n in n % 7 == 3 ? 0.21 : (n % 5 == 0 ? 0.04 : 0) })
    check("\(c.name): late, uneven frames: still each haptic once, one done", j.haptics.map { $0.firm } == want && j.dones.count == 1)

    let h = rig(c); h.play(); h.run(until: length * 0.45)
    let before = h.haptics.count
    h.view.stop()
    let stopped = !h.view.isPlaying
    h.run(until: length + 2)
    let fd = h.view.framesDrawn
    _ = renderView(h.view, flipped: true)
    check("\(c.name): stop() halfway: no done, no more haptics, no timer, later frames not counted",
          stopped && h.dones.isEmpty && h.haptics.count == before && !h.view.isPlaying && h.view.framesDrawn == fd)
    h.play()
    let fresh = h.view.timeline.confetti.isEmpty && h.view.timeline.t == 0
    h.run(until: length + 0.5)
    check("\(c.name): it plays again from the start (no confetti left over)", fresh && h.dones.count == 1 && h.haptics.count == before + want.count)
    check("\(c.name): two log lines, 'family: ...', never a name or a line of the show",
          r.logs.count == 2 && r.logs.allSatisfy { l in l.hasPrefix("family: ") && !privateWords.contains { l.contains($0) } },
          "(\(r.logs.joined(separator: " | ")))")
}

// ============================================================ 3. the dabke: the beat, the stomps, the line
print("\n3. the dabke")
do {
    let plan = FamilyDabkeArt.plan(sessions: 4, width: 988)
    let firm = plan.haptics.filter { $0.firm }.map { $0.at }
    let stomps = (0..<FamilyDabkeArt.beats).filter { $0 % 4 == 3 }.map { FamilyDabkeArt.first + Double($0) * FamilyDabkeArt.beatLength }
    check("a FIRM haptic exactly on every STOMP (the 4th beat of each of the 4 bars), and nowhere else",
          firm == stomps && firm.count == 4, "(\(firm.map { String(format: "%.2f", $0) }.joined(separator: ", ")) s)")
    check("light taps when the music starts and when they cheer", plan.haptics.filter { !$0.firm }.map { $0.at } == [FamilyDabkeArt.first, FamilyDabkeArt.lineEnd])
    check("at 120 bpm (FamilyArt's beat): step, step, kick, STOMP", FamilyDabkeArt.beatLength == 0.5 && FamilyDabkeArt.beats == 16)
    check("every stomp lands on the line's STOMP beat", stomps.allSatisfy { FamilyDabkeArt.beat($0 + 0.01).step == 3 })
    check("Baba leads (the mandil), Loulou beside him, everyone in the line",
          FamilyDabkeArt.dancers.first == .baba && FamilyDabkeArt.dancers[1] == .loulou && Set(FamilyDabkeArt.dancers) == Set(FamilyMember.allCases))
    for w in widths {
        let L = FamilyDabkeArt.layout(width: w)
        var prev = -CGFloat.infinity, movedOnHold: CGFloat = 0, handGap: CGFloat = 0
        var minTail = CGFloat.infinity, maxLead = -CGFloat.infinity
        var t = 0.0
        while t < FamilyDabkeArt.length {
            let xs = FamilyDabkeArt.dancerXs(width: w, t: t)
            let b = FamilyDabkeArt.beat(t)
            if xs[0] < prev - 1e-6 { movedOnHold = max(movedOnHold, prev - xs[0]) }
            if b.dancing && b.step >= 2 && b.phase > 0.05, prev > -.infinity { movedOnHold = max(movedOnHold, abs(xs[0] - prev)) }
            prev = xs[0]
            minTail = min(minTail, xs.last!); maxLead = max(maxLead, xs[0])
            if t < FamilyDabkeArt.lineEnd {
                for pair in FamilyArt.dabkeHands(FamilyDabkeArt.dancers, leadX: xs[0], feet: FamilyMomentArt.floor, t: FamilyDabkeArt.danceT(t)) {
                    handGap = max(handGap, hypot(pair.back.x - pair.front.x, pair.back.y - pair.front.y))
                }
            }
            t += 1.0 / 60
        }
        let (card, font) = FamilyDabkeArt.card(4, width: w)
        let whole = CelebrationArt.lineWidth(FamilyDabkeArt.caption(4), font) <= card.width - 14 + 0.5
        let (card8, font8) = FamilyDabkeArt.card(8, width: w)
        check("\(Int(w)) pt: the line steps right on the steps only (holds on the kick and the stomp), hands joined all the way",
              movedOnHold < 0.05 && maxLead - L.lead0 > 30 && handGap < 0.01,
              String(format: "(travels %.0f pt, worst move on a hold %.3f pt, hands %.3f pt apart at worst)", maxLead - L.lead0, movedOnHold, handGap))
        check("\(Int(w)) pt: the line between the house and the caption; the caption whole, clear of the mandil and the table",
              minTail - 9 > L.house && maxLead + 14 < card.minX && card.maxX < L.table - 4 && whole && card.minX >= 4 && card.maxX <= w - 4 &&
              CelebrationArt.lineWidth(FamilyDabkeArt.caption(8), font8) <= card8.width - 14 + 0.5 && font.pointSize >= 11,
              String(format: "(house to %.0f, line %.0f-%.0f, caption %.0f-%.0f at %.1f pt, table from %.0f)", L.house, minTail, maxLead, card.minX, card.maxX, font.pointSize, L.table))
        check("\(Int(w)) pt: the moon and the lanterns in the open sky, the mug on the table",
              L.moon.x > maxLead + 6 && (L.moon.x < card.minX - 4 || L.moon.x > card.maxX + 4) && L.mug.x > L.table + 16 && L.mug.x < w - 8 &&
              FamilyDabkeArt.lanternSpots(L, width: w).allSatisfy { x in x > 4 && x < w - 4 && !(x > card.minX - 3 && x < card.maxX + 3) })
    }
}

// ============================================================ 4. the good night's script
print("\n4. good night: the script")
for w in widths {
    let L = NightLayout(width: w)
    // the house: five rooms, all inside the bar, the beds and the desk inside their rooms
    let roomsOK = L.houseMinX >= 30 && L.houseMaxX <= w - 30 && L.rooms.allSatisfy { $0.width > 60 } &&
        NightRoom.allCases.filter { $0 != .salon }.allSatisfy { r in
            let x = L.bedSoles(r), f = L.bedFacing(r), rr = L.room(r)
            let a = x + f * 31, b = x - f * (r == .parents ? NightLayout.farSide + 3.2 : 3.2)
            return min(a, b) - 11 > rr.minX - 0.5 && max(a, b) + (r == .parents ? 0 : 11) < rr.maxX + 0.5
        } && L.desk.minX > L.room(.loulou).minX && L.desk.maxX < L.room(.loulou).maxX && L.room(.salon).width > 100
    check("\(Int(w)) pt: the house (\(Int(L.houseMaxX - L.houseMinX)) pt) with its five rooms inside the bar, the beds and nightstands and the desk inside their rooms", roomsOK,
          L.rooms.map { String(format: "%.0f", $0.width) }.joined(separator: "/"))
    // everyone: in bed by the end, under the blanket, lamps out one by one, Loulou last
    let end = GoodNightArt.length
    let inBed = FamilyMember.allCases.map { GoodNightArt.figure($0, t: end - 0.01, L) }
    check("\(Int(w)) pt: by the end all five are in bed under their blankets", inBed.allSatisfy { $0.bed >= 1 && $0.blanket >= 1 })
    let bedAt = Dictionary(uniqueKeysWithValues: FamilyMember.allCases.map { m in (m, GoodNightArt.figure(m, t: end, L).bedAt ?? 99) })
    check("\(Int(w)) pt: Loulou is the last one into bed", FamilyMember.allCases.filter { $0 != .loulou }.allSatisfy { bedAt[$0]! < bedAt[.loulou]! })
    var lampsOK = true
    for room in NightRoom.allCases where room != .salon {
        let off = GoodNightArt.lampOff[room]!
        let sleepers = FamilyMember.allCases.filter { NightLayout.room(of: $0) == room }
        if !sleepers.allSatisfy({ GoodNightArt.figure($0, t: off - 0.01, L).blanket >= 1 }) { lampsOK = false }
    }
    let order = GoodNightArt.lampOrder
    let offs = order.map { GoodNightArt.lampOff[$0]! }
    let gaps = zip(offs.dropFirst(), offs).map { $0 - $1 }
    // the salon goes out as Loulou reaches its lamp (she is the one at it, alone in the salon)
    let atLamp = GoodNightArt.figure(.loulou, t: GoodNightArt.lampOff[.salon]!, L)
    let salonEmpty = FamilyMember.allCases.filter { $0 != .loulou }.allSatisfy { L.roomAt(GoodNightArt.figure($0, t: GoodNightArt.lampOff[.salon]!, L).x) != .salon }
    check("\(Int(w)) pt: the lights go out one by one (\(order.map { "\($0)" }.joined(separator: ", "))), each room's only once its people are tucked in, Loulou's last",
          lampsOK && order.last == .loulou && order.first == .salon && gaps.allSatisfy { $0 >= 0.55 } && atLamp.pose == .pass && abs(atLamp.x - L.lampSpot) < 0.5 && salonEmpty,
          "(at " + offs.map { String(format: "%.2f", $0) }.joined(separator: ", ") + " s)")
    let cc = GoodNightArt.captionCard(width: w)
    check("\(Int(w)) pt: \"Good night Loulou 🌙\" after her light goes out, whole, inside the bar over the salon",
          GoodNightArt.captionAt > GoodNightArt.lampOff[.loulou]! && cc.rect.minX > 2 && cc.rect.maxX < w - 2 &&
          CelebrationArt.lineWidth(GoodNightArt.caption, cc.font) <= cc.rect.width - 14 + 0.5)
    // walking: everyone yawns, walks at a person's pace, ends where they meant to, inside the house
    var yawned = Set<FamilyMember>(), worstSpeed: CGFloat = 0, slowest: CGFloat = 99, outside = false, jumps: CGFloat = 0
    var last: [FamilyMember: CGFloat] = [:]
    var t = 0.0
    while t < end {
        for f in GoodNightArt.figures(t: t, L) {
            if f.pose == .yawn { yawned.insert(f.member) }
            if f.walking { worstSpeed = max(worstSpeed, f.speed); slowest = min(slowest, f.speed) }
            if f.x < L.houseMinX + NightLayout.ext + 4 || f.x > L.houseMaxX - NightLayout.ext - 4 { outside = true }
            if let p = last[f.member], f.bed == 0 { jumps = max(jumps, abs(f.x - p)) }
            last[f.member] = f.x
        }
        t += 1.0 / 60
    }
    check("\(Int(w)) pt: everyone yawns; they walk at a person's pace, never jump, never leave the house",
          yawned.count == 5 && worstSpeed < 34 && slowest > 10 && jumps < 0.75 && !outside,
          String(format: "(%.0f-%.0f pt/s, the biggest step between frames %.2f pt)", slowest, worstSpeed, jumps))
    // the good nights: one at a time, every one of them says one
    let lines = GoodNightArt.lines
    let inTurn = zip(lines.dropFirst(), lines).allSatisfy { $0.from >= $1.to - 1e-9 }
    check("\(Int(w)) pt: each of them says good night (\(lines.count) bubbles), one at a time",
          Set(lines.map(\.member)) == Set(FamilyMember.allCases) && inTurn && lines.allSatisfy { $0.to - $0.from >= 1.15 })
    // no bubble over a face: sampled every 1/60 s
    var worst = "", worstOverlap: CGFloat = 0, smallest: CGFloat = 99, bubbleInside = true
    t = 0
    while t < end {
        for line in lines where t >= line.from && t < line.to {
            let head = GoodNightArt.head(line, t: t, L)
            let clear = GoodNightArt.clearance(line.member)
            let (b, font) = FamilyMomentArt.bubble(line.text, head: head, side: line.side, clear: clear, width: w)
            smallest = min(smallest, font.pointSize)
            if b.minX < 1.5 || b.maxX > w - 1.5 || b.minY < 0 || b.maxY > 30 { bubbleInside = false }
            for f in GoodNightArt.figures(t: t, L) {
                let m = f.member
                var box: CGRect
                if f.bed > 0.02 {
                    let bd = L.bed(m)
                    let hc = FamilyArt.headCenter(m, pose: .sleep, feet: bd.feet, t: 0, facing: bd.facing)
                    let crown = FamilyArt.crown(m, pose: .sleep, feet: bd.feet, t: 0, facing: bd.facing)
                    box = CGRect(x: hc.x - 6, y: crown, width: 12, height: hc.y + 4 - crown)
                    if f.bed < 0.98 && m != line.member {
                        // still getting in: the standing head too
                        let sh = FamilyArt.headCenter(m, pose: .stand, feet: CGPoint(x: f.x, y: FamilyMomentArt.floor), t: f.poseT, facing: f.facing)
                        box = box.union(CGRect(x: sh.x - FamilyArt.halfWidth(m), y: sh.y - 7, width: 2 * FamilyArt.halfWidth(m), height: 12))
                    }
                } else {
                    let hc = FamilyArt.headCenter(m, pose: f.pose, feet: CGPoint(x: f.x, y: FamilyMomentArt.floor), t: f.poseT, facing: f.facing,
                                                  walking: f.walking, seated: f.seated)
                    let crown = FamilyArt.crown(m, pose: f.pose, feet: CGPoint(x: f.x, y: FamilyMomentArt.floor), t: f.poseT, facing: f.facing,
                                                walking: f.walking, seated: f.seated)
                    let hw = FamilyArt.halfWidth(m) - (m == line.member ? 0.6 : 0)
                    box = CGRect(x: hc.x - hw, y: crown, width: 2 * hw, height: hc.y + 5.5 - crown)
                }
                let o = b.intersection(box)
                let over = o.isNull ? 0 : min(o.width, o.height)
                if over > worstOverlap { worstOverlap = over; worst = String(format: "%@'s bubble over %@ at %.2f s", line.member.name, m.name, t) }
            }
        }
        t += 1.0 / 60
    }
    check("\(Int(w)) pt: no bubble ever covers a face (anyone's, the speaker's own included), all inside the bar, the text at 8.5 pt or more",
          worstOverlap <= 0.6 && bubbleInside && smallest >= 8.5,
          worstOverlap > 0 ? String(format: "(worst %.2f pt: %@; smallest font %.2f pt)", worstOverlap, worst, smallest) : String(format: "(smallest font %.2f pt)", smallest))
}
do {
    // the sleepers hold still: a sprite of them is exact, whatever the time
    let a = drawLoose(width: 60, pad: 0) { FamilyArt.draw(.mama, pose: .sleep, feet: CGPoint(x: 45, y: 25), t: 0, facing: -1, outfit: .pajamas) }
    let b = drawLoose(width: 60, pad: 0) { FamilyArt.draw(.mama, pose: .sleep, feet: CGPoint(x: 45, y: 25), t: 7.3, facing: -1, outfit: .pajamas) }
    check("a sleeper holds perfectly still (so a pre-drawn sprite is the same as drawing them)", maxDiff(a, b) == 0)
}

// ============================================================ 5. a real run on the main run loop
print("\n5. a real run (the timer on the main run loop)")
for c in [configs[0], configs[2]] {
    let v = c.make()
    v.log = { _ in }
    var done = 0, ticks = 0
    let realNow = v.now
    v.now = { ticks += 1; return realNow() }
    let t0 = CACurrentMediaTime()
    v.play { done += 1 }
    var mode = 0
    while CACurrentMediaTime() - t0 < v.duration + 0.5 {
        _ = RunLoop.main.run(mode: mode % 2 == 0 ? .default : .eventTracking, before: Date(timeIntervalSinceNow: 0.05))
        mode += 1
    }
    let fps = Double(ticks) / v.duration
    check("\(c.name) (\(v.duration) s): done once by itself, timer gone, ~60 fps and no more (also in the event-tracking mode)",
          done == 1 && !v.isPlaying && fps <= 63 && fps > 40, String(format: "(%d ticks, %.1f per second)", ticks, fps))
}

// ============================================================ 6. nothing above the top edge
print("\n6. the top edge")
do {
    let pad: CGFloat = 20
    var top = CGFloat.infinity
    var t = 0.0
    while t < FamilyDabkeArt.length {
        let rep = drawLoose(width: 400, pad: pad) {
            let xs = FamilyDabkeArt.dancerXs(width: 400, t: t).map { $0 - 120 }
            if t < FamilyDabkeArt.lineEnd {
                FamilyArt.dabkeLine(FamilyDabkeArt.dancers, leadX: xs[0], feet: FamilyMomentArt.floor, t: FamilyDabkeArt.danceT(t))
            } else {
                for (i, m) in FamilyDabkeArt.dancers.enumerated() {
                    FamilyArt.draw(m, pose: .cheer, feet: CGPoint(x: xs[i], y: FamilyMomentArt.floor), t: t - FamilyDabkeArt.lineEnd + 0.09 * Double(i), prop: i == 0 ? .mandil : nil)
                }
            }
        }
        top = min(top, highest(rep, pad: pad))
        t += 1.0 / 30
    }
    check("the dabke line (Baba's mandil twirling overhead) and the cheer stay under the bar's top edge", top >= 0, String(format: "(highest pixel %.1f pt from the top)", top))
    var gnTop = CGFloat.infinity
    t = 0
    let L = NightLayout(width: 988)
    while t < GoodNightArt.length {
        let rep = drawLoose(width: 988, pad: pad) {
            for f in GoodNightArt.figures(t: t, L) where f.bed == 0 {
                FamilyArt.draw(f.member, pose: f.pose, feet: CGPoint(x: f.x, y: FamilyMomentArt.floor), t: f.poseT, facing: f.facing, outfit: .pajamas,
                               walking: f.walking, seated: f.seated, prop: f.pose == .pass ? FamilyProp.none : nil)
            }
        }
        gnTop = min(gnTop, highest(rep, pad: pad))
        t += 1.0 / 15
    }
    check("everyone up and about in the good night (waving, flexing, yawning arms up) stays under the top edge", gnTop >= 0, String(format: "(highest pixel %.1f pt from the top)", gnTop))
}

// ============================================================ 7. both hosts, and the cost of a frame
print("\n7. hosts and cost")
for c in [configs[0], configs[2]] {
    var worst = 0.0, apart = 999.0
    let length = c.make().duration
    for k in 1...6 {
        let v = frameAt(c, length * Double(k) / 7)
        let a = renderView(v, flipped: false), b = renderView(v, flipped: true)
        worst = max(worst, meanDiff(a, b))
        apart = min(apart, meanDiff(b, upsideDown(b)))
    }
    check("\(c.name): the same picture on a bottom-up and a top-down host", worst < 0.05 && apart > 2,
          String(format: "(worst mean difference %.4f / 255; upside down would be %.1f)", worst, apart))
}
for (c, t, key) in [(configs[0], 1.83, "dabke.terrace"), (configs[0], 8.6, "dabke.terrace"), (configs[2], 4.5, "night.lit"), (configs[2], 10.6, "night.lit"),
                    (configs[2], 12.9, "night.lit")] {
    let v = frameAt(c, t)
    let (_, g) = newSheet(Int(988 * 2), 60)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    g.cgContext.scaleBy(x: 2, y: 2)
    let f0 = CFAbsoluteTimeGetCurrent()
    v.draw(v.bounds)                                    // the first frame paints the scenery: timed apart
    let first = (CFAbsoluteTimeGetCurrent() - f0) * 1000
    v.draw(v.bounds)
    let n = 60, t0 = CFAbsoluteTimeGetCurrent()
    for _ in 0..<n { v.draw(v.bounds) }
    NSGraphicsContext.restoreGraphicsState()
    let ms = (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1000
    let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 988, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 988, height: 30)); root.wantsLayer = true
    win.contentView = root; v.frame = root.bounds; root.addSubview(v)
    win.orderFrontRegardless()
    v.needsDisplay = true; v.displayIfNeeded(); CATransaction.flush()
    v.needsDisplay = true; v.displayIfNeeded(); CATransaction.flush()
    var times: [Double] = []
    for _ in 0..<40 {
        v.needsDisplay = true
        let t1 = CACurrentMediaTime()
        v.displayIfNeeded(); CATransaction.flush()
        times.append((CACurrentMediaTime() - t1) * 1000)
    }
    times.sort()
    let layer = (v as! any Rigged).scenery.cached(key)
    let scale = v.window?.backingScaleFactor ?? 0
    win.orderOut(nil)
    print(String(format: "  %@ at %.2f s: %.2f ms a frame at 2x (~%.0f%% of a core at 60 fps; the first frame, painting the scenery, %.1f ms); layer-backed window median %.2f ms (~%.0f%% of a core), worst %.2f ms",
                 c.name as NSString, t, ms, ms * 6, first, times[20], times[20] * 6, times.last!))
    check("\(c.name) at \(t) s: within the ~5 ms a frame budget at 60 fps (bitmap and layer-backed)", ms < 5 && times[20] < 5,
          String(format: "(%.2f / %.2f ms)", ms, times[20]))
    check("\(c.name) at \(t) s: through the window the scenery is cached at 2x or more (window \(scale)x)",
          layer.map { CGFloat($0.image.width) >= 2 * $0.points.width && CGFloat($0.image.height) >= 2 * $0.points.height } ?? false,
          layer.map { "(\($0.image.width) x \($0.image.height) px for \(Int($0.points.width)) x \(Int($0.points.height)) pt)" } ?? "(nothing cached)")
}

// ============================================================ 8. the caches at full resolution
print("\n8. the caches (full resolution)")
for (c, t, keys) in [(configs[0], 4.0, ["dabke.terrace", "dabke.bulbs.dim", "dabke.bulbs.0", "dabke.bulbs.1", "dabke.bulbs.flare"]), (configs[2], 13.0, ["night.lit", "night.dark"])] {
    let v = frameAt(c, t) as! any Rigged
    check("\(c.name): nothing cached before the first frame", keys.allSatisfy { v.scenery.cached($0) == nil } && v.scenery.builds == 0)
    _ = renderView(v, flipped: true, scale: 1)                     // a context that reports 1x, as the real bar's can
    for k in keys {
        let one = v.scenery.cached(k)
        check("\(c.name): drawn through a 1x context, '\(k)' is cached at >= 2x its point size",
              one.map { CGFloat($0.image.width) >= 2 * $0.points.width && CGFloat($0.image.height) >= 2 * $0.points.height && $0.points.width == 988 } ?? false,
              one.map { "(\($0.image.width) x \($0.image.height) px for \(Int($0.points.width)) x \(Int($0.points.height)) pt)" } ?? "(nothing cached)")
    }
    if let gn = v as? GoodNightScene {
        let ks = gn.sprites.keys
        check("good night: drawn through a 1x context, the five sleepers are sprites at >= 2x",
              ks.count == 5 && ks.allSatisfy { gn.sprites.cached($0)!.pixelScale >= 2 && CGFloat(gn.sprites.cached($0)!.image.width) >= 2 * gn.sprites.cached($0)!.rect.width - 0.5 },
              "(\(ks.sorted().joined(separator: ", ")))")
    }
    for _ in 0..<3 { _ = renderView(v, flipped: false); _ = renderView(v, flipped: true) }
    check("\(c.name): each layer painted once for all those frames", v.scenery.builds == keys.count, "(\(v.scenery.builds) builds)")
    _ = renderView(v, flipped: true, scale: 3)
    let three = v.scenery.cached(keys[0])
    check("\(c.name): painted again only for a finer context (3x: \(three.map { $0.image.width } ?? 0) px)",
          v.scenery.builds == 2 * keys.count && (three.map { CGFloat($0.image.width) >= 3 * $0.points.width } ?? false))
    // cached or painted straight in: the same picture, at 2x and at 1x
    for scale in [2, 1] as [CGFloat] {
        let sc = CelebrationScenery(), sp = FamilyMomentSprites()
        func art(_ cache: CelebrationScenery?, _ sprites: FamilyMomentSprites?) -> NSBitmapImageRep {
            let (rep, g) = newSheet(Int(988 * scale), Int(30 * scale))
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
            let cg = g.cgContext
            cg.scaleBy(x: scale, y: scale); cg.translateBy(x: 0, y: 30); cg.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
            let r = NSRect(x: 0, y: 0, width: 988, height: 30)
            if let x = v as? FamilyDabkeScene { FamilyDabkeArt.draw(x.timeline, sessions: 4, outfit: .none, headphones: false, in: r, scenery: cache) }
            if let x = v as? GoodNightScene { GoodNightArt.draw(t: x.timeline.t, outfit: .none, headphones: false, in: r, scenery: cache, sprites: sprites) }
            NSGraphicsContext.restoreGraphicsState()
            return rep
        }
        _ = art(sc, sp)
        let cached = art(sc, sp), direct = art(nil, nil)
        let d = meanDiff(cached, direct), m = maxDiff(cached, direct)
        let off = min(meanDiff(cached, shifted(direct, 1, 0)), meanDiff(cached, shifted(direct, 0, 1)))
        // at 2x: the same pixels (a sprite's resampling can move an edge pixel by a few levels). Through a 1x context the
        // 2x bitmaps are filtered down, softening hard edges by a pixel where painting at 1x does not: there, the proof is
        // that it is the same picture in the same place, far closer than the picture one pixel off
        check("\(c.name): at \(Int(scale))x the cached picture is the same as painting it straight in",
              scale == 2 ? (d < 0.05 && m <= 40) : (d < 3 && d < off / 2),
              String(format: "(mean difference %.4f / 255, at most %d; one pixel off would be %.2f)", d, m, off))
    }
}

// ============================================================ 9. no timer when idle
print("\n9. no timer unless it plays")
do {
    for c in [configs[0], configs[2]] {
        let v = c.make()
        let idle = !v.isPlaying
        for _ in 0..<5 { _ = renderView(v, flipped: true) }
        let r = rig(c); r.play(); r.run(until: 1)
        let during = r.view.isPlaying
        r.view.stop()
        check("\(c.name): no timer before play() (even when drawn), one while it plays, none after stop()", idle && !v.isPlaying && during && !r.view.isPlaying)
    }
}

} // !quick

// ============================================================ 10. stills at real size
print("\n10. stills")
let dabkeShots: [(Int, Double, String)] = [
    (0, 0.2, "the dabke 0.2 s: the family in a line on the terrace, holding hands"), (0, 1.05, "1.05 s: step (Baba twirls the mandil)"),
    (0, 1.62, "1.62 s: the kick"), (0, 1.83, "1.83 s: STOMP! the tiles flash, dust, the caption pops (firm haptic)"),
    (0, 3.3, "3.3 s: stepping along"), (0, 5.84, "5.84 s: another stomp"), (0, 8.55, "8.55 s: they let go and cheer, confetti"),
    (1, 4.4, "8 sessions, the mug in its glasses"),
]
let nightShots: [(Int, Double, String)] = [
    (2, 0.7, "good night 0.7 s: everyone in the salon, Baba: Yalla, 3al takht!"), (2, 2.5, "2.5 s: off to bed, yawning"),
    (2, 3.75, "3.75 s: Loulou switches the salon off on her way"), (2, 4.6, "4.6 s: Ahmad flexes good night"),
    (2, 6.6, "6.6 s: Ahmad asleep, Yasso: Bonne nuit Loulou!"), (2, 7.9, "7.9 s: Baba"), (2, 9.4, "9.4 s: Mama, Loulou at her desk"),
    (2, 10.8, "10.8 s: Loulou waves: W ento min ahlo"), (2, 11.7, "11.7 s: into bed"), (2, 12.5, "12.5 s: her light goes out"),
    (2, 13.4, "13.4 s: Good night Loulou, the Zzz, a shooting star"),
]
for (w, name) in [(988 as CGFloat, "988"), (572, "572")] {
    let shots = dabkeShots + nightShots
    let rowH = 60 + 26
    let (sheet, g) = newSheet(Int(w * 2) + 20, rowH * shots.count + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.12, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: sheet.pixelsWide, height: sheet.pixelsHigh).fill()
    for (i, s) in shots.enumerated() {
        let y0 = CGFloat(sheet.pixelsHigh - (i + 1) * rowH)
        label(s.2, 10, y0 + 62, size: 14)
        g.cgContext.draw(renderView(frameAt(configs[s.0], s.1, width: w, outfit: s.0 == 1 ? .glasses : .none), flipped: true).cgImage!,
                         in: CGRect(x: 10, y: y0, width: w * 2, height: 60))
    }
    NSGraphicsContext.restoreGraphicsState()
    savePNG(sheet, path("sheet-\(name)"))
}
do {
    let D = FamilyDabkeArt.layout(width: 988)
    savePNG(closeUp(frameAt(configs[0], 1.84), x0: D.house - 60, width: 240, zoom: 3), path("zoom-dabke-stomp"))
    savePNG(closeUp(frameAt(configs[0], 2.8), x0: 0, width: 240, zoom: 3), path("zoom-dabke-house"))
    savePNG(closeUp(frameAt(configs[0], 3.2, outfit: .gradCap), x0: D.table - 40, width: 988 - D.table + 40, zoom: 3), path("zoom-dabke-table"))
    savePNG(closeUp(frameAt(configs[0], 8.6), x0: D.house + 20, width: 240, zoom: 3), path("zoom-dabke-cheer"))
    let N = NightLayout(width: 988)
    savePNG(closeUp(frameAt(configs[2], 0.8), x0: N.room(.salon).minX - 90, width: 300, zoom: 3), path("zoom-night-salon"))
    savePNG(closeUp(frameAt(configs[2], 9.4), x0: N.houseMinX - 10, width: 240, zoom: 3), path("zoom-night-parents"))
    savePNG(closeUp(frameAt(configs[2], 7.0), x0: N.room(.loulou).minX - 4, width: 200, zoom: 3), path("zoom-night-desk"))
    savePNG(closeUp(frameAt(configs[2], 6.6), x0: N.room(.ahmad).minX - 4, width: 240, zoom: 3), path("zoom-night-kids"))
    savePNG(closeUp(frameAt(configs[2], 13.0), x0: N.room(.loulou).minX - 20, width: 300, zoom: 3), path("zoom-night-end"))
    savePNG(closeUp(frameAt(configs[2], 13.0), x0: 0, width: N.houseMinX + 20, zoom: 2), path("zoom-night-garden"))
    savePNG(closeUp(frameAt(configs[2], 13.0), x0: N.houseMaxX - 20, width: 988 - N.houseMaxX + 20, zoom: 2), path("zoom-night-sea"))
}

// ============================================================ 11. GIFs
print("\n11. GIFs")
// the shows tick at 60 fps; a GIF cannot hold 60 (browsers slow delays under 2/100 s right down), so every other tick
for (i, file, w) in [(0, "dabke", 988.0), (2, "goodnight", 988.0), (2, "goodnight-572", 572.0)] as [(Int, String, CGFloat)] {
    let r = rig(configs[i], width: w, seed: 11); r.play()
    var frames: [CGImage] = [renderView(r.view, flipped: true).cgImage!]
    var n = 0
    while r.view.isPlaying {
        r.clock += 1.0 / 60; r.view.tick(); n += 1
        if n % 2 == 0 { frames.append(renderView(r.view, flipped: true).cgImage!) }
    }
    writeGIF(frames, path(file, "gif"), fps: 30)
    print("  \(file): \(n) ticks at 60 fps, \(frames.count) frames in the GIF at 30 fps, \(Int(w)) pt at 2x")
}

print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote \(path("sheet-988")), -sheet-572.png, -zoom-*.png and GIFs")
if failures > 0 { exit(1) }
