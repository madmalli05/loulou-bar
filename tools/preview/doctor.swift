import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared

// The doctor in his pill, rendered offscreen: every activity big, then the pill at real size inside a mock
// Control Strip, then an animated tour. The pill is ~66x27pt (measured off a photo of the real bar).

func newSheet(_ w: Int, _ h: Int) -> (NSBitmapImageRep, NSGraphicsContext) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return (r, NSGraphicsContext(bitmapImageRep: r)!)
}
func label(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 13) {
    (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: NSColor(white: 0.85, alpha: 1)])
}
func drawTopDown(_ g: NSGraphicsContext, origin: CGPoint, scale s: CGFloat, height h: CGFloat, _ body: () -> Void) {
    let cg = g.cgContext
    cg.saveGState()
    cg.translateBy(x: origin.x, y: origin.y + h * s); cg.scaleBy(x: s, y: -s)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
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
print("wrote \(outPath), -strip.png, -walk.png and -reel.gif")
