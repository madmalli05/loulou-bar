import Cocoa

// ===========================================================================
// POWER MOMENTS: three short full-bar shows about the battery (the host decides when; see Moments.swift).
//
//   PowerSurgeScene      the charger went in: a plug at the right end, a LIGHTNING BOLT zaps from it down the whole bar
//                        to a battery at the left (sparks, a bright flash, a firm haptic), the mug in the middle is
//                        jolted on the way (steam on end, eyes wide) and then grins, the battery fills, "⚡ Charging". 3 s.
//   FullChargeScene      100%: the last segment lights, a green wave runs down the bar, the mug grows little arms and
//                        FLEXES its biceps beside a full green battery, sparkles, "Fully charged 💪". 3.5 s.
//   CodeBlueCableScene   5% or less and unplugged: CODE BLUE. The red alarm light pulses, the battery blinks red at
//                        `percent` and begs "🔌 Plug me in!", and the doctor sprints in from the right, sweating,
//                        dragging the charging cable toward the wall socket at the left... until the cable runs out a
//                        hand's width short. EXACTLY 5 s.
//
// Each is a pure timeline (advance(to:)) + pure drawing + the NSButton on the bar (PowerMomentView: a 60 fps clock only
// between play() and the end). Everything is drawn TOP-DOWN (y grows downward), like every view on the bar, live as
// vectors at whatever pixels the context has: nothing is cached as a bitmap, so nothing can come out at 1x.
// ===========================================================================

// MARK: - The clock and the button every power moment shares

/// The part of a power moment that is the same for all three: the MomentScene plumbing, a 60 fps timer on the main run
/// loop (.common modes) that exists only between play() and the end, and the top-down drawing. Every position comes
/// from the time since play(), so a late or dropped frame never slows the show down. A subclass gives its
/// timeline (`length`, `begin`, `advance`) and its picture (`drawScene`).
class PowerMomentView: NSButton, MomentScene {

    var onTap: (() -> Void)?
    var onHaptic: ((Bool) -> Void)?
    /// The clock and the dice; previews replace them (and call tick() themselves).
    var now: () -> CFTimeInterval = { CACurrentMediaTime() }
    var random: () -> CGFloat = { .random(in: 0...1) }
    var log: (String) -> Void = { Log.write($0) }

    private(set) var framesDrawn = 0
    var isPlaying: Bool { timer != nil }
    /// The running clock's period (nil: no timer). For the preview.
    var frameInterval: TimeInterval? { timer?.timeInterval }

    private var timer: Timer?
    private var startedAt: CFTimeInterval = 0
    private var done: (() -> Void)?

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
    }

    required init?(coder: NSCoder) { fatalError("power moments are made in code") }

    deinit { timer?.invalidate() }

    // What a subclass provides.
    var sceneName: String { "power" }
    var sceneLength: Double { 0 }
    var sceneTime: Double { 0 }
    func sceneBegin() {}
    func sceneAdvance(to t: Double) {}
    func drawScene(in b: NSRect) {}

    func play(_ done: @escaping () -> Void) {
        timer?.invalidate()
        framesDrawn = 0
        startedAt = now()
        self.done = done
        // .common modes: a default-mode timer freezes while a touch is being tracked
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        sceneBegin()
        log("\(sceneName): on the bar at \(Int(bounds.width)) pt")
        needsDisplay = true
    }

    func stop() {
        guard timer != nil else { return }
        timer?.invalidate(); timer = nil
        done = nil
        log(String(format: "%@: stopped at %.1f s, %d frames drawn", sceneName, sceneTime, framesDrawn))
    }

    func tick() {
        guard isPlaying else { return }
        sceneAdvance(to: now() - startedAt)
        needsDisplay = true
        guard sceneTime >= sceneLength else { return }
        timer?.invalidate(); timer = nil
        let finish = done
        done = nil
        log(String(format: "%@: done, %d frames drawn at %d pt", sceneName, framesDrawn, Int(bounds.width)))
        finish?()
    }

    /// A tap anywhere (it arrives on the release): the host ends the moment.
    @objc private func tapped() { onTap?() }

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
        if isPlaying { framesDrawn += 1 }
        drawScene(in: bounds)
    }
}

// MARK: - Shared drawing

enum PowerMomentArt {

    static let floorY: CGFloat = 27.6
    static let green = NSColor(srgbRed: 0.30, green: 0.92, blue: 0.45, alpha: 1)
    static let greenDark = NSColor(srgbRed: 0.12, green: 0.62, blue: 0.28, alpha: 1)
    static let electric = NSColor(srgbRed: 0.55, green: 0.85, blue: 1.00, alpha: 1)
    static let spark = NSColor(srgbRed: 1.00, green: 0.90, blue: 0.35, alpha: 1)
    static let cream = NSColor(srgbRed: 0.96, green: 0.88, blue: 0.76, alpha: 1)

    static func smooth(_ x: Double) -> CGFloat { let u = CGFloat(min(max(x, 0), 1)); return u * u * (3 - 2 * u) }
    static func backOut(_ x: Double) -> CGFloat {
        let u = CGFloat(min(max(x, 0), 1)) - 1
        return 1 + u * u * (2.7 * u + 1.7)
    }
    /// Cheap deterministic noise, 0 ..< 1.
    static func noise(_ a: Int, _ b: Int, _ c: Int = 0) -> CGFloat {
        var h = UInt32(truncatingIfNeeded: a &* 73856093 ^ b &* 19349663 ^ c &* 83492791)
        h ^= h >> 13; h = h &* 0x5bd1e995; h ^= h >> 15
        return CGFloat(h % 10_000) / 10_000
    }

    /// A wall: a vertical gradient over the whole bar.
    static func wall(width w: CGFloat, height h: CGFloat, top: NSColor, bottom: NSColor) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1])!
        g.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: h), options: [.drawsAfterEndLocation])
        _ = w
    }

    /// The bar's black over everything: `a` 0 ... 1.
    static func shade(_ a: CGFloat, width w: CGFloat, height h: CGFloat) {
        guard a > 0.001 else { return }
        NSColor.black.withAlphaComponent(min(1, a)).setFill()
        NSRect(x: 0, y: 0, width: w, height: h).fill()
    }

    static func gradientFill(_ p: NSBezierPath, _ top: NSColor, _ bottom: NSColor) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        NSGraphicsContext.saveGraphicsState()
        p.addClip()
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1])!
        g.drawLinearGradient(grad, start: CGPoint(x: 0, y: p.bounds.minY), end: CGPoint(x: 0, y: p.bounds.maxY), options: [])
        NSGraphicsContext.restoreGraphicsState()
    }

    static func glow(at p: CGPoint, radius r: CGFloat, color c: NSColor, alpha a: CGFloat) {
        guard a > 0.005, let g = NSGraphicsContext.current?.cgContext else { return }
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [c.withAlphaComponent(a).cgColor,
                              c.withAlphaComponent(a * 0.35).cgColor, c.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 0.45, 1])!
        g.drawRadialGradient(grad, startCenter: p, startRadius: 0, endCenter: p, endRadius: r, options: [])
    }

    /// A four-pointed twinkle.
    static func twinkle(at c: CGPoint, size r: CGFloat, color: NSColor) {
        guard r > 0.05 else { return }
        let p = NSBezierPath(), w = r * 0.24
        p.move(to: NSPoint(x: c.x, y: c.y - r))
        p.curve(to: NSPoint(x: c.x + r, y: c.y), controlPoint1: NSPoint(x: c.x + w, y: c.y - w), controlPoint2: NSPoint(x: c.x + w, y: c.y - w))
        p.curve(to: NSPoint(x: c.x, y: c.y + r), controlPoint1: NSPoint(x: c.x + w, y: c.y + w), controlPoint2: NSPoint(x: c.x + w, y: c.y + w))
        p.curve(to: NSPoint(x: c.x - r, y: c.y), controlPoint1: NSPoint(x: c.x - w, y: c.y + w), controlPoint2: NSPoint(x: c.x - w, y: c.y + w))
        p.curve(to: NSPoint(x: c.x, y: c.y - r), controlPoint1: NSPoint(x: c.x - w, y: c.y - w), controlPoint2: NSPoint(x: c.x - w, y: c.y - w))
        p.close()
        color.setFill(); p.fill()
    }

    /// A lightning-bolt glyph, `h` tall, centred on `c`.
    static func boltGlyph(at c: CGPoint, height h: CGFloat, fill: NSColor, edge: NSColor) {
        let k = h / 10
        let pts: [(CGFloat, CGFloat)] = [(0.9, -5), (-2.6, 0.6), (-0.2, 0.6), (-1.1, 5), (2.6, -0.8), (0.2, -0.8)]
        let p = NSBezierPath()
        for (i, q) in pts.enumerated() {
            let pt = NSPoint(x: c.x + q.0 * k, y: c.y + q.1 * k)
            if i == 0 { p.move(to: pt) } else { p.line(to: pt) }
        }
        p.close()
        p.lineJoinStyle = .round
        edge.setStroke(); p.lineWidth = 1.0; p.stroke()
        fill.setFill(); p.fill()
    }

    /// A battery: the body, the terminal (on the right, or the left), the charge as `segments` blocks filled to `level`
    /// (0 ... 1), an optional light sweep across the charge (0 ... 1), and text in the middle.
    static func battery(_ r: NSRect, level: CGFloat, fill: NSColor, outline: NSColor, segments n: Int = 5,
                        sweep: CGFloat? = nil, text: String? = nil, textColor: NSColor = .white, terminalLeft: Bool = false) {
        let body = NSBezierPath(roundedRect: r, xRadius: 3.2, yRadius: 3.2)
        NSColor.black.withAlphaComponent(0.55).setFill(); body.fill()
        let nub = NSRect(x: terminalLeft ? r.minX - 3.0 : r.maxX + 0.6, y: r.midY - r.height * 0.2, width: 2.4, height: r.height * 0.4)
        outline.setFill()
        NSBezierPath(roundedRect: nub, xRadius: 1.0, yRadius: 1.0).fill()
        let inner = r.insetBy(dx: 2.3, dy: 2.3)
        let gap: CGFloat = 1.0
        let bw = (inner.width - gap * CGFloat(n - 1)) / CGFloat(n)
        let lv = min(max(level, 0), 1) * CGFloat(n)
        for i in 0..<n {
            let part = min(max(lv - CGFloat(i), 0), 1)
            guard part > 0.001 else { continue }
            let x = terminalLeft ? inner.maxX - CGFloat(i) * (bw + gap) - bw * part : inner.minX + CGFloat(i) * (bw + gap)
            let block = NSBezierPath(roundedRect: NSRect(x: x, y: inner.minY, width: bw * part, height: inner.height), xRadius: 1.0, yRadius: 1.0)
            gradientFill(block, fill.blended(withFraction: 0.25, of: .white) ?? fill, fill)
        }
        if let s = sweep, lv > 0 {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: NSRect(x: inner.minX, y: inner.minY, width: inner.width * min(1, lv / CGFloat(n)), height: inner.height)).addClip()
            let x = inner.minX - 8 + (inner.width + 16) * s
            let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [NSColor.white.withAlphaComponent(0).cgColor,
                                  NSColor.white.withAlphaComponent(0.55).cgColor, NSColor.white.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 0.5, 1])!
            NSGraphicsContext.current?.cgContext.drawLinearGradient(grad, start: CGPoint(x: x - 6, y: 0), end: CGPoint(x: x + 6, y: 0), options: [])
            NSGraphicsContext.restoreGraphicsState()
        }
        outline.setStroke(); body.lineWidth = 1.4; body.stroke()
        if let text {
            let font = NSFont.systemFont(ofSize: min(10, r.height * 0.62), weight: .heavy)
            let str = text as NSString
            let sz = str.size(withAttributes: [.font: font])
            let p = NSPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2)
            str.draw(at: p, withAttributes: [.font: font, .strokeColor: NSColor.black.withAlphaComponent(0.85), .strokeWidth: 5])
            str.draw(at: p, withAttributes: [.font: font, .foregroundColor: textColor])
        }
    }

    /// A caption on the bar, popping in (`pop` 0 ... 1 grows it from 60%), with a dark halo so it reads over anything.
    static func caption(_ s: String, at p: NSPoint, size: CGFloat, color: NSColor = .white, pop: CGFloat = 1, alpha: CGFloat = 1) {
        guard alpha > 0.01, let g = NSGraphicsContext.current?.cgContext else { return }
        let font = NSFont.systemFont(ofSize: size, weight: .semibold)
        let str = s as NSString
        let sz = str.size(withAttributes: [.font: font])
        let k = 0.6 + 0.4 * pop
        g.saveGState()
        g.translateBy(x: p.x + sz.width / 2, y: p.y); g.scaleBy(x: k, y: k)
        g.setAlpha(alpha * min(1, pop * 1.6))
        let at = NSPoint(x: -sz.width / 2, y: -sz.height / 2)
        str.draw(at: at, withAttributes: [.font: font, .strokeColor: NSColor.black.withAlphaComponent(0.7), .strokeWidth: 6])
        str.draw(at: at, withAttributes: [.font: font, .foregroundColor: color])
        g.restoreGState()
    }

    static func textWidth(_ s: String, size: CGFloat) -> CGFloat {
        (s as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .semibold)]).width
    }
}

/// A spark off an electric arc.
struct ChargeSpark {
    var x: CGFloat, y: CGFloat, vx: CGFloat, vy: CGFloat
    var born: Double
    var life: Double
    var hot: Bool
}

// MARK: - ⚡ The charger went in

final class PowerSurgeTimeline {

    static let length: Double = 3.0
    static let plugIn: Double = 0.30          // the plug goes home (sparks)
    static let zap: Double = 0.40             // the bolt leaves it: the firm haptic
    static let zapArrive: Double = 0.60       // ...and reaches the battery
    static let fillEnd: Double = 1.65
    static let labelIn: Double = 1.0           // once the bolt has gone

    var width: CGFloat = 988
    /// The battery's level when it went in, if the host knows it (the fill rises to it); nil fills it all the way.
    var percent: Int?
    var random: () -> CGFloat = { .random(in: 0...1) }
    var onHaptic: ((Bool) -> Void)?

    private(set) var t: Double = 0
    private(set) var sparks: [ChargeSpark] = []
    var finished: Bool { t >= Self.length }

    func begin() { t = 0; sparks = [] }

    /// When the bolt's tip passes the mug (its jolt).
    var joltAt: Double { Self.time(atX: PowerSurgeArt.mugFeet(width: width).x, width: width) }

    /// When the bolt's tip passes `x`.
    static func time(atX x: CGFloat, width w: CGFloat) -> Double {
        let (a, b) = PowerSurgeArt.boltEnds(width: w)
        let u = Double(min(max((a.x - x) / max(a.x - b.x, 1), 0), 1))
        return zap + (zapArrive - zap) * pow(u, 1 / 0.8)
    }

    func advance(to newT: Double) {
        let old = t
        guard newT > old else { return }
        func crossed(_ x: Double) -> Bool { x > old && x <= newT }
        if crossed(Self.plugIn) {
            let c = PowerSurgeArt.boltEnds(width: width).from
            for _ in 0..<12 { sparks.append(spark(at: c, born: Self.plugIn, speed: 55)) }
        }
        if crossed(Self.zap) {
            onHaptic?(true)
            // sparks fly off the arc as its tip passes each point
            let (a, b) = PowerSurgeArt.boltEnds(width: width)
            let n = 44
            for i in 0..<n {
                let x = a.x + (b.x - a.x) * (CGFloat(i) + random()) / CGFloat(n)
                let y = 15 + (random() - 0.5) * 10
                sparks.append(spark(at: CGPoint(x: x, y: y), born: Self.time(atX: x, width: width), speed: 70))
            }
            for _ in 0..<14 { sparks.append(spark(at: b, born: Self.zapArrive, speed: 60)) }
        }
        // small steps, so a late frame throws them no further than on time
        var at = old
        while at < newT - 1e-9 {
            let dt = min(newT - at, 1.0 / 60)
            at += dt
            for i in sparks.indices where sparks[i].born <= at {
                sparks[i].vy += 190 * CGFloat(dt)
                sparks[i].x += sparks[i].vx * CGFloat(dt)
                sparks[i].y += sparks[i].vy * CGFloat(dt)
            }
        }
        sparks.removeAll { newT > $0.born + $0.life || $0.y > 34 }
        t = newT
    }

    private func spark(at p: CGPoint, born: Double, speed: CGFloat) -> ChargeSpark {
        let a = random() * 2 * .pi
        let v = speed * (0.35 + 0.65 * random())
        return ChargeSpark(x: p.x, y: p.y, vx: cos(a) * v, vy: sin(a) * v * 0.7 - 25, born: born,
                           life: 0.35 + 0.35 * Double(random()), hot: random() < 0.5)
    }
}

enum PowerSurgeArt {

    static func batteryRect(width w: CGFloat) -> NSRect { NSRect(x: 14, y: 7, width: 40, height: 16) }
    static func mugFeet(width w: CGFloat) -> CGPoint { CGPoint(x: (w / 2).rounded(), y: PowerMomentArt.floorY) }
    static func socketX(width w: CGFloat) -> CGFloat { w - 40 }
    /// The arc runs from the socket's face to the battery's terminal.
    static func boltEnds(width w: CGFloat) -> (from: CGPoint, to: CGPoint) {
        let r = batteryRect(width: w)
        return (CGPoint(x: socketX(width: w) - 1, y: 15), CGPoint(x: r.maxX + 3.2, y: 15))
    }

    /// The jagged arc, re-struck 20 times a second (it flickers), as points from the socket to the battery.
    static func boltPoints(width w: CGFloat, seed: Int) -> [CGPoint] {
        let (a, b) = boltEnds(width: w)
        let n = max(4, Int((a.x - b.x) / 15))
        return (0...n).map { i in
            let x = a.x + (b.x - a.x) * CGFloat(i) / CGFloat(n) + (i == 0 || i == n ? 0 : (PowerMomentArt.noise(i, seed, 1) - 0.5) * 6)
            let y = i == 0 || i == n ? a.y : min(26, max(4, a.y + (PowerMomentArt.noise(i, seed) - 0.5) * 17))
            return CGPoint(x: x, y: y)
        }
    }

    static func draw(_ s: PowerSurgeTimeline, in b: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let w = b.width, h = b.height, t = s.t
        typealias A = PowerMomentArt
        g.saveGState()
        g.translateBy(x: b.minX, y: b.minY)
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: w, height: h)).addClip()

        // the club, a little bluer: the charge is coming
        A.wall(width: w, height: h, top: NSColor(srgbRed: 0.04, green: 0.02, blue: 0.11, alpha: 1),
               bottom: NSColor(srgbRed: 0.10, green: 0.05, blue: 0.22, alpha: 1))
        NSColor.white.withAlphaComponent(0.07).setFill()
        NSRect(x: 0, y: A.floorY + 0.3, width: w, height: 0.7).fill()

        // the battery fills once the bolt reaches it
        let br = batteryRect(width: w)
        let target = s.percent.map { CGFloat(max(8, min(100, $0))) / 100 } ?? 1
        let fill = target * A.smooth((t - PowerSurgeTimeline.zapArrive) / (PowerSurgeTimeline.fillEnd - PowerSurgeTimeline.zapArrive))
        let charged = t >= PowerSurgeTimeline.zapArrive
        if charged {
            let pulse = CGFloat(0.5 + 0.5 * sin((t - PowerSurgeTimeline.zapArrive) * 7))
            A.glow(at: CGPoint(x: br.midX, y: br.midY), radius: 34, color: A.green, alpha: 0.18 + 0.12 * pulse)
        }
        let sweep: CGFloat? = t > PowerSurgeTimeline.fillEnd ? CGFloat((t - PowerSurgeTimeline.fillEnd).truncatingRemainder(dividingBy: 0.9) / 0.9) : nil
        A.battery(br, level: fill, fill: A.green, outline: charged ? NSColor(srgbRed: 0.75, green: 1, blue: 0.80, alpha: 1) : NSColor(white: 0.75, alpha: 1), sweep: sweep)
        if charged { A.boltGlyph(at: CGPoint(x: br.midX, y: br.midY), height: 11, fill: .white, edge: NSColor.black.withAlphaComponent(0.7)) }
        if t >= PowerSurgeTimeline.labelIn {
            let pop = A.backOut((t - PowerSurgeTimeline.labelIn) / 0.3)
            let text = "⚡ Charging" + (s.percent.map { "  \($0)%" } ?? "")
            A.caption(text, at: NSPoint(x: br.maxX + 12, y: 15), size: 13, pop: pop)
        }

        // the socket and the plug at the right end
        drawSocketAndPlug(t, width: w)

        // the mug in the middle: jolted as the bolt goes through, then a grin
        let jolt = s.joltAt
        let (pose, feet, zapped) = mug(t, jolt: jolt, width: w)
        if zapped > 0 { A.glow(at: CGPoint(x: feet.x - 2, y: feet.y - 9), radius: 24, color: A.electric, alpha: 0.55 * zapped) }
        MascotArt.draw(pose, feet: feet, height: 17)
        if zapped > 0 { drawElectricSteam(feet: CGPoint(x: feet.x + pose.jitter, y: feet.y - pose.lift), t: t, alpha: zapped) }

        // the bolt: it grows from the plug to the battery, flickers, fades; then little crackles
        drawBolt(t, width: w)
        drawSparks(s.sparks, t: t)

        // the flash of the zap (and a smaller one when it lands)
        var flash: CGFloat = 0
        if t >= PowerSurgeTimeline.zap { flash = max(flash, 0.75 * CGFloat(exp(-(t - PowerSurgeTimeline.zap) / 0.07))) }
        if t >= PowerSurgeTimeline.zapArrive { flash = max(flash, 0.35 * CGFloat(exp(-(t - PowerSurgeTimeline.zapArrive) / 0.09))) }
        if flash > 0.01 {
            NSColor(srgbRed: 0.88, green: 0.95, blue: 1, alpha: flash).setFill()
            NSRect(x: 0, y: 0, width: w, height: h).fill()
        }

        A.shade(max(1 - A.smooth(t / 0.15), A.smooth((t - (PowerSurgeTimeline.length - 0.35)) / 0.35)), width: w, height: h)
        g.restoreGState()
    }

    /// The mug: curious at the plug, JOLTED as the bolt passes (eyes wide, shaking, steam on end), then a grin and a hop.
    /// `zapped` 0 ... 1: how electrified it looks.
    static func mug(_ t: Double, jolt: Double, width w: CGFloat) -> (pose: MascotPose, feet: CGPoint, zapped: CGFloat) {
        var p = MascotPose()
        let feet = mugFeet(width: w)
        let since = t - jolt
        var zapped: CGFloat = 0
        if t < PowerSurgeTimeline.plugIn {
            p.look = 1
        } else if since < 0 {
            p.mood = .surprised; p.look = 1                               // the plug went in: what was that?
        } else if since < 0.6 {
            p.mood = .shouting                                            // ZAP: eyes wide, mouth open
            p.jitter = (Int(t * 60) % 2 == 0 ? 1 : -1) * 1.3 * CGFloat(1 - since / 0.6)
            p.lift = 2.5 * CGFloat(sin(.pi * min(1, since / 0.3)))
            p.squash = -0.25 * CGFloat(max(0, 1 - since / 0.3))
            zapped = 1 - A_smooth((since - 0.35) / 0.25)
        } else if since < 0.95 {
            p.mood = .surprised; p.blink = since > 0.75 && since < 0.85 ? 1 : 0
        } else {
            let u = (since - 0.95) / 0.45
            p.mood = u < 1.3 ? .excited : .happy                          // then a grin, and a hop
            if u > 0 && u < 1 { p.lift = 3 * CGFloat(sin(.pi * u)); p.squash = -0.15 * CGFloat(sin(.pi * u)) }
            p.look = -0.6                                                 // admiring the battery filling up
            if u > 1.4 { p.wave = CGPoint(x: 1, y: CGFloat(sin((t - jolt) * 9))) }
        }
        return (p, feet, zapped)
    }

    private static func A_smooth(_ x: Double) -> CGFloat { PowerMomentArt.smooth(x) }

    /// Steam standing on end: three jagged sparks of white above the cup.
    static func drawElectricSteam(feet: CGPoint, t: Double, alpha a: CGFloat) {
        let seed = Int(t * 24)
        for (i, dx) in [-5.0, -2.1, 0.8].enumerated() {
            let p = NSBezierPath()
            var y = feet.y - 15.6
            var x = feet.x + CGFloat(dx)
            p.move(to: NSPoint(x: x, y: y))
            for k in 0..<4 {
                y -= 2.0
                x += (k % 2 == 0 ? 1 : -1) * (0.9 + PowerMomentArt.noise(i, k, seed) * 0.8)
                p.line(to: NSPoint(x: x, y: y))
            }
            p.lineJoinStyle = .miter; p.lineCapStyle = .round
            PowerMomentArt.electric.withAlphaComponent(0.5 * a).setStroke(); p.lineWidth = 2.4; p.stroke()
            NSColor.white.withAlphaComponent(a).setStroke(); p.lineWidth = 1.0; p.stroke()
        }
    }

    /// A wall socket in profile at the right end, and the plug sliding in from the bar's edge on its cable.
    static func drawSocketAndPlug(_ t: Double, width w: CGFloat) {
        let sx = socketX(width: w)
        // the socket: a white block on the wall, its face (with the slots) toward the plug
        let block = NSRect(x: sx, y: 7.5, width: 7, height: 15)
        PowerMomentArt.gradientFill(NSBezierPath(roundedRect: block, xRadius: 1.6, yRadius: 1.6), NSColor(white: 0.97, alpha: 1), NSColor(white: 0.78, alpha: 1))
        NSColor(white: 0.35, alpha: 1).setStroke()
        let edge = NSBezierPath(roundedRect: block, xRadius: 1.6, yRadius: 1.6); edge.lineWidth = 0.6; edge.stroke()
        NSColor(white: 0.25, alpha: 1).setFill()
        for y in [11.6, 16.4] as [CGFloat] { NSRect(x: block.maxX - 1.4, y: y, width: 1.4, height: 1.2).fill() }
        // the plug: in from the right, the prongs go home at plugIn
        let k = PowerMomentArt.smooth(t / PowerSurgeTimeline.plugIn)
        let slide = (1 - k) * 42
        let px = block.maxX + 3.2 + slide                                 // the plug body's left face
        let cable = NSBezierPath()
        cable.move(to: NSPoint(x: px + 9, y: 15))
        cable.curve(to: NSPoint(x: w + 4, y: 24), controlPoint1: NSPoint(x: px + 20, y: 15), controlPoint2: NSPoint(x: w - 10, y: 24))
        cable.lineCapStyle = .round
        NSColor(white: 0.1, alpha: 1).setStroke(); cable.lineWidth = 3.4; cable.stroke()
        NSColor(white: 0.92, alpha: 1).setStroke(); cable.lineWidth = 2.2; cable.stroke()
        NSColor(srgbRed: 0.80, green: 0.82, blue: 0.86, alpha: 1).setFill()
        for y in [11.6, 16.4] as [CGFloat] { NSRect(x: px - 3.6, y: y, width: 3.8, height: 1.2).fill() }
        let body = NSBezierPath(roundedRect: NSRect(x: px, y: 10.2, width: 9, height: 9.6), xRadius: 2.2, yRadius: 2.2)
        PowerMomentArt.gradientFill(body, NSColor(white: 1, alpha: 1), NSColor(white: 0.80, alpha: 1))
        NSColor(white: 0.30, alpha: 1).setStroke(); body.lineWidth = 0.6; body.stroke()
        NSColor(white: 0.62, alpha: 1).setFill()
        for i in 0..<3 { NSRect(x: px + 5.4 + CGFloat(i) * 1.1, y: 11.6, width: 0.5, height: 6.8).fill() }   // the grip
    }

    static func drawBolt(_ t: Double, width w: CGFloat) {
        guard t >= PowerSurgeTimeline.zap, let g = NSGraphicsContext.current?.cgContext else { return }
        let seed = Int(t * 20)
        let pts = boltPoints(width: w, seed: seed)
        let (a, b) = boltEnds(width: w)
        let u = min(1, (t - PowerSurgeTimeline.zap) / (PowerSurgeTimeline.zapArrive - PowerSurgeTimeline.zap))
        let tipX = a.x + (b.x - a.x) * CGFloat(pow(u, 0.8))
        var alpha: CGFloat = 1
        if t > PowerSurgeTimeline.zapArrive {
            alpha = (Int(t * 30) % 3 == 0 ? 0.55 : 1) * (1 - PowerMomentArt.smooth((t - 0.85) / 0.3))
        }
        g.saveGState()
        g.setBlendMode(.plusLighter)
        if alpha > 0.01 {
            let path = NSBezierPath()
            path.move(to: pts[0])
            for i in 1..<pts.count {
                let p = pts[i]
                if p.x >= tipX { path.line(to: p); continue }
                let q = pts[i - 1]
                let f = (q.x - tipX) / max(q.x - p.x, 0.01)
                path.line(to: NSPoint(x: tipX, y: q.y + (p.y - q.y) * f))
                break
            }
            // a few short branches off the main arc
            for i in 1..<(pts.count - 1) where PowerMomentArt.noise(i, seed, 7) < 0.22 && pts[i].x > tipX {
                var p = pts[i]
                let dir: CGFloat = PowerMomentArt.noise(i, seed, 9) < 0.5 ? -1 : 1
                path.move(to: p)
                for k in 0..<3 {
                    p = CGPoint(x: p.x - 3.5 - PowerMomentArt.noise(i, k, seed) * 3, y: min(28, max(2, p.y + dir * (2.2 + PowerMomentArt.noise(k, i, seed) * 2))))
                    path.line(to: p)
                }
            }
            path.lineJoinStyle = .miter; path.lineCapStyle = .round
            PowerMomentArt.electric.withAlphaComponent(0.22 * alpha).setStroke(); path.lineWidth = 7; path.stroke()
            PowerMomentArt.electric.withAlphaComponent(0.65 * alpha).setStroke(); path.lineWidth = 3; path.stroke()
            NSColor.white.withAlphaComponent(alpha).setStroke(); path.lineWidth = 1.3; path.stroke()
            // the bright head of the arc as it travels
            if u < 1 { PowerMomentArt.glow(at: CGPoint(x: tipX, y: 15), radius: 14, color: .white, alpha: 0.9) }
        }
        // after it has gone: little crackles at the battery and round the mug
        if t > 1.0 && t < 2.5 {
            let br = batteryRect(width: w)
            for (i, c) in [CGPoint(x: br.maxX + 4, y: 13), CGPoint(x: br.minX - 3, y: 18)].enumerated()
            where PowerMomentArt.noise(i, Int(t * 12), 3) < 0.45 {
                let p = NSBezierPath(); p.move(to: c)
                for k in 1...3 { p.line(to: NSPoint(x: c.x + CGFloat(k) * 2.2 * (i == 0 ? 1 : -1), y: c.y + (PowerMomentArt.noise(k, Int(t * 12), i) - 0.5) * 5)) }
                PowerMomentArt.electric.withAlphaComponent(0.8).setStroke(); p.lineWidth = 0.9; p.stroke()
            }
        }
        g.restoreGState()
    }

    static func drawSparks(_ sparks: [ChargeSpark], t: Double) {
        for s in sparks where t >= s.born {
            let age = (t - s.born) / s.life
            let a = CGFloat(max(0, 1 - age))
            let c = s.hot ? PowerMomentArt.spark : NSColor.white
            let streak = NSBezierPath()
            streak.move(to: NSPoint(x: s.x, y: s.y))
            streak.line(to: NSPoint(x: s.x - s.vx * 0.025, y: s.y - s.vy * 0.025))
            streak.lineCapStyle = .round
            c.withAlphaComponent(a).setStroke(); streak.lineWidth = 1.0; streak.stroke()
        }
    }
}

final class PowerSurgeScene: PowerMomentView {

    static let length = PowerSurgeTimeline.length

    let timeline = PowerSurgeTimeline()
    /// Her battery's level as the charger went in, if the host knows it: the fill rises to it and the label shows it.
    var percent: Int? {
        get { timeline.percent }
        set { timeline.percent = newValue; needsDisplay = true }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        timeline.onHaptic = { [weak self] firm in self?.onHaptic?(firm) }
    }

    required init?(coder: NSCoder) { fatalError("PowerSurgeScene is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    }

    override var sceneName: String { "power surge" }
    override var sceneLength: Double { PowerSurgeTimeline.length }
    override var sceneTime: Double { timeline.t }
    override func sceneBegin() {
        timeline.random = random
        if bounds.width > 10 { timeline.width = bounds.width }
        timeline.begin()
    }
    override func sceneAdvance(to t: Double) {
        if bounds.width > 10 { timeline.width = bounds.width }
        timeline.advance(to: t)
    }
    override func drawScene(in b: NSRect) { PowerSurgeArt.draw(timeline, in: b) }
}

// MARK: - 💪 Fully charged

final class FullChargeTimeline {

    static let length: Double = 3.5
    static let topUp: Double = 0.32           // the last segment lights (a light haptic)
    static let armsUp: Double = 0.55          // out come the arms, with a hop
    static let labelIn: Double = 0.85
    static let flexes: [Double] = [1.05, 1.65, 2.25, 2.85]
    static let flexLength: Double = 0.45

    var width: CGFloat = 988
    var random: () -> CGFloat = { .random(in: 0...1) }
    var onHaptic: ((Bool) -> Void)?

    private(set) var t: Double = 0
    private(set) var confetti: [ConfettiPiece] = []
    private(set) var stars: [(x: CGFloat, y: CGFloat, size: CGFloat, phase: Double)] = []
    var finished: Bool { t >= Self.length }

    func begin() {
        t = 0
        confetti = []
        stars = (0..<16).map { i in
            (x: (CGFloat(i) + 0.2 + 0.6 * random()) / 16, y: 4 + 20 * random(), size: 1.3 + 1.3 * random(), phase: Double(random()) * 1.3)
        }
    }

    func advance(to newT: Double) {
        let old = t
        guard newT > old else { return }
        func crossed(_ x: Double) -> Bool { x > old && x <= newT }
        let layout = FullChargeArt.layout(width: width)
        if crossed(Self.topUp) {
            onHaptic?(false)
            confetti += MascotArt.burst(at: CGPoint(x: layout.battery.midX, y: layout.battery.minY), rand: random).prefix(16)
        }
        if crossed(Self.labelIn) {
            confetti += MascotArt.burst(at: CGPoint(x: layout.labelX + layout.labelWidth / 2, y: 8), rand: random)
        }
        // small steps (the clock's own), so a late frame throws the confetti no further than on time
        var left = newT - old
        while left > 1e-9 {
            let dt = min(left, 1.0 / 60)
            MascotArt.step(&confetti, dt: CGFloat(dt))
            left -= dt
        }
        t = newT
    }

    /// 0 ... 1 ... 0 through a flex (the biceps pump), and which flex it is.
    var flex: (pump: CGFloat, index: Int?) {
        for (i, f) in Self.flexes.enumerated() where t >= f && t < f + Self.flexLength {
            return (CGFloat(sin(.pi * (t - f) / Self.flexLength)), i)
        }
        return (0, nil)
    }
}

enum FullChargeArt {

    static let label = "Fully charged 💪"
    static let labelSize: CGFloat = 13.5
    static let mugHeight: CGFloat = 19

    /// The group in the middle of the bar: the mug (arms out), the battery, the words.
    static func layout(width w: CGFloat) -> (mugFeet: CGPoint, battery: NSRect, labelX: CGFloat, labelWidth: CGFloat) {
        let lw = PowerMomentArt.textWidth(label, size: labelSize)
        let mugW: CGFloat = 34, bw: CGFloat = 46, gap: CGFloat = 16
        let total = mugW + gap + bw + 3 + gap + lw
        let x0 = ((w - total) / 2).rounded()
        return (CGPoint(x: x0 + 18, y: PowerMomentArt.floorY), NSRect(x: x0 + mugW + gap, y: 6.5, width: bw, height: 17),
                x0 + mugW + gap + bw + 3 + gap, lw)
    }

    static func draw(_ s: FullChargeTimeline, in b: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        typealias A = PowerMomentArt
        let w = b.width, h = b.height, t = s.t
        g.saveGState()
        g.translateBy(x: b.minX, y: b.minY)
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: w, height: h)).addClip()

        A.wall(width: w, height: h, top: NSColor(srgbRed: 0.03, green: 0.07, blue: 0.08, alpha: 1),
               bottom: NSColor(srgbRed: 0.06, green: 0.16, blue: 0.13, alpha: 1))
        NSColor.white.withAlphaComponent(0.07).setFill()
        NSRect(x: 0, y: A.floorY + 0.3, width: w, height: 0.7).fill()

        // a green wave runs down the whole bar as it tops up
        if t > FullChargeTimeline.topUp && t < FullChargeTimeline.topUp + 0.8 {
            let u = CGFloat((t - FullChargeTimeline.topUp) / 0.8)
            let x = -50 + (w + 100) * u
            g.saveGState()
            g.setBlendMode(.plusLighter)
            let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [A.green.withAlphaComponent(0).cgColor,
                                  A.green.withAlphaComponent(0.30).cgColor, A.green.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 0.6, 1])!
            g.drawLinearGradient(grad, start: CGPoint(x: x - 60, y: 0), end: CGPoint(x: x + 30, y: 0), options: [])
            g.restoreGState()
        }
        // twinkles all along the bar
        let lit = A.smooth((t - FullChargeTimeline.topUp) / 0.5)
        if lit > 0 {
            for st in s.stars {
                let u = ((t + st.phase).truncatingRemainder(dividingBy: 1.3)) / 1.3
                let k = CGFloat(sin(.pi * u))
                A.twinkle(at: CGPoint(x: st.x * w, y: st.y), size: st.size * k * lit,
                          color: (st.phase > 0.65 ? NSColor(srgbRed: 1, green: 0.9, blue: 0.45, alpha: 1) : NSColor.white).withAlphaComponent(0.85))
            }
        }

        let L = layout(width: w)
        // the battery: four segments, then the fifth pops in; full, it glows and a light runs across it
        let full = t >= FullChargeTimeline.topUp
        let pop = full ? CGFloat(exp(-(t - FullChargeTimeline.topUp) / 0.12)) : 0
        A.glow(at: CGPoint(x: L.battery.midX, y: L.battery.midY), radius: 40, color: A.green, alpha: full ? 0.22 + 0.25 * pop : 0.06)
        let sweep: CGFloat? = full ? CGFloat((t - FullChargeTimeline.topUp).truncatingRemainder(dividingBy: 1.1) / 1.1) : nil
        A.battery(L.battery, level: full ? 1 : 0.8, fill: A.green, outline: full ? NSColor(srgbRed: 0.80, green: 1, blue: 0.84, alpha: 1) : NSColor(white: 0.8, alpha: 1),
                  sweep: sweep, text: full ? "100%" : "80%")
        if pop > 0.02 {
            NSColor.white.withAlphaComponent(0.7 * pop).setFill()
            NSBezierPath(roundedRect: L.battery.insetBy(dx: -1, dy: -1), xRadius: 3.5, yRadius: 3.5).fill()
        }

        // the mug, flexing
        let (pose, arms) = mug(s)
        let feet = L.mugFeet
        MascotArt.draw(pose, feet: feet, height: mugHeight)
        if arms.raise > 0.01 { drawArms(pose: pose, feet: feet, height: mugHeight, raise: arms.raise, pump: arms.pump) }
        if let i = s.flex.index {
            let age = CGFloat(t - FullChargeTimeline.flexes[i]) * 1.1
            for sx in [-1.0, 1.0] as [CGFloat] {
                let fist = fistPoint(pose: pose, feet: feet, height: mugHeight, side: sx, raise: 1, pump: arms.pump)
                MascotArt.drawSparkles(age: age, feet: CGPoint(x: fist.x + sx * 2, y: fist.y + 9), scale: 0.5)
            }
        }

        // the words
        if t >= FullChargeTimeline.labelIn {
            A.caption(label, at: NSPoint(x: L.labelX, y: 15), size: labelSize, pop: A.backOut((t - FullChargeTimeline.labelIn) / 0.32))
        }
        MascotArt.drawConfetti(s.confetti)

        A.shade(max(1 - A.smooth(t / 0.25), A.smooth((t - (FullChargeTimeline.length - 0.4)) / 0.4)), width: w, height: h)
        g.restoreGState()
    }

    /// The mug's pose, and its arms: `raise` 0 (none) ... 1 (a double biceps), `pump` 0 ... 1 through each flex.
    static func mug(_ s: FullChargeTimeline) -> (pose: MascotPose, arms: (raise: CGFloat, pump: CGFloat)) {
        let t = s.t
        var p = MascotPose()
        p.mood = t < FullChargeTimeline.topUp ? .neutral : .happy
        p.look = t < FullChargeTimeline.armsUp ? 1 : 0
        let hop = (t - FullChargeTimeline.armsUp) / 0.45
        if hop > 0 && hop < 1 { p.lift = 3.2 * CGFloat(sin(.pi * hop)); p.squash = -0.15 * CGFloat(sin(.pi * hop)); p.mood = .excited }
        let raise = PowerMomentArt.smooth((t - FullChargeTimeline.armsUp - 0.1) / 0.3)
        let (pump, index) = s.flex
        if let i = index {
            p.squash = 0.22 * pump                                         // it tenses, and shows off
            p.mood = [MascotMood.excited, .wink, .excited, .happy][i % 4]
        }
        return (p, (raise, pump))
    }

    /// Where a fist is (side -1 left, +1 right), in the bar's points: the same transform as the mug.
    static func fistPoint(pose: MascotPose, feet: CGPoint, height h: CGFloat, side sx: CGFloat, raise r: CGFloat, pump: CGFloat) -> CGPoint {
        let k = h / 17
        let down = CGPoint(x: sx * 10.0, y: -1.8), up = CGPoint(x: sx * 12.0, y: -14.4 - 0.7 * pump)
        let q = CGPoint(x: down.x + (up.x - down.x) * r, y: down.y + (up.y - down.y) * r)
        return CGPoint(x: feet.x + pose.jitter + (q.x - 2.1) * (1 + 0.2 * pose.squash) * k, y: feet.y - pose.lift + q.y * (1 - 0.2 * pose.squash) * k)
    }

    /// Two little arms in a double-biceps pose: shoulder, elbow out, forearm up, a bicep that bulges on each pump, fists.
    static func drawArms(pose: MascotPose, feet: CGPoint, height h: CGFloat, raise r: CGFloat, pump: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let k = h / 17
        g.saveGState()
        g.translateBy(x: feet.x + pose.jitter, y: feet.y - pose.lift)
        g.scaleBy(x: (1 + 0.2 * pose.squash) * k, y: (1 - 0.2 * pose.squash) * k)
        g.translateBy(x: -2.1, y: 0)
        for sx in [-1.0, 1.0] as [CGFloat] {
            let shoulder = CGPoint(x: sx * 7.0, y: -7.6)
            let elbowDown = CGPoint(x: sx * 9.4, y: -4.6), elbowUp = CGPoint(x: sx * 13.2, y: -8.6)
            let fistDown = CGPoint(x: sx * 10.0, y: -1.8), fistUp = CGPoint(x: sx * 12.0, y: -14.4 - 0.7 * pump)
            func mix(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * r, y: a.y + (b.y - a.y) * r) }
            let elbow = mix(elbowDown, elbowUp), fist = mix(fistDown, fistUp)
            let arm = NSBezierPath()
            arm.move(to: shoulder); arm.line(to: elbow); arm.line(to: fist)
            arm.lineCapStyle = .round; arm.lineJoinStyle = .round
            MascotArt.mugEdge.setStroke(); arm.lineWidth = 3.5; arm.stroke()
            PowerMomentArt.cream.setStroke(); arm.lineWidth = 2.2; arm.stroke()
            // the bicep: a bump on top of the upper arm, bigger on each pump
            if r > 0.4 {
                let m = CGPoint(x: shoulder.x + (elbow.x - shoulder.x) * 0.58, y: shoulder.y + (elbow.y - shoulder.y) * 0.58 - (0.9 + 0.7 * pump) * r)
                let br = (1.5 + 0.9 * pump) * min(1, (r - 0.4) / 0.4)
                let bump = NSBezierPath(ovalIn: NSRect(x: m.x - br, y: m.y - br * 0.85, width: 2 * br, height: 1.7 * br))
                PowerMomentArt.cream.setFill(); bump.fill()
                MascotArt.mugEdge.setStroke(); bump.lineWidth = 0.6; bump.stroke()
                NSColor.white.withAlphaComponent(0.6).setFill()
                NSBezierPath(ovalIn: NSRect(x: m.x - br * 0.45, y: m.y - br * 0.55, width: br * 0.6, height: br * 0.4)).fill()
            }
            MascotArt.mugEdge.setFill(); NSBezierPath(ovalIn: NSRect(x: fist.x - 2.2, y: fist.y - 2.2, width: 4.4, height: 4.4)).fill()
            NSColor(srgbRed: 0.98, green: 0.90, blue: 0.78, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: fist.x - 1.6, y: fist.y - 1.6, width: 3.2, height: 3.2)).fill()
        }
        g.restoreGState()
    }
}

final class FullChargeScene: PowerMomentView {

    static let length = FullChargeTimeline.length

    let timeline = FullChargeTimeline()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        timeline.onHaptic = { [weak self] firm in self?.onHaptic?(firm) }
    }

    required init?(coder: NSCoder) { fatalError("FullChargeScene is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    }

    override var sceneName: String { "full charge" }
    override var sceneLength: Double { FullChargeTimeline.length }
    override var sceneTime: Double { timeline.t }
    override func sceneBegin() {
        timeline.random = random
        if bounds.width > 10 { timeline.width = bounds.width }
        timeline.begin()
    }
    override func sceneAdvance(to t: Double) {
        if bounds.width > 10 { timeline.width = bounds.width }
        timeline.advance(to: t)
    }
    override func drawScene(in b: NSRect) { FullChargeArt.draw(timeline, in: b) }
}

// MARK: - 🔌 Code blue: plug me in!

final class CodeBlueCableTimeline {

    static let length: Double = 5.0           // exactly
    static let bubbleIn: Double = 0.30
    static let enter: Double = 0.25           // she bursts in from the right edge...
    static let yank: Double = 3.55            // ...and the cable runs out (a light haptic)

    var width: CGFloat = 988
    var percent: Int = 5
    var onHaptic: ((Bool) -> Void)?

    private(set) var t: Double = 0
    var finished: Bool { t >= Self.length }

    func begin() { t = 0 }

    func advance(to newT: Double) {
        let old = t
        guard newT > old else { return }
        if Self.yank > old && Self.yank <= newT { onHaptic?(false) }
        t = newT
    }
}

enum CodeBlueCableArt {

    typealias A = PowerMomentArt
    static let floorY: CGFloat = 27.6
    static let socket = NSRect(x: 31, y: 10.5, width: 17, height: 16)
    static let beacon = CGPoint(x: 15, y: 7.5)
    /// Where she stands when the cable runs out: her plug a hand's width short of the socket.
    static let stopX: CGFloat = socket.maxX + 30
    static func batteryRect(width w: CGFloat) -> NSRect { NSRect(x: stopX + 36, y: 4.5, width: 36, height: 15) }
    static let bubbleText = "🔌 Plug me in!"
    static let bubbleSize: CGFloat = 11.5

    /// Seconds into her walk cycle (DoctorArt's walk runs at 2 strides a second; she goes faster).
    static func legTime(_ t: Double) -> Double {
        let y = CodeBlueCableTimeline.yank
        return 2.4 * min(t, y) + 3.3 * max(0, t - y)
    }

    /// Where she is: in from the right edge at a sprint, yanked back when the cable runs out, then straining.
    static func doctorX(_ t: Double, width w: CGFloat) -> CGFloat {
        let e = CodeBlueCableTimeline.enter, y = CodeBlueCableTimeline.yank
        let start = w + 16
        if t < y {
            let u = CGFloat(max(0, (t - e) / (y - e)))
            return start + (stopX - start) * u
        }
        let s = t - y
        let jerk = 6 * CGFloat(sin(min(s / 0.12, 1) * .pi / 2) * exp(-s / 0.32))
        let settle = 2.5 * CGFloat(1 - exp(-s / 0.15))
        let scrabble = 0.7 * CGFloat(sin(2 * .pi * 7 * s)) * min(1, CGFloat(s / 0.3))
        return stopX + jerk + settle + scrabble
    }

    /// DoctorArt's walk, the same sums: where her leading hand (B) and her head are. She faces left.
    static func walkPoint(_ q0: CGPoint, x: CGFloat, legT ft: Double, isHand: Bool) -> CGPoint {
        let s = CGFloat(sin(2 * .pi * ft * 2.0))
        let bob = 0.5 * abs(s)
        var q = q0
        if isHand {
            let armB = (16 - 13 * s) * .pi / 180
            q = CGPoint(x: 4.6 + sin(armB) * 5.1, y: -13.0 - bob + 1.5 + cos(armB) * 5.1)
        } else {
            q.y -= bob
        }
        let a = (3.5 + 2.2 * s) * .pi / 180
        let r = CGPoint(x: q.x * cos(a) - q.y * sin(a), y: q.x * sin(a) + q.y * cos(a))
        return CGPoint(x: x + r.x * 0.92 * -1, y: floorY + r.y * 0.92)
    }

    static func hand(_ t: Double, width w: CGFloat) -> CGPoint {
        walkPoint(.zero, x: doctorX(t, width: w), legT: legTime(t), isHand: true)
    }
    static func head(_ t: Double, width w: CGFloat) -> CGPoint {
        walkPoint(CGPoint(x: 0, y: -17.5), x: doctorX(t, width: w), legT: legTime(t), isHand: false)
    }

    /// The alarm: 0 ... 1, pulsing (0.75 s).
    static func alarm(_ t: Double) -> CGFloat { CGFloat(0.5 - 0.5 * cos(2 * .pi * t / 0.75)) }

    static func draw(_ s: CodeBlueCableTimeline, in b: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let w = b.width, h = b.height, t = s.t
        g.saveGState()
        g.translateBy(x: b.minX, y: b.minY)
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: w, height: h)).addClip()

        // code blue: a deep blue ward, washed red with every pulse of the alarm
        let p = alarm(t)
        A.wall(width: w, height: h, top: NSColor(srgbRed: 0.02, green: 0.05, blue: 0.16, alpha: 1),
               bottom: NSColor(srgbRed: 0.05, green: 0.10, blue: 0.27, alpha: 1))
        NSColor(srgbRed: 1, green: 0.10, blue: 0.14, alpha: 0.07 + 0.13 * p).setFill()
        NSRect(x: 0, y: 0, width: w, height: h).fill()
        A.glow(at: beacon, radius: 70, color: NSColor(srgbRed: 1, green: 0.15, blue: 0.18, alpha: 1), alpha: 0.15 + 0.45 * p)
        NSColor(srgbRed: 0.02, green: 0.03, blue: 0.09, alpha: 0.55).setFill()
        NSRect(x: 0, y: floorY + 0.6, width: w, height: h - floorY).fill()
        NSColor(srgbRed: 0.55, green: 0.70, blue: 1, alpha: 0.18).setFill()
        NSRect(x: 0, y: floorY + 0.4, width: w, height: 0.6).fill()

        drawBeacon(t, glow: p)
        drawSocket()

        // the battery, blinking red at her level, and what it begs
        let br = batteryRect(width: w)
        let on = Int(t * 2.6) % 2 == 0
        let level = CGFloat(max(1, min(100, s.percent))) / 100
        g.saveGState()
        g.setAlpha(on ? 1 : 0.4)
        A.glow(at: CGPoint(x: br.midX, y: br.midY), radius: 26, color: Palette.bad, alpha: on ? 0.35 : 0.1)
        A.battery(br, level: max(level, 0.04), fill: Palette.bad, outline: Palette.bad, segments: 1, text: "\(s.percent)%", textColor: .white)
        g.restoreGState()
        if t >= CodeBlueCableTimeline.bubbleIn { drawBubble(t, from: br) }

        // the cable, then her (in front of it), her plug, the sweat
        drawCable(t, width: w)
        drawDoctor(t, width: w)

        A.shade(max(1 - A.smooth(t / 0.25), A.smooth((t - (CodeBlueCableTimeline.length - 0.3)) / 0.3)), width: w, height: h)
        g.restoreGState()
    }

    /// A rotating red alarm light on the wall: a dome on a base, brightest at `glow` 1, beams sweeping.
    static func drawBeacon(_ t: Double, glow p: CGFloat) {
        let c = beacon
        // the beams: two wedges turning round the dome
        let th = CGFloat(t * 2 * .pi * 1.3)
        for k in 0..<2 {
            let a = th + CGFloat(k) * .pi
            let reach = 26 * cos(a)
            guard abs(reach) > 2 else { continue }
            let beam = NSBezierPath()
            beam.move(to: NSPoint(x: c.x, y: c.y))
            beam.line(to: NSPoint(x: c.x + reach, y: c.y - 6))
            beam.line(to: NSPoint(x: c.x + reach, y: c.y + 7))
            beam.close()
            NSColor(srgbRed: 1, green: 0.25, blue: 0.25, alpha: 0.22 * abs(cos(a))).setFill(); beam.fill()
        }
        let dome = NSBezierPath()
        dome.move(to: NSPoint(x: c.x - 5, y: c.y + 2.5))
        dome.curve(to: NSPoint(x: c.x + 5, y: c.y + 2.5), controlPoint1: NSPoint(x: c.x - 5, y: c.y - 5.2), controlPoint2: NSPoint(x: c.x + 5, y: c.y - 5.2))
        dome.close()
        A.gradientFill(dome, NSColor(srgbRed: 1, green: 0.55 + 0.4 * p, blue: 0.5 + 0.4 * p, alpha: 1), NSColor(srgbRed: 0.85, green: 0.05, blue: 0.10, alpha: 1))
        NSColor(srgbRed: 0.35, green: 0.02, blue: 0.05, alpha: 0.9).setStroke(); dome.lineWidth = 0.6; dome.stroke()
        NSColor.white.withAlphaComponent(0.7).setFill()
        NSBezierPath(ovalIn: NSRect(x: c.x - 3.2, y: c.y - 2.4, width: 1.6, height: 2.2)).fill()
        A.gradientFill(NSBezierPath(roundedRect: NSRect(x: c.x - 6.2, y: c.y + 2.3, width: 12.4, height: 2.6), xRadius: 0.8, yRadius: 0.8),
                       NSColor(white: 0.78, alpha: 1), NSColor(white: 0.45, alpha: 1))
    }

    /// The wall socket she is running for: a white plate, two round holes (Lebanon's plugs).
    static func drawSocket() {
        let r = socket
        NSColor.black.withAlphaComponent(0.35).setFill()
        NSBezierPath(roundedRect: r.offsetBy(dx: 0.8, dy: 1.0), xRadius: 3.2, yRadius: 3.2).fill()
        let plate = NSBezierPath(roundedRect: r, xRadius: 3.2, yRadius: 3.2)
        A.gradientFill(plate, NSColor(white: 0.98, alpha: 1), NSColor(white: 0.80, alpha: 1))
        NSColor(white: 0.45, alpha: 1).setStroke(); plate.lineWidth = 0.6; plate.stroke()
        let c = CGPoint(x: r.midX, y: r.midY)
        let well = NSBezierPath(ovalIn: NSRect(x: c.x - 5.6, y: c.y - 5.6, width: 11.2, height: 11.2))
        A.gradientFill(well, NSColor(white: 0.80, alpha: 1), NSColor(white: 0.93, alpha: 1))
        NSColor(white: 0.55, alpha: 1).setStroke(); well.lineWidth = 0.5; well.stroke()
        NSColor(white: 0.12, alpha: 1).setFill()
        for dx in [-2.5, 2.5] as [CGFloat] { NSBezierPath(ovalIn: NSRect(x: c.x + dx - 1.15, y: c.y - 1.15, width: 2.3, height: 2.3)).fill() }
    }

    /// "🔌 Plug me in!" from the battery: pops in, shakes when the cable runs out.
    static func drawBubble(_ t: Double, from br: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let font = NSFont.systemFont(ofSize: bubbleSize, weight: .bold)
        let str = bubbleText as NSString
        let sz = str.size(withAttributes: [.font: font])
        let box = NSRect(x: br.maxX + 9, y: 2.5, width: sz.width + 12, height: 17)
        let pop = A.backOut((t - CodeBlueCableTimeline.bubbleIn) / 0.3)
        let since = t - CodeBlueCableTimeline.yank
        let shake = since > 0 ? 1.6 * CGFloat(sin(2 * .pi * 16 * since) * exp(-since / 0.25)) : 0
        g.saveGState()
        g.translateBy(x: box.minX + shake, y: box.midY)
        let k = 0.6 + 0.4 * pop
        g.scaleBy(x: k, y: k)
        g.setAlpha(min(1, CGFloat((t - CodeBlueCableTimeline.bubbleIn) / 0.12)))
        let local = NSRect(x: 0, y: -box.height / 2, width: box.width, height: box.height)
        let bubble = NSBezierPath(roundedRect: local, xRadius: 7, yRadius: 7)
        // the tail points back at the battery
        let tail = NSBezierPath()
        tail.move(to: NSPoint(x: 1.5, y: -2.5)); tail.line(to: NSPoint(x: -6.5, y: 2.5)); tail.line(to: NSPoint(x: 2.5, y: 3.2)); tail.close()
        NSColor.white.setFill(); bubble.fill(); tail.fill()
        Palette.bad.setStroke(); bubble.lineWidth = 1.0; bubble.stroke()
        str.draw(at: NSPoint(x: 6, y: -sz.height / 2), withAttributes: [.font: font, .foregroundColor: NSColor(srgbRed: 0.10, green: 0.08, blue: 0.22, alpha: 1)])
        g.restoreGState()
    }

    /// The charging cable: from her plug back to the bar's right edge (the laptop). Loose on the floor while she runs,
    /// straight and twanging once it runs out.
    static func drawCable(_ t: Double, width w: CGFloat) {
        guard t >= CodeBlueCableTimeline.enter else { return }
        let hd = hand(t, width: w)
        let start = CGPoint(x: hd.x + 2.6, y: hd.y)                       // out of the back of the plug
        let end = CGPoint(x: w + 3, y: floorY - 4.5)
        let y0 = CodeBlueCableTimeline.yank
        let run = CGFloat(min(1, max(0, (t - CodeBlueCableTimeline.enter) / (y0 - CodeBlueCableTimeline.enter))))
        let taut = A.smooth((t - (y0 - 0.12)) / 0.12)
        let slack = 3.4 * (1 - run * run)
        let since = max(0, t - y0)
        let twang = 1.8 * CGFloat(exp(-since / 0.22) * sin(2 * .pi * 11 * since))
        let len = max(end.x - start.x, 1)
        let path = NSBezierPath()
        var x = start.x
        path.move(to: start)
        while x < end.x {
            x = min(end.x, x + 3)
            let d = x - start.x
            let floorLine = floorY - 0.9
            var ys = start.y + (floorLine - start.y) * A.smooth(Double(d / 10))
            let wave = pow(max(0, sin(x / 46 * 2 * .pi + 1.3)), 3)
            ys -= slack * wave * A.smooth(Double(d / 16))
            let line = start.y + (end.y - start.y) * (d / len)
            let yt = line + twang * sin(.pi * d / len)
            path.line(to: NSPoint(x: x, y: ys + (yt - ys) * taut))
        }
        path.lineCapStyle = .round; path.lineJoinStyle = .round
        NSColor(srgbRed: 0.05, green: 0.05, blue: 0.10, alpha: 1).setStroke(); path.lineWidth = 2.5; path.stroke()
        NSColor(white: 0.94, alpha: 1).setStroke(); path.lineWidth = 1.4; path.stroke()
    }

    /// The doctor (DoctorArt's own walk, faster, facing left), a motion trail while she sprints, her plug held out in
    /// front, sweat flying off.
    static func drawDoctor(_ t: Double, width w: CGFloat) {
        guard t >= CodeBlueCableTimeline.enter, let g = NSGraphicsContext.current?.cgContext else { return }
        let x = doctorX(t, width: w)
        let sprinting = t < CodeBlueCableTimeline.yank
        if sprinting {
            // speed lines and a fading trail behind her
            NSColor.white.withAlphaComponent(0.45).setStroke()
            for (i, dy) in [CGFloat(-15), -10, -5].enumerated() {
                let x0 = x + 9 + CGFloat(i % 2) * 3
                let l = NSBezierPath(); l.move(to: NSPoint(x: x0, y: floorY + dy)); l.line(to: NSPoint(x: x0 + 12, y: floorY + dy))
                l.lineWidth = 0.7; l.lineCapStyle = .round; l.stroke()
            }
            for (k, a) in [(14.0, 0.10), (7.0, 0.22)] as [(CGFloat, CGFloat)] {
                // the layer only as big as the figure (its clip and shadow), not the whole bar: the same pixels, cheaper at 60 fps
                g.saveGState(); g.setAlpha(a)
                g.beginTransparencyLayer(in: CGRect(x: x + k - 18, y: 0, width: 36, height: floorY + 2), auxiliaryInfo: nil)
                figure(x: x + k, legT: legTime(t) - Double(k) / 200)
                g.endTransparencyLayer(); g.restoreGState()
            }
        }
        figure(x: x, legT: legTime(t))
        drawPlug(at: hand(t, width: w))
        drawSweat(t, width: w)
    }

    /// The doctor herself, out of her room: DoctorArt draws the pill's scene into a box around her, clipped to her (so
    /// the room's window and floor stay out).
    private static func figure(x: CGFloat, legT: Double) {
        var f = DoctorFrame()
        f.activity = .walk
        f.t = legT
        f.x = 40
        f.facing = -1
        f.blink = 0
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: x - 17, y: 0, width: 34, height: floorY + 0.5)).addClip()
        DoctorArt.draw(f, in: NSRect(x: x - 40, y: 0, width: 130, height: floorY + 3.6))
        NSGraphicsContext.restoreGraphicsState()
        // her shadow on the ward's floor
        NSColor.black.withAlphaComponent(0.3).setFill()
        NSBezierPath(ovalIn: NSRect(x: x - 5.2, y: floorY - 0.6, width: 10.4, height: 1.8)).fill()
    }

    /// A white plug in her hand, prongs toward the socket.
    static func drawPlug(at h: CGPoint) {
        NSColor(srgbRed: 0.82, green: 0.84, blue: 0.88, alpha: 1).setFill()
        for dy in [-0.95, 0.45] as [CGFloat] { NSRect(x: h.x - 4.8, y: h.y + dy, width: 2.6, height: 0.6).fill() }
        let body = NSBezierPath(roundedRect: NSRect(x: h.x - 2.4, y: h.y - 1.9, width: 5.0, height: 3.8), xRadius: 1.1, yRadius: 1.1)
        A.gradientFill(body, NSColor(white: 1, alpha: 1), NSColor(white: 0.80, alpha: 1))
        NSColor(white: 0.25, alpha: 1).setStroke(); body.lineWidth = 0.5; body.stroke()
    }

    /// Drops flying off her head (backward while she runs; every way while she strains).
    static func drawSweat(_ t: Double, width w: CGFloat) {
        let e = CodeBlueCableTimeline.enter + 0.1, y0 = CodeBlueCableTimeline.yank
        let life = 0.5
        var births: [Double] = []
        var b = e
        while b < t { births.append(b); b += b < y0 ? 0.17 : 0.11 }
        for (i, born) in births.enumerated() where t - born < life {
            let age = CGFloat(t - born)
            let head = CodeBlueCableArt.head(born, width: w)
            let back: CGFloat = born < y0 ? 1 : (i % 2 == 0 ? 1 : -1)
            let vx = back * (34 + 22 * A.noise(i, 3)), vy = -(26 + 14 * A.noise(i, 5))
            let p = CGPoint(x: head.x + back * 2.5 + vx * age, y: head.y - 3 + vy * age + 0.5 * 150 * age * age)
            let a = 1 - age / CGFloat(life)
            let k: CGFloat = 1.45
            let drop = NSBezierPath()
            drop.move(to: NSPoint(x: p.x, y: p.y - 1.5 * k))
            drop.curve(to: NSPoint(x: p.x, y: p.y + 1.0 * k), controlPoint1: NSPoint(x: p.x + 1.4 * k, y: p.y - 0.2 * k), controlPoint2: NSPoint(x: p.x + 1.1 * k, y: p.y + 1.0 * k))
            drop.curve(to: NSPoint(x: p.x, y: p.y - 1.5 * k), controlPoint1: NSPoint(x: p.x - 1.1 * k, y: p.y + 1.0 * k), controlPoint2: NSPoint(x: p.x - 1.4 * k, y: p.y - 0.2 * k))
            NSColor(srgbRed: 0.10, green: 0.25, blue: 0.55, alpha: 0.8 * a).setStroke(); drop.lineWidth = 0.5; drop.stroke()
            NSColor(srgbRed: 0.55, green: 0.85, blue: 1.0, alpha: a).setFill(); drop.fill()
            NSColor.white.withAlphaComponent(a).setFill()
            NSBezierPath(ovalIn: NSRect(x: p.x - 0.7, y: p.y - 0.6, width: 0.8, height: 0.8)).fill()
        }
        // once the cable has run out: the big cartoon sweat beside her head, and an "!" of surprise
        let since = t - y0
        if since > 0 {
            let head = CodeBlueCableArt.head(t, width: w)
            let bob = CGFloat(sin(since * 9)) * 0.6
            ("💦" as NSString).draw(at: NSPoint(x: head.x + 5.5, y: head.y - 10.5 + bob), withAttributes: [.font: NSFont.systemFont(ofSize: 7.5)])
            if since < 0.7 {
                let font = NSFont.systemFont(ofSize: 9, weight: .heavy)
                let at = NSPoint(x: head.x - 9.5, y: head.y - 13.5)
                ("!" as NSString).draw(at: at, withAttributes: [.font: font, .strokeColor: NSColor.black.withAlphaComponent(0.8), .strokeWidth: 6])
                ("!" as NSString).draw(at: at, withAttributes: [.font: font, .foregroundColor: NSColor(srgbRed: 1, green: 0.88, blue: 0.3, alpha: 1)])
            }
        }
    }
}

final class CodeBlueCableScene: PowerMomentView {

    /// Exactly this long.
    static let length = CodeBlueCableTimeline.length

    let timeline = CodeBlueCableTimeline()
    /// Her battery's level, set by the host (the battery blinks red at it).
    var percent: Int {
        get { timeline.percent }
        set { timeline.percent = newValue; needsDisplay = true }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        timeline.onHaptic = { [weak self] firm in self?.onHaptic?(firm) }
    }

    required init?(coder: NSCoder) { fatalError("CodeBlueCableScene is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    }

    override var sceneName: String { "code blue cable" }
    override var sceneLength: Double { CodeBlueCableTimeline.length }
    override var sceneTime: Double { timeline.t }
    override func sceneBegin() {
        if bounds.width > 10 { timeline.width = bounds.width }
        timeline.begin()
    }
    override func sceneAdvance(to t: Double) {
        if bounds.width > 10 { timeline.width = bounds.width }
        timeline.advance(to: t)
    }
    override func drawScene(in b: NSRect) { CodeBlueCableArt.draw(timeline, in: b) }
}
