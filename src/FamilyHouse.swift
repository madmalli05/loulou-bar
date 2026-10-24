import Cocoa

// ===========================================================================
// THE FAMILY HOUSE, LIVE: a cut-away dollhouse across the whole bar. The Lebanese apartment, room by room (Loulou &
// Yasso's shared room, Baba & Mama's room, the kitchen, the dining room, the living room, the balcony over the sea),
// then BABA'S GARDEN (a real plot of soil past the balcony's railing, OUTSIDE the building itself: no ceiling, no
// walls, just the open sky, a low fence at its gate - raised beds, a trellis of climbing beans, a potting bench, a
// wheelbarrow, a hose, a compost corner; no trees), then a little stretch of sea and sky with the plane going back
// and forth, then AHMAD'S ROOM IN MONTREAL (red brick, a radiator under the window), on Montreal time. Everybody
// lives in REAL TIME from the clock:
//
//   BABA    coffee on the balcony at dawn, then out to his garden (raised beds, tomatoes on their stakes, a row of
//           mint, herbs, beans on the trellis), the paper, the news, a book, lunch, his afternoon nap on the sofa,
//           the evening news at eight, TV with Mama, bed at eleven
//   MAMA    makes the coffee, waters her plants, cooks (the day's dish), chops parsley, washes up, talks on the phone
//           (with Ahmad, from the balcony, when he is free in Montreal: the signal goes over the sea), lunch, TV
//   LOULOU  at the hospital on weekday daytimes (her white coat gone from its hook; their room then just Yasso's),
//           otherwise studying at her desk with her books and coffee (the desk lamp alone after eleven, independent
//           of Yasso's own light), a stretch, her phone, bed at 00:30
//   YASSO   on her phone, brushing her curls at the mirror, dancing, selfies, helping Mama, bed at one (her fairy
//           lights, independent of Loulou's desk lamp) - she shares the room with Loulou, not a room of her own
//   AHMAD   at his desk, at the gym (the slot becomes the gym), dinner, his phone, asleep when it is night in Montreal
//
// Lights come on at night where someone is awake and go off one by one as they go to bed; everyone sleeps in pajamas.
// When someone's activity changes they WALK to the new spot (through a room's door when it is in another room).
//
//   HousePlan        the rooms in order with their widths, walls, floors and furniture (DATA: rearrange the rooms or
//                    the furniture here when Ahmad sends photos of the real house)
//   HouseSchedule    who does what when (pure: a date in, the five activities out; Beirut and Montreal time)
//   HouseArt         pure drawing (top-down)
//   FamilyHouseView  the NSButton on the bar (BarGame): ‹ exits; a tap on a room zooms it in and says who is doing
//                    what; a tap on someone there plays their own move. asIdleScreen: no ‹, 572 pt beside the Control
//                    Strip, the camera drifts slowly along the house, any tap calls onWake.
//
// Everything is drawn TOP-DOWN (y grows downward). The family is FamilyArt (src/FamilyArt.swift) at 0.86.
// ===========================================================================

// MARK: - Rooms and the things in them

enum HouseRoom: String, CaseIterable {
    /// Loulou and Yasso's shared bedroom (they always have shared one): one room, not two.
    case loulou, parents, kitchen, dining, living, balcony, garden, ahmad
    /// Ahmad's slot while he is at the gym.
    case gym

    var title: String {
        switch self {
        case .loulou:  return "Loulou & Yasso's room"
        case .parents: return "Baba & Mama's room"
        case .kitchen: return "The kitchen"
        case .dining:  return "The dining room"
        case .living:  return "The living room"
        case .balcony: return "The balcony"
        case .garden:  return "The garden"
        case .ahmad:   return "Ahmad's room"
        case .gym:     return "The gym"
        }
    }
    var inMontreal: Bool { self == .ahmad || self == .gym }
    /// Open to the sky, no interior walls or ceiling of its own (the balcony, the garden beyond it).
    var outdoors: Bool { self == .balcony || self == .garden }
}

/// A thing in a room. Its width is fixed (pt); where it stands comes from the plan.
enum HouseThing: String {
    // on the back wall
    case window, archWindow, door, painting, seaPainting, photos, clock, mirror, corkboard, poster, flag, shelf
    case fairyLights, coatHook, ceilingLight, chandelier, awning, plates
    // standing
    case bed, doubleBed, nightstand, wardrobe, dresser, desk, vanity, skeleton, plant, smallPlant, floorLamp, speaker, radiator
    case dumbbells, sofa, armchair, tv, rug, diningTable, buffet, fridge, counter, stove, sink
    case balconyView, balconyChair, balconyTable, flowerPots, lemonTree, laundry, railing
    // the garden, beyond the balcony
    case gardenBed, herbBed, trellis, wheelbarrow, pottingBench, wateringCan, hose, compostBin, gardenFence
    case gymRack, gymBench, gymMirror

    var width: CGFloat {
        switch self {
        case .window: return 15
        case .archWindow: return 24
        case .door: return 10
        case .painting: return 13
        case .seaPainting: return 15
        case .photos: return 12
        case .clock: return 6
        case .mirror: return 7
        case .corkboard: return 13
        case .poster: return 9
        case .flag: return 12
        case .shelf: return 16
        case .fairyLights: return 1          // spans the room
        case .coatHook: return 9
        case .ceilingLight: return 9
        case .chandelier: return 12
        case .plates: return 15
        case .dresser: return 14
        case .awning: return 1               // spans the room
        case .bed: return 30
        case .doubleBed: return 33
        case .nightstand: return 6
        case .wardrobe: return 15
        case .desk: return 24
        case .vanity: return 13
        case .skeleton: return 7
        case .plant: return 9
        case .smallPlant: return 6
        case .floorLamp: return 7
        case .speaker: return 4
        case .radiator: return 12
        case .dumbbells: return 9
        case .sofa: return 44
        case .armchair: return 16
        case .tv: return 24
        case .rug: return 40
        case .diningTable: return 54
        case .buffet: return 20
        case .fridge: return 13
        case .counter: return 22
        case .stove: return 14
        case .sink: return 14
        case .balconyView: return 1          // the whole room
        case .balconyChair: return 11
        case .balconyTable: return 9
        case .flowerPots: return 16
        case .lemonTree: return 10
        case .laundry: return 14
        case .railing: return 1              // the whole room
        case .gardenBed: return 12
        case .herbBed: return 12
        case .trellis: return 10
        case .wheelbarrow: return 9
        case .pottingBench: return 16
        case .wateringCan: return 5
        case .hose: return 6
        case .compostBin: return 10
        case .gardenFence: return 8
        case .gymRack: return 26
        case .gymBench: return 18
        case .gymMirror: return 54
        }
    }
    /// Things that span the whole room.
    var spans: Bool { self == .fairyLights || self == .awning || self == .balconyView || self == .railing }
}

/// One thing placed in a room: `at` is where its middle stands across the room (0 its left wall ... 1 its right),
/// `flip` mirrors it (a bed's head on the left), `id` tells two of a kind apart (the balcony's two chairs).
struct HousePiece {
    let thing: HouseThing
    let at: CGFloat
    var flip = false
    var id = 0
}

enum HouseFloor { case wood, cementTiles, checker, terracotta, oak, rubber, soil }

/// A room's walls: two tones top to bottom and a pattern.
struct HouseWalls {
    let top: NSColor, bottom: NSColor
    let pattern: Pattern
    enum Pattern { case plain, dots, stripes, damask, tiles, wainscot, brick, panels }
}

struct HouseRoomPlan {
    let room: HouseRoom
    /// Its share of the bar, in pt at the house's natural width (more when the bar is wider).
    let width: CGFloat
    let walls: HouseWalls
    let floor: HouseFloor
    let pieces: [HousePiece]
}

/// The house as data: the Beirut rooms left to right, the sea between, Ahmad's room in Montreal (and the gym that
/// takes its place while he is there). Rearrange rooms or furniture here; everything else follows.
struct HousePlan {
    var beirut: [HouseRoomPlan]
    /// The garden: open air just past the balcony's edge, OUTSIDE the Beirut building itself (no wall of its own,
    /// no ceiling slab over it - it sits beyond `beirutEnd`, under the same sky as the balcony and the sea).
    var garden: HouseRoomPlan
    var sea: CGFloat
    var montreal: HouseRoomPlan
    var gym: HouseRoomPlan
    /// Neighbours you walk between straight through the wall (the living room's French door to the balcony), or,
    /// for the balcony and the garden, straight through the open air with no wall between them at all.
    var openings: [(HouseRoom, HouseRoom)]

    static let wall: CGFloat = 2.4

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }

    static let standard = HousePlan(
        beirut: [
            // Loulou and Yasso's shared bedroom: one real room, not two - her desk, books, skeleton and corkboard
            // on the left with her bed's head to the left wall; Yasso's vanity, fairy lights, speaker and posters
            // on the right with her bed's head to the right wall, both beds' feet toward the middle of the room.
            // A real shared bedroom is more efficient with space than two private ones (108 + 100 before), so this
            // is nowhere near their sum - about the scale of the kitchen or Baba & Mama's room, just a bit roomier
            // for the two zones and two beds.
            HouseRoomPlan(room: .loulou, width: 155,
                          walls: HouseWalls(top: rgb(0.90, 0.82, 0.94), bottom: rgb(0.80, 0.70, 0.88), pattern: .dots),
                          floor: .wood,
                          pieces: [HousePiece(thing: .bed, at: 0.116, flip: true, id: 0),
                                   HousePiece(thing: .shelf, at: 0.194),
                                   HousePiece(thing: .corkboard, at: 0.355), HousePiece(thing: .desk, at: 0.355),
                                   HousePiece(thing: .skeleton, at: 0.452), HousePiece(thing: .window, at: 0.465),
                                   HousePiece(thing: .coatHook, at: 0.516), HousePiece(thing: .door, at: 0.594),
                                   HousePiece(thing: .ceilingLight, at: 0.484), HousePiece(thing: .fairyLights, at: 0.5),
                                   HousePiece(thing: .vanity, at: 0.632), HousePiece(thing: .poster, at: 0.697, id: 0),
                                   HousePiece(thing: .speaker, at: 0.710), HousePiece(thing: .poster, at: 0.923, id: 1),
                                   HousePiece(thing: .plant, at: 0.948), HousePiece(thing: .bed, at: 0.884, id: 1)]),
            HouseRoomPlan(room: .parents, width: 112,
                          walls: HouseWalls(top: rgb(0.97, 0.90, 0.78), bottom: rgb(0.90, 0.80, 0.66), pattern: .damask),
                          floor: .wood,
                          pieces: [HousePiece(thing: .rug, at: 0.62), HousePiece(thing: .photos, at: 0.53),
                                   HousePiece(thing: .window, at: 0.765), HousePiece(thing: .door, at: 0.905),
                                   HousePiece(thing: .ceilingLight, at: 0.62), HousePiece(thing: .wardrobe, at: 0.085),
                                   HousePiece(thing: .dresser, at: 0.27), HousePiece(thing: .nightstand, at: 0.405),
                                   HousePiece(thing: .doubleBed, at: 0.625, flip: true)]),
            HouseRoomPlan(room: .kitchen, width: 116,
                          walls: HouseWalls(top: rgb(1.0, 0.95, 0.80), bottom: rgb(0.97, 0.88, 0.70), pattern: .tiles),
                          floor: .checker,
                          pieces: [HousePiece(thing: .window, at: 0.62), HousePiece(thing: .ceilingLight, at: 0.50),
                                   HousePiece(thing: .fridge, at: 0.06), HousePiece(thing: .counter, at: 0.24),
                                   HousePiece(thing: .stove, at: 0.43), HousePiece(thing: .sink, at: 0.62),
                                   HousePiece(thing: .counter, at: 0.84, id: 1)]),
            HouseRoomPlan(room: .dining, width: 92,
                          walls: HouseWalls(top: rgb(0.84, 0.91, 0.80), bottom: rgb(0.72, 0.83, 0.68), pattern: .wainscot),
                          floor: .cementTiles,
                          pieces: [HousePiece(thing: .clock, at: 0.06), HousePiece(thing: .plates, at: 0.215),
                                   HousePiece(thing: .seaPainting, at: 0.64), HousePiece(thing: .door, at: 0.885),
                                   HousePiece(thing: .chandelier, at: 0.42), HousePiece(thing: .diningTable, at: 0.42)]),
            HouseRoomPlan(room: .living, width: 128,
                          walls: HouseWalls(top: rgb(0.99, 0.86, 0.72), bottom: rgb(0.95, 0.76, 0.62), pattern: .panels),
                          floor: .cementTiles,
                          pieces: [HousePiece(thing: .rug, at: 0.56), HousePiece(thing: .painting, at: 0.12),
                                   HousePiece(thing: .archWindow, at: 0.56), HousePiece(thing: .chandelier, at: 0.56),
                                   HousePiece(thing: .tv, at: 0.12), HousePiece(thing: .floorLamp, at: 0.29),
                                   HousePiece(thing: .sofa, at: 0.56), HousePiece(thing: .armchair, at: 0.86),
                                   HousePiece(thing: .plant, at: 0.965)]),
            // the balcony: just Mama's own little planter (flowerPots) and the lemon tree, as it always was -
            // Baba's real garden is its own dedicated space, past the railing (see `garden` below)
            HouseRoomPlan(room: .balcony, width: 84,
                          walls: HouseWalls(top: rgb(0.5, 0.7, 0.9), bottom: rgb(0.6, 0.8, 0.95), pattern: .plain),
                          floor: .terracotta,
                          pieces: [HousePiece(thing: .balconyView, at: 0.5), HousePiece(thing: .awning, at: 0.5),
                                   HousePiece(thing: .laundry, at: 0.12), HousePiece(thing: .balconyChair, at: 0.33),
                                   HousePiece(thing: .balconyChair, at: 0.61, flip: true, id: 1), HousePiece(thing: .lemonTree, at: 0.74),
                                   HousePiece(thing: .flowerPots, at: 0.90), HousePiece(thing: .balconyTable, at: 0.47),
                                   HousePiece(thing: .railing, at: 0.5)]),
        ],
        // Baba's real garden: a dedicated plot past the balcony's railing, outside the building altogether (see
        // `HouseRoom.outdoors` and `beirutEnd`) - raised beds of real soil, a trellis of climbing beans, a potting
        // bench, a wheelbarrow, a watering can, a coiled hose, a compost corner, pots of flowers, a low fence at
        // the gate from the balcony. No trees.
        garden: HouseRoomPlan(room: .garden, width: 140,
                              walls: HouseWalls(top: rgb(0.5, 0.7, 0.9), bottom: rgb(0.6, 0.8, 0.95), pattern: .plain),
                              floor: .soil,
                              pieces: [HousePiece(thing: .gardenFence, at: 0.036),
                                       HousePiece(thing: .pottingBench, at: 0.143),
                                       HousePiece(thing: .wateringCan, at: 0.239),
                                       HousePiece(thing: .compostBin, at: 0.314),
                                       HousePiece(thing: .gardenBed, at: 0.418),
                                       HousePiece(thing: .herbBed, at: 0.529),
                                       HousePiece(thing: .trellis, at: 0.632),
                                       HousePiece(thing: .flowerPots, at: 0.75),
                                       HousePiece(thing: .hose, at: 0.854),
                                       HousePiece(thing: .wheelbarrow, at: 0.929)]),
        sea: 46,
        montreal: HouseRoomPlan(room: .ahmad, width: 108,
                                walls: HouseWalls(top: rgb(0.66, 0.74, 0.86), bottom: rgb(0.55, 0.63, 0.77), pattern: .plain),
                                floor: .oak,
                                pieces: [HousePiece(thing: .flag, at: 0.17), HousePiece(thing: .window, at: 0.50),
                                         HousePiece(thing: .door, at: 0.66), HousePiece(thing: .shelf, at: 0.855),
                                         HousePiece(thing: .ceilingLight, at: 0.47), HousePiece(thing: .radiator, at: 0.50),
                                         HousePiece(thing: .desk, at: 0.18), HousePiece(thing: .dumbbells, at: 0.37),
                                         HousePiece(thing: .bed, at: 0.855)]),
        gym: HouseRoomPlan(room: .gym, width: 108,
                           walls: HouseWalls(top: rgb(0.30, 0.31, 0.37), bottom: rgb(0.22, 0.23, 0.28), pattern: .brick),
                           floor: .rubber,
                           pieces: [HousePiece(thing: .gymMirror, at: 0.5), HousePiece(thing: .door, at: 0.92),
                                    HousePiece(thing: .ceilingLight, at: 0.3), HousePiece(thing: .ceilingLight, at: 0.72, id: 1),
                                    HousePiece(thing: .gymRack, at: 0.17), HousePiece(thing: .gymBench, at: 0.76)]),
        openings: [(.kitchen, .dining), (.dining, .living), (.living, .balcony), (.balcony, .garden)])

    /// Walls: the Beirut building's outer wall, one between each pair of its rooms (the last, the living room's
    /// facade onto the balcony), then the Montreal building's two. The garden adds no wall of its own - it is open
    /// air past the balcony's railing, outside the building altogether, so just its width is added here.
    var naturalWidth: CGFloat {
        beirut.reduce(0) { $0 + $1.width } + garden.width + sea + montreal.width + HousePlan.wall * CGFloat(beirut.count + 2)
    }

    func plan(for room: HouseRoom) -> HouseRoomPlan? {
        if room == .ahmad { return montreal }
        if room == .gym { return gym }
        if room == .garden { return garden }
        return beirut.first { $0.room == room }
    }

    func opens(_ a: HouseRoom, _ b: HouseRoom) -> Bool {
        openings.contains { ($0.0 == a && $0.1 == b) || ($0.0 == b && $0.1 == a) }
    }

    /// The house laid out `width` pt wide (never narrower than its natural width: a narrower bar pans along it).
    func layout(width: CGFloat) -> HouseLayout { HouseLayout(plan: self, width: width) }
}

/// One placed thing: where it stands in the house (pt).
struct PlacedPiece {
    let piece: HousePiece
    let x: CGFloat           // its middle
    let width: CGFloat
    var thing: HouseThing { piece.thing }
    var minX: CGFloat { x - width / 2 }
    var maxX: CGFloat { x + width / 2 }
}

/// The house at one width: every room's rectangle (inside its walls, ceiling to floor), the sea, the walls, every
/// piece's place. Coordinates are the house's own (x from 0); the view shifts them by its ‹ and its pan.
struct HouseLayout {
    let plan: HousePlan
    let width: CGFloat
    private(set) var rooms: [HouseRoom: NSRect] = [:]
    private(set) var order: [HouseRoom] = []
    private(set) var sea = NSRect.zero
    private(set) var walls: [NSRect] = []
    /// For each wall, the rooms on its left and right (nil: outside).
    private(set) var wallRooms: [(left: HouseRoom?, right: HouseRoom?)] = []
    private(set) var placed: [HouseRoom: [PlacedPiece]] = [:]
    /// Where the Beirut building ends (its balcony's outer edge) and the Montreal one starts.
    private(set) var beirutEnd: CGFloat = 0
    private(set) var montrealStart: CGFloat = 0

    init(plan: HousePlan, width requested: CGFloat) {
        self.plan = plan
        let natural = plan.naturalWidth
        let w = max(natural, requested)
        width = w
        let fixed = HousePlan.wall * CGFloat(plan.beirut.count + 2)
        let stretch = (w - fixed) / (natural - fixed)
        let top = HouseArt.ceiling, bottom = HouseArt.floorFront
        var x: CGFloat = 0
        func wall(_ a: HouseRoom?, _ b: HouseRoom?) {
            walls.append(NSRect(x: x, y: 0, width: HousePlan.wall, height: HouseArt.height)); wallRooms.append((a, b)); x += HousePlan.wall
        }
        wall(nil, plan.beirut.first?.room)                                  // the Beirut building's outer wall
        for (i, r) in plan.beirut.enumerated() {
            let rw = (r.width * stretch).rounded()
            rooms[r.room] = NSRect(x: x, y: top, width: rw, height: bottom - top)
            order.append(r.room)
            x += rw
            if i < plan.beirut.count - 1 { wall(r.room, plan.beirut[i + 1].room) }   // the last one: the facade onto the balcony
        }
        beirutEnd = x
        // the garden: past the building's own edge, no wall at all (just the balcony's railing and, in the garden
        // itself, its own low fence) - it is laid out exactly like a room, but it is not part of `beirutEnd`, so it
        // never gets a ceiling slab or facade: it reads as open ground, not another room of the apartment
        let gw = (plan.garden.width * stretch).rounded()
        rooms[.garden] = NSRect(x: x, y: top, width: gw, height: bottom - top)
        order.append(.garden)
        x += gw
        let mw = (plan.montreal.width * stretch).rounded()
        let seaW = w - x - mw - 2 * HousePlan.wall
        sea = NSRect(x: x, y: 0, width: seaW, height: HouseArt.height)
        x += seaW
        montrealStart = x
        wall(nil, .ahmad)
        rooms[.ahmad] = NSRect(x: x, y: top, width: mw, height: bottom - top)
        rooms[.gym] = rooms[.ahmad]
        order.append(.ahmad)
        x += mw
        wall(.ahmad, nil)
        for room in HouseRoom.allCases {
            guard let r = rooms[room], let p = plan.plan(for: room) else { continue }
            placed[room] = p.pieces.map { piece in
                let pw = piece.thing.spans ? r.width : piece.thing.width
                let cx = piece.thing.spans ? r.midX : min(r.maxX - pw / 2 - 0.6, max(r.minX + pw / 2 + 0.6, r.minX + piece.at * r.width))
                return PlacedPiece(piece: piece, x: cx, width: pw)
            }
        }
    }

    /// The room (or nil: a wall, the sea) at a house x. Ahmad's slot answers .ahmad.
    func room(at x: CGFloat) -> HouseRoom? {
        for r in order where (rooms[r]?.minX ?? 0) - HousePlan.wall / 2 <= x && x < (rooms[r]?.maxX ?? 0) + HousePlan.wall / 2 { return r }
        return nil
    }

    func piece(_ thing: HouseThing, in room: HouseRoom, id: Int = 0) -> PlacedPiece? {
        placed[room]?.first { $0.thing == thing && $0.piece.id == id } ?? placed[room]?.first { $0.thing == thing }
    }
}

// MARK: - What everybody does

enum HouseAct: String, CaseIterable {
    case asleep, away
    case newspaper, news, nap, coffee, lunch, tv, book
    case makeCoffee, cook, chop, dishes, water, phone, serve, call, garden
    case study, stretch, getReady, scroll
    case brush, dance, selfie, help
    case desk, gym, dinner, morningCoffee
}

/// Where in a room someone is.
enum HouseSpot: Hashable {
    case bed(Int)           // lying in bed: 0 the front sleeper (or the only one) - in the shared room, each sister's own bed
    case bedEdge(Int)       // sitting on the foot of a bed (same numbering as `bed`)
    case desk
    case sofa(Int), sofaLie, armchair
    case table(Int), tableEnd
    case stove, counter, sink, counter2
    case chair(Int), plants, garden, railing
    case vanity, mirror, middle, weights
    case stretch            // Loulou's study-break spot, by her window
    case danceSpot          // Yasso's dancing/selfie spot, between her bed and her vanity
}

/// One stretch of time doing one thing.
struct HouseBlock: Equatable {
    var act: HouseAct
    var start: Date
    var end: Date
    var pajamas: Bool
}

/// What someone is doing at a moment, and what they were doing just before (to walk from there).
struct HouseDoing {
    let member: FamilyMember
    let block: HouseBlock
    let before: HouseAct
    var act: HouseAct { block.act }
}

enum HouseSchedule {

    static let beirut = TimeZone(identifier: "Asia/Beirut") ?? .current
    static let montreal = TimeZone(identifier: "America/Toronto") ?? .current

    static func zone(_ m: FamilyMember) -> TimeZone { m == .ahmad ? montreal : beirut }

    /// Local time without a Calendar (cheap enough for every frame): the day number, minutes after midnight, the
    /// weekday (0 Sunday ... 6 Saturday).
    static func local(_ date: Date, _ zone: TimeZone) -> (day: Int, minute: Double, weekday: Int) {
        let t = date.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: date))
        let day = Int((t / 86400).rounded(.down))
        let minute = (t - Double(day) * 86400) / 60
        return (day, minute, ((day + 4) % 7 + 7) % 7)            // 1 Jan 1970 was a Thursday
    }

    enum Day { case weekday, saturday, sunday }
    static func dayKind(_ weekday: Int) -> Day { weekday == 0 ? .sunday : (weekday == 6 ? .saturday : .weekday) }

    /// A stretch of the day: from/to in minutes after local midnight, cut into `slot`-minute blocks (0: one block),
    /// each block one act picked from the pool (weights) the same way every time for that day.
    struct Routine {
        let from: Int, to: Int, slot: Int
        let pool: [(HouseAct, Int)]
        let pajamas: Bool
        init(_ from: Int, _ to: Int, _ act: HouseAct, pj: Bool = false) {
            self.from = from; self.to = to; slot = 0; pool = [(act, 1)]; pajamas = pj
        }
        init(_ from: Int, _ to: Int, every slot: Int, _ pool: [(HouseAct, Int)], pj: Bool = false) {
            self.from = from; self.to = to; self.slot = slot; self.pool = pool; pajamas = pj
        }
    }

    private static func h(_ hh: Int, _ mm: Int = 0) -> Int { hh * 60 + mm }

    /// Each one's days (Beirut time; Ahmad's in Montreal). Lunch at two (half past one on Sundays, everyone home),
    /// coffee on the balcony at five, the news at eight.
    static func routine(_ m: FamilyMember, _ day: Day) -> [Routine] {
        switch (m, day) {
        case (.baba, .sunday):
            return [Routine(0, h(7, 30), .asleep), Routine(h(7, 30), h(9), .coffee, pj: true),
                    Routine(h(9), h(9, 30), .garden),
                    Routine(h(9, 30), h(13, 30), every: 30, [(.newspaper, 2), (.book, 2), (.coffee, 1), (.news, 1)]),
                    Routine(h(13, 30), h(15), .lunch), Routine(h(15), h(16, 30), .nap), Routine(h(16, 30), h(17, 15), .coffee),
                    Routine(h(17, 15), h(21), every: 30, [(.tv, 2), (.newspaper, 1), (.news, 1)]),
                    Routine(h(21), h(23), .tv), Routine(h(23), h(24), .asleep)]
        case (.baba, _):
            let wake = day == .saturday ? h(7) : h(6, 30)
            return [Routine(0, wake, .asleep), Routine(wake, wake + 60, .coffee, pj: true),
                    Routine(wake + 60, wake + 90, .garden),
                    Routine(wake + 90, h(14), every: 25, [(.newspaper, 3), (.news, 2), (.book, 2), (.coffee, 1)]),
                    Routine(h(14), h(14, 45), .lunch), Routine(h(14, 45), h(16, 15), .nap),
                    Routine(h(16, 15), h(17), every: 15, [(.newspaper, 2), (.book, 1), (.news, 1)]),
                    Routine(h(17), h(17, 45), .coffee),
                    Routine(h(17, 45), h(20), every: 25, [(.newspaper, 2), (.news, 2), (.book, 2)]),
                    Routine(h(20), h(21), .news), Routine(h(21), h(23), .tv), Routine(h(23), h(24), .asleep)]
        case (.mama, .sunday):
            return [Routine(0, h(7, 30), .asleep), Routine(h(7, 30), h(8), .makeCoffee, pj: true),
                    Routine(h(8), h(9), .coffee, pj: true), Routine(h(9), h(9, 30), .water),
                    Routine(h(9, 30), h(13, 25), every: 20, [(.cook, 5), (.chop, 3), (.phone, 1)]),
                    Routine(h(13, 25), h(13, 30), .serve), Routine(h(13, 30), h(15), .lunch), Routine(h(15), h(16), .dishes),
                    Routine(h(16), h(16, 30), every: 15, [(.phone, 2), (.makeCoffee, 1)]), Routine(h(16, 30), h(17, 15), .coffee),
                    Routine(h(17, 15), h(20), every: 20, [(.phone, 2), (.cook, 1), (.tv, 2)]),
                    Routine(h(20), h(23, 15), .tv), Routine(h(23, 15), h(24), .asleep)]
        case (.mama, _):
            let wake = day == .saturday ? h(7) : h(6, 30)
            return [Routine(0, wake, .asleep), Routine(wake, wake + 30, .makeCoffee, pj: true),
                    Routine(wake + 30, wake + 60, .coffee, pj: true), Routine(wake + 60, wake + 120, .water),
                    Routine(wake + 120, h(13, 55), every: 20, [(.cook, 4), (.chop, 3), (.dishes, 1), (.phone, 3)]),
                    Routine(h(13, 55), h(14), .serve), Routine(h(14), h(14, 45), .lunch), Routine(h(14, 45), h(15, 30), .dishes),
                    Routine(h(15, 30), h(17), every: 15, [(.phone, 3), (.water, 1), (.makeCoffee, 1), (.chop, 1)]),
                    Routine(h(17), h(17, 45), .coffee),
                    Routine(h(17, 45), h(20), every: 20, [(.cook, 3), (.phone, 3), (.chop, 1), (.dishes, 1)]),
                    Routine(h(20), h(23, 15), .tv), Routine(h(23, 15), h(24), .asleep)]
        case (.loulou, .weekday):
            return [Routine(0, 30, .study, pj: true), Routine(30, h(6, 15), .asleep), Routine(h(6, 15), h(7, 15), .getReady),
                    Routine(h(7, 15), h(17, 30), .away), Routine(h(17, 30), h(18, 30), .scroll),
                    Routine(h(18, 30), h(20), every: 30, [(.study, 4), (.stretch, 1)]), Routine(h(20), h(20, 45), .tv),
                    Routine(h(20, 45), h(23), every: 30, [(.study, 5), (.stretch, 1), (.scroll, 1)]),
                    Routine(h(23), h(24), every: 30, [(.study, 3), (.stretch, 1)], pj: true)]
        case (.loulou, _):
            let lunch = day == .sunday ? (h(13, 30), h(15)) : (h(14), h(14, 45))
            return [Routine(0, 60, .study, pj: true), Routine(60, h(9, 30), .asleep), Routine(h(9, 30), h(10), .getReady, pj: true),
                    Routine(h(10), lunch.0, every: 30, [(.study, 4), (.stretch, 1), (.scroll, 1)]), Routine(lunch.0, lunch.1, .lunch),
                    Routine(lunch.1, h(20), every: 30, [(.study, 4), (.stretch, 1), (.scroll, 2)]),
                    Routine(h(20), h(22), every: 30, [(.tv, 2), (.study, 2), (.scroll, 1)]),
                    Routine(h(22), h(24), every: 30, [(.study, 3), (.scroll, 1)], pj: true)]
        case (.yasso, _):
            let lunch = day == .sunday ? (h(13, 30), h(15)) : (h(14), h(14, 45))
            let pool: [(HouseAct, Int)] = [(.scroll, 3), (.brush, 2), (.dance, 2), (.selfie, 1), (.help, 1)]
            return [Routine(0, 60, every: 30, [(.scroll, 2), (.brush, 1)], pj: true), Routine(60, h(9, 30), .asleep),
                    Routine(h(9, 30), h(10), .brush, pj: true),
                    Routine(h(10), lunch.0 - 30, every: 20, pool), Routine(lunch.0 - 30, lunch.0, .help),
                    Routine(lunch.0, lunch.1, .lunch), Routine(lunch.1, h(20), every: 20, pool),
                    Routine(h(20), h(23), every: 20, [(.scroll, 2), (.dance, 2), (.tv, 2), (.selfie, 1), (.brush, 1)]),
                    Routine(h(23), h(24), every: 30, [(.scroll, 2), (.brush, 1)], pj: true)]
        case (.ahmad, .weekday):
            return [Routine(0, 30, .desk, pj: true), Routine(30, h(7, 45), .asleep), Routine(h(7, 45), h(8, 30), .morningCoffee, pj: true),
                    Routine(h(8, 30), h(17, 30), every: 30, [(.desk, 1)]), Routine(h(17, 30), h(19), .gym), Routine(h(19), h(19, 45), .dinner),
                    Routine(h(19, 45), h(23), every: 30, [(.desk, 3), (.scroll, 2)]),
                    Routine(h(23), h(24), every: 30, [(.desk, 1), (.scroll, 1)], pj: true)]
        case (.ahmad, _):
            return [Routine(0, 60, .desk, pj: true), Routine(60, h(9), .asleep), Routine(h(9), h(10), .morningCoffee, pj: true),
                    Routine(h(10), h(11, 30), .gym), Routine(h(11, 30), h(19), every: 30, [(.desk, 3), (.scroll, 2)]),
                    Routine(h(19), h(19, 45), .dinner), Routine(h(19, 45), h(23), every: 30, [(.desk, 2), (.scroll, 2)]),
                    Routine(h(23), h(24), every: 30, [(.desk, 1), (.scroll, 1)], pj: true)]
        }
    }

    private static func mixHash(_ a: Int, _ b: Int, _ c: Int, _ d: Int) -> UInt64 {
        var z = UInt64(bitPattern: Int64(a &* 1_000_003 &+ b &* 10_007 &+ c &* 101 &+ d)) &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// What `m` does at `date` by their own day alone.
    static func base(_ m: FamilyMember, at date: Date) -> HouseBlock {
        let L = local(date, zone(m))
        let list = routine(m, dayKind(L.weekday))
        let idx = list.firstIndex { L.minute >= Double($0.from) && L.minute < Double($0.to) } ?? (list.count - 1)
        let r = list[idx]
        var from = Double(r.from), to = Double(r.to)
        var act = r.pool[0].0
        if r.slot > 0 {
            let i = Int(((L.minute - from) / Double(r.slot)).rounded(.down))
            from = Double(r.from + i * r.slot)
            to = min(Double(r.to), from + Double(r.slot))
            if r.pool.count > 1 {
                let total = r.pool.reduce(0) { $0 + $1.1 }
                var pick = Int(mixHash(L.day, FamilyMember.allCases.firstIndex(of: m)!, idx, i) % UInt64(total))
                for (a, w) in r.pool { if pick < w { act = a; break }; pick -= w }
            }
        }
        // a block that runs to midnight carries on into the next day's first one when it is the same act (asleep)
        let start = date.addingTimeInterval(-(L.minute - from) * 60)
        let end = date.addingTimeInterval((to - L.minute) * 60)
        return HouseBlock(act: act, start: start, end: end, pajamas: r.pajamas || act == .asleep)
    }

    /// Ahmad picks up when he is at his desk, on his phone or having his morning coffee.
    static func ahmadFree(_ a: HouseAct) -> Bool { a == .desk || a == .scroll || a == .morningCoffee }

    /// What `m` really does at `date`: Mama's phone call is WITH AHMAD when he is free in Montreal (she goes out on
    /// the balcony, he sits on his bed), for exactly as long as her call.
    static func block(_ m: FamilyMember, at date: Date) -> HouseBlock {
        switch m {
        case .mama:
            var b = base(.mama, at: date)
            if b.act == .phone && ahmadFree(base(.ahmad, at: date).act) { b.act = .call }
            return b
        case .ahmad:
            var b = base(.ahmad, at: date)
            let mb = base(.mama, at: date)
            if mb.act == .phone && ahmadFree(b.act) {
                return HouseBlock(act: .call, start: mb.start, end: mb.end, pajamas: b.pajamas)
            }
            // a call that just ended: his own block starts again from its end (so he walks back to the desk)
            let before = mb.start.addingTimeInterval(-1)
            if mb.start > b.start, base(.mama, at: before).act == .phone, ahmadFree(base(.ahmad, at: before).act) {
                b.start = mb.start
            }
            return b
        default:
            return base(m, at: date)
        }
    }

    /// Everybody at `date`, with what they did just before.
    static func doings(at date: Date) -> [HouseDoing] {
        FamilyMember.allCases.map { m in
            let b = block(m, at: date)
            let before = block(m, at: b.start.addingTimeInterval(-1)).act
            return HouseDoing(member: m, block: b, before: before)
        }
    }

    /// Where an act happens for `m` (nil: away from home).
    static func place(_ m: FamilyMember, _ a: HouseAct) -> (room: HouseRoom, spot: HouseSpot)? {
        switch a {
        case .away: return nil
        case .asleep:
            switch m {
            case .baba: return (.parents, .bed(0))
            case .mama: return (.parents, .bed(1))
            case .loulou: return (.loulou, .bed(0))
            case .yasso: return (.loulou, .bed(1))     // her own bed, in their shared room
            case .ahmad: return (.ahmad, .bed(0))
            }
        case .newspaper, .news: return (.living, .sofa(0))
        case .nap: return (.living, .sofaLie)
        case .book: return (.living, .armchair)
        case .tv:
            switch m {
            case .baba: return (.living, .sofa(0))
            case .mama: return (.living, .sofa(1))
            case .loulou: return (.living, .sofa(2))
            default: return (.living, .armchair)
            }
        case .coffee: return (.balcony, m == .baba ? .chair(0) : (m == .mama ? .chair(1) : .railing))
        case .lunch:
            let seat = [FamilyMember.baba: 0, .mama: 1, .loulou: 2, .yasso: 3][m] ?? 0
            return (.dining, .table(seat))
        case .makeCoffee, .cook: return (.kitchen, .stove)
        case .chop: return (.kitchen, .counter)
        case .dishes: return (.kitchen, .sink)
        case .help: return (.kitchen, .counter2)
        case .water: return (.balcony, .plants)
        case .garden: return (.garden, .garden)
        case .phone: return (.living, .middle)
        case .serve: return (.dining, .tableEnd)
        case .call: return m == .ahmad ? (.ahmad, .bedEdge(0)) : (.balcony, .railing)
        case .study: return (.loulou, .desk)
        case .stretch: return (.loulou, .stretch)
        case .getReady: return (.loulou, .mirror)
        case .scroll:
            switch m {
            case .loulou: return (.loulou, .bedEdge(0))
            case .ahmad: return (.ahmad, .bedEdge(0))
            default: return (.loulou, .bedEdge(1))      // Yasso, on her own bed, in their shared room
            }
        case .brush: return (.loulou, .vanity)
        case .dance, .selfie: return (.loulou, .danceSpot)
        case .desk, .dinner, .morningCoffee: return (.ahmad, .desk)
        case .gym: return (.gym, .weights)
        }
    }

    /// The day's dish (Mama's cooking): the same all day, a different one most days.
    static func dish(_ date: Date) -> String {
        let dishes = ["mloukhieh", "mjaddara", "warak enab", "kibbeh bil saynieh", "fasolia", "bamieh", "shish barak",
                      "riz a djej", "loubieh bi zeit", "fatteh", "mehshi koussa", "yakhnet batata", "freekeh", "moghrabieh"]
        let L = local(date, beirut)
        if dayKind(L.weekday) == .sunday { return "riz a djej" }
        return dishes[Int(mixHash(L.day, 7, 7, 7) % UInt64(dishes.count))]
    }

    /// What someone is doing, in a few words, for the zoomed room.
    static func caption(_ d: HouseDoing, at date: Date) -> String {
        let m = d.member
        let his = (m == .baba || m == .ahmad) ? "his" : "her"
        switch d.act {
        case .asleep: return "asleep"
        case .away: return m == .loulou ? "at the hospital" : "out"
        case .newspaper: return "reading the paper"
        case .news: return "watching the news"
        case .nap: return "napping on the sofa"
        case .coffee: return "coffee on the balcony"
        case .lunch: return dayKind(local(date, beirut).weekday) == .sunday ? "Sunday lunch" : "lunch"
        case .tv: return "watching TV"
        case .book: return "reading"
        case .makeCoffee: return "making coffee"
        case .cook: return "cooking \(dish(date))"
        case .chop: return "chopping parsley"
        case .dishes: return "washing up"
        case .water: return "watering \(his) plants"
        case .garden: return "tending \(his) tomatoes"
        case .phone: return "on the phone"
        case .serve: return "bringing lunch"
        case .call: return m == .ahmad ? "on the phone with Mama" : "on the phone with Ahmad"
        case .study: return "studying"
        case .stretch: return "a study break"
        case .getReady: return "getting ready"
        case .scroll: return "on \(his) phone"
        case .brush: return "brushing her curls"
        case .dance: return "dancing"
        case .selfie: return "taking a selfie"
        case .help: return "helping Mama"
        case .desk:
            let L = local(date, montreal)
            return dayKind(L.weekday) == .weekday && L.minute >= 510 && L.minute < 1050 ? "working" : "at his desk"
        case .gym: return "lifting at the gym"
        case .dinner: return "having dinner"
        case .morningCoffee: return "morning coffee"
        }
    }
}

// MARK: - The light in each room

/// How a room is lit: the main light, only a small lamp (the desk lamp, the fairy lights), or nothing.
enum HouseLight: String { case off, on, lamp }

/// Everything the still layers depend on, at one moment: the date's minute, the light outside, who is where.
struct HouseState {
    let date: Date
    let doings: [HouseDoing]
    let beirutLight: CityLight
    let montrealLight: CityLight

    init(date: Date) {
        self.date = date
        doings = HouseSchedule.doings(at: date)
        beirutLight = CityLight.of(TwoCitiesArt.beirut, at: date)
        montrealLight = CityLight.of(TwoCitiesArt.montreal, at: date)
    }

    func doing(_ m: FamilyMember) -> HouseDoing { doings[FamilyMember.allCases.firstIndex(of: m)!] }
    func act(_ m: FamilyMember) -> HouseAct { doing(m).act }
    var atGym: Bool { act(.ahmad) == .gym }
    /// The room in Ahmad's slot.
    var montrealRoom: HouseRoom { atGym ? .gym : .ahmad }

    func light(of room: HouseRoom) -> CityLight { room.inMontreal ? montrealLight : beirutLight }

    /// Who is in a room (by where they are going: someone walking in counts already).
    func people(in room: HouseRoom) -> [FamilyMember] {
        FamilyMember.allCases.filter { HouseSchedule.place($0, act($0))?.room == room }
    }

    /// Lights: on where someone is awake once it gets dark; after eleven Loulou studies by her desk lamp, Ahmad works by
    /// his; off where everyone sleeps (one by one at bedtime). In the shared room, Yasso has only her fairy lights once
    /// it is late for her too - the overhead stays on as long as EITHER sister awake there still needs it, and only
    /// goes off (down to just a personal lamp) once every awake sister there is in her own quiet hours.
    func lighting(_ room: HouseRoom) -> HouseLight {
        let awake = people(in: room).filter { act($0) != .asleep }
        guard !awake.isEmpty else { return .off }
        let zone = room.inMontreal ? HouseSchedule.montreal : HouseSchedule.beirut
        let m = HouseSchedule.local(date, zone).minute
        let late = m >= 23 * 60 || m < 5 * 60
        switch room {
        case .loulou:
            let loulouQuiet = late && act(.loulou) == .study                  // she only dims to her own desk lamp while actually studying, late
            let yassoQuiet = m >= 23 * 60 + 30 || m < 5 * 60                   // her own fairy-lights hour
            let needsCeiling = awake.contains { $0 == .loulou ? !loulouQuiet : !yassoQuiet }
            return needsCeiling ? .on : .lamp
        case .ahmad where late && (act(.ahmad) == .desk || act(.ahmad) == .scroll): return .lamp
        default: return .on
        }
    }

    /// What is on the TV (nil: off): the news when Baba watches it, otherwise a series when anyone watches.
    var tv: TVShow? {
        if act(.baba) == .news { return .news }
        if FamilyMember.allCases.contains(where: { act($0) == .tv }) { return .series }
        return nil
    }
    enum TVShow: String { case news, series }

    /// Loulou's white coat is on its hook unless she is at the hospital.
    var coatHome: Bool { act(.loulou) != .away }
    /// Lunch is on the table (the dishes come out with Mama's platter).
    var lunchOnTable: Bool { FamilyMember.allCases.contains { act($0) == .lunch } || act(.mama) == .serve }

    /// The key for the still layers: they change with the minute and with who is where.
    var stillKey: String {
        let minute = Int(date.timeIntervalSince1970 / 60)
        var s = "\(minute)|\(tv?.rawValue ?? "-")|\(coatHome)|\(lunchOnTable)|\(atGym)"
        for r in HouseRoom.allCases { s += "|\(lighting(r).rawValue)" }
        for m in FamilyMember.allCases { s += "|\(act(m).rawValue)" }
        return s
    }
}

// MARK: - Where everybody is drawn

/// One person at one moment, ready to draw: where, how, how visible (fading through a door).
struct HouseFigure {
    var member: FamilyMember
    var act: HouseAct
    var room: HouseRoom
    var x: CGFloat
    var feet: CGFloat
    var facing: CGFloat
    var pose: FamilyPose
    var seated: Bool
    var lying: Bool
    var walking: Bool
    var outfit: FamilyOutfit
    var alpha: CGFloat
    /// Seconds into what they are doing (the walk included), for every gesture.
    var t: Double
    /// Seconds since they got there (nil while walking).
    var settledFor: Double?
    /// The scene's own seconds (shared clocks: the TV, the waves).
    var spot: HouseSpot?
    var signature = false
}

/// Where someone stands, sits or lies for a spot.
struct HouseStand {
    var x: CGFloat
    var feet: CGFloat
    var facing: CGFloat
    var seated: Bool
    var lying: Bool
    var room: HouseRoom
}

// MARK: - The art

enum HouseArt {

    static let height: CGFloat = 30
    /// The slab above ends here; the floor's back edge; where everybody's soles (and the furniture's feet) are; the
    /// floor's front edge (the slab below it to the bar's bottom).
    static let ceiling: CGFloat = 2.4
    static let floorBack: CGFloat = 25.6
    static let F: CGFloat = 27.4
    static let floorFront: CGFloat = 28.4
    /// The family's scale in the house.
    static let k: CGFloat = 0.86
    static var seatY: CGFloat { F - FamilyArt.seatHeight * k }
    static var tableY: CGFloat { F - FamilyArt.tableHeight * k }
    static let mattressY: CGFloat = F - 4.4
    /// The ‹ in game mode.
    static let backWidth: CGFloat = 28
    static let ink = FamilyArt.ink
    /// Walking pace (pt/s) and a fade through a door (s).
    static let walkSpeed: CGFloat = 13
    static let doorFade: Double = 0.45

    // MARK: Helpers

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
    static func mix(_ a: NSColor, _ b: NSColor, _ t: CGFloat) -> NSColor { TwoCitiesArt.mix(a, b, t) }
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    static func cgGradient(_ colors: [NSColor], _ locations: [CGFloat]? = nil) -> CGGradient {
        CGGradient(colorsSpace: space, colors: colors.map { $0.cgColor } as CFArray, locations: locations)!
    }
    static func vgrad(_ path: NSBezierPath, _ top: NSColor, _ bottom: NSColor) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let b = path.bounds
        g.saveGState()
        path.addClip()
        g.drawLinearGradient(cgGradient([top, bottom]), start: CGPoint(x: 0, y: b.minY), end: CGPoint(x: 0, y: b.maxY), options: [])
        g.restoreGState()
    }
    static func solid(_ path: NSBezierPath, _ top: NSColor, _ bottom: NSColor? = nil, line: CGFloat = 0.45) {
        if let bottom { vgrad(path, top, bottom) } else { top.setFill(); path.fill() }
        guard line > 0 else { return }
        ink.setStroke(); path.lineWidth = line; path.lineJoinStyle = .round; path.stroke()
    }
    static func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat = 0.5) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
    }
    static func dot(_ c: CGPoint, _ r: CGFloat) -> NSBezierPath { NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }
    static func oval(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn: NSRect(x: c.x - rx, y: c.y - ry, width: 2 * rx, height: 2 * ry))
    }
    static func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    static func fill(_ r: NSRect, _ c: NSColor) { c.setFill(); r.fill() }
    static func line(_ pts: [CGPoint], _ w: CGFloat, _ c: NSColor, round: Bool = true) {
        guard pts.count > 1 else { return }
        let p = NSBezierPath(); p.move(to: pts[0]); for q in pts.dropFirst() { p.line(to: q) }
        p.lineWidth = w; p.lineCapStyle = round ? .round : .butt; p.lineJoinStyle = .round
        c.setStroke(); p.stroke()
    }
    /// A line with an ink outline (bones, rails, legs).
    static func inked(_ pts: [CGPoint], _ w: CGFloat, _ c: NSColor) {
        line(pts, w + 0.7, ink); line(pts, w, c)
    }
    static func noise(_ a: Int, _ b: Int) -> CGFloat { TwoCitiesArt.noise(a, b) }
    static func S(_ x: Double) -> CGFloat { CGFloat(sin(x)) }
    static func ease(_ x: CGFloat) -> CGFloat { let k = min(1, max(0, x)); return k * k * (3 - 2 * k) }

    /// Toward the night: what an unlit thing outdoors looks like after dark.
    static func night(_ c: NSColor, _ n: CGFloat) -> NSColor { mix(c, rgb(0.10, 0.08, 0.22), n * 0.78) }

    static let wood = rgb(0.64, 0.42, 0.27), woodDark = rgb(0.47, 0.29, 0.18)
    static let walnut = rgb(0.50, 0.31, 0.20), walnutDark = rgb(0.34, 0.20, 0.13)
    static let cream = rgb(0.98, 0.95, 0.88), creamDark = rgb(0.88, 0.83, 0.74)
    static let gold = rgb(1.0, 0.80, 0.32), goldDark = rgb(0.80, 0.57, 0.18)
    static let stone = rgb(0.90, 0.79, 0.61), stoneDark = rgb(0.80, 0.67, 0.49)
    static let brick = rgb(0.70, 0.31, 0.24), brickDark = rgb(0.55, 0.22, 0.17)
    static let marble = rgb(0.96, 0.96, 0.95), marbleDark = rgb(0.84, 0.85, 0.87)
    static let leaf = rgb(0.36, 0.72, 0.36), leafDark = rgb(0.18, 0.50, 0.26)
    static let terracotta = rgb(0.86, 0.50, 0.32), terracottaDark = rgb(0.68, 0.36, 0.22)
    static let iron = rgb(0.17, 0.14, 0.22)
    static let teal = rgb(0.20, 0.56, 0.60), tealDark = rgb(0.12, 0.40, 0.46)

    // MARK: Where people go

    /// Where a spot puts `m` in the house.
    static func stand(_ spot: HouseSpot, in room: HouseRoom, for m: FamilyMember, _ L: HouseLayout) -> HouseStand {
        let r = L.rooms[room] ?? .zero
        func mid(_ x: CGFloat) -> CGFloat { x < r.midX ? 1 : -1 }          // face into the room
        var s = HouseStand(x: r.midX, feet: F, facing: 1, seated: false, lying: false, room: room)
        switch spot {
        case .bed(let i):
            if room == .loulou, let b = L.piece(.bed, in: room, id: i) {
                // the shared room: two separate beds, `i` picks which one (0 Loulou's, 1 Yasso's)
                let headRight = !b.piece.flip
                s.facing = headRight ? 1 : -1
                s.x = headRight ? b.minX + 2.4 : b.maxX - 2.4
                s.feet = mattressY
                s.lying = true
            } else if let b = L.piece(.bed, in: room) ?? L.piece(.doubleBed, in: room) {
                let headRight = !b.piece.flip
                s.facing = headRight ? 1 : -1
                s.x = headRight ? b.minX + 2.4 : b.maxX - 2.4
                s.feet = mattressY - (i == 1 ? 1.9 : 0)
                s.lying = true
            }
        case .bedEdge(let i):
            guard let b = L.piece(.bed, in: room, id: i) else { break }
            let headRight = !b.piece.flip
            s.x = headRight ? b.minX + 9.5 : b.maxX - 9.5
            s.seated = true
            s.facing = mid(s.x)
        case .desk:
            guard let d = L.piece(.desk, in: room) else { break }
            s.x = d.x; s.seated = true; s.facing = mid(d.x)
        case .sofa(let i):
            guard let so = L.piece(.sofa, in: room) else { break }
            let inner = so.width - 10
            s.x = so.minX + 5 + inner * (CGFloat(i) * 2 + 1) / 6
            s.seated = true
            s.facing = (L.piece(.tv, in: room)?.x ?? r.minX) < so.x ? -1 : 1
        case .sofaLie:
            guard let so = L.piece(.sofa, in: room) else { break }
            s.lying = true
            s.facing = -1
            s.x = so.minX + 4.2 + FamilyArt.lyingLength(m, scale: k) + 0.4
            s.feet = seatY - 0.3
        case .armchair:
            guard let a = L.piece(.armchair, in: room) else { break }
            s.x = a.x; s.seated = true
            s.facing = (L.piece(.tv, in: room)?.x ?? r.minX) < a.x ? -1 : 1
        case .table(let i):
            guard let t = L.piece(.diningTable, in: room) else { break }
            s.x = t.minX + t.width * (0.13 + 0.248 * CGFloat(i))
            s.seated = true
            s.facing = i < 2 ? 1 : -1
        case .tableEnd:
            guard let t = L.piece(.diningTable, in: room) else { break }
            s.x = min(r.maxX - 6, t.maxX + 4); s.facing = -1
        case .stove:
            if let p = L.piece(.stove, in: room) { s.x = p.x - 5.2; s.facing = 1 }
        case .counter:
            if let p = L.piece(.counter, in: room, id: 0) { s.x = p.x - 2.5; s.facing = 1 }
        case .sink:
            if let p = L.piece(.sink, in: room) { s.x = p.x - 4.6; s.facing = 1 }
        case .counter2:
            if let p = L.piece(.counter, in: room, id: 1) { s.x = p.x - 1.5; s.facing = 1 }
        case .chair(let i):
            if let c = L.piece(.balconyChair, in: room, id: i) { s.x = c.x; s.seated = true; s.facing = c.piece.flip ? -1 : 1 }
        case .plants:
            if let p = L.piece(.flowerPots, in: room) { s.x = p.minX - 3.0; s.facing = 1 }
        case .garden:
            if let p = L.piece(.gardenBed, in: room) { s.x = p.minX - 2.6; s.facing = 1 }
        case .railing:
            s.x = r.maxX - 8.5; s.facing = 1
        case .vanity:
            if let v = L.piece(.vanity, in: room) { s.x = v.minX - 4.2; s.facing = 1 }
        case .mirror:
            if let c = L.piece(.coatHook, in: room) { s.x = c.x - 6.5; s.facing = 1 }
        case .middle:
            switch room {
            case .living:
                if let so = L.piece(.sofa, in: room) { s.x = so.maxX - 5; s.facing = -1 }
            case .dining:
                if let t = L.piece(.diningTable, in: room) { s.x = t.x + 6; s.facing = -1 }
            default: break
            }
        case .stretch:
            if let w = L.piece(.window, in: room) { s.x = w.x - 1; s.facing = -1 }
        case .danceSpot:
            if let b = L.piece(.bed, in: room, id: 1), let v = L.piece(.vanity, in: room) { s.x = (b.maxX + v.minX) / 2 + 2 }
        case .weights:
            s.x = r.minX + r.width * 0.5; s.facing = -1
        }
        return s
    }

    /// The door someone leaves or arrives by for `room`: its own, or the one of the open neighbours (the dining room's
    /// hall door serves the kitchen, the living room and the balcony).
    static func doorway(_ room: HouseRoom, _ L: HouseLayout) -> (room: HouseRoom, x: CGFloat) {
        if let d = L.piece(.door, in: room) { return (room, d.x) }
        var seen: Set<HouseRoom> = [room], queue = [room]
        while !queue.isEmpty {
            let r = queue.removeFirst()
            if let d = L.piece(.door, in: r) { return (r, d.x) }
            for n in HouseRoom.allCases where !seen.contains(n) && L.plan.opens(r, n) { seen.insert(n); queue.append(n) }
        }
        return (room, L.rooms[room]?.midX ?? 0)
    }

    /// One leg of a walk.
    enum Leg { case walk(CGFloat, CGFloat), fadeOut(CGFloat), fadeIn(CGFloat), wait(CGFloat) }

    /// The pace for a walk of `d` pt: a stroll across a room, a brisker walk across the house (never over ~12 s).
    static func pace(_ d: CGFloat) -> CGFloat { min(28, max(walkSpeed, d / 11)) }

    static func duration(_ leg: Leg) -> Double {
        switch leg {
        case .walk(let a, let b): return Double(abs(b - a) / pace(abs(b - a)))
        case .fadeOut, .fadeIn: return doorFade
        case .wait: return 0.25
        }
    }

    /// The way from one place to another: straight across the same or open rooms, else out by one door and in by
    /// another. `from` nil: arriving home (in by the door). `to` nil: leaving (out by the door).
    static func route(from a: HouseStand?, to b: HouseStand?, _ L: HouseLayout, currentSlot: HouseRoom) -> [Leg] {
        func connected(_ x: HouseRoom, _ y: HouseRoom) -> Bool {
            if x == y { return true }
            if x.inMontreal != y.inMontreal { return false }
            var seen: Set<HouseRoom> = [x], queue = [x]
            while !queue.isEmpty {
                let r = queue.removeFirst()
                if r == y { return true }
                for n in HouseRoom.allCases where !seen.contains(n) && L.plan.opens(r, n) { seen.insert(n); queue.append(n) }
            }
            return false
        }
        var legs: [Leg] = []
        if let a, a.lying || a.seated { legs.append(.wait(a.x)) }             // getting up
        if let a, let b, connected(a.room, b.room) {
            legs.append(.walk(a.x, b.x))
            return legs
        }
        if let a {
            // out by the door (unless that room is not shown any more: Ahmad's room turns into the gym)
            if a.room.inMontreal && a.room != currentSlot { legs.removeAll() } else {
                let d = doorway(a.room, L)
                legs.append(.walk(a.x, d.x)); legs.append(.fadeOut(d.x))
            }
        }
        if let b {
            let d = doorway(b.room, L)
            legs.append(.fadeIn(d.x)); legs.append(.walk(d.x, b.x))
        }
        return legs
    }

    /// Everybody's figure at `date`.
    static func figures(_ s: HouseState, _ L: HouseLayout, signatures: [FamilyMember: Date] = [:]) -> [HouseFigure] {
        let date = s.date
        var out: [HouseFigure] = []
        for d in s.doings {
            let m = d.member
            let here = HouseSchedule.place(m, d.act)
            let was = HouseSchedule.place(m, d.before)
            let to = here.map { stand($0.spot, in: $0.room, for: m, L) }
            let from = was.map { stand($0.spot, in: $0.room, for: m, L) }
            let elapsed = date.timeIntervalSince(d.block.start)
            let outfit: FamilyOutfit = d.block.pajamas ? .pajamas : .everyday
            var legs: [Leg] = []
            let moved = here?.room != was?.room || here?.spot != was?.spot
            if moved && d.before != d.act { legs = route(from: from, to: to, L, currentSlot: s.montrealRoom) }
            let total = legs.reduce(0) { $0 + duration($1) }
            if elapsed < total {
                // on the way
                var u = elapsed
                for leg in legs {
                    let dt = duration(leg)
                    if u > dt { u -= dt; continue }
                    let k = dt > 0 ? CGFloat(u / dt) : 1
                    var f = HouseFigure(member: m, act: d.act, room: to?.room ?? from?.room ?? .living, x: 0, feet: F, facing: 1,
                                        pose: .walk, seated: false, lying: false, walking: true, outfit: outfit, alpha: 1,
                                        t: elapsed, settledFor: nil, spot: nil)
                    switch leg {
                    case .walk(let a, let b):
                        f.x = a + (b - a) * k; f.facing = b >= a ? 1 : -1
                        f.t = elapsed * Double(pace(abs(b - a)) / walkSpeed)     // the legs keep up with a brisker pace
                        if d.act == .serve { f.pose = .carry }
                    case .fadeOut(let x):
                        f.x = x; f.alpha = 1 - k; f.facing = 1; f.walking = false; f.pose = .stand
                    case .fadeIn(let x):
                        f.x = x; f.alpha = k; f.facing = (to?.x ?? x) >= x ? 1 : -1; f.walking = false; f.pose = .stand
                    case .wait(let x):
                        f.x = x; f.walking = false; f.pose = .stand; f.facing = (to?.x ?? x) >= x ? 1 : -1
                    }
                    f.room = L.room(at: f.x) ?? f.room
                    if L.rooms[.ahmad].map({ f.x >= $0.minX - 3 && f.x <= $0.maxX + 3 }) == true { f.room = s.montrealRoom }
                    out.append(f)
                    break
                }
                continue
            }
            guard let to, let here else { continue }                         // away
            var f = HouseFigure(member: m, act: d.act, room: here.room, x: to.x, feet: to.feet, facing: to.facing,
                                pose: pose(for: d.act, m), seated: to.seated, lying: to.lying, walking: false, outfit: outfit,
                                alpha: 1, t: elapsed, settledFor: elapsed - total, spot: here.spot)
            if let tap = signatures[m], date.timeIntervalSince(tap) < 2.6, date >= tap, !to.lying {
                f.signature = true
                f.pose = .signature
                f.t = date.timeIntervalSince(tap)
            }
            out.append(f)
        }
        // the beds first (against the wall), then the seated, then whoever stands, the walkers in front
        func depth(_ f: HouseFigure) -> Int { f.lying ? (f.spot == .bed(1) ? 0 : 1) : (f.seated ? 2 : (f.walking ? 4 : 3)) }
        return out.sorted { depth($0) < depth($1) }
    }

    /// The pose an act is drawn in, once they are there.
    static func pose(for a: HouseAct, _ m: FamilyMember) -> FamilyPose {
        switch a {
        case .asleep, .nap: return .sleep
        case .newspaper, .book, .news, .tv, .study, .desk, .scroll: return .sit
        case .coffee, .morningCoffee, .lunch, .dinner: return .eat
        case .serve: return .carry
        case .stretch: return .yawn
        case .getReady, .brush: return .fixHair
        case .dance: return .dance
        case .selfie: return .peace
        case .gym: return .flex
        case .garden: return .garden
        default: return .stand
        }
    }
}

// MARK: - The still layers: the building, the rooms, the things in them

extension HouseArt {

    enum Layer { case back, front }

    /// Everything behind the people: the sky and the sea outside, every room's walls and floor and the things against
    /// its walls, then the building's slabs and walls.
    static func drawBack(_ s: HouseState, _ L: HouseLayout) {
        drawOutdoors(s, L)
        for room in L.order { drawRoom(room == .ahmad ? s.montrealRoom : room, s, L, .back) }
        drawBuilding(s, L)
    }

    /// The things in front of the people: desks, the dining table, the balcony's railing, beds' footboards.
    static func drawFront(_ s: HouseState, _ L: HouseLayout) {
        for room in L.order { drawRoom(room == .ahmad ? s.montrealRoom : room, s, L, .front) }
    }

    static func drawRoom(_ room: HouseRoom, _ s: HouseState, _ L: HouseLayout, _ layer: Layer) {
        guard let r = L.rooms[room], let plan = L.plan.plan(for: room), let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.clip(to: NSRect(x: r.minX, y: ceiling, width: r.width, height: floorFront - ceiling))
        if layer == .back {
            if !room.outdoors { drawWalls(r, plan, room) }
            drawFloor(r, plan.floor, room)
        }
        for p in L.placed[room] ?? [] { drawPiece(p, in: room, r, s, L, layer) }
        if layer == .back && !room.outdoors {
            // a little depth: shade under the ceiling and into the corners
            g.drawLinearGradient(cgGradient([rgb(0.1, 0.05, 0.2, 0.22), rgb(0.1, 0.05, 0.2, 0)]),
                                 start: P(0, ceiling), end: P(0, ceiling + 2.6), options: [])
            g.drawLinearGradient(cgGradient([rgb(0.1, 0.05, 0.2, 0.16), rgb(0.1, 0.05, 0.2, 0)]),
                                 start: P(r.minX, 0), end: P(r.minX + 3.2, 0), options: [])
            g.drawLinearGradient(cgGradient([rgb(0.1, 0.05, 0.2, 0), rgb(0.1, 0.05, 0.2, 0.16)]),
                                 start: P(r.maxX - 3.2, 0), end: P(r.maxX, 0), options: [])
        }
        g.restoreGState()
    }

    // MARK: Walls and floors

    static func drawWalls(_ r: NSRect, _ plan: HouseRoomPlan, _ room: HouseRoom) {
        let w = NSRect(x: r.minX, y: ceiling, width: r.width, height: floorBack - ceiling)
        vgrad(NSBezierPath(rect: w), plan.walls.top, plan.walls.bottom)
        let light = NSColor.white
        switch plan.walls.pattern {
        case .plain: break
        case .dots:
            light.withAlphaComponent(0.42).setFill()
            var row = 0
            for y in stride(from: ceiling + 3.0, to: floorBack - 2, by: 3.4) {
                for x in stride(from: r.minX + (row % 2 == 0 ? 1.5 : 3.2), to: r.maxX, by: 3.4) { dot(P(x, y), 0.32).fill() }
                row += 1
            }
        case .stripes:
            light.withAlphaComponent(0.20).setFill()
            for x in stride(from: r.minX + 1, to: r.maxX, by: 5.0) { NSRect(x: x, y: ceiling, width: 2.2, height: floorBack - ceiling).fill() }
            rgb(1, 1, 1, 0.35).setFill()
            for x in stride(from: r.minX + 4.4, to: r.maxX, by: 5.0) { NSRect(x: x, y: ceiling, width: 0.3, height: floorBack - ceiling).fill() }
        case .damask:
            goldDark.withAlphaComponent(0.20).setFill()
            var row = 0
            for y in stride(from: ceiling + 3.4, to: floorBack - 2, by: 4.4) {
                for x in stride(from: r.minX + (row % 2 == 0 ? 2.0 : 4.6), to: r.maxX, by: 5.2) {
                    let d = NSBezierPath()
                    d.move(to: P(x, y - 1.1)); d.line(to: P(x + 0.8, y)); d.line(to: P(x, y + 1.1)); d.line(to: P(x - 0.8, y)); d.close()
                    d.fill()
                }
                row += 1
            }
        case .tiles:
            // blue and white tiles behind the counters, all along
            let band = NSRect(x: r.minX, y: 10.2, width: r.width, height: tableY - 2.4 - 10.2 + 0.2)
            fill(band, rgb(0.95, 0.97, 1.0))
            let tw: CGFloat = 2.4
            var i = 0
            for x in stride(from: r.minX, to: r.maxX, by: tw) {
                var j = 0
                for y in stride(from: band.minY, to: band.maxY - 0.1, by: tw) {
                    let c = P(x + tw / 2, y + tw / 2)
                    rgb(0.22, 0.42, 0.78, (i + j) % 2 == 0 ? 0.85 : 0.55).setFill()
                    let star = NSBezierPath()
                    star.move(to: P(c.x, c.y - 0.85)); star.line(to: P(c.x + 0.85, c.y)); star.line(to: P(c.x, c.y + 0.85)); star.line(to: P(c.x - 0.85, c.y)); star.close()
                    star.fill()
                    j += 1
                }
                i += 1
            }
            rgb(0.55, 0.62, 0.78, 0.5).setFill()
            for x in stride(from: r.minX, to: r.maxX, by: tw) { NSRect(x: x, y: band.minY, width: 0.18, height: band.height).fill() }
            for y in stride(from: band.minY, to: band.maxY, by: tw) { NSRect(x: r.minX, y: y, width: r.width, height: 0.18).fill() }
        case .wainscot:
            let lower = NSRect(x: r.minX, y: 15.6, width: r.width, height: floorBack - 15.6)
            vgrad(NSBezierPath(rect: lower), mix(plan.walls.bottom, wood, 0.35), mix(plan.walls.bottom, woodDark, 0.45))
            rgb(1, 1, 1, 0.18).setStroke()
            for x in stride(from: r.minX + 1.4, to: r.maxX - 3, by: 7.2) {
                let pnl = box(x, 17.2, 5.6, floorBack - 18.6, 0.4); pnl.lineWidth = 0.35; pnl.stroke()
            }
            solid(box(r.minX - 1, 15.0, r.width + 2, 0.9, 0.3), wood, woodDark, line: 0.35)
        case .panels:
            rgb(1, 1, 1, 0.34).setStroke()
            let n = max(1, Int((r.width / 15).rounded()))
            let pw = r.width / CGFloat(n)
            for i in 0..<n {
                let x = r.minX + CGFloat(i) * pw
                let a = box(x + 1.4, ceiling + 2.2, pw - 2.8, 11.0, 0.5); a.lineWidth = 0.35; a.stroke()
                let b = box(x + 1.4, 17.0, pw - 2.8, floorBack - 18.4, 0.5); b.lineWidth = 0.35; b.stroke()
            }
            fill(NSRect(x: r.minX, y: 15.6, width: r.width, height: 0.5), rgb(1, 1, 1, 0.28))
        case .brick:
            rgb(0, 0, 0, 0.22).setFill()
            var row = 0
            for y in stride(from: ceiling, to: floorBack, by: 2.0) {
                NSRect(x: r.minX, y: y, width: r.width, height: 0.22).fill()
                for x in stride(from: r.minX + (row % 2 == 0 ? 0 : 2.2), to: r.maxX, by: 4.4) { NSRect(x: x, y: y, width: 0.22, height: 2.0).fill() }
                row += 1
            }
        }
        // the skirting board
        solid(NSBezierPath(rect: NSRect(x: r.minX - 1, y: floorBack - 0.9, width: r.width + 2, height: 0.9)),
              mix(plan.walls.bottom, .white, 0.55), mix(plan.walls.bottom, .white, 0.25), line: 0.3)
    }

    static func drawFloor(_ r: NSRect, _ floor: HouseFloor, _ room: HouseRoom) {
        let f = NSRect(x: r.minX, y: floorBack, width: r.width, height: floorFront - floorBack)
        switch floor {
        case .wood, .oak:
            let (a, b) = floor == .wood ? (rgb(0.80, 0.58, 0.40), rgb(0.66, 0.45, 0.30)) : (rgb(0.90, 0.75, 0.55), rgb(0.78, 0.61, 0.42))
            vgrad(NSBezierPath(rect: f), a, b)
            rgb(0.35, 0.20, 0.12, 0.30).setFill()
            NSRect(x: f.minX, y: f.midY - 0.1, width: f.width, height: 0.22).fill()
            var i = 0
            for x in stride(from: f.minX + 3, to: f.maxX, by: 7.5) {
                NSRect(x: x + (i % 2 == 0 ? 0 : 3.4), y: f.minY, width: 0.22, height: f.height / 2).fill()
                NSRect(x: x + (i % 2 == 0 ? 3.7 : 0.5), y: f.midY, width: 0.22, height: f.height / 2).fill()
                i += 1
            }
            fill(NSRect(x: f.minX, y: f.minY, width: f.width, height: 0.3), rgb(1, 1, 1, 0.2))
        case .cementTiles:
            let tw = f.height
            var i = 0
            for x in stride(from: f.minX - CGFloat(Int(f.minX) % 3), to: f.maxX, by: tw) {
                let c = P(x + tw / 2, f.midY)
                fill(NSRect(x: x, y: f.minY, width: tw, height: tw), i % 2 == 0 ? rgb(0.96, 0.91, 0.80) : rgb(0.93, 0.86, 0.74))
                rgb(0.20, 0.47, 0.50).setFill()
                for (dx, dy) in [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0)] as [(CGFloat, CGFloat)] {
                    dot(P(x + dx * tw, f.minY + dy * tw), tw * 0.26).fill()
                }
                rgb(0.80, 0.30, 0.22).setFill()
                for a in 0..<4 {
                    let th = CGFloat(a) * .pi / 2
                    oval(P(c.x + cos(th) * 0.62, c.y + sin(th) * 0.62), 0.42, 0.42).fill()
                }
                rgb(0.95, 0.75, 0.30).setFill(); dot(c, 0.3).fill()
                i += 1
            }
            rgb(0.45, 0.40, 0.36, 0.35).setFill()
            for x in stride(from: f.minX - CGFloat(Int(f.minX) % 3), to: f.maxX, by: tw) { NSRect(x: x, y: f.minY, width: 0.16, height: f.height).fill() }
        case .checker:
            let tw = f.height / 2
            var i = 0
            for x in stride(from: f.minX, to: f.maxX, by: tw) {
                for j in 0..<2 {
                    fill(NSRect(x: x, y: f.minY + CGFloat(j) * tw, width: tw, height: tw),
                         (i + j) % 2 == 0 ? rgb(0.95, 0.94, 0.90) : rgb(0.24, 0.24, 0.30))
                }
                i += 1
            }
        case .terracotta:
            let tw = f.height
            var i = 0
            for x in stride(from: f.minX, to: f.maxX, by: tw) {
                fill(NSRect(x: x, y: f.minY, width: tw, height: tw), mix(rgb(0.88, 0.54, 0.36), rgb(0.80, 0.46, 0.30), noise(i, 3)))
                i += 1
            }
            rgb(0.98, 0.90, 0.80, 0.7).setFill()
            for x in stride(from: f.minX, to: f.maxX, by: tw) { NSRect(x: x, y: f.minY, width: 0.25, height: f.height).fill() }
        case .rubber:
            fill(f, rgb(0.20, 0.20, 0.23))
            rgb(0.45, 0.45, 0.5, 0.6).setFill()
            for i in 0..<Int(f.width / 1.6) { dot(P(f.minX + CGFloat(i) * 1.6 + noise(i, 1) * 1.2, f.minY + noise(i, 2) * f.height), 0.15).fill() }
        case .soil:
            // real dirt: a mottled, tilled bed of brown earth - irregular clumps, not a repeating plank pattern
            // (which is exactly what evenly-spaced stripes would read as at this size)
            vgrad(NSBezierPath(rect: f), rgb(0.40, 0.28, 0.18), rgb(0.27, 0.18, 0.11))
            var i = 0, x = f.minX
            while x < f.maxX {
                let w = 1.6 + noise(i, 84) * 2.4
                mix(rgb(0.52, 0.38, 0.23), rgb(0.20, 0.13, 0.08), noise(i, 85)).withAlphaComponent(0.6).setFill()
                let dip = noise(i, 86) * 0.5
                NSRect(x: x, y: f.minY + dip, width: w, height: f.height - dip).fill()
                x += w + 0.25 + noise(i, 87) * 0.4
                i += 1
            }
            // a few darker clods breaking up the texture further
            for i in 0..<max(1, Int(f.width / 5)) {
                rgb(0.14, 0.09, 0.05, 0.4).setFill()
                dot(P(f.minX + CGFloat(i) * 5 + noise(i, 88) * 3, f.minY + 0.5 + noise(i, 89) * (f.height - 1)), 0.4 + noise(i, 90) * 0.3).fill()
            }
            fill(NSRect(x: f.minX, y: f.minY, width: f.width, height: 0.3), rgb(0, 0, 0, 0.14))
        }
        fill(NSRect(x: f.minX, y: f.maxY - 0.35, width: f.width, height: 0.35), rgb(0.1, 0.05, 0.15, 0.25))
    }

    // MARK: The building

    static func drawBuilding(_ s: HouseState, _ L: HouseLayout) {
        let nb = s.beirutLight.night * 0.55, nm = s.montrealLight.night * 0.55
        // Beirut: sandstone slabs above and below, all along to the balcony's edge
        let top = NSRect(x: 0, y: 0, width: L.beirutEnd, height: ceiling)
        vgrad(NSBezierPath(rect: top), night(stone, nb), night(stoneDark, nb))
        fill(NSRect(x: 0, y: ceiling - 0.45, width: L.beirutEnd, height: 0.45), night(rgb(0.62, 0.48, 0.32), nb))
        fill(NSRect(x: 0, y: 0, width: L.beirutEnd, height: 0.35), night(rgb(1, 0.95, 0.85), nb))
        let bottom = NSRect(x: 0, y: floorFront, width: L.beirutEnd, height: height - floorFront)
        vgrad(NSBezierPath(rect: bottom), night(stone, nb), night(stoneDark, nb))
        fill(NSRect(x: 0, y: floorFront, width: L.beirutEnd, height: 0.4), night(rgb(1, 0.95, 0.85), nb))
        fill(NSRect(x: 0, y: height - 0.5, width: L.beirutEnd, height: 0.5), night(rgb(0.62, 0.48, 0.32), nb))
        // Montreal: grey stone slabs
        let mx0 = L.montrealStart, mx1 = L.width
        vgrad(NSBezierPath(rect: NSRect(x: mx0, y: 0, width: mx1 - mx0, height: ceiling)), night(rgb(0.74, 0.74, 0.78), nm), night(rgb(0.60, 0.60, 0.66), nm))
        fill(NSRect(x: mx0, y: ceiling - 0.45, width: mx1 - mx0, height: 0.45), night(rgb(0.42, 0.42, 0.48), nm))
        vgrad(NSBezierPath(rect: NSRect(x: mx0, y: floorFront, width: mx1 - mx0, height: height - floorFront)), night(rgb(0.74, 0.74, 0.78), nm), night(rgb(0.58, 0.58, 0.64), nm))
        fill(NSRect(x: mx0, y: floorFront, width: mx1 - mx0, height: 0.4), night(rgb(0.9, 0.9, 0.94), nm))

        for (i, w) in L.walls.enumerated() {
            let (a, b) = L.wallRooms[i]
            let montreal = a == .ahmad || b == .ahmad
            let n = montreal ? nm : nb
            if a == nil || b == nil {
                // an outer wall: sandstone blocks in Beirut, red brick in Montreal
                if montreal {
                    vgrad(NSBezierPath(rect: w), night(brick, n), night(brickDark, n))
                    night(rgb(0.92, 0.84, 0.78), n).withAlphaComponent(0.55).setFill()
                    var row = 0
                    for y in stride(from: 0, to: height, by: 1.5) {
                        NSRect(x: w.minX, y: y, width: w.width, height: 0.2).fill()
                        NSRect(x: w.minX + (row % 2 == 0 ? 0.8 : 1.8), y: y, width: 0.2, height: 1.5).fill()
                        row += 1
                    }
                } else {
                    vgrad(NSBezierPath(rect: w), night(stone, n), night(stoneDark, n))
                    night(rgb(0.62, 0.48, 0.32), n).withAlphaComponent(0.5).setFill()
                    for y in stride(from: 2.0, to: height, by: 3.2) { NSRect(x: w.minX, y: y, width: w.width, height: 0.25).fill() }
                }
                continue
            }
            guard let ra = a, let rb = b else { continue }
            let facade = rb == .balcony
            if L.plan.opens(ra, rb) {
                // an open way through: the lintel over it, the jambs either side
                let lintel = facade ? 6.2 : 8.4
                let col = facade ? night(stone, nb) : rgb(0.96, 0.93, 0.87)
                vgrad(NSBezierPath(rect: NSRect(x: w.minX, y: 0, width: w.width, height: lintel)), col, mix(col, stoneDark, 0.3))
                let arch = NSBezierPath()
                arch.move(to: P(w.minX - 1.4, lintel)); arch.curve(to: P(w.maxX + 1.4, lintel), controlPoint1: P(w.minX - 0.2, lintel - 1.6), controlPoint2: P(w.maxX + 0.2, lintel - 1.6))
                arch.line(to: P(w.maxX + 1.4, lintel + 0.6)); arch.line(to: P(w.minX - 1.4, lintel + 0.6)); arch.close()
                col.setFill(); arch.fill()
                // the way through: the two rooms' walls meeting, a marble threshold underfoot
                if let pa = L.plan.plan(for: ra), let pb = L.plan.plan(for: rb) {
                    let way = NSRect(x: w.minX, y: lintel + 0.6, width: w.width, height: floorBack - lintel - 0.6)
                    let top = facade ? pa.walls.top : mix(pa.walls.top, pb.walls.top, 0.5)
                    let bottom = facade ? pa.walls.bottom : mix(pa.walls.bottom, pb.walls.bottom, 0.5)
                    vgrad(NSBezierPath(rect: way), mix(top, ink, 0.10), mix(bottom, ink, 0.14))
                    vgrad(NSBezierPath(rect: NSRect(x: w.minX - 0.6, y: floorBack, width: w.width + 1.2, height: floorFront - floorBack)), marble, marbleDark)
                    fill(NSRect(x: w.minX - 0.6, y: floorFront - 0.35, width: w.width + 1.2, height: 0.35), rgb(0.1, 0.05, 0.15, 0.25))
                }
                ink.withAlphaComponent(0.35).setFill()
                NSRect(x: w.minX - 1.4, y: lintel + 0.6, width: 0.3, height: floorBack - lintel - 0.6).fill()
                NSRect(x: w.maxX + 1.1, y: lintel + 0.6, width: 0.3, height: floorBack - lintel - 0.6).fill()
                if facade {
                    // the French door to the balcony, open against the facade
                    let leaf = NSRect(x: w.maxX + 0.2, y: lintel + 0.8, width: 3.0, height: floorBack - lintel - 0.8)
                    solid(box(leaf.minX, leaf.minY, leaf.width, leaf.height, 0.3), night(cream, nb), night(creamDark, nb), line: 0.35)
                    vgrad(box(leaf.minX + 0.6, leaf.minY + 0.7, leaf.width - 1.2, leaf.height - 1.4, 0.2), rgb(0.70, 0.86, 0.98, 0.9), rgb(0.50, 0.70, 0.90, 0.9))
                    fill(NSRect(x: leaf.minX + 0.6, y: leaf.midY - 0.15, width: leaf.width - 1.2, height: 0.3), night(cream, nb))
                }
            } else {
                // a plain wall between two rooms
                vgrad(NSBezierPath(rect: w), rgb(0.97, 0.94, 0.88), rgb(0.90, 0.86, 0.78))
                fill(NSRect(x: w.minX, y: 0, width: 0.3, height: height), ink.withAlphaComponent(0.28))
                fill(NSRect(x: w.maxX - 0.3, y: 0, width: 0.3, height: height), ink.withAlphaComponent(0.28))
            }
        }
        // Beirut's walls below the floor and above the ceiling meet the slabs: redraw the slab bands over the plain walls
        for (i, w) in L.walls.enumerated() where L.wallRooms[i].left != nil && L.wallRooms[i].right != nil && L.wallRooms[i].right != .ahmad {
            vgrad(NSBezierPath(rect: NSRect(x: w.minX, y: 0, width: w.width, height: ceiling)), night(stone, nb), night(stoneDark, nb))
            fill(NSRect(x: w.minX, y: ceiling - 0.45, width: w.width, height: 0.45), night(rgb(0.62, 0.48, 0.32), nb))
            vgrad(NSBezierPath(rect: NSRect(x: w.minX, y: floorFront, width: w.width, height: height - floorFront)), night(stone, nb), night(stoneDark, nb))
            fill(NSRect(x: w.minX, y: floorFront, width: w.width, height: 0.4), night(rgb(1, 0.95, 0.85), nb))
        }
    }

    // MARK: Outside: the sky over the balcony and the sea, the plane's sea, Beirut along the coast

    static func drawOutdoors(_ s: HouseState, _ L: HouseLayout) {
        guard let bal = L.rooms[.balcony], let g = NSGraphicsContext.current?.cgContext else { return }
        let sky = NSRect(x: bal.minX, y: 0, width: L.sea.maxX - bal.minX, height: height)
        g.saveGState()
        g.clip(to: sky)
        TwoCitiesArt.drawSky(s.beirutLight, s.montrealLight, in: sky, blendFrom: L.sea.minX, to: L.sea.maxX)
        let db = s.beirutLight.dark, dm = s.montrealLight.dark
        TwoCitiesArt.drawStars(in: NSRect(x: sky.minX, y: 0, width: sky.width, height: 20), dark: { x in
            let k = max(0, min(1, (x - L.sea.minX) / max(1, L.sea.width)))
            return db + (dm - db) * k
        }, t: nil, seed: 5)
        // Beirut's sun or moon where it really is, over the balcony and the sea
        let orb = TwoCitiesArt.orb(s.beirutLight, from: bal.minX - 40, to: L.sea.maxX + 40, top: 6)
        if orb.y < 17 { TwoCitiesArt.drawOrb(s.beirutLight, at: orb, scale: 0.62) }
        // a few soft clouds by day
        if s.beirutLight.dayness > 0.3 {
            let c = rgb(1, 1, 1, 0.75 * CGFloat(s.beirutLight.dayness))
            TwoCitiesArt.drawCloud(at: P(bal.minX + bal.width * 0.30, 7.5), width: 9, color: c)
            TwoCitiesArt.drawCloud(at: P(L.sea.minX + L.sea.width * 0.62, 5.0), width: 7, color: c)
        }
        // the far coast: Beirut's blocks along the left of the balcony's view, the mountains behind
        let n = s.beirutLight.night
        let horizon: CGFloat = 18.6
        let hills = NSBezierPath()
        hills.move(to: P(bal.minX, horizon))
        hills.curve(to: P(bal.minX + bal.width * 0.55, horizon - 1.2), controlPoint1: P(bal.minX + 8, horizon - 6.5), controlPoint2: P(bal.minX + bal.width * 0.35, horizon - 3.5))
        hills.line(to: P(bal.minX + bal.width * 0.55, horizon)); hills.close()
        night(rgb(0.52, 0.62, 0.70), n).setFill(); hills.fill()
        var x = bal.minX
        var k = 0
        let windows = CGMutablePath()
        while x < bal.minX + bal.width * 0.42 {
            let w = 3.0 + noise(k, 21) * 3.2, h = 2.6 + noise(k, 22) * 4.6
            night([rgb(0.96, 0.90, 0.80), rgb(0.92, 0.84, 0.72), rgb(0.94, 0.86, 0.80)][k % 3], n).setFill()
            NSRect(x: x, y: horizon - h, width: w, height: h).fill()
            var wy = horizon - h + 1.0
            while wy < horizon - 0.8 {
                var wx = x + 0.6
                while wx < x + w - 0.6 {
                    if noise(Int(wx * 7), Int(wy * 5)) < 0.45 { windows.addRect(CGRect(x: wx, y: wy, width: 0.55, height: 0.55)) }
                    wx += 1.3
                }
                wy += 1.4
            }
            x += w + 0.4; k += 1
        }
        g.addPath(windows)
        g.setFillColor(n > 0.4 ? rgb(1, 0.85, 0.48, 0.9 * n).cgColor : rgb(0.45, 0.42, 0.48, 0.5).cgColor)
        g.fillPath()
        g.restoreGState()
        // the sea from the balcony to Montreal
        g.saveGState()
        g.clip(to: NSRect(x: sky.minX, y: horizon, width: sky.width, height: height - horizon))
        g.drawLinearGradient(cgGradient([TwoCitiesArt.water(s.beirutLight.night), TwoCitiesArt.water(s.montrealLight.night)]),
                             start: P(L.sea.minX, 0), end: P(L.sea.maxX, 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        fill(NSRect(x: sky.minX, y: horizon, width: sky.width, height: 0.45), rgb(1, 1, 1, 0.22))
        g.drawLinearGradient(cgGradient([rgb(1, 1, 1, 0.10), rgb(1, 1, 1, 0)]), start: P(0, horizon), end: P(0, horizon + 5), options: [])
        g.restoreGState()
        // Raouché's Pigeon Rocks out in the sea, just off the balcony
        let rx = L.sea.minX + min(13, L.sea.width * 0.3)
        let rock = NSBezierPath()
        rock.move(to: P(rx - 5.5, horizon + 3.2))
        rock.curve(to: P(rx - 2.2, horizon - 4.4), controlPoint1: P(rx - 5.4, horizon - 1.0), controlPoint2: P(rx - 4.0, horizon - 4.2))
        rock.curve(to: P(rx + 2.4, horizon - 2.8), controlPoint1: P(rx - 0.4, horizon - 4.8), controlPoint2: P(rx + 1.6, horizon - 4.0))
        rock.curve(to: P(rx + 3.6, horizon + 3.2), controlPoint1: P(rx + 3.4, horizon - 1.2), controlPoint2: P(rx + 3.8, horizon + 1.0))
        rock.line(to: P(rx + 1.4, horizon + 3.2))
        rock.curve(to: P(rx - 2.6, horizon + 3.2), controlPoint1: P(rx + 0.9, horizon + 0.2), controlPoint2: P(rx - 2.1, horizon + 0.2))
        rock.close()
        solid(rock, night(rgb(0.88, 0.70, 0.52), n), night(rgb(0.70, 0.52, 0.38), n), line: 0.4)
        let small = NSBezierPath()
        small.move(to: P(rx + 4.6, horizon + 3.2))
        small.curve(to: P(rx + 6.4, horizon - 0.8), controlPoint1: P(rx + 4.7, horizon + 0.4), controlPoint2: P(rx + 5.6, horizon - 0.8))
        small.curve(to: P(rx + 8.0, horizon + 3.2), controlPoint1: P(rx + 7.2, horizon - 0.8), controlPoint2: P(rx + 8.0, horizon + 0.6))
        small.close()
        solid(small, night(rgb(0.86, 0.68, 0.50), n), night(rgb(0.68, 0.50, 0.36), n), line: 0.4)
    }
}

// MARK: - The things, one by one

extension HouseArt {

    /// Whose bed `id` is in the shared room (nil elsewhere: there, it is just the one room's bed).
    static func bedOwner(_ room: HouseRoom, _ id: Int) -> FamilyMember? {
        guard room == .loulou else { return nil }
        return id == 0 ? .loulou : .yasso
    }

    /// A bed's colours: the duvet, its shade, the headboard - each sister's own, in the shared room.
    static func bedColors(_ room: HouseRoom, _ id: Int) -> (NSColor, NSColor, NSColor, NSColor) {
        switch bedOwner(room, id) {
        case .loulou:  return (rgb(0.72, 0.62, 0.96), rgb(0.55, 0.45, 0.86), rgb(0.97, 0.95, 0.99), rgb(0.84, 0.80, 0.92))
        case .yasso:   return (rgb(1.0, 0.72, 0.36), rgb(0.92, 0.55, 0.24), rgb(1.0, 0.66, 0.74), rgb(0.90, 0.48, 0.60))
        default:
            if room == .ahmad { return (rgb(0.34, 0.42, 0.58), rgb(0.24, 0.30, 0.44), rgb(0.42, 0.30, 0.22), rgb(0.30, 0.20, 0.14)) }
            return (rgb(0.78, 0.26, 0.32), rgb(0.60, 0.16, 0.24), walnut, walnutDark)
        }
    }

    static func drawPiece(_ p: PlacedPiece, in room: HouseRoom, _ r: NSRect, _ s: HouseState, _ L: HouseLayout, _ layer: Layer) {
        let n = s.light(of: room).night
        let lit = s.lighting(room)
        let on = lit != .off && n > 0.25
        switch (p.thing, layer) {
        case (.window, .back): drawWindow(p, room, s)
        case (.archWindow, .back): drawArchWindow(p, s)
        case (.door, .back): drawDoor(p, room)
        case (.painting, .back): drawCedarPainting(p)
        case (.seaPainting, .back): drawSeaPainting(p)
        case (.photos, .back): drawPhotos(p)
        case (.clock, .back): drawClock(p, room, s)
        case (.corkboard, .back): drawCorkboard(p)
        case (.poster, .back): drawPoster(p)
        case (.flag, .back): drawFlag(p)
        case (.shelf, .back): drawShelf(p, room)
        case (.fairyLights, .back): drawFairyLights(r)
        case (.coatHook, .back): drawCoatHook(p, coat: s.coatHome)
        case (.ceilingLight, .back): drawCeilingLight(p, on: lit == .on && n > 0.25)
        case (.chandelier, .back): drawChandelier(p, on: lit == .on && n > 0.25)
        case (.awning, .back): drawAwning(r, n)
        case (.bed, _), (.doubleBed, _): drawBed(p, room, s, layer)
        case (.nightstand, .back): drawNightstand(p, on: on)
        case (.wardrobe, .back): drawWardrobe(p)
        case (.dresser, .back): drawDresser(p, on: on)
        case (.plates, .back): drawPlates(p)
        case (.desk, _): drawDesk(p, room, s, layer)
        case (.vanity, .back):
            // in the shared room's own-lamp hours, her vanity bulbs follow Yasso's own light, not Loulou's desk lamp
            let vanityOn = (room == .loulou && lit == .lamp) ? (n > 0.25 && s.act(.yasso) != .asleep && s.act(.yasso) != .away) : on
            drawVanity(p, on: vanityOn)
        case (.skeleton, .back): drawSkeleton(p)
        case (.plant, .back): drawPlant(p)
        case (.smallPlant, .back): drawSmallPlant(p)
        case (.floorLamp, .back): drawFloorLamp(p, on: on)
        case (.speaker, .back): drawSpeaker(p)
        case (.radiator, .back): drawRadiator(p)
        case (.dumbbells, .back): drawDumbbells(p)
        case (.sofa, .back): drawSofa(p)
        case (.armchair, .back): drawArmchair(p)
        case (.tv, .back): drawTVSet(p)
        case (.rug, .back): drawRug(p)
        case (.diningTable, _): drawDiningTable(p, s, layer)
        case (.fridge, .back): drawFridge(p)
        case (.counter, .back): drawCounter(p)
        case (.stove, .back): drawStove(p)
        case (.sink, .back): drawSink(p)
        case (.balconyView, .back): drawLantern(r, on: on)
        case (.balconyChair, .back): drawBalconyChair(p, n)
        case (.balconyTable, .front): drawBalconyTable(p, s, n)
        case (.flowerPots, .back): drawFlowerPots(p, n)
        case (.lemonTree, .back): drawLemonTree(p, n)
        case (.laundry, .back): drawLaundry(p, n)
        case (.gardenBed, .back): drawGardenBed(p, n)
        case (.herbBed, .back): drawHerbBed(p, n)
        case (.trellis, .back): drawTrellis(p, n)
        case (.wheelbarrow, .back): drawWheelbarrow(p, n)
        case (.pottingBench, .back): drawPottingBench(p, n)
        case (.wateringCan, .back): drawStandingWateringCan(p, n)
        case (.hose, .back): drawHose(p, n)
        case (.compostBin, .back): drawCompostBin(p, n)
        case (.gardenFence, .back): drawGardenFence(p, n)
        case (.railing, .front): drawRailing(r, n)
        case (.gymMirror, .back): drawGymMirror(p)
        case (.gymRack, .back): drawGymRack(p)
        case (.gymBench, .back): drawGymBench(p)
        default: break
        }
    }

    // MARK: On the walls

    /// The glass of a window (for the lights: it lets the night in).
    static func windowGlass(_ p: PlacedPiece) -> NSRect { NSRect(x: p.x - 6.0, y: 5.8, width: 12.0, height: 9.6) }

    static func drawWindow(_ p: PlacedPiece, _ room: HouseRoom, _ s: HouseState) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let gl = windowGlass(p)
        let l = s.light(of: room), n = l.night
        let montreal = room.inMontreal
        // shutters, open against the wall (Beirut's green louvres)
        if !montreal {
            for side in [CGFloat(-1), 1] {
                let sh = NSRect(x: side < 0 ? gl.minX - 4.4 : gl.maxX + 1.2, y: gl.minY - 0.6, width: 3.2, height: gl.height + 1.2)
                solid(box(sh.minX, sh.minY, sh.width, sh.height, 0.3), rgb(0.36, 0.62, 0.46), rgb(0.24, 0.48, 0.36), line: 0.35)
                rgb(0.14, 0.32, 0.22, 0.6).setFill()
                for y in stride(from: sh.minY + 1.0, to: sh.maxY - 0.6, by: 1.0) { NSRect(x: sh.minX + 0.5, y: y, width: sh.width - 1.0, height: 0.22).fill() }
            }
        }
        // the frame and the sky through it
        solid(box(gl.minX - 0.9, gl.minY - 0.9, gl.width + 1.8, gl.height + 1.8, 0.5), montreal ? rgb(0.98, 0.98, 0.98) : cream, creamDark, line: 0.4)
        let sky = l.sky
        g.saveGState()
        g.clip(to: gl)
        g.drawLinearGradient(cgGradient([sky.top, sky.bottom]), start: P(0, gl.minY), end: P(0, gl.maxY), options: [])
        if l.dark > 0.2 {
            rgb(1, 1, 1, 0.8 * l.dark).setFill()
            for i in 0..<4 { dot(P(gl.minX + 1.5 + noise(Int(p.x) + i, 9) * (gl.width - 3), gl.minY + 1 + noise(Int(p.x) + i, 10) * 4), 0.28).fill() }
        }
        let orb = TwoCitiesArt.orb(l, from: gl.minX - 8, to: gl.maxX + 8, top: gl.minY + 2)
        if orb.y < gl.maxY - 2 { TwoCitiesArt.drawOrb(l, at: orb, scale: 0.36) }
        // the neighbours across the street (Beirut's balconies; Montreal's brick triplexes)
        var x = gl.minX - 1
        var k = Int(p.x)
        let windows = CGMutablePath()
        while x < gl.maxX {
            let w = 3.4 + noise(k, 31) * 3.0, h = 3.0 + noise(k, 32) * 3.4
            let col = montreal ? [rgb(0.72, 0.36, 0.28), rgb(0.62, 0.30, 0.26), rgb(0.80, 0.50, 0.38)][abs(k) % 3]
                               : [rgb(0.96, 0.90, 0.80), rgb(0.90, 0.82, 0.70), rgb(0.94, 0.86, 0.84)][abs(k) % 3]
            night(col, n).setFill()
            NSRect(x: x, y: gl.maxY - h, width: w, height: h).fill()
            if montreal && TwoCitiesArt.season(s.date, HouseSchedule.montreal).winter {
                fill(NSRect(x: x - 0.2, y: gl.maxY - h - 0.4, width: w + 0.4, height: 0.6), rgb(0.97, 0.98, 1.0))
            }
            var wy = gl.maxY - h + 0.9
            while wy < gl.maxY - 0.6 {
                var wx = x + 0.6
                while wx < x + w - 0.6 {
                    windows.addRect(CGRect(x: wx, y: wy, width: 0.6, height: 0.7))
                    wx += 1.4
                }
                wy += 1.5
            }
            x += w + 0.5; k += 1
        }
        g.addPath(windows)
        g.setFillColor(n > 0.4 ? rgb(1, 0.84, 0.46, 0.85 * n).cgColor : rgb(0.38, 0.46, 0.56, 0.55).cgColor)
        g.fillPath()
        // a maple branch outside Ahmad's window: red in the fall, bare in winter
        if montreal {
            let season = TwoCitiesArt.season(s.date, HouseSchedule.montreal)
            line([P(gl.maxX + 0.5, gl.minY + 1.2), P(gl.maxX - 3.5, gl.minY + 2.4), P(gl.maxX - 6, gl.minY + 2.0)], 0.5, night(rgb(0.36, 0.24, 0.18), n))
            if !season.winter {
                let leafC = season.autumn ? rgb(0.92, 0.30, 0.16) : rgb(0.30, 0.62, 0.28)
                for (dx, dy) in [(-1.6, 1.7), (-3.4, 3.0), (-5.4, 1.5)] as [(CGFloat, CGFloat)] {
                    night(leafC, n).setFill(); oval(P(gl.maxX + dx, gl.minY + dy), 0.7, 0.5).fill()
                }
            }
        }
        g.restoreGState()
        // the glazing bars, a curtain, the sill
        rgb(1, 1, 1, 0.92).setFill()
        NSRect(x: gl.midX - 0.3, y: gl.minY, width: 0.6, height: gl.height).fill()
        NSRect(x: gl.minX, y: gl.minY + gl.height * 0.42, width: gl.width, height: 0.5).fill()
        // the shared room's two curtain panels are each sister's own colour (lavender on Loulou's side, pink on
        // Yasso's); every other room's two panels match
        let curtains: (NSColor, NSColor)? = {
            switch room {
            case .loulou: return (rgb(0.80, 0.70, 1.0), rgb(1.0, 0.62, 0.72))
            case .parents: return (rgb(0.98, 0.90, 0.72), rgb(0.98, 0.90, 0.72))
            case .ahmad: return (rgb(0.85, 0.87, 0.90), rgb(0.85, 0.87, 0.90))
            default: return nil
            }
        }()
        if let (leftC, rightC) = curtains {
            for side in [CGFloat(-1), 1] {
                let c = side < 0 ? leftC : rightC
                let x0 = side < 0 ? gl.minX - 1.4 : gl.maxX + 1.4
                let cur = NSBezierPath()
                cur.move(to: P(x0, gl.minY - 1.6))
                cur.line(to: P(x0 + side * -3.0, gl.minY - 1.6))
                cur.curve(to: P(x0 + side * -1.0, gl.maxY + 1.0), controlPoint1: P(x0 + side * -2.0, gl.minY + 4), controlPoint2: P(x0 + side * -0.4, gl.minY + 6))
                cur.line(to: P(x0 + side * 0.4, gl.maxY + 1.0))
                cur.close()
                solid(cur, c, mix(c, ink, 0.18), line: 0.35)
            }
            fill(NSRect(x: gl.minX - 2.6, y: gl.minY - 2.1, width: gl.width + 5.2, height: 0.6), goldDark)
        }
        if room == .kitchen {
            // a café curtain in red gingham on the lower half
            let cc = NSRect(x: gl.minX, y: gl.minY + gl.height * 0.55, width: gl.width, height: gl.height * 0.45)
            fill(cc, rgb(1, 1, 1, 0.92))
            rgb(0.88, 0.22, 0.24, 0.7).setFill()
            for x in stride(from: cc.minX, to: cc.maxX, by: 1.6) { NSRect(x: x, y: cc.minY, width: 0.8, height: cc.height).fill() }
            for y in stride(from: cc.minY, to: cc.maxY, by: 1.6) { NSRect(x: cc.minX, y: y, width: cc.width, height: 0.8).fill() }
            fill(NSRect(x: cc.minX - 0.6, y: cc.minY - 0.3, width: cc.width + 1.2, height: 0.4), goldDark)
        }
        solid(box(gl.minX - 2.0, gl.maxY + 0.7, gl.width + 4.0, 1.0, 0.3), montreal ? rgb(0.98, 0.98, 0.98) : cream, creamDark, line: 0.35)
        if room == .kitchen {
            // basil and mint on the sill
            for (dx, c) in [(-3.4, rgb(0.30, 0.68, 0.30)), (3.2, rgb(0.42, 0.78, 0.48))] as [(CGFloat, NSColor)] {
                solid(box(gl.midX + dx - 1.3, gl.maxY - 1.4, 2.6, 2.1, 0.4), terracotta, terracottaDark, line: 0.3)
                for (lx, ly) in [(-0.9, -2.0), (0.0, -2.6), (0.9, -2.0), (-0.4, -1.6), (0.5, -1.5)] as [(CGFloat, CGFloat)] {
                    c.setFill(); oval(P(gl.midX + dx + lx, gl.maxY + ly), 0.75, 0.6).fill()
                }
            }
        }
    }

    /// The living room's triple arch (the old Lebanese house's qanatir) with coloured glass in the fanlights, the
    /// Mediterranean through it.
    static func drawArchWindow(_ p: PlacedPiece, _ s: HouseState) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let l = s.beirutLight, n = l.night
        let aw: CGFloat = 6.2, gap: CGFloat = 1.1, top: CGFloat = 6.4, bottom: CGFloat = 17.6
        let total = aw * 3 + gap * 2
        let x0 = p.x - total / 2
        // the stone surround
        let surround = box(x0 - 1.4, top - 1.0, total + 2.8, bottom - top + 2.0, 3.6)
        solid(surround, cream, creamDark, line: 0.4)
        for i in 0..<3 {
            let ax = x0 + CGFloat(i) * (aw + gap)
            let spring = top + aw / 2
            let arch = NSBezierPath()
            arch.move(to: P(ax, bottom))
            arch.line(to: P(ax, spring))
            arch.appendArc(withCenter: P(ax + aw / 2, spring), radius: aw / 2, startAngle: 180, endAngle: 0, clockwise: false)
            arch.line(to: P(ax + aw, bottom)); arch.close()
            g.saveGState()
            arch.addClip()
            let sky = l.sky
            g.drawLinearGradient(cgGradient([sky.top, sky.bottom]), start: P(0, top), end: P(0, bottom), options: [])
            // the sea, a boat
            vgrad(NSBezierPath(rect: NSRect(x: ax, y: bottom - 3.4, width: aw, height: 3.4)), TwoCitiesArt.water(n), mix(TwoCitiesArt.water(n), .black, 0.2))
            fill(NSRect(x: ax, y: bottom - 3.4, width: aw, height: 0.35), rgb(1, 1, 1, 0.3))
            if i == 1 {
                night(.white, n).setFill()
                let sail = NSBezierPath(); sail.move(to: P(ax + 3.2, bottom - 5.6)); sail.line(to: P(ax + 4.6, bottom - 3.9)); sail.line(to: P(ax + 3.2, bottom - 3.9)); sail.close(); sail.fill()
            }
            if l.dark > 0.2 { rgb(1, 1, 1, 0.8 * l.dark).setFill(); dot(P(ax + 1.6 + CGFloat(i) * 0.9, top + 5.4), 0.28).fill() }
            // the fanlight: coloured glass
            let fan = NSRect(x: ax, y: top, width: aw, height: aw / 2 + 0.4)
            let cols = [rgb(0.90, 0.24, 0.26, 0.85), rgb(0.26, 0.46, 0.88, 0.85), rgb(1.0, 0.76, 0.24, 0.85)]
            for j in 0..<3 {
                let wedge = NSBezierPath()
                wedge.move(to: P(ax + aw / 2, spring))
                wedge.appendArc(withCenter: P(ax + aw / 2, spring), radius: aw / 2, startAngle: 180 + CGFloat(j) * 60, endAngle: 240 + CGFloat(j) * 60, clockwise: false)
                wedge.close()
                cols[(j + i) % 3].setFill(); wedge.fill()
            }
            _ = fan
            fill(NSRect(x: ax, y: spring, width: aw, height: 0.45), rgb(1, 1, 1, 0.9))
            fill(NSRect(x: ax + aw / 2 - 0.25, y: spring, width: 0.5, height: bottom - spring), rgb(1, 1, 1, 0.75))
            g.restoreGState()
            ink.withAlphaComponent(0.7).setStroke(); arch.lineWidth = 0.4; arch.stroke()
        }
        // marble columns between the arches
        for i in 1..<3 {
            let cx = x0 + CGFloat(i) * (aw + gap) - gap / 2
            solid(box(cx - 0.55, top + aw / 2 - 0.6, 1.1, bottom - top - aw / 2 + 0.6, 0.3), marble, marbleDark, line: 0.3)
            solid(box(cx - 0.95, top + aw / 2 - 1.0, 1.9, 0.7, 0.2), marble, marbleDark, line: 0.3)
        }
        solid(box(x0 - 2.2, bottom, total + 4.4, 1.0, 0.3), cream, creamDark, line: 0.35)
    }

    static func drawDoor(_ p: PlacedPiece, _ room: HouseRoom) {
        let r = NSRect(x: p.x - 4.4, y: floorBack - 17.4, width: 8.8, height: 17.4)
        solid(NSBezierPath(rect: NSRect(x: r.minX - 0.9, y: r.minY - 0.9, width: r.width + 1.8, height: r.height + 0.9)),
              room == .gym ? rgb(0.45, 0.46, 0.52) : cream, room == .gym ? rgb(0.35, 0.36, 0.42) : creamDark, line: 0.4)
        let (a, b): (NSColor, NSColor) = {
            switch room {
            case .dining: return (walnut, walnutDark)
            case .loulou: return (rgb(0.97, 0.93, 0.96), rgb(0.88, 0.78, 0.86))
            case .gym: return (rgb(0.30, 0.34, 0.40), rgb(0.22, 0.24, 0.30))
            case .ahmad: return (rgb(0.96, 0.96, 0.97), rgb(0.84, 0.85, 0.88))
            default: return (wood, woodDark)
            }
        }()
        solid(NSBezierPath(rect: r), a, b, line: 0.4)
        let edge = mix(b, ink, 0.25)
        edge.setStroke()
        for pr in [NSRect(x: r.minX + 1.4, y: r.minY + 1.4, width: r.width - 2.8, height: 6.4),
                   NSRect(x: r.minX + 1.4, y: r.minY + 9.2, width: r.width - 2.8, height: 6.6)] {
            let q = box(pr.minX, pr.minY, pr.width, pr.height, 0.4); q.lineWidth = 0.35; q.stroke()
        }
        solid(dot(P(r.maxX - 1.3, r.minY + 9.0), 0.55), gold, goldDark, line: 0.25)
        if room == .loulou {
            // a heart on the girls' door
            rgb(1.0, 0.45, 0.62).setFill(); MascotArt.heartPath(center: P(r.midX, r.minY + 4.4), size: 2.4).fill()
        }
    }

    static func frame(_ r: NSRect, gilt: Bool = true) {
        solid(box(r.minX - 0.8, r.minY - 0.8, r.width + 1.6, r.height + 1.6, 0.3), gilt ? gold : walnut, gilt ? goldDark : walnutDark, line: 0.35)
    }

    /// A painting of the cedars under snowy Mount Lebanon.
    static func drawCedarPainting(_ p: PlacedPiece) {
        let r = NSRect(x: p.x - 5.6, y: 4.2, width: 11.2, height: 6.0)
        frame(r)
        vgrad(NSBezierPath(rect: r), rgb(0.62, 0.82, 1.0), rgb(0.95, 0.92, 0.84))
        let m = NSBezierPath(); m.move(to: P(r.minX, r.maxY - 1.6)); m.line(to: P(r.minX + 4.2, r.minY + 1.4)); m.line(to: P(r.minX + 7.4, r.maxY - 2.2)); m.line(to: P(r.maxX, r.minY + 2.8)); m.line(to: P(r.maxX, r.maxY)); m.line(to: P(r.minX, r.maxY)); m.close()
        rgb(0.62, 0.64, 0.78).setFill(); m.fill()
        let snow = NSBezierPath(); snow.move(to: P(r.minX + 3.0, r.minY + 2.6)); snow.line(to: P(r.minX + 4.2, r.minY + 1.4)); snow.line(to: P(r.minX + 5.4, r.minY + 2.8)); snow.close()
        NSColor.white.setFill(); snow.fill()
        fill(NSRect(x: r.minX, y: r.maxY - 1.4, width: r.width, height: 1.4), rgb(0.40, 0.66, 0.36))
        TwoCitiesArt.drawCedar(x: r.midX + 1.6, ground: r.maxY - 0.6, size: 0.42, n: 0)
    }

    /// The sea at Raouché, the Pigeon Rocks.
    static func drawSeaPainting(_ p: PlacedPiece) {
        let r = NSRect(x: p.x - 6.4, y: 4.4, width: 12.8, height: 6.4)
        frame(r)
        vgrad(NSBezierPath(rect: r), rgb(1.0, 0.76, 0.56), rgb(1.0, 0.90, 0.74))
        TwoCitiesArt.drawSun(at: P(r.minX + 3.2, r.minY + 3.0), radius: 1.2)
        vgrad(NSBezierPath(rect: NSRect(x: r.minX, y: r.minY + 3.8, width: r.width, height: r.height - 3.8)), rgb(0.30, 0.56, 0.80), rgb(0.18, 0.36, 0.62))
        let rock = NSBezierPath()
        rock.move(to: P(r.midX + 0.4, r.maxY)); rock.curve(to: P(r.midX + 2.6, r.minY + 1.6), controlPoint1: P(r.midX + 0.6, r.minY + 3.0), controlPoint2: P(r.midX + 1.6, r.minY + 1.6))
        rock.curve(to: P(r.maxX - 1.4, r.maxY), controlPoint1: P(r.midX + 4.4, r.minY + 1.8), controlPoint2: P(r.maxX - 1.2, r.minY + 3.6))
        rock.line(to: P(r.midX + 3.8, r.maxY)); rock.curve(to: P(r.midX + 2.0, r.maxY), controlPoint1: P(r.midX + 3.4, r.maxY - 1.6), controlPoint2: P(r.midX + 2.4, r.maxY - 1.6)); rock.close()
        rgb(0.80, 0.58, 0.40).setFill(); rock.fill()
    }

    /// Family photos in little frames.
    static func drawPhotos(_ p: PlacedPiece) {
        let frames: [(CGFloat, CGFloat, CGFloat, CGFloat, [FamilyMember])] = [
            (-6.0, 6.2, 3.6, 4.4, [.baba, .mama]), (-1.6, 5.2, 4.6, 5.4, [.loulou, .ahmad, .yasso]), (3.6, 6.4, 3.4, 4.0, [.yasso])]
        for (dx, y, w, h, who) in frames {
            let r = NSRect(x: p.x + dx, y: y, width: w, height: h)
            frame(r, gilt: dx < 0)
            vgrad(NSBezierPath(rect: r), rgb(0.80, 0.90, 1.0), rgb(0.98, 0.94, 0.86))
            let hair: [FamilyMember: NSColor] = [.baba: rgb(0.2, 0.14, 0.12), .mama: rgb(0.16, 0.1, 0.08), .loulou: DoctorArt.hairTop,
                                                 .ahmad: rgb(0.18, 0.12, 0.1), .yasso: rgb(0.62, 0.40, 0.24)]
            for (i, m) in who.enumerated() {
                let cx = r.minX + r.width * (CGFloat(i) + 0.5) / CGFloat(who.count)
                hair[m]!.setFill(); dot(P(cx, r.maxY - 2.2), m == .yasso ? 1.15 : 0.95).fill()
                rgb(0.95, 0.78, 0.64).setFill(); dot(P(cx, r.maxY - 1.9), 0.7).fill()
            }
        }
    }

    static func drawClock(_ p: PlacedPiece, _ room: HouseRoom, _ s: HouseState) {
        let c = P(p.x, 6.4), R: CGFloat = 2.5
        solid(dot(c, R + 0.5), gold, goldDark, line: 0.35)
        solid(dot(c, R), .white, rgb(0.92, 0.92, 0.95), line: 0.25)
        ink.setFill()
        for i in 0..<12 {
            let a = CGFloat(i) * .pi / 6
            dot(P(c.x + sin(a) * (R - 0.55), c.y - cos(a) * (R - 0.55)), i % 3 == 0 ? 0.22 : 0.12).fill()
        }
        let m = HouseSchedule.local(s.date, room.inMontreal ? HouseSchedule.montreal : HouseSchedule.beirut).minute
        let ha = CGFloat(m / 720) * 2 * .pi, ma = CGFloat(m.truncatingRemainder(dividingBy: 60) / 60) * 2 * .pi
        line([c, P(c.x + sin(ha) * 1.3, c.y - cos(ha) * 1.3)], 0.4, ink)
        line([c, P(c.x + sin(ma) * 1.95, c.y - cos(ma) * 1.95)], 0.28, ink)
        DoctorArt.alarm.setFill(); dot(c, 0.25).fill()
    }

    /// Loulou's cork board: notes, an ECG strip, a photo with a heart.
    static func drawCorkboard(_ p: PlacedPiece) {
        let r = NSRect(x: p.x - 6.4, y: 4.4, width: 12.8, height: 6.6)
        solid(box(r.minX - 0.7, r.minY - 0.7, r.width + 1.4, r.height + 1.4, 0.3), wood, woodDark, line: 0.35)
        vgrad(NSBezierPath(rect: r), rgb(0.86, 0.68, 0.46), rgb(0.78, 0.58, 0.38))
        let notes: [(CGFloat, CGFloat, NSColor)] = [(0.6, 0.6, rgb(1, 0.94, 0.48)), (3.6, 2.8, rgb(1, 0.70, 0.80)), (9.6, 0.8, rgb(0.60, 0.94, 0.82))]
        for (dx, dy, c) in notes {
            solid(NSBezierPath(rect: NSRect(x: r.minX + dx, y: r.minY + dy, width: 2.6, height: 2.6)), c, line: 0.2)
            rgb(0.3, 0.3, 0.4, 0.6).setFill()
            NSRect(x: r.minX + dx + 0.4, y: r.minY + dy + 0.9, width: 1.7, height: 0.18).fill()
            NSRect(x: r.minX + dx + 0.4, y: r.minY + dy + 1.6, width: 1.2, height: 0.18).fill()
            DoctorArt.alarm.setFill(); dot(P(r.minX + dx + 1.3, r.minY + dy + 0.2), 0.3).fill()
        }
        // an ECG strip
        fill(NSRect(x: r.minX + 6.6, y: r.minY + 3.9, width: 5.6, height: 1.8), .white)
        line([P(r.minX + 6.8, r.minY + 5.0), P(r.minX + 8.0, r.minY + 5.0), P(r.minX + 8.4, r.minY + 4.1), P(r.minX + 8.8, r.minY + 5.5),
              P(r.minX + 9.2, r.minY + 5.0), P(r.minX + 12.0, r.minY + 5.0)], 0.25, Palette.pulse)
        // a photo with a heart
        solid(NSBezierPath(rect: NSRect(x: r.minX + 0.5, y: r.minY + 3.6, width: 2.8, height: 2.6)), .white, line: 0.2)
        rgb(1.0, 0.36, 0.52).setFill(); MascotArt.heartPath(center: P(r.minX + 1.9, r.minY + 4.8), size: 1.5).fill()
    }

    static func drawPoster(_ p: PlacedPiece) {
        if p.piece.id == 0 {
            let r = NSRect(x: p.x - 3.8, y: 5.0, width: 7.6, height: 9.4)
            solid(NSBezierPath(rect: r), rgb(1.0, 0.56, 0.72), rgb(0.94, 0.40, 0.62), line: 0.35)
            NSColor.white.setFill(); MascotArt.heartPath(center: P(r.midX, r.midY - 0.4), size: 4.6).fill()
            rgb(1, 0.92, 0.5).setFill()
            for (dx, dy) in [(-2.4, -3.2), (2.6, 3.0), (2.2, -3.4)] as [(CGFloat, CGFloat)] { dot(P(r.midX + dx, r.midY + dy), 0.4).fill() }
        } else {
            let r = NSRect(x: p.x - 3.6, y: 5.4, width: 7.2, height: 8.4)
            solid(NSBezierPath(rect: r), rgb(0.36, 0.20, 0.52), rgb(0.22, 0.12, 0.36), line: 0.35)
            solid(dot(P(r.midX, r.midY - 0.6), 2.5), rgb(0.08, 0.06, 0.1), line: 0.2)
            rgb(1.0, 0.5, 0.7).setFill(); dot(P(r.midX, r.midY - 0.6), 0.9).fill()
            NSColor.white.withAlphaComponent(0.85).setFill()
            NSRect(x: r.minX + 1.0, y: r.maxY - 1.6, width: r.width - 2.0, height: 0.5).fill()
        }
    }

    /// The Lebanese flag: red, white with the green cedar, red.
    static func drawFlag(_ p: PlacedPiece) {
        let r = NSRect(x: p.x - 5.6, y: 4.6, width: 11.2, height: 7.0)
        fill(r, .white)
        fill(NSRect(x: r.minX, y: r.minY, width: r.width, height: r.height / 4), rgb(0.90, 0.12, 0.16))
        fill(NSRect(x: r.minX, y: r.maxY - r.height / 4, width: r.width, height: r.height / 4), rgb(0.90, 0.12, 0.16))
        TwoCitiesArt.drawCedar(x: r.midX, ground: r.midY + 1.6, size: 0.30, n: 0)
        ink.withAlphaComponent(0.5).setStroke(); let b = NSBezierPath(rect: r); b.lineWidth = 0.3; b.stroke()
        for x in [r.minX + 0.4, r.maxX - 0.4] { solid(dot(P(x, r.minY + 0.3), 0.35), rgb(0.3, 0.6, 1), line: 0.15) }
    }

    /// A wall shelf: books, a little plant, a keepsake.
    static func drawShelf(_ p: PlacedPiece, _ room: HouseRoom) {
        let y: CGFloat = 9.6, x0 = p.x - 7.6
        let cols = [rgb(0.90, 0.30, 0.34), rgb(0.30, 0.50, 0.86), rgb(0.98, 0.78, 0.30), rgb(0.40, 0.74, 0.56), rgb(0.66, 0.44, 0.84)]
        var x = x0 + 0.6
        for i in 0..<5 {
            let h: CGFloat = 2.6 + noise(i, room == .ahmad ? 7 : 3) * 1.5, w: CGFloat = 0.95 + noise(i, 4) * 0.4
            solid(NSBezierPath(rect: NSRect(x: x, y: y - h, width: w, height: h)), cols[(i + (room == .ahmad ? 2 : 0)) % 5], line: 0.25)
            x += w + 0.15
        }
        // a plant
        solid(box(x0 + 10.4, y - 1.6, 1.9, 1.6, 0.3), terracotta, terracottaDark, line: 0.25)
        leaf.setFill()
        for (dx, dy) in [(-0.6, -2.3), (0.4, -2.8), (1.2, -2.1), (-1.0, -1.6), (1.6, -1.3)] as [(CGFloat, CGFloat)] { oval(P(x0 + 11.35 + dx, y + dy), 0.65, 0.5).fill() }
        if room == .loulou {
            // the graduation cap she is working for
            let c = P(x0 + 14.4, y - 1.2)
            solid(box(c.x - 1.1, c.y - 0.4, 2.2, 1.4, 0.3), rgb(0.15, 0.12, 0.2), line: 0.2)
            let top = NSBezierPath(); top.move(to: P(c.x - 2.0, c.y - 0.6)); top.line(to: P(c.x, c.y - 1.5)); top.line(to: P(c.x + 2.0, c.y - 0.6)); top.line(to: P(c.x, c.y + 0.2)); top.close()
            solid(top, rgb(0.2, 0.16, 0.26), line: 0.2)
            line([P(c.x + 0.2, c.y - 0.6), P(c.x + 1.6, c.y + 0.4)], 0.25, gold)
        } else {
            // a trophy
            solid(box(x0 + 13.6, y - 0.7, 1.8, 0.7, 0.2), goldDark, line: 0.2)
            let cup = NSBezierPath(); cup.move(to: P(x0 + 13.4, y - 3.0)); cup.line(to: P(x0 + 15.6, y - 3.0)); cup.curve(to: P(x0 + 14.5, y - 0.8), controlPoint1: P(x0 + 15.6, y - 1.6), controlPoint2: P(x0 + 15.0, y - 1.0))
            cup.curve(to: P(x0 + 13.4, y - 3.0), controlPoint1: P(x0 + 14.0, y - 1.0), controlPoint2: P(x0 + 13.4, y - 1.6)); cup.close()
            solid(cup, gold, goldDark, line: 0.25)
        }
        solid(box(x0, y, 15.2, 0.8, 0.2), wood, woodDark, line: 0.3)
        for bx in [x0 + 1.6, x0 + 13.6] { solid(NSBezierPath(rect: NSRect(x: bx - 0.3, y: y + 0.8, width: 0.6, height: 1.2)), woodDark, line: 0.15) }
    }

    /// Where Yasso's fairy lights hang (each bulb's centre), and their colours.
    static func fairyBulbs(_ r: NSRect) -> [(CGPoint, NSColor)] {
        let cols = [rgb(1.0, 0.80, 0.40), rgb(1.0, 0.55, 0.70), rgb(0.70, 0.90, 1.0), rgb(1.0, 0.95, 0.70)]
        var out: [(CGPoint, NSColor)] = []
        let swoops = 3
        let sw = (r.width - 4) / CGFloat(swoops)
        var i = 0
        for x in stride(from: r.minX + 3.0, to: r.maxX - 2.0, by: 4.2) {
            let u = (x - r.minX - 2) / sw
            let sag = 2.6 * abs(sin(u * .pi))
            out.append((P(x, 3.6 + sag + 0.7), cols[i % cols.count]))
            i += 1
        }
        return out
    }

    static func drawFairyLights(_ r: NSRect) {
        let bulbs = fairyBulbs(r)
        guard bulbs.count > 1 else { return }
        let wire = NSBezierPath()
        wire.move(to: P(r.minX + 1, 3.2))
        for (c, _) in bulbs { wire.line(to: P(c.x, c.y - 0.7)) }
        wire.line(to: P(r.maxX - 1, 3.2))
        wire.lineWidth = 0.3; rgb(0.3, 0.25, 0.3, 0.8).setStroke(); wire.stroke()
        for (c, col) in bulbs { solid(oval(c, 0.55, 0.7), col, mix(col, .white, 0.3), line: 0.2) }
    }

    /// Her white coat and stethoscope on the hook, and her tote bag; when she is at the hospital, only the hook.
    static func drawCoatHook(_ p: PlacedPiece, coat: Bool) {
        let y: CGFloat = 8.0
        solid(box(p.x - 4.4, y, 8.8, 1.0, 0.3), wood, woodDark, line: 0.3)
        for dx in [CGFloat(-2.4), 2.4] { solid(dot(P(p.x + dx, y + 1.3), 0.5), gold, goldDark, line: 0.2) }
        guard coat else { return }
        // the tote bag on the right hook
        let bag = box(p.x + 0.9, y + 3.6, 3.6, 3.8, 0.6)
        solid(bag, rgb(0.96, 0.92, 0.82), rgb(0.88, 0.82, 0.70), line: 0.3)
        line([P(p.x + 1.4, y + 3.8), P(p.x + 2.4, y + 1.6), P(p.x + 3.9, y + 3.8)], 0.3, rgb(0.6, 0.5, 0.4))
        rgb(1.0, 0.45, 0.62).setFill(); MascotArt.heartPath(center: P(p.x + 2.7, y + 5.5), size: 1.6).fill()
        // the white coat on the left hook
        let cx = p.x - 2.4
        let coatP = NSBezierPath()
        coatP.move(to: P(cx - 1.0, y + 1.6))
        coatP.curve(to: P(cx - 3.2, y + 3.4), controlPoint1: P(cx - 2.2, y + 1.8), controlPoint2: P(cx - 3.0, y + 2.4))
        coatP.line(to: P(cx - 3.6, y + 14.6))
        coatP.line(to: P(cx + 3.6, y + 14.6))
        coatP.line(to: P(cx + 3.2, y + 3.4))
        coatP.curve(to: P(cx + 1.0, y + 1.6), controlPoint1: P(cx + 3.0, y + 2.4), controlPoint2: P(cx + 2.2, y + 1.8))
        coatP.close()
        solid(coatP, DoctorArt.coatTop, DoctorArt.coatBot, line: 0.4)
        let lapel = NSBezierPath(); lapel.move(to: P(cx - 1.0, y + 1.7)); lapel.line(to: P(cx, y + 5.4)); lapel.line(to: P(cx + 1.0, y + 1.7))
        lapel.lineWidth = 0.35; ink.withAlphaComponent(0.6).setStroke(); lapel.stroke()
        line([P(cx, y + 5.4), P(cx, y + 14.4)], 0.25, ink.withAlphaComponent(0.35))
        ink.withAlphaComponent(0.45).setStroke()
        for px in [cx - 2.6, cx + 0.8] { let pk = box(px, y + 9.0, 1.8, 1.5, 0.3); pk.lineWidth = 0.28; pk.stroke() }
        line([P(cx - 1.9, y + 8.6), P(cx - 1.9, y + 9.6)], 0.35, DoctorArt.steth)
        // the stethoscope round the hook, the chest piece hanging
        DoctorArt.steth.setStroke()
        let st = NSBezierPath()
        st.move(to: P(cx - 1.4, y + 2.0)); st.curve(to: P(cx + 0.6, y + 8.0), controlPoint1: P(cx - 2.2, y + 5.0), controlPoint2: P(cx - 0.6, y + 7.4))
        st.move(to: P(cx + 1.4, y + 2.0)); st.curve(to: P(cx + 0.6, y + 8.0), controlPoint1: P(cx + 2.0, y + 4.6), controlPoint2: P(cx + 1.4, y + 7.0))
        st.lineWidth = 0.55; st.lineCapStyle = .round; st.stroke()
        solid(dot(P(cx + 0.6, y + 8.6), 0.8), rgb(0.88, 0.92, 0.97), line: 0.3)
        solid(dot(P(cx, y + 1.3), 0.5), gold, goldDark, line: 0.2)
    }

    static func drawCeilingLight(_ p: PlacedPiece, on: Bool) {
        let dome = NSBezierPath()
        dome.move(to: P(p.x - 4.0, ceiling)); dome.curve(to: P(p.x + 4.0, ceiling), controlPoint1: P(p.x - 3.6, ceiling + 2.2), controlPoint2: P(p.x + 3.6, ceiling + 2.2))
        dome.close()
        solid(dome, on ? rgb(1.0, 0.97, 0.80) : rgb(0.97, 0.96, 0.94), on ? rgb(1.0, 0.86, 0.50) : rgb(0.84, 0.84, 0.86), line: 0.35)
        fill(NSRect(x: p.x - 4.4, y: ceiling - 0.1, width: 8.8, height: 0.5), goldDark)
    }

    static func drawChandelier(_ p: PlacedPiece, on: Bool) {
        line([P(p.x, ceiling), P(p.x, ceiling + 0.9)], 0.4, goldDark)
        let y = ceiling + 2.0
        // the arms, five candle bulbs, crystal drops
        let arms = NSBezierPath()
        arms.move(to: P(p.x - 4.4, y - 0.7)); arms.curve(to: P(p.x + 4.4, y - 0.7), controlPoint1: P(p.x - 3.2, y + 1.5), controlPoint2: P(p.x + 3.2, y + 1.5))
        arms.lineWidth = 1.0; ink.setStroke(); arms.stroke(); arms.lineWidth = 0.55; gold.setStroke(); arms.stroke()
        for (dx, dy) in [(-4.4, -0.7), (-2.2, 0.15), (0.0, 0.45), (2.2, 0.15), (4.4, -0.7)] as [(CGFloat, CGFloat)] {
            let c = P(p.x + dx, y + dy)
            solid(box(c.x - 0.35, c.y - 1.3, 0.7, 1.3, 0.2), rgb(1, 0.98, 0.93), line: 0.2)
            (on ? rgb(1.0, 0.86, 0.36) : rgb(1.0, 0.93, 0.76)).setFill(); oval(P(c.x, c.y - 1.7), 0.36, 0.5).fill()
            rgb(0.78, 0.92, 1.0).setFill(); dot(P(c.x, c.y + 0.7), 0.3).fill()
        }
        solid(oval(P(p.x, y + 0.9), 1.1, 0.8), gold, goldDark, line: 0.3)
        rgb(0.82, 0.95, 1.0).setFill(); dot(P(p.x, y + 2.1), 0.42).fill()
    }

    /// A striped awning over the balcony, scalloped along its edge.
    static func drawAwning(_ r: NSRect, _ n: CGFloat) {
        let y0 = ceiling, y1 = ceiling + 2.6
        let sw: CGFloat = 2.6
        var i = 0
        for x in stride(from: r.minX, to: r.maxX, by: sw) {
            let c = i % 2 == 0 ? rgb(0.98, 0.96, 0.90) : rgb(0.20, 0.56, 0.58)
            let strip = NSBezierPath()
            strip.move(to: P(x, y0)); strip.line(to: P(x + sw, y0)); strip.line(to: P(x + sw, y1))
            strip.appendArc(withCenter: P(x + sw / 2, y1), radius: sw / 2, startAngle: 0, endAngle: 180, clockwise: false)
            strip.close()
            night(c, n * 0.6).setFill(); strip.fill()
            i += 1
        }
        let edge = NSBezierPath(); edge.move(to: P(r.minX, y0)); edge.line(to: P(r.maxX, y0)); edge.lineWidth = 0.6; ink.withAlphaComponent(0.5).setStroke(); edge.stroke()
        fill(NSRect(x: r.minX, y: y1 + sw / 2, width: r.width, height: 0.9), rgb(0, 0, 0, 0.08))
    }

    /// A lantern on the facade by the balcony door.
    static func drawLantern(_ r: NSRect, on: Bool) {
        let c = P(r.minX + 5.2, 8.6)
        line([P(r.minX + 3.4, c.y - 1.8), P(c.x, c.y - 1.8)], 0.4, iron)
        let body = NSBezierPath(); body.move(to: P(c.x - 1.2, c.y - 1.4)); body.line(to: P(c.x + 1.2, c.y - 1.4)); body.line(to: P(c.x + 0.9, c.y + 1.4)); body.line(to: P(c.x - 0.9, c.y + 1.4)); body.close()
        solid(body, on ? rgb(1.0, 0.88, 0.50) : rgb(0.80, 0.82, 0.86), on ? rgb(1.0, 0.70, 0.30) : rgb(0.62, 0.64, 0.70), line: 0.35)
        let cap = NSBezierPath(); cap.move(to: P(c.x - 1.6, c.y - 1.4)); cap.line(to: P(c.x, c.y - 2.6)); cap.line(to: P(c.x + 1.6, c.y - 1.4)); cap.close()
        solid(cap, iron, line: 0.25)
    }

    // MARK: Beds

    static func drawBed(_ p: PlacedPiece, _ room: HouseRoom, _ s: HouseState, _ layer: Layer) {
        let double = p.thing == .doubleBed
        let headRight = !p.piece.flip
        let owner = bedOwner(room, p.piece.id)
        let (duvet, duvetDark, head, headDark) = bedColors(room, p.piece.id)
        let headX = headRight ? p.maxX - 2.6 : p.minX, footX = headRight ? p.minX : p.maxX - 1.8
        let yM = mattressY
        if layer == .front {
            // the footboard
            solid(box(footX, F - 7.0, 1.8, 7.0, 0.7), head, headDark, line: 0.4)
            return
        }
        // in the shared room, each bed is made or occupied by its OWN sister alone; elsewhere (the parents' one
        // double bed), either of them lying down is enough to show it occupied
        let occupied = owner != nil ? s.act(owner!) == .asleep : s.people(in: room).contains { s.act($0) == .asleep }
        // the headboard
        let hb = double ? 15.4 : 13.0
        let board = NSBezierPath(roundedRect: NSRect(x: headX, y: F - hb, width: 2.6, height: hb), xRadius: 1.2, yRadius: 1.2)
        solid(board, head, headDark, line: 0.45)
        if double {
            // a carved crest on the walnut
            let crest = NSBezierPath()
            let cx = headX + 1.3
            crest.move(to: P(cx - 2.2, F - hb + 1.2)); crest.curve(to: P(cx + 2.2, F - hb + 1.2), controlPoint1: P(cx - 1.6, F - hb - 2.0), controlPoint2: P(cx + 1.6, F - hb - 2.0))
            crest.close()
            solid(crest, head, headDark, line: 0.4)
            solid(dot(P(cx, F - hb - 0.1), 0.5), gold, goldDark, line: 0.2)
        }
        // the frame, the legs, the mattress
        let x0 = headRight ? footX + 1.0 : headX + 2.0, x1 = headRight ? headX + 0.6 : footX + 0.8
        solid(NSBezierPath(rect: NSRect(x: x0, y: yM + 1.6, width: x1 - x0, height: 1.6)), head, headDark, line: 0.4)
        for lx in [x0 + 0.6, x1 - 1.6] { solid(NSBezierPath(rect: NSRect(x: lx, y: yM + 3.2, width: 1.0, height: F - yM - 3.2)), headDark, line: 0.3) }
        solid(box(x0, yM - 0.1, x1 - x0, 1.8, 0.6), .white, rgb(0.90, 0.91, 0.96), line: 0.4)
        // pillows at the head
        let px = headRight ? headX - 4.4 : headX + 2.6 + 4.4
        if double { solid(box(px - 3.6, yM - 4.2, 7.2, 2.8, 1.3), rgb(0.98, 0.96, 0.92), rgb(0.88, 0.86, 0.82), line: 0.4) }
        solid(box(px - 3.6, yM - 2.4, 7.2, 2.8, 1.3), .white, rgb(0.90, 0.91, 0.96), line: 0.4)
        if !occupied {
            // made: the duvet folded back at the pillow, a cushion
            let dx0 = headRight ? x0 - 0.4 : px + 3.2, dx1 = headRight ? px - 3.2 : x1 + 0.4
            let d = box(dx0, yM - 2.6, dx1 - dx0, 4.6, 1.6)
            solid(d, duvet, duvetDark, line: 0.45)
            let fold = box(headRight ? dx1 - 2.4 : dx0, yM - 2.6, 2.4, 4.6, 1.0)
            solid(fold, .white, rgb(0.88, 0.90, 0.96), line: 0.35)
            rgb(1, 1, 1, 0.22).setFill()
            switch owner {
            case .loulou:
                for x in stride(from: dx0 + 2, to: dx1 - 3, by: 3.2) { MascotArt.heartPath(center: P(x, yM - 0.3), size: 1.1).fill() }
            case .yasso:
                for x in stride(from: dx0 + 1.5, to: dx1 - 3, by: 2.6) { NSRect(x: x, y: yM - 2.3, width: 1.0, height: 4.0).fill() }
            default:
                NSRect(x: dx0 + 0.6, y: yM - 1.6, width: dx1 - dx0 - 3.2, height: 0.4).fill()
            }
            if let owner {
                // a soft toy on the pillow
                let tx = px + (headRight ? -1.6 : 1.6)
                let bear = owner == .loulou ? rgb(0.84, 0.62, 0.44) : rgb(1.0, 0.80, 0.86)
                solid(dot(P(tx, yM - 3.6), 1.3), bear, line: 0.3)
                for ex in [CGFloat(-0.9), 0.9] { solid(dot(P(tx + ex, yM - 4.7), 0.5), bear, line: 0.25) }
                ink.setFill(); dot(P(tx - 0.4, yM - 3.8), 0.14).fill(); dot(P(tx + 0.4, yM - 3.8), 0.14).fill()
            }
        }
    }

    static func drawNightstand(_ p: PlacedPiece, on: Bool) {
        let r = NSRect(x: p.x - 3.0, y: F - 6.6, width: 6.0, height: 6.6)
        solid(box(r.minX, r.minY, r.width, r.height, 0.5), walnut, walnutDark, line: 0.4)
        line([P(r.minX + 0.4, r.minY + 3.0), P(r.maxX - 0.4, r.minY + 3.0)], 0.3, walnutDark)
        solid(dot(P(r.midX, r.minY + 1.6), 0.4), gold, goldDark, line: 0.15)
        solid(dot(P(r.midX, r.minY + 4.6), 0.4), gold, goldDark, line: 0.15)
        // a lamp
        solid(box(p.x - 0.9, r.minY - 1.6, 1.8, 1.6, 0.6), gold, goldDark, line: 0.25)
        line([P(p.x, r.minY - 1.6), P(p.x, r.minY - 2.8)], 0.35, goldDark)
        let shade = NSBezierPath(); shade.move(to: P(p.x - 1.6, r.minY - 5.4)); shade.line(to: P(p.x + 1.6, r.minY - 5.4)); shade.line(to: P(p.x + 2.4, r.minY - 2.7)); shade.line(to: P(p.x - 2.4, r.minY - 2.7)); shade.close()
        solid(shade, on ? rgb(1.0, 0.94, 0.70) : rgb(0.98, 0.88, 0.80), on ? rgb(1.0, 0.80, 0.46) : rgb(0.90, 0.74, 0.66), line: 0.35)
    }

    static func drawWardrobe(_ p: PlacedPiece) {
        let r = NSRect(x: p.x - 7.2, y: F - 21.0, width: 14.4, height: 20.2)
        solid(NSBezierPath(rect: r), walnut, walnutDark, line: 0.45)
        solid(box(r.minX - 0.8, r.minY - 1.2, r.width + 1.6, 1.4, 0.4), walnut, walnutDark, line: 0.4)
        let crest = NSBezierPath(); crest.move(to: P(r.midX - 3.4, r.minY - 1.2)); crest.curve(to: P(r.midX + 3.4, r.minY - 1.2), controlPoint1: P(r.midX - 2.0, r.minY - 3.0), controlPoint2: P(r.midX + 2.0, r.minY - 3.0)); crest.close()
        solid(crest, walnut, walnutDark, line: 0.35)
        // two doors: a mirror on one
        let dl = NSRect(x: r.minX + 0.9, y: r.minY + 1.0, width: r.width / 2 - 1.3, height: r.height - 2.0)
        let dr = NSRect(x: r.midX + 0.4, y: r.minY + 1.0, width: r.width / 2 - 1.3, height: r.height - 2.0)
        walnutDark.setStroke(); let a = box(dl.minX, dl.minY, dl.width, dl.height, 0.4); a.lineWidth = 0.35; a.stroke()
        vgrad(box(dr.minX + 0.4, dr.minY + 0.4, dr.width - 0.8, dr.height - 0.8, 0.4), rgb(0.82, 0.92, 1.0), rgb(0.62, 0.74, 0.88))
        rgb(1, 1, 1, 0.5).setStroke()
        let shine = NSBezierPath(); shine.move(to: P(dr.minX + 1.0, dr.minY + 5)); shine.line(to: P(dr.minX + 3.6, dr.minY + 1.6)); shine.lineWidth = 0.5; shine.stroke()
        for x in [r.midX - 0.8, r.midX + 0.8] { solid(dot(P(x, r.midY), 0.38), gold, goldDark, line: 0.15) }
        for x in [r.minX + 0.6, r.maxX - 1.8] { solid(NSBezierPath(rect: NSRect(x: x, y: r.maxY, width: 1.2, height: F - r.maxY)), walnutDark, line: 0.25) }
    }

    /// Mama's dresser: three drawers, a tall oval mirror, her perfume and a jewellery box.
    static func drawDresser(_ p: PlacedPiece, on: Bool) {
        let r = NSRect(x: p.x - 6.8, y: F - 9.0, width: 13.6, height: 8.2)
        // the mirror on its stand
        line([P(p.x - 3.6, r.minY), P(p.x - 3.6, r.minY - 4.6)], 0.8, walnutDark)
        line([P(p.x + 3.6, r.minY), P(p.x + 3.6, r.minY - 4.6)], 0.8, walnutDark)
        let mc = P(p.x, r.minY - 7.4)
        solid(oval(mc, 3.8, 5.0), walnut, walnutDark, line: 0.4)
        vgrad(oval(mc, 3.0, 4.2), rgb(0.84, 0.93, 1.0), rgb(0.64, 0.76, 0.90))
        rgb(1, 1, 1, 0.55).setStroke(); let sh = NSBezierPath(); sh.move(to: P(mc.x - 1.6, mc.y + 1.0)); sh.line(to: P(mc.x - 0.2, mc.y - 2.2)); sh.lineWidth = 0.5; sh.stroke()
        solid(dot(P(mc.x, mc.y - 5.0), 0.6), gold, goldDark, line: 0.2)
        // the chest of drawers
        solid(box(r.minX, r.minY, r.width, r.height, 0.5), walnut, walnutDark, line: 0.45)
        solid(box(r.minX - 0.6, r.minY - 0.8, r.width + 1.2, 0.9, 0.3), walnut, walnutDark, line: 0.35)
        for i in 0..<3 {
            let y = r.minY + 0.8 + CGFloat(i) * 2.4
            walnutDark.setStroke(); let d = box(r.minX + 0.8, y, r.width - 1.6, 2.0, 0.3); d.lineWidth = 0.3; d.stroke()
            for dx in [CGFloat(-2.8), 2.8] { solid(dot(P(p.x + dx, y + 1.0), 0.32), gold, goldDark, line: 0.12) }
        }
        for fx in [r.minX + 0.5, r.maxX - 1.5] { solid(NSBezierPath(rect: NSRect(x: fx, y: r.maxY, width: 1.0, height: F - r.maxY)), walnutDark, line: 0.2) }
        // perfume, a jewellery box, a little photo
        let top = r.minY - 0.8
        solid(box(r.minX + 1.0, top - 2.2, 1.6, 2.2, 0.5), rgb(1.0, 0.72, 0.80, 0.95), line: 0.3)
        solid(box(r.minX + 1.4, top - 2.8, 0.8, 0.6, 0.2), gold, line: 0.15)
        solid(box(r.maxX - 4.4, top - 1.6, 3.2, 1.6, 0.3), rgb(0.86, 0.26, 0.34), rgb(0.66, 0.16, 0.24), line: 0.3)
        line([P(r.maxX - 4.4, top - 1.0), P(r.maxX - 1.2, top - 1.0)], 0.25, gold)
    }

    /// Decorative plates on the dining room wall, blue and white.
    static func drawPlates(_ p: PlacedPiece) {
        for (dx, y, R) in [(-5.0, 6.6, 2.3), (0.0, 5.4, 2.8), (5.0, 6.6, 2.3)] as [(CGFloat, CGFloat, CGFloat)] {
            let c = P(p.x + dx, y)
            solid(dot(c, R), .white, rgb(0.90, 0.92, 0.96), line: 0.35)
            rgb(0.20, 0.42, 0.82).setStroke(); let band = dot(c, R - 0.55); band.lineWidth = 0.35; band.stroke()
            rgb(0.20, 0.42, 0.82).setFill()
            for a in 0..<4 {
                let th = CGFloat(a) * .pi / 2 + .pi / 4
                oval(P(c.x + cos(th) * R * 0.38, c.y + sin(th) * R * 0.38), R * 0.17, R * 0.17).fill()
            }
            dot(c, R * 0.16).fill()
        }
    }

    // MARK: Desks

    static func drawDesk(_ p: PlacedPiece, _ room: HouseRoom, _ s: HouseState, _ layer: Layer) {
        let ahmad = room.inMontreal
        let top = tableY - 0.9
        if layer == .back {
            // the chair behind whoever sits there
            if ahmad {
                let back = box(p.x - 4.2, F - 16.0, 8.4, 8.6, 2.2)
                solid(back, rgb(0.22, 0.22, 0.28), rgb(0.12, 0.12, 0.16), line: 0.4)
                solid(box(p.x - 2.6, F - 17.6, 5.2, 2.0, 0.9), rgb(0.22, 0.22, 0.28), rgb(0.12, 0.12, 0.16), line: 0.35)
                fill(NSRect(x: p.x - 3.0, y: F - 15.0, width: 0.4, height: 6.0), rgb(0.85, 0.20, 0.24))
            } else {
                let back = box(p.x - 4.0, F - 15.2, 8.0, 7.4, 2.0)
                solid(back, rgb(0.98, 0.97, 0.99), rgb(0.86, 0.84, 0.92), line: 0.4)
                solid(box(p.x - 3.0, F - 14.2, 6.0, 5.0, 1.6), rgb(0.80, 0.70, 1.0), rgb(0.66, 0.56, 0.90), line: 0.3)
            }
            if ahmad {
                // a monitor beside the laptop (his second screen), its back to us at an angle
                let mx = p.minX + 4.6
                line([P(mx, top), P(mx, top - 3.0)], 0.7, rgb(0.2, 0.2, 0.24))
                solid(box(mx - 3.4, top - 9.4, 6.8, 6.6, 0.6), rgb(0.26, 0.26, 0.32), rgb(0.16, 0.16, 0.2), line: 0.4)
            }
            return
        }
        // the desk in front of the chair
        let deskTop = NSRect(x: p.minX, y: top, width: p.width, height: 1.0)
        let (wa, wb) = ahmad ? (rgb(0.86, 0.76, 0.62), rgb(0.74, 0.62, 0.48)) : (rgb(0.99, 0.98, 1.0), rgb(0.88, 0.86, 0.94))
        for lx in [p.minX + 0.6, p.maxX - 1.7] { solid(NSBezierPath(rect: NSRect(x: lx, y: top + 1.0, width: 1.1, height: F - top - 1.0)), wb, line: 0.35) }
        solid(box(p.minX + 1.4, top + 0.9, p.width - 2.8, 3.4, 0.3), wa, wb, line: 0.4)
        line([P(p.x - 3.0, top + 2.6), P(p.x + 3.0, top + 2.6)], 0.45, wb.blended(withFraction: 0.4, of: ink) ?? wb)
        solid(NSBezierPath(rect: deskTop), wa, wb, line: 0.4)
        if ahmad {
            // the laptop's lid toward us (a cedar sticker on it), a mug, his phone
            let lid = box(p.x - 4.4, top - 6.0, 8.8, 6.0, 0.7)
            solid(lid, rgb(0.84, 0.86, 0.90), rgb(0.66, 0.68, 0.74), line: 0.4)
            TwoCitiesArt.drawCedar(x: p.x, ground: top - 2.6, size: 0.20, n: 0)
            solid(box(p.x - 5.0, top - 0.5, 10.0, 0.6, 0.2), rgb(0.70, 0.72, 0.78), line: 0.25)
            drawMug(P(p.maxX - 3.6, top), color: rgb(0.20, 0.50, 0.86))
            solid(box(p.minX + 8.0, top - 0.5, 2.6, 0.6, 0.2), rgb(0.12, 0.12, 0.16), line: 0.2)
            if s.act(.ahmad) == .dinner {
                FamilyArt.drawProp(.bowl, at: P(p.minX + 3.6, top - 0.6), scale: k * 0.9)
            }
        } else {
            // a stack of fat medical books, the open one in front of her, a highlighter, her mug
            let cols = [rgb(0.86, 0.26, 0.30), rgb(0.26, 0.48, 0.84), rgb(0.30, 0.66, 0.46)]
            for (i, c) in cols.enumerated() {
                let b = NSRect(x: p.minX + 0.8 + CGFloat(i) * 0.3, y: top - 1.3 * CGFloat(i + 1), width: 5.0 - CGFloat(i) * 0.4, height: 1.3)
                solid(NSBezierPath(rect: b), c, line: 0.3)
                fill(NSRect(x: b.minX + 0.4, y: b.minY + 0.35, width: b.width - 0.8, height: 0.25), rgb(1, 1, 1, 0.7))
            }
            let book = NSBezierPath()
            book.move(to: P(p.x - 4.0, top)); book.line(to: P(p.x - 3.6, top - 1.4)); book.curve(to: P(p.x, top - 1.0), controlPoint1: P(p.x - 2.0, top - 1.9), controlPoint2: P(p.x - 0.8, top - 1.7))
            book.curve(to: P(p.x + 3.6, top - 1.4), controlPoint1: P(p.x + 0.8, top - 1.7), controlPoint2: P(p.x + 2.0, top - 1.9))
            book.line(to: P(p.x + 4.0, top)); book.close()
            solid(book, .white, rgb(0.92, 0.92, 0.96), line: 0.35)
            line([P(p.x, top - 1.0), P(p.x, top)], 0.25, ink.withAlphaComponent(0.5))
            rgb(1.0, 0.95, 0.2, 0.7).setFill(); NSRect(x: p.x + 1.0, y: top - 1.2, width: 1.8, height: 0.35).fill()
            line([P(p.x + 5.4, top - 0.35), P(p.x + 8.2, top - 0.35)], 0.55, rgb(1.0, 0.86, 0.2))
            drawMug(P(p.maxX - 2.8, top), color: rgb(1.0, 0.45, 0.62))
            // her desk lamp, standing on the books: an arm up, the shade bent over the open book
            let bx = p.minX + 3.0, by = top - 3.9
            solid(oval(P(bx, by + 0.1), 1.7, 0.45), rgb(0.96, 0.94, 1.0), rgb(0.80, 0.78, 0.90), line: 0.3)
            let arm = [P(bx, by), P(bx - 0.6, by - 5.6), P(bx + 2.6, by - 7.6)]
            line(arm, 0.9, ink); line(arm, 0.5, rgb(0.96, 0.94, 1.0))
            solid(dot(arm[1], 0.45), rgb(0.80, 0.70, 1.0), line: 0.2)
            let sx = bx + 3.2, sy = by - 7.4
            let shade = NSBezierPath(); shade.move(to: P(sx - 1.4, sy - 1.4)); shade.line(to: P(sx + 0.8, sy - 1.0)); shade.line(to: P(sx + 2.4, sy + 1.6)); shade.line(to: P(sx - 2.0, sy + 1.2)); shade.close()
            solid(shade, rgb(0.80, 0.70, 1.0), rgb(0.62, 0.52, 0.90), line: 0.35)
            let lampOn = s.lighting(.loulou) != .off && s.light(of: room).night > 0.25
            (lampOn ? rgb(1.0, 0.95, 0.66) : rgb(0.95, 0.95, 0.95)).setFill(); oval(P(sx + 0.2, sy + 1.4), 1.6, 0.4).fill()
        }
    }

    /// A mug standing on a surface at `base` (its bottom middle).
    static func drawMug(_ base: CGPoint, color: NSColor) {
        let body = box(base.x - 1.2, base.y - 2.6, 2.4, 2.6, 0.5)
        let handle = NSBezierPath(); handle.appendArc(withCenter: P(base.x + 1.2, base.y - 1.4), radius: 0.75, startAngle: -90, endAngle: 90)
        handle.lineWidth = 0.9; ink.setStroke(); handle.stroke(); handle.lineWidth = 0.45; color.setStroke(); handle.stroke()
        solid(body, color, mix(color, ink, 0.2), line: 0.35)
        rgb(1, 1, 1, 0.8).setFill(); MascotArt.heartPath(center: P(base.x - 0.1, base.y - 1.3), size: 0.9).fill()
    }

    // MARK: Yasso's room

    static func drawVanity(_ p: PlacedPiece, on: Bool) {
        // the round mirror with its bulbs
        let c = P(p.x, F - 15.4)
        line([P(c.x, c.y + 4.4), P(c.x, F - 8.6)], 0.8, gold)
        solid(dot(c, 4.6), gold, goldDark, line: 0.4)
        vgrad(dot(c, 3.9), rgb(0.86, 0.94, 1.0), rgb(0.66, 0.78, 0.92))
        rgb(1, 1, 1, 0.6).setStroke(); let sh = NSBezierPath(); sh.move(to: P(c.x - 2.2, c.y + 0.4)); sh.line(to: P(c.x - 0.4, c.y - 2.2)); sh.lineWidth = 0.5; sh.stroke()
        for i in 0..<8 {
            let a = CGFloat(i) * .pi / 4
            solid(dot(P(c.x + cos(a) * 4.25, c.y + sin(a) * 4.25), 0.48), on ? rgb(1.0, 0.95, 0.70) : rgb(1, 0.98, 0.94), line: 0.18)
        }
        // the table, its drawers, bottles
        let r = NSRect(x: p.x - 6.4, y: F - 8.4, width: 12.8, height: 0.9)
        for lx in [r.minX + 0.6, r.maxX - 1.5] { solid(NSBezierPath(rect: NSRect(x: lx, y: r.maxY, width: 0.9, height: F - r.maxY)), rgb(0.95, 0.85, 0.88), line: 0.3) }
        solid(box(r.minX + 0.6, r.maxY, r.width - 1.2, 3.4, 0.3), rgb(1.0, 0.94, 0.95), rgb(0.96, 0.84, 0.88), line: 0.35)
        line([P(r.midX, r.maxY), P(r.midX, r.maxY + 3.4)], 0.3, rgb(0.85, 0.65, 0.72))
        for x in [r.midX - 2.6, r.midX + 2.6] { solid(dot(P(x, r.maxY + 1.7), 0.35), gold, goldDark, line: 0.12) }
        solid(NSBezierPath(rect: r), rgb(1.0, 0.96, 0.97), rgb(0.94, 0.84, 0.88), line: 0.35)
        solid(box(r.minX + 1.2, r.minY - 2.4, 1.6, 2.4, 0.5), rgb(1.0, 0.60, 0.76, 0.9), line: 0.3)
        solid(box(r.minX + 1.6, r.minY - 3.0, 0.8, 0.6, 0.2), gold, line: 0.2)
        solid(box(r.maxX - 3.4, r.minY - 2.0, 1.8, 2.0, 0.3), rgb(0.70, 0.90, 1.0, 0.9), line: 0.3)
        for (dx, c2) in [(0.0, rgb(0.9, 0.2, 0.3)), (0.7, rgb(0.6, 0.4, 0.9))] as [(CGFloat, NSColor)] {
            line([P(r.maxX - 2.9 + dx, r.minY - 2.0), P(r.maxX - 2.9 + dx, r.minY - 3.4)], 0.35, c2)
        }
    }

    static func drawSpeaker(_ p: PlacedPiece) {
        let r = NSRect(x: p.x - 2.0, y: F - 5.6, width: 4.0, height: 5.6)
        solid(box(r.minX, r.minY, r.width, r.height, 0.8), rgb(0.26, 0.24, 0.30), rgb(0.16, 0.14, 0.20), line: 0.4)
        solid(dot(P(p.x, r.minY + 3.6), 1.3), rgb(0.40, 0.38, 0.46), line: 0.3)
        rgb(0.12, 0.1, 0.15).setFill(); dot(P(p.x, r.minY + 3.6), 0.55).fill()
        solid(dot(P(p.x, r.minY + 1.2), 0.5), rgb(0.40, 0.38, 0.46), line: 0.2)
        rgb(1.0, 0.45, 0.70).setFill(); dot(P(p.x + 1.2, r.maxY - 0.8), 0.22).fill()
    }

    // MARK: Loulou's room

    /// "Mr. Bones": the anatomy skeleton on his stand.
    static func drawSkeleton(_ p: PlacedPiece) {
        let x = p.x
        let bone = rgb(0.98, 0.97, 0.92)
        // the stand
        line([P(x - 2.4, F), P(x, F - 1.0), P(x + 2.4, F)], 0.6, rgb(0.45, 0.45, 0.5))
        line([P(x, F - 1.0), P(x, F - 20.4)], 0.45, rgb(0.55, 0.55, 0.6))
        // legs, the pelvis, the spine, ribs, arms, the skull
        inked([P(x - 0.9, F - 9.6), P(x - 1.2, F - 5.2), P(x - 1.1, F - 1.6)], 0.5, bone)
        inked([P(x + 0.9, F - 9.6), P(x + 1.2, F - 5.2), P(x + 1.1, F - 1.6)], 0.5, bone)
        for sx in [CGFloat(-1), 1] { solid(oval(P(x + sx * 1.3, F - 1.3), 0.8, 0.35), bone, line: 0.25) }
        let pelvis = NSBezierPath(); pelvis.move(to: P(x - 2.0, F - 11.4)); pelvis.curve(to: P(x + 2.0, F - 11.4), controlPoint1: P(x - 0.8, F - 12.2), controlPoint2: P(x + 0.8, F - 12.2))
        pelvis.curve(to: P(x, F - 9.2), controlPoint1: P(x + 2.0, F - 10.2), controlPoint2: P(x + 0.8, F - 9.4))
        pelvis.curve(to: P(x - 2.0, F - 11.4), controlPoint1: P(x - 0.8, F - 9.4), controlPoint2: P(x - 2.0, F - 10.2))
        solid(pelvis, bone, line: 0.3)
        inked([P(x, F - 11.6), P(x, F - 18.2)], 0.45, bone)
        for (i, y) in [F - 17.0, F - 15.8, F - 14.6].enumerated() {
            let w: CGFloat = 2.3 - CGFloat(i) * 0.15
            let rib = NSBezierPath(); rib.move(to: P(x - w, y + 0.6)); rib.curve(to: P(x + w, y + 0.6), controlPoint1: P(x - w, y - 0.6), controlPoint2: P(x + w, y - 0.6))
            rib.lineWidth = 0.75; ink.setStroke(); rib.stroke(); rib.lineWidth = 0.38; bone.setStroke(); rib.stroke()
        }
        inked([P(x - 2.2, F - 17.6), P(x - 2.7, F - 14.0), P(x - 2.5, F - 10.6)], 0.4, bone)
        inked([P(x + 2.2, F - 17.6), P(x + 2.7, F - 14.0), P(x + 2.5, F - 10.6)], 0.4, bone)
        inked([P(x - 2.3, F - 17.9), P(x + 2.3, F - 17.9)], 0.4, bone)
        let skull = P(x, F - 19.8)
        solid(oval(skull, 1.75, 1.9), bone, rgb(0.90, 0.88, 0.82), line: 0.35)
        solid(box(skull.x - 0.9, skull.y + 1.2, 1.8, 0.9, 0.3), bone, line: 0.25)
        ink.setFill()
        dot(P(skull.x - 0.65, skull.y - 0.1), 0.42).fill(); dot(P(skull.x + 0.65, skull.y - 0.1), 0.42).fill()
        dot(P(skull.x, skull.y + 0.8), 0.18).fill()
        // a little scrub cap: he belongs to a doctor
        let cap = NSBezierPath(); cap.move(to: P(skull.x - 1.9, skull.y - 0.7)); cap.curve(to: P(skull.x + 1.9, skull.y - 0.7), controlPoint1: P(skull.x - 1.6, skull.y - 2.9), controlPoint2: P(skull.x + 1.6, skull.y - 2.9)); cap.close()
        solid(cap, rgb(1.0, 0.55, 0.72), rgb(0.92, 0.40, 0.60), line: 0.3)
    }

    // MARK: Plants and lamps

    static func drawPlant(_ p: PlacedPiece) {
        let pot = NSBezierPath(); pot.move(to: P(p.x - 2.9, F - 4.6)); pot.line(to: P(p.x + 2.9, F - 4.6)); pot.line(to: P(p.x + 2.2, F)); pot.line(to: P(p.x - 2.2, F)); pot.close()
        let leaves: [(CGFloat, CGFloat, CGFloat)] = [(-2.6, -9.0, -35), (2.8, -10.0, 30), (-0.6, -13.4, -8), (1.8, -14.6, 20), (-2.4, -12.8, -40), (0.4, -8.2, 5), (3.4, -12.8, 48)]
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        for (dx, dy, a) in leaves {
            line([P(p.x, F - 4.6), P(p.x + dx * 0.7, F + dy + 2.0)], 0.35, leafDark)
            g.saveGState(); g.translateBy(x: p.x + dx, y: F + dy); g.rotate(by: a * .pi / 180)
            solid(oval(.zero, 1.7, 2.7), leaf, leafDark, line: 0.35)
            line([P(0, -2.2), P(0, 2.2)], 0.22, leafDark)
            g.restoreGState()
        }
        solid(pot, terracotta, terracottaDark, line: 0.4)
        fill(NSRect(x: p.x - 3.1, y: F - 4.9, width: 6.2, height: 0.8), terracottaDark)
    }

    static func drawSmallPlant(_ p: PlacedPiece) {
        solid(box(p.x - 1.8, F - 3.2, 3.6, 3.2, 0.5), rgb(0.96, 0.96, 0.98), rgb(0.82, 0.84, 0.90), line: 0.35)
        for (dx, dy, rx) in [(-1.2, -4.0, 1.0), (1.2, -4.0, 1.0), (0, -5.2, 1.1), (0, -3.8, 1.2)] as [(CGFloat, CGFloat, CGFloat)] {
            solid(oval(P(p.x + dx, F + dy), rx, 1.2), rgb(0.50, 0.78, 0.56), rgb(0.30, 0.60, 0.42), line: 0.3)
        }
    }

    static func drawFloorLamp(_ p: PlacedPiece, on: Bool) {
        solid(oval(P(p.x, F - 0.4), 2.2, 0.5), goldDark, line: 0.3)
        line([P(p.x, F - 0.6), P(p.x, F - 19.0)], 0.9, ink); line([P(p.x, F - 0.6), P(p.x, F - 19.0)], 0.5, gold)
        let shade = NSBezierPath(); shade.move(to: P(p.x - 2.0, F - 21.8)); shade.line(to: P(p.x + 2.0, F - 21.8)); shade.line(to: P(p.x + 3.3, F - 18.6)); shade.line(to: P(p.x - 3.3, F - 18.6)); shade.close()
        solid(shade, on ? rgb(1.0, 0.95, 0.74) : rgb(0.98, 0.92, 0.80), on ? rgb(1.0, 0.80, 0.44) : rgb(0.90, 0.80, 0.66), line: 0.4)
    }

    // MARK: Ahmad's room

    static func drawRadiator(_ p: PlacedPiece) {
        let r = NSRect(x: p.x - 5.6, y: F - 7.6, width: 11.2, height: 5.8)
        for x in stride(from: r.minX, to: r.maxX - 0.5, by: 1.4) { solid(box(x, r.minY, 1.2, r.height, 0.55), .white, rgb(0.84, 0.86, 0.90), line: 0.3) }
        line([P(r.minX + 0.6, r.maxY), P(r.minX + 0.6, F)], 0.6, rgb(0.8, 0.8, 0.84))
        line([P(r.maxX - 0.6, r.maxY), P(r.maxX - 0.6, F)], 0.6, rgb(0.8, 0.8, 0.84))
    }

    static func drawDumbbell(_ c: CGPoint, scale s: CGFloat = 1, color: NSColor = rgb(0.22, 0.22, 0.26)) {
        line([P(c.x - 1.6 * s, c.y), P(c.x + 1.6 * s, c.y)], 0.6 * s, rgb(0.6, 0.6, 0.66))
        for sx in [CGFloat(-1), 1] { solid(box(c.x + sx * 1.6 * s - 0.8 * s, c.y - 1.0 * s, 1.6 * s, 2.0 * s, 0.4 * s), color, mix(color, .black, 0.3), line: 0.3) }
    }

    static func drawDumbbells(_ p: PlacedPiece) {
        drawDumbbell(P(p.x - 2.0, F - 1.0))
        drawDumbbell(P(p.x + 2.4, F - 1.0))
    }

    // MARK: The living room

    static let velvet = rgb(0.22, 0.58, 0.60), velvetDark = rgb(0.13, 0.42, 0.47)

    static func drawSofa(_ p: PlacedPiece) {
        let x0 = p.minX, x1 = p.maxX
        // the carved frame's crest, the back, its cushions
        let crest = NSBezierPath()
        crest.move(to: P(x0 + 3.0, F - 12.6)); crest.curve(to: P(x1 - 3.0, F - 12.6), controlPoint1: P(x0 + 12, F - 16.6), controlPoint2: P(x1 - 12, F - 16.6))
        crest.line(to: P(x1 - 3.0, F - 11.6)); crest.line(to: P(x0 + 3.0, F - 11.6)); crest.close()
        solid(crest, wood, woodDark, line: 0.4)
        solid(dot(P(p.x, F - 15.2), 0.7), gold, goldDark, line: 0.25)
        let back = box(x0 + 3.0, F - 13.0, p.width - 6.0, 9.4, 2.4)
        solid(back, velvet, velvetDark, line: 0.45)
        for i in 1..<3 {
            let sx = x0 + 3.0 + (p.width - 6.0) * CGFloat(i) / 3
            line([P(sx, F - 12.2), P(sx, F - 5.0)], 0.35, velvetDark)
        }
        rgb(1, 1, 1, 0.12).setFill(); NSRect(x: x0 + 4, y: F - 12.2, width: p.width - 8, height: 0.6).fill()
        // throw cushions by the arms
        for (cx, c) in [(x0 + 6.6, rgb(1.0, 0.84, 0.40)), (x1 - 6.6, rgb(0.98, 0.56, 0.48))] as [(CGFloat, NSColor)] {
            solid(box(cx - 2.2, F - 10.2, 4.4, 4.0, 1.2), c, mix(c, ink, 0.2), line: 0.35)
            gold.setFill(); for sx in [CGFloat(-1), 1] { dot(P(cx + sx * 2.3, F - 10.1), 0.3).fill() }
        }
        // the seat, the arms, the skirt with its gold fringe, little feet
        solid(box(x0 + 3.4, F - 4.9, p.width - 6.8, 2.6, 1.0), mix(velvet, .white, 0.08), velvetDark, line: 0.4)
        for (ax, flip) in [(x0, false), (x1 - 4.6, true)] {
            let arm = box(ax, F - 8.8, 4.6, 7.2, 1.8)
            solid(arm, velvet, velvetDark, line: 0.45)
            solid(oval(P(ax + 2.3, F - 8.6), 2.5, 1.2), mix(velvet, .white, 0.1), velvet, line: 0.4)
            solid(dot(P(ax + 2.3, F - 8.6), 0.5), gold, goldDark, line: 0.2)
            _ = flip
        }
        solid(NSBezierPath(rect: NSRect(x: x0 + 0.6, y: F - 2.4, width: p.width - 1.2, height: 1.4)), velvetDark, line: 0.35)
        line([P(x0 + 0.8, F - 1.05), P(x1 - 0.8, F - 1.05)], 0.35, gold)
        for fx in [x0 + 1.4, x1 - 2.4] { solid(box(fx, F - 1.0, 1.0, 1.0, 0.3), woodDark, line: 0.25) }
    }

    static func drawArmchair(_ p: PlacedPiece) {
        let x0 = p.minX, x1 = p.maxX
        let back = box(x0 + 2.0, F - 13.4, p.width - 4.0, 9.8, 3.0)
        solid(back, rgb(0.98, 0.78, 0.50), rgb(0.88, 0.62, 0.36), line: 0.45)
        rgb(1, 1, 1, 0.25).setStroke()
        let tuft = NSBezierPath(); for (dx, dy) in [(-2.2, -10.2), (2.2, -10.2), (0, -8.0)] as [(CGFloat, CGFloat)] { tuft.append(dot(P(p.x + dx, F + dy), 0.3)) }
        rgb(0.75, 0.50, 0.28).setFill(); tuft.fill()
        solid(box(x0 + 2.6, F - 4.9, p.width - 5.2, 2.6, 1.0), rgb(0.99, 0.82, 0.56), rgb(0.88, 0.64, 0.38), line: 0.4)
        for ax in [x0, x1 - 3.6] {
            solid(box(ax, F - 8.2, 3.6, 6.4, 1.6), rgb(0.98, 0.78, 0.50), rgb(0.86, 0.60, 0.34), line: 0.4)
        }
        for fx in [x0 + 1.0, x1 - 2.0] { solid(box(fx, F - 1.9, 1.0, 1.9, 0.3), woodDark, line: 0.25) }
    }

    /// The TV's screen (for the moving picture).
    static func tvScreen(_ p: PlacedPiece) -> NSRect { NSRect(x: p.x - 7.9, y: F - 16.7, width: 15.8, height: 8.8) }

    static func drawTVSet(_ p: PlacedPiece) {
        // the cabinet
        let cab = NSRect(x: p.minX, y: F - 6.2, width: p.width, height: 5.4)
        solid(box(cab.minX, cab.minY, cab.width, cab.height, 0.5), walnut, walnutDark, line: 0.45)
        for i in 0..<2 {
            let d = NSRect(x: cab.minX + 1.0 + CGFloat(i) * (cab.width / 2), y: cab.minY + 0.9, width: cab.width / 2 - 2.0, height: cab.height - 1.8)
            walnutDark.setStroke(); let q = box(d.minX, d.minY, d.width, d.height, 0.3); q.lineWidth = 0.35; q.stroke()
            solid(dot(P(i == 0 ? d.maxX - 0.8 : d.minX + 0.8, d.midY), 0.35), gold, goldDark, line: 0.12)
        }
        for fx in [cab.minX + 0.8, cab.maxX - 1.8] { solid(NSBezierPath(rect: NSRect(x: fx, y: cab.maxY, width: 1.0, height: F - cab.maxY)), walnutDark, line: 0.25) }
        // the TV on its stand
        solid(box(p.x - 2.6, cab.minY - 0.7, 5.2, 0.7, 0.3), rgb(0.2, 0.2, 0.24), line: 0.3)
        line([P(p.x, cab.minY - 0.6), P(p.x, cab.minY - 1.6)], 1.0, rgb(0.2, 0.2, 0.24))
        let scr = tvScreen(p)
        solid(box(scr.minX - 0.6, scr.minY - 0.6, scr.width + 1.2, scr.height + 1.2, 0.7), rgb(0.12, 0.12, 0.15), line: 0.45)
        vgrad(NSBezierPath(rect: scr), rgb(0.14, 0.15, 0.22), rgb(0.06, 0.06, 0.10))
        rgb(1, 1, 1, 0.08).setFill()
        let refl = NSBezierPath(); refl.move(to: P(scr.minX + 2, scr.minY)); refl.line(to: P(scr.minX + 6, scr.minY)); refl.line(to: P(scr.minX + 2.5, scr.maxY)); refl.line(to: P(scr.minX - 1.5, scr.maxY)); refl.close(); refl.fill()
        // a little vase of jasmine beside it
        solid(box(cab.maxX - 3.0, cab.minY - 2.2, 1.8, 2.2, 0.6), rgb(0.30, 0.50, 0.86), rgb(0.20, 0.36, 0.70), line: 0.3)
        for (dx, dy) in [(-0.6, -3.0), (0.5, -3.4), (0.0, -2.6)] as [(CGFloat, CGFloat)] { solid(dot(P(cab.maxX - 2.1 + dx, cab.minY + dy), 0.45), .white, line: 0.15) }
    }

    static func drawRug(_ p: PlacedPiece) {
        let r = NSRect(x: p.minX, y: floorBack + 0.5, width: p.width, height: floorFront - floorBack - 0.9)
        solid(NSBezierPath(rect: r), rgb(0.72, 0.18, 0.20), rgb(0.60, 0.12, 0.16), line: 0.3)
        fill(NSRect(x: r.minX + 0.6, y: r.minY + 0.35, width: r.width - 1.2, height: 0.35), rgb(0.22, 0.24, 0.52))
        fill(NSRect(x: r.minX + 0.6, y: r.maxY - 0.7, width: r.width - 1.2, height: 0.35), rgb(0.22, 0.24, 0.52))
        rgb(0.98, 0.86, 0.60).setFill()
        for x in stride(from: r.minX + 2.0, to: r.maxX - 1.5, by: 3.0) {
            let d = NSBezierPath(); d.move(to: P(x, r.midY - 0.5)); d.line(to: P(x + 0.6, r.midY)); d.line(to: P(x, r.midY + 0.5)); d.line(to: P(x - 0.6, r.midY)); d.close(); d.fill()
        }
        rgb(0.98, 0.94, 0.86).setFill()
        for y in stride(from: r.minY + 0.2, to: r.maxY, by: 0.5) { NSRect(x: r.minX - 0.6, y: y, width: 0.6, height: 0.2).fill(); NSRect(x: r.maxX, y: y, width: 0.6, height: 0.2).fill() }
    }

    // MARK: The dining room

    static func diningSeats(_ p: PlacedPiece) -> [CGFloat] { (0..<4).map { p.minX + p.width * (0.13 + 0.248 * CGFloat($0)) } }

    static func drawDiningTable(_ p: PlacedPiece, _ s: HouseState, _ layer: Layer) {
        let top = tableY - 0.8
        if layer == .back {
            // the chairs behind the table
            for x in diningSeats(p) {
                for sx in [CGFloat(-1), 1] { inked([P(x + sx * 3.1, F - 15.0), P(x + sx * 3.0, tableY)], 0.55, walnut) }
                let rail = NSBezierPath()
                rail.move(to: P(x - 3.7, F - 14.6)); rail.curve(to: P(x + 3.7, F - 14.6), controlPoint1: P(x - 1.8, F - 16.4), controlPoint2: P(x + 1.8, F - 16.4))
                rail.lineWidth = 1.5; ink.setStroke(); rail.stroke(); rail.lineWidth = 0.9; walnut.setStroke(); rail.stroke()
                let cane = box(x - 2.2, F - 14.2, 4.4, 4.8, 1.0)
                solid(cane, rgb(0.97, 0.90, 0.72), rgb(0.88, 0.76, 0.54), line: 0.3)
                rgb(0.70, 0.52, 0.30, 0.5).setFill()
                for yy in stride(from: F - 13.6, to: F - 9.6, by: 0.9) { for xx in stride(from: x - 1.6, to: x + 1.8, by: 0.9) { dot(P(xx, yy), 0.14).fill() } }
            }
            return
        }
        // legs, the table, the lace cloth
        for lx in [p.minX + 1.6, p.maxX - 2.8] {
            let leg = NSBezierPath(); leg.move(to: P(lx, top + 3.0)); leg.line(to: P(lx + 1.2, top + 3.0)); leg.line(to: P(lx + 0.9, F)); leg.line(to: P(lx + 0.3, F)); leg.close()
            solid(leg, walnut, walnutDark, line: 0.35)
            solid(oval(P(lx + 0.6, top + 5.4), 0.85, 0.6), walnut, walnutDark, line: 0.25)
        }
        solid(NSBezierPath(rect: NSRect(x: p.minX, y: top, width: p.width, height: 1.0)), walnut, walnutDark, line: 0.4)
        let cloth = NSBezierPath()
        cloth.move(to: P(p.minX + 1.0, top + 0.2)); cloth.line(to: P(p.maxX - 1.0, top + 0.2)); cloth.line(to: P(p.maxX - 1.0, top + 2.4))
        var x = p.maxX - 1.0
        while x > p.minX + 1.6 { cloth.appendArc(withCenter: P(x - 1.1, top + 2.4), radius: 1.1, startAngle: 0, endAngle: 180, clockwise: false); x -= 2.2 }
        cloth.line(to: P(p.minX + 1.0, top + 2.4)); cloth.close()
        solid(cloth, .white, rgb(0.92, 0.92, 0.96), line: 0.35)
        rgb(0.80, 0.82, 0.90).setFill()
        for x in stride(from: p.minX + 2.1, to: p.maxX - 1.2, by: 2.2) { dot(P(x, top + 2.2), 0.3).fill() }
        if s.lunchOnTable {
            // lunch: riz a djej in the middle, tabbouleh, hummus, bread, a plate at every seat
            for x in diningSeats(p) { solid(oval(P(x, top - 0.1), 2.6, 0.5), .white, rgb(0.88, 0.90, 0.96), line: 0.3) }
            if s.act(.mama) != .serve { FamilyArt.drawProp(.platter, at: P(p.x, top - 1.1), scale: k) }
            FamilyArt.drawProp(.bowl, at: P(p.x - 12.4, top - 1.0), scale: k * 0.95)
            FamilyArt.drawProp(.plate, at: P(p.x + 12.6, top - 0.7), scale: k * 0.9)
            for dx in [CGFloat(-5.8), 6.4] { FamilyArt.drawProp(.bread, at: P(p.x + dx, top - 0.6), scale: k) }
            solid(box(p.x + 18.6, top - 3.2, 1.6, 3.2, 0.5), rgb(0.80, 0.92, 1.0, 0.85), line: 0.3)
        } else {
            // flowers in a vase, a bowl of oranges
            solid(box(p.x - 1.2, top - 3.0, 2.4, 3.0, 0.8), rgb(0.30, 0.50, 0.86), rgb(0.20, 0.36, 0.70), line: 0.35)
            for (dx, dy, c) in [(-1.6, -4.4, rgb(0.95, 0.30, 0.36)), (0.0, -5.4, rgb(1.0, 0.86, 0.30)), (1.6, -4.4, rgb(0.95, 0.30, 0.36)), (-0.6, -3.6, rgb(1, 1, 1)), (0.8, -3.8, rgb(1, 1, 1))] as [(CGFloat, CGFloat, NSColor)] {
                solid(dot(P(p.x + dx, top + dy), 0.7), c, line: 0.2)
            }
            let bowlX = p.x + 11.0
            for (dx, dy) in [(-1.4, -1.4), (0.0, -1.9), (1.4, -1.4), (-0.7, -2.6), (0.7, -2.6)] as [(CGFloat, CGFloat)] {
                solid(dot(P(bowlX + dx, top + dy), 0.85), rgb(1.0, 0.62, 0.18), rgb(0.92, 0.48, 0.10), line: 0.25)
            }
            solid(oval(P(bowlX, top - 0.6), 2.8, 0.75), rgb(0.96, 0.94, 0.90), line: 0.3)
        }
    }

    // MARK: The kitchen

    static func drawUpperCabinet(_ x0: CGFloat, _ w: CGFloat) {
        let r = NSRect(x: x0, y: ceiling + 0.6, width: w, height: 6.6)
        solid(box(r.minX, r.minY, r.width, r.height, 0.4), rgb(0.62, 0.84, 0.80), rgb(0.50, 0.72, 0.70), line: 0.4)
        let n = max(1, Int((w / 6).rounded()))
        for i in 0..<n {
            let d = NSRect(x: r.minX + CGFloat(i) * w / CGFloat(n) + 0.6, y: r.minY + 0.6, width: w / CGFloat(n) - 1.2, height: r.height - 1.2)
            rgb(0.40, 0.60, 0.58).setStroke(); let q = box(d.minX, d.minY, d.width, d.height, 0.3); q.lineWidth = 0.3; q.stroke()
            solid(box(d.midX - 0.6, d.maxY - 1.0, 1.2, 0.4, 0.2), gold, line: 0.1)
        }
    }

    static func drawLowerCabinet(_ x0: CGFloat, _ w: CGFloat) {
        let r = NSRect(x: x0, y: F - 9.0, width: w, height: 8.4)
        solid(NSBezierPath(rect: r), rgb(0.62, 0.84, 0.80), rgb(0.50, 0.72, 0.70), line: 0.4)
        let n = max(1, Int((w / 6.5).rounded()))
        for i in 0..<n {
            let d = NSRect(x: r.minX + CGFloat(i) * w / CGFloat(n) + 0.6, y: r.minY + 0.8, width: w / CGFloat(n) - 1.2, height: r.height - 1.6)
            rgb(0.40, 0.60, 0.58).setStroke(); let q = box(d.minX, d.minY, d.width, d.height, 0.3); q.lineWidth = 0.3; q.stroke()
            solid(dot(P(i % 2 == 0 ? d.maxX - 0.9 : d.minX + 0.9, d.minY + 1.4), 0.32), gold, goldDark, line: 0.12)
        }
        fill(NSRect(x: r.minX, y: r.maxY, width: r.width, height: F - r.maxY), rgb(0.20, 0.20, 0.24))
        // the marble top
        solid(box(x0 - 0.5, F - 10.0, w + 1.0, 1.0, 0.25), marble, marbleDark, line: 0.35)
    }

    static func drawCounter(_ p: PlacedPiece) {
        drawUpperCabinet(p.minX + 0.6, p.width - 1.2)
        drawLowerCabinet(p.minX, p.width)
        let top = F - 10.0
        if p.piece.id == 0 {
            // the board with parsley and tomatoes, olive oil, za'atar
            solid(box(p.x - 3.4, top - 0.7, 6.8, 0.7, 0.3), rgb(0.86, 0.66, 0.42), line: 0.3)
            for (dx, dy) in [(-1.8, -1.3), (-0.8, -1.7), (0.2, -1.4), (-1.2, -1.0)] as [(CGFloat, CGFloat)] {
                solid(dot(P(p.x + dx, top + dy), 0.75), rgb(0.30, 0.70, 0.30), rgb(0.20, 0.55, 0.22), line: 0.2)
            }
            for dx in [CGFloat(1.6), 2.6] { solid(dot(P(p.x + dx, top - 1.3), 0.6), rgb(0.94, 0.22, 0.20), line: 0.2) }
            solid(box(p.minX + 1.4, top - 4.4, 1.6, 4.4, 0.5), rgb(0.50, 0.66, 0.20, 0.9), line: 0.3)
            solid(box(p.minX + 1.8, top - 5.2, 0.8, 0.9, 0.2), rgb(0.86, 0.70, 0.30), line: 0.2)
            solid(box(p.maxX - 4.0, top - 2.6, 2.2, 2.6, 0.4), rgb(0.96, 0.96, 0.92, 0.9), line: 0.3)
            fill(NSRect(x: p.maxX - 3.8, y: top - 1.8, width: 1.8, height: 1.6), rgb(0.56, 0.52, 0.22))
            solid(box(p.maxX - 4.2, top - 3.0, 2.6, 0.6, 0.2), rgb(0.85, 0.2, 0.2), line: 0.2)
        } else {
            // lemons, the bread basket, the kettle
            solid(oval(P(p.minX + 4.4, top - 0.6), 2.8, 0.8), rgb(0.96, 0.94, 0.88), line: 0.3)
            for (dx, dy) in [(-1.3, -1.3), (0.2, -1.6), (1.4, -1.2), (-0.5, -2.2)] as [(CGFloat, CGFloat)] {
                solid(oval(P(p.minX + 4.4 + dx, top + dy), 0.9, 0.7), rgb(1.0, 0.90, 0.24), rgb(0.94, 0.78, 0.10), line: 0.2)
            }
            let basket = NSBezierPath(); basket.move(to: P(p.x - 1.6, top - 2.4)); basket.line(to: P(p.x + 3.6, top - 2.4)); basket.line(to: P(p.x + 3.0, top)); basket.line(to: P(p.x - 1.0, top)); basket.close()
            solid(basket, rgb(0.86, 0.66, 0.38), rgb(0.70, 0.50, 0.26), line: 0.3)
            solid(oval(P(p.x + 1.0, top - 2.6), 2.4, 0.7), rgb(0.98, 0.88, 0.66), line: 0.3)
            let kx = p.maxX - 4.0
            solid(box(kx - 1.8, top - 3.6, 3.6, 3.6, 1.4), rgb(0.92, 0.30, 0.30), rgb(0.76, 0.18, 0.20), line: 0.35)
            line([P(kx - 1.2, top - 3.8), P(kx, top - 5.0), P(kx + 1.2, top - 3.8)], 0.4, ink)
            line([P(kx + 1.8, top - 2.4), P(kx + 3.0, top - 3.4)], 0.6, rgb(0.76, 0.18, 0.20))
        }
    }

    /// Where the pot on the stove is (its lid's middle) and the coffee pot's.
    static func potPoint(_ p: PlacedPiece) -> CGPoint { P(p.x + 2.4, F - 10.0 - 4.6) }
    static func rakwehPoint(_ p: PlacedPiece) -> CGPoint { P(p.x - 3.4, F - 10.0 - 2.4) }

    static func drawStove(_ p: PlacedPiece) {
        // the hood
        let hood = NSBezierPath(); hood.move(to: P(p.x - 2.2, ceiling)); hood.line(to: P(p.x + 2.2, ceiling)); hood.line(to: P(p.x + 2.2, 5.2)); hood.line(to: P(p.x + 6.4, 8.0))
        hood.line(to: P(p.x - 6.4, 8.0)); hood.line(to: P(p.x - 2.2, 5.2)); hood.close()
        solid(hood, rgb(0.86, 0.88, 0.92), rgb(0.68, 0.70, 0.76), line: 0.4)
        fill(NSRect(x: p.x - 5.6, y: 7.4, width: 11.2, height: 0.35), rgb(0.4, 0.4, 0.46))
        // the oven
        let r = NSRect(x: p.minX, y: F - 9.6, width: p.width, height: 9.0)
        solid(NSBezierPath(rect: r), rgb(0.90, 0.91, 0.94), rgb(0.72, 0.74, 0.80), line: 0.4)
        solid(box(r.minX + 1.4, r.minY + 2.8, r.width - 2.8, 4.8, 0.5), rgb(0.18, 0.16, 0.22), rgb(0.10, 0.08, 0.12), line: 0.35)
        fill(NSRect(x: r.minX + 2.0, y: r.minY + 3.3, width: 2.4, height: 0.4), rgb(1, 1, 1, 0.2))
        line([P(r.minX + 2.4, r.minY + 2.0), P(r.maxX - 2.4, r.minY + 2.0)], 0.55, rgb(0.55, 0.56, 0.62))
        for i in 0..<4 { solid(dot(P(r.minX + 2.2 + CGFloat(i) * 3.2, r.minY + 0.9), 0.5), rgb(0.25, 0.25, 0.3), line: 0.15) }
        fill(NSRect(x: r.minX, y: r.maxY, width: r.width, height: F - r.maxY), rgb(0.20, 0.20, 0.24))
        let top = F - 10.0
        solid(box(p.minX - 0.4, top, p.width + 0.8, 0.8, 0.2), rgb(0.12, 0.12, 0.15), line: 0.3)
        // a big red pot with its lid, and the brass rakweh for the coffee
        let pot = potPoint(p)
        solid(box(pot.x - 3.2, pot.y + 0.4, 6.4, 4.2, 1.2), rgb(0.88, 0.22, 0.20), rgb(0.70, 0.12, 0.14), line: 0.4)
        for sx in [CGFloat(-1), 1] { line([P(pot.x + sx * 3.2, pot.y + 1.4), P(pot.x + sx * 4.1, pot.y + 1.4)], 0.6, ink) }
        let lid = NSBezierPath(); lid.move(to: P(pot.x - 3.4, pot.y + 0.6)); lid.curve(to: P(pot.x + 3.4, pot.y + 0.6), controlPoint1: P(pot.x - 2.4, pot.y - 1.0), controlPoint2: P(pot.x + 2.4, pot.y - 1.0)); lid.close()
        solid(lid, rgb(0.92, 0.30, 0.28), rgb(0.76, 0.18, 0.18), line: 0.35)
        solid(dot(P(pot.x, pot.y - 0.5), 0.45), rgb(0.2, 0.2, 0.24), line: 0.15)
        let rk = rakwehPoint(p)
        let rak = NSBezierPath(); rak.move(to: P(rk.x - 1.0, rk.y - 0.4)); rak.line(to: P(rk.x + 1.0, rk.y - 0.4)); rak.line(to: P(rk.x + 1.4, rk.y + 2.4)); rak.line(to: P(rk.x - 1.4, rk.y + 2.4)); rak.close()
        solid(rak, gold, goldDark, line: 0.35)
        line([P(rk.x - 1.2, rk.y + 0.4), P(rk.x - 4.0, rk.y - 0.4)], 0.6, goldDark)
    }

    static func drawSink(_ p: PlacedPiece) {
        drawLowerCabinet(p.minX, p.width)
        let top = F - 10.0
        fill(NSRect(x: p.x - 4.4, y: top, width: 8.8, height: 0.5), rgb(0.55, 0.58, 0.66))
        // the tap
        let tap = NSBezierPath(); tap.move(to: P(p.x + 0.6, top)); tap.line(to: P(p.x + 0.6, top - 3.2)); tap.curve(to: P(p.x - 2.0, top - 2.8), controlPoint1: P(p.x + 0.6, top - 4.6), controlPoint2: P(p.x - 2.0, top - 4.4))
        tap.lineWidth = 1.0; ink.setStroke(); tap.stroke(); tap.lineWidth = 0.6; rgb(0.85, 0.87, 0.92).setStroke(); tap.stroke()
        // the dish rack
        for i in 0..<3 { solid(oval(P(p.maxX - 4.4 + CGFloat(i) * 1.1, top - 1.8), 0.5, 1.8), .white, rgb(0.88, 0.90, 0.96), line: 0.25) }
        line([P(p.maxX - 5.6, top - 0.3), P(p.maxX - 1.0, top - 0.3)], 0.4, rgb(0.6, 0.62, 0.7))
        solid(box(p.minX + 1.2, top - 2.8, 1.2, 2.8, 0.4), rgb(0.40, 0.80, 0.50, 0.9), line: 0.25)
    }

    static func drawFridge(_ p: PlacedPiece) {
        let r = NSRect(x: p.x - 6.2, y: F - 23.4, width: 12.4, height: 22.8)
        solid(box(r.minX, r.minY, r.width, r.height, 2.0), cream, creamDark, line: 0.45)
        line([P(r.minX + 0.4, r.minY + 7.0), P(r.maxX - 0.4, r.minY + 7.0)], 0.35, creamDark)
        for (y0, y1) in [(r.minY + 2.0, r.minY + 5.4), (r.minY + 8.6, r.minY + 14.6)] as [(CGFloat, CGFloat)] {
            line([P(r.maxX - 1.6, y0), P(r.maxX - 1.6, y1)], 0.9, ink); line([P(r.maxX - 1.6, y0), P(r.maxX - 1.6, y1)], 0.55, rgb(0.86, 0.88, 0.92))
        }
        // magnets, a crayon drawing of the family's house, a photo
        let mags: [(CGFloat, CGFloat, NSColor)] = [(2.0, 3.0, rgb(0.95, 0.3, 0.35)), (5.0, 2.4, rgb(0.3, 0.6, 0.95)), (3.4, 9.6, rgb(1, 0.85, 0.3)), (7.6, 16.4, rgb(0.4, 0.8, 0.5))]
        for (dx, dy, c) in mags { solid(dot(P(r.minX + dx, r.minY + dy), 0.45), c, line: 0.15) }
        let paper = NSRect(x: r.minX + 1.6, y: r.minY + 10.2, width: 5.0, height: 4.2)
        solid(NSBezierPath(rect: paper), .white, line: 0.25)
        line([P(paper.minX + 1.0, paper.maxY - 0.8), P(paper.minX + 1.0, paper.minY + 2.2), P(paper.midX, paper.minY + 0.9), P(paper.maxX - 1.0, paper.minY + 2.2), P(paper.maxX - 1.0, paper.maxY - 0.8)], 0.3, rgb(0.9, 0.3, 0.3))
        rgb(1, 0.85, 0.2).setFill(); dot(P(paper.maxX - 0.9, paper.minY + 0.8), 0.45).fill()
        solid(NSBezierPath(rect: NSRect(x: r.minX + 3.0, y: r.minY + 16.0, width: 3.4, height: 3.0)), rgb(0.70, 0.85, 1.0), line: 0.2)
        fill(NSRect(x: r.minX + 2.0, y: r.maxY - 1.4, width: r.width - 4.0, height: 0.6), rgb(0.5, 0.5, 0.56))
    }

    // MARK: The balcony

    /// A straw chair (the kind every Lebanese balcony has).
    static func drawBalconyChair(_ p: PlacedPiece, _ n: CGFloat) {
        let w = night(rgb(0.70, 0.46, 0.28), n * 0.5), wd = night(rgb(0.52, 0.32, 0.18), n * 0.5)
        let seat = seatY
        for sx in [CGFloat(-1), 1] {
            solid(NSBezierPath(rect: NSRect(x: p.x + sx * 3.6 - 0.45, y: F - 13.6, width: 0.9, height: 13.6)), w, wd, line: 0.3)
            solid(NSBezierPath(rect: NSRect(x: p.x + sx * 2.8 - 0.4, y: seat, width: 0.8, height: F - seat)), w, wd, line: 0.3)
        }
        for y in [F - 13.0, F - 10.8, F - 8.6] {
            let rung = NSBezierPath(); rung.move(to: P(p.x - 3.6, y)); rung.curve(to: P(p.x + 3.6, y), controlPoint1: P(p.x - 1.4, y - 0.7), controlPoint2: P(p.x + 1.4, y - 0.7))
            rung.lineWidth = 1.2; ink.setStroke(); rung.stroke(); rung.lineWidth = 0.7; w.setStroke(); rung.stroke()
        }
        let straw = NSRect(x: p.x - 4.0, y: seat - 0.6, width: 8.0, height: 1.4)
        solid(NSBezierPath(rect: straw), night(rgb(0.98, 0.86, 0.56), n * 0.5), night(rgb(0.86, 0.70, 0.40), n * 0.5), line: 0.35)
        night(rgb(0.70, 0.54, 0.28), n * 0.5).setFill()
        for x in stride(from: straw.minX + 0.5, to: straw.maxX, by: 1.0) { NSRect(x: x, y: straw.minY + 0.2, width: 0.3, height: straw.height - 0.4).fill() }
        line([P(p.x - 2.8, F - 2.0), P(p.x + 2.8, F - 2.0)], 0.45, w)
    }

    /// The little table between the chairs, the coffee tray on it when there is coffee.
    static func drawBalconyTable(_ p: PlacedPiece, _ s: HouseState, _ n: CGFloat) {
        let top = tableY - 0.4
        line([P(p.x, top), P(p.x, F - 0.6)], 0.9, ink); line([P(p.x, top), P(p.x, F - 0.6)], 0.5, night(rgb(0.36, 0.30, 0.34), n * 0.5))
        line([P(p.x - 2.6, F), P(p.x, F - 1.2), P(p.x + 2.6, F)], 0.6, night(rgb(0.36, 0.30, 0.34), n * 0.5))
        solid(oval(P(p.x, top), 4.4, 0.9), night(marble, n * 0.5), night(marbleDark, n * 0.5), line: 0.4)
        let coffee = FamilyMember.allCases.contains { s.act($0) == .coffee }
        if coffee { FamilyArt.drawProp(.tray, at: P(p.x, top - 0.8), scale: k * 0.85) }
        else {
            solid(box(p.x - 1.0, top - 2.4, 2.0, 2.0, 0.4), night(terracotta, n * 0.5), line: 0.25)
            for (dx, dy) in [(-0.6, -3.0), (0.6, -3.2), (0, -3.8)] as [(CGFloat, CGFloat)] { night(leaf, n * 0.5).setFill(); dot(P(p.x + dx, top + dy), 0.6).fill() }
        }
    }

    /// Geraniums, basil and a jasmine climbing up a little trellis.
    static func drawFlowerPots(_ p: PlacedPiece, _ n: CGFloat) {
        // the jasmine's trellis at the back
        let tx = p.maxX - 3.4
        for dx in [CGFloat(-1.6), 0, 1.6] { line([P(tx + dx, F - 4.0), P(tx + dx, F - 18.0)], 0.35, night(rgb(0.70, 0.52, 0.32), n * 0.5)) }
        for y in stride(from: F - 17.0, to: F - 4, by: 3.0) { line([P(tx - 2.0, y), P(tx + 2.0, y)], 0.35, night(rgb(0.70, 0.52, 0.32), n * 0.5)) }
        night(leaf, n * 0.5).setFill()
        for i in 0..<9 { oval(P(tx - 1.8 + noise(i, 61) * 3.6, F - 6.0 - CGFloat(i) * 1.4), 0.9, 0.6).fill() }
        night(.white, n * 0.4).setFill()
        for i in 0..<8 { dot(P(tx - 1.8 + noise(i, 62) * 3.6, F - 6.6 - CGFloat(i) * 1.5), 0.38).fill() }
        solid(box(tx - 2.6, F - 4.2, 5.2, 4.2, 0.4), night(terracotta, n * 0.5), night(terracottaDark, n * 0.5), line: 0.35)
        // the geraniums
        let gx = p.minX + 3.4
        night(leaf, n * 0.5).setFill()
        for (dx, dy) in [(-2.2, -6.0), (2.0, -6.2), (0.0, -7.4), (-1.0, -5.2), (1.2, -5.0)] as [(CGFloat, CGFloat)] { oval(P(gx + dx, F + dy), 1.4, 1.1).fill() }
        for (dx, dy) in [(-1.6, -8.2), (1.0, -8.8), (2.4, -7.4), (-0.4, -9.4)] as [(CGFloat, CGFloat)] {
            solid(dot(P(gx + dx, F + dy), 1.0), night(rgb(0.95, 0.20, 0.30), n * 0.5), line: 0.25)
            night(rgb(1, 0.6, 0.65), n * 0.5).setFill(); dot(P(gx + dx - 0.3, F + dy - 0.3), 0.3).fill()
        }
        let pot = NSBezierPath(); pot.move(to: P(gx - 3.0, F - 4.6)); pot.line(to: P(gx + 3.0, F - 4.6)); pot.line(to: P(gx + 2.3, F)); pot.line(to: P(gx - 2.3, F)); pot.close()
        solid(pot, night(terracotta, n * 0.5), night(terracottaDark, n * 0.5), line: 0.35)
        // the basil
        let bx = p.x + 1.0
        for (dx, dy) in [(-1.0, -3.6), (0.0, -4.4), (1.0, -3.6), (-0.4, -3.0), (0.6, -2.9)] as [(CGFloat, CGFloat)] {
            night(rgb(0.42, 0.80, 0.36), n * 0.5).setFill(); oval(P(bx + dx, F + dy), 0.9, 0.7).fill()
        }
        solid(box(bx - 1.8, F - 2.6, 3.6, 2.6, 0.4), night(rgb(0.30, 0.50, 0.86), n * 0.5), line: 0.3)
    }

    static func drawLemonTree(_ p: PlacedPiece, _ n: CGFloat) {
        line([P(p.x, F - 4.6), P(p.x - 0.3, F - 11.0)], 1.0, ink); line([P(p.x, F - 4.6), P(p.x - 0.3, F - 11.0)], 0.6, night(rgb(0.50, 0.34, 0.22), n * 0.5))
        for (dx, dy, r) in [(-2.4, -13.0, 3.0), (2.2, -13.4, 3.0), (0.0, -15.6, 3.2), (0.2, -12.0, 2.8)] as [(CGFloat, CGFloat, CGFloat)] {
            solid(dot(P(p.x + dx, F + dy), r), night(rgb(0.30, 0.62, 0.30), n * 0.5), night(rgb(0.18, 0.46, 0.24), n * 0.5), line: 0.35)
        }
        for (dx, dy) in [(-2.6, -12.0), (1.6, -11.4), (2.8, -14.6), (-0.8, -16.2), (-3.6, -14.4), (0.6, -13.6)] as [(CGFloat, CGFloat)] {
            solid(oval(P(p.x + dx, F + dy), 0.75, 0.6), night(rgb(1.0, 0.90, 0.22), n * 0.5), line: 0.2)
        }
        let pot = box(p.x - 3.0, F - 5.0, 6.0, 5.0, 0.8)
        solid(pot, night(rgb(0.24, 0.46, 0.82), n * 0.5), night(rgb(0.16, 0.32, 0.66), n * 0.5), line: 0.4)
        night(.white, n * 0.5).withAlphaComponent(0.7).setFill()
        for dx in [CGFloat(-1.6), 0, 1.6] { dot(P(p.x + dx, F - 2.6), 0.4).fill() }
    }

    /// The drying rack: Baba's light blue shirt, a striped towel, socks.
    static func drawLaundry(_ p: PlacedPiece, _ n: CGFloat) {
        let x0 = p.minX + 0.6, x1 = p.maxX - 0.6
        line([P(x0, F), P(x1, F - 12.0)], 0.5, night(rgb(0.80, 0.82, 0.86), n * 0.5))
        line([P(x1, F), P(x0, F - 12.0)], 0.5, night(rgb(0.80, 0.82, 0.86), n * 0.5))
        for y in [F - 12.0, F - 9.4] { line([P(x0, y), P(x1, y)], 0.35, night(rgb(0.86, 0.88, 0.92), n * 0.5)) }
        // the shirt
        let sx = x0 + 3.6, sy = F - 12.0
        let shirt = NSBezierPath(); shirt.move(to: P(sx - 3.0, sy)); shirt.line(to: P(sx + 3.0, sy)); shirt.line(to: P(sx + 3.4, sy + 2.2)); shirt.line(to: P(sx + 2.2, sy + 2.4))
        shirt.line(to: P(sx + 2.2, sy + 6.6)); shirt.line(to: P(sx - 2.2, sy + 6.6)); shirt.line(to: P(sx - 2.2, sy + 2.4)); shirt.line(to: P(sx - 3.4, sy + 2.2)); shirt.close()
        solid(shirt, night(rgb(0.60, 0.78, 0.98), n * 0.5), night(rgb(0.46, 0.64, 0.88), n * 0.5), line: 0.35)
        // the towel
        let tw = NSRect(x: x1 - 5.0, y: F - 9.4, width: 4.0, height: 5.4)
        solid(NSBezierPath(rect: tw), night(rgb(1.0, 0.70, 0.78), n * 0.5), line: 0.35)
        night(.white, n * 0.5).setFill(); NSRect(x: tw.minX, y: tw.minY + 3.4, width: tw.width, height: 0.7).fill()
        for (dx, c) in [(0.0, rgb(1, 0.85, 0.3)), (1.3, rgb(0.5, 0.8, 0.6))] as [(CGFloat, NSColor)] {
            solid(box(x0 + 7.4 + dx, F - 9.4, 0.9, 2.4, 0.3), night(c, n * 0.5), line: 0.2)
        }
        for cx in [sx - 1.6, sx + 1.6, tw.midX] { solid(NSBezierPath(rect: NSRect(x: cx - 0.25, y: (cx == tw.midX ? F - 9.8 : sy - 0.4), width: 0.5, height: 0.8)), night(rgb(1, 0.5, 0.6), n * 0.5), line: 0.12) }
    }

    /// Baba's own corner: a raised wooden box, tomatoes staked up, a row of mint along the front.
    static func drawGardenBed(_ p: PlacedPiece, _ n: CGFloat) {
        let crate = box(p.minX, F - 4.6, p.width, 4.6, 0.6)
        solid(crate, night(wood, n * 0.5), night(woodDark, n * 0.5), line: 0.4)
        night(rgb(0.30, 0.22, 0.15), n * 0.5).setFill()
        NSRect(x: p.minX + 0.6, y: F - 4.1, width: p.width - 1.2, height: 1.3).fill()
        // two tomato stakes
        for dx in [CGFloat(-2.6), 2.4] {
            let sx = p.x + dx
            line([P(sx, F - 4.0), P(sx, F - 10.6)], 0.35, night(rgb(0.62, 0.46, 0.28), n * 0.5))
            night(leaf, n * 0.5).setFill()
            for i in 0..<4 { oval(P(sx + noise(i, 71) * 1.4 - 0.5, F - 5.4 - CGFloat(i) * 1.4), 0.85, 0.65).fill() }
            night(rgb(0.90, 0.24, 0.18), n * 0.5).setFill()
            for (ddx, ddy) in [(0.3, -6.0), (-0.4, -8.0)] as [(CGFloat, CGFloat)] { dot(P(sx + ddx, F + ddy), 0.4).fill() }
        }
        // mint along the front edge
        night(rgb(0.38, 0.70, 0.34), n * 0.5).setFill()
        for i in 0..<4 { oval(P(p.minX + 1.8 + CGFloat(i) * (p.width - 3.6) / 3, F - 4.6 - noise(i, 72) * 0.7), 0.65, 0.5).fill() }
    }

    // MARK: The garden (beyond the balcony)

    /// A second raised bed: rows of lettuce and basil, green and leafy - no stakes, no trees.
    static func drawHerbBed(_ p: PlacedPiece, _ n: CGFloat) {
        let crate = box(p.minX, F - 4.6, p.width, 4.6, 0.6)
        solid(crate, night(wood, n * 0.5), night(woodDark, n * 0.5), line: 0.4)
        night(rgb(0.30, 0.22, 0.15), n * 0.5).setFill()
        NSRect(x: p.minX + 0.6, y: F - 4.1, width: p.width - 1.2, height: 1.3).fill()
        for i in 0..<4 {
            let x = p.minX + 2.2 + CGFloat(i) * (p.width - 4.4) / 3
            night(rgb(0.56, 0.80, 0.40), n * 0.5).setFill()
            for (ddx, ddy) in [(-0.6, -5.4), (0.6, -5.6), (0.0, -6.4), (-0.3, -4.8)] as [(CGFloat, CGFloat)] {
                oval(P(x + ddx + noise(i, 73) * 0.3, F + ddy), 0.6, 0.5).fill()
            }
            night(rgb(0.24, 0.46, 0.24), n * 0.5).setFill()
            oval(P(x, F - 4.2 - noise(i, 74) * 0.5), 0.55, 0.42).fill()
        }
    }

    /// A trellis of crossed laths against the back, beans climbing it - height without a tree.
    static func drawTrellis(_ p: PlacedPiece, _ n: CGFloat) {
        let wd = night(rgb(0.62, 0.44, 0.28), n * 0.5)
        for dx in [CGFloat(-1), 1] { line([P(p.x + dx * (p.width / 2 - 0.6), F - 0.4), P(p.x + dx * (p.width / 2 - 0.6), F - 17.0)], 0.55, wd) }
        var up = true
        for y in stride(from: F - 2.2, to: F - 16.6, by: 2.6) {
            line([P(p.minX + 0.6, y), P(p.maxX - 0.6, y - (up ? 2.2 : -2.2))], 0.3, wd)
            up.toggle()
        }
        night(leaf, n * 0.5).setFill()
        for i in 0..<6 { oval(P(p.minX + 1.0 + noise(i, 75) * (p.width - 2.0), F - 2.0 - CGFloat(i) * 2.4), 1.1, 0.8).fill() }
        night(rgb(0.32, 0.56, 0.24), n * 0.5).setFill()
        for (dx, dy) in [(1.2, -6.0), (-1.6, -10.0), (0.6, -14.0)] as [(CGFloat, CGFloat)] { oval(P(p.x + dx, F + dy), 0.4, 1.3).fill() }
    }

    /// A wheelbarrow, half full of soil, parked by the beds.
    static func drawWheelbarrow(_ p: PlacedPiece, _ n: CGFloat) {
        let metal = night(rgb(0.62, 0.66, 0.70), n * 0.5), metalDark = night(rgb(0.42, 0.46, 0.50), n * 0.5)
        let tray = NSBezierPath()
        tray.move(to: P(p.minX, F - 3.0)); tray.line(to: P(p.maxX, F - 3.0))
        tray.line(to: P(p.maxX - 1.2, F - 6.2)); tray.line(to: P(p.minX + 1.2, F - 6.2)); tray.close()
        solid(tray, metal, metalDark, line: 0.4)
        night(rgb(0.36, 0.25, 0.16), n * 0.5).setFill(); oval(P(p.x, F - 6.0), p.width / 2 - 1.4, 1.1).fill()
        solid(dot(P(p.minX - 0.4, F - 1.4), 1.5), night(rgb(0.18, 0.17, 0.20), n * 0.5), line: 0.3)
        night(rgb(0.52, 0.52, 0.56), n * 0.5).setFill(); dot(P(p.minX - 0.4, F - 1.4), 0.5).fill()
        for dx in [CGFloat(0.8), p.width - 0.8] { line([P(p.minX + dx, F - 3.4), P(p.minX + dx, F - 0.6)], 0.45, metalDark) }
        for dy in [CGFloat(-0.8), 0.8] { line([P(p.maxX - 1.0, F - 5.6 + dy), P(p.maxX + 2.2, F - 1.0 + dy * 0.6)], 0.4, night(wood, n * 0.5)) }
    }

    /// A waist-high potting bench: stacked terracotta pots, a lower shelf, a trowel lying on top.
    static func drawPottingBench(_ p: PlacedPiece, _ n: CGFloat) {
        let wd = night(wood, n * 0.5), wdd = night(woodDark, n * 0.5)
        let top = F - 9.0
        solid(box(p.minX, top, p.width, 1.2, 0.2), wd, wdd, line: 0.35)
        for dx in [CGFloat(1.0), p.width - 1.0] { line([P(p.minX + dx, top + 1.2), P(p.minX + dx, F - 0.4)], 0.6, wdd) }
        solid(box(p.minX + 0.6, F - 3.4, p.width - 1.2, 0.8, 0.15), wd, wdd, line: 0.3)
        for (dx, rr) in [(2.2, 1.3), (5.2, 1.0), (7.6, 0.8)] as [(CGFloat, CGFloat)] {
            solid(box(p.minX + dx - rr, top - rr * 1.7, rr * 2, rr * 1.7, 0.3), night(terracotta, n * 0.5), night(terracottaDark, n * 0.5), line: 0.3)
        }
        solid(box(p.minX + p.width - 5.0, F - 3.4 - 1.6, 2.6, 1.6, 0.3), night(terracotta, n * 0.5), night(terracottaDark, n * 0.5), line: 0.25)
        // the trowel, lying across the bench top
        let tro = P(p.minX + p.width - 2.6, top - 0.5)
        line([P(tro.x - 2.6, tro.y + 0.6), P(tro.x, tro.y)], 0.4, night(rgb(0.60, 0.42, 0.26), n * 0.5))
        night(rgb(0.78, 0.80, 0.84), n * 0.5).setFill()
        let blade = NSBezierPath(); blade.move(to: P(tro.x, tro.y - 0.4)); blade.line(to: P(tro.x + 1.6, tro.y - 0.1)); blade.line(to: P(tro.x + 0.8, tro.y + 1.0)); blade.close()
        blade.fill()
    }

    /// A watering can standing by the beds, ready to use.
    static func drawStandingWateringCan(_ p: PlacedPiece, _ n: CGFloat) {
        let c = night(rgb(0.56, 0.60, 0.64), n * 0.5), cd = night(rgb(0.40, 0.44, 0.48), n * 0.5)
        solid(box(p.x - 2.0, F - 4.2, 4.0, 4.2, 0.8), c, cd, line: 0.35)
        line([P(p.x + 2.0, F - 3.2), P(p.x + 4.4, F - 5.6)], 0.8, cd); line([P(p.x + 2.0, F - 3.2), P(p.x + 4.4, F - 5.6)], 0.45, c)
        let handle = NSBezierPath(); handle.appendArc(withCenter: P(p.x, F - 4.6), radius: 1.6, startAngle: 190, endAngle: 350)
        handle.lineWidth = 0.45; cd.setStroke(); handle.stroke()
    }

    /// The garden hose, coiled on the ground.
    static func drawHose(_ p: PlacedPiece, _ n: CGFloat) {
        let c = night(rgb(0.24, 0.56, 0.30), n * 0.5)
        for rr in stride(from: CGFloat(2.6), through: CGFloat(0.8), by: -0.9) {
            let coil = oval(P(p.x, F - 2.2), rr, rr * 0.55); coil.lineWidth = 0.6; c.setStroke(); coil.stroke()
        }
        line([P(p.x + 2.6, F - 2.2), P(p.x + 4.6, F - 3.4)], 0.5, c)
        night(rgb(0.70, 0.70, 0.74), n * 0.5).setFill(); dot(P(p.x + 4.6, F - 3.4), 0.5).fill()
    }

    /// A compost corner: a slatted wooden bin, dark compost heaped inside.
    static func drawCompostBin(_ p: PlacedPiece, _ n: CGFloat) {
        let wdd = night(woodDark, n * 0.5)
        solid(box(p.minX, F - 6.0, p.width, 6.0, 0.4), night(wood, n * 0.5), wdd, line: 0.4)
        for y in stride(from: F - 5.2, to: F - 0.8, by: 1.3) { line([P(p.minX + 0.4, y), P(p.maxX - 0.4, y)], 0.3, wdd) }
        night(rgb(0.22, 0.16, 0.10), n * 0.5).setFill(); oval(P(p.x, F - 6.0), p.width / 2 - 0.8, 1.3).fill()
        night(rgb(0.30, 0.22, 0.14), n * 0.5).setFill()
        for i in 0..<3 { dot(P(p.minX + 2.0 + CGFloat(i) * (p.width - 4.0) / 2, F - 6.4 - noise(i, 76) * 0.5), 0.5).fill() }
    }

    /// The garden's own gate, right where you step in from the balcony: two low wooden posts and a few pickets
    /// between them, knee height - its boundary (not an interior door), small enough to sit beside the potting
    /// bench without crowding anything.
    static func drawGardenFence(_ p: PlacedPiece, _ n: CGFloat) {
        let wd = night(rgb(0.62, 0.44, 0.28), n * 0.5), wdd = night(rgb(0.46, 0.30, 0.18), n * 0.5)
        let top = F - 5.2, bottom = F - 0.4
        for gx in [p.minX + 0.6, p.maxX - 0.6] { solid(box(gx - 0.6, top, 1.2, bottom - top, 0.3), wd, wdd, line: 0.3) }
        for y in [top + 1.0, bottom - 1.0] { line([P(p.minX + 1.2, y), P(p.maxX - 1.2, y)], 0.4, wdd) }
        wd.setFill()
        for x in stride(from: p.minX + 2.0, to: p.maxX - 1.3, by: 2.0) { NSRect(x: x - 0.35, y: top + 0.7, width: 0.7, height: bottom - top - 1.3).fill() }
    }

    static func drawRailing(_ r: NSRect, _ n: CGFloat) {
        let top = F - 8.8, bottom = F - 1.2
        let c = night(rgb(0.20, 0.17, 0.26), n * 0.4), hi = night(rgb(0.50, 0.46, 0.58), n * 0.4)
        for x in stride(from: r.minX + 2.2, to: r.maxX - 1.0, by: 3.2) { line([P(x, top), P(x, bottom)], 0.32, c) }
        // a row of scrolls under the top rail
        for x in stride(from: r.minX + 3.8, to: r.maxX - 2.0, by: 3.2) {
            let sc = NSBezierPath(); sc.appendArc(withCenter: P(x, top + 1.5), radius: 0.85, startAngle: 200, endAngle: 520)
            sc.lineWidth = 0.3; c.setStroke(); sc.stroke()
        }
        solid(box(r.minX, top - 0.4, r.width, 0.8, 0.3), c, line: 0.25)
        line([P(r.minX + 0.4, top - 0.25), P(r.maxX - 0.4, top - 0.25)], 0.2, hi)
        fill(NSRect(x: r.minX, y: bottom - 0.25, width: r.width, height: 0.5), c)
        solid(NSBezierPath(rect: NSRect(x: r.maxX - 1.2, y: top - 1.0, width: 1.2, height: F - top + 1.0)), c, line: 0.25)
        solid(dot(P(r.maxX - 0.6, top - 1.3), 0.7), c, line: 0.2)
    }

    // MARK: The gym (Ahmad's slot while he is there)

    static func drawGymMirror(_ p: PlacedPiece) {
        let r = NSRect(x: p.minX, y: 4.4, width: p.width, height: 15.0)
        solid(box(r.minX - 0.6, r.minY - 0.6, r.width + 1.2, r.height + 1.2, 0.4), rgb(0.15, 0.15, 0.18), line: 0.35)
        vgrad(NSBezierPath(rect: r), rgb(0.62, 0.70, 0.80), rgb(0.42, 0.48, 0.58))
        rgb(1, 1, 1, 0.22).setFill()
        for x in [r.minX + 8, r.minX + 30] {
            let sh = NSBezierPath(); sh.move(to: P(x, r.maxY)); sh.line(to: P(x + 3, r.maxY)); sh.line(to: P(x + 9, r.minY)); sh.line(to: P(x + 6, r.minY)); sh.close(); sh.fill()
        }
    }

    static func drawGymRack(_ p: PlacedPiece) {
        let x0 = p.minX, x1 = p.maxX
        for x in [x0 + 0.6, x1 - 1.6] { solid(NSBezierPath(rect: NSRect(x: x, y: F - 10.0, width: 1.0, height: 10.0)), rgb(0.30, 0.30, 0.34), line: 0.3) }
        for y in [F - 9.0, F - 4.4] {
            solid(NSBezierPath(rect: NSRect(x: x0, y: y, width: p.width, height: 0.8)), rgb(0.36, 0.36, 0.40), line: 0.3)
            let cols = [rgb(0.88, 0.22, 0.22), rgb(0.24, 0.46, 0.86), rgb(0.98, 0.78, 0.22), rgb(0.30, 0.70, 0.44), rgb(0.22, 0.22, 0.26)]
            var i = y < F - 6 ? 0 : 2
            for x in stride(from: x0 + 3.0, to: x1 - 2.0, by: 4.6) {
                drawDumbbell(P(x, y - 1.0), scale: y < F - 6 ? 0.8 : 1.0, color: cols[i % cols.count]); i += 1
            }
        }
    }

    static func drawGymBench(_ p: PlacedPiece) {
        for x in [p.minX + 2.0, p.maxX - 3.0] { solid(NSBezierPath(rect: NSRect(x: x, y: F - 4.4, width: 1.0, height: 4.4)), rgb(0.55, 0.56, 0.62), line: 0.3) }
        solid(box(p.minX, F - 6.4, p.width, 2.2, 1.0), rgb(0.18, 0.18, 0.22), rgb(0.10, 0.10, 0.12), line: 0.4)
        fill(NSRect(x: p.minX + 1.2, y: F - 6.0, width: p.width - 2.4, height: 0.3), rgb(1, 1, 1, 0.15))
        // a kettlebell beside it
        let kb = P(p.maxX + 2.4, F - 1.6)
        solid(dot(kb, 1.6), rgb(1.0, 0.50, 0.16), rgb(0.86, 0.36, 0.10), line: 0.35)
        let h = NSBezierPath(); h.appendArc(withCenter: P(kb.x, kb.y - 1.7), radius: 1.0, startAngle: 180, endAngle: 0, clockwise: false); h.lineWidth = 0.6; ink.setStroke(); h.stroke()
    }
}

// MARK: - Light, and everything that moves

extension HouseArt {

    static let warm = rgb(1.0, 0.82, 0.46)

    /// The lights: a dark veil over rooms where nobody is up after dusk (the window's night still showing), a warm glow
    /// where the light is on, a pool of light round the one small lamp late at night. Drawn over the people, inside a
    /// transparency layer of its own (it cuts holes in its own veil).
    static func drawLights(_ s: HouseState, _ L: HouseLayout) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { g.endTransparencyLayer() }
        for slot in L.order {
            let room = slot == .ahmad ? s.montrealRoom : slot
            guard let r = L.rooms[room] else { continue }
            let n = s.light(of: room).night
            guard n > 0.02 else { continue }
            let rect = NSRect(x: r.minX, y: ceiling, width: r.width, height: floorFront - ceiling)
            let veil = rgb(0.03, 0.02, 0.12)
            func clear(at c: CGPoint, radius R: CGFloat, strength: CGFloat = 1) {
                g.saveGState(); g.clip(to: rect); g.setBlendMode(.destinationOut)
                g.drawRadialGradient(cgGradient([rgb(0, 0, 0, strength), rgb(0, 0, 0, strength * 0.55), rgb(0, 0, 0, 0)], [0, 0.5, 1]),
                                     startCenter: c, startRadius: 0, endCenter: c, endRadius: R, options: [])
                g.restoreGState()
            }
            func glow(at c: CGPoint, radius R: CGFloat, alpha a: CGFloat, color: NSColor = warm) {
                g.saveGState(); g.clip(to: rect)
                g.drawRadialGradient(cgGradient([color.withAlphaComponent(a), color.withAlphaComponent(0)]), startCenter: c, startRadius: 0, endCenter: c, endRadius: R, options: [])
                g.restoreGState()
            }
            let pieces = L.placed[room] ?? []
            switch s.lighting(room) {
            case .off:
                fill(rect, veil.withAlphaComponent((room.outdoors ? 0.32 : 0.60) * n))
                // the night outside still shows through the windows
                for p in pieces where p.thing == .window { clear(at: P(p.x, windowGlass(p).midY), radius: 7.5, strength: 0.45 * n) }
                if let p = pieces.first(where: { $0.thing == .archWindow }) { clear(at: P(p.x, 11), radius: 14, strength: 0.4 * n) }
            case .on:
                let lamp = pieces.first { $0.thing == .ceilingLight || $0.thing == .chandelier }
                let c = P(lamp?.x ?? r.midX, ceiling + 2)
                if room.outdoors {
                    glow(at: P(r.minX + 5.2, 9), radius: 26, alpha: 0.30 * n)
                } else {
                    glow(at: c, radius: max(40, r.width * 0.75), alpha: 0.16 * n)
                    fill(rect, warm.withAlphaComponent(0.04 * n))
                }
                for p in pieces where p.thing == .floorLamp { glow(at: P(p.x, F - 20), radius: 16, alpha: 0.28 * n) }
                for p in pieces where p.thing == .nightstand { glow(at: P(p.x, F - 10.5), radius: 10, alpha: 0.24 * n) }
                // Yasso's fairy lights glow decoratively whenever she is awake under the overhead, same as before
                if room == .loulou, s.act(.yasso) != .asleep, s.act(.yasso) != .away {
                    for (b, col) in fairyBulbs(r) { glow(at: b, radius: 3.2, alpha: 0.5 * n, color: col) }
                }
            case .lamp:
                fill(rect, veil.withAlphaComponent(0.50 * n))
                switch room {
                case .loulou:
                    // the shared room: each sister's own lamp, independently - whichever of them is actually awake
                    if s.act(.loulou) == .study, let d = L.piece(.desk, in: room) {
                        let c = P(d.minX + 6.4, tableY - 9)
                        clear(at: c, radius: 26, strength: 0.95 * n); glow(at: c, radius: 22, alpha: 0.30 * n)
                    }
                    if s.act(.yasso) != .asleep && s.act(.yasso) != .away {
                        for (b, col) in fairyBulbs(r) { clear(at: b, radius: 9, strength: 0.6 * n); glow(at: b, radius: 4, alpha: 0.6 * n, color: col) }
                        if let v = L.piece(.vanity, in: room) { clear(at: P(v.x, F - 15.4), radius: 14, strength: 0.7 * n); glow(at: P(v.x, F - 15.4), radius: 10, alpha: 0.3 * n) }
                    }
                case .ahmad:
                    if let d = L.piece(.desk, in: room) {
                        let c = P(d.x, tableY - 8)
                        clear(at: c, radius: 22, strength: 0.85 * n); glow(at: c, radius: 18, alpha: 0.22 * n, color: rgb(0.70, 0.82, 1.0))
                    }
                default: break
                }
            }
        }
    }

    // MARK: Moving: the sea and the plane

    /// The plane's place over the sea at `t` (s): there and back, 16 s a round trip.
    static func plane(_ L: HouseLayout, t: Double) -> (at: CGPoint, heading: CGFloat) {
        let sea = L.sea
        let u = (t / 16).truncatingRemainder(dividingBy: 1)
        let out = u < 0.5
        let k = ease(CGFloat(out ? u * 2 : (u - 0.5) * 2))
        let x0 = sea.minX + 6, x1 = sea.maxX - 6
        let x = out ? x0 + (x1 - x0) * k : x1 - (x1 - x0) * k
        let y = 9.0 - 3.0 * sin(k * .pi) + (out ? 0 : 1.6)
        return (P(x, y), out ? -0.10 * cos(k * .pi) : .pi + 0.10 * cos(k * .pi))
    }

    static func drawSeaAndPlane(_ s: HouseState, _ L: HouseLayout, t: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let sea = L.sea
        g.saveGState()
        g.clip(to: sea)
        // waves drifting along
        let horizon: CGFloat = 18.6
        let path = CGMutablePath()
        let span = sea.width + 16
        for i in 0..<Int(sea.width / 6) + 4 {
            let row = i % 4
            let speed = 1.6 + CGFloat(row) * 0.8
            var x = (CGFloat(i) * 7.3 + noise(i, 71) * 6 - speed * CGFloat(t)).truncatingRemainder(dividingBy: span)
            if x < 0 { x += span }
            x += sea.minX - 8
            let y = horizon + 2.0 + CGFloat(row) * 2.4 + 0.3 * CGFloat(sin(t * 1.5 + Double(i)))
            path.addRect(CGRect(x: x, y: y, width: 2.0 + noise(i, 72) * 2.4, height: 0.45))
        }
        g.addPath(path)
        g.setFillColor(rgb(0.80, 0.92, 1.0, 0.36).cgColor)
        g.fillPath()
        // a little boat bobbing near Montreal's side
        let bx = sea.maxX - 12 + 2 * CGFloat(sin(t * 0.2)), by = horizon + 6.0 + 0.4 * CGFloat(sin(t * 1.8))
        let hull = NSBezierPath(); hull.move(to: P(bx - 3, by)); hull.line(to: P(bx + 3, by)); hull.line(to: P(bx + 2, by + 1.4)); hull.line(to: P(bx - 2, by + 1.4)); hull.close()
        solid(hull, night(.white, s.montrealLight.night), night(rgb(0.8, 0.84, 0.9), s.montrealLight.night), line: 0.3)
        line([P(bx, by), P(bx, by - 4.0)], 0.3, night(rgb(0.5, 0.4, 0.3), s.montrealLight.night))
        let sail = NSBezierPath(); sail.move(to: P(bx + 0.3, by - 4.0)); sail.line(to: P(bx + 2.6, by - 0.4)); sail.line(to: P(bx + 0.3, by - 0.4)); sail.close()
        night(rgb(1, 0.6, 0.7), s.montrealLight.night).setFill(); sail.fill()
        // the plane, a short contrail behind it
        let (pc, heading) = plane(L, t: t)
        var trail: [CGPoint] = [], alpha: [CGFloat] = []
        for j in 0..<8 {
            let q = plane(L, t: t - Double(j) * 0.12).at
            trail.append(q); alpha.append(1 - CGFloat(j) / 8)
        }
        TwoCitiesArt.drawContrail(trail, alpha: alpha, width: 0.6)
        TwoCitiesArt.drawPlane(at: pc, heading: heading, scale: 0.85)
        g.restoreGState()
    }

    // MARK: Moving: the TV, steam, glows

    static func drawTVPicture(_ show: HouseState.TVShow, _ p: PlacedPiece, t: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let r = tvScreen(p)
        g.saveGState(); g.clip(to: r)
        switch show {
        case .news:
            vgrad(NSBezierPath(rect: r), rgb(0.16, 0.30, 0.62), rgb(0.08, 0.16, 0.40))
            // a skyline behind the anchor, the anchor talking
            fill(NSRect(x: r.minX, y: r.maxY - 3.6, width: r.width, height: 1.4), rgb(0.30, 0.46, 0.78))
            let ax = r.minX + 5.4
            solid(box(ax - 3.4, r.maxY - 3.4, 6.8, 3.6, 1.4), rgb(0.16, 0.16, 0.22), line: 0.25)
            fill(NSRect(x: ax - 0.6, y: r.maxY - 3.4, width: 1.2, height: 1.6), .white)
            solid(dot(P(ax, r.maxY - 5.0), 1.6), rgb(0.94, 0.76, 0.60), line: 0.25)
            rgb(0.2, 0.14, 0.12).setFill(); oval(P(ax, r.maxY - 6.2), 1.7, 0.8).fill()
            let talk = abs(sin(t * 9)) > 0.5
            rgb(0.5, 0.2, 0.2).setFill(); oval(P(ax, r.maxY - 4.3), 0.4, talk ? 0.28 : 0.1).fill()
            // a picture over his shoulder, the red ticker running
            solid(NSBezierPath(rect: NSRect(x: r.minX + 9.0, y: r.minY + 1.0, width: 5.6, height: 3.6)), rgb(0.94, 0.82, 0.56), line: 0.2)
            TwoCitiesArt.drawCedar(x: r.minX + 11.8, ground: r.minY + 4.3, size: 0.22, n: 0)
            fill(NSRect(x: r.minX, y: r.maxY - 1.6, width: r.width, height: 1.6), rgb(0.86, 0.12, 0.16))
            rgb(1, 1, 1, 0.9).setFill()
            for i in 0..<6 {
                var x = (CGFloat(i) * 4.0 - CGFloat(t) * 3.0).truncatingRemainder(dividingBy: 24)
                if x < 0 { x += 24 }
                NSRect(x: r.minX + x, y: r.maxY - 1.0, width: 2.4, height: 0.4).fill()
            }
            fill(NSRect(x: r.minX, y: r.maxY - 1.6, width: 3.0, height: 1.6), rgb(1, 1, 1, 0.95))
        case .series:
            let shot = Int(t / 4.5) % 3
            vgrad(NSBezierPath(rect: r), rgb(0.98, 0.70, 0.50), rgb(0.80, 0.40, 0.42))
            fill(NSRect(x: r.minX, y: r.maxY - 2.0, width: r.width, height: 2.0), rgb(0.50, 0.26, 0.30))
            func person(_ x: CGFloat, _ s: CGFloat, hair: NSColor, top: NSColor) {
                solid(box(x - 2.6 * s, r.maxY - 3.6 * s, 5.2 * s, 4.0 * s, 1.6 * s), top, line: 0.2)
                solid(dot(P(x, r.maxY - 5.2 * s), 1.7 * s), rgb(0.96, 0.78, 0.62), line: 0.2)
                hair.setFill(); oval(P(x, r.maxY - 6.4 * s), 1.9 * s, 0.9 * s).fill()
            }
            if shot == 2 {
                person(r.midX, 1.5, hair: rgb(0.3, 0.16, 0.1), top: rgb(0.9, 0.3, 0.4))
            } else {
                person(r.midX - 3.4, 1.0, hair: rgb(0.16, 0.1, 0.08), top: rgb(0.3, 0.4, 0.8))
                person(r.midX + 3.4, 1.0, hair: rgb(0.4, 0.22, 0.12), top: rgb(0.9, 0.3, 0.4))
                if shot == 1 {
                    let k = CGFloat((t.truncatingRemainder(dividingBy: 4.5)) / 4.5)
                    rgb(1.0, 0.3, 0.45, 1 - k).setFill(); MascotArt.heartPath(center: P(r.midX, r.minY + 3.4 - 2 * k), size: 2.2).fill()
                }
            }
        }
        rgb(1, 1, 1, 0.06).setFill(); NSRect(x: r.minX, y: r.minY, width: r.width, height: r.height / 2).fill()
        g.restoreGState()
    }

    static func drawSteam(from c: CGPoint, t: Double, height h: CGFloat = 4.0, alpha: CGFloat = 0.7) {
        for j in 0..<2 {
            let ph = t * 0.9 + Double(j) * 0.5
            let u = CGFloat(ph.truncatingRemainder(dividingBy: 1))
            let sx = c.x + CGFloat(j) * 0.9 - 0.45
            let p = NSBezierPath()
            p.move(to: P(sx, c.y - u * 1.4))
            p.curve(to: P(sx + 0.4 * S(ph * 3), c.y - h * (0.5 + 0.5 * u)), controlPoint1: P(sx + 0.9, c.y - h * 0.3 - u), controlPoint2: P(sx - 0.9, c.y - h * 0.6 - u))
            p.lineWidth = 0.45; p.lineCapStyle = .round
            rgb(1, 1, 1, alpha * (1 - u)).setStroke(); p.stroke()
        }
    }

    static func musicNote(_ c: CGPoint, alpha: CGFloat, color: NSColor = .white) {
        let col = color.withAlphaComponent(alpha)
        col.setFill(); col.setStroke()
        NSBezierPath(ovalIn: NSRect(x: c.x - 0.9, y: c.y - 0.6, width: 1.7, height: 1.25)).fill()
        let stem = NSBezierPath(); stem.move(to: P(c.x + 0.65, c.y - 0.1)); stem.line(to: P(c.x + 0.65, c.y - 3.0))
        stem.curve(to: P(c.x + 1.9, c.y - 1.4), controlPoint1: P(c.x + 0.9, c.y - 2.2), controlPoint2: P(c.x + 2.0, c.y - 2.2))
        stem.lineWidth = 0.5; stem.lineCapStyle = .round; stem.stroke()
    }

    /// The moving bits on the furniture, before the lights: steam from the pot, the coffee, the mugs.
    static func drawMovingFront(_ s: HouseState, _ L: HouseLayout, _ figs: [HouseFigure], t: Double) {
        let busy = Set(figs.filter { $0.settledFor != nil }.map(\.act))
        if let stove = L.piece(.stove, in: .kitchen) {
            if busy.contains(.cook) { drawSteam(from: potPoint(stove).applying(CGAffineTransform(translationX: 0, y: -0.6)), t: t, height: 5) }
            if busy.contains(.makeCoffee) {
                let rk = rakwehPoint(stove)
                for i in 0..<3 {
                    let u = CGFloat((t * 1.4 + Double(i) * 0.33).truncatingRemainder(dividingBy: 1))
                    rgb(0.86, 0.70, 0.50, 1 - u).setFill(); dot(P(rk.x - 0.5 + CGFloat(i) * 0.5, rk.y - 0.6 - u * 1.6), 0.3).fill()
                }
            }
        }
        if s.act(.loulou) == .study || s.act(.loulou) == .stretch, let d = L.piece(.desk, in: .loulou) { drawSteam(from: P(d.maxX - 2.8, tableY - 3.6), t: t, height: 3.4, alpha: 0.55) }
        if [.desk, .morningCoffee, .call].contains(s.act(.ahmad)), !s.atGym, let d = L.piece(.desk, in: .ahmad) { drawSteam(from: P(d.maxX - 3.6, tableY - 3.6), t: t + 0.4, height: 3.4, alpha: 0.5) }
        if busy.contains(.coffee), let tb = L.piece(.balconyTable, in: .balcony) {
            for dx in [CGFloat(-2.2), 0, 2.2] { drawSteam(from: P(tb.x + dx, tableY - 3.4), t: t + Double(dx), height: 2.6, alpha: 0.45) }
        }
        if s.act(.baba) == .lunch, let tb = L.piece(.diningTable, in: .dining) { drawSteam(from: P(tb.x, tableY - 3.6), t: t, height: 4.4, alpha: 0.5) }
    }

    /// What shines after the lights: the TV, phones and the laptop on faces, fairy lights, z's, music, the call.
    static func drawGlows(_ s: HouseState, _ L: HouseLayout, _ figs: [HouseFigure], t: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let nb = s.beirutLight.night
        if let show = s.tv, let tv = L.piece(.tv, in: .living) {
            drawTVPicture(show, tv, t: t)
            if nb > 0.3 {
                let c = P(tv.x + 6, tvScreen(tv).midY)
                let flick = CGFloat(0.85 + 0.15 * sin(t * 7) * sin(t * 2.3))
                g.saveGState(); g.clip(to: L.rooms[.living] ?? .zero)
                g.drawRadialGradient(cgGradient([rgb(0.55, 0.72, 1.0, 0.16 * nb * flick), rgb(0.55, 0.72, 1.0, 0)]), startCenter: c, startRadius: 0, endCenter: c, endRadius: 34, options: [])
                g.restoreGState()
            }
        }
        // Yasso's own fairy lights twinkle whenever she herself is awake (independent of Loulou's desk lamp)
        if let r = L.rooms[.loulou], s.act(.yasso) != .asleep, s.act(.yasso) != .away, s.lighting(.loulou) != .off, nb > 0.3 {
            for (i, (b, col)) in fairyBulbs(r).enumerated() {
                let tw = CGFloat(0.55 + 0.45 * sin(t * (1.6 + Double(i % 3) * 0.7) + Double(i)))
                col.withAlphaComponent(0.9 * tw).setFill(); oval(b, 0.55, 0.7).fill()
            }
        }
        for f in figs {
            let n = s.light(of: f.room).night
            let feet = P(f.x, f.feet)
            if f.lying {
                let head = FamilyArt.headCenter(f.member, pose: .sleep, feet: feet, t: f.t, facing: f.facing, scale: k)
                FamilyArt.drawZzz(at: P(head.x + f.facing * 0.5, head.y - 6.4), t: f.t + Double(f.member.hashValue % 3) * 0.3, scale: 0.7)
                continue
            }
            guard f.settledFor != nil, !f.signature else { continue }
            switch f.act {
            case .scroll, .selfie, .call, .phone:
                guard n > 0.3 else { break }
                let head = FamilyArt.headCenter(f.member, pose: .sit, feet: feet, t: f.t, facing: f.facing, scale: k, seated: f.seated)
                g.drawRadialGradient(cgGradient([rgb(0.6, 0.8, 1.0, 0.22 * n), rgb(0.6, 0.8, 1.0, 0)]), startCenter: P(head.x + f.facing * 2, head.y + 3), startRadius: 0,
                                     endCenter: P(head.x + f.facing * 2, head.y + 3), endRadius: 8, options: [])
            case .desk:
                guard n > 0.3, let d = L.piece(.desk, in: .ahmad) else { break }
                let c = P(d.x, tableY - 9)
                g.drawRadialGradient(cgGradient([rgb(0.6, 0.8, 1.0, 0.25 * n), rgb(0.6, 0.8, 1.0, 0)]), startCenter: c, startRadius: 0, endCenter: c, endRadius: 9, options: [])
            case .dance:
                if let sp = L.piece(.speaker, in: .loulou) {
                    let beat = CGFloat(abs(sin(t * .pi * 2)))
                    rgb(1, 0.6, 0.85, 0.5 * beat).setStroke()
                    let ring = dot(P(sp.x, F - 2.0), 1.6 + beat * 1.2); ring.lineWidth = 0.4; ring.stroke()
                    for i in 0..<3 {
                        let u = CGFloat((t * 0.5 + Double(i) / 3).truncatingRemainder(dividingBy: 1))
                        musicNote(P(sp.x + 2 + CGFloat(i) * 2.5 + 3 * u, F - 7 - 12 * u), alpha: min(1, (1 - u) * 2.2),
                                  color: [rgb(1, 0.6, 0.8), rgb(1, 0.9, 0.5), rgb(0.6, 0.9, 1)][i])
                    }
                }
            default: break
            }
        }
        // Mama on the balcony and Ahmad on his bed, on the phone together: hearts fly over the sea both ways
        if let mama = figs.first(where: { $0.member == .mama && $0.act == .call && $0.settledFor != nil }),
           let ahmad = figs.first(where: { $0.member == .ahmad && $0.act == .call && $0.settledFor != nil }) {
            let a = FamilyArt.headCenter(.mama, pose: .stand, feet: P(mama.x, mama.feet), t: mama.t, facing: mama.facing, scale: k)
            let b = FamilyArt.headCenter(.ahmad, pose: .sit, feet: P(ahmad.x, ahmad.feet), t: ahmad.t, facing: ahmad.facing, scale: k, seated: true)
            let p0 = P(a.x + 4, a.y - 3), p1 = P(b.x - 4, b.y - 3)
            let apex = P((p0.x + p1.x) / 2, 1.6)
            func at(_ u: CGFloat) -> CGPoint {
                let v = 1 - u
                return P(v * v * p0.x + 2 * v * u * apex.x + u * u * p1.x, v * v * p0.y + 2 * v * u * apex.y + u * u * p1.y)
            }
            rgb(1, 1, 1, 0.35).setFill()
            for i in 0..<28 { dot(at(CGFloat(i) / 27), 0.22).fill() }
            for i in 0..<3 {
                var u = CGFloat((t * 0.22 + Double(i) / 3).truncatingRemainder(dividingBy: 1))
                if i == 1 { u = 1 - u }
                let c = at(u)
                rgb(1.0, 0.36, 0.55, min(1, min(u, 1 - u) * 6)).setFill()
                MascotArt.heartPath(center: c, size: 2.2).fill()
            }
        }
    }
}

// MARK: - The people, doing what they do

extension HouseArt {

    static func drawFigures(_ figs: [HouseFigure], _ s: HouseState, _ L: HouseLayout) {
        for f in figs { drawFigure(f, s, L) }
    }

    /// A little Lebanese coffee cup (a finjan), or a mug.
    static func drawCup(_ c: CGPoint, mug: Bool = false) {
        if mug {
            drawMug(P(c.x, c.y + 1.2), color: rgb(0.96, 0.96, 0.98))
        } else {
            let cup = NSBezierPath(); cup.move(to: P(c.x - 0.9, c.y - 0.8)); cup.line(to: P(c.x + 0.9, c.y - 0.8)); cup.curve(to: P(c.x, c.y + 0.7), controlPoint1: P(c.x + 0.9, c.y + 0.2), controlPoint2: P(c.x + 0.6, c.y + 0.7))
            cup.curve(to: P(c.x - 0.9, c.y - 0.8), controlPoint1: P(c.x - 0.6, c.y + 0.7), controlPoint2: P(c.x - 0.9, c.y + 0.2)); cup.close()
            solid(cup, .white, rgb(0.86, 0.88, 0.94), line: 0.3)
            fill(NSRect(x: c.x - 0.8, y: c.y - 0.5, width: 1.6, height: 0.3), rgb(0.2, 0.5, 0.9))
        }
    }

    static func drawFigure(_ f: HouseFigure, _ s: HouseState, _ L: HouseLayout) {
        guard let g = NSGraphicsContext.current?.cgContext, f.alpha > 0.01 else { return }
        let faded = f.alpha < 0.999
        if faded { g.saveGState(); g.setAlpha(f.alpha); g.beginTransparencyLayer(auxiliaryInfo: nil) }
        defer { if faded { g.endTransparencyLayer(); g.restoreGState() } }
        let m = f.member, t = f.t, o = f.outfit, fc = f.facing
        let feet = P(f.x, f.feet)
        func draw(_ pose: FamilyPose, seated: Bool? = nil, prop: FamilyProp? = nil, front: CGPoint? = nil, back: CGPoint? = nil) {
            FamilyArt.draw(m, pose: pose, feet: feet, t: t, facing: fc, outfit: o, scale: k, walking: f.walking, seated: seated ?? f.seated,
                           prop: prop, frontHand: front, backHand: back)
        }
        if f.settledFor == nil {
            draw(f.pose, seated: false, prop: f.pose == .carry ? .platter : FamilyProp.none)
            return
        }
        if f.signature { draw(.signature, prop: FamilyProp.none); return }
        let sh = FamilyArt.shoulderPoint(m, side: .front, pose: .sit, feet: feet, t: t, facing: fc, scale: k, seated: f.seated)
        let shoulderY = sh.y
        switch f.act {
        case .asleep, .nap:
            draw(.sleep)
            let bedID: Int = { if case .bed(let i) = f.spot { return i }; return 0 }()
            let (c, d, _, _) = f.act == .nap ? (rgb(0.98, 0.80, 0.46), rgb(0.88, 0.62, 0.30), cream, cream) : bedColors(f.room, bedID)
            FamilyArt.drawBlanket(over: m, feet: feet, t: t, facing: fc, scale: k, color: c, shade: d)

        case .newspaper:
            // the paper open in both hands in front of him
            let cx = f.x + fc * 0.6, top = shoulderY + 0.8
            draw(.sit, front: P(cx + fc * 4.6, top + 1.4), back: P(cx - fc * 4.6, top + 1.4))
            let page = NSRect(x: cx - 5.2, y: top, width: 10.4, height: 7.2)
            let flap = CGFloat(0.4 * sin(t * 0.7))
            let paper = NSBezierPath()
            paper.move(to: P(page.minX, page.minY + flap)); paper.line(to: P(page.midX, page.minY + 0.4)); paper.line(to: P(page.maxX, page.minY - flap))
            paper.line(to: P(page.maxX, page.maxY)); paper.line(to: P(page.minX, page.maxY)); paper.close()
            solid(paper, rgb(0.97, 0.96, 0.92), rgb(0.88, 0.87, 0.84), line: 0.35)
            line([P(page.midX, page.minY + 0.4), P(page.midX, page.maxY)], 0.25, ink.withAlphaComponent(0.4))
            fill(NSRect(x: page.minX + 0.8, y: page.minY + 1.2, width: 3.6, height: 0.8), rgb(0.2, 0.2, 0.25, 0.8))
            fill(NSRect(x: page.minX + 0.8, y: page.minY + 2.6, width: 3.6, height: 2.2), rgb(0.62, 0.72, 0.84))
            rgb(0.4, 0.4, 0.45, 0.6).setFill()
            for y in stride(from: page.minY + 1.4, to: page.maxY - 0.8, by: 1.0) { NSRect(x: page.midX + 0.7, y: y, width: 3.6, height: 0.28).fill() }
            for y in stride(from: page.minY + 5.4, to: page.maxY - 0.8, by: 1.0) { NSRect(x: page.minX + 0.8, y: y, width: 3.6, height: 0.28).fill() }

        case .book:
            let cx = f.x + fc * 1.0, top = shoulderY + 3.0
            draw(.sit, front: P(cx + fc * 2.6, top + 2.0), back: P(cx - fc * 2.6, top + 2.0))
            let cover = box(cx - 3.0, top, 6.0, 4.4, 0.4)
            solid(cover, rgb(0.30, 0.56, 0.40), rgb(0.20, 0.42, 0.30), line: 0.35)
            fill(NSRect(x: cx - 2.2, y: top + 1.0, width: 4.4, height: 0.5), gold)

        case .coffee, .morningCoffee:
            draw(.eat, prop: FamilyProp.none)
            let hf = FamilyArt.handPoint(m, pose: .eat, hand: .front, feet: feet, t: t, facing: fc, scale: k, seated: f.seated)
            let hb = FamilyArt.handPoint(m, pose: .eat, hand: .back, feet: feet, t: t, facing: fc, scale: k, seated: f.seated)
            if f.act == .coffee { solid(oval(P(hb.x, hb.y - 0.2), 1.6, 0.4), .white, rgb(0.86, 0.88, 0.94), line: 0.25) }
            drawCup(P(hf.x + fc * 0.3, hf.y - 0.9), mug: f.act == .morningCoffee)

        case .lunch, .dinner:
            draw(.eat)

        case .cook:
            guard let stove = L.piece(.stove, in: .kitchen) else { draw(.stand); break }
            let pot = potPoint(stove)
            let hand = P(pot.x - 2.6 + 0.9 * S(t * 3.2), pot.y - 2.2 + 0.5 * S(t * 3.2 + 1.6))
            draw(.stand, front: hand, back: P(f.x - fc * 5.6, F - 14.4))
            line([P(hand.x + 0.3, hand.y + 0.2), P(pot.x - 1.2, pot.y + 1.6)], 0.9, ink)
            line([P(hand.x + 0.3, hand.y + 0.2), P(pot.x - 1.2, pot.y + 1.6)], 0.5, rgb(0.82, 0.60, 0.36))

        case .makeCoffee:
            guard let stove = L.piece(.stove, in: .kitchen) else { draw(.stand); break }
            let rk = rakwehPoint(stove)
            let hand = P(rk.x - 4.2, rk.y - 0.6 + 0.25 * S(t * 4))
            draw(.stand, front: hand)

        case .chop, .help:
            let piece = L.piece(.counter, in: .kitchen, id: f.act == .chop ? 0 : 1)
            let bx = (piece?.x ?? f.x + fc * 5) + (f.act == .help ? -1.0 : 0)
            let top = F - 10.0
            if f.act == .help { solid(box(bx - 3.0, top - 0.6, 5.0, 0.6, 0.3), rgb(0.86, 0.66, 0.42), line: 0.25) }
            let chop = abs(S(t * 8.0))
            let hand = P(bx + 0.4, top - 2.0 - 1.4 * chop)
            draw(.stand, front: hand, back: P(bx - 2.6, top - 1.2))
            let blade = NSBezierPath(); blade.move(to: P(hand.x + 0.2, hand.y + 0.4)); blade.line(to: P(hand.x + fc * 0.4, hand.y + 2.2)); blade.line(to: P(hand.x + fc * 1.6, hand.y + 1.4)); blade.close()
            solid(blade, rgb(0.88, 0.90, 0.94), line: 0.25)
            if f.act == .help {
                for dx in [CGFloat(-1.8), -0.8] { solid(dot(P(bx + dx, top - 1.2), 0.6), rgb(0.94, 0.22, 0.20), line: 0.2) }
            }

        case .dishes:
            guard let sink = L.piece(.sink, in: .kitchen) else { draw(.stand); break }
            let top = F - 10.0
            let a = P(sink.x - 1.6 + 1.2 * S(t * 5), top - 0.4), b = P(sink.x - 3.4 + 0.8 * S(t * 5 + 1.3), top - 0.2)
            draw(.stand, front: a, back: b)
            for i in 0..<4 {
                let u = CGFloat((t * 0.8 + Double(i) * 0.25).truncatingRemainder(dividingBy: 1))
                rgb(1, 1, 1, 0.8 * (1 - u)).setStroke()
                let bub = dot(P(sink.x - 3 + CGFloat(i) * 1.3, top - 0.8 - u * 2.4), 0.35 + 0.2 * u); bub.lineWidth = 0.22; bub.stroke()
            }

        case .water:
            let hand = P(f.x + fc * 6.2, F - 13.4 + 0.3 * S(t * 1.4))
            draw(.stand, front: hand, back: P(f.x - fc * 4.6, F - 11.6))
            let tilt = CGFloat(0.20 + 0.10 * sin(t * 1.4))
            g.saveGState(); g.translateBy(x: hand.x, y: hand.y + 1.4); g.scaleBy(x: fc, y: 1); g.rotate(by: tilt)
            solid(box(-1.4, -0.6, 3.6, 2.8, 0.8), rgb(0.36, 0.70, 0.50), rgb(0.24, 0.56, 0.40), line: 0.35)
            line([P(2.0, 0.6), P(5.0, -1.2)], 0.8, ink); line([P(2.0, 0.6), P(5.0, -1.2)], 0.45, rgb(0.36, 0.70, 0.50))
            let handle = NSBezierPath(); handle.appendArc(withCenter: P(0.2, -0.6), radius: 1.2, startAngle: 180, endAngle: 0, clockwise: false)
            handle.lineWidth = 0.5; ink.setStroke(); handle.stroke()
            g.restoreGState()
            let spout = P(hand.x + fc * (5.0 * cos(tilt) + 1.2 * sin(tilt)), hand.y + 1.4 + 5.0 * sin(tilt) - 1.2)
            for i in 0..<5 {
                let u = CGFloat((t * 1.6 + Double(i) / 5).truncatingRemainder(dividingBy: 1))
                rgb(0.60, 0.84, 1.0, 0.9 * (1 - u * 0.6)).setFill()
                dot(P(spout.x + fc * (0.6 + 1.6 * u), spout.y + u * 6.0 + u * u * 2), 0.32).fill()
            }

        case .garden:
            // snipping at a tomato stake on the raised bed, just above its crate
            let hand = P(f.x + fc * 4.8, F - 9.0 + 0.5 * S(t * 2.0))
            draw(.garden, front: hand, back: P(f.x - fc * 3.2, F - 5.6))

        case .phone, .call:
            let head = FamilyArt.headCenter(m, pose: f.seated ? .sit : .stand, feet: feet, t: t, facing: fc, scale: k, seated: f.seated)
            let ear = P(head.x + fc * 3.4, head.y + 1.6)
            let gest = P(f.x - fc * 4.4, shoulderY + 4.4 + 1.0 * S(t * 2.2))
            draw(f.seated ? .sit : .stand, prop: .phone, front: ear, back: f.seated ? nil : gest)
            // a little bubble now and then: "…" (with Ahmad: a heart)
            let u = t.truncatingRemainder(dividingBy: 3.6)
            if u < 2.0 {
                let b = P(head.x - fc * 6.0, head.y - 5.2)
                solid(box(b.x - 2.6, b.y - 1.6, 5.2, 3.2, 1.4), .white, line: 0.3)
                let tail = NSBezierPath(); tail.move(to: P(b.x + fc * 0.8, b.y + 1.4)); tail.line(to: P(b.x + fc * 2.2, b.y + 2.8)); tail.line(to: P(b.x + fc * 1.8, b.y + 1.2)); tail.close()
                NSColor.white.setFill(); tail.fill()
                if f.act == .call {
                    rgb(1.0, 0.30, 0.50).setFill(); MascotArt.heartPath(center: P(b.x, b.y + 0.1), size: 2.0).fill()
                } else {
                    ink.setFill()
                    for i in 0..<3 where Double(i) * 0.4 < u { dot(P(b.x - 1.3 + CGFloat(i) * 1.3, b.y + 0.2), 0.32).fill() }
                }
            }

        case .scroll:
            let a = P(f.x + fc * 2.4, shoulderY + 4.4 + 0.15 * S(t * 5)), b = P(f.x + fc * 0.6, shoulderY + 4.8)
            draw(.sit, prop: .phone, front: a, back: b)

        case .selfie:
            let head = FamilyArt.headCenter(m, pose: .peace, feet: feet, t: t, facing: fc, scale: k)
            let hand = P(f.x - fc * 6.4, head.y - 0.4)
            draw(.peace, back: hand)
            solid(box(hand.x - 1.1, hand.y - 2.6, 2.2, 3.6, 0.5), rgb(1.0, 0.72, 0.82), line: 0.3)
            rgb(0.2, 0.2, 0.25).setFill(); dot(P(hand.x - 0.3, hand.y - 1.9), 0.35).fill()
            let u = t.truncatingRemainder(dividingBy: 3.6)
            if u < 0.25 {
                let a = 1 - CGFloat(u / 0.25)
                g.drawRadialGradient(cgGradient([rgb(1, 1, 1, 0.9 * a), rgb(1, 1, 1, 0)]), startCenter: P(hand.x, hand.y - 1), startRadius: 0, endCenter: P(hand.x, hand.y - 1), endRadius: 6, options: [])
            }

        case .brush:
            draw(.fixHair)
            let h = FamilyArt.handPoint(m, pose: .fixHair, hand: .front, feet: feet, t: t, facing: fc, scale: k)
            line([P(h.x, h.y + 0.6), P(h.x + fc * 0.6, h.y + 3.0)], 0.9, ink); line([P(h.x, h.y + 0.6), P(h.x + fc * 0.6, h.y + 3.0)], 0.5, rgb(1.0, 0.5, 0.7))
            solid(oval(P(h.x - fc * 0.2, h.y - 0.6), 0.9, 1.3), rgb(1.0, 0.6, 0.78), line: 0.3)

        case .study:
            guard let d = L.piece(.desk, in: .loulou) else { draw(.sit); break }
            let top = tableY - 0.9
            let page = Int(t / 9) % 2 == 0
            let a = P(d.x + fc * (1.0 + 0.9 * S(t * 5)), top - 0.9 + 0.25 * S(t * 11)), b = P(d.x - fc * 2.6, top - 0.7)
            draw(.sit, front: a, back: page ? b : P(d.x - fc * 1.4, top - 1.4))
            line([P(a.x, a.y), P(a.x - fc * 1.4, a.y - 1.2)], 0.45, rgb(0.2, 0.35, 0.8))

        case .desk:
            guard let d = L.piece(.desk, in: .ahmad) else { draw(.sit); break }
            let top = tableY - 0.9
            let a = P(d.x + fc * 2.4, top - 1.4 - 0.4 * abs(S(t * 11))), b = P(d.x - fc * 2.0, top - 1.4 - 0.4 * abs(S(t * 13 + 1)))
            draw(.sit, front: a, back: b)

        case .gym:
            draw(.flex)
            for hand in [FamilyHand.front, .back] {
                let h = FamilyArt.handPoint(m, pose: .flex, hand: hand, feet: feet, t: t, facing: fc, scale: k)
                drawDumbbell(P(h.x, h.y - 0.3), scale: 0.9, color: rgb(0.86, 0.22, 0.22))
            }

        case .dance:
            let phase = t.truncatingRemainder(dividingBy: 8.0)
            draw(phase < 5.6 ? .dance : .hairFlip)

        case .serve:
            draw(.carry, seated: false, prop: .platter)

        case .tv, .news:
            // Baba laughs at the series now and then
            let u = t.truncatingRemainder(dividingBy: 40)
            if m == .baba && f.act == .tv && u > 30 && u < 33 { draw(.laugh) } else { draw(.sit) }

        default:
            draw(f.pose)
        }
    }

    // MARK: Everything, in order

    /// The whole house at a moment, drawn straight (no cached layers): what the cached frames must look like.
    static func drawHouse(_ s: HouseState, _ L: HouseLayout, t: Double, signatures: [FamilyMember: Date] = [:]) {
        let figs = figures(s, L, signatures: signatures)
        drawBack(s, L)
        drawSeaAndPlane(s, L, t: t)
        drawFigures(figs, s, L)
        drawFront(s, L)
        drawMovingFront(s, L, figs, t: t)
        drawLights(s, L)
        drawGlows(s, L, figs, t: t)
    }
}

// MARK: - Taps: the landing, the drag and the release

/// The bar may tell the view about one tap twice: the touches (touch-down, the drag, the lift: if the bar sends them)
/// and the button's action on the release (always). Piano.swift's pattern (PianoTapTracker), with the drag: a landing is
/// remembered and follows the finger until its lift (or the release action) claims it, so the release of a tap that was
/// already handled is recognised and dropped; a release nobody claimed acts by itself.
struct HouseTapTracker {
    struct Touch {
        var x: CGFloat
        var at: Double
        var id: AnyHashable?
        var acted: Bool
        var endedAt: Double?
    }
    static let tolerance: CGFloat = 16
    static let holdLimit = 8.0
    static let releaseGrace = 1.0

    private(set) var touches: [Touch] = []

    mutating func down(x: CGFloat, at t: Double, id: AnyHashable?) {
        prune(at: t)
        touches.append(Touch(x: x, at: t, id: id, acted: false, endedAt: nil))
    }

    /// The finger moved (a drag): the touch follows it.
    mutating func moved(x: CGFloat, id: AnyHashable?, at t: Double) {
        guard let i = find(x: x, id: id, open: true, anyDistance: true) else { return }
        touches[i].x = x
    }

    /// The finger lifted at x: where to act now (nil: already handled, or cancelled).
    mutating func up(x: CGFloat?, id: AnyHashable?, at t: Double, cancelled: Bool) -> CGFloat? {
        prune(at: t)
        guard let i = find(x: x, id: id, open: true, anyDistance: id != nil) else { return nil }
        if let x { touches[i].x = x }
        touches[i].endedAt = t
        guard !touches[i].acted, !cancelled else { return nil }
        touches[i].acted = true
        return touches[i].x
    }

    /// The button's action (the release): `handled` when a touch already acted on this tap; else where to act (nil:
    /// the bar did not say where).
    mutating func release(x: CGFloat?, at t: Double) -> (handled: Bool, x: CGFloat?) {
        prune(at: t)
        guard let i = find(x: x, id: nil, open: false, anyDistance: false) else { return (false, x) }
        let touch = touches.remove(at: i)
        return touch.acted ? (true, nil) : (false, x ?? touch.x)
    }

    private func find(x: CGFloat?, id: AnyHashable?, open: Bool, anyDistance: Bool) -> Int? {
        if let id, let i = touches.firstIndex(where: { $0.id == id && (!open || $0.endedAt == nil) }) { return i }
        let candidates = touches.indices.filter { !open || touches[$0].endedAt == nil }
        guard let x else { return candidates.first }
        return candidates.filter { anyDistance || abs(touches[$0].x - x) <= Self.tolerance }
            .min { abs(touches[$0].x - x) < abs(touches[$1].x - x) }
    }

    private mutating func prune(at t: Double) {
        touches.removeAll { t - $0.at > Self.holdLimit || ($0.endedAt.map { t - $0 > Self.releaseGrace } ?? false) }
    }
}

// MARK: - The view

/// What the zoomed-in card shows: a room, or the sea between the cities (the two clocks).
enum HouseSpotlight: Equatable {
    case room(HouseRoom)
    case sea
}

/// THE FAMILY HOUSE on the bar. As a full-bar game (BarGame): ‹ in its first 28 pt goes back; a tap on a room zooms it
/// in and says who is doing what (a tap on the sea shows both clocks); a tap on someone in the zoomed room plays their
/// own move (Ahmad flexes, Yasso flips her curls, Baba laughs, Mama waves, Loulou fixes her ponytail); a touch that
/// lands lights the room under the finger and a drag slides it along, room by room. As the idle screen
/// (asIdleScreen = true): no ‹, 572 pt beside the Control Strip, the camera drifting slowly along the house, and any tap
/// calls onWake.
///
/// 60 fps while it is shown and not paused (someone is always moving), nothing otherwise. A frame blits three cached
/// images (what stands behind the people, what stands in front of them, the lights), cached at 2x or more whatever the
/// context reports, redrawn when the minute or who is where changes; the people, the sea, the TV and the steam are
/// drawn fresh.
final class FamilyHouseView: NSButton, BarGame {

    static let preferredWidth: CGFloat = 988
    static let idleWidth: CGFloat = 572
    static let fps: Double = 60
    /// The idle screen's camera: one slow trip along the house and back (the real garden makes the house wider, so
    /// this is longer than before, to cross it at the same gentle speed).
    static let panPeriod: Double = 320
    /// The zoom: how much bigger the room comes, how long it takes, and when it goes back by itself.
    static let zoom: CGFloat = 1.18
    static let zoomTime: Double = 0.35
    static let zoomHold: Double = 20

    // BarGame
    var paused = false { didSet { if paused != oldValue { sync() } } }
    var onExit: (() -> Void)?
    var onTouch: (() -> Void)?
    var onHaptic: ((Bool) -> Void)?
    private(set) var framesDrawn = 0

    /// The idle-screen variant: no ‹, any tap wakes the bar (onWake).
    var asIdleScreen = false { didSet { if asIdleScreen != oldValue { closeSpotlight(); needsDisplay = true } } }
    var onWake: (() -> Void)?

    /// The real time (Beirut and Montreal come from it); the preview sets any moment. Every movement is time-based.
    var date: () -> Date = { Date() }
    var log: (String) -> Void = { Log.write($0) }
    /// Whether it is on screen: in a window. The preview says yes without one.
    var onScreen: () -> Bool = { false }

    private(set) var isOpen = false
    var isTicking: Bool { timer != nil }
    var tickInterval: TimeInterval? { timer?.timeInterval }
    private var timer: Timer?
    private var openedAt: Date = .distantPast
    private var woke = false
    private var toldNoPosition = false
    static var sawTouchDown = false

    private(set) var tracker = HouseTapTracker()
    /// The room under a finger that is down (lit), nil when none.
    private(set) var pressed: HouseSpotlight?
    /// The zoomed-in card: what, when it opened, when it started closing, when it was last touched.
    private(set) var spotlight: (what: HouseSpotlight, at: Date, closing: Date?, touched: Date)?
    private(set) var signatures: [FamilyMember: Date] = [:]

    /// Turn the cached images off (the preview compares a cached frame with a full drawing).
    var cachesLayers = true
    private var cache: (key: String, scale: CGFloat, back: CGImage, front: CGImage, lights: CGImage)?
    private var zoomCache: (key: String, scale: CGFloat, rect: NSRect, back: CGImage, front: CGImage, lights: CGImage)?
    private var layoutCache: HouseLayout?
    private(set) var layerRedraws = 0
    var cachedScale: CGFloat? { cache?.scale }
    var cachedPixelSizes: [CGSize] {
        guard let c = cache else { return [] }
        return [c.back, c.front, c.lights].map { CGSize(width: $0.width, height: $0.height) }
    }
    var cachedPointWidth: CGFloat { layout.width }

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: asIdleScreen ? Self.idleWidth : Self.preferredWidth, height: 30) }

    /// ALL the setup is here: the app builds the view with `FamilyHouseView()` (the convenience init below), and any
    /// other way in (NSButton's own initializers) lands here too, so the button always has its action.
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
        allowedTouchTypes = [.direct]
        onScreen = { [weak self] in self?.window != nil }
    }

    required init?(coder: NSCoder) { fatalError("FamilyHouseView is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    }

    deinit { timer?.invalidate() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        sync()
    }

    // MARK: Open and close

    /// Opens (the clock on) when it is shown and not paused; closes (nothing left running) otherwise.
    func sync() {
        let show = !paused && onScreen()
        if show && !isOpen { open() } else if !show && isOpen { close() }
    }

    private func open() {
        isOpen = true
        openedAt = date()
        woke = false
        log("house: open at \(Int(bounds.width)) pt" + (asIdleScreen ? " (idle screen)" : "") + ", the house \(Int(layout.width)) pt wide")
        let t = Timer(timeInterval: 1.0 / Self.fps, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)          // a default-mode timer freezes while a touch is tracked
        timer = t
        needsDisplay = true
    }

    private func close() {
        isOpen = false
        timer?.invalidate(); timer = nil
        spotlight = nil; pressed = nil; zoomCache = nil
        tracker = HouseTapTracker()
        log("house: closed (\(framesDrawn) frames at \(Int(bounds.width)) pt)")
    }

    /// One frame (the preview calls this itself): the zoom closes by itself after a while.
    func tick() {
        guard isOpen, !paused else { return }
        let d = date()
        if let s = spotlight {
            if let c = s.closing, d.timeIntervalSince(c) > Self.zoomTime { spotlight = nil; zoomCache = nil }
            else if s.closing == nil, d.timeIntervalSince(s.touched) > Self.zoomHold { closeSpotlight() }
        }
        needsDisplay = true
    }

    // MARK: Geometry

    /// Where the house shows: the whole view, less the ‹ in game mode.
    var viewport: NSRect {
        asIdleScreen ? bounds : NSRect(x: HouseArt.backWidth, y: 0, width: max(0, bounds.width - HouseArt.backWidth), height: bounds.height)
    }

    var layout: HouseLayout {
        let w = viewport.width
        if let l = layoutCache, abs(l.width - max(w, HousePlan.standard.naturalWidth)) < 0.01 { return l }
        let l = HousePlan.standard.layout(width: w)
        layoutCache = l
        return l
    }

    /// How far along the house the view is looking (0 when the whole house fits).
    func pan(at d: Date) -> CGFloat {
        let range = layout.width - viewport.width
        guard range > 0.5 else { return 0 }
        let t = d.timeIntervalSince(openedAt == .distantPast ? d : openedAt)
        // snapped finer than a device pixel (1/16 pt): close enough that blitting still looks crisp, but the drift
        // is this slow, so rounding to a whole device pixel (0.5 pt) would otherwise make each snap read as a
        // momentary 30 pt/s jump once a frame instead of the smooth few-pt/s drift it actually is
        let snapped = (range * CGFloat(0.5 - 0.5 * cos(2 * .pi * t / Self.panPeriod)) * 16).rounded() / 16
        return min(max(snapped, 0), range)
    }

    /// The house's x under a view x.
    func houseX(_ x: CGFloat, at d: Date) -> CGFloat { x - viewport.minX + pan(at: d) }

    func spotlightAt(houseX x: CGFloat) -> HouseSpotlight? {
        let L = layout
        if let r = L.room(at: x) { return .room(r) }
        if x >= L.sea.minX && x < L.sea.maxX { return .sea }
        return nil
    }

    /// The rectangle a spotlight's room covers in the house (the sea: its stretch).
    func spotRect(_ s: HouseSpotlight) -> NSRect {
        let L = layout
        switch s {
        case .room(let r): return (L.rooms[r] ?? .zero).insetBy(dx: -HousePlan.wall / 2, dy: 0)
        case .sea: return L.sea
        }
    }

    /// The zoom at a moment: 0 (none) ... 1 (all the way in).
    func zoomProgress(at d: Date) -> CGFloat {
        guard let s = spotlight else { return 0 }
        if let c = s.closing { return 1 - HouseArt.ease(CGFloat(d.timeIntervalSince(c) / Self.zoomTime)) }
        return HouseArt.ease(CGFloat(d.timeIntervalSince(s.at) / Self.zoomTime))
    }

    /// Where the zoomed room sits in the view (x) and how big, at full zoom: centred on itself, kept inside the view,
    /// and on the side that leaves the card room.
    func zoomFrame(_ s: HouseSpotlight, at d: Date) -> (rect: NSRect, shift: CGFloat) {
        let r = spotRect(s)
        let vp = viewport
        let p = pan(at: d)
        let midView = r.midX - p + vp.minX
        let w = r.width * Self.zoom
        var x0 = midView - w / 2
        x0 = min(vp.maxX - w - 1, max(vp.minX + 1, x0))
        return (NSRect(x: x0, y: 0, width: w, height: bounds.height), x0 + w / 2 - midView)
    }

    // MARK: Taps (touch-down and drag when the bar sends touches; the release always)

    override func touchesBegan(with event: NSEvent) {
        super.touchesBegan(with: event)
        let list = event.touches(matching: .began, in: self).map { (x: $0.location(in: self).x, id: Self.identity($0)) }
        touchDown(list)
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

    private var clock: Double { date().timeIntervalSinceReferenceDate }

    /// Fingers landed (the preview calls this directly): the room under the finger lights up.
    func touchDown(_ list: [(x: CGFloat, id: AnyHashable?)]) {
        guard !list.isEmpty else { return }
        if !Self.sawTouchDown { Self.sawTouchDown = true; log("house: touch-down input works") }
        onTouch?()
        if paused { paused = false }
        for t in list { tracker.down(x: t.x, at: clock, id: t.id) }
        if !asIdleScreen, let x = list.last?.x { press(atX: x) }
        needsDisplay = true
    }

    /// Fingers moved (a drag): the light follows, room by room, with a light tick on the trackpad at each new room.
    func touchMoved(_ list: [(x: CGFloat, id: AnyHashable?)]) {
        guard !list.isEmpty else { return }
        for t in list { tracker.moved(x: t.x, id: t.id, at: clock) }
        if !asIdleScreen, let x = list.last?.x {
            let before = pressed
            press(atX: x)
            if pressed != before, pressed != nil { onHaptic?(false) }
        }
        needsDisplay = true
    }

    /// Fingers lifted (the preview calls this directly): the tap acts where the finger lifted.
    func touchUp(_ list: [(x: CGFloat, id: AnyHashable?)], cancelled: Bool) {
        for t in list {
            if let x = tracker.up(x: t.x, id: t.id, at: clock, cancelled: cancelled) { act(atX: x) }
        }
        if tracker.touches.allSatisfy({ $0.endedAt != nil }) { pressed = nil }
        needsDisplay = true
    }

    @objc private func tapped() {
        let e = NSApp.currentEvent
        let x = Self.x(of: e, in: self)
        if x == nil && !toldNoPosition {
            toldNoPosition = true
            log("house: a tap without a position (event type \(e.map { String($0.type.rawValue) } ?? "none"))")
        }
        release(atX: x)
    }

    /// The button's action: a tap ended at x (nil: the bar did not say where). The preview calls this directly.
    func release(atX x: CGFloat?) {
        onTouch?()
        if paused { paused = false }
        let r = tracker.release(x: x, at: clock)
        pressed = nil
        guard !r.handled else { return }                                 // a touch already did it
        if asIdleScreen { wake(); return }                               // anywhere, even without a position
        guard let ax = r.x else { return }
        act(atX: ax)
    }

    private func press(atX x: CGFloat) {
        guard x >= viewport.minX else { pressed = nil; return }
        pressed = spotlightAt(houseX: houseX(x, at: date()))
    }

    private func wake() {
        guard !woke else { return }
        woke = true
        log("house: woke from the idle screen")
        onWake?()
    }

    /// A tap at x, by whichever path got here first.
    private func act(atX x: CGFloat) {
        let d = date()
        if asIdleScreen { wake(); return }
        if x < HouseArt.backWidth {
            spotlight = nil; zoomCache = nil
            if isOpen { close() }
            onExit?()
            return
        }
        let hx = houseX(x, at: d)
        if let s = spotlight, s.closing == nil {
            let (zr, shift) = zoomFrame(s.what, at: d)
            if zr.contains(NSPoint(x: x, y: zr.midY)) {
                // in the zoomed room: on someone, their own move; elsewhere, back out
                if case .room(let room) = s.what, let m = person(atViewX: x, in: room, shift: shift, at: d) {
                    signatures[m] = d
                    spotlight?.touched = d
                    onHaptic?(false)
                    log("house: \(m.rawValue)'s move")
                } else {
                    closeSpotlight()
                }
                needsDisplay = true
                return
            }
        }
        if let target = spotlightAt(houseX: hx) { openSpotlight(target, at: d) } else { closeSpotlight() }
        needsDisplay = true
    }

    /// Who is under a view x in the zoomed room (nil: nobody within reach).
    private func person(atViewX x: CGFloat, in room: HouseRoom, shift: CGFloat, at d: Date) -> FamilyMember? {
        let r = spotRect(.room(room))
        let p = pan(at: d)
        let center = r.midX - p + viewport.minX + shift
        let hx = (x - center) / Self.zoom + r.midX            // back to the house's own x
        let s = HouseState(date: d)
        let figs = HouseArt.figures(s, layout, signatures: signatures).filter { $0.room == (room == .ahmad ? s.montrealRoom : room) && $0.alpha > 0.5 }
        return figs.min { abs($0.x - hx) < abs($1.x - hx) }.flatMap { abs($0.x - hx) < 9 ? $0.member : nil }
    }

    private func openSpotlight(_ s: HouseSpotlight, at d: Date) {
        let label: String
        switch s { case .room(let r): label = r.rawValue; case .sea: label = "the sea" }
        log("house: zoom on \(label)")
        onHaptic?(false)
        let wasOpen = spotlight != nil && spotlight?.closing == nil
        spotlight = (s, wasOpen ? d.addingTimeInterval(-Self.zoomTime * 0.6) : d, nil, d)
        zoomCache = nil
    }

    private func closeSpotlight() {
        guard let s = spotlight, s.closing == nil else { return }
        spotlight?.closing = date()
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

    // MARK: What the zoomed card says

    /// The card's lines: the room (with Montreal's time for Ahmad's), then who is doing what.
    func card(_ what: HouseSpotlight, at d: Date) -> (title: String, line: String) {
        let s = HouseState(date: d)
        switch what {
        case .sea:
            let b = TwoCities.clock(d, in: HouseSchedule.beirut), m = TwoCities.clock(d, in: HouseSchedule.montreal)
            return ("Beirut \(b)  ·  Montreal \(m)", "\(TwoCities.apartLabel(at: d))  ·  \(TwoCities.distanceLabel)")
        case .room(let slot):
            let room = slot == .ahmad ? s.montrealRoom : slot
            var title = room.title
            if room.inMontreal { title += "  ·  Montreal \(TwoCities.clock(d, in: HouseSchedule.montreal))" }
            var groups: [(names: [String], what: String)] = []
            for m in s.people(in: room) {
                let c = HouseSchedule.caption(s.doing(m), at: d)
                if let i = groups.firstIndex(where: { $0.what == c }) { groups[i].names.append(m.name) } else { groups.append(([m.name], c)) }
            }
            if room == .loulou && s.act(.loulou) == .away { groups.append((["Loulou"], "at the hospital")) }
            if groups.isEmpty { return (title, "nobody here right now") }
            let line = groups.map { g in
                let who = g.names.count > 1 ? g.names.dropLast().joined(separator: ", ") + " & " + g.names.last! : g.names[0]
                return "\(who) · \(g.what)"
            }.joined(separator: "     ")
            return (title, line)
        }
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
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let d = date()
        let s = HouseState(date: d)
        let L = layout
        let vp = viewport
        let p = pan(at: d)
        let t = d.timeIntervalSinceReferenceDate
        let figs = HouseArt.figures(s, L, signatures: signatures)

        NSColor.black.setFill(); bounds.fill()
        g.saveGState()
        g.clip(to: vp)
        g.translateBy(x: vp.minX - p, y: 0)
        drawHouse(s, L, figs, t: t, g)
        g.restoreGState()

        // a finger on a room: it glows
        if let pr = pressed, spotlight == nil || spotlight?.closing != nil {
            let r = spotRect(pr).offsetBy(dx: vp.minX - p, dy: 0).intersection(vp)
            if !r.isEmpty {
                NSColor.white.withAlphaComponent(0.10).setFill(); r.fill()
                let rim = NSBezierPath(roundedRect: r.insetBy(dx: 0.6, dy: 0.6), xRadius: 2.5, yRadius: 2.5)
                rim.lineWidth = 1.2; NSColor.white.withAlphaComponent(0.85).setStroke(); rim.stroke()
            }
        }
        if let sp = spotlight { drawSpotlight(sp.what, s, L, figs, at: d, t: t, g) }
        if !asIdleScreen { GameMenuArt.drawBack(in: NSRect(x: 0, y: 0, width: HouseArt.backWidth, height: 30)) }
    }

    /// The house in its own coordinates, from the cached layers when it can.
    private func drawHouse(_ s: HouseState, _ L: HouseLayout, _ figs: [HouseFigure], t: Double, _ g: CGContext) {
        guard cachesLayers else {
            HouseArt.drawBack(s, L); HouseArt.drawSeaAndPlane(s, L, t: t); HouseArt.drawFigures(figs, s, L)
            HouseArt.drawFront(s, L); HouseArt.drawMovingFront(s, L, figs, t: t); HouseArt.drawLights(s, L); HouseArt.drawGlows(s, L, figs, t: t)
            return
        }
        let scale = TwoCitiesArt.cacheScale(context: g, window: window)
        let key = s.stillKey + "|\(Int(L.width))"
        if cache?.key != key || cache?.scale != scale {
            let w = L.width
            if let back = TwoCitiesArt.cachedImage(width: w, height: 30, scale: scale, { HouseArt.drawBack(s, L) }),
               let front = TwoCitiesArt.cachedImage(width: w, height: 30, scale: scale, { HouseArt.drawFront(s, L) }),
               let lights = TwoCitiesArt.cachedImage(width: w, height: 30, scale: scale, { HouseArt.drawLights(s, L) }) {
                cache = (key, scale, back, front, lights)
                layerRedraws += 1
            } else { cache = nil }
        }
        guard let c = cache else { cachesLayers = false; drawHouse(s, L, figs, t: t, g); cachesLayers = true; return }
        let full = NSRect(x: 0, y: 0, width: L.width, height: 30)
        TwoCitiesArt.drawLayerImage(c.back, in: full, scale: c.scale)
        HouseArt.drawSeaAndPlane(s, L, t: t)
        HouseArt.drawFigures(figs, s, L)
        TwoCitiesArt.drawLayerImage(c.front, in: full, scale: c.scale)
        HouseArt.drawMovingFront(s, L, figs, t: t)
        TwoCitiesArt.drawLayerImage(c.lights, in: full, scale: c.scale)
        HouseArt.drawGlows(s, L, figs, t: t)
    }

    /// The zoomed room over the dimmed house, and its card.
    private func drawSpotlight(_ what: HouseSpotlight, _ s: HouseState, _ L: HouseLayout, _ figs: [HouseFigure], at d: Date, t: Double, _ g: CGContext) {
        let k = zoomProgress(at: d)
        guard k > 0.001 else { return }
        let vp = viewport
        let p = pan(at: d)
        let r = spotRect(what)
        let (_, shift) = zoomFrame(what, at: d)
        let z = 1 + (Self.zoom - 1) * k
        let midView = r.midX - p + vp.minX
        let cx = midView + shift * k
        // dim the rest
        g.saveGState(); g.clip(to: vp)
        NSColor(srgbRed: 0.04, green: 0.02, blue: 0.10, alpha: 0.62 * k).setFill(); vp.fill()
        g.restoreGState()
        // the room, bigger: house x -> cx + (x - r.midX) * z, y -> F + (y - F) * z
        let F = HouseArt.F
        let zr = NSRect(x: cx - r.width * z / 2, y: 0, width: r.width * z, height: bounds.height).intersection(vp)
        g.saveGState()
        g.clip(to: zr)
        g.translateBy(x: cx, y: F); g.scaleBy(x: z, y: z); g.translateBy(x: -r.midX, y: -F)
        let roomFigs = figs.filter { r.insetBy(dx: -2, dy: 0).contains(NSPoint(x: $0.x, y: 15)) }
        if cachesLayers, let c = cache {
            let fullRect = NSRect(x: 0, y: 0, width: L.width, height: 30)
            g.interpolationQuality = .high
            // the zoomed stills, drawn at the zoom's own resolution
            let zkey = (cache?.key ?? "") + "|\(what)"
            let scale = TwoCitiesArt.cacheScale(context: g, window: window)
            if zoomCache?.key != zkey || zoomCache?.scale != scale {
                let zw = r.width + 4, zx = r.minX - 2
                func img(_ body: @escaping () -> Void) -> CGImage? {
                    TwoCitiesArt.cachedImage(width: zw, height: 30, scale: scale * Self.zoom) {
                        NSGraphicsContext.current?.cgContext.translateBy(x: -zx, y: 0); body()
                    }
                }
                if let b = img({ HouseArt.drawBack(s, L) }), let f = img({ HouseArt.drawFront(s, L) }), let l = img({ HouseArt.drawLights(s, L) }) {
                    zoomCache = (zkey, scale, NSRect(x: zx, y: 0, width: zw, height: 30), b, f, l)
                }
            }
            if let zc = zoomCache {
                TwoCitiesArt.drawLayerImage(zc.back, in: zc.rect, scale: scale * Self.zoom)
                HouseArt.drawSeaAndPlane(s, L, t: t)
                HouseArt.drawFigures(roomFigs, s, L)
                TwoCitiesArt.drawLayerImage(zc.front, in: zc.rect, scale: scale * Self.zoom)
                HouseArt.drawMovingFront(s, L, figs, t: t)
                TwoCitiesArt.drawLayerImage(zc.lights, in: zc.rect, scale: scale * Self.zoom)
            } else {
                TwoCitiesArt.drawLayerImage(c.back, in: fullRect, scale: c.scale)
                HouseArt.drawFigures(roomFigs, s, L)
                TwoCitiesArt.drawLayerImage(c.front, in: fullRect, scale: c.scale)
                TwoCitiesArt.drawLayerImage(c.lights, in: fullRect, scale: c.scale)
            }
        } else {
            HouseArt.drawBack(s, L); HouseArt.drawSeaAndPlane(s, L, t: t); HouseArt.drawFigures(roomFigs, s, L)
            HouseArt.drawFront(s, L); HouseArt.drawMovingFront(s, L, figs, t: t); HouseArt.drawLights(s, L)
        }
        HouseArt.drawGlows(s, L, roomFigs, t: t)
        g.restoreGState()
        NSColor.white.withAlphaComponent(0.55 * k).setStroke()
        let rim = NSBezierPath(rect: zr.insetBy(dx: 0.4, dy: 0.4)); rim.lineWidth = 0.8; rim.stroke()
        // the card beside it, on the side with more room
        let left = NSRect(x: vp.minX, y: 0, width: max(0, zr.minX - vp.minX), height: 30)
        let right = NSRect(x: zr.maxX, y: 0, width: max(0, vp.maxX - zr.maxX), height: 30)
        let side = left.width > right.width ? left : right
        guard side.width > 60 else { return }
        let (title, line) = card(what, at: d)
        let box = side.insetBy(dx: 6, dy: 0)
        func fitted(_ text: String, size: CGFloat, weight: NSFont.Weight, color: NSColor) -> NSAttributedString {
            var sz = size
            while sz > 6.5 {
                let a = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: sz, weight: weight), .foregroundColor: color])
                if a.size().width <= box.width { return a }
                sz -= 0.5
            }
            return NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: sz, weight: weight), .foregroundColor: color])
        }
        let a = fitted(title, size: 10.5, weight: .semibold, color: NSColor.white.withAlphaComponent(k))
        let b = fitted(line, size: 9.5, weight: .medium, color: NSColor(srgbRed: 1.0, green: 0.86, blue: 0.62, alpha: k))
        let x = side == left ? box.maxX - max(a.size().width, b.size().width) : box.minX
        TwoCitiesArt.drawText(a, at: NSPoint(x: x, y: 2.6))
        TwoCitiesArt.drawText(b, at: NSPoint(x: x, y: 15.6))
    }
}
