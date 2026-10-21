import Cocoa

// ===========================================================================
// The secret disco: five quick taps on the doctor pill and the whole bar turns
// into a dance floor for 8 s. A mirror ball drops in and throws coloured spots
// across the bar, the floor tiles light up on the beat, the mug dances in
// sunglasses, and halfway through a note from Ahmad pops up.
//
//   TapCombo    counts the taps (pure, no clock of its own)
//   DiscoScene  the timeline: beats, confetti. Pure, driven by advance(to:)
//   DiscoArt    pure drawing: a scene in, pixels out
//   DiscoView   the NSButton on the bar: a 30 fps clock only while it plays
//
// Everything is drawn TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

/// N taps inside a sliding window of `window` seconds. register returns true on the Nth and starts over.
struct TapCombo {
    let count: Int
    let window: TimeInterval
    private var taps: [TimeInterval] = []

    init(count: Int = 5, window: TimeInterval = 2.0) {
        self.count = count
        self.window = window
    }

    /// How many taps of a combo have landed so far, the last one included (1 = a lone tap).
    var streak: Int { taps.count }

    mutating func register(at t: TimeInterval) -> Bool {
        taps.append(t)
        taps.removeAll { t - $0 > window }
        guard taps.count >= count else { return false }
        taps.removeAll()
        return true
    }
}

// MARK: - The timeline

final class DiscoScene {

    static let length: Double = 8
    static let firstBeat: Double = 0.5        // the ball has dropped in by then
    static let beatLength: Double = 0.5       // 120 bpm
    static let beats = 14                     // the last lands at 7.0 s, then the bar fades
    static let reveal: Double = 4             // halfway: Ahmad's note

    var message = "✨ You found the secret, Loulou! – Ahmad 💜"
    var width: CGFloat = DiscoView.preferredWidth
    var random: () -> CGFloat = { .random(in: 0...1) }
    /// Every beat, numbered from 0 (for haptics).
    var onBeat: ((Int) -> Void)?

    private(set) var t: Double = 0
    private(set) var confetti: [ConfettiPiece] = []

    var finished: Bool { t >= Self.length }

    /// Which beat we are in (-1 before the first) and how far through it, 0...1.
    var beat: (index: Int, phase: CGFloat) {
        guard t >= Self.firstBeat else { return (-1, 0) }
        let x = (t - Self.firstBeat) / Self.beatLength
        let i = min(Int(x), Self.beats - 1)
        return (i, CGFloat(min(x - Double(i), 1)))
    }

    func restart() { t = 0; confetti = [] }

    func advance(to newT: Double) {
        let old = t
        guard newT > old else { return }
        func crossed(_ x: Double) -> Bool { x > old && x <= newT }
        for i in 0..<Self.beats where crossed(Self.firstBeat + Double(i) * Self.beatLength) { onBeat?(i) }
        if crossed(Self.firstBeat) {
            let c = DiscoArt.ballCentre(width: width)
            confetti += MascotArt.burst(at: CGPoint(x: c.x, y: c.y + DiscoArt.ballRadius), rand: random)
        }
        if crossed(Self.reveal) {
            let card = DiscoArt.card(message, width: width).rect
            for f in [0.3, 0.7] as [CGFloat] {
                confetti += MascotArt.burst(at: CGPoint(x: card.minX + card.width * f, y: card.minY), rand: random)
            }
        }
        // small steps, so a late frame throws the confetti no further than on time
        var left = newT - old
        while left > 1e-9 {
            let dt = min(left, 1.0 / 30)
            MascotArt.step(&confetti, dt: CGFloat(dt))
            left -= dt
        }
        t = newT
    }

    /// A tap on the dance floor throws a handful of confetti from where it landed.
    func sprinkle(at x: CGFloat) {
        confetti += MascotArt.burst(at: CGPoint(x: x, y: 24), rand: random).prefix(14)
    }
}

// MARK: - The drawing

enum DiscoArt {

    static let ballRadius: CGFloat = 6.5
    static let mugHeight: CGFloat = 17
    static let floorTop: CGFloat = 24

    static let colors: [NSColor] = [
        NSColor(srgbRed: 1.00, green: 0.32, blue: 0.72, alpha: 1),     // pink
        NSColor(srgbRed: 0.25, green: 0.85, blue: 1.00, alpha: 1),     // cyan
        NSColor(srgbRed: 1.00, green: 0.86, blue: 0.25, alpha: 1),     // yellow
        NSColor(srgbRed: 0.68, green: 0.42, blue: 1.00, alpha: 1),     // purple
        NSColor(srgbRed: 0.35, green: 1.00, blue: 0.55, alpha: 1),     // green
        NSColor(srgbRed: 1.00, green: 0.55, blue: 0.20, alpha: 1),     // orange
    ]

    /// Where the ball hangs once it has dropped in: top centre.
    static func ballCentre(width w: CGFloat) -> CGPoint { CGPoint(x: (w / 2).rounded(), y: 8) }

    /// The note sits in the right half, clear of the ball; the mug dances in the left half.
    /// A longer text gets a smaller font rather than running off the bar.
    static func card(_ text: String, width w: CGFloat) -> (rect: NSRect, font: NSFont) {
        let left = w / 2 + ballRadius + 8, right = w - 8
        var size: CGFloat = 12.5
        var font = NSFont.systemFont(ofSize: size, weight: .semibold)
        while size > 9, (text as NSString).size(withAttributes: [.font: font]).width + 12 > right - left {
            size -= 0.5
            font = NSFont.systemFont(ofSize: size, weight: .semibold)
        }
        let tw = (text as NSString).size(withAttributes: [.font: font]).width
        let cw = min(tw + 12, right - left)
        return (NSRect(x: ((left + right - cw) / 2).rounded(), y: 5, width: cw.rounded(), height: 18), font)
    }

    /// Cheap deterministic noise for which tile or facet lights up.
    private static func hash(_ a: Int, _ b: Int, _ c: Int) -> Int {
        var h = UInt32(truncatingIfNeeded: a &* 73856093 ^ b &* 19349663 ^ c &* 83492791)
        h ^= h >> 13; h = h &* 0x5bd1e995; h ^= h >> 15
        return Int(h % 1000)
    }

    private static func smooth(_ x: Double) -> CGFloat { let u = CGFloat(min(max(x, 0), 1)); return u * u * (3 - 2 * u) }

    private static func backOut(_ x: CGFloat) -> CGFloat {
        let u = min(max(x, 0), 1) - 1
        return 1 + u * u * (2.7 * u + 1.7)
    }

    static func draw(_ s: DiscoScene, in b: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let w = b.width, t = s.t
        let (beat, phase) = s.beat
        g.saveGState()
        g.translateBy(x: b.minX, y: b.minY)
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: w, height: b.height)).addClip()

        // the club: a deep purple wall
        let wall = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [NSColor(srgbRed: 0.05, green: 0.01, blue: 0.10, alpha: 1).cgColor,
                                       NSColor(srgbRed: 0.13, green: 0.03, blue: 0.20, alpha: 1).cgColor] as CFArray,
                              locations: [0, 1])!
        g.drawLinearGradient(wall, start: .zero, end: CGPoint(x: 0, y: floorTop), options: [.drawsAfterEndLocation])

        // the ball drops in on its string, then the lights come on
        let drop = backOut(CGFloat(t / DiscoScene.firstBeat))
        let rest = ballCentre(width: w)
        let ball = CGPoint(x: rest.x, y: -ballRadius - 1 + (rest.y + ballRadius + 1) * drop)
        let lights = smooth((t - 0.35) / 0.3)
        if lights > 0 { drawLights(t: t, ball: ball, width: w, alpha: lights) }
        drawFloor(beat: beat, phase: phase, width: w, height: b.height)
        drawBall(at: ball, t: t, beat: beat)
        if beat >= 0 && beat % 2 == 0 {
            // a glint off the ball on every other beat
            MascotArt.drawSparkles(age: phase * 0.8, feet: CGPoint(x: ball.x, y: ball.y + 12), scale: 0.8)
        }

        let (pose, feet, glassesDrop) = dancer(s, width: w)
        MascotArt.draw(pose, feet: feet, height: mugHeight)
        drawSunglasses(pose: pose, feet: feet, height: mugHeight, drop: glassesDrop)

        // confetti behind the note: it rains for ~2 s and must not hide what it says
        MascotArt.drawConfetti(s.confetti)
        if t >= DiscoScene.reveal { drawCard(s.message, width: w, age: t - DiscoScene.reveal) }

        // fade in from the bar's black, and back out to it at the end
        let shade = max(1 - smooth(t / 0.3), smooth((t - 7.4) / 0.6))
        if shade > 0 {
            NSColor.black.withAlphaComponent(shade).setFill()
            NSRect(x: 0, y: 0, width: w, height: b.height).fill()
        }
        g.restoreGState()
    }

    // MARK: Lights

    /// Coloured spots sweeping across the whole bar, each on a faint beam from the ball.
    private static func drawLights(t: Double, ball: CGPoint, width w: CGFloat, alpha: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.setBlendMode(.plusLighter)
        let speeds: [Double] = [0.95, -0.8, 1.2, -1.05, 0.7]
        for (i, v) in speeds.enumerated() {
            let a = Double(i) * 1.7
            let p = CGPoint(x: w / 2 + (w / 2 - 14) * CGFloat(sin(v * t + a)), y: 15 + 7 * CGFloat(sin(1.6 * t + a * 2)))
            let c = colors[i % colors.count]
            // beam: a thin wedge from the ball to the spot
            let dx = p.x - ball.x, dy = p.y - ball.y, len = max(1, hypot(dx, dy))
            let nx = -dy / len * 4.5, ny = dx / len * 4.5
            let beam = NSBezierPath()
            beam.move(to: ball)
            beam.line(to: NSPoint(x: p.x + nx, y: p.y + ny))
            beam.line(to: NSPoint(x: p.x - nx, y: p.y - ny))
            beam.close()
            c.withAlphaComponent(0.13 * alpha).setFill()
            beam.fill()
            // spot: a soft round pool of light
            let spot = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [c.withAlphaComponent(0.75 * alpha).cgColor, c.withAlphaComponent(0).cgColor] as CFArray,
                                  locations: [0, 1])!
            g.drawRadialGradient(spot, startCenter: p, startRadius: 0, endCenter: p, endRadius: 8, options: [])
        }
        g.restoreGState()
    }

    // MARK: Floor

    /// Two rows of tiles; on every beat a new set lights up, then dims through the beat.
    private static func drawFloor(beat: Int, phase: CGFloat, width w: CGFloat, height h: CGFloat) {
        let tw: CGFloat = 13
        let rows: [(y: CGFloat, h: CGFloat)] = [(floorTop, 2.7), (floorTop + 3.2, h - floorTop - 3.2)]
        let cols = Int((w / (tw + 1)).rounded(.up))
        let x0 = (w - CGFloat(cols) * (tw + 1)) / 2
        for (r, row) in rows.enumerated() {
            for col in 0..<cols {
                let c = colors[(col + r * 3 + max(beat, 0)) % colors.count]
                let lit = beat >= 0 && hash(col, r, beat) < 380
                let a: CGFloat = lit ? 0.95 - 0.5 * phase : 0.16
                c.withAlphaComponent(a).setFill()
                NSBezierPath(roundedRect: NSRect(x: x0 + CGFloat(col) * (tw + 1), y: row.y, width: tw, height: row.h),
                             xRadius: 0.8, yRadius: 0.8).fill()
            }
        }
    }

    // MARK: Ball

    /// A mirror ball: silver facets on a turning globe, a few catching the light.
    private static func drawBall(at c: CGPoint, t: Double, beat: Int) {
        let r = ballRadius
        // the string it hangs from
        NSColor(white: 0.75, alpha: 0.9).setStroke()
        let string = NSBezierPath()
        string.move(to: NSPoint(x: c.x, y: -1)); string.line(to: NSPoint(x: c.x, y: c.y - r))
        string.lineWidth = 0.7; string.stroke()

        let disc = NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        NSColor(white: 0.30, alpha: 1).setFill(); disc.fill()
        NSGraphicsContext.saveGraphicsState()
        disc.addClip()
        let rows = 6, cols = 12
        let spin = t * 1.4
        for row in 0..<rows {
            let lat0 = -Double.pi / 2 + Double.pi * Double(row) / Double(rows)
            let lat1 = lat0 + Double.pi / Double(rows)
            let ring = r * CGFloat(cos((lat0 + lat1) / 2))
            let y0 = c.y + r * CGFloat(sin(lat0)), y1 = c.y + r * CGFloat(sin(lat1))
            for col in 0..<cols {
                let lon0 = spin + 2 * Double.pi * Double(col) / Double(cols)
                let lon1 = lon0 + 2 * Double.pi / Double(cols)
                let mid = (lon0 + lon1) / 2
                guard cos(mid) > 0 else { continue }              // the far side
                var xa = c.x + ring * CGFloat(sin(lon0)), xb = c.x + ring * CGFloat(sin(lon1))
                if xb < xa { swap(&xa, &xb) }
                // lit from the top left; a few facets flash a colour on each beat
                let light = 0.45 + 0.35 * cos(mid + 0.6) - 0.12 * Double(row) / Double(rows)
                let flash = beat >= 0 && hash(row, col, beat) < 110
                let color = flash ? colors[(row + col + beat) % colors.count] : NSColor(white: CGFloat(min(max(light, 0.25), 0.95)), alpha: 1)
                color.setFill()
                NSRect(x: xa + 0.25, y: y0 + 0.25, width: max(0.3, xb - xa - 0.5), height: max(0.3, y1 - y0 - 0.5)).fill()
            }
        }
        NSColor.white.withAlphaComponent(0.85).setFill()          // the shine
        NSBezierPath(ovalIn: NSRect(x: c.x - r * 0.62, y: c.y - r * 0.68, width: r * 0.55, height: r * 0.42)).fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor(white: 0.12, alpha: 0.9).setStroke()
        disc.lineWidth = 0.6; disc.stroke()
    }

    // MARK: The dancer

    /// The mug's pose this frame: middle, right, middle, left on the beats, a hop between, a squash on each beat,
    /// the disco point (arm up) every other bar. Before the first beat it stares at the ball while its shades drop on.
    static func dancer(_ s: DiscoScene, width w: CGFloat) -> (pose: MascotPose, feet: CGPoint, glassesDrop: CGFloat) {
        let cx = (w * 0.22).rounded(), ground = (floorTop + 3.6)
        var pose = MascotPose()
        let (beat, u) = s.beat
        guard beat >= 0 else {
            pose.mood = .surprised
            pose.look = 1
            let k = smooth((s.t - 0.1) / 0.4)
            return (pose, CGPoint(x: cx, y: ground), 10 * (1 - k))
        }
        let steps: [CGFloat] = [0, 1, 0, -1]               // starts from the middle, where it stood
        let from = steps[beat % 4], to = steps[(beat + 1) % 4]
        let air = min(max((u - 0.15) / 0.7, 0), 1)
        let travel = air * air * (3 - 2 * air)
        let x = cx + 34 * (from + (to - from) * travel)
        let last = beat == DiscoScene.beats - 1           // the last beat: land and hold the pose
        pose.mood = (beat / 2) % 2 == 0 ? .excited : .happy
        pose.look = last ? 0 : (to - from) * 0.8
        if u < 0.15 { pose.squash = 0.35 * (1 - u / 0.15) }
        else if !last && air < 1 { pose.lift = 3 * sin(.pi * air); pose.squash = -0.15 * sin(.pi * air) }
        if (beat / 4) % 2 == 1 || last { pose.wave = CGPoint(x: 1, y: sin(u * 2 * .pi)) }
        return (pose, CGPoint(x: last ? cx + 34 * from : x, y: ground), 0)
    }

    /// Shades over the mug's eyes, in the mug's own space (the same transform MascotArt.draw uses): for a 17pt mug
    /// the eyes are at y -7.15, x +-3.7 from the body centre, which is 2.1 left of the feet. `drop` lifts them.
    static func drawSunglasses(pose: MascotPose, feet: CGPoint, height h: CGFloat, drop: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let k = h / 17
        g.saveGState()
        g.translateBy(x: feet.x, y: feet.y - pose.lift)
        g.scaleBy(x: (1 + 0.2 * pose.squash) * k, y: (1 - 0.2 * pose.squash) * k)
        g.translateBy(x: -2.1, y: -7.15 - drop)
        let frame = NSColor(srgbRed: 0.07, green: 0.03, blue: 0.10, alpha: 1)
        // arms back to the cup's edge, and the bridge
        let bars = NSBezierPath()
        bars.move(to: NSPoint(x: -7.7, y: -1.5)); bars.line(to: NSPoint(x: 7.7, y: -1.5))
        bars.lineWidth = 0.9
        frame.setStroke(); bars.stroke()
        for sx in [-1.0, 1.0] as [CGFloat] {
            let cx = sx * 3.7
            // a wayfarer lens: flat top, rounded below
            let lens = NSBezierPath()
            lens.move(to: NSPoint(x: cx - 2.5, y: -1.9))
            lens.line(to: NSPoint(x: cx + 2.5, y: -1.9))
            lens.curve(to: NSPoint(x: cx, y: 1.9), controlPoint1: NSPoint(x: cx + 2.6, y: 0.6), controlPoint2: NSPoint(x: cx + 1.8, y: 1.9))
            lens.curve(to: NSPoint(x: cx - 2.5, y: -1.9), controlPoint1: NSPoint(x: cx - 1.8, y: 1.9), controlPoint2: NSPoint(x: cx - 2.6, y: 0.6))
            lens.close()
            frame.setFill(); lens.fill()
            // a glint, so they read as glass
            NSColor.white.withAlphaComponent(0.9).setFill()
            NSBezierPath(ovalIn: NSRect(x: cx - 1.7, y: -1.3, width: 1.3, height: 0.8)).fill()
        }
        g.restoreGState()
    }

    // MARK: The note

    private static func drawCard(_ text: String, width w: CGFloat, age: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let (r, font) = card(text, width: w)
        let pop = CGFloat(min(age / 0.35, 1))
        let k = 0.6 + 0.4 * backOut(pop)
        g.saveGState()
        g.translateBy(x: r.midX, y: r.midY); g.scaleBy(x: k, y: k); g.translateBy(x: -r.midX, y: -r.midY)
        g.setAlpha(min(1, pop * 1.5))
        let box = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        NSColor.black.withAlphaComponent(0.72).setFill(); box.fill()
        colors[3].withAlphaComponent(0.9).setStroke(); box.lineWidth = 1; box.stroke()
        // a text too long even at 9 pt ends in "…" inside the pill rather than running over the ball and off the bar
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white, .paragraphStyle: para]
        let lineH = (text as NSString).size(withAttributes: attrs).height
        (text as NSString).draw(in: NSRect(x: r.minX + 6, y: r.midY - lineH / 2, width: r.width - 12, height: lineH), withAttributes: attrs)
        g.restoreGState()
        // sparkles keep popping at its corners
        for (i, x) in [r.minX + 4, r.maxX - 4].enumerated() {
            let a = (age + Double(i) * 0.45).truncatingRemainder(dividingBy: 0.9)
            MascotArt.drawSparkles(age: CGFloat(a), feet: CGPoint(x: x, y: r.maxY + 2), scale: 0.6)
        }
    }
}

// MARK: - The view

final class DiscoView: NSButton {

    /// The same room as the greeting and the helix.
    static let preferredWidth: CGFloat = 572

    let scene = DiscoScene()
    var message: String {
        get { scene.message }
        set { scene.message = newValue; needsDisplay = true }
    }
    /// Every beat while it plays (for trackpad haptics).
    var onBeat: ((Int) -> Void)? {
        get { scene.onBeat }
        set { scene.onBeat = newValue }
    }
    /// The clock; previews replace it and call tick() themselves.
    var now: () -> CFTimeInterval = { CACurrentMediaTime() }
    var isPlaying: Bool { timer != nil }

    private var timer: Timer?
    private var startedAt: CFTimeInterval = 0
    private var completion: (() -> Void)?

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: 30) }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: DiscoView.preferredWidth, height: 30))
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
    }

    deinit { timer?.invalidate() }

    /// Plays the scene once (DiscoScene.length), then stops its clock and calls `completion`.
    func play(completion: (() -> Void)? = nil) {
        timer?.invalidate()
        scene.restart()
        startedAt = now()
        self.completion = completion
        // .common modes: a default-mode timer freezes while a touch is being tracked
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        needsDisplay = true
    }

    /// Stops at once, without calling the completion (the bar is going away anyway).
    func stop() {
        timer?.invalidate(); timer = nil
        completion = nil
    }

    func tick() {
        guard isPlaying else { return }
        if bounds.width > 10 { scene.width = bounds.width }
        scene.advance(to: now() - startedAt)
        needsDisplay = true
        guard scene.finished else { return }
        timer?.invalidate(); timer = nil
        let done = completion
        completion = nil
        done?()
    }

    /// A tap on the bar (it arrives on the release, with its position in the current event): confetti from there.
    @objc private func tapped() {
        guard isPlaying, let e = NSApp.currentEvent else { return }
        var x: CGFloat?
        switch e.type {
        case .leftMouseDown, .leftMouseUp:
            if e.window != nil, e.window === window { x = convert(e.locationInWindow, from: nil).x }
        case .directTouch:
            x = e.allTouches().first.map { $0.location(in: self).x }
        default: break
        }
        if let x { scene.sprinkle(at: x) }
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
        DiscoArt.draw(scene, in: bounds)
    }
}
