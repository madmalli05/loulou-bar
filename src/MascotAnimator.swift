import Cocoa

// ===========================================================================
// MascotAnimator: the timeline behind the heart mascot.
//
// Nothing here polls. It keeps a list of "next time something happens" dates
// (next blink, next glance, next hop, when to fall asleep...) and sleeps until
// the earliest one. It only runs at 30fps while a hop, a confetti burst, a dash
// across the bar or one of the mug's tricks (v1.24: the fortune's flip, a gust,
// the wrist tap, typing puffs, a paste) is actually in motion; the flame's
// flicker, the settling dots and the wind hint are stop-motion steps.
//
// The clock, the scheduler and the random source are all injectable, so the
// whole timeline can be simulated in a test without waiting for real time.
// ===========================================================================

final class MascotAnimator {

    enum Mode { case idle, focus, rest }

    // ---- wiring ----
    var onChange: (() -> Void)?
    var now: () -> Date = { Date() }
    var schedule: (TimeInterval, @escaping () -> Void) -> Void = { delay, fn in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: fn)
    }
    var random: (ClosedRange<Double>) -> Double = { Double.random(in: $0) }

    /// The app pauses it whenever its bar is not on screen: no timers, no
    /// redraws, nothing. It picks up again (with fresh random timings) when the
    /// bar comes back.
    var paused = false {
        didSet {
            guard paused != oldValue else { return }
            if paused { stop(); noteWantsBlow(); return }
            // opening the idle bar wakes a napping mug when it is going to invite her to blow
            if invitesBlow && mode == .idle { wake() }
            openInvitation()
            reset()
        }
    }

    // ---- the tricks (v1.24) ----
    /// Her own Bluetooth headphones are connected: the mug puts black ones on by itself (a hop and sparkles) and
    /// takes them off again when they disconnect. Her saved outfit is never touched.
    var headphonesConnected = false {
        didSet { if headphonesConnected != oldValue { changeHeadphones() } }
    }
    /// Caps lock is on: wide, shouting eyes for as long as it stays on.
    var capsLock = false {
        didSet { if capsLock != oldValue { kick() } }
    }
    /// Invite her to blow on the coffee when the bar opens (only if the app will listen: off, nothing changes).
    var invitesBlow = false
    /// The first 15 s after the pomodoro bar opens, idle and awake: the moment to blow on the coffee. The app
    /// switches the microphone on only while this is true; onWantsBlowChange says when it flips.
    var wantsBlow: Bool { invitesBlow && started && !paused && mode == .idle && !asleep && now() < blowUntil }
    var onWantsBlowChange: ((Bool) -> Void)?
    /// How much further left than the plain mug it reaches (the watch arm, the fire's streak): the view keeps it
    /// that much further from the bar's left end while it lasts, or the bar's edge would cut them off.
    var leftReach: CGFloat { nudgeStart != nil || fireUntil != nil ? 7 : 0 }
    /// How long the reading takes before the cup is upright again and the fortune can be said.
    static let fortuneReveal: TimeInterval = 2.4

    /// Below ~15% on battery it looks sleepy and yawns now and then.
    var lowBattery = false {
        didSet { if oldValue != lowBattery { wake(); reset() } }
    }

    // ---- previews bypass the timeline ----
    var frozenPose: MascotPose?
    var frozenConfetti: [ConfettiPiece]?
    var frozenX: CGFloat?
    var frozenSparkleAge: CGFloat?

    // ---- what the view reads ----
    var currentPose: MascotPose { frozenPose ?? pose }
    var currentConfetti: [ConfettiPiece] { frozenConfetti ?? confetti }
    var displayX: CGFloat { frozenX ?? x }
    /// How far into the wardrobe sparkles we are; nil when there are none.
    var currentSparkleAge: CGFloat? {
        if let f = frozenSparkleAge { return f }
        guard let s = sparkleStart else { return nil }
        let a = CGFloat(now().timeIntervalSince(s))
        return a >= 0 ? a : nil
    }
    /// What it is wearing now. A new outfit goes on at the top of the hop (dressUp).
    private(set) var outfit: MugOutfit = .none
    /// Where it stands on the bar; the view keeps this current so a burst of
    /// confetti starts from the right place.
    var anchor = CGPoint.zero
    private(set) var x: CGFloat = 0

    // ---- timeline state ----
    private var mode: Mode = .idle
    private var excited = false
    private var started = false
    private var pose = MascotPose()
    private var confetti: [ConfettiPiece] = []
    private var targetX: CGFloat = 0
    private var xReady = false

    private var lastTick = Date()
    private var asleep = false
    private var blinkEnd: Date?
    private var nextBlink = Date.distantFuture
    private var look: CGFloat = 0
    private var nextLook = Date.distantFuture
    private var hopStart: Date?
    private var hopsLeft = 0
    private var extraHopAt = Date.distantFuture
    private var nextHop = Date.distantFuture
    private var sleepAt = Date.distantFuture
    private var zNext = Date.distantFuture
    private var zStep = 0
    private var asleepSince = Date.distantFuture
    private var deepSleep = false
    private var lastPose = MascotPose()
    private var yawnEnd: Date?
    private var nextYawn = Date.distantFuture
    private var surprisedUntil: Date?
    private var celebrateUntil: Date?
    private var nextOutfit: MugOutfit?
    private var outfitAt = Date.distantFuture
    private var sparkleStart: Date?
    private var showOffUntil: Date?

    private var wornHeadphones = false
    private var headphonesAt = Date.distantFuture
    private var fortuneStart: Date?
    private var fortuneRevealed = false
    private var nudgeStart: Date?
    private var gustStart: Date?
    private var gustStrength: CGFloat = 1
    private var blowUntil = Date.distantPast
    private var blew = false
    private var windStep: Int?
    private var windNext = Date.distantFuture
    private var wantedBlow = false
    private var puffs: [(start: Date, side: CGFloat)] = []
    private var lastPuff = Date.distantPast
    private var puffSide: CGFloat = -1
    private var fireUntil: Date?
    private var flicker = 0
    private var nextFlicker = Date.distantFuture
    private var winceStart: Date?
    private var winkUntil: Date?
    private var cloneStart: Date?
    private var cloneSide: CGFloat = 1
    /// A frame is already on its way (30 fps): a new puff or reaction just joins it instead of asking for another.
    private var framing = false

    private var generation = 0
    private var pending = false

    func stop() { generation += 1; pending = false }

    /// A bar rebuilt without being closed first drops this mug mid-invitation: the microphone must still hear "off".
    deinit { if wantedBlow { onWantsBlowChange?(false) } }

    // MARK: - Inputs from the app

    /// Called by the view on every draw (about once a second): a cheap no-op
    /// unless the phase changed or the final stretch began.
    func update(phase: PomodoroEngine.Phase, progress: Double) {
        let m: Mode = phase == .work ? .focus : (phase == .rest ? .rest : .idle)
        let nowExcited = m == .focus && progress > 0.88
        if !started {
            started = true
            mode = m
            excited = nowExcited
            lastTick = now()
            openInvitation()
            reset()
            return
        }
        if m != mode {
            mode = m
            excited = nowExcited
            wake()
            if m == .focus { hopStart = now() }
            reset()
        } else if nowExcited != excited {
            excited = nowExcited
            reset()
        }
    }

    /// The bar was tapped: wake up, look surprised, hop.
    func poke() {
        wake()
        surprisedUntil = now().addingTimeInterval(0.8)
        hopStart = now()
        reset()
    }

    /// Puts an outfit on without any fuss (when the bar is built).
    func wear(_ o: MugOutfit) {
        outfit = o
        nextOutfit = nil
        pose.outfit = o
        onChange?()
    }

    /// She tapped the mug: it crouches, springs, and is wearing the next outfit at the top of the hop,
    /// with a few sparkles; then it shows it off with a happy face for a moment.
    func dressUp(_ o: MugOutfit) {
        guard !paused else { wear(o); return }
        let t = now()
        if let f = fortuneStart {                // mid-reading: it is wearing it when the cup comes back up
            nextOutfit = o
            outfitAt = max(t, f.addingTimeInterval(Self.fortuneReveal))
            kick()
            return
        }
        wake()
        hopStart = t
        nextOutfit = o
        outfitAt = t.addingTimeInterval(0.2)
        sparkleStart = t.addingTimeInterval(0.2)
        showOffUntil = t.addingTimeInterval(1.2)
        reset()
    }

    /// A focus session finished: two hops and a burst of confetti.
    func celebrate() {
        guard !paused else { return }
        let t = now()
        wake()
        celebrateUntil = t.addingTimeInterval(2.2)
        hopStart = t
        hopsLeft = 1
        extraHopAt = t.addingTimeInterval(0.75)
        confetti = MascotArt.burst(at: CGPoint(x: anchor.x, y: anchor.y - 7),
                                   rand: { CGFloat(self.random(0...1)) })
        reset()
    }

    /// A break finished: one happy hop, no confetti.
    func stretch() {
        guard !paused else { return }
        wake()
        hopStart = now()
        reset()
    }

    // MARK: - The tricks (v1.24)

    /// The coffee-cup reading: a hat pops off, the cup turns over onto a saucer, waits while the grounds settle
    /// (three dots), turns back up with sparkles at fortuneReveal, and the hat drops back on. The view says the fortune.
    func readFortune() {
        guard !paused, fortuneStart == nil else { return }
        wake()
        hopStart = nil
        fortuneStart = now()
        fortuneRevealed = false
        reset()
    }

    /// The focus guardian (she opened a distraction during a session): a side-eye and a tap on its wristwatch, 2 s.
    func focusNudge() {
        guard !paused else { return }
        wake()
        nudgeStart = now()
        reset()
    }

    /// She blew on the coffee (`strength` 0 ... 1): the steam swooshes sideways and tears away, the mug shivers and
    /// squints for 1.2 s; with a hat on, the hat flutters instead of the steam. A gust already going is left alone.
    func blown(strength: CGFloat) {
        guard !paused, gustStart == nil, fortuneStart == nil else { return }
        wake()
        gustStart = now()
        gustStrength = max(0.2, min(1, strength))
        blew = true
        windStep = nil
        reset()
    }

    /// A keystroke: a tiny puff of steam. Coalesced to at most 15 puffs a second, however fast she types.
    func keystroke() {
        guard !paused else { return }
        let t = now()
        guard t.timeIntervalSince(lastPuff) >= 1.0 / 15 else { return }
        lastPuff = t
        puffSide = -puffSide
        puffs.append((t, puffSide))
        kick()
    }

    /// Sustained fast typing: excited, with a flame and a glow streak. It keeps burning while this keeps being
    /// called and cools down over 1.5 s once it stops (3 s after the last call).
    func onFire() {
        guard !paused else { return }
        let t = now()
        let lit = fireUntil != nil
        fireUntil = t.addingTimeInterval(3)
        guard !lit else { return }                  // already burning: its flicker keeps the clock going
        flicker = 0
        nextFlicker = t.addingTimeInterval(0.12)
        kick()
    }

    /// A burst of backspaces: a quick wince.
    func wince() {
        guard !paused else { return }
        winceStart = now()
        kick()
    }

    /// Copy: a wink.
    func wink() {
        guard !paused else { return }
        winkUntil = now().addingTimeInterval(0.8)
        kick()
    }

    /// Paste: a tiny copy of the mug pops out, toward whichever side has room on the bar, and fades.
    func pasteClone() {
        guard !paused else { return }
        cloneStart = now()
        cloneSide = x > 60 ? -1 : 1
        kick()
    }

    private func changeHeadphones() {
        // before the bar is first drawn, or while it is hidden or mid-reading, they are simply on (or off)
        guard started, !paused, fortuneStart == nil else {
            wornHeadphones = headphonesConnected
            pose.headphones = wornHeadphones
            onChange?()
            return
        }
        let t = now()
        wake()
        hopStart = t
        headphonesAt = t.addingTimeInterval(0.2)          // on (or off) at the top of the hop, like a new outfit
        if headphonesConnected {
            sparkleStart = t.addingTimeInterval(0.2)
            showOffUntil = t.addingTimeInterval(1.2)
        }
        reset()
    }

    /// The bar has just come on screen: the invitation to blow starts now.
    private func openInvitation() {
        blowUntil = now().addingTimeInterval(15)
        blew = false
        windStep = nil
        windNext = now().addingTimeInterval(1.0)
    }

    private func noteWantsBlow() {
        let w = wantsBlow
        if w != wantedBlow { wantedBlow = w; onWantsBlowChange?(w) }
    }

    /// Something new to draw without re-rolling the timeline: one tick now, unless a frame is coming anyway.
    private func kick() { if !framing { requestTick() } }

    /// Where the view wants it to stand. Creeping along with the fill just
    /// follows; a big jump (a new phase) makes it dash there.
    func follow(_ target: CGFloat) {
        targetX = target
        if let f = frozenX { x = f; return }
        if paused { x = target; xReady = true; return }
        if !xReady { x = target; xReady = true; return }
        if abs(target - x) <= 1.2 { x = target }
        else if !pending { requestTick() }
    }

    // MARK: - Timeline

    private func wake() { asleep = false; deepSleep = false }

    private var canBlink: Bool { !asleep && celebrateUntil == nil && mode != .rest }
    private var hopsAllowed: Bool { !asleep && fortuneStart == nil }

    private func hopInterval(from t: Date) -> Date {
        switch mode {
        case .focus: return t.addingTimeInterval(excited ? random(2.5...4.0) : random(5.0...9.0))
        case .idle:  return asleep ? .distantFuture : t.addingTimeInterval(random(12...20))
        case .rest:  return .distantFuture
        }
    }

    /// Re-roll every "next time" from now. Cheap; only on a real change.
    private func reset() {
        guard !paused else { return }
        let t = now()
        nextBlink = t.addingTimeInterval(random(1.5...3.5))
        nextLook  = t.addingTimeInterval(random(1.2...3.0))
        nextHop   = hopInterval(from: t)
        nextYawn  = lowBattery ? t.addingTimeInterval(random(6...12)) : .distantFuture
        sleepAt   = (mode == .idle && !asleep) ? t.addingTimeInterval(lowBattery ? 12 : 25) : .distantFuture
        zNext     = asleep ? t.addingTimeInterval(0.7) : .distantFuture
        requestTick()
    }

    private func requestTick() {
        guard !paused else { return }
        generation += 1
        pending = true
        framing = false
        let g = generation
        schedule(0) { [weak self] in
            guard let self, self.generation == g else { return }
            self.tick()
        }
    }

    private func scheduleNext(_ t: Date, animating: Bool) {
        generation += 1
        pending = true
        let g = generation
        let delay = animating ? 1.0 / 30 : max(0.02, min(30, nextWake(after: t).timeIntervalSince(t)))
        schedule(delay) { [weak self] in
            guard let self, self.generation == g else { return }
            self.tick()
        }
    }

    private func nextWake(after t: Date) -> Date {
        var c: [Date] = asleep ? [] : [nextLook]
        if let e = blinkEnd { c.append(e) } else if canBlink { c.append(nextBlink) }
        if hopsAllowed { c.append(nextHop) }
        if hopsLeft > 0 { c.append(extraHopAt) }
        if mode == .idle, !asleep { c.append(sleepAt) }
        if asleep, !deepSleep { c.append(zNext) }
        if let y = yawnEnd { c.append(y) } else if lowBattery, !asleep { c.append(nextYawn) }
        if let s = surprisedUntil { c.append(s) }
        if let u = celebrateUntil { c.append(u) }
        if nextOutfit != nil { c.append(outfitAt) }
        if let u = showOffUntil { c.append(u) }
        c.append(headphonesAt)
        if let f = fortuneStart, let u = fortuneAge(t), let k = Self.fortuneKeys.first(where: { $0 > u }) {
            c.append(f.addingTimeInterval(k))    // the settling dots and the turn back up
        }
        if invitesBlow, mode == .idle, !asleep { c.append(blowUntil) }
        if windStep != nil || (wantsBlow && !blew) { c.append(windNext) }
        if let u = fireUntil { c.append(u); c.append(nextFlicker) }
        if let s = winceStart { c.append(s.addingTimeInterval(0.7)) }
        if let u = winkUntil { c.append(u) }
        return c.filter { $0 > t }.min() ?? t.addingTimeInterval(30)
    }

    private func tick() {
        pending = false
        let t = now()
        let dt = CGFloat(min(max(t.timeIntervalSince(lastTick), 0), 0.1))
        lastTick = t

        advanceEvents(t)
        pose = computePose(t)

        var animating = hopStart != nil || sparkleStart != nil || nudgeStart != nil || gustStart != nil
            || !puffs.isEmpty || cloneStart != nil || fortuneMoving(t) || winceStart.map { t.timeIntervalSince($0) < 0.3 } == true
        if !confetti.isEmpty {
            MascotArt.step(&confetti, dt: dt)
            animating = true
        }
        if frozenX == nil {
            if abs(targetX - x) > 0.6 {
                x += (targetX - x) * (1 - CGFloat(exp(-12 * Double(dt))))
                animating = true
            } else {
                x = targetX
            }
        }

        // a glance that changes nothing visible should not cost a redraw
        let changed = pose != lastPose
        lastPose = pose
        if changed || animating { onChange?() }
        scheduleNext(t, animating: animating)
        framing = animating
        noteWantsBlow()
    }

    private func advanceEvents(_ t: Date) {
        // blinks
        if let e = blinkEnd, t >= e { blinkEnd = nil }
        if t >= nextBlink {
            if blinkEnd == nil, canBlink {
                let len: TimeInterval = lowBattery ? 0.3 : 0.13
                blinkEnd = t.addingTimeInterval(len)
                nextBlink = t.addingTimeInterval(len + (lowBattery ? random(1.5...3.0) : random(2.4...5.2)))
            } else if blinkEnd == nil {
                nextBlink = t.addingTimeInterval(random(2.4...5.2))
            }
        }

        // glances: eyes dart, no easing needed
        if t >= nextLook {
            if asleep {
                nextLook = .distantFuture              // nothing to look at while asleep
            } else {
                let choices: [CGFloat] = mode == .focus ? [0.6, 0.9, 0.6, 0, -0.3] : [-0.8, -0.4, 0, 0.4, 0.8]
                look = choices[min(choices.count - 1, Int(random(0...Double(choices.count))))]
                nextLook = t.addingTimeInterval(random(1.8...4.5))
            }
        }

        // hops
        if let h = hopStart, t.timeIntervalSince(h) > 0.58 { hopStart = nil }
        if hopStart == nil, hopsLeft > 0, t >= extraHopAt { hopStart = t; hopsLeft -= 1 }
        if t >= nextHop {
            if hopStart == nil, hopsAllowed { hopStart = t }
            nextHop = hopInterval(from: t)
        }

        // napping: after a quiet spell, with a Z that drifts up in four steps
        if mode == .idle, !asleep, t >= sleepAt {
            asleep = true
            deepSleep = false
            asleepSince = t
            zStep = 0
            zNext = t.addingTimeInterval(0.7)
            nextHop = .distantFuture
            nextLook = .distantFuture
        }
        if asleep, !deepSleep, t.timeIntervalSince(asleepSince) > 90 {
            deepSleep = true                           // settle: one still Z, and then nothing at all
            zStep = 1
            zNext = .distantFuture
        }
        if asleep, !deepSleep, t >= zNext {
            zStep = (zStep + 1) % 4
            zNext = t.addingTimeInterval(0.7)
        }

        // yawns, when the battery is low
        if lowBattery, !asleep {
            if let y = yawnEnd, t >= y { yawnEnd = nil }
            if yawnEnd == nil, t >= nextYawn {
                yawnEnd = t.addingTimeInterval(1.3)
                nextYawn = t.addingTimeInterval(1.3 + random(18...30))
            }
        } else {
            yawnEnd = nil
            if asleep { nextYawn = .distantFuture }
        }

        if let s = surprisedUntil, t >= s { surprisedUntil = nil }
        if let c = celebrateUntil, t >= c { celebrateUntil = nil }

        // the wardrobe: the new outfit goes on at the top of the hop; the sparkles last 0.8 s
        if let o = nextOutfit, t >= outfitAt { outfit = o; nextOutfit = nil }
        if let s = sparkleStart, t.timeIntervalSince(s) > 0.8 { sparkleStart = nil }
        if let u = showOffUntil, t >= u { showOffUntil = nil }

        // the tricks
        if t >= headphonesAt { wornHeadphones = headphonesConnected; headphonesAt = .distantFuture }
        if let u = fortuneAge(t) {
            if !fortuneRevealed, u >= Self.fortuneReveal {       // upright again: ta-da
                fortuneRevealed = true
                sparkleStart = t
                showOffUntil = t.addingTimeInterval(1.2)
            }
            if u >= Self.fortuneKeys.last! { fortuneStart = nil }
        }
        if let s = nudgeStart, t.timeIntervalSince(s) >= 2.0 { nudgeStart = nil }
        if let s = gustStart, t.timeIntervalSince(s) >= 1.2 { gustStart = nil }
        puffs.removeAll { t.timeIntervalSince($0.start) >= 0.55 }
        if let u = fireUntil, t >= u { fireUntil = nil }
        if fireUntil != nil, t >= nextFlicker { flicker += 1; nextFlicker = t.addingTimeInterval(0.12) }
        if let s = winceStart, t.timeIntervalSince(s) >= 0.7 { winceStart = nil }
        if let u = winkUntil, t >= u { winkUntil = nil }
        if let s = cloneStart, t.timeIntervalSince(s) >= 0.9 { cloneStart = nil }

        // the invitation to blow: a breath of wind drifts toward the steam every few seconds (stop-motion, like the Z)
        if wantsBlow && !blew && gustStart == nil {
            if t >= windNext {
                if let w = windStep {
                    windStep = w < 2 ? w + 1 : nil
                    windNext = t.addingTimeInterval(w < 2 ? 0.35 : 2.3)
                } else {
                    windStep = 0
                    windNext = t.addingTimeInterval(0.35)
                }
            }
        } else {
            windStep = nil
        }
    }

    // MARK: - The coffee-cup reading's choreography

    /// When something changes while the cup sits upside down (the dots, the turn back), and the very end.
    private static let fortuneKeys: [TimeInterval] = [0.65, 0.8, 1.25, 1.7, 2.0, 2.7]

    /// Seconds into the reading, to the millisecond: a tick scheduled for one of its moments must count as on it,
    /// not a hair before (it would wait for the moment after, and the dots and the turn back would be late).
    private func fortuneAge(_ t: Date) -> TimeInterval? {
        fortuneStart.map { (t.timeIntervalSince($0) * 1000).rounded() / 1000 }
    }

    /// Frames are needed while it turns over and back; while it waits upside down only the dots change.
    private func fortuneMoving(_ t: Date) -> Bool {
        guard let u = fortuneAge(t) else { return false }
        return u < 0.65 || u >= 2.0
    }

    /// The reading, `u` seconds in: how far it is turned over, the hop that turns it, the saucer, the dots, the hat.
    private static func fortuneCurve(_ u: TimeInterval, hat: Bool)
        -> (flip: CGFloat, lift: CGFloat, squash: CGFloat, saucer: CGFloat, dots: Int, hatOff: CGFloat) {
        func ease(_ x: Double) -> CGFloat { let k = CGFloat(max(0, min(1, x))); return k * k * (3 - 2 * k) }
        var flip: CGFloat = 0, lift: CGFloat = 0, squash: CGFloat = 0
        if u < 0.1 {                                         // crouch
            squash = 0.4 * CGFloat(u / 0.1)
        } else if u < 0.5 {                                  // over it goes, with a little hop (2pt: turning, it is taller)
            let k = (u - 0.1) / 0.4
            flip = .pi * ease(k); lift = 2.0 * CGFloat(sin(.pi * k)); squash = -0.25 * CGFloat(sin(.pi * k))
        } else if u < 2.0 {                                  // lands on the saucer, waits
            flip = .pi
            squash = u < 0.62 ? 0.5 * CGFloat(1 - (u - 0.5) / 0.12) : 0
        } else if u < 2.4 {                                  // and back up
            let k = (u - 2.0) / 0.4
            flip = .pi * (1 - ease(k)); lift = 2.0 * CGFloat(sin(.pi * k)); squash = -0.25 * CGFloat(sin(.pi * k))
        } else {
            squash = 0.5 * CGFloat(max(0, 1 - (u - 2.4) / 0.12))
        }
        let saucer = min(ease((u - 0.1) / 0.25), 1 - ease((u - 2.1) / 0.3))
        let dots = u < 0.8 || u >= 2.0 ? 0 : (u < 1.25 ? 1 : (u < 1.7 ? 2 : 3))
        let hatOff: CGFloat = hat ? (u < 2.4 ? min(1, CGFloat(u / 0.18)) : max(0, 1 - CGFloat((u - 2.4) / 0.22))) : 0
        return (flip, lift, squash, saucer, dots, hatOff)
    }

    private func computePose(_ t: Date) -> MascotPose {
        var p = MascotPose()
        p.outfit = outfit
        let fire = fireUntil.map { CGFloat(min(1, $0.timeIntervalSince(t) / 1.5)) } ?? 0
        if fortuneStart != nil          { p.mood = .happy }
        else if celebrateUntil != nil   { p.mood = .happy }
        else if showOffUntil != nil     { p.mood = .happy }
        else if gustStart != nil        { p.mood = .squint }
        else if nudgeStart != nil       { p.mood = .suspicious }
        else if winceStart != nil       { p.mood = .wince }
        else if winkUntil != nil        { p.mood = .wink }
        else if surprisedUntil != nil   { p.mood = .surprised }
        else if asleep                  { p.mood = .asleep }
        else if capsLock                { p.mood = .shouting }
        else if mode == .rest           { p.mood = .happy }
        else if lowBattery              { p.mood = .sleepy }
        else if fire > 0                { p.mood = .excited }
        else if excited                 { p.mood = .excited }
        else                            { p.mood = .neutral }
        p.blink = blinkEnd != nil ? 1 : 0
        p.look = p.mood == .asleep ? 0 : look
        p.zStep = zStep
        p.yawn = yawnEnd != nil
        if let h = hopStart {
            let c = hopCurve(t.timeIntervalSince(h))
            p.lift = c.lift
            p.squash = c.squash
        }

        // the tricks
        p.headphones = wornHeadphones
        if let u = fortuneAge(t) {
            let c = Self.fortuneCurve(u, hat: outfit.under(headphones: wornHeadphones).coversCup)
            (p.flip, p.lift, p.squash, p.saucer, p.dots, p.hatOff) = (c.flip, c.lift, c.squash, c.saucer, c.dots, c.hatOff)
        }
        if let s = gustStart {
            let u = CGFloat(t.timeIntervalSince(s) / 1.2), secs = CGFloat(t.timeIntervalSince(s))
            p.gust = u
            p.gustStrength = gustStrength
            p.jitter = 0.7 * gustStrength * (1 - u) * sin(secs * 2 * .pi * 14)          // a shiver
            if outfit.coversCup { p.hatTilt = 0.14 * gustStrength * (1 - u) * abs(sin(secs * 2 * .pi * 4)) }
        }
        p.windHint = windStep
        if let s = nudgeStart { p.wristTap = CGFloat(t.timeIntervalSince(s)) }
        if let s = winceStart {
            let u = t.timeIntervalSince(s)
            if u < 0.3 { p.squash = max(p.squash, 0.35 * CGFloat(sin(.pi * u / 0.3))) }     // flinches down
        }
        p.puffs = puffs.map { SteamPuff(age: CGFloat(t.timeIntervalSince($0.start)), side: $0.side) }
        p.fire = fire
        p.flicker = flicker
        if let s = cloneStart { p.clone = CGFloat(t.timeIntervalSince(s)); p.cloneSide = cloneSide }
        return p
    }

    /// Crouch, spring up stretched, land with a squash that settles. ~0.57s.
    private func hopCurve(_ u: TimeInterval) -> (lift: CGFloat, squash: CGFloat) {
        // The bar is only 28pt tall, so a hop can't be tall: it is the squash and
        // stretch that sell it. Any higher and the head is cut off by the bar's edge.
        let height: CGFloat = 3.2
        if u < 0.10 {
            let k = CGFloat(u / 0.10)
            return (0, 0.55 * k * k)
        } else if u < 0.45 {
            let a = CGFloat(sin(Double.pi * (u - 0.10) / 0.35))
            return (height * a, -0.4 * a)
        } else {
            let k = CGFloat(min((u - 0.45) / 0.12, 1))
            return (0, 0.7 * (1 - k))
        }
    }
}
