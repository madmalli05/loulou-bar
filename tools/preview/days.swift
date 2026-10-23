import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// The special days, proved offscreen (src/MomentDays.swift): each view exactly as the app builds it (`IndependenceScene()`,
// `BirthdayScene()`, `NewYearScene()`, wired for taps), each timeline on a simulated clock (done exactly once at its
// end, every haptic once even with late frames, nothing after stop(), no timer before play() or after the end, the log
// never carries Ahmad's note), the countdown's seconds and midnight, a real run on the main run loop at ~60 fps, the
// flag's proportions measured in pixels, nothing above the bar's top edge, the captions inside the bar at 572-1000 pt,
// both hosts drawing the same pixels, the cached scenery at full resolution (never under 2x, even through a context that
// reports 1x) and the same picture as painting it straight in, the frame cost at 60 fps (bitmap and layer-backed
// window), stills at real size and a GIF of each.
//   bash tools/preview.sh days /path/out.png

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
/// Pure drawing on a transparent sheet, top-down, at 2x, `pad` points of room above the bar.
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

/// What the harness needs from each day's view (they all have it).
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
extension IndependenceScene: Rigged {}
extension BirthdayScene: Rigged {}
extension NewYearScene: Rigged {}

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

let shortNote = "Kel 3am w enti b alf kheir ya Loulou 💜"
let longNote = "Happy birthday to the best sister and the best doctor-to-be in Beirut and Montreal, I am so proud of you, eat cake for me 🎂💜"
let arabicNote = "كل عام وانتِ بخير يا لولو 💜"

/// Every configuration the app can make.
struct Config {
    let name: String
    let make: () -> any Rigged
}
let configs: [Config] = [
    Config(name: "independence") { IndependenceScene() },
    Config(name: "birthday") { BirthdayScene() },
    Config(name: "birthday + note") { let v = BirthdayScene(); v.note = shortNote; return v },
    Config(name: "birthday + long note") { let v = BirthdayScene(); v.note = longNote; return v },
    Config(name: "birthday + Arabic note") { let v = BirthdayScene(); v.note = arabicNote; return v },
    Config(name: "new year countdown") { let v = NewYearScene(); v.year = 2027; v.countdown = true; return v },
    Config(name: "new year") { let v = NewYearScene(); v.year = 2027; return v },
]
func rig(_ c: Config, width: CGFloat = 988, seed: UInt64 = 7) -> Rig { Rig(c.make(), width: width, seed: seed) }
/// The wall each day caches (the birthday also caches the bunting and the table, in front of the balloons).
func sceneryKey(_ c: Config) -> String {
    c.name.hasPrefix("independence") ? "independence" : c.name.hasPrefix("birthday") ? "birthday" : "new year"
}

// ============================================================ 1. built exactly as the app builds them
print("1. the views the app gets from IndependenceScene(), BirthdayScene(), NewYearScene()")
do {
    let views: [(String, NSView & MomentScene)] = [("IndependenceScene()", IndependenceScene()), ("BirthdayScene()", BirthdayScene()),
                                                   ("NewYearScene()", NewYearScene())]
    for (name, v) in views {
        check("\(name) is wired for taps", tapViewWiringProblem(v) == nil, tapViewWiringProblem(v) ?? "")
        var taps = 0
        v.onTap = { taps += 1 }
        _ = (v as! NSButton).target?.perform((v as! NSButton).action, with: v)
        check("\(name): 988 x 30, top-down; its action reaches onTap; no timer yet",
              v.frame.size == NSSize(width: 988, height: 30) && v.isFlipped && taps == 1 && !(v as! any Rigged).isPlaying)
    }
    let b = BirthdayScene()
    let d0 = b.duration
    b.note = shortNote; let d1 = b.duration
    b.note = longNote; let d2 = b.duration
    let n = NewYearScene(); n.countdown = true; let c1 = n.duration; n.countdown = false; let c0 = n.duration
    check("durations: independence 8 s, birthday 9 s (a long note longer, at most 20), new year 16 s / 6 s",
          IndependenceScene().duration == 8 && d0 == 9 && d1 == 9 && d2 > 9 && d2 <= 20 && c1 == 16 && c0 == 6,
          String(format: "(birthday %.1f / %.1f / %.1f with a long note; new year %.0f / %.0f)", d0, d1, d2, c1, c0))
    check("the new year's default year is the coming one", NewYearScene().year >= 2026)
    check("the clock runs at 60 fps", CelebrationPlayer.fps == 60, "(\(CelebrationPlayer.fps))")
}

// ============================================================ 2. the timelines on a simulated clock
print("\n2. timelines (simulated clock)")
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
    check("\(c.name): every cue after the first frame and before the end; the confetti gone by the end",
          plan.haptics.allSatisfy { $0.at > 0 && $0.at < length } && plan.bursts.allSatisfy { $0.at > 0 && $0.at < length } && r.view.timeline.confetti.isEmpty)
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
    h.play(); h.run(until: length + 0.5)
    check("\(c.name): it plays again from the start", h.dones.count == 1 && h.haptics.count == before + want.count)

    let secret = ["Loulou", "kheir", "sister", "Montreal", "proud", "لولو", "بخير"]
    check("\(c.name): two log lines, never the note", r.logs.count == 2 && r.logs.allSatisfy { l in l.hasPrefix("days: ") && !secret.contains { l.contains($0) } },
          "(\(r.logs.joined(separator: " | ")))")
}

// ============================================================ 3. the countdown
print("\n3. the countdown")
do {
    let v = NewYearScene(); v.year = 2027; v.countdown = true
    let plan = v.timeline.plan
    let lights = plan.haptics.filter { !$0.firm && $0.at < 10 }.map { $0.at }
    check("a light tap as each number from 9 to 1 comes, a firm one at exactly 10 s (midnight)",
          lights == (1...9).map { Double($0) } && plan.haptics.contains { $0.firm && $0.at == 10 } && NewYearArt.midnight(countdown: true) == 10)
    check("without the countdown the greeting comes at once", NewYearArt.midnight(countdown: false) == 0 && NewYearArt.length(countdown: false) == 6)
    // the numbers on screen: 10 in the first second ... 1 in the tenth, nothing after (measured in pixels at the centre)
    func centreBrightness(_ t: Double) -> Double {
        let r = rig(configs[5]); r.play(); r.run(until: t)
        let rep = renderView(r.view, flipped: true)
        var sum = 0.0
        for y in 14..<46 { for x in (988 - 24)..<(988 + 24) { let c = rep.colorAt(x: x, y: y)!; sum += Double(c.redComponent + c.greenComponent + c.blueComponent) } }
        return sum
    }
    let mid = (0..<10).map { centreBrightness(Double($0) + 0.45) }
    let gap = (1..<10).map { centreBrightness(Double($0) + 0.98) }
    check("each number is bright mid-second and gone as the next comes", zip(mid.dropFirst(), gap).allSatisfy { $0.0 > $0.1 * 3 },
          String(format: "(mid-second %.0f, just before the next %.0f)", mid.reduce(0, +) / 10, gap.reduce(0, +) / 9))
}

// ============================================================ 4. a real run on the main run loop
print("\n4. a real run (the timer on the main run loop)")
do {
    let v = NewYearScene(); v.year = 2027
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
    check("new year (6 s): done once by itself, timer gone, ~60 fps and no more (also in the event-tracking mode)",
          done == 1 && !v.isPlaying && fps <= 63 && fps > 40, String(format: "(%d ticks, %.1f per second)", ticks, fps))
}

// ============================================================ 5. the flag, measured
print("\n5. the flag")
do {
    // a still flag (no wave), the cedar grown: rows of red / white / red, the cedar touching both reds, as wide as tall
    let fw: CGFloat = 300, fh: CGFloat = 200
    let (rep, g) = newSheet(Int(fw), Int(fh))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    g.cgContext.translateBy(x: 0, y: fh); g.cgContext.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: g.cgContext, flipped: true)
    CelebrationArt.drawLebaneseFlag(in: NSRect(x: 0, y: 0, width: fw, height: fh), t: 0, wave: 0)
    NSGraphicsContext.restoreGraphicsState()
    func kind(_ x: Int, _ y: Int) -> Character {
        let c = rep.colorAt(x: x, y: y)!
        if c.redComponent > 0.8 && c.greenComponent < 0.3 { return "r" }
        if c.redComponent > 0.9 && c.greenComponent > 0.9 && c.blueComponent > 0.9 { return "w" }
        if c.greenComponent > 0.35 && c.redComponent < 0.2 { return "g" }
        return "?"
    }
    let edge = (0..<Int(fh)).map { kind(10, $0) }
    let reds = edge.filter { $0 == "r" }.count, whites = edge.filter { $0 == "w" }.count
    var gx0 = Int.max, gx1 = 0, gy0 = Int.max, gy1 = 0
    for y in 0..<Int(fh) { for x in 0..<Int(fw) where kind(x, y) == "g" { gx0 = min(gx0, x); gx1 = max(gx1, x); gy0 = min(gy0, y); gy1 = max(gy1, y) } }
    let band = fh / 2, cw = CGFloat(gx1 - gx0 + 1), ch = CGFloat(gy1 - gy0 + 1)
    check("red, white, red at 1 : 2 : 1", abs(CGFloat(reds) - fh / 2) <= 2 && abs(CGFloat(whites) - fh / 2) <= 2, "(\(reds) red rows, \(whites) white rows of \(Int(fh)))")
    check("the cedar fills the white band from red to red, centred, about as wide as it is tall",
          ch >= band * 0.92 && ch <= band + 1 && abs(CGFloat(gx0 + gx1) / 2 - fw / 2) < 2 && cw / ch > 0.85 && cw / ch < 1.15,
          String(format: "(%.0f x %.0f in a band %.0f tall, centre %.1f)", cw, ch, band, CGFloat(gx0 + gx1) / 2))
    savePNG(rep, path("flag-measured"))
    // on the bar: 27 pt tall (6.75 / 13.5 / 6.75), and the small one on its pole 2 : 3
    let L = IndependenceArt.layout(width: 988)
    check("the flag on its pole is 2 : 3", abs(L.flag.width / L.flag.height - 1.5) < 0.01, String(format: "(%.1f x %.1f pt)", L.flag.width, L.flag.height))
}

// ============================================================ 6. nothing above the top edge
print("\n6. the top edge")
do {
    let pad: CGFloat = 20
    var mugTop = CGFloat.infinity
    for lift in stride(from: 0.0, through: 3.0, by: 0.5) {
        for squash in [-0.2, 0, 0.3] as [CGFloat] {
            var p = MascotPose(); p.mood = .excited; p.lift = CGFloat(lift); p.squash = squash; p.wave = CGPoint(x: 1, y: 1)
            let rep = drawLoose(width: 60, pad: pad) {
                MascotArt.draw(p, feet: CGPoint(x: 30, y: CelebrationArt.ground), height: 17)
                CelebrationArt.drawPartyHat(pose: p, feet: CGPoint(x: 30, y: CelebrationArt.ground), height: 17)
            }
            mugTop = min(mugTop, highest(rep, pad: pad))
        }
    }
    check("the mug in its party hat, at the top of a hop, under the bar's top edge", mugTop >= 0, String(format: "(highest pixel %.1f pt from the top)", mugTop))
    var docTop = CGFloat.infinity
    for k in 0..<24 {
        let t = Double(k) / 24
        let rep = drawLoose(width: 60, pad: pad) {
            let hand = DoctorArt.drawDancer(.cheer, x: 30, feet: CelebrationArt.ground, t: t, beat: k / 12, phase: CGFloat(k % 12) / 12)
            CelebrationArt.drawHandFlag(at: hand, t: t)
        }
        docTop = min(docTop, highest(rep, pad: pad))
    }
    check("the doctor cheering with her little flag, under the top edge", docTop >= 0, String(format: "(highest pixel %.1f pt from the top)", docTop))
    // the flame's tip: 4 pt above the wick, 1 pt above the candle, at most x1.18 in a flicker (the scene is opaque, so by geometry)
    let cakeTop = CelebrationArt.ground - 19.6 - 1.0 - 4.0 * 1.18
    check("the candles' flames stay under the top edge", cakeTop >= 1, String(format: "(the highest flame tip %.1f pt from the top)", cakeTop))
}

// ============================================================ 7. layout at the widths the bar can give
print("\n7. layout")
for w in [572, 760, 988, 1000] as [CGFloat] {
    let L = IndependenceArt.layout(width: w)
    let (l, r) = IndependenceArt.cards(width: w)
    let wholeL = CelebrationArt.lineWidth(IndependenceArt.english, l.font) <= l.rect.width - 14 + 0.5
    let wholeR = CelebrationArt.lineWidth(IndependenceArt.arabic, r.font) <= r.rect.width - 14 + 0.5
    check("\(Int(w)) pt independence: both lines whole, inside the bar, clear of the doctor, the pole and the mug",
          wholeL && wholeR && l.rect.minX >= 4 && l.rect.maxX < L.doctor - 12 && r.rect.minX > L.mug + 13 && r.rect.maxX <= w - 4 && L.pole > L.doctor + 8 && L.flag.maxX < L.mug - 11,
          String(format: "(english %.0f-%.0f at %.1f pt, doctor %.0f, flag %.0f-%.0f, mug %.0f, arabic %.0f-%.0f)", l.rect.minX, l.rect.maxX, l.font.pointSize, L.doctor, L.flag.minX, L.flag.maxX, L.mug, r.rect.minX, r.rect.maxX))
    let B = BirthdayArt.layout(width: w)
    let tc = BirthdayArt.titleCard(width: w)
    let nc = BirthdayArt.noteCard(shortNote, width: w)
    check("\(Int(w)) pt birthday: the title whole and clear of the mug, the note clear of the doctor, both inside",
          CelebrationArt.lineWidth(BirthdayArt.title, tc.font) <= tc.rect.width - 14 + 0.5 && tc.rect.minX >= 4 && tc.rect.maxX < B.mug - 13 &&
          nc.rect.minX > B.doctor + 12 && nc.rect.maxX <= w - 4 && B.cake - 18 > B.mug + 10 && B.cake + 18 < B.doctor - 9,
          String(format: "(title %.0f-%.0f, mug %.0f, cake %.0f, doctor %.0f, note %.0f-%.0f at %.1f pt)", tc.rect.minX, tc.rect.maxX, B.mug, B.cake, B.doctor, nc.rect.minX, nc.rect.maxX, nc.font.pointSize))
    let N = NewYearArt.layout(width: w, year: 2027)
    let bulbsOK = N.bulbs.allSatisfy { $0 > 8 && $0 < w - 8 } && N.bulbs.filter { $0 < N.mug }.allSatisfy { $0 < N.mug - 25 } && N.bulbs.filter { $0 > N.doctor }.count == 5
    check("\(Int(w)) pt new year: the greeting whole and centred, the dancers beside it, the bulbs clear of them",
          CelebrationArt.lineWidth(NewYearArt.title(2027), N.font) <= N.card.width - 14 + 0.5 && N.mug - 7 - 12 > 0 && N.doctor + 12 < w && bulbsOK,
          String(format: "(card %.0f-%.0f, mug %.0f, doctor %.0f, bulbs %@)", N.card.minX, N.card.maxX, N.mug, N.doctor, N.bulbs.sorted().map { String(Int($0)) }.joined(separator: " ")))
}
do {
    let t = BirthdayArt.timing(note: longNote, width: 572)
    let (nr, nf) = BirthdayArt.noteCard(longNote, width: 572)
    let over = CelebrationArt.overflow(longNote, font: nf, pill: nr)
    let end = t.slideFrom + Double(over / t.speed)
    check("a long note at 572 pt slides to its end and is read before the fade", over > 0 && end + 1.0 <= t.length - 0.5 + 1e-9,
          String(format: "(overflows %.0f pt, slides %.1f-%.1f s at %.0f pt/s, the show lasts %.1f s)", over, t.slideFrom, end, t.speed, t.length))
}

// ============================================================ 8. both hosts, and the cost of a frame
print("\n8. hosts and cost")
func frameAt(_ c: Config, _ t: Double, width: CGFloat = 988, seed: UInt64 = 11, outfit: MugOutfit = .none) -> NSView {
    Wardrobe.current = outfit
    let r = rig(c, width: width, seed: seed); r.play(); r.run(until: t)
    Wardrobe.current = .none
    return r.view
}
for (i, c) in configs.enumerated() where [0, 2, 5].contains(i) {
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
for (c, t) in [(configs[0], 1.2), (configs[0], 4.6), (configs[2], 5.0), (configs[5], 10.8)] {
    let v = frameAt(c, t)
    let (_, g) = newSheet(Int(988 * 2), 60)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    g.cgContext.scaleBy(x: 2, y: 2)
    let f0 = CFAbsoluteTimeGetCurrent()
    v.draw(v.bounds)                                    // the first frame paints the scenery: timed apart
    let first = (CFAbsoluteTimeGetCurrent() - f0) * 1000
    let n = 100, t0 = CFAbsoluteTimeGetCurrent()
    for _ in 0..<n { v.draw(v.bounds) }
    NSGraphicsContext.restoreGraphicsState()
    let ms = (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1000
    let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 988, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 988, height: 30)); root.wantsLayer = true
    win.contentView = root; v.frame = root.bounds; root.addSubview(v)
    win.orderFrontRegardless()
    v.needsDisplay = true; v.displayIfNeeded(); CATransaction.flush()
    var times: [Double] = []
    for _ in 0..<40 {
        v.needsDisplay = true
        let t1 = CACurrentMediaTime()
        v.displayIfNeeded(); CATransaction.flush()
        times.append((CACurrentMediaTime() - t1) * 1000)
    }
    times.sort()
    let layer = (v as! any Rigged).scenery.cached(sceneryKey(c))
    let scale = v.window?.backingScaleFactor ?? 0
    win.orderOut(nil)
    print(String(format: "  %@ at %.1f s: %.2f ms a frame at 2x (~%.0f%% of a core at 60 fps; the first frame, painting the scenery, %.2f ms); layer-backed window median %.2f ms (~%.0f%% of a core at 60 fps), worst %.2f ms",
                 c.name as NSString, t, ms, ms * 6, first, times[20], times[20] * 6, times.last!))
    check("\(c.name) at \(t) s: under 8 ms at 2x, layer-backed median under 12 ms", ms < 8 && times[20] < 12)
    check("\(c.name) at \(t) s: within the ~5 ms a frame budget at 60 fps (bitmap and layer-backed)", ms < 5 && times[20] < 5,
          String(format: "(%.2f / %.2f ms)", ms, times[20]))
    check("\(c.name) at \(t) s: through the window the scenery is cached at 2x or more (window \(scale)x)",
          layer.map { CGFloat($0.image.width) >= 2 * $0.points.width && CGFloat($0.image.height) >= 2 * $0.points.height } ?? false,
          layer.map { "(\($0.image.width) x \($0.image.height) px for \(Int($0.points.width)) x \(Int($0.points.height)) pt)" } ?? "(nothing cached)")
}

// ============================================================ 8b. the cached scenery at full resolution
print("\n8b. the scenery cache (full resolution)")
for (i, c) in configs.enumerated() where [0, 2, 5].contains(i) {
    let length = c.make().duration
    let v = frameAt(c, length * 0.55) as! any Rigged
    let keys = c.name.hasPrefix("birthday") ? ["birthday", "birthday.front"] : [sceneryKey(c)]
    check("\(c.name): nothing cached before the first frame", keys.allSatisfy { v.scenery.cached($0) == nil } && v.scenery.builds == 0)
    // built the app's way, drawn through a context that reports 1x (as the real bar's can): still 2x pixels
    _ = renderView(v, flipped: true, scale: 1)
    for k in keys {
        let one = v.scenery.cached(k)
        check("\(c.name): drawn through a 1x context, '\(k)' is cached at >= 2x its point size",
              one.map { CGFloat($0.image.width) >= 2 * $0.points.width && CGFloat($0.image.height) >= 2 * $0.points.height && $0.points.width == 988 } ?? false,
              one.map { "(\($0.image.width) x \($0.image.height) px for \(Int($0.points.width)) x \(Int($0.points.height)) pt)" } ?? "(nothing cached)")
    }
    for _ in 0..<3 { _ = renderView(v, flipped: false); _ = renderView(v, flipped: true) }
    let twice = v.scenery.builds
    _ = renderView(v, flipped: true, scale: 3)
    let three = v.scenery.cached(keys[0])
    check("\(c.name): painted once for every 2x frame, again only for a finer context (3x: \(three.map { $0.image.width } ?? 0) px)",
          twice == keys.count && v.scenery.builds == 2 * keys.count && (three.map { CGFloat($0.image.width) >= 3 * $0.points.width } ?? false))
    // cached or painted straight in: the same picture, at 2x and at 1x
    for scale in [2, 1] as [CGFloat] {
        let sc = CelebrationScenery()
        func art(_ cache: CelebrationScenery?) -> NSBitmapImageRep {
            let (rep, g) = newSheet(Int(988 * scale), Int(30 * scale))
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
            let cg = g.cgContext
            cg.scaleBy(x: scale, y: scale); cg.translateBy(x: 0, y: 30); cg.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
            let r = NSRect(x: 0, y: 0, width: 988, height: 30)
            if let x = v as? IndependenceScene { IndependenceArt.draw(x.timeline, outfit: .none, headphones: false, in: r, scenery: cache) }
            if let x = v as? BirthdayScene { BirthdayArt.draw(x.timeline, note: x.note, outfit: .none, headphones: false, in: r, scenery: cache) }
            if let x = v as? NewYearScene {
                NewYearArt.draw(x.timeline, countdown: x.countdown, year: x.year, outfit: .none, headphones: false, in: r, scenery: cache)
            }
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
        check("\(c.name): at \(Int(scale))x the cached scenery is the same picture as painting it straight in",
              scale == 2 ? (d < 0.02 && m <= 3) : (d < 2.5 && d < off / 2),
              String(format: "(mean difference %.4f / 255, at most %d; one pixel off would be %.2f)", d, m, off))
    }
}

// ============================================================ 9. stills at real size
print("\n9. stills")
let shots: [(Int, Double, String)] = [
    (0, 0.45, "independence 0.45 s: the flag unfurls across the bar"), (0, 1.35, "independence 1.35 s: the cedar grows in"),
    (0, 2.4, "independence 2.4 s: the cedar is up (confetti, sparkles)"), (0, 3.4, "independence 3.4 s: the flag comes down onto its pole"),
    (0, 4.6, "independence 4.6 s: fireworks, the doctor and the mug cheer"), (0, 6.3, "independence 6.3 s"),
    (2, 1.8, "birthday 1.8 s: balloons, the cake, party hats"), (2, 4.1, "birthday 4.1 s: a deep breath"),
    (2, 4.6, "birthday 4.6 s: the puff, the flames go out"), (2, 5.6, "birthday 5.6 s: smoke curls, confetti, Ahmad's line"),
    (4, 6.5, "birthday 6.5 s with an Arabic note"), (3, 8.5, "birthday 8.5 s with a long note (it slides)"),
    (5, 0.5, "new year 0.5 s: 10"), (5, 3.35, "new year 3.35 s: 7 (three bulbs out)"), (5, 9.6, "new year 9.6 s: 1"),
    (5, 10.12, "new year 10.12 s: midnight!"), (5, 11.6, "new year 11.6 s: fireworks, dancing"), (6, 2.0, "new year (1 January) 2.0 s"),
]
for (w, name) in [(988 as CGFloat, "988"), (572, "572")] {
    let rowH = 60 + 26
    let (sheet, g) = newSheet(Int(w * 2) + 20, rowH * shots.count + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.12, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: sheet.pixelsWide, height: sheet.pixelsHigh).fill()
    for (i, s) in shots.enumerated() {
        let y0 = CGFloat(sheet.pixelsHigh - (i + 1) * rowH)
        label(s.2, 10, y0 + 62, size: 14)
        g.cgContext.draw(renderView(frameAt(configs[s.0], s.1, width: w), flipped: true).cgImage!, in: CGRect(x: 10, y: y0, width: w * 2, height: 60))
    }
    NSGraphicsContext.restoreGraphicsState()
    savePNG(sheet, path("sheet-\(name)"))
}
do {
    let w: CGFloat = 988, cx = (w / 2).rounded()
    savePNG(closeUp(frameAt(configs[0], 2.3), x0: cx - 80, width: 160), path("zoom-cedar"))
    savePNG(closeUp(frameAt(configs[0], 4.9), x0: cx - 70, width: 140), path("zoom-pole"))
    savePNG(closeUp(frameAt(configs[2], 1.8, outfit: .glasses), x0: cx - 75, width: 150), path("zoom-cake"))
    savePNG(closeUp(frameAt(configs[2], 4.62), x0: cx - 75, width: 150), path("zoom-puff"))
    savePNG(closeUp(frameAt(configs[2], 5.4), x0: cx - 75, width: 150), path("zoom-smoke"))
    savePNG(closeUp(frameAt(configs[5], 4.35), x0: cx - 130, width: 260, zoom: 3), path("zoom-countdown"))
    savePNG(closeUp(frameAt(configs[5], 11.3), x0: cx - 130, width: 260, zoom: 3), path("zoom-newyear"))
}

// ============================================================ 10. GIFs
print("\n10. GIFs")
// the shows tick at 60 fps; a GIF cannot hold 60 (browsers slow delays under 2/100 s right down), so every other tick
for (i, file, fps) in [(0, "independence", 30.0), (2, "birthday", 30.0), (5, "newyear-countdown", 15.0), (6, "newyear", 30.0)] {
    let r = rig(configs[i], seed: 11); r.play()
    var frames: [CGImage] = [renderView(r.view, flipped: true).cgImage!]
    var n = 0
    let every = Int(60 / fps)
    while r.view.isPlaying {
        r.clock += 1.0 / 60; r.view.tick(); n += 1
        if n % every == 0 { frames.append(renderView(r.view, flipped: true).cgImage!) }
    }
    writeGIF(frames, path(file, "gif"), fps: fps)
    print("  \(file): \(n) ticks at 60 fps, \(frames.count) frames in the GIF at \(Int(fps)) fps")
}

print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote \(path("sheet-988")), -sheet-572.png, -zoom-*.png, -flag-measured.png and GIFs")
if failures > 0 { exit(1) }
