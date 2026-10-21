import Cocoa

// ===========================================================================
// MascotAnimator: the timeline behind the heart mascot.
//
// Nothing here polls. It keeps a list of "next time something happens" dates
// (next blink, next glance, next hop, when to fall asleep...) and sleeps until
// the earliest one. It only runs at 30fps while a hop, a confetti burst or a
// dash across the bar is actually in motion.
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
        didSet { if paused != oldValue { if paused { stop() } else { reset() } } }
    }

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

    private var generation = 0
    private var pending = false

    func stop() { generation += 1; pending = false }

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
    private var hopsAllowed: Bool { !asleep }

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
        return c.filter { $0 > t }.min() ?? t.addingTimeInterval(30)
    }

    private func tick() {
        pending = false
        let t = now()
        let dt = CGFloat(min(max(t.timeIntervalSince(lastTick), 0), 0.1))
        lastTick = t

        advanceEvents(t)
        pose = computePose(t)

        var animating = hopStart != nil || sparkleStart != nil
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
    }

    private func computePose(_ t: Date) -> MascotPose {
        var p = MascotPose()
        p.outfit = outfit
        if celebrateUntil != nil        { p.mood = .happy }
        else if showOffUntil != nil     { p.mood = .happy }
        else if surprisedUntil != nil   { p.mood = .surprised }
        else if asleep                  { p.mood = .asleep }
        else if mode == .rest           { p.mood = .happy }
        else if lowBattery              { p.mood = .sleepy }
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
