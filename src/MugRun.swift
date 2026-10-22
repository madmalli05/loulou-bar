import Cocoa

// ===========================================================================
// Mug Run: a tiny endless runner for the Touch Bar.
//
// The mug runs along the bar; tap to hop over pills, syringes and ECG spikes,
// and don't hop when a mosquito is overhead. It speeds up the longer you last,
// the face reacts to close calls, and the best score is remembered.
//
// Two halves, like the mascot:
//   MugRunEngine  pure game logic. No drawing, no clock: step(dt) and tap() are
//                 the only inputs, and the random source is injectable, so the
//                 preview can play thousands of seconds in an instant and prove
//                 the game is fair.
//   MugRunView    the NSButton that shows it and takes the taps.
//
// It costs nothing unless you are playing: the 60fps timer runs only while a run
// is on, and the whole view is paused when the bar is closed or another mode is
// showing. Everything is TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

final class MugRunEngine {

    enum Phase { case ready, running, dead }
    enum Kind { case pill, doublePill, syringe, spike, fly }

    struct Obstacle {
        var kind: Kind
        var x: CGFloat              // left edge
        var y: CGFloat              // top edge
        var w: CGFloat
        var h: CGFloat
        var insetX: CGFloat = 0.9   // forgiveness: the hit box is a little smaller than the picture
        var insetTop: CGFloat = 0.8
        var minGap: CGFloat = .infinity   // the closest the mug came while passing
        var counted = false
        var seed: CGFloat = 0
    }

    // the room (points)
    let width: CGFloat
    static let height: CGFloat = 30
    static let ground: CGFloat = 26.0
    static let mugX: CGFloat = 46
    static let mugHalfW: CGFloat = 4.4
    static let mugH: CGFloat = 10.0

    // hop: 15pt high, 0.46 s in the air. A floaty hop, so the timing window is generous (preview/mugrun.swift
    // measures it): a 30pt strip with a touch screen is not the place for a twitchy game.
    static let gravity: CGFloat = 567
    static let jumpSpeed: CGFloat = 130
    static let airTime: Double = Double(2 * 130.0 / 567.0)
    static let startSpeed: CGFloat = 150
    static let topSpeed: CGFloat = 330
    static let ramp: CGFloat = 5                 // points per second, per second

    private(set) var phase: Phase = .ready
    private(set) var time: Double = 0               // seconds of this run
    private(set) var idleTime: Double = 0           // seconds on the title screen
    private(set) var distance: CGFloat = 0
    private(set) var speed: CGFloat = MugRunEngine.startSpeed
    private(set) var lift: CGFloat = 0              // how far off the ground
    private var vy: CGFloat = 0
    private(set) var obstacles: [Obstacle] = []
    private var spawnClock: CGFloat = 0
    private(set) var deadTime: Double = 0
    private(set) var nearMissUntil: Double = -1
    private(set) var milestoneUntil: Double = -1
    private(set) var landedAt: Double = -10
    private var lastMilestone = 0
    private(set) var best: Int
    private(set) var nearMisses = 0

    var onBest: ((Int) -> Void)?
    var random: () -> CGFloat = { CGFloat.random(in: 0..<1) }

    init(width: CGFloat, best: Int = 0) {
        self.width = width
        self.best = best
    }

    var score: Int { Int(distance / 12) }
    var onGround: Bool { lift == 0 && vy == 0 }

    // MARK: Input

    /// A tap: starts a run, hops, or (a moment after dying) starts again.
    func tap() {
        switch phase {
        case .ready:
            start()
        case .running:
            if onGround { vy = Self.jumpSpeed; lift = 0.01 }
        case .dead:
            if deadTime > 0.55 { start() }
        }
    }

    /// For tests: put an obstacle on the field.
    func inject(_ o: Obstacle) { obstacles.append(o) }

    /// For tests: jump a run forward to `t` seconds in (so the speed is what it would be then), with a clear field.
    func debugSetRunTime(_ t: Double) {
        if phase != .running { start() }
        time = t
        speed = min(Self.topSpeed, Self.startSpeed + Self.ramp * CGFloat(t))
        obstacles = []
        spawnClock = .greatestFiniteMagnitude
    }

    func reset() {
        phase = .ready
        obstacles = []
        lift = 0; vy = 0
        idleTime = 0
    }

    private func start() {
        phase = .running
        time = 0; distance = 0; speed = Self.startSpeed
        lift = 0; vy = 0
        obstacles = []
        spawnClock = 300
        lastMilestone = 0
        nearMissUntil = -1; milestoneUntil = -1
        nearMisses = 0
    }

    // MARK: Time

    func step(_ rawDt: Double) {
        let dt = CGFloat(min(max(rawDt, 0), 1.0 / 30))          // a stall must not let the mug tunnel through things
        switch phase {
        case .ready:
            idleTime += Double(dt)
        case .dead:
            deadTime += Double(dt)
        case .running:
            time += Double(dt)
            speed = min(Self.topSpeed, Self.startSpeed + Self.ramp * CGFloat(time))
            distance += speed * dt
            if !onGround {
                vy -= Self.gravity * dt
                lift += vy * dt
                if lift <= 0 { lift = 0; vy = 0; landedAt = time }
            }
            for i in obstacles.indices { obstacles[i].x -= speed * dt }
            spawnClock -= speed * dt
            if spawnClock <= 0 { spawn() }
            if collide() { return }
            obstacles.removeAll { $0.x + $0.w < -10 }
            let m = score / 100
            if m > lastMilestone { lastMilestone = m; milestoneUntil = time + 0.7 }
        }
    }

    // MARK: Obstacles

    static func make(_ kind: Kind, x: CGFloat) -> Obstacle {
        let g = ground
        switch kind {
        case .pill:       return Obstacle(kind: kind, x: x, y: g - 4.5, w: 9, h: 4.5)
        case .doublePill: return Obstacle(kind: kind, x: x, y: g - 4.5, w: 17, h: 4.5)
        case .syringe:    return Obstacle(kind: kind, x: x, y: g - 8.5, w: 5, h: 8.5, insetX: 0.6)
        case .spike:      return Obstacle(kind: kind, x: x, y: g - 8, w: 9, h: 8, insetX: 2.0, insetTop: 1.6)
        case .fly:        return Obstacle(kind: kind, x: x, y: g - 21, w: 7, h: 6, insetX: 0.8, insetTop: 0.5)
        }
    }

    private func spawn() {
        let flyAllowed = score >= 120 && obstacles.last?.kind != .fly
        var table: [(Kind, CGFloat)] = [(.pill, 30), (.syringe, 28), (.spike, 24), (.doublePill, 12)]
        if flyAllowed { table.append((.fly, 14)) }
        var r = random() * table.reduce(0) { $0 + $1.1 }
        var kind = Kind.pill
        for (k, w) in table { r -= w; if r <= 0 { kind = k; break } }

        var o = Self.make(kind, x: width + 10)
        o.seed = random() * 6.28
        obstacles.append(o)
        // room to land and hop again: a hop takes airTime, plus time to think. The game gets harder not just by
        // speed but by obstacles coming closer together (thinking time and spread shrink over the first minute).
        let d = CGFloat(min(1, time / 60))
        let think = 0.50 - 0.32 * d
        let needed = speed * CGFloat(Self.airTime) + speed * think + o.w
        spawnClock = needed * (1.0 + random() * (2.0 - 1.3 * d)) * (kind == .fly ? 1.15 : 1)
    }

    /// Hit test, and the close-call bookkeeping. Returns true if the mug just died.
    private func collide() -> Bool {
        let mx0 = Self.mugX - Self.mugHalfW, mx1 = Self.mugX + Self.mugHalfW
        let mBottom = Self.ground - lift, mTop = mBottom - Self.mugH
        for i in obstacles.indices {
            let o = obstacles[i]
            let ox0 = o.x + o.insetX, ox1 = o.x + o.w - o.insetX
            let oTop = o.y + o.insetTop, oBottom = o.y + o.h
            if mx1 > ox0 && mx0 < ox1 {
                if mBottom > oTop && mTop < oBottom { die(); return true }
                let gap = o.kind == .fly ? (mTop - oBottom) : (oTop - mBottom)
                obstacles[i].minGap = min(obstacles[i].minGap, gap)
            }
            if !o.counted && o.x + o.w < mx0 {
                obstacles[i].counted = true
                if obstacles[i].minGap < 2.6 { nearMissUntil = time + 0.45; nearMisses += 1 }
            }
        }
        return false
    }

    private func die() {
        phase = .dead
        deadTime = 0
        if score > best { best = score; onBest?(best) }
    }
}

// ===========================================================================
// MugRunView
// ===========================================================================

final class MugRunView: NSButton {

    /// No wider than the pomodoro bar's widest item plus a little: the full bar has overflowed before.
    static let preferredWidth: CGFloat = 340
    static let bestKey = "mugRunBest"

    let engine = MugRunEngine(width: MugRunView.preferredWidth, best: UserDefaults.standard.integer(forKey: MugRunView.bestKey))

    /// Run only while this bar is what she is looking at. Pausing abandons a run in progress.
    var paused = true {
        didSet {
            guard paused != oldValue else { return }
            if paused, engine.phase != .ready { engine.reset() }
            updateTimer()
            needsDisplay = true
        }
    }

    /// Told about every tap (so the bar's idle clock knows she is playing).
    var onTouch: (() -> Void)?

    private var timer: Timer?
    private var lastTick: CFTimeInterval = 0
    private var lastPress: CFTimeInterval = -10
    private var shownPhase = MugRunEngine.Phase.ready

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: MugRunEngine.height) }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: MugRunView.preferredWidth, height: MugRunEngine.height))
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        _ = sendAction(on: .leftMouseDown)              // hop the moment the finger lands, if the bar delivers presses
        target = self
        action = #selector(tapped)
        engine.onBest = { UserDefaults.standard.set($0, forKey: MugRunView.bestKey) }
    }

    deinit { timer?.invalidate() }

    // MARK: Input: the press if we get one, otherwise the release (never both)

    /// Handled on touch-down (a game must not wait for the finger to lift). We do not call super: a button's own
    /// tracking loop would hold the run loop in tracking mode for the length of the touch.
    override func mouseDown(with event: NSEvent) {
        lastPress = CACurrentMediaTime()
        hop()
    }

    /// The button's action: the way a tap arrives if the bar never delivers the press. If a press just hopped, this
    /// is its release: ignore it, so one tap is never two hops.
    @objc private func tapped() {
        if CACurrentMediaTime() - lastPress < 0.5 { return }
        hop()
    }

    private func hop() {
        onTouch?()
        engine.tap()
        if engine.phase != shownPhase { updateTimer() }
        needsDisplay = true
    }

    // MARK: Clock

    private func updateTimer() {
        timer?.invalidate(); timer = nil
        shownPhase = engine.phase
        guard !paused else { return }
        // 60fps only while a run is on (or the fall is playing); the title screen only needs a blink now and then
        let fast = engine.phase == .running || (engine.phase == .dead && engine.deadTime < 1.3)
        lastTick = CACurrentMediaTime()
        // .common modes: a timer in the default mode stops while a touch is being tracked, which would stutter every hop
        let t = Timer(timeInterval: fast ? 1.0 / 60 : 0.25, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = CACurrentMediaTime()
        engine.step(now - lastTick)
        lastTick = now
        needsDisplay = true
        let fast = engine.phase == .running || (engine.phase == .dead && engine.deadTime < 1.3)
        let wasFast = timer.map { $0.timeInterval < 0.1 } ?? false
        if engine.phase != shownPhase || fast != wasFast { updateTimer() }
    }

    // MARK: Draw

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
        MugRunArt.draw(engine, in: bounds)
    }
}

// ===========================================================================
// MugRunArt: pure drawing of the game's current state.
// ===========================================================================

enum MugRunArt {

    private static let ink = NSColor(srgbRed: 0.17, green: 0.07, blue: 0.30, alpha: 0.9)

    static func draw(_ e: MugRunEngine, in box: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        defer { g.restoreGState() }
        let W = box.width, G = MugRunEngine.ground
        let screen = NSRect(x: 0.5, y: 1.5, width: W - 1, height: box.height - 3)
        let frame = NSBezierPath(roundedRect: screen, xRadius: 7, yRadius: 7)
        NSColor.white.withAlphaComponent(0.07).setFill(); frame.fill()
        frame.addClip()

        // a heartbeat drifting by in the distance (parallax), then the ground
        let scroll = e.phase == .running ? e.distance * 0.25 : CGFloat(e.idleTime) * 6
        let period: CGFloat = 78
        let off = -scroll.truncatingRemainder(dividingBy: period)
        let beat = NSBezierPath()
        var x = off - period
        while x < W + period {
            beat.move(to: CGPoint(x: x, y: 13))
            for (dx, dy) in [(20, 0), (26, -1.5), (30, 2), (34, -9), (38, 5), (42, 0), (50, 3), (58, 0), (78, 0)] as [(CGFloat, CGFloat)] {
                beat.line(to: CGPoint(x: x + dx, y: 13 + dy))
            }
            x += period
        }
        Palette.accentDim.withAlphaComponent(0.42).setStroke(); beat.lineWidth = 1; beat.lineJoinStyle = .round; beat.stroke()

        NSColor.white.withAlphaComponent(0.34).setFill()
        NSRect(x: 0, y: G + 0.4, width: W, height: 1).fill()
        let ticks = e.phase == .running ? e.distance : CGFloat(e.idleTime) * 20
        NSColor.white.withAlphaComponent(0.2).setFill()
        var tx = -ticks.truncatingRemainder(dividingBy: 16)
        while tx < W { NSRect(x: tx, y: G + 2.6, width: 5, height: 0.8).fill(); tx += 16 }

        // speed streaks when it gets quick
        if e.phase == .running && e.speed > 250 {
            NSColor.white.withAlphaComponent(0.12).setFill()
            for i in 0..<4 {
                let sx = (CGFloat(i) * 97 - e.distance * 1.3).truncatingRemainder(dividingBy: W + 40)
                NSRect(x: sx < 0 ? sx + W + 40 : sx, y: 6 + CGFloat(i) * 4.5, width: 14, height: 0.8).fill()
            }
        }

        for o in e.obstacles { drawObstacle(o, time: e.time) }
        drawMug(e)
        drawHUD(e, width: W)
    }

    // MARK: The mug

    private static func drawMug(_ e: MugRunEngine) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let G = MugRunEngine.ground, mx = MugRunEngine.mugX
        var pose = MascotPose()
        pose.outfit = Wardrobe.current
        pose.headphones = Wardrobe.headphones
        var angle: CGFloat = 0, drop: CGFloat = 0

        switch e.phase {
        case .ready:
            pose.mood = .neutral
            pose.blink = e.idleTime.truncatingRemainder(dividingBy: 3.7) < 0.16 ? 1 : 0
        case .running:
            let airborne = !e.onGround
            if airborne {
                pose.lift = e.lift
                pose.squash = -0.28                              // stretched, going up
            } else {
                let since = e.time - e.landedAt
                let stride = sin(e.time * 2 * .pi * Double(e.speed) / 62)
                pose.squash = since < 0.12 ? 0.5 * CGFloat(1 - since / 0.12) : CGFloat(0.13 * stride)
                angle = CGFloat(0.07 * stride)                   // a waddle
            }
            if e.time < e.nearMissUntil { pose.mood = .surprised }
            else if e.time < e.milestoneUntil { pose.mood = .happy }
            else if e.speed > 260 { pose.mood = .excited }
            else { pose.mood = .neutral }
            pose.look = 0.8
        case .dead:
            let t = CGFloat(min(e.deadTime / 0.35, 1))
            let ease = t * t * (3 - 2 * t)
            angle = ease * .pi / 2
            drop = 5.0 * ease
            // a little bounce as it lands
            let b = CGFloat(max(0, 1 - e.deadTime / 0.6)) * abs(CGFloat(sin(e.deadTime * 14)))
            pose.lift = 2.5 * b * (1 - ease * 0)
            pose.mood = e.deadTime < 0.9 ? .surprised : .sleepy
        }

        g.saveGState()
        g.translateBy(x: mx, y: G - drop)
        g.rotate(by: angle)
        g.translateBy(x: -mx, y: -G)
        MascotArt.draw(pose, feet: CGPoint(x: mx, y: G), height: 11)
        g.restoreGState()

        if e.phase == .dead && e.deadTime > 0.25 {              // dizzy stars
            for i in 0..<3 {
                let a = e.deadTime * 6 + Double(i) * 2.09
                star(CGPoint(x: mx + 8 + CGFloat(cos(a)) * 6.5, y: G - 11 + CGFloat(sin(a)) * 2.4), 1.7)
            }
        }
    }

    private static func star(_ c: CGPoint, _ r: CGFloat) {
        let s = NSBezierPath()
        for i in 0..<10 {
            let rr = i % 2 == 0 ? r : r * 0.45
            let a = CGFloat(i) * .pi / 5 - .pi / 2
            let p = CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr)
            if i == 0 { s.move(to: p) } else { s.line(to: p) }
        }
        s.close()
        NSColor(srgbRed: 1, green: 0.88, blue: 0.3, alpha: 1).setFill(); s.fill()
    }

    // MARK: Obstacles

    private static func drawObstacle(_ o: MugRunEngine.Obstacle, time: Double) {
        let red = NSColor(srgbRed: 0.96, green: 0.27, blue: 0.36, alpha: 1)
        switch o.kind {
        case .pill, .doublePill:
            let n = o.kind == .doublePill ? 2 : 1
            for i in 0..<n {
                let r = NSRect(x: o.x + CGFloat(i) * 8, y: o.y, width: 9, height: 4.5)
                let capsule = NSBezierPath(roundedRect: r, xRadius: 2.2, yRadius: 2.2)
                NSGraphicsContext.saveGraphicsState()
                capsule.addClip()
                red.setFill(); NSRect(x: r.minX, y: r.minY, width: 4.5, height: 4.5).fill()
                NSColor.white.setFill(); NSRect(x: r.midX, y: r.minY, width: 4.5, height: 4.5).fill()
                NSColor.white.withAlphaComponent(0.55).setFill(); NSRect(x: r.minX + 1, y: r.minY + 0.7, width: 6, height: 0.9).fill()
                NSGraphicsContext.restoreGraphicsState()
                ink.setStroke(); capsule.lineWidth = 0.6; capsule.stroke()
            }
        case .syringe:
            let x = o.x, g = MugRunEngine.ground
            NSColor(srgbRed: 0.8, green: 0.88, blue: 0.95, alpha: 1).setStroke()
            let needle = NSBezierPath(); needle.move(to: CGPoint(x: x + 2.5, y: g - 8.5)); needle.line(to: CGPoint(x: x + 2.5, y: g - 6.0))
            needle.lineWidth = 0.7; needle.stroke()
            let barrel = NSBezierPath(roundedRect: NSRect(x: x + 0.6, y: g - 6.2, width: 3.8, height: 4.2), xRadius: 0.7, yRadius: 0.7)
            NSColor(srgbRed: 0.9, green: 0.96, blue: 1.0, alpha: 1).setFill(); barrel.fill()
            red.setFill(); NSRect(x: x + 1.2, y: g - 4.2, width: 2.6, height: 2.0).fill()
            ink.setStroke(); barrel.lineWidth = 0.6; barrel.stroke()
            NSColor.white.setFill()
            NSRect(x: x + 2.1, y: g - 2.2, width: 0.9, height: 1.3).fill()                 // plunger rod
            let thumb = NSBezierPath(roundedRect: NSRect(x: x + 0.1, y: g - 1.1, width: 4.8, height: 1.1), xRadius: 0.5, yRadius: 0.5)
            NSColor.white.setFill(); thumb.fill(); ink.setStroke(); thumb.lineWidth = 0.5; thumb.stroke()
        case .spike:
            let g = MugRunEngine.ground
            let s = NSBezierPath()
            s.move(to: CGPoint(x: o.x - 1, y: g)); s.line(to: CGPoint(x: o.x + 2.2, y: g)); s.line(to: CGPoint(x: o.x + 4.5, y: g - 8.2))
            s.line(to: CGPoint(x: o.x + 6.8, y: g)); s.line(to: CGPoint(x: o.x + 10, y: g))
            s.lineJoinStyle = .round; s.lineCapStyle = .round
            Palette.pulse.withAlphaComponent(0.3).setStroke(); s.lineWidth = 3.6; s.stroke()
            Palette.pulse.setStroke(); s.lineWidth = 1.5; s.stroke()
        case .fly:
            let c = CGPoint(x: o.x + 3.5, y: o.y + 3.2)
            let flap = CGFloat(sin(time * 60 + Double(o.seed)))
            NSColor.white.withAlphaComponent(0.8).setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - 3.4, y: c.y - 3.4 - 0.8 * flap, width: 3.6, height: 1.9 + 0.6 * flap)).fill()
            NSBezierPath(ovalIn: NSRect(x: c.x - 0.4, y: c.y - 3.4 + 0.8 * flap, width: 3.6, height: 1.9 - 0.6 * flap)).fill()
            let body = NSBezierPath(ovalIn: NSRect(x: c.x - 3, y: c.y - 1.0, width: 6, height: 2.6))
            NSColor(srgbRed: 0.22, green: 0.18, blue: 0.32, alpha: 1).setFill(); body.fill()
            ink.setStroke(); body.lineWidth = 0.5; body.stroke()
            NSColor(srgbRed: 1, green: 0.3, blue: 0.4, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x + 1.6, y: c.y - 0.5, width: 1.1, height: 1.1)).fill()         // a red eye
            ink.setStroke()
            let sting = NSBezierPath(); sting.move(to: CGPoint(x: c.x + 3, y: c.y + 0.4)); sting.line(to: CGPoint(x: c.x + 5.2, y: c.y + 1.8))
            sting.lineWidth = 0.6; sting.lineCapStyle = .round; sting.stroke()
        }
    }

    // MARK: Score and messages

    private static func text(_ s: String, x: CGFloat, y: CGFloat, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat = 1, align: CGFloat = 0) {
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight),
                                                    .foregroundColor: NSColor.white.withAlphaComponent(alpha)]
        let w = (s as NSString).size(withAttributes: attrs).width
        (s as NSString).draw(at: NSPoint(x: x - w * align, y: y), withAttributes: attrs)
    }

    private static func drawHUD(_ e: MugRunEngine, width W: CGFloat) {
        func num(_ n: Int) -> String { String(format: "%04d", n) }
        switch e.phase {
        case .ready:
            text("TAP TO RUN", x: W / 2 + 14, y: 8.5, size: 12, weight: .heavy, alpha: 0.5 + 0.5 * CGFloat(0.5 + 0.5 * sin(e.idleTime * 4)), align: 0.5)
            if e.best > 0 { text("BEST \(num(e.best))", x: W - 9, y: 3.2, size: 8.5, weight: .semibold, alpha: 0.6, align: 1) }
        case .running:
            text(num(e.score), x: W - 9, y: 3.2, size: 10, weight: .bold, alpha: 0.9, align: 1)
            if e.best > 0 { text("BEST \(num(e.best))", x: W - 9, y: 14.5, size: 7.5, weight: .semibold, alpha: 0.4, align: 1) }
        case .dead:
            let fresh = e.score >= e.best && e.score > 0
            text(fresh ? "NEW BEST  \(num(e.score))" : "SCORE \(num(e.score))", x: W / 2 + 14, y: 3.5, size: 11, weight: .heavy, align: 0.5)
            if !fresh { text("BEST \(num(e.best))", x: W / 2 + 14, y: 15.5, size: 8.5, weight: .semibold, alpha: 0.6, align: 0.5) }
            if e.deadTime > 0.55 { text("TAP", x: W - 9, y: 9, size: 10, weight: .heavy, alpha: 0.5 + 0.5 * CGFloat(0.5 + 0.5 * sin(e.deadTime * 6)), align: 1) }
        }
    }
}
