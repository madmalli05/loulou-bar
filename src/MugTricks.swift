import Cocoa

// ===========================================================================
// The mug's tricks (v1.24), drawn. Pure drawing like the rest of MascotArt: the
// pose says what is happening and how far along, MascotAnimator says when.
//
//   the coffee-cup reading   a saucer, settling dots (the flip itself is in drawMug)
//   blowing on the coffee    steam bent over and torn away; a wisp of wind as the invitation
//   the focus guardian       the watch arm up, the other hand tapping the watch
//   typing                   a puff per keystroke, a flame and a glow streak when she is on fire,
//                            a tiny copy of the mug on paste
//
// Everything is in the mug's own space (feet at 0, y grows downward, the body is
// 15.6pt wide, its rim is 13.2pt up) and stays inside the plain mug's steam
// envelope at the top, so nothing new is cut off by the bar's edge (measured by
// tools/preview/mugtricks.swift).
// ===========================================================================

extension MascotArt {

    private static let skin = NSColor(srgbRed: 0.96, green: 0.88, blue: 0.76, alpha: 1)

    private static func smooth(_ x: CGFloat) -> CGFloat { let k = max(0, min(1, x)); return k * k * (3 - 2 * k) }

    // MARK: - The coffee-cup reading

    /// The saucer it is turned over onto, centred on `x`; `a` fades it in and out.
    static func drawSaucer(_ a: CGFloat, at x: CGFloat) {
        let p = NSBezierPath(ovalIn: NSRect(x: x - 10.5, y: -0.6, width: 21, height: 2.8))
        NSColor.white.withAlphaComponent(0.22 * a).setStroke(); p.lineWidth = 1.6; p.stroke()
        mugTop.withAlphaComponent(a).setFill(); p.fill()
        mugEdge.withAlphaComponent(0.85 * a).setStroke(); p.lineWidth = 0.6; p.stroke()
        mugBottom.withAlphaComponent(a).setFill()
        NSBezierPath(ovalIn: NSRect(x: x - 5.5, y: 0.0, width: 11, height: 1.3)).fill()    // the well in the middle
    }

    // MARK: - Blowing on the coffee

    /// She blew: the wisps bend over sideways, then tear into shreds that blow away and fade. `u` 0 ... 1.
    static func drawBlownSteam(_ wisps: [(x: CGFloat, h: CGFloat, lean: CGFloat)], u: CGFloat, strength s: CGFloat, rimY: CGFloat) {
        let y0 = rimY - 1.9
        let push = (0.55 + 0.45 * s) * smooth(u / 0.3)
        for w in wisps {
            let a = CGPoint(x: w.x, y: y0)
            let d = CGPoint(x: w.x + 7.0 * push, y: y0 - w.h * (1 - 0.5 * push))
            let b = CGPoint(x: w.x + w.lean * 1.6 * (1 - push) + 0.8 * push, y: y0 - w.h * 0.35)
            let c = CGPoint(x: d.x - 3.4 * push, y: d.y + 0.2)
            if u < 0.4 {
                let p = NSBezierPath()
                p.move(to: a); p.curve(to: d, controlPoint1: b, controlPoint2: c)
                wisp(p)
                continue
            }
            let k = (u - 0.4) / 0.6
            for j in 0..<3 {
                let f = 0.25 + 0.3 * CGFloat(j), g = 1 - f          // a point along the bent wisp
                let x = g * g * g * a.x + 3 * g * g * f * b.x + 3 * g * f * f * c.x + f * f * f * d.x
                let y = g * g * g * a.y + 3 * g * g * f * b.y + 3 * g * f * f * c.y + f * f * f * d.y
                let o = CGPoint(x: x + (4 + 3 * CGFloat(j)) * k * (0.6 + 0.4 * s), y: y - 1.2 * k * CGFloat(j))
                let p = NSBezierPath()
                p.move(to: o); p.line(to: NSPoint(x: o.x + 1.8 * (1 - 0.5 * k), y: o.y - 0.3))
                wisp(p, alpha: 1 - k)
            }
        }
    }

    /// The invitation to blow: a breath of wind drifts in toward the steam in three stop-motion steps.
    static func drawWindHint(_ step: Int, rimY: CGFloat) {
        let alpha: [CGFloat] = [0.4, 0.75, 0.45]
        let dx = CGFloat(step) * 1.1 + 1.8, y = rimY - 3.2
        let p = NSBezierPath()
        p.move(to: NSPoint(x: -12.2 + dx, y: y + 0.6))
        p.curve(to: NSPoint(x: -6.8 + dx, y: y - 0.3), controlPoint1: NSPoint(x: -10.6 + dx, y: y + 1.3),
                controlPoint2: NSPoint(x: -8.4 + dx, y: y + 0.7))
        p.curve(to: NSPoint(x: -7.9 + dx, y: y - 2.0), controlPoint1: NSPoint(x: -5.8 + dx, y: y - 1.0),
                controlPoint2: NSPoint(x: -6.7 + dx, y: y - 2.2))
        let q = NSBezierPath()
        q.move(to: NSPoint(x: -12.6 + dx, y: y + 2.5))
        q.curve(to: NSPoint(x: -9.2 + dx, y: y + 2.0), controlPoint1: NSPoint(x: -11.4 + dx, y: y + 3.0),
                controlPoint2: NSPoint(x: -10.2 + dx, y: y + 2.6))
        for l in [p, q] {
            l.lineCapStyle = .round
            NSColor.white.withAlphaComponent(alpha[step % 3]).setStroke()
            l.lineWidth = 0.9; l.stroke()
        }
    }

    // MARK: - The focus guardian

    /// The watch arm comes up on the left, the watch held up beside its face; the other hand taps the watch, four
    /// times a second. `w`: seconds into the 2 s gesture.
    static func drawWristTap(_ w: CGFloat, half: CGFloat) {
        let raise = max(0, min(1, w / 0.22, (2.0 - w) / 0.25))
        guard raise > 0 else { return }
        func limb(_ a: CGPoint, _ b: CGPoint, _ width: CGFloat) {
            let p = NSBezierPath()
            p.move(to: a); p.line(to: b)
            p.lineCapStyle = .round
            mugEdge.setStroke(); p.lineWidth = width; p.stroke()
            skin.setStroke(); p.lineWidth = width - 1.3; p.stroke()
        }
        func fist(_ c: CGPoint, _ r: CGFloat) {
            mugEdge.setFill(); NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)).fill()
            skin.setFill(); NSBezierPath(ovalIn: NSRect(x: c.x - r + 0.6, y: c.y - r + 0.6, width: 2 * r - 1.2, height: 2 * r - 1.2)).fill()
        }
        // the watch arm: from hanging down to raised up-left, like the greeting's wave arm
        let shoulder = CGPoint(x: -half + 0.4, y: -7.0)
        let th = (150 - 76 * raise) * .pi / 180
        let hand = CGPoint(x: shoulder.x - sin(th) * 5.6, y: shoulder.y - cos(th) * 5.6)
        // the other hand comes up from below and taps the watch: down on it, up, down...
        let watch = CGPoint(x: shoulder.x + (hand.x - shoulder.x) * 0.62, y: shoulder.y + (hand.y - shoulder.y) * 0.62)
        let tapping = raise > 0.6
        let down = Int(max(0, w - 0.22) * 8) % 2 == 0
        let tip = down ? CGPoint(x: watch.x + 0.6, y: watch.y + 2.2) : CGPoint(x: watch.x + 0.9, y: watch.y + 3.6)
        if tapping { limb(CGPoint(x: -half + 0.6, y: -2.6), tip, 3.0) }
        limb(shoulder, hand, 3.5)
        fist(hand, 1.9)
        // a big watch: a dark strap round the wrist, a white face, two hands
        let strap = NSBezierPath(ovalIn: NSRect(x: watch.x - 2.0, y: watch.y - 2.0, width: 4.0, height: 4.0))
        NSColor.white.withAlphaComponent(0.35).setStroke(); strap.lineWidth = 1.0; strap.stroke()
        ink.setFill(); strap.fill()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: watch.x - 1.35, y: watch.y - 1.35, width: 2.7, height: 2.7)).fill()
        let hands = NSBezierPath()
        hands.move(to: NSPoint(x: watch.x, y: watch.y - 0.95)); hands.line(to: watch); hands.line(to: NSPoint(x: watch.x + 0.7, y: watch.y))
        hands.lineWidth = 0.4; ink.setStroke(); hands.stroke()
        guard tapping else { return }
        fist(tip, 1.45)
        if down {                                   // "tap": two ticks fly off the watch
            for (dx, dy) in [(-1.6, -2.0), (0.4, -2.6)] as [(CGFloat, CGFloat)] {
                let t = NSBezierPath()
                t.move(to: NSPoint(x: watch.x + dx * 1.05, y: watch.y + dy * 1.05))
                t.line(to: NSPoint(x: watch.x + dx * 1.55, y: watch.y + dy * 1.5))
                t.lineCapStyle = .round
                NSColor.white.setStroke(); t.lineWidth = 0.6; t.stroke()
            }
        }
    }

    // MARK: - Typing

    /// A keystroke's puff: a little cloud that leaves the cup (under a hat: the edge of the hat) and fades in 0.55 s.
    static func drawPuffs(_ puffs: [SteamPuff], rimY: CGFloat, underHat: Bool) {
        for p in puffs {
            let u = max(0, min(1, p.age / 0.55))
            let c = underHat ? CGPoint(x: p.side * (9.0 + 2.2 * u), y: -12.0 - 2.4 * u)
                             : CGPoint(x: p.side * (2.4 + 2.4 * u), y: rimY - 2.6 - 3.0 * u)
            let r = 0.8 + 0.8 * u
            let o = NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            NSColor(srgbRed: 0.30, green: 0.18, blue: 0.40, alpha: 0.35 * (1 - u)).setStroke()
            o.lineWidth = 0.6; o.stroke()
            NSColor.white.withAlphaComponent(0.92 * (1 - u)).setFill(); o.fill()
        }
    }

    private static let flameFrames: [(sway: CGFloat, h: CGFloat)] = [(0, 1), (0.5, 0.9), (-0.4, 1.06), (0.25, 0.94)]

    /// Typing fast sets the coffee on fire: a small flame out of the cup in four flicker frames, smaller as it cools.
    static func drawFlame(_ fire: CGFloat, flicker: Int, rimY: CGFloat) {
        let f = flameFrames[flicker % flameFrames.count]
        let base = rimY - 1.0
        let H = (2.4 + 2.2 * fire) * f.h, W = 1.7 + 0.9 * fire
        func drop(_ k: CGFloat) -> NSBezierPath {
            let tip = NSPoint(x: f.sway * k, y: base - H * k)
            let p = NSBezierPath()
            p.move(to: tip)
            p.curve(to: NSPoint(x: W * k, y: base - H * k * 0.3), controlPoint1: NSPoint(x: tip.x + W * 0.15 * k, y: base - H * 0.7 * k),
                    controlPoint2: NSPoint(x: W * k, y: base - H * 0.55 * k))
            p.curve(to: NSPoint(x: -W * k, y: base - H * k * 0.3), controlPoint1: NSPoint(x: W * k, y: base + H * 0.15 * k),
                    controlPoint2: NSPoint(x: -W * k, y: base + H * 0.15 * k))
            p.curve(to: tip, controlPoint1: NSPoint(x: -W * k, y: base - H * 0.55 * k),
                    controlPoint2: NSPoint(x: tip.x - W * 0.15 * k, y: base - H * 0.7 * k))
            p.close()
            return p
        }
        let outer = drop(1)
        outer.lineJoinStyle = .round                // a mitred tip would spike above the steam
        NSColor(srgbRed: 0.55, green: 0.10, blue: 0.04, alpha: 0.8).setStroke(); outer.lineWidth = 0.9; outer.stroke()
        NSColor(srgbRed: 1.0, green: 0.48, blue: 0.10, alpha: 1).setFill(); outer.fill()
        NSColor(srgbRed: 1.0, green: 0.88, blue: 0.35, alpha: 1).setFill(); drop(0.55).fill()
    }

    /// ... and a glow streak trailing behind it, like it is going fast.
    static func drawFireStreak(_ fire: CGFloat, flicker: Int) {
        let rows: [(y: CGFloat, len: CGFloat)] = [(-10.4, 3.8), (-7.2, 5.8), (-4.0, 3.2)]
        for (i, r) in rows.enumerated() {
            let len = r.len * fire * (flicker % 2 == i % 2 ? 1 : 0.8)
            for (a, from, to) in [(0.9, 0.0, 0.5), (0.4, 0.5, 1.0)] as [(CGFloat, CGFloat, CGFloat)] {
                let p = NSBezierPath()
                p.move(to: NSPoint(x: -9.4 - len * from, y: r.y)); p.line(to: NSPoint(x: -9.4 - len * to, y: r.y))
                p.lineCapStyle = .round
                NSColor(srgbRed: 1.0, green: 0.62, blue: 0.18, alpha: a).setStroke(); p.lineWidth = 1.1; p.stroke()
            }
        }
    }

    /// Paste: a tiny copy of the mug pops out to one side with a hop, and fades (0.9 s).
    static func drawClone(_ pose: MascotPose, age a: CGFloat, feet: CGPoint, height h: CGFloat) {
        guard a >= 0, a < 0.9, let g = NSGraphicsContext.current?.cgContext else { return }
        let out = 1 - pow(1 - min(1, a / 0.25), 3)
        let size = a < 0.12 ? 0.5 + 0.6 * a / 0.12 : 1.1 - 0.1 * min(1, (a - 0.12) / 0.12)
        var p = MascotPose()
        p.mood = .happy
        p.outfit = pose.outfit
        p.headphones = pose.headphones
        p.lift = 2.6 * sin(.pi * min(1, a / 0.32))
        g.saveGState()
        g.setAlpha(1 - max(0, (a - 0.5) / 0.4))
        g.beginTransparencyLayer(auxiliaryInfo: nil)
        draw(p, feet: CGPoint(x: feet.x + pose.cloneSide * 15.5 * (h / 17) * out, y: feet.y), height: h * 0.55 * size)
        g.endTransparencyLayer()
        g.restoreGState()
    }
}
