import Cocoa

// ===========================================================================
// THE FAMILY: Baba, Mama, Ahmad, Loulou and Yasso, the cast every family scene draws (the house, the Sunday lunch,
// the photo, the dabke, the weekend in the mountains, good night). The same cute style as the doctor in
// src/Doctor.swift: the deep violet outline, round heads, dot eyes with a glint, blush, short limbs, a soft floor
// shadow, blinks. Normal everyday clothes (Ahmad: "don't give her Dr. clothes for the family"), and pajamas.
//
//   BABA    tanned, GREEN eyes, very short wavy dark hair, a light-blue shirt with rolled sleeves, stone chinos
//   MAMA    fair, straight dark hair past her shoulders, a rose blouse with white dots, a little gold necklace
//   AHMAD   medium skin, glasses, a beard, short curls (broccoli, not too much), muscular: broad shoulders, big arms,
//           an olive T-shirt
//   LOULOU  the doctor herself, off duty: her brunette hair, ponytail and mint hair tie, a lilac sweater and jeans
//   YASSO   tanned, a big cloud of long brown curls, a mustard top, light jeans, little gold hoops
//
// HEIGHTS, soles to the top of the hair, standing, at scale 1: Ahmad 27.0, Baba 26.3, Loulou 25.6, Mama 24.9,
// Yasso 24.2 pt, even 0.7 pt steps ("not insane height gaps, just increments"). Every head is the same size; the
// bodies make the difference, so the eyes come in the same order. tools/preview/family.swift measures it in pixels.
//
// FamilyArt is PURE DRAWING, like DoctorArt: a member, a pose, a place and a time in, pixels out. No state, no clock:
// the scene owns time. Everything is drawn TOP-DOWN (y grows downward) with the soles at `feet`; `facing` 1 looks
// right, -1 left (the whole figure mirrors). The FRONT hand is the one on the facing side, the BACK hand the other.
// `t` is seconds into the pose: it drives the walk cycle, blinks, hair sway, the dabke's steps and every gesture.
// A person costs about 0.3-0.6 ms to draw at 2x (the harness measures every pose and outfit; Yasso's curls are the
// dearest), a scene of all five ~3 ms through a layer-backed window. FamilyArt.sprite pre-draws someone who holds
// still, at >= 2x pixels whatever context builds it.
// ===========================================================================

enum FamilyMember: String, CaseIterable {
    case baba, mama, ahmad, loulou, yasso

    var name: String {
        switch self {
        case .baba:   return "Baba"
        case .mama:   return "Mama"
        case .ahmad:  return "Ahmad"
        case .loulou: return "Loulou"
        case .yasso:  return "Yasso"
        }
    }

    /// Standing height in points at scale 1, soles to the top of the hair.
    var height: CGFloat {
        switch self {
        case .ahmad:  return 27.0
        case .baba:   return 26.3
        case .loulou: return 25.6
        case .mama:   return 24.9
        case .yasso:  return 24.2
        }
    }

    /// Tallest first: Ahmad, Baba, Loulou, Mama, Yasso.
    static let byHeight: [FamilyMember] = [.ahmad, .baba, .loulou, .mama, .yasso]

    /// Each one's own touch: Ahmad flexes, Yasso flips her curls, Baba laughs, Mama waves, Loulou fixes her ponytail.
    var signature: FamilyPose {
        switch self {
        case .ahmad:  return .flex
        case .yasso:  return .hairFlip
        case .baba:   return .laugh
        case .mama:   return .wave
        case .loulou: return .fixHair
        }
    }

    fileprivate var index: Int { FamilyMember.allCases.firstIndex(of: self)! }
    fileprivate var isMan: Bool { self == .baba || self == .ahmad }
}

enum FamilyPose: String, CaseIterable {
    case stand      // breathing, glancing about
    case walk       // a walk cycle (also: walking: true under any standing pose)
    case sit        // on a chair (seat FamilyArt.seatHeight above the floor), a hand on the seat and one on the knee, legs toward `facing`
    case eat        // seated at a table: the resting hand on the table, the other brings bread to the mouth, chewing
    case carry      // a dish held in front in both hands (default prop: a platter of riz a djej)
    case pass       // handing a plate out to the facing side: the arm goes out over 0.6 s from t = 0, then holds
    case wave       // the front hand up, waving
    case cheer      // both arms up, a hop every 0.6 s
    case dance      // the dabke: step, step, kick, STOMP (FamilyArt.dabkeBeatLength a beat); hands out to hold
    case flex       // double biceps, a squeeze every 1.4 s (Ahmad's are the big ones)
    case peace      // a V by the cheek, the other hand on the hip, a wink: the photo pose
    case hug        // both arms forward round someone (FamilyArt.drawHug pairs two people)
    case laugh      // head back, shoulders shaking, a hand on the belly
    case drive      // seated, hands on the wheel (drawn), a little road bounce
    case sleep      // lying along `facing` from the soles at `feet` (the mattress top), face up on a pillow at the far end
    case yawn       // a big yawn behind a hand with a stretch, every 4.2 s, sleepy in between
    case hairFlip   // a sweep of the hand through the hair (Yasso's curls fly up)
    case fixHair    // Loulou's ponytail fix (the doctor's own move); the others smooth their hair
    case garden     // bent forward over a low bed, snipping with shears in the busy hand (Baba's garden)
    case signature  // the member's own touch (FamilyMember.signature)

    /// The poses that sit on a chair unless told otherwise.
    var seated: Bool { self == .sit || self == .eat || self == .drive }
}

enum FamilyOutfit: String, CaseIterable { case everyday, pajamas }

enum FamilyHand { case front, back }

/// Things the family carries. Drawn at the hand (or between the hands for carry); FamilyArt.drawProp draws one alone.
enum FamilyProp: String, CaseIterable {
    case none
    case plate      // a plate of hummus, a swirl of oil
    case platter    // riz a djej: golden rice, chicken, pine nuts, parsley
    case bowl       // tabbouleh
    case tray       // a brass tray with three cups of Lebanese coffee
    case bread      // a piece of pita
    case phone
    case mandil     // the dabke leader's handkerchief, twirling
    case shears     // Baba's garden shears, snipping open and shut
}

/// One person pre-drawn into an image (FamilyArt.sprite): at least 2x device pixels, whatever context built it.
struct FamilySprite {
    let image: CGImage
    /// Where the image goes, relative to the feet point, in points.
    let rect: CGRect
    let pixelScale: CGFloat

    /// Draws it back at point size with its feet at `feet` (top-down), smoothly resampled.
    func draw(feet: CGPoint) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let r = rect.offsetBy(dx: feet.x, dy: feet.y)
        g.saveGState()
        g.interpolationQuality = .high
        g.translateBy(x: 0, y: r.minY + r.maxY); g.scaleBy(x: 1, y: -1)
        g.draw(image, in: r)
        g.restoreGState()
    }
}

enum FamilyArt {

    // MARK: Sizes (points at scale 1)

    /// Points per figure unit at scale 1 (the doctor in her pill is drawn at 0.92).
    static let unit: CGFloat = 1.05
    /// The chair seat for the seated poses (sit, eat, drive), above the floor. Draw chairs and car seats with their top here.
    static let seatHeight: CGFloat = 4.6
    /// The table top the eat pose's resting hand lies on, above the floor. Draw the table AFTER the person: it hides the lap.
    static let tableHeight: CGFloat = 8.6
    /// The dabke's beat, 120 bpm like the disco: step, step, kick, STOMP.
    static let dabkeBeatLength: Double = 0.5
    /// Feet to feet in a dabke line: shoulder to shoulder.
    static let dabkeSpacing: CGFloat = 15.5

    private static let headRx: CGFloat = 5.0, headRy: CGFloat = 4.7
    private static let headLift: CGFloat = 4.4                     // head centre above the top of the shoulders
    private static var seatU: CGFloat { seatHeight / unit }
    private static var tableU: CGFloat { tableHeight / unit }
    private static let lieSquash: CGFloat = 0.62                  // lying: the body seen a little from the side, slimmer
    private static let pillowLift: CGFloat = 1.6                  // ... and the head up on its pillow

    // MARK: Palette

    static let ink = DoctorArt.ink
    private static let faceInk = DoctorArt.faceInk
    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }
    private static let shadowColor = NSColor.black.withAlphaComponent(0.22)
    private static let blushColor = rgb(1.0, 0.58, 0.68)
    private static let gold = rgb(1.0, 0.80, 0.30)
    private static let goldDark = rgb(0.80, 0.56, 0.16)
    private static let white = NSColor.white
    private static let sparkleYellow = rgb(1, 0.93, 0.5)

    private struct Look {
        let skin, skinDark, iris, hairTop, hairBot, hairShine: NSColor
        let blush: CGFloat
    }
    private static let looks: [FamilyMember: Look] = [
        .baba:   Look(skin: rgb(0.86, 0.64, 0.47), skinDark: rgb(0.74, 0.51, 0.37), iris: rgb(0.20, 0.60, 0.33),
                      hairTop: rgb(0.25, 0.18, 0.15), hairBot: rgb(0.12, 0.08, 0.07), hairShine: rgb(0.55, 0.45, 0.40), blush: 0.35),
        .mama:   Look(skin: rgb(1.0, 0.88, 0.81), skinDark: rgb(0.94, 0.75, 0.67), iris: rgb(0.32, 0.18, 0.12),
                      hairTop: rgb(0.27, 0.18, 0.14), hairBot: rgb(0.11, 0.07, 0.06), hairShine: rgb(0.62, 0.50, 0.46), blush: 0.75),
        .ahmad:  Look(skin: rgb(0.94, 0.75, 0.60), skinDark: rgb(0.84, 0.62, 0.48), iris: rgb(0.30, 0.17, 0.11),
                      hairTop: rgb(0.24, 0.16, 0.12), hairBot: rgb(0.10, 0.07, 0.06), hairShine: rgb(0.55, 0.42, 0.34), blush: 0.0),
        .loulou: Look(skin: DoctorArt.skin, skinDark: DoctorArt.skinDark, iris: rgb(0.30, 0.16, 0.12),
                      hairTop: DoctorArt.hairTop, hairBot: DoctorArt.hairBot, hairShine: white, blush: 0.75),
        .yasso:  Look(skin: rgb(0.82, 0.59, 0.43), skinDark: rgb(0.70, 0.47, 0.33), iris: rgb(0.30, 0.16, 0.10),
                      hairTop: rgb(0.66, 0.42, 0.25), hairBot: rgb(0.40, 0.23, 0.13), hairShine: rgb(0.90, 0.68, 0.46), blush: 0.6),
    ]

    private enum Pattern { case none, dots, stripes, stars, moons, plaid, ribs }

    private struct Clothes {
        let top, topDark: NSColor
        let legs, legsDark: NSColor
        let shoe, shoeDark: NSColor
        let trim: NSColor                 // collar, ribs, piping
        let mark: NSColor                 // the pattern's colour
        let sleeve: CGFloat               // how far down the arm the sleeve goes: 1 long, 0.4 short
        let hem: CGFloat                  // how far the top hangs below the hip line
        let pattern: Pattern
        let legPattern: Pattern
        let slippers: Bool
        let collar: Bool                  // a shirt collar (Baba's shirt, the button-up pajamas)
        let belt: Bool
    }
    private static let everyday: [FamilyMember: Clothes] = [
        .baba:   Clothes(top: rgb(0.62, 0.80, 0.97), topDark: rgb(0.45, 0.64, 0.89), legs: rgb(0.78, 0.69, 0.53), legsDark: rgb(0.64, 0.55, 0.41),
                         shoe: rgb(0.52, 0.32, 0.20), shoeDark: rgb(0.36, 0.21, 0.12), trim: rgb(0.80, 0.90, 1.0), mark: white,
                         sleeve: 0.80, hem: 0.0, pattern: .none, legPattern: .none, slippers: false, collar: true, belt: true),
        .mama:   Clothes(top: rgb(0.97, 0.56, 0.64), topDark: rgb(0.86, 0.40, 0.52), legs: rgb(0.36, 0.31, 0.42), legsDark: rgb(0.25, 0.21, 0.31),
                         shoe: rgb(0.52, 0.18, 0.26), shoeDark: rgb(0.36, 0.11, 0.17), trim: rgb(1.0, 0.80, 0.84), mark: rgb(1, 1, 1, 0.85),
                         sleeve: 0.72, hem: 1.4, pattern: .dots, legPattern: .none, slippers: false, collar: false, belt: false),
        .ahmad:  Clothes(top: rgb(0.48, 0.61, 0.36), topDark: rgb(0.35, 0.47, 0.26), legs: rgb(0.25, 0.28, 0.40), legsDark: rgb(0.17, 0.19, 0.29),
                         shoe: white, shoeDark: rgb(0.80, 0.82, 0.88), trim: rgb(0.38, 0.50, 0.28), mark: white,
                         sleeve: 0.40, hem: 0.9, pattern: .none, legPattern: .none, slippers: false, collar: false, belt: false),
        .loulou: Clothes(top: rgb(0.82, 0.72, 0.98), topDark: rgb(0.65, 0.54, 0.89), legs: rgb(0.40, 0.56, 0.84), legsDark: rgb(0.28, 0.41, 0.68),
                         shoe: white, shoeDark: rgb(0.82, 0.84, 0.92), trim: rgb(0.92, 0.86, 1.0), mark: white,
                         sleeve: 1.0, hem: 1.5, pattern: .ribs, legPattern: .none, slippers: false, collar: false, belt: false),
        .yasso:  Clothes(top: rgb(1.0, 0.80, 0.33), topDark: rgb(0.93, 0.62, 0.18), legs: rgb(0.64, 0.78, 0.95), legsDark: rgb(0.49, 0.63, 0.85),
                         shoe: white, shoeDark: rgb(0.85, 0.86, 0.92), trim: rgb(1.0, 0.88, 0.55), mark: white,
                         sleeve: 0.42, hem: 0.5, pattern: .none, legPattern: .none, slippers: false, collar: false, belt: true),
    ]
    private static let pajamas: [FamilyMember: Clothes] = [
        .baba:   Clothes(top: rgb(0.40, 0.50, 0.82), topDark: rgb(0.28, 0.36, 0.66), legs: rgb(0.38, 0.48, 0.80), legsDark: rgb(0.27, 0.35, 0.64),
                         shoe: rgb(0.58, 0.40, 0.27), shoeDark: rgb(0.42, 0.27, 0.17), trim: rgb(0.85, 0.90, 1.0), mark: rgb(0.80, 0.87, 1.0, 0.85),
                         sleeve: 1.0, hem: 1.2, pattern: .stripes, legPattern: .stripes, slippers: true, collar: true, belt: false),
        .mama:   Clothes(top: rgb(1.0, 0.75, 0.85), topDark: rgb(0.93, 0.58, 0.72), legs: rgb(1.0, 0.73, 0.84), legsDark: rgb(0.90, 0.56, 0.70),
                         shoe: rgb(1.0, 0.62, 0.76), shoeDark: rgb(0.88, 0.46, 0.62), trim: white, mark: rgb(1, 1, 1, 0.9),
                         sleeve: 1.0, hem: 1.4, pattern: .dots, legPattern: .dots, slippers: true, collar: true, belt: false),
        .ahmad:  Clothes(top: rgb(0.64, 0.67, 0.74), topDark: rgb(0.48, 0.51, 0.59), legs: rgb(0.80, 0.26, 0.30), legsDark: rgb(0.62, 0.17, 0.22),
                         shoe: rgb(0.32, 0.32, 0.37), shoeDark: rgb(0.20, 0.20, 0.24), trim: rgb(0.54, 0.57, 0.64), mark: rgb(0.16, 0.15, 0.32, 0.6),
                         sleeve: 0.40, hem: 0.9, pattern: .none, legPattern: .plaid, slippers: true, collar: false, belt: false),
        .loulou: Clothes(top: rgb(0.78, 0.70, 0.97), topDark: rgb(0.61, 0.53, 0.88), legs: rgb(0.76, 0.68, 0.96), legsDark: rgb(0.60, 0.52, 0.86),
                         shoe: rgb(0.62, 0.95, 0.88), shoeDark: rgb(0.40, 0.80, 0.72), trim: DoctorArt.scrunchie, mark: white,
                         sleeve: 1.0, hem: 1.4, pattern: .stars, legPattern: .stars, slippers: true, collar: true, belt: false),
        .yasso:  Clothes(top: rgb(0.64, 0.81, 1.0), topDark: rgb(0.47, 0.65, 0.93), legs: rgb(0.62, 0.79, 1.0), legsDark: rgb(0.46, 0.63, 0.92),
                         shoe: rgb(1.0, 0.86, 0.46), shoeDark: rgb(0.92, 0.70, 0.28), trim: white, mark: rgb(1.0, 0.90, 0.42),
                         sleeve: 1.0, hem: 1.2, pattern: .moons, legPattern: .moons, slippers: true, collar: true, belt: false),
    ]
    private static func clothes(_ m: FamilyMember, _ o: FamilyOutfit) -> Clothes { (o == .pajamas ? pajamas : everyday)[m]! }

    // MARK: Build

    private struct Build {
        let hairUp: CGFloat         // the hair above the top of the skull (with its outline)
        let shoulder: CGFloat       // half the torso's width at the shoulders
        let waist: CGFloat          // ... and at the hips
        let armW: CGFloat
        let legW: CGFloat
        let L: CGFloat              // hip height, standing
        let T: CGFloat              // hip to the top of the shoulders
        var armLen: CGFloat { 0.72 * T + 0.5 }
        var hipX: CGFloat { waist * 0.42 }
    }
    private static func build(_ m: FamilyMember) -> Build {
        let hairUp, shoulder, waist, armW, legW: CGFloat
        switch m {
        case .ahmad:  (hairUp, shoulder, waist, armW, legW) = (1.06, 6.4, 4.9, 3.3, 3.0)
        case .baba:   (hairUp, shoulder, waist, armW, legW) = (0.83, 5.5, 5.2, 2.7, 2.9)
        case .loulou: (hairUp, shoulder, waist, armW, legW) = (0.26, 4.9, 4.5, 2.4, 2.6)
        case .mama:   (hairUp, shoulder, waist, armW, legW) = (0.46, 5.0, 4.8, 2.4, 2.6)
        case .yasso:  (hairUp, shoulder, waist, armW, legW) = (0.76, 4.7, 4.3, 2.3, 2.5)
        }
        let body = m.height / unit - headLift - headRy - hairUp
        let L = body * 0.45
        return Build(hairUp: hairUp, shoulder: shoulder, waist: waist, armW: armW, legW: legW, L: L, T: body - L)
    }

    // MARK: The rig: one person in one pose at one moment (figure space: origin at the soles, +y down, +x the facing side)

    private enum Legs { case stand, seat, drive }
    private enum Face { case smile, happy, laugh, asleep, yawn, wink, proud, sleepy, chew }
    private enum Gesture { case open, fist, peace, thumb }
    private enum HandLayer { case normal, held, over }

    private struct Rig {
        let m: FamilyMember
        let b: Build
        var outfit: FamilyOutfit
        var x: CGFloat, feet: CGFloat, facing: CGFloat, u: CGFloat
        var t: Double = 0
        var legs: Legs = .stand
        var lying = false
        var stride: CGFloat = 0
        var lift: CGFloat = 0             // the whole body up (a hop)
        var bob: CGFloat = 0              // the upper body up
        var kick: CGFloat = 0             // 0...1: the front leg out (dabke)
        var stomp: CGFloat = 0            // 0...1: dust at the front foot
        var armA: CGFloat = 10, armB: CGFloat = 10     // degrees out from hanging (0 down, 90 sideways, 160 up)
        var handA: CGPoint? = nil, handB: CGPoint? = nil
        var reachA = false, reachB = false  // a hand sent somewhere by the scene: never further than the arm reaches
        var elbowA: CGPoint? = nil, elbowB: CGPoint? = nil
        var gestureA: Gesture = .open, gestureB: Gesture = .open
        var layerA: HandLayer = .normal, layerB: HandLayer = .normal
        var face: Face = .smile
        var blink: CGFloat = 0
        var look: CGFloat = 0
        var tilt: CGFloat = 0             // the head dips (+) or lifts (-)
        var headRot: CGFloat = 0          // degrees, + toward the facing side
        var headAboutCentre = false       // turn the head about its own centre (lying) instead of the neck
        var lean: CGFloat = 0             // degrees toward the facing side, about the soles
        var hairSwing: CGFloat = 0
        var hairFlip: CGFloat = 0
        var bicep: CGFloat = 0            // flexing: 0...1
        var prop: FamilyProp = .none
        var propAt: CGPoint? = nil
        var wheel: CGPoint? = nil         // drive: the steering wheel's centre
        var sparkle: CGPoint? = nil       // figure space, with its size in sparkleSize
        var sparkleSize: CGFloat = 0
        var laughLines: CGFloat = 0       // 0...1

        var hipY: CGFloat { legs == .stand ? -b.L : -FamilyArt.seatU }
        var top: CGFloat { hipY - b.T - bob }
        var shoulderY: CGFloat { top + 1.7 }
        func shoulder(_ s: CGFloat) -> CGPoint { CGPoint(x: s * (b.shoulder - 1.0), y: shoulderY) }
        var neck: CGPoint { CGPoint(x: 0, y: top + 0.6) }
        var headCentre: CGPoint { CGPoint(x: 0, y: top - FamilyArt.headLift + tilt) }
        var mouth: CGPoint { CGPoint(x: 0, y: headCentre.y + 3.2) }

        /// Figure space to the scene.
        var transform: CGAffineTransform {
            var a = CGAffineTransform(translationX: x, y: feet)
            if lying {
                a = a.translatedBy(x: 0, y: -lieRaise * u)
                a = a.scaledBy(x: facing, y: 1)
                a = a.rotated(by: .pi / 2)
                a = a.scaledBy(x: u * FamilyArt.lieSquash, y: u)
            } else {
                a = a.scaledBy(x: u * facing, y: u)
                a = a.translatedBy(x: 0, y: -lift)
                a = a.rotated(by: lean * .pi / 180)
            }
            return a
        }
        func place(_ q: CGPoint) -> CGPoint { q.applying(transform) }
        func unplace(_ q: CGPoint) -> CGPoint { q.applying(transform.inverted()) }

        /// Lying: the body's axis above the mattress (its back rests on it).
        var lieRaise: CGFloat { b.shoulder * FamilyArt.lieSquash + 0.3 }

        /// The head's own turn, applied on top of `transform` to everything on the head. Lying, the head is not slimmed
        /// with the body, and sits up on its pillow (figure -x is up in the scene then).
        var headTransform: CGAffineTransform {
            let pv = headAboutCentre ? headCentre : neck
            var h = CGAffineTransform.identity
            if lying {
                h = h.translatedBy(x: -FamilyArt.pillowLift / FamilyArt.lieSquash, y: 0)
                h = h.translatedBy(x: pv.x, y: pv.y).scaledBy(x: 1 / FamilyArt.lieSquash, y: 1).translatedBy(x: -pv.x, y: -pv.y)
            }
            return h.translatedBy(x: pv.x, y: pv.y).rotated(by: headRot * .pi / 180).translatedBy(x: -pv.x, y: -pv.y)
        }

        /// Hand A (s = -1, the back hand) or B (s = 1, the front hand). A pose's own hand goes where it is put (over the
        /// head the arm stretches behind it, like the doctor's); a hand the scene sends stops where the arm can reach.
        func hand(_ s: CGFloat) -> CGPoint {
            let sh = shoulder(s)
            if let h = s < 0 ? handA : handB {
                let d = hypot(h.x - sh.x, h.y - sh.y), most = b.armLen * 1.2
                guard (s < 0 ? reachA : reachB), d > most else { return h }
                return CGPoint(x: sh.x + (h.x - sh.x) * most / d, y: sh.y + (h.y - sh.y) * most / d)
            }
            let deg = (s < 0 ? armA : armB) * .pi / 180
            return CGPoint(x: sh.x + s * sin(deg) * b.armLen, y: sh.y + cos(deg) * b.armLen)
        }
        /// The elbow: given, or bent naturally (outward and down) when the hand is nearer than the arm is long.
        func elbow(_ s: CGFloat) -> CGPoint? {
            if let e = s < 0 ? elbowA : elbowB { return e }
            let sh = shoulder(s), h = hand(s)
            let d = hypot(h.x - sh.x, h.y - sh.y)
            guard d > 0.01, d < b.armLen * 0.96 else { return nil }
            let half = b.armLen / 2
            let off = sqrt(max(0, half * half - d * d / 4))
            var n = CGPoint(x: -(h.y - sh.y) / d, y: (h.x - sh.x) / d)
            if n.x * s + n.y * 0.35 < 0 { n = CGPoint(x: -n.x, y: -n.y) }
            return CGPoint(x: (sh.x + h.x) / 2 + n.x * off, y: (sh.y + h.y) / 2 + n.y * off)
        }
    }

    // MARK: Small helpers

    private static func S(_ x: Double) -> CGFloat { CGFloat(sin(x)) }
    private static func ease(_ x: CGFloat) -> CGFloat { let k = min(1, max(0, x)); return k * k * (3 - 2 * k) }
    private static func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    private static func mix(_ a: CGPoint, _ b: CGPoint, _ k: CGFloat) -> CGPoint { P(a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k) }
    private static func dot(_ c: CGPoint, _ r: CGFloat) -> NSBezierPath { NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }
    private static func oval(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn: NSRect(x: c.x - rx, y: c.y - ry, width: 2 * rx, height: 2 * ry))
    }

    // Keyed by the colours' values, never by the objects: a colour made fresh each frame (a bed's duvet) is freed and
    // its address comes back as another colour, which then got this one's gradient (v1.43: sleepers' blankets flickered).
    struct GradientKey: Hashable { let a, b: [CGFloat] }
    private static var gradients: [GradientKey: CGGradient] = [:]
    private static func rgba(_ c: NSColor) -> [CGFloat]? {
        guard let d = c.usingColorSpace(.deviceRGB) else { return nil }
        return [d.redComponent, d.greenComponent, d.blueComponent, d.alphaComponent]
    }
    /// nil for a colour with no RGB components (such a gradient is made each time, never cached).
    static func gradientKey(_ a: NSColor, _ b: NSColor) -> GradientKey? {
        guard let ka = rgba(a), let kb = rgba(b) else { return nil }
        return GradientKey(a: ka, b: kb)
    }
    private static func cgGradient(_ a: NSColor, _ b: NSColor) -> CGGradient {
        let make = { CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [a.cgColor, b.cgColor] as CFArray, locations: [0, 1])! }
        guard let key = gradientKey(a, b) else { return make() }
        if let g = gradients[key] { return g }
        let g = make()
        if gradients.count > 400 { gradients.removeAll() }
        gradients[key] = g
        return g
    }
    private static func gradient(_ path: NSBezierPath, _ top: NSColor, _ bottom: NSColor) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let bb = path.bounds
        g.saveGState()
        path.addClip()
        g.drawLinearGradient(cgGradient(top, bottom), start: P(0, bb.minY), end: P(0, bb.maxY), options: [])
        g.restoreGState()
    }
    private static func solid(_ path: NSBezierPath, _ top: NSColor, _ bottom: NSColor? = nil, line: CGFloat = 0.6) {
        if let bottom { gradient(path, top, bottom) } else { top.setFill(); path.fill() }
        ink.setStroke(); path.lineWidth = line; path.lineJoinStyle = .round; path.stroke()
    }
    private static func polyline(_ pts: [CGPoint]) -> NSBezierPath {
        let p = NSBezierPath(); p.move(to: pts[0]); for q in pts.dropFirst() { p.line(to: q) }
        p.lineCapStyle = .round; p.lineJoinStyle = .round
        return p
    }
    /// The doctor's limb: an ink stroke and a coloured one inside it.
    private static func limb(_ pts: [CGPoint], width w: CGFloat, fill: NSColor) {
        let p = polyline(pts)
        ink.setStroke(); p.lineWidth = w + 1.1; p.stroke()
        fill.setStroke(); p.lineWidth = w; p.stroke()
    }
    /// A limb with a print on it (pajama legs): the stroke's outline as a shape, filled, printed, outlined.
    private static func printedLimb(_ pts: [CGPoint], width w: CGFloat, fill: NSColor, pattern: Pattern, mark: NSColor) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let p = polyline(pts)
        ink.setStroke(); p.lineWidth = w + 1.1; p.stroke()
        fill.setStroke(); p.lineWidth = w; p.stroke()
        guard pattern != .none else { return }
        let path = CGMutablePath(); path.addLines(between: pts)
        let shape = path.copy(strokingWithWidth: w, lineCap: .round, lineJoin: .round, miterLimit: 2)
        g.saveGState()
        g.addPath(shape); g.clip()
        printPattern(pattern, in: shape.boundingBoxOfPath, mark: mark)
        g.restoreGState()
    }
    /// Lengths along a polyline: its first `f` (0...1).
    private static func partial(_ pts: [CGPoint], _ f: CGFloat) -> [CGPoint] {
        var lens: [CGFloat] = []
        for i in 1..<pts.count { lens.append(hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y)) }
        var want = lens.reduce(0, +) * f
        var out = [pts[0]]
        for i in 1..<pts.count {
            if want <= lens[i - 1] { out.append(mix(pts[i - 1], pts[i], lens[i - 1] > 0 ? want / lens[i - 1] : 0)); return out }
            want -= lens[i - 1]; out.append(pts[i])
        }
        return out
    }

    /// The doctor's four-point sparkle.
    private static func sparkle(_ c: CGPoint, _ r: CGFloat, alpha: CGFloat = 1) {
        guard r > 0.05 else { return }
        let s = NSBezierPath(), k: CGFloat = 0.1
        s.move(to: P(c.x, c.y - r))
        s.curve(to: P(c.x + r, c.y), controlPoint1: P(c.x + k * r, c.y - k * r), controlPoint2: P(c.x + k * r, c.y - k * r))
        s.curve(to: P(c.x, c.y + r), controlPoint1: P(c.x + k * r, c.y + k * r), controlPoint2: P(c.x + k * r, c.y + k * r))
        s.curve(to: P(c.x - r, c.y), controlPoint1: P(c.x - k * r, c.y + k * r), controlPoint2: P(c.x - k * r, c.y + k * r))
        s.curve(to: P(c.x, c.y - r), controlPoint1: P(c.x - k * r, c.y - k * r), controlPoint2: P(c.x - k * r, c.y - k * r))
        sparkleYellow.withAlphaComponent(alpha).setFill(); s.fill()
    }

    /// A cloud of round curls with ONE outline round the outside: every circle inked a little bigger, then all filled.
    /// The curls are shaded top to bottom one by one (lower ones first, so the upper ones sit on them): a gradient
    /// clipped to a cloud of circles cost a third of a frame's figure.
    private static func curls(_ cs: [(CGPoint, CGFloat)], _ top: NSColor, _ bottom: NSColor, line: CGFloat = 0.55) {
        guard let g = NSGraphicsContext.current?.cgContext, !cs.isEmpty else { return }
        let outline = NSBezierPath()
        for (c, r) in cs { outline.append(dot(c, r + line / 2)) }
        outline.windingRule = .nonZero
        ink.setFill(); outline.fill()
        var lo = CGFloat.greatestFiniteMagnitude, hi = -CGFloat.greatestFiniteMagnitude
        for (c, _) in cs { lo = min(lo, c.y); hi = max(hi, c.y) }
        let t0 = top.usingColorSpace(.sRGB) ?? top, b0 = bottom.usingColorSpace(.sRGB) ?? bottom
        for (c, r) in cs.sorted(by: { $0.0.y > $1.0.y }) {
            let k = hi > lo ? (c.y - lo) / (hi - lo) : 0
            g.setFillColor(red: t0.redComponent + (b0.redComponent - t0.redComponent) * k,
                           green: t0.greenComponent + (b0.greenComponent - t0.greenComponent) * k,
                           blue: t0.blueComponent + (b0.blueComponent - t0.blueComponent) * k, alpha: 1)
            g.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        }
    }
    /// The little light arcs that make a curl a curl.
    private static func curlShine(_ cs: [(CGPoint, CGFloat)], _ color: NSColor, every n: Int = 1) {
        let a = NSBezierPath()                                  // one path, one stroke
        for (i, (c, r)) in cs.enumerated() where i % n == 0 {
            let start = P(c.x + 0.1 * r + r * 0.55 * CGFloat(cos(190 * Double.pi / 180)), c.y + 0.05 * r + r * 0.55 * CGFloat(sin(190 * Double.pi / 180)))
            a.move(to: start)
            a.appendArc(withCenter: P(c.x + 0.1 * r, c.y + 0.05 * r), radius: r * 0.55, startAngle: 190, endAngle: 300)
        }
        color.setStroke(); a.lineWidth = 0.38; a.lineCapStyle = .round; a.stroke()
    }

    /// Fabric prints, drawn into whatever clip is current: every mark in ONE path, filled or stroked once.
    private static func printPattern(_ pattern: Pattern, in r: CGRect, mark: NSColor) {
        let path = NSBezierPath()
        func grid(_ step: CGFloat, _ y0: CGFloat, _ x0: CGFloat, _ body: (CGPoint) -> Void) {
            var row = 0
            for y in stride(from: r.minY + y0, through: r.maxY + 1, by: step) {
                let off: CGFloat = row % 2 == 0 ? 0 : step / 2
                for x in stride(from: r.minX + x0 + off, through: r.maxX + 1, by: step) { body(P(x, y)) }
                row += 1
            }
        }
        func lines(_ step: CGFloat, _ x0: CGFloat, vertical: Bool) {
            if vertical {
                for x in stride(from: x0, through: r.maxX + 1, by: step) { path.move(to: P(x, r.minY - 1)); path.line(to: P(x, r.maxY + 1)) }
            } else {
                for y in stride(from: x0, through: r.maxY + 1, by: step) { path.move(to: P(r.minX - 1, y)); path.line(to: P(r.maxX + 1, y)) }
            }
        }
        switch pattern {
        case .none: return
        case .dots:
            grid(1.9, -1, -1) { path.appendOval(in: NSRect(x: $0.x - 0.36, y: $0.y - 0.36, width: 0.72, height: 0.72)) }
            mark.setFill(); path.fill()
        case .stripes:
            lines(1.6, (r.minX / 1.6).rounded(.down) * 1.6, vertical: true)
            mark.setStroke(); path.lineWidth = 0.5; path.stroke()
        case .stars:
            grid(2.6, 0.6, -0.6) { c in
                let q: CGFloat = 0.75, k: CGFloat = 0.18 * 0.75
                path.move(to: P(c.x, c.y - q))
                path.line(to: P(c.x + k, c.y - k)); path.line(to: P(c.x + q, c.y)); path.line(to: P(c.x + k, c.y + k))
                path.line(to: P(c.x, c.y + q)); path.line(to: P(c.x - k, c.y + k)); path.line(to: P(c.x - q, c.y)); path.line(to: P(c.x - k, c.y - k))
                path.close()
            }
            mark.setFill(); path.fill()
        case .moons:
            grid(2.7, 0.7, -0.5) { c in
                path.move(to: P(c.x + 0.62 * CGFloat(cos(Double.pi / 3)), c.y + 0.62 * CGFloat(sin(Double.pi / 3))))
                path.appendArc(withCenter: c, radius: 0.62, startAngle: 60, endAngle: 300)
                path.appendArc(withCenter: P(c.x + 0.32, c.y), radius: 0.48, startAngle: 290, endAngle: 70, clockwise: true)
                path.close()
            }
            mark.setFill(); path.fill()
        case .plaid:
            lines(1.8, r.minX - 1, vertical: true); lines(1.8, r.minY - 1, vertical: false)
            mark.setStroke(); path.lineWidth = 0.42; path.stroke()
            let fine = NSBezierPath()
            for x in stride(from: r.minX - 0.1, through: r.maxX + 1, by: 1.8) { fine.move(to: P(x, r.minY - 1)); fine.line(to: P(x, r.maxY + 1)) }
            white.withAlphaComponent(0.28).setStroke(); fine.lineWidth = 0.2; fine.stroke()
        case .ribs:
            lines(1.1, r.minX - 1, vertical: true)
            mark.withAlphaComponent(0.16).setStroke(); path.lineWidth = 0.32; path.stroke()
        }
    }

    // MARK: Public: when they blink, how the dabke counts

    /// Eyelids, 0 open ... 1 shut: a blink every 3-5 s, each person on their own rhythm, now and then a double.
    static func blink(_ m: FamilyMember, t: Double) -> CGFloat {
        let periods = [3.7, 4.4, 3.2, 5.0, 3.5], offsets = [0.3, 1.9, 2.6, 0.9, 1.4]
        let i = m.index, period = periods[i]
        var u = (t + offsets[i]).truncatingRemainder(dividingBy: period)
        if u < 0 { u += period }
        let cycle = Int(((t + offsets[i]) / period).rounded(.down))
        let d = 0.15
        func lid(_ v: Double) -> CGFloat { v >= 0 && v < d ? CGFloat(1 - abs(v / d * 2 - 1)) : 0 }
        return max(lid(u), (cycle % 3 == 1) ? lid(u - 0.24) : 0)
    }

    /// Which dabke beat `t` is in (step 0, step 1, kick 2, STOMP 3, then again: index counts on) and how far through it.
    static func dabkeBeat(_ t: Double, beatLength: Double = dabkeBeatLength) -> (index: Int, phase: CGFloat) {
        let x = max(0, t) / beatLength
        let i = Int(x.rounded(.down))
        return (i, CGFloat(x - Double(i)))
    }

    /// How far a dabke line has travelled toward its facing side by `t`, in points: two side steps a bar, none on the
    /// kick and the stomp. Add it to the leader's x to make the line move.
    static func dabkeTravel(_ t: Double, beatLength: Double = dabkeBeatLength, scale: CGFloat = 1) -> CGFloat {
        let (i, u) = dabkeBeat(t, beatLength: beatLength)
        let bars = CGFloat(i / 4), step = i % 4
        let within: CGFloat = step == 0 ? ease(u) : (step == 1 ? 1 + ease(u) : 2)
        return (bars * 2 + within) * 2.2 * scale
    }

    // MARK: Poses

    private static func rig(_ m: FamilyMember, pose requested: FamilyPose, feet: CGPoint, t: Double, facing: CGFloat,
                            outfit: FamilyOutfit, scale: CGFloat, walking: Bool, seated: Bool?, prop: FamilyProp?,
                            beatLength: Double = dabkeBeatLength) -> Rig {
        let pose = requested == .signature ? m.signature : requested
        var p = Rig(m: m, b: build(m), outfit: outfit, x: feet.x, feet: feet.y, facing: facing < 0 ? -1 : 1, u: unit * scale)
        p.t = t
        let ph = Double(m.index) * 1.37                    // everyone breathes and glances on their own time
        p.blink = blink(m, t: t)
        if pose == .drive { p.legs = .drive } else if seated ?? pose.seated { p.legs = .seat }
        p.bob = 0.16 * S(2 * .pi * t / 3.1 + ph)
        p.look = 0.6 * S(t * 0.55 + ph)
        p.hairSwing = 0.2 * S(t * 1.3 + ph)
        p.armA = 9 + 1.2 * S(2 * .pi * t / 3.1 + ph)
        p.armB = p.armA
        var defaultProp: FamilyProp = .none

        switch pose {
        case .stand, .signature:
            break

        case .walk:
            let s = S(2 * .pi * t * 1.7)
            p.armA = 14 + 14 * s; p.armB = 14 - 14 * s
            p.look = 0.8
            p.hairSwing = S(2 * .pi * t * 1.7 - 1.1) * 0.8

        case .sit:
            p.bob = 0.12 * S(2 * .pi * t / 3.4 + ph)
            p.handA = P(-(p.b.waist + 0.4), p.hipY - 0.2); p.handB = P(3.6, p.hipY - 0.7)

        case .eat:
            // the resting hand on the table; the other brings a piece of bread up every 2.8 s, then a happy chew
            let restB = P(2.8, -tableU - 0.9)
            p.handA = P(-2.6, -tableU - 0.9)
            let u = CGFloat((t + ph * 0.3).truncatingRemainder(dividingBy: 2.8) / 2.8)
            let up: CGFloat = u < 0.18 ? ease(u / 0.18) : (u < 0.32 ? 1 : (u < 0.5 ? 1 - ease((u - 0.32) / 0.18) : 0))
            let m0 = p.mouth
            p.handB = mix(restB, P(m0.x + 1.6, m0.y + 0.9), up)
            p.face = (u > 0.3 && u < 0.75) ? .chew : .smile
            p.look = up > 0.5 ? 0 : p.look
            defaultProp = .bread

        case .carry:
            let y = p.shoulderY + 4.2
            p.propAt = P(0.7, y - 0.9)
            p.handA = P(-3.4, y); p.handB = P(4.8, y)
            p.layerA = .held; p.layerB = .held
            p.face = .happy; p.look = 0.7
            defaultProp = .platter

        case .pass:
            let k = ease(CGFloat(t / 0.6))
            let sh = p.shoulder(1)
            p.handB = mix(P(sh.x + 1.4, sh.y + 5.2), P(sh.x + p.b.armLen * 0.95, sh.y + 1.2), k)
            p.layerB = .held
            p.look = 1; p.lean = 3 * k
            defaultProp = .plate

        case .wave:
            let wv = S(2 * .pi * t * 2.3)
            p.armA = 12; p.armB = 148 + 20 * wv; p.layerB = .over
            p.face = .happy; p.look = 0
            p.bob += 0.3 * abs(S(2 * .pi * t * 1.15))
            p.hairSwing = 0.35 * wv
            let pulse = CGFloat(0.5 + 0.5 * sin(2 * .pi * t * 2.3 + 1.2))
            let h = p.hand(1)
            p.sparkle = P(h.x + 3.2, h.y - 2.0); p.sparkleSize = 1.0 + 0.8 * pulse

        case .cheer:
            let hop = abs(S(.pi * t / 0.6))
            p.lift = 1.1 * hop
            p.armA = 150 + 10 * S(2 * .pi * t / 0.6); p.armB = p.armA
            p.layerA = .over; p.layerB = .over
            p.face = .happy; p.look = 0; p.bob += 0.2 * hop
            p.hairSwing = S(t * 12) * 0.6

        case .dance:
            let (i, u) = dabkeBeat(t, beatLength: beatLength)
            let step = i % 4, su = Double(u)
            p.face = .happy; p.look = 0.5
            p.armA = 34; p.armB = 34
            p.hairSwing = S(2 * .pi * t / beatLength / 2) * 0.7
            switch step {
            case 0, 1:
                p.stride = (step == 0 ? -0.8 : 0.8) * S(.pi * su)
                p.bob += 0.9 * S(.pi * su)
                p.lean = 2
            case 2:
                p.kick = S(.pi * su)
                p.lift = 0.6 * S(.pi * su)
                p.lean = -5 * S(.pi * su)
                p.armA = 34 + 12 * S(.pi * su); p.armB = p.armA
            default:
                if u < 0.25 { p.bob = -0.7 * (1 - u / 0.25) }
                p.stomp = 1 - u
            }

        case .flex:
            let q = pow(max(0, S(2 * .pi * t / 1.4)), 2)
            for s in [CGFloat(-1), 1] {
                let sh = p.shoulder(s)
                let e = P(s * (p.b.shoulder + 2.0), sh.y - 0.6 - 0.3 * q)
                let h = P(s * (p.b.shoulder + 0.6 - 0.4 * q), sh.y - 4.9 - 0.3 * q)
                if s < 0 { p.elbowA = e; p.handA = h } else { p.elbowB = e; p.handB = h }
            }
            p.gestureA = .fist; p.gestureB = .fist
            p.layerA = .over; p.layerB = .over
            p.bicep = 0.55 + 0.45 * q
            p.bob += 0.2 * q
            p.face = q > 0.6 ? .wink : .proud; p.look = 0
            if q > 0.75 {
                let e = p.elbowB!
                p.sparkle = P(e.x + 1.2, e.y - 3.2); p.sparkleSize = 2.2 * (q - 0.75) / 0.25
            }

        case .peace:
            let c = p.headCentre
            p.handB = P(p.b.shoulder + 0.3, c.y + 2.4); p.gestureB = .peace; p.layerB = .over
            p.handA = P(-(p.b.waist + 0.9), p.hipY - 2.0)
            p.headRot = 7; p.face = .wink; p.look = 0
            p.bob += 0.1 * S(2 * .pi * t / 2.0)

        case .hug:
            let sway = S(2 * .pi * t * 0.8)
            p.handB = P(p.b.shoulder + 4.2, p.shoulderY + 1.4)
            p.handA = P(p.b.shoulder + 1.6, p.shoulderY + 3.6)
            p.face = .happy; p.look = 0; p.headRot = 8; p.lean = 4 + 1.5 * sway
            p.hairSwing = 0.3 * sway

        case .laugh:
            let shake = abs(S(2 * .pi * t * 4.5))
            p.bob += 0.35 * shake
            p.headRot = -9; p.lean = -3
            p.face = .laugh; p.look = 0
            p.handA = P(-0.4, p.hipY - 2.8)
            let slap = abs(S(2 * .pi * t * 2.25))
            p.handB = P(p.b.waist + 1.3, p.hipY + 0.8 - 1.8 * slap)
            p.laughLines = CGFloat(0.5 + 0.5 * sin(2 * .pi * t * 2.25))
            p.hairSwing = 0.3 * shake

        case .drive:
            let bump = abs(S(2 * .pi * t * 2.2)) * 0.22
            p.bob = bump
            let w = P(p.b.shoulder + 3.4, p.shoulderY + 2.0 - bump)
            p.wheel = w
            let steer = 0.3 * S(t * 1.3)
            p.handB = P(w.x + 0.3, w.y - 2.5 + steer); p.handA = P(w.x - 0.5, w.y - 1.6 - steer)
            p.layerA = .held; p.layerB = .held
            p.look = 1

        case .sleep:
            p.lying = true
            p.armA = 3; p.armB = 3                                                // arms along the sides
            p.bob = 0; p.look = 0; p.blink = 0
            p.face = .asleep
            p.headAboutCentre = true; p.headRot = -76
            p.hairSwing = -0.9

        case .yawn:
            let u = (t + ph * 0.2).truncatingRemainder(dividingBy: 4.2)
            let k = (u > 0.3 && u < 2.5) ? S(.pi * (u - 0.3) / 2.2) : 0
            p.armB = 14 + 150 * k; p.layerB = .over
            let cover = min(1, k * 1.7)
            p.handA = mix(P(-p.b.shoulder - 0.2, p.shoulderY + p.b.armLen * 0.95), P(-0.2, p.mouth.y + 0.3), ease(cover))
            p.layerA = cover > 0.5 ? .over : .normal
            p.face = k > 0.2 ? .yawn : .sleepy
            p.headRot = -4 * k; p.bob += 0.5 * k
            p.look = 0

        case .hairFlip:
            let u = CGFloat((t + ph * 0.1).truncatingRemainder(dividingBy: 2.4) / 2.4)
            let c = p.headCentre
            let sweep = ease(u / 0.38)
            let rest = p.hand(1)
            if u < 0.55 {
                let back = ease((u - 0.38) / 0.17)
                let peak = m.isMan ? P(2.8, c.y - 5.0) : P(3.2, c.y - 6.4)     // the men run a hand through it
                p.handB = u < 0.38 ? mix(P(p.b.shoulder + 0.6, p.shoulderY + 2.2), peak, sweep) : mix(peak, rest, back)
            }
            p.layerB = .over
            // the hair goes up with the hand and comes down bouncing
            let fly = u < 0.38 ? sweep : max(0, 1 - (u - 0.38) / 0.30)
            let bounce = u > 0.38 && u < 0.9 ? 0.25 * S(Double(u - 0.38) * 30) * (1 - (u - 0.38) / 0.52) : 0
            p.hairFlip = m == .yasso ? fly + bounce : 0
            p.hairSwing = m == .loulou ? 1.4 * fly - 0.3 : p.hairSwing
            p.headRot = -6 * fly
            p.face = u > 0.3 && u < 0.85 ? .wink : .happy; p.look = 0
            if u > 0.3 && u < 0.7 {
                let k = 1 - abs((u - 0.5) / 0.2)
                p.sparkle = P(c.x + 7.2, c.y - 4.6); p.sparkleSize = 1.8 * k
            }

        case .garden:
            // standing at the raised bed; the scene sends the busy hand down to the plants (reach-clamped like
            // the watering can), this just sets the mood and a little forward lean while he looks down at it
            p.lean = 3 + 1 * S(2 * .pi * t / 1.8)
            p.face = .smile; p.look = -0.6
            defaultProp = .shears

        case .fixHair:
            let u = (t + ph * 0.1).truncatingRemainder(dividingBy: 2.6)
            let c = p.headCentre
            p.look = 0
            if u < 1.8 {
                let v = u / 1.8
                let st = CGFloat((v * 2).truncatingRemainder(dividingBy: 1))
                switch m {
                case .loulou:
                    // the doctor's own hair fix: a hand smooths over the crown, the other tugs the ponytail
                    let th = (25 + 130 * ease(st)) * .pi / 180
                    p.handB = P(5.6 * cos(th), c.y - 5.8 * sin(th))
                    p.handA = P(-6.6, c.y + 2.9 + 0.8 * S(2 * .pi * v * 2))
                    p.hairSwing = 0.6 * S(2 * .pi * v * 2)
                case .baba, .ahmad:
                    // a hand back over the hair, front to back
                    let th = (30 + 120 * ease(st)) * .pi / 180
                    p.handB = P(5.4 * cos(th), c.y - 5.0 * sin(th))
                case .mama:
                    // tucks her hair behind her ear
                    let k = ease(st)
                    p.handB = P(4.9 + 0.5 * k, c.y + 1.6 - 2.6 * k)
                    p.hairSwing = -0.4 * k
                case .yasso:
                    // fluffs her curls up from below, both hands
                    let k = S(.pi * Double(st))
                    p.handB = P(6.8, c.y + 4.4 - 2.0 * k); p.handA = P(-6.8, c.y + 4.4 - 2.0 * k)
                    p.hairFlip = 0.25 * k
                }
                p.layerA = .over; p.layerB = .over
                p.face = .smile
            } else {
                p.face = .happy
                p.hairSwing = 0.3 * S(t * 6) * max(0, 1 - CGFloat(u - 1.8) / 0.6)
                let pulse = CGFloat(0.5 + 0.5 * sin(t * 9))
                p.sparkle = P(c.x + 6.6, c.y - 4.8); p.sparkleSize = 1.0 + 0.7 * pulse
            }
        }

        // walking under any standing pose (the walk itself, or carrying a dish in, waving on the way...)
        if (walking || pose == .walk) && p.legs == .stand && !p.lying {
            let s = S(2 * .pi * t * 1.7)
            p.stride = s
            p.bob += 0.45 * abs(s)
            p.lean += pose == .walk ? 2.5 + 1.0 * s : 1.0 + 0.6 * s
        }
        p.prop = prop ?? defaultProp
        if p.prop != .none && p.propAt == nil {
            // anything else is held in the front hand
            p.layerB = p.layerB == .over ? .over : .held
        }
        return p
    }

    // MARK: Drawing one person

    /// Draws one member of the family. Top-down, the soles at `feet`. `walking` puts walking legs under any standing pose;
    /// `seated` overrides whether the pose sits; `prop` overrides what is carried (nil: the pose's own); `frontHand` /
    /// `backHand` send that hand to a point in the scene (an arm round a shoulder, a hand to hold) as far as the arm reaches.
    static func draw(_ m: FamilyMember, pose: FamilyPose, feet: CGPoint, t: Double, facing: CGFloat = 1,
                     outfit: FamilyOutfit = .everyday, scale: CGFloat = 1, walking: Bool = false, seated: Bool? = nil,
                     prop: FamilyProp? = nil, frontHand: CGPoint? = nil, backHand: CGPoint? = nil) {
        var r = rig(m, pose: pose, feet: feet, t: t, facing: facing, outfit: outfit, scale: scale, walking: walking, seated: seated, prop: prop)
        if let h = frontHand { r.handB = r.unplace(h); r.elbowB = nil; r.reachB = true }
        if let h = backHand { r.handA = r.unplace(h); r.elbowA = nil; r.reachA = true }
        render(r)
    }

    private static func render(_ p: Rig) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let L = looks[p.m]!, C = clothes(p.m, p.outfit)
        g.saveGState()
        defer { g.restoreGState() }

        // the shadow stays flat on the floor, smaller in a hop
        if !p.lying {
            let w = (p.legs == .stand ? p.b.waist * 1.25 : p.b.waist * 1.9) * (1 - min(0.35, p.lift * 0.12)) * p.u
            let cx = p.x + (p.legs == .stand ? 0 : (p.legs == .drive ? 3.5 : 2.4) * p.u * p.facing)
            shadowColor.setFill()
            NSBezierPath(ovalIn: NSRect(x: cx - w, y: p.feet - 0.9 * p.u, width: 2 * w, height: 2.0 * p.u)).fill()
        }
        if p.lying {
            // lying on a mattress whose top is at `feet`: nothing goes through it (her hair spreads on the pillow)
            g.clip(to: CGRect(x: p.x - 60 * p.u, y: p.feet - 40 * p.u, width: 120 * p.u, height: 40 * p.u + 0.25 * p.u))
        }
        g.concatenate(p.transform)

        func onHead(_ body: () -> Void) {
            g.saveGState(); g.concatenate(p.headTransform); body(); g.restoreGState()
        }
        let c = p.headCentre

        // 1. hair that hangs down her back, behind everything
        onHead { hairBehindBody(p, c, L) }
        // 2. legs, then the trousers' seat
        drawLegs(p, C)
        // 3. the top
        drawTorso(p, C, L)
        // 4. arms (hands that hold something, or go up by the head, come later)
        for s in [CGFloat(-1), 1] { drawArm(p, s, C, L) }
        for s in [CGFloat(-1), 1] where (s < 0 ? p.layerA : p.layerB) == .normal { drawHand(p, s, L) }
        // 5. hair that falls over the shoulders, then the head
        onHead {
            hairBehindHead(p, c, L)
            drawHead(p, c, L)
        }
        // 6. what is carried, and the hands that hold it
        if let w = p.wheel { drawWheel(w) }
        if p.prop != .none { drawProp(p.prop, figure: propPoint(p), t: p.t, holder: p) }
        for s in [CGFloat(-1), 1] where (s < 0 ? p.layerA : p.layerB) == .held { drawHand(p, s, L) }
        for s in [CGFloat(-1), 1] where (s < 0 ? p.layerA : p.layerB) == .over { drawHand(p, s, L) }
        if p.prop == .bread { drawProp(.bread, figure: propPoint(p), t: p.t, holder: p) }
        // 7. the extras
        if let sp = p.sparkle { sparkle(sp, p.sparkleSize) }
        if p.laughLines > 0 { drawLaughLines(p, c) }
        if p.stomp > 0 { drawDust(p) }
    }

    private static func propPoint(_ p: Rig) -> CGPoint {
        if let at = p.propAt { return at }
        let h = p.hand(1)
        switch p.prop {
        case .bread:  return P(h.x + 0.6, h.y - 1.0)
        case .mandil: return h
        case .phone:  return P(h.x, h.y - 1.6)
        default:      return P(h.x + 0.4, h.y - 1.2)
        }
    }

    // MARK: Legs

    private static func drawLegs(_ p: Rig, _ C: Clothes) {
        let b = p.b
        func shoe(_ f: CGPoint, back: Bool) {
            let w: CGFloat = p.m.isMan ? 4.1 : 3.7
            let r = NSRect(x: f.x - w / 2 + 0.6, y: f.y - 0.3, width: w, height: 2.15)
            if C.slippers {
                solid(NSBezierPath(roundedRect: r.insetBy(dx: -0.2, dy: 0.05), xRadius: 1.0, yRadius: 1.0), back ? C.shoeDark : C.shoe, C.shoeDark, line: 0.55)
                white.withAlphaComponent(0.45).setFill()
                NSBezierPath(ovalIn: NSRect(x: r.minX + 0.6, y: r.minY + 0.1, width: w * 0.5, height: 0.8)).fill()
            } else {
                solid(NSBezierPath(ovalIn: r), back ? C.shoeDark : C.shoe, C.shoeDark, line: 0.55)
                if C.shoe == white {                                     // sneakers: a coloured stripe
                    let accent = p.m == .yasso ? rgb(1, 0.55, 0.70) : (p.m == .loulou ? DoctorArt.scrunchie : rgb(0.30, 0.32, 0.40))
                    accent.setStroke()
                    let s = NSBezierPath(); s.move(to: P(r.minX + 1.0, r.midY + 0.1)); s.line(to: P(r.maxX - 1.2, r.midY - 0.2))
                    s.lineWidth = 0.45; s.lineCapStyle = .round; s.stroke()
                }
            }
        }
        func leg(_ pts: [CGPoint], back: Bool) {
            let fill = back ? C.legsDark : C.legs
            if C.legPattern == .none { limb(pts, width: b.legW, fill: fill) }
            else { printedLimb(pts, width: b.legW, fill: fill, pattern: C.legPattern, mark: C.mark) }
        }
        let hy = p.hipY
        switch p.legs {
        case .stand:
            for s in [CGFloat(-1), 1] {
                let phase = s < 0 ? p.stride : -p.stride
                var foot = P(s * b.hipX + 1.4 * phase, -1.75 - 1.3 * max(0, phase))
                if s > 0 && p.kick > 0 { foot = mix(foot, P(b.hipX + 4.8, -1.75 - 3.4), p.kick) }
                let hip = P(s * b.hipX, hy + 0.9)
                leg([hip, foot], back: s < 0)
                shoe(foot, back: s < 0)
            }
        case .seat, .drive:
            let drive = p.legs == .drive
            for s in [CGFloat(-1), 1] {
                let hip = P(s * b.hipX * 0.5, hy + 0.5)
                let knee = drive ? P(5.4 + 0.4 * s, hy - 0.9) : P(4.4 + 0.5 * s, hy + 0.2)
                let foot = drive ? P(7.6 + 0.4 * s, -1.9) : P(5.0 + 0.5 * s, -1.75)
                leg([hip, knee, foot], back: s < 0)
                shoe(foot, back: s < 0)
            }
        }
        // the trousers' seat over the tops of the legs
        let seat = NSBezierPath(roundedRect: NSRect(x: -b.waist + 0.25, y: hy - 1.2, width: 2 * b.waist - 0.5, height: 2.9), xRadius: 1.3, yRadius: 1.3)
        if C.legPattern == .none { solid(seat, C.legs, C.legsDark, line: 0.55) }
        else {
            solid(seat, C.legs, line: 0.55)
            NSGraphicsContext.saveGraphicsState(); seat.addClip()
            printPattern(C.legPattern, in: seat.bounds, mark: C.mark)
            NSGraphicsContext.restoreGraphicsState()
            ink.setStroke(); seat.lineWidth = 0.55; seat.stroke()
        }
    }

    // MARK: The top

    private static func torsoPath(_ p: Rig, hem: CGFloat) -> NSBezierPath {
        let w0 = p.b.shoulder, w1 = p.b.waist + (p.m == .mama && p.outfit == .everyday ? 0.4 : 0), top = p.top
        let r: CGFloat = 2.3
        let t = NSBezierPath()
        t.move(to: P(-w1, hem - 0.8))
        t.line(to: P(-w0, top + r))
        t.curve(to: P(-w0 + r, top), controlPoint1: P(-w0, top + r * 0.45), controlPoint2: P(-w0 + r * 0.45, top))
        t.line(to: P(w0 - r, top))
        t.curve(to: P(w0, top + r), controlPoint1: P(w0 - r * 0.45, top), controlPoint2: P(w0, top + r * 0.45))
        t.line(to: P(w1, hem - 0.8))
        t.curve(to: P(w1 - 0.8, hem), controlPoint1: P(w1, hem - 0.35), controlPoint2: P(w1 - 0.35, hem))
        t.line(to: P(-w1 + 0.8, hem))
        t.curve(to: P(-w1, hem - 0.8), controlPoint1: P(-w1 + 0.35, hem), controlPoint2: P(-w1, hem - 0.35))
        t.close()
        return t
    }

    private static func drawTorso(_ p: Rig, _ C: Clothes, _ L: Look) {
        let top = p.top
        let hem = p.hipY + C.hem - p.bob * 0.5
        let shirt = torsoPath(p, hem: hem)
        gradient(shirt, C.top, C.topDark)
        if C.pattern != .none {
            NSGraphicsContext.saveGraphicsState(); shirt.addClip()
            printPattern(C.pattern, in: shirt.bounds, mark: C.pattern == .ribs ? ink : C.mark)
            NSGraphicsContext.restoreGraphicsState()
        }
        // details inside the shirt
        NSGraphicsContext.saveGraphicsState(); shirt.addClip()
        switch (p.m, p.outfit) {
        case (.ahmad, _):
            // a fitted tee: the chest, a shadow under it
            C.topDark.withAlphaComponent(0.9).setStroke()
            for s in [CGFloat(-1), 1] {
                let pec = NSBezierPath()
                pec.move(to: P(s * 4.4, top + 3.6)); pec.curve(to: P(s * 0.4, top + 4.3), controlPoint1: P(s * 3.4, top + 4.6), controlPoint2: P(s * 1.6, top + 4.6))
                pec.lineWidth = 0.45; pec.lineCapStyle = .round; pec.stroke()
            }
        case (.loulou, .everyday):
            // the sweater's ribbed hem and two soft cables
            C.trim.setFill()
            NSRect(x: -8, y: hem - 1.3, width: 16, height: 1.3).fill()
            C.topDark.withAlphaComponent(0.6).setStroke()
            for x in stride(from: CGFloat(-5), through: 5, by: 0.9) {
                let l = NSBezierPath(); l.move(to: P(x, hem - 1.2)); l.line(to: P(x, hem)); l.lineWidth = 0.28; l.stroke()
            }
            white.withAlphaComponent(0.35).setStroke()
            for s in [CGFloat(-1), 1] {
                let cable = NSBezierPath(); cable.move(to: P(s * 2.2, top + 2.0))
                var y = top + 2.0
                while y < hem - 1.6 { cable.curve(to: P(s * 2.2, y + 1.4), controlPoint1: P(s * 2.2 + 0.7, y + 0.4), controlPoint2: P(s * 2.2 - 0.7, y + 1.0)); y += 1.4 }
                cable.lineWidth = 0.4; cable.stroke()
            }
        case (.yasso, .everyday):
            C.topDark.withAlphaComponent(0.35).setStroke()
            for y in stride(from: top + 2.2, through: hem - 0.5, by: 1.0) {
                let l = NSBezierPath(); l.move(to: P(-8, y)); l.line(to: P(8, y)); l.lineWidth = 0.25; l.stroke()
            }
        default: break
        }
        if C.collar || (p.m == .baba && p.outfit == .everyday) {
            // a button placket (shirts and button-up pajamas)
            let edge = C.pattern == .none ? C.topDark : C.trim
            edge.setStroke()
            let pl = NSBezierPath(); pl.move(to: P(0.25, top + 1.8)); pl.line(to: P(0.25, hem)); pl.lineWidth = 0.4; pl.stroke()
            let btn = C.pattern == .none ? white.withAlphaComponent(0.9) : C.trim
            btn.setFill()
            for y in stride(from: top + 3.2, to: hem - 0.6, by: 2.0) { dot(P(-0.45, y), 0.32).fill() }
        }
        if p.m == .baba && p.outfit == .everyday {
            C.topDark.setStroke()
            let pocket = NSBezierPath(roundedRect: NSRect(x: -3.9, y: top + 3.5, width: 2.4, height: 2.2), xRadius: 0.4, yRadius: 0.4)
            pocket.lineWidth = 0.4; pocket.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        ink.setStroke(); shirt.lineWidth = 0.6; shirt.lineJoinStyle = .round; shirt.stroke()

        if C.belt {
            let y = p.hipY - 1.0 - p.bob * 0.5
            let belt = NSBezierPath(roundedRect: NSRect(x: -p.b.waist + 0.1, y: y, width: 2 * p.b.waist - 0.2, height: 1.0), xRadius: 0.4, yRadius: 0.4)
            solid(belt, rgb(0.50, 0.30, 0.18), rgb(0.36, 0.20, 0.12), line: 0.45)
            solid(NSBezierPath(roundedRect: NSRect(x: -0.8, y: y + 0.05, width: 1.6, height: 0.9), xRadius: 0.25, yRadius: 0.25), gold, goldDark, line: 0.35)
        }

        // the neckline
        switch (p.m, C.collar) {
        case (_, true):
            let open = NSBezierPath()
            open.move(to: P(-1.8, top)); open.line(to: P(1.8, top)); open.line(to: P(0, top + 2.4)); open.close()
            solid(open, L.skin, line: 0.5)
            for s in [CGFloat(-1), 1] {
                let flap = NSBezierPath()
                flap.move(to: P(s * 0.3, top + 2.3)); flap.line(to: P(s * 2.9, top - 0.1)); flap.line(to: P(s * 1.5, top + 2.9)); flap.close()
                solid(flap, C.pattern == .none ? C.trim : C.top, line: 0.45)
                if p.outfit == .pajamas {
                    C.trim.setStroke(); flap.lineWidth = 0.35; flap.stroke()
                }
            }
        case (.mama, false):
            let scoop = NSBezierPath()
            scoop.move(to: P(-2.5, top - 0.1))
            scoop.curve(to: P(2.5, top - 0.1), controlPoint1: P(-2.1, top + 2.6), controlPoint2: P(2.1, top + 2.6))
            scoop.close()
            solid(scoop, L.skin, line: 0.5)
            // a thin gold chain and a little pendant
            gold.setStroke()
            let chain = NSBezierPath(); chain.move(to: P(-1.7, top + 0.2))
            chain.curve(to: P(1.7, top + 0.2), controlPoint1: P(-1.2, top + 1.9), controlPoint2: P(1.2, top + 1.9))
            chain.lineWidth = 0.3; chain.stroke()
            solid(dot(P(0, top + 1.75), 0.42), gold, goldDark, line: 0.25)
        default:
            let crew = NSBezierPath()
            crew.move(to: P(-1.9, top - 0.1))
            crew.curve(to: P(1.9, top - 0.1), controlPoint1: P(-1.5, top + 1.6), controlPoint2: P(1.5, top + 1.6))
            crew.close()
            solid(crew, L.skin, line: 0.45)
            C.trim.setStroke()
            let band = NSBezierPath(); band.move(to: P(-2.05, top + 0.05))
            band.curve(to: P(2.05, top + 0.05), controlPoint1: P(-1.6, top + 1.85), controlPoint2: P(1.6, top + 1.85))
            band.lineWidth = 0.5; band.stroke()
        }
    }

    // MARK: Arms and hands

    private static func armPoints(_ p: Rig, _ s: CGFloat) -> [CGPoint] {
        var pts = [p.shoulder(s)]
        if let e = p.elbow(s) { pts.append(e) }
        pts.append(p.hand(s))
        return pts
    }

    private static func drawArm(_ p: Rig, _ s: CGFloat, _ C: Clothes, _ L: Look) {
        let pts = armPoints(p, s)
        let w = p.b.armW
        let sleeveFill = s < 0 ? C.topDark : C.top
        if C.sleeve >= 0.99 {
            if C.pattern == .none || C.pattern == .ribs { limb(pts, width: w, fill: sleeveFill) }
            else { printedLimb(pts, width: w, fill: sleeveFill, pattern: C.pattern, mark: C.mark) }
            // the cuff
            let n = pts.count, a = pts[n - 2], h = pts[n - 1]
            let d = max(0.01, hypot(h.x - a.x, h.y - a.y))
            let cuff = [P(h.x - (h.x - a.x) / d * 1.5, h.y - (h.y - a.y) / d * 1.5), P(h.x - (h.x - a.x) / d * 0.6, h.y - (h.y - a.y) / d * 0.6)]
            C.trim.setStroke()
            let cp = polyline(cuff); cp.lineWidth = w - 0.1; cp.lineCapStyle = .butt; cp.stroke()
            return
        }
        // bare forearm (and a bicep when flexing), the sleeve over the top
        let arm = polyline(pts)
        var bulge: (CGPoint, CGFloat)? = nil
        if p.bicep > 0, pts.count == 3 {
            let sh = pts[0], e = pts[1]
            let mid = mix(sh, e, 0.62)
            let d = max(0.01, hypot(e.x - sh.x, e.y - sh.y))
            var n = P(-(e.y - sh.y) / d, (e.x - sh.x) / d)
            if n.y > 0 { n = P(-n.x, -n.y) }
            let r = w * 0.42 + p.bicep * (p.m == .ahmad ? 0.95 : 0.45)
            bulge = (P(mid.x + n.x * w * 0.38, mid.y + n.y * w * 0.38), r)
        }
        ink.setStroke(); arm.lineWidth = w + 1.1; arm.stroke()
        if let (bc, br) = bulge { ink.setFill(); dot(bc, br + 0.55).fill() }
        L.skin.setStroke(); arm.lineWidth = w; arm.stroke()
        if let (bc, br) = bulge {
            L.skin.setFill(); dot(bc, br).fill()
            white.withAlphaComponent(0.3).setFill(); dot(P(bc.x - 0.3 * br, bc.y - 0.35 * br), br * 0.35).fill()
        }
        let sleeve = partial(pts, C.sleeve)
        limb(sleeve, width: w + 0.55, fill: sleeveFill)
        if C.sleeve > 0.7 {
            // rolled up: a band at the end
            let n = sleeve.count, a = sleeve[n - 2], h = sleeve[n - 1]
            let d = max(0.01, hypot(h.x - a.x, h.y - a.y))
            let band = polyline([P(h.x - (h.x - a.x) / d * 0.9, h.y - (h.y - a.y) / d * 0.9), h])
            C.trim.setStroke(); band.lineWidth = w + 0.3; band.lineCapStyle = .round; band.stroke()
        }
    }

    private static func drawHand(_ p: Rig, _ s: CGFloat, _ L: Look) {
        let h = p.hand(s)
        let gesture = s < 0 ? p.gestureA : p.gestureB
        let r: CGFloat = p.m.isMan ? 1.5 : 1.38
        switch gesture {
        case .peace:
            for a in [CGFloat(-0.32), 0.18] {
                let f = NSBezierPath(roundedRect: NSRect(x: -0.55, y: -3.1, width: 1.1, height: 2.8), xRadius: 0.55, yRadius: 0.55)
                f.transform(using: AffineTransform(rotationByRadians: a))
                f.transform(using: AffineTransform(translationByX: h.x, byY: h.y))
                solid(f, L.skin, line: 0.5)
            }
        case .thumb:
            let f = NSBezierPath(roundedRect: NSRect(x: h.x - 0.75, y: h.y - 3.3, width: 1.5, height: 2.6), xRadius: 0.55, yRadius: 0.55)
            solid(f, L.skin, line: 0.5)
        default: break
        }
        solid(dot(h, gesture == .fist ? r + 0.15 : r), L.skin, line: 0.55)
        if gesture == .fist {
            L.skinDark.setStroke()
            let k = NSBezierPath(); k.move(to: P(h.x - 0.7, h.y - 0.4)); k.line(to: P(h.x + 0.7, h.y - 0.4)); k.lineWidth = 0.3; k.stroke()
        }
    }

    // MARK: Hair

    /// The part of the hair that hangs behind the shoulders (drawn first).
    private static func hairBehindBody(_ p: Rig, _ c: CGPoint, _ L: Look) {
        switch p.m {
        case .mama:
            let sw = p.hairSwing * 0.5
            let back = NSBezierPath()
            back.move(to: P(-5.4, c.y - 3.0))
            back.curve(to: P(-6.1 + sw, c.y + 8.9), controlPoint1: P(-6.4, c.y - 0.5), controlPoint2: P(-6.3, c.y + 5.0))
            back.curve(to: P(6.1 + sw, c.y + 8.9), controlPoint1: P(-3.0, c.y + 9.6), controlPoint2: P(3.0, c.y + 9.6))
            back.curve(to: P(5.4, c.y - 3.0), controlPoint1: P(6.3, c.y + 5.0), controlPoint2: P(6.4, c.y - 0.5))
            back.close()
            solid(back, L.hairTop, L.hairBot, line: 0.6)
        case .yasso:
            let cs = yassoCloud(p, c)
            curls(cs, L.hairTop, L.hairBot)
            curlShine(cs, L.hairShine.withAlphaComponent(0.55), every: 1)
        default: break
        }
    }

    /// Yasso's curls: a big round cloud about the head, cascading down her back. hairFlip lifts the front side.
    private static func yassoCloud(_ p: Rig, _ c: CGPoint) -> [(CGPoint, CGFloat)] {
        var cs: [(CGPoint, CGFloat)] = []
        for k in 0...10 {
            let phi = (-105 + 21 * Double(k)) * .pi / 180
            cs.append((P(c.x + S(phi) * 5.6, c.y - CGFloat(cos(phi)) * 3.45 + 0.2), 1.85 + 0.5 * abs(S(phi))))
        }
        for s in [CGFloat(-1), 1] {
            cs.append((P(s * 6.2, c.y + 3.2), 2.25))
            cs.append((P(s * 6.5, c.y + 5.6), 2.15))
            cs.append((P(s * 6.1, c.y + 8.0), 1.95))
            cs.append((P(s * 4.9, c.y + 9.8), 1.65))
            cs.append((P(s * 3.0, c.y + 8.8), 1.9))
        }
        cs.append((P(0, c.y + 9.0), 1.9))
        return cs.map { (q, r) in
            let depth = min(1, max(0, (q.y - c.y + 3) / 12))
            var x = q.x + p.hairSwing * 0.7 * depth
            var y = q.y
            if q.x > 1.0 && p.hairFlip > 0 {
                x += p.hairFlip * 1.6 * depth
                y -= p.hairFlip * 3.4 * depth
            }
            if q.x < -1.0 && p.hairFlip > 0 { x -= p.hairFlip * 0.5 * depth }
            return (P(x, y), r)
        }
    }

    /// The hair that falls over the shoulders, in front of the top (drawn just before the head).
    private static func hairBehindHead(_ p: Rig, _ c: CGPoint, _ L: Look) {
        switch p.m {
        case .loulou:
            // the doctor's own: long locks down both sides, the ponytail behind on the back side
            for s in [CGFloat(-1), 1] {
                let lock = NSBezierPath()
                lock.move(to: P(s * 4.3, c.y - 2.2))
                lock.curve(to: P(s * 5.7, c.y + 5.8), controlPoint1: P(s * 6.4, c.y - 0.6), controlPoint2: P(s * 6.6, c.y + 3.3))
                lock.curve(to: P(s * 3.4, c.y + 5.6), controlPoint1: P(s * 5.2, c.y + 6.9), controlPoint2: P(s * 3.8, c.y + 6.6))
                lock.close()
                solid(lock, L.hairTop, L.hairBot, line: 0.6)
            }
            let base = P(-4.4, c.y - 1.9)
            let ang = (22 + 24 * p.hairSwing) * .pi / 180
            let len: CGFloat = 7.8
            let dir = P(-sin(ang), cos(ang)), nrm = P(-dir.y, dir.x)
            func Q(_ along: CGFloat, _ across: CGFloat) -> CGPoint {
                P(base.x + dir.x * along + nrm.x * across, base.y + dir.y * along + nrm.y * across)
            }
            let tail = NSBezierPath()
            tail.move(to: Q(0, -1.2))
            tail.curve(to: Q(len, 0), controlPoint1: Q(len * 0.35, -2.9), controlPoint2: Q(len * 0.8, -1.9))
            tail.curve(to: Q(0, 1.2), controlPoint1: Q(len * 0.8, 1.9), controlPoint2: Q(len * 0.35, 2.9))
            tail.close()
            solid(tail, L.hairTop, L.hairBot, line: 0.6)
            white.withAlphaComponent(0.28).setStroke()
            let strand = NSBezierPath(); strand.move(to: Q(1.2, -0.7)); strand.curve(to: Q(len * 0.75, -0.4), controlPoint1: Q(len * 0.3, -1.6), controlPoint2: Q(len * 0.6, -1.2))
            strand.lineWidth = 0.5; strand.lineCapStyle = .round; strand.stroke()
        case .mama:
            // straight locks framing the face, over the shoulders
            for s in [CGFloat(-1), 1] {
                let sw = p.hairSwing * 0.4
                let lock = NSBezierPath()
                lock.move(to: P(s * 4.4, c.y - 2.4))
                lock.curve(to: P(s * 6.0 + sw, c.y + 8.2), controlPoint1: P(s * 6.3, c.y - 0.6), controlPoint2: P(s * 6.2, c.y + 4.4))
                lock.line(to: P(s * 3.7 + sw, c.y + 7.8))
                lock.curve(to: P(s * 3.9, c.y + 1.5), controlPoint1: P(s * 3.8, c.y + 5.6), controlPoint2: P(s * 3.7, c.y + 3.0))
                lock.close()
                solid(lock, L.hairTop, L.hairBot, line: 0.6)
                L.hairShine.withAlphaComponent(0.45).setStroke()
                let shine = NSBezierPath(); shine.move(to: P(s * 5.2, c.y + 1.0)); shine.curve(to: P(s * 5.2 + sw, c.y + 6.4), controlPoint1: P(s * 5.5, c.y + 3.0), controlPoint2: P(s * 5.4, c.y + 5.0))
                shine.lineWidth = 0.4; shine.lineCapStyle = .round; shine.stroke()
            }
        case .yasso:
            // a few curls fall over the shoulders
            var cs: [(CGPoint, CGFloat)] = []
            for s in [CGFloat(-1), 1] {
                let lift: CGFloat = s > 0 ? p.hairFlip * 2.4 : 0
                cs.append((P(s * 5.1 + (s > 0 ? p.hairFlip : 0), c.y + 5.0 - lift), 1.45))
                cs.append((P(s * 5.5 + (s > 0 ? p.hairFlip * 1.4 : 0), c.y + 7.1 - lift * 1.2), 1.3))
            }
            curls(cs, L.hairTop, L.hairBot)
            curlShine(cs, L.hairShine.withAlphaComponent(0.55))
        default: break
        }
    }

    // MARK: The head

    private static func drawHead(_ p: Rig, _ c: CGPoint, _ L: Look) {
        // ears (short hair shows them)
        if p.m.isMan {
            for s in [CGFloat(-1), 1] {
                solid(oval(P(s * 4.95, c.y + 0.5), 0.95, 1.25), L.skin, L.skinDark, line: 0.5)
                L.skinDark.setStroke()
                let e = NSBezierPath(); e.move(to: P(s * 5.1, c.y - 0.1)); e.curve(to: P(s * 5.0, c.y + 1.1), controlPoint1: P(s * 5.5, c.y + 0.2), controlPoint2: P(s * 5.4, c.y + 0.9))
                e.lineWidth = 0.3; e.stroke()
            }
        }
        if p.m == .yasso {
            // little gold hoops
            gold.setStroke()
            for s in [CGFloat(-1), 1] {
                let hoop = dot(P(s * 4.85, c.y + 3.0), 0.62); hoop.lineWidth = 0.32; hoop.stroke()
            }
        }
        let head = oval(c, headRx, headRy)
        gradient(head, L.skin, L.skinDark)
        // hair inside the head: fringes and hairlines
        NSGraphicsContext.saveGraphicsState()
        head.addClip()
        hairInsideHead(p, c, L)
        NSGraphicsContext.restoreGraphicsState()
        ink.setStroke(); head.lineWidth = 0.65; head.stroke()
        if p.m == .ahmad { drawBeard(c, L) }
        drawFace(p, c, L)
        hairOverHead(p, c, L)
    }

    private static func hairInsideHead(_ p: Rig, _ c: CGPoint, _ L: Look) {
        switch p.m {
        case .loulou:
            // the doctor's side-swept fringe
            let fringe = NSBezierPath()
            fringe.move(to: P(-5.7, c.y + 2.3))
            fringe.curve(to: P(-0.9, c.y - 2.6), controlPoint1: P(-5.3, c.y - 1.0), controlPoint2: P(-3.1, c.y - 3.0))
            fringe.curve(to: P(5.7, c.y + 1.5), controlPoint1: P(1.6, c.y - 2.4), controlPoint2: P(4.7, c.y - 0.5))
            let hairline = fringe.copy() as! NSBezierPath
            fringe.line(to: P(5.7, c.y - 6)); fringe.line(to: P(-5.7, c.y - 6)); fringe.close()
            gradient(fringe, L.hairTop, L.hairBot)
            rgb(0.22, 0.12, 0.08, 0.8).setStroke(); hairline.lineWidth = 0.7; hairline.stroke()
            white.withAlphaComponent(0.30).setFill()
            NSBezierPath(ovalIn: NSRect(x: -3.5, y: c.y - 4.3, width: 3.5, height: 1.0)).fill()
        case .mama:
            let fringe = NSBezierPath()
            fringe.move(to: P(-5.7, c.y + 2.8))
            fringe.curve(to: P(-1.3, c.y - 3.0), controlPoint1: P(-5.3, c.y - 0.6), controlPoint2: P(-3.4, c.y - 2.9))
            fringe.curve(to: P(5.7, c.y + 2.8), controlPoint1: P(1.5, c.y - 3.3), controlPoint2: P(5.1, c.y - 1.0))
            let hairline = fringe.copy() as! NSBezierPath
            fringe.line(to: P(5.7, c.y - 6)); fringe.line(to: P(-5.7, c.y - 6)); fringe.close()
            gradient(fringe, L.hairTop, L.hairBot)
            rgb(0.05, 0.03, 0.03, 0.8).setStroke(); hairline.lineWidth = 0.7; hairline.stroke()
            L.hairShine.withAlphaComponent(0.5).setStroke()
            let part = NSBezierPath(); part.move(to: P(-1.3, c.y - 3.0)); part.line(to: P(-1.0, c.y - 4.8)); part.lineWidth = 0.35; part.stroke()
            white.withAlphaComponent(0.22).setFill()
            NSBezierPath(ovalIn: NSRect(x: 0.4, y: c.y - 4.3, width: 3.2, height: 0.9)).fill()
        case .yasso:
            // a fringe of curls
            let f = NSBezierPath()
            f.move(to: P(-6.0, c.y - 6)); f.line(to: P(-6.0, c.y + 1.6))
            var prev = P(-6.0, c.y + 1.6)
            for i in 0...6 {
                let x = -5.4 + CGFloat(i) * 1.8
                let q = P(x, c.y - 2.4 + 0.10 * x * x)
                f.curve(to: q, controlPoint1: P(prev.x + 0.3, prev.y + 1.2), controlPoint2: P(q.x - 0.3, q.y + 1.2))
                prev = q
            }
            f.curve(to: P(6.0, c.y + 1.6), controlPoint1: P(prev.x + 0.3, prev.y + 1.2), controlPoint2: P(5.8, c.y + 2.4))
            f.line(to: P(6.0, c.y - 6)); f.close()
            gradient(f, L.hairTop, L.hairBot)
            rgb(0.25, 0.13, 0.07, 0.75).setStroke(); f.lineWidth = 0.55; f.stroke()
        case .ahmad:
            // short sides
            for s in [CGFloat(-1), 1] {
                let side = NSBezierPath()
                side.move(to: P(s * 3.6, c.y - 3.0)); side.line(to: P(s * 6, c.y - 3.0)); side.line(to: P(s * 6, c.y + 0.4))
                side.line(to: P(s * 4.4, c.y + 0.2)); side.curve(to: P(s * 3.6, c.y - 3.0), controlPoint1: P(s * 4.0, c.y - 0.8), controlPoint2: P(s * 3.6, c.y - 2.0))
                side.close()
                L.hairBot.setFill(); side.fill()
            }
        default: break
        }
    }

    private static func hairOverHead(_ p: Rig, _ c: CGPoint, _ L: Look) {
        switch p.m {
        case .loulou:
            solid(dot(P(-4.6, c.y - 1.9), 1.15), DoctorArt.scrunchie, line: 0.5)      // the mint hair tie
        case .baba:
            // very short and wavy: a close cap with a wavy edge
            let cap = NSBezierPath()
            let n = 26
            for i in 0...n {
                let th = Double.pi + 0.13 + (Double.pi - 0.26) * Double(i) / Double(n)
                let wv = 0.2 * CGFloat(sin(th * 9))
                let q = P(c.x + CGFloat(cos(th)) * (5.2 + wv), c.y + CGFloat(sin(th)) * (5.05 + wv))
                if i == 0 { cap.move(to: q) } else { cap.line(to: q) }
            }
            cap.curve(to: P(3.6, c.y - 2.3), controlPoint1: P(4.7, c.y - 1.4), controlPoint2: P(4.2, c.y - 2.1))
            cap.curve(to: P(1.2, c.y - 2.7), controlPoint1: P(2.8, c.y - 2.6), controlPoint2: P(2.0, c.y - 2.95))
            cap.curve(to: P(-1.4, c.y - 2.6), controlPoint1: P(0.4, c.y - 2.45), controlPoint2: P(-0.6, c.y - 2.95))
            cap.curve(to: P(-3.7, c.y - 2.2), controlPoint1: P(-2.2, c.y - 2.3), controlPoint2: P(-3.0, c.y - 2.65))
            cap.curve(to: P(c.x + CGFloat(cos(Double.pi + 0.13)) * 5.2, c.y + CGFloat(sin(Double.pi + 0.13)) * 5.05),
                      controlPoint1: P(-4.3, c.y - 1.9), controlPoint2: P(-4.9, c.y - 1.2))
            cap.close()
            solid(cap, L.hairTop, L.hairBot, line: 0.55)
            L.hairShine.withAlphaComponent(0.55).setStroke()
            for (x, y) in [(-2.4, -4.1), (0.6, -4.5), (3.0, -3.6)] as [(CGFloat, CGFloat)] {
                let w = NSBezierPath(); w.move(to: P(x - 0.9, c.y + y + 0.2))
                w.curve(to: P(x + 0.9, c.y + y), controlPoint1: P(x - 0.4, c.y + y - 0.5), controlPoint2: P(x + 0.3, c.y + y + 0.5))
                w.lineWidth = 0.35; w.lineCapStyle = .round; w.stroke()
            }
        case .ahmad:
            // short curls, broccoli but not too much
            let cs: [(CGPoint, CGFloat)] = [
                (P(-4.3, c.y - 1.6), 1.0), (P(-3.6, c.y - 2.9), 1.35), (P(-2.1, c.y - 3.7), 1.45), (P(-0.4, c.y - 4.05), 1.5),
                (P(1.3, c.y - 3.95), 1.45), (P(2.9, c.y - 3.4), 1.4), (P(4.0, c.y - 2.3), 1.2), (P(4.5, c.y - 1.3), 0.9),
                (P(-2.6, c.y - 2.5), 1.15), (P(-0.9, c.y - 2.9), 1.15), (P(0.9, c.y - 2.9), 1.1), (P(2.5, c.y - 2.5), 1.1),
            ]
            curls(cs, L.hairTop, L.hairBot)
            curlShine(Array(cs[1..<7]), L.hairShine.withAlphaComponent(0.7))
        case .yasso:
            // ringlets at her temples
            var cs: [(CGPoint, CGFloat)] = []
            for s in [CGFloat(-1), 1] {
                let lift: CGFloat = s > 0 ? p.hairFlip * 1.2 : 0
                cs.append((P(s * 5.0, c.y + 0.6 - lift), 1.05))
                cs.append((P(s * 5.05, c.y + 2.4 - lift * 1.3), 0.95))
            }
            curls(cs, L.hairTop, L.hairBot)
            curlShine(cs, L.hairShine.withAlphaComponent(0.6))
        default: break
        }
    }

    /// Ahmad's beard: short and full along the jaw, a moustache, the mouth clear between them.
    private static func drawBeard(_ c: CGPoint, _ L: Look) {
        let top = rgb(0.38, 0.26, 0.19), bot = rgb(0.22, 0.15, 0.11)
        let bd = NSBezierPath()
        bd.move(to: P(-4.9, c.y + 0.3))
        bd.curve(to: P(-3.0, c.y + 3.6), controlPoint1: P(-4.6, c.y + 2.0), controlPoint2: P(-4.0, c.y + 3.2))
        bd.curve(to: P(0, c.y + 4.3), controlPoint1: P(-2.2, c.y + 4.1), controlPoint2: P(-1.2, c.y + 4.35))
        bd.curve(to: P(3.0, c.y + 3.6), controlPoint1: P(1.2, c.y + 4.35), controlPoint2: P(2.2, c.y + 4.1))
        bd.curve(to: P(4.9, c.y + 0.3), controlPoint1: P(4.0, c.y + 3.2), controlPoint2: P(4.6, c.y + 2.0))
        bd.curve(to: P(0, c.y + 5.1), controlPoint1: P(5.3, c.y + 3.0), controlPoint2: P(3.2, c.y + 5.1))
        bd.curve(to: P(-4.9, c.y + 0.3), controlPoint1: P(-3.2, c.y + 5.1), controlPoint2: P(-5.3, c.y + 3.0))
        bd.close()
        solid(bd, top, bot, line: 0.45)
        // a little texture, so it reads as a beard and not a shadow
        L.hairShine.withAlphaComponent(0.35).setFill()
        for (dx, dy) in [(-3.6, 2.6), (-2.2, 3.9), (-0.7, 4.6), (0.9, 4.6), (2.3, 3.9), (3.7, 2.6)] as [(CGFloat, CGFloat)] {
            dot(P(dx, c.y + dy), 0.22).fill()
        }
        let mo = NSBezierPath()
        mo.move(to: P(-1.9, c.y + 3.05))
        mo.curve(to: P(0, c.y + 2.5), controlPoint1: P(-1.5, c.y + 2.4), controlPoint2: P(-0.7, c.y + 2.3))
        mo.curve(to: P(1.9, c.y + 3.05), controlPoint1: P(0.7, c.y + 2.3), controlPoint2: P(1.5, c.y + 2.4))
        mo.curve(to: P(0, c.y + 2.9), controlPoint1: P(1.1, c.y + 2.85), controlPoint2: P(0.5, c.y + 2.85))
        mo.curve(to: P(-1.9, c.y + 3.05), controlPoint1: P(-0.5, c.y + 2.85), controlPoint2: P(-1.1, c.y + 2.85))
        mo.close()
        bot.setFill(); mo.fill()
    }

    private static func drawFace(_ p: Rig, _ c: CGPoint, _ L: Look) {
        let ey = c.y + 1.25, ex: CGFloat = 2.05
        let lk = p.look * 0.5
        func eyeOpen(_ s: CGFloat, open o: CGFloat) {
            let r: CGFloat = 0.95
            let h = max(0.3, 2 * r * o)
            let e = NSRect(x: s * ex + lk - r, y: ey - h / 2, width: 2 * r, height: h)
            L.iris.setFill(); NSBezierPath(ovalIn: e).fill()
            if o > 0.55 {
                faceInk.setFill()
                let pr: CGFloat = p.m == .baba ? 0.50 : 0.60
                NSBezierPath(ovalIn: NSRect(x: s * ex + lk - pr, y: ey - pr * min(1, o), width: 2 * pr, height: 2 * pr * min(1, o))).fill()
                white.setFill()
                NSBezierPath(ovalIn: NSRect(x: s * ex + lk + 0.05, y: ey - h / 2 + 0.2, width: 0.55, height: 0.55)).fill()
            }
            faceInk.withAlphaComponent(0.55).setStroke()
            let rim = NSBezierPath(ovalIn: e); rim.lineWidth = 0.22; rim.stroke()
        }
        func arc(_ s: CGFloat, up: Bool) {
            let a = NSBezierPath()
            let x0 = s * ex + lk
            if up {
                a.move(to: P(x0 - 0.95, ey + 0.35))
                a.curve(to: P(x0 + 0.95, ey + 0.35), controlPoint1: P(x0 - 0.4, ey - 1.0), controlPoint2: P(x0 + 0.4, ey - 1.0))
            } else {
                a.move(to: P(x0 - 0.95, ey - 0.1))
                a.curve(to: P(x0 + 0.95, ey - 0.1), controlPoint1: P(x0 - 0.4, ey + 1.0), controlPoint2: P(x0 + 0.4, ey + 1.0))
            }
            a.lineWidth = 0.72; a.lineCapStyle = .round; faceInk.setStroke(); a.stroke()
        }
        func squeeze(_ s: CGFloat) {
            let a = NSBezierPath()
            a.move(to: P(s * ex + s * 0.9, ey - 0.7)); a.line(to: P(s * ex - s * 0.5, ey)); a.line(to: P(s * ex + s * 0.9, ey + 0.7))
            a.lineWidth = 0.65; a.lineCapStyle = .round; a.lineJoinStyle = .round; faceInk.setStroke(); a.stroke()
        }
        let open = 1 - p.blink
        for s in [CGFloat(-1), 1] {
            switch p.face {
            case .smile, .proud: eyeOpen(s, open: open)
            case .sleepy: eyeOpen(s, open: open * 0.42)
            case .happy, .laugh, .chew: arc(s, up: true)
            case .asleep: arc(s, up: false)
            case .yawn: arc(s, up: false)
            case .wink: if s < 0 { eyeOpen(s, open: open) } else { arc(s, up: true) }
            }
        }
        // brows: the men's
        if p.m.isMan {
            L.hairBot.setStroke()
            for s in [CGFloat(-1), 1] {
                let raise: CGFloat = (p.face == .laugh || p.face == .happy) ? 0.35 : ((p.face == .proud && s > 0) ? 0.5 : 0)
                let y = ey - (p.m == .ahmad ? 2.35 : 2.05) - raise
                let br = NSBezierPath()
                br.move(to: P(s * 1.1 + lk, y + 0.15)); br.curve(to: P(s * 3.0 + lk, y + 0.25), controlPoint1: P(s * 1.7 + lk, y - 0.35), controlPoint2: P(s * 2.5 + lk, y - 0.3))
                br.lineWidth = 0.6; br.lineCapStyle = .round; br.stroke()
            }
        }
        // glasses: Ahmad's
        if p.m == .ahmad && !p.lying {
            let frame = rgb(0.16, 0.10, 0.10)
            for s in [CGFloat(-1), 1] {
                let lens = NSBezierPath(roundedRect: NSRect(x: s * ex + lk * 0.6 - 1.55, y: ey - 1.25, width: 3.1, height: 2.45), xRadius: 1.0, yRadius: 1.0)
                white.withAlphaComponent(0.14).setFill(); lens.fill()
                frame.setStroke(); lens.lineWidth = 0.42; lens.stroke()
                white.withAlphaComponent(0.6).setStroke()
                let glint = NSBezierPath(); glint.move(to: P(s * ex + lk * 0.6 + 0.4, ey - 0.85)); glint.line(to: P(s * ex + lk * 0.6 + 0.95, ey - 0.3))
                glint.lineWidth = 0.3; glint.lineCapStyle = .round; glint.stroke()
                frame.setStroke()
                let arm = NSBezierPath(); arm.move(to: P(s * (ex + 1.6) + lk * 0.6, ey - 0.6)); arm.line(to: P(s * 4.85, ey - 0.85))
                arm.lineWidth = 0.42; arm.stroke()
            }
            let bridge = NSBezierPath(); bridge.move(to: P(-0.45 + lk * 0.6, ey - 0.5)); bridge.line(to: P(0.45 + lk * 0.6, ey - 0.5))
            frame.setStroke(); bridge.lineWidth = 0.45; bridge.stroke()
        }
        // cheeks
        if L.blush > 0 {
            blushColor.withAlphaComponent(L.blush).setFill()
            for s in [CGFloat(-1), 1] { NSBezierPath(ovalIn: NSRect(x: s * 3.25 - 0.8, y: ey + 1.05, width: 1.6, height: 0.9)).fill() }
        }
        // the mouth
        let my = c.y + 3.2
        faceInk.setStroke(); faceInk.setFill()
        let mouthRed = rgb(0.55, 0.12, 0.18)
        func grin(_ w: CGFloat, _ d: CGFloat) {
            let m = NSBezierPath()
            m.move(to: P(-w, my - 0.1)); m.line(to: P(w, my - 0.1))
            m.curve(to: P(-w, my - 0.1), controlPoint1: P(w * 0.9, my + d), controlPoint2: P(-w * 0.9, my + d))
            mouthRed.setFill(); m.fill()
            NSGraphicsContext.saveGraphicsState(); m.addClip()
            white.setFill(); NSRect(x: -w, y: my - 0.2, width: 2 * w, height: 0.5).fill()
            rgb(1.0, 0.55, 0.60).setFill(); NSBezierPath(ovalIn: NSRect(x: -w * 0.5, y: my + d * 0.5, width: w, height: d * 0.6)).fill()
            NSGraphicsContext.restoreGraphicsState()
            faceInk.setStroke(); m.lineWidth = 0.4; m.stroke()
        }
        switch p.face {
        case .happy, .wink: grin(1.15, 1.7)
        case .laugh: grin(1.45, 2.4)
        case .yawn:
            let k = min(1, max(0.4, 1 - p.blink))
            mouthRed.setFill()
            let o = NSBezierPath(ovalIn: NSRect(x: -0.85, y: my - 0.5, width: 1.7, height: 2.1 * k))
            o.fill(); faceInk.setStroke(); o.lineWidth = 0.4; o.stroke()
        case .chew:
            let open = abs(S(p.t * 2 * .pi * 2.5)) > 0.5
            if open {
                mouthRed.setFill(); let o = NSBezierPath(ovalIn: NSRect(x: -0.55, y: my - 0.2, width: 1.1, height: 0.9)); o.fill()
                faceInk.setStroke(); o.lineWidth = 0.35; o.stroke()
            } else {
                let m = NSBezierPath(); m.move(to: P(-0.8, my + 0.2)); m.curve(to: P(0.8, my + 0.2), controlPoint1: P(-0.3, my + 0.7), controlPoint2: P(0.3, my + 0.7))
                m.lineWidth = 0.6; m.lineCapStyle = .round; m.stroke()
            }
        case .asleep, .sleepy:
            let m = NSBezierPath(); m.move(to: P(-0.6, my + 0.3)); m.line(to: P(0.6, my + 0.3))
            m.lineWidth = 0.6; m.lineCapStyle = .round; m.stroke()
        case .proud:
            let m = NSBezierPath(); m.move(to: P(-0.9, my + 0.35))
            m.curve(to: P(1.1, my - 0.2), controlPoint1: P(-0.3, my + 0.9), controlPoint2: P(0.6, my + 0.7))
            m.lineWidth = 0.65; m.lineCapStyle = .round; m.stroke()
        case .smile:
            let m = NSBezierPath()
            m.move(to: P(-0.95, my)); m.curve(to: P(0.95, my), controlPoint1: P(-0.4, my + 0.85), controlPoint2: P(0.4, my + 0.85))
            m.lineWidth = 0.65; m.lineCapStyle = .round; m.stroke()
        }
    }

    // MARK: Extras

    private static func drawLaughLines(_ p: Rig, _ c: CGPoint) {
        white.withAlphaComponent(0.85 * p.laughLines).setStroke()
        for (i, (dx, dy)) in ([(7.0, -3.2), (7.8, -0.4), (-7.0, -3.0)] as [(CGFloat, CGFloat)]).enumerated() {
            let l = NSBezierPath()
            let s: CGFloat = dx > 0 ? 1 : -1
            let len: CGFloat = 1.3 + 0.5 * p.laughLines
            l.move(to: P(c.x + dx, c.y + dy)); l.line(to: P(c.x + dx + s * len, c.y + dy - (i == 1 ? 0 : 0.9)))
            l.lineWidth = 0.5; l.lineCapStyle = .round; l.stroke()
        }
    }

    private static func drawDust(_ p: Rig) {
        let k = 1 - p.stomp
        NSColor(white: 0.92, alpha: 0.55 * p.stomp).setFill()
        let f = P(p.b.hipX + 0.6, -0.6)
        for (dx, dy) in [(-2.6, -0.2), (2.4, -0.4), (0.0, -1.4)] as [(CGFloat, CGFloat)] {
            dot(P(f.x + dx * (1 + k), f.y + dy - 1.2 * k), 0.7 + 0.9 * k).fill()
        }
    }

    private static func drawWheel(_ w: CGPoint) {
        NSColor(white: 0.25, alpha: 1).setStroke()
        let col = NSBezierPath(); col.move(to: w); col.line(to: P(w.x + 2.4, w.y + 2.6)); col.lineWidth = 0.9; col.lineCapStyle = .round; col.stroke()
        let rim = oval(w, 1.15, 3.4)
        ink.setStroke(); rim.lineWidth = 1.5; rim.stroke()
        NSColor(white: 0.22, alpha: 1).setStroke(); rim.lineWidth = 0.9; rim.stroke()
        solid(oval(w, 0.45, 0.9), NSColor(white: 0.4, alpha: 1), line: 0.35)
    }

    // MARK: Props

    /// A prop on its own, in the scene (a plate on the table, a tray waiting): centred on `at`, top-down.
    static func drawProp(_ prop: FamilyProp, at: CGPoint, t: Double = 0, scale: CGFloat = 1) {
        guard let g = NSGraphicsContext.current?.cgContext, prop != .none else { return }
        g.saveGState()
        g.translateBy(x: at.x, y: at.y); g.scaleBy(x: unit * scale, y: unit * scale)
        drawProp(prop, figure: .zero, t: t, holder: nil)
        g.restoreGState()
    }

    private static func drawProp(_ prop: FamilyProp, figure c: CGPoint, t: Double, holder: Rig?) {
        switch prop {
        case .none: break
        case .plate:
            solid(oval(P(c.x, c.y + 0.6), 3.3, 0.95), white, rgb(0.86, 0.88, 0.94), line: 0.5)
            let mound = NSBezierPath()
            mound.move(to: P(c.x - 2.3, c.y + 0.5))
            mound.curve(to: P(c.x + 2.3, c.y + 0.5), controlPoint1: P(c.x - 1.9, c.y - 1.6), controlPoint2: P(c.x + 1.9, c.y - 1.6))
            mound.close()
            solid(mound, rgb(0.98, 0.88, 0.66), rgb(0.88, 0.72, 0.48), line: 0.45)
            rgb(0.72, 0.62, 0.15, 0.9).setStroke()
            let swirl = NSBezierPath(); swirl.appendArc(withCenter: P(c.x, c.y - 0.2), radius: 0.8, startAngle: 180, endAngle: 360)
            swirl.lineWidth = 0.4; swirl.stroke()
            rgb(0.85, 0.20, 0.15).setFill(); dot(P(c.x + 0.2, c.y - 0.75), 0.28).fill()
            rgb(0.25, 0.60, 0.25).setFill(); dot(P(c.x - 0.6, c.y - 0.55), 0.26).fill()
        case .platter:
            solid(oval(P(c.x, c.y + 0.8), 4.4, 1.1), white, rgb(0.82, 0.86, 0.95), line: 0.5)
            rgb(0.35, 0.50, 0.85).setStroke()
            let band = oval(P(c.x, c.y + 0.8), 3.8, 0.75); band.lineWidth = 0.3; band.stroke()
            let rice = NSBezierPath()
            rice.move(to: P(c.x - 3.5, c.y + 0.7))
            rice.curve(to: P(c.x + 3.5, c.y + 0.7), controlPoint1: P(c.x - 3.0, c.y - 2.4), controlPoint2: P(c.x + 3.0, c.y - 2.4))
            rice.close()
            solid(rice, rgb(1.0, 0.86, 0.48), rgb(0.94, 0.70, 0.30), line: 0.45)
            for (dx, dy) in [(-1.6, -0.4), (0.4, -1.0), (1.9, -0.2)] as [(CGFloat, CGFloat)] {
                solid(oval(P(c.x + dx, c.y + dy), 0.9, 0.6), rgb(0.80, 0.50, 0.26), rgb(0.62, 0.34, 0.16), line: 0.3)
            }
            rgb(1, 0.96, 0.85).setFill()
            for (dx, dy) in [(-0.6, -1.2), (1.1, -1.4), (-2.2, 0.1), (2.6, 0.3), (0.0, 0.0)] as [(CGFloat, CGFloat)] { dot(P(c.x + dx, c.y + dy), 0.22).fill() }
            rgb(0.30, 0.65, 0.28).setFill()
            for (dx, dy) in [(-1.0, -0.9), (1.4, -0.6), (-2.6, 0.4)] as [(CGFloat, CGFloat)] { dot(P(c.x + dx, c.y + dy), 0.26).fill() }
        case .bowl:
            let heap = NSBezierPath()
            heap.move(to: P(c.x - 2.6, c.y - 0.1))
            heap.curve(to: P(c.x + 2.6, c.y - 0.1), controlPoint1: P(c.x - 2.2, c.y - 2.3), controlPoint2: P(c.x + 2.2, c.y - 2.3))
            heap.close()
            solid(heap, rgb(0.45, 0.80, 0.32), rgb(0.25, 0.60, 0.20), line: 0.45)
            rgb(0.92, 0.22, 0.20).setFill()
            for (dx, dy) in [(-1.2, -0.7), (0.5, -1.2), (1.5, -0.5), (-0.3, -0.4)] as [(CGFloat, CGFloat)] { dot(P(c.x + dx, c.y + dy), 0.3).fill() }
            let bowl = NSBezierPath()
            bowl.move(to: P(c.x - 2.9, c.y - 0.2)); bowl.line(to: P(c.x + 2.9, c.y - 0.2))
            bowl.curve(to: P(c.x - 2.9, c.y - 0.2), controlPoint1: P(c.x + 2.6, c.y + 3.0), controlPoint2: P(c.x - 2.6, c.y + 3.0))
            solid(bowl, rgb(0.98, 0.96, 0.92), rgb(0.82, 0.80, 0.78), line: 0.5)
            rgb(0.25, 0.45, 0.80).setStroke()
            let rimBand = NSBezierPath(); rimBand.move(to: P(c.x - 2.6, c.y + 0.6)); rimBand.curve(to: P(c.x + 2.6, c.y + 0.6), controlPoint1: P(c.x - 1.0, c.y + 1.2), controlPoint2: P(c.x + 1.0, c.y + 1.2))
            rimBand.lineWidth = 0.35; rimBand.stroke()
        case .tray:
            for dx in [CGFloat(-2.6), 0, 2.6] {
                let cup = NSBezierPath(roundedRect: NSRect(x: c.x + dx - 0.8, y: c.y - 1.7, width: 1.6, height: 1.8), xRadius: 0.45, yRadius: 0.45)
                solid(cup, white, rgb(0.86, 0.86, 0.90), line: 0.4)
                rgb(0.36, 0.20, 0.12).setFill(); NSRect(x: c.x + dx - 0.6, y: c.y - 1.6, width: 1.2, height: 0.35).fill()
                let ph = t * 1.3 + Double(dx)
                let rise = CGFloat((ph.truncatingRemainder(dividingBy: 2.0) + 2.0).truncatingRemainder(dividingBy: 2.0)) / 2
                white.withAlphaComponent(0.75 * (1 - rise)).setStroke()
                let steam = NSBezierPath(); steam.move(to: P(c.x + dx, c.y - 2.0))
                steam.curve(to: P(c.x + dx + 0.3 * S(ph * 2), c.y - 2.0 - 2.4 * (0.4 + 0.6 * rise)), controlPoint1: P(c.x + dx + 0.7, c.y - 2.6), controlPoint2: P(c.x + dx - 0.7, c.y - 3.3))
                steam.lineWidth = 0.4; steam.lineCapStyle = .round; steam.stroke()
            }
            solid(oval(P(c.x, c.y + 0.5), 4.4, 0.95), gold, goldDark, line: 0.5)
            white.withAlphaComponent(0.4).setStroke()
            let shine = NSBezierPath(); shine.appendArc(withCenter: P(c.x, c.y + 0.5), radius: 3.6, startAngle: 200, endAngle: 250)
            shine.lineWidth = 0.3; shine.stroke()
        case .bread:
            let pita = NSBezierPath()
            pita.move(to: P(c.x - 1.0, c.y + 0.9)); pita.line(to: P(c.x + 1.3, c.y + 0.5))
            pita.curve(to: P(c.x - 0.3, c.y - 1.3), controlPoint1: P(c.x + 1.2, c.y - 0.6), controlPoint2: P(c.x + 0.4, c.y - 1.3))
            pita.close()
            solid(pita, rgb(0.98, 0.86, 0.62), rgb(0.88, 0.70, 0.45), line: 0.4)
            rgb(0.72, 0.48, 0.26, 0.8).setFill(); dot(P(c.x + 0.1, c.y - 0.2), 0.22).fill()
        case .phone:
            solid(NSBezierPath(roundedRect: NSRect(x: c.x - 1.1, y: c.y - 1.8, width: 2.2, height: 3.6), xRadius: 0.5, yRadius: 0.5), rgb(0.18, 0.18, 0.22), line: 0.45)
            rgb(0.55, 0.80, 1.0).setFill(); NSRect(x: c.x - 0.75, y: c.y - 1.4, width: 1.5, height: 2.7).fill()
        case .shears:
            // two blades from a red hinge, opening and closing
            let open = CGFloat(0.5 + 0.5 * sin(2 * .pi * t))
            let hinge = P(c.x, c.y)
            for sgn in [CGFloat(-1), 1] {
                let tip = P(c.x + sgn * (0.7 + 0.55 * open), c.y - 2.6)
                let blade = NSBezierPath(); blade.move(to: hinge); blade.line(to: tip)
                blade.lineWidth = 0.65; ink.setStroke(); blade.stroke()
                blade.lineWidth = 0.35; rgb(0.80, 0.82, 0.86).setStroke(); blade.stroke()
                let handle = P(c.x + sgn * 0.6, c.y + 1.4)
                solid(oval(handle, 0.65, 1.0), rgb(0.80, 0.24, 0.20), line: 0.25)
            }
            solid(dot(hinge, 0.45), rgb(0.62, 0.18, 0.16), line: 0.2)
        case .mandil:
            let a = 2 * Double.pi * t * 2.2
            // a white handkerchief with a red border, twirled round overhead
            let tip = P(c.x + 4.8 * CGFloat(cos(a)), c.y - 4.0 + 2.0 * CGFloat(sin(a)))
            let flap = S(2 * .pi * t * 5) * 1.0
            let cloth = NSBezierPath()
            cloth.move(to: P(c.x - 0.3, c.y - 0.8))
            cloth.curve(to: tip, controlPoint1: P(c.x + 1.4, c.y - 3.4 + flap), controlPoint2: P(tip.x - 1.6, tip.y + 1.4 - flap))
            cloth.line(to: P(tip.x + 1.0, tip.y + 3.2))
            cloth.curve(to: P(c.x + 1.0, c.y + 0.7), controlPoint1: P(tip.x - 0.5, tip.y + 4.3 - flap), controlPoint2: P(c.x + 2.6, c.y + 0.3 + flap))
            cloth.close()
            ink.setStroke(); cloth.lineWidth = 0.9; cloth.lineJoinStyle = .round; cloth.stroke()
            white.setFill(); cloth.fill()
            rgb(0.88, 0.14, 0.22).setStroke(); cloth.lineWidth = 0.4; cloth.stroke()
        }
    }

    // MARK: Where things are (for the scenes)

    /// Where a hand is in the scene, for the same arguments as draw: so two people can hold hands, a plate can be
    /// handed over, a cup lifted. `.front` is the hand on the facing side.
    static func handPoint(_ m: FamilyMember, pose: FamilyPose, hand: FamilyHand, feet: CGPoint, t: Double, facing: CGFloat = 1,
                          scale: CGFloat = 1, walking: Bool = false, seated: Bool? = nil) -> CGPoint {
        let r = rig(m, pose: pose, feet: feet, t: t, facing: facing, outfit: .everyday, scale: scale, walking: walking, seated: seated, prop: nil)
        return r.place(r.hand(hand == .front ? 1 : -1))
    }

    /// The top of a shoulder in the scene (`.front` the facing side): where a hand goes for an arm round someone
    /// (pass it as frontHand / backHand to the one doing the hugging).
    static func shoulderPoint(_ m: FamilyMember, side: FamilyHand, pose: FamilyPose, feet: CGPoint, t: Double, facing: CGFloat = 1,
                              scale: CGFloat = 1, walking: Bool = false, seated: Bool? = nil) -> CGPoint {
        let r = rig(m, pose: pose, feet: feet, t: t, facing: facing, outfit: .everyday, scale: scale, walking: walking, seated: seated, prop: nil)
        let s: CGFloat = side == .front ? 1 : -1
        return r.place(P(s * (r.b.shoulder - 1.6), r.top - 0.2))
    }

    /// The middle of the head in the scene (for a speech bubble, a party hat, a pillow under a sleeper).
    static func headCenter(_ m: FamilyMember, pose: FamilyPose, feet: CGPoint, t: Double, facing: CGFloat = 1,
                           scale: CGFloat = 1, walking: Bool = false, seated: Bool? = nil) -> CGPoint {
        let r = rig(m, pose: pose, feet: feet, t: t, facing: facing, outfit: .everyday, scale: scale, walking: walking, seated: seated, prop: nil)
        let c = r.headCentre.applying(r.headTransform)
        return r.place(c)
    }

    /// The top of the hair, as a y in the scene (top-down), for the same arguments as draw. (Lying: the top of the head.)
    static func crown(_ m: FamilyMember, pose: FamilyPose, feet: CGPoint, t: Double, facing: CGFloat = 1,
                      scale: CGFloat = 1, walking: Bool = false, seated: Bool? = nil) -> CGFloat {
        let r = rig(m, pose: pose, feet: feet, t: t, facing: facing, outfit: .everyday, scale: scale, walking: walking, seated: seated, prop: nil)
        if r.lying { return headCenter(m, pose: pose, feet: feet, t: t, facing: facing, scale: scale).y - (headRy + r.b.hairUp) * r.u }
        return r.place(P(0, r.headCentre.y - headRy - r.b.hairUp)).y
    }

    /// Seated on a chair (sit, eat, drive): how high the top of the hair is above the floor, in points.
    static func seatedCrown(_ m: FamilyMember, scale: CGFloat = 1) -> CGFloat {
        let b = build(m)
        return (seatU + b.T + headLift + headRy + b.hairUp) * unit * scale
    }

    /// Half the width of the shoulders, in points: two people side by side need about twice this between their feet.
    static func shoulderHalfWidth(_ m: FamilyMember, scale: CGFloat = 1) -> CGFloat { build(m).shoulder * unit * scale }

    /// Half the widest part standing at rest (hair and arms), in points.
    static func halfWidth(_ m: FamilyMember, scale: CGFloat = 1) -> CGFloat {
        let b = build(m)
        let hair: CGFloat = m == .yasso ? 8.2 : (m == .mama ? 6.6 : (m == .loulou ? 7.4 : 5.9))
        return max(hair, b.shoulder + 1.4) * unit * scale
    }

    /// Lying down (sleep): from the soles to the top of the head, in points. A bed needs about this plus a pillow.
    static func lyingLength(_ m: FamilyMember, scale: CGFloat = 1) -> CGFloat {
        let b = build(m)
        let hair: CGFloat                                   // the head lies turned up on the pillow: its hair's half width
        switch m {
        case .baba:   hair = 5.4
        case .ahmad:  hair = 5.6
        case .mama:   hair = 6.4
        case .loulou: hair = 6.0
        case .yasso:  hair = 7.6
        }
        return (b.L + b.T + headLift + hair + 1.0) * unit * scale
    }

    // MARK: Groups

    /// A dabke line holding hands: `dancers[0]` leads at `leadX` (twirling the mandil when `mandil`), the others
    /// follow behind it, `spacing` apart, all stepping together: step, step, kick, STOMP. Neighbours' hands meet halfway
    /// and the last one's free hand rests on the hip. Returns each dancer's x. To make the line travel, move leadX
    /// (FamilyArt.dabkeTravel gives the steps).
    @discardableResult
    static func dabkeLine(_ dancers: [FamilyMember], leadX: CGFloat, feet: CGFloat, t: Double, facing: CGFloat = 1,
                          outfit: FamilyOutfit = .everyday, spacing: CGFloat = dabkeSpacing, beatLength: Double = dabkeBeatLength,
                          scale: CGFloat = 1, mandil: Bool = true) -> [CGFloat] {
        let rigs = dabkeRigs(dancers, leadX: leadX, feet: feet, t: t, facing: facing, outfit: outfit, spacing: spacing,
                             beatLength: beatLength, scale: scale, mandil: mandil)
        for r in rigs.reversed() { render(r) }
        return rigs.map(\.x)
    }

    /// The held hands of a dabke line (same arguments as dabkeLine): for each neighbouring pair, where the one in
    /// front's back hand and the one behind's front hand really are. They are the same point: that is the clasp.
    static func dabkeHands(_ dancers: [FamilyMember], leadX: CGFloat, feet: CGFloat, t: Double, facing: CGFloat = 1,
                           spacing: CGFloat = dabkeSpacing, beatLength: Double = dabkeBeatLength,
                           scale: CGFloat = 1) -> [(back: CGPoint, front: CGPoint)] {
        let rigs = dabkeRigs(dancers, leadX: leadX, feet: feet, t: t, facing: facing, outfit: .everyday, spacing: spacing,
                             beatLength: beatLength, scale: scale, mandil: true)
        guard rigs.count > 1 else { return [] }
        return (0..<(rigs.count - 1)).map { i in (rigs[i].place(rigs[i].hand(-1)), rigs[i + 1].place(rigs[i + 1].hand(1))) }
    }

    private static func dabkeRigs(_ dancers: [FamilyMember], leadX: CGFloat, feet: CGFloat, t: Double, facing: CGFloat,
                                  outfit: FamilyOutfit, spacing: CGFloat, beatLength: Double, scale: CGFloat, mandil: Bool) -> [Rig] {
        guard !dancers.isEmpty else { return [] }
        let f: CGFloat = facing < 0 ? -1 : 1
        var rigs = dancers.enumerated().map { (i, m) in
            rig(m, pose: .dance, feet: P(leadX - f * spacing * scale * CGFloat(i), feet), t: t, facing: f, outfit: outfit, scale: scale,
                walking: false, seated: false, prop: (i == 0 && mandil) ? .mandil : FamilyProp.none, beatLength: beatLength)
        }
        if rigs.count > 1 {
            for i in 0..<(rigs.count - 1) {
                let a = rigs[i].place(rigs[i].hand(-1)), b = rigs[i + 1].place(rigs[i + 1].hand(1))
                let meet = P((a.x + b.x) / 2, (a.y + b.y) / 2)
                rigs[i].handA = rigs[i].unplace(meet); rigs[i].elbowA = nil; rigs[i].reachA = true
                rigs[i + 1].handB = rigs[i + 1].unplace(meet); rigs[i + 1].elbowB = nil; rigs[i + 1].reachB = true
            }
        }
        if mandil {
            rigs[0].handB = nil
            rigs[0].armB = 150 + 10 * S(2 * .pi * t * 2)
            rigs[0].layerB = .over
        }
        let last = rigs.count - 1
        if last > 0 {
            let r = rigs[last]
            rigs[last].handA = P(-(r.b.waist + 0.9), r.hipY - 2.0)
        }
        return rigs
    }

    /// Two people in a hug, `a` on the left facing right, `b` on the right facing left, centred on `x`: a's arm goes round
    /// b's back, b's over a's shoulders, cheeks together, a gentle sway.
    static func drawHug(_ a: FamilyMember, _ b: FamilyMember, x: CGFloat, feet: CGFloat, t: Double,
                        outfit: FamilyOutfit = .everyday, scale: CGFloat = 1) {
        let d = 4.6 * unit * scale, k = unit * scale
        let ra = rig(a, pose: .hug, feet: P(x - d, feet), t: t, facing: 1, outfit: outfit, scale: scale, walking: false, seated: false, prop: FamilyProp.none)
        let rb = rig(b, pose: .hug, feet: P(x + d, feet), t: t + 0.4, facing: -1, outfit: outfit, scale: scale, walking: false, seated: false, prop: FamilyProp.none)
        // the one with the bigger hair stands behind (her curls must not cover the other's face): the one behind hugs
        // round the other's back (that arm disappears behind them), the one in front over the shoulders
        let bFront = halfWidth(a) >= halfWidth(b)
        var back = bFront ? ra : rb, front = bFront ? rb : ra
        let sBack = back.place(back.shoulder(1)), sFront = front.place(front.shoulder(1))
        back.handB = back.unplace(P(front.x + back.facing * 2.0 * k, sFront.y + 2.4 * k)); back.elbowB = nil; back.reachB = true
        back.handA = back.unplace(P(x + back.facing * 0.6 * k, sBack.y + 4.2 * k)); back.elbowA = nil; back.reachA = true
        front.handB = front.unplace(P(back.x + front.facing * 1.0 * k, sBack.y + 1.2 * k)); front.elbowB = nil; front.reachB = true
        front.handA = front.unplace(P(x + front.facing * 0.6 * k, sFront.y + 4.4 * k)); front.elbowA = nil; front.reachA = true
        front.layerB = .over
        render(back); render(front)
    }

    /// A blanket over someone in the sleep pose (same feet / facing / scale), breathing with `t`, the sheet turned down
    /// at the shoulders. Draw it after the sleeper.
    static func drawBlanket(over m: FamilyMember, feet: CGPoint, t: Double, facing: CGFloat = 1, scale: CGFloat = 1,
                            color: NSColor = NSColor(srgbRed: 0.55, green: 0.50, blue: 0.95, alpha: 1),
                            shade: NSColor = NSColor(srgbRed: 0.38, green: 0.34, blue: 0.80, alpha: 1)) {
        let b = build(m), u = unit * scale, f: CGFloat = facing < 0 ? -1 : 1
        let rise = CGFloat(0.35 * sin(2 * .pi * t / 3.6 + Double(m.index))) * u
        let len = (b.L + b.T - 0.6) * u
        let thick = (2 * b.shoulder * lieSquash + 1.2) * u
        let x0 = f > 0 ? feet.x - 1.6 * u : feet.x - len
        let r = NSRect(x: x0, y: feet.y - thick - rise, width: len + 1.6 * u, height: thick + rise + 0.6 * u)
        let path = NSBezierPath(roundedRect: r, xRadius: 2.2 * u, yRadius: 2.2 * u)
        solid(path, color, shade, line: 0.6 * u)
        let fold = NSRect(x: f > 0 ? r.maxX - 2.6 * u : r.minX, y: r.minY, width: 2.6 * u, height: r.height)
        let sheet = NSBezierPath(roundedRect: fold, xRadius: 1.2 * u, yRadius: 1.2 * u)
        solid(sheet, NSColor(white: 1, alpha: 1), NSColor(srgbRed: 0.86, green: 0.88, blue: 0.96, alpha: 1), line: 0.5 * u)
    }

    /// The doctor's rising z's, `origin` where the first one starts.
    static func drawZzz(at origin: CGPoint, t: Double, scale: CGFloat = 1) {
        let stage = Int((max(0, t) / 0.9).rounded(.down)) % 4
        let frames: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [(0, 0, 5.0, 0.95), (1.2, -2.0, 6.0, 0.9), (2.6, -4.0, 7.0, 0.8), (3.6, -6.0, 7.0, 0.35)]
        let fr = frames[stage]
        ("z" as NSString).draw(at: NSPoint(x: origin.x + fr.0 * scale, y: origin.y + fr.1 * scale), withAttributes: [
            .font: NSFont.systemFont(ofSize: fr.2 * scale, weight: .bold), .foregroundColor: NSColor.white.withAlphaComponent(fr.3)])
    }

    // MARK: Sprites

    /// One person, one moment, pre-drawn into an image at `pixelScale` device pixels per point, NEVER below 2x (the
    /// real bar's context can report 1x). For a scene that shows someone holding still: blit it with sprite.draw(feet:).
    static func sprite(_ m: FamilyMember, pose: FamilyPose, t: Double, facing: CGFloat = 1, outfit: FamilyOutfit = .everyday,
                       scale: CGFloat = 1, walking: Bool = false, seated: Bool? = nil, prop: FamilyProp? = nil,
                       pixelScale: CGFloat = 2) -> FamilySprite? {
        let px = max(2, pixelScale)
        let u = unit * scale
        let rect: CGRect
        if pose == .sleep {
            let len = lyingLength(m, scale: scale) + 8 * u
            rect = CGRect(x: facing < 0 ? -len : -3 * u, y: -16 * u, width: len + 3 * u, height: 19 * u).integral
        } else {
            let h = m.height * scale + 8 * u
            rect = CGRect(x: -15 * u, y: -h, width: 30 * u, height: h + 3 * u).integral
        }
        let pw = Int((rect.width * px).rounded(.up)), ph = Int((rect.height * px).rounded(.up))
        guard pw > 0, ph > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: CGFloat(pw) / rect.width, y: CGFloat(ph) / rect.height)
        ctx.translateBy(x: 0, y: rect.height); ctx.scaleBy(x: 1, y: -1)
        ctx.translateBy(x: -rect.minX, y: -rect.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        draw(m, pose: pose, feet: .zero, t: t, facing: facing, outfit: outfit, scale: scale, walking: walking, seated: seated, prop: prop)
        NSGraphicsContext.restoreGraphicsState()
        guard let img = ctx.makeImage() else { return nil }
        return FamilySprite(image: img, rect: rect, pixelScale: CGFloat(pw) / rect.width)
    }
}
