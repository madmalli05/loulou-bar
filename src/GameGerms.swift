import Cocoa

// ===========================================================================
// GERM SMASH: whack-a-mole with microbes, on the WHOLE Touch Bar.
//
// Petri dishes sit along the bar. Germs (green blobs and purple rods, little
// eyes, wiggly flagella) pop up out of the agar and duck back after a while:
// tap one before it hides and it is SMASHED (+10, and x2, x3... for quick
// consecutive smashes); let it hide and it ESCAPES, which costs one of three
// lives. The pink probiotic with a halo is a GOOD bacterium: smashing it costs a
// life ("Don't smash the good guys!"). Now and then a HAND SANITIZER comes up:
// tap it and a whoosh wipes every germ on the bar. Germs come faster, stay up
// for less time and come several at once as the game goes on.
//
//   GermSmashLayout  where everything sits, from the width the bar gives us
//   GermSmashEngine  pure game logic: time in (advance(to:)), taps in (tap(x:at:)),
//                    an injectable random source. No drawing, no timers, no clock.
//   GermSmashArt     pure drawing: an engine in, pixels out
//   GermSmashView    the NSButton on the bar: the clock (60 fps only while a game is
//                    moving), the taps (on RELEASE, x from the current event),
//                    haptics, the log, the best score
//
// Everything is drawn TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

/// Where everything sits. The back button is the first 28 pt, the lives and the score the last 78 pt, and the petri
/// dishes share what is between evenly (7 at 572 pt, 9 at the full ~988 pt). For taps every dish owns its whole
/// column: the first reaches back to the back button, the last out to the bar's right end.
struct GermSmashLayout {
    static let height: CGFloat = 30
    static let backWidth: CGFloat = 28
    static let hudWidth: CGFloat = 78
    /// The agar's surface: critters come up out of it (and are cut off below it).
    static let agarY: CGFloat = 23

    let width: CGFloat
    let count: Int

    init(width: CGFloat, count: Int? = nil) {
        self.width = width
        self.count = max(1, count ?? GermSmashLayout.dishCount(for: width))
    }

    /// Seven dishes, or as many ~96 pt columns as fit, up to nine.
    static func dishCount(for width: CGFloat) -> Int {
        let room = width - backWidth - 4 - hudWidth
        return min(9, max(7, Int((room / 96).rounded())))
    }

    static func isBack(_ x: CGFloat) -> Bool { x < backWidth }

    var playLeft: CGFloat { Self.backWidth + 4 }
    var playRight: CGFloat { max(playLeft + CGFloat(count) * 24, width - Self.hudWidth) }
    var column: CGFloat { (playRight - playLeft) / CGFloat(count) }
    func center(_ i: Int) -> CGFloat { (playLeft + column * (CGFloat(i) + 0.5)).rounded() }
    /// Half a dish's width: wide and shallow, never wider than its column allows.
    var dishHalfWidth: CGFloat { min(22, (column * 0.34).rounded()) }

    /// "Don't smash the good guys!" goes BESIDE the dish that was tapped (right if it fits, else left), so the good
    /// guy's face stays in view. Nothing comes up in the dishes under it while it shows.
    static let messageWidth: CGFloat = 160
    func messageSpan(for d: Int) -> ClosedRange<CGFloat> {
        let c = center(d), w = Self.messageWidth
        if c + 12 + w <= playRight { return (c + 12)...(c + 12 + w) }
        return max(playLeft, c - 12 - w)...max(playLeft + 1, c - 12)
    }
    func dishes(under span: ClosedRange<CGFloat>) -> [Int] {
        (0..<count).filter { center($0) + dishHalfWidth > span.lowerBound && center($0) - dishHalfWidth < span.upperBound }
    }

    /// The dish a tap at `x` is for (nil: the back button).
    func dish(at x: CGFloat) -> Int? {
        guard !Self.isBack(x) else { return nil }
        return min(count - 1, max(0, Int(((x - playLeft) / column).rounded(.down))))
    }
}

// MARK: - The game

final class GermSmashEngine {

    enum Phase { case title, playing, over }
    enum Kind { case germ, good, sanitizer }
    /// What became of a critter. `live`: still in play (up, or in the moment after it hid when a late tap still counts).
    enum Fate { case live, smashed, wiped, escaped, hurt, spared, used, gone, cleared }

    struct Critter {
        let id: Int
        let kind: Kind
        let dish: Int
        let variant: Int          // germs: 0 = green blob, 1 = purple rod
        let born: Double
        let stay: Double          // seconds fully up
        let seed: Double          // so they do not all wiggle in step
        var fate: Fate = .live
        var resolvedAt = Double.infinity
        /// A germ wiped by the sanitizer: when the whoosh reached it (it dissolves then).
        var wipedAt = Double.infinity

        var up: Double { born + GermSmashEngine.rise }
        var down: Double { up + stay }
        var hidden: Double { down + GermSmashEngine.duck }
        /// A tap still counts until this long after it hid: the bar sends a tap on RELEASE, 50-150 ms after the finger
        /// landed, so a germ that was there when she touched must still be hers.
        var deadline: Double { hidden + GermSmashEngine.grace }
        func hittable(at t: Double) -> Bool { fate == .live && t >= born && t < deadline }
        /// No new critter in this dish before this (its splat, dissolve or wince has to finish first).
        var busyUntil: Double {
            switch fate {
            case .live: return .infinity
            case .wiped: return wipedAt + 0.45
            case .escaped, .spared, .gone: return resolvedAt + 0.25
            case .smashed, .hurt, .used, .cleared: return resolvedAt + 0.5
            }
        }
    }

    struct Popup {
        enum Kind { case points(Int, multiplier: Int), escaped, poof, whoosh }
        let kind: Kind
        let dish: Int
        let at: Double
    }

    /// What the view hears about (haptics, the log).
    enum Event: Equatable {
        case started
        case smashed(points: Int, multiplier: Int)
        case sanitized(wiped: Int, points: Int)
        case whiff
        case escaped
        case goodHit
        case lifeLost(left: Int)
        case gameOver(score: Int, newBest: Bool)
    }

    enum TapResult: Equatable { case ignored, started, smashed, goodHit, sanitized, whiff }

    // MARK: Tuning (tools/preview/game_germs.swift plays it to check these)

    static let startLives = 3
    static let rise = 0.14              // popping up
    static let duck = 0.18              // going back down
    static let grace = 0.22             // a late tap still counts (the tap arrives on release)
    static let comboWindow = 0.7        // a smash this soon after the last one raises the multiplier
    static let maxMultiplier = 5
    static let points = 10
    static let restartDelay = 0.8       // the game-over screen ignores taps this long (a frantic last tap is not a restart)
    static let firstDelay = 0.9         // the first germ, after the tap that started the game
    static let breather = 0.7           // no new germ this soon after a life is lost
    static let messageSeconds = 1.8
    static let waveSpeed: CGFloat = 900 // the sanitizer's whoosh, pt/s
    static let sanitizerGap = 15.0      // at most one sanitizer per this many seconds

    /// How long a germ stays up, `gt` seconds into a game: 1.6 s at first, 0.72 s in the end.
    static func stay(at gt: Double) -> Double { 0.72 + 0.88 * exp(-gt / 45) }
    /// The gap between germs: 1.2 s at first, 0.4 s in the end (randomised +-25%).
    static func interval(at gt: Double) -> Double { 0.40 + 0.80 * exp(-gt / 40) }
    /// How many may be up at once: one for the first 8 s, then 2, 3, 4, 5.
    static func maxLive(at gt: Double) -> Int { gt < 8 ? 1 : min(5, 2 + Int((gt - 8) / 20)) }

    // MARK: State

    private(set) var phase = Phase.title
    /// The engine's clock: whatever the view's clock says (seconds), as of the last advance.
    private(set) var now = 0.0
    /// The view's width. The number of dishes follows it on the title screen; a game keeps its dishes (re-spaced).
    var width: CGFloat { didSet { if phase == .title { dishCount = GermSmashLayout.dishCount(for: width) } } }
    private(set) var dishCount: Int
    var layout: GermSmashLayout { GermSmashLayout(width: width, count: dishCount) }

    private(set) var score = 0
    private(set) var best: Int
    /// The best before this game (the score turns gold once she beats it).
    private(set) var bestBefore: Int
    private(set) var lives = GermSmashEngine.startLives
    private(set) var streak = 0
    private(set) var lastSmashAt = -Double.infinity
    private(set) var smashCount = 0
    private(set) var startedAt = 0.0
    private(set) var overAt = 0.0
    private(set) var newBest = false
    private(set) var critters: [Critter] = []
    private(set) var popups: [Popup] = []
    /// When each heart was lost (index 0 = the leftmost).
    private(set) var heartLostAt = [Double](repeating: .infinity, count: GermSmashEngine.startLives)
    private(set) var message: (text: String, dish: Int, at: Double)?
    private(set) var nextSpawn = Double.infinity
    private var lastSanitizer = -Double.infinity
    private var nextID = 0

    /// Off: no germs come by themselves (tests place them with debugPlace).
    var autoSpawn = true
    var onBest: ((Int) -> Void)?
    var onEvent: ((Event) -> Void)?
    var random: () -> Double = { Double.random(in: 0..<1) }

    init(width: CGFloat, best: Int = 0) {
        self.width = width
        self.best = best
        bestBefore = best
        dishCount = GermSmashLayout.dishCount(for: width)
    }

    var gameTime: Double {
        switch phase {
        case .title: return 0
        case .playing: return now - startedAt
        case .over: return overAt - startedAt
        }
    }
    var multiplier: Int { min(Self.maxMultiplier, max(1, streak)) }
    /// A combo is on (x2 or more) and a quick next smash would carry it on.
    func comboAlive(at t: Double) -> Bool { streak >= 2 && t - lastSmashAt <= Self.comboWindow }
    var canRestart: Bool { phase == .over && now - overAt >= Self.restartDelay }
    var liveCount: Int { critters.reduce(0) { $0 + ($1.fate == .live ? 1 : 0) } }

    // MARK: Taps

    /// A tap at `x` (nil: the bar did not say where) at time `t`. The view handles the back button before this.
    @discardableResult
    func tap(x: CGFloat?, at t: Double) -> TapResult {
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
            guard let x, let d = layout.dish(at: x) else { return .ignored }
            if let i = critters.firstIndex(where: { $0.dish == d && $0.hittable(at: t) }) {
                switch critters[i].kind {
                case .germ:      smash(i, at: t); return .smashed
                case .good:      hurt(i, at: t); return .goodHit
                case .sanitizer: sanitize(i, at: t); return .sanitized
                }
            }
            // a second finger on a germ just smashed there is not a miss
            if critters.contains(where: { $0.dish == d && $0.fate == .smashed && t - $0.resolvedAt < 0.35 }) { return .ignored }
            whiff(d, at: t)
            return .whiff
        }
    }

    func start(at t: Double) {
        now = max(now, t)
        phase = .playing
        startedAt = now
        dishCount = GermSmashLayout.dishCount(for: width)
        score = 0; lives = Self.startLives; streak = 0; lastSmashAt = -.infinity; smashCount = 0
        newBest = false; bestBefore = best
        critters = []; popups = []; message = nil
        heartLostAt = [Double](repeating: .infinity, count: Self.startLives)
        nextSpawn = autoSpawn ? now + Self.firstDelay : .infinity
        lastSanitizer = now
        onEvent?(.started)
    }

    /// The bar went away: back to the title (a game in progress is abandoned, but a best score she earned is kept).
    func abandon() {
        if phase == .playing, score > best { best = score; onBest?(best) }
        phase = .title
        critters = []; popups = []; message = nil
        nextSpawn = .infinity
        dishCount = GermSmashLayout.dishCount(for: width)
    }

    // MARK: Time

    /// Runs the game up to `t`. Everything happens at its own moment (a germ escapes exactly at its deadline, the next
    /// one comes exactly when due), in order, so the result does not depend on how often this is called.
    func advance(to t: Double) {
        guard t > now else { return }
        while phase == .playing {
            var at = Double.infinity, who: Int?
            for (i, c) in critters.enumerated() where c.fate == .live && c.deadline < at { at = c.deadline; who = i }
            if nextSpawn < at { at = nextSpawn; who = nil }
            guard at <= t else { break }
            now = max(now, at)
            if let i = who { expire(i, at: at) } else { spawn(at: at) }
        }
        now = t
        critters.removeAll { $0.fate != .live && t - max($0.resolvedAt, $0.wipedAt.isFinite ? $0.wipedAt : $0.resolvedAt) > 1.0 }
        popups.removeAll { t - $0.at > 1.2 }
        if let m = message, t - m.at > Self.messageSeconds { message = nil }
    }

    private func dishFree(_ d: Int, at t: Double) -> Bool {
        // nothing comes up under the message, where it could not be seen
        if let m = message, t - m.at < Self.messageSeconds {
            let L = layout
            if L.dishes(under: L.messageSpan(for: m.dish)).contains(d) { return false }
        }
        return !critters.contains { $0.dish == d && t < $0.busyUntil }
    }

    private func spawn(at t: Double) {
        let gt = t - startedAt
        var free = (0..<dishCount).filter { dishFree($0, at: t) }
        let room = Self.maxLive(at: gt) - liveCount
        guard room > 0, !free.isEmpty else { nextSpawn = t + 0.12; return }
        // later on they come two or three at once
        var n = 1
        if gt > 30 && random() < 0.18 { n = 2 }
        if gt > 60 && random() < 0.10 { n = 3 }
        for _ in 0..<min(n, room, free.count) {
            let d = free.remove(at: min(free.count - 1, Int(random() * Double(free.count))))
            add(pickKind(gt: gt, at: t), dish: d, at: t)
        }
        nextSpawn = t + Self.interval(at: gt) * (0.75 + 0.5 * random())
    }

    private func pickKind(gt: Double, at t: Double) -> Kind {
        let up = critters.filter { $0.fate == .live }
        if t - lastSanitizer >= Self.sanitizerGap, up.contains(where: { $0.kind == .germ }),
           !up.contains(where: { $0.kind == .sanitizer }), random() < 0.10 {
            lastSanitizer = t
            return .sanitizer
        }
        if gt >= 5, !up.contains(where: { $0.kind == .good }), random() < 0.14 { return .good }
        return .germ
    }

    private func add(_ kind: Kind, dish: Int, at t: Double) {
        var stay = Self.stay(at: t - startedAt)
        switch kind {
        case .germ: break
        case .good: stay += 0.25                       // she has to see it to leave it alone
        case .sanitizer: stay = max(1.4, stay + 0.4)  // a gift: easy to catch
        }
        let variant = random() < 0.5 ? 0 : 1
        let jitter = 0.9 + 0.2 * random()
        let seed = random() * 100
        critters.append(Critter(id: nextID, kind: kind, dish: dish, variant: variant, born: t, stay: stay * jitter, seed: seed))
        nextID += 1
    }

    /// For tests: put a critter in a dish now (it starts rising this moment). nil: that dish is taken.
    @discardableResult
    func debugPlace(_ kind: Kind, dish: Int, variant: Int = 0, stay: Double? = nil) -> Int? {
        guard dish >= 0, dish < dishCount, !critters.contains(where: { $0.dish == dish && $0.fate == .live }) else { return nil }
        critters.append(Critter(id: nextID, kind: kind, dish: dish, variant: variant, born: now,
                                stay: stay ?? Self.stay(at: now - startedAt), seed: Double(nextID) * 7.3))
        nextID += 1
        return nextID - 1
    }

    // MARK: What happens

    private func combo(at t: Double) {
        streak = t - lastSmashAt <= Self.comboWindow ? streak + 1 : 1
        lastSmashAt = t
    }

    private func breakCombo() { streak = 0; lastSmashAt = -.infinity }

    private func smash(_ i: Int, at t: Double) {
        critters[i].fate = .smashed
        critters[i].resolvedAt = t
        combo(at: t)
        let m = multiplier, p = Self.points * m
        score += p
        smashCount += 1
        popups.append(Popup(kind: .points(p, multiplier: m), dish: critters[i].dish, at: t))
        onEvent?(.smashed(points: p, multiplier: m))
    }

    /// The sanitizer: every germ on the bar is wiped (each one scores, at the current multiplier) as the whoosh
    /// reaches it. The good bacterium is left alone.
    private func sanitize(_ i: Int, at t: Double) {
        critters[i].fate = .used
        critters[i].resolvedAt = t
        combo(at: t)
        let m = multiplier, L = layout, x0 = L.center(critters[i].dish)
        var n = 0
        for j in critters.indices where critters[j].fate == .live && critters[j].kind == .germ {
            let arrive = t + Double(abs(L.center(critters[j].dish) - x0) / Self.waveSpeed)
            critters[j].fate = .wiped
            critters[j].resolvedAt = t
            critters[j].wipedAt = arrive
            popups.append(Popup(kind: .points(Self.points * m, multiplier: m), dish: critters[j].dish, at: arrive))
            n += 1
        }
        score += Self.points * m * n
        smashCount += n
        popups.append(Popup(kind: .whoosh, dish: critters[i].dish, at: t))
        nextSpawn = max(nextSpawn, t + 0.6)
        onEvent?(.sanitized(wiped: n, points: Self.points * m * n))
    }

    private func hurt(_ i: Int, at t: Double) {
        critters[i].fate = .hurt
        critters[i].resolvedAt = t
        breakCombo()
        message = ("Don't smash the good guys!", critters[i].dish, t)
        onEvent?(.goodHit)
        loseLife(at: t)
    }

    private func whiff(_ d: Int, at t: Double) {
        breakCombo()
        popups.append(Popup(kind: .poof, dish: d, at: t))
        onEvent?(.whiff)
    }

    private func expire(_ i: Int, at t: Double) {
        critters[i].resolvedAt = t
        switch critters[i].kind {
        case .germ:
            critters[i].fate = .escaped
            breakCombo()
            popups.append(Popup(kind: .escaped, dish: critters[i].dish, at: t))
            onEvent?(.escaped)
            loseLife(at: t)
        case .good:
            critters[i].fate = .spared
        case .sanitizer:
            critters[i].fate = .gone
        }
    }

    private func loseLife(at t: Double) {
        guard lives > 0 else { return }
        lives -= 1
        heartLostAt[lives] = t
        nextSpawn = max(nextSpawn, t + Self.breather)
        onEvent?(.lifeLost(left: lives))
        if lives == 0 { gameOver(at: t) }
    }

    private func gameOver(at t: Double) {
        phase = .over
        overAt = t
        for i in critters.indices where critters[i].fate == .live {
            critters[i].fate = .cleared
            critters[i].resolvedAt = t
        }
        message = nil
        nextSpawn = .infinity
        newBest = score > best
        if newBest { best = score; onBest?(best) }
        onEvent?(.gameOver(score: score, newBest: newBest))
    }
}

// MARK: - The drawing

enum GermSmashArt {

    // the club's deep purple wall (the disco's) and a lab bench
    static let wallTop    = NSColor(srgbRed: 0.05, green: 0.01, blue: 0.10, alpha: 1)
    static let wallBottom = NSColor(srgbRed: 0.13, green: 0.03, blue: 0.20, alpha: 1)
    static let benchTop   = NSColor(srgbRed: 0.20, green: 0.08, blue: 0.29, alpha: 1)
    static let benchLow   = NSColor(srgbRed: 0.09, green: 0.02, blue: 0.14, alpha: 1)
    static let agarBack   = NSColor(srgbRed: 1.00, green: 0.87, blue: 0.55, alpha: 1)
    static let agarFront  = NSColor(srgbRed: 0.93, green: 0.64, blue: 0.30, alpha: 1)
    static let ink        = NSColor(srgbRed: 0.16, green: 0.04, blue: 0.13, alpha: 1)
    static let gold       = NSColor(srgbRed: 1.00, green: 0.86, blue: 0.35, alpha: 1)
    static let heartRed   = NSColor(srgbRed: 1.00, green: 0.30, blue: 0.43, alpha: 1)
    static let foam       = NSColor(srgbRed: 0.55, green: 0.92, blue: 1.00, alpha: 1)

    struct Look { let top: NSColor; let bottom: NSColor; let edge: NSColor; let hair: NSColor; let spot: NSColor }
    static let green = Look(top: NSColor(srgbRed: 0.62, green: 0.95, blue: 0.40, alpha: 1),
                            bottom: NSColor(srgbRed: 0.28, green: 0.70, blue: 0.24, alpha: 1),
                            edge: NSColor(srgbRed: 0.07, green: 0.30, blue: 0.10, alpha: 1),
                            hair: NSColor(srgbRed: 0.50, green: 0.88, blue: 0.36, alpha: 1),
                            spot: NSColor(srgbRed: 0.80, green: 1.00, blue: 0.62, alpha: 0.9))
    static let purple = Look(top: NSColor(srgbRed: 0.80, green: 0.56, blue: 1.00, alpha: 1),
                             bottom: NSColor(srgbRed: 0.50, green: 0.27, blue: 0.86, alpha: 1),
                             edge: NSColor(srgbRed: 0.20, green: 0.06, blue: 0.38, alpha: 1),
                             hair: NSColor(srgbRed: 0.72, green: 0.52, blue: 1.00, alpha: 1),
                             spot: NSColor(srgbRed: 0.90, green: 0.78, blue: 1.00, alpha: 0.9))
    static let pink = Look(top: NSColor(srgbRed: 1.00, green: 0.76, blue: 0.86, alpha: 1),
                           bottom: NSColor(srgbRed: 0.97, green: 0.48, blue: 0.68, alpha: 1),
                           edge: NSColor(srgbRed: 0.58, green: 0.14, blue: 0.36, alpha: 1),
                           hair: NSColor(srgbRed: 1.00, green: 0.70, blue: 0.82, alpha: 1),
                           spot: NSColor(srgbRed: 1.00, green: 0.88, blue: 0.93, alpha: 0.9))
    static func look(_ c: GermSmashEngine.Critter) -> Look { c.kind == .good ? pink : (c.variant == 0 ? green : purple) }

    private static let space = CGColorSpaceCreateDeviceRGB()
    private static func gradient(_ a: NSColor, _ b: NSColor) -> CGGradient {
        CGGradient(colorsSpace: space, colors: [a.cgColor, b.cgColor] as CFArray, locations: [0, 1])!
    }
    private static let wallGradient = gradient(wallTop, wallBottom)
    private static let benchGradient = gradient(benchTop, benchLow)
    private static let agarGradient = gradient(agarBack, agarFront)
    private static let greenGradient = gradient(green.top, green.bottom)
    private static let purpleGradient = gradient(purple.top, purple.bottom)
    private static let pinkGradient = gradient(pink.top, pink.bottom)
    private static let gelGradient = gradient(NSColor(srgbRed: 0.62, green: 0.93, blue: 1.00, alpha: 0.96),
                                              NSColor(srgbRed: 0.22, green: 0.62, blue: 0.95, alpha: 0.96))
    private static let glowGradient = gradient(NSColor(srgbRed: 0.45, green: 0.90, blue: 1.0, alpha: 0.55),
                                               NSColor(srgbRed: 0.45, green: 0.90, blue: 1.0, alpha: 0))

    private static func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard let d = base.fontDescriptor.withDesign(.rounded) else { return base }
        return NSFont(descriptor: d, size: size) ?? base
    }
    static let titleFont = rounded(13, .bold)
    static let legendFont = rounded(9.5, .semibold)
    static let popFont = rounded(10.5, .heavy)
    static let tagFont = rounded(7.5, .heavy)
    static let messageFont = rounded(9.5, .bold)
    static let bigFont = rounded(13.5, .heavy)
    static let smallFont = rounded(9, .semibold)
    static let scoreFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .heavy)
    static let bestLabelFont = NSFont.systemFont(ofSize: 7, weight: .bold)

    static func smooth(_ x: Double) -> CGFloat { let u = CGFloat(min(max(x, 0), 1)); return u * u * (3 - 2 * u) }
    static func backOut(_ x: CGFloat) -> CGFloat { let u = min(max(x, 0), 1) - 1; return 1 + u * u * (2.7 * u + 1.7) }
    /// Cheap deterministic noise, 0 ..< 1.
    static func hash(_ a: Int, _ b: Int, _ c: Int = 0) -> CGFloat {
        var h = UInt32(truncatingIfNeeded: a &* 73856093 ^ b &* 19349663 ^ c &* 83492791)
        h ^= h >> 13; h = h &* 0x5bd1e995; h ^= h >> 15
        return CGFloat(h % 1000) / 1000
    }
    static func score(_ n: Int) -> String { String(format: "%04d", n) }

    // MARK: The whole bar

    /// `backing`: the window's backing scale, if the view is in one (a cached image is never finer than it needs, nor
    /// coarser than the screen).
    static func draw(_ e: GermSmashEngine, in b: NSRect, backing: CGFloat = 0) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let t = e.now
        let L = GermSmashLayout(width: b.width, count: e.dishCount)
        g.saveGState()
        g.translateBy(x: b.minX, y: b.minY)
        g.clip(to: CGRect(x: 0, y: 0, width: b.width, height: b.height))
        switch e.phase {
        case .title:
            drawRoom(L, height: b.height)
            drawTitle(e, L)
        case .playing:
            drawBackdrop(L, height: b.height, dishAlpha: 1, still: true, backing: backing)
            drawField(e, L, t: t)
            drawHUD(e, L, t: t)
        case .over:
            let dim = 1 - 0.85 * smooth((t - e.overAt) / 0.35)
            drawBackdrop(L, height: b.height, dishAlpha: dim, still: t - e.overAt >= 0.35, backing: backing)
            drawField(e, L, t: t)
            drawOver(e, L, t: t)
        }
        drawBack()
        g.restoreGState()
    }

    // MARK: The backdrop, drawn once

    /// The room and its dishes, pre-drawn: the image, what it shows, and its pixels per point.
    struct Backdrop {
        let width: CGFloat, height: CGFloat, count: Int, dishAlpha: CGFloat, scale: CGFloat
        let image: CGImage
        var pointSize: CGSize { CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale) }
    }

    /// The wall, the bench and the dishes hold still while a game is played (and once the game-over screen has dimmed
    /// them), so they are drawn once into an image that is put down every frame: drawn afresh they were 1.3 ms of a
    /// 1.7 ms frame at 2x, and the clock runs at 60 fps. Newest last; the playing one and the dim one both stay.
    private(set) static var backdrops: [Backdrop] = []
    /// How often a backdrop has been drawn into an image (the harness checks it is not every frame).
    private(set) static var backdropRenders = 0
    /// Off: drawn afresh every frame (the harness compares the two pictures).
    static var cachesBackdrop = true

    /// Pixels per point for an image cached for this context: NEVER under 2 (the bar is a 2x display, and the context
    /// it draws through can report 1x: v1.41.1's Two Cities cached at the 1x it was told and came out pixelated), nor
    /// under the window's backing scale or what the context reports (its CTM or its device transform).
    static func cacheScale(_ g: CGContext, backing: CGFloat) -> CGFloat {
        let d = g.userSpaceToDeviceSpaceTransform, c = g.ctm
        let reported = max(hypot(d.a, d.b), hypot(d.c, d.d), hypot(c.a, c.b), hypot(c.c, c.d))
        return max(2, (max(backing, reported) - 0.01).rounded(.up))
    }

    /// The room and its dishes (at `dishAlpha`): from the image while they hold still, drawn afresh while they fade.
    static func drawBackdrop(_ L: GermSmashLayout, height h: CGFloat, dishAlpha a: CGFloat, still: Bool, backing: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        if cachesBackdrop, still, let b = backdrop(L, height: h, dishAlpha: a, scale: cacheScale(g, backing: backing), like: g) {
            // put down at its point size, its top row at y = 0 (an image in this top-down space is flipped about its rect)
            let r = CGRect(origin: .zero, size: b.pointSize)
            g.saveGState()
            g.interpolationQuality = .high
            g.translateBy(x: 0, y: r.height); g.scaleBy(x: 1, y: -1)
            g.draw(b.image, in: r)
            g.restoreGState()
            return
        }
        drawRoom(L, height: h)
        drawDishes(L, alpha: a)
    }

    /// The backdrop for this layout at `scale` pixels per point, drawn now if it is not cached yet. nil: a scale over
    /// 4 (a magnified drawing: drawn afresh rather than stretch an image), or no bitmap could be made.
    static func backdrop(_ L: GermSmashLayout, height h: CGFloat, dishAlpha a: CGFloat, scale s: CGFloat, like g: CGContext? = nil) -> Backdrop? {
        guard s >= 2, s <= 4 else { return nil }
        if let b = backdrops.last(where: { $0.width == L.width && $0.height == h && $0.count == L.count && $0.dishAlpha == a && $0.scale == s }) {
            return b
        }
        // the colour space of the drawing it stands in for, so the colours come out exactly the same (sRGB, the colours'
        // own, when that one says nothing or will not do)
        let pw = Int((L.width * s).rounded(.up)), ph = Int((h * s).rounded(.up))
        func bitmap(_ space: CGColorSpace) -> CGContext? {
            CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
        let wanted = g?.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
        guard pw > 0, ph > 0, let ctx = wanted.flatMap(bitmap) ?? CGColorSpace(name: CGColorSpace.sRGB).flatMap(bitmap) else { return nil }
        ctx.scaleBy(x: s, y: s)
        ctx.translateBy(x: 0, y: CGFloat(ph) / s); ctx.scaleBy(x: 1, y: -1)        // top-down, like the bar
        ctx.clip(to: CGRect(x: 0, y: 0, width: L.width, height: h))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        drawRoom(L, height: h)
        drawDishes(L, alpha: a)
        NSGraphicsContext.restoreGraphicsState()
        guard let img = ctx.makeImage() else { return nil }
        backdropRenders += 1
        let b = Backdrop(width: L.width, height: h, count: L.count, dishAlpha: a, scale: s, image: img)
        backdrops.append(b)
        if backdrops.count > 4 { backdrops.removeFirst() }
        return b
    }

    /// The wall and the bench the dishes stand on.
    static func drawRoom(_ L: GermSmashLayout, height h: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let bench: CGFloat = 20.5
        g.drawLinearGradient(wallGradient, start: .zero, end: CGPoint(x: 0, y: bench), options: [.drawsAfterEndLocation])
        g.saveGState()
        g.clip(to: CGRect(x: 0, y: bench, width: L.width, height: h - bench))
        g.drawLinearGradient(benchGradient, start: CGPoint(x: 0, y: bench), end: CGPoint(x: 0, y: h), options: [])
        g.restoreGState()
        NSColor.white.withAlphaComponent(0.13).setFill()
        NSRect(x: 0, y: bench, width: L.width, height: 0.6).fill()
    }

    // MARK: Dishes

    static func drawDishes(_ L: GermSmashLayout, alpha: CGFloat) {
        for i in 0..<L.count { drawDish(cx: L.center(i), rx: L.dishHalfWidth, index: i, alpha: alpha) }
    }

    /// A glass petri dish of amber agar, seen a little from above. Critters are drawn after it, cut off at the agar's
    /// surface, so they come up out of it, in front of the rim's far side and behind its near side.
    static func drawDish(cx: CGFloat, rx: CGFloat, index: Int, alpha a: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let ys = GermSmashLayout.agarY, ry: CGFloat = 2.3, depth: CGFloat = 2.8, yb = ys + depth
        let k: CGFloat = 0.5523
        // shadow on the bench
        NSColor.black.withAlphaComponent(0.38 * a).setFill()
        NSBezierPath(ovalIn: NSRect(x: cx - rx - 1.5, y: yb - ry + 1.4, width: 2 * rx + 3, height: 2 * ry + 0.8)).fill()
        // the near wall: between the near half of the rim and the near half of the base
        let wall = NSBezierPath()
        wall.move(to: NSPoint(x: cx - rx, y: ys))
        wall.line(to: NSPoint(x: cx - rx, y: yb))
        wall.curve(to: NSPoint(x: cx, y: yb + ry), controlPoint1: NSPoint(x: cx - rx, y: yb + ry * k), controlPoint2: NSPoint(x: cx - rx * k, y: yb + ry))
        wall.curve(to: NSPoint(x: cx + rx, y: yb), controlPoint1: NSPoint(x: cx + rx * k, y: yb + ry), controlPoint2: NSPoint(x: cx + rx, y: yb + ry * k))
        wall.line(to: NSPoint(x: cx + rx, y: ys))
        wall.curve(to: NSPoint(x: cx, y: ys + ry), controlPoint1: NSPoint(x: cx + rx, y: ys + ry * k), controlPoint2: NSPoint(x: cx + rx * k, y: ys + ry))
        wall.curve(to: NSPoint(x: cx - rx, y: ys), controlPoint1: NSPoint(x: cx - rx * k, y: ys + ry), controlPoint2: NSPoint(x: cx - rx, y: ys + ry * k))
        wall.close()
        agarFront.withAlphaComponent(0.62 * a).setFill(); wall.fill()
        NSColor.white.withAlphaComponent(0.10 * a).setFill(); wall.fill()
        // the agar's surface
        let surface = NSBezierPath(ovalIn: NSRect(x: cx - rx + 0.9, y: ys - ry + 0.5, width: 2 * rx - 1.8, height: 2 * ry - 1.0))
        g.saveGState()
        g.setAlpha(a)
        surface.addClip()
        g.drawLinearGradient(agarGradient, start: CGPoint(x: 0, y: ys - ry), end: CGPoint(x: 0, y: ys + ry), options: [])
        g.restoreGState()
        // a few colonies already growing on it
        NSColor.white.withAlphaComponent(0.42 * a).setFill()
        for j in 0..<3 {
            let px = cx + (hash(index, j, 1) - 0.5) * (rx * 1.3), py = ys + (hash(index, j, 2) - 0.5) * ry * 0.8
            let r = 0.45 + 0.4 * hash(index, j, 3)
            NSBezierPath(ovalIn: NSRect(x: px - r, y: py - r * 0.6, width: 2 * r, height: 1.2 * r)).fill()
        }
        // glass: the rim, the base's edge, the sides and a glint
        let rim = NSBezierPath(ovalIn: NSRect(x: cx - rx, y: ys - ry, width: 2 * rx, height: 2 * ry))
        NSColor.white.withAlphaComponent(0.62 * a).setStroke(); rim.lineWidth = 0.75; rim.stroke()
        let base = NSBezierPath()
        base.move(to: NSPoint(x: cx - rx, y: yb))
        base.curve(to: NSPoint(x: cx, y: yb + ry), controlPoint1: NSPoint(x: cx - rx, y: yb + ry * k), controlPoint2: NSPoint(x: cx - rx * k, y: yb + ry))
        base.curve(to: NSPoint(x: cx + rx, y: yb), controlPoint1: NSPoint(x: cx + rx * k, y: yb + ry), controlPoint2: NSPoint(x: cx + rx, y: yb + ry * k))
        base.move(to: NSPoint(x: cx - rx, y: ys)); base.line(to: NSPoint(x: cx - rx, y: yb))
        base.move(to: NSPoint(x: cx + rx, y: ys)); base.line(to: NSPoint(x: cx + rx, y: yb))
        NSColor.white.withAlphaComponent(0.34 * a).setStroke(); base.lineWidth = 0.6; base.stroke()
        NSColor.white.withAlphaComponent(0.55 * a).setFill()
        NSBezierPath(roundedRect: NSRect(x: cx - rx + 2.6, y: ys + 1.2, width: 3.4, height: 0.9), xRadius: 0.45, yRadius: 0.45).fill()
    }

    // MARK: The field: critters, splats, popups, the message

    static func drawField(_ e: GermSmashEngine, _ L: GermSmashLayout, t: Double) {
        // goo left on the agar by a smash, under everything
        for c in e.critters where c.fate == .smashed { drawPuddle(c, x: L.center(c.dish), t: t) }
        for c in e.critters { drawCritter(c, x: L.center(c.dish), t: t) }
        for c in e.critters where c.fate == .smashed { drawSplat(c, x: L.center(c.dish), t: t) }
        for c in e.critters where c.fate == .wiped && t >= c.wipedAt { drawBubbles(c, x: L.center(c.dish), t: t) }
        for p in e.popups where p.kind.isWhoosh { drawWhoosh(p, L, t: t) }
        for p in e.popups where !p.kind.isWhoosh { drawPopup(p, x: L.center(p.dish), t: t) }
        if let m = e.message { drawMessage(m.text, dish: m.dish, L, age: t - m.at) }
    }

    /// How far out of the agar a critter is at `t`, from its own timeline: 0 hidden ... 1 up (a little over 1 as it pops).
    static func emergence(_ c: GermSmashEngine.Critter, _ t: Double) -> CGFloat {
        if t < c.born { return 0 }
        if t < c.up { return backOut(CGFloat((t - c.born) / GermSmashEngine.rise)) }
        if t < c.down { return 1 }
        if t < c.hidden { return 1 - smooth((t - c.down) / GermSmashEngine.duck) }
        return 0
    }

    /// The critter's full height (body, hair, halo), for how far down it hides.
    static func height(_ c: GermSmashEngine.Critter) -> CGFloat {
        switch c.kind {
        case .germ: return c.variant == 0 ? 18.5 : 20.5
        case .good: return 19
        case .sanitizer: return 16.5
        }
    }

    enum Face { case normal, smashed, hurt }

    static func drawCritter(_ c: GermSmashEngine.Critter, x: CGFloat, t: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let r = c.resolvedAt
        var e = emergence(c, t)
        var sx: CGFloat = 1, sy: CGFloat = 1, alpha: CGFloat = 1, shake: CGFloat = 0, press: CGFloat = 0
        var face = Face.normal
        var tint: CGFloat = 0
        switch c.fate {
        case .live, .escaped, .spared, .gone:
            break
        case .smashed:
            let a = t - r
            guard a < 0.42 else { return }
            e = emergence(c, r)
            let k = smooth(a / 0.07)
            sx = 1 + 0.55 * k; sy = 1 - 0.7 * k
            alpha = 1 - smooth((a - 0.14) / 0.26)
            face = .smashed
        case .wiped:
            e = emergence(c, min(t, c.wipedAt))
            if t >= c.wipedAt {
                let a = t - c.wipedAt
                guard a < 0.36 else { return }
                let k = smooth(a / 0.36)
                sx = 1 - 0.45 * k; sy = sx
                alpha = 1 - k
                tint = min(1, CGFloat(a / 0.12))
                face = .smashed
            }
        case .hurt:
            let a = t - r
            guard a < 0.62 else { return }
            face = .hurt
            shake = a < 0.32 ? CGFloat(sin(a * 70)) * 1.0 * (1 - CGFloat(a / 0.32)) : 0
            e = emergence(c, r) * (a < 0.36 ? 1 : 1 - smooth((a - 0.36) / 0.24))
        case .used:
            let a = t - r
            guard a < 0.5 else { return }
            press = a < 0.1 ? smooth(a / 0.05) : 1 - smooth((a - 0.1) / 0.1)
            e = emergence(c, r) * (a < 0.26 ? 1 : 1 - smooth((a - 0.26) / 0.22))
        case .cleared:
            let a = t - r
            guard a < 0.26 else { return }
            e = emergence(c, r) * (1 - smooth(a / 0.24))
        }
        guard e > 0.001 else { return }
        let h = height(c)
        var baseY = GermSmashLayout.agarY + 1.2 + (1 - e) * (h + 2)
        let idle = c.fate == .live && t >= c.up && t < c.down
        if idle { baseY += 0.35 * CGFloat(sin(t * 5.5 + c.seed)) }
        let breathe: CGFloat = idle ? 0.03 * CGFloat(sin(t * 4.2 + c.seed * 1.7)) : 0

        g.saveGState()
        g.clip(to: CGRect(x: x - 40, y: -20, width: 80, height: GermSmashLayout.agarY + 20))   // out of the agar
        g.translateBy(x: x + shake, y: baseY)
        g.scaleBy(x: sx * (1 - breathe), y: sy * (1 + breathe))
        if alpha < 0.999 { g.setAlpha(max(0, alpha)); g.beginTransparencyLayer(auxiliaryInfo: nil) }
        let wiggle = CGFloat(t * 9 + c.seed)
        switch c.kind {
        case .germ:
            if c.variant == 0 { drawBlob(face: face, wiggle: wiggle, seed: c.seed) } else { drawRod(face: face, wiggle: wiggle) }
        case .good:
            drawGood(face: face, t: t, seed: c.seed)
        case .sanitizer:
            drawBottle(t: t, press: press, live: c.fate == .live)
        }
        if tint > 0 {          // the sanitizer's foam washing over it
            foam.withAlphaComponent(0.55 * tint).setFill()
            NSBezierPath(ovalIn: NSRect(x: -8.5, y: -17, width: 17, height: 17)).fill()
        }
        if alpha < 0.999 { g.endTransparencyLayer() }
        g.restoreGState()
    }

    /// A wiggly hair: from `p`, `length` along `angle`, waving.
    private static func flagellum(_ p: CGPoint, angle: CGFloat, length: CGFloat, phase: CGFloat, color: NSColor, width: CGFloat = 1.0) {
        let dir = CGPoint(x: cos(angle), y: sin(angle)), perp = CGPoint(x: -dir.y, y: dir.x)
        let path = NSBezierPath()
        let n = 8
        for i in 0...n {
            let s = CGFloat(i) / CGFloat(n)
            let w = sin(s * 2 * .pi * 1.15 - phase) * 0.9 * s
            let q = CGPoint(x: p.x + dir.x * length * s + perp.x * w, y: p.y + dir.y * length * s + perp.y * w)
            if i == 0 { path.move(to: q) } else { path.line(to: q) }
        }
        path.lineWidth = width; path.lineCapStyle = .round; path.lineJoinStyle = .round
        color.setStroke(); path.stroke()
    }

    private static func fill(_ path: NSBezierPath, _ grad: CGGradient, top: CGFloat, bottom: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        path.addClip()
        g.drawLinearGradient(grad, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom), options: [])
        g.restoreGState()
    }

    /// The green germ: a lumpy blob with hairs all round. Local space: feet at (0, 0), up is -y.
    static func drawBlob(face: Face, wiggle: CGFloat, seed: Double) {
        let R: CGFloat = 6.9, c = CGPoint(x: 0, y: -7.0)
        let L = green
        for (i, deg) in [-162.0, -124.0, -90.0, -56.0, -18.0].enumerated() {
            let a = CGFloat(deg) * .pi / 180
            flagellum(CGPoint(x: c.x + cos(a) * (R - 0.8), y: c.y + sin(a) * (R - 0.8)), angle: a, length: i == 2 ? 3.6 : 4.6,
                      phase: wiggle + CGFloat(i) * 1.3, color: L.hair, width: 1.05)
        }
        let body = NSBezierPath()
        let n = 40
        for i in 0..<n {
            let a = CGFloat(i) / CGFloat(n) * 2 * .pi
            let rr = R + 0.42 * sin(8 * a + CGFloat(seed))
            let q = CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr)
            if i == 0 { body.move(to: q) } else { body.line(to: q) }
        }
        body.close()
        fill(body, greenGradient, top: c.y - R, bottom: c.y + R)
        L.edge.setStroke(); body.lineWidth = 0.8; body.lineJoinStyle = .round; body.stroke()
        L.spot.setFill()
        for (dx, dy, r) in [(-4.0, -1.6, 0.85), (4.3, 1.8, 1.05), (-2.6, 4.0, 0.7), (3.4, -3.9, 0.6)] as [(CGFloat, CGFloat, CGFloat)] {
            NSBezierPath(ovalIn: NSRect(x: c.x + dx - r, y: c.y + dy - r, width: 2 * r, height: 2 * r)).fill()
        }
        NSColor.white.withAlphaComponent(0.5).setFill()
        NSBezierPath(ovalIn: NSRect(x: c.x - 4.6, y: c.y - 5.0, width: 2.6, height: 1.4)).fill()
        drawBadFace(face, at: CGPoint(x: c.x, y: c.y - 0.2))
    }

    /// The purple germ: a rod (a bacillus) standing up, hairs at the top and sides.
    static func drawRod(face: Face, wiggle: CGFloat) {
        let w: CGFloat = 11.6, h: CGFloat = 16.6
        let L = purple
        let hairs: [(CGPoint, CGFloat)] = [(CGPoint(x: -5.4, y: -10.5), -168), (CGPoint(x: 5.4, y: -10.5), -12),
                                           (CGPoint(x: -3.0, y: -16.0), -118), (CGPoint(x: 3.0, y: -16.0), -62),
                                           (CGPoint(x: -5.2, y: -5.0), 172)]
        for (i, (p, deg)) in hairs.enumerated() {
            flagellum(p, angle: deg * .pi / 180, length: i == 4 ? 3.4 : 4.4, phase: wiggle + CGFloat(i) * 1.1, color: L.hair, width: 1.05)
        }
        let body = NSBezierPath(roundedRect: NSRect(x: -w / 2, y: -h, width: w, height: h), xRadius: w / 2, yRadius: w / 2)
        fill(body, purpleGradient, top: -h, bottom: 0)
        L.edge.setStroke(); body.lineWidth = 0.8; body.stroke()
        NSColor.white.withAlphaComponent(0.42).setFill()
        NSBezierPath(roundedRect: NSRect(x: -4.3, y: -14.2, width: 1.3, height: 6.5), xRadius: 0.65, yRadius: 0.65).fill()
        L.spot.setFill()
        for (dx, dy, r) in [(3.2, -3.0, 0.8), (-2.4, -2.4, 0.6), (3.6, -13.4, 0.55)] as [(CGFloat, CGFloat, CGFloat)] {
            NSBezierPath(ovalIn: NSRect(x: dx - r, y: dy - r, width: 2 * r, height: 2 * r)).fill()
        }
        drawBadFace(face, at: CGPoint(x: 0, y: -8.6))
    }

    /// Mischief: wide eyes under cross brows, and a grin with one fang.
    static func drawBadFace(_ face: Face, at c: CGPoint) {
        let ex: CGFloat = 2.5, ey = c.y - 1.3
        switch face {
        case .normal:
            for s in [-1.0, 1.0] as [CGFloat] {
                NSColor.white.setFill()
                NSBezierPath(ovalIn: NSRect(x: c.x + s * ex - 1.3, y: ey - 1.5, width: 2.6, height: 3.0)).fill()
                ink.setFill()
                NSBezierPath(ovalIn: NSRect(x: c.x + s * ex - s * 0.35 - 0.8, y: ey - 0.5, width: 1.6, height: 1.7)).fill()
                let brow = NSBezierPath()
                brow.move(to: NSPoint(x: c.x + s * 4.1, y: ey - 3.0))
                brow.line(to: NSPoint(x: c.x + s * 1.0, y: ey - 1.9))
                brow.lineWidth = 0.95; brow.lineCapStyle = .round
                ink.setStroke(); brow.stroke()
            }
            let m = NSBezierPath()
            let my = c.y + 1.9
            m.move(to: NSPoint(x: c.x - 2.8, y: my))
            m.curve(to: NSPoint(x: c.x + 2.8, y: my), controlPoint1: NSPoint(x: c.x - 1.8, y: my + 3.0), controlPoint2: NSPoint(x: c.x + 1.8, y: my + 3.0))
            m.close()
            ink.setFill(); m.fill()
            NSColor.white.setFill()
            let fang = NSBezierPath()
            fang.move(to: NSPoint(x: c.x - 1.5, y: my)); fang.line(to: NSPoint(x: c.x - 0.3, y: my)); fang.line(to: NSPoint(x: c.x - 0.9, y: my + 1.2))
            fang.close(); fang.fill()
        case .smashed, .hurt:
            ink.setStroke()
            for s in [-1.0, 1.0] as [CGFloat] {
                let x = NSBezierPath(), cx = c.x + s * ex
                x.move(to: NSPoint(x: cx - 1.1, y: ey - 1.1)); x.line(to: NSPoint(x: cx + 1.1, y: ey + 1.1))
                x.move(to: NSPoint(x: cx - 1.1, y: ey + 1.1)); x.line(to: NSPoint(x: cx + 1.1, y: ey - 1.1))
                x.lineWidth = 0.9; x.lineCapStyle = .round; x.stroke()
            }
            let m = NSBezierPath()
            m.move(to: NSPoint(x: c.x - 2.2, y: c.y + 2.6))
            m.curve(to: NSPoint(x: c.x + 2.2, y: c.y + 2.6), controlPoint1: NSPoint(x: c.x - 0.8, y: c.y + 1.4), controlPoint2: NSPoint(x: c.x + 0.8, y: c.y + 3.8))
            m.lineWidth = 0.9; m.lineCapStyle = .round; m.stroke()
        }
    }

    /// The good bacterium: a round pink probiotic with a sweet smile, rosy cheeks and a halo.
    static func drawGood(face: Face, t: Double, seed: Double) {
        let w: CGFloat = 15, h: CGFloat = 13.6, c = CGPoint(x: 0, y: -h / 2)
        let L = pink
        // soft little cilia all round
        L.hair.setStroke()
        for i in 0..<9 {
            let a = CGFloat(-170 + Double(i) * 20) * .pi / 180
            let p0 = CGPoint(x: c.x + cos(a) * (w / 2 - 0.3), y: c.y + sin(a) * (h / 2 - 0.3))
            let p1 = CGPoint(x: c.x + cos(a) * (w / 2 + 1.3), y: c.y + sin(a) * (h / 2 + 1.3))
            let s = NSBezierPath(); s.move(to: p0); s.line(to: p1); s.lineWidth = 0.9; s.lineCapStyle = .round; s.stroke()
        }
        let body = NSBezierPath(ovalIn: NSRect(x: -w / 2, y: -h, width: w, height: h))
        fill(body, pinkGradient, top: -h, bottom: 0)
        L.edge.setStroke(); body.lineWidth = 0.8; body.stroke()
        NSColor.white.withAlphaComponent(0.6).setFill()
        NSBezierPath(ovalIn: NSRect(x: -5.2, y: -11.6, width: 2.8, height: 1.5)).fill()
        // the halo
        let tilt: CGFloat = face == .hurt ? 0.35 : 0
        let hy = -h - 2.4 + 0.35 * CGFloat(sin(t * 3 + seed))
        if let g = NSGraphicsContext.current?.cgContext {
            g.saveGState()
            g.translateBy(x: 0, y: hy); g.rotate(by: tilt)
            let halo = NSBezierPath(ovalIn: NSRect(x: -4.4, y: -1.25, width: 8.8, height: 2.5))
            gold.withAlphaComponent(0.35).setStroke(); halo.lineWidth = 2.4; halo.stroke()
            gold.setStroke(); halo.lineWidth = 1.05; halo.stroke()
            g.restoreGState()
        }
        let ey = c.y - 0.6
        switch face {
        case .normal, .smashed:
            for s in [-1.0, 1.0] as [CGFloat] {
                ink.setFill()
                NSBezierPath(ovalIn: NSRect(x: s * 2.7 - 1.0, y: ey - 1.25, width: 2.0, height: 2.5)).fill()
                NSColor.white.setFill()
                NSBezierPath(ovalIn: NSRect(x: s * 2.7 - 0.15, y: ey - 1.0, width: 0.9, height: 0.9)).fill()
            }
            let m = NSBezierPath()
            m.move(to: NSPoint(x: -2.0, y: c.y + 1.7))
            m.curve(to: NSPoint(x: 2.0, y: c.y + 1.7), controlPoint1: NSPoint(x: -1.1, y: c.y + 3.5), controlPoint2: NSPoint(x: 1.1, y: c.y + 3.5))
            m.lineWidth = 0.95; m.lineCapStyle = .round
            ink.setStroke(); m.stroke()
        case .hurt:
            ink.setStroke()
            for s in [-1.0, 1.0] as [CGFloat] {
                let a = NSBezierPath(), cx = s * 2.7
                a.move(to: NSPoint(x: cx + s * 1.1, y: ey - 1.1)); a.line(to: NSPoint(x: cx - s * 0.9, y: ey)); a.line(to: NSPoint(x: cx + s * 1.1, y: ey + 1.1))
                a.lineWidth = 0.9; a.lineCapStyle = .round; a.lineJoinStyle = .round; a.stroke()
            }
            ink.setFill()
            NSBezierPath(ovalIn: NSRect(x: -1.0, y: c.y + 1.4, width: 2.0, height: 2.0)).fill()
        }
        NSColor(srgbRed: 1, green: 0.42, blue: 0.6, alpha: 0.65).setFill()
        for s in [-1.0, 1.0] as [CGFloat] {
            NSBezierPath(ovalIn: NSRect(x: s * 4.7 - 1.2, y: c.y + 0.9, width: 2.4, height: 1.3)).fill()
        }
    }

    /// The hand sanitizer: a pump bottle of blue gel, a white label with a cross, glowing and twinkling. `press`: the
    /// pump going down when she taps it.
    static func drawBottle(t: Double, press: CGFloat, live: Bool) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        if live {
            let pulse = 0.75 + 0.25 * CGFloat(sin(t * 6))
            g.saveGState()
            g.setAlpha(pulse)
            g.drawRadialGradient(glowGradient, startCenter: CGPoint(x: 0, y: -8), startRadius: 0,
                                 endCenter: CGPoint(x: 0, y: -8), endRadius: 12.5, options: [])
            g.restoreGState()
        }
        let p = press * 1.3
        // pump head, stem and nozzle
        NSColor(white: 0.93, alpha: 1).setFill()
        NSRect(x: -0.75, y: -14.0 + p, width: 1.5, height: 2.0).fill()
        let head = NSBezierPath(roundedRect: NSRect(x: -3.1, y: -15.9 + p, width: 6.2, height: 2.3), xRadius: 0.9, yRadius: 0.9)
        NSColor.white.setFill(); head.fill()
        NSRect(x: 2.4, y: -15.7 + p, width: 3.6, height: 1.1).fill()
        NSColor(white: 0.55, alpha: 1).setStroke(); head.lineWidth = 0.5; head.stroke()
        // neck
        NSColor(white: 0.9, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: -1.9, y: -12.6, width: 3.8, height: 1.7), xRadius: 0.5, yRadius: 0.5).fill()
        // the bottle of gel
        let body = NSBezierPath(roundedRect: NSRect(x: -5.3, y: -11.3, width: 10.6, height: 11.3), xRadius: 2.5, yRadius: 2.5)
        fill(body, gelGradient, top: -11.3, bottom: 0)
        NSColor(srgbRed: 0.08, green: 0.28, blue: 0.48, alpha: 1).setStroke(); body.lineWidth = 0.75; body.stroke()
        NSColor.white.withAlphaComponent(0.55).setFill()
        NSBezierPath(roundedRect: NSRect(x: -4.3, y: -10.2, width: 1.1, height: 8.0), xRadius: 0.55, yRadius: 0.55).fill()
        NSBezierPath(ovalIn: NSRect(x: 2.6, y: -2.6, width: 1.2, height: 1.2)).fill()
        // the label with a cross
        NSColor.white.setFill()
        NSBezierPath(roundedRect: NSRect(x: -3.3, y: -8.6, width: 6.6, height: 5.4), xRadius: 1.0, yRadius: 1.0).fill()
        NSColor(srgbRed: 0.05, green: 0.62, blue: 0.55, alpha: 1).setFill()
        NSRect(x: -0.6, y: -7.8, width: 1.2, height: 3.8).fill()
        NSRect(x: -1.9, y: -6.5, width: 3.8, height: 1.2).fill()
        if live {          // twinkles: it is a power-up
            for (i, (dx, dy)) in [(-8.0, -12.5), (7.8, -5.0)].enumerated() {
                let u = CGFloat((t * 1.4 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1))
                let s = 1.9 * sin(u * .pi)
                if s > 0.2 { (i == 0 ? gold : NSColor.white).setFill(); sparkle(CGPoint(x: dx, y: dy), size: s).fill() }
            }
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

    // MARK: Splats, bubbles, the whoosh

    /// The squished germ's goo, flat on the agar.
    static func drawPuddle(_ c: GermSmashEngine.Critter, x: CGFloat, t: Double) {
        let a = t - c.resolvedAt
        guard a >= 0, a < 0.9 else { return }
        let k = smooth(a / 0.12), fade = 1 - smooth((a - 0.4) / 0.5)
        let w = 8 + 4 * k
        look(c).bottom.withAlphaComponent(0.8 * fade).setFill()
        NSBezierPath(ovalIn: NSRect(x: x - w, y: GermSmashLayout.agarY - 1.4, width: 2 * w, height: 2.6)).fill()
    }

    /// Drops flying from a smash.
    static func drawSplat(_ c: GermSmashEngine.Critter, x: CGFloat, t: Double) {
        let a = CGFloat(t - c.resolvedAt)
        guard a >= 0, a < 0.5 else { return }
        let L = look(c)
        let fade = 1 - max(0, (a - 0.2) / 0.3)
        let o = CGPoint(x: x, y: GermSmashLayout.agarY - 5)
        for i in 0..<8 {
            let ang = (-172 + CGFloat(i) * 23 + 10 * (hash(c.id, i) - 0.5)) * .pi / 180
            let v = 38 + 26 * hash(c.id, i, 5)
            let px = o.x + cos(ang) * v * a, py = o.y + sin(ang) * v * 0.55 * a + 46 * a * a
            let r = (1.5 - 0.5 * hash(c.id, i, 9)) * (1 - 0.4 * a / 0.5)
            (i % 3 == 0 ? L.spot : L.top).withAlphaComponent(fade).setFill()
            NSBezierPath(ovalIn: NSRect(x: px - r, y: py - r, width: 2 * r, height: 2 * r)).fill()
        }
    }

    /// A germ dissolving in the sanitizer's foam: bubbles rising off it.
    static func drawBubbles(_ c: GermSmashEngine.Critter, x: CGFloat, t: Double) {
        let a = CGFloat(t - c.wipedAt)
        guard a >= 0, a < 0.6 else { return }
        let fade = 1 - a / 0.6
        NSColor.white.withAlphaComponent(0.85 * fade).setStroke()
        for i in 0..<5 {
            let bx = x + (hash(c.id, i, 11) - 0.5) * 12
            let by = GermSmashLayout.agarY - 4 - 22 * a * (0.6 + 0.5 * hash(c.id, i, 12)) - 3 * hash(c.id, i, 13)
            let r = 0.7 + 0.8 * hash(c.id, i, 14)
            let b = NSBezierPath(ovalIn: NSRect(x: bx - r, y: by - r, width: 2 * r, height: 2 * r))
            b.lineWidth = 0.55; b.stroke()
        }
    }

    /// The sanitizer's whoosh: a wave of foam rolling out both ways from the bottle to the ends of the bar.
    static func drawWhoosh(_ p: GermSmashEngine.Popup, _ L: GermSmashLayout, t: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let a = t - p.at
        guard a >= 0, a < 1.25 else { return }
        let x0 = L.center(p.dish)
        let reach = GermSmashEngine.waveSpeed * CGFloat(a)
        let fade = 1 - smooth((a - 0.85) / 0.4)
        // a flash where it went off
        if a < 0.18 {
            g.saveGState()
            g.setAlpha(CGFloat(1 - a / 0.18))
            g.drawRadialGradient(glowGradient, startCenter: CGPoint(x: x0, y: 12), startRadius: 0,
                                 endCenter: CGPoint(x: x0, y: 12), endRadius: 26, options: [])
            g.restoreGState()
        }
        for dir in [-1.0, 1.0] as [CGFloat] {
            let front = x0 + dir * (reach + 6)
            guard front > -30 && front < L.width + 30 else { continue }
            // the wash behind the front
            let tail: CGFloat = 34
            let wash = CGGradient(colorsSpace: space, colors: [foam.withAlphaComponent(0).cgColor,
                                                               foam.withAlphaComponent(0.42 * fade).cgColor] as CFArray, locations: [0, 1])!
            g.saveGState()
            g.clip(to: CGRect(x: min(front, front - dir * tail), y: 1, width: tail, height: 27))
            g.drawLinearGradient(wash, start: CGPoint(x: front - dir * tail, y: 0), end: CGPoint(x: front, y: 0), options: [])
            g.restoreGState()
            // the front: a curl of foam
            let curl = NSBezierPath()
            curl.move(to: NSPoint(x: front - dir * 2, y: 2.5))
            curl.curve(to: NSPoint(x: front - dir * 1, y: 27), controlPoint1: NSPoint(x: front + dir * 5, y: 9), controlPoint2: NSPoint(x: front + dir * 4, y: 21))
            curl.lineCapStyle = .round
            foam.withAlphaComponent(0.5 * fade).setStroke(); curl.lineWidth = 3.2; curl.stroke()
            NSColor.white.withAlphaComponent(0.92 * fade).setStroke(); curl.lineWidth = 1.1; curl.stroke()
            // bubbles riding it
            NSColor.white.withAlphaComponent(0.85 * fade).setStroke()
            for i in 0..<7 {
                let bx = front - dir * (2 + 16 * hash(p.dish, i, dir > 0 ? 21 : 22))
                let by = 4 + 21 * hash(p.dish, i, dir > 0 ? 23 : 24) - 6 * CGFloat(a)
                let r = 0.6 + 1.1 * hash(p.dish, i, 25)
                let b = NSBezierPath(ovalIn: NSRect(x: bx - r, y: by - r, width: 2 * r, height: 2 * r))
                b.lineWidth = 0.55; b.stroke()
            }
        }
        // "Whoosh!" over the bottle
        if a < 0.9 {
            let k = backOut(CGFloat(a / 0.2)), fadeText = 1 - smooth((a - 0.6) / 0.3)
            g.saveGState()
            g.translateBy(x: x0, y: 7); g.scaleBy(x: 0.6 + 0.4 * k, y: 0.6 + 0.4 * k)
            outlined("Whoosh!", font: popFont, color: NSColor.white.withAlphaComponent(fadeText),
                     edge: NSColor(srgbRed: 0.02, green: 0.25, blue: 0.40, alpha: fadeText), x: 0, midY: 0, align: 0.5)
            g.restoreGState()
        }
    }

    // MARK: Popups and the message

    /// Text with a dark edge, so it reads over a dish or a germ.
    @discardableResult
    static func outlined(_ s: String, font: NSFont, color: NSColor, edge: NSColor, x: CGFloat, midY: CGFloat, align: CGFloat) -> CGSize {
        let size = (s as NSString).size(withAttributes: [.font: font])
        let o = NSPoint(x: x - size.width * align, y: midY - size.height / 2)
        (s as NSString).draw(at: o, withAttributes: [.font: font, .foregroundColor: NSColor.clear, .strokeColor: edge, .strokeWidth: 22])
        (s as NSString).draw(at: o, withAttributes: [.font: font, .foregroundColor: color])
        return size
    }

    @discardableResult
    static func text(_ s: String, font: NSFont, color: NSColor, x: CGFloat, midY: CGFloat, align: CGFloat = 0) -> CGSize {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let size = (s as NSString).size(withAttributes: attrs)
        (s as NSString).draw(at: NSPoint(x: x - size.width * align, y: midY - size.height / 2), withAttributes: attrs)
        return size
    }

    static func drawPopup(_ p: GermSmashEngine.Popup, x: CGFloat, t: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let a = t - p.at
        guard a >= 0 else { return }
        switch p.kind {
        case .points(let n, let m):
            guard a < 0.85 else { return }
            let rise = 1 - pow(1 - min(CGFloat(a / 0.85), 1), 2)
            let y = 12.5 - 7.5 * rise
            let fade = 1 - smooth((a - 0.55) / 0.3)
            let k = 0.5 + 0.5 * backOut(CGFloat(a / 0.16))
            let color = m > 1 ? gold : NSColor.white
            g.saveGState()
            g.translateBy(x: x, y: y); g.scaleBy(x: k, y: k)
            let edge = ink.withAlphaComponent(0.9 * fade)
            let s = outlined("+\(n)", font: popFont, color: color.withAlphaComponent(fade), edge: edge, x: m > 1 ? -3.5 : 0, midY: 0, align: 0.5)
            if m > 1 {
                outlined("x\(m)", font: tagFont, color: NSColor(srgbRed: 1, green: 0.55, blue: 0.75, alpha: fade), edge: edge,
                         x: -3.5 + s.width / 2 + 1, midY: 1.0, align: 0)
            }
            g.restoreGState()
        case .escaped:
            guard a < 0.95 else { return }
            let y = 18 - 10 * smooth(a / 0.8)
            let fade = 1 - smooth((a - 0.55) / 0.4)
            let k = 0.6 + 0.4 * backOut(CGFloat(a / 0.18))
            g.saveGState()
            g.translateBy(x: x, y: y); g.scaleBy(x: k, y: k)
            let heart = MascotArt.heartPath(center: .zero, size: 9)
            ink.withAlphaComponent(0.8 * fade).setStroke(); heart.lineWidth = 1.6; heart.stroke()
            heartRed.withAlphaComponent(fade).setFill(); heart.fill()
            let crack = NSBezierPath()
            crack.move(to: NSPoint(x: 0.2, y: -2.0)); crack.line(to: NSPoint(x: -1.0, y: -0.4)); crack.line(to: NSPoint(x: 0.9, y: 0.9)); crack.line(to: NSPoint(x: -0.2, y: 3.6))
            crack.lineWidth = 0.9; crack.lineJoinStyle = .round
            ink.withAlphaComponent(fade).setStroke(); crack.stroke()
            g.restoreGState()
        case .poof:
            guard a < 0.32 else { return }
            let k = CGFloat(a / 0.32)
            NSColor(white: 0.85, alpha: 0.55 * (1 - k)).setFill()
            for i in 0..<5 {
                let dx = (CGFloat(i) - 2) * (2.5 + 6 * k), r = 1.0 + 0.9 * k
                NSBezierPath(ovalIn: NSRect(x: x + dx - r, y: GermSmashLayout.agarY - 1.5 - 2.5 * k * (i % 2 == 0 ? 1 : 0.5) - r, width: 2 * r, height: 2 * r)).fill()
            }
        case .whoosh:
            break
        }
    }

    /// "Don't smash the good guys!" in a pill over the dish, for a moment.
    static func drawMessage(_ s: String, dish: Int, _ L: GermSmashLayout, age: Double) {
        guard let g = NSGraphicsContext.current?.cgContext, age >= 0, age < GermSmashEngine.messageSeconds else { return }
        let span = L.messageSpan(for: dish)
        let w = span.upperBound - span.lowerBound, h: CGFloat = 14
        var font = messageFont
        while font.pointSize > 7.5, (s as NSString).size(withAttributes: [.font: font]).width > w - 12 {
            font = NSFont(descriptor: font.fontDescriptor, size: font.pointSize - 0.5) ?? font
        }
        let cx = (span.lowerBound + span.upperBound) / 2
        let k = 0.7 + 0.3 * backOut(CGFloat(age / 0.22))
        let fade = 1 - smooth((age - (GermSmashEngine.messageSeconds - 0.25)) / 0.25)
        g.saveGState()
        g.translateBy(x: cx, y: 9); g.scaleBy(x: k, y: k)
        g.setAlpha(fade)
        let pill = NSBezierPath(roundedRect: NSRect(x: -w / 2, y: -h / 2, width: w, height: h), xRadius: h / 2, yRadius: h / 2)
        NSColor(srgbRed: 0.17, green: 0.03, blue: 0.13, alpha: 0.94).setFill(); pill.fill()
        pink.bottom.setStroke(); pill.lineWidth = 0.9; pill.stroke()
        text(s, font: font, color: NSColor(srgbRed: 1.0, green: 0.84, blue: 0.91, alpha: 1), x: 0, midY: 0, align: 0.5)
        g.restoreGState()
    }

    // MARK: Lives and score

    static func drawHUD(_ e: GermSmashEngine, _ L: GermSmashLayout, t: Double) {
        let right = L.width - 7
        let digits = score(e.score)
        let beat = e.bestBefore > 0 && e.score > e.bestBefore
        let sw = (digits as NSString).size(withAttributes: [.font: scoreFont]).width
        text(digits, font: scoreFont, color: beat ? gold : .white, x: right, midY: 15, align: 1)
        let heartsRight = right - max(sw, 33) - 6
        for i in 0..<GermSmashEngine.startLives {
            let cx = heartsRight - 4.5 - CGFloat(GermSmashEngine.startLives - 1 - i) * 10.5
            drawHeart(CGPoint(x: cx, y: 15.4), full: i < e.lives, lostAge: t - e.heartLostAt[i])
        }
        if e.comboAlive(at: t) {
            let fade = 1 - smooth((t - e.lastSmashAt - (GermSmashEngine.comboWindow - 0.25)) / 0.25)
            outlined("x\(e.multiplier)", font: tagFont, color: gold.withAlphaComponent(fade), edge: ink.withAlphaComponent(fade),
                     x: heartsRight - 15.5, midY: 5.2, align: 0.5)
        }
    }

    static func drawHeart(_ c: CGPoint, full: Bool, lostAge: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let s: CGFloat = 8.6
        if !full && lostAge >= 0 && lostAge < 0.6 {
            // it swells, flashes and breaks
            let a = CGFloat(lostAge / 0.6)
            let k = 1 + 0.45 * sin(.pi * min(a * 2, 1))
            g.saveGState()
            g.translateBy(x: c.x, y: c.y); g.scaleBy(x: k, y: k)
            g.setAlpha(1 - smooth((lostAge - 0.3) / 0.3))
            let h = MascotArt.heartPath(center: .zero, size: s)
            (a < 0.25 ? NSColor.white : heartRed).setFill(); h.fill()
            let crack = NSBezierPath()
            crack.move(to: NSPoint(x: 0.2, y: -2.0)); crack.line(to: NSPoint(x: -1.0, y: -0.4)); crack.line(to: NSPoint(x: 0.9, y: 0.9)); crack.line(to: NSPoint(x: -0.2, y: 3.6))
            crack.lineWidth = 0.9
            ink.setStroke(); crack.stroke()
            g.restoreGState()
        }
        let h = MascotArt.heartPath(center: c, size: s)
        if full {
            heartRed.setFill(); h.fill()
            NSColor.white.withAlphaComponent(0.55).setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - 3.1, y: c.y - 2.4, width: 1.8, height: 1.1)).fill()
        } else if lostAge >= 0.3 || lostAge < 0 {
            NSColor.white.withAlphaComponent(0.28).setStroke(); h.lineWidth = 0.8; h.stroke()
        }
    }

    // MARK: The back button

    static func drawBack() {
        let pill = NSBezierPath(roundedRect: NSRect(x: 3, y: 3.5, width: 21, height: 23), xRadius: 8, yRadius: 8)
        NSColor.black.withAlphaComponent(0.55).setFill(); pill.fill()
        NSColor.white.withAlphaComponent(0.2).setStroke(); pill.lineWidth = 0.8; pill.stroke()
        let chevron = NSBezierPath()
        chevron.move(to: NSPoint(x: 16, y: 9.5)); chevron.line(to: NSPoint(x: 10.8, y: 15)); chevron.line(to: NSPoint(x: 16, y: 20.5))
        chevron.lineWidth = 2.1; chevron.lineCapStyle = .round; chevron.lineJoinStyle = .round
        NSColor.white.withAlphaComponent(0.9).setStroke(); chevron.stroke()
    }

    // MARK: Title and game over

    /// A critter standing up out of the dish, for the title's little legend (scale 1 = the game's size).
    static func drawIcon(_ kind: GermSmashEngine.Kind, variant: Int = 0, at feet: CGPoint, scale k: CGFloat, t: Double = 0) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.translateBy(x: feet.x, y: feet.y); g.scaleBy(x: k, y: k)
        switch kind {
        case .germ: if variant == 0 { drawBlob(face: .normal, wiggle: 1.3, seed: 2) } else { drawRod(face: .normal, wiggle: 2.1) }
        case .good: drawGood(face: .normal, t: t, seed: 0)
        case .sanitizer: drawBottle(t: 0.3, press: 0, live: false)
        }
        g.restoreGState()
    }

    /// The mug, in its surgeon's cap and mask (germs!), with her own headphones if they are on.
    static func drawMug(at feet: CGPoint, mood: MascotMood, lift: CGFloat = 0, squash: CGFloat = 0) {
        var pose = MascotPose()
        pose.mood = mood
        pose.outfit = .surgeon
        pose.headphones = Wardrobe.headphones
        pose.lift = lift
        pose.squash = squash
        MascotArt.draw(pose, feet: feet, height: 15)
    }

    static func drawTitle(_ e: GermSmashEngine, _ L: GermSmashLayout) {
        let title = "🦠 Germ Smash — tap the germs!"
        let tw = (title as NSString).size(withAttributes: [.font: titleFont]).width
        // the little legend: smash these, spare this one, this one wipes them all
        let items: [(GermSmashEngine.Kind, Int, String)] = [(.germ, 0, ""), (.germ, 1, "smash"), (.good, 0, "spare"), (.sanitizer, 0, "wipes all")]
        var legendW: CGFloat = 0
        for it in items { legendW += 15 + (it.2.isEmpty ? 0 : (it.2 as NSString).size(withAttributes: [.font: legendFont]).width + 8) }
        let mugW: CGFloat = 26
        let room = L.playRight - L.playLeft
        let showLegend = mugW + tw + 22 + legendW <= room - 8
        let total = mugW + tw + (showLegend ? 22 + legendW : 0)
        var x = L.playLeft + max(4, (room - total) / 2)
        drawMug(at: CGPoint(x: x + 11, y: 27.5), mood: .happy)
        x += mugW
        text(title, font: titleFont, color: .white, x: x, midY: 14.5)
        x += tw + 22
        if showLegend {
            for it in items {
                drawIcon(it.0, variant: it.1, at: CGPoint(x: x + 6, y: 22.5), scale: 0.78, t: 0.4)
                x += 15
                if !it.2.isEmpty {
                    text(it.2, font: legendFont, color: NSColor.white.withAlphaComponent(0.78), x: x, midY: 15.5)
                    x += (it.2 as NSString).size(withAttributes: [.font: legendFont]).width + 8
                }
            }
        }
        if e.best > 0 {
            text("BEST", font: bestLabelFont, color: NSColor.white.withAlphaComponent(0.55), x: L.width - 7, midY: 7.5, align: 1)
            text(score(e.best), font: scoreFont, color: NSColor.white.withAlphaComponent(0.9), x: L.width - 7, midY: 18, align: 1)
        }
    }

    static func drawOver(_ e: GermSmashEngine, _ L: GermSmashLayout, t: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let a = t - e.overAt
        let k = backOut(CGFloat((a - 0.15) / 0.3))
        guard k > 0.01 else { return }
        let fresh = e.newBest
        let headline = fresh ? "NEW BEST!" : "Game over"
        let line2 = fresh ? score(e.score) : "Score \(score(e.score))  ·  Best \(score(e.best))"
        let line3 = "\(e.smashCount) germ\(e.smashCount == 1 ? "" : "s") smashed"
        let hw = (headline as NSString).size(withAttributes: [.font: bigFont]).width
        let w2 = (line2 as NSString).size(withAttributes: [.font: bigFont]).width
        let w3 = (line3 as NSString).size(withAttributes: [.font: smallFont]).width
        let room = L.playRight - L.playLeft
        let mugW: CGFloat = 28
        let total = mugW + hw + 12 + w2 + 14 + w3
        let showStats = total <= room - 10
        let used = showStats ? total : mugW + hw + 12 + w2
        var x = L.playLeft + max(6, (room - used) / 2)
        g.saveGState()
        g.setAlpha(min(1, k))
        // the mug: jumps for joy with confetti on a new best, otherwise winces
        let hop = fresh ? 3 * abs(CGFloat(sin(a * 7))) * CGFloat(max(0, 1 - a / 2.2)) : 0
        drawMug(at: CGPoint(x: x + 12, y: 27.5), mood: fresh ? .excited : (a < 1.2 ? .wince : .sleepy), lift: hop)
        x += mugW
        text(headline, font: bigFont, color: fresh ? gold : NSColor.white.withAlphaComponent(0.92), x: x, midY: 14.5)
        if fresh && a < 2.7 {                               // three rounds of sparkles, then a still picture
            for (i, sx) in [x - 2, x + hw * 0.55, x + hw + 2].enumerated() {
                let age = CGFloat((a + Double(i) * 0.3).truncatingRemainder(dividingBy: 0.9))
                MascotArt.drawSparkles(age: age, feet: CGPoint(x: sx, y: 24), scale: 0.55)
            }
        }
        x += hw + 12
        text(line2, font: bigFont, color: .white, x: x, midY: 14.5)
        x += w2 + 14
        if showStats { text(line3, font: smallFont, color: NSColor.white.withAlphaComponent(0.6), x: x, midY: 15) }
        g.restoreGState()
        if fresh { MascotArt.drawConfetti(confetti(from: CGPoint(x: L.playLeft + max(6, (room - used) / 2) + 12, y: 12), age: a, seed: e.score)) }
        // and once a tap would count: play again
        if e.canRestart {
            let blink = 0.35 + 0.65 * CGFloat(min(1, max(0, (a - GermSmashEngine.restartDelay) / 0.6)))   // fades in, then stays
            text("tap to play again", font: smallFont, color: NSColor.white.withAlphaComponent(blink), x: L.width - 8, midY: 15, align: 1)
        }
    }

    /// Confetti thrown from `p`, `age` seconds ago: worked out from the start each time (no state), the same motion
    /// MascotArt.step gives it.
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

private extension GermSmashEngine.Popup.Kind {
    var isWhoosh: Bool { if case .whoosh = self { return true } else { return false } }
}

// MARK: - The view on the bar

/// Germ Smash, the whole view: a back button at the left end (the first 28 pt; a tap there calls onExit at any time)
/// and the game in the rest. Lay it out at any width from 572 to 1000 pt, 30 pt tall. It takes its own taps.
///
/// Costs nothing unless a game is moving: a 60 fps clock while one is played (and for the game-over burst), a 2 Hz
/// blink once the game-over screen settles, nothing at all on the title screen, and nothing whatever while `paused`.
final class GermSmashView: NSButton {

    static let bestKey = "game.germs.best"
    /// What the full bar gave the disco on her Mac (1004 pt less a margin). Anything from 572 works.
    static let preferredWidth: CGFloat = 988
    static let minimumWidth: CGFloat = 572
    static let fps: Double = 60

    let engine: GermSmashEngine
    private let defaults: UserDefaults

    /// The back button was tapped.
    var onExit: (() -> Void)?
    /// Every tap, wherever it landed (the app's idle clock).
    var onTouch: (() -> Void)?
    /// A haptic for the trackpad: true = firm (a life lost, the sanitizer), false = light (a smash, the start).
    var onHaptic: ((Bool) -> Void)?
    /// Where notable moments are written (the start of a game, its end and score). Tests replace it.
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
                    log("germs: left mid-game at \(Int(engine.gameTime)) s, score \(engine.score)")
                }
                engine.abandon()
            } else {
                engine.advance(to: now())
            }
            updateTimer()
            needsDisplay = true
        }
    }

    /// The running clock's period (nil: no timer). For the preview, and the log.
    var frameInterval: TimeInterval? { timer?.timeInterval }
    /// Frames drawn since the view was made (counted at the top of draw): on the real bar, the proof it is on screen.
    private(set) var framesDrawn = 0

    private var timer: Timer?

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: GermSmashLayout.height) }

    init(frame: NSRect, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        engine = GermSmashEngine(width: frame.width, best: defaults.integer(forKey: Self.bestKey))
        super.init(frame: frame)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
        engine.onBest = { [weak self] in self?.defaults.set($0, forKey: GermSmashView.bestKey) }
        engine.onEvent = { [weak self] in self?.heard($0) }
    }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: GermSmashView.preferredWidth, height: GermSmashLayout.height))
    }

    required init?(coder: NSCoder) { fatalError("GermSmashView is made in code") }

    deinit { timer?.invalidate() }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if newSize.width > 100 { engine.width = newSize.width }
    }

    // MARK: Taps (they arrive on RELEASE, with the position in the current event)

    @objc private func tapped() {
        handleTap(at: Self.x(of: NSApp.currentEvent, in: self))
    }

    /// One tap at `x` along the bar (nil: the bar did not say where). The preview calls this directly.
    func handleTap(at x: CGFloat?) {
        onTouch?()
        if let x, GermSmashLayout.isBack(x) {
            if engine.phase == .playing { log("germs: back mid-game at \(Int(engine.gameTime)) s, score \(engine.score)") }
            onExit?()
            return
        }
        guard !paused else { return }
        engine.tap(x: x, at: now())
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

    private func heard(_ ev: GermSmashEngine.Event) {
        switch ev {
        case .started:
            log("germs: start at \(Int(bounds.width)) pt, \(engine.dishCount) dishes (best \(engine.best))")
            onHaptic?(false)
        case .smashed:
            onHaptic?(false)
        case .sanitized:
            onHaptic?(true)
        case .lifeLost:
            onHaptic?(true)
        case .gameOver(let score, let fresh):
            log("germs: game over at \(Int(engine.gameTime)) s, score \(score), \(engine.smashCount) smashed"
                + (fresh ? ", NEW BEST" : " (best \(engine.best))"))
        case .whiff, .escaped, .goodHit:
            break
        }
    }

    // MARK: Clock

    /// 60 fps while a game is moving and while the game-over screen animates (the burst, the sparkles, "tap to play
    /// again" fading in); once it has settled into a still picture (overSettle), no timer at all; nothing on the title
    /// screen; nothing while paused.
    private var wantedInterval: TimeInterval? {
        guard !paused else { return nil }
        switch engine.phase {
        case .title: return nil
        case .playing: return 1 / Self.fps
        case .over: return engine.now - engine.overAt < Self.overSettle ? 1 / Self.fps : nil
        }
    }
    /// The game-over screen is still from here: the new-best sparkles have played three times and "tap to play again"
    /// has faded in (it no longer pulses: a 2 Hz pulse looked jerky, and a still screen costs nothing).
    static let overSettle: Double = 3.0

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
        GermSmashArt.draw(engine, in: bounds, backing: window?.backingScaleFactor ?? 0)
    }
}
