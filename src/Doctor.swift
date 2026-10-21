import Cocoa

// ===========================================================================
// The doctor: a small character who lives in the purple Control Strip pill.
//
// It replaces the ☀️ / 👋 / 🌙 / ✨ emoji. He studies, sits against the wall with a
// coffee, listens to a patient's heart, walks about, waves hello, cheers when a
// focus session ends and sleeps at night. The room has a window that shows the
// time of day (the emoji's old job).
//
// DoctorArt is PURE DRAWING: a DoctorFrame in, pixels out. No state, no clock,
// so the preview can render any moment and an animator can drive it later.
// Everything is drawn TOP-DOWN (y grows downward), like every view on the bar,
// into a box whose origin is (0,0).
// ===========================================================================

enum DayPart {
    case morning, afternoon, evening, night
    static func now(_ date: Date = Date()) -> DayPart { at(hour: Calendar.current.component(.hour, from: date)) }
    static func at(hour: Int) -> DayPart {
        switch hour {
        case 5..<12:  return .morning
        case 12..<18: return .afternoon
        case 18..<23: return .evening
        default:      return .night
        }
    }
}

enum DoctorActivity: Equatable { case stand, walk, wave, study, patient, wallSit, cheer, sleep }

enum DoctorMood { case neutral, happy, focused, sleepy, asleep, surprised }

struct DoctorFrame {
    var activity: DoctorActivity = .stand
    /// Seconds into the activity: drives every cycle (steps, page turns, heartbeat, steam).
    var t: Double = 0
    /// Where the doctor stands (centre), for the activities that move.
    var x: CGFloat = 33
    var facing: CGFloat = 1          // +1 looks right, -1 looks left
    var blink: CGFloat = 0           // 0 open ... 1 shut
    var day: DayPart = .afternoon
    /// Sitting by the wall: a break (coffee in hand) rather than just resting.
    var coffee = true
}

enum DoctorArt {

    // MARK: Palette

    static let ink       = NSColor(srgbRed: 0.17, green: 0.07, blue: 0.30, alpha: 0.92)   // deep violet outline: sits in the purple box
    static let skin      = NSColor(srgbRed: 0.98, green: 0.82, blue: 0.68, alpha: 1)
    static let skinDark  = NSColor(srgbRed: 0.90, green: 0.68, blue: 0.54, alpha: 1)
    static let coatTop   = NSColor(white: 1.0, alpha: 1)
    static let coatBot   = NSColor(srgbRed: 0.83, green: 0.86, blue: 0.97, alpha: 1)
    static let scrub     = NSColor(srgbRed: 0.16, green: 0.70, blue: 0.72, alpha: 1)
    static let scrubDark = NSColor(srgbRed: 0.09, green: 0.48, blue: 0.58, alpha: 1)
    static let hairTop   = NSColor(srgbRed: 0.55, green: 0.34, blue: 0.22, alpha: 1)    // brunette
    static let hairBot   = NSColor(srgbRed: 0.30, green: 0.17, blue: 0.11, alpha: 1)
    static let scrunchie = NSColor(srgbRed: 0.48, green: 0.93, blue: 0.85, alpha: 1)    // the mint touch
    static let steth     = NSColor(srgbRed: 0.08, green: 0.45, blue: 0.62, alpha: 1)
    static let blush     = NSColor(srgbRed: 1.0, green: 0.60, blue: 0.70, alpha: 0.75)
    static let faceInk   = NSColor(srgbRed: 0.20, green: 0.07, blue: 0.14, alpha: 1)
    static let wood      = NSColor(srgbRed: 0.55, green: 0.34, blue: 0.22, alpha: 1)

    // MARK: Small helpers

    private static func gradient(_ path: NSBezierPath, _ top: NSColor, _ bottom: NSColor) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let b = path.bounds
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1])!
        g.drawLinearGradient(grad, start: CGPoint(x: 0, y: b.minY), end: CGPoint(x: 0, y: b.maxY), options: [])
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func solid(_ path: NSBezierPath, _ top: NSColor, _ bottom: NSColor? = nil, line: CGFloat = 0.7) {
        if let bottom { gradient(path, top, bottom) } else { top.setFill(); path.fill() }
        ink.setStroke(); path.lineWidth = line; path.lineJoinStyle = .round; path.stroke()
    }

    private static func limb(_ a: CGPoint, _ b: CGPoint, width w: CGFloat, fill: NSColor) {
        let p = NSBezierPath(); p.move(to: a); p.line(to: b)
        p.lineCapStyle = .round
        ink.setStroke(); p.lineWidth = w + 1.1; p.stroke()
        fill.setStroke(); p.lineWidth = w; p.stroke()
    }

    private static func dot(_ c: CGPoint, _ r: CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    }

    // MARK: The figure

    private struct Figure {
        var x: CGFloat
        var feet: CGFloat
        var facing: CGFloat = 1
        var bob: CGFloat = 0                    // whole upper body up, in points
        var stride: CGFloat = 0                 // walking phase, -1...1
        var armA: CGFloat = 14                  // degrees out from hanging (0 = down, 90 = sideways, 150 = up)
        var armB: CGFloat = 14
        var handA: CGPoint? = nil               // or put the hand exactly here (figure space)
        var handB: CGPoint? = nil
        var mood: DoctorMood = .neutral
        var blink: CGFloat = 0
        var look: CGFloat = 0                   // -1...1
        var sitting = false
        var glasses = false
        var tilt: CGFloat = 0                   // head dips forward, in points
        var lean: CGFloat = 0                   // whole body leans toward where she faces, in degrees (a walk's waddle)
        var hairSwing: CGFloat = 0              // the ponytail's swing, -1...1
        var scale: CGFloat = 0.92
    }

    /// Draws the doctor. Figure space: origin at the soles, +y DOWN (so up is negative), 1 unit = 1pt before `scale`.
    private static func drawFigure(_ p: Figure) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.translateBy(x: p.x, y: p.feet)
        g.scaleBy(x: p.scale * p.facing, y: p.scale)            // facing -1 mirrors the whole figure
        defer { g.restoreGState() }

        // shadow (stays flat on the floor)
        NSColor.black.withAlphaComponent(0.22).setFill()
        NSBezierPath(ovalIn: NSRect(x: p.sitting ? -6 : -5.6, y: -0.9, width: p.sitting ? 15 : 11.2, height: 2.0)).fill()
        g.rotate(by: p.lean * .pi / 180)                        // + leans toward +x (his facing side): rotation is about the soles

        // legs
        if p.sitting {
            // sitting on the floor, legs straight out in front
            limb(CGPoint(x: 0.5, y: -2.4), CGPoint(x: 7.4, y: -1.9), width: 2.5, fill: scrubDark)
            limb(CGPoint(x: -0.5, y: -1.6), CGPoint(x: 8.4, y: -1.2), width: 2.5, fill: scrub)
            for sx in [CGFloat(7.4), 8.4] {
                let sy: CGFloat = sx > 8 ? -1.2 : -1.9
                solid(NSBezierPath(ovalIn: NSRect(x: sx - 0.6, y: sy - 1.2, width: 3.0, height: 2.4)), .white, line: 0.6)
            }
        } else {
            for s in [CGFloat(-1), 1] {
                let phase = s < 0 ? p.stride : -p.stride
                let dx = 1.3 * phase
                let lift = 1.3 * max(0, phase)
                let hip = CGPoint(x: s * 2.0, y: -4.8)
                let foot = CGPoint(x: s * 2.0 + dx, y: -1.7 - lift)
                limb(hip, foot, width: 2.6, fill: scrubDark)
                solid(NSBezierPath(ovalIn: NSRect(x: foot.x - 1.5 + 0.6, y: foot.y - 0.3, width: 3.6, height: 2.1)), .white, line: 0.6)
            }
        }

        // everything above the hips (lowered when sitting)
        g.saveGState()
        if p.sitting { g.translateBy(x: 0, y: 2.7) }
        let top = -13.0 - p.bob
        let hem = -3.6 - p.bob

        // coat
        let coat = NSBezierPath(roundedRect: NSRect(x: -5.0, y: top, width: 10.0, height: hem - top), xRadius: 2.2, yRadius: 2.2)
        solid(coat, coatTop, coatBot)
        // scrub shirt in the V of the lapels
        let vee = NSBezierPath()
        vee.move(to: CGPoint(x: -2.1, y: top + 0.1)); vee.line(to: CGPoint(x: 2.1, y: top + 0.1)); vee.line(to: CGPoint(x: 0, y: top + 3.9)); vee.close()
        solid(vee, scrub, line: 0.55)
        // centre seam, pocket and pen
        ink.withAlphaComponent(0.35).setStroke()
        let seam = NSBezierPath(); seam.move(to: CGPoint(x: 0, y: top + 4.4)); seam.line(to: CGPoint(x: 0, y: hem - 0.3)); seam.lineWidth = 0.5; seam.stroke()
        let pocket = NSBezierPath(roundedRect: NSRect(x: -3.9, y: top + 5.2, width: 2.3, height: 1.9), xRadius: 0.4, yRadius: 0.4)
        pocket.lineWidth = 0.5; pocket.stroke()
        steth.setStroke()
        let pen = NSBezierPath(); pen.move(to: CGPoint(x: -3.1, y: top + 4.7)); pen.line(to: CGPoint(x: -3.1, y: top + 5.9)); pen.lineWidth = 0.6; pen.stroke()

        // stethoscope round the neck, the chest-piece resting on the coat
        steth.setStroke()
        for s in [CGFloat(-1), 1] {
            let tube = NSBezierPath()
            tube.move(to: CGPoint(x: s * 2.3, y: top + 0.2))
            tube.curve(to: CGPoint(x: 0.7, y: top + 5.2), controlPoint1: CGPoint(x: s * 3.4, y: top + 3.0), controlPoint2: CGPoint(x: s * 1.8, y: top + 5.0))
            tube.lineWidth = 0.95; tube.lineCapStyle = .round; tube.stroke()
        }
        solid(dot(CGPoint(x: 0.7, y: top + 5.9), 1.15), NSColor(srgbRed: 0.88, green: 0.92, blue: 0.97, alpha: 1), line: 0.5)

        // arms
        for s in [CGFloat(-1), 1] {
            let shoulder = CGPoint(x: s * 4.6, y: top + 1.5)
            let hand: CGPoint
            if let h = (s < 0 ? p.handA : p.handB) {
                hand = CGPoint(x: h.x, y: h.y - (p.sitting ? 0 : 0))
            } else {
                let deg = (s < 0 ? p.armA : p.armB) * .pi / 180
                hand = CGPoint(x: shoulder.x + s * sin(deg) * 5.1, y: shoulder.y + cos(deg) * 5.1)
            }
            limb(shoulder, hand, width: 2.5, fill: coatTop)
            solid(dot(hand, 1.35), skin, line: 0.55)
        }

        // head: long brunette hair framing the face, a ponytail behind, a side-swept fringe in front
        let cy = -17.5 - p.bob + p.tilt
        drawHairBehind(cy: cy, swing: p.hairSwing)
        let head = NSBezierPath(ovalIn: NSRect(x: -4.9, y: cy - 4.5, width: 9.8, height: 9.0))
        solid(head, skin, skinDark)
        NSGraphicsContext.saveGraphicsState()
        head.addClip()
        let fringe = NSBezierPath()
        fringe.move(to: CGPoint(x: -5.6, y: cy + 2.2))
        fringe.curve(to: CGPoint(x: -0.9, y: cy - 2.5), controlPoint1: CGPoint(x: -5.2, y: cy - 1.0), controlPoint2: CGPoint(x: -3.0, y: cy - 2.9))
        fringe.curve(to: CGPoint(x: 5.6, y: cy + 1.4), controlPoint1: CGPoint(x: 1.6, y: cy - 2.3), controlPoint2: CGPoint(x: 4.6, y: cy - 0.5))
        let hairline = fringe.copy() as! NSBezierPath
        fringe.line(to: CGPoint(x: 5.6, y: cy - 6)); fringe.line(to: CGPoint(x: -5.6, y: cy - 6)); fringe.close()
        gradient(fringe, hairTop, hairBot)
        NSColor(srgbRed: 0.22, green: 0.12, blue: 0.08, alpha: 0.8).setStroke()
        hairline.lineWidth = 0.7; hairline.stroke()
        NSColor.white.withAlphaComponent(0.30).setFill()
        NSBezierPath(ovalIn: NSRect(x: -3.4, y: cy - 4.1, width: 3.4, height: 1.0)).fill()
        NSGraphicsContext.restoreGraphicsState()
        ink.setStroke(); head.lineWidth = 0.7; head.stroke()
        solid(dot(CGPoint(x: -4.5, y: cy - 1.9), 1.15), scrunchie, line: 0.5)     // the hair tie, at the back of her head

        drawFace(p, centre: CGPoint(x: 0, y: cy))
        g.restoreGState()
    }

    /// Long locks down both sides of the face, and the ponytail (behind her, on the -x side, swinging with `swing`).
    private static func drawHairBehind(cy: CGFloat, swing: CGFloat) {
        for s in [CGFloat(-1), 1] {
            let lock = NSBezierPath()
            lock.move(to: CGPoint(x: s * 4.2, y: cy - 2.2))
            lock.curve(to: CGPoint(x: s * 5.6, y: cy + 5.7), controlPoint1: CGPoint(x: s * 6.3, y: cy - 0.6), controlPoint2: CGPoint(x: s * 6.5, y: cy + 3.3))
            lock.curve(to: CGPoint(x: s * 3.3, y: cy + 5.5), controlPoint1: CGPoint(x: s * 5.1, y: cy + 6.8), controlPoint2: CGPoint(x: s * 3.7, y: cy + 6.5))
            lock.close()
            solid(lock, hairTop, hairBot, line: 0.6)
        }
        let base = CGPoint(x: -4.3, y: cy - 1.9)
        let ang = (22 + 24 * swing) * .pi / 180            // 0 = straight down; larger swings away from her
        let len: CGFloat = 7.6
        let dir = CGPoint(x: -sin(ang), y: cos(ang))
        let nrm = CGPoint(x: -dir.y, y: dir.x)
        func P(_ along: CGFloat, _ across: CGFloat) -> CGPoint {
            CGPoint(x: base.x + dir.x * along + nrm.x * across, y: base.y + dir.y * along + nrm.y * across)
        }
        let tail = NSBezierPath()
        tail.move(to: P(0, -1.2))
        tail.curve(to: P(len, 0), controlPoint1: P(len * 0.35, -2.9), controlPoint2: P(len * 0.8, -1.9))
        tail.curve(to: P(0, 1.2), controlPoint1: P(len * 0.8, 1.9), controlPoint2: P(len * 0.35, 2.9))
        tail.close()
        solid(tail, hairTop, hairBot, line: 0.6)
        NSColor.white.withAlphaComponent(0.28).setStroke()
        let strand = NSBezierPath(); strand.move(to: P(1.2, -0.7)); strand.curve(to: P(len * 0.75, -0.4), controlPoint1: P(len * 0.3, -1.6), controlPoint2: P(len * 0.6, -1.2))
        strand.lineWidth = 0.5; strand.lineCapStyle = .round; strand.stroke()
    }

    private static func drawFace(_ p: Figure, centre c: CGPoint) {
        let ey = c.y + 1.3, ex: CGFloat = 1.95
        let look = p.look * 0.55
        faceInk.setFill(); faceInk.setStroke()
        switch p.mood {
        case .neutral, .sleepy, .surprised, .focused:
            let r: CGFloat = p.mood == .surprised ? 1.05 : 0.82
            var open = 1 - p.blink
            if p.mood == .sleepy { open *= 0.45 }
            let dy: CGFloat = p.mood == .focused ? 0.35 : 0
            for s in [CGFloat(-1), 1] {
                let h = max(0.3, 2 * r * open)
                faceInk.setFill()
                NSBezierPath(ovalIn: NSRect(x: s * ex + look - r, y: ey + dy - h / 2, width: 2 * r, height: h)).fill()
                if open > 0.5 && p.mood != .sleepy {
                    NSColor.white.setFill()
                    NSBezierPath(ovalIn: NSRect(x: s * ex + look - 0.05, y: ey + dy - h / 2 + 0.15, width: 0.55, height: 0.55)).fill()
                }
            }
        case .happy:
            for s in [CGFloat(-1), 1] {
                let a = NSBezierPath()
                a.move(to: CGPoint(x: s * ex + look - 0.95, y: ey + 0.35))
                a.curve(to: CGPoint(x: s * ex + look + 0.95, y: ey + 0.35),
                        controlPoint1: CGPoint(x: s * ex + look - 0.4, y: ey - 1.0), controlPoint2: CGPoint(x: s * ex + look + 0.4, y: ey - 1.0))
                a.lineWidth = 0.7; a.lineCapStyle = .round; faceInk.setStroke(); a.stroke()
            }
        case .asleep:
            for s in [CGFloat(-1), 1] {
                let a = NSBezierPath()
                a.move(to: CGPoint(x: s * ex - 0.95, y: ey - 0.1))
                a.curve(to: CGPoint(x: s * ex + 0.95, y: ey - 0.1),
                        controlPoint1: CGPoint(x: s * ex - 0.4, y: ey + 1.0), controlPoint2: CGPoint(x: s * ex + 0.4, y: ey + 1.0))
                a.lineWidth = 0.7; a.lineCapStyle = .round; faceInk.setStroke(); a.stroke()
            }
        }
        // glasses (studying)
        if p.glasses {
            ink.setStroke()
            for s in [CGFloat(-1), 1] {
                let r = dot(CGPoint(x: s * ex + look * 0.5, y: ey + (p.mood == .focused ? 0.3 : 0)), 1.45)
                r.lineWidth = 0.55; r.stroke()
            }
            let bridge = NSBezierPath(); bridge.move(to: CGPoint(x: -0.5, y: ey)); bridge.line(to: CGPoint(x: 0.5, y: ey)); bridge.lineWidth = 0.5; bridge.stroke()
        }
        // cheeks and mouth
        blush.setFill()
        for s in [CGFloat(-1), 1] {
            NSBezierPath(ovalIn: NSRect(x: s * 3.2 - 0.75, y: ey + 1.05, width: 1.5, height: 0.9)).fill()
        }
        let my = c.y + 3.15
        faceInk.setStroke(); faceInk.setFill()
        switch p.mood {
        case .happy:
            let m = NSBezierPath()
            m.move(to: CGPoint(x: -1.1, y: my)); m.line(to: CGPoint(x: 1.1, y: my))
            m.curve(to: CGPoint(x: -1.1, y: my), controlPoint1: CGPoint(x: 1.0, y: my + 1.7), controlPoint2: CGPoint(x: -1.0, y: my + 1.7))
            m.fill()
        case .surprised:
            NSBezierPath(ovalIn: NSRect(x: -0.55, y: my - 0.1, width: 1.1, height: 1.3)).fill()
        case .sleepy:
            let m = NSBezierPath(); m.move(to: CGPoint(x: -0.6, y: my + 0.3)); m.line(to: CGPoint(x: 0.6, y: my + 0.3))
            m.lineWidth = 0.6; m.lineCapStyle = .round; m.stroke()
        default:
            let m = NSBezierPath()
            m.move(to: CGPoint(x: -0.9, y: my)); m.curve(to: CGPoint(x: 0.9, y: my), controlPoint1: CGPoint(x: -0.4, y: my + 0.8), controlPoint2: CGPoint(x: 0.4, y: my + 0.8))
            m.lineWidth = 0.65; m.lineCapStyle = .round; m.stroke()
        }
    }

    // MARK: Props

    private static func sparkle(_ c: CGPoint, _ r: CGFloat, alpha: CGFloat = 1) {
        let s = NSBezierPath()
        s.move(to: CGPoint(x: c.x, y: c.y - r))
        s.curve(to: CGPoint(x: c.x + r, y: c.y), controlPoint1: CGPoint(x: c.x + 0.1 * r, y: c.y - 0.1 * r), controlPoint2: CGPoint(x: c.x + 0.1 * r, y: c.y - 0.1 * r))
        s.curve(to: CGPoint(x: c.x, y: c.y + r), controlPoint1: CGPoint(x: c.x + 0.1 * r, y: c.y + 0.1 * r), controlPoint2: CGPoint(x: c.x + 0.1 * r, y: c.y + 0.1 * r))
        s.curve(to: CGPoint(x: c.x - r, y: c.y), controlPoint1: CGPoint(x: c.x - 0.1 * r, y: c.y + 0.1 * r), controlPoint2: CGPoint(x: c.x - 0.1 * r, y: c.y + 0.1 * r))
        s.curve(to: CGPoint(x: c.x, y: c.y - r), controlPoint1: CGPoint(x: c.x - 0.1 * r, y: c.y - 0.1 * r), controlPoint2: CGPoint(x: c.x - 0.1 * r, y: c.y - 0.1 * r))
        NSColor(srgbRed: 1, green: 0.93, blue: 0.5, alpha: alpha).setFill(); s.fill()
    }

    private static func zzz(_ origin: CGPoint, t: Double) {
        let stage = Int(t / 0.9) % 4
        let frames: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [(0, 0, 5.0, 0.95), (1.2, -2.0, 6.0, 0.9), (2.6, -4.0, 7.0, 0.8), (3.6, -6.0, 7.0, 0.35)]
        let f = frames[stage]
        ("z" as NSString).draw(at: NSPoint(x: origin.x + f.0, y: origin.y + f.1), withAttributes: [
            .font: NSFont.systemFont(ofSize: f.2, weight: .bold), .foregroundColor: NSColor.white.withAlphaComponent(f.3)])
    }

    /// A tiny cup of coffee with steam. `c` is the centre of the cup.
    private static func cup(at c: CGPoint, t: Double, tilt: CGFloat = 0) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.translateBy(x: c.x, y: c.y); g.rotate(by: tilt)
        let handle = NSBezierPath(); handle.move(to: CGPoint(x: 2.0, y: -1.2)); handle.curve(to: CGPoint(x: 2.0, y: 0.9), controlPoint1: CGPoint(x: 4.0, y: -1.4), controlPoint2: CGPoint(x: 4.0, y: 1.1))
        ink.setStroke(); handle.lineWidth = 1.8; handle.stroke()
        NSColor(srgbRed: 0.97, green: 0.90, blue: 0.78, alpha: 1).setStroke(); handle.lineWidth = 0.9; handle.stroke()
        let body = NSBezierPath(roundedRect: NSRect(x: -2.3, y: -2.0, width: 4.6, height: 4.2), xRadius: 1.1, yRadius: 1.1)
        solid(body, NSColor(srgbRed: 1.0, green: 0.97, blue: 0.9, alpha: 1), NSColor(srgbRed: 0.93, green: 0.82, blue: 0.68, alpha: 1), line: 0.55)
        NSColor(srgbRed: 0.35, green: 0.19, blue: 0.11, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: -1.8, y: -2.25, width: 3.6, height: 1.1)).fill()
        for i in 0..<2 {
            let ph = t * 1.4 + Double(i) * 1.7
            let rise = CGFloat(ph.truncatingRemainder(dividingBy: 2.4)) / 2.4
            let w = NSBezierPath()
            let x0 = CGFloat(i == 0 ? -0.8 : 0.9)
            w.move(to: CGPoint(x: x0, y: -3.0))
            w.curve(to: CGPoint(x: x0 + CGFloat(sin(ph * 2)) * 0.6, y: -3.0 - 3.6 * (0.4 + 0.6 * rise)),
                    controlPoint1: CGPoint(x: x0 + 1.0, y: -4.0), controlPoint2: CGPoint(x: x0 - 1.0, y: -5.0))
            NSColor.white.withAlphaComponent(0.9 * (1 - rise)).setStroke(); w.lineWidth = 0.8; w.lineCapStyle = .round; w.stroke()
        }
        g.restoreGState()
    }

    private static func drawBook(spineAt c: CGPoint, flip: CGFloat) {
        // an open book seen from the front: two pages, a cover edge, a few lines of text
        let w: CGFloat = 4.9, hTop: CGFloat = 5.0, hBot: CGFloat = 5.6
        let cover = NSBezierPath()
        cover.move(to: CGPoint(x: c.x - w - 0.5, y: c.y - hTop + 0.6)); cover.line(to: CGPoint(x: c.x + w + 0.5, y: c.y - hTop + 0.6))
        cover.line(to: CGPoint(x: c.x + w + 0.5, y: c.y + hBot - 0.3)); cover.line(to: CGPoint(x: c.x - w - 0.5, y: c.y + hBot - 0.3)); cover.close()
        solid(cover, NSColor(srgbRed: 0.95, green: 0.55, blue: 0.30, alpha: 1), line: 0.6)
        let left = NSBezierPath()
        left.move(to: CGPoint(x: c.x - w, y: c.y - hTop)); left.line(to: CGPoint(x: c.x, y: c.y - hTop + 0.7))
        left.line(to: CGPoint(x: c.x, y: c.y + hBot - 0.7)); left.line(to: CGPoint(x: c.x - w, y: c.y + hBot - 1.2)); left.close()
        solid(left, NSColor(srgbRed: 1, green: 0.99, blue: 0.95, alpha: 1), line: 0.5)
        // right page, or its turning edge: flip runs 1 (flat) ... -1 (turned over)
        let rw = w * flip
        let right = NSBezierPath()
        right.move(to: CGPoint(x: c.x, y: c.y - hTop + 0.7)); right.line(to: CGPoint(x: c.x + rw, y: c.y - hTop))
        right.line(to: CGPoint(x: c.x + rw, y: c.y + hBot - 1.2)); right.line(to: CGPoint(x: c.x, y: c.y + hBot - 0.7)); right.close()
        solid(right, NSColor(srgbRed: 1, green: 0.99, blue: 0.95, alpha: 1), line: 0.5)
        ink.withAlphaComponent(0.4).setStroke()
        for i in 0..<3 {
            let y = c.y - hTop + 1.8 + CGFloat(i) * 1.5
            let l = NSBezierPath(); l.move(to: CGPoint(x: c.x - w + 0.8, y: y)); l.line(to: CGPoint(x: c.x - 0.8, y: y + 0.2)); l.lineWidth = 0.4; l.stroke()
            if flip > 0.4 {
                let r = NSBezierPath(); r.move(to: CGPoint(x: c.x + 0.8, y: y + 0.2)); r.line(to: CGPoint(x: c.x + rw - 0.8, y: y)); r.lineWidth = 0.4; r.stroke()
            }
        }
    }

    /// The little bed. `bounce` lifts the blanket (breathing). Returns nothing: the patient is drawn by the caller.
    private static func drawBedFrame(floor F: CGFloat, x0: CGFloat, x1: CGFloat) {
        // legs, frame, headboard
        NSColor(srgbRed: 0.40, green: 0.24, blue: 0.16, alpha: 1).setFill()
        for lx in [x0 + 1.5, x1 - 3.0] { NSBezierPath(roundedRect: NSRect(x: lx, y: F - 2.8, width: 1.6, height: 2.9), xRadius: 0.5, yRadius: 0.5).fill() }
        solid(NSBezierPath(roundedRect: NSRect(x: x0, y: F - 5.8, width: x1 - x0, height: 3.4), xRadius: 1.2, yRadius: 1.2), wood, line: 0.6)
        solid(NSBezierPath(roundedRect: NSRect(x: x1 - 2.2, y: F - 12.6, width: 2.6, height: 10.4), xRadius: 1.1, yRadius: 1.1), wood, line: 0.6)
        // mattress
        solid(NSBezierPath(roundedRect: NSRect(x: x0 + 0.6, y: F - 7.4, width: x1 - x0 - 2.0, height: 2.4), xRadius: 1.0, yRadius: 1.0), .white, line: 0.55)
    }

    private static func drawWindow(_ day: DayPart, in r: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let path = NSBezierPath(roundedRect: r, xRadius: 1.2, yRadius: 1.2)
        let sky: (NSColor, NSColor)
        switch day {
        case .morning:   sky = (NSColor(srgbRed: 0.70, green: 0.88, blue: 1.0, alpha: 1), NSColor(srgbRed: 1.0, green: 0.90, blue: 0.70, alpha: 1))
        case .afternoon: sky = (NSColor(srgbRed: 0.35, green: 0.68, blue: 1.0, alpha: 1), NSColor(srgbRed: 0.65, green: 0.86, blue: 1.0, alpha: 1))
        case .evening:   sky = (NSColor(srgbRed: 0.40, green: 0.30, blue: 0.70, alpha: 1), NSColor(srgbRed: 1.0, green: 0.62, blue: 0.40, alpha: 1))
        case .night:     sky = (NSColor(srgbRed: 0.05, green: 0.06, blue: 0.22, alpha: 1), NSColor(srgbRed: 0.14, green: 0.12, blue: 0.40, alpha: 1))
        }
        gradient(path, sky.0, sky.1)
        g.saveGState()
        path.addClip()
        switch day {
        case .morning:
            NSColor(srgbRed: 1, green: 0.88, blue: 0.3, alpha: 1).setFill(); dot(CGPoint(x: r.maxX - 3.2, y: r.maxY - 2.6), 1.9).fill()
        case .afternoon:
            NSColor.white.withAlphaComponent(0.95).setFill()
            NSBezierPath(ovalIn: NSRect(x: r.minX + 1.2, y: r.minY + 2.0, width: 4.4, height: 2.0)).fill()
            NSBezierPath(ovalIn: NSRect(x: r.minX + 2.6, y: r.minY + 1.2, width: 3.0, height: 2.2)).fill()
        case .evening:
            NSColor(srgbRed: 1, green: 0.80, blue: 0.35, alpha: 1).setFill(); dot(CGPoint(x: r.midX, y: r.maxY - 0.5), 2.4).fill()
        case .night:
            NSColor(srgbRed: 1, green: 0.96, blue: 0.80, alpha: 1).setFill(); dot(CGPoint(x: r.minX + 3.2, y: r.minY + 3.0), 1.9).fill()
            sky.1.setFill(); dot(CGPoint(x: r.minX + 4.1, y: r.minY + 2.4), 1.7).fill()
            NSColor.white.setFill()
            dot(CGPoint(x: r.maxX - 2.4, y: r.minY + 2.2), 0.45).fill(); dot(CGPoint(x: r.maxX - 3.4, y: r.maxY - 2.4), 0.35).fill()
        }
        g.restoreGState()
        // frame and cross bars
        NSColor.white.withAlphaComponent(0.9).setStroke()
        let bars = NSBezierPath()
        bars.move(to: CGPoint(x: r.midX, y: r.minY)); bars.line(to: CGPoint(x: r.midX, y: r.maxY))
        bars.move(to: CGPoint(x: r.minX, y: r.midY)); bars.line(to: CGPoint(x: r.maxX, y: r.midY))
        bars.lineWidth = 0.55; bars.stroke()
        path.lineWidth = 1.0; path.stroke()
        ink.withAlphaComponent(0.5).setStroke(); path.lineWidth = 0.35; path.stroke()
    }

    // MARK: Scenes

    /// Draws the whole scene for one frame, clipped to the pill's rounded shape. Top-down, origin at the box's top-left.
    static func draw(_ f: DoctorFrame, in box: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: box.minX, y: box.minY)
        let W = box.width, H = box.height
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: W, height: H), xRadius: 6, yRadius: 6).addClip()
        let F = H - 3.6                                         // the floor the doctor stands on

        // room: a darker floor, a skirting line, and the window (the old emoji's job: time of day)
        NSColor.black.withAlphaComponent(0.13).setFill()
        NSRect(x: 0, y: F + 0.6, width: W, height: H - F).fill()
        NSColor.white.withAlphaComponent(0.20).setFill()
        NSRect(x: 0, y: F + 0.5, width: W, height: 0.8).fill()
        drawWindow(f.day, in: NSRect(x: W - 16.5, y: 3.0, width: 10.5, height: 8.6))

        let t = f.t
        switch f.activity {

        case .stand:
            drawFigure(Figure(x: f.x, feet: F, facing: f.facing, bob: CGFloat(0.22 * sin(2 * .pi * t / 2.6)),
                              mood: .neutral, blink: f.blink, look: CGFloat(0.8 * sin(t * 0.7)), hairSwing: CGFloat(0.25 * sin(t * 1.3))))

        case .walk:
            let s = CGFloat(sin(2 * .pi * t * 2.0))
            drawFigure(Figure(x: f.x, feet: F, facing: f.facing, bob: 0.5 * abs(s), stride: s,
                              armA: 16 + 13 * s, armB: 16 - 13 * s, mood: .neutral, blink: f.blink, look: 0.8, lean: 3.5 + 2.2 * s,
                              hairSwing: CGFloat(sin(2 * .pi * t * 2.0 - 1.1))))

        case .wave:
            let wv = CGFloat(sin(2 * .pi * t * 2.6))
            drawFigure(Figure(x: f.x, feet: F, facing: f.facing, bob: CGFloat(0.5 * abs(sin(2 * .pi * t * 1.3))),
                              armA: 16, armB: 142 + 22 * wv, mood: .happy, blink: 0, look: 0, hairSwing: 0.35 * wv))
            let pulse = CGFloat(0.5 + 0.5 * sin(2 * .pi * t * 2.6 + 1.2))
            sparkle(CGPoint(x: f.x + 11 * f.facing, y: F - 20.5), 1.5 + 1.1 * pulse, alpha: 0.4 + 0.6 * pulse)

        case .study:
            // sitting, glasses on, a book in both hands; a page turns every few seconds; now and then an idea
            let cycle = t.truncatingRemainder(dividingBy: 6.0)
            let flip: CGFloat = cycle > 4.8 && cycle < 5.3 ? CGFloat(cos(.pi * (cycle - 4.8) / 0.5)) : 1
            drawFigure(Figure(x: f.x, feet: F, facing: f.facing, bob: CGFloat(0.15 * sin(t * 1.6)),
                              handA: CGPoint(x: -5.6, y: -7.0), handB: CGPoint(x: 5.6, y: -7.0),
                              mood: .focused, blink: f.blink, look: 0, sitting: true, glasses: true, tilt: 0.9))
            drawBook(spineAt: CGPoint(x: f.x, y: F - 4.0), flip: flip)
            let idea = t.truncatingRemainder(dividingBy: 11.0)
            if idea > 8.6 && idea < 10.0 {
                let pop = CGFloat(min(1, (idea - 8.6) / 0.25))
                let bulb = CGPoint(x: f.x + 8.5 * f.facing, y: F - 17.5)
                NSColor(srgbRed: 1, green: 0.92, blue: 0.4, alpha: 1).setFill()
                solid(dot(bulb, 1.9 * pop), NSColor(srgbRed: 1, green: 0.93, blue: 0.45, alpha: 1), line: 0.5)
                ink.setStroke()
                let base = NSBezierPath(); base.move(to: CGPoint(x: bulb.x - 0.9 * pop, y: bulb.y + 2.3 * pop)); base.line(to: CGPoint(x: bulb.x + 0.9 * pop, y: bulb.y + 2.3 * pop)); base.lineWidth = 0.8; base.stroke()
            }

        case .patient:
            let bedL: CGFloat = 39, bedR: CGFloat = W - 3.2
            drawBedFrame(floor: F, x0: bedL, x1: bedR)
            let beat = 0.86                                    // 70 bpm
            let u = t.truncatingRemainder(dividingBy: beat) / beat
            let lub = exp(-pow((u - 0.10) / 0.06, 2)), dub = 0.6 * exp(-pow((u - 0.34) / 0.06, 2))
            let better = t > 6.2                               // the all-clear
            // patient: pillow, head, blanket
            let px = bedR - 6.6, py = F - 10.2
            solid(NSBezierPath(roundedRect: NSRect(x: px - 4.2, y: F - 9.4, width: 8.4, height: 3.6), xRadius: 1.6, yRadius: 1.6), NSColor(srgbRed: 1, green: 0.96, blue: 0.9, alpha: 1), line: 0.55)
            let patientHead = dot(CGPoint(x: px, y: py), 3.3)
            solid(patientHead, skin, skinDark, line: 0.6)
            NSGraphicsContext.saveGraphicsState(); patientHead.addClip()
            NSColor(srgbRed: 0.26, green: 0.17, blue: 0.20, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: px - 3.6, y: py - 4.2, width: 7.2, height: 3.7)).fill()
            NSGraphicsContext.restoreGraphicsState()
            faceInk.setStroke()
            for s in [CGFloat(-1), 1] {
                let e = NSBezierPath()
                if better {
                    e.move(to: CGPoint(x: px + s * 1.3 - 0.6, y: py + 0.6)); e.curve(to: CGPoint(x: px + s * 1.3 + 0.6, y: py + 0.6), controlPoint1: CGPoint(x: px + s * 1.3 - 0.2, y: py - 0.2), controlPoint2: CGPoint(x: px + s * 1.3 + 0.2, y: py - 0.2))
                } else {
                    e.move(to: CGPoint(x: px + s * 1.3 - 0.6, y: py + 0.4)); e.curve(to: CGPoint(x: px + s * 1.3 + 0.6, y: py + 0.4), controlPoint1: CGPoint(x: px + s * 1.3 - 0.2, y: py + 1.1), controlPoint2: CGPoint(x: px + s * 1.3 + 0.2, y: py + 1.1))
                }
                e.lineWidth = 0.55; e.lineCapStyle = .round; e.stroke()
            }
            let blanket = NSBezierPath(roundedRect: NSRect(x: bedL + 1.0, y: F - 10.0 - CGFloat(0.25 * sin(t * 2.0)), width: px - 4.6 - bedL, height: 4.9), xRadius: 2.0, yRadius: 2.0)
            solid(blanket, NSColor(srgbRed: 0.35, green: 0.85, blue: 0.80, alpha: 1), NSColor(srgbRed: 0.18, green: 0.66, blue: 0.68, alpha: 1), line: 0.6)
            if better {                                        // the patient waves back
                let wv = CGFloat(sin(2 * .pi * t * 3))
                limb(CGPoint(x: px - 3.0, y: F - 6.6), CGPoint(x: px - 4.6 + 1.5 * wv, y: F - 13.0), width: 1.8, fill: NSColor(srgbRed: 0.35, green: 0.85, blue: 0.80, alpha: 1))
                solid(dot(CGPoint(x: px - 4.6 + 1.5 * wv, y: F - 13.4), 1.2), skin, line: 0.5)
            }
            // the doctor, bent over with the chest-piece on the blanket
            let dx: CGFloat = 34.5
            drawFigure(Figure(x: dx, feet: F, facing: 1, bob: 0.2, armA: 12,
                              handB: better ? CGPoint(x: 6.2, y: -15.5) : CGPoint(x: (bedL + 5.5 - dx) / 0.92, y: -8.4),
                              mood: better ? .happy : .focused, blink: better ? 0 : f.blink, look: 0.9, tilt: better ? 0 : 0.6))
            if !better {
                solid(dot(CGPoint(x: bedL + 5.7, y: F - 9.0), 1.2), NSColor(srgbRed: 0.88, green: 0.92, blue: 0.97, alpha: 1), line: 0.5)
                // the heart, pumping as the chest-piece listens
                let hs = 5.2 + 3.0 * CGFloat(lub + dub)
                let hp = MascotArt.heartPath(center: CGPoint(x: bedL + 9.5, y: F - 17.5), size: hs)
                solid(hp, NSColor(srgbRed: 1, green: 0.45, blue: 0.55, alpha: 1), NSColor(srgbRed: 0.90, green: 0.21, blue: 0.35, alpha: 1), line: 0.5)
            } else {
                sparkle(CGPoint(x: bedL + 9.5, y: F - 16.5), 2.0 + 0.6 * CGFloat(sin(t * 6)))
            }

        case .wallSit:
            // leaning back against the wall, legs out, a coffee in hand (a sip every few seconds)
            let cycle = t.truncatingRemainder(dividingBy: 5.5)
            let sip = cycle > 3.6 && cycle < 4.8 ? CGFloat(sin(.pi * (cycle - 3.6) / 1.2)) : 0
            let hand = CGPoint(x: 6.0 - 2.4 * sip, y: -6.6 - 3.4 * sip)
            drawFigure(Figure(x: 9.2, feet: F, facing: 1, bob: CGFloat(0.12 * sin(t * 1.4)),
                              armA: 10, handB: f.coffee ? hand : nil, mood: sip > 0.5 ? .happy : (f.coffee ? .neutral : .sleepy),
                              blink: f.blink, look: CGFloat(0.6 * sin(t * 0.5)), sitting: true))
            if f.coffee {
                cup(at: CGPoint(x: 9.2 + (hand.x + 1.2) * 0.92, y: F + (hand.y - 0.6 + 2.7) * 0.92), t: t, tilt: sip * -0.5)
            } else {
                zzz(CGPoint(x: 15.5, y: F - 17.0), t: t)
            }

        case .cheer:
            let jump = CGFloat(abs(sin(.pi * min(t, 1.4) / 0.7))) * (t < 1.4 ? 2.0 : 0)
            drawFigure(Figure(x: f.x, feet: F - jump, facing: 1, bob: 0.4, armA: 158, armB: 158, mood: .happy, blink: 0, hairSwing: CGFloat(sin(t * 14) * 0.6)))
            var seed: UInt64 = 11
            func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(Double(seed >> 11) / Double(1 << 53)) }
            var pieces = MascotArt.burst(at: CGPoint(x: f.x, y: F - 19), rand: rnd)
            var sim = 0.0
            while sim < t { MascotArt.step(&pieces, dt: 1.0 / 60); sim += 1.0 / 60 }
            MascotArt.drawConfetti(pieces)

        case .sleep:
            // night: in bed, the window dark, the moon out
            drawBedFrame(floor: F, x0: 36, x1: W - 3.2)
            let px = W - 3.2 - 6.8, py = F - 10.4
            solid(NSBezierPath(roundedRect: NSRect(x: px - 4.4, y: F - 9.4, width: 8.8, height: 3.8), xRadius: 1.7, yRadius: 1.7), NSColor(srgbRed: 1, green: 0.96, blue: 0.9, alpha: 1), line: 0.55)
            var fig = Figure(x: px, feet: py + 12.25, facing: 1, mood: .asleep, blink: 0, scale: 0.7)
            // just the head and cap, lying on the pillow: draw the figure with the body hidden below the blanket
            fig.sitting = false
            g.saveGState()
            NSBezierPath(rect: NSRect(x: px - 8, y: 0, width: 16, height: py + 3.4)).addClip()
            drawFigure(fig)
            g.restoreGState()
            let rise = CGFloat(0.35 * sin(2 * .pi * t / 3.2))
            let blanket = NSBezierPath(roundedRect: NSRect(x: 36.8, y: F - 9.6 - rise, width: px - 3.2 - 36.8, height: 4.5), xRadius: 2.0, yRadius: 2.0)
            solid(blanket, NSColor(srgbRed: 0.55, green: 0.50, blue: 0.95, alpha: 1), NSColor(srgbRed: 0.38, green: 0.34, blue: 0.80, alpha: 1), line: 0.6)
            zzz(CGPoint(x: px - 14, y: F - 17.0), t: t)
        }
    }
}
