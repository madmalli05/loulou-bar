import Cocoa

// ===========================================================================
// THE WEEKEND IN THE MOUNTAINS. The family's old Mercedes estate (cream, chrome bumpers, a little Lebanese flag on the
// aerial; a suitcase, a duffel bag and the cooler tied on the roof rack, skis too in winter) drives from Beirut up to
// the mountains. Baba drives, Mama navigates on her phone and passes sandwiches back (Loulou passes one on to Ahmad,
// who tosses one back to Yasso), Ahmad has his arm out of the window, Yasso's curls blow out of hers. The world goes
// by in parallax layers, each at its own speed: the sky (the real Beirut sun or moon from Sky.swift's astronomy,
// clouds, stars), the far range of Mount Lebanon (it grows as the car climbs; snow on the peaks in winter and
// spring), the middle distance (Raouché in the sea, Beirut's skyline and the Al-Amin dome, the Jounieh hills with
// Harissa and the téléphérique, villages with red roofs and a bell tower, ski slopes with a chairlift in winter or
// pastures with goats, cedar groves) and the roadside (the corniche's palms, lamps, a fisherman and the ka'ak seller
// behind the black-and-yellow kerb, the coast road's guard rail, oleanders, umbrella pines and a blue Faraya sign,
// stone walls and olive trees, a shepherd with his flock, snowbanks and a snowman in winter or a fruit stand, the
// great cedars, the family's village house). The season and the time of day are real, and the light runs on as
// they drive.
//
//   MountainSeason, MountainLight   what the month and the hour look like (pure)
//   MountainWorld       the road: which stretch and which landmark is where, in every layer (pure; endless: one loop
//                       up and back down is 4,400 pt of road)
//   MountainFrame       everything one frame shows (pure data)
//   MountainArt         pure drawing of a frame, top-down. The family is FamilyArt's, nobody else draws them
//   MountainTripScript  the Friday-evening moment's 16 s, as frames (pure)
//   MountainTripScene   the moment (MomentScene): Beirut to the village house, everyone out in front of it, "Wsolna!"
//   MountainDrive       the game's logic on a simulated clock (pure): the drive, a honk, a wave, a photo stop, a drag
//   MountainTouches     one tap = one action, whichever way the bar delivers it; a drag is never a tap (pure)
//   MountainTripView    the game (BarGame): the drive goes on and on. Tap the car: Baba honks. Tap the shepherd, the
//                       ka'ak seller, a fisherman or a walker: everyone waves and they wave back. Tap anywhere else: the
//                       car pulls over for a family photo. DRAG along the bar and the road follows the finger (a flick
//                       sends them flying, the back row cheers). ‹ in the first 28 pt goes back.
//
// 60 fps, on RunLoop.main in .common modes, ONLY while something moves: the moment while it plays, the game while it is
// shown and driving; parked after two quiet minutes, paused, or done: no timer at all. Everything is drawn straight
// in, at the context's own resolution, every frame (nothing is cached, so nothing can come out below 2x).
//
// Everything is drawn TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

// MARK: - Colour

/// An sRGB colour with the few sums the scenery needs (mixing it with the light, the haze, the night).
struct MountainRGB: Equatable {
    var r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat
    init(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) { self.r = r; self.g = g; self.b = b; self.a = a }

    func mix(_ o: MountainRGB, _ k: CGFloat) -> MountainRGB {
        let k = min(max(k, 0), 1)
        return MountainRGB(r + (o.r - r) * k, g + (o.g - g) * k, b + (o.b - b) * k, a + (o.a - a) * k)
    }
    func alpha(_ x: CGFloat) -> MountainRGB { MountainRGB(r, g, b, a * x) }
    func lit(_ k: CGFloat) -> MountainRGB { MountainRGB(min(1, r * k), min(1, g * k), min(1, b * k), a) }
    var cg: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
    var ns: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
}

private typealias RGB = MountainRGB

// MARK: - The season

enum MountainSeason: String, CaseIterable {
    case winter, spring, summer, autumn

    /// Beirut's month: snow from December to March (Faraya still skis in March), the green spring, the dry gold summer,
    /// the rust of autumn.
    static func of(_ date: Date) -> MountainSeason {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TwoCitiesArt.beirut.zone
        switch cal.component(.month, from: date) {
        case 12, 1, 2, 3: return .winter
        case 4, 5: return .spring
        case 6, 7, 8, 9: return .summer
        default: return .autumn
        }
    }

    /// Snow on the ground in the mountains (and skiing).
    var snowy: Bool { self == .winter }
    /// How far down the far peaks the snow comes: 0 none ... 1 deep winter.
    var peakSnow: CGFloat {
        switch self {
        case .winter: return 1
        case .spring: return 0.55
        case .autumn: return 0.12
        case .summer: return 0
        }
    }
    /// The hills by the coast and round the villages.
    var grass: MountainRGB {
        switch self {
        case .winter: return RGB(0.38, 0.60, 0.36)
        case .spring: return RGB(0.45, 0.69, 0.33)
        case .summer: return RGB(0.70, 0.64, 0.39)
        case .autumn: return RGB(0.63, 0.55, 0.33)
        }
    }
    /// The high slopes: snow in winter, else pasture.
    var pasture: MountainRGB {
        switch self {
        case .winter: return RGB(0.93, 0.95, 1.0)
        case .spring: return RGB(0.55, 0.75, 0.38)
        case .summer: return RGB(0.78, 0.72, 0.46)
        case .autumn: return RGB(0.72, 0.60, 0.38)
        }
    }
    /// Orchards and oaks (pines, cedars and olives keep their own green).
    var leaves: MountainRGB {
        switch self {
        case .winter: return RGB(0.30, 0.50, 0.32)
        case .spring: return RGB(0.48, 0.74, 0.34)
        case .summer: return RGB(0.36, 0.58, 0.28)
        case .autumn: return RGB(0.86, 0.50, 0.20)
        }
    }
    /// Flowers on the oleanders (pink from spring to autumn).
    var blossom: CGFloat { self == .winter ? 0.15 : (self == .autumn ? 0.5 : 1) }
}

// MARK: - The light

/// The light over Lebanon at one moment: the real sun or moon (Sky.swift's astronomy through CityLight), and what that
/// does to every colour (golden at sunset, blue at night, hazier with distance).
struct MountainLight: Equatable {
    /// 0 night ... 1 full day.
    var day: CGFloat
    /// 0 ... 1: the warm band around sunrise and sunset.
    var glow: CGFloat
    var isDay: Bool
    /// 0 ... 1 along the sun's arc (by day) or the moon's (by night).
    var progress: Double
    var moonPhase: Double

    static func at(_ date: Date) -> MountainLight {
        let l = CityLight.of(TwoCitiesArt.beirut, at: date)
        // up in the mountains the warm band lingers longer than it does down at the coast: a gentler falloff than
        // the city's own (CityLight.glow) keeps the gold showing well before and after the sun is actually on the rim.
        let glow = CGFloat(min(1, pow(max(0, l.glow), 0.65)))
        return MountainLight(day: CGFloat(l.dayness), glow: glow, isDay: l.isDay, progress: l.progress, moonPhase: l.moonPhase)
    }

    /// How dark the land is (a sunset is still bright).
    var dark: CGFloat { (1 - day) * (1 - 0.72 * glow) }
    /// Street lamps, windows and headlights: on from dusk.
    var lamps: CGFloat { min(1, max(0, (dark - 0.12) / 0.4)) }

    private static let palette: [[MountainRGB]] = [
        [RGB(0.30, 0.56, 0.90), RGB(0.50, 0.73, 0.96), RGB(0.78, 0.89, 0.98)],      // day: top, middle, horizon
        [RGB(0.26, 0.20, 0.52), RGB(0.84, 0.43, 0.52), RGB(1.00, 0.69, 0.40)],      // sunset
        [RGB(0.04, 0.04, 0.13), RGB(0.08, 0.07, 0.22), RGB(0.18, 0.14, 0.36)],      // night
    ]
    private func sky(_ i: Int) -> MountainRGB {
        let p = Self.palette
        return p[2][i].mix(p[0][i], day).mix(p[1][i], glow * 0.9)
    }
    var skyTop: MountainRGB { sky(0) }
    var skyMid: MountainRGB { sky(1) }
    var horizon: MountainRGB { sky(2) }

    /// Something lit at night (the car under the street lamps and the moon): `keep` of its own colour stays.
    func lit(_ c: MountainRGB, keep: CGFloat) -> MountainRGB { tint(c).mix(c.lit(0.82), keep * dark) }

    /// A daylight colour as it looks now: warmer around sunset, deep blue at night, toward the horizon's colour with
    /// distance (`haze`).
    func tint(_ c: MountainRGB, haze: CGFloat = 0) -> MountainRGB {
        let w = glow * (1 - dark) * 0.6
        var x = RGB(min(1, c.r * (1 + 0.10 * w) + 0.04 * w), c.g * (1 - 0.06 * w), c.b * (1 - 0.26 * w), c.a)
        let n = dark
        if n > 0.001 { x = x.mix(RGB(x.r * 0.30 + 0.04, x.g * 0.30 + 0.045, x.b * 0.36 + 0.13, c.a), n) }
        if haze > 0 { let h = horizon; x = x.mix(RGB(h.r, h.g, h.b, c.a), haze) }
        return x
    }
}

// MARK: - The road

enum MountainZone: Int, CaseIterable {
    case city       // Beirut: the corniche, the sea, Raouché, the skyline
    case coast      // the coast road north and up: guard rails, oleanders, the Jounieh hills, Harissa
    case village    // mountain villages: red roofs, stone walls, olive trees, a bell tower, a shepherd
    case alpine     // the high mountains: ski slopes and a chairlift in winter, pastures and goats otherwise
    case cedars     // the cedars, and the family's village house among them
}

/// Where everything is. Each layer has its own coordinate: the roadside's is the road itself (`u`, points; the car's
/// centre is at u = s, the distance driven), the middle distance moves at `midRate` of it and the far range at
/// `farRate`. A layer's stretches and landmarks are laid out in its own coordinate, so a distant stretch comes and goes
/// more slowly, as it would. One loop (the road up, along the top and back down to Beirut) is `loop` points of road.
enum MountainWorld {
    static let loop: CGFloat = 4400
    static let midRate: CGFloat = 0.6
    static let farRate: CGFloat = 0.3
    /// The far edge of the road, where the roadside stands.
    static let verge: CGFloat = 24.6
    /// The sea's horizon (eye level).
    static let horizon: CGFloat = 18.2

    typealias Map = [(from: CGFloat, zone: MountainZone)]
    static let nearMap: Map = [(-700, .city), (560, .coast), (1000, .village), (1400, .alpine), (1720, .cedars),
                               (2150, .alpine), (2600, .village), (3000, .coast)]
    static let midMap: Map = [(-420, .city), (330, .coast), (620, .village), (860, .alpine), (1150, .cedars),
                              (1420, .alpine), (1700, .village), (1950, .coast)]
    static var midLoop: CGFloat { loop * midRate }

    /// `q` brought into the map's first loop.
    static func wrap(_ q: CGFloat, _ map: Map, _ period: CGFloat) -> CGFloat {
        let start = map[0].from
        var x = (q - start).truncatingRemainder(dividingBy: period)
        if x < 0 { x += period }
        return start + x
    }

    private static func index(_ x: CGFloat, _ map: Map) -> Int {
        var i = 0
        for (j, seg) in map.enumerated() where seg.from <= x { i = j }
        return i
    }

    static func zone(_ q: CGFloat, _ map: Map, _ period: CGFloat) -> MountainZone { map[index(wrap(q, map, period), map)].zone }

    /// Two stretches meeting: `a` (where q is) and `b` (its neighbour), `k` of the way from a to b.
    struct Blend {
        var a: MountainZone, b: MountainZone, k: CGFloat
        func of(_ f: (MountainZone) -> CGFloat) -> CGFloat { k <= 0 || a == b ? f(a) : f(a) * (1 - k) + f(b) * k }
        func weight(_ z: MountainZone) -> CGFloat { (a == z ? 1 - k : 0) + (b == z ? k : 0) }
    }

    /// The stretch at q, blending into its neighbour over `width` either side of a boundary.
    static func blend(_ q: CGFloat, _ map: Map, _ period: CGFloat, width w: CGFloat) -> Blend {
        let x = wrap(q, map, period)
        let i = index(x, map)
        let start = map[i].from, end = i + 1 < map.count ? map[i + 1].from : map[0].from + period
        let z = map[i].zone
        func sm(_ v: CGFloat) -> CGFloat { let u = min(max(v, 0), 1); return u * u * (3 - 2 * u) }
        if x > end - w / 2 { return Blend(a: z, b: map[(i + 1) % map.count].zone, k: sm((x - (end - w / 2)) / w)) }
        if x < start + w / 2 { return Blend(a: z, b: map[(i + map.count - 1) % map.count].zone, k: 1 - sm((x - (start - w / 2)) / w)) }
        return Blend(a: z, b: z, k: 0)
    }

    /// The stretches between q0 and q1 (in the layer's own, unwrapped coordinate), in order.
    static func stretches(_ q0: CGFloat, _ q1: CGFloat, _ map: Map, _ period: CGFloat) -> [(zone: MountainZone, from: CGFloat, to: CGFloat)] {
        var out: [(zone: MountainZone, from: CGFloat, to: CGFloat)] = []
        var q = q0
        while q < q1 && out.count < 64 {
            let x = wrap(q, map, period)
            let i = index(x, map)
            let end = i + 1 < map.count ? map[i + 1].from : map[0].from + period
            let qEnd = q + max(0.01, end - x)
            out.append((map[i].zone, q, min(q1, qEnd)))
            q = qEnd
        }
        return out
    }

    /// How high the car has climbed at road distance s: 0 by the sea ... 1 in the high mountains (the far range grows
    /// with it, the snow starts falling in winter).
    static func altitude(at s: CGFloat) -> CGFloat {
        // width must stay under the shortest stretch (the alpine one before the cedars, 320 pt) or two transitions
        // overlap and the blend jumps where it switches which neighbour it is blending toward.
        blend(s, nearMap, loop, width: 300).of { z in
            switch z {
            case .city: return 0.04
            case .coast: return 0.36
            case .village: return 0.7
            case .alpine, .cedars: return 1
            }
        }
    }

    // MARK: Landmarks by the road

    enum Landmark: Equatable {
        case walker, fisherman, kaak, sign, hairpin, shepherd, snowman, house
        /// Someone to wave at.
        var isFolk: Bool { self == .walker || self == .fisherman || self == .kaak || self == .shepherd }
        /// How much of the roadside it keeps clear of trees and lamps (each side).
        var clearance: CGFloat {
            switch self {
            case .walker: return 0
            case .fisherman: return 12
            case .kaak: return 16
            case .sign: return 16
            case .hairpin: return 8
            case .shepherd: return 34
            case .snowman: return 14
            case .house: return 42
            }
        }
        /// What a wave back says.
        var hello: String {
            switch self {
            case .kaak: return "Ka3ik!"
            case .shepherd: return "Ahla w sahla!"
            case .fisherman: return "Ahla!"
            default: return "Hiii!"
            }
        }
    }

    /// In the first loop (u from nearMap's start). The descent has its own shepherd, ka'ak seller and sign.
    static let landmarkList: [(u: CGFloat, kind: Landmark)] = [
        (-560, .walker), (-230, .fisherman), (-40, .walker), (180, .walker), (290, .fisherman), (440, .kaak),
        (700, .sign), (935, .hairpin), (1360, .shepherd), (1560, .snowman), (1895, .house),
        (2420, .snowman), (2840, .shepherd), (3150, .hairpin), (3420, .kaak), (3560, .walker),
    ]
    /// The family's house (its middle), on the first loop.
    static let house: CGFloat = 1895

    /// Landmarks with their unwrapped u between u0 and u1 (a walker strolls: `t` moves him).
    static func landmarks(from u0: CGFloat, to u1: CGFloat, t: Double = 0) -> [(u: CGFloat, kind: Landmark, id: Int)] {
        let start = nearMap[0].from
        var out: [(u: CGFloat, kind: Landmark, id: Int)] = []
        let n0 = Int(floor((u0 - start - 80) / loop)), n1 = Int(floor((u1 - start + 80) / loop))
        for n in n0...max(n0, n1) {
            for (i, l) in landmarkList.enumerated() {
                var u = l.u + CGFloat(n) * loop
                if l.kind == .walker { u += CGFloat(t) * (i % 2 == 0 ? 7 : -6) }
                if u >= u0 - 60 && u <= u1 + 60 { out.append((u, l.kind, i)) }
            }
        }
        return out
    }
}

// MARK: - One frame

enum MountainHeld: Equatable { case none, phone, sandwich }

/// One of the family in the car.
struct MountainRider: Equatable {
    var pose: FamilyPose = .sit
    var facing: CGFloat = 1
    /// The pose's own clock.
    var clock: Double = 0
    /// The front hand sent here (x from the car's middle, y in the bar), or nil for the pose's own.
    var hand: CGPoint? = nil
    var held: MountainHeld = .none
    /// Ahmad's elbow out on the sill.
    var armOut = false
}

/// One of the family out of the car (screen coordinates).
struct MountainWalker: Equatable {
    var member: FamilyMember
    var x: CGFloat
    var feet: CGFloat
    var pose: FamilyPose
    var walking: Bool
    var facing: CGFloat
    var clock: Double
    /// Up off the ground (hopping out of the car).
    var hop: CGFloat = 0
}

/// Another car on the far lane, coming the other way: road position u, and which (0 a service taxi, 1 a van,
/// 2 a delivery scooter, 3 a little blue car).
struct MountainVehicle: Equatable {
    var u: CGFloat
    var kind: Int
}

struct MountainCaption: Equatable {
    var text: String
    var age: Double
    var fade: CGFloat = 1
    var lane: NSRect
    var rim: MountainRGB
}

/// Everything one frame shows. The drawing is a pure function of this.
struct MountainFrame {
    var width: CGFloat = 988
    /// Road travelled: the car's middle is at u = s.
    var s: CGFloat = 0
    /// Seconds (wheels, waves, blinks, the sea: everything that moves by itself).
    var t: Double = 0
    /// The car's speed, pt/s (the wheels, the hair, the exhaust).
    var speed: CGFloat = 150
    /// The car's middle on the bar.
    var carX: CGFloat = 395
    var light: MountainLight
    var season: MountainSeason
    /// The family in the car (someone out of it is not here).
    var riders: [FamilyMember: MountainRider] = Dictionary(uniqueKeysWithValues: FamilyMember.allCases.map { ($0, MountainRider()) })
    var walkers: [MountainWalker] = []
    /// A sandwich in the air (Ahmad's toss to Yasso), in the bar's coordinates.
    var flying: (at: CGPoint, spin: CGFloat)? = nil
    /// Seconds since Baba honked.
    var honk: Double? = nil
    /// A passer-by waving back: which landmark (its u) and for how long.
    var greeted: (u: CGFloat, age: Double, text: String)? = nil
    var caption: MountainCaption? = nil
    var flash: CGFloat = 0
    /// The photo just taken, framed: the rect it covers and its age.
    var polaroid: (rect: NSRect, age: Double)? = nil
    /// Black over everything (the moment's fades).
    var shade: CGFloat = 0
    var traffic: [MountainVehicle] = []
    /// The game's ‹ in the first 28 pt.
    var back = false
    var engineOn = true

    init(width: CGFloat, s: CGFloat, t: Double, light: MountainLight, season: MountainSeason) {
        self.width = width
        self.s = s
        self.t = t
        self.light = light
        self.season = season
        self.carX = MountainArt.carX(width: width, back: false)
    }
}

// MARK: - The art

enum MountainArt {

    // MARK: Sizes (points, top-down)

    /// The family in the car and out of it.
    static let familyScale: CGFloat = 0.68
    /// Our tyres on the road.
    static let ground: CGFloat = 29.4
    /// The riders' soles: the car's floor (before the road's bounce).
    static let floorY: CGFloat = 24.8
    /// The bottom of the windows, the top of the doors.
    static let belt: CGFloat = 17.6
    static let winTop: CGFloat = 7.7
    static let roofY: CGFloat = 6.6
    static let wheelR: CGFloat = 4.0
    static let wheelX: [CGFloat] = [-33, 31]
    /// Where each sits, from the car's middle: Baba drives, Mama beside him, Loulou, Ahmad and Yasso in the back.
    static let seats: [FamilyMember: CGFloat] = [.baba: 15, .mama: 6.5, .loulou: -5.5, .ahmad: -14.5, .yasso: -31]
    /// Far side first.
    static let seatOrder: [FamilyMember] = [.baba, .mama, .loulou, .ahmad, .yasso]
    /// Where the family stands out of the car: the near side of the road.
    static let standY: CGFloat = 28.9

    /// The car's middle on a bar this wide (the game leaves room for its ‹).
    static func carX(width w: CGFloat, back: Bool) -> CGFloat { (back ? max(92, w * 0.36) : max(80, w * 0.40)).rounded() }
    /// A tap here is a tap on the car.
    static func carSpan(_ cx: CGFloat) -> ClosedRange<CGFloat> { (cx - 54)...(cx + 54) }

    static let ink: MountainRGB = MountainRGB(0.17, 0.07, 0.30, 0.92)
    static let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

    // MARK: Helpers

    private static func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    static func noise(_ a: Int, _ b: Int) -> CGFloat { TwoCitiesArt.noise(a, b) }
    static func smooth(_ x: CGFloat) -> CGFloat { let u = min(max(x, 0), 1); return u * u * (3 - 2 * u) }
    private static func fill(_ g: CGContext, _ c: RGB, _ path: CGPath) { g.addPath(path); g.setFillColor(c.cg); g.fillPath() }
    private static func fillRect(_ g: CGContext, _ c: RGB, _ r: CGRect) { g.setFillColor(c.cg); g.fill(r) }
    private static func fillOval(_ g: CGContext, _ c: RGB, _ r: CGRect) { g.setFillColor(c.cg); g.fillEllipse(in: r) }
    private static func oval(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> CGRect { CGRect(x: c.x - rx, y: c.y - ry, width: 2 * rx, height: 2 * ry) }
    private static func stroke(_ g: CGContext, _ c: RGB, _ path: CGPath, _ w: CGFloat) {
        g.addPath(path); g.setStrokeColor(c.cg); g.setLineWidth(w); g.setLineCap(.round); g.setLineJoin(.round); g.strokePath()
    }
    private static func line(_ g: CGContext, _ c: RGB, _ pts: [CGPoint], _ w: CGFloat) { stroke(g, c, poly(pts, close: false), w) }
    private static func poly(_ pts: [CGPoint], close: Bool = true) -> CGPath {
        let p = CGMutablePath()
        p.addLines(between: pts)
        if close { p.closeSubpath() }
        return p
    }
    private static func rounded(_ r: CGRect, _ rad: CGFloat) -> CGPath {
        CGPath(roundedRect: r, cornerWidth: min(rad, r.width / 2), cornerHeight: min(rad, r.height / 2), transform: nil)
    }
    /// The family's style: an ink outline `line` wide outside the shape, then the shape.
    private static func inked(_ g: CGContext, _ path: CGPath, _ c: RGB, line: CGFloat = 0.45) {
        g.addPath(path); g.setStrokeColor(ink.cg); g.setLineWidth(line * 2); g.setLineJoin(.round); g.strokePath()
        fill(g, c, path)
    }
    /// A limb: an inked round stroke.
    private static func limb(_ g: CGContext, _ pts: [CGPoint], _ w: CGFloat, _ c: RGB) {
        let p = poly(pts, close: false)
        stroke(g, ink, p, w + 0.8)
        stroke(g, c, p, w)
    }
    static func gradient(_ a: MountainRGB, _ b: MountainRGB) -> CGGradient {
        CGGradient(colorsSpace: srgb, colors: [a.cg, b.cg] as CFArray, locations: [0, 1])!
    }
    /// Fills `path` with a top-to-bottom gradient.
    private static func vfill(_ g: CGContext, _ path: CGPath, _ top: RGB, _ bottom: RGB, _ y0: CGFloat, _ y1: CGFloat, evenOdd: Bool = false) {
        g.saveGState()
        g.addPath(path)
        if evenOdd { g.clip(using: .evenOdd) } else { g.clip() }
        g.drawLinearGradient(gradient(top, bottom), start: P(0, y0), end: P(0, y1), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        g.restoreGState()
    }
    private static func text(_ s: String, size: CGFloat, weight: NSFont.Weight = .bold, color: RGB) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color.ns])
    }
    /// Draws a line of text with its top-left at p (top-down).
    private static func draw(_ s: NSAttributedString, at p: CGPoint) {
        NSGraphicsContext.saveGraphicsState()
        s.draw(at: NSPoint(x: p.x, y: p.y))
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: Caching the backdrop (the near roadside and the middle distance)

    /// Each is drawn once, a whole loop wide, into a bitmap at a FIXED MINIMUM of 2 device pixels a point (never the
    /// context's own, which the real Touch Bar can report as 1x though its glass is 2x), and re-blitted every frame
    /// with high-quality interpolation, sliding as the car moves. Only what actually moves on its own (the car, the
    /// family, traffic, the passers-by, dust, stars, weather) is drawn fresh every frame.
    private struct Tile { let image: CGImage; let scale: CGFloat; let width: CGFloat; let height: CGFloat }
    private static var tiles: [String: Tile] = [:]
    /// Off: the backdrop is drawn straight in every frame instead (the preview compares the two).
    static var usesCache = true
    private(set) static var tileBuilds = 0

    /// Device pixels per point to cache at: never under 2, whatever the context reports.
    static func cacheScale(_ g: CGContext?) -> CGFloat {
        var s: CGFloat = 2
        if let m = g?.ctm {
            let c = max(hypot(m.a, m.b), hypot(m.c, m.d))
            if c.isFinite { s = max(s, (c * 2 - 0.01).rounded(.up) / 2) }
        }
        return s
    }

    private static func buildTile(width w: CGFloat, height h: CGFloat, scale s: CGFloat, _ body: () -> Void) -> CGImage? {
        let pw = Int((w * s).rounded(.up)), ph = Int((h * s).rounded(.up))
        guard pw > 0, ph > 0,
              let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: srgb,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(ph))
        ctx.scaleBy(x: s, y: -s)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        body()
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    /// The tile under `key` (`width` x `height` points), painted now if it is missing or coarser than this context
    /// needs.
    private static func tile(_ key: String, width w: CGFloat, height h: CGFloat, scale s: CGFloat, _ body: () -> Void) -> Tile? {
        if let t = tiles[key], t.scale == s, t.width == w, t.height == h { return t }
        guard usesCache, let img = buildTile(width: w, height: h, scale: s, body) else { return nil }
        let t = Tile(image: img, scale: s, width: w, height: h)
        tiles[key] = t
        tileBuilds += 1
        if tiles.count > 24 { tiles.removeAll() }
        return t
    }

    /// Blits a tile with its top-left at (x, y), at its own point size, with high-quality interpolation (never
    /// stretched up from a smaller bitmap).
    private static func drawTile(_ t: Tile, x: CGFloat, y: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.interpolationQuality = .high
        g.translateBy(x: x, y: y + t.height)
        g.scaleBy(x: 1, y: -1)
        g.draw(t.image, in: CGRect(x: 0, y: 0, width: t.width, height: t.height))
        g.restoreGState()
    }

    /// A periodic tile (its own width is one whole loop) tiled across `r`: `origin` is the u its x = 0 was painted at,
    /// `off` the current screen offset (screen x = u - off).
    private static func drawLoopingTile(_ t: Tile, origin: CGFloat, off: CGFloat, in r: NSRect) {
        var x = (origin - off).truncatingRemainder(dividingBy: t.width)
        while x > r.minX { x -= t.width }
        while x < r.maxX {
            drawTile(t, x: x, y: 0)
            x += t.width
        }
    }

    /// A short, coarse key for the light (so the cache is rebuilt only when it has actually moved, not every frame).
    private static func lightKey(_ L: MountainLight) -> String {
        func step(_ x: CGFloat) -> Int { Int((x * 40).rounded()) }
        return "\(step(L.day))|\(step(L.glow))|\(step(L.dark))|\(step(L.lamps))|\(L.isDay)"
    }

    // MARK: A frame

    /// One frame, top-down, inside r (r.minX is the bar's left end).
    static func draw(_ f: MountainFrame, in r: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.clip(to: r)
        drawSky(g, f, r)
        drawFar(g, f, r)
        drawWater(g, f, r)
        drawMid(g, f, r)
        drawRoadside(g, f, r)
        drawRoad(g, f, r)
        drawTraffic(g, f, r)
        drawCar(g, f)
        for w in f.walkers {
            FamilyArt.draw(w.member, pose: w.pose, feet: P(w.x, w.feet - w.hop), t: w.clock, facing: w.facing,
                           scale: familyScale, walking: w.walking, prop: FamilyProp.none)
        }
        if let fl = f.flying { drawSandwich(g, at: fl.at, angle: fl.spin) }
        drawGreeting(g, f, r)
        drawWeather(g, f, r)
        if let p = f.polaroid { drawPolaroid(g, p.rect, age: p.age) }
        if f.flash > 0.002 { fillRect(g, RGB(1, 1, 1, min(1, f.flash)), r) }
        if let c = f.caption {
            let font = captionFont(c.text, room: c.lane.width - 14)
            CelebrationArt.drawCaption(c.text, font: font, in: CelebrationArt.pill(c.text, font: font, centredIn: c.lane),
                                       rim: c.rim.ns, age: c.age, fade: c.fade)
        }
        if f.back { GameMenuArt.drawBack(in: NSRect(x: r.minX, y: r.minY, width: 28, height: 30)) }
        if f.shade > 0.002 { fillRect(g, RGB(0, 0, 0, min(1, f.shade)), r) }
        g.restoreGState()
    }

    private static var fontMemo: [String: NSFont] = [:]
    static func captionFont(_ text: String, room: CGFloat) -> NSFont {
        let key = "\(text)|\(Int(room))"
        if let f = fontMemo[key] { return f }
        let f = CelebrationArt.font(for: text, room: room, size: 12.5, minSize: 9.5)
        if fontMemo.count > 40 { fontMemo.removeAll() }
        fontMemo[key] = f
        return f
    }

    // MARK: The sky

    private static func drawSky(_ g: CGContext, _ f: MountainFrame, _ r: NSRect) {
        let L = f.light, H = MountainWorld.horizon
        g.drawLinearGradient(CGGradient(colorsSpace: srgb, colors: [L.skyTop.cg, L.skyMid.cg, L.horizon.cg] as CFArray, locations: [0, 0.55, 1])!,
                             start: P(0, 0), end: P(0, H + 2), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        let o = orb(f)
        if L.glow > 0.05 {
            let c = RGB(1.0, 0.62, 0.34)
            g.drawRadialGradient(gradient(c.alpha(0.45 * L.glow), c.alpha(0)), startCenter: o, startRadius: 0, endCenter: o, endRadius: 80, options: [])
        }
        if L.dark > 0.06 {
            TwoCitiesArt.drawStars(in: NSRect(x: r.minX, y: 0, width: r.width, height: H), dark: { _ in min(1, L.dark * 1.1) }, t: f.t, seed: 11)
        }
        if L.isDay { TwoCitiesArt.drawSun(at: o, radius: 3.3) } else { TwoCitiesArt.drawMoon(at: o, phase: L.moonPhase, radius: 3.2) }
        // clouds, drifting slower than anything else
        let base = RGB(1, 1, 1, 0.82).mix(RGB(1.0, 0.72, 0.64, 0.85), L.glow).mix(RGB(0.22, 0.21, 0.38, 0.55), L.dark)
        let span = f.width + 90
        for i in 0..<(Int(f.width / 150) + 2) {
            var x = (CGFloat(i) * 151.7 + noise(i, 3) * 90 - f.s * 0.04 - CGFloat(f.t) * 1.2).truncatingRemainder(dividingBy: span)
            if x < 0 { x += span }
            x += r.minX - 45
            let y = 3.0 + noise(i, 5) * 6.5
            TwoCitiesArt.drawCloud(at: P(x, y), width: 14 + noise(i, 7) * 20, color: base.alpha(0.7 + 0.3 * noise(i, 9)).ns)
        }
    }

    /// The sun (or the moon): it rises over the mountains on the right and sets into the sea on the left.
    static func orb(_ f: MountainFrame) -> CGPoint {
        let p = CGFloat(min(max(f.light.progress, 0), 1))
        let x0 = f.width - 18, x1: CGFloat = f.back ? 44 : 18
        let H = MountainWorld.horizon
        return P(x0 + (x1 - x0) * p, H - 0.8 - (H - 0.8 - 4.4) * CGFloat(sin(Double.pi * Double(p))))
    }

    // MARK: The far range

    /// Mount Lebanon doesn't depend on the time either, only on where the car is (which moves continuously): cached
    /// at the nearest round position and altitude, each tile good for many frames before it drifts out of range and
    /// is rebuilt — close enough that the eye never catches the snap.
    private static let farTileWidth: CGFloat = 1100
    private static let farPositionBucket: CGFloat = 60
    private static let farAmpBucket: CGFloat = 0.25
    private static var farTiles: [String: Tile] = [:]

    private static func farTile(_ key: String, scale s: CGFloat, _ body: () -> Void) -> Tile? {
        if let t = farTiles[key], t.scale == s { return t }
        guard usesCache, let img = buildTile(width: farTileWidth, height: 30, scale: s, body) else { return nil }
        let t = Tile(image: img, scale: s, width: farTileWidth, height: 30)
        farTiles[key] = t
        tileBuilds += 1
        if farTiles.count > 8 { farTiles.removeAll() }         // a long drive visits many positions: keep it bounded
        return t
    }

    /// Mount Lebanon: two hazy ranges, taller the higher the car has climbed, snow on the peaks in winter and spring.
    private static func drawFar(_ g: CGContext, _ f: MountainFrame, _ r: NSRect) {
        let L = f.light, S = f.season
        let A = 4.6 + 9.0 * MountainWorld.altitude(at: f.s)
        let p0 = f.s * MountainWorld.farRate - f.carX
        let pRef = (p0 / Self.farPositionBucket).rounded() * Self.farPositionBucket
        let aRef = (A / Self.farAmpBucket).rounded() * Self.farAmpBucket
        let offset = -(Self.farTileWidth / 2 + (p0 - pRef))
        let key = "far|\(S)|\(lightKey(L))|\(Int(pRef.rounded()))|\(Int((aRef * 100).rounded()))"
        if let t = farTile(key, scale: cacheScale(g), { drawFarStatic(season: S, light: L, pRef: pRef, amp0: aRef) }) {
            drawTile(t, x: offset, y: 0)
        } else {
            g.saveGState(); g.translateBy(x: offset, y: 0)
            drawFarStatic(season: S, light: L, pRef: pRef, amp0: aRef)
            g.restoreGState()
        }
    }

    /// The far range's own picture, `farTileWidth` pt wide, local x = 0 ... farTileWidth standing for q = pRef -
    /// farTileWidth / 2 ... pRef + farTileWidth / 2.
    private static func drawFarStatic(season S: MountainSeason, light L: MountainLight, pRef: CGFloat, amp0: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let H = MountainWorld.horizon
        let left = pRef - Self.farTileWidth / 2
        for layer in 0..<2 {
            let amp = layer == 0 ? amp0 : amp0 * 0.72
            let k1 = layer == 0 ? 1.0 : 1.35, ph = Double(layer) * 2.3
            var pts: [CGPoint] = []
            var x: CGFloat = -3
            while x <= Self.farTileWidth + 3 {
                let p = Double(left + x) * k1 + Double(layer) * 371
                let k = 0.56 + 0.22 * sin(p * 0.0105 + 0.7 + ph) + 0.13 * sin(p * 0.027 + 2.1) + 0.09 * sin(p * 0.063 + 0.4 + ph)
                pts.append(P(x, H + 0.6 - amp * CGFloat(k)))
                x += 3
            }
            let ridge = CGMutablePath()
            ridge.move(to: P(-3, H + 1)); ridge.addLines(between: pts); ridge.addLine(to: P(Self.farTileWidth + 3, H + 1)); ridge.closeSubpath()
            let tone = layer == 0 ? RGB(0.46, 0.52, 0.72) : RGB(0.36, 0.43, 0.60)
            fill(g, L.tint(tone, haze: layer == 0 ? 0.36 : 0.2), ridge)
            let snow = S.peakSnow * (layer == 0 ? 1 : 0.75)
            guard snow > 0.01 else { continue }
            let share = 0.80 - 0.32 * snow                  // the snow line, as a share of the height
            g.saveGState()
            g.addPath(ridge); g.clip()
            let cap = CGMutablePath()
            cap.move(to: P(-3, 0))
            var sx: CGFloat = -3
            while sx <= Self.farTileWidth + 3 {
                let p = Double(left + sx) * k1
                cap.addLine(to: P(sx, H + 0.6 - amp * share + 0.7 * CGFloat(sin(p * 0.21)) + 0.5 * CGFloat(sin(p * 0.53 + 1))))
                sx += 2
            }
            cap.addLine(to: P(Self.farTileWidth + 3, 0)); cap.closeSubpath()
            fill(g, L.tint(RGB(0.97, 0.98, 1.0), haze: layer == 0 ? 0.28 : 0.18).alpha(0.95), cap)
            g.restoreGState()
        }
    }

    // MARK: The sea (or, up in the mountains, the hazy valleys)

    /// How much of the middle distance at screen x is sea (the city and the coast) rather than mountain valley.
    private static func seaShare(_ f: MountainFrame, _ x: CGFloat) -> CGFloat {
        let b = MountainWorld.blend(f.s * MountainWorld.midRate - f.carX + x, MountainWorld.midMap, MountainWorld.midLoop, width: 140)
        return b.weight(.city) + b.weight(.coast)
    }

    private static func drawWater(_ g: CGContext, _ f: MountainFrame, _ r: NSRect) {
        let L = f.light, H = MountainWorld.horizon, V = MountainWorld.verge
        let band = CGRect(x: r.minX, y: H, width: r.width, height: V - H + 0.8)
        var stops: [(x: CGFloat, sea: CGFloat)] = []
        var x = r.minX - 20
        while x <= r.maxX + 60 { stops.append((x, seaShare(f, x))); x += 40 }
        let any = stops.contains { $0.sea > 0.01 }, all = stops.allSatisfy { $0.sea > 0.99 }
        g.saveGState()
        g.clip(to: band)
        if any {
            g.drawLinearGradient(gradient(L.tint(RGB(0.33, 0.59, 0.81)), L.tint(RGB(0.12, 0.35, 0.60))), start: P(0, H), end: P(0, V), options: [])
            // the road of light under a low sun (gold) or the moon (silver)
            let o = orb(f)
            let low = 1 - min(1, max(0, (H - o.y) / 13))
            let sea = seaShare(f, o.x)
            if low > 0.02 && sea > 0.02 {
                let c = L.isDay ? RGB(1.0, 0.86, 0.50) : RGB(0.92, 0.94, 1.0)
                for i in 0..<7 {
                    let y = H + 0.7 + CGFloat(i) * 0.9
                    let w = (2.6 + CGFloat(i) * 1.3) * (0.7 + 0.3 * CGFloat(sin(f.t * 3.1 + Double(i) * 1.7)))
                    let jx = 0.6 * CGFloat(sin(f.t * 2.3 + Double(i)))
                    fillRect(g, c.alpha((0.62 - 0.05 * CGFloat(i)) * low * sea * (L.isDay ? 1 : 0.7)), CGRect(x: o.x - w / 2 + jx, y: y, width: w, height: 0.45))
                }
            }
            // little waves drifting with the middle distance
            let span = r.width + 30
            let wave = CGMutablePath()
            for i in 0..<Int(r.width / 11) {
                let row = i % 3
                var wx = (CGFloat(i) * 11.3 + noise(i, 41) * 9 - f.s * MountainWorld.midRate * 0.8 - CGFloat(f.t) * (1.5 + CGFloat(row))).truncatingRemainder(dividingBy: span)
                if wx < 0 { wx += span }
                wx += r.minX - 15
                guard seaShare(f, wx) > 0.5 else { continue }
                let wy = H + 1.6 + CGFloat(row) * 1.8 + 0.25 * CGFloat(sin(f.t * 1.7 + Double(i)))
                wave.addRect(CGRect(x: wx, y: wy, width: 2.0 + noise(i, 43) * 2.4, height: 0.42))
            }
            fill(g, RGB(0.85, 0.94, 1.0, 0.30 * (1 - 0.5 * L.dark)), wave)
        }
        if !all {
            let haze = L.tint(RGB(0.47, 0.57, 0.60), haze: 0.5)
            let x0 = stops[0].x, x1 = stops[stops.count - 1].x
            g.drawLinearGradient(CGGradient(colorsSpace: srgb, colors: stops.map { haze.alpha(1 - $0.sea).cg } as CFArray,
                                            locations: stops.map { ($0.x - x0) / (x1 - x0) })!,
                                 start: P(x0, 0), end: P(x1, 0), options: [])
        }
        g.restoreGState()
    }

    // MARK: The middle distance

    /// The hilltop at middle-distance coordinate q (top-down y): nothing in Beirut (the sea), rising along the coast,
    /// highest in the mountains.
    static func midTop(_ q: CGFloat) -> CGFloat {
        let b = MountainWorld.blend(q, MountainWorld.midMap, MountainWorld.midLoop, width: 110)
        let env = b.of { z in [0, 8.0, 10.8, 12.4, 11.2][z.rawValue] }
        let d = Double(q)
        let k = 0.60 + 0.20 * sin(d * 0.017 + 1.0) + 0.13 * sin(d * 0.043 + 0.3) + 0.07 * sin(d * 0.097 + 2.0)
        return MountainWorld.verge - env * CGFloat(k)
    }

    private static func hillColor(_ z: MountainZone, _ s: MountainSeason) -> RGB {
        switch z {
        case .city, .coast: return s.grass.lit(0.94)
        case .village: return s.grass
        case .alpine: return s.pasture
        case .cedars: return s.snowy ? s.pasture.lit(0.96) : RGB(0.27, 0.46, 0.30)
        }
    }

    private static func drawMid(_ g: CGContext, _ f: MountainFrame, _ r: NSRect) {
        let L = f.light, S = f.season
        let off = f.s * MountainWorld.midRate - f.carX                   // q = off + x
        let map = MountainWorld.midMap, per = MountainWorld.midLoop

        // the static middle distance (the skyline, the hills with their light and terraces, the houses, pines and
        // cedars on them): one loop's worth, cached and slid into place as the car moves.
        let key = "mid|\(S)|\(lightKey(L))"
        if let t = tile(key, width: per, height: 30, scale: cacheScale(g), { drawMidStatic(season: S, light: L, shift: map[0].from) }) {
            drawLoopingTile(t, origin: map[0].from, off: off, in: r)
        } else {
            drawMidStatic(season: S, light: L, shift: off)
        }

        // what moves on its own: the pigeon rocks, the boats, the goats, the téléphérique, the chairlift, the skiers
        for n in loopRange(off + r.minX - 60, off + r.maxX + 60, per, map) {
            let base = CGFloat(n) * per
            let rx = -150 + base - off
            if rx > r.minX - 30 && rx < r.maxX + 30 { TwoCitiesArt.drawPigeonRocks(x: rx, n: L.dark, t: f.t, base: 23.9) }
        }
        drawMidThingsLive(g, f, r, off)
    }

    /// Which loops of a layer's map touch [q0, q1].
    private static func loopRange(_ q0: CGFloat, _ q1: CGFloat, _ per: CGFloat, _ map: MountainWorld.Map) -> ClosedRange<Int> {
        let start = map[0].from
        let a = Int(floor((q0 - start) / per)), b = Int(floor((q1 - start) / per))
        return a...max(a, b)
    }

    /// The middle distance that never changes on its own: Beirut's skyline, the hills (their light, their terraces),
    /// and the houses, pines and cedars standing on them. One loop's worth: screen/canvas x = q - shift (shift is the
    /// loop's own start when this is cached, or the live scroll offset when it is drawn straight in).
    private static func drawMidStatic(season S: MountainSeason, light L: MountainLight, shift: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let V = MountainWorld.verge
        let map = MountainWorld.midMap, per = MountainWorld.midLoop
        let q0 = map[0].from, q1 = q0 + per

        // Beirut across the water: the one occurrence of it in a loop.
        drawSkyline(g, L, from: 40 - shift, to: 322 - shift)

        // the hills: their ridge, the light, the terraces
        var pts: [CGPoint] = []
        var q = q0 - 3
        while q <= q1 + 3 { pts.append(P(q, midTop(q))); q += 2.5 }
        if pts.contains(where: { $0.y < V - 0.3 }) {
            let hill = CGMutablePath()
            hill.move(to: P(pts.first!.x - shift, V + 1))
            hill.addLines(between: pts.map { P($0.x - shift, $0.y) })
            hill.addLine(to: P(pts.last!.x - shift, V + 1))
            hill.closeSubpath()
            var colors: [CGColor] = [], locs: [CGFloat] = []
            let qa = q0 - 20, qb = q1 + 40
            var sq = qa
            while sq <= qb {
                let b = MountainWorld.blend(sq, map, per, width: 110)
                colors.append(L.tint(hillColor(b.a, S).mix(hillColor(b.b, S), b.k), haze: 0.18).cg)
                locs.append((sq - qa) / (qb - qa))
                sq += 30
            }
            g.saveGState()
            g.addPath(hill); g.clip()
            g.drawLinearGradient(CGGradient(colorsSpace: srgb, colors: colors as CFArray, locations: locs)!, start: P(qa - shift, 0), end: P(qb - shift, 0), options: [])
            g.drawLinearGradient(gradient(RGB(0, 0, 0, 0), RGB(0.06, 0.02, 0.12, 0.24)), start: P(0, 13), end: P(0, V), options: [])
            // terraces on the coast and round the villages, following the ridge
            let terrace = CGMutablePath()
            for row in 1...3 {
                var on = false
                for p in pts {
                    let b = MountainWorld.blend(p.x, map, per, width: 110)
                    let w = b.weight(.coast) + b.weight(.village)
                    let y = p.y + CGFloat(row) * 2.3
                    let sx = p.x - shift
                    if w > 0.4 && y < V { if on { terrace.addLine(to: P(sx, y)) } else { terrace.move(to: P(sx, y)); on = true } } else { on = false }
                }
            }
            stroke(g, L.tint(RGB(0.25, 0.30, 0.12, 0.22)), terrace, 0.35)
            g.restoreGState()
        }
        drawMidThingsStatic(g, S, L, shift: shift)
    }

    /// Beirut across the water: its peninsula, the blocks (lit at night), towers, the Al-Amin dome, the lighthouse.
    private static func drawSkyline(_ g: CGContext, _ L: MountainLight, from x0: CGFloat, to x1: CGFloat) {
        let gy: CGFloat = 21.8, V = MountainWorld.verge
        let land = CGMutablePath()
        land.move(to: P(x0 - 10, V + 1)); land.addLine(to: P(x0 - 4, gy + 0.3)); land.addLine(to: P(x1 + 2, gy + 0.2)); land.addLine(to: P(x1 + 9, V + 1)); land.closeSubpath()
        fill(g, L.tint(RGB(0.78, 0.70, 0.55), haze: 0.15), land)
        let tones = [RGB(0.95, 0.90, 0.80), RGB(0.89, 0.81, 0.68), RGB(0.93, 0.78, 0.66), RGB(0.86, 0.86, 0.82), RGB(0.96, 0.87, 0.72)]
        let mosque = (x0 + (x1 - x0) * 0.46).rounded()
        var x = x0, k = 0
        let lit = CGMutablePath(), dim = CGMutablePath()
        while x < x1 - 3 {
            if x > mosque - 2 && x < mosque + 14 { x = mosque + 14.5; continue }
            let tower = k % 7 == 3
            let w = tower ? 4.6 : 3.6 + noise(k, 11) * 3.6
            let h: CGFloat = tower ? 13.5 + noise(k, 5) * 2.5 : 4.5 + noise(k, 13) * 6.5
            let c = tower ? RGB(0.62, 0.72, 0.84) : tones[k % tones.count]
            fillRect(g, L.tint(c, haze: 0.2), CGRect(x: x, y: gy - h, width: w, height: h))
            fillRect(g, L.tint(c.lit(0.78), haze: 0.2), CGRect(x: x + w - 0.8, y: gy - h, width: 0.8, height: h))
            var wy = gy - h + 1.2, row = 0
            while wy < gy - 0.9 {
                var wx = x + 0.7, col = 0
                while wx < x + w - 1.0 {
                    if noise(k * 31 + row, col + 5) < 0.45 { lit.addRect(CGRect(x: wx, y: wy, width: 0.7, height: 0.7)) }
                    else { dim.addRect(CGRect(x: wx, y: wy, width: 0.7, height: 0.7)) }
                    wx += 1.5; col += 1
                }
                wy += 1.8; row += 1
            }
            x += w + 0.4
            k += 1
        }
        fill(g, L.tint(RGB(0.42, 0.44, 0.52, 0.55), haze: 0.15), dim)
        fill(g, RGB(1.0, 0.82, 0.48, 0.95 * L.lamps).mix(L.tint(RGB(0.42, 0.44, 0.52, 0.55), haze: 0.15), 1 - L.lamps), lit)
        TwoCitiesArt.drawMosque(x: mosque, ground: gy, n: L.dark)
        // the lighthouse at the point
        let lx = x1 - 3
        fillRect(g, L.tint(RGB(0.96, 0.96, 0.96)), CGRect(x: lx - 0.8, y: gy - 9, width: 1.6, height: 9))
        for i in 0..<3 { fillRect(g, L.tint(RGB(0.15, 0.15, 0.2)), CGRect(x: lx - 0.8, y: gy - 8 + CGFloat(i) * 2.8, width: 1.6, height: 1.1)) }
        fillOval(g, RGB(1.0, 0.92, 0.6, 0.4 + 0.6 * L.lamps), oval(P(lx, gy - 9.6), 0.8, 0.8))
    }

    /// The houses, pines and cedars that stand on the hills (position only: nothing here moves on its own, so it is
    /// cached with the rest of the middle distance).
    private static func drawMidThingsStatic(_ g: CGContext, _ S: MountainSeason, _ L: MountainLight, shift: CGFloat) {
        let V = MountainWorld.verge
        let map = MountainWorld.midMap, per = MountainWorld.midLoop
        let step: CGFloat = 22, N = Int(per / step)
        let q0 = map[0].from, q1 = q0 + per
        // landmark spots (first loop), kept clear of the generic things
        let spots: [(q: CGFloat, clear: CGFloat)] = [(470, 22), (745, 12), (1825, 12)]
        func clear(_ q: CGFloat) -> Bool {
            let w = MountainWorld.wrap(q, map, per)
            return spots.allSatisfy { abs($0.q - w) > $0.clear }
        }
        var k = Int(floor(q0 / step))
        while CGFloat(k) * step < q1 {
            let kk = ((k % N) + N) % N
            let q = CGFloat(k) * step + (noise(kk, 21) - 0.5) * 12
            k += 1
            guard clear(q) else { continue }
            let x = q - shift
            let depth = V - midTop(q)
            switch MountainWorld.zone(q, map, per) {
            case .city: break                                    // the boats move on their own: drawMidThingsLive
            case .coast:
                guard depth > 3 else { break }
                for j in 0..<(1 + Int(noise(kk, 27) * 2.4)) {
                    let hq = q + CGFloat(j) * 5.2 - 3
                    let hy = midTop(hq) + 1.6 + noise(kk, 29 + j) * max(0, V - midTop(hq) - 3)
                    midHouse(g, L, P(hq - shift, hy), w: 3.6, h: 2.6, wall: RGB(0.97, 0.95, 0.90), seed: kk * 7 + j, snow: false)
                }
                if noise(kk, 33) < 0.5 { midPine(g, L, P(x + 7, midTop(q + 7) + 1.2), h: 4.5, cypress: true, snow: false) }
            case .village:
                for j in 0..<(2 + Int(noise(kk, 27) * 2)) {
                    let hq = q + CGFloat(j) * 5.0 - 5
                    let ht = midTop(hq)
                    let hy = ht + 1.5 + noise(kk, 29 + j) * max(0, V - ht - 3.5)
                    midHouse(g, L, P(hq - shift, hy), w: 4.2, h: 3.0, wall: RGB(0.90, 0.82, 0.66), seed: kk * 7 + j, snow: S.snowy && depth > 9)
                }
                if noise(kk, 35) < 0.6 { midPine(g, L, P(x + 8, midTop(q + 8) + 0.8), h: 4.2 + noise(kk, 37) * 2, cypress: false, snow: false) }
            case .alpine:
                for j in 0..<(1 + Int(noise(kk, 39) * 3)) {
                    let pq = q + CGFloat(j) * 3.4 - 4
                    midPine(g, L, P(pq - shift, midTop(pq) + 0.6 + noise(kk, 41 + j) * 1.5), h: 4 + noise(kk, 43 + j) * 2.5, cypress: false, snow: S.snowy)
                }
                // the goats graze: drawMidThingsLive
            case .cedars:
                for j in 0..<(1 + Int(noise(kk, 51) * 2)) {
                    let cq = q + CGFloat(j) * 8 - 3
                    drawCedar(g, L, x: cq - shift, base: midTop(cq) + 1.4, size: 0.42 + noise(kk, 53 + j) * 0.18, snow: S.snowy, haze: 0.14)
                }
            }
        }
    }

    /// What moves on its own among the things on the hills: the boats in the bay, the goats on the alpine slopes
    /// (drawn fresh over the cached static ones every frame), and Harissa's téléphérique, the villages' churches and,
    /// in winter, the chairlift and its skiers (at most a handful ever in view, so they stay live rather than cached).
    private static func drawMidThingsLive(_ g: CGContext, _ f: MountainFrame, _ r: NSRect, _ off: CGFloat) {
        let L = f.light, V = MountainWorld.verge, S = f.season
        let map = MountainWorld.midMap, per = MountainWorld.midLoop
        let step: CGFloat = 22, N = Int(per / step)
        let q0 = off + r.minX - 30, q1 = off + r.maxX + 30
        let spots: [(q: CGFloat, clear: CGFloat)] = [(470, 22), (745, 12), (1825, 12)]
        func clear(_ q: CGFloat) -> Bool {
            let w = MountainWorld.wrap(q, map, per)
            return spots.allSatisfy { abs($0.q - w) > $0.clear }
        }
        var k = Int(floor(q0 / step))
        while CGFloat(k) * step < q1 {
            let kk = ((k % N) + N) % N
            let q = CGFloat(k) * step + (noise(kk, 21) - 0.5) * 12
            k += 1
            guard clear(q) else { continue }
            let x = q - off
            switch MountainWorld.zone(q, map, per) {
            case .city:
                if noise(kk, 23) < 0.4 {
                    let bob = CGFloat(sin(f.t * 1.6 + Double(kk)))
                    TwoCitiesArt.drawFishingBoat(at: P(x, 21.6 + noise(kk, 25) * 2.2 + 0.25 * bob), tilt: 0.05 * bob, n: L.dark)
                }
            case .alpine:
                if !S.snowy && noise(kk, 45) < 0.5 {
                    let gx = x + 9, gy = midTop(q + 9) + 2 + noise(kk, 47) * 3
                    midGoat(g, L, P(gx, gy), t: f.t + Double(kk), white: noise(kk, 49) < 0.4)
                }
            default: break
            }
        }
        for n in loopRange(q0, q1, per, map) {
            let base = CGFloat(n) * per - off
            // Jounieh's téléphérique up to Harissa, and Our Lady of Lebanon on her hill
            if 360 + base < r.maxX + 20 && 480 + base > r.minX - 20 {
                let a = P(360 + base, V - 1.2), b = P(470 + base - 1.5, midTop(470 + base + off) - 4.6)
                let sag = P((a.x + b.x) / 2, (a.y + b.y) / 2 + 1.6)
                let cable = CGMutablePath(); cable.move(to: a); cable.addQuadCurve(to: b, control: sag)
                stroke(g, L.tint(RGB(0.30, 0.30, 0.34, 0.8)), cable, 0.3)
                for i in 0..<3 {
                    let u = CGFloat((f.t * 0.045 + Double(i) / 3).truncatingRemainder(dividingBy: 1))
                    let c = quad(a, sag, b, u)
                    line(g, L.tint(RGB(0.3, 0.3, 0.34)), [c, P(c.x, c.y + 1.0)], 0.25)
                    fill(g, L.tint(RGB(0.86, 0.18, 0.20)), rounded(CGRect(x: c.x - 0.9, y: c.y + 0.9, width: 1.8, height: 1.4), 0.4))
                    fillRect(g, RGB(1, 0.9, 0.6, 0.3 + 0.6 * L.lamps), CGRect(x: c.x - 0.5, y: c.y + 1.2, width: 1.0, height: 0.5))
                }
                drawHarissa(g, L, P(470 + base, midTop(470 + base + off) + 0.4))
            }
            for cq in [745, 1825] as [CGFloat] where cq + base > r.minX - 20 && cq + base < r.maxX + 20 {
                drawChurch(g, L, P(cq + base, midTop(cq + base + off) + 2.2), snow: S.snowy)
            }
            // the ski slopes: a chairlift, and skiers coming down
            if S.snowy {
                for (qa, qb) in [(940, 1110), (1500, 1660)] as [(CGFloat, CGFloat)] where qb + base > r.minX - 20 && qa + base < r.maxX + 20 {
                    drawChairlift(g, f, from: qa + base, to: qb + base, off: off)
                    for i in 0..<5 {
                        let u = CGFloat((f.t * 0.07 + Double(i) * 0.23).truncatingRemainder(dividingBy: 1))
                        let sq = qb - (qb - qa) * (0.1 + 0.8 * CGFloat(i) / 5) + 9 * CGFloat(sin(f.t * 1.1 + Double(i) * 1.9))
                        let sx = sq + base, top = midTop(sq + base + off)
                        let sy = top + 1.0 + u * max(1, V - top - 3)
                        drawSkier(g, L, P(sx, sy), t: f.t + Double(i), color: i)
                    }
                }
            }
        }
    }

    private static func quad(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ u: CGFloat) -> CGPoint {
        let v = 1 - u
        return P(v * v * a.x + 2 * v * u * c.x + u * u * b.x, v * v * a.y + 2 * v * u * c.y + u * u * b.y)
    }

    private static func midHouse(_ g: CGContext, _ L: MountainLight, _ p: CGPoint, w: CGFloat, h: CGFloat, wall: RGB, seed: Int, snow: Bool) {
        let x0 = p.x - w / 2
        fillRect(g, L.tint(wall, haze: 0.14), CGRect(x: x0, y: p.y - h, width: w, height: h))
        let roof = poly([P(x0 - 0.4, p.y - h), P(x0 + w + 0.4, p.y - h), P(x0 + w * 0.72, p.y - h - h * 0.55), P(x0 + w * 0.28, p.y - h - h * 0.55)])
        fill(g, L.tint(RGB(0.80, 0.30, 0.20), haze: 0.12), roof)
        if snow { fillRect(g, L.tint(RGB(0.97, 0.98, 1)), CGRect(x: x0 + w * 0.2, y: p.y - h - h * 0.55, width: w * 0.6, height: 0.6)) }
        let wl = noise(seed, 61) < 0.6
        let win = RGB(0.30, 0.26, 0.30).mix(RGB(1.0, 0.80, 0.42), wl ? L.lamps : 0)
        fillRect(g, L.lamps > 0.1 && wl ? win : L.tint(win), CGRect(x: x0 + w * 0.22, y: p.y - h * 0.68, width: w * 0.22, height: h * 0.3))
        fillRect(g, L.tint(RGB(0.30, 0.26, 0.30)), CGRect(x: x0 + w * 0.6, y: p.y - h * 0.68, width: w * 0.2, height: h * 0.3))
    }

    private static func midPine(_ g: CGContext, _ L: MountainLight, _ p: CGPoint, h: CGFloat, cypress: Bool, snow: Bool) {
        let c = L.tint(RGB(0.15, 0.34, 0.24), haze: 0.12)
        if cypress {
            let path = CGMutablePath()
            path.move(to: P(p.x, p.y - h))
            path.addQuadCurve(to: P(p.x, p.y), control: P(p.x + h * 0.32, p.y - h * 0.3))
            path.addQuadCurve(to: P(p.x, p.y - h), control: P(p.x - h * 0.32, p.y - h * 0.3))
            fill(g, c, path)
            return
        }
        fill(g, c, poly([P(p.x, p.y - h), P(p.x + h * 0.34, p.y), P(p.x - h * 0.34, p.y)]))
        if snow {
            fill(g, L.tint(RGB(0.97, 0.98, 1.0)), poly([P(p.x, p.y - h), P(p.x + h * 0.16, p.y - h * 0.55), P(p.x, p.y - h * 0.62), P(p.x - h * 0.16, p.y - h * 0.55)]))
        }
    }

    private static func midGoat(_ g: CGContext, _ L: MountainLight, _ p: CGPoint, t: Double, white: Bool) {
        let c = L.tint(white ? RGB(0.93, 0.90, 0.84) : RGB(0.16, 0.13, 0.13))
        fill(g, c, rounded(CGRect(x: p.x - 1.4, y: p.y - 1.6, width: 2.8, height: 1.1), 0.5))
        let graze = sin(t * 0.8) > 0.2
        fillOval(g, c, oval(P(p.x + 1.6, p.y - (graze ? 0.6 : 1.9)), 0.55, 0.45))
        for lx in [p.x - 1.0, p.x + 0.9] { fillRect(g, c, CGRect(x: lx, y: p.y - 0.6, width: 0.3, height: 0.6)) }
    }

    private static func drawHarissa(_ g: CGContext, _ L: MountainLight, _ p: CGPoint) {
        let stone = L.tint(RGB(0.86, 0.82, 0.74), haze: 0.1)
        fill(g, stone, poly([P(p.x - 1.8, p.y), P(p.x - 0.7, p.y - 5.2), P(p.x + 0.7, p.y - 5.2), P(p.x + 1.8, p.y)]))
        let statue = RGB(1, 1, 1).mix(L.tint(RGB(0.98, 0.98, 0.98)), 1 - L.lamps)
        if L.lamps > 0.1 {
            g.drawRadialGradient(gradient(RGB(1, 0.95, 0.8, 0.45 * L.lamps), RGB(1, 0.95, 0.8, 0)), startCenter: P(p.x, p.y - 6.2), startRadius: 0,
                                 endCenter: P(p.x, p.y - 6.2), endRadius: 5, options: [])
        }
        fill(g, statue, poly([P(p.x - 0.7, p.y - 5.2), P(p.x - 0.4, p.y - 7.2), P(p.x + 0.4, p.y - 7.2), P(p.x + 0.7, p.y - 5.2)]))
        fillOval(g, statue, oval(P(p.x, p.y - 7.6), 0.42, 0.45))
    }

    private static func drawChurch(_ g: CGContext, _ L: MountainLight, _ p: CGPoint, snow: Bool) {
        let stone = L.tint(RGB(0.90, 0.84, 0.70), haze: 0.12), roof = L.tint(RGB(0.78, 0.30, 0.20), haze: 0.1)
        fillRect(g, stone, CGRect(x: p.x - 3.4, y: p.y - 3.4, width: 6, height: 3.4))
        fill(g, roof, poly([P(p.x - 3.8, p.y - 3.4), P(p.x + 3.0, p.y - 3.4), P(p.x - 0.4, p.y - 5.2)]))
        fillRect(g, stone, CGRect(x: p.x + 1.6, y: p.y - 7.6, width: 2.0, height: 7.6))
        fill(g, roof, poly([P(p.x + 1.3, p.y - 7.6), P(p.x + 3.9, p.y - 7.6), P(p.x + 2.6, p.y - 9.6)]))
        if snow { fill(g, L.tint(RGB(0.97, 0.98, 1)), poly([P(p.x + 1.9, p.y - 8.2), P(p.x + 3.3, p.y - 8.2), P(p.x + 2.6, p.y - 9.6)])) }
        fillRect(g, L.tint(RGB(0.35, 0.25, 0.25)).mix(RGB(1, 0.8, 0.45), L.lamps), CGRect(x: p.x + 2.2, y: p.y - 6.8, width: 0.8, height: 1.2))
        line(g, L.tint(RGB(0.95, 0.95, 0.95)), [P(p.x + 2.6, p.y - 9.6), P(p.x + 2.6, p.y - 11.0)], 0.3)
        line(g, L.tint(RGB(0.95, 0.95, 0.95)), [P(p.x + 2.1, p.y - 10.5), P(p.x + 3.1, p.y - 10.5)], 0.3)
    }

    private static func drawChairlift(_ g: CGContext, _ f: MountainFrame, from qa: CGFloat, to qb: CGFloat, off: CGFloat) {
        let L = f.light, V = MountainWorld.verge
        var tops: [CGPoint] = []
        var q = qa
        while q <= qb + 0.1 {
            let x = q, y = min(V - 1, midTop(q + off) + 2.6)
            line(g, L.tint(RGB(0.40, 0.40, 0.46), haze: 0.1), [P(x, y), P(x, y - 6.2)], 0.35)
            line(g, L.tint(RGB(0.40, 0.40, 0.46), haze: 0.1), [P(x - 0.9, y - 6.2), P(x + 0.9, y - 6.2)], 0.3)
            tops.append(P(x, y - 6.0))
            q += 34
        }
        guard tops.count > 1 else { return }
        stroke(g, L.tint(RGB(0.25, 0.25, 0.3, 0.8)), poly(tops, close: false), 0.22)
        let total = tops.last!.x - tops.first!.x
        for i in 0..<Int(total / 8) {
            var u = (CGFloat(i) * 8 + CGFloat(f.t) * 3.2).truncatingRemainder(dividingBy: total)
            if u < 0 { u += total }
            let x = tops.first!.x + u
            var y = tops.first!.y
            for j in 1..<tops.count where tops[j].x >= x {
                let a = tops[j - 1], b = tops[j]
                y = a.y + (b.y - a.y) * (x - a.x) / max(0.1, b.x - a.x)
                break
            }
            line(g, L.tint(RGB(0.3, 0.3, 0.34)), [P(x, y), P(x, y + 1.3)], 0.2)
            fillRect(g, L.tint(RGB(0.2, 0.36, 0.7)), CGRect(x: x - 0.7, y: y + 1.3, width: 1.4, height: 0.5))
            fillOval(g, L.tint([RGB(0.9, 0.2, 0.25), RGB(1, 0.75, 0.2), RGB(0.3, 0.7, 0.9)][i % 3]), oval(P(x, y + 0.9), 0.4, 0.5))
        }
    }

    private static func drawSkier(_ g: CGContext, _ L: MountainLight, _ p: CGPoint, t: Double, color: Int) {
        let jackets = [RGB(0.92, 0.22, 0.28), RGB(0.20, 0.50, 0.90), RGB(1.0, 0.72, 0.15), RGB(0.55, 0.30, 0.85), RGB(0.15, 0.70, 0.55)]
        let lean = CGFloat(sin(t * 1.1 * 2)) * 0.5
        line(g, L.tint(RGB(0.15, 0.15, 0.2)), [P(p.x - 1.6, p.y + 0.1), P(p.x + 1.8, p.y - 0.25)], 0.3)            // skis
        fill(g, L.tint(jackets[color % jackets.count]), poly([P(p.x - 0.5 + lean, p.y - 2.8), P(p.x + 0.7 + lean, p.y - 2.8), P(p.x + 0.6, p.y - 0.3), P(p.x - 0.6, p.y - 0.3)]))
        fillOval(g, L.tint(RGB(0.95, 0.95, 0.98)), oval(P(p.x + 0.1 + lean, p.y - 3.3), 0.5, 0.5))
        line(g, L.tint(RGB(0.3, 0.3, 0.35)), [P(p.x + 0.5, p.y - 1.8), P(p.x + 1.4, p.y - 0.1)], 0.18)
    }

    // MARK: The cedar (the flag's tree), in any size

    /// The Lebanese cedar: a stout trunk and broad, flat, layered plates of dark blue-green held out on branches
    /// (wider than tall, like the flag's), snow lying on every plate in winter.
    static func drawCedar(_ g: CGContext, _ L: MountainLight, x cx: CGFloat, base gy: CGFloat, size k: CGFloat, snow: Bool, haze: CGFloat = 0) {
        let bark = L.tint(RGB(0.40, 0.27, 0.18), haze: haze)
        fill(g, bark, poly([P(cx - 1.9 * k, gy), P(cx - 0.8 * k, gy - 21 * k), P(cx + 0.8 * k, gy - 21 * k), P(cx + 1.9 * k, gy)]))
        let plates: [(w: CGFloat, y: CGFloat, dx: CGFloat, th: CGFloat)] = [(37, 6.0, -3, 3.6), (31, 11.0, 3, 3.4), (25, 15.6, -2, 3.2),
                                                                             (16, 19.8, 1.5, 3.0), (8, 23.2, 0, 2.4)]
        let green = L.tint(RGB(0.12, 0.33, 0.24), haze: haze), top = L.tint(RGB(0.22, 0.48, 0.32), haze: haze)
        let white = L.tint(RGB(0.97, 0.98, 1.0), haze: haze * 0.5)
        let limbs = CGMutablePath()
        for p in plates.dropLast() {
            let y = gy - p.y * k
            limbs.move(to: P(cx, y + 2.2 * k)); limbs.addLine(to: P(cx + p.dx * k - p.w * 0.3 * k, y + 0.4 * k))
            limbs.move(to: P(cx, y + 2.2 * k)); limbs.addLine(to: P(cx + p.dx * k + p.w * 0.3 * k, y + 0.4 * k))
        }
        stroke(g, bark, limbs, 0.9 * k)
        for p in plates {
            let x = cx + p.dx * k, w = p.w * k, th = p.th * k, bot = gy - p.y * k + th * 0.4
            let plate = CGMutablePath()
            plate.move(to: P(x - w / 2, bot))
            plate.addQuadCurve(to: P(x - w * 0.28, bot - th), control: P(x - w * 0.47, bot - th * 0.9))
            plate.addQuadCurve(to: P(x + w * 0.05, bot - th * 1.05), control: P(x - w * 0.12, bot - th * 1.5))
            plate.addQuadCurve(to: P(x + w * 0.32, bot - th * 0.95), control: P(x + w * 0.2, bot - th * 1.45))
            plate.addQuadCurve(to: P(x + w / 2, bot), control: P(x + w * 0.48, bot - th * 0.8))
            plate.addQuadCurve(to: P(x - w / 2, bot), control: P(x, bot + th * 0.45))
            plate.closeSubpath()
            fill(g, green, plate)
            let shine = CGMutablePath()
            shine.move(to: P(x - w * 0.36, bot - th * 0.62))
            shine.addQuadCurve(to: P(x + w * 0.22, bot - th * 0.9), control: P(x - w * 0.05, bot - th * 1.3))
            shine.addQuadCurve(to: P(x - w * 0.36, bot - th * 0.62), control: P(x - w * 0.05, bot - th * 0.75))
            fill(g, top, shine)
            if snow {
                let cap = CGMutablePath()
                cap.move(to: P(x - w * 0.42, bot - th * 0.72))
                cap.addQuadCurve(to: P(x + w * 0.44, bot - th * 0.66), control: P(x, bot - th * 1.75))
                cap.addQuadCurve(to: P(x - w * 0.42, bot - th * 0.72), control: P(x, bot - th * 0.95))
                fill(g, white, cap)
            }
        }
    }

    // MARK: The roadside

    /// Everything standing by the road, at the road's own speed: trees and houses behind, the railing / guard rail /
    /// wall / snowbank along the verge, then palms, lamps and people in front of it.
    private static func drawRoadside(_ g: CGContext, _ f: MountainFrame, _ r: NSRect) {
        let L = f.light, V = MountainWorld.verge, S = f.season
        let map = MountainWorld.nearMap, per = MountainWorld.loop
        let off = f.s - f.carX                                            // u = off + x
        let u0 = off + r.minX - 50, u1 = off + r.maxX + 50
        let marks = MountainWorld.landmarks(from: u0, to: u1, t: f.t)

        // the static roadside (the trees, the houses, the verge's own treatment, the city's palms and lamps): one
        // loop's worth, cached and slid into place as the car moves.
        let key = "near|\(S)|\(lightKey(L))"
        if let t = tile(key, width: per, height: 30, scale: cacheScale(g), { drawRoadsideStatic(season: S, light: L, shift: map[0].from) }) {
            drawLoopingTile(t, origin: map[0].from, off: off, in: r)
        } else {
            drawRoadsideStatic(season: S, light: L, shift: off)
        }

        // the family's house and everyone by the road: they wave, walk or stroll, so they are drawn fresh every frame
        for m in marks where m.kind == .house { drawHouse(g, f, x: m.u - off, base: V + 0.2) }
        for m in marks {
            let x = m.u - off
            guard x > r.minX - 60 && x < r.maxX + 60 else { continue }
            let waving = f.greeted.map { abs($0.u - m.u) < 1 && $0.age < 2.2 } ?? false
            switch m.kind {
            case .walker: drawWalker(g, L, x: x, base: V + 0.1, t: f.t, id: m.id, wave: waving)
            case .fisherman: drawFisherman(g, L, x: x, base: V + 0.1, t: f.t, wave: waving)
            case .kaak: drawKaakSeller(g, L, x: x, base: V + 0.2, t: f.t, wave: waving)
            case .sign: drawFarayaSign(g, L, x: x, base: V + 0.2)
            case .hairpin: drawHairpinSign(g, L, x: x, base: V + 0.2)
            case .shepherd: drawShepherd(g, f, x: x, base: V + 0.2, wave: waving)
            case .snowman: S.snowy ? drawSnowman(g, L, x: x, base: V + 0.3, t: f.t) : drawFruitStand(g, L, x: x, base: V + 0.2, season: S)
            case .house: break
            }
        }
    }

    /// The roadside that never changes on its own: the generic trees and houses, the verge's own treatment, the
    /// city's palms and lamps. One loop's worth: screen/canvas x = u - shift (shift is the loop's own start when this
    /// is cached, or the live scroll offset when it is drawn straight in).
    private static func drawRoadsideStatic(season S: MountainSeason, light L: MountainLight, shift: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let V = MountainWorld.verge
        let map = MountainWorld.nearMap, per = MountainWorld.loop
        let u0 = map[0].from, u1 = u0 + per
        // the landmarks (folk and the house), at their resting spot: only their clearance round the generic things
        // matters here, so a walker's own little stroll (which moves with time) makes no difference to it
        let marks = MountainWorld.landmarks(from: u0, to: u1, t: 0)
        func clear(_ u: CGFloat) -> Bool { marks.allSatisfy { abs($0.u - u) > $0.kind.clearance + 7 || $0.kind.clearance == 0 } }
        let step: CGFloat = 40, N = Int(per / step)
        struct Slot { var u: CGFloat; var kk: Int; var zone: MountainZone }
        var slots: [Slot] = []
        var k = Int(floor(u0 / step))
        while CGFloat(k) * step < u1 {
            let kk = ((k % N) + N) % N
            let u = CGFloat(k) * step + (noise(kk, 31) - 0.5) * 14
            k += 1
            if clear(u) { slots.append(Slot(u: u, kk: kk, zone: MountainWorld.zone(u, map, per))) }
        }
        // 1. behind the verge
        for sl in slots {
            let x = sl.u - shift, h = noise(sl.kk, 33)
            switch sl.zone {
            case .city: break
            case .coast:
                if h < 0.34 { drawUmbrellaPine(g, L, x: x, base: V - 0.4, size: 0.9 + 0.25 * noise(sl.kk, 35)) }
                else if h < 0.67 { drawOleander(g, L, x: x, base: V - 0.6, season: S, seed: sl.kk) }
                else { drawCactus(g, L, x: x, base: V - 0.5, season: S) }
                if noise(sl.kk, 37) < 0.5 { drawOleander(g, L, x: x + 17, base: V - 0.6, season: S, seed: sl.kk + 3) }
            case .village:
                if h < 0.36 { drawVillageHouse(g, L, season: S, x: x, base: V - 0.6, u: sl.u, seed: sl.kk) }
                else if h < 0.7 { drawOlive(g, L, x: x, base: V - 0.8, seed: sl.kk) }
                else { drawCypress(g, L, x: x, base: V - 0.6, h: 13 + 3 * noise(sl.kk, 39)) }
                if noise(sl.kk, 41) < 0.45 { drawOlive(g, L, x: x + 19, base: V - 0.8, seed: sl.kk + 5) }
            case .alpine:
                drawPine(g, L, x: x, base: V - 0.4, h: 12 + 6 * h, snow: S.snowy)
                if noise(sl.kk, 43) < 0.55 { drawPine(g, L, x: x + 15, base: V - 0.4, h: 9 + 5 * noise(sl.kk, 45), snow: S.snowy) }
                if noise(sl.kk, 47) < 0.4 { drawRock(g, L, x: x + 26, base: V - 0.3, w: 5 + 3 * noise(sl.kk, 49), snow: S.snowy) }
            case .cedars:
                drawCedar(g, L, x: x, base: V - 0.3, size: 0.62 + 0.16 * h, snow: S.snowy)
                if noise(sl.kk, 51) < 0.6 { drawCedar(g, L, x: x + 21, base: V - 0.3, size: 0.38 + 0.1 * noise(sl.kk, 53), snow: S.snowy) }
            }
        }
        // 2. the verge, stretch by stretch
        for st in MountainWorld.stretches(u0, u1, map, per) {
            let x0 = st.from - shift, x1 = st.to - shift
            g.saveGState()
            g.clip(to: CGRect(x: x0, y: 0, width: x1 - x0, height: 30))
            switch st.zone {
            case .city: drawCorniche(g, L, x0, x1, off: shift)
            case .coast: drawGuardRail(g, L, x0, x1, off: shift, season: S)
            case .village: drawStoneWall(g, L, x0, x1, off: shift, snow: false, gaps: [])
            case .alpine: S.snowy ? drawSnowbank(g, L, x0, x1, off: shift) : drawRockyVerge(g, L, x0, x1, off: shift, season: S)
            case .cedars:
                drawStoneWall(g, L, x0, x1, off: shift, snow: S.snowy, gaps: marks.filter { $0.kind == .house }.map { $0.u - shift })
            }
            g.restoreGState()
        }
        // 3. in front of it: the city's palms and lamps
        for sl in slots where sl.zone == .city {
            let x = sl.u - shift
            if sl.kk % 2 == 0 {
                g.saveGState(); g.translateBy(x: x, y: V + 0.2); g.scaleBy(x: 1.75, y: 1.75)
                TwoCitiesArt.drawPalm(x: 0, ground: 0, n: L.dark)
                g.restoreGState()
            } else {
                g.saveGState(); g.translateBy(x: x, y: V + 0.2); g.scaleBy(x: 2.1, y: 2.1)
                TwoCitiesArt.drawLamp(x: 0, ground: 0, n: L.dark)
                g.restoreGState()
            }
        }
    }

    // MARK: Along the verge

    private static func drawCorniche(_ g: CGContext, _ L: MountainLight, _ x0: CGFloat, _ x1: CGFloat, off: CGFloat) {
        let V = MountainWorld.verge
        // the promenade's paving
        fillRect(g, L.tint(RGB(0.80, 0.77, 0.72)), CGRect(x: x0, y: V - 1.2, width: x1 - x0, height: 1.5))
        fillRect(g, L.tint(RGB(0.90, 0.88, 0.84)), CGRect(x: x0, y: V - 1.2, width: x1 - x0, height: 0.35))
        // the railing over the sea, its posts every 5 pt
        let rail = L.tint(RGB(0.80, 0.89, 0.95))
        fillRect(g, rail, CGRect(x: x0, y: V - 4.6, width: x1 - x0, height: 0.55))
        fillRect(g, rail.alpha(0.85), CGRect(x: x0, y: V - 2.9, width: x1 - x0, height: 0.4))
        let posts = CGMutablePath()
        var px = (floor((x0 + off) / 5) * 5) - off
        while px < x1 { posts.addRect(CGRect(x: px, y: V - 4.6, width: 0.45, height: 3.5)); px += 5 }
        fill(g, rail.lit(0.82), posts)
    }

    private static func drawGuardRail(_ g: CGContext, _ L: MountainLight, _ x0: CGFloat, _ x1: CGFloat, off: CGFloat, season: MountainSeason) {
        let V = MountainWorld.verge
        fillRect(g, L.tint(season.grass.lit(0.7)), CGRect(x: x0, y: V - 1.1, width: x1 - x0, height: 1.4))
        let posts = CGMutablePath(), dots = CGMutablePath()
        var px = (floor((x0 + off) / 9) * 9) - off
        var i = Int(floor((x0 + off) / 9))
        while px < x1 {
            posts.addRect(CGRect(x: px, y: V - 3.9, width: 0.8, height: 3.9))
            if i % 2 == 0 { dots.addRect(CGRect(x: px + 0.1, y: V - 3.0, width: 0.6, height: 0.5)) }
            px += 9; i += 1
        }
        fill(g, L.tint(RGB(0.38, 0.38, 0.42)), posts)
        fillRect(g, L.tint(RGB(0.70, 0.72, 0.76)), CGRect(x: x0, y: V - 3.7, width: x1 - x0, height: 1.5))
        fillRect(g, L.tint(RGB(0.88, 0.90, 0.93)), CGRect(x: x0, y: V - 3.5, width: x1 - x0, height: 0.4))
        fillRect(g, L.tint(RGB(0.50, 0.52, 0.56)), CGRect(x: x0, y: V - 2.45, width: x1 - x0, height: 0.25))
        fill(g, RGB(1, 0.3, 0.25).mix(RGB(1, 0.55, 0.35), L.lamps).mix(L.tint(RGB(0.9, 0.25, 0.2)), 1 - L.lamps), dots)
    }

    private static func drawStoneWall(_ g: CGContext, _ L: MountainLight, _ x0: CGFloat, _ x1: CGFloat, off: CGFloat, snow: Bool, gaps: [CGFloat]) {
        let V = MountainWorld.verge, top = V - 3.3
        let stone = L.tint(RGB(0.84, 0.75, 0.60)), joint = L.tint(RGB(0.60, 0.50, 0.38))
        var segs: [(CGFloat, CGFloat)] = [(x0, x1)]
        for gx in gaps {
            segs = segs.flatMap { s -> [(CGFloat, CGFloat)] in
                let a = gx - 9, b = gx + 9
                guard b > s.0 && a < s.1 else { return [s] }
                return [(s.0, min(s.1, a)), (max(s.0, b), s.1)].filter { $0.1 - $0.0 > 0.5 }
            }
        }
        for (a, b) in segs {
            fillRect(g, stone, CGRect(x: a, y: top, width: b - a, height: V + 0.3 - top))
            fillRect(g, L.tint(RGB(0.92, 0.86, 0.74)), CGRect(x: a, y: top - 0.5, width: b - a, height: 0.8))
            let j = CGMutablePath()
            j.addRect(CGRect(x: a, y: top + 1.5, width: b - a, height: 0.25))
            var bx = (floor((a + off) / 3.6) * 3.6) - off
            var row = 0
            while bx < b {
                j.addRect(CGRect(x: bx, y: top + 0.3, width: 0.25, height: 1.2))
                j.addRect(CGRect(x: bx + 1.8, y: top + 1.75, width: 0.25, height: 1.3))
                bx += 3.6; row += 1
            }
            fill(g, joint, j)
            if snow {
                let s = CGMutablePath()
                s.move(to: P(a, top + 0.1))
                var sx = a
                while sx < b { s.addLine(to: P(sx, top - 0.9 - 0.4 * CGFloat(sin(Double(sx + off) * 0.7)))); sx += 2 }
                s.addLine(to: P(b, top + 0.1)); s.closeSubpath()
                fill(g, L.tint(RGB(0.97, 0.98, 1.0)), s)
            }
        }
    }

    private static func drawSnowbank(_ g: CGContext, _ L: MountainLight, _ x0: CGFloat, _ x1: CGFloat, off: CGFloat) {
        let V = MountainWorld.verge
        let bank = CGMutablePath()
        bank.move(to: P(x0, V + 0.6))
        var x = x0
        while x <= x1 + 2 {
            let u = Double(x + off)
            bank.addLine(to: P(x, V - 2.4 - 0.9 * CGFloat(sin(u * 0.19)) - 0.5 * CGFloat(sin(u * 0.47 + 1))))
            x += 2
        }
        bank.addLine(to: P(x1 + 2, V + 0.6)); bank.closeSubpath()
        vfill(g, bank, L.tint(RGB(0.98, 0.99, 1.0)), L.tint(RGB(0.78, 0.84, 0.95)), V - 3.8, V + 0.6)
    }

    private static func drawRockyVerge(_ g: CGContext, _ L: MountainLight, _ x0: CGFloat, _ x1: CGFloat, off: CGFloat, season: MountainSeason) {
        let V = MountainWorld.verge
        fillRect(g, L.tint(season.pasture.lit(0.8)), CGRect(x: x0, y: V - 1.3, width: x1 - x0, height: 1.6))
        let rocks = CGMutablePath()
        var x = (floor((x0 + off) / 11) * 11) - off
        var i = Int(floor((x0 + off) / 11))
        while x < x1 {
            let w = 2 + 2.4 * noise(i, 57)
            rocks.addEllipse(in: CGRect(x: x + noise(i, 59) * 5, y: V - 1.4 - w * 0.35, width: w, height: w * 0.6))
            x += 11; i += 1
        }
        fill(g, L.tint(RGB(0.74, 0.72, 0.68)), rocks)
    }

    // MARK: Trees and houses by the road

    private static func drawUmbrellaPine(_ g: CGContext, _ L: MountainLight, x: CGFloat, base: CGFloat, size k: CGFloat) {
        let trunk = CGMutablePath()
        trunk.move(to: P(x - 0.6, base)); trunk.addQuadCurve(to: P(x + 1.6 * k, base - 13 * k), control: P(x - 0.4, base - 8 * k))
        stroke(g, L.tint(RGB(0.45, 0.30, 0.20)), trunk, 1.1)
        let c = L.tint(RGB(0.19, 0.39, 0.23)), hi = L.tint(RGB(0.29, 0.52, 0.30))
        let top = base - 13 * k
        for (dx, dy, rx, ry) in [(-4.0, 0.6, 4.2, 2.0), (1.6, -0.6, 5.0, 2.4), (6.2, 0.6, 3.6, 1.8)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            fillOval(g, c, oval(P(x + dx * k, top + dy * k), rx * k, ry * k))
        }
        fillOval(g, hi, oval(P(x + 0.6 * k, top - 1.3 * k), 3.2 * k, 1.1 * k))
    }

    private static func drawOleander(_ g: CGContext, _ L: MountainLight, x: CGFloat, base: CGFloat, season: MountainSeason, seed: Int) {
        let c = L.tint(RGB(0.26, 0.50, 0.30)), hi = L.tint(RGB(0.36, 0.62, 0.36))
        let bush = CGMutablePath()
        bush.addEllipse(in: oval(P(x - 2.4, base - 2.6), 2.8, 2.6)); bush.addEllipse(in: oval(P(x + 1.4, base - 3.6), 3.2, 3.4))
        bush.addEllipse(in: oval(P(x + 4.4, base - 2.2), 2.4, 2.2))
        fill(g, c, bush)
        fillOval(g, hi, oval(P(x + 0.8, base - 5.4), 2.0, 1.0))
        guard season.blossom > 0.2 else { return }
        let flowers = CGMutablePath()
        for i in 0..<Int(9 * season.blossom) {
            flowers.addEllipse(in: oval(P(x - 4.2 + noise(seed, 70 + i) * 9.6, base - 1.4 - noise(seed, 90 + i) * 5.4), 0.55, 0.5))
        }
        fill(g, L.tint(noise(seed, 99) < 0.5 ? RGB(1.0, 0.56, 0.74) : RGB(1.0, 0.94, 0.96)), flowers)
    }

    private static func drawCactus(_ g: CGContext, _ L: MountainLight, x: CGFloat, base: CGFloat, season: MountainSeason) {
        let c = L.tint(RGB(0.42, 0.62, 0.36))
        for (dx, dy, a) in [(0.0, -2.0, 0.0), (-2.2, -4.6, -0.5), (2.2, -4.8, 0.45), (0.2, -6.9, 0.1)] as [(CGFloat, CGFloat, CGFloat)] {
            g.saveGState(); g.translateBy(x: x + dx, y: base + dy); g.rotate(by: a)
            inked(g, CGPath(ellipseIn: oval(.zero, 1.4, 2.1), transform: nil), c, line: 0.3)
            g.restoreGState()
        }
        if season == .summer || season == .autumn {
            for (dx, dy) in [(-3.0, -6.2), (3.2, -6.6), (0.9, -8.8)] as [(CGFloat, CGFloat)] { fillOval(g, L.tint(RGB(0.95, 0.45, 0.25)), oval(P(x + dx, base + dy), 0.6, 0.6)) }
        }
    }

    private static func drawOlive(_ g: CGContext, _ L: MountainLight, x: CGFloat, base: CGFloat, seed: Int) {
        let trunk = CGMutablePath()
        trunk.move(to: P(x - 0.8, base)); trunk.addQuadCurve(to: P(x + 0.4, base - 4.6), control: P(x + 1.6, base - 2.0))
        stroke(g, L.tint(RGB(0.48, 0.40, 0.32)), trunk, 1.2)
        let c = L.tint(RGB(0.50, 0.60, 0.42)), d = L.tint(RGB(0.40, 0.50, 0.34))
        let crown = CGMutablePath()
        crown.addEllipse(in: oval(P(x - 2.6, base - 6.0), 3.2, 2.4)); crown.addEllipse(in: oval(P(x + 2.2, base - 6.6), 3.6, 2.6))
        crown.addEllipse(in: oval(P(x, base - 8.2), 3.0, 2.0))
        fill(g, d, crown)
        fillOval(g, c, oval(P(x - 0.2, base - 7.8), 2.6, 1.4))
        let olives = CGMutablePath()
        for i in 0..<5 { olives.addEllipse(in: oval(P(x - 4 + noise(seed, 110 + i) * 8, base - 5 - noise(seed, 120 + i) * 3.4), 0.3, 0.3)) }
        fill(g, L.tint(RGB(0.22, 0.20, 0.25)), olives)
    }

    private static func drawCypress(_ g: CGContext, _ L: MountainLight, x: CGFloat, base: CGFloat, h: CGFloat) {
        let p = CGMutablePath()
        p.move(to: P(x, base - h))
        p.addQuadCurve(to: P(x + 0.4, base), control: P(x + 4.0, base - h * 0.35))
        p.addLine(to: P(x - 0.4, base))
        p.addQuadCurve(to: P(x, base - h), control: P(x - 4.0, base - h * 0.35))
        fill(g, L.tint(RGB(0.15, 0.33, 0.22)), p)
        fill(g, L.tint(RGB(0.22, 0.44, 0.28)), poly([P(x - 0.3, base - h + 1), P(x + 1.2, base - h * 0.5), P(x - 0.6, base - h * 0.35)]))
    }

    private static func drawPine(_ g: CGContext, _ L: MountainLight, x: CGFloat, base: CGFloat, h: CGFloat, snow: Bool) {
        fillRect(g, L.tint(RGB(0.40, 0.27, 0.18)), CGRect(x: x - 0.5, y: base - 2.2, width: 1.0, height: 2.2))
        let c = L.tint(RGB(0.13, 0.33, 0.23)), hi = L.tint(RGB(0.20, 0.44, 0.28)), white = L.tint(RGB(0.97, 0.98, 1.0))
        for i in 0..<3 {
            let k = CGFloat(i)
            let yb = base - 1.8 - k * h * 0.26, w = h * (0.42 - k * 0.1), ht = h * 0.42
            fill(g, c, poly([P(x, yb - ht), P(x + w, yb), P(x - w, yb)]))
            fill(g, hi, poly([P(x, yb - ht), P(x - w * 0.5, yb - ht * 0.45), P(x - w * 0.15, yb - ht * 0.5)]))
            if snow { fill(g, white, poly([P(x, yb - ht), P(x + w * 0.55, yb - ht * 0.42), P(x, yb - ht * 0.58), P(x - w * 0.55, yb - ht * 0.42)])) }
        }
    }

    private static func drawRock(_ g: CGContext, _ L: MountainLight, x: CGFloat, base: CGFloat, w: CGFloat, snow: Bool) {
        let p = poly([P(x - w / 2, base), P(x - w * 0.4, base - w * 0.4), P(x - w * 0.05, base - w * 0.62), P(x + w * 0.35, base - w * 0.45), P(x + w / 2, base)])
        fill(g, L.tint(RGB(0.70, 0.68, 0.64)), p)
        fill(g, L.tint(RGB(0.58, 0.56, 0.54)), poly([P(x + w * 0.05, base - w * 0.55), P(x + w * 0.35, base - w * 0.45), P(x + w / 2, base), P(x + w * 0.1, base)]))
        if snow { fill(g, L.tint(RGB(0.97, 0.98, 1)), poly([P(x - w * 0.42, base - w * 0.38), P(x - w * 0.05, base - w * 0.66), P(x + w * 0.36, base - w * 0.47), P(x, base - w * 0.5)])) }
    }

    /// A stone house in a village: red tiles, an arched window or two, green shutters, lit at night, snow on the roof
    /// up in the mountains in winter.
    private static func drawVillageHouse(_ g: CGContext, _ L: MountainLight, season: MountainSeason, x: CGFloat, base: CGFloat, u: CGFloat, seed: Int) {
        let w = 18 + 6 * noise(seed, 130), h = 8.6 + 2.4 * noise(seed, 131)
        let x0 = x - w / 2, top = base - h
        let wall = L.tint([RGB(0.92, 0.84, 0.68), RGB(0.88, 0.78, 0.62), RGB(0.95, 0.90, 0.80)][seed % 3])
        fillRect(g, wall, CGRect(x: x0, y: top, width: w, height: h))
        fillRect(g, L.tint(RGB(0.0, 0.0, 0.0, 0.08)), CGRect(x: x0 + w - 2, y: top, width: 2, height: h))
        let roof = poly([P(x0 - 1.2, top), P(x0 + w + 1.2, top), P(x0 + w - 3.5, top - 4.2), P(x0 + 3.5, top - 4.2)])
        fill(g, L.tint(RGB(0.80, 0.30, 0.20)), roof)
        let tiles = CGMutablePath()
        for i in 1...2 { tiles.addRect(CGRect(x: x0 + CGFloat(i) * 1.1, y: top - CGFloat(i) * 1.4, width: w - CGFloat(i) * 2.2, height: 0.3)) }
        fill(g, L.tint(RGB(0.62, 0.20, 0.14)), tiles)
        if season.snowy && MountainWorld.altitude(at: u) > 0.6 {
            fill(g, L.tint(RGB(0.97, 0.98, 1)), poly([P(x0 + 2.4, top - 3.2), P(x0 + w - 2.4, top - 3.2), P(x0 + w - 3.5, top - 4.4), P(x0 + 3.5, top - 4.4)]))
        }
        // windows: arched, lit at night
        let count = w > 21 ? 3 : 2
        for i in 0..<count {
            let wx = x0 + 2.6 + CGFloat(i) * (w - 5.2 - 2.4) / CGFloat(max(1, count - 1))
            let lit = noise(seed, 140 + i) < 0.7
            let glass = lit ? RGB(0.28, 0.26, 0.32).mix(RGB(1.0, 0.80, 0.42), L.lamps) : L.tint(RGB(0.28, 0.26, 0.32))
            let win = CGMutablePath()
            win.addRect(CGRect(x: wx, y: top + 3.0, width: 2.4, height: 2.6))
            win.addEllipse(in: CGRect(x: wx, y: top + 1.8, width: 2.4, height: 2.4))
            fill(g, glass, win)
            fillRect(g, L.tint(RGB(0.25, 0.52, 0.42)), CGRect(x: wx - 1.0, y: top + 2.6, width: 0.8, height: 3.0))
            fillRect(g, L.tint(RGB(0.25, 0.52, 0.42)), CGRect(x: wx + 2.6, y: top + 2.6, width: 0.8, height: 3.0))
        }
        fill(g, L.tint(RGB(0.42, 0.26, 0.18)), rounded(CGRect(x: x0 + w * 0.5 - 1.3, y: base - 4.2, width: 2.6, height: 4.2), 1.2))
    }

    /// The family's house in the village: two storeys of sandstone, the triple arch upstairs, a red roof (snow on it
    /// in winter, smoke from the stove), green shutters, a lemon tree, pots of geraniums, the door lamp; every window
    /// warm when it gets dark.
    static func drawHouse(_ g: CGContext, _ f: MountainFrame, x cx: CGFloat, base: CGFloat) {
        let L = f.light, w: CGFloat = 46, h: CGFloat = 15.6
        let x0 = cx - w / 2, top = base - h
        let warm = RGB(1.0, 0.80, 0.42), glassDark = RGB(0.24, 0.24, 0.32)
        func glass(_ on: Bool) -> RGB { on ? glassDark.mix(warm, L.lamps).mix(L.tint(glassDark), L.lamps > 0.05 ? 0 : 1) : L.tint(glassDark) }
        // the lemon tree on the right
        line(g, L.tint(RGB(0.45, 0.32, 0.22)), [P(x0 + w + 4.2, base), P(x0 + w + 4.0, base - 5)], 1.0)
        let crown = CGMutablePath()
        crown.addEllipse(in: oval(P(x0 + w + 4.0, base - 7.8), 4.2, 3.6)); crown.addEllipse(in: oval(P(x0 + w + 6.4, base - 6.2), 2.6, 2.4))
        fill(g, L.tint(RGB(0.22, 0.46, 0.26)), crown)
        let lemons = CGMutablePath()
        for (dx, dy) in [(-2.4, -8.2), (0.6, -9.6), (2.0, -6.4), (4.6, -6.8), (-0.8, -6.0)] as [(CGFloat, CGFloat)] { lemons.addEllipse(in: oval(P(x0 + w + 4 + dx, base + dy), 0.6, 0.55)) }
        fill(g, L.tint(RGB(1.0, 0.88, 0.25)), lemons)
        // smoke from the stove's chimney (winter, or any evening)
        if f.season.snowy || L.dark > 0.3 {
            for i in 0..<4 {
                let u = CGFloat((f.t * 0.45 + Double(i) * 0.25).truncatingRemainder(dividingBy: 1))
                fillOval(g, RGB(0.85, 0.85, 0.9, 0.45 * (1 - u)).mix(RGB(0.5, 0.5, 0.6, 0.35 * (1 - u)), L.dark),
                         oval(P(x0 + 36.8 - u * 3 + CGFloat(sin(f.t * 1.3 + Double(i))) * 0.6, top - 8.6 - u * 6), 0.9 + u * 1.6, 0.8 + u * 1.3))
            }
        }
        fillRect(g, L.tint(RGB(0.80, 0.70, 0.54)), CGRect(x: x0 + 35.4, y: top - 8.6, width: 2.8, height: 6))
        // the walls, their stone courses
        let wall = L.tint(RGB(0.93, 0.82, 0.62))
        fillRect(g, wall, CGRect(x: x0, y: top, width: w, height: h))
        let course = CGMutablePath()
        var yy = top + 2.2
        while yy < base - 0.5 { course.addRect(CGRect(x: x0, y: yy, width: w, height: 0.22)); yy += 2.2 }
        fill(g, L.tint(RGB(0.78, 0.66, 0.48, 0.6)), course)
        fillRect(g, L.tint(RGB(0.84, 0.72, 0.54)), CGRect(x: x0, y: top + 7.4, width: w, height: 0.7))       // the floor band
        // the roof: red tiles, a hip, snow in winter
        let roof = poly([P(x0 - 2, top + 0.2), P(x0 + w + 2, top + 0.2), P(x0 + w - 6, top - 5.4), P(x0 + 6, top - 5.4)])
        fill(g, L.tint(RGB(0.80, 0.30, 0.20)), roof)
        let tiles = CGMutablePath()
        for i in 1...3 { tiles.addRect(CGRect(x: x0 - 2 + CGFloat(i) * 2.0, y: top + 0.2 - CGFloat(i) * 1.4, width: w + 4 - CGFloat(i) * 4.0, height: 0.32)) }
        fill(g, L.tint(RGB(0.62, 0.20, 0.14)), tiles)
        if f.season.snowy {
            let snow = CGMutablePath()
            snow.move(to: P(x0 + 1, top - 2.6)); snow.addLine(to: P(x0 + 6, top - 6.0)); snow.addLine(to: P(x0 + w - 6, top - 6.0)); snow.addLine(to: P(x0 + w - 1, top - 2.6))
            var sx = x0 + w - 1
            while sx > x0 + 1 { snow.addLine(to: P(sx, top - 2.4 + 0.7 * CGFloat(sin(Double(sx) * 1.7)))); sx -= 2.2 }
            snow.closeSubpath()
            fill(g, L.tint(RGB(0.97, 0.98, 1.0)), snow)
        }
        // upstairs: the triple arch in the middle, a window either side
        let ay = top + 1.4, ah: CGFloat = 5.4
        for i in 0..<3 {
            let ax = cx - 6.6 + CGFloat(i) * 4.6
            let arch = CGMutablePath()
            arch.addRect(CGRect(x: ax, y: ay + 1.6, width: 3.6, height: ah - 1.6))
            arch.addEllipse(in: CGRect(x: ax, y: ay, width: 3.6, height: 3.4))
            fill(g, glass(true), arch)
            fillRect(g, L.tint(RGB(0.95, 0.90, 0.80)), CGRect(x: ax + 1.6, y: ay + 1.2, width: 0.35, height: ah - 1.2))
        }
        fillRect(g, L.tint(RGB(0.30, 0.28, 0.32)), CGRect(x: cx - 7.6, y: ay + ah, width: 15.2, height: 0.5))      // the little balcony
        for wx in [x0 + 5.0, x0 + w - 8.6] {
            let win = CGMutablePath()
            win.addRect(CGRect(x: wx, y: ay + 1.4, width: 3.6, height: 3.8)); win.addEllipse(in: CGRect(x: wx, y: ay + 0.4, width: 3.6, height: 2.4))
            fill(g, glass(true), win)
            fillRect(g, L.tint(RGB(0.22, 0.50, 0.40)), CGRect(x: wx - 1.3, y: ay + 1.0, width: 1.1, height: 4.2))
            fillRect(g, L.tint(RGB(0.22, 0.50, 0.40)), CGRect(x: wx + 3.8, y: ay + 1.0, width: 1.1, height: 4.2))
        }
        // downstairs: the arched door with its lamp, two windows
        let door = CGMutablePath()
        door.addRect(CGRect(x: cx - 2.4, y: base - 5.4, width: 4.8, height: 5.4)); door.addEllipse(in: CGRect(x: cx - 2.4, y: base - 7.4, width: 4.8, height: 4.0))
        fill(g, L.tint(RGB(0.36, 0.22, 0.14)), door)
        fillRect(g, L.tint(RGB(0.28, 0.16, 0.10)), CGRect(x: cx - 0.15, y: base - 6.6, width: 0.3, height: 6.6))
        let lampP = P(cx + 4.0, base - 7.0)
        if L.lamps > 0.05 {
            g.drawRadialGradient(gradient(warm.alpha(0.6 * L.lamps), warm.alpha(0)), startCenter: lampP, startRadius: 0, endCenter: lampP, endRadius: 7, options: [])
        }
        fillOval(g, RGB(1, 0.93, 0.7).mix(L.tint(RGB(0.9, 0.85, 0.7)), 1 - L.lamps), oval(lampP, 0.7, 0.8))
        for wx in [x0 + 6.0, x0 + w - 9.6] {
            fill(g, glass(true), rounded(CGRect(x: wx, y: base - 6.4, width: 3.6, height: 3.6), 0.8))
            fillRect(g, L.tint(RGB(0.22, 0.50, 0.40)), CGRect(x: wx - 1.3, y: base - 6.8, width: 1.1, height: 4.2))
            fillRect(g, L.tint(RGB(0.22, 0.50, 0.40)), CGRect(x: wx + 3.8, y: base - 6.8, width: 1.1, height: 4.2))
        }
        // pots of geraniums either side of the door
        for px in [cx - 5.6, cx + 5.2] {
            fill(g, L.tint(RGB(0.74, 0.40, 0.26)), poly([P(px - 1.1, base - 1.6), P(px + 1.1, base - 1.6), P(px + 0.8, base), P(px - 0.8, base)]))
            fillOval(g, L.tint(RGB(0.25, 0.52, 0.28)), oval(P(px, base - 2.3), 1.4, 0.9))
            for (dx, dy) in [(-0.6, -2.7), (0.5, -2.9), (0.0, -2.2)] as [(CGFloat, CGFloat)] { fillOval(g, L.tint(RGB(0.95, 0.22, 0.30)), oval(P(px + dx, base + dy), 0.4, 0.4)) }
        }
    }

    // MARK: People by the road (the passers-by; the family is FamilyArt's)

    struct FolkLook {
        var skin: MountainRGB, shirt: MountainRGB, pants: MountainRGB, hair: MountainRGB
        /// 0 bare, 1 a cap, 2 a keffiyeh, 3 a beanie, 4 a headband
        var hat: Int
        var hatColor: MountainRGB
    }

    /// A small passer-by in the family's style (an ink outline, a round head, dot eyes), `h` tall, the soles at
    /// `feet`. `wave` raises the front arm and waves; `sitting` sits on something `seat` high.
    private static func drawFolk(_ g: CGContext, _ L: MountainLight, _ p: FolkLook, feet: CGPoint, height h: CGFloat, facing: CGFloat,
                                 t: Double, walk: Bool = false, wave: Bool = false, sitting: Bool = false, frontHand: CGPoint? = nil) {
        let k = h / 15
        g.saveGState()
        g.translateBy(x: feet.x, y: feet.y); g.scaleBy(x: k * facing, y: k)
        let skin = L.tint(p.skin), shirt = L.tint(p.shirt), pants = L.tint(p.pants), hair = L.tint(p.hair)
        let sw = walk ? CGFloat(sin(t * 2 * .pi * 1.5)) : 0
        let bob = walk ? abs(sw) * 0.35 : CGFloat(sin(t * 1.9)) * 0.1
        let shoe = L.tint(RGB(0.25, 0.20, 0.22))
        if sitting {
            limb(g, [P(-1.0, -4.2), P(2.4, -4.0), P(2.6, -0.6)], 1.6, pants)
            limb(g, [P(0.4, -4.2), P(3.6, -4.0), P(3.8, -0.6)], 1.6, pants)
            fillOval(g, shoe, oval(P(3.0, -0.4), 1.0, 0.5)); fillOval(g, shoe, oval(P(4.2, -0.4), 1.0, 0.5))
        } else {
            limb(g, [P(-0.9, -4.8), P(-0.9 + 1.1 * sw, -0.6)], 1.6, pants)
            limb(g, [P(0.9, -4.8), P(0.9 - 1.1 * sw, -0.6)], 1.6, pants)
            fillOval(g, shoe, oval(P(-0.5 + 1.1 * sw, -0.4), 1.0, 0.5)); fillOval(g, shoe, oval(P(1.3 - 1.1 * sw, -0.4), 1.0, 0.5))
        }
        let y0 = (sitting ? 0.6 : 0) - bob
        // the back arm, the body
        limb(g, [P(-1.8, -8.6 + y0), P(-2.3 - 0.8 * sw, -5.4 + y0)], 1.3, shirt)
        inked(g, rounded(CGRect(x: -2.6, y: -9.8 + y0, width: 5.2, height: 5.8), 1.9), shirt)
        // the head
        let hc = P(0.3, -12.6 + y0)
        if p.hat == 2 {   // the keffiyeh hangs down the back
            inked(g, poly([P(hc.x - 3.4, hc.y - 1), P(hc.x + 1.2, hc.y - 1.4), P(hc.x - 1.2, hc.y + 5.2), P(hc.x - 3.8, hc.y + 4.6)]), L.tint(p.hatColor))
        }
        inked(g, CGPath(ellipseIn: oval(hc, 3.0, 2.9), transform: nil), skin)
        switch p.hat {
        case 1:
            fill(g, L.tint(p.hatColor), CGPath(ellipseIn: CGRect(x: hc.x - 3.0, y: hc.y - 3.2, width: 6.0, height: 3.6), transform: nil))
            fill(g, L.tint(p.hatColor.lit(0.8)), rounded(CGRect(x: hc.x + 0.6, y: hc.y - 1.0, width: 3.6, height: 0.8), 0.4))
        case 2:
            let kef = CGMutablePath()
            kef.addEllipse(in: CGRect(x: hc.x - 3.3, y: hc.y - 3.4, width: 6.4, height: 4.0))
            fill(g, L.tint(p.hatColor), kef)
            let dots = CGMutablePath()
            for i in 0..<5 { dots.addEllipse(in: oval(P(hc.x - 2.4 + CGFloat(i) * 1.2, hc.y - 2.0 + CGFloat(i % 2) * 0.6), 0.25, 0.25)) }
            fill(g, L.tint(RGB(0.85, 0.15, 0.2)), dots)
            fillRect(g, L.tint(RGB(0.1, 0.1, 0.12)), CGRect(x: hc.x - 3.1, y: hc.y - 2.0, width: 6.2, height: 0.6))     // the agal
        case 3:
            fill(g, L.tint(p.hatColor), CGPath(ellipseIn: CGRect(x: hc.x - 3.1, y: hc.y - 3.8, width: 6.2, height: 4.2), transform: nil))
            fillOval(g, L.tint(p.hatColor.lit(1.2)), oval(P(hc.x - 0.4, hc.y - 3.8), 0.9, 0.9))
        default:
            fill(g, hair, CGPath(ellipseIn: CGRect(x: hc.x - 3.1, y: hc.y - 3.1, width: 6.0, height: 3.2), transform: nil))
            fill(g, hair, CGPath(ellipseIn: CGRect(x: hc.x - 3.3, y: hc.y - 2.0, width: 2.4, height: 3.6), transform: nil))
            if p.hat == 4 { fillRect(g, L.tint(p.hatColor), CGRect(x: hc.x - 3.0, y: hc.y - 2.0, width: 6.0, height: 0.9)) }
        }
        let face = L.tint(faceInk)
        fillOval(g, face, oval(P(hc.x + 0.7, hc.y + 0.3), 0.42, 0.48))
        fillOval(g, face, oval(P(hc.x + 2.2, hc.y + 0.3), 0.42, 0.48))
        fillOval(g, RGB(1, 0.58, 0.68, 0.5), oval(P(hc.x + 2.4, hc.y + 1.5), 0.6, 0.35))
        let smile = CGMutablePath()
        smile.addArc(center: P(hc.x + 1.4, hc.y + 1.3), radius: 0.7, startAngle: 0.3, endAngle: .pi - 0.3, clockwise: false)
        stroke(g, face, smile, 0.3)
        // the front arm
        if wave {
            let a = CGFloat(sin(t * 2 * .pi * 2.2)) * 0.9
            limb(g, [P(1.8, -8.6 + y0), P(3.4, -10.6 + y0), P(3.6 + a, -13.6 + y0)], 1.3, shirt)
            fillOval(g, skin, oval(P(3.6 + a, -14.0 + y0), 0.9, 0.9))
        } else if let hnd = frontHand {
            limb(g, [P(1.8, -8.6 + y0), hnd], 1.3, shirt)
            fillOval(g, skin, oval(hnd, 0.85, 0.85))
        } else {
            limb(g, [P(1.8, -8.6 + y0), P(2.3 + 0.8 * sw, -5.4 + y0)], 1.3, shirt)
            fillOval(g, skin, oval(P(2.3 + 0.8 * sw, -5.2 + y0), 0.8, 0.8))
        }
        g.restoreGState()
    }

    private static let walkers: [FolkLook] = [
        FolkLook(skin: RGB(0.94, 0.76, 0.62), shirt: RGB(0.95, 0.40, 0.45), pants: RGB(0.24, 0.26, 0.36), hair: RGB(0.18, 0.12, 0.10), hat: 4, hatColor: RGB(1, 1, 1)),
        FolkLook(skin: RGB(0.84, 0.62, 0.46), shirt: RGB(0.30, 0.62, 0.86), pants: RGB(0.85, 0.84, 0.80), hair: RGB(0.12, 0.09, 0.08), hat: 1, hatColor: RGB(0.95, 0.95, 0.95)),
        FolkLook(skin: RGB(0.96, 0.82, 0.70), shirt: RGB(0.98, 0.80, 0.30), pants: RGB(0.40, 0.30, 0.50), hair: RGB(0.40, 0.24, 0.14), hat: 0, hatColor: RGB(0, 0, 0)),
    ]

    private static func drawWalker(_ g: CGContext, _ L: MountainLight, x: CGFloat, base: CGFloat, t: Double, id: Int, wave: Bool) {
        let look = walkers[id % walkers.count]
        drawFolk(g, L, look, feet: P(x, base), height: 13.5, facing: id % 2 == 0 ? 1 : -1, t: t + Double(id), walk: !wave, wave: wave)
    }

    /// An old man fishing off the corniche: a bucket for a stool, a long rod over the railing, the line down to the sea.
    private static func drawFisherman(_ g: CGContext, _ L: MountainLight, x: CGFloat, base: CGFloat, t: Double, wave: Bool) {
        fill(g, L.tint(RGB(0.30, 0.50, 0.75)), poly([P(x - 2.2, base - 4.0), P(x + 2.2, base - 4.0), P(x + 1.8, base), P(x - 1.8, base)]))
        let tip = P(x - 13, base - 19 + 0.5 * CGFloat(sin(t * 1.3)))
        line(g, L.tint(RGB(0.25, 0.20, 0.18)), [P(x + 1.2, base - 7.6), tip], 0.5)
        line(g, L.tint(RGB(0.95, 0.95, 0.95, 0.7)), [tip, P(tip.x - 1.2, base - 4.8)], 0.2)
        let look = FolkLook(skin: RGB(0.86, 0.66, 0.50), shirt: RGB(0.55, 0.62, 0.48), pants: RGB(0.30, 0.28, 0.34), hair: RGB(0.85, 0.85, 0.85), hat: 1, hatColor: RGB(0.25, 0.30, 0.45))
        drawFolk(g, L, look, feet: P(x - 3.4, base), height: 13, facing: -1, t: t, wave: wave, sitting: true,
                 frontHand: wave ? nil : P(-4.0, -8.4))
        // a bucket of the day's catch
        fill(g, L.tint(RGB(0.85, 0.85, 0.88)), poly([P(x + 3.4, base - 2.4), P(x + 6.0, base - 2.4), P(x + 5.6, base), P(x + 3.8, base)]))
    }

    /// The ka'ak seller and his cart: the sesame rings on their pole, a striped awning, two bicycle wheels.
    private static func drawKaakSeller(_ g: CGContext, _ L: MountainLight, x: CGFloat, base: CGFloat, t: Double, wave: Bool) {
        let wood = L.tint(RGB(0.62, 0.40, 0.22)), dark = L.tint(RGB(0.20, 0.18, 0.22))
        for wx in [x - 4.0, x + 4.0] {
            let wh = CGPath(ellipseIn: oval(P(wx, base - 2.0), 2.0, 2.0), transform: nil)
            g.addPath(wh); g.setStrokeColor(dark.cg); g.setLineWidth(0.55); g.strokePath()
        }
        inked(g, rounded(CGRect(x: x - 6.2, y: base - 7.6, width: 12.4, height: 4.0), 0.6), wood, line: 0.35)
        // the glass box of ka'ak, the rings stacked on the pole
        fill(g, L.tint(RGB(0.85, 0.92, 0.95, 0.7)), CGPath(rect: CGRect(x: x - 5.4, y: base - 11.4, width: 6.4, height: 3.8), transform: nil))
        let ring = L.tint(RGB(0.86, 0.58, 0.28))
        for i in 0..<3 {
            let rc = CGPath(ellipseIn: oval(P(x - 4.0 + CGFloat(i) * 2.0, base - 9.4), 1.0, 1.1), transform: nil)
            g.addPath(rc); g.setStrokeColor(ring.cg); g.setLineWidth(0.6); g.strokePath()
        }
        line(g, dark, [P(x + 4.4, base - 7.6), P(x + 4.4, base - 17.6)], 0.45)
        for i in 0..<4 {
            let rc = CGPath(ellipseIn: oval(P(x + 4.4, base - 16.6 + CGFloat(i) * 2.2), 1.3, 1.0), transform: nil)
            g.addPath(rc); g.setStrokeColor(ring.cg); g.setLineWidth(0.75); g.strokePath()
        }
        // the awning
        for i in 0..<6 {
            fillRect(g, L.tint(i % 2 == 0 ? RGB(0.90, 0.22, 0.24) : RGB(0.98, 0.97, 0.95)), CGRect(x: x - 6.6 + CGFloat(i) * 1.9, y: base - 13.4, width: 1.9, height: 1.4))
        }
        line(g, dark, [P(x - 6.2, base - 12.0), P(x - 6.2, base - 7.6)], 0.35)
        let look = FolkLook(skin: RGB(0.88, 0.68, 0.52), shirt: RGB(0.96, 0.96, 0.94), pants: RGB(0.30, 0.30, 0.38), hair: RGB(0.15, 0.10, 0.08), hat: 1, hatColor: RGB(0.85, 0.25, 0.25))
        drawFolk(g, L, look, feet: P(x - 9.4, base), height: 14, facing: 1, t: t, wave: wave, frontHand: wave ? nil : P(3.4, -6.4))
    }

    private static func drawFarayaSign(_ g: CGContext, _ L: MountainLight, x: CGFloat, base: CGFloat) {
        let post = L.tint(RGB(0.55, 0.56, 0.60))
        fillRect(g, post, CGRect(x: x - 8, y: base - 12.5, width: 0.8, height: 12.5))
        fillRect(g, post, CGRect(x: x + 7.2, y: base - 12.5, width: 0.8, height: 12.5))
        let board = CGRect(x: x - 11, y: base - 21.6, width: 22, height: 9.8)
        fill(g, L.tint(RGB(0.10, 0.32, 0.66)), rounded(board, 1.0))
        stroke(g, L.tint(RGB(0.95, 0.96, 0.98)), rounded(board.insetBy(dx: 0.7, dy: 0.7), 0.7), 0.4)
        let white = L.tint(RGB(1, 1, 1))
        let ar = text("فاريا", size: 4.4, weight: .bold, color: white)
        draw(ar, at: P(board.minX + 2.2, board.minY + 0.4))
        let en = text("Faraya", size: 4.0, weight: .bold, color: white)
        draw(en, at: P(board.minX + 2.0, board.minY + 4.6))
        // the arrow up and to the right
        line(g, white, [P(board.maxX - 6.0, board.maxY - 2.0), P(board.maxX - 2.4, board.minY + 2.4)], 0.7)
        fill(g, white, poly([P(board.maxX - 1.6, board.minY + 1.4), P(board.maxX - 4.0, board.minY + 2.2), P(board.maxX - 2.2, board.minY + 4.0)]))
    }

    private static func drawHairpinSign(_ g: CGContext, _ L: MountainLight, x: CGFloat, base: CGFloat) {
        fillRect(g, L.tint(RGB(0.55, 0.56, 0.60)), CGRect(x: x - 0.4, y: base - 9, width: 0.8, height: 9))
        let c = P(x, base - 11.6)
        let d = poly([P(c.x, c.y - 3.4), P(c.x + 3.4, c.y), P(c.x, c.y + 3.4), P(c.x - 3.4, c.y)])
        fill(g, L.tint(RGB(1.0, 0.82, 0.15)), d)
        stroke(g, L.tint(RGB(0.1, 0.1, 0.12)), d, 0.35)
        line(g, L.tint(RGB(0.1, 0.1, 0.12)), [P(c.x - 0.8, c.y + 1.8), P(c.x - 0.8, c.y - 0.2), P(c.x + 0.8, c.y - 0.6), P(c.x + 0.8, c.y - 1.9)], 0.5)
    }

    /// A shepherd in his keffiyeh with his crook, among his flock: Awassi sheep (cream fleece, brown faces) and black
    /// mountain goats, grazing.
    private static func drawShepherd(_ g: CGContext, _ f: MountainFrame, x: CGFloat, base: CGFloat, wave: Bool) {
        let L = f.light, t = f.t
        let flock: [(dx: CGFloat, dy: CGFloat, goat: Bool)] = [(-26, -0.4, false), (-19, 0.6, true), (-12, -0.2, false), (-5, 0.4, false),
                                                                (10, 0.2, false), (17, -0.3, true), (24, 0.5, false), (30, -0.1, false)]
        for (i, a) in flock.enumerated() where a.dy < 0 { drawSheep(g, L, P(x + a.dx, base + a.dy), t: t + Double(i) * 1.3, goat: a.goat, facing: i % 3 == 0 ? -1 : 1) }
        let look = FolkLook(skin: RGB(0.80, 0.58, 0.42), shirt: RGB(0.42, 0.34, 0.28), pants: RGB(0.30, 0.28, 0.30), hair: RGB(0.2, 0.15, 0.12), hat: 2, hatColor: RGB(0.97, 0.96, 0.94))
        // the crook
        let cx = x + (wave ? -2.6 : 3.4)
        let crook = CGMutablePath()
        crook.move(to: P(cx, base)); crook.addLine(to: P(cx, base - 16.4))
        crook.addArc(center: P(cx + 1.1, base - 16.4), radius: 1.1, startAngle: .pi, endAngle: 0, clockwise: false)
        stroke(g, L.tint(RGB(0.48, 0.32, 0.18)), crook, 0.55)
        drawFolk(g, L, look, feet: P(x, base), height: 15, facing: 1, t: t, wave: wave, frontHand: wave ? nil : P(3.0, -9.4))
        for (i, a) in flock.enumerated() where a.dy >= 0 { drawSheep(g, L, P(x + a.dx, base + a.dy), t: t + Double(i) * 1.3, goat: a.goat, facing: i % 3 == 0 ? -1 : 1) }
    }

    private static func drawSheep(_ g: CGContext, _ L: MountainLight, _ p: CGPoint, t: Double, goat: Bool, facing: CGFloat) {
        g.saveGState()
        g.translateBy(x: p.x, y: p.y); g.scaleBy(x: facing, y: 1)
        let graze = CGFloat(max(0, sin(t * 0.9))) * 1.4
        let legs = L.tint(goat ? RGB(0.12, 0.10, 0.10) : RGB(0.30, 0.22, 0.18))
        for lx in [-2.0, -0.8, 1.2, 2.2] as [CGFloat] { fillRect(g, legs, CGRect(x: lx, y: -1.8, width: 0.45, height: 1.8)) }
        if goat {
            inked(g, rounded(CGRect(x: -3.0, y: -4.4, width: 6.0, height: 2.9), 1.3), L.tint(RGB(0.14, 0.12, 0.12)), line: 0.3)
            fillRect(g, L.tint(RGB(0.14, 0.12, 0.12)), CGRect(x: -3.4, y: -4.6, width: 0.6, height: 1.2))                       // the tail up
            let head = P(3.6, -4.4 + graze)
            fill(g, L.tint(RGB(0.14, 0.12, 0.12)), CGPath(ellipseIn: oval(head, 1.3, 1.0), transform: nil))
            let horn = CGMutablePath(); horn.move(to: P(head.x - 0.2, head.y - 0.8)); horn.addQuadCurve(to: P(head.x - 2.0, head.y - 1.4), control: P(head.x - 0.6, head.y - 2.4))
            stroke(g, L.tint(RGB(0.62, 0.56, 0.48)), horn, 0.4)
            fillOval(g, L.tint(RGB(0.10, 0.08, 0.08)), oval(P(head.x - 0.4, head.y + 0.9), 0.4, 0.9))                         // the long ear
        } else {
            let fleece = CGMutablePath()
            for (dx, dy, r) in [(-2.2, -3.2, 1.6), (-0.6, -3.9, 1.7), (1.2, -3.6, 1.6), (2.0, -2.8, 1.3), (-0.4, -2.6, 1.6)] as [(CGFloat, CGFloat, CGFloat)] {
                fleece.addEllipse(in: oval(P(dx, dy), r, r * 0.9))
            }
            g.addPath(fleece); g.setStrokeColor(ink.alpha(0.8).cg); g.setLineWidth(0.6); g.strokePath()
            fill(g, L.tint(RGB(0.96, 0.93, 0.86)), fleece)
            let head = P(3.4, -3.6 + graze)
            fill(g, L.tint(RGB(0.48, 0.32, 0.22)), CGPath(ellipseIn: oval(head, 1.2, 1.0), transform: nil))
            fillOval(g, L.tint(RGB(0.40, 0.26, 0.18)), oval(P(head.x - 0.8, head.y - 0.5), 0.7, 0.35))
        }
        g.restoreGState()
    }

    private static func drawSnowman(_ g: CGContext, _ L: MountainLight, x: CGFloat, base: CGFloat, t: Double) {
        let snow = L.tint(RGB(0.97, 0.98, 1.0)), shade = L.tint(RGB(0.80, 0.86, 0.96))
        for (y, r) in [(-3.2, 3.4), (-8.6, 2.6), (-12.6, 2.0)] as [(CGFloat, CGFloat)] {
            g.addPath(CGPath(ellipseIn: oval(P(x, base + y), r, r), transform: nil)); g.setStrokeColor(ink.alpha(0.6).cg); g.setLineWidth(0.7); g.strokePath()
        }
        for (y, r) in [(-3.2, 3.4), (-8.6, 2.6), (-12.6, 2.0)] as [(CGFloat, CGFloat)] {
            fillOval(g, snow, oval(P(x, base + y), r, r))
            fillOval(g, shade, oval(P(x + r * 0.35, base + y + r * 0.3), r * 0.55, r * 0.5))
        }
        // a scarf in the flag's colours, a carrot, coal eyes, stick arms, a cap
        fillRect(g, L.tint(RGB(0.90, 0.15, 0.18)), CGRect(x: x - 2.1, y: base - 11.0, width: 4.2, height: 0.9))
        fillRect(g, L.tint(RGB(0.90, 0.15, 0.18)), CGRect(x: x + 0.8, y: base - 10.6, width: 1.0, height: 2.6 + 0.3 * CGFloat(sin(t * 3))))
        fill(g, L.tint(RGB(1.0, 0.55, 0.15)), poly([P(x + 1.0, base - 12.9), P(x + 3.6, base - 12.4), P(x + 1.0, base - 12.1)]))
        fillOval(g, L.tint(RGB(0.1, 0.1, 0.12)), oval(P(x - 0.5, base - 13.4), 0.32, 0.32))
        fillOval(g, L.tint(RGB(0.1, 0.1, 0.12)), oval(P(x + 0.9, base - 13.4), 0.32, 0.32))
        line(g, L.tint(RGB(0.42, 0.28, 0.18)), [P(x - 2.4, base - 9.2), P(x - 5.6, base - 11.4)], 0.4)
        line(g, L.tint(RGB(0.42, 0.28, 0.18)), [P(x + 2.4, base - 9.2), P(x + 5.4, base - 10.4 + 0.4 * CGFloat(sin(t * 2)))], 0.4)
        fill(g, L.tint(RGB(0.20, 0.45, 0.80)), CGPath(ellipseIn: CGRect(x: x - 2.0, y: base - 15.6, width: 4.0, height: 2.4), transform: nil))
        fillOval(g, L.tint(RGB(1, 1, 1)), oval(P(x, base - 15.7), 0.6, 0.6))
    }

    /// Out of the snow season: a stand of the mountain's fruit (cherries in summer, apples in autumn, strawberries in
    /// spring) under an umbrella.
    private static func drawFruitStand(_ g: CGContext, _ L: MountainLight, x: CGFloat, base: CGFloat, season: MountainSeason) {
        let wood = L.tint(RGB(0.62, 0.42, 0.24))
        fillRect(g, wood, CGRect(x: x - 7, y: base - 5.4, width: 14, height: 1.0))
        for lx in [x - 6.4, x + 5.6] { fillRect(g, wood, CGRect(x: lx, y: base - 5, width: 0.8, height: 5)) }
        let fruit = season == .summer ? RGB(0.80, 0.08, 0.20) : (season == .autumn ? RGB(0.90, 0.25, 0.18) : RGB(0.95, 0.22, 0.30))
        for i in 0..<3 {
            let cx = x - 4.4 + CGFloat(i) * 4.4
            fill(g, L.tint(RGB(0.76, 0.58, 0.36)), CGPath(rect: CGRect(x: cx - 2, y: base - 7.6, width: 4, height: 2.2), transform: nil))
            let pile = CGMutablePath()
            for j in 0..<4 { pile.addEllipse(in: oval(P(cx - 1.3 + CGFloat(j) * 0.9, base - 8.0 - CGFloat(j % 2) * 0.6), 0.7, 0.7)) }
            fill(g, L.tint(i == 1 ? RGB(0.95, 0.80, 0.25) : fruit), pile)
        }
        line(g, L.tint(RGB(0.4, 0.4, 0.42)), [P(x + 0.5, base - 5), P(x + 0.5, base - 15)], 0.4)
        let um = CGMutablePath()
        um.move(to: P(x - 8.4, base - 13.0)); um.addQuadCurve(to: P(x + 9.4, base - 13.0), control: P(x + 0.5, base - 19.6)); um.closeSubpath()
        fill(g, L.tint(RGB(0.95, 0.90, 0.80)), um)
        fill(g, L.tint(RGB(0.25, 0.55, 0.40)), poly([P(x - 2.4, base - 13.0), P(x + 0.5, base - 16.3), P(x + 3.4, base - 13.0)]))
    }

    /// A passer-by waving back says hello in a little bubble over their head.
    private static func drawGreeting(_ g: CGContext, _ f: MountainFrame, _ r: NSRect) {
        guard let gr = f.greeted, gr.age >= 0.15, gr.age < 2.2 else { return }
        let x = gr.u - (f.s - f.carX)
        guard x > r.minX - 40 && x < r.maxX + 40 else { return }
        let a = CGFloat(min(1, (gr.age - 0.15) / 0.2)) * CGFloat(min(1, (2.2 - gr.age) / 0.3))
        let s = text(gr.text, size: 6.2, weight: .bold, color: RGB(0.20, 0.08, 0.30))
        let w = s.size().width + 5, h: CGFloat = 7.6
        let cx = min(max(x + 2, r.minX + w / 2 + 2), r.maxX - w / 2 - 2)
        let box = CGRect(x: cx - w / 2, y: 0.9, width: w, height: h)
        g.saveGState()
        g.setAlpha(a)
        fill(g, RGB(1, 1, 1, 0.95), rounded(box, 3.5))
        fill(g, RGB(1, 1, 1, 0.95), poly([P(cx - 1.4, box.maxY - 0.2), P(cx + 1.4, box.maxY - 0.2), P(x + 1, box.maxY + 2.0)]))
        draw(s, at: P(box.minX + 2.5, box.minY + 0.1))
        g.restoreGState()
    }

    // MARK: The road

    /// The road surface never changes on its own either (no part of it depends on the time): cached the same way.
    private static func drawRoad(_ g: CGContext, _ f: MountainFrame, _ r: NSRect) {
        let L = f.light, S = f.season
        let off = f.s - f.carX
        let key = "road|\(S)|\(lightKey(L))"
        if let t = tile(key, width: MountainWorld.loop, height: 30, scale: cacheScale(g), { drawRoadStatic(season: S, light: L, shift: MountainWorld.nearMap[0].from) }) {
            drawLoopingTile(t, origin: MountainWorld.nearMap[0].from, off: off, in: r)
        } else {
            drawRoadStatic(season: S, light: L, shift: off)
        }
    }

    /// The road's surface, its kerb and lane markings, its snow: one loop's worth, at `shift` (screen/canvas x = u -
    /// shift; the loop's own start when cached, the live scroll offset when drawn straight in).
    private static func drawRoadStatic(season S: MountainSeason, light L: MountainLight, shift: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let V = MountainWorld.verge
        let map = MountainWorld.nearMap, per = MountainWorld.loop
        let u0 = map[0].from, u1 = u0 + per
        let stretches = MountainWorld.stretches(u0, u1, map, per)
        for st in stretches {
            let x0 = st.from - shift, x1 = st.to - shift
            let city = st.zone == .city
            fillRect(g, L.tint(city ? RGB(0.30, 0.30, 0.34) : RGB(0.36, 0.35, 0.38)), CGRect(x: x0, y: V + 0.2, width: x1 - x0, height: 30 - V))
            if city {
                // Lebanon's black-and-yellow kerb
                let yellow = CGMutablePath()
                var kx = (floor((x0 + shift) / 6) * 6) - shift
                while kx < x1 { yellow.addRect(CGRect(x: kx, y: V + 0.2, width: 3, height: 0.9)); kx += 6 }
                fillRect(g, L.tint(RGB(0.12, 0.12, 0.14)), CGRect(x: x0, y: V + 0.2, width: x1 - x0, height: 0.9))
                g.saveGState(); g.clip(to: CGRect(x: x0, y: 0, width: x1 - x0, height: 30))
                fill(g, L.tint(RGB(1.0, 0.82, 0.10)), yellow)
                g.restoreGState()
            } else {
                fillRect(g, L.tint(RGB(0.90, 0.90, 0.88, 0.8)), CGRect(x: x0, y: V + 0.6, width: x1 - x0, height: 0.35))
                if S.snowy && (st.zone == .alpine || st.zone == .cedars) {
                    let s = CGMutablePath()
                    var sx = x0
                    while sx < x1 {
                        let u = Double(sx + shift)
                        s.addEllipse(in: CGRect(x: sx, y: V + 0.1, width: 4 + 3 * CGFloat(abs(sin(u * 0.3))), height: 0.8 + 0.5 * CGFloat(abs(sin(u * 0.7)))))
                        sx += 5
                    }
                    fill(g, L.tint(RGB(0.96, 0.97, 1.0, 0.9)), s)
                }
            }
        }
        // the middle line, dashed
        let dashes = CGMutablePath()
        var dx = (floor(u0 / 14) * 14) - shift
        while dx < u1 - shift + 14 { dashes.addRect(CGRect(x: dx, y: 27.0, width: 7, height: 0.45)); dx += 14 }
        fill(g, L.tint(RGB(0.95, 0.93, 0.85, 0.75)), dashes)
    }

    // MARK: Traffic the other way

    private static func drawTraffic(_ g: CGContext, _ f: MountainFrame, _ r: NSRect) {
        let off = f.s - f.carX
        for v in f.traffic {
            let x = v.u - off
            guard x > r.minX - 40 && x < r.maxX + 40 else { continue }
            drawOtherCar(g, f.light, kind: v.kind, x: x, ground: 26.9, t: f.t)
        }
    }

    /// A car on the far lane, facing left, a little smaller (further away): a service taxi (an old Mercedes with its
    /// red plate), a white van, a delivery scooter, a little blue car. Headlights on at night.
    private static func drawOtherCar(_ g: CGContext, _ L: MountainLight, kind: Int, x: CGFloat, ground gy: CGFloat, t: Double) {
        g.saveGState()
        g.translateBy(x: x, y: gy); g.scaleBy(x: -0.78, y: 0.78)            // facing left
        let dark = L.tint(RGB(0.10, 0.10, 0.12))
        func wheels(_ xs: [CGFloat], _ r: CGFloat) {
            for wx in xs {
                fillOval(g, dark, oval(P(wx, -r), r, r))
                fillOval(g, L.tint(RGB(0.70, 0.72, 0.76)), oval(P(wx, -r), r * 0.5, r * 0.5))
            }
        }
        switch kind {
        case 2:   // the delivery scooter
            fill(g, L.tint(RGB(0.90, 0.25, 0.22)), rounded(CGRect(x: -6.5, y: -8.8, width: 5, height: 4.2), 0.8))
            fill(g, L.tint(RGB(0.35, 0.65, 0.85)), poly([P(-3.5, -3.8), P(4.4, -3.8), P(4.0, -6.0), P(1.8, -6.6), P(-3.0, -5.6)]))
            line(g, L.tint(RGB(0.25, 0.25, 0.3)), [P(3.6, -6.0), P(5.2, -11.0)], 0.6)
            wheels([-3.6, 4.4], 1.9)
            let rider = FolkLook(skin: RGB(0.86, 0.66, 0.50), shirt: RGB(0.95, 0.55, 0.15), pants: RGB(0.25, 0.25, 0.32), hair: RGB(0.1, 0.1, 0.1), hat: 3, hatColor: RGB(0.95, 0.95, 0.95))
            drawFolk(g, L, rider, feet: P(0.6, -2.6), height: 13, facing: 1, t: t, sitting: true, frontHand: P(4.2, -9.0))
        default:
            let paint: RGB = [RGB(0.62, 0.12, 0.16), RGB(0.95, 0.95, 0.94), RGB(0.9, 0.9, 0.9), RGB(0.28, 0.45, 0.80)][kind % 4]
            let van = kind == 1
            let len: CGFloat = van ? 46 : (kind == 3 ? 34 : 44)
            let roof: CGFloat = van ? -19 : -14
            let body = CGMutablePath()
            body.move(to: P(-len / 2, -2.6)); body.addLine(to: P(-len / 2, -7.6))
            if van {
                body.addLine(to: P(-len / 2 + 1, roof)); body.addLine(to: P(len / 2 - 9, roof)); body.addLine(to: P(len / 2 - 2, -10)); body.addLine(to: P(len / 2, -8))
            } else {
                body.addLine(to: P(-len / 2 + 7, -8.6)); body.addLine(to: P(-len / 2 + 11, roof)); body.addLine(to: P(len / 2 - 13, roof))
                body.addLine(to: P(len / 2 - 8, -8.8)); body.addLine(to: P(len / 2, -8.0))
            }
            body.addLine(to: P(len / 2, -2.6)); body.closeSubpath()
            inked(g, body, L.tint(paint), line: 0.5)
            let glass = L.tint(RGB(0.35, 0.45, 0.58))
            if van { fill(g, glass, poly([P(len / 2 - 9.6, roof + 1.2), P(len / 2 - 2.8, -10.4), P(len / 2 - 3.2, -9.6), P(len / 2 - 9.6, -9.6)])) }
            else {
                fill(g, glass, poly([P(-len / 2 + 11.6, roof + 1), P(-len / 2 + 19, roof + 1), P(-len / 2 + 19, -9.2), P(-len / 2 + 8.4, -9.2)]))
                fill(g, glass, poly([P(-len / 2 + 20.4, roof + 1), P(len / 2 - 13.4, roof + 1), P(len / 2 - 9.0, -9.2), P(-len / 2 + 20.4, -9.2)]))
            }
            if kind == 0 { fillRect(g, L.tint(RGB(0.85, 0.12, 0.15)), CGRect(x: len / 2 - 2, y: -5.6, width: 2.2, height: 1.4)) }   // the red plate
            fillRect(g, L.tint(RGB(0.80, 0.82, 0.86)), CGRect(x: len / 2 - 1, y: -4.2, width: 1.6, height: 1.2))
            wheels([-len / 2 + 8, len / 2 - 8], 3.0)
            if L.lamps > 0.05 {
                g.drawRadialGradient(gradient(RGB(1, 0.95, 0.75, 0.7 * L.lamps), RGB(1, 0.95, 0.75, 0)), startCenter: P(len / 2, -6.6), startRadius: 0,
                                     endCenter: P(len / 2, -6.6), endRadius: 7, options: [])
            }
            fillOval(g, RGB(1, 0.96, 0.8).mix(L.tint(RGB(0.9, 0.9, 0.85)), 1 - L.lamps), oval(P(len / 2 - 0.4, -6.6), 0.7, 0.9))
        }
        g.restoreGState()
    }

    // MARK: The car

    /// The road's little bumps (the body and the riders, never the wheels).
    static func bump(_ s: CGFloat) -> CGFloat { 0.22 * CGFloat(sin(Double(s) * 0.11)) + 0.10 * CGFloat(sin(Double(s) * 0.31 + 1)) }

    /// The window openings, car-relative to (cx, 0): the front door's, the rear door's, the estate's rear quarter.
    static func windows(_ cx: CGFloat) -> [CGPath] {
        let top = winTop, bot = belt
        let front = poly([P(cx + 0.6, top), P(cx + 16.4, top), P(cx + 25.8, bot), P(cx + 0.6, bot)])
        let rear = CGPath(rect: CGRect(x: cx - 22.2, y: top, width: 20.6, height: bot - top), transform: nil)
        let quarter = CGMutablePath()
        quarter.move(to: P(cx - 24.4, top)); quarter.addLine(to: P(cx - 45.4, top))
        quarter.addQuadCurve(to: P(cx - 47.6, top + 2.4), control: P(cx - 47.4, top))
        quarter.addLine(to: P(cx - 48.4, bot)); quarter.addLine(to: P(cx - 24.4, bot)); quarter.closeSubpath()
        return [front, rear, quarter]
    }

    static func bodyOutline(_ cx: CGFloat) -> CGPath {
        let b = CGMutablePath()
        b.move(to: P(cx - 50.2, 25.8))
        b.addLine(to: P(cx - 51.0, 18.4))
        b.addLine(to: P(cx - 50.4, 9.0))
        b.addQuadCurve(to: P(cx - 47.8, roofY), control: P(cx - 50.2, roofY))
        b.addLine(to: P(cx + 16.6, roofY))
        b.addQuadCurve(to: P(cx + 18.6, 7.3), control: P(cx + 18.0, roofY))
        b.addLine(to: P(cx + 28.6, 16.9))
        b.addQuadCurve(to: P(cx + 30.6, 17.2), control: P(cx + 29.2, 17.2))
        b.addLine(to: P(cx + 48.2, 17.6))
        b.addQuadCurve(to: P(cx + 51.4, 18.8), control: P(cx + 51.0, 17.7))
        b.addLine(to: P(cx + 51.8, 24.4))
        b.addQuadCurve(to: P(cx + 50.4, 26.0), control: P(cx + 51.8, 26.0))
        b.addLine(to: P(cx - 49.0, 26.0))
        b.addQuadCurve(to: P(cx - 50.2, 25.8), control: P(cx - 50.0, 26.0))
        b.closeSubpath()
        return b
    }

    private static let paintTop = RGB(0.98, 0.94, 0.84), paintBottom = RGB(0.82, 0.74, 0.58)
    private static let chrome = RGB(0.88, 0.89, 0.92), chromeDark = RGB(0.55, 0.57, 0.62)
    private static let ahmadSkin = RGB(0.94, 0.75, 0.60), ahmadSleeve = RGB(0.48, 0.61, 0.36)
    private static let yassoCurl = (top: RGB(0.66, 0.42, 0.25), bottom: RGB(0.40, 0.23, 0.13), shine: RGB(0.90, 0.68, 0.46))
    private static let faceInk = RGB(0.20, 0.07, 0.14)

    /// Where a rider's soles are in the bar (the floor bounces with the road).
    static func riderFeet(_ m: FamilyMember, carX cx: CGFloat, s: CGFloat) -> CGPoint { P(cx + seats[m]!, floorY + bump(s)) }

    /// The front hand a rider's state asks for, in the bar.
    static func riderHand(_ m: FamilyMember, _ r: MountainRider, carX cx: CGFloat, s: CGFloat) -> CGPoint? {
        let b = bump(s)
        if r.armOut { return P(cx + seats[m]! + 5.4, belt + 0.4 + b) }
        return r.hand.map { P(cx + $0.x, $0.y + b) }
    }

    static func drawCar(_ g: CGContext, _ f: MountainFrame) {
        let L = f.light, cx = f.carX, b = bump(f.s)
        let wind = min(1, f.speed / 110)
        // exhaust (the engine's on)
        if f.engineOn {
            for i in 0..<4 {
                let u = CGFloat((f.t * 1.7 + Double(i) / 4).truncatingRemainder(dividingBy: 1))
                fillOval(g, RGB(0.80, 0.80, 0.84, 0.32 * (1 - u)).mix(RGB(0.45, 0.45, 0.55, 0.3 * (1 - u)), L.dark),
                         oval(P(cx - 52 - u * (6 + 14 * wind), 25.0 - u * 2.4), 0.7 + u * 1.8, 0.6 + u * 1.4))
            }
        }
        // the shadow under it
        fillOval(g, RGB(0, 0, 0, 0.28), CGRect(x: cx - 50, y: ground - 1.0, width: 101, height: 1.8))

        g.saveGState()
        g.translateBy(x: 0, y: b)
        // inside: dark seats, headrests
        let wins = windows(cx)
        let opening = CGMutablePath()
        for w in wins { opening.addPath(w) }
        vfill(g, opening, L.tint(RGB(0.34, 0.26, 0.28)), L.tint(RGB(0.18, 0.13, 0.16)), winTop, belt)
        for hx in [cx + 9.0, cx + 0.4 - 2.4] {
            fill(g, L.tint(RGB(0.46, 0.20, 0.20)), rounded(CGRect(x: hx - 1.6, y: 11.4, width: 3.2, height: 6.6), 1.4))
        }
        g.restoreGState()

        // the family (their own bounce comes with their feet)
        for m in seatOrder {
            guard let r = f.riders[m] else { continue }
            let feet = riderFeet(m, carX: cx, s: f.s)
            let hand = riderHand(m, r, carX: cx, s: f.s)
            FamilyArt.draw(m, pose: r.pose, feet: feet, t: r.clock, facing: r.facing, scale: familyScale, seated: true,
                           prop: r.held == .phone ? .phone : FamilyProp.none, frontHand: hand)
            if r.held == .sandwich {
                let at = hand ?? FamilyArt.handPoint(m, pose: r.pose, hand: .front, feet: feet, t: r.clock, facing: r.facing, scale: familyScale, seated: true)
                drawSandwich(g, at: P(at.x + 0.4 * r.facing, at.y - 0.6), angle: -0.5 * r.facing)
            }
        }

        g.saveGState()
        g.translateBy(x: 0, y: b)
        // at night the inside is darker (but we can still see them)
        if L.dark > 0.05 { fill(g, RGB(0.05, 0.04, 0.16, 0.22 * L.dark), opening) }
        // the body, the windows cut out of it
        let outline = bodyOutline(cx)
        let body = CGMutablePath()
        body.addPath(outline)
        for w in wins { body.addPath(w) }
        g.addPath(outline); g.setStrokeColor(ink.cg); g.setLineWidth(1.0); g.setLineJoin(.round); g.strokePath()
        vfill(g, body, L.lit(paintTop, keep: 0.42), L.lit(paintBottom, keep: 0.42), roofY, 26, evenOdd: true)
        // the lower body a shade deeper, under the chrome strip
        g.saveGState()
        g.addPath(body); g.clip(using: .evenOdd)
        fillRect(g, L.tint(RGB(0.62, 0.52, 0.38, 0.22)), CGRect(x: cx - 52, y: 21.4, width: 104, height: 5))
        fillRect(g, L.tint(RGB(1, 1, 1, 0.35)), CGRect(x: cx - 50, y: belt + 0.4, width: 98, height: 0.6))          // the shoulder's shine
        // the wheel arches
        for wx in wheelX {
            g.saveGState()
            g.clip(to: CGRect(x: cx + wx - 7, y: 0, width: 14, height: 26))
            fillOval(g, L.tint(RGB(0.10, 0.08, 0.10)), oval(P(cx + wx, ground - wheelR - b), 5.3, 5.3))
            g.restoreGState()
        }
        g.restoreGState()
        for w in wins { g.addPath(w) }
        g.setStrokeColor(ink.alpha(0.85).cg); g.setLineWidth(0.5); g.strokePath()
        for wx in wheelX {
            let arch = CGMutablePath()
            arch.addArc(center: P(cx + wx, ground - wheelR - b), radius: 5.4, startAngle: .pi * 1.08, endAngle: .pi * 1.92, clockwise: false)
            stroke(g, ink.alpha(0.7), arch, 0.5)
        }
        // the pillars' rubber, the door seams, handles, the mirror, the fuel flap
        for (x0, x1) in [(-1.6, 0.6), (-24.4, -22.2)] as [(CGFloat, CGFloat)] {
            fillRect(g, L.tint(RGB(0.16, 0.15, 0.18)), CGRect(x: cx + x0, y: winTop, width: x1 - x0, height: belt - winTop))
        }
        let seams = CGMutablePath()
        seams.move(to: P(cx + 25.0, belt)); seams.addLine(to: P(cx + 25.0, 20.4))
        seams.move(to: P(cx - 0.5, belt)); seams.addLine(to: P(cx - 0.5, 25.6))
        seams.move(to: P(cx - 23.3, belt)); seams.addQuadCurve(to: P(cx - 26.8, 21.4), control: P(cx - 23.3, 20.2))
        stroke(g, ink.alpha(0.35), seams, 0.4)
        for hx in [cx + 2.0, cx - 21.0] { fill(g, L.tint(chrome), rounded(CGRect(x: hx, y: 18.7, width: 2.4, height: 0.7), 0.35)) }
        fill(g, L.tint(chrome), poly([P(cx + 23.2, 15.2), P(cx + 26.0, 14.4), P(cx + 26.4, 16.2), P(cx + 23.6, 16.6)]))
        g.addPath(CGPath(ellipseIn: oval(P(cx - 42, 19.4), 0.95, 0.95), transform: nil)); g.setStrokeColor(ink.alpha(0.35).cg); g.setLineWidth(0.35); g.strokePath()
        // the chrome strip along the side, the rubber rub strip
        for (a, z) in [(-49.0, -38.6), (-27.4, 25.6), (36.4, 50.6)] as [(CGFloat, CGFloat)] {
            fillRect(g, L.tint(chrome), CGRect(x: cx + a, y: 20.8, width: z - a, height: 0.5))
        }
        fillRect(g, L.tint(RGB(0.20, 0.19, 0.22)), CGRect(x: cx - 27.0, y: 22.6, width: 52.4, height: 0.8))
        // bumpers
        for (x0, w) in [(-52.8, 5.2), (48.2, 5.6)] as [(CGFloat, CGFloat)] {
            let bmp = rounded(CGRect(x: cx + x0, y: 21.3, width: w, height: 2.6), 1.0)
            g.addPath(bmp); g.setStrokeColor(ink.cg); g.setLineWidth(0.8); g.strokePath()
            vfill(g, bmp, L.tint(RGB(0.96, 0.97, 0.99)), L.tint(chromeDark), 21.3, 23.9)
            fillRect(g, L.tint(RGB(0.15, 0.15, 0.18)), CGRect(x: cx + x0 + 0.4, y: 22.3, width: w - 0.8, height: 0.5))
        }
        // the tail light, the headlight and its amber corner, the grille's edge, the star
        fill(g, RGB(0.88, 0.12, 0.14).mix(RGB(1, 0.2, 0.2), L.lamps), rounded(CGRect(x: cx - 51.4, y: 17.4, width: 1.6, height: 3.6), 0.5))
        fillRect(g, L.tint(RGB(1.0, 0.62, 0.12)), CGRect(x: cx - 51.3, y: 17.6, width: 1.4, height: 0.9))
        fill(g, L.tint(RGB(1.0, 0.64, 0.14)), rounded(CGRect(x: cx + 49.4, y: 18.9, width: 1.8, height: 1.6), 0.5))
        fill(g, RGB(0.85, 0.90, 0.95).mix(RGB(1, 0.97, 0.85), L.lamps).mix(L.tint(RGB(0.85, 0.90, 0.95)), L.lamps > 0.05 ? 0 : 1),
             rounded(CGRect(x: cx + 50.8, y: 18.6, width: 1.3, height: 2.6), 0.5))
        fillRect(g, L.tint(chrome), CGRect(x: cx + 51.6, y: 18.9, width: 0.6, height: 2.4))
        line(g, L.tint(chrome), [P(cx + 49.0, 17.6), P(cx + 49.0, 16.4)], 0.35)
        let star = P(cx + 49.0, 15.5)
        g.addPath(CGPath(ellipseIn: oval(star, 0.95, 0.95), transform: nil)); g.setStrokeColor(L.tint(chrome).cg); g.setLineWidth(0.3); g.strokePath()
        for a in [-CGFloat.pi / 2, CGFloat.pi / 6, CGFloat.pi * 5 / 6] {
            line(g, L.tint(chrome), [star, P(star.x + 0.85 * cos(a), star.y + 0.85 * sin(a))], 0.25)
        }
        // the aerial and its little flag, streaming back
        let tip = P(cx + 40.0, 8.0)
        line(g, L.tint(RGB(0.25, 0.25, 0.3)), [P(cx + 41.6, 17.4), tip], 0.3)
        drawCarFlag(g, L, at: tip, t: f.t, wind: max(0.25, wind))
        // the roof rack and the luggage
        drawRack(g, f, cx)
        // the front windows are up: a little glass and a shine
        let glass = CGMutablePath(); glass.addPath(wins[0])
        fill(g, RGB(0.80, 0.90, 1.0, 0.10), glass)
        g.saveGState(); g.addPath(glass); g.clip()
        fill(g, RGB(1, 1, 1, 0.20 * (1 - 0.6 * L.dark)), poly([P(cx + 12, winTop), P(cx + 15.5, winTop), P(cx + 8.5, belt), P(cx + 5, belt)]))
        g.restoreGState()
        // Ahmad's forearm out on the sill, his hand riding the wind
        if let r = f.riders[.ahmad], r.armOut {
            let sx = cx + seats[.ahmad]!
            let sleeve = L.tint(ahmadSleeve), skin = L.tint(ahmadSkin)
            limb(g, [P(sx + 1.2, belt + 0.7), P(sx + 4.2, belt + 0.7)], 2.2, sleeve)
            limb(g, [P(sx + 3.8, belt + 0.7), P(sx + 8.4, belt + 0.5)], 1.7, skin)
            let wave = CGFloat(sin(f.t * 5.3)) * 0.7 * max(0.3, wind)
            let hand = P(sx + 9.6, belt - 0.3 + wave)
            g.saveGState(); g.translateBy(x: hand.x, y: hand.y); g.rotate(by: -0.25 + 0.2 * wave)
            inked(g, CGPath(ellipseIn: oval(.zero, 1.5, 0.95), transform: nil), skin, line: 0.4)
            g.restoreGState()
        }
        g.restoreGState()
        // Yasso's curls blowing out of her window
        if let r = f.riders[.yasso], wind > 0.05 {
            let hc = FamilyArt.headCenter(.yasso, pose: r.pose, feet: riderFeet(.yasso, carX: cx, s: f.s), t: r.clock, facing: r.facing,
                                          scale: familyScale, seated: true)
            drawStreamingCurls(g, L, from: hc, t: f.t, wind: wind)
        }
        // the wheels
        for wx in wheelX { drawWheel(g, L, P(cx + wx, ground - wheelR), angle: f.s / wheelR) }
        // headlights on the road at night
        if L.lamps > 0.05 {
            let o = P(cx + 52, 19.9)
            g.saveGState()
            let beam = poly([o, P(o.x + 80, 24.2), P(o.x + 80, 30.5), P(o.x, 21.0)])
            g.addPath(beam); g.clip()
            g.drawLinearGradient(gradient(RGB(1, 0.95, 0.75, 0.38 * L.lamps), RGB(1, 0.95, 0.75, 0)), start: o, end: P(o.x + 80, o.y), options: [])
            g.restoreGState()
            g.drawRadialGradient(gradient(RGB(1, 0.15, 0.15, 0.55 * L.lamps), RGB(1, 0.15, 0.15, 0)), startCenter: P(cx - 50.6, 19.2 + b), startRadius: 0,
                                 endCenter: P(cx - 50.6, 19.2 + b), endRadius: 4.5, options: [])
        }
        // a honk: bip bip!
        if let h = f.honk, h >= 0, h < 0.9 {
            let a = CGFloat(1 - h / 0.9)
            for i in 0..<3 {
                let u = CGFloat((h * 2.2 + Double(i) * 0.33).truncatingRemainder(dividingBy: 1))
                let arc = CGMutablePath()
                arc.addArc(center: P(cx + 52, 19.5 + b), radius: 2 + u * 6, startAngle: -0.7, endAngle: 0.7, clockwise: false)
                stroke(g, RGB(1, 0.92, 0.45, 0.85 * a * (1 - u)), arc, 0.55)
            }
            let s = text("bip bip!", size: 6.4, weight: .heavy, color: RGB(1, 0.92, 0.45, a))
            draw(s, at: P(cx + 54, 8.4 - 1.5 * CGFloat(h)))
        }
    }

    private static func drawCarFlag(_ g: CGContext, _ L: MountainLight, at tip: CGPoint, t: Double, wind: CGFloat) {
        let w: CGFloat = 4.8, h: CGFloat = 3.1
        func pt(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
            let wave = 0.45 * wind * u * CGFloat(sin(t * 9 - Double(u) * 4))
            return P(tip.x - u * w, tip.y + v * h + wave)
        }
        func band(_ v0: CGFloat, _ v1: CGFloat) -> CGPath {
            var top: [CGPoint] = [], bot: [CGPoint] = []
            for i in 0...6 { let u = CGFloat(i) / 6; top.append(pt(u, v0)); bot.append(pt(u, v1)) }
            return poly(top + bot.reversed())
        }
        fill(g, L.tint(RGB(0.93, 0.11, 0.14)), band(0, 0.25))
        fill(g, L.tint(RGB(1, 1, 1)), band(0.25, 0.75))
        fill(g, L.tint(RGB(0.93, 0.11, 0.14)), band(0.75, 1))
        let c = pt(0.5, 0.5)
        fill(g, L.tint(RGB(0.0, 0.62, 0.32)), poly([P(c.x, c.y - 0.75), P(c.x + 0.8, c.y + 0.6), P(c.x - 0.8, c.y + 0.6)]))
    }

    private static func drawRack(_ g: CGContext, _ f: MountainFrame, _ cx: CGFloat) {
        let L = f.light
        // feet and rails
        for fx in [-42.0, -24.0, -6.0, 10.0] as [CGFloat] { fillRect(g, L.tint(RGB(0.18, 0.17, 0.2)), CGRect(x: cx + fx - 0.6, y: 5.5, width: 1.2, height: 1.2)) }
        // the suitcase, the duffel, the cooler
        let suit = rounded(CGRect(x: cx - 41, y: 1.5, width: 15.0, height: 4.1), 0.9)
        inked(g, suit, L.tint(RGB(0.62, 0.38, 0.22)), line: 0.4)
        fillRect(g, L.tint(RGB(0.45, 0.26, 0.14)), CGRect(x: cx - 37, y: 1.5, width: 0.8, height: 4.1))
        fillRect(g, L.tint(RGB(0.45, 0.26, 0.14)), CGRect(x: cx - 31, y: 1.5, width: 0.8, height: 4.1))
        fillOval(g, L.tint(RGB(1.0, 0.82, 0.35)), oval(P(cx - 40.0, 2.4), 0.4, 0.4))
        fillOval(g, L.tint(RGB(1.0, 0.82, 0.35)), oval(P(cx - 27.0, 2.4), 0.4, 0.4))
        let duffel = rounded(CGRect(x: cx - 24.8, y: 2.3, width: 14.6, height: 3.4), 1.7)
        inked(g, duffel, L.tint(RGB(0.24, 0.34, 0.60)), line: 0.4)
        fillRect(g, L.tint(RGB(0.85, 0.88, 0.96)), CGRect(x: cx - 23.6, y: 3.6, width: 12.2, height: 0.45))
        let cooler = rounded(CGRect(x: cx - 8.8, y: 1.2, width: 12.4, height: 4.5), 0.8)
        inked(g, cooler, L.tint(RGB(0.86, 0.20, 0.20)), line: 0.4)
        fill(g, L.tint(RGB(0.97, 0.97, 0.97)), rounded(CGRect(x: cx - 8.8, y: 1.2, width: 12.4, height: 1.6), 0.8))
        fillRect(g, L.tint(RGB(0.97, 0.97, 0.97)), CGRect(x: cx - 4.4, y: 3.4, width: 3.6, height: 0.6))
        // winter: the skis on top
        if f.season.snowy {
            for (dy, c) in [(0.0, RGB(0.20, 0.55, 0.95)), (0.55, RGB(0.95, 0.30, 0.30))] as [(CGFloat, RGB)] {
                let ski = CGMutablePath()
                ski.move(to: P(cx - 44, 1.1 + dy)); ski.addLine(to: P(cx + 12.6, 1.1 + dy)); ski.addQuadCurve(to: P(cx + 14.6, 0.3 + dy), control: P(cx + 14.2, 1.1 + dy))
                stroke(g, L.tint(c), ski, 0.45)
            }
        }
        // the rails, and the yellow rope over it all
        fillRect(g, L.tint(chromeDark), CGRect(x: cx - 44, y: 5.3, width: 56.6, height: 0.6))
        fillRect(g, L.tint(chrome), CGRect(x: cx - 44, y: 5.3, width: 56.6, height: 0.25))
        line(g, L.tint(RGB(1.0, 0.82, 0.20)), [P(cx - 43.5, 5.6), P(cx - 34, 1.4), P(cx - 18, 2.2), P(cx - 3, 1.0), P(cx + 12, 5.6)], 0.35)
        line(g, L.tint(RGB(1.0, 0.82, 0.20)), [P(cx - 42, 5.6), P(cx - 26, 1.6), P(cx - 9.5, 5.6)], 0.3)
    }

    private static func drawWheel(_ g: CGContext, _ L: MountainLight, _ c: CGPoint, angle: CGFloat) {
        let tyre = CGPath(ellipseIn: oval(c, wheelR, wheelR), transform: nil)
        g.addPath(tyre); g.setStrokeColor(ink.cg); g.setLineWidth(0.9); g.strokePath()
        fill(g, L.tint(RGB(0.13, 0.12, 0.15)), tyre)
        g.addPath(CGPath(ellipseIn: oval(c, 3.3, 3.3), transform: nil)); g.setStrokeColor(L.tint(RGB(0.24, 0.23, 0.27)).cg); g.setLineWidth(0.4); g.strokePath()
        let hub = CGPath(ellipseIn: oval(c, 2.5, 2.5), transform: nil)
        g.saveGState(); g.addPath(hub); g.clip()
        g.drawLinearGradient(gradient(L.tint(RGB(0.97, 0.98, 1.0)), L.tint(chromeDark)), start: P(c.x - 2, c.y - 2.5), end: P(c.x + 2, c.y + 2.5), options: [])
        g.restoreGState()
        let bolts = CGMutablePath()
        for i in 0..<5 {
            let a = angle + CGFloat(i) * 2 * .pi / 5
            bolts.addEllipse(in: oval(P(c.x + 1.55 * cos(a), c.y + 1.55 * sin(a)), 0.33, 0.33))
        }
        fill(g, L.tint(RGB(0.40, 0.42, 0.48)), bolts)
        fillOval(g, L.tint(RGB(0.70, 0.72, 0.78)), oval(c, 0.8, 0.8))
    }

    /// Yasso's curls, out of the window and streaming back in the wind: two locks, tapering, curly along their edges.
    private static func drawStreamingCurls(_ g: CGContext, _ L: MountainLight, from hc: CGPoint, t: Double, wind: CGFloat) {
        // out over the sill, back along the car's side and off the back into the air
        let n = 9
        for lock in 0..<2 {
            var spine: [CGPoint] = [], radius: [CGFloat] = []
            for i in 0..<n {
                let k = CGFloat(i) / CGFloat(n - 1)
                let wave = CGFloat(sin(t * 8.0 - Double(i) * 0.85 + Double(lock) * 2.1)) * (0.2 + 1.3 * k) * wind
                let x = hc.x - 2.6 - k * (25 + 4 * CGFloat(lock)) * (0.45 + 0.55 * wind)
                let sag = lock == 0 ? 2.6 * k - 3.2 * k * k : 4.4 * k - 3.0 * k * k          // the upper lock lifts at its end
                spine.append(P(x, hc.y + (lock == 0 ? 1.8 : 3.4) + sag + wave))
                radius.append((lock == 0 ? 1.55 : 1.35) * (1 - 0.68 * k))
            }
            var upper: [CGPoint] = [], lower: [CGPoint] = []
            for (p, r) in zip(spine, radius) { upper.append(P(p.x, p.y - r)); lower.append(P(p.x, p.y + r)) }
            let ribbon = CGMutablePath()
            ribbon.move(to: upper[0])
            for i in 1..<upper.count { ribbon.addQuadCurve(to: P((upper[i - 1].x + upper[i].x) / 2, (upper[i - 1].y + upper[i].y) / 2), control: upper[i - 1]) }
            ribbon.addQuadCurve(to: P(spine.last!.x - radius.last! * 1.2, spine.last!.y), control: upper.last!)
            ribbon.addQuadCurve(to: lower[lower.count - 1], control: P(spine.last!.x - radius.last!, lower.last!.y))
            for i in stride(from: lower.count - 2, through: 0, by: -1) {
                ribbon.addQuadCurve(to: P((lower[i + 1].x + lower[i].x) / 2, (lower[i + 1].y + lower[i].y) / 2), control: lower[i + 1])
            }
            ribbon.addLine(to: lower[0])
            ribbon.closeSubpath()
            // curls along the edges
            let curls = CGMutablePath()
            for i in 1..<spine.count {
                let r = radius[i] * 0.62
                let side: CGFloat = i % 2 == 0 ? -1 : 1
                curls.addEllipse(in: oval(P(spine[i].x, spine[i].y + side * radius[i] * 0.72), r, r))
            }
            let all = CGMutablePath(); all.addPath(ribbon); all.addPath(curls)
            g.addPath(all); g.setStrokeColor(ink.cg); g.setLineWidth(0.9); g.setLineJoin(.round); g.strokePath()
            fill(g, L.tint(yassoCurl.bottom), ribbon)
            fill(g, L.tint(yassoCurl.bottom), curls)
            // the light on the top of each lock
            let hi = CGMutablePath()
            hi.move(to: P(spine[0].x, spine[0].y - radius[0] * 0.55))
            for i in 1..<spine.count - 1 { hi.addLine(to: P(spine[i].x, spine[i].y - radius[i] * 0.5)) }
            stroke(g, L.tint(yassoCurl.top), hi, 1.1)
            let shine = CGMutablePath()
            for i in stride(from: 1, to: spine.count - 1, by: 2) { shine.addEllipse(in: oval(P(spine[i].x + 0.4, spine[i].y - radius[i] * 0.55), 0.45, 0.25)) }
            fill(g, L.tint(yassoCurl.shine), shine)
        }
    }

    /// A pita wrap in its paper (labneh and za'atar, or Mama's chicken), `angle` tilted.
    static func drawSandwich(_ g: CGContext, at p: CGPoint, angle: CGFloat) {
        g.saveGState()
        g.translateBy(x: p.x, y: p.y); g.rotate(by: angle)
        let wrap = rounded(CGRect(x: -1.9, y: -0.85, width: 3.8, height: 1.7), 0.8)
        g.addPath(wrap); g.setStrokeColor(ink.cg); g.setLineWidth(0.7); g.strokePath()
        fill(g, RGB(0.97, 0.86, 0.62), wrap)
        fill(g, RGB(0.98, 0.98, 0.97), CGPath(rect: CGRect(x: -1.9, y: -0.85, width: 1.9, height: 1.7), transform: nil))
        fillOval(g, RGB(0.35, 0.70, 0.30), oval(P(1.7, -0.3), 0.45, 0.35))
        fillOval(g, RGB(0.90, 0.25, 0.20), oval(P(1.8, 0.3), 0.32, 0.28))
        g.restoreGState()
    }

    /// The photo just taken: a white polaroid frame round the family, tipped a little, fading after a moment.
    private static func drawPolaroid(_ g: CGContext, _ r: NSRect, age: Double) {
        guard age >= 0 else { return }
        let a = CGFloat(min(1, age / 0.12)) * CGFloat(max(0, min(1, (1.9 - age) / 0.4)))
        guard a > 0.01 else { return }
        let k = 1 + 0.05 * max(0, 1 - CGFloat(age) / 0.25)
        g.saveGState()
        g.setAlpha(a)
        g.translateBy(x: r.midX, y: r.midY); g.rotate(by: -0.03); g.scaleBy(x: k, y: k); g.translateBy(x: -r.midX, y: -r.midY)
        let frame = CGMutablePath()
        frame.addRect(r)
        frame.addRect(CGRect(x: r.minX + 1.3, y: r.minY + 1.3, width: r.width - 2.6, height: r.height - 4.2))
        g.addPath(frame); g.setFillColor(RGB(1, 1, 1, 0.96).cg); g.fillPath(using: .evenOdd)
        let s = text("Jebneh! 📸", size: 2.6, weight: .semibold, color: RGB(0.3, 0.2, 0.4))
        draw(s, at: P(r.maxX - s.size().width - 2, r.maxY - 3.0))
        g.restoreGState()
    }

    // MARK: The weather

    /// Snow falling up in the mountains in winter.
    private static func drawWeather(_ g: CGContext, _ f: MountainFrame, _ r: NSRect) {
        guard f.season.snowy else { return }
        let k = (MountainWorld.altitude(at: f.s) - 0.55) / 0.45
        guard k > 0.02 else { return }
        let n = Int(r.width / 8 * min(1, k))
        let flakes = CGMutablePath()
        let span = r.width + 20
        for i in 0..<n {
            var x = (noise(i, 201) * span - CGFloat(f.t) * (7 + 6 * noise(i, 203)) - f.s * 0.35).truncatingRemainder(dividingBy: span)
            if x < 0 { x += span }
            x += r.minX - 10 + 1.2 * CGFloat(sin(f.t * 1.3 + Double(i)))
            var y = (noise(i, 205) * 34 + CGFloat(f.t) * (6 + 5 * noise(i, 207))).truncatingRemainder(dividingBy: 34)
            y -= 2
            let rad = 0.32 + 0.4 * noise(i, 209)
            flakes.addEllipse(in: oval(P(x, y), rad, rad))
        }
        fill(g, RGB(1, 1, 1, 0.85 * min(1, k * 1.5)), flakes)
    }


}

// MARK: - The Friday-evening moment, second by second

/// Sixteen seconds: the corniche (Baba honks at the ka'ak seller, who waves), the coast road (Mama turns round and the
/// sandwiches go back: Mama to Loulou, Loulou to Ahmad, Ahmad tosses one to Yasso; then everyone eats), the villages
/// (they all wave at the shepherd: "Ahla w sahla!"), the mountains (snow! they cheer; Ahmad flexes, Yasso flips her
/// curls), the cedars, and the car stops at the house. Everyone gets out, walks over and stands in front of it, each in
/// their own pose, "Wsolna!" (we're here). The sky is the real one from when it plays, running 3 minutes a second.
enum MountainTripScript {
    static let length = 16.0
    /// The car stops in front of the house.
    static let stopAt = 12.4
    /// When it stops, the house is this far ahead of the car's middle.
    static let houseAhead: CGFloat = 95
    static var arrival: CGFloat { MountainWorld.house - houseAhead }
    static let skyMinutesPerSecond = 3.0
    static let fadeIn = 0.45, fadeOut = 0.5

    // MARK: The speed (shaped by hand, then scaled so the car stops exactly at the house)

    private static let keys: [(t: Double, v: Double)] = [(0, 150), (1.0, 150), (2.0, 118), (2.9, 160), (7.4, 160), (8.1, 100),
                                                        (9.0, 100), (9.8, 160), (10.9, 150), (12.4, 0)]
    private static func shapedSpeed(_ t: Double) -> Double {
        if t <= keys[0].t { return keys[0].v }
        for i in 1..<keys.count where t <= keys[i].t {
            let a = keys[i - 1], b = keys[i]
            let u = (t - a.t) / (b.t - a.t)
            return a.v + (b.v - a.v) * u * u * (3 - 2 * u)
        }
        return 0
    }
    private static let dt = 0.005
    private static let integral: (table: [Double], scale: Double) = {
        var d: [Double] = [0], s = 0.0
        for i in 0..<Int((stopAt / dt).rounded()) {
            let t = Double(i) * dt
            s += (shapedSpeed(t) + shapedSpeed(t + dt)) / 2 * dt
            d.append(s)
        }
        let k = Double(arrival) / s
        return (d.map { $0 * k }, k)
    }()

    /// Road driven t seconds into the show (the car's middle is at u = this).
    static func distance(at t: Double) -> CGFloat {
        let tab = integral.table
        guard t > 0 else { return 0 }
        let x = t / dt
        let i = Int(x)
        if i >= tab.count - 1 { return CGFloat(tab[tab.count - 1]) }
        return CGFloat(tab[i] + (tab[i + 1] - tab[i]) * (x - Double(i)))
    }

    static func speed(at t: Double) -> CGFloat { t >= stopAt || t < 0 ? 0 : CGFloat(shapedSpeed(t) * integral.scale) }

    // MARK: The sandwiches

    struct HandOff {
        let at: Double
        let from: FamilyMember
        let to: FamilyMember
        /// Where the hands meet, car-relative (x from the car's middle, y in the bar).
        let point: CGPoint
        let toss: Bool
    }
    static let reachTime = 0.24, meetTime = 0.31, doneTime = 0.62
    /// A toss: the throw leaves the hand at `release`, lands in Yasso's at `land`.
    static let release = 0.2, land = 0.6, tossDone = 0.9
    static let toLoulou = CGPoint(x: 1.9, y: 14.4), toAhmad = CGPoint(x: -10.0, y: 14.6)
    static let tossFrom = CGPoint(x: -19.6, y: 14.0), tossTo = CGPoint(x: -27.4, y: 13.6)
    static let handOffs: [HandOff] = [
        HandOff(at: 3.85, from: .mama, to: .loulou, point: toLoulou, toss: false),
        HandOff(at: 4.47, from: .loulou, to: .ahmad, point: toAhmad, toss: false),
        HandOff(at: 5.09, from: .ahmad, to: .yasso, point: tossTo, toss: true),
        HandOff(at: 5.09, from: .mama, to: .loulou, point: toLoulou, toss: false),
        HandOff(at: 5.71, from: .loulou, to: .ahmad, point: toAhmad, toss: false),
        HandOff(at: 6.33, from: .mama, to: .loulou, point: toLoulou, toss: false),
    ]
    /// When each one is left with a sandwich to eat (until `doneEating`).
    static let keeps: [FamilyMember: Double] = [.yasso: 5.09 + land, .ahmad: 5.71 + meetTime, .loulou: 6.33 + meetTime]
    static let doneEating = 7.9

    private static func mix(_ a: CGPoint, _ b: CGPoint, _ k: CGFloat) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k) }
    private static func sm(_ x: Double) -> CGFloat { MountainArt.smooth(CGFloat(x)) }

    /// A hand resting low in front (below the window: out of sight), car-relative.
    static func restHand(_ m: FamilyMember, facing: CGFloat) -> CGPoint { CGPoint(x: MountainArt.seats[m]! + 2.4 * facing, y: 18.2) }

    /// How many sandwiches m has (outside a hand-off of their own) at t.
    static func holds(_ m: FamilyMember, at t: Double) -> Bool {
        var n = 0
        for h in handOffs {
            if h.to == m && t >= h.at + (h.toss ? land : meetTime) { n += 1 }
            if h.from == m && t >= h.at + (h.toss ? release : meetTime) { n -= 1 }
        }
        return n > 0 && t < doneEating
    }

    /// Where a hand-off has m's front hand at t, whether m is turned round for it, whether a sandwich is in that hand.
    static func handOff(_ m: FamilyMember, at t: Double) -> (hand: CGPoint, back: Bool, holding: Bool)? {
        for h in handOffs {
            let a = t - h.at
            let span = h.toss ? tossDone : doneTime
            guard a >= 0 && a < span, h.from == m || h.to == m else { continue }
            let giver = h.from == m
            let rest = restHand(m, facing: giver ? -1 : 1)
            if h.toss {
                if giver {
                    let p = a < release ? mix(rest, tossFrom, sm(a / release)) : mix(tossFrom, rest, sm((a - release) / 0.4))
                    return (p, true, a < release)
                }
                let p = a < land ? mix(rest, tossTo, sm(a / (land - 0.1))) : mix(tossTo, rest, sm((a - land) / (tossDone - land)))
                return (p, false, a >= land)
            }
            let p = a < reachTime ? mix(rest, h.point, sm(a / reachTime))
                : (a < meetTime ? h.point : mix(h.point, rest, sm((a - meetTime) / (doneTime - meetTime))))
            return (p, giver, giver ? a < meetTime : a >= meetTime)
        }
        return nil
    }

    /// The tossed sandwich in the air (car-relative), and its spin.
    static func flight(at t: Double) -> (at: CGPoint, spin: CGFloat)? {
        guard let h = handOffs.first(where: { $0.toss }) else { return nil }
        let a = t - h.at - release
        let span = land - release
        guard a >= 0 && a < span else { return nil }
        let u = CGFloat(a / span)
        let p = mix(tossFrom, tossTo, u)
        return (CGPoint(x: p.x, y: p.y - 4.2 * 4 * u * (1 - u)), CGFloat(a) * 14)
    }

    // MARK: Who does what in the car

    static func rider(_ m: FamilyMember, at t: Double) -> MountainRider {
        var r = MountainRider(pose: .sit, facing: 1, clock: t)
        func set(_ p: FamilyPose, from a: Double) { r.pose = p; r.clock = t - a }
        let seat = MountainArt.seats[m]!
        if m == .baba { r.pose = .drive; return r }
        if t >= 7.95 && t < 9.25 { set(.wave, from: 7.95 + Double(seat) * 0.002); return r }       // the shepherd
        if t >= 9.5 && t < 10.5 { set(.cheer, from: 9.5 + Double(seat) * 0.003); return r }       // snow! (or the peaks)
        if let h = handOff(m, at: t) {
            r.facing = h.back ? -1 : 1
            r.hand = h.hand
            r.held = h.holding ? .sandwich : .none
            return r
        }
        if holds(m, at: t) {
            if let keep = keeps[m], t >= keep { set(.eat, from: keep); r.held = .sandwich; return r }
            r.hand = restHand(m, facing: 1); r.held = .sandwich
            return r
        }
        switch m {
        case .mama:
            if t < 3.7 || t >= 10.6 { r.hand = CGPoint(x: seat + 3.4, y: 14.4); r.held = .phone }      // navigating
            else if t < 6.95 { r.facing = -1 }                                                         // turned round, handing them out
            else if t < doneEating { set(.eat, from: 6.95); r.held = .sandwich }                       // and her own
        case .loulou:
            if t >= 1.0 && t < 3.4 { set(.fixHair, from: 1.0) }
            else if t >= 10.6 && t < 11.9 { set(.peace, from: 10.6) }
        case .ahmad:
            if t < 4.2 || t >= 11.6 { r.armOut = true }
            else if t >= 10.6 { set(.flex, from: 10.6) }
        case .yasso:
            if t >= 1.6 && t < 4.0 { set(.hairFlip, from: 1.6) }
            else if t >= 10.6 { set(.hairFlip, from: 10.6) }
        case .baba: break
        }
        return r
    }

    // MARK: Out of the car

    /// The order they get out, and their place in front of the house (0 nearest the car).
    static let exits: [(m: FamilyMember, at: Double, spot: Int)] = [(.baba, 12.5, 4), (.mama, 12.62, 3), (.loulou, 12.74, 2),
                                                                   (.ahmad, 12.86, 1), (.yasso, 12.98, 0)]
    // centred on the house (houseAhead 95, 5 spots 13 pt apart: the middle spot sits 2 * 13 = 26 pt short of it).
    static let lineupStart: CGFloat = 65, lineupStep: CGFloat = 13, walkSpeed: CGFloat = 75
    static func spotX(_ spot: Int, carX: CGFloat) -> CGFloat { carX + lineupStart + lineupStep * CGFloat(spot) }

    /// Someone getting out: they hop down on the near side by their door and walk over to their place, then strike
    /// their own pose (Baba laughs, Mama waves, Loulou fixes her ponytail, Ahmad flexes, Yasso flips her curls).
    static func walker(_ m: FamilyMember, out at: Double, spot: Int, t: Double, carX: CGFloat) -> MountainWalker? {
        let a = t - at
        guard a >= 0 else { return nil }
        let door = carX + MountainArt.seats[m]!, goal = spotX(spot, carX: carX)
        let walkFrom = 0.18, dist = goal - door
        let arrive = walkFrom + Double(abs(dist) / walkSpeed)
        var w = MountainWalker(member: m, x: door, feet: MountainArt.standY, pose: .stand, walking: false, facing: 1, clock: a)
        w.hop = a < 0.3 ? 2.6 * CGFloat(sin(Double.pi * a / 0.3)) : 0
        if a < walkFrom { return w }
        if a < arrive {
            w.x = door + dist * CGFloat((a - walkFrom) / (arrive - walkFrom))
            w.pose = .walk; w.walking = true; w.facing = dist >= 0 ? 1 : -1
            return w
        }
        w.x = goal
        w.pose = .signature
        w.clock = a - arrive
        w.facing = spot >= 3 ? -1 : 1
        return w
    }

    // MARK: The rest of the show

    static let honks: [Double] = [1.5, 8.0]
    static let haptics: [(at: Double, firm: Bool)] = [(1.5, true), (3.85 + meetTime, false), (5.09 + land, false), (6.33 + meetTime, false),
                                                      (8.0, false), (9.5, false), (stopAt, true), (13.95, false)]
    /// The other way along the far lane: where each car starts (u) and what it is.
    static let traffic: [(u: CGFloat, kind: Int)] = [(520, 0), (900, 3), (1280, 1), (1620, 2), (2150, 0)]
    static let oncoming: CGFloat = 95

    static let opening = "⛰️ Tal3in 3al jabal!"
    static let arriving = "🏡 Wsolna!"

    /// The lane for a caption: right of x0 if there is room, else left of the car.
    static func lane(rightOf x0: CGFloat, width w: CGFloat, carX: CGFloat) -> NSRect {
        if w - 12 - x0 >= 150 { return NSRect(x: x0, y: 0, width: w - 12 - x0, height: 30) }
        return NSRect(x: 12, y: 0, width: max(60, carX - 64 - 12), height: 30)
    }

    /// The frame `t` seconds in, on a bar `w` wide, for a trip that set off at `start`.
    static func frame(at t: Double, width w: CGFloat, start: Date, season: MountainSeason) -> MountainFrame {
        let s = distance(at: t)
        let light = MountainLight.at(start.addingTimeInterval(max(0, t) * 60 * skyMinutesPerSecond))
        var f = MountainFrame(width: w, s: s, t: t, light: light, season: season)
        let cx = f.carX
        f.speed = speed(at: t)
        f.engineOn = t < stopAt + 0.9
        var riders: [FamilyMember: MountainRider] = [:]
        for m in FamilyMember.allCases where t < (exits.first { $0.m == m }?.at ?? .infinity) { riders[m] = rider(m, at: t) }
        f.riders = riders
        f.walkers = exits.compactMap { walker($0.m, out: $0.at, spot: $0.spot, t: t, carX: cx) }.sorted { $0.feet < $1.feet || ($0.feet == $1.feet && $0.x < $1.x) }
        if let fl = flight(at: t) {
            let b = MountainArt.bump(s)
            f.flying = (CGPoint(x: cx + fl.at.x, y: fl.at.y + b), fl.spin)
        }
        if let h = honks.last(where: { t >= $0 }), t - h < 0.9 { f.honk = t - h }
        if t >= 1.65 && t < 3.1 { f.greeted = (440, t - 1.65, MountainWorld.Landmark.kaak.hello) }
        if t >= 8.1 && t < 9.9 { f.greeted = (1360, t - 8.1, MountainWorld.Landmark.shepherd.hello) }
        if t >= 0.5 && t < 3.6 {
            f.caption = MountainCaption(text: opening, age: t - 0.5, fade: MountainArt.smooth(CGFloat((3.6 - t) / 0.4)),
                                        lane: lane(rightOf: cx + 64, width: w, carX: cx), rim: RGB(1.0, 0.82, 0.30))
        }
        if t >= 13.95 {
            f.caption = MountainCaption(text: arriving, age: t - 13.95, lane: lane(rightOf: spotX(4, carX: cx) + 12, width: w, carX: cx),
                                        rim: RGB(0.0, 0.65, 0.32))
        }
        f.traffic = traffic.map { MountainVehicle(u: $0.u - oncoming * CGFloat(max(0, t)), kind: $0.kind) }
        f.shade = max(1 - MountainArt.smooth(CGFloat(t / fadeIn)), MountainArt.smooth(CGFloat((t - (length - fadeOut)) / fadeOut)))
        return f
    }
}

// MARK: - The moment on the bar

/// The weekend in the mountains as a moment (Friday evenings): the whole bar, 16 s, then it ends by itself; a tap
/// ends it at once. Set `date` (when the trip is: its sky and season; nil = when it plays) and `season` (nil = the
/// date's) before play(). Built with `MountainTripScene()`.
final class MountainTripScene: NSButton, MomentScene {

    static let length = MountainTripScript.length
    var duration: Double { Self.length }

    var onTap: (() -> Void)?
    var onHaptic: ((Bool) -> Void)?
    var framesDrawn: Int { player.framesDrawn }
    var isPlaying: Bool { player.isPlaying }
    var isTicking: Bool { player.isPlaying }
    var now: () -> CFTimeInterval {
        get { player.now }
        set { player.now = newValue }
    }
    var log: (String) -> Void {
        get { player.log }
        set { player.log = newValue }
    }
    /// When the trip happens: its sky and its season (nil: when it plays).
    var date: Date?
    var season: MountainSeason?

    /// Seconds into the show at the last step.
    private(set) var t: Double = 0
    private var start = Date()
    private var nextHaptic = 0
    private let player = CelebrationPlayer()

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 988, height: 30) }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
    }

    required init?(coder: NSCoder) { fatalError("MountainTripScene is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    }

    /// The frame on show now.
    var shownFrame: MountainFrame {
        let when = isPlaying || t > 0 ? start : (date ?? Date())
        return MountainTripScript.frame(at: t, width: bounds.width > 10 ? bounds.width : 988, start: when, season: season ?? MountainSeason.of(when))
    }

    func play(_ done: @escaping () -> Void) {
        start = date ?? Date()
        t = 0
        nextHaptic = 0
        player.play("mountains: trip (\((season ?? MountainSeason.of(start)).rawValue))", length: Self.length,
                    width: { [weak self] in self?.bounds.width ?? 0 },
                    step: { [weak self] t in
                        guard let self else { return true }
                        self.t = min(t, Self.length)
                        let beats = MountainTripScript.haptics
                        while self.nextHaptic < beats.count && beats[self.nextHaptic].at <= t {
                            self.onHaptic?(beats[self.nextHaptic].firm)
                            self.nextHaptic += 1
                        }
                        self.needsDisplay = true
                        return t >= Self.length
                    }, done: done)
        needsDisplay = true
    }

    func stop() { player.stop() }
    /// One frame (the preview calls this on its own clock).
    func tick() { player.tick() }
    @objc private func tapped() { onTap?() }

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
        player.drew()
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.translateBy(x: bounds.minX, y: bounds.minY)
        MountainArt.draw(shownFrame, in: NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height))
        g.restoreGState()
    }
}

// MARK: - The game's logic

/// The drive that goes on and on (pure: it runs on whatever clock it is given). It cruises at 150 pt/s round the whole
/// loop, Beirut to the cedars and back down. A honk, a wave (a passer-by waves back), a photo stop (the car pulls over,
/// everyone gets out and poses, "Jebneh!", the flash, the polaroid, back in, off again), a drag (the road follows the
/// finger; let go and a flick coasts down to cruising again), and after two quiet minutes the car parks by the road
/// (engine off, nothing moves: no timer) until a touch drives it on.
final class MountainDrive {

    static let cruise: CGFloat = 150
    static let maxSpeed: CGFloat = 900
    /// Faster than this, the back row cheers.
    static let whee: CGFloat = 420
    static let quietUntilParking: Double = 120
    static let parkTime = 2.0
    static let honkLength = 0.9, waveLength = 1.4

    enum Phase: Equatable { case driving, photo, parking, parked }

    // the photo stop, seconds from the tap
    static let stopTime = 1.0, outAt = 1.05, outStep = 0.08, countFrom = 2.86, flashAt = 4.35, backAt = 6.05, startAt = 7.75
    /// A frame or two's grace after `startAt` before it actually starts moving, so a clock that lands a hair past
    /// `startAt` (float accumulation over many 1/60 s ticks) still sees it standing dead still, not a hair of a push.
    static let returnGrace = 1.0 / 20
    static let photoLength = 8.95
    /// Their pose for the photo.
    static let photoPoses: [FamilyMember: FamilyPose] = [.baba: .laugh, .mama: .wave, .loulou: .peace, .ahmad: .flex, .yasso: .peace]
    static let photoOrder: [FamilyMember] = [.baba, .mama, .loulou, .ahmad, .yasso]
    static let photoSpots: [FamilyMember: Int] = [.baba: 4, .mama: 3, .loulou: 2, .ahmad: 1, .yasso: 0]

    private(set) var phase: Phase = .driving
    private(set) var s: CGFloat = 0
    private(set) var speed: CGFloat = MountainDrive.cruise
    /// Its clock: the time of the last advance.
    private(set) var t: Double = 0
    private(set) var lastTouch: Double = 0
    private(set) var photoAt: Double = -100
    private var photoSpeed: CGFloat = 0
    private var parkAt: Double = 0
    private var parkSpeed: CGFloat = 0
    private(set) var honkAt: Double = -100
    private(set) var waveAt: Double = -100
    private(set) var greeting: (u: CGFloat, at: Double, text: String)?
    private(set) var dragging = false
    private var dragX: CGFloat = 0
    private var dragT: Double = 0
    private(set) var traffic: [MountainVehicle] = []
    private var nextCar: Double = 0
    /// For the traffic (the preview gives it a fixed sequence).
    var random: () -> CGFloat = { CGFloat.random(in: 0..<1) }
    private(set) var honks = 0, waves = 0, photos = 0

    /// Moves something: the timer must run.
    var isMoving: Bool { phase != .parked }

    /// Starts (or goes on after the bar was away): driving, with the quiet clock reset. A long gap is not driven through.
    func resume(at now: Double) {
        t = now
        lastTouch = now
        if phase == .parked || phase == .parking { phase = .driving; speed = Self.cruise }
    }

    /// Moves the drive on to `now`. Returns the haptics due (true firm): the photo's flash.
    @discardableResult
    func advance(to now: Double) -> [Bool] {
        let dt = min(max(0, now - t), 0.1)
        let before = t
        t = now
        var beats: [Bool] = []
        switch phase {
        case .driving:
            if dragging {
                if now - dragT > 0.08 { speed *= CGFloat(exp(-dt / 0.12)) }            // the finger holds still: so does the road
            } else {
                speed += (Self.cruise - speed) * CGFloat(1 - exp(-dt / 0.9))
            }
            if now - lastTouch > Self.quietUntilParking && !dragging {
                phase = .parking; parkAt = now; parkSpeed = speed
            }
        case .photo:
            let a = now - photoAt
            let rampFrom = Self.startAt + Self.returnGrace
            if a < Self.stopTime { speed = photoSpeed * (1 - MountainArt.smooth(CGFloat(a / Self.stopTime))) }
            else if a < rampFrom { speed = 0 }
            else { speed = Self.cruise * MountainArt.smooth(CGFloat((a - rampFrom) / (Self.photoLength - rampFrom))) }
            if before - photoAt < Self.flashAt && a >= Self.flashAt { beats.append(true) }
            if a >= Self.photoLength { phase = .driving; speed = Self.cruise }
        case .parking:
            let a = now - parkAt
            speed = parkSpeed * (1 - MountainArt.smooth(CGFloat(a / Self.parkTime)))
            if a >= Self.parkTime { phase = .parked; speed = 0 }
        case .parked:
            speed = 0
        }
        s += speed * CGFloat(dt)
        // the far lane: cars coming the other way, along the coast and through the villages
        for i in traffic.indices { traffic[i].u -= 95 * CGFloat(dt) }
        traffic.removeAll { $0.u < s - 1600 }
        if now >= nextCar {
            let z = MountainWorld.zone(s + 1100, MountainWorld.nearMap, MountainWorld.loop)
            if z != .alpine && z != .cedars && phase != .parked { traffic.append(MountainVehicle(u: s + 1100, kind: Int(random() * 4) % 4)) }
            nextCar = now + 2.5 + Double(random()) * 4
        }
        return beats
    }

    private func touched(_ at: Double) {
        lastTouch = at
        if phase == .parked || phase == .parking { phase = .driving }
    }

    func honk(at now: Double) {
        touched(now)
        honkAt = now
        honks += 1
    }

    /// Everyone waves at a passer-by (the landmark at road position u), who waves back saying `text`.
    func wave(at now: Double, u: CGFloat, text: String) {
        touched(now)
        waveAt = now
        greeting = (u, now + 0.25, text)
        waves += 1
    }

    /// Pulls over for a photo (only while driving). Returns whether it did.
    @discardableResult
    func photo(at now: Double) -> Bool {
        touched(now)
        guard phase == .driving, !dragging else { return false }
        phase = .photo
        photoAt = now
        photoSpeed = speed
        photos += 1
        return true
    }

    /// A touch while parked: drive on.
    func wake(at now: Double) { touched(now) }

    func dragBegan(x: CGFloat, at now: Double) {
        touched(now)
        guard phase == .driving else { return }
        dragging = true
        dragX = x
        dragT = now
    }

    /// The road follows the finger: dragging left drives on (as fast as the finger goes), right brakes (never back).
    func dragMoved(x: CGFloat, at now: Double) {
        guard dragging else { return }
        lastTouch = now
        let dx = x - dragX, dtt = max(0.004, now - dragT)
        let finger = -dx / CGFloat(dtt)
        speed = min(Self.maxSpeed, max(0, speed * 0.35 + finger * 0.65))
        dragX = x
        dragT = now
    }

    func dragEnded(at now: Double) {
        guard dragging else { return }
        dragging = false
        lastTouch = now
    }

    // MARK: The frame

    /// What the bar shows now. `clock` gives the riders their everyday business when nothing else is happening.
    func frame(width w: CGFloat, light: MountainLight, season: MountainSeason) -> MountainFrame {
        var f = MountainFrame(width: w, s: s, t: t, light: light, season: season)
        let cx = MountainArt.carX(width: w, back: true)
        f.carX = cx
        f.back = true
        f.speed = speed
        f.engineOn = phase != .parked
        f.traffic = traffic
        if t - honkAt < Self.honkLength { f.honk = t - honkAt }
        if let gr = greeting, t - gr.at < 2.2 { f.greeted = (gr.u, t - gr.at, gr.text) }
        var riders: [FamilyMember: MountainRider] = [:]
        for m in FamilyMember.allCases { riders[m] = everyday(m) }
        if phase == .photo { photoFrame(&f, riders: &riders, carX: cx) }
        f.riders = riders
        if phase == .parked || phase == .parking {
            let a = phase == .parked ? 1.0 : (t - parkAt) / Self.parkTime
            if a > 0.5 {
                f.caption = MountainCaption(text: "🚗 Tap to drive on", age: 1, fade: 1,
                                            lane: MountainTripScript.lane(rightOf: cx + 64, width: w, carX: cx), rim: RGB(1.0, 0.82, 0.30))
            }
        }
        return f
    }

    /// What each one does as they drive along: Mama navigates, Ahmad's arm is out, Loulou and Yasso fix their hair
    /// now and then, Ahmad flexes; all of them wave when she waves, and the back row cheers when she drives them fast.
    private func everyday(_ m: FamilyMember) -> MountainRider {
        var r = MountainRider(pose: .sit, facing: 1, clock: t)
        if m == .baba { r.pose = .drive; return r }
        if t - waveAt < Self.waveLength { r.pose = .wave; r.clock = t - waveAt + Double(MountainArt.seats[m]!) * 0.003; return r }
        if speed > Self.whee && m != .mama { r.pose = .cheer; return r }
        let cycle = t.truncatingRemainder(dividingBy: 24)
        switch m {
        case .mama:
            r.hand = CGPoint(x: MountainArt.seats[.mama]! + 3.4, y: 14.4); r.held = .phone
            if cycle > 15 && cycle < 17.4 { r.pose = .laugh; r.hand = nil; r.held = .none; r.clock = cycle - 15 }
        case .loulou:
            if cycle > 4 && cycle < 6.6 { r.pose = .fixHair; r.clock = cycle - 4 }
            else if cycle > 18 && cycle < 20 { r.pose = .peace; r.clock = cycle - 18 }
        case .ahmad:
            if cycle > 9 && cycle < 10.4 { r.pose = .flex; r.clock = cycle - 9 } else { r.armOut = true }
        case .yasso:
            if cycle > 12 && cycle < 14.4 { r.pose = .hairFlip; r.clock = cycle - 12 }
        case .baba: break
        }
        return r
    }

    /// The photo stop: out of the car, into their places, 3-2-1, the flash, the polaroid, back in.
    private func photoFrame(_ f: inout MountainFrame, riders: inout [FamilyMember: MountainRider], carX cx: CGFloat) {
        let a = t - photoAt
        let walk = MountainTripScript.walkSpeed
        var walkers: [MountainWalker] = []
        for (i, m) in Self.photoOrder.enumerated() {
            let out = Self.outAt + Self.outStep * Double(i)
            let door = cx + MountainArt.seats[m]!, spot = MountainTripScript.spotX(Self.photoSpots[m]!, carX: cx)
            let goTime = Double(abs(spot - door) / walk)
            // the longest walk (Baba's) gets the earliest start back, so nobody is still walking when it moves off
            let back = Self.backAt + 0.03 * Double(i)
            guard a >= out && a < back + 0.18 + goTime else { continue }
            riders[m] = nil
            var w = MountainWalker(member: m, x: door, feet: MountainArt.standY, pose: .stand, walking: false, facing: 1, clock: a - out)
            let u = a - out
            if u < 0.3 { w.hop = 2.6 * CGFloat(sin(Double.pi * u / 0.3)) }
            if u >= 0.18 && u < 0.18 + goTime {
                w.x = door + (spot - door) * CGFloat((u - 0.18) / goTime); w.pose = .walk; w.walking = true
            } else if a >= back {
                let v = a - back
                w.x = spot + (door - spot) * CGFloat(min(1, v / goTime)); w.pose = .walk; w.walking = true; w.facing = -1
                if v >= goTime { w.hop = 2.6 * CGFloat(sin(Double.pi * min(1, (v - goTime) / 0.18))); w.pose = .stand; w.walking = false }
            } else if u >= 0.18 + goTime {
                w.x = spot
                w.pose = Self.photoPoses[m]!
                w.clock = u - 0.18 - goTime
                w.facing = Self.photoSpots[m]! >= 3 ? -1 : 1
            }
            walkers.append(w)
        }
        f.walkers = walkers.sorted { $0.x < $1.x }
        let lane = MountainTripScript.lane(rightOf: MountainTripScript.spotX(4, carX: cx) + 14, width: f.width, carX: cx)
        if a >= Self.countFrom && a < Self.flashAt {
            let n = 3 - Int((a - Self.countFrom) / ((Self.flashAt - Self.countFrom) / 3))
            f.caption = MountainCaption(text: "📸 \(max(1, n))…", age: (a - Self.countFrom).truncatingRemainder(dividingBy: (Self.flashAt - Self.countFrom) / 3),
                                        lane: lane, rim: RGB(1.0, 0.82, 0.30))
        } else if a >= Self.flashAt && a < Self.backAt + 0.4 {
            f.caption = MountainCaption(text: "Jebneh! 📸", age: a - Self.flashAt, fade: MountainArt.smooth(CGFloat((Self.backAt + 0.4 - a) / 0.4)),
                                        lane: lane, rim: RGB(1.0, 0.82, 0.30))
        }
        if a >= Self.flashAt && a < Self.flashAt + 0.5 { f.flash = 1 - MountainArt.smooth(CGFloat((a - Self.flashAt) / 0.5)) * 1.0 }
        if a >= Self.flashAt {
            let x0 = MountainTripScript.spotX(0, carX: cx) - 10, x1 = MountainTripScript.spotX(4, carX: cx) + 10
            f.polaroid = (NSRect(x: x0, y: 2.2, width: x1 - x0, height: 27.4), a - Self.flashAt)
        }
    }
}

// MARK: - One tap, one action; a drag is never a tap

/// The bar may tell the view about a touch twice: through the touches themselves (landing, moving, lifting: if they
/// reach the view) and through the button's action on the release (always). The same rule as the piano's
/// (PianoTapTracker): each landing is remembered until its lift (or the release action) claims it, so the release of
/// a tap already handled is recognised and dropped, and a release nobody claimed acts by itself. Here a touch that
/// moves more than `dragStart` becomes a DRAG: it acts as it moves, never as a tap, and its release is dropped too (the
/// touch is found by where it is now, not where it landed).
struct MountainTouches {

    struct Touch {
        var x0: CGFloat
        var x: CGFloat
        var at: Double
        var id: AnyHashable?
        var acted: Bool
        var dragging: Bool
        var endedAt: Double?
    }

    static let tolerance: CGFloat = 16
    static let dragStart: CGFloat = 6
    /// A touch still down after this long is forgotten (a finger resting on the bar).
    static let holdLimit = 30.0
    static let releaseGrace = 1.0

    private(set) var touches: [Touch] = []

    mutating func down(x: CGFloat, at t: Double, id: AnyHashable?) {
        prune(at: t)
        touches.append(Touch(x0: x, x: x, at: t, id: id, acted: false, dragging: false, endedAt: nil))
    }

    /// A finger moved. Returns whether it is (now) a drag, and whether it just became one.
    mutating func moved(x: CGFloat, id: AnyHashable?, at t: Double) -> (dragging: Bool, began: Bool)? {
        guard let i = find(x: x, id: id, open: true, moving: true) else { return nil }
        touches[i].x = x
        if !touches[i].dragging && abs(x - touches[i].x0) > Self.dragStart {
            touches[i].dragging = true
            touches[i].acted = true
            return (true, true)
        }
        return (touches[i].dragging, false)
    }

    /// A finger lifted. Returns where to tap now (nil: a drag, already handled, or cancelled), and whether it was a drag.
    mutating func up(x: CGFloat?, id: AnyHashable?, at t: Double, cancelled: Bool) -> (tap: CGFloat?, wasDrag: Bool) {
        prune(at: t)
        guard let i = find(x: x, id: id, open: true, moving: true) else { return (nil, false) }     // the finger still down nearest the lift
        if let x { touches[i].x = x }
        touches[i].endedAt = t
        let wasDrag = touches[i].dragging
        if cancelled { touches[i].acted = true; return (nil, wasDrag) }      // claims it too: its release does nothing
        guard !touches[i].acted else { return (nil, wasDrag) }
        touches[i].acted = true
        return (touches[i].x, false)
    }

    /// The button's action (the release): where to act, or nil if the touches already handled it.
    mutating func release(x: CGFloat?, at t: Double) -> CGFloat? {
        prune(at: t)
        guard let i = find(x: x, id: nil, open: false, moving: false) else { return x }
        let touch = touches.remove(at: i)
        return touch.acted ? nil : touch.x
    }

    private func find(x: CGFloat?, id: AnyHashable?, open: Bool, moving: Bool) -> Int? {
        if let id, let i = touches.firstIndex(where: { $0.id == id && (!open || $0.endedAt == nil) }) { return i }
        let candidates = touches.indices.filter { !open || touches[$0].endedAt == nil }
        guard let x else { return candidates.first }
        // a moving finger may have gone a long way: the nearest open touch is it
        if moving { return candidates.min { abs(touches[$0].x - x) < abs(touches[$1].x - x) } }
        return candidates.filter { abs(touches[$0].x - x) <= Self.tolerance }.min { abs(touches[$0].x - x) < abs(touches[$1].x - x) }
    }

    private mutating func prune(at t: Double) {
        touches.removeAll { t - $0.at > Self.holdLimit || ($0.endedAt.map { t - $0 > Self.releaseGrace } ?? false) }
    }
}

// MARK: - The game on the bar

/// The weekend drive as a game (BarGame): the whole bar, the drive goes on. Tap the car: Baba honks. Tap the shepherd,
/// the ka'ak seller, a fisherman or a walker: everyone waves, and they wave back. Tap anywhere else: they pull over for
/// a family photo. Drag along the bar and the road follows the finger; flick it and off they fly. ‹ goes back.
/// Built with `MountainTripView()`.
final class MountainTripView: NSButton, BarGame {

    static let fps: Double = 60
    static let preferredWidth: CGFloat = 988
    /// Ask the bar for the touches themselves (touch-down and drags). The release action works on its own if they
    /// never come.
    static var asksForTouches = true
    static var sawTouches = false

    var onExit: (() -> Void)?
    var onTouch: (() -> Void)?
    var onHaptic: ((Bool) -> Void)?
    /// Frames drawn since the view was made: on the real bar, the proof it is on screen.
    private(set) var framesDrawn = 0
    /// The clocks; the preview replaces them and calls tick() itself.
    var now: () -> CFTimeInterval = { CACurrentMediaTime() }
    var clock: () -> Date = { Date() }
    var log: (String) -> Void = { Log.write($0) }
    /// The season, or nil for the date's own.
    var season: MountainSeason?

    let drive = MountainDrive()
    private(set) var touches = MountainTouches()
    private var timer: Timer?
    private var started = false
    private var lightMemo: (light: MountainLight, season: MountainSeason, at: Double)?
    private var releaseTaps = 0
    private var toldReleaseOnly = false

    /// Off screen: no timer. The app sets it whenever the drive is not what she sees.
    var paused = true {
        didSet {
            guard paused != oldValue else { return }
            if paused { close() } else { open() }
        }
    }

    var isTicking: Bool { timer != nil }
    var frameInterval: TimeInterval? { timer?.timeInterval }

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: 30) }

    /// ALL the setup is here: the app builds it with `MountainTripView()` (the convenience init below), and NSButton's
    /// own initializers land here too, so the button always has its action.
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
        if Self.asksForTouches { allowedTouchTypes = [.direct] }
    }

    required init?(coder: NSCoder) { fatalError("MountainTripView is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: MountainTripView.preferredWidth, height: 30))
    }

    deinit { timer?.invalidate() }

    // MARK: Open and close

    private func open() {
        let t = now()
        if !started {
            started = true
            drive.resume(at: t)
            drive.advance(to: t)
        } else {
            drive.resume(at: t)
        }
        lightMemo = nil
        log("mountains: drive open at \(Int(bounds.width)) pt (\(currentLight().season.rawValue))")
        updateTimer()
        needsDisplay = true
    }

    private func close() {
        timer?.invalidate()
        timer = nil
        touches = MountainTouches()
        if drive.dragging { drive.dragEnded(at: now()) }
        log("mountains: drive closed (\(drive.photos) photo\(drive.photos == 1 ? "" : "s"), \(drive.honks) honk\(drive.honks == 1 ? "" : "s"), \(drive.waves) wave\(drive.waves == 1 ? "" : "s"))")
        needsDisplay = true
    }

    private func currentLight() -> (light: MountainLight, season: MountainSeason) {
        let t = now()
        if let m = lightMemo, abs(t - m.at) < 1 { return (m.light, m.season) }
        let d = clock()
        let l = (MountainLight.at(d), season ?? MountainSeason.of(d), t)
        lightMemo = l
        return (l.0, l.1)
    }

    /// The frame on show now.
    var shownFrame: MountainFrame {
        let l = currentLight()
        return drive.frame(width: bounds.width > 10 ? bounds.width : Self.preferredWidth, light: l.light, season: l.season)
    }

    // MARK: Input: the touches (landing, moving, lifting), if the bar sends them, and the release (always)

    override func touchesBegan(with event: NSEvent) {
        super.touchesBegan(with: event)
        touchDown(event.touches(matching: .began, in: self).map { (x: $0.location(in: self).x, id: Self.identity($0)) })
    }

    override func touchesMoved(with event: NSEvent) {
        super.touchesMoved(with: event)
        touchMoved(event.touches(matching: .moved, in: self).map { (x: $0.location(in: self).x, id: Self.identity($0)) })
    }

    override func touchesEnded(with event: NSEvent) {
        super.touchesEnded(with: event)
        touchUp(event.touches(matching: .ended, in: self).map { (x: $0.location(in: self).x, id: Self.identity($0)) }, cancelled: false)
    }

    override func touchesCancelled(with event: NSEvent) {
        super.touchesCancelled(with: event)
        touchUp(event.touches(matching: .cancelled, in: self).map { (x: $0.location(in: self).x, id: Self.identity($0)) }, cancelled: true)
    }

    private static func identity(_ t: NSTouch) -> AnyHashable? { (t.identity as? NSObject).map { AnyHashable($0) } }

    /// Fingers landed (the preview calls this directly).
    func touchDown(_ list: [(x: CGFloat, id: AnyHashable?)]) {
        guard !list.isEmpty else { return }
        if !Self.sawTouches { Self.sawTouches = true; log("mountains: touch input works (drags on)") }
        onTouch?()
        if paused { paused = false }
        let t = now()
        for touch in list { touches.down(x: touch.x, at: t, id: touch.id) }
    }

    /// Fingers moved (the preview calls this directly): past 6 pt a touch becomes a drag and the road follows it.
    func touchMoved(_ list: [(x: CGFloat, id: AnyHashable?)]) {
        let t = now()
        for touch in list {
            guard let m = touches.moved(x: touch.x, id: touch.id, at: t) else { continue }
            if m.began { drive.advance(to: t); drive.dragBegan(x: touch.x, at: t) }
            else if m.dragging { drive.dragMoved(x: touch.x, at: t) }
        }
        updateTimer()
    }

    /// Fingers lifted (the preview calls this directly).
    func touchUp(_ list: [(x: CGFloat, id: AnyHashable?)], cancelled: Bool) {
        let t = now()
        for touch in list {
            let r = touches.up(x: touch.x, id: touch.id, at: t, cancelled: cancelled)
            if r.wasDrag { drive.dragEnded(at: t) }
            if let x = r.tap { act(at: x, t: t) }
        }
        updateTimer()
    }

    @objc private func tapped() {
        release(atX: Self.x(of: NSApp.currentEvent, in: self))
    }

    /// The button's action: a tap ended at x (nil: the bar did not say where). The preview calls this directly.
    func release(atX x: CGFloat?) {
        onTouch?()
        if paused { paused = false }
        let t = now()
        guard let ax = touches.release(x: x, at: t) else { updateTimer(); return }
        if !Self.sawTouches {
            releaseTaps += 1
            if releaseTaps >= 5 && !toldReleaseOnly { toldReleaseOnly = true; log("mountains: release-only input (taps work, no drags)") }
        }
        act(at: ax, t: t)
    }

    /// What a tap at x does.
    enum Target: Equatable { case back, car, folk(u: CGFloat, text: String), scenery }

    func target(at x: CGFloat) -> Target {
        if x < 28 { return .back }
        let f = shownFrame
        if MountainArt.carSpan(f.carX).contains(x) { return .car }
        let off = f.s - f.carX
        let reach: (MountainWorld.Landmark) -> CGFloat = { k in
            switch k { case .shepherd: return 30; case .kaak: return 16; case .fisherman: return 14; default: return 10 }
        }
        let folk = MountainWorld.landmarks(from: off - 40, to: off + f.width + 40, t: f.t)
            .filter { $0.kind.isFolk && abs($0.u - off - x) <= reach($0.kind) }
            .min { abs($0.u - off - x) < abs($1.u - off - x) }
        if let p = folk { return .folk(u: p.u, text: p.kind.hello) }
        return .scenery
    }

    private func act(at x: CGFloat, t: Double) {
        drive.advance(to: t)
        if drive.phase == .parked || drive.phase == .parking, x >= 28 {
            drive.wake(at: t)
            log("mountains: drive on")
            updateTimer(); needsDisplay = true
            return
        }
        switch target(at: x) {
        case .back:
            onExit?()
        case .car:
            drive.honk(at: t)
            onHaptic?(true)
        case .folk(let u, let text):
            drive.wave(at: t, u: u, text: text)
            onHaptic?(false)
        case .scenery:
            if drive.photo(at: t) { log("mountains: photo stop"); onHaptic?(false) }
        }
        updateTimer()
        needsDisplay = true
    }

    static func x(of event: NSEvent?, in view: NSView) -> CGFloat? {
        guard let e = event else { return nil }
        switch e.type {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged:
            guard e.window != nil, e.window === view.window else { return nil }
            return view.convert(e.locationInWindow, from: nil).x
        case .directTouch:
            let t = e.touches(matching: .ended, in: view).first ?? e.allTouches().first
            return t.map { $0.location(in: view).x }
        default:
            return nil
        }
    }

    // MARK: Clock: 60 fps while shown and driving; nothing while paused or parked. Everything comes from the time.

    private func updateTimer() {
        let want = !paused && drive.isMoving
        if want, timer == nil {
            // .common modes: a default-mode timer stops while a touch is being tracked
            let tm = Timer(timeInterval: 1 / Self.fps, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(tm, forMode: .common)
            timer = tm
        } else if !want, let tm = timer {
            tm.invalidate()
            timer = nil
        }
    }

    /// One frame (the preview calls this).
    func tick() {
        guard !paused else { updateTimer(); return }
        let was = drive.phase
        for firm in drive.advance(to: now()) { onHaptic?(firm) }
        if was != .parked && drive.phase == .parked { log("mountains: parked (2 quiet minutes)") }
        needsDisplay = true
        updateTimer()
    }

    // MARK: Draw

    override func draw(_ dirty: NSRect) {
        framesDrawn += 1
        guard let host = NSGraphicsContext.current else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if !host.isFlipped {
            let cg = host.cgContext
            cg.translateBy(x: 0, y: bounds.minY + bounds.maxY)
            cg.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        }
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.translateBy(x: bounds.minX, y: bounds.minY)
        MountainArt.draw(shownFrame, in: NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height))
        g.restoreGState()
    }
}
