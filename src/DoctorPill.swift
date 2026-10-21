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

    /// Why she is doing what she is doing. A segment is cut short when something of higher priority starts.
    enum Purpose { case reel, event, focus, rest, lowBattery, night, idle }

    struct Segment {
        var activity: DoctorActivity
        var seconds: Double
        var from: CGFloat
        var to: CGFloat
        var facing: CGFloat = 1
        /// nil = follow the real time of day (live); the reel pins it so every window is shown.
        var day: DayPart? = nil
        var coffee = true
        var purpose: Purpose = .reel
        var name: String { "\(activity)" + (activity == .wallSit ? (coffee ? " (coffee)" : " (resting)") : "") }
    }

    /// What is going on around her (set by the app about once a second).
    struct Situation: Equatable {
        var focusing = false          // a focus session is running
        var onBreak = false           // a break is running
        var lowBattery = false        // unplugged and at 15% or less
        var day: DayPart = .afternoon // for the window, and night = she sleeps
    }

    enum Event { case wave, cheer }

    /// Every activity once, about 55 seconds, then round again. Positions are in the ~70pt-wide room.
    static let reel: [Segment] = [
        Segment(activity: .wave,    seconds: 3.4,  from: 33,   to: 33,   day: .morning),
        Segment(activity: .walk,    seconds: 2.6,  from: 22,   to: 46,   facing: 1, day: .afternoon),
        Segment(activity: .walk,    seconds: 3.4,  from: 46,   to: 14,   facing: -1, day: .afternoon),
        Segment(activity: .stand,   seconds: 2.4,  from: 28,   to: 28,   day: .afternoon),
        Segment(activity: .study,   seconds: 11.5, from: 20,   to: 20,   day: .afternoon),        // a page turns at ~5 s, an idea at ~9 s
        Segment(activity: .patient, seconds: 9.8,  from: 34.5, to: 34.5, day: .afternoon),        // listens, then the all-clear at ~6 s
        Segment(activity: .wallSit, seconds: 6.6,  from: 9.2,  to: 9.2,  day: .evening, coffee: true),
        Segment(activity: .wallSit, seconds: 4.8,  from: 9.2,  to: 9.2,  day: .evening, coffee: false),
        Segment(activity: .cheer,   seconds: 3.4,  from: 33,   to: 33,   day: .afternoon),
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
    var random: (ClosedRange<Double>) -> Double = { Double.random(in: $0) }
    /// The pill's real width; the centre of the room.
    var roomWidth: CGFloat = 70

    var situation = Situation()
    private var pendingEvents: [Event] = []

    /// No ticks at all while paused. Resuming starts afresh rather than racing to catch up.
    var paused = true {
        didSet {
            guard paused != oldValue else { return }
            generation += 1
            if !paused, live || !reelList.isEmpty { restart() }
        }
    }

    // MARK: Modes

    private var live = false
    private var reelList: [Segment] = []
    private var queue: [Segment] = []
    private var current: Segment?
    private var segStart = Date()
    private var segIndex = 0
    private var generation = 0
    private var x: CGFloat = 35                 // where she is, so scenes can be walked to
    private var recent: [String] = []

    /// The fixed test loop through every activity.
    func play(_ list: [Segment]) {
        live = false
        reelList = list
        if !paused { restart() }
    }

    /// Chosen from what is happening; mostly studying and listening to patients when nothing is.
    func startLive() {
        live = true
        reelList = []
        if !paused { restart() }
    }

    func trigger(_ e: Event) { pendingEvents.append(e) }

    private func restart() {
        generation += 1
        queue = []
        current = nil
        segStart = now()
        x = roomWidth / 2
        advance()
        tick(generation)
    }

    // MARK: Choosing (live)

    private enum Kind { case wave, cheer, study, patient, coffee, rest, sleep, wander, stand }

    private func desiredPurpose() -> Purpose {
        if situation.focusing { return .focus }
        if situation.onBreak { return .rest }
        if situation.lowBattery { return .lowBattery }
        if situation.day == .night { return .night }
        return .idle
    }

    private func pickIdle() -> Kind {
        // Study and patients are what she likes best: together about three quarters of what she picks, and,
        // since their scenes are the longest, about four fifths of her time.
        var table: [(Kind, Double)] = [(.study, 34), (.patient, 42), (.wander, 9), (.stand, 3), (.coffee, 7), (.rest, 5)]
        for i in table.indices {
            let k = table[i].0
            if recent.last == "\(k)" { table[i].1 *= (k == .study ? 0.7 : 0.25) }       // no loops of the same thing
        }
        let total = table.reduce(0) { $0 + $1.1 }
        var r = random(0...total)
        for (k, w) in table { r -= w; if r <= 0 { return k } }
        return .study
    }

    private func build(_ k: Kind, purpose: Purpose) -> [Segment] {
        let c = roomWidth / 2
        func walk(to target: CGFloat) -> Segment? {
            let d = target - x
            guard abs(d) >= 3 else { return nil }
            return Segment(activity: .walk, seconds: max(0.5, Double(abs(d)) / 10), from: x, to: target, facing: d > 0 ? 1 : -1, purpose: purpose)
        }
        var plan: [Segment] = []
        switch k {
        case .wave:    if let w = walk(to: c) { plan.append(w) }; plan.append(Segment(activity: .wave, seconds: 3.4, from: c, to: c, purpose: purpose)); x = c
        case .cheer:   if let w = walk(to: c) { plan.append(w) }; plan.append(Segment(activity: .cheer, seconds: 3.4, from: c, to: c, purpose: purpose)); x = c
        case .study:   if let w = walk(to: 20) { plan.append(w) }; plan.append(Segment(activity: .study, seconds: 12, from: 20, to: 20, purpose: purpose)); x = 20
        case .patient: if let w = walk(to: 34.5) { plan.append(w) }; plan.append(Segment(activity: .patient, seconds: 9.8, from: 34.5, to: 34.5, purpose: purpose)); x = 34.5
        case .coffee:  if let w = walk(to: 9.2) { plan.append(w) }; plan.append(Segment(activity: .wallSit, seconds: 6.6, from: 9.2, to: 9.2, coffee: true, purpose: purpose)); x = 9.2
        case .rest:    if let w = walk(to: 9.2) { plan.append(w) }; plan.append(Segment(activity: .wallSit, seconds: purpose == .lowBattery ? 9 : 4.8, from: 9.2, to: 9.2, coffee: false, purpose: purpose)); x = 9.2
        case .sleep:   if let w = walk(to: 44) { plan.append(w) }; plan.append(Segment(activity: .sleep, seconds: 30, from: 44, to: 44, purpose: purpose)); x = 44
        case .stand:   plan.append(Segment(activity: .stand, seconds: 2.4, from: x, to: x, purpose: purpose))
        case .wander:
            var target = CGFloat(random(14...Double(max(30, roomWidth - 20))))
            if abs(target - x) < 14 { target = x < roomWidth / 2 ? x + 16 : x - 16 }
            if let w = walk(to: target) { plan.append(w) }
        }
        recent.append("\(k)"); if recent.count > 4 { recent.removeFirst() }
        return plan
    }

    private func planNext() {
        if !pendingEvents.isEmpty {
            let e = pendingEvents.removeFirst()
            queue = build(e == .cheer ? .cheer : .wave, purpose: .event)
            return
        }
        switch desiredPurpose() {
        case .focus:      queue = build(.study, purpose: .focus)
        case .rest:       queue = build(.coffee, purpose: .rest)
        case .lowBattery: queue = build(.rest, purpose: .lowBattery)
        case .night:      queue = build(.sleep, purpose: .night)
        default:          queue = build(pickIdle(), purpose: .idle)
        }
    }

    // MARK: Running

    /// Takes the next segment (planning more if the queue is dry).
    private func advance() {
        if live {
            if queue.isEmpty { planNext() }
        } else if queue.isEmpty {
            queue = reelList
        }
        guard !queue.isEmpty else { return }
        current = queue.removeFirst()
        if let c = current {
            x = c.to
            segIndex += 1
            onSegment?(c.name + " [\(c.purpose)]")
        }
    }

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
        guard gen == generation, !paused else { return }
        // something more important has come up: drop what she is doing and plan afresh
        if live, let c = current {
            let eventWaiting = !pendingEvents.isEmpty && c.purpose != .event
            let stateChanged = c.purpose != .event && c.purpose != desiredPurpose()
            if eventWaiting || stateChanged {
                x = frame.x                      // start from where she actually is (mid-walk, say), not a teleport
                queue = []
                planNext()
                current = nil
                segStart = now()
                advance()
            }
        }
        guard var seg = current else { return }
        var t = now().timeIntervalSince(segStart)
        var guardCount = 0
        while t >= seg.seconds && guardCount < 8 {
            segStart = segStart.addingTimeInterval(seg.seconds)
            advance()
            guard let n = current else { return }
            seg = n
            t = now().timeIntervalSince(segStart)
            guardCount += 1
        }
        if t < 0 { t = 0 }
        let u = seg.seconds > 0 ? CGFloat(min(1, t / seg.seconds)) : 0
        var f = DoctorFrame()
        f.activity = seg.activity
        f.t = t
        f.x = seg.from + (seg.to - seg.from) * u
        f.facing = seg.facing
        f.day = seg.day ?? situation.day
        f.coffee = seg.coffee
        let phase = (t + Double(segIndex) * 1.3).truncatingRemainder(dividingBy: 3.9)
        f.blink = phase < 0.17 ? 1 : 0
        frame = f
        onChange?()
        schedule(interval(seg.activity)) { [weak self] in self?.tick(gen) }
    }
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
        director.roomWidth = bounds.width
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
