import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// The DNA helix idle screen, rendered offscreen: turning, then replicating (the fork running along, daughter
// molecules behind it), the 60 fps clock (only while it is up), the pre-drawn strips at 2x even through a 1x
// context, the cost of a frame (in a 2x bitmap and the bar's way, through a layer-backed window), both hosts, and
// an animated GIF of the whole thing.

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

let W = HelixView.preferredWidth, H: CGFloat = 30
let box = NSRect(x: 0, y: 0, width: W, height: H)
let outPath = CommandLine.arguments[1]

// ---- 0. wired like the app builds it
print("the view:")
check("HelixView() is wired for Touch Bar taps", tapViewWiringProblem(HelixView()) == nil, tapViewWiringProblem(HelixView()) ?? "")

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

// ---- 2. the clock: 60 fps while the idle screen is up, nothing at all otherwise
print("\nthe clock:")
do {
    let v = HelixView()
    check("paused (the idle screen is not up): no timer", v.frameInterval == nil)
    v.paused = false
    check("on screen: a 60 fps timer", v.frameInterval.map { abs($0 - 1.0 / 60) < 1e-9 } ?? false,
          v.frameInterval.map { String(format: "(every %.2f ms)", $0 * 1000) } ?? "(none)")
    let before = v.timerFires
    RunLoop.main.run(until: Date().addingTimeInterval(1.0))
    let fired = v.timerFires - before
    check("a real second on the main run loop: ~60 frames", (50...61).contains(fired), "(\(fired) frames)")
    v.paused = true
    let after = v.timerFires
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    check("paused again: the timer is gone and stays quiet", v.frameInterval == nil && v.timerFires == after, "(\(v.timerFires - after) frames after pausing)")
}

// ---- 3. full resolution: the strips are 2x even when the context reports 1x
print("\nthe pre-drawn strips:")
do {
    // a width nothing has drawn at yet, so the strips are built HERE, through a context whose transform is 1x
    let bw: CGFloat = 400, b = NSRect(x: 0, y: 0, width: bw, height: H)
    let (one, g1) = newSheet(Int(bw), Int(H))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g1
    drawTopDown(g1, origin: .zero, scale: 1, height: H) { HelixArt.draw(t: 0.8, replicate: nil, in: b) }
    drawTopDown(g1, origin: .zero, scale: 1, height: H) { HelixArt.draw(t: 2.0, replicate: 1.0, in: b) }
    NSGraphicsContext.restoreGraphicsState()
    _ = one
    let built = HelixArt.cachedStrips.filter { abs($0.pointWidth - (bw + HelixArt.period)) < 0.5 }
    let ok = built.count == 2 && built.allSatisfy { CGFloat($0.image.width) >= 2 * $0.pointWidth && CGFloat($0.image.height) >= 2 * H }
    check("built through a 1x context: both strips (parent, daughters) are at least 2x", ok,
          "(" + built.map { String(format: "%.0f pt -> %d x %d px = %.1fx", $0.pointWidth, $0.image.width, $0.image.height, CGFloat($0.image.width) / $0.pointWidth) }.joined(separator: ", ") + ")")
    check("the scale rule: max(2, the window's, the context's)",
          HelixArt.cacheScale(context: 1, backing: nil) == 2 && HelixArt.cacheScale(context: 1, backing: 1) == 2 &&
          HelixArt.cacheScale(context: 1, backing: 3) == 3 && HelixArt.cacheScale(context: 2.4, backing: 2) == 2.4)
}

// ---- 4. a frame's cost, and both hosts
print("\ncost (60 fps, only while the idle screen is up):")
var costLine = ""
do {
    let (_, g) = newSheet(Int(W * 2), Int(H * 2))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    // turning (the everyday idle case) and replicating (a few seconds after a tap) cost very different amounts
    func cost(_ rep: (Int) -> Double?) -> Double {
        let frames = 300
        let t0 = CFAbsoluteTimeGetCurrent()
        for i in 0..<frames { drawTopDown(g, origin: .zero, scale: 2, height: H) { HelixArt.draw(t: Double(i) / 60, replicate: rep(i), in: box) } }
        return (CFAbsoluteTimeGetCurrent() - t0) / Double(frames) * 1000
    }
    // each strip is drawn once: the parent on the helix's first frame, the daughters' on the next (a quiet turning
    // frame, where one slow frame cannot be seen), so the first frame after a tap that shows them only blits it
    var aheadOK = false
    let (firstFrame, aheadFrame, firstTap): (Double, Double, Double) = {
        let (_, fg) = newSheet(Int(W * 2), Int(H * 2) + 2)          // a new height, so the strips are drawn afresh
        let b1 = NSRect(x: 0, y: 0, width: W, height: H + 1)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
        func timed(_ rep: Double?) -> Double {
            let t0 = CFAbsoluteTimeGetCurrent()
            drawTopDown(fg, origin: .zero, scale: 2, height: H + 1) { HelixArt.draw(t: 1, replicate: rep, in: b1) }
            return (CFAbsoluteTimeGetCurrent() - t0) * 1000
        }
        let a = timed(nil), b = timed(nil)
        aheadOK = HelixArt.cachedStrips.filter { abs($0.pointWidth - (W + HelixArt.period)) < 0.5 && $0.image.height == Int((H + 1) * 2) }.count == 2
        let c = timed(1.0)
        NSGraphicsContext.restoreGraphicsState()
        return (a, b, c)
    }()
    let turning = cost { _ in nil }, replicating = cost { i in Double(i % 276) / 60 }
    let fullDrawing: Double = {
        let frames = 60, t0 = CFAbsoluteTimeGetCurrent()
        for i in 0..<frames { drawTopDown(g, origin: .zero, scale: 2, height: H) { HelixArt.drawVector(t: Double(i) / 60, replicate: Double(i) / 25, in: box, fades: true) } }
        return (CFAbsoluteTimeGetCurrent() - t0) / Double(frames) * 1000
    }()
    NSGraphicsContext.restoreGraphicsState()
    print(String(format: "  2x bitmap: turning %.2f ms (%.1f%% of a core at 60 fps), replicating %.2f ms (%.1f%% for its 4.6 s); the whole molecule drawn in full would be %.2f ms",
                 turning, core60(turning), replicating, core60(replicating), fullDrawing))
    print(String(format: "  once: the helix's first frame (draws the parent strip) %.2f ms, the next (draws the daughters' strip ahead) %.2f ms, the first frame after a tap that shows the daughters %.2f ms",
                 firstFrame, aheadFrame, firstTap))
    check("the daughters' strip is drawn ahead, while the helix only turns, so a tap never waits for it", aheadOK && firstTap < 5,
          String(format: "(the first daughters frame %.2f ms)", firstTap))
    let v = HelixView()
    let lt = layerBackedCost(v, width: W) { i in v.frozen = (t: Double(i) / 60, replicate: nil) }
    let lr = layerBackedCost(v, width: W) { i in v.frozen = (t: 3 + Double(i) / 60, replicate: Double(i % 276) / 60) }
    print(String(format: "  layer-backed window (%.0fx): turning median %.2f ms, worst %.2f (%.1f%% of a core at 60 fps); replicating median %.2f ms, worst %.2f (%.1f%%)",
                 lt.backing, lt.median, lt.worst, core60(lt.median), lr.median, lr.worst, core60(lr.median)))
    costLine = String(format: "turning %.2f ms (2x bitmap) / %.2f ms (layer-backed) = %.1f%% of a core at 60 fps; replicating %.2f / %.2f ms = %.1f%% for 4.6 s",
                      turning, lt.median, core60(max(turning, lt.median)), replicating, lr.median, core60(max(replicating, lr.median)))
    check("a frame costs well under 5 ms, turning and replicating, both ways", max(turning, replicating, lt.median, lr.median) < 5,
          String(format: "(worst of the four %.2f ms)", max(turning, replicating, lt.median, lr.median)))
}
print("\nboth hosts, and the pre-drawn strips against the full drawing:")
do {
    let v = HelixView()
    v.frozen = (t: 4.0, replicate: 1.3)
    func pixels(_ flipped: Bool) -> NSBitmapImageRep {
        let (b, bg) = newSheet(Int(W * 2), Int(H * 2))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
        drawTopDown(bg, origin: .zero, scale: 2, height: H, flipped: flipped) { NSColor.black.setFill(); box.fill(); v.draw(v.bounds) }
        NSGraphicsContext.restoreGraphicsState()
        return b
    }
    let d1 = meanDiff(pixels(false), pixels(true))
    check("both hosts, replicating: the same picture", d1 < 1, String(format: "(mean pixel difference %.4f / 255)", d1))
    v.frozen = (t: 2.345, replicate: nil)
    let d2 = meanDiff(pixels(false), pixels(true))
    check("both hosts, turning (the slid image): the same picture", d2 < 1, String(format: "(mean pixel difference %.4f / 255)", d2))
    // the slid image must be the same picture as drawing the molecule in full at that moment: exact at t = 0
    // (where the slide is zero), and elsewhere far closer to it than a flipped picture would be (a flip or a seam
    // scores ~18-24/255; sliding by fractions of a pixel and the full drawing's fixed 3pt sampling leave ~4-5)
    func render(_ strip: Bool, _ tt: Double, _ rep: Double? = nil, flip: Bool = false) -> NSBitmapImageRep {
        let (b, bg) = newSheet(Int(W * 2), Int(H * 2))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
        drawTopDown(bg, origin: .zero, scale: 2, height: H, flipped: !flip) {
            NSColor.black.setFill(); box.fill()
            if strip { HelixArt.draw(t: tt, replicate: rep, in: box) } else { HelixArt.drawVector(t: tt, replicate: rep, in: box, fades: true) }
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
    check("turning: the slid image is the same picture as the full drawing (no flip, no seam)", atZero < 0.5 && worst < 0.4 * flippedBest,
          String(format: "(%.2f at t = 0, worst %.2f elsewhere, vs %.1f for an upside-down picture)", atZero, worst, flippedBest))
    // replicating: the parent strip ahead of the fork, the daughters' strip behind it and the full drawing in between
    // must add up to the same picture as drawing it all in full, at every stage (fork entering, mid-way, leaving, held)
    var rWorst = 0.0, rFlipped = 999.0, rAtZero = 0.0
    for (tt, rp) in [(0.0, 0.6), (0.0, 1.4), (3.1, 0.35), (3.7, 1.2), (4.4, 1.9), (5.2, 2.6), (5.7, 3.2), (9.05, 4.4)] {
        let d = meanDiff(render(true, tt, rp), render(false, tt, rp))
        if tt == 0 { rAtZero = max(rAtZero, d) } else { rWorst = max(rWorst, d) }
        rFlipped = min(rFlipped, meanDiff(render(true, tt, rp), render(false, tt, rp, flip: true)))
    }
    check("replicating: slid strips + the fork drawn in full = the full drawing (no flip, no seam)", rAtZero < 0.5 && rWorst < 0.4 * rFlipped,
          String(format: "(%.2f at t = 0, worst %.2f elsewhere, vs %.1f for an upside-down picture)", rAtZero, rWorst, rFlipped))
}

// ---- 5. a GIF: 2 s turning, the tap, the replication and its hold (sampled at 30 fps: a GIF cannot show 60)
let gifPath = outPath.replacingOccurrences(of: ".png", with: "-replicate.gif")
do {
    var frames: [CGImage] = []
    for k in 0..<Int((2 + HelixArt.replicateLength) * 30) {
        let t = Double(k) / 30, rep: Double? = t < 2 ? nil : t - 2
        let (b, bg) = newSheet(Int(W * 2), Int(H * 2))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
        drawTopDown(bg, origin: .zero, scale: 2, height: H) { NSColor.black.setFill(); box.fill(); HelixArt.draw(t: t, replicate: rep, in: box) }
        NSGraphicsContext.restoreGraphicsState()
        frames.append(b.cgImage!)
    }
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: gifPath) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / 30]] as CFDictionary) }
    check("GIF written", CGImageDestinationFinalize(dest), "(\(frames.count) frames)")
}

print("\nframe cost: " + costLine)
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote \(outPath) and \(gifPath)")
if failures > 0 { exit(1) }
