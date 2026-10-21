import Cocoa

// ===========================================================================
// PowerMonitorView -- the battery as a patient monitor.
//
// A tiny bedside monitor: an ECG trace sweeping across a window (the write head
// leaves a short erased gap in front of it, like the real thing) and the number
// beside it. The RHYTHM is the battery:
//
//   on mains, full ......... calm sinus rhythm, 62 bpm, green
//   on mains, charging ..... PACED rhythm: a pacing spike before each beat, in blue
//                            (a machine is keeping it going, which it is)
//   battery, healthy ....... sinus rhythm, a little faster as it drains
//   battery, 15-34% ........ tachycardia, amber
//   battery, under 15% ..... fast, wide, ST elevation, red
//   battery, 5% or less .... fibrillation, red
//   mains lost ............. the trace goes flat and the tile flashes OFF GRID
//
// Same footprint as the text readout it replaces (see preferredWidth): the globe
// bar has overflowed before, so this is not allowed to be wider.
//
// Animation budget: it only runs while the bar is on screen (paused otherwise),
// at 30 fps, drawing ~60 line segments. `step(dt)` is pure so the preview can
// simulate any amount of time without a clock.
//
// NSButton subclass because custom NSViews never receive Touch Bar taps, and the
// draw is orientation-proof like every other view (the real bar is top-down).
// ===========================================================================

final class PowerMonitorView: NSButton {

    /// Never wider than the text it replaces ("🔋 62% · 3h12m" at 15pt). tools/preview/power.swift measures it.
    static let preferredWidth: CGFloat = 132

    var power = PowerState(percent: 100, onAC: true, charging: false, minutesRemaining: nil) {
        didSet { needsDisplay = true }
    }

    /// Run only while the bar is on screen.
    var paused = true { didSet { updateTimer() } }

    /// The monitor's own clock, in seconds of running time. Advanced by step(dt).
    private(set) var time: Double = 0
    private var alarmUntil: Double = -1
    private var timer: Timer?
    private var lastTick: CFTimeInterval = 0

    // MARK: Trace buffer
    private let traceW: CGFloat = 58            // points
    private let speed: CGFloat = 38             // points per second the write head travels
    private let gapCols = 14                    // erased columns ahead of the head
    private let cols = 116                      // half-point columns: crisp on a 2x display
    private var buf = [Float](repeating: 0, count: 116)
    private var spikes = [Bool](repeating: false, count: 116)
    private var head = 0
    private var colAccum = 0.0
    private var beatClock = 0.0
    private var fibIndex = 0

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }

    convenience init() {
        self.init(frame: .zero)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
    }

    deinit { timer?.invalidate() }

    // MARK: - Clock

    private func updateTimer() {
        timer?.invalidate(); timer = nil
        guard !paused else { return }
        lastTick = CACurrentMediaTime()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = CACurrentMediaTime()
            self.step(min(now - self.lastTick, 0.25))        // a long stall must not fast-forward the sweep
            self.lastTick = now
        }
    }

    /// Mains just dropped: flash OFF GRID for a few seconds, with the trace gone flat.
    func offGrid() { alarmUntil = time + Self.alarmLength }
    static let alarmLength: Double = 4.5
    private var alarming: Bool { time < alarmUntil }

    /// Advance the monitor by `dt` seconds (pure: no clock, no drawing beyond needsDisplay).
    func step(_ dt: Double) {
        time += dt
        let r = rhythm()
        let colDt = 1.0 / Double(speed * 2)
        colAccum += dt
        while colAccum >= colDt {
            colAccum -= colDt
            writeColumn(r, colDt)
        }
        needsDisplay = true
    }

    // MARK: - Rhythm

    private enum Kind { case sinus, paced, tachy, dying }
    private struct Rhythm { var bpm: Double; var kind: Kind; var color: NSColor }

    private func rhythm() -> Rhythm {
        let p = power.percent
        if power.onAC {
            return power.charging ? Rhythm(bpm: 74, kind: .paced, color: Palette.good)
                                  : Rhythm(bpm: 62, kind: .sinus, color: Palette.good)
        }
        switch p {
        case 35...:  return Rhythm(bpm: 62 + Double(100 - p) * 0.5, kind: .sinus, color: Palette.good)
        case 15..<35: return Rhythm(bpm: 94 + Double(35 - p) * 1.3, kind: .sinus, color: Palette.warn)
        case 6..<15: return Rhythm(bpm: 120 + Double(15 - p) * 2.5, kind: .tachy, color: Palette.bad)
        default:     return Rhythm(bpm: 150, kind: .dying, color: Palette.bad)
        }
    }

    /// One beat, as (seconds into the beat, height). R is 1.0.
    private static let sinusBeat: [(Double, Float)] = [
        (0.00, 0), (0.05, 0), (0.09, 0.16), (0.13, 0), (0.19, 0), (0.205, -0.12),
        (0.235, 1.0), (0.265, -0.30), (0.29, 0), (0.34, 0), (0.43, 0.26), (0.52, 0), (1.0, 0)
    ]
    /// Fast and wide, with the ST segment lifted: the look of a rhythm in trouble.
    private static let tachyBeat: [(Double, Float)] = [
        (0.00, 0), (0.04, 0), (0.07, 0.10), (0.10, 0), (0.17, 0), (0.185, -0.10),
        (0.22, 0.95), (0.27, -0.25), (0.31, 0.24), (0.42, 0.32), (0.50, 0), (1.0, 0)
    ]

    private func sample(_ table: [(Double, Float)], _ t: Double) -> Float {
        guard t > table[0].0 else { return table[0].1 }
        for i in 1..<table.count where t <= table[i].0 {
            let a = table[i - 1], b = table[i]
            let u = Float((t - a.0) / (b.0 - a.0))
            return a.1 + (b.1 - a.1) * u
        }
        return 0
    }

    private func writeColumn(_ r: Rhythm, _ colDt: Double) {
        var v: Float = 0
        var spike = false
        if !alarming {
            switch r.kind {
            case .dying:
                fibIndex += 1
                let i = Double(fibIndex)
                // coarse, irregular waves (ventricular fibrillation), not noise: ~3.5pt wavelength, wandering height
                v = Float(0.80 * sin(i * 0.80) * (0.55 + 0.45 * sin(i * 0.071)) + 0.22 * sin(i * 2.1 + 1))
            case .sinus, .paced, .tachy:
                let period = 60 / r.bpm
                let sc = min(1, period / 0.62)            // squeeze the beat when the rate is high
                beatClock += colDt
                if beatClock >= period { beatClock -= period }
                v = sample(r.kind == .tachy ? Self.tachyBeat : Self.sinusBeat, beatClock / sc)
                if r.kind == .paced {
                    let at = 0.195 * sc
                    spike = beatClock >= at && beatClock - colDt < at
                }
            }
        }
        buf[head] = v
        spikes[head] = spike
        head = (head + 1) % cols
    }

    // MARK: - Draw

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
        drawMonitor()
    }

    private func drawMonitor() {
        let r = rhythm()
        let flashOn = alarming && Int((alarmUntil - time) * 5) % 2 == 0           // flashes 2.5 times a second
        let tile = bounds.insetBy(dx: 0.5, dy: 1.5)
        let tilePath = NSBezierPath(roundedRect: tile, xRadius: 7, yRadius: 7)

        // the tile
        if flashOn {
            Palette.bad.withAlphaComponent(0.95).setFill()
        } else {
            NSColor.white.withAlphaComponent(0.07).setFill()
        }
        tilePath.fill()
        (alarming ? Palette.bad : r.color).withAlphaComponent(alarming ? 0.9 : 0.42).setStroke()
        tilePath.lineWidth = 1
        tilePath.stroke()

        if alarming {
            drawTrace(color: Palette.bad, hidden: flashOn)
            let font = NSFont.systemFont(ofSize: 11, weight: .heavy)
            let t = "OFF GRID" as NSString
            let w = t.size(withAttributes: [.font: font]).width
            // sits on the right half, clear of the (flat) trace
            let x = traceX0 + traceW + (bounds.width - traceX0 - traceW - w) / 2 - 1
            t.draw(at: NSPoint(x: x, y: bounds.midY + font.capHeight / 2 - font.ascender),
                   withAttributes: [.font: font, .foregroundColor: flashOn ? NSColor.white : Palette.bad])
            return
        }

        drawTrace(color: r.color, hidden: false)

        // the numbers
        let numColor: NSColor = power.onAC ? Palette.good : (power.percent < 15 ? Palette.bad : (power.percent < 35 ? Palette.warn : Palette.text))
        let x0 = traceX0 + traceW + 7
        let big = NSFont.monospacedDigitSystemFont(ofSize: 16, weight: .bold)
        let pct = "\(power.percent)" as NSString
        let pw = pct.size(withAttributes: [.font: big]).width
        pct.draw(at: NSPoint(x: x0, y: 0.5), withAttributes: [.font: big, .foregroundColor: numColor])
        ("%" as NSString).draw(at: NSPoint(x: x0 + pw + 0.5, y: 5.0),
                               withAttributes: [.font: NSFont.systemFont(ofSize: 9, weight: .semibold),
                                                .foregroundColor: numColor.withAlphaComponent(0.8)])
        let small = NSFont.systemFont(ofSize: 10, weight: .medium)
        let line2: String
        if power.onAC { line2 = power.charging ? "charging" : "on mains" }
        else if let m = power.minutesRemaining, m > 0 { line2 = String(format: "%dh%02dm", m / 60, m % 60) }
        else { line2 = "on battery" }
        (line2 as NSString).draw(at: NSPoint(x: x0, y: 16.3), withAttributes: [.font: small, .foregroundColor: NSColor.white.withAlphaComponent(0.72)])
    }

    private var traceX0: CGFloat { 6 }

    /// The sweeping trace: oldest data first, ending at the write head, with the erased gap ahead of it.
    private func drawTrace(color: NSColor, hidden: Bool) {
        guard !hidden else { return }
        let mid = bounds.midY
        let amp: CGFloat = 8.8
        func pt(_ c: Int) -> NSPoint {
            NSPoint(x: traceX0 + CGFloat(c) / 2, y: mid - CGFloat(buf[c]) * amp)
        }
        let n = cols - gapCols
        let glow = NSBezierPath(), core = NSBezierPath(), hot = NSBezierPath()
        var started = false
        var hotStarted = false
        for k in 0..<n {
            let c = (head + gapCols + k) % cols
            let p = pt(c)
            if c == 0 || !started { glow.move(to: p); core.move(to: p); started = true } else { glow.line(to: p); core.line(to: p) }
            if k >= n - 22 {                                    // the freshest ~11pt run hotter
                if !hotStarted || c == 0 { hot.move(to: p); hotStarted = true } else { hot.line(to: p) }
            }
        }
        for (path, w, a) in [(glow, CGFloat(3.6), CGFloat(0.20)), (core, CGFloat(1.3), CGFloat(0.9)), (hot, CGFloat(1.9), CGFloat(1.0))] {
            path.lineJoinStyle = .round; path.lineCapStyle = .round
            path.lineWidth = w
            color.withAlphaComponent(a).setStroke()
            path.stroke()
        }
        // pacing spikes (only the ones still on screen)
        let blue = NSColor(srgbRed: 0.62, green: 0.84, blue: 1.0, alpha: 1)
        blue.setStroke()
        for k in 0..<n {
            let c = (head + gapCols + k) % cols
            guard spikes[c] else { continue }
            let x = traceX0 + CGFloat(c) / 2
            let s = NSBezierPath()
            s.move(to: NSPoint(x: x, y: mid - 9.5)); s.line(to: NSPoint(x: x, y: mid + 6))
            s.lineWidth = 0.9; s.lineCapStyle = .round
            s.stroke()
        }
        // the write head
        let hc = (head + cols - 1) % cols
        let hp = pt(hc)
        color.withAlphaComponent(0.35).setFill()
        NSBezierPath(ovalIn: NSRect(x: hp.x - 3, y: hp.y - 3, width: 6, height: 6)).fill()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: hp.x - 1.3, y: hp.y - 1.3, width: 2.6, height: 2.6)).fill()
    }
}
