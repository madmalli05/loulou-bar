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
//   battery, 5% or less .... CODE BLUE: the fibrillation dies away into a flat line
//                            (asystole), the tile pulses red, "CODE BLUE" flashes
//                            gently, the runtime stays readable
//   mains back in code blue  one-shot defibrillation: "Clear!", a white flash and a big
//                            spike, then sinus rhythm with "ROSC" and a tick for ~3 s
//   mains lost ............. the trace goes flat and the tile flashes OFF GRID
//
// TYPING HEARTBEAT: keystroke(kind) lays a small blip over the trace at the write
// head, shaped by the KIND of key only (letter, space, enter, backspace, digit), so
// her typing reads as a rhythm without being readable; "64 wpm" replaces the
// runtime while she types and goes 3 s after she stops. Code blue, OFF GRID and the
// revive keep their own picture (no blips, the runtime stays).
//
// Same footprint as the text readout it replaces (see preferredWidth): the globe
// bar has overflowed before, so this is not allowed to be wider.
//
// COMPACT (compactWidth, 100 pt): the crowded globe bar's tile, when the Control
// Strip leaves too little room for the greeting, the monitor and the sky at their
// classic widths. Only the trace gets narrower (26 pt instead of 58, its columns
// with it) and sweeps more slowly (20 pt/s instead of 38) so it still holds more
// than one beat at 62 bpm; every readout keeps its font, its size and its place
// beside the trace, and CODE BLUE goes on two lines over the narrow trace. Set
// `compact` before the view is on screen. The 132 pt picture is unchanged.
//
// Animation budget: it only runs while the bar is on screen (paused otherwise),
// at 60 fps, drawing ~100 line segments (~0.3 ms a frame, a few % of a core).
// Everything moves by the clock (step(dt) with the real time since the last
// frame), never by counting frames. `step(dt)` is pure so the preview can
// simulate any amount of time without a clock.
//
// NSButton subclass because custom NSViews never receive Touch Bar taps, and the
// draw is orientation-proof like every other view (the real bar is top-down).
// ===========================================================================

final class PowerMonitorView: NSButton {

    /// Never wider than the text it replaces ("🔋 62% · 3h12m" at 15pt). tools/preview/power.swift measures it.
    static let preferredWidth: CGFloat = 132
    /// The compact tile on a crowded globe bar (`compact`): every readout still fits whole (tools/preview/power.swift).
    static let compactWidth: CGFloat = 100

    /// The trace's shape: the classic 132 pt tile's, or the compact one's. The gap and the hot run cover the same
    /// time in both (gapCols / speed, hotCols / speed); the compact trace shows ~1.1 s, more than a beat at 62 bpm.
    struct TraceGeometry: Equatable {
        let width: CGFloat           // points
        let speed: CGFloat           // points per second the write head travels
        let gapCols: Int             // erased columns ahead of the head
        let hotCols: Int             // the freshest columns, drawn hotter
        /// Half-point columns: crisp on a 2x display. Column c is drawn at x = traceX0 + c / 2.
        var cols: Int { Int(width * 2) }
        static let classic = TraceGeometry(width: 58, speed: 38, gapCols: 14, hotCols: 22)
        static let compact = TraceGeometry(width: 26, speed: 20, gapCols: 8, hotCols: 12)
    }

    /// The compact tile (compactWidth wide): a narrower, slower trace, the same readouts. Set it before the view is on
    /// screen; changing it starts the trace afresh (a flat line, then the rhythm sweeps in).
    var compact = false {
        didSet {
            guard compact != oldValue else { return }
            geometry = compact ? .compact : .classic
            buf = [Float](repeating: 0, count: geometry.cols)
            spikes = [Bool](repeating: false, count: geometry.cols)
            head = 0
            colAccum = 0
            needsDisplay = true
        }
    }
    private(set) var geometry = TraceGeometry.classic

    var power = PowerState(percent: 100, onAC: true, charging: false, minutesRemaining: nil) {
        didSet {
            // mains came back during code blue: shock her back, but only if she saw the code blue
            // (a flip while the bar was closed just shows the charging monitor, like OFF GRID)
            if Self.isCodeBlue(oldValue) && !Self.isCodeBlue(power) {
                codeBlueSince = nil
                if power.onAC && codeBlueSeen { reviveStart = time; log("code blue: mains back, revive: Clear!") }
                else { log("code blue: over at \(power.percent)%\(power.onAC ? ", mains back off screen: no revive" : "")") }
            }
            // a loose plug: unplugged again mid-revive, so the battery's own picture (OFF GRID, code blue) takes over
            if reviveStart != nil && !power.onAC { reviveStart = nil; log("code blue: mains lost again, revive stopped") }
            needsDisplay = true
        }
    }

    /// Run only while the bar is on screen. Pausing also forgets what only made sense on screen.
    var paused = true {
        didSet {
            if paused {
                if reviveStart != nil { log("code blue: bar closed, revive stopped") }
                codeBlueSeen = false; reviveStart = nil; endTyping()
            }
            updateTimer()
        }
    }

    /// Transitions only (the real bar cannot be screenshotted: the log is how we see it). The preview captures it.
    var log: (String) -> Void = { Log.write($0) }

    /// What kind of key she pressed: never which key.
    enum Keystroke { case letter, space, enter, backspace, digit }

    /// The monitor's own clock, in seconds of running time. Advanced by step(dt).
    private(set) var time: Double = 0
    private var alarmUntil: Double = -1
    private var timer: Timer?
    private var lastTick: CFTimeInterval = 0

    // MARK: Trace buffer (geometry: 58 pt at 38 pt/s, 14 erased columns ahead of the head, 116 half-point columns)
    private var traceW: CGFloat { geometry.width }
    private var speed: CGFloat { geometry.speed }
    private var gapCols: Int { geometry.gapCols }
    private var cols: Int { buf.count }
    private var buf = [Float](repeating: 0, count: TraceGeometry.classic.cols)
    private var spikes = [Bool](repeating: false, count: TraceGeometry.classic.cols)
    private var head = 0
    private var colAccum = 0.0
    private var beatClock = 0.0
    private var fibIndex = 0
    /// Added to the next columns as they are written: the shock spike, typing blips.
    private var overlay: [Float] = []

    // MARK: Code blue
    static let fibFade: Double = 3.0             // seconds for the fibrillation to die away to a flat line
    static let clearLength: Double = 2.0         // "Clear!" charging, before the shock
    static let roscLength: Double = 3.2          // "ROSC" after the shock
    private var codeBlueSince: Double?
    private var codeBlueSeen = false
    private var reviveStart: Double?

    // MARK: Typing
    static let typingHold: Double = 3.0          // the wpm readout stays this long after the last key
    private var pendingKeys: [Keystroke] = []
    private var keyTimes: [Double] = []
    private var burstKeys = 0
    private var shownWPM = 0
    private var wpmAt = -1.0

    // MARK: For previews
    /// Record every piece of text (and the readout's little pictures) each draw puts on the tile, in textDrawn.
    var recordsText = false
    /// What the last draw wrote, and where (the view's top-down points): only while recordsText is on.
    private(set) var textDrawn: [(text: String, rect: NSRect)] = []
    /// The trace's columns and where they are drawn, for the harness (the buffer follows the trace's width).
    var traceColumns: Int { cols }
    var traceRange: ClosedRange<CGFloat> { traceX0...(traceX0 + traceW) }
    /// Where the readout (the numbers, the runtime, the wpm, ROSC) starts.
    var readoutX: CGFloat { traceX0 + traceW + 7 }

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }

    /// Built with `PowerMonitorView()`: init(frame:) does all the setup (see AnatomyView for why).
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        // it takes no taps of its own, but is wired like every view on the bar (tapViewWiringProblem in Moments.swift
        // proves the setup ran): a tap is a no-op here, not an unwired system button press
        target = self
        action = #selector(tapped)
    }

    required init?(coder: NSCoder) { fatalError("PowerMonitorView is made in code") }

    convenience init() {
        self.init(frame: .zero)
    }

    @objc private func tapped() {}

    deinit { timer?.invalidate() }

    // MARK: - Clock

    /// 60 fps while the globe bar is on screen; paused = no timer at all.
    private func updateTimer() {
        timer?.invalidate(); timer = nil
        guard !paused else { return }
        lastTick = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.timerFires += 1
            let now = CACurrentMediaTime()
            self.step(min(now - self.lastTick, 0.25))        // a long stall must not fast-forward the sweep
            self.lastTick = now
        }
        RunLoop.main.add(t, forMode: .common)               // keeps sweeping while a touch is being tracked
        timer = t
    }

    /// For previews: the running timer's interval (nil = no timer), and how many times it has fired.
    var frameInterval: TimeInterval? { timer?.timeInterval }
    private(set) var timerFires = 0

    /// Mains just dropped: flash OFF GRID for a few seconds, with the trace gone flat.
    func offGrid() { alarmUntil = time + Self.alarmLength; overlay.removeAll() }
    static let alarmLength: Double = 4.5
    private var alarming: Bool { time < alarmUntil }

    private static func isCodeBlue(_ p: PowerState) -> Bool { !p.onAC && p.percent <= 5 }
    private var reviving: Double? { reviveStart.map { time - $0 } }

    /// A key went down. Nothing is drawn here: blips are laid onto the trace at the next frame, and while
    /// the bar is not on screen typing costs nothing at all.
    func keystroke(_ k: Keystroke) {
        guard !paused else { return }
        if keyTimes.last.map({ time - $0 >= Self.typingHold }) ?? true { burstKeys = 0; wpmAt = -1 }
        if pendingKeys.count < 4 { pendingKeys.append(k) }   // key repeat must not pile up behind the head
        keyTimes.append(time)
        burstKeys += 1
    }

    private var typing: Bool { keyTimes.last.map { time - $0 < Self.typingHold } ?? false }
    /// The rate the readout shows, or nil when she is not typing (or has pressed only a key or two).
    var typingWPM: Int? { typing && shownWPM > 0 ? shownWPM : nil }

    private func endTyping() {
        if burstKeys > 0 { log("typing: \(burstKeys) keys, \(shownWPM) wpm") }
        pendingKeys.removeAll(); keyTimes.removeAll(); burstKeys = 0; shownWPM = 0
    }

    /// Advance the monitor by `dt` seconds (pure: no clock, no drawing beyond needsDisplay).
    func step(_ dt: Double) {
        let before = reviving
        time += dt
        if Self.isCodeBlue(power) {
            if codeBlueSince == nil { codeBlueSince = time; log("code blue: \(power.percent)%, unplugged") }
            codeBlueSeen = true
        }
        if let rt = reviving, let b = before {
            if b < Self.clearLength && rt >= Self.clearLength { shock() }
            if rt >= Self.clearLength + Self.roscLength { reviveStart = nil; log("code blue: ROSC over, charging") }
        }
        stepTyping()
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

    private enum Kind { case sinus, paced, tachy, arrest }
    private struct Rhythm { var bpm: Double; var kind: Kind; var color: NSColor }

    private func rhythm() -> Rhythm {
        let p = power.percent
        if let rt = reviving {             // flat until the shock, then her own sinus rhythm
            return rt < Self.clearLength ? Rhythm(bpm: 0, kind: .arrest, color: Palette.bad)
                                         : Rhythm(bpm: 62, kind: .sinus, color: Palette.good)
        }
        if power.onAC {
            return power.charging ? Rhythm(bpm: 74, kind: .paced, color: Palette.good)
                                  : Rhythm(bpm: 62, kind: .sinus, color: Palette.good)
        }
        switch p {
        case 35...:  return Rhythm(bpm: 62 + Double(100 - p) * 0.5, kind: .sinus, color: Palette.good)
        case 15..<35: return Rhythm(bpm: 94 + Double(35 - p) * 1.3, kind: .sinus, color: Palette.warn)
        case 6..<15: return Rhythm(bpm: 120 + Double(15 - p) * 2.5, kind: .tachy, color: Palette.bad)
        default:     return Rhythm(bpm: 0, kind: .arrest, color: Palette.bad)       // code blue
        }
    }

    /// The defibrillator fires: one huge up-and-down artefact, then the first beat comes about half a second later.
    private func shock() {
        overlay = [0.35, 1.05, 1.6, 0.7, -0.6, -1.5, -0.9, -0.35, 0.12, 0.05]
        beatClock = -0.25
        log("code blue: shock")
    }

    /// Typing blips, by kind of key, as column heights (half a point each). Small next to a heartbeat (R is 1.0),
    /// except enter, which is a big beat.
    private static func blip(_ k: Keystroke) -> [Float] {
        switch k {
        case .letter:    return [-0.08, 0.42, -0.16, 0]                           // a small QRS
        case .space:     return [0.08, 0.18, 0.26, 0.28, 0.22, 0.12, 0]            // a small P wave
        case .enter:     return [-0.14, 0.45, 0.92, 0.40, -0.38, -0.12, 0]         // a big beat
        case .backspace: return [0.08, -0.42, 0.16, 0]                            // the QRS upside down
        case .digit:     return [0.85, 0]                                         // a narrow spike, taller than a letter
        }
    }

    /// Lay this frame's keys onto the trace (one after another, never stacked) and keep the wpm current.
    private func stepTyping() {
        if !pendingKeys.isEmpty {
            // no blips over OFF GRID, code blue or the defibrillator: a flat line has to stay flat
            if !alarming && reviving == nil && !Self.isCodeBlue(power) {
                for k in pendingKeys where overlay.count < 24 { overlay += Self.blip(k) }
            }
            pendingKeys.removeAll()
        }
        guard !keyTimes.isEmpty else { return }
        if !typing { endTyping(); return }
        keyTimes.removeAll { time - $0 > 10 }
        if time - wpmAt >= 0.5 {                            // a number that changes every frame cannot be read
            // from the spacing of her last 10 s of keys, so it is right from the first word instead of creeping up;
            // a stray key (space to pause a video) is not typing and shows no rate
            if keyTimes.count >= 5, let first = keyTimes.first, let last = keyTimes.last, last > first {
                shownWPM = min(199, Int((Double(keyTimes.count - 1) / (last - first) * 12).rounded()))   // 5 keys a word
            } else { shownWPM = 0 }
            wpmAt = time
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
            case .arrest:
                // the fibrillation it had dies away into a flat line (asystole)
                let fade = codeBlueSince.map { max(0, 1 - (time - $0) / Self.fibFade) } ?? 0
                if fade > 0 {
                    fibIndex += 1
                    let i = Double(fibIndex)
                    // coarse, irregular waves (ventricular fibrillation), not noise: ~3.5pt wavelength, wandering height
                    v = Float(fade) * Float(0.80 * sin(i * 0.80) * (0.55 + 0.45 * sin(i * 0.071)) + 0.22 * sin(i * 2.1 + 1))
                }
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
        if !overlay.isEmpty { v += overlay.removeFirst() }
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

    /// A piece of text (or a readout's picture) just drawn, for previews. Scaled about `c` when the draw was.
    private func noteText(_ s: String, at p: NSPoint, font: NSFont? = nil, size: NSSize? = nil, scale: CGFloat = 1, about c: NSPoint = .zero) {
        guard recordsText else { return }
        let sz = size ?? (s as NSString).size(withAttributes: [.font: font ?? NSFont.systemFont(ofSize: 10)])
        var r = NSRect(origin: p, size: sz)
        if scale != 1 {
            r = NSRect(x: c.x + (r.minX - c.x) * scale, y: c.y + (r.minY - c.y) * scale, width: r.width * scale, height: r.height * scale)
        }
        textDrawn.append((s, r))
    }

    private func drawMonitor() {
        if recordsText { textDrawn.removeAll(keepingCapacity: true) }
        let r = rhythm()
        let flashOn = alarming && Int((alarmUntil - time) * 5) % 2 == 0           // flashes 2.5 times a second
        let tile = bounds.insetBy(dx: 0.5, dy: 1.5)
        let tilePath = NSBezierPath(roundedRect: tile, xRadius: 7, yRadius: 7)
        // code blue breathes slowly (0.8 Hz: an alarm she notices, not a strobe)
        let codeBlue = !alarming && reviving == nil && Self.isCodeBlue(power)
        let breath = CGFloat(0.5 - 0.5 * cos(2 * Double.pi * time * 0.8))

        // the tile
        if flashOn {
            Palette.bad.withAlphaComponent(0.95).setFill()
        } else if codeBlue {
            Palette.bad.withAlphaComponent(0.10 + 0.24 * breath).setFill()
        } else {
            NSColor.white.withAlphaComponent(0.07).setFill()
        }
        tilePath.fill()
        (alarming ? Palette.bad : r.color).withAlphaComponent(alarming ? 0.9 : codeBlue ? 0.5 + 0.5 * breath : 0.42).setStroke()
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
            noteText("OFF GRID", at: NSPoint(x: x, y: bounds.midY + font.capHeight / 2 - font.ascender), font: font)
            return
        }

        drawTrace(color: r.color, hidden: false)

        if let rt = reviving {
            if rt < Self.clearLength { drawClear(rt); return }
            drawROSC(rt - Self.clearLength)
            drawFlash(rt - Self.clearLength)
            return
        }
        if codeBlue {
            let font = NSFont.systemFont(ofSize: 9, weight: .heavy)
            if compact {
                // the narrow trace: "CODE" over "BLUE", each centred on it, at the same size
                for (i, word) in ["CODE", "BLUE"].enumerated() {
                    let t = word as NSString
                    let w = t.size(withAttributes: [.font: font]).width
                    let baseline = i == 0 ? bounds.midY - 1.5 : bounds.midY + font.capHeight + 1.5
                    let p = NSPoint(x: traceX0 + traceW / 2 - w / 2, y: baseline - font.ascender)
                    t.draw(at: p, withAttributes: [.font: font, .strokeColor: NSColor.black.withAlphaComponent(0.85), .strokeWidth: 14])
                    t.draw(at: p, withAttributes: [.font: font, .foregroundColor: NSColor.white.withAlphaComponent(0.45 + 0.55 * breath)])
                    noteText(word, at: p, font: font)
                }
            } else {
                let t = "CODE BLUE" as NSString
                let w = t.size(withAttributes: [.font: font]).width
                let p = NSPoint(x: traceX0 + traceW / 2 - w / 2, y: bounds.midY + font.capHeight / 2 - font.ascender)
                t.draw(at: p, withAttributes: [.font: font, .strokeColor: NSColor.black.withAlphaComponent(0.85), .strokeWidth: 14])
                t.draw(at: p, withAttributes: [.font: font, .foregroundColor: NSColor.white.withAlphaComponent(0.45 + 0.55 * breath)])
                noteText("CODE BLUE", at: p, font: font)
            }
        }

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
        noteText(pct as String, at: NSPoint(x: x0, y: 0.5), font: big)
        noteText("%", at: NSPoint(x: x0 + pw + 0.5, y: 5.0), font: NSFont.systemFont(ofSize: 9, weight: .semibold))
        if typingWPM != nil && !codeBlue { drawWPM(x0); return }       // in code blue the runtime matters more
        let small = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        let line2: String
        if power.onAC { line2 = power.charging ? "charging" : "on mains" }
        else if let m = power.minutesRemaining, m > 0 { line2 = String(format: "%dh%02dm", m / 60, m % 60) }
        else { line2 = "on battery" }
        (line2 as NSString).draw(at: NSPoint(x: x0, y: 15.9), withAttributes: [.font: small, .foregroundColor: Palette.text])
        noteText(line2, at: NSPoint(x: x0, y: 15.9), font: small)
    }

    private var traceX0: CGFloat { 6 }

    /// "⌨ 64 wpm" in place of the runtime: a little keyboard (outline, two rows of keys, a space bar) and the rate.
    private func drawWPM(_ x0: CGFloat) {
        let kb = NSRect(x: x0 + 0.5, y: 18.5, width: 11, height: 7.5)
        let outline = NSBezierPath(roundedRect: kb, xRadius: 1.6, yRadius: 1.6)
        outline.lineWidth = 1
        Palette.text.withAlphaComponent(0.85).setStroke()
        outline.stroke()
        Palette.text.setFill()
        for row in 0..<2 {
            for col in 0..<4 {
                NSRect(x: kb.minX + 1.7 + CGFloat(col) * 2.1, y: kb.minY + 1.5 + CGFloat(row) * 1.8, width: 1.2, height: 1.1).fill()
            }
        }
        NSRect(x: kb.minX + 3, y: kb.maxY - 2.2, width: 5, height: 1.0).fill()
        let font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        ("\(shownWPM) wpm" as NSString).draw(at: NSPoint(x: kb.maxX + 3, y: 16.3),
                                             withAttributes: [.font: font, .foregroundColor: Palette.text])
        noteText("⌨", at: NSPoint(x: kb.minX - 0.5, y: kb.minY - 0.5), size: NSSize(width: kb.width + 1, height: kb.height + 1))   // with its stroke
        noteText("\(shownWPM) wpm", at: NSPoint(x: kb.maxX + 3, y: 16.3), font: font)
    }

    /// "⚡ Clear!" across the tile while the paddles charge: the greeting defibrillator's look (white to amber,
    /// pulsing faster as the charge builds, a black halo so the trace never costs legibility).
    private func drawClear(_ rt: Double) {
        let charge = CGFloat(rt / Self.clearLength)
        let fade = CGFloat(min(1, rt / 0.25))
        let beat = 1 + 0.07 * CGFloat(sin(rt * (6 + 14 * Double(charge))))
        let amber = NSColor(srgbRed: 1.0, green: 0.78, blue: 0.20, alpha: 1)
        let color = NSColor.white.blended(withFraction: charge, of: amber) ?? .white
        let font = NSFont.systemFont(ofSize: 15, weight: .heavy)
        let boltFont = NSFont.systemFont(ofSize: 13)
        let word = "Clear!" as NSString, bolt = "⚡" as NSString
        let ww = word.size(withAttributes: [.font: font]).width
        let bw = bolt.size(withAttributes: [.font: boltFont]).width
        let mid = NSPoint(x: bounds.midX, y: bounds.midY)
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.translateBy(x: mid.x, y: mid.y); g.scaleBy(x: beat, y: beat); g.translateBy(x: -mid.x, y: -mid.y)
        let x = mid.x - (bw + 5 + ww) / 2
        bolt.draw(at: NSPoint(x: x, y: mid.y + boltFont.capHeight / 2 - boltFont.ascender),
                  withAttributes: [.font: boltFont, .foregroundColor: NSColor.white.withAlphaComponent(fade)])
        let y = mid.y + font.capHeight / 2 - font.ascender
        word.draw(at: NSPoint(x: x + bw + 5, y: y), withAttributes: [
            .font: font, .strokeColor: NSColor.black.withAlphaComponent(0.9 * fade), .strokeWidth: 16])
        word.draw(at: NSPoint(x: x + bw + 5, y: y), withAttributes: [.font: font, .foregroundColor: color.withAlphaComponent(fade)])
        g.restoreGState()
        noteText("⚡", at: NSPoint(x: x, y: mid.y + boltFont.capHeight / 2 - boltFont.ascender), font: boltFont, scale: beat, about: mid)
        noteText("Clear!", at: NSPoint(x: x + bw + 5, y: y), font: font, scale: beat, about: mid)
    }

    /// Return of spontaneous circulation: a green tick and "ROSC" where the numbers go.
    private func drawROSC(_ ts: Double) {
        let a = CGFloat(min(1, max(0, (ts - 0.25) / 0.3), max(0, (Self.roscLength - ts) / 0.4)))
        guard a > 0 else { return }
        let x0 = traceX0 + traceW + 7
        let tick = NSBezierPath()
        tick.move(to: NSPoint(x: x0 + 1, y: 15.5)); tick.line(to: NSPoint(x: x0 + 5, y: 19.5)); tick.line(to: NSPoint(x: x0 + 12, y: 10.5))
        tick.lineWidth = 2.6; tick.lineCapStyle = .round; tick.lineJoinStyle = .round
        Palette.good.withAlphaComponent(a).setStroke()
        tick.stroke()
        let font = NSFont.systemFont(ofSize: 14, weight: .heavy)
        ("ROSC" as NSString).draw(at: NSPoint(x: x0 + 16, y: bounds.midY + font.capHeight / 2 - font.ascender),
                                  withAttributes: [.font: font, .foregroundColor: Palette.good.withAlphaComponent(a)])
        noteText("✓", at: NSPoint(x: x0 - 0.3, y: 9.2), size: NSSize(width: 13.6, height: 11.6))         // the tick, with its round caps
        noteText("ROSC", at: NSPoint(x: x0 + 16, y: bounds.midY + font.capHeight / 2 - font.ascender), font: font)
    }

    /// The white flash that snaps on at the shock and drains away (the greeting defibrillator's curve).
    private func drawFlash(_ ts: Double) {
        guard ts < 0.6 else { return }
        let a: CGFloat = ts < 0.05 ? CGFloat(ts / 0.05) : CGFloat(pow(1 - (ts - 0.05) / 0.55, 1.8))
        NSColor.white.withAlphaComponent(a).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 1.5), xRadius: 7, yRadius: 7).fill()
    }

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
            if k >= n - geometry.hotCols {                      // the freshest ~11pt (classic) run hotter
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
