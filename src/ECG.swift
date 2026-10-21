import Cocoa

// ===========================================================================
// ECGGreetingView -- a cardiac monitor on the Touch Bar.
//
// A write head sweeps left to right at CONSTANT speed, exactly like a real
// monitor (no easing -- monitors don't ease). Seven evenly spaced complexes
// over 7 seconds: ~60 bpm, a normal resting rhythm. Each complex is a "lub-dub":
// the big R spike and, a beat's breath later, a smaller second one. The first and
// last beats sit inside hearts: the pulse travels heart to heart, and each heart
// beats twice as the two spikes rise through its cleft.
//
// Two styles. WELCOME is the everyday greeting (wake, unlock, login). DEFIB is
// for a wake-up after hours asleep: a flat line that slides into fibrillation,
// "Clear!", a white flash and a shock spike, then the rhythm comes back and the
// greeting with it. Both fire an onPulse callback as the head crosses each
// beat, which the app turns into trackpad haptics.
//
// Monitor-glow look: the trace is drawn twice (wide faint pass + crisp pass),
// the segment just behind the head runs hot, and the head dot rides the
// actual trace -- up and down every spike -- rather than sliding along the
// midline.
//
// NSButton subclass because custom NSViews never receive Touch Bar taps.
// ===========================================================================

final class ECGGreetingView: NSButton {

    enum Style { case welcome, defib }
    /// What the write head just crossed: the first and second spike of a beat, or the shock.
    enum Pulse { case lub, dub, shock }

    /// Stretches the whole greeting (sweep, "Clear!", flash, haptics). 1 normally; --greet-slow makes it
    /// longer so a test can be watched properly.
    static var timeScale: Double = 1

    /// Room at the right end of the strip for the mug that waves once the sweep is done.
    static let mugZone: CGFloat = 52
    /// The strip's natural width plus the mug's room.
    static let preferredWidth: CGFloat = 520 + mugZone
    /// The greeting bar stays up this long after the sweep finishes, to read it (and watch the mug wave).
    static let tail: CFTimeInterval = 2.0

    /// The defibrillator plays 1.5x slower than its natural 9 s, so "Clear!" and the flash can be taken in
    /// (Ahmad found it too quick at 1x, 2026-10-21). The everyday greeting is unchanged.
    static let defibPace: Double = 1.5

    /// Everything time-based in a style is stretched by this.
    private var scale: Double { Self.timeScale * (style == .defib ? Self.defibPace : 1) }

    /// Full sweep, left edge to right edge.
    static func duration(_ style: Style) -> CFTimeInterval {
        (style == .welcome ? 7.0 : 9.0 * defibPace) * timeScale
    }

    var text: String = ""
    var onPulse: ((Pulse) -> Void)?
    private(set) var style: Style = .welcome
    /// Seconds since play(). The picture is a pure function of this, which is how the preview renders any moment.
    private var elapsed: CFTimeInterval = 0
    private var progress: CGFloat { CGFloat(min(max(elapsed / Self.duration(style), 0), 1)) }
    private var timer: Timer?
    private var startedAt: CFTimeInterval = 0
    private(set) var schedule: [(CFTimeInterval, Pulse)] = []
    private var loggedClear = false
    private var loggedFlash = false
    private var loggedMug = false

    private var beatCount: Int { style == .welcome ? 7 : 5 }
    private let heartSize: CGFloat = 24
    /// Distance from each edge to the R peak of the first / last beat.
    private let edgeInset: CGFloat = 34
    /// Where the second spike of a beat sits after the first, in points at full width.
    private static let dubDx: CGFloat = 15.5
    /// The shock lands 30% of the way along: the sweep is constant speed, so that is also 30% of the time.
    private static let shockFraction: CGFloat = 0.30
    private var shockTime: CFTimeInterval { Self.duration(.defib) * Double(Self.shockFraction) }

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }

    convenience init() {
        self.init(frame: .zero)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
    }

    func play(_ style: Style = .welcome) {
        timer?.invalidate()
        prepare(style)
        startedAt = CACurrentMediaTime()
        let dur = Self.duration(style) + Self.tail
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            let before = self.elapsed
            self.elapsed = min(CACurrentMediaTime() - self.startedAt, dur)   // linear on purpose
            for (when, pulse) in self.schedule where when > before && when <= self.elapsed { self.onPulse?(pulse) }
            self.needsDisplay = true
            if self.elapsed >= dur { t.invalidate(); self.timer = nil }
        }
    }

    /// Choose the style and work out when each pulse happens, without starting the clock.
    func prepare(_ style: Style) {
        self.style = style
        elapsed = 0
        loggedClear = false
        loggedFlash = false
        let r = bounds.width > 10 ? traceRect(bounds) : NSRect(x: 0, y: 2, width: 520, height: 26)
        loggedMug = false
        schedule = buildSchedule(in: r)
    }

    /// Jump to a moment (for the preview). No timer, no pulses.
    func seek(_ t: CFTimeInterval) {
        elapsed = min(max(t, 0), Self.duration(style) + Self.tail)
        needsDisplay = true
    }

    /// The ECG itself: the whole view minus the mug's room on the right.
    private func traceRect(_ b: NSRect) -> NSRect {
        var r = b.insetBy(dx: 0, dy: 2)
        r.size.width = max(10, r.width - Self.mugZone)
        return r
    }

    private func buildSchedule(in r: NSRect) -> [(CFTimeInterval, Pulse)] {
        let dur = Self.duration(style)
        func time(at x: CGFloat) -> CFTimeInterval { Double((x - r.minX) / r.width) * dur }
        let peaks = rPeaks(in: r)
        var events: [(CFTimeInterval, Pulse)] = []
        if style == .defib { events.append((shockTime, .shock)) }
        for rx in peaks {
            events.append((time(at: rx), .lub))
            events.append((time(at: rx + Self.dubDx * squeeze(in: r)), .dub))
        }
        return events.sorted { $0.0 < $1.0 }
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
        (  0,  1.00),   // R: "lub" -- rises through the heart's cleft
        (  3, -0.36),   // S
        (  6,  0.00),
        ( 10,  0.00),
        ( 12.5, -0.10), // q'
        ( 15.5, 0.62),  // R': "dub", a smaller second spike
        ( 18.5, -0.22), // s'
        ( 21,  0.00),
        ( 27,  0.00),
        ( 31,  0.22),   // T wave
        ( 36,  0.00)
    ]

    /// Beats sit evenly between the first and last R peak. In the defib style the first beat comes after the shock.
    private func rPeaks(in r: NSRect) -> [CGFloat] {
        let first = style == .welcome ? r.minX + edgeInset : r.minX + r.width * 0.40
        let last  = r.maxX - edgeInset
        let step  = (last - first) / CGFloat(beatCount - 1)
        return (0..<beatCount).map { first + CGFloat($0) * step }
    }

    /// Narrow each complex as beats get closer, so one beat's T wave never runs into the next one's P wave.
    private func squeeze(in r: NSRect) -> CGFloat {
        let peaks = rPeaks(in: r)
        let spacing = peaks.count > 1 ? peaks[1] - peaks[0] : r.width
        return min(1.0, spacing / 95)
    }

    private func shockX(in r: NSRect) -> CGFloat { r.minX + r.width * Self.shockFraction }

    /// Fibrillation: a flat line that gives way to a ragged zigzag. Deterministic, so every wake looks the same.
    private func fibrillation(from x0: CGFloat, to x1: CGFloat, mid: CGFloat, amp: CGFloat) -> [NSPoint] {
        var pts: [NSPoint] = []
        var x = x0
        var i = 0
        let span = x1 - x0
        while x < x1 {
            let u = Double((x - x0) / span)
            let e = max(0, min(1, (u - 0.12) / 0.40))
            let env = CGFloat(e * e * (3 - 2 * e))                       // flat at first, then it takes hold
            let n = sin(Double(i) * 12.9898 + 4.1) * 43758.5453
            let frac = CGFloat(n - floor(n))
            let sign: CGFloat = i % 2 == 0 ? 1 : -1
            pts.append(NSPoint(x: x, y: mid - sign * amp * 0.62 * env * (0.45 + 0.55 * frac)))
            x += 4.2
            i += 1
        }
        pts.append(NSPoint(x: x1, y: mid))
        return pts
    }

    private func wavePoints(in r: NSRect) -> [NSPoint] {
        let mid = r.midY
        let amp = r.height * 0.42
        var pts = [NSPoint(x: r.minX, y: mid)]
        let peaks = rPeaks(in: r)
        let k = squeeze(in: r)
        if style == .defib {
            let s = shockX(in: r)
            pts += fibrillation(from: r.minX + 4, to: s - 4, mid: mid, amp: amp)
            // the shock itself: one huge up-and-down artefact, then the line settles
            pts += [NSPoint(x: s - 3, y: mid), NSPoint(x: s, y: mid - amp * 1.05),
                    NSPoint(x: s + 3.2, y: mid + amp * 1.0), NSPoint(x: s + 7, y: mid - amp * 0.3),
                    NSPoint(x: s + 11, y: mid)]
        }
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
    private func drawHeart(at c: NSPoint, sweepX: CGFloat, squeeze k: CGFloat) {
        let start = c.x - heartSize * 0.6
        let t = max(0, min(1, (sweepX - start) / (heartSize * 1.2)))
        guard t > 0 else { return }
        var scale: CGFloat = t < 0.55
            ? 0.55 + 0.63 * (t / 0.55)
            : 1.18 - 0.18 * ((t - 0.55) / 0.45)
        // ... and the "dub": a second, smaller beat as the second spike passes
        let d = (sweepX - (c.x + Self.dubDx * k)) / 4.5
        scale += 0.14 * CGFloat(exp(-Double(d * d)))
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
        let r = traceRect(bounds)
        let sweepX = r.minX + r.width * progress
        let pts = wavePoints(in: r)
        let trace = path(from: pts)
        let peaks = rPeaks(in: r)
        let animating = progress > 0.002 && progress < 0.998

        // 1. hearts behind the trace, so the line visibly runs through them
        if let first = peaks.first, let last = peaks.last {
            let k = squeeze(in: r)
            drawHeart(at: NSPoint(x: first, y: r.midY), sweepX: sweepX, squeeze: k)
            drawHeart(at: NSPoint(x: last,  y: r.midY), sweepX: sweepX, squeeze: k)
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

        // 5. "Clear!" while it charges (defib only)
        if style == .defib { drawClear(in: r) }

        // 6. greeting, lit as the sweep passes, with a dark halo so the
        //    trace running behind it never costs legibility
        drawGreeting(in: r, sweepX: sweepX, peaks: peaks)

        // 7. the mug, once the sweep is done
        drawMug(in: r)

        // 8. the flash, over everything (defib only)
        if style == .defib { drawFlash() }
    }

    // MARK: - The mug

    /// Pops in just as the sweep finishes, hops, waves for a moment, then stands and smiles. It lives in its own
    /// zone to the right of the trace, so nothing about the trace, the beats or the defibrillator is touched.
    private var mugStart: CFTimeInterval { Self.duration(style) - 0.5 }

    private func mugPose() -> (pose: MascotPose, alpha: CGFloat)? {
        let t = elapsed - mugStart
        guard t >= 0 else { return nil }
        var p = MascotPose()
        p.mood = .happy
        p.outfit = Wardrobe.current
        // the same crouch, spring and landing as the pomodoro hop (0.57 s)
        if t < 0.57 {
            if t < 0.10 { let k = CGFloat(t / 0.10); p.squash = 0.55 * k * k }
            else if t < 0.45 { let a = CGFloat(sin(Double.pi * (t - 0.10) / 0.35)); p.lift = 3.2 * a; p.squash = -0.4 * a }
            else { let k = CGFloat(min((t - 0.45) / 0.12, 1)); p.squash = 0.7 * (1 - k) }
        }
        // then a wave: the arm comes up, swings about three times, and goes down again
        let w0 = 0.55, w1 = 1.85
        if t >= w0 && t < w1 {
            let raise = CGFloat(min(1, (t - w0) / 0.2, (w1 - t) / 0.25))
            p.wave = CGPoint(x: raise, y: CGFloat(sin((t - w0) * 2 * Double.pi * 2.3)))
        }
        return (p, CGFloat(min(1, t / 0.12)))
    }

    private func drawMug(in r: NSRect) {
        guard let (pose, alpha) = mugPose(), let g = NSGraphicsContext.current?.cgContext else { return }
        if !loggedMug { loggedMug = true; Log.write("greeting: mug appears") }
        let feet = CGPoint(x: bounds.maxX - Self.mugZone / 2 - 1, y: bounds.maxY - 1)
        g.saveGState()
        g.setAlpha(alpha)
        MascotArt.draw(pose, feet: feet, height: 18)
        g.restoreGState()
    }

    /// "Clear!" pulses faster and turns from white to amber as the charge builds, then the shock takes it.
    private func drawClear(in r: NSRect) {
        let t0 = 1.0 * scale
        guard elapsed >= t0, elapsed < shockTime else { return }
        if !loggedClear { loggedClear = true; Log.write("defib: Clear! on screen") }
        let charge = CGFloat((elapsed - t0) / (shockTime - t0))
        let fade = CGFloat(min(1, (elapsed - t0) / (0.35 * scale)))
        let beat = 1 + 0.07 * CGFloat(sin((elapsed - t0) * (6 + 14 * Double(charge))))
        let amber = NSColor(srgbRed: 1.0, green: 0.78, blue: 0.20, alpha: 1)
        let color = NSColor.white.blended(withFraction: charge, of: amber) ?? .white
        let font = NSFont.systemFont(ofSize: 17, weight: .heavy)
        let word = "Clear!" as NSString
        let bolt = "⚡" as NSString
        let boltFont = NSFont.systemFont(ofSize: 15)
        let ww = word.size(withAttributes: [.font: font]).width
        let bw = bolt.size(withAttributes: [.font: boltFont]).width
        let total = bw + 6 + ww
        let zoneMid = (r.minX + shockX(in: r)) / 2
        let y = r.midY + font.capHeight / 2 - font.ascender
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.translateBy(x: zoneMid, y: r.midY)
        g.scaleBy(x: beat, y: beat)
        g.translateBy(x: -zoneMid, y: -r.midY)
        let x = zoneMid - total / 2
        bolt.draw(at: NSPoint(x: x, y: r.midY - boltFont.capHeight / 2 - boltFont.ascender + 1),
                  withAttributes: [.font: boltFont, .foregroundColor: NSColor.white.withAlphaComponent(fade)])
        word.draw(at: NSPoint(x: x + bw + 6, y: y), withAttributes: [
            .font: font, .strokeColor: NSColor.black.withAlphaComponent(0.9 * fade), .strokeWidth: 16])
        word.draw(at: NSPoint(x: x + bw + 6, y: y), withAttributes: [
            .font: font, .foregroundColor: color.withAlphaComponent(fade)])
        g.restoreGState()
    }

    /// A white flash that snaps on at the shock and drains away.
    private func drawFlash() {
        let tf = (elapsed - shockTime) / scale          // in unscaled seconds, so the flash keeps its shape when stretched
        guard tf >= 0, tf < 0.6 else { return }
        if !loggedFlash { loggedFlash = true; Log.write("defib: flash drawn") }
        let a: CGFloat = tf < 0.05 ? CGFloat(tf / 0.05) : CGFloat(pow(1 - (tf - 0.05) / 0.55, 1.8))
        NSColor.white.withAlphaComponent(a).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 9, yRadius: 9).fill()
    }

    private func drawGreeting(in r: NSRect, sweepX: CGFloat, peaks: [CGFloat]) {
        guard !text.isEmpty else { return }
        let font = NSFont.systemFont(ofSize: 16, weight: .semibold)
        let totalW = (text as NSString).size(withAttributes: [.font: font]).width
        // welcome: dead centre. defib: centred in the clear stretch between the two hearts
        let centre = style == .welcome ? r.midX : ((peaks.first ?? r.midX) + 18 + (peaks.last ?? r.midX) - 20) / 2
        var x = centre - totalW / 2
        let y = r.midY + font.capHeight / 2 - font.ascender
        // after the shock the greeting fades in; before it there is no greeting
        let timeGate: CGFloat = style == .welcome ? 1 : CGFloat(max(0, min(1, (elapsed - shockTime - 0.25 * scale) / (0.4 * scale))))

        for ch in text {
            let s = String(ch) as NSString
            let w = s.size(withAttributes: [.font: font]).width
            let a = max(0, min(1, (sweepX - x + 30) / 30)) * timeGate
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
