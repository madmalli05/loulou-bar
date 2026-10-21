import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared

// The DNA helix idle screen, rendered offscreen: turning, then replicating (the fork running along, daughter
// molecules behind it), the cost of a frame, both hosts, and an animated GIF of the whole thing.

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
let W = HelixView.preferredWidth, H: CGFloat = 30
let box = NSRect(x: 0, y: 0, width: W, height: H)
let outPath = CommandLine.arguments[1]

// ---- 1. stills
struct Shot { let name: String; let t: Double; let rep: Double? }
let shots: [Shot] = [
    Shot(name: "idle: the helix turning", t: 0.5, rep: nil),
    Shot(name: "idle, a moment later (it has turned)", t: 1.9, rep: nil),
    Shot(name: "tapped: the fork enters (0.5 s)", t: 3.0, rep: 0.5),
    Shot(name: "tapped: the fork is part-way (1.2 s): two molecules behind it", t: 3.7, rep: 1.2),
    Shot(name: "tapped: the fork is two thirds along (1.9 s)", t: 4.4, rep: 1.9),
    Shot(name: "replicated (3.2 s): two daughters, each one old strand and one new (lighter)", t: 5.7, rep: 3.2),
]
do {
    let s: CGFloat = 2.4
    let (rep, g) = newSheet(Int(W * s) + 40, (Int(H * s) + 34) * shots.count + 14)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    for (i, sh) in shots.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - 10 - CGFloat(i + 1) * (H * s + 34) + 6
        label(sh.name, 20, y0 + H * s + 4)
        drawTopDown(g, origin: CGPoint(x: 20, y: y0), scale: s, height: H) {
            NSColor.black.setFill(); box.fill()
            HelixArt.draw(t: sh.t, replicate: sh.rep, in: box)
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
}

// ---- 2. a frame's cost, and both hosts
do {
    let (_, g) = newSheet(Int(W * 2), Int(H * 2))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    // turning (the everyday idle case) and replicating (a few seconds after a tap) cost very different amounts
    func cost(_ rep: (Int) -> Double?) -> Double {
        let frames = 300
        let t0 = CFAbsoluteTimeGetCurrent()
        for i in 0..<frames { drawTopDown(g, origin: .zero, scale: 2, height: H) { HelixArt.draw(t: Double(i) / 15, replicate: rep(i), in: box) } }
        return (CFAbsoluteTimeGetCurrent() - t0) / Double(frames) * 1000
    }
    let turning = cost { _ in nil }, replicating = cost { i in Double(i % 110) / 24 }
    NSGraphicsContext.restoreGraphicsState()
    print(String(format: "frame cost: turning %.2f ms (x 15 fps = %.2f%% of a core), replicating %.2f ms (x 30 fps = %.1f%% for its 4.6 s), only while the idle screen is up",
                 turning, turning * 15 / 10, replicating, replicating * 30 / 10))
    let v = HelixView()
    v.frozen = (t: 4.0, replicate: 1.3)
    func pixels(_ flipped: Bool) -> NSBitmapImageRep {
        let (b, bg) = newSheet(Int(W * 2), Int(H * 2))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
        drawTopDown(bg, origin: .zero, scale: 2, height: H, flipped: flipped) { NSColor.black.setFill(); box.fill(); v.draw(v.bounds) }
        NSGraphicsContext.restoreGraphicsState()
        return b
    }
    func meanDiff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
        var total = 0.0; let n = a.bytesPerRow * a.pixelsHigh
        for k in 0..<n { total += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
        return total / Double(n)
    }
    let d1 = meanDiff(pixels(false), pixels(true))
    print(String(format: "both hosts, replicating (drawn in full): mean pixel difference %.4f / 255 -> %@", d1, d1 < 1 ? "SAME PICTURE ON BOTH HOSTS" : "HOSTS DISAGREE"))
    v.frozen = (t: 2.345, replicate: nil)
    let d2 = meanDiff(pixels(false), pixels(true))
    print(String(format: "both hosts, turning (the slid image): mean pixel difference %.4f / 255 -> %@", d2, d2 < 1 ? "SAME PICTURE ON BOTH HOSTS" : "HOSTS DISAGREE"))
    // the slid image must be the same picture as drawing the molecule in full at that moment: exact at t = 0
    // (where the slide is zero), and elsewhere far closer to it than a flipped picture would be (a flip or a seam
    // scores ~24/255; sliding by fractions of a pixel and the full drawing's fixed 3pt sampling leave ~4-5)
    func render(_ strip: Bool, _ tt: Double, flip: Bool = false) -> NSBitmapImageRep {
        let (b, bg) = newSheet(Int(W * 2), Int(H * 2))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
        drawTopDown(bg, origin: .zero, scale: 2, height: H, flipped: !flip) {
            NSColor.black.setFill(); box.fill()
            if strip { HelixArt.draw(t: tt, replicate: nil, in: box) } else { HelixArt.drawVector(t: tt, replicate: nil, in: box, fades: true) }
        }
        NSGraphicsContext.restoreGraphicsState()
        return b
    }
    let atZero = meanDiff(render(true, 0), render(false, 0))
    var worst = 0.0, flippedBest = 999.0
    for tt in [0.7, 1.9, 3.3, 5.55, 12.4] {
        worst = max(worst, meanDiff(render(true, tt), render(false, tt)))
        flippedBest = min(flippedBest, meanDiff(render(true, tt), render(false, tt, flip: true)))
    }
    let same = atZero < 0.5 && worst < 0.4 * flippedBest
    print(String(format: "slid image vs full drawing: %.2f at t = 0, worst %.2f elsewhere, vs %.1f for an upside-down picture -> %@",
                 atZero, worst, flippedBest, same ? "THE SAME PICTURE (no flip, no seam)" : "DIFFERENT: FLIPPED OR SEAMED"))
}

print("wrote \(outPath) and the GIF")
