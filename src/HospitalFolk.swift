import Cocoa

// ===========================================================================
// The hospital's people (src/Hospital.swift). Everyone is drawn the way DoctorArt draws Layal in her pill (src/Doctor.swift):
// the same body (a coat or top, two legs, round shoes, arms that swing from the shoulders), the same deep-violet ink, the
// same round head with its face (eyes with a glint, blush, a small mouth). What changes is who they are: skin, hair
// (ponytail, long, bob, short, a bun, curls, bald, a hijab, a surgical cap), clothes (the white coat, scrubs in a colour,
// a surgical gown with cap and mask, a patient's gown, a paramedic's jacket, everyday clothes) and what they hold.
//
// Layal is `FolkLook.layal`: the pill's doctor line for line (brunette ponytail with the mint scrunchie, the white coat
// over teal scrubs, the stethoscope round her neck, the pen in her pocket). The preview compares her with DoctorArt's own
// walk, pixel by pixel.
//
// FolkArt is PURE DRAWING (a look, a pose, a held thing in; pixels out) plus a sprite cache: the hospital shows ~60 people
// at 60 fps, far too many to draw as vectors every frame (~0.15 ms each), so each (look, pose frame, held thing) is drawn
// ONCE into an image at the bar's pixel scale (never below 2x: the real bar's context can report 1x) and blitted after.
// Top-down, like everything on the bar: figure space has its origin at the soles, +y down, 1 unit = 1 pt before `scale`.
// ===========================================================================

struct FolkLook {
    enum Hair { case ponytail, long, bob, short, bun, curly, bald, hijab, cap, buzz }
    enum Top { case coat, scrubs, gown, shirt, jacket, patient, dress, polo }

    /// Unique per look (the sprite cache's key).
    var id: String
    var skin = 1
    var hair: Hair = .short
    var hairColor = 1
    var top: Top = .shirt
    var topColor: NSColor = FolkArt.rgb(0.36, 0.52, 0.86)
    /// The shirt in the V of a coat.
    var under: NSColor = DoctorArt.scrub
    var legs: NSColor = FolkArt.rgb(0.22, 0.26, 0.42)
    var shoes: NSColor = .white
    var steth = false
    var glasses = false
    var moustache = false
    var beard = false
    var mask = false
    /// A hijab's colour, or a surgical cap's.
    var scarf: NSColor = FolkArt.rgb(0.92, 0.62, 0.72)
    /// The paramedic's reflective band.
    var stripe: NSColor? = nil
    var scrunchie: NSColor? = nil
    var longSleeves = true
    var sling = false
    var mood: DoctorMood = .neutral
    var scale: CGFloat = 0.84

    init(_ id: String) { self.id = id }

    /// Layal, exactly as her pill draws her (src/Doctor.swift), at the hospital's size.
    static let layal: FolkLook = {
        var l = FolkLook("layal")
        l.skin = 0; l.hair = .ponytail; l.hairColor = 0; l.top = .coat; l.under = DoctorArt.scrub
        l.legs = DoctorArt.scrubDark; l.steth = true; l.scrunchie = DoctorArt.scrunchie; l.scale = 0.86
        return l
    }()
}

/// A frame of what someone is doing. The integer is the frame of its little cycle (FolkPose.frames says how many).
enum FolkPose: Hashable {
    case walk(Int), run(Int), push(Int)
    case stand(Int), sit(Int), doze(Int), reach(Int), work(Int), wave(Int), talk(Int), hold(Int), mop(Int), desk(Int)
    case pushStand

    static let walkFrames = 12

    /// How many frames its cycle has.
    var frames: Int {
        switch self {
        case .walk, .run, .push: return Self.walkFrames
        case .stand: return 5                        // four breaths and a blink
        case .sit: return 3                          // two breaths and a blink
        case .doze: return 2
        case .reach, .work, .talk, .hold, .desk: return 4
        case .wave: return 6
        case .mop: return 8
        case .pushStand: return 1
        }
    }
}

/// What a hand holds (drawn into the same sprite).
enum FolkCarry: Hashable {
    case none, coffee, clipboard, flowers, tray, tubes, phone, folder, bag, cane, mop, balloon, gift, film
    case baby(Bool)                                  // true: a pink blanket
}

enum FolkArt {

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    static let ink = DoctorArt.ink
    static let faceInk = DoctorArt.faceInk

    /// Skin tones (0 is Layal's, from DoctorArt): (light, shade).
    static let skins: [(NSColor, NSColor)] = [
        (DoctorArt.skin, DoctorArt.skinDark),
        (rgb(0.96, 0.78, 0.62), rgb(0.86, 0.64, 0.50)),
        (rgb(0.88, 0.67, 0.50), rgb(0.76, 0.54, 0.40)),
        (rgb(0.74, 0.53, 0.38), rgb(0.62, 0.42, 0.30)),
        (rgb(0.56, 0.38, 0.27), rgb(0.44, 0.28, 0.19)),
        (rgb(1.00, 0.88, 0.79), rgb(0.93, 0.76, 0.66)),
    ]
    /// Hair (0 is Layal's brunette): (top, bottom).
    static let hairs: [(NSColor, NSColor)] = [
        (DoctorArt.hairTop, DoctorArt.hairBot),
        (rgb(0.20, 0.13, 0.10), rgb(0.09, 0.06, 0.05)),       // black
        (rgb(0.38, 0.23, 0.14), rgb(0.20, 0.12, 0.07)),       // dark brown
        (rgb(0.66, 0.32, 0.17), rgb(0.42, 0.18, 0.10)),       // auburn
        (rgb(0.95, 0.80, 0.50), rgb(0.78, 0.58, 0.30)),       // blonde
        (rgb(0.78, 0.78, 0.80), rgb(0.58, 0.58, 0.62)),       // grey
        (rgb(0.96, 0.96, 0.97), rgb(0.82, 0.82, 0.86)),       // white
    ]

    // MARK: Small helpers (the same as DoctorArt's own)

    private static let space = CGColorSpaceCreateDeviceRGB()

    static func gradient(_ path: NSBezierPath, _ top: NSColor, _ bottom: NSColor) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let b = path.bounds
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        let grad = CGGradient(colorsSpace: space, colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1])!
        g.drawLinearGradient(grad, start: CGPoint(x: 0, y: b.minY), end: CGPoint(x: 0, y: b.maxY), options: [])
        NSGraphicsContext.restoreGraphicsState()
    }

    static func solid(_ path: NSBezierPath, _ top: NSColor, _ bottom: NSColor? = nil, line: CGFloat = 0.7) {
        if let bottom { gradient(path, top, bottom) } else { top.setFill(); path.fill() }
        ink.setStroke(); path.lineWidth = line; path.lineJoinStyle = .round; path.stroke()
    }

    static func limb(_ a: CGPoint, _ b: CGPoint, width w: CGFloat, fill: NSColor) {
        let p = NSBezierPath(); p.move(to: a); p.line(to: b)
        p.lineCapStyle = .round
        ink.setStroke(); p.lineWidth = w + 1.1; p.stroke()
        fill.setStroke(); p.lineWidth = w; p.stroke()
    }

    static func dot(_ c: CGPoint, _ r: CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    }

    static func darker(_ c: NSColor, _ k: CGFloat) -> NSColor { c.blended(withFraction: k, of: .black) ?? c }
    static func lighter(_ c: NSColor, _ k: CGFloat) -> NSColor { c.blended(withFraction: k, of: .white) ?? c }

    // MARK: Poses

    /// The figure's joints for one pose frame: DoctorArt's own numbers for walking, standing and waving.
    struct Fig {
        var bob: CGFloat = 0
        var stride: CGFloat = 0
        var armA: CGFloat = 14
        var armB: CGFloat = 14
        var handA: CGPoint? = nil
        var handB: CGPoint? = nil
        var mood: DoctorMood = .neutral
        var blink: CGFloat = 0
        var look: CGFloat = 0.6
        var perch = false
        var tilt: CGFloat = 0
        var lean: CGFloat = 0
        var hairSwing: CGFloat = 0
    }

    static func fig(_ pose: FolkPose, _ look: FolkLook, carry: FolkCarry) -> Fig {
        var f = Fig()
        f.mood = look.mood
        func cyc(_ i: Int, _ n: Int) -> CGFloat { 2 * .pi * CGFloat(i) / CGFloat(n) }
        switch pose {
        case .walk(let i):
            let a = cyc(i, FolkPose.walkFrames), s = sin(a)
            f.bob = 0.5 * abs(s); f.stride = s; f.armA = 16 + 13 * s; f.armB = 16 - 13 * s
            f.look = 0.8; f.lean = 3.5 + 2.2 * s; f.hairSwing = sin(a - 1.1)
        case .run(let i):
            let a = cyc(i, FolkPose.walkFrames), s = sin(a)
            f.bob = 1.1 * abs(s); f.stride = 1.35 * s; f.armA = 30 + 42 * s; f.armB = 30 - 42 * s
            f.look = 1; f.lean = 9 + 2 * s; f.hairSwing = 0.8 + 0.4 * sin(a - 1.1)
            if look.mood == .neutral { f.mood = .focused }
        case .push(let i):
            let a = cyc(i, FolkPose.walkFrames), s = sin(a)
            f.bob = 0.4 * abs(s); f.stride = s; f.lean = 6 + 1.2 * s
            f.handA = CGPoint(x: 8.6, y: -9.6); f.handB = CGPoint(x: 9.4, y: -9.2)
            f.look = 0.8; f.hairSwing = 0.5 * sin(a - 1.1)
        case .pushStand:
            f.lean = 4; f.handA = CGPoint(x: 8.6, y: -9.6); f.handB = CGPoint(x: 9.4, y: -9.2)
        case .stand(let i):
            f.bob = 0.22 * sin(cyc(i % 4, 4)); f.hairSwing = 0.25 * sin(cyc(i % 4, 4))
            if i == 4 { f.blink = 1 }
        case .sit(let i):
            f.perch = true; f.bob = 0.15 * sin(cyc(i % 2, 2))
            f.handA = CGPoint(x: 3.2, y: -6.2); f.handB = CGPoint(x: 4.6, y: -6.0)
            if i == 2 { f.blink = 1 }
        case .doze(let i):
            f.perch = true; f.bob = -0.3 + 0.2 * CGFloat(i); f.tilt = 1.7; f.mood = .asleep
            f.handA = CGPoint(x: 5.0, y: -8.6); f.handB = CGPoint(x: 6.2, y: -8.4)
        case .reach(let i):
            let k = sin(cyc(i, 4))
            f.armA = 12; f.handB = CGPoint(x: 6.6 + 0.4 * k, y: -20.4 - 0.5 * k); f.look = 1; f.tilt = -0.6
        case .work(let i):
            let k = sin(cyc(i, 4))
            f.handA = CGPoint(x: 6.4, y: -9.4 + 0.6 * k); f.handB = CGPoint(x: 8.0, y: -9.0 - 0.6 * k); f.tilt = 0.7; f.look = 1
            if look.mood == .neutral { f.mood = .focused }
        case .wave(let i):
            let wv = sin(cyc(i, 6))
            f.bob = 0.5 * abs(sin(cyc(i, 6) / 2)); f.armA = 16; f.armB = 142 + 22 * wv; f.mood = .happy; f.look = 0; f.hairSwing = 0.35 * wv
        case .talk(let i):
            let k = sin(cyc(i, 4))
            f.armB = 52 + 22 * k; f.mood = i % 2 == 0 ? .happy : look.mood; f.look = 0.9; f.bob = 0.15 * abs(k)
        case .hold(let i):
            let k = sin(cyc(i, 4))
            f.handA = CGPoint(x: 4.0, y: -9.8 + 0.3 * k); f.handB = CGPoint(x: 6.0, y: -10.6 - 0.3 * k); f.bob = 0.12 * k
            f.mood = .happy; f.look = 0.7; f.tilt = 0.5
        case .desk(let i):
            let k: CGFloat = i % 2 == 0 ? 0.4 : -0.4
            f.perch = true; f.handA = CGPoint(x: 6.0, y: -10.4 + k); f.handB = CGPoint(x: 7.8, y: -10.2 - k); f.tilt = 0.8; f.look = 1
            if look.mood == .neutral { f.mood = .focused }
            if i == 3 { f.blink = 1 }
        case .mop(let i):
            let k = sin(cyc(i, 8))
            f.handA = CGPoint(x: 4.0 + 1.2 * k, y: -12.0); f.handB = CGPoint(x: 6.4 + 1.6 * k, y: -8.6)
            f.lean = 5 + 2 * k; f.tilt = 0.6; f.look = 1
        }
        // what she holds can set the hands
        switch carry {
        case .coffee, .phone, .film:
            if case .walk = pose { f.handB = CGPoint(x: 6.2, y: -9.0) }
            if case .stand = pose { f.handB = CGPoint(x: 6.0, y: -10.0) }
            if case .sit = pose { f.handB = CGPoint(x: 5.6, y: -11.0) }
            if carry == .phone, case .sit = pose { f.handA = CGPoint(x: 4.6, y: -11.2); f.tilt = 1.0; f.look = 1 }
            if carry == .film, case .reach = pose { break }
        case .clipboard, .folder:
            if case .walk = pose { f.handB = CGPoint(x: 5.6, y: -9.6) }
            if case .stand = pose { f.handB = CGPoint(x: 5.6, y: -10.2); f.tilt = 0.6 }
            if case .talk = pose { f.handA = CGPoint(x: 5.0, y: -9.6) }
        case .tray:
            if case .walk = pose { f.handA = CGPoint(x: 6.6, y: -9.6); f.handB = CGPoint(x: 8.2, y: -9.6) }
            if case .stand = pose { f.handA = CGPoint(x: 6.6, y: -9.6); f.handB = CGPoint(x: 8.2, y: -9.6) }
        case .tubes:
            if case .walk = pose { f.handB = CGPoint(x: 6.0, y: -9.0) }
            if case .stand = pose { f.handB = CGPoint(x: 6.0, y: -12.6); f.look = 1; f.tilt = -0.4 }
        case .flowers, .gift:
            if case .walk = pose { f.handB = CGPoint(x: 6.4, y: -9.6) }
            if case .stand = pose { f.handB = CGPoint(x: 6.4, y: -10.4) }
        case .balloon:
            if case .walk = pose { f.armB = 60 } else if case .stand = pose { f.armB = 62 } else if case .sit = pose { f.handB = CGPoint(x: 5.0, y: -12.5) }
        case .cane:
            f.handA = CGPoint(x: 5.2, y: -7.8)
        case .bag:
            break
        case .baby:
            if case .walk = pose { f.handA = CGPoint(x: 4.0, y: -9.8); f.handB = CGPoint(x: 6.0, y: -10.6) }
            if case .sit = pose { f.handA = CGPoint(x: 4.0, y: -9.4); f.handB = CGPoint(x: 6.0, y: -10.2); f.mood = .happy }
        case .mop, .none:
            break
        }
        if look.sling { f.handA = CGPoint(x: 2.0, y: -9.2) }
        return f
    }

    // MARK: The figure

    /// Where hand A (s = -1) or B (s = 1) is, in figure space (DoctorArt's sum).
    static func hand(_ f: Fig, _ s: CGFloat) -> CGPoint {
        if let h = (s < 0 ? f.handA : f.handB) { return h }
        let top = -13.0 - f.bob
        let deg = (s < 0 ? f.armA : f.armB) * .pi / 180
        return CGPoint(x: s * 4.6 + s * sin(deg) * 5.1, y: top + 1.5 + cos(deg) * 5.1)
    }

    /// Where a figure-space point lands in the canvas (feet at the origin, facing +x), DoctorArt.place's sum.
    static func place(_ f: Fig, _ look: FolkLook, _ q: CGPoint) -> CGPoint {
        let a = f.lean * .pi / 180
        let r = CGPoint(x: q.x * cos(a) - q.y * sin(a), y: q.x * sin(a) + q.y * cos(a))
        return CGPoint(x: r.x * look.scale, y: r.y * look.scale)
    }

    /// Draws one person with the soles at (0, 0), facing +x, in points.
    static func drawFigure(_ f: Fig, _ look: FolkLook, carry: FolkCarry) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.scaleBy(x: look.scale, y: look.scale)
        defer { g.restoreGState() }
        let skin = skins[min(look.skin, skins.count - 1)]
        let hairC = hairs[min(look.hairColor, hairs.count - 1)]

        // shadow (flat on the floor)
        NSColor.black.withAlphaComponent(0.22).setFill()
        NSBezierPath(ovalIn: NSRect(x: f.perch ? -5.0 : -5.6, y: -0.9, width: f.perch ? 13.0 : 11.2, height: 2.0)).fill()
        g.rotate(by: f.lean * .pi / 180)

        let bareLegs = look.top == .patient || look.top == .dress
        let trousers = bareLegs ? skin.0 : look.legs
        let trousersBack = bareLegs ? skin.1 : darker(look.legs, 0.18)
        let shoe = look.top == .patient ? rgb(0.80, 0.86, 0.96) : look.shoes
        // legs
        if f.perch {
            for s in [CGFloat(-1), 1] {
                let knee = CGPoint(x: 5.0 + 0.6 * s, y: -4.9)
                let foot = CGPoint(x: 5.4 + 0.6 * s, y: -1.7)
                limb(CGPoint(x: s * 1.4, y: -5.0), knee, width: bareLegs ? 2.0 : 2.6, fill: s < 0 ? trousersBack : trousers)
                limb(knee, foot, width: bareLegs ? 1.8 : 2.4, fill: s < 0 ? trousersBack : trousers)
                solid(NSBezierPath(ovalIn: NSRect(x: foot.x - 1.5 + 0.6, y: foot.y - 0.3, width: 3.6, height: 2.1)), shoe, line: 0.6)
            }
        } else {
            for s in [CGFloat(-1), 1] {
                let phase = s < 0 ? f.stride : -f.stride
                let dx = 1.3 * phase
                let lift = 1.3 * max(0, phase)
                let hip = CGPoint(x: s * 2.0, y: -4.8)
                let foot = CGPoint(x: s * 2.0 + dx, y: -1.7 - lift)
                limb(hip, foot, width: bareLegs ? 1.9 : 2.6, fill: look.top == .scrubs || look.top == .coat ? look.legs : (s < 0 ? trousersBack : trousers))
                solid(NSBezierPath(ovalIn: NSRect(x: foot.x - 1.5 + 0.6, y: foot.y - 0.3, width: 3.6, height: 2.1)), shoe, line: 0.6)
            }
        }

        let top = -13.0 - f.bob
        var hem = -3.6 - f.bob
        switch look.top {
        case .coat, .scrubs: break
        case .gown: hem = -2.4 - f.bob
        case .patient: hem = -3.0 - f.bob
        case .dress: hem = -2.0 - f.bob
        case .shirt, .polo: hem = -4.6 - f.bob
        case .jacket: hem = -4.2 - f.bob
        }
        if f.perch { hem = min(hem, -4.4 - f.bob) }

        let cloth = look.top == .coat ? DoctorArt.coatTop : look.topColor
        let shortSleeves = look.top == .scrubs || look.top == .patient || !look.longSleeves && (look.top == .shirt || look.top == .polo || look.top == .dress)
        let gloves = look.top == .gown

        func arm(_ s: CGFloat, limb drawLimb: Bool = true, hand drawHand: Bool = true) {
            let shoulder = CGPoint(x: s * 4.6, y: top + 1.5)
            let hand = FolkArt.hand(f, s)
            if drawLimb {
                if shortSleeves {
                    limb(shoulder, hand, width: 2.2, fill: skin.0)
                    limb(shoulder, CGPoint(x: shoulder.x + (hand.x - shoulder.x) * 0.38, y: shoulder.y + (hand.y - shoulder.y) * 0.38),
                         width: 2.7, fill: look.top == .scrubs ? lighter(look.topColor, 0.12) : cloth)
                } else {
                    limb(shoulder, hand, width: 2.5, fill: cloth)
                    if let st = look.stripe {
                        let m = CGPoint(x: shoulder.x + (hand.x - shoulder.x) * 0.62, y: shoulder.y + (hand.y - shoulder.y) * 0.62)
                        let n = CGPoint(x: shoulder.x + (hand.x - shoulder.x) * 0.74, y: shoulder.y + (hand.y - shoulder.y) * 0.74)
                        let b = NSBezierPath(); b.move(to: m); b.line(to: n); b.lineWidth = 2.5; st.setStroke(); b.stroke()
                    }
                }
            }
            guard drawHand else { return }
            solid(dot(hand, 1.35), gloves ? rgb(0.86, 0.93, 0.98) : skin.0, line: 0.55)
        }

        if look.sling { arm(-1) }                           // the sling arm sits over the coat; drawn below with its sling

        // the body
        switch look.top {
        case .coat:
            let coat = NSBezierPath(roundedRect: NSRect(x: -5.0, y: top, width: 10.0, height: hem - top), xRadius: 2.2, yRadius: 2.2)
            solid(coat, DoctorArt.coatTop, DoctorArt.coatBot)
            let vee = NSBezierPath()
            vee.move(to: CGPoint(x: -2.1, y: top + 0.1)); vee.line(to: CGPoint(x: 2.1, y: top + 0.1)); vee.line(to: CGPoint(x: 0, y: top + 3.9)); vee.close()
            solid(vee, look.under, line: 0.55)
            ink.withAlphaComponent(0.35).setStroke()
            let seam = NSBezierPath(); seam.move(to: CGPoint(x: 0, y: top + 4.4)); seam.line(to: CGPoint(x: 0, y: hem - 0.3)); seam.lineWidth = 0.5; seam.stroke()
            let pocket = NSBezierPath(roundedRect: NSRect(x: -3.9, y: top + 5.2, width: 2.3, height: 1.9), xRadius: 0.4, yRadius: 0.4)
            pocket.lineWidth = 0.5; pocket.stroke()
            DoctorArt.steth.setStroke()
            let pen = NSBezierPath(); pen.move(to: CGPoint(x: -3.1, y: top + 4.7)); pen.line(to: CGPoint(x: -3.1, y: top + 5.9)); pen.lineWidth = 0.6; pen.stroke()
        case .scrubs:
            let shirt = NSBezierPath(roundedRect: NSRect(x: -4.8, y: top, width: 9.6, height: hem - top - 0.7), xRadius: 2.0, yRadius: 2.0)
            solid(shirt, lighter(look.topColor, 0.12), look.topColor)
            let vee = NSBezierPath()
            vee.move(to: CGPoint(x: -1.9, y: top + 0.1)); vee.line(to: CGPoint(x: 1.9, y: top + 0.1)); vee.line(to: CGPoint(x: 0, y: top + 3.0)); vee.close()
            solid(vee, skin.0, line: 0.55)
            darker(look.topColor, 0.3).setStroke()
            let pocket = NSBezierPath(roundedRect: NSRect(x: -3.9, y: top + 5.2, width: 2.3, height: 1.9), xRadius: 0.4, yRadius: 0.4)
            pocket.lineWidth = 0.5; pocket.stroke()
        case .gown:
            let gown = NSBezierPath()
            gown.move(to: CGPoint(x: -4.6, y: top + 1.4))
            gown.curve(to: CGPoint(x: -1.8, y: top), controlPoint1: CGPoint(x: -4.6, y: top + 0.3), controlPoint2: CGPoint(x: -3.4, y: top))
            gown.line(to: CGPoint(x: 1.8, y: top))
            gown.curve(to: CGPoint(x: 4.6, y: top + 1.4), controlPoint1: CGPoint(x: 3.4, y: top), controlPoint2: CGPoint(x: 4.6, y: top + 0.3))
            gown.line(to: CGPoint(x: 5.6, y: hem)); gown.line(to: CGPoint(x: -5.6, y: hem)); gown.close()
            solid(gown, lighter(look.topColor, 0.1), darker(look.topColor, 0.1))
            darker(look.topColor, 0.3).setStroke()
            let tie = NSBezierPath(); tie.move(to: CGPoint(x: -4.9, y: top + 6.6)); tie.line(to: CGPoint(x: 4.9, y: top + 6.6)); tie.lineWidth = 0.5; tie.stroke()
        case .patient:
            let gown = NSBezierPath(roundedRect: NSRect(x: -5.0, y: top, width: 10.0, height: hem - top), xRadius: 2.2, yRadius: 2.2)
            solid(gown, rgb(0.78, 0.88, 0.98), rgb(0.62, 0.76, 0.92))
            NSGraphicsContext.saveGraphicsState(); gown.addClip()
            rgb(0.36, 0.52, 0.82, 0.7).setFill()
            for i in 0..<10 { dot(CGPoint(x: -3.6 + CGFloat(i % 4) * 2.4 + CGFloat((i / 4) % 2) * 1.2, y: top + 2.0 + CGFloat(i / 4) * 2.6), 0.42).fill() }
            NSGraphicsContext.restoreGraphicsState()
        case .shirt, .polo, .jacket:
            let shirt = NSBezierPath(roundedRect: NSRect(x: -4.9, y: top, width: 9.8, height: hem - top), xRadius: 2.0, yRadius: 2.0)
            solid(shirt, lighter(look.topColor, 0.1), darker(look.topColor, 0.12))
            if look.top == .polo {
                let collar = NSBezierPath()
                collar.move(to: CGPoint(x: -2.4, y: top + 0.2)); collar.line(to: CGPoint(x: 0, y: top + 1.8)); collar.line(to: CGPoint(x: 2.4, y: top + 0.2))
                collar.lineWidth = 0.9; lighter(look.topColor, 0.45).setStroke(); collar.stroke()
            } else if look.top == .jacket {
                ink.withAlphaComponent(0.4).setStroke()
                let zip = NSBezierPath(); zip.move(to: CGPoint(x: 0, y: top + 0.8)); zip.line(to: CGPoint(x: 0, y: hem - 0.3)); zip.lineWidth = 0.45; zip.stroke()
            } else {
                let neck = NSBezierPath()
                neck.move(to: CGPoint(x: -1.6, y: top + 0.1))
                neck.curve(to: CGPoint(x: 1.6, y: top + 0.1), controlPoint1: CGPoint(x: -1.2, y: top + 1.8), controlPoint2: CGPoint(x: 1.2, y: top + 1.8))
                neck.close(); solid(neck, skin.0, line: 0.5)
            }
            if let st = look.stripe {
                st.setFill(); NSRect(x: -4.6, y: top + 5.4, width: 9.2, height: 1.1).fill()
                rgb(1, 1, 1).setFill()
                NSRect(x: 1.4, y: top + 2.0, width: 2.2, height: 0.7).fill(); NSRect(x: 2.15, y: top + 1.25, width: 0.7, height: 2.2).fill()
            }
        case .dress:
            let dress = NSBezierPath()
            dress.move(to: CGPoint(x: -4.4, y: top + 1.4))
            dress.curve(to: CGPoint(x: -1.8, y: top), controlPoint1: CGPoint(x: -4.4, y: top + 0.3), controlPoint2: CGPoint(x: -3.4, y: top))
            dress.line(to: CGPoint(x: 1.8, y: top))
            dress.curve(to: CGPoint(x: 4.4, y: top + 1.4), controlPoint1: CGPoint(x: 3.4, y: top), controlPoint2: CGPoint(x: 4.4, y: top + 0.3))
            dress.line(to: CGPoint(x: 5.8, y: hem)); dress.line(to: CGPoint(x: -5.8, y: hem)); dress.close()
            solid(dress, lighter(look.topColor, 0.1), darker(look.topColor, 0.12))
            let neck = NSBezierPath()
            neck.move(to: CGPoint(x: -1.6, y: top + 0.1))
            neck.curve(to: CGPoint(x: 1.6, y: top + 0.1), controlPoint1: CGPoint(x: -1.2, y: top + 1.8), controlPoint2: CGPoint(x: 1.2, y: top + 1.8))
            neck.close(); solid(neck, skin.0, line: 0.5)
        }

        // stethoscope round the neck
        if look.steth {
            DoctorArt.steth.setStroke()
            for s in [CGFloat(-1), 1] {
                let tube = NSBezierPath()
                tube.move(to: CGPoint(x: s * 2.3, y: top + 0.2))
                tube.curve(to: CGPoint(x: 0.7, y: top + 5.2), controlPoint1: CGPoint(x: s * 3.4, y: top + 3.0), controlPoint2: CGPoint(x: s * 1.8, y: top + 5.0))
                tube.lineWidth = 0.95; tube.lineCapStyle = .round; tube.stroke()
            }
            solid(dot(CGPoint(x: 0.7, y: top + 5.9), 1.15), rgb(0.88, 0.92, 0.97), line: 0.5)
        }

        // the bag hangs from hand A (behind the arm), the cane goes to the floor
        if carry == .bag {
            let h = FolkArt.hand(f, -1)
            solid(NSBezierPath(roundedRect: NSRect(x: h.x - 2.2, y: h.y + 0.6, width: 4.4, height: 3.6), xRadius: 1.0, yRadius: 1.0), rgb(0.62, 0.30, 0.36), line: 0.5)
        }
        if carry == .cane {
            let h = FolkArt.hand(f, -1)
            limb(CGPoint(x: h.x + 0.2, y: h.y - 0.8), CGPoint(x: h.x + 1.4, y: 0), width: 0.7, fill: rgb(0.55, 0.36, 0.20))
        }
        if carry == .mop { drawMop(f, behind: true) }

        if !look.sling { arm(-1) }
        if look.sling {
            // the white sling across the chest, the hand resting in it
            let h = FolkArt.hand(f, -1)
            solid(NSBezierPath(roundedRect: NSRect(x: h.x - 3.4, y: h.y - 1.0, width: 5.6, height: 2.2), xRadius: 1.0, yRadius: 1.0), .white, line: 0.5)
            NSColor.white.setStroke()
            let strap = NSBezierPath(); strap.move(to: CGPoint(x: h.x + 1.6, y: h.y - 0.8)); strap.line(to: CGPoint(x: 2.0, y: top + 0.4)); strap.lineWidth = 0.8; strap.stroke()
        }
        arm(1)

        // head
        let cy = -17.5 - f.bob + f.tilt
        drawHead(look, f, cy: cy, skin: skin, hair: hairC)

        // what is held, in front
        drawCarry(carry, f, look)
        if carry == .mop { drawMop(f, behind: false) }
    }

    // MARK: Heads

    private static func drawHead(_ look: FolkLook, _ f: Fig, cy: CGFloat, skin: (NSColor, NSColor), hair: (NSColor, NSColor)) {
        let head = NSBezierPath(ovalIn: NSRect(x: -4.9, y: cy - 4.5, width: 9.8, height: 9.0))
        // behind the head
        switch look.hair {
        case .ponytail: hairBehind(cy: cy, swing: f.hairSwing, hair: hair, tail: true, length: 5.7)
        case .long: hairBehind(cy: cy, swing: f.hairSwing, hair: hair, tail: false, length: 7.4)
        case .bob:
            let b = NSBezierPath(ovalIn: NSRect(x: -5.7, y: cy - 5.2, width: 11.4, height: 9.6))
            solid(b, hair.0, hair.1, line: 0.6)
        case .curly:
            let c = NSBezierPath()
            for i in 0..<9 {
                let a = CGFloat(i) / 9 * 2 * .pi - .pi / 2
                c.append(dot(CGPoint(x: 4.6 * cos(a), y: cy - 0.6 + 4.6 * sin(a) * 0.95), 2.0))
            }
            solid(c, hair.0, hair.1, line: 0.5)
        case .bun:
            solid(dot(CGPoint(x: -2.6, y: cy - 4.8), 2.2), hair.0, hair.1, line: 0.6)
        case .hijab:
            let scarf = NSBezierPath()
            scarf.move(to: CGPoint(x: -5.8, y: cy + 6.2))
            scarf.curve(to: CGPoint(x: 0, y: cy - 6.1), controlPoint1: CGPoint(x: -7.0, y: cy + 0.5), controlPoint2: CGPoint(x: -5.4, y: cy - 6.1))
            scarf.curve(to: CGPoint(x: 5.8, y: cy + 6.2), controlPoint1: CGPoint(x: 5.4, y: cy - 6.1), controlPoint2: CGPoint(x: 7.0, y: cy + 0.5))
            scarf.close()
            solid(scarf, lighter(look.scarf, 0.1), darker(look.scarf, 0.12), line: 0.6)
        default: break
        }

        if look.hair == .hijab {
            // the face inside the scarf
            let face = NSBezierPath(ovalIn: NSRect(x: -3.9, y: cy - 3.4, width: 7.8, height: 7.6))
            solid(face, skin.0, skin.1, line: 0.6)
            darker(look.scarf, 0.25).setStroke()
            let edge = NSBezierPath(ovalIn: NSRect(x: -4.1, y: cy - 3.6, width: 8.2, height: 8.0)); edge.lineWidth = 0.5; edge.stroke()
        } else {
            solid(head, skin.0, skin.1)
            NSGraphicsContext.saveGraphicsState()
            head.addClip()
            switch look.hair {
            case .ponytail, .long, .bob, .bun:
                let fringe = NSBezierPath()
                fringe.move(to: CGPoint(x: -5.6, y: cy + 2.2))
                fringe.curve(to: CGPoint(x: -0.9, y: cy - 2.5), controlPoint1: CGPoint(x: -5.2, y: cy - 1.0), controlPoint2: CGPoint(x: -3.0, y: cy - 2.9))
                fringe.curve(to: CGPoint(x: 5.6, y: cy + 1.4), controlPoint1: CGPoint(x: 1.6, y: cy - 2.3), controlPoint2: CGPoint(x: 4.6, y: cy - 0.5))
                let hairline = fringe.copy() as! NSBezierPath
                fringe.line(to: CGPoint(x: 5.6, y: cy - 6)); fringe.line(to: CGPoint(x: -5.6, y: cy - 6)); fringe.close()
                gradient(fringe, hair.0, hair.1)
                darker(hair.1, 0.3).withAlphaComponent(0.8).setStroke()
                hairline.lineWidth = 0.7; hairline.stroke()
                NSColor.white.withAlphaComponent(0.30).setFill()
                NSBezierPath(ovalIn: NSRect(x: -3.4, y: cy - 4.1, width: 3.4, height: 1.0)).fill()
            case .short, .buzz, .curly:
                let cap = NSBezierPath()
                let low: CGFloat = look.hair == .buzz ? -1.6 : -0.6
                cap.move(to: CGPoint(x: -5.6, y: cy + 1.0))
                cap.curve(to: CGPoint(x: 5.6, y: cy + low), controlPoint1: CGPoint(x: -3.2, y: cy - 2.6), controlPoint2: CGPoint(x: 2.4, y: cy - 3.3))
                cap.line(to: CGPoint(x: 5.6, y: cy - 6)); cap.line(to: CGPoint(x: -5.6, y: cy - 6)); cap.close()
                gradient(cap, hair.0, hair.1)
                if look.hair != .buzz {
                    NSColor.white.withAlphaComponent(0.25).setFill()
                    NSBezierPath(ovalIn: NSRect(x: -2.6, y: cy - 4.2, width: 3.2, height: 0.9)).fill()
                }
                // the sideburn by the ear (the far side of the face)
                hair.1.setFill()
                NSBezierPath(rect: NSRect(x: -5.0, y: cy - 1, width: 1.2, height: 2.6)).fill()
            case .bald:
                hair.0.setFill()
                NSBezierPath(ovalIn: NSRect(x: -5.6, y: cy - 1.6, width: 2.6, height: 4.0)).fill()
                NSBezierPath(ovalIn: NSRect(x: 3.6, y: cy - 1.2, width: 2.0, height: 3.0)).fill()
                NSColor.white.withAlphaComponent(0.35).setFill()
                NSBezierPath(ovalIn: NSRect(x: -2.2, y: cy - 4.0, width: 3.4, height: 1.2)).fill()
            case .cap:
                let cap = NSBezierPath()
                cap.move(to: CGPoint(x: -5.6, y: cy - 0.4))
                cap.curve(to: CGPoint(x: 5.6, y: cy - 0.8), controlPoint1: CGPoint(x: -3.0, y: cy - 1.4), controlPoint2: CGPoint(x: 3.0, y: cy - 1.6))
                cap.line(to: CGPoint(x: 5.6, y: cy - 6)); cap.line(to: CGPoint(x: -5.6, y: cy - 6)); cap.close()
                gradient(cap, lighter(look.scarf, 0.15), look.scarf)
                lighter(look.scarf, 0.55).setFill()
                for i in 0..<4 { dot(CGPoint(x: -3.0 + CGFloat(i) * 2.0, y: cy - 3.0 + CGFloat(i % 2) * 0.8), 0.35).fill() }
            case .hijab: break
            }
            NSGraphicsContext.restoreGraphicsState()
            ink.setStroke(); head.lineWidth = 0.7; head.stroke()
            if look.hair == .ponytail { solid(dot(CGPoint(x: -4.5, y: cy - 1.9), 1.15), look.scrunchie ?? DoctorArt.scrunchie, line: 0.5) }
            if look.hair == .cap {
                // the cap's ties at the back
                look.scarf.setStroke()
                let tie = NSBezierPath(); tie.move(to: CGPoint(x: -4.8, y: cy - 1.2)); tie.line(to: CGPoint(x: -6.4, y: cy + 0.6)); tie.lineWidth = 0.7; tie.stroke()
            }
        }
        drawFace(look, f, cy: cy)
    }

    /// DoctorArt's long locks and ponytail.
    private static func hairBehind(cy: CGFloat, swing: CGFloat, hair: (NSColor, NSColor), tail: Bool, length: CGFloat) {
        for s in [CGFloat(-1), 1] {
            let lock = NSBezierPath()
            lock.move(to: CGPoint(x: s * 4.2, y: cy - 2.2))
            lock.curve(to: CGPoint(x: s * 5.6, y: cy + length), controlPoint1: CGPoint(x: s * 6.3, y: cy - 0.6), controlPoint2: CGPoint(x: s * 6.5, y: cy + length - 2.4))
            lock.curve(to: CGPoint(x: s * 3.3, y: cy + length - 0.2), controlPoint1: CGPoint(x: s * 5.1, y: cy + length + 1.1), controlPoint2: CGPoint(x: s * 3.7, y: cy + length + 0.8))
            lock.close()
            solid(lock, hair.0, hair.1, line: 0.6)
        }
        guard tail else { return }
        let base = CGPoint(x: -4.3, y: cy - 1.9)
        let ang = (22 + 24 * swing) * .pi / 180
        let len: CGFloat = 7.6
        let dir = CGPoint(x: -sin(ang), y: cos(ang))
        let nrm = CGPoint(x: -dir.y, y: dir.x)
        func P(_ along: CGFloat, _ across: CGFloat) -> CGPoint {
            CGPoint(x: base.x + dir.x * along + nrm.x * across, y: base.y + dir.y * along + nrm.y * across)
        }
        let t = NSBezierPath()
        t.move(to: P(0, -1.2))
        t.curve(to: P(len, 0), controlPoint1: P(len * 0.35, -2.9), controlPoint2: P(len * 0.8, -1.9))
        t.curve(to: P(0, 1.2), controlPoint1: P(len * 0.8, 1.9), controlPoint2: P(len * 0.35, 2.9))
        t.close()
        solid(t, hair.0, hair.1, line: 0.6)
        NSColor.white.withAlphaComponent(0.28).setStroke()
        let strand = NSBezierPath(); strand.move(to: P(1.2, -0.7)); strand.curve(to: P(len * 0.75, -0.4), controlPoint1: P(len * 0.3, -1.6), controlPoint2: P(len * 0.6, -1.2))
        strand.lineWidth = 0.5; strand.lineCapStyle = .round; strand.stroke()
    }

    /// DoctorArt's face, with glasses, a moustache, a beard or a surgical mask.
    private static func drawFace(_ look: FolkLook, _ f: Fig, cy: CGFloat) {
        let ey = cy + 1.3, ex: CGFloat = look.hair == .hijab ? 1.7 : 1.95
        let lk = f.look * 0.55
        faceInk.setFill(); faceInk.setStroke()
        switch f.mood {
        case .happy:
            for s in [CGFloat(-1), 1] {
                let a = NSBezierPath()
                a.move(to: CGPoint(x: s * ex + lk - 0.95, y: ey + 0.35))
                a.curve(to: CGPoint(x: s * ex + lk + 0.95, y: ey + 0.35),
                        controlPoint1: CGPoint(x: s * ex + lk - 0.4, y: ey - 1.0), controlPoint2: CGPoint(x: s * ex + lk + 0.4, y: ey - 1.0))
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
            for s in [CGFloat(-1), 1] {
                let a = NSBezierPath()
                a.move(to: CGPoint(x: s * ex + s * 0.9, y: ey - 0.7)); a.line(to: CGPoint(x: s * ex - s * 0.5, y: ey)); a.line(to: CGPoint(x: s * ex + s * 0.9, y: ey + 0.7))
                a.lineWidth = 0.65; a.lineCapStyle = .round; a.lineJoinStyle = .round; faceInk.setStroke(); a.stroke()
            }
        default:
            let r: CGFloat = f.mood == .surprised ? 1.05 : 0.82
            var open = 1 - f.blink
            if f.mood == .sleepy { open *= 0.45 }
            let dy: CGFloat = f.mood == .focused ? 0.35 : 0
            for s in [CGFloat(-1), 1] {
                let h = max(0.3, 2 * r * open)
                faceInk.setFill()
                NSBezierPath(ovalIn: NSRect(x: s * ex + lk - r, y: ey + dy - h / 2, width: 2 * r, height: h)).fill()
                if open > 0.5 && f.mood != .sleepy {
                    NSColor.white.setFill()
                    NSBezierPath(ovalIn: NSRect(x: s * ex + lk - 0.05, y: ey + dy - h / 2 + 0.15, width: 0.55, height: 0.55)).fill()
                }
            }
        }
        if look.glasses {
            ink.setStroke()
            for s in [CGFloat(-1), 1] {
                let r = dot(CGPoint(x: s * ex + lk * 0.5, y: ey), 1.45)
                r.lineWidth = 0.55; r.stroke()
            }
            let bridge = NSBezierPath(); bridge.move(to: CGPoint(x: -0.5, y: ey)); bridge.line(to: CGPoint(x: 0.5, y: ey)); bridge.lineWidth = 0.5; bridge.stroke()
        }
        if look.mask {
            let m = NSBezierPath(roundedRect: NSRect(x: -3.6, y: ey + 1.0, width: 7.2, height: 3.4), xRadius: 1.4, yRadius: 1.4)
            solid(m, rgb(0.72, 0.90, 0.94), rgb(0.56, 0.80, 0.86), line: 0.5)
            rgb(0.40, 0.62, 0.70).setStroke()
            let pleat = NSBezierPath(); pleat.move(to: CGPoint(x: -2.6, y: ey + 2.6)); pleat.line(to: CGPoint(x: 2.6, y: ey + 2.6)); pleat.lineWidth = 0.35; pleat.stroke()
            return
        }
        DoctorArt.blush.withAlphaComponent(look.moustache || look.beard ? 0.35 : 0.75).setFill()
        for s in [CGFloat(-1), 1] {
            NSBezierPath(ovalIn: NSRect(x: s * 3.0 - 0.75, y: ey + 1.05, width: 1.5, height: 0.9)).fill()
        }
        if look.beard {
            let b = NSBezierPath()
            b.move(to: CGPoint(x: -4.4, y: cy + 0.8))
            b.curve(to: CGPoint(x: 4.4, y: cy + 0.8), controlPoint1: CGPoint(x: -3.6, y: cy + 6.4), controlPoint2: CGPoint(x: 3.6, y: cy + 6.4))
            b.curve(to: CGPoint(x: -4.4, y: cy + 0.8), controlPoint1: CGPoint(x: 2.6, y: cy + 3.6), controlPoint2: CGPoint(x: -2.6, y: cy + 3.6))
            hairs[min(look.hairColor, hairs.count - 1)].1.withAlphaComponent(0.85).setFill(); b.fill()
        }
        let my = cy + 3.15
        if look.moustache {
            hairs[min(look.hairColor, hairs.count - 1)].1.setFill()
            NSBezierPath(roundedRect: NSRect(x: -1.6, y: my - 1.05, width: 3.2, height: 0.9), xRadius: 0.45, yRadius: 0.45).fill()
        }
        faceInk.setStroke(); faceInk.setFill()
        switch f.mood {
        case .happy:
            let m = NSBezierPath()
            m.move(to: CGPoint(x: -1.1, y: my)); m.line(to: CGPoint(x: 1.1, y: my))
            m.curve(to: CGPoint(x: -1.1, y: my), controlPoint1: CGPoint(x: 1.0, y: my + 1.7), controlPoint2: CGPoint(x: -1.0, y: my + 1.7))
            m.fill()
        case .surprised:
            NSBezierPath(ovalIn: NSRect(x: -0.55, y: my - 0.1, width: 1.1, height: 1.3)).fill()
        case .sleepy, .asleep:
            let m = NSBezierPath(); m.move(to: CGPoint(x: -0.6, y: my + 0.3)); m.line(to: CGPoint(x: 0.6, y: my + 0.3))
            m.lineWidth = 0.6; m.lineCapStyle = .round; m.stroke()
        case .dismay, .stern:
            let m = NSBezierPath()
            m.move(to: CGPoint(x: -0.9, y: my + 0.7)); m.curve(to: CGPoint(x: 0.9, y: my + 0.7), controlPoint1: CGPoint(x: -0.4, y: my - 0.1), controlPoint2: CGPoint(x: 0.4, y: my - 0.1))
            m.lineWidth = 0.65; m.lineCapStyle = .round; m.stroke()
        default:
            let m = NSBezierPath()
            m.move(to: CGPoint(x: -0.9, y: my)); m.curve(to: CGPoint(x: 0.9, y: my), controlPoint1: CGPoint(x: -0.4, y: my + 0.8), controlPoint2: CGPoint(x: 0.4, y: my + 0.8))
            m.lineWidth = 0.65; m.lineCapStyle = .round; m.stroke()
        }
    }

    // MARK: What they hold

    private static func drawMop(_ f: Fig, behind: Bool) {
        let a = hand(f, -1), b = hand(f, 1)
        let dx = b.x - a.x, dy = b.y - a.y
        let k = (0 - a.y) / max(dy, 0.1)
        let foot = CGPoint(x: a.x + dx * k, y: -0.6)
        if behind {
            limb(CGPoint(x: a.x - dx * 0.5, y: a.y - dy * 0.5), foot, width: 0.8, fill: rgb(0.86, 0.70, 0.36))
        } else {
            // the mop head on the floor and its grey strands
            solid(NSBezierPath(roundedRect: NSRect(x: foot.x - 3.0, y: -1.8, width: 6.0, height: 1.8), xRadius: 0.8, yRadius: 0.8), rgb(0.90, 0.90, 0.86), line: 0.5)
        }
    }

    private static func drawCarry(_ c: FolkCarry, _ f: Fig, _ look: FolkLook) {
        let h = hand(f, 1)
        switch c {
        case .coffee:
            // a paper cup, a white lid, a brown sleeve
            let cup = NSBezierPath()
            cup.move(to: CGPoint(x: h.x - 1.4, y: h.y - 3.4)); cup.line(to: CGPoint(x: h.x + 1.4, y: h.y - 3.4))
            cup.line(to: CGPoint(x: h.x + 1.0, y: h.y + 0.6)); cup.line(to: CGPoint(x: h.x - 1.0, y: h.y + 0.6)); cup.close()
            solid(cup, .white, line: 0.5)
            rgb(0.62, 0.40, 0.24).setFill(); NSRect(x: h.x - 1.3, y: h.y - 2.0, width: 2.6, height: 1.2).fill()
            solid(NSBezierPath(roundedRect: NSRect(x: h.x - 1.7, y: h.y - 4.1, width: 3.4, height: 0.9), xRadius: 0.4, yRadius: 0.4), rgb(0.92, 0.92, 0.95), line: 0.4)
            solid(dot(h, 1.3), skins[min(look.skin, skins.count - 1)].0, line: 0.5)
        case .clipboard, .folder:
            let r = NSRect(x: h.x - 1.2, y: h.y - 4.4, width: 3.6, height: 4.8)
            solid(NSBezierPath(roundedRect: r, xRadius: 0.4, yRadius: 0.4), c == .folder ? rgb(0.98, 0.78, 0.30) : rgb(0.72, 0.50, 0.30), line: 0.5)
            if c == .clipboard {
                NSColor.white.setFill(); NSRect(x: r.minX + 0.5, y: r.minY + 0.8, width: r.width - 1.0, height: r.height - 1.3).fill()
                ink.withAlphaComponent(0.5).setFill()
                for i in 0..<3 { NSRect(x: r.minX + 0.9, y: r.minY + 1.5 + CGFloat(i) * 1.0, width: r.width - 1.8, height: 0.3).fill() }
                rgb(0.6, 0.62, 0.68).setFill(); NSRect(x: r.midX - 0.7, y: r.minY - 0.2, width: 1.4, height: 0.8).fill()
            }
            solid(dot(h, 1.3), skins[min(look.skin, skins.count - 1)].0, line: 0.5)
        case .tray:
            let a = hand(f, -1)
            let tray = NSRect(x: a.x - 1.5, y: a.y - 1.4, width: h.x - a.x + 4.5, height: 0.9)
            solid(NSBezierPath(roundedRect: tray, xRadius: 0.4, yRadius: 0.4), rgb(0.80, 0.52, 0.30), line: 0.45)
            solid(NSBezierPath(roundedRect: NSRect(x: tray.minX + 0.8, y: tray.minY - 2.2, width: 1.8, height: 2.2), xRadius: 0.4, yRadius: 0.4), .white, line: 0.4)
            solid(NSBezierPath(ovalIn: NSRect(x: tray.minX + 3.2, y: tray.minY - 1.3, width: 3.0, height: 1.4)), rgb(0.96, 0.82, 0.48), line: 0.4)
        case .tubes:
            let base = NSRect(x: h.x - 2.4, y: h.y - 1.6, width: 5.6, height: 1.2)
            for i in 0..<4 {
                let tube = NSRect(x: base.minX + 0.5 + CGFloat(i) * 1.3, y: base.minY - 3.6, width: 0.9, height: 4.2)
                solid(NSBezierPath(roundedRect: tube, xRadius: 0.45, yRadius: 0.45), LabSortArt.reagent([0, 1, 3, 2][i]).color, line: 0.35)
            }
            solid(NSBezierPath(roundedRect: base, xRadius: 0.3, yRadius: 0.3), rgb(0.85, 0.86, 0.92), line: 0.4)
            solid(dot(h, 1.3), skins[min(look.skin, skins.count - 1)].0, line: 0.5)
        case .flowers, .gift:
            if c == .flowers {
                rgb(0.30, 0.62, 0.30).setStroke()
                for dxs in [-1.0, 0.0, 1.0] as [CGFloat] {
                    let s = NSBezierPath(); s.move(to: CGPoint(x: h.x, y: h.y + 0.5)); s.line(to: CGPoint(x: h.x + dxs * 1.3 + 0.8, y: h.y - 4.2)); s.lineWidth = 0.5; s.stroke()
                }
                let blossoms: [(CGFloat, CGFloat, NSColor)] = [(-0.6, -4.6, rgb(1, 0.36, 0.52)), (1.6, -5.0, rgb(1, 0.86, 0.30)), (0.6, -6.2, rgb(1, 0.56, 0.70)), (2.6, -3.8, rgb(0.96, 0.96, 1))]
                for (bx, by, col) in blossoms { solid(dot(CGPoint(x: h.x + bx, y: h.y + by), 1.15), col, line: 0.4) }
                let wrap = NSBezierPath()
                wrap.move(to: CGPoint(x: h.x - 1.8, y: h.y - 2.6)); wrap.line(to: CGPoint(x: h.x + 2.6, y: h.y - 2.6)); wrap.line(to: CGPoint(x: h.x + 0.4, y: h.y + 1.4)); wrap.close()
                solid(wrap, rgb(0.98, 0.92, 0.96), line: 0.4)
            } else {
                let box = NSRect(x: h.x - 1.8, y: h.y - 1.0, width: 3.6, height: 4.0)
                solid(NSBezierPath(roundedRect: box, xRadius: 0.4, yRadius: 0.4), rgb(0.96, 0.46, 0.62), line: 0.45)
                NSColor.white.setFill(); NSRect(x: box.midX - 0.3, y: box.minY, width: 0.6, height: box.height).fill()
            }
            solid(dot(h, 1.3), skins[min(look.skin, skins.count - 1)].0, line: 0.5)
        case .phone:
            let r = NSRect(x: h.x - 0.9, y: h.y - 2.4, width: 1.8, height: 2.9)
            solid(NSBezierPath(roundedRect: r, xRadius: 0.4, yRadius: 0.4), rgb(0.12, 0.12, 0.16), line: 0.35)
            rgb(0.55, 0.82, 1.0).setFill(); NSRect(x: r.minX + 0.3, y: r.minY + 0.3, width: r.width - 0.6, height: r.height - 0.8).fill()
            solid(dot(h, 1.2), skins[min(look.skin, skins.count - 1)].0, line: 0.5)
        case .film:
            let r = NSRect(x: h.x - 0.6, y: h.y - 5.8, width: 4.8, height: 5.6)
            solid(NSBezierPath(rect: r), rgb(0.18, 0.22, 0.30), line: 0.4)
            rgb(0.80, 0.90, 1.0, 0.85).setStroke()
            for i in 0..<3 { let rib = NSBezierPath(); rib.move(to: CGPoint(x: r.minX + 0.8, y: r.minY + 1.5 + CGFloat(i) * 1.3)); rib.curve(to: CGPoint(x: r.maxX - 0.8, y: r.minY + 1.5 + CGFloat(i) * 1.3), controlPoint1: CGPoint(x: r.midX, y: r.minY + 0.6 + CGFloat(i) * 1.3), controlPoint2: CGPoint(x: r.midX, y: r.minY + 0.6 + CGFloat(i) * 1.3)); rib.lineWidth = 0.4; rib.stroke() }
            solid(dot(h, 1.3), skins[min(look.skin, skins.count - 1)].0, line: 0.5)
        case .baby(let pink):
            let a = hand(f, -1)
            let c = CGPoint(x: (a.x + h.x) / 2 + 0.6, y: min(a.y, h.y) - 1.4)
            let bundle = NSBezierPath(roundedRect: NSRect(x: c.x - 3.2, y: c.y - 1.6, width: 6.4, height: 3.4), xRadius: 1.7, yRadius: 1.7)
            solid(bundle, pink ? rgb(1, 0.80, 0.88) : rgb(0.78, 0.88, 1), pink ? rgb(0.96, 0.64, 0.76) : rgb(0.60, 0.74, 0.96), line: 0.45)
            solid(dot(CGPoint(x: c.x + 2.4, y: c.y - 0.6), 1.5), skins[1].0, line: 0.45)
            faceInk.setFill(); dot(CGPoint(x: c.x + 2.9, y: c.y - 0.8), 0.25).fill()
            solid(dot(a, 1.3), skins[min(look.skin, skins.count - 1)].0, line: 0.5)
            solid(dot(h, 1.3), skins[min(look.skin, skins.count - 1)].0, line: 0.5)
        case .balloon, .bag, .cane, .mop, .none:
            break
        }
    }

    // MARK: Sprites

    /// The canvas a sprite covers, in points about the soles (wide enough for a wave, a mop, a tray held out).
    static let canvas = CGRect(x: -18, y: -25, width: 36, height: 28)

    struct SpriteKey: Hashable {
        let look: String
        let pose: FolkPose
        let carry: FolkCarry
        let scale: Int
    }

    private static var sprites: [SpriteKey: CGImage] = [:]
    /// The colour space the sprites are drawn in: the window's (an image already in the destination's space costs Core
    /// Animation nothing to convert; one in DeviceRGB cost ~2 ms a frame). Changing it starts the cache again.
    static var imageSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)! {
        didSet { if imageSpace != oldValue { sprites = [:] } }
    }
    /// Sprites drawn so far (the preview counts them).
    private(set) static var spritesBuilt = 0
    static var spriteCount: Int { sprites.count }
    static func forgetSprites() { sprites = [:] }
    /// While zoomed in, only this many new sprites a frame (the rest use `fallbackScale`'s for a frame or two).
    static var buildBudget = Int.max
    static var fallbackScale: CGFloat? = nil
    /// Past this many the cache starts again (a long day of shifts and zooms).
    static let spriteLimit = 2400

    /// The person drawn once at `scale` pixels per point (made now if it is not there yet).
    static func sprite(_ look: FolkLook, _ pose: FolkPose, carry: FolkCarry, scale: CGFloat) -> CGImage? {
        let key = SpriteKey(look: look.id, pose: pose, carry: carry, scale: Int((scale * 100).rounded()))
        if let img = sprites[key] { return img }
        if buildBudget <= 0, let fb = fallbackScale, abs(fb - scale) > 0.01 { return sprite(look, pose, carry: carry, scale: fb) }
        if sprites.count >= spriteLimit { sprites = [:] }
        if buildBudget != Int.max { buildBudget -= 1 }
        let px = pixelCanvas(scale)
        guard let ctx = CGContext(data: nil, width: px.w, height: px.h, bitsPerComponent: 8, bytesPerRow: 0, space: imageSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: CGFloat(px.left), y: CGFloat(px.h - px.top))
        ctx.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        drawFigure(fig(pose, look, carry: carry), look, carry: carry)
        NSGraphicsContext.restoreGraphicsState()
        guard let img = ctx.makeImage() else { return nil }
        sprites[key] = img
        spritesBuilt += 1
        return img
    }

    /// The canvas in whole pixels at a scale: pixels left of and above the soles, and the full size (so a sprite drawn
    /// with its soles on a pixel lands on whole pixels at any scale, 2x or the zoom's 2.8x).
    static func pixelCanvas(_ scale: CGFloat) -> (left: Int, top: Int, w: Int, h: Int) {
        let left = Int((-canvas.minX * scale).rounded(.up)), top = Int((-canvas.minY * scale).rounded(.up))
        let right = Int((canvas.maxX * scale).rounded(.up)), bottom = Int((canvas.maxY * scale).rounded(.up))
        return (left, top, left + right, top + bottom)
    }

    /// Draws a person with the soles at `feet` (bar space, top-down), facing +1 right or -1 left: from the sprite at
    /// `scale` (snapped to a whole pixel of it), or as vectors when `scale` is nil.
    static func draw(_ look: FolkLook, _ pose: FolkPose, carry: FolkCarry = .none, feet: CGPoint, facing: CGFloat, scale: CGFloat?) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        defer { g.restoreGState() }
        if let s = scale, let img = sprite(look, pose, carry: carry, scale: s) {
            let d = g.convertToDeviceSpace(feet)
            let p = g.convertToUserSpace(CGPoint(x: d.x.rounded(), y: d.y.rounded()))
            g.translateBy(x: p.x, y: p.y)
            if facing < 0 { g.scaleBy(x: -1, y: 1) }
            g.interpolationQuality = .high
            // the image's own scale (a fallback sprite may be another scale than asked for)
            let k = CGFloat(img.height) / CGFloat(pixelCanvas(s).h) * s
            let px = pixelCanvas(k)
            let r = CGRect(x: -CGFloat(px.left) / k, y: -CGFloat(px.top) / k, width: CGFloat(px.w) / k, height: CGFloat(px.h) / k)
            g.translateBy(x: 0, y: r.maxY)
            g.scaleBy(x: 1, y: -1)
            g.draw(img, in: CGRect(x: r.minX, y: 0, width: r.width, height: r.height))
        } else {
            // on the same pixel a sprite would land on (so the two can be compared)
            let d = g.convertToDeviceSpace(feet)
            let p = g.convertToUserSpace(CGPoint(x: d.x.rounded(), y: d.y.rounded()))
            g.translateBy(x: p.x, y: p.y)
            if facing < 0 { g.scaleBy(x: -1, y: 1) }
            drawFigure(fig(pose, look, carry: carry), look, carry: carry)
        }
    }

    /// Where hand B of a pose ends up in bar space (the live balloon's string ties there).
    static func handB(_ look: FolkLook, _ pose: FolkPose, carry: FolkCarry, feet: CGPoint, facing: CGFloat) -> CGPoint {
        let f = fig(pose, look, carry: carry)
        let q = place(f, look, hand(f, 1))
        return CGPoint(x: feet.x + q.x * facing, y: feet.y + q.y)
    }

    /// The top of the head in bar space (for a zzz or a heart above someone).
    static func headTop(_ look: FolkLook, feet: CGPoint) -> CGPoint {
        CGPoint(x: feet.x, y: feet.y - 22.5 * look.scale)
    }
}
