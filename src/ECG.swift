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
// After either greeting the app can queue MESSAGES (a note from Ahmad, the next
// class, a birthday): short lines that take the greeting's place one after
// another, a little heartbeat of the two hearts at each change, the mug nodding
// along. A line too wide for its space slides along once, marquee style.
// HEADS-UP is a third, short style on its own: one quick sweep and one line
// (a class about to start).
//
// Monitor-glow look: the trace is drawn twice (wide faint pass + crisp pass),
// the segment just behind the head runs hot, and the head dot rides the
// actual trace -- up and down every spike -- rather than sliding along the
// midline.
//
// NSButton subclass because custom NSViews never receive Touch Bar taps.
// ===========================================================================

final class ECGGreetingView: NSButton {

    enum Style { case welcome, defib, headsUp }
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

    /// Full sweep, left edge to right edge. The heads-up is one quick sweep: it is a nudge, not a greeting.
    static func duration(_ style: Style) -> CFTimeInterval {
        switch style {
        case .welcome: return 7.0 * timeScale
        case .defib:   return 9.0 * defibPace * timeScale
        case .headsUp: return 1.6 * timeScale
        }
    }

    /// How long the bar should stay up for this greeting: the sweep, time to read, and every message.
    /// With no messages it is duration + tail, exactly what the greeting always had.
    static func holdTime(_ style: Style, text: String = "", messages: [String] = []) -> CFTimeInterval {
        let slots = messageSlots(style, text: text, messages: messages)
        return slots.last.map { $0.start + $0.length } ?? readEnd(style, text: text)
    }

    // MARK: - Messages: timing

    /// Lines are drawn like the greeting itself.
    private static let lineFont = NSFont.systemFont(ofSize: 16, weight: .semibold)
    /// Marquee speed. Slow enough to read while it moves (~6 characters a second), quick enough that Ahmad's longest
    /// note (140 characters) does not hold the bar for 40 s: it was 30 pt/s.
    private static let scrollSpeed: CGFloat = 50
    private static let fade: CFTimeInterval = 0.3
    /// The heads-up stays 5 s in all (a longer line that has to slide gets the time it needs).
    private static let headsUpRead: CFTimeInterval = 3.4

    /// One message's turn: when it fades in, how long it has, and when it slides (if it is too wide).
    struct Slot { let start: CFTimeInterval; let length: CFTimeInterval; let scrollFrom: CFTimeInterval; let scrollTo: CFTimeInterval }

    /// Where the trace sits in a strip of the preferred width. Timings are worked out from this (main needs
    /// them before the view exists); the drawing uses the real bounds.
    private static let nominalTrace = NSRect(x: 0, y: 2, width: 520, height: 26)

    /// When the greeting (or the heads-up line) has been read, and the first message may start.
    private static func readEnd(_ style: Style, text: String) -> CFTimeInterval {
        guard style == .headsUp else { return duration(style) + tail }
        let over = overflow(text, style, nominalTrace)
        return duration(style) + max(headsUpRead, 0.8 + Double(over / scrollSpeed) + 1.6)
    }

    static func messageSlots(_ style: Style, text: String, messages: [String]) -> [Slot] {
        var t = readEnd(style, text: text)
        return messages.map { m in
            let over = overflow(m, style, nominalTrace)
            // a line that fits: ~3 s, a little more if it is long. One that slides: fade in, a second to start
            // reading, the slide, a moment at the end, fade out.
            let length = over > 0 ? max(3.0, fade + 1.0 + Double(over / scrollSpeed) + 1.2 + fade)
                                  : max(3.0, 0.8 + Double(m.count) / 15)
            // a line that fits has no slide; if the real strip turns out narrower, it still slides over most of its turn
            let slot = Slot(start: t, length: length, scrollFrom: t + fade + 1.0, scrollTo: t + length - (over > 0 ? 1.5 : fade))
            t += length
            return slot
        }
    }

    /// How much wider than its lane a line is (0 when it fits).
    private static func overflow(_ s: String, _ style: Style, _ r: NSRect) -> CGFloat {
        max(0, (s as NSString).size(withAttributes: [.font: lineFont]).width - lane(style, r).inner.width)
    }

    /// The stretch between the two hearts where a line lives: `inner` is where it rests, `outer` (10 pt more on
    /// each side) is where a sliding line fades out and is cut.
    private static func lane(_ style: Style, _ r: NSRect) -> (inner: NSRect, outer: NSRect) {
        let (first, last) = peakSpan(style, r)
        let inner = NSRect(x: first + 26, y: r.minY, width: (last - 26) - (first + 26), height: r.height)
        return (inner, inner.insetBy(dx: -10, dy: 0))
    }

    var text: String = ""
    /// Lines shown one after another once the greeting has been read. Set before play().
    var messages: [String] = []
    var onPulse: ((Pulse) -> Void)?
    /// The first message line has come on screen: main counts Ahmad's note as read only then, so a greeting tapped
    /// away during its sweep does not use the note up.
    var onMessagesShown: (() -> Void)?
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
    private var loggedMessages = false
    private var slots: [Slot] = []
    /// The messages as they were at play(): the slots are worked out from these, so a later change can't put them out of step.
    private var lines: [String] = []
    /// When everything is over: the sweep, the reading time and the messages.
    private var total: CFTimeInterval = 0

    private var beatCount: Int {
        switch style {
        case .welcome: return 7
        case .defib:   return 5
        case .headsUp: return 2           // just the two hearts, so the line in between stays clear
        }
    }
    private let heartSize: CGFloat = 24
    /// Distance from each edge to the R peak of the first / last beat.
    private static let edgeInset: CGFloat = 34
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
        if !messages.isEmpty { Log.write(String(format: "greeting: %d message(s), %.1f s in all", messages.count, total)) }
        startedAt = CACurrentMediaTime()
        let dur = total
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            let before = self.elapsed
            self.elapsed = min(CACurrentMediaTime() - self.startedAt, dur)   // linear on purpose
            for (when, pulse) in self.schedule where when > before && when <= self.elapsed { self.onPulse?(pulse) }
            if self.changes(at: before) || self.changes(at: self.elapsed) { self.needsDisplay = true }
            if self.elapsed >= dur { t.invalidate(); self.timer = nil; return }
            // nothing moves for a while: sleep until it does instead of ticking 60 times a second for nothing
            if let wake = self.stillUntil(self.elapsed) { t.fireDate = Date(timeIntervalSinceNow: wake - self.elapsed) }
        }
        RunLoop.main.add(t, forMode: .common)   // a default-mode timer would freeze while a touch is tracked
        timer = t
    }

    /// Choose the style and work out when each pulse happens, without starting the clock.
    func prepare(_ style: Style) {
        self.style = style
        elapsed = 0
        loggedClear = false
        loggedFlash = false
        let r = bounds.width > 10 ? traceRect(bounds) : Self.nominalTrace
        loggedMug = false
        loggedMessages = false
        schedule = buildSchedule(in: r)
        lines = messages
        slots = Self.messageSlots(style, text: text, messages: lines)
        total = Self.holdTime(style, text: text, messages: lines)
    }

    /// Jump to a moment (for the preview). No timer, no pulses.
    func seek(_ t: CFTimeInterval) {
        elapsed = min(max(t, 0), total)
        needsDisplay = true
    }

    /// Whether the picture can differ from the last frame. (Internal: the preview counts redraws with it.)
    func changes(at t: CFTimeInterval) -> Bool { stillUntil(t) == nil }

    /// If the picture is still at t: when it next moves (the end, if it never does again); nil while it moves.
    /// Still means a line that just sits (and the heads-up once the mug has landed): the timer sleeps through it.
    func stillUntil(_ t: CFTimeInterval) -> CFTimeInterval? {
        if style == .headsUp {
            guard t >= mugStart + 0.6 else { return nil }                                  // sweep, mug hop
            let from = Self.duration(style) + 0.8
            let to = from + Double(Self.overflow(text, style, traceRect(bounds)) / Self.scrollSpeed)
            if to > from && t < from { return from }
            if to > from && t <= to + 1.0 / 30 { return nil }                              // a long line sliding
            return total
        }
        guard let i = slots.lastIndex(where: { $0.start <= t }) else { return nil }
        let s = slots[i]
        let last = i == slots.count - 1
        if t < s.start + 0.8 { return nil }                                                // fade in, heartbeat, nod
        if !last && t > s.start + s.length - Self.fade { return nil }                      // fade out
        if Self.overflow(lines[i], style, traceRect(bounds)) > 0 {
            if t < s.scrollFrom { return s.scrollFrom }
            if t <= s.scrollTo + 1.0 / 30 { return nil }                                   // sliding
        }
        return last ? total : s.start + s.length - Self.fade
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

    /// The first and last R peak. In the defib style the first beat comes after the shock.
    private static func peakSpan(_ style: Style, _ r: NSRect) -> (CGFloat, CGFloat) {
        (style == .defib ? r.minX + r.width * 0.40 : r.minX + edgeInset, r.maxX - edgeInset)
    }

    /// Beats sit evenly between the first and last R peak.
    private func rPeaks(in r: NSRect) -> [CGFloat] {
        let (first, last) = Self.peakSpan(style, r)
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
    private func drawHeart(at c: NSPoint, sweepX: CGFloat, squeeze k: CGFloat, blip: CGFloat = 0) {
        let start = c.x - heartSize * 0.6
        let t = max(0, min(1, (sweepX - start) / (heartSize * 1.2)))
        guard t > 0 else { return }
        var scale: CGFloat = t < 0.55
            ? 0.55 + 0.63 * (t / 0.55)
            : 1.18 - 0.18 * ((t - 0.55) / 0.45)
        // ... and the "dub": a second, smaller beat as the second spike passes
        let d = (sweepX - (c.x + Self.dubDx * k)) / 4.5
        scale += 0.14 * CGFloat(exp(-Double(d * d)))
        scale += blip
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

    /// Everything below is written top-down. The real bar's host is top-down already; any other host is flipped
    /// into that space first, so the picture can never come out upside down.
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
        drawStrip()
    }

    private func drawStrip() {
        let r = traceRect(bounds)
        let sweepX = r.minX + r.width * progress
        let pts = wavePoints(in: r)
        let trace = path(from: pts)
        let peaks = rPeaks(in: r)
        let animating = progress > 0.002 && progress < 0.998

        // 1. hearts behind the trace, so the line visibly runs through them
        if let first = peaks.first, let last = peaks.last {
            let k = squeeze(in: r)
            let b = messageBlip()
            drawHeart(at: NSPoint(x: first, y: r.midY), sweepX: sweepX, squeeze: k, blip: b)
            drawHeart(at: NSPoint(x: last,  y: r.midY), sweepX: sweepX, squeeze: k, blip: b)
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
        drawMessage(in: r)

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
        p.mood = style == .headsUp ? .surprised : .happy      // the heads-up: oh! class soon
        p.outfit = Wardrobe.current
        p.headphones = Wardrobe.headphones
        // the same crouch, spring and landing as the pomodoro hop (0.57 s)
        if t < 0.57 {
            if t < 0.10 { let k = CGFloat(t / 0.10); p.squash = 0.55 * k * k }
            else if t < 0.45 { let a = CGFloat(sin(Double.pi * (t - 0.10) / 0.35)); p.lift = 3.2 * a; p.squash = -0.4 * a }
            else { let k = CGFloat(min((t - 0.45) / 0.12, 1)); p.squash = 0.7 * (1 - k) }
        }
        // then a wave: the arm comes up, swings about three times, and goes down again
        let w0 = 0.55, w1 = 1.85
        if t >= w0 && t < w1 && style != .headsUp {
            let raise = CGFloat(min(1, (t - w0) / 0.2, (w1 - t) / 0.25))
            p.wave = CGPoint(x: raise, y: CGFloat(sin((t - w0) * 2 * Double.pi * 2.3)))
        }
        // a nod as each message comes up: a quick dip and back
        if let s = slots.last(where: { $0.start <= elapsed }) {
            let u = (elapsed - s.start - 0.05) / 0.45
            if u > 0 && u < 1 { p.squash = 0.5 * CGFloat(sin(Double.pi * u)) }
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
        if style == .headsUp {
            if !loggedMessages, elapsed >= Self.duration(style) {             // the sweep has lit the line: it has been seen
                loggedMessages = true
                if let f = onMessagesShown { DispatchQueue.main.async(execute: f) }
            }
            // lit by the sweep like the greeting; a line too wide slides once the sweep is done
            let t0 = Self.duration(style) + 0.8
            let slide = CGFloat((elapsed - t0) * Double(Self.scrollSpeed))
            drawLine(text, in: r, slide: slide) { x in max(0, min(1, (sweepX - x + 30) / 30)) }
            return
        }
        // the greeting makes way for the first message
        let out: CGFloat = slots.first.map { CGFloat(max(0, min(1, ($0.start - elapsed) / Self.fade))) } ?? 1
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
            let a = max(0, min(1, (sweepX - x + 30) / 30)) * timeGate * out
            if a > 0.01 {
                // a colour emoji ignores the text colour's alpha (☀️ even in its halo pass), so it fades with the context's
                let fadeEmoji = out < 1 && Self.isColourEmoji(ch)
                if fadeEmoji { NSGraphicsContext.current?.cgContext.saveGState(); NSGraphicsContext.current?.cgContext.setAlpha(out) }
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
                if fadeEmoji { NSGraphicsContext.current?.cgContext.restoreGState() }
            }
            x += w
        }
    }

    // MARK: - Messages

    /// Drawn in colour whatever the text colour says: emoji proper, and symbols asked to be emoji (U+FE0F, as in ☀️).
    private static func isColourEmoji(_ ch: Character) -> Bool {
        ch.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }
    }

    /// The message whose turn it is, faded in (and out, unless it is the last one), sliding if it is too wide.
    private func drawMessage(in r: NSRect) {
        guard let i = slots.lastIndex(where: { $0.start <= elapsed }) else { return }
        let s = slots[i]
        if !loggedMessages {
            loggedMessages = true
            Log.write("greeting: messages start")
            if let f = onMessagesShown { DispatchQueue.main.async(execute: f) }   // not from inside draw()
        }
        let t = elapsed - s.start
        var a = CGFloat(min(1, t / Self.fade))
        if i < slots.count - 1 { a *= CGFloat(max(0, min(1, (s.length - t) / Self.fade))) }
        guard a > 0.01 else { return }
        let u = s.scrollTo > s.scrollFrom ? (elapsed - s.scrollFrom) / (s.scrollTo - s.scrollFrom) : 1
        let over = Self.overflow(lines[i], style, r)
        drawLine(lines[i], in: r, slide: over * CGFloat(max(0, min(1, u)))) { _ in a }
    }

    /// The hearts' lub-dub as a message comes up.
    private func messageBlip() -> CGFloat {
        guard let s = slots.last(where: { $0.start <= elapsed }) else { return 0 }
        let t = elapsed - s.start
        func bump(_ at: Double) -> CGFloat { CGFloat(exp(-pow((t - at) / 0.06, 2))) }
        return 0.16 * bump(0.08) + 0.10 * bump(0.25)
    }

    /// One line in the lane between the hearts: centred if it fits, otherwise slid `slide` points along (never past
    /// its end), fading out over the last 10 pt at either side. `alpha` gives the brightness at an x (the sweep
    /// lighting the heads-up). The line is drawn WHOLE, not a character at a time, so Arabic joins and runs right to
    /// left; a mostly right-to-left line starts at its right end and slides the other way. The fades are a mask
    /// over the whole line, so colour emoji fade with it.
    private func drawLine(_ line: String, in r: NSRect, slide: CGFloat, alpha: (CGFloat) -> CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let font = Self.lineFont
        let rtl = Self.isRightToLeft(line)
        let (inner, outer) = Self.lane(style, r)
        let w = (line as NSString).size(withAttributes: [.font: font]).width
        let over = max(0, w - inner.width)
        let s = min(max(slide, 0), over)
        let x = over == 0 ? inner.midX - w / 2 : (rtl ? inner.maxX - w + s : inner.minX - s)
        let y = r.midY + font.capHeight / 2 - font.ascender
        let lane = NSRect(x: outer.minX, y: bounds.minY, width: outer.width, height: bounds.height)

        // brightness along the lane: the soft ends times the caller's alpha
        let cols = max(1, Int(lane.width.rounded(.up)))
        var px = [UInt8](repeating: 0, count: cols * 4)
        var any = false
        for i in 0..<cols {
            let cx = lane.minX + CGFloat(i) + 0.5
            let edge = max(0, min(1, (cx - outer.minX) / 10, (outer.maxX - cx) / 10))
            let a = UInt8(max(0, min(1, alpha(cx) * edge)) * 255)
            if a > 2 { any = true }
            px[i * 4 + 3] = a
        }
        guard any, let provider = CGDataProvider(data: Data(px) as CFData),
              let mask = CGImage(width: cols, height: 1, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: cols * 4,
                                 space: CGColorSpaceCreateDeviceRGB(),
                                 bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                 provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return }

        let para = NSMutableParagraphStyle()
        para.baseWritingDirection = rtl ? .rightToLeft : .leftToRight
        let halo = NSMutableAttributedString(string: line, attributes: [
            .font: font, .paragraphStyle: para,
            .strokeColor: NSColor.black.withAlphaComponent(0.9), .strokeWidth: 16])      // positive = outline only
        let ns = line as NSString
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byComposedCharacterSequences) { sub, range, _, _ in
            if let c = sub?.first, Self.isColourEmoji(c) { halo.addAttribute(.strokeColor, value: NSColor.clear, range: range) }
        }
        let face = NSAttributedString(string: line, attributes: [.font: font, .paragraphStyle: para, .foregroundColor: Palette.text])

        g.saveGState()
        g.clip(to: lane)
        g.beginTransparencyLayer(auxiliaryInfo: nil)
        halo.draw(at: NSPoint(x: x, y: y))
        face.draw(at: NSPoint(x: x, y: y))
        g.setBlendMode(.destinationIn)                  // keep the line only as bright as the mask says
        g.draw(mask, in: lane)
        g.endTransparencyLayer()
        g.restoreGState()
    }

    /// Mostly Arabic / Hebrew letters: lay the line out right to left.
    static func isRightToLeft(_ s: String) -> Bool {
        var rtl = 0, ltr = 0
        for u in s.unicodeScalars where u.properties.isAlphabetic {
            switch u.value {
            case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF: rtl += 1
            default: ltr += 1
            }
        }
        return rtl > ltr
    }
}
