import Cocoa

// ===========================================================================
// FAMILY PHOTO (full bar; a BarGame). A little photo studio in the doctor's style: a painted Beirut backdrop on its
// stands (a sunset over the sea, Raouché's Pigeon Rocks, a cedar, Sannine with snow, the Corniche), an umbrella light
// and a softbox, a kilim rug, the camera on its tripod with the mug as the photographer, velvet curtains, and the
// family (FamilyArt.swift): Baba, Mama, Ahmad, Loulou and Yasso walk in and gather.
//
// A tap on the studio starts the self-timer: 3, 2, 1 (the camera's red light blinks faster and faster, everyone
// shuffles to their place and strikes a pose as the 1 comes up), FLASH (the whole bar white, a wave from the camera,
// like the snap's, and its afterimages), and that moment freezes into an instant photo: its white frame grows round
// it, its caption is written beside it, and it flies to the ALBUM on the right: a string of photo lights with
// clothespins, the newest first, the photos swinging on it. Every photo is a different arrangement and pose set made
// from a seed: the serious one (Baba and Mama on the bench), the silly one, everyone flexing like Ahmad, peace signs,
// a group hug, Yasso photobombing, Baba blinking, a dabke, a jump, Baba's joke, marhaba, hair check, Ahmad's selfie.
// The seed and the date are saved in UserDefaults "family.photos" (the last 20), so the album shows the same pictures
// every time. ‹ and › at the album's ends page through it, a drag along the line slides it (touches, if the bar sends
// them), a tap on a photo holds it up big with its caption and date (a tap on the studio puts it back); the ‹ in the
// first 28 pt goes back.
//
//   PhotoRandom      a seed's dice (SplitMix64: the same seed is the same photo on any Mac)
//   PhotoPlan        a seed in, a photo out: the theme, who stands where facing which way in which pose (pure)
//   FamilyPhotoAlbum the saved photos (seed + date, the last 20) and the next seed (never the same photo twice)
//   PhotoLayout      a width in (572-1000 pt), where everything is
//   PhotoStudio      the timeline: gathering, the countdown, the shutter, the photo's flight, the album strip, a photo
//                    held up (pure: a time in, a state out; no clock of its own, no timers)
//   PhotoArt         pure drawing; the still room cached at >= 2x, every photo rendered once at >= 2x
//   PhotoTapTracker  one tap = one action whichever way the bar delivers it (Piano.swift's pattern), plus drags
//   FamilyPhotoView  the NSButton (BarGame): a 60 fps clock only while something moves, nothing when still or paused
//
// Everything is drawn TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

// MARK: - A seed's dice

struct PhotoRandom {
    private var state: UInt64

    init(seed: Int) { state = UInt64(bitPattern: Int64(seed)) ^ 0x5DEE_CE66_D123_4567 }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / 9_007_199_254_740_992.0 }
    mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * unit() }
    mutating func cg(_ a: CGFloat, _ b: CGFloat) -> CGFloat { CGFloat(range(Double(a), Double(b))) }
    mutating func int(_ n: Int) -> Int { n <= 1 ? 0 : Int(next() % UInt64(n)) }
    mutating func chance(_ p: Double) -> Bool { unit() < p }
    mutating func sign() -> CGFloat { chance(0.5) ? 1 : -1 }
    mutating func pick<T>(_ a: [T]) -> T { a[int(a.count)] }
    mutating func shuffled<T>(_ a: [T]) -> [T] {
        var b = a
        if b.count > 1 { for i in stride(from: b.count - 1, to: 0, by: -1) { b.swapAt(i, int(i + 1)) } }
        return b
    }
}

// MARK: - What a photo is

enum PhotoTheme: String, CaseIterable {
    case serious, silly, flex, peace, hug, photobomb, blink, dabke, jump, laugh, marhaba, hair, selfie

    /// Written on the photo's caption, by hand.
    var caption: String {
        switch self {
        case .serious:   return "The serious one"
        case .silly:     return "The silly one"
        case .flex:      return "Flexing like Ahmad"
        case .peace:     return "Peace!"
        case .hug:       return "Group hug"
        case .photobomb: return "Yasso photobomb!"
        case .blink:     return "Baba blinked!"
        case .dabke:     return "Dabke!"
        case .jump:      return "Jump!"
        case .laugh:     return "Baba's joke"
        case .marhaba:   return "Marhaba!"
        case .hair:      return "Hair check"
        case .selfie:    return "Ahmad's selfie"
        }
    }
}

/// A hand on someone's shoulder: whose, and which one (`.front` = their facing side).
struct PhotoReach: Equatable {
    var member: FamilyMember
    var side: FamilyHand
}

/// One person in a photo: where their soles are (from the group's middle), which way they face, their pose and how far
/// into it the shutter catches them.
struct PhotoSpot {
    var member: FamilyMember
    var x: CGFloat
    var facing: CGFloat
    var pose: FamilyPose
    var t: Double
    var lift: CGFloat = 0                 // in the air (a leap into the frame)
    var seated: Bool? = nil
    var prop: FamilyProp? = nil
    var frontTo: PhotoReach? = nil
    var backTo: PhotoReach? = nil
}

/// Who is drawn together: one person, two in a hug (FamilyArt.drawHug), or a dabke line (FamilyArt.dabkeLine).
enum PhotoGroup {
    case one(PhotoSpot)
    case hug(FamilyMember, FamilyMember, x: CGFloat, t: Double)
    case line([FamilyMember], leadX: CGFloat, facing: CGFloat, t: Double)

    var members: [FamilyMember] {
        switch self {
        case .one(let s): return [s.member]
        case .hug(let a, let b, _, _): return [a, b]
        case .line(let ms, _, _, _): return ms
        }
    }
}

/// One person as drawn (scene coordinates, soles on the floor unless `lift`).
struct PhotoPerson {
    var member: FamilyMember
    var pose: FamilyPose
    var x: CGFloat
    var t: Double
    var facing: CGFloat
    var walking = false
    var seated: Bool? = nil
    var prop: FamilyProp? = nil
    var lift: CGFloat = 0
    var front: CGPoint? = nil
    var back: CGPoint? = nil
}

/// What the studio draws, back to front.
enum PhotoDrawable {
    case person(PhotoPerson)
    case hug(FamilyMember, FamilyMember, x: CGFloat, t: Double)
    case line([FamilyMember], leadX: CGFloat, facing: CGFloat, t: Double)
    case bench(x0: CGFloat, x1: CGFloat, pop: CGFloat)

    /// Roughly the x it covers (to leave out what a photo held up hides).
    var span: ClosedRange<CGFloat> {
        switch self {
        case .person(let p):
            let h = FamilyArt.halfWidth(p.member) + 3
            return (p.x - h)...(p.x + h)
        case .hug(_, _, let x, _): return (x - 17)...(x + 17)
        case .line(let ms, let lead, let f, _):
            let far = lead - f * FamilyArt.dabkeSpacing * CGFloat(max(0, ms.count - 1))
            return (min(lead, far) - 13)...(max(lead, far) + 13)
        case .bench(let a, let b, _): return a...b
        }
    }
}

// MARK: - A seed in, a photo out

struct PhotoPlan {
    /// The picture is what the camera sees: the studio from x = middle - 46 to middle + 46, y 1 to 30 (the whole bar
    /// but the top point), the family at full size. The album shows it smaller.
    static let pictureWidth: CGFloat = 92
    static let pictureTop: CGFloat = 1
    static let pictureHeight: CGFloat = 29
    /// The soles (the floor line) in the bar.
    static let floor: CGFloat = 29.3
    /// Feet to feet in a group photo: shoulder to shoulder, a little squeezed.
    static let spacing: CGFloat = 14.2
    /// How far each one of a hugging pair stands from its middle (FamilyArt.drawHug).
    static var hugHalf: CGFloat { 4.6 * FamilyArt.unit }

    let seed: Int
    let theme: PhotoTheme
    /// Back to front.
    let groups: [PhotoGroup]
    /// A bench under whoever sits (x from the middle).
    let bench: ClosedRange<CGFloat>?

    var caption: String { theme.caption }

    init(seed: Int) {
        var r = PhotoRandom(seed: seed)
        let theme = PhotoTheme.allCases[r.int(PhotoTheme.allCases.count)]
        var bench: ClosedRange<CGFloat>? = nil
        groups = Self.compose(theme, &r, bench: &bench)
        self.seed = seed
        self.theme = theme
        self.bench = bench
    }

    /// Where `m` stands for the photo (from the middle) and which way they face.
    func spot(_ m: FamilyMember) -> (x: CGFloat, facing: CGFloat) {
        for g in groups {
            switch g {
            case .one(let s):
                if s.member == m { return (s.x, s.facing) }
            case .hug(let a, let b, let x, _):
                if a == m { return (x - Self.hugHalf, 1) }
                if b == m { return (x + Self.hugHalf, -1) }
            case .line(let ms, let lead, let f, _):
                if let i = ms.firstIndex(of: m) { return (lead - f * FamilyArt.dabkeSpacing * CGFloat(i), f) }
            }
        }
        return (0, 1)
    }

    /// Left to right.
    var order: [FamilyMember] { FamilyMember.allCases.sorted { spot($0).x < spot($1).x } }
    /// The photo's arrangement: the theme and who stands where.
    var signature: String { theme.rawValue + ":" + order.map(\.rawValue).joined(separator: "-") }

    /// Everyone in their photo pose, `dt` seconds after the shutter (0: the photo itself), the middle at `cx`; `only`:
    /// the groups to include (nil: all). The bench comes first, under whoever sits on it.
    func posed(centre cx: CGFloat, dt: Double = 0, only: Set<Int>? = nil,
               lift extra: [FamilyMember: CGFloat] = [:]) -> (bench: PhotoDrawable?, groups: [Int: PhotoDrawable]) {
        var people: [FamilyMember: PhotoPerson] = [:]
        for (i, g) in groups.enumerated() where only?.contains(i) ?? true {
            if case .one(let s) = g {
                people[s.member] = PhotoPerson(member: s.member, pose: s.pose, x: cx + s.x, t: s.t + dt, facing: s.facing,
                                               seated: s.seated, prop: s.prop, lift: s.lift + (extra[s.member] ?? 0))
            }
        }
        // where a hand goes depends on where the other one is
        func shoulder(_ reach: PhotoReach) -> CGPoint? {
            if let p = people[reach.member] {
                return FamilyArt.shoulderPoint(p.member, side: reach.side, pose: p.pose, feet: CGPoint(x: p.x, y: Self.floor - p.lift),
                                               t: p.t, facing: p.facing, seated: p.seated)
            }
            for (i, g) in groups.enumerated() where only?.contains(i) ?? true {
                if case .hug(let a, let b, let x, let t) = g, a == reach.member || b == reach.member {
                    let isA = a == reach.member
                    return FamilyArt.shoulderPoint(reach.member, side: reach.side, pose: .hug,
                                                   feet: CGPoint(x: cx + x + (isA ? -Self.hugHalf : Self.hugHalf), y: Self.floor),
                                                   t: t + dt + (isA ? 0 : 0.4), facing: isA ? 1 : -1, seated: false)
                }
            }
            return nil
        }
        var out: [Int: PhotoDrawable] = [:]
        for (i, g) in groups.enumerated() where only?.contains(i) ?? true {
            switch g {
            case .one(let s):
                var p = people[s.member]!
                if let r = s.frontTo { p.front = shoulder(r) }
                if let r = s.backTo { p.back = shoulder(r) }
                out[i] = .person(p)
            case .hug(let a, let b, let x, let t): out[i] = .hug(a, b, x: cx + x, t: t + dt)
            case .line(let ms, let lead, let f, let t): out[i] = .line(ms, leadX: cx + lead, facing: f, t: t + dt)
            }
        }
        var seat: PhotoDrawable? = nil
        if let b = benchSpan(of: people) { seat = .bench(x0: cx + b.lowerBound, x1: cx + b.upperBound, pop: 1) }
        return (seat, out)
    }

    private func benchSpan(of people: [FamilyMember: PhotoPerson]) -> ClosedRange<CGFloat>? {
        guard let b = bench, people.values.contains(where: { $0.seated == true }) else { return nil }
        return b
    }

    /// The photo itself, back to front.
    func figures(centre cx: CGFloat, dt: Double = 0) -> [PhotoDrawable] {
        let p = posed(centre: cx, dt: dt)
        return (p.bench.map { [$0] } ?? []) + groups.indices.compactMap { p.groups[$0] }
    }

    // MARK: Composing

    private static let everyone = FamilyMember.allCases

    /// Each one breathes and gestures on their own time in FamilyArt (index x 1.37 s): the photogenic moments follow it.
    static func phase(_ m: FamilyMember) -> Double { Double(FamilyMember.allCases.firstIndex(of: m)!) * 1.37 }

    /// Eyes open at the shutter and a beat either side (nobody blinks in the flash, unless the photo is about that).
    static func eyesOpen(_ m: FamilyMember, _ t: Double) -> Bool {
        [-0.22, -0.11, 0, 0.11, 0.22].allSatisfy { FamilyArt.blink(m, t: t + $0) == 0 }
    }

    /// A good moment of a pose to be caught in (at least 1.2 s into it), eyes open.
    static func moment(_ m: FamilyMember, _ pose: FamilyPose, _ r: inout PhotoRandom) -> Double {
        let p = pose == .signature ? m.signature : pose
        let ph = phase(m)
        var c: [Double] = []
        switch p {
        case .cheer:    for k in 4...14 { c.append(0.3 + 0.6 * Double(k)) }                              // the top of a hop
        case .flex:     for k in 2...7 { c.append(0.35 + 1.4 * Double(k) + r.range(-0.05, 0.05)) }       // the squeeze
        case .hairFlip: for k in 1...4 { c.append(2.4 * (Double(k) + r.range(0.34, 0.42)) - ph * 0.1) }  // the curls up
        case .fixHair:  for k in 1...4 { c.append(2.6 * Double(k) + r.range(0.45, 1.35) - ph * 0.1) }    // mid-fix
        case .yawn:     for k in 1...3 { c.append(4.2 * Double(k) + r.range(1.2, 1.6) - ph * 0.2) }      // the big yawn
        case .pass:     for k in 0..<12 { c.append(1.4 + 0.37 * Double(k)) }                             // the arm out
        default:        for k in 0..<28 { c.append(2.0 + 0.29 * Double(k) + r.range(0, 0.2)) }
        }
        c = r.shuffled(c)
        return c.first { $0 >= 1.2 && eyesOpen(m, $0) } ?? c[0]
    }

    /// The middles of Baba's blinks between 2 and 10 s (his eyes shut in the flash).
    static let babaBlinks: [Double] = {
        var out: [Double] = []
        var t = 2.0, best = (t: 0.0, b: CGFloat(0))
        while t < 10 {
            let b = FamilyArt.blink(.baba, t: t)
            if b > best.b { best = (t, b) }
            if b == 0 && best.b > 0.5 { out.append(best.t); best = (0, 0) }
            t += 0.0025
        }
        return out
    }()

    private static func spread(_ n: Int, _ r: inout PhotoRandom, spacing s: CGFloat = spacing, centre c: CGFloat = 0) -> [CGFloat] {
        var xs: [CGFloat] = []
        for i in 0..<n { xs.append(c + (CGFloat(i) - CGFloat(n - 1) / 2) * s + r.cg(-0.6, 0.6)) }
        return xs
    }

    /// Everyone toward the camera (it stands on the right), toward the middle, or each their own way.
    private static func facings(_ n: Int, _ r: inout PhotoRandom) -> [CGFloat] {
        let style = r.int(3)
        var out: [CGFloat] = []
        let mid = CGFloat(n - 1) / 2
        for i in 0..<n {
            let k = CGFloat(i)
            switch style {
            case 0: out.append(1)
            case 1: out.append(k < mid ? 1 : (k > mid ? -1 : r.sign()))
            default: out.append(r.chance(0.62) ? 1 : -1)
            }
        }
        return out
    }

    /// An order to stand in: by height either way, a hill (the tallest in the middle), the parents in the middle, or
    /// anyhow.
    private static func lineup(_ ms: [FamilyMember], _ r: inout PhotoRandom) -> [FamilyMember] {
        let tall = FamilyMember.byHeight.filter { ms.contains($0) }
        switch r.int(6) {
        case 0: return tall
        case 1: return tall.reversed()
        case 2:
            var out: [FamilyMember] = []
            for (i, m) in tall.enumerated() { if i % 2 == 0 { out.append(m) } else { out.insert(m, at: 0) } }
            return r.chance(0.5) ? out : out.reversed()
        case 3:
            let parents = r.shuffled(ms.filter { $0 == .baba || $0 == .mama })
            var kids = r.shuffled(ms.filter { $0 != .baba && $0 != .mama })
            let cut = min(kids.count, kids.count / 2 + (kids.count % 2 == 1 && r.chance(0.5) ? 1 : 0))
            let left = Array(kids.prefix(cut))
            kids.removeFirst(cut)
            return left + parents + kids
        default: return r.shuffled(ms)
        }
    }

    /// A row of people, each in the pose `pose` gives them.
    private static func row(_ order: [FamilyMember], _ r: inout PhotoRandom, spacing s: CGFloat = spacing,
                            pose: (FamilyMember, Int, inout PhotoRandom) -> FamilyPose) -> [PhotoGroup] {
        let xs = spread(order.count, &r, spacing: s), fs = facings(order.count, &r)
        var out: [PhotoGroup] = []
        for (i, m) in order.enumerated() {
            let p = pose(m, i, &r)
            out.append(.one(PhotoSpot(member: m, x: xs[i], facing: fs[i], pose: p, t: moment(m, p, &r))))
        }
        return out
    }

    private static func compose(_ theme: PhotoTheme, _ r: inout PhotoRandom, bench: inout ClosedRange<CGFloat>?) -> [PhotoGroup] {
        switch theme {
        case .serious:
            // the classic: Baba and Mama on the bench, the three standing round them, hands on their shoulders
            let parents = r.shuffled([FamilyMember.mama, .baba])
            let kids = r.shuffled([FamilyMember.ahmad, .loulou, .yasso])
            let px: CGFloat = 9.8
            bench = -16.5...16.5
            let f = r.sign()
            let behind = PhotoSpot(member: kids[0], x: r.cg(-0.5, 0.5), facing: f, pose: .stand, t: moment(kids[0], .stand, &r),
                                   frontTo: PhotoReach(member: f > 0 ? parents[1] : parents[0], side: .front),
                                   backTo: PhotoReach(member: f > 0 ? parents[0] : parents[1], side: .front))
            let left = PhotoSpot(member: parents[0], x: -px, facing: 1, pose: .sit, t: moment(parents[0], .sit, &r), seated: true)
            let right = PhotoSpot(member: parents[1], x: px, facing: -1, pose: .sit, t: moment(parents[1], .sit, &r), seated: true)
            let endL = PhotoSpot(member: kids[1], x: -23.5, facing: 1, pose: .stand, t: moment(kids[1], .stand, &r),
                                 frontTo: PhotoReach(member: parents[0], side: .back))
            let endR = PhotoSpot(member: kids[2], x: 23.5, facing: -1, pose: .stand, t: moment(kids[2], .stand, &r),
                                 frontTo: PhotoReach(member: parents[1], side: .back))
            return [.one(behind), .one(left), .one(right), .one(endL), .one(endR)]

        case .silly:
            let poses = r.shuffled([FamilyPose.laugh, .cheer, .hairFlip, .yawn, .wave, .flex, .peace, .fixHair, .signature])
            return row(lineup(everyone, &r), &r, spacing: 14.6) { _, i, _ in poses[i] }

        case .flex:
            var order = r.shuffled(everyone.filter { $0 != .ahmad })
            order.insert(.ahmad, at: 2)
            return row(order, &r, spacing: 14.8) { _, _, _ in .flex }

        case .peace:
            return row(lineup(everyone, &r), &r) { _, _, _ in .peace }

        case .hug:
            // two hugging pairs, and the fifth in the middle with an arm round each pair
            let m = r.shuffled(everyone)
            let t = r.range(2, 6)
            let f = r.sign()
            let (b, c) = (m[1], m[2])
            let mid = PhotoSpot(member: m[4], x: 0, facing: f, pose: .hug, t: moment(m[4], .hug, &r),
                                frontTo: PhotoReach(member: f > 0 ? c : b, side: .back),
                                backTo: PhotoReach(member: f > 0 ? b : c, side: .back))
            return [.hug(m[0], b, x: -15.2, t: t), .hug(c, m[3], x: 15.2, t: t + 0.3), .one(mid)]

        case .photobomb:
            // four of them smiling nicely, and Yasso leaping in at the edge
            let side = r.sign()
            let four = lineup(everyone.filter { $0 != .yasso }, &r)
            let xs = spread(4, &r, spacing: 13.6, centre: -side * 6.5)
            let fs = facings(4, &r)
            var out: [PhotoGroup] = []
            for (i, m) in four.enumerated() {
                let p = r.pick([FamilyPose.stand, .stand, .peace])
                out.append(.one(PhotoSpot(member: m, x: xs[i], facing: fs[i], pose: p, t: moment(m, p, &r))))
            }
            let p = r.pick([FamilyPose.cheer, .peace, .hairFlip])
            out.append(.one(PhotoSpot(member: .yasso, x: side * 39.5, facing: -side, pose: p, t: moment(.yasso, p, &r),
                                      lift: p == .cheer ? 2.0 : 2.4)))
            return out

        case .blink:
            var waves = 0
            let order = lineup(everyone, &r)
            let xs = spread(5, &r), fs = facings(5, &r)
            var out: [PhotoGroup] = []
            for (i, m) in order.enumerated() {
                if m == .baba {
                    out.append(.one(PhotoSpot(member: m, x: xs[i], facing: fs[i], pose: .stand, t: r.pick(babaBlinks))))
                    continue
                }
                var p = r.pick([FamilyPose.stand, .stand, .wave, .peace])
                if p == .wave { waves += 1; if waves > 1 { p = .stand } }
                out.append(.one(PhotoSpot(member: m, x: xs[i], facing: fs[i], pose: p, t: moment(m, p, &r))))
            }
            return out

        case .dabke:
            // caught at the top of a kick, or in the stomp
            let dancers = r.shuffled(everyone)
            let f = r.sign()
            let k = 2 + r.int(4)
            let t = (Double(4 * k) + (r.chance(0.6) ? 2.5 : 3.15)) * FamilyArt.dabkeBeatLength
            return [.line(dancers, leadX: f * 31, facing: f, t: t)]

        case .jump:
            return row(lineup(everyone, &r), &r, spacing: 14.6) { _, _, _ in .cheer }

        case .laugh:
            var order = lineup(everyone.filter { $0 != .baba }, &r)
            order.insert(.baba, at: 2)
            return row(order, &r) { _, _, _ in .laugh }

        case .marhaba:
            return row(lineup(everyone, &r), &r) { _, _, _ in .wave }

        case .hair:
            return row(lineup(everyone, &r), &r) { m, _, r in
                m == .loulou ? .fixHair : (m == .yasso ? .hairFlip : r.pick([.fixHair, .hairFlip]))
            }

        case .selfie:
            // Ahmad holds the phone out at one end; everyone crowds toward it
            let s = r.sign()
            let others = r.shuffled(everyone.filter { $0 != .ahmad })
            var poses = r.shuffled([FamilyPose.peace, .wave, .cheer, .laugh, .peace, .stand])
            var out: [PhotoGroup] = []
            for (i, m) in others.enumerated().reversed() {
                let p = poses.removeFirst()
                out.append(.one(PhotoSpot(member: m, x: s * (30 - 13.6 * CGFloat(i + 1)) + r.cg(-0.5, 0.5), facing: s, pose: p,
                                          t: moment(m, p, &r))))
            }
            out.append(.one(PhotoSpot(member: .ahmad, x: s * 30, facing: s, pose: .pass, t: moment(.ahmad, .pass, &r), prop: .phone)))
            return out
        }
    }
}

// MARK: - The album, saved

struct FamilyPhoto: Equatable {
    let seed: Int
    let date: Date
}

enum FamilyPhotoAlbum {
    static let key = "family.photos"
    static let limit = 20

    /// The saved photos, oldest first (the last 20). Anything malformed is skipped.
    static func load(_ d: UserDefaults) -> [FamilyPhoto] {
        guard let list = d.array(forKey: key) else { return [] }
        var out: [FamilyPhoto] = []
        for item in list {
            guard let e = item as? [String: Any], let seed = (e["seed"] as? NSNumber)?.intValue,
                  let date = (e["date"] as? NSNumber)?.doubleValue, date.isFinite else { continue }
            out.append(FamilyPhoto(seed: seed, date: Date(timeIntervalSince1970: date)))
        }
        return Array(out.suffix(limit))
    }

    static func save(_ photos: [FamilyPhoto], _ d: UserDefaults) {
        d.set(photos.suffix(limit).map { ["seed": $0.seed, "date": $0.date.timeIntervalSince1970] as [String: Any] }, forKey: key)
    }

    static func adding(_ p: FamilyPhoto, to photos: [FamilyPhoto]) -> [FamilyPhoto] { Array((photos + [p]).suffix(limit)) }

    /// A seed for the next photo: a theme none of the last four had, and an arrangement the album does not have yet.
    static func nextSeed(after photos: [FamilyPhoto], random: () -> UInt64) -> Int {
        let recent = Set(photos.suffix(4).map { PhotoPlan(seed: $0.seed).theme })
        let seen = Set(photos.map { PhotoPlan(seed: $0.seed).signature })
        var fallback: Int?
        for _ in 0..<80 {
            let seed = Int(random() % 2_147_483_646) + 1
            let plan = PhotoPlan(seed: seed)
            guard !seen.contains(plan.signature) else { continue }
            if fallback == nil { fallback = seed }
            if !recent.contains(plan.theme) { return seed }
        }
        return fallback ?? Int(random() % 2_147_483_646) + 1
    }
}

// MARK: - Where everything is

struct PhotoLayout: Equatable {
    static let height: CGFloat = 30
    static let backWidth: CGFloat = 28
    /// Where the wall meets the floor.
    static let floorTop: CGFloat = 25.4
    static let arrowWidth: CGFloat = 20
    static let minSlot: CGFloat = 63
    static let curtain: CGFloat = 7
    /// What the studio needs at the least (curtain, light, screen, set, countdown, camera, mug, softbox, curtain).
    static let coreStudio: CGFloat = 236
    static func clamped(_ w: CGFloat) -> CGFloat { max(w, 440) }

    let width: CGFloat
    let studio: NSRect
    /// The painted backdrop on its stands; the family's middle is its middle.
    let backdrop: NSRect
    let umbrellaX: CGFloat
    /// The carved folding screen the family comes out from behind.
    let screenX: CGFloat
    let digitX: CGFloat
    let cameraX: CGFloat
    let mugX: CGFloat
    let softboxX: CGFloat
    let plantX: CGFloat?
    let stoolX: CGFloat?
    let tableX: CGFloat?
    let lampX: CGFloat?
    let album: NSRect
    let prev: NSRect
    let next: NSRect
    let list: NSRect
    let slots: Int
    let slotW: CGFloat

    var cx: CGFloat { backdrop.midX }
    /// Where the family walks in from: behind the screen.
    var entrance: CGFloat { screenX - 2 }
    /// The picture, at full size, in the bar.
    var picture: NSRect {
        NSRect(x: cx - PhotoPlan.pictureWidth / 2, y: PhotoPlan.pictureTop, width: PhotoPlan.pictureWidth, height: PhotoPlan.pictureHeight)
    }

    init(width w0: CGFloat) {
        let w = Self.clamped(w0)
        width = w
        let s0 = Self.backWidth
        let sw = min(400, max(236, ((w - s0) * 0.41).rounded()))
        studio = NSRect(x: s0, y: 0, width: sw, height: Self.height)
        var extra = sw - Self.coreStudio
        var x = s0 + Self.curtain
        if extra >= 64 {                                  // a corner of props: an olive tree and the stool with the prop basket
            plantX = x + 7
            stoolX = x + 21
            x += 30
            extra -= 30
        } else { plantX = nil; stoolX = nil }
        let bw = 112 + min(64, (extra * 0.55).rounded())
        extra -= bw - 112
        var table = false, lamp = false
        if extra >= 30 { extra -= 15; table = true }      // a side table with the coffee tray and a rose
        if extra >= 24 { extra -= 14; lamp = true }       // and a standing lamp
        let gap = max(0, extra / 3.5)
        umbrellaX = x + 12
        x += 22 + gap * 0.5
        screenX = x + 6
        x += 12 + gap * 0.5
        backdrop = NSRect(x: x, y: 0, width: bw, height: Self.height)
        x += bw
        digitX = x + 12 + gap * 0.5
        x += 24 + gap
        cameraX = x + 9
        x += 22 + gap * 0.5
        mugX = x + 6
        x += 16 + gap * 0.5
        softboxX = x + 6
        x += 14
        if table { tableX = x + 7.5; x += 15 } else { tableX = nil }
        if lamp { lampX = x + 6; x += 14 } else { lampX = nil }
        let a0 = s0 + sw
        album = NSRect(x: a0, y: 0, width: w - a0, height: Self.height)
        prev = NSRect(x: a0 + 2, y: 0, width: Self.arrowWidth, height: Self.height)
        next = NSRect(x: w - 2 - Self.arrowWidth, y: 0, width: Self.arrowWidth, height: Self.height)
        list = NSRect(x: prev.maxX + 2, y: 0, width: max(Self.minSlot, next.minX - 2 - prev.maxX - 2), height: Self.height)
        slots = max(1, Int(list.width / Self.minSlot))
        slotW = list.width / CGFloat(slots)
    }

    /// The photo line: it sags a little in the middle.
    func stringY(_ x: CGFloat) -> CGFloat {
        let half = list.width / 2 + 4
        let u = min(1, abs(x - list.midX) / half)
        return 2.6 + sag * (1 - u * u)
    }
    var sag: CGFloat { min(2.0, 0.8 + list.width * 0.0025) }
}

// MARK: - The family's own clock: it stops while nothing moves

/// Time that stands still while the scene is still, so the family picks up exactly where it froze (no jump in a breath
/// or a glance when they come alive again).
struct PhotoStillClock {
    private(set) var stoppedAt: Double?
    private var lost: Double = 0

    mutating func stop(at t: Double) { if stoppedAt == nil { stoppedAt = t } }
    mutating func go(at t: Double) { if let s = stoppedAt { lost += max(0, t - s); stoppedAt = nil } }
    /// Moves the family's time on by d (to step past a blink before freezing).
    mutating func skip(_ d: Double) { lost -= d }
    func live(_ t: Double) -> Double { t - lost - (stoppedAt.map { max(0, t - $0) } ?? 0) }
    var isStopped: Bool { stoppedAt != nil }
}

/// One of the family on the floor: walking from `from` to `to` (relative to the set's middle), then standing facing.
struct PhotoActor {
    var from: CGFloat
    var to: CGFloat
    var start: Double = 0
    var length: Double = 0
    var facing: CGFloat = 1
    /// Not drawn before this (still behind the screen, waiting to come out).
    var appears = -Double.infinity

    func x(at t: Double) -> CGFloat {
        guard length > 0 else { return to }
        let u = CGFloat(min(max((t - start) / length, 0), 1))
        return from + (to - from) * u
    }
    func walking(at t: Double) -> Bool { length > 0 && t >= start && t < start + length && abs(to - from) > 0.3 }
    var arrives: Double { start + length }
    var heading: CGFloat { to >= from ? 1 : -1 }
}

enum PhotoEvent: Equatable {
    case gathered
    case digit(Int)
    case shutter(FamilyPhoto)
    case landed
}

enum PhotoAction: Equatable {
    case none, exit, photo, close
    case page(Int)
    case view(Int)
}

/// The instant photo's frame, in picture units (x the scale it is shown at).
enum PhotoCard {
    static let border: CGFloat = 1.75
    static let chin: CGFloat = 5.4
    /// The photo held up, and the photo on the line.
    static let bigK: CGFloat = 0.817
    static let albumK: CGFloat = 0.614
    static func size(_ k: CGFloat, frame e: CGFloat = 1) -> CGSize {
        CGSize(width: (PhotoPlan.pictureWidth + 2 * border * e) * k, height: (PhotoPlan.pictureHeight + (border + chin) * e) * k)
    }
}

// MARK: - The timeline

final class PhotoStudio {

    enum Phase: Equatable { case closed, gathering(Double), idle, countdown(Double), developing(Double) }
    enum Zone: Equatable { case back, studio, prev, next, card(Int), line }

    /// A card: its middle, its scale (picture units to points), how much of its white frame there is, its turn.
    struct Card {
        var centre: CGPoint
        var k: CGFloat
        var frame: CGFloat
        var angle: CGFloat
    }
    /// A photo on the line: where its clothespin is and how it swings.
    struct Hang {
        var clip: CGPoint
        var angle: CGFloat
    }

    static let countdownLength = 3.0
    static let walkSpeed: CGFloat = 36
    static let hopLength = 0.24
    /// After the shutter everyone lets the pose go (under the photo).
    static let relaxAfter = 1.0
    static let freezeAt = 0.06
    static let growAt = 0.35, growLength = 0.5
    /// The line makes room at its front while the photo is held up, then it flies there.
    static let gapAt = 2.6, gapLength = 0.75
    static let flyAt = 3.2, flyLength = 0.9
    static var landAt: Double { flyAt + flyLength }
    /// One or two of them react as the photo leaves.
    static let reactAt = 3.25
    static let viewOpenLength = 0.42, viewCloseLength = 0.36
    static let captionLength = 0.6
    /// The family stays alive this long after anything happens, then holds still (no frames at all).
    static let afterglow = 2.6

    private(set) var phase: Phase = .closed
    /// What hangs on the line, newest first.
    private(set) var album: [FamilyPhoto] = []
    /// The photo being taken (and, since, where everyone stands).
    private(set) var plan: PhotoPlan?
    /// Taken, not on the line yet.
    private(set) var pending: FamilyPhoto?
    private(set) var layout = PhotoLayout(width: 988)
    private(set) var clock = PhotoStillClock()
    private(set) var actors: [FamilyMember: PhotoActor] = [:]
    private(set) var zOrder: [FamilyMember] = FamilyMember.byHeight
    private var poseAt: [FamilyMember: Double] = [:]
    private var reactions: [FamilyMember: (pose: FamilyPose, start: Double, t0: Double, length: Double)] = [:]
    private var hops: [FamilyMember: [Double]] = [:]
    private(set) var liveUntil = -Double.infinity
    private var ticked = 0
    private var reacted = false
    private var idleSeed = 1
    // the line
    private(set) var offset: CGFloat = 0
    private var slide: (from: CGFloat, to: CGFloat, start: Double, length: Double)?
    private(set) var dragOffset: CGFloat?
    private var dragVelocity: CGFloat = 0
    private var gapStart: Double?
    private(set) var swing: CGFloat = 0
    private var swingSpeed: CGFloat = 0
    private var swingT: Double?
    private(set) var landedAt = -Double.infinity
    // a photo held up
    private(set) var viewing: (index: Int, at: Double)?
    private(set) var closing: (index: Int, at: Double)?
    private var plans: [Int: PhotoPlan] = [:]
    /// The wall clock, for the date written on a photo (the view's).
    var date: () -> Date = { Date() }
    private(set) var photosTaken = 0

    func plan(for seed: Int) -> PhotoPlan {
        if let p = plans[seed] { return p }
        let p = PhotoPlan(seed: seed)
        if plans.count > 80 { plans.removeAll() }
        plans[seed] = p
        return p
    }

    func setWidth(_ w: CGFloat) {
        guard PhotoLayout.clamped(w) != layout.width else { return }
        layout = PhotoLayout(width: w)
        offset = min(offset, maxOffset)
    }

    // MARK: Open, pause

    /// The view is on the bar for the first time: the album from what was saved (oldest first), and the family walks in.
    func open(_ saved: [FamilyPhoto], seed: Int, at t: Double) {
        album = saved.reversed()
        offset = 0
        idleSeed = seed
        var r = PhotoRandom(seed: seed)
        let order = r.shuffled(FamilyMember.allCases)
        var xs: [CGFloat] = []
        for i in 0..<5 { xs.append((CGFloat(i) - 2) * 15 + r.cg(-0.8, 0.8)) }
        zOrder = order
        let entrance = layout.entrance - layout.cx
        // the one going furthest comes in first, so nobody walks through anybody
        let byFar = order.indices.sorted { xs[$0] > xs[$1] }
        for (k, i) in byFar.enumerated() {
            let start = t + 0.2 + 0.45 * Double(k)
            actors[order[i]] = PhotoActor(from: entrance, to: xs[i], start: start,
                                          length: Double((xs[i] - entrance) / Self.walkSpeed), facing: 1, appears: start)
        }
        phase = .gathering(t)
        wake(at: t)
    }

    /// Off the bar: whatever was under way finishes at once (a photo already taken goes on the line; a countdown is
    /// called off), and everything holds still.
    func pause(at t: Double) {
        switch phase {
        case .gathering, .countdown:
            for (m, a) in actors { actors[m] = PhotoActor(from: a.to, to: a.to, facing: a.facing) }      // all in place
            poseAt = [:]
            if case .countdown = phase { plan = plan.map { $0 } }
            phase = .idle
        case .developing:
            land(at: t)
        default: break
        }
        if let d = dragOffset { dragOffset = nil; offset = min(max(d.rounded(), 0), maxOffset) }
        if let s = slide { offset = s.to; slide = nil }
        closing = nil
        if let v = viewing { viewing = (v.index, -1000) }
        reactions = [:]; hops = [:]
        gapStart = nil
        liveUntil = -.infinity
        landedAt = -.infinity
        swing = 0; swingSpeed = 0; swingT = nil
        dragVelocity = 0
        clock.stop(at: t)
        var tries = 0
        while blinking(at: t) && tries < 12 { clock.skip(0.05); tries += 1 }
    }

    private func wake(at t: Double) {
        clock.go(at: t)
        liveUntil = max(liveUntil, t + Self.afterglow)
    }

    // MARK: The photo

    /// The self-timer: everyone to their place for this seed's photo; the shutter 3 s later. False if it is busy.
    @discardableResult
    func startCountdown(seed: Int, at t: Double) -> Bool {
        switch phase { case .idle, .gathering: break; default: return false }
        viewing = nil; closing = nil
        let p = plan(for: seed)
        plan = p
        var r = PhotoRandom(seed: seed ^ 0x51ED)
        reactions = [:]; hops = [:]
        // everyone to their place in the picture, a little staggered, there by 1.75 s at the latest
        for m in FamilyMember.allCases {
            let target = p.spot(m)
            let from = actors[m]?.x(at: t) ?? target.x
            let hidden = t < (actors[m]?.appears ?? -.infinity)
            let delay = r.range(0.05, 0.45)
            let dist = abs(target.x - from)
            var length = Double(dist / Self.walkSpeed)
            if delay + length > 1.75 { length = max(0.2, 1.75 - delay) }
            actors[m] = PhotoActor(from: from, to: target.x, start: t + delay, length: dist > 0.3 ? length : 0, facing: target.facing,
                                   appears: hidden ? t + delay : -.infinity)
        }
        // the poses come one by one as the 1 comes up, each group together, with a little hop into them
        var at: [FamilyMember: Double] = [:]
        for (k, m) in r.shuffled(FamilyMember.allCases).enumerated() {
            at[m] = max(actors[m]!.arrives + 0.1, t + 1.85 + 0.16 * Double(k))
        }
        for g in p.groups {
            let latest = g.members.map { at[$0]! }.max()!
            for m in g.members { at[m] = latest }
        }
        poseAt = at
        let relax = t + Self.countdownLength + Self.relaxAfter
        for (m, s) in at { hops[m] = [s, relax] }
        zOrder = p.groups.flatMap { $0.members }
        ticked = 0
        reacted = false
        phase = .countdown(t)
        wake(at: t)
        return true
    }

    private func land(at t: Double) {
        if let p = pending {
            album.insert(p, at: 0)
            if album.count > FamilyPhotoAlbum.limit { album.removeLast(album.count - FamilyPhotoAlbum.limit) }
            photosTaken += 1
        }
        pending = nil
        gapStart = nil
        slide = nil
        offset = 0
        phase = .idle
        landedAt = t
        liveUntil = max(liveUntil, t + Self.afterglow)
    }

    private func react(at time: Double, now t: Double) {
        guard let p = plan else { return }
        var r = PhotoRandom(seed: p.seed ^ 0x7EAC7)
        let lt = clock.live(t) - (t - time)
        for m in r.shuffled(FamilyMember.allCases).prefix(1 + r.int(2)) {
            let pick: FamilyPose = r.pick([.signature, .signature, .cheer, .laugh])
            let pose = pick == .signature ? m.signature : pick
            let length = Self.reactionLength(pose)
            reactions[m] = (pose, lt, Self.reactionStart(m, pose), length)
            hops[m, default: []].append(contentsOf: [time, time + length])
        }
    }

    /// Where a gesture starts from its beginning (the hand near where it hangs).
    static func reactionStart(_ m: FamilyMember, _ pose: FamilyPose) -> Double {
        switch pose {
        case .hairFlip: return 2.4 - PhotoPlan.phase(m) * 0.1
        case .fixHair:  return 2.6 - PhotoPlan.phase(m) * 0.1
        default:        return 0.4
        }
    }
    static func reactionLength(_ pose: FamilyPose) -> Double {
        switch pose {
        case .hairFlip: return 2.4
        case .fixHair:  return 2.6
        case .wave:     return 1.9
        case .flex:     return 2.8
        default:        return 1.8
        }
    }

    // MARK: Time

    /// Moves to t: the countdown ticks, the shutter fires, the photo lands; a slide finishes; the line swings. Returns
    /// what happened (the view turns it into haptics, the saved album, the log).
    func advance(to t: Double) -> [PhotoEvent] {
        var ev: [PhotoEvent] = []
        for _ in 0..<6 {
            var changed = false
            switch phase {
            case .gathering(let s):
                let end = actors.values.map(\.arrives).max() ?? s
                if t >= end + 0.15 {
                    phase = .idle
                    // one of them waves at the camera
                    var r = PhotoRandom(seed: idleSeed ^ 0x3A7E)
                    let m = r.pick(FamilyMember.allCases)
                    let at = end + 0.15
                    reactions[m] = (.wave, clock.live(t) - (t - at), 0.3, 1.9)
                    hops[m, default: []].append(contentsOf: [at, at + 1.9])
                    liveUntil = max(liveUntil, at + Self.afterglow)
                    ev.append(.gathered)
                    changed = true
                }
            case .countdown(let s):
                let due = min(3, Int(max(0, t - s).rounded(.down)) + 1)
                while ticked < due { ticked += 1; ev.append(.digit(4 - ticked)) }
                if t >= s + Self.countdownLength, let p = plan {
                    let shot = FamilyPhoto(seed: p.seed, date: Date(timeIntervalSince1970: date().timeIntervalSince1970.rounded()))
                    pending = shot
                    phase = .developing(s + Self.countdownLength)
                    ev.append(.shutter(shot))
                    changed = true
                }
            case .developing(let f):
                if gapStart == nil && t >= f + Self.gapAt {
                    gapStart = f + Self.gapAt
                    let cur = stripOffset(at: f + Self.gapAt)
                    if cur > 0.001 { slide = (cur, 0, f + Self.gapAt, Self.gapLength); offset = 0 }
                }
                if !reacted && t >= f + Self.reactAt { reacted = true; react(at: f + Self.reactAt, now: t) }
                if t >= f + Self.landAt { land(at: f + Self.landAt); ev.append(.landed); changed = true }
            default: break
            }
            if !changed { break }
        }
        if let s = slide, t >= s.start + s.length { offset = s.to; slide = nil }
        if let c = closing, t >= c.at + Self.viewCloseLength { closing = nil }
        stepSwing(to: t)
        // hold still only between blinks
        if !isAnimating(at: t) {
            if blinking(at: t) { liveUntil = t + 0.04 } else { clock.stop(at: t) }
        }
        return ev
    }

    /// Anything moving at t (the view runs its 60 fps clock only then).
    func isAnimating(at t: Double) -> Bool { busy(at: t) != nil }

    /// What is moving at t, if anything (the preview prints it when something keeps the clock running).
    func busy(at t: Double) -> String? {
        switch phase {
        case .gathering: return "gathering"
        case .countdown: return "countdown"
        case .developing: return "developing"
        case .closed: return nil
        case .idle: break
        }
        if t < liveUntil { return "alive" }
        if dragOffset != nil { return "dragged" }
        if let s = slide, t < s.start + s.length { return "sliding" }
        if let v = viewing, t < v.at + Self.viewOpenLength + 0.3 + Self.captionLength { return "holding up" }
        if let c = closing, t < c.at + Self.viewCloseLength { return "putting back" }
        if t - landedAt < 1.5 { return "landed" }
        if swinging { return "swinging" }
        if actors.values.contains(where: { t < $0.arrives }) { return "walking" }
        for hs in hops.values { for h in hs where t >= h - 0.001 && t < h + Self.hopLength { return "hopping" } }
        let lt = clock.live(t)
        if reactions.values.contains(where: { lt < $0.start + $0.length }) { return "reacting" }
        return nil
    }

    /// Someone's eyelids are moving (the scene never freezes on that).
    func blinking(at t: Double) -> Bool {
        guard !actors.isEmpty else { return false }
        let lt = clock.live(t)
        return FamilyMember.allCases.contains { FamilyArt.blink($0, t: lt) > 0 }
    }

    // MARK: The line

    var maxOffset: CGFloat { CGFloat(max(0, album.count - layout.slots)) }

    func stripOffset(at t: Double) -> CGFloat {
        if let d = dragOffset { return d }
        if let s = slide {
            let u = CGFloat(min(max((t - s.start) / s.length, 0), 1))
            return s.from + (s.to - s.from) * PhotoArt.ease(u)
        }
        return offset
    }

    /// 0 ... 1: the room opening at the front of the line for the photo coming in.
    func gap(at t: Double) -> CGFloat {
        guard let g = gapStart else { return 0 }
        return PhotoArt.ease(CGFloat((t - g) / Self.gapLength))
    }

    /// Where photo i hangs, in slots from the left end (fractional while the line moves).
    func slot(of i: Int, at t: Double) -> CGFloat { CGFloat(i) - stripOffset(at: t) + gap(at: t) }

    func hang(slot s: CGFloat, index i: Int, seed: Int, at t: Double) -> Hang {
        let x = layout.list.minX + layout.slotW * (s + 0.5)
        var a = Self.restAngle(seed) + swing
        if i == 0 {
            let age = t - landedAt
            if age >= 0 && age < 1.5 { a += 0.11 * CGFloat(exp(-age / 0.42) * sin(age * 13)) }
        }
        return Hang(clip: CGPoint(x: x, y: layout.stringY(x)), angle: a)
    }

    /// Each photo hangs a little crooked, its own way.
    static func restAngle(_ seed: Int) -> CGFloat { CGFloat((abs(seed) % 7) - 3) * 0.011 }

    /// A photo hanging from its clothespin: its middle (turned about the clip).
    func hangingCard(_ h: Hang) -> Card {
        let k = PhotoCard.albumK
        let d = 0.9 + PhotoCard.size(k).height / 2
        return Card(centre: CGPoint(x: h.clip.x - d * sin(h.angle), y: h.clip.y + d * cos(h.angle)), k: k, frame: 1, angle: h.angle)
    }

    /// The empty clothespin waiting at the front for the photo coming in.
    func incomingHang(at t: Double) -> Hang? {
        guard gapStart != nil || pending != nil, case .developing = phase else { return nil }
        let h = hang(slot: gap(at: t) - 1 - stripOffset(at: t), index: -1, seed: pending?.seed ?? 0, at: t)
        return Hang(clip: h.clip, angle: 0)
    }

    private func stripVelocity(at t: Double) -> CGFloat {
        if dragOffset != nil { return dragVelocity }
        let h = 1.0 / 120
        let a = gap(at: t) - stripOffset(at: t), b = gap(at: t - h) - stripOffset(at: t - h)
        return (a - b) / CGFloat(h) * layout.slotW
    }

    private var swinging: Bool { abs(swing) > 0.004 || abs(swingSpeed) > 0.04 }

    /// The photos swing on their pins when the line moves: a spring toward a lean against the motion, a little damped.
    private func stepSwing(to t: Double) {
        guard let last = swingT else { swingT = t; return }
        swingT = t
        let dt = t - last
        guard dt > 0 else { return }
        if dt > 0.25 { swing = 0; swingSpeed = 0; return }
        let target = min(0.22, max(-0.22, stripVelocity(at: t) * 0.00055))
        let w: CGFloat = 8.5, z: CGFloat = 0.32
        let n = max(1, Int((dt * 240).rounded(.up)))
        let h = CGFloat(dt) / CGFloat(n)
        for _ in 0..<n {
            let acc = -w * w * (swing - target) - 2 * z * w * swingSpeed
            swingSpeed += acc * h
            swing += swingSpeed * h
        }
        if !swinging && abs(target) < 0.004 { swing = 0; swingSpeed = 0 }
    }

    /// ‹ (-1, newer) or › (+1, older): a page along the line. False when there is nothing that way.
    @discardableResult
    func page(_ dir: Int, at t: Double) -> Bool {
        let step = CGFloat(max(1, layout.slots - 1))
        let cur = stripOffset(at: t)
        let base = dragOffset.map { $0.rounded() } ?? offset          // from where it is going, if it is moving
        let target = min(max(base + CGFloat(dir) * step, 0), maxOffset)
        guard abs(target - base) > 0.01 || abs(target - cur) > 0.01 else { return false }
        slide = (cur, target, t, 0.42)
        offset = target
        dragOffset = nil
        wake(at: t)
        return true
    }

    func canDrag(at x: CGFloat, t: Double) -> Bool {
        if case .developing = phase { return false }
        switch zone(at: x, t: t) { case .card, .line: return !album.isEmpty; default: return false }
    }
    func beginDrag(at t: Double) {
        dragOffset = stripOffset(at: t)
        slide = nil
        dragVelocity = 0
        wake(at: t)
    }
    /// The finger has moved the line to `raw` (in slots); past either end it gives only a little.
    func drag(to raw: CGFloat, velocity: CGFloat, at t: Double) {
        guard dragOffset != nil else { return }
        let hi = maxOffset
        var o = raw
        if o < 0 { o *= 0.35 } else if o > hi { o = hi + (o - hi) * 0.35 }
        dragOffset = o
        dragVelocity = velocity
        stepSwing(to: t)
    }
    /// Let go: it carries on a little with the finger's speed and settles on a photo.
    func endDrag(at t: Double) {
        guard let cur = dragOffset else { return }
        let projected = cur - dragVelocity / layout.slotW * 0.18
        let target = min(max(projected.rounded(), 0), maxOffset)
        dragOffset = nil
        slide = (cur, target, t, 0.28 + 0.06 * Double(min(4, abs(target - cur))))
        offset = target
        dragVelocity = 0
        wake(at: t)
    }

    // MARK: Taps

    func zone(at x: CGFloat, t: Double) -> Zone {
        let L = layout
        if x < PhotoLayout.backWidth { return .back }
        if x < L.album.minX { return .studio }
        if x < L.prev.maxX + 1 { return .prev }
        if x >= L.next.minX - 1 { return .next }
        let s = (x - L.list.minX) / L.slotW - 0.5
        var best: (i: Int, d: CGFloat)?
        for i in album.indices {
            let d = abs(slot(of: i, at: t) - s) * L.slotW
            if d <= L.slotW * 0.5 + 0.5, best == nil || d < best!.d { best = (i, d) }
        }
        if let b = best { return .card(b.i) }
        return .line
    }

    func tap(at x: CGFloat, t: Double) -> PhotoAction {
        let z = zone(at: x, t: t)
        switch z {
        case .back:
            return .exit
        case .studio:
            if viewing != nil { closeView(at: t); return .close }
            switch phase { case .idle, .gathering: return .photo; default: return .none }
        case .prev, .next:
            if case .developing = phase { return .none }
            if viewing != nil { closeView(at: t) }
            return page(z == .next ? 1 : -1, at: t) ? .page(Int(offset.rounded())) : .none
        case .card(let i):
            switch phase { case .developing, .countdown: return .none; default: break }
            if viewing?.index == i { closeView(at: t); return .close }
            closing = nil
            viewing = (i, t)
            wake(at: t)
            return .view(i)
        case .line:
            if viewing != nil { closeView(at: t); return .close }
            return .none
        }
    }

    func closeView(at t: Double) {
        guard let v = viewing else { return }
        closing = (v.index, t)
        viewing = nil
        wake(at: t)
    }

    /// The photo lifted off the line (held up, or on its way back).
    var liftedIndex: Int? { viewing?.index ?? closing?.index }

    // MARK: What is shown

    var bigCentre: CGPoint { CGPoint(x: layout.cx, y: 15) }
    var pictureCentre: CGPoint { CGPoint(x: layout.cx, y: PhotoPlan.pictureTop + PhotoPlan.pictureHeight / 2) }

    /// The photo just taken: frozen in place, its frame growing, held up with its caption, then flying to the line.
    func freshCard(at t: Double) -> (card: Card, scrim: CGFloat, caption: CGFloat, develop: CGFloat)? {
        guard case .developing(let f) = phase, t >= f + Self.freezeAt else { return nil }
        let d = t - f
        let big = bigCentre, pic = pictureCentre
        let rest: CGFloat = -0.022
        var card: Card
        if d < Self.growAt {
            card = Card(centre: pic, k: 1, frame: 0, angle: 0)
        } else if d < Self.growAt + Self.growLength {
            let u = PhotoArt.ease(CGFloat((d - Self.growAt) / Self.growLength))
            card = Card(centre: PhotoArt.mix(pic, big, u), k: 1 + (PhotoCard.bigK - 1) * u, frame: u, angle: rest * u)
        } else if d < Self.flyAt {
            card = Card(centre: big, k: PhotoCard.bigK, frame: 1, angle: rest)
        } else {
            let u = PhotoArt.ease(CGFloat((d - Self.flyAt) / Self.flyLength))
            let to = incomingHang(at: t).map { hangingCard(Hang(clip: $0.clip, angle: Self.restAngle(pending?.seed ?? 0))) }
                ?? Card(centre: big, k: PhotoCard.albumK, frame: 1, angle: 0)
            var c = PhotoArt.mix(big, to.centre, u)
            c.y -= 4 * sin(.pi * u)
            card = Card(centre: c, k: PhotoCard.bigK + (PhotoCard.albumK - PhotoCard.bigK) * u, frame: 1,
                        angle: rest + (to.angle - rest) * u + 0.16 * sin(.pi * u))
        }
        let scrim: CGFloat = d < Self.flyAt ? 0.55 * PhotoArt.ease(CGFloat((d - 0.3) / 0.4)) : 0.55 * (1 - PhotoArt.ease(CGFloat((d - Self.flyAt) / 0.45)))
        let caption: CGFloat = d < Self.flyAt ? min(1, max(0, CGFloat((d - 0.9) / Self.captionLength)))
            : max(0, 1 - CGFloat((d - Self.flyAt) / 0.25))
        let develop = min(1, max(0, CGFloat((d - 0.1) / 0.4)))
        return (card, scrim, caption, develop)
    }

    /// A photo from the album held up big (or going back to its pin).
    func viewCard(at t: Double) -> (index: Int, card: Card, scrim: CGFloat, caption: CGFloat)? {
        let index: Int, u: CGFloat, caption: CGFloat
        if let v = viewing {
            index = v.index
            u = PhotoArt.ease(CGFloat((t - v.at) / Self.viewOpenLength))
            caption = min(1, max(0, CGFloat((t - v.at - 0.3) / Self.captionLength)))
        } else if let c = closing {
            index = c.index
            u = 1 - PhotoArt.ease(CGFloat((t - c.at) / Self.viewCloseLength))
            caption = 0
        } else { return nil }
        guard album.indices.contains(index) else { return nil }
        let from = hangingCard(hang(slot: slot(of: index, at: t), index: index, seed: album[index].seed, at: t))
        var c = PhotoArt.mix(from.centre, bigCentre, u)
        c.y -= 3 * sin(.pi * u)
        let card = Card(centre: c, k: from.k + (PhotoCard.bigK - from.k) * u, frame: 1, angle: from.angle + (-0.02 - from.angle) * u)
        return (index, card, 0.55 * u, caption)
    }

    /// The x the photo held up hides completely (nobody behind it needs drawing).
    func coverSpan(at t: Double) -> ClosedRange<CGFloat>? {
        let cx = layout.cx
        if case .developing(let f) = phase {
            let d = t - f
            if d >= Self.freezeAt && d < Self.growAt { return (cx - PhotoPlan.pictureWidth / 2)...(cx + PhotoPlan.pictureWidth / 2) }
            if d >= Self.growAt + Self.growLength && d < Self.flyAt {
                let h = PhotoCard.size(PhotoCard.bigK).width / 2 - 1.2
                return (cx - h)...(cx + h)
            }
            return nil
        }
        if let v = viewing, t >= v.at + Self.viewOpenLength {
            let h = PhotoCard.size(PhotoCard.bigK).width / 2 - 1.2
            return (cx - h)...(cx + h)
        }
        return nil
    }

    /// Everyone, back to front: in their photo pose from their moment until they relax, otherwise walking, standing or
    /// reacting on the family's own clock.
    func figures(at t: Double) -> [PhotoDrawable] {
        guard phase != .closed, !actors.isEmpty else { return [] }
        let lt = clock.live(t)
        var shutterAt: Double?
        switch phase {
        case .countdown(let s): shutterAt = s + Self.countdownLength
        case .developing(let f): shutterAt = f
        default: break
        }
        if let p = plan, let sh = shutterAt {
            var posing = Set<Int>()
            var groupAt: [Int: Double] = [:]
            for (i, g) in p.groups.enumerated() {
                let at = g.members.map { poseAt[$0] ?? .infinity }.max() ?? .infinity
                groupAt[i] = at
                if t >= at && t < sh + Self.relaxAfter { posing.insert(i) }
            }
            if !posing.isEmpty {
                var extra: [FamilyMember: CGFloat] = [:]
                for m in FamilyMember.allCases { extra[m] = hopLift(m, at: t) }
                let posed = p.posed(centre: layout.cx, dt: t - sh, only: posing, lift: extra)
                var out: [PhotoDrawable] = []
                if case .bench(let a, let b, _)? = posed.bench {
                    // it pops in under the first one to sit
                    let seatedAt = p.groups.indices.filter { posing.contains($0) }.compactMap { i -> Double? in
                        if case .one(let s) = p.groups[i], s.seated == true { return groupAt[i] }
                        return nil
                    }.min() ?? t
                    out.append(.bench(x0: a, x1: b, pop: PhotoArt.ease(CGFloat((t - seatedAt) / 0.18))))
                }
                for (i, g) in p.groups.enumerated() {
                    if let d = posed.groups[i] { out.append(d) } else {
                        for m in g.members { if let p = individual(m, t, lt) { out.append(.person(p)) } }
                    }
                }
                return out
            }
        }
        return zOrder.compactMap { m in individual(m, t, lt).map { PhotoDrawable.person($0) } }
    }

    private func individual(_ m: FamilyMember, _ t: Double, _ lt: Double) -> PhotoPerson? {
        guard let a = actors[m], t >= a.appears else { return nil }
        let walking = a.walking(at: t)
        var p = PhotoPerson(member: m, pose: .stand, x: layout.cx + a.x(at: t), t: lt, facing: walking ? a.heading : a.facing)
        if walking { p.pose = .walk } else if let r = reactions[m], lt >= r.start, lt < r.start + r.length {
            p.pose = r.pose
            p.t = r.t0 + (lt - r.start)
        }
        p.lift = hopLift(m, at: t)
        return p
    }

    func hopLift(_ m: FamilyMember, at t: Double) -> CGFloat {
        var l: CGFloat = 0
        for h in hops[m] ?? [] where t >= h && t < h + Self.hopLength {
            l = max(l, 1.0 * sin(.pi * CGFloat((t - h) / Self.hopLength)))
        }
        return l
    }

    func countdown(at t: Double) -> (digit: Int, pop: CGFloat, ring: CGFloat)? {
        guard case .countdown(let s) = phase else { return nil }
        let a = max(0, t - s)
        let i = min(2, Int(a.rounded(.down)))
        let u = CGFloat(a - Double(i))
        return (3 - i, PhotoArt.ease(u / 0.16), min(1, u))
    }

    /// The self-timer's red light: slow on the 3, faster on the 2, a flutter on the 1.
    func led(at t: Double) -> CGFloat {
        guard case .countdown(let s) = phase else { return 0 }
        let a = max(0, t - s)
        let period = a < 1 ? 0.5 : (a < 2 ? 0.25 : 0.125)
        return (a / period).truncatingRemainder(dividingBy: 1) < 0.5 ? 1 : 0.15
    }

    /// Seconds since the shutter, while the flash and its afterimages last.
    func flashAge(at t: Double) -> Double? {
        guard case .developing(let f) = phase, t >= f, t - f < 1.6 else { return nil }
        return t - f
    }

    /// The mug, the photographer: happy by its camera, hopping when it sets the timer, excited through the countdown,
    /// squinting at its own flash, hopping again when the photo is up on the line.
    func mugPose(at t: Double) -> MascotPose {
        var p = MascotPose()
        p.outfit = Wardrobe.current
        p.headphones = Wardrobe.headphones
        p.mood = .happy
        p.look = -0.75
        func hop(_ start: Double, _ length: Double, _ height: CGFloat) {
            let a = t - start
            guard a >= 0 && a < length else { return }
            let u = CGFloat(a / length)
            p.lift = max(p.lift, height * sin(.pi * u))
            p.squash = u < 0.2 ? 0.25 * (1 - u / 0.2) : -0.1 * sin(.pi * u)
        }
        switch phase {
        case .countdown(let s):
            p.mood = .excited; p.look = -1
            hop(s, 0.36, 2.4)
        case .developing(let f):
            p.mood = t - f < 0.8 ? .squint : .excited
            p.look = -1
        default: break
        }
        hop(landedAt, 0.42, 2.0)
        return p
    }
}

// MARK: - The drawing

enum PhotoArt {

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
    static func ease(_ x: CGFloat) -> CGFloat { let k = min(1, max(0, x)); return k * k * (3 - 2 * k) }
    static func mix(_ a: CGPoint, _ b: CGPoint, _ k: CGFloat) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k) }
    private static func P(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }

    private static let space = CGColorSpaceCreateDeviceRGB()
    static func gradient(_ colors: [NSColor], _ locs: [CGFloat]) -> CGGradient {
        CGGradient(colorsSpace: space, colors: colors.map(\.cgColor) as CFArray, locations: locs)!
    }
    /// A path filled with a top-to-bottom gradient.
    static func vfill(_ path: NSBezierPath, _ top: NSColor, _ bottom: NSColor) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let b = path.bounds
        g.saveGState(); path.addClip()
        g.drawLinearGradient(gradient([top, bottom], [0, 1]), start: CGPoint(x: 0, y: b.minY), end: CGPoint(x: 0, y: b.maxY), options: [])
        g.restoreGState()
    }
    static func hfill(_ path: NSBezierPath, _ left: NSColor, _ right: NSColor) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let b = path.bounds
        g.saveGState(); path.addClip()
        g.drawLinearGradient(gradient([left, right], [0, 1]), start: CGPoint(x: b.minX, y: 0), end: CGPoint(x: b.maxX, y: 0), options: [])
        g.restoreGState()
    }
    static func glow(_ c: CGPoint, _ r: CGFloat, _ color: NSColor, _ alpha: CGFloat) {
        guard alpha > 0.002, let g = NSGraphicsContext.current?.cgContext else { return }
        g.drawRadialGradient(gradient([color.withAlphaComponent(alpha), color.withAlphaComponent(0)], [0, 1]),
                             startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
    }
    private static func oval(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn: NSRect(x: c.x - rx, y: c.y - ry, width: 2 * rx, height: 2 * ry))
    }
    private static func stroke(_ p: NSBezierPath, _ c: NSColor, _ w: CGFloat) {
        c.setStroke(); p.lineWidth = w; p.lineCapStyle = .round; p.lineJoinStyle = .round; p.stroke()
    }
    private static func line(_ a: CGPoint, _ b: CGPoint, _ c: NSColor, _ w: CGFloat) {
        let p = NSBezierPath(); p.move(to: a); p.line(to: b); stroke(p, c, w)
    }

    static let ink = FamilyArt.ink
    // the room
    static let studioWallTop = rgb(0.10, 0.05, 0.14), studioWallLow = rgb(0.22, 0.10, 0.22)
    static let albumWallTop = rgb(0.20, 0.09, 0.17), albumWallLow = rgb(0.33, 0.15, 0.24)
    static let floorTopColor = rgb(0.62, 0.40, 0.24), floorLowColor = rgb(0.45, 0.27, 0.16)
    static let seamColor = rgb(0.28, 0.15, 0.08, 0.55)
    static let skirting = rgb(0.36, 0.20, 0.13)
    static let velvet = rgb(0.70, 0.12, 0.22), velvetDark = rgb(0.38, 0.04, 0.12)
    static let gold = rgb(1.0, 0.80, 0.36), goldDark = rgb(0.72, 0.50, 0.18)
    static let cream = rgb(1.0, 0.95, 0.86)
    static let pink = rgb(1.0, 0.42, 0.66)
    static let cardTop = rgb(1.0, 0.995, 0.98), cardLow = rgb(0.93, 0.92, 0.89)
    static let warmLight = rgb(1.0, 0.80, 0.46)

    // MARK: Caches

    /// The still room (walls, floor, the set, the lights, the camera, the album wall and its line), drawn once per width
    /// and pixel scale. FULL RESOLUTION: at a FIXED MINIMUM of 2 pixels a point, whatever the drawing context says (the
    /// real bar's can report 1x: that is what left v1.41.1's Two Cities pixelated); a window or a context asking for
    /// more gets more. Drawn back at exactly the points its pixels cover, with high-quality interpolation.
    private static var background: (width: CGFloat, scale: CGFloat, image: CGImage)?
    static let minimumCacheScale: CGFloat = 2
    static var cachedBackground: (width: CGFloat, scale: CGFloat, image: CGImage)? { background }
    /// Every photo is rendered once per size into a little image (>= 2x), then only ever drawn.
    private static var pictures: [String: (image: CGImage, scale: CGFloat)] = [:]
    static var cachedPictures: [(image: CGImage, scale: CGFloat)] { Array(pictures.values) }
    /// The carved screen the family walks out from behind: in front of them, so it is its own (mostly clear) layer.
    private static var foreground: (width: CGFloat, scale: CGFloat, image: CGImage)?
    static var cachedForeground: (width: CGFloat, scale: CGFloat, image: CGImage)? { foreground }
    /// The photos on the line, card and all, each pre-drawn once (>= 2x): a frame only turns and places them.
    private static var cards: [String: (image: CGImage, scale: CGFloat)] = [:]
    static var cachedCards: [(image: CGImage, scale: CGFloat)] { Array(cards.values) }
    static func dropCaches() { background = nil; foreground = nil; pictures.removeAll(); cards.removeAll() }

    /// Pixels a point for a cache: max(2, the window's backing scale, the context's own scale (up to 4)).
    static func cacheScale(for g: CGContext, backingScale: CGFloat) -> CGFloat {
        let m = g.userSpaceToDeviceSpaceTransform
        let context = min(4, (m.a * m.a + m.b * m.b).squareRoot())
        return max(minimumCacheScale, backingScale, context)
    }

    // MARK: A frame

    static func draw(_ s: PhotoStudio, at t: Double, today: Date, in b: NSRect, backingScale: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let L = s.layout
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: b.minX, y: b.minY)
        let scale = cacheScale(for: g, backingScale: backingScale)
        drawBackground(L, in: g, scale: scale)

        let flash = s.flashAge(at: t)
        if let d = flash, d < 0.5 { drawLightFlare(L, amount: 1 - CGFloat(d / 0.5)) }

        // the family (and the bench) inside the studio; a photo held up hides whoever is behind it
        let cover = s.coverSpan(at: t)
        g.saveGState()
        g.clip(to: CGRect(x: L.studio.minX, y: -20, width: L.studio.width - PhotoLayout.curtain, height: 60))
        for d in s.figures(at: t) {
            if let c = cover, c.contains(d.span.lowerBound), c.contains(d.span.upperBound) { continue }
            drawFigure(d)
        }
        g.restoreGState()

        MascotArt.draw(s.mugPose(at: t), feet: CGPoint(x: L.mugX, y: PhotoPlan.floor), height: 13.5)
        drawCameraLive(L, led: s.led(at: t), bulb: flash.map { max(0, 1 - CGFloat($0 / 0.25)) } ?? 0)
        if let c = s.countdown(at: t) { drawDigit(c.digit, pop: c.pop, ring: c.ring, at: CGPoint(x: L.digitX, y: 13.5)) }
        else if s.phase == .idle || { if case .gathering = s.phase { return true }; return false }() {
            drawShutterHint(at: CGPoint(x: L.digitX, y: 13.5))                    // where the 3, 2, 1 will be: tap for a photo
        }
        drawForeground(L, in: g, scale: scale)                                    // they walk out from behind the screen

        drawAlbum(s, at: t, scale: scale)
        drawArrow(L.prev, left: true, enabled: s.stripOffset(at: t) > 0.01 && !s.album.isEmpty)
        drawArrow(L.next, left: false, enabled: s.stripOffset(at: t) < s.maxOffset - 0.01)

        // a photo held up: the studio dims, the photo, its caption and date
        if let f = s.freshCard(at: t), let p = s.pending {
            let plan = s.plan(for: p.seed)
            dim(L, f.scrim)
            drawCard(plan, card: f.card, scale: scale, develop: f.develop)
            if f.caption > 0 {
                drawCaption(plan.caption, "Just now  ·  \(min(FamilyPhotoAlbum.limit, s.album.count + 1)) in the album", L: L, reveal: f.caption)
            }
        } else if let v = s.viewCard(at: t) {
            let photo = s.album[v.index]
            let plan = s.plan(for: photo.seed)
            dim(L, v.scrim)
            drawCard(plan, card: v.card, scale: scale)
            if v.caption > 0 {
                drawCaption(plan.caption, dateLine(photo.date, now: today) + "  ·  \(v.index + 1) of \(s.album.count)", L: L, reveal: v.caption)
            }
        }
        if let d = flash {
            drawFlash(d, L)
            drawAfterimages(d, L, seed: s.pending?.seed ?? s.album.first?.seed ?? 1)
        }
    }

    // MARK: The still room, cached

    private static func drawBackground(_ L: PhotoLayout, in g: CGContext, scale: CGFloat) {
        if background == nil || background!.width != L.width || abs(background!.scale - scale) > 0.01 {
            let size = CGSize(width: L.width, height: PhotoLayout.height)
            if let img = render(size, scale: scale, { drawRoom(L) }) { background = (L.width, scale, img) } else { drawRoom(L); return }
        }
        blit(background!.image, scale: background!.scale, at: .zero, in: g)
    }

    private static func drawForeground(_ L: PhotoLayout, in g: CGContext, scale: CGFloat) {
        let x0 = L.screenX - 8
        if foreground == nil || foreground!.width != L.width || abs(foreground!.scale - scale) > 0.01 {
            let size = CGSize(width: 16, height: PhotoLayout.height)
            if let img = render(size, scale: scale, { drawScreen(at: L.screenX - x0) }) { foreground = (L.width, scale, img) } else { drawScreen(at: L.screenX); return }
        }
        blit(foreground!.image, scale: foreground!.scale, at: CGPoint(x: x0, y: 0), in: g)
    }

    /// A cached image drawn back at exactly the points its pixels cover, its top-left at `o`, smoothly resampled.
    private static func blit(_ img: CGImage, scale s: CGFloat, at o: CGPoint, in g: CGContext) {
        let rect = CGRect(x: o.x, y: 0, width: CGFloat(img.width) / s, height: CGFloat(img.height) / s)
        g.saveGState()
        g.interpolationQuality = .high
        // an image drawn into a top-down space would come out upside down: flip about its own middle
        g.translateBy(x: 0, y: o.y + rect.height); g.scaleBy(x: 1, y: -1)
        g.draw(img, in: rect)
        g.restoreGState()
    }

    /// `size` points at `scale` pixels a point, drawn top-down, clear where nothing is drawn.
    private static func render(_ size: CGSize, scale: CGFloat, _ body: () -> Void) -> CGImage? {
        let pw = Int((size.width * scale).rounded(.up)), ph = Int((size.height * scale).rounded(.up))
        guard pw > 0, ph > 0, let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: 0, y: size.height); ctx.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        body()
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    /// Everything that never moves.
    static func drawRoom(_ L: PhotoLayout) {
        let w = L.width, ft = PhotoLayout.floorTop
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: w, height: PhotoLayout.height).fill()
        vfill(NSBezierPath(rect: NSRect(x: L.studio.minX, y: 0, width: L.studio.width, height: ft)), studioWallTop, studioWallLow)
        vfill(NSBezierPath(rect: NSRect(x: L.album.minX, y: 0, width: L.album.width, height: ft)), albumWallTop, albumWallLow)
        drawWallpaper(NSRect(x: L.album.minX, y: 0, width: L.album.width, height: ft))
        drawFloor(cx: L.cx, from: L.studio.minX, to: w)

        // the lights' warm pools on the floor and the wall
        glow(CGPoint(x: L.cx, y: 27), 70, warmLight, 0.10)
        if let x = L.plantX { drawOliveTree(at: x) }
        if let x = L.stoolX { drawPropStool(at: x) }
        drawUmbrella(at: L.umbrellaX)
        drawSet(cx: L.cx, half: L.backdrop.width / 2)
        drawSoftbox(at: L.softboxX)
        if let x = L.tableX { drawSideTable(at: x) }
        if let x = L.lampX { drawFloorLamp(at: x) }
        drawCamera(at: L.cameraX)
        drawCurtain(x: L.studio.minX, width: PhotoLayout.curtain, left: true)
        drawCurtain(x: L.studio.maxX - PhotoLayout.curtain, width: PhotoLayout.curtain, left: false)
        drawLine(L)
        GameMenuArt.drawBack(in: NSRect(x: 0, y: 0, width: PhotoLayout.backWidth, height: PhotoLayout.height))
    }

    private static func drawWallpaper(_ r: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState(); NSBezierPath(rect: r).addClip()
        // soft vertical bands and little gold eight-point stars, like an old Beirut salon
        let bands = NSBezierPath()
        var x = r.minX + 4.5
        while x < r.maxX { bands.append(NSBezierPath(rect: NSRect(x: x, y: r.minY, width: 4.5, height: r.height))); x += 9 }
        rgb(1, 1, 1, 0.025).setFill(); bands.fill()
        let stars = NSBezierPath()
        var row = 0
        var y = r.minY + 4.5
        while y < r.maxY - 1 {
            var sx = r.minX + (row % 2 == 0 ? 4.5 : 9)
            while sx < r.maxX {
                let c = CGPoint(x: sx, y: y), q: CGFloat = 1.1, k: CGFloat = 0.32
                stars.move(to: P(c.x, c.y - q)); stars.line(to: P(c.x + k, c.y - k)); stars.line(to: P(c.x + q, c.y))
                stars.line(to: P(c.x + k, c.y + k)); stars.line(to: P(c.x, c.y + q)); stars.line(to: P(c.x - k, c.y + k))
                stars.line(to: P(c.x - q, c.y)); stars.line(to: P(c.x - k, c.y - k)); stars.close()
                sx += 9
            }
            y += 7.5; row += 1
        }
        rgb(1.0, 0.82, 0.45, 0.13).setFill(); stars.fill()
        // a dado rail low on the wall
        rgb(0.45, 0.24, 0.20).setFill(); NSRect(x: r.minX, y: r.maxY - 3.2, width: r.width, height: 0.8).fill()
        rgb(1, 1, 1, 0.08).setFill(); NSRect(x: r.minX, y: r.maxY - 3.2, width: r.width, height: 0.25).fill()
        g.restoreGState()
    }

    /// Honey wood planks, two rows, the seams staggered (relative to the set's middle, so a photo has the same floor).
    static func drawFloor(cx: CGFloat, from x0: CGFloat, to x1: CGFloat) {
        let ft = PhotoLayout.floorTop, H = PhotoLayout.height
        vfill(NSBezierPath(rect: NSRect(x: x0, y: ft, width: x1 - x0, height: H - ft)), floorTopColor, floorLowColor)
        skirting.setFill(); NSRect(x: x0, y: ft - 0.7, width: x1 - x0, height: 1.0).fill()
        rgb(1, 1, 1, 0.10).setFill(); NSRect(x: x0, y: ft - 0.7, width: x1 - x0, height: 0.25).fill()
        let seam = NSBezierPath()
        let mid: CGFloat = 27.7
        seam.move(to: P(x0, mid)); seam.line(to: P(x1, mid))
        for (ri, (ya, yb)) in [(ft + 0.3, mid), (mid, H)].enumerated() {
            let off: CGFloat = ri == 0 ? 0 : 6.5
            var x = cx + off - ((cx + off - x0) / 13).rounded(.up) * 13
            while x <= x1 { if x >= x0 { seam.move(to: P(x, ya)); seam.line(to: P(x, yb)) }; x += 13 }
        }
        seamColor.setStroke(); seam.lineWidth = 0.35; seam.stroke()
        rgb(1, 0.9, 0.7, 0.10).setFill(); NSRect(x: x0, y: ft + 0.35, width: x1 - x0, height: 0.35).fill()
    }

    // MARK: The set: the painted backdrop and the rug (what every photo has behind it)

    /// `photo`: as a photo shows it (the painting fills the frame to its top: no crossbar).
    static func drawSet(cx: CGFloat, half: CGFloat, photo: Bool = false) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let top: CGFloat = photo ? PhotoPlan.pictureTop - 0.2 : 1.9, ft = PhotoLayout.floorTop
        let canvas = NSRect(x: cx - half, y: top, width: 2 * half, height: ft + 0.9 - top)
        g.saveGState()
        NSBezierPath(rect: canvas).addClip()
        drawPainting(cx: cx, half: half, top: top, bottom: canvas.maxY)
        // the canvas's own shading: darker at its edges and in the shadow of the bar
        g.drawLinearGradient(gradient([rgb(0, 0, 0, 0.38), rgb(0, 0, 0, 0)], [0, 1]), start: CGPoint(x: canvas.minX, y: 0), end: CGPoint(x: canvas.minX + 4, y: 0), options: [])
        g.drawLinearGradient(gradient([rgb(0, 0, 0, 0), rgb(0, 0, 0, 0.38)], [0, 1]), start: CGPoint(x: canvas.maxX - 4, y: 0), end: CGPoint(x: canvas.maxX, y: 0), options: [])
        if !photo { g.drawLinearGradient(gradient([rgb(0, 0, 0, 0.35), rgb(0, 0, 0, 0)], [0, 1]), start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: top + 1.6), options: []) }
        g.restoreGState()
        // where it meets the floor it curls forward a little
        let curl = NSBezierPath(roundedRect: NSRect(x: cx - half, y: ft - 0.2, width: 2 * half, height: 1.6), xRadius: 0.8, yRadius: 0.8)
        vfill(curl, rgb(0.86, 0.72, 0.64), rgb(0.66, 0.52, 0.46))
        rgb(0, 0, 0, 0.25).setFill(); NSRect(x: cx - half, y: ft + 1.4, width: 2 * half, height: 0.4).fill()
        if photo { drawRug(cx: cx); return }
        // the crossbar and its two stands
        for s in [CGFloat(-1), 1] {
            let x = cx + s * (half + 0.9)
            vfill(NSBezierPath(rect: NSRect(x: x - 0.45, y: 0.6, width: 0.9, height: PhotoPlan.floor - 0.6)), rgb(0.62, 0.60, 0.66), rgb(0.34, 0.32, 0.38))
            line(CGPoint(x: x, y: 27.2), CGPoint(x: x - 2.6, y: 29.5), rgb(0.40, 0.38, 0.44), 0.7)
            line(CGPoint(x: x, y: 27.2), CGPoint(x: x + 2.6, y: 29.5), rgb(0.40, 0.38, 0.44), 0.7)
        }
        let bar = NSBezierPath(roundedRect: NSRect(x: cx - half - 2.0, y: 0.8, width: 2 * half + 4.0, height: 1.2), xRadius: 0.6, yRadius: 0.6)
        vfill(bar, rgb(0.66, 0.64, 0.70), rgb(0.26, 0.24, 0.30))
        drawRug(cx: cx)
    }

    /// A sunset over Beirut's sea, painted: the sun behind the family's heads, Sannine with snow and a cedar on the left,
    /// Raouché's Pigeon Rocks on the right, the Corniche's railing along the bottom; on a wide set the Manara lighthouse
    /// and palms. Everything within 46 pt of the middle is the same on any set (that is what the photos show).
    private static func drawPainting(cx: CGFloat, half: CGFloat, top: CGFloat, bottom: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        func X(_ dx: CGFloat) -> CGFloat { cx + dx }
        let horizon: CGFloat = 17.2, seaBottom: CGFloat = 22.9
        // the sky
        g.drawLinearGradient(gradient([rgb(0.30, 0.18, 0.44), rgb(0.64, 0.30, 0.50), rgb(0.95, 0.52, 0.43), rgb(1.0, 0.79, 0.52)], [0, 0.42, 0.76, 1]),
                             start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: horizon), options: [.drawsAfterEndLocation])
        // the sun's glow, then the sun half sunk into the sea
        glow(CGPoint(x: X(0), y: horizon), 24, rgb(1.0, 0.86, 0.58), 0.75)
        g.saveGState()
        g.clip(to: CGRect(x: cx - half, y: top, width: 2 * half, height: horizon - top))
        rgb(1.0, 0.93, 0.68).setFill(); oval(CGPoint(x: X(0), y: horizon + 0.4), 5.4, 5.4).fill()
        g.restoreGState()
        // long thin clouds lit pink from below
        for (dx, y, w, h) in [(-30, 5.0, 24, 1.5), (15, 3.6, 30, 1.3), (-9, 9.3, 16, 1.1), (35, 10.4, 18, 1.1),
                              (64, 6.2, 22, 1.3), (-66, 8.4, 20, 1.2), (-52, 3.6, 16, 1.0)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            let r = NSRect(x: X(dx) - w / 2, y: y - h / 2, width: w, height: h)
            let c = NSBezierPath(roundedRect: r, xRadius: h / 2, yRadius: h / 2)
            vfill(c, rgb(0.86, 0.50, 0.62, 0.55), rgb(1.0, 0.74, 0.64, 0.75))
            rgb(1.0, 0.86, 0.70, 0.6).setFill(); NSRect(x: r.minX + h * 0.6, y: r.maxY - 0.3, width: r.width - h * 1.2, height: 0.3).fill()
        }
        // gulls
        for (dx, y) in [(-21, 4.2), (-15.5, 5.8), (22, 8.0), (27.5, 6.4), (58, 4.6), (-60, 12.0)] as [(CGFloat, CGFloat)] {
            let p = NSBezierPath()
            p.move(to: P(X(dx) - 1.3, y - 0.3)); p.curve(to: P(X(dx), y + 0.25), controlPoint1: P(X(dx) - 0.8, y - 0.8), controlPoint2: P(X(dx) - 0.3, y - 0.4))
            p.curve(to: P(X(dx) + 1.3, y - 0.3), controlPoint1: P(X(dx) + 0.3, y - 0.4), controlPoint2: P(X(dx) + 0.8, y - 0.8))
            stroke(p, rgb(0.26, 0.14, 0.30, 0.8), 0.4)
        }
        // Mount Lebanon on the left: a hazy far ridge, the near range, snow on Sannine
        let far = NSBezierPath()
        far.move(to: P(X(-half), horizon))
        for (dx, y) in [(-half, 14.6), (-62, 13.6), (-48, 14.8), (-36, 14.2), (-20, 15.6), (-4, 17.2)] as [(CGFloat, CGFloat)] { far.line(to: P(X(dx), y)) }
        far.close()
        rgb(0.78, 0.50, 0.62, 0.75).setFill(); far.fill()
        let near = NSBezierPath()
        near.move(to: P(X(-half), horizon))
        for (dx, y) in [(-half, 13.4), (-56, 12.6), (-50, 12.0), (-45, 13.6), (-38, 11.6), (-31, 13.2), (-23, 14.4), (-15, 15.8), (-7, 17.2)] as [(CGFloat, CGFloat)] {
            near.line(to: P(X(dx), y))
        }
        near.close()
        vfill(near, rgb(0.62, 0.38, 0.55), rgb(0.42, 0.25, 0.42))
        let snow = NSBezierPath()
        for (px, py, w) in [(-38.0, 11.6, 1.9), (-50.0, 12.0, 1.5)] as [(CGFloat, CGFloat, CGFloat)] {
            snow.move(to: P(X(px) - w, py + 0.9)); snow.line(to: P(X(px), py)); snow.line(to: P(X(px) + w * 0.9, py + 0.8))
            snow.line(to: P(X(px) + w * 0.3, py + 0.6)); snow.line(to: P(X(px) - 0.2, py + 1.0)); snow.line(to: P(X(px) - w * 0.5, py + 0.7)); snow.close()
        }
        rgb(1, 0.95, 0.96).setFill(); snow.fill()
        // the sea, the sun's road on it, a few glints
        g.drawLinearGradient(gradient([rgb(0.50, 0.42, 0.62), rgb(0.26, 0.32, 0.56), rgb(0.15, 0.24, 0.45)], [0, 0.4, 1]),
                             start: CGPoint(x: 0, y: horizon), end: CGPoint(x: 0, y: seaBottom), options: [])
        g.saveGState()
        g.clip(to: CGRect(x: cx - half, y: horizon, width: 2 * half, height: seaBottom - horizon))
        rgb(0.50, 0.42, 0.62).setFill(); NSRect(x: cx - half, y: horizon, width: 2 * half, height: 0.01).fill()
        for i in 0..<6 {
            let y = horizon + 0.7 + CGFloat(i) * 0.9, w = 7.4 - CGFloat(i) * 0.95
            rgb(1.0, 0.86, 0.52, 0.85 - CGFloat(i) * 0.1).setFill()
            NSBezierPath(roundedRect: NSRect(x: X(CGFloat(i % 2) * 0.6 - 0.3) - w / 2, y: y, width: w, height: 0.36), xRadius: 0.18, yRadius: 0.18).fill()
        }
        let glints = NSBezierPath()
        for (dx, y, w) in [(-24, 19.2, 2.4), (-12, 21.3, 1.8), (16, 18.6, 2.2), (25, 21.0, 2.6), (-52, 20.0, 2.0), (56, 19.6, 2.2), (-36, 18.4, 1.6)] as [(CGFloat, CGFloat, CGFloat)] {
            glints.move(to: P(X(dx) - w / 2, y)); glints.line(to: P(X(dx) + w / 2, y))
        }
        stroke(glints, rgb(0.85, 0.80, 0.96, 0.45), 0.3)
        g.restoreGState()
        drawRaouche(cx: cx, waterline: seaBottom - 0.3)
        // the Corniche: the railing and the promenade
        let promenade = NSRect(x: cx - half, y: seaBottom, width: 2 * half, height: bottom - seaBottom)
        vfill(NSBezierPath(rect: promenade), rgb(0.88, 0.70, 0.62), rgb(0.72, 0.55, 0.50))
        let rail = NSBezierPath()
        rail.move(to: P(cx - half, 23.35)); rail.line(to: P(cx + half, 23.35))
        rail.move(to: P(cx - half, 24.5)); rail.line(to: P(cx + half, 24.5))
        var px = cx - (half / 2.6).rounded(.down) * 2.6
        while px <= cx + half { rail.move(to: P(px, 23.35)); rail.line(to: P(px, 24.9)); px += 2.6 }
        stroke(rail, rgb(0.97, 0.93, 0.90), 0.4)
        if half > 62 { drawPalm(x: X(half - 9), base: 24.6, lean: -1); drawPalm(x: X(-half + 20), base: 24.6, lean: 1) }
        if half > 70 { drawLighthouse(x: X(-half + 9)) }
        drawCedar(x: X(-40.5), base: 24.4)
    }

    /// Raouché: the big rock with its arch and its little brother, lit by the sunset from the left.
    private static func drawRaouche(cx: CGFloat, waterline w: CGFloat) {
        let big = NSBezierPath()
        big.move(to: P(cx + 31.6, w))
        big.curve(to: P(cx + 33.4, 13.6), controlPoint1: P(cx + 31.8, 18.0), controlPoint2: P(cx + 32.2, 15.0))
        big.curve(to: P(cx + 37.6, 11.6), controlPoint1: P(cx + 34.6, 12.2), controlPoint2: P(cx + 36.0, 11.2))
        big.curve(to: P(cx + 41.4, 14.4), controlPoint1: P(cx + 39.4, 12.0), controlPoint2: P(cx + 40.8, 12.8))
        big.curve(to: P(cx + 42.2, w), controlPoint1: P(cx + 42.0, 16.6), controlPoint2: P(cx + 42.4, 19.6))
        big.close()
        hfill(big, rgb(0.93, 0.62, 0.44), rgb(0.50, 0.28, 0.30))
        rgb(1.0, 0.82, 0.58, 0.7).setStroke()
        let rim = NSBezierPath(); rim.move(to: P(cx + 33.2, 14.2)); rim.curve(to: P(cx + 37.4, 11.9), controlPoint1: P(cx + 34.4, 12.6), controlPoint2: P(cx + 35.8, 11.6))
        stroke(rim, rgb(1.0, 0.84, 0.60, 0.75), 0.35)
        // the arch: the sea through it
        let arch = NSBezierPath()
        arch.move(to: P(cx + 34.7, w)); arch.curve(to: P(cx + 38.4, w), controlPoint1: P(cx + 35.0, 17.4), controlPoint2: P(cx + 38.0, 17.4))
        arch.close()
        vfill(arch, rgb(0.34, 0.34, 0.58), rgb(0.18, 0.25, 0.46))
        let small = NSBezierPath()
        small.move(to: P(cx + 43.2, w))
        small.curve(to: P(cx + 44.8, 16.3), controlPoint1: P(cx + 43.3, 18.6), controlPoint2: P(cx + 43.8, 16.6))
        small.curve(to: P(cx + 46.6, w), controlPoint1: P(cx + 45.9, 16.2), controlPoint2: P(cx + 46.4, 18.8))
        small.close()
        hfill(small, rgb(0.86, 0.56, 0.42), rgb(0.48, 0.27, 0.29))
        let foam = NSBezierPath()
        for (a, b) in [(31.0, 33.6), (38.6, 42.8), (42.9, 47.0)] as [(CGFloat, CGFloat)] { foam.move(to: P(cx + a, w - 0.1)); foam.line(to: P(cx + b, w - 0.1)) }
        stroke(foam, rgb(1, 1, 1, 0.7), 0.35)
    }

    private static func drawCedar(x: CGFloat, base: CGFloat) {
        rgb(0.40, 0.24, 0.16).setFill()
        NSRect(x: x - 0.45, y: 12.6, width: 0.9, height: base - 12.6).fill()
        let dark = rgb(0.12, 0.34, 0.22), lit = rgb(0.34, 0.60, 0.33)
        for (y, w) in [(21.6, 6.0), (18.8, 5.0), (16.0, 3.7), (13.5, 2.2)] as [(CGFloat, CGFloat)] {
            let tier = NSBezierPath()
            tier.move(to: P(x - w, y + 0.6))
            tier.curve(to: P(x + w, y + 0.6), controlPoint1: P(x - w * 0.6, y - 1.5), controlPoint2: P(x + w * 0.6, y - 1.5))
            tier.curve(to: P(x - w, y + 0.6), controlPoint1: P(x + w * 0.5, y + 1.3), controlPoint2: P(x - w * 0.5, y + 1.3))
            vfill(tier, lit, dark)
            stroke(tier, rgb(0.08, 0.22, 0.15, 0.6), 0.3)
            let rim = NSBezierPath(); rim.move(to: P(x - w * 0.7, y - 0.1)); rim.curve(to: P(x + w * 0.4, y - 0.5), controlPoint1: P(x - w * 0.3, y - 0.9), controlPoint2: P(x, y - 0.9))
            stroke(rim, rgb(1.0, 0.76, 0.42, 0.55), 0.3)
        }
    }

    private static func drawPalm(x: CGFloat, base: CGFloat, lean: CGFloat) {
        let top = CGPoint(x: x + lean * 1.6, y: 9.2)
        let trunk = NSBezierPath(); trunk.move(to: P(x, base)); trunk.curve(to: top, controlPoint1: P(x + lean * 0.2, 18), controlPoint2: P(x + lean * 1.4, 12))
        stroke(trunk, rgb(0.36, 0.24, 0.22), 0.9)
        for (dx, dy) in [(-4.6, 2.2), (-3.2, -1.8), (0.4, -2.6), (3.6, -1.4), (4.8, 2.4)] as [(CGFloat, CGFloat)] {
            let f = NSBezierPath(); f.move(to: top)
            f.curve(to: P(top.x + dx, top.y + dy + 1.2), controlPoint1: P(top.x + dx * 0.4, top.y + dy - 1.2), controlPoint2: P(top.x + dx * 0.8, top.y + dy - 0.4))
            stroke(f, rgb(0.14, 0.32, 0.24), 0.75)
        }
    }

    private static func drawLighthouse(x: CGFloat) {
        let body = NSBezierPath()
        body.move(to: P(x - 1.3, 24.5)); body.line(to: P(x - 0.85, 10.6)); body.line(to: P(x + 0.85, 10.6)); body.line(to: P(x + 1.3, 24.5)); body.close()
        NSGraphicsContext.saveGraphicsState(); body.addClip()
        rgb(0.95, 0.93, 0.92).setFill(); NSRect(x: x - 2, y: 10, width: 4, height: 15).fill()
        rgb(0.16, 0.14, 0.20).setFill()
        var y: CGFloat = 11.6
        while y < 24.5 { NSRect(x: x - 2, y: y, width: 4, height: 1.4).fill(); y += 2.8 }
        NSGraphicsContext.restoreGraphicsState()
        glow(CGPoint(x: x, y: 9.6), 4, rgb(1, 0.9, 0.6), 0.6)
        rgb(1.0, 0.92, 0.62).setFill(); NSRect(x: x - 0.8, y: 9.0, width: 1.6, height: 1.5).fill()
        rgb(0.70, 0.18, 0.18).setFill(); NSRect(x: x - 1.0, y: 8.2, width: 2.0, height: 0.8).fill()
    }

    /// A red kilim under the family: navy borders, a row of cream and gold diamonds, fringes at both ends.
    static func drawRug(cx: CGFloat) {
        let y0: CGFloat = 26.5, y1: CGFloat = 29.95
        let rug = NSBezierPath()
        rug.move(to: P(cx - 47, y0)); rug.line(to: P(cx + 47, y0)); rug.line(to: P(cx + 51, y1)); rug.line(to: P(cx - 51, y1)); rug.close()
        vfill(rug, rgb(0.66, 0.16, 0.20), rgb(0.52, 0.11, 0.15))
        NSGraphicsContext.saveGraphicsState(); rug.addClip()
        let navy = rgb(0.15, 0.17, 0.38)
        navy.setFill(); NSRect(x: cx - 52, y: y0 + 0.35, width: 104, height: 0.5).fill(); NSRect(x: cx - 52, y: y1 - 0.85, width: 104, height: 0.5).fill()
        rgb(0.97, 0.88, 0.68, 0.8).setFill(); NSRect(x: cx - 52, y: y0 + 1.0, width: 104, height: 0.18).fill(); NSRect(x: cx - 52, y: y1 - 1.18, width: 104, height: 0.18).fill()
        let mid = (y0 + y1) / 2
        var i = 0
        var x = cx - 42
        while x <= cx + 42.1 {
            let d = NSBezierPath()
            d.move(to: P(x, mid - 0.95)); d.line(to: P(x + 1.7, mid)); d.line(to: P(x, mid + 0.95)); d.line(to: P(x - 1.7, mid)); d.close()
            (i % 2 == 0 ? rgb(0.97, 0.88, 0.68) : rgb(0.95, 0.68, 0.24)).setFill(); d.fill()
            navy.setFill(); oval(CGPoint(x: x, y: mid), 0.35, 0.3).fill()
            x += 7; i += 1
        }
        NSGraphicsContext.restoreGraphicsState()
        let fringe = NSBezierPath()
        for k in 0..<6 {
            let u = CGFloat(k) / 5
            let y = y0 + 0.3 + (y1 - y0 - 0.6) * u
            let l = cx - 47 - 4 * (y - y0) / (y1 - y0), r = cx + 47 + 4 * (y - y0) / (y1 - y0)
            fringe.move(to: P(l, y)); fringe.line(to: P(l - 1.1, y + 0.15))
            fringe.move(to: P(r, y)); fringe.line(to: P(r + 1.1, y + 0.15))
        }
        stroke(fringe, rgb(0.97, 0.90, 0.74), 0.3)
    }

    // MARK: The lights, the camera, the props

    private static func drawUmbrella(at ux: CGFloat) {
        // its stand
        vfill(NSBezierPath(rect: NSRect(x: ux - 0.4, y: 9.6, width: 0.8, height: PhotoPlan.floor - 9.6)), rgb(0.66, 0.66, 0.72), rgb(0.36, 0.36, 0.42))
        for dx in [-4.2, 4.2] as [CGFloat] { line(CGPoint(x: ux, y: 25.4), CGPoint(x: ux + dx, y: 29.5), rgb(0.42, 0.42, 0.48), 0.7) }
        // the warm light it throws at the family
        glow(CGPoint(x: ux + 3, y: 9.5), 22, warmLight, 0.16)
        // the umbrella: a silver dome opening toward the set, its ribs, the lamp
        let c = CGPoint(x: ux - 1.0, y: 9.0)
        let dome = NSBezierPath()
        dome.move(to: P(c.x, 1.4))
        dome.curve(to: P(c.x - 7.0, c.y), controlPoint1: P(c.x - 3.6, 1.6), controlPoint2: P(c.x - 7.0, 4.6))
        dome.curve(to: P(c.x, 16.6), controlPoint1: P(c.x - 7.0, 13.4), controlPoint2: P(c.x - 3.6, 16.4))
        dome.close()
        hfill(dome, rgb(0.66, 0.68, 0.78), rgb(1.0, 0.99, 0.96))
        stroke(dome, ink, 0.45)
        let ribs = NSBezierPath()
        for a in [-62.0, -32.0, 0.0, 32.0, 62.0] {
            let r = a * Double.pi / 180
            ribs.move(to: c); ribs.line(to: P(c.x - 6.6 * CGFloat(cos(r)), c.y + 7.4 * CGFloat(sin(r))))
        }
        stroke(ribs, rgb(0.55, 0.56, 0.66, 0.8), 0.25)
        line(CGPoint(x: c.x - 6.8, y: c.y), CGPoint(x: ux + 1.0, y: c.y + 0.3), rgb(0.25, 0.24, 0.30), 0.45)
        let lamp = NSBezierPath(roundedRect: NSRect(x: ux - 0.6, y: 8.0, width: 2.6, height: 2.4), xRadius: 0.5, yRadius: 0.5)
        vfill(lamp, rgb(0.30, 0.29, 0.34), rgb(0.12, 0.11, 0.14)); stroke(lamp, ink, 0.35)
        glow(CGPoint(x: c.x - 0.6, y: c.y), 4, rgb(1, 0.95, 0.82), 0.7)
    }

    private static func drawSoftbox(at sx: CGFloat) {
        vfill(NSBezierPath(rect: NSRect(x: sx + 1.0, y: 15, width: 0.8, height: PhotoPlan.floor - 15)), rgb(0.66, 0.66, 0.72), rgb(0.36, 0.36, 0.42))
        for dx in [-3.4, 3.8] as [CGFloat] { line(CGPoint(x: sx + 1.4, y: 25.6), CGPoint(x: sx + 1.4 + dx, y: 29.5), rgb(0.42, 0.42, 0.48), 0.7) }
        glow(CGPoint(x: sx - 4.5, y: 10), 22, rgb(1, 0.95, 0.86), 0.14)
        let body = NSBezierPath()
        body.move(to: P(sx - 2.2, 3.2)); body.line(to: P(sx + 3.0, 7.6)); body.line(to: P(sx + 3.0, 12.4)); body.line(to: P(sx - 2.2, 16.8)); body.close()
        vfill(body, rgb(0.24, 0.23, 0.28), rgb(0.10, 0.09, 0.12)); stroke(body, ink, 0.4)
        let face = NSBezierPath(roundedRect: NSRect(x: sx - 4.2, y: 3.0, width: 2.4, height: 14.0), xRadius: 0.6, yRadius: 0.6)
        hfill(face, rgb(1.0, 0.99, 0.95), rgb(0.92, 0.88, 0.80)); stroke(face, ink, 0.4)
        rgb(1, 1, 1, 0.6).setFill(); NSRect(x: sx - 3.6, y: 4.0, width: 0.5, height: 12).fill()
    }

    /// A carved folding screen in dark walnut, three panels with a mashrabiya lattice and warm light through it.
    static func drawScreen(at x: CGFloat) {
        let top: CGFloat = 4.0, floor = PhotoPlan.floor
        let pw: CGFloat = 3.7
        NSColor.black.withAlphaComponent(0.25).setFill()
        oval(CGPoint(x: x, y: floor + 0.1), 6.4, 0.8).fill()
        for i in 0..<3 {
            let x0 = x - 1.5 * pw + CGFloat(i) * pw
            let panel = NSBezierPath()
            let apex = top - (i == 1 ? 0.8 : 0)
            panel.move(to: P(x0, floor)); panel.line(to: P(x0, apex + 1.6))
            panel.curve(to: P(x0 + pw, apex + 1.6), controlPoint1: P(x0, apex), controlPoint2: P(x0 + pw, apex))
            panel.line(to: P(x0 + pw, floor)); panel.close()
            let lit = i == 1 ? 0.75 : (i == 0 ? 1.0 : 0.88)
            vfill(panel, rgb(0.42 * lit, 0.25 * lit, 0.15 * lit), rgb(0.26 * lit, 0.14 * lit, 0.08 * lit))
            // the lattice: a little grid of turned beads with light between them
            NSGraphicsContext.saveGraphicsState()
            let inner = NSRect(x: x0 + 0.6, y: apex + 2.2, width: pw - 1.2, height: 15.2)
            NSBezierPath(rect: inner).addClip()
            rgb(1.0, 0.72, 0.38, 0.55 * lit).setFill(); NSBezierPath(rect: inner).fill()
            let beads = NSBezierPath()
            var y = inner.minY + 0.2, row = 0
            while y < inner.maxY + 0.5 {
                var bx = inner.minX + (row % 2 == 0 ? 0.0 : 0.62)
                while bx < inner.maxX + 0.6 { beads.appendOval(in: NSRect(x: bx - 0.46, y: y - 0.46, width: 0.92, height: 0.92)); bx += 1.24 }
                y += 1.05; row += 1
            }
            rgb(0.30 * lit, 0.17 * lit, 0.09 * lit).setFill(); beads.fill()
            NSGraphicsContext.restoreGraphicsState()
            // a carved panel low down, and the frame
            let low = NSBezierPath(roundedRect: NSRect(x: x0 + 0.7, y: apex + 18.4, width: pw - 1.4, height: floor - apex - 19.6), xRadius: 0.4, yRadius: 0.4)
            vfill(low, rgb(0.48 * lit, 0.29 * lit, 0.17 * lit), rgb(0.32 * lit, 0.18 * lit, 0.10 * lit))
            stroke(low, rgb(0.14, 0.07, 0.04, 0.7), 0.25)
            stroke(panel, ink, 0.4)
            gold.withAlphaComponent(0.8).setFill(); oval(CGPoint(x: x0 + pw / 2, y: apex + 0.9), 0.35, 0.35).fill()
        }
    }

    /// A little round café table: the brass tray with three cups of Lebanese coffee, a red rose in a bud vase.
    private static func drawSideTable(at x: CGFloat) {
        let floor = PhotoPlan.floor, topY: CGFloat = 20.8
        let wood = rgb(0.50, 0.30, 0.18), woodDark = rgb(0.32, 0.18, 0.10)
        NSColor.black.withAlphaComponent(0.22).setFill(); oval(CGPoint(x: x, y: floor + 0.1), 5.0, 0.8).fill()
        line(CGPoint(x: x, y: topY + 1), CGPoint(x: x, y: floor - 0.6), woodDark, 1.1)
        let foot = NSBezierPath(roundedRect: NSRect(x: x - 3.4, y: floor - 0.9, width: 6.8, height: 1.0), xRadius: 0.5, yRadius: 0.5)
        vfill(foot, wood, woodDark); stroke(foot, ink, 0.3)
        let top = NSBezierPath(roundedRect: NSRect(x: x - 6.8, y: topY, width: 13.6, height: 1.4), xRadius: 0.7, yRadius: 0.7)
        vfill(top, rgb(0.62, 0.40, 0.24), woodDark); stroke(top, ink, 0.35)
        // the rose
        let vase = NSBezierPath()
        vase.move(to: P(x + 3.5, topY)); vase.curve(to: P(x + 4.1, 15.6), controlPoint1: P(x + 2.6, 18.4), controlPoint2: P(x + 3.7, 16.8))
        vase.line(to: P(x + 4.9, 15.6)); vase.curve(to: P(x + 5.5, topY), controlPoint1: P(x + 5.3, 16.8), controlPoint2: P(x + 6.4, 18.4)); vase.close()
        vfill(vase, rgb(0.80, 0.92, 1.0, 0.75), rgb(0.55, 0.72, 0.92, 0.85)); stroke(vase, ink, 0.3)
        let stem = NSBezierPath(); stem.move(to: P(x + 4.5, 16)); stem.curve(to: P(x + 4.0, 10.6), controlPoint1: P(x + 4.8, 13.8), controlPoint2: P(x + 3.8, 12.4))
        stroke(stem, rgb(0.22, 0.48, 0.24), 0.45)
        rgb(0.30, 0.58, 0.30).setFill()
        oval(CGPoint(x: x + 5.3, y: 13.2), 0.9, 0.42).fill(); oval(CGPoint(x: x + 3.3, y: 12.4), 0.9, 0.42).fill()
        let rose = oval(CGPoint(x: x + 4.0, y: 9.9), 1.35, 1.2)
        vfill(rose, rgb(1.0, 0.36, 0.44), rgb(0.72, 0.08, 0.20)); stroke(rose, ink, 0.3)
        let swirl = NSBezierPath(); swirl.appendArc(withCenter: CGPoint(x: x + 4.0, y: 9.8), radius: 0.55, startAngle: 200, endAngle: 470)
        stroke(swirl, rgb(0.55, 0.04, 0.14), 0.25)
        // the coffee
        FamilyArt.drawProp(.tray, at: CGPoint(x: x - 2.2, y: topY - 0.6), t: 0.6, scale: 0.92)
    }

    private static func drawFloorLamp(at x: CGFloat) {
        // a brass floor lamp with a fringed shade, glowing
        glow(CGPoint(x: x, y: 8), 14, warmLight, 0.30)
        line(CGPoint(x: x, y: 9), CGPoint(x: x, y: 28.6), goldDark, 0.6)
        let foot = NSBezierPath(ovalIn: NSRect(x: x - 2.6, y: 28.4, width: 5.2, height: 1.2)); vfill(foot, gold, goldDark)
        let shade = NSBezierPath()
        shade.move(to: P(x - 2.4, 4.4)); shade.line(to: P(x + 2.4, 4.4)); shade.line(to: P(x + 4.0, 9.6)); shade.line(to: P(x - 4.0, 9.6)); shade.close()
        vfill(shade, rgb(1.0, 0.88, 0.62), rgb(0.95, 0.66, 0.40)); stroke(shade, ink, 0.4)
        let fringe = NSBezierPath()
        var fx = x - 3.8
        while fx <= x + 3.9 { fringe.move(to: P(fx, 9.7)); fringe.line(to: P(fx, 10.5)); fx += 0.8 }
        stroke(fringe, gold, 0.3)
    }

    /// The camera on its tripod, seen from the side, its lens on the family (the self-timer's light and the flash
    /// window are drawn live over it).
    private static func drawCamera(at x: CGFloat) {
        // the strap, hanging behind
        let strap = NSBezierPath(); strap.move(to: P(x - 3.4, 13.2)); strap.curve(to: P(x + 4.0, 13.2), controlPoint1: P(x - 3.0, 21.4), controlPoint2: P(x + 3.6, 21.4))
        stroke(strap, rgb(0.55, 0.16, 0.36), 1.1); stroke(strap, pink, 0.7)
        // the tripod
        for (dx, c) in [(0.7, rgb(0.30, 0.30, 0.36)), (-5.8, rgb(0.46, 0.46, 0.52)), (5.8, rgb(0.46, 0.46, 0.52))] as [(CGFloat, NSColor)] {
            line(CGPoint(x: x, y: 21.5), CGPoint(x: x + dx, y: 29.5), ink, 1.3)
            line(CGPoint(x: x, y: 21.5), CGPoint(x: x + dx, y: 29.5), c, 0.75)
        }
        vfill(NSBezierPath(rect: NSRect(x: x - 0.6, y: 18.6, width: 1.2, height: 3.4)), rgb(0.55, 0.55, 0.60), rgb(0.30, 0.30, 0.36))
        let head = NSBezierPath(roundedRect: NSRect(x: x - 2.4, y: 18.0, width: 4.8, height: 1.0), xRadius: 0.4, yRadius: 0.4)
        vfill(head, rgb(0.42, 0.42, 0.48), rgb(0.20, 0.20, 0.24)); stroke(head, ink, 0.3)
        // the flash on top
        let flash = NSBezierPath(roundedRect: NSRect(x: x - 2.2, y: 8.6, width: 4.6, height: 2.8), xRadius: 0.5, yRadius: 0.5)
        vfill(flash, rgb(0.26, 0.25, 0.30), rgb(0.10, 0.09, 0.12)); stroke(flash, ink, 0.35)
        // the body
        let body = NSBezierPath(roundedRect: NSRect(x: x - 4.2, y: 11.2, width: 8.8, height: 6.8), xRadius: 1.2, yRadius: 1.2)
        vfill(body, rgb(0.24, 0.23, 0.28), rgb(0.09, 0.08, 0.11)); stroke(body, ink, 0.45)
        rgb(1, 1, 1, 0.16).setFill(); NSRect(x: x - 3.4, y: 11.7, width: 7.2, height: 0.5).fill()
        rgb(0.36, 0.14, 0.26).setFill(); NSBezierPath(roundedRect: NSRect(x: x + 2.4, y: 12.2, width: 1.8, height: 5.2), xRadius: 0.6, yRadius: 0.6).fill()
        rgb(0.80, 0.80, 0.86).setFill(); NSRect(x: x + 2.0, y: 10.6, width: 1.5, height: 0.6).fill()
        rgb(0.55, 0.55, 0.62).setFill(); NSRect(x: x - 0.2, y: 10.5, width: 1.8, height: 0.7).fill()
        // the lens, pointed at the family
        let lens = NSBezierPath(roundedRect: NSRect(x: x - 9.0, y: 12.0, width: 5.2, height: 5.4), xRadius: 0.5, yRadius: 0.5)
        hfill(lens, rgb(0.16, 0.15, 0.19), rgb(0.30, 0.29, 0.34)); stroke(lens, ink, 0.45)
        for rx in [x - 7.2, x - 5.6] { line(CGPoint(x: rx, y: 12.3), CGPoint(x: rx, y: 17.1), rgb(0.60, 0.60, 0.68, 0.8), 0.3) }
        let glass = oval(CGPoint(x: x - 9.0, y: 14.7), 0.8, 2.4)
        vfill(glass, rgb(0.42, 0.36, 0.78), rgb(0.12, 0.12, 0.30)); stroke(glass, ink, 0.3)
        rgb(1, 1, 1, 0.7).setFill(); oval(CGPoint(x: x - 9.1, y: 13.6), 0.25, 0.55).fill()
        // the self-timer's light (off) and the flash window (dark)
        rgb(0.40, 0.08, 0.10).setFill(); oval(CGPoint(x: x - 3.3, y: 12.4), 0.55, 0.55).fill()
        rgb(0.70, 0.72, 0.80).setFill(); NSRect(x: x - 2.2, y: 9.0, width: 0.9, height: 2.0).fill()
    }

    /// The self-timer's light (on: 0...1) and the flash bursting from its window.
    private static func drawCameraLive(_ L: PhotoLayout, led: CGFloat, bulb: CGFloat) {
        let x = L.cameraX
        if led > 0.01 {
            let c = CGPoint(x: x - 3.3, y: 12.4)
            glow(c, 3.6 * led, rgb(1, 0.2, 0.2), 0.8 * led)
            rgb(1.0, 0.25 + 0.5 * led, 0.25 + 0.4 * led).setFill(); oval(c, 0.6, 0.6).fill()
        }
        if bulb > 0.01 {
            let c = CGPoint(x: x - 2.0, y: 10.0)
            glow(c, 16 * bulb, .white, bulb)
            let rays = NSBezierPath()
            for i in 0..<8 {
                let a = Double(i) * .pi / 4 + 0.3
                let r0: CGFloat = 1.6, r1: CGFloat = (i % 2 == 0 ? 8 : 5) * bulb
                rays.move(to: P(c.x + r0 * CGFloat(cos(a)), c.y + r0 * CGFloat(sin(a))))
                rays.line(to: P(c.x + (r0 + r1) * CGFloat(cos(a)), c.y + (r0 + r1) * CGFloat(sin(a))))
            }
            stroke(rays, NSColor.white.withAlphaComponent(bulb), 0.6)
        }
    }

    private static func drawLightFlare(_ L: PhotoLayout, amount a: CGFloat) {
        glow(CGPoint(x: L.umbrellaX - 2, y: 9), 30, .white, 0.7 * a)
        glow(CGPoint(x: L.softboxX - 3, y: 10), 30, .white, 0.7 * a)
    }

    /// A potted olive tree, silvery leaves and a few olives.
    private static func drawOliveTree(at x: CGFloat) {
        let trunk = NSBezierPath(); trunk.move(to: P(x, 23)); trunk.curve(to: P(x + 0.4, 9.5), controlPoint1: P(x - 1.6, 19), controlPoint2: P(x + 1.6, 14))
        stroke(trunk, rgb(0.42, 0.30, 0.22), 1.0)
        var r = PhotoRandom(seed: 7)
        let tones = [rgb(0.46, 0.58, 0.36), rgb(0.34, 0.47, 0.30), rgb(0.62, 0.70, 0.48)]
        for _ in 0..<34 {
            let a = r.range(0, 2 * .pi), d = CGFloat(r.range(0, 1)).squareRoot()
            let c = CGPoint(x: x + 0.3 + 5.4 * d * CGFloat(cos(a)), y: 10.4 + 5.6 * d * CGFloat(sin(a)))
            let leaf = oval(.zero, 1.0, 0.42)
            var tr = AffineTransform(translationByX: c.x, byY: c.y); tr.rotate(byRadians: CGFloat(r.range(-0.9, 0.9)))
            leaf.transform(using: tr)
            r.pick(tones).setFill(); leaf.fill()
        }
        rgb(0.22, 0.14, 0.26).setFill()
        for (dx, dy) in [(-2.2, 11.6), (1.8, 8.6), (3.0, 12.4)] as [(CGFloat, CGFloat)] { oval(CGPoint(x: x + dx, y: dy), 0.4, 0.5).fill() }
        let pot = NSBezierPath()
        pot.move(to: P(x - 3.3, 23.6)); pot.line(to: P(x + 3.3, 23.6)); pot.line(to: P(x + 2.6, PhotoPlan.floor)); pot.line(to: P(x - 2.6, PhotoPlan.floor)); pot.close()
        hfill(pot, rgb(0.86, 0.48, 0.30), rgb(0.60, 0.28, 0.17)); stroke(pot, ink, 0.4)
        let rim = NSBezierPath(roundedRect: NSRect(x: x - 3.8, y: 22.6, width: 7.6, height: 1.4), xRadius: 0.4, yRadius: 0.4)
        hfill(rim, rgb(0.92, 0.56, 0.36), rgb(0.66, 0.32, 0.20)); stroke(rim, ink, 0.4)
    }

    /// A wooden stool with the basket of photo props: a party hat, a moustache and a heart on sticks.
    private static func drawPropStool(at x: CGFloat) {
        let wood = rgb(0.62, 0.40, 0.24), woodDark = rgb(0.42, 0.26, 0.15)
        for dx in [-4.0, 4.0] as [CGFloat] { line(CGPoint(x: x + dx * 0.9, y: 22.2), CGPoint(x: x + dx * 1.15, y: 29.4), woodDark, 1.0) }
        line(CGPoint(x: x - 4.2, y: 26.4), CGPoint(x: x + 4.2, y: 26.4), woodDark, 0.6)
        let seat = NSBezierPath(roundedRect: NSRect(x: x - 5.2, y: 21.2, width: 10.4, height: 1.3), xRadius: 0.5, yRadius: 0.5)
        vfill(seat, wood, woodDark); stroke(seat, ink, 0.35)
        // the props, behind the basket's front
        let stick = rgb(0.80, 0.66, 0.44)
        line(CGPoint(x: x + 1.0, y: 20), CGPoint(x: x + 2.0, y: 11.6), stick, 0.4)
        line(CGPoint(x: x + 3.0, y: 20), CGPoint(x: x + 4.4, y: 13.2), stick, 0.4)
        let tash = NSBezierPath()
        let m = CGPoint(x: x + 2.0, y: 11.4)
        tash.move(to: P(m.x, m.y)); tash.curve(to: P(m.x - 2.4, m.y - 0.2), controlPoint1: P(m.x - 0.8, m.y + 0.9), controlPoint2: P(m.x - 1.8, m.y + 0.9))
        tash.curve(to: P(m.x, m.y - 0.5), controlPoint1: P(m.x - 1.6, m.y - 0.3), controlPoint2: P(m.x - 0.8, m.y - 1.0))
        tash.curve(to: P(m.x + 2.4, m.y - 0.2), controlPoint1: P(m.x + 0.8, m.y - 1.0), controlPoint2: P(m.x + 1.6, m.y - 0.3))
        tash.curve(to: P(m.x, m.y), controlPoint1: P(m.x + 1.8, m.y + 0.9), controlPoint2: P(m.x + 0.8, m.y + 0.9))
        rgb(0.14, 0.08, 0.08).setFill(); tash.fill()
        let h = CGPoint(x: x + 4.5, y: 12.8)
        let heart = NSBezierPath()
        heart.move(to: P(h.x, h.y + 1.3))
        heart.curve(to: P(h.x, h.y - 0.6), controlPoint1: P(h.x - 2.2, h.y - 0.1), controlPoint2: P(h.x - 1.2, h.y - 1.8))
        heart.curve(to: P(h.x, h.y + 1.3), controlPoint1: P(h.x + 1.2, h.y - 1.8), controlPoint2: P(h.x + 2.2, h.y - 0.1))
        vfill(heart, rgb(1.0, 0.36, 0.50), rgb(0.80, 0.12, 0.30)); stroke(heart, ink, 0.3)
        let hat = NSBezierPath()
        hat.move(to: P(x - 4.0, 18.2)); hat.line(to: P(x - 3.2, 11.4)); hat.line(to: P(x - 0.6, 17.8)); hat.close()
        vfill(hat, rgb(0.62, 0.86, 1.0), rgb(0.36, 0.56, 0.92))
        NSGraphicsContext.saveGraphicsState(); hat.addClip()
        let stripes = NSBezierPath()
        for k in 0..<4 { let y = 12.6 + CGFloat(k) * 1.5; stripes.move(to: P(x - 5, y + 1)); stripes.line(to: P(x, y - 0.4)) }
        stroke(stripes, rgb(1, 0.95, 0.5), 0.45)
        NSGraphicsContext.restoreGraphicsState()
        stroke(hat, ink, 0.3)
        rgb(1, 0.5, 0.7).setFill(); oval(CGPoint(x: x - 3.2, y: 11.3), 0.55, 0.55).fill()
        // the wicker basket
        let basket = NSBezierPath()
        basket.move(to: P(x - 4.4, 17.0)); basket.line(to: P(x + 4.4, 17.0)); basket.line(to: P(x + 3.7, 21.2)); basket.line(to: P(x - 3.7, 21.2)); basket.close()
        vfill(basket, rgb(0.86, 0.68, 0.40), rgb(0.66, 0.48, 0.26)); stroke(basket, ink, 0.35)
        let weave = NSBezierPath()
        for y in [18.2, 19.4, 20.5] as [CGFloat] { weave.move(to: P(x - 4.2, y)); weave.line(to: P(x + 4.2, y)) }
        var wx = x - 3.6
        while wx < x + 3.8 { weave.move(to: P(wx, 17.2)); weave.line(to: P(wx - 0.2, 21.0)); wx += 1.4 }
        stroke(weave, rgb(0.50, 0.34, 0.18, 0.6), 0.25)
    }

    /// Red velvet gathered at the studio's ends, with a gold tie-back and fringe.
    static func drawCurtain(x: CGFloat, width w: CGFloat, left: Bool) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let r = NSRect(x: x, y: 0, width: w, height: PhotoLayout.height)
        let shape = NSBezierPath()
        let tie: CGFloat = 17.6
        let pinch: CGFloat = left ? -1.4 : 1.4
        if left {
            shape.move(to: P(r.minX, 0)); shape.line(to: P(r.maxX, 0))
            shape.curve(to: P(r.maxX + pinch, tie), controlPoint1: P(r.maxX + 0.6, 8), controlPoint2: P(r.maxX + pinch, 14))
            shape.curve(to: P(r.maxX + 0.6, 30), controlPoint1: P(r.maxX + pinch, 21), controlPoint2: P(r.maxX + 1.2, 26))
            shape.line(to: P(r.minX, 30)); shape.close()
        } else {
            shape.move(to: P(r.maxX, 0)); shape.line(to: P(r.minX, 0))
            shape.curve(to: P(r.minX + pinch, tie), controlPoint1: P(r.minX - 0.6, 8), controlPoint2: P(r.minX + pinch, 14))
            shape.curve(to: P(r.minX - 0.6, 30), controlPoint1: P(r.minX + pinch, 21), controlPoint2: P(r.minX - 1.2, 26))
            shape.line(to: P(r.maxX, 30)); shape.close()
        }
        g.saveGState(); shape.addClip()
        let b = shape.bounds
        var colors: [NSColor] = [], locs: [CGFloat] = []
        for i in 0...8 {
            locs.append(CGFloat(i) / 8)
            colors.append(i % 2 == 0 ? velvetDark : velvet)
        }
        g.drawLinearGradient(gradient(colors, locs), start: CGPoint(x: b.minX, y: 0), end: CGPoint(x: b.maxX, y: 0), options: [])
        g.drawLinearGradient(gradient([rgb(0, 0, 0, 0.35), rgb(0, 0, 0, 0), rgb(0, 0, 0, 0.3)], [0, 0.5, 1]), start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 30), options: [])
        g.restoreGState()
        stroke(shape, rgb(0.20, 0.02, 0.06, 0.8), 0.4)
        let rope = NSBezierPath(roundedRect: NSRect(x: b.minX - 0.2, y: tie - 0.7, width: b.width + 0.4, height: 1.4), xRadius: 0.7, yRadius: 0.7)
        vfill(rope, gold, goldDark); stroke(rope, rgb(0.40, 0.24, 0.06, 0.8), 0.25)
        let tassel = CGPoint(x: left ? b.maxX - 0.6 : b.minX + 0.6, y: tie + 0.6)
        let ts = NSBezierPath(); ts.move(to: P(tassel.x - 0.8, tassel.y + 3.0)); ts.line(to: P(tassel.x, tassel.y)); ts.line(to: P(tassel.x + 0.8, tassel.y + 3.0)); ts.close()
        vfill(ts, gold, goldDark)
        rgb(1.0, 0.86, 0.48).setFill(); NSRect(x: b.minX, y: 28.9, width: b.width, height: 0.7).fill()
    }

    // MARK: The album's line

    /// The string from nail to nail with its warm little bulbs between the photos (the pins and photos are drawn live).
    private static func drawLine(_ L: PhotoLayout) {
        let x0 = L.list.minX - 3, x1 = L.list.maxX + 3
        let p = NSBezierPath()
        p.move(to: P(x0, L.stringY(x0)))
        var x = x0
        while x < x1 { x = min(x1, x + 4); p.line(to: P(x, L.stringY(x))) }
        stroke(p, rgb(0.20, 0.10, 0.10, 0.6), 0.9)
        stroke(p, rgb(0.92, 0.86, 0.74), 0.45)
        for nx in [x0, x1] {
            let c = CGPoint(x: nx, y: L.stringY(nx))
            vfill(oval(c, 0.9, 0.9), gold, goldDark); stroke(oval(c, 0.9, 0.9), ink, 0.25)
        }
        for i in 0...L.slots {
            let bx = L.list.minX + L.slotW * CGFloat(i)
            drawBulb(CGPoint(x: bx, y: L.stringY(bx) + 1.0))
        }
    }

    private static func drawBulb(_ c: CGPoint) {
        glow(c, 5.5, warmLight, 0.42)
        rgb(0.30, 0.22, 0.16).setFill(); NSRect(x: c.x - 0.45, y: c.y - 1.2, width: 0.9, height: 0.7).fill()
        let b = oval(CGPoint(x: c.x, y: c.y + 0.3), 0.75, 1.0)
        vfill(b, rgb(1.0, 0.97, 0.80), rgb(1.0, 0.76, 0.38))
    }

    private static func drawAlbum(_ s: PhotoStudio, at t: Double, scale: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let L = s.layout
        g.saveGState()
        g.clip(to: CGRect(x: L.list.minX - 1, y: 0, width: L.list.width + 2, height: PhotoLayout.height))
        if s.album.isEmpty && s.pending == nil {
            // nothing yet: three empty pins and a hint
            for i in 0..<min(3, L.slots) {
                let x = L.list.minX + L.slotW * (CGFloat(i) + 0.5)
                drawPeg(at: CGPoint(x: x, y: L.stringY(x)), angle: 0)
            }
            let font = SnapArt.captionFont(size: 8.5)
            let text = "Tap the studio for a family photo" as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: cream.withAlphaComponent(0.8)]
            let size = text.size(withAttributes: attrs)
            text.draw(at: NSPoint(x: L.list.midX - size.width / 2, y: 17.5 - font.ascender), withAttributes: attrs)
        }
        let lifted = s.liftedIndex
        for i in s.album.indices {
            let sl = s.slot(of: i, at: t)
            guard sl > -1.3 && sl < CGFloat(L.slots) + 0.3 else { continue }
            let photo = s.album[i]
            let h = s.hang(slot: sl, index: i, seed: photo.seed, at: t)
            if i == lifted { drawPeg(at: h.clip, angle: 0); continue }
            drawHangingCard(s.plan(for: photo.seed), card: s.hangingCard(h), scale: scale)
            drawPeg(at: h.clip, angle: h.angle)
        }
        if let h = s.incomingHang(at: t) {
            if let f = s.freshCard(at: t), f.card.k < PhotoCard.albumK + 0.01 { } else { drawPeg(at: h.clip, angle: 0) }
        }
        g.restoreGState()
    }

    /// A wooden clothespin on the line.
    private static func drawPeg(at c: CGPoint, angle: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.translateBy(x: c.x, y: c.y); g.rotate(by: angle)
        let peg = NSBezierPath(roundedRect: NSRect(x: -0.95, y: -2.0, width: 1.9, height: 4.8), xRadius: 0.5, yRadius: 0.5)
        hfill(peg, rgb(0.96, 0.82, 0.60), rgb(0.74, 0.55, 0.36)); stroke(peg, rgb(0.36, 0.22, 0.12, 0.8), 0.25)
        rgb(0.36, 0.22, 0.12, 0.6).setFill(); NSRect(x: -0.05, y: -1.8, width: 0.1, height: 4.4).fill()
        rgb(0.78, 0.80, 0.86).setFill(); NSRect(x: -1.05, y: 0.2, width: 2.1, height: 0.45).fill()
        g.restoreGState()
    }

    private static func drawArrow(_ r: NSRect, left: Bool, enabled: Bool) {
        let pill = NSRect(x: r.minX + 1.5, y: 6, width: r.width - 3, height: 18)
        let a: CGFloat = enabled ? 1 : 0.4
        NSColor(srgbRed: 0.20, green: 0.09, blue: 0.30, alpha: 0.95 * a).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 6, yRadius: 6).fill()
        NSColor.white.withAlphaComponent(0.25 * a).setStroke()
        let rim = NSBezierPath(roundedRect: pill.insetBy(dx: 0.5, dy: 0.5), xRadius: 5.5, yRadius: 5.5); rim.lineWidth = 1; rim.stroke()
        let c = CGPoint(x: pill.midX + (left ? -0.4 : 0.4), y: pill.midY)
        let s: CGFloat = left ? 1 : -1
        let v = NSBezierPath()
        v.move(to: P(c.x + 2.2 * s, c.y - 4.2)); v.line(to: P(c.x - 2.2 * s, c.y)); v.line(to: P(c.x + 2.2 * s, c.y + 4.2))
        stroke(v, NSColor.white.withAlphaComponent(enabled ? 1 : 0.35), 2.0)
    }

    // MARK: The people

    static func drawFigure(_ d: PhotoDrawable) {
        let floor = PhotoPlan.floor
        switch d {
        case .person(let p): drawPerson(p)
        case .hug(let a, let b, let x, let t): FamilyArt.drawHug(a, b, x: x, feet: floor, t: t)
        case .line(let ms, let lead, let f, let t): FamilyArt.dabkeLine(ms, leadX: lead, feet: floor, t: t, facing: f)
        case .bench(let x0, let x1, let pop): drawBench(x0, x1, pop: pop)
        }
    }

    static func drawPerson(_ p: PhotoPerson) {
        let floor = PhotoPlan.floor
        guard p.lift > 1.2, let g = NSGraphicsContext.current?.cgContext else {
            FamilyArt.draw(p.member, pose: p.pose, feet: CGPoint(x: p.x, y: floor - p.lift), t: p.t, facing: p.facing, walking: p.walking,
                           seated: p.seated, prop: p.prop, frontHand: p.front, backHand: p.back)
            return
        }
        // in the air: the shadow stays on the floor, smaller the higher they are; the figure is clipped above its soles,
        // so the shadow FamilyArt draws round the feet does not float up with them
        let w = FamilyArt.shoulderHalfWidth(p.member) * (1.15 - min(0.45, p.lift * 0.09))
        NSColor.black.withAlphaComponent(0.2).setFill()
        oval(CGPoint(x: p.x, y: floor + 0.1), w, 0.95).fill()
        g.saveGState()
        g.clip(to: CGRect(x: p.x - 80, y: floor - 120, width: 160, height: 120 - p.lift + 0.12))
        FamilyArt.draw(p.member, pose: p.pose, feet: CGPoint(x: p.x, y: floor - p.lift), t: p.t, facing: p.facing, walking: p.walking,
                       seated: p.seated, prop: p.prop, frontHand: p.front, backHand: p.back)
        g.restoreGState()
    }

    /// A studio bench (its top where FamilyArt's seated poses sit), with a velvet cushion; it pops up from the floor.
    private static func drawBench(_ x0: CGFloat, _ x1: CGFloat, pop: CGFloat) {
        guard pop > 0.01, let g = NSGraphicsContext.current?.cgContext else { return }
        let floor = PhotoPlan.floor, seat = floor - FamilyArt.seatHeight
        g.saveGState()
        g.translateBy(x: 0, y: floor); g.scaleBy(x: 1, y: pop); g.translateBy(x: 0, y: -floor)
        let wood = rgb(0.52, 0.32, 0.20), woodDark = rgb(0.34, 0.20, 0.12)
        for x in [x0 + 1.6, x1 - 1.6] { line(CGPoint(x: x, y: seat + 1.6), CGPoint(x: x, y: floor), woodDark, 1.2) }
        let top = NSBezierPath(roundedRect: NSRect(x: x0, y: seat + 0.6, width: x1 - x0, height: 1.3), xRadius: 0.5, yRadius: 0.5)
        vfill(top, wood, woodDark); stroke(top, ink, 0.35)
        let cushion = NSBezierPath(roundedRect: NSRect(x: x0 + 0.6, y: seat - 0.2, width: x1 - x0 - 1.2, height: 1.1), xRadius: 0.55, yRadius: 0.55)
        vfill(cushion, rgb(0.82, 0.24, 0.34), rgb(0.56, 0.10, 0.20)); stroke(cushion, ink, 0.3)
        g.restoreGState()
    }

    // MARK: The countdown

    static let digitFont: NSFont = {
        let base = NSFont.systemFont(ofSize: 19, weight: .heavy)
        if let d = base.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: d, size: 19) { return f }
        return base
    }()

    /// 3, 2, 1: the number pops in big, a ring runs round with its second.
    private static func drawDigit(_ n: Int, pop: CGFloat, ring: CGFloat, at c: CGPoint) {
        let color = n == 1 ? pink : (n == 2 ? rgb(1.0, 0.82, 0.42) : cream)
        glow(c, 13, color, 0.35)
        let track = NSBezierPath(ovalIn: NSRect(x: c.x - 9.6, y: c.y - 9.6, width: 19.2, height: 19.2))
        stroke(track, NSColor.white.withAlphaComponent(0.16), 1.4)
        if ring > 0.005 {
            let arc = NSBezierPath()
            arc.appendArc(withCenter: c, radius: 9.6, startAngle: -90, endAngle: -90 + 360 * ring, clockwise: false)
            stroke(arc, color, 1.4)
        }
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let k = 1.45 - 0.45 * pop
        g.saveGState()
        g.setAlpha(min(1, 0.3 + pop))
        g.translateBy(x: c.x, y: c.y); g.scaleBy(x: k, y: k)
        let s = "\(n)" as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: digitFont, .foregroundColor: color, .strokeColor: ink, .strokeWidth: -5.0]
        let size = s.size(withAttributes: attrs)
        s.draw(at: NSPoint(x: -size.width / 2, y: -digitFont.capHeight / 2 - (digitFont.ascender - digitFont.capHeight)), withAttributes: attrs)
        g.restoreGState()
    }

    /// Waiting: a faint ring with a little camera in it where the countdown will be (the studio is the button).
    private static func drawShutterHint(at c: CGPoint) {
        let ring = NSBezierPath(ovalIn: NSRect(x: c.x - 9.6, y: c.y - 9.6, width: 19.2, height: 19.2))
        stroke(ring, cream.withAlphaComponent(0.26), 1.2)
        let body = NSBezierPath(roundedRect: NSRect(x: c.x - 4.6, y: c.y - 2.4, width: 9.2, height: 6.2), xRadius: 1.4, yRadius: 1.4)
        cream.withAlphaComponent(0.5).setFill(); body.fill()
        let bump = NSBezierPath(roundedRect: NSRect(x: c.x - 2.0, y: c.y - 3.8, width: 4.0, height: 2.0), xRadius: 0.7, yRadius: 0.7)
        bump.fill()
        rgb(0.16, 0.08, 0.18, 0.9).setFill(); oval(CGPoint(x: c.x, y: c.y + 0.7), 2.1, 2.1).fill()
        cream.withAlphaComponent(0.55).setFill(); oval(CGPoint(x: c.x, y: c.y + 0.7), 1.2, 1.2).fill()
        pink.withAlphaComponent(0.8).setFill(); oval(CGPoint(x: c.x + 3.1, y: c.y - 1.0), 0.5, 0.5).fill()
    }

    // MARK: The flash

    /// White over the whole bar, fading as a wave that runs outward from the camera.
    static func flashAlpha(_ d: Double, x: CGFloat, _ L: PhotoLayout) -> CGFloat {
        guard d < 0.55 else { return 0 }
        let far = max(L.cameraX, L.width - L.cameraX)
        let start = 0.05 + 0.24 * Double(abs(x - L.cameraX) / far)
        return 1 - ease(CGFloat((d - start) / 0.16))
    }

    private static func drawFlash(_ d: Double, _ L: PhotoLayout) {
        guard d < 0.55, let g = NSGraphicsContext.current?.cgContext else { return }
        let n = 24
        var colors: [CGColor] = [], locs: [CGFloat] = []
        for i in 0...n {
            let u = CGFloat(i) / CGFloat(n)
            colors.append(NSColor(srgbRed: 1, green: 1, blue: 0.97, alpha: flashAlpha(d, x: u * L.width, L)).cgColor)
            locs.append(u)
        }
        let grad = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locs)!
        g.drawLinearGradient(grad, start: .zero, end: CGPoint(x: L.width, y: 0), options: [])
    }

    /// The spots a flash leaves in your eyes: soft green and magenta blobs that drift and fade.
    private static func drawAfterimages(_ d: Double, _ L: PhotoLayout, seed: Int) {
        let a = CGFloat(min(max((d - 0.2) / 0.15, 0), 1)) * (1 - ease(CGFloat((d - 0.45) / 1.1)))
        guard a > 0.01, let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.setBlendMode(.plusLighter)
        var r = PhotoRandom(seed: seed ^ 0xF1A5)
        let tints = [rgb(0.55, 1.0, 0.65), rgb(1.0, 0.45, 0.95)]
        for i in 0..<5 {
            let p = CGPoint(x: CGFloat(r.range(0.08, 0.92)) * L.width, y: CGFloat(r.range(6, 24)) + CGFloat(d) * 2.5)
            let c = tints[i % 2], rad = CGFloat(r.range(7, 13))
            g.drawRadialGradient(gradient([c.withAlphaComponent(0.28 * a), c.withAlphaComponent(0.1 * a), c.withAlphaComponent(0)], [0, 0.6, 1]),
                                 startCenter: p, startRadius: 0, endCenter: p, endRadius: rad, options: [])
        }
        g.restoreGState()
    }

    // MARK: Photos

    /// Studio dimmed behind a photo held up.
    private static func dim(_ L: PhotoLayout, _ a: CGFloat) {
        guard a > 0.005 else { return }
        rgb(0.03, 0.01, 0.06, a).setFill()
        NSRect(x: L.studio.minX, y: 0, width: L.studio.width, height: PhotoLayout.height).fill()
    }

    /// A photo's picture at scale k (points a picture unit), from the cache (rendered once at >= 2x).
    static func picture(_ plan: PhotoPlan, k: CGFloat, scale: CGFloat) -> CGImage? {
        let px = max(minimumCacheScale, scale)
        let key = "\(plan.seed)/\(Int((k * 1000).rounded()))/\(Int((px * 100).rounded()))"
        if let p = pictures[key] { return p.image }
        guard let img = renderPicture(plan, k: k, scale: px) else { return nil }
        if pictures.count > 72 { pictures.removeAll() }
        pictures[key] = (img, CGFloat(img.width) / (PhotoPlan.pictureWidth * k))
        return img
    }

    /// The photo itself: the set's middle (the painted sea, the rug, the floor) and everyone in their pose at the
    /// shutter, at k points a picture unit, at `scale` pixels a point (never under 2).
    static func renderPicture(_ plan: PhotoPlan, k: CGFloat, scale: CGFloat) -> CGImage? {
        let W = PhotoPlan.pictureWidth * k, H = PhotoPlan.pictureHeight * k
        let px = max(minimumCacheScale, scale)
        let pw = Int((W * px).rounded(.up)), ph = Int((H * px).rounded(.up))
        guard pw > 0, ph > 0, let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: CGFloat(pw) / W, y: CGFloat(ph) / H)
        ctx.translateBy(x: 0, y: H); ctx.scaleBy(x: 1, y: -1)
        ctx.scaleBy(x: k, y: k)
        ctx.translateBy(x: PhotoPlan.pictureWidth / 2, y: -PhotoPlan.pictureTop)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        let half = PhotoPlan.pictureWidth / 2
        drawFloor(cx: 0, from: -half - 1, to: half + 1)
        glow(CGPoint(x: 0, y: 27), 70, warmLight, 0.10)
        drawSet(cx: 0, half: 60, photo: true)
        for d in plan.figures(centre: 0) { drawFigure(d) }
        // a photo's own light: a touch warm, a soft vignette
        let r = CGRect(x: -half, y: PhotoPlan.pictureTop, width: PhotoPlan.pictureWidth, height: PhotoPlan.pictureHeight)
        rgb(1.0, 0.86, 0.62, 0.06).setFill(); NSBezierPath(rect: r).fill()
        let c = CGPoint(x: 0, y: r.midY)
        ctx.saveGState()
        ctx.translateBy(x: c.x, y: c.y); ctx.scaleBy(x: 1, y: r.height / r.width)
        ctx.drawRadialGradient(gradient([rgb(0, 0, 0, 0), rgb(0, 0, 0, 0), rgb(0.06, 0.02, 0.08, 0.32)], [0, 0.62, 1]),
                               startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: r.width * 0.56, options: [.drawsAfterEndLocation])
        ctx.restoreGState()
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    /// Room round a cached card for its shadow.
    private static let cardMargin: CGFloat = 2.5

    /// A photo on the line: its card pre-drawn once (>= 2x) and only turned and placed here.
    static func drawHangingCard(_ plan: PhotoPlan, card: PhotoStudio.Card, scale: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let px = max(minimumCacheScale, scale)
        let key = "\(plan.seed)/\(Int((card.k * 1000).rounded()))/\(Int((px * 100).rounded()))"
        let size = PhotoCard.size(card.k)
        let box = CGSize(width: size.width + 2 * cardMargin, height: size.height + 2 * cardMargin)
        if cards[key] == nil {
            let flat = PhotoStudio.Card(centre: CGPoint(x: box.width / 2, y: box.height / 2), k: card.k, frame: 1, angle: 0)
            guard let img = render(box, scale: px, { drawCard(plan, card: flat, scale: px) }) else { drawCard(plan, card: card, scale: scale); return }
            if cards.count > 72 { cards.removeAll() }
            cards[key] = (img, CGFloat(img.width) / box.width)
        }
        let c = cards[key]!
        g.saveGState()
        g.translateBy(x: card.centre.x, y: card.centre.y)
        g.rotate(by: card.angle)
        blit(c.image, scale: c.scale, at: CGPoint(x: -box.width / 2, y: -box.height / 2), in: g)
        g.restoreGState()
    }

    /// An instant photo: a soft shadow, the warm white card (its frame growing in with `card.frame`), the picture, a
    /// gloss. `develop` < 1: still pale from the flash.
    static func drawCard(_ plan: PhotoPlan, card: PhotoStudio.Card, scale: CGFloat, develop: CGFloat = 1) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let e = card.frame, k = card.k
        let size = PhotoCard.size(k, frame: e)
        let b = PhotoCard.border * e * k
        // the picture from the nearest size made at least as big (a size in between is drawn down, never up)
        let imageK: CGFloat = k > PhotoCard.bigK + 0.002 ? 1 : (k > PhotoCard.albumK + 0.002 ? PhotoCard.bigK : PhotoCard.albumK)
        let img = picture(plan, k: imageK, scale: scale)
        g.saveGState()
        g.translateBy(x: card.centre.x, y: card.centre.y)
        g.rotate(by: card.angle)
        let r = NSRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
        if e > 0.01 {
            for i in 0..<3 {
                let d = CGFloat(i) * 0.5
                NSColor.black.withAlphaComponent(0.13 * e).setFill()
                NSBezierPath(roundedRect: r.offsetBy(dx: 0.6, dy: 0.9).insetBy(dx: -d, dy: -d), xRadius: 1 + d, yRadius: 1 + d).fill()
            }
            let path = NSBezierPath(roundedRect: r, xRadius: 0.8, yRadius: 0.8)
            vfill(path, cardTop, cardLow)
            NSColor(white: 0.5, alpha: 0.55 * e).setStroke(); path.lineWidth = 0.3; path.stroke()
        }
        let pic = NSRect(x: r.minX + b, y: r.minY + b, width: PhotoPlan.pictureWidth * k, height: PhotoPlan.pictureHeight * k)
        if let img {
            g.saveGState()
            g.interpolationQuality = .high
            g.translateBy(x: pic.minX, y: pic.maxY); g.scaleBy(x: 1, y: -1)
            g.draw(img, in: CGRect(origin: .zero, size: pic.size))
            g.restoreGState()
        }
        if develop < 1 { NSColor(srgbRed: 1, green: 1, blue: 0.97, alpha: 0.85 * (1 - develop)).setFill(); NSBezierPath(rect: pic).fill() }
        if e > 0.01 {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: pic).addClip()
            let sheen = NSBezierPath()
            sheen.move(to: P(pic.minX + pic.width * 0.56, pic.minY)); sheen.line(to: P(pic.minX + pic.width * 0.68, pic.minY))
            sheen.line(to: P(pic.minX + pic.width * 0.50, pic.maxY)); sheen.line(to: P(pic.minX + pic.width * 0.38, pic.maxY)); sheen.close()
            NSColor.white.withAlphaComponent(0.07 * e).setFill(); sheen.fill()
            NSGraphicsContext.restoreGraphicsState()
            NSColor(white: 0, alpha: 0.18 * e).setStroke()
            let edge = NSBezierPath(rect: pic.insetBy(dx: 0.1, dy: 0.1)); edge.lineWidth = 0.2; edge.stroke()
        }
        g.restoreGState()
    }

    /// The caption, handwritten beside the photo held up, revealed left to right, and the date under it.
    private static func drawCaption(_ caption: String, _ date: String, L: PhotoLayout, reveal: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let x0 = L.cx + PhotoCard.size(PhotoCard.bigK).width / 2 + 6
        let x1 = L.studio.maxX - PhotoLayout.curtain - 3
        let room = x1 - x0
        guard room > 30 else { return }
        var size: CGFloat = 10.5
        var font = SnapArt.captionFont(size: size)
        var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: cream]
        let s = caption as NSString
        while s.size(withAttributes: attrs).width > room && size > 7 {
            size -= 0.5; font = SnapArt.captionFont(size: size); attrs[.font] = font
        }
        let w = min(room, s.size(withAttributes: attrs).width)
        g.saveGState()
        g.clip(to: CGRect(x: x0 - 1, y: 0, width: (w + 2) * reveal, height: 30))
        let baseline: CGFloat = 13.4
        s.draw(at: NSPoint(x: x0, y: baseline - font.ascender), withAttributes: attrs)
        let swoosh = NSBezierPath()
        swoosh.move(to: P(x0 + 1, baseline + 2.0)); swoosh.curve(to: P(x0 + w, baseline + 1.4), controlPoint1: P(x0 + w * 0.3, baseline + 3.0), controlPoint2: P(x0 + w * 0.7, baseline + 0.8))
        stroke(swoosh, pink.withAlphaComponent(0.85), 0.7)
        g.restoreGState()
        let df = NSFont.systemFont(ofSize: 7, weight: .semibold)
        let da: [NSAttributedString.Key: Any] = [.font: df, .foregroundColor: NSColor.white.withAlphaComponent(0.72 * reveal)]
        var d = date as NSString
        if d.size(withAttributes: da).width > room, let short = date.components(separatedBy: "  ·  ").first { d = short as NSString }
        d.draw(at: NSPoint(x: x0, y: 23.2 - df.ascender), withAttributes: da)
    }

    /// "Today · 21:14", "Yesterday · 09:02", "Sat 12 Oct · 21:14", or with the year when it is another year's.
    static func dateLine(_ d: Date, now: Date, calendar: Calendar = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = calendar.timeZone
        f.dateFormat = "HH:mm"
        let time = f.string(from: d)
        if calendar.isDate(d, inSameDayAs: now) { return "Today · \(time)" }
        if let y = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(d, inSameDayAs: y) { return "Yesterday · \(time)" }
        if calendar.component(.year, from: d) == calendar.component(.year, from: now) {
            f.dateFormat = "EEE d MMM"
            return "\(f.string(from: d)) · \(time)"
        }
        f.dateFormat = "d MMM yyyy"
        return f.string(from: d)
    }
}

// MARK: - One tap, one action

/// The bar may tell the view about a tap twice: when the finger lands (touchesBegan, if touches reach the view) and
/// when it lifts (the button's action, always). Exactly Piano.swift's pattern: nothing acts on the landing here; the
/// lift acts (the touch's own, or the release action if no touches came), and the release that follows a lift that
/// already acted is recognised and dropped. A DRAG (the album's line) claims its touch: neither its lift nor its
/// release is a tap. A touch is matched by its identity, else by where it landed or where the finger last was.
struct PhotoTapTracker {

    struct Touch {
        var x: CGFloat
        var lastX: CGFloat
        var at: Double
        var id: AnyHashable?
        var acted: Bool
        var endedAt: Double?
    }

    static let tolerance: CGFloat = 16
    /// A landing held longer than this is forgotten (a drag's, much later).
    static let holdLimit = 4.0
    static let dragLimit = 60.0
    /// After the finger lifted, its release action still belongs to it for this long.
    static let releaseGrace = 1.0

    private(set) var touches: [Touch] = []

    mutating func down(x: CGFloat, at t: Double, id: AnyHashable?, actsNow: Bool) {
        prune(at: t)
        touches.append(Touch(x: x, lastX: x, at: t, id: id, acted: actsNow, endedAt: nil))
    }

    /// The finger moved.
    mutating func move(x: CGFloat, id: AnyHashable?, at t: Double) {
        if let i = find(x: x, id: id, open: true) { touches[i].lastX = x }
    }

    /// This touch is a drag: it is not a tap, whichever way its end arrives.
    mutating func claim(id: AnyHashable?, x: CGFloat) {
        if let i = find(x: x, id: id, open: true) { touches[i].acted = true }
    }

    /// A finger lifted (or was cancelled). Returns where to act now, if its landing has not acted yet.
    mutating func up(x: CGFloat?, id: AnyHashable?, at t: Double, cancelled: Bool) -> CGFloat? {
        prune(at: t)
        guard let i = find(x: x, id: id, open: true) else { return nil }
        touches[i].endedAt = t
        if let x { touches[i].lastX = x }
        guard !touches[i].acted, !cancelled else { return nil }
        touches[i].acted = true
        return touches[i].x
    }

    /// The button's action (the release): returns where to act, or nil if a touch already handled this tap.
    mutating func release(x: CGFloat?, at t: Double) -> CGFloat? {
        prune(at: t)
        guard let i = find(x: x, id: nil, open: false) else { return x }
        let touch = touches.remove(at: i)
        return touch.acted ? nil : touch.x
    }

    private func find(x: CGFloat?, id: AnyHashable?, open: Bool) -> Int? {
        if let id, let i = touches.firstIndex(where: { $0.id == id && (!open || $0.endedAt == nil) }) { return i }
        let candidates = touches.indices.filter { !open || touches[$0].endedAt == nil }
        guard let x else { return candidates.first }
        func d(_ i: Int) -> CGFloat { min(abs(touches[i].x - x), abs(touches[i].lastX - x)) }
        return candidates.filter { d($0) <= Self.tolerance }.min { d($0) < d($1) }
    }

    private mutating func prune(at t: Double) {
        touches.removeAll { t - $0.at > ($0.acted ? Self.dragLimit : Self.holdLimit) || ($0.endedAt.map { t - $0 > Self.releaseGrace } ?? false) }
    }
}

// MARK: - The view

final class FamilyPhotoView: NSButton, BarGame {

    /// What the full bar gives on her Mac; anything from 572 works.
    static let preferredWidth: CGFloat = 988
    static let minimumWidth: CGFloat = 572
    static let fps: Double = 60
    /// Ask the bar for the touches themselves (the album's drag). false: taps through the release alone.
    static var asksForTouches = true
    static var sawTouchDown = false
    static var toldReleaseOnly = false

    var onExit: (() -> Void)?
    var onTouch: (() -> Void)?
    var onHaptic: ((Bool) -> Void)?
    /// Frames drawn since the view was made: on the real bar, the proof it is on screen.
    private(set) var framesDrawn = 0
    /// The clock; the preview replaces it and calls tick() itself.
    var now: () -> CFTimeInterval = { CACurrentMediaTime() }
    /// The wall clock (the date on a photo).
    var today: () -> Date = { Date() }
    /// Transitions only (open, countdown, a photo taken, the album paged or a photo held up, closed). Never the date.
    var log: (String) -> Void = { Log.write($0) }
    /// Where the album is kept (the preview swaps in its own store). Read when the view first opens.
    var defaults: UserDefaults = .standard
    /// The dice for new photos (the preview makes them repeatable).
    var random: () -> UInt64 = { UInt64.random(in: 0 ... UInt64.max) }

    let studio = PhotoStudio()
    private(set) var tracker = PhotoTapTracker()
    private var timer: Timer?
    private var opened = false
    private var drag: (id: AnyHashable?, x0: CGFloat, offset0: CGFloat, lastX: CGFloat, lastT: Double, velocity: CGFloat, moving: Bool)?
    private var releaseTaps = 0
    private var toldNoPosition = false
    private var toldDrag = false
    private(set) var shotsThisVisit = 0

    /// Off screen: no timers at all; whatever was under way finishes at once. The app sets it whenever the photo
    /// studio is not what she sees.
    var paused = true {
        didSet {
            guard paused != oldValue else { return }
            if paused { close() } else { open() }
        }
    }

    /// A frame clock is running (only while something moves).
    var isTicking: Bool { timer != nil }
    var frameInterval: TimeInterval? { timer?.timeInterval }

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: PhotoLayout.height) }

    /// ALL the setup is here: the app builds the view with `FamilyPhotoView()` (the convenience init below), and any
    /// other way in (NSButton's own initializers) lands here too, so the button always has its action.
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
        if Self.asksForTouches { allowedTouchTypes = [.direct] }
        studio.date = { [weak self] in self?.today() ?? Date() }
    }

    required init?(coder: NSCoder) { fatalError("FamilyPhotoView is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: FamilyPhotoView.preferredWidth, height: PhotoLayout.height))
    }

    deinit { timer?.invalidate() }

    // MARK: Open and close

    private func open() {
        let t = now()
        studio.setWidth(bounds.width)
        if !opened {
            opened = true
            let saved = FamilyPhotoAlbum.load(defaults)
            studio.open(saved, seed: Int(random() % 1_000_000) + 1, at: t)
            log("photo: open at \(Int(bounds.width)) pt, \(saved.count) photo\(saved.count == 1 ? "" : "s") in the album")
        } else {
            log("photo: back on the bar")
        }
        handle(studio.advance(to: t))
        updateTimer()
        needsDisplay = true
    }

    private func close() {
        studio.pause(at: now())
        drag = nil
        tracker = PhotoTapTracker()
        timer?.invalidate(); timer = nil
        log("photo: closed, \(shotsThisVisit) photo\(shotsThisVisit == 1 ? "" : "s") taken")
        needsDisplay = true
    }

    private func handle(_ events: [PhotoEvent]) {
        for e in events {
            switch e {
            case .gathered: break
            case .digit: onHaptic?(false)
            case .shutter(let p):
                onHaptic?(true)
                let saved = FamilyPhotoAlbum.adding(p, to: FamilyPhotoAlbum.load(defaults))
                FamilyPhotoAlbum.save(saved, defaults)
                shotsThisVisit += 1
                log("photo: snapped (\(studio.plan(for: p.seed).theme.rawValue)), \(saved.count) in the album")
            case .landed: break
            }
        }
    }

    // MARK: Input: the touches (if the bar sends them) and the release (the button's action, always)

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

    /// Fingers landed (the preview calls this directly). Nothing acts yet; on the album's line it may become a drag.
    func touchDown(_ list: [(x: CGFloat, id: AnyHashable?)]) {
        guard !list.isEmpty else { return }
        if !Self.sawTouchDown { Self.sawTouchDown = true; log("photo: touch-down input works") }
        onTouch?()
        if paused { paused = false }                       // a touch means she can see it
        let t = now()
        studio.setWidth(bounds.width)
        for touch in list {
            tracker.down(x: touch.x, at: t, id: touch.id, actsNow: false)
            if drag == nil, studio.canDrag(at: touch.x, t: t) {
                drag = (touch.id, touch.x, studio.stripOffset(at: t), touch.x, t, 0, false)
            }
        }
    }

    /// Fingers moved (the preview calls this directly): past 6 pt along the line it is a drag, and the line follows.
    func touchMoved(_ list: [(x: CGFloat, id: AnyHashable?)]) {
        let t = now()
        for touch in list {
            tracker.move(x: touch.x, id: touch.id, at: t)
            guard var d = drag, d.id == touch.id else { continue }
            let dt = max(1.0 / 240, t - d.lastT)
            d.velocity = d.velocity * 0.45 + (touch.x - d.lastX) / CGFloat(dt) * 0.55
            d.lastX = touch.x
            d.lastT = t
            if !d.moving && abs(touch.x - d.x0) > 6 {
                d.moving = true
                tracker.claim(id: touch.id, x: touch.x)
                studio.beginDrag(at: t)
                if !toldDrag { toldDrag = true; log("photo: the album was dragged") }
            }
            if d.moving { studio.drag(to: d.offset0 - (touch.x - d.x0) / studio.layout.slotW, velocity: d.velocity, at: t) }
            drag = d
        }
        if drag?.moving == true { updateTimer(); needsDisplay = true }
    }

    /// Fingers lifted (the preview calls this directly): a drag lets go, a tap acts.
    func touchUp(_ list: [(x: CGFloat, id: AnyHashable?)], cancelled: Bool) {
        let t = now()
        for touch in list {
            if let d = drag, d.id == touch.id {
                if d.moving { studio.endDrag(at: t) }
                drag = nil
            }
            if let x = tracker.up(x: touch.x, id: touch.id, at: t, cancelled: cancelled) { act(at: x, t: t) }
        }
        handle(studio.advance(to: t))
        updateTimer()
        needsDisplay = true
    }

    @objc private func tapped() {
        release(atX: PianoView.x(of: NSApp.currentEvent, in: self))
    }

    /// The button's action: a tap ended at x (nil: the bar did not say where). The preview calls this directly.
    func release(atX x: CGFloat?) {
        onTouch?()
        if paused { paused = false }
        let t = now()
        if x == nil && !toldNoPosition {
            toldNoPosition = true
            log("photo: a tap without a position (event type \(NSApp.currentEvent.map { String($0.type.rawValue) } ?? "none"))")
        }
        guard let ax = tracker.release(x: x, at: t) else { return }      // a touch already acted (or it was a drag)
        if !Self.sawTouchDown {
            releaseTaps += 1
            if releaseTaps >= 3 && !Self.toldReleaseOnly { Self.toldReleaseOnly = true; log("photo: release-only input (3 taps, no touch-down)") }
        }
        act(at: ax, t: t)
    }

    private func act(at x: CGFloat, t: Double) {
        studio.setWidth(bounds.width)
        switch studio.tap(at: x, t: t) {
        case .exit:
            onExit?()
        case .photo:
            let seed = FamilyPhotoAlbum.nextSeed(after: FamilyPhotoAlbum.load(defaults), random: random)
            if studio.startCountdown(seed: seed, at: t) { log("photo: countdown (\(studio.plan?.theme.rawValue ?? "?"))") }
        case .page(let o):
            onHaptic?(false)
            log("photo: album from \(o + 1) of \(studio.album.count)")
        case .view(let i):
            log("photo: holding up \(i + 1) of \(studio.album.count)")
        case .close, .none:
            break
        }
        handle(studio.advance(to: t))
        updateTimer()
        needsDisplay = true
    }

    // MARK: Clock: 60 fps only while something moves; nothing when still, idle, finished or paused. Everything drawn
    // comes from the time (never from a count of frames): more frames, never faster.

    private func updateTimer() {
        let want = !paused && studio.isAnimating(at: now())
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
        studio.setWidth(bounds.width)
        handle(studio.advance(to: now()))
        needsDisplay = true
        updateTimer()
    }

    // MARK: Draw

    /// The bar is TOP-DOWN. Whatever the host does, draw in that space.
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
        studio.setWidth(bounds.width)
        PhotoArt.draw(studio, at: now(), today: today(), in: bounds, backingScale: window?.backingScaleFactor ?? 0)
    }
}
