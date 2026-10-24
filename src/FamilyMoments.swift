import Cocoa

// ===========================================================================
// FAMILY MOMENTS: two shows on the WHOLE bar (placement 1, like the disco), played by the family of src/FamilyArt.swift
// (Baba, Mama, Ahmad, Loulou, Yasso). Each is a self-ending MomentScene (src/Moments.swift): an NSButton built with its
// plain `Type()` and nothing else, a tap anywhere ends it.
//
//   FamilyDabkeScene  after her 4th pomodoro of the day: a summer night on the terrace under the grape vine, string
//                     lights, the mountains and their villages beyond the balustrade, the mezze table with the mug. The
//                     whole family dances a dabke line holding hands, BABA LEADING with the mandil, Loulou beside him:
//                     step, step, kick, STOMP (dust, the tiles flash, a FIRM haptic on every stomp), the line stepping
//                     along the terrace; "Mabrouk Loulou! 4 sessions 🎉" (`sessions` sets the number); then everyone
//                     lets go and cheers under the confetti.                                                    9.4 s
//   GoodNightScene    her bedtime: the family house in a cut-away, five rooms in a row (Baba and Mama's, Loulou's, the
//                     salon, Ahmad's, Yasso's), outside the moon, the stars, the mountains, the garden. Everyone in
//                     pajamas in the salon; Baba: "Yalla, 3al takht!" and they all go off yawning; Loulou switches the
//                     salon off on her way and studies a last bit at her desk; one by one they say good night with a
//                     little bubble (Ahmad, Yasso, Baba from bed, Mama) and get into bed, and each room's lamp clicks off
//                     (a light haptic). Last, Loulou gets up, waves "W ento min ahlo 💜", gets into bed, her light goes
//                     out: "Good night Loulou 🌙", the Zzz rise, a shooting star.                                 14.2 s
//
// Each show's script is a pure CelebrationPlan (haptics, confetti) played by a CelebrationTimeline on the shared 60 fps
// CelebrationPlayer (src/MomentWords.swift): a timer on the main run loop in the .common modes, made by play() and gone
// at the end or on stop(), every frame drawn from the seconds since play(). Everything that never moves is painted ONCE
// into the view's CelebrationScenery at 2x or more (never the 1x a Touch Bar context can report); the good night's
// sleepers, who hold still, are FamilyArt sprites at the same resolution. Everything is drawn TOP-DOWN (y grows down).
// The log gets 'family: dabke plays at N pt', '... done, N frames drawn', never a name or a line of text.
// tools/preview/family_moments.swift proves the timelines, the layout at 572-1000 pt, the hosts, the cost and the caches.
// ===========================================================================

// MARK: - Shared

enum FamilyMomentArt {

    /// Where everyone stands: the soles, 0.6 pt above the bottom of the 30 pt bar.
    static let floor: CGFloat = 29.4

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    static func mix(_ a: NSColor, _ b: NSColor, _ k: CGFloat) -> NSColor {
        let x = a.usingColorSpace(.sRGB) ?? a, y = b.usingColorSpace(.sRGB) ?? b
        return NSColor(srgbRed: x.redComponent + (y.redComponent - x.redComponent) * k,
                       green: x.greenComponent + (y.greenComponent - x.greenComponent) * k,
                       blue: x.blueComponent + (y.blueComponent - x.blueComponent) * k,
                       alpha: x.alphaComponent + (y.alphaComponent - x.alphaComponent) * k)
    }

    static func unit(_ a: Int, _ b: Int, _ c: Int) -> CGFloat { CelebrationArt.unit(a, b, c) }
    static func smooth(_ x: Double) -> CGFloat { CelebrationArt.smooth(x) }

    static func oval(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn: NSRect(x: c.x - rx, y: c.y - ry, width: 2 * rx, height: 2 * ry))
    }

    static func fill(_ r: NSRect, _ c: NSColor) { c.setFill(); NSBezierPath(rect: r).fill() }

    static func fill(_ p: NSBezierPath, _ c: NSColor, stroke s: NSColor? = nil, line: CGFloat = 0.5) {
        c.setFill(); p.fill()
        if let s { s.setStroke(); p.lineWidth = line; p.stroke() }
    }

    static func glow(at c: CGPoint, radius r: CGFloat, color: NSColor, alpha a: CGFloat) {
        guard a > 0.002, let g = NSGraphicsContext.current?.cgContext else { return }
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [color.withAlphaComponent(a).cgColor, color.withAlphaComponent(0).cgColor] as CFArray,
                              locations: [0, 1])!
        g.drawRadialGradient(grad, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
    }

    /// A vertical gradient through any number of stops (y in points, top-down).
    static func gradient(_ stops: [(y: CGFloat, color: NSColor)], in r: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext, let y0 = stops.first?.y, let y1 = stops.last?.y, y1 > y0 else { return }
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: stops.map { $0.color.cgColor } as CFArray,
                              locations: stops.map { ($0.y - y0) / (y1 - y0) })!
        g.saveGState()
        g.clip(to: r)
        g.drawLinearGradient(grad, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1),
                             options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        g.restoreGState()
    }

    // MARK: Light and fades

    /// The night's blue: what a room in the dark is tinted toward.
    static let night = rgb(0.05, 0.07, 0.21)

    /// Draws `body` as if in a dark room (0 lit ... 1 dark: its own pixels only are tinted toward the night's blue) and
    /// at opacity `alpha` as one picture (no limb shows through another). Done in a private bitmap on the device pixel
    /// grid (so it comes back pixel for pixel), never a transparency layer: those cost milliseconds a frame through a
    /// layer-backed window, the way the bar draws. With nothing to do, `body` is drawn straight in.
    static func person(dark: CGFloat = 0, alpha: CGFloat = 1, in rect: CGRect, _ body: () -> Void) {
        if dark <= 0.004 && alpha >= 0.999 { body(); return }
        guard alpha > 0.004, let g = NSGraphicsContext.current?.cgContext else { return }
        let m = g.userSpaceToDeviceSpaceTransform
        let device = hypot(m.a, m.b)
        guard abs(m.b) < 1e-6, abs(m.c) < 1e-6, device > 0.1 else {
            // a rotated or skewed context (never on the bar): a transparency layer does it
            g.saveGState(); g.setAlpha(alpha); g.beginTransparencyLayer(in: rect, auxiliaryInfo: nil)
            body()
            if dark > 0.004 { g.setBlendMode(.sourceAtop); night.withAlphaComponent(0.56 * min(1, dark)).setFill(); g.fill(rect) }
            g.endTransparencyLayer(); g.restoreGState()
            return
        }
        // the rect snapped out to whole device pixels, so the bitmap's pixels are the context's own
        let d = rect.applying(m)
        let snapped = CGRect(x: d.minX.rounded(.down), y: d.minY.rounded(.down),
                             width: d.maxX.rounded(.up) - d.minX.rounded(.down), height: d.maxY.rounded(.up) - d.minY.rounded(.down))
        let r = snapped.applying(m.inverted())
        let px = max(2, device)                       // at least 2 pixels a point, whatever the context reports
        let pw = Int((r.width * px).rounded()), ph = Int((r.height * px).rounded())
        guard pw > 0, ph > 0 else { return }
        let space = g.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let c = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { body(); return }
        c.translateBy(x: 0, y: CGFloat(ph))
        c.scaleBy(x: CGFloat(pw) / r.width, y: -CGFloat(ph) / r.height)
        c.translateBy(x: -r.minX, y: -r.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        body()
        if dark > 0.004 {
            c.setBlendMode(.sourceAtop)
            c.setFillColor(night.withAlphaComponent(0.56 * min(1, dark)).cgColor)
            c.fill(r)
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let img = c.makeImage() else { return }
        g.saveGState()
        g.setAlpha(alpha)
        g.interpolationQuality = .high
        g.translateBy(x: r.minX, y: r.maxY); g.scaleBy(x: 1, y: -1)
        g.draw(img, in: CGRect(x: 0, y: 0, width: r.width, height: r.height))
        g.restoreGState()
    }

    /// Where a person drawn at `x` (standing, soles on the floor) can paint: for the transparency layers above.
    static func personBox(_ x: CGFloat) -> CGRect { CGRect(x: x - 20, y: -2, width: 40, height: 33) }

    // MARK: Speech bubbles

    static let bubbleSize: CGFloat = 9.5, bubbleMinSize: CGFloat = 8.5
    static let bubbleHeight: CGFloat = 12
    /// The bubbles hang from the top of the bar: their bottom stays clear of anyone lying in bed.
    static let bubbleTop: CGFloat = 1.0
    static let bubbleFill = rgb(1.0, 0.98, 0.94)
    static let bubbleInk = rgb(0.22, 0.10, 0.28)

    private static var widthMemo: [String: CGFloat] = [:]
    static func textWidth(_ s: String, size: CGFloat) -> CGFloat {
        let key = "\(size)|\(s)"
        if let w = widthMemo[key] { return w }
        let w = CelebrationArt.lineWidth(s, NSFont.systemFont(ofSize: size, weight: .semibold))
        if widthMemo.count > 64 { widthMemo.removeAll() }
        widthMemo[key] = w
        return w
    }

    /// A speech bubble beside a head (`side` +1 to its right, -1 to its left), `clear` points from the head's middle
    /// (past the hair), hanging from the top of the bar. It takes the biggest font from 9.5 down to 8.5 pt that fits
    /// between the head and the bar's end; always inside the bar. Its width is the text's own (never rounded up past
    /// what it needs): at the narrowest bar, with the smallest bubble still a hair wider than the room to the edge,
    /// rounding up would push it back over the very face `clear` was keeping it off.
    static func bubble(_ text: String, head: CGPoint, side: CGFloat, clear: CGFloat, width w: CGFloat) -> (rect: NSRect, font: NSFont) {
        let room = side > 0 ? w - 2 - (head.x + clear) : head.x - clear - 2
        var size = bubbleSize
        while size > bubbleMinSize, textWidth(text, size: size) + 11 > room { size -= 0.25 }
        let bw = textWidth(text, size: size) + 11
        var x = side > 0 ? head.x + clear : head.x - clear - bw
        x = min(max(2, x), w - 2 - bw)
        return (NSRect(x: x, y: bubbleTop, width: bw, height: bubbleHeight), NSFont.systemFont(ofSize: size, weight: .semibold))
    }

    /// The tip of a bubble's tail: just beside the mouth.
    static func bubbleTip(head: CGPoint, side: CGFloat, clear: CGFloat) -> CGPoint {
        CGPoint(x: head.x + side * (clear - 2.6), y: head.y + 1.4)
    }

    /// The bubble pops out of its tail over 0.28 s from `age` 0 and fades over its last 0.25 s of `life`.
    static func drawBubble(_ text: String, head: CGPoint, side: CGFloat, clear: CGFloat, width w: CGFloat, age: Double, life: Double) {
        guard age >= 0, age < life, let g = NSGraphicsContext.current?.cgContext else { return }
        let (r, font) = bubble(text, head: head, side: side, clear: clear, width: w)
        let tip = bubbleTip(head: head, side: side, clear: clear)
        let pop = 0.55 + 0.45 * CelebrationArt.backOut(CGFloat(min(age / 0.28, 1)))
        let fade = CGFloat(min(1, (life - age) / 0.25)) * CGFloat(min(1, age / 0.1))
        let shape = NSBezierPath(roundedRect: r, xRadius: 5.5, yRadius: 5.5)
        let tail = NSBezierPath()
        let ex = side > 0 ? r.minX + 0.8 : r.maxX - 0.8
        let by = min(max(tip.y - 3.6, r.minY + 2.5), r.maxY - 5.0)
        tail.move(to: NSPoint(x: ex, y: by))
        tail.line(to: tip)
        tail.line(to: NSPoint(x: ex, y: by + 3.6))
        tail.close()
        g.saveGState()
        g.translateBy(x: tip.x, y: tip.y); g.scaleBy(x: pop, y: pop); g.translateBy(x: -tip.x, y: -tip.y)
        // no transparency layer (they cost milliseconds through a layer-backed window): the outline, the fill over its
        // inner half (the tail melts into the bubble), the line; the fade is the context's alpha
        g.setAlpha(fade)
        FamilyArt.ink.setStroke()
        shape.lineWidth = 1.4; shape.stroke()
        tail.lineWidth = 1.4; tail.lineJoinStyle = .round; tail.stroke()
        bubbleFill.setFill(); shape.fill(); tail.fill()
        CelebrationArt.drawLine(text, font: font, color: bubbleInk, in: r.insetBy(dx: 5.5, dy: 0))
        g.restoreGState()
    }

    /// CelebrationArt's caption (a dark pill with a coloured rim popping in over 0.35 s, swelling with `bounce`), drawn
    /// without its transparency layer: a layer costs milliseconds a frame through a layer-backed window.
    static func caption(_ text: String, font: NSFont, in r: NSRect, rim: NSColor, age: Double, bounce: CGFloat = 0) {
        guard age >= 0, let g = NSGraphicsContext.current?.cgContext else { return }
        let pop = CGFloat(min(age / 0.35, 1))
        let k = (0.6 + 0.4 * CelebrationArt.backOut(pop)) * (1 + bounce)
        g.saveGState()
        g.translateBy(x: r.midX, y: r.midY); g.scaleBy(x: k, y: k); g.translateBy(x: -r.midX, y: -r.midY)
        g.setAlpha(min(1, pop * 1.5))
        let box = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        NSColor.black.withAlphaComponent(0.74).setFill(); box.fill()
        rim.withAlphaComponent(0.95).setStroke(); box.lineWidth = 1; box.stroke()
        CelebrationArt.drawLine(text, font: font, color: .white, in: r.insetBy(dx: 7, dy: 0))
        g.restoreGState()
    }

    // MARK: Sky things

    /// A crescent or a full moon (TwoCities' moon) with a soft halo.
    static func moon(at c: CGPoint, radius r: CGFloat, phase: Double = 0.5) {
        glow(at: c, radius: r * 4.2, color: rgb(0.85, 0.88, 1.0), alpha: 0.16)
        TwoCitiesArt.drawMoon(at: c, phase: phase, radius: r)
    }

    /// Fixed stars in `r` (hash-placed, for a cached sky), `every` points apart on average.
    static func fixedStars(in r: NSRect, seed: Int, every gap: CGFloat = 9, bright: CGFloat = 0.75) {
        var i = 0
        var x = r.minX + gap * unit(seed, 0, 1)
        while x < r.maxX {
            let y = r.minY + unit(i, seed, 3) * r.height
            let s: CGFloat = unit(i, seed, 7) > 0.86 ? 0.55 : 0.32
            NSColor.white.withAlphaComponent(bright * (0.45 + 0.55 * unit(i, seed, 9))).setFill()
            NSBezierPath(ovalIn: NSRect(x: x - s, y: y - s, width: 2 * s, height: 2 * s)).fill()
            i += 1
            x += gap * (0.4 + 1.2 * unit(i, seed, 5))
        }
    }

    /// A few stars that twinkle (drawn every frame; the cached sky has the rest).
    static func twinkles(in r: NSRect, seed: Int, count n: Int, t: Double, alpha a: CGFloat = 1) {
        guard r.width > 2, r.height > 2 else { return }
        let path = NSBezierPath()
        for i in 0..<n {
            let x = r.minX + unit(i, seed, 11) * r.width, y = r.minY + unit(i, seed, 13) * r.height
            let k = 0.5 + 0.5 * sin(t * (1.6 + 2.2 * Double(unit(i, seed, 17))) + Double(i) * 1.9)
            let s = 0.35 + 0.45 * CGFloat(k)
            path.appendOval(in: NSRect(x: x - s, y: y - s, width: 2 * s, height: 2 * s))
            if k > 0.86 {
                // a glint: a tiny cross on the brightest
                path.appendRect(NSRect(x: x - 1.5, y: y - 0.12, width: 3, height: 0.24))
                path.appendRect(NSRect(x: x - 0.12, y: y - 1.5, width: 0.24, height: 3))
            }
        }
        NSColor.white.withAlphaComponent(0.9 * a).setFill()
        path.fill()
    }

    /// A ridge of mountains from `top` (its peaks, about) down to `bottom`, with village lights on its slopes.
    static func ridge(from x0: CGFloat, to x1: CGFloat, top: CGFloat, bottom: CGFloat, seed: Int, color: NSColor,
                      villages: CGFloat = 0.5, amp: CGFloat = 2.4) {
        guard x1 > x0 else { return }
        func y(_ x: CGFloat) -> CGFloat {
            let s = Double(seed)
            let a = sin(Double(x) / 41 + s) * 1.0 + sin(Double(x) / 17 + s * 2.1) * 0.45 + sin(Double(x) / 7.3 + s * 0.7) * 0.18
            return top + amp * (1 - CGFloat(a) * 0.62)
        }
        let p = NSBezierPath()
        p.move(to: NSPoint(x: x0, y: bottom))
        var x = x0
        while x < x1 { p.line(to: NSPoint(x: x, y: y(x))); x += 2 }
        p.line(to: NSPoint(x: x1, y: y(x1)))
        p.line(to: NSPoint(x: x1, y: bottom))
        p.close()
        color.setFill(); p.fill()
        guard villages > 0 else { return }
        // villages: clusters of warm windows on the slopes, a few white street lights
        let lights = NSBezierPath(), white = NSBezierPath()
        var i = 0
        x = x0 + 4
        while x < x1 - 2 {
            if unit(i, seed, 21) < villages {
                let n = 3 + Int(unit(i, seed, 23) * 6)
                let base = y(x)
                for j in 0..<n {
                    let dx = (unit(i, j, seed) - 0.5) * 9, dy = 0.8 + unit(j, i, seed + 3) * (bottom - base - 1.2)
                    let s: CGFloat = unit(j, i, 31) > 0.7 ? 0.42 : 0.3
                    let r = NSRect(x: x + dx - s, y: base + dy - s, width: 2 * s, height: 2 * s)
                    if unit(j, i, 37) > 0.82 { white.appendOval(in: r) } else { lights.appendOval(in: r) }
                }
            }
            i += 1
            x += 11 + 9 * unit(i, seed, 27)
        }
        rgb(1.0, 0.78, 0.42, 0.85).setFill(); lights.fill()
        rgb(0.92, 0.94, 1.0, 0.8).setFill(); white.fill()
    }
}

/// People pre-drawn while they hold still (the good night's sleepers): FamilyArt sprites, rebuilt only for a finer
/// screen, never under 2x.
final class FamilyMomentSprites {
    private var sprites: [String: FamilySprite] = [:]
    private(set) var builds = 0

    func sprite(_ key: String, scale: CGFloat, make: (CGFloat) -> FamilySprite?) -> FamilySprite? {
        if let s = sprites[key], s.pixelScale >= scale - 0.01 { return s }
        guard let s = make(max(2, scale)) else { return nil }
        sprites[key] = s
        builds += 1
        return s
    }

    func cached(_ key: String) -> FamilySprite? { sprites[key] }
    var keys: [String] { Array(sprites.keys) }
}

// MARK: - The dabke

enum FamilyDabkeArt {

    static let length = 9.4
    /// The first beat (the music starts), and four bars of step, step, kick, STOMP at FamilyArt's 120 bpm.
    static let first = 0.3
    static let bars = 4
    static var beatLength: Double { FamilyArt.dabkeBeatLength }
    static var beats: Int { bars * 4 }
    /// The line lets go and cheers.
    static var lineEnd: Double { first + Double(beats) * beatLength }
    static let fadeIn = 0.3, fadeOut = 0.45
    /// Baba leads with the mandil, Loulou beside him, then Mama, Yasso and Ahmad at the end of the line.
    static let dancers: [FamilyMember] = [.baba, .loulou, .mama, .yasso, .ahmad]
    /// The line steps along at twice FamilyArt's own pace (it has a terrace to cross).
    static let travel: CGFloat = 2

    static func stomps() -> [Double] { (0..<bars).map { first + Double($0 * 4 + 3) * beatLength } }
    static func danceT(_ t: Double) -> Double { min(max(t - first, 0), lineEnd - first) }
    static func caption(_ sessions: Int) -> String { "Mabrouk Loulou! \(sessions) sessions 🎉" }

    static let colors: [NSColor] = DiscoArt.warm + [CelebrationArt.gold, .white, DiscoArt.colors[0]]

    struct Layout {
        var house: CGFloat          // the house's right edge
        var table: CGFloat          // where the table corner starts
        var lead0: CGFloat          // Baba at the first beat
        var leadEnd: CGFloat        // ... and after the last
        var lane: NSRect            // the caption's room
        var moon: CGPoint
        var mug: CGPoint
        var tree: Bool              // room for the lemon tree
    }

    static func layout(width w: CGFloat) -> Layout {
        if let m = layoutMemo, m.width == w { return m.layout }
        let house = min(130, max(70, (w * 0.13).rounded()))
        let table = w - min(170, max(92, (w * 0.17).rounded()))
        let lead0 = max(house + FamilyArt.dabkeSpacing * CGFloat(dancers.count - 1) + 14, (w * 0.26).rounded())
        let leadEnd = lead0 + travel * FamilyArt.dabkeTravel(lineEnd - first)
        let lane = NSRect(x: leadEnd + 18, y: 0, width: max(60, table - 6 - leadEnd - 18), height: 30)
        let f = CelebrationArt.font(for: caption(4), room: lane.width - 14, size: 13)
        let pill = CelebrationArt.pill(caption(4), font: f, centredIn: lane)
        let gapL = (leadEnd + 8, pill.minX), gapR = (pill.maxX, table)
        let gap = gapL.1 - gapL.0 >= gapR.1 - gapR.0 ? gapL : gapR
        let tree = w - table >= 150
        let tableR = w - (tree ? 32 : 4)
        let L = Layout(house: house, table: table, lead0: lead0, leadEnd: leadEnd, lane: lane,
                       moon: CGPoint(x: ((gap.0 + gap.1) / 2).rounded(), y: 9.5),
                       mug: CGPoint(x: (table + 16 + (tableR - table - 16) * 0.62).rounded(), y: FamilyMomentArt.floor - FamilyArt.tableHeight),
                       tree: tree)
        layoutMemo = (w, L)
        return L
    }
    private static var layoutMemo: (width: CGFloat, layout: Layout)?

    static func card(_ sessions: Int, width w: CGFloat) -> (rect: NSRect, font: NSFont) {
        if let m = cardMemo, m.sessions == sessions, m.width == w { return m.card }
        let L = layout(width: w)
        let text = caption(sessions)
        let f = CelebrationArt.font(for: text, room: L.lane.width - 14, size: 13)
        let c = (CelebrationArt.pill(text, font: f, centredIn: L.lane), f)
        cardMemo = (sessions, w, c)
        return c
    }
    private static var cardMemo: (sessions: Int, width: CGFloat, card: (rect: NSRect, font: NSFont))?

    /// Baba's x at `t`: the line steps along on the steps and holds on the kick and the stomp.
    static func leadX(width w: CGFloat, t: Double) -> CGFloat {
        layout(width: w).lead0 + travel * FamilyArt.dabkeTravel(danceT(t))
    }

    /// Everyone's x at `t`, Baba first.
    static func dancerXs(width w: CGFloat, t: Double) -> [CGFloat] {
        let lead = leadX(width: w, t: t)
        return dancers.indices.map { lead - FamilyArt.dabkeSpacing * CGFloat($0) }
    }

    /// The beat (0 step, 1 step, 2 kick, 3 STOMP), how far through it, and whether the line is dancing at all.
    static func beat(_ t: Double) -> (index: Int, step: Int, phase: CGFloat, dancing: Bool) {
        guard t >= first, t < lineEnd else { return (-1, -1, 0, false) }
        let (i, u) = FamilyArt.dabkeBeat(t - first)
        return (i, i % 4, u, true)
    }

    static func plan(sessions: Int, width w: CGFloat) -> CelebrationPlan {
        var p = CelebrationPlan(length: length)
        p.haptics.append((first, false))
        for s in stomps() { p.haptics.append((s, true)) }
        p.haptics.append((lineEnd, false))
        p.bursts.append(CelebrationBurst(at: stomps()[0] + 0.02, count: 26, colors: colors, spread: 0.9) { w in
            let r = card(sessions, width: w).rect
            return CGPoint(x: r.midX, y: r.minY)
        })
        p.bursts.append(CelebrationBurst(at: lineEnd + 0.02, count: 40, colors: colors, spread: 1.25) { w in
            let xs = dancerXs(width: w, t: lineEnd)
            return CGPoint(x: (xs.first! + xs.last!) / 2, y: 3)
        })
        return p
    }

    // MARK: Drawing

    /// A frame at the timeline's time. `scenery` caches the terrace (the view passes its own; without one it is painted
    /// straight in, the same picture).
    static func draw(_ tl: CelebrationTimeline, sessions: Int, outfit: MugOutfit, headphones: Bool, in r: NSRect,
                     scenery: CelebrationScenery? = nil) {
        let w = r.width, t = tl.t
        let L = layout(width: w)
        CelebrationArt.scenery(scenery, "dabke.terrace", in: r) { paintTerrace(L, in: r) }

        let b = beat(t)
        let stomp = b.dancing && b.step == 3 ? max(0, 1 - b.phase / 0.55) : 0
        FamilyMomentArt.twinkles(in: NSRect(x: L.house + 4, y: 6.5, width: L.table - L.house - 8, height: 6), seed: 5, count: 9, t: t)
        drawCoal(L, t: t)
        // the string lights (the disco's, along the vine): the other half lights up on every beat, all of them flare on
        // a stomp. Four layers painted once (all of them unlit, each half lit, the flare) and put back at their light:
        // the bulbs one by one cost ~0.4 ms a frame
        let lights = NSRect(x: 0, y: 0, width: w, height: 12)
        let lit: CGFloat = b.dancing ? 1 - 0.4 * b.phase : 0.8
        bulbLayer(scenery, "dabke.bulbs.dim", in: lights, alpha: 1) { paintBulbs(width: w, set: -1) }
        for k in 0..<2 {
            bulbLayer(scenery, "dabke.bulbs.\(k)", in: lights, alpha: !b.dancing || b.index % 2 == k ? lit : 0) { paintBulbs(width: w, set: k) }
        }
        bulbLayer(scenery, "dabke.bulbs.flare", in: lights, alpha: stomp) { paintBulbs(width: w, set: 2) }

        // the line
        let xs = dancerXs(width: w, t: t)
        let ground = FamilyMomentArt.floor
        if stomp > 0 {
            // the tiles flash under the line and a ripple runs out along them both ways
            let left = xs.last! - 11, right = xs.first! + 11
            NSColor.white.withAlphaComponent(0.30 * stomp).setFill()
            NSBezierPath(rect: NSRect(x: left, y: 27.6, width: right - left, height: 2.4)).fill()
            let reach = 260 * CGFloat(Double(1 - stomp) * 0.55)
            for side in [-1.0, 1.0] as [CGFloat] {
                let x = side < 0 ? left - reach : right + reach
                let ripple = NSBezierPath(roundedRect: NSRect(x: x - 12, y: 27.7, width: 24, height: 1.6), xRadius: 0.8, yRadius: 0.8)
                DiscoArt.warm[0].withAlphaComponent(0.8 * stomp).setFill(); ripple.fill()
            }
        }
        drawTable(L, t: t, beat: b, stomp: stomp, outfit: outfit, headphones: headphones)
        if t < lineEnd {
            FamilyArt.dabkeLine(dancers, leadX: xs[0], feet: ground, t: danceT(t))
        } else {
            // everyone lets go and cheers, Baba twirling the mandil overhead
            for (i, m) in dancers.enumerated().reversed() {
                FamilyArt.draw(m, pose: .cheer, feet: CGPoint(x: xs[i], y: ground), t: t - lineEnd + 0.09 * Double(i),
                               facing: 1, prop: i == 0 ? .mandil : nil)
            }
        }
        if stomp > 0 {
            // big dust at every pair of feet
            NSColor(white: 0.93, alpha: 0.5 * stomp).setFill()
            let k = 1 - stomp
            for x in xs {
                for dx in [-5.5, 5.5] as [CGFloat] {
                    let rr = 1.0 + 3.0 * k
                    NSBezierPath(ovalIn: NSRect(x: x + dx * (1 + 0.5 * k) - rr, y: ground - 0.6 - rr * 0.7, width: 2 * rr, height: rr * 1.3)).fill()
                }
            }
        }

        // "Mabrouk Loulou! 4 sessions 🎉", popping on the first stomp and swelling on every one after
        let (card, font) = card(sessions, width: w)
        let swell: CGFloat = stomp > 0 && t > stomps()[0] + 0.05 ? 0.11 * max(0, (stomp - 0.45) / 0.55) : 0
        let cheer: CGFloat = t > lineEnd ? 0.08 * max(0, 1 - CGFloat(t - lineEnd) / 0.3) : 0
        FamilyMomentArt.caption(caption(sessions), font: font, in: card, rim: DiscoArt.warm[0], age: t - stomps()[0],
                                bounce: swell + cheer)
        if t > stomps()[0] + 0.2 {
            for (i, x) in [card.minX + 4, card.maxX - 4].enumerated() {
                let a = (t + Double(i) * 0.45).truncatingRemainder(dividingBy: 0.9)
                MascotArt.drawSparkles(age: CGFloat(a), feet: CGPoint(x: x, y: card.maxY + 3), scale: 0.55)
            }
        }
        MascotArt.drawConfetti(tl.confetti)
        // in from the bar's black, and back out at the end
        CelebrationArt.fade(t: t, length: length, in: r, fadeIn: fadeIn, fadeOut: fadeOut)
    }

    /// A layer of the string lights at `alpha`: from the view's cache when it has one, painted straight in otherwise
    /// (as one picture at that opacity, the same either way). A cached layer is put back even when it is out (alpha 0), so
    /// every layer is painted on the first frame and never again.
    private static func bulbLayer(_ cache: CelebrationScenery?, _ key: String, in r: NSRect, alpha: CGFloat, _ paint: () -> Void) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let a = max(0, min(1, alpha))
        if let cache {
            g.saveGState(); g.setAlpha(a)
            cache.draw(key, in: r, paint: paint)
            g.restoreGState()
        } else if a > 0.002 {
            FamilyMomentArt.person(alpha: a, in: r, paint)
        }
    }

    /// The bulbs on the disco's wire: `set` -1 all of them unlit, 0 / 1 the even / odd ones lit, 2 the flare of a stomp.
    static func paintBulbs(width w: CGFloat, set: Int) {
        let palette = DiscoArt.warm
        let glows = (0..<palette.count).map { _ in NSBezierPath() }, bulbs = (0..<palette.count).map { _ in NSBezierPath() }
        let flare = NSBezierPath(), core = NSBezierPath()
        var i = 0
        var x = WordArt.lightGap / 2
        while x < w {
            let y = WordArt.lightWireY(x) + 2.4
            if set == 2 {
                flare.appendOval(in: NSRect(x: x - 5, y: y - 5, width: 10, height: 10))
                core.appendOval(in: NSRect(x: x - 2.6, y: y - 2.6, width: 5.2, height: 5.2))
            } else if set < 0 || i % 2 == set {
                glows[i % palette.count].appendOval(in: NSRect(x: x - 4, y: y - 4, width: 8, height: 8))
                bulbs[i % palette.count].appendOval(in: NSRect(x: x - 1.5, y: y - 1.5, width: 3, height: 3.4))
            }
            i += 1
            x += WordArt.lightGap
        }
        if set == 2 {
            DiscoArt.warm[0].withAlphaComponent(0.14).setFill(); flare.fill()
            DiscoArt.warm[3].withAlphaComponent(0.22).setFill(); core.fill()
            return
        }
        for k in palette.indices {
            palette[k].withAlphaComponent(set < 0 ? 0.055 : 0.22).setFill(); glows[k].fill()
            palette[k].withAlphaComponent(set < 0 ? 0.35 : 1.0).setFill(); bulbs[k].fill()
        }
    }

    /// The narguileh's coal glowing and a curl of smoke.
    private static func drawCoal(_ L: Layout, t: Double) {
        let x = L.table + 7, y: CGFloat = 11.0
        let flick = CGFloat(0.75 + 0.25 * sin(t * 13) * sin(t * 5.3))
        FamilyMomentArt.glow(at: CGPoint(x: x, y: y), radius: 4.2, color: FamilyMomentArt.rgb(1, 0.45, 0.15), alpha: 0.5 * flick)
        FamilyMomentArt.rgb(1, 0.55 + 0.2 * flick, 0.2).setFill()
        NSBezierPath(ovalIn: NSRect(x: x - 1.5, y: y - 0.9, width: 3, height: 1.4)).fill()
        // smoke: two wisps rising and fading
        for k in 0..<2 {
            let a = (t * 0.45 + Double(k) * 0.5).truncatingRemainder(dividingBy: 1)
            let p = NSBezierPath()
            let y0 = y - 1.5 - CGFloat(a) * 7
            p.move(to: NSPoint(x: x + 0.3, y: y0 + 2.5))
            p.curve(to: NSPoint(x: x + 1.2 * CGFloat(sin(t * 2 + Double(k))), y: y0 - 2.5),
                    controlPoint1: NSPoint(x: x + 1.8, y: y0 + 1), controlPoint2: NSPoint(x: x - 1.6, y: y0 - 1))
            NSColor(white: 0.9, alpha: 0.35 * (1 - CGFloat(a))).setStroke()
            p.lineWidth = 0.8; p.lineCapStyle = .round; p.stroke()
        }
    }

    /// What moves on the table: the coffee tray (its cups jump on a stomp) and the mug, hopping on the beat in her
    /// own outfit.
    private static func drawTable(_ L: Layout, t: Double, beat b: (index: Int, step: Int, phase: CGFloat, dancing: Bool),
                                  stomp: CGFloat, outfit: MugOutfit, headphones: Bool) {
        let top = FamilyMomentArt.floor - FamilyArt.tableHeight
        let hop = stomp > 0 ? 0.9 * sin(.pi * min(1, (1 - stomp) * 1.6)) : 0
        FamilyArt.drawProp(.tray, at: CGPoint(x: L.mug.x - 17, y: top - 1.0 - hop), t: t)
        var p = MascotPose()
        p.look = -1
        if b.dancing {
            let u = b.phase
            p.mood = b.step == 3 ? .excited : .happy
            switch b.step {
            case 3:  if u < 0.25 { p.squash = 0.45 * (1 - u / 0.25) }
            case 2:  p.lift = 2.4 * sin(.pi * u); p.squash = -0.18 * sin(.pi * u)
            default: p.lift = 1.1 * sin(.pi * u)
            }
        } else if t >= lineEnd {
            let u = CGFloat(((t - lineEnd) / 0.42).truncatingRemainder(dividingBy: 1))
            p.mood = .excited; p.look = 0
            p.lift = 2.2 * sin(.pi * u)
            p.wave = CGPoint(x: 1, y: sin(u * 2 * .pi))
        } else {
            p.mood = .happy
        }
        MascotArt.draw(CelebrationArt.dressed(p, outfit: outfit, headphones: headphones, partyHat: false),
                       feet: L.mug, height: 12.5)
    }

    // MARK: The terrace (painted once)

    private static func paintTerrace(_ L: Layout, in r: NSRect) {
        let w = r.width
        typealias A = FamilyMomentArt
        // the night sky, glowing warm over the mountains
        A.gradient([(0, A.rgb(0.04, 0.03, 0.13)), (8, A.rgb(0.14, 0.06, 0.24)), (16, A.rgb(0.58, 0.25, 0.34))], in: r)
        A.fixedStars(in: NSRect(x: 0, y: 5.5, width: w, height: 6), seed: 3, every: 7)
        A.moon(at: L.moon, radius: 3.3)
        // Mount Lebanon and its villages, beyond the balustrade
        A.ridge(from: 0, to: w, top: 10.4, bottom: 27, seed: 2, color: A.rgb(0.20, 0.09, 0.25), villages: 0.7, amp: 2.4)
        A.ridge(from: 0, to: w, top: 14.0, bottom: 27, seed: 7, color: A.rgb(0.10, 0.04, 0.13), villages: 0.8, amp: 1.6)
        paintVine(width: w)
        WordArt.drawLightWire(width: w)
        // lanterns hanging from the vine in the open stretches (not over the moon)
        for x in lanternSpots(L, width: w) { paintLantern(at: x) }
        paintBalustrade(from: L.house, to: w, every: 5.2)
        // pots of geraniums and basil along the rail
        var x = L.house + 26
        var k = 0
        while x < w - 10 {
            if !(x > L.lane.minX + 30 && x < L.lane.maxX - 30) || k % 2 == 0 { paintPot(at: x, top: 19.6, kind: k % 3) }
            k += 1
            x += 46 + 22 * A.unit(k, 4, 4)
        }
        paintTiles(from: L.house, to: w)
        // in the open stretches: a bench with kilim cushions, a clay jar with jasmine
        let gaps = openStretches(L, width: w)
        if let g = gaps.first(where: { $0.1 - $0.0 >= 56 }) { paintBench(from: g.0 + 10, to: min(g.1 - 10, g.0 + 46)) }
        if let g = gaps.last(where: { $0.1 - $0.0 >= 30 }) { paintJar(at: g.1 - 12) }
        paintHouse(width: L.house)
        paintTableCorner(L, width: w)
    }

    /// The stretches of terrace with nothing in front: between the line and the caption, the caption and the table.
    static func openStretches(_ L: Layout, width w: CGFloat) -> [(CGFloat, CGFloat)] {
        let pill = card(4, width: w).rect
        return [(L.leadEnd + 14, pill.minX - 6), (pill.maxX + 6, L.table - 4)].filter { $0.1 > $0.0 }
    }

    /// Where the lanterns hang: one or two in each open stretch, clear of the moon.
    static func lanternSpots(_ L: Layout, width w: CGFloat) -> [CGFloat] {
        var xs: [CGFloat] = [(L.house + L.lead0 - FamilyArt.dabkeSpacing * 4) / 2]
        for (a, b) in openStretches(L, width: w) {
            let n = b - a > 150 ? 2 : (b - a > 40 ? 1 : 0)
            for i in 0..<n {
                let x = (a + (b - a) * CGFloat(i + 1) / CGFloat(n + 1)).rounded()
                if abs(x - L.moon.x) > 14 { xs.append(x) }
            }
        }
        return xs
    }

    /// A brass lantern on a chain, its coloured glass glowing.
    private static func paintLantern(at x: CGFloat) {
        typealias A = FamilyMomentArt
        A.glow(at: CGPoint(x: x, y: 8.4), radius: 11, color: A.rgb(1, 0.72, 0.36), alpha: 0.5)
        A.fill(NSRect(x: x - 0.2, y: 0.8, width: 0.4, height: 4.6), A.rgb(0.55, 0.42, 0.20))
        let cap = NSBezierPath()
        cap.move(to: NSPoint(x: x - 2.2, y: 6.4)); cap.line(to: NSPoint(x: x, y: 5.0)); cap.line(to: NSPoint(x: x + 2.2, y: 6.4)); cap.close()
        A.fill(cap, A.rgb(0.85, 0.66, 0.28), stroke: A.rgb(0.50, 0.36, 0.12), line: 0.3)
        let body = NSBezierPath(roundedRect: NSRect(x: x - 1.9, y: 6.4, width: 3.8, height: 4.4), xRadius: 0.9, yRadius: 0.9)
        A.fill(body, A.rgb(1.0, 0.82, 0.45), stroke: A.rgb(0.55, 0.40, 0.14), line: 0.45)
        A.fill(NSRect(x: x - 1.9, y: 7.9, width: 3.8, height: 0.35), A.rgb(0.70, 0.50, 0.18))
        A.fill(NSRect(x: x - 0.2, y: 6.4, width: 0.4, height: 4.4), A.rgb(0.70, 0.50, 0.18))
        A.fill(A.oval(CGPoint(x: x, y: 9.2), 0.8, 1.0), A.rgb(1, 0.96, 0.80))
        let bottom = NSBezierPath()
        bottom.move(to: NSPoint(x: x - 1.6, y: 10.8)); bottom.line(to: NSPoint(x: x, y: 12.0)); bottom.line(to: NSPoint(x: x + 1.6, y: 10.8)); bottom.close()
        A.fill(bottom, A.rgb(0.85, 0.66, 0.28), stroke: A.rgb(0.50, 0.36, 0.12), line: 0.3)
    }

    /// A wooden bench against the balustrade, kilim cushions on it.
    private static func paintBench(from x0: CGFloat, to x1: CGFloat) {
        typealias A = FamilyMomentArt
        let seat: CGFloat = 24.2, f = A.floor
        A.fill(NSRect(x: x0, y: seat, width: x1 - x0, height: 1.1), A.rgb(0.45, 0.27, 0.14))
        for lx in [x0 + 1, x1 - 2.2] { A.fill(NSRect(x: lx, y: seat + 1.1, width: 1.2, height: f - seat - 1.1), A.rgb(0.32, 0.18, 0.09)) }
        let colors = [A.rgb(0.80, 0.20, 0.22), A.rgb(0.95, 0.70, 0.25), A.rgb(0.20, 0.45, 0.55)]
        var x = x0 + 1.5
        var i = 0
        while x + 9 < x1 {
            let c = NSBezierPath(roundedRect: NSRect(x: x, y: seat - 3.4, width: 9, height: 3.6), xRadius: 1.2, yRadius: 1.2)
            A.fill(c, colors[i % 3], stroke: A.mix(colors[i % 3], .black, 0.45), line: 0.35)
            let zig = NSBezierPath()
            zig.move(to: NSPoint(x: x + 1, y: seat - 1.6))
            var zx = x + 1
            var up = true
            while zx < x + 8 { zx += 1; zig.line(to: NSPoint(x: zx, y: seat - (up ? 2.4 : 1.2))); up.toggle() }
            NSColor(white: 1, alpha: 0.75).setStroke(); zig.lineWidth = 0.3; zig.stroke()
            x += 10; i += 1
        }
    }

    /// A big clay jar spilling jasmine.
    private static func paintJar(at x: CGFloat) {
        typealias A = FamilyMomentArt
        let f = A.floor
        let jar = NSBezierPath()
        jar.move(to: NSPoint(x: x - 2.0, y: 19.5))
        jar.curve(to: NSPoint(x: x - 1.8, y: f), controlPoint1: NSPoint(x: x - 6.4, y: 21.5), controlPoint2: NSPoint(x: x - 5.4, y: f - 1))
        jar.line(to: NSPoint(x: x + 1.8, y: f))
        jar.curve(to: NSPoint(x: x + 2.0, y: 19.5), controlPoint1: NSPoint(x: x + 5.4, y: f - 1), controlPoint2: NSPoint(x: x + 6.4, y: 21.5))
        jar.close()
        A.fill(jar, A.rgb(0.72, 0.42, 0.26), stroke: A.rgb(0.40, 0.20, 0.10), line: 0.4)
        A.fill(NSRect(x: x - 2.6, y: 19.0, width: 5.2, height: 1.0), A.rgb(0.80, 0.50, 0.32))
        A.fill(NSRect(x: x - 4.6, y: 23.2, width: 9.2, height: 0.35), A.rgb(0.55, 0.30, 0.16))
        let leaves = NSBezierPath(), flowers = NSBezierPath()
        for j in 0..<14 {
            let a = Double(j) / 14 * .pi
            let rr = 3.2 + 2.0 * A.unit(j, 3, 3)
            let lx = x + CGFloat(cos(a)) * rr * 1.3, ly = 18.0 - CGFloat(sin(a)) * rr + (j % 3 == 0 ? 2.5 : 0)
            leaves.appendOval(in: NSRect(x: lx - 1.3, y: ly - 1.0, width: 2.6, height: 2.0))
            if j % 2 == 0 { flowers.appendOval(in: NSRect(x: lx - 0.5, y: ly - 0.9, width: 1.0, height: 1.0)) }
        }
        A.fill(leaves, A.rgb(0.16, 0.40, 0.18))
        A.fill(flowers, A.rgb(1, 1, 1))
    }

    /// The grape vine over the terrace: leaves along a beam, tendrils, purple bunches.
    private static func paintVine(width w: CGFloat) {
        typealias A = FamilyMomentArt
        A.fill(NSRect(x: 0, y: 0, width: w, height: 1.0), A.rgb(0.24, 0.14, 0.08))
        let shades = [A.rgb(0.12, 0.30, 0.12), A.rgb(0.20, 0.44, 0.16), A.rgb(0.32, 0.58, 0.22)]
        for (s, c) in shades.enumerated() {
            let p = NSBezierPath()
            var i = 0
            var x: CGFloat = -2
            while x < w + 2 {
                let hang: CGFloat = A.unit(i, 9, s) > 0.82 ? 2.6 : 0
                let y = 0.6 + A.unit(i, 3, s) * 2.4 + hang
                let rr = 1.1 + A.unit(i, 5, s) * 0.9 - CGFloat(s) * 0.15
                p.appendOval(in: NSRect(x: x - rr, y: y - rr * 0.8, width: 2 * rr, height: 1.6 * rr))
                i += 1
                x += 1.9 + A.unit(i, 7, s) * 1.6
            }
            c.setFill(); p.fill()
        }
        // tendrils
        A.rgb(0.30, 0.52, 0.20).setStroke()
        var x: CGFloat = 7
        var i = 0
        while x < w {
            if A.unit(i, 1, 2) > 0.5 {
                let p = NSBezierPath()
                p.move(to: NSPoint(x: x, y: 2.5))
                p.curve(to: NSPoint(x: x + 1.2, y: 6.2), controlPoint1: NSPoint(x: x + 1.6, y: 3.6), controlPoint2: NSPoint(x: x - 1.0, y: 5.0))
                p.lineWidth = 0.3; p.stroke()
            }
            i += 1
            x += 9 + 7 * A.unit(i, 2, 1)
        }
        // bunches of grapes
        x = 22
        i = 0
        while x < w - 4 {
            let grapes = NSBezierPath(), shine = NSBezierPath()
            let rows: [(dy: CGFloat, n: Int)] = [(2.6, 3), (3.7, 3), (4.7, 2), (5.6, 1)]
            for row in rows {
                for j in 0..<row.n {
                    let gx = x + (CGFloat(j) - CGFloat(row.n - 1) / 2) * 1.05
                    grapes.appendOval(in: NSRect(x: gx - 0.62, y: row.dy - 0.62, width: 1.24, height: 1.24))
                    shine.appendOval(in: NSRect(x: gx - 0.32, y: row.dy - 0.42, width: 0.32, height: 0.32))
                }
            }
            A.fill(grapes, A.rgb(0.42, 0.18, 0.46), stroke: A.rgb(0.22, 0.08, 0.26), line: 0.25)
            A.rgb(0.80, 0.62, 0.90, 0.8).setFill(); shine.fill()
            i += 1
            x += 40 + 30 * A.unit(i, 8, 8)
        }
    }

    /// The stone balustrade, in the shade of the lights: a rail, vase balusters, a base.
    private static func paintBalustrade(from x0: CGFloat, to x1: CGFloat, every gap: CGFloat) {
        typealias A = FamilyMomentArt
        let stone = A.rgb(0.58, 0.44, 0.38), shade = A.rgb(0.30, 0.20, 0.20), light = A.rgb(0.86, 0.70, 0.56)
        let balusters = NSBezierPath()
        var x = x0 + gap / 2
        while x < x1 {
            let p = NSBezierPath()
            p.move(to: NSPoint(x: x - 0.7, y: 21.2))
            p.curve(to: NSPoint(x: x - 0.8, y: 26.4), controlPoint1: NSPoint(x: x - 2.2, y: 23.6), controlPoint2: NSPoint(x: x - 0.4, y: 24.8))
            p.line(to: NSPoint(x: x + 0.8, y: 26.4))
            p.curve(to: NSPoint(x: x + 0.7, y: 21.2), controlPoint1: NSPoint(x: x + 0.4, y: 24.8), controlPoint2: NSPoint(x: x + 2.2, y: 23.6))
            p.close()
            balusters.append(p)
            x += gap
        }
        stone.setFill(); balusters.fill()
        shade.setStroke(); balusters.lineWidth = 0.35; balusters.stroke()
        A.fill(NSRect(x: x0, y: 19.6, width: x1 - x0, height: 1.7), A.rgb(0.70, 0.55, 0.45))
        A.fill(NSRect(x: x0, y: 19.6, width: x1 - x0, height: 0.45), light)
        A.fill(NSRect(x: x0, y: 21.1, width: x1 - x0, height: 0.35), shade)
        A.fill(NSRect(x: x0, y: 26.3, width: x1 - x0, height: 1.3), A.rgb(0.50, 0.38, 0.32))
    }

    /// A terracotta pot on the rail: geraniums (red, pink) or basil.
    private static func paintPot(at x: CGFloat, top y: CGFloat, kind: Int) {
        typealias A = FamilyMomentArt
        let pot = NSBezierPath()
        pot.move(to: NSPoint(x: x - 2.8, y: y - 3.2)); pot.line(to: NSPoint(x: x + 2.8, y: y - 3.2))
        pot.line(to: NSPoint(x: x + 2.1, y: y)); pot.line(to: NSPoint(x: x - 2.1, y: y)); pot.close()
        A.fill(pot, A.rgb(0.76, 0.38, 0.22), stroke: A.rgb(0.45, 0.20, 0.12), line: 0.35)
        A.fill(NSRect(x: x - 3.0, y: y - 3.4, width: 6.0, height: 0.9), A.rgb(0.84, 0.46, 0.28))
        let leaves = NSBezierPath()
        for j in 0..<9 {
            let a = Double(j) / 9 * .pi
            leaves.appendOval(in: NSRect(x: x + CGFloat(cos(a)) * 2.6 - 1.1, y: y - 4.4 - CGFloat(sin(a)) * 2.0 - 0.9, width: 2.2, height: 1.8))
        }
        A.fill(leaves, kind == 2 ? A.rgb(0.30, 0.62, 0.24) : A.rgb(0.20, 0.45, 0.17))
        guard kind != 2 else { return }
        let flower = kind == 0 ? A.rgb(0.95, 0.20, 0.25) : A.rgb(1.0, 0.45, 0.65)
        let petals = NSBezierPath()
        for j in 0..<5 {
            let fx = x + CGFloat(j - 2) * 1.2, fy = y - 6.0 - CGFloat(abs(j - 2)) * -0.5
            petals.appendOval(in: NSRect(x: fx - 0.8, y: fy - 0.8, width: 1.6, height: 1.6))
        }
        flower.setFill(); petals.fill()
    }

    /// Terracotta tiles, from the house to the end of the bar.
    private static func paintTiles(from x0: CGFloat, to x1: CGFloat) {
        typealias A = FamilyMomentArt
        A.fill(NSRect(x: x0, y: 27.6, width: x1 - x0, height: 2.4), A.rgb(0.58, 0.29, 0.19))
        let alt = NSBezierPath()
        var x = x0
        var i = 0
        while x < x1 {
            if i % 2 == 0 { alt.appendRect(NSRect(x: x, y: 27.6, width: 6.4, height: 1.25)) } else { alt.appendRect(NSRect(x: x, y: 28.85, width: 6.4, height: 1.15)) }
            x += 6.4; i += 1
        }
        A.rgb(0.64, 0.34, 0.22).setFill(); alt.fill()
        A.fill(NSRect(x: x0, y: 27.6, width: x1 - x0, height: 0.4), A.rgb(0.78, 0.48, 0.32))
        let grout = NSBezierPath()
        x = x0
        while x < x1 { grout.appendRect(NSRect(x: x, y: 27.6, width: 0.3, height: 2.4)); x += 6.4 }
        grout.appendRect(NSRect(x: x0, y: 28.8, width: x1 - x0, height: 0.25))
        A.rgb(0.40, 0.19, 0.12).setFill(); grout.fill()
    }

    /// The family house at the left end: sandstone, a red-tiled eave, the triple-arched window and the open door,
    /// lit warm from inside, a brass lantern, bougainvillea.
    private static func paintHouse(width hw: CGFloat) {
        typealias A = FamilyMomentArt
        let r = NSRect(x: 0, y: 0, width: hw, height: 30)
        A.gradient([(2, A.rgb(0.84, 0.68, 0.48)), (30, A.rgb(0.62, 0.46, 0.32))], in: r)
        // stone courses
        let joints = NSBezierPath()
        var y: CGFloat = 4.6
        var row = 0
        while y < 30 {
            joints.appendRect(NSRect(x: 0, y: y, width: hw, height: 0.3))
            var x: CGFloat = row % 2 == 0 ? 3 : 6.5
            while x < hw { joints.appendRect(NSRect(x: x, y: y - 3.3, width: 0.3, height: 3.3)); x += 7 }
            y += 3.4; row += 1
        }
        A.rgb(0.55, 0.40, 0.27, 0.55).setFill(); joints.fill()
        // quoins at the corner
        for (i, qy) in stride(from: CGFloat(3), to: 30, by: 3.4).enumerated() {
            A.fill(NSRect(x: hw - (i % 2 == 0 ? 4.4 : 2.8), y: qy, width: i % 2 == 0 ? 4.4 : 2.8, height: 3.1), A.rgb(0.90, 0.78, 0.60))
        }
        // the door: an arch, warm light inside, the green door swung open against the wall
        let dx0 = hw - 24, dw: CGFloat = 15
        let door = NSBezierPath()
        door.move(to: NSPoint(x: dx0, y: 30))
        door.line(to: NSPoint(x: dx0, y: 13))
        door.appendArc(withCenter: NSPoint(x: dx0 + dw / 2, y: 13), radius: dw / 2, startAngle: 180, endAngle: 360, clockwise: false)
        door.line(to: NSPoint(x: dx0 + dw, y: 30))
        door.close()
        A.fill(door, A.rgb(0.92, 0.80, 0.62), stroke: A.rgb(0.95, 0.86, 0.70), line: 2.2)
        NSGraphicsContext.saveGraphicsState()
        door.addClip()
        A.gradient([(5, A.rgb(1.0, 0.86, 0.52)), (30, A.rgb(0.90, 0.52, 0.24))], in: door.bounds)
        // a glimpse inside: a hanging lamp, a picture
        A.fill(NSRect(x: dx0 + dw / 2 - 0.2, y: 5, width: 0.4, height: 5), A.rgb(0.35, 0.22, 0.12))
        A.fill(A.oval(CGPoint(x: dx0 + dw / 2, y: 10.6), 2.2, 1.3), A.rgb(1, 0.95, 0.75))
        A.fill(NSRect(x: dx0 + 3, y: 16, width: 4, height: 3.4), A.rgb(0.62, 0.38, 0.20))
        NSGraphicsContext.restoreGraphicsState()
        let leaf = NSBezierPath(rect: NSRect(x: dx0 - 5.2, y: 12.5, width: 4.6, height: 17.5))
        A.fill(leaf, A.rgb(0.14, 0.40, 0.42), stroke: A.rgb(0.07, 0.22, 0.24), line: 0.5)
        for py in [14.2, 21.4] as [CGFloat] {
            A.fill(NSBezierPath(rect: NSRect(x: dx0 - 4.4, y: py, width: 3.0, height: 5.6)), A.rgb(0.20, 0.50, 0.52), stroke: A.rgb(0.07, 0.22, 0.24), line: 0.3)
        }
        // the light spilling out onto the tiles
        let spill = NSBezierPath()
        spill.move(to: NSPoint(x: dx0, y: 30)); spill.line(to: NSPoint(x: dx0 + dw, y: 30))
        spill.line(to: NSPoint(x: dx0 + dw + 26, y: 30)); spill.line(to: NSPoint(x: dx0 + dw, y: 27.6)); spill.close()
        A.rgb(1, 0.80, 0.45, 0.22).setFill(); spill.fill()
        // the window: three arches on two slim columns, or one when the house is narrow
        let wx0: CGFloat = 5, wy0: CGFloat = 8, wy1: CGFloat = 19
        let arches = hw >= 96 ? 3 : 1
        let aw: CGFloat = arches == 3 ? 8.4 : 10
        for i in 0..<arches {
            let ax = wx0 + CGFloat(i) * (aw + 1.4)
            let a = NSBezierPath()
            a.move(to: NSPoint(x: ax, y: wy1)); a.line(to: NSPoint(x: ax, y: wy0 + aw / 2))
            a.appendArc(withCenter: NSPoint(x: ax + aw / 2, y: wy0 + aw / 2), radius: aw / 2, startAngle: 180, endAngle: 360, clockwise: false)
            a.line(to: NSPoint(x: ax + aw, y: wy1)); a.close()
            A.fill(a, A.rgb(1.0, 0.84, 0.50), stroke: A.rgb(0.95, 0.88, 0.74), line: 1.2)
            NSGraphicsContext.saveGraphicsState(); a.addClip()
            A.gradient([(wy0, A.rgb(1.0, 0.90, 0.62)), (wy1, A.rgb(0.95, 0.62, 0.30))], in: a.bounds)
            A.fill(NSRect(x: ax + aw / 2 - 0.25, y: wy0, width: 0.5, height: wy1 - wy0), A.rgb(0.55, 0.34, 0.18, 0.6))
            A.fill(NSRect(x: ax, y: wy0 + 5.6, width: aw, height: 0.5), A.rgb(0.55, 0.34, 0.18, 0.6))
            NSGraphicsContext.restoreGraphicsState()
        }
        let sillW = CGFloat(arches) * (aw + 1.4) + 1.4
        A.fill(NSRect(x: wx0 - 1.6, y: wy1, width: sillW + 1.8, height: 1.2), A.rgb(0.95, 0.86, 0.70))
        A.glow(at: CGPoint(x: wx0 + sillW / 2, y: 14), radius: 16, color: A.rgb(1, 0.75, 0.40), alpha: 0.22)
        // a brass lantern by the door, glowing
        let lx = dx0 - 9
        if lx > wx0 + sillW + 4 {
            A.glow(at: CGPoint(x: lx, y: 11.5), radius: 9, color: A.rgb(1, 0.78, 0.40), alpha: 0.45)
            A.fill(NSRect(x: lx - 0.2, y: 7.0, width: 0.4, height: 2.0), A.rgb(0.30, 0.22, 0.12))
            let cage = NSBezierPath(roundedRect: NSRect(x: lx - 1.6, y: 9, width: 3.2, height: 4.6), xRadius: 0.8, yRadius: 0.8)
            A.fill(cage, A.rgb(1, 0.88, 0.55), stroke: A.rgb(0.62, 0.45, 0.16), line: 0.5)
            A.fill(NSBezierPath(rect: NSRect(x: lx - 2.0, y: 8.5, width: 4.0, height: 0.8)), A.rgb(0.70, 0.52, 0.20))
        }
        // the red tiles of the eave, overhanging the terrace
        let eave = NSBezierPath()
        eave.move(to: NSPoint(x: 0, y: 0)); eave.line(to: NSPoint(x: hw + 5, y: 0)); eave.line(to: NSPoint(x: hw + 5, y: 2.0))
        var ex = hw + 5
        while ex > 0 {
            eave.curve(to: NSPoint(x: ex - 2.4, y: 2.0), controlPoint1: NSPoint(x: ex - 0.4, y: 3.1), controlPoint2: NSPoint(x: ex - 2.0, y: 3.1))
            ex -= 2.4
        }
        eave.line(to: NSPoint(x: 0, y: 2.0)); eave.close()
        A.fill(eave, A.rgb(0.72, 0.24, 0.15), stroke: A.rgb(0.42, 0.12, 0.08), line: 0.4)
        A.fill(NSRect(x: 0, y: 0, width: hw + 5, height: 0.6), A.rgb(0.86, 0.38, 0.24))
        // bougainvillea climbing the corner and along the eave
        let leaves = NSBezierPath(), flowers = NSBezierPath(), light = NSBezierPath()
        var i = 0
        for (cx, cy) in stride(from: CGFloat(3.5), to: 24, by: 1.6).map({ (hw - 2.2 + 1.6 * sin($0 * 0.9), $0) }) + stride(from: hw - 4, to: hw * 0.45, by: -2.2).map({ ($0, CGFloat(3.4)) }) {
            let jx = (A.unit(i, 1, 9) - 0.5) * 2.4, jy = (A.unit(i, 2, 9) - 0.5) * 1.8
            leaves.appendOval(in: NSRect(x: cx + jx - 1.1, y: cy + jy - 0.8, width: 2.2, height: 1.6))
            if A.unit(i, 3, 9) > 0.35 { flowers.appendOval(in: NSRect(x: cx - jx - 0.8, y: cy - jy - 0.8, width: 1.6, height: 1.6)) }
            if A.unit(i, 4, 9) > 0.7 { light.appendOval(in: NSRect(x: cx + jy - 0.5, y: cy + jx * 0.5 - 0.5, width: 1.0, height: 1.0)) }
            i += 1
        }
        A.rgb(0.16, 0.40, 0.16).setFill(); leaves.fill()
        A.rgb(0.86, 0.16, 0.52).setFill(); flowers.fill()
        A.rgb(1.0, 0.45, 0.75).setFill(); light.fill()
    }

    /// The corner at the right end: the narguileh, the long table with its embroidered cloth and the mezze, a lemon
    /// tree in its pot when there is room.
    private static func paintTableCorner(_ L: Layout, width w: CGFloat) {
        typealias A = FamilyMomentArt
        let f = A.floor
        // the narguileh: a glass base, a brass stem, the clay bowl (the coal glows every frame), the hose
        let nx = L.table + 7
        let vase = NSBezierPath()
        vase.move(to: NSPoint(x: nx - 1.0, y: 21.6))
        vase.curve(to: NSPoint(x: nx - 1.6, y: f), controlPoint1: NSPoint(x: nx - 4.4, y: 24.5), controlPoint2: NSPoint(x: nx - 4.0, y: f))
        vase.line(to: NSPoint(x: nx + 1.6, y: f))
        vase.curve(to: NSPoint(x: nx + 1.0, y: 21.6), controlPoint1: NSPoint(x: nx + 4.0, y: f), controlPoint2: NSPoint(x: nx + 4.4, y: 24.5))
        vase.close()
        A.fill(vase, A.rgb(0.30, 0.70, 0.72, 0.85), stroke: A.rgb(0.10, 0.30, 0.34), line: 0.45)
        A.fill(NSRect(x: nx - 2.6, y: 25.6, width: 5.2, height: 3.2), A.rgb(0.22, 0.55, 0.62, 0.6))
        A.fill(NSRect(x: nx - 0.45, y: 12.6, width: 0.9, height: 9.2), A.rgb(0.88, 0.70, 0.30))
        for sy in [15.0, 18.5] as [CGFloat] { A.fill(A.oval(CGPoint(x: nx, y: sy), 1.3, 0.5), A.rgb(0.95, 0.80, 0.40)) }
        A.fill(A.oval(CGPoint(x: nx, y: 19.8), 3.0, 0.5), A.rgb(0.88, 0.70, 0.30))
        let bowl = NSBezierPath()
        bowl.move(to: NSPoint(x: nx - 2.0, y: 11.0)); bowl.line(to: NSPoint(x: nx + 2.0, y: 11.0))
        bowl.line(to: NSPoint(x: nx + 0.8, y: 13.0)); bowl.line(to: NSPoint(x: nx - 0.8, y: 13.0)); bowl.close()
        A.fill(bowl, A.rgb(0.62, 0.30, 0.18), stroke: A.rgb(0.35, 0.15, 0.08), line: 0.35)
        let hose = NSBezierPath()
        hose.move(to: NSPoint(x: nx + 1.2, y: 17))
        hose.curve(to: NSPoint(x: nx + 11, y: 22.4), controlPoint1: NSPoint(x: nx + 8, y: 15), controlPoint2: NSPoint(x: nx + 5, y: 26))
        A.rgb(0.10, 0.26, 0.30).setStroke(); hose.lineWidth = 0.9; hose.lineCapStyle = .round; hose.stroke()

        // the table and its cloth, two straw chairs pulled out (everyone is dancing)
        let top = f - FamilyArt.tableHeight
        let tx0 = L.table + 16, tx1 = w - (L.tree ? 32 : 4)
        for (cx, s) in [(tx0 + 3, CGFloat(-1)), (tx1 - 3, 1)] {
            let seat = f - FamilyArt.seatHeight
            A.fill(NSRect(x: cx - 3.5, y: seat, width: 7, height: 1.0), A.rgb(0.85, 0.70, 0.40))
            A.fill(NSRect(x: cx + s * 3.0 - 0.5, y: seat - 8.5, width: 1.1, height: f - seat + 8.5), A.rgb(0.40, 0.24, 0.12))
            A.fill(NSRect(x: cx - s * 3.0 - 0.5, y: seat + 1, width: 1.0, height: f - seat - 1), A.rgb(0.40, 0.24, 0.12))
            for y in [seat - 7.6, seat - 5.0] { A.fill(NSRect(x: cx + s * 3.0 - (s > 0 ? 0 : 0), y: y, width: 0.9, height: 0.7), A.rgb(0.55, 0.36, 0.18)) }
        }
        A.fill(NSRect(x: tx0 + 1.5, y: top + 2, width: 1.4, height: f - top - 2), A.rgb(0.30, 0.18, 0.10))
        A.fill(NSRect(x: tx1 - 2.9, y: top + 2, width: 1.4, height: f - top - 2), A.rgb(0.30, 0.18, 0.10))
        let cloth = NSBezierPath()
        cloth.move(to: NSPoint(x: tx0, y: top)); cloth.line(to: NSPoint(x: tx1, y: top)); cloth.line(to: NSPoint(x: tx1, y: top + 3.8))
        var cx = tx1
        while cx > tx0 {
            cloth.curve(to: NSPoint(x: max(tx0, cx - 3), y: top + 3.8), controlPoint1: NSPoint(x: cx - 0.6, y: top + 5.0), controlPoint2: NSPoint(x: cx - 2.4, y: top + 5.0))
            cx -= 3
        }
        cloth.close()
        A.fill(cloth, A.rgb(0.98, 0.95, 0.88), stroke: A.rgb(0.80, 0.72, 0.64), line: 0.35)
        // red embroidery along the hem
        let stitch = NSBezierPath()
        var sx = tx0 + 1.5
        while sx < tx1 - 1 {
            stitch.move(to: NSPoint(x: sx, y: top + 2.0)); stitch.line(to: NSPoint(x: sx + 0.8, y: top + 2.9)); stitch.line(to: NSPoint(x: sx + 1.6, y: top + 2.0))
            sx += 1.6
        }
        A.rgb(0.80, 0.16, 0.20).setStroke(); stitch.lineWidth = 0.3; stitch.stroke()
        // the mezze: tabbouleh, hummus, a bowl of fruit, a basket of bread, lemonade; the coffee tray and the mug are
        // drawn live
        let left = tx0 + 5
        FamilyArt.drawProp(.bowl, at: CGPoint(x: left + 4.5, y: top - 1.6), scale: 1.2)
        FamilyArt.drawProp(.plate, at: CGPoint(x: left + 14.5, y: top - 1.2), scale: 1.2)
        if L.mug.x - 17 - 6 - (left + 20) > 9 {
            let fx = left + 25
            A.fill(A.oval(CGPoint(x: fx, y: top - 0.6), 4.0, 0.9), A.rgb(0.95, 0.95, 0.92), stroke: A.rgb(0.70, 0.70, 0.72), line: 0.35)
            for (dx, dy, c) in [(-2.2, -1.4, A.rgb(0.45, 0.22, 0.45)), (0.0, -2.0, A.rgb(0.55, 0.75, 0.30)), (2.2, -1.4, A.rgb(0.45, 0.22, 0.45)),
                                (-1.0, -3.0, A.rgb(0.90, 0.30, 0.25)), (1.2, -3.1, A.rgb(0.45, 0.22, 0.45))] as [(CGFloat, CGFloat, NSColor)] {
                A.fill(A.oval(CGPoint(x: fx + dx, y: top + dy), 1.3, 1.2), c, stroke: A.mix(c, .black, 0.4), line: 0.25)
            }
        }
        let basket = NSBezierPath(roundedRect: NSRect(x: L.mug.x + 9, y: top - 2.2, width: 7, height: 2.2), xRadius: 0.8, yRadius: 0.8)
        for j in 0..<3 { A.fill(A.oval(CGPoint(x: L.mug.x + 10.6 + CGFloat(j) * 1.9, y: top - 2.4), 1.6, 0.9), A.rgb(0.96, 0.84, 0.60), stroke: A.rgb(0.80, 0.62, 0.40), line: 0.3) }
        A.fill(basket, A.rgb(0.70, 0.50, 0.26), stroke: A.rgb(0.45, 0.30, 0.14), line: 0.35)
        if tx1 - (L.mug.x + 17) > 6 {
            let jx = L.mug.x + 20
            let jug = NSBezierPath(roundedRect: NSRect(x: jx - 1.7, y: top - 6.0, width: 3.4, height: 6.0), xRadius: 1.0, yRadius: 1.0)
            A.fill(jug, A.rgb(0.98, 0.90, 0.40, 0.9), stroke: A.rgb(0.70, 0.62, 0.40), line: 0.35)
            A.fill(NSRect(x: jx - 1.7, y: top - 6.0, width: 3.4, height: 1.4), A.rgb(0.95, 0.97, 1.0, 0.7))
            A.fill(A.oval(CGPoint(x: jx + 0.6, y: top - 3.8), 0.7, 0.7), A.rgb(0.98, 0.84, 0.20))
        }
        // the lemon tree in a big pot
        guard L.tree else { return }
        let lx = w - 16
        let pot = NSBezierPath()
        pot.move(to: NSPoint(x: lx - 6.5, y: 22.5)); pot.line(to: NSPoint(x: lx + 6.5, y: 22.5))
        pot.line(to: NSPoint(x: lx + 5.0, y: f)); pot.line(to: NSPoint(x: lx - 5.0, y: f)); pot.close()
        A.fill(pot, A.rgb(0.74, 0.36, 0.20), stroke: A.rgb(0.42, 0.18, 0.10), line: 0.4)
        A.fill(NSRect(x: lx - 7, y: 21.8, width: 14, height: 1.4), A.rgb(0.82, 0.44, 0.26))
        A.fill(NSRect(x: lx - 0.6, y: 12, width: 1.2, height: 10), A.rgb(0.36, 0.22, 0.12))
        let crown = NSBezierPath(), hi = NSBezierPath(), lemons = NSBezierPath()
        for j in 0..<16 {
            let a = Double(j) / 16 * 2 * .pi
            let rr = 5.0 + 2.0 * A.unit(j, 4, 1)
            crown.appendOval(in: NSRect(x: lx + CGFloat(cos(a)) * 6.2 - rr / 2 * 1.2, y: 10.5 + CGFloat(sin(a)) * 4.6 - rr / 2, width: rr * 1.2, height: rr))
            if j % 2 == 0 { hi.appendOval(in: NSRect(x: lx + CGFloat(cos(a)) * 5 - 1.6, y: 9 + CGFloat(sin(a)) * 3.2 - 1.2, width: 3.2, height: 2.4)) }
            if A.unit(j, 6, 2) > 0.45 { lemons.appendOval(in: NSRect(x: lx + CGFloat(cos(a + 0.3)) * 6.4 - 0.9, y: 11 + CGFloat(sin(a + 0.3)) * 4.6 - 0.7, width: 1.8, height: 1.4)) }
        }
        A.fill(crown, A.rgb(0.12, 0.34, 0.14))
        A.fill(hi, A.rgb(0.22, 0.50, 0.20))
        A.fill(lemons, A.rgb(1.0, 0.86, 0.22), stroke: A.rgb(0.70, 0.55, 0.10), line: 0.25)
    }
}

// MARK: - Good night

/// The good night's rooms, left to right.
enum NightRoom: Int, CaseIterable {
    case parents, loulou, salon, ahmad, yasso
}

struct NightLayout {
    static let ext: CGFloat = 4.5, wall: CGFloat = 2.5
    static let ceiling: CGFloat = 2.3        // the ceiling's underside (the roof above it)
    static let floorTop: CGFloat = 28.9      // where the floorboards start
    static let mattress: CGFloat = 25.0      // a bed's mattress top: the sleepers lie on it (low: a lying head stays under the bubbles)
    static let maxHouse: CGFloat = 470

    let width: CGFloat
    let houseMinX: CGFloat, houseMaxX: CGFloat
    let rooms: [NSRect]
    let sc: CGFloat

    init(width w: CGFloat) {
        width = w
        let h = min(Self.maxHouse, w - 68)
        houseMinX = ((w - h) / 2).rounded()
        houseMaxX = houseMinX + h
        let inner = h - 2 * Self.ext - 4 * Self.wall
        // every edge on the half-point grid (whole device pixels at 2x): the sleepers' sprites go back pixel for pixel
        let b = (inner / 5.45 * 2).rounded(.down) / 2, s = inner - 4 * b
        var x = houseMinX + Self.ext
        var rs: [NSRect] = []
        for r in NightRoom.allCases {
            let rw = r == .salon ? s : b
            rs.append(NSRect(x: x, y: 0, width: rw, height: 30))
            x += rw + Self.wall
        }
        rooms = rs
        sc = rs[NightRoom.salon.rawValue].midX
    }

    func room(_ r: NightRoom) -> NSRect { rooms[r.rawValue] }

    /// The nearest half-point (so a cached bitmap, drawn back or clipped at this edge, lands on a whole device pixel at 2x).
    private static func grid(_ x: CGFloat) -> CGFloat { (x * 2).rounded() / 2 }

    /// What a room's lamp lights: the room and half of each wall it shares, from the ceiling slab down. Kept on the
    /// half-point grid: clipping the cached night picture to an off-grid edge resamples it there, unlike a live repaint.
    func lightRect(_ r: NightRoom) -> NSRect {
        let rr = room(r)
        let l = r == .parents ? rr.minX : Self.grid(rr.minX - Self.wall / 2)
        let rgt = r == .yasso ? rr.maxX : Self.grid(rr.maxX + Self.wall / 2)
        let top = Self.grid(1.6)
        return NSRect(x: l, y: top, width: rgt - l, height: 30 - top)
    }

    /// Which room `x` is in (nil outside the house).
    func roomAt(_ x: CGFloat) -> NightRoom? {
        guard x >= houseMinX + Self.ext, x <= houseMaxX - Self.ext else { return nil }
        for r in NightRoom.allCases where x <= lightRect(r).maxX { return r }
        return .yasso
    }

    /// The beds: Baba and Mama's and Loulou's have their heads to the left, Ahmad's and Yasso's to the right (against
    /// the outer walls and the parents' wall), the foot toward the door.
    func bedFacing(_ r: NightRoom) -> CGFloat { r == .ahmad || r == .yasso ? 1 : -1 }
    func bedSoles(_ r: NightRoom) -> CGFloat {
        let rr = room(r)
        return bedFacing(r) < 0 ? rr.minX + 43 : rr.maxX - 43
    }

    /// Where each one lies (the sleep pose's feet: the soles on the mattress top) and which way.
    func bed(_ m: FamilyMember) -> (feet: CGPoint, facing: CGFloat) {
        let r = Self.room(of: m)
        let f = bedFacing(r)
        let x = bedSoles(r)
        if m == .mama { return (CGPoint(x: x - f * Self.farSide, y: Self.mattress - Self.farRise), f) }     // the far side of the double bed
        return (CGPoint(x: x, y: Self.mattress), f)
    }

    /// Mama lies on the double bed's far side: a little along it and higher up (seen from the side, her face shows
    /// over Baba's head, their duvet one mound).
    static let farSide: CGFloat = 2.5, farRise: CGFloat = 5.5
    /// Where each one stands to get into bed: past the foot (the double bed is longer; Mama a step further).
    func bedside(_ m: FamilyMember) -> CGFloat {
        let r = Self.room(of: m)
        let f = bedFacing(r)
        switch m {
        case .baba: return bedSoles(r) - f * 15
        case .mama: return bedSoles(r) - f * 24
        default:    return bedSoles(r) - f * 9
        }
    }

    static func room(of m: FamilyMember) -> NightRoom {
        switch m {
        case .baba, .mama: return .parents
        case .loulou:      return .loulou
        case .ahmad:       return .ahmad
        case .yasso:       return .yasso
        }
    }

    /// The row in the salon at the start, left to right: Baba, Mama, Loulou, Ahmad, Yasso.
    func slot(_ m: FamilyMember) -> CGFloat {
        switch m {
        case .baba:   return sc - 38
        case .mama:   return sc - 19
        case .loulou: return sc
        case .ahmad:  return sc + 19
        case .yasso:  return sc + 38
        }
    }

    /// The salon's floor lamp (Loulou switches it off on her way) and where she stands to reach it.
    var salonLamp: CGFloat { room(.salon).minX + 9 }
    var lampSpot: CGFloat { salonLamp + 8 }
    /// Loulou's desk (to the right of her bed) and where she sits at it, facing it.
    var desk: NSRect {
        let x0 = bedSoles(.loulou) + 12
        return NSRect(x: x0, y: Self.floorTop - 9.0, width: min(24, room(.loulou).maxX - 2 - x0), height: 9.0)
    }
    var deskSeat: CGFloat { desk.minX - 1 }
}

/// One person's script: what they are doing from each time on.
enum NightAct {
    case stand(CGFloat)                         // facing
    case gesture(FamilyPose, CGFloat)           // wave, flex, pass, yawn: standing, from its start
    case walk                                   // to the next place on their way, yawning for the first ~2 s
    case sit                                    // at Loulou's desk, typing
    case bed                                    // into bed (0.45 s), the blanket pulled up (0.4 s), asleep
}

struct NightStep {
    var at: Double
    var act: NightAct
}

/// A person as drawn at one moment.
struct NightFigure {
    var member: FamilyMember
    var x: CGFloat
    var facing: CGFloat
    var pose: FamilyPose
    var poseT: Double
    var walking = false
    var seated = false
    var bed: CGFloat = 0            // 0 standing ... 1 lying
    var blanket: CGFloat = 0        // 0 ... 1 pulled up
    var bedAt: Double?
    var speed: CGFloat = 0
}

enum GoodNightArt {

    static let length = 14.4
    static let fadeIn = 0.35, fadeOut = 0.6
    static let getIn = 0.45, pullUp = 0.4
    /// The lamps' click: the room goes dark in this long.
    static let click = 0.16
    /// Walking pace: the legs keep up with the feet up to this many times their natural pace.
    static let naturalPace: CGFloat = 17, maxLegRate: CGFloat = 1.9

    static let caption = "Good night Loulou 🌙"
    static let captionAt = 12.7

    /// The script (seconds). Everyone starts in the salon in pajamas.
    static let script: [FamilyMember: [NightStep]] = [
        .baba: [NightStep(at: 0, act: .stand(-1)), NightStep(at: 0.3, act: .gesture(.wave, -1)), NightStep(at: 1.25, act: .stand(-1)),
                NightStep(at: 1.6, act: .walk), NightStep(at: 6.6, act: .stand(-1)), NightStep(at: 7.4, act: .gesture(.wave, -1)),
                NightStep(at: 8.6, act: .bed)],
        .mama: [NightStep(at: 0, act: .stand(1)), NightStep(at: 1.75, act: .walk), NightStep(at: 7.2, act: .stand(-1)),
                NightStep(at: 9.1, act: .gesture(.wave, -1)), NightStep(at: 10.3, act: .bed)],
        .loulou: [NightStep(at: 0, act: .stand(1)), NightStep(at: 1.9, act: .walk), NightStep(at: 3.45, act: .gesture(.pass, -1)),
                  NightStep(at: 3.95, act: .walk), NightStep(at: 5.5, act: .sit), NightStep(at: 10.05, act: .gesture(.wave, 1)),
                  NightStep(at: 11.55, act: .bed)],
        .ahmad: [NightStep(at: 0, act: .stand(-1)), NightStep(at: 1.3, act: .walk), NightStep(at: 4.0, act: .gesture(.flex, -1)),
                 NightStep(at: 5.35, act: .bed)],
        .yasso: [NightStep(at: 0, act: .stand(-1)), NightStep(at: 1.05, act: .walk), NightStep(at: 6.05, act: .gesture(.wave, -1)),
                 NightStep(at: 7.4, act: .bed)],
    ]

    /// The good nights, in turn: who, the line, which side of the head, when.
    struct Line {
        var member: FamilyMember
        var text: String
        var side: CGFloat
        var from: Double
        var to: Double
    }
    static let lines: [Line] = [
        Line(member: .baba, text: "Yalla, 3al takht! 🌙", side: -1, from: 0.3, to: 1.55),
        Line(member: .ahmad, text: "Tisbahi 3ala kheir 💪", side: -1, from: 4.05, to: 5.3),
        Line(member: .yasso, text: "Bonne nuit Loulou! ✨", side: -1, from: 6.1, to: 7.35),
        Line(member: .baba, text: "Tisbaho 3ala kheir 😴", side: -1, from: 7.4, to: 8.6),
        Line(member: .mama, text: "Ahlam helwe ya albi 💜", side: -1, from: 9.1, to: 10.3),
        Line(member: .loulou, text: "W ento min ahlo 💜", side: 1, from: 10.35, to: 11.55),
    ]

    /// When each lamp clicks off: the salon as Loulou passes it, then each room once its people are in bed.
    static let lampOff: [NightRoom: Double] = [.salon: 3.7, .ahmad: 6.55, .yasso: 8.5, .parents: 11.25, .loulou: 12.55]

    /// The rooms, in the order their lights go out.
    static var lampOrder: [NightRoom] { lampOff.sorted { $0.value < $1.value }.map(\.key) }

    /// 0 lit ... 1 dark.
    static func darkness(_ r: NightRoom, t: Double) -> CGFloat {
        guard let off = lampOff[r] else { return 0 }
        return FamilyMomentArt.smooth((t - off) / click)
    }

    /// How dark it is where `x` is (outside the house: 0, the night is its own).
    static func darkness(at x: CGFloat, _ L: NightLayout, t: Double) -> CGFloat {
        guard let r = L.roomAt(x) else { return 0 }
        return darkness(r, t: t)
    }

    static func plan() -> CelebrationPlan {
        var p = CelebrationPlan(length: length)
        p.haptics = lampOrder.map { (lampOff[$0]!, false) } + [(captionAt, false)]
        p.haptics.sort { $0.at < $1.at }
        return p
    }

    // MARK: The script, worked out

    /// The yawn pose's own clock, set so a yawn starts the moment a walk does.
    static func yawnStart(_ m: FamilyMember) -> Double {
        let ph = Double(FamilyMember.allCases.firstIndex(of: m)!) * 1.37
        var s = 0.3 - ph * 0.2
        while s < 0 { s += 4.2 }
        return s
    }

    /// Where a walk goes: every walk's target, in order, for a member.
    static func walkTargets(_ m: FamilyMember, _ L: NightLayout) -> [CGFloat] {
        switch m {
        case .loulou: return [L.lampSpot, L.deskSeat]
        default:      return [L.bedside(m)]
        }
    }

    /// Where `m` is and what they are doing at `t`.
    static func figure(_ m: FamilyMember, t: Double, _ L: NightLayout) -> NightFigure {
        let steps = script[m]!
        var x = L.slot(m)
        var targets = walkTargets(m, L)
        for (i, s) in steps.enumerated() {
            let end = i + 1 < steps.count ? steps[i + 1].at : .infinity
            if case .walk = s.act, !targets.isEmpty {
                let to = targets.removeFirst()
                let dur = end - s.at
                let dist = abs(to - x)
                let dir: CGFloat = to >= x ? 1 : -1
                let speed = dur.isFinite && dur > 0 ? dist / CGFloat(dur) : 0
                if t < end {
                    // walking: the legs keep up with the pace (up to maxLegRate), the first stretch a big yawn
                    let e = CGFloat(min(max((t - s.at) / dur, 0), 1))
                    let rate = min(max(Double(speed / naturalPace), 1), Double(maxLegRate))
                    let tau = yawnStart(m) + (t - s.at) * rate
                    let yawning = tau - yawnStart(m) < 2.2
                    return NightFigure(member: m, x: x + (to - x) * e, facing: dir, pose: yawning ? .yawn : .walk, poseT: tau,
                                       walking: true, speed: speed)
                }
                x = to
                continue
            }
            guard t < end else { continue }
            let local = t - s.at
            switch s.act {
            case .stand(let fc):
                return NightFigure(member: m, x: x, facing: fc, pose: .stand, poseT: t)
            case .gesture(let p, let fc):
                let pt: Double
                switch p {
                case .flex: pt = local + 0.35
                case .yawn: pt = yawnStart(m) + local
                default:    pt = local
                }
                return NightFigure(member: m, x: x, facing: fc, pose: p, poseT: pt)
            case .sit:
                return NightFigure(member: m, x: x, facing: 1, pose: .sit, poseT: t, seated: true)
            case .bed:
                let k = FamilyMomentArt.smooth(local / getIn)
                let pull = FamilyMomentArt.smooth((local - getIn) / pullUp)
                return NightFigure(member: m, x: x, facing: x > L.bed(m).feet.x ? -1 : 1, pose: .stand, poseT: t, bed: k,
                                   blanket: pull, bedAt: s.at)
            case .walk:
                return NightFigure(member: m, x: x, facing: 1, pose: .stand, poseT: t)
            }
        }
        return NightFigure(member: m, x: x, facing: 1, pose: .stand, poseT: t)
    }

    static func figures(t: Double, _ L: NightLayout) -> [NightFigure] {
        FamilyMember.allCases.map { figure($0, t: t, L) }
    }

    /// The head of whoever says `line` at `t` (standing, or lying in bed).
    static func head(_ line: Line, t: Double, _ L: NightLayout) -> CGPoint {
        let f = figure(line.member, t: t, L)
        if f.bed >= 1 {
            let b = L.bed(line.member)
            return FamilyArt.headCenter(line.member, pose: .sleep, feet: b.feet, t: 0, facing: b.facing)
        }
        return FamilyArt.headCenter(line.member, pose: f.pose, feet: CGPoint(x: f.x, y: FamilyMomentArt.floor), t: f.poseT,
                                    facing: f.facing, walking: f.walking, seated: f.seated)
    }

    /// How far a bubble stays from a head's middle: past the hair.
    static func clearance(_ m: FamilyMember) -> CGFloat { max(8.0, FamilyArt.halfWidth(m) + 1.0) }

    // MARK: Drawing

    /// A frame at `t`. `scenery` caches the house lit and dark, `sprites` the sleepers (the view passes its own; without
    /// them everything is painted straight in, the same picture).
    static func draw(t: Double, outfit: MugOutfit, headphones: Bool, in r: NSRect, scenery: CelebrationScenery? = nil,
                     sprites: FamilyMomentSprites? = nil, windowScale: CGFloat = 0) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let w = r.width
        let L = layout(width: w)
        typealias A = FamilyMomentArt
        CelebrationArt.scenery(scenery, "night.lit", in: r) { paintNight(L, lit: true, in: r) }
        for room in NightRoom.allCases {
            let d = darkness(room, t: t)
            guard d > 0.002 else { continue }
            g.saveGState()
            g.clip(to: L.lightRect(room))
            g.setAlpha(d)
            CelebrationArt.scenery(scenery, "night.dark", in: r) { paintNight(L, lit: false, in: r) }
            g.restoreGState()
        }
        drawOutside(L, t: t)
        drawLoulouDesk(L, t: t, outfit: outfit, headphones: headphones)

        let figs = figures(t: t, L)
        let scale = CelebrationScenery.scale(window: windowScale, context: g)
        // the sleepers first (Mama on the far side of the bed before Baba), then whoever is up
        let lyingOrder: [FamilyMember] = [.mama, .baba, .loulou, .ahmad, .yasso]
        for m in lyingOrder {
            guard let f = figs.first(where: { $0.member == m }), f.bed > 0 else { continue }
            let b = L.bed(m)
            let room = NightLayout.room(of: m)
            let d = darkness(room, t: t)
            let box = L.lightRect(room)
            do {
                // getting in: the standing figure rises and goes over as the lying one appears
                if f.bed < 1 {
                    let lift = 2.6 * sin(.pi * f.bed)
                    let sx = f.x + (b.feet.x - f.x) * 0.45 * f.bed
                    A.person(dark: d, alpha: 1 - f.bed, in: A.personBox(sx)) {
                        FamilyArt.draw(m, pose: .stand, feet: CGPoint(x: sx, y: A.floor - lift), t: f.poseT, facing: f.facing, outfit: .pajamas)
                    }
                }
                A.person(dark: d, alpha: f.bed, in: box) {
                    if let s = sprites?.sprite(m.rawValue + ".sleep", scale: scale, make: { px in
                        FamilyArt.sprite(m, pose: .sleep, t: 0, facing: b.facing, outfit: .pajamas, pixelScale: px)
                    }) {
                        s.draw(feet: b.feet)
                    } else {
                        FamilyArt.draw(m, pose: .sleep, feet: b.feet, t: 0, facing: b.facing, outfit: .pajamas)
                    }
                }
                if f.blanket > 0 { A.person(dark: d, in: box) { drawBlanket(m, b, t: t, pulled: f.blanket) } }
            }
        }
        for f in figs where f.bed <= 0 {
            let d = darkness(at: f.x, L, t: t)
            A.person(dark: d, in: A.personBox(f.x)) {
                if f.seated {
                    let kb = CGPoint(x: L.desk.minX + 8.0, y: L.desk.minY - 0.6)
                    let tap = CGFloat(sin(t * 23)) * 0.35, tap2 = CGFloat(sin(t * 19 + 1.3)) * 0.35
                    FamilyArt.draw(f.member, pose: .sit, feet: CGPoint(x: f.x, y: A.floor), t: f.poseT, facing: 1, outfit: .pajamas,
                                   seated: true, frontHand: CGPoint(x: kb.x + 1.2, y: kb.y + tap), backHand: CGPoint(x: kb.x - 1.6, y: kb.y + tap2))
                } else {
                    FamilyArt.draw(f.member, pose: f.pose, feet: CGPoint(x: f.x, y: A.floor), t: f.poseT, facing: f.facing,
                                   outfit: .pajamas, walking: f.walking, prop: f.pose == .pass ? FamilyProp.none : nil)
                }
            }
        }
        // the Zzz, once a room is dark
        for m in lyingOrder {
            let room = NightLayout.room(of: m)
            guard let off = lampOff[room], t > off + 0.35 else { continue }
            let b = L.bed(m)
            let hc = FamilyArt.headCenter(m, pose: .sleep, feet: b.feet, t: 0, facing: b.facing)
            FamilyArt.drawZzz(at: CGPoint(x: hc.x + b.facing * 2 - 2, y: hc.y - 12), t: t - off + Double(m.rawValue.count) * 0.4, scale: 0.85)
        }
        // the good nights
        for line in lines where t >= line.from && t < line.to {
            A.drawBubble(line.text, head: head(line, t: t, L), side: line.side, clear: clearance(line.member), width: w,
                         age: t - line.from, life: line.to - line.from)
        }
        // "Good night Loulou 🌙" over the dark salon
        let (cr, cf) = captionCard(width: w)
        A.caption(caption, font: cf, in: cr, rim: A.rgb(1.0, 0.88, 0.50), age: t - captionAt)
        if t > captionAt + 0.25 {
            for (i, x) in [cr.minX + 3, cr.maxX - 3].enumerated() {
                let a = (t + Double(i) * 0.6).truncatingRemainder(dividingBy: 1.2)
                MascotArt.drawSparkles(age: CGFloat(a), feet: CGPoint(x: x, y: cr.maxY + 3), scale: 0.5)
            }
        }
        CelebrationArt.fade(t: t, length: length, in: r, fadeIn: fadeIn, fadeOut: fadeOut)
    }

    static func layout(width w: CGFloat) -> NightLayout {
        if let m = layoutMemo, m.width == w { return m }
        let L = NightLayout(width: w)
        layoutMemo = L
        return L
    }
    private static var layoutMemo: NightLayout?

    static func captionCard(width w: CGFloat) -> (rect: NSRect, font: NSFont) {
        if let m = captionMemo, m.width == w { return m.card }
        let L = layout(width: w)
        let lane = NSRect(x: L.room(.salon).minX - 30, y: 0, width: L.room(.salon).width + 60, height: 30)
        let f = CelebrationArt.font(for: caption, room: lane.width - 14, size: 12.5)
        let c = (CelebrationArt.pill(caption, font: f, centredIn: lane), f)
        captionMemo = (w, c)
        return c
    }
    private static var captionMemo: (width: CGFloat, card: (rect: NSRect, font: NSFont))?

    static let duvets: [NightRoom: (NSColor, NSColor)] = [
        .parents: (FamilyMomentArt.rgb(0.70, 0.24, 0.32), FamilyMomentArt.rgb(0.48, 0.14, 0.22)),
        .loulou: (FamilyMomentArt.rgb(0.62, 0.52, 0.95), FamilyMomentArt.rgb(0.42, 0.34, 0.78)),
        .ahmad: (FamilyMomentArt.rgb(0.22, 0.46, 0.58), FamilyMomentArt.rgb(0.12, 0.30, 0.42)),
        .yasso: (FamilyMomentArt.rgb(1.0, 0.62, 0.58), FamilyMomentArt.rgb(0.84, 0.42, 0.44)),
    ]

    /// The blanket, pulled up from the feet.
    private static func drawBlanket(_ m: FamilyMember, _ b: (feet: CGPoint, facing: CGFloat), t: Double, pulled k: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let len = FamilyArt.lyingLength(m) + 4
        let clip = b.facing < 0 ? CGRect(x: b.feet.x + 3 - k * len, y: 0, width: k * len, height: 30)
                                : CGRect(x: b.feet.x - 3, y: 0, width: k * len, height: 30)
        let (c, s) = duvets[NightLayout.room(of: m)]!
        g.saveGState()
        g.clip(to: clip)
        FamilyArt.drawBlanket(over: m, feet: b.feet, t: t, facing: b.facing, color: c, shade: s)
        g.restoreGState()
    }

    /// The bits of Loulou's room that move: the laptop's screen while she works, the mug beside it (asleep once her
    /// light is out).
    private static func drawLoulouDesk(_ L: NightLayout, t: Double, outfit: MugOutfit, headphones: Bool) {
        typealias A = FamilyMomentArt
        let d = darkness(.loulou, t: t)
        let desk = L.desk
        let on = t < 10.05 ? 1 : max(0, 1 - CGFloat(t - 10.05) / 0.3)
        // the laptop: its lid up, the screen glowing on her face
        let lx = desk.minX + 9.5, top = desk.minY
        A.person(dark: d, in: CGRect(x: desk.minX - 4, y: top - 14, width: desk.width + 8, height: 15)) {
            let lid = NSBezierPath()
            lid.move(to: NSPoint(x: lx + 2.6, y: top - 0.4)); lid.line(to: NSPoint(x: lx + 4.6, y: top - 6.4))
            lid.lineWidth = 1.3; lid.lineCapStyle = .round
            A.rgb(0.70, 0.72, 0.78).setStroke(); lid.stroke()
            A.fill(NSRect(x: lx - 3.5, y: top - 0.8, width: 7.2, height: 0.8), A.rgb(0.78, 0.80, 0.86))
            if on > 0 {
                A.glow(at: CGPoint(x: lx + 2.6, y: top - 4), radius: 9, color: A.rgb(0.65, 0.80, 1.0), alpha: 0.35 * on)
                let scr = NSBezierPath()
                scr.move(to: NSPoint(x: lx + 2.2, y: top - 0.9)); scr.line(to: NSPoint(x: lx + 4.0, y: top - 6.0))
                scr.lineWidth = 0.6; A.rgb(0.75, 0.88, 1.0, on).setStroke(); scr.stroke()
            }
            var p = MascotPose()
            if t >= (lampOff[.loulou] ?? 99) {
                p.mood = .asleep
                p.zStep = Int(t / 0.7) % 4
            } else if t >= 10.05 {
                p.mood = .excited
                let u = CGFloat(((t - 10.05) / 0.5).truncatingRemainder(dividingBy: 1))
                p.wave = CGPoint(x: 1, y: sin(u * 2 * .pi))
            } else {
                p.mood = .happy
                p.look = -1
                p.blink = FamilyArt.blink(.loulou, t: t + 1.1)
            }
            MascotArt.draw(CelebrationArt.dressed(p, outfit: outfit, headphones: headphones, partyHat: false),
                           feet: CGPoint(x: desk.maxX - 4.5, y: top), height: 8.5)
        }
    }

    /// What lives outside: twinkling stars, fireflies, the cat on the garden wall, a shooting star at the end.
    private static func drawOutside(_ L: NightLayout, t: Double) {
        typealias A = FamilyMomentArt
        let w = L.width
        let left = NSRect(x: 0, y: 0, width: L.houseMinX - 6, height: 30), right = NSRect(x: L.houseMaxX + 6, y: 0, width: w - L.houseMaxX - 6, height: 30)
        for (i, side) in [left, right].enumerated() where side.width > 4 {
            A.twinkles(in: NSRect(x: side.minX, y: 1, width: side.width, height: 11), seed: 40 + i, count: max(2, Int(side.width / 14)), t: t)
            // fireflies over the garden
            let n = max(1, Int(side.width / 40))
            for j in 0..<n {
                let bx = side.minX + (CGFloat(j) + 0.5) / CGFloat(n) * side.width
                let x = bx + 6 * CGFloat(sin(t * 0.7 + Double(j) * 2.1 + Double(i)))
                let y = 22 + 2.5 * CGFloat(sin(t * 1.1 + Double(j) * 1.3))
                let a = CGFloat(0.5 + 0.5 * sin(t * 3.1 + Double(j) * 4.0))
                A.glow(at: CGPoint(x: x, y: y), radius: 2.6, color: A.rgb(0.85, 1.0, 0.45), alpha: 0.55 * a)
                A.rgb(0.95, 1.0, 0.65, 0.4 + 0.6 * a).setFill()
                NSBezierPath(ovalIn: NSRect(x: x - 0.45, y: y - 0.45, width: 0.9, height: 0.9)).fill()
            }
        }
        // the cat's eyes on the garden wall: open, a blink now and then, shut once Loulou's light is out
        if let cat = catSpot(L) {
            let shut = t > (lampOff[.loulou] ?? 99) + 0.6 || FamilyArt.blink(.mama, t: t * 0.8) > 0.4
            if shut {
                A.rgb(0.95, 0.85, 0.40, 0.8).setStroke()
                for dx in [-1.1, 1.1] as [CGFloat] {
                    let lid = NSBezierPath(); lid.move(to: NSPoint(x: cat.x + dx - 0.5, y: cat.y)); lid.line(to: NSPoint(x: cat.x + dx + 0.5, y: cat.y))
                    lid.lineWidth = 0.35; lid.stroke()
                }
            } else {
                A.rgb(1.0, 0.88, 0.30).setFill()
                for dx in [-1.1, 1.1] as [CGFloat] { NSBezierPath(ovalIn: NSRect(x: cat.x + dx - 0.45, y: cat.y - 0.4, width: 0.9, height: 0.8)).fill() }
            }
        }
        // a shooting star, for a wish
        let s0 = 12.7, s1 = 13.35
        if t > s0 && t < s1 {
            let k = CGFloat((t - s0) / (s1 - s0))
            let side = right.width >= left.width ? right : left
            let x0 = side.maxX - side.width * 0.15, y0: CGFloat = 2.5
            let span = min(60, side.width * 0.8)
            let head = CGPoint(x: x0 - span * k, y: y0 + 7 * k)
            let tail = CGPoint(x: head.x + 9, y: head.y - 1.1)
            let p = NSBezierPath(); p.move(to: tail); p.line(to: head)
            NSColor.white.withAlphaComponent(0.8 * sin(.pi * k)).setStroke(); p.lineWidth = 0.7; p.lineCapStyle = .round; p.stroke()
            NSColor.white.withAlphaComponent(sin(.pi * k)).setFill()
            NSBezierPath(ovalIn: NSRect(x: head.x - 0.6, y: head.y - 0.6, width: 1.2, height: 1.2)).fill()
        }
    }

    static func catSpot(_ L: NightLayout) -> CGPoint? {
        guard L.houseMinX >= 60 else { return nil }
        return CGPoint(x: (L.houseMinX * 0.62).rounded(), y: 20.2)
    }

    // MARK: The house (painted twice: lit and dark)

    /// The whole scene that never moves, with every lamp on (`lit`) or off (moonlight through the windows).
    static func paintNight(_ L: NightLayout, lit: Bool, in r: NSRect) {
        let P = Painter(lit: lit)
        if lit { paintOutsideScenery(L, in: r) }
        paintRoof(L)
        for room in NightRoom.allCases { paintRoom(room, L, P) }
        // the walls between the rooms: plaster with a wooden door frame
        for i in 0..<(NightRoom.allCases.count - 1) {
            let a = L.rooms[i], b = L.rooms[i + 1]
            let wr = NSRect(x: a.maxX, y: NightLayout.ceiling - 0.7, width: b.minX - a.maxX, height: 30 - NightLayout.ceiling + 0.7)
            FamilyMomentArt.fill(wr, P.c(0.88, 0.82, 0.74))
            FamilyMomentArt.fill(NSRect(x: wr.minX, y: wr.minY, width: 0.6, height: wr.height), P.c(0.56, 0.36, 0.22))
            FamilyMomentArt.fill(NSRect(x: wr.maxX - 0.6, y: wr.minY, width: 0.6, height: wr.height), P.c(0.56, 0.36, 0.22))
        }
        paintExteriorWalls(L)
    }

    /// Colours for the lit or the dark picture.
    struct Painter {
        let lit: Bool
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
            lit ? FamilyMomentArt.rgb(r, g, b, a) : Self.moonlit(r, g, b, a)
        }
        func c(_ x: NSColor) -> NSColor {
            guard !lit, let s = x.usingColorSpace(.sRGB) else { return x }
            return Self.moonlit(s.redComponent, s.greenComponent, s.blueComponent, s.alphaComponent)
        }
        /// A colour by moonlight: dark, and blue.
        static func moonlit(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> NSColor {
            FamilyMomentArt.rgb(r * 0.24 + 0.03, g * 0.28 + 0.04, b * 0.46 + 0.11, a)
        }
    }

    private static func paintRoof(_ L: NightLayout) {
        typealias A = FamilyMomentArt
        let x0 = L.houseMinX - 5, x1 = L.houseMaxX + 5
        let roof = NSBezierPath()
        roof.move(to: NSPoint(x: x0, y: 0)); roof.line(to: NSPoint(x: x1, y: 0)); roof.line(to: NSPoint(x: x1, y: 1.4))
        var x = x1
        while x > x0 {
            roof.curve(to: NSPoint(x: max(x0, x - 2.6), y: 1.4), controlPoint1: NSPoint(x: x - 0.4, y: 2.5), controlPoint2: NSPoint(x: x - 2.2, y: 2.5))
            x -= 2.6
        }
        roof.close()
        A.fill(roof, A.rgb(0.62, 0.20, 0.13), stroke: A.rgb(0.34, 0.10, 0.07), line: 0.35)
        A.fill(NSRect(x: x0, y: 0, width: x1 - x0, height: 0.5), A.rgb(0.78, 0.32, 0.20))
    }

    private static func paintExteriorWalls(_ L: NightLayout) {
        typealias A = FamilyMomentArt
        for x0 in [L.houseMinX, L.houseMaxX - NightLayout.ext] {
            let r = NSRect(x: x0, y: 1.4, width: NightLayout.ext, height: 28.6)
            A.gradient([(1.4, A.rgb(0.62, 0.52, 0.42)), (30, A.rgb(0.42, 0.34, 0.28))], in: r)
            let joints = NSBezierPath()
            var y: CGFloat = 4.4
            var i = 0
            while y < 30 {
                joints.appendRect(NSRect(x: x0, y: y, width: NightLayout.ext, height: 0.3))
                joints.appendRect(NSRect(x: x0 + (i % 2 == 0 ? 1.6 : 3.0), y: y - 3.0, width: 0.3, height: 3.0))
                y += 3.1; i += 1
            }
            A.rgb(0.30, 0.24, 0.20, 0.6).setFill(); joints.fill()
        }
    }

    /// A room: its wall (each room its own colour and print), the ceiling, the floorboards, and its furniture.
    private static func paintRoom(_ room: NightRoom, _ L: NightLayout, _ P: Painter) {
        typealias A = FamilyMomentArt
        let r = L.room(room)
        let wallC: NSColor
        switch room {
        case .parents: wallC = A.rgb(0.94, 0.84, 0.70)
        case .loulou:  wallC = A.rgb(0.86, 0.80, 0.95)
        case .salon:   wallC = A.rgb(0.97, 0.88, 0.72)
        case .ahmad:   wallC = A.rgb(0.76, 0.84, 0.74)
        case .yasso:   wallC = A.rgb(0.99, 0.82, 0.78)
        }
        let wall = NSRect(x: r.minX, y: NightLayout.ceiling, width: r.width, height: NightLayout.floorTop - NightLayout.ceiling)
        A.fill(wall, P.c(wallC))
        // the print: damask dots for the parents, little hearts for Loulou, stripes for Ahmad, dots for Yasso,
        // the salon's arches
        let print = NSBezierPath()
        switch room {
        case .parents, .yasso:
            var y: CGFloat = 4.5, row = 0
            while y < 27 {
                var x = r.minX + (row % 2 == 0 ? 3 : 6.5)
                while x < r.maxX - 1 { print.appendOval(in: NSRect(x: x - 0.4, y: y - 0.4, width: 0.8, height: 0.8)); x += 7 }
                y += 3.6; row += 1
            }
        case .ahmad:
            var x = r.minX + 2
            while x < r.maxX { print.appendRect(NSRect(x: x, y: wall.minY, width: 1.2, height: wall.height)); x += 4.5 }
        case .loulou:
            var y: CGFloat = 5, row = 0
            while y < 27 {
                var x = r.minX + (row % 2 == 0 ? 4 : 8)
                while x < r.maxX - 1 {
                    print.appendOval(in: NSRect(x: x - 0.6, y: y - 0.5, width: 0.7, height: 0.7))
                    print.appendOval(in: NSRect(x: x - 0.1, y: y - 0.5, width: 0.7, height: 0.7))
                    let v = NSBezierPath(); v.move(to: NSPoint(x: x - 0.6, y: y - 0.1)); v.line(to: NSPoint(x: x + 0.6, y: y - 0.1)); v.line(to: NSPoint(x: x, y: y + 0.7)); v.close()
                    print.append(v)
                    x += 8
                }
                y += 4.4; row += 1
            }
        case .salon:
            var x = r.minX + 2
            while x < r.maxX - 4 {
                let a = NSBezierPath()
                a.appendArc(withCenter: NSPoint(x: x + 3, y: 8.5), radius: 3, startAngle: 180, endAngle: 360, clockwise: false)
                a.lineWidth = 0.35
                print.append(a)
                x += 8
            }
        }
        let printC = FamilyMomentArt.mix(wallC, room == .loulou ? A.rgb(0.95, 0.55, 0.75) : A.rgb(0.55, 0.40, 0.30), room == .ahmad ? 0.10 : 0.22)
        if room == .salon { P.c(printC).setStroke(); print.lineWidth = 0.35; print.stroke() } else { P.c(printC).setFill(); print.fill() }
        // ceiling, cornice, baseboard, floorboards
        A.fill(NSRect(x: r.minX, y: 1.4, width: r.width, height: NightLayout.ceiling - 1.4), P.c(0.97, 0.95, 0.90))
        A.fill(NSRect(x: r.minX, y: NightLayout.ceiling, width: r.width, height: 0.5), P.c(0.84, 0.78, 0.70))
        A.fill(NSRect(x: r.minX, y: NightLayout.floorTop - 1.0, width: r.width, height: 1.0), P.c(0.98, 0.95, 0.90))
        A.fill(NSRect(x: r.minX, y: NightLayout.floorTop, width: r.width, height: 30 - NightLayout.floorTop), P.c(0.58, 0.38, 0.24))
        let boards = NSBezierPath()
        var bx = r.minX + 3
        while bx < r.maxX { boards.appendRect(NSRect(x: bx, y: NightLayout.floorTop, width: 0.3, height: 1.1)); bx += 9 }
        P.c(0.40, 0.24, 0.14).setFill(); boards.fill()

        switch room {
        case .parents: paintParents(L, P)
        case .loulou:  paintLoulou(L, P)
        case .salon:   paintSalon(L, P)
        case .ahmad:   paintAhmad(L, P)
        case .yasso:   paintYasso(L, P)
        }
    }

    /// A window on the back wall: the night sky with its stars (the same lit or not), curtains, moonlight when dark.
    private static func paintWindow(_ wr: NSRect, _ P: Painter, curtain: NSColor, seed: Int, moon: Bool = false) {
        typealias A = FamilyMomentArt
        A.fill(wr.insetBy(dx: -0.9, dy: -0.9), P.c(0.97, 0.95, 0.90))
        A.gradient([(wr.minY, A.rgb(0.04, 0.05, 0.16)), (wr.maxY, A.rgb(0.12, 0.12, 0.32))], in: wr)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: wr).addClip()
        A.fixedStars(in: wr.insetBy(dx: 0.6, dy: 0.6), seed: seed, every: 3.4, bright: 0.9)
        if moon { A.moon(at: CGPoint(x: wr.maxX - 3.5, y: wr.minY + 3.4), radius: 2.0, phase: 0.18) }
        // a far ridge
        A.ridge(from: wr.minX, to: wr.maxX, top: wr.maxY - 3.0, bottom: wr.maxY, seed: seed, color: A.rgb(0.10, 0.08, 0.22), villages: 0.6, amp: 1.0)
        NSGraphicsContext.restoreGraphicsState()
        A.fill(NSRect(x: wr.midX - 0.3, y: wr.minY, width: 0.6, height: wr.height), P.c(0.97, 0.95, 0.90))
        A.fill(NSRect(x: wr.minX, y: wr.midY - 0.3, width: wr.width, height: 0.6), P.c(0.97, 0.95, 0.90))
        A.fill(NSRect(x: wr.minX - 1.8, y: wr.maxY + 0.6, width: wr.width + 3.6, height: 0.9), P.c(0.96, 0.92, 0.84))
        // curtains tied back
        for s in [CGFloat(-1), 1] {
            let cx = s < 0 ? wr.minX - 0.6 : wr.maxX + 0.6
            let c = NSBezierPath()
            c.move(to: NSPoint(x: cx - s * 0.2, y: wr.minY - 1.6))
            c.line(to: NSPoint(x: cx + s * 2.6, y: wr.minY - 1.6))
            c.curve(to: NSPoint(x: cx + s * 1.6, y: wr.maxY + 2.2), controlPoint1: NSPoint(x: cx + s * 0.6, y: wr.midY), controlPoint2: NSPoint(x: cx + s * 2.4, y: wr.maxY))
            c.line(to: NSPoint(x: cx - s * 0.6, y: wr.maxY + 2.2))
            c.close()
            A.fill(c, P.c(curtain), stroke: P.c(FamilyMomentArt.mix(curtain, .black, 0.35)), line: 0.3)
        }
        A.fill(NSRect(x: wr.minX - 2.2, y: wr.minY - 2.0, width: wr.width + 4.4, height: 0.6), P.c(0.55, 0.40, 0.26))
        if !P.lit {
            // moonlight falling in across the room
            let beam = NSBezierPath()
            beam.move(to: NSPoint(x: wr.minX, y: wr.maxY)); beam.line(to: NSPoint(x: wr.maxX, y: wr.maxY))
            beam.line(to: NSPoint(x: wr.maxX + 9, y: NightLayout.floorTop + 1)); beam.line(to: NSPoint(x: wr.minX + 9, y: NightLayout.floorTop + 1)); beam.close()
            A.rgb(0.62, 0.70, 1.0, 0.11).setFill(); beam.fill()
        }
    }

    /// A lamp: lit (a warm shade and its glow) or off.
    private static func paintLamp(shade c: CGPoint, width sw: CGFloat, height sh: CGFloat, _ P: Painter, color: NSColor) {
        typealias A = FamilyMomentArt
        if P.lit { A.glow(at: CGPoint(x: c.x, y: c.y + 1), radius: 24, color: A.rgb(1.0, 0.80, 0.45), alpha: 0.40) }
        let shade = NSBezierPath()
        shade.move(to: NSPoint(x: c.x - sw * 0.32, y: c.y - sh / 2)); shade.line(to: NSPoint(x: c.x + sw * 0.32, y: c.y - sh / 2))
        shade.line(to: NSPoint(x: c.x + sw / 2, y: c.y + sh / 2)); shade.line(to: NSPoint(x: c.x - sw / 2, y: c.y + sh / 2)); shade.close()
        A.fill(shade, P.lit ? FamilyMomentArt.mix(color, .white, 0.45) : P.c(color), stroke: P.c(FamilyMomentArt.mix(color, .black, 0.4)), line: 0.35)
        if P.lit {
            A.rgb(1.0, 0.95, 0.75).setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - 1.0, y: c.y + sh / 2 - 0.4, width: 2.0, height: 1.0)).fill()
        }
    }

    /// A bed (single, or the parents' double with a taller headboard), its pillows, and the nightstand with its lamp at
    /// the head end.
    private static func paintBed(_ room: NightRoom, _ L: NightLayout, _ P: Painter, wood: NSColor, lampColor: NSColor) {
        typealias A = FamilyMomentArt
        let f = L.bedFacing(room), x = L.bedSoles(room), m = NightLayout.mattress
        let double = room == .parents
        let headEnd = x + f * 31, foot = x - f * (double ? NightLayout.farSide + 3.2 : 3.2)
        let x0 = min(headEnd, foot), x1 = max(headEnd, foot)
        // nightstand and lamp beyond the headboard
        let ns = f < 0 ? NSRect(x: headEnd - 10.5, y: NightLayout.floorTop - 7.6, width: 8, height: 7.6)
                       : NSRect(x: headEnd + 2.5, y: NightLayout.floorTop - 7.6, width: 8, height: 7.6)
        A.fill(NSBezierPath(rect: ns), P.c(wood), stroke: P.c(FamilyMomentArt.mix(wood, .black, 0.4)), line: 0.35)
        A.fill(NSRect(x: ns.minX + 1, y: ns.minY + 2.6, width: ns.width - 2, height: 0.35), P.c(FamilyMomentArt.mix(wood, .black, 0.35)))
        A.fill(NSRect(x: ns.midX - 0.5, y: ns.minY + 3.6, width: 1.0, height: 0.7), P.c(0.95, 0.80, 0.40))
        A.fill(NSRect(x: ns.midX - 0.35, y: ns.minY - 3.2, width: 0.7, height: 3.2), P.c(0.85, 0.70, 0.35))
        A.fill(A.oval(CGPoint(x: ns.midX, y: ns.minY - 0.3), 1.6, 0.5), P.c(0.85, 0.70, 0.35))
        paintLamp(shade: CGPoint(x: ns.midX, y: ns.minY - 5.2), width: 6.4, height: 4.2, P, color: lampColor)
        // headboard, frame, legs, mattress, footboard
        let hbTop: CGFloat = double ? 13.4 : 16.0
        let hb = NSRect(x: f < 0 ? headEnd - 2.2 : headEnd, y: hbTop, width: 2.2, height: NightLayout.floorTop - hbTop)
        let head = NSBezierPath(roundedRect: hb, xRadius: 1.1, yRadius: 1.1)
        A.fill(head, P.c(wood), stroke: P.c(FamilyMomentArt.mix(wood, .black, 0.45)), line: 0.4)
        A.fill(NSRect(x: x0, y: m + 1.5, width: x1 - x0, height: 1.6), P.c(wood))
        A.fill(NSRect(x: x0, y: m + 2.8, width: x1 - x0, height: 0.35), P.c(FamilyMomentArt.mix(wood, .black, 0.4)))
        for lx in [x0 + 1, x1 - 2.2] { A.fill(NSRect(x: lx, y: m + 3.1, width: 1.2, height: NightLayout.floorTop - m - 3.1), P.c(FamilyMomentArt.mix(wood, .black, 0.25))) }
        A.fill(NSBezierPath(roundedRect: NSRect(x: x0 + (f < 0 ? 0 : 0.3), y: m, width: x1 - x0 - 0.3, height: 1.7), xRadius: 0.7, yRadius: 0.7), P.c(0.97, 0.96, 0.98), stroke: P.c(0.75, 0.75, 0.85), line: 0.3)
        let fb = NSRect(x: f < 0 ? foot : foot - 1.8, y: m - 1.8, width: 1.8, height: NightLayout.floorTop - m + 1.8)
        A.fill(NSBezierPath(roundedRect: fb, xRadius: 0.8, yRadius: 0.8), P.c(wood), stroke: P.c(FamilyMomentArt.mix(wood, .black, 0.45)), line: 0.35)
        // pillows at the head end (the double bed has two: Mama's on the far side, further along)
        func pillow(_ cx: CGFloat, _ y: CGFloat) {
            A.fill(NSBezierPath(roundedRect: NSRect(x: cx - 4.5, y: y, width: 9.0, height: 3.3), xRadius: 1.5, yRadius: 1.5), P.c(1, 1, 1), stroke: P.c(0.78, 0.80, 0.90), line: 0.3)
        }
        if double { pillow(x + f * 25.9 - f * NightLayout.farSide, m - NightLayout.farRise - 3.2) }
        pillow(x + f * 25.9, m - 3.2)
    }

    private static func paintParents(_ L: NightLayout, _ P: Painter) {
        typealias A = FamilyMomentArt
        let r = L.room(.parents)
        let wood = A.rgb(0.50, 0.30, 0.18)
        let x = L.bedSoles(.parents)
        paintWindow(NSRect(x: x - 21, y: 5.0, width: 11, height: 8), P, curtain: A.rgb(0.80, 0.30, 0.36), seed: 61)
        // their wedding photo over the bed, in a gold frame
        let ph = NSRect(x: x - 36, y: 5.2, width: 7.6, height: 6.4)
        A.fill(ph.insetBy(dx: -0.8, dy: -0.8), P.c(0.86, 0.68, 0.30))
        A.fill(ph, P.c(0.88, 0.84, 0.78))
        A.fill(A.oval(CGPoint(x: ph.midX - 1.4, y: ph.midY - 0.8), 0.9, 0.9), P.c(0.30, 0.20, 0.15))
        A.fill(A.oval(CGPoint(x: ph.midX + 1.4, y: ph.midY - 0.9), 0.9, 0.9), P.c(0.25, 0.16, 0.12))
        A.fill(NSRect(x: ph.midX - 2.4, y: ph.midY + 0.2, width: 2.0, height: 2.6), P.c(0.20, 0.20, 0.25))
        let dress = NSBezierPath(); dress.move(to: NSPoint(x: ph.midX + 1.4, y: ph.midY)); dress.line(to: NSPoint(x: ph.midX + 3.0, y: ph.maxY - 0.2)); dress.line(to: NSPoint(x: ph.midX - 0.2, y: ph.maxY - 0.2)); dress.close()
        A.fill(dress, P.c(1, 1, 1))
        paintBed(.parents, L, P, wood: wood, lampColor: A.rgb(0.95, 0.80, 0.55))
        // the wardrobe by the door
        let wx1 = r.maxX - 2, wx0 = max(x + 22, wx1 - 16)
        if wx1 - wx0 > 8 {
            let wr = NSRect(x: wx0, y: 5.4, width: wx1 - wx0, height: NightLayout.floorTop - 5.4)
            A.fill(NSBezierPath(rect: wr), P.c(wood), stroke: P.c(FamilyMomentArt.mix(wood, .black, 0.45)), line: 0.45)
            A.fill(NSRect(x: wr.midX - 0.2, y: wr.minY + 1, width: 0.4, height: wr.height - 2), P.c(FamilyMomentArt.mix(wood, .black, 0.45)))
            for s in [CGFloat(-1), 1] {
                A.fill(NSBezierPath(rect: NSRect(x: wr.midX + s * (wr.width / 4) - wr.width / 8 - 0.2, y: wr.minY + 2.4, width: wr.width / 4, height: 9)), P.c(FamilyMomentArt.mix(wood, .white, 0.12)), stroke: P.c(FamilyMomentArt.mix(wood, .black, 0.35)), line: 0.3)
                A.fill(A.oval(CGPoint(x: wr.midX + s * 1.0, y: wr.minY + 13), 0.45, 0.45), P.c(0.95, 0.80, 0.40))
            }
            A.fill(NSRect(x: wr.minX - 0.8, y: wr.minY - 0.8, width: wr.width + 1.6, height: 0.9), P.c(FamilyMomentArt.mix(wood, .black, 0.2)))
        }
    }

    private static func paintLoulou(_ L: NightLayout, _ P: Painter) {
        typealias A = FamilyMomentArt
        let x = L.bedSoles(.loulou)
        let wood = A.rgb(0.92, 0.88, 0.84)
        paintWindow(NSRect(x: x - 22, y: 4.6, width: 11, height: 8), P, curtain: A.rgb(0.70, 0.60, 0.92), seed: 71)
        // a string of polaroids over the bed
        let s = NSBezierPath(); s.move(to: NSPoint(x: x - 34, y: 4.2)); s.curve(to: NSPoint(x: x - 24, y: 4.2), controlPoint1: NSPoint(x: x - 31, y: 6), controlPoint2: NSPoint(x: x - 27, y: 6))
        P.c(0.55, 0.45, 0.40).setStroke(); s.lineWidth = 0.25; s.stroke()
        for (i, px) in [x - 32.6, x - 29.2, x - 25.8].enumerated() {
            A.fill(NSRect(x: px - 1.2, y: 5.2, width: 2.4, height: 2.8), P.c(1, 1, 1))
            A.fill(NSRect(x: px - 0.9, y: 5.5, width: 1.8, height: 1.7), P.c([A.rgb(0.55, 0.75, 0.95), A.rgb(0.98, 0.70, 0.55), A.rgb(0.60, 0.85, 0.60)][i]))
        }
        paintBed(.loulou, L, P, wood: wood, lampColor: A.rgb(0.80, 0.70, 1.0))
        // her desk: med books, the laptop and the mug are drawn live
        let d = L.desk
        A.fill(NSRect(x: d.minX, y: d.minY, width: d.width, height: 1.0), P.c(0.95, 0.92, 0.88))
        A.fill(NSRect(x: d.minX, y: d.minY + 1.0, width: d.width, height: 0.4), P.c(0.70, 0.66, 0.62))
        A.fill(NSRect(x: d.maxX - 1.6, y: d.minY + 1.4, width: 1.2, height: d.height - 1.4), P.c(0.85, 0.82, 0.78))
        A.fill(NSBezierPath(rect: NSRect(x: d.maxX - 9, y: d.minY + 1.4, width: 7.4, height: 4.0)), P.c(0.90, 0.87, 0.83), stroke: P.c(0.70, 0.66, 0.62), line: 0.3)
        // her med books on a shelf over the desk
        let shelf = NSRect(x: d.minX + 11, y: 15.0, width: min(10, d.maxX - d.minX - 13), height: 0.8)
        A.fill(shelf, P.c(0.80, 0.74, 0.70))
        let colors = [A.rgb(0.80, 0.20, 0.28), A.rgb(0.20, 0.50, 0.75), A.rgb(0.95, 0.75, 0.25), A.rgb(0.30, 0.65, 0.45), A.rgb(0.55, 0.35, 0.70)]
        var bx = shelf.minX + 0.6
        for (i, c) in colors.enumerated() where bx < shelf.maxX - 1.6 {
            let bh: CGFloat = 4.2 + CGFloat(i % 3) * 0.5, bw: CGFloat = 1.6 + CGFloat(i % 2) * 0.4
            A.fill(NSRect(x: bx, y: shelf.minY - bh, width: bw, height: bh), P.c(c))
            A.fill(NSRect(x: bx, y: shelf.minY - bh + 0.8, width: bw, height: 0.3), P.c(1, 1, 1, 0.7))
            bx += bw + 0.3
        }
        // her chair
        let seat = A.floor - FamilyArt.seatHeight
        let cx = L.deskSeat
        A.fill(NSRect(x: cx - 5, y: seat, width: 10, height: 1.1), P.c(0.65, 0.55, 0.85))
        A.fill(NSRect(x: cx - 5.4, y: seat - 6.5, width: 1.3, height: 7.6), P.c(0.65, 0.55, 0.85))
        A.fill(NSRect(x: cx - 0.4, y: seat + 1.1, width: 0.8, height: A.floor - seat - 1.4), P.c(0.45, 0.45, 0.50))
        A.fill(NSRect(x: cx - 3, y: A.floor - 0.7, width: 6, height: 0.6), P.c(0.45, 0.45, 0.50))
        // the anatomy poster: a heart, and her white coat with the stethoscope on its hook
        let po = NSRect(x: d.minX + 2, y: 4.4, width: 8, height: 9.2)
        A.fill(po, P.c(0.98, 0.96, 0.90))
        A.fill(NSRect(x: po.minX, y: po.minY, width: po.width, height: 0.5), P.c(0.85, 0.30, 0.35))
        let heart = NSBezierPath()
        let hc = CGPoint(x: po.midX, y: po.midY + 0.6)
        heart.move(to: NSPoint(x: hc.x, y: hc.y + 2.8))
        heart.curve(to: NSPoint(x: hc.x - 2.4, y: hc.y - 1.0), controlPoint1: NSPoint(x: hc.x - 1.2, y: hc.y + 2.0), controlPoint2: NSPoint(x: hc.x - 2.6, y: hc.y + 0.6))
        heart.curve(to: NSPoint(x: hc.x, y: hc.y - 1.4), controlPoint1: NSPoint(x: hc.x - 2.2, y: hc.y - 2.6), controlPoint2: NSPoint(x: hc.x - 0.6, y: hc.y - 2.2))
        heart.curve(to: NSPoint(x: hc.x + 2.4, y: hc.y - 0.6), controlPoint1: NSPoint(x: hc.x + 0.6, y: hc.y - 2.4), controlPoint2: NSPoint(x: hc.x + 2.4, y: hc.y - 2.2))
        heart.curve(to: NSPoint(x: hc.x, y: hc.y + 2.8), controlPoint1: NSPoint(x: hc.x + 2.4, y: hc.y + 0.8), controlPoint2: NSPoint(x: hc.x + 1.2, y: hc.y + 2.0))
        A.fill(heart, P.c(0.88, 0.26, 0.32), stroke: P.c(0.55, 0.12, 0.18), line: 0.3)
        A.fill(NSRect(x: hc.x - 0.9, y: hc.y - 3.2, width: 0.7, height: 1.8), P.c(0.30, 0.45, 0.85))
        A.fill(NSRect(x: hc.x + 0.4, y: hc.y - 3.0, width: 0.7, height: 1.6), P.c(0.85, 0.25, 0.30))
        let hookX = L.room(.loulou).maxX - 3.2
        if hookX - d.maxX > -2 {
            A.fill(A.oval(CGPoint(x: hookX, y: 4.6), 0.5, 0.5), P.c(0.70, 0.60, 0.40))
            let coat = NSBezierPath()
            coat.move(to: NSPoint(x: hookX - 1.4, y: 5.0)); coat.line(to: NSPoint(x: hookX + 1.4, y: 5.0))
            coat.line(to: NSPoint(x: hookX + 2.0, y: 15.5)); coat.line(to: NSPoint(x: hookX - 2.0, y: 15.5)); coat.close()
            A.fill(coat, P.c(1, 1, 1), stroke: P.c(0.75, 0.78, 0.90), line: 0.35)
            let st = NSBezierPath()
            st.move(to: NSPoint(x: hookX - 1.2, y: 5.4)); st.curve(to: NSPoint(x: hookX + 0.4, y: 11.5), controlPoint1: NSPoint(x: hookX - 2.0, y: 9), controlPoint2: NSPoint(x: hookX - 0.6, y: 11.2))
            P.c(0.85, 0.20, 0.45).setStroke(); st.lineWidth = 0.55; st.stroke()
            A.fill(A.oval(CGPoint(x: hookX + 0.6, y: 11.8), 0.9, 0.9), P.c(0.75, 0.78, 0.85))
        }
    }

    private static func paintSalon(_ L: NightLayout, _ P: Painter) {
        typealias A = FamilyMomentArt
        let r = L.room(.salon), sc = L.sc
        // the triple-arched window with the moon in it, velvet curtains
        let aw: CGFloat = 9.6, gap: CGFloat = 1.6, top: CGFloat = 4.6, bottom: CGFloat = 15.2
        let total = 3 * aw + 2 * gap
        A.fill(NSRect(x: sc - total / 2 - 1.4, y: top - 1.2, width: total + 2.8, height: bottom - top + 2.4), P.c(0.95, 0.90, 0.80))
        for i in 0..<3 {
            let ax = sc - total / 2 + CGFloat(i) * (aw + gap)
            let a = NSBezierPath()
            a.move(to: NSPoint(x: ax, y: bottom)); a.line(to: NSPoint(x: ax, y: top + aw / 2))
            a.appendArc(withCenter: NSPoint(x: ax + aw / 2, y: top + aw / 2), radius: aw / 2, startAngle: 180, endAngle: 360, clockwise: false)
            a.line(to: NSPoint(x: ax + aw, y: bottom)); a.close()
            NSGraphicsContext.saveGraphicsState(); a.addClip()
            A.gradient([(top, A.rgb(0.04, 0.05, 0.16)), (bottom, A.rgb(0.14, 0.13, 0.34))], in: a.bounds)
            A.fixedStars(in: a.bounds, seed: 80 + i, every: 3.0, bright: 0.9)
            if i == 1 { A.moon(at: CGPoint(x: ax + aw / 2 + 1, y: top + 4.2), radius: 2.4, phase: 0.18) }
            A.ridge(from: ax, to: ax + aw, top: bottom - 3.4, bottom: bottom, seed: 9 + i, color: A.rgb(0.10, 0.08, 0.22), villages: 0.8, amp: 1.0)
            NSGraphicsContext.restoreGraphicsState()
            P.c(0.92, 0.86, 0.76).setStroke(); a.lineWidth = 0.6; a.stroke()
        }
        A.fill(NSRect(x: sc - total / 2 - 2.2, y: bottom, width: total + 4.4, height: 1.0), P.c(0.98, 0.94, 0.86))
        for s in [CGFloat(-1), 1] {
            let cx = sc + s * (total / 2 + 2.0)
            let c = NSBezierPath()
            c.move(to: NSPoint(x: cx - s * 1.2, y: 2.8)); c.line(to: NSPoint(x: cx + s * 3.4, y: 2.8))
            c.curve(to: NSPoint(x: cx + s * 2.4, y: 19), controlPoint1: NSPoint(x: cx + s * 1.0, y: 10), controlPoint2: NSPoint(x: cx + s * 3.6, y: 15))
            c.line(to: NSPoint(x: cx - s * 1.0, y: 19)); c.close()
            A.fill(c, P.c(0.62, 0.12, 0.18), stroke: P.c(0.36, 0.05, 0.10), line: 0.35)
            A.fill(NSRect(x: cx - 0.6, y: 11.5, width: 2.0, height: 0.8), P.c(0.95, 0.78, 0.35))
        }
        A.fill(NSRect(x: sc - total / 2 - 6, y: 2.6, width: total + 12, height: 0.7), P.c(0.70, 0.52, 0.28))
        // the sofa under the window: burgundy, gold trim, cushions
        let sx0 = sc - 33, sx1 = sc + 33
        A.fill(NSBezierPath(roundedRect: NSRect(x: sx0, y: 17.2, width: sx1 - sx0, height: 6.6), xRadius: 2, yRadius: 2), P.c(0.56, 0.14, 0.20), stroke: P.c(0.32, 0.06, 0.10), line: 0.45)
        for (i, cx) in stride(from: sx0 + 8, to: sx1 - 4, by: 12.5).enumerated() {
            let c = [A.rgb(0.95, 0.78, 0.35), A.rgb(0.30, 0.55, 0.55), A.rgb(0.95, 0.60, 0.40), A.rgb(0.85, 0.85, 0.75), A.rgb(0.30, 0.55, 0.55)][i % 5]
            A.fill(NSBezierPath(roundedRect: NSRect(x: cx - 3.4, y: 17.8, width: 6.8, height: 4.6), xRadius: 1.4, yRadius: 1.4), P.c(c), stroke: P.c(FamilyMomentArt.mix(c, .black, 0.4)), line: 0.3)
        }
        A.fill(NSBezierPath(roundedRect: NSRect(x: sx0 - 1.8, y: 21.4, width: sx1 - sx0 + 3.6, height: 4.2), xRadius: 1.4, yRadius: 1.4), P.c(0.62, 0.16, 0.22), stroke: P.c(0.32, 0.06, 0.10), line: 0.45)
        A.fill(NSRect(x: sx0 - 1.8, y: 23.4, width: sx1 - sx0 + 3.6, height: 0.4), P.c(0.95, 0.78, 0.35))
        for lx in [sx0 - 0.6, sx1 - 0.6] { A.fill(NSRect(x: lx, y: 25.6, width: 1.2, height: NightLayout.floorTop - 25.6), P.c(0.35, 0.20, 0.10)) }
        // a cedar painting and the clock (a little after 11)
        let pr = NSRect(x: r.minX + 18, y: 5.2, width: 9, height: 7)
        A.fill(pr.insetBy(dx: -0.8, dy: -0.8), P.c(0.80, 0.62, 0.28))
        A.fill(pr, P.c(0.96, 0.95, 0.92))
        let cedar = NSBezierPath()
        for (k, yy) in ([7.0, 8.6, 10.2] as [CGFloat]).enumerated() {
            let half: CGFloat = 1.6 + CGFloat(k) * 0.9
            cedar.move(to: NSPoint(x: pr.midX - half, y: pr.minY + yy - 5.2 + 1.6)); cedar.line(to: NSPoint(x: pr.midX + half, y: pr.minY + yy - 5.2 + 1.6)); cedar.line(to: NSPoint(x: pr.midX, y: pr.minY + yy - 5.2 - 0.6)); cedar.close()
        }
        A.fill(cedar, P.c(0.10, 0.55, 0.30))
        A.fill(NSRect(x: pr.midX - 0.3, y: pr.maxY - 1.6, width: 0.6, height: 1.2), P.c(0.40, 0.25, 0.15))
        let ck = CGPoint(x: r.maxX - 20, y: 8.4)
        A.fill(A.oval(ck, 3.0, 3.0), P.c(0.98, 0.96, 0.90), stroke: P.c(0.55, 0.40, 0.22), line: 0.6)
        let hands = NSBezierPath()
        hands.move(to: ck); hands.line(to: NSPoint(x: ck.x - 0.9, y: ck.y - 1.6))
        hands.move(to: ck); hands.line(to: NSPoint(x: ck.x + 0.3, y: ck.y - 2.4))
        P.c(0.20, 0.15, 0.15).setStroke(); hands.lineWidth = 0.4; hands.lineCapStyle = .round; hands.stroke()
        // a sideboard with the brass coffee tray and a vase of flowers
        let sb = NSRect(x: r.maxX - 22, y: NightLayout.floorTop - 7.8, width: 15, height: 7.8)
        A.fill(NSBezierPath(rect: sb), P.c(0.45, 0.26, 0.14), stroke: P.c(0.26, 0.14, 0.07), line: 0.4)
        A.fill(NSRect(x: sb.minX + 1, y: sb.minY + 2, width: sb.width - 2, height: 0.35), P.c(0.30, 0.17, 0.08))
        if P.lit { FamilyArt.drawProp(.tray, at: CGPoint(x: sb.minX + 5, y: sb.minY - 1.0)) }
        else { tinted { FamilyArt.drawProp(.tray, at: CGPoint(x: sb.minX + 5, y: sb.minY - 1.0)) } }
        let vase = NSBezierPath(roundedRect: NSRect(x: sb.maxX - 4.4, y: sb.minY - 3.6, width: 2.6, height: 3.6), xRadius: 1, yRadius: 1)
        A.fill(vase, P.c(0.25, 0.45, 0.75), stroke: P.c(0.12, 0.25, 0.45), line: 0.3)
        for (j, c) in [A.rgb(1, 0.85, 0.30), A.rgb(1, 0.45, 0.55), A.rgb(1, 1, 1)].enumerated() {
            A.fill(A.oval(CGPoint(x: sb.maxX - 4.8 + CGFloat(j) * 1.6, y: sb.minY - 5.0 - CGFloat(j % 2) * 0.8), 0.9, 0.9), P.c(c))
        }
        // the floor lamp Loulou switches off, and a rug
        let lx = L.salonLamp
        A.fill(NSRect(x: lx - 0.35, y: 12.2, width: 0.7, height: NightLayout.floorTop - 12.2), P.c(0.70, 0.55, 0.28))
        A.fill(A.oval(CGPoint(x: lx, y: NightLayout.floorTop - 0.3), 2.4, 0.6), P.c(0.60, 0.45, 0.22))
        paintLamp(shade: CGPoint(x: lx, y: 10.0), width: 7.4, height: 4.6, P, color: A.rgb(0.98, 0.90, 0.72))
        A.fill(NSRect(x: sc - 42, y: NightLayout.floorTop + 0.1, width: 84, height: 0.9), P.c(0.66, 0.16, 0.18))
        let fringe = NSBezierPath()
        var fx = sc - 42
        while fx < sc + 42 { fringe.appendRect(NSRect(x: fx, y: NightLayout.floorTop + 0.35, width: 1.2, height: 0.3)); fx += 2.4 }
        P.c(0.95, 0.80, 0.40).setFill(); fringe.fill()
    }

    /// Something drawn in the house's dark picture that comes from FamilyArt (which knows no night): tinted after.
    private static func tinted(_ body: () -> Void) {
        guard let g = NSGraphicsContext.current?.cgContext else { body(); return }
        g.saveGState()
        g.beginTransparencyLayer(auxiliaryInfo: nil)
        body()
        g.setBlendMode(.sourceAtop)
        FamilyMomentArt.rgb(0.07, 0.09, 0.25, 0.70).setFill()
        g.fill(CGRect(x: -10000, y: -10000, width: 20000, height: 20000))
        g.endTransparencyLayer()
        g.restoreGState()
    }

    private static func paintAhmad(_ L: NightLayout, _ P: Painter) {
        typealias A = FamilyMomentArt
        let r = L.room(.ahmad), x = L.bedSoles(.ahmad)
        paintWindow(NSRect(x: x + 11, y: 4.8, width: 11, height: 8), P, curtain: A.rgb(0.30, 0.45, 0.62), seed: 91)
        paintBed(.ahmad, L, P, wood: A.rgb(0.36, 0.26, 0.20), lampColor: A.rgb(0.85, 0.85, 0.80))
        // two little flags: Lebanon and Canada (Montreal is home now)
        let f1 = NSRect(x: r.minX + 5, y: 5.0, width: 7.2, height: 4.8)
        A.fill(f1, P.c(0.93, 0.11, 0.14)); A.fill(NSRect(x: f1.minX, y: f1.minY + 1.2, width: f1.width, height: 2.4), P.c(1, 1, 1))
        let tri = NSBezierPath(); tri.move(to: NSPoint(x: f1.midX, y: f1.minY + 1.4)); tri.line(to: NSPoint(x: f1.midX + 1.2, y: f1.minY + 3.4)); tri.line(to: NSPoint(x: f1.midX - 1.2, y: f1.minY + 3.4)); tri.close()
        A.fill(tri, P.c(0.0, 0.65, 0.32))
        let f2 = NSRect(x: f1.maxX + 2.2, y: 5.0, width: 7.2, height: 4.8)
        A.fill(f2, P.c(1, 1, 1)); A.fill(NSRect(x: f2.minX, y: f2.minY, width: 1.8, height: f2.height), P.c(0.90, 0.10, 0.14))
        A.fill(NSRect(x: f2.maxX - 1.8, y: f2.minY, width: 1.8, height: f2.height), P.c(0.90, 0.10, 0.14))
        A.fill(A.oval(CGPoint(x: f2.midX, y: f2.midY), 0.9, 1.0), P.c(0.90, 0.10, 0.14))
        // the oud on the wall
        let oc = CGPoint(x: r.minX + 13, y: 17.6)
        let neck = NSBezierPath(); neck.move(to: NSPoint(x: oc.x - 1.6, y: oc.y - 2.6)); neck.line(to: NSPoint(x: oc.x - 5.2, y: oc.y - 7.4))
        P.c(0.35, 0.20, 0.10).setStroke(); neck.lineWidth = 1.1; neck.lineCapStyle = .round; neck.stroke()
        A.fill(A.oval(oc, 3.4, 4.2), P.c(0.70, 0.42, 0.18), stroke: P.c(0.40, 0.22, 0.10), line: 0.4)
        A.fill(A.oval(CGPoint(x: oc.x, y: oc.y - 0.4), 0.9, 0.9), P.c(0.30, 0.16, 0.08))
        for dx in [-0.6, 0.6] as [CGFloat] { A.fill(NSRect(x: oc.x + dx - 0.1, y: oc.y + 1.0, width: 0.2, height: 2.2), P.c(0.95, 0.85, 0.60)) }
        // dumbbells on the floor and a shelf of trophies
        for dx in [CGFloat(4.5), 13] {
            let y = NightLayout.floorTop - 1.4
            A.fill(NSRect(x: r.minX + dx - 2.6, y: y - 0.25, width: 5.2, height: 0.5), P.c(0.55, 0.55, 0.60))
            for e in [CGFloat(-2.6), 2.6] { A.fill(NSBezierPath(roundedRect: NSRect(x: r.minX + dx + e - 0.9, y: y - 1.4, width: 1.8, height: 2.8), xRadius: 0.5, yRadius: 0.5), P.c(0.18, 0.18, 0.22)) }
        }
        let sh = NSRect(x: r.minX + 20, y: 9.6, width: 12, height: 0.8)
        if sh.maxX < x - 4 {
            A.fill(sh, P.c(0.45, 0.30, 0.20))
            for (j, tx) in [sh.minX + 2.4, sh.minX + 6, sh.minX + 9.6].enumerated() {
                let cup = NSBezierPath(); cup.move(to: NSPoint(x: tx - 1.2, y: sh.minY - 3.0)); cup.line(to: NSPoint(x: tx + 1.2, y: sh.minY - 3.0)); cup.line(to: NSPoint(x: tx + 0.4, y: sh.minY - 1.2)); cup.line(to: NSPoint(x: tx - 0.4, y: sh.minY - 1.2)); cup.close()
                A.fill(cup, P.c(j == 1 ? A.rgb(0.80, 0.82, 0.86) : A.rgb(0.95, 0.78, 0.30)), stroke: P.c(0.55, 0.42, 0.15), line: 0.25)
                A.fill(NSRect(x: tx - 0.25, y: sh.minY - 1.2, width: 0.5, height: 1.2), P.c(0.60, 0.48, 0.20))
            }
        }
    }

    private static func paintYasso(_ L: NightLayout, _ P: Painter) {
        typealias A = FamilyMomentArt
        let r = L.room(.yasso), x = L.bedSoles(.yasso)
        paintWindow(NSRect(x: x + 11, y: 4.8, width: 11, height: 8), P, curtain: A.rgb(0.98, 0.62, 0.62), seed: 101)
        // fairy lights along the top of the wall
        let wire = NSBezierPath()
        var fx = r.minX + 1
        wire.move(to: NSPoint(x: fx, y: 3.4))
        let bulbs = NSBezierPath()
        var i = 0
        while fx < r.maxX - 1 {
            let y = 3.4 + 1.2 * CGFloat(sin(Double(fx - r.minX) / 6))
            wire.line(to: NSPoint(x: fx, y: y))
            if i % 3 == 0 { bulbs.appendOval(in: NSRect(x: fx - 0.55, y: y, width: 1.1, height: 1.2)) }
            fx += 1.2; i += 1
        }
        P.c(0.40, 0.35, 0.30).setStroke(); wire.lineWidth = 0.2; wire.stroke()
        if P.lit {
            NSGraphicsContext.saveGraphicsState()
            NSColor(srgbRed: 1, green: 0.85, blue: 0.50, alpha: 0.35).setFill()
            let halo = NSBezierPath()
            var k = 0
            fx = r.minX + 1
            while fx < r.maxX - 1 { if k % 3 == 0 { let y = 3.4 + 1.2 * CGFloat(sin(Double(fx - r.minX) / 6)); halo.appendOval(in: NSRect(x: fx - 1.4, y: y - 0.6, width: 2.8, height: 2.8)) }; fx += 1.2; k += 1 }
            halo.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        P.c(P.lit ? A.rgb(1, 0.92, 0.60) : A.rgb(0.60, 0.55, 0.45)).setFill(); bulbs.fill()
        paintBed(.yasso, L, P, wood: A.rgb(0.96, 0.92, 0.88), lampColor: A.rgb(1.0, 0.72, 0.72))
        // her vanity: a round mirror, little bottles; a monstera in a pot
        let vx = r.minX + 6
        A.fill(NSRect(x: vx, y: NightLayout.floorTop - 9.6, width: 16, height: 1.0), P.c(0.98, 0.94, 0.90))
        for lx in [vx + 0.8, vx + 14.2] { A.fill(NSRect(x: lx, y: NightLayout.floorTop - 8.6, width: 1.0, height: 8.6), P.c(0.90, 0.84, 0.80)) }
        let mc = CGPoint(x: vx + 8, y: 13.2)
        A.fill(A.oval(mc, 4.4, 4.4), P.c(0.95, 0.78, 0.40))
        A.fill(A.oval(mc, 3.6, 3.6), P.c(0.78, 0.86, 0.95))
        A.fill(A.oval(CGPoint(x: mc.x - 1.2, y: mc.y - 1.2), 1.0, 1.6), P.c(1, 1, 1, 0.7))
        for (j, c) in [A.rgb(1, 0.45, 0.60), A.rgb(0.70, 0.55, 0.95), A.rgb(1, 0.80, 0.40)].enumerated() {
            A.fill(NSBezierPath(roundedRect: NSRect(x: vx + 3 + CGFloat(j) * 2.4, y: NightLayout.floorTop - 12.2, width: 1.4, height: 2.6), xRadius: 0.4, yRadius: 0.4), P.c(c))
        }
        let px = r.minX + 28
        if px < x - 8 {
            let pot = NSBezierPath(); pot.move(to: NSPoint(x: px - 2.4, y: NightLayout.floorTop - 4)); pot.line(to: NSPoint(x: px + 2.4, y: NightLayout.floorTop - 4)); pot.line(to: NSPoint(x: px + 1.8, y: NightLayout.floorTop)); pot.line(to: NSPoint(x: px - 1.8, y: NightLayout.floorTop)); pot.close()
            A.fill(pot, P.c(0.95, 0.95, 0.92), stroke: P.c(0.70, 0.70, 0.68), line: 0.3)
            let leaves = NSBezierPath()
            for j in 0..<6 {
                let a = -Double.pi / 2 + (Double(j) - 2.5) * 0.45
                leaves.appendOval(in: NSRect(x: px + CGFloat(cos(a)) * 4.0 - 1.8, y: NightLayout.floorTop - 7 + CGFloat(sin(a)) * 3.6 - 1.4, width: 3.6, height: 2.8))
            }
            A.fill(leaves, P.c(0.18, 0.52, 0.30), stroke: P.c(0.08, 0.30, 0.15), line: 0.3)
        }
    }

    // MARK: Outside (painted once, in the lit picture: the night outside is the same either way)

    private static func paintOutsideScenery(_ L: NightLayout, in r: NSRect) {
        typealias A = FamilyMomentArt
        let w = r.width
        A.gradient([(0, A.rgb(0.03, 0.04, 0.13)), (14, A.rgb(0.07, 0.08, 0.22)), (24, A.rgb(0.14, 0.12, 0.30))], in: r)
        A.fixedStars(in: NSRect(x: 0, y: 1, width: w, height: 13), seed: 12, every: 6)
        // the moon over the left garden (or the right when that side is wider)
        let leftW = L.houseMinX, rightW = w - L.houseMaxX
        let mx = leftW >= rightW ? (leftW * 0.42).rounded() : (L.houseMaxX + rightW * 0.58).rounded()
        A.moon(at: CGPoint(x: mx, y: 7.4), radius: min(4.2, max(3.0, leftW / 16)), phase: 0.18)
        // the mountains, the sea far off on the right with the moon's path on it
        A.ridge(from: 0, to: w, top: 13.5, bottom: 26, seed: 4, color: A.rgb(0.12, 0.10, 0.26), villages: 0.6, amp: 2.4)
        A.ridge(from: 0, to: L.houseMinX, top: 17.2, bottom: 26, seed: 8, color: A.rgb(0.08, 0.07, 0.18), villages: 0.7, amp: 1.6)
        if rightW > 40 {
            let sea = NSRect(x: L.houseMaxX, y: 19.6, width: rightW, height: 6.4)
            A.gradient([(sea.minY, A.rgb(0.10, 0.12, 0.32)), (sea.maxY, A.rgb(0.06, 0.07, 0.20))], in: sea)
            let glints = NSBezierPath()
            for j in 0..<Int(rightW / 3) {
                let gx = L.houseMaxX + 4 + CGFloat(j) * 3 + A.unit(j, 2, 2) * 2
                glints.appendRect(NSRect(x: gx, y: sea.minY + 0.6 + A.unit(j, 3, 3) * 4.6, width: 1.2 + A.unit(j, 4, 4) * 1.6, height: 0.25))
            }
            A.rgb(0.75, 0.80, 1.0, 0.55).setFill(); glints.fill()
            // Beirut's lights along the far shore
            A.ridge(from: L.houseMaxX + rightW * 0.35, to: w, top: 18.4, bottom: 19.8, seed: 13, color: A.rgb(0.09, 0.08, 0.20), villages: 0.95, amp: 0.6)
        }
        // the gardens: grass, a low stone wall with jasmine, trees
        for (x0, x1) in [(CGFloat(0), L.houseMinX), (L.houseMaxX, w)] where x1 - x0 > 2 {
            A.fill(NSRect(x: x0, y: 26, width: x1 - x0, height: 4), A.rgb(0.07, 0.14, 0.09))
            let grass = NSBezierPath()
            var gx = x0
            while gx < x1 { grass.appendRect(NSRect(x: gx, y: 25.4 + A.unit(Int(gx), 1, 1) * 0.8, width: 0.4, height: 1.2)); gx += 1.1 }
            A.rgb(0.10, 0.22, 0.12).setFill(); grass.fill()
        }
        let wallTop: CGFloat = 21.0
        if leftW > 30 {
            let x1 = L.houseMinX - 1
            A.fill(NSRect(x: 0, y: wallTop, width: x1, height: 26 - wallTop), A.rgb(0.30, 0.26, 0.30))
            let joints = NSBezierPath()
            var jx: CGFloat = 2
            var row = 0
            for y in [wallTop + 1.6, wallTop + 3.2] { joints.appendRect(NSRect(x: 0, y: y, width: x1, height: 0.25)) }
            while jx < x1 { joints.appendRect(NSRect(x: jx + (row % 2 == 0 ? 0 : 2), y: wallTop, width: 0.25, height: 26 - wallTop)); jx += 4.2; row += 1 }
            A.rgb(0.20, 0.17, 0.22).setFill(); joints.fill()
            A.fill(NSRect(x: 0, y: wallTop - 0.5, width: x1, height: 0.7), A.rgb(0.40, 0.36, 0.40))
            // jasmine along the wall
            let leaves = NSBezierPath(), flowers = NSBezierPath()
            var fx: CGFloat = 3
            var i = 0
            while fx < x1 - 2 {
                if A.unit(i, 7, 7) > 0.45 {
                    leaves.appendOval(in: NSRect(x: fx - 1.4, y: wallTop - 1.6, width: 2.8, height: 2.0))
                    flowers.appendOval(in: NSRect(x: fx - 0.4 + A.unit(i, 1, 4), y: wallTop - 1.4, width: 0.8, height: 0.8))
                }
                fx += 2.2; i += 1
            }
            A.rgb(0.10, 0.26, 0.14).setFill(); leaves.fill()
            A.rgb(0.95, 0.96, 1.0, 0.9).setFill(); flowers.fill()
            // the cat on the wall
            if let cat = catSpot(L) {
                let body = NSBezierPath()
                body.appendOval(in: NSRect(x: cat.x - 2.6, y: wallTop - 3.6, width: 5.2, height: 4.0))
                body.appendOval(in: NSRect(x: cat.x - 2.0, y: cat.y - 1.9, width: 4.0, height: 3.4))
                let ears = NSBezierPath()
                for s in [CGFloat(-1), 1] {
                    ears.move(to: NSPoint(x: cat.x + s * 1.9, y: cat.y - 0.9)); ears.line(to: NSPoint(x: cat.x + s * 1.6, y: cat.y - 3.0)); ears.line(to: NSPoint(x: cat.x + s * 0.5, y: cat.y - 1.7)); ears.close()
                }
                let tail = NSBezierPath(); tail.move(to: NSPoint(x: cat.x + 2.2, y: wallTop - 0.6)); tail.curve(to: NSPoint(x: cat.x + 4.6, y: wallTop + 2.6), controlPoint1: NSPoint(x: cat.x + 4.4, y: wallTop - 0.8), controlPoint2: NSPoint(x: cat.x + 3.6, y: wallTop + 1.6))
                A.rgb(0.04, 0.04, 0.06).setFill(); body.fill(); ears.fill()
                A.rgb(0.04, 0.04, 0.06).setStroke(); tail.lineWidth = 0.8; tail.lineCapStyle = .round; tail.stroke()
            }
        }
        // a cypress and an umbrella pine on the left, a lemon tree and the car on the right
        func cypress(_ x: CGFloat, top: CGFloat) {
            let p = NSBezierPath()
            p.move(to: NSPoint(x: x, y: top))
            p.curve(to: NSPoint(x: x, y: 26.4), controlPoint1: NSPoint(x: x + 4.2, y: top + 7), controlPoint2: NSPoint(x: x + 3.4, y: 22))
            p.curve(to: NSPoint(x: x, y: top), controlPoint1: NSPoint(x: x - 3.4, y: 22), controlPoint2: NSPoint(x: x - 4.2, y: top + 7))
            A.fill(p, A.rgb(0.05, 0.13, 0.09))
            A.rgb(0.10, 0.22, 0.14).setStroke(); p.lineWidth = 0.3; p.stroke()
        }
        func pine(_ x: CGFloat) {
            A.fill(NSRect(x: x - 0.6, y: 9.5, width: 1.2, height: 16.5), A.rgb(0.10, 0.07, 0.08))
            let c = NSBezierPath()
            for j in 0..<7 { c.appendOval(in: NSRect(x: x - 11 + CGFloat(j) * 3.0, y: 5.6 + A.unit(j, 3, 1) * 1.6, width: 6.4, height: 4.6)) }
            A.fill(c, A.rgb(0.05, 0.12, 0.08))
        }
        if leftW > 90 { pine((leftW * 0.78).rounded()) }
        if leftW > 40 { cypress((leftW * 0.14).rounded() + 4, top: 6.0) }
        if leftW > 150 { cypress((leftW * 0.30).rounded(), top: 9.0) }
        if rightW > 70 {
            // the old cream Mercedes parked by the house
            let cx = L.houseMaxX + 8 + 14
            let body = NSBezierPath(roundedRect: NSRect(x: cx - 14, y: 22.2, width: 28, height: 4.4), xRadius: 1.2, yRadius: 1.2)
            let cab = NSBezierPath()
            cab.move(to: NSPoint(x: cx - 8.5, y: 22.4)); cab.line(to: NSPoint(x: cx - 5.5, y: 18.6)); cab.line(to: NSPoint(x: cx + 5.5, y: 18.6)); cab.line(to: NSPoint(x: cx + 8.5, y: 22.4)); cab.close()
            A.fill(cab, A.rgb(0.55, 0.52, 0.46), stroke: A.rgb(0.25, 0.23, 0.22), line: 0.4)
            for (a, b) in [(cx - 7.4, cx - 0.4), (cx + 0.4, cx + 7.4)] {
                let gl = NSBezierPath(); gl.move(to: NSPoint(x: a + 0.6, y: 22.1)); gl.line(to: NSPoint(x: a + 2.6, y: 19.3)); gl.line(to: NSPoint(x: b - 0.6, y: 19.3)); gl.line(to: NSPoint(x: b, y: 22.1)); gl.close()
                A.fill(gl, A.rgb(0.16, 0.18, 0.32))
            }
            A.fill(body, A.rgb(0.60, 0.57, 0.50), stroke: A.rgb(0.25, 0.23, 0.22), line: 0.45)
            A.fill(NSRect(x: cx - 14, y: 24.2, width: 28, height: 0.35), A.rgb(0.75, 0.75, 0.75))
            for wx in [cx - 8.6, cx + 8.6] {
                A.fill(A.oval(CGPoint(x: wx, y: 26.6), 2.4, 2.4), A.rgb(0.08, 0.08, 0.10))
                A.fill(A.oval(CGPoint(x: wx, y: 26.6), 1.1, 1.1), A.rgb(0.55, 0.55, 0.58))
            }
            A.fill(A.oval(CGPoint(x: cx + 13.2, y: 23.4), 0.6, 0.6), A.rgb(0.75, 0.72, 0.60))
        }
        if rightW > 120 {
            // the street lamp, still on
            let sx = w - min(60, rightW * 0.28)
            A.glow(at: CGPoint(x: sx + 3, y: 9.2), radius: 13, color: A.rgb(1, 0.82, 0.48), alpha: 0.35)
            A.fill(NSRect(x: sx - 0.5, y: 8.6, width: 1.0, height: 17.4), A.rgb(0.16, 0.16, 0.20))
            A.fill(NSRect(x: sx - 0.5, y: 8.2, width: 4.2, height: 0.8), A.rgb(0.16, 0.16, 0.20))
            A.fill(NSBezierPath(roundedRect: NSRect(x: sx + 2, y: 8.6, width: 2.6, height: 1.6), xRadius: 0.6, yRadius: 0.6), A.rgb(1, 0.92, 0.70))
        }
        if rightW > 48 {
            // a lemon tree at the far right
            let lx = w - max(14, min(30, rightW * 0.12))
            A.fill(NSRect(x: lx - 0.7, y: 15, width: 1.4, height: 11), A.rgb(0.16, 0.10, 0.08))
            let crown = NSBezierPath(), lemons = NSBezierPath()
            for j in 0..<12 {
                let a = Double(j) / 12 * 2 * .pi
                crown.appendOval(in: NSRect(x: lx + CGFloat(cos(a)) * 5.2 - 3.6, y: 12.4 + CGFloat(sin(a)) * 4.0 - 3, width: 7.2, height: 6))
                if A.unit(j, 2, 5) > 0.4 { lemons.appendOval(in: NSRect(x: lx + CGFloat(cos(a + 0.4)) * 5.4 - 0.8, y: 12.8 + CGFloat(sin(a + 0.4)) * 4.0 - 0.6, width: 1.6, height: 1.2)) }
            }
            A.fill(crown, A.rgb(0.06, 0.15, 0.09))
            A.fill(lemons, A.rgb(0.80, 0.72, 0.25))
        }
    }
}

// MARK: - The views

/// The dabke after her 4th pomodoro of the day, on the whole bar. Set `sessions` (the caption's number) before play().
/// Built with `FamilyDabkeScene()`.
final class FamilyDabkeScene: NSButton, MomentScene {

    static let length = FamilyDabkeArt.length
    var duration: Double { FamilyDabkeArt.length }
    /// How many sessions she has done today: "Mabrouk Loulou! 4 sessions 🎉".
    var sessions = 4 {
        didSet { if !isPlaying { timeline.load(FamilyDabkeArt.plan(sessions: sessions, width: timeline.width)); needsDisplay = true } }
    }

    var onTap: (() -> Void)?
    var onHaptic: ((Bool) -> Void)?
    var framesDrawn: Int { player.framesDrawn }
    var isPlaying: Bool { player.isPlaying }
    var now: () -> CFTimeInterval {
        get { player.now }
        set { player.now = newValue }
    }
    var random: () -> CGFloat {
        get { timeline.random }
        set { timeline.random = newValue }
    }
    var log: (String) -> Void {
        get { player.log }
        set { player.log = newValue }
    }

    let timeline = CelebrationTimeline()
    /// The terrace, painted once at 2x or more (the preview checks its resolution).
    let scenery = CelebrationScenery()
    private let player = CelebrationPlayer()
    private var shownSessions = 4
    private(set) var outfit: MugOutfit = .none
    private(set) var headphones = false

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
        timeline.width = frameRect.width
        timeline.load(FamilyDabkeArt.plan(sessions: sessions, width: frameRect.width))
    }

    required init?(coder: NSCoder) { fatalError("FamilyDabkeScene is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    }

    func play(_ done: @escaping () -> Void) {
        outfit = Wardrobe.current
        headphones = Wardrobe.headphones
        if bounds.width > 10 { timeline.width = bounds.width }
        shownSessions = sessions
        timeline.load(FamilyDabkeArt.plan(sessions: sessions, width: timeline.width))
        player.play("family: dabke", length: Self.length, width: { [weak self] in self?.bounds.width ?? 0 },
                    step: { [weak self] t in
                        guard let self else { return true }
                        if self.bounds.width > 10 { self.timeline.width = self.bounds.width }
                        for firm in self.timeline.advance(to: t) { self.onHaptic?(firm) }
                        self.needsDisplay = true
                        return self.timeline.finished
                    }, done: done)
        needsDisplay = true
    }

    func stop() { player.stop() }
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
        let r = NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height)
        NSBezierPath(rect: r).addClip()
        scenery.windowScale = window?.backingScaleFactor ?? 0
        FamilyDabkeArt.draw(timeline, sessions: isPlaying || timeline.t > 0 ? shownSessions : sessions, outfit: outfit,
                            headphones: headphones, in: r, scenery: scenery)
        g.restoreGState()
    }
}

/// Good night at her bedtime, on the whole bar. Built with `GoodNightScene()`.
final class GoodNightScene: NSButton, MomentScene {

    static let length = GoodNightArt.length
    var duration: Double { GoodNightArt.length }

    var onTap: (() -> Void)?
    var onHaptic: ((Bool) -> Void)?
    var framesDrawn: Int { player.framesDrawn }
    var isPlaying: Bool { player.isPlaying }
    var now: () -> CFTimeInterval {
        get { player.now }
        set { player.now = newValue }
    }
    var random: () -> CGFloat {
        get { timeline.random }
        set { timeline.random = newValue }
    }
    var log: (String) -> Void {
        get { player.log }
        set { player.log = newValue }
    }

    let timeline = CelebrationTimeline()
    /// The house lit and dark, painted once each at 2x or more (the preview checks their resolution).
    let scenery = CelebrationScenery()
    /// The sleepers, pre-drawn at 2x or more.
    let sprites = FamilyMomentSprites()
    private let player = CelebrationPlayer()
    private(set) var outfit: MugOutfit = .none
    private(set) var headphones = false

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
        timeline.width = frameRect.width
        timeline.load(GoodNightArt.plan())
    }

    required init?(coder: NSCoder) { fatalError("GoodNightScene is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    }

    func play(_ done: @escaping () -> Void) {
        outfit = Wardrobe.current
        headphones = Wardrobe.headphones
        if bounds.width > 10 { timeline.width = bounds.width }
        timeline.load(GoodNightArt.plan())
        player.play("family: good night", length: Self.length, width: { [weak self] in self?.bounds.width ?? 0 },
                    step: { [weak self] t in
                        guard let self else { return true }
                        if self.bounds.width > 10 { self.timeline.width = self.bounds.width }
                        for firm in self.timeline.advance(to: t) { self.onHaptic?(firm) }
                        self.needsDisplay = true
                        return self.timeline.finished
                    }, done: done)
        needsDisplay = true
    }

    func stop() { player.stop() }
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
        let r = NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height)
        NSBezierPath(rect: r).addClip()
        let ws = window?.backingScaleFactor ?? 0
        scenery.windowScale = ws
        GoodNightArt.draw(t: timeline.t, outfit: outfit, headphones: headphones, in: r, scenery: scenery, sprites: sprites,
                          windowScale: ws)
        g.restoreGState()
    }
}
