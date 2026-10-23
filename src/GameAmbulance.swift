import Cocoa

// ===========================================================================
// AMBULANCE DASH: a two-lane runner through Beirut traffic, on the WHOLE Touch Bar.
//
// A cute ambulance (red and blue lights flashing, one big eye in its windscreen) races across the city at dusk.
// The skyline slides by behind (balconies, water tanks, tangled wires, a cedar, the mosque's dome and the
// cathedral's bell tower side by side), the street lamps and the lane marks rush past. Two lanes: the upper and
// the lower half of the bar, and a tap anywhere but the ‹ swerves to the other one. Dodge the traffic: cars, a
// delivery scooter that changes lanes once (its arrow blinks first), potholes full of rain, a ka'ak cart, and the
// "service" taxi that stops dead for a fare (hazard lights first). Patients wave from the roadside: drive past one
// in its lane and they hop in (+50, three on board at most); after a few comes the hospital, and passing its bay in
// the upper lane delivers them all (a bonus). It gets faster. Three lives: a crash costs one, then a moment of
// blinking when nothing can hit it. The best score is kept.
//
//   AmbulanceLayout  where everything sits (top-down, from the width)
//   AmbulanceEngine  pure game logic: time in (advance(to:)), taps in (tap(at:)), an injectable random source.
//                    Everything on the road moves along a closed-form path, so a game does not depend on the frame
//                    rate; collisions are checked on a fixed 1/120 s grid. The generator keeps every pattern fair:
//                    two hazards in different lanes never pass the ambulance closer than `gap` seconds apart, and a
//                    surprise (a scooter's lane change, a taxi's stop) always leaves time to react.
//   AmbulanceArt     pure drawing: an engine in, pixels out (the sky, the skyline and the street are drawn once into
//                    pictures of at least 2 pixels per point that slide by whole pixels)
//   AmbulanceView    the NSButton on the bar: the clock (60 fps only while a game is moving), the taps (on
//                    RELEASE, x from the current event), haptics, the log, the best score
//
// Everything is drawn TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

/// Where everything sits. The road is the lower part of the bar (the upper lane along the far kerb, the lower lane
/// along the bottom edge) and the skyline stands above it. The ambulance keeps to the left, just after the ‹, so the
/// rest of the bar is the road ahead; only where things come in (the right end) depends on the width.
enum AmbulanceLayout {
    static let height: CGFloat = 30
    static let backWidth: CGFloat = 28
    /// The skyline stands on the horizon; the far pavement runs from it down to the kerb, then the road.
    static let horizon: CGFloat = 12.6
    static let kerb: CGFloat = 13.9
    /// Where wheels touch the road: the upper lane, the lower lane.
    static let wheelY: [CGFloat] = [19.6, 29.0]
    static let dividerY: CGFloat = 23.6
    /// The ambulance's rear bumper (it never moves along the bar) and its length.
    static let ambulanceX: CGFloat = 62
    static let ambulanceLength: CGFloat = 26

    static func isBack(_ x: CGFloat) -> Bool { x < backWidth }
    /// The wheel line at a lateral position (0 = the upper lane, 1 = the lower; in between while swerving).
    static func wheelY(at lane: CGFloat) -> CGFloat { wheelY[0] + (wheelY[1] - wheelY[0]) * lane }
}

// MARK: - The game

final class AmbulanceEngine {

    enum Phase { case title, playing, over }

    enum Kind: CaseIterable {
        case car, taxi, scooter, pothole, cart, patient, hospital

        /// Hit it and it costs a life.
        var isHazard: Bool { self != .patient && self != .hospital }

        /// Its length along the road (the hospital's is its bay, in the upper lane in front of it).
        var length: CGFloat {
            switch self {
            case .car: return 22
            case .taxi: return 24
            case .scooter: return 13
            case .pothole: return 15
            case .cart: return 17
            case .patient: return 8
            case .hospital: return 70
            }
        }

        /// Forgiveness: a hazard's hit box is this much shorter than its picture at each end. A patient's is longer
        /// (easy to grab).
        var inset: CGFloat {
            switch self {
            case .car, .taxi, .cart: return 3
            case .scooter: return 2.5
            case .pothole: return 3.5
            case .patient: return -3
            case .hospital: return 0
            }
        }
    }

    enum Fate { case live, hit, picked, delivered, passed }

    /// Anything on the road or beside it. It moves along a closed-form path: where it is at any time is worked out from
    /// when it appeared, so nothing depends on how often the game is advanced.
    struct Thing {
        let id: Int
        let kind: Kind
        let variant: Int
        /// The game time it appeared, and its left edge then (bar x).
        let born: Double
        let x0: CGFloat
        /// The lane it starts in and the one it ends in (only a scooter ever changes).
        let lane0: Int
        var lane1: Int
        /// Its own speed along the road, pt/s (0: parked; the ambulance overtakes everything).
        let speed: Double
        /// A scooter starts changing lanes here; a taxi brakes here (infinity: never).
        var changeAt = Double.infinity
        var stopAt = Double.infinity
        /// When its hit box reaches the ambulance's, when it has passed it, when it is off the left end.
        var enter = 0.0, leave = 0.0, exit = 0.0
        var fate = Fate.live
        var resolvedAt = Double.infinity
        /// It passed very close (a near miss).
        var close = false

        var length: CGFloat { kind.length }
        var changes: Bool { lane1 != lane0 }
    }

    struct Popup: Equatable {
        enum Kind: Equatable { case yalla, pickup(Int), delivery(patients: Int, points: Int), crash }
        let kind: Kind
        /// Game time.
        let at: Double
        /// Where the ambulance was across the road.
        let lane: CGFloat
    }

    /// What the view hears about (haptics, the log).
    enum Event: Equatable {
        case started
        case pickup(points: Int)
        case delivered(patients: Int, points: Int)
        case crash(livesLeft: Int)
        case nearMiss
        case gameOver(score: Int, newBest: Bool)
    }

    enum TapResult: Equatable { case ignored, started, switched }

    // MARK: Tuning (tools/preview/game_ambulance.swift plays it to check these)

    static let startLives = 3
    /// The road speed: 140 pt/s at first, 360 at full speed (after ~2 minutes).
    static let startSpeed = 140.0
    static let topSpeed = 360.0
    static let ramp = 1.9
    /// A lane change takes this long (a smooth swerve).
    static let swerve = 0.2
    /// Closer than this across the road (in lanes) to a hazard's lane: a crash. Half-way across hits neither.
    static let hitBand: CGFloat = 0.45
    /// A patient or the bay is grabbed from this close (generous: even mid-swerve).
    static let grabBand: CGFloat = 0.55
    /// Closer than this without a crash: a near miss (the eye goes wide).
    static let closeBand: CGFloat = 0.85
    /// Collisions are checked on this grid of game time.
    static let step = 1.0 / 120
    /// After a crash nothing can hit it for this long (it blinks).
    static let blink = 1.6
    /// The game-over screen ignores taps this long (a frantic last tap is not a restart).
    static let restartDelay = 0.9
    static let capacity = 3
    static let pickupPoints = 50
    /// Per patient delivered, and once more for a full load.
    static let deliveryPoints = 100
    /// A scooter's lane change: how long it takes, how long its arrow blinks first, and the least time left after it
    /// before it reaches the ambulance.
    static let scooterChange = 0.45
    static let scooterTelegraph = 0.9
    static let scooterLead = 1.0
    /// A taxi's stop: how long it brakes, how long its hazard lights blink first, the least time left after it.
    static let taxiBrake = 0.35
    static let taxiTelegraph = 0.6
    static let taxiLead = 1.2
    /// A patient is never closer than this (in time) to a hazard in its own lane.
    static let patientGap = 0.55
    /// After the last crash the world coasts to a stop over about this long.
    static let coast = 0.45

    static func speed(at gt: Double) -> Double { min(topSpeed, startSpeed + ramp * max(0, gt)) }

    /// How far the road has rolled by `gt` seconds into a game (the integral of the speed).
    static func distance(at gt: Double) -> Double {
        let top = (topSpeed - startSpeed) / ramp, t = max(0, gt)
        if t <= top { return startSpeed * t + 0.5 * ramp * t * t }
        return startSpeed * top + 0.5 * ramp * top * top + topSpeed * (t - top)
    }

    /// 0 at the start ... 1 after two minutes.
    static func difficulty(at gt: Double) -> Double { min(1, max(0, gt) / 120) }
    /// The least time between two hazards in different lanes passing the ambulance: 0.9 s at first, 0.42 s at the end.
    static func gap(at gt: Double) -> Double { 0.9 - 0.48 * difficulty(at: gt) }
    /// The usual time between hazards: 1.45 s at first, 0.5 s at the end (randomised).
    static func interval(at gt: Double) -> Double { 1.45 - 0.95 * difficulty(at: gt) }

    static func smooth(_ x: Double) -> Double { let u = min(max(x, 0), 1); return u * u * (3 - 2 * u) }

    // MARK: State

    private(set) var phase = Phase.title
    /// The engine's clock: whatever the view's clock says (seconds), as of the last advance.
    private(set) var now = 0.0
    private(set) var startedAt = 0.0
    private(set) var overAt = 0.0
    /// The view's width: where things come in.
    var width: CGFloat

    private(set) var best: Int
    /// The best before this game (the score turns gold once she beats it).
    private(set) var bestBefore: Int
    private(set) var newBest = false
    private(set) var lives = AmbulanceEngine.startLives
    /// Points from patients and deliveries (the distance gives the rest).
    private(set) var bonus = 0
    private(set) var onBoard = 0
    private(set) var pickedUp = 0
    private(set) var saved = 0
    private(set) var deliveries = 0
    private(set) var crashes = 0
    private(set) var dodged = 0
    private(set) var nearMisses = 0
    private(set) var things: [Thing] = []
    private(set) var popups: [Popup] = []
    /// When each heart was lost (game time; index 0 = the leftmost).
    private(set) var heartLostAt = [Double](repeating: .infinity, count: AmbulanceEngine.startLives)

    // the ambulance across the road: `lanePos` runs at 1/swerve per second toward `target` (1 = the lower lane)
    private(set) var target = 1
    private var laneFrom = 1.0
    private var laneSince = 0.0
    private(set) var lastSwitchAt = -Double.infinity
    private(set) var invulnerableUntil = -Double.infinity
    private(set) var pickedAt = -Double.infinity
    private(set) var deliveredAt = -Double.infinity
    private(set) var crashedAt = -Double.infinity
    private(set) var nearMissAt = -Double.infinity

    private var grid = 0
    /// How far the simulation has got (game time): the moment of whatever is being reported right now.
    private(set) var simTime = 0.0
    private(set) var nextHazard = Double.infinity
    private(set) var nextPatient = Double.infinity
    private var lastLane = 1
    private var lastHospital = 0.0
    private var firstHazard = true
    private var firstPatient = true
    private var nextID = 0

    /// Off: nothing comes by itself (tests place things with debugPlace).
    var autoSpawn = true
    var onBest: ((Int) -> Void)?
    var onEvent: ((Event) -> Void)?
    var random: () -> Double = { Double.random(in: 0..<1) }

    init(width: CGFloat, best: Int = 0) {
        self.width = width
        self.best = best
        bestBefore = best
    }

    /// A best score read afresh (the view's store changed).
    func loadBest(_ b: Int) {
        best = b
        if phase != .playing { bestBefore = b }
    }

    /// Seconds into this game (frozen at the last crash).
    var gameTime: Double {
        switch phase {
        case .title: return 0
        case .playing: return now - startedAt
        case .over: return overAt - startedAt
        }
    }

    /// The world's clock for drawing: the game's time while playing; after the last crash it coasts to a stop.
    var displayTime: Double {
        switch phase {
        case .title: return 0
        case .playing: return now - startedAt
        case .over:
            let a = max(0, now - overAt)
            return overAt - startedAt + Self.coast * (1 - exp(-a / Self.coast))
        }
    }

    var distance: Double { Self.distance(at: gameTime) }
    var score: Int { phase == .title ? 0 : Int(distance / 10) + bonus }
    var canRestart: Bool { phase == .over && now - overAt >= Self.restartDelay }

    // MARK: The ambulance across the road

    /// 0 (upper lane) ... 1 (lower lane), moving at a steady rate toward the target.
    func lanePos(at gt: Double) -> Double {
        let moved = max(0, gt - laneSince) / Self.swerve
        return target == 1 ? min(1, laneFrom + moved) : max(0, laneFrom - moved)
    }

    /// Where it is across the road at game time `gt`: a smooth swerve (what is drawn and what is hit-tested).
    func lane(at gt: Double) -> CGFloat { CGFloat(Self.smooth(lanePos(at: gt))) }

    /// How fast it is moving across, lanes per second (+ toward the lower lane): for the lean.
    func laneVelocity(at gt: Double) -> CGFloat {
        let p = lanePos(at: gt)
        guard p > 0, p < 1 else { return 0 }
        return CGFloat(6 * p * (1 - p) / Self.swerve) * (target == 1 ? 1 : -1)
    }

    var invulnerable: Bool { phase == .playing && gameTime < invulnerableUntil }

    // MARK: Where things are

    /// How far a thing has gone along the road by game time `gt` (a taxi brakes to a stop).
    static func travelled(_ th: Thing, at gt: Double) -> Double {
        guard th.speed > 0 else { return 0 }
        let t = max(gt, th.born)
        if t <= th.stopAt { return th.speed * (t - th.born) }
        let u = min(t - th.stopAt, taxiBrake)
        return th.speed * (th.stopAt - th.born) + th.speed * (u - u * u / (2 * taxiBrake))
    }

    /// Its left edge on the bar at game time `gt`.
    func x(_ th: Thing, at gt: Double) -> CGFloat {
        CGFloat(Double(th.x0) + Self.travelled(th, at: gt) - (Self.distance(at: gt) - Self.distance(at: th.born)))
    }

    /// Where it is across the road (a scooter changing lanes is in between).
    static func lateral(_ th: Thing, at gt: Double) -> CGFloat {
        guard th.changes, gt > th.changeAt else { return CGFloat(th.lane0) }
        let u = (gt - th.changeAt) / scooterChange
        if u >= 1 { return CGFloat(th.lane1) }
        return CGFloat(th.lane0) + CGFloat(th.lane1 - th.lane0) * CGFloat(smooth(u))
    }

    /// When its left edge reaches `target` (everything comes toward the ambulance, so x only ever goes down).
    func time(_ th: Thing, whenXIs target: CGFloat) -> Double {
        if x(th, at: th.born) <= target { return th.born }
        var lo = th.born, hi = th.born + 2
        while x(th, at: hi) > target {
            lo = hi
            hi = th.born + (hi - th.born) * 2
            if hi - th.born > 5000 { return .infinity }
        }
        for _ in 0..<44 {
            let m = (lo + hi) / 2
            if x(th, at: m) > target { lo = m } else { hi = m }
        }
        return hi
    }

    /// Works out when it meets the ambulance (hit boxes), leaves it, and leaves the bar.
    func solveTimes(_ th: inout Thing) {
        let L = AmbulanceLayout.self
        let aL = L.ambulanceX + 2.5, aR = L.ambulanceX + L.ambulanceLength - 2.5
        th.enter = time(th, whenXIs: aR - th.kind.inset)
        th.leave = time(th, whenXIs: aL - th.length + th.kind.inset)
        th.exit = time(th, whenXIs: -th.length - 24)
    }

    /// When it meets and leaves the ambulance as someone who has not yet seen the taxi brake would predict it.
    func occupancy(_ th: Thing, knowingStop: Bool) -> (enter: Double, leave: Double) {
        guard !knowingStop, th.stopAt.isFinite else { return (th.enter, th.leave) }
        var c = th
        c.stopAt = .infinity
        solveTimes(&c)
        return (c.enter, c.leave)
    }

    // MARK: Taps

    /// A tap (anywhere but the ‹, which the view handles) at time `t`: starts a game, swerves, or plays again.
    @discardableResult
    func tap(at t: Double) -> TapResult {
        advance(to: t)
        let t = max(t, now)
        switch phase {
        case .title:
            start(at: t)
            return .started
        case .over:
            guard t - overAt >= Self.restartDelay else { return .ignored }
            start(at: t)
            return .started
        case .playing:
            let gt = t - startedAt
            laneFrom = lanePos(at: gt)
            laneSince = gt
            target = 1 - target
            lastSwitchAt = gt
            return .switched
        }
    }

    func start(at t: Double) {
        now = max(now, t)
        phase = .playing
        startedAt = now
        bonus = 0; lives = Self.startLives; onBoard = 0; pickedUp = 0; saved = 0; deliveries = 0
        crashes = 0; dodged = 0; nearMisses = 0
        newBest = false; bestBefore = best
        things = []; popups = []
        heartLostAt = [Double](repeating: .infinity, count: Self.startLives)
        target = 1; laneFrom = 1; laneSince = 0; lastSwitchAt = -.infinity
        invulnerableUntil = -.infinity; pickedAt = -.infinity; deliveredAt = -.infinity
        crashedAt = -.infinity; nearMissAt = -.infinity
        grid = 0; simTime = 0
        lastLane = 1; lastHospital = 0; firstHazard = true; firstPatient = true
        nextHazard = autoSpawn ? 0.35 : .infinity
        nextPatient = autoSpawn ? 0 : .infinity
        popups.append(Popup(kind: .yalla, at: 0, lane: 1))
        onEvent?(.started)
    }

    /// The bar went away: back to the title (a game in progress is abandoned, a best score she earned is kept).
    func abandon() {
        if phase == .playing, score > best { best = score; onBest?(best) }
        phase = .title
        things = []; popups = []
        nextHazard = .infinity; nextPatient = .infinity
    }

    // MARK: Time

    /// Runs the game up to `t`. Things come exactly when due and collisions are checked on a fixed grid of game time,
    /// in order, so the result does not depend on how often this is called.
    func advance(to t: Double) {
        guard t > now else { return }
        while phase == .playing {
            let end = t - startedAt
            let g = Double(grid + 1) * Self.step
            let due = min(nextHazard, nextPatient)
            if due < g {
                guard due <= end else { break }
                if nextHazard <= nextPatient { spawnHazard(at: due) } else { spawnPatient(at: due) }
            } else {
                guard g <= end else { break }
                grid += 1
                check(at: g)
            }
        }
        now = t
        let gt = displayTime
        if popups.contains(where: { gt - $0.at > 1.6 }) { popups.removeAll { gt - $0.at > 1.6 } }
    }

    private func check(at gt: Double) {
        simTime = gt
        let q = lane(at: gt)
        var i = 0
        while i < things.count {
            let th = things[i]
            if th.fate == .live {
                if gt >= th.enter && gt <= th.leave {
                    switch th.kind {
                    case .patient:
                        if abs(q - CGFloat(th.lane0)) < Self.grabBand && onBoard < Self.capacity { pick(i, at: gt) }
                    case .hospital:
                        if onBoard > 0 && q < Self.grabBand { deliver(i, at: gt) }
                    default:
                        let d = abs(q - Self.lateral(th, at: gt))
                        if d < Self.hitBand {
                            if gt >= invulnerableUntil {
                                crash(i, at: gt)
                                if phase != .playing { return }
                            }
                        } else if d < Self.closeBand {
                            things[i].close = true
                        }
                    }
                } else if gt > th.leave {
                    things[i].fate = .passed
                    things[i].resolvedAt = gt
                    if th.kind == .hospital { lastHospital = gt }
                    if th.kind.isHazard {
                        dodged += 1
                        if th.close { nearMisses += 1; nearMissAt = gt; onEvent?(.nearMiss) }
                    }
                }
            }
            if gt > things[i].exit + 0.5 { things.remove(at: i); continue }
            i += 1
        }
    }

    private func pick(_ i: Int, at gt: Double) {
        things[i].fate = .picked
        things[i].resolvedAt = gt
        onBoard += 1; pickedUp += 1
        bonus += Self.pickupPoints
        pickedAt = gt
        popups.append(Popup(kind: .pickup(Self.pickupPoints), at: gt, lane: lane(at: gt)))
        onEvent?(.pickup(points: Self.pickupPoints))
    }

    private func deliver(_ i: Int, at gt: Double) {
        let n = onBoard
        let points = n * Self.deliveryPoints + (n == Self.capacity ? Self.deliveryPoints : 0)
        things[i].fate = .delivered
        things[i].resolvedAt = gt
        saved += n; onBoard = 0; deliveries += 1
        bonus += points
        deliveredAt = gt
        lastHospital = gt
        popups.append(Popup(kind: .delivery(patients: n, points: points), at: gt, lane: lane(at: gt)))
        onEvent?(.delivered(patients: n, points: points))
    }

    private func crash(_ i: Int, at gt: Double) {
        things[i].fate = .hit
        things[i].resolvedAt = gt
        lives -= 1
        heartLostAt[lives] = gt
        crashes += 1
        crashedAt = gt
        invulnerableUntil = gt + Self.blink
        popups.append(Popup(kind: .crash, at: gt, lane: lane(at: gt)))
        onEvent?(.crash(livesLeft: lives))
        if lives == 0 { gameOver(at: gt) }
    }

    private func gameOver(at gt: Double) {
        phase = .over
        overAt = startedAt + gt
        nextHazard = .infinity; nextPatient = .infinity
        newBest = score > best
        if newBest { best = score; onBest?(best) }
        onEvent?(.gameOver(score: score, newBest: newBest))
    }

    // MARK: What comes down the road

    private func pickKind(at gt: Double) -> Kind {
        var table: [(Kind, Double)] = [(.car, 34), (.pothole, 20)]
        if gt > 4 { table.append((.cart, 12)) }
        if gt > 8 { table.append((.scooter, 16)) }
        if gt > 14 { table.append((.taxi, 12)) }
        var r = random() * table.reduce(0) { $0 + $1.1 }
        for (k, w) in table { r -= w; if r <= 0 { return k } }
        return .car
    }

    private func spawnHazard(at gt: Double) {
        simTime = gt
        let d = Self.difficulty(at: gt)
        let kind = pickKind(at: gt)
        // later on the hazards alternate lanes more often: weaving
        let preferred = random() < 0.45 + 0.4 * d ? 1 - lastLane : (random() < 0.5 ? 0 : 1)
        let x0 = firstHazard ? min(width + 12, AmbulanceLayout.ambulanceX + 600) : width + 12
        for (k, lane) in [preferred, 1 - preferred].enumerated() {
            // later on it holds out for the weave rather than putting it in the same lane again
            if k == 1 && preferred != lastLane && random() < 0.75 * d { break }
            let th = make(kind, lane: lane, at: gt, x0: x0)
            if fits(th, at: gt) {
                add(th)
                lastLane = th.lane1
                firstHazard = false
                nextHazard = gt + Self.interval(at: gt) * (0.75 + 0.55 * random())
                return
            }
        }
        nextHazard = gt + 0.15
    }

    /// A patient waiting at the roadside, or (once there are patients on board to deliver) the hospital.
    private func spawnPatient(at gt: Double) {
        simTime = gt
        let waiting = things.filter { $0.kind == .patient && $0.fate == .live }.count
        let hospitalComing = things.contains { $0.kind == .hospital && $0.fate == .live }
        let due = onBoard >= Self.capacity || (onBoard > 0 && gt - lastHospital > 30)
        if due {
            guard !hospitalComing else { nextPatient = gt + 1; return }
            let th = make(.hospital, lane: 0, at: gt, x0: width + 40)
            if fits(th, at: gt) { add(th); nextPatient = gt + 3 + 2 * random() } else { nextPatient = gt + 0.2 }
            return
        }
        guard onBoard + waiting < Self.capacity else { nextPatient = gt + 1; return }
        // the first one waits in her lane, close by: a free +50 that shows how it works
        let lane = firstPatient ? target : (random() < 0.5 ? 0 : 1)
        let x0: CGFloat = firstPatient ? AmbulanceLayout.ambulanceX + 250 : width + 12
        for l in [lane, 1 - lane] {
            let th = make(.patient, lane: l, at: gt, x0: x0)
            if fits(th, at: gt) {
                add(th)
                firstPatient = false
                nextPatient = gt + 3.5 + 3 * random()
                return
            }
        }
        nextPatient = gt + 0.25
    }

    private func make(_ kind: Kind, lane: Int, at gt: Double, x0: CGFloat) -> Thing {
        let s = Self.speed(at: gt)
        var v = 0.0
        switch kind {
        case .car: v = s * (0.12 + 0.2 * random())
        case .scooter: v = s * (0.25 + 0.15 * random())
        case .taxi: v = s * 0.25
        default: v = 0
        }
        let variant = Int(random() * 60)
        var th = Thing(id: nextID, kind: kind, variant: variant, born: gt, x0: x0, lane0: lane, lane1: lane, speed: v)
        solveTimes(&th)
        if kind == .scooter { planLaneChange(&th) }
        if kind == .taxi { planStop(&th) }
        return th
    }

    /// When (if at all) a scooter cuts across: after its arrow has blinked on screen, done well before it reaches the
    /// ambulance.
    private func planLaneChange(_ th: inout Thing) {
        let shown = time(th, whenXIs: width - th.length - 6)
        let lo = shown + Self.scooterTelegraph + 0.1
        let hi = th.enter - Self.scooterLead - Self.scooterChange
        guard hi > lo, random() < 0.8 else { return }
        th.changeAt = lo + (hi - lo) * (0.2 + 0.6 * random())
        th.lane1 = 1 - th.lane0
    }

    /// When (if at all) a service taxi stops dead: after its hazard lights have blinked on screen, leaving time to react.
    private func planStop(_ th: inout Thing) {
        let shown = time(th, whenXIs: width - th.length - 6)
        let lo = shown + Self.taxiTelegraph + 0.1
        let hi = th.enter - Self.taxiLead
        guard hi > lo else { return }
        for _ in 0..<4 {
            var c = th
            c.stopAt = lo + (hi - lo) * 0.8 * random()
            solveTimes(&c)
            if c.enter - c.stopAt >= Self.taxiLead { th = c; return }
        }
    }

    private func add(_ th: Thing) {
        things.append(th)
        nextID += 1
    }

    // MARK: Fairness

    /// Can it go on the road now? Hazards in different lanes pass the ambulance at least `gap` apart (so there is always
    /// a way through, and time to swerve between them), a patient or the bay is never right against a hazard in its
    /// own lane, one pickup comes at a time, and nothing overlaps anything else in its lane on the way.
    private func fits(_ c: Thing, at gt: Double) -> Bool {
        let G = Self.gap(at: gt)
        for o in things where gt < o.exit {
            switch (c.kind.isHazard, o.kind.isHazard) {
            case (true, true):
                if c.lane1 != o.lane1 && near(c, o, G) { return false }
                if clash(c, o, from: gt) { return false }
            case (true, false):
                if o.fate == .live && blocks(c, o, G) { return false }
            case (false, true):
                if blocks(o, c, G) { return false }
            case (false, false):
                if o.fate == .live && near(c, o, 0.7) { return false }
            }
        }
        return true
    }

    /// Their passes by the ambulance come closer than `g` seconds.
    private func near(_ a: Thing, _ b: Thing, _ g: Double) -> Bool { a.enter < b.leave + g && b.enter < a.leave + g }

    /// The hazard `h` is too close to the patient (or the bay) `p` in its lane.
    private func blocks(_ h: Thing, _ p: Thing, _ G: Double) -> Bool {
        let lane = p.kind == .hospital ? 0 : p.lane0
        guard h.lane1 == lane || (h.changes && h.lane0 == lane && h.changeAt + Self.scooterChange > p.enter - 0.2) else { return false }
        return near(h, p, p.kind == .hospital ? G : Self.patientGap)
    }

    /// Would the two ever overlap on the road (same lane, same place)? Exact: between the moments their motion
    /// changes (a stop, a lane change) the distance between them changes steadily, so the ends of each piece decide.
    private func clash(_ a: Thing, _ b: Thing, from t0: Double) -> Bool {
        let end = min(a.exit, b.exit)
        guard end > t0 else { return false }
        var cuts = [t0, end]
        for th in [a, b] {
            for c in [th.stopAt, th.stopAt + Self.taxiBrake, th.changeAt, th.changeAt + Self.scooterChange] where c > t0 && c < end {
                cuts.append(c)
            }
        }
        cuts.sort()
        for i in 0..<(cuts.count - 1) {
            let s = cuts[i], e = cuts[i + 1]
            let mid = (s + e) / 2
            guard !lanes(a, at: mid).isDisjoint(with: lanes(b, at: mid)) else { continue }
            let d0 = x(a, at: s) - x(b, at: s), d1 = x(a, at: e) - x(b, at: e)
            if overlap(a, b, d0) || overlap(a, b, d1) || (d0 > 0) != (d1 > 0) { return true }
        }
        return false
    }

    /// The lanes a thing is in (both while it changes).
    private func lanes(_ th: Thing, at t: Double) -> Set<Int> {
        if th.changes && t > th.changeAt && t < th.changeAt + Self.scooterChange { return [0, 1] }
        return [t > th.changeAt ? th.lane1 : th.lane0]
    }

    /// With a ahead of b by d (a.x - b.x): do they overlap, with a little room to spare?
    private func overlap(_ a: Thing, _ b: Thing, _ d: CGFloat) -> Bool { d < b.length + 5 && -d < a.length + 5 }

    // MARK: For tests

    /// Puts a thing on the road at bar x `x` right now (it moves like any other). Returns its id.
    @discardableResult
    func debugPlace(_ kind: Kind, lane: Int, x: CGFloat, speed: Double = 0, changeAt: Double? = nil, stopAt: Double? = nil) -> Int {
        let gt = gameTime
        var th = Thing(id: nextID, kind: kind, variant: nextID * 7, born: gt, x0: x, lane0: lane, lane1: lane, speed: speed)
        if let c = changeAt { th.changeAt = gt + c; th.lane1 = 1 - lane }
        if let s = stopAt { th.stopAt = gt + s }
        solveTimes(&th)
        add(th)
        return th.id
    }

    func thing(_ id: Int) -> Thing? { things.first { $0.id == id } }
}

// MARK: - The drawing

enum AmbulanceArt {

    typealias L = AmbulanceLayout
    typealias E = AmbulanceEngine

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    // dusk over Beirut
    static let skyTop     = rgb(0.05, 0.04, 0.15)
    static let skyMid     = rgb(0.21, 0.09, 0.31)
    static let skyLow     = rgb(0.66, 0.25, 0.36)
    static let skyGlow    = rgb(0.98, 0.56, 0.38)
    static let farCity    = rgb(0.29, 0.14, 0.34)
    static let nearCity   = rgb(0.13, 0.06, 0.19)
    static let landmark   = rgb(0.20, 0.10, 0.27)
    static let lit        = rgb(1.00, 0.82, 0.46)
    static let litCool    = rgb(0.78, 0.86, 1.00)
    static let pavement   = rgb(0.38, 0.31, 0.42)
    static let kerbFace   = rgb(0.22, 0.17, 0.27)
    static let asphaltTop = rgb(0.19, 0.15, 0.24)
    static let asphaltLow = rgb(0.11, 0.09, 0.15)
    static let laneMark   = rgb(0.98, 0.92, 0.70, 0.75)
    static let ink        = rgb(0.14, 0.08, 0.20)
    static let gold       = rgb(1.00, 0.86, 0.35)
    static let heartRed   = rgb(1.00, 0.30, 0.43)
    static let sirenRed   = rgb(1.00, 0.20, 0.26)
    static let sirenBlue  = rgb(0.25, 0.58, 1.00)
    static let crossRed   = rgb(0.92, 0.12, 0.20)

    private static let space = CGColorSpaceCreateDeviceRGB()
    private static func gradient(_ colors: [NSColor], _ locations: [CGFloat]) -> CGGradient {
        CGGradient(colorsSpace: space, colors: colors.map { $0.cgColor } as CFArray, locations: locations)!
    }
    private static let skyGradient = gradient([skyTop, skyMid, skyLow, skyGlow], [0, 0.45, 0.82, 1])
    private static let roadGradient = gradient([asphaltTop, asphaltLow], [0, 1])
    private static let lampGlow = gradient([rgb(1, 0.80, 0.45, 0.42), rgb(1, 0.80, 0.45, 0)], [0, 1])
    private static let redGlow = gradient([rgb(1, 0.22, 0.28, 0.62), rgb(1, 0.22, 0.28, 0)], [0, 1])
    private static let blueGlow = gradient([rgb(0.30, 0.60, 1, 0.62), rgb(0.30, 0.60, 1, 0)], [0, 1])
    private static let tailGlow = gradient([rgb(1, 0.15, 0.20, 0.55), rgb(1, 0.15, 0.20, 0)], [0, 1])
    private static let amberGlow = gradient([rgb(1, 0.68, 0.15, 0.7), rgb(1, 0.68, 0.15, 0)], [0, 1])
    private static let beamGradient = gradient([rgb(1, 0.95, 0.75, 0.20), rgb(1, 0.95, 0.75, 0)], [0, 1])
    private static let crossGlow = gradient([rgb(1, 0.25, 0.3, 0.55), rgb(1, 0.25, 0.3, 0)], [0, 1])
    private static let bodyGradient = gradient([rgb(1, 1, 1), rgb(0.86, 0.88, 0.95)], [0, 1])

    private static func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard let d = base.fontDescriptor.withDesign(.rounded) else { return base }
        return NSFont(descriptor: d, size: size) ?? base
    }
    static let titleFont = rounded(12.5, .bold)
    static let hintFont = rounded(9.5, .semibold)
    static let popFont = rounded(10.5, .heavy)
    static let bigFont = rounded(13, .heavy)
    static let smallFont = rounded(9, .semibold)
    static let bubbleFont = rounded(6.5, .bold)
    static let scoreFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .heavy)
    static let bestLabelFont = NSFont.systemFont(ofSize: 7, weight: .bold)

    static func smooth(_ x: Double) -> CGFloat { CGFloat(E.smooth(x)) }
    static func backOut(_ x: CGFloat) -> CGFloat { let u = min(max(x, 0), 1) - 1; return 1 + u * u * (2.7 * u + 1.7) }
    /// Cheap deterministic noise, 0 ..< 1.
    static func hash(_ a: Int, _ b: Int, _ c: Int = 0) -> CGFloat {
        var h = UInt32(truncatingIfNeeded: a &* 73856093 ^ b &* 19349663 ^ c &* 83492791)
        h ^= h >> 13; h = h &* 0x5bd1e995; h ^= h >> 15
        return CGFloat(h % 1000) / 1000
    }
    static func score(_ n: Int) -> String { String(format: "%04d", n) }

    private static func fill(_ r: NSRect, _ c: NSColor) { c.setFill(); r.fill() }
    private static func oval(_ r: NSRect, _ c: NSColor) { c.setFill(); NSBezierPath(ovalIn: r).fill() }
    private static func round(_ r: NSRect, _ radius: CGFloat, _ c: NSColor) {
        c.setFill(); NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
    }
    private static func glow(_ grad: CGGradient, at c: CGPoint, radius: CGFloat, alpha: CGFloat = 1) {
        guard let g = NSGraphicsContext.current?.cgContext, alpha > 0.01 else { return }
        g.saveGState()
        if alpha < 1 { g.setAlpha(alpha) }
        g.drawRadialGradient(grad, startCenter: c, startRadius: 0, endCenter: c, endRadius: radius, options: [])
        g.restoreGState()
    }
    private static func line(_ a: CGPoint, _ b: CGPoint, _ c: NSColor, _ w: CGFloat) {
        let p = NSBezierPath(); p.move(to: a); p.line(to: b)
        p.lineWidth = w; p.lineCapStyle = .round
        c.setStroke(); p.stroke()
    }

    // MARK: The whole bar

    /// The whole bar for an engine. `backing`: the window's pixels per point, if it is in one (the pictures drawn once
    /// get at least that many, and never fewer than 2).
    static func draw(_ e: E, in b: NSRect, backing: CGFloat? = nil) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let W = b.width
        let gt = e.displayTime
        let roll = e.phase == .title ? 0 : CGFloat(E.distance(at: gt))
        let scale = tileScale(backing: backing, context: g)
        g.saveGState()
        g.translateBy(x: b.minX, y: b.minY)
        g.clip(to: CGRect(x: 0, y: 0, width: W, height: b.height))

        drawSky(W, scale: scale)
        drawSkyline(W, scroll: roll * 0.18, scale: scale)
        for th in e.things where th.kind == .hospital { drawHospital(e, th, x: e.x(th, at: gt), t: gt) }
        drawStreet(W, roll: roll, scale: scale)
        for th in e.things where th.kind == .hospital { drawBay(e, th, x: e.x(th, at: gt), t: gt) }

        switch e.phase {
        case .title:
            drawTitle(e, width: W)
        case .playing, .over:
            drawRoad(e, t: gt)
            if e.phase == .playing { drawHUD(e, width: W, t: gt) } else { drawOver(e, width: W) }
        }
        GameMenuArt.drawBack(in: NSRect(x: 0, y: 0, width: L.backWidth, height: L.height))
        g.restoreGState()
    }

    /// Everything on the road and beside it, far to near, then the popups.
    static func drawRoad(_ e: E, t: Double, popups: Bool = true) {
        let q = e.lane(at: t)
        // patients waiting on the far pavement (the upper lane's roadside), behind the traffic
        for th in e.things where th.kind == .patient && th.lane0 == 0 { drawPatientThing(e, th, t: t) }
        // potholes lie flat on the road
        for th in e.things where th.kind == .pothole { drawThing(e, th, t: t) }
        // the traffic and the ambulance, the far lane first
        let traffic = e.things.filter { $0.kind.isHazard && $0.kind != .pothole }
        for th in traffic where E.lateral(th, at: t) <= q { drawThing(e, th, t: t) }
        drawTheAmbulance(e, t: t)
        for th in traffic where E.lateral(th, at: t) > q { drawThing(e, th, t: t) }
        // patients at the near kerb (the lower lane's roadside), in front of everything
        for th in e.things where th.kind == .patient && th.lane0 == 1 { drawPatientThing(e, th, t: t) }
        if popups { for p in e.popups { drawPopup(p, t: t) } }
    }

    // MARK: Sky and skyline

    // MARK: Pictures drawn once

    /// A picture drawn once (the sky, the skyline, the street) and slid about. `scale` pixels per point, so its own size
    /// in points is its pixel size / scale: it is always drawn back at exactly that size, never stretched.
    struct Tile {
        let image: CGImage
        let scale: CGFloat
        /// The width in points it was drawn for (the sky's is the bar's; the skyline's and the street's are their periods).
        let width: CGFloat
        var pointSize: CGSize { CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale) }
    }

    /// Off: the sky, the skyline and the street are drawn as vectors every frame, in the same places (the preview checks
    /// the pictures against them).
    static var drawsFromCache = true
    /// The pictures drawn so far, by name ("sky", "skyline", "street"): one each, at the latest scale and width.
    private(set) static var tiles: [String: Tile] = [:]
    /// For the preview: forget them, so the next frame draws them afresh.
    static func forgetTiles() { tiles = [:] }
    /// Above this many pixels per point the pictures are not kept (memory); the vectors are drawn instead.
    static let maxTileScale: CGFloat = 4

    /// How many pixels per point a picture drawn once gets: never fewer than the Touch Bar's 2 (on the real bar the
    /// context can report 1x while the glass is 2x, which is how v1.41.1's Two Cities came out pixelated), more when the
    /// window or the context has more. In steps of 0.5, so a hair of rounding in a context's scale is not a new picture.
    static func tileScale(backing: CGFloat?, context g: CGContext?) -> CGFloat {
        var s: CGFloat = 2
        if let b = backing, b.isFinite { s = max(s, b) }
        if let g {
            let m = g.userSpaceToDeviceSpaceTransform
            s = max(s, hypot(m.a, m.b), hypot(m.c, m.d))
        }
        return ((s - 0.01) * 2).rounded(.up) / 2
    }

    /// `x` moved to the nearest whole pixel of a picture at `scale` (0.5 pt at 2x): a picture drawn between pixels blurs,
    /// and one sliding between them shimmers.
    static func snap(_ x: CGFloat, _ scale: CGFloat) -> CGFloat { (x * scale).rounded() / scale }

    /// The named picture at `scale`, drawn now if it is not there yet (or was drawn for another scale or width). It
    /// spans `w` x `h` points from bar y `top`; the body draws in bar space. Nil above maxTileScale.
    static func tile(_ name: String, scale: CGFloat, width w: CGFloat, height h: CGFloat, top: CGFloat = 0,
                     _ body: () -> Void) -> Tile? {
        if let t = tiles[name], t.scale == scale, t.width == w { return t }
        guard scale <= maxTileScale, let img = makeImage(width: w, height: h, top: top, scale: scale, body) else { return nil }
        let t = Tile(image: img, scale: scale, width: w)
        tiles[name] = t
        return t
    }

    /// A picture of `w` x `h` points from bar y `top`, at `scale` pixels per point (the body draws in bar space).
    static func makeImage(width w: CGFloat, height h: CGFloat, top: CGFloat = 0, scale s: CGFloat, _ body: () -> Void) -> CGImage? {
        let pw = Int((w * s).rounded(.up)), ph = Int((h * s).rounded(.up))
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(ph))
        ctx.scaleBy(x: s, y: -s)
        ctx.translateBy(x: 0, y: -top)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        body()
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    /// Draws a picture right side up in the bar's top-down space with its top-left at (`x`, `y`): at its own size, on a
    /// whole pixel of it, with high-quality interpolation (for a screen finer than the picture, never a coarse one).
    static func drawTile(_ t: Tile, x: CGFloat, y: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let size = t.pointSize
        g.saveGState()
        g.interpolationQuality = .high
        g.translateBy(x: snap(x, t.scale), y: snap(y, t.scale) + size.height)
        g.scaleBy(x: 1, y: -1)
        g.draw(t.image, in: CGRect(origin: .zero, size: size))
        g.restoreGState()
    }

    /// What a picture is made from, drawn as vectors in its place instead (on the same pixel, clipped the same way).
    private static func drawArt(x: CGFloat, y: CGFloat, width w: CGFloat, height h: CGFloat, top: CGFloat = 0, scale: CGFloat,
                                _ body: () -> Void) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.translateBy(x: snap(x, scale), y: snap(y, scale) - top)
        g.clip(to: CGRect(x: 0, y: top, width: w, height: h))
        body()
        g.restoreGState()
    }

    /// The sky for a width (its gradient, the stars, the crescent moon), drawn once: it never moves.
    static func drawSky(_ W: CGFloat, scale: CGFloat) {
        if drawsFromCache, let t = tile("sky", scale: scale, width: W, height: tileHeight, { drawSkyArt(W) }) {
            drawTile(t, x: 0, y: 0)
        } else {
            drawArt(x: 0, y: 0, width: W, height: tileHeight, scale: scale) { drawSkyArt(W) }
        }
    }

    static func drawSkyArt(_ W: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.drawLinearGradient(skyGradient, start: .zero, end: CGPoint(x: 0, y: L.horizon + 0.4), options: [.drawsAfterEndLocation])
        // a few stars high up, and the crescent moon
        for i in 0..<26 {
            let x = hash(i, 1) * W, y = 0.8 + hash(i, 2) * 6.5
            let a = (0.35 + 0.5 * hash(i, 4)) * (1 - y / 9) * (0.6 + 0.4 * hash(i, 3))
            let r: CGFloat = hash(i, 5) > 0.8 ? 0.55 : 0.36
            oval(NSRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r), NSColor.white.withAlphaComponent(a))
        }
        let m = CGPoint(x: (W * 0.6).rounded(), y: 4.4)
        glow(lampGlow, at: m, radius: 6, alpha: 0.5)
        g.saveGState()
        let cut = CGMutablePath()
        cut.addRect(CGRect(x: m.x - 4, y: m.y - 4, width: 8, height: 8))
        cut.addEllipse(in: CGRect(x: m.x - 1.0, y: m.y - 3.0, width: 5.2, height: 5.2))
        g.addPath(cut)
        g.clip(using: .evenOdd)
        oval(NSRect(x: m.x - 2.6, y: m.y - 2.6, width: 5.2, height: 5.2), rgb(1, 0.95, 0.80))
        g.restoreGState()
    }

    static let tileWidth: CGFloat = 760
    static let tileHeight: CGFloat = 13

    /// The skyline, drawn once into a picture that slides (and repeats every `tileWidth` points), by whole pixels.
    static func drawSkyline(_ W: CGFloat, scroll: CGFloat, scale: CGFloat) {
        let t = drawsFromCache ? tile("skyline", scale: scale, width: tileWidth, height: tileHeight) { drawSkylineArt(width: tileWidth) } : nil
        var x = -snap(scroll.truncatingRemainder(dividingBy: tileWidth), scale)
        while x < W {
            if let t { drawTile(t, x: x, y: 0) } else {
                drawArt(x: x, y: 0, width: tileWidth, height: tileHeight, scale: scale) { drawSkylineArt(width: tileWidth) }
            }
            x += tileWidth
        }
    }

    /// The city on the horizon: a far row of blocks in the sunset haze, a near row of apartment blocks (balconies,
    /// lit windows, water tanks on the roofs), cedars, wires sagging between the roofs, and downtown's landmark pair:
    /// the cathedral's bell tower beside the mosque's blue dome and its minarets.
    static func drawSkylineArt(width P: CGFloat) {
        let H = L.horizon
        // far row
        var x: CGFloat = 0, k = 0
        while x < P {
            let w = 12 + hash(k, 1) * 22, h = 3.5 + hash(k, 2) * 4.5
            fill(NSRect(x: x, y: H - h, width: w, height: h + 0.5), farCity)
            for j in 0..<Int(w / 4) where hash(k, j, 3) > 0.62 {
                fill(NSRect(x: x + 1.5 + CGFloat(j) * 4, y: H - h + 1.2 + hash(k, j, 4) * (h - 2.4), width: 0.9, height: 0.8), lit.withAlphaComponent(0.55))
            }
            x += w + 0.5; k += 1
        }
        // the landmark pair, downtown
        let lx: CGFloat = 318
        drawLandmarks(at: lx)
        // near row of apartment blocks, leaving room around the landmark
        x = 0; k = 100
        var roofs: [CGPoint] = []
        while x < P - 6 {
            let w = 13 + hash(k, 1) * 15
            if x + w > lx - 30 && x < lx + 44 { x = lx + 44; continue }
            let h = 5.0 + hash(k, 2) * 6.2
            drawBlock(NSRect(x: x, y: H - h, width: min(w, P - x - 2), height: h + 0.5), seed: k)
            roofs.append(CGPoint(x: x + w * (0.3 + 0.4 * hash(k, 9)), y: H - h))
            x += w + 1 + hash(k, 3) * 4; k += 1
        }
        // wires sagging between some roofs (Beirut's famous tangle)
        let wire = NSBezierPath()
        for i in 0..<(roofs.count - 1) where hash(i, 7) > 0.45 {
            let a = CGPoint(x: roofs[i].x, y: roofs[i].y + 0.6), b = CGPoint(x: roofs[i + 1].x, y: roofs[i + 1].y + 0.9)
            guard b.x - a.x < 40 else { continue }
            let sag = 1.2 + hash(i, 8) * 1.6
            wire.move(to: a)
            wire.curve(to: b, controlPoint1: CGPoint(x: a.x + (b.x - a.x) * 0.3, y: max(a.y, b.y) + sag),
                       controlPoint2: CGPoint(x: a.x + (b.x - a.x) * 0.7, y: max(a.y, b.y) + sag))
        }
        wire.lineWidth = 0.35
        rgb(0.05, 0.02, 0.07, 0.85).setStroke(); wire.stroke()
        // cedars in front
        for cx in [CGFloat(150), 548, 700] { drawCedar(at: CGPoint(x: cx, y: H + 0.4), height: 8.6) }
    }

    private static func drawBlock(_ r: NSRect, seed k: Int) {
        let body = nearCity.blended(withFraction: 0.18 * hash(k, 4), of: farCity) ?? nearCity
        fill(r, body)
        // windows: a grid, some lit (warm), a few TV-blue
        let cols = max(1, Int((r.width - 2) / 2.6)), rows = max(1, Int((r.height - 1.5) / 2.2))
        for i in 0..<cols {
            for j in 0..<rows {
                let h = hash(k, i * 31 + j, 5)
                guard h > 0.48 else { continue }
                let c = h > 0.93 ? litCool.withAlphaComponent(0.8) : lit.withAlphaComponent(0.55 + 0.4 * hash(k, i, j))
                fill(NSRect(x: r.minX + 1.3 + CGFloat(i) * 2.6, y: r.minY + 1.3 + CGFloat(j) * 2.2, width: 1.0, height: 0.9), c)
            }
        }
        // balconies: a ledge every other floor, with a railing
        var y = r.minY + 2.9
        while y < r.maxY - 0.8 {
            fill(NSRect(x: r.minX - 0.4, y: y, width: r.width + 0.8, height: 0.45), rgb(0.33, 0.20, 0.38))
            y += 4.4
        }
        // on the roof: a water tank on legs, now and then a satellite dish or an antenna
        let tx = r.minX + 2 + hash(k, 6) * max(1, r.width - 6)
        if hash(k, 7) > 0.25 {
            fill(NSRect(x: tx, y: r.minY - 1.6, width: 2.4, height: 1.3), rgb(0.20, 0.11, 0.25))
            fill(NSRect(x: tx + 0.2, y: r.minY - 0.4, width: 0.3, height: 0.5), rgb(0.20, 0.11, 0.25))
            fill(NSRect(x: tx + 1.9, y: r.minY - 0.4, width: 0.3, height: 0.5), rgb(0.20, 0.11, 0.25))
        }
        if hash(k, 8) > 0.6 {
            let ax = r.maxX - 2.2
            line(CGPoint(x: ax, y: r.minY), CGPoint(x: ax, y: r.minY - 2.6), rgb(0.20, 0.11, 0.25), 0.3)
            line(CGPoint(x: ax - 0.9, y: r.minY - 1.9), CGPoint(x: ax + 0.9, y: r.minY - 1.9), rgb(0.20, 0.11, 0.25), 0.3)
        }
    }

    /// A Lebanese cedar: a short trunk under flat, spreading tiers.
    static func drawCedar(at p: CGPoint, height h: CGFloat) {
        let dark = rgb(0.07, 0.22, 0.14), light = rgb(0.16, 0.40, 0.24)
        fill(NSRect(x: p.x - 0.45, y: p.y - h * 0.32, width: 0.9, height: h * 0.32), rgb(0.22, 0.12, 0.09))
        let tiers: [(dy: CGFloat, w: CGFloat)] = [(0.30, 4.4), (0.50, 3.6), (0.68, 2.7), (0.84, 1.7), (0.98, 0.8)]
        for (i, t) in tiers.enumerated() {
            let y = p.y - h * t.dy, w = t.w * h / 8.6
            let tier = NSBezierPath()
            tier.move(to: CGPoint(x: p.x - w, y: y + 0.6))
            tier.curve(to: CGPoint(x: p.x + w, y: y + 0.6), controlPoint1: CGPoint(x: p.x - w * 0.4, y: y - 1.6), controlPoint2: CGPoint(x: p.x + w * 0.4, y: y - 1.6))
            tier.close()
            dark.setFill(); tier.fill()
            if i < 3 { fill(NSRect(x: p.x - w * 0.55, y: y - 0.55, width: w * 1.1, height: 0.35), light) }
        }
    }

    /// Downtown's pair, side by side: St George's bell tower and the Mohammad al-Amin mosque (a big blue dome, four
    /// slender minarets). Silhouettes, a little lighter than the city so they stand out against the glow.
    static func drawLandmarks(at x: CGFloat) {
        let H = L.horizon
        let stone = landmark
        // the cathedral: a nave with a pediment and the tall bell tower beside it, a lit cross on top
        fill(NSRect(x: x - 24, y: H - 5.6, width: 13, height: 6), stone)
        let ped = NSBezierPath()
        ped.move(to: CGPoint(x: x - 24.6, y: H - 5.5)); ped.line(to: CGPoint(x: x - 17.5, y: H - 8.2)); ped.line(to: CGPoint(x: x - 10.4, y: H - 5.5)); ped.close()
        stone.setFill(); ped.fill()
        fill(NSRect(x: x - 11, y: H - 10.2, width: 4.2, height: 10.6), stone)
        let spire = NSBezierPath()
        spire.move(to: CGPoint(x: x - 11.3, y: H - 10.1)); spire.line(to: CGPoint(x: x - 8.9, y: H - 11.9)); spire.line(to: CGPoint(x: x - 6.5, y: H - 10.1)); spire.close()
        stone.setFill(); spire.fill()
        fill(NSRect(x: x - 9.85, y: H - 8.6, width: 1.9, height: 1.6), lit.withAlphaComponent(0.75))       // the belfry, lit
        fill(NSRect(x: x - 9.05, y: H - 13.0, width: 0.35, height: 1.5), lit)                              // the cross
        fill(NSRect(x: x - 9.5, y: H - 12.55, width: 1.25, height: 0.35), lit)
        for i in 0..<3 { fill(NSRect(x: x - 22.6 + CGFloat(i) * 3.4, y: H - 4.0, width: 1.0, height: 2.0), lit.withAlphaComponent(0.5)) }
        // the mosque: a block, the dome, four minarets
        fill(NSRect(x: x - 3, y: H - 5.0, width: 20, height: 5.4), stone)
        let dome = NSBezierPath()
        dome.move(to: CGPoint(x: x - 0.6, y: H - 4.8))
        dome.curve(to: CGPoint(x: x + 7, y: H - 11.6), controlPoint1: CGPoint(x: x - 0.8, y: H - 9.0), controlPoint2: CGPoint(x: x + 3.0, y: H - 11.6))
        dome.curve(to: CGPoint(x: x + 14.6, y: H - 4.8), controlPoint1: CGPoint(x: x + 11.0, y: H - 11.6), controlPoint2: CGPoint(x: x + 14.8, y: H - 9.0))
        dome.close()
        rgb(0.20, 0.27, 0.56).setFill(); dome.fill()
        let rim = NSBezierPath()
        rim.move(to: CGPoint(x: x + 9.6, y: H - 10.9))
        rim.curve(to: CGPoint(x: x + 13.8, y: H - 6.0), controlPoint1: CGPoint(x: x + 12.2, y: H - 10.2), controlPoint2: CGPoint(x: x + 13.6, y: H - 8.4))
        rim.lineWidth = 0.6; rgb(0.98, 0.62, 0.45, 0.7).setStroke(); rim.stroke()            // the sunset on its rim
        fill(NSRect(x: x + 6.8, y: H - 13.0, width: 0.4, height: 1.5), gold)                    // the finial
        for mx in [x - 4.2, x - 1.4, x + 15.4, x + 18.2] as [CGFloat] {
            fill(NSRect(x: mx, y: H - 11.4, width: 1.25, height: 11.8), stone)
            fill(NSRect(x: mx - 0.35, y: H - 8.6, width: 1.95, height: 0.6), stone)              // its balcony
            let cap = NSBezierPath()
            cap.move(to: CGPoint(x: mx - 0.1, y: H - 11.3)); cap.line(to: CGPoint(x: mx + 0.625, y: H - 12.9)); cap.line(to: CGPoint(x: mx + 1.35, y: H - 11.3)); cap.close()
            stone.setFill(); cap.fill()
            fill(NSRect(x: mx + 0.35, y: H - 9.9, width: 0.55, height: 0.5), rgb(0.6, 1.0, 0.7, 0.85))   // a green light
        }
        for i in 0..<4 { fill(NSRect(x: x + 0.2 + CGFloat(i) * 3.7, y: H - 3.2, width: 1.2, height: 1.8), lit.withAlphaComponent(0.55)) }
    }

    // MARK: The street

    /// The street repeats every `streetPeriod` points (one lamp, seven lane marks): drawn once into a picture that rolls
    /// at road speed, by whole pixels. It spans from the lamp's head (y 2) to the bottom edge.
    static let streetPeriod: CGFloat = 168
    static let streetTop: CGFloat = 2

    /// The far pavement with its lamps, the road, the lane marks: rolling at road speed.
    static func drawStreet(_ W: CGFloat, roll: CGFloat, scale: CGFloat) {
        let h = L.height - streetTop
        let t = drawsFromCache ? tile("street", scale: scale, width: streetPeriod, height: h, top: streetTop) { drawStreetArt() } : nil
        var x = -snap(roll.truncatingRemainder(dividingBy: streetPeriod), scale)
        while x < W {
            if let t { drawTile(t, x: x, y: streetTop) } else {
                drawArt(x: x, y: streetTop, width: streetPeriod, height: h, top: streetTop, scale: scale) { drawStreetArt() }
            }
            x += streetPeriod
        }
    }

    static func drawStreetArt() {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let P = streetPeriod
        fill(NSRect(x: 0, y: L.horizon, width: P, height: L.kerb - L.horizon - 0.55), pavement)
        fill(NSRect(x: 0, y: L.kerb - 0.6, width: P, height: 0.6), kerbFace)
        g.saveGState()
        g.clip(to: CGRect(x: 0, y: L.kerb, width: P, height: L.height - L.kerb))
        g.drawLinearGradient(roadGradient, start: CGPoint(x: 0, y: L.kerb), end: CGPoint(x: 0, y: L.height), options: [])
        g.restoreGState()
        // a street lamp on the far pavement, and its light on the road
        let lx: CGFloat = 80
        oval(NSRect(x: lx - 12, y: L.kerb + 0.6, width: 30, height: 4.6), rgb(1, 0.78, 0.45, 0.07))
        fill(NSRect(x: lx - 0.4, y: 3.2, width: 0.8, height: L.kerb - 3.6), rgb(0.08, 0.05, 0.11))
        let arm = NSBezierPath()
        arm.move(to: CGPoint(x: lx, y: 3.6))
        arm.curve(to: CGPoint(x: lx + 4.0, y: 3.4), controlPoint1: CGPoint(x: lx, y: 2.2), controlPoint2: CGPoint(x: lx + 2.6, y: 2.4))
        arm.lineWidth = 0.6; rgb(0.08, 0.05, 0.11).setStroke(); arm.stroke()
        glow(lampGlow, at: CGPoint(x: lx + 4.0, y: 3.9), radius: 7)
        round(NSRect(x: lx + 2.9, y: 3.3, width: 2.4, height: 1.0), 0.5, rgb(1, 0.86, 0.55))
        // the lane marks
        var dx: CGFloat = 0
        while dx < P {
            fill(NSRect(x: dx, y: L.dividerY, width: 11, height: 0.8), laneMark)
            dx += 24
        }
    }

    // MARK: The hospital

    /// The hospital on the far pavement: a white block of lit windows, a red cross glowing on its roof, an ER canopy.
    static func drawHospital(_ e: E, _ th: E.Thing, x: CGFloat, t: Double) {
        let left = x - 18, w = th.length + 32, top: CGFloat = 0.8
        let H = L.horizon
        fill(NSRect(x: left, y: top + 2.6, width: w, height: H - top - 2.2), rgb(0.80, 0.82, 0.92))
        fill(NSRect(x: left, y: top + 2.6, width: w, height: 0.7), rgb(0.62, 0.64, 0.78))
        fill(NSRect(x: left + w - 0.8, y: top + 2.6, width: 0.8, height: H - top - 2.2), rgb(0.62, 0.64, 0.78))
        // windows
        for i in 0..<Int((w - 4) / 3.6) {
            for j in 0..<3 {
                let c = hash(th.id, i * 5 + j, 3) > 0.35 ? litCool : rgb(0.45, 0.50, 0.68)
                fill(NSRect(x: left + 2.2 + CGFloat(i) * 3.6, y: top + 4.2 + CGFloat(j) * 2.3, width: 1.6, height: 1.1), c)
            }
        }
        // the sign on the roof: a white board with a red cross, glowing
        let sx = left + w * 0.5
        glow(crossGlow, at: CGPoint(x: sx, y: top + 1.6), radius: 10, alpha: 0.8 + 0.2 * CGFloat(sin(t * 4)))
        round(NSRect(x: sx - 3.4, y: top - 0.6, width: 6.8, height: 4.0), 0.8, .white)
        fill(NSRect(x: sx - 0.55, y: top - 0.1, width: 1.1, height: 3.0), crossRed)
        fill(NSRect(x: sx - 1.6, y: top + 0.95, width: 3.2, height: 1.0), crossRed)
        // the ER canopy over the bay's doors
        fill(NSRect(x: x + 6, y: H - 4.2, width: th.length - 12, height: 1.3), crossRed)
        fill(NSRect(x: x + 10, y: H - 2.9, width: th.length - 20, height: 2.9), rgb(0.95, 0.85, 0.55, 0.9))
        text("ER", font: NSFont.systemFont(ofSize: 4.6, weight: .heavy), color: .white, x: x + th.length / 2, midY: H - 3.55, align: 0.5)
    }

    /// The ambulance bay painted on the upper lane in front of it: a glowing box with a red cross. It pulses while
    /// there are patients to deliver.
    static func drawBay(_ e: E, _ th: E.Thing, x: CGFloat, t: Double) {
        let r = NSRect(x: x, y: L.kerb + 0.7, width: th.length, height: L.dividerY - L.kerb - 1.4)
        let pulse = th.fate == .live && e.onBoard > 0 ? 0.6 + 0.4 * CGFloat(sin(t * 7)) : 0.35
        let done = th.fate == .delivered
        let tint = done ? gold : crossRed
        tint.withAlphaComponent(0.20 * pulse).setFill(); NSBezierPath(rect: r).fill()
        let edge = NSBezierPath(rect: r.insetBy(dx: 0.3, dy: 0.3))
        edge.setLineDash([2.2, 1.6], count: 2, phase: 0)
        edge.lineWidth = 0.6
        NSColor.white.withAlphaComponent(0.35 + 0.4 * pulse).setStroke(); edge.stroke()
        let c = CGPoint(x: r.midX, y: r.midY)
        fill(NSRect(x: c.x - 0.8, y: c.y - 2.6, width: 1.6, height: 5.2), tint.withAlphaComponent(0.55 + 0.4 * pulse))
        fill(NSRect(x: c.x - 2.6, y: c.y - 0.8, width: 5.2, height: 1.6), tint.withAlphaComponent(0.55 + 0.4 * pulse))
    }

    // MARK: Traffic

    static func drawThing(_ e: E, _ th: E.Thing, t: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let x = e.x(th, at: t)
        guard x < e.width + 30, x + th.length > -30 else { return }
        let lat = E.lateral(th, at: t)
        var y = L.wheelY(at: lat)
        var spin: CGFloat = 0, alpha: CGFloat = 1, dx: CGFloat = 0
        if th.fate == .hit {
            // knocked aside: it skids off, turning, and fades
            let a = CGFloat(t - th.resolvedAt)
            guard a < 0.9 else { return }
            spin = (th.variant % 2 == 0 ? -1 : 1) * 0.5 * min(1, a / 0.3)
            dx = 14 * min(1, a / 0.5)
            y -= 2.5 * sin(.pi * min(1, a / 0.5))
            alpha = 1 - max(0, (a - 0.4) / 0.5)
        }
        g.saveGState()
        if alpha < 1 { g.setAlpha(alpha) }
        g.translateBy(x: x + dx, y: y)
        if spin != 0 { g.translateBy(x: th.length / 2, y: -4); g.rotate(by: spin); g.translateBy(x: -th.length / 2, y: 4) }
        switch th.kind {
        case .car: drawCar(color: th.variant % carColors.count, t: t)
        case .taxi: drawTaxi(th, t: t)
        case .scooter: drawScooter(th, t: t)
        case .pothole: drawPothole(seed: th.variant)
        case .cart: drawCart(t: t, seed: th.variant)
        case .patient, .hospital: break
        }
        g.restoreGState()
    }

    /// Beirut traffic: cream, red, teal, yellow, silver, navy.
    static let carColors: [NSColor] = [rgb(0.93, 0.88, 0.74), rgb(0.86, 0.22, 0.24), rgb(0.16, 0.62, 0.66),
                                       rgb(0.98, 0.78, 0.22), rgb(0.70, 0.72, 0.78), rgb(0.26, 0.34, 0.66)]
    static let glass = rgb(0.18, 0.22, 0.36)

    private static func wheel(_ c: CGPoint, _ r: CGFloat) {
        oval(NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), rgb(0.08, 0.07, 0.10))
        oval(NSRect(x: c.x - r * 0.42, y: c.y - r * 0.42, width: r * 0.84, height: r * 0.84), rgb(0.62, 0.62, 0.68))
    }

    private static func shadow(length l: CGFloat) {
        oval(NSRect(x: 0.5, y: -0.9, width: l - 1, height: 1.9), NSColor.black.withAlphaComponent(0.35))
    }

    /// A small sedan facing right (it drives the same way, slower): local space, rear bumper at x 0, wheels on y 0.
    static func drawCar(color i: Int, t: Double) {
        let c = carColors[i]
        let dark = c.blended(withFraction: 0.35, of: .black) ?? c
        shadow(length: 22)
        glow(tailGlow, at: CGPoint(x: 0.4, y: -4.4), radius: 4.5)
        let cabin = NSBezierPath()
        cabin.move(to: CGPoint(x: 4.4, y: -5.4)); cabin.line(to: CGPoint(x: 7.0, y: -8.7)); cabin.line(to: CGPoint(x: 14.6, y: -8.7))
        cabin.line(to: CGPoint(x: 17.8, y: -5.4)); cabin.close()
        dark.setFill(); cabin.fill()
        round(NSRect(x: 0, y: -5.9, width: 22, height: 4.2), 1.6, c)
        let w1 = NSBezierPath()
        w1.move(to: CGPoint(x: 5.6, y: -5.7)); w1.line(to: CGPoint(x: 7.6, y: -8.0)); w1.line(to: CGPoint(x: 10.7, y: -8.0)); w1.line(to: CGPoint(x: 10.7, y: -5.7)); w1.close()
        let w2 = NSBezierPath()
        w2.move(to: CGPoint(x: 11.4, y: -5.7)); w2.line(to: CGPoint(x: 11.4, y: -8.0)); w2.line(to: CGPoint(x: 14.1, y: -8.0)); w2.line(to: CGPoint(x: 16.6, y: -5.7)); w2.close()
        glass.setFill(); w1.fill(); w2.fill()
        fill(NSRect(x: 7.4, y: -7.7, width: 1.6, height: 0.5), NSColor.white.withAlphaComponent(0.35))
        fill(NSRect(x: 0.8, y: -5.6, width: 20.4, height: 0.5), NSColor.white.withAlphaComponent(0.28))   // a highlight
        fill(NSRect(x: 11.0, y: -5.4, width: 0.35, height: 3.0), dark)                                       // the door
        round(NSRect(x: -0.2, y: -5.2, width: 1.1, height: 1.4), 0.4, rgb(1, 0.2, 0.25))                    // tail light
        round(NSRect(x: 21.1, y: -5.0, width: 1.0, height: 1.0), 0.4, rgb(1, 0.95, 0.72))                   // head light
        wheel(CGPoint(x: 4.6, y: -1.7), 1.9)
        wheel(CGPoint(x: 17.4, y: -1.7), 1.9)
    }

    /// The "service": an old cream Mercedes with a red plate and a taxi sign. It may stop dead for a fare: hazard lights
    /// blink first, the brake lights flare, and the driver asks "service?".
    static func drawTaxi(_ th: E.Thing, t: Double) {
        let c = rgb(0.95, 0.91, 0.78), dark = rgb(0.70, 0.64, 0.50)
        let warning = th.stopAt.isFinite && t > th.stopAt - E.taxiTelegraph
        let braking = th.stopAt.isFinite && t > th.stopAt
        let blinkOn = warning && Int((t - th.stopAt + 10) * 6) % 2 == 0
        shadow(length: 24)
        glow(tailGlow, at: CGPoint(x: 0.4, y: -4.4), radius: braking ? 7 : 4.5)
        let cabin = NSBezierPath()
        cabin.move(to: CGPoint(x: 5.0, y: -5.8)); cabin.line(to: CGPoint(x: 7.2, y: -9.2)); cabin.line(to: CGPoint(x: 16.2, y: -9.2))
        cabin.line(to: CGPoint(x: 19.0, y: -5.8)); cabin.close()
        dark.setFill(); cabin.fill()
        round(NSRect(x: 0, y: -6.2, width: 24, height: 4.5), 1.2, c)
        let w1 = NSBezierPath()
        w1.move(to: CGPoint(x: 6.1, y: -6.0)); w1.line(to: CGPoint(x: 7.8, y: -8.5)); w1.line(to: CGPoint(x: 11.3, y: -8.5)); w1.line(to: CGPoint(x: 11.3, y: -6.0)); w1.close()
        let w2 = NSBezierPath()
        w2.move(to: CGPoint(x: 12.0, y: -6.0)); w2.line(to: CGPoint(x: 12.0, y: -8.5)); w2.line(to: CGPoint(x: 15.7, y: -8.5)); w2.line(to: CGPoint(x: 17.9, y: -6.0)); w2.close()
        glass.setFill(); w1.fill(); w2.fill()
        // the taxi sign, the red plate, the star on the bonnet
        round(NSRect(x: 9.4, y: -11.0, width: 5.0, height: 1.9), 0.5, rgb(0.95, 0.22, 0.22))
        fill(NSRect(x: 10.2, y: -10.5, width: 3.4, height: 0.5), NSColor.white.withAlphaComponent(0.85))
        fill(NSRect(x: 0.4, y: -3.6, width: 2.2, height: 1.1), rgb(0.85, 0.12, 0.15))
        fill(NSRect(x: 0.7, y: -3.25, width: 1.6, height: 0.35), .white)
        oval(NSRect(x: 23.2, y: -6.9, width: 0.9, height: 0.9), rgb(0.85, 0.86, 0.9))
        fill(NSRect(x: 0.6, y: -6.0, width: 22.8, height: 0.5), NSColor.white.withAlphaComponent(0.4))
        round(NSRect(x: -0.2, y: -5.4, width: 1.2, height: 1.6), 0.4, braking ? rgb(1, 0.35, 0.35) : rgb(1, 0.2, 0.25))
        round(NSRect(x: 23.1, y: -5.1, width: 1.0, height: 1.0), 0.4, rgb(1, 0.95, 0.72))
        if blinkOn {   // hazard lights, both ends
            glow(amberGlow, at: CGPoint(x: 0.3, y: -6.3), radius: 4)
            glow(amberGlow, at: CGPoint(x: 23.8, y: -6.0), radius: 4)
            oval(NSRect(x: -0.3, y: -6.9, width: 1.2, height: 1.2), rgb(1, 0.75, 0.2))
            oval(NSRect(x: 23.2, y: -6.6, width: 1.2, height: 1.2), rgb(1, 0.75, 0.2))
        }
        wheel(CGPoint(x: 5.0, y: -1.7), 2.0)
        wheel(CGPoint(x: 19.0, y: -1.7), 2.0)
        // "service?" from the driver's window, while it pulls over
        if th.stopAt.isFinite {
            let a = t - (th.stopAt - E.taxiTelegraph)
            if a > 0 && a < 1.5 { bubble("service?", at: CGPoint(x: 16, y: -12.6), age: a, life: 1.5) }
        }
    }

    /// A delivery scooter (a rider in a helmet, a box on the back). Before it cuts across, its arrow blinks and it
    /// wobbles.
    static func drawScooter(_ th: E.Thing, t: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let warn = th.changes && t > th.changeAt - E.scooterTelegraph && t < th.changeAt + E.scooterChange
        let wobble: CGFloat = warn ? 0.09 * CGFloat(sin(t * 26)) : 0
        shadow(length: 13)
        glow(tailGlow, at: CGPoint(x: 0.3, y: -3.4), radius: 3.5)
        g.saveGState()
        g.translateBy(x: 6.5, y: 0); g.rotate(by: wobble); g.translateBy(x: -6.5, y: 0)
        let body = NSBezierPath()
        body.move(to: CGPoint(x: 0.6, y: -2.2)); body.line(to: CGPoint(x: 9.6, y: -2.2)); body.line(to: CGPoint(x: 11.3, y: -7.6))
        body.line(to: CGPoint(x: 10.0, y: -7.8)); body.line(to: CGPoint(x: 8.6, y: -3.9)); body.line(to: CGPoint(x: 2.6, y: -3.9)); body.line(to: CGPoint(x: 0.6, y: -4.6)); body.close()
        rgb(0.92, 0.25, 0.32).setFill(); body.fill()
        fill(NSRect(x: 9.8, y: -8.4, width: 2.2, height: 0.6), rgb(0.15, 0.13, 0.18))                      // handlebar
        round(NSRect(x: 0.0, y: -8.9, width: 4.6, height: 4.4), 0.7, rgb(1.0, 0.62, 0.16))                 // the box
        fill(NSRect(x: 0.6, y: -7.4, width: 3.4, height: 0.7), rgb(0.95, 0.95, 0.9))
        // the rider
        round(NSRect(x: 4.8, y: -9.2, width: 3.6, height: 5.2), 1.4, rgb(0.20, 0.30, 0.48))
        line(CGPoint(x: 7.8, y: -8.2), CGPoint(x: 10.4, y: -8.2), rgb(0.20, 0.30, 0.48), 1.0)            // arm
        line(CGPoint(x: 6.6, y: -4.4), CGPoint(x: 8.8, y: -3.2), rgb(0.12, 0.12, 0.2), 1.1)              // leg
        oval(NSRect(x: 5.0, y: -12.6, width: 3.6, height: 3.6), rgb(0.98, 0.84, 0.25))                    // helmet
        fill(NSRect(x: 7.1, y: -11.4, width: 1.6, height: 1.2), glass)                                    // visor
        g.restoreGState()
        wheel(CGPoint(x: 2.2, y: -1.5), 1.5)
        wheel(CGPoint(x: 10.9, y: -1.5), 1.5)
        if warn && Int((t + 10) * 7) % 2 == 0 {
            // the blinker, and an arrow pointing where it is going
            glow(amberGlow, at: CGPoint(x: 11.6, y: -6.4), radius: 3.5)
            let up = th.lane1 < th.lane0
            let ax: CGFloat = 16.5, ay: CGFloat = up ? -10.5 : -3.0
            let arrow = NSBezierPath()
            if up {
                arrow.move(to: CGPoint(x: ax - 2.3, y: ay + 1.2)); arrow.line(to: CGPoint(x: ax, y: ay - 1.5)); arrow.line(to: CGPoint(x: ax + 2.3, y: ay + 1.2))
            } else {
                arrow.move(to: CGPoint(x: ax - 2.3, y: ay - 1.2)); arrow.line(to: CGPoint(x: ax, y: ay + 1.5)); arrow.line(to: CGPoint(x: ax + 2.3, y: ay - 1.2))
            }
            arrow.lineWidth = 1.3; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
            ink.withAlphaComponent(0.8).setStroke(); arrow.lineWidth = 2.4; arrow.stroke()
            rgb(1, 0.78, 0.2).setStroke(); arrow.lineWidth = 1.3; arrow.stroke()
        }
    }

    /// A pothole full of rain, with a traffic cone beside it.
    static func drawPothole(seed: Int) {
        oval(NSRect(x: 1.0, y: -1.7, width: 13.5, height: 3.1), rgb(0.05, 0.04, 0.07))
        let lip = NSBezierPath()
        lip.move(to: CGPoint(x: 1.5, y: -0.4))
        lip.curve(to: CGPoint(x: 14.0, y: -0.4), controlPoint1: CGPoint(x: 4.5, y: 1.6), controlPoint2: CGPoint(x: 11, y: 1.6))
        lip.lineWidth = 0.5; rgb(0.42, 0.36, 0.48).setStroke(); lip.stroke()
        oval(NSRect(x: 3.8, y: -1.1, width: 6.5, height: 1.3), rgb(0.35, 0.40, 0.62, 0.8))                 // water
        fill(NSRect(x: 5.4, y: -0.75, width: 2.6, height: 0.35), rgb(1, 0.85, 0.6, 0.8))                     // a lamp in it
        // the cone
        let cone = NSBezierPath()
        cone.move(to: CGPoint(x: -1.6, y: 0.2)); cone.line(to: CGPoint(x: 0.0, y: -5.4)); cone.line(to: CGPoint(x: 1.6, y: 0.2)); cone.close()
        rgb(1.0, 0.45, 0.12).setFill(); cone.fill()
        fill(NSRect(x: -0.95, y: -2.9, width: 1.9, height: 0.8), .white)
        fill(NSRect(x: -2.1, y: -0.2, width: 4.2, height: 0.7), rgb(0.85, 0.35, 0.1))
    }

    /// A ka'ak cart: a wooden barrow, sesame rings in the glass case, a striped parasol.
    static func drawCart(t: Double, seed: Int) {
        shadow(length: 17)
        line(CGPoint(x: 1.6, y: -3.4), CGPoint(x: 1.2, y: 0), rgb(0.35, 0.2, 0.1), 0.8)                     // its leg
        line(CGPoint(x: 15.0, y: -5.4), CGPoint(x: 17.6, y: -6.4), rgb(0.35, 0.2, 0.1), 0.7)                // handles
        round(NSRect(x: 1.0, y: -7.4, width: 14.4, height: 4.2), 0.6, rgb(0.66, 0.40, 0.20))
        fill(NSRect(x: 1.0, y: -5.4, width: 14.4, height: 0.3), rgb(0.45, 0.26, 0.12))
        round(NSRect(x: 2.0, y: -10.4, width: 12.4, height: 3.1), 0.5, rgb(0.85, 0.92, 1.0, 0.55))
        rgb(0.92, 0.66, 0.30).setStroke()
        for i in 0..<3 {
            let ring = NSBezierPath(ovalIn: NSRect(x: 3.2 + CGFloat(i) * 3.8, y: -9.9, width: 2.6, height: 2.1))
            ring.lineWidth = 0.8; ring.stroke()
        }
        line(CGPoint(x: 8.2, y: -10.4), CGPoint(x: 8.2, y: -14.2), rgb(0.3, 0.25, 0.3), 0.5)               // the pole
        let canopy = NSBezierPath()
        canopy.move(to: CGPoint(x: 1.6, y: -13.6))
        canopy.curve(to: CGPoint(x: 14.8, y: -13.6), controlPoint1: CGPoint(x: 4.0, y: -17.4), controlPoint2: CGPoint(x: 12.4, y: -17.4))
        canopy.close()
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        canopy.addClip()
        for i in 0..<6 { fill(NSRect(x: 1.6 + CGFloat(i) * 2.2, y: -17.5, width: 2.2, height: 4.0), i % 2 == 0 ? rgb(0.95, 0.25, 0.28) : .white) }
        g.restoreGState()
        wheel(CGPoint(x: 9.0, y: -2.1), 2.2)
    }

    // MARK: Patients

    static let skin = [rgb(0.95, 0.76, 0.60), rgb(0.80, 0.58, 0.42), rgb(0.62, 0.42, 0.30)]
    static let shirts = [rgb(1.0, 0.55, 0.70), rgb(0.40, 0.80, 0.95), rgb(1.0, 0.82, 0.30), rgb(0.62, 0.92, 0.55)]

    static func drawPatientThing(_ e: E, _ th: E.Thing, t: Double) {
        var x = e.x(th, at: t) + th.length / 2
        guard x > -20, x < e.width + 20 else { return }
        var feet = CGPoint(x: x, y: th.lane0 == 0 ? L.kerb - 0.7 : L.height + 0.6)
        var scale: CGFloat = 1, alpha: CGFloat = 1
        if th.fate == .picked {
            // they hop in: up in an arc into the ambulance's side door, shrinking
            let a = CGFloat((t - th.resolvedAt) / 0.32)
            guard a < 1 else { return }
            let door = CGPoint(x: L.ambulanceX + 11, y: L.wheelY(at: e.lane(at: t)) - 4)
            x = x + (door.x - x) * a
            feet = CGPoint(x: x, y: feet.y + (door.y - feet.y) * a - 9 * sin(.pi * a))
            scale = 1 - 0.5 * a
            alpha = 1 - max(0, (a - 0.6) / 0.4)
        } else if th.fate == .passed {
            // left behind: they shrug and stop waving (still drawn as they go by)
        }
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        if alpha < 1 { g.setAlpha(alpha) }
        g.translateBy(x: feet.x, y: feet.y); g.scaleBy(x: scale, y: scale)
        drawPatient(variant: th.variant % 3, wave: th.fate == .live ? CGFloat(sin(t * 9 + Double(th.id))) : -0.6,
                    marker: th.fate == .live, t: t, seed: th.id)
        g.restoreGState()
    }

    /// A patient waving the ambulance down: 0 a bandaged head, 1 an arm in a sling and a leg in a cast, 2 Teta with
    /// her headscarf and cane. A marker (a white bubble with a red cross) bobs over them. Local space: feet at 0.
    static func drawPatient(variant v: Int, wave: CGFloat, marker: Bool, t: Double, seed: Int) {
        let s = skin[seed % skin.count], shirt = shirts[(seed / 3) % shirts.count]
        let pants = rgb(0.22, 0.24, 0.40)
        // legs
        if v == 2 {
            let skirt = NSBezierPath()
            skirt.move(to: CGPoint(x: -2.0, y: 0)); skirt.line(to: CGPoint(x: -1.4, y: -4.2)); skirt.line(to: CGPoint(x: 1.4, y: -4.2)); skirt.line(to: CGPoint(x: 2.0, y: 0)); skirt.close()
            rgb(0.42, 0.22, 0.48).setFill(); skirt.fill()
        } else {
            fill(NSRect(x: -1.5, y: -3.4, width: 1.2, height: 3.4), pants)
            fill(NSRect(x: 0.3, y: -3.4, width: 1.2, height: 3.4), v == 1 ? .white : pants)               // the cast
        }
        // body
        round(NSRect(x: -1.9, y: -6.9, width: 3.8, height: 3.9), 1.1, v == 2 ? rgb(0.30, 0.30, 0.45) : shirt)
        // arms: one waving over the head, the other down (in a sling, or on the cane)
        let sh = CGPoint(x: 1.5, y: -6.2)
        let hand = CGPoint(x: sh.x + 1.6 + 0.9 * wave, y: sh.y - 3.2 + 0.5 * abs(wave))
        line(sh, hand, v == 2 ? rgb(0.30, 0.30, 0.45) : shirt, 1.0)
        oval(NSRect(x: hand.x - 0.65, y: hand.y - 0.65, width: 1.3, height: 1.3), s)
        switch v {
        case 1:
            round(NSRect(x: -2.6, y: -6.0, width: 2.6, height: 1.5), 0.6, .white)                              // the sling
        case 2:
            line(CGPoint(x: -1.6, y: -5.2), CGPoint(x: -2.6, y: -3.8), rgb(0.30, 0.30, 0.45), 0.9)
            line(CGPoint(x: -2.7, y: -4.2), CGPoint(x: -3.0, y: 0), rgb(0.55, 0.36, 0.20), 0.6)                 // the cane
        default:
            line(CGPoint(x: -1.5, y: -6.2), CGPoint(x: -2.2, y: -3.7), shirt, 1.0)
        }
        // head
        oval(NSRect(x: -1.7, y: -10.3, width: 3.4, height: 3.4), s)
        switch v {
        case 2:
            let scarf = NSBezierPath()
            scarf.move(to: CGPoint(x: -2.0, y: -7.0))
            scarf.curve(to: CGPoint(x: 2.0, y: -7.0), controlPoint1: CGPoint(x: -2.6, y: -11.6), controlPoint2: CGPoint(x: 2.6, y: -11.6))
            scarf.line(to: CGPoint(x: 1.2, y: -8.2)); scarf.curve(to: CGPoint(x: -1.2, y: -8.2), controlPoint1: CGPoint(x: 1.4, y: -10.4), controlPoint2: CGPoint(x: -1.4, y: -10.4))
            scarf.close()
            rgb(0.98, 0.92, 0.96).setFill(); scarf.fill()
        default:
            let hair = NSBezierPath()
            hair.move(to: CGPoint(x: -1.8, y: -8.6))
            hair.curve(to: CGPoint(x: 1.8, y: -8.6), controlPoint1: CGPoint(x: -1.8, y: -10.9), controlPoint2: CGPoint(x: 1.8, y: -10.9))
            hair.close()
            rgb(0.18, 0.11, 0.08).setFill(); hair.fill()
            if v == 0 {   // the bandage, a spot of red on it
                fill(NSRect(x: -1.8, y: -9.4, width: 3.6, height: 0.9), .white)
                oval(NSRect(x: 0.5, y: -9.4, width: 0.8, height: 0.8), crossRed)
            }
        }
        oval(NSRect(x: 0.5, y: -8.9, width: 0.6, height: 0.7), ink)                                          // an eye
        // the marker
        if marker {
            let m = CGPoint(x: -4.6, y: -9.9 + 0.5 * CGFloat(sin(t * 4 + Double(seed))))
            oval(NSRect(x: m.x - 2.3, y: m.y - 2.3, width: 4.6, height: 4.6), .white)
            fill(NSRect(x: m.x - 0.45, y: m.y - 1.55, width: 0.9, height: 3.1), crossRed)
            fill(NSRect(x: m.x - 1.55, y: m.y - 0.45, width: 3.1, height: 0.9), crossRed)
        }
    }

    // MARK: The ambulance

    enum Face { case normal, happy, wide, dizzy, shut }

    static func drawTheAmbulance(_ e: E, t: Double) {
        let q = e.lane(at: t)
        let o = CGPoint(x: L.ambulanceX, y: L.wheelY(at: q))
        var face = Face.normal
        if t - e.crashedAt < 0.9 || e.phase == .over { face = .dizzy }
        else if t - e.pickedAt < 0.5 || t - e.deliveredAt < 0.9 { face = .happy }
        else if t - e.nearMissAt < 0.45 { face = .wide }
        else if (t + 0.6).truncatingRemainder(dividingBy: 3.4) < 0.12 { face = .shut }
        let lean = max(-0.14, min(0.14, e.laneVelocity(at: t) * 0.022))
        var bounce: CGFloat = 0
        if t - e.pickedAt < 0.3 { bounce = 1.6 * sin(.pi * CGFloat((t - e.pickedAt) / 0.3)) }
        if t - e.deliveredAt < 0.4 { bounce = max(bounce, 2.2 * sin(.pi * CGFloat((t - e.deliveredAt) / 0.4))) }
        var shake: CGFloat = 0
        if t - e.crashedAt < 0.35 { shake = 1.2 * CGFloat(sin((t - e.crashedAt) * 80)) * (1 - CGFloat((t - e.crashedAt) / 0.35)) }
        let blinking = e.phase == .playing && t < e.invulnerableUntil && Int((t - e.crashedAt) * 10) % 2 == 1
        // the lights flash red, blue, red, blue; after the last crash they go off
        let siren = e.phase == .over ? -2 : Int(t / 0.17) % 2
        drawAmbulance(at: CGPoint(x: o.x + shake, y: o.y), lean: lean, siren: siren, face: face, onBoard: e.onBoard,
                      wheel: CGFloat(E.distance(at: t)), bounce: bounce, alpha: blinking ? 0.35 : 1)
        if t - e.crashedAt < 1.2 { drawStars(around: CGPoint(x: o.x + 20, y: o.y - 12), t: t - e.crashedAt) }
    }

    /// The ambulance, side on, facing right. `siren`: 0 the red lamp lit, 1 the blue, -1 both (parked), -2 off.
    /// Local space: the rear bumper at x 0, the wheels on y 0, 26 pt long.
    static func drawAmbulance(at o: CGPoint, lean: CGFloat, siren: Int, face: Face, onBoard: Int, wheel turn: CGFloat,
                              bounce: CGFloat = 0, alpha: CGFloat = 1) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.translateBy(x: o.x, y: o.y - bounce)
        // the headlight's beam on the road ahead (under everything)
        let beam = NSBezierPath()
        beam.move(to: CGPoint(x: 25.6, y: -5.0)); beam.line(to: CGPoint(x: 58, y: -9)); beam.line(to: CGPoint(x: 58, y: 1.0)); beam.line(to: CGPoint(x: 25.6, y: -3.6)); beam.close()
        g.saveGState()
        beam.addClip()
        g.drawLinearGradient(beamGradient, start: CGPoint(x: 25.6, y: 0), end: CGPoint(x: 58, y: 0), options: [])
        g.restoreGState()
        oval(NSRect(x: 0.5, y: -0.9 + bounce, width: 25, height: 2.0), NSColor.black.withAlphaComponent(0.4))   // shadow
        g.translateBy(x: 13, y: -5); g.rotate(by: lean); g.translateBy(x: -13, y: 5)
        if alpha < 1 { g.setAlpha(alpha); g.beginTransparencyLayer(auxiliaryInfo: nil) }

        // the body: the box behind, the cab in front
        let body = NSBezierPath()
        body.move(to: CGPoint(x: 0, y: -1.8))
        body.line(to: CGPoint(x: 0, y: -9.6))
        body.curve(to: CGPoint(x: 1.2, y: -10.8), controlPoint1: CGPoint(x: 0, y: -10.4), controlPoint2: CGPoint(x: 0.4, y: -10.8))
        body.line(to: CGPoint(x: 15.6, y: -10.8))
        body.curve(to: CGPoint(x: 16.6, y: -9.8), controlPoint1: CGPoint(x: 16.2, y: -10.8), controlPoint2: CGPoint(x: 16.6, y: -10.4))
        body.line(to: CGPoint(x: 16.6, y: -8.7))
        body.line(to: CGPoint(x: 19.4, y: -8.7))
        body.curve(to: CGPoint(x: 24.2, y: -5.0), controlPoint1: CGPoint(x: 21.4, y: -8.7), controlPoint2: CGPoint(x: 23.2, y: -6.0))
        body.line(to: CGPoint(x: 25.6, y: -4.7))
        body.curve(to: CGPoint(x: 26.3, y: -2.6), controlPoint1: CGPoint(x: 26.2, y: -4.5), controlPoint2: CGPoint(x: 26.3, y: -3.6))
        body.line(to: CGPoint(x: 26.3, y: -1.8))
        body.close()
        g.saveGState()
        body.addClip()
        g.drawLinearGradient(bodyGradient, start: CGPoint(x: 0, y: -10.8), end: CGPoint(x: 0, y: -1.8), options: [])
        fill(NSRect(x: 0, y: -5.5, width: 27, height: 1.15), crossRed)                                     // the stripe
        fill(NSRect(x: 0, y: -2.6, width: 27, height: 0.8), rgb(0.70, 0.72, 0.80))                         // the skirt
        g.restoreGState()
        ink.withAlphaComponent(0.85).setStroke(); body.lineWidth = 0.55; body.stroke()
        // the red cross on the box
        fill(NSRect(x: 4.4, y: -9.9, width: 1.3, height: 3.9), crossRed)
        fill(NSRect(x: 3.1, y: -8.6, width: 3.9, height: 1.3), crossRed)
        // the side window, with whoever is on board
        round(NSRect(x: 9.0, y: -9.9, width: 6.2, height: 3.0), 0.6, rgb(0.24, 0.30, 0.48))
        for i in 0..<min(onBoard, 3) {
            let hx = 10.3 + CGFloat(i) * 1.95
            oval(NSRect(x: hx - 0.8, y: -8.9, width: 1.6, height: 1.7), skin[i % skin.count])
            fill(NSRect(x: hx - 0.8, y: -8.95, width: 1.6, height: 0.5), .white)
        }
        fill(NSRect(x: 16.5, y: -8.4, width: 0.35, height: 6.0), rgb(0.62, 0.64, 0.74))                   // the seam
        // the windscreen, with its big eye
        let screen = NSBezierPath()
        screen.move(to: CGPoint(x: 17.3, y: -8.1)); screen.line(to: CGPoint(x: 19.4, y: -8.1))
        screen.curve(to: CGPoint(x: 23.3, y: -5.2), controlPoint1: CGPoint(x: 21.0, y: -8.1), controlPoint2: CGPoint(x: 22.5, y: -6.4))
        screen.line(to: CGPoint(x: 17.3, y: -5.2)); screen.close()
        rgb(0.56, 0.82, 0.98).setFill(); screen.fill()
        drawEye(face, center: CGPoint(x: 19.5, y: -6.65))
        // cheek and smile
        oval(NSRect(x: 21.6, y: -4.6, width: 1.6, height: 0.9), rgb(1, 0.45, 0.6, 0.55))
        let mouth = NSBezierPath()
        if face == .dizzy || face == .wide {
            mouth.appendOval(in: NSRect(x: 24.2, y: -3.9, width: 1.1, height: 1.1))
            ink.setStroke(); mouth.lineWidth = 0.5; mouth.stroke()
        } else {
            mouth.move(to: CGPoint(x: 23.6, y: -3.8))
            mouth.curve(to: CGPoint(x: 25.6, y: -3.5), controlPoint1: CGPoint(x: 24.2, y: -2.8), controlPoint2: CGPoint(x: 25.2, y: -2.8))
            ink.setStroke(); mouth.lineWidth = 0.55; mouth.lineCapStyle = .round; mouth.stroke()
        }
        // lights, bumpers
        round(NSRect(x: 25.3, y: -5.6, width: 1.0, height: 1.0), 0.4, rgb(1, 0.95, 0.65))
        round(NSRect(x: -0.35, y: -7.0, width: 0.8, height: 1.4), 0.3, rgb(1, 0.22, 0.26))
        round(NSRect(x: 25.4, y: -2.9, width: 1.3, height: 1.2), 0.4, rgb(0.55, 0.56, 0.62))
        round(NSRect(x: -0.7, y: -2.9, width: 1.2, height: 1.2), 0.4, rgb(0.55, 0.56, 0.62))
        // the light bar
        fill(NSRect(x: 2.4, y: -11.4, width: 11.6, height: 0.7), rgb(0.35, 0.36, 0.42))
        let redOn = siren == 0 || siren == -1, blueOn = siren == 1 || siren == -1
        round(NSRect(x: 2.8, y: -12.6, width: 5.0, height: 1.4), 0.55, redOn ? rgb(1, 0.42, 0.45) : rgb(0.55, 0.12, 0.16))
        round(NSRect(x: 8.6, y: -12.6, width: 5.0, height: 1.4), 0.55, blueOn ? rgb(0.55, 0.78, 1) : rgb(0.12, 0.22, 0.50))
        if redOn { glow(redGlow, at: CGPoint(x: 5.3, y: -12.0), radius: siren == -1 ? 7 : 9) }
        if blueOn { glow(blueGlow, at: CGPoint(x: 11.1, y: -12.0), radius: siren == -1 ? 7 : 9) }
        // the wheels, turning
        for cx in [5.0, 20.8] as [CGFloat] {
            oval(NSRect(x: cx - 2.6, y: -4.3, width: 5.2, height: 5.2), rgb(0.10, 0.08, 0.13))               // the arch
            wheel(CGPoint(x: cx, y: -1.8), 2.05)
            let a = -turn / 2.05
            oval(NSRect(x: cx + 0.55 * cos(a) - 0.3, y: -1.8 + 0.55 * sin(a) - 0.3, width: 0.6, height: 0.6), rgb(0.25, 0.25, 0.3))
        }
        if alpha < 1 { g.endTransparencyLayer() }
        g.restoreGState()
    }

    /// The big eye in the windscreen: round, happy (^), wide (a near miss), dizzy (a spiral) or shut (a blink).
    static func drawEye(_ face: Face, center c: CGPoint) {
        switch face {
        case .normal, .wide:
            let w: CGFloat = face == .wide ? 3.4 : 3.0, h: CGFloat = face == .wide ? 3.0 : 2.6
            oval(NSRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h), .white)
            let p: CGFloat = face == .wide ? 1.1 : 1.5
            oval(NSRect(x: c.x + 0.45 - p / 2, y: c.y - p / 2 + 0.1, width: p, height: p * 1.1), ink)
            oval(NSRect(x: c.x + 0.55, y: c.y - 0.55, width: 0.5, height: 0.5), .white)
        case .happy:
            let arc = NSBezierPath()
            arc.move(to: CGPoint(x: c.x - 1.3, y: c.y + 0.6))
            arc.curve(to: CGPoint(x: c.x + 1.3, y: c.y + 0.6), controlPoint1: CGPoint(x: c.x - 0.8, y: c.y - 1.2), controlPoint2: CGPoint(x: c.x + 0.8, y: c.y - 1.2))
            arc.lineWidth = 0.75; arc.lineCapStyle = .round
            ink.setStroke(); arc.stroke()
        case .shut:
            line(CGPoint(x: c.x - 1.3, y: c.y + 0.2), CGPoint(x: c.x + 1.3, y: c.y + 0.2), ink, 0.7)
        case .dizzy:
            oval(NSRect(x: c.x - 1.5, y: c.y - 1.3, width: 3.0, height: 2.6), .white)
            let sp = NSBezierPath()
            for i in 0...14 {
                let a = CGFloat(i) * 0.75, r = 0.12 + CGFloat(i) * 0.075
                let p = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
                if i == 0 { sp.move(to: p) } else { sp.line(to: p) }
            }
            sp.lineWidth = 0.4; ink.setStroke(); sp.stroke()
        }
    }

    /// Dizzy stars circling over it after a crash.
    static func drawStars(around c: CGPoint, t: Double) {
        let fade = 1 - max(0, CGFloat((t - 0.8) / 0.4))
        for i in 0..<3 {
            let a = t * 7 + Double(i) * 2.09
            let p = CGPoint(x: c.x + CGFloat(cos(a)) * 7, y: c.y + CGFloat(sin(a)) * 2.2)
            gold.withAlphaComponent(fade).setFill()
            sparkle(p, size: 1.9).fill()
        }
    }

    /// A four-pointed twinkle.
    static func sparkle(_ c: CGPoint, size r: CGFloat) -> NSBezierPath {
        let p = NSBezierPath(), w = r * 0.24
        p.move(to: NSPoint(x: c.x, y: c.y - r))
        p.curve(to: NSPoint(x: c.x + r, y: c.y), controlPoint1: NSPoint(x: c.x + w, y: c.y - w), controlPoint2: NSPoint(x: c.x + w, y: c.y - w))
        p.curve(to: NSPoint(x: c.x, y: c.y + r), controlPoint1: NSPoint(x: c.x + w, y: c.y + w), controlPoint2: NSPoint(x: c.x + w, y: c.y + w))
        p.curve(to: NSPoint(x: c.x - r, y: c.y), controlPoint1: NSPoint(x: c.x - w, y: c.y + w), controlPoint2: NSPoint(x: c.x - w, y: c.y + w))
        p.curve(to: NSPoint(x: c.x, y: c.y - r), controlPoint1: NSPoint(x: c.x - w, y: c.y - w), controlPoint2: NSPoint(x: c.x - w, y: c.y - w))
        p.close()
        return p
    }

    // MARK: Words

    @discardableResult
    static func text(_ s: String, font: NSFont, color: NSColor, x: CGFloat, midY: CGFloat, align: CGFloat = 0) -> CGSize {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let size = (s as NSString).size(withAttributes: attrs)
        (s as NSString).draw(at: NSPoint(x: x - size.width * align, y: midY - size.height / 2), withAttributes: attrs)
        return size
    }

    /// Text with a dark edge, so it reads over the street.
    @discardableResult
    static func outlined(_ s: String, font: NSFont, color: NSColor, edge: NSColor, x: CGFloat, midY: CGFloat, align: CGFloat = 0) -> CGSize {
        let size = (s as NSString).size(withAttributes: [.font: font])
        let o = NSPoint(x: x - size.width * align, y: midY - size.height / 2)
        (s as NSString).draw(at: o, withAttributes: [.font: font, .foregroundColor: NSColor.clear, .strokeColor: edge, .strokeWidth: 22])
        (s as NSString).draw(at: o, withAttributes: [.font: font, .foregroundColor: color])
        return size
    }

    /// A little speech bubble that pops in and fades.
    static func bubble(_ s: String, at p: CGPoint, age: Double, life: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let k = 0.6 + 0.4 * backOut(CGFloat(age / 0.18))
        let fade = 1 - smooth((age - (life - 0.3)) / 0.3)
        let size = (s as NSString).size(withAttributes: [.font: bubbleFont])
        g.saveGState()
        g.setAlpha(fade)
        g.translateBy(x: p.x, y: p.y); g.scaleBy(x: k, y: k)
        let r = NSRect(x: -size.width / 2 - 2, y: -size.height / 2 - 0.4, width: size.width + 4, height: size.height + 0.8)
        let tail = NSBezierPath()
        tail.move(to: CGPoint(x: -2.5, y: r.maxY - 0.3)); tail.line(to: CGPoint(x: -4.0, y: r.maxY + 2.0)); tail.line(to: CGPoint(x: 0.0, y: r.maxY - 0.3)); tail.close()
        NSColor.white.setFill(); tail.fill()
        round(r, r.height / 2, .white)
        text(s, font: bubbleFont, color: ink, x: 0, midY: 0, align: 0.5)
        g.restoreGState()
    }

    static func drawPopup(_ p: E.Popup, t: Double, confetti withConfetti: Bool = true) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let a = t - p.at
        guard a >= 0, a < 1.3 else { return }
        let rise = 1 - pow(1 - min(CGFloat(a / 1.0), 1), 2)
        let x = L.ambulanceX + L.ambulanceLength + 4
        let y0 = L.wheelY(at: p.lane) - 5.5
        let fade = 1 - smooth((a - 0.8) / 0.4)
        let k = 0.5 + 0.5 * backOut(CGFloat(a / 0.18))
        let s: String, color: NSColor
        switch p.kind {
        case .yalla: s = "Yalla!"; color = gold
        case .pickup(let n): s = "+\(n)"; color = .white
        case .delivery(_, let n): s = "Aywa! +\(n)"; color = gold
        case .crash: s = "Yiii!"; color = rgb(1, 0.55, 0.62)
        }
        g.saveGState()
        // a crash's cry sits further ahead, clear of a +50 that may still be rising
        g.translateBy(x: x + (p.kind == .crash ? 34 : 0), y: y0 - 3 * rise); g.scaleBy(x: k, y: k)
        outlined(s, font: popFont, color: color.withAlphaComponent(fade), edge: ink.withAlphaComponent(0.9 * fade), x: 0, midY: 0, align: 0)
        g.restoreGState()
        if withConfetti, case .delivery = p.kind, a < 1.9 { MascotArt.drawConfetti(confetti(from: CGPoint(x: x - 12, y: y0 + 2), age: a, seed: Int(p.at * 1000))) }
    }

    // MARK: Lives, the load and the score

    static func drawHUD(_ e: E, width W: CGFloat, t: Double) {
        for i in 0..<E.startLives {
            drawHeart(CGPoint(x: 35 + CGFloat(i) * 9.5, y: 5.4), full: i < e.lives, lostAge: t - e.heartLostAt[i])
        }
        let beat = e.bestBefore > 0 && e.score > e.bestBefore
        let digits = score(e.score)
        let sw = outlined(digits, font: scoreFont, color: beat ? gold : .white, edge: ink, x: W - 6, midY: 5.6, align: 1).width
        // who is on board: three seats
        for i in 0..<E.capacity {
            let c = CGPoint(x: W - 6 - sw - 8 - CGFloat(E.capacity - 1 - i) * 7.5, y: 5.6)
            if i < e.onBoard {
                oval(NSRect(x: c.x - 2.7, y: c.y - 2.7, width: 5.4, height: 5.4), .white)
                fill(NSRect(x: c.x - 0.45, y: c.y - 1.8, width: 0.9, height: 3.6), crossRed)
                fill(NSRect(x: c.x - 1.8, y: c.y - 0.45, width: 3.6, height: 0.9), crossRed)
            } else {
                let ring = NSBezierPath(ovalIn: NSRect(x: c.x - 2.3, y: c.y - 2.3, width: 4.6, height: 4.6))
                NSColor.white.withAlphaComponent(0.35).setStroke(); ring.lineWidth = 0.7; ring.stroke()
            }
        }
    }

    static func drawHeart(_ c: CGPoint, full: Bool, lostAge: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let s: CGFloat = 8
        if !full && lostAge >= 0 && lostAge < 0.6 {
            let a = CGFloat(lostAge / 0.6)
            let k = 1 + 0.45 * sin(.pi * min(a * 2, 1))
            g.saveGState()
            g.translateBy(x: c.x, y: c.y); g.scaleBy(x: k, y: k)
            g.setAlpha(1 - smooth((lostAge - 0.3) / 0.3))
            let h = MascotArt.heartPath(center: .zero, size: s)
            (a < 0.25 ? NSColor.white : heartRed).setFill(); h.fill()
            g.restoreGState()
        }
        let h = MascotArt.heartPath(center: c, size: s)
        if full {
            ink.withAlphaComponent(0.8).setStroke(); h.lineWidth = 1.2; h.stroke()
            heartRed.setFill(); h.fill()
            oval(NSRect(x: c.x - 2.9, y: c.y - 2.2, width: 1.7, height: 1.0), NSColor.white.withAlphaComponent(0.55))
        } else if lostAge >= 0.3 || lostAge < 0 {
            NSColor.white.withAlphaComponent(0.3).setStroke(); h.lineWidth = 0.8; h.stroke()
        }
    }

    // MARK: Title and game over

    /// The game-over screen moves this long after the last crash (the world coasts to a stop, the card pops in, NEW BEST
    /// twinkles, the hint to play again pulses twice and ends lit), then holds still: the view stops its clock there.
    static let overSettles = E.restartDelay + 4.0
    /// How long one of MascotArt's sparkle bursts lasts (its spots' 0.7 s and their stagger).
    static let sparkleLife = 0.82

    static func drawTitle(_ e: E, width W: CGFloat) {
        // the ambulance waits in the lower lane, lights on; a patient waves from the far pavement
        drawAmbulance(at: CGPoint(x: L.ambulanceX, y: L.wheelY[1]), lean: 0, siren: -1, face: .happy, onBoard: 0, wheel: 0)
        let title = "🚑 Ambulance Dash — tap to switch lanes"
        let x0 = L.ambulanceX + L.ambulanceLength + 14
        var font = titleFont
        let room = W - x0 - (e.best > 0 ? 70 : 12)
        while font.pointSize > 9.5, (title as NSString).size(withAttributes: [.font: font]).width > room - 30 {
            font = NSFont(descriptor: font.fontDescriptor, size: font.pointSize - 0.5) ?? font
        }
        let tw = (title as NSString).size(withAttributes: [.font: font]).width
        let pill = NSRect(x: x0 - 6, y: 15.6, width: tw + 12, height: 13)
        round(pill, 6.5, rgb(0.05, 0.02, 0.10, 0.72))
        text(title, font: font, color: .white, x: x0, midY: pill.midY)
        let px = x0 + tw + 30
        if px + 10 < W - (e.best > 0 ? 76 : 8) {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.cgContext.translateBy(x: px, y: L.kerb - 0.7)
            drawPatient(variant: 0, wave: 0.8, marker: true, t: 0, seed: 4)
            NSGraphicsContext.restoreGraphicsState()
        }
        if e.best > 0 {
            let lw = ("BEST" as NSString).size(withAttributes: [.font: bestLabelFont]).width
            let dw = (score(e.best) as NSString).size(withAttributes: [.font: scoreFont]).width
            let r = NSRect(x: W - 6 - (lw + dw + 14), y: 15.6, width: lw + dw + 14, height: 13)
            round(r, 6.5, rgb(0.05, 0.02, 0.10, 0.72))
            text("BEST", font: bestLabelFont, color: NSColor.white.withAlphaComponent(0.6), x: r.minX + 5, midY: r.midY + 0.3)
            text(score(e.best), font: scoreFont, color: gold, x: r.maxX - 5, midY: r.midY, align: 1)
        }
    }

    static func drawOver(_ e: E, width W: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let a = e.now - e.overAt
        drawRoad(e, t: e.displayTime)
        drawHUD(e, width: W, t: e.displayTime)
        let k = backOut(CGFloat((a - 0.35) / 0.3))
        guard k > 0.01 else { return }
        let fresh = e.newBest
        let headline = fresh ? "NEW BEST!" : "Game over"
        let line2 = fresh ? score(e.score) : "Score \(score(e.score))  ·  Best \(score(e.best))"
        let line3 = e.saved == 0 ? "\(e.pickedUp) picked up" : "\(e.saved) patient\(e.saved == 1 ? "" : "s") saved"
        let hw = (headline as NSString).size(withAttributes: [.font: bigFont]).width
        let w2 = (line2 as NSString).size(withAttributes: [.font: bigFont]).width
        let w3 = (line3 as NSString).size(withAttributes: [.font: smallFont]).width
        let left = L.ambulanceX + L.ambulanceLength + 10
        let room = W - left - 100
        let showStats = hw + 12 + w2 + 14 + w3 <= room
        let used = showStats ? hw + 12 + w2 + 14 + w3 : hw + 12 + w2
        g.saveGState()
        g.setAlpha(min(1, k))
        let pill = NSRect(x: left - 6, y: 14.6, width: used + 12, height: 14)
        round(pill, 7, rgb(0.05, 0.02, 0.10, 0.8))
        var x = left
        text(headline, font: bigFont, color: fresh ? gold : NSColor.white.withAlphaComponent(0.92), x: x, midY: pill.midY)
        if fresh {
            for (i, sx) in [x - 2, x + hw * 0.55, x + hw + 2].enumerated() {
                let age = CGFloat((a + Double(i) * 0.3).truncatingRemainder(dividingBy: 0.9))
                // the twinkles stop with the screen: none starts that would still be going when it settles
                guard a - Double(age) + sparkleLife <= overSettles else { continue }
                MascotArt.drawSparkles(age: age, feet: CGPoint(x: sx, y: 27), scale: 0.55)
            }
        }
        x += hw + 12
        text(line2, font: bigFont, color: .white, x: x, midY: pill.midY)
        x += w2 + 14
        if showStats { text(line3, font: smallFont, color: NSColor.white.withAlphaComponent(0.7), x: x, midY: pill.midY + 0.5) }
        g.restoreGState()
        if fresh { MascotArt.drawConfetti(confetti(from: CGPoint(x: left + hw / 2, y: 14), age: a, seed: e.score)) }
        if e.canRestart {
            // it pulses twice (bright, dim, bright: 2 s each), then stays lit and the screen holds still
            let blink = a < overSettles ? 0.55 + 0.45 * CGFloat(cos((a - E.restartDelay) * .pi)) : 1
            let r = NSRect(x: W - 92, y: 15.4, width: 86, height: 13)
            round(r, 6.5, rgb(0.05, 0.02, 0.10, 0.8))
            text("tap to play again", font: smallFont, color: NSColor.white.withAlphaComponent(blink), x: r.midX, midY: r.midY, align: 0.5)
        }
    }

    /// Confetti thrown from `p`, `age` seconds ago: worked out from the start each time (no state).
    static func confetti(from p: CGPoint, age: Double, seed: Int) -> [ConfettiPiece] {
        guard age >= 0, age < 1.9 else { return [] }
        var s = UInt64(truncatingIfNeeded: seed &* 2654435761 &+ 977)
        func rand() -> CGFloat { s = s &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(Double(s >> 11) / Double(1 << 53)) }
        let a = CGFloat(age)
        return MascotArt.burst(at: p, rand: rand).compactMap { q in
            var q = q
            q.x += q.vx * a
            q.y += q.vy * a + 35 * a * a
            q.rot += q.vrot * a
            q.age = a
            return q.y > 44 ? nil : q
        }
    }
}

// MARK: - The view on the bar

/// Ambulance Dash, the whole view: a back button at the left end (the first 28 pt; a tap there calls onExit at any
/// time) and the game in the rest. Lay it out at any width from 572 to 1000 pt, 30 pt tall. It takes its own taps.
///
/// The app makes it with `AmbulanceView()` and nothing else: that is the convenience init below, which goes through
/// init(frame:), where ALL the setup is (v1.38's Heartbeat was built through an init that skipped its setup and took
/// no taps). Costs nothing unless a game is moving: 60 fps while one is played and while the game-over screen moves
/// (the coast, the card, the hint's two pulses: `AmbulanceArt.overSettles`), then nothing once it holds still, nothing
/// on the title screen, nothing at all while `paused`.
final class AmbulanceView: NSButton {

    static let bestKey = "game.ambulance.best"
    /// What the full bar gave the disco on her Mac (1004 pt less a margin). Anything from 572 works.
    static let preferredWidth: CGFloat = 988
    static let minimumWidth: CGFloat = 572
    static let fps: Double = 60

    let engine: AmbulanceEngine

    /// Where the best score is kept (the preview swaps in a store of its own).
    var defaults: UserDefaults = .standard {
        didSet { engine.loadBest(defaults.integer(forKey: Self.bestKey)) }
    }
    /// The back button was tapped.
    var onExit: (() -> Void)?
    /// Every tap, wherever it landed (the app's idle clock).
    var onTouch: (() -> Void)?
    /// A haptic for the trackpad: true = firm (a crash), false = light (a pickup, a delivery).
    var onHaptic: ((Bool) -> Void)?
    /// Where notable moments are written (a game's start, its end and score). Tests replace it.
    var log: (String) -> Void = { Log.write($0) }
    /// The clock (the preview drives it and calls tick() itself).
    var now: () -> CFTimeInterval = { CACurrentMediaTime() }

    /// True whenever the view is not on screen: no timers at all. Pausing abandons a game in progress (a best score
    /// she earned is kept); it comes back on the title screen.
    var paused = true {
        didSet {
            guard paused != oldValue else { return }
            if paused {
                if engine.phase == .playing {
                    log("ambulance: left mid-game at \(Int(engine.gameTime)) s, score \(engine.score)")
                }
                engine.abandon()
            } else {
                engine.advance(to: now())
            }
            updateTimer()
            needsDisplay = true
        }
    }

    /// The running clock's period (nil: no timer). For the preview.
    var frameInterval: TimeInterval? { timer?.timeInterval }
    /// Frames drawn since the view was made (counted at the top of draw): on the real bar, the proof it is on screen.
    private(set) var framesDrawn = 0

    private var timer: Timer?

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: AmbulanceLayout.height) }

    override init(frame frameRect: NSRect) {
        engine = AmbulanceEngine(width: frameRect.width, best: UserDefaults.standard.integer(forKey: AmbulanceView.bestKey))
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
        engine.onBest = { [weak self] best in
            guard let self else { return }
            self.defaults.set(best, forKey: AmbulanceView.bestKey)
        }
        engine.onEvent = { [weak self] in self?.heard($0) }
    }

    required init?(coder: NSCoder) { fatalError("AmbulanceView is made in code") }

    /// What the app calls: `AmbulanceView()`.
    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: AmbulanceView.preferredWidth, height: AmbulanceLayout.height))
    }

    deinit { timer?.invalidate() }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if newSize.width > 100 { engine.width = newSize.width }
    }

    // MARK: Taps (they arrive on RELEASE, with the position in the current event)

    @objc private func tapped() {
        handleTap(at: Self.x(of: NSApp.currentEvent, in: self))
    }

    /// One tap at `x` along the bar (nil: the bar did not say where). The first 28 pt are the ‹; anywhere else starts a
    /// game, swerves, or plays again. The preview calls this directly.
    func handleTap(at x: CGFloat?) {
        onTouch?()
        if let x, AmbulanceLayout.isBack(x) {
            if engine.phase == .playing { log("ambulance: back mid-game at \(Int(engine.gameTime)) s, score \(engine.score)") }
            onExit?()
            return
        }
        guard !paused else { return }
        engine.tap(at: now())
        updateTimer()
        needsDisplay = true
    }

    private static func x(of event: NSEvent?, in view: NSView) -> CGFloat? {
        guard let e = event else { return nil }
        switch e.type {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged:
            guard e.window != nil, e.window === view.window else { return nil }
            return view.convert(e.locationInWindow, from: nil).x
        case .directTouch:
            return e.allTouches().first.map { $0.location(in: view).x }
        default:
            return nil
        }
    }

    // MARK: What happened

    private func heard(_ ev: AmbulanceEngine.Event) {
        switch ev {
        case .started:
            log("ambulance: start at \(Int(bounds.width)) pt (best \(engine.best))")
        case .pickup, .delivered:
            onHaptic?(false)
        case .crash:
            onHaptic?(true)
        case .gameOver(let score, let fresh):
            log("ambulance: game over at \(Int(engine.gameTime)) s, score \(score), \(engine.pickedUp) picked up, \(engine.saved) saved"
                + (fresh ? ", NEW BEST" : " (best \(engine.best))"))
        case .nearMiss:
            break
        }
    }

    // MARK: Clock

    /// 60 fps while a game is moving and while the game-over screen moves (the last crash coasting to a stop, the card
    /// popping in, the hint to play again pulsing); nothing once that screen holds still, nothing on the title screen,
    /// nothing at all while paused. Every frame is drawn from the clock (positions from elapsed time), so the rate
    /// only makes it smoother, never faster.
    private var wantedInterval: TimeInterval? {
        guard !paused else { return nil }
        switch engine.phase {
        case .title: return nil
        case .playing: return 1 / Self.fps
        case .over: return engine.now - engine.overAt < AmbulanceArt.overSettles ? 1 / Self.fps : nil
        }
    }

    private func updateTimer() {
        let want = wantedInterval
        if let t = timer, let w = want, abs(t.timeInterval - w) < 1e-9 { return }
        timer?.invalidate(); timer = nil
        guard let w = want else { return }
        // .common modes: a default-mode timer stops while a touch is being tracked
        let t = Timer(timeInterval: w, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// One frame: the game catches up with the clock and is redrawn. (The preview calls this on its own clock.)
    func tick() {
        guard !paused else { updateTimer(); return }
        engine.advance(to: now())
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
        // the window's pixels per point, so the pictures drawn once are never coarser than the screen (and never under 2x)
        AmbulanceArt.draw(engine, in: bounds, backing: window?.backingScaleFactor)
    }
}

extension AmbulanceView: BarGame {}
