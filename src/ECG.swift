import Cocoa

// ===========================================================================
// ECGGreetingView -- a cardiac monitor on the Touch Bar.
//
// A write head sweeps left to right at CONSTANT speed, exactly like a real
// monitor (no easing -- monitors don't ease). Seven evenly spaced PQRST
// complexes over 7 seconds: ~60 bpm, a normal resting rhythm. The first and last
// beats sit inside hearts: the pulse travels heart to heart, and each heart
// beats as the R spike rises through its cleft.
//
// Monitor-glow look: the trace is drawn twice (wide faint pass + crisp pass),
// the segment just behind the head runs hot, and the head dot rides the
// actual trace -- up and down every spike -- rather than sliding along the
// midline.
//
// NSButton subclass because custom NSViews never receive Touch Bar taps.
// ===========================================================================

final class ECGGreetingView: NSButton {

    /// Full sweep, left edge to right edge.
    static let duration: CFTimeInterval = 7.0

    var text: String = ""
    private var progress: CGFloat = 0
    private var timer: Timer?
    private var startedAt: CFTimeInterval = 0

    private let beatCount = 7
    private let heartSize: CGFloat = 24
    /// Distance from each edge to the R peak of the first / last beat.
    private let edgeInset: CGFloat = 34

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }

    convenience init() {
        self.init(frame: .zero)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
    }

    func play() {
        timer?.invalidate()
        progress = 0
        startedAt = CACurrentMediaTime()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            let p = min((CACurrentMediaTime() - self.startedAt) / Self.duration, 1)
            self.progress = CGFloat(p)          // linear on purpose
            self.needsDisplay = true
            if p >= 1 { t.invalidate(); self.timer = nil }
        }
    }

    func stop() { timer?.invalidate(); timer = nil }
    deinit { timer?.invalidate() }

    // MARK: - Waveform geometry

    /// One PQRST complex relative to its R peak.
    /// dx in points from the R peak, dy as a fraction of amplitude (+ = up).
    private static let complex: [(CGFloat, CGFloat)] = [
        (-30,  0.00),
        (-24,  0.00),
        (-20,  0.16),   // P wave
        (-16,  0.00),
        ( -6,  0.00),
        ( -3, -0.14),   // Q
        (  0,  1.00),   // R -- rises through the heart's cleft
        (  3, -0.36),   // S
        (  6,  0.00),
        ( 16,  0.00),
        ( 22,  0.30),   // T wave
        ( 30,  0.00)
    ]

    private func rPeaks(in r: NSRect) -> [CGFloat] {
        let first = r.minX + edgeInset
        let last  = r.maxX - edgeInset
        let step  = (last - first) / CGFloat(beatCount - 1)
        return (0..<beatCount).map { first + CGFloat($0) * step }
    }

    private func wavePoints(in r: NSRect) -> [NSPoint] {
        let mid = r.midY
        let amp = r.height * 0.42
        var pts = [NSPoint(x: r.minX, y: mid)]
        let peaks = rPeaks(in: r)
        let spacing = peaks.count > 1 ? peaks[1] - peaks[0] : r.width
        // Narrow each complex as beats get closer, so one beat's T wave never
        // runs into the next one's P wave. 5 beats -> 1.0, 7 beats -> ~0.8.
        let k = min(1.0, spacing / 95)
        for rx in peaks {
            for (dx, dy) in Self.complex {
                pts.append(NSPoint(x: rx + dx * k, y: mid - dy * amp))
            }
        }
        pts.append(NSPoint(x: r.maxX, y: mid))
        return pts
    }

    private func path(from pts: [NSPoint]) -> NSBezierPath {
        let p = NSBezierPath()
        guard let first = pts.first else { return p }
        p.move(to: first)
        for pt in pts.dropFirst() { p.line(to: pt) }
        p.lineJoinStyle = .round
        p.lineCapStyle = .round
        return p
    }

    /// Height of the trace at x, so the write head can ride the spikes.
    private func traceY(at x: CGFloat, _ pts: [NSPoint]) -> CGFloat {
        guard var a = pts.first else { return 0 }
        if x <= a.x { return a.y }
        for b in pts.dropFirst() {
            if x <= b.x {
                let t = b.x == a.x ? 0 : (x - a.x) / (b.x - a.x)
                return a.y + (b.y - a.y) * t
            }
            a = b
        }
        return a.y
    }

    // MARK: - Heart

    private func heartPath(center c: NSPoint, size s: CGFloat) -> NSBezierPath {
        // flipped coordinates: +y is DOWN
        let p = NSBezierPath()
        let bottom = NSPoint(x: c.x, y: c.y + 0.45 * s)
        let cleft  = NSPoint(x: c.x, y: c.y - 0.22 * s)
        p.move(to: bottom)
        p.curve(to: NSPoint(x: c.x - 0.50 * s, y: c.y - 0.12 * s),
                controlPoint1: NSPoint(x: c.x - 0.12 * s, y: c.y + 0.30 * s),
                controlPoint2: NSPoint(x: c.x - 0.50 * s, y: c.y + 0.10 * s))
        p.curve(to: cleft,
                controlPoint1: NSPoint(x: c.x - 0.50 * s, y: c.y - 0.45 * s),
                controlPoint2: NSPoint(x: c.x - 0.06 * s, y: c.y - 0.50 * s))
        p.curve(to: NSPoint(x: c.x + 0.50 * s, y: c.y - 0.12 * s),
                controlPoint1: NSPoint(x: c.x + 0.06 * s, y: c.y - 0.50 * s),
                controlPoint2: NSPoint(x: c.x + 0.50 * s, y: c.y - 0.45 * s))
        p.curve(to: bottom,
                controlPoint1: NSPoint(x: c.x + 0.50 * s, y: c.y + 0.10 * s),
                controlPoint2: NSPoint(x: c.x + 0.12 * s, y: c.y + 0.30 * s))
        p.close()
        return p
    }

    /// Hearts appear as the sweep reaches them and BEAT as the R spike passes
    /// through: scale 0.55 -> 1.18 (peaking just as the spike crosses the
    /// centre) -> settles at 1.0.
    private func drawHeart(at c: NSPoint, sweepX: CGFloat) {
        let start = c.x - heartSize * 0.6
        let t = max(0, min(1, (sweepX - start) / (heartSize * 1.2)))
        guard t > 0 else { return }
        let scale: CGFloat = t < 0.55
            ? 0.55 + 0.63 * (t / 0.55)
            : 1.18 - 0.18 * ((t - 0.55) / 0.45)
        let alpha = min(1, t * 2.5)
        let hp = heartPath(center: c, size: heartSize * scale)
        Palette.pulse.withAlphaComponent(0.22 * alpha).setFill()
        hp.fill()
        hp.lineWidth = 1.5
        Palette.pulse.withAlphaComponent(0.95 * alpha).setStroke()
        hp.stroke()
    }

    // MARK: - Draw

    private func stroke(_ p: NSBezierPath, _ color: NSColor, _ width: CGFloat) {
        p.lineWidth = width
        color.setStroke()
        p.stroke()
    }

    private func clipped(_ x0: CGFloat, _ x1: CGFloat, _ r: NSRect, _ body: () -> Void) {
        guard x1 > x0 else { return }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: x0, y: bounds.minY, width: x1 - x0, height: bounds.height)).setClip()
        body()
        NSGraphicsContext.restoreGraphicsState()
    }

    override func draw(_ dirty: NSRect) {
        let r = bounds.insetBy(dx: 0, dy: 2)
        let sweepX = r.minX + r.width * progress
        let pts = wavePoints(in: r)
        let trace = path(from: pts)
        let peaks = rPeaks(in: r)
        let animating = progress > 0.002 && progress < 0.998

        // 1. hearts behind the trace, so the line visibly runs through them
        if let first = peaks.first, let last = peaks.last {
            drawHeart(at: NSPoint(x: first, y: r.midY), sweepX: sweepX)
            drawHeart(at: NSPoint(x: last,  y: r.midY), sweepX: sweepX)
        }

        // 2. settled trace -- everything already swept, at monitor-glow strength
        clipped(r.minX, sweepX, r) {
            stroke(trace, Palette.pulse.withAlphaComponent(0.16), 5)
            stroke(trace, Palette.pulse.withAlphaComponent(0.85), 1.7)
        }

        // 3. hot segment just behind the write head
        if animating {
            clipped(sweepX - 50, sweepX, r) {
                stroke(trace, Palette.pulse.withAlphaComponent(0.32), 7)
                stroke(trace, Palette.pulse, 2.2)
            }
        }

        // 4. write head, riding the actual trace
        if animating {
            let hy = traceY(at: sweepX, pts)
            let dot = NSRect(x: sweepX - 2.5, y: hy - 2.5, width: 5, height: 5)
            Palette.pulse.withAlphaComponent(0.35).setFill()
            NSBezierPath(ovalIn: dot.insetBy(dx: -4, dy: -4)).fill()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: dot).fill()
        }

        // 5. greeting, lit as the sweep passes, with a dark halo so the
        //    trace running behind it never costs legibility
        guard !text.isEmpty else { return }
        let font = NSFont.systemFont(ofSize: 16, weight: .semibold)
        let totalW = (text as NSString).size(withAttributes: [.font: font]).width
        var x = r.midX - totalW / 2
        let y = r.midY + font.capHeight / 2 - font.ascender

        for ch in text {
            let s = String(ch) as NSString
            let w = s.size(withAttributes: [.font: font]).width
            let a = max(0, min(1, (sweepX - x + 30) / 30))
            if a > 0.01 {
                let isEmoji = ch.unicodeScalars.contains { $0.properties.isEmojiPresentation }
                if !isEmoji {
                    s.draw(at: NSPoint(x: x, y: y), withAttributes: [
                        .font: font,
                        .strokeColor: NSColor.black.withAlphaComponent(0.9 * a),
                        .strokeWidth: 16      // positive = outline only: the halo
                    ])
                }
                s.draw(at: NSPoint(x: x, y: y), withAttributes: [
                    .font: font,
                    .foregroundColor: Palette.text.withAlphaComponent(a)
                ])
            }
            x += w
        }
    }
}
