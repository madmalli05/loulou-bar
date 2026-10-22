import Cocoa

// ===========================================================================
// The mug's wardrobe. Tap the mug on the pomodoro bar and it hops into its next
// outfit, with a few sparkles; it keeps the outfit on in the greeting and in
// Mug Run too, and remembers it across launches.
//
// Pure drawing, like the rest of MascotArt: the outfit comes in on the pose and
// is drawn in the mug's own space (feet at 0, y grows downward, the body is
// 15.6pt wide, its rim is 13.2pt up, the eyes are at y -7.2). Nothing here
// animates by itself: the hop and the sparkles belong to MascotAnimator.
//
// Every outfit stays inside the space the plain mug's steam already uses, so
// nothing new can be cut off by the bar's top edge (the preview measures it).
// ===========================================================================

enum MugOutfit: String, CaseIterable {
    case none, glasses, headphones, scrubCap, surgeon, stethoscope, gradCap

    /// What the bar says for a moment when she picks it.
    var name: String {
        switch self {
        case .none:        return "Just coffee"
        case .glasses:     return "Study glasses"
        case .headphones:  return "Headphones on"
        case .scrubCap:    return "Scrub cap"
        case .surgeon:     return "Surgeon mode"
        case .stethoscope: return "Stethoscope"
        case .gradCap:     return "Dr. Loulou"
        }
    }

    var next: MugOutfit {
        let all = MugOutfit.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }

    /// A hat over the cup: no steam can come out.
    var coversCup: Bool { self == .scrubCap || self == .surgeon || self == .gradCap }

    /// What is still worn under her own black headphones: they take the place of the pink pair, and of the grad
    /// cap (a mortarboard under a headband does not read); everything else stays on underneath.
    func under(headphones: Bool) -> MugOutfit { headphones && (self == .headphones || self == .gradCap) ? .none : self }
}

/// What the mug is wearing, everywhere it appears.
enum Wardrobe {
    static let key = "mugOutfit"

    /// Off until Ahmad has tried it on the real bar (main.swift turns it on with --wardrobe). While it is off the
    /// mug wears nothing anywhere and nothing is read or written.
    static var enabled = false

    /// The greeting and Mug Run read this; the pomodoro mug changes into it at the top of its hop.
    static var current: MugOutfit = .none

    /// Her own Bluetooth headphones are on: every mug (the greeting's, Mug Run's) wears black ones too. Set by main.
    static var headphones = false

    static func load() {
        current = enabled ? (MugOutfit(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .none) : .none
    }

    static func wear(_ o: MugOutfit) {
        guard enabled else { return }
        current = o
        UserDefaults.standard.set(o.rawValue, forKey: key)
    }
}

extension MascotArt {

    // MARK: - Outfits (drawn in the mug's own space)

    /// Before the cup: whatever goes round the back of it.
    static func drawOutfitBehind(_ o: MugOutfit) {
        if o == .stethoscope { drawStethoscopeBehind() }
    }

    /// After the face. A hat can pop off (`hatOff` 0 on its head ... 1 gone) or lift in a gust (`hatTilt`, radians).
    static func drawOutfit(_ o: MugOutfit, hatOff: CGFloat = 0, hatTilt: CGFloat = 0) {
        switch o {
        case .none:        return
        case .glasses:     drawGlasses()
        case .headphones:  drawHeadphones()
        case .scrubCap:    hat(hatOff, hatTilt) { drawScrubCap(fun: true) }
        case .surgeon:     hat(hatOff, hatTilt) { drawScrubCap(fun: false) }; drawMask()
        case .stethoscope: drawStethoscope()
        case .gradCap:     hat(hatOff, hatTilt) { drawGradCap() }
        }
    }

    /// A hat on its head is drawn exactly as always (no layer, no transform). Popping off, it rises and fades;
    /// in a gust it lifts on the right, hinged at the left end of its brim.
    private static func hat(_ off: CGFloat, _ tilt: CGFloat, _ draw: () -> Void) {
        guard off > 0 || tilt != 0 else { draw(); return }
        guard off < 1, let g = NSGraphicsContext.current?.cgContext else { return }
        let hinge = CGPoint(x: -8.5, y: -11.3)
        g.saveGState()
        g.translateBy(x: hinge.x, y: hinge.y - 6 * off)
        g.rotate(by: -tilt)
        g.translateBy(x: -hinge.x, y: -hinge.y)
        g.setAlpha(1 - off)
        g.beginTransparencyLayer(auxiliaryInfo: nil)
        draw()
        g.endTransparencyLayer()
        g.restoreGState()
    }

    /// Where the nap's Z starts: out of the way of the mortarboard.
    static func zOrigin(_ o: MugOutfit, half: CGFloat, rimY: CGFloat) -> CGPoint {
        o == .gradCap ? CGPoint(x: half + 3.6, y: rimY - 2.2) : CGPoint(x: half + 1.4, y: rimY - 1.5)
    }

    /// A shape that sits outside the cup: a soft light rim lifts it off the purple and the black, like the mug's own.
    private static func lifted(_ p: NSBezierPath, edge: NSColor, rim: CGFloat = 0.22, fill: () -> Void) {
        NSColor.white.withAlphaComponent(rim).setStroke()
        p.lineWidth = 1.8; p.lineJoinStyle = .round; p.stroke()
        NSGraphicsContext.saveGraphicsState()
        p.addClip()
        fill()
        NSGraphicsContext.restoreGraphicsState()
        edge.setStroke(); p.lineWidth = 0.6; p.stroke()
    }

    private static func gradient(_ top: NSColor, _ bottom: NSColor, from y0: CGFloat, to y1: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1])!
        g.drawLinearGradient(grad, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1),
                             options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func stroke(_ p: NSBezierPath, _ c: NSColor, _ w: CGFloat) {
        c.setStroke(); p.lineWidth = w; p.lineCapStyle = .round; p.lineJoinStyle = .round; p.stroke()
    }

    // MARK: Study glasses

    private static func drawGlasses() {
        let frame = NSColor(srgbRed: 0.25, green: 0.12, blue: 0.17, alpha: 1)
        let y: CGFloat = -7.15, R: CGFloat = 2.75, ex: CGFloat = 3.7
        for sx in [-1.0, 1.0] as [CGFloat] {
            let lens = NSBezierPath(ovalIn: NSRect(x: sx * ex - R, y: y - R, width: 2 * R, height: 2 * R))
            NSColor.white.withAlphaComponent(0.18).setFill(); lens.fill()
            stroke(lens, frame, 0.85)
            let glint = NSBezierPath()
            glint.appendArc(withCenter: NSPoint(x: sx * ex, y: y), radius: R - 0.85, startAngle: 200, endAngle: 240)
            stroke(glint, NSColor.white.withAlphaComponent(0.85), 0.5)
            // the arm, back to the side of the cup
            let arm = NSBezierPath()
            arm.move(to: NSPoint(x: sx * (ex + R), y: y - 0.5))
            arm.line(to: NSPoint(x: sx * 7.8, y: y - 1.1))
            stroke(arm, frame, 0.8)
        }
        let bridge = NSBezierPath()
        bridge.move(to: NSPoint(x: -ex + R, y: y - 0.5))
        bridge.curve(to: NSPoint(x: ex - R, y: y - 0.5), controlPoint1: NSPoint(x: -0.4, y: y - 1.5),
                     controlPoint2: NSPoint(x: 0.4, y: y - 1.5))
        stroke(bridge, frame, 0.8)
    }

    // MARK: Headphones

    private static func drawHeadphones() {
        let pink  = NSColor(srgbRed: 1.00, green: 0.47, blue: 0.66, alpha: 1)
        let light = NSColor(srgbRed: 1.00, green: 0.74, blue: 0.84, alpha: 1)
        let edge  = NSColor(srgbRed: 0.48, green: 0.09, blue: 0.27, alpha: 0.95)

        let band = NSBezierPath()
        band.move(to: NSPoint(x: -8.6, y: -9.8))
        band.curve(to: NSPoint(x: 8.6, y: -9.8), controlPoint1: NSPoint(x: -9.3, y: -19.2),
                   controlPoint2: NSPoint(x: 9.3, y: -19.2))
        stroke(band, NSColor.white.withAlphaComponent(0.22), 3.4)
        stroke(band, edge, 2.4)
        stroke(band, pink, 1.4)

        for sx in [-1.0, 1.0] as [CGFloat] {
            let cup = NSBezierPath(roundedRect: NSRect(x: sx < 0 ? -10.5 : 7.3, y: -10.9, width: 3.2, height: 5.8),
                                   xRadius: 1.5, yRadius: 1.5)
            lifted(cup, edge: edge) {
                gradient(light, pink, from: -10.9, to: -6.5)
                // the cushion against the cup
                edge.withAlphaComponent(0.55).setFill()
                NSRect(x: sx < 0 ? -7.95 : 7.3, y: -10.9, width: 0.65, height: 5.8).fill()
            }
        }
    }

    // MARK: Her own headphones (they go on by themselves when her Bluetooth pair connects)

    /// Black over-ears like her Sony pair, worn over whatever she has on; over a scrub cap the band goes over the
    /// cap. Black on the bar's black needs a brighter rim than the pink pair to read at all.
    static func drawBlackHeadphones(overCap: Bool) {
        let shell = NSColor(srgbRed: 0.15, green: 0.15, blue: 0.17, alpha: 1)
        let sheen = NSColor(srgbRed: 0.50, green: 0.50, blue: 0.56, alpha: 1)
        let edge  = NSColor(srgbRed: 0.02, green: 0.02, blue: 0.03, alpha: 1)

        let band = NSBezierPath()
        band.move(to: NSPoint(x: -8.6, y: -9.8))
        if overCap {
            band.curve(to: NSPoint(x: 8.6, y: -9.8), controlPoint1: NSPoint(x: -10.4, y: -20.8), controlPoint2: NSPoint(x: 10.4, y: -20.8))
        } else {
            band.curve(to: NSPoint(x: 8.6, y: -9.8), controlPoint1: NSPoint(x: -9.3, y: -19.2), controlPoint2: NSPoint(x: 9.3, y: -19.2))
        }
        stroke(band, NSColor.white.withAlphaComponent(0.42), 3.6)
        stroke(band, edge, 2.4)
        stroke(band, shell, 1.5)
        stroke(band, sheen.withAlphaComponent(0.8), 0.45)

        for sx in [-1.0, 1.0] as [CGFloat] {
            let cup = NSBezierPath(roundedRect: NSRect(x: sx < 0 ? -10.7 : 7.3, y: -11.2, width: 3.4, height: 6.3),
                                   xRadius: 1.6, yRadius: 1.6)
            lifted(cup, edge: edge, rim: 0.42) {
                gradient(sheen, shell, from: -11.2, to: -7.6)
                // the cushion against the cup
                NSColor.black.withAlphaComponent(0.6).setFill()
                NSRect(x: sx < 0 ? -8.0 : 7.3, y: -11.2, width: 0.7, height: 6.3).fill()
            }
        }
    }

    // MARK: Scrub cap (and the surgeon's, with a mask)

    private static func capPath() -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: -8.5, y: -11.3))
        p.curve(to: NSPoint(x: 8.5, y: -11.3), controlPoint1: NSPoint(x: -4.6, y: -9.6), controlPoint2: NSPoint(x: 4.6, y: -9.6))
        p.curve(to: NSPoint(x: 0, y: -17.6), controlPoint1: NSPoint(x: 10.1, y: -14.8), controlPoint2: NSPoint(x: 6.3, y: -17.6))
        p.curve(to: NSPoint(x: -8.5, y: -11.3), controlPoint1: NSPoint(x: -6.3, y: -17.6), controlPoint2: NSPoint(x: -10.1, y: -14.8))
        p.close()
        return p
    }

    /// `fun`: her own pink cap with little white hearts. Otherwise the theatre's plain teal one.
    private static func drawScrubCap(fun: Bool) {
        let top    = fun ? NSColor(srgbRed: 1.00, green: 0.62, blue: 0.78, alpha: 1) : NSColor(srgbRed: 0.40, green: 0.85, blue: 0.82, alpha: 1)
        let bottom = fun ? NSColor(srgbRed: 0.93, green: 0.38, blue: 0.60, alpha: 1) : NSColor(srgbRed: 0.13, green: 0.62, blue: 0.62, alpha: 1)
        let band   = fun ? NSColor(srgbRed: 0.80, green: 0.25, blue: 0.48, alpha: 1) : NSColor(srgbRed: 0.08, green: 0.48, blue: 0.50, alpha: 1)
        let edge   = fun ? NSColor(srgbRed: 0.45, green: 0.08, blue: 0.25, alpha: 0.9) : NSColor(srgbRed: 0.03, green: 0.28, blue: 0.30, alpha: 0.9)
        let cap = capPath()
        lifted(cap, edge: edge) {
            gradient(top, bottom, from: -17.6, to: -10)
            // the band around the bottom, where it is tied
            let b = NSBezierPath()
            b.move(to: NSPoint(x: -9, y: -11.3))
            b.curve(to: NSPoint(x: 9, y: -11.3), controlPoint1: NSPoint(x: -4.6, y: -9.6), controlPoint2: NSPoint(x: 4.6, y: -9.6))
            stroke(b, band, 2.6)
            if fun {
                NSColor.white.withAlphaComponent(0.92).setFill()
                for (x, y) in [(-4.6, -14.4), (0.4, -16.0), (4.4, -13.9), (-1.6, -12.9), (6.4, -12.3), (-6.6, -12.5)] as [(CGFloat, CGFloat)] {
                    heartPath(center: CGPoint(x: x, y: y), size: 1.9).fill()
                }
            } else {
                // a few pleats where the cap gathers
                for x in [-3.6, 0.0, 3.6] as [CGFloat] {
                    let p = NSBezierPath()
                    p.move(to: NSPoint(x: x * 0.8, y: -16.6))
                    p.curve(to: NSPoint(x: x, y: -12.2), controlPoint1: NSPoint(x: x * 0.95, y: -15.2),
                            controlPoint2: NSPoint(x: x * 1.05, y: -13.6))
                    stroke(p, edge.withAlphaComponent(0.35), 0.45)
                }
            }
        }
        // the tie, knotted at the side
        let knot = CGPoint(x: -8.7, y: -12.0)
        for (dx, dy) in [(-2.3, 1.7), (-1.4, 2.6)] as [(CGFloat, CGFloat)] {
            let t = NSBezierPath()
            t.move(to: knot)
            t.curve(to: NSPoint(x: knot.x + dx, y: knot.y + dy), controlPoint1: NSPoint(x: knot.x - 0.6, y: knot.y + 0.4),
                    controlPoint2: NSPoint(x: knot.x + dx * 0.7, y: knot.y + dy * 0.6))
            stroke(t, edge, 1.5)
            stroke(t, band, 0.8)
        }
        let k = NSBezierPath(ovalIn: NSRect(x: knot.x - 0.9, y: knot.y - 0.9, width: 1.8, height: 1.8))
        band.setFill(); k.fill(); stroke(k, edge, 0.4)
    }

    private static func drawMask() {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: -7.3, y: -4.8))
        p.curve(to: NSPoint(x: 7.3, y: -4.8), controlPoint1: NSPoint(x: -2.5, y: -6.0), controlPoint2: NSPoint(x: 2.5, y: -6.0))
        p.curve(to: NSPoint(x: 4.9, y: -2.2), controlPoint1: NSPoint(x: 7.4, y: -3.6), controlPoint2: NSPoint(x: 6.5, y: -2.5))
        p.curve(to: NSPoint(x: -4.9, y: -2.2), controlPoint1: NSPoint(x: 2.2, y: -1.7), controlPoint2: NSPoint(x: -2.2, y: -1.7))
        p.curve(to: NSPoint(x: -7.3, y: -4.8), controlPoint1: NSPoint(x: -6.5, y: -2.5), controlPoint2: NSPoint(x: -7.4, y: -3.6))
        p.close()
        let edge = NSColor(srgbRed: 0.20, green: 0.44, blue: 0.64, alpha: 0.95)
        // the ear loops first, so the mask sits on top of them
        for sx in [-1.0, 1.0] as [CGFloat] {
            let loop = NSBezierPath()
            loop.move(to: NSPoint(x: sx * 7.0, y: -4.7))
            loop.line(to: NSPoint(x: sx * 8.3, y: -7.3))
            stroke(loop, edge, 1.0)
            stroke(loop, .white, 0.55)
        }
        NSGraphicsContext.saveGraphicsState()
        p.addClip()
        gradient(NSColor(srgbRed: 0.72, green: 0.90, blue: 0.99, alpha: 1), NSColor(srgbRed: 0.52, green: 0.78, blue: 0.94, alpha: 1),
                 from: -5.8, to: -2)
        for y in [-4.5, -3.4] as [CGFloat] {              // pleats
            let l = NSBezierPath()
            l.move(to: NSPoint(x: -7.2, y: y + 0.25))
            l.curve(to: NSPoint(x: 7.2, y: y + 0.25), controlPoint1: NSPoint(x: -2.5, y: y - 0.45), controlPoint2: NSPoint(x: 2.5, y: y - 0.45))
            stroke(l, edge.withAlphaComponent(0.45), 0.45)
        }
        NSGraphicsContext.restoreGraphicsState()
        stroke(p, edge, 0.55)
    }

    // MARK: Stethoscope

    /// Worn the way doctors wear it: around the neck (here, behind the rim), both ends hanging down the front, the
    /// ear pieces on one side and the chest piece on the other. Raspberry, a favourite colour for real ones.
    /// Nothing sticks up: ear tubes pointing at the sky were what made the heart's stethoscope (v1.9) look like an
    /// alien sprout, and a tube across the front of the rim read as a headband.
    private static let stethTube = NSColor(srgbRed: 0.80, green: 0.16, blue: 0.40, alpha: 1)
    private static let steel     = NSColor(srgbRed: 0.88, green: 0.90, blue: 0.94, alpha: 1)
    private static let steelDark = NSColor(srgbRed: 0.38, green: 0.42, blue: 0.50, alpha: 1)

    private static func stethTube(_ p: NSBezierPath) {
        stroke(p, NSColor.white.withAlphaComponent(0.25), 2.3)
        stroke(p, stethTube, 1.3)
    }

    /// The part around the back of the rim: drawn before the cup, so only the arc above the far rim shows.
    private static func drawStethoscopeBehind() {
        let back = NSBezierPath()
        back.move(to: NSPoint(x: -7.7, y: -12.8))
        back.curve(to: NSPoint(x: 7.7, y: -12.8), controlPoint1: NSPoint(x: -7.2, y: -17.2), controlPoint2: NSPoint(x: 7.2, y: -17.2))
        stethTube(back)
    }

    private static func drawStethoscope() {
        // both ends come over the rim and hang down the front
        let left = NSBezierPath()
        left.move(to: NSPoint(x: -7.7, y: -12.8))
        left.curve(to: NSPoint(x: -6.4, y: -6.6), controlPoint1: NSPoint(x: -8.3, y: -10.8), controlPoint2: NSPoint(x: -6.6, y: -8.6))
        let right = NSBezierPath()
        right.move(to: NSPoint(x: 7.7, y: -12.8))
        right.curve(to: NSPoint(x: 6.6, y: -6.4), controlPoint1: NSPoint(x: 8.3, y: -10.8), controlPoint2: NSPoint(x: 6.6, y: -8.4))
        stethTube(left)
        stethTube(right)

        // the ear pieces: two short steel tubes with tips
        let fork = CGPoint(x: -6.4, y: -6.6)
        for tip in [CGPoint(x: -7.6, y: -4.4), CGPoint(x: -5.4, y: -4.5)] {
            let s = NSBezierPath()
            s.move(to: fork)
            s.curve(to: tip, controlPoint1: NSPoint(x: fork.x, y: fork.y + 1.0), controlPoint2: NSPoint(x: tip.x, y: tip.y - 1.2))
            stroke(s, steelDark, 1.05)
            stroke(s, steel, 0.5)
            steelDark.setFill()
            NSBezierPath(ovalIn: NSRect(x: tip.x - 0.8, y: tip.y - 0.6, width: 1.6, height: 1.6)).fill()
        }

        // the chest piece: a big steel disc with a dark rim, a ring and a shine
        let c = CGPoint(x: 6.6, y: -3.9), r: CGFloat = 2.35
        let stem = NSBezierPath()
        stem.move(to: NSPoint(x: 6.6, y: -6.4)); stem.line(to: NSPoint(x: c.x, y: c.y - r + 0.3))
        stroke(stem, steelDark, 1.0)
        let disc = NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        NSColor.white.withAlphaComponent(0.3).setStroke(); disc.lineWidth = 1.4; disc.stroke()
        steel.setFill(); disc.fill()
        stroke(disc, steelDark, 0.6)
        let ring = NSBezierPath(ovalIn: NSRect(x: c.x - r * 0.55, y: c.y - r * 0.55, width: r * 1.1, height: r * 1.1))
        stroke(ring, steelDark.withAlphaComponent(0.7), 0.4)
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: c.x - r * 0.6, y: c.y - r * 0.72, width: r * 0.6, height: r * 0.42)).fill()
    }

    // MARK: Graduation cap

    private static func drawGradCap() {
        let cloth  = NSColor(srgbRed: 0.18, green: 0.18, blue: 0.24, alpha: 1)
        let top    = NSColor(srgbRed: 0.30, green: 0.30, blue: 0.40, alpha: 1)
        let edge   = NSColor(srgbRed: 0.05, green: 0.05, blue: 0.08, alpha: 1)
        let gold   = NSColor(srgbRed: 1.00, green: 0.79, blue: 0.24, alpha: 1)
        let goldDk = NSColor(srgbRed: 0.62, green: 0.42, blue: 0.05, alpha: 1)

        // the skull cap, over the cup's opening
        let skull = NSBezierPath()
        skull.move(to: NSPoint(x: -7.5, y: -11.1))
        skull.curve(to: NSPoint(x: 7.5, y: -11.1), controlPoint1: NSPoint(x: -3.8, y: -9.9), controlPoint2: NSPoint(x: 3.8, y: -9.9))
        skull.line(to: NSPoint(x: 7.1, y: -15.0))
        skull.line(to: NSPoint(x: -7.1, y: -15.0))
        skull.close()
        lifted(skull, edge: edge) { cloth.setFill(); NSRect(x: -9, y: -16, width: 18, height: 7).fill() }

        // the board, seen a little from above, with its thickness under the front edges
        let board = NSBezierPath()
        board.move(to: NSPoint(x: -11.0, y: -15.3))
        board.line(to: NSPoint(x: 0, y: -17.9))
        board.line(to: NSPoint(x: 11.0, y: -15.3))
        board.line(to: NSPoint(x: 0, y: -12.7))
        board.close()
        let thick = NSBezierPath()
        thick.move(to: NSPoint(x: -11.0, y: -15.3)); thick.line(to: NSPoint(x: 0, y: -12.7)); thick.line(to: NSPoint(x: 11.0, y: -15.3))
        thick.line(to: NSPoint(x: 11.0, y: -14.6)); thick.line(to: NSPoint(x: 0, y: -12.0)); thick.line(to: NSPoint(x: -11.0, y: -14.6))
        thick.close()
        NSColor.white.withAlphaComponent(0.30).setStroke()
        for p in [board, thick] { p.lineWidth = 1.6; p.lineJoinStyle = .round; p.stroke() }
        cloth.setFill(); thick.fill()
        NSGraphicsContext.saveGraphicsState()
        board.addClip()
        gradient(top, cloth, from: -17.9, to: -12.7)
        NSGraphicsContext.restoreGraphicsState()
        for p in [board, thick] { edge.setStroke(); p.lineWidth = 0.5; p.stroke() }

        // the button, the cord to the corner, and the tassel hanging down the side
        let cord = NSBezierPath()
        cord.move(to: NSPoint(x: 0, y: -15.3))
        cord.curve(to: NSPoint(x: -8.6, y: -14.4), controlPoint1: NSPoint(x: -3.5, y: -15.0), controlPoint2: NSPoint(x: -6.5, y: -14.6))
        cord.curve(to: NSPoint(x: -9.2, y: -11.6), controlPoint1: NSPoint(x: -9.2, y: -13.6), controlPoint2: NSPoint(x: -9.3, y: -12.4))
        stroke(cord, goldDk, 1.1)
        stroke(cord, gold, 0.6)
        let tassel = NSBezierPath()
        tassel.move(to: NSPoint(x: -9.6, y: -11.9))
        tassel.line(to: NSPoint(x: -8.8, y: -11.9))
        tassel.line(to: NSPoint(x: -8.1, y: -8.6))
        tassel.line(to: NSPoint(x: -10.3, y: -8.6))
        tassel.close()
        gold.setFill(); tassel.fill()
        goldDk.setStroke(); tassel.lineWidth = 0.4; tassel.stroke()
        let button = NSBezierPath(ovalIn: NSRect(x: -0.75, y: -16.0, width: 1.5, height: 1.2))
        gold.setFill(); button.fill()
    }

    // MARK: - The "ta-da" when she changes the outfit

    /// Five sparkles pop out around the mug and fade, in about 0.7 s. `feet` is where the mug stands, `k` its scale.
    static func drawSparkles(age: CGFloat, feet: CGPoint, scale k: CGFloat = 1) {
        let life: CGFloat = 0.7
        guard age >= 0, age < life + 0.12 else { return }
        // close enough to stay inside the bar when the mug stands at its far left end (x 16) and under its top edge
        let spots: [(dx: CGFloat, dy: CGFloat, size: CGFloat, delay: CGFloat, gold: Bool)] = [
            (-12.0, -11.0, 2.3, 0.00, true), (12.5, -15.5, 2.1, 0.04, false), (-8.5, -17.0, 1.6, 0.09, false),
            (14.0, -6.0, 1.8, 0.07, true), (4.0, -18.5, 1.5, 0.12, true)]
        for s in spots {
            let a = age - s.delay
            guard a > 0, a < life else { continue }
            let u = a / life
            let grow = min(1, u * 5)
            let fade = 1 - max(0, (u - 0.45) / 0.55)
            let drift = 1 + 0.1 * u
            let c = CGPoint(x: feet.x + s.dx * k * drift, y: feet.y + s.dy * k * drift)
            let color = s.gold ? NSColor(srgbRed: 1.0, green: 0.86, blue: 0.35, alpha: fade) : NSColor.white.withAlphaComponent(fade)
            color.setFill()
            sparklePath(at: c, size: s.size * k * grow * (1.1 - 0.25 * u)).fill()
        }
    }

    private static func sparklePath(at c: CGPoint, size r: CGFloat) -> NSBezierPath {
        let p = NSBezierPath(), w = r * 0.24
        p.move(to: NSPoint(x: c.x, y: c.y - r))
        p.curve(to: NSPoint(x: c.x + r, y: c.y), controlPoint1: NSPoint(x: c.x + w, y: c.y - w), controlPoint2: NSPoint(x: c.x + w, y: c.y - w))
        p.curve(to: NSPoint(x: c.x, y: c.y + r), controlPoint1: NSPoint(x: c.x + w, y: c.y + w), controlPoint2: NSPoint(x: c.x + w, y: c.y + w))
        p.curve(to: NSPoint(x: c.x - r, y: c.y), controlPoint1: NSPoint(x: c.x - w, y: c.y + w), controlPoint2: NSPoint(x: c.x - w, y: c.y + w))
        p.curve(to: NSPoint(x: c.x, y: c.y - r), controlPoint1: NSPoint(x: c.x - w, y: c.y - w), controlPoint2: NSPoint(x: c.x - w, y: c.y - w))
        p.close()
        return p
    }
}
