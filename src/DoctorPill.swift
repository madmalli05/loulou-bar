import Cocoa

// ===========================================================================
// DoctorDirector -- decides what the doctor is doing and when to redraw.
// DoctorPill     -- the NSButton in the Control Strip that shows her.
//
// The pill is ALWAYS on screen, even with our bar closed, so unlike the mascot
// in the pomodoro bar there is no 30fps loop here: a tick is scheduled only as
// often as the current activity needs (a walk 10x a second, reading 5x, asleep
// 4x) and nothing runs at all while paused (display asleep).
//
// Two ways to direct her:
//   .reel   a fixed loop through every activity, for testing (--doctor-reel)
//   .live   chosen from what is happening (focus, break, wake...) -- later
//
// The clock and the scheduler are injectable so the preview can run minutes of
// her day in an instant and count the redraws.
// ===========================================================================

final class DoctorDirector {

    struct Segment {
        var activity: DoctorActivity
        var seconds: Double
        var from: CGFloat
        var to: CGFloat
        var facing: CGFloat = 1
        var day: DayPart = .afternoon
        var coffee = true
        var name: String { "\(activity)" + (activity == .wallSit ? (coffee ? " (coffee)" : " (resting)") : "") + " [\(day)]" }
    }

    /// Every activity once, about 55 seconds, then round again. Positions are in the 66pt-wide room.
    static let reel: [Segment] = [
        Segment(activity: .wave,    seconds: 3.4,  from: 33,   to: 33,   day: .morning),
        Segment(activity: .walk,    seconds: 2.6,  from: 22,   to: 46,   facing: 1),
        Segment(activity: .walk,    seconds: 3.4,  from: 46,   to: 14,   facing: -1),
        Segment(activity: .stand,   seconds: 2.4,  from: 28,   to: 28),
        Segment(activity: .study,   seconds: 11.5, from: 20,   to: 20),            // a page turns at ~5 s, an idea at ~9 s
        Segment(activity: .patient, seconds: 9.8,  from: 34.5, to: 34.5),          // listens, then the all-clear at ~6 s
        Segment(activity: .wallSit, seconds: 6.6,  from: 9.2,  to: 9.2,  day: .evening, coffee: true),
        Segment(activity: .wallSit, seconds: 4.8,  from: 9.2,  to: 9.2,  day: .evening, coffee: false),
        Segment(activity: .cheer,   seconds: 3.4,  from: 33,   to: 33),
        Segment(activity: .sleep,   seconds: 6.4,  from: 33,   to: 33,   day: .night),
    ]

    var onChange: (() -> Void)?
    /// Called when the activity changes (for the log).
    var onSegment: ((String) -> Void)?
    private(set) var frame = DoctorFrame()

    var now: () -> Date = { Date() }
    var schedule: (TimeInterval, @escaping () -> Void) -> Void = { d, f in
        DispatchQueue.main.asyncAfter(deadline: .now() + d, execute: f)
    }

    /// No ticks at all while paused. Resuming restarts the current segment rather than racing to catch up.
    var paused = true {
        didSet {
            guard paused != oldValue else { return }
            generation += 1
            if !paused, !segments.isEmpty { segStart = now(); tick(generation) }
        }
    }

    private var segments: [Segment] = []
    private var index = 0
    private var segStart = Date()
    private var generation = 0

    func play(_ list: [Segment]) {
        segments = list
        index = 0
        segStart = now()
        generation += 1
        announce()
        if !paused { tick(generation) }
    }

    private func announce() { if let s = segments[safe: index] { onSegment?(s.name) } }

    /// How often the picture changes while she does this: just enough to look smooth, no more.
    private func interval(_ a: DoctorActivity) -> TimeInterval {
        switch a {
        case .walk, .wave, .patient: return 0.1
        case .cheer:                  return 1.0 / 15
        case .wallSit:                return 0.15
        case .study, .stand, .sleep:  return 0.2
        }
    }

    private func tick(_ gen: Int) {
        guard gen == generation, !paused, !segments.isEmpty else { return }
        var seg = segments[index]
        var t = now().timeIntervalSince(segStart)
        var guardCount = 0
        while t >= seg.seconds && guardCount < segments.count {
            segStart = segStart.addingTimeInterval(seg.seconds)
            index = (index + 1) % segments.count
            seg = segments[index]
            t = now().timeIntervalSince(segStart)
            announce()
            guardCount += 1
        }
        if t < 0 { t = 0 }
        let u = seg.seconds > 0 ? CGFloat(min(1, t / seg.seconds)) : 0
        var f = DoctorFrame()
        f.activity = seg.activity
        f.t = t
        f.x = seg.from + (seg.to - seg.from) * u
        f.facing = seg.facing
        f.day = seg.day
        f.coffee = seg.coffee
        let phase = (t + Double(index) * 1.3).truncatingRemainder(dividingBy: 3.9)
        f.blink = phase < 0.17 ? 1 : 0
        frame = f
        onChange?()
        schedule(interval(seg.activity)) { [weak self] in self?.tick(gen) }
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// The purple pill. Draws the whole room itself (no system bezel), so the scene can use the pill's full rounded shape.
final class DoctorPill: NSButton {

    let director = DoctorDirector()

    /// What it asks for. Measured off a photo of the real pill: about 66pt wide, 2.5 times as wide as it is tall.
    static let preferredSize = NSSize(width: 66, height: 30)
    /// The purple as photographed on the real bar.
    static let purple = NSColor(srgbRed: 0.60, green: 0.31, blue: 0.93, alpha: 1)

    private var loggedSize = NSSize.zero

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { Self.preferredSize }

    convenience init() {
        self.init(frame: NSRect(origin: .zero, size: Self.preferredSize))
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        director.onChange = { [weak self] in self?.needsDisplay = true }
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
        drawRoom()
    }

    private func drawRoom() {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        if bounds.size != loggedSize {
            loggedSize = bounds.size
            Log.write(String(format: "doctor pill draws at %.0f x %.0f pt", bounds.width, bounds.height))
        }
        // the room is laid out for a pill about 62pt wide or more; a narrower slot shrinks the whole picture to fit
        let s = min(1, bounds.width / 62)
        g.saveGState()
        g.scaleBy(x: s, y: s)
        let box = NSRect(x: 0, y: 0, width: bounds.width / s, height: bounds.height / s)
        Self.purple.setFill()
        NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
        DoctorArt.draw(director.frame, in: box)
        if isHighlighted {                                      // pressed: a little darker, like a button
            NSColor.black.withAlphaComponent(0.2).setFill()
            NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
        }
        g.restoreGState()
    }
}
