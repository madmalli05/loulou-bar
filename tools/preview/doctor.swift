import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared

// The doctor in his pill, rendered offscreen: every activity big, then the pill at real size inside a mock
// Control Strip, then an animated tour. The pill is ~66x27pt (measured off a photo of the real bar).
// Since v1.24, after all of that (which must stay pixel-identical), everything she does now: at the REAL size the
// bar gives her (70 x 30 pt, from the log), both hosts, the priorities and rate limits in virtual time, the redraw
// cost of every new state, and GIFs.

func newSheet(_ w: Int, _ h: Int) -> (NSBitmapImageRep, NSGraphicsContext) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return (r, NSGraphicsContext(bitmapImageRep: r)!)
}
func label(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 13) {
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

let pillW: CGFloat = 66, pillH: CGFloat = 27
let purple = NSColor(srgbRed: 0.60, green: 0.31, blue: 0.93, alpha: 1)      // as photographed on the real bar
func drawPill(_ f: DoctorFrame) {
    let box = NSRect(x: 0, y: 0, width: pillW, height: pillH)
    purple.setFill(); NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
    DoctorArt.draw(f, in: box)
}

let outPath = CommandLine.arguments[1]

struct Cell { let name: String; let frame: DoctorFrame }
func F(_ a: DoctorActivity, t: Double, x: CGFloat = 33, facing: CGFloat = 1, day: DayPart = .afternoon, coffee: Bool = true, blink: CGFloat = 0) -> DoctorFrame {
    var f = DoctorFrame(); f.activity = a; f.t = t; f.x = x; f.facing = facing; f.day = day; f.coffee = coffee; f.blink = blink; return f
}
let cells: [Cell] = [
    Cell(name: "standing, afternoon", frame: F(.stand, t: 0.5, day: .afternoon)),
    Cell(name: "walking right (step 1)", frame: F(.walk, t: 0.12, x: 26)),
    Cell(name: "walking left (step 2)", frame: F(.walk, t: 0.37, x: 42, facing: -1)),
    Cell(name: "waving hi, morning", frame: F(.wave, t: 0.2, x: 33, day: .morning)),
    Cell(name: "waving hi (other way)", frame: F(.wave, t: 0.58, x: 33, day: .morning)),
    Cell(name: "studying, glasses + book", frame: F(.study, t: 2.0, x: 20, day: .afternoon)),
    Cell(name: "turning the page", frame: F(.study, t: 5.05, x: 20)),
    Cell(name: "an idea!", frame: F(.study, t: 9.3, x: 20, day: .evening)),
    Cell(name: "listening to a patient", frame: F(.patient, t: 1.0, day: .afternoon)),
    Cell(name: "patient: heart beats (lub)", frame: F(.patient, t: 2.65)),
    Cell(name: "patient: all clear, waves back", frame: F(.patient, t: 7.3)),
    Cell(name: "by the wall with coffee", frame: F(.wallSit, t: 1.0, coffee: true)),
    Cell(name: "sipping", frame: F(.wallSit, t: 4.2, coffee: true)),
    Cell(name: "resting by the wall, evening", frame: F(.wallSit, t: 1.0, day: .evening, coffee: false)),
    Cell(name: "cheering, confetti", frame: F(.cheer, t: 0.5, x: 33)),
    Cell(name: "cheering, later", frame: F(.cheer, t: 1.6, x: 33)),
    Cell(name: "asleep, night", frame: F(.sleep, t: 1.0, day: .night)),
]

var worstDiff = 0.0
do {
    let s: CGFloat = 8, cols = 3, cw = pillW * s + 24, ch = pillH * s + 34
    let rows = (cells.count + cols - 1) / cols
    let (rep, g) = newSheet(Int(CGFloat(cols) * cw + 24), Int(CGFloat(rows) * ch + 20))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    for (i, c) in cells.enumerated() {
        let col = i % cols, row = i / cols
        let ox = 16 + CGFloat(col) * cw
        let oy = CGFloat(rep.pixelsHeight) - 12 - CGFloat(row + 1) * ch + 6
        label(c.name, ox, oy + pillH * s + 5, size: 12)
        drawTopDown(g, origin: CGPoint(x: ox, y: oy), scale: s, height: pillH) { drawPill(c.frame) }
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
}
extension NSBitmapImageRep { var pixelsHeight: Int { pixelsHigh } }

// ---- the pill at real size, in a mock Control Strip (chevron, pill, brightness), magnified 4x with nearest-neighbour
do {
    let s: CGFloat = 4, barW: CGFloat = 200, barH: CGFloat = 30
    let sample: [(String, DoctorFrame)] = [("now: the emoji", F(.stand, t: 0)), ("walking", F(.walk, t: 0.12, x: 26)), ("studying", F(.study, t: 2, x: 20)),
                                           ("patient", F(.patient, t: 1.0)), ("coffee by the wall", F(.wallSit, t: 1.0)), ("waving", F(.wave, t: 0.2, day: .morning)), ("night", F(.sleep, t: 1, day: .night))]
    let (rep, g) = newSheet(Int(barW * s) + 40, Int((barH * s + 26) * CGFloat(sample.count)) + 20)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    for (i, e) in sample.enumerated() {
        let oy = CGFloat(rep.pixelsHeight) - 10 - CGFloat(i + 1) * (barH * s + 26) + 6
        label(e.0, 20, oy + barH * s + 4, size: 12)
        drawTopDown(g, origin: CGPoint(x: 20, y: oy), scale: s, height: barH) {
            NSColor.black.setFill(); NSRect(x: 0, y: 0, width: barW, height: barH).fill()
            // chevron
            NSColor(white: 0.22, alpha: 1).setFill(); NSBezierPath(roundedRect: NSRect(x: 4, y: 2, width: 26, height: 26), xRadius: 5, yRadius: 5).fill()
            ("‹" as NSString).draw(at: NSPoint(x: 13, y: 4), withAttributes: [.font: NSFont.systemFont(ofSize: 20, weight: .light), .foregroundColor: NSColor.white])
            // the pill
            NSGraphicsContext.current!.cgContext.saveGState()
            NSGraphicsContext.current!.cgContext.translateBy(x: 36, y: 1.5)
            if i == 0 {
                purple.setFill(); NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: pillW, height: pillH), xRadius: 6, yRadius: 6).fill()
                ("👋" as NSString).draw(at: NSPoint(x: 23, y: 3), withAttributes: [.font: NSFont.systemFont(ofSize: 16)])
            } else { drawPill(e.1) }
            NSGraphicsContext.current!.cgContext.restoreGState()
            // brightness
            NSColor(white: 0.22, alpha: 1).setFill(); NSBezierPath(roundedRect: NSRect(x: 36 + pillW + 6, y: 2, width: 60, height: 26), xRadius: 5, yRadius: 5).fill()
            ("☀︎" as NSString).draw(at: NSPoint(x: 36 + pillW + 28, y: 5), withAttributes: [.font: NSFont.systemFont(ofSize: 17), .foregroundColor: NSColor.white])
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath.replacingOccurrences(of: ".png", with: "-strip.png")))
}

// ---- one full walking cycle, frame by frame (the legs and arms are where a walk cycle goes wrong)
do {
    let s: CGFloat = 8, cols = 4, cw = pillW * s + 20, ch = pillH * s + 28
    let n = 8
    let (rep, g) = newSheet(Int(CGFloat(cols) * cw + 20), Int(CGFloat((n + cols - 1) / cols) * ch + 16))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHeight).fill()
    for i in 0..<n {
        let col = i % cols, row = i / cols
        let ox = 14 + CGFloat(col) * cw
        let oy = CGFloat(rep.pixelsHeight) - 10 - CGFloat(row + 1) * ch + 6
        let t = Double(i) * 0.0625
        label(String(format: "walk t=%.3f s (phase %d/8)", t, i), ox, oy + pillH * s + 4, size: 11)
        drawTopDown(g, origin: CGPoint(x: ox, y: oy), scale: s, height: pillH) { drawPill(F(.walk, t: t, x: 33)) }
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath.replacingOccurrences(of: ".png", with: "-walk.png")))
}

// ---- the real director, in virtual time: what she does, how often the pill redraws, and an animated GIF of the reel
final class World {
    var t = Date(timeIntervalSince1970: 1_800_000_000)
    var queue: [(Date, () -> Void)] = []
    func schedule(_ d: TimeInterval, _ f: @escaping () -> Void) { queue.append((t.addingTimeInterval(d), f)) }
    func run(to target: Date) {
        while let i = queue.indices.min(by: { queue[$0].0 < queue[$1].0 }), queue[i].0 <= target {
            let (when, f) = queue.remove(at: i); t = when; f()
        }
        t = target
    }
}
do {
    let reelLength = DoctorDirector.reel.reduce(0) { $0 + $1.seconds }
    // 1. what she does, and what it costs
    let w = World(); let d = DoctorDirector()
    d.now = { w.t }; d.schedule = { w.schedule($0, $1) }
    var redraws = 0; var names: [String] = []
    d.onChange = { redraws += 1 }; d.onSegment = { names.append($0) }
    d.paused = false; d.play(DoctorDirector.reel)
    let start = w.t
    w.run(to: start.addingTimeInterval(reelLength * 2))
    print(String(format: "reel: %d activities, %.1f s per round; over two rounds: %d redraws = %.0f per minute", DoctorDirector.reel.count, reelLength, redraws, Double(redraws) / (reelLength * 2 / 60)))
    print("  order: " + names.prefix(DoctorDirector.reel.count).joined(separator: "  >  "))
    let kinds = Set(DoctorDirector.reel.map { "\($0.activity)" })
    print("  every activity is in the reel: \(kinds.sorted().joined(separator: ", ")) -> \(kinds.count == 8 ? "ALL 8" : "MISSING SOME")")
    // paused (display asleep): must cost nothing at all
    d.paused = true
    let before = redraws
    w.run(to: w.t.addingTimeInterval(600))
    print("  paused (display asleep) for 10 minutes: \(redraws - before) redraws -> \(redraws == before ? "SILENT" : "NOT SILENT")")

    // 2. the GIF, sampled from the director's own frames at 10 fps
    let fps = 10.0, sc: CGFloat = 4
    let w2 = World(); let d2 = DoctorDirector()
    d2.now = { w2.t }; d2.schedule = { w2.schedule($0, $1) }
    d2.paused = false; d2.play(DoctorDirector.reel)
    let t0 = w2.t
    let n = Int(reelLength * fps)
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outPath.replacingOccurrences(of: ".png", with: "-reel.gif")) as CFURL,
                                               UTType.gif.identifier as CFString, n, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for i in 0..<n {
        w2.run(to: t0.addingTimeInterval(Double(i) / fps))
        let (rep, g) = newSheet(Int(pillW * sc) + 30, Int(pillH * sc) + 30)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHeight).fill()
        drawTopDown(g, origin: CGPoint(x: 15, y: 15), scale: sc, height: pillH) { drawPill(d2.frame) }
        NSGraphicsContext.restoreGraphicsState()
        CGImageDestinationAddImage(dest, rep.cgImage!, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / fps]] as CFDictionary)
    }
    CGImageDestinationFinalize(dest)
}
// ---- LIVE mode: her free-time mix, then a scripted day that exercises every trigger
do {
    func baseName(_ n: String) -> String { String(n.split(separator: "[").first ?? "").trimmingCharacters(in: .whitespaces) }
    // 1. thirty minutes of nothing in particular: what does she do, and for how long?
    var seed: UInt64 = 42
    func rng(_ r: ClosedRange<Double>) -> Double {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return r.lowerBound + (r.upperBound - r.lowerBound) * Double(seed >> 11) / Double(1 << 53)
    }
    let w = World(); let d = DoctorDirector()
    d.now = { w.t }; d.schedule = { w.schedule($0, $1) }; d.random = rng
    var log: [(Date, String)] = []
    var redraws = 0
    d.onSegment = { log.append((w.t, baseName($0))) }; d.onChange = { redraws += 1 }
    d.situation = DoctorDirector.Situation(focusing: false, onBreak: false, lowBattery: false, day: .afternoon)
    d.paused = false; d.startLive()
    let start = w.t, minutes = 30.0
    w.run(to: start.addingTimeInterval(minutes * 60))
    var time: [String: Double] = [:], count: [String: Int] = [:]
    for (i, e) in log.enumerated() {
        let end = i + 1 < log.count ? log[i + 1].0 : w.t
        time[e.1, default: 0] += end.timeIntervalSince(e.0); count[e.1, default: 0] += 1
    }
    let total = time.values.reduce(0, +)
    print("free time, \(Int(minutes)) simulated minutes, \(redraws) redraws = \(Int(Double(redraws) / minutes)) per minute:")
    for (k, v) in time.sorted(by: { $0.value > $1.value }) {
        print(String(format: "  %-22@ %5.1f%% of her time   %3d times", k as NSString, 100 * v / total, count[k] ?? 0))
    }
    let favourite = ((time["study"] ?? 0) + (time["patient"] ?? 0)) / total
    let picks = Double((count["study"] ?? 0) + (count["patient"] ?? 0)) / Double(log.filter { $0.1 != "walk" }.count)
    print(String(format: "study + patient: %.0f%% of her time, %.0f%% of her activities (walking between scenes aside) -> %@", 100 * favourite, 100 * picks, favourite >= 0.7 ? "THE TWO MOST COMMON" : "NOT DOMINANT ENOUGH"))
}

do {
    // 2. a scripted day: every trigger in turn
    let w = World(); let d = DoctorDirector()
    d.now = { w.t }; d.schedule = { w.schedule($0, $1) }
    var seed: UInt64 = 7
    d.random = { r in seed = seed &* 6364136223846793005 &+ 1442695040888963407; return r.lowerBound + (r.upperBound - r.lowerBound) * Double(seed >> 11) / Double(1 << 53) }
    let t0 = w.t
    var timeline: [(Double, String)] = []
    d.onSegment = { timeline.append((w.t.timeIntervalSince(t0), $0)) }
    func sit(_ f: (inout DoctorDirector.Situation) -> Void) { var s = d.situation; f(&s); d.situation = s }
    d.situation = DoctorDirector.Situation(focusing: false, onBreak: false, lowBattery: false, day: .afternoon)
    let script: [(Double, String, () -> Void)] = [
        (25, "FOCUS STARTS", { sit { $0.focusing = true } }),
        (55, "FOCUS ENDS: break starts, cheer", { sit { $0.focusing = false; $0.onBreak = true }; d.trigger(.cheer) }),
        (85, "break over", { sit { $0.onBreak = false } }),
        (92, "UNLOCK: wave", { d.trigger(.wave) }),
        (110, "BATTERY LOW", { sit { $0.lowBattery = true } }),
        (135, "plugged in", { sit { $0.lowBattery = false } }),
        (142, "NIGHT FALLS", { sit { $0.day = .night } }),
        (165, "unlock at night: wave", { d.trigger(.wave) }),
        (178, "MORNING", { sit { $0.day = .morning } }),
    ]
    for (at, name, act) in script { w.schedule(at) { timeline.append((at, ">>> " + name)); act() } }
    d.paused = false; d.startLive()
    // sample frames for a GIF at 6 fps while the scenario plays
    let fps = 6.0, sc: CGFloat = 4, total = 195.0
    let n = Int(total * fps)
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outPath.replacingOccurrences(of: ".png", with: "-live.gif")) as CFURL,
                                               UTType.gif.identifier as CFString, n, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for i in 0..<n {
        w.run(to: t0.addingTimeInterval(Double(i) / fps))
        let (rep, g) = newSheet(Int(pillW * sc) + 30, Int(pillH * sc) + 30)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHeight).fill()
        drawTopDown(g, origin: CGPoint(x: 15, y: 15), scale: sc, height: pillH) { drawPill(d.frame) }
        NSGraphicsContext.restoreGraphicsState()
        CGImageDestinationAddImage(dest, rep.cgImage!, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / fps]] as CFDictionary)
    }
    CGImageDestinationFinalize(dest)
    print("a scripted day (what she does when):")
    for (at, what) in timeline { print(String(format: "  %6.1f s  %@", at, what as NSString)) }
}

// =====================================================================================================
// v1.24: everything she does now. Headphones, music, code blue, on air, the focus guardian, browsing, class,
// typing, the hospital, a note waiting, a birthday and the disco. The pill at the size the real bar gives it
// (70 x 30 pt, from the log), drawn at 2x pixels through the REAL view and magnified with nearest-neighbour,
// so what reads here reads there.
// =====================================================================================================
var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}
func path(_ suffix: String) -> String { outPath.replacingOccurrences(of: ".png", with: suffix) }
func save(_ r: NSBitmapImageRep, _ p: String) { try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: p)) }
let realW: CGFloat = 70, realH: CGFloat = 30

/// The pill through DoctorPill.draw itself (which flips for a bottom-up host), `scale` pixels per point.
let realPill = DoctorPill()
realPill.frame = NSRect(x: 0, y: 0, width: realW, height: realH)
func pillPixels(_ f: DoctorFrame, scale: CGFloat = 2, flipped: Bool = true) -> NSBitmapImageRep {
    realPill.frozen = f
    let (b, bg) = newSheet(Int(realW * scale), Int(realH * scale))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
    drawTopDown(bg, origin: .zero, scale: scale, height: realH, flipped: flipped) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: realW, height: realH).fill()
        realPill.draw(realPill.bounds)
    }
    NSGraphicsContext.restoreGraphicsState()
    return b
}
/// The real pixels, just bigger.
func magnified(_ r: NSBitmapImageRep, _ k: Int) -> NSBitmapImageRep {
    let (m, mg) = newSheet(r.pixelsWide * k, r.pixelsHigh * k)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = mg
    mg.cgContext.interpolationQuality = .none
    mg.cgContext.draw(r.cgImage!, in: CGRect(x: 0, y: 0, width: m.pixelsWide, height: m.pixelsHigh))
    NSGraphicsContext.restoreGraphicsState()
    return m
}
func meanDiff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
    let n = a.bytesPerRow * a.pixelsHigh
    var t = 0.0
    for k in 0..<n { t += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
    return t / Double(n)
}

func N(_ a: DoctorActivity, _ t: Double, x: CGFloat = 35, facing: CGFloat = 1, day: DayPart = .afternoon,
       _ mod: (inout DoctorFrame) -> Void = { _ in }) -> DoctorFrame {
    var f = DoctorFrame(); f.activity = a; f.t = t; f.x = x; f.facing = facing; f.day = day; mod(&f); return f
}
let newStates: [(String, DoctorFrame)] = [
    ("N1 headphones on", N(.stand, 0.5) { $0.headphones = true }),
    ("N1 headphones, studying", N(.study, 2.0, x: 20) { $0.headphones = true }),
    ("N1 headphones, with a patient", N(.patient, 1.0) { $0.headphones = true }),
    ("N2 music: a bop and a note", N(.stand, 0.62) { $0.bop = true; $0.headphones = true }),
    ("N2 music: a nod over the book", N(.study, 0.25, x: 20) { $0.bop = true }),
    ("N2 music: coffee", N(.wallSit, 0.6) { $0.bop = true }),
    ("N3 code blue (light dim)", N(.codeBlue, 0.0)),
    ("N3 code blue (light bright)", N(.codeBlue, 0.5)),
    ("N3 power back: Clear!", N(.revive, 0.3)),
    ("N3 the shock", N(.revive, 0.6)),
    ("N3 revived: thumbs up", N(.revive, 2.0)),
    ("N4 on air: REC", N(.study, 2.0, x: 20) { $0.onAir = true }),
    ("N4 hair fix: smoothing", N(.hairFix, 0.85) { $0.onAir = true }),
    ("N4 hair fix: the ponytail", N(.hairFix, 1.6) { $0.onAir = true }),
    ("N4 hair fix: a smile for us", N(.hairFix, 2.6) { $0.onAir = true }),
    ("A focus guardian: tap tap", N(.watchTap, 0.46, x: 20)),
    ("A ...and a wagging finger", N(.watchTap, 2.4, x: 20)),
    ("B a study site: studying along", N(.study, 2.0, x: 20)),
    ("B a video: popcorn in bed", N(.popcorn, 1.4, x: 11.6)),
    ("B a handful", N(.popcorn, 0.5, x: 11.6)),
    ("C class soon: the bag", N(.grabBag, 0.6, x: 30, facing: -1)),
    ("C running out", N(.run, 0.1, x: 14, facing: -1)),
    ("C gone (a puff of dust)", N(.away, 0.3, x: -12)),
    ("F typing", N(.typing, 1.0, x: 20) { $0.keys = 13; $0.keyAge = 0.03 }),
    ("F typing, the next key", N(.typing, 1.1, x: 20) { $0.keys = 14; $0.keyAge = 0.03 }),
    ("F facepalm (backspaces)", N(.facepalm, 0.8, x: 20) { $0.keys = 22 }),
    ("F sent", N(.sent, 0.7, x: 20) { $0.keys = 22 }),
    ("F saved", N(.saved, 0.5, x: 20) { $0.keys = 22 }),
    ("G hospital: scrubs", N(.stand, 0.5) { $0.scrubs = true }),
    ("G scrubs, the all-clear", N(.patient, 7.3) { $0.scrubs = true }),
    ("G scrubs at the desk", N(.typing, 1.0, x: 20) { $0.scrubs = true; $0.keys = 9 }),
    ("T1 a note waiting (pocket)", N(.patient, 1.0) { $0.letter = true }),
    ("T1 holding it up", N(.envelope, 0.4) { $0.letter = true }),
    ("T3 disco", N(.disco, 0.3)),
    ("T3 disco, the other way", N(.disco, 2.3)),
    ("E birthday: a party hat", N(.stand, 0.5) { $0.partyHat = true }),
    ("E hat and headphones, in bed", N(.sleep, 1.0, day: .night) { $0.partyHat = true; $0.headphones = true }),
    ("everything at once", N(.stand, 0.5) { $0.partyHat = true; $0.headphones = true; $0.letter = true; $0.onAir = true; $0.scrubs = true }),
]

print("\nv1.24: the new states")
// ---- 1. a sheet of every new state: real pixels (2x), magnified 4x
do {
    let mag = 4, cols = 3
    let cw = Int(realW) * 2 * mag + 24, ch = Int(realH) * 2 * mag + 30
    let rows = (newStates.count + cols - 1) / cols
    let (rep, g) = newSheet(cols * cw + 24, rows * ch + 20)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    for (i, s) in newStates.enumerated() {
        let ox = CGFloat(16 + (i % cols) * cw), oy = CGFloat(rep.pixelsHigh - 12 - (i / cols + 1) * ch + 6)
        label(s.0, ox, oy + realH * 2 * CGFloat(mag) + 5, size: 13)
        g.cgContext.draw(pillPixels(s.1).cgImage!, in: CGRect(x: ox, y: oy, width: realW * 2 * CGFloat(mag), height: realH * 2 * CGFloat(mag)))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, path("-new.png"))
}
// ---- 2. bigger stills, drawn crisp at 8x
do {
    let picks = ["N2 music: a bop and a note", "N3 code blue (light bright)", "N3 revived: thumbs up", "N4 hair fix: smoothing",
                 "A focus guardian: tap tap", "B a video: popcorn in bed", "C running out", "F typing", "F saved",
                 "G scrubs, the all-clear", "T1 holding it up", "T3 disco"]
    let shots = picks.compactMap { p in newStates.first { $0.0 == p } }
    let s: CGFloat = 8, cols = 3, cw = realW * s + 24, ch = realH * s + 34
    let rows = (shots.count + cols - 1) / cols
    let (rep, g) = newSheet(Int(CGFloat(cols) * cw + 24), Int(CGFloat(rows) * ch + 20))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    for (i, c) in shots.enumerated() {
        let ox = 16 + CGFloat(i % cols) * cw, oy = CGFloat(rep.pixelsHigh) - 12 - CGFloat(i / cols + 1) * ch + 6
        label(c.0, ox, oy + realH * s + 5, size: 12)
        drawTopDown(g, origin: CGPoint(x: ox, y: oy), scale: s, height: realH) {
            let box = NSRect(x: 0, y: 0, width: realW, height: realH)
            purple.setFill(); NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
            DoctorArt.draw(c.1, in: box)
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, path("-new-big.png"))
}
// ---- 3. both hosts: every state, old and new, through the real view on a bottom-up and a top-down host
do {
    let old = cells.map { ($0.name, $0.frame) }
    let plain = pillPixels(N(.stand, 0.5))
    var worst = 0.0, worstName = "", blank = 0
    for (i, (name, f)) in (old + newStates).enumerated() {
        let a = pillPixels(f, flipped: false), b = pillPixels(f, flipped: true)
        let d = meanDiff(a, b)
        if d > worst { worst = d; worstName = name }
        if i >= old.count && meanDiff(b, plain) == 0 { blank += 1 }
    }
    check("every state (\(old.count) old + \(newStates.count) new) draws the same picture on a bottom-up and a top-down host", worst < 1,
          worst == 0 ? "(every pixel identical)" : String(format: "(worst mean pixel difference %.4f / 255, %@)", worst, worstName as NSString))
    check("every new state really changes the picture (none is the plain standing doctor)", blank == 0, "(\(blank) unchanged)")
}

// ---- 4. the director in virtual time: priorities, rate limits, the edges it catches itself
final class Sim {
    let w = World(), d = DoctorDirector()
    let t0: Date
    var segs: [(at: Double, name: String)] = []
    var draws: [(at: Double, frame: DoctorFrame)] = []
    init(seed: UInt64 = 7) {
        t0 = w.t
        var s = seed
        let w = self.w
        d.now = { w.t }; d.schedule = { w.schedule($0, $1) }
        d.random = { r in s = s &* 6364136223846793005 &+ 1442695040888963407; return r.lowerBound + (r.upperBound - r.lowerBound) * Double(s >> 11) / Double(1 << 53) }
        d.onSegment = { [unowned self] in self.segs.append((self.now, $0)) }
        d.onChange = { [unowned self] in self.draws.append((self.now, self.d.frame)) }
    }
    var now: Double { w.t.timeIntervalSince(t0) }
    func run(to t: Double) { w.run(to: t0.addingTimeInterval(t)) }
    func at(_ t: Double, _ f: @escaping () -> Void) { w.schedule(t - now, f) }
    func sit(_ f: (inout DoctorDirector.Situation) -> Void) { var s = d.situation; f(&s); d.situation = s }
    /// What she was doing at time t: "activity [purpose]".
    func doing(_ t: Double) -> String { segs.last { $0.at <= t }?.name ?? "" }
    func names(_ a: Double, _ b: Double) -> [String] { segs.filter { $0.at >= a && $0.at < b }.map { $0.name } }
    func count(_ activity: String, _ a: Double, _ b: Double) -> Int { names(a, b).filter { $0.hasPrefix(activity + " ") }.count }
    func start() { d.paused = false; d.startLive() }
}
print("\npriorities, in virtual time (one long scripted run):")
do {
    let s = Sim()
    var watch: [Bool] = []
    var savedAccepted: [Bool] = []
    let script: [(Double, () -> Void)] = [
        (10,  { s.sit { $0.typing = true } }),
        (20,  { s.sit { $0.lowBattery = true } }),
        (30,  { s.sit { $0.browsing = .video } }),
        (40,  { s.sit { $0.browsing = .study } }),
        (50,  { s.sit { $0.onBreak = true } }),
        (60,  { s.sit { $0.onBreak = false; $0.focusing = true; $0.browsing = .video } }),
        (66,  { s.d.trigger(.runToClass) }),
        (90,  { watch.append(s.d.trigger(.watchTap)) }),
        (120, { watch.append(s.d.trigger(.watchTap)) }),
        (180, { watch.append(s.d.trigger(.watchTap)) }),
        (211, { watch.append(s.d.trigger(.watchTap)) }),
        (215, { s.sit { $0.focusing = false; $0.browsing = .none } }),
        (216, { watch.append(s.d.trigger(.watchTap)) }),
        (220, { s.sit { $0.codeBlue = true } }),
        (221, { s.d.trigger(.disco); s.d.trigger(.wave) }),
        (225, { for _ in 0..<5 { savedAccepted.append(s.d.trigger(.saved)) } }),
        (260, { s.sit { $0.codeBlue = false } }),
        (270, { s.sit { $0.typing = false } }),
        (280, { s.sit { $0.lowBattery = false; $0.day = .night } }),
        (290, { s.sit { $0.soundPlaying = true } }),
        (300, { s.sit { $0.soundPlaying = false } }),
        (310, { s.sit { $0.typing = true } }),
        (320, { s.sit { $0.typing = false; $0.day = .afternoon; $0.cameraOn = true } }),
        (330, { s.sit { $0.cameraOn = true } }),
        (340, { s.sit { $0.cameraOn = false } }),
        (345, { s.sit { $0.cameraOn = true } }),
        (360, { s.sit { $0.typing = true }; for _ in 0..<5 { s.d.trigger(.saved) } }),
        (375, { s.sit { $0.typing = false; $0.cameraOn = false; $0.noteWaiting = true } }),
        (500, { s.sit { $0.focusing = true } }),
        (560, { s.sit { $0.focusing = false; $0.noteWaiting = false } }),
    ]
    for (t, f) in script { s.at(t, f) }
    s.start()
    s.run(to: 580)
    for (t, n) in s.segs where t >= 8 { print(String(format: "  %6.1f s  %@", t, n as NSString)) }
    print("")
    check("typing: she types at her desk", s.doing(15) == "typing [typing]", s.doing(15))
    check("typing beats a low battery", s.doing(25) == "typing [typing]", s.doing(25))
    check("a video beats typing: popcorn in bed", s.doing(36) == "popcorn [browseVideo]", s.doing(36))
    check("a study site: she studies along", s.doing(45) == "study [browseStudy]", s.doing(45))
    check("a break beats browsing: coffee", s.doing(56) == "wallSit (coffee) [rest]", s.doing(56))
    check("focus beats a video and typing: she studies", s.doing(64) == "study [focus]", s.doing(64))
    let cls = s.names(66, 66.5).first ?? "", run = s.names(66, 90).map { String($0.split(separator: " ")[0]) }
    check("class soon cuts into focus: bag, run, out, back", cls == "grabBag [event]" && Array(run.prefix(4)) == ["grabBag", "run", "away", "walk"],
          run.prefix(5).joined(separator: " > "))
    check("...and then back to the books", s.doing(85) == "study [focus]", s.doing(85))
    check("focus guardian: a distraction gets the watch tap", s.doing(90.5) == "watchTap [event]" && s.doing(96) == "study [focus]", "\(s.doing(90.5)), then \(s.doing(96))")
    check("focus guardian: at most once every 2 minutes (0 s yes, 30 s no, 90 s no, 121 s yes)", watch.prefix(4) == [true, false, false, true], "\(watch.prefix(4))")
    check("focus guardian: never outside focus", watch.count == 5 && watch[4] == false, "\(watch)")
    check("code blue beats everything: no disco, no wave, no saved while it lasts", s.names(220, 260).allSatisfy { $0.hasPrefix("codeBlue") || $0.hasPrefix("walk") }
          && s.doing(250) == "codeBlue [codeBlue]", s.names(220, 260).joined(separator: ", "))
    check("the same one-shot is never queued twice (5 x saved: 1 accepted)", savedAccepted == [true, false, false, false, false], "\(savedAccepted)")
    check("power back: \"Clear!\" first", s.names(260, 261).first == "revive [event]", s.names(260, 261).first ?? "")
    check("one-shots older than 15 s are dropped after a code blue (no disco, wave or saved)",
          s.count("disco", 260, 280) + s.count("wave", 260, 280) + s.count("saved", 260, 280) == 0, s.names(260, 280).joined(separator: ", "))
    check("then the low battery rest", s.doing(276) == "wallSit (resting) [lowBattery]", s.doing(276))
    check("night: asleep", s.doing(288) == "sleep [night]", s.doing(288))
    check("night with music playing: up, not asleep", !s.doing(296).hasPrefix("sleep") && s.doing(296).hasSuffix("[idle]"), s.doing(296))
    check("music stops: back to bed", s.doing(308) == "sleep [night]", s.doing(308))
    check("typing at night: up at the desk", s.doing(316) == "typing [typing]", s.doing(316))
    let fixFirst = s.names(320, 322).first { !$0.hasPrefix("walk") } ?? ""      // after a step out of the corner, if she was in it
    check("the camera comes on: a hair fix (the director sees the edge itself)", fixFirst == "hairFix [event]", s.names(320, 322).joined(separator: ", "))
    check("the camera staying on: no second hair fix", s.count("hairFix", 321, 345) == 0)
    check("off and on again: another one", s.count("hairFix", 345, 346) == 1)
    check("5 x saved at once: one saved", s.count("saved", 360, 375) == 1, "(\(s.count("saved", 360, 375)))")
    let envelopes = s.segs.filter { $0.name.hasPrefix("envelope") && $0.at >= 375 && $0.at < 500 }.map { $0.at }
    let gaps = zip(envelopes.dropFirst(), envelopes).map { $0 - $1 }
    check("a note waiting: she holds the envelope up now and then (40 s apart or more)", envelopes.count >= 2 && gaps.allSatisfy { $0 >= 40 },
          "(at " + envelopes.map { String(format: "%.0f", $0) }.joined(separator: ", ") + " s)")
    check("...but never during focus", s.count("envelope", 500, 560) == 0)
    let bopBad = s.draws.filter { $0.frame.bop && ![.stand, .walk, .study, .wallSit].contains($0.frame.activity) }.count
    let bopOK = s.draws.filter { $0.at >= 290 && $0.at < 300 && $0.frame.bop }.count
    check("music: she bops while standing, walking, studying or over coffee, never asleep or with a patient", bopBad == 0 && bopOK > 0, "(\(bopOK) bopping frames, \(bopBad) wrong)")
}

// A watch tap a code blue would swallow must not use up her 2 minutes: the next distraction after it still gets one.
do {
    let s = Sim(seed: 9)
    s.sit { $0.focusing = true; $0.codeBlue = true }
    s.start()
    var got: [Bool] = []
    s.at(5) { got.append(s.d.trigger(.watchTap)) }
    s.at(10) { s.sit { $0.codeBlue = false } }
    s.at(20) { got.append(s.d.trigger(.watchTap)) }
    s.run(to: 30)
    check("focus guardian: held back during a code blue, and that does not use up the 2 minutes", got == [false, true]
          && s.names(20, 30).contains("watchTap [event]"), "\(got)")
}

// The REC sits in the top-left corner. The hair fix is the moment it appears, so she must not do it under there,
// even when the camera catches her by the left wall (coffee, popcorn): she steps out of the corner first.
do {
    let s = Sim(seed: 5)
    s.sit { $0.onBreak = true }
    s.start()
    s.at(10) { s.sit { $0.onBreak = false; $0.cameraOn = true; $0.headphones = true } }
    s.run(to: 16)
    var room = DoctorFrame(); room.activity = .away; room.t = 5
    let empty = pillPixels(room)
    var rec = room; rec.onAir = true
    func changed(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> [Bool] {
        (0..<(a.bytesPerRow * a.pixelsHigh / 4)).map { i in (0..<3).contains { abs(Int(a.bitmapData![i * 4 + $0]) - Int(b.bitmapData![i * 4 + $0])) > 24 } }
    }
    let badge = changed(pillPixels(rec), empty)                    // the REC's own pixels
    let fix = s.draws.filter { $0.frame.activity == .hairFix }
    let under = fix.map { d -> Int in var f = d.frame; f.onAir = false; return zip(changed(pillPixels(f), empty), badge).filter { $0 && $1 }.count }.max() ?? 0
    check("the hair fix never happens under the REC corner (camera on by the left wall)", !fix.isEmpty && under == 0,
          "(\(fix.count) frames from x = \(fix.first.map { String(format: "%.1f", $0.frame.x) } ?? "-"), at most \(under) of her pixels under it)")
}

print("\nwhat she wears follows the situation into every scene:")
do {
    let s = Sim(seed: 3)
    s.sit { $0.headphones = true; $0.atHospital = true; $0.birthdayToday = true; $0.cameraOn = true; $0.noteWaiting = true }
    s.start()
    s.at(60) { s.sit { $0.headphones = false; $0.atHospital = false; $0.birthdayToday = false; $0.cameraOn = false; $0.noteWaiting = false } }
    s.run(to: 120)
    let on = s.draws.filter { $0.at < 60 }, off = s.draws.filter { $0.at > 60.01 }
    let kinds = Set(on.map { "\($0.frame.activity)" })
    check("all on: every frame has headphones, scrubs, party hat, REC and the envelope", on.allSatisfy { $0.frame.headphones && $0.frame.scrubs && $0.frame.partyHat && $0.frame.onAir && $0.frame.letter },
          "(\(on.count) frames over \(kinds.sorted().joined(separator: ", ")))")
    check("all off again: none of them", off.allSatisfy { !$0.frame.headphones && !$0.frame.scrubs && !$0.frame.partyHat && !$0.frame.onAir && !$0.frame.letter }, "(\(off.count) frames)")
}

// ---- 5. what each new state costs: redraws a second while it shows (the pill is always on screen)
print("\nredraws per second, per state (nothing runs between them; paused = none):")
func rates(_ s: Sim) -> [String: (Double, Double)] {
    var time: [String: Double] = [:], draws: [String: Int] = [:]
    for (i, seg) in s.segs.enumerated() {
        let end = i + 1 < s.segs.count ? s.segs[i + 1].at : s.now
        time[String(seg.name.split(separator: " ")[0]), default: 0] += end - seg.at
    }
    for d in s.draws { draws["\(d.frame.activity)", default: 0] += 1 }
    return time.reduce(into: [:]) { $0[$1.key] = (Double(draws[$1.key] ?? 0) / max($1.value, 1e-9), $1.value) }
}
func maxPerSecond(_ s: Sim, _ a: Double, _ b: Double) -> Int {
    let ts = s.draws.map { $0.at }.filter { $0 >= a && $0 < b }
    return ts.map { t in ts.filter { $0 >= t && $0 < t + 1 }.count }.max() ?? 0
}
var budget: [(String, Double, Double)] = []
func measure(_ label: String, _ activity: String, seconds: Double, _ setup: (Sim) -> Void) { measure([(label, activity)], seconds: seconds, setup) }
func measure(_ what: [(String, String)], seconds: Double, _ setup: (Sim) -> Void) {
    let s = Sim(seed: 5)
    setup(s)
    s.start()
    s.run(to: seconds)
    let r = rates(s)
    for (label, activity) in what { budget.append((label, r[activity]?.0 ?? 0, r[activity]?.1 ?? 0)) }
}
measure([("music, free time: standing", "stand"), ("music, free time: walking about", "walk"), ("music, free time: studying", "study"),
         ("music, free time: coffee", "wallSit"), ("music, free time: a patient (no bop)", "patient")], seconds: 1800) { s in s.sit { $0.soundPlaying = true } }
measure("headphones, scrubs, hat, REC (studying)", "study", seconds: 60) { s in s.sit { $0.focusing = true; $0.headphones = true; $0.atHospital = true; $0.birthdayToday = true; $0.cameraOn = true } }
measure("code blue", "codeBlue", seconds: 60) { s in s.sit { $0.codeBlue = true } }
measure("power back: revive", "revive", seconds: 20) { s in s.sit { $0.codeBlue = true }; s.at(8) { s.sit { $0.codeBlue = false } } }
measure("camera on: hair fix", "hairFix", seconds: 10) { s in s.at(2) { s.sit { $0.cameraOn = true } } }
measure("focus guardian: watch tap", "watchTap", seconds: 30) { s in s.sit { $0.focusing = true }; s.at(14) { s.d.trigger(.watchTap) } }
measure("a video: popcorn", "popcorn", seconds: 60) { s in s.sit { $0.browsing = .video } }
measure("class: the bag", "grabBag", seconds: 20) { s in s.at(2) { s.d.trigger(.runToClass) } }
measure("class: running", "run", seconds: 20) { s in s.at(2) { s.d.trigger(.runToClass) } }
measure("class: away", "away", seconds: 20) { s in s.at(2) { s.d.trigger(.runToClass) } }
measure("typing, no keys", "typing", seconds: 60) { s in s.sit { $0.typing = true } }
for (label, kps) in [("typing, 8 keys a second", 8.0), ("typing, 40 keys a second", 40.0)] {
    measure(label, "typing", seconds: 60) { s in
        s.sit { $0.typing = true }
        for i in 0..<Int(58 * kps) { s.at(2 + Double(i) / kps) { s.d.keyPulse() } }
    }
}
measure("facepalm", "facepalm", seconds: 20) { s in s.sit { $0.typing = true }; s.at(5) { s.d.trigger(.facepalm) } }
measure("sent", "sent", seconds: 20) { s in s.sit { $0.typing = true }; s.at(5) { s.d.trigger(.sent) } }
measure("saved", "saved", seconds: 20) { s in s.sit { $0.typing = true }; s.at(5) { s.d.trigger(.saved) } }
measure("disco", "disco", seconds: 20) { s in s.at(2) { s.d.trigger(.disco) } }
measure("a note: the envelope", "envelope", seconds: 30) { s in s.sit { $0.noteWaiting = true } }
for (label, r, secs) in budget { print(String(format: "  %-42@ %5.1f /s   (over %.1f s)", label as NSString, r, secs)) }
check("no new state redraws more than 15 times a second", budget.allSatisfy { $0.1 <= 15.01 && $0.2 > 0 })
// (one frame of slack: the first picture is drawn the moment a state starts)
check("the long-lasting ones stay cheap: code blue <= 8/s, popcorn and typing without keys <= 5/s",
      budget.allSatisfy { !(["code blue", "a video: popcorn", "typing, no keys"].contains($0.0)) || $0.1 <= ($0.0 == "code blue" ? 8 : 5) + 1 / $0.2 })
do {
    let s = Sim(seed: 5)
    s.sit { $0.typing = true }
    for i in 0..<(40 * 20) { s.at(5 + Double(i) / 40) { s.d.keyPulse() } }
    s.start()
    s.run(to: 30)
    let peak = maxPerSecond(s, 5, 25)
    let keys = s.draws.filter { $0.frame.activity == .typing }.map { $0.frame.keys }
    check("40 keys a second: never more than 15 redraws in any second", peak <= 15, "(peak \(peak))")
    check("...and the picture keeps up: keys only go up, and the last frame shows all 800", zip(keys, keys.dropFirst()).allSatisfy { $0 <= $1 } && keys.last == 800, "(last \(keys.last ?? -1))")
    // paused: keys still count, nothing draws
    let p = Sim(seed: 5)
    p.sit { $0.typing = true }
    p.start()
    p.run(to: 10)
    p.d.paused = true
    let before = p.draws.count
    for i in 0..<400 { p.at(10 + Double(i) / 40) { p.d.keyPulse() } }
    p.run(to: 30)
    check("paused (display asleep): 400 key presses, no redraws", p.draws.count == before, "(\(p.draws.count - before))")
}

// ---- 6. GIFs: real pixels (2x), magnified 3x, sampled from the director's own frames
final class GIF {
    let dest: CGImageDestination, delay: Double
    init(_ p: String, frames n: Int, fps: Double) {
        dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: p) as CFURL, UTType.gif.identifier as CFString, n, nil)!
        delay = 1 / fps
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    }
    func add(_ r: NSBitmapImageRep) {
        CGImageDestinationAddImage(dest, r.cgImage!, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: delay]] as CFDictionary)
    }
    func finish() { CGImageDestinationFinalize(dest) }
}
func film(_ name: String, seconds: Double, fps: Double = 15, mag: Int = 3, _ setup: (Sim) -> Void) -> Sim {
    let s = Sim(seed: 9)
    setup(s)
    s.start()
    let n = Int(seconds * fps)
    let gif = GIF(path(name), frames: n, fps: fps)
    for i in 0..<n {
        s.run(to: Double(i) / fps)
        gif.add(magnified(pillPixels(s.d.frame), mag))
    }
    gif.finish()
    return s
}
_ = film("-hairfix.gif", seconds: 6) { s in s.at(1) { s.sit { $0.cameraOn = true } } }
_ = film("-codeblue.gif", seconds: 13) { s in s.sit { $0.codeBlue = true }; s.at(6.5) { s.sit { $0.codeBlue = false } } }
_ = film("-typing.gif", seconds: 15) { s in
    s.sit { $0.typing = true }                          // typing alone: the headphones are their own feature (#4)
    for i in 0..<100 { s.at(1.0 + Double(i) * 0.13) { s.d.keyPulse() } }
    s.at(5) { s.d.trigger(.facepalm) }
    s.at(8.5) { s.d.trigger(.sent) }
    s.at(12) { s.d.trigger(.saved) }
}
_ = film("-disco.gif", seconds: 9) { s in s.at(0.3) { s.d.trigger(.disco) } }
print("\nthe tour (--doctor-tour), \(Int(DoctorDirector.tourLength)) s:")
do {
    let s = film("-tour.gif", seconds: DoctorDirector.tourLength, fps: 6, mag: 2) { s in s.d.playTour() }
    for step in DoctorDirector.tour {
        let next = s.segs.first { $0.at >= step.at && !$0.name.hasPrefix("walk") }?.name ?? ""
        print(String(format: "  %5.0f s  %-30@ ->  %@", step.at, step.what as NSString, next as NSString))
    }
    let shown = Set(s.segs.map { String($0.name.split(separator: " ")[0]) })
    let wanted: [DoctorActivity] = [.codeBlue, .revive, .hairFix, .watchTap, .popcorn, .grabBag, .run, .away, .typing, .facepalm, .sent, .saved, .disco, .envelope]
    let missing = wanted.map { "\($0)" }.filter { !shown.contains($0) }
    check("the tour shows every new scene", missing.isEmpty, missing.isEmpty ? "" : "missing: " + missing.joined(separator: ", "))
}

print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED"))
print("wrote \(outPath), -strip.png, -walk.png, -reel.gif, -live.gif, and for v1.24 -new.png, -new-big.png, -hairfix.gif, -codeblue.gif, -typing.gif, -disco.gif, -tour.gif")
if failures > 0 { exit(1) }
