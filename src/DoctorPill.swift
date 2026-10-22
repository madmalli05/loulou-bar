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
//   .live   chosen from what is happening (focus, break, wake, music, typing...)
//
// What wins in live mode, highest first:
//   code blue > a one-shot (revived, hair fix, watch tap, run to class, facepalm,
//   sent, saved, disco, wave, cheer) > focus: study > break: coffee > browsing:
//   study along / popcorn > typing: the desk > low battery: rest > night: sleep
//   (not while sound plays) > free time (mostly study and patients).
// What she wears (headphones, scrubs, party hat, the envelope in her pocket) and
// the REC dot go on top of whatever scene that is.
//
// The clock and the scheduler are injectable so the preview can run minutes of
// her day in an instant and count the redraws.
// ===========================================================================

final class DoctorDirector {

    /// Why she is doing what she is doing. A segment is cut short when something of higher priority starts.
    enum Purpose { case reel, event, codeBlue, focus, rest, browseStudy, browseVideo, typing, lowBattery, night, idle }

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
        /// The one-shot it belongs to, so the same one is not queued again while it plays.
        var event: Event? = nil
        var name: String { "\(activity)" + (activity == .wallSit ? (coffee ? " (coffee)" : " (resting)") : "") }
    }

    /// What the browser's front tab is, by category only (the address never reaches her).
    enum Browsing { case none, study, video }

    /// What is going on around her (set by the app about once a second).
    struct Situation: Equatable {
        var focusing = false          // a focus session is running
        var onBreak = false           // a break is running
        var lowBattery = false        // unplugged and at 15% or less
        var day: DayPart = .afternoon // for the window, and night = she sleeps
        var codeBlue = false          // unplugged and at 5% or less: the crash cart; when it clears, "Clear!"
        var headphones = false        // Bluetooth headphones are the sound output: she wears black over-ears
        var soundPlaying = false      // sound is playing: she bops where the scene allows, and stays up at night
        var cameraOn = false          // on air: a REC dot, and she fixes her hair when it comes on
        var browsing: Browsing = .none
        var typing = false            // keys pressed in the last few seconds: she types at her desk
        var atHospital = false        // teal scrubs instead of the white coat
        var noteWaiting = false       // a note from Ahmad not shown yet: an envelope in her pocket, held up now and then
        var birthdayToday = false     // a friend's birthday: a party hat

        /// The flags that are on, for the log (categories only, nothing private).
        var summary: String {
            var on: [String] = []
            if focusing { on.append("focus") }
            if onBreak { on.append("break") }
            if codeBlue { on.append("code blue") } else if lowBattery { on.append("low battery") }
            if headphones { on.append("headphones") }
            if soundPlaying { on.append("sound") }
            if cameraOn { on.append("camera") }
            if browsing != .none { on.append("browsing \(browsing)") }
            if typing { on.append("typing") }
            if atHospital { on.append("hospital") }
            if noteWaiting { on.append("note waiting") }
            if birthdayToday { on.append("birthday") }
            on.append("\(day)")
            return on.joined(separator: ", ")
        }
    }

    enum Event { case wave, cheer, revived, hairFix, watchTap, runToClass, facepalm, sent, saved, disco }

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

    /// Where her desk is: her stool stands where she sits to study, so going from the book to the laptop is no walk.
    static let deskX: CGFloat = 20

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

    var situation = Situation() {
        didSet {
            // the two edges the app need not send itself: the camera coming on, and power back after a code blue
            if situation.cameraOn && !oldValue.cameraOn { trigger(.hairFix) }
            if oldValue.codeBlue && !situation.codeBlue { trigger(.revived) }
        }
    }
    private var pendingEvents: [(event: Event, at: Date)] = []
    private var lastWatchTap: Date?
    private var lastEnvelope = Date.distantPast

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
    // typing
    private var keys = 0
    private var lastKey = Date.distantPast
    private var lastDraw = Date.distantPast
    private var pulseQueued = false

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

    /// Every v1.24 state in about two and a half minutes, then round again: the same situation changes and triggers
    /// the app sends, so the real bar can show them all without faking each signal (--doctor-tour). The preview
    /// renders it as a GIF.
    static let tour: [(at: Double, what: String, act: (DoctorDirector) -> Void)] = [
        (0,   "hello",                           { $0.trigger(.wave) }),
        (4,   "headphones on, music playing",    { $0.situation.headphones = true; $0.situation.soundPlaying = true }),
        (16,  "focus session",                   { $0.situation.focusing = true }),
        (24,  "a distraction",                   { $0.trigger(.watchTap) }),
        (32,  "break",                           { $0.situation.focusing = false; $0.situation.onBreak = true }),
        (40,  "break over, a video",             { $0.situation.onBreak = false; $0.situation.soundPlaying = false; $0.situation.browsing = .video }),
        (52,  "a study site",                    { $0.situation.browsing = .study }),
        (60,  "typing",                          { d in
            d.situation.browsing = .none; d.situation.typing = true
            for i in 0..<120 { d.schedule(Double(i) * 0.13) { [weak d] in d?.keyPulse() } }
        }),
        (68,  "a burst of backspaces",           { $0.trigger(.facepalm) }),
        (73,  "a long message sent",             { $0.trigger(.sent) }),
        (77,  "cmd-S",                           { $0.trigger(.saved) }),
        (80,  "camera on",                       { $0.situation.typing = false; $0.situation.cameraOn = true }),
        (88,  "camera off, at the hospital",     { $0.situation.cameraOn = false; $0.situation.atHospital = true }),
        (96,  "a birthday, a note waiting",      { $0.situation.atHospital = false; $0.situation.birthdayToday = true; $0.situation.noteWaiting = true }),
        (110, "class soon",                      { $0.situation.birthdayToday = false; $0.situation.noteWaiting = false; $0.trigger(.runToClass) }),
        (124, "battery at 5%",                   { $0.situation.codeBlue = true }),
        (134, "plugged in",                      { $0.situation.codeBlue = false }),
        (142, "the easter egg",                  { $0.trigger(.disco) }),
    ]
    static let tourLength = 154.0

    func playTour() {
        startLive()
        for step in Self.tour { schedule(step.at) { [weak self] in if let self { step.act(self) } } }
        schedule(Self.tourLength) { [weak self] in
            guard let self else { return }
            self.situation = Situation(day: self.situation.day)
            self.playTour()
        }
    }

    /// A one-shot. The same one is never queued twice (or again while it plays); a waiting one is dropped after 15 s,
    /// so nothing stale plays after a long code blue. `.watchTap` only counts during focus, and at most once every
    /// 2 minutes; `.revived` goes ahead of anything else waiting. Returns false when it was held back.
    @discardableResult
    func trigger(_ e: Event) -> Bool {
        if e == .watchTap {
            guard situation.focusing, !situation.codeBlue else { return false }       // one a code blue would swallow must not use up the 2 minutes
            if let last = lastWatchTap, now().timeIntervalSince(last) < 120 { return false }
        }
        guard !pendingEvents.contains(where: { $0.event == e }), current?.event != e else { return false }
        if e == .watchTap { lastWatchTap = now() }
        if e == .revived { pendingEvents.insert((e, now()), at: 0) } else { pendingEvents.append((e, now())) }
        return true
    }

    /// One key press (which key is never known here). At her desk the hands follow and the text on her screen grows;
    /// however fast the keys come, the picture changes at most 15 times a second, and only while she is typing.
    func keyPulse() {
        keys += 1
        lastKey = now()
        guard !paused, let seg = current, seg.activity == .typing, !pulseQueued else { return }
        let wait = 1.0 / 15 - now().timeIntervalSince(lastDraw)
        if wait <= 0 { render(seg, t: min(seg.seconds, now().timeIntervalSince(segStart))); return }
        pulseQueued = true
        let gen = generation
        schedule(wait) { [weak self] in
            guard let self else { return }
            self.pulseQueued = false
            // a tick may have drawn in between, already showing this key
            guard gen == self.generation, !self.paused, let seg = self.current, seg.activity == .typing,
                  self.now().timeIntervalSince(self.lastDraw) >= 1.0 / 15 - 1e-6 else { return }
            self.render(seg, t: min(seg.seconds, self.now().timeIntervalSince(self.segStart)))
        }
    }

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

    private enum Kind { case wave, cheer, study, patient, coffee, rest, sleep, wander, stand,
                        codeBlue, revive, hairFix, watchTap, runToClass, typing, facepalm, sent, saved, disco, popcorn, envelope }

    private func desiredPurpose() -> Purpose {
        let s = situation
        if s.codeBlue { return .codeBlue }
        if s.focusing { return .focus }
        if s.onBreak { return .rest }
        if s.browsing == .study { return .browseStudy }
        if s.browsing == .video { return .browseVideo }
        if s.typing { return .typing }
        if s.lowBattery { return .lowBattery }
        if s.day == .night && !s.soundPlaying { return .night }      // music at night keeps her up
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

    private func build(_ k: Kind, purpose: Purpose, event: Event? = nil) -> [Segment] {
        let c = roomWidth / 2
        func walk(to target: CGFloat) -> Segment? {
            let d = target - x
            guard abs(d) >= 3 else { return nil }
            return Segment(activity: .walk, seconds: max(0.5, Double(abs(d)) / 10), from: x, to: target, facing: d > 0 ? 1 : -1, purpose: purpose)
        }
        /// Walk there (if it is far enough to show), then do this.
        func at(_ target: CGFloat, _ a: DoctorActivity, _ seconds: Double) -> [Segment] {
            let w = walk(to: target)
            x = target
            return (w.map { [$0] } ?? []) + [Segment(activity: a, seconds: seconds, from: target, to: target, purpose: purpose)]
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
        case .codeBlue: plan = at(34.5, .codeBlue, 30)
        case .revive:   plan = at(34.5, .revive, 4.2)
        case .hairFix:  plan = at(max(x, 24), .hairFix, 3.2)    // out of the corner first (the REC is up there), a short walk from the desk
        case .watchTap: plan = at(x, .watchTap, 3.8)
        case .envelope: plan = at(x, .envelope, 3.4)
        case .disco:    plan = at(c, .disco, 8)
        case .popcorn:  plan = at(11.6, .popcorn, 12)                  // on the bed by the left wall, against the headboard
        case .typing:   plan = at(Self.deskX, .typing, 12)
        case .facepalm: plan = at(Self.deskX, .facepalm, 2.2)
        case .sent:     plan = at(Self.deskX, .sent, 2.4)
        case .saved:    plan = at(Self.deskX, .saved, 1.7)
        case .runToClass:
            // grab the bag, run out through the nearer edge, stay out a moment, walk back in
            let edge: CGFloat = x < c ? -12 : roomWidth + 12, dir: CGFloat = x < c ? -1 : 1
            plan = [Segment(activity: .grabBag, seconds: 1.0, from: x, to: x, facing: dir, purpose: purpose),
                    Segment(activity: .run, seconds: Double(abs(edge - x)) / 32, from: x, to: edge, facing: dir, purpose: purpose),
                    Segment(activity: .away, seconds: 5, from: edge, to: edge, purpose: purpose)]
            x = edge
            if let w = walk(to: c) { plan.append(w) }
            x = c
        }
        recent.append("\(k)"); if recent.count > 4 { recent.removeFirst() }
        if let event { for i in plan.indices { plan[i].event = event } }
        return plan
    }

    private func planNext() {
        let want = desiredPurpose()
        pendingEvents.removeAll { now().timeIntervalSince($0.at) > 15 }
        if want != .codeBlue, !pendingEvents.isEmpty {
            let e = pendingEvents.removeFirst().event
            let kind: Kind
            switch e {
            case .wave: kind = .wave
            case .cheer: kind = .cheer
            case .revived: kind = .revive
            case .hairFix: kind = .hairFix
            case .watchTap: kind = .watchTap
            case .runToClass: kind = .runToClass
            case .facepalm: kind = .facepalm
            case .sent: kind = .sent
            case .saved: kind = .saved
            case .disco: kind = .disco
            }
            queue = build(kind, purpose: .event, event: e)
            return
        }
        switch want {
        case .codeBlue:    queue = build(.codeBlue, purpose: .codeBlue)
        case .focus:       queue = build(.study, purpose: .focus)
        case .rest:        queue = build(.coffee, purpose: .rest)
        case .browseStudy: queue = build(.study, purpose: .browseStudy)
        case .browseVideo: queue = build(.popcorn, purpose: .browseVideo)
        case .typing:      queue = build(.typing, purpose: .typing)
        case .lowBattery:  queue = build(.rest, purpose: .lowBattery)
        case .night:       queue = build(.sleep, purpose: .night)
        default:
            // a note waiting: now and then (every 40 s or so of free time) she holds the envelope up
            if situation.noteWaiting, now().timeIntervalSince(lastEnvelope) >= 40 {
                lastEnvelope = now()
                queue = build(.envelope, purpose: .idle)
            } else {
                queue = build(pickIdle(), purpose: .idle)
            }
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

    /// Music makes her bop only where it fits: standing, walking about, coffee, and (a nod) studying.
    private func bops(_ s: Segment) -> Bool {
        guard situation.soundPlaying else { return false }
        switch s.activity {
        case .stand, .walk, .study: return true
        case .wallSit:              return s.coffee
        default:                    return false
        }
    }

    /// How often the picture changes while she does this: just enough to look smooth, no more.
    private func interval(_ a: DoctorActivity, bop: Bool) -> TimeInterval {
        switch a {
        case .walk, .wave, .patient:  return 0.1
        case .cheer:                  return 1.0 / 15
        case .wallSit:                return bop ? 0.1 : 0.15
        case .study, .stand:          return bop ? 0.1 : 0.2
        case .sleep:                  return 0.2
        case .codeBlue:               return 0.125        // a slow, soft pulse needs no more (and the battery is nearly flat)
        case .revive, .run, .sent, .disco:                       return 1.0 / 15
        case .hairFix, .watchTap, .grabBag, .facepalm, .saved, .envelope: return 0.1
        case .popcorn, .typing:       return 0.2          // typing: plus the key pulses, never above 15 a second in all
        case .away:                   return 0.25         // an empty room, after a puff of dust
        }
    }

    private func tick(_ gen: Int) {
        guard gen == generation, !paused else { return }
        // something more important has come up: drop what she is doing and plan afresh
        if live, let c = current {
            let want = desiredPurpose()
            // a one-shot is allowed to finish, except into a code blue; a code blue lets nothing in
            let eventWaiting = !pendingEvents.isEmpty && c.purpose != .event && want != .codeBlue
            let stateChanged = c.purpose != want && (c.purpose != .event || want == .codeBlue)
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
        // at the desk the key pulses draw too: together, never more than 15 a second
        if seg.activity != .typing || now().timeIntervalSince(lastDraw) >= 1.0 / 15 - 1e-6 { render(seg, t: t) }
        schedule(interval(seg.activity, bop: bops(seg))) { [weak self] in self?.tick(gen) }
    }

    private func render(_ seg: Segment, t: Double) {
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
        let s = situation
        f.headphones = s.headphones
        f.scrubs = s.atHospital
        f.partyHat = s.birthdayToday
        f.letter = s.noteWaiting
        f.onAir = s.cameraOn
        f.bop = bops(seg)
        f.keys = keys
        f.keyAge = now().timeIntervalSince(lastKey)
        frame = f
        lastDraw = now()
        onChange?()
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
    /// For the preview only: draw this moment instead of the director's.
    var frozen: DoctorFrame?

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
        DoctorArt.draw(frozen ?? director.frame, in: box)
        if isHighlighted {                                      // pressed: a little darker, like a button
            NSColor.black.withAlphaComponent(0.2).setFill()
            NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
        }
        g.restoreGState()
    }
}
