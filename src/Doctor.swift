import Cocoa

// ===========================================================================
// The doctor: a small character who lives in the purple Control Strip pill.
//
// It replaces the ☀️ / 👋 / 🌙 / ✨ emoji. He studies, sits against the wall with a
// coffee, listens to a patient's heart, walks about, waves hello, cheers when a
// focus session ends and sleeps at night. The room has a window that shows the
// time of day (the emoji's old job).
//
// Since v1.24 she also follows what Loulou is doing: black over-ear headphones
// when hers are on, a bop when music plays, a code blue by the bed when the
// battery is nearly flat ("Clear!" when power is back), a REC dot and a hair
// fix on camera, a frown and a tap on her watch at a distraction, popcorn on
// the bed for a video, a run to class, a desk with a tiny laptop whose screen
// fills as Loulou types, teal scrubs at the hospital, a pink envelope while a
// note from Ahmad waits, a party hat on a friend's birthday, and a disco.
// With all of that off, every scene draws exactly as it did in v1.23.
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

enum DoctorActivity: Equatable {
    case stand, walk, wave, study, patient, wallSit, cheer, sleep
    case codeBlue                         // the battery is nearly flat: paddles ready by the bed, the light pulsing red
    case revive                           // power is back: "Clear!", a flash, a thumbs-up
    case hairFix                          // the camera came on: she smooths her hair and looks at us
    case watchTap                         // a distraction during focus: a frown, a tap on her watch, a wagging finger
    case popcorn                          // a video in the browser: popcorn on the bed
    case grabBag, run, away               // class soon: a bag, out through the edge, gone a moment
    case typing, facepalm, sent, saved    // at the desk with a tiny laptop
    case disco                            // the easter egg
    case envelope                         // a note from Ahmad is waiting: she holds it up
}

enum DoctorMood { case neutral, happy, focused, sleepy, asleep, surprised, stern, dismay }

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

    // What she wears and what is around her. All off draws every scene exactly as before.
    var headphones = false           // her black over-ears
    var scrubs = false               // at the hospital: teal scrubs instead of the white coat
    var partyHat = false             // a friend's birthday today
    var letter = false               // a note from Ahmad is waiting: a pink envelope in her pocket
    var onAir = false                // the camera is on: a REC dot in the corner
    var bop = false                  // music, and the scene allows it: head and ponytail on the beat, a note now and then
    /// Typing: key presses so far (how much text is on her screen, which hand is down) and seconds since the last one.
    var keys = 0
    var keyAge: Double = 9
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
    static let scrubTop  = NSColor(srgbRed: 0.24, green: 0.80, blue: 0.80, alpha: 1)    // hospital scrubs, a shade lighter than the trousers
    static let phones    = NSColor(srgbRed: 0.10, green: 0.10, blue: 0.12, alpha: 1)    // her black Sony over-ears
    static let letterPink = NSColor(srgbRed: 1.0, green: 0.62, blue: 0.78, alpha: 1)
    static let alarm     = NSColor(srgbRed: 1.0, green: 0.12, blue: 0.16, alpha: 1)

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
        var perch = false                       // on a stool: thighs forward, shins down
        var thumbB = false                      // hand B gives a thumbs-up
        var fingerB = false                     // hand B holds up a finger (wagging)
        var watchA = false                      // a wristwatch by hand A
        var handsOverHead = false               // hands drawn over the head, arms behind it (fixing her hair, a facepalm)
        var armABehind = false                  // arm A reaches round behind her (both hands on a laptop at her side)
        var wear = Wear()
    }

    /// What she has on, the same in every scene.
    private struct Wear {
        var headphones = false
        var scrubs = false
        var partyHat = false
        var letter = false
    }

    /// Where a point of the figure (figure space, as drawFigure sees it) lands in the room.
    private static func place(_ p: Figure, _ q: CGPoint) -> CGPoint {
        let a = p.lean * .pi / 180, y = q.y + (p.sitting ? 2.7 : 0)
        let r = CGPoint(x: q.x * cos(a) - y * sin(a), y: q.x * sin(a) + y * cos(a))
        return CGPoint(x: p.x + r.x * p.scale * p.facing, y: p.feet + r.y * p.scale)
    }

    /// Where hand A (s = -1) or B (s = 1) is, in figure space: the same sum drawFigure does.
    private static func hand(_ p: Figure, _ s: CGFloat) -> CGPoint {
        if let h = (s < 0 ? p.handA : p.handB) { return h }
        let top = -13.0 - p.bob
        let deg = (s < 0 ? p.armA : p.armB) * .pi / 180
        return CGPoint(x: s * 4.6 + s * sin(deg) * 5.1, y: top + 1.5 + cos(deg) * 5.1)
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
        } else if p.perch {
            for s in [CGFloat(-1), 1] {
                let knee = CGPoint(x: 5.0 + 0.6 * s, y: -4.9)
                let foot = CGPoint(x: 5.4 + 0.6 * s, y: -1.7)
                limb(CGPoint(x: s * 1.4, y: -5.0), knee, width: 2.6, fill: s < 0 ? scrubDark : scrub)
                limb(knee, foot, width: 2.4, fill: s < 0 ? scrubDark : scrub)
                solid(NSBezierPath(ovalIn: NSRect(x: foot.x - 1.5 + 0.6, y: foot.y - 0.3, width: 3.6, height: 2.1)), .white, line: 0.6)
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

        // arms: normally over the coat; drawn first when one reaches round behind her. A hand that goes to her head
        // is drawn after the head (its arm stays behind it, or the arm would cross her face)
        func arm(_ s: CGFloat, limb drawLimb: Bool = true, hand drawHand: Bool = true) {
            let shoulder = CGPoint(x: s * 4.6, y: top + 1.5)
            let hand = DoctorArt.hand(p, s)
            if drawLimb {
                if p.wear.scrubs {                              // short sleeves
                    limb(shoulder, hand, width: 2.2, fill: skin)
                    limb(shoulder, CGPoint(x: shoulder.x + (hand.x - shoulder.x) * 0.38, y: shoulder.y + (hand.y - shoulder.y) * 0.38), width: 2.7, fill: scrubTop)
                } else {
                    limb(shoulder, hand, width: 2.5, fill: coatTop)
                }
            }
            guard drawHand else { return }
            if s > 0 && (p.thumbB || p.fingerB) {               // drawn first: the fist covers its root
                let digit = NSBezierPath(roundedRect: NSRect(x: hand.x - (p.thumbB ? 0.75 : 0.55), y: hand.y - 3.3, width: p.thumbB ? 1.5 : 1.1, height: 2.6),
                                         xRadius: 0.55, yRadius: 0.55)
                solid(digit, skin, line: 0.5)
            }
            solid(dot(hand, 1.35), skin, line: 0.55)
            if s < 0 && p.watchA {                              // a big gold watch face on her wrist, just above the hand
                let d = hypot(shoulder.x - hand.x, shoulder.y - hand.y)
                let w = CGPoint(x: hand.x + (shoulder.x - hand.x) / d * 1.9, y: hand.y + (shoulder.y - hand.y) / d * 1.9)
                solid(dot(w, 1.35), NSColor(srgbRed: 1.0, green: 0.80, blue: 0.25, alpha: 1), line: 0.5)
                solid(dot(w, 0.75), .white, line: 0.35)
            }
        }
        if p.armABehind { arm(-1) }

        // coat
        if p.wear.scrubs {
            // at the hospital: a teal scrub top, V-neck and chest pocket, no coat
            let shirt = NSBezierPath(roundedRect: NSRect(x: -4.8, y: top, width: 9.6, height: hem - top - 0.7), xRadius: 2.0, yRadius: 2.0)
            solid(shirt, scrubTop, scrub)
            let vee = NSBezierPath()
            vee.move(to: CGPoint(x: -1.9, y: top + 0.1)); vee.line(to: CGPoint(x: 1.9, y: top + 0.1)); vee.line(to: CGPoint(x: 0, y: top + 3.0)); vee.close()
            solid(vee, skin, line: 0.55)
            scrubDark.setStroke()
            let pocket = NSBezierPath(roundedRect: NSRect(x: -3.9, y: top + 5.2, width: 2.3, height: 1.9), xRadius: 0.4, yRadius: 0.4)
            pocket.lineWidth = 0.5; pocket.stroke()
            if p.wear.letter { letterInPocket(hem: hem - 0.7, cloth: scrub, seam: scrubDark) }
        } else {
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
            if p.wear.letter { letterInPocket(hem: hem, cloth: coatBot, seam: ink.withAlphaComponent(0.35)) }
        }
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

        if !p.armABehind { arm(-1, hand: !p.handsOverHead) }
        arm(1, hand: !p.handsOverHead)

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
        if p.wear.headphones { drawHeadphones(cy: cy) }
        if p.wear.partyHat { drawPartyHat(cy: cy) }
        if p.handsOverHead { arm(-1, limb: false); arm(1, limb: false) }
        g.restoreGState()
    }

    // MARK: What she wears (v1.24)

    /// Black over-ear headphones (hers are Sony WH-CH720N): a band over the hair, a cup over each ear.
    private static func drawHeadphones(cy: CGFloat) {
        let band = NSBezierPath()
        band.move(to: CGPoint(x: -5.3, y: cy + 0.4))
        band.curve(to: CGPoint(x: 5.3, y: cy + 0.4), controlPoint1: CGPoint(x: -5.9, y: cy - 7.6), controlPoint2: CGPoint(x: 5.9, y: cy - 7.6))
        band.lineCapStyle = .round
        ink.setStroke(); band.lineWidth = 2.4; band.stroke()
        phones.setStroke(); band.lineWidth = 1.5; band.stroke()
        for s in [CGFloat(-1), 1] {
            let cup = NSBezierPath(roundedRect: NSRect(x: s * 5.2 - 1.5, y: cy - 1.2, width: 3.0, height: 4.8), xRadius: 1.4, yRadius: 1.4)
            solid(cup, NSColor(white: 0.30, alpha: 1), phones, line: 0.6)
            NSColor(white: 1, alpha: 0.35).setStroke()       // the satin sheen on the outer shell
            let sheen = NSBezierPath(); sheen.move(to: CGPoint(x: s * 5.9, y: cy - 0.2)); sheen.line(to: CGPoint(x: s * 5.9, y: cy + 1.6))
            sheen.lineWidth = 0.45; sheen.lineCapStyle = .round; sheen.stroke()
        }
    }

    /// A little striped cone, tipped to one side on her crown, with a pom-pom.
    private static func drawPartyHat(cy: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.translateBy(x: 1.9, y: cy - 3.7)
        g.rotate(by: 0.42)
        let cone = NSBezierPath()
        cone.move(to: CGPoint(x: -2.6, y: 0)); cone.line(to: CGPoint(x: 0, y: -5.4)); cone.line(to: CGPoint(x: 2.6, y: 0))
        cone.curve(to: CGPoint(x: -2.6, y: 0), controlPoint1: CGPoint(x: 1.1, y: 0.8), controlPoint2: CGPoint(x: -1.1, y: 0.8))
        NSColor(srgbRed: 1.0, green: 0.42, blue: 0.62, alpha: 1).setFill(); cone.fill()
        NSGraphicsContext.saveGraphicsState()
        cone.addClip()
        NSColor(srgbRed: 1.0, green: 0.88, blue: 0.30, alpha: 1).setFill()
        for y in [CGFloat(-3.7), -1.5] { NSBezierPath(rect: NSRect(x: -3, y: y, width: 6, height: 1.1)).fill() }
        NSGraphicsContext.restoreGraphicsState()
        ink.setStroke(); cone.lineWidth = 0.6; cone.lineJoinStyle = .round; cone.stroke()
        solid(dot(CGPoint(x: 0, y: -5.6), 1.0), .white, line: 0.5)
        g.restoreGState()
    }

    /// A pink envelope tucked into a hip pocket (clear of the stethoscope): the top sticks out, the pocket hides the rest.
    private static func letterInPocket(hem: CGFloat, cloth: NSColor, seam: NSColor) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.translateBy(x: -2.2, y: hem - 2.9); g.rotate(by: -0.25)
        drawEnvelope(at: .zero, width: 4.2)
        g.restoreGState()
        let pocket = NSBezierPath(roundedRect: NSRect(x: -4.3, y: hem - 2.1, width: 3.8, height: 1.8), xRadius: 0.5, yRadius: 0.5)
        cloth.setFill(); pocket.fill()
        seam.setStroke(); pocket.lineWidth = 0.5; pocket.stroke()
    }

    /// A pink envelope with its flap and a red heart seal, `w` wide, centred on `c`.
    private static func drawEnvelope(at c: CGPoint, width w: CGFloat) {
        let h = w * 0.68
        let body = NSBezierPath(roundedRect: NSRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h), xRadius: 0.4, yRadius: 0.4)
        solid(body, letterPink, line: 0.5)
        let flap = NSBezierPath()
        flap.move(to: CGPoint(x: c.x - w / 2 + 0.2, y: c.y - h / 2 + 0.2)); flap.line(to: CGPoint(x: c.x, y: c.y + h * 0.12)); flap.line(to: CGPoint(x: c.x + w / 2 - 0.2, y: c.y - h / 2 + 0.2))
        ink.withAlphaComponent(0.6).setStroke(); flap.lineWidth = 0.4; flap.lineJoinStyle = .round; flap.stroke()
        NSColor(srgbRed: 0.92, green: 0.16, blue: 0.32, alpha: 1).setFill()
        MascotArt.heartPath(center: CGPoint(x: c.x, y: c.y + h * 0.10), size: w * 0.34).fill()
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
        case .neutral, .sleepy, .surprised, .focused, .stern:
            let r: CGFloat = p.mood == .surprised ? 1.05 : 0.82
            var open = 1 - p.blink
            if p.mood == .sleepy { open *= 0.45 }
            if p.mood == .stern {
                // brows down toward the nose
                for s in [CGFloat(-1), 1] {
                    let b = NSBezierPath()
                    b.move(to: CGPoint(x: s * (ex + 1.3) + look, y: ey - 2.2)); b.line(to: CGPoint(x: s * (ex - 0.9) + look, y: ey - 1.2))
                    b.lineWidth = 0.75; b.lineCapStyle = .round; b.stroke()
                }
            }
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
        case .dismay:
            // squeezed shut: > <
            for s in [CGFloat(-1), 1] {
                let a = NSBezierPath()
                a.move(to: CGPoint(x: s * ex + s * 0.9, y: ey - 0.7)); a.line(to: CGPoint(x: s * ex - s * 0.5, y: ey)); a.line(to: CGPoint(x: s * ex + s * 0.9, y: ey + 0.7))
                a.lineWidth = 0.65; a.lineCapStyle = .round; a.lineJoinStyle = .round; faceInk.setStroke(); a.stroke()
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
        case .stern:
            let m = NSBezierPath()
            m.move(to: CGPoint(x: -0.9, y: my + 0.7)); m.curve(to: CGPoint(x: 0.9, y: my + 0.7), controlPoint1: CGPoint(x: -0.4, y: my - 0.1), controlPoint2: CGPoint(x: 0.4, y: my - 0.1))
            m.lineWidth = 0.65; m.lineCapStyle = .round; m.stroke()
        case .dismay:
            let m = NSBezierPath()
            m.move(to: CGPoint(x: -1.0, y: my + 0.5))
            m.curve(to: CGPoint(x: 1.0, y: my + 0.5), controlPoint1: CGPoint(x: -0.4, y: my - 0.3), controlPoint2: CGPoint(x: 0.4, y: my + 1.3))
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

    /// The patient in the bed: pillow, head and hair, eyes (shut, or happy arcs when `awake`), the blanket breathing.
    /// `jolt` lifts the head and blanket (the shock). Returns the head's x.
    @discardableResult
    private static func drawPatient(floor F: CGFloat, bedL: CGFloat, bedR: CGFloat, t: Double, awake: Bool, jolt: CGFloat = 0) -> CGFloat {
        let px = bedR - 6.6, py = F - 10.2 - jolt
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
            if awake {
                e.move(to: CGPoint(x: px + s * 1.3 - 0.6, y: py + 0.6)); e.curve(to: CGPoint(x: px + s * 1.3 + 0.6, y: py + 0.6), controlPoint1: CGPoint(x: px + s * 1.3 - 0.2, y: py - 0.2), controlPoint2: CGPoint(x: px + s * 1.3 + 0.2, y: py - 0.2))
            } else {
                e.move(to: CGPoint(x: px + s * 1.3 - 0.6, y: py + 0.4)); e.curve(to: CGPoint(x: px + s * 1.3 + 0.6, y: py + 0.4), controlPoint1: CGPoint(x: px + s * 1.3 - 0.2, y: py + 1.1), controlPoint2: CGPoint(x: px + s * 1.3 + 0.2, y: py + 1.1))
            }
            e.lineWidth = 0.55; e.lineCapStyle = .round; e.stroke()
        }
        let blanket = NSBezierPath(roundedRect: NSRect(x: bedL + 1.0, y: F - 10.0 - CGFloat(0.25 * sin(t * 2.0)) - jolt, width: px - 4.6 - bedL, height: 4.9), xRadius: 2.0, yRadius: 2.0)
        solid(blanket, NSColor(srgbRed: 0.35, green: 0.85, blue: 0.80, alpha: 1), NSColor(srgbRed: 0.18, green: 0.66, blue: 0.68, alpha: 1), line: 0.6)
        return px
    }

    /// A white eighth note, `c` at its head.
    private static func musicNote(_ c: CGPoint, alpha: CGFloat) {
        let white = NSColor.white.withAlphaComponent(alpha)
        white.setFill(); white.setStroke()
        NSBezierPath(ovalIn: NSRect(x: c.x - 1.1, y: c.y - 0.75, width: 2.0, height: 1.5)).fill()
        let stem = NSBezierPath(); stem.move(to: CGPoint(x: c.x + 0.75, y: c.y - 0.1)); stem.line(to: CGPoint(x: c.x + 0.75, y: c.y - 3.6))
        stem.curve(to: CGPoint(x: c.x + 2.2, y: c.y - 1.6), controlPoint1: CGPoint(x: c.x + 1.0, y: c.y - 2.6), controlPoint2: CGPoint(x: c.x + 2.4, y: c.y - 2.6))
        stem.lineWidth = 0.6; stem.lineCapStyle = .round; stem.stroke()
    }

    /// Music: she nods on the beat (twice a second) and the ponytail swings with it. `depth` 1 standing, less sitting.
    private static func bop(_ p: inout Figure, t: Double, depth: CGFloat) {
        let beat = CGFloat(abs(sin(2 * .pi * t)))
        p.tilt += 0.9 * depth * beat * beat
        p.bob += 0.3 * depth * beat
        p.hairSwing = 0.6 * depth * CGFloat(sin(2 * .pi * t))
    }

    /// A note floats up beside her head now and then: one every 2.5 s, for 1.2 s.
    private static func notes(_ p: Figure, t: Double) {
        let u = t.truncatingRemainder(dividingBy: 2.5)
        guard u < 1.2 else { return }
        let k = CGFloat(u / 1.2)
        let head = place(p, CGPoint(x: 0, y: -17.5 - p.bob))
        musicNote(CGPoint(x: head.x + p.facing * (7.0 + 1.5 * k), y: head.y - 0.5 - 3.5 * k), alpha: min(1, (1 - k) * 2.5))
    }

    /// The red light on the wall: brightest at `glow` 1.
    private static func beacon(at c: CGPoint, glow: CGFloat) {
        NSColor(srgbRed: 1, green: 0.25, blue: 0.25, alpha: 0.35 * glow).setFill()
        dot(c, 3.6 + 1.2 * glow).fill()
        let dome = NSBezierPath()
        dome.move(to: CGPoint(x: c.x - 2.3, y: c.y + 1.4))
        dome.curve(to: CGPoint(x: c.x + 2.3, y: c.y + 1.4), controlPoint1: CGPoint(x: c.x - 2.3, y: c.y - 2.0), controlPoint2: CGPoint(x: c.x + 2.3, y: c.y - 2.0))
        dome.close()
        solid(dome, NSColor(srgbRed: 1, green: 0.55 + 0.4 * glow, blue: 0.5 + 0.4 * glow, alpha: 1), alarm, line: 0.5)
        solid(NSBezierPath(roundedRect: NSRect(x: c.x - 3.0, y: c.y + 1.2, width: 6.0, height: 1.2), xRadius: 0.4, yRadius: 0.4), NSColor(white: 0.75, alpha: 1), line: 0.45)
    }

    /// The crash cart: a red trolley with drawers, wheels and a monitor whose trace is `rhythm` (0 fibrillating, 1 a calm beat).
    private static func crashCart(x x0: CGFloat, floor F: CGFloat, t: Double, rhythm: CGFloat) {
        let w: CGFloat = 8.5
        NSColor(white: 0.18, alpha: 1).setFill()
        for wx in [x0 + 1.4, x0 + w - 1.4] { dot(CGPoint(x: wx, y: F - 0.9), 0.95).fill() }
        solid(NSBezierPath(roundedRect: NSRect(x: x0, y: F - 9.0, width: w, height: 7.6), xRadius: 0.8, yRadius: 0.8),
              NSColor(srgbRed: 0.95, green: 0.25, blue: 0.28, alpha: 1), NSColor(srgbRed: 0.75, green: 0.12, blue: 0.18, alpha: 1), line: 0.55)
        NSColor.white.withAlphaComponent(0.55).setStroke()
        for dy in [CGFloat(-6.4), -4.0] {
            let d = NSBezierPath(); d.move(to: CGPoint(x: x0 + 1.0, y: F + dy)); d.line(to: CGPoint(x: x0 + w - 1.0, y: F + dy)); d.lineWidth = 0.4; d.stroke()
        }
        let screen = NSRect(x: x0 + 0.3, y: F - 14.6, width: w - 0.6, height: 5.2)
        solid(NSBezierPath(roundedRect: screen, xRadius: 0.8, yRadius: 0.8), NSColor(srgbRed: 0.08, green: 0.10, blue: 0.16, alpha: 1), line: 0.55)
        let trace = NSBezierPath()
        let mid = screen.midY
        for i in 0...16 {
            let x = screen.minX + 0.7 + CGFloat(i) / 16 * (screen.width - 1.4)
            let ph = Double(i) * 0.9 - t * 9
            let fib = CGFloat(sin(ph) * 0.9 + sin(ph * 2.3) * 0.5)
            let k = (Double(i) / 16 + t * 0.8).truncatingRemainder(dividingBy: 0.5)
            let beat = CGFloat(k < 0.06 ? -2.0 : (k < 0.1 ? 1.0 : 0))
            let y = mid + (1 - rhythm) * fib + rhythm * beat
            if i == 0 { trace.move(to: CGPoint(x: x, y: y)) } else { trace.line(to: CGPoint(x: x, y: y)) }
        }
        (rhythm > 0.5 ? NSColor(srgbRed: 0.35, green: 1.0, blue: 0.5, alpha: 1) : NSColor(srgbRed: 1, green: 0.35, blue: 0.35, alpha: 1)).setStroke()
        trace.lineWidth = 0.55; trace.lineJoinStyle = .round; trace.stroke()
    }

    /// A defibrillator paddle in a hand: a pale plate on a dark grip.
    private static func paddle(at c: CGPoint) {
        solid(NSBezierPath(roundedRect: NSRect(x: c.x - 0.8, y: c.y - 2.4, width: 1.6, height: 2.2), xRadius: 0.5, yRadius: 0.5), NSColor(white: 0.25, alpha: 1), line: 0.45)
        solid(NSBezierPath(roundedRect: NSRect(x: c.x - 1.6, y: c.y - 0.6, width: 3.2, height: 1.8), xRadius: 0.6, yRadius: 0.6), NSColor(white: 0.92, alpha: 1), NSColor(white: 0.7, alpha: 1), line: 0.5)
    }

    /// A zig-zag of lightning from `a` to `b`.
    private static func bolt(from a: CGPoint, to b: CGPoint, alpha: CGFloat) {
        let p = NSBezierPath(); p.move(to: a)
        for i in 1...4 {
            let k = CGFloat(i) / 4
            let side: CGFloat = i == 4 ? 0 : (i % 2 == 0 ? -1.4 : 1.4)
            p.line(to: CGPoint(x: a.x + (b.x - a.x) * k + side, y: a.y + (b.y - a.y) * k))
        }
        p.lineJoinStyle = .miter; p.lineCapStyle = .round
        NSColor.white.withAlphaComponent(alpha).setStroke(); p.lineWidth = 1.6; p.stroke()
        NSColor(srgbRed: 1, green: 0.9, blue: 0.2, alpha: alpha).setStroke(); p.lineWidth = 0.8; p.stroke()
    }

    /// Bold white words for the scene ("Clear!", "!").
    private static func shout(_ s: String, at p: CGPoint, size: CGFloat, color: NSColor = .white, alpha: CGFloat = 1) {
        let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: .heavy), .foregroundColor: color.withAlphaComponent(alpha),
                                                .strokeColor: ink.withAlphaComponent(alpha), .strokeWidth: -3.0]
        let str = s as NSString
        let sz = str.size(withAttributes: a)
        str.draw(at: NSPoint(x: p.x - sz.width / 2, y: p.y - sz.height / 2), withAttributes: a)
    }

    /// A red-and-white striped popcorn bucket, `c` the middle of its rim, popcorn heaped on top.
    private static func popcornBucket(rim c: CGPoint) {
        let w: CGFloat = 4.6, h: CGFloat = 4.6
        let bucket = NSBezierPath()
        bucket.move(to: CGPoint(x: c.x - w / 2, y: c.y)); bucket.line(to: CGPoint(x: c.x + w / 2, y: c.y))
        bucket.line(to: CGPoint(x: c.x + w / 2 - 0.8, y: c.y + h)); bucket.line(to: CGPoint(x: c.x - w / 2 + 0.8, y: c.y + h)); bucket.close()
        let kernel = NSColor(srgbRed: 1, green: 0.96, blue: 0.80, alpha: 1)
        for (dx, dy, r) in [(-1.4, -0.3, 1.05), (0.1, -0.9, 1.15), (1.5, -0.3, 1.0), (-0.6, -1.5, 0.85), (0.9, -1.6, 0.8)] as [(CGFloat, CGFloat, CGFloat)] {
            solid(dot(CGPoint(x: c.x + dx, y: c.y + dy), r), kernel, line: 0.4)
        }
        NSColor.white.setFill(); bucket.fill()
        NSGraphicsContext.saveGraphicsState()
        bucket.addClip()
        NSColor(srgbRed: 0.93, green: 0.13, blue: 0.20, alpha: 1).setFill()
        for i in 0..<3 { NSBezierPath(rect: NSRect(x: c.x - w / 2 + 0.25 + CGFloat(i) * 1.62, y: c.y, width: 0.85, height: h)).fill() }
        NSGraphicsContext.restoreGraphicsState()
        ink.setStroke(); bucket.lineWidth = 0.55; bucket.lineJoinStyle = .round; bucket.stroke()
    }

    /// Her bag for class: a tan satchel with a flap, hanging from the hand at `h`.
    private static func satchel(hanging h: CGPoint) {
        ink.setStroke()
        let strap = NSBezierPath(); strap.move(to: CGPoint(x: h.x - 1.2, y: h.y + 2.2)); strap.line(to: h); strap.line(to: CGPoint(x: h.x + 1.2, y: h.y + 2.2))
        strap.lineWidth = 0.5; strap.stroke()
        solid(NSBezierPath(roundedRect: NSRect(x: h.x - 2.3, y: h.y + 1.9, width: 4.6, height: 3.6), xRadius: 0.8, yRadius: 0.8),
              NSColor(srgbRed: 0.80, green: 0.52, blue: 0.30, alpha: 1), NSColor(srgbRed: 0.62, green: 0.38, blue: 0.22, alpha: 1), line: 0.5)
        solid(NSBezierPath(roundedRect: NSRect(x: h.x - 2.3, y: h.y + 1.9, width: 4.6, height: 1.6), xRadius: 0.6, yRadius: 0.6),
              NSColor(srgbRed: 0.90, green: 0.64, blue: 0.40, alpha: 1), line: 0.45)
    }

    /// The desk scene's furniture: a stool for her at `x`, a little table to her right with a tiny laptop. The screen
    /// fills with a line of text as keys are pressed (`keys`), with a blinking caret. Returns the screen's frame.
    @discardableResult
    private static func desk(x X: CGFloat, floor F: CGFloat, keys: Int, t: Double) -> NSRect {
        let darkWood = NSColor(srgbRed: 0.40, green: 0.24, blue: 0.16, alpha: 1)
        // stool
        darkWood.setFill()
        NSBezierPath(roundedRect: NSRect(x: X - 0.7, y: F - 4.0, width: 1.4, height: 4.0), xRadius: 0.4, yRadius: 0.4).fill()
        solid(NSBezierPath(roundedRect: NSRect(x: X - 3.2, y: F - 5.2, width: 5.6, height: 1.3), xRadius: 0.6, yRadius: 0.6), wood, line: 0.5)
        // table
        for lx in [X + 9.0, X + 20.0] { darkWood.setFill(); NSBezierPath(roundedRect: NSRect(x: lx, y: F - 9.0, width: 1.3, height: 9.0), xRadius: 0.4, yRadius: 0.4).fill() }
        solid(NSBezierPath(roundedRect: NSRect(x: X + 4.6, y: F - 10.0, width: 18.0, height: 1.4), xRadius: 0.5, yRadius: 0.5), wood, line: 0.5)
        // laptop: the screen stands at the far end, tipped toward her, so we see it; the keyboard lies in front
        let screen = NSRect(x: X + 11.0, y: F - 18.4, width: 8.6, height: 6.6)
        let bezel = NSBezierPath(roundedRect: screen, xRadius: 0.8, yRadius: 0.8)
        solid(bezel, NSColor(srgbRed: 0.30, green: 0.30, blue: 0.38, alpha: 1), line: 0.5)
        let glass = screen.insetBy(dx: 0.8, dy: 0.8)
        solid(NSBezierPath(roundedRect: glass, xRadius: 0.4, yRadius: 0.4), NSColor(srgbRed: 0.88, green: 0.96, blue: 1.0, alpha: 1), NSColor(srgbRed: 0.70, green: 0.86, blue: 1.0, alpha: 1), line: 0.3)
        // the text: three lines of up to 8 "letters"; every key adds one, a full screen scrolls up a line
        let perLine = 8, line = keys / perLine, inLine = keys % perLine
        let cw = (glass.width - 1.2) / CGFloat(perLine)
        NSColor(srgbRed: 0.20, green: 0.25, blue: 0.55, alpha: 0.9).setFill()
        var caret = CGPoint(x: glass.minX + 0.6, y: glass.minY + 1.1)
        for row in 0..<3 {
            let li = line - 2 + row
            guard li >= 0 else { continue }
            let n = li < line ? perLine : inLine
            let y = glass.minY + 0.7 + CGFloat(row) * 1.55
            let gap = [3, 5, 2, 4][li % 4]                 // a space somewhere in each line, so it reads as words
            for c in 0..<n where c != gap { NSRect(x: glass.minX + 0.6 + CGFloat(c) * cw, y: y, width: cw * 0.85, height: 0.75).fill() }
            if li == line { caret = CGPoint(x: glass.minX + 0.6 + CGFloat(n) * cw, y: y - 0.2) }
        }
        if t.truncatingRemainder(dividingBy: 1.0) < 0.6 { NSRect(x: caret.x, y: caret.y, width: 0.4, height: 1.15).fill() }
        // the keyboard: a slab on the table, hinged to the screen
        solid(NSBezierPath(roundedRect: NSRect(x: X + 5.6, y: F - 11.0, width: 13.4, height: 1.1), xRadius: 0.4, yRadius: 0.4),
              NSColor(srgbRed: 0.86, green: 0.88, blue: 0.94, alpha: 1), NSColor(srgbRed: 0.66, green: 0.68, blue: 0.78, alpha: 1), line: 0.45)
        return screen
    }

    /// A white paper plane, nose at `c`, pointing along `angle`.
    private static func paperPlane(at c: CGPoint, angle: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState(); g.translateBy(x: c.x, y: c.y); g.rotate(by: angle)
        let wing = NSBezierPath()
        wing.move(to: .zero); wing.line(to: CGPoint(x: -5.2, y: -2.0)); wing.line(to: CGPoint(x: -3.9, y: 0.1)); wing.close()
        solid(wing, .white, line: 0.45)
        let fold = NSBezierPath()
        fold.move(to: .zero); fold.line(to: CGPoint(x: -3.9, y: 0.1)); fold.line(to: CGPoint(x: -4.6, y: 1.7)); fold.close()
        solid(fold, NSColor(srgbRed: 0.80, green: 0.86, blue: 0.98, alpha: 1), line: 0.45)
        g.restoreGState()
    }

    /// The green "saved" check in a disc.
    private static func checkBadge(at c: CGPoint, r: CGFloat) {
        guard r > 0.1 else { return }
        solid(dot(c, r), NSColor(srgbRed: 0.30, green: 0.85, blue: 0.40, alpha: 1), NSColor(srgbRed: 0.15, green: 0.66, blue: 0.30, alpha: 1), line: 0.55)
        let tick = NSBezierPath()
        tick.move(to: CGPoint(x: c.x - 0.5 * r, y: c.y + 0.02 * r)); tick.line(to: CGPoint(x: c.x - 0.12 * r, y: c.y + 0.4 * r)); tick.line(to: CGPoint(x: c.x + 0.52 * r, y: c.y - 0.38 * r))
        NSColor.white.setStroke(); tick.lineWidth = 0.32 * r; tick.lineCapStyle = .round; tick.lineJoinStyle = .round; tick.stroke()
    }

    /// A round white clock face, its minute hand going round.
    private static func clock(at c: CGPoint, r: CGFloat, t: Double) {
        guard r > 0.2 else { return }
        solid(dot(c, r), .white, NSColor(white: 0.85, alpha: 1), line: 0.55)
        ink.setStroke()
        let a = CGFloat(t * 4)
        let hands = NSBezierPath()
        hands.move(to: CGPoint(x: c.x, y: c.y - r * 0.55)); hands.line(to: c); hands.line(to: CGPoint(x: c.x + sin(a) * r * 0.75, y: c.y - cos(a) * r * 0.75))
        hands.lineWidth = 0.5; hands.lineCapStyle = .round; hands.lineJoinStyle = .round; hands.stroke()
        for s in [CGFloat(-1), 1] {                              // the two bells on top
            solid(dot(CGPoint(x: c.x + s * r * 0.75, y: c.y - r * 0.85), r * 0.33), NSColor(srgbRed: 1, green: 0.4, blue: 0.4, alpha: 1), line: 0.4)
        }
    }

    /// A grey scribble of frustration.
    private static func scribble(at c: CGPoint, t: Double) {
        let p = NSBezierPath()
        for i in 0...14 {
            let a = Double(i) * 1.9 + t * 7
            let pt = CGPoint(x: c.x + CGFloat(cos(a)) * (1.6 + CGFloat(i % 3) * 0.4) + CGFloat(i) * 0.12 - 0.8, y: c.y + CGFloat(sin(a)) * 1.2)
            if i == 0 { p.move(to: pt) } else { p.line(to: pt) }
        }
        NSColor(white: 0.18, alpha: 0.85).setStroke(); p.lineWidth = 0.5; p.lineJoinStyle = .round; p.stroke()
    }

    /// The mirror ball: a silver disc with facets and a glint that goes round.
    private static func discoBall(at c: CGPoint, r: CGFloat, t: Double) {
        NSColor(white: 0.85, alpha: 0.9).setStroke()
        let string = NSBezierPath(); string.move(to: CGPoint(x: c.x, y: -1)); string.line(to: CGPoint(x: c.x, y: c.y - r)); string.lineWidth = 0.4; string.stroke()
        let ball = dot(c, r)
        solid(ball, NSColor(white: 0.97, alpha: 1), NSColor(white: 0.62, alpha: 1), line: 0.5)
        NSGraphicsContext.saveGraphicsState(); ball.addClip()
        NSColor(white: 0.35, alpha: 0.6).setStroke()
        let spin = CGFloat((t * 1.2).truncatingRemainder(dividingBy: 1.0))
        for i in -3...3 {
            let v = NSBezierPath(); let x = c.x + (CGFloat(i) + spin) * r * 0.5
            v.move(to: CGPoint(x: x, y: c.y - r)); v.line(to: CGPoint(x: x, y: c.y + r)); v.lineWidth = 0.3; v.stroke()
            let h = NSBezierPath(); let y = c.y + CGFloat(i) * r * 0.5
            h.move(to: CGPoint(x: c.x - r, y: y)); h.line(to: CGPoint(x: c.x + r, y: y)); h.lineWidth = 0.3; h.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        sparkle(CGPoint(x: c.x - r * 0.4 + CGFloat(sin(t * 5)) * r * 0.3, y: c.y - r * 0.35), 1.3, alpha: 0.95)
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
        // what she has on goes on in every scene
        let wear = Wear(headphones: f.headphones, scrubs: f.scrubs, partyHat: f.partyHat, letter: f.letter)
        func figure(_ p: Figure) { var p = p; p.wear = wear; drawFigure(p) }
        switch f.activity {

        case .stand:
            var p = Figure(x: f.x, feet: F, facing: f.facing, bob: CGFloat(0.22 * sin(2 * .pi * t / 2.6)),
                           mood: .neutral, blink: f.blink, look: CGFloat(0.8 * sin(t * 0.7)), hairSwing: CGFloat(0.25 * sin(t * 1.3)))
            if f.bop { bop(&p, t: t, depth: 1); p.mood = .happy; p.look = 0 }
            figure(p)
            if f.bop { notes(p, t: t) }

        case .walk:
            let s = CGFloat(sin(2 * .pi * t * 2.0))
            var p = Figure(x: f.x, feet: F, facing: f.facing, bob: 0.5 * abs(s), stride: s,
                           armA: 16 + 13 * s, armB: 16 - 13 * s, mood: .neutral, blink: f.blink, look: 0.8, lean: 3.5 + 2.2 * s,
                           hairSwing: CGFloat(sin(2 * .pi * t * 2.0 - 1.1)))
            if f.bop { bop(&p, t: t, depth: 0.7) }
            figure(p)
            if f.bop { notes(p, t: t) }

        case .wave:
            let wv = CGFloat(sin(2 * .pi * t * 2.6))
            figure(Figure(x: f.x, feet: F, facing: f.facing, bob: CGFloat(0.5 * abs(sin(2 * .pi * t * 1.3))),
                          armA: 16, armB: 142 + 22 * wv, mood: .happy, blink: 0, look: 0, hairSwing: 0.35 * wv))
            let pulse = CGFloat(0.5 + 0.5 * sin(2 * .pi * t * 2.6 + 1.2))
            sparkle(CGPoint(x: f.x + 11 * f.facing, y: F - 20.5), 1.5 + 1.1 * pulse, alpha: 0.4 + 0.6 * pulse)

        case .study:
            // sitting, glasses on, a book in both hands; a page turns every few seconds; now and then an idea
            let cycle = t.truncatingRemainder(dividingBy: 6.0)
            let flip: CGFloat = cycle > 4.8 && cycle < 5.3 ? CGFloat(cos(.pi * (cycle - 4.8) / 0.5)) : 1
            var p = Figure(x: f.x, feet: F, facing: f.facing, bob: CGFloat(0.15 * sin(t * 1.6)),
                           handA: CGPoint(x: -5.6, y: -7.0), handB: CGPoint(x: 5.6, y: -7.0),
                           mood: .focused, blink: f.blink, look: 0, sitting: true, glasses: true, tilt: 0.9)
            if f.bop { bop(&p, t: t, depth: 0.4) }             // reading: just a nod
            figure(p)
            drawBook(spineAt: CGPoint(x: f.x, y: F - 4.0), flip: flip)
            if f.bop { notes(p, t: t) }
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
            let px = drawPatient(floor: F, bedL: bedL, bedR: bedR, t: t, awake: better)
            if better {                                        // the patient waves back
                let wv = CGFloat(sin(2 * .pi * t * 3))
                limb(CGPoint(x: px - 3.0, y: F - 6.6), CGPoint(x: px - 4.6 + 1.5 * wv, y: F - 13.0), width: 1.8, fill: NSColor(srgbRed: 0.35, green: 0.85, blue: 0.80, alpha: 1))
                solid(dot(CGPoint(x: px - 4.6 + 1.5 * wv, y: F - 13.4), 1.2), skin, line: 0.5)
            }
            // the doctor, bent over with the chest-piece on the blanket
            let dx: CGFloat = 34.5
            figure(Figure(x: dx, feet: F, facing: 1, bob: 0.2, armA: 12,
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
            var p = Figure(x: 9.2, feet: F, facing: 1, bob: CGFloat(0.12 * sin(t * 1.4)),
                           armA: 10, handB: f.coffee ? hand : nil, mood: sip > 0.5 ? .happy : (f.coffee ? .neutral : .sleepy),
                           blink: f.blink, look: CGFloat(0.6 * sin(t * 0.5)), sitting: true)
            if f.bop { bop(&p, t: t, depth: 0.7) }
            figure(p)
            if f.coffee {
                cup(at: CGPoint(x: 9.2 + (hand.x + 1.2) * 0.92, y: F + (hand.y - 0.6 + 2.7) * 0.92), t: t, tilt: sip * -0.5)
            } else {
                zzz(CGPoint(x: 15.5, y: F - 17.0), t: t)
            }
            if f.bop { notes(p, t: t) }

        case .cheer:
            let jump = CGFloat(abs(sin(.pi * min(t, 1.4) / 0.7))) * (t < 1.4 ? 2.0 : 0)
            figure(Figure(x: f.x, feet: F - jump, facing: 1, bob: 0.4, armA: 158, armB: 158, mood: .happy, blink: 0, hairSwing: CGFloat(sin(t * 14) * 0.6)))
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
            figure(fig)
            g.restoreGState()
            let rise = CGFloat(0.35 * sin(2 * .pi * t / 3.2))
            let blanket = NSBezierPath(roundedRect: NSRect(x: 36.8, y: F - 9.6 - rise, width: px - 3.2 - 36.8, height: 4.5), xRadius: 2.0, yRadius: 2.0)
            solid(blanket, NSColor(srgbRed: 0.55, green: 0.50, blue: 0.95, alpha: 1), NSColor(srgbRed: 0.38, green: 0.34, blue: 0.80, alpha: 1), line: 0.6)
            zzz(CGPoint(x: px - 14, y: F - 17.0), t: t)

        case .codeBlue, .revive:
            // the battery is nearly flat: the room light pulses red (softly, once a second) and she stands ready by the
            // bed with the paddles, the crash cart's monitor fibrillating. Power back: "Clear!", a flash, the trace comes
            // back, and a thumbs-up
            let bedL: CGFloat = 39, bedR = W - 3.2, dx: CGFloat = 34.5, cartX: CGFloat = 16.5
            let revive = f.activity == .revive
            let pulse = CGFloat(0.5 - 0.5 * cos(2 * .pi * t))
            let red = revive ? max(0, 1 - CGFloat(t) / 0.55) * 0.5 : 0.35 + 0.65 * pulse
            if red > 0 { alarm.withAlphaComponent(0.32 * red).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill() }
            beacon(at: CGPoint(x: cartX + 4.2, y: 1.2), glow: revive ? 0 : pulse)
            crashCart(x: cartX, floor: F, t: t, rhythm: revive && t > 0.9 ? 1 : 0)
            drawBedFrame(floor: F, x0: bedL, x1: bedR)
            let shocking = revive && t > 0.55 && t < 0.9
            let ok = revive && t > 1.3
            let px = drawPatient(floor: F, bedL: bedL, bedR: bedR, t: t, awake: ok, jolt: revive && t > 0.55 && t < 0.75 ? 1.3 : 0)
            var p = Figure(x: dx, feet: F, facing: 1, bob: 0.2, mood: ok ? .happy : .stern, blink: ok ? 0 : f.blink, look: ok ? 0 : 0.9)
            let paddles = !revive || t < 0.9
            if !revive {
                let sway = CGFloat(sin(2 * .pi * t * 0.5)) * 0.3
                p.handA = CGPoint(x: -7.4, y: -13.6 + sway); p.handB = CGPoint(x: 7.8, y: -13.6 - sway)
            } else if paddles {
                p.handA = CGPoint(x: 7.6, y: -9.6); p.handB = CGPoint(x: 11.4, y: -9.2); p.tilt = 0.7      // on the chest
            } else {
                p.handB = CGPoint(x: 6.6, y: -18.6); p.thumbB = true
            }
            figure(p)
            if paddles {
                let a = place(p, hand(p, -1)), b = place(p, hand(p, 1))
                NSColor(white: 0.15, alpha: 0.9).setStroke()
                for h in [a, b] {
                    let cable = NSBezierPath(); cable.move(to: CGPoint(x: cartX + 7.5, y: F - 8.0))
                    cable.curve(to: CGPoint(x: h.x, y: h.y + 1.2), controlPoint1: CGPoint(x: cartX + 11, y: F - 1.5), controlPoint2: CGPoint(x: h.x - 2, y: h.y + 5))
                    cable.lineWidth = 0.45; cable.stroke()
                }
                paddle(at: a); paddle(at: b)
                if shocking {
                    let flash = CGFloat(1 - (t - 0.55) / 0.35)
                    NSColor.white.withAlphaComponent(0.8 * flash).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
                    bolt(from: CGPoint(x: a.x + 1, y: a.y - 6), to: a, alpha: flash)
                    bolt(from: CGPoint(x: b.x + 1, y: b.y - 6), to: b, alpha: flash)
                }
            }
            if revive && t < 0.9 { shout("Clear!", at: CGPoint(x: bedL + 0.5, y: 4.4), size: 6, alpha: min(1, CGFloat(t) / 0.12)) }
            if ok {
                let k = CGFloat(min(1, (t - 1.3) / 0.3))
                let u = (t - 1.3).truncatingRemainder(dividingBy: 0.86) / 0.86
                let hs = (5.2 + 2.4 * CGFloat(exp(-pow((u - 0.1) / 0.07, 2)))) * k
                solid(MascotArt.heartPath(center: CGPoint(x: px - 7.5, y: F - 17.5), size: hs),
                      NSColor(srgbRed: 1, green: 0.45, blue: 0.55, alpha: 1), NSColor(srgbRed: 0.90, green: 0.21, blue: 0.35, alpha: 1), line: 0.5)
                sparkle(CGPoint(x: dx + 11, y: F - 21.5), 1.4 + 0.6 * CGFloat(sin(t * 6)))
            }

        case .hairFix:
            // the camera came on: a quick look, then she smooths her hair and tugs the ponytail, then smiles at us
            var p = Figure(x: f.x, feet: F, facing: f.facing, mood: .surprised, blink: 0, look: 0)
            if t >= 0.4 && t < 2.2 {
                let u = (t - 0.4) / 1.8
                let stroke = CGFloat((u * 2).truncatingRemainder(dividingBy: 1))
                let th = (25 + 130 * (stroke * stroke * (3 - 2 * stroke))) * .pi / 180     // over the crown, right to left
                p.handB = CGPoint(x: 5.6 * cos(th), y: -17.5 - 5.8 * sin(th))
                p.handA = CGPoint(x: -6.6, y: -14.6 + 0.8 * CGFloat(sin(2 * .pi * u * 2)))  // a tug on the ponytail
                p.hairSwing = 0.6 * CGFloat(sin(2 * .pi * u * 2))
                p.handsOverHead = true
                p.mood = .neutral
            } else if t >= 2.2 {
                p.mood = .happy
                p.hairSwing = 0.3 * CGFloat(sin(t * 6)) * CGFloat(max(0, 1 - (t - 2.2) / 0.6))     // settling
            }
            figure(p)
            if t >= 2.2 {
                let pulse = CGFloat(0.5 + 0.5 * sin(t * 9))
                let head = place(p, CGPoint(x: 0, y: -17.5))
                sparkle(CGPoint(x: head.x + 6.2 * f.facing, y: head.y - 4.6), 1.3 + 0.9 * pulse, alpha: 0.6 + 0.4 * pulse)
            }

        case .watchTap:
            // a distraction in a focus session: she looks right at us, frowns, taps her watch, wags a finger
            var p = Figure(x: f.x, feet: F, facing: f.facing, mood: .stern, blink: f.blink, look: 0)
            if t < 1.9 {
                let tap = CGFloat(abs(sin(2 * .pi * t * 2.2)))
                p.handA = CGPoint(x: -0.2, y: -10.6); p.watchA = true
                p.handB = CGPoint(x: 0.4, y: -12.4 - 1.7 * tap)
            } else {
                p.armA = 24
                p.handB = CGPoint(x: 6.8 + 1.2 * CGFloat(sin(2 * .pi * t * 3)), y: -18.6); p.fingerB = true
            }
            figure(p)
            // the point, spelled out: a clock pops up over her head, its hand going round
            let head = place(p, CGPoint(x: 0, y: -17.5))
            clock(at: CGPoint(x: head.x - 7.2 * f.facing, y: head.y - 1.6), r: 2.6 * CGFloat(min(1, t / 0.2)), t: t)

        case .popcorn:
            // a video in the browser: sitting up in bed with a bucket of popcorn, a handful now and then
            // the bed by the LEFT wall (mirrored), so her head stays clear of the window
            g.saveGState(); defer { g.restoreGState() }
            g.translateBy(x: W, y: 0); g.scaleBy(x: -1, y: 1)
            let bedL: CGFloat = 36, bedR = W - 3.2
            drawBedFrame(floor: F, x0: bedL, x1: bedR)
            let sx = bedR - 8.4
            let cycle = t.truncatingRemainder(dividingBy: 2.6)
            let bite = cycle < 1.0 ? CGFloat(sin(.pi * cycle / 1.0)) : 0
            var p = Figure(x: sx, feet: F - 4.8, facing: -1, bob: CGFloat(0.1 * sin(t * 1.5)), mood: bite > 0.7 ? .happy : .neutral,
                           blink: f.blink, look: 0, sitting: true)
            p.handA = CGPoint(x: -0.4, y: -7.4)                                   // holding the bucket
            p.handB = CGPoint(x: 3.0 - 2.2 * bite, y: -9.8 - 4.2 * bite)         // a handful up to her mouth
            figure(p)
            let blanket = NSBezierPath(roundedRect: NSRect(x: bedL + 0.8, y: F - 9.8, width: sx - 3.4 - bedL, height: 4.6), xRadius: 2.0, yRadius: 2.0)
            solid(blanket, NSColor(srgbRed: 0.55, green: 0.50, blue: 0.95, alpha: 1), NSColor(srgbRed: 0.38, green: 0.34, blue: 0.80, alpha: 1), line: 0.6)
            popcornBucket(rim: place(p, CGPoint(x: 1.4, y: -9.0)))
            if bite > 0.2 && cycle > 0.5 {                                       // a kernel that got away
                let k = CGFloat((cycle - 0.5) / 0.5)
                let m = place(p, CGPoint(x: 1.0, y: -14.0))
                solid(dot(CGPoint(x: m.x - 3.0 * k, y: m.y - 2.5 * sin(.pi * k)), 0.7), NSColor(srgbRed: 1, green: 0.96, blue: 0.80, alpha: 1), line: 0.35)
            }

        case .grabBag:
            // class in 15 minutes: "!", and the bag comes up off the floor
            let lift = CGFloat(min(1, max(0, (t - 0.25) / 0.45)))
            var p = Figure(x: f.x, feet: F, facing: f.facing, mood: .surprised, blink: 0, look: 0.6)
            p.handB = CGPoint(x: 6.0, y: -5.8 - 4.0 * lift)
            figure(p)
            satchel(hanging: place(p, hand(p, 1)))
            if t < 0.85 {
                let head = place(p, CGPoint(x: 0, y: -17.5))
                // on the room side of her head (she runs the other way), clear of her ponytail, the REC and the window
                shout("!", at: CGPoint(x: head.x - 8.5 * f.facing, y: head.y - 4.0), size: 8, color: NSColor(srgbRed: 1, green: 0.88, blue: 0.3, alpha: 1))
            }

        case .run:
            // off to class at a run, the bag swinging, speed lines behind
            let s = CGFloat(sin(2 * .pi * t * 3.4))
            var p = Figure(x: f.x, feet: F, facing: f.facing, bob: 0.8 * abs(s), stride: 1.3 * s, armA: 20 + 40 * s,
                           mood: .neutral, blink: 0, look: 1, lean: 9 + 2 * s, hairSwing: 1.0 + 0.3 * s)
            p.handB = CGPoint(x: 5.2, y: -9.4 + 0.6 * s)
            figure(p)
            satchel(hanging: place(p, hand(p, 1)))
            NSColor.white.withAlphaComponent(0.6).setStroke()
            for (i, y) in [CGFloat(-15), -10, -5].enumerated() {
                let x0 = f.x - f.facing * (7.5 + CGFloat(i % 2) * 1.5)
                let l = NSBezierPath(); l.move(to: CGPoint(x: x0, y: F + y * 0.92)); l.line(to: CGPoint(x: x0 - f.facing * 4.0, y: F + y * 0.92))
                l.lineWidth = 0.6; l.lineCapStyle = .round; l.stroke()
            }

        case .away:
            // gone to class: the room waits; a puff of dust where she left
            if t < 0.8 {
                let k = CGFloat(t / 0.8), edge: CGFloat = f.x < W / 2 ? 3 : W - 3
                NSColor.white.withAlphaComponent(0.45 * (1 - k)).setFill()
                for (dx, dy) in [(0.0, -1.5), (2.2, -2.6), (0.8, -4.0)] as [(CGFloat, CGFloat)] {
                    dot(CGPoint(x: edge + dx * (edge < W / 2 ? 1 : -1), y: F + dy - 1.5 * k), 1.2 + 1.2 * k).fill()
                }
            }

        case .typing, .facepalm, .sent, .saved:
            // at the desk: a tiny laptop at her side, the screen filling as Loulou types; her hands dip with the keys
            let screen = desk(x: f.x, floor: F, keys: f.keys, t: t)
            var p = Figure(x: f.x, feet: F, facing: 1, mood: .focused, blink: f.blink, look: 1)
            p.perch = true; p.armABehind = true
            let pressed = f.keyAge < 0.09
            p.handA = CGPoint(x: 7.4, y: -11.9 + (pressed && f.keys % 2 == 0 ? 0.9 : 0))
            p.handB = CGPoint(x: 10.2, y: -12.1 + (pressed && f.keys % 2 == 1 ? 0.9 : 0))
            switch f.activity {
            case .facepalm:
                // a burst of backspaces: hand to the forehead, eyes shut
                p.handB = CGPoint(x: 0.6, y: -19.3); p.handsOverHead = true; p.tilt = 1.2; p.mood = .dismay; p.look = 0
            case .sent:
                if t > 0.35 { p.handB = CGPoint(x: 6.6, y: -18.6); p.thumbB = true; p.mood = .happy; p.look = 0 }
            case .saved:
                if t > 0.2 { p.mood = .happy; p.tilt = 0.8 * CGFloat(max(0, sin(.pi * (t - 0.2) / 0.5))) * (t < 0.7 ? 1 : 0) }
            default: break
            }
            figure(p)
            switch f.activity {
            case .facepalm:
                let head = place(p, CGPoint(x: 0, y: -17.5))
                scribble(at: CGPoint(x: head.x + 0.5, y: head.y - 7.8), t: t)
            case .sent:
                // the message flies off as a paper plane, out of the top of the room
                let k = CGFloat(min(1, t / 1.7))
                let start = CGPoint(x: screen.midX, y: screen.midY)
                let at = CGPoint(x: start.x + 22 * k, y: start.y - 22 * k + 9 * k * (1 - k))
                if k < 1 {
                    NSColor.white.withAlphaComponent(0.7).setStroke()
                    let trail = NSBezierPath(); trail.move(to: start)
                    trail.curve(to: at, controlPoint1: CGPoint(x: start.x + 8 * k, y: start.y - 2 * k), controlPoint2: CGPoint(x: at.x - 6 * k, y: at.y + 4 * k))
                    trail.lineWidth = 0.5; trail.setLineDash([0.8, 1.0], count: 2, phase: 0); trail.stroke()
                    paperPlane(at: at, angle: -0.75)
                }
            case .saved:
                let pop = t < 0.25 ? CGFloat(t / 0.25) * 1.25 : (t < 0.4 ? 1.25 - CGFloat((t - 0.25) / 0.15) * 0.25 : 1)
                let fade = t > 1.3 ? max(0, 1 - CGFloat((t - 1.3) / 0.3)) : 1
                checkBadge(at: CGPoint(x: screen.midX + 0.5, y: screen.minY - 3.4), r: 2.7 * pop * fade)
            default: break
            }

        case .disco:
            // the easter egg: the lights go down, a mirror ball comes out, coloured spots go round, and she dances
            NSColor.black.withAlphaComponent(0.42).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
            let ball = CGPoint(x: W / 2 + 13, y: 4.4)
            let colours: [NSColor] = [NSColor(srgbRed: 1, green: 0.40, blue: 0.75, alpha: 1), NSColor(srgbRed: 0.35, green: 0.95, blue: 1, alpha: 1),
                                      NSColor(srgbRed: 1, green: 0.92, blue: 0.35, alpha: 1), NSColor(srgbRed: 0.45, green: 1, blue: 0.55, alpha: 1),
                                      NSColor(srgbRed: 0.75, green: 0.55, blue: 1, alpha: 1), NSColor(srgbRed: 1, green: 0.62, blue: 0.30, alpha: 1)]
            for i in 0..<11 {
                let a = Double(i) * 2.4 + t * (i % 2 == 0 ? 0.9 : -0.7)
                let rx = CGFloat(14 + (i % 3) * 11), ry = CGFloat(5 + (i % 3) * 3)
                let c = CGPoint(x: ball.x - 10 + CGFloat(cos(a)) * rx, y: ball.y + 12 + CGFloat(sin(a)) * ry)
                colours[i % colours.count].withAlphaComponent(0.8).setFill()
                NSBezierPath(ovalIn: NSRect(x: c.x - 1.5, y: c.y - 1.0, width: 3.0, height: 2.0)).fill()
            }
            discoBall(at: ball, r: 3.1, t: t)
            let beat = Int(t * 2), s = CGFloat(sin(2 * .pi * t))
            let up = beat % 2 == 0
            let p = Figure(x: f.x + 0.8 * s, feet: F, facing: (beat / 4) % 2 == 0 ? 1 : -1, bob: 0.6 * abs(s), stride: 0.6 * s,
                           armA: up ? 22 : 148, armB: up ? 148 : 22, mood: .happy, blink: 0, look: 0, lean: up ? 5 : -5, hairSwing: s)
            figure(p)
            notes(p, t: t)

        case .envelope:
            // a note from Ahmad is waiting: she holds it up high and waves it, little hearts rising
            let wv = CGFloat(sin(2 * .pi * t * 1.6))
            let p = Figure(x: f.x, feet: F, facing: f.facing, bob: CGFloat(0.4 * abs(sin(2 * .pi * t * 0.8))),
                           armA: 16, armB: 150 + 12 * wv, mood: .happy, blink: 0, look: 0, hairSwing: 0.3 * wv)
            figure(p)
            let h = place(p, hand(p, 1))
            drawEnvelope(at: CGPoint(x: h.x + 0.8 * f.facing, y: h.y - 2.4), width: 5.8)
            for i in 0..<2 {
                let k = CGFloat((t / 1.4 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1))
                NSColor(srgbRed: 1, green: 0.45, blue: 0.62, alpha: 1 - k).setFill()
                MascotArt.heartPath(center: CGPoint(x: h.x + f.facing * (4.6 + CGFloat(i) * 1.6), y: h.y - 2.0 - 5.5 * k), size: 2.4).fill()
            }
        }

        if f.onAir {
            // on air: a red dot and REC tucked into the top-left corner while the camera is on, above head height, so it
            // stays clear of her when she stands at the desk end of the room (where the hair fix often happens)
            NSColor(srgbRed: 1, green: 0.2, blue: 0.2, alpha: 0.35).setFill(); dot(CGPoint(x: 5.6, y: 3.4), 2.1).fill()
            solid(dot(CGPoint(x: 5.6, y: 3.4), 1.3), NSColor(srgbRed: 1, green: 0.22, blue: 0.24, alpha: 1), line: 0.45)
            ("REC" as NSString).draw(at: NSPoint(x: 7.5, y: 0.8), withAttributes: [
                .font: NSFont.systemFont(ofSize: 4.2, weight: .heavy), .foregroundColor: NSColor.white.withAlphaComponent(0.95)])
        }
    }
}

// MARK: - On the disco's dance floor

extension DoctorArt {

    enum Dance { case disco, dabkeLead, cheer }

    /// The doctor out of her room, as big as in the pill, dancing on the disco's floor (the easter egg takes the whole
    /// bar, so the Control Strip and her pill are hidden while it plays: she comes to the party instead). A party hat
    /// on. `beat` / `phase` come from the disco's clock. Returns where her trailing hand is: in the dabke line the
    /// next dancer holds it.
    @discardableResult
    static func drawDancer(_ dance: Dance, x: CGFloat, feet: CGFloat, t: Double, beat: Int, phase: CGFloat) -> CGPoint {
        let s = CGFloat(sin(2 * .pi * t)), u = phase
        var p: Figure
        switch dance {
        case .disco:
            // the pill's disco moves: arms swap on every beat, she turns round every bar
            let up = beat % 2 == 0
            p = Figure(x: x + 0.8 * s, feet: feet, facing: (beat / 4) % 2 == 0 ? 1 : -1, bob: 0.6 * abs(s), stride: 0.6 * s,
                       armA: up ? 22 : 148, armB: up ? 148 : 22, mood: .happy, blink: 0, look: 0, lean: up ? 5 : -5, hairSwing: s)
        case .dabkeLead:
            // leading the line to the right: the back hand holds the next dancer, the other twirls the handkerchief;
            // step, step, kick (leaning back), STOMP
            let step = beat % 4
            let hop = step == 3 ? 0 : CGFloat(sin(.pi * Double(min(u / 0.8, 1)))) * (step == 2 ? 1.6 : 0.9)
            p = Figure(x: x, feet: feet, facing: 1, bob: hop, stride: step == 2 ? -0.9 : CGFloat(sin(.pi * Double(u))) * 0.7,
                       armA: 38, armB: 150 + 10 * CGFloat(sin(2 * .pi * t * 2)), mood: .happy, blink: 0, look: 0.6,
                       lean: step == 2 ? -6 : 2, hairSwing: CGFloat(sin(2 * .pi * t * 2 - 1)))
            if step == 3 && u < 0.25 { p.bob = -0.6 * (1 - u / 0.25) }          // the stomp: down hard
        case .cheer:
            // the finale: both arms up, a jump on every beat
            p = Figure(x: x, feet: feet, facing: 1, bob: 1.4 * CGFloat(sin(.pi * Double(u))), armA: 150, armB: 150,
                       mood: .happy, blink: 0, look: 0, hairSwing: s)
        }
        p.wear.partyHat = true
        drawFigure(p)
        if dance == .dabkeLead { drawHandkerchief(at: place(p, hand(p, 1)), t: t) }
        return place(p, hand(p, -1))
    }

    /// The dabke leader's handkerchief (the mandil), twirled overhead: a white cloth with a red edge, rippling.
    private static func drawHandkerchief(at h: CGPoint, t: Double) {
        let a = 2 * Double.pi * t * 2.2                      // the twirl
        let tip = CGPoint(x: h.x + 3.8 * CGFloat(cos(a)), y: h.y - 3.2 + 1.6 * CGFloat(sin(a)))
        let flap = CGFloat(sin(2 * .pi * t * 5)) * 0.9
        let cloth = NSBezierPath()
        cloth.move(to: NSPoint(x: h.x, y: h.y - 0.6))
        cloth.curve(to: NSPoint(x: tip.x, y: tip.y), controlPoint1: NSPoint(x: h.x + 1.2, y: h.y - 2.8 + flap),
                    controlPoint2: NSPoint(x: tip.x - 1.4, y: tip.y + 1.2 - flap))
        cloth.line(to: NSPoint(x: tip.x + 0.8, y: tip.y + 2.4))
        cloth.curve(to: NSPoint(x: h.x + 0.8, y: h.y + 0.6), controlPoint1: NSPoint(x: tip.x - 0.4, y: tip.y + 3.4 - flap),
                    controlPoint2: NSPoint(x: h.x + 2.2, y: h.y + 0.2 + flap))
        cloth.close()
        NSColor.white.withAlphaComponent(0.96).setFill(); cloth.fill()
        NSColor(srgbRed: 0.85, green: 0.12, blue: 0.20, alpha: 0.95).setStroke()
        cloth.lineWidth = 0.6; cloth.stroke()
    }
}
