import Cocoa

// ===========================================================================
// The hospital's world (src/Hospital.swift draws it): pure logic, no clock of its own, so the preview can run it on a
// simulated clock and render any moment.
//
//   HospitalDept      the departments, left to right: café, maternity, pharmacy, the lift, ICU, OR, lab, radiology, ER,
//                     the ambulance bay (Ahmad's list, read from the right end)
//   HospitalLayout    where each one is for a width: all ten at 988 pt; at 572 (the idle screen beside the Control Strip)
//                     the ones that matter most, squeezed a little (never under each one's minimum)
//   HospitalClock     the real time: day (07-19), evening, night (23-06); busier by day
//   FolkScript        a person's day as a loop of legs (walk to x, stay doing something, out of sight upstairs)
//   HospitalCast      everyone, built from the layout and the time: ~60 people by day, ~25 at night
//   HospitalLayal     Dr. Layal on her rounds, and taking the long way round to wherever she is called
//   HospitalAmbulance the Red Cross unit backing in, unloading, driving off
//   HospitalStories   the line a tap on a department tells
//   HospitalScene     the camera (a zoom into a department), the focus, taps and drags
//
// Positions inside a department are fractions of its width (HU), so the art and the people agree at any width.
// ===========================================================================

enum HospitalDept: Int, CaseIterable {
    case cafe, maternity, pharmacy, elevator, icu, or, lab, xray, er, bay

    /// Its width on her 988 pt bar (before a stretch), and the least it can live with.
    var natural: CGFloat { [104, 100, 66, 26, 104, 112, 86, 96, 132, 112][rawValue] }
    var minimum: CGFloat { [80, 78, 54, 26, 80, 88, 66, 74, 100, 92][rawValue] }
    /// On a narrow bar the higher numbers go first (the pharmacy, then the lab, then radiology...).
    var dropOrder: Int { [1, 1, 5, 2, 1, 0, 4, 3, 0, 0][rawValue] }

    var title: String {
        switch self {
        case .cafe: return "Café"
        case .maternity: return "Maternity"
        case .pharmacy: return "Pharmacy"
        case .elevator: return "Elevator"
        case .icu: return "ICU"
        case .or: return "OR 2"
        case .lab: return "Lab"
        case .xray: return "Radiology"
        case .er: return "ER"
        case .bay: return "Ambulance bay"
        }
    }
    /// For the log.
    var key: String { ["cafe", "maternity", "pharmacy", "elevator", "icu", "or", "lab", "xray", "er", "bay"][rawValue] }
}

/// Where things are inside a department, as fractions of its width (the art and the cast both read these).
enum HU {
    // café
    static let cafeWindow: (CGFloat, CGFloat) = (0.04, 0.30)
    static let cafeTables: [CGFloat] = [0.16, 0.44]
    static let cafeCounter: (CGFloat, CGFloat) = (0.60, 0.97)
    static let cafeMug: CGFloat = 0.76
    static let cafeMachine: (CGFloat, CGFloat) = (0.84, 0.95)
    // maternity
    static let cribs: [CGFloat] = [0.07, 0.17, 0.27]
    static let momBed: (CGFloat, CGFloat) = (0.48, 0.80)
    static let matWindow: (CGFloat, CGFloat) = (0.60, 0.84)
    // pharmacy
    static let pharmCross: (CGFloat, CGFloat) = (0.05, 0.25)
    static let pharmCounter: (CGFloat, CGFloat) = (0.30, 0.97)
    // ICU
    static let icuBeds: [(CGFloat, CGFloat)] = [(0.04, 0.36), (0.60, 0.94)]
    static let icuMonitors: (CGFloat, CGFloat) = (0.39, 0.57)
    static let icuIV: [CGFloat] = [0.38, 0.58]
    // OR
    static let orDoor: CGFloat = 0.0
    static let orMachine: (CGFloat, CGFloat) = (0.08, 0.20)
    static let orTable: (CGFloat, CGFloat) = (0.28, 0.74)
    static let orLamp: CGFloat = 0.50
    static let orTray: (CGFloat, CGFloat) = (0.80, 0.93)
    // lab
    static let labMicroscope: CGFloat = 0.30
    static let labCentrifuge: CGFloat = 0.49
    static let labRacks: (CGFloat, CGFloat) = (0.60, 0.80)
    static let labScreen: (CGFloat, CGFloat) = (0.85, 0.97)
    // radiology
    static let lightbox: (CGFloat, CGFloat) = (0.04, 0.34)
    static let xrayConsole: (CGFloat, CGFloat) = (0.40, 0.54)
    static let ctRing: CGFloat = 0.80
    static let ctTable: (CGFloat, CGFloat) = (0.50, 0.80)
    // ER
    static let triage: (CGFloat, CGFloat) = (0.02, 0.20)
    static let erClock: CGFloat = 0.255
    static let erBoard: (CGFloat, CGFloat) = (0.30, 0.44)
    static let erChairs: [CGFloat] = [0.27, 0.345, 0.42, 0.495, 0.57, 0.645]
    static let erBay: (CGFloat, CGFloat) = (0.74, 0.97)
    // the ambulance bay
    static let baySign: (CGFloat, CGFloat) = (0.06, 0.56)
    static let bayRear: CGFloat = 0.12
    static let bayLamp: CGFloat = 0.66
    static let bayFlag: CGFloat = 0.82
    static let bayPalm: CGFloat = 0.95
}

struct HospitalLayout: Equatable {
    static let height: CGFloat = 30
    static let backWidth: CGFloat = 28
    /// The ceiling slab's underside, the foot of the back wall, the front edge of the floor slab.
    static let ceiling: CGFloat = 2.4
    static let wallFoot: CGFloat = 24.8
    static let slab: CGFloat = 28.6
    /// Where feet stand: by the back wall (beds, counters, the lift) and along the corridor in front.
    static let backLane: CGFloat = 25.9
    static let frontLane: CGFloat = 28.0

    let width: CGFloat
    let idle: Bool
    /// Where the hospital starts (after the ‹, which the idle screen does not have).
    let left: CGFloat
    let depts: [HospitalDept]
    let rects: [NSRect]

    init(width w: CGFloat, idle: Bool) {
        width = w
        self.idle = idle
        left = idle ? 0 : Self.backWidth
        let room = w - left
        var chosen = HospitalDept.allCases
        while chosen.count > 1 && chosen.reduce(0, { $0 + $1.minimum }) > room {
            let worst = chosen.max { ($0.dropOrder, $0.rawValue) < ($1.dropOrder, $1.rawValue) }!
            chosen.removeAll { $0 == worst }
        }
        depts = chosen
        let nat = chosen.reduce(0) { $0 + $1.natural }, low = chosen.reduce(0) { $0 + $1.minimum }
        var widths: [CGFloat]
        if room >= nat { widths = chosen.map { $0.natural * room / nat } }
        else {
            let f = nat > low ? max(0, (room - low) / (nat - low)) : 0
            widths = chosen.map { $0.minimum + f * ($0.natural - $0.minimum) }
        }
        // whole pixels at 2x (half points), the last one ending exactly at the edge
        var x = left
        var rs: [NSRect] = []
        for (i, wd) in widths.enumerated() {
            let end = i == widths.count - 1 ? w : ((x + wd) * 2).rounded() / 2
            rs.append(NSRect(x: x, y: 0, width: end - x, height: Self.height))
            x = end
        }
        rects = rs
    }

    func has(_ d: HospitalDept) -> Bool { depts.contains(d) }
    func rect(_ d: HospitalDept) -> NSRect? { depts.firstIndex(of: d).map { rects[$0] } }
    /// A point `u` of the way across a department (it must be on this layout).
    func x(_ d: HospitalDept, _ u: CGFloat) -> CGFloat {
        guard let r = rect(d) else { return left }
        return r.minX + u * r.width
    }
    /// The department under bar x (nil over the ‹).
    func dept(at x: CGFloat) -> HospitalDept? {
        guard x >= left else { return nil }
        for (i, r) in rects.enumerated() where x < r.maxX { return depts[i] }
        return depts.last
    }
}

/// The real time, as the hospital lives it.
struct HospitalClock: Equatable {
    enum Tier: Int { case day, evening, night }
    let minuteOfDay: Int

    init(minuteOfDay m: Int) { minuteOfDay = ((m % 1440) + 1440) % 1440 }
    init(date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        self.init(minuteOfDay: (c.hour ?? 12) * 60 + (c.minute ?? 0))
    }

    var hour: Double { Double(minuteOfDay) / 60 }
    /// Day 07:00-18:59 (busy), evening 19:00-22:59 and 06:00-06:59, night 23:00-05:59 (the night shift).
    var tier: Tier {
        let h = minuteOfDay / 60
        if h >= 7 && h < 19 { return .day }
        if h >= 23 || h < 6 { return .night }
        return .evening
    }
    var isNight: Bool { tier == .night }
}

// MARK: - A person's loop

enum FolkAct: Equatable {
    case walk, run, push, pushStand, stand, sit, doze, reach, work, wave, talk, hold, mop, desk
    var walks: Bool { self == .walk || self == .run || self == .push }
    var pushes: Bool { self == .push || self == .pushStand }
}

struct FolkLeg {
    enum Kind { case walk, stay, hidden }
    var kind: Kind
    var x0: CGFloat
    var x1: CGFloat
    var start: Double
    var dur: Double
    var act: FolkAct
    var facing: CGFloat
    var carry: FolkCarry
    /// In the lift's doorway (drawn inside it, through the gap of its doors).
    var inElevator = false
    /// What is pushed has its passenger on this leg (a wheelchair's patient, the stretcher's).
    var cargo = true
    var end: Double { start + dur }
}

struct FolkScript {
    var legs: [FolkLeg] = []
    var period: Double { max(legs.last?.end ?? 1, 0.1) }

    /// The leg at script time `lt` (already inside [0, period)), by bisection.
    func leg(at lt: Double) -> Int {
        var lo = 0, hi = legs.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if legs[mid].start <= lt { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }
}

struct FolkScriptBuilder {
    private(set) var script = FolkScript()
    private(set) var x: CGFloat
    private(set) var facing: CGFloat
    private(set) var t: Double = 0

    init(at x: CGFloat, facing: CGFloat = 1) { self.x = x; self.facing = facing }

    mutating func walk(to x1: CGFloat, speed: CGFloat, act: FolkAct = .walk, carry: FolkCarry = .none, cargo: Bool = true) {
        let d = abs(x1 - x)
        guard d > 0.01 else { return }
        facing = x1 > x ? 1 : -1
        let dur = Double(d / max(speed, 0.5))
        script.legs.append(FolkLeg(kind: .walk, x0: x, x1: x1, start: t, dur: dur, act: act, facing: facing, carry: carry, cargo: cargo))
        t += dur
        x = x1
    }

    mutating func stay(_ dur: Double, _ act: FolkAct = .stand, facing f: CGFloat? = nil, carry: FolkCarry = .none,
                       inElevator: Bool = false, cargo: Bool = true) {
        if let f { facing = f }
        script.legs.append(FolkLeg(kind: .stay, x0: x, x1: x, start: t, dur: dur, act: act, facing: facing, carry: carry,
                                   inElevator: inElevator, cargo: cargo))
        t += dur
    }

    mutating func hide(_ dur: Double) {
        script.legs.append(FolkLeg(kind: .hidden, x0: x, x1: x, start: t, dur: dur, act: .stand, facing: facing, carry: .none))
        t += dur
    }

    /// Back to where it started (so the loop closes without a jump).
    mutating func walkHome(speed: CGFloat, act: FolkAct = .walk, carry: FolkCarry = .none) {
        if let first = script.legs.first { walk(to: first.x0, speed: speed, act: act, carry: carry) }
    }
}

/// Where someone is and what they are doing at one moment.
struct FolkState {
    var name: String
    var look: FolkLook
    var x: CGFloat
    var feet: CGFloat
    var facing: CGFloat
    var act: FolkAct
    var pose: FolkPose
    var carry: FolkCarry
    var visible: Bool
    var inElevator: Bool
    var cargo: Bool
    var prop: FolkAgent.Prop
    var isLayal = false
}

struct FolkAgent {
    enum Prop {
        case none, cart, ivPole, mopBucket
        case chair(NSColor)
        case wheelchair(FolkLook)
        case stretcher(FolkLook)
        case balloon(NSColor)
    }
    var name: String
    var look: FolkLook
    var lane: CGFloat
    var script: FolkScript
    /// Where in its loop it is at t = 0 (so nobody moves in step).
    var offset: Double = 0
    var prop: Prop = .none
    var seed: Int = 0

    func state(at t: Double) -> FolkState {
        let p = script.period
        var lt = (t + offset).truncatingRemainder(dividingBy: p)
        if lt < 0 { lt += p }
        let leg = script.legs[script.leg(at: lt)]
        return FolkAgent.state(of: leg, at: lt, name: name, look: look, lane: lane, prop: prop, seed: seed)
    }

    static func state(of leg: FolkLeg, at lt: Double, name: String, look: FolkLook, lane: CGFloat, prop: Prop, seed: Int) -> FolkState {
        var x = leg.x0
        if leg.kind == .walk {
            let u = leg.dur > 0 ? min(1, max(0, (lt - leg.start) / leg.dur)) : 1
            x = leg.x0 + (leg.x1 - leg.x0) * CGFloat(u)
        }
        let pose = Self.pose(leg.act, x: x, facing: leg.facing, time: lt, seed: seed, scale: look.scale)
        return FolkState(name: name, look: look, x: x, feet: lane, facing: leg.facing, act: leg.act, pose: pose, carry: leg.carry,
                         visible: leg.kind != .hidden, inElevator: leg.inElevator, cargo: leg.cargo, prop: prop)
    }

    /// The pose frame for an act: walking frames come from the distance covered (the feet never skate), the rest from
    /// the time (a breath, a blink every few seconds, a wave at 2.6 a second).
    static func pose(_ act: FolkAct, x: CGFloat, facing: CGFloat, time t: Double, seed: Int, scale: CGFloat) -> FolkPose {
        let n = FolkPose.walkFrames
        func stepFrame(_ cycle: CGFloat) -> Int {
            let ph = facing * x / (cycle * scale / 0.84) * CGFloat(n)
            let i = Int(floor(ph)) % n
            return i < 0 ? i + n : i
        }
        let blink = (t + Double(seed % 97) * 0.37).truncatingRemainder(dividingBy: 4.3) < 0.14
        func cyc(_ step: Double, _ count: Int) -> Int { Int((t + Double(seed % 13) * 0.11) / step) % count }
        switch act {
        case .walk: return .walk(stepFrame(6.4))
        case .run: return .run(stepFrame(10.5))
        case .push: return .push(stepFrame(5.6))
        case .pushStand: return .pushStand
        case .stand: return blink ? .stand(4) : .stand(cyc(0.65, 4))
        case .sit: return blink ? .sit(2) : .sit(cyc(1.5, 2))
        case .doze: return .doze(cyc(1.6, 2))
        case .reach: return .reach(cyc(0.35, 4))
        case .work: return .work(cyc(0.22, 4))
        case .wave: return .wave(Int(t / 0.064) % 6)
        case .talk: return .talk(cyc(0.3, 4))
        case .hold: return .hold(cyc(0.5, 4))
        case .mop: return .mop(cyc(0.2, 8))
        case .desk: return blink ? .desk(3) : .desk(cyc(0.18, 3))
        }
    }
}

// MARK: - Who is there

enum HospitalLooks {
    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { FolkArt.rgb(r, g, b) }
    static let navy = rgb(0.20, 0.26, 0.46), jeans = rgb(0.26, 0.36, 0.58), black = rgb(0.16, 0.15, 0.20), khaki = rgb(0.62, 0.54, 0.40)
    static let scrubBlue = rgb(0.34, 0.54, 0.90), scrubPink = rgb(0.96, 0.52, 0.70), scrubNavy = rgb(0.22, 0.32, 0.62)
    static let scrubGreen = rgb(0.30, 0.66, 0.50), scrubWine = rgb(0.66, 0.24, 0.36), scrubLilac = rgb(0.62, 0.50, 0.88)
    static let gownTeal = rgb(0.28, 0.64, 0.66), gownGreen = rgb(0.36, 0.66, 0.52), gownBlue = rgb(0.40, 0.58, 0.82)

    static func make(_ id: String, _ f: (inout FolkLook) -> Void) -> FolkLook {
        var l = FolkLook(id); f(&l); return l
    }
    static func scrubs(_ id: String, _ c: NSColor, hair: FolkLook.Hair, hairColor: Int = 1, skin: Int = 1, scarf: NSColor? = nil,
                       glasses: Bool = false, moustache: Bool = false, steth: Bool = false) -> FolkLook {
        make(id) {
            $0.top = .scrubs; $0.topColor = c; $0.legs = FolkArt.darker(c, 0.22); $0.hair = hair; $0.hairColor = hairColor
            $0.skin = skin; if let s = scarf { $0.scarf = s }; $0.glasses = glasses; $0.moustache = moustache; $0.steth = steth
        }
    }
    static func coat(_ id: String, under: NSColor, hair: FolkLook.Hair, hairColor: Int = 1, skin: Int = 1, scarf: NSColor? = nil,
                     glasses: Bool = false, beard: Bool = false, legs: NSColor = rgb(0.30, 0.32, 0.44), steth: Bool = false) -> FolkLook {
        make(id) {
            $0.top = .coat; $0.under = under; $0.legs = legs; $0.hair = hair; $0.hairColor = hairColor; $0.skin = skin
            if let s = scarf { $0.scarf = s }; $0.glasses = glasses; $0.beard = beard; $0.steth = steth
        }
    }
    static func gown(_ id: String, _ c: NSColor, cap: NSColor, skin: Int = 1) -> FolkLook {
        make(id) { $0.top = .gown; $0.topColor = c; $0.legs = FolkArt.darker(c, 0.25); $0.hair = .cap; $0.scarf = cap; $0.mask = true; $0.skin = skin }
    }
    static func patient(_ id: String, hair: FolkLook.Hair = .short, hairColor: Int = 2, skin: Int = 2) -> FolkLook {
        make(id) { $0.top = .patient; $0.hair = hair; $0.hairColor = hairColor; $0.skin = skin; $0.mood = .sleepy }
    }
    static func visitor(_ id: String, _ top: FolkLook.Top, _ c: NSColor, legs: NSColor = jeans, hair: FolkLook.Hair, hairColor: Int = 1,
                        skin: Int = 2, scarf: NSColor? = nil, moustache: Bool = false, beard: Bool = false, glasses: Bool = false,
                        long: Bool = true, mood: DoctorMood = .neutral, scale: CGFloat = 0.84) -> FolkLook {
        make(id) {
            $0.top = top; $0.topColor = c; $0.legs = legs; $0.hair = hair; $0.hairColor = hairColor; $0.skin = skin
            if let s = scarf { $0.scarf = s }; $0.moustache = moustache; $0.beard = beard; $0.glasses = glasses; $0.longSleeves = long
            $0.mood = mood; $0.scale = scale; $0.shoes = top == .dress ? rgb(0.55, 0.20, 0.30) : rgb(0.30, 0.24, 0.22)
        }
    }
}

enum HospitalCast {
    typealias L = HospitalLooks
    static let B = HospitalLayout.backLane, F = HospitalLayout.frontLane

    /// A person who stays put, cycling through a few acts.
    static func stays(_ name: String, _ look: FolkLook, x: CGFloat, lane: CGFloat, facing: CGFloat, _ acts: [(Double, FolkAct, FolkCarry)],
                      offset: Double = 0, seed: Int, prop: FolkAgent.Prop = .none) -> FolkAgent {
        var b = FolkScriptBuilder(at: x, facing: facing)
        for (d, a, c) in acts { b.stay(d, a, facing: facing, carry: c) }
        return FolkAgent(name: name, look: look, lane: lane, script: b.script, offset: offset, prop: prop, seed: seed)
    }

    static func make(_ L0: HospitalLayout, _ clock: HospitalClock) -> [FolkAgent] {
        var cast: [FolkAgent] = []
        let tier = clock.tier
        let busy = tier == .day, night = tier == .night
        var seed = 0
        func add(_ a: FolkAgent) { var a = a; seed += 1; if a.seed == 0 { a.seed = seed * 7 + 3 }; cast.append(a) }
        func x(_ d: HospitalDept, _ u: CGFloat) -> CGFloat { L0.x(d, u) }

        // ---------------------------------------------------------------- the café
        if L0.has(.cafe) {
            let t1 = x(.cafe, HU.cafeTables[0]), t2 = x(.cafe, HU.cafeTables[1])
            if !night {
                add(stays("cafe.teta", L.visitor("cafe.teta", .dress, L.rgb(0.42, 0.30, 0.52), hair: .hijab, skin: 1, scarf: L.rgb(0.86, 0.80, 0.90)),
                          x: t1 - 8.5, lane: B, facing: 1, [(5.5, .sit, .coffee), (3.0, .sit, .none), (4.0, .sit, .coffee)], seed: 11))
                add(stays("cafe.jeddo", L.visitor("cafe.jeddo", .shirt, L.rgb(0.62, 0.42, 0.28), legs: L.khaki, hair: .bald, hairColor: 5, skin: 2, moustache: true, glasses: true),
                          x: t1 + 8.5, lane: B, facing: -1, [(4.0, .sit, .none), (6.0, .sit, .coffee)], offset: 2, seed: 12))
            }
            add(stays("cafe.resident", L.scrubs("cafe.resident", L.scrubBlue, hair: .short, hairColor: 2, skin: 3),
                      x: t2 - 8.5, lane: B, facing: 1, night ? [(30, .doze, .none)] : [(7, .sit, .phone), (4, .sit, .coffee)], seed: 13))
            if busy {
                add(stays("cafe.friend", L.visitor("cafe.friend", .shirt, L.rgb(0.95, 0.66, 0.30), hair: .long, hairColor: 3, skin: 1),
                          x: t2 + 8.5, lane: B, facing: -1, [(5, .sit, .coffee), (5, .sit, .none)], offset: 1, seed: 14))
                add(stays("cafe.queue1", L.coat("cafe.queue1", under: L.scrubGreen, hair: .short, hairColor: 1, skin: 2, beard: true),
                          x: x(.cafe, 0.56), lane: F, facing: 1, [(6, .stand, .none), (3, .talk, .none)], seed: 15))
                add(stays("cafe.queue2", L.scrubs("cafe.queue2", L.scrubPink, hair: .hijab, skin: 1, scarf: L.rgb(0.94, 0.94, 0.97)),
                          x: x(.cafe, 0.47), lane: F, facing: 1, [(8, .stand, .phone), (3, .stand, .none)], offset: 2, seed: 16))
            }
        }

        // ---------------------------------------------------------------- maternity
        if L0.has(.maternity) {
            let bed1 = x(.maternity, HU.momBed.1)
            add(stays("mat.nurse", L.scrubs("mat.nurse", L.scrubPink, hair: .bun, hairColor: 2, skin: 1),
                      x: x(.maternity, 0.33), lane: B, facing: -1, night ? [(9, .hold, .baby(false)), (5, .stand, .none)]
                        : [(6, .hold, .baby(true)), (4, .reach, .none), (5, .stand, .none)], seed: 21))
            if night {
                add(stays("mat.dad", L.visitor("mat.dad", .shirt, L.rgb(0.20, 0.56, 0.60), hair: .short, hairColor: 1, skin: 2, beard: true),
                          x: bed1 + 8, lane: B, facing: -1, [(40, .doze, .none)], seed: 22, prop: .chair(L.rgb(0.62, 0.42, 0.56))))
            } else {
                add(stays("mat.dad", L.visitor("mat.dad", .shirt, L.rgb(0.20, 0.56, 0.60), hair: .short, hairColor: 1, skin: 2, beard: true, mood: .happy),
                          x: x(.maternity, 0.42), lane: F, facing: 1, [(5, .stand, .balloon), (3, .talk, .none), (4, .stand, .balloon)], seed: 22,
                          prop: .balloon(L.rgb(1.0, 0.45, 0.65))))
                add(stays("mat.teta", L.visitor("mat.teta", .dress, L.rgb(0.30, 0.36, 0.62), hair: .bun, hairColor: 5, skin: 1, mood: .happy),
                          x: bed1 + 5, lane: B, facing: -1, [(7, .stand, .flowers), (4, .talk, .none)], offset: 3, seed: 23))
                if busy {
                    add(stays("mat.kid", L.visitor("mat.kid", .dress, L.rgb(1.0, 0.62, 0.30), hair: .ponytail, hairColor: 2, skin: 2, mood: .happy, scale: 0.56),
                              x: x(.maternity, 0.76), lane: F, facing: -1, [(6, .stand, .balloon), (2.5, .wave, .none)], seed: 24,
                              prop: .balloon(L.rgb(0.70, 0.78, 1.0))))
                    add(stays("mat.jeddo", L.visitor("mat.jeddo", .shirt, L.rgb(0.80, 0.72, 0.56), legs: L.rgb(0.36, 0.30, 0.26), hair: .bald, hairColor: 5, skin: 1,
                                                     moustache: true, mood: .happy),
                              x: x(.maternity, 0.95), lane: F, facing: -1, [(30, .sit, .none)], seed: 25, prop: .chair(L.rgb(0.62, 0.42, 0.56))))
                }
            }
        }

        // ---------------------------------------------------------------- the pharmacy
        if L0.has(.pharmacy) {
            add(stays("pharm.pharmacist", L.coat("pharm.pharmacist", under: L.rgb(0.40, 0.70, 0.52), hair: .hijab, skin: 1, scarf: L.rgb(0.95, 0.95, 0.97), glasses: true),
                      x: x(.pharmacy, 0.64), lane: B, facing: -1, night ? [(8, .desk, .none), (4, .stand, .none)]
                        : [(4, .talk, .none), (3, .reach, .none), (4, .stand, .none)], seed: 31))
            if !night {
                add(stays("pharm.client", L.visitor("pharm.client", .shirt, L.rgb(0.80, 0.30, 0.34), hair: .long, hairColor: 2, skin: 2),
                          x: x(.pharmacy, 0.34), lane: F, facing: 1, [(6, .stand, .bag), (3, .talk, .bag)], seed: 32))
            }
            if busy {
                add(stays("pharm.oldman", L.visitor("pharm.oldman", .shirt, L.rgb(0.52, 0.56, 0.62), legs: L.navy, hair: .bald, hairColor: 6, skin: 1, moustache: true),
                          x: x(.pharmacy, 0.14), lane: F, facing: 1, [(10, .stand, .cane)], seed: 33))
            }
        }

        // ---------------------------------------------------------------- ICU
        if L0.has(.icu) {
            add(stays("icu.nurse", L.scrubs("icu.nurse", L.scrubBlue, hair: .short, hairColor: 1, skin: 3, steth: true),
                      x: x(.icu, 0.48), lane: B, facing: 1, [(4, .reach, .none), (4, .stand, .clipboard), (3, .work, .none)], seed: 41))
            if !night {
                add(stays("icu.wife", L.visitor("icu.wife", .dress, L.rgb(0.55, 0.38, 0.30), hair: .hijab, skin: 2, scarf: L.rgb(0.30, 0.36, 0.56)),
                          x: x(.icu, 0.13), lane: F, facing: 1, [(20, .sit, .none)], seed: 42, prop: .chair(L.rgb(0.30, 0.56, 0.62))))
                add(stays("icu.doctor", L.coat("icu.doctor", under: L.scrubNavy, hair: .short, hairColor: 5, skin: 1, glasses: true, steth: true),
                          x: x(.icu, 0.74), lane: F, facing: 1, [(5, .stand, .clipboard), (4, .talk, .clipboard)], seed: 43))
                add(stays("icu.nurse2", L.scrubs("icu.nurse2", L.rgb(0.30, 0.66, 0.70), hair: .ponytail, hairColor: 1, skin: 2),
                          x: x(.icu, 0.88), lane: B, facing: -1, [(4, .work, .none), (5, .stand, .none), (3, .reach, .none)], offset: 1, seed: 44))
            }
        }

        // ---------------------------------------------------------------- OR 2 (busy day and night)
        if L0.has(.or) {
            let t0 = x(.or, HU.orTable.0), t1 = x(.or, HU.orTable.1)
            add(stays("or.anaesth", L.gown("or.anaesth", L.gownBlue, cap: L.rgb(0.90, 0.40, 0.50), skin: 2),
                      x: t0 - 4, lane: B, facing: 1, [(5, .stand, .none), (3, .work, .none)], seed: 51))
            add(stays("or.surgeon", L.gown("or.surgeon", L.gownTeal, cap: L.rgb(0.24, 0.30, 0.60), skin: 1),
                      x: t0 + (t1 - t0) * 0.36, lane: B, facing: 1, [(20, .work, .none)], seed: 52))
            add(stays("or.assistant", L.gown("or.assistant", L.gownTeal, cap: L.rgb(0.95, 0.70, 0.25), skin: 3),
                      x: t0 + (t1 - t0) * 0.70, lane: B, facing: -1, [(9, .work, .none), (2, .stand, .none)], offset: 1.3, seed: 53))
            if !night {
                add(stays("or.scrubnurse", L.gown("or.scrubnurse", L.gownGreen, cap: L.rgb(0.80, 0.50, 0.85), skin: 1),
                          x: x(.or, 0.90), lane: B, facing: -1, [(4, .work, .none), (3, .stand, .none), (2, .reach, .none)], seed: 54))
                var c = FolkScriptBuilder(at: x(.or, 0.76), facing: 1)
                c.stay(4, .stand); c.walk(to: x(.or, 0.97), speed: 6); c.stay(3, .reach, facing: 1); c.walk(to: x(.or, 0.76), speed: 6)
                add(FolkAgent(name: "or.circulator", look: L.make("or.circulator") { $0.top = .scrubs; $0.topColor = L.scrubNavy; $0.legs = FolkArt.darker(L.scrubNavy, 0.22)
                                                                                   $0.hair = .cap; $0.scarf = L.rgb(0.36, 0.70, 0.95); $0.mask = true; $0.skin = 3 },
                              lane: F, script: c.script, offset: 3))
            }
        }

        // ---------------------------------------------------------------- the lab
        if L0.has(.lab) {
            add(stays("lab.tech", L.coat("lab.tech", under: L.scrubLilac, hair: .curly, hairColor: 1, skin: 4, glasses: true),
                      x: x(.lab, HU.labMicroscope - 0.10), lane: B, facing: 1, [(9, .desk, .none), (3, .sit, .none)], seed: 61))
            if !night {
                add(stays("lab.tech2", L.scrubs("lab.tech2", L.scrubLilac, hair: .ponytail, hairColor: 4, skin: 5),
                          x: x(.lab, 0.70), lane: B, facing: 1, [(4, .work, .none), (3, .stand, .tubes)], offset: 2, seed: 62))
                if busy {
                    add(stays("lab.tech3", L.coat("lab.tech3", under: L.rgb(0.95, 0.70, 0.30), hair: .short, hairColor: 2, skin: 3, beard: true),
                              x: x(.lab, 0.88), lane: F, facing: 1, [(7, .desk, .none), (3, .sit, .none)], seed: 63, prop: .chair(L.rgb(0.40, 0.40, 0.55))))
                }
            }
        }

        // ---------------------------------------------------------------- radiology
        if L0.has(.xray) {
            add(stays("xray.radiologist", L.coat("xray.radiologist", under: L.rgb(0.30, 0.40, 0.62), hair: .bob, hairColor: 4, skin: 5),
                      x: x(.xray, 0.355), lane: B, facing: 1, [(8, .desk, .none), (3, .sit, .none)], seed: 71))
            if !night {
                add(stays("xray.tech", L.scrubs("xray.tech", L.scrubNavy, hair: .buzz, hairColor: 1, skin: 3),
                          x: x(.xray, 0.56), lane: F, facing: 1, [(5, .stand, .none), (3, .talk, .none)], seed: 72))
                add(stays("xray.waiting", L.patient("xray.waiting", hair: .curly, hairColor: 2, skin: 4),
                          x: x(.xray, 0.17), lane: F, facing: 1, [(30, .sit, .none)], seed: 73, prop: .chair(L.rgb(0.30, 0.50, 0.80))))
            }
        }

        // ---------------------------------------------------------------- the ER
        if L0.has(.er) {
            let chairs = HU.erChairs.map { x(.er, $0) }
            add(stays("er.triage", L.scrubs("er.triage", L.scrubNavy, hair: .ponytail, hairColor: 1, skin: 2),
                      x: x(.er, 0.075), lane: B, facing: 1, night ? [(60, .doze, .none)] : [(5, .work, .none), (3, .talk, .none), (3, .stand, .none)], seed: 81))
            // the crowded waiting room
            if !night {
                add(stays("er.mum", L.visitor("er.mum", .dress, L.rgb(0.32, 0.50, 0.80), hair: .hijab, skin: 2, scarf: L.rgb(0.30, 0.62, 0.80)),
                          x: chairs[0], lane: B, facing: 1, [(30, .sit, .baby(false))], seed: 82))
                add(stays("er.kid", L.visitor("er.kid", .shirt, L.rgb(0.98, 0.80, 0.25), legs: L.jeans, hair: .short, hairColor: 2, skin: 2, long: false, mood: .happy, scale: 0.56),
                          x: chairs[1], lane: B, facing: 1, [(30, .sit, .balloon)], seed: 83, prop: .balloon(L.rgb(1.0, 0.25, 0.30))))
            }
            add(stays("er.jeddo", L.visitor("er.jeddo", .shirt, L.rgb(0.48, 0.42, 0.36), legs: L.navy, hair: .bald, hairColor: 6, skin: 1, moustache: true, mood: night ? .sleepy : .neutral),
                      x: chairs[2], lane: B, facing: 1, [(30, .sit, .cane)], seed: 84))
            add(stays("er.sling", L.make("er.sling") { $0.top = .shirt; $0.topColor = L.rgb(0.26, 0.60, 0.40); $0.legs = L.black; $0.hair = .short; $0.hairColor = 1
                                                      $0.skin = 3; $0.sling = true; $0.mood = .dismay; $0.longSleeves = false },
                      x: chairs[3], lane: B, facing: 1, [(30, .sit, .none)], seed: 85))
            if !night {
                add(stays("er.teen", L.visitor("er.teen", .shirt, L.rgb(0.70, 0.50, 0.95), legs: L.black, hair: .long, hairColor: 1, skin: 1, scale: 0.76),
                          x: chairs[4], lane: B, facing: 1, [(30, .sit, .phone)], seed: 86))
            }
            if busy {
                add(stays("er.man", L.visitor("er.man", .jacket, L.rgb(0.36, 0.34, 0.40), legs: L.jeans, hair: .short, hairColor: 2, skin: 2, moustache: true),
                          x: chairs[5], lane: B, facing: 1, [(30, .sit, .none)], seed: 87))
                // a dad pacing with his phone
                var b = FolkScriptBuilder(at: x(.er, 0.30), facing: 1)
                b.walk(to: x(.er, 0.60), speed: 9, carry: .phone); b.stay(2.0, .stand, carry: .phone)
                b.walk(to: x(.er, 0.30), speed: 9, carry: .phone); b.stay(2.0, .stand, carry: .phone)
                add(FolkAgent(name: "er.pacer", look: L.visitor("er.pacer", .shirt, L.rgb(0.90, 0.92, 0.95), legs: L.navy, hair: .short, hairColor: 1, skin: 3, beard: true),
                              lane: F, script: b.script, offset: 3))
                // a little boy who will not sit still
                var k = FolkScriptBuilder(at: x(.er, 0.36), facing: 1)
                k.walk(to: x(.er, 0.56), speed: 20, act: .run); k.stay(1.6, .wave, facing: -1)
                k.walk(to: x(.er, 0.36), speed: 20, act: .run); k.stay(2.4, .stand, facing: 1)
                add(FolkAgent(name: "er.runner", look: L.visitor("er.runner", .shirt, L.rgb(0.30, 0.70, 0.95), legs: L.rgb(0.95, 0.60, 0.20), hair: .curly, hairColor: 1,
                                                                 skin: 3, long: false, mood: .happy, scale: 0.52),
                              lane: F, script: k.script, offset: 1.2))
            }
            add(stays("er.doctor", L.scrubs("er.doctor", L.scrubBlue, hair: .bob, hairColor: 2, skin: 1, steth: true),
                      x: x(.er, 0.80), lane: F, facing: 1, [(5, .talk, .none), (4, .stand, .clipboard)], seed: 88))
        }

        // ---------------------------------------------------------------- outside, by the ambulance bay
        if L0.has(.bay) {
            add(stays("bay.guard", L.visitor("bay.guard", .polo, L.navy, legs: L.black, hair: .buzz, hairColor: 1, skin: 3, moustache: true),
                      x: x(.bay, 0.56), lane: B, facing: -1, [(9, .stand, .none), (3, .talk, .none)], seed: 91))
            if busy {
                var b = FolkScriptBuilder(at: x(.bay, 0.68), facing: 1)
                b.stay(4, .stand, facing: -1, carry: .phone); b.walk(to: x(.bay, 0.90), speed: 7, carry: .phone); b.stay(3, .talk)
                b.walk(to: x(.bay, 0.68), speed: 7, carry: .phone)
                add(FolkAgent(name: "bay.caller", look: L.visitor("bay.caller", .shirt, L.rgb(0.95, 0.55, 0.35), legs: L.jeans, hair: .curly, hairColor: 2, skin: 3),
                              lane: B, script: b.script, offset: 5))
                add(stays("bay.volunteer", L.make("bay.volunteer") { $0.top = .jacket; $0.topColor = FolkArt.rgb(0.88, 0.14, 0.20); $0.stripe = FolkArt.rgb(0.92, 0.92, 0.86)
                                                                 $0.legs = L.navy; $0.shoes = L.black; $0.hair = .hijab; $0.scarf = L.rgb(0.20, 0.22, 0.30); $0.skin = 1 },
                          x: x(.bay, 0.47), lane: B, facing: -1, [(6, .stand, .clipboard), (3, .talk, .none)], seed: 92))
            }
        }

        // ---------------------------------------------------------------- the corridor: carts, mops, wheelchairs, visitors
        let lift = L0.has(.elevator) ? x(.elevator, 0.5) : nil
        func route(_ name: String, _ look: FolkLook, from a: CGFloat, to b: CGFloat, speed: CGFloat, act: FolkAct = .walk, carry: FolkCarry = .none,
                   stayA: (Double, FolkAct), stayB: (Double, FolkAct), lane: CGFloat = F, prop: FolkAgent.Prop = .none, offset: Double) {
            var s = FolkScriptBuilder(at: a, facing: b > a ? 1 : -1)
            s.stay(stayA.0, stayA.1, carry: stayA.1.pushes ? .none : carry)
            s.walk(to: b, speed: speed, act: act, carry: carry)
            s.stay(stayB.0, stayB.1, carry: stayB.1.pushes ? .none : carry)
            s.walk(to: a, speed: speed, act: act, carry: carry)
            add(FolkAgent(name: name, look: look, lane: lane, script: s.script, offset: offset, prop: prop))
        }
        /// Up in the lift, out, to a department and back up.
        func visit(_ name: String, _ look: FolkLook, to dx: CGFloat, speed: CGFloat, stay: (Double, FolkAct), carry: FolkCarry = .none,
                   up: Double, lane: CGFloat = B, act: FolkAct = .walk, prop: FolkAgent.Prop = .none, offset: Double, cargoBack: Bool = true) {
            guard let lx = lift else { return }
            var s = FolkScriptBuilder(at: lx, facing: dx > lx ? 1 : -1)
            s.hide(up)
            s.stay(1.1, act.pushes ? .pushStand : .stand, facing: dx > lx ? 1 : -1, carry: carry, inElevator: true)
            s.walk(to: dx, speed: speed, act: act, carry: carry)
            s.stay(stay.0, stay.1, carry: stay.1.pushes ? .none : carry)
            s.walk(to: lx, speed: speed, act: act, carry: carry, cargo: cargoBack)
            s.stay(1.1, act.pushes ? .pushStand : .stand, facing: dx > lx ? -1 : 1, carry: carry, inElevator: true, cargo: cargoBack)
            add(FolkAgent(name: name, look: look, lane: lane, script: s.script, offset: offset, prop: prop))
        }

        if L0.has(.icu) && L0.has(.er) || L0.has(.lab) {
            let a = x(.icu, 0.30)
            let b = L0.has(.lab) ? x(.lab, 0.46) : x(.er, 0.22)
            route("hall.cart", L.scrubs("hall.cart", L.scrubWine, hair: .bun, hairColor: 3, skin: 1), from: a, to: b, speed: 10, act: .push,
                  stayA: (5, .pushStand), stayB: (4, .pushStand), prop: .cart, offset: 0)
        }
        if L0.has(.er) {
            var s = FolkScriptBuilder(at: x(.er, 0.26), facing: 1)
            s.walk(to: x(.er, 0.56), speed: 3.2, act: .mop, carry: .mop); s.stay(1.5, .mop, carry: .mop)
            s.walk(to: x(.er, 0.26), speed: 3.2, act: .mop, carry: .mop); s.stay(1.5, .mop, carry: .mop)
            add(FolkAgent(name: "hall.cleaner", look: L.visitor("hall.cleaner", .polo, L.rgb(0.40, 0.62, 0.64), legs: L.rgb(0.26, 0.36, 0.40), hair: .hijab, skin: 3,
                                                                scarf: L.rgb(0.46, 0.46, 0.52)),
                          lane: F, script: s.script, offset: 0, prop: .mopBucket))
        }
        if L0.has(.xray) {
            visit("hall.porter", L.visitor("hall.porter", .polo, L.rgb(0.26, 0.42, 0.72), legs: L.navy, hair: .short, hairColor: 1, skin: 4),
                  to: x(.xray, 0.30), speed: 8, stay: (9, .pushStand), up: 9, lane: F, act: .push,
                  prop: .wheelchair(L.patient("hall.wheelpatient", hair: .bald, hairColor: 5, skin: 1)), offset: 4)
        } else if L0.has(.icu) {
            visit("hall.porter", L.visitor("hall.porter", .polo, L.rgb(0.26, 0.42, 0.72), legs: L.navy, hair: .short, hairColor: 1, skin: 4),
                  to: x(.icu, 0.80), speed: 8, stay: (8, .pushStand), up: 9, lane: F, act: .push,
                  prop: .wheelchair(L.patient("hall.wheelpatient", hair: .bald, hairColor: 5, skin: 1)), offset: 4)
        }
        if !night && L0.has(.maternity) {
            visit("hall.flowers", L.visitor("hall.flowers", .shirt, L.rgb(0.95, 0.40, 0.55), legs: L.jeans, hair: .long, hairColor: 2, skin: 1, mood: .happy),
                  to: x(.maternity, 0.62), speed: 11, stay: (12, .stand), carry: .flowers, up: 7, offset: 2)
            visit("hall.chocolates", L.visitor("hall.chocolates", .shirt, L.rgb(0.30, 0.30, 0.36), legs: L.khaki, hair: .short, hairColor: 2, skin: 2, moustache: true, mood: .happy),
                  to: x(.maternity, 0.72), speed: 10, stay: (10, .talk), carry: .gift, up: 16, offset: 21)
        }
        if busy && L0.has(.icu) {
            visit("hall.son", L.visitor("hall.son", .jacket, L.rgb(0.86, 0.50, 0.24), legs: L.jeans, hair: .short, hairColor: 1, skin: 2, beard: true),
                  to: x(.icu, 0.24), speed: 10, stay: (14, .stand), up: 11, offset: 33)
        }
        if L0.has(.cafe) && L0.has(.or) {
            route("hall.surgeon", L.scrubs("hall.surgeon", L.scrubGreen, hair: .short, hairColor: 5, skin: 1, glasses: true, moustache: true),
                  from: x(.cafe, 0.56), to: x(.or, 0.86), speed: 12, carry: night ? .none : .coffee,
                  stayA: (6, .stand), stayB: (5, .talk), lane: F, offset: night ? 10 : 40)
        }
        if !night && L0.has(.er) {
            let far = L0.has(.lab) ? x(.lab, 0.34) : x(.icu, 0.62)
            route("hall.resident", L.coat("hall.resident", under: L.scrubPink, hair: .hijab, skin: 2, scarf: L.rgb(0.32, 0.30, 0.52), steth: true),
                  from: x(.er, 0.70), to: far, speed: 12, carry: .clipboard, stayA: (5, .talk), stayB: (5, .stand), lane: B, offset: 12)
        }
        if L0.has(.icu) && L0.has(.pharmacy) {
            route("hall.runner", L.scrubs("hall.runner", L.scrubPink, hair: .ponytail, hairColor: 3, skin: 1),
                  from: x(.icu, 0.66), to: x(.pharmacy, 0.40), speed: 17, carry: .folder, stayA: (6, .stand), stayB: (4, .talk), lane: B, offset: 7)
        }
        if busy && L0.has(.lab) && L0.has(.er) {
            route("hall.courier", L.visitor("hall.courier", .polo, L.rgb(0.32, 0.64, 0.38), legs: L.navy, hair: .buzz, hairColor: 2, skin: 4),
                  from: x(.er, 0.14), to: x(.lab, 0.66), speed: 13, carry: .tubes, stayA: (4, .stand), stayB: (4, .stand), lane: F, offset: 18)
        }
        if busy && L0.has(.maternity) && L0.has(.icu) {
            route("hall.drip", L.patient("hall.drip", hair: .short, hairColor: 5, skin: 1),
                  from: x(.maternity, 0.92), to: x(.icu, 0.10), speed: 4.2, stayA: (5, .stand), stayB: (4, .stand), lane: F, prop: .ivPole, offset: 9)
        }
        if busy && L0.has(.cafe) && L0.has(.maternity) {
            route("hall.tray", L.coat("hall.tray", under: L.scrubBlue, hair: .long, hairColor: 4, skin: 5),
                  from: x(.cafe, 0.62), to: x(.maternity, 0.88), speed: 9, carry: .tray, stayA: (5, .stand), stayB: (3, .stand), lane: F, offset: 5)
        }
        if busy && L0.has(.er) && L0.has(.icu) {
            // two of Layal's juniors, side by side (LAU med students in their short coats)
            for (k, look) in [L.coat("hall.student1", under: L.rgb(0.62, 0.50, 0.88), hair: .bob, hairColor: 3, skin: 5),
                              L.coat("hall.student2", under: L.rgb(0.95, 0.62, 0.30), hair: .short, hairColor: 1, skin: 2, glasses: true)].enumerated() {
                route(look.id, look, from: x(.er, 0.42) + CGFloat(k) * 7, to: x(.icu, 0.30) + CGFloat(k) * 7, speed: 11, carry: k == 0 ? .folder : .none,
                      stayA: (7, .talk), stayB: (8, .stand), lane: B, offset: 26)
            }
        }
        if !night && L0.has(.pharmacy) && L0.has(.or) {
            route("hall.maint", L.visitor("hall.maint", .polo, L.rgb(0.70, 0.62, 0.40), legs: L.rgb(0.30, 0.30, 0.34), hair: .short, hairColor: 5, skin: 2, moustache: true),
                  from: x(.pharmacy, 0.20), to: x(.or, 0.58), speed: 8, carry: .bag, stayA: (6, .work), stayB: (6, .reach), lane: B, offset: 44)
        }
        if night && L0.has(.er) {
            route("hall.nightnurse", L.scrubs("hall.nightnurse", L.scrubNavy, hair: .short, hairColor: 2, skin: 3),
                  from: x(.er, 0.62), to: L0.has(.icu) ? x(.icu, 0.66) : x(.er, 0.30), speed: 9, carry: .folder,
                  stayA: (8, .stand), stayB: (8, .reach), lane: B, offset: 14)
        }
        return cast
    }
}

// MARK: - The ambulance

/// The Lebanese Red Cross unit: it backs in from the right with its lights going, the crew wheels a patient into the ER,
/// hands over, wheels the stretcher back, boards, and it drives off. Then the bay is quiet until the next one.
struct HospitalAmbulance {
    /// AmbulanceArt draws it 26 pt long; here it is 1.4x.
    static let scale: CGFloat = 1.4
    static var length: CGFloat { 26.3 * scale }
    static let arrive = 4.0, doorOpen = 4.4, crewOut = 5.2
    static let crewSpeed: CGFloat = 9
    /// The two of them either side of the stretcher (it spans 6.5-21.5 pt in front of whoever pushes).
    static let crewGap: CGFloat = 28
    static let handOver = 6.8

    let period: Double
    /// The rear bumper's x when it is parked (by the ER's doors), and the right edge of the bar.
    let parked: CGFloat
    let edge: CGFloat
    /// The pusher by the back doors, and where he stops in the ER (the stretcher's middle 9.5 pt to his left).
    let pusherOut: CGFloat
    let pusherIn: CGFloat
    /// When the crew is back on board, the doors shut, it pulls away, it is gone (from the walking distance, at a walk).
    let crewIn: Double
    let doorShut: Double
    let leave: Double
    let gone: Double

    init(_ L: HospitalLayout, night: Bool) {
        period = night ? 84 : 52
        parked = L.x(.bay, HU.bayRear)
        edge = L.width
        pusherOut = parked - 3
        pusherIn = (L.has(.er) ? L.x(.er, 0.64) : parked - 40) + 14
        let walk = Double(abs(pusherOut - pusherIn) / Self.crewSpeed)
        crewIn = Self.crewOut + 1.2 + walk + Self.handOver + 0.6 + walk + 0.5
        doorShut = crewIn + 0.5
        leave = doorShut + 1.2
        gone = leave + 4.5
    }

    struct State { var rear: CGFloat; var visible: Bool; var siren: Int; var door: CGFloat; var moving: Bool; var backing: Bool }

    func state(at t: Double) -> State {
        var u = t.truncatingRemainder(dividingBy: period); if u < 0 { u += period }
        let off = edge + 3
        func ease(_ x: Double) -> CGFloat { let v = CGFloat(min(1, max(0, x))); return v * v * (3 - 2 * v) }
        var s = State(rear: parked, visible: true, siren: -2, door: 0, moving: false, backing: false)
        if u < Self.arrive {
            let k = 1 - pow(1 - u / Self.arrive, 2)                 // backing in, slowing down
            s.rear = off + (parked - off) * CGFloat(k); s.moving = true; s.backing = true
        } else if u < leave {
            s.rear = parked
        } else if u < gone {
            let k = pow((u - leave) / (gone - leave), 2)            // pulling away, faster and faster
            s.rear = parked + (off - parked) * CGFloat(k); s.moving = true
        } else {
            s.visible = false
        }
        if u < 9.5 { s.siren = Int(u / 0.17) % 2 }
        if u >= Self.doorOpen && u < doorShut { s.door = ease((u - Self.doorOpen) / 0.6) * (1 - ease((u - (doorShut - 0.6)) / 0.6)) }
        return s
    }

    /// The crew: B pushes the stretcher in, A walks ahead; after the hand-over A pushes it back out and B leads.
    func crew(_ L: HospitalLayout) -> [FolkAgent] {
        guard L.has(.er) else { return [] }
        let patient = HospitalLooks.patient("bay.patient", hair: .long, hairColor: 2, skin: 2)
        func build(_ pusher: Bool) -> FolkScript {
            var s = FolkScriptBuilder(at: pusher ? pusherOut : pusherOut - Self.crewGap, facing: -1)
            s.hide(Self.crewOut)
            s.stay(1.2, pusher ? .pushStand : .stand, facing: -1)
            s.walk(to: pusher ? pusherIn : pusherIn - Self.crewGap, speed: Self.crewSpeed, act: pusher ? .push : .walk)
            s.stay(Self.handOver / 2, pusher ? .pushStand : .talk, facing: -1)
            s.stay(Self.handOver / 2, pusher ? .stand : .talk, facing: -1, cargo: false)
            s.stay(0.6, pusher ? .stand : .pushStand, facing: 1, cargo: false)
            s.walk(to: pusher ? pusherOut + 1 : pusherOut - Self.crewGap + 1, speed: Self.crewSpeed, act: pusher ? .walk : .push, cargo: false)
            s.stay(max(0.1, crewIn - s.t), pusher ? .stand : .pushStand, facing: 1, cargo: false)
            s.hide(max(0.1, period - crewIn))
            return s.script
        }
        let look = { (id: String, hair: FolkLook.Hair, skin: Int, hc: Int) in
            HospitalLooks.make(id) {
                $0.top = .jacket; $0.topColor = FolkArt.rgb(0.88, 0.14, 0.20); $0.stripe = FolkArt.rgb(0.92, 0.92, 0.86)
                $0.legs = HospitalLooks.navy; $0.shoes = HospitalLooks.black; $0.hair = hair; $0.skin = skin; $0.hairColor = hc
            }
        }
        return [
            FolkAgent(name: "bay.medicB", look: look("bay.medicB", .ponytail, 1, 2), lane: HospitalLayout.frontLane, script: build(true),
                      offset: 0, prop: .stretcher(patient), seed: 97),
            FolkAgent(name: "bay.medicA", look: look("bay.medicA", .buzz, 3, 1), lane: HospitalLayout.frontLane, script: build(false),
                      offset: 0, prop: .stretcher(patient), seed: 98),
        ]
    }
}

// MARK: - Dr. Layal

/// Layal on her rounds: from the ER to the café and back to the ambulance bay and round again, a few seconds at each
/// (a word with the patient in the ER, a film held up in radiology, a look at a tube in the lab, through the OR's door,
/// the monitors in the ICU, the pharmacist, a wave at the babies, a coffee from the mug). Called to a department (a tap
/// on it) she goes straight there, at a run if it is far, and stays while it is in focus; then her rounds go on from it.
final class HospitalLayal {

    enum Mode {
        case rounds(origin: Double)
        case going(to: HospitalDept, fromX: CGFloat, start: Double, speed: CGFloat, thenRounds: Bool)
        case visiting(HospitalDept, since: Double)
    }

    static let stayTime = 6.5
    static let walkSpeed: CGFloat = 12
    let layout: HospitalLayout
    let look = FolkLook.layal
    private(set) var mode: Mode = .rounds(origin: 0)
    private(set) var script = FolkScript()
    /// Where each department's first stop starts in the rounds.
    private var stopStart: [HospitalDept: Double] = [:]
    /// A wave (a tap on her): she stops where she is for it.
    private(set) var waveFrom: Double?
    static let waveTime = 2.4

    init(_ L: HospitalLayout) {
        layout = L
        let stops = L.depts.filter { $0 != .elevator }
        guard !stops.isEmpty else { return }
        let s0 = stops.firstIndex(of: .er) ?? max(0, stops.count - 2)
        var order: [Int] = Array((0...s0).reversed())
        if stops.count > 1 { order += Array(1..<stops.count) }
        if s0 + 1 <= stops.count - 2 { order += Array(((s0 + 1)...(stops.count - 2)).reversed()) }
        var b = FolkScriptBuilder(at: spot(stops[order[0]]).x, facing: -1)
        var coffee = false
        for (k, i) in order.enumerated() {
            let d = stops[i]
            let sp = spot(d)
            if stopStart[d] == nil { stopStart[d] = b.t }
            if coffee { b.stay(Self.stayTime, .stand, facing: sp.facing, carry: .coffee); coffee = false }
            else { b.stay(Self.stayTime, sp.act, facing: sp.facing, carry: sp.carry) }
            let next = stops[order[(k + 1) % order.count]]
            b.walk(to: spot(next).x, speed: Self.walkSpeed, carry: d == .cafe ? .coffee : .none)
            if d == .cafe { coffee = true }
        }
        script = b.script
    }

    /// Where she stands in a department, what she does there, which way she faces.
    func spot(_ d: HospitalDept) -> (x: CGFloat, act: FolkAct, facing: CGFloat, carry: FolkCarry) {
        let L = layout
        switch d {
        case .cafe: return (L.x(d, 0.64), .talk, 1, .none)
        case .maternity: return (L.x(d, 0.64), .wave, -1, .none)
        case .pharmacy: return (L.x(d, 0.46), .talk, 1, .none)
        case .elevator: return (L.x(d, 0.5), .stand, 1, .none)
        case .icu: return (L.x(d, 0.44), .reach, 1, .none)
        case .or: return (L.x(d, 0.13), .stand, 1, .clipboard)
        case .lab: return (L.x(d, 0.82), .stand, -1, .tubes)
        case .xray: return (L.x(d, 0.24), .stand, -1, .film)
        case .er: return (L.x(d, 0.90), .talk, -1, .none)
        case .bay: return (L.x(d, 0.34), .stand, 1, .clipboard)
        }
    }

    /// Start (or restart) her rounds now from department d's stop.
    func startRounds(at t: Double, from d: HospitalDept? = nil) {
        let k = d.flatMap { stopStart[$0] } ?? 0
        mode = .rounds(origin: t - k)
        waveFrom = nil
    }

    /// Called to a department: she goes now, from wherever she is.
    func go(to d: HospitalDept, at t: Double) {
        resolve(at: t)
        if case .visiting(let v, _) = mode, v == d { return }
        let from = state(at: t).x
        let dist = abs(spot(d).x - from)
        let speed: CGFloat = dist < 90 ? 16 : min(70, max(34, dist / 5))
        mode = .going(to: d, fromX: from, start: t, speed: speed, thenRounds: false)
        waveFrom = nil
    }

    /// The focus is over: her rounds go on from where she is (once she gets there, if she is still on her way).
    func release(at t: Double) {
        resolve(at: t)
        switch mode {
        case .going(let d, let x, let s, let v, _): mode = .going(to: d, fromX: x, start: s, speed: v, thenRounds: true)
        case .visiting(let d, _): startRounds(at: t, from: d)
        case .rounds: break
        }
    }

    /// A tap on her: a wave, wherever she is.
    func wave(at t: Double) {
        resolve(at: t)
        waveFrom = t
    }

    func arrival(_ d: HospitalDept, fromX: CGFloat, start: Double, speed: CGFloat) -> Double {
        start + Double(abs(spot(d).x - fromX) / speed)
    }

    /// Folds what has happened by `t` into the mode (an arrival, a finished wave).
    func resolve(at t: Double) {
        if let w = waveFrom, t >= w + Self.waveTime {
            // the wave held her still: everything after it moves on by its length
            switch mode {
            case .rounds(let o): mode = .rounds(origin: o + Self.waveTime)
            case .going(let d, let x, let s, let v, let r): mode = .going(to: d, fromX: x, start: s + Self.waveTime, speed: v, thenRounds: r)
            case .visiting: break
            }
            waveFrom = nil
        }
        if case .going(let d, let x, let s, let v, let r) = mode {
            let a = arrival(d, fromX: x, start: s, speed: v)
            if t >= a && (waveFrom == nil || waveFrom! >= a) {
                if r { mode = .rounds(origin: a - (stopStart[d] ?? 0)) } else { mode = .visiting(d, since: a) }
            }
        }
    }

    /// Where the department she is busy in or heading to is (nil on her rounds).
    var target: HospitalDept? {
        switch mode {
        case .going(let d, _, _, _, _): return d
        case .visiting(let d, _): return d
        case .rounds: return nil
        }
    }

    func arrived(at t: Double) -> Bool {
        if case .visiting = mode { return true }
        if case .going(let d, let x, let s, let v, _) = mode { return t >= arrival(d, fromX: x, start: s, speed: v) }
        return false
    }

    func state(at t0: Double) -> FolkState {
        // during a wave her clock stands still
        var t = t0
        if let w = waveFrom, t0 >= w { t = w }
        var st: FolkState
        switch mode {
        case .rounds(let o):
            let p = script.period
            var lt = (t - o).truncatingRemainder(dividingBy: p); if lt < 0 { lt += p }
            if script.legs.isEmpty { return FolkState(name: "layal", look: look, x: layout.left + 40, feet: HospitalLayout.frontLane, facing: 1, act: .stand,
                                                      pose: .stand(0), carry: .none, visible: true, inElevator: false, cargo: false, prop: .none, isLayal: true) }
            st = FolkAgent.state(of: script.legs[script.leg(at: lt)], at: lt, name: "layal", look: look, lane: HospitalLayout.frontLane, prop: .none, seed: 5)
        case .going(let d, let x, let s, let v, let r):
            let sp = spot(d)
            let a = arrival(d, fromX: x, start: s, speed: v)
            if t >= a {
                if r, let k = stopStart[d] {
                    var leg = script.legs[script.leg(at: k)]
                    leg.start = a; leg.dur = Self.stayTime
                    st = FolkAgent.state(of: leg, at: t, name: "layal", look: look, lane: HospitalLayout.frontLane, prop: .none, seed: 5)
                } else {
                    let leg = FolkLeg(kind: .stay, x0: sp.x, x1: sp.x, start: a, dur: 1e9, act: sp.act, facing: sp.facing, carry: sp.carry)
                    st = FolkAgent.state(of: leg, at: t, name: "layal", look: look, lane: HospitalLayout.frontLane, prop: .none, seed: 5)
                }
            } else {
                let leg = FolkLeg(kind: .walk, x0: x, x1: sp.x, start: s, dur: a - s, act: v > 20 ? .run : .walk, facing: sp.x >= x ? 1 : -1, carry: .none)
                st = FolkAgent.state(of: leg, at: t, name: "layal", look: look, lane: HospitalLayout.frontLane, prop: .none, seed: 5)
            }
        case .visiting(let d, let since):
            let sp = spot(d)
            let leg = FolkLeg(kind: .stay, x0: sp.x, x1: sp.x, start: since, dur: 1e9, act: sp.act, facing: sp.facing, carry: sp.carry)
            st = FolkAgent.state(of: leg, at: t, name: "layal", look: look, lane: HospitalLayout.frontLane, prop: .none, seed: 5)
        }
        if let w = waveFrom, t0 >= w, t0 < w + Self.waveTime {
            st.act = .wave
            st.pose = .wave(Int((t0 - w) / 0.064) % 6)
            st.carry = .none
        }
        st.isLayal = true
        return st
    }
}

// MARK: - What a tap on a department tells

enum HospitalStories {
    static func lines(_ d: HospitalDept, night: Bool) -> [String] {
        switch (d, night) {
        case (.cafe, false): return ["the mug is pulling espressos", "fresh ka'ak and manakish, still warm", "Dr. Karim's third coffee today"]
        case (.cafe, true): return ["the mug is napping on the counter", "1 a.m. Nescafé for the night shift"]
        case (.maternity, false): return ["welcome, baby Yara! 3.2 kg", "twins in crib 2, both asleep", "4 babies born since this morning"]
        case (.maternity, true): return ["a 3 a.m. delivery: mum and baby well", "the nursery is (almost) quiet"]
        case (.pharmacy, false): return ["120 prescriptions filled today", "Panadol for bed 4, on its way"]
        case (.pharmacy, true): return ["on duty all night, the cross still on"]
        case (.elevator, false): return ["going up to Pediatrics, floor 4", "doors closing: mind the wheelchair"]
        case (.elevator, true): return ["quiet: someone on floor 6 called it"]
        case (.icu, false): return ["bed 1 is off the ventilator today", "all vitals steady, sats 98%"]
        case (.icu, true): return ["monitors beeping softly, all stable"]
        case (.or, false): return ["appendectomy, going well", "knee arthroscopy, last stitches", "a C-section: it's a girl!"]
        case (.or, true): return ["on call: an emergency appendix"]
        case (.lab, false): return ["CBC ready in 20 minutes", "Hb 13.5 g/dL: normal", "the centrifuge at 4,000 rpm"]
        case (.lab, true): return ["a STAT troponin for the ER"]
        case (.xray, false): return ["a clean chest film, no fracture", "CT head: all clear"]
        case (.xray, true): return ["a 2 a.m. scan from the ER"]
        case (.er, false): return ["14 waiting, triage is quick today", "a football wrist: just a sprain", "a kid swallowed a coin: fine!"]
        case (.er, true): return ["a quiet night: the nurse is resting"]
        case (.bay, false): return ["the Red Cross is bringing someone in", "back from Hamra in 6 minutes"]
        case (.bay, true): return ["standing by, engine warm"]
        }
    }
}

// MARK: - The scene: camera, focus, taps and drags (pure: every answer comes from the time it is given)

final class HospitalScene {

    /// How far a tap zooms in, and about which height (the corridor's floor stays on the bar, the ceiling and the signs go
    /// off the top). 1.5x: on her 2x bar the zoomed picture is exactly 3 pixels a point, so every cached piece is drawn
    /// at 3x and lands pixel for pixel (1.4x, tried first, cost ~0.5 ms more a frame resampling 2.8x pieces).
    static var zoom: CGFloat = 1.5
    static let zoomAnchorY: CGFloat = 24.6
    static let zoomTime = 0.5
    static let snapTime = 0.35
    /// A focus with no touch for this long lets go by itself.
    static let focusTimeout = 30.0
    /// A finger has to travel this far before it is a drag rather than a tap.
    static let dragSlop: CGFloat = 7

    let layout: HospitalLayout
    private(set) var clock: HospitalClock
    private(set) var cast: [FolkAgent]
    let layal: HospitalLayal
    private(set) var ambulance: HospitalAmbulance?

    struct Focus { var dept: HospitalDept; var since: Double; var story: Int }
    private(set) var focus: Focus?
    /// The camera: a zoom and the leftmost world x on screen, moving from one to another over a short time.
    struct Camera: Equatable { var z: CGFloat; var left: CGFloat }
    private var camFrom = Camera(z: 1, left: 0)
    private var camTo = Camera(z: 1, left: 0)
    private var camStart: Double = -100
    private var camDur: Double = HospitalScene.zoomTime
    private(set) var lastTouch: Double = 0
    /// A drag in progress: where it began on screen and the camera then.
    private var drag: (x0: CGFloat, cam: Camera, live: Bool)?
    private var storyTurns: [HospitalDept: Int] = [:]

    init(layout L: HospitalLayout, clock: HospitalClock, layal: HospitalLayal? = nil) {
        layout = L
        self.clock = clock
        self.layal = layal ?? HospitalLayal(L)
        cast = HospitalCast.make(L, clock)
        if L.has(.bay) { let a = HospitalAmbulance(L, night: clock.isNight); ambulance = a; cast += a.crew(L) }
        camFrom = Camera(z: 1, left: L.left); camTo = camFrom
        liftWindows = Self.liftWindows(cast)
    }

    /// When the lift's doors stand open, per person who uses it: (their loop's offset and period, open from, shut by).
    /// Coming out it opens as they step out and shuts 1.4 s after; going in it opens 1.4 s before and shuts as they vanish.
    private(set) var liftWindows: [(offset: Double, period: Double, from: Double, to: Double)] = []
    static func liftWindows(_ cast: [FolkAgent]) -> [(offset: Double, period: Double, from: Double, to: Double)] {
        var out: [(offset: Double, period: Double, from: Double, to: Double)] = []
        for a in cast {
            for (i, leg) in a.script.legs.enumerated() where leg.inElevator {
                let out_ = i > 0 && a.script.legs[i - 1].kind == .hidden
                out.append((a.offset, a.script.period, out_ ? leg.start - 0.5 : leg.start - 1.4, out_ ? leg.end + 1.4 : leg.end))
            }
        }
        return out
    }

    /// The lift's doors at t: 0 shut ... 1 open (half a second to open or shut).
    func liftOpen(at t: Double) -> CGFloat {
        if let c = liftCache, c.t == t { return c.open }
        var open: CGFloat = 0
        for w in liftWindows {
            var lt = (t + w.offset).truncatingRemainder(dividingBy: w.period); if lt < 0 { lt += w.period }
            for shift in [-w.period, 0, w.period] {
                let u = lt - shift
                guard u > w.from && u < w.to else { continue }
                open = max(open, CGFloat(min((u - w.from) / 0.5, (w.to - u) / 0.5, 1)))
            }
        }
        liftCache = (t, open)
        return open
    }
    private var liftCache: (t: Double, open: CGFloat)?

    /// A new minute: a new shift (tier) rebuilds who is there; Layal, the camera and the focus carry on.
    func setClock(_ c: HospitalClock) {
        let tierChanged = c.tier != clock.tier
        clock = c
        guard tierChanged else { return }
        cast = HospitalCast.make(layout, c)
        if layout.has(.bay) { let a = HospitalAmbulance(layout, night: c.isNight); ambulance = a; cast += a.crew(layout) }
        liftWindows = Self.liftWindows(cast)
        liftCache = nil
    }

    // MARK: Camera

    var sceneWidth: CGFloat { layout.width - layout.left }

    func camera(for d: HospitalDept?) -> Camera {
        guard let d, let r = layout.rect(d) else { return Camera(z: 1, left: layout.left) }
        let z = Self.zoom
        let v = sceneWidth / z
        let l = min(max(r.midX - v / 2, layout.left), layout.width - v)
        return Camera(z: z, left: l)
    }

    func camera(at t: Double) -> Camera {
        if let d = drag, d.live { return d.cam }
        let u = camDur > 0 ? min(1, max(0, (t - camStart) / camDur)) : 1
        let k = CGFloat(u * u * (3 - 2 * u))
        return Camera(z: camFrom.z + (camTo.z - camFrom.z) * k, left: camFrom.left + (camTo.left - camFrom.left) * k)
    }

    /// The camera is still moving (a zoom in or out, a snap).
    func cameraMoving(at t: Double) -> Bool { t < camStart + camDur && camFrom != camTo }

    private func move(to c: Camera, at t: Double, dur: Double) {
        camFrom = camera(at: t); camTo = c; camStart = t; camDur = dur
    }

    /// Bar x for world x, and back, at a camera.
    func screenX(_ wx: CGFloat, _ c: Camera) -> CGFloat { layout.left + (wx - c.left) * c.z }
    func worldX(_ sx: CGFloat, _ c: Camera) -> CGFloat { c.left + (sx - layout.left) / c.z }

    // MARK: Focus

    func focus(_ d: HospitalDept, at t: Double) {
        if let f = focus, f.dept == d { return }
        let turn = storyTurns[d, default: -1] + 1
        storyTurns[d] = turn
        focus = Focus(dept: d, since: t, story: turn)
        move(to: camera(for: d), at: t, dur: Self.zoomTime)
        layal.go(to: d, at: t)
    }

    func unfocus(at t: Double) {
        guard focus != nil else { return }
        focus = nil
        move(to: camera(for: nil), at: t, dur: Self.zoomTime)
        layal.release(at: t)
    }

    /// The story on show for the focused department.
    var story: String? {
        guard let f = focus else { return nil }
        let lines = HospitalStories.lines(f.dept, night: clock.isNight)
        return lines[f.story % lines.count]
    }

    /// Time passes: a focus nobody touched lets go, Layal's arrivals are folded in.
    func advance(to t: Double) {
        layal.resolve(at: t)
        if focus != nil && drag?.live != true && t - lastTouch > Self.focusTimeout { drag = nil; unfocus(at: t) }
    }

    // MARK: Taps and drags (bar x)

    enum TapResult: Equatable { case exit, wake, focus(HospitalDept), story(HospitalDept), unfocus, layal, none }

    /// The caption's card on screen while a department is in focus (a tap on it lets go).
    func captionRect(at t: Double, textWidth: CGFloat) -> NSRect? {
        guard let f = focus, let r = layout.rect(f.dept) else { return nil }
        let c = camera(at: t)
        let a = screenX(r.minX, c), b = screenX(r.maxX, c)
        let w = min(textWidth + 18, max(60, sceneWidth - 20))
        let leftRoom = a - layout.left, rightRoom = layout.width - b
        if rightRoom >= leftRoom {
            return NSRect(x: min(b + 6, layout.width - w - 4), y: 3, width: w, height: 24)
        }
        return NSRect(x: max(layout.left + 4, a - 6 - w), y: 3, width: w, height: 24)
    }

    func tap(atX sx: CGFloat?, at t: Double, captionWidth: CGFloat = 150) -> TapResult {
        lastTouch = t
        guard let sx else { return .none }
        if layout.idle { return .wake }
        if sx < layout.left { return .exit }
        let c = camera(at: t)
        let wx = worldX(sx, c)
        // Layal herself
        let ls = layal.state(at: t)
        if ls.visible && abs(screenX(ls.x, c) - sx) <= 6 * c.z && (focus == nil || layout.dept(at: wx) == focus?.dept) {
            layal.wave(at: t)
            return .layal
        }
        if let f = focus {
            if let cap = captionRect(at: t, textWidth: captionWidth), cap.insetBy(dx: -2, dy: -4).contains(NSPoint(x: sx, y: 15)) {
                unfocus(at: t)
                return .unfocus
            }
            guard let d = layout.dept(at: wx) else { return .none }
            if d == f.dept {
                let turn = storyTurns[d, default: 0] + 1
                storyTurns[d] = turn
                focus?.story = turn
                return .story(d)
            }
            focus(d, at: t)
            return .focus(d)
        }
        guard let d = layout.dept(at: wx) else { return .none }
        focus(d, at: t)
        return .focus(d)
    }

    func dragBegan(atX sx: CGFloat, at t: Double) {
        lastTouch = t
        guard !layout.idle, sx >= layout.left else { return }
        drag = (sx, camera(at: t), false)
    }

    /// Returns true once the finger has moved far enough to be a drag (from then on the camera follows it).
    @discardableResult
    func dragMoved(toX sx: CGFloat, at t: Double) -> Bool {
        lastTouch = t
        guard var d = drag else { return false }
        if !d.live && abs(sx - d.x0) < Self.dragSlop { return false }
        if !d.live {
            d.live = true
            // from the whole hospital, a drag zooms in where the finger is
            if d.cam.z < Self.zoom - 0.01 {
                let wx = worldX(d.x0, d.cam)
                let z = Self.zoom, v = sceneWidth / z
                d.cam = Camera(z: z, left: min(max(wx - (d.x0 - layout.left) / z, layout.left), layout.width - v))
            }
            drag = d
        }
        let z = d.cam.z, v = sceneWidth / z
        let l = min(max(d.cam.left - (sx - d.x0) / z, layout.left), layout.width - v)
        drag?.cam = Camera(z: z, left: l)
        camFrom = drag!.cam; camTo = drag!.cam
        return true
    }

    var dragging: Bool { drag?.live == true }

    /// The finger lifted: a drag snaps to the department nearest the middle and focuses it. Returns it (nil: not a drag).
    @discardableResult
    func dragEnded(at t: Double) -> HospitalDept? {
        lastTouch = t
        guard let d = drag else { return nil }
        drag = nil
        guard d.live else { return nil }
        let dept = settleTarget(c: d.cam)
        camFrom = d.cam; camTo = d.cam; camStart = t
        if focus?.dept != dept {
            let turn = storyTurns[dept, default: -1] + 1
            storyTurns[dept] = turn
            focus = Focus(dept: dept, since: t, story: turn)
            layal.go(to: dept, at: t)
        }
        move(to: camera(for: dept), at: t, dur: Self.snapTime)
        return dept
    }

    /// Where a drag left the camera, the department it settles on: the one whose own view is nearest (at the ends of the
    /// hospital several share the same view: then the one in focus stays, else the one nearest the middle).
    func settleTarget(c: Camera) -> HospitalDept {
        let gaps = layout.depts.map { abs(camera(for: $0).left - c.left) }
        let best = gaps.min()!
        let tied = layout.depts.indices.filter { gaps[$0] <= best + 0.5 }
        if let f = focus?.dept, tied.contains(where: { layout.depts[$0] == f }) { return f }
        let mid = worldX(layout.left + sceneWidth / 2, c)
        return layout.depts[tied.min { abs(layout.rects[$0].midX - mid) < abs(layout.rects[$1].midX - mid) }!]
    }

    func cancelDrag(at t: Double) {
        guard let d = drag else { return }
        drag = nil
        if d.live {
            camFrom = d.cam; camTo = d.cam
            move(to: camera(for: focus?.dept), at: t, dur: Self.snapTime)
        }
    }

    /// Every sprite this cast will ever show (each act's frames with what is held), so they can be made ahead, a few a
    /// frame, instead of the first time each one appears.
    func spriteNeeds() -> [(FolkLook, FolkPose, FolkCarry)] {
        var out: [(FolkLook, FolkPose, FolkCarry)] = []
        var seen = Set<FolkArt.SpriteKey>()
        func add(_ l: FolkLook, _ act: FolkAct, _ c: FolkCarry) {
            for pose in Self.poses(act) {
                let k = FolkArt.SpriteKey(look: l.id, pose: pose, carry: c, scale: 0)
                if seen.insert(k).inserted { out.append((l, pose, c)) }
            }
        }
        for a in cast {
            for leg in a.script.legs where leg.kind != .hidden { add(a.look, leg.act, leg.carry) }
            if case .wheelchair(let p) = a.prop { add(p, .sit, .none) }
        }
        for leg in layal.script.legs { add(layal.look, leg.act, leg.carry) }
        for d in layout.depts { let sp = layal.spot(d); add(layal.look, sp.act, sp.carry) }
        add(layal.look, .run, .none); add(layal.look, .walk, .none); add(layal.look, .wave, .none)
        return out
    }

    static func poses(_ act: FolkAct) -> [FolkPose] {
        let n = FolkPose.walkFrames
        switch act {
        case .walk: return (0..<n).map { .walk($0) }
        case .run: return (0..<n).map { .run($0) }
        case .push: return (0..<n).map { .push($0) }
        case .pushStand: return [.pushStand]
        case .stand: return (0..<5).map { .stand($0) }
        case .sit: return (0..<3).map { .sit($0) }
        case .doze: return (0..<2).map { .doze($0) }
        case .reach: return (0..<4).map { .reach($0) }
        case .work: return (0..<4).map { .work($0) }
        case .wave: return (0..<6).map { .wave($0) }
        case .talk: return (0..<4).map { .talk($0) }
        case .hold: return (0..<4).map { .hold($0) }
        case .mop: return (0..<8).map { .mop($0) }
        case .desk: return (0..<4).map { .desk($0) }
        }
    }

    /// Everyone at time t (Layal last), visible or not.
    func people(at t: Double) -> [FolkState] {
        var out = cast.map { $0.state(at: t) }
        out.append(layal.state(at: t))
        return out
    }

    /// Drop everything back to the whole hospital (the bar was put away).
    func reset(at t: Double) {
        focus = nil
        drag = nil
        camFrom = camera(for: nil); camTo = camFrom; camStart = t - 10
        layal.release(at: t)
    }
}
