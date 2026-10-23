import Cocoa

// ===========================================================================
// LAB SORT (a game in the 🎮 menu): the colour-sorting puzzle, with test tubes, on the WHOLE Touch Bar.
//
// A rack of test tubes; each holds up to 4 layers of coloured reagent. Tap a tube to lift it, tap another to pour:
// the top colour pours (every layer of it that sits together on top, as much as fits) into an empty tube or onto
// the same colour. A tube full of one colour gets a cork. Every tube sorted = the level is solved.
//
//   LabSortRules    the pour rule, a full tube, a solved rack (pure)
//   LabSortSolver   best-first search: proves a level can be solved (and plays one for the preview GIF)
//   LabSortLevels   the generator: seeded, so level N is the same puzzle every time, and NEVER unsolvable
//   LabSortEngine   the game: title / playing / solved, undo, restart, progress in UserDefaults (pure, no clock)
//   LabSortLayout   where everything is for the width the bar gives (572...1000 pt), and what a tap at x hits
//   LabSortMotion   the animations as a timeline (lift, pour, shake, cork, the celebration), on an injected clock
//   LabSortArt      pure drawing
//   LabSortView     the NSButton on the bar; a 60 fps clock ONLY while something moves: a puzzle that sits
//                   still while she thinks costs nothing
//
// Everything is drawn TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

// MARK: - The rules

enum LabSortRules {

    /// Layers a tube holds.
    static let capacity = 4

    /// How many layers of the top colour sit together at the top of a tube.
    static func topRun(_ t: [Int]) -> Int {
        guard let c = t.last else { return 0 }
        var n = 0
        for x in t.reversed() {
            guard x == c else { break }
            n += 1
        }
        return n
    }

    /// Full of one colour: it gets a cork, and nothing pours out of it any more.
    static func isComplete(_ t: [Int]) -> Bool {
        guard t.count == capacity, let c = t.first else { return false }
        return t.allSatisfy { $0 == c }
    }

    /// How many layers a pour from `s` into `d` moves: every layer of the top colour that sits together, as much as
    /// fits. 0 = not allowed (nothing to pour, a corked tube, a full one, or another colour on top).
    static func pourAmount(from s: [Int], to d: [Int]) -> Int {
        guard let c = s.last, !isComplete(s), d.count < capacity else { return 0 }
        if let top = d.last, top != c { return 0 }
        return min(topRun(s), capacity - d.count)
    }

    static func isSolved(_ tubes: [[Int]]) -> Bool { tubes.allSatisfy { $0.isEmpty || isComplete($0) } }

    /// Runs of one colour over the whole rack. A sorted rack has one per colour, and a pour joins at most two runs,
    /// so `segments - colours` is a lower bound on the pours still needed (the solver's guide).
    static func segments(_ tubes: [[Int]]) -> Int {
        var n = 0
        for t in tubes {
            for k in t.indices where k == 0 || t[k - 1] != t[k] { n += 1 }
        }
        return n
    }

    static func colourCount(_ tubes: [[Int]]) -> Int { Set(tubes.joined()).count }

    /// A rack the game can play: every colour exactly `capacity` layers, none over capacity, 2...16 tubes, colours
    /// from the palette (a saved board is checked with this before it is trusted).
    static func isValid(_ tubes: [[Int]], palette: Int) -> Bool {
        guard tubes.count >= 2, tubes.count <= 16, tubes.allSatisfy({ $0.count <= capacity }) else { return false }
        var counts: [Int: Int] = [:]
        for c in tubes.joined() {
            guard c >= 0, c < palette else { return false }
            counts[c, default: 0] += 1
        }
        return !counts.isEmpty && counts.values.allSatisfy { $0 == capacity }
    }
}

// MARK: - The solver

enum LabSortSolver {

    struct Move: Hashable {
        let from: Int
        let to: Int
    }

    enum Verdict {
        case solved([Move], nodes: Int)
        /// Every position it can reach was tried: there is no way through.
        case unsolvable(nodes: Int)
        /// The budget ran out first (the generator then simply deals again).
        case gaveUp(nodes: Int)

        var moves: [Move]? {
            if case .solved(let m, _) = self { return m }
            return nil
        }
        var nodes: Int {
            switch self {
            case .solved(_, let n), .unsolvable(let n), .gaveUp(let n): return n
            }
        }
    }

    /// A tube in 16 bits: 4 bits a layer from the bottom up, colour + 1 (0 = no layer).
    typealias Code = UInt16

    static func encode(_ t: [Int]) -> Code {
        var c: Code = 0
        for (k, x) in t.prefix(4).enumerated() { c |= Code((x + 1) & 0xF) << Code(4 * k) }
        return c
    }

    @inline(__always) static func count(_ c: Code) -> Int {
        if c & 0xF000 != 0 { return 4 }
        if c & 0x0F00 != 0 { return 3 }
        if c & 0x00F0 != 0 { return 2 }
        return c != 0 ? 1 : 0
    }

    @inline(__always) static func layer(_ c: Code, _ k: Int) -> Code { (c >> Code(4 * k)) & 0xF }

    @inline(__always) static func topRun(_ c: Code, _ n: Int) -> Int {
        let top = layer(c, n - 1)
        var r = 1, k = n - 2
        while k >= 0 && layer(c, k) == top { r += 1; k -= 1 }
        return r
    }

    static func segments(_ s: [Code]) -> Int {
        var n = 0
        for c in s {
            let k = count(c)
            guard k > 0 else { continue }
            n += 1
            var i = 1
            while i < k {
                if layer(c, i) != layer(c, i - 1) { n += 1 }
                i += 1
            }
        }
        return n
    }

    /// The rack with its tubes sorted: the order of the tubes does not matter to whether (or how) it can be solved,
    /// so racks that differ only by it are the same position. Up to 16 tubes.
    struct Key: Hashable {
        var w0: UInt64 = 0, w1: UInt64 = 0, w2: UInt64 = 0, w3: UInt64 = 0
    }

    static func key(_ s: [Code]) -> Key {
        var k = Key()
        for (i, v) in s.sorted().enumerated() {
            let bits = UInt64(v) << UInt64(16 * (i & 3))
            switch i >> 2 {
            case 0: k.w0 |= bits
            case 1: k.w1 |= bits
            case 2: k.w2 |= bits
            default: k.w3 |= bits
            }
        }
        return k
    }

    /// A binary heap of positions still to look at, best first.
    private struct Open {
        typealias Entry = (f: Int32, h: Int32, node: Int32)
        private var items: [Entry] = []

        private static func before(_ a: Entry, _ b: Entry) -> Bool {
            if a.f != b.f { return a.f < b.f }
            if a.h != b.h { return a.h < b.h }          // a tie: the one closer to done
            return a.node > b.node                      // then the newest (dig deeper)
        }

        mutating func push(_ e: Entry) {
            items.append(e)
            var i = items.count - 1
            while i > 0 {
                let p = (i - 1) / 2
                guard Self.before(items[i], items[p]) else { break }
                items.swapAt(i, p)
                i = p
            }
        }

        mutating func pop() -> Int32? {
            guard let first = items.first else { return nil }
            let last = items.removeLast()
            if !items.isEmpty {
                items[0] = last
                var i = 0
                while true {
                    let l = 2 * i + 1, r = l + 1
                    var m = i
                    if l < items.count && Self.before(items[l], items[m]) { m = l }
                    if r < items.count && Self.before(items[r], items[m]) { m = r }
                    if m == i { break }
                    items.swapAt(i, m)
                    i = m
                }
            }
            return first.node
        }
    }

    /// Weighted best-first search (f = pours so far + greed x the lower bound still to go). Pruned without losing a
    /// solution: corked tubes never pour, a tube of one colour never pours into an empty one (it changes nothing),
    /// and of several empty tubes only the first is tried (they are all alike). `maxNodes` bounds the work.
    static func solve(_ tubes: [[Int]], maxNodes: Int = 60_000, greed: Int = 2) -> Verdict {
        guard tubes.count <= 16, tubes.allSatisfy({ $0.count <= 4 && $0.allSatisfy { $0 >= 0 && $0 < 15 } }) else {
            return .unsolvable(nodes: 0)
        }
        let colours = LabSortRules.colourCount(tubes)
        let start = tubes.map(encode)
        var states: [[Code]] = [start]
        var parent: [Int32] = [-1]
        var via: [(UInt8, UInt8)] = [(0, 0)]
        var depth: [Int32] = [0]
        var seen: Set<Key> = [key(start)]
        var open = Open()
        let h0 = Int32(segments(start) - colours)
        open.push((f: Int32(greed) * h0, h: h0, node: 0))
        var expanded = 0

        while let node = open.pop() {
            let s = states[Int(node)]
            if segments(s) == colours {          // one run per colour: every colour fills a tube of its own
                var moves: [Move] = []
                var n = Int(node)
                while parent[n] >= 0 {
                    moves.append(Move(from: Int(via[n].0), to: Int(via[n].1)))
                    n = Int(parent[n])
                }
                return .solved(moves.reversed(), nodes: expanded)
            }
            expanded += 1
            if expanded > maxNodes { return .gaveUp(nodes: expanded) }
            let g = depth[Int(node)] + 1
            for i in 0..<s.count {
                let ci = s[i], ki = count(ci)
                guard ki > 0 else { continue }
                let run = topRun(ci, ki)
                if ki == 4 && run == 4 { continue }
                let colour = layer(ci, ki - 1)
                var triedEmpty = false
                for j in 0..<s.count where j != i {
                    let cj = s[j], kj = count(cj)
                    if kj == 4 { continue }
                    if kj == 0 {
                        if run == ki || triedEmpty { continue }
                        triedEmpty = true
                    } else if layer(cj, kj - 1) != colour {
                        continue
                    }
                    let a = min(run, 4 - kj)
                    var next = s
                    next[i] = ci & Code((1 << (4 * (ki - a))) - 1)
                    var nj = cj
                    for q in 0..<a { nj |= colour << Code(4 * (kj + q)) }
                    next[j] = nj
                    guard seen.insert(key(next)).inserted else { continue }
                    let hn = Int32(segments(next) - colours)
                    states.append(next)
                    parent.append(node)
                    via.append((UInt8(i), UInt8(j)))
                    depth.append(g)
                    open.push((f: g + Int32(greed) * hn, h: hn, node: Int32(states.count - 1)))
                }
            }
        }
        return .unsolvable(nodes: expanded)
    }

    /// Plays `moves` on `tubes` by the game's own rule; nil if any of them is not a legal pour.
    static func replay(_ moves: [Move], on tubes: [[Int]]) -> [[Int]]? {
        var t = tubes
        for m in moves {
            guard t.indices.contains(m.from), t.indices.contains(m.to), m.from != m.to else { return nil }
            let n = LabSortRules.pourAmount(from: t[m.from], to: t[m.to])
            guard n > 0, let c = t[m.from].last else { return nil }
            t[m.from].removeLast(n)
            t[m.to] += Array(repeating: c, count: n)
        }
        return t
    }
}

// MARK: - The levels

/// SplitMix64: small, fast, and the same numbers on every Mac (level N is the same puzzle for everyone, every time).
struct LabSortRNG {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func below(_ n: Int) -> Int { n <= 1 ? 0 : Int(next() % UInt64(n)) }

    mutating func shuffle<T>(_ a: inout [T]) {
        guard a.count > 1 else { return }
        for i in stride(from: a.count - 1, to: 0, by: -1) { a.swapAt(i, below(i + 1)) }
    }
}

enum LabSortLevels {

    /// Always two empty tubes to work with.
    static let empties = 2

    /// Colours per level: three to learn on, one more every two or three levels, up to ten (all the palette has).
    static let steps = [3, 3, 4, 4, 5, 5, 6, 6, 6, 7, 7, 7, 8, 8, 8, 9, 9, 9, 10]

    static let salt: UInt64 = 0x4C61_6253_6F72_7421          // "LabSort!"

    /// Deals tried before falling back to building the rack backwards (never needed in the preview's tens of
    /// thousands of levels, but it makes "never unsolvable" a guarantee rather than a statistic).
    static let maxDeals = 40

    static func colours(forLevel level: Int, maxTubes: Int) -> Int {
        let want = steps[min(max(level, 1), steps.count) - 1]
        return max(2, min(want, maxTubes - empties, LabSortArt.reagents.count))
    }

    struct Level {
        let tubes: [[Int]]
        let colours: Int
        /// Deals tried (1 = the first one was good).
        let attempts: Int
        /// A way to solve it (the solver's, or the reverse of the un-pours that built it).
        let solution: [LabSortSolver.Move]
        /// No good deal in `maxDeals`: built backwards from the sorted rack instead (solvable by construction).
        let scrambled: Bool
    }

    static func seed(level: Int, colours: Int, attempt: Int, salt: UInt64) -> UInt64 {
        var x = salt ^ (UInt64(max(level, 0)) &* 0x9E37_79B9_7F4A_7C15)
        x ^= UInt64(colours) &* 0xC2B2_AE3D_27D4_EB4F
        x ^= UInt64(max(attempt, 0)) &* 0x1656_67B1_9E37_79F9
        return x
    }

    /// Level `level` for a bar that fits `maxTubes` tubes. Deals at random (seeded by the level, so a restart or a
    /// relaunch gives the same puzzle) until the solver proves a deal can be solved.
    static func make(level: Int, maxTubes: Int, salt: UInt64 = LabSortLevels.salt) -> Level {
        let n = colours(forLevel: level, maxTubes: maxTubes)
        for attempt in 0..<maxDeals {
            var rng = LabSortRNG(seed: seed(level: level, colours: n, attempt: attempt, salt: salt))
            let pick = palette(n, rng: &rng)
            let t = deal(pick, rng: &rng)
            guard acceptable(t) else { continue }
            if let m = LabSortSolver.solve(t).moves {
                return Level(tubes: t, colours: n, attempts: attempt + 1, solution: m, scrambled: false)
            }
        }
        var rng = LabSortRNG(seed: seed(level: level, colours: n, attempt: 9_999, salt: salt))
        let pick = palette(n, rng: &rng)
        let built = scramble(pick, rng: &rng)
        return Level(tubes: built.tubes, colours: n, attempts: maxDeals, solution: built.solution, scrambled: true)
    }

    /// `n` different reagents from the palette (a different set each level, so the colours vary).
    static func palette(_ n: Int, rng: inout LabSortRNG) -> [Int] {
        var all = Array(0..<LabSortArt.reagents.count)
        rng.shuffle(&all)
        return Array(all.prefix(n)).sorted()
    }

    /// Every layer of every colour shuffled into full tubes, then the empty ones.
    static func deal(_ colours: [Int], rng: inout LabSortRNG) -> [[Int]] {
        var units = colours.flatMap { Array(repeating: $0, count: LabSortRules.capacity) }
        rng.shuffle(&units)
        var tubes: [[Int]] = stride(from: 0, to: units.count, by: LabSortRules.capacity).map {
            Array(units[$0..<($0 + LabSortRules.capacity)])
        }
        tubes += Array(repeating: [Int](), count: empties)
        return tubes
    }

    /// Nothing sorted already, and mixed enough to be a puzzle (on average two runs or more per colour).
    static func acceptable(_ t: [[Int]]) -> Bool {
        guard !t.contains(where: LabSortRules.isComplete) else { return false }
        return LabSortRules.segments(t) >= 2 * LabSortRules.colourCount(t)
    }

    /// The fallback: start sorted and UN-pour at random, each step the exact reverse of a legal pour, so playing the
    /// steps backwards solves it.
    static func scramble(_ colours: [Int], rng: inout LabSortRNG) -> (tubes: [[Int]], solution: [LabSortSolver.Move]) {
        let cap = LabSortRules.capacity
        var t = colours.map { Array(repeating: $0, count: cap) } + Array(repeating: [Int](), count: empties)
        var undone: [LabSortSolver.Move] = []
        for _ in 0..<(30 * colours.count) {
            var options: [(out: Int, back: Int, k: Int)] = []
            for a in t.indices {
                guard let c = t[a].last else { continue }
                for b in t.indices where b != a && t[b].count < cap {
                    for k in 1...min(LabSortRules.topRun(t[a]), cap - t[b].count) {
                        var x = t
                        x[a].removeLast(k)
                        x[b] += Array(repeating: c, count: k)
                        if LabSortRules.pourAmount(from: x[b], to: x[a]) == k { options.append((a, b, k)) }
                    }
                }
            }
            guard !options.isEmpty else { break }
            let o = options[rng.below(options.count)]
            let c = t[o.out].last!
            t[o.out].removeLast(o.k)
            t[o.back] += Array(repeating: c, count: o.k)
            undone.append(LabSortSolver.Move(from: o.back, to: o.out))
        }
        return (t, undone.reversed())
    }
}

// MARK: - The game

final class LabSortEngine {

    enum Phase { case title, playing, solved }

    /// One pour, with what both tubes held before it (for the animation).
    struct Pour: Equatable {
        let from: Int
        let to: Int
        let colour: Int
        let amount: Int
        let sourceBefore: [Int]
        let targetBefore: [Int]
        /// The target is now full of one colour: it gets its cork.
        let completes: Bool
        /// ...and that was the last one: the level is solved.
        let solves: Bool
    }

    enum Outcome: Equatable {
        case none
        /// Lifted (and glowing): the next tube she taps is where it pours.
        case picked(Int)
        case putDown(Int)
        case poured(Pour)
        /// That tube shakes: it cannot take this pour (full, or another colour on top), or it has nothing to lift
        /// (empty, or corked).
        case refused(Int)
    }

    static let levelKey = "game.labsort.level"
    static let solvedKey = "game.labsort.solved"
    static let bestKey = "game.labsort.best"
    static let boardKey = "game.labsort.board"

    private struct Saved: Codable {
        var level: Int
        var start: [[Int]]
        var tubes: [[Int]]
        var moves: Int
    }

    private(set) var phase = Phase.title
    /// The level being played; on the title screen, the one she will play next (her progress).
    private(set) var level: Int
    private(set) var tubes: [[Int]] = []
    private(set) var startTubes: [[Int]] = []
    private(set) var selected: Int?
    private(set) var moves = 0
    private(set) var solvedCount: Int
    /// Fewest pours per level.
    private(set) var best: [Int: Int]
    /// The level just solved, for the celebration: its number, the pours it took, the best before (nil: first time).
    private(set) var result: (level: Int, moves: Int, previousBest: Int?)?
    private var undoState: (tubes: [[Int]], moves: Int)?

    /// How many tubes the bar has room for (the view sets it from its width before a level is made).
    var maxTubes = 12
    var log: (String) -> Void
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, log: @escaping (String) -> Void = { Log.write($0) }) {
        self.defaults = defaults
        self.log = log
        level = max(1, defaults.integer(forKey: Self.levelKey))
        solvedCount = max(0, defaults.integer(forKey: Self.solvedKey))
        var b: [Int: Int] = [:]
        for (k, v) in defaults.dictionary(forKey: Self.bestKey) ?? [:] {
            if let l = Int(k), let m = v as? Int { b[l] = m }
        }
        best = b
    }

    var canUndo: Bool { phase == .playing && undoState != nil }
    var colours: Int { LabSortRules.colourCount(tubes) }
    /// A rack in progress is waiting for her (the title says "continue").
    var hasRackInProgress: Bool { saved() != nil }

    // MARK: Moving between screens

    /// Title -> playing: picks up the rack she left (if it is for this level), else makes the level.
    func begin() {
        guard phase == .title else { return }
        if let s = saved() {
            startTubes = s.start
            tubes = s.tubes
            moves = s.moves
            log("labsort: level \(level) resumed (\(colours) colours, \(moves) moves in)")
        } else {
            load(LabSortLevels.make(level: level, maxTubes: maxTubes))
        }
        selected = nil
        undoState = nil
        result = nil
        phase = .playing
    }

    /// Solved -> the next level.
    func next() {
        guard phase == .solved else { return }
        result = nil
        selected = nil
        undoState = nil
        load(LabSortLevels.make(level: level, maxTubes: maxTubes))
        phase = .playing
    }

    /// Back to the title (she left the game). The rack in progress stays saved.
    func toTitle() {
        if phase == .playing { log("labsort: left level \(level) at \(moves) moves") }
        phase = .title
        selected = nil
        undoState = nil
        result = nil
    }

    /// Plays this rack as level `level` (the preview sets up exact positions with it).
    func play(rack: [[Int]], level l: Int? = nil) {
        if let l { level = max(1, l) }
        startTubes = rack
        tubes = rack
        moves = 0
        selected = nil
        undoState = nil
        result = nil
        phase = .playing
        save()
    }

    private func load(_ l: LabSortLevels.Level) {
        startTubes = l.tubes
        tubes = l.tubes
        moves = 0
        save()
        log("labsort: level \(level) start (\(l.colours) colours, \(l.tubes.count) tubes)"
            + (l.scrambled ? ", built by un-pouring" : ""))
    }

    // MARK: Play

    func tap(tube i: Int) -> Outcome {
        guard phase == .playing, tubes.indices.contains(i) else { return .none }
        guard let s = selected else {
            guard !tubes[i].isEmpty, !LabSortRules.isComplete(tubes[i]) else { return .refused(i) }
            selected = i
            return .picked(i)
        }
        if s == i {
            selected = nil
            return .putDown(i)
        }
        let n = LabSortRules.pourAmount(from: tubes[s], to: tubes[i])
        guard n > 0, let colour = tubes[s].last else { return .refused(i) }
        undoState = (tubes, moves)
        let before = (tubes[s], tubes[i])
        tubes[s].removeLast(n)
        tubes[i] += Array(repeating: colour, count: n)
        moves += 1
        selected = nil
        let solves = LabSortRules.isSolved(tubes)
        let p = Pour(from: s, to: i, colour: colour, amount: n, sourceBefore: before.0, targetBefore: before.1,
                     completes: LabSortRules.isComplete(tubes[i]), solves: solves)
        if solves { finish() } else { save() }
        return .poured(p)
    }

    /// Puts the lifted tube back down (a tap beside the rack). False if nothing was lifted.
    @discardableResult
    func putDown() -> Bool {
        guard selected != nil else { return false }
        selected = nil
        return true
    }

    /// One step back: the last pour (or the last restart).
    @discardableResult
    func undo() -> Bool {
        guard phase == .playing, let u = undoState else { return false }
        tubes = u.tubes
        moves = u.moves
        undoState = nil
        selected = nil
        save()
        return true
    }

    /// The level from the start. Undo brings back the rack she had (a restart tapped by mistake costs nothing).
    func restart() {
        guard phase == .playing else { return }
        if tubes != startTubes || moves > 0 { undoState = (tubes, moves) }
        log("labsort: level \(level) restarted after \(moves) moves")
        tubes = startTubes
        moves = 0
        selected = nil
        save()
    }

    private func finish() {
        let lv = level, previous = best[lv]
        if previous.map({ moves < $0 }) ?? true {
            best[lv] = moves
            defaults.set(Dictionary(uniqueKeysWithValues: best.map { (String($0.key), $0.value) }), forKey: Self.bestKey)
        }
        solvedCount += 1
        defaults.set(solvedCount, forKey: Self.solvedKey)
        level = lv + 1
        defaults.set(level, forKey: Self.levelKey)
        defaults.removeObject(forKey: Self.boardKey)
        result = (lv, moves, previous)
        undoState = nil
        selected = nil
        phase = .solved
        log("labsort: level \(lv) solved in \(moves) move\(moves == 1 ? "" : "s")"
            + (previous.map { " (best was \($0))" } ?? " (first time)"))
    }

    // MARK: Progress

    private func save() {
        let s = Saved(level: level, start: startTubes, tubes: tubes, moves: moves)
        if let d = try? JSONEncoder().encode(s) { defaults.set(d, forKey: Self.boardKey) }
    }

    /// The rack in progress for the current level, if there is one and it is a rack the game can play.
    private func saved() -> Saved? {
        guard let d = defaults.data(forKey: Self.boardKey), let s = try? JSONDecoder().decode(Saved.self, from: d),
              s.level == level, s.start.count == s.tubes.count, s.moves >= 0,
              LabSortRules.isValid(s.tubes, palette: LabSortArt.reagents.count),
              LabSortRules.isValid(s.start, palette: LabSortArt.reagents.count),
              !LabSortRules.isSolved(s.tubes) else { return nil }
        return s
    }
}

// MARK: - Layout

/// Where everything is for a bar `width` wide holding `count` tubes, and what a tap at x hits. TOP-DOWN.
///   [ ‹ back 28 ][ level / moves ][ ......... the rack, centred ......... ][ undo ][ restart ]
struct LabSortLayout {

    static let height: CGFloat = 30
    static let backWidth: CGFloat = 28
    static let infoWidth: CGFloat = 56
    static let controlWidth: CGFloat = 30
    /// A tube's share of the bar: never narrower than this (a fingertip, ~9 mm on her bar), never wider than that.
    static let minPitch: CGFloat = 36
    static let maxPitch: CGFloat = 64
    /// The tube's mouth at rest, its length, and how far a lifted tube rises.
    static let rimY: CGFloat = 4.5
    static let tubeLength: CGFloat = 25
    static let lift: CGFloat = 4

    let width: CGFloat
    let count: Int

    var areaMinX: CGFloat { Self.backWidth + Self.infoWidth }
    var areaMaxX: CGFloat { width - 2 * Self.controlWidth - 6 }

    var pitch: CGFloat {
        guard count > 0 else { return Self.maxPitch }
        return min(Self.maxPitch, max(1, areaMaxX - areaMinX) / CGFloat(count))
    }

    var rackMinX: CGFloat { ((areaMinX + areaMaxX - pitch * CGFloat(count)) / 2).rounded() }
    var rackMaxX: CGFloat { rackMinX + pitch * CGFloat(count) }
    var rackMidX: CGFloat { (rackMinX + rackMaxX) / 2 }

    /// The middle of tube i, on the half point (whole pixels on the 2x bar).
    func centre(_ i: Int) -> CGFloat { ((rackMinX + pitch * (CGFloat(i) + 0.5)) * 2).rounded() / 2 }

    var tubeWidth: CGFloat { min(14, max(11.5, (pitch * 0.36 * 2).rounded() / 2)) }

    var backPill: NSRect { NSRect(x: 2, y: 3, width: 24, height: 24) }
    var undoPill: NSRect { NSRect(x: width - 2 * Self.controlWidth + 3, y: 3, width: 24, height: 24) }
    var restartPill: NSRect { NSRect(x: width - Self.controlWidth + 3, y: 3, width: 24, height: 24) }

    /// How many tubes fit a bar this wide at the smallest comfortable pitch.
    static func maxTubes(width: CGFloat) -> Int {
        max(4, Int(((width - 2 * controlWidth - 6) - (backWidth + infoWidth)) / minPitch))
    }

    enum Hit: Equatable { case back, undo, restart, tube(Int), none }

    func hit(_ x: CGFloat) -> Hit {
        if x < Self.backWidth { return .back }
        if x >= width - Self.controlWidth { return .restart }
        if x >= width - 2 * Self.controlWidth { return .undo }
        if count > 0, x >= rackMinX, x < rackMaxX {
            return .tube(min(count - 1, max(0, Int((x - rackMinX) / pitch))))
        }
        return .none
    }
}

// MARK: - Motion

/// The animations as a timeline on the view's clock. Nothing here draws; LabSortArt asks it where things are.
final class LabSortMotion {

    static let liftTime = 0.11
    static let flowTime = 0.24
    static let shakeTime = 0.32
    static let corkTime = 0.2
    static let sparkleTime = 0.75
    /// After the last cork lands, the celebration; taps cannot skip it for its first moments.
    static let celebrateDelay = 0.14
    static let celebrationTime = 2.4
    static let nextGuard = 0.6

    /// Out to the target and back: quicker for a neighbour, never more than 0.2 s for the far end of the bar.
    static func travelTime(_ distance: CGFloat) -> Double { min(0.2, max(0.09, Double(distance) / 2500)) }

    struct PourMove {
        let pour: LabSortEngine.Pour
        let start: Double
        let travel: Double
        /// How high it was lifted when the pour began.
        let fromLift: CGFloat

        var flowStart: Double { start + travel }
        var flowEnd: Double { flowStart + LabSortMotion.flowTime }
        var end: Double { flowEnd + travel }

        /// How much of the liquid has gone across, 0 ... 1.
        func flowed(at t: Double) -> CGFloat { CGFloat(min(max((t - flowStart) / LabSortMotion.flowTime, 0), 1)) }
    }

    enum Event: Equatable { case haptic(Bool), celebrate }

    private(set) var lifts: [Int: (from: CGFloat, to: CGFloat, start: Double)] = [:]
    private(set) var pours: [PourMove] = []
    private(set) var shakes: [Int: Double] = [:]
    /// When each new cork starts to drop (the moment its tube is full).
    private(set) var corks: [Int: Double] = [:]
    private(set) var celebration: Double?
    private(set) var confetti: [ConfettiPiece] = []
    private var confettiClock: Double = 0
    private var pending: [(at: Double, event: Event, tubes: [Int])] = []

    var hasPendingCelebration: Bool { pending.contains { $0.event == .celebrate } }

    static func ease(_ u: Double) -> CGFloat {
        let x = CGFloat(min(max(u, 0), 1))
        return x * x * (3 - 2 * x)
    }

    // MARK: Questions

    func liftValue(_ i: Int, at t: Double) -> CGFloat {
        guard let l = lifts[i] else { return 0 }
        let u = CGFloat(min(max((t - l.start) / Self.liftTime, 0), 1))
        return l.from + (l.to - l.from) * (1 - (1 - u) * (1 - u))
    }

    func shakeOffset(_ i: Int, at t: Double) -> CGFloat {
        guard let s = shakes[i], t >= s, t < s + Self.shakeTime else { return 0 }
        let u = (t - s) / Self.shakeTime
        return CGFloat(2.3 * sin(u * 3 * 2 * .pi) * (1 - u))
    }

    /// The pour tube i is part of (either end), while it still moves.
    func activePour(_ i: Int, at t: Double) -> PourMove? {
        pours.last { t < $0.end && ($0.pour.from == i || $0.pour.to == i) }
    }

    /// Anything still moving at `t`? (The view's clock runs only while this is true.)
    func busy(at t: Double) -> Bool {
        if !pending.isEmpty || !confetti.isEmpty { return true }
        if pours.contains(where: { t < $0.end }) { return true }
        if lifts.values.contains(where: { t < $0.start + Self.liftTime }) { return true }
        if shakes.values.contains(where: { t < $0 + Self.shakeTime }) { return true }
        if corks.values.contains(where: { t < $0 + Self.corkTime + Self.sparkleTime }) { return true }
        if let c = celebration, t < c + Self.celebrationTime { return true }
        return false
    }

    /// A tap may go on to the next level: the celebration has been up long enough (or was never animated).
    func acceptsNext(at t: Double) -> Bool {
        if let c = celebration { return t >= c + Self.nextGuard }
        return !hasPendingCelebration
    }

    // MARK: Starting things

    func lift(_ i: Int, to v: CGFloat, at t: Double) {
        lifts[i] = (liftValue(i, at: t), v, t)
    }

    func shake(_ i: Int, at t: Double) { shakes[i] = t }

    func pour(_ p: LabSortEngine.Pour, at t: Double, distance: CGFloat) {
        settle([p.from, p.to], at: t)
        let m = PourMove(pour: p, start: t, travel: Self.travelTime(distance), fromLift: liftValue(p.from, at: t))
        lifts[p.from] = (0, 0, t - Self.liftTime)              // the pour carries it now, and sets it down at home
        lifts[p.to] = (0, 0, t - Self.liftTime)
        pours.append(m)
        if p.completes {
            corks[p.to] = m.flowEnd
            pending.append((m.flowEnd + Self.corkTime, .haptic(true), [p.from, p.to]))
        }
        if p.solves {
            pending.append((m.flowEnd + Self.corkTime + Self.celebrateDelay, .celebrate, []))
        }
    }

    /// A new move touches these tubes: any pour still moving them jumps to its end (no cork drop, no haptic).
    func settle(_ tubes: [Int], at t: Double) {
        let hit = { (m: PourMove) in tubes.contains(m.pour.from) || tubes.contains(m.pour.to) }
        for m in pours where hit(m) {
            corks[m.pour.to] = nil
            pending.removeAll { e in e.event != .celebrate && e.tubes.contains(m.pour.to) }
        }
        pours.removeAll(where: hit)
    }

    func addConfetti(_ pieces: [ConfettiPiece], at t: Double) {
        if confetti.isEmpty { confettiClock = t }
        confetti += pieces
    }

    /// Everything jumps to where it ends (the bar went away, or undo / restart): no haptics, no confetti. A pending
    /// celebration counts as already over.
    func finishAll(at t: Double) {
        for (i, l) in lifts { lifts[i] = (l.to, l.to, t - Self.liftTime) }
        if hasPendingCelebration { celebration = t - Self.celebrationTime }
        else if let c = celebration, t < c + Self.celebrationTime { celebration = t - Self.celebrationTime }
        pours.removeAll()
        shakes.removeAll()
        corks.removeAll()
        pending.removeAll()
        confetti.removeAll()
    }

    /// A new screen: nothing carries over.
    func reset() {
        lifts.removeAll()
        pours.removeAll()
        shakes.removeAll()
        corks.removeAll()
        pending.removeAll()
        confetti.removeAll()
        celebration = nil
    }

    // MARK: Time

    /// Brings the timeline to `t`: returns what happened since (haptics, the celebration), each exactly once.
    func advance(to t: Double) -> [(at: Double, event: Event)] {
        var fired: [(at: Double, event: Event)] = []
        pending.sort { $0.at < $1.at }
        while let first = pending.first, first.at <= t {
            pending.removeFirst()
            fired.append((first.at, first.event))
            if first.event == .celebrate { celebration = first.at }
        }
        if !confetti.isEmpty, t > confettiClock {
            var left = t - confettiClock
            while left > 1e-9 {
                let dt = min(left, 1.0 / 30)
                MascotArt.step(&confetti, dt: CGFloat(dt))
                left -= dt
            }
        }
        confettiClock = max(confettiClock, t)
        pours.removeAll { t >= $0.end }
        shakes = shakes.filter { t < $0.value + Self.shakeTime }
        corks = corks.filter { t < $0.value + Self.corkTime + Self.sparkleTime }
        return fired
    }
}

// MARK: - The drawing

enum LabSortArt {

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    /// A small mark in every layer, so no two reagents rely on colour alone (colour-blind safe, and it shows how many
    /// layers of a colour there are).
    enum Mark { case heart, diamond, dot, plus, cross, triangle, ring, bar, square, pair }

    struct Reagent {
        let color: NSColor
        let mark: Mark
        /// Light enough that a dark mark reads on it (else a light one).
        let pale: Bool
    }

    /// Ten reagents, as far apart as colours get on the bar's black, each with its own mark.
    static let reagents: [Reagent] = [
        Reagent(color: rgb(0.96, 0.18, 0.26), mark: .heart, pale: false),      // red
        Reagent(color: rgb(0.20, 0.46, 1.00), mark: .diamond, pale: false),    // blue
        Reagent(color: rgb(1.00, 0.86, 0.16), mark: .dot, pale: true),         // yellow
        Reagent(color: rgb(0.16, 0.76, 0.30), mark: .plus, pale: false),       // green
        Reagent(color: rgb(0.64, 0.38, 1.00), mark: .cross, pale: false),      // violet
        Reagent(color: rgb(1.00, 0.53, 0.10), mark: .triangle, pale: true),    // orange
        Reagent(color: rgb(0.30, 0.90, 0.94), mark: .ring, pale: true),        // cyan
        Reagent(color: rgb(1.00, 0.44, 0.78), mark: .bar, pale: true),         // pink
        Reagent(color: rgb(0.95, 0.95, 0.97), mark: .square, pale: true),      // white
        Reagent(color: rgb(0.58, 0.34, 0.16), mark: .pair, pale: false),       // brown
    ]

    static func reagent(_ c: Int) -> Reagent { reagents[min(max(c, 0), reagents.count - 1)] }

    /// The club wall: the disco's deep purple.
    static let wallTop = rgb(0.05, 0.01, 0.10)
    static let wallBottom = rgb(0.13, 0.03, 0.20)
    static let accent = rgb(0.68, 0.42, 1.00)
    static let cork = rgb(0.84, 0.64, 0.42)
    static let corkDark = rgb(0.50, 0.33, 0.17)

    private static var gradients: [Int: CGGradient] = [:]

    /// Across the tube: lit from the left, shaded on the right, so the liquid reads as a cylinder.
    static func liquidGradient(_ c: Int) -> CGGradient {
        if let g = gradients[c] { return g }
        let base = reagent(c).color
        let colours = [base.blended(withFraction: 0.30, of: .white)!.cgColor, base.cgColor,
                       base.blended(withFraction: 0.30, of: .black)!.cgColor] as CFArray
        let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colours, locations: [0, 0.42, 1])!
        gradients[c] = g
        return g
    }

    // MARK: The whole bar

    static func draw(engine e: LabSortEngine, motion m: LabSortMotion, at t: Double, in b: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: b.minX, y: b.minY)
        let w = b.width, h = b.height
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: w, height: h)).addClip()
        drawWall(width: w, height: h)
        switch e.phase {
        case .title:
            drawTitle(e, width: w)
        case .playing, .solved:
            drawGame(e, m, t, width: w)
        }
        drawBackButton(LabSortLayout(width: w, count: 0).backPill)
    }

    static func drawWall(width w: CGFloat, height h: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let wall = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [wallTop.cgColor, wallBottom.cgColor] as CFArray, locations: [0, 1])!
        g.drawLinearGradient(wall, start: .zero, end: CGPoint(x: 0, y: h), options: [.drawsAfterEndLocation])
    }

    // MARK: The game

    static func drawGame(_ e: LabSortEngine, _ m: LabSortMotion, _ t: Double, width w: CGFloat) {
        let L = LabSortLayout(width: w, count: e.tubes.count)
        let celebrating = e.phase == .solved && m.celebration.map { t >= $0 } ?? (e.phase == .solved && !m.hasPendingCelebration)
        drawRack(L)
        drawInfo(e, celebrating: celebrating)
        if e.phase == .playing || !celebrating { drawControls(L, canUndo: e.canUndo, live: e.phase == .playing) }

        let moving = m.pours.filter { t < $0.end }
        let movingSources = Set(moving.map { $0.pour.from })
        for i in e.tubes.indices where !movingSources.contains(i) {
            let x = L.centre(i) + m.shakeOffset(i, at: t)
            let y = LabSortLayout.rimY - m.liftValue(i, at: t)
            drawTube(at: CGPoint(x: x, y: y), angle: 0, width: L.tubeWidth, layers: contents(i, e, m, t),
                     glow: e.selected == i && e.phase == .playing ? 1 : 0, cork: corkAge(i, e, m, t))
        }
        for p in moving where t >= p.flowStart && t < p.flowEnd { drawStream(p, L, e, m, t) }
        for p in moving {
            let pose = sourcePose(p, L, t)
            drawTube(at: pose.mouth, angle: pose.angle, width: L.tubeWidth, layers: contents(p.pour.from, e, m, t),
                     glow: 0, cork: nil)
        }
        if e.phase == .solved, celebrating, let c = m.celebration ?? Optional(t - LabSortMotion.celebrationTime) {
            MascotArt.drawConfetti(m.confetti)
            drawCelebration(e, L, age: t - c)
        } else {
            MascotArt.drawConfetti(m.confetti)
        }
    }

    /// What tube i holds at `t`, bottom up, as (colour, how much of a layer): mid-pour the poured layers drain from
    /// one tube and rise in the other.
    static func contents(_ i: Int, _ e: LabSortEngine, _ m: LabSortMotion, _ t: Double) -> [(colour: Int, amount: CGFloat)] {
        var units = e.tubes[i].map { (colour: $0, amount: CGFloat(1)) }
        guard let p = m.activePour(i, at: t) else { return units }
        let f = p.flowed(at: t)
        guard f < 1 else { return units }
        let a = CGFloat(p.pour.amount) * f
        if p.pour.to == i {
            units = p.pour.targetBefore.map { (colour: $0, amount: CGFloat(1)) }
            var left = a
            while left > 0.001 {
                units.append((p.pour.colour, min(1, left)))
                left -= 1
            }
        } else {
            units = p.pour.sourceBefore.map { (colour: $0, amount: CGFloat(1)) }
            var left = a
            while left > 0.001, let last = units.last {
                let take = min(last.amount, left)
                units[units.count - 1].amount -= take
                left -= take
                if units[units.count - 1].amount <= 0.001 { units.removeLast() }
            }
        }
        return units
    }

    /// Seconds since tube i's cork started to drop (nil: no cork). A full tube that is not mid-pour has its cork.
    static func corkAge(_ i: Int, _ e: LabSortEngine, _ m: LabSortMotion, _ t: Double) -> Double? {
        guard LabSortRules.isComplete(e.tubes[i]) else { return nil }
        if let p = m.activePour(i, at: t), p.pour.to == i, t < p.flowEnd { return nil }
        if let c = m.corks[i] { return t >= c ? t - c : nil }
        return 10
    }

    // MARK: The pour

    static let pourAngle: CGFloat = 62 * .pi / 180

    /// The pouring tube's mouth and tilt at `t`: out from its place (lifted), over to the target, tilted so its lip
    /// is over the target's mouth; then back home and upright.
    static func sourcePose(_ p: LabSortMotion.PourMove, _ L: LabSortLayout, _ t: Double) -> (mouth: CGPoint, angle: CGFloat) {
        let home = CGPoint(x: L.centre(p.pour.from), y: LabSortLayout.rimY - p.fromLift)
        let rest = CGPoint(x: L.centre(p.pour.from), y: LabSortLayout.rimY)
        let over = pourMouth(p.pour, L)
        let tilt = over.angle
        let pose: (mouth: CGPoint, angle: CGFloat)
        if t < p.flowStart {
            let k = LabSortMotion.ease((t - p.start) / p.travel)
            pose = (lerp(home, over.mouth, k), tilt * k)
        } else if t < p.flowEnd {
            let f = p.flowed(at: t)
            pose = (over.mouth, tilt * (1 + 0.04 * sin(f * .pi)))   // tips a touch further as it empties
        } else {
            let k = LabSortMotion.ease((t - p.flowEnd) / p.travel)
            pose = (lerp(over.mouth, rest, k), tilt * (1 - k))
        }
        return (onBar(pose.mouth, angle: pose.angle, width: L.tubeWidth), pose.angle)
    }

    /// Keeps a tilting tube on the bar: the top corner of its lip under the top edge, its round end no lower than
    /// when it stands in the rack.
    static func onBar(_ mouth: CGPoint, angle: CGFloat, width tw: CGFloat) -> CGPoint {
        let a = abs(angle), r = tw / 2, len = LabSortLayout.tubeLength
        let highest = 0.5 + (r + 0.8) * sin(a)
        let lowest = LabSortLayout.rimY + len - ((len - r) * cos(a) + r)
        return CGPoint(x: mouth.x, y: min(max(mouth.y, highest), max(lowest, highest)))
    }

    /// Where the pouring tube's mouth goes and its tilt: the lip (the low corner of its mouth) just inside the target's
    /// mouth, the tube leaning back toward where it came from, its top corner still under the bar's top edge.
    static func pourMouth(_ p: LabSortEngine.Pour, _ L: LabSortLayout) -> (mouth: CGPoint, angle: CGFloat, lip: CGPoint) {
        let side: CGFloat = L.centre(p.to) >= L.centre(p.from) ? 1 : -1
        let a = pourAngle
        let r = L.tubeWidth / 2
        let rim = r + 0.8
        let mouthY = 0.6 + rim * sin(a)
        let lipX = L.centre(p.to) - side * 1.2
        let mouth = CGPoint(x: lipX - side * r * cos(a), y: mouthY)
        let lip = CGPoint(x: lipX, y: mouthY + r * sin(a))
        return (mouth, side * a, lip)
    }

    static func lerp(_ a: CGPoint, _ b: CGPoint, _ k: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
    }

    /// The stream: a thin line of the colour from the lip down to the surface in the target.
    static func drawStream(_ p: LabSortMotion.PourMove, _ L: LabSortLayout, _ e: LabSortEngine, _ m: LabSortMotion, _ t: Double) {
        let lip = pourMouth(p.pour, L).lip
        let held = contents(p.pour.to, e, m, t).reduce(CGFloat(0)) { $0 + $1.amount }
        let surface = LabSortLayout.rimY + liquidTop(volume: held, width: L.tubeWidth)
        let f = p.flowed(at: t)
        // it reaches down in the first moments and its tail falls away at the end
        let head = min(1, f / 0.18), tail = max(0, (f - 0.82) / 0.18)
        let y0 = lip.y + (surface - lip.y) * tail, y1 = lip.y + (surface - lip.y) * head
        guard y1 > y0 + 0.3 else { return }
        let base = reagent(p.pour.colour).color
        let s = NSBezierPath()
        s.move(to: NSPoint(x: lip.x, y: y0))
        s.line(to: NSPoint(x: lip.x, y: y1))
        s.lineCapStyle = .round
        base.setStroke(); s.lineWidth = 1.7; s.stroke()
        base.blended(withFraction: 0.5, of: .white)!.withAlphaComponent(0.8).setStroke(); s.lineWidth = 0.6; s.stroke()
    }

    // MARK: A tube

    static let glassThickness: CGFloat = 1.0
    /// Liquid never comes higher than this below the mouth (the rim and a little headroom).
    static let headroom: CGFloat = 3.6

    /// The outline of a test tube hanging down from the middle of its mouth at (0, 0): straight sides, round bottom.
    static func tubePath(width tw: CGFloat, length len: CGFloat, top: CGFloat) -> NSBezierPath {
        let r = tw / 2, k: CGFloat = 0.5523, cy = len - r
        let p = NSBezierPath()
        p.move(to: NSPoint(x: -r, y: top))
        p.line(to: NSPoint(x: -r, y: cy))
        p.curve(to: NSPoint(x: 0, y: len), controlPoint1: NSPoint(x: -r, y: cy + k * r), controlPoint2: NSPoint(x: -k * r, y: len))
        p.curve(to: NSPoint(x: r, y: cy), controlPoint1: NSPoint(x: k * r, y: len), controlPoint2: NSPoint(x: r, y: cy + k * r))
        p.line(to: NSPoint(x: r, y: top))
        p.close()
        return p
    }

    /// Layer heights: the bottom layer sits in the round end, so it is drawn taller to look as big as the others.
    static func layerHeights(width tw: CGFloat) -> (bottom: CGFloat, other: CGFloat) {
        let inner = tw / 2 - glassThickness
        let total = LabSortLayout.tubeLength - glassThickness - headroom
        let extra = 0.215 * inner
        let other = (total - extra) / CGFloat(LabSortRules.capacity)
        return (other + extra, other)
    }

    /// How far below the mouth the liquid's surface is, for `volume` layers.
    static func liquidTop(volume v: CGFloat, width tw: CGFloat) -> CGFloat {
        let (b, o) = layerHeights(width: tw)
        let height = v <= 1 ? v * b : b + (v - 1) * o
        return LabSortLayout.tubeLength - glassThickness - height
    }

    /// One tube: mouth at `at` (its middle), tilted by `angle`, with its liquid, a glow when lifted, its cork.
    static func drawTube(at c: CGPoint, angle: CGFloat, width tw: CGFloat, layers: [(colour: Int, amount: CGFloat)],
                         glow: CGFloat, cork: Double?) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let len = LabSortLayout.tubeLength, r = tw / 2
        g.saveGState()
        g.translateBy(x: c.x, y: c.y)
        if angle != 0 { g.rotate(by: angle) }

        let outline = tubePath(width: tw, length: len, top: 0.6)
        if glow > 0 {
            // lifted: a soft light around it
            for (lw, a) in [(7.0, 0.07), (4.6, 0.12), (2.6, 0.22)] as [(CGFloat, CGFloat)] {
                NSColor(srgbRed: 1, green: 0.93, blue: 0.75, alpha: a * glow).setStroke()
                outline.lineWidth = lw
                outline.stroke()
            }
        }
        // the glass, seen through
        NSColor(srgbRed: 0.75, green: 0.80, blue: 1.0, alpha: 0.10).setFill()
        outline.fill()

        // the liquid, inside the glass
        let ri = r - glassThickness
        let inner = tubePath(width: 2 * ri, length: len - glassThickness, top: 1.2)
        let (bottomH, otherH) = layerHeights(width: tw)
        let floorY = len - glassThickness
        var volume: CGFloat = 0
        func y(_ v: CGFloat) -> CGFloat { floorY - (v <= 1 ? v * bottomH : bottomH + (v - 1) * otherH) }
        if !layers.isEmpty {
            NSGraphicsContext.saveGraphicsState()
            inner.addClip()
            for (k, l) in layers.enumerated() {
                let y0 = k == 0 ? floorY + 1 : y(volume), y1 = y(volume + l.amount)
                g.saveGState()
                g.clip(to: CGRect(x: -r, y: y1, width: tw, height: max(0, y0 - y1)))
                g.drawLinearGradient(liquidGradient(l.colour), start: CGPoint(x: -ri, y: 0), end: CGPoint(x: ri, y: 0), options: [])
                g.restoreGState()
                if l.amount > 0.6 {
                    let mid = (y(volume) + y(volume + 1)) / 2 + (k == 0 ? 0.6 : 0)
                    let rg = reagent(l.colour)
                    drawMark(rg.mark, at: CGPoint(x: 0.3, y: mid), size: min(3.6, otherH * 0.74),
                             color: rg.pale ? NSColor(white: 0, alpha: 0.36) : NSColor(white: 1, alpha: 0.6))
                }
                if k + 1 < layers.count, layers[k + 1].colour != l.colour {
                    NSColor(white: 0, alpha: 0.32).setFill()
                    NSRect(x: -r, y: y1 - 0.25, width: tw, height: 0.5).fill()
                }
                volume += l.amount
            }
            // the meniscus: the surface curves up against the glass, catching the light
            let top = y(volume), base = reagent(layers[layers.count - 1].colour).color
            let men = NSBezierPath()
            men.move(to: NSPoint(x: -ri, y: top - 0.9))
            men.curve(to: NSPoint(x: ri, y: top - 0.9), controlPoint1: NSPoint(x: -ri * 0.45, y: top + 0.55),
                      controlPoint2: NSPoint(x: ri * 0.45, y: top + 0.55))
            men.line(to: NSPoint(x: ri, y: top + 0.6))
            men.line(to: NSPoint(x: -ri, y: top + 0.6))
            men.close()
            base.setFill(); men.fill()
            let edge = NSBezierPath()
            edge.move(to: NSPoint(x: -ri, y: top - 0.9))
            edge.curve(to: NSPoint(x: ri, y: top - 0.9), controlPoint1: NSPoint(x: -ri * 0.45, y: top + 0.55),
                       controlPoint2: NSPoint(x: ri * 0.45, y: top + 0.55))
            base.blended(withFraction: 0.55, of: .white)!.setStroke()
            edge.lineWidth = 0.7
            edge.stroke()
            NSGraphicsContext.restoreGraphicsState()
        }

        // the glass in front: outline, the lip, a highlight down the left
        NSColor(srgbRed: 0.88, green: 0.90, blue: 1.0, alpha: 0.62).setStroke()
        outline.lineWidth = 0.9
        outline.stroke()
        NSColor.white.withAlphaComponent(0.42).setFill()
        NSBezierPath(roundedRect: NSRect(x: -r + 1.5, y: 2.6, width: 1.1, height: len - r - 4), xRadius: 0.55, yRadius: 0.55).fill()
        NSColor.white.withAlphaComponent(0.25).setFill()
        NSBezierPath(roundedRect: NSRect(x: r - 2.4, y: len - r + 0.8, width: 1, height: 1.6), xRadius: 0.5, yRadius: 0.5).fill()
        let lip = NSBezierPath(roundedRect: NSRect(x: -r - 0.8, y: -0.2, width: tw + 1.6, height: 1.9), xRadius: 0.95, yRadius: 0.95)
        NSColor(srgbRed: 0.85, green: 0.88, blue: 1.0, alpha: 0.30).setFill(); lip.fill()
        NSColor(srgbRed: 0.92, green: 0.94, blue: 1.0, alpha: 0.75).setStroke(); lip.lineWidth = 0.6; lip.stroke()

        if let age = cork { drawCork(width: tw, age: age) }
        g.restoreGState()
    }

    /// A cork pushed into the mouth: it drops in, and sparkles pop around it.
    static func drawCork(width tw: CGFloat, age: Double) {
        let u = CGFloat(min(max(age / LabSortMotion.corkTime, 0), 1))
        let drop = 7 * (1 - u * u)                                       // falls, faster as it goes
        let alpha = min(1, 0.25 + u * 2)
        let r = tw / 2
        let plug = NSBezierPath(rect: NSRect(x: -r + 1.6, y: -0.5 - drop, width: tw - 3.2, height: 3.4))
        let cap = NSBezierPath(roundedRect: NSRect(x: -r + 0.3, y: -3.1 - drop, width: tw - 0.6, height: 3.0), xRadius: 1.1, yRadius: 1.1)
        cork.withAlphaComponent(alpha).setFill()
        plug.fill(); cap.fill()
        corkDark.withAlphaComponent(0.85 * alpha).setStroke()
        plug.lineWidth = 0.5; plug.stroke()
        cap.lineWidth = 0.6; cap.stroke()
        corkDark.withAlphaComponent(0.55 * alpha).setFill()
        for (dx, dy) in [(-2.6, -1.9), (0.4, -2.3), (2.7, -1.5), (-1.2, -0.9), (1.6, 0.6)] as [(CGFloat, CGFloat)] {
            NSBezierPath(ovalIn: NSRect(x: dx - 0.35, y: dy - 0.35 - drop, width: 0.7, height: 0.7)).fill()
        }
        NSColor.white.withAlphaComponent(0.45 * alpha).setFill()
        NSRect(x: -r + 1.2, y: -2.6 - drop, width: tw - 2.4, height: 0.5).fill()
        if age < Double(LabSortMotion.corkTime + LabSortMotion.sparkleTime) {
            MascotArt.drawSparkles(age: CGFloat(age - LabSortMotion.corkTime * 0.5), feet: CGPoint(x: 0, y: 12.5), scale: 0.72)
        }
    }

    static func drawMark(_ mark: Mark, at c: CGPoint, size s: CGFloat, color: NSColor) {
        color.setFill()
        color.setStroke()
        switch mark {
        case .heart:
            MascotArt.heartPath(center: CGPoint(x: c.x, y: c.y - s * 0.04), size: s * 1.05).fill()
        case .diamond:
            let p = NSBezierPath()
            p.move(to: NSPoint(x: c.x, y: c.y - s * 0.5)); p.line(to: NSPoint(x: c.x + s * 0.42, y: c.y))
            p.line(to: NSPoint(x: c.x, y: c.y + s * 0.5)); p.line(to: NSPoint(x: c.x - s * 0.42, y: c.y))
            p.close(); p.fill()
        case .dot:
            NSBezierPath(ovalIn: NSRect(x: c.x - s * 0.36, y: c.y - s * 0.36, width: s * 0.72, height: s * 0.72)).fill()
        case .plus:
            NSRect(x: c.x - s * 0.48, y: c.y - s * 0.13, width: s * 0.96, height: s * 0.26).fill()
            NSRect(x: c.x - s * 0.13, y: c.y - s * 0.48, width: s * 0.26, height: s * 0.96).fill()
        case .cross:
            let p = NSBezierPath()
            let d = s * 0.36
            p.move(to: NSPoint(x: c.x - d, y: c.y - d)); p.line(to: NSPoint(x: c.x + d, y: c.y + d))
            p.move(to: NSPoint(x: c.x + d, y: c.y - d)); p.line(to: NSPoint(x: c.x - d, y: c.y + d))
            p.lineWidth = s * 0.26; p.lineCapStyle = .butt; p.stroke()
        case .triangle:
            let p = NSBezierPath()
            p.move(to: NSPoint(x: c.x, y: c.y - s * 0.48)); p.line(to: NSPoint(x: c.x + s * 0.5, y: c.y + s * 0.4))
            p.line(to: NSPoint(x: c.x - s * 0.5, y: c.y + s * 0.4)); p.close(); p.fill()
        case .ring:
            let p = NSBezierPath(ovalIn: NSRect(x: c.x - s * 0.34, y: c.y - s * 0.34, width: s * 0.68, height: s * 0.68))
            p.lineWidth = s * 0.2; p.stroke()
        case .bar:
            NSRect(x: c.x - s * 0.14, y: c.y - s * 0.5, width: s * 0.28, height: s).fill()
        case .square:
            NSRect(x: c.x - s * 0.32, y: c.y - s * 0.32, width: s * 0.64, height: s * 0.64).fill()
        case .pair:
            for dx in [-0.27, 0.27] as [CGFloat] {
                NSBezierPath(ovalIn: NSRect(x: c.x + dx * s - s * 0.2, y: c.y - s * 0.2, width: s * 0.4, height: s * 0.4)).fill()
            }
        }
    }

    // MARK: The rack, the numbers, the buttons

    static func drawRack(_ L: LabSortLayout) {
        guard L.count > 0 else { return }
        let x0 = L.rackMinX + L.pitch * 0.5 - L.tubeWidth / 2 - 6, x1 = L.rackMaxX - L.pitch * 0.5 + L.tubeWidth / 2 + 6
        // two posts and a rail behind the tubes, and the bench under them
        let frame = rgb(0.60, 0.48, 0.82, 0.22)
        frame.setFill()
        NSBezierPath(roundedRect: NSRect(x: x0, y: 16.5, width: x1 - x0, height: 3), xRadius: 1, yRadius: 1).fill()
        NSBezierPath(roundedRect: NSRect(x: x0, y: 13.5, width: 2.4, height: 16.5), xRadius: 1, yRadius: 1).fill()
        NSBezierPath(roundedRect: NSRect(x: x1 - 2.4, y: 13.5, width: 2.4, height: 16.5), xRadius: 1, yRadius: 1).fill()
        rgb(0.80, 0.70, 1.0, 0.30).setFill()
        NSRect(x: x0 + 1, y: 16.5, width: x1 - x0 - 2, height: 0.6).fill()
    }

    static func text(_ s: String, x: CGFloat, y: CGFloat, size: CGFloat, weight: NSFont.Weight = .semibold,
                     color: NSColor = .white, align: CGFloat = 0, mono: Bool = false) -> CGFloat {
        let font = mono ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let w = (s as NSString).size(withAttributes: attrs).width
        (s as NSString).draw(at: NSPoint(x: x - w * align, y: y), withAttributes: attrs)
        return w
    }

    static func textWidth(_ s: String, size: CGFloat, weight: NSFont.Weight = .semibold) -> CGFloat {
        (s as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).width
    }

    /// The level and the pours so far, at the left after the back button.
    static func drawInfo(_ e: LabSortEngine, celebrating: Bool) {
        let lv = celebrating ? (e.result?.level ?? e.level) : e.level
        let n = celebrating ? (e.result?.moves ?? e.moves) : e.moves
        _ = text("Level \(lv)", x: 32, y: 3.2, size: 10.5, weight: .bold, color: NSColor.white.withAlphaComponent(0.95), mono: true)
        _ = text(n == 1 ? "1 move" : "\(n) moves", x: 32, y: 15.6, size: 9, weight: .medium,
                 color: NSColor.white.withAlphaComponent(0.6), mono: true)
    }

    static func pill(_ r: NSRect, alpha: CGFloat = 1) {
        let p = NSBezierPath(roundedRect: r, xRadius: 7, yRadius: 7)
        NSColor.white.withAlphaComponent(0.13 * alpha).setFill(); p.fill()
        NSColor.white.withAlphaComponent(0.16 * alpha).setStroke(); p.lineWidth = 0.5; p.stroke()
    }

    static func drawBackButton(_ r: NSRect) {
        pill(r)
        let c = CGPoint(x: r.midX, y: r.midY)
        let p = NSBezierPath()
        p.move(to: NSPoint(x: c.x + 2.6, y: c.y - 5.5))
        p.line(to: NSPoint(x: c.x - 2.8, y: c.y))
        p.line(to: NSPoint(x: c.x + 2.6, y: c.y + 5.5))
        p.lineWidth = 2.2; p.lineCapStyle = .round; p.lineJoinStyle = .round
        NSColor.white.withAlphaComponent(0.9).setStroke(); p.stroke()
    }

    /// An arc of a circle as a polyline (y-down angles: 0 = right, 90 = down), unambiguous in any host.
    static func arc(_ c: CGPoint, _ r: CGFloat, from a0: CGFloat, to a1: CGFloat) -> NSBezierPath {
        let p = NSBezierPath()
        let n = 18
        for k in 0...n {
            let a = (a0 + (a1 - a0) * CGFloat(k) / CGFloat(n)) * .pi / 180
            let q = NSPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
            if k == 0 { p.move(to: q) } else { p.line(to: q) }
        }
        return p
    }

    static func arrowHead(at tip: CGPoint, pointing a: CGFloat, size s: CGFloat) -> NSBezierPath {
        let rad = a * .pi / 180, back = rad + .pi
        let p = NSBezierPath()
        p.move(to: NSPoint(x: tip.x + s * cos(back - 0.62), y: tip.y + s * sin(back - 0.62)))
        p.line(to: tip)
        p.line(to: NSPoint(x: tip.x + s * cos(back + 0.62), y: tip.y + s * sin(back + 0.62)))
        return p
    }

    static func drawControls(_ L: LabSortLayout, canUndo: Bool, live: Bool) {
        let ink = NSColor.white.withAlphaComponent(0.9)
        // undo: a hook arrow back to the left
        let u = L.undoPill, ua: CGFloat = canUndo && live ? 1 : 0.32
        pill(u, alpha: max(ua, 0.6))
        let uc = CGPoint(x: u.midX + 1.6, y: u.midY + 1.2)
        let hook = arc(uc, 4.6, from: 180, to: 400)
        hook.lineWidth = 1.8; hook.lineCapStyle = .round; hook.lineJoinStyle = .round
        ink.withAlphaComponent(0.9 * ua).setStroke(); hook.stroke()
        let uh = arrowHead(at: CGPoint(x: uc.x - 4.6, y: uc.y + 0.9), pointing: 90, size: 3.1)
        uh.lineWidth = 1.8; uh.lineCapStyle = .round; uh.lineJoinStyle = .round; uh.stroke()
        // restart: a circle arrow
        let r = L.restartPill, ra: CGFloat = live ? 1 : 0.32
        pill(r, alpha: max(ra, 0.6))
        let rc = CGPoint(x: r.midX, y: r.midY + 0.3)
        let loop = arc(rc, 5.0, from: -60, to: 225)
        loop.lineWidth = 1.8; loop.lineCapStyle = .round
        ink.withAlphaComponent(0.9 * ra).setStroke(); loop.stroke()
        let end = CGPoint(x: rc.x + 5.0 * cos(-60 * .pi / 180), y: rc.y + 5.0 * sin(-60 * .pi / 180))
        let rh = arrowHead(at: CGPoint(x: end.x + 0.6, y: end.y - 0.4), pointing: 20, size: 3.1)
        rh.lineWidth = 1.8; rh.lineCapStyle = .round; rh.lineJoinStyle = .round; rh.stroke()
    }

    // MARK: The celebration

    /// Confetti from the mouth of every corked tube, in its own colour.
    static func bursts(_ e: LabSortEngine, _ L: LabSortLayout, random: () -> CGFloat) -> [ConfettiPiece] {
        var pieces: [ConfettiPiece] = []
        for (i, t) in e.tubes.enumerated() where LabSortRules.isComplete(t) {
            let base = reagent(t[0]).color
            for k in 0..<9 {
                let c = k % 3 == 2 ? base.blended(withFraction: 0.5, of: .white)! : base
                pieces.append(ConfettiPiece(x: L.centre(i) + (random() - 0.5) * 6, y: LabSortLayout.rimY,
                                            vx: (random() - 0.5) * 150, vy: -(12 + random() * 34),
                                            rot: random() * 6.28, vrot: (random() - 0.5) * 16,
                                            color: c, size: 2.0 + random() * 1.4))
            }
        }
        return pieces
    }

    static func backOut(_ x: CGFloat) -> CGFloat {
        let u = min(max(x, 0), 1) - 1
        return 1 + u * u * (2.7 * u + 1.7)
    }

    /// The card says what she did ("Level 7 ✓  23 moves · best!") and what a tap does; the mug pops up beside it,
    /// cheering, then stands there smiling.
    static func card(_ e: LabSortEngine, _ L: LabSortLayout) -> (rect: NSRect, title: String, detail: String, hint: String) {
        let r = e.result
        let lv = r?.level ?? max(1, e.level - 1), n = r?.moves ?? e.moves
        let title = "Level \(lv) ✓"
        var detail = n == 1 ? "1 move" : "\(n) moves"
        if let prev = r?.previousBest {
            detail += n < prev ? " · new best!" : " · best \(prev)"
        }
        let hint = "tap for level \(lv + 1) ›"
        let wTitle = textWidth(title, size: 12.5, weight: .heavy)
        let wDetail = textWidth(detail, size: 10.5, weight: .semibold)
        let wHint = textWidth(hint, size: 10.5, weight: .medium)
        let cw = (12 + wTitle + 12 + wDetail + 14 + wHint + 14).rounded(.up)
        let room = L.areaMaxX - L.areaMinX
        let x = (L.areaMinX + (room - cw - 34) / 2).rounded()
        return (NSRect(x: max(L.areaMinX, x), y: 4, width: cw, height: 22), title, detail, hint)
    }

    static func drawCelebration(_ e: LabSortEngine, _ L: LabSortLayout, age: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let (r, title, detail, hint) = card(e, L)
        let pop = CGFloat(min(max(age / 0.35, 0), 1))
        let k = 0.6 + 0.4 * backOut(pop)
        g.saveGState()
        g.translateBy(x: r.midX, y: r.midY); g.scaleBy(x: k, y: k); g.translateBy(x: -r.midX, y: -r.midY)
        g.setAlpha(min(1, pop * 1.6))
        let box = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        NSColor.black.withAlphaComponent(0.78).setFill(); box.fill()
        accent.withAlphaComponent(0.95).setStroke(); box.lineWidth = 1; box.stroke()
        var x = r.minX + 12
        x += text(title, x: x, y: r.midY - 8.2, size: 12.5, weight: .heavy, color: .white) + 12
        x += text(detail, x: x, y: r.midY - 6.9, size: 10.5, weight: .semibold,
                  color: rgb(0.80, 1.0, 0.82), mono: true) + 14
        _ = text(hint, x: x, y: r.midY - 6.9, size: 10.5, weight: .medium, color: NSColor.white.withAlphaComponent(0.62))
        g.restoreGState()

        // the mug pops up beside the card and cheers
        var pose = MascotPose()
        pose.outfit = Wardrobe.current
        pose.headphones = Wardrobe.headphones
        let rise = backOut(CGFloat(min(max((age - 0.12) / 0.4, 0), 1)))
        let cheering = age < 2.0
        pose.mood = cheering ? .excited : .happy
        if cheering && age > 0.3 {
            pose.wave = CGPoint(x: min(1, CGFloat(age - 0.3) * 4), y: CGFloat(sin((age - 0.3) * 11)))
            let hop = (age - 0.55).truncatingRemainder(dividingBy: 0.5)
            if age > 0.55 && age < 1.8 && hop < 0.3 { pose.lift = CGFloat(3 * sin(hop / 0.3 * .pi)) }
        }
        let feet = CGPoint(x: r.maxX + 17, y: 29.2 + 24 * (1 - rise))
        MascotArt.draw(pose, feet: feet, height: 16)
        if age < 1.0 { MascotArt.drawSparkles(age: CGFloat(age - 0.2), feet: CGPoint(x: feet.x, y: 27), scale: 0.8) }
    }

    // MARK: The title

    static func drawTitle(_ e: LabSortEngine, width w: CGFloat) {
        let tw = text("🧪 Lab Sort", x: 34, y: 6.6, size: 13, weight: .heavy)
        let subX = 34 + tw + 8
        let sw = text("one colour per tube", x: subX, y: 8.6, size: 10.5, weight: .medium,
                      color: NSColor.white.withAlphaComponent(0.62))
        // where she is: the level, and what a tap does
        let go = e.level == 1 && !e.hasRackInProgress ? "tap to start ›" : "tap to continue ›"
        let lv = "Level \(e.level)"
        let wl = textWidth(lv, size: 11.5, weight: .heavy), wg = textWidth(go, size: 10.5, weight: .medium)
        let pw = (12 + wl + 9 + wg + 12).rounded(.up)
        let p = NSRect(x: w - 6 - pw, y: 4, width: pw, height: 22)
        let box = NSBezierPath(roundedRect: p, xRadius: 11, yRadius: 11)
        NSColor.black.withAlphaComponent(0.5).setFill(); box.fill()
        accent.withAlphaComponent(0.95).setStroke(); box.lineWidth = 1; box.stroke()
        _ = text(lv, x: p.minX + 12, y: p.midY - 7.6, size: 11.5, weight: .heavy, mono: true)
        _ = text(go, x: p.minX + 12 + wl + 9, y: p.midY - 6.9, size: 10.5, weight: .medium,
                 color: NSColor.white.withAlphaComponent(0.7))
        if e.solvedCount > 0 {
            _ = text("\(e.solvedCount) solved", x: p.minX - 10, y: 9.4, size: 9, weight: .medium,
                     color: NSColor.white.withAlphaComponent(0.45), align: 1, mono: true)
        }
        // a little rack of sorted tubes and the mug, in the room between
        let free0 = subX + sw + 16, free1 = p.minX - (e.solvedCount > 0 ? 64 : 14)
        let demo: [Int] = [0, 2, 1, 3, 7]
        let fits = max(0, min(demo.count, Int((free1 - free0 - 34) / 26)))
        guard fits >= 2 else { return }
        let span = CGFloat(fits) * 26 + 34
        let x0 = ((free0 + free1 - span) / 2).rounded()
        for k in 0..<fits {
            let c = demo[k]
            drawTube(at: CGPoint(x: x0 + 13 + CGFloat(k) * 26, y: LabSortLayout.rimY), angle: 0, width: 12,
                     layers: Array(repeating: (colour: c, amount: CGFloat(1)), count: LabSortRules.capacity), glow: 0, cork: 10)
        }
        var pose = MascotPose()
        pose.mood = .happy
        pose.look = -0.6
        pose.outfit = Wardrobe.current
        pose.headphones = Wardrobe.headphones
        MascotArt.draw(pose, feet: CGPoint(x: x0 + CGFloat(fits) * 26 + 20, y: 29.2), height: 16)
    }
}

// MARK: - The view

/// The game on the bar. Hosted FULL BAR (placement 1); lays itself out from its bounds (572...1000 pt wide, 30 tall).
/// It takes its own taps (target/action are its own: do not replace them). The first 28 pt are the back button.
final class LabSortView: NSButton {

    /// Her bar measured 1004 pt; the game gets about this much of it.
    static let preferredWidth: CGFloat = 988
    /// The clock's rate while something moves.
    static let fps: Double = 60

    let engine: LabSortEngine
    let motion = LabSortMotion()

    /// The back button (the ‹ at the left end), at any time. The rack in progress is saved.
    var onExit: (() -> Void)?
    /// Every tap (so the app's idle clock knows she is playing).
    var onTouch: (() -> Void)?
    /// true = firm (a tube corked, a level solved), false = light (lift, pour, undo, restart, next).
    var onHaptic: ((Bool) -> Void)?
    /// The clock; previews replace it and call tick() themselves.
    var now: () -> CFTimeInterval = { CACurrentMediaTime() }
    /// For the confetti (previews make it repeatable).
    var random: () -> CGFloat = { .random(in: 0...1) }

    /// Set while the game is not on screen: no timers at all (anything moving jumps to its end).
    var paused = true {
        didSet {
            guard paused != oldValue else { return }
            if paused { motion.finishAll(at: now()) }
            updateTimer()
            needsDisplay = true
        }
    }

    /// The clock is running (only ever while something moves).
    var isTicking: Bool { timer != nil }
    /// The running clock's period (nil: none). For the preview.
    var frameInterval: TimeInterval? { timer?.timeInterval }
    /// Frames really drawn, and clock ticks, since the view was made (the only way to know on the real bar that it
    /// was shown: an item too wide for the bar is silently left out and draws nothing).
    private(set) var framesDrawn = 0
    private(set) var ticks = 0

    private var timer: Timer?
    private var saidNoPosition = false

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { false }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: LabSortLayout.height) }

    init(defaults: UserDefaults = .standard, log: @escaping (String) -> Void = { Log.write($0) }) {
        engine = LabSortEngine(defaults: defaults, log: log)
        super.init(frame: NSRect(x: 0, y: 0, width: Self.preferredWidth, height: LabSortLayout.height))
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
    }

    required init?(coder: NSCoder) { fatalError("LabSortView is made in code") }

    deinit { timer?.invalidate() }

    /// The title screen again (the menu can call this when it opens the game; leaving does it too).
    func showTitle() {
        motion.reset()
        engine.toTitle()
        updateTimer()
        needsDisplay = true
    }

    var layout: LabSortLayout { LabSortLayout(width: bounds.width, count: engine.tubes.count) }

    /// The width to plan a new level for: the real one once the bar has laid us out.
    private var roomWidth: CGFloat { bounds.width >= 300 ? bounds.width : Self.preferredWidth }

    // MARK: Taps (on the RELEASE: the button's action, with the position in the current event)

    @objc private func tapped() {
        let e = NSApp.currentEvent
        if let x = Self.x(of: e, in: self) {
            tap(atX: x)
            return
        }
        if !saidNoPosition {
            saidNoPosition = true
            engine.log("labsort: a tap without a position (event type \(e.map { String($0.type.rawValue) } ?? "none"))")
        }
        // no position: the title and the solved card still work (a tap anywhere), the rack needs to know where
        if engine.phase != .playing { tap(atX: bounds.midX) }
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

    /// What a tap at x does (the action calls this; so does the preview).
    func tap(atX x: CGFloat) {
        onTouch?()
        let t = now()
        advance(to: t)
        let L = layout
        let hit = L.hit(x)
        if hit == .back {
            leave()
            return
        }
        switch engine.phase {
        case .title:
            engine.maxTubes = LabSortLayout.maxTubes(width: roomWidth)
            engine.begin()
            motion.reset()
            onHaptic?(false)
        case .solved:
            guard motion.acceptsNext(at: t) else { break }
            engine.maxTubes = LabSortLayout.maxTubes(width: roomWidth)
            engine.next()
            motion.reset()
            onHaptic?(false)
        case .playing:
            switch hit {
            case .undo:
                motion.finishAll(at: t)
                if engine.undo() { settleLifts(at: t); onHaptic?(false) }
            case .restart:
                motion.finishAll(at: t)
                engine.restart()
                settleLifts(at: t)
                onHaptic?(false)
            case .tube(let i):
                handle(engine.tap(tube: i), at: t, layout: L)
            case .none, .back:
                if let s = engine.selected, engine.putDown() { motion.lift(s, to: 0, at: t) }
            }
        }
        if paused { motion.finishAll(at: t) }
        updateTimer()
        needsDisplay = true
    }

    private func handle(_ o: LabSortEngine.Outcome, at t: Double, layout L: LabSortLayout) {
        switch o {
        case .picked(let i):
            motion.settle([i], at: t)
            motion.lift(i, to: LabSortLayout.lift, at: t)
            onHaptic?(false)
        case .putDown(let i):
            motion.lift(i, to: 0, at: t)
        case .poured(let p):
            motion.pour(p, at: t, distance: abs(L.centre(p.to) - L.centre(p.from)))
            onHaptic?(false)
        case .refused(let i):
            motion.shake(i, at: t)
        case .none:
            break
        }
    }

    /// After undo / restart nothing is lifted.
    private func settleLifts(at t: Double) {
        for i in engine.tubes.indices { motion.lift(i, to: 0, at: t - LabSortMotion.liftTime) }
    }

    private func leave() {
        motion.reset()
        engine.toTitle()
        updateTimer()
        needsDisplay = true
        onExit?()
    }

    // MARK: Clock: 60 fps only while something moves

    private func advance(to t: Double) {
        for (at, event) in motion.advance(to: t) {
            switch event {
            case .haptic(let firm):
                onHaptic?(firm)
            case .celebrate:
                onHaptic?(true)
                motion.addConfetti(LabSortArt.bursts(engine, layout, random: random), at: at)
                _ = motion.advance(to: t)
            }
        }
    }

    private func updateTimer() {
        let busy = !paused && motion.busy(at: now())
        if busy, timer == nil {
            // .common modes: a default-mode timer freezes while a touch is being tracked
            let tm = Timer(timeInterval: 1.0 / Self.fps, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(tm, forMode: .common)
            timer = tm
        } else if !busy, let tm = timer {
            tm.invalidate()
            timer = nil
        }
    }

    /// One frame of the clock (previews call it themselves on a virtual clock).
    func tick() {
        guard !paused else { updateTimer(); return }
        ticks += 1
        let t = now()
        advance(to: t)
        needsDisplay = true
        if !motion.busy(at: t) { updateTimer() }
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
        LabSortArt.draw(engine: engine, motion: motion, at: now(), in: bounds)
    }
}
