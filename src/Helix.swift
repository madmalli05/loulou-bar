import Cocoa

// ===========================================================================
// The DNA helix: the idle screen.
//
// Leave the bar open and untouched for a while and it settles into a slowly
// turning double helix drifting across the strip (and it is an OLED, so a moving
// dark scene is kinder than a static UI). Tap it and it REPLICATES: a fork runs
// along the molecule, unzipping it, and behind the fork it is two molecules, each
// made of one old strand and one new one (semi-conservative replication, the way
// it is in the textbook). Then the bar wakes back to wherever she was.
//
//   HelixArt   pure drawing: a time in, pixels out
//   HelixView  the NSButton that owns the clock and takes the tap
//
// Everything is TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

enum HelixArt {

    static let strandA = NSColor(srgbRed: 0.60, green: 0.50, blue: 1.00, alpha: 1)      // lavender-blue
    static let strandB = NSColor(srgbRed: 1.00, green: 0.46, blue: 0.72, alpha: 1)      // pink
    /// The four bases: A, T, G, C
    static let bases: [NSColor] = [NSColor(srgbRed: 0.30, green: 0.86, blue: 0.78, alpha: 1),
                                   NSColor(srgbRed: 1.00, green: 0.55, blue: 0.40, alpha: 1),
                                   NSColor(srgbRed: 1.00, green: 0.78, blue: 0.28, alpha: 1),
                                   NSColor(srgbRed: 0.55, green: 0.70, blue: 1.00, alpha: 1)]

    static let wavelength: CGFloat = 60
    static let turnsPerSecond: CGFloat = 0.30          // how fast it rotates (it drifts right at wavelength x this)
    static let bigAmp: CGFloat = 10.2
    static let smallAmp: CGFloat = 4.4
    static let topY: CGFloat = 8.0, bottomY: CGFloat = 22.0

    /// How long the unzipping takes, and how long the two daughter molecules are held before the bar wakes.
    static let forkSeconds: Double = 2.8
    static let holdSeconds: Double = 1.8
    static var replicateLength: Double { forkSeconds + holdSeconds }

    private static func smooth(_ x: CGFloat) -> CGFloat { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }
    private static func mix(_ a: NSColor, _ b: NSColor, _ t: CGFloat) -> NSColor { a.blended(withFraction: t, of: b) ?? a }

    /// Which pair sits at rung n: A-T, T-A, G-C or C-G. The sequence repeats every 16 rungs (two turns), so the
    /// picture repeats every `period` points and a pre-drawn strip can simply slide.
    private static let sequence = [0, 2, 1, 3, 2, 0, 3, 1, 1, 2, 0, 3, 3, 0, 2, 1]
    private static func pair(_ n: Int) -> (Int, Int) {
        return [(0, 1), (1, 0), (2, 3), (3, 2)][sequence[((n % 16) + 16) % 16]]
    }
    static let period: CGFloat = 2 * wavelength

    /// t = seconds the helix has been on screen; replicate = seconds since the tap (nil = just turning).
    /// `backingScale`: the window's backingScaleFactor, when the view has a window.
    ///
    /// A helix turning about its axis looks exactly like the same helix sliding along it. So while it only turns,
    /// the molecule is drawn ONCE into an image and that image slides (a single blit a frame). A replication is the
    /// same on each side of the fork: ahead of it the parent molecule slides, and from 30 pt behind it the two
    /// finished daughters do (a second pre-drawn strip), so only the 30 pt where it is coming apart, and the fork's
    /// knot, are drawn in full. (Drawing the whole molecule every frame cost 3.6 ms turning, ~10 ms replicating.)
    static func draw(t: Double, replicate: Double?, in box: NSRect, backingScale: CGFloat? = nil) {
        if drawCached(t: t, replicate: replicate, in: box, backingScale: backingScale) { return }
        drawVector(t: t, replicate: replicate, in: box, fades: true)
    }

    /// The pre-drawn strips: the parent molecule (turning) and the two daughters (behind the fork).
    private enum Strip: Int { case parent = 0, daughters = 1 }
    private static var strips: [Strip: (width: CGFloat, height: CGFloat, scale: CGFloat, image: CGImage)] = [:]

    /// For previews: the strips cached so far, as (width in points, the image).
    static var cachedStrips: [(pointWidth: CGFloat, image: CGImage)] {
        strips.sorted { $0.key.rawValue < $1.key.rawValue }.map { ($0.value.width + period, $0.value.image) }
    }

    /// Pixels per point for a cached strip: a FIXED MINIMUM of 2 (the Touch Bar is a 2x display, and on the real
    /// bar the drawing context can report a 1x transform: v1.41.1's Two Cities came out pixelated that way), more
    /// when the window or the context really is denser.
    static func cacheScale(context: CGFloat, backing: CGFloat?) -> CGFloat {
        max(2, backing ?? 0, context)
    }

    /// The fork's x at `replicate` seconds after the tap (nil = no fork yet): it runs in from 30 pt left of the box
    /// to 30 pt past its right end.
    private static func forkX(_ replicate: Double?, in box: NSRect) -> CGFloat? {
        guard let r = replicate else { return nil }
        let p = CGFloat(min(1, r / forkSeconds))
        return box.minX - 30 + (box.width + 60) * (p * p * (3 - 2 * p))
    }
    /// A fork this far right leaves the whole stretch drawn as the two finished daughters.
    private static let allSplit = CGFloat.infinity
    /// How far behind the fork the molecule is still coming apart (split() reaches 1 there).
    private static let unzipping: CGFloat = 30

    private static func drawCached(t: Double, replicate: Double?, in box: NSRect, backingScale: CGFloat?) -> Bool {
        guard let g = NSGraphicsContext.current?.cgContext else { return false }
        let m = g.userSpaceToDeviceSpaceTransform
        let scale = cacheScale(context: hypot(m.a, m.b), backing: backingScale)
        guard scale <= 4 else { return false }         // a magnified preview: draw it exactly rather than stretch a strip
        let fork = forkX(replicate, in: box)
        let W = box.width, H = box.height
        // which stretches show which strip; the boundaries sit on whole device pixels, so no pixel is shared
        // between a strip and the full drawing (a shared, half-covered pixel would leave a faint seam)
        func snap(_ x: CGFloat) -> CGFloat {
            let d = g.convertToDeviceSpace(CGPoint(x: x, y: box.midY))
            return g.convertToUserSpace(CGPoint(x: d.x.rounded(), y: d.y)).x
        }
        let front = fork.map { min(box.maxX, max(box.minX, snap($0))) } ?? box.minX            // the parent from here
        let back = fork.map { min(box.maxX, max(box.minX, snap($0 - unzipping))) } ?? box.minX  // the daughters up to here
        func ready(_ kind: Strip) -> Bool {
            guard let s = strips[kind] else { return false }
            return s.width == W && s.height == H && abs(s.scale - scale) < 0.01
        }
        let stretches = [(Strip.parent, front, box.maxX), (Strip.daughters, box.minX, back)].filter { $0.2 > $0.1 }
        var built = false
        for (kind, _, _) in stretches where !ready(kind) {      // every strip this frame needs, before anything is drawn
            guard let img = renderStrip(kind, width: W, height: H, scale: scale) else { return false }
            strips[kind] = (W, H, scale, img)
            built = true
        }
        // the daughters' strip is drawn ahead, on a quiet frame of the turning helix (one that drew no other strip:
        // the drift there is a third of a point a frame, so a slow frame cannot be seen), so the replication never
        // waits for it once she has tapped
        if fork == nil, !built, !ready(.daughters), let img = renderStrip(.daughters, width: W, height: H, scale: scale) {
            strips[.daughters] = (W, H, scale, img)
        }
        for (kind, from, to) in stretches {
            let shift = (CGFloat(t) * wavelength * turnsPerSecond).truncatingRemainder(dividingBy: period)
            let rect = CGRect(x: box.minX - period + shift, y: box.minY, width: W + period, height: H)
            g.saveGState()
            g.clip(to: CGRect(x: from, y: box.minY, width: to - from, height: H))
            g.interpolationQuality = .high
            // an image drawn into a top-down space would come out upside down: flip about the rect
            g.translateBy(x: 0, y: rect.minY + rect.maxY); g.scaleBy(x: 1, y: -1)
            g.draw(strips[kind]!.image, in: rect)
            g.restoreGState()
        }
        if let f = fork {
            if front > back {                           // the stretch that is coming apart, drawn in full
                g.saveGState()
                g.clip(to: CGRect(x: back, y: box.minY, width: front - back, height: H))
                drawMolecule(t: t, fork: f, in: NSRect(x: back - 8, y: box.minY, width: front - back + 16, height: H))
                g.restoreGState()
            }
            g.saveGState(); g.clip(to: box)
            drawKnot(at: f, in: box)
            g.restoreGState()
        }
        drawFades(g, box)
        return true
    }

    /// The molecule at t = 0 (the parent, or the two finished daughters), from x = -period to the right edge, at
    /// `scale` pixels per point.
    private static func renderStrip(_ kind: Strip, width W: CGFloat, height H: CGFloat, scale: CGFloat) -> CGImage? {
        let pw = Int(((W + period) * scale).rounded(.up)), ph = Int((H * scale).rounded(.up))
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: 0, y: H); ctx.scaleBy(x: 1, y: -1)        // top-down, like the bar
        ctx.translateBy(x: period, y: 0)                             // the strip starts at x = -period
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        drawMolecule(t: 0, fork: kind == .parent ? nil : allSplit, in: NSRect(x: -period, y: 0, width: W + period, height: H))
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    /// Soft ends: the bar is black, so a black-to-clear ramp at each end fades the molecule in and out.
    private static func drawFades(_ g: CGContext, _ box: NSRect) {
        let ramp = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [NSColor.black.cgColor, NSColor.black.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
        g.drawLinearGradient(ramp, start: CGPoint(x: box.minX, y: 0), end: CGPoint(x: box.minX + 40, y: 0), options: [])
        g.drawLinearGradient(ramp, start: CGPoint(x: box.maxX, y: 0), end: CGPoint(x: box.maxX - 40, y: 0), options: [])
    }

    /// The full drawing of a moment, for any stretch of the molecule (box may start left of 0).
    static func drawVector(t: Double, replicate: Double?, in box: NSRect, fades: Bool) {          // internal: the preview compares it with the slid strips
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let fork = forkX(replicate, in: box)
        drawMolecule(t: t, fork: fork, in: box)
        if let f = fork { drawKnot(at: f, in: box) }
        if fades { drawFades(g, box) }
    }

    /// The molecule with the fork at x = `fork` (nil = none yet; allSplit = all of it replicated). Strand segments
    /// are batched into a few dozen paths (by strand, depth band and, for the new strands, how far they have formed)
    /// and rungs into one path per base colour.
    private static func drawMolecule(t: Double, fork: CGFloat?, in box: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        defer { g.restoreGState() }
        let mid = box.height / 2
        let k = 2 * CGFloat.pi / wavelength
        let omega = 2 * CGFloat.pi * turnsPerSecond
        let tt = CGFloat(t)

        // how far the molecule has come apart at x
        func split(_ x: CGFloat) -> CGFloat {
            guard let f = fork else { return 0 }
            return smooth((f - x) / unzipping)
        }
        func lerp(_ a: CGFloat, _ b: CGFloat, _ s: CGFloat) -> CGFloat { a + (b - a) * s }
        func amp(_ x: CGFloat) -> CGFloat { lerp(bigAmp, smallAmp, split(x)) }

        // the four strands: the two old ones, and the two new ones that form behind the fork. Each new strand starts
        // as a copy of the opposite old strand and drifts to join its old partner (one old + one new per daughter).
        let centres: [(CGFloat) -> CGFloat] = [
            { x in lerp(mid, topY, split(x)) }, { x in lerp(mid, bottomY, split(x)) },
            { x in lerp(mid, topY, split(x)) }, { x in lerp(mid, bottomY, split(x)) }]
        let phases: [CGFloat] = [0, .pi, .pi, 0]
        let fronts: [CGFloat] = [1, -1, -1, 1]
        let colours: [NSColor] = [strandA, strandB, mix(strandB, .white, 0.45), mix(strandA, .white, 0.45)]
        func yOf(_ i: Int, _ x: CGFloat) -> CGFloat { centres[i](x) + amp(x) * sin(k * x - omega * tt + phases[i]) }

        // build the batched strand paths
        let inPlay = fork == nil ? [0, 1] : [0, 1, 2, 3]
        var paths: [Int: CGMutablePath] = [:]            // key = strand*100 + depthBand*10 + formedBand
        let step: CGFloat = 3
        for i in inPlay {
            var x: CGFloat = box.minX - 4
            var y = yOf(i, x)
            while x < box.maxX + 4 {
                let x1 = x + step, y1 = yOf(i, x1), xm = x + step / 2
                let d = fronts[i] * cos(k * xm - omega * tt)               // +1 in front ... -1 behind
                let band = d < -0.5 ? 0 : (d < 0 ? 1 : (d < 0.5 ? 2 : 3))
                var formed = 3
                if i >= 2 {
                    let w = split(xm)
                    if w < 0.05 { x = x1; y = y1; continue }
                    formed = w < 0.4 ? 1 : (w < 0.75 ? 2 : 3)
                }
                let key = i * 100 + band * 10 + formed
                let path = paths[key] ?? CGMutablePath()
                path.move(to: CGPoint(x: x, y: y)); path.addLine(to: CGPoint(x: x1, y: y1))
                paths[key] = path
                x = x1; y = y1
            }
        }
        g.setLineCap(.round)
        func strokeStrands(front: Bool) {
            for (key, path) in paths {
                let band = (key / 10) % 10, formed = key % 10, i = key / 100
                guard (band >= 2) == front else { continue }
                let near = (CGFloat(band) + 0.5) / 4
                let a = CGFloat(formed) / 3
                let c = colours[i]
                g.addPath(path); g.setLineWidth(3.4 + 1.6 * near)
                g.setStrokeColor(c.withAlphaComponent((0.12 + 0.12 * near) * a).cgColor); g.strokePath()
                g.addPath(path); g.setLineWidth(1.5 + 1.5 * near)
                g.setStrokeColor(c.withAlphaComponent((0.42 + 0.58 * near) * a).cgColor); g.strokePath()
            }
        }

        // rungs, batched by base colour: fixed in the helix so they turn with it
        func strokeRungs() {
            let lines = (0..<4).map { _ in CGMutablePath() }, dots = (0..<4).map { _ in CGMutablePath() }
            func rung(_ x: CGFloat, _ ya: CGFloat, _ yb: CGFloat, _ left: Int, _ right: Int) {
                let ym = (ya + yb) / 2
                lines[left].move(to: CGPoint(x: x, y: ya)); lines[left].addLine(to: CGPoint(x: x, y: ym))
                lines[right].move(to: CGPoint(x: x, y: ym)); lines[right].addLine(to: CGPoint(x: x, y: yb))
                dots[left].addEllipse(in: CGRect(x: x - 1.1, y: ya - 1.1, width: 2.2, height: 2.2))
                dots[right].addEllipse(in: CGRect(x: x - 1.1, y: yb - 1.1, width: 2.2, height: 2.2))
            }
            let stepPhi = 2 * CGFloat.pi / 8
            let n0 = Int(((k * (box.minX - 8) - omega * tt) / stepPhi).rounded(.down)), n1 = Int(((k * (box.maxX + 8) - omega * tt) / stepPhi).rounded(.up))
            if n0 <= n1 {
                for n in n0...n1 {
                    let x = (CGFloat(n) * stepPhi + omega * tt) / k
                    let (b1, b2) = pair(n)
                    let y1 = yOf(0, x), y2 = yOf(1, x)
                    if split(x) < 0.02 {
                        rung(x, y1, y2, b1, b2)
                    } else {
                        rung(x, y1, yOf(2, x), b1, b2)          // top daughter: old strand 1 + new copy of strand 2
                        rung(x, y2, yOf(3, x), b2, b1)          // bottom daughter: old strand 2 + new copy of strand 1
                    }
                }
            }
            g.setLineWidth(1.3)
            for b in 0..<4 {
                g.addPath(lines[b]); g.setStrokeColor(bases[b].withAlphaComponent(0.85).cgColor); g.strokePath()
                g.addPath(dots[b]); g.setFillColor(bases[b].cgColor); g.fillPath()
            }
        }

        strokeStrands(front: false)
        strokeRungs()
        strokeStrands(front: true)
    }

    /// The replication fork: a small bright knot where the molecule is being opened.
    private static func drawKnot(at f: CGFloat, in box: NSRect) {
        guard f > box.minX - 10, f < box.maxX + 10, let g = NSGraphicsContext.current?.cgContext else { return }
        let mid = box.height / 2
        g.saveGState()
        for (r, a) in [(9.0, 0.10), (5.5, 0.18), (3.0, 0.9)] as [(CGFloat, CGFloat)] {
            g.setFillColor(NSColor.white.withAlphaComponent(a).cgColor)
            g.fillEllipse(in: CGRect(x: f - r, y: mid - r, width: 2 * r, height: 2 * r))
        }
        g.restoreGState()
    }
}

// ===========================================================================
// HelixView
// ===========================================================================

final class HelixView: NSButton {

    /// The same room as the greeting strip.
    static let preferredWidth: CGFloat = 572

    /// Called when the bar should wake: after the replication has played, or on a second tap.
    var onWake: (() -> Void)?

    /// Runs only while the idle screen is up. Resuming starts a fresh turn of the helix.
    var paused = true {
        didSet {
            guard paused != oldValue else { return }
            if !paused { startedAt = CACurrentMediaTime(); replicatingSince = nil; woke = false }
            restartTimer()
        }
    }

    /// For previews: draw this moment instead of the clock's.
    var frozen: (t: Double, replicate: Double?)?

    private var timer: Timer?
    private var startedAt: CFTimeInterval = 0
    private var replicatingSince: CFTimeInterval?
    private var lastPress: CFTimeInterval = -10
    private var woke = false

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: 30) }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: HelixView.preferredWidth, height: 30))
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
    }

    deinit { timer?.invalidate() }

    // the first tap starts the replication; a tap during it wakes the bar at once
    override func mouseDown(with event: NSEvent) { lastPress = CACurrentMediaTime(); handleTap() }
    @objc private func tapped() { if CACurrentMediaTime() - lastPress < 0.5 { return }; handleTap() }

    private func handleTap() {
        if replicatingSince == nil { replicatingSince = CACurrentMediaTime(); restartTimer() } else { wake() }
    }

    /// 60 fps throughout, only while the idle screen is up (paused = no timer at all). The turn ran at 15 fps, then 30
    /// (15 looked a little laggy on the real bar); a frame of the turning helix is a slid image, and a replicating one
    /// two slid images plus the 30 pt that is coming apart, so 60 fps stays cheap (tools/preview.sh helix measures it).
    /// Everything on screen comes from the clock, never from counting frames.
    private func restartTimer() {
        timer?.invalidate(); timer = nil
        guard !paused else { return }
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.timerFires += 1; self?.tick() }
        RunLoop.main.add(t, forMode: .common)            // keeps running while a touch is being tracked
        timer = t
    }

    /// For previews: the running timer's interval (nil = no timer), and how many times it has fired.
    var frameInterval: TimeInterval? { timer?.timeInterval }
    private(set) var timerFires = 0

    private func wake() {
        guard !woke else { return }
        woke = true
        onWake?()
    }

    private func tick() {
        if let r = replicatingSince, CACurrentMediaTime() - r > HelixArt.replicateLength { wake() }
        needsDisplay = true
    }

    /// The bar is TOP-DOWN. Whatever the host does, draw in that space.
    override func draw(_ dirty: NSRect) {
        guard let host = NSGraphicsContext.current else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if !host.isFlipped {
            let cg = host.cgContext
            cg.translateBy(x: 0, y: bounds.minY + bounds.maxY)
            cg.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        }
        let backing = window?.backingScaleFactor
        if let f = frozen { HelixArt.draw(t: f.t, replicate: f.replicate, in: bounds, backingScale: backing); return }
        let now = CACurrentMediaTime()
        HelixArt.draw(t: paused ? 0 : now - startedAt, replicate: replicatingSince.map { now - $0 }, in: bounds, backingScale: backing)
    }
}
