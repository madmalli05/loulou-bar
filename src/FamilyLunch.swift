import Cocoa

// ===========================================================================
// SUNDAY LUNCH: the whole bar is one long table on the family's balcony in Beirut. A vine and jasmine overhead, the
// house's triple arch behind the family, the city's rooftops (water tanks, solar heaters, laundry) and the sea behind
// the wrought-iron railing, the mountains coming down to the bay; on the table, far too much food (tabbouleh, hummus,
// fattoush, kibbeh, warak enab, riz a djej, the big pot of mloukhiyeh, Baba's mashawi, bread, pickles, lemonade...).
//
//   SundayLunchScene  the moment (MomentScene, 14 s, the app plays it on Sundays at lunchtime): Mama brings the riz a
//                     djej, Ahmad carries the giant pot out and flexes, Baba grills at the end and brings the mashawi,
//                     Yasso flips her curls, Loulou arrives late with a tray of knafeh and everyone cheers, a dish passes
//                     hand to hand down the table, Baba laughs, and they all raise their lemonade: "Sahtein!".
//   SundayLunchView   the same lunch that keeps going (BarGame, ‹ exits): a tap on someone makes them do their own move
//                     (Ahmad flexes, Yasso flips her curls, Baba laughs, Mama waves, Loulou fixes her ponytail); a tap
//                     on a dish has it passed hand to hand down the table; a DRAG slides a dish along the table to
//                     whoever she likes; a tap on the grill makes the coals flare; elsewhere Mama brings more food (the
//                     left) or everyone toasts (the right). Left alone for a while, Mama brings the coffee and the
//                     family dozes off in their chairs: a still picture, no timer, until she touches the bar again.
//
//   LunchLayout       where everyone sits, the door, the grill, the table: from the bar's width (572 ... 1000 pt)
//   LunchStage        the script (pure, no clock of its own): who does what when, where every dish is
//   LunchArt          pure drawing; the still layers (sky and sea, the balcony, the table) are cached at >= 2x
//
// The family is FamilyArt's (src/FamilyArt.swift). Everything is drawn TOP-DOWN (y grows downward), like every view on
// the bar; the soles are at y = 29.4, the table top at 20.8 (FamilyArt.tableHeight above the floor).
// ===========================================================================

// MARK: - Small helpers

fileprivate func lc(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}
fileprivate func lmix(_ a: NSColor, _ b: NSColor, _ t: CGFloat) -> NSColor {
    guard let x = a.usingColorSpace(.sRGB), let y = b.usingColorSpace(.sRGB) else { return a }
    let k = max(0, min(1, t))
    return NSColor(srgbRed: x.redComponent + (y.redComponent - x.redComponent) * k,
                   green: x.greenComponent + (y.greenComponent - x.greenComponent) * k,
                   blue: x.blueComponent + (y.blueComponent - x.blueComponent) * k,
                   alpha: x.alphaComponent + (y.alphaComponent - x.alphaComponent) * k)
}
/// Deterministic noise, 0 ..< 1.
fileprivate func lnoise(_ a: Int, _ b: Int) -> CGFloat {
    var h = UInt32(truncatingIfNeeded: a &* 73856093 ^ b &* 19349663 &+ 0x7F4A7C15)
    h ^= h >> 13; h = h &* 0x5bd1e995; h ^= h >> 15
    return CGFloat(h % 10000) / 10000
}
fileprivate func lease(_ x: CGFloat) -> CGFloat { let k = min(1, max(0, x)); return k * k * (3 - 2 * k) }
fileprivate func lP(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
fileprivate func lmixP(_ a: CGPoint, _ b: CGPoint, _ k: CGFloat) -> CGPoint { lP(a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k) }
fileprivate func lS(_ x: Double) -> CGFloat { CGFloat(sin(x)) }

// MARK: - Where everything is

/// The balcony laid out for one width. The family sits close (so a plate really goes from hand to hand: the seats are
/// as far apart as two neighbours can reach), in front of the house's triple arch, the door between Mama and Loulou,
/// Baba at the end by his grill; the table runs the whole bar.
struct LunchLayout: Equatable {
    /// Left to right at the table.
    static let order: [FamilyMember] = [.yasso, .mama, .loulou, .ahmad, .baba]
    /// Seats from Yasso's, in points: each pair a little closer than their two arms reach at shoulder height (from
    /// the middle of the body, with LunchStage's safety margin: Yasso 10.5 pt, Mama 11.3, Loulou 11.6, Ahmad 13.4,
    /// Baba 12.3), so a plate really goes from one hand into the other.
    static let seatOffsets: [CGFloat] = [0, 22, 45, 70, 95.5]
    static let doorOffset: CGFloat = 33.5
    static let grillOffset: CGFloat = 124
    static let height: CGFloat = 30

    let width: CGFloat
    /// Where the scene starts: 28 in the view (the ‹ is in the first 28 pt), 0 in the moment.
    let left: CGFloat
    /// Yasso's seat; everyone else's follows from it.
    let origin: CGFloat

    init(width: CGFloat, left: CGFloat) {
        self.width = max(width, 200)
        self.left = left
        // the family's stretch, Yasso's curls to the grill's far end, in the middle of the room the bar gives
        let spanL: CGFloat = -12, spanR = Self.grillOffset + 14
        origin = ((left + self.width) / 2 - (spanL + spanR) / 2).rounded()
    }

    func seat(_ m: FamilyMember) -> CGFloat { origin + Self.seatOffsets[Self.order.firstIndex(of: m)!] }
    var door: CGFloat { origin + Self.doorOffset }
    var grill: CGFloat { origin + Self.grillOffset }
    /// The house wall behind the family: from left of Yasso to just past Baba.
    var facade: ClosedRange<CGFloat> { (origin - 30)...(origin + 110) }
    /// The table: the whole bar, a little in from both ends.
    var table: ClosedRange<CGFloat> { (left + 2.5)...(width - 2.5) }
    /// The stretch of table where the family's own (moving) dishes are; the rest is set once and cached.
    var familyTable: ClosedRange<CGFloat> { (origin - 34)...(grill + 13) }

    /// Which way each one faces at the table: the three on the left look right, Ahmad and Baba look left.
    static func facing(_ m: FamilyMember) -> CGFloat { (m == .ahmad || m == .baba) ? -1 : 1 }
    /// Left and right neighbours at the table.
    static func neighbour(_ m: FamilyMember, _ side: CGFloat) -> FamilyMember? {
        let i = order.firstIndex(of: m)! + (side < 0 ? -1 : 1)
        return order.indices.contains(i) ? order[i] : nil
    }
}

// MARK: - The food

/// Everything on the table. Each one is drawn with its base (where it sits on the table) at a point.
enum LunchDish: String, CaseIterable {
    case hummus, tabbouleh, riz, coffee, fattoush, kibbeh, warak, mloukhiyeh, mashawi, knafeh
    case bread, pickles, olives, fries, labneh, veggies, jug, fruit, plate, glass, babaGhanouj

    /// Half its width, in points.
    var halfWidth: CGFloat {
        switch self {
        case .hummus: return 3.6
        case .tabbouleh: return 3.2
        case .riz: return 4.8
        case .coffee: return 4.8
        case .fattoush: return 4.1
        case .kibbeh: return 4.0
        case .warak: return 3.9
        case .mloukhiyeh: return 5.6
        case .mashawi: return 5.6
        case .knafeh: return 4.6
        case .bread: return 3.9
        case .pickles: return 2.5
        case .olives: return 2.3
        case .fries: return 3.6
        case .labneh: return 3.2
        case .veggies: return 3.9
        case .jug: return 2.9
        case .fruit: return 3.9
        case .plate: return 2.4
        case .glass: return 1.0
        case .babaGhanouj: return 3.3
        }
    }
    /// How high it stands above the table.
    var height: CGFloat {
        switch self {
        case .mloukhiyeh: return 5.8
        case .jug: return 7.0
        case .coffee: return 4.6
        case .tabbouleh, .fattoush, .fruit: return 4.3
        case .riz, .bread, .veggies: return 3.7
        case .hummus, .warak, .kibbeh, .mashawi, .fries, .babaGhanouj: return 2.9
        case .pickles, .olives, .labneh, .knafeh: return 2.2
        case .plate: return 1.0
        case .glass: return 2.7
        }
    }
    /// Steams while it is out (the pot, the rice, the grill).
    var hot: Bool { self == .mloukhiyeh || self == .riz || self == .mashawi || self == .coffee }
}

// MARK: - The art

enum LunchArt {

    static let height: CGFloat = 30
    /// Where everyone's soles are.
    static let floorY: CGFloat = 29.4
    /// The table top (what the family's eat pose leans on).
    static var tableTop: CGFloat { floorY - FamilyArt.tableHeight }
    /// The tablecloth's hem: below it, the chair legs and everyone's shoes.
    static let hem: CGFloat = 26.1
    static let horizon: CGFloat = 10.6
    static let railTop: CGFloat = 15.4
    /// The pergola's beam along the top.
    static let beam: CGFloat = 1.35

    static let ink = FamilyArt.ink

    // MARK: Paint helpers

    private static var gradients: [String: CGGradient] = [:]
    private static func cg(_ colors: [NSColor], _ locs: [CGFloat]? = nil) -> CGGradient {
        let key = colors.map { c -> String in
            let s = c.usingColorSpace(.sRGB) ?? c
            return String(format: "%.3f,%.3f,%.3f,%.3f", s.redComponent, s.greenComponent, s.blueComponent, s.alphaComponent)
        }.joined(separator: "|") + (locs.map { $0.map { String(format: "%.2f", $0) }.joined(separator: ",") } ?? "")
        if let g = gradients[key] { return g }
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors.map { $0.cgColor } as CFArray, locations: locs)!
        if gradients.count > 300 { gradients.removeAll() }
        gradients[key] = g
        return g
    }
    /// A vertical gradient inside a path (top colour at the top of its bounds).
    static func vgrad(_ path: NSBezierPath, _ top: NSColor, _ bottom: NSColor) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let b = path.bounds
        g.saveGState(); path.addClip()
        g.drawLinearGradient(cg([top, bottom]), start: lP(0, b.minY), end: lP(0, b.maxY), options: [])
        g.restoreGState()
    }
    static func vgrad(_ r: NSRect, _ colors: [NSColor], _ locs: [CGFloat]? = nil) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState(); g.clip(to: r)
        g.drawLinearGradient(cg(colors, locs), start: lP(0, r.minY), end: lP(0, r.maxY), options: [])
        g.restoreGState()
    }
    /// Filled (with a gradient if `bottom`) and outlined in the family's ink.
    static func inked(_ path: NSBezierPath, _ top: NSColor, _ bottom: NSColor? = nil, line: CGFloat = 0.5) {
        if let bottom { vgrad(path, top, bottom) } else { top.setFill(); path.fill() }
        ink.setStroke(); path.lineWidth = line; path.lineJoinStyle = .round; path.stroke()
    }
    static func oval(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn: NSRect(x: c.x - rx, y: c.y - ry, width: 2 * rx, height: 2 * ry))
    }
    static func dot(_ c: CGPoint, _ r: CGFloat) -> NSBezierPath { oval(c, r, r) }
    static func line(_ a: CGPoint, _ b: CGPoint, _ w: CGFloat, _ color: NSColor, cap: NSBezierPath.LineCapStyle = .round) {
        let p = NSBezierPath(); p.move(to: a); p.line(to: b); p.lineWidth = w; p.lineCapStyle = cap
        color.setStroke(); p.stroke()
    }
    /// The doctor's four-point sparkle.
    static func sparkle(_ c: CGPoint, _ r: CGFloat, color: NSColor = lc(255, 237, 128), alpha: CGFloat = 1) {
        guard r > 0.05, alpha > 0.01 else { return }
        let s = NSBezierPath(), k: CGFloat = 0.12
        s.move(to: lP(c.x, c.y - r))
        s.curve(to: lP(c.x + r, c.y), controlPoint1: lP(c.x + k * r, c.y - k * r), controlPoint2: lP(c.x + k * r, c.y - k * r))
        s.curve(to: lP(c.x, c.y + r), controlPoint1: lP(c.x + k * r, c.y + k * r), controlPoint2: lP(c.x + k * r, c.y + k * r))
        s.curve(to: lP(c.x - r, c.y), controlPoint1: lP(c.x - k * r, c.y + k * r), controlPoint2: lP(c.x - k * r, c.y + k * r))
        s.curve(to: lP(c.x, c.y - r), controlPoint1: lP(c.x - k * r, c.y - k * r), controlPoint2: lP(c.x - k * r, c.y - k * r))
        color.withAlphaComponent(alpha).setFill(); s.fill()
    }

    // MARK: Palette

    static let skyTop = lc(92, 156, 226), skyLow = lc(198, 228, 246)
    static let seaFar = lc(126, 186, 226), seaNear = lc(36, 112, 182)
    static let stone = lc(230, 198, 146), stoneLight = lc(242, 218, 174), stoneDark = lc(196, 160, 110)
    static let iron = lc(58, 46, 78)
    static let wood = lc(150, 98, 60), woodDark = lc(104, 64, 40), woodLight = lc(190, 136, 86)
    static let leaf = lc(92, 164, 72), leafDark = lc(52, 118, 54), leafLight = lc(150, 204, 98)
    static let cloth = lc(252, 248, 238), clothShade = lc(232, 224, 208)
    static let lebRed = lc(214, 40, 52), lebGreen = lc(26, 150, 80), gold = lc(250, 196, 70)
    static let terracotta = lc(196, 102, 64), terracottaDark = lc(150, 70, 44)
    static let lemonade = lc(255, 236, 150), lemonadeDeep = lc(246, 212, 96)

    // MARK: 1. Sky, mountains and sea (cached)

    static func drawSky(_ L: LunchLayout) {
        let W = L.width
        vgrad(NSRect(x: 0, y: 0, width: W, height: horizon + 0.5), [skyTop, lc(140, 192, 238), skyLow], [0, 0.55, 1])
        // a few soft clouds
        var x: CGFloat = 30 + lnoise(3, 1) * 40
        var k = 0
        while x < W {
            let y = 3.4 + lnoise(k, 5) * 3.2, w = 9 + lnoise(k, 7) * 12
            cloud(lP(x, y), w, NSColor.white.withAlphaComponent(0.72))
            x += 70 + lnoise(k, 9) * 90; k += 1
        }
        // the mountains coming down to the bay on the left, hazy; a village or two, Harissa's white statue on a peak
        let m0 = L.left, m1 = L.left + max(150, W * 0.40)
        func ridge(_ k: Int, top: CGFloat, color: NSColor, seed: Int) -> NSBezierPath {
            let p = NSBezierPath()
            p.move(to: lP(m0 - 2, horizon + 0.4))
            var x = m0 - 2
            while x <= m1 + 30 {
                let f = (x - m0) / (m1 - m0)                       // 0 at the left ... 1 where they meet the sea
                let h = (1 - lease(f)) * (horizon - top) * (0.82 + 0.18 * sin(x * 0.07 + CGFloat(seed)))
                    + lnoise(Int(x / 3), seed) * 0.6
                p.line(to: lP(x, horizon - max(0, h)))
                x += 3
            }
            p.line(to: lP(m1 + 30, horizon + 0.4)); p.close()
            color.setFill(); p.fill()
            return p
        }
        _ = ridge(0, top: 3.6, color: lc(150, 168, 206), seed: 1)
        _ = ridge(1, top: 5.6, color: lc(128, 150, 192), seed: 4)
        // villages: little white houses with red roofs on the slopes
        for i in 0..<Int((m1 - m0) / 9) {
            let vx = m0 + 6 + CGFloat(i) * 9 + lnoise(i, 21) * 4
            let f = (vx - m0) / (m1 - m0)
            let y = horizon - (1 - lease(f)) * (horizon - 5.6) * 0.55 - lnoise(i, 23) * 1.2
            guard y < horizon - 0.8 else { continue }
            lc(244, 240, 232).setFill(); NSRect(x: vx, y: y, width: 0.9, height: 0.7).fill()
            lc(206, 106, 84).setFill(); NSRect(x: vx, y: y - 0.25, width: 0.9, height: 0.3).fill()
        }
        // Our Lady of Lebanon at Harissa, over the bay
        let hx = m0 + (m1 - m0) * 0.5
        let hy = horizon - (1 - lease(0.5)) * (horizon - 5.6) * 0.93
        lc(236, 236, 240).setFill()
        NSRect(x: hx - 0.5, y: hy - 1.2, width: 1.0, height: 1.3).fill()
        NSBezierPath(ovalIn: NSRect(x: hx - 0.3, y: hy - 2.2, width: 0.6, height: 0.8)).fill()
        // the sea
        vgrad(NSRect(x: 0, y: horizon, width: W, height: height - horizon), [seaFar, lc(70, 146, 206), seaNear], [0, 0.35, 1])
        lc(255, 255, 255, 0.55).setFill(); NSRect(x: 0, y: horizon, width: W, height: 0.3).fill()
        // gentle lighter swell lines
        for i in 0..<Int(W / 7) {
            let y = horizon + 1.0 + lnoise(i, 31) * 9
            let w = 2 + lnoise(i, 33) * 5
            lc(255, 255, 255, 0.10 + 0.12 * lnoise(i, 35)).setFill()
            NSRect(x: CGFloat(i) * 7 + lnoise(i, 37) * 5, y: y, width: w, height: 0.3).fill()
        }
        // the Pigeon Rocks of Raouche, far off in the sea on the right
        if let g = NSGraphicsContext.current?.cgContext {
            g.saveGState()
            let rx = W - max(36, W * 0.09)
            g.translateBy(x: rx, y: horizon + 3.0); g.scaleBy(x: 0.42, y: 0.42)
            TwoCitiesArt.drawPigeonRocks(x: 0, n: 0.05, t: 0, base: 0)
            g.restoreGState()
        }
    }

    static func cloud(_ c: CGPoint, _ w: CGFloat, _ color: NSColor) {
        color.setFill()
        let h = w * 0.34
        let p = NSBezierPath(roundedRect: NSRect(x: c.x - w / 2, y: c.y - h * 0.15, width: w, height: h * 0.55), xRadius: h * 0.27, yRadius: h * 0.27)
        p.append(oval(lP(c.x - w * 0.16, c.y - h * 0.15), w * 0.18, h * 0.42))
        p.append(oval(lP(c.x + w * 0.12, c.y - h * 0.3), w * 0.22, h * 0.55))
        p.fill()
    }

    // MARK: 2. The live sea: sparkles, boats, gulls

    static func drawSeaLife(_ L: LunchLayout, t: Double) {
        let W = L.width
        // the sun on the water: little glints that come and go
        for i in 0..<Int(W / 9) {
            let x = CGFloat(i) * 9 + lnoise(i, 41) * 8
            let y = horizon + 0.9 + lnoise(i, 43) * 5.2
            let ph = Double(lnoise(i, 45)) * 6.28, sp = 1.4 + Double(lnoise(i, 47)) * 1.8
            let a = max(0, sin(t * sp + ph)) * 0.85
            guard a > 0.05 else { continue }
            NSColor.white.withAlphaComponent(a).setFill()
            NSRect(x: x, y: y, width: 0.9 + 0.6 * lnoise(i, 49), height: 0.32).fill()
        }
        // a white sailboat and a blue fishing boat drift across; a ship far out on the horizon
        let span = W + 40
        let sx = CGFloat((t * 1.6 + Double(W) * 0.3).truncatingRemainder(dividingBy: Double(span))) - 20
        sailboat(lP(sx, horizon + 3.4 + 0.15 * lS(t * 1.3)))
        let fx = W - CGFloat((t * 1.1 + Double(W) * 0.62).truncatingRemainder(dividingBy: Double(span))) + 20
        if let g = NSGraphicsContext.current?.cgContext {
            g.saveGState(); g.translateBy(x: fx, y: horizon + 5.4 + 0.2 * lS(t * 1.7))
            g.scaleBy(x: -0.8, y: 0.8)
            TwoCitiesArt.drawFishingBoat(at: .zero, tilt: 0.04 * lS(t * 1.7), n: 0)
            g.restoreGState()
        }
        let shx = CGFloat((t * 0.45 + Double(W) * 0.8).truncatingRemainder(dividingBy: Double(span))) - 20
        ship(lP(shx, horizon + 0.2))
        // gulls gliding along
        for k in 0..<3 {
            let speed = 7.0 + Double(k) * 2.3
            let gx = CGFloat((t * speed + Double(k) * 397).truncatingRemainder(dividingBy: Double(W + 120))) - 60
            let gy = 4.6 + CGFloat(k) * 1.6 + 0.7 * lS(t * 0.9 + Double(k))
            let flap = CGFloat(0.5 + 0.5 * sin(t * (5 + Double(k)) + Double(k)))
            TwoCitiesArt.drawBird(at: lP(gx, gy), flap: flap, color: lc(250, 250, 255, 0.95))
        }
    }

    static func sailboat(_ c: CGPoint) {
        let hull = NSBezierPath()
        hull.move(to: lP(c.x - 2.6, c.y - 0.4)); hull.line(to: lP(c.x + 2.8, c.y - 0.4)); hull.line(to: lP(c.x + 1.9, c.y + 0.6)); hull.line(to: lP(c.x - 2.0, c.y + 0.6)); hull.close()
        NSColor.white.setFill(); hull.fill()
        lc(30, 60, 120).setFill(); NSRect(x: c.x - 2.2, y: c.y + 0.2, width: 4.2, height: 0.3).fill()
        let sail = NSBezierPath()
        sail.move(to: lP(c.x + 0.1, c.y - 5.2)); sail.line(to: lP(c.x + 2.6, c.y - 0.8)); sail.line(to: lP(c.x + 0.1, c.y - 0.8)); sail.close()
        lc(255, 252, 244).setFill(); sail.fill()
        let jib = NSBezierPath()
        jib.move(to: lP(c.x - 0.3, c.y - 4.4)); jib.line(to: lP(c.x - 0.3, c.y - 0.8)); jib.line(to: lP(c.x - 2.2, c.y - 0.8)); jib.close()
        lc(238, 236, 230).setFill(); jib.fill()
    }

    static func ship(_ c: CGPoint) {
        lc(120, 128, 150).setFill()
        NSRect(x: c.x - 3.6, y: c.y - 0.9, width: 7.2, height: 0.9).fill()
        lc(214, 90, 70).setFill(); NSRect(x: c.x - 2.6, y: c.y - 1.8, width: 1.4, height: 0.9).fill()
        lc(70, 140, 190).setFill(); NSRect(x: c.x - 1.0, y: c.y - 1.8, width: 1.4, height: 0.9).fill()
        lc(240, 240, 244).setFill(); NSRect(x: c.x + 1.6, y: c.y - 2.3, width: 1.4, height: 1.4).fill()
    }

    // MARK: 3. The balcony: city, house, railing, chairs, vine, floor (cached)

    static func drawBalcony(_ L: LunchLayout) {
        drawCity(L)
        drawRailing(L)
        drawFacade(L)
        drawFloor(L)
        for m in LunchLayout.order { drawChair(x: L.seat(m), facing: LunchLayout.facing(m)) }
        drawPergola(L)
    }

    /// Beirut below the balcony: two rows of blocks, the far one hazed by the sea air; balconies, windows, water
    /// tanks, solar heaters, dishes and laundry on the roofs; a red-roofed old house, a church's bell tower, a mosque's
    /// dome and minaret, cypresses, a crane. Lower on the right, where the sea opens up.
    static func drawCity(_ L: LunchLayout) {
        let W = L.width
        let haze = lc(196, 222, 240)
        func lowness(_ x: CGFloat) -> CGFloat {                     // 0 tall downtown (left) ... 1 by the sea (right)
            lease((x - W * 0.45) / (W * 0.45))
        }
        let tones = [lc(246, 232, 206), lc(236, 210, 176), lc(240, 198, 170), lc(226, 226, 218), lc(250, 224, 190),
                     lc(222, 204, 184), lc(248, 240, 228), lc(232, 186, 160)]
        // the far row
        var x: CGFloat = -2, k = 0
        while x < W + 4 {
            let w = 3.5 + lnoise(k, 51) * 4.5
            let low = lowness(x)
            let top = horizon + 0.6 + low * 3.6 + lnoise(k, 53) * 2.6 - (lnoise(k, 55) < 0.12 && low < 0.5 ? 3.4 : 0)
            lmix(tones[k % tones.count], haze, 0.5).setFill()
            NSRect(x: x, y: top, width: w, height: height - top).fill()
            lmix(lc(120, 130, 150), haze, 0.55).setFill()
            var wy = top + 1.0
            while wy < 21 {
                var wx = x + 0.6
                while wx < x + w - 0.8 { NSRect(x: wx, y: wy, width: 0.55, height: 0.55).fill(); wx += 1.3 }
                wy += 1.6
            }
            x += w + 0.3; k += 1
        }
        // a crane over the city (Beirut always has one)
        let cx = W * 0.22 + 8
        lmix(lc(230, 170, 60), haze, 0.35).setStroke()
        let crane = NSBezierPath()
        crane.move(to: lP(cx, 17)); crane.line(to: lP(cx, horizon - 4.4)); crane.move(to: lP(cx - 4, horizon - 3.9)); crane.line(to: lP(cx + 9, horizon - 3.9))
        crane.move(to: lP(cx + 7, horizon - 3.9)); crane.line(to: lP(cx + 7, horizon - 1.2))
        crane.lineWidth = 0.4; crane.stroke()
        // the near row: bigger, warmer, every roof busy
        x = -3; k = 0
        let landmarks: [(CGFloat, Int)] = [(W * 0.12, 1), (W * 0.30, 2), (W * 0.83, 3)]
        while x < W + 4 {
            if let lm = landmarks.first(where: { x + 6 > $0.0 - 4 && x < $0.0 + 4 }) {
                let lx = lm.0
                switch lm.1 {
                case 1: mosque(lP(lx, 19.6))
                case 2: belltower(lP(lx, 19.6))
                default: oldHouse(lP(lx, 19.6))
                }
                x = lx + 6.6; k += 1; continue
            }
            let w = 4.2 + lnoise(k, 61) * 5.5
            let low = lowness(x)
            let top = horizon + 2.4 + low * 3.4 + lnoise(k, 63) * 3.0 - (lnoise(k, 65) < 0.18 && low < 0.6 ? 2.4 : 0)
            let tone = lmix(tones[(k * 3 + 1) % tones.count], haze, 0.12)
            tone.setFill()
            NSRect(x: x, y: top, width: w, height: height - top).fill()
            lmix(tone, lc(150, 120, 100), 0.18).setFill()
            NSRect(x: x + w - 0.8, y: top, width: 0.8, height: height - top).fill()            // the shaded side
            // floors: a pale balcony slab, windows and shutters
            var fy = top + 1.2, row = 0
            while fy < 21 {
                var wx = x + 0.7, c = 0
                while wx < x + w - 1.0 {
                    let open = lnoise(k * 31 + row, c) < 0.6
                    (open ? lc(84, 96, 120) : lc(110, 150, 120)).setFill()
                    NSRect(x: wx, y: fy, width: 0.75, height: 0.9).fill()
                    wx += 1.55; c += 1
                }
                lc(255, 252, 244, 0.9).setFill()
                NSRect(x: x - 0.2, y: fy + 1.0, width: w + 0.4, height: 0.32).fill()
                fy += 2.1; row += 1
            }
            // the roof: water tanks, a solar heater, a dish, an antenna, laundry
            let r1 = lnoise(k, 67), r2 = lnoise(k, 69), r3 = lnoise(k, 71)
            if r1 < 0.6 {
                lc(240, 240, 236).setFill(); NSRect(x: x + w * 0.18, y: top - 1.1, width: 1.4, height: 1.1).fill()
                lc(80, 120, 170).setFill(); NSRect(x: x + w * 0.18, y: top - 1.1, width: 1.4, height: 0.3).fill()
            }
            if r2 < 0.45 {
                lc(46, 52, 70).setFill()
                let p = NSBezierPath(); p.move(to: lP(x + w * 0.55, top)); p.line(to: lP(x + w * 0.55 + 2.0, top - 1.3)); p.line(to: lP(x + w * 0.55 + 2.3, top)); p.close(); p.fill()
                lc(236, 236, 232).setFill(); NSRect(x: x + w * 0.55 + 1.3, y: top - 1.9, width: 1.4, height: 0.6).fill()
            }
            if r3 < 0.3 {
                lc(230, 230, 236).setFill(); NSBezierPath(ovalIn: NSRect(x: x + w - 2.0, y: top - 1.3, width: 1.1, height: 1.1)).fill()
            } else if r3 > 0.8 {
                lc(90, 90, 100).setFill(); NSRect(x: x + w * 0.4, y: top - 2.6, width: 0.22, height: 2.6).fill()
            }
            if lnoise(k, 73) < 0.35 && w > 5 {
                let ly = top + 1.2 + 2.1 * CGFloat(Int(lnoise(k, 75) * 2)) + 0.55
                lc(255, 255, 255, 0.6).setFill(); NSRect(x: x + 0.4, y: ly, width: w - 0.8, height: 0.18).fill()
                let colors = [lc(240, 90, 120), lc(90, 170, 230), lc(250, 214, 90), lc(255, 255, 255), lc(120, 196, 120)]
                var lx = x + 0.7, j = 0
                while lx < x + w - 1.0 {
                    colors[(k + j) % colors.count].setFill()
                    NSRect(x: lx, y: ly + 0.18, width: 0.7, height: 0.8 + lnoise(k, j) * 0.4).fill()
                    lx += 1.15; j += 1
                }
            }
            if lnoise(k, 77) < 0.16 { cypress(lP(x + w + 0.2, top + 2.6)) }
            x += w + 0.45; k += 1
        }
    }

    static func cypress(_ base: CGPoint) {
        let p = NSBezierPath()
        p.move(to: lP(base.x - 0.9, base.y)); p.curve(to: lP(base.x, base.y - 5.0), controlPoint1: lP(base.x - 1.1, base.y - 2.4), controlPoint2: lP(base.x - 0.4, base.y - 4.4))
        p.curve(to: lP(base.x + 0.9, base.y), controlPoint1: lP(base.x + 0.4, base.y - 4.4), controlPoint2: lP(base.x + 1.1, base.y - 2.4))
        p.close()
        lc(60, 118, 70).setFill(); p.fill()
    }

    static func mosque(_ b: CGPoint) {
        let wall = lc(244, 232, 208)
        wall.setFill(); NSRect(x: b.x - 4.4, y: b.y - 4.2, width: 8.8, height: height - b.y + 4.2).fill()
        let dome = NSBezierPath()
        dome.move(to: lP(b.x - 3.4, b.y - 4.2)); dome.curve(to: lP(b.x + 3.4, b.y - 4.2), controlPoint1: lP(b.x - 3.4, b.y - 9.0), controlPoint2: lP(b.x + 3.4, b.y - 9.0))
        dome.close()
        lc(76, 130, 190).setFill(); dome.fill()
        lc(255, 255, 255, 0.35).setFill(); oval(lP(b.x - 1.2, b.y - 6.8), 0.8, 0.5).fill()
        lc(232, 196, 90).setFill(); NSRect(x: b.x - 0.12, y: b.y - 9.6, width: 0.24, height: 1.4).fill()
        wall.setFill(); NSRect(x: b.x + 5.0, y: b.y - 10.5, width: 1.3, height: height).fill()
        lc(76, 130, 190).setFill()
        let cap = NSBezierPath(); cap.move(to: lP(b.x + 4.9, b.y - 10.5)); cap.line(to: lP(b.x + 5.65, b.y - 12.3)); cap.line(to: lP(b.x + 6.4, b.y - 10.5)); cap.close(); cap.fill()
        lc(200, 186, 160).setFill(); NSRect(x: b.x + 4.8, y: b.y - 8.0, width: 1.7, height: 0.4).fill()
        lc(110, 130, 160).setFill()
        for dx in [CGFloat(-3), -1, 1] { NSRect(x: b.x + dx, y: b.y - 2.6, width: 0.9, height: 1.4).fill() }
    }

    static func belltower(_ b: CGPoint) {
        let wall = lc(238, 222, 196)
        wall.setFill(); NSRect(x: b.x - 1.6, y: b.y - 11, width: 3.2, height: height).fill()
        lc(196, 104, 80).setFill()
        let roof = NSBezierPath(); roof.move(to: lP(b.x - 2.0, b.y - 11)); roof.line(to: lP(b.x, b.y - 13.8)); roof.line(to: lP(b.x + 2.0, b.y - 11)); roof.close(); roof.fill()
        lc(90, 80, 90).setFill(); NSRect(x: b.x - 0.7, y: b.y - 10.2, width: 1.4, height: 1.8).fill()
        lc(232, 196, 90).setFill(); NSRect(x: b.x - 0.1, y: b.y - 15.0, width: 0.2, height: 1.3).fill()
        NSRect(x: b.x - 0.5, y: b.y - 14.6, width: 1.0, height: 0.2).fill()
        wall.setFill(); NSRect(x: b.x + 1.6, y: b.y - 5.5, width: 4.5, height: height).fill()
        lc(196, 104, 80).setFill(); NSRect(x: b.x + 1.4, y: b.y - 6.0, width: 4.9, height: 0.6).fill()
    }

    static func oldHouse(_ b: CGPoint) {
        lc(244, 226, 196).setFill(); NSRect(x: b.x - 4.2, y: b.y - 4.6, width: 8.4, height: height).fill()
        let roof = NSBezierPath()
        roof.move(to: lP(b.x - 4.8, b.y - 4.6)); roof.line(to: lP(b.x, b.y - 7.4)); roof.line(to: lP(b.x + 4.8, b.y - 4.6)); roof.close()
        lc(204, 86, 60).setFill(); roof.fill()
        // the triple arch, small
        lc(96, 120, 150).setFill()
        for a in 0..<3 {
            let ax = b.x - 3.2 + CGFloat(a) * 2.3
            let w = NSBezierPath(roundedRect: NSRect(x: ax, y: b.y - 3.6, width: 1.6, height: 2.2), xRadius: 0.8, yRadius: 0.8)
            w.fill()
        }
    }

    /// The wrought-iron railing where the house is not: balusters with a band of scrolls, a flower box now and then.
    static func drawRailing(_ L: LunchLayout) {
        let W = L.width
        let f = L.facade
        func span(_ a: CGFloat, _ b: CGFloat) {
            guard b - a > 1 else { return }
            iron.setFill()
            NSRect(x: a, y: railTop, width: b - a, height: 0.75).fill()                       // the top rail
            NSRect(x: a, y: railTop + 3.3, width: b - a, height: 0.35).fill()
            var x = a + 0.8
            while x < b {
                NSRect(x: x, y: railTop + 0.6, width: 0.32, height: 6).fill()
                x += 2.4
            }
            // a scroll in every other bay
            iron.setStroke()
            x = a + 2.0
            var i = 0
            while x < b - 1 {
                if i % 2 == 0 {
                    let s = NSBezierPath()
                    s.appendArc(withCenter: lP(x, railTop + 1.9), radius: 0.85, startAngle: 180, endAngle: 520)
                    s.lineWidth = 0.28; s.stroke()
                }
                x += 2.4; i += 1
            }
            lc(255, 255, 255, 0.25).setFill(); NSRect(x: a, y: railTop, width: b - a, height: 0.2).fill()
            // flower boxes on the rail: red and pink geraniums
            var bx = a + 14 + lnoise(Int(a), 81) * 10
            var j = 0
            while bx < b - 8 {
                flowerBox(lP(bx, railTop), seed: j + Int(a))
                bx += 46 + lnoise(j, 83) * 34; j += 1
            }
        }
        span(0, f.lowerBound)
        span(f.upperBound, W)
    }

    static func flowerBox(_ at: CGPoint, seed: Int) {
        let box = NSBezierPath(roundedRect: NSRect(x: at.x - 3.4, y: at.y - 1.9, width: 6.8, height: 2.0), xRadius: 0.4, yRadius: 0.4)
        inked(box, terracotta, terracottaDark, line: 0.4)
        for i in 0..<6 {
            let c = lP(at.x - 3.2 + CGFloat(i) * 1.3 + lnoise(seed, i) * 0.5, at.y - 2.4 - lnoise(seed, i + 9) * 1.4)
            leafDark.setFill(); dot(c, 0.95).fill()
        }
        for i in 0..<5 {
            let c = lP(at.x - 2.7 + CGFloat(i) * 1.35, at.y - 3.3 - lnoise(seed, i + 19) * 1.0)
            ([lebRed, lc(240, 92, 128), lc(250, 120, 150)][(seed + i) % 3]).setFill()
            dot(c, 0.62).fill()
            lc(255, 255, 255, 0.5).setFill(); dot(lP(c.x - 0.2, c.y - 0.2), 0.18).fill()
        }
    }

    /// The house behind the family: warm sandstone, a triple arch ("qanater") with coloured glass in the fanlights,
    /// the middle one the open door into the salon, green shutters, a lantern, a little pot of basil on a sill.
    static func drawFacade(_ L: LunchLayout) {
        let f = L.facade
        let wall = NSRect(x: f.lowerBound, y: 0, width: f.upperBound - f.lowerBound, height: height)
        vgrad(wall, [stoneLight, stone, lc(222, 188, 136)], [0, 0.5, 1])
        // ashlar: courses of stone
        lc(176, 138, 92, 0.35).setFill()
        var row = 0
        var y: CGFloat = 3.2
        while y < 22 {
            NSRect(x: wall.minX, y: y, width: wall.width, height: 0.22).fill()
            var x = wall.minX + (row % 2 == 0 ? 0 : 2.6)
            while x < wall.maxX { NSRect(x: x, y: y - 2.2, width: 0.22, height: 2.2).fill(); x += 5.2 }
            y += 2.4; row += 1
        }
        // the corners: a darker quoin edge
        stoneDark.setFill()
        NSRect(x: wall.minX, y: 0, width: 0.8, height: height).fill()
        NSRect(x: wall.maxX - 0.8, y: 0, width: 0.8, height: height).fill()
        // the triple arch, centred on the door
        let archW: CGFloat = 12.6, pier: CGFloat = 2.3
        let x0 = L.door - archW * 1.5 - pier
        for a in 0..<3 {
            let ax = x0 + CGFloat(a) * (archW + pier)
            arch(NSRect(x: ax, y: 2.9, width: archW, height: height), door: a == 1)
        }
        // a window with shutters each side
        window(lP(f.lowerBound + 9.5, 5.2))
        window(lP(L.origin + 85, 5.2))
        // the lantern by the door
        lantern(lP(x0 - 1.3, 4.6))
        // basil on the right window's sill
        basil(lP(L.origin + 85, 12.8))
    }

    static func arch(_ r: NSRect, door: Bool) {
        let rad = r.width / 2
        let spring = r.minY + rad
        let p = NSBezierPath()
        p.move(to: lP(r.minX, r.maxY)); p.line(to: lP(r.minX, spring))
        p.appendArc(withCenter: lP(r.midX, spring), radius: rad, startAngle: 180, endAngle: 360)
        p.line(to: lP(r.maxX, r.maxY)); p.close()
        // the stone surround
        let rim = NSBezierPath()
        rim.move(to: lP(r.minX - 1.0, r.maxY)); rim.line(to: lP(r.minX - 1.0, spring))
        rim.appendArc(withCenter: lP(r.midX, spring), radius: rad + 1.0, startAngle: 180, endAngle: 360)
        rim.line(to: lP(r.maxX + 1.0, r.maxY)); rim.close()
        lc(246, 226, 188).setFill(); rim.fill()
        // inside: the dark salon (the door) or a window with lace
        if door {
            vgrad(p, lc(70, 44, 52), lc(40, 26, 40))
            // a glimpse of the salon: a warm lamp, a picture frame, the chandelier's glow
            lc(255, 210, 140, 0.35).setFill(); oval(lP(r.midX, spring + 1.2), 3.0, 1.8).fill()
            lc(250, 214, 150, 0.9).setFill(); dot(lP(r.midX, spring + 1.0), 0.6).fill()
            lc(200, 150, 90, 0.8).setStroke()
            let fr = NSBezierPath(rect: NSRect(x: r.minX + 1.6, y: spring + 4.0, width: 3.2, height: 2.6)); fr.lineWidth = 0.35; fr.stroke()
            // the open door leaves, folded back
            for s in [CGFloat(-1), 1] {
                let lx = s < 0 ? r.minX - 0.2 : r.maxX - 1.6
                let leafR = NSRect(x: lx, y: spring - 1.0, width: 1.8, height: r.maxY - spring + 1)
                inked(NSBezierPath(rect: leafR), lc(112, 70, 48), lc(84, 50, 36), line: 0.35)
            }
        } else {
            vgrad(p, lc(150, 186, 214), lc(96, 128, 166))
            lc(255, 255, 255, 0.45).setFill()
            NSRect(x: r.minX + 1.0, y: spring - 1.0, width: 2.0, height: 6.0).fill()
            // lace curtains, gathered
            lc(252, 250, 246, 0.85).setFill()
            for s in [CGFloat(0), 1] {
                let cx = r.minX + 0.8 + s * (r.width - 3.4)
                NSBezierPath(roundedRect: NSRect(x: cx, y: spring - 2.0, width: 2.6, height: r.maxY - spring), xRadius: 1.0, yRadius: 1.0).fill()
            }
            lc(255, 255, 255, 0.9).setFill()
            NSRect(x: r.midX - 0.2, y: spring, width: 0.4, height: r.maxY - spring).fill()
            NSRect(x: r.minX, y: spring + 4.5, width: r.width, height: 0.4).fill()
        }
        // the coloured glass of the fanlight: rays of red, blue, yellow, green
        let fan = NSBezierPath()
        fan.move(to: lP(r.minX, spring)); fan.appendArc(withCenter: lP(r.midX, spring), radius: rad, startAngle: 180, endAngle: 360); fan.close()
        NSGraphicsContext.saveGraphicsState(); fan.addClip()
        let cream = lc(250, 240, 222)
        let glass = [lc(220, 70, 80), lc(170, 214, 236), lc(80, 130, 210), lc(250, 206, 90), lc(170, 214, 236), lc(70, 170, 120)].map { lmix($0, cream, 0.35) }
        for i in 0..<6 {
            let a0 = CGFloat.pi + CGFloat(i) * .pi / 6, a1 = a0 + .pi / 6
            let w = NSBezierPath(); w.move(to: lP(r.midX, spring))
            w.line(to: lP(r.midX + cos(a0) * rad * 1.2, spring + sin(a0) * rad * 1.2))
            w.line(to: lP(r.midX + cos(a1) * rad * 1.2, spring + sin(a1) * rad * 1.2)); w.close()
            glass[i].setFill(); w.fill()
        }
        lc(255, 255, 255, 0.28).setFill(); dot(lP(r.midX - 2.0, spring - 3.0), 1.2).fill()
        NSGraphicsContext.restoreGraphicsState()
        lc(250, 240, 220).setStroke()
        let bar = NSBezierPath(); bar.move(to: lP(r.minX, spring)); bar.line(to: lP(r.maxX, spring)); bar.lineWidth = 0.5; bar.stroke()
        let ray = NSBezierPath()
        for i in 1..<6 {
            let a = CGFloat.pi + CGFloat(i) * .pi / 6
            ray.move(to: lP(r.midX, spring)); ray.line(to: lP(r.midX + cos(a) * rad, spring + sin(a) * rad))
        }
        ray.lineWidth = 0.3; ray.stroke()
        ink.withAlphaComponent(0.5).setStroke(); p.lineWidth = 0.4; p.stroke()
    }

    static func window(_ c: CGPoint) {
        let r = NSRect(x: c.x - 3.2, y: c.y, width: 6.4, height: 8.4)
        lc(246, 226, 188).setFill(); NSRect(x: r.minX - 0.8, y: r.minY - 0.8, width: r.width + 1.6, height: r.height + 1.6).fill()
        vgrad(NSBezierPath(rect: r), lc(150, 186, 214), lc(96, 128, 166))
        lc(255, 255, 255, 0.85).setFill()
        NSRect(x: r.midX - 0.18, y: r.minY, width: 0.36, height: r.height).fill()
        NSRect(x: r.minX, y: r.midY - 0.18, width: r.width, height: 0.36).fill()
        lc(255, 255, 255, 0.4).setFill(); NSRect(x: r.minX + 0.6, y: r.minY + 0.6, width: 1.0, height: 3.0).fill()
        // green louvred shutters, open
        for s in [CGFloat(-1), 1] {
            let sx = s < 0 ? r.minX - 0.8 - 3.0 : r.maxX + 0.8
            let sh = NSRect(x: sx, y: r.minY - 0.4, width: 3.0, height: r.height + 0.8)
            inked(NSBezierPath(rect: sh), lc(70, 150, 110), lc(48, 120, 88), line: 0.35)
            lc(30, 90, 64, 0.8).setFill()
            var y = sh.minY + 0.8
            while y < sh.maxY - 0.4 { NSRect(x: sh.minX + 0.4, y: y, width: sh.width - 0.8, height: 0.22).fill(); y += 0.75 }
        }
        lc(220, 196, 156).setFill(); NSRect(x: r.minX - 1.2, y: r.maxY + 0.6, width: r.width + 2.4, height: 0.8).fill()   // the sill
    }

    static func lantern(_ c: CGPoint) {
        iron.setFill(); NSRect(x: c.x - 0.15, y: c.y - 2.6, width: 0.3, height: 1.4).fill()
        NSRect(x: c.x - 0.15, y: c.y - 2.6, width: 1.6, height: 0.3).fill()
        let body = NSBezierPath(roundedRect: NSRect(x: c.x - 1.1, y: c.y - 1.2, width: 2.2, height: 3.0), xRadius: 0.4, yRadius: 0.4)
        inked(body, lc(255, 236, 180), lc(240, 200, 120), line: 0.4)
        iron.setFill(); NSRect(x: c.x - 1.3, y: c.y - 1.5, width: 2.6, height: 0.5).fill()
        NSRect(x: c.x - 0.8, y: c.y + 1.8, width: 1.6, height: 0.4).fill()
    }

    static func basil(_ c: CGPoint) {
        let pot = NSBezierPath()
        pot.move(to: lP(c.x - 1.5, c.y - 1.8)); pot.line(to: lP(c.x + 1.5, c.y - 1.8)); pot.line(to: lP(c.x + 1.1, c.y)); pot.line(to: lP(c.x - 1.1, c.y)); pot.close()
        inked(pot, terracotta, terracottaDark, line: 0.35)
        for (dx, dy, r) in [(-1.0, -2.6, 0.9), (0.2, -3.2, 1.0), (1.1, -2.5, 0.85), (-0.3, -2.3, 0.8)] as [(CGFloat, CGFloat, CGFloat)] {
            leaf.setFill(); dot(lP(c.x + dx, c.y + dy), r).fill()
        }
        leafLight.setFill(); dot(lP(c.x + 0.1, c.y - 3.5), 0.4).fill()
    }

    /// The balcony floor below the tablecloth: the old patterned cement tiles, in the table's shade.
    static func drawFloor(_ L: LunchLayout) {
        let W = L.width
        let r = NSRect(x: 0, y: hem - 0.6, width: W, height: height - hem + 0.6)
        vgrad(r, [lc(120, 96, 92), lc(168, 140, 120)])
        // the tiles: a red and cream motif, every 3 pt
        var x: CGFloat = 0, i = 0
        while x < W {
            let c = lP(x + 1.5, 28.4)
            (i % 2 == 0 ? lc(184, 92, 78, 0.55) : lc(236, 220, 190, 0.45)).setFill()
            let d = NSBezierPath(); d.move(to: lP(c.x, c.y - 0.9)); d.line(to: lP(c.x + 1.2, c.y)); d.line(to: lP(c.x, c.y + 0.9)); d.line(to: lP(c.x - 1.2, c.y)); d.close(); d.fill()
            x += 3; i += 1
        }
        lc(255, 255, 255, 0.08).setFill()
        for j in 0..<Int(W / 3) { NSRect(x: CGFloat(j) * 3, y: hem, width: 0.15, height: height - hem).fill() }
        // the table's shadow on the floor
        lc(40, 20, 40, 0.30).setFill(); NSRect(x: 0, y: hem - 0.6, width: W, height: 1.8).fill()
    }

    /// A Lebanese straw chair (qash): turned wooden posts, slats, a woven seat; its back shows round whoever sits in it.
    static func drawChair(x: CGFloat, facing f: CGFloat) {
        let seatY = floorY - FamilyArt.seatHeight
        let top = seatY - 11.2
        let half: CGFloat = 5.0
        let backX = x - f * 1.0
        // the back posts with knobs, two slats
        for s in [CGFloat(-1), 1] {
            let px = backX + s * half
            inked(NSBezierPath(roundedRect: NSRect(x: px - 0.55, y: top, width: 1.1, height: floorY - top), xRadius: 0.4, yRadius: 0.4), woodLight, wood, line: 0.35)
            inked(dot(lP(px, top - 0.3), 0.75), woodLight, wood, line: 0.3)
        }
        for k in 0..<2 {
            let sy = top + 1.2 + CGFloat(k) * 2.4
            inked(NSBezierPath(roundedRect: NSRect(x: backX - half, y: sy, width: 2 * half, height: 1.3), xRadius: 0.4, yRadius: 0.4), woodLight, wood, line: 0.35)
        }
        // legs under the table (only their feet show below the cloth)
        woodDark.setFill()
        for dx in [CGFloat(-4.6), 4.6] { NSRect(x: x + dx - 0.5, y: hem - 1, width: 1.0, height: floorY - hem + 1).fill() }
    }

    /// The pergola's beam and the grape vine along it: leaves, bunches of grapes, white jasmine stars.
    static func drawPergola(_ L: LunchLayout) {
        let W = L.width
        // the beam and the rafters' ends
        let beamR = NSRect(x: 0, y: 0, width: W, height: beam)
        vgrad(beamR, [woodLight, wood])
        woodDark.setFill(); NSRect(x: 0, y: beam - 0.25, width: W, height: 0.25).fill()
        var x: CGFloat = 10
        while x < W {
            inked(NSBezierPath(rect: NSRect(x: x - 1.0, y: -0.5, width: 2.0, height: beam + 1.1)), woodLight, wood, line: 0.3)
            x += 26
        }
        // the vine: a twisting stem along the beam, leaves hanging off it
        let stem = NSBezierPath()
        stem.move(to: lP(-2, 1.6))
        x = -2
        while x < W + 4 { stem.line(to: lP(x, 1.7 + 0.6 * sin(x * 0.21))); x += 2 }
        lc(110, 78, 50).setStroke(); stem.lineWidth = 0.55; stem.stroke()
        var i = 0
        x = 1
        while x < W + 3 {
            let n = lnoise(i, 91)
            let drop = 1.6 + n * 2.2
            vineLeaf(lP(x, 1.4 + drop * 0.55), size: 1.5 + lnoise(i, 93) * 0.7, tone: lnoise(i, 95))
            if lnoise(i, 97) < 0.16 { grapes(lP(x + 0.8, 3.2 + lnoise(i, 99) * 1.0), purple: lnoise(i, 101) < 0.6) }
            if lnoise(i, 103) < 0.3 { jasmine(lP(x - 1.2, 2.2 + lnoise(i, 105) * 2.0)) }
            x += 2.3 + lnoise(i, 107) * 1.6; i += 1
        }
    }

    static func vineLeaf(_ c: CGPoint, size s: CGFloat, tone: CGFloat) {
        let p = NSBezierPath()
        p.append(dot(lP(c.x, c.y), s))
        p.append(dot(lP(c.x - s * 0.7, c.y - s * 0.4), s * 0.7))
        p.append(dot(lP(c.x + s * 0.7, c.y - s * 0.4), s * 0.7))
        p.windingRule = .nonZero
        lmix(leafDark, leaf, tone).setFill(); p.fill()
        lmix(leaf, leafLight, tone).setFill(); dot(lP(c.x - s * 0.25, c.y - s * 0.3), s * 0.42).fill()
        lc(40, 90, 40, 0.5).setStroke()
        let v = NSBezierPath(); v.move(to: lP(c.x, c.y - s * 0.6)); v.line(to: lP(c.x, c.y + s * 0.6)); v.lineWidth = 0.2; v.stroke()
    }

    static func grapes(_ c: CGPoint, purple: Bool) {
        let a = purple ? lc(120, 60, 140) : lc(170, 206, 96), b = purple ? lc(84, 36, 104) : lc(124, 168, 64)
        let rows: [(CGFloat, Int)] = [(0, 3), (0.85, 3), (1.7, 2), (2.5, 2), (3.25, 1)]
        for (dy, n) in rows {
            for j in 0..<n {
                let gx = c.x + (CGFloat(j) - CGFloat(n - 1) / 2) * 0.9
                b.setFill(); dot(lP(gx, c.y + dy), 0.55).fill()
                a.setFill(); dot(lP(gx - 0.1, c.y + dy - 0.1), 0.42).fill()
            }
        }
        lc(255, 255, 255, 0.45).setFill(); dot(lP(c.x - 0.5, c.y - 0.2), 0.16).fill()
        lc(110, 78, 50).setStroke(); line(lP(c.x, c.y - 0.6), lP(c.x + 0.4, c.y - 1.8), 0.3, lc(110, 78, 50))
    }

    static func jasmine(_ c: CGPoint) {
        for (dx, dy) in [(0.0, 0.0), (1.1, 0.6), (-0.6, 0.9)] as [(CGFloat, CGFloat)] {
            let fc = lP(c.x + dx, c.y + dy)
            NSColor.white.setFill()
            for k in 0..<5 {
                let a = CGFloat(k) * 2 * .pi / 5 - .pi / 2
                dot(lP(fc.x + cos(a) * 0.42, fc.y + sin(a) * 0.42), 0.3).fill()
            }
            lc(250, 210, 90).setFill(); dot(fc, 0.18).fill()
        }
    }

    // MARK: 4. The grill (live: the coals glow, the skewers sizzle)

    static let grillTop: CGFloat = 16.6

    /// Baba's mangal at x: a long charcoal box on legs, behind the table, its top a little above it. The box and the
    /// grate with its skewers are sprites; the coals breathe and the flames lick up live.
    static func drawGrill(at x: CGFloat, t: Double, flare: CGFloat, skewers: Bool) {
        let top = grillTop
        putSprite("grill.box", CGRect(x: -7.6, y: top - 0.6, width: 15.2, height: tableTop - top + 2.2), at: lP(x, 0)) {
            let box = NSBezierPath(roundedRect: NSRect(x: -7.0, y: top, width: 14.0, height: tableTop - top + 1), xRadius: 0.5, yRadius: 0.5)
            inked(box, lc(70, 66, 76), lc(40, 36, 46), line: 0.45)
        }
        // the coals, glowing and breathing
        for i in 0..<9 {
            let cx = x - 6.0 + CGFloat(i) * 1.5
            let glow = 0.55 + 0.45 * CGFloat(sin(t * (3.1 + Double(i) * 0.37) + Double(i) * 1.7))
            lmix(lc(150, 40, 20), lc(255, 160, 60), glow + flare * 0.5).setFill()
            dot(lP(cx, top + 0.25), 0.75).fill()
        }
        // flames lick up when it flares
        if flare > 0.02 {
            for i in 0..<6 {
                let fx = x - 5 + CGFloat(i) * 2
                let h = flare * (2.4 + 1.6 * CGFloat(lnoise(i, 111))) * (0.8 + 0.2 * CGFloat(sin(t * 18 + Double(i))))
                let fl = NSBezierPath()
                fl.move(to: lP(fx - 0.8, top + 0.3)); fl.curve(to: lP(fx, top - h), controlPoint1: lP(fx - 0.9, top - h * 0.4), controlPoint2: lP(fx - 0.2, top - h * 0.8))
                fl.curve(to: lP(fx + 0.8, top + 0.3), controlPoint1: lP(fx + 0.2, top - h * 0.8), controlPoint2: lP(fx + 0.9, top - h * 0.4)); fl.close()
                lc(255, 150, 40, 0.9).setFill(); fl.fill()
                lc(255, 230, 120, 0.9).setFill(); oval(lP(fx, top - h * 0.3), 0.35, h * 0.3).fill()
            }
        }
        // the grate, and the skewers on it: kafta and shish taouk, a tomato
        putSprite(skewers ? "grill.skewers" : "grill.grate", CGRect(x: -7.4, y: top - 2.2, width: 14.8, height: 2.6), at: lP(x, 0)) {
            lc(150, 150, 160).setFill(); NSRect(x: -6.8, y: top - 0.25, width: 13.6, height: 0.3).fill()
            guard skewers else { return }
            for k in 0..<4 {
                let sx = -5.2 + CGFloat(k) * 3.4
                lc(200, 200, 210).setFill(); NSRect(x: sx - 0.15, y: top - 1.3, width: 0.3, height: 1.2).fill()
                if k % 2 == 0 {
                    inked(NSBezierPath(roundedRect: NSRect(x: sx - 1.2, y: top - 1.3, width: 2.4, height: 1.0), xRadius: 0.5, yRadius: 0.5), lc(150, 84, 50), lc(110, 58, 36), line: 0.3)
                } else {
                    for j in 0..<3 {
                        inked(NSBezierPath(roundedRect: NSRect(x: sx - 1.3 + CGFloat(j) * 0.9, y: top - 1.35, width: 0.85, height: 1.05), xRadius: 0.2, yRadius: 0.2), lc(244, 196, 110), lc(214, 150, 70), line: 0.25)
                    }
                }
            }
            inked(dot(lP(6.0, top - 0.8), 0.8), lc(230, 60, 50), lc(180, 30, 30), line: 0.3)
        }
        // the glow on everything above it
        if let g = NSGraphicsContext.current?.cgContext {
            let c = lP(x, top)
            let a = 0.18 + 0.25 * flare
            g.drawRadialGradient(cg([lc(255, 150, 60, a), lc(255, 150, 60, 0)]), startCenter: c, startRadius: 0, endCenter: c, endRadius: 7 + 4 * flare, options: [])
        }
    }

    // MARK: Sprites: a dish, or the grill's still parts, painted once and put back every frame

    /// Off: everything is painted straight in (the preview compares the two).
    static var usesSprites = true
    /// The window's backing scale, from the view (0 without a window).
    static var windowScale: CGFloat = 0
    private struct SpriteKey: Hashable { let name: String; let scale: CGFloat }
    private static var sprites: [SpriteKey: (image: CGImage, rect: CGRect)] = [:]
    /// How many sprites have been painted (the preview checks each is painted once per scale).
    private(set) static var spriteBuilds = 0
    /// Layers being painted into the scenery cache paint everything straight in (no sprite inside a cache).
    fileprivate static var paintingLayer = false

    /// Pixels per point for a sprite put into `g`: TWICE the device scale (never under 2x: the bar's context can report
    /// 1x), so a dish put down between pixels is resampled down, never up, and stays crisp.
    static func spriteScale(_ g: CGContext?) -> CGFloat { 2 * CelebrationScenery.scale(window: windowScale, context: g) }

    /// What a sprite was painted at (points, relative to its anchor) and its pixels, if it has been painted.
    static func spriteInfo(_ name: String) -> (pixels: CGSize, points: CGRect, scale: CGFloat)? {
        guard let (k, v) = sprites.first(where: { $0.key.name == name }) else { return nil }
        return (CGSize(width: v.image.width, height: v.image.height), v.rect, k.scale)
    }

    /// Paints `paint` (in points, around an anchor at 0,0, top-down) once into a sprite covering `rect`, then puts it
    /// back with its anchor at `at`, smoothly resampled.
    static func putSprite(_ name: String, _ rect: CGRect, at: CGPoint, _ paint: () -> Void) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        guard usesSprites, !paintingLayer else {
            g.saveGState(); g.translateBy(x: at.x, y: at.y); paint(); g.restoreGState(); return
        }
        let k = spriteScale(g)
        let key = SpriteKey(name: name, scale: k)
        if sprites[key] == nil {
            let pw = Int((rect.width * k).rounded(.up)), ph = Int((rect.height * k).rounded(.up))
            guard pw > 0, ph > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            ctx.translateBy(x: 0, y: CGFloat(ph)); ctx.scaleBy(x: k, y: -k)
            ctx.translateBy(x: -rect.minX, y: -rect.minY)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            paint()
            NSGraphicsContext.restoreGraphicsState()
            guard let img = ctx.makeImage() else { return }
            if sprites.count > 400 { sprites.removeAll() }
            sprites[key] = (img, CGRect(x: rect.minX, y: rect.minY, width: CGFloat(pw) / k, height: CGFloat(ph) / k))
            spriteBuilds += 1
        }
        guard let sp = sprites[key] else { return }
        let r = sp.rect.offsetBy(dx: at.x, dy: at.y)
        g.saveGState()
        g.interpolationQuality = .high
        g.translateBy(x: 0, y: r.minY + r.maxY); g.scaleBy(x: 1, y: -1)
        g.draw(sp.image, in: r)
        g.restoreGState()
    }

    /// Smoke from the grill: soft puffs that rise, drift and fade. `flare` makes more of it.
    static func drawSmoke(at x: CGFloat, t: Double, flare: CGFloat) {
        for i in 0..<7 {
            let life = 2.6
            let age = (t + Double(i) * life / 7).truncatingRemainder(dividingBy: life) / life
            let a = CGFloat(age)
            let px = x - 4 + CGFloat(i % 4) * 2.6 + a * 5 + 0.8 * lS(t * 1.3 + Double(i))
            let py = 16 - a * 14
            let r = 1.0 + a * 2.6
            let alpha = 0.32 * (1 - a) * (0.7 + 0.6 * flare)
            NSColor(white: 0.92, alpha: alpha).setFill()
            dot(lP(px, py), r).fill()
        }
    }

    // MARK: 5. The table (cached) and the food

    static func drawTable(_ L: LunchLayout) {
        let r = L.table
        let cloth = NSRect(x: r.lowerBound, y: tableTop, width: r.upperBound - r.lowerBound, height: hem - tableTop)
        vgrad(cloth, [lc(255, 253, 246), LunchArt.cloth, clothShade], [0, 0.4, 1])
        // soft folds
        var x = cloth.minX + 5
        var i = 0
        while x < cloth.maxX - 2 {
            lc(200, 186, 170, 0.16 + 0.1 * lnoise(i, 121)).setFill()
            NSRect(x: x, y: tableTop + 1.0, width: 0.5, height: hem - tableTop - 1.0).fill()
            x += 8 + lnoise(i, 123) * 6; i += 1
        }
        // the embroidered band (tatriz): a row of little red and green diamonds on a gold line
        let by = tableTop + 2.4
        gold.withAlphaComponent(0.8).setFill(); NSRect(x: cloth.minX, y: by - 0.95, width: cloth.width, height: 0.22).fill()
        NSRect(x: cloth.minX, y: by + 0.75, width: cloth.width, height: 0.22).fill()
        x = cloth.minX + 1.2
        i = 0
        while x < cloth.maxX - 1 {
            let c = lP(x, by)
            (i % 2 == 0 ? lebRed : lebGreen).setFill()
            let d = NSBezierPath(); d.move(to: lP(c.x, c.y - 0.6)); d.line(to: lP(c.x + 0.6, c.y)); d.line(to: lP(c.x, c.y + 0.6)); d.line(to: lP(c.x - 0.6, c.y)); d.close(); d.fill()
            x += 1.6; i += 1
        }
        // a lace hem: little scallops
        let hemPath = NSBezierPath()
        hemPath.move(to: lP(cloth.minX, hem - 0.5))
        x = cloth.minX
        while x < cloth.maxX {
            hemPath.appendArc(withCenter: lP(x + 0.8, hem - 0.5), radius: 0.8, startAngle: 180, endAngle: 0, clockwise: true)
            x += 1.6
        }
        lc(244, 238, 226).setStroke(); hemPath.lineWidth = 0.45; hemPath.stroke()
        // the table's edge and its ink line
        lc(255, 255, 255, 0.9).setFill(); NSRect(x: cloth.minX, y: tableTop, width: cloth.width, height: 0.35).fill()
        ink.withAlphaComponent(0.55).setFill(); NSRect(x: cloth.minX, y: tableTop - 0.05, width: cloth.width, height: 0.18).fill()
        ink.withAlphaComponent(0.5).setFill()
        NSRect(x: cloth.minX - 0.3, y: tableTop, width: 0.4, height: hem - tableTop).fill()
        NSRect(x: cloth.maxX - 0.1, y: tableTop, width: 0.4, height: hem - tableTop).fill()
        // everything on the far stretches of the table, set once
        for (d, dx) in staticDishes(L) { drawDish(d, at: lP(dx, tableTop), t: 0) }
    }

    /// The far stretches of the table, left and right of the family: dish after dish, varied, never twice in a row.
    static func staticDishes(_ L: LunchLayout) -> [(LunchDish, CGFloat)] {
        let pool: [LunchDish] = [.tabbouleh, .hummus, .fattoush, .kibbeh, .bread, .warak, .pickles, .labneh, .fries, .veggies,
                                 .olives, .babaGhanouj, .fruit, .riz, .plate, .glass]
        var out: [(LunchDish, CGFloat)] = []
        func fill(_ a: CGFloat, _ b: CGFloat, seed: Int) {
            var x = a, k = 0
            var last: LunchDish? = nil
            var sinceJug: CGFloat = 40
            while true {
                var d = pool[Int(lnoise(k, seed) * CGFloat(pool.count)) % pool.count]
                if d == last { d = pool[(pool.firstIndex(of: d)! + 3) % pool.count] }
                if sinceJug > 90 + lnoise(k, seed + 1) * 50 { d = .jug; sinceJug = 0 }
                let hw = d.halfWidth
                guard x + 2 * hw < b else { break }
                out.append((d, x + hw))
                x += 2 * hw + 0.8 + lnoise(k, seed + 2) * 1.6
                sinceJug += 2 * hw + 1.5
                last = d; k += 1
            }
        }
        fill(L.table.lowerBound + 2, L.familyTable.lowerBound, seed: 131)
        fill(L.familyTable.upperBound, L.table.upperBound - 2, seed: 137)
        return out
    }

    /// One dish with its base at `base` (where it sits), top-down, as a sprite. `t` steams the hot ones.
    static func drawDish(_ d: LunchDish, at base: CGPoint, t: Double, steam: Bool = false) {
        if d == .coffee {
            paintDish(d, at: base, t: t)               // its cups steam inside the drawing
        } else {
            let hw = d.halfWidth + 2.6
            putSprite("dish." + d.rawValue, CGRect(x: -hw, y: -d.height - 2.6, width: 2 * hw, height: d.height + 3.8), at: base) {
                paintDish(d, at: .zero, t: 0)
            }
        }
        if steam && d.hot { drawSteam(lP(base.x, base.y - d.height - 0.3), t: t, width: d.halfWidth) }
    }

    /// One dish painted straight in.
    static func paintDish(_ d: LunchDish, at base: CGPoint, t: Double) {
        let x = base.x, y = base.y
        let u = FamilyArt.unit
        switch d {
        case .hummus: FamilyArt.drawProp(.plate, at: lP(x, y - 1.55 * u))
        case .tabbouleh: FamilyArt.drawProp(.bowl, at: lP(x, y - 2.3 * u))
        case .riz: FamilyArt.drawProp(.platter, at: lP(x, y - 1.9 * u))
        case .coffee: FamilyArt.drawProp(.tray, at: lP(x, y - 1.45 * u), t: t)
        case .fattoush: fattoush(x, y)
        case .kibbeh: kibbeh(x, y)
        case .warak: warak(x, y)
        case .mloukhiyeh: pot(x, y, t: t)
        case .mashawi: mashawi(x, y)
        case .knafeh: knafeh(x, y)
        case .bread: bread(x, y)
        case .pickles: pickles(x, y)
        case .olives: olives(x, y)
        case .fries: fries(x, y)
        case .labneh: labneh(x, y)
        case .veggies: veggies(x, y)
        case .jug: jug(x, y)
        case .fruit: fruit(x, y)
        case .plate: plate(x, y)
        case .glass: glass(x, y)
        case .babaGhanouj: babaGhanouj(x, y)
        }
    }

    static func drawSteam(_ at: CGPoint, t: Double, width w: CGFloat) {
        for k in 0..<3 {
            let ph = t * 0.9 + Double(k) * 0.37
            let rise = CGFloat(ph.truncatingRemainder(dividingBy: 1))
            let sx = at.x + (CGFloat(k) - 1) * w * 0.45
            let p = NSBezierPath()
            p.move(to: lP(sx, at.y - rise * 1.2))
            p.curve(to: lP(sx + 0.4 * lS(ph * 6), at.y - 2.6 - rise * 2.4), controlPoint1: lP(sx + 0.9, at.y - 1.0 - rise * 1.6), controlPoint2: lP(sx - 0.9, at.y - 1.8 - rise * 2.0))
            NSColor.white.withAlphaComponent(0.65 * (1 - rise)).setStroke()
            p.lineWidth = 0.45; p.lineCapStyle = .round; p.stroke()
        }
    }

    /// An oval serving plate seen from the side: its rim, a hint of its top.
    private static func servingPlate(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, band: NSColor? = lc(70, 120, 200)) {
        inked(oval(lP(x, y - 0.95), rx, 0.95), .white, lc(214, 220, 236), line: 0.45)
        if let band { band.setStroke(); let b = oval(lP(x, y - 0.95), rx - 0.55, 0.6); b.lineWidth = 0.28; b.stroke() }
    }

    static func fattoush(_ x: CGFloat, _ y: CGFloat) {
        // a deep wooden bowl heaped with lettuce, tomato, radish, toasted bread and sumac
        let heap = NSBezierPath()
        heap.move(to: lP(x - 3.6, y - 2.0)); heap.curve(to: lP(x + 3.6, y - 2.0), controlPoint1: lP(x - 3.2, y - 5.0), controlPoint2: lP(x + 3.2, y - 5.0)); heap.close()
        inked(heap, lc(150, 214, 96), lc(90, 170, 70), line: 0.4)
        for (dx, dy, c) in [(-2.0, -3.0, lc(232, 54, 50)), (1.2, -3.6, lc(232, 54, 50)), (2.4, -2.6, lc(240, 120, 150)), (-0.6, -2.4, lc(240, 120, 150))] as [(CGFloat, CGFloat, NSColor)] {
            c.setFill(); dot(lP(x + dx, y + dy), 0.5).fill()
        }
        for (dx, dy, a) in [(-1.0, -4.2, 0.4), (0.6, -3.0, -0.5), (2.6, -3.4, 0.7), (-2.8, -2.8, -0.3)] as [(CGFloat, CGFloat, CGFloat)] {
            let c = lP(x + dx, y + dy)
            let s = NSBezierPath(); s.move(to: lP(c.x - 0.7 * cos(a), c.y - 0.7 * sin(a))); s.line(to: lP(c.x + 0.6, c.y - 0.5)); s.line(to: lP(c.x + 0.7 * cos(a), c.y + 0.7 * sin(a))); s.close()
            inked(s, lc(240, 196, 110), lc(210, 150, 70), line: 0.25)
        }
        lc(140, 40, 70, 0.8).setFill()
        for (dx, dy) in [(-1.5, -3.6), (0.2, -4.2), (1.9, -3.9), (-2.6, -2.4), (2.9, -2.2)] as [(CGFloat, CGFloat)] { dot(lP(x + dx, y + dy), 0.18).fill() }
        let bowl = NSBezierPath()
        bowl.move(to: lP(x - 4.0, y - 2.2)); bowl.line(to: lP(x + 4.0, y - 2.2))
        bowl.curve(to: lP(x - 4.0, y - 2.2), controlPoint1: lP(x + 3.6, y + 0.5), controlPoint2: lP(x - 3.6, y + 0.5))
        inked(bowl, lc(196, 134, 82), lc(150, 96, 56), line: 0.45)
        lc(240, 200, 150, 0.6).setStroke(); line(lP(x - 3.3, y - 1.7), lP(x + 3.3, y - 1.7), 0.25, lc(240, 200, 150, 0.6))
    }

    static func kibbeh(_ x: CGFloat, _ y: CGFloat) {
        servingPlate(x, y, 4.0)
        let spots: [(CGFloat, CGFloat, CGFloat)] = [(-2.2, -1.9, -0.25), (0.0, -2.1, 0.0), (2.2, -1.9, 0.25), (-1.1, -3.1, -0.1), (1.1, -3.1, 0.12)]
        for (dx, dy, a) in spots {
            let c = lP(x + dx, y + dy)
            let k = NSBezierPath(ovalIn: NSRect(x: -1.25, y: -0.72, width: 2.5, height: 1.44))
            k.transform(using: AffineTransform(rotationByRadians: a)); k.transform(using: AffineTransform(translationByX: c.x, byY: c.y))
            inked(k, lc(166, 98, 56), lc(118, 64, 36), line: 0.35)
            lc(255, 220, 170, 0.5).setFill(); oval(lP(c.x - 0.3, c.y - 0.3), 0.55, 0.22).fill()
        }
        inked(oval(lP(x + 3.0, y - 1.5), 0.9, 0.55), lc(255, 236, 110), lc(240, 200, 60), line: 0.3)
    }

    static func warak(_ x: CGFloat, _ y: CGFloat) {
        servingPlate(x, y, 3.9, band: nil)
        // little rolls of vine leaves stacked in a pyramid, a lemon slice on top
        let rows: [(CGFloat, Int)] = [(-1.6, 4), (-2.5, 3), (-3.3, 2)]
        for (dy, n) in rows {
            for j in 0..<n {
                let cx = x + (CGFloat(j) - CGFloat(n - 1) / 2) * 1.5
                let r = NSBezierPath(roundedRect: NSRect(x: cx - 0.75, y: y + dy - 0.5, width: 1.5, height: 1.0), xRadius: 0.5, yRadius: 0.5)
                inked(r, lc(110, 140, 60), lc(70, 100, 40), line: 0.3)
                lc(160, 190, 100, 0.8).setStroke(); line(lP(cx - 0.2, y + dy - 0.4), lP(cx - 0.2, y + dy + 0.4), 0.18, lc(160, 190, 100, 0.8))
            }
        }
        inked(dot(lP(x + 0.3, y - 4.0), 0.75), lc(255, 240, 120), lc(240, 206, 70), line: 0.3)
        lc(255, 255, 255, 0.8).setStroke(); line(lP(x - 0.2, y - 4.0), lP(x + 0.8, y - 4.0), 0.15, .white)
    }

    static func pot(_ x: CGFloat, _ y: CGFloat, t: Double) {
        // the big aluminium pot of mloukhiyeh: dark green stew to the brim
        let w: CGFloat = 4.6, h: CGFloat = 5.2
        for s in [CGFloat(-1), 1] {
            let handle = NSBezierPath(roundedRect: NSRect(x: x + s * (w + 0.6) - 0.8, y: y - h + 1.2, width: 1.6, height: 0.9), xRadius: 0.4, yRadius: 0.4)
            inked(handle, lc(150, 150, 160), lc(100, 100, 110), line: 0.35)
        }
        let body = NSBezierPath(roundedRect: NSRect(x: x - w, y: y - h, width: 2 * w, height: h), xRadius: 0.9, yRadius: 0.9)
        inked(body, lc(214, 216, 224), lc(146, 148, 160), line: 0.5)
        lc(255, 255, 255, 0.55).setFill(); NSRect(x: x - w + 0.8, y: y - h + 1.0, width: 0.6, height: h - 2.0).fill()
        let stew = oval(lP(x, y - h + 0.05), w - 0.25, 0.75)
        inked(stew, lc(60, 110, 40), lc(36, 80, 28), line: 0.35)
        lc(120, 170, 70, 0.8).setFill(); dot(lP(x - 1.2, y - h - 0.1), 0.3).fill(); dot(lP(x + 1.6, y - h + 0.05), 0.25).fill()
        let rim = oval(lP(x, y - h + 0.05), w, 0.95); ink.setStroke(); rim.lineWidth = 0.45; rim.stroke()
        lc(240, 240, 246).setStroke(); let r2 = oval(lP(x, y - h + 0.05), w - 0.25, 0.8); r2.lineWidth = 0.3; r2.stroke()
    }

    static func mashawi(_ x: CGFloat, _ y: CGFloat) {
        // a round metal tray: kafta and shish taouk off their skewers on bread, grilled tomatoes, onion, parsley
        inked(oval(lP(x, y - 0.9), 5.4, 0.95), lc(206, 208, 216), lc(150, 152, 164), line: 0.45)
        inked(oval(lP(x, y - 1.35), 4.6, 0.7), lc(246, 220, 170), lc(224, 190, 130), line: 0.3)
        for k in 0..<3 {
            let kx = x - 3.2 + CGFloat(k) * 2.6
            inked(NSBezierPath(roundedRect: NSRect(x: kx - 1.2, y: y - 2.9 - CGFloat(k % 2) * 0.4, width: 2.4, height: 1.05), xRadius: 0.5, yRadius: 0.5), lc(150, 84, 50), lc(104, 54, 32), line: 0.3)
            lc(70, 40, 24, 0.8).setFill()
            NSRect(x: kx - 0.5, y: y - 2.8 - CGFloat(k % 2) * 0.4, width: 0.25, height: 0.85).fill()
        }
        for j in 0..<3 {
            inked(NSBezierPath(roundedRect: NSRect(x: x - 1.9 + CGFloat(j) * 1.05, y: y - 3.7, width: 0.95, height: 0.95), xRadius: 0.2, yRadius: 0.2), lc(246, 200, 110), lc(214, 150, 70), line: 0.25)
        }
        inked(dot(lP(x + 3.8, y - 2.0), 0.85), lc(232, 70, 50), lc(184, 36, 30), line: 0.3)
        inked(dot(lP(x - 4.0, y - 1.9), 0.7), lc(236, 210, 230), lc(200, 160, 200), line: 0.25)
        lc(90, 170, 70).setFill()
        for (dx, dy) in [(1.6, -3.1), (-2.6, -2.4), (3.0, -2.8)] as [(CGFloat, CGFloat)] { dot(lP(x + dx, y + dy), 0.3).fill() }
    }

    static func knafeh(_ x: CGFloat, _ y: CGFloat) {
        // a round tray of knafeh from the sweet shop: golden orange, green pistachio on top, the syrup shining
        inked(oval(lP(x, y - 0.75), 4.6, 0.75), lc(214, 216, 224), lc(150, 152, 164), line: 0.45)
        let top = NSBezierPath(roundedRect: NSRect(x: x - 4.1, y: y - 2.2, width: 8.2, height: 1.5), xRadius: 0.7, yRadius: 0.7)
        inked(top, lc(255, 150, 50), lc(226, 104, 30), line: 0.4)
        lc(255, 226, 150, 0.8).setFill(); NSRect(x: x - 3.4, y: y - 2.05, width: 6.8, height: 0.3).fill()
        lc(120, 190, 80).setFill()
        for (dx, dy) in [(-2.6, -1.7), (-1.2, -1.95), (0.3, -1.6), (1.6, -1.9), (2.9, -1.65), (-0.4, -1.95)] as [(CGFloat, CGFloat)] { dot(lP(x + dx, y + dy), 0.22).fill() }
        lc(255, 255, 255, 0.55).setFill(); oval(lP(x - 1.8, y - 2.0), 0.9, 0.18).fill()
    }

    static func bread(_ x: CGFloat, _ y: CGFloat) {
        // a wicker basket of pita, the top ones leaning up
        for (dx, a) in [(-1.2, -0.5), (1.0, 0.45), (0.0, 0.0)] as [(CGFloat, CGFloat)] {
            let p = NSBezierPath(ovalIn: NSRect(x: -2.4, y: -0.6, width: 4.8, height: 1.2))
            p.transform(using: AffineTransform(rotationByRadians: a))
            p.transform(using: AffineTransform(translationByX: x + dx, byY: y - 2.6))
            inked(p, lc(246, 222, 170), lc(222, 186, 124), line: 0.35)
        }
        let basket = NSBezierPath()
        basket.move(to: lP(x - 3.9, y - 2.4)); basket.line(to: lP(x + 3.9, y - 2.4)); basket.line(to: lP(x + 3.1, y)); basket.line(to: lP(x - 3.1, y)); basket.close()
        inked(basket, lc(214, 160, 92), lc(170, 116, 62), line: 0.45)
        lc(150, 100, 52, 0.8).setFill()
        var bx = x - 3.2
        while bx < x + 3.2 { NSRect(x: bx, y: y - 2.2, width: 0.25, height: 2.0).fill(); bx += 0.9 }
        NSRect(x: x - 3.6, y: y - 1.3, width: 7.2, height: 0.22).fill()
    }

    static func pickles(_ x: CGFloat, _ y: CGFloat) {
        // a little dish of pink turnips and green cucumbers (kabis)
        inked(oval(lP(x, y - 0.7), 2.5, 0.7), .white, lc(220, 224, 236), line: 0.4)
        for (dx, dy, pink) in [(-1.2, -1.5, true), (0.2, -1.9, false), (1.3, -1.5, true), (-0.3, -1.3, true)] as [(CGFloat, CGFloat, Bool)] {
            let c = lP(x + dx, y + dy)
            if pink { inked(NSBezierPath(roundedRect: NSRect(x: c.x - 0.6, y: c.y - 0.5, width: 1.2, height: 1.0), xRadius: 0.25, yRadius: 0.25), lc(246, 86, 150), lc(210, 50, 120), line: 0.25) }
            else { inked(oval(c, 0.9, 0.45), lc(140, 180, 60), lc(100, 140, 40), line: 0.25) }
        }
    }

    static func olives(_ x: CGFloat, _ y: CGFloat) {
        for (dx, dy, black) in [(-1.0, -1.4, true), (0.0, -1.8, false), (1.0, -1.4, true), (0.5, -1.1, false), (-0.5, -1.0, true)] as [(CGFloat, CGFloat, Bool)] {
            inked(oval(lP(x + dx, y + dy), 0.55, 0.42), black ? lc(70, 50, 70) : lc(150, 160, 60), black ? lc(40, 26, 44) : lc(110, 120, 40), line: 0.2)
        }
        let bowl = NSBezierPath()
        bowl.move(to: lP(x - 2.3, y - 1.1)); bowl.line(to: lP(x + 2.3, y - 1.1))
        bowl.curve(to: lP(x - 2.3, y - 1.1), controlPoint1: lP(x + 2.0, y + 0.4), controlPoint2: lP(x - 2.0, y + 0.4))
        inked(bowl, lc(232, 200, 110), lc(190, 150, 70), line: 0.4)
    }

    static func fries(_ x: CGFloat, _ y: CGFloat) {
        servingPlate(x, y, 3.6, band: lc(220, 80, 80))
        let sticks: [(CGFloat, CGFloat, CGFloat)] = [(-2.0, -1.8, 0.5), (-1.0, -2.3, -0.3), (0.0, -2.0, 0.2), (1.0, -2.4, -0.6), (2.0, -1.9, 0.4), (-0.4, -2.8, 0.1), (0.8, -1.6, 0.9)]
        for (dx, dy, a) in sticks {
            let s = NSBezierPath(roundedRect: NSRect(x: -1.2, y: -0.3, width: 2.4, height: 0.6), xRadius: 0.2, yRadius: 0.2)
            s.transform(using: AffineTransform(rotationByRadians: a)); s.transform(using: AffineTransform(translationByX: x + dx, byY: y + dy))
            inked(s, lc(255, 214, 90), lc(236, 170, 50), line: 0.22)
        }
    }

    static func labneh(_ x: CGFloat, _ y: CGFloat) {
        inked(oval(lP(x, y - 0.8), 3.2, 0.8), .white, lc(214, 220, 236), line: 0.4)
        let m = NSBezierPath(); m.move(to: lP(x - 2.4, y - 1.0)); m.curve(to: lP(x + 2.4, y - 1.0), controlPoint1: lP(x - 2.0, y - 2.4), controlPoint2: lP(x + 2.0, y - 2.4)); m.close()
        inked(m, lc(255, 252, 246), lc(236, 232, 220), line: 0.35)
        lc(150, 170, 40, 0.9).setFill(); oval(lP(x, y - 1.6), 1.0, 0.3).fill()
        lc(70, 150, 70).setFill(); oval(lP(x + 1.0, y - 2.0), 0.5, 0.25).fill()
        lc(150, 40, 40, 0.7).setFill(); dot(lP(x - 0.9, y - 1.7), 0.15).fill(); dot(lP(x - 0.5, y - 2.0), 0.12).fill()
    }

    static func veggies(_ x: CGFloat, _ y: CGFloat) {
        // the fresh plate: radishes, green onions, mint, a tomato, cucumber
        servingPlate(x, y, 3.9, band: nil)
        for k in 0..<3 {
            let p = NSBezierPath(); p.move(to: lP(x - 1.2 + CGFloat(k) * 0.4, y - 1.6)); p.curve(to: lP(x - 2.0 + CGFloat(k) * 0.9, y - 4.2), controlPoint1: lP(x - 1.0, y - 2.6), controlPoint2: lP(x - 1.8, y - 3.4))
            lc(90, 170, 70).setStroke(); p.lineWidth = 0.5; p.lineCapStyle = .round; p.stroke()
        }
        lc(70, 150, 70).setFill()
        for (dx, dy) in [(1.6, -2.6), (2.4, -2.0), (1.0, -2.0)] as [(CGFloat, CGFloat)] { oval(lP(x + dx, y + dy), 0.6, 0.45).fill() }
        inked(dot(lP(x - 2.2, y - 1.7), 0.7), lc(232, 60, 90), lc(190, 30, 60), line: 0.25)
        inked(dot(lP(x - 0.9, y - 1.6), 0.65), lc(232, 60, 90), lc(190, 30, 60), line: 0.25)
        inked(dot(lP(x + 0.5, y - 1.8), 0.9), lc(240, 70, 50), lc(200, 40, 30), line: 0.25)
        inked(oval(lP(x + 2.4, y - 1.4), 0.9, 0.5), lc(180, 220, 120), lc(110, 170, 70), line: 0.25)
    }

    static func jug(_ x: CGFloat, _ y: CGFloat) {
        // a glass jug of lemonade with mint, lemon slices and ice
        let h: CGFloat = 6.6, w: CGFloat = 2.3
        let body = NSBezierPath()
        body.move(to: lP(x - w + 0.5, y - h)); body.line(to: lP(x + w - 0.6, y - h))
        body.curve(to: lP(x + w, y), controlPoint1: lP(x + w + 0.5, y - h * 0.5), controlPoint2: lP(x + w, y - 1.0))
        body.line(to: lP(x - w, y))
        body.curve(to: lP(x - w + 0.5, y - h), controlPoint1: lP(x - w, y - 1.0), controlPoint2: lP(x - w - 0.5, y - h * 0.5))
        body.close()
        let handle = NSBezierPath(); handle.move(to: lP(x + w - 0.1, y - h + 1.0)); handle.curve(to: lP(x + w + 0.1, y - 1.6), controlPoint1: lP(x + w + 2.0, y - h + 0.8), controlPoint2: lP(x + w + 2.0, y - 2.0))
        ink.setStroke(); handle.lineWidth = 1.0; handle.stroke()
        lc(230, 244, 250).setStroke(); handle.lineWidth = 0.5; handle.stroke()
        NSGraphicsContext.saveGraphicsState(); body.addClip()
        lc(236, 246, 252).setFill(); body.fill()
        vgrad(NSRect(x: x - w - 1, y: y - h + 1.4, width: 2 * w + 2, height: h), [lemonade, lemonadeDeep])
        lc(255, 255, 255, 0.85).setFill()
        NSRect(x: x - 1.4, y: y - h + 1.8, width: 0.9, height: 0.8).fill(); NSRect(x: x + 0.3, y: y - h + 2.3, width: 0.8, height: 0.8).fill()
        inked(dot(lP(x - 0.4, y - 2.6), 0.75), lc(255, 246, 140), lc(240, 210, 60), line: 0.25)
        lc(80, 170, 80).setFill(); oval(lP(x + 0.9, y - h + 1.5), 0.6, 0.3).fill()
        lc(255, 255, 255, 0.55).setFill(); NSRect(x: x - w + 0.5, y: y - h + 0.6, width: 0.4, height: h - 1.6).fill()
        NSGraphicsContext.restoreGraphicsState()
        ink.setStroke(); body.lineWidth = 0.45; body.stroke()
        lc(255, 255, 255, 0.7).setStroke(); line(lP(x - w + 0.6, y - h), lP(x + w - 0.6, y - h), 0.3, lc(255, 255, 255, 0.7))
    }

    static func fruit(_ x: CGFloat, _ y: CGFloat) {
        let bowl = NSBezierPath()
        bowl.move(to: lP(x - 3.8, y - 1.7)); bowl.line(to: lP(x + 3.8, y - 1.7))
        bowl.curve(to: lP(x - 3.8, y - 1.7), controlPoint1: lP(x + 3.4, y + 0.4), controlPoint2: lP(x - 3.4, y + 0.4))
        inked(dot(lP(x - 1.6, y - 2.6), 1.25), lc(255, 160, 50), lc(236, 120, 30), line: 0.35)
        inked(dot(lP(x + 1.4, y - 2.7), 1.2), lc(230, 50, 60), lc(180, 24, 40), line: 0.35)
        for (dx, dy) in [(0.0, -3.6), (0.6, -2.9), (-0.6, -2.9), (0.0, -2.3)] as [(CGFloat, CGFloat)] {
            inked(dot(lP(x + dx, y + dy), 0.5), lc(150, 80, 150), lc(110, 50, 110), line: 0.2)
        }
        let ban = NSBezierPath(); ban.move(to: lP(x - 3.0, y - 2.0)); ban.curve(to: lP(x + 3.2, y - 2.2), controlPoint1: lP(x - 1.6, y - 1.4), controlPoint2: lP(x + 1.6, y - 1.4))
        lc(250, 220, 80).setStroke(); ban.lineWidth = 0.9; ban.lineCapStyle = .round; ban.stroke()
        inked(bowl, lc(140, 190, 220), lc(90, 140, 190), line: 0.4)
    }

    static func plate(_ x: CGFloat, _ y: CGFloat) {
        // someone's own plate: a little of everything, a fork beside it
        inked(oval(lP(x, y - 0.55), 2.4, 0.55), .white, lc(214, 220, 236), line: 0.4)
        lc(120, 190, 80).setFill(); oval(lP(x - 0.8, y - 0.8), 0.7, 0.3).fill()
        lc(244, 210, 150).setFill(); oval(lP(x + 0.7, y - 0.8), 0.7, 0.3).fill()
        lc(220, 60, 50).setFill(); dot(lP(x, y - 0.9), 0.22).fill()
    }

    static func glass(_ x: CGFloat, _ y: CGFloat) {
        // a tumbler of lemonade: yellow to the brim, a lemon wheel on the rim, a sprig of mint
        let g = NSBezierPath()
        g.move(to: lP(x - 1.1, y - 2.8)); g.line(to: lP(x + 1.1, y - 2.8)); g.line(to: lP(x + 0.85, y)); g.line(to: lP(x - 0.85, y)); g.close()
        NSGraphicsContext.saveGraphicsState(); g.addClip()
        vgrad(NSRect(x: x - 1.3, y: y - 2.5, width: 2.6, height: 2.6), [lc(255, 232, 110), lc(246, 196, 50)])
        lc(236, 248, 255).setFill(); NSRect(x: x - 1.3, y: y - 2.9, width: 2.6, height: 0.45).fill()
        lc(255, 255, 255, 0.85).setFill(); NSRect(x: x - 0.75, y: y - 2.3, width: 0.32, height: 1.9).fill()
        NSGraphicsContext.restoreGraphicsState()
        ink.setStroke(); g.lineWidth = 0.42; g.stroke()
        inked(dot(lP(x + 1.0, y - 2.7), 0.55), lc(255, 246, 140), lc(240, 210, 60), line: 0.25)
        lc(70, 160, 80).setFill(); oval(lP(x - 0.5, y - 3.05), 0.45, 0.25).fill()
    }

    static func babaGhanouj(_ x: CGFloat, _ y: CGFloat) {
        inked(oval(lP(x, y - 0.8), 3.3, 0.8), .white, lc(214, 220, 236), line: 0.4)
        let m = NSBezierPath(); m.move(to: lP(x - 2.5, y - 1.0)); m.curve(to: lP(x + 2.5, y - 1.0), controlPoint1: lP(x - 2.1, y - 2.7), controlPoint2: lP(x + 2.1, y - 2.7)); m.close()
        inked(m, lc(214, 190, 150), lc(180, 150, 110), line: 0.35)
        lc(200, 30, 60).setFill()
        for (dx, dy) in [(-1.0, -1.8), (0.3, -2.2), (1.2, -1.6), (-0.2, -1.5)] as [(CGFloat, CGFloat)] { dot(lP(x + dx, y + dy), 0.22).fill() }
        lc(90, 170, 70).setFill(); dot(lP(x + 0.6, y - 2.0), 0.25).fill()
    }
}

// MARK: - The script: who does what when, where every dish is (pure: the scene's own clock comes in as `t`)

/// Where a dish is.
enum LunchPlace: Equatable { case table(CGFloat), held(FamilyMember), away, dragged }
/// How it is held: in both hands (carried) or in the front hand (handed along, a glass raised).
enum LunchGrip { case both, front }

struct LunchItem {
    let id: Int
    let dish: LunchDish
    fileprivate(set) var places: [(t: Double, place: LunchPlace)]

    func place(at t: Double) -> LunchPlace {
        var p: LunchPlace = .away
        for e in places { if e.t <= t { p = e.place } else { break } }
        return p
    }
    /// Nothing is planned for it after `t`.
    func settled(after t: Double) -> Bool { places.last.map { $0.t <= t } ?? true }
}

/// One stretch of one person's afternoon.
struct LunchAct {
    enum Doing {
        case eat                                   // seated at their place, eating (FamilyArt's eat pose)
        case pose(FamilyPose)                      // seated, a pose from its beginning (a signature, a laugh, a cheer)
        case standPose(FamilyPose)                 // standing at x
        case walk(to: CGFloat)                     // standing, from x to `to` over the act
        case sit, rise                             // standing <-> seated at x (lowered behind the table)
        case away, appear, vanish                  // inside the house; fading in or out in the doorway
        case grill                                 // Baba at the mangal, turning the skewers
        case move(item: Int, from: CGPoint, to: CGPoint, grip: LunchGrip)   // the hands take a dish from one base to another
        case reach(from: CGPoint?, to: CGPoint?)   // the empty front hand (nil: where it rests)
        case toast(glass: Int, spot: CGPoint, raise: CGPoint)
        case doze                                  // the siesta: eyes heavy in the chair
    }
    var start: Double
    var end: Double
    var doing: Doing
    var x: CGFloat
    var facing: CGFloat
    var seated: Bool
    /// A dish carried in both hands meanwhile (walking, in the doorway, standing).
    var carry: Int?
    /// The walk's cadence (1 normal; a heavy pot is slower).
    var cadence: Double = 1
}

/// Where someone is when the next act is written for them.
struct LunchCue {
    var t: Double
    var x: CGFloat
    var facing: CGFloat
    var seated: Bool
    var carry: Int?
}

/// One person at one moment: exactly what FamilyArt.draw needs, plus what they hold.
struct LunchFigure {
    let member: FamilyMember
    var x: CGFloat
    var feetY: CGFloat
    var facing: CGFloat
    var pose: FamilyPose
    var poseT: Double
    var seated: Bool
    var walking: Bool
    var front: CGPoint? = nil
    var back: CGPoint? = nil
    var alpha: CGFloat = 1
    var held: (item: Int, base: CGPoint, grip: LunchGrip)? = nil
    /// Sitting down or getting up: lowered behind the table (clipped at the cloth's hem).
    var sinking = false
    var dozing = false
    /// How far a hand stops short of where its dish wants it (the stage keeps every hand within reach: ~0).
    var shortfall: CGFloat = 0
    var feet: CGPoint { CGPoint(x: x, y: feetY) }
    var prop: FamilyProp? { pose == .eat ? nil : FamilyProp.none }
}

final class LunchStage {

    let layout: LunchLayout
    /// The view's director picks with this (the preview seeds it).
    var random: () -> CGFloat = { CGFloat.random(in: 0..<1) }

    private(set) var plans: [FamilyMember: [LunchAct]] = [:]
    private(set) var items: [LunchItem] = []
    struct Bubble { let text: String; let x: CGFloat; let from: Double; let until: Double }
    private(set) var bubbles: [Bubble] = []
    private(set) var bursts: [(at: CGPoint, t: Double)] = []
    private(set) var flares: [Double] = []
    private(set) var haptics: [(t: Double, firm: Bool)] = []
    /// When the mangal has skewers on it (toggles).
    private(set) var grillLoad: [(t: Double, loaded: Bool)] = [(-.infinity, true)]
    /// The dish under her finger, and where along the table her finger is.
    private(set) var dragging: Int?
    private(set) var dragX: CGFloat = 0
    private(set) var dragStart: Double = 0
    private(set) var dragOffset: CGFloat = 0
    /// The glass each one drinks from.
    private(set) var glasses: [FamilyMember: Int] = [:]
    /// The director's memory: when each kind of thing last happened, how many dishes Mama has brought.
    var lastToast: Double = -.infinity, lastMore: Double = -.infinity, lastGrill: Double = -.infinity
    var moreCount = 0

    static let u = FamilyArt.unit
    static var tableTop: CGFloat { LunchArt.tableTop }

    init(layout: LunchLayout) {
        self.layout = layout
        for m in LunchLayout.order {
            plans[m] = [LunchAct(start: -.infinity, end: .infinity, doing: .eat, x: layout.seat(m), facing: LunchLayout.facing(m), seated: true, carry: nil)]
            glasses[m] = addItem(.glass, .table(Self.glassSpot(m, layout)))
        }
    }

    static func glassSpot(_ m: FamilyMember, _ L: LunchLayout) -> CGFloat { L.seat(m) + LunchLayout.facing(m) * 5.4 }

    // MARK: Dishes

    @discardableResult
    func addItem(_ d: LunchDish, _ p: LunchPlace, at t: Double = -.infinity) -> Int {
        items.append(LunchItem(id: items.count, dish: d, places: [(t, p)]))
        return items.count - 1
    }
    /// From `t` on, the dish is at `p` (anything planned for it after t is dropped).
    func setPlace(_ id: Int, _ p: LunchPlace, at t: Double) {
        items[id].places.removeAll { $0.t > t }
        items[id].places.append((t, p))
    }
    func place(_ id: Int, at t: Double) -> LunchPlace { items[id].place(at: t) }
    func tableX(_ id: Int, at t: Double) -> CGFloat? { if case .table(let x) = place(id, at: t) { return x }; return nil }
    func grillLoaded(at t: Double) -> Bool { grillLoad.last { $0.t <= t }?.loaded ?? true }
    func loadGrill(_ on: Bool, at t: Double) { grillLoad.removeAll { $0.t > t }; grillLoad.append((t, on)) }

    // MARK: Plans

    func act(_ m: FamilyMember, at t: Double) -> LunchAct {
        let p = plans[m]!
        var lo = 0, hi = p.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if p[mid].start <= t { lo = mid } else { hi = mid - 1 }
        }
        return p[lo]
    }

    private func append(_ m: FamilyMember, _ a: LunchAct) {
        var p = plans[m]!
        p.removeAll { $0.start >= a.start && $0.start > -.infinity }
        if p.isEmpty { p.append(LunchAct(start: -.infinity, end: a.start, doing: .eat, x: layout.seat(m), facing: LunchLayout.facing(m), seated: true, carry: nil)) }
        p[p.count - 1].end = a.start
        p.append(a)
        plans[m] = p
    }

    /// Eating at their place with nothing else planned: free for whatever comes next.
    func isFree(_ m: FamilyMember, at t: Double) -> Bool {
        guard let last = plans[m]?.last, last.end == .infinity, last.start <= t else { return false }
        if case .eat = last.doing { return true }
        return false
    }
    func isDozing(_ m: FamilyMember, at t: Double) -> Bool {
        if case .doze = act(m, at: t).doing { return true }
        return false
    }

    /// Where someone is at `t`, to write what they do next from there.
    func cue(_ m: FamilyMember, at t: Double) -> LunchCue {
        let a = act(m, at: t)
        return LunchCue(t: t, x: a.x, facing: a.facing, seated: a.seated, carry: a.carry)
    }

    /// Writes one act from the cue, and moves the cue on past it.
    func emit(_ m: FamilyMember, _ c: inout LunchCue, _ d: LunchAct.Doing, _ dur: Double, facing: CGFloat? = nil, cadence: Double = 1) {
        if let f = facing { c.facing = f }
        append(m, LunchAct(start: c.t, end: c.t + dur, doing: d, x: c.x, facing: c.facing, seated: c.seated, carry: c.carry, cadence: cadence))
        c.t += dur
        switch d {
        case .walk(let to): c.x = to
        case .sit: c.seated = true
        case .rise: c.seated = false
        default: break
        }
    }

    /// The open end of a plan: back at their place eating (seated), or standing where they are.
    func finish(_ m: FamilyMember, _ c: LunchCue) {
        if c.seated {
            append(m, LunchAct(start: c.t, end: .infinity, doing: .eat, x: layout.seat(m), facing: LunchLayout.facing(m), seated: true, carry: nil))
        } else {
            append(m, LunchAct(start: c.t, end: .infinity, doing: .standPose(.stand), x: c.x, facing: c.facing, seated: false, carry: c.carry))
        }
    }

    func say(_ text: String, x: CGFloat, from: Double, for d: Double) { bubbles.append(Bubble(text: text, x: x, from: from, until: from + d)) }
    func burst(at p: CGPoint, t: Double) { bursts.append((p, t)) }
    func flareUp(at t: Double) { flares.append(t) }
    func haptic(at t: Double, firm: Bool) { haptics.append((t, firm)); haptics.sort { $0.t < $1.t } }

    /// The haptics due after `from` up to `to` (in order): what a frame that just went from one to the other felt.
    func haptics(from: Double, to: Double) -> [Bool] { haptics.filter { $0.t > from && $0.t <= to }.map(\.firm) }

    /// How hot the coals are at t (0 calm ... 1 a flare-up).
    func flare(at t: Double) -> CGFloat {
        var f: CGFloat = 0
        for s in flares where t >= s && t < s + 1.6 {
            let a = t - s
            f = max(f, CGFloat(a < 0.12 ? a / 0.12 : max(0, 1 - (a - 0.12) / 1.45)))
        }
        return f
    }

    // MARK: Bodies and hands

    /// FamilyArt's order (it offsets everyone's breathing and gestures by it).
    static func phase(_ m: FamilyMember) -> Double { Double(FamilyMember.allCases.firstIndex(of: m)!) * 1.37 }

    /// How far into its own loop a pose has to start so the gesture plays from its beginning (FamilyArt shifts each
    /// member's hair flip, hair fix and yawn by their phase).
    static func lead(_ m: FamilyMember, _ p: FamilyPose) -> Double {
        let ph = phase(m)
        func back(_ off: Double, _ period: Double) -> Double {
            let r = off.truncatingRemainder(dividingBy: period)
            return r < 1e-9 ? 0 : period - r
        }
        switch p == .signature ? m.signature : p {
        case .hairFlip: return back(ph * 0.1, 2.4)
        case .fixHair: return back(ph * 0.1, 2.6)
        case .yawn: return back(ph * 0.2, 4.2) + 0.2
        default: return 0
        }
    }

    /// How long each one's own move takes, once.
    static func gestureLength(_ p: FamilyPose) -> Double {
        switch p {
        case .flex: return 2.8
        case .hairFlip: return 2.4
        case .laugh: return 1.8
        case .wave: return 2.0
        case .fixHair: return 2.4
        case .cheer: return 1.4
        case .yawn: return 3.0
        default: return 2.0
        }
    }

    /// How far a hand can go from its shoulder, in points: FamilyArt's 1.2 x the arm's length, with a margin (the
    /// shoulder below is an estimate; a hand sent further than FamilyArt allows would stop short of its dish).
    static func reach(_ m: FamilyMember) -> CGFloat {
        let full: CGFloat
        switch m {
        case .ahmad: full = 8.39
        case .baba: full = 8.17
        case .loulou: full = 8.13
        case .mama: full = 7.69
        case .yasso: full = 7.21
        }
        return full * 0.92
    }
    /// The shoulder (the arm's root) on one side, in the scene.
    static func joint(_ F: LunchFigure, _ side: FamilyHand) -> CGPoint {
        let sp = FamilyArt.shoulderPoint(F.member, side: side, pose: F.pose, feet: F.feet, t: F.poseT, facing: F.facing,
                                         walking: F.walking, seated: F.seated)
        let s: CGFloat = side == .front ? 1 : -1
        return CGPoint(x: sp.x + F.facing * s * 0.6 * u, y: sp.y + 1.9 * u)
    }
    /// How far from the middle of the body a seated person's hand reaches sideways, with the hand at `handY`.
    static func sideReach(_ m: FamilyMember, handY: CGFloat? = nil) -> CGFloat {
        let F = LunchFigure(member: m, x: 0, feetY: LunchArt.floorY, facing: 1, pose: .pass, poseT: 1, seated: true, walking: false)
        let j = joint(F, .front), r = reach(m)
        let dy = (handY ?? j.y) - j.y
        return j.x + sqrt(max(0, r * r - dy * dy))
    }
    /// Where a dish handed along meets the next hand: over the table, above the other dishes, beside the face.
    static var passHeight: CGFloat { tableTop - 4.4 }
    /// Where someone holds a dish close while they turn to the next one: low in front of them, under the chin.
    static var holdHeight: CGFloat { tableTop - 1.6 }
    static func clamp(_ p: CGPoint, from j: CGPoint, _ r: CGFloat) -> CGPoint {
        let d = hypot(p.x - j.x, p.y - j.y)
        guard d > r, d > 0 else { return p }
        return CGPoint(x: j.x + (p.x - j.x) * r / d, y: j.y + (p.y - j.y) * r / d)
    }

    /// Where the hands go to hold a dish whose base is at `base`.
    static func grip(_ d: LunchDish) -> (half: CGFloat, drop: CGFloat, frontDrop: CGFloat) {
        switch d {
        case .riz: return (4.0, 1.0, 0.5)
        case .mloukhiyeh: return (5.2, 3.55, 3.55)
        case .mashawi: return (4.8, 1.0, 0.5)
        case .coffee: return (4.0, 0.7, 0.4)
        case .knafeh: return (4.2, 0.8, 0.4)
        case .bread: return (3.4, 1.5, 1.0)
        case .tabbouleh, .fattoush, .olives, .fruit: return (d.halfWidth - 0.6, 1.6, 0.9)
        case .jug: return (2.6, 3.6, 3.6)
        case .glass: return (0.6, 0.9, 0.9)
        default: return (d.halfWidth - 0.8, 1.0, 0.4)
        }
    }
    static func hands(_ d: LunchDish, base: CGPoint, grip g: LunchGrip, facing f: CGFloat) -> (front: CGPoint, back: CGPoint?) {
        let q = grip(d)
        switch g {
        case .both:
            let a = CGPoint(x: base.x - f * q.half, y: base.y - q.drop), b = CGPoint(x: base.x + f * q.half, y: base.y - q.drop)
            return (b, a)
        case .front:
            return (CGPoint(x: base.x - f * (d == .glass ? 0 : 0.6), y: base.y - q.frontDrop), nil)
        }
    }
    /// The front hand resting on the table (seated) or hanging (standing).
    func restHand(_ F: LunchFigure) -> CGPoint {
        if F.seated { return CGPoint(x: F.x + F.facing * 2.8 * Self.u, y: Self.tableTop - 0.9 * Self.u) }
        return FamilyArt.handPoint(F.member, pose: .stand, hand: .front, feet: F.feet, t: F.poseT, facing: F.facing)
    }
    /// How a dish sits in front of someone carrying it (standing): ahead of them, at chest height.
    static func carryBase(_ m: FamilyMember, x: CGFloat, facing f: CGFloat, dish d: LunchDish) -> CGPoint {
        let F = LunchFigure(member: m, x: x, feetY: LunchArt.floorY, facing: f, pose: .stand, poseT: 0, seated: false, walking: false)
        let j = joint(F, .front)
        let forward: CGFloat = d == .mloukhiyeh ? 5.6 : 3.2
        let lift: CGFloat = d == .mloukhiyeh ? 0.4 : 1.1
        return CGPoint(x: x + f * forward, y: j.y + lift + grip(d).drop)
    }
    /// The drop from standing to seated (a sit is the standing figure lowered by this behind the table).
    static func sinkDepth(_ m: FamilyMember) -> CGFloat { m.height - FamilyArt.seatedCrown(m) }

    /// Dozing in the chair: the yawn pose at a moment between yawns (eyes heavy, arms down), with no blink.
    static func dozeTime(_ m: FamilyMember) -> Double {
        let ph = phase(m)
        var t = (3.1 - ph * 0.2).truncatingRemainder(dividingBy: 4.2)
        if t < 0 { t += 4.2 }
        for _ in 0..<30 where FamilyArt.blink(m, t: t) > 0 { t += 4.2 }
        return t
    }

    func figure(_ m: FamilyMember, at t: Double) -> LunchFigure {
        let a = act(m, at: t)
        let local = t - a.start
        let dur = a.end - a.start
        let k = CGFloat(dur.isFinite && dur > 0 ? min(1, max(0, local / dur)) : 1)
        let floor = LunchArt.floorY
        var F = LunchFigure(member: m, x: a.x, feetY: floor, facing: a.facing, pose: a.seated ? .sit : .stand,
                            poseT: t, seated: a.seated, walking: false)
        var frontTarget: CGPoint? = nil
        switch a.doing {
        case .eat:
            F.pose = .eat
        case .pose(let p):
            F.pose = p; F.poseT = local + Self.lead(m, p)
        case .standPose(let p):
            F.pose = p; F.poseT = p == .stand ? t : local + Self.lead(m, p)
        case .walk(let to):
            F.x = a.x + (to - a.x) * k
            F.pose = .walk; F.walking = true
            F.poseT = t * a.cadence
        case .sit:
            F.feetY = floor + lease(k) * Self.sinkDepth(m); F.sinking = true
        case .rise:
            F.feetY = floor + (1 - lease(k)) * Self.sinkDepth(m); F.sinking = true
        case .away:
            F.alpha = 0
        case .appear:
            F.alpha = lease(k)
        case .vanish:
            F.alpha = 1 - lease(k)
        case .grill:
            F.pose = .stand
            let g = layout.grill
            frontTarget = CGPoint(x: g + a.facing * 1.6 + 2.6 * lS(t * 2.3), y: 16.0 + 0.5 * lS(t * 4.6))
        case .move(let item, let from, let to, let grip):
            F.pose = a.seated ? .pass : .stand; F.poseT = a.seated ? 1.0 : t
            F.held = (item, lmixP(from, to, lease(k)), grip)
        case .reach(let from, let to):
            F.pose = a.seated ? .pass : .stand; F.poseT = a.seated ? 1.0 : t
            let rest = restHand(F)
            frontTarget = lmixP(from ?? rest, to ?? rest, lease(k))
        case .toast(let glass, let spot, let raise):
            F.pose = .wave
            F.poseT = local
            let s = CGFloat(local)
            let g0 = Self.hands(.glass, base: spot, grip: .front, facing: a.facing).front
            if s < 0.15 {
                frontTarget = lmixP(restHand(F), g0, lease(s / 0.15))
                F.held = (glass, spot, .front)
            } else {
                let bob = s > 0.4 && s < 1.2 ? -0.7 * abs(lS(Double(s - 0.4) * .pi * 2.5)) : 0
                let up = s < 0.4 ? lease((s - 0.15) / 0.25) : (s < 1.2 ? 1 : 1 - lease((s - 1.2) / 0.45))
                var base = lmixP(spot, raise, up)
                base.y += bob
                F.held = (glass, base, .front)
            }
        case .doze:
            F.pose = .yawn; F.poseT = Self.dozeTime(m); F.dozing = true
        }
        if let c = a.carry {
            var base = Self.carryBase(m, x: F.x, facing: F.facing, dish: items[c].dish)
            if F.walking { base.y += 0.25 * abs(lS(t * a.cadence * 2 * .pi * 1.7)) }
            F.held = (c, base, .both)
        }
        if let h = F.held, frontTarget == nil {
            let hs = Self.hands(items[h.item].dish, base: h.base, grip: h.grip, facing: F.facing)
            frontTarget = hs.front
            if let b = hs.back {
                F.back = Self.clamp(b, from: Self.joint(F, .back), Self.reach(m))
                F.shortfall = max(F.shortfall, hypot(F.back!.x - b.x, F.back!.y - b.y))
            }
        }
        if let f = frontTarget {
            F.front = Self.clamp(f, from: Self.joint(F, .front), Self.reach(m))
            F.shortfall = max(F.shortfall, hypot(F.front!.x - f.x, F.front!.y - f.y))
        }
        return F
    }

    // MARK: Writing sequences (the moment's script and the view's director use these)

    /// Up from the chair, behind it.
    func stand(_ m: FamilyMember, _ c: inout LunchCue) { if c.seated { emit(m, &c, .rise, 0.32) } }
    /// Down into their chair (walking there first).
    func sitDown(_ m: FamilyMember, _ c: inout LunchCue, speed: CGFloat = 16) {
        walkTo(m, &c, layout.seat(m), speed: speed)
        emit(m, &c, .sit, 0.34, facing: LunchLayout.facing(m))
    }
    func walkTo(_ m: FamilyMember, _ c: inout LunchCue, _ x: CGFloat, speed: CGFloat = 16, cadence: Double = 1) {
        let d = abs(x - c.x)
        guard d > 0.3 else { return }
        emit(m, &c, .walk(to: x), Double(d / speed), facing: x > c.x ? 1 : -1, cadence: cadence)
    }
    /// Standing, puts the dish they carry down on the table at `spot`.
    func putDown(_ m: FamilyMember, _ c: inout LunchCue, spot: CGFloat, duration: Double = 0.5, haptic: Bool = false) {
        guard let id = c.carry else { return }
        let from = Self.carryBase(m, x: c.x, facing: c.facing, dish: items[id].dish)
        c.carry = nil
        emit(m, &c, .move(item: id, from: from, to: CGPoint(x: spot, y: Self.tableTop), grip: .both), duration)
        setPlace(id, .table(spot), at: c.t)
        if haptic { self.haptic(at: c.t, firm: false) }
    }
    /// Standing, takes a dish (at `from`) into both hands to carry it.
    func pickUp(_ m: FamilyMember, _ c: inout LunchCue, _ id: Int, from: CGPoint, duration: Double = 0.45) {
        setPlace(id, .held(m), at: c.t)
        let to = Self.carryBase(m, x: c.x, facing: c.facing, dish: items[id].dish)
        emit(m, &c, .move(item: id, from: from, to: to, grip: .both), duration)
        c.carry = id
    }
    /// Seated, a gesture once.
    func gesture(_ m: FamilyMember, _ c: inout LunchCue, _ p: FamilyPose, length: Double? = nil) {
        emit(m, &c, .pose(p == .signature ? m.signature : p), length ?? Self.gestureLength(p == .signature ? m.signature : p))
    }

    /// Hand to hand along the table: `chain[0]` takes the dish from the table, each passes it to the next, the last
    /// puts it down at `spot` (default: the best free place by them). Returns when it is down.
    @discardableResult
    func handAlong(_ id: Int, chain: [FamilyMember], at t: Double, spot: CGFloat? = nil) -> Double {
        guard chain.count >= 2, let dx = tableX(id, at: t) else { return t }
        let L = layout, top = Self.tableTop
        let dish = items[id].dish
        let dir: CGFloat = L.seat(chain[1]) > L.seat(chain[0]) ? 1 : -1
        // the first one turns to the dish, takes it, brings it in front of them
        var gc = cue(chain[0], at: t)
        let f0: CGFloat = abs(dx - L.seat(chain[0])) < 1 ? dir : (dx > L.seat(chain[0]) ? 1 : -1)
        let tableBase = CGPoint(x: dx, y: top)
        emit(chain[0], &gc, .reach(from: nil, to: Self.hands(dish, base: tableBase, grip: .front, facing: f0).front), 0.35, facing: f0)
        setPlace(id, .held(chain[0]), at: gc.t)
        var held = CGPoint(x: L.seat(chain[0]), y: Self.holdHeight)
        emit(chain[0], &gc, .move(item: id, from: tableBase, to: held, grip: .front), 0.4)
        var giver = chain[0]
        for (i, r) in chain.dropFirst().enumerated() {
            let gs = L.seat(giver), rs = L.seat(r)
            let handY = Self.passHeight - Self.grip(dish).frontDrop
            let rg = Self.sideReach(giver, handY: handY) + 0.6, rr = Self.sideReach(r, handY: handY) + 0.6
            let meet = CGPoint(x: gs + (rs - gs) * rg / (rg + rr), y: Self.passHeight)
            // both reach out together; the dish changes hands where they meet
            let start = gc.t
            emit(giver, &gc, .move(item: id, from: held, to: meet, grip: .front), 0.5, facing: dir)
            var rc = cue(r, at: start)
            emit(r, &rc, .reach(from: nil, to: Self.hands(dish, base: meet, grip: .front, facing: -dir).front), 0.5, facing: -dir)
            setPlace(id, .held(r), at: rc.t)
            emit(giver, &gc, .reach(from: Self.hands(dish, base: meet, grip: .front, facing: dir).front, to: nil), 0.28)
            finish(giver, gc)
            if i == chain.count - 2 {
                let x = spot ?? freeSpot(near: r, for: dish, at: rc.t, avoiding: id)
                let down = CGPoint(x: x, y: top)
                let fr: CGFloat = abs(x - rs) < 1 ? -dir : (x > rs ? 1 : -1)
                emit(r, &rc, .move(item: id, from: meet, to: down, grip: .front), 0.5, facing: fr)
                setPlace(id, .table(x), at: rc.t)
                emit(r, &rc, .reach(from: Self.hands(dish, base: down, grip: .front, facing: fr).front, to: nil), 0.25)
                finish(r, rc)
                return rc.t
            }
            // brought close (still facing the giver), then turned to the next with it in front of them
            held = CGPoint(x: rs, y: Self.holdHeight)
            emit(r, &rc, .move(item: id, from: meet, to: held, grip: .front), 0.35)
            giver = r; gc = rc
        }
        return gc.t
    }

    /// Where someone puts a dish down: in front of them if it is low and the place is free, else the nearest free
    /// gap beside them (a tall dish in front of a face would hide it).
    func freeSpot(near m: FamilyMember, for d: LunchDish, at t: Double, avoiding: Int? = nil) -> CGFloat {
        let s = layout.seat(m)
        var candidates: [CGFloat] = []
        if d.height <= 3.0 { candidates.append(s) }
        for side in [CGFloat(-1), 1] {
            if let n = LunchLayout.neighbour(m, side) { candidates.append((s + layout.seat(n)) / 2) }
            else { candidates.append(s + side * 11) }
        }
        if d.height <= 3.0 { candidates += [s - 2.6, s + 2.6] }
        for x in candidates where isFree(x: x, halfWidth: d.halfWidth, at: t, avoiding: avoiding) { return x }
        return candidates.first ?? s
    }

    /// No dish on the table (glasses aside) overlaps a dish this wide at x.
    func isFree(x: CGFloat, halfWidth hw: CGFloat, at t: Double, avoiding: Int? = nil) -> Bool {
        for it in items where it.id != avoiding && it.dish != .glass {
            if let ix = tableX(it.id, at: t), abs(ix - x) < hw + it.dish.halfWidth - 1.2 { return false }
        }
        return true
    }

    /// Everyone raises their lemonade. Returns when the glasses are down.
    @discardableResult
    func toast(_ who: [FamilyMember], at t: Double) -> Double {
        var end = t
        for (i, m) in who.enumerated() {
            guard let g = glasses[m], let gx = tableX(g, at: t) else { continue }
            var c = cue(m, at: t + Double(i) * 0.04)
            let f = LunchLayout.facing(m)
            let F = LunchFigure(member: m, x: layout.seat(m), feetY: LunchArt.floorY, facing: f, pose: .wave, poseT: 0.5, seated: true, walking: false)
            let j = Self.joint(F, .front)
            let raise = CGPoint(x: layout.seat(m) + f * 6.0, y: j.y - 4.2)
            setPlace(g, .held(m), at: c.t)
            emit(m, &c, .toast(glass: g, spot: CGPoint(x: gx, y: Self.tableTop), raise: raise), 1.7, facing: f)
            setPlace(g, .table(gx), at: c.t)
            burst(at: CGPoint(x: raise.x, y: raise.y - 3.4), t: t + 0.6)
            finish(m, c)
            end = max(end, c.t)
        }
        let mid = (layout.seat(.loulou) + layout.seat(.ahmad)) / 2
        say("Sahtein!", x: mid, from: t + 0.35, for: 1.45)
        haptic(at: t + 0.6, firm: true)
        return end
    }
}

// MARK: - The moment's script, the ongoing lunch's director

extension LunchStage {

    /// The family's dishes when everyone is at the table (the moment ends like this; the ongoing lunch starts so).
    struct Dishes {
        var hummus = 0, fattoush = 0, labneh = 0, riz = 0, tabbouleh = 0, knafeh = 0, pot = 0, mashawi = 0
    }

    /// The table before the family brings the hot dishes out: the cold mezze already on it.
    private func setColdTable() -> Dishes {
        let o = layout.origin
        var d = Dishes()
        d.hummus = addItem(.hummus, .table(o - 11))
        d.fattoush = addItem(.fattoush, .table(o - 21.5))
        d.labneh = addItem(.labneh, .table(o - 30.3))
        return d
    }

    /// Sunday lunch, the moment (14.3 s): Mama brings the riz a djej out and waves Ahmad on, Ahmad carries the giant
    /// pot of mloukhiyeh out (slowly: it is heavy), sets it down with a thump and flexes, Baba takes the mashawi off the
    /// grill and brings it, laughing; Yasso flips her curls; Loulou arrives late with a tray of knafeh and everyone
    /// cheers ("Loulou!"); the tabbouleh goes hand to hand from Ahmad to Loulou to Mama while Baba laughs again; everyone
    /// raises their lemonade: "Sahtein!" (a firm tap on the clink).
    static func sundayMoment(layout L: LunchLayout) -> (stage: LunchStage, length: Double) {
        let s = LunchStage(layout: L)
        let o = L.origin, door = L.door
        var d = s.setColdTable()
        d.tabbouleh = s.addItem(.tabbouleh, .table(o + 82.75))
        d.riz = s.addItem(.riz, .held(.mama))
        d.pot = s.addItem(.mloukhiyeh, .away)
        d.mashawi = s.addItem(.mashawi, .away)
        d.knafeh = s.addItem(.knafeh, .away)

        // Mama, out of the door with the riz a djej
        var m = LunchCue(t: 0, x: door, facing: -1, seated: false, carry: d.riz)
        s.emit(.mama, &m, .appear, 0.35)
        s.walkTo(.mama, &m, o + 15)
        s.putDown(.mama, &m, spot: o + 11)
        s.sitDown(.mama, &m)
        s.say("Yalla!", x: L.seat(.mama), from: m.t + 0.2, for: 1.5)
        s.gesture(.mama, &m, .wave)
        s.finish(.mama, m)

        // Ahmad, the giant pot (heavy: slow steps), a thump on the table, then the biceps
        var a = LunchCue(t: 0, x: door, facing: 1, seated: false, carry: nil)
        s.emit(.ahmad, &a, .away, 1.25)
        a.carry = d.pot
        s.setPlace(d.pot, .held(.ahmad), at: a.t)
        s.emit(.ahmad, &a, .appear, 0.35)
        s.walkTo(.ahmad, &a, o + 52, speed: 10, cadence: 0.72)
        s.putDown(.ahmad, &a, spot: o + 57.5, duration: 0.55, haptic: true)
        s.walkTo(.ahmad, &a, L.seat(.ahmad), speed: 18)
        s.emit(.ahmad, &a, .standPose(.flex), 1.45, facing: -1)
        s.emit(.ahmad, &a, .sit, 0.34, facing: -1)
        s.finish(.ahmad, a)

        // Baba at the grill, then the mashawi to the table
        var b = LunchCue(t: 0, x: L.grill, facing: -1, seated: false, carry: nil)
        s.emit(.baba, &b, .grill, 2.9)
        s.flareUp(at: 1.1)
        s.loadGrill(false, at: b.t)
        s.pickUp(.baba, &b, d.mashawi, from: CGPoint(x: L.grill, y: 16.6))
        s.walkTo(.baba, &b, o + 113)
        s.putDown(.baba, &b, spot: o + 109.75)
        s.sitDown(.baba, &b)
        s.gesture(.baba, &b, .laugh, length: 1.0)
        s.finish(.baba, b)

        // Yasso's curls
        var y = s.cue(.yasso, at: 0.45)
        s.gesture(.yasso, &y, .hairFlip)
        s.finish(.yasso, y)

        // Loulou, late, with knafeh: everyone cheers
        let arrive = 6.7
        var l = LunchCue(t: 0, x: door, facing: 1, seated: false, carry: nil)
        s.emit(.loulou, &l, .away, arrive)
        l.carry = d.knafeh
        s.setPlace(d.knafeh, .held(.loulou), at: arrive)
        s.emit(.loulou, &l, .appear, 0.35)
        s.walkTo(.loulou, &l, L.seat(.loulou), speed: 15)
        s.putDown(.loulou, &l, spot: L.seat(.loulou))
        s.emit(.loulou, &l, .sit, 0.34, facing: 1)
        s.gesture(.loulou, &l, .fixHair, length: 1.35)
        s.finish(.loulou, l)
        s.haptic(at: arrive + 0.15, firm: false)
        s.haptic(at: arrive + 0.75, firm: false)
        s.say("Loulou!", x: L.seat(.yasso), from: arrive + 0.2, for: 1.9)
        for (i, who) in [FamilyMember.yasso, .mama, .ahmad, .baba].enumerated() {
            var c = s.cue(who, at: arrive + 0.25 + Double(i) * 0.06)
            s.gesture(who, &c, .cheer, length: 1.45)
            s.finish(who, c)
        }

        // the tabbouleh, hand to hand: Ahmad, Loulou, Mama (who puts it down by the door)
        let passAt = 9.25
        let down = s.handAlong(d.tabbouleh, chain: [.ahmad, .loulou, .mama], at: passAt)
        var bl = s.cue(.baba, at: passAt + 1.4)
        s.gesture(.baba, &bl, .laugh, length: 1.2)
        s.finish(.baba, bl)

        // and the toast
        let toastAt = max(down + 0.3, 12.2)
        let end = s.toast(LunchLayout.order, at: toastAt)
        return (s, end + 0.25)
    }

    /// The ongoing lunch: everyone at the table, every dish out (as the moment ends), the grill loaded again.
    static func ongoing(layout L: LunchLayout) -> LunchStage {
        let s = LunchStage(layout: L)
        let o = L.origin
        var d = s.setColdTable()
        d.riz = s.addItem(.riz, .table(o + 11))
        d.tabbouleh = s.addItem(.tabbouleh, .table(L.door))
        d.knafeh = s.addItem(.knafeh, .table(L.seat(.loulou)))
        d.pot = s.addItem(.mloukhiyeh, .table(o + 57.5))
        d.mashawi = s.addItem(.mashawi, .table(o + 109.75))
        _ = d
        return s
    }

    // MARK: What she does

    enum Reaction: String { case signature, pass, flare, more, toast, wake, nothing }

    /// A tap at x (the bar only says where along it). Someone does their own move; a dish goes down the table; the
    /// coals flare; Mama brings more (left end); everyone toasts (right end). During the siesta: everyone wakes.
    @discardableResult
    func tap(at x: CGFloat, t: Double) -> Reaction {
        if LunchLayout.order.contains(where: { isDozing($0, at: t) }) { wake(at: t); return .wake }
        let L = layout
        // a dish (not a glass, not the pot or the mashawi: too heavy to pass)
        if let id = dish(at: x, t: t, passable: true), passAlong(id, at: t) { return .pass }
        // the grill (even with Baba at it)
        if abs(x - L.grill) <= 8 {
            flareUp(at: t)
            if isFree(.baba, at: t) { var c = cue(.baba, at: t + 0.1); gesture(.baba, &c, .laugh, length: 1.3); finish(.baba, c) }
            haptic(at: t + 0.12, firm: false)
            return .flare
        }
        // someone
        let figs = LunchLayout.order.map { figure($0, at: t) }
        if let near = figs.filter({ $0.alpha > 0.5 && abs($0.x - x) <= 9 }).min(by: { abs($0.x - x) < abs($1.x - x) }) {
            if isFree(near.member, at: t) { signature(near.member, at: t); return .signature }
            return .nothing
        }
        if x > L.familyTable.upperBound {
            let who = LunchLayout.order.filter { isFree($0, at: t) }
            if who.count >= 3 { toast(who, at: t); lastToast = t; return .toast }
            return .nothing
        }
        return bringMore(at: t) ? .more : .nothing
    }

    /// The dish under x on the table, if one is there.
    func dish(at x: CGFloat, t: Double, passable: Bool) -> Int? {
        let candidates = items.filter { it in
            guard it.dish != .glass, it.settled(after: t), let ix = tableX(it.id, at: t), abs(ix - x) <= max(3, it.dish.halfWidth) + 0.6 else { return false }
            return !passable || (it.dish != .mloukhiyeh && it.dish != .mashawi && it.dish != .jug)
        }
        return candidates.min { abs(tableX($0.id, at: t)! - x) < abs(tableX($1.id, at: t)! - x) }?.id
    }

    /// The nearest free person takes the dish and it goes hand to hand toward the far end, as far as people are free.
    @discardableResult
    func passAlong(_ id: Int, at t: Double) -> Bool {
        guard let dx = tableX(id, at: t), items[id].settled(after: t) else { return false }
        let order = LunchLayout.order
        guard let first = order.filter({ isFree($0, at: t) && abs(layout.seat($0) - dx) <= Self.sideReach($0) + 1.5 })
            .min(by: { abs(layout.seat($0) - dx) < abs(layout.seat($1) - dx) }) else { return false }
        let i0 = order.firstIndex(of: first)!
        let dir = i0 < 2 ? 1 : (i0 > 2 ? -1 : (random() < 0.5 ? -1 : 1))
        var chain = [first]
        var i = i0 + dir
        while order.indices.contains(i), isFree(order[i], at: t), chain.count < 4 { chain.append(order[i]); i += dir }
        guard chain.count >= 2 else { return false }
        handAlong(id, chain: chain, at: t)
        return true
    }

    func signature(_ m: FamilyMember, at t: Double) {
        var c = cue(m, at: t)
        gesture(m, &c, .signature)
        finish(m, c)
    }

    /// Mama gets up, goes in, and comes back with something else (low dishes first): "Sahtein!".
    @discardableResult
    func bringMore(at t: Double) -> Bool {
        guard isFree(.mama, at: t) else { return false }
        let L = layout, o = L.origin
        let menu: [LunchDish] = [.kibbeh, .warak, .fries, .babaGhanouj, .bread, .veggies, .fruit, .olives, .pickles]
        let dish = menu[moreCount % menu.count]
        let spots: [CGFloat] = [L.door, o + 82.75, o - 11, o + 11, o + 57.5, o + 109.75, o - 21.5, o - 30.3]
        guard let spot = spots.first(where: { isFree(x: $0, halfWidth: dish.halfWidth, at: t) }) else {
            var c = cue(.mama, at: t)
            gesture(.mama, &c, .wave)
            finish(.mama, c)
            say("Kamen?", x: L.seat(.mama), from: t + 0.2, for: 1.6)
            return true
        }
        moreCount += 1
        let id = addItem(dish, .away)
        var c = cue(.mama, at: t)
        stand(.mama, &c)
        walkTo(.mama, &c, L.door)
        emit(.mama, &c, .vanish, 0.35)
        emit(.mama, &c, .away, 1.3)
        c.carry = id
        setPlace(id, .held(.mama), at: c.t)
        emit(.mama, &c, .appear, 0.35)
        let standX = spot + (spot < L.door ? 3.2 : -3.2)
        walkTo(.mama, &c, standX)
        c.facing = spot < c.x ? -1 : 1
        putDown(.mama, &c, spot: spot)
        say("Sahtein!", x: spot, from: c.t - 0.2, for: 1.4)
        haptic(at: c.t, firm: false)
        sitDown(.mama, &c)
        finish(.mama, c)
        lastMore = t
        return true
    }

    /// Baba goes back to the grill for the next batch, then back to his place.
    @discardableResult
    func grillTrip(at t: Double) -> Bool {
        guard isFree(.baba, at: t) else { return false }
        let L = layout
        var c = cue(.baba, at: t)
        stand(.baba, &c)
        walkTo(.baba, &c, L.grill)
        loadGrill(true, at: c.t)
        flareUp(at: c.t + 1.0)
        emit(.baba, &c, .grill, 3.2, facing: -1)
        sitDown(.baba, &c)
        finish(.baba, c)
        lastGrill = t
        return true
    }

    /// The family's own life while she watches: a laugh, someone's move, a dish passed, Baba at the grill, more food,
    /// now and then a toast. Picked with `random`.
    @discardableResult
    func ambient(at t: Double) -> Reaction {
        let free = LunchLayout.order.filter { isFree($0, at: t) }
        guard !free.isEmpty else { return .nothing }
        var options: [(Reaction, CGFloat)] = [(.signature, 4)]
        if free.contains(.baba) { options.append((.flare, t - lastGrill > 25 ? 1.2 : 0)) }
        options.append((.pass, 3))
        if free.contains(.mama) { options.append((.more, t - lastMore > 30 ? 0.8 : 0)) }
        if free.count >= 4 { options.append((.toast, t - lastToast > 45 ? 0.6 : 0)) }
        let total = options.reduce(0) { $0 + $1.1 }
        var r = random() * total
        var pick = Reaction.signature
        for (o, w) in options { if r < w { pick = o; break }; r -= w }
        switch pick {
        case .signature:
            // Baba's laugh comes up most
            let m = free.contains(.baba) && random() < 0.35 ? .baba : free[min(free.count - 1, Int(random() * CGFloat(free.count)))]
            signature(m, at: t)
            return .signature
        case .pass:
            let ids = items.filter { $0.dish != .glass && $0.dish != .mloukhiyeh && $0.dish != .mashawi && $0.settled(after: t) && tableX($0.id, at: t) != nil }
                .map(\.id).filter { id in free.contains { abs(layout.seat($0) - tableX(id, at: t)!) <= Self.sideReach($0) } }
            if !ids.isEmpty, passAlong(ids[min(ids.count - 1, Int(random() * CGFloat(ids.count)))], at: t) { return .pass }
            signature(free[0], at: t)
            return .signature
        case .flare: return grillTrip(at: t) ? .flare : .nothing
        case .more: return bringMore(at: t) ? .more : .nothing
        case .toast: toast(free, at: t); lastToast = t; return .toast
        default: return .nothing
        }
    }

    // MARK: The siesta

    /// Everyone yawns and dozes off in their chair (when all five are at their places). Returns whether it started.
    @discardableResult
    func siesta(at t: Double) -> Bool {
        guard LunchLayout.order.allSatisfy({ isFree($0, at: t) }) else { return false }
        for (i, m) in [FamilyMember.baba, .ahmad, .mama, .yasso, .loulou].enumerated() {
            var c = cue(m, at: t + Double(i) * 0.45)
            gesture(m, &c, .yawn)
            rest(m, c, .doze)
        }
        return true
    }

    /// Open-ended: from the cue on, `doing` until something else is written.
    func rest(_ m: FamilyMember, _ c: LunchCue, _ doing: LunchAct.Doing) {
        append(m, LunchAct(start: c.t, end: .infinity, doing: doing, x: c.x, facing: c.facing, seated: c.seated, carry: c.carry))
    }

    /// Up again: a little jolt in every chair, then back to eating.
    func wake(at t: Double) {
        for (i, m) in LunchLayout.order.enumerated() where isDozing(m, at: t) || plans[m]!.last.map({ if case .doze = $0.doing { return true }; return false }) == true {
            var c = cue(m, at: t + Double(i) * 0.07)
            c.facing = LunchLayout.facing(m)
            gesture(m, &c, .cheer, length: 0.8)
            finish(m, c)
        }
        haptic(at: t + 0.05, firm: false)
    }

    /// All five asleep and nothing else moving: the picture can hold still (the view stops its clock).
    func isStill(at t: Double) -> Bool {
        guard LunchLayout.order.allSatisfy({ m in
            let a = act(m, at: t)
            if case .doze = a.doing { return t >= a.start + 0.05 }
            return false
        }) else { return false }
        if bubbles.contains(where: { t < $0.until }) { return false }
        if bursts.contains(where: { t < $0.t + 1.0 }) { return false }
        if flares.contains(where: { t < $0 + 1.6 }) { return false }
        return dragging == nil
    }

    // MARK: Dragging a dish along the table

    /// She put a finger on a dish (at `x`) and moved it: it lifts and follows her finger from there.
    func beginDrag(_ id: Int, grabbedAt x: CGFloat, t: Double) {
        guard let ix = tableX(id, at: t) else { return }
        dragging = id
        dragOffset = ix - x
        dragX = ix
        dragStart = t
        setPlace(id, .dragged, at: t)
    }
    func drag(to x: CGFloat) {
        guard dragging != nil else { return }
        dragX = min(layout.table.upperBound - 4, max(layout.table.lowerBound + 4, x + dragOffset))
    }
    /// She let go: it lands where it is, and whoever it landed by is delighted.
    @discardableResult
    func endDrag(at t: Double) -> FamilyMember? {
        guard let id = dragging else { return nil }
        dragging = nil
        setPlace(id, .table(dragX), at: t)
        haptic(at: t, firm: false)
        guard let m = LunchLayout.order.filter({ isFree($0, at: t) && abs(layout.seat($0) - dragX) <= 12 })
            .min(by: { abs(layout.seat($0) - dragX) < abs(layout.seat($1) - dragX) }) else { return nil }
        var c = cue(m, at: t + 0.05)
        gesture(m, &c, .cheer, length: 1.1)
        finish(m, c)
        say("Sahtein!", x: layout.seat(m), from: t + 0.1, for: 1.3)
        return m
    }
}

// MARK: - One frame

extension LunchArt {

    /// The cached layers, by key (the preview checks each is painted once, at >= 2x).
    static let layerKeys = ["lunch.sky", "lunch.balcony", "lunch.table"]

    /// The whole lunch at `t`, top-down, in `r` (its origin is the bar's left end). The still layers come from
    /// `scenery` (painted once at >= 2x), or are painted straight in without one.
    static func drawScene(_ s: LunchStage, at t: Double, in r: NSRect, scenery: CelebrationScenery?) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let L = s.layout
        windowScale = scenery?.windowScale ?? 0
        func layer(_ key: String, _ paint: () -> Void) {
            paintingLayer = true
            defer { paintingLayer = false }
            if let sc = scenery { sc.draw(key, in: r, paint: paint) } else { paint() }
        }
        layer("lunch.sky") { drawSky(L) }
        drawSeaLife(L, t: t)
        layer("lunch.balcony") { drawBalcony(L) }

        // the family: whoever is standing or walking is behind the chairs; then everyone seated
        let figs = LunchLayout.order.map { s.figure($0, at: t) }
        for F in figs where !F.seated && F.alpha > 0.01 { drawFigure(F, s) }
        for F in figs where F.seated && F.alpha > 0.01 { drawFigure(F, s) }
        drawGrill(at: L.grill, t: t, flare: s.flare(at: t), skewers: s.grillLoaded(at: t))
        layer("lunch.table") { drawTable(L) }

        // the family's own dishes on the table (they move)
        for it in s.items where it.dish != .glass {
            if case .table(let x) = it.place(at: t) { drawDish(it.dish, at: lP(x, tableTop), t: t, steam: true) }
        }
        for it in s.items where it.dish == .glass {
            if case .table(let x) = it.place(at: t) { drawDish(.glass, at: lP(x, tableTop), t: t) }
        }
        // the one under her finger, lifted a little, its shadow on the cloth
        if let id = s.dragging {
            let d = s.items[id].dish
            let lift = 1.6 + 0.25 * lS((t - s.dragStart) * 7)
            lc(60, 30, 50, 0.22).setFill(); oval(lP(s.dragX, tableTop + 0.6), d.halfWidth * 0.9, 0.6).fill()
            g.saveGState()
            g.translateBy(x: s.dragX, y: tableTop - lift)
            g.rotate(by: 0.04 * lS((t - s.dragStart) * 5))
            drawDish(d, at: .zero, t: t, steam: true)
            g.restoreGState()
        }
        // what they carry or hand along: the dish, then their hands over it
        for F in figs where F.alpha > 0.01 {
            guard let h = F.held else { continue }
            let d = s.items[h.item].dish
            drawDish(d, at: h.base, t: t, steam: true)
            if d != .glass { redrawHands(F, [F.front, F.back].compactMap { $0 }) }     // a glass is held from behind
        }
        // smoke from the grill, sparkles over raised glasses, the siesta's z's, words
        drawSmoke(at: L.grill, t: t, flare: s.flare(at: t))
        for b in s.bursts where t >= b.t && t < b.t + 0.9 { drawBurst(at: b.at, age: t - b.t) }
        if figs.contains(where: { $0.dozing }) {
            for (m, dt) in [(FamilyMember.baba, 0.0), (.ahmad, 1.3)] {
                let c = FamilyArt.headCenter(m, pose: .yawn, feet: lP(L.seat(m), floorY), t: LunchStage.dozeTime(m), facing: LunchLayout.facing(m), seated: true)
                FamilyArt.drawZzz(at: lP(c.x + 4.5, c.y - 6.5), t: t + dt, scale: 0.85)
            }
        }
        for b in s.bubbles where t >= b.from && t < b.until { drawBubble(b.text, x: b.x, age: t - b.from, left: b.until - t, width: L.width) }
    }

    /// One of the family, as the stage says, with the glass they raise behind their hand.
    static func drawFigure(_ F: LunchFigure, _ s: LunchStage) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        if F.sinking { g.clip(to: CGRect(x: F.x - 40, y: -10, width: 80, height: hem + 10)) }
        if F.alpha < 0.99 { g.setAlpha(F.alpha); g.beginTransparencyLayer(auxiliaryInfo: nil) }
        FamilyArt.draw(F.member, pose: F.pose, feet: F.feet, t: F.poseT, facing: F.facing, walking: F.walking,
                       seated: F.seated, prop: F.prop, frontHand: F.front, backHand: F.back)
        if F.alpha < 0.99 { g.endTransparencyLayer() }
        g.restoreGState()
    }

    /// The hands drawn again over a dish they hold: the same figure, clipped to a little round each hand, above the
    /// table's edge.
    static func redrawHands(_ F: LunchFigure, _ hands: [CGPoint]) {
        guard let g = NSGraphicsContext.current?.cgContext, !hands.isEmpty else { return }
        g.saveGState()
        let p = CGMutablePath()
        for h in hands { p.addEllipse(in: CGRect(x: h.x - 2.05, y: h.y - 2.05, width: 4.1, height: 4.1)) }
        g.addPath(p); g.clip()
        g.clip(to: CGRect(x: F.x - 40, y: -10, width: 80, height: tableTop + 10))
        if F.alpha < 0.99 { g.setAlpha(F.alpha); g.beginTransparencyLayer(auxiliaryInfo: nil) }
        FamilyArt.draw(F.member, pose: F.pose, feet: F.feet, t: F.poseT, facing: F.facing, walking: F.walking,
                       seated: F.seated, prop: F.prop, frontHand: F.front, backHand: F.back)
        if F.alpha < 0.99 { g.endTransparencyLayer() }
        g.restoreGState()
    }

    static func drawBurst(at c: CGPoint, age: Double) {
        let k = CGFloat(age / 0.9)
        for i in 0..<5 {
            let a = CGFloat(i) * 2 * .pi / 5 - .pi / 2
            let d = 1.2 + 3.4 * lease(k * 1.4)
            sparkle(lP(c.x + cos(a) * d, c.y + sin(a) * d * 0.8), 1.3 * (1 - k) + 0.2, alpha: 1 - k)
        }
        sparkle(c, 1.8 * (1 - k), color: .white, alpha: 1 - k)
    }

    static let bubbleFont = NSFont.systemFont(ofSize: 6.4, weight: .heavy)

    /// Where a speech bubble goes: over the speaker, kept 2 pt inside both ends of the bar, under the top edge.
    static func bubbleRect(_ text: String, x: CGFloat, width W: CGFloat) -> NSRect {
        let size = (text as NSString).size(withAttributes: [.font: bubbleFont])
        let w = size.width + 5, h: CGFloat = 7.4
        let cx = min(W - w / 2 - 2, max(w / 2 + 2, x))
        return NSRect(x: cx - w / 2, y: 0.7, width: w, height: h)
    }

    /// A speech bubble over the family (pops in, fades out), kept inside the bar.
    static func drawBubble(_ text: String, x: CGFloat, age: Double, left: Double, width W: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let attrs: [NSAttributedString.Key: Any] = [.font: bubbleFont, .foregroundColor: lc(70, 26, 70)]
        let size = (text as NSString).size(withAttributes: attrs)
        let pop = age < 0.18 ? CGFloat(1.15 * lease(CGFloat(age / 0.18))) : (age < 0.3 ? 1.15 - 0.15 * lease(CGFloat((age - 0.18) / 0.12)) : 1)
        let fade = CGFloat(min(1, left / 0.25))
        let r = bubbleRect(text, x: x, width: W)
        let cx = r.midX
        g.saveGState()
        g.setAlpha(fade)
        g.translateBy(x: cx, y: r.midY); g.scaleBy(x: pop, y: pop); g.translateBy(x: -cx, y: -r.midY)
        let tailX = min(r.maxX - 2.5, max(r.minX + 2.5, x))
        let path = NSBezierPath(roundedRect: r, xRadius: 3.4, yRadius: 3.4)
        let tail = NSBezierPath()
        tail.move(to: lP(tailX - 1.4, r.maxY - 0.4)); tail.line(to: lP(tailX + 0.3, r.maxY + 1.9)); tail.line(to: lP(tailX + 1.4, r.maxY - 0.4)); tail.close()
        path.append(tail)
        path.windingRule = .nonZero
        NSColor.white.setFill(); path.fill()
        ink.setStroke(); path.lineWidth = 0.55; path.stroke()
        NSColor.white.setFill(); NSRect(x: tailX - 1.1, y: r.maxY - 0.9, width: 2.2, height: 0.8).fill()
        (text as NSString).draw(at: NSPoint(x: cx - size.width / 2, y: r.midY - size.height / 2), withAttributes: attrs)
        g.restoreGState()
    }
}

// MARK: - Fingers: one tap acts once, a drag carries a dish

/// The bar can tell the view about one touch three ways: the touches themselves (touchesBegan / Moved / Ended, proven
/// on her bar by the piano) and the button's action on release (always). A touch that lands on a dish and moves more
/// than `dragStart` becomes a drag; any other touch is a tap, acted on when the finger lifts. Each touch is remembered
/// until its release action claims it, so the release of a tap (or a drag) already handled is dropped, and a release
/// that no touch claimed (the touches never came) acts by itself. The same pattern as PianoTapTracker.
struct LunchTouches {
    struct Touch {
        var x0: CGFloat
        var x: CGFloat
        var at: Double
        var id: AnyHashable?
        var dish: Int?
        var dragging = false
        var acted = false
        var endedAt: Double? = nil
    }
    static let tolerance: CGFloat = 16
    static let dragStart: CGFloat = 3
    static let holdLimit = 30.0
    static let releaseGrace = 1.0

    private(set) var touches: [Touch] = []

    mutating func down(x: CGFloat, at t: Double, id: AnyHashable?, dish: Int?) {
        prune(at: t)
        touches.append(Touch(x0: x, x: x, at: t, id: id, dish: dish))
    }

    /// The finger moved. Returns .begin(dish) the moment it becomes a drag, .move while it drags, nil otherwise.
    enum Motion: Equatable { case begin(dish: Int, from: CGFloat), move }
    mutating func moved(x: CGFloat, id: AnyHashable?, at t: Double) -> Motion? {
        guard let i = find(x: x, id: id, open: true) else { return nil }
        touches[i].x = x
        if touches[i].dragging { return .move }
        guard !touches[i].acted, let d = touches[i].dish, abs(x - touches[i].x0) > Self.dragStart else { return nil }
        touches[i].dragging = true
        touches[i].acted = true
        return .begin(dish: d, from: touches[i].x0)
    }

    /// The finger lifted (or was cancelled). Returns what to do: end the drag, act on a tap at its landing, or nothing.
    enum Lift: Equatable { case endDrag, tap(CGFloat) }
    mutating func up(x: CGFloat?, id: AnyHashable?, at t: Double, cancelled: Bool) -> Lift? {
        guard let i = find(x: x, id: id, open: true) else { return nil }
        touches[i].endedAt = t
        if let x { touches[i].x = x }
        if touches[i].dragging { touches[i].dragging = false; return .endDrag }
        guard !touches[i].acted, !cancelled else { return nil }
        touches[i].acted = true
        return .tap(touches[i].x0)
    }

    /// The button's action: where to act, or nil if a touch already handled this one.
    mutating func release(x: CGFloat?, at t: Double) -> CGFloat? {
        prune(at: t)
        guard let i = find(x: x, id: nil, open: false) else { return x }
        let touch = touches.remove(at: i)
        return touch.acted ? nil : touch.x0
    }

    var dragging: Bool { touches.contains { $0.dragging } }

    private func find(x: CGFloat?, id: AnyHashable?, open: Bool) -> Int? {
        if let id, let i = touches.firstIndex(where: { $0.id == id && (!open || $0.endedAt == nil) }) { return i }
        let candidates = touches.indices.filter { !open || touches[$0].endedAt == nil }
        guard let x else { return candidates.first }
        return candidates.filter { abs(touches[$0].x - x) <= Self.tolerance || abs(touches[$0].x0 - x) <= Self.tolerance }
            .min { abs(touches[$0].x - x) < abs(touches[$1].x - x) }
    }

    private mutating func prune(at t: Double) {
        touches.removeAll { t - $0.at > Self.holdLimit || ($0.endedAt.map { t - $0 > Self.releaseGrace } ?? false) }
    }
}

// MARK: - The moment

/// Sunday lunch as a moment on the whole bar (placement 1), ~14 s, then the host takes the bar back; a tap anywhere
/// ends it (onTap). Built with `SundayLunchScene()`. No timer before play() or after it ends.
final class SundayLunchScene: NSButton, MomentScene {

    var onTap: (() -> Void)?
    var onHaptic: ((Bool) -> Void)?
    var framesDrawn: Int { player.framesDrawn }
    var isPlaying: Bool { player.isPlaying }
    var now: () -> CFTimeInterval {
        get { player.now }
        set { player.now = newValue }
    }
    var log: (String) -> Void {
        get { player.log }
        set { player.log = newValue }
    }
    /// The still layers (sky and sea, the balcony, the table), painted once at >= 2x.
    let scenery = CelebrationScenery()
    private let player = CelebrationPlayer()
    private(set) var stage: LunchStage
    /// How long the show lasts (it depends on nothing but the script: ~14.3 s).
    private(set) var duration: Double
    /// Seconds into the show.
    private(set) var showTime: Double = 0
    private var lastT: Double = 0

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 988, height: 30) }

    override init(frame frameRect: NSRect) {
        let s = LunchStage.sundayMoment(layout: LunchLayout(width: max(frameRect.width, 200), left: 0))
        stage = s.stage
        duration = s.length
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
    }

    required init?(coder: NSCoder) { fatalError("SundayLunchScene is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    }

    /// The script for the width the bar gave (the timing never depends on it).
    private func fit() {
        let w = bounds.width
        guard w > 100, abs(stage.layout.width - w) > 0.5 else { return }
        let s = LunchStage.sundayMoment(layout: LunchLayout(width: w, left: 0))
        stage = s.stage
        duration = s.length
    }

    func play(_ done: @escaping () -> Void) {
        fit()
        showTime = 0
        lastT = 0
        player.play("lunch: sunday", length: duration, width: { [weak self] in self?.bounds.width ?? 0 },
                    step: { [weak self] t in
                        guard let self else { return true }
                        self.fit()
                        self.showTime = min(t, self.duration)
                        for firm in self.stage.haptics(from: self.lastT, to: self.showTime) { self.onHaptic?(firm) }
                        self.lastT = self.showTime
                        self.needsDisplay = true
                        return t >= self.duration
                    }, done: done)
        needsDisplay = true
    }

    func stop() { player.stop() }
    func tick() { player.tick() }
    @objc private func tapped() { onTap?() }

    /// The bar is TOP-DOWN. Whatever the host does, draw in that space.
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
        let r = NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height)
        NSBezierPath(rect: r).addClip()
        scenery.windowScale = window?.backingScaleFactor ?? 0
        LunchArt.drawScene(stage, at: showTime, in: r, scenery: scenery)
        g.restoreGState()
    }
}

// MARK: - The lunch that keeps going

/// Sunday lunch on the whole bar as something to play with (BarGame): the family eats, laughs, passes dishes, Baba goes
/// back to the grill, Mama brings more; a tap on someone makes them do their own move, a tap on a dish sends it down
/// the table hand to hand, a drag slides a dish along the table to someone, the grill flares, the left end brings more
/// food, the right end a toast; the ‹ in the first 28 pt goes back. Left alone for `siestaAfter` seconds the family
/// dozes off and the picture holds still (no timer) until she touches it. A 60 fps clock runs only while it is shown
/// and something moves. Built with `SundayLunchView()`.
final class SundayLunchView: NSButton, BarGame {

    static let preferredWidth: CGFloat = 988
    static let fps: Double = 60
    /// Untouched this long, the family dozes off.
    static var siestaAfter: Double = 75
    static let backWidth: CGFloat = 28
    /// What input this app has seen (once per launch, for the log).
    static var sawTouchDown = false
    static var toldReleaseOnly = false

    var onExit: (() -> Void)?
    var onTouch: (() -> Void)?
    var onHaptic: ((Bool) -> Void)?
    /// Frames drawn since the view was made: on the real bar, the proof it is on screen.
    private(set) var framesDrawn = 0
    /// The clock; the preview replaces it and calls tick() itself.
    var now: () -> CFTimeInterval = { CACurrentMediaTime() }
    var log: (String) -> Void = { Log.write($0) }
    /// The director's dice (the preview seeds it).
    var random: () -> CGFloat = { CGFloat.random(in: 0..<1) } { didSet { stage.random = random } }

    let scenery = CelebrationScenery()
    private(set) var stage: LunchStage
    private var timer: Timer?
    private var clock0: CFTimeInterval?
    /// The siesta's still picture: the family's time, held.
    private(set) var frozenAt: Double?
    private var lastTouch: Double = 0
    private var lastFrame: Double = 0
    private var nextAmbient: Double = 4
    private var dozing = false
    private(set) var tracker = LunchTouches()
    private(set) var taps = 0
    private(set) var drags = 0
    private var releaseTaps = 0
    private var toldNoPosition = false

    /// Off screen: no timer at all. The app sets it whenever the lunch is not what she sees.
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

    /// ALL the setup is here: the app builds the view with `SundayLunchView()` (the convenience init below), and any
    /// other way in (NSButton's own initializers) lands here too, so the button always has its action.
    override init(frame frameRect: NSRect) {
        stage = LunchStage.ongoing(layout: LunchLayout(width: max(frameRect.width, 200), left: Self.backWidth))
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
        allowedTouchTypes = [.direct]
        stage.random = random
    }

    required init?(coder: NSCoder) { fatalError("SundayLunchView is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: SundayLunchView.preferredWidth, height: 30))
    }

    deinit { timer?.invalidate() }

    /// The family's time: seconds since the lunch was first opened (held during the siesta's still picture).
    var stageTime: Double { frozenAt ?? clock0.map { now() - $0 } ?? 0 }
    var isStill: Bool { frozenAt != nil }

    /// A new table for a new width (the bar's width is only known once the view is on it).
    private func fit() {
        let w = bounds.width
        guard w > 100, abs(stage.layout.width - w) > 0.5 else { return }
        stage = LunchStage.ongoing(layout: LunchLayout(width: w, left: Self.backWidth))
        stage.random = random
        dozing = false
        frozenAt = nil
    }

    // MARK: Open and close

    private func open() {
        if clock0 == nil { clock0 = now() }
        fit()
        let t = stageTime
        lastTouch = t
        lastFrame = t
        nextAmbient = t + 3
        taps = 0; drags = 0
        log("lunch: open at \(Int(bounds.width)) pt" + (isStill ? " (the siesta, still)" : ""))
        updateTimer()
        needsDisplay = true
    }

    private func close() {
        if stage.dragging != nil { stage.endDrag(at: stageTime) }
        tracker = LunchTouches()
        timer?.invalidate(); timer = nil
        log("lunch: closed, \(taps) tap\(taps == 1 ? "" : "s"), \(drags) drag\(drags == 1 ? "" : "s")")
        needsDisplay = true
    }

    // MARK: Input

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

    /// Something touched the bar: she is here (the siesta ends, the idle clock starts again).
    private func touched() {
        onTouch?()
        if paused { paused = false }
        if let f = frozenAt { clock0 = now() - f; frozenAt = nil; updateTimer() }
        lastTouch = stageTime
    }

    /// Fingers landed (the preview calls this directly). Nothing acts yet: a tap acts when it lifts, a drag when it moves.
    func touchDown(_ list: [(x: CGFloat, id: AnyHashable?)]) {
        guard !list.isEmpty else { return }
        if !Self.sawTouchDown { Self.sawTouchDown = true; log("lunch: touch-down input works") }
        touched()
        let t = stageTime
        for touch in list {
            let dish = touch.x > Self.backWidth && !stage.isAsleep(at: t) ? stage.dish(at: touch.x, t: t, passable: false) : nil
            tracker.down(x: touch.x, at: t, id: touch.id, dish: dish)
        }
    }

    /// Fingers moved (the preview calls this directly): a finger on a dish that moves carries the dish.
    func touchMoved(_ list: [(x: CGFloat, id: AnyHashable?)]) {
        let t = stageTime
        for touch in list {
            switch tracker.moved(x: touch.x, id: touch.id, at: t) {
            case .begin(let id, let x0)?:
                guard stage.dragging == nil, stage.tableX(id, at: t) != nil else { continue }
                touched()
                stage.beginDrag(id, grabbedAt: x0, t: stageTime)
                stage.drag(to: touch.x)
                drags += 1
                onHaptic?(false)
            case .move?:
                stage.drag(to: touch.x)
                lastTouch = t
            case nil:
                break
            }
        }
        updateTimer()
        needsDisplay = true
    }

    /// Fingers lifted (the preview calls this directly).
    func touchUp(_ list: [(x: CGFloat, id: AnyHashable?)], cancelled: Bool) {
        for touch in list {
            switch tracker.up(x: touch.x, id: touch.id, at: stageTime, cancelled: cancelled) {
            case .endDrag?:
                touched()
                stage.endDrag(at: stageTime)
            case .tap(let x)?:
                act(at: x)
            case nil:
                break
            }
        }
        updateTimer()
        needsDisplay = true
    }

    @objc private func tapped() {
        release(atX: Self.x(of: NSApp.currentEvent, in: self))
    }

    /// The button's action: a tap ended at x (nil: the bar did not say where). The preview calls this directly.
    func release(atX x: CGFloat?) {
        if x == nil && !toldNoPosition {
            toldNoPosition = true
            log("lunch: a tap without a position (event type \(NSApp.currentEvent.map { String($0.type.rawValue) } ?? "none"))")
        }
        guard let ax = tracker.release(x: x, at: stageTime) else { touched(); return }    // a touch already handled it
        if !Self.sawTouchDown {
            releaseTaps += 1
            if releaseTaps >= 5 && !Self.toldReleaseOnly { Self.toldReleaseOnly = true; log("lunch: release-only input (5 taps, no touch-down)") }
        }
        act(at: ax)
    }

    /// A tap at x: the ‹, or whatever the family does about it.
    private func act(at x: CGFloat) {
        touched()
        taps += 1
        if x < Self.backWidth {
            if stage.dragging != nil { stage.endDrag(at: stageTime) }
            onExit?()
            return
        }
        let wasAsleep = dozing
        let r = stage.tap(at: x, t: stageTime)
        if r == .wake || wasAsleep { dozing = false; log("lunch: awake") }
        if r != .nothing && r != .toast { onHaptic?(false) }
        updateTimer()
        needsDisplay = true
    }

    /// Where the tap ended along the view, from the event that delivered it (the release, on the real bar).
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

    // MARK: Clock: 60 fps while it is shown and something moves; none while paused or in the siesta's still picture.
    // Everything drawn comes from the family's time, never from a count of frames.

    private func updateTimer() {
        let want = !paused && frozenAt == nil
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

    /// One frame: haptics that came due, the family's own life, the siesta, and a redraw. (The preview calls this.)
    func tick() {
        guard !paused, frozenAt == nil else { updateTimer(); return }
        fit()
        let t = stageTime
        for firm in stage.haptics(from: lastFrame, to: t) { onHaptic?(firm) }
        lastFrame = t
        let idle = t - lastTouch
        if !dozing && idle >= Self.siestaAfter {
            if stage.siesta(at: t) { dozing = true; log("lunch: the family dozes off (untouched for \(Int(Self.siestaAfter)) s)") }
        } else if !dozing && t >= nextAmbient && stage.dragging == nil {
            stage.ambient(at: t)
            nextAmbient = t + 3.2 + Double(random()) * 4.0
        }
        if dozing && stage.isStill(at: t) {
            frozenAt = t
            log("lunch: siesta, the picture holds still (no timer)")
        }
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
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        fit()
        g.saveGState()
        g.translateBy(x: bounds.minX, y: bounds.minY)
        let r = NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height)
        NSBezierPath(rect: r).addClip()
        scenery.windowScale = window?.backingScaleFactor ?? 0
        LunchArt.drawScene(stage, at: stageTime, in: r, scenery: scenery)
        GameMenuArt.drawBack(in: NSRect(x: 0, y: 0, width: Self.backWidth, height: 30))
        g.restoreGState()
    }
}

extension LunchStage {
    /// Someone is dozing (a touch wakes them before anything else).
    func isAsleep(at t: Double) -> Bool { LunchLayout.order.contains { isDozing($0, at: t) } }
}

// MARK: - When

enum SundayLunch {
    /// Sunday, 12:30 to 15:30 on her Mac's clock: when the app may play the moment (once a Sunday is the app's call).
    static func isLunchtime(_ date: Date, calendar: Calendar = .current) -> Bool {
        let c = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard c.weekday == 1, let h = c.hour, let m = c.minute else { return false }
        let minutes = h * 60 + m
        return minutes >= 12 * 60 + 30 && minutes < 15 * 60 + 30
    }
}
