import Cocoa

// ===========================================================================
// COFFEE RUSH: the mug's Lebanese café along the WHOLE Touch Bar, and the first game played with DRAGS.
//
// The café at night: string lights, a pink neon قهوة لولو, a triple-arched window onto Beirut, Fairuz on the wall, brass
// rakwehs on the shelves, a cat asleep up there, a walnut counter faced with blue cement tiles. The mug runs it. On the
// left, her side of the counter: the rakweh on its little gas ring, the lemonade jug, the milk frother, and up to four
// cups waiting on their coasters. Along the rest of the bar, customers sit at the counter (a student, Amo with his flat
// cap and moustache, a nurse, the doctor herself, Teta in her headscarf, a man in a suit, a girl with big curls, a guy
// in a beanie) and each wants something, shown in a bubble with a little patience bar: an ahweh in a finjan, a
// lemonade, a nescafé in a glass mug, a latte.
//
//   POUR: drag the rakweh (or the jug, or the frother) over a cup and HOLD: it tips and pours, and the cup fills while
//         the finger stays (a gauge beside the cup shows the line). Let go at the line: on it is a perfect pour (a
//         "Yislamo!" and a tip); past the brim it overflows and spills (the cup is lost, a new one comes). A nescafé and
//         a latte are coffee to the lower mark, then foam from the frother to the top. Each pot pours only what that
//         cup takes, in order (the rakweh will not pour into a lemonade, the frother waits for the coffee).
//   SLIDE: drag a full cup along the counter and let go (or push it past the brass line at the end of her reach): it
//         glides on, slowing, and stops where the throw's speed says (Tapper-style). A customer who wants that drink
//         catches it as it comes by slowly enough (and the closer to a dead stop, the smoother: a bonus). Too soft, it
//         stops short and slides back to her; too hard, it whizzes past and falls off the end of the counter: smash.
//   TAPS work too (the fallback, slower and worth less): a tap on a cup that is not made yet has the right pot fly
//         over and make it (to just under the line); a tap on a full cup glides it, gently, to the nearest customer
//         who wants it.
//
// Three lives: a customer who runs out of patience walks out, a smashed cup costs one. Serving in a row builds a combo;
// a quick serve leaves a tip. It gets busier over three and a half minutes (more customers at once, less patience,
// the layered drinks join the menu). The best score is kept (UserDefaults "game.coffee.best").
//
//   CoffeeLayout   where everything sits, from the width (her bar: 988 pt, 11 stools; 572 pt: 6)
//   CoffeeSlide    the counter's friction, in closed form (where a cup is, how fast, where it stops)
//   CoffeeEngine   pure game logic: time in (advance(to:)), fingers in (down/move/up), taps in (tap(at:time:)), an
//                  injectable random source. The rules run on a fixed 1/240 s grid, so a game never depends on the
//                  frame rate; anything that moves is drawn from closed-form paths at the exact time.
//   CoffeeFolk     the customers, drawn in the doctor's style (DoctorArt): ink outlines, soft gradients, dot eyes
//   CoffeeArt      pure drawing: an engine in, pixels out (the wall and the counter are drawn once, at >= 2 px a pt)
//   CoffeeTouchTracker  one finger, one gesture, however the bar reports it (touches, the button's release, or both)
//   CoffeeRushView the NSButton on the bar: touches (down, drag, up) and the release taps, the 60 fps clock (only
//                  while something moves), haptics, the log, the best score
//
// Everything is drawn TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

// MARK: - Layout

struct CoffeeLayout {
    static let height: CGFloat = 30
    static let backWidth: CGFloat = 28
    /// Where cups stand on the counter (their bottoms).
    static let counterTop: CGFloat = 21.2
    /// The counter's back edge: customers behind it are hidden below this.
    static let counterBack: CGFloat = 20.4
    /// The rakweh, the jug, the frother: where each sits when nobody holds it.
    static let toolHome: [CGFloat] = [41, 59, 76]
    static let mugX: CGFloat = 94.5
    /// The four coasters where new cups appear.
    static let slotX: [CGFloat] = [113, 131, 149, 167]
    /// The end of her reach (a brass line in the counter): a cup pushed past it leaves her hand and slides.
    static let passX: CGFloat = 183
    /// A held cup can be pulled back no further left than this.
    static let handMin: CGFloat = 104
    static let toolMinX: CGFloat = 34
    static let toolMaxX: CGFloat = 177
    /// A customer catches a cup within this of their stool.
    static let reach: CGFloat = 12
    /// A finger this close to a cup or a pot takes it.
    static let grabReach: CGFloat = 7.5
    /// The score board (top left).
    static let board = NSRect(x: 30, y: 0.8, width: 56, height: 8.6)

    let width: CGFloat
    /// The stools' x (each one's customer sits there).
    let stools: [CGFloat]
    /// The counter's end: a cup past it falls.
    var endX: CGFloat { width - 3 }

    init(width w: CGFloat) {
        width = w
        let first = Self.passX + 34, last = w - 26
        let n = max(3, min(11, Int((last - first) / 58) + 1))
        let step = (last - first) / CGFloat(n - 1)
        stools = (0..<n).map { (first + CGFloat($0) * step).rounded() }
    }

    static func isBack(_ x: CGFloat) -> Bool { x < backWidth }
}

// MARK: - The counter's friction

/// A cup let go at speed v0 slows as dv/dt = -k v - c: the counter's drag grows with speed, and a little constant rub
/// brings it to rest. Everything about a slide follows in closed form, so a cup's path never depends on frames.
enum CoffeeSlide {
    static let k = 1.4
    static let c = 50.0
    static func stopTime(_ v0: Double) -> Double { v0 <= 0 ? 0 : log(1 + v0 * k / c) / k }
    /// How far it has gone `tau` seconds after the throw.
    static func distance(_ v0: Double, _ tau: Double) -> Double {
        guard v0 > 0, tau > 0 else { return 0 }
        let ts = min(tau, stopTime(v0))
        return (v0 + c / k) * (1 - exp(-k * ts)) / k - (c / k) * ts
    }
    static func speed(_ v0: Double, _ tau: Double) -> Double {
        guard v0 > 0, tau < stopTime(v0) else { return 0 }
        return max(0, (v0 + c / k) * exp(-k * max(0, tau)) - c / k)
    }
    static func stopDistance(_ v0: Double) -> Double { distance(v0, .infinity) }
    /// The throw that comes to rest exactly `d` points on.
    static func speed(forDistance d: Double) -> Double {
        guard d > 0 else { return 0 }
        var lo = 0.0, hi = 8000.0
        for _ in 0..<60 { let m = (lo + hi) / 2; if stopDistance(m) < d { lo = m } else { hi = m } }
        return (lo + hi) / 2
    }
}

// MARK: - The drinks

enum CoffeeLiquid: Int, CaseIterable {
    case coffee, lemon, foam
    /// Which pot pours it: the rakweh, the jug, the frother.
    var tool: Int { rawValue }
}

enum CoffeeDrink: Int, CaseIterable {
    case ahweh, lemonade, nescafe, latte

    var name: String {
        switch self {
        case .ahweh: return "ahweh"
        case .lemonade: return "lemonade"
        case .nescafe: return "nescafé"
        case .latte: return "latte"
        }
    }
    /// What goes in, in order.
    var layers: [CoffeeLiquid] {
        switch self {
        case .ahweh: return [.coffee]
        case .lemonade: return [.lemon]
        case .nescafe, .latte: return [.coffee, .foam]
        }
    }
    /// Where each layer should come up to, as fractions of the cup (cumulative): the lines.
    var marks: [Double] {
        switch self {
        case .ahweh: return [0.82]
        case .lemonade: return [0.85]
        case .nescafe: return [0.52, 0.88]
        case .latte: return [0.34, 0.88]
        }
    }
    /// How fast each layer pours, in fractions of the cup a second.
    var rates: [Double] {
        switch self {
        case .ahweh: return [0.75]
        case .lemonade: return [0.62]
        case .nescafe: return [0.72, 0.62]
        case .latte: return [0.66, 0.56]
        }
    }
    var points: Int { [10, 10, 15, 20][rawValue] }
    var hot: Bool { self != .lemonade }
    /// Half the cup's mouth (what a spout must be over).
    var mouth: CGFloat { [2.9, 3.2, 3.4, 3.0][rawValue] }
    /// The cup's height on the counter.
    var height: CGFloat { [5.6, 10.6, 7.4, 10.2][rawValue] }
    /// The layer's share of the cup.
    func share(_ i: Int) -> Double { marks[i] - (i > 0 ? marks[i - 1] : 0) }
}

// MARK: - Things in the café

struct CoffeeCup {
    enum State: Equatable { case home, held, sliding, resting, returning, caught, smashed, spilled, clearing, removed }
    let id: Int
    let drink: CoffeeDrink
    /// Its coaster (it goes back there when a slide comes to nothing).
    let slot: Int
    var amounts: [Double]
    /// Where it is (the grid's last word; CoffeeEngine.position gives it at any time).
    var x: CGFloat
    var state: State = .home
    var stateAt: Double
    let bornAt: Double
    var touch: Int? = nil
    var grabOffset: CGFloat = 0
    // a slide or a glide home: from x0 at t0, at v0 (a throw), or eased over glideFor to glideTo (a tap's serve, a return)
    var x0: CGFloat = 0
    var v0: Double = 0
    var t0: Double = 0
    var glideTo: CGFloat? = nil
    var glideFor: Double = 0
    /// Slid by her own flick (not a tap's gentle glide).
    var thrown = false
    var lastPourAt: Double = -99
    /// Some of it was poured by a tap (never a perfect pour).
    var autoPoured = false
    var wiggleAt: Double = -99
    var caughtBy: Int? = nil

    init(id: Int, drink: CoffeeDrink, slot: Int, x: CGFloat, bornAt: Double) {
        self.id = id; self.drink = drink; self.slot = slot; self.x = x; self.bornAt = bornAt; stateAt = bornAt
        amounts = drink.layers.map { _ in 0 }
    }

    var total: Double { amounts.reduce(0, +) }
    func cumulative(_ i: Int) -> Double { amounts[0...i].reduce(0, +) }
    /// Made well enough to serve: most of the way up, every layer in.
    var ready: Bool {
        total >= CoffeeEngine.readyTotal && amounts.indices.allSatisfy { amounts[$0] >= CoffeeEngine.readyShare * drink.share($0) }
    }
    /// Every line hit (and all of it poured by her own hand).
    var perfect: Bool {
        !autoPoured && drink.marks.indices.allSatisfy { abs(cumulative($0) - drink.marks[$0]) <= CoffeeEngine.perfectTolerance }
    }
    /// The layer this liquid would go into now, if the cup takes it: the earlier layers in, no later one started.
    func accepts(_ l: CoffeeLiquid) -> Int? {
        guard let i = drink.layers.firstIndex(of: l) else { return nil }
        for j in 0..<i where amounts[j] < CoffeeEngine.readyShare * drink.share(j) { return nil }
        for j in (i + 1)..<drink.layers.count where amounts[j] > 0.001 { return nil }
        return i
    }
}

struct CoffeeTool {
    let liquid: CoffeeLiquid
    let home: CGFloat
    var x: CGFloat
    var touch: Int? = nil
    var grabOffset: CGFloat = 0
    /// 0 on the counter ... 1 lifted over the cups.
    var lift: Double = 0
    /// 0 upright ... 1 tipped right over (it pours from 0.6).
    var tilt: Double = 0
    /// How high its bottom rides over the counter when lifted: just over the cup below it.
    var hover: Double = 8
    /// The cup it is over and pours into (by id), if any.
    var target: Int? = nil
    var pouring = false
    /// Over a cup that does not take what it pours (it shakes its head).
    var refusing = false
    var retFrom: CGFloat
    var retAt: Double = -99
    /// A tap asked it to make a cup by itself.
    var auto: Auto? = nil

    struct Auto: Equatable {
        var cup: Int
        var layer: Int
        var until: Double
        var startedAt: Double
        var fromX: CGFloat
    }

    init(liquid: CoffeeLiquid, home: CGFloat) {
        self.liquid = liquid; self.home = home; x = home; retFrom = home
    }

    /// How far right of the pot's middle its spout reaches when tipped (where it pours).
    var spout: CGFloat { CoffeeArt.spoutReach(liquid) }
}

struct CoffeeCustomer {
    enum State: Equatable { case arriving, waiting, catching, drinking, leaving, storming, gone }
    let id: Int
    let stool: Int
    let x: CGFloat
    let variant: Int
    let skin: Int
    let drink: CoffeeDrink
    var state: State = .arriving
    var stateAt: Double
    let arrivedAt: Double
    let patience: Double
    var cup: Int? = nil
    var points = 0
    var perfect = false
    var tip = false
    var orderAt: Double { arrivedAt + CoffeeEngine.sitTime }
}

struct CoffeeBit {
    enum Kind { case shard, drop, coin, heart, sparkle }
    let kind: Kind
    let x: CGFloat
    let y: CGFloat
    let vx: CGFloat
    let vy: CGFloat
    let born: Double
    let life: Double
    let tint: Int
    let spin: CGFloat
}

struct CoffeePopup {
    enum Style { case points, thanks, oops, combo }
    let text: String
    let x: CGFloat
    let y: CGFloat
    let born: Double
    let life: Double
    let style: Style
}

// MARK: - The game

final class CoffeeEngine {

    enum Phase { case title, playing, over }

    enum Event: Equatable {
        case started
        case grabbed
        case threw(speed: Int)
        case served(points: Int, perfect: Bool, thrown: Bool)
        case spilled
        case smashed
        case walkedOut
        case gameOver(score: Int, newBest: Bool)
    }

    enum Outcome: Equatable { case none, exit, started, ignored }

    enum Grab: Equatable { case none, back, tool(Int), cup(Int), press(Int) }

    enum MugMood { case none, happy, wow, oops, sad }

    struct Finger {
        var startX: CGFloat
        var startT: Double
        var lastX: CGFloat
        var samples: [(x: CGFloat, t: Double)]
        var moved: CGFloat = 0
        var grab: Grab = .none
        var launched = false
    }

    // MARK: Tuning

    static let dt = 1.0 / 240
    static let sitTime = 0.45
    static let catchTime = 0.2
    static let drinkTime = 1.3
    static let leaveTime = 0.6
    static let stormTime = 0.8
    /// A customer catches a cup going no faster than this (pt/s).
    static let catchSpeed = 260.0
    /// Slower than this when caught: a smooth stop (a bonus).
    static let smoothSpeed = 70.0
    static let perfectTolerance = 0.08
    static let readyTotal = 0.62
    static let readyShare = 0.4
    /// A tap's pour stops this far under each line (never a perfect pour), pours slower, and only one pot works for
    /// taps at a time: the fallback plays, but her own hands (two at once, if she likes) are quicker and score more.
    static let autoShort = 0.10
    static let autoRate = 0.55
    static let autoTravel = 0.32
    static let toolReturn = 0.22
    static let restBeforeReturn = 0.45
    /// A finger that moved less than this and lifted within tapTime is a tap.
    static let tapSlop: CGFloat = 6
    static let tapTime = 0.4
    /// A lift slower than this sets a held cup down (it goes back to its coaster) instead of throwing it.
    static let throwSpeed = 60.0
    static let overLockout = 0.9
    static let startLives = 3
    static let rampSeconds = 210.0
    static let pourTilt = 0.6
    static let spillAt = 1.0
    static let fingerWindow = 0.1

    // MARK: Difficulty (g: seconds into the game)

    static func intensity(_ g: Double) -> Double { min(1, max(0, g / rampSeconds)) }
    /// Seconds between customers (each gap jittered +-20%).
    static func arrivalGap(_ g: Double) -> Double { 6.5 - 3.4 * intensity(g) }
    /// Orders waiting at once, at most.
    static func maxWaiting(_ g: Double) -> Int { 2 + Int(3.5 * intensity(g)) }
    static func patience(_ g: Double) -> Double { 30 - 13 * intensity(g) }
    static func menu(_ g: Double) -> [CoffeeDrink] {
        g < 25 ? [.ahweh, .lemonade] : g < 55 ? [.ahweh, .lemonade, .nescafe] : CoffeeDrink.allCases
    }

    // MARK: State

    var width: CGFloat { didSet { if phase != .playing { layout = CoffeeLayout(width: width) } } }
    private(set) var layout: CoffeeLayout
    var random: () -> Double = { Double.random(in: 0..<1) }
    /// Customers come by themselves (the preview turns this off to place them).
    var autoSpawn = true
    var onEvent: ((Event) -> Void)?
    var onBest: ((Int) -> Void)?
    /// The bar only reports releases: the hints talk about taps.
    var tapOnly = false

    private(set) var now: Double = 0
    private var gridT: Double = 0
    private(set) var phase: Phase = .title
    private(set) var startedAt: Double = 0
    private(set) var overAt: Double = -99
    var gameTime: Double { phase == .title ? 0 : (phase == .over ? overAt : now) - startedAt }

    private(set) var score = 0
    private(set) var best: Int
    private(set) var newBest = false
    private(set) var lives = CoffeeEngine.startLives
    private(set) var combo = 0
    private(set) var bestCombo = 0
    private(set) var served = 0
    private(set) var perfects = 0
    private(set) var smashes = 0
    private(set) var spills = 0
    private(set) var walkouts = 0
    private(set) var throwsMade = 0
    private(set) var caughtThrows = 0
    private(set) var autoServed = 0
    private(set) var tips = 0
    private(set) var lifeLostAt: [Double] = []
    private(set) var pouredOnce = false
    private(set) var thrownOnce = false
    private(set) var mug: (mood: MugMood, at: Double) = (.none, -99)

    private(set) var customers: [CoffeeCustomer] = []
    private(set) var cups: [CoffeeCup] = []
    private(set) var tools: [CoffeeTool]
    private(set) var bits: [CoffeeBit] = []
    private(set) var popups: [CoffeePopup] = []
    private(set) var fingers: [Int: Finger] = [:]
    private var nextArrival = 0.0
    private var nextID = 1

    init(width: CGFloat, best: Int = 0) {
        self.width = width
        layout = CoffeeLayout(width: width)
        self.best = best
        tools = Self.freshTools()
    }

    static func freshTools() -> [CoffeeTool] {
        CoffeeLiquid.allCases.map { CoffeeTool(liquid: $0, home: CoffeeLayout.toolHome[$0.rawValue]) }
    }

    func loadBest(_ b: Int) { best = b }

    private func rand() -> Double { min(0.999999, max(0, random())) }

    // MARK: Lookups

    func cupIndex(_ id: Int) -> Int? { cups.firstIndex { $0.id == id } }
    func cup(_ id: Int) -> CoffeeCup? { cupIndex(id).map { cups[$0] } }
    func customer(_ id: Int) -> CoffeeCustomer? { customers.first { $0.id == id } }

    /// How much patience a waiting customer has left, 1 ... 0.
    func patienceLeft(_ c: CoffeeCustomer, at t: Double? = nil) -> Double {
        let at = t ?? (phase == .over ? overAt : now)
        return max(0, min(1, 1 - (at - c.orderAt) / c.patience))
    }

    /// Where a cup is at time t (closed form while it moves).
    func position(_ ci: Int, at t: Double) -> CGFloat {
        let c = cups[ci]
        switch c.state {
        case .sliding: return slide(c, at: t).x
        case .returning:
            let u = c.glideFor > 0 ? min(1, max(0, (t - c.t0) / c.glideFor)) : 1
            return c.x0 + (CoffeeLayout.slotX[c.slot] - c.x0) * CGFloat(Self.smooth(u))
        default: return c.x
        }
    }

    /// A sliding cup at time t: where, how fast, and whether it has come to rest.
    func slide(_ c: CoffeeCup, at t: Double) -> (x: CGFloat, v: Double, done: Bool) {
        let tau = max(0, t - c.t0)
        if let to = c.glideTo {
            let u = c.glideFor > 0 ? min(1, tau / c.glideFor) : 1
            let d = Double(to - c.x0)
            return (c.x0 + CGFloat(d * (1 - (1 - u) * (1 - u))), d * 2 * (1 - u) / max(c.glideFor, 1e-6), u >= 1)
        }
        return (c.x0 + CGFloat(CoffeeSlide.distance(c.v0, tau)), CoffeeSlide.speed(c.v0, tau), tau >= CoffeeSlide.stopTime(c.v0))
    }

    /// Where a pot is at time t.
    func toolX(_ i: Int, at t: Double) -> CGFloat {
        let tl = tools[i]
        if tl.touch != nil { return tl.x }
        if let a = tl.auto {
            guard let ci = cupIndex(a.cup) else { return tl.x }
            let goal = cups[ci].x - tl.spout
            let u = min(1, max(0, (t - a.startedAt) / Self.autoTravel))
            return a.fromX + (goal - a.fromX) * CGFloat(Self.smooth(u))
        }
        let u = min(1, max(0, (t - tl.retAt) / Self.toolReturn))
        return tl.retFrom + (tl.home - tl.retFrom) * CGFloat(Self.smooth(u))
    }

    static func smooth(_ u: Double) -> Double { let v = min(1, max(0, u)); return v * v * (3 - 2 * v) }

    /// The cup under a spout that takes this liquid (and whether one is there that does not).
    private func cupUnder(_ sx: CGFloat, liquid: CoffeeLiquid) -> (index: Int?, refused: Bool) {
        var best: Int? = nil, bestD = CGFloat.infinity, refused = false
        for i in cups.indices where cups[i].state == .home || cups[i].state == .held {
            let d = abs(sx - cups[i].x)
            guard d <= cups[i].drink.mouth + 1.5 else { continue }
            if cups[i].accepts(liquid) == nil { refused = true; continue }
            if d < bestD { bestD = d; best = i }
        }
        return (best, best == nil && refused)
    }

    private func toolHit(_ x: CGFloat) -> Int? {
        var best: Int? = nil, bestD = CoffeeLayout.grabReach
        for i in tools.indices where tools[i].touch == nil {
            let d = abs(x - toolX(i, at: now))
            if d <= bestD { bestD = d; best = i }
        }
        return best
    }

    /// The cup a finger at x lands on (only on her side of the brass line).
    private func cupHit(_ x: CGFloat) -> Int? {
        var best: Int? = nil, bestD = CoffeeLayout.grabReach
        for i in cups.indices where [.home, .resting, .returning].contains(cups[i].state) {
            let p = position(i, at: now)
            guard p <= CoffeeLayout.passX + 4 else { continue }
            let d = abs(x - p)
            if d <= bestD { bestD = d; best = i }
        }
        return best
    }

    private func canGrab(_ ci: Int) -> Bool {
        let c = cups[ci]
        guard c.ready else { return false }
        return c.state == .home || ((c.state == .resting || c.state == .returning) && position(ci, at: now) <= CoffeeLayout.passX + 4)
    }

    // MARK: Start, end

    @discardableResult
    func start(at t: Double) -> Outcome {
        layout = CoffeeLayout(width: width)
        phase = .playing
        startedAt = t; now = t; gridT = t
        score = 0; lives = Self.startLives; combo = 0; bestCombo = 0
        served = 0; perfects = 0; smashes = 0; spills = 0; walkouts = 0
        throwsMade = 0; caughtThrows = 0; autoServed = 0; tips = 0
        newBest = false
        customers = []; cups = []; bits = []; popups = []; fingers = [:]
        tools = Self.freshTools()
        lifeLostAt = []
        pouredOnce = false; thrownOnce = false
        nextArrival = 0.8
        mug = (.none, t)
        onEvent?(.started)
        return .started
    }

    /// Back to the title screen (the bar was put away mid-game). A best score she earned is already kept.
    func abandon() {
        guard phase != .title else { return }
        phase = .title
        customers = []; cups = []; bits = []; popups = []; fingers = [:]
        tools = Self.freshTools()
    }

    private func gameOver() {
        guard phase == .playing else { return }
        let T = now
        for i in cups.indices where [.sliding, .returning].contains(cups[i].state) {
            cups[i].x = position(i, at: T)
            cups[i].state = .resting; cups[i].stateAt = T
        }
        for i in tools.indices {
            tools[i].x = toolX(i, at: T)
            tools[i].retFrom = tools[i].x; tools[i].retAt = T
            tools[i].touch = nil; tools[i].auto = nil; tools[i].target = nil; tools[i].pouring = false
        }
        fingers = [:]
        phase = .over
        overAt = T
        newBest = score > best
        if newBest { best = score; onBest?(best) }
        onEvent?(.gameOver(score: score, newBest: newBest))
    }

    // MARK: The clock

    /// Runs the rules on their 1/240 s grid up to t (nothing on the title screen or after the game).
    func advance(to t: Double) {
        guard t > now else { return }
        if phase == .playing {
            while gridT + Self.dt <= t + 1e-9 {
                gridT += Self.dt
                now = gridT
                step()
                if phase != .playing { break }
            }
        }
        if phase != .playing { gridT = max(gridT, t) }
        now = max(now, t)
        prune()
    }

    private func step() {
        stepTools()
        stepCups()
        guard phase == .playing else { return }
        stepCustomers()
        guard phase == .playing else { return }
        balanceCups()
        if autoSpawn { stepArrivals() }
    }

    private func prune() {
        let t = now
        bits.removeAll { t - $0.born > $0.life }
        popups.removeAll { t - $0.born > $0.life }
    }

    // MARK: Fingers

    private func velocity(_ f: Finger) -> Double {
        guard let end = f.samples.last?.t else { return 0 }
        let s = f.samples.filter { end - $0.t <= Self.fingerWindow + 1e-9 }
        guard s.count >= 2, let a = s.first, let b = s.last, b.t - a.t > 0.008 else { return 0 }
        let n = Double(s.count)
        let mt = s.reduce(0) { $0 + $1.t } / n
        let mx = s.reduce(0) { $0 + Double($1.x) } / n
        var num = 0.0, den = 0.0
        for p in s { num += (p.t - mt) * (Double(p.x) - mx); den += (p.t - mt) * (p.t - mt) }
        return den > 0 ? num / den : 0
    }

    /// A finger landed at x.
    func down(_ id: Int, x: CGFloat, at t: Double) {
        if fingers[id] != nil { up(id, x: nil, at: t, cancelled: true) }      // never two gestures under one id
        advance(to: t)
        var f = Finger(startX: x, startT: t, lastX: x, samples: [(x, t)])
        if CoffeeLayout.isBack(x) { f.grab = .back }
        else if phase == .playing {
            if let i = toolHit(x) {
                tools[i].x = toolX(i, at: now)
                tools[i].touch = id
                tools[i].grabOffset = x - tools[i].x
                tools[i].auto = nil
                f.grab = .tool(i)
                onEvent?(.grabbed)
            } else if let ci = cupHit(x) {
                if canGrab(ci) {
                    let p = position(ci, at: now)
                    cups[ci].x = p
                    cups[ci].state = .held; cups[ci].stateAt = now
                    cups[ci].touch = id
                    cups[ci].grabOffset = x - p
                    cups[ci].glideTo = nil
                    f.grab = .cup(cups[ci].id)
                    onEvent?(.grabbed)
                } else {
                    f.grab = .press(cups[ci].id)
                }
            }
        }
        fingers[id] = f
    }

    /// A finger moved to x: what it holds follows (a cup past the brass line is thrown).
    func move(_ id: Int, x: CGFloat, at t: Double) {
        advance(to: t)
        guard var f = fingers[id] else { return }
        f.lastX = x
        f.samples.append((x, t))
        if f.samples.count > 40 { f.samples.removeFirst(f.samples.count - 40) }
        f.moved = max(f.moved, abs(x - f.startX))
        if phase == .playing {
            switch f.grab {
            case .tool(let i) where tools[i].touch == id:
                tools[i].x = min(CoffeeLayout.toolMaxX, max(CoffeeLayout.toolMinX, x - tools[i].grabOffset))
            case .cup(let cid):
                if let ci = cupIndex(cid), cups[ci].state == .held, cups[ci].touch == id {
                    let nx = x - cups[ci].grabOffset
                    if nx >= CoffeeLayout.passX {
                        cups[ci].x = CoffeeLayout.passX
                        launch(ci, speed: max(40, velocity(f)), at: t)
                        f.grab = .none
                        f.launched = true
                    } else {
                        cups[ci].x = max(CoffeeLayout.handMin, nx)
                    }
                }
            default: break
            }
        }
        fingers[id] = f
    }

    /// A finger lifted (or the bar cancelled it). x nil: where it last was.
    @discardableResult
    func up(_ id: Int, x: CGFloat?, at t: Double, cancelled: Bool = false) -> Outcome {
        advance(to: t)
        guard var f = fingers.removeValue(forKey: id) else { return .none }
        let x = x ?? f.lastX
        if !cancelled {
            f.samples.append((x, t))
            f.moved = max(f.moved, abs(x - f.startX))
        }
        let isTap = !cancelled && !f.launched && f.moved < Self.tapSlop && t - f.startT < Self.tapTime
        if f.grab == .back { return !cancelled && CoffeeLayout.isBack(x) ? .exit : .none }
        guard phase == .playing else {
            if cancelled { return .none }
            return tapOutsidePlay(x, at: t)
        }
        switch f.grab {
        case .tool(let i):
            if tools[i].touch == id { letGo(i, at: t) }
        case .cup(let cid):
            guard let ci = cupIndex(cid), cups[ci].state == .held, cups[ci].touch == id else { break }
            cups[ci].touch = nil
            if cancelled { startReturn(ci, at: t) }
            else if isTap { autoServe(ci, at: t) }
            else {
                let v = velocity(f)
                if v > Self.throwSpeed { launch(ci, speed: v, at: t) } else { startReturn(ci, at: t) }
            }
        case .press(let cid):
            if isTap, let ci = cupIndex(cid) { autoMake(ci, at: t) }
        case .none, .back:
            break
        }
        return .none
    }

    /// A tap with no touches behind it (the button's release, the fallback): x nil means the bar did not say where.
    @discardableResult
    func tap(at x: CGFloat?, time t: Double) -> Outcome {
        advance(to: t)
        if let x, CoffeeLayout.isBack(x) { return .exit }
        guard phase == .playing else { return tapOutsidePlay(x, at: t) }
        guard let x, let ci = cupHit(x) else { return .none }
        if canGrab(ci) { autoServe(ci, at: t) }
        else if cups[ci].state == .home { autoMake(ci, at: t) }
        return .none
    }

    private func tapOutsidePlay(_ x: CGFloat?, at t: Double) -> Outcome {
        if let x, CoffeeLayout.isBack(x) { return .exit }
        if phase == .over && t - overAt < Self.overLockout { return .ignored }
        return start(at: t)
    }

    private func letGo(_ i: Int, at t: Double) {
        tools[i].touch = nil
        tools[i].retFrom = tools[i].x
        tools[i].retAt = t
        tools[i].target = nil
        tools[i].pouring = false
    }

    private func launch(_ ci: Int, speed v: Double, at t: Double) {
        cups[ci].touch = nil
        cups[ci].state = .sliding
        cups[ci].stateAt = t
        cups[ci].x0 = cups[ci].x
        cups[ci].v0 = min(v, 3000)
        cups[ci].t0 = t
        cups[ci].glideTo = nil
        cups[ci].thrown = true
        throwsMade += 1
        thrownOnce = true
        onEvent?(.threw(speed: Int(v.rounded())))
    }

    private func startReturn(_ ci: Int, at t: Double) {
        let p = position(ci, at: t)
        cups[ci].touch = nil
        cups[ci].x = p
        cups[ci].x0 = p
        cups[ci].t0 = t
        cups[ci].glideTo = nil
        cups[ci].glideFor = 0.2 + Double(abs(CoffeeLayout.slotX[cups[ci].slot] - p)) / 600
        cups[ci].state = .returning
        cups[ci].stateAt = t
    }

    /// A tap on a full cup: it glides, gently, to the nearest customer who wants it.
    private func autoServe(_ ci: Int, at t: Double) {
        let p = position(ci, at: t)
        let want = customers.filter { $0.state == .waiting && $0.drink == cups[ci].drink }.map { $0.x }
        guard let target = want.min() else {
            cups[ci].wiggleAt = t
            if cups[ci].state != .home { startReturn(ci, at: t) }
            return
        }
        cups[ci].x = p
        cups[ci].touch = nil
        cups[ci].state = .sliding
        cups[ci].stateAt = t
        cups[ci].x0 = p
        cups[ci].t0 = t
        cups[ci].glideTo = target
        cups[ci].glideFor = 0.6 + Double(target - p) / 200
        cups[ci].thrown = false
    }

    /// A tap on a cup not made yet: the pot it needs next flies over and pours it, to just under the line.
    private func autoMake(_ ci: Int, at t: Double) {
        guard cups[ci].state == .home else { return }
        let c = cups[ci]
        guard let layer = c.drink.layers.indices.first(where: { c.cumulative($0) < c.drink.marks[$0] - Self.autoShort - 0.02 }),
              c.accepts(c.drink.layers[layer]) == layer else { cups[ci].wiggleAt = t; return }
        let ti = c.drink.layers[layer].tool
        guard tools[ti].touch == nil, !tools.contains(where: { $0.auto != nil }) else { cups[ci].wiggleAt = t; return }
        tools[ti].auto = CoffeeTool.Auto(cup: c.id, layer: layer, until: c.drink.marks[layer] - Self.autoShort,
                                         startedAt: t, fromX: toolX(ti, at: t))
    }

    // MARK: The rules, one grid step at a time

    private func stepTools() {
        let T = now, dt = Self.dt
        for i in tools.indices {
            var want: Int? = nil
            var refused = false
            if let a = tools[i].auto {
                if let ci = cupIndex(a.cup), cups[ci].state == .home {
                    let u = (T - a.startedAt) / Self.autoTravel
                    tools[i].lift = min(1, tools[i].lift + dt / 0.12)
                    if u < 1 {
                        tools[i].x = toolX(i, at: T)
                    } else {
                        tools[i].x = cups[ci].x - tools[i].spout
                        if cups[ci].cumulative(a.layer) >= a.until {
                            tools[i].auto = nil
                            tools[i].retFrom = tools[i].x; tools[i].retAt = T
                        } else {
                            want = ci
                        }
                    }
                } else {
                    tools[i].x = toolX(i, at: T)
                    tools[i].auto = nil
                    tools[i].retFrom = tools[i].x; tools[i].retAt = T
                }
            } else if tools[i].touch != nil {
                tools[i].lift = min(1, tools[i].lift + dt / 0.1)
                if tools[i].lift > 0.8 {
                    let u = cupUnder(tools[i].x + tools[i].spout, liquid: tools[i].liquid)
                    want = u.index; refused = u.refused
                }
            } else {
                tools[i].x = toolX(i, at: T)
                tools[i].lift = max(0, tools[i].lift - dt / 0.16)
            }
            tools[i].refusing = refused
            tools[i].target = want.map { cups[$0].id }
            // ride just over the cup it is over (or the tallest one nearby)
            let sx = tools[i].x + tools[i].spout
            let near = cups.filter { ($0.state == .home || $0.state == .held) && abs($0.x - sx) < 12 }.map { Double($0.drink.height) }.max()
            let goal = (want.map { Double(cups[$0].drink.height) } ?? near ?? 7) + 1.2
            tools[i].hover += max(-dt * 40, min(dt * 40, goal - tools[i].hover))
            tools[i].tilt = want != nil ? min(1, tools[i].tilt + dt / 0.14) : max(0, tools[i].tilt - dt / 0.10)
            tools[i].pouring = false
            guard tools[i].tilt >= Self.pourTilt, let ci = want, let layer = cups[ci].accepts(tools[i].liquid) else { continue }
            tools[i].pouring = true
            let auto = tools[i].auto != nil
            cups[ci].amounts[layer] += cups[ci].drink.rates[layer] * dt * (auto ? Self.autoRate : 1)
            cups[ci].lastPourAt = T
            if auto { cups[ci].autoPoured = true } else { pouredOnce = true }
            if cups[ci].total > Self.spillAt {
                spill(ci)
                if auto { tools[i].auto = nil; tools[i].retFrom = tools[i].x; tools[i].retAt = T }
            }
        }
    }

    private func stepCups() {
        let T = now
        for i in cups.indices {
            switch cups[i].state {
            case .sliding:
                let s = slide(cups[i], at: T)
                cups[i].x = s.x
                if let c = catcher(cups[i].drink, x: s.x, speed: s.v) { catchCup(i, by: c, speed: s.v); continue }
                if s.x > layout.endX { smash(i); if phase != .playing { return }; continue }
                if s.done { cups[i].state = .resting; cups[i].stateAt = T }
            case .resting:
                if let c = catcher(cups[i].drink, x: cups[i].x, speed: 0) { catchCup(i, by: c, speed: 0); continue }
                if T - cups[i].stateAt >= Self.restBeforeReturn { startReturn(i, at: T) }
            case .returning:
                cups[i].x = position(i, at: T)
                if T - cups[i].t0 >= cups[i].glideFor {
                    cups[i].x = CoffeeLayout.slotX[cups[i].slot]
                    cups[i].state = .home; cups[i].stateAt = T
                }
            case .smashed:
                if T - cups[i].stateAt >= 0.7 { cups[i].state = .removed }
            case .spilled:
                if T - cups[i].stateAt >= 0.9 { cups[i].state = .removed }
            case .clearing:
                if T - cups[i].stateAt >= 0.3 { cups[i].state = .removed }
            default:
                break
            }
        }
        cups.removeAll { $0.state == .removed }
    }

    /// The customer (index) who catches this cup here, at this speed.
    private func catcher(_ d: CoffeeDrink, x: CGFloat, speed v: Double) -> Int? {
        guard v <= Self.catchSpeed else { return nil }
        var best: Int? = nil, bestD = CoffeeLayout.reach
        for i in customers.indices where customers[i].state == .waiting && customers[i].drink == d {
            let dd = abs(customers[i].x - x)
            if dd <= bestD { bestD = dd; best = i }
        }
        return best
    }

    private func catchCup(_ i: Int, by ci: Int, speed v: Double) {
        let T = now
        let cup = cups[i]
        let cx = customers[ci].x
        let perfect = cup.perfect
        var pts = cup.drink.points
        if perfect { pts += 5; perfects += 1 }
        if cup.thrown {
            caughtThrows += 1
            pts += 3 + Int(Double(cx - CoffeeLayout.passX) / 150)
            if v < Self.smoothSpeed { pts += 3 }
        } else {
            autoServed += 1
        }
        let tip = patienceLeft(customers[ci], at: T) >= 0.5
        if tip { pts += 5; tips += 1 }
        combo += 1
        bestCombo = max(bestCombo, combo)
        pts += 2 * min(combo - 1, 10)
        score += pts
        served += 1
        customers[ci].state = .catching
        customers[ci].stateAt = T
        customers[ci].cup = cup.id
        customers[ci].points = pts
        customers[ci].perfect = perfect
        customers[ci].tip = tip
        cups[i].state = .caught
        cups[i].stateAt = T
        cups[i].x0 = cups[i].x
        cups[i].caughtBy = customers[ci].id
        popups.append(CoffeePopup(text: "+\(pts)", x: cx + 13, y: 15.5, born: T, life: 0.95, style: .points))
        popups.append(CoffeePopup(text: perfect ? "Yislamo!" : (cup.thrown && v < Self.smoothSpeed ? "Smooth!" : "Merci!"),
                                  x: cx - 13, y: 6.4, born: T + 0.12, life: 1.25, style: .thanks))
        if tip {
            bits.append(CoffeeBit(kind: .coin, x: cx + 3, y: 15, vx: 0, vy: 0, born: T + 0.25, life: 0.75, tint: 0, spin: 0))
        }
        if perfect || (cup.thrown && v < Self.smoothSpeed) {
            for k in 0..<4 {
                let a = Double(k) * .pi / 2 + 0.4
                bits.append(CoffeeBit(kind: .sparkle, x: cx + 3, y: 17, vx: CGFloat(cos(a) * 14), vy: CGFloat(sin(a) * 10 - 6),
                                      born: T, life: 0.55, tint: k, spin: 0))
            }
        }
        if [3, 5, 8, 10, 15, 20, 25, 30].contains(combo) || (combo > 30 && combo % 10 == 0) {
            popups.append(CoffeePopup(text: "Aywa! ×\(combo)", x: CoffeeLayout.mugX + 4, y: 5.5, born: T, life: 1.3, style: .combo))
            mug = (.wow, T)
        } else {
            mug = (perfect ? .wow : .happy, T)
        }
        onEvent?(.served(points: pts, perfect: perfect, thrown: cup.thrown))
    }

    private func spill(_ ci: Int) {
        let T = now
        cups[ci].state = .spilled
        cups[ci].stateAt = T
        spills += 1
        combo = 0
        let x = cups[ci].x
        popups.append(CoffeePopup(text: "Oops!", x: x, y: 8, born: T, life: 0.9, style: .oops))
        for k in 0..<5 {
            let side: CGFloat = k % 2 == 0 ? -1 : 1
            bits.append(CoffeeBit(kind: .drop, x: x + side * (cups[ci].drink.mouth - 0.3), y: CoffeeLayout.counterTop - cups[ci].drink.height,
                                  vx: side * CGFloat(6 + 5 * rand()), vy: CGFloat(-8 - 10 * rand()), born: T + Double(k) * 0.07,
                                  life: 0.5, tint: cups[ci].drink.layers.last == .lemon ? 1 : (cups[ci].amounts.count > 1 && cups[ci].amounts[1] > 0.01 ? 2 : 0),
                                  spin: 0))
        }
        mug = (.oops, T)
        onEvent?(.spilled)
    }

    private func smash(_ i: Int) {
        let T = now
        cups[i].state = .smashed
        cups[i].stateAt = T
        cups[i].x = layout.endX
        smashes += 1
        combo = 0
        let x = layout.endX - 1
        for k in 0..<7 {
            bits.append(CoffeeBit(kind: .shard, x: x, y: 29.5, vx: CGFloat(-70 + 60 * rand()), vy: CGFloat(-150 + 60 * rand()),
                                  born: T + 0.22, life: 0.6, tint: k % 3, spin: CGFloat(rand() * 20 - 10)))
        }
        popups.append(CoffeePopup(text: "Ya haram!", x: layout.endX - 26, y: 13, born: T + 0.2, life: 1.1, style: .oops))
        mug = (.sad, T)
        onEvent?(.smashed)
        loseLife()
    }

    private func walkOut(_ i: Int) {
        let T = now
        customers[i].state = .storming
        customers[i].stateAt = T
        walkouts += 1
        combo = 0
        popups.append(CoffeePopup(text: "Uff!", x: customers[i].x - 13, y: 6.4, born: T, life: 1.0, style: .oops))
        mug = (.sad, T)
        onEvent?(.walkedOut)
        loseLife()
    }

    private func loseLife() {
        lives -= 1
        lifeLostAt.append(now)
        if lives <= 0 { gameOver() }
    }

    private func stepCustomers() {
        let T = now
        for i in customers.indices {
            let c = customers[i]
            switch c.state {
            case .arriving:
                if T >= c.orderAt { customers[i].state = .waiting; customers[i].stateAt = T }
            case .waiting:
                if T - c.orderAt >= c.patience { walkOut(i); if phase != .playing { return } }
            case .catching:
                if T - c.stateAt >= Self.catchTime { customers[i].state = .drinking; customers[i].stateAt = T }
            case .drinking:
                if T - c.stateAt >= Self.drinkTime {
                    customers[i].state = .leaving; customers[i].stateAt = T
                    bits.append(CoffeeBit(kind: .heart, x: c.x + 1, y: 4, vx: 0, vy: -9, born: T, life: 0.9, tint: 0, spin: 0))
                }
            case .leaving:
                if T - c.stateAt >= Self.leaveTime { customers[i].state = .gone }
            case .storming:
                if T - c.stateAt >= Self.stormTime { customers[i].state = .gone }
            case .gone:
                break
            }
        }
        let gone = Set(customers.filter { $0.state == .gone }.compactMap { $0.cup })
        if !gone.isEmpty { cups.removeAll { gone.contains($0.id) } }
        customers.removeAll { $0.state == .gone }
    }

    /// Every waiting order has a cup: one appears on a free coaster for each order without one (oldest orders first);
    /// a cup nobody wants any more (its customer walked out) is cleared away.
    private func balanceCups() {
        let T = now
        let alive: [CoffeeCup.State] = [.home, .held, .sliding, .resting, .returning]
        var spare = Array(repeating: 0, count: CoffeeDrink.allCases.count)
        for c in cups where alive.contains(c.state) { spare[c.drink.rawValue] += 1 }
        var needs: [CoffeeDrink] = []
        for c in customers.filter({ $0.state == .waiting }).sorted(by: { $0.orderAt < $1.orderAt }) {
            if spare[c.drink.rawValue] > 0 { spare[c.drink.rawValue] -= 1 } else { needs.append(c.drink) }
        }
        let busy = Set(tools.compactMap { $0.auto?.cup } + tools.compactMap { $0.target })
        for d in CoffeeDrink.allCases where spare[d.rawValue] > 0 {
            var extra = spare[d.rawValue]
            let idle = cups.indices.filter { cups[$0].drink == d && cups[$0].state == .home && !busy.contains(cups[$0].id) }
                .sorted { cups[$0].total < cups[$1].total }
            for i in idle where extra > 0 {
                cups[i].state = .clearing; cups[i].stateAt = T
                extra -= 1
            }
        }
        guard !needs.isEmpty else { return }
        let owners: [CoffeeCup.State] = [.home, .held, .sliding, .resting, .returning, .spilled, .clearing]
        var taken = Set(cups.filter { owners.contains($0.state) }.map { $0.slot })
        for d in needs {
            guard let s = CoffeeLayout.slotX.indices.first(where: { !taken.contains($0) }) else { break }
            taken.insert(s)
            cups.append(CoffeeCup(id: nextID, drink: d, slot: s, x: CoffeeLayout.slotX[s], bornAt: T))
            nextID += 1
        }
    }

    private func stepArrivals() {
        let g = now - startedAt
        guard g >= nextArrival else { return }
        let taken = Set(customers.map { $0.stool })
        let free = layout.stools.indices.filter { !taken.contains($0) }
        let waiting = customers.filter { $0.state == .arriving || $0.state == .waiting }.count
        guard waiting < Self.maxWaiting(g), !free.isEmpty else { nextArrival = g + 0.35; return }
        let u = Self.intensity(g)
        let reachN = max(3, Int((Double(layout.stools.count) * (0.45 + 0.55 * u)).rounded(.up)))
        var pool = free.filter { $0 < reachN }
        if pool.isEmpty { pool = free }
        let stool = pool[Int(rand() * Double(pool.count))]
        spawnCustomer(stool: stool, g: g)
        nextArrival = g + Self.arrivalGap(g) * (0.8 + 0.4 * rand())
    }

    private func spawnCustomer(stool: Int, g: Double) {
        let present = Set(customers.map { $0.variant })
        var options = (0..<CoffeeFolk.variants).filter { !present.contains($0) }
        if options.isEmpty { options = Array(0..<CoffeeFolk.variants) }
        let v = options[Int(rand() * Double(options.count))]
        let menu = Self.menu(g)
        let w = menu.map { CoffeeFolk.taste[v][$0.rawValue] }
        var r = rand() * w.reduce(0, +)
        var drink = menu[0]
        for (k, d) in menu.enumerated() { if r < w[k] { drink = d; break }; r -= w[k] }
        let skins = CoffeeFolk.skinsFor[v]
        let skin = skins[Int(rand() * Double(skins.count))]
        let patience = Self.patience(g) * (0.9 + 0.2 * rand())
        customers.append(CoffeeCustomer(id: nextID, stool: stool, x: layout.stools[stool], variant: v, skin: skin, drink: drink,
                                        stateAt: now, arrivedAt: now, patience: patience))
        nextID += 1
    }

    // MARK: For the preview

    /// Seats a customer at a stool, already waiting for their drink (nil patience: the game's own).
    @discardableResult
    func debugCustomer(stool: Int, drink: CoffeeDrink, variant: Int = 0, skin: Int? = nil, patience: Double? = nil,
                       waited: Double = 0) -> Int {
        let p = patience ?? Self.patience(gameTime)
        let id = nextID; nextID += 1
        var c = CoffeeCustomer(id: id, stool: stool, x: layout.stools[stool], variant: variant, skin: skin ?? CoffeeFolk.skinsFor[variant][0],
                               drink: drink, stateAt: now, arrivedAt: now - Self.sitTime - waited, patience: p)
        c.state = .waiting
        customers.append(c)
        balanceCups()
        return id
    }

    /// Sets what is in a cup (fractions per layer).
    func debugFill(_ cupID: Int, _ amounts: [Double]) {
        guard let i = cupIndex(cupID) else { return }
        for k in amounts.indices where k < cups[i].amounts.count { cups[i].amounts[k] = amounts[k] }
    }

    /// The cups on her side waiting to be made or served, by coaster.
    var homeCups: [CoffeeCup] { cups.filter { $0.state == .home }.sorted { $0.slot < $1.slot } }

    /// Runs one customer state on (the preview stages scenes): seconds to pretend have passed in its current state.
    func debugAge(customer id: Int, by s: Double) {
        guard let i = customers.firstIndex(where: { $0.id == id }) else { return }
        customers[i].stateAt -= s
    }
}

// MARK: - The customers

/// The people at the counter, drawn in the doctor's style (DoctorArt): a deep violet ink outline, soft vertical
/// gradients, round heads with blush, dot eyes with a glint, the same proportions as the doctor in her pill. They sit
/// behind the counter, so we see them from the waist up; `drawBody` is everything behind the counter's edge,
/// `drawHands` their hands resting on it (or holding the cup).
enum CoffeeFolk {
    static let variants = 8
    static let names = ["student", "Amo", "nurse", "the doctor", "Teta", "suit", "curls", "beanie"]
    /// How much each one likes [ahweh, lemonade, nescafé, latte].
    static let taste: [[Double]] = [[1, 2, 4, 2], [6, 1, 1, 0.5], [2, 1, 4, 3], [5, 1, 1, 3],
                                    [5, 2, 1, 0.5], [4, 0.5, 1, 3], [1, 4, 1, 3], [1, 3, 0.5, 5]]
    static let skinsFor: [[Int]] = [[0, 1, 2], [1, 3], [0, 2, 3], [4], [0, 3], [1, 2], [2, 1], [3, 0]]

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }

    static let ink = DoctorArt.ink
    static let faceInk = DoctorArt.faceInk
    static let blush = DoctorArt.blush
    static let skins: [(NSColor, NSColor)] = [
        (rgb(0.98, 0.83, 0.70), rgb(0.91, 0.70, 0.56)),
        (rgb(0.93, 0.75, 0.60), rgb(0.84, 0.62, 0.48)),
        (rgb(0.82, 0.62, 0.46), rgb(0.70, 0.50, 0.36)),
        (rgb(0.96, 0.79, 0.66), rgb(0.88, 0.66, 0.52)),
        (DoctorArt.skin, DoctorArt.skinDark),
    ]

    enum Mood { case neutral, happy, worried, cross, sip, surprised }

    struct Pose {
        var mood: Mood = .neutral
        var blink: CGFloat = 0
        var look: CGFloat = 0
        var bob: CGFloat = 0
        /// Points down (rising onto the stool, leaving).
        var sink: CGFloat = 0
        var shake: CGFloat = 0
        /// 0 ... 1: the cup at the mouth.
        var sip: CGFloat = 0
        /// Where hand B goes to sip (figure space): under the chin for a small cup, lower for a tall glass.
        var sipTo = CGPoint(x: 1.2, y: -12.4)
        var alpha: CGFloat = 1
        var hairSwing: CGFloat = 0
    }

    /// Their figure space: origin at the (hidden) feet, +y down, 1 unit = 0.92 pt (the doctor's size).
    static let feetY: CGFloat = 25.2
    static let k: CGFloat = 0.92

    // MARK: helpers (the doctor's)

    private static func gradient(_ path: NSBezierPath, _ top: NSColor, _ bottom: NSColor) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let b = path.bounds
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        let grad = CGGradient(colorsSpace: CoffeeArt.space, colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1])!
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

    private static func stroke(_ p: NSBezierPath, _ c: NSColor, _ w: CGFloat) {
        c.setStroke(); p.lineWidth = w; p.lineCapStyle = .round; p.lineJoinStyle = .round; p.stroke()
    }

    // MARK: what they wear

    /// Torso (top, bottom) and sleeve colours.
    static func clothes(_ v: Int) -> (NSColor, NSColor, NSColor) {
        switch v {
        case 0: return (rgb(0.45, 0.49, 0.94), rgb(0.31, 0.33, 0.76), rgb(0.40, 0.44, 0.88))         // hoodie
        case 1: return (rgb(0.60, 0.40, 0.27), rgb(0.45, 0.29, 0.19), rgb(0.56, 0.37, 0.25))         // cardigan
        case 2: return (rgb(1.00, 0.60, 0.76), rgb(0.89, 0.43, 0.62), rgb(1.00, 0.60, 0.76))         // pink scrubs
        case 3: return (DoctorArt.coatTop, DoctorArt.coatBot, DoctorArt.coatTop)                       // the white coat
        case 4: return (rgb(0.72, 0.58, 0.86), rgb(0.55, 0.41, 0.70), rgb(0.68, 0.54, 0.82))         // lilac cardigan
        case 5: return (rgb(0.24, 0.29, 0.48), rgb(0.13, 0.16, 0.31), rgb(0.22, 0.27, 0.45))         // navy suit
        case 6: return (rgb(1.00, 0.79, 0.30), rgb(0.93, 0.60, 0.17), rgb(1.00, 0.76, 0.28))         // mustard top
        default: return (rgb(0.42, 0.58, 0.82), rgb(0.27, 0.41, 0.64), rgb(0.40, 0.55, 0.80))       // denim jacket
        }
    }

    /// The hand positions in figure space: A rests on the counter; B rests, or brings the cup to the mouth.
    static func handA(_ p: Pose) -> CGPoint { CGPoint(x: -5.3, y: -4.6) }
    static func handB(_ p: Pose) -> CGPoint {
        let rest = CGPoint(x: 5.3, y: -4.6), mouth = CGPoint(x: p.sipTo.x, y: p.sipTo.y - p.bob)
        return CGPoint(x: rest.x + (mouth.x - rest.x) * p.sip, y: rest.y + (mouth.y - rest.y) * p.sip)
    }
    /// A figure point in bar points.
    static func bar(_ q: CGPoint, x: CGFloat, pose p: Pose) -> CGPoint {
        CGPoint(x: x + p.shake + q.x * k, y: feetY + p.sink + q.y * k)
    }

    // MARK: drawing

    /// Everything behind the counter's edge: hair, body, arms, head, face, hat.
    static func drawBody(_ v: Int, skin si: Int, x: CGFloat, pose p: Pose) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        defer { g.restoreGState() }
        if p.alpha < 0.999 { g.setAlpha(p.alpha); g.beginTransparencyLayer(auxiliaryInfo: nil) }
        g.translateBy(x: x + p.shake, y: feetY + p.sink)
        g.scaleBy(x: k, y: k)
        let top: CGFloat = -13 - p.bob, cy: CGFloat = -17.5 - p.bob
        let (skin, skinDark) = skins[min(si, skins.count - 1)]
        hairBehind(v, cy: cy, swing: p.hairSwing)
        torso(v, top: top, skin: skin)
        arms(v, top: top, pose: p, skin: skin)
        if [0, 1, 5, 7].contains(v) {                                      // ears (short hair)
            for s in [CGFloat(-1), 1] { solid(dot(CGPoint(x: s * 4.7, y: cy + 0.9), 1.15), skin, skinDark, line: 0.55) }
        }
        let head = NSBezierPath(ovalIn: NSRect(x: -4.9, y: cy - 4.5, width: 9.8, height: 9.0))
        solid(head, skin, skinDark)
        hairFront(v, cy: cy, head: head)
        face(v, p, cy: cy)
        accessories(v, cy: cy, top: top)
        if p.alpha < 0.999 { g.endTransparencyLayer() }
    }

    /// The hands on the counter (drawn over it), and the cup in hand B when there is one (`cup` draws it at a point).
    static func drawHands(_ v: Int, skin si: Int, x: CGFloat, pose p: Pose, cup: ((CGPoint, CGFloat) -> Void)? = nil) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let (skin, _) = skins[min(si, skins.count - 1)]
        g.saveGState()
        defer { g.restoreGState() }
        if p.alpha < 0.999 { g.setAlpha(p.alpha) }
        let a = bar(handA(p), x: x, pose: p), b = bar(handB(p), x: x, pose: p)
        let r: CGFloat = 1.35 * k
        // a hand that has sunk below the counter's edge is hidden by it
        if a.y < CoffeeLayout.counterTop + 1.2 { solid(dot(a, r), skin, line: 0.5) }
        if let cup { cup(CGPoint(x: b.x + 0.2, y: b.y + 1.3), p.sip) }
        if b.y < CoffeeLayout.counterTop + 1.2 { solid(dot(b, r), skin, line: 0.5) }
    }

    private static func hairBehind(_ v: Int, cy: CGFloat, swing: CGFloat) {
        switch v {
        case 2:                                                            // the nurse's bun, on top
            solid(dot(CGPoint(x: 0.6, y: cy - 5.4), 2.4), rgb(0.16, 0.10, 0.09), rgb(0.08, 0.05, 0.05), line: 0.6)
        case 3:                                                            // the doctor's long hair and ponytail
            let hairTop = DoctorArt.hairTop, hairBot = DoctorArt.hairBot
            for s in [CGFloat(-1), 1] {
                let lock = NSBezierPath()
                lock.move(to: CGPoint(x: s * 4.2, y: cy - 2.2))
                lock.curve(to: CGPoint(x: s * 5.6, y: cy + 5.7), controlPoint1: CGPoint(x: s * 6.3, y: cy - 0.6), controlPoint2: CGPoint(x: s * 6.5, y: cy + 3.3))
                lock.curve(to: CGPoint(x: s * 3.3, y: cy + 5.5), controlPoint1: CGPoint(x: s * 5.1, y: cy + 6.8), controlPoint2: CGPoint(x: s * 3.7, y: cy + 6.5))
                lock.close()
                solid(lock, hairTop, hairBot, line: 0.6)
            }
            let base = CGPoint(x: -4.3, y: cy - 1.9)
            let ang = (22 + 24 * swing) * .pi / 180
            let len: CGFloat = 7.6
            let dir = CGPoint(x: -sin(ang), y: cos(ang)), nrm = CGPoint(x: -dir.y, y: dir.x)
            func P(_ along: CGFloat, _ across: CGFloat) -> CGPoint {
                CGPoint(x: base.x + dir.x * along + nrm.x * across, y: base.y + dir.y * along + nrm.y * across)
            }
            let tail = NSBezierPath()
            tail.move(to: P(0, -1.2))
            tail.curve(to: P(len, 0), controlPoint1: P(len * 0.35, -2.9), controlPoint2: P(len * 0.8, -1.9))
            tail.curve(to: P(0, 1.2), controlPoint1: P(len * 0.8, 1.9), controlPoint2: P(len * 0.35, 2.9))
            tail.close()
            solid(tail, hairTop, hairBot, line: 0.6)
        case 4:                                                            // Teta's headscarf, behind
            solid(NSBezierPath(ovalIn: NSRect(x: -6.2, y: cy - 6.1, width: 12.4, height: 12.8)), rgb(0.98, 0.95, 0.97), rgb(0.86, 0.80, 0.90), line: 0.7)
        case 6:                                                            // a cloud of curls
            let c1 = rgb(0.36, 0.18, 0.11), c2 = rgb(0.22, 0.10, 0.06)
            var pts: [CGPoint] = []
            for d in stride(from: -180.0, to: 180.0, by: 26.0) where !(d > 48 && d < 132) {
                let a = d * .pi / 180
                pts.append(CGPoint(x: 5.5 * cos(a), y: cy - 0.6 + 5.6 * sin(a)))
            }
            for q in pts { let c = dot(q, 2.5); ink.setStroke(); c.lineWidth = 1.3; c.stroke() }
            for q in pts { gradient(dot(q, 2.5), c1, c2) }
            gradient(NSBezierPath(ovalIn: NSRect(x: -5.6, y: cy - 6.0, width: 11.2, height: 11.0)), c1, c2)
        default:
            break
        }
    }

    private static func torso(_ v: Int, top: CGFloat, skin: NSColor) {
        let (c1, c2, _) = clothes(v)
        let hem: CGFloat = -2.6
        let body = NSBezierPath(roundedRect: NSRect(x: -5.0, y: top, width: 10.0, height: hem - top), xRadius: 2.2, yRadius: 2.2)
        if v == 0 {                                                        // the hood, bunched behind the neck
            solid(NSBezierPath(ovalIn: NSRect(x: -4.4, y: top - 1.9, width: 8.8, height: 3.6)), rgb(0.34, 0.37, 0.80), line: 0.6)
        }
        solid(body, c1, c2)
        switch v {
        case 0:
            for s in [CGFloat(-1), 1] {
                let strap = NSBezierPath(); strap.move(to: CGPoint(x: s * 3.5, y: top + 0.2)); strap.line(to: CGPoint(x: s * 3.1, y: top + 8.5))
                stroke(strap, ink, 1.9); stroke(strap, rgb(0.20, 0.20, 0.27), 1.2)
                let cord = NSBezierPath(); cord.move(to: CGPoint(x: s * 1.1, y: top + 0.9)); cord.line(to: CGPoint(x: s * 1.3, y: top + 4.0))
                stroke(cord, .white, 0.5)
            }
        case 1:
            let shirt = NSBezierPath()
            shirt.move(to: CGPoint(x: -2.0, y: top + 0.1)); shirt.line(to: CGPoint(x: 2.0, y: top + 0.1)); shirt.line(to: CGPoint(x: 0.9, y: top + 9.5))
            shirt.line(to: CGPoint(x: -0.9, y: top + 9.5)); shirt.close()
            solid(shirt, rgb(0.96, 0.96, 0.94), line: 0.5)
            for s in [CGFloat(-1), 1] {                                     // the collar's points
                let c = NSBezierPath(); c.move(to: CGPoint(x: s * 0.2, y: top + 0.2)); c.line(to: CGPoint(x: s * 2.2, y: top + 0.1)); c.line(to: CGPoint(x: s * 1.0, y: top + 2.3)); c.close()
                solid(c, .white, line: 0.45)
            }
            rgb(0.85, 0.72, 0.45).setFill()
            for y in [top + 3.6, top + 6.0, top + 8.4] { dot(CGPoint(x: -1.4, y: y), 0.35).fill() }
        case 2:
            let vee = NSBezierPath(); vee.move(to: CGPoint(x: -1.9, y: top + 0.1)); vee.line(to: CGPoint(x: 1.9, y: top + 0.1)); vee.line(to: CGPoint(x: 0, y: top + 3.0)); vee.close()
            solid(vee, skin, line: 0.5)
            let lan = NSBezierPath(); lan.move(to: CGPoint(x: -1.7, y: top + 0.2)); lan.line(to: CGPoint(x: -0.1, y: top + 5.3)); lan.line(to: CGPoint(x: 1.7, y: top + 0.2))
            stroke(lan, rgb(0.18, 0.36, 0.78), 0.55)
            solid(NSBezierPath(roundedRect: NSRect(x: -1.2, y: top + 5.1, width: 2.4, height: 2.8), xRadius: 0.4, yRadius: 0.4), .white, line: 0.45)
            rgb(0.18, 0.36, 0.78).setFill(); NSBezierPath(rect: NSRect(x: -0.9, y: top + 5.6, width: 1.8, height: 0.5)).fill()
            let pocket = NSBezierPath(roundedRect: NSRect(x: 1.7, y: top + 5.0, width: 2.3, height: 1.9), xRadius: 0.4, yRadius: 0.4)
            stroke(pocket, rgb(0.80, 0.36, 0.55), 0.45)
        case 3:
            let vee = NSBezierPath(); vee.move(to: CGPoint(x: -2.1, y: top + 0.1)); vee.line(to: CGPoint(x: 2.1, y: top + 0.1)); vee.line(to: CGPoint(x: 0, y: top + 3.9)); vee.close()
            solid(vee, DoctorArt.scrub, line: 0.55)
            let seam = NSBezierPath(); seam.move(to: CGPoint(x: 0, y: top + 4.4)); seam.line(to: CGPoint(x: 0, y: hem - 0.3))
            stroke(seam, ink.withAlphaComponent(0.35), 0.5)
            let pocket = NSBezierPath(roundedRect: NSRect(x: -3.9, y: top + 5.2, width: 2.3, height: 1.9), xRadius: 0.4, yRadius: 0.4)
            stroke(pocket, ink.withAlphaComponent(0.35), 0.5)
            let pen = NSBezierPath(); pen.move(to: CGPoint(x: -3.1, y: top + 4.7)); pen.line(to: CGPoint(x: -3.1, y: top + 5.9))
            stroke(pen, DoctorArt.steth, 0.6)
            for s in [CGFloat(-1), 1] {
                let tube = NSBezierPath()
                tube.move(to: CGPoint(x: s * 2.3, y: top + 0.2))
                tube.curve(to: CGPoint(x: 0.7, y: top + 5.2), controlPoint1: CGPoint(x: s * 3.4, y: top + 3.0), controlPoint2: CGPoint(x: s * 1.8, y: top + 5.0))
                stroke(tube, DoctorArt.steth, 0.95)
            }
            solid(dot(CGPoint(x: 0.7, y: top + 5.9), 1.15), rgb(0.88, 0.92, 0.97), line: 0.5)
        case 4:
            // the scarf's ends drape over her shoulders, a brooch where they cross
            let drape = NSBezierPath()
            drape.move(to: CGPoint(x: -3.8, y: top - 0.6)); drape.curve(to: CGPoint(x: 0, y: top + 4.6), controlPoint1: CGPoint(x: -3.8, y: top + 2.6), controlPoint2: CGPoint(x: -1.6, y: top + 4.4))
            drape.curve(to: CGPoint(x: 3.8, y: top - 0.6), controlPoint1: CGPoint(x: 1.6, y: top + 4.4), controlPoint2: CGPoint(x: 3.8, y: top + 2.6))
            drape.close()
            solid(drape, rgb(0.98, 0.95, 0.97), rgb(0.88, 0.82, 0.91), line: 0.55)
            solid(dot(CGPoint(x: 0, y: top + 4.1), 0.75), rgb(0.95, 0.75, 0.30), line: 0.4)
            rgb(0.95, 0.88, 0.96).setFill()
            for y in [top + 6.4, top + 8.4] { dot(CGPoint(x: 0, y: y), 0.35).fill() }
        case 5:
            let shirt = NSBezierPath(); shirt.move(to: CGPoint(x: -2.3, y: top + 0.1)); shirt.line(to: CGPoint(x: 2.3, y: top + 0.1)); shirt.line(to: CGPoint(x: 0, y: top + 5.4)); shirt.close()
            solid(shirt, rgb(0.97, 0.97, 0.99), line: 0.5)
            let tie = NSBezierPath()
            tie.move(to: CGPoint(x: -0.7, y: top + 0.5)); tie.line(to: CGPoint(x: 0.7, y: top + 0.5)); tie.line(to: CGPoint(x: 0.35, y: top + 1.5))
            tie.line(to: CGPoint(x: 0.9, y: top + 5.4)); tie.line(to: CGPoint(x: 0, y: top + 6.4)); tie.line(to: CGPoint(x: -0.9, y: top + 5.4)); tie.line(to: CGPoint(x: -0.35, y: top + 1.5)); tie.close()
            solid(tie, rgb(0.92, 0.20, 0.26), rgb(0.72, 0.10, 0.18), line: 0.45)
            for s in [CGFloat(-1), 1] {
                let lapel = NSBezierPath(); lapel.move(to: CGPoint(x: s * 2.4, y: top + 0.2)); lapel.line(to: CGPoint(x: s * 0.8, y: top + 6.0))
                stroke(lapel, rgb(0.40, 0.46, 0.68), 0.55)
            }
            solid(NSBezierPath(rect: NSRect(x: -3.9, y: top + 3.4, width: 1.5, height: 0.8)), .white, line: 0.3)
        case 6:
            let neck = NSBezierPath()
            neck.move(to: CGPoint(x: -2.4, y: top + 0.1))
            neck.curve(to: CGPoint(x: 2.4, y: top + 0.1), controlPoint1: CGPoint(x: -2.2, y: top + 2.9), controlPoint2: CGPoint(x: 2.2, y: top + 2.9))
            neck.close()
            solid(neck, skin, line: 0.5)
            solid(dot(CGPoint(x: 0, y: top + 2.3), 0.5), rgb(0.98, 0.82, 0.35), line: 0.35)
        default:
            let tee = NSBezierPath(); tee.move(to: CGPoint(x: -2.2, y: top + 0.1)); tee.line(to: CGPoint(x: 2.2, y: top + 0.1)); tee.line(to: CGPoint(x: 1.2, y: top + 9)); tee.line(to: CGPoint(x: -1.2, y: top + 9)); tee.close()
            solid(tee, rgb(0.97, 0.96, 0.93), line: 0.5)
            let neck = NSBezierPath(); neck.move(to: CGPoint(x: -1.3, y: top + 0.1)); neck.curve(to: CGPoint(x: 1.3, y: top + 0.1), controlPoint1: CGPoint(x: -1.1, y: top + 1.7), controlPoint2: CGPoint(x: 1.1, y: top + 1.7))
            neck.close(); solid(neck, skin, line: 0.45)
            for s in [CGFloat(-1), 1] {
                let pocket = NSBezierPath(roundedRect: NSRect(x: s > 0 ? 1.9 : -4.1, y: top + 3.4, width: 2.2, height: 2.0), xRadius: 0.35, yRadius: 0.35)
                stroke(pocket, rgb(0.22, 0.34, 0.56), 0.5)
                rgb(0.86, 0.72, 0.42).setFill(); dot(CGPoint(x: s > 0 ? 3.0 : -3.0, y: top + 3.8), 0.35).fill()
            }
        }
    }

    private static func arms(_ v: Int, top: CGFloat, pose p: Pose, skin: NSColor) {
        let (_, _, sleeve) = clothes(v)
        for s in [CGFloat(-1), 1] {
            let shoulder = CGPoint(x: s * 4.6, y: top + 1.5)
            let hand = s < 0 ? handA(p) : handB(p)
            var elbow: CGPoint? = nil
            if s > 0 && p.sip > 0.01 {
                let e = CGPoint(x: 6.6, y: -7.4 - p.bob)
                elbow = CGPoint(x: shoulder.x + (e.x - shoulder.x) * 1.0, y: shoulder.y + (e.y - shoulder.y) * 1.0)
            }
            let shortSleeve = v == 2
            func seg(_ a: CGPoint, _ b: CGPoint) {
                if shortSleeve {
                    limb(a, b, width: 2.2, fill: skin)
                } else {
                    limb(a, b, width: 2.5, fill: sleeve)
                }
            }
            if let e = elbow { seg(shoulder, e); seg(e, hand) } else { seg(shoulder, hand) }
            if shortSleeve {
                let end = elbow ?? hand
                limb(shoulder, CGPoint(x: shoulder.x + (end.x - shoulder.x) * 0.4, y: shoulder.y + (end.y - shoulder.y) * 0.4), width: 2.7, fill: sleeve)
            }
        }
    }

    private static func hairFront(_ v: Int, cy: CGFloat, head: NSBezierPath) {
        func inHead(_ body: () -> Void) {
            NSGraphicsContext.saveGraphicsState(); head.addClip(); body(); NSGraphicsContext.restoreGraphicsState()
            ink.setStroke(); head.lineWidth = 0.7; head.stroke()
        }
        switch v {
        case 0:                                                            // short, messy, dark
            let c1 = rgb(0.22, 0.14, 0.10), c2 = rgb(0.10, 0.06, 0.05)
            let hair = NSBezierPath()
            hair.move(to: CGPoint(x: -5.3, y: cy + 0.4))
            let edge: [(CGFloat, CGFloat)] = [(-4.6, -1.2), (-3.7, -2.7), (-2.7, -1.7), (-1.5, -3.1), (-0.2, -2.0), (1.1, -3.2), (2.4, -2.1), (3.6, -2.9), (4.5, -1.4), (5.3, 0.2)]
            for (x, y) in edge { hair.line(to: CGPoint(x: x, y: cy + y)) }
            hair.curve(to: CGPoint(x: -5.3, y: cy + 0.4), controlPoint1: CGPoint(x: 6.4, y: cy - 7.2), controlPoint2: CGPoint(x: -6.4, y: cy - 7.2))
            hair.close()
            solid(hair, c1, c2, line: 0.6)
            NSColor.white.withAlphaComponent(0.25).setStroke()
            let sheen = NSBezierPath(); sheen.move(to: CGPoint(x: -2.6, y: cy - 4.4)); sheen.curve(to: CGPoint(x: 1.0, y: cy - 4.8), controlPoint1: CGPoint(x: -1.6, y: cy - 5.0), controlPoint2: CGPoint(x: 0, y: cy - 5.1))
            stroke(sheen, NSColor.white.withAlphaComponent(0.28), 0.5)
        case 1:                                                            // white at the temples, a flat cap
            for s in [CGFloat(-1), 1] {
                solid(NSBezierPath(ovalIn: NSRect(x: s * 4.4 - 1.2, y: cy - 1.6, width: 2.4, height: 3.4)), rgb(0.94, 0.94, 0.95), rgb(0.80, 0.80, 0.84), line: 0.5)
            }
            let cap = NSBezierPath()
            cap.move(to: CGPoint(x: -5.4, y: cy - 0.9))
            cap.curve(to: CGPoint(x: 4.4, y: cy - 2.0), controlPoint1: CGPoint(x: -5.8, y: cy - 6.6), controlPoint2: CGPoint(x: 3.4, y: cy - 6.9))
            cap.curve(to: CGPoint(x: 7.6, y: cy - 0.7), controlPoint1: CGPoint(x: 6.0, y: cy - 2.0), controlPoint2: CGPoint(x: 7.4, y: cy - 1.4))
            cap.curve(to: CGPoint(x: 3.0, y: cy - 0.8), controlPoint1: CGPoint(x: 6.0, y: cy - 0.1), controlPoint2: CGPoint(x: 4.4, y: cy - 0.5))
            cap.curve(to: CGPoint(x: -5.4, y: cy - 0.9), controlPoint1: CGPoint(x: 0.6, y: cy - 1.4), controlPoint2: CGPoint(x: -3.2, y: cy - 1.2))
            cap.close()
            solid(cap, rgb(0.58, 0.53, 0.47), rgb(0.40, 0.36, 0.32), line: 0.65)
            let band = NSBezierPath(); band.move(to: CGPoint(x: -5.0, y: cy - 1.9)); band.curve(to: CGPoint(x: 3.6, y: cy - 2.4), controlPoint1: CGPoint(x: -2.4, y: cy - 2.6), controlPoint2: CGPoint(x: 1.2, y: cy - 2.8))
            stroke(band, rgb(0.30, 0.27, 0.24), 0.5)
            rgb(0.72, 0.66, 0.58).setFill()
            for (x, y) in [(-3.2, -4.0), (-1.0, -4.8), (1.4, -4.4), (-2.0, -3.0), (0.4, -3.4), (2.6, -3.2)] as [(CGFloat, CGFloat)] {
                dot(CGPoint(x: x, y: cy + y), 0.28).fill()
            }
        case 2:                                                            // hair pulled back, a centre part
            inHead {
                let hair = NSBezierPath()
                hair.move(to: CGPoint(x: -5.6, y: cy + 1.4))
                hair.curve(to: CGPoint(x: 0, y: cy - 2.9), controlPoint1: CGPoint(x: -4.6, y: cy - 1.8), controlPoint2: CGPoint(x: -2.0, y: cy - 2.9))
                hair.curve(to: CGPoint(x: 5.6, y: cy + 1.4), controlPoint1: CGPoint(x: 2.0, y: cy - 2.9), controlPoint2: CGPoint(x: 4.6, y: cy - 1.8))
                hair.line(to: CGPoint(x: 5.6, y: cy - 6)); hair.line(to: CGPoint(x: -5.6, y: cy - 6)); hair.close()
                gradient(hair, rgb(0.20, 0.13, 0.11), rgb(0.08, 0.05, 0.05))
                let part = NSBezierPath(); part.move(to: CGPoint(x: 0, y: cy - 2.9)); part.line(to: CGPoint(x: 0.3, y: cy - 4.6))
                stroke(part, NSColor.white.withAlphaComponent(0.25), 0.45)
            }
        case 3:                                                            // the doctor's side-swept fringe and scrunchie
            inHead {
                let fringe = NSBezierPath()
                fringe.move(to: CGPoint(x: -5.6, y: cy + 2.2))
                fringe.curve(to: CGPoint(x: -0.9, y: cy - 2.5), controlPoint1: CGPoint(x: -5.2, y: cy - 1.0), controlPoint2: CGPoint(x: -3.0, y: cy - 2.9))
                fringe.curve(to: CGPoint(x: 5.6, y: cy + 1.4), controlPoint1: CGPoint(x: 1.6, y: cy - 2.3), controlPoint2: CGPoint(x: 4.6, y: cy - 0.5))
                let line = fringe.copy() as! NSBezierPath
                fringe.line(to: CGPoint(x: 5.6, y: cy - 6)); fringe.line(to: CGPoint(x: -5.6, y: cy - 6)); fringe.close()
                gradient(fringe, DoctorArt.hairTop, DoctorArt.hairBot)
                stroke(line, rgb(0.22, 0.12, 0.08, 0.8), 0.7)
                NSColor.white.withAlphaComponent(0.30).setFill()
                NSBezierPath(ovalIn: NSRect(x: -3.4, y: cy - 4.1, width: 3.4, height: 1.0)).fill()
            }
            solid(dot(CGPoint(x: -4.5, y: cy - 1.9), 1.15), DoctorArt.scrunchie, line: 0.5)
        case 4:                                                            // the scarf frames her face
            let ring = NSBezierPath(ovalIn: NSRect(x: -6.0, y: cy - 6.0, width: 12.0, height: 12.4))
            ring.append(NSBezierPath(ovalIn: NSRect(x: -4.1, y: cy - 3.3, width: 8.2, height: 8.8)))
            ring.windingRule = .evenOdd
            gradient(ring, rgb(0.99, 0.96, 0.98), rgb(0.88, 0.83, 0.92))
            let inner = NSBezierPath(ovalIn: NSRect(x: -4.1, y: cy - 3.3, width: 8.2, height: 8.8))
            stroke(inner, rgb(0.64, 0.50, 0.80), 0.6)
            let outer = NSBezierPath(ovalIn: NSRect(x: -6.0, y: cy - 6.0, width: 12.0, height: 12.4))
            stroke(outer, ink, 0.7)
        case 5:                                                            // slicked back, a side part
            let hair = NSBezierPath()
            hair.move(to: CGPoint(x: -5.2, y: cy - 0.2))
            hair.curve(to: CGPoint(x: -1.8, y: cy - 2.9), controlPoint1: CGPoint(x: -4.8, y: cy - 2.2), controlPoint2: CGPoint(x: -3.4, y: cy - 2.9))
            hair.curve(to: CGPoint(x: 5.2, y: cy - 0.2), controlPoint1: CGPoint(x: 1.6, y: cy - 2.9), controlPoint2: CGPoint(x: 4.6, y: cy - 2.0))
            hair.curve(to: CGPoint(x: -5.2, y: cy - 0.2), controlPoint1: CGPoint(x: 6.2, y: cy - 7.4), controlPoint2: CGPoint(x: -6.2, y: cy - 7.4))
            hair.close()
            solid(hair, rgb(0.17, 0.13, 0.12), rgb(0.07, 0.05, 0.05), line: 0.6)
            let part = NSBezierPath(); part.move(to: CGPoint(x: -1.8, y: cy - 2.9)); part.curve(to: CGPoint(x: -2.6, y: cy - 5.4), controlPoint1: CGPoint(x: -2.0, y: cy - 3.9), controlPoint2: CGPoint(x: -2.3, y: cy - 4.8))
            stroke(part, NSColor.white.withAlphaComponent(0.35), 0.45)
            let sheen = NSBezierPath(); sheen.move(to: CGPoint(x: 0.4, y: cy - 4.9)); sheen.curve(to: CGPoint(x: 3.6, y: cy - 3.6), controlPoint1: CGPoint(x: 1.6, y: cy - 5.1), controlPoint2: CGPoint(x: 2.8, y: cy - 4.6))
            stroke(sheen, NSColor.white.withAlphaComponent(0.25), 0.5)
            inHead {                                                       // stubble along the jaw
                NSColor.black.withAlphaComponent(0.10).setFill()
                NSBezierPath(ovalIn: NSRect(x: -4.8, y: cy + 1.6, width: 9.6, height: 4.6)).fill()
            }
        case 6:                                                            // curls across the forehead
            inHead {
                let c1 = rgb(0.36, 0.18, 0.11), c2 = rgb(0.22, 0.10, 0.06)
                let band = NSBezierPath(rect: NSRect(x: -6, y: cy - 6, width: 12, height: 3.6))
                gradient(band, c1, c2)
                for (i, x) in stride(from: -4.2, through: 4.2, by: 1.7).enumerated() {
                    let y = cy - 2.6 + (i % 2 == 0 ? 0.2 : -0.3)
                    gradient(dot(CGPoint(x: x, y: y), 1.25), c1, c2)
                    stroke(NSBezierPath(ovalIn: NSRect(x: x - 0.6, y: y - 0.3, width: 1.2, height: 0.9)), NSColor.white.withAlphaComponent(0.12), 0.4)
                }
            }
        default:                                                           // a mustard beanie
            for s in [CGFloat(-1), 1] {
                solid(NSBezierPath(ovalIn: NSRect(x: s * 4.3 - 1.0, y: cy - 1.6, width: 2.0, height: 2.6)), rgb(0.36, 0.22, 0.14), line: 0.45)
            }
            let hat = NSBezierPath()
            hat.move(to: CGPoint(x: -5.5, y: cy - 0.9))
            hat.curve(to: CGPoint(x: 5.5, y: cy - 0.9), controlPoint1: CGPoint(x: -6.0, y: cy - 8.4), controlPoint2: CGPoint(x: 6.0, y: cy - 8.4))
            hat.close()
            solid(hat, rgb(0.97, 0.69, 0.22), rgb(0.84, 0.51, 0.12), line: 0.65)
            let fold = NSBezierPath(roundedRect: NSRect(x: -5.7, y: cy - 2.9, width: 11.4, height: 2.4), xRadius: 1.1, yRadius: 1.1)
            solid(fold, rgb(0.90, 0.60, 0.16), rgb(0.80, 0.48, 0.10), line: 0.6)
            for x in stride(from: CGFloat(-4.4), through: 4.4, by: 1.1) {
                let r = NSBezierPath(); r.move(to: CGPoint(x: x, y: cy - 2.6)); r.line(to: CGPoint(x: x, y: cy - 0.8))
                stroke(r, rgb(0.70, 0.40, 0.08, 0.55), 0.3)
            }
        }
    }

    private static func face(_ v: Int, _ p: Pose, cy: CGFloat) {
        let ey = cy + 1.3, ex: CGFloat = 1.95
        let look = p.look * 0.55
        faceInk.setFill(); faceInk.setStroke()
        // brows: worried up in the middle, cross down; Amo's are bushy and white
        if p.mood == .worried || p.mood == .cross || v == 1 {
            for s in [CGFloat(-1), 1] {
                let b = NSBezierPath()
                let inner: CGFloat = p.mood == .worried ? -2.5 : p.mood == .cross ? -1.1 : -2.0
                let outer: CGFloat = p.mood == .worried ? -1.6 : p.mood == .cross ? -2.3 : -2.0
                b.move(to: CGPoint(x: s * (ex + 1.3) + look, y: ey + outer)); b.line(to: CGPoint(x: s * (ex - 0.8) + look, y: ey + inner))
                stroke(b, v == 1 ? rgb(0.92, 0.92, 0.93) : faceInk, v == 1 ? 0.9 : 0.6)
            }
        }
        switch p.mood {
        case .happy, .sip:
            for s in [CGFloat(-1), 1] {
                let a = NSBezierPath()
                a.move(to: CGPoint(x: s * ex + look - 0.95, y: ey + 0.35))
                a.curve(to: CGPoint(x: s * ex + look + 0.95, y: ey + 0.35),
                        controlPoint1: CGPoint(x: s * ex + look - 0.4, y: ey - 1.0), controlPoint2: CGPoint(x: s * ex + look + 0.4, y: ey - 1.0))
                stroke(a, faceInk, 0.7)
            }
        default:
            let r: CGFloat = p.mood == .surprised ? 1.05 : 0.82
            let open = 1 - p.blink
            for s in [CGFloat(-1), 1] {
                let h = max(0.3, 2 * r * open)
                faceInk.setFill()
                NSBezierPath(ovalIn: NSRect(x: s * ex + look - r, y: ey - h / 2, width: 2 * r, height: h)).fill()
                if open > 0.5 {
                    NSColor.white.setFill()
                    NSBezierPath(ovalIn: NSRect(x: s * ex + look - 0.05, y: ey - h / 2 + 0.15, width: 0.55, height: 0.55)).fill()
                }
            }
        }
        // cheeks (Teta's rosier)
        (v == 4 ? rgb(1.0, 0.52, 0.62, 0.85) : blush).setFill()
        for s in [CGFloat(-1), 1] {
            NSBezierPath(ovalIn: NSRect(x: s * 3.2 - 0.75, y: ey + 1.05, width: 1.5, height: 0.9)).fill()
        }
        // the beard goes under the mouth
        if v == 7 {
            let beard = NSBezierPath()
            beard.move(to: CGPoint(x: -4.75, y: cy + 0.2))
            beard.curve(to: CGPoint(x: 0, y: cy + 6.2), controlPoint1: CGPoint(x: -4.9, y: cy + 4.4), controlPoint2: CGPoint(x: -2.6, y: cy + 6.2))
            beard.curve(to: CGPoint(x: 4.75, y: cy + 0.2), controlPoint1: CGPoint(x: 2.6, y: cy + 6.2), controlPoint2: CGPoint(x: 4.9, y: cy + 4.4))
            beard.curve(to: CGPoint(x: 0, y: cy + 2.2), controlPoint1: CGPoint(x: 3.6, y: cy + 2.0), controlPoint2: CGPoint(x: 2.0, y: cy + 1.9))
            beard.curve(to: CGPoint(x: -4.75, y: cy + 0.2), controlPoint1: CGPoint(x: -2.0, y: cy + 1.9), controlPoint2: CGPoint(x: -3.6, y: cy + 2.0))
            beard.close()
            solid(beard, rgb(0.42, 0.27, 0.17), rgb(0.27, 0.16, 0.10), line: 0.5)
        }
        let my = cy + 3.15
        faceInk.setStroke(); faceInk.setFill()
        let mouthInk = v == 7 ? rgb(0.98, 0.86, 0.80) : faceInk
        switch p.mood {
        case .happy:
            let m = NSBezierPath()
            m.move(to: CGPoint(x: -1.1, y: my)); m.line(to: CGPoint(x: 1.1, y: my))
            m.curve(to: CGPoint(x: -1.1, y: my), controlPoint1: CGPoint(x: 1.0, y: my + 1.7), controlPoint2: CGPoint(x: -1.0, y: my + 1.7))
            (v == 7 ? rgb(0.60, 0.20, 0.22) : faceInk).setFill(); m.fill()
        case .surprised, .sip:
            (v == 7 ? rgb(0.60, 0.20, 0.22) : faceInk).setFill()
            NSBezierPath(ovalIn: NSRect(x: -0.55, y: my - 0.1, width: 1.1, height: 1.3)).fill()
        case .worried:
            let m = NSBezierPath(); m.move(to: CGPoint(x: -0.9, y: my + 0.6))
            m.curve(to: CGPoint(x: 0.9, y: my + 0.6), controlPoint1: CGPoint(x: -0.3, y: my + 0.1), controlPoint2: CGPoint(x: 0.3, y: my + 0.1))
            stroke(m, mouthInk, 0.6)
        case .cross:
            let m = NSBezierPath(); m.move(to: CGPoint(x: -1.0, y: my + 0.8))
            m.curve(to: CGPoint(x: 1.0, y: my + 0.8), controlPoint1: CGPoint(x: -0.4, y: my - 0.2), controlPoint2: CGPoint(x: 0.4, y: my - 0.2))
            stroke(m, mouthInk, 0.7)
        case .neutral:
            let m = NSBezierPath(); m.move(to: CGPoint(x: -0.9, y: my))
            m.curve(to: CGPoint(x: 0.9, y: my), controlPoint1: CGPoint(x: -0.4, y: my + 0.8), controlPoint2: CGPoint(x: 0.4, y: my + 0.8))
            stroke(m, mouthInk, 0.65)
        }
        if v == 1 {                                                        // Amo's white moustache over it all
            let m = NSBezierPath()
            m.move(to: CGPoint(x: 0, y: my - 1.1))
            m.curve(to: CGPoint(x: -2.6, y: my + 0.4), controlPoint1: CGPoint(x: -1.2, y: my - 1.6), controlPoint2: CGPoint(x: -2.4, y: my - 0.9))
            m.curve(to: CGPoint(x: 0, y: my - 0.1), controlPoint1: CGPoint(x: -1.6, y: my + 0.2), controlPoint2: CGPoint(x: -0.8, y: my + 0.3))
            m.curve(to: CGPoint(x: 2.6, y: my + 0.4), controlPoint1: CGPoint(x: 0.8, y: my + 0.3), controlPoint2: CGPoint(x: 1.6, y: my + 0.2))
            m.curve(to: CGPoint(x: 0, y: my - 1.1), controlPoint1: CGPoint(x: 2.4, y: my - 0.9), controlPoint2: CGPoint(x: 1.2, y: my - 1.6))
            m.close()
            solid(m, rgb(0.98, 0.98, 0.98), rgb(0.86, 0.86, 0.90), line: 0.45)
        }
        if v == 7 {                                                        // and a moustache in the beard
            let m = NSBezierPath(); m.move(to: CGPoint(x: -1.6, y: my - 0.3)); m.curve(to: CGPoint(x: 1.6, y: my - 0.3), controlPoint1: CGPoint(x: -0.8, y: my - 1.2), controlPoint2: CGPoint(x: 0.8, y: my - 1.2))
            stroke(m, rgb(0.34, 0.21, 0.13), 0.9)
        }
    }

    private static func accessories(_ v: Int, cy: CGFloat, top: CGFloat) {
        let ey = cy + 1.3, ex: CGFloat = 1.95
        switch v {
        case 0:                                                            // round glasses
            for s in [CGFloat(-1), 1] { stroke(dot(CGPoint(x: s * ex, y: ey), 1.55), ink, 0.55) }
            let b = NSBezierPath(); b.move(to: CGPoint(x: -0.45, y: ey - 0.2)); b.line(to: CGPoint(x: 0.45, y: ey - 0.2)); stroke(b, ink, 0.5)
        case 4:                                                            // little gold glasses
            for s in [CGFloat(-1), 1] { stroke(dot(CGPoint(x: s * ex, y: ey), 1.4), rgb(0.80, 0.62, 0.26), 0.45) }
            let b = NSBezierPath(); b.move(to: CGPoint(x: -0.6, y: ey - 0.2)); b.line(to: CGPoint(x: 0.6, y: ey - 0.2)); stroke(b, rgb(0.80, 0.62, 0.26), 0.4)
        case 6:                                                            // gold hoops
            for s in [CGFloat(-1), 1] { stroke(dot(CGPoint(x: s * 5.0, y: cy + 2.9), 1.05), rgb(0.99, 0.80, 0.30), 0.5) }
        default:
            break
        }
    }
}

// MARK: - Drawing

enum CoffeeArt {
    typealias L = CoffeeLayout
    typealias E = CoffeeEngine

    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
    static func gradient(_ colors: [NSColor], _ locs: [CGFloat]) -> CGGradient {
        CGGradient(colorsSpace: space, colors: colors.map { $0.cgColor } as CFArray, locations: locs)!
    }

    static let ink = DoctorArt.ink
    static let gold = rgb(1.0, 0.80, 0.32)
    static let coffee = rgb(0.30, 0.16, 0.08)
    static let crema = rgb(0.62, 0.40, 0.20)
    static let lemon = rgb(1.0, 0.90, 0.40)
    static let milk = rgb(0.95, 0.90, 0.82)
    static let nescafeMilk = rgb(0.78, 0.58, 0.38)
    static let foam = rgb(0.99, 0.97, 0.92)

    // MARK: Fonts and words

    private static func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard let d = base.fontDescriptor.withDesign(.rounded) else { return base }
        return NSFont(descriptor: d, size: size) ?? base
    }
    static let titleFont = rounded(12.5, .bold)
    static let hintFont = rounded(8.5, .semibold)
    static let smallFont = rounded(6.8, .bold)
    static let popFont = rounded(8.5, .heavy)
    static let bubbleFont = rounded(6.5, .bold)
    static let scoreFont = NSFont.monospacedDigitSystemFont(ofSize: 7.6, weight: .heavy)
    static let comboFont = rounded(6.4, .heavy)
    static let bigFont = rounded(12.5, .heavy)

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

    // MARK: Small helpers

    static func fill(_ p: NSBezierPath, _ c: NSColor) { c.setFill(); p.fill() }
    static func rect(_ r: NSRect, _ c: NSColor) { c.setFill(); NSBezierPath(rect: r).fill() }
    static func oval(_ r: NSRect, _ c: NSColor) { c.setFill(); NSBezierPath(ovalIn: r).fill() }
    static func round(_ r: NSRect, _ rad: CGFloat, _ c: NSColor) { c.setFill(); NSBezierPath(roundedRect: r, xRadius: rad, yRadius: rad).fill() }
    static func line(_ a: CGPoint, _ b: CGPoint, _ c: NSColor, _ w: CGFloat) {
        let p = NSBezierPath(); p.move(to: a); p.line(to: b); p.lineWidth = w; p.lineCapStyle = .round; c.setStroke(); p.stroke()
    }
    static func stroke(_ p: NSBezierPath, _ c: NSColor, _ w: CGFloat) {
        c.setStroke(); p.lineWidth = w; p.lineCapStyle = .round; p.lineJoinStyle = .round; p.stroke()
    }
    static func vgrad(_ p: NSBezierPath, _ top: NSColor, _ bottom: NSColor) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let b = p.bounds
        NSGraphicsContext.saveGraphicsState()
        p.addClip()
        g.drawLinearGradient(gradient([top, bottom], [0, 1]), start: CGPoint(x: 0, y: b.minY), end: CGPoint(x: 0, y: b.maxY), options: [])
        NSGraphicsContext.restoreGraphicsState()
    }
    static func solid(_ p: NSBezierPath, _ top: NSColor, _ bottom: NSColor? = nil, line w: CGFloat = 0.6, edge: NSColor = ink) {
        if let bottom { vgrad(p, top, bottom) } else { fill(p, top) }
        stroke(p, edge, w)
    }
    static func glow(_ c: CGPoint, _ r: CGFloat, _ color: NSColor) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.drawRadialGradient(gradient([color, color.withAlphaComponent(0)], [0, 1]), startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
    }
    static func smooth(_ x: Double) -> CGFloat { let u = CGFloat(min(max(x, 0), 1)); return u * u * (3 - 2 * u) }
    static func backOut(_ x: CGFloat) -> CGFloat {
        let u = min(max(x, 0), 1), s: CGFloat = 1.7
        let v = u - 1
        return 1 + (s + 1) * v * v * v + s * v * v
    }
    /// A steady pseudo-random number in 0..<1 from integers (the wall's grain, the cups' twinkle).
    static func unit(_ a: Int, _ b: Int) -> CGFloat {
        var h = UInt32(truncatingIfNeeded: a &* 73856093 ^ b &* 19349663)
        h = (h ^ (h >> 13)) &* 1274126177
        return CGFloat(h % 1000) / 1000
    }

    // MARK: The pictures drawn once

    struct Layer { let image: CGImage; let rect: CGRect; let scale: CGFloat; let width: CGFloat }
    private(set) static var layers: [String: Layer] = [:]
    /// The preview draws a frame all in vectors to compare.
    static var drawsFromCache = true
    static func forgetLayers() { layers = [:]; sprites = [:] }

    /// Small pictures drawn once at >= 2 px a pt and placed every frame: each customer's body in each mood (11 of them
    /// drawn in vectors cost a packed frame over 5 ms through a layer-backed window), each order bubble.
    struct Sprite { let image: CGImage; let rect: CGRect; let scale: CGFloat }
    private(set) static var sprites: [String: Sprite] = [:]

    /// A sprite of `r` (its own points, around its anchor at 0,0), painted once at `s` pixels a point.
    static func sprite(_ key: String, rect r: CGRect, scale s: CGFloat, paint: () -> Void) -> Sprite? {
        let k = "\(key)@\(s)"
        if let sp = sprites[k] { return sp }
        let pw = Int((r.width * s).rounded(.up)), ph = Int((r.height * s).rounded(.up))
        guard pw > 0, ph > 0, let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let h = CGFloat(ph) / s
        ctx.scaleBy(x: s, y: s)
        ctx.translateBy(x: 0, y: h); ctx.scaleBy(x: 1, y: -1)
        ctx.translateBy(x: -r.minX, y: -r.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        paint()
        NSGraphicsContext.restoreGraphicsState()
        guard let img = ctx.makeImage() else { return nil }
        let sp = Sprite(image: img, rect: CGRect(x: r.minX, y: r.minY, width: CGFloat(pw) / s, height: h), scale: s)
        sprites[k] = sp
        return sp
    }

    /// Places a sprite with its anchor at p (snapped to whole device pixels, so it stays as sharp as it was drawn).
    static func place(_ sp: Sprite, at p: CGPoint, alpha: CGFloat = 1) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let x = (p.x * sp.scale).rounded() / sp.scale, y = (p.y * sp.scale).rounded() / sp.scale
        g.saveGState()
        if alpha < 0.999 { g.setAlpha(alpha) }
        g.interpolationQuality = .high
        g.translateBy(x: x + sp.rect.minX, y: y + sp.rect.minY + sp.rect.height); g.scaleBy(x: 1, y: -1)
        g.draw(sp.image, in: CGRect(x: 0, y: 0, width: sp.rect.width, height: sp.rect.height))
        g.restoreGState()
    }

    /// A customer's body: from its sprite (anchored at the stool, moved by the bob and the sink), or in vectors while
    /// the cup is on its way up or down (and when the preview asks for vectors).
    static func drawFolkBody(_ f: Folk, scale s: CGFloat) {
        let p = f.pose
        guard drawsFromCache, p.sip == 0 || p.sip == 1 else { CoffeeFolk.drawBody(f.variant, skin: f.skin, x: f.x, pose: p); return }
        var base = CoffeeFolk.Pose()
        base.mood = p.mood; base.blink = p.blink; base.sip = p.sip; base.sipTo = p.sipTo; base.look = p.look
        let key = "folk-\(f.variant)-\(f.skin)-\(p.mood)-\(Int(p.blink))-\(Int(p.sip))-\(p.sipTo.y)-\(p.look)"
        guard let sp = sprite(key, rect: CGRect(x: -10, y: -0.5, width: 20, height: 22.5), scale: s, paint: {
            CoffeeFolk.drawBody(f.variant, skin: f.skin, x: 0, pose: base)
        }) else { CoffeeFolk.drawBody(f.variant, skin: f.skin, x: f.x, pose: p); return }
        place(sp, at: CGPoint(x: f.x + p.shake, y: p.sink - p.bob * CoffeeFolk.k), alpha: p.alpha)
    }

    /// Pixels a point for a cached picture: never under 2 (the real bar's context can report 1x: that is what left
    /// v1.41.1's Two Cities pixelated), more if the window or the context has more, in steps of 0.5.
    static func cacheScale(backing: CGFloat?, context g: CGContext?) -> CGFloat {
        var s: CGFloat = 2
        if let b = backing, b > 0 { s = max(s, b) }
        if let g {
            let m = g.userSpaceToDeviceSpaceTransform
            s = max(s, min(4, (m.a * m.a + m.b * m.b).squareRoot()))
        }
        return ((s - 0.01) * 2).rounded(.up) / 2
    }

    /// A picture of `r` (bar points), painted once into its own bitmap at `s` pixels a point.
    static func layer(_ key: String, width W: CGFloat, rect r: CGRect, scale s: CGFloat, paint: () -> Void) -> Layer? {
        if let l = layers[key], l.width == W, abs(l.scale - s) < 0.01 { return l }
        let pw = Int((r.width * s).rounded(.up)), ph = Int((r.height * s).rounded(.up))
        guard pw > 0, ph > 0, let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let h = CGFloat(ph) / s
        ctx.scaleBy(x: s, y: s)
        ctx.translateBy(x: 0, y: h); ctx.scaleBy(x: 1, y: -1)              // top-down, like the bar
        ctx.translateBy(x: -r.minX, y: -r.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        paint()
        NSGraphicsContext.restoreGraphicsState()
        guard let img = ctx.makeImage() else { return nil }
        let l = Layer(image: img, rect: r, scale: s, width: W)
        layers[key] = l
        return l
    }

    /// Draws a cached picture back at exactly the points its pixels cover (never a smaller bitmap stretched up).
    static func drawLayer(_ key: String, width W: CGFloat, rect r: CGRect, scale s: CGFloat, paint: () -> Void) {
        guard drawsFromCache, let g = NSGraphicsContext.current?.cgContext, let l = layer(key, width: W, rect: r, scale: s, paint: paint) else {
            paint(); return
        }
        let w = CGFloat(l.image.width) / l.scale, h = CGFloat(l.image.height) / l.scale
        g.saveGState()
        g.interpolationQuality = .high
        g.translateBy(x: 0, y: r.minY + h); g.scaleBy(x: 1, y: -1)        // a top-down space would show it upside down
        g.draw(l.image, in: CGRect(x: r.minX, y: 0, width: w, height: h))
        g.restoreGState()
    }

    static let wallRect = { (w: CGFloat) in CGRect(x: 0, y: 0, width: w, height: 21) }
    static let counterRect = { (w: CGFloat) in CGRect(x: 0, y: 20, width: w, height: 10) }

    // MARK: The whole frame

    static func draw(_ e: E, in b: NSRect, backing: CGFloat? = nil) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let W = b.width, t = e.now
        let lay = e.phase == .playing || e.phase == .over ? e.layout : CoffeeLayout(width: W)
        let s = cacheScale(backing: backing, context: g)
        g.saveGState()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: W, height: L.height)).addClip()
        drawLayer("wall", width: W, rect: wallRect(W), scale: s) { paintWall(lay) }
        drawRadio(t, playing: e.phase == .playing)
        let folk = cast(e, lay, at: t)
        for f in folk { drawFolkBody(f, scale: s) }
        if e.phase == .playing { for c in e.customers { drawOrder(e, c, at: t, scale: s) } }
        drawLayer("counter", width: W, rect: counterRect(W), scale: s) { paintCounter(lay) }
        drawFlame(t, lit: e.phase != .over)
        for f in folk { CoffeeFolk.drawHands(f.variant, skin: f.skin, x: f.x, pose: f.pose, cup: f.cup) }
        drawCups(e, at: t)
        drawMug(e, at: t)
        drawTools(e, at: t)
        drawBits(e, at: t)
        drawPopups(e, at: t)
        drawBoard(e, at: t)
        if e.phase == .playing { drawHint(e, at: t) }
        switch e.phase {
        case .title: drawTitle(e, lay)
        case .over: drawOver(e, lay, at: t)
        case .playing: break
        }
        g.restoreGState()
        GameMenuArt.drawBack(in: NSRect(x: 0, y: 0, width: L.backWidth, height: L.height))
    }

    // MARK: The wall (drawn once)

    static let wallTop = rgb(0.17, 0.07, 0.16)
    static let wallBottom = rgb(0.33, 0.15, 0.17)

    static func paintWall(_ lay: CoffeeLayout) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let W = lay.width
        g.drawLinearGradient(gradient([wallTop, rgb(0.27, 0.11, 0.17), wallBottom], [0, 0.5, 1]), start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 21), options: [])
        // a damask of tiny diamonds on the plaster
        for x in stride(from: CGFloat(4), to: W, by: 8) {
            for (j, y) in stride(from: CGFloat(3.5), to: 14, by: 5).enumerated() {
                let cx = x + (j % 2 == 0 ? 0 : 4)
                let d = NSBezierPath(); d.move(to: CGPoint(x: cx, y: y - 0.9)); d.line(to: CGPoint(x: cx + 0.7, y: y)); d.line(to: CGPoint(x: cx, y: y + 0.9)); d.line(to: CGPoint(x: cx - 0.7, y: y)); d.close()
                fill(d, rgb(1, 0.8, 0.6, 0.05))
            }
        }
        // the wooden wainscot below
        let wain = NSRect(x: 0, y: 14.6, width: W, height: 6.4)
        vgrad(NSBezierPath(rect: wain), rgb(0.33, 0.18, 0.12), rgb(0.22, 0.11, 0.08))
        rect(NSRect(x: 0, y: 14.3, width: W, height: 0.8), rgb(0.56, 0.36, 0.22))
        rect(NSRect(x: 0, y: 15.1, width: W, height: 0.3), rgb(0, 0, 0, 0.25))
        for x in stride(from: CGFloat(6), to: W, by: 11) { rect(NSRect(x: x, y: 15.4, width: 0.5, height: 5.6), rgb(0, 0, 0, 0.18)) }
        // warm light pools from the lamps (behind everything)
        for (i, c) in decorSpots(lay).enumerated() {
            glow(CGPoint(x: c.x, y: 6), 22, rgb(1.0, 0.66, 0.36, i % 2 == 0 ? 0.20 : 0.15))
        }
        for x in lay.stools { glow(CGPoint(x: x - 4, y: 9), 18, rgb(1.0, 0.70, 0.40, 0.10)) }
        // her side: blue cement tiles behind the pots, a shelf over the cups
        paintPrepWall()
        // the decor, in the gaps between the customers
        for (i, spot) in decorSpots(lay).enumerated() { paintDecor(i, at: spot.x, room: spot.room) }
        // string lights along the top
        paintStringLights(W)
    }

    /// The middle and width of each gap between customers (a customer and their bubble take ~31 pt).
    static func decorSpots(_ lay: CoffeeLayout) -> [(x: CGFloat, room: CGFloat)] {
        var out: [(x: CGFloat, room: CGFloat)] = []
        let st = lay.stools
        for i in 0..<st.count {
            let a = st[i] + 9
            let b = i + 1 < st.count ? st[i + 1] - 24 : lay.width - 4
            if b - a >= 16 { out.append(((a + b) / 2, b - a)) }
        }
        return out
    }

    static func paintPrepWall() {
        // tiles: x 28 ... 104, y 10 ... 14.3
        let r = NSRect(x: 28, y: 10.0, width: 76, height: 4.3)
        rect(r, rgb(0.16, 0.26, 0.46))
        for x in stride(from: r.minX, to: r.maxX, by: 4.3) {
            let c = CGPoint(x: x + 2.15, y: r.midY)
            let p = NSBezierPath(); p.move(to: CGPoint(x: c.x, y: c.y - 1.5)); p.line(to: CGPoint(x: c.x + 1.5, y: c.y)); p.line(to: CGPoint(x: c.x, y: c.y + 1.5)); p.line(to: CGPoint(x: c.x - 1.5, y: c.y)); p.close()
            stroke(p, rgb(0.85, 0.80, 0.66, 0.55), 0.35)
            oval(NSRect(x: c.x - 0.4, y: c.y - 0.4, width: 0.8, height: 0.8), rgb(0.80, 0.42, 0.28, 0.8))
            rect(NSRect(x: x, y: r.minY, width: 0.25, height: r.height), rgb(0, 0, 0, 0.25))
        }
        // a shelf over the cups: jars of coffee beans, sugar, cardamom; a little radio (drawRadio adds its notes)
        let shelfY: CGFloat = 9.4
        rect(NSRect(x: 102, y: shelfY, width: 78, height: 1.1), rgb(0.55, 0.34, 0.20))
        rect(NSRect(x: 102, y: shelfY + 1.1, width: 78, height: 0.4), rgb(0, 0, 0, 0.3))
        for (k, jx) in [CGFloat(106), 113.5, 121].enumerated() {
            let jar = NSBezierPath(roundedRect: NSRect(x: jx - 2.6, y: shelfY - 5.6, width: 5.2, height: 5.6), xRadius: 1.2, yRadius: 1.2)
            fill(jar, rgb(0.85, 0.90, 0.95, 0.22))
            let fillC = [rgb(0.36, 0.20, 0.10), rgb(0.97, 0.95, 0.92), rgb(0.55, 0.66, 0.30)][k]
            round(NSRect(x: jx - 2.1, y: shelfY - 3.9 + CGFloat(k) * 0.4, width: 4.2, height: 3.5 - CGFloat(k) * 0.4), 0.9, fillC)
            if k == 0 { for d in 0..<4 { oval(NSRect(x: jx - 1.6 + CGFloat(d), y: shelfY - 3.0 + CGFloat(d % 2), width: 0.9, height: 0.6), rgb(0.55, 0.32, 0.16)) } }
            stroke(jar, rgb(1, 1, 1, 0.55), 0.4)
            round(NSRect(x: jx - 2.2, y: shelfY - 6.4, width: 4.4, height: 1.1), 0.4, rgb(0.72, 0.50, 0.28))
        }
        // the radio
        let rr = NSRect(x: 127, y: shelfY - 5.2, width: 11, height: 5.2)
        solid(NSBezierPath(roundedRect: rr, xRadius: 1.2, yRadius: 1.2), rgb(0.80, 0.30, 0.26), rgb(0.62, 0.20, 0.18), line: 0.5)
        round(NSRect(x: rr.minX + 1.0, y: rr.minY + 1.0, width: 5.0, height: 3.2), 0.6, rgb(0.95, 0.88, 0.72))
        for k in 0..<4 { rect(NSRect(x: rr.minX + 1.4, y: rr.minY + 1.5 + CGFloat(k) * 0.7, width: 4.2, height: 0.25), rgb(0.55, 0.38, 0.28, 0.7)) }
        oval(NSRect(x: rr.maxX - 3.8, y: rr.minY + 1.4, width: 2.6, height: 2.6), rgb(0.95, 0.88, 0.72))
        line(CGPoint(x: rr.minX + 2.0, y: rr.minY), CGPoint(x: rr.minX - 1.0, y: rr.minY - 3.5), rgb(0.75, 0.75, 0.78), 0.4)
        // a stack of finjans and a sugar bowl
        for k in 0..<3 {
            let y = shelfY - 1.3 - CGFloat(k) * 1.5
            let cup = NSBezierPath(); cup.move(to: CGPoint(x: 141.8, y: y + 1.2)); cup.line(to: CGPoint(x: 141.2, y: y)); cup.line(to: CGPoint(x: 145.8, y: y)); cup.line(to: CGPoint(x: 145.2, y: y + 1.2)); cup.close()
            solid(cup, .white, rgb(0.86, 0.87, 0.94), line: 0.35)
            rect(NSRect(x: 141.4, y: y + 0.25, width: 4.2, height: 0.3), rgb(0.16, 0.36, 0.72))
        }
        let bowl = NSBezierPath(ovalIn: NSRect(x: 149, y: shelfY - 3.4, width: 6.4, height: 3.6))
        solid(bowl, rgb(0.96, 0.92, 0.80), rgb(0.80, 0.72, 0.56), line: 0.45)
        round(NSRect(x: 151.2, y: shelfY - 4.4, width: 2.0, height: 1.2), 0.5, rgb(0.86, 0.70, 0.40))
        // a rakweh hanging on a hook, and a sprig of mint in a glass
        let hook = CGPoint(x: 162, y: 2.6)
        line(CGPoint(x: hook.x, y: 0.5), hook, rgb(0.7, 0.6, 0.5), 0.4)
        drawRakweh(at: CGPoint(x: hook.x + 2.4, y: 9.0), scale: 0.62, angle: -0.2)
        let glass = NSBezierPath(roundedRect: NSRect(x: 172, y: shelfY - 4.6, width: 3.8, height: 4.6), xRadius: 0.6, yRadius: 0.6)
        fill(glass, rgb(0.8, 0.9, 1, 0.2)); stroke(glass, rgb(1, 1, 1, 0.5), 0.35)
        for (dx, dy) in [(-1.0, -6.6), (0.4, -7.4), (1.4, -6.2)] as [(CGFloat, CGFloat)] {
            oval(NSRect(x: 173.9 + dx - 1.0, y: shelfY + dy - 0.6, width: 2.0, height: 1.3), rgb(0.36, 0.70, 0.34))
        }
    }

    /// The radio plays (Fairuz, of course): a note drifts up every couple of seconds while she plays.
    static func drawRadio(_ t: Double, playing: Bool) {
        guard playing else { return }
        for k in 0..<2 {
            let a = (t + Double(k) * 1.1).truncatingRemainder(dividingBy: 2.2) / 2.2
            let x = 134 + CGFloat(a) * 6 + CGFloat(sin((t + Double(k)) * 4)) * 0.8
            let y = 4.0 - CGFloat(a) * 3.4
            let alpha = CGFloat(sin(.pi * a))
            text(k == 0 ? "♪" : "♫", font: smallFont, color: rgb(1, 0.86, 0.55, 0.85 * alpha), x: x, midY: y, align: 0.5)
        }
    }

    static func paintStringLights(_ W: CGFloat) {
        let span: CGFloat = 46
        let colors = [rgb(1.0, 0.82, 0.45), rgb(1.0, 0.55, 0.62), rgb(1.0, 0.92, 0.60), rgb(0.62, 0.90, 0.80)]
        var x0: CGFloat = 28, n = 0
        while x0 < W {
            let x1 = min(W, x0 + span)
            let wire = NSBezierPath(); wire.move(to: CGPoint(x: x0, y: 0.4))
            wire.curve(to: CGPoint(x: x1, y: 0.4), controlPoint1: CGPoint(x: x0 + span * 0.3, y: 3.6), controlPoint2: CGPoint(x: x0 + span * 0.7, y: 3.6))
            stroke(wire, rgb(0.10, 0.05, 0.06, 0.9), 0.4)
            for k in 1..<6 {
                let u = CGFloat(k) / 6
                let x = x0 + (x1 - x0) * u
                let y = 0.4 + 3.2 * 4 * u * (1 - u) * 0.75 + 0.6
                let c = colors[(n + k) % colors.count]
                glow(CGPoint(x: x, y: y + 0.8), 3.2, c.withAlphaComponent(0.35))
                oval(NSRect(x: x - 0.75, y: y, width: 1.5, height: 1.9), c)
                oval(NSRect(x: x - 0.35, y: y + 0.3, width: 0.5, height: 0.6), rgb(1, 1, 1, 0.7))
            }
            x0 = x1; n += 1
        }
    }

    // MARK: The decor

    static func paintDecor(_ i: Int, at x: CGFloat, room: CGFloat) {
        let kinds = [0, 1, 2, 3, 4, 5, 1, 6, 7, 8, 9]
        let kind = kinds[i % kinds.count]
        // little framed pictures either side of the narrower pieces, where there is room
        let half: [CGFloat] = [15, 15, 14, 8, 4, 10, 12, 8, 9, 9]
        if room / 2 - half[kind] >= 9 {
            smallFrame(CGPoint(x: x - room / 2 + 4.6, y: 9.4), kind: i * 2)
            smallFrame(CGPoint(x: x + room / 2 - 4.6, y: 8.6), kind: i * 2 + 1)
        }
        switch kind {
        case 0: neonSign(x)
        case 1: archWindow(x, room: room)
        case 2: brassShelf(x)
        case 3: fairuzPoster(x)
        case 4: hangingPlant(x)
        case 5: tawleh(x)
        case 6: catShelf(x)
        case 7: cedarFlag(x)
        case 8: chalkMenu(x)
        default: clockAndEye(x)
        }
    }

    /// A tiny framed picture: Sannine in snow, Raouché at sunset, an old family photo, a cedar on its hill.
    static func smallFrame(_ c: CGPoint, kind: Int) {
        let r = NSRect(x: c.x - 2.9, y: c.y - 3.5, width: 5.8, height: 7.0)
        line(CGPoint(x: c.x, y: r.minY - 2.2), CGPoint(x: c.x - 2.2, y: r.minY), rgb(0.7, 0.6, 0.45, 0.6), 0.25)
        line(CGPoint(x: c.x, y: r.minY - 2.2), CGPoint(x: c.x + 2.2, y: r.minY), rgb(0.7, 0.6, 0.45, 0.6), 0.25)
        round(r.insetBy(dx: -0.7, dy: -0.7), 0.4, [rgb(0.82, 0.62, 0.30), rgb(0.40, 0.24, 0.14), rgb(0.90, 0.88, 0.84), rgb(0.62, 0.40, 0.22)][kind % 4])
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: r).addClip()
        switch kind % 4 {
        case 0:                                                            // Sannine, snow on its shoulders
            vgrad(NSBezierPath(rect: r), rgb(0.45, 0.66, 0.95), rgb(0.85, 0.92, 1.0))
            let m = NSBezierPath(); m.move(to: CGPoint(x: r.minX - 1, y: r.maxY)); m.line(to: CGPoint(x: r.minX + 1.8, y: r.minY + 2.6))
            m.line(to: CGPoint(x: r.midX + 0.4, y: r.minY + 3.6)); m.line(to: CGPoint(x: r.maxX - 1.2, y: r.minY + 2.0)); m.line(to: CGPoint(x: r.maxX + 1, y: r.maxY)); m.close()
            fill(m, rgb(0.50, 0.46, 0.56))
            let snow = NSBezierPath(); snow.move(to: CGPoint(x: r.minX + 0.6, y: r.minY + 3.6)); snow.line(to: CGPoint(x: r.minX + 1.8, y: r.minY + 2.6))
            snow.line(to: CGPoint(x: r.midX - 0.6, y: r.minY + 3.4)); snow.line(to: CGPoint(x: r.maxX - 1.2, y: r.minY + 2.0)); snow.line(to: CGPoint(x: r.maxX, y: r.minY + 3.0)); snow.close()
            fill(snow, .white)
            rect(NSRect(x: r.minX, y: r.maxY - 1.4, width: r.width, height: 1.4), rgb(0.30, 0.55, 0.30))
        case 1:                                                            // the Pigeon Rocks at sunset
            vgrad(NSBezierPath(rect: r), rgb(1.0, 0.55, 0.35), rgb(1.0, 0.82, 0.50))
            oval(NSRect(x: r.midX - 0.2, y: r.minY + 2.2, width: 2.0, height: 2.0), rgb(1, 0.95, 0.7))
            rect(NSRect(x: r.minX, y: r.maxY - 2.4, width: r.width, height: 2.4), rgb(0.20, 0.36, 0.62))
            let rock = NSBezierPath(); rock.move(to: CGPoint(x: r.minX + 0.6, y: r.maxY - 1.6)); rock.line(to: CGPoint(x: r.minX + 1.2, y: r.minY + 2.8))
            rock.line(to: CGPoint(x: r.minX + 3.4, y: r.minY + 3.2)); rock.line(to: CGPoint(x: r.minX + 3.8, y: r.maxY - 1.6)); rock.line(to: CGPoint(x: r.minX + 2.8, y: r.maxY - 1.6))
            rock.line(to: CGPoint(x: r.minX + 2.6, y: r.maxY - 3.0)); rock.line(to: CGPoint(x: r.minX + 1.7, y: r.maxY - 3.0)); rock.line(to: CGPoint(x: r.minX + 1.5, y: r.maxY - 1.6)); rock.close()
            fill(rock, rgb(0.42, 0.24, 0.20))
        case 2:                                                            // an old photo: three of them, side by side
            rect(r, rgb(0.84, 0.80, 0.70))
            for k in 0..<3 {
                let hx = r.minX + 1.2 + CGFloat(k) * 1.7, top = r.minY + 2.0 + (k == 1 ? -0.6 : 0)
                oval(NSRect(x: hx - 0.65, y: top, width: 1.3, height: 1.3), rgb(0.36, 0.32, 0.28))
                round(NSRect(x: hx - 0.8, y: top + 1.4, width: 1.6, height: 4), 0.6, rgb(0.36, 0.32, 0.28))
            }
        default:                                                           // a cedar on a green hill
            vgrad(NSBezierPath(rect: r), rgb(0.70, 0.86, 1.0), rgb(0.95, 0.97, 1.0))
            oval(NSRect(x: r.minX - 2, y: r.maxY - 1.8, width: r.width + 4, height: 3.6), rgb(0.36, 0.66, 0.34))
            let t = NSBezierPath(); t.move(to: CGPoint(x: r.midX, y: r.minY + 1.2))
            for (dx, dy) in [(1.2, 2.2), (0.5, 2.2), (2.2, 3.6), (0.5, 3.6), (2.6, 5.0), (-2.6, 5.0), (-0.5, 3.6), (-2.2, 3.6), (-0.5, 2.2), (-1.2, 2.2)] as [(CGFloat, CGFloat)] {
                t.line(to: CGPoint(x: r.midX + dx, y: r.minY + dy))
            }
            t.close(); fill(t, rgb(0.08, 0.50, 0.26))
            rect(NSRect(x: r.midX - 0.3, y: r.minY + 5.0, width: 0.6, height: 0.9), rgb(0.40, 0.26, 0.14))
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    /// A lamp hanging over a decor spot: a cord, a brass dome.
    static func lamp(_ x: CGFloat, drop: CGFloat = 2.8) {
        line(CGPoint(x: x, y: 0), CGPoint(x: x, y: drop), rgb(0.10, 0.05, 0.05), 0.4)
        let shade = NSBezierPath()
        shade.move(to: CGPoint(x: x - 3.0, y: drop + 2.2)); shade.curve(to: CGPoint(x: x + 3.0, y: drop + 2.2), controlPoint1: CGPoint(x: x - 2.6, y: drop - 0.6), controlPoint2: CGPoint(x: x + 2.6, y: drop - 0.6))
        shade.close()
        solid(shade, rgb(0.95, 0.74, 0.36), rgb(0.70, 0.46, 0.18), line: 0.4)
        oval(NSRect(x: x - 1.1, y: drop + 1.7, width: 2.2, height: 1.4), rgb(1, 0.95, 0.75))
        glow(CGPoint(x: x, y: drop + 3), 7, rgb(1, 0.85, 0.5, 0.35))
    }

    static func neonSign(_ x: CGFloat) {
        let pink = rgb(1.0, 0.42, 0.72)
        let board = NSRect(x: x - 15, y: 3.6, width: 30, height: 9.6)
        round(board, 2, rgb(0.10, 0.04, 0.10, 0.85))
        glow(CGPoint(x: x, y: 8.2), 18, pink.withAlphaComponent(0.30))
        let f = NSFont.systemFont(ofSize: 6.6, weight: .bold)
        let s = "قهوة لولو"
        let attrs: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: rgb(1.0, 0.86, 0.95)]
        let sz = (s as NSString).size(withAttributes: attrs)
        let o = NSPoint(x: x - sz.width / 2 + 2.6, y: 8.2 - sz.height / 2)
        (s as NSString).draw(at: o, withAttributes: [.font: f, .foregroundColor: NSColor.clear, .strokeColor: pink.withAlphaComponent(0.8), .strokeWidth: 30])
        (s as NSString).draw(at: o, withAttributes: attrs)
        // a little neon cup with a heart of steam, on the left of the words
        let cx = o.x - 3.6
        let cup = NSBezierPath(); cup.move(to: CGPoint(x: cx - 2, y: 7.6)); cup.line(to: CGPoint(x: cx - 1.6, y: 10.4)); cup.line(to: CGPoint(x: cx + 1.6, y: 10.4)); cup.line(to: CGPoint(x: cx + 2, y: 7.6))
        stroke(cup, rgb(0.55, 0.95, 0.95), 0.6)
        stroke(NSBezierPath(ovalIn: NSRect(x: cx + 1.6, y: 8.0, width: 1.6, height: 1.6)), rgb(0.55, 0.95, 0.95), 0.5)
        fill(MascotArt.heartPath(center: CGPoint(x: cx, y: 5.6), size: 2.4), pink)
        line(CGPoint(x: x - 10, y: 0), CGPoint(x: x - 10, y: 3.6), rgb(0.6, 0.55, 0.5, 0.7), 0.3)
        line(CGPoint(x: x + 10, y: 0), CGPoint(x: x + 10, y: 3.6), rgb(0.6, 0.55, 0.5, 0.7), 0.3)
    }

    /// A Lebanese triple arch: three tall arched panes onto Beirut at night (the sea, lit windows, a moon).
    static func archWindow(_ x: CGFloat, room: CGFloat) {
        let w: CGFloat = min(30, room - 4), top: CGFloat = 3.2, bottom: CGFloat = 14.3
        let x0 = x - w / 2
        let pane = (w - 2.4) / 3
        rect(NSRect(x: x0 - 1.2, y: bottom - 0.2, width: w + 2.4, height: 1.0), rgb(0.82, 0.72, 0.58))   // the sill
        for k in 0..<3 {
            let px = x0 + CGFloat(k) * (pane + 1.2)
            let arch = NSBezierPath()
            arch.move(to: CGPoint(x: px, y: bottom)); arch.line(to: CGPoint(x: px, y: top + pane / 2))
            arch.appendArc(withCenter: CGPoint(x: px + pane / 2, y: top + pane / 2), radius: pane / 2, startAngle: 180, endAngle: 0, clockwise: false)
            arch.line(to: CGPoint(x: px + pane, y: bottom)); arch.close()
            NSGraphicsContext.saveGraphicsState()
            arch.addClip()
            vgrad(NSBezierPath(rect: NSRect(x: px, y: top, width: pane, height: bottom - top)), rgb(0.10, 0.12, 0.32), rgb(0.30, 0.22, 0.42))
            for s in 0..<3 {
                let sx = px + unit(k, s) * pane, sy = top + 1 + unit(s, k + 7) * 4
                oval(NSRect(x: sx - 0.3, y: sy - 0.3, width: 0.6, height: 0.6), rgb(1, 1, 0.9, 0.8))
            }
            if k == 2 { oval(NSRect(x: px + pane - 3.6, y: top + 1.6, width: 2.4, height: 2.4), rgb(1, 0.96, 0.82)) }
            // the sea and the city along it
            rect(NSRect(x: px, y: bottom - 2.4, width: pane, height: 2.4), rgb(0.12, 0.20, 0.40))
            for b in 0..<3 {
                let bh = 2.4 + unit(k * 3 + b, 3) * 3.6, bw = pane / 3
                let bx = px + CGFloat(b) * bw
                rect(NSRect(x: bx, y: bottom - 2.4 - bh, width: bw - 0.3, height: bh), rgb(0.18, 0.14, 0.26))
                for r in 0..<Int(bh / 1.2) {
                    if unit(b + k * 5, r) > 0.45 { rect(NSRect(x: bx + 0.5, y: bottom - 2.4 - bh + 0.6 + CGFloat(r) * 1.2, width: 0.6, height: 0.5), rgb(1, 0.84, 0.45)) }
                    if unit(b + k * 5, r + 9) > 0.55 { rect(NSRect(x: bx + 1.4, y: bottom - 2.4 - bh + 0.6 + CGFloat(r) * 1.2, width: 0.6, height: 0.5), rgb(1, 0.84, 0.45)) }
                }
            }
            for r in 0..<3 { rect(NSRect(x: px + unit(r, k) * pane, y: bottom - 1.8 + CGFloat(r) * 0.6, width: 1.6, height: 0.25), rgb(1, 0.85, 0.5, 0.5)) }
            NSGraphicsContext.restoreGraphicsState()
            stroke(arch, rgb(0.88, 0.80, 0.66), 0.8)
        }
    }

    static func brassShelf(_ x: CGFloat) {
        lamp(x - 9)
        let y: CGFloat = 12.0
        rect(NSRect(x: x - 14, y: y, width: 28, height: 1.1), rgb(0.55, 0.34, 0.20))
        rect(NSRect(x: x - 14, y: y + 1.1, width: 28, height: 0.4), rgb(0, 0, 0, 0.3))
        drawRakweh(at: CGPoint(x: x - 8, y: y), scale: 0.78, angle: 0)
        drawRakweh(at: CGPoint(x: x + 1, y: y), scale: 0.62, angle: 0)
        for k in 0..<2 {
            let cx = x + 8 + CGFloat(k) * 4
            let cup = NSBezierPath(); cup.move(to: CGPoint(x: cx - 1.3, y: y)); cup.line(to: CGPoint(x: cx - 1.8, y: y - 2.6)); cup.line(to: CGPoint(x: cx + 1.8, y: y - 2.6)); cup.line(to: CGPoint(x: cx + 1.3, y: y)); cup.close()
            solid(cup, .white, rgb(0.86, 0.87, 0.94), line: 0.4)
            rect(NSRect(x: cx - 1.6, y: y - 2.0, width: 3.2, height: 0.4), rgb(0.16, 0.36, 0.72))
        }
        // and a string of blue eyes under it
        for k in 0..<3 {
            let ex = x - 6 + CGFloat(k) * 6, ey = y + 3.4 + CGFloat(k % 2) * 0.4
            line(CGPoint(x: ex, y: y + 1.4), CGPoint(x: ex, y: ey - 1.0), rgb(0.85, 0.75, 0.5, 0.7), 0.3)
            evilEye(CGPoint(x: ex, y: ey), r: 1.1)
        }
    }

    static func evilEye(_ c: CGPoint, r: CGFloat) {
        oval(NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), rgb(0.10, 0.30, 0.85))
        oval(NSRect(x: c.x - r * 0.68, y: c.y - r * 0.68, width: r * 1.36, height: r * 1.36), .white)
        oval(NSRect(x: c.x - r * 0.45, y: c.y - r * 0.45, width: r * 0.9, height: r * 0.9), rgb(0.40, 0.75, 1.0))
        oval(NSRect(x: c.x - r * 0.22, y: c.y - r * 0.22, width: r * 0.44, height: r * 0.44), rgb(0.05, 0.08, 0.20))
    }

    /// Fairuz on the wall, as in half the cafés of Beirut: a gold frame, her profile against a deep blue night, the hair
    /// swept up, her name in gold.
    static func fairuzPoster(_ x: CGFloat) {
        lamp(x + 10, drop: 1.8)
        let r = NSRect(x: x - 7.5, y: 2.6, width: 15, height: 11.6)
        round(r.insetBy(dx: -0.8, dy: -0.8), 0.8, rgb(0.86, 0.66, 0.30))
        vgrad(NSBezierPath(rect: r), rgb(0.12, 0.18, 0.42), rgb(0.30, 0.20, 0.40))
        glow(CGPoint(x: r.midX + 1, y: r.minY + 4.5), 6, rgb(1, 0.85, 0.6, 0.35))
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: r).addClip()
        // her silhouette: hair up, a long neck, shoulders
        let s = NSBezierPath()
        let o = CGPoint(x: r.midX - 0.6, y: r.minY)
        s.move(to: CGPoint(x: o.x - 6.0, y: o.y + 11.6))
        s.curve(to: CGPoint(x: o.x - 1.6, y: o.y + 8.6), controlPoint1: CGPoint(x: o.x - 5.4, y: o.y + 9.6), controlPoint2: CGPoint(x: o.x - 3.0, y: o.y + 9.2))
        s.line(to: CGPoint(x: o.x - 1.2, y: o.y + 6.8))
        s.curve(to: CGPoint(x: o.x - 3.2, y: o.y + 4.0), controlPoint1: CGPoint(x: o.x - 2.6, y: o.y + 6.4), controlPoint2: CGPoint(x: o.x - 3.6, y: o.y + 5.2))
        s.curve(to: CGPoint(x: o.x - 0.6, y: o.y + 0.6), controlPoint1: CGPoint(x: o.x - 3.4, y: o.y + 1.8), controlPoint2: CGPoint(x: o.x - 2.0, y: o.y + 0.4))
        s.curve(to: CGPoint(x: o.x + 2.4, y: o.y + 2.2), controlPoint1: CGPoint(x: o.x + 1.0, y: o.y + 0.8), controlPoint2: CGPoint(x: o.x + 2.2, y: o.y + 1.2))
        s.line(to: CGPoint(x: o.x + 2.3, y: o.y + 3.6))
        s.line(to: CGPoint(x: o.x + 3.1, y: o.y + 4.4))
        s.line(to: CGPoint(x: o.x + 2.4, y: o.y + 4.8))
        s.curve(to: CGPoint(x: o.x + 2.0, y: o.y + 6.4), controlPoint1: CGPoint(x: o.x + 2.6, y: o.y + 5.6), controlPoint2: CGPoint(x: o.x + 2.4, y: o.y + 6.2))
        s.curve(to: CGPoint(x: o.x + 0.8, y: o.y + 6.9), controlPoint1: CGPoint(x: o.x + 1.6, y: o.y + 6.7), controlPoint2: CGPoint(x: o.x + 1.2, y: o.y + 6.8))
        s.line(to: CGPoint(x: o.x + 1.0, y: o.y + 8.4))
        s.curve(to: CGPoint(x: o.x + 6.6, y: o.y + 11.6), controlPoint1: CGPoint(x: o.x + 3.4, y: o.y + 9.0), controlPoint2: CGPoint(x: o.x + 5.8, y: o.y + 9.8))
        s.close()
        fill(s, rgb(0.05, 0.04, 0.10))
        fill(NSBezierPath(ovalIn: NSRect(x: o.x - 3.6, y: o.y - 0.6, width: 5.6, height: 3.6)), rgb(0.05, 0.04, 0.10))   // the hair, up
        NSGraphicsContext.restoreGraphicsState()
        let f = NSFont.systemFont(ofSize: 3.6, weight: .bold)
        let name = "فيروز"
        let sz = (name as NSString).size(withAttributes: [.font: f])
        (name as NSString).draw(at: NSPoint(x: r.maxX - sz.width - 0.6, y: r.maxY - sz.height - 0.1), withAttributes: [.font: f, .foregroundColor: gold])
    }

    static func hangingPlant(_ x: CGFloat) {
        for s in [CGFloat(-1), 1] { line(CGPoint(x: x, y: 0), CGPoint(x: x + s * 2.6, y: 6.2), rgb(0.85, 0.78, 0.62, 0.8), 0.3) }
        let pot = NSBezierPath(); pot.move(to: CGPoint(x: x - 3, y: 6.0)); pot.line(to: CGPoint(x: x + 3, y: 6.0)); pot.line(to: CGPoint(x: x + 2.2, y: 9.4)); pot.line(to: CGPoint(x: x - 2.2, y: 9.4)); pot.close()
        solid(pot, rgb(0.86, 0.46, 0.28), rgb(0.66, 0.32, 0.18), line: 0.4)
        let greens = [rgb(0.30, 0.66, 0.32), rgb(0.42, 0.78, 0.40), rgb(0.24, 0.54, 0.28)]
        for (side, len) in [(-1.0, 7.0), (1.0, 9.0), (-0.3, 5.0)] as [(CGFloat, CGFloat)] {
            var p = CGPoint(x: x + side * 2.2, y: 7.0)
            let vine = NSBezierPath(); vine.move(to: p)
            for k in 0..<Int(len) {
                let np = CGPoint(x: p.x + side * 0.4 + CGFloat(sin(Double(k))) * 0.5, y: p.y + 1.0)
                vine.line(to: np)
                if k % 2 == 0 { oval(NSRect(x: np.x - 1.0 + side * 0.4, y: np.y - 0.6, width: 2.0, height: 1.3), greens[k % 3]) }
                p = np
            }
            stroke(vine, rgb(0.22, 0.45, 0.22, 0.8), 0.3)
        }
        for k in 0..<4 { oval(NSRect(x: x - 3.0 + CGFloat(k) * 1.6, y: 4.4 + CGFloat(k % 2) * 0.6, width: 2.2, height: 1.6), greens[k % 3]) }
    }

    /// A tawleh (backgammon) board hanging open.
    static func tawleh(_ x: CGFloat) {
        lamp(x - 12, drop: 2.2)
        let r = NSRect(x: x - 9.5, y: 4.4, width: 19, height: 9.4)
        solid(NSBezierPath(roundedRect: r, xRadius: 0.8, yRadius: 0.8), rgb(0.62, 0.38, 0.20), rgb(0.46, 0.26, 0.14), line: 0.5)
        let inner = r.insetBy(dx: 1.0, dy: 1.0)
        rect(inner, rgb(0.92, 0.84, 0.66))
        rect(NSRect(x: inner.midX - 0.5, y: inner.minY, width: 1.0, height: inner.height), rgb(0.50, 0.30, 0.16))
        let tw = (inner.width - 1.0) / 12
        for k in 0..<12 {
            let tx = inner.minX + CGFloat(k) * tw + (k >= 6 ? 1.0 : 0)
            for top in [true, false] {
                let p = NSBezierPath()
                if top { p.move(to: CGPoint(x: tx, y: inner.minY)); p.line(to: CGPoint(x: tx + tw / 2, y: inner.minY + 3.2)); p.line(to: CGPoint(x: tx + tw, y: inner.minY)) }
                else { p.move(to: CGPoint(x: tx, y: inner.maxY)); p.line(to: CGPoint(x: tx + tw / 2, y: inner.maxY - 3.2)); p.line(to: CGPoint(x: tx + tw, y: inner.maxY)) }
                p.close()
                fill(p, (k + (top ? 0 : 1)) % 2 == 0 ? rgb(0.70, 0.16, 0.18) : rgb(0.20, 0.30, 0.28))
            }
        }
        for (cx, cy, white) in [(0.0, 0.0, true), (0.0, 1.0, true), (5.0, 7.0, false), (9.0, 7.0, false), (11.0, 0.0, true)] as [(CGFloat, CGFloat, Bool)] {
            let c = CGPoint(x: inner.minX + cx * tw + tw / 2 + (cx >= 6 ? 1.0 : 0), y: inner.minY + 0.8 + cy * 0.9)
            solid(NSBezierPath(ovalIn: NSRect(x: c.x - 0.7, y: c.y - 0.7, width: 1.4, height: 1.4)), white ? rgb(0.98, 0.96, 0.90) : rgb(0.18, 0.12, 0.10), line: 0.25)
        }
    }

    /// A shelf with a sleeping ginger cat, its tail hanging down (Beirut's cafés all have one).
    static func catShelf(_ x: CGFloat) {
        lamp(x + 11)
        let y: CGFloat = 11.6
        rect(NSRect(x: x - 12, y: y, width: 24, height: 1.1), rgb(0.55, 0.34, 0.20))
        rect(NSRect(x: x - 12, y: y + 1.1, width: 24, height: 0.4), rgb(0, 0, 0, 0.3))
        let ginger = rgb(0.98, 0.62, 0.28), gingerDark = rgb(0.84, 0.44, 0.16)
        // the tail over the edge
        let tail = NSBezierPath(); tail.move(to: CGPoint(x: x + 5.2, y: y - 0.6))
        tail.curve(to: CGPoint(x: x + 6.4, y: y + 5.4), controlPoint1: CGPoint(x: x + 7.2, y: y + 1.0), controlPoint2: CGPoint(x: x + 5.4, y: y + 3.6))
        stroke(tail, ink, 2.0); stroke(tail, ginger, 1.3)
        let body = NSBezierPath(ovalIn: NSRect(x: x - 6.2, y: y - 4.6, width: 11.8, height: 4.8))
        solid(body, ginger, gingerDark, line: 0.55)
        for k in 0..<3 { line(CGPoint(x: x - 2 + CGFloat(k) * 2.4, y: y - 4.4), CGPoint(x: x - 2.6 + CGFloat(k) * 2.4, y: y - 2.6), gingerDark, 0.6) }
        let head = NSBezierPath(ovalIn: NSRect(x: x - 8.6, y: y - 4.4, width: 5.0, height: 4.4))
        for s in [CGFloat(0), 1] {
            let ear = NSBezierPath(); ear.move(to: CGPoint(x: x - 8.2 + s * 2.6, y: y - 3.2)); ear.line(to: CGPoint(x: x - 7.6 + s * 2.6, y: y - 5.4)); ear.line(to: CGPoint(x: x - 6.4 + s * 2.6, y: y - 3.8)); ear.close()
            solid(ear, ginger, line: 0.45)
        }
        solid(head, ginger, gingerDark, line: 0.55)
        for s in [CGFloat(0), 1] {
            let eye = NSBezierPath(); eye.move(to: CGPoint(x: x - 7.6 + s * 2.0, y: y - 2.2)); eye.curve(to: CGPoint(x: x - 6.6 + s * 2.0, y: y - 2.2), controlPoint1: CGPoint(x: x - 7.3 + s * 2.0, y: y - 1.6), controlPoint2: CGPoint(x: x - 6.9 + s * 2.0, y: y - 1.6))
            stroke(eye, DoctorArt.faceInk, 0.45)
        }
        oval(NSRect(x: x - 6.5, y: y - 1.4, width: 0.6, height: 0.45), rgb(1, 0.5, 0.6))
        text("z", font: NSFont.systemFont(ofSize: 3.2, weight: .bold), color: rgb(1, 1, 1, 0.6), x: x - 9.4, midY: y - 6.4, align: 0.5)
    }

    /// The Lebanese flag, framed: red, white with the green cedar, red.
    static func cedarFlag(_ x: CGFloat) {
        lamp(x - 10, drop: 2.0)
        let r = NSRect(x: x - 7.5, y: 4.4, width: 15, height: 9.6)
        round(r.insetBy(dx: -0.7, dy: -0.7), 0.6, rgb(0.86, 0.66, 0.30))
        rect(r, .white)
        rect(NSRect(x: r.minX, y: r.minY, width: r.width, height: r.height / 4), rgb(0.90, 0.12, 0.16))
        rect(NSRect(x: r.minX, y: r.maxY - r.height / 4, width: r.width, height: r.height / 4), rgb(0.90, 0.12, 0.16))
        let c = CGPoint(x: r.midX, y: r.midY)
        let cedar = NSBezierPath()
        cedar.move(to: CGPoint(x: c.x, y: c.y - 2.4))
        for (dx, dy) in [(1.0, -1.4), (0.5, -1.4), (1.8, -0.4), (0.8, -0.4), (2.6, 0.8), (0.4, 0.8), (0.4, 1.6), (-0.4, 1.6), (-0.4, 0.8), (-2.6, 0.8), (-0.8, -0.4), (-1.8, -0.4), (-0.5, -1.4), (-1.0, -1.4)] as [(CGFloat, CGFloat)] {
            cedar.line(to: CGPoint(x: c.x + dx, y: c.y + dy))
        }
        cedar.close()
        fill(cedar, rgb(0.0, 0.62, 0.30))
    }

    static func chalkMenu(_ x: CGFloat) {
        let r = NSRect(x: x - 9, y: 3.6, width: 18, height: 10.4)
        round(r.insetBy(dx: -0.8, dy: -0.8), 0.8, rgb(0.55, 0.36, 0.20))
        rect(r, rgb(0.12, 0.17, 0.15))
        let chalk = rgb(0.95, 0.95, 0.88, 0.85)
        let f = NSFont.systemFont(ofSize: 2.9, weight: .bold)
        let items = ["قهوة", "نسكافيه", "لاتيه", "ليموناضة"]
        for (k, s) in items.enumerated() {
            let y = r.minY + 1.2 + CGFloat(k) * 2.3
            let sz = (s as NSString).size(withAttributes: [.font: f])
            (s as NSString).draw(at: NSPoint(x: r.maxX - 1.2 - sz.width, y: y), withAttributes: [.font: f, .foregroundColor: chalk])
            for d in 0..<3 { oval(NSRect(x: r.minX + 1.4 + CGFloat(d) * 1.4, y: y + 1.2, width: 0.5, height: 0.5), chalk.withAlphaComponent(0.6)) }
        }
    }

    static func clockAndEye(_ x: CGFloat) {
        let c = CGPoint(x: x - 4, y: 7.4)
        solid(NSBezierPath(ovalIn: NSRect(x: c.x - 4.4, y: c.y - 4.4, width: 8.8, height: 8.8)), rgb(0.75, 0.52, 0.28), line: 0.5)
        oval(NSRect(x: c.x - 3.5, y: c.y - 3.5, width: 7, height: 7), rgb(0.98, 0.95, 0.88))
        for k in 0..<12 {
            let a = CGFloat(k) * .pi / 6
            oval(NSRect(x: c.x + 2.8 * sin(a) - 0.2, y: c.y - 2.8 * cos(a) - 0.2, width: 0.4, height: 0.4), rgb(0.3, 0.2, 0.2))
        }
        line(c, CGPoint(x: c.x + 1.6, y: c.y - 1.0), rgb(0.2, 0.1, 0.1), 0.55)
        line(c, CGPoint(x: c.x - 0.4, y: c.y - 2.8), rgb(0.2, 0.1, 0.1), 0.45)
        line(CGPoint(x: x + 6, y: 0), CGPoint(x: x + 6, y: 6.2), rgb(0.85, 0.75, 0.5, 0.7), 0.3)
        evilEye(CGPoint(x: x + 6, y: 8.6), r: 2.4)
        evilEye(CGPoint(x: x + 6, y: 12.6), r: 1.2)
    }

    // MARK: The counter (drawn once)

    static func paintCounter(_ lay: CoffeeLayout) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let W = lay.width, end = lay.endX
        // the top: walnut, with a soft shadow at its back edge and the grain
        g.drawLinearGradient(gradient([rgb(0, 0, 0, 0), rgb(0, 0, 0, 0.35)], [0, 1]), start: CGPoint(x: 0, y: 20.0), end: CGPoint(x: 0, y: 20.45), options: [])
        let topR = NSRect(x: 0, y: 20.4, width: end, height: 1.9)
        vgrad(NSBezierPath(rect: topR), rgb(0.66, 0.42, 0.25), rgb(0.50, 0.30, 0.17))
        for k in 0..<Int(end / 9) {
            let x = CGFloat(k) * 9 + unit(k, 1) * 6
            line(CGPoint(x: x, y: 20.9 + unit(k, 2) * 1.0), CGPoint(x: x + 4 + unit(k, 3) * 5, y: 21.0 + unit(k, 2) * 1.0), rgb(0.36, 0.20, 0.10, 0.35), 0.3)
        }
        // the front edge and its shine
        rect(NSRect(x: 0, y: 22.3, width: end, height: 0.8), rgb(0.82, 0.58, 0.36))
        rect(NSRect(x: 0, y: 22.3, width: end, height: 0.25), rgb(1, 0.85, 0.62, 0.8))
        // the front panel: blue cement tiles
        let tile: CGFloat = 6.9, y0: CGFloat = 23.1
        rect(NSRect(x: 0, y: y0, width: end, height: 30 - y0), rgb(0.12, 0.20, 0.40))
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: 0, y: y0, width: end, height: 30 - y0)).addClip()
        let cream = rgb(0.90, 0.82, 0.64), terra = rgb(0.80, 0.38, 0.24)
        var tx: CGFloat = 0
        while tx < end {
            let c = CGPoint(x: tx + tile / 2, y: y0 + tile / 2)
            for a in 0..<4 {
                let ang = CGFloat(a) * .pi / 2
                let px = c.x + cos(ang) * 1.5, py = c.y + sin(ang) * 1.5
                let petal = NSBezierPath(ovalIn: NSRect(x: px - 1.1, y: py - 1.1, width: 2.2, height: 2.2))
                stroke(petal, cream.withAlphaComponent(0.75), 0.4)
            }
            oval(NSRect(x: c.x - 0.8, y: c.y - 0.8, width: 1.6, height: 1.6), terra)
            for (dx, dy) in [(0.0, 0.0), (tile, 0.0), (0.0, tile), (tile, tile)] as [(CGFloat, CGFloat)] {
                let q = NSBezierPath(ovalIn: NSRect(x: tx + dx - 1.4, y: y0 + dy - 1.4, width: 2.8, height: 2.8))
                fill(q, cream.withAlphaComponent(0.65))
            }
            rect(NSRect(x: tx, y: y0, width: 0.25, height: tile), rgb(0, 0, 0, 0.35))
            tx += tile
        }
        NSGraphicsContext.restoreGraphicsState()
        // the shadow under the lip
        g.drawLinearGradient(gradient([rgb(0, 0, 0, 0.45), rgb(0, 0, 0, 0)], [0, 1]), start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y0 + 1.6), options: [])
        // the counter's end, and the dark past it
        rect(NSRect(x: end, y: 20.0, width: W - end, height: 10), rgb(0.05, 0.02, 0.04))
        round(NSRect(x: end - 1.2, y: 20.4, width: 1.6, height: 2.7), 0.6, rgb(0.74, 0.50, 0.30))
        // coasters where the customers sit, and her four coasters
        for x in lay.stools {
            oval(NSRect(x: x - 4.6, y: 20.8, width: 9.2, height: 1.4), rgb(0.80, 0.62, 0.36, 0.55))
            stroke(NSBezierPath(ovalIn: NSRect(x: x - 4.6, y: 20.8, width: 9.2, height: 1.4)), rgb(0.98, 0.84, 0.52, 0.45), 0.3)
        }
        for x in L.slotX { oval(NSRect(x: x - 4.8, y: 20.7, width: 9.6, height: 1.5), rgb(0.30, 0.16, 0.08, 0.55)) }
        // the brass line at the end of her reach
        let pass = NSBezierPath(rect: NSRect(x: L.passX - 0.4, y: 20.4, width: 0.8, height: 2.7))
        fill(pass, rgb(0.98, 0.80, 0.40, 0.85))
        // the gas ring under the rakweh
        let rx = L.toolHome[0]
        oval(NSRect(x: rx - 4.4, y: 20.2, width: 8.8, height: 1.8), rgb(0.12, 0.12, 0.14))
        oval(NSRect(x: rx - 3.2, y: 20.5, width: 6.4, height: 1.0), rgb(0.30, 0.30, 0.34))
        for s in [CGFloat(-1), 1] { rect(NSRect(x: rx + s * 4.0 - 0.3, y: 21.5, width: 0.6, height: 1.2), rgb(0.12, 0.12, 0.14)) }
        // a little sign on the tiles: her café
        let f = NSFont.systemFont(ofSize: 4.0, weight: .heavy)
        let s = "☕ AHWET LOULOU"
        let sz = (s as NSString).size(withAttributes: [.font: f])
        let plate = NSRect(x: 52 - sz.width / 2 - 2, y: 24.3, width: sz.width + 4, height: 4.6)
        round(plate, 1.2, rgb(0.08, 0.10, 0.22, 0.85))
        stroke(NSBezierPath(roundedRect: plate, xRadius: 1.2, yRadius: 1.2), gold.withAlphaComponent(0.8), 0.4)
        (s as NSString).draw(at: NSPoint(x: plate.minX + 2, y: plate.midY - sz.height / 2), withAttributes: [.font: f, .foregroundColor: gold])
    }

    /// The gas ring's little blue flame (while the café is open).
    static func drawFlame(_ t: Double, lit: Bool) {
        guard lit else { return }
        let rx = L.toolHome[0]
        for k in 0..<5 {
            let x = rx - 2.4 + CGFloat(k) * 1.2
            let h = 0.9 + 0.35 * CGFloat(sin(t * 13 + Double(k) * 1.7))
            let f = NSBezierPath(); f.move(to: CGPoint(x: x - 0.45, y: 20.7)); f.line(to: CGPoint(x: x, y: 20.7 - h)); f.line(to: CGPoint(x: x + 0.45, y: 20.7)); f.close()
            fill(f, rgb(0.35, 0.62, 1.0, 0.9))
        }
    }

    // MARK: The customers

    struct Folk {
        let variant: Int
        let skin: Int
        let x: CGFloat
        let pose: CoffeeFolk.Pose
        let cup: ((CGPoint, CGFloat) -> Void)?
    }

    /// Who is at the counter now and how they look (on the title screen: a few regulars).
    static func cast(_ e: E, _ lay: CoffeeLayout, at t: Double) -> [Folk] {
        if e.phase == .title {
            let n = lay.stools.count
            let picks: [(Int, Int, CoffeeDrink)] = [(3, 4, .ahweh), (1, 1, .ahweh), (6, 2, .lemonade), (7, 3, .latte)]
            var out: [Folk] = []
            for (k, (v, skin, d)) in picks.enumerated() {
                let stool = n - 1 - k * 2
                guard stool >= 0, lay.stools[stool] > titleCardRect(lay, best: e.best).maxX + 26 else { continue }
                let x = lay.stools[stool]
                let sip = k == 0 ? CGFloat(1) : 0
                var p = CoffeeFolk.Pose(mood: k == 0 ? .sip : .happy, look: -0.4)
                p.sip = sip
                p.sipTo = sipPoint(d)
                out.append(Folk(variant: v, skin: skin, x: x, pose: p, cup: sip > 0 ? { pt, s in drawSipCup(d, amounts: [0.5, 0.4], hand: pt, sip: s) } :
                                    { _, _ in drawCup(d, amounts: d.marks.indices.map { d.share($0) }, at: CGPoint(x: x + 5, y: L.counterTop), steam: 0) }))
            }
            return out
        }
        var out: [Folk] = []
        for c in e.customers {
            var p = CoffeeFolk.Pose()
            let seed = c.id
            let age = t - c.stateAt
            let blinkT = (t + Double(seed) * 0.77).truncatingRemainder(dividingBy: 3.6)
            p.blink = blinkT < 0.12 ? 1 : 0
            p.look = (t + Double(seed) * 1.9).truncatingRemainder(dividingBy: 7.0) < 1.2 ? 0.5 : -0.5      // now and then a glance away
            var cupDraw: ((CGPoint, CGFloat) -> Void)? = nil
            let cupObj = c.cup.flatMap { e.cup($0) }
            switch c.state {
            case .arriving:
                let u = CGFloat((t - c.arrivedAt) / CoffeeEngine.sitTime)
                p.sink = 11 * (1 - backOut(u))
                p.alpha = min(1, u * 3)
            case .waiting:
                let left = e.patienceLeft(c, at: t)
                p.bob = 0.25 * CGFloat(sin(t * 2.2 + Double(seed)))
                if left < 0.12 { p.mood = .cross; p.shake = 0.35 * CGFloat(sin(t * 40)) }
                else if left < 0.3 { p.mood = .worried; p.bob += 0.4 * CGFloat(abs(sin(t * 6))) }
                else if t - c.orderAt < 0.6 { p.mood = .happy }
            case .catching:
                p.mood = .surprised
                if let cup = cupObj {
                    let u = smooth(age / CoffeeEngine.catchTime)
                    let from = cup.x0, to = c.x + 5
                    let cx = from + (to - from) * u
                    cupDraw = { _, _ in drawCup(cup.drink, amounts: cup.amounts, at: CGPoint(x: cx, y: L.counterTop), steam: t) }
                }
            case .drinking:
                p.mood = .sip
                let u = CGFloat(age / CoffeeEngine.drinkTime)
                p.sip = min(1, u * 5) * (1 - max(0, (u - 0.85) / 0.15))
                p.bob = 0.3 * CGFloat(sin(t * 5))
                if let cup = cupObj {
                    let left = 1 - Double(u) * 0.8
                    p.sipTo = sipPoint(cup.drink)
                    cupDraw = { pt, s in drawSipCup(cup.drink, amounts: cup.amounts.map { $0 * left }, hand: pt, sip: s) }
                }
            case .leaving:
                p.mood = .happy
                let u = CGFloat(age / CoffeeEngine.leaveTime)
                p.sink = 12 * u * u
                p.alpha = 1 - u
                cupDraw = { _, _ in
                    if let cup = cupObj { drawCup(cup.drink, amounts: cup.amounts.map { $0 * 0.15 }, at: CGPoint(x: c.x + 5, y: L.counterTop), alpha: 1 - u) }
                }
            case .storming:
                p.mood = .cross
                let u = CGFloat(age / CoffeeEngine.stormTime)
                p.shake = 0.6 * CGFloat(sin(t * 45)) * (1 - u)
                p.sink = u < 0.3 ? 0 : 12 * ((u - 0.3) / 0.7) * ((u - 0.3) / 0.7)
                p.alpha = u < 0.5 ? 1 : 1 - (u - 0.5) / 0.5
            case .gone:
                continue
            }
            out.append(Folk(variant: c.variant, skin: c.skin, x: c.x, pose: p, cup: cupDraw))
        }
        return out
    }

    /// Where the hand goes to sip: under the chin for a finjan, lower for a tall glass.
    static func sipPoint(_ d: CoffeeDrink) -> CGPoint { d == .ahweh ? CGPoint(x: 1.2, y: -12.4) : CGPoint(x: 1.0, y: -10.0) }

    /// A cup in a hand at the mouth (pt: where the hand holds it, sip 0 ... 1 how far it has come up).
    static func drawSipCup(_ d: CoffeeDrink, amounts: [Double], hand pt: CGPoint, sip: CGFloat) {
        let k: CGFloat = d == .ahweh ? 0.8 : 0.62
        let tilt: CGFloat = (d == .lemonade ? 0 : d == .ahweh ? -0.5 : -0.35) * sip
        drawCup(d, amounts: amounts, at: pt, scale: k, tilt: tilt)
    }

    /// The order: a white bubble beside the head with the drink in it, and the patience bar under it.
    static func drawOrder(_ e: E, _ c: CoffeeCustomer, at t: Double, scale s: CGFloat = 2) {
        guard c.state == .waiting, let g = NSGraphicsContext.current?.cgContext else {
            if c.state == .storming { drawStorm(c, at: t) }
            return
        }
        let age = t - c.orderAt
        let pop = backOut(CGFloat(age / 0.25))
        let left = e.patienceLeft(c, at: t)
        let r = NSRect(x: c.x - 22.5, y: 1.0, width: 15, height: 11.4)
        let shake: CGFloat = left < 0.3 ? 0.5 * CGFloat(sin(t * 30)) * CGFloat(1 - left / 0.3) : 0
        // anchored at the bubble's bottom middle (where it pops from)
        let anchor = CGPoint(x: r.midX + shake, y: r.maxY)
        if pop > 0.999 && pop < 1.001 && drawsFromCache, let sp = sprite("bubble-\(c.drink.rawValue)", rect: CGRect(x: -9, y: -12, width: 21, height: 12.8), scale: s, paint: {
            paintBubble(c.drink, in: NSRect(x: -7.5, y: -11.4, width: 15, height: 11.4))
        }) {
            place(sp, at: anchor)
        } else {
            g.saveGState()
            g.translateBy(x: anchor.x, y: anchor.y); g.scaleBy(x: pop, y: pop)
            paintBubble(c.drink, in: NSRect(x: -7.5, y: -11.4, width: 15, height: 11.4))
            g.restoreGState()
        }
        // patience
        let bar = NSRect(x: r.minX + 1, y: 13.4, width: 13, height: 1.8)
        round(bar, 0.9, rgb(0, 0, 0, 0.45))
        let col = left > 0.5 ? rgb(0.40, 0.88, 0.45) : left > 0.25 ? rgb(1.0, 0.74, 0.25) : rgb(1.0, 0.30, 0.32)
        if left > 0.01 { round(NSRect(x: bar.minX, y: bar.minY, width: max(1.8, bar.width * CGFloat(left)), height: bar.height), 0.9, col) }
    }

    /// The white bubble with its tail toward the head, and the drink in it.
    static func paintBubble(_ d: CoffeeDrink, in r: NSRect) {
        let bubble = NSBezierPath(roundedRect: r, xRadius: 3.6, yRadius: 3.6)
        let tail = NSBezierPath()
        tail.move(to: CGPoint(x: r.maxX - 1.0, y: r.maxY - 4.6)); tail.line(to: CGPoint(x: r.maxX + 2.6, y: r.maxY - 1.2)); tail.line(to: CGPoint(x: r.maxX - 2.6, y: r.maxY - 1.4)); tail.close()
        fill(tail, .white); stroke(tail, ink, 0.5)
        fill(bubble, .white); stroke(bubble, ink, 0.5)
        fill(tail, .white)
        let k: CGFloat = [1.15, 0.78, 0.98, 0.80][d.rawValue]
        drawCup(d, amounts: d.marks.indices.map { d.share($0) }, at: CGPoint(x: r.midX - (d == .nescafe ? 0.8 : 0), y: r.maxY - 1.4), scale: k, icon: true)
    }

    /// Walking out: a little storm cloud over their head.
    static func drawStorm(_ c: CoffeeCustomer, at t: Double) {
        let u = (t - c.stateAt) / CoffeeEngine.stormTime
        guard u < 1 else { return }
        let a = CGFloat(1 - max(0, (u - 0.6) / 0.4))
        let cx = c.x - 12, cy: CGFloat = 4.5 - CGFloat(u) * 2
        for (dx, dy, r) in [(-2.6, 0.6, 2.0), (0.0, -0.4, 2.6), (2.8, 0.6, 2.0)] as [(CGFloat, CGFloat, CGFloat)] {
            oval(NSRect(x: cx + dx - r, y: cy + dy - r, width: 2 * r, height: 2 * r), rgb(0.42, 0.40, 0.48, 0.95 * a))
        }
        let bolt = NSBezierPath(); bolt.move(to: CGPoint(x: cx + 0.4, y: cy + 2.2)); bolt.line(to: CGPoint(x: cx - 0.8, y: cy + 4.4)); bolt.line(to: CGPoint(x: cx + 0.4, y: cy + 4.2)); bolt.line(to: CGPoint(x: cx - 0.4, y: cy + 6.2))
        stroke(bolt, rgb(1, 0.85, 0.25, a), 0.6)
    }

    // MARK: Cups

    /// A cup with its bottom centre at p. `amounts` per layer; `icon`: drawn in a bubble (no gauge, no steam).
    static func drawCup(_ d: CoffeeDrink, amounts: [Double], at p: CGPoint, scale k: CGFloat = 1, tilt: CGFloat = 0,
                        steam: Double? = nil, alpha: CGFloat = 1, icon: Bool = false) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        defer { g.restoreGState() }
        if alpha < 0.999 { g.setAlpha(alpha) }
        g.translateBy(x: p.x, y: p.y)
        g.scaleBy(x: k, y: k)
        if tilt != 0 { g.translateBy(x: 0, y: -d.height / 2); g.rotate(by: tilt); g.translateBy(x: 0, y: d.height / 2) }
        let total = amounts.reduce(0, +)
        switch d {
        case .ahweh:
            let saucer = NSBezierPath(ovalIn: NSRect(x: -3.9, y: -1.4, width: 7.8, height: 1.6))
            solid(saucer, rgb(1, 1, 1), rgb(0.82, 0.83, 0.90), line: 0.45)
            let body = NSBezierPath()
            body.move(to: CGPoint(x: -2.0, y: -0.9))
            body.curve(to: CGPoint(x: -2.9, y: -5.4), controlPoint1: CGPoint(x: -2.7, y: -1.3), controlPoint2: CGPoint(x: -2.9, y: -3.6))
            body.line(to: CGPoint(x: 2.9, y: -5.4))
            body.curve(to: CGPoint(x: 2.0, y: -0.9), controlPoint1: CGPoint(x: 2.9, y: -3.6), controlPoint2: CGPoint(x: 2.7, y: -1.3))
            body.close()
            solid(body, rgb(1, 1, 1), rgb(0.84, 0.85, 0.93), line: 0.5)
            NSGraphicsContext.saveGraphicsState(); body.addClip()
            rect(NSRect(x: -3, y: -4.6, width: 6, height: 0.7), rgb(0.16, 0.36, 0.74))
            for x in stride(from: CGFloat(-2.4), through: 2.4, by: 1.2) { oval(NSRect(x: x - 0.25, y: -3.4, width: 0.5, height: 0.5), rgb(0.16, 0.36, 0.74, 0.7)) }
            NSGraphicsContext.restoreGraphicsState()
            line(CGPoint(x: -2.85, y: -5.35), CGPoint(x: 2.85, y: -5.35), gold, 0.45)
            if total > 0.05 {                                              // the coffee, seen over the rim
                let lvl = CGFloat(min(1, total))
                let ry = -5.4 + (1 - lvl) * 1.0
                oval(NSRect(x: -2.5, y: ry - 0.35, width: 5.0, height: 0.9), coffee)
                if lvl > 0.6 { oval(NSRect(x: -1.6, y: ry - 0.2, width: 2.2, height: 0.4), crema) }
            }
        case .lemonade, .latte, .nescafe:
            let (bw, tw, h): (CGFloat, CGFloat, CGFloat) = d == .lemonade ? (2.5, 3.2, 10.6) : d == .latte ? (2.5, 3.0, 10.2) : (3.3, 3.4, 7.4)
            let body = NSBezierPath()
            body.move(to: CGPoint(x: -bw, y: -0.2)); body.line(to: CGPoint(x: -tw, y: -h)); body.line(to: CGPoint(x: tw, y: -h)); body.line(to: CGPoint(x: bw, y: -0.2))
            body.close()
            if d == .nescafe {                                             // the glass mug's handle (red)
                let hnd = NSBezierPath(); hnd.move(to: CGPoint(x: 3.3, y: -6.3)); hnd.curve(to: CGPoint(x: 3.3, y: -1.6), controlPoint1: CGPoint(x: 6.2, y: -6.3), controlPoint2: CGPoint(x: 6.2, y: -1.6))
                stroke(hnd, ink, 1.8); stroke(hnd, rgb(0.90, 0.18, 0.22), 1.1)
            }
            fill(body, rgb(0.80, 0.90, 1.0, icon ? 0.30 : 0.16))
            // the liquid, layer by layer from the bottom
            NSGraphicsContext.saveGraphicsState(); body.addClip()
            let inner0: CGFloat = -0.7, innerH = h - 0.9
            var y = inner0
            for (i, a) in amounts.enumerated() where a > 0.001 {
                let liquid = d.layers[i]
                let hgt = innerH * CGFloat(min(a, max(0, 1.08 - (Double(inner0 - y) / Double(innerH)))))
                let col: NSColor
                switch liquid {
                case .coffee: col = coffee
                case .lemon: col = lemon
                case .foam: col = d == .nescafe ? nescafeMilk : milk
                }
                rect(NSRect(x: -4, y: y - hgt, width: 8, height: hgt + 0.05), col)
                y -= hgt
            }
            if total > 0.02 {
                let surf = y
                switch d {
                case .lemonade:
                    for (cx, cy) in [(-0.8, 0.30), (1.0, 0.55), (-0.2, 0.75)] as [(CGFloat, CGFloat)] where CGFloat(total) > cy {
                        let iy = inner0 - innerH * cy
                        round(NSRect(x: cx - 1.0, y: iy - 1.0, width: 2.0, height: 2.0), 0.4, rgb(1, 1, 1, 0.45))
                    }
                    rect(NSRect(x: -4, y: surf - 0.1, width: 8, height: 0.5), rgb(1, 0.97, 0.70))
                case .latte, .nescafe:
                    if amounts.count > 1 && amounts[1] > 0.03 {
                        rect(NSRect(x: -4, y: surf - 0.1, width: 8, height: 1.2), foam)
                        for bx in stride(from: CGFloat(-2.2), through: 2.2, by: 1.4) { oval(NSRect(x: bx - 0.3, y: surf + 0.2, width: 0.6, height: 0.5), rgb(0.88, 0.82, 0.72)) }
                    } else {
                        rect(NSRect(x: -4, y: surf - 0.1, width: 8, height: 0.45), crema)
                    }
                default: break
                }
            }
            NSGraphicsContext.restoreGraphicsState()
            stroke(body, rgb(1, 1, 1, 0.80), 0.55)
            line(CGPoint(x: -tw + 0.9, y: -h + 1.4), CGPoint(x: -bw + 0.8, y: -1.4), rgb(1, 1, 1, 0.55), 0.45)   // the shine
            if !icon {                                                     // the lines etched on the glass
                for m in d.marks {
                    let my = inner0 - innerH * CGFloat(m)
                    line(CGPoint(x: tw - 1.4, y: my), CGPoint(x: tw - 0.3, y: my), gold.withAlphaComponent(0.9), 0.35)
                }
            }
            if d == .lemonade {                                            // a straw, a slice of lemon, mint
                line(CGPoint(x: 0.6, y: -h + 2.6), CGPoint(x: 2.4, y: -h - 2.4), rgb(1, 1, 1), 0.8)
                line(CGPoint(x: 1.1, y: -h + 1.2), CGPoint(x: 1.5, y: -h - 0.1), rgb(1, 0.4, 0.55), 0.8)
                line(CGPoint(x: 1.9, y: -h - 1.1), CGPoint(x: 2.2, y: -h - 1.9), rgb(1, 0.4, 0.55), 0.8)
                let sl = NSBezierPath(ovalIn: NSRect(x: tw - 1.6, y: -h - 1.4, width: 3.0, height: 3.0))
                solid(sl, rgb(1, 0.92, 0.36), line: 0.4, edge: rgb(0.85, 0.65, 0.10))
                line(CGPoint(x: tw - 0.1, y: -h - 1.2), CGPoint(x: tw - 0.1, y: -h + 1.4), rgb(1, 1, 0.85), 0.3)
                line(CGPoint(x: tw - 1.4, y: -h + 0.1), CGPoint(x: tw + 1.2, y: -h + 0.1), rgb(1, 1, 0.85), 0.3)
                oval(NSRect(x: -tw - 0.4, y: -h - 1.3, width: 2.0, height: 1.3), rgb(0.36, 0.74, 0.36))
            }
        }
        // steam over a hot, made drink
        if let st = steam, d.hot, total > 0.5, !icon {
            for s in [CGFloat(-1), 1] {
                let ph = st * 1.4 + (s > 0 ? 0.5 : 0)
                let a = CGFloat(ph.truncatingRemainder(dividingBy: 1.0))
                let base = -d.height - 0.8 - a * 3.2
                let w = NSBezierPath()
                w.move(to: CGPoint(x: s * 1.0, y: base + 1.4))
                w.curve(to: CGPoint(x: s * 1.0, y: base - 1.8), controlPoint1: CGPoint(x: s * 1.0 + 1.2, y: base), controlPoint2: CGPoint(x: s * 1.0 - 1.2, y: base - 0.6))
                stroke(w, rgb(1, 1, 1, 0.45 * sin(.pi * a)), 0.5)
            }
        }
    }

    /// How full, and where the lines are: a meter beside a cup while a pot is over it. A white-rimmed capsule, the
    /// layers rising in it, a gold band for each line (the perfect window) with a pointer; the band lights up white
    /// while the level is in it.
    static func drawGauge(_ c: CoffeeCup, at x: CGFloat, alpha a: CGFloat) {
        guard a > 0.01 else { return }
        let r = NSRect(x: x + c.drink.mouth + 2.6, y: 8.2, width: 3.2, height: 12.6)
        let path = NSBezierPath(roundedRect: r, xRadius: 1.6, yRadius: 1.6)
        fill(path, rgb(0.04, 0.02, 0.07, 0.92 * a))
        NSGraphicsContext.saveGraphicsState(); path.addClip()
        var lo: Double = 0
        for (i, am) in c.amounts.enumerated() where am > 0.0005 {
            let col: NSColor = c.drink.layers[i] == .coffee ? rgb(0.72, 0.46, 0.26) : c.drink.layers[i] == .lemon ? lemon : foam
            let y1 = r.maxY - r.height * CGFloat(min(1, lo + am)), y0 = r.maxY - r.height * CGFloat(min(1, lo))
            rect(NSRect(x: r.minX, y: y1, width: r.width, height: y0 - y1), col.withAlphaComponent(a))
            lo += am
        }
        for (i, m) in c.drink.marks.enumerated() {
            let hit = abs(c.cumulative(i) - m) <= CoffeeEngine.perfectTolerance
            let yTop = r.maxY - r.height * CGFloat(m + CoffeeEngine.perfectTolerance), yBot = r.maxY - r.height * CGFloat(m - CoffeeEngine.perfectTolerance)
            rect(NSRect(x: r.minX, y: yTop, width: r.width, height: yBot - yTop), (hit ? rgb(1, 1, 0.85) : gold).withAlphaComponent((hit ? 0.75 : 0.45) * a))
        }
        rect(NSRect(x: r.minX, y: r.minY, width: r.width, height: 0.9), rgb(1, 0.3, 0.35, 0.8 * a))      // the brim: past it, it spills
        NSGraphicsContext.restoreGraphicsState()
        for (i, m) in c.drink.marks.enumerated() {
            let hit = abs(c.cumulative(i) - m) <= CoffeeEngine.perfectTolerance
            let y = r.maxY - r.height * CGFloat(m)
            line(CGPoint(x: r.minX + 0.3, y: y), CGPoint(x: r.maxX - 0.3, y: y), (hit ? NSColor.white : gold).withAlphaComponent(a), 0.5)
            let tri = NSBezierPath(); tri.move(to: CGPoint(x: r.maxX + 0.4, y: y)); tri.line(to: CGPoint(x: r.maxX + 1.9, y: y - 1.0)); tri.line(to: CGPoint(x: r.maxX + 1.9, y: y + 1.0)); tri.close()
            fill(tri, (hit ? NSColor.white : gold).withAlphaComponent(a))
        }
        stroke(path, rgb(1, 1, 1, 0.85 * a), 0.5)
    }

    static func drawCups(_ e: E, at t: Double) {
        let pouringInto = Set(e.tools.compactMap { $0.target })
        for (i, c) in e.cups.enumerated() {
            let x = e.position(i, at: t)
            var y = L.counterTop
            var k: CGFloat = 1, a: CGFloat = 1, tilt: CGFloat = 0
            switch c.state {
            case .caught: continue
            case .home:
                k = backOut(CGFloat((t - c.bornAt) / 0.3))
                if t - c.wiggleAt < 0.35 { tilt = 0.18 * CGFloat(sin((t - c.wiggleAt) * 40)) }
            case .held:
                y -= 0.8
                oval(NSRect(x: x - 4, y: L.counterTop - 0.5, width: 8, height: 1.4), rgb(0, 0, 0, 0.35))
            case .sliding:
                let s = e.slide(c, at: t)
                tilt = -CGFloat(min(0.16, s.v / 6000))
                if s.v > 150 {                                             // speed lines behind it
                    for kk in 0..<3 {
                        let ly = L.counterTop - 1.5 - CGFloat(kk) * 2.2
                        let len = CGFloat(min(14, s.v / 80)) * (1 - CGFloat(kk) * 0.2)
                        line(CGPoint(x: x - 4.5 - len, y: ly), CGPoint(x: x - 4.5, y: ly), rgb(1, 1, 1, 0.22), 0.45)
                    }
                }
            case .smashed:
                let u = t - c.stateAt
                guard u < 0.24 else { continue }
                let fx = e.layout.endX + CGFloat(u) * 30
                let fy = L.counterTop + CGFloat(0.5 * 520 * u * u)
                drawCup(c.drink, amounts: c.amounts, at: CGPoint(x: fx, y: fy), tilt: CGFloat(u) * 9)
                continue
            case .spilled:
                let u = (t - c.stateAt) / 0.9
                a = CGFloat(1 - max(0, (u - 0.6) / 0.4))
                let pw = 6 + CGFloat(min(1, u * 2)) * 8
                oval(NSRect(x: x - pw / 2, y: L.counterTop - 0.6, width: pw, height: 1.6), (c.drink == .lemonade ? lemon : coffee).withAlphaComponent(0.75 * a))
                tilt = 0.05 * CGFloat(sin(u * 30)) * CGFloat(1 - u)
            case .clearing:
                let u = CGFloat((t - c.stateAt) / 0.3)
                a = 1 - u; k = 1 - 0.4 * u
            default: break
            }
            if c.state == .home && c.ready && c.drink.hot == false && t - c.lastPourAt > 0.5 {
                glow(CGPoint(x: x, y: y - 3), 6, rgb(1, 0.9, 0.5, 0.18))
            }
            if (c.state == .home || c.state == .held) && c.ready { glow(CGPoint(x: x, y: y - 2), 7, rgb(1, 0.88, 0.5, 0.20)) }
            drawCup(c.drink, amounts: c.amounts, at: CGPoint(x: x, y: y), scale: k, tilt: tilt, steam: c.ready ? t + Double(c.id) : nil, alpha: a)
            if c.state == .spilled {
                let u = (t - c.stateAt) / 0.9
                let col = (c.drink == .lemonade ? lemon : coffee).withAlphaComponent(0.9 * a)
                for s in [CGFloat(-1), 1] {
                    let run = NSBezierPath(); run.move(to: CGPoint(x: x + s * (c.drink.mouth - 0.2), y: L.counterTop - c.drink.height))
                    run.line(to: CGPoint(x: x + s * (c.drink.mouth - 0.4), y: L.counterTop - c.drink.height + CGFloat(min(1, u * 3)) * c.drink.height))
                    stroke(run, col, 0.9)
                }
            }
            // the gauge while it is poured, and a moment after
            if c.state == .home || c.state == .held {
                let since = t - c.lastPourAt
                let ga: CGFloat = pouringInto.contains(c.id) ? 1 : since < 0.9 ? CGFloat(1 - max(0, (since - 0.5) / 0.4)) : 0
                drawGauge(c, at: x, alpha: ga)
            }
        }
    }

    // MARK: The pots

    /// The spout's reach right of a pot's middle when it is tipped right over (where it pours).
    static func spoutReach(_ l: CoffeeLiquid) -> CGFloat {
        let tip = spoutTip(l), piv = pivot
        let a = maxTilt
        let dx = tip.x - piv.x, dy = tip.y - piv.y
        return piv.x + dx * cos(a) - dy * sin(a)
    }
    static let pivot = CGPoint(x: 0, y: -4)
    static let maxTilt: CGFloat = 1.0
    static func spoutTip(_ l: CoffeeLiquid) -> CGPoint {
        switch l {
        case .coffee: return CGPoint(x: 5.0, y: -6.6)
        case .lemon: return CGPoint(x: 4.0, y: -7.8)
        case .foam: return CGPoint(x: 4.0, y: -6.8)
        }
    }

    static func drawTools(_ e: E, at t: Double) {
        for (i, tl) in e.tools.enumerated() {
            let x = e.toolX(i, at: t)
            let lift = smooth(tl.lift)
            let bottom = L.counterTop - 0.4 - CGFloat(tl.hover) * lift
            var ang = maxTilt * smooth(tl.tilt)
            if tl.refusing { ang = 0.12 * CGFloat(sin(t * 34)) }
            if tl.touch != nil || tl.auto != nil || lift > 0.02 {
                oval(NSRect(x: x - 4, y: L.counterTop - 0.5, width: 8, height: 1.4), rgb(0, 0, 0, 0.30 * lift))
            }
            // the stream: from the spout down into the cup
            if tl.pouring, let cid = tl.target, let ci = e.cupIndex(cid) {
                let c = e.cups[ci]
                let cx = e.position(ci, at: t)
                let tip = spoutTip(tl.liquid)
                let dx = tip.x - pivot.x, dy = tip.y - pivot.y
                let sp = CGPoint(x: x + pivot.x + dx * cos(ang) - dy * sin(ang), y: bottom + pivot.y + dx * sin(ang) + dy * cos(ang))
                let level = L.counterTop - 0.7 - (c.drink.height - 0.9) * CGFloat(min(1, c.total))
                let ly = c.drink == .ahweh ? L.counterTop - 5.2 : level
                let col: NSColor = tl.liquid == .coffee ? rgb(0.42, 0.24, 0.12) : tl.liquid == .lemon ? lemon : foam
                let wob = 0.25 * CGFloat(sin(t * 30))
                let s = NSBezierPath(); s.move(to: sp)
                s.curve(to: CGPoint(x: cx + wob, y: ly), controlPoint1: CGPoint(x: sp.x + 1.2, y: sp.y + 1.2), controlPoint2: CGPoint(x: cx + wob, y: ly - 2))
                stroke(s, col, tl.liquid == .foam ? 1.6 : 1.0)
                for kk in 0..<2 {
                    let a = CGFloat((t * 7 + Double(kk) * 0.5).truncatingRemainder(dividingBy: 1))
                    oval(NSRect(x: cx + (kk == 0 ? -1 : 1) * (0.6 + a * 1.2) - 0.35, y: ly - a * 1.4 - 0.35, width: 0.7, height: 0.7), col.withAlphaComponent(1 - a))
                }
            }
            guard let g = NSGraphicsContext.current?.cgContext else { continue }
            g.saveGState()
            g.translateBy(x: x, y: bottom)
            g.translateBy(x: pivot.x, y: pivot.y); g.rotate(by: ang); g.translateBy(x: -pivot.x, y: -pivot.y)
            switch tl.liquid {
            case .coffee: drawRakweh(at: .zero, scale: 1, angle: 0)
            case .lemon: drawJug()
            case .foam: drawFrother()
            }
            g.restoreGState()
            // steam from the rakweh on its flame
            if tl.liquid == .coffee && lift < 0.2 && e.phase != .over {
                for s in 0..<2 {
                    let a = CGFloat((t * 0.9 + Double(s) * 0.5).truncatingRemainder(dividingBy: 1))
                    let w = NSBezierPath(); let bx = x + 1.6 + CGFloat(s) * 1.4
                    let by = bottom - 7.6 - a * 3.4
                    w.move(to: CGPoint(x: bx, y: by + 1.4)); w.curve(to: CGPoint(x: bx, y: by - 1.6), controlPoint1: CGPoint(x: bx + 1.2, y: by), controlPoint2: CGPoint(x: bx - 1.2, y: by - 0.5))
                    stroke(w, rgb(1, 1, 1, 0.42 * sin(.pi * a)), 0.5)
                }
            }
        }
    }

    /// The rakweh: a brass Lebanese coffee pot with a long handle (local: bottom centre at p, spout right).
    static func drawRakweh(at p: CGPoint, scale k: CGFloat, angle: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: p.x, y: p.y); g.scaleBy(x: k, y: k)
        if angle != 0 { g.rotate(by: angle) }
        let handle = NSBezierPath(); handle.move(to: CGPoint(x: -2.3, y: -4.6)); handle.line(to: CGPoint(x: -8.4, y: -8.2))
        stroke(handle, ink, 1.9); stroke(handle, rgb(0.86, 0.64, 0.30), 1.1)
        let grip = NSBezierPath(); grip.move(to: CGPoint(x: -6.6, y: -7.1)); grip.line(to: CGPoint(x: -8.6, y: -8.3))
        stroke(grip, rgb(0.30, 0.16, 0.08), 1.5)
        let body = NSBezierPath()
        body.move(to: CGPoint(x: -3.6, y: -0.6))
        body.curve(to: CGPoint(x: -1.8, y: -4.9), controlPoint1: CGPoint(x: -4.2, y: -2.6), controlPoint2: CGPoint(x: -2.2, y: -3.8))
        body.line(to: CGPoint(x: -2.6, y: -6.5))
        body.line(to: CGPoint(x: 2.2, y: -6.5))
        body.line(to: CGPoint(x: 5.0, y: -6.9))                           // the pouring lip
        body.line(to: CGPoint(x: 2.0, y: -5.2))
        body.curve(to: CGPoint(x: 3.6, y: -0.6), controlPoint1: CGPoint(x: 2.3, y: -3.8), controlPoint2: CGPoint(x: 4.2, y: -2.6))
        body.curve(to: CGPoint(x: -3.6, y: -0.6), controlPoint1: CGPoint(x: 2.4, y: 0.1), controlPoint2: CGPoint(x: -2.4, y: 0.1))
        body.close()
        solid(body, rgb(1.0, 0.84, 0.46), rgb(0.78, 0.50, 0.18), line: 0.55)
        line(CGPoint(x: -3.2, y: -2.0), CGPoint(x: 3.2, y: -2.0), rgb(0.62, 0.38, 0.12, 0.7), 0.35)        // an engraved band
        line(CGPoint(x: -2.6, y: -2.9), CGPoint(x: -1.6, y: -4.2), rgb(1, 1, 0.9, 0.7), 0.45)              // shine
    }

    /// The lemonade jug: glass, a handle, lemon slices in it.
    static func drawJug() {
        let handle = NSBezierPath(); handle.move(to: CGPoint(x: -2.8, y: -6.6)); handle.curve(to: CGPoint(x: -2.8, y: -1.8), controlPoint1: CGPoint(x: -6.0, y: -6.6), controlPoint2: CGPoint(x: -6.0, y: -1.8))
        stroke(handle, ink, 1.7); stroke(handle, rgb(0.85, 0.93, 1.0), 1.0)
        let body = NSBezierPath()
        body.move(to: CGPoint(x: -2.9, y: -0.3))
        body.curve(to: CGPoint(x: -2.6, y: -7.6), controlPoint1: CGPoint(x: -3.8, y: -3.0), controlPoint2: CGPoint(x: -3.0, y: -6.0))
        body.line(to: CGPoint(x: 2.6, y: -7.6)); body.line(to: CGPoint(x: 4.0, y: -7.9)); body.line(to: CGPoint(x: 2.7, y: -6.6))
        body.curve(to: CGPoint(x: 2.9, y: -0.3), controlPoint1: CGPoint(x: 3.4, y: -5.2), controlPoint2: CGPoint(x: 3.8, y: -3.0))
        body.close()
        fill(body, rgb(0.85, 0.93, 1.0, 0.22))
        NSGraphicsContext.saveGraphicsState(); body.addClip()
        rect(NSRect(x: -5, y: -5.6, width: 10, height: 5.6), lemon.withAlphaComponent(0.92))
        rect(NSRect(x: -5, y: -5.9, width: 10, height: 0.5), rgb(1, 0.97, 0.75))
        for (cx, cy) in [(-1.0, -3.0), (1.2, -1.6)] as [(CGFloat, CGFloat)] {
            stroke(NSBezierPath(ovalIn: NSRect(x: cx - 1.1, y: cy - 1.1, width: 2.2, height: 2.2)), rgb(1, 0.98, 0.85), 0.45)
        }
        oval(NSRect(x: 0.2, y: -5.0, width: 1.6, height: 1.0), rgb(0.36, 0.74, 0.36))
        NSGraphicsContext.restoreGraphicsState()
        stroke(body, rgb(1, 1, 1, 0.85), 0.55)
        line(CGPoint(x: -1.8, y: -6.4), CGPoint(x: -2.1, y: -1.6), rgb(1, 1, 1, 0.6), 0.45)
    }

    /// The frother: a steel milk pitcher, foam peeking over the rim.
    static func drawFrother() {
        let handle = NSBezierPath(); handle.move(to: CGPoint(x: -2.6, y: -5.8)); handle.curve(to: CGPoint(x: -2.4, y: -1.6), controlPoint1: CGPoint(x: -5.4, y: -5.8), controlPoint2: CGPoint(x: -5.0, y: -1.6))
        stroke(handle, ink, 1.7); stroke(handle, rgb(0.78, 0.82, 0.88), 1.0)
        let body = NSBezierPath()
        body.move(to: CGPoint(x: -3.2, y: -0.3)); body.line(to: CGPoint(x: -2.6, y: -6.4)); body.line(to: CGPoint(x: 2.2, y: -6.4))
        body.line(to: CGPoint(x: 4.0, y: -6.9)); body.line(to: CGPoint(x: 2.6, y: -5.6)); body.line(to: CGPoint(x: 3.2, y: -0.3)); body.close()
        solid(body, rgb(0.95, 0.97, 1.0), rgb(0.58, 0.62, 0.72), line: 0.55)
        let foamTop = NSBezierPath(ovalIn: NSRect(x: -2.4, y: -7.4, width: 4.6, height: 2.0))
        fill(foamTop, foam)
        stroke(foamTop, rgb(0.80, 0.76, 0.70), 0.3)
        line(CGPoint(x: -1.8, y: -5.2), CGPoint(x: -2.2, y: -1.2), rgb(1, 1, 1, 0.8), 0.5)
    }

    // MARK: The mug

    static func drawMug(_ e: E, at t: Double) {
        var pose = MascotPose()
        pose.outfit = Wardrobe.current
        pose.headphones = Wardrobe.headphones
        let blinkT = t.truncatingRemainder(dividingBy: 4.1)
        pose.blink = blinkT < 0.12 ? 1 : 0
        pose.look = 0.6
        let age = t - e.mug.at
        switch e.phase {
        case .title:
            pose.mood = .happy
            pose.wave = CGPoint(x: 1, y: CGFloat(sin(t * 6)))
        case .over:
            pose.mood = e.newBest ? .excited : .sleepy
            if e.newBest { pose.lift = 2 * CGFloat(abs(sin((t - e.overAt) * 6))) * CGFloat(max(0, 1 - (t - e.overAt) / 2.4)) }
        case .playing:
            switch e.mug.mood {
            case .happy where age < 0.6: pose.mood = .happy; pose.lift = 2 * CGFloat(sin(.pi * min(1, age / 0.4)))
            case .wow where age < 0.9: pose.mood = .excited; pose.lift = 3 * CGFloat(abs(sin(.pi * min(2, age / 0.4))))
            case .oops where age < 0.9: pose.mood = .surprised
            case .sad where age < 1.0: pose.mood = .wince; pose.jitter = 0.4 * CGFloat(sin(age * 50)) * CGFloat(1 - age)
            default: pose.mood = .neutral
            }
        }
        MascotArt.draw(pose, feet: CGPoint(x: L.mugX, y: L.counterTop - 0.2), height: 13)
    }

    // MARK: Bits and words

    static func drawBits(_ e: E, at t: Double) {
        for b in e.bits {
            let a = t - b.born
            guard a >= 0, a <= b.life else { continue }
            let u = CGFloat(a / b.life)
            switch b.kind {
            case .shard:
                let x = b.x + b.vx * CGFloat(a), y = b.y + b.vy * CGFloat(a) + 0.5 * 520 * CGFloat(a * a)
                guard let g = NSGraphicsContext.current?.cgContext else { continue }
                g.saveGState(); g.translateBy(x: x, y: y); g.rotate(by: b.spin * CGFloat(a))
                let p = NSBezierPath(); p.move(to: CGPoint(x: -1, y: 0.6)); p.line(to: CGPoint(x: 0.2, y: -1)); p.line(to: CGPoint(x: 1.1, y: 0.8)); p.close()
                fill(p, [NSColor.white, rgb(0.85, 0.90, 1.0), rgb(0.95, 0.80, 0.40)][b.tint % 3])
                g.restoreGState()
            case .drop:
                let x = b.x + b.vx * CGFloat(a), y = min(L.counterTop - 0.2, b.y + b.vy * CGFloat(a) + 0.5 * 300 * CGFloat(a * a))
                let col = b.tint == 1 ? lemon : b.tint == 2 ? milk : coffee
                oval(NSRect(x: x - 0.55, y: y - 0.7, width: 1.1, height: 1.4), col.withAlphaComponent(1 - u * 0.5))
            case .coin:
                let from = CGPoint(x: b.x, y: b.y), to = CGPoint(x: L.board.minX + 22, y: L.board.midY)
                let v = smooth(Double(u))
                let x = from.x + (to.x - from.x) * v
                let y = from.y + (to.y - from.y) * v - 10 * sin(.pi * v)
                let r: CGFloat = 1.6
                let sq = abs(cos(CGFloat(a) * 14))
                oval(NSRect(x: x - r * sq, y: y - r, width: 2 * r * max(0.25, sq), height: 2 * r), gold)
                stroke(NSBezierPath(ovalIn: NSRect(x: x - r * sq, y: y - r, width: 2 * r * max(0.25, sq), height: 2 * r)), rgb(0.75, 0.50, 0.10), 0.35)
            case .heart:
                let y = b.y + b.vy * CGFloat(a)
                fill(MascotArt.heartPath(center: CGPoint(x: b.x + 1.2 * CGFloat(sin(a * 6)), y: y), size: 3.4), rgb(1, 0.36, 0.55, 1 - u))
            case .sparkle:
                let x = b.x + b.vx * CGFloat(a), y = b.y + b.vy * CGFloat(a)
                let r = 1.6 * sin(.pi * u)
                let s = NSBezierPath()
                s.move(to: CGPoint(x: x, y: y - r)); s.line(to: CGPoint(x: x + r * 0.3, y: y - r * 0.3)); s.line(to: CGPoint(x: x + r, y: y))
                s.line(to: CGPoint(x: x + r * 0.3, y: y + r * 0.3)); s.line(to: CGPoint(x: x, y: y + r)); s.line(to: CGPoint(x: x - r * 0.3, y: y + r * 0.3))
                s.line(to: CGPoint(x: x - r, y: y)); s.line(to: CGPoint(x: x - r * 0.3, y: y - r * 0.3)); s.close()
                fill(s, rgb(1, 0.95, 0.6, 1 - u * 0.3))
            }
        }
    }

    static func drawPopups(_ e: E, at t: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        for p in e.popups {
            let a = t - p.born
            guard a >= 0, a <= p.life else { continue }
            let fade = 1 - smooth((a - (p.life - 0.3)) / 0.3)
            g.saveGState()
            g.setAlpha(fade)
            switch p.style {
            case .points:
                outlined(p.text, font: popFont, color: gold, edge: rgb(0.25, 0.10, 0.05), x: p.x, midY: p.y - CGFloat(a) * 6, align: 0.5)
            case .thanks, .oops:
                let k = 0.6 + 0.4 * backOut(CGFloat(a / 0.18))
                let size = (p.text as NSString).size(withAttributes: [.font: bubbleFont])
                g.translateBy(x: p.x, y: p.y); g.scaleBy(x: k, y: k)
                let r = NSRect(x: -size.width / 2 - 2.2, y: -size.height / 2 - 0.4, width: size.width + 4.4, height: size.height + 0.8)
                let bg: NSColor = p.style == .thanks ? .white : rgb(1, 0.86, 0.88)
                round(r, r.height / 2, bg)
                stroke(NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2), ink, 0.45)
                text(p.text, font: bubbleFont, color: p.style == .thanks ? ink : rgb(0.80, 0.10, 0.22), x: 0, midY: 0, align: 0.5)
            case .combo:
                let k = 0.7 + 0.3 * backOut(CGFloat(a / 0.2))
                g.translateBy(x: p.x, y: p.y); g.scaleBy(x: k, y: k)
                outlined(p.text, font: comboFont, color: rgb(1, 0.80, 0.30), edge: rgb(0.30, 0.08, 0.12), x: 0, midY: 0, align: 0.5)
            }
            g.restoreGState()
        }
    }

    // MARK: The board (lives, score, combo)

    static func drawBoard(_ e: E, at t: Double) {
        let r = L.board
        round(r.insetBy(dx: -0.6, dy: -0.6), 1.4, rgb(0.55, 0.36, 0.20))
        round(r, 1.0, rgb(0.10, 0.15, 0.13))
        let lives = e.phase == .title ? CoffeeEngine.startLives : e.lives
        for k in 0..<CoffeeEngine.startLives {
            let c = CGPoint(x: r.minX + 4.2 + CGFloat(k) * 5.4, y: r.midY + 0.3)
            let lostIndex = CoffeeEngine.startLives - 1 - k
            if k < lives {
                fill(MascotArt.heartPath(center: c, size: 4.6), rgb(1, 0.34, 0.46))
                fill(MascotArt.heartPath(center: CGPoint(x: c.x - 0.8, y: c.y - 0.6), size: 1.2), rgb(1, 1, 1, 0.6))
            } else {
                stroke(MascotArt.heartPath(center: c, size: 4.6), rgb(1, 1, 1, 0.35), 0.45)
                if lostIndex < e.lifeLostAt.count {
                    let a = t - e.lifeLostAt[lostIndex]
                    if a < 0.6 {
                        let u = CGFloat(a / 0.6)
                        fill(MascotArt.heartPath(center: CGPoint(x: c.x, y: c.y + u * 6), size: 4.6 * (1 + 0.3 * u)), rgb(1, 0.34, 0.46, 1 - u))
                    }
                }
            }
        }
        let score = e.phase == .title ? e.best : e.score
        let digits = String(format: "%04d", min(score, 99999))
        text(digits, font: scoreFont, color: e.phase == .title ? gold : rgb(0.96, 0.96, 0.90), x: r.minX + 18.4, midY: r.midY + 0.2)
        if e.phase != .title && e.combo >= 2 {
            text("×\(e.combo)", font: comboFont, color: rgb(1, 0.78, 0.30), x: r.maxX - 1.2, midY: r.midY + 0.2, align: 1)
        }
    }

    // MARK: Hints, title, game over

    static func drawHint(_ e: E, at t: Double) {
        guard e.served == 0, e.gameTime < 60 else { return }
        let msg: String
        if e.tapOnly {
            msg = "tap a cup to make it · tap a full cup to serve it"
        } else if !e.pouredOnce {
            guard !e.homeCups.isEmpty else { return }
            msg = "drag the pot ☕ over a cup · hold to pour · let go at the line"
        } else if !e.thrownOnce {
            guard e.cups.contains(where: { $0.ready && $0.state == .home }) else { return }
            msg = "now flick the full cup → along the counter to them"
        } else { return }
        let f = smallFont
        let w = width(msg, f)
        let r = NSRect(x: L.slotX[0] - 8, y: 23.6, width: w + 8, height: 5.6)
        let pulse = 0.85 + 0.15 * CGFloat(sin(t * 4))
        round(r, 2.8, rgb(0.06, 0.04, 0.10, 0.86))
        stroke(NSBezierPath(roundedRect: r, xRadius: 2.8, yRadius: 2.8), gold.withAlphaComponent(0.6 * pulse), 0.45)
        text(msg, font: f, color: rgb(1, 0.95, 0.85), x: r.minX + 4, midY: r.midY)
    }

    static let titleText = "☕ Coffee Rush — pour, slide, serve"

    static func titleBest(_ best: Int) -> String { best > 0 ? "Best \(best)" : "tap to open the café" }

    static func titleCardRect(_ lay: CoffeeLayout, best: Int) -> NSRect {
        let w = width(titleText, titleFont) + 14 + width(titleBest(best), hintFont)
        let x0: CGFloat = 104
        let room = lay.width - 8 - x0
        let cw = min(room, w + 28)
        return NSRect(x: x0 + max(0, (min(room, 560) - cw) / 2), y: 3.4, width: cw, height: 23.2)
    }

    static func card(_ r: NSRect) {
        round(r, 6, rgb(0.10, 0.04, 0.12, 0.90))
        stroke(NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 5.5, yRadius: 5.5), gold.withAlphaComponent(0.7), 0.8)
    }

    static func drawTitle(_ e: E, _ lay: CoffeeLayout) {
        let r = titleCardRect(lay, best: e.best)
        card(r)
        let tw = width(titleText, titleFont)
        let best = titleBest(e.best)
        let bw = width(best, hintFont)
        let x0 = r.midX - (tw + 14 + bw) / 2
        text(titleText, font: titleFont, color: .white, x: x0, midY: r.midY - 0.3)
        text(best, font: hintFont, color: gold, x: x0 + tw + 14, midY: r.midY)
    }

    static func drawOver(_ e: E, _ lay: CoffeeLayout, at t: Double) {
        let a = t - e.overAt
        let pop = backOut(CGFloat(a / 0.35))
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let head = e.newBest ? "NEW BEST!" : "Game over"
        let score = "\(e.score)"
        let detail = "\(e.served) served" + (e.perfects > 0 ? " · \(e.perfects) perfect" : "") + (e.newBest ? "" : " · best \(e.best)")
        let hw = width(head, bigFont), sw = width(score, bigFont), dw = width(detail, hintFont)
        let total = hw + 12 + sw + 14 + dw
        let x0: CGFloat = 104
        let room = lay.width - 8 - x0
        let cw = min(room, total + 28)
        let r = NSRect(x: x0 + max(0, (min(room, 600) - cw) / 2), y: 3.4, width: cw, height: 23.2)
        g.saveGState()
        g.translateBy(x: r.midX, y: r.midY); g.scaleBy(x: pop, y: pop); g.translateBy(x: -r.midX, y: -r.midY)
        card(r)
        var x = r.midX - total / 2
        text(head, font: bigFont, color: e.newBest ? gold : .white, x: x, midY: r.midY - 0.3); x += hw + 12
        text(score, font: bigFont, color: .white, x: x, midY: r.midY - 0.3); x += sw + 14
        text(detail, font: hintFont, color: rgb(1, 0.92, 0.80), x: x, midY: r.midY)
        g.restoreGState()
        if e.newBest && a < 2.4 {
            for k in 0..<6 {
                let ph = (a * 1.6 + Double(k) / 6).truncatingRemainder(dividingBy: 1)
                let x = r.minX + 10 + CGFloat(k) * (r.width - 20) / 5
                let y = r.minY + 3 + CGFloat(ph) * (r.height - 6)
                let rr = 1.4 * CGFloat(sin(.pi * ph))
                oval(NSRect(x: x - rr, y: y - rr, width: 2 * rr, height: 2 * rr), rgb(1, 0.92, 0.5, 0.9))
            }
        }
    }

    /// How long the game-over screen keeps moving (then it holds still: no timer).
    static let overSettles = 2.4
}

// MARK: - Touches

/// One finger, one gesture, however the bar reports it. Touches (touchesBegan/Moved/Ended) carry the drags; the button's
/// action fires on RELEASE for every tap, after the touches or (rarely) before their end. The tracker gives each landing
/// an id for the engine and recognises the release that belongs to a gesture the touches already told it about (it is
/// dropped), a release that comes while that finger is still down (it ends the gesture there, and the late
/// touchesEnded is dropped), and a release nobody saw land (a tap of its own: the release-only path).
struct CoffeeTouchTracker {
    struct Touch {
        var id: Int
        var key: AnyHashable?
        var lastX: CGFloat
        var began: Double
        var ended: Double?
        var claimed: Bool
    }
    enum Release: Equatable { case handled, end(Int), tap }

    /// After the finger lifted, the release action still belongs to it for this long.
    static let grace = 1.0
    /// A touch down longer than this without news is forgotten.
    static let holdLimit = 30.0

    private(set) var touches: [Touch] = []
    private var nextID = 1

    mutating func began(key: AnyHashable?, x: CGFloat, at t: Double) -> Int {
        prune(t)
        let id = nextID; nextID += 1
        touches.append(Touch(id: id, key: key, lastX: x, began: t, ended: nil, claimed: false))
        return id
    }

    mutating func moved(key: AnyHashable?, x: CGFloat) -> Int? {
        guard let i = open(key: key, x: x) else { return nil }
        touches[i].lastX = x
        return touches[i].id
    }

    /// A finger lifted: its id, if it is still down (a release may already have ended it).
    mutating func ended(key: AnyHashable?, x: CGFloat?, at t: Double) -> Int? {
        guard let i = open(key: key, x: x) else { return nil }
        touches[i].ended = t
        if let x { touches[i].lastX = x }
        return touches[i].id
    }

    mutating func release(x: CGFloat?, at t: Double) -> Release {
        prune(t)
        let candidates = touches.indices.filter { !touches[$0].claimed }
        guard !candidates.isEmpty else { return .tap }
        var i = candidates[0]
        if let x {
            for c in candidates where abs(touches[c].lastX - x) < abs(touches[i].lastX - x) { i = c }
        }
        touches[i].claimed = true
        if touches[i].ended == nil { touches[i].ended = t; return .end(touches[i].id) }
        return .handled
    }

    private func open(key: AnyHashable?, x: CGFloat?) -> Int? {
        let open = touches.indices.filter { touches[$0].ended == nil }
        if let key { return open.first { touches[$0].key == key } }
        guard let x else { return open.first }
        return open.min { abs(touches[$0].lastX - x) < abs(touches[$1].lastX - x) }
    }

    private mutating func prune(_ t: Double) {
        touches.removeAll { ($0.ended.map { t - $0 > Self.grace } ?? false) || t - $0.began > Self.holdLimit }
    }
}

// MARK: - The view

final class CoffeeRushView: NSButton, BarGame {

    static let bestKey = "game.coffee.best"
    static let preferredWidth: CGFloat = 988
    static let minimumWidth: CGFloat = 572
    static let fps: Double = 60

    /// What touch input this app has seen, for the log (once per launch).
    static var sawTouchDown = false
    static var sawDrag = false
    static var toldReleaseOnly = false
    static var toldThrow = false

    let engine: CoffeeEngine
    private(set) var tracker = CoffeeTouchTracker()

    /// Where the best score is kept (the preview swaps in a store of its own).
    var defaults: UserDefaults = .standard {
        didSet { engine.loadBest(defaults.integer(forKey: Self.bestKey)) }
    }
    var onExit: (() -> Void)?
    var onTouch: (() -> Void)?
    var onHaptic: ((Bool) -> Void)?
    /// Where transitions are written (open, start, game over, input). Never per frame, never personal.
    var log: (String) -> Void = { Log.write($0) }
    /// The clock (the preview drives it and calls tick() itself).
    var now: () -> CFTimeInterval = { CACurrentMediaTime() }

    private(set) var framesDrawn = 0
    private var timer: Timer?
    private var releaseTaps = 0

    /// True whenever the view is not on screen: no timers at all. Pausing abandons a game in progress (a best score
    /// she earned is kept); it comes back on the title screen.
    var paused = true {
        didSet {
            guard paused != oldValue else { return }
            if paused {
                if engine.phase == .playing { log("coffee: left mid-game at \(Int(engine.gameTime)) s, score \(engine.score)") }
                engine.abandon()
                tracker = CoffeeTouchTracker()
            } else {
                engine.advance(to: now())
                log("coffee: open at \(Int(bounds.width)) pt, \(CoffeeLayout(width: bounds.width).stools.count) stools")
            }
            updateTimer()
            needsDisplay = true
        }
    }

    var frameInterval: TimeInterval? { timer?.timeInterval }

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: CoffeeLayout.height) }

    /// ALL the setup is here: the app builds the view with `CoffeeRushView()` (the convenience init below), and any
    /// other way in (NSButton's own initializers) lands here too, so the button always has its action.
    override init(frame frameRect: NSRect) {
        engine = CoffeeEngine(width: max(frameRect.width, 300), best: UserDefaults.standard.integer(forKey: CoffeeRushView.bestKey))
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
        allowedTouchTypes = [.direct]                       // the touches themselves: the drags
        engine.onBest = { [weak self] best in
            guard let self else { return }
            self.defaults.set(best, forKey: CoffeeRushView.bestKey)
        }
        engine.onEvent = { [weak self] in self?.heard($0) }
    }

    required init?(coder: NSCoder) { fatalError("CoffeeRushView is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: CoffeeRushView.preferredWidth, height: CoffeeLayout.height))
    }

    deinit { timer?.invalidate() }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if newSize.width > 100 { engine.width = newSize.width }
    }

    // MARK: Input: touches (down, drag, up) and the button's release

    private func time(_ e: NSEvent) -> Double {
        let n = now(), ts = e.timestamp
        return abs(ts - n) < 0.25 ? min(ts, n) : n
    }

    override func touchesBegan(with event: NSEvent) {
        super.touchesBegan(with: event)
        touchDown(event.touches(matching: .began, in: self).map { (x: $0.location(in: self).x, id: Self.identity($0)) }, at: time(event))
    }

    override func touchesMoved(with event: NSEvent) {
        super.touchesMoved(with: event)
        touchMoved(event.touches(matching: .moved, in: self).map { (x: $0.location(in: self).x, id: Self.identity($0)) }, at: time(event))
    }

    override func touchesEnded(with event: NSEvent) {
        super.touchesEnded(with: event)
        touchUp(event.touches(matching: .ended, in: self).map { (x: $0.location(in: self).x, id: Self.identity($0)) }, cancelled: false, at: time(event))
    }

    override func touchesCancelled(with event: NSEvent) {
        super.touchesCancelled(with: event)
        touchUp(event.touches(matching: .cancelled, in: self).map { (x: $0.location(in: self).x, id: Self.identity($0)) }, cancelled: true, at: time(event))
    }

    private static func identity(_ t: NSTouch) -> AnyHashable? { (t.identity as? NSObject).map { AnyHashable($0) } }

    /// Fingers landed (the preview calls this directly).
    func touchDown(_ list: [(x: CGFloat, id: AnyHashable?)], at t: Double? = nil) {
        guard !list.isEmpty else { return }
        if !Self.sawTouchDown { Self.sawTouchDown = true; log("coffee: touch-down input works") }
        onTouch?()
        if paused { paused = false }
        let t = t ?? now()
        for f in list { engine.down(tracker.began(key: f.id, x: f.x, at: t), x: f.x, at: t) }
        updateTimer()
        needsDisplay = true
    }

    /// Fingers moved (the preview calls this directly).
    func touchMoved(_ list: [(x: CGFloat, id: AnyHashable?)], at t: Double? = nil) {
        guard !list.isEmpty else { return }
        let t = t ?? now()
        for f in list {
            guard let id = tracker.moved(key: f.id, x: f.x) else { continue }
            if !Self.sawDrag, let fg = engine.fingers[id], abs(f.x - fg.startX) > CoffeeEngine.tapSlop, fg.grab != .none {
                Self.sawDrag = true
                log("coffee: drag input works")
            }
            engine.move(id, x: f.x, at: t)
        }
        needsDisplay = true
    }

    /// Fingers lifted or cancelled (the preview calls this directly).
    func touchUp(_ list: [(x: CGFloat, id: AnyHashable?)], cancelled: Bool, at t: Double? = nil) {
        let t = t ?? now()
        for f in list {
            if let id = tracker.ended(key: f.id, x: f.x, at: t) { handle(engine.up(id, x: f.x, at: t, cancelled: cancelled)) }
        }
        updateTimer()
        needsDisplay = true
    }

    @objc private func tapped() {
        release(atX: Self.x(of: NSApp.currentEvent, in: self))
    }

    /// The button's action: a tap ended at x (nil: the bar did not say where). The preview calls this directly.
    func release(atX x: CGFloat?) {
        onTouch?()
        if paused { paused = false }
        let t = now()
        switch tracker.release(x: x, at: t) {
        case .handled:
            break
        case .end(let id):
            handle(engine.up(id, x: x, at: t))
        case .tap:
            if !Self.sawTouchDown {
                releaseTaps += 1
                if releaseTaps >= 5 && !Self.toldReleaseOnly {
                    Self.toldReleaseOnly = true
                    log("coffee: release-only input (5 taps, no touch-down)")
                }
                if releaseTaps >= 2 { engine.tapOnly = true }
            }
            handle(engine.tap(at: x, time: t))
        }
        updateTimer()
        needsDisplay = true
    }

    private func handle(_ o: CoffeeEngine.Outcome) {
        if o == .exit {
            if engine.phase == .playing { log("coffee: back mid-game at \(Int(engine.gameTime)) s, score \(engine.score)") }
            onExit?()
        }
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

    // MARK: What happened

    private func heard(_ ev: CoffeeEngine.Event) {
        switch ev {
        case .started:
            log("coffee: start at \(Int(bounds.width)) pt (best \(engine.best))")
        case .grabbed, .served, .spilled:
            onHaptic?(false)
        case .threw(let v):
            if !Self.toldThrow { Self.toldThrow = true; log("coffee: first throw, \(v) pt/s") }
        case .smashed, .walkedOut:
            onHaptic?(true)
        case .gameOver(let score, let fresh):
            log("coffee: game over at \(Int(engine.gameTime)) s, score \(score), \(engine.served) served (\(engine.perfects) perfect, "
                + "\(engine.caughtThrows) thrown, \(engine.autoServed) by tap), \(engine.smashes) smashed, \(engine.walkouts) walked out"
                + (fresh ? ", NEW BEST" : " (best \(engine.best))"))
        }
    }

    // MARK: Clock

    /// 60 fps while a game runs and while the game-over screen moves; nothing on the title screen, nothing once the
    /// game-over screen holds still, nothing at all while paused. Every frame is drawn from the clock, so the rate only
    /// makes it smoother, never faster.
    private var wantedInterval: TimeInterval? {
        guard !paused else { return nil }
        switch engine.phase {
        case .title: return nil
        case .playing: return 1 / Self.fps
        case .over: return engine.now - engine.overAt < CoffeeArt.overSettles ? 1 / Self.fps : nil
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
        CoffeeArt.draw(engine, in: bounds, backing: window?.backingScaleFactor)
    }
}
