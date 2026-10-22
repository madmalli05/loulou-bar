import Cocoa

// ===========================================================================
// The mode transition: a short flourish in the content area when she switches
// modes. The mode slide on the left stays put; to its right, for 0.4 s, one of:
//
//   ECG     one heartbeat sweeps left to right like a page turn: a bright write
//           head draws a lub-dub (the greeting's own beat and glow) and the line
//           fades out behind it, then runs off the right edge
//   NEURON  an action potential along a myelinated axon: the impulse JUMPS from
//           node of Ranvier to node of Ranvier (saltatory conduction) and ends in a
//           synaptic burst, vesicles popping and transmitter crossing the cleft
//
// Both start from black and end on black, so the new mode's items arrive from
// nothing rather than cutting over a picture.
//
//   ModeTransitionArt   pure drawing: a style and a moment (0...1) in, pixels out
//   ModeTransitionView  the NSButton that owns the clock, plays once, calls back
//
// Everything is TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

enum ModeTransitionArt {

    enum Style: String, CaseIterable { case ecg, neuron }

    static func draw(_ style: Style, progress p: CGFloat, in box: NSRect) {
        guard p > 0, p < 1, let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        defer { g.restoreGState() }
        g.clip(to: box)
        switch style {
        case .ecg:    drawECG(p, box, g)
        case .neuron: drawNeuron(p, box, g)
        }
    }

    private static func smooth(_ x: CGFloat) -> CGFloat { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }

    /// Inside a transparency layer: keep what is drawn by a horizontal alpha ramp through these (x, alpha) stops,
    /// holding the end values beyond them. This is how the line fades behind the head (and the axon around the impulse).
    private static func mask(_ g: CGContext, _ stops: [(CGFloat, CGFloat)]) {
        guard let x0 = stops.first?.0, let x1 = stops.last?.0, x1 > x0 else { return }
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: stops.map { NSColor.black.withAlphaComponent($0.1).cgColor } as CFArray,
                              locations: stops.map { ($0.0 - x0) / (x1 - x0) })!
        g.saveGState()
        g.setBlendMode(.destinationIn)
        g.drawLinearGradient(grad, start: CGPoint(x: x0, y: 0), end: CGPoint(x: x1, y: 0),
                             options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        g.restoreGState()
    }

    // MARK: - ECG

    /// The greeting's beat (ECGGreetingView.complex): dx in points from the R peak, dy as a fraction of amplitude, + = up.
    private static let beat: [(CGFloat, CGFloat)] = [
        (-30, 0), (-24, 0), (-20, 0.16), (-16, 0), (-6, 0), (-3, -0.14), (0, 1), (3, -0.36), (6, 0),
        (10, 0), (12.5, -0.10), (15.5, 0.62), (18.5, -0.22), (21, 0), (27, 0), (31, 0.22), (36, 0)
    ]
    /// How much line stays lit behind the write head before it has faded to nothing.
    private static let trail: CGFloat = 300
    /// Where the beat sits along the strip: past the middle, so it is drawn at the height of the sweep and is still
    /// glowing as the head runs off the edge.
    private static let beatAt: CGFloat = 0.6

    private static func drawECG(_ p: CGFloat, _ box: NSRect, _ g: CGContext) {
        let r = box.insetBy(dx: 0, dy: 2)                                   // the greeting's trace rect
        let mid = r.midY, amp = r.height * 0.42
        let rx = r.minX + r.width * beatAt
        var pts = [NSPoint(x: r.minX - trail, y: mid)]
        pts += beat.map { NSPoint(x: rx + $0.0, y: mid - $0.1 * amp) }
        pts.append(NSPoint(x: r.maxX + trail, y: mid))

        // The head crosses the strip and runs on until its trail has left too, so the last frame is black. A gentle
        // ease at both ends, so it neither snaps in nor stops dead; mostly constant speed, like a monitor.
        let e = 0.7 * p + 0.3 * smooth(p)
        let head = r.minX + e * (r.width + trail)
        let tail = head - trail

        let trace = NSBezierPath()
        trace.move(to: pts[0])
        for pt in pts.dropFirst() { trace.line(to: pt) }
        trace.lineJoinStyle = .round
        trace.lineCapStyle = .round
        func stroke(_ color: NSColor, _ width: CGFloat) { trace.lineWidth = width; color.setStroke(); trace.stroke() }

        // the swept line, monitor-glow look (wide faint pass, crisp pass, a hot stretch at the head), lit fully at the
        // head and fading to nothing at the tail
        g.beginTransparencyLayer(auxiliaryInfo: nil)
        stroke(Palette.pulse.withAlphaComponent(0.16), 5)
        stroke(Palette.pulse.withAlphaComponent(0.85), 1.7)
        g.beginTransparencyLayer(auxiliaryInfo: nil)
        stroke(Palette.pulse.withAlphaComponent(0.32), 7)
        stroke(Palette.pulse, 2.2)
        mask(g, [(head - 50, 0), (head - 12, 1)])
        g.endTransparencyLayer()
        mask(g, [(tail, 0), (tail + trail * 0.4, 0.35), (head - trail * 0.3, 1), (head, 1), (head + 0.5, 0)])
        g.endTransparencyLayer()

        // the write head, riding the trace, eased in over the first frames
        guard head < box.maxX + 6 else { return }
        let a = smooth(p / 0.08)
        let hy = traceY(at: head, pts)
        let dot = NSRect(x: head - 2.5, y: hy - 2.5, width: 5, height: 5)
        Palette.pulse.withAlphaComponent(0.35 * a).setFill()
        NSBezierPath(ovalIn: dot.insetBy(dx: -4, dy: -4)).fill()
        NSColor.white.withAlphaComponent(a).setFill()
        NSBezierPath(ovalIn: dot).fill()
    }

    private static func traceY(at x: CGFloat, _ pts: [NSPoint]) -> CGFloat {
        guard var a = pts.first else { return 0 }
        for b in pts.dropFirst() {
            if x <= b.x { return b.x == a.x ? b.y : a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x) }
            a = b
        }
        return a.y
    }

    // MARK: - Neuron

    static let myelin = HelixArt.strandA                                                // lavender
    static let axon = HelixArt.strandB                                                  // pink
    static let spark = NSColor(srgbRed: 0.45, green: 0.95, blue: 1.00, alpha: 1)        // cyan

    private static let sheaths = 5
    /// The impulse lands on the first node at this moment and reaches the terminal at `arrive`; the burst plays after.
    private static let depart: CGFloat = 0.04, arrive: CGFloat = 0.66
    /// Of each hop, this much is spent sitting on the node (firing) before the leap.
    private static let dwell: CGFloat = 0.35

    private struct Axon {
        let mid: CGFloat
        let nodes: [CGFloat]            // x of each node of Ranvier (after the last one the impulse leaps to the bouton)
        let bouton: NSPoint, boutonR: CGFloat
        let cleftX: CGFloat             // the receiving cell's membrane
        let gap: CGFloat
    }

    private static func axon(in box: NSRect) -> Axon {
        let boutonR: CGFloat = 8.5
        let bouton = NSPoint(x: box.maxX - 35, y: box.midY)     // room for the whole receiving cell inside the bar
        let x0 = box.minX + 6, x1 = bouton.x - boutonR, gap: CGFloat = 5
        let length = (x1 - x0 - gap) / CGFloat(sheaths)
        let nodes = (0...sheaths).map { x0 + gap / 2 + CGFloat($0) * length }
        return Axon(mid: box.midY, nodes: nodes, bouton: bouton, boutonR: boutonR, cleftX: box.maxX - 15, gap: gap)
    }

    /// When the impulse lands on stop k (the nodes, then the terminal).
    private static func landing(_ k: Int) -> CGFloat { depart + (arrive - depart) * CGFloat(k) / CGFloat(sheaths + 1) }

    private static func drawNeuron(_ p: CGFloat, _ box: NSRect, _ g: CGContext) {
        let ax = axon(in: box)
        let fadeIn = smooth(p / 0.10)
        let fadeOut = 1 - smooth((p - 0.86) / 0.14)
        let stops = ax.nodes + [ax.bouton.x - 2]

        // where the impulse is on average: a steady glide (the spark itself leaps ahead and waits on each node) that
        // carries on past the terminal, so the axon drains away behind it like the ECG line
        let start = ax.nodes[0] - 60
        let glide = start + (stops.last! - start) * p / arrive

        // 1. the axon and its myelin sheaths, lit in a window around the impulse: it draws itself just ahead of the
        //    spark and fades out behind it
        g.saveGState()
        g.setAlpha(fadeIn * fadeOut)
        g.beginTransparencyLayer(auxiliaryInfo: nil)
        let core = NSBezierPath()
        core.move(to: NSPoint(x: ax.nodes.first!, y: ax.mid)); core.line(to: NSPoint(x: ax.nodes.last!, y: ax.mid))
        core.lineWidth = 1.6
        axon.withAlphaComponent(0.85).setStroke(); core.stroke()
        for k in 0..<sheaths {
            let s = NSRect(x: ax.nodes[k] + ax.gap / 2, y: ax.mid - 5.5, width: ax.nodes[k + 1] - ax.nodes[k] - ax.gap, height: 11)
            let sheath = NSBezierPath(roundedRect: s, xRadius: 5.5, yRadius: 5.5)
            myelin.withAlphaComponent(0.22).setFill(); sheath.fill()
            sheath.lineWidth = 1.2
            myelin.withAlphaComponent(0.80).setStroke(); sheath.stroke()
            // a highlight along the top, so it reads as a wrapped tube rather than a flat bar
            let shine = NSBezierPath()
            shine.move(to: NSPoint(x: s.minX + 6, y: s.minY + 2.6)); shine.line(to: NSPoint(x: s.maxX - 6, y: s.minY + 2.6))
            shine.lineWidth = 1
            shine.lineCapStyle = .round
            NSColor.white.withAlphaComponent(0.2).setStroke(); shine.stroke()
        }
        mask(g, [(glide - 280, 0), (glide - 110, 1), (glide + 50, 1), (glide + 120, 0)])
        g.endTransparencyLayer()
        g.restoreGState()

        // 2. the terminal: a bouton full of vesicles, the cleft, the next cell's membrane
        drawTerminal(p, ax, lit: smooth((p - (arrive - 0.2)) / 0.1) * fadeIn * fadeOut, g)

        // 3. every node fires as the impulse lands on it, and fades back; it goes dark with the axon behind the
        //    impulse, so no spent node is left hanging in the black
        for k in 0...sheaths {
            let since = p - landing(k)
            guard since >= 0 else { continue }
            let f = exp(-since / 0.12) * fadeOut * smooth((ax.nodes[k] - (glide - 280)) / 170)
            guard f > 0.01 else { continue }
            glow(g, at: NSPoint(x: ax.nodes[k], y: ax.mid), radius: 9, color: spark, alpha: 0.55 * f)
            spark.withAlphaComponent(f).setFill()
            NSBezierPath(rect: NSRect(x: ax.nodes[k] - ax.gap / 2, y: ax.mid - 1.2, width: ax.gap, height: 2.4)).fill()
        }

        // 4. the impulse: sits on a node, then LEAPS over the sheath to the next one, a streak behind it
        guard p >= depart, p < arrive else { return }
        let hop = (arrive - depart) / CGFloat(sheaths + 1)
        let k = min(sheaths, Int((p - depart) / hop))
        let u = (p - depart - CGFloat(k) * hop) / hop
        let a = stops[k], b = stops[k + 1]
        let v = smooth((u - dwell) / (1 - dwell))
        let arc: CGFloat = 7.5                        // over the top of the 11pt sheath
        let pos = NSPoint(x: a + (b - a) * v, y: ax.mid - arc * sin(.pi * v))
        if v > 0 {
            let streak = NSBezierPath()
            let from = max(0, v - 0.45)
            for i in 0...8 {
                let w = from + (v - from) * CGFloat(i) / 8
                let pt = NSPoint(x: a + (b - a) * w, y: ax.mid - arc * sin(.pi * w))
                i == 0 ? streak.move(to: pt) : streak.line(to: pt)
            }
            streak.lineCapStyle = .round
            streak.lineWidth = 3
            spark.withAlphaComponent(0.45 * fadeIn).setStroke(); streak.stroke()
        }
        glow(g, at: pos, radius: 10, color: spark, alpha: 0.75 * fadeIn)
        NSColor.white.withAlphaComponent(fadeIn).setFill()
        NSBezierPath(ovalIn: NSRect(x: pos.x - 2.2, y: pos.y - 2.2, width: 4.4, height: 4.4)).fill()
    }

    /// Vesicles wait in the bouton; when the impulse arrives they fuse with its far wall and pop, and transmitter
    /// crosses the cleft to light up the membrane on the other side.
    private static func drawTerminal(_ p: CGFloat, _ ax: Axon, lit: CGFloat, _ g: CGContext) {
        guard lit > 0.004 else { return }
        let c = ax.bouton, r = ax.boutonR
        let burst = max(0, (p - arrive) / (1 - arrive))           // 0 until the impulse lands, then 0...1
        let fadeOut = 1 - smooth((p - 0.86) / 0.14)

        // the stalk from the last node, and the bulb
        let stalk = NSBezierPath()
        stalk.move(to: NSPoint(x: ax.nodes.last!, y: ax.mid)); stalk.line(to: NSPoint(x: c.x - r + 1, y: ax.mid))
        stalk.lineWidth = 1.6
        axon.withAlphaComponent(0.9 * lit).setStroke(); stalk.stroke()
        let bulb = NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        axon.withAlphaComponent(0.22 * lit).setFill(); bulb.fill()
        bulb.lineWidth = 1.3
        axon.withAlphaComponent(0.95 * lit).setStroke(); bulb.stroke()
        if burst > 0 {
            glow(g, at: c, radius: 10 + 14 * burst, color: spark, alpha: 0.7 * (1 - burst) * fadeOut)
            // and a ring that pulses out from it: the burst the new mode arrives on. Wider than tall, so it spreads
            // along the bar and never runs off its top and bottom (the bar is 30 pt; a round one was cut there)
            let s = smooth(burst / 0.7)
            let rx = r + 13 * s, ry = r + 5.5 * s
            let o = NSBezierPath(ovalIn: NSRect(x: c.x - rx, y: c.y - ry, width: 2 * rx, height: 2 * ry))
            o.lineWidth = 1.5
            spark.withAlphaComponent(0.8 * (1 - smooth(burst / 0.7)) * fadeOut).setStroke(); o.stroke()
        }

        // the receiving cell: a gentle curve facing the bouton, lighting up as the transmitter reaches it
        let membrane = NSBezierPath()
        membrane.move(to: NSPoint(x: ax.cleftX + 3, y: ax.mid - 12))
        membrane.curve(to: NSPoint(x: ax.cleftX + 3, y: ax.mid + 12),
                       controlPoint1: NSPoint(x: ax.cleftX - 3, y: ax.mid - 5), controlPoint2: NSPoint(x: ax.cleftX - 3, y: ax.mid + 5))
        let cell = membrane.copy() as! NSBezierPath           // the cell body: rounded on the far side, inside the bar
        cell.curve(to: NSPoint(x: ax.cleftX + 3, y: ax.mid - 12),
                   controlPoint1: NSPoint(x: ax.cleftX + 13, y: ax.mid + 12), controlPoint2: NSPoint(x: ax.cleftX + 13, y: ax.mid - 12))
        cell.close()
        let received = smooth((burst - 0.35) / 0.2) * (1 - smooth((burst - 0.7) / 0.3))
        let tint = myelin.blended(withFraction: received, of: spark) ?? myelin
        tint.withAlphaComponent((0.15 + 0.2 * received) * lit).setFill(); cell.fill()
        membrane.lineWidth = 2
        membrane.lineCapStyle = .round
        tint.withAlphaComponent(0.85 * lit).setStroke()
        membrane.stroke()

        // four vesicles: drift to the far wall, then pop into rings; transmitter dots fly across
        let vesicles: [CGPoint] = [CGPoint(x: -3.5, y: -3), CGPoint(x: 0.5, y: 2.8), CGPoint(x: -3.2, y: 3.4), CGPoint(x: 1.2, y: -3.6)]
        for (i, d) in vesicles.enumerated() {
            let go = smooth((burst - CGFloat(i) * 0.06) / 0.25)                       // staggered, so it pops pop pop
            let at = NSPoint(x: c.x + d.x + (r - 2.5 - d.x) * go, y: c.y + d.y * (1 - 0.3 * go))
            if go < 1 {
                let o = NSBezierPath(ovalIn: NSRect(x: at.x - 1.7, y: at.y - 1.7, width: 3.4, height: 3.4))
                spark.withAlphaComponent(0.25 * lit).setFill(); o.fill()
                o.lineWidth = 1
                spark.withAlphaComponent(0.9 * lit).setStroke(); o.stroke()
            } else {
                let pop = smooth((burst - CGFloat(i) * 0.06 - 0.25) / 0.3)
                let ring = 1.7 + 3.5 * pop
                let o = NSBezierPath(ovalIn: NSRect(x: at.x - ring, y: at.y - ring, width: 2 * ring, height: 2 * ring))
                o.lineWidth = 1
                spark.withAlphaComponent(0.9 * (1 - pop) * fadeOut).setStroke(); o.stroke()
                // its transmitter, three dots fanning out across the cleft
                for j in -1...1 {
                    let fly = smooth((burst - CGFloat(i) * 0.06 - 0.25) / 0.45)
                    let x = at.x + (ax.cleftX - 1 - at.x) * fly
                    let y = at.y + CGFloat(j) * 3.2 * fly
                    NSColor.white.blended(withFraction: 0.4, of: spark)!.withAlphaComponent((1 - 0.6 * fly) * fadeOut).setFill()
                    NSBezierPath(ovalIn: NSRect(x: x - 1, y: y - 1, width: 2, height: 2)).fill()
                }
            }
        }
    }

    private static func glow(_ g: CGContext, at c: NSPoint, radius: CGFloat, color: NSColor, alpha: CGFloat) {
        guard alpha > 0.004 else { return }
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [color.withAlphaComponent(alpha).cgColor, color.withAlphaComponent(0).cgColor] as CFArray,
                              locations: [0, 1])!
        g.drawRadialGradient(grad, startCenter: c, startRadius: 0, endCenter: c, endRadius: radius, options: [])
    }
}

// ===========================================================================
// ModeTransitionView
// ===========================================================================

final class ModeTransitionView: NSButton {

    /// About the room the widest mode takes to the right of the mode slide; it draws to whatever bounds it gets.
    static let preferredWidth: CGFloat = 560
    /// One transition. Short on purpose: a page turn, not a show, and she may be flicking through modes.
    static var duration: CFTimeInterval = 0.32      // Ahmad, after seeing it on her bar: 20% faster than the first 0.4 s

    var style: ModeTransitionArt.Style = .ecg
    /// The clock. The preview swaps in virtual time and calls tick() itself.
    var clock: () -> CFTimeInterval = CACurrentMediaTime
    /// For previews: draw this moment (0...1) instead of the clock's.
    var frozen: CGFloat?

    private var startedAt: CFTimeInterval?
    private var completion: (() -> Void)?
    private var timer: Timer?
    private var framesDrawn = 0
    /// A frame timer exists only while a transition plays.
    var isPlaying: Bool { timer != nil }

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: 30) }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: ModeTransitionView.preferredWidth, height: 30))
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
    }

    deinit { timer?.invalidate() }

    /// Whether the bar really put it on screen, and when (v1.28's first try drew 0 frames: it was never shown).
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let at = startedAt.map { String(format: ", %.0f ms into playing", (clock() - $0) * 1000) } ?? ""
        Log.write("transition: view \(window == nil ? "off" : "on") the bar\(at)")
    }

    /// Play once, then call back (that is where the new mode's items go in). Replaces a transition still playing,
    /// whose completion is dropped: the newer call is the one that decides what comes next. The completion arrives
    /// on time whether or not the view ever reached the screen, so the bar cannot get stuck on a blank strip.
    func play(completion: @escaping () -> Void) {
        cancel()
        self.completion = completion
        startedAt = clock()
        framesDrawn = 0
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)            // keeps running while a touch is being tracked
        timer = t
        needsDisplay = true
    }

    /// Stop without calling back (she switched again, the bar closed, the greeting or the helix took over).
    func cancel() {
        timer?.invalidate(); timer = nil
        startedAt = nil
        completion = nil
        needsDisplay = true
    }

    /// One frame: the timer calls it 60 times a second.
    func tick() {
        guard let s = startedAt else { return }
        let elapsed = clock() - s
        guard elapsed >= Self.duration - 0.002 else { needsDisplay = true; return }      // a tick early is still the end
        // the frame count says whether the bar really showed it (0 = it never reached the screen)
        Log.write(String(format: "transition: %@ done, %d frames drawn at %d x %d pt, %.0f ms",
                         style.rawValue, framesDrawn, Int(bounds.width), Int(bounds.height), elapsed * 1000))
        let done = completion
        cancel()
        done?()
    }

    private var progress: CGFloat {
        if let f = frozen { return f }
        guard let s = startedAt else { return 1 }                    // not playing: nothing to draw
        return CGFloat(min(1, max(0, (clock() - s) / Self.duration)))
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
        if startedAt != nil { framesDrawn += 1 }
        ModeTransitionArt.draw(style, progress: progress, in: bounds)
    }
}
