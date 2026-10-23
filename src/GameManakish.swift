import Cocoa

// ===========================================================================
// MANAKISH BAKERY: a Lebanese furn along the WHOLE Touch Bar, played by DRAGGING (the bar's touches, the way the
// brightness and volume sliders work), with taps as the fallback.
//
// Left to right: the ‹, the order board on the wall over four clay bowls (za'atar, akkawi cheese, lahm bi ajeen,
// kishk), the dough box, the marble slab, the domed oven with its fire, the pass with brown paper, and the street
// where the customers queue (a Beirut morning: balconies, wires, a street cat).
//
//   1. a dough ball rolls onto the slab: DRAG back and forth across it to stretch it flat (a tap stretches a bit)
//   2. DRAG a bowl over it: the topping spreads where the finger goes (cover it well, not too much: a heap is no good);
//      half-half (nos w nos) is za'atar on one half and cheese on the other
//   3. DRAG the flat manousheh to the right: it rides the peel into the oven (three slots on her bar)
//   4. it bakes: raw -> golden (a sparkle and a light haptic: perfect) -> toasty (smoke) -> burnt
//   5. DRAG it out at the right moment, and on to the customer (or leave it on the pass and slide it over later)
// Orders stack up on the board (the oldest first) and the furn gets busier and the oven hotter; each manousheh earns
// up to three stars (served golden, baked perfectly, well topped). Three mistakes end the day: a burnt one, or a
// customer who waited too long and walked out. The best day (stars) is kept.
//
//   ManakishLayout   where everything is, from the width (572 ... 1000 pt), top-down
//   ManakishEngine   pure rules: time in (advance(to:)), touches in (begin/move/end, by key), taps in (tap(at:)), an
//                    injectable random source. Every timed thing (an order coming, a customer's patience, a manousheh
//                    reaching golden or burning) is worked out in closed form and handled in time order, so a game does
//                    not depend on the frame rate.
//   ManakishInput    pairs the bar's two reports of a touch (its touches, and the button's release action) so each
//                    finger acts exactly once, whichever arrives, in whatever order (the Piano's pattern, plus drags)
//   ManakishArt      pure drawing (the furn and the street are a picture drawn once at >= 2 px per pt)
//   ManakishView     the NSButton: touches and taps in, the 60 fps clock only while a day is on, haptics, the log
//
// Everything is drawn TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

// MARK: - Where everything is

struct ManakishLayout {

    static let height: CGFloat = 30
    static let backWidth: CGFloat = 28
    /// The wall ends and the counter top begins here; the counter top's front edge; the counter front below it.
    static let wallBottom: CGFloat = 15.6
    static let counterFront: CGFloat = 26.2
    /// The centre line of a manousheh lying on the counter (and on the oven's floor).
    static let pieY: CGFloat = 20.9
    /// Where the customers' feet are, out on the pavement.
    static let floorY: CGFloat = 29.4
    /// The topping is tracked in this many strips across a manousheh.
    static let bins = 12

    let width: CGFloat
    /// A flat manousheh's width, and its height on the counter (seen at an angle).
    let pieD: CGFloat
    let pieH: CGFloat
    /// The four bowls (centres) and the room each has.
    let bowlW: CGFloat
    let bowlX: [CGFloat]
    /// The dough box, the marble slab.
    let tray: NSRect
    let station: NSRect
    /// The oven's whole front, its mouth, the centres of the places inside.
    let oven: NSRect
    let mouth: NSRect
    let slots: [CGFloat]
    /// The pass (where a baked one can wait) and its places.
    let pass: NSRect
    let passSlots: [CGFloat]
    /// The street: where the customers queue (the front of the queue first, nearest the pass).
    let street: NSRect
    let queue: [CGFloat]
    /// The order board on the wall, and how many tickets it holds.
    let board: NSRect
    let tickets: Int
    /// The plaque with the stars and the three mistakes, on the wall over the slab.
    let hud: NSRect
    /// The shelf over the pass (the mug lives there).
    let shelf: NSRect
    /// The street cat's spot, by the pass.
    let catX: CGFloat

    var stationX: CGFloat { station.midX }
    /// At most this many customers wait at once (a ticket each, a place in the queue each).
    var capacity: Int { min(tickets, queue.count) }

    private static func half(_ v: CGFloat) -> CGFloat { (v * 2).rounded() / 2 }

    init(width w: CGFloat) {
        width = w
        let f = min(max((w - 572) / (988 - 572), 0), 1)
        pieD = Self.half(42 + 14 * f)
        pieH = Self.half(pieD * 0.155 + 1.3)
        let bw = Self.half(23 + 3 * f)
        bowlW = bw
        let x0: CGFloat = 31
        bowlX = (0..<4).map { x0 + bw / 2 + CGFloat($0) * (bw + 2) }
        let bowlsEnd = x0 + 4 * bw + 6
        tray = NSRect(x: bowlsEnd + 3, y: 16.5, width: Self.half(32 + 12 * f), height: 9)
        station = NSRect(x: tray.maxX + 3, y: 16.2, width: pieD + 22, height: 9.6)
        let n = w >= 760 ? 3 : 2
        let slotW = pieD + 6
        let mouthW = CGFloat(n) * slotW + 6
        oven = NSRect(x: station.maxX + 3, y: 0, width: mouthW + 20, height: 30)
        let m = NSRect(x: oven.minX + 10, y: 4.5, width: mouthW, height: Self.counterFront - 4.5)
        mouth = m
        slots = (0..<n).map { m.minX + 3 + slotW * (CGFloat($0) + 0.5) }
        let pn = w >= 760 ? 3 : 2
        let passW = pieD + 4
        let ps = NSRect(x: oven.maxX + 2, y: 16.4, width: CGFloat(pn) * passW + 8, height: 9.4)
        pass = ps
        passSlots = (0..<pn).map { ps.minX + 4 + passW * (CGFloat($0) + 0.5) }
        street = NSRect(x: pass.maxX, y: 0, width: max(0, w - pass.maxX), height: 30)
        let spacing = Self.half(30 + 5 * f)
        var q: [CGFloat] = []
        var qx = street.minX + 22
        while qx + 9 <= w - 3 && q.count < 6 { q.append(qx); qx += spacing }
        queue = q
        board = NSRect(x: 30.5, y: 1.2, width: tray.maxX - 30.5, height: 13.4)
        tickets = max(2, min(6, Int((board.width - 4) / 29)))
        hud = NSRect(x: station.minX + 1, y: 1.6, width: station.width - 2, height: 12.2)
        shelf = NSRect(x: pass.minX + 2, y: 1, width: pass.width - 4, height: 13.6)
        catX = street.minX + 8
    }

    enum Zone: Equatable { case back, bowl(Int), tray, station, oven(Int), pass(Int), street }

    /// What a touch that lands at x is for. The gaps between things go to the nearer one.
    func zone(at x: CGFloat) -> Zone {
        if x < Self.backWidth { return .back }
        let bowlsEnd = bowlX[3] + bowlW / 2
        if x < (bowlsEnd + tray.minX) / 2 {
            let i = Int(((x - (bowlX[0] - bowlW / 2)) / (bowlW + 2)).rounded(.down))
            return .bowl(min(max(i, 0), 3))
        }
        if x < (tray.maxX + station.minX) / 2 { return .tray }
        if x < (station.maxX + mouth.minX) / 2 { return .station }
        if x < (mouth.maxX + pass.minX + 4) / 2 { return .oven(nearest(slots, x)) }
        if x < pass.maxX { return .pass(nearest(passSlots, x)) }
        return .street
    }

    func nearest(_ xs: [CGFloat], _ x: CGFloat) -> Int {
        xs.indices.min { abs(xs[$0] - x) < abs(xs[$1] - x) } ?? 0
    }
}

// MARK: - The rules

final class ManakishEngine {

    typealias L = ManakishLayout

    enum Phase { case title, playing, over }

    /// The four bowls.
    enum Topping: Int, CaseIterable { case zaatar, jebneh, lahm, kishk }

    /// What the customers ask for.
    enum Order: Int, CaseIterable {
        case zaatar, jebneh, nosNos, lahm, kishk
        var toppings: [Topping] {
            switch self {
            case .zaatar: return [.zaatar]
            case .jebneh: return [.jebneh]
            case .nosNos: return [.zaatar, .jebneh]
            case .lahm:   return [.lahm]
            case .kishk:  return [.kishk]
            }
        }
    }

    /// What a manousheh turned out to be, from what is on it.
    enum Kind: Equatable { case plain, order(Order), mixed }

    enum Stage: Equatable { case raw, golden, perfect, toasty, burnt }

    enum Place: Equatable {
        case rolling                 // coming down the counter from the dough box
        case station
        case held(Int)               // on the peel, under a finger (the touch's key)
        case oven(Int)
        case burning(Int)            // burnt, still in its place for a moment
        case pass(Int)
        case served(Int)             // carried away by that customer
        case gone
    }

    /// A slide from `fromX` to wherever the manousheh's place is.
    struct Slide: Equatable { let fromX: CGFloat; let t0: Double; let dur: Double }

    struct Pie: Equatable {
        let id: Int
        /// 0 a ball ... 1 flat.
        var stretch = 0.0
        /// How much of each topping (by Topping.rawValue), strip by strip across it.
        var cover = [[Double]](repeating: [Double](repeating: 0, count: L.bins), count: Topping.allCases.count)
        /// How baked it is as of `heatFrom` (0 raw ... 1 burnt). In the oven it goes on from there with the heat.
        var bakeBase = 0.0
        var heatFrom = 0.0
        var place: Place
        var placedAt: Double
        var slide: Slide?
        /// While held: where it is (its centre), and where it was picked up from.
        var heldX: CGFloat = 0
        var origin: Place = .station
        /// In the oven: when it turns golden, perfect, toasty, and burnt (game clock).
        var goldenAt = Double.infinity
        var perfectAt = Double.infinity
        var perfectEndsAt = Double.infinity
        var toastyAt = Double.infinity
        var burnAt = Double.infinity
        var perfectTold = false
        /// On the pass since; when the cat may come for it.
        var passSince = 0.0
        var catAt = Double.infinity
        /// The last time a finger worked it (the dough wobbles).
        var workedAt = -100.0
        /// How many times the topping has changed, and whether it has been said that it carries one.
        var coverVersion = 0
        var toppedTold = false
    }

    enum Mood: Equatable { case waiting, leaving(happy: Bool) }

    struct Customer: Equatable {
        let id: Int
        /// Which person (ManakishArt draws eight).
        let look: Int
        let order: Order
        let arrived: Double
        /// Patience, all of it (the ticket's bar), and when it runs out.
        let patience: Double
        let leavesAt: Double
        var mood = Mood.waiting
        var leftAt = Double.infinity
        var stars = 0
        /// Walking: from `fromX` to `toX`, starting at `walkAt`.
        var fromX: CGFloat
        var toX: CGFloat
        var walkAt: Double
        var speed: CGFloat
        /// The ticket's place on the board: from `ticketFrom` to `ticketTo` (in ticket places), starting then.
        var ticketFrom: CGFloat
        var ticketTo: CGFloat
        var ticketAt: Double
        /// A word from them ("Ni2a!", "La2!") and when.
        var saidAt = -100.0
        var said = Popup.Kind.none
    }

    struct Popup: Equatable {
        enum Kind: Equatable { case none, yalla, stars(Int), raw, notMine, burnt, walkedOut, miaw, ovenFull, stretchFirst }
        let kind: Kind
        let at: Double
        let x: CGFloat
    }

    enum Event: Equatable {
        case started
        case stretched
        case topped
        case intoOven(slot: Int)
        case perfect(slot: Int)
        case outOfOven(Stage)
        case served(stars: Int)
        case refused
        case burnt(mistakes: Int)
        case walkedOut(mistakes: Int)
        case catTookOne
        case gameOver(score: Int, newBest: Bool)
        case exitRequested
        case resumed
    }

    /// What a touch is doing, decided where it landed.
    enum Grab: Equatable { case ignore, back, start, carryOn, stretch(Int), bowl(Topping), pie(Int), street }

    struct Hold: Equatable {
        var grab: Grab
        let startX: CGFloat
        var lastX: CGFloat
        let startT: Double
        var lastT: Double
        var travel: CGFloat = 0
        /// A held manousheh: the finger's distance from its centre.
        var offset: CGFloat = 0
        /// A bowl's sprinkling: when it last laid some topping on the dough (the drawing shows it pouring).
        var sprinkledAt = -100.0
    }

    // MARK: Tuning (tools/preview/game_manakish.swift plays it to check these)

    static let mistakesAllowed = 3
    /// Reaching full speed takes this long: orders come faster, patience is shorter, the oven hotter.
    static let rampTime = 150.0
    /// Between orders: 11 s at first, 4.8 s at full speed (each one +-20%).
    static func interval(at gt: Double) -> Double { 11 - 6.2 * difficulty(at: gt) }
    /// How long a customer waits: 60 s at first, 30 s at full speed (from the moment they reach the queue).
    static func patience(at gt: Double) -> Double { 60 - 30 * difficulty(at: gt) }
    /// A manousheh burns after this long in the oven: 12.5 s at first, 7 s at full speed.
    static let burnStart = 12.5
    static let burnEnd = 7.0
    static func burnTime(at gt: Double) -> Double { burnStart - (burnStart - burnEnd) * difficulty(at: gt) }
    static func difficulty(at gt: Double) -> Double { min(1, max(0, gt) / rampTime) }

    /// The bake (0 ... 1) where it turns golden, the perfect window, toasty (smoke: hurry), burnt.
    static let goldenFrom = 0.42
    static let perfectFrom = 0.52
    static let perfectTo = 0.70
    static let toastyFrom = 0.80

    /// Stretching: this much finger travel across the dough (in widths of a flat one) makes it flat; a tap does a third.
    static let stretchTravel = 2.4
    static let stretchTap = 0.34
    /// A tap on a bowl sprinkles the middle +-30% of the dough once.
    static let tapSpread = 0.3
    /// The topping: one pass of the bowl over a strip lays this much there (half of a good covering), spread over
    /// +-1.25 strips around the finger, plus a little for every second the bowl hovers in place.
    static let dose = 0.5
    static let spread = 1.25
    static let dwell = 0.9
    /// A strip is well covered in this range; above it, it is a heap.
    static let goodFrom = 0.8
    static let goodTo = 2.3
    /// A topping counts as being on it at all from this much (a fifth of a good covering), and another topping in a
    /// strip spoils it from this much.
    static let presentFrom = 0.2 * Double(L.bins) * 1.0
    static let mixLimit = 0.7
    /// The topping star: this many strips of 12 well covered, at most this many heaped.
    static let starStrips = 10
    static let starHeaps = 1
    /// A touch that moves less than this and lifts within this long is a tap.
    static let tapTravel: CGFloat = 6
    static let tapTime = 0.7
    /// A burnt one stays in the oven this long, smoking, before it is thrown out.
    static let burntLinger = 1.3
    /// The next dough rolls down the counter this long after the last one went into the oven, and takes this long.
    static let doughDelay = 0.35
    static let doughRoll = 0.45
    /// A slide onto a place (into the oven, back to the slab, onto the pass).
    static let slideTime = 0.2
    /// The cat takes a manousheh nobody ordered that has sat on the pass this long (it checks again every second).
    static let catWait = 18.0
    static let restartDelay = 1.0
    /// Walking speeds (pt/s): coming in, leaving.
    static let walkIn: CGFloat = 42
    static let walkOut: CGFloat = 44
    /// The order of things on the board: the first ones are always easy.
    static let orderWeights: [(Order, Double)] = [(.zaatar, 30), (.jebneh, 24), (.nosNos, 16), (.lahm, 16), (.kishk, 14)]

    // MARK: State

    private(set) var layout: ManakishLayout
    var width: CGFloat {
        get { layout.width }
        set { if newValue != layout.width { layout = ManakishLayout(width: newValue) } }
    }
    private(set) var phase = Phase.title
    /// The game clock as of the last advance (the view's clock, less any time it was paused).
    private(set) var now = 0.0
    private(set) var startedAt = 0.0
    private(set) var overAt = Double.infinity
    var gameTime: Double { phase == .title ? 0 : min(now, overAt) - startedAt }
    /// The world stops when the day ends (the card moves on).
    var displayTime: Double { min(now, overAt) }

    private(set) var pies: [Pie] = []
    private(set) var customers: [Customer] = []
    private(set) var popups: [Popup] = []
    private(set) var holds: [Int: Hold] = [:]
    /// A bowl put down flies home from where it was: (from x, when).
    private(set) var bowlHome: [Topping: (x: CGFloat, at: Double)] = [:]

    private(set) var score = 0
    private(set) var best: Int
    private(set) var bestBefore = 0
    private(set) var newBest = false
    private(set) var mistakes = 0
    /// What each mistake was (true: burnt, false: walked out) and when.
    private(set) var mistakeLog: [(burnt: Bool, at: Double)] = []
    private(set) var served = 0
    private(set) var burnt = 0
    private(set) var walkedOut = 0
    private(set) var refusedCount = 0
    private(set) var catMeals = 0
    private(set) var threeStars = 0
    private(set) var stretchedCount = 0
    private(set) var ovenCount = 0
    /// Times for the mug's reactions.
    private(set) var lastServeAt = -100.0
    private(set) var lastStarsAt = -100.0
    private(set) var lastStars = 0
    private(set) var lastBurnAt = -100.0
    private(set) var lastWalkoutAt = -100.0
    private(set) var catAte = -100.0
    /// Waiting for a tap after a pause, before the day goes on (the view stops the clock meanwhile).
    var held = false

    private var nextSpawn = Double.infinity
    private var spawnBlocked = false
    private var nextDough = Double.infinity
    private var nextID = 1
    private var ordersMade = 0
    private var lastOrders: [Order] = []

    var random: () -> Double = { Double.random(in: 0..<1) }
    var onEvent: ((Event) -> Void)?
    var onBest: ((Int) -> Void)?
    /// Off: no customers come by themselves (the preview places them).
    var autoCustomers = true

    init(width: CGFloat, best: Int = 0) {
        layout = ManakishLayout(width: width)
        self.best = best
    }

    func loadBest(_ b: Int) { best = max(best, b) }

    var canRestart: Bool { phase == .over && now - overAt >= Self.restartDelay }

    // MARK: The heat: how far a manousheh bakes, worked out in closed form

    /// The heat delivered from the start of a game to `gt`: d(bake)/dt = 1 / burnTime(t), so a manousheh burns when
    /// heat(out) - heat(in) reaches 1 - its bake going in. burnTime falls linearly over the ramp, then stays.
    static func heat(at gt: Double) -> Double {
        let t = max(0, gt), b0 = burnStart, b1 = burnEnd, T = rampTime
        let k = (b0 - b1) / T
        if t <= T { return log(b0 / (b0 - k * t)) / k }
        return log(b0 / b1) / k + (t - T) / b1
    }

    /// The game time at which the heat reaches h.
    static func heatTime(_ h: Double) -> Double {
        let b0 = burnStart, b1 = burnEnd, T = rampTime
        let k = (b0 - b1) / T
        let hT = log(b0 / b1) / k
        if h <= hT { return (b0 / k) * (1 - exp(-k * h)) }
        return T + (h - hT) * b1
    }

    /// How baked a manousheh is at game-clock time t.
    func bake(_ p: Pie, at t: Double) -> Double {
        switch p.place {
        case .oven: return p.bakeBase + Self.heat(at: min(t, overAt) - startedAt) - p.heatFrom
        case .burning: return max(1, p.bakeBase)
        default: return p.bakeBase
        }
    }

    static func stage(_ b: Double) -> Stage {
        if b >= 1 { return .burnt }
        if b >= toastyFrom { return .toasty }
        if b >= perfectFrom && b < perfectTo { return .perfect }
        if b >= goldenFrom { return .golden }
        return .raw
    }

    // MARK: Toppings

    /// What it is, from what is on it.
    static func kind(_ p: Pie) -> Kind {
        let on = Topping.allCases.filter { p.cover[$0.rawValue].reduce(0, +) >= presentFrom }
        switch Set(on) {
        case []: return .plain
        case [.zaatar]: return .order(.zaatar)
        case [.jebneh]: return .order(.jebneh)
        case [.lahm]: return .order(.lahm)
        case [.kishk]: return .order(.kishk)
        case [.zaatar, .jebneh]: return .order(.nosNos)
        default: return .mixed
        }
    }

    /// How well it is topped for an order: strips well covered (the right topping in range, nothing else much), strips
    /// heaped, and whether that earns the topping star. Half-half wants za'atar on one half and cheese on the other
    /// (either way round); the two middle strips may carry a little of both.
    static func topping(_ p: Pie, for order: Order) -> (good: Int, heaped: Int, star: Bool) {
        let n = L.bins
        var want = [Topping](repeating: order.toppings[0], count: n)
        if order == .nosNos {
            let z = p.cover[Topping.zaatar.rawValue], j = p.cover[Topping.jebneh.rawValue]
            let h = n / 2
            let zl: Double = z[0..<h].reduce(0, +), zr: Double = z[h..<n].reduce(0, +)
            let jl: Double = j[0..<h].reduce(0, +), jr: Double = j[h..<n].reduce(0, +)
            let zLeft = zl - zr >= jl - jr
            for i in 0..<n { want[i] = (i < n / 2) == zLeft ? .zaatar : .jebneh }
        }
        var good = 0, heaped = 0
        for i in 0..<n {
            let a = p.cover[want[i].rawValue][i]
            if a > goodTo { heaped += 1 }
            let middle = order == .nosNos && (i == n / 2 - 1 || i == n / 2)
            let spoiled = Topping.allCases.contains { t in
                t != want[i] && p.cover[t.rawValue][i] >= mixLimit && !(middle && order.toppings.contains(t))
            }
            if a >= goodFrom && a <= goodTo && !spoiled { good += 1 }
        }
        return (good, heaped, good >= starStrips && heaped <= starHeaps)
    }

    /// The stars a manousheh earns, served to someone who ordered it: served (1), baked perfectly (+1), well topped (+1).
    static func stars(_ p: Pie, bake b: Double, for order: Order) -> Int {
        1 + (stage(b) == .perfect ? 1 : 0) + (topping(p, for: order).star ? 1 : 0)
    }

    // MARK: Where things are

    func pie(_ id: Int) -> Pie? { pies.first { $0.id == id } }
    private func index(_ id: Int) -> Int? { pies.firstIndex { $0.id == id } }

    /// The manousheh on the slab (or rolling down to it).
    var stationPie: Pie? { pies.first { $0.place == .station || $0.place == .rolling } }
    func ovenPie(_ slot: Int) -> Pie? { pies.first { $0.place == .oven(slot) || $0.place == .burning(slot) } }
    func passPie(_ slot: Int) -> Pie? { pies.first { $0.place == .pass(slot) } }
    var waiting: [Customer] { customers.filter { $0.mood == .waiting }.sorted { $0.arrived < $1.arrived } }

    private func slotFree(_ s: Int) -> Bool { !pies.contains { $0.place == .oven(s) || $0.place == .burning(s) } }
    private func passFree(_ s: Int) -> Bool { !pies.contains { $0.place == .pass(s) } }

    /// The x a place puts a manousheh's centre at.
    func placeX(_ place: Place) -> CGFloat {
        switch place {
        case .rolling, .station: return layout.stationX
        case .oven(let s), .burning(let s): return layout.slots[min(s, layout.slots.count - 1)]
        case .pass(let s): return layout.passSlots[min(s, layout.passSlots.count - 1)]
        case .held, .served, .gone: return layout.stationX
        }
    }

    /// Where a manousheh's centre is at t (sliding, held, or in its place).
    func x(_ p: Pie, at t: Double) -> CGFloat {
        if case .held = p.place { return p.heldX }
        if p.place == .rolling, let s = p.slide {
            let u = CGFloat(min(max((t - s.t0) / s.dur, 0), 1))
            return s.fromX + (placeX(.station) - s.fromX) * u
        }
        let target = placeX(p.place)
        guard let s = p.slide else { return target }
        let u = CGFloat(Self.easeOut(min(max((t - s.t0) / s.dur, 0), 1)))
        return s.fromX + (target - s.fromX) * u
    }

    static func easeOut(_ u: Double) -> Double { 1 - (1 - u) * (1 - u) }

    /// A customer's x at t.
    func x(_ c: Customer, at t: Double) -> CGFloat {
        let d = abs(c.toX - c.fromX)
        guard d > 0.01 else { return c.toX }
        let u = min(1, max(0, CGFloat(t - c.walkAt) * c.speed / d))
        return c.fromX + (c.toX - c.fromX) * u
    }

    /// Whether a customer is walking at t.
    func walking(_ c: Customer, at t: Double) -> Bool {
        let d = abs(c.toX - c.fromX)
        return d > 0.01 && t >= c.walkAt && CGFloat(t - c.walkAt) * c.speed < d
    }

    /// A ticket's place on the board at t (0 = the first).
    func ticketPlace(_ c: Customer, at t: Double) -> CGFloat {
        let u = CGFloat(Self.easeOut(min(max((t - c.ticketAt) / 0.3, 0), 1)))
        return c.ticketFrom + (c.ticketTo - c.ticketFrom) * u
    }

    /// The flat width of the dough at a stretch (a ball is 16 pt across).
    func doughWidth(_ stretch: Double) -> CGFloat {
        let u = CGFloat(min(max(stretch, 0), 1))
        return 16 + (layout.pieD - 16) * u
    }

    // MARK: Starting and ending

    /// Starts a day at t (from the title screen, or again after one ended).
    func start(at t: Double) {
        now = t
        phase = .playing
        startedAt = t
        overAt = .infinity
        pies = []; customers = []; popups = []; holds = [:]; bowlHome = [:]
        score = 0; mistakes = 0; mistakeLog = []; served = 0; burnt = 0; walkedOut = 0; refusedCount = 0; catMeals = 0
        threeStars = 0; stretchedCount = 0; ovenCount = 0
        lastServeAt = -100; lastStarsAt = -100; lastBurnAt = -100; lastWalkoutAt = -100; catAte = -100
        bestBefore = best
        newBest = false
        held = false
        ordersMade = 0; lastOrders = []
        spawnBlocked = false
        nextSpawn = autoCustomers ? t + 0.8 : .infinity
        nextDough = t + 0.25
        popups.append(Popup(kind: .yalla, at: t, x: layout.stationX))
        onEvent?(.started)
    }

    /// Back to the title screen (the view was put away mid-day for good).
    func abandon() {
        phase = .title
        pies = []; customers = []; popups = []; holds = [:]; bowlHome = [:]
        held = false
        nextSpawn = .infinity; nextDough = .infinity
    }

    private func mistake(burnt isBurn: Bool, at t: Double) {
        mistakes += 1
        mistakeLog.append((isBurn, t))
        if isBurn { burnt += 1; lastBurnAt = t; onEvent?(.burnt(mistakes: mistakes)) }
        else { walkedOut += 1; lastWalkoutAt = t; onEvent?(.walkedOut(mistakes: mistakes)) }
        if mistakes >= Self.mistakesAllowed {
            phase = .over
            overAt = t
            for (k, h) in holds { if case .pie(let id) = h.grab { dropBack(id, key: k, at: t) } }
            holds = [:]
            newBest = score > bestBefore && score > 0
            if score > best { best = score; onBest?(best) }
            onEvent?(.gameOver(score: score, newBest: newBest))
        }
    }

    // MARK: The clock

    /// Moves the game on to t, handling everything that was due on the way in time order.
    func advance(to t: Double) {
        guard t > now else { return }
        guard phase == .playing, !held else { now = t; return }
        while phase == .playing {
            // the earliest thing due by t
            var due = t, what = 0, who = -1
            func consider(_ at: Double, _ kind: Int, _ i: Int) { if at <= due && (at < due || what == 0) { due = at; what = kind; who = i } }
            consider(nextSpawn, 1, -1)
            consider(nextDough, 2, -1)
            for (i, c) in customers.enumerated() where c.mood == .waiting { consider(c.leavesAt, 3, i) }
            for (i, p) in pies.enumerated() {
                switch p.place {
                case .oven:
                    if !p.perfectTold { consider(p.perfectAt, 4, i) }
                    consider(p.burnAt, 5, i)
                case .burning: consider(p.placedAt + Self.burntLinger, 6, i)
                case .pass: consider(p.catAt, 7, i)
                case .rolling: consider(p.placedAt + Self.doughRoll, 8, i)
                default: break
                }
            }
            guard what != 0 else { break }
            dwellAll(until: due)
            now = max(now, due)
            switch what {
            case 1: spawnCustomer(at: due)
            case 2: rollDough(at: due)
            case 3: walkOut(who, at: due)
            case 4:
                pies[who].perfectTold = true
                if case .oven(let s) = pies[who].place { onEvent?(.perfect(slot: s)) }
            case 5: burn(who, at: due)
            case 6: pies[who].place = .gone
            case 7: catVisit(who, at: due)
            case 8: pies[who].place = .station; pies[who].placedAt = due; pies[who].slide = nil
            default: break
            }
        }
        if phase == .playing { dwellAll(until: t) }
        now = max(now, t)
        prune(at: t)
    }

    private func prune(at t: Double) {
        pies.removeAll { $0.place == .gone }
        customers.removeAll { c in
            if case .leaving = c.mood { return t - c.leftAt > 2 && x(c, at: t) >= layout.width + 14 }
            return false
        }
        popups.removeAll { t - $0.at > 2.2 }
        for (k, v) in bowlHome where t - v.at > 0.5 { bowlHome[k] = nil }
        // served ones go with their customer
        let present = Set(customers.map { $0.id })
        pies.removeAll { p in if case .served(let c) = p.place { return !present.contains(c) }; return false }
    }

    // MARK: Customers

    private func pickOrder() -> Order {
        ordersMade += 1
        var o = Order.zaatar
        if ordersMade <= 2 { o = ordersMade == 1 ? .zaatar : .jebneh }
        else {
            let total = Self.orderWeights.reduce(0) { $0 + $1.1 }
            var r = random() * total
            for (k, w) in Self.orderWeights { r -= w; if r < 0 { o = k; break } }
            // never three of the same in a row: the third would be the next kind instead
            if lastOrders.count >= 2 && lastOrders.suffix(2).allSatisfy({ $0 == o }) { o = Order(rawValue: (o.rawValue + 1) % Order.allCases.count)! }
        }
        lastOrders.append(o)
        if lastOrders.count > 4 { lastOrders.removeFirst() }
        return o
    }

    private func spawnCustomer(at t: Double) {
        let n = waiting.count
        guard n < layout.capacity else { nextSpawn = .infinity; spawnBlocked = true; return }
        let gt = t - startedAt
        addCustomer(order: pickOrder(), at: t, look: Int(random() * 8) % 8, patience: Self.patience(at: gt))
        nextSpawn = t + Self.interval(at: gt) * (0.8 + 0.4 * random())
    }

    /// A customer walks in from the right with an order (the preview places them by hand too).
    @discardableResult
    func addCustomer(order: Order, at t: Double, look: Int = 0, patience: Double? = nil) -> Int {
        let spot = waiting.count
        let target = layout.queue[min(spot, layout.queue.count - 1)]
        let startX = layout.width + 12
        let walk = Double((startX - target) / Self.walkIn)
        let p = patience ?? Self.patience(at: t - startedAt)
        // a different look from the last few, so a queue is never twins
        var lk = look % 8
        let recent = customers.suffix(3).map { $0.look }
        var tries = 0
        while recent.contains(lk) && tries < 8 { lk = (lk + 3) % 8; tries += 1 }
        let c = Customer(id: nextID, look: lk, order: order, arrived: t, patience: p + walk, leavesAt: t + walk + p,
                         fromX: startX, toX: target, walkAt: t, speed: Self.walkIn,
                         ticketFrom: CGFloat(spot) + 0.6, ticketTo: CGFloat(spot), ticketAt: t)
        nextID += 1
        customers.append(c)
        return c.id
    }

    /// The queue closes up: everyone still waiting walks to their place, their tickets slide along.
    private func reQueue(at t: Double) {
        let q = waiting.map { $0.id }
        for (spot, id) in q.enumerated() {
            guard let i = customers.firstIndex(where: { $0.id == id }) else { continue }
            let target = layout.queue[min(spot, layout.queue.count - 1)]
            if abs(customers[i].toX - target) > 0.01 {
                customers[i].fromX = x(customers[i], at: t)
                customers[i].toX = target
                customers[i].walkAt = t
                customers[i].speed = Self.walkIn
            }
            if abs(customers[i].ticketTo - CGFloat(spot)) > 0.01 {
                customers[i].ticketFrom = ticketPlace(customers[i], at: t)
                customers[i].ticketTo = CGFloat(spot)
                customers[i].ticketAt = t
            }
        }
        if spawnBlocked && q.count < layout.capacity {
            spawnBlocked = false
            nextSpawn = t + 1.2
        }
    }

    private func leave(_ i: Int, happy: Bool, at t: Double) {
        customers[i].mood = .leaving(happy: happy)
        customers[i].leftAt = t
        customers[i].fromX = x(customers[i], at: t)
        customers[i].toX = layout.width + 16
        customers[i].walkAt = t + (happy ? 0.35 : 0.5)
        customers[i].speed = Self.walkOut
        reQueue(at: t)
    }

    private func walkOut(_ i: Int, at t: Double) {
        customers[i].said = .walkedOut
        customers[i].saidAt = t
        popups.append(Popup(kind: .walkedOut, at: t, x: x(customers[i], at: t)))
        leave(i, happy: false, at: t)
        mistake(burnt: false, at: t)
    }

    // MARK: Dough and the oven

    private func rollDough(at t: Double) {
        nextDough = .infinity
        guard stationPie == nil else { return }
        var p = Pie(id: nextID, place: .rolling, placedAt: t)
        p.slide = Slide(fromX: layout.tray.midX, t0: t, dur: Self.doughRoll)
        nextID += 1
        pies.append(p)
    }

    /// Puts a manousheh into an oven slot, sliding in from `fromX`.
    private func intoOven(_ i: Int, slot s: Int, fromX: CGFloat, at t: Double) {
        let wasStation = pies[i].origin == .station
        pies[i].place = .oven(s)
        pies[i].placedAt = t
        pies[i].slide = Slide(fromX: fromX, t0: t, dur: Self.slideTime)
        pies[i].heatFrom = Self.heat(at: t - startedAt)
        let h0 = pies[i].heatFrom - pies[i].bakeBase      // the heat at which it would have been 0
        func when(_ b: Double) -> Double { b <= pies[i].bakeBase ? t : startedAt + Self.heatTime(h0 + b) }
        pies[i].goldenAt = when(Self.goldenFrom)
        pies[i].perfectAt = when(Self.perfectFrom)
        pies[i].perfectEndsAt = when(Self.perfectTo)
        pies[i].toastyAt = when(Self.toastyFrom)
        pies[i].burnAt = when(1)
        pies[i].perfectTold = pies[i].bakeBase >= Self.perfectFrom
        if pies[i].perfectTold { pies[i].perfectAt = t - 10 }
        pies[i].catAt = .infinity
        if wasStation {
            ovenCount += 1
            nextDough = t + Self.doughDelay
        }
        pies[i].origin = .oven(s)
        onEvent?(.intoOven(slot: s))
    }

    private func burn(_ i: Int, at t: Double) {
        guard case .oven(let s) = pies[i].place else { return }
        pies[i].bakeBase = 1
        pies[i].place = .burning(s)
        pies[i].placedAt = t
        pies[i].slide = nil
        popups.append(Popup(kind: .burnt, at: t, x: layout.slots[s]))
        mistake(burnt: true, at: t)
    }

    private func catVisit(_ i: Int, at t: Double) {
        let p = pies[i]
        let wanted: Bool = {
            if case .order(let o) = Self.kind(p) { return waiting.contains { $0.order == o } }
            return false
        }()
        if wanted || t - catAte < 3 { pies[i].catAt = t + 1; return }
        pies[i].place = .gone
        catAte = t
        catMeals += 1
        popups.append(Popup(kind: .miaw, at: t, x: layout.catX))
        onEvent?(.catTookOne)
    }

    // MARK: Touches

    /// A finger landed at x (key: the touch, the same in its moves and its end).
    func begin(_ key: Int, x: CGFloat, at t: Double) {
        advance(to: t)
        var h = Hold(grab: .ignore, startX: x, lastX: x, startT: t, lastT: t)
        if x < L.backWidth { h.grab = .back }
        else if held { h.grab = .carryOn }
        else if phase != .playing { h.grab = .start }
        else {
            switch layout.zone(at: x) {
            case .back: h.grab = .back
            case .bowl(let i):
                let top = Topping(rawValue: i)!
                if !holds.values.contains(where: { $0.grab == .bowl(top) }) { h.grab = .bowl(top); bowlHome[top] = nil }
            case .tray: h.grab = .ignore
            case .station:
                if let p = stationPie, p.place == .station {
                    if p.stretch < 1 { h.grab = .stretch(p.id) }
                    else { h.grab = .pie(p.id); h.offset = x - self.x(p, at: t); pickUp(p.id, key: key, at: t) }
                }
            case .oven(let s):
                if let p = ovenPie(s) ?? nearestOvenPie(to: x), case .oven = p.place {
                    h.grab = .pie(p.id); h.offset = x - self.x(p, at: t); pickUp(p.id, key: key, at: t)
                }
            case .pass(let s):
                if let p = passPie(s) {
                    h.grab = .pie(p.id); h.offset = x - self.x(p, at: t); pickUp(p.id, key: key, at: t)
                }
            case .street: h.grab = .street
            }
        }
        holds[key] = h
    }

    /// A finger moved to x.
    func move(_ key: Int, x: CGFloat, at t: Double) {
        advance(to: t)
        guard var h = holds[key] else { return }
        let x0 = h.lastX
        h.travel += abs(x - x0)
        if phase == .playing {
            switch h.grab {
            case .stretch(let id): stretch(id, from: x0, to: x, at: t)
            case .bowl(let top):
                if sprinkle(top, from: x0, to: x, dwell: 0, at: t) { h.sprinkledAt = t }
                else if let p = stationPie, p.place == .station, p.stretch < 1, abs(x - layout.stationX) < doughWidth(p.stretch) / 2 + 4,
                        !popups.contains(where: { $0.kind == .stretchFirst && t - $0.at < 2.5 }) {
                    popups.append(Popup(kind: .stretchFirst, at: t, x: layout.stationX))
                }
            case .pie(let id):
                if let i = index(id), case .held = pies[i].place {
                    pies[i].heldX = clampHeld(x - h.offset, origin: pies[i].origin)
                }
            default: break
            }
        }
        h.lastX = x
        h.lastT = t
        holds[key] = h
    }

    /// A finger lifted (x: where, if known). `cancelled`: the system took the touch: nothing acts, a held manousheh goes back.
    func end(_ key: Int, x: CGFloat?, at t: Double, cancelled: Bool = false) {
        if let x { move(key, x: x, at: t) } else { advance(to: t) }
        guard let h = holds.removeValue(forKey: key) else { return }
        let tap = !cancelled && h.travel < Self.tapTravel && t - h.startT < Self.tapTime
        switch h.grab {
        case .back:
            if !cancelled && h.lastX < L.backWidth + 12 { onEvent?(.exitRequested) }
        case .start:
            if !cancelled && (phase == .title || canRestart) { start(at: t) }
        case .carryOn:
            held = false
            onEvent?(.resumed)
        case .stretch(let id):
            if tap, phase == .playing, let p = pie(id), abs(h.startX - layout.stationX) <= max(doughWidth(p.stretch), 18) / 2 + 8 { stretchTap(id, at: t) }
        case .bowl(let top):
            if tap, phase == .playing, let p = stationPie, p.place == .station, p.stretch >= 1 {
                // a tap sprinkles the middle of it: enough to serve, but the edges want a drag (the topping star)
                let c = layout.stationX, r = layout.pieD * CGFloat(Self.tapSpread)
                _ = sprinkle(top, from: c - r, to: c + r, dwell: 0, at: t)
            }
            bowlHome[top] = (h.lastX, t)
        case .pie(let id):
            // the system took the touch: it goes back where it came from
            if phase == .playing { if cancelled { dropBack(id, key: key, at: t) } else { drop(id, key: key, tap: tap, at: t) } }
        case .ignore, .street: break
        }
    }

    /// A tap the bar reported only by its release (no touches): where it lifted. It acts like a touch that landed and
    /// lifted there.
    func tap(x: CGFloat, at t: Double) {
        let key = -(nextID + 100_000)
        nextID += 1
        begin(key, x: x, at: t)
        end(key, x: x, at: t)
    }

    /// Every finger let go at once (the view was put away): what is held goes back where it came from.
    func cancelAll(at t: Double) {
        for k in Array(holds.keys) { end(k, x: nil, at: t, cancelled: true) }
    }

    private func nearestOvenPie(to x: CGFloat) -> Pie? {
        pies.filter { if case .oven = $0.place { return true }; return false }
            .filter { abs(self.x($0, at: now) - x) < layout.pieD / 2 + 3 }
            .min { abs(self.x($0, at: now) - x) < abs(self.x($1, at: now) - x) }
    }

    private func pickUp(_ id: Int, key: Int, at t: Double) {
        guard let i = index(id) else { return }
        let px = x(pies[i], at: t)
        if case .oven = pies[i].place { pies[i].bakeBase = bake(pies[i], at: t); onEvent?(.outOfOven(Self.stage(pies[i].bakeBase))) }
        pies[i].origin = pies[i].place
        pies[i].place = .held(key)
        pies[i].heldX = px
        pies[i].slide = nil
        pies[i].catAt = .infinity
        pies[i].workedAt = t
    }

    /// Where a held manousheh may go: off the slab only toward the oven; out of the oven and the pass anywhere right of
    /// the oven's mouth.
    private func clampHeld(_ x: CGFloat, origin: Place) -> CGFloat {
        let r = layout.pieD / 2
        switch origin {
        case .station: return min(max(x, layout.stationX - 8), layout.mouth.maxX - r - 2)
        default: return min(max(x, layout.mouth.minX + r + 1), layout.width - r - 2)
        }
    }

    private func stretch(_ id: Int, from a: CGFloat, to b: CGFloat, at t: Double) {
        guard let i = index(id), pies[i].place == .station, pies[i].stretch < 1 else { return }
        let half = max(doughWidth(pies[i].stretch), 18) / 2 + 8
        let c = layout.stationX
        let over = max(0, min(max(a, b), c + half) - max(min(a, b), c - half))
        guard over > 0 else { return }
        pies[i].workedAt = t
        pies[i].stretch = min(1, pies[i].stretch + Double(over / (layout.pieD * CGFloat(Self.stretchTravel))))
        if pies[i].stretch >= 1 { stretchedCount += 1; onEvent?(.stretched) }
    }

    private func stretchTap(_ id: Int, at t: Double) {
        guard let i = index(id), pies[i].place == .station, pies[i].stretch < 1 else { return }
        pies[i].workedAt = t
        pies[i].stretch = min(1, pies[i].stretch + Self.stretchTap)
        if pies[i].stretch >= 0.995 { pies[i].stretch = 1; stretchedCount += 1; onEvent?(.stretched) }
    }

    /// The bowl moved from a to b over the slab: the strips it passed over get their share. Returns whether any fell on
    /// the dough.
    @discardableResult
    private func sprinkle(_ top: Topping, from a: CGFloat, to b: CGFloat, dwell: Double, at t: Double) -> Bool {
        guard let i = index(stationPie?.id ?? -1), pies[i].place == .station, pies[i].stretch >= 1 else { return false }
        let D = layout.pieD, c = layout.stationX
        let w = D / CGFloat(L.bins), k = w * CGFloat(Self.spread)
        let lo = min(a, b), hi = max(a, b)
        var any = false
        for bin in 0..<L.bins {
            let ci = c - D / 2 + (CGFloat(bin) + 0.5) * w
            var add = 0.0
            if hi > lo {
                let over = max(0, min(hi, ci + k) - max(lo, ci - k))
                add += Self.dose * Double(over / (2 * k))
            }
            if dwell > 0 {
                // hovering: a little, most right under the bowl (a tent of +-k)
                let d = abs(a - ci)
                if d < k { add += dwell * Double(1 - d / k) }
            }
            if add > 0 { pies[i].cover[top.rawValue][bin] += add; any = true }
        }
        if any {
            pies[i].workedAt = t; pies[i].coverVersion += 1
            if !pies[i].toppedTold && Self.kind(pies[i]) != .plain { pies[i].toppedTold = true; onEvent?(.topped) }
        }
        return any
    }

    /// Hovering bowls lay a little more for the time since the last moment handled.
    private var dwellClock = 0.0
    private func dwellAll(until t: Double) {
        let dt = t - max(dwellClock, now)
        dwellClock = t
        guard dt > 0, phase == .playing else { return }
        for (k, h) in holds {
            if case .bowl(let top) = h.grab {
                if sprinkle(top, from: h.lastX, to: h.lastX, dwell: Self.dwell * dt, at: t) { holds[k]?.sprinkledAt = t }
            }
        }
    }

    // MARK: Letting go of a manousheh

    private func dropBack(_ id: Int, key: Int, at t: Double) {
        guard let i = index(id), case .held = pies[i].place else { return }
        let from = pies[i].heldX
        let origin = pies[i].origin
        switch origin {
        case .oven(let s) where slotFree(s): intoOven(i, slot: s, fromX: from, at: t)
        case .pass(let s) where passFree(s): settle(i, .pass(s), fromX: from, at: t)
        case .station: settle(i, .station, fromX: from, at: t)
        default:
            if let s = layout.passSlots.indices.first(where: passFree) { settle(i, .pass(s), fromX: from, at: t) }
            else if let s = layout.slots.indices.first(where: slotFree) { intoOven(i, slot: s, fromX: from, at: t) }
            else { settle(i, .pass(0), fromX: from, at: t) }
        }
    }

    private func settle(_ i: Int, _ place: Place, fromX: CGFloat, at t: Double) {
        pies[i].place = place
        pies[i].placedAt = t
        pies[i].slide = Slide(fromX: fromX, t0: t, dur: Self.slideTime)
        if case .pass = place {
            if case .pass = pies[i].origin {} else { pies[i].passSince = t }
            pies[i].catAt = pies[i].passSince + Self.catWait
            if pies[i].catAt < t + 2 { pies[i].catAt = t + 2 }
            pies[i].origin = place
        }
    }

    private func nearestFree(_ xs: [CGFloat], _ x: CGFloat, free: (Int) -> Bool) -> Int? {
        xs.indices.filter(free).min { abs(xs[$0] - x) < abs(xs[$1] - x) }
    }

    private func drop(_ id: Int, key: Int, tap: Bool, at t: Double) {
        guard let i = index(id), case .held = pies[i].place else { return }
        let px = pies[i].heldX
        let L0 = layout
        switch pies[i].origin {
        case .station:
            let into = tap || px >= L0.mouth.minX + L0.pieD * 0.3
            if into, let s = tap ? L0.slots.indices.first(where: slotFree) : nearestFree(L0.slots, px, free: slotFree) {
                intoOven(i, slot: s, fromX: px, at: t)
            } else {
                if into { popups.append(Popup(kind: .ovenFull, at: t, x: L0.mouth.midX)) }
                settle(i, .station, fromX: px, at: t)
            }
        default:
            if tap {
                if case .oven = pies[i].origin {
                    if let s = L0.passSlots.indices.first(where: passFree) { settle(i, .pass(s), fromX: px, at: t) }
                    else if !serve(i, at: t) { dropBack(id, key: key, at: t) }
                } else if !serve(i, at: t) { dropBack(id, key: key, at: t) }
                return
            }
            if px >= L0.street.minX - L0.pieD * 0.2 {
                if !serve(i, at: t) {
                    // refused: back to its own place on the pass, or the free one nearest the street
                    if case .pass(let s) = pies[i].origin, passFree(s) { settle(i, .pass(s), fromX: px, at: t) }
                    else if let s = nearestFree(L0.passSlots, L0.pass.maxX, free: passFree) { settle(i, .pass(s), fromX: px, at: t) }
                    else { dropBack(id, key: key, at: t) }
                }
            } else if px <= L0.mouth.maxX + L0.pieD * 0.15, let s = nearestFree(L0.slots, px, free: slotFree) {
                intoOven(i, slot: s, fromX: px, at: t)
            } else if let s = nearestFree(L0.passSlots, px, free: passFree) {
                settle(i, .pass(s), fromX: px, at: t)
            } else {
                dropBack(id, key: key, at: t)
            }
        }
    }

    /// Hands a held manousheh over: to the customer who has waited longest for what it is. Raw, or nobody's order: they
    /// say so, and it comes back. Returns whether it was taken.
    private func serve(_ i: Int, at t: Double) -> Bool {
        let p = pies[i]
        let b = bake(p, at: t)
        let q = waiting
        func say(_ k: Popup.Kind, _ c: Customer?) {
            refusedCount += 1
            if let c, let j = customers.firstIndex(where: { $0.id == c.id }) {
                customers[j].said = k; customers[j].saidAt = t
                popups.append(Popup(kind: k, at: t, x: x(customers[j], at: t)))
            }
            onEvent?(.refused)
        }
        guard case .order(let o) = Self.kind(p), let c = q.first(where: { $0.order == o }) else {
            say(.notMine, q.first)
            return false
        }
        if Self.stage(b) == .raw { say(.raw, c); return false }
        let n = Self.stars(p, bake: b, for: o)
        guard let j = customers.firstIndex(where: { $0.id == c.id }) else { return false }
        pies[i].place = .served(c.id)
        pies[i].placedAt = t
        customers[j].stars = n
        customers[j].said = .stars(n)
        customers[j].saidAt = t
        popups.append(Popup(kind: .stars(n), at: t, x: x(customers[j], at: t)))
        score += n
        served += 1
        if n == 3 { threeStars += 1 }
        lastServeAt = t; lastStarsAt = t; lastStars = n
        leave(j, happy: true, at: t)
        if score > best { best = score; onBest?(best) }
        onEvent?(.served(stars: n))
        return true
    }

    // MARK: For the preview

    /// Puts a manousheh somewhere as it would be (stretched, topped, baked).
    @discardableResult
    func debugPie(_ place: Place, stretch: Double = 1, cover: [Topping: [Double]] = [:], bake: Double = 0, at t: Double? = nil) -> Int {
        let t = t ?? now
        var p = Pie(id: nextID, place: .gone, placedAt: t)
        nextID += 1
        p.stretch = stretch
        for (k, v) in cover { p.cover[k.rawValue] = v.count == L.bins ? v : [Double](repeating: v.first ?? 0, count: L.bins) }
        p.bakeBase = bake
        pies.append(p)
        let i = pies.count - 1
        switch place {
        case .oven(let s): pies[i].origin = .oven(s); intoOven(i, slot: s, fromX: layout.slots[s], at: t); pies[i].slide = nil
        case .pass(let s): pies[i].origin = .oven(0); settle(i, .pass(s), fromX: layout.passSlots[s], at: t); pies[i].slide = nil
        default: pies[i].place = place; pies[i].origin = place
        }
        return p.id
    }

    /// Clears the slab (the preview stages its own dough).
    func debugClearStation() {
        pies.removeAll { $0.place == .station || $0.place == .rolling }
        nextDough = .infinity
    }

    func debugSetStation(stretch: Double, cover: [Topping: [Double]] = [:]) -> Int {
        debugClearStation()
        return debugPie(.station, stretch: stretch, cover: cover)
    }

    /// Makes the day end now (three mistakes), for the stills.
    func debugEnd(at t: Double) {
        while phase == .playing { mistake(burnt: mistakes % 2 == 0, at: t) }
    }

    func debugScore(_ s: Int) { score = s }
}

// MARK: - One finger, one action

/// The bar can tell the view about a finger twice: through its touches (touchesBegan / Moved / Ended, when they reach
/// the view: on her bar they do) and through the button's action when it lifts (always, with the position in the
/// current event). The touches drive the game; the release must then be recognised as the same finger and dropped.
/// It may come before touchesEnded (then it ends that touch, at the release's x) or after it (then it is dropped);
/// a release with no touch at all is a plain tap. Pure: the preview feeds it every order of events.
struct ManakishInput {

    struct Touch: Equatable {
        let key: Int
        let id: AnyHashable?
        var lastX: CGFloat
        let began: Double
        var endedAt: Double?
        /// Its release action has been matched to it.
        var claimed = false
        /// The release came first and ended it.
        var endedByRelease = false
    }

    enum Verdict: Equatable {
        /// A touch already handled this finger: nothing to do.
        case ignore
        /// The release ended a touch that was still down: end it at x.
        case end(key: Int, x: CGFloat)
        /// No touch knew this finger: a plain tap at x.
        case tap(CGFloat?)
    }

    /// The finger may roll a little between its last report and the release.
    static let tolerance: CGFloat = 24
    /// A lifted touch still owns its release for this long.
    static let grace = 1.0
    /// A touch never lifted after this long is forgotten.
    static let holdLimit = 30.0

    private(set) var touches: [Touch] = []
    private var nextKey = 1

    /// A finger landed: its key for the game.
    mutating func began(id: AnyHashable?, x: CGFloat, at t: Double) -> Int {
        prune(at: t)
        let k = nextKey
        nextKey += 1
        touches.append(Touch(key: k, id: id, lastX: x, began: t))
        return k
    }

    /// A finger moved: the key of the touch that is still down, or nil.
    mutating func moved(id: AnyHashable?, x: CGFloat, at t: Double) -> Int? {
        guard let i = find(id: id, x: x, open: true) else { return nil }
        touches[i].lastX = x
        return touches[i].key
    }

    /// A finger lifted: the key to end, or nil if its release already ended it (or nobody knows it).
    mutating func ended(id: AnyHashable?, x: CGFloat, at t: Double) -> Int? {
        prune(at: t)
        guard let i = find(id: id, x: x, open: true) else { return nil }
        touches[i].endedAt = t
        touches[i].lastX = x
        return touches[i].key
    }

    /// The button's action.
    mutating func release(x: CGFloat?, at t: Double) -> Verdict {
        prune(at: t)
        // 1. a touch that lifted just now, near here: its release
        let lifted = touches.indices.filter { touches[$0].endedAt != nil && !touches[$0].claimed }
        if let i = closest(lifted, to: x, within: Self.tolerance) {
            touches[i].claimed = true
            return .ignore
        }
        // 2. a touch still down: the release came first; it ends here
        let down = touches.indices.filter { touches[$0].endedAt == nil }
        if let i = closest(down, to: x, within: .infinity) {
            touches[i].endedAt = t
            touches[i].claimed = true
            touches[i].endedByRelease = true
            if let x { touches[i].lastX = x }
            return .end(key: touches[i].key, x: x ?? touches[i].lastX)
        }
        // 3. a touch that lifted just now, further off (the finger slid): still its release
        if let i = closest(lifted, to: x, within: .infinity) {
            touches[i].claimed = true
            return .ignore
        }
        return .tap(x)
    }

    private func closest(_ idx: [Int], to x: CGFloat?, within r: CGFloat) -> Int? {
        guard let x else { return idx.max { touches[$0].began < touches[$1].began } }
        return idx.filter { abs(touches[$0].lastX - x) <= r }.min { abs(touches[$0].lastX - x) < abs(touches[$1].lastX - x) }
    }

    private func find(id: AnyHashable?, x: CGFloat, open: Bool) -> Int? {
        let pool = touches.indices.filter { !open || touches[$0].endedAt == nil }
        if let id, let i = pool.first(where: { touches[$0].id == id }) { return i }
        if id != nil, touches.contains(where: { $0.id == id }) { return nil }      // known, but already ended
        return pool.min { abs(touches[$0].lastX - x) < abs(touches[$1].lastX - x) }
    }

    private mutating func prune(at t: Double) {
        touches.removeAll { tc in
            if let e = tc.endedAt { return t - e > Self.grace }
            return t - tc.began > Self.holdLimit
        }
    }
}

// MARK: - The drawing

/// What the first days show, step by step, until she has done each step twice (the view keeps count).
enum ManakishHint: Int, CaseIterable { case stretch, top, oven, out, serve }

enum ManakishArt {

    typealias E = ManakishEngine
    typealias L = ManakishLayout

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    // the furn, early morning: warm and dim, the oven the brightest thing in it
    static let ink        = rgb(0.20, 0.09, 0.05, 0.92)
    static let wallTop    = rgb(0.19, 0.10, 0.07)
    static let wallLow    = rgb(0.30, 0.17, 0.11)
    static let wood       = rgb(0.52, 0.32, 0.18)
    static let woodDark   = rgb(0.36, 0.21, 0.12)
    static let woodLight  = rgb(0.68, 0.46, 0.27)
    static let marbleTop  = rgb(0.74, 0.73, 0.72)
    static let marbleLow  = rgb(0.60, 0.59, 0.60)
    static let chalk      = rgb(0.12, 0.16, 0.14)
    static let paper      = rgb(0.97, 0.94, 0.86)
    static let kraft      = rgb(0.74, 0.58, 0.38)
    static let plaster    = rgb(0.90, 0.84, 0.72)
    static let plasterLow = rgb(0.74, 0.64, 0.52)
    static let brick      = rgb(0.64, 0.28, 0.17)
    static let brickDark  = rgb(0.45, 0.18, 0.11)
    static let clay       = rgb(0.70, 0.37, 0.21)
    static let clayDark   = rgb(0.47, 0.22, 0.12)
    static let gold       = rgb(1.00, 0.84, 0.32)
    static let fireCore   = rgb(1.00, 0.90, 0.50)
    static let fireMid    = rgb(1.00, 0.60, 0.16)
    static let fireOuter  = rgb(0.92, 0.28, 0.08)

    // the dough as it bakes: raw, just golden, golden, toasty, burnt
    static let bakeStops: [(Double, (CGFloat, CGFloat, CGFloat))] = [
        (0.00, (0.97, 0.92, 0.80)), (0.42, (0.97, 0.84, 0.58)), (0.61, (0.93, 0.70, 0.36)),
        (0.80, (0.74, 0.46, 0.22)), (1.00, (0.20, 0.13, 0.10)),
    ]

    /// Each topping: its wash, its specks (dark, light), and its bits (a third colour: sesame, pine nuts, tomato).
    static func toppingColors(_ t: E.Topping) -> (wash: NSColor, dark: NSColor, light: NSColor, bit: NSColor) {
        switch t {
        case .zaatar: return (rgb(0.46, 0.50, 0.16), rgb(0.22, 0.26, 0.07), rgb(0.64, 0.66, 0.26), rgb(0.98, 0.93, 0.76))
        case .jebneh: return (rgb(0.99, 0.97, 0.90), rgb(0.90, 0.88, 0.80), rgb(1.00, 1.00, 0.97), rgb(0.96, 0.93, 0.84))
        case .lahm:   return (rgb(0.78, 0.30, 0.20), rgb(0.46, 0.12, 0.07), rgb(0.92, 0.36, 0.22), rgb(0.99, 0.93, 0.76))
        case .kishk:  return (rgb(0.94, 0.68, 0.40), rgb(0.74, 0.42, 0.18), rgb(0.98, 0.80, 0.52), rgb(0.42, 0.62, 0.24))
        }
    }

    private static let space = CGColorSpaceCreateDeviceRGB()
    static func gradient(_ colors: [NSColor], _ locations: [CGFloat]) -> CGGradient {
        CGGradient(colorsSpace: space, colors: colors.map { $0.cgColor } as CFArray, locations: locations)!
    }
    private static let fireGlow = gradient([rgb(1, 0.62, 0.22, 0.55), rgb(1, 0.45, 0.12, 0.18), rgb(1, 0.4, 0.1, 0)], [0, 0.45, 1])
    private static let emberGlow = gradient([rgb(1, 0.55, 0.15, 0.9), rgb(1, 0.3, 0.05, 0)], [0, 1])
    private static let goldGlow = gradient([rgb(1, 0.9, 0.45, 0.85), rgb(1, 0.85, 0.4, 0)], [0, 1])
    private static let smokeGrad = gradient([rgb(0.82, 0.80, 0.78, 0.62), rgb(0.7, 0.68, 0.66, 0)], [0, 1])

    static func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard let d = base.fontDescriptor.withDesign(.rounded) else { return base }
        return NSFont(descriptor: d, size: size) ?? base
    }
    static let titleFont = rounded(12.5, .bold)
    static let bigFont = rounded(12.5, .heavy)
    static let popFont = rounded(10, .heavy)
    static let smallFont = rounded(8.5, .semibold)
    static let hintFont = rounded(7.5, .bold)
    static let bubbleFont = rounded(6.5, .bold)
    static let scoreFont = rounded(9.5, .heavy)
    static let signFont = NSFont.systemFont(ofSize: 7.5, weight: .bold)

    static func smooth(_ x: Double) -> CGFloat { let u = min(max(x, 0), 1); return CGFloat(u * u * (3 - 2 * u)) }
    static func backOut(_ x: CGFloat) -> CGFloat { let u = min(max(x, 0), 1) - 1; return 1 + u * u * (2.7 * u + 1.7) }
    /// Cheap deterministic noise, 0 ..< 1.
    static func hash(_ a: Int, _ b: Int, _ c: Int = 0, _ d: Int = 0) -> CGFloat {
        var h = UInt32(truncatingIfNeeded: a &* 73856093 ^ b &* 19349663 ^ c &* 83492791 ^ d &* 50331653)
        h ^= h >> 13; h = h &* 0x5bd1e995; h ^= h >> 15
        return CGFloat(h % 1000) / 1000
    }

    static func fill(_ r: NSRect, _ c: NSColor) { c.setFill(); r.fill() }
    static func oval(_ r: NSRect, _ c: NSColor) { c.setFill(); NSBezierPath(ovalIn: r).fill() }
    static func round(_ r: NSRect, _ radius: CGFloat, _ c: NSColor) {
        c.setFill(); NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
    }
    static func line(_ a: CGPoint, _ b: CGPoint, _ c: NSColor, _ w: CGFloat) {
        let p = NSBezierPath(); p.move(to: a); p.line(to: b)
        p.lineWidth = w; p.lineCapStyle = .round
        c.setStroke(); p.stroke()
    }
    static func dot(_ c: CGPoint, _ r: CGFloat) -> NSBezierPath { NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }
    /// Fill with a vertical gradient, outline in ink.
    static func solid(_ p: NSBezierPath, _ top: NSColor, _ bottom: NSColor? = nil, line w: CGFloat = 0.6, edge: NSColor = ink) {
        if let bottom, let g = NSGraphicsContext.current?.cgContext {
            let b = p.bounds
            NSGraphicsContext.saveGraphicsState()
            p.addClip()
            g.drawLinearGradient(gradient([top, bottom], [0, 1]), start: CGPoint(x: 0, y: b.minY), end: CGPoint(x: 0, y: b.maxY), options: [])
            NSGraphicsContext.restoreGraphicsState()
        } else { top.setFill(); p.fill() }
        if w > 0 { edge.setStroke(); p.lineWidth = w; p.lineJoinStyle = .round; p.stroke() }
    }
    static func glow(_ grad: CGGradient, at c: CGPoint, radius: CGFloat, alpha: CGFloat = 1, squash: CGFloat = 1) {
        guard let g = NSGraphicsContext.current?.cgContext, alpha > 0.01 else { return }
        g.saveGState()
        if alpha < 1 { g.setAlpha(alpha) }
        g.translateBy(x: c.x, y: c.y); g.scaleBy(x: 1, y: squash)
        g.drawRadialGradient(grad, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: radius, options: [])
        g.restoreGState()
    }

    @discardableResult
    static func text(_ s: String, font: NSFont, color: NSColor, x: CGFloat, midY: CGFloat, align: CGFloat = 0) -> CGSize {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let size = (s as NSString).size(withAttributes: attrs)
        (s as NSString).draw(at: NSPoint(x: x - size.width * align, y: midY - size.height / 2), withAttributes: attrs)
        return size
    }

    @discardableResult
    static func outlined(_ s: String, font: NSFont, color: NSColor, edge: NSColor, x: CGFloat, midY: CGFloat, align: CGFloat = 0) -> CGSize {
        let size = (s as NSString).size(withAttributes: [.font: font])
        let o = NSPoint(x: x - size.width * align, y: midY - size.height / 2)
        (s as NSString).draw(at: o, withAttributes: [.font: font, .foregroundColor: NSColor.clear, .strokeColor: edge, .strokeWidth: 22])
        (s as NSString).draw(at: o, withAttributes: [.font: font, .foregroundColor: color])
        return size
    }

    static func width(_ s: String, _ f: NSFont) -> CGFloat { (s as NSString).size(withAttributes: [.font: f]).width }

    /// A five-pointed star centred on c, r to its points.
    static func star(_ c: CGPoint, _ r: CGFloat) -> NSBezierPath {
        let p = NSBezierPath()
        for k in 0..<10 {
            let a = -CGFloat.pi / 2 + CGFloat(k) * .pi / 5
            let rr = k % 2 == 0 ? r : r * 0.45
            let q = CGPoint(x: c.x + rr * cos(a), y: c.y + rr * sin(a))
            if k == 0 { p.move(to: q) } else { p.line(to: q) }
        }
        p.close()
        return p
    }

    static func sparkle(_ c: CGPoint, _ r: CGFloat, _ color: NSColor) {
        let p = NSBezierPath()
        p.move(to: CGPoint(x: c.x, y: c.y - r))
        p.curve(to: CGPoint(x: c.x + r, y: c.y), controlPoint1: CGPoint(x: c.x + r * 0.12, y: c.y - r * 0.12), controlPoint2: CGPoint(x: c.x + r * 0.12, y: c.y - r * 0.12))
        p.curve(to: CGPoint(x: c.x, y: c.y + r), controlPoint1: CGPoint(x: c.x + r * 0.12, y: c.y + r * 0.12), controlPoint2: CGPoint(x: c.x + r * 0.12, y: c.y + r * 0.12))
        p.curve(to: CGPoint(x: c.x - r, y: c.y), controlPoint1: CGPoint(x: c.x - r * 0.12, y: c.y + r * 0.12), controlPoint2: CGPoint(x: c.x - r * 0.12, y: c.y + r * 0.12))
        p.curve(to: CGPoint(x: c.x, y: c.y - r), controlPoint1: CGPoint(x: c.x - r * 0.12, y: c.y - r * 0.12), controlPoint2: CGPoint(x: c.x - r * 0.12, y: c.y - r * 0.12))
        color.setFill(); p.fill()
    }

    // MARK: The whole bar

    /// What the view hands over besides the engine.
    struct Extras {
        var hints: Set<ManakishHint> = []
        var carryOn = false
    }

    static func draw(_ e: E, in b: NSRect, backing: CGFloat? = nil, extras: Extras = Extras()) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let L0 = e.layout
        let W = b.width
        let t = e.displayTime
        let scale = tileScale(backing: backing, context: g)
        frameScale = scale
        g.saveGState()
        g.translateBy(x: b.minX, y: b.minY)
        g.clip(to: CGRect(x: 0, y: 0, width: W, height: L.height))

        drawBackground(L0, scale: scale)
        let live = e.phase != .title
        drawFire(L0, t: live ? t : 0, busy: live)
        if live {
            for p in e.pies { if case .oven = p.place { drawPie(e, p, at: t) }; if case .burning = p.place { drawPie(e, p, at: t) } }
        } else {
            drawTitleProps(L0)
        }
        drawOvenLight(L0, t: live ? t : 0)
        drawTickets(e, t: t)
        drawHUD(e, t: t)
        drawMug(e, t: t)
        if live {
            for p in e.pies where p.place == .station || p.place == .rolling { drawPie(e, p, at: t) }
            for p in e.pies { if case .pass = p.place { drawPie(e, p, at: t) } }
        }
        drawBowls(e, t: t, lifted: false)
        drawCat(e, t: t)
        drawCustomers(e, t: t)
        if live {
            for p in e.pies { if case .held = p.place { drawPie(e, p, at: t) } }
            drawBowls(e, t: t, lifted: true)
            for p in e.popups { drawPopup(e, p, t: e.now) }
        }
        switch e.phase {
        case .title: drawTitle(e, width: W)
        case .playing:
            if extras.carryOn { drawCarryOn(W) } else { drawHints(e, extras.hints, t: t) }
        case .over: drawOver(e, width: W)
        }
        GameMenuArt.drawBack(in: NSRect(x: 0, y: 0, width: L.backWidth, height: L.height))
        g.restoreGState()
    }

    // MARK: The picture drawn once: the furn and the street

    struct Tile {
        let image: CGImage
        let scale: CGFloat
        let width: CGFloat
        var pointSize: CGSize { CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale) }
    }

    /// Off: the furn and the street are drawn as vectors every frame, in the same place (the preview compares them).
    static var drawsFromCache = true
    private(set) static var background: Tile?
    static func forgetCache() { background = nil }
    static let maxTileScale: CGFloat = 4

    /// Pixels per point for the picture drawn once: never fewer than the Touch Bar's 2 (its context can report 1x while
    /// the glass is 2x: v1.41.1's Two Cities came out pixelated that way), more if the window or context has more.
    static func tileScale(backing: CGFloat?, context g: CGContext?) -> CGFloat {
        var s: CGFloat = 2
        if let b = backing, b.isFinite { s = max(s, b) }
        if let g {
            let m = g.userSpaceToDeviceSpaceTransform
            s = max(s, hypot(m.a, m.b), hypot(m.c, m.d))
        }
        return ((s - 0.01) * 2).rounded(.up) / 2
    }

    static func makeImage(width w: CGFloat, height h: CGFloat, scale s: CGFloat, _ body: () -> Void) -> CGImage? {
        let pw = Int((w * s).rounded(.up)), ph = Int((h * s).rounded(.up))
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(ph))
        ctx.scaleBy(x: s, y: -s)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        body()
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    // MARK: Pictures of things that change now and then

    /// What a picture shows: up to ten numbers (which thing, and everything about how it looks right now).
    struct SpriteKey: Hashable { var k0 = 0, k1 = 0, k2 = 0, k3 = 0, k4 = 0, k5 = 0, k6 = 0, k7 = 0, k8 = 0, k9 = 0 }

    /// A manousheh, a person in a pose, a ticket, a bowl: drawn once at >= 2 px per pt into a picture and drawn back on
    /// whole pixels while it looks the same. `rect`: its box in points around the point it is drawn at (whole points).
    struct Sprite { let image: CGImage; let scale: CGFloat; let rect: NSRect }

    /// The pictures kept (the least recently used go first), how many were made (for the preview).
    private(set) static var sprites: [SpriteKey: Sprite] = [:]
    private static var spriteUse: [SpriteKey: Int] = [:]
    private static var spriteClock = 0
    private(set) static var spritesMade = 0
    static let spriteLimit = 240
    /// The scale this frame's pictures are made at (set by draw).
    static var frameScale: CGFloat = 2

    static func forgetSprites() { sprites = [:]; spriteUse = [:] }

    /// `x` on the nearest whole pixel at `scale`.
    static func snap(_ x: CGFloat, _ scale: CGFloat) -> CGFloat { (x * scale).rounded() / scale }

    /// Draws what `body` draws around (0, 0), at `anchor`, from a picture kept under `key` (made now if need be). With
    /// the cache off it draws the vectors in exactly the same place.
    static func sprite(_ key: SpriteKey, at anchor: CGPoint, rect r: NSRect, _ body: () -> Void) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let s = frameScale
        let ax = snap(anchor.x, s), ay = snap(anchor.y, s)
        guard drawsFromCache && s <= maxTileScale else {
            g.saveGState()
            g.translateBy(x: ax, y: ay)
            g.clip(to: r)
            body()
            g.restoreGState()
            return
        }
        spriteClock += 1
        var sp = sprites[key]
        if sp == nil || sp!.scale != s {
            if sprites.count >= spriteLimit {
                // forget the older half
                let keep = spriteUse.sorted { $0.value > $1.value }.prefix(spriteLimit / 2).map { $0.key }
                let kept = Set(keep)
                sprites = sprites.filter { kept.contains($0.key) }
                spriteUse = spriteUse.filter { kept.contains($0.key) }
            }
            let pw = Int((r.width * s).rounded(.up)), ph = Int((r.height * s).rounded(.up))
            if let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.translateBy(x: 0, y: CGFloat(ph))
                ctx.scaleBy(x: s, y: -s)
                ctx.translateBy(x: -r.minX, y: -r.minY)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
                body()
                NSGraphicsContext.restoreGraphicsState()
                if let img = ctx.makeImage() { sp = Sprite(image: img, scale: s, rect: r); sprites[key] = sp; spritesMade += 1 }
            }
        }
        spriteUse[key] = spriteClock
        guard let pic = sp else { return }
        g.saveGState()
        g.interpolationQuality = .high
        g.translateBy(x: ax + r.minX, y: ay + r.minY + CGFloat(pic.image.height) / s)
        g.scaleBy(x: 1, y: -1)
        g.draw(pic.image, in: CGRect(x: 0, y: 0, width: CGFloat(pic.image.width) / s, height: CGFloat(pic.image.height) / s))
        g.restoreGState()
    }

    static func drawBackground(_ L0: L, scale: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        if drawsFromCache && scale <= maxTileScale {
            if background == nil || background!.scale != scale || background!.width != L0.width {
                background = makeImage(width: L0.width, height: L.height, scale: scale) { drawBackgroundArt(L0) }
                    .map { Tile(image: $0, scale: scale, width: L0.width) }
            }
            if let t = background {
                g.saveGState()
                g.interpolationQuality = .high
                g.translateBy(x: 0, y: t.pointSize.height)
                g.scaleBy(x: 1, y: -1)
                g.draw(t.image, in: CGRect(origin: .zero, size: t.pointSize))
                g.restoreGState()
                return
            }
        }
        g.saveGState()
        g.clip(to: CGRect(x: 0, y: 0, width: L0.width, height: L.height))
        drawBackgroundArt(L0)
        g.restoreGState()
    }

    static func drawBackgroundArt(_ L0: L) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let W = L0.width
        let inside = L0.street.minX
        // the wall
        g.drawLinearGradient(gradient([wallTop, wallLow], [0, 1]), start: .zero, end: CGPoint(x: 0, y: L.wallBottom), options: [.drawsAfterEndLocation])
        // old plaster: soft patches
        for i in 0..<Int(inside / 9) {
            let x = CGFloat(i) * 9 + hash(i, 3) * 6, y = 2 + hash(i, 4) * 11
            oval(NSRect(x: x, y: y, width: 5 + hash(i, 5) * 6, height: 2 + hash(i, 6) * 2), rgb(0.42, 0.25, 0.16, 0.10 + 0.08 * hash(i, 7)))
        }
        drawBoardFrame(L0)
        drawPlaque(L0)
        drawShelf(L0)
        drawCounter(L0)
        drawTray(L0)
        drawOvenBody(L0)
        drawStreet(L0, from: inside, to: W)
        // the oven's light over the counter, the steady part
        glow(ovenLight, at: CGPoint(x: L0.mouth.midX, y: 24), radius: L0.mouth.width * 0.8, alpha: 0.85, squash: 0.3)
    }

    /// The order board: a chalkboard in a wooden frame, a string across it for the tickets.
    static func drawBoardFrame(_ L0: L) {
        let r = L0.board
        round(r, 1.6, woodDark)
        let inner = r.insetBy(dx: 1.4, dy: 1.3)
        round(inner, 0.8, chalk)
        // chalk dust and an old wiped-out word
        for i in 0..<Int(inner.width / 6) {
            oval(NSRect(x: inner.minX + CGFloat(i) * 6 + hash(i, 11) * 3, y: inner.minY + 1 + hash(i, 12) * (inner.height - 3), width: 4 + hash(i, 13) * 5, height: 1.2),
                 rgb(1, 1, 1, 0.025 + 0.03 * hash(i, 14)))
        }
        NSColor.white.withAlphaComponent(0.85).setStroke()
        let edge = NSBezierPath(roundedRect: r.insetBy(dx: 0.35, dy: 0.35), xRadius: 1.4, yRadius: 1.4)
        woodLight.withAlphaComponent(0.6).setStroke(); edge.lineWidth = 0.5; edge.stroke()
        // the string
        let s = NSBezierPath()
        s.move(to: CGPoint(x: inner.minX + 1, y: inner.minY + 1.4))
        s.curve(to: CGPoint(x: inner.maxX - 1, y: inner.minY + 1.4), controlPoint1: CGPoint(x: inner.midX - 20, y: inner.minY + 2.4),
                controlPoint2: CGPoint(x: inner.midX + 20, y: inner.minY + 2.4))
        s.lineWidth = 0.4; rgb(0.85, 0.78, 0.62, 0.7).setStroke(); s.stroke()
        // a chalk cedar in the corner, under the tickets
        let c = CGPoint(x: inner.maxX - 5, y: inner.maxY - 2)
        let tree = NSBezierPath()
        tree.move(to: CGPoint(x: c.x, y: c.y - 6))
        tree.line(to: CGPoint(x: c.x + 3.2, y: c.y - 1)); tree.line(to: CGPoint(x: c.x - 3.2, y: c.y - 1)); tree.close()
        NSColor.white.withAlphaComponent(0.10).setFill(); tree.fill()
    }

    /// The plaque for the stars and the mistakes, over the slab.
    static func drawPlaque(_ L0: L) {
        let r = L0.hud
        let p = NSBezierPath(roundedRect: r, xRadius: 2.2, yRadius: 2.2)
        solid(p, woodLight, wood, line: 0.6)
        round(r.insetBy(dx: 1.5, dy: 1.4), 1.4, rgb(0.24, 0.13, 0.07, 0.88))
        // two little nails
        for x in [r.minX + 2.2, r.maxX - 2.2] { oval(NSRect(x: x - 0.6, y: r.midY - 0.6, width: 1.2, height: 1.2), rgb(0.85, 0.72, 0.45)) }
    }

    /// The shelf over the pass: the sign (فرن لولو), jars of za'atar and olives, a bottle of oil. The mug stands at its
    /// left end (drawn live).
    static func drawShelf(_ L0: L) {
        let r = L0.shelf
        let plankY: CGFloat = 13.3
        // brackets
        for x in [r.minX + 6, r.maxX - 6] {
            let b = NSBezierPath()
            b.move(to: CGPoint(x: x, y: plankY + 1.2)); b.line(to: CGPoint(x: x, y: plankY + 3.6)); b.line(to: CGPoint(x: x + 2.4, y: plankY + 1.2)); b.close()
            woodDark.setFill(); b.fill()
        }
        let plank = NSBezierPath(roundedRect: NSRect(x: r.minX, y: plankY, width: r.width, height: 1.4), xRadius: 0.4, yRadius: 0.4)
        solid(plank, woodLight, wood, line: 0.45)
        // the sign: a painted board with the name, a little cedar
        let signW = min(64, r.width - 34)
        let sign = NSRect(x: r.minX + 24, y: 1.6, width: signW, height: 9.2)
        let sp = NSBezierPath(roundedRect: sign, xRadius: 1.6, yRadius: 1.6)
        solid(sp, rgb(0.13, 0.42, 0.40), rgb(0.08, 0.30, 0.30), line: 0.55)
        let name = "فرن لولو"
        let f = NSFont.systemFont(ofSize: 7.2, weight: .bold)
        let nw = width(name, f)
        let cedarW: CGFloat = signW > 50 ? 8 : 0
        text(name, font: f, color: rgb(1.0, 0.92, 0.70), x: sign.midX - cedarW / 2, midY: sign.midY - 0.2, align: 0.5)
        if cedarW > 0 { drawCedar(at: CGPoint(x: sign.midX + nw / 2 + 1.8, y: sign.maxY - 1.8), h: 5.6) }
        // jars and a bottle along the rest of the shelf
        var x = sign.maxX + 4
        let items: [(CGFloat, (CGFloat) -> Void)] = [
            (9, { x in drawJar(at: CGPoint(x: x + 3.5, y: plankY), fill: toppingColors(.zaatar).wash, w: 6.5, h: 7.5) }),
            (7, { x in drawBottle(at: CGPoint(x: x + 2.5, y: plankY)) }),
            (9, { x in drawJar(at: CGPoint(x: x + 3.5, y: plankY), fill: rgb(0.90, 0.40, 0.55), w: 6, h: 6.6, olives: false) }),     // pink pickled turnips
            (12, { x in drawBasil(at: CGPoint(x: x + 5, y: plankY)) }),
            (9, { x in drawJar(at: CGPoint(x: x + 3.5, y: plankY), fill: rgb(0.36, 0.40, 0.18), w: 6, h: 6.2, olives: true) }),
            (15, { x in drawFlag(at: CGPoint(x: x + 1, y: plankY)) }),
            (14, { x in drawRadio(at: CGPoint(x: x + 1, y: plankY)) }),
            (7, { x in drawBottle(at: CGPoint(x: x + 2.5, y: plankY)) }),
        ]
        for (w, draw) in items where x + w < r.maxX - 1 { draw(x); x += w + 2 }
    }

    static func drawCedar(at c: CGPoint, h: CGFloat) {
        // the flag's cedar: tiers of branches and a trunk
        let green = rgb(0.30, 0.72, 0.36)
        for (i, (w, y)) in [(0.32, 0.12), (0.52, 0.42), (0.74, 0.72)].enumerated() {
            let p = NSBezierPath()
            let yy = c.y - h + CGFloat(y) * h
            p.move(to: CGPoint(x: c.x, y: yy - 0.8 - CGFloat(i) * 0.1))
            p.line(to: CGPoint(x: c.x + CGFloat(w) * h * 0.55, y: yy + 1.1))
            p.line(to: CGPoint(x: c.x - CGFloat(w) * h * 0.55, y: yy + 1.1))
            p.close()
            green.setFill(); p.fill()
        }
        fill(NSRect(x: c.x - 0.35, y: c.y - 0.5, width: 0.7, height: 1.0), rgb(0.55, 0.35, 0.2))
    }

    static func drawJar(at base: CGPoint, fill c: NSColor, w: CGFloat, h: CGFloat, olives: Bool = false) {
        let body = NSRect(x: base.x - w / 2, y: base.y - h, width: w, height: h)
        let p = NSBezierPath(roundedRect: body, xRadius: 1.4, yRadius: 1.4)
        solid(p, c, c.blended(withFraction: 0.35, of: .black) ?? c, line: 0.45)
        if olives {
            for i in 0..<3 { oval(NSRect(x: body.minX + 0.8 + CGFloat(i) * 1.6, y: body.minY + 2 + CGFloat(i % 2) * 1.6, width: 1.6, height: 1.3), rgb(0.20, 0.26, 0.10)) }
        }
        NSColor.white.withAlphaComponent(0.3).setFill()
        NSRect(x: body.minX + 0.8, y: body.minY + 1, width: 0.7, height: h - 2).fill()
        let lid = NSBezierPath(roundedRect: NSRect(x: body.minX - 0.3, y: body.minY - 1.4, width: w + 0.6, height: 1.6), xRadius: 0.5, yRadius: 0.5)
        solid(lid, rgb(0.85, 0.20, 0.18), rgb(0.62, 0.12, 0.10), line: 0.4)
    }

    static func drawBasil(at base: CGPoint) {
        let pot = NSBezierPath()
        pot.move(to: CGPoint(x: base.x - 3, y: base.y - 4)); pot.line(to: CGPoint(x: base.x + 3, y: base.y - 4)); pot.line(to: CGPoint(x: base.x + 2.2, y: base.y)); pot.line(to: CGPoint(x: base.x - 2.2, y: base.y)); pot.close()
        solid(pot, clay, clayDark, line: 0.4)
        for (dx, dy, r) in [(-2.4, -5.6, 1.7), (0, -7.0, 1.9), (2.4, -5.8, 1.7), (-1.2, -8.4, 1.4), (1.4, -8.8, 1.3)] as [(CGFloat, CGFloat, CGFloat)] {
            solid(dot(CGPoint(x: base.x + dx, y: base.y + dy), r), rgb(0.36, 0.68, 0.32), rgb(0.22, 0.50, 0.22), line: 0.3)
        }
    }

    /// A little Lebanese flag on a stand: red, white with the cedar, red.
    static func drawFlag(at base: CGPoint) {
        fill(NSRect(x: base.x + 0.4, y: base.y - 10.6, width: 0.6, height: 10.6), rgb(0.75, 0.62, 0.40))
        let f = NSRect(x: base.x + 1.0, y: base.y - 10.4, width: 12, height: 7.6)
        fill(f, rgb(0.86, 0.12, 0.16))
        fill(NSRect(x: f.minX, y: f.minY + 1.9, width: f.width, height: 3.8), .white)
        drawCedar(at: CGPoint(x: f.midX, y: f.minY + 5.4), h: 3.4)
        ink.withAlphaComponent(0.5).setStroke(); let r = NSBezierPath(rect: f); r.lineWidth = 0.3; r.stroke()
    }

    /// An old transistor radio (Fairuz in the morning).
    static func drawRadio(at base: CGPoint) {
        let body = NSBezierPath(roundedRect: NSRect(x: base.x, y: base.y - 6.6, width: 13, height: 6.6), xRadius: 1.4, yRadius: 1.4)
        solid(body, rgb(0.70, 0.30, 0.22), rgb(0.52, 0.20, 0.14), line: 0.45)
        let grille = NSRect(x: base.x + 1.4, y: base.y - 5.4, width: 6, height: 4.2)
        round(grille, 0.8, rgb(0.92, 0.86, 0.72))
        for k in 0..<4 { fill(NSRect(x: grille.minX + 0.6, y: grille.minY + 0.6 + CGFloat(k) * 0.9, width: grille.width - 1.2, height: 0.35), rgb(0.55, 0.45, 0.35)) }
        solid(dot(CGPoint(x: base.x + 10.3, y: base.y - 3.3), 1.3), rgb(0.95, 0.85, 0.55), line: 0.35)
        line(CGPoint(x: base.x + 11.5, y: base.y - 6.6), CGPoint(x: base.x + 14.5, y: base.y - 11), rgb(0.6, 0.6, 0.62), 0.4)
    }

    static func drawBottle(at base: CGPoint) {
        let p = NSBezierPath()
        p.move(to: CGPoint(x: base.x - 1.9, y: base.y))
        p.line(to: CGPoint(x: base.x - 1.9, y: base.y - 5.5))
        p.curve(to: CGPoint(x: base.x - 0.6, y: base.y - 7.6), controlPoint1: CGPoint(x: base.x - 1.9, y: base.y - 6.6), controlPoint2: CGPoint(x: base.x - 0.6, y: base.y - 6.8))
        p.line(to: CGPoint(x: base.x - 0.6, y: base.y - 9.4)); p.line(to: CGPoint(x: base.x + 0.6, y: base.y - 9.4)); p.line(to: CGPoint(x: base.x + 0.6, y: base.y - 7.6))
        p.curve(to: CGPoint(x: base.x + 1.9, y: base.y - 5.5), controlPoint1: CGPoint(x: base.x + 0.6, y: base.y - 6.8), controlPoint2: CGPoint(x: base.x + 1.9, y: base.y - 6.6))
        p.line(to: CGPoint(x: base.x + 1.9, y: base.y)); p.close()
        solid(p, rgb(0.78, 0.74, 0.22, 0.95), rgb(0.50, 0.50, 0.10), line: 0.4)
        fill(NSRect(x: base.x - 1.9, y: base.y - 4.2, width: 3.8, height: 1.8), paper)
    }

    /// The worktop, the marble slab, the pass and the tiled counter front.
    static func drawCounter(_ L0: L) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let x1 = L0.street.minX
        let top = NSRect(x: 0, y: L.wallBottom, width: x1, height: L.counterFront - L.wallBottom)
        g.saveGState()
        g.clip(to: top)
        g.drawLinearGradient(gradient([rgb(0.40, 0.24, 0.14), rgb(0.56, 0.35, 0.20)], [0, 1]), start: CGPoint(x: 0, y: top.minY), end: CGPoint(x: 0, y: top.maxY), options: [])
        // grain
        for i in 0..<9 {
            let y = top.minY + 0.8 + CGFloat(i) * 1.15
            let p = NSBezierPath()
            p.move(to: CGPoint(x: 0, y: y))
            var x: CGFloat = 0
            while x < x1 { x += 14; p.line(to: CGPoint(x: x, y: y + (hash(i, Int(x)) - 0.5) * 0.5)) }
            p.lineWidth = 0.3; rgb(0.25, 0.14, 0.07, 0.35).setStroke(); p.stroke()
        }
        g.restoreGState()
        // the shadow of the wall on the worktop, its front edge
        fill(NSRect(x: 0, y: L.wallBottom, width: x1, height: 0.7), rgb(0.1, 0.05, 0.03, 0.5))
        fill(NSRect(x: 0, y: L.counterFront - 0.6, width: x1, height: 0.6), woodLight)
        // the counter front: a row of Lebanese cement tiles over a dark skirting
        let fy = L.counterFront
        fill(NSRect(x: 0, y: fy, width: x1, height: L.height - fy), rgb(0.20, 0.12, 0.08))
        let ts: CGFloat = 3.2
        var i = 0
        var x: CGFloat = 0
        while x < x1 {
            let r = NSRect(x: x + 0.15, y: fy + 0.25, width: ts - 0.3, height: ts - 0.3)
            fill(r, i % 2 == 0 ? rgb(0.78, 0.70, 0.56) : rgb(0.72, 0.64, 0.50))
            let c = CGPoint(x: r.midX, y: r.midY)
            let d = NSBezierPath()
            d.move(to: CGPoint(x: c.x, y: r.minY)); d.line(to: CGPoint(x: r.maxX, y: c.y)); d.line(to: CGPoint(x: c.x, y: r.maxY)); d.line(to: CGPoint(x: r.minX, y: c.y)); d.close()
            (i % 2 == 0 ? rgb(0.16, 0.44, 0.46) : rgb(0.62, 0.26, 0.17)).setFill(); d.fill()
            oval(NSRect(x: c.x - 0.45, y: c.y - 0.45, width: 0.9, height: 0.9), rgb(0.90, 0.84, 0.70))
            x += ts; i += 1
        }
        fill(NSRect(x: 0, y: fy + ts + 0.2, width: x1, height: L.height - fy - ts), rgb(0.16, 0.09, 0.06))
        fill(NSRect(x: 0, y: fy, width: x1, height: 0.35), rgb(0.1, 0.05, 0.03, 0.6))

        // the marble slab, floured
        let st = L0.station
        let sp = NSBezierPath(roundedRect: st, xRadius: 1.8, yRadius: 1.8)
        fill(NSRect(x: st.minX + 0.6, y: st.maxY - 0.2, width: st.width - 1.2, height: 0.9), rgb(0.1, 0.05, 0.03, 0.45))
        solid(sp, marbleTop, marbleLow, line: 0.55)
        marble(st, seed: 3)
        for k in 0..<22 {
            let fx = st.minX + 4 + hash(k, 31) * (st.width - 8), fy2 = st.minY + 1.5 + hash(k, 32) * (st.height - 3)
            oval(NSRect(x: fx, y: fy2, width: 0.9 + hash(k, 33) * 1.6, height: 0.6), rgb(1, 1, 1, 0.35))
        }
        // the pass: marble, with brown paper waiting at each place
        let ps = L0.pass
        let pp = NSBezierPath(roundedRect: ps, xRadius: 1.8, yRadius: 1.8)
        fill(NSRect(x: ps.minX + 0.6, y: ps.maxY - 0.2, width: ps.width - 1.2, height: 0.9), rgb(0.1, 0.05, 0.03, 0.45))
        solid(pp, rgb(0.80, 0.79, 0.77), rgb(0.66, 0.65, 0.65), line: 0.55)
        marble(ps, seed: 9)
        // a stack of brown paper at its far end
        let stackW: CGFloat = 9
        for k in 0..<3 {
            let r = NSRect(x: ps.maxX - stackW - 2.5 + CGFloat(k) * 0.4, y: ps.minY + 1.6 + CGFloat(2 - k) * 0.7, width: stackW, height: 5.5)
            solid(NSBezierPath(rect: r), rgb(0.82, 0.66, 0.45), kraft, line: 0.3, edge: rgb(0.45, 0.32, 0.18, 0.8))
        }
    }

    private static func marble(_ r: NSRect, seed: Int) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        NSBezierPath(roundedRect: r, xRadius: 1.8, yRadius: 1.8).addClip()
        for k in 0..<Int(r.width / 14) + 1 {
            let x0 = r.minX + CGFloat(k) * 14 + hash(seed, k) * 8
            let p = NSBezierPath()
            p.move(to: CGPoint(x: x0, y: r.minY))
            p.curve(to: CGPoint(x: x0 + 9, y: r.maxY), controlPoint1: CGPoint(x: x0 + 6, y: r.minY + 3), controlPoint2: CGPoint(x: x0 + 1, y: r.maxY - 3))
            p.lineWidth = 0.35; rgb(1, 1, 1, 0.35).setStroke(); p.stroke()
        }
        fill(NSRect(x: r.minX, y: r.minY, width: r.width, height: 0.9), rgb(1, 1, 1, 0.25))
        g.restoreGState()
    }

    /// The dough box: a wooden tray of proving balls, a cloth over the back of it.
    static func drawTray(_ L0: L) {
        let r = L0.tray
        fill(NSRect(x: r.minX + 0.6, y: r.maxY - 0.2, width: r.width - 1.2, height: 0.9), rgb(0.1, 0.05, 0.03, 0.45))
        let box = NSBezierPath(roundedRect: r, xRadius: 1.2, yRadius: 1.2)
        solid(box, woodLight, wood, line: 0.55)
        round(r.insetBy(dx: 1.1, dy: 1.0), 0.8, rgb(0.86, 0.80, 0.68))     // floured inside
        // the cloth, folded back over the box's far edge
        let cloth = NSBezierPath()
        cloth.move(to: CGPoint(x: r.minX - 0.6, y: r.minY - 1.0))
        cloth.line(to: CGPoint(x: r.maxX + 0.6, y: r.minY - 1.0))
        cloth.line(to: CGPoint(x: r.maxX + 0.4, y: r.minY + 1.4))
        var x = r.maxX
        var k = 0
        while x > r.minX { let nx = max(r.minX - 0.4, x - 5); cloth.curve(to: CGPoint(x: nx, y: r.minY + 1.4), controlPoint1: CGPoint(x: x - 1.5, y: r.minY + 2.6 + CGFloat(k % 2) * 0.3), controlPoint2: CGPoint(x: nx + 1.5, y: r.minY + 2.6)); x = nx; k += 1 }
        cloth.close()
        solid(cloth, rgb(0.95, 0.93, 0.88), rgb(0.82, 0.80, 0.76), line: 0.45)
        fill(NSRect(x: r.minX - 0.4, y: r.minY - 0.1, width: r.width + 0.8, height: 0.45), rgb(0.80, 0.20, 0.18, 0.85))
        // the proving balls
        let n = max(2, Int((r.width - 3) / 8.5))
        let step = (r.width - 3) / CGFloat(n)
        for i in 0..<n {
            let c = CGPoint(x: r.minX + 1.5 + step * (CGFloat(i) + 0.5), y: r.midY + 1.2)
            drawBall(at: c, w: min(8.4, step + 0.4), h: 5.8, seed: i)
        }
    }

    static func drawBall(at c: CGPoint, w: CGFloat, h: CGFloat, seed: Int) {
        let p = NSBezierPath(ovalIn: NSRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h))
        solid(p, rgb(0.99, 0.95, 0.86), rgb(0.90, 0.82, 0.66), line: 0.5)
        oval(NSRect(x: c.x - w * 0.28, y: c.y - h * 0.36, width: w * 0.32, height: h * 0.22), rgb(1, 1, 1, 0.6))
    }

    // MARK: The oven

    /// The domed front: white-washed, a ring of bricks round a wide low mouth, soot over it, the floor inside.
    static func archPath(_ m: NSRect, inset d: CGFloat = 0) -> NSBezierPath {
        let p = NSBezierPath()
        let sideTop: CGFloat = archSide - d * 0.3
        p.move(to: CGPoint(x: m.minX - d, y: m.maxY))
        p.line(to: CGPoint(x: m.minX - d, y: sideTop))
        p.curve(to: CGPoint(x: m.maxX + d, y: sideTop), controlPoint1: CGPoint(x: m.minX + m.width * 0.16, y: archApex - d - 2.0),
                controlPoint2: CGPoint(x: m.maxX - m.width * 0.16, y: archApex - d - 2.0))
        p.line(to: CGPoint(x: m.maxX + d, y: m.maxY))
        p.close()
        return p
    }

    /// The mouth's sides rise to here, its arch to about here.
    static let archSide: CGFloat = 14.4
    static let archApex: CGFloat = 9.6

    static func domePath(_ o: NSRect) -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: CGPoint(x: o.minX, y: L.height))
        p.line(to: CGPoint(x: o.minX, y: 10.5))
        p.curve(to: CGPoint(x: o.midX, y: 0.4), controlPoint1: CGPoint(x: o.minX, y: 3.4), controlPoint2: CGPoint(x: o.minX + o.width * 0.22, y: 0.4))
        p.curve(to: CGPoint(x: o.maxX, y: 10.5), controlPoint1: CGPoint(x: o.maxX - o.width * 0.22, y: 0.4), controlPoint2: CGPoint(x: o.maxX, y: 3.4))
        p.line(to: CGPoint(x: o.maxX, y: L.height))
        p.close()
        return p
    }

    static func drawOvenBody(_ L0: L) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let o = L0.oven, m = L0.mouth
        // its glow already warms the wall either side
        glow(fireGlow, at: CGPoint(x: o.midX, y: 14), radius: o.width * 0.75, alpha: 0.35, squash: 0.45)
        let dome = domePath(o)
        solid(dome, plaster, plasterLow, line: 0.7)
        // stones in the white-wash
        g.saveGState()
        dome.addClip()
        for k in 0..<Int(o.width / 5) {
            let x = o.minX + CGFloat(k) * 5 + hash(k, 51) * 3
            let y = 1.5 + hash(k, 52) * 24
            let r = NSBezierPath(roundedRect: NSRect(x: x, y: y, width: 3 + hash(k, 53) * 3, height: 1.8 + hash(k, 54) * 1.2), xRadius: 0.8, yRadius: 0.8)
            r.lineWidth = 0.3; rgb(0.55, 0.46, 0.36, 0.35).setStroke(); r.stroke()
        }
        // soot over the mouth
        glow(gradient([rgb(0.12, 0.07, 0.05, 0.75), rgb(0.12, 0.07, 0.05, 0)], [0, 1]), at: CGPoint(x: m.midX, y: archApex - 1), radius: m.width * 0.5, squash: 0.2)
        g.restoreGState()
        // the brick ring
        let ring = archPath(m, inset: 2.4)
        solid(ring, brick, brickDark, line: 0.55)
        // mortar between the bricks, along the arch
        let steps = Int(m.width / 4.2)
        for k in 0...steps {
            let u = CGFloat(k) / CGFloat(steps)
            let x = m.minX + u * m.width
            let yIn = archY(m, x: x), yOut = archY(m, x: x, inset: 2.4)
            line(CGPoint(x: x, y: yIn), CGPoint(x: x + (u - 0.5) * 0.8, y: yOut), rgb(0.85, 0.72, 0.58, 0.55), 0.35)
        }
        for s in [m.minX - 1.2, m.maxX + 1.2] {
            var y: CGFloat = archSide + 1.2
            while y < m.maxY - 1 { line(CGPoint(x: s - 1.2, y: y), CGPoint(x: s + 1.2, y: y), rgb(0.85, 0.72, 0.58, 0.55), 0.35); y += 2.6 }
        }
        // inside: dark at the top, the floor glowing at the back
        let mouth = archPath(m)
        g.saveGState()
        mouth.addClip()
        g.drawLinearGradient(gradient([rgb(0.05, 0.02, 0.02), rgb(0.16, 0.06, 0.03), rgb(0.30, 0.12, 0.05)], [0, 0.55, 1]),
                             start: CGPoint(x: 0, y: archApex - 2), end: CGPoint(x: 0, y: m.maxY), options: [])
        // the floor: hot stone
        let floorTop: CGFloat = 16.8
        g.drawLinearGradient(gradient([rgb(0.42, 0.18, 0.07), rgb(0.30, 0.13, 0.06)], [0, 1]), start: CGPoint(x: 0, y: floorTop), end: CGPoint(x: 0, y: m.maxY), options: [])
        fill(NSRect(x: m.minX, y: floorTop - 0.5, width: m.width, height: 0.6), rgb(0.55, 0.25, 0.10, 0.8))
        for k in 0..<Int(m.width / 7) {
            let x = m.minX + CGFloat(k) * 7 + hash(k, 61) * 3
            line(CGPoint(x: x, y: floorTop + 0.5), CGPoint(x: x - 2.5, y: m.maxY), rgb(0.18, 0.07, 0.03, 0.35), 0.3)
        }
        g.restoreGState()
        ink.setStroke(); mouth.lineWidth = 0.6; mouth.stroke()
        // the sill
        let sill = NSBezierPath(roundedRect: NSRect(x: m.minX - 3, y: m.maxY - 0.2, width: m.width + 6, height: 1.6), xRadius: 0.6, yRadius: 0.6)
        solid(sill, rgb(0.76, 0.68, 0.58), rgb(0.58, 0.50, 0.42), line: 0.45)
        // the base under the oven: stone, with the ash door
        let base = NSRect(x: o.minX, y: L.counterFront + 1.0, width: o.width, height: L.height - L.counterFront - 1)
        fill(base, rgb(0.46, 0.38, 0.32))
        for k in 0..<Int(o.width / 6) { fill(NSRect(x: o.minX + CGFloat(k) * 6 + (k % 2 == 0 ? 0 : 3), y: base.minY + 1.4, width: 0.35, height: 1.4), rgb(0.3, 0.24, 0.2)) }
        fill(NSRect(x: o.minX, y: base.minY + 1.4, width: o.width, height: 0.3), rgb(0.3, 0.24, 0.2))
        let door = NSBezierPath(roundedRect: NSRect(x: o.midX - 7, y: base.minY + 0.6, width: 14, height: base.height), xRadius: 2, yRadius: 2)
        solid(door, rgb(0.16, 0.12, 0.11), rgb(0.10, 0.07, 0.06), line: 0.4)
        // the blue eye that keeps it from harm, on the keystone
        // a band of blue tiles round the dome, over the bricks
        g.saveGState()
        dome.addClip()
        let band = archPath(m, inset: 4.6)
        band.lineWidth = 1.6
        rgb(0.16, 0.42, 0.52, 0.85).setStroke(); band.stroke()
        let dots = archPath(m, inset: 4.6)
        dots.lineWidth = 0.7
        dots.setLineDash([0.8, 2.2], count: 2, phase: 0)
        rgb(0.95, 0.88, 0.70, 0.9).setStroke(); dots.stroke()
        g.restoreGState()
        let eye = CGPoint(x: o.midX, y: 3.4)
        solid(dot(eye, 1.6), rgb(0.16, 0.38, 0.90), line: 0.4)
        oval(NSRect(x: eye.x - 0.95, y: eye.y - 0.95, width: 1.9, height: 1.9), .white)
        oval(NSRect(x: eye.x - 0.6, y: eye.y - 0.6, width: 1.2, height: 1.2), rgb(0.45, 0.75, 1.0))
        oval(NSRect(x: eye.x - 0.32, y: eye.y - 0.32, width: 0.64, height: 0.64), rgb(0.05, 0.05, 0.15))
    }

    /// The mouth's top edge at x (the inside of the arch; `inset` further out).
    static func archY(_ m: NSRect, x: CGFloat, inset d: CGFloat = 0) -> CGFloat {
        // the same cubic as archPath, solved for x along it (close enough with a parameter search)
        let p0 = CGPoint(x: m.minX - d, y: archSide - d * 0.3), p3 = CGPoint(x: m.maxX + d, y: archSide - d * 0.3)
        let p1 = CGPoint(x: m.minX + m.width * 0.16, y: archApex - d - 2.0), p2 = CGPoint(x: m.maxX - m.width * 0.16, y: archApex - d - 2.0)
        var lo: CGFloat = 0, hi: CGFloat = 1
        func bx(_ u: CGFloat) -> CGFloat { let v = 1 - u; return v * v * v * p0.x + 3 * v * v * u * p1.x + 3 * v * u * u * p2.x + u * u * u * p3.x }
        for _ in 0..<18 { let mid = (lo + hi) / 2; if bx(mid) < x { lo = mid } else { hi = mid } }
        let u = (lo + hi) / 2, v = 1 - u
        return v * v * v * p0.y + 3 * v * v * u * p1.y + 3 * v * u * u * p2.y + u * u * u * p3.y
    }

    /// The fire at the back of the oven: a bed of embers and flames licking up behind the manakish. It moves only while
    /// a day is on (the title screen holds still).
    static func drawFire(_ L0: L, t: Double, busy: Bool) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let m = L0.mouth
        g.saveGState()
        archPath(m).addClip()
        let n = max(8, Int(m.width / 5.5))
        let flick = CGFloat(0.85 + 0.15 * sin(t * 9.1) * sin(t * 5.3 + 1))
        let piles = fireplaces(m)
        for c in piles { glow(fireGlow, at: CGPoint(x: c, y: 14.5), radius: 34, alpha: 0.9 * flick, squash: 0.4) }
        // the logs
        for (i, c) in piles.enumerated() {
            for k in 0..<3 {
                let lx = c - 7 + CGFloat(k) * 4.5, ly = 15.6 - CGFloat(k % 2) * 0.9
                let log = NSBezierPath(roundedRect: NSRect(x: lx - 4, y: ly - 0.9, width: 8, height: 1.8), xRadius: 0.9, yRadius: 0.9)
                var tr = AffineTransform(translationByX: lx, byY: ly); tr.rotate(byDegrees: (k == 1 ? -12 : 10) + CGFloat(i) * 4); tr.translate(x: -lx, y: -ly)
                log.transform(using: tr)
                solid(log, rgb(0.30, 0.16, 0.08), rgb(0.16, 0.08, 0.04), line: 0.35, edge: rgb(0.05, 0.02, 0.01, 0.9))
            }
        }
        let layers = [CGMutablePath(), CGMutablePath(), CGMutablePath()]
        for k in 0..<n {
            let x = m.minX + (CGFloat(k) + 0.5) * m.width / CGFloat(n) + (hash(k, 71) - 0.5) * 3
            let near = piles.map { exp(-pow(($0 - x) / 16, 2)) }.max() ?? 0
            guard near > 0.08 || k % 3 == 0 else { continue }
            let ph = Double(hash(k, 72)) * 6.28
            let tall = (1.2 + 6.4 * near + 1.6 * hash(k, 73)) * CGFloat(0.78 + 0.22 * sin(t * (6 + Double(k % 4)) + ph)) * flick
            let lean = CGFloat(sin(t * 3.7 + ph)) * 0.9
            let base: CGFloat = 16.9
            let w = 1.6 + 1.4 * hash(k, 74) + 1.2 * near
            for (j, scale) in ([1.0, 0.68, 0.38] as [CGFloat]).enumerated() {
                let h = tall * scale, ww = w * scale
                let f = layers[j]
                f.move(to: CGPoint(x: x - ww, y: base))
                f.addCurve(to: CGPoint(x: x + lean * scale, y: base - h), control1: CGPoint(x: x - ww, y: base - h * 0.5), control2: CGPoint(x: x - ww * 0.2 + lean, y: base - h * 0.75))
                f.addCurve(to: CGPoint(x: x + ww, y: base), control1: CGPoint(x: x + ww * 0.3 + lean, y: base - h * 0.7), control2: CGPoint(x: x + ww, y: base - h * 0.45))
                f.closeSubpath()
            }
        }
        guard let cg = NSGraphicsContext.current?.cgContext else { g.restoreGState(); return }
        for (j, color) in [fireOuter, fireMid, fireCore].enumerated() {
            cg.addPath(layers[j]); cg.setFillColor(color.withAlphaComponent(0.92).cgColor); cg.fillPath()
        }
        // the ember bed: one strip, a few brighter coals
        let bed = CGMutablePath()
        for k in 0..<n {
            let x = m.minX + (CGFloat(k) + 0.5) * m.width / CGFloat(n)
            let a = 0.55 + 0.45 * CGFloat(sin(t * 4 + Double(k) * 1.7))
            if a > 0.6 { bed.addEllipse(in: CGRect(x: x - 1.6, y: 15.9, width: 3.2, height: 1.5)) }
        }
        fill(NSRect(x: m.minX, y: 16.1, width: m.width, height: 1.0), rgb(0.95, 0.38, 0.10, 0.75))
        cg.addPath(bed); cg.setFillColor(rgb(1, 0.62, 0.18, 0.9).cgColor); cg.fillPath()
        g.restoreGState()
    }

    /// Where the two piles of burning wood are, at the back of the oven.
    static func fireplaces(_ m: NSRect) -> [CGFloat] { [m.minX + m.width * 0.28, m.minX + m.width * 0.74] }

    /// The fire's light spilling out over the sill and the counter.
    static func drawOvenLight(_ L0: L, t: Double) {
        // the light's steady part is in the furn's picture; only a flicker on the sill is live
        let m = L0.mouth
        let flick = CGFloat(0.5 + 0.5 * sin(t * 7.3) * sin(t * 4.1 + 2))
        fill(NSRect(x: m.minX - 3, y: m.maxY - 0.2, width: m.width + 6, height: 1.6), rgb(1, 0.6, 0.25, 0.10 * flick))
    }

    static let ovenLight = gradient([rgb(1, 0.6, 0.2, 0.22), rgb(1, 0.5, 0.15, 0)], [0, 1])

    // MARK: The street

    static func drawStreet(_ L0: L, from x0: CGFloat, to x1: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext, x1 > x0 else { return }
        let r = NSRect(x: x0, y: 0, width: x1 - x0, height: L.height)
        g.saveGState()
        g.clip(to: r)
        // a Beirut morning
        g.drawLinearGradient(gradient([rgb(0.36, 0.50, 0.80), rgb(0.66, 0.70, 0.86), rgb(0.98, 0.80, 0.64)], [0, 0.55, 1]),
                             start: .zero, end: CGPoint(x: 0, y: 20), options: [.drawsAfterEndLocation])
        oval(NSRect(x: x1 - 40, y: 5, width: 9, height: 9), rgb(1.0, 0.93, 0.72, 0.9))       // the sun over the sea, behind it all
        glow(goldGlow, at: CGPoint(x: x1 - 35.5, y: 9.5), radius: 16, alpha: 0.35)
        // buildings: stone, balconies, shutters, water tanks; a red-roofed house with three arches
        var x = x0 - 6
        var k = 0
        while x < x1 {
            let w = 24 + hash(k, 81) * 22
            let top = 3 + hash(k, 82) * 8
            drawBuilding(NSRect(x: x, y: top, width: w, height: 24 - top), seed: k, arches: k % 4 == 2)
            x += w + 1
            k += 1
        }
        // wires, sagging from pole to pole
        for (i, y) in ([4.6, 6.4] as [CGFloat]).enumerated() {
            let p = NSBezierPath()
            p.move(to: CGPoint(x: x0, y: y))
            var xx = x0
            while xx < x1 { let nx = xx + 46; p.curve(to: CGPoint(x: nx, y: y + CGFloat(i)), controlPoint1: CGPoint(x: xx + 15, y: y + 4), controlPoint2: CGPoint(x: nx - 15, y: y + 4)); xx = nx }
            p.lineWidth = 0.35; rgb(0.12, 0.10, 0.12, 0.8).setStroke(); p.stroke()
        }
        // the pavement
        let pv = NSRect(x: x0, y: 23.4, width: x1 - x0, height: L.height - 23.4)
        g.drawLinearGradient(gradient([rgb(0.60, 0.56, 0.52), rgb(0.70, 0.66, 0.60)], [0, 1]), start: CGPoint(x: 0, y: pv.minY), end: CGPoint(x: 0, y: pv.maxY), options: [])
        var px = x0
        var j = 0
        while px < x1 { line(CGPoint(x: px, y: pv.minY + 0.5), CGPoint(x: px - 3, y: pv.maxY), rgb(0.45, 0.42, 0.40, 0.6), 0.3); px += 9; j += 1 }
        line(CGPoint(x: x0, y: 26.4), CGPoint(x: x1, y: 26.4), rgb(0.45, 0.42, 0.40, 0.5), 0.3)
        fill(NSRect(x: x0, y: pv.minY, width: x1 - x0, height: 0.5), rgb(0.35, 0.32, 0.32, 0.7))
        // a street lamp, a ficus in a pot and a parked scooter, where there is room past the queue
        let free0 = (L0.queue.last ?? x0) + 18
        if x1 - free0 > 52 { drawFicus(at: CGPoint(x: free0 + 22, y: 29.4)) }
        if x1 - free0 > 80 { drawVespa(at: CGPoint(x: x1 - 16, y: 29.2)) }
        g.restoreGState()
        // the awning over the shop front, and the stone pillar at the corner of the furn
        let ax1 = min(x1, x0 + 48)
        let aw = NSRect(x: x0, y: 0, width: ax1 - x0, height: 3.4)
        var sx = x0
        var s = 0
        while sx < ax1 { fill(NSRect(x: sx, y: 0, width: min(4, ax1 - sx), height: aw.height), s % 2 == 0 ? rgb(0.80, 0.18, 0.18) : rgb(0.95, 0.92, 0.88)); sx += 4; s += 1 }
        let scallop = NSBezierPath()
        sx = x0
        while sx + 4 <= ax1 + 0.01 { scallop.appendOval(in: NSRect(x: sx, y: aw.maxY - 2, width: 4, height: 4)); sx += 4 }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: x0, y: aw.maxY - 0.2, width: ax1 - x0, height: 3)).addClip()
        rgb(0.80, 0.18, 0.18).setFill(); scallop.fill()
        NSGraphicsContext.restoreGraphicsState()
        fill(NSRect(x: x0, y: aw.maxY - 0.3, width: ax1 - x0, height: 0.3), rgb(0.5, 0.1, 0.1, 0.6))
        let pillar = NSBezierPath(rect: NSRect(x: x0 - 1.2, y: 0, width: 4.2, height: L.height))
        solid(pillar, rgb(0.86, 0.80, 0.68), rgb(0.70, 0.62, 0.52), line: 0.5)
        for y in stride(from: 3.0, to: 30.0, by: 4.0) as StrideTo<CGFloat> { line(CGPoint(x: x0 - 1, y: y), CGPoint(x: x0 + 2.8, y: y), rgb(0.5, 0.44, 0.36, 0.6), 0.3) }
    }

    /// The morning haze the far buildings stand in (so the people in front read first).
    static let haze = rgb(0.74, 0.76, 0.86)

    static func drawBuilding(_ r: NSRect, seed k: Int, arches: Bool) {
        let stones = [rgb(0.88, 0.78, 0.60), rgb(0.93, 0.87, 0.74), rgb(0.90, 0.70, 0.56), rgb(0.72, 0.70, 0.68), rgb(0.84, 0.76, 0.66)]
        let c = stones[k % stones.count]
        // a little haze: further, softer
        let face = NSBezierPath(rect: r)
        solid(face, c.blended(withFraction: 0.30, of: haze) ?? c, c.blended(withFraction: 0.28, of: rgb(0.35, 0.30, 0.38)) ?? c, line: 0.4, edge: rgb(0.30, 0.24, 0.22, 0.45))
        if arches {
            // the red-tiled roof and the triple arch of an old Lebanese house
            let roof = NSBezierPath()
            roof.move(to: CGPoint(x: r.minX - 1.5, y: r.minY + 0.4)); roof.line(to: CGPoint(x: r.midX, y: r.minY - 3.2)); roof.line(to: CGPoint(x: r.maxX + 1.5, y: r.minY + 0.4)); roof.close()
            solid(roof, rgb(0.84, 0.32, 0.20), rgb(0.62, 0.20, 0.12), line: 0.4)
            let aw: CGFloat = min(4.2, (r.width - 6) / 3 - 1)
            let total = aw * 3 + 2
            for i in 0..<3 {
                let ax = r.midX - total / 2 + CGFloat(i) * (aw + 1)
                let a = NSBezierPath()
                let y0 = r.minY + 3.5, y1 = r.minY + 10.5
                a.move(to: CGPoint(x: ax, y: y1)); a.line(to: CGPoint(x: ax, y: y0 + aw / 2))
                a.appendArc(withCenter: CGPoint(x: ax + aw / 2, y: y0 + aw / 2), radius: aw / 2, startAngle: 180, endAngle: 0, clockwise: false)
                a.line(to: CGPoint(x: ax + aw, y: y1)); a.close()
                solid(a, rgb(0.30, 0.42, 0.56), rgb(0.20, 0.28, 0.40), line: 0.35)
            }
            fill(NSRect(x: r.midX - total / 2 - 1, y: r.minY + 10.5, width: total + 2, height: 0.7), rgb(0.35, 0.3, 0.28))
            return
        }
        // a water tank on the roof
        if hash(k, 83) > 0.4 {
            let tx = r.minX + 3 + hash(k, 84) * (r.width - 9)
            let tank = NSBezierPath(roundedRect: NSRect(x: tx, y: r.minY - 2.6, width: 4.6, height: 2.6), xRadius: 0.8, yRadius: 0.8)
            solid(tank, rgb(0.30, 0.34, 0.50), line: 0.3)
        }
        // floors of windows with green shutters, some balconies, the odd plant and AC box
        var y = r.minY + 2.2
        var floor = 0
        while y + 4 < r.maxY - 1 {
            let n = max(1, Int((r.width - 4) / 7))
            let step = (r.width - 4) / CGFloat(n)
            for i in 0..<n {
                let wx = r.minX + 2 + CGFloat(i) * step + (step - 3.2) / 2
                let lit = hash(k, floor, i) > 0.72
                fill(NSRect(x: wx, y: y, width: 3.2, height: 3.6), lit ? rgb(0.98, 0.84, 0.60) : rgb(0.40, 0.46, 0.56))
                if hash(k, floor, i + 9) > 0.45 {
                    fill(NSRect(x: wx - 0.9, y: y, width: 0.9, height: 3.6), rgb(0.36, 0.56, 0.50))
                    fill(NSRect(x: wx + 3.2, y: y, width: 0.9, height: 3.6), rgb(0.36, 0.56, 0.50))
                }
                if hash(k, floor, i + 21) > 0.82 { fill(NSRect(x: wx + 3.4, y: y + 0.3, width: 2.2, height: 1.6), rgb(0.85, 0.85, 0.82)) }
            }
            if hash(k, floor, 40) > 0.5 && floor > 0 {
                // a balcony: a slab and a railing, plants on it
                fill(NSRect(x: r.minX + 1, y: y + 3.6, width: r.width - 2, height: 0.7), rgb(0.6, 0.56, 0.52))
                var bx = r.minX + 1.5
                while bx < r.maxX - 1 { fill(NSRect(x: bx, y: y + 2.0, width: 0.3, height: 1.6), rgb(0.2, 0.2, 0.22)); bx += 1.4 }
                fill(NSRect(x: r.minX + 1, y: y + 2.0, width: r.width - 2, height: 0.3), rgb(0.2, 0.2, 0.22))
                if hash(k, floor, 41) > 0.4 { oval(NSRect(x: r.minX + 2 + hash(k, floor, 42) * (r.width - 7), y: y + 1.0, width: 3, height: 2.6), rgb(0.25, 0.55, 0.28)) }
            }
            y += 5.4
            floor += 1
        }
    }

    static func drawFicus(at f: CGPoint) {
        let pot = NSBezierPath()
        pot.move(to: CGPoint(x: f.x - 3.2, y: f.y - 4.5)); pot.line(to: CGPoint(x: f.x + 3.2, y: f.y - 4.5)); pot.line(to: CGPoint(x: f.x + 2.4, y: f.y)); pot.line(to: CGPoint(x: f.x - 2.4, y: f.y)); pot.close()
        solid(pot, clay, clayDark, line: 0.45)
        fill(NSRect(x: f.x - 0.4, y: f.y - 9, width: 0.8, height: 4.6), rgb(0.42, 0.28, 0.16))
        for (dx, dy, r) in [(-2.6, -11.0, 3.0), (2.4, -11.6, 3.2), (0, -14.2, 3.4), (-1, -9.8, 2.4), (3.0, -9.4, 2.2)] as [(CGFloat, CGFloat, CGFloat)] {
            solid(dot(CGPoint(x: f.x + dx, y: f.y + dy), r), rgb(0.30, 0.60, 0.30), rgb(0.18, 0.42, 0.20), line: 0.35)
        }
    }

    static func drawVespa(at f: CGPoint) {
        // a mint scooter parked at the kerb
        for dx in [-6.5, 6.5] as [CGFloat] { solid(dot(CGPoint(x: f.x + dx, y: f.y - 2), 2.0), rgb(0.12, 0.12, 0.14), line: 0.3); oval(NSRect(x: f.x + dx - 0.8, y: f.y - 2.8, width: 1.6, height: 1.6), rgb(0.6, 0.6, 0.62)) }
        let body = NSBezierPath()
        body.move(to: CGPoint(x: f.x - 9, y: f.y - 2.6))
        body.curve(to: CGPoint(x: f.x - 2, y: f.y - 7.2), controlPoint1: CGPoint(x: f.x - 9, y: f.y - 6.4), controlPoint2: CGPoint(x: f.x - 5, y: f.y - 7.2))
        body.line(to: CGPoint(x: f.x + 3, y: f.y - 3.4))
        body.line(to: CGPoint(x: f.x + 5.5, y: f.y - 10.5))
        body.line(to: CGPoint(x: f.x + 7.4, y: f.y - 10.5))
        body.curve(to: CGPoint(x: f.x + 8.6, y: f.y - 2.6), controlPoint1: CGPoint(x: f.x + 6.8, y: f.y - 6), controlPoint2: CGPoint(x: f.x + 9, y: f.y - 4))
        body.close()
        solid(body, rgb(0.62, 0.90, 0.80), rgb(0.40, 0.72, 0.64), line: 0.45)
        let seat = NSBezierPath(roundedRect: NSRect(x: f.x - 7, y: f.y - 8.6, width: 6, height: 1.6), xRadius: 0.8, yRadius: 0.8)
        solid(seat, rgb(0.42, 0.24, 0.16), line: 0.3)
        line(CGPoint(x: f.x + 5, y: f.y - 11.2), CGPoint(x: f.x + 8.4, y: f.y - 11.2), rgb(0.2, 0.2, 0.22), 0.7)
    }

    // MARK: A manousheh

    static func bakeColor(_ b: Double) -> NSColor {
        let x = min(max(b, 0), 1)
        var i = 0
        while i < bakeStops.count - 2 && x > bakeStops[i + 1].0 { i += 1 }
        let (a0, c0) = bakeStops[i], (a1, c1) = bakeStops[i + 1]
        let u = CGFloat((x - a0) / max(1e-6, a1 - a0))
        return rgb(c0.0 + (c1.0 - c0.0) * u, c0.1 + (c1.1 - c0.1) * u, c0.2 + (c1.2 - c0.2) * u)
    }

    /// A topping's colour as it bakes (cheese turns golden, everything darkens, and goes black when it burns).
    static func baked(_ c: NSColor, _ top: E.Topping, _ b: Double) -> NSColor {
        let cooked: NSColor
        switch top {
        case .zaatar: cooked = rgb(0.30, 0.30, 0.10)
        case .jebneh: cooked = rgb(1.0, 0.78, 0.40)
        case .lahm:   cooked = rgb(0.50, 0.16, 0.08)
        case .kishk:  cooked = rgb(0.80, 0.42, 0.16)
        }
        var out = c.blended(withFraction: smooth((b - 0.12) / 0.5) * (top == .jebneh ? 0.62 : 0.5), of: cooked) ?? c
        let dark = b > 0.7 ? CGFloat((b - 0.7) / 0.3) * 0.75 : 0
        out = out.blended(withFraction: min(dark, 0.85), of: rgb(0.12, 0.07, 0.04)) ?? out
        return out
    }

    static func drawPie(_ e: E, _ p: E.Pie, at t: Double) {
        let cx = e.x(p, at: t)
        let b = e.bake(p, at: t)
        if case .pass(let s) = p.place {
            // brown paper under it
            let w = e.layout.pieD + 4, h = e.layout.pieH + 2.8
            let pr = NSBezierPath(roundedRect: NSRect(x: -w / 2, y: -h / 2, width: w, height: h), xRadius: 0.5, yRadius: 0.5)
            var tr = AffineTransform(translationByX: cx, byY: L.pieY + 0.3)
            tr.rotate(byDegrees: (hash(p.id, s, 41) - 0.5) * 5)
            pr.transform(using: tr)
            solid(pr, rgb(0.82, 0.66, 0.45), kraft, line: 0.35, edge: rgb(0.45, 0.32, 0.18, 0.8))
        }
        var peel: CGFloat = 0
        if case .held = p.place { peel = 1 }
        if case .oven = p.place, let s = p.slide, t - s.t0 < s.dur {
            peel = 1 - CGFloat((t - s.t0) / s.dur)
        }
        let L0 = e.layout
        if peel > 0.01 { drawPeel(x: cx, D: L0.pieD, H: L0.pieH, alpha: peel) }
        var wob: CGFloat = 0
        if t - p.workedAt < 0.3 { wob = CGFloat(sin((t - p.workedAt) * 40)) * CGFloat(1 - (t - p.workedAt) / 0.3) * 0.05 }
        var rollPhase: Double? = nil
        if p.place == .rolling, let s = p.slide { rollPhase = (t - s.t0) / s.dur }
        let inOven: Bool = { if case .oven = p.place { return true }; return false }()
        let dw = e.doughWidth(p.stretch) * (1 + wob)
        let cy = L.pieY - (peel > 0.5 ? 0.6 : 0)
        if b >= 1 || t - p.workedAt < 0.4 || rollPhase != nil {
            // burning (its embers flicker), or changing every frame under her finger: drawn as it is, on the same pixels
            guard let g = NSGraphicsContext.current?.cgContext else { return }
            g.saveGState()
            g.translateBy(x: snap(cx, frameScale), y: snap(cy, frameScale))
            drawDough(p, x: 0, y: 0, D: L0.pieD, H: L0.pieH, width: dw, bake: b, t: t, inOven: inOven, roll: rollPhase)
            g.restoreGState()
        } else {
            let key = SpriteKey(k0: 1, k1: p.id, k2: p.coverVersion, k3: Int(p.stretch * 400), k4: Int(b * 64), k5: Int((dw * 8).rounded()),
                                k6: inOven ? 1 : 0, k7: rollPhase.map { Int($0 * 40) } ?? -1, k8: Int(L0.pieD * 2), k9: Int(L0.pieH * 2))
            let hw = (L0.pieD / 2 + 5).rounded(.up)
            sprite(key, at: CGPoint(x: cx, y: cy), rect: NSRect(x: -hw, y: -12, width: 2 * hw, height: 20)) {
                drawDough(p, x: 0, y: 0, D: L0.pieD, H: L0.pieH, width: dw, bake: b, t: t, inOven: inOven, roll: rollPhase)
            }
        }
        // golden! a sparkle as it turns perfect, a glint while it stays so
        if case .oven = p.place {
            let a = t - p.perfectAt
            if a >= 0 && a < 0.7 {
                for k in 0..<5 {
                    let ang = Double(k) * 1.26 + 0.4
                    let r = 4 + 9 * smooth(a / 0.7)
                    sparkle(CGPoint(x: cx + CGFloat(cos(ang)) * r * 1.6, y: L.pieY - 2 + CGFloat(sin(ang)) * r * 0.45), 1.6 * (1 - smooth((a - 0.3) / 0.4)), gold)
                }
            }
            if t >= p.perfectAt && t < p.perfectEndsAt {
                let k = 0.6 + 0.4 * CGFloat(sin(t * 8))
                sparkle(CGPoint(x: cx - L0.pieD * 0.32, y: L.pieY - L0.pieH * 0.35), 1.8 * k, rgb(1, 0.95, 0.65))
            }
        }
        var heldNow = false
        if case .held = p.place { heldNow = true }
        switch p.place {
        case .burning: drawSmoke(x: cx, t: t, amount: 1, seed: p.id)
        case .oven:
            if b >= E.toastyFrom { drawSmoke(x: cx, t: t, amount: CGFloat((b - E.toastyFrom) / (1 - E.toastyFrom)) * 0.7 + 0.3, seed: p.id) }
        default:
            if b >= E.goldenFrom && (heldNow || t - p.placedAt < 6) { drawSteam(x: cx, t: t, seed: p.id) }
        }
    }

    /// The wooden peel under a manousheh being carried, its long handle back toward the baker.
    static func drawPeel(x: CGFloat, D: CGFloat, H: CGFloat, alpha a: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        if a < 1 { g.setAlpha(a) }
        let handle = NSBezierPath()
        handle.move(to: CGPoint(x: x - D / 2 - 2, y: L.pieY + 1.4))
        handle.line(to: CGPoint(x: x - D / 2 - 90, y: L.pieY + 3.0))
        handle.lineCapStyle = .round
        ink.setStroke(); handle.lineWidth = 3.0; handle.stroke()
        rgb(0.70, 0.50, 0.30).setStroke(); handle.lineWidth = 2.0; handle.stroke()
        let blade = NSBezierPath(roundedRect: NSRect(x: x - D / 2 - 3, y: L.pieY - H / 2 - 0.6, width: D + 6, height: H + 3.2), xRadius: 3, yRadius: 3)
        solid(blade, rgb(0.86, 0.68, 0.44), rgb(0.70, 0.52, 0.32), line: 0.55)
        g.restoreGState()
    }

    /// The dough itself: a ball that flattens as it is stretched, the toppings strip by strip, the bake's colour.
    static func drawDough(_ p: E.Pie, x cx: CGFloat, y cy: CGFloat, D: CGFloat, H: CGFloat, width w: CGFloat, bake b: Double, t: Double,
                          inOven: Bool, roll: Double? = nil) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let u = CGFloat(min(max(p.stretch, 0), 1))
        let flat = p.stretch >= 1
        let ballH: CGFloat = 8.6
        let h = flat ? H : ballH + (H - ballH) * u
        let bottom = cy + H / 2
        let ey = bottom - h / 2
        let r = NSRect(x: cx - w / 2, y: ey - h / 2, width: w, height: h)
        // its shadow on the counter
        oval(NSRect(x: cx - w / 2 - 0.4, y: bottom - 1.5, width: w + 0.8, height: 2.6), rgb(0.08, 0.03, 0.02, inOven ? 0.45 : 0.32))
        let base = bakeColor(b)
        let body = NSBezierPath(ovalIn: r)
        solid(body, base.blended(withFraction: 0.12, of: .white) ?? base, base.blended(withFraction: 0.18, of: rgb(0.4, 0.2, 0.1)) ?? base, line: 0)
        if !flat {
            // a ball: a soft highlight (rolling round as it comes down the counter), a crease or two
            let spin = CGFloat((roll ?? 0) * 2.4 * .pi)
            let hx = cx - w * 0.22 * cos(spin), hy = ey - h * 0.22
            oval(NSRect(x: hx - w * 0.17, y: hy - h * 0.13, width: w * 0.34, height: h * 0.24), rgb(1, 1, 1, 0.55 * (1 - u)))
            if u > 0.05 {
                for k in 0..<3 {
                    let fx = cx + (hash(p.id, k, 1) - 0.5) * w * 0.6
                    line(CGPoint(x: fx - 1.4, y: ey + (hash(p.id, k, 2) - 0.5) * h * 0.4), CGPoint(x: fx + 1.4, y: ey + (hash(p.id, k, 3) - 0.5) * h * 0.4), base.blended(withFraction: 0.25, of: .black)!.withAlphaComponent(0.4), 0.35)
                }
            }
        } else {
            // the crust all round, browning first; the middle a shade lighter
            let crust = bakeColor(min(1, b * 1.2 + 0.06))
            solid(body, crust.blended(withFraction: 0.1, of: .white) ?? crust, crust.blended(withFraction: 0.22, of: rgb(0.35, 0.18, 0.08)) ?? crust, line: 0)
            let mid = NSBezierPath(ovalIn: r.insetBy(dx: 2.1, dy: 1.25))
            solid(mid, base.blended(withFraction: 0.18, of: .white) ?? base, base, line: 0)
            // fingertip dimples
            for k in 0..<8 {
                let dx = (hash(p.id, k, 7) - 0.5) * (w - 9), dy = (hash(p.id, k, 8) - 0.5) * (h - 3.2)
                oval(NSRect(x: cx + dx - 0.6, y: ey + dy - 0.3, width: 1.2, height: 0.6), base.blended(withFraction: 0.3, of: rgb(0.45, 0.25, 0.12))!.withAlphaComponent(0.55))
            }
            drawToppings(p, x: cx, y: ey, w: w, h: h, bake: b)
            if b >= E.goldenFrom && b < 1 {
                // puffs along the rim, the way it rises in the heat
                for k in 0..<6 {
                    let a = CGFloat(k) / 6 * 2 * .pi + hash(p.id, k, 9)
                    let px = cx + cos(a) * (w / 2 - 1.4), py = ey + sin(a) * (h / 2 - 0.9)
                    oval(NSRect(x: px - 1.0, y: py - 0.55, width: 2.0, height: 1.1), bakeColor(min(1, b + 0.12)).withAlphaComponent(0.85))
                }
            }
            if b >= 1 {
                for k in 0..<5 {
                    let glowA = 0.5 + 0.5 * CGFloat(sin(t * 6 + Double(k) * 2.1))
                    oval(NSRect(x: cx + (hash(p.id, k, 11) - 0.5) * (w - 6) - 0.5, y: ey + (hash(p.id, k, 12) - 0.5) * (h - 3) - 0.4, width: 1.0, height: 0.8),
                         rgb(1, 0.35, 0.1, 0.8 * glowA))
                }
            }
        }
        g.saveGState()
        ink.setStroke(); body.lineWidth = 0.55; body.stroke()
        g.restoreGState()
    }

    /// The toppings, strip by strip: a wash as thick as what is there (smooth across the strips), specks for texture,
    /// and lumps where there is too much.
    static func drawToppings(_ p: E.Pie, x cx: CGFloat, y ey: CGFloat, w: CGFloat, h: CGFloat, bake b: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let n = L.bins
        let inner = NSRect(x: cx - w / 2 + 2.4, y: ey - h / 2 + 1.4, width: w - 4.8, height: h - 2.8)
        guard inner.width > 2, inner.height > 1 else { return }
        g.saveGState()
        NSBezierPath(ovalIn: inner).addClip()
        let bw = w / CGFloat(n)
        for top in E.Topping.allCases {
            let a = p.cover[top.rawValue]
            guard a.contains(where: { $0 > 0.02 }) else { continue }
            let cols = toppingColors(top)
            let wash = baked(cols.wash, top, b)
            // the wash: a gradient through the strips' middles
            var colors: [NSColor] = [], locs: [CGFloat] = []
            for i in 0..<n {
                let alpha = min(1, CGFloat(a[i]) / 1.1) * (top == .jebneh ? 0.85 : 0.82)
                colors.append(wash.withAlphaComponent(alpha))
                locs.append((CGFloat(i) + 0.5) / CGFloat(n))
            }
            g.drawLinearGradient(gradient(colors, locs), start: CGPoint(x: cx - w / 2, y: 0), end: CGPoint(x: cx + w / 2, y: 0),
                                 options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            // specks: batched into one path per colour
            let dark = CGMutablePath(), light = CGMutablePath(), bits = CGMutablePath(), lumps = CGMutablePath()
            for i in 0..<n where a[i] > 0.05 {
                let count = min(Int(a[i] * 3.4 + 0.4), 10)
                for k in 0..<count {
                    let x = cx - w / 2 + (CGFloat(i) + hash(p.id, top.rawValue * 50 + i, k)) * bw
                    let rel = (x - cx) / (w / 2 - 1)
                    let half = (h / 2 - 1.0) * sqrt(max(0, 1 - rel * rel))
                    let y = ey + (hash(p.id, top.rawValue * 50 + i, k + 40) * 2 - 1) * half * 0.9
                    switch top {
                    case .zaatar:
                        (k % 2 == 0 ? dark : light).addEllipse(in: CGRect(x: x - 0.42, y: y - 0.36, width: 0.84, height: 0.72))
                        if k % 3 == 1 { bits.addEllipse(in: CGRect(x: x + 0.5, y: y - 0.2, width: 0.5, height: 0.35)) }
                    case .jebneh:
                        let s = 0.7 + hash(p.id, i, k + 80) * 0.45
                        light.addEllipse(in: CGRect(x: x - s, y: y - s * 0.7, width: 2 * s, height: 1.4 * s))
                        if b > 0.38 && k % 2 == 0 { bits.addEllipse(in: CGRect(x: x - 0.4, y: y - 0.3, width: 0.8, height: 0.6)) }
                    case .lahm:
                        (k % 3 == 2 ? light : dark).addEllipse(in: CGRect(x: x - 0.55, y: y - 0.42, width: 1.1, height: 0.84))
                        if k % 4 == 1 { bits.addEllipse(in: CGRect(x: x + 0.6, y: y - 0.2, width: 0.62, height: 0.4)) }
                    case .kishk:
                        (k % 2 == 0 ? light : dark).addEllipse(in: CGRect(x: x - 0.6, y: y - 0.45, width: 1.2, height: 0.9))
                        if k % 3 == 0 { bits.addEllipse(in: CGRect(x: x + 0.4, y: y - 0.25, width: 0.6, height: 0.45)) }
                    }
                }
                if a[i] > E.goodTo {
                    // too much: it heaps up
                    let x = cx - w / 2 + (CGFloat(i) + 0.5) * bw
                    let s = min(2.2, 1.2 + CGFloat(a[i] - E.goodTo) * 0.7)
                    for (dx, dy) in [(-0.9, 0.5), (0.9, 0.4), (0, -0.4)] as [(CGFloat, CGFloat)] {
                        lumps.addEllipse(in: CGRect(x: x + dx * s * 0.6 - s * 0.7, y: ey + dy * s * 0.5 - s * 0.5, width: 1.4 * s, height: 1.0 * s))
                    }
                }
            }
            let lumpColor = baked(cols.light, top, b)
            let bitColor = top == .jebneh ? rgb(0.80, 0.50, 0.22).blended(withFraction: b > 0.75 ? CGFloat((b - 0.75) * 2) : 0, of: rgb(0.3, 0.15, 0.06)) ?? cols.bit : baked(cols.bit, top, b)
            for (path, color) in [(dark, baked(cols.dark, top, b)), (light, baked(cols.light, top, b)), (bits, bitColor), (lumps, lumpColor)] {
                guard !path.isEmpty else { continue }
                g.addPath(path); g.setFillColor(color.cgColor); g.fillPath()
            }
            if !lumps.isEmpty {
                g.addPath(lumps); g.setStrokeColor(baked(cols.dark, top, b).blended(withFraction: 0.4, of: .black)!.cgColor); g.setLineWidth(0.4); g.strokePath()
                // a glint on each heap
                g.saveGState(); g.addPath(lumps); g.clip()
                g.translateBy(x: -0.4, y: -0.45); g.addPath(lumps); g.setFillColor(rgb(1, 1, 1, 0.22).cgColor); g.fillPath()
                g.restoreGState()
            }
        }
        // the oil's sheen
        if p.cover[E.Topping.zaatar.rawValue].reduce(0, +) > 2 {
            oval(NSRect(x: cx - w * 0.3, y: ey - h * 0.32, width: w * 0.36, height: h * 0.16), rgb(1, 0.95, 0.6, 0.16))
        }
        g.restoreGState()
    }

    static func drawSmoke(x: CGFloat, t: Double, amount: CGFloat, seed: Int) {
        for k in 0..<3 {
            let life = 1.6
            let a = (t + Double(k) * 0.53 + Double(seed % 7) * 0.2).truncatingRemainder(dividingBy: life) / life
            let px = x + (CGFloat(k) - 1) * 7 + CGFloat(sin((t + Double(k)) * 2)) * 1.5
            let py = L.pieY - 3 - CGFloat(a) * 14
            glow(smokeGrad, at: CGPoint(x: px, y: py), radius: 3 + CGFloat(a) * 4, alpha: amount * CGFloat(1 - a))
        }
    }

    static func drawSteam(x: CGFloat, t: Double, seed: Int) {
        for k in 0..<2 {
            let a = CGFloat((t * 0.8 + Double(k) * 0.5 + Double(seed % 5) * 0.13).truncatingRemainder(dividingBy: 1))
            let p = NSBezierPath()
            let x0 = x + (CGFloat(k) - 0.5) * 9
            let y0 = L.pieY - 3 - a * 7
            p.move(to: CGPoint(x: x0, y: y0 + 3))
            p.curve(to: CGPoint(x: x0, y: y0 - 2), controlPoint1: CGPoint(x: x0 - 1.6, y: y0 + 1.5), controlPoint2: CGPoint(x: x0 + 1.6, y: y0 - 0.5))
            p.lineWidth = 0.7; p.lineCapStyle = .round
            NSColor.white.withAlphaComponent(0.45 * (1 - a)).setStroke(); p.stroke()
        }
    }

    // MARK: The bowls

    static func drawBowls(_ e: E, t: Double, lifted: Bool) {
        let L0 = e.layout
        for top in E.Topping.allCases {
            let home = L0.bowlX[top.rawValue]
            let hold = e.phase == .playing ? e.holds.values.first { $0.grab == .bowl(top) } : nil
            if let h = hold {
                if !lifted { drawBowlSpot(at: home) }
                else {
                    let over = e.stationPie.map { $0.place == .station && $0.stretch >= 1 && abs(h.lastX - L0.stationX) < L0.pieD / 2 + 6 } ?? false
                    drawBowl(top, x: h.lastX, base: 14.2, tilt: over ? -0.5 : -0.15, seed: top.rawValue)
                    if over { drawSprinkle(top, x: h.lastX, t: t, busy: t - h.sprinkledAt < 0.15) }
                }
            } else if let back = e.bowlHome[top], t - back.at < 0.25, e.phase == .playing {
                let u = smooth((t - back.at) / 0.25)
                if !lifted { drawBowlSpot(at: home) }
                else { drawBowl(top, x: back.x + (home - back.x) * u, base: 14.2 + (24.8 - 14.2) * u, tilt: -0.15 * (1 - u), seed: top.rawValue) }
            } else if !lifted {
                sprite(SpriteKey(k0: 3, k1: top.rawValue), at: CGPoint(x: home, y: 24.8), rect: NSRect(x: -11, y: -11, width: 22, height: 13)) {
                    drawBowl(top, x: 0, base: 0, tilt: 0, seed: top.rawValue)
                }
            }
        }
    }

    static func drawBowlSpot(at x: CGFloat) {
        oval(NSRect(x: x - 7, y: 23.6, width: 14, height: 2.4), rgb(0.08, 0.03, 0.02, 0.35))
    }

    /// A clay bowl with its topping heaped above the rim. `base`: where its foot is; tilt in radians.
    static func drawBowl(_ top: E.Topping, x: CGFloat, base: CGFloat, tilt: CGFloat, seed: Int) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let cols = toppingColors(top)
        g.saveGState()
        g.translateBy(x: x, y: base)
        if tilt != 0 { g.rotate(by: tilt) }
        oval(NSRect(x: -7.5, y: -1.1, width: 15, height: 2.2), rgb(0.08, 0.03, 0.02, tilt == 0 ? 0.4 : 0))
        let rimY: CGFloat = -6.6, rw: CGFloat = 9.6
        // the heap
        let heap = NSBezierPath(ovalIn: NSRect(x: -7.9, y: rimY - 3.0, width: 15.8, height: 5.2))
        solid(heap, cols.light, cols.wash, line: 0.45)
        for k in 0..<14 {
            let dx = (hash(seed, k, 1) - 0.5) * 13, dy = rimY - 2.2 + hash(seed, k, 2) * 2.6
            let c = k % 3 == 0 ? cols.bit : (k % 2 == 0 ? cols.dark : cols.light)
            oval(NSRect(x: dx - 0.5, y: dy - 0.4, width: top == .jebneh ? 1.6 : 1.0, height: top == .jebneh ? 1.1 : 0.8), c)
        }
        // the bowl
        let body = NSBezierPath()
        body.move(to: CGPoint(x: -rw, y: rimY))
        body.curve(to: CGPoint(x: -4.2, y: -0.2), controlPoint1: CGPoint(x: -rw, y: rimY + 4.2), controlPoint2: CGPoint(x: -7.2, y: -0.2))
        body.line(to: CGPoint(x: 4.2, y: -0.2))
        body.curve(to: CGPoint(x: rw, y: rimY), controlPoint1: CGPoint(x: 7.2, y: -0.2), controlPoint2: CGPoint(x: rw, y: rimY + 4.2))
        body.curve(to: CGPoint(x: -rw, y: rimY), controlPoint1: CGPoint(x: rw * 0.5, y: rimY + 1.6), controlPoint2: CGPoint(x: -rw * 0.5, y: rimY + 1.6))
        body.close()
        solid(body, clay, clayDark, line: 0.55)
        // a glazed band and the rim's light
        let band = NSBezierPath()
        band.move(to: CGPoint(x: -rw + 0.7, y: rimY + 1.9))
        band.curve(to: CGPoint(x: rw - 0.7, y: rimY + 1.9), controlPoint1: CGPoint(x: -rw * 0.4, y: rimY + 3.3), controlPoint2: CGPoint(x: rw * 0.4, y: rimY + 3.3))
        band.lineWidth = 0.8; rgb(0.95, 0.85, 0.62, 0.75).setStroke(); band.stroke()
        let rim = NSBezierPath()
        rim.move(to: CGPoint(x: -rw, y: rimY))
        rim.curve(to: CGPoint(x: rw, y: rimY), controlPoint1: CGPoint(x: -rw * 0.5, y: rimY + 1.6), controlPoint2: CGPoint(x: rw * 0.5, y: rimY + 1.6))
        rim.lineWidth = 0.6; rgb(0.92, 0.62, 0.42).setStroke(); rim.stroke()
        oval(NSRect(x: -rw + 1.6, y: rimY + 1.4, width: 1.6, height: 2.6), rgb(1, 1, 1, 0.25))
        g.restoreGState()
    }

    /// The topping falling from a tipped bowl onto the dough.
    static func drawSprinkle(_ top: E.Topping, x: CGFloat, t: Double, busy: Bool) {
        let cols = toppingColors(top)
        let n = busy ? 9 : 4
        for k in 0..<n {
            let a = CGFloat((t * 2.6 + Double(k) / Double(n)).truncatingRemainder(dividingBy: 1))
            let px = x - 2.5 + hash(k, 91) * 6 + a * 1.5
            let py = 12.5 + a * 7.5
            let c = k % 3 == 0 ? cols.dark : (k % 3 == 1 ? cols.light : cols.wash)
            let s: CGFloat = top == .jebneh ? 1.3 : 0.9
            oval(NSRect(x: px - s / 2, y: py - s / 2, width: s, height: s * 0.8), c.withAlphaComponent(0.95 * (1 - a * 0.3)))
        }
    }

    // MARK: The board and the plaque

    /// A mini manousheh for a ticket: the topping it wants (half-half split down the middle).
    static func drawOrderIcon(_ o: E.Order, center c: CGPoint, w: CGFloat, h: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let r = NSRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h)
        let body = NSBezierPath(ovalIn: r)
        solid(body, bakeColor(0.58), line: 0)
        g.saveGState()
        NSBezierPath(ovalIn: r.insetBy(dx: 1.1, dy: 0.75)).addClip()
        let tops = o.toppings
        for (i, top) in tops.enumerated() {
            let part = tops.count == 1 ? r : NSRect(x: r.minX + CGFloat(i) * r.width / 2, y: r.minY, width: r.width / 2, height: r.height)
            fill(part, baked(toppingColors(top).wash, top, 0.58))
            for k in 0..<Int(part.width / 1.6) {
                let px = part.minX + 0.6 + CGFloat(k) * 1.6, py = part.minY + 0.8 + hash(o.rawValue, i, k) * (part.height - 1.6)
                let c = k % 2 == 0 ? toppingColors(top).dark : toppingColors(top).light
                oval(NSRect(x: px, y: py, width: top == .jebneh ? 1.3 : 0.8, height: top == .jebneh ? 0.9 : 0.6), baked(c, top, 0.58))
            }
        }
        g.restoreGState()
        ink.setStroke(); body.lineWidth = 0.5; body.stroke()
    }

    static func ticketRect(_ L0: L, place s: CGFloat) -> NSRect {
        let inner = L0.board.insetBy(dx: 2.2, dy: 0)
        let n = CGFloat(L0.tickets)
        let tw = ((inner.width - (n - 1) * 2) / n).rounded(.down)
        return NSRect(x: inner.minX + s * (tw + 2), y: 3.0, width: tw, height: 10.2)
    }

    static func drawTickets(_ e: E, t: Double) {
        guard let g = NSGraphicsContext.current?.cgContext, e.phase != .title else { return }
        let L0 = e.layout
        for c in e.customers {
            var alpha: CGFloat = 1, lift: CGFloat = 0
            if case .leaving = c.mood {
                let a = t - c.leftAt
                guard a < 0.35 else { continue }
                alpha = 1 - smooth(a / 0.35); lift = CGFloat(a / 0.35) * 3
            }
            let slot = e.ticketPlace(c, at: t)
            guard slot < CGFloat(L0.tickets) - 0.01 else { continue }
            let r = ticketRect(L0, place: slot)
            let left = max(0, (c.leavesAt - t) / c.patience)
            let pop = backOut(CGFloat((t - c.arrived) / 0.3))
            let tilt = (hash(c.id, 5) - 0.5) * 5 * .pi / 180
            let tw = r.width, th = r.height
            let paperR = NSRect(x: -tw / 2, y: 0, width: tw, height: th)
            let col: NSColor = left > 0.5 ? rgb(0.30, 0.72, 0.32) : left > 0.25 ? rgb(0.95, 0.62, 0.16) : rgb(0.90, 0.20, 0.18)
            let waitingNow: Bool = { if case .waiting = c.mood { return true }; return false }()
            let body = {
                guard let g2 = NSGraphicsContext.current?.cgContext else { return }
                g2.saveGState()
                g2.rotate(by: tilt)
                fill(paperR.offsetBy(dx: 0.5, dy: 0.6), rgb(0, 0, 0, 0.3))
                let pp = NSBezierPath(rect: paperR)
                solid(pp, paper, rgb(0.90, 0.86, 0.76), line: 0.35, edge: rgb(0.4, 0.3, 0.2, 0.7))
                // whose ticket: their shirt's colour in the corner
                fill(NSRect(x: paperR.minX + 0.8, y: 0.8, width: 2.4, height: 2.4), look(c.look).top)
                drawOrderIcon(c.order, center: CGPoint(x: 0, y: 4.4), w: min(tw - 6, 22), h: 4.8)
                let bar = NSRect(x: paperR.minX + 2.2, y: 7.9, width: tw - 4.4, height: 1.3)
                round(bar, 0.6, rgb(0.2, 0.15, 0.1, 0.18))
                solid(dot(CGPoint(x: 0, y: 0.2), 0.9), rgb(0.88, 0.16, 0.20), line: 0.3)
                g2.restoreGState()
            }
            // the patience bar, live, on the paper
            let drawBar = {
                guard waitingNow, let g2 = NSGraphicsContext.current?.cgContext else { return }
                g2.saveGState()
                g2.rotate(by: tilt)
                let bar = NSRect(x: paperR.minX + 2.2, y: 7.9, width: tw - 4.4, height: 1.3)
                round(NSRect(x: bar.minX, y: bar.minY, width: bar.width * CGFloat(left), height: bar.height), 0.6, col)
                g2.restoreGState()
            }
            let key = SpriteKey(k0: 4, k1: c.id, k2: c.order.rawValue, k3: c.look, k4: Int(tw * 2), k5: Int(th * 2))
            let rect = NSRect(x: (-tw / 2 - 3).rounded(.down), y: -3, width: (tw + 6).rounded(.up) + 1, height: (th + 6).rounded(.up))
            var wig: CGFloat = 0
            if left < 0.25, waitingNow { wig = CGFloat(sin(t * 16)) * 2.5 * .pi / 180 }
            if alpha >= 1 && pop >= 0.999 && wig == 0 {
                let ax = snap(r.midX, frameScale), ay = snap(r.minY - lift, frameScale)
                sprite(key, at: CGPoint(x: ax, y: ay), rect: rect, body)
                g.saveGState(); g.translateBy(x: ax, y: ay); drawBar(); g.restoreGState()
            } else {
                g.saveGState()
                if alpha < 1 { g.setAlpha(alpha) }
                g.translateBy(x: r.midX, y: r.minY - lift)
                if wig != 0 { g.rotate(by: wig) }
                g.scaleBy(x: max(0.05, pop), y: max(0.05, pop))
                sprite(key, at: .zero, rect: rect, body)
                drawBar()
                g.restoreGState()
            }
        }
    }

    static func drawHUD(_ e: E, t: Double) {
        let L0 = e.layout
        let r = L0.hud.insetBy(dx: 1.5, dy: 1.4)
        let starC = CGPoint(x: r.minX + 5.2, y: r.midY + 0.1)
        let beat = e.bestBefore > 0 && e.score > e.bestBefore
        solid(star(starC, 3.4), gold, rgb(0.95, 0.62, 0.15), line: 0.4)
        let sc = e.phase == .title ? "\(e.best)" : "\(e.score)"
        let color: NSColor = e.phase == .title ? NSColor.white.withAlphaComponent(0.55) : beat ? gold : .white
        text(sc, font: scoreFont, color: color, x: starC.x + 4.6, midY: r.midY + 0.2)
        for i in 0..<E.mistakesAllowed {
            let c = CGPoint(x: r.maxX - 4.0 - CGFloat(E.mistakesAllowed - 1 - i) * 6.6, y: r.midY + 0.1)
            if i < e.mistakes && e.phase != .title {
                let m = e.mistakeLog[i]
                let a = t - m.at
                let k = a < 0.5 ? 1 + 0.5 * CGFloat(sin(.pi * min(a / 0.5, 1))) : 1
                if m.burnt {
                    solid(NSBezierPath(ovalIn: NSRect(x: c.x - 2.7 * k, y: c.y - 1.9 * k, width: 5.4 * k, height: 3.8 * k)), rgb(0.22, 0.14, 0.10), line: 0.4)
                    oval(NSRect(x: c.x - 0.6, y: c.y - 0.5, width: 1.1, height: 0.8), rgb(1, 0.4, 0.1, 0.9))
                    oval(NSRect(x: c.x + 1.0, y: c.y + 0.3, width: 0.8, height: 0.6), rgb(1, 0.5, 0.15, 0.7))
                } else {
                    // a customer who left: a cross little face
                    solid(dot(c, 2.4 * k), rgb(0.92, 0.32, 0.30), line: 0.4)
                    line(CGPoint(x: c.x - 1.4, y: c.y - 1.0), CGPoint(x: c.x - 0.4, y: c.y - 0.5), ink, 0.45)
                    line(CGPoint(x: c.x + 1.4, y: c.y - 1.0), CGPoint(x: c.x + 0.4, y: c.y - 0.5), ink, 0.45)
                    let m2 = NSBezierPath(); m2.move(to: CGPoint(x: c.x - 0.9, y: c.y + 1.2)); m2.curve(to: CGPoint(x: c.x + 0.9, y: c.y + 1.2), controlPoint1: CGPoint(x: c.x - 0.4, y: c.y + 0.4), controlPoint2: CGPoint(x: c.x + 0.4, y: c.y + 0.4))
                    m2.lineWidth = 0.45; ink.setStroke(); m2.stroke()
                }
            } else {
                let ring = NSBezierPath(ovalIn: NSRect(x: c.x - 2.2, y: c.y - 2.2, width: 4.4, height: 4.4))
                NSColor.white.withAlphaComponent(0.32).setStroke(); ring.lineWidth = 0.7; ring.stroke()
            }
        }
    }

    // MARK: The mug, on its shelf

    static func drawMug(_ e: E, t: Double) {
        let L0 = e.layout
        let feet = CGPoint(x: L0.shelf.minX + 11, y: 13.35)
        var pose = MascotPose()
        pose.outfit = Wardrobe.current
        pose.headphones = Wardrobe.headphones
        pose.mood = .happy
        let live = e.phase != .title
        if live {
            if let held = e.pies.first(where: { if case .held = $0.place { return true }; return false }) {
                pose.mood = .neutral
                pose.look = max(-1, min(1, (held.heldX - feet.x) / 160))
            }
            let blinkAt = t.truncatingRemainder(dividingBy: 3.9)
            if pose.mood == .neutral && blinkAt < 0.12 { pose.blink = 1 }
            let s = t - e.lastStarsAt
            if s >= 0 && s < 0.9 {
                pose.mood = e.lastStars == 3 ? .excited : .happy
                let u = CGFloat(s / 0.5)
                if u < 1 { pose.lift = (e.lastStars == 3 ? 1.0 : 0.7) * sin(.pi * u); pose.squash = -0.12 * sin(.pi * u) }
            }
            let bAge = t - e.lastBurnAt
            if bAge >= 0 && bAge < 1.6 { pose.mood = .wince; pose.jitter = bAge < 0.5 ? CGFloat(sin(bAge * 70)) * 0.6 : 0 }
            let wAge = t - e.lastWalkoutAt
            if wAge >= 0 && wAge < 1.6 { pose.mood = .surprised }
        }
        MascotArt.draw(pose, feet: feet, height: 10)
        let s = t - e.lastStarsAt
        if live && e.lastStars == 3 && s >= 0 && s < 0.82 { MascotArt.drawSparkles(age: CGFloat(s), feet: feet, scale: 0.5) }
    }

    // MARK: The street cat

    static func drawCat(_ e: E, t: Double) {
        let L0 = e.layout
        guard L0.street.width > 30 else { return }
        let f = CGPoint(x: L0.catX, y: L.floorY)
        let fur = rgb(0.95, 0.60, 0.26), furDark = rgb(0.78, 0.40, 0.14), cream = rgb(1.0, 0.90, 0.74)
        let eating = e.phase != .title && t - e.catAte >= 0 && t - e.catAte < 2.4
        if eating {
            // sitting up, nose down in a manousheh
            let body = NSBezierPath(ovalIn: NSRect(x: f.x - 3.4, y: f.y - 7.2, width: 6.4, height: 7.2))
            solid(body, fur, furDark, line: 0.5)
            oval(NSRect(x: f.x - 1.4, y: f.y - 5.5, width: 2.6, height: 4.4), cream)
            let chew = CGFloat(sin((t - e.catAte) * 18)) * 0.4
            let head = NSBezierPath(ovalIn: NSRect(x: f.x - 6.4, y: f.y - 8.2 + chew, width: 5.4, height: 4.6))
            solid(head, fur, furDark, line: 0.5)
            for dx in [-5.6, -2.6] as [CGFloat] {
                let ear = NSBezierPath(); ear.move(to: CGPoint(x: f.x + dx, y: f.y - 7.4 + chew)); ear.line(to: CGPoint(x: f.x + dx + 0.6, y: f.y - 9.6 + chew)); ear.line(to: CGPoint(x: f.x + dx + 1.8, y: f.y - 7.6 + chew)); ear.close()
                solid(ear, fur, line: 0.4)
            }
            let slice = NSBezierPath(); slice.move(to: CGPoint(x: f.x - 9.5, y: f.y - 0.3)); slice.line(to: CGPoint(x: f.x - 4.2, y: f.y - 0.3)); slice.line(to: CGPoint(x: f.x - 6.6, y: f.y - 2.6)); slice.close()
            solid(slice, bakeColor(0.6), line: 0.4)
            oval(NSRect(x: f.x - 7.6, y: f.y - 1.6, width: 2.4, height: 0.9), toppingColors(.zaatar).wash)
            let tail = NSBezierPath(); tail.move(to: CGPoint(x: f.x + 2.6, y: f.y - 1)); tail.curve(to: CGPoint(x: f.x + 6.2, y: f.y - 6 - CGFloat(sin(t * 6)) * 1.2), controlPoint1: CGPoint(x: f.x + 6, y: f.y - 0.5), controlPoint2: CGPoint(x: f.x + 6.5, y: f.y - 3))
            tail.lineCapStyle = .round; ink.setStroke(); tail.lineWidth = 1.9; tail.stroke(); fur.setStroke(); tail.lineWidth = 1.1; tail.stroke()
        } else {
            // asleep in a curl by the pillar
            let body = NSBezierPath(ovalIn: NSRect(x: f.x - 4.6, y: f.y - 4.6, width: 9.4, height: 4.8))
            solid(body, fur, furDark, line: 0.5)
            for k in 0..<3 { line(CGPoint(x: f.x - 1.5 + CGFloat(k) * 2, y: f.y - 4.4), CGPoint(x: f.x - 2.2 + CGFloat(k) * 2, y: f.y - 2.6), furDark, 0.5) }
            let head = NSBezierPath(ovalIn: NSRect(x: f.x - 5.6, y: f.y - 4.4, width: 4.6, height: 3.8))
            solid(head, fur, furDark, line: 0.5)
            let ear = NSBezierPath(); ear.move(to: CGPoint(x: f.x - 5.0, y: f.y - 3.6)); ear.line(to: CGPoint(x: f.x - 4.8, y: f.y - 5.6)); ear.line(to: CGPoint(x: f.x - 3.4, y: f.y - 4.1)); ear.close()
            solid(ear, fur, line: 0.4)
            line(CGPoint(x: f.x - 4.6, y: f.y - 2.5), CGPoint(x: f.x - 3.6, y: f.y - 2.4), ink, 0.4)
            let tail = NSBezierPath(); tail.move(to: CGPoint(x: f.x + 4.2, y: f.y - 1.2)); tail.curve(to: CGPoint(x: f.x - 3, y: f.y - 0.3), controlPoint1: CGPoint(x: f.x + 6, y: f.y + 0.3), controlPoint2: CGPoint(x: f.x + 1, y: f.y + 0.6))
            tail.lineCapStyle = .round; ink.setStroke(); tail.lineWidth = 1.9; tail.stroke(); fur.setStroke(); tail.lineWidth = 1.1; tail.stroke()
            if e.phase != .title {
                let z = CGFloat(t.truncatingRemainder(dividingBy: 2.4) / 2.4)
                text("z", font: rounded(4.5, .bold), color: NSColor.white.withAlphaComponent(0.7 * (1 - z)), x: f.x - 3 + z * 2, midY: f.y - 7 - z * 4)
            }
        }
    }
}

// MARK: - The people of the street (the doctor's style: ink outlines, round heads, blush; everyday clothes)

extension ManakishArt {

    struct Look {
        let skin: NSColor
        let hair: NSColor
        let top: NSColor
        let topDark: NSColor
        let bottom: NSColor
        let shoes: NSColor
        let scale: CGFloat
        let kind: Int
    }

    static let skins = [rgb(0.98, 0.82, 0.68), rgb(0.94, 0.75, 0.59), rgb(0.85, 0.64, 0.48)]

    /// Eight neighbours: a teta in her white headscarf, an amo in a flat cap, a student with a backpack, a kid in a
    /// football shirt, an office man in a tie, a woman with curls and a denim jacket, a young man with his cap turned
    /// round, a jiddo with his prayer beads.
    static func look(_ i: Int) -> Look {
        switch ((i % 8) + 8) % 8 {
        case 0: return Look(skin: skins[0], hair: rgb(0.96, 0.95, 0.93), top: rgb(0.60, 0.20, 0.27), topDark: rgb(0.45, 0.13, 0.19),
                            bottom: rgb(0.20, 0.24, 0.42), shoes: rgb(0.22, 0.15, 0.12), scale: 0.86, kind: 0)
        case 1: return Look(skin: skins[1], hair: rgb(0.62, 0.60, 0.58), top: rgb(0.36, 0.54, 0.82), topDark: rgb(0.24, 0.40, 0.64),
                            bottom: rgb(0.38, 0.38, 0.42), shoes: rgb(0.36, 0.24, 0.16), scale: 0.95, kind: 1)
        case 2: return Look(skin: skins[0], hair: rgb(0.22, 0.13, 0.08), top: rgb(0.93, 0.67, 0.22), topDark: rgb(0.80, 0.52, 0.14),
                            bottom: rgb(0.24, 0.34, 0.56), shoes: rgb(0.95, 0.95, 0.95), scale: 0.88, kind: 2)
        case 3: return Look(skin: skins[1], hair: rgb(0.40, 0.24, 0.12), top: rgb(0.88, 0.16, 0.18), topDark: rgb(0.70, 0.10, 0.12),
                            bottom: rgb(0.97, 0.97, 0.97), shoes: rgb(0.20, 0.42, 0.92), scale: 0.72, kind: 3)
        case 4: return Look(skin: skins[2], hair: rgb(0.10, 0.08, 0.08), top: rgb(0.97, 0.97, 0.99), topDark: rgb(0.82, 0.85, 0.92),
                            bottom: rgb(0.17, 0.19, 0.27), shoes: rgb(0.10, 0.10, 0.10), scale: 0.97, kind: 4)
        case 5: return Look(skin: skins[0], hair: rgb(0.17, 0.10, 0.07), top: rgb(0.42, 0.58, 0.78), topDark: rgb(0.28, 0.43, 0.63),
                            bottom: rgb(0.13, 0.13, 0.15), shoes: rgb(0.78, 0.22, 0.26), scale: 0.9, kind: 5)
        case 6: return Look(skin: skins[2], hair: rgb(0.12, 0.09, 0.07), top: rgb(0.60, 0.62, 0.66), topDark: rgb(0.45, 0.47, 0.52),
                            bottom: rgb(0.19, 0.19, 0.21), shoes: rgb(0.96, 0.96, 0.96), scale: 0.94, kind: 6)
        default: return Look(skin: skins[1], hair: rgb(0.96, 0.96, 0.96), top: rgb(0.80, 0.72, 0.56), topDark: rgb(0.66, 0.58, 0.44),
                             bottom: rgb(0.42, 0.30, 0.22), shoes: rgb(0.26, 0.18, 0.14), scale: 0.92, kind: 7)
        }
    }

    enum Face { case waiting, happy, impatient, cross, delighted, talking }
    enum Arms { case down, crossed, holding }

    struct Person {
        var look: Int
        var x: CGFloat
        var feet: CGFloat = L.floorY
        /// -1 faces the furn (left), +1 walks away (right).
        var facing: CGFloat = -1
        var stride: CGFloat = 0
        var bob: CGFloat = 0
        var face: Face = .waiting
        var arms: Arms = .down
        var blink = false
        /// A head shake ("La2!"), in points.
        var shake: CGFloat = 0
        /// The front foot tapping (impatient), 0 ... 1.
        var tap: CGFloat = 0
        /// What they carry away: the topping's colour on the manousheh peeking out of its paper.
        var parcel: NSColor? = nil
    }

    private static func limb(_ a: CGPoint, _ b: CGPoint, width w: CGFloat, fill c: NSColor) {
        let p = NSBezierPath(); p.move(to: a); p.line(to: b)
        p.lineCapStyle = .round
        ink.setStroke(); p.lineWidth = w + 1.0; p.stroke()
        c.setStroke(); p.lineWidth = w; p.stroke()
    }

    /// Hair over the top of the head down to a hairline (clipped to the head).
    private static func hairCap(_ head: NSBezierPath, cy: CGFloat, color: NSColor, low: CGFloat = 0, part: Bool = false) {
        NSGraphicsContext.saveGraphicsState()
        head.addClip()
        let p = NSBezierPath()
        p.move(to: CGPoint(x: -5.6, y: cy + 1.8 + low))
        p.curve(to: CGPoint(x: part ? 0.6 : -0.4, y: cy - 2.4 + low), controlPoint1: CGPoint(x: -5.2, y: cy - 1.2 + low), controlPoint2: CGPoint(x: -2.8, y: cy - 2.6 + low))
        p.curve(to: CGPoint(x: 5.6, y: cy + (part ? -0.6 : 0.6) + low), controlPoint1: CGPoint(x: 2.2, y: cy - 2.3 + low), controlPoint2: CGPoint(x: 4.8, y: cy - 1.0 + low))
        p.line(to: CGPoint(x: 5.6, y: cy - 6)); p.line(to: CGPoint(x: -5.6, y: cy - 6)); p.close()
        solid(p, color.blended(withFraction: 0.18, of: .white) ?? color, color, line: 0)
        NSColor.white.withAlphaComponent(0.22).setFill()
        NSBezierPath(ovalIn: NSRect(x: -2.6, y: cy - 4.1, width: 3.4, height: 0.9)).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    static func drawPerson(_ p: Person) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let lk = look(p.look)
        g.saveGState()
        g.translateBy(x: p.x, y: p.feet)
        g.scaleBy(x: lk.scale * p.facing, y: lk.scale)
        defer { g.restoreGState() }
        NSColor.black.withAlphaComponent(0.22).setFill()
        NSBezierPath(ovalIn: NSRect(x: -5.4, y: -0.9, width: 10.8, height: 1.9)).fill()

        let top = -13.0 - p.bob, hem = -4.0 - p.bob
        // legs
        for s in [CGFloat(-1), 1] {
            let phase = s < 0 ? p.stride : -p.stride
            let dx = 1.4 * phase
            var lift = 1.2 * max(0, phase)
            if s > 0 { lift = max(lift, 1.3 * p.tap) }
            let foot = CGPoint(x: s * 1.9 + dx, y: -1.7 - lift)
            switch lk.kind {
            case 0: limb(CGPoint(x: s * 1.6, y: -3.6), foot, width: 1.9, fill: lk.skin.blended(withFraction: 0.35, of: rgb(0.3, 0.25, 0.3)) ?? lk.skin)
            case 3:
                limb(CGPoint(x: s * 1.9, y: -4.6), foot, width: 2.0, fill: lk.skin)
                limb(CGPoint(x: s * 1.9, y: -5.6 - p.bob), CGPoint(x: s * 2.0 + dx * 0.4, y: -4.0), width: 2.8, fill: lk.bottom)
            default: limb(CGPoint(x: s * 1.9, y: -4.9 - p.bob), foot, width: 2.6, fill: lk.bottom)
            }
            solid(NSBezierPath(ovalIn: NSRect(x: foot.x - 1.3, y: foot.y - 0.4, width: 3.6, height: 2.0)), lk.shoes, line: 0.5)
        }
        if lk.kind == 0 {
            // the long skirt
            let sk = NSBezierPath()
            sk.move(to: CGPoint(x: -4.4, y: hem - 1)); sk.line(to: CGPoint(x: -5.4, y: -3.0)); sk.line(to: CGPoint(x: 5.4, y: -3.0)); sk.line(to: CGPoint(x: 4.4, y: hem - 1)); sk.close()
            solid(sk, lk.bottom, lk.bottom.blended(withFraction: 0.25, of: .black), line: 0.55)
        }
        // a backpack on the student's back
        if lk.kind == 2 {
            let bp = NSBezierPath(roundedRect: NSRect(x: -7.6, y: top + 0.8, width: 4.4, height: 8.4), xRadius: 1.6, yRadius: 1.6)
            solid(bp, rgb(0.52, 0.34, 0.70), rgb(0.38, 0.22, 0.54), line: 0.55)
        }
        // the body
        let torso = NSBezierPath(roundedRect: NSRect(x: -4.8, y: top, width: 9.6, height: hem - top), xRadius: 2.2, yRadius: 2.2)
        solid(torso, lk.top, lk.topDark, line: 0.65)
        NSGraphicsContext.saveGraphicsState()
        torso.addClip()
        switch lk.kind {
        case 0:
            let v = NSBezierPath(); v.move(to: CGPoint(x: -1.8, y: top)); v.line(to: CGPoint(x: 1.8, y: top)); v.line(to: CGPoint(x: 0, y: top + 3.2)); v.close()
            lk.bottom.setFill(); v.fill()
            for k in 0..<3 { oval(NSRect(x: 0.9, y: top + 4 + CGFloat(k) * 1.6, width: 0.8, height: 0.8), rgb(0.95, 0.85, 0.6)) }
        case 1:
            var cx: CGFloat = -4.4
            while cx < 5 { fill(NSRect(x: cx, y: top, width: 0.45, height: hem - top), rgb(1, 1, 1, 0.22)); cx += 1.7 }
            var cy2 = top + 1
            while cy2 < hem { fill(NSRect(x: -5, y: cy2, width: 10, height: 0.45), rgb(1, 1, 1, 0.22)); cy2 += 1.7 }
        case 2, 6:
            line(CGPoint(x: -2.6, y: hem - 2.6), CGPoint(x: 2.6, y: hem - 2.6), lk.topDark.blended(withFraction: 0.3, of: .black)!, 0.4)
            line(CGPoint(x: -0.8, y: top + 0.5), CGPoint(x: -0.9, y: top + 3.2), .white, 0.4)
            line(CGPoint(x: 0.8, y: top + 0.5), CGPoint(x: 0.9, y: top + 3.2), .white, 0.4)
            if lk.kind == 2 { line(CGPoint(x: -3.4, y: top), CGPoint(x: -3.0, y: top + 6), rgb(0.38, 0.22, 0.54), 0.9) }
        case 3:
            fill(NSRect(x: -5, y: top + 3.2, width: 10, height: 1.0), .white)
            let v = NSBezierPath(); v.move(to: CGPoint(x: -1.5, y: top)); v.line(to: CGPoint(x: 1.5, y: top)); v.line(to: CGPoint(x: 0, y: top + 2)); v.close()
            NSColor.white.setFill(); v.fill()
        case 4:
            let tie = NSBezierPath()
            tie.move(to: CGPoint(x: -0.6, y: top + 0.6)); tie.line(to: CGPoint(x: 0.6, y: top + 0.6)); tie.line(to: CGPoint(x: 0.9, y: top + 6.4)); tie.line(to: CGPoint(x: 0, y: top + 7.4)); tie.line(to: CGPoint(x: -0.9, y: top + 6.4)); tie.close()
            rgb(0.16, 0.22, 0.46).setFill(); tie.fill()
            for s in [CGFloat(-1), 1] { let c = NSBezierPath(); c.move(to: CGPoint(x: 0, y: top + 0.5)); c.line(to: CGPoint(x: s * 2.2, y: top)); c.line(to: CGPoint(x: s * 1.8, y: top + 1.6)); c.close(); NSColor.white.setFill(); c.fill(); ink.withAlphaComponent(0.4).setStroke(); c.lineWidth = 0.3; c.stroke() }
        case 5:
            fill(NSRect(x: -1.3, y: top, width: 2.6, height: hem - top), rgb(0.97, 0.96, 0.94))
            for k in 0..<3 { oval(NSRect(x: 1.6, y: top + 2 + CGFloat(k) * 2, width: 0.7, height: 0.7), rgb(0.85, 0.75, 0.5)) }
        default:
            let v = NSBezierPath(); v.move(to: CGPoint(x: -2.2, y: top)); v.line(to: CGPoint(x: 2.2, y: top)); v.line(to: CGPoint(x: 0, y: top + 4.4)); v.close()
            rgb(0.95, 0.93, 0.88).setFill(); v.fill()
            line(CGPoint(x: -2.2, y: top), CGPoint(x: 0, y: top + 4.4), lk.topDark.blended(withFraction: 0.3, of: .black)!, 0.4)
            line(CGPoint(x: 2.2, y: top), CGPoint(x: 0, y: top + 4.4), lk.topDark.blended(withFraction: 0.3, of: .black)!, 0.4)
        }
        NSGraphicsContext.restoreGraphicsState()

        // arms
        let sleeve = lk.top
        for s in [CGFloat(-1), 1] {
            let shoulder = CGPoint(x: s * 4.4, y: top + 1.5)
            var hand: CGPoint
            switch p.arms {
            case .crossed: continue
            case .holding where s > 0: hand = CGPoint(x: 5.8, y: top + 5.0)
            default:
                let a = (12 + 22 * p.stride * s) * .pi / 180
                hand = CGPoint(x: shoulder.x + s * sin(abs(a)) * 5.0 + (s < 0 ? 0 : 0), y: shoulder.y + cos(a) * 5.0)
                hand.x = shoulder.x + s * 1.1 + 4.8 * sin(a) * (s > 0 ? 1 : 1)
            }
            limb(shoulder, hand, width: 2.3, fill: sleeve)
            solid(dot(hand, 1.25), lk.skin, line: 0.5)
            if lk.kind == 7 && s < 0 {
                // the masbaha, a loop of amber beads
                for k in 0..<7 {
                    let a = CGFloat(k) / 7 * 2 * .pi
                    oval(NSRect(x: hand.x - 0.45 + 1.0 * sin(a), y: hand.y + 1.6 + 1.5 * (1 - cos(a)) - 0.45, width: 0.9, height: 0.9), rgb(0.95, 0.62, 0.18))
                }
            }
            if p.arms == .holding && s > 0 { drawParcel(at: hand, topping: p.parcel) }
        }
        if p.arms == .crossed {
            // upper arms down the sides, the forearms crossed over the chest, hands tucked at the elbows
            for s in [CGFloat(-1), 1] { limb(CGPoint(x: s * 4.4, y: top + 1.5), CGPoint(x: s * 4.6, y: top + 5.6), width: 2.3, fill: sleeve) }
            limb(CGPoint(x: -4.5, y: top + 5.8), CGPoint(x: 3.2, y: top + 4.4), width: 2.2, fill: sleeve)
            solid(dot(CGPoint(x: 3.7, y: top + 4.3), 1.05), lk.skin, line: 0.45)
            limb(CGPoint(x: 4.5, y: top + 5.8), CGPoint(x: -3.2, y: top + 4.6), width: 2.2, fill: sleeve.blended(withFraction: 0.08, of: .white) ?? sleeve)
            solid(dot(CGPoint(x: -3.7, y: top + 4.5), 1.05), lk.skin, line: 0.45)
        }

        // the head
        let cy = -17.6 - p.bob
        g.saveGState()
        g.translateBy(x: p.shake, y: 0)
        let head = NSBezierPath(ovalIn: NSRect(x: -4.8, y: cy - 4.5, width: 9.6, height: 9.0))
        switch lk.kind {
        case 0:
            // a white headscarf round the face, draped to the shoulders
            let back = NSBezierPath(ovalIn: NSRect(x: -5.8, y: cy - 5.6, width: 11.6, height: 11.4))
            let drape = NSBezierPath(roundedRect: NSRect(x: -5.4, y: cy + 1.2, width: 10.8, height: 5.4), xRadius: 2.4, yRadius: 2.4)
            solid(drape, lk.hair, rgb(0.80, 0.80, 0.82), line: 0.55)
            solid(back, lk.hair, rgb(0.84, 0.84, 0.86), line: 0.6)
            let faceR = NSRect(x: -3.2, y: cy - 3.3, width: 7.4, height: 7.6)
            solid(NSBezierPath(ovalIn: faceR), lk.skin, lk.skin.blended(withFraction: 0.12, of: rgb(0.6, 0.3, 0.2)), line: 0.5)
            drawFace(p, cy: cy + 0.4, dx: 0.5)
            glasses(cy: cy + 0.4, dx: 0.5)
            g.restoreGState()
            return
        case 5:
            // curls behind
            for k in 0..<11 {
                let a = CGFloat(k) / 10 * 0.95 * .pi + 0.30 * .pi
                let r: CGFloat = 4.8 + hash(k, 3) * 0.8
                solid(dot(CGPoint(x: -0.9 + r * cos(a), y: cy - 0.2 - r * sin(a) * 0.95), 1.75), lk.hair, line: 0.4)
            }
            for k in 0..<4 { solid(dot(CGPoint(x: -4.4 - CGFloat(k) * 0.3, y: cy + 2.6 + CGFloat(k) * 1.5), 1.7), lk.hair, line: 0.4) }
        case 2:
            solid(dot(CGPoint(x: -1.8, y: cy - 4.9), 2.3), lk.hair, line: 0.5)
            fill(NSRect(x: -3.0, y: cy - 3.4, width: 2.4, height: 0.8), rgb(0.95, 0.40, 0.55))
        default: break
        }
        solid(head, lk.skin, lk.skin.blended(withFraction: 0.12, of: rgb(0.6, 0.3, 0.2)), line: 0.65)
        switch lk.kind {
        case 1:
            oval(NSRect(x: -5.0, y: cy - 1.0, width: 2.4, height: 3.6), lk.hair)
        case 2: hairCap(head, cy: cy, color: lk.hair, low: 0.4)
        case 3:
            hairCap(head, cy: cy, color: lk.hair, low: -0.2)
            let sp = NSBezierPath()
            sp.move(to: CGPoint(x: -4.4, y: cy - 2.6))
            for k in 0..<6 { sp.line(to: CGPoint(x: -3.8 + CGFloat(k) * 1.6, y: cy - 5.9 - CGFloat(k % 2) * 0.8)); sp.line(to: CGPoint(x: -3.0 + CGFloat(k) * 1.6, y: cy - 4.2)) }
            sp.line(to: CGPoint(x: 4.4, y: cy - 2.6)); sp.close()
            solid(sp, lk.hair, line: 0.45)
        case 4:
            hairCap(head, cy: cy, color: lk.hair, low: -0.6, part: true)
            for k in 0..<9 { oval(NSRect(x: -2.6 + CGFloat(k) * 0.7, y: cy + 3.0 + hash(k, 2) * 0.9, width: 0.3, height: 0.3), rgb(0.2, 0.12, 0.08, 0.45)) }
        case 5: hairCap(head, cy: cy, color: lk.hair, low: 0.2)
        case 6: hairCap(head, cy: cy, color: lk.hair, low: -0.9)
        case 7:
            // bald on top, white hair round the back and over the ears
            NSGraphicsContext.saveGraphicsState()
            head.addClip()
            let ring = NSBezierPath()
            ring.move(to: CGPoint(x: -5.2, y: cy - 1.6))
            ring.curve(to: CGPoint(x: -3.4, y: cy + 3.2), controlPoint1: CGPoint(x: -4.2, y: cy - 0.6), controlPoint2: CGPoint(x: -3.6, y: cy + 1.4))
            ring.line(to: CGPoint(x: -5.6, y: cy + 4.0)); ring.close()
            solid(ring, lk.hair, rgb(0.82, 0.82, 0.84), line: 0)
            NSGraphicsContext.restoreGraphicsState()
            oval(NSRect(x: -2.2, y: cy - 4.0, width: 3.0, height: 1.0), rgb(1, 1, 1, 0.45))
            for s in [CGFloat(-1), 1] { line(CGPoint(x: s * 1.9 + 0.45 - 0.9, y: cy - 0.35), CGPoint(x: s * 1.9 + 0.45 + 0.9, y: cy - 0.35), rgb(0.9, 0.9, 0.9), 0.7) }
        default: break
        }
        drawFace(p, cy: cy, dx: 0.45)
        switch lk.kind {
        case 1:
            // the flat cap, its peak to the front, and a moustache
            let cap = NSBezierPath()
            cap.move(to: CGPoint(x: -5.3, y: cy - 0.8))
            cap.curve(to: CGPoint(x: 4.6, y: cy - 1.9), controlPoint1: CGPoint(x: -5.4, y: cy - 6.6), controlPoint2: CGPoint(x: 3.4, y: cy - 7.0))
            cap.line(to: CGPoint(x: 7.4, y: cy - 1.0))
            cap.curve(to: CGPoint(x: -5.3, y: cy - 0.8), controlPoint1: CGPoint(x: 3.4, y: cy - 0.4), controlPoint2: CGPoint(x: -1.6, y: cy - 1.6))
            cap.close()
            solid(cap, rgb(0.52, 0.40, 0.28), rgb(0.38, 0.28, 0.19), line: 0.55)
            moustache(cy: cy, color: rgb(0.30, 0.24, 0.20))
        case 6:
            let cap = NSBezierPath()
            cap.move(to: CGPoint(x: -4.9, y: cy - 1.8))
            cap.curve(to: CGPoint(x: 4.7, y: cy - 2.0), controlPoint1: CGPoint(x: -4.6, y: cy - 7.2), controlPoint2: CGPoint(x: 4.2, y: cy - 7.2))
            cap.curve(to: CGPoint(x: -4.9, y: cy - 1.8), controlPoint1: CGPoint(x: 1.6, y: cy - 1.2), controlPoint2: CGPoint(x: -1.6, y: cy - 1.2))
            cap.close()
            solid(cap, rgb(0.20, 0.58, 0.44), rgb(0.12, 0.42, 0.32), line: 0.55)
            let brim = NSBezierPath()
            brim.move(to: CGPoint(x: -4.4, y: cy - 2.6)); brim.line(to: CGPoint(x: -7.8, y: cy - 1.4)); brim.line(to: CGPoint(x: -4.6, y: cy - 1.0)); brim.close()
            solid(brim, rgb(0.12, 0.42, 0.32), line: 0.5)
        case 7:
            moustache(cy: cy, color: rgb(0.97, 0.97, 0.97))
            glasses(cy: cy, dx: 0.45)
        default: break
        }
        g.restoreGState()
    }

    private static func moustache(cy: CGFloat, color: NSColor) {
        // a thick moustache under the nose, its ends turned down, above the mouth
        let m = NSBezierPath()
        let y = cy + 2.45
        m.move(to: CGPoint(x: -1.5, y: y + 0.7))
        m.curve(to: CGPoint(x: 0.45, y: y - 0.35), controlPoint1: CGPoint(x: -1.2, y: y - 0.2), controlPoint2: CGPoint(x: -0.4, y: y - 0.45))
        m.curve(to: CGPoint(x: 2.4, y: y + 0.7), controlPoint1: CGPoint(x: 1.3, y: y - 0.45), controlPoint2: CGPoint(x: 2.1, y: y - 0.2))
        m.curve(to: CGPoint(x: 0.45, y: y + 0.25), controlPoint1: CGPoint(x: 1.8, y: y + 0.45), controlPoint2: CGPoint(x: 1.1, y: y + 0.25))
        m.curve(to: CGPoint(x: -1.5, y: y + 0.7), controlPoint1: CGPoint(x: -0.2, y: y + 0.25), controlPoint2: CGPoint(x: -0.9, y: y + 0.45))
        m.close()
        solid(m, color, line: 0.3)
    }

    private static func glasses(cy: CGFloat, dx: CGFloat) {
        ink.setStroke()
        for s in [CGFloat(-1), 1] {
            let r = dot(CGPoint(x: s * 1.9 + dx, y: cy + 1.2), 1.35)
            r.lineWidth = 0.5; r.stroke()
        }
        line(CGPoint(x: -0.5 + dx, y: cy + 1.1), CGPoint(x: 0.5 + dx, y: cy + 1.1), ink, 0.45)
    }

    private static func drawFace(_ p: Person, cy: CGFloat, dx: CGFloat) {
        let faceInk = rgb(0.20, 0.07, 0.14)
        let ey = cy + 1.2, ex: CGFloat = 1.9
        faceInk.setFill(); faceInk.setStroke()
        switch p.face {
        case .happy, .delighted:
            for s in [CGFloat(-1), 1] {
                let a = NSBezierPath()
                a.move(to: CGPoint(x: s * ex + dx - 0.9, y: ey + 0.35))
                a.curve(to: CGPoint(x: s * ex + dx + 0.9, y: ey + 0.35), controlPoint1: CGPoint(x: s * ex + dx - 0.4, y: ey - 0.9), controlPoint2: CGPoint(x: s * ex + dx + 0.4, y: ey - 0.9))
                a.lineWidth = 0.65; a.lineCapStyle = .round; a.stroke()
            }
        default:
            for s in [CGFloat(-1), 1] {
                if p.blink {
                    line(CGPoint(x: s * ex + dx - 0.7, y: ey), CGPoint(x: s * ex + dx + 0.7, y: ey), faceInk, 0.5)
                } else {
                    faceInk.setFill()
                    NSBezierPath(ovalIn: NSRect(x: s * ex + dx - 0.75, y: ey - 0.8, width: 1.5, height: 1.6)).fill()
                    NSColor.white.setFill()
                    NSBezierPath(ovalIn: NSRect(x: s * ex + dx - 0.05, y: ey - 0.65, width: 0.5, height: 0.5)).fill()
                }
            }
            if p.face == .impatient || p.face == .cross || p.face == .talking {
                for s in [CGFloat(-1), 1] {
                    let inner = p.face == .cross ? CGFloat(1.0) : -0.3
                    line(CGPoint(x: s * (ex + 1.2) + dx, y: ey - 2.0), CGPoint(x: s * (ex - 0.8) + dx, y: ey - 2.0 + inner * 0.8), faceInk, 0.6)
                }
            }
        }
        // cheeks
        let blush = p.face == .cross ? rgb(1.0, 0.35, 0.35, 0.8) : rgb(1.0, 0.60, 0.70, p.face == .delighted ? 0.95 : 0.7)
        blush.setFill()
        for s in [CGFloat(-1), 1] { NSBezierPath(ovalIn: NSRect(x: s * 3.1 + dx - 0.75, y: ey + 1.0, width: 1.5, height: 0.9)).fill() }
        let my = cy + 3.2
        faceInk.setFill(); faceInk.setStroke()
        switch p.face {
        case .happy:
            let m = NSBezierPath(); m.move(to: CGPoint(x: dx - 1.0, y: my)); m.line(to: CGPoint(x: dx + 1.0, y: my))
            m.curve(to: CGPoint(x: dx - 1.0, y: my), controlPoint1: CGPoint(x: dx + 0.9, y: my + 1.5), controlPoint2: CGPoint(x: dx - 0.9, y: my + 1.5)); m.fill()
        case .delighted:
            let m = NSBezierPath(); m.move(to: CGPoint(x: dx - 1.4, y: my - 0.2)); m.line(to: CGPoint(x: dx + 1.4, y: my - 0.2))
            m.curve(to: CGPoint(x: dx - 1.4, y: my - 0.2), controlPoint1: CGPoint(x: dx + 1.3, y: my + 2.0), controlPoint2: CGPoint(x: dx - 1.3, y: my + 2.0)); m.fill()
            rgb(1, 0.5, 0.55).setFill(); NSBezierPath(ovalIn: NSRect(x: dx - 0.6, y: my + 0.6, width: 1.2, height: 0.7)).fill()
        case .waiting:
            let m = NSBezierPath(); m.move(to: CGPoint(x: dx - 0.8, y: my)); m.curve(to: CGPoint(x: dx + 0.8, y: my), controlPoint1: CGPoint(x: dx - 0.3, y: my + 0.7), controlPoint2: CGPoint(x: dx + 0.3, y: my + 0.7))
            m.lineWidth = 0.6; m.lineCapStyle = .round; m.stroke()
        case .impatient:
            line(CGPoint(x: dx - 0.8, y: my + 0.3), CGPoint(x: dx + 0.8, y: my + 0.3), faceInk, 0.6)
        case .cross:
            let m = NSBezierPath(); m.move(to: CGPoint(x: dx - 0.9, y: my + 0.7)); m.curve(to: CGPoint(x: dx + 0.9, y: my + 0.7), controlPoint1: CGPoint(x: dx - 0.4, y: my - 0.1), controlPoint2: CGPoint(x: dx + 0.4, y: my - 0.1))
            m.lineWidth = 0.6; m.lineCapStyle = .round; m.stroke()
        case .talking:
            NSBezierPath(ovalIn: NSRect(x: dx - 0.6, y: my - 0.3, width: 1.2, height: 1.3)).fill()
        }
    }

    /// A person from a picture of them in that pose (the stride, the bob, the tap and the shake in small steps).
    static func drawPersonSprite(_ p: Person) {
        var q = p
        q.stride = (p.stride * 8).rounded() / 8
        q.bob = (p.bob * 8).rounded() / 8
        q.tap = (p.tap * 6).rounded() / 6
        q.shake = (p.shake * 8).rounded() / 8
        let parcel: Int = p.parcel.map { c in
            let k = c.usingColorSpace(.sRGB) ?? c
            return Int(k.redComponent * 255) << 16 | Int(k.greenComponent * 255) << 8 | Int(k.blueComponent * 255)
        } ?? -1
        let key = SpriteKey(k0: 2, k1: p.look, k2: faceCode(p.face), k3: p.arms == .down ? 0 : p.arms == .crossed ? 1 : 2, k4: p.facing > 0 ? 1 : 0,
                            k5: p.blink ? 1 : 0, k6: Int(q.stride * 8) + 100 * Int(q.bob * 8), k7: Int(q.tap * 6), k8: Int(q.shake * 8), k9: parcel)
        q.x = 0; q.feet = 0
        sprite(key, at: CGPoint(x: p.x, y: p.feet), rect: NSRect(x: -12, y: -26, width: 24, height: 28)) { drawPerson(q) }
    }

    static func faceCode(_ f: Face) -> Int {
        switch f { case .waiting: return 0; case .happy: return 1; case .impatient: return 2; case .cross: return 3; case .delighted: return 4; case .talking: return 5 }
    }

    /// A manousheh folded into brown paper, the way it is handed over the counter.
    static func drawParcel(at h: CGPoint, topping: NSColor?) {
        let top = NSBezierPath(ovalIn: NSRect(x: h.x - 2.3, y: h.y - 5.2, width: 5.2, height: 2.2))
        solid(top, bakeColor(0.6), line: 0.4)
        if let c = topping { oval(NSRect(x: h.x - 1.5, y: h.y - 4.9, width: 3.6, height: 1.4), c) }
        let cone = NSBezierPath()
        cone.move(to: CGPoint(x: h.x - 2.4, y: h.y - 4.0)); cone.line(to: CGPoint(x: h.x + 3.0, y: h.y - 4.2)); cone.line(to: CGPoint(x: h.x + 0.9, y: h.y + 2.0)); cone.close()
        solid(cone, rgb(0.82, 0.66, 0.45), kraft, line: 0.45)
        solid(dot(h, 1.2), skins[0], line: 0.45)
    }

    // MARK: The queue

    static func drawCustomers(_ e: E, t: Double) {
        guard e.phase != .title else { return }
        let W = e.layout.width
        for c in e.customers.sorted(by: { e.x($0, at: t) > e.x($1, at: t) }) {
            let x = e.x(c, at: t)
            guard x < W + 12 else { continue }
            var p = Person(look: c.look, x: x)
            let walking = e.walking(c, at: t)
            switch c.mood {
            case .waiting:
                let left = (c.leavesAt - t) / c.patience
                p.face = left > 0.5 ? (t - c.arrived < 4 ? .happy : .waiting) : left > 0.25 ? .impatient : .cross
                if left <= 0.5 && !walking { p.arms = .crossed }
                if left <= 0.25 && !walking { p.tap = max(0, CGFloat(sin(t * 9 + Double(c.id)))) }
            case .leaving(let happy):
                p.facing = t >= c.walkAt ? 1 : -1
                p.face = happy ? (c.stars == 3 ? .delighted : .happy) : .cross
                if happy {
                    p.arms = .holding
                    if let pie = e.pies.first(where: { $0.place == .served(c.id) }) {
                        let main = E.Topping.allCases.max { pie.cover[$0.rawValue].reduce(0, +) < pie.cover[$1.rawValue].reduce(0, +) } ?? .zaatar
                        p.parcel = baked(toppingColors(main).wash, main, 0.6)
                    }
                }
            }
            if walking {
                let ph = Double(abs(x - c.fromX)) / 6.5
                p.stride = CGFloat(sin(ph * .pi))
                p.bob = abs(CGFloat(sin(ph * .pi))) * 0.5
            }
            let said = t - c.saidAt
            if said >= 0 && said < 1.0 {
                switch c.said {
                case .raw, .notMine: p.face = .talking; p.shake = CGFloat(sin(said * 22)) * 0.7 * CGFloat(1 - said)
                case .stars: if said < 0.4 { p.bob += 1.6 * CGFloat(sin(.pi * said / 0.4)) }
                default: break
                }
            }
            p.blink = (t + Double(c.id) * 1.37).truncatingRemainder(dividingBy: 3.6) < 0.12
            drawPersonSprite(p)
        }
    }

    // MARK: Words that pop up

    static func bubble(_ s: String, at p: CGPoint, age: Double, life: Double, tailRight: Bool = true) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let k = 0.6 + 0.4 * backOut(CGFloat(age / 0.18))
        let fade = 1 - smooth((age - (life - 0.3)) / 0.3)
        let size = (s as NSString).size(withAttributes: [.font: bubbleFont])
        g.saveGState()
        g.setAlpha(fade)
        g.translateBy(x: p.x, y: p.y); g.scaleBy(x: k, y: k)
        let r = NSRect(x: -size.width / 2 - 2, y: -size.height / 2 - 0.4, width: size.width + 4, height: size.height + 0.8)
        let tail = NSBezierPath()
        let tx: CGFloat = tailRight ? r.maxX - 3 : r.minX + 3
        tail.move(to: CGPoint(x: tx - 1.2, y: r.maxY - 0.3)); tail.line(to: CGPoint(x: tx + (tailRight ? 2.2 : -2.2), y: r.maxY + 2.0)); tail.line(to: CGPoint(x: tx + 1.2, y: r.maxY - 0.3)); tail.close()
        NSColor.white.setFill(); tail.fill()
        round(r, r.height / 2, .white)
        text(s, font: bubbleFont, color: ink, x: 0, midY: 0, align: 0.5)
        g.restoreGState()
    }

    static func word(_ s: String, x: CGFloat, y: CGFloat, age: Double, color: NSColor, W: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext, age < 1.3 else { return }
        let rise = 1 - pow(1 - min(CGFloat(age / 1.0), 1), 2)
        let fade = 1 - smooth((age - 0.85) / 0.4)
        let k = 0.5 + 0.5 * backOut(CGFloat(age / 0.18))
        let w = width(s, popFont)
        let cx = min(max(x, L.backWidth + 4 + w / 2), W - 4 - w / 2)
        g.saveGState()
        g.translateBy(x: cx, y: y - 2.5 * rise); g.scaleBy(x: k, y: k)
        outlined(s, font: popFont, color: color.withAlphaComponent(fade), edge: ink.withAlphaComponent(0.9 * fade), x: 0, midY: 0, align: 0.5)
        g.restoreGState()
    }

    static func drawPopup(_ e: E, _ p: E.Popup, t: Double) {
        let a = t - p.at
        guard a >= 0, a < 1.8 else { return }
        let W = e.layout.width
        let bx = min(max(p.x - 9, e.layout.street.minX - 6), W - 22)
        switch p.kind {
        case .yalla: word("Yalla!", x: p.x, y: 8.5, age: a, color: gold, W: W)
        case .stars(let n):
            let k = backOut(CGFloat(a / 0.25))
            let rise = CGFloat(min(a, 1.2)) * 1.5
            let fade = 1 - smooth((a - 1.3) / 0.45)
            let x0 = min(p.x, W - 4 - CGFloat(n) * 4.5) - CGFloat(n - 1) * 2.4
            for i in 0..<n {
                let c = CGPoint(x: x0 + CGFloat(i) * 4.8, y: 6.4 - rise - (i == 1 ? 0.8 : 0))
                let s = star(c, 2.3 * k)
                gold.withAlphaComponent(fade).setFill(); s.fill()
                ink.withAlphaComponent(0.8 * fade).setStroke(); s.lineWidth = 0.45; s.stroke()
            }
            if a < 1.6 { bubble(n == 3 ? "Sahtein!" : n == 2 ? "Tayyib!" : "Mashi...", at: CGPoint(x: bx - 4, y: 9.5), age: a, life: 1.6) }
        case .raw: bubble("Ni2a!", at: CGPoint(x: bx, y: 6.5), age: a, life: 1.4)
        case .notMine: bubble("La2, mish hayda!", at: CGPoint(x: bx - 8, y: 6.5), age: a, life: 1.5)
        case .burnt: word("Ya 7aram!", x: p.x, y: 8.0, age: a, color: rgb(1, 0.55, 0.5), W: W)
        case .walkedOut: bubble("Yalla bye!", at: CGPoint(x: bx, y: 6.5), age: a, life: 1.6)
        case .miaw:
            if a < 1.5 {
                let fade = 1 - smooth((a - 1.0) / 0.5)
                outlined("miaw ♥", font: rounded(5.5, .bold), color: rgb(1, 0.8, 0.85, fade), edge: ink.withAlphaComponent(0.8 * fade), x: p.x, midY: 19 - CGFloat(a) * 3, align: 0.5)
            }
        case .ovenFull: bubble("the oven is full", at: CGPoint(x: p.x, y: 7), age: a, life: 1.2)
        case .stretchFirst: bubble("stretch it first ↔", at: CGPoint(x: p.x, y: 8), age: a, life: 1.4)
        case .none: break
        }
    }

    // MARK: Help on the first days

    static func hint(_ e: E, _ wanted: Set<ManakishHint>) -> (ManakishHint, CGFloat)? {
        guard e.phase == .playing, !wanted.isEmpty else { return nil }
        let L0 = e.layout, t = e.now
        if wanted.contains(.out), let p = e.pies.first(where: { if case .oven = $0.place { return E.stage(e.bake($0, at: t)) == .perfect }; return false }) {
            return (.out, e.x(p, at: t))
        }
        if wanted.contains(.serve), e.pies.contains(where: { p in
            var out = false
            if case .pass = p.place { out = true }
            if case .held = p.place, p.origin != .station { out = true }
            guard out, E.stage(p.bakeBase) != .raw, case .order(let o) = E.kind(p) else { return false }
            return e.waiting.contains { $0.order == o }
        }) { return (.serve, L0.street.minX - 4) }
        if let s = e.stationPie, s.place == .station {
            let working = e.holds.values.contains { if case .stretch = $0.grab { return true }; if case .bowl = $0.grab { return true }; return false }
            if working { return nil }
            if s.stretch < 1 { return wanted.contains(.stretch) ? (.stretch, L0.stationX) : nil }
            if E.kind(s) == .plain { return wanted.contains(.top) ? (.top, L0.mouth.minX + 70) : nil }
            if wanted.contains(.oven), L0.slots.indices.contains(where: { e.ovenPie($0) == nil }) { return (.oven, L0.station.maxX) }
        }
        return nil
    }

    static func hintText(_ h: ManakishHint, _ e: E) -> String {
        switch h {
        case .stretch: return "↔ drag across the dough to stretch it"
        case .top:
            // the oldest order on the board, by name
            switch e.waiting.first?.order {
            case .zaatar?: return "← drag the za'atar bowl over the dough"
            case .jebneh?: return "← drag the cheese bowl over the dough"
            case .lahm?: return "← drag the lahm bi ajeen bowl over the dough"
            case .kishk?: return "← drag the kishk bowl over the dough"
            case .nosNos?: return "← half-half: za'atar on one half, cheese on the other"
            case nil: return "← drag a bowl over the dough"
            }
        case .oven: return "now slide it into the oven →"
        case .out: return "golden! drag it out"
        case .serve: return "→ slide it to the customer"
        }
    }

    static func drawHints(_ e: E, _ wanted: Set<ManakishHint>, t: Double) {
        guard let (h, x) = hint(e, wanted) else { return }
        let s = hintText(h, e)
        let w = width(s, hintFont) + 10
        let W = e.layout.width
        let cx = min(max(x, L.backWidth + 4 + w / 2), W - 4 - w / 2)
        let pulse = 0.82 + 0.18 * CGFloat(sin(t * 4))
        let r = NSRect(x: cx - w / 2, y: 2.2, width: w, height: 9.4)
        round(r, 4.7, rgb(0.07, 0.03, 0.02, 0.86))
        let rim = NSBezierPath(roundedRect: r.insetBy(dx: 0.3, dy: 0.3), xRadius: 4.4, yRadius: 4.4)
        gold.withAlphaComponent(0.6 * pulse).setStroke(); rim.lineWidth = 0.6; rim.stroke()
        text(s, font: hintFont, color: rgb(1, 0.95, 0.82, pulse), x: cx, midY: r.midY, align: 0.5)
    }

    // MARK: The title, the end of the day, a pause

    /// The furn on the title screen: a golden one baking, one on the pass, a neighbour waiting.
    static func drawTitleProps(_ L0: L) {
        var a = E.Pie(id: 7, place: .oven(0), placedAt: 0)
        a.stretch = 1
        a.cover[E.Topping.jebneh.rawValue] = [Double](repeating: 1.4, count: L.bins)
        drawDough(a, x: L0.slots[0], y: L.pieY, D: L0.pieD, H: L0.pieH, width: L0.pieD, bake: 0.6, t: 0, inOven: true)
        var b = E.Pie(id: 8, place: .oven(1), placedAt: 0)
        b.stretch = 1
        b.cover[E.Topping.zaatar.rawValue] = (0..<L.bins).map { $0 < L.bins / 2 ? 1.5 : 0 }
        b.cover[E.Topping.jebneh.rawValue] = (0..<L.bins).map { $0 >= L.bins / 2 ? 1.4 : 0 }
        drawDough(b, x: L0.slots[1], y: L.pieY, D: L0.pieD, H: L0.pieH, width: L0.pieD, bake: 0.3, t: 0, inOven: true)
        var c = E.Pie(id: 9, place: .pass(0), placedAt: 0)
        c.stretch = 1
        c.cover[E.Topping.zaatar.rawValue] = [Double](repeating: 1.5, count: L.bins)
        drawDough(c, x: L0.passSlots[0], y: L.pieY, D: L0.pieD, H: L0.pieH, width: L0.pieD, bake: 0.62, t: 0, inOven: false)
        if let q = L0.queue.first { drawPersonSprite(Person(look: 1, x: q, face: .happy)) }
        if L0.queue.count > 1 { drawPersonSprite(Person(look: 3, x: L0.queue[1], face: .happy)) }
    }

    static func pill(_ r: NSRect) {
        round(r, r.height / 2, rgb(0.07, 0.03, 0.02, 0.84))
        let rim = NSBezierPath(roundedRect: r.insetBy(dx: 0.3, dy: 0.3), xRadius: r.height / 2 - 0.3, yRadius: r.height / 2 - 0.3)
        gold.withAlphaComponent(0.35).setStroke(); rim.lineWidth = 0.6; rim.stroke()
    }

    static func drawTitle(_ e: E, width W: CGFloat) {
        let title = "🍕 Manakish Bakery — stretch, top, bake"
        let bestS = e.best > 0 ? "best ★ \(e.best)" : "tap to open the furn"
        var font = titleFont
        let x0: CGFloat = 36
        func total(_ f: NSFont) -> CGFloat { width(title, f) + 14 + 6 + width(bestS, smallFont) + 14 }
        while font.pointSize > 9.5, x0 + total(font) > W - 8 {
            font = rounded(font.pointSize - 0.5, .bold)
        }
        let tw = width(title, font)
        let r = NSRect(x: x0 - 4, y: 8.4, width: tw + 14, height: 14)
        pill(r)
        text(title, font: font, color: .white, x: r.minX + 7, midY: r.midY)
        let bw = width(bestS, smallFont) + 14
        let br = NSRect(x: r.maxX + 6, y: 9.4, width: bw, height: 12)
        pill(br)
        text(bestS, font: smallFont, color: e.best > 0 ? gold : NSColor.white.withAlphaComponent(0.85), x: br.midX, midY: br.midY, align: 0.5)
    }

    /// The end card moves this long after the last mistake (it pops in, NEW BEST twinkles, the hint to play again
    /// pulses twice and ends lit), then holds still: the view stops its clock there.
    static let overSettles = E.restartDelay + 3.2

    static func drawOver(_ e: E, width W: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let a = e.now - e.overAt
        let k = backOut(CGFloat((a - 0.35) / 0.3))
        guard k > 0.01 else { return }
        let fresh = e.newBest
        let head = fresh ? "Ya 3ayni! NEW BEST" : "Khalas!"
        let line2 = "★ \(e.score)"
        let line3 = fresh ? "" : "best ★ \(e.best)"
        var stats = "\(e.served) served"
        if e.threeStars > 0 { stats += " · \(e.threeStars) perfect" }
        if e.burnt > 0 { stats += " · \(e.burnt) burnt" }
        if e.walkedOut > 0 { stats += " · \(e.walkedOut) walked out" }
        let hw = width(head, bigFont), w2 = width(line2, bigFont), w3 = line3.isEmpty ? 0 : width(line3, smallFont), w4 = width(stats, smallFont)
        let x0: CGFloat = 36
        let again = "tap to bake again"
        let aw = width(again, smallFont) + 14
        let room = W - x0 - aw - 16
        var parts: [(String, NSFont, NSColor, CGFloat)] = [(head, bigFont, fresh ? gold : .white, hw), (line2, bigFont, gold, w2)]
        if !line3.isEmpty { parts.append((line3, smallFont, NSColor.white.withAlphaComponent(0.8), w3)) }
        var used = parts.reduce(0) { $0 + $1.3 } + CGFloat(parts.count - 1) * 10
        if used + 12 + w4 <= room { parts.append((stats, smallFont, NSColor.white.withAlphaComponent(0.7), w4)); used += 12 + w4 }
        g.saveGState()
        g.setAlpha(min(1, k))
        let r = NSRect(x: x0 - 4, y: 8.2, width: used + 14, height: 14.4)
        pill(r)
        var x = r.minX + 7
        for (s, f, c, w) in parts {
            text(s, font: f, color: c, x: x, midY: r.midY + (f === smallFont ? 0.4 : 0))
            x += w + (s == head ? 10 : 12)
        }
        g.restoreGState()
        if fresh {
            for (i, sx) in [x0, x0 + hw * 0.5, x0 + hw].enumerated() {
                let age = CGFloat((a + Double(i) * 0.3).truncatingRemainder(dividingBy: 0.9))
                guard a - Double(age) + 0.82 <= overSettles else { continue }
                MascotArt.drawSparkles(age: age, feet: CGPoint(x: sx, y: 27), scale: 0.55)
            }
        }
        if e.canRestart {
            let blink = a < overSettles ? 0.55 + 0.45 * CGFloat(cos((a - E.restartDelay) * .pi)) : 1
            let ar = NSRect(x: W - aw - 6, y: 9.4, width: aw, height: 12)
            pill(ar)
            text(again, font: smallFont, color: NSColor.white.withAlphaComponent(blink), x: ar.midX, midY: ar.midY, align: 0.5)
        }
    }

    static func drawCarryOn(_ W: CGFloat) {
        let s = "Paused — tap to carry on"
        let w = width(s, titleFont) + 18
        let r = NSRect(x: (W - w) / 2, y: 8.2, width: w, height: 14)
        pill(r)
        text(s, font: titleFont, color: .white, x: r.midX, midY: r.midY, align: 0.5)
    }
}

// MARK: - The view on the bar

/// Manakish Bakery, the whole view: a ‹ at the left end (its 28 pt; a tap there calls onExit at any time) and the furn in
/// the rest. Lay it out at any width from 572 to 1000 pt, 30 pt tall. It takes its own touches and taps.
///
/// The app makes it with `ManakishView()` and nothing else: that is the convenience init below, which goes through
/// init(frame:), where ALL the setup is (v1.38's Heartbeat was built through an init that skipped its setup and took no
/// taps). It asks the bar for the touches themselves (allowedTouchTypes .direct: on her bar they arrive, the piano logged
/// "piano: touch-down input works"), so every drag is followed as it happens; the button's release action stays as the
/// fallback and ManakishInput makes sure a finger acts once. Costs nothing unless a day is on: 60 fps while one is played
/// and while the end card moves (ManakishArt.overSettles), nothing on the title screen, nothing while it waits for a tap
/// after a pause, nothing at all while `paused`.
final class ManakishView: NSButton {

    static let bestKey = "game.manakish.best"
    static let learnedKey = "game.manakish.learned"
    /// What the full bar gives on her Mac (the disco's width). Anything from 572 works.
    static let preferredWidth: CGFloat = 988
    static let minimumWidth: CGFloat = 572
    static let fps: Double = 60
    /// The first days show a hint for each step until she has done it this many times.
    static let hintRuns = 2

    /// Ask the bar for its touches (drags). If that ever upset the button's own release taps on the real bar, false here
    /// goes back to taps alone (the game still plays: a tap stretches, sprinkles, slides in, takes out, serves).
    static var asksForTouches = true
    /// What touch input this app has seen, for the log (once per launch each).
    static var sawTouchDown = false
    static var sawMoves = false
    static var toldReleaseFirst = false
    static var toldReleaseOnly = false
    static var toldNoPosition = false

    let engine: ManakishEngine

    /// Where the best day and the hints learned are kept (the preview swaps in a store of its own).
    var defaults: UserDefaults = .standard {
        didSet { engine.loadBest(defaults.integer(forKey: Self.bestKey)); learned = Self.loadLearned(defaults) }
    }
    var onExit: (() -> Void)?
    var onTouch: (() -> Void)?
    var onHaptic: ((Bool) -> Void)?
    /// Where transitions are written (a day's start and end, pauses, what input the bar gives). Tests replace it.
    var log: (String) -> Void = { Log.write($0) }
    /// The clock (the preview drives it and calls tick() itself).
    var now: () -> CFTimeInterval = { CACurrentMediaTime() }

    /// Frames drawn since the view was made (counted at the top of draw): on the real bar, the proof it is on screen.
    private(set) var framesDrawn = 0
    private var timer: Timer?
    private(set) var input = ManakishInput()
    /// The game clock stops while the view is away mid-day, and until she taps to carry on.
    private var frozenTotal = 0.0
    private var frozenSince: Double?
    private(set) var learned: [Int]
    private var releaseTaps = 0

    /// True whenever the view is not on screen: no timers at all. A day in progress waits (its clock stopped) and
    /// asks for a tap to carry on when she is back.
    var paused = true {
        didSet {
            guard paused != oldValue else { return }
            if paused {
                if engine.phase == .playing && frozenSince == nil {
                    engine.cancelAll(at: gameClock())
                    frozenSince = now()
                    engine.held = true
                    log("manakish: paused mid-day at \(Int(engine.gameTime)) s, ★ \(engine.score)")
                }
                input = ManakishInput()
            } else {
                engine.advance(to: gameClock())
            }
            updateTimer()
            needsDisplay = true
        }
    }

    /// The running clock's period (nil: no timer). For the preview.
    var frameInterval: TimeInterval? { timer?.timeInterval }
    /// The hints still to show.
    var hints: Set<ManakishHint> { Set(ManakishHint.allCases.filter { learned[$0.rawValue] < Self.hintRuns }) }

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: ManakishLayout.height) }

    /// ALL the setup is here: the app builds the view with `ManakishView()` (the convenience init below), and any other
    /// way in (NSButton's own initializers) lands here too, so the button always has its action.
    override init(frame frameRect: NSRect) {
        engine = ManakishEngine(width: max(frameRect.width, ManakishView.minimumWidth),
                                best: UserDefaults.standard.integer(forKey: ManakishView.bestKey))
        learned = Self.loadLearned(.standard)
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
        if Self.asksForTouches { allowedTouchTypes = [.direct] }
        engine.onBest = { [weak self] best in
            guard let self else { return }
            self.defaults.set(best, forKey: ManakishView.bestKey)
        }
        engine.onEvent = { [weak self] in self?.heard($0) }
    }

    required init?(coder: NSCoder) { fatalError("ManakishView is made in code") }

    /// What the app calls: `ManakishView()`.
    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: ManakishView.preferredWidth, height: ManakishLayout.height))
    }

    deinit { timer?.invalidate() }

    private static func loadLearned(_ d: UserDefaults) -> [Int] {
        var a = (d.array(forKey: learnedKey) as? [Int]) ?? []
        while a.count < ManakishHint.allCases.count { a.append(0) }
        return a
    }

    private func learn(_ h: ManakishHint) {
        guard learned[h.rawValue] < Self.hintRuns else { return }
        learned[h.rawValue] += 1
        defaults.set(learned, forKey: Self.learnedKey)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if newSize.width >= 300 { engine.width = newSize.width }
    }

    /// The game's clock: the view's, less the time it stood still.
    func gameClock() -> Double {
        if let f = frozenSince { return f - frozenTotal }
        return now() - frozenTotal
    }

    // MARK: Input: the touches (drags), and the button's release (taps; and the same finger again, recognised)

    override func touchesBegan(with event: NSEvent) {
        super.touchesBegan(with: event)
        touchDown(event.touches(matching: .began, in: self).map { (x: $0.location(in: self).x, id: Self.identity($0)) })
    }

    override func touchesMoved(with event: NSEvent) {
        super.touchesMoved(with: event)
        touchMove(event.touches(matching: .moved, in: self).map { (x: $0.location(in: self).x, id: Self.identity($0)) })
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
        if !Self.sawTouchDown { Self.sawTouchDown = true; log("manakish: touch-down input works") }
        onTouch?()
        let t = gameClock()
        for tc in list {
            let k = input.began(id: tc.id, x: tc.x, at: now())
            if paused { continue }
            engine.begin(k, x: tc.x, at: t)
        }
        afterInput()
    }

    /// Fingers moved (the preview calls this directly).
    func touchMove(_ list: [(x: CGFloat, id: AnyHashable?)]) {
        guard !list.isEmpty else { return }
        if !Self.sawMoves { Self.sawMoves = true; log("manakish: drags work (touches move)") }
        let t = gameClock()
        for tc in list {
            guard let k = input.moved(id: tc.id, x: tc.x, at: now()), !paused else { continue }
            engine.move(k, x: tc.x, at: t)
        }
        afterInput()
    }

    /// Fingers lifted (the preview calls this directly).
    func touchUp(_ list: [(x: CGFloat, id: AnyHashable?)], cancelled: Bool) {
        let t = gameClock()
        for tc in list {
            guard let k = input.ended(id: tc.id, x: tc.x, at: now()) else { continue }
            if paused { if !cancelled && tc.x < ManakishLayout.backWidth { onExit?() }; continue }
            engine.end(k, x: tc.x, at: t, cancelled: cancelled)
        }
        afterInput()
    }

    @objc private func tapped() {
        release(atX: Self.x(of: NSApp.currentEvent, in: self))
    }

    /// The button's action: a finger lifted at x (nil: the bar did not say where). The preview calls this directly.
    func release(atX x: CGFloat?) {
        let t = gameClock()
        switch input.release(x: x, at: now()) {
        case .ignore:
            return
        case .end(let k, let ex):
            if !Self.toldReleaseFirst { Self.toldReleaseFirst = true; log("manakish: a release came before its touch ended") }
            onTouch?()
            if paused { if ex < ManakishLayout.backWidth { onExit?() }; return }
            engine.end(k, x: ex, at: t)
        case .tap(let tx):
            onTouch?()
            guard let tx else {
                if !Self.toldNoPosition {
                    Self.toldNoPosition = true
                    log("manakish: a tap without a position (event type \(NSApp.currentEvent.map { String($0.type.rawValue) } ?? "none"))")
                }
                return
            }
            if paused { if tx < ManakishLayout.backWidth { onExit?() }; return }
            releaseTaps += 1
            if releaseTaps >= 3 && !Self.sawTouchDown && !Self.toldReleaseOnly {
                Self.toldReleaseOnly = true
                log("manakish: release-only input (taps, no touches)")
            }
            engine.tap(x: tx, at: t)
        }
        afterInput()
    }

    private func afterInput() {
        updateTimer()
        needsDisplay = true
    }

    /// Where the finger lifted along the view, from the event that delivered the release.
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

    // MARK: What happened

    private func heard(_ ev: ManakishEngine.Event) {
        switch ev {
        case .started:
            log("manakish: day starts at \(Int(bounds.width)) pt (best ★ \(engine.best))")
        case .stretched: learn(.stretch)
        case .topped: learn(.top)
        case .intoOven: learn(.oven)
        case .perfect: onHaptic?(false)
        case .outOfOven(let stage): if stage == .perfect || stage == .golden { learn(.out) }
        case .served: onHaptic?(false); learn(.serve)
        case .refused, .catTookOne: break
        case .burnt, .walkedOut: onHaptic?(true)
        case .gameOver(let score, let fresh):
            log("manakish: day over at \(Int(engine.gameTime)) s, ★ \(score), \(engine.served) served (\(engine.threeStars) perfect), "
                + "\(engine.burnt) burnt, \(engine.walkedOut) walked out" + (fresh ? ", NEW BEST" : " (best ★ \(engine.best))"))
        case .exitRequested:
            if engine.phase == .playing { log("manakish: back mid-day at \(Int(engine.gameTime)) s, ★ \(engine.score)") }
            onExit?()
        case .resumed:
            if let f = frozenSince { frozenTotal += now() - f; frozenSince = nil }
            log("manakish: carried on after a pause")
        }
    }

    // MARK: Clock

    private var wantedInterval: TimeInterval? {
        guard !paused else { return nil }
        switch engine.phase {
        case .title: return nil
        case .playing: return engine.held ? nil : 1 / Self.fps
        case .over: return engine.now - engine.overAt < ManakishArt.overSettles ? 1 / Self.fps : nil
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

    /// One frame: the day catches up with the clock and is redrawn. (The preview calls this on its own clock.)
    func tick() {
        guard !paused else { updateTimer(); return }
        engine.advance(to: gameClock())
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
        let extras = ManakishArt.Extras(hints: engine.phase == .playing ? hints : [], carryOn: engine.held && engine.phase == .playing)
        ManakishArt.draw(engine, in: bounds, backing: window?.backingScaleFactor, extras: extras)
    }
}

extension ManakishView: BarGame {}
