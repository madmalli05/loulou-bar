import Cocoa

// ===========================================================================
// The anatomy mode's layout and drawing (pure: a model and a moment in, pixels out). TOP-DOWN, like every view on the
// bar. AnatomyDiagrams.swift has the textbook diagrams themselves.
// ===========================================================================

/// Where everything sits on a bar `width` wide (572...1000 pt).
struct AnatomyLayout {
    static let backWidth: CGFloat = 28
    static let height: CGFloat = 30

    let width: CGFloat
    /// The little body on its exam table.
    let map: NSRect
    /// The journey's strip (the tiles on the home screen).
    let scene: NSRect
    let tileCount: Int
    let tileGap: CGFloat = 4

    init(width w: CGFloat, tiles n: Int = AnatomyContent.all.count) {
        width = w
        tileCount = n
        map = NSRect(x: Self.backWidth + 2, y: 0, width: 88, height: Self.height)
        scene = NSRect(x: map.maxX + 3, y: 0, width: max(0, w - map.maxX - 3), height: Self.height)
    }

    var tileWidth: CGFloat { (scene.width - 2 - tileGap * CGFloat(tileCount - 1)) / CGFloat(tileCount) }

    func tileRect(_ i: Int) -> NSRect {
        NSRect(x: (scene.minX + CGFloat(i) * (tileWidth + tileGap)).rounded(), y: 1.5, width: tileWidth.rounded(.down), height: 27)
    }

    /// Which tile a tap at x picks: each tile owns the gap after it; past the last tile is the last tile; the mini map
    /// is no tile.
    func tile(at x: CGFloat) -> Int? {
        guard x >= scene.minX - 1, tileCount > 0 else { return nil }
        return (0..<tileCount).last { x >= tileRect($0).minX } ?? 0
    }

    func isBack(_ x: CGFloat) -> Bool { x < Self.backWidth }

    /// What a tap at x means on `screen` (nil x: the bar did not say where; it still means "next" in a journey).
    func target(at x: CGFloat?, on screen: AnatomyModel.Screen) -> AnatomyModel.Target {
        if let x, isBack(x) { return .back }
        switch screen {
        case .home:
            guard let x, let i = tile(at: x) else { return .nothing }
            return .tile(i)
        case .journey:
            return .scene
        }
    }

    /// The route's thin line of dots along the bottom of the scene.
    var trackY: CGFloat { 28.4 }
    var trackFrom: CGFloat { scene.minX + 8 }
    var trackTo: CGFloat { width - 8 }
    func trackX(_ position: Double, count n: Int) -> CGFloat {
        guard n > 1 else { return trackFrom }
        let k = CGFloat(min(max(position, 0), Double(n - 1))) / CGFloat(n - 1)
        return trackFrom + (trackTo - trackFrom) * k
    }
}

/// One journey laid out along a strip (world x), for a bar width: each run of stops in the same diagram is drawn once,
/// its words beside it; the finish card after the last.
struct AnatomyStrip {
    struct Group {
        let diagram: Diagram
        let stops: Range<Int>
        let x: CGFloat          // the diagram's left edge (world)
        let width: CGFloat
        let textX: CGFloat
        let textWidth: CGFloat
    }

    static let artTop: CGFloat = 2
    static let textGap: CGFloat = 9
    static let groupGap: CGFloat = 30

    let journey: AnatomyJourney
    let layout: AnatomyLayout
    let groups: [Group]
    /// The finish card's badge centre (world x).
    let finishX: CGFloat
    /// Where the current diagram's left edge sits on the bar.
    let anchorX: CGFloat

    init(_ j: AnatomyJourney, layout l: AnatomyLayout) {
        journey = j
        layout = l
        anchorX = l.scene.minX + 12
        var gs: [Group] = []
        var x: CGFloat = 0
        for r in j.groups {
            let d = j.stops[r.lowerBound].diagram
            let w = AnatomyDiagrams.width(d)
            let tw = r.map { i in max(AnatomyArt.width(j.stops[i].name, AnatomyArt.nameFont), AnatomyArt.width(j.stops[i].fact, AnatomyArt.factFont)) }.max() ?? 0
            gs.append(Group(diagram: d, stops: r, x: x, width: w, textX: x + w + Self.textGap, textWidth: tw))
            x += w + Self.textGap + tw + Self.groupGap
        }
        groups = gs
        finishX = x + AnatomyArt.badgeRadius
    }

    func group(of stop: Int) -> Int { groups.firstIndex { $0.stops.contains(stop) } ?? 0 }

    /// The camera (the world x at the bar's left edge) with group `g` at the anchor; groups.count = the finish card.
    func camera(group g: Int) -> CGFloat {
        if g >= groups.count { return finishX - AnatomyArt.badgeRadius - anchorX }
        return groups[max(g, 0)].x - anchorX
    }

    /// Stop i's traveller point (world); -1 = off stage at the left, count = the finish badge.
    func point(_ i: Int) -> CGPoint {
        let n = journey.stops.count
        if i < 0 {
            let a = AnatomyDiagrams.anchor(groups[0].diagram, journey.stops[0].part)
            return CGPoint(x: groups[0].x - 26, y: Self.artTop + a.y)
        }
        if i >= n { return CGPoint(x: finishX, y: 15) }
        let s = journey.stops[i]
        let g = groups[group(of: i)]
        let a = AnatomyDiagrams.anchor(s.diagram, s.part)
        return CGPoint(x: g.x + a.x, y: Self.artTop + a.y)
    }

    func camera(stop i: Int) -> CGFloat {
        let n = journey.stops.count
        if i >= n { return camera(group: groups.count) }
        return camera(group: group(of: max(i, 0)))
    }

    /// The traveller (world) and the camera at a fractional position.
    func state(at p: Double) -> (traveller: CGPoint, camera: CGFloat) {
        let n = journey.stops.count
        let lo = Int(floor(min(max(p, -1), Double(n))))
        let hi = min(lo + 1, n)
        let f = CGFloat(min(max(p - Double(lo), 0), 1))
        let a = point(lo), b = point(hi)
        let ca = camera(stop: lo), cb = camera(stop: hi)
        return (CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f), ca + (cb - ca) * f)
    }
}

enum AnatomyArt {

    /// The scene's background (the diagrams' muted parts fade toward it).
    static let bg = NSColor(srgbRed: 0.035, green: 0.030, blue: 0.075, alpha: 1)
    static let nameFont = NSFont.systemFont(ofSize: 10, weight: .semibold)
    static let factFont = NSFont.systemFont(ofSize: 8, weight: .regular)
    static let captionFont = NSFont.systemFont(ofSize: 8.5, weight: .semibold)
    static let badgeRadius: CGFloat = 11
    static let ink = NSColor(srgbRed: 0.16, green: 0.06, blue: 0.12, alpha: 1)

    static func width(_ s: String, _ f: NSFont) -> CGFloat { (s as NSString).size(withAttributes: [.font: f]).width }

    static func text(_ s: String, at p: CGPoint, _ f: NSFont, _ c: NSColor) {
        (s as NSString).draw(at: p, withAttributes: [.font: f, .foregroundColor: c])
    }

    // MARK: The whole bar

    /// Draws everything for the model at `t`, on a bar `b.width` wide.
    static func draw(_ m: AnatomyModel, at t: Double, in b: NSRect, done: Set<String>) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: b.minX, y: b.minY)
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: b.width, height: b.height)).addClip()
        bg.setFill()
        NSRect(x: 0, y: 0, width: b.width, height: b.height).fill()
        let layout = AnatomyLayout(width: b.width, tiles: m.journeys.count)
        switch m.screen {
        case .home:
            drawMap(layout.map, spot: nil, tint: nil)
            drawTiles(m, at: t, layout: layout, done: done)
        case .journey:
            let strip = AnatomyStrip(m.current, layout: layout)
            drawJourney(m, at: t, strip: strip)
        }
        GameMenuArt.drawBack(in: NSRect(x: 0, y: 0, width: AnatomyLayout.backWidth, height: AnatomyLayout.height))
    }

    // MARK: The home screen

    static func tileLabel(_ j: AnatomyJourney, room: CGFloat) -> (String, NSFont) {
        for size in stride(from: 9.5, through: 8.5, by: -0.25) as StrideThrough<CGFloat> {
            let f = NSFont.systemFont(ofSize: size, weight: .semibold)
            if width(j.title, f) <= room { return (j.title, f) }
        }
        for size in stride(from: 9.0, through: 7.5, by: -0.25) as StrideThrough<CGFloat> {
            let f = NSFont.systemFont(ofSize: size, weight: .semibold)
            if width(j.shortTitle, f) <= room { return (j.shortTitle, f) }
        }
        return (j.shortTitle, NSFont.systemFont(ofSize: 7.5, weight: .semibold))
    }

    static let subFont = NSFont.systemFont(ofSize: 7.5, weight: .medium)

    /// The line under a tile's name.
    static func tileSub(_ j: AnatomyJourney, done: Bool, room: CGFloat) -> String {
        let long = done ? "✓ explored" : "\(j.stops.count) stops"
        return width(long, subFont) <= room ? long : (done ? "✓" : "\(j.stops.count)")
    }

    static func iconBox(_ r: NSRect) -> CGFloat { r.width >= 80 ? 23 : 17 }

    private static func drawTiles(_ m: AnatomyModel, at t: Double, layout: AnatomyLayout, done: Set<String>) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let flash = m.flash(at: t)
        for (i, j) in m.journeys.enumerated() {
            let r = layout.tileRect(i)
            let press: CGFloat = flash?.tile == i ? CGFloat(sin(.pi * flash!.k)) : 0
            let shape = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)
            g.saveGState()
            shape.addClip()
            let body = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [GameMenuArt.tileTop.cgColor, GameMenuArt.tileBottom.cgColor] as CFArray, locations: [0, 1])!
            g.drawLinearGradient(body, start: CGPoint(x: 0, y: r.minY), end: CGPoint(x: 0, y: r.maxY), options: [])
            let box = iconBox(r)
            let icon = CGPoint(x: r.minX + box / 2 + 1, y: r.midY)
            let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [j.tint.withAlphaComponent(0.40 + 0.3 * press).cgColor, j.tint.withAlphaComponent(0).cgColor] as CFArray,
                                  locations: [0, 1])!
            g.drawRadialGradient(glow, startCenter: icon, startRadius: 0, endCenter: icon, endRadius: 16 + 6 * press, options: [])
            if press > 0 { j.tint.withAlphaComponent(0.35 * press).setFill(); r.fill() }
            g.restoreGState()
            let isDone = done.contains(j.key)
            j.tint.withAlphaComponent(isDone ? 0.75 : 0.42).setStroke()
            let rim = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 5.5, yRadius: 5.5)
            rim.lineWidth = 1
            rim.stroke()
            let ef = NSFont.systemFont(ofSize: r.width >= 80 ? 14 : 12)
            let ea: [NSAttributedString.Key: Any] = [.font: ef]
            let es = (j.emoji as NSString).size(withAttributes: ea)
            (j.emoji as NSString).draw(at: NSPoint(x: icon.x - es.width / 2, y: icon.y - es.height / 2), withAttributes: ea)
            let tx = r.minX + box + 1
            let room = r.maxX - tx - 3
            let (label, f) = tileLabel(j, room: room)
            text(label, at: CGPoint(x: tx, y: r.minY + 2.5), f, Palette.text)
            let sub = tileSub(j, done: isDone, room: room)
            text(sub, at: CGPoint(x: tx, y: r.minY + 14.5), subFont,
                 isDone ? (j.tint.blended(withFraction: 0.35, of: .white) ?? j.tint) : Palette.textDim)
        }
    }

    // MARK: The mini map: a body lying face up on an exam table, head at the left (her left side at the top)

    /// Body landmark -> bar point (u along, v across in shoulder half-widths, + = her left = up).
    static func mapPoint(_ s: BodySpot, in r: NSRect) -> CGPoint {
        let L = bodyLength(r), x0 = r.minX + 5
        let half = L / 7.5 * 0.92
        return CGPoint(x: x0 + s.u * L, y: r.midY - s.v * half)
    }

    static func bodyLength(_ r: NSRect) -> CGFloat { r.width - 10 }

    static func drawMap(_ r: NSRect, spot: BodySpot?, tint: NSColor?) {
        // the table: padded top, paper roll down the middle, the pillow under the head
        let table = NSBezierPath(roundedRect: NSRect(x: r.minX + 0.5, y: 1.5, width: r.width - 1, height: 27), xRadius: 5, yRadius: 5)
        NSColor(srgbRed: 0.17, green: 0.21, blue: 0.30, alpha: 1).setFill(); table.fill()
        NSColor(srgbRed: 0.30, green: 0.38, blue: 0.52, alpha: 1).setStroke(); table.lineWidth = 1; table.stroke()
        NSColor.white.withAlphaComponent(0.10).setFill()
        NSRect(x: r.minX + 10, y: 8, width: r.width - 12, height: 14).fill()
        NSColor(srgbRed: 0.80, green: 0.84, blue: 0.94, alpha: 0.85).setFill()
        NSBezierPath(roundedRect: NSRect(x: r.minX + 2.5, y: 7, width: 9, height: 16), xRadius: 3, yRadius: 3).fill()

        let L = bodyLength(r), x0 = r.minX + 5, cy = r.midY
        let h = L / 7.5
        func X(_ k: CGFloat) -> CGFloat { x0 + k * h }
        let skin = NSColor(srgbRed: 0.96, green: 0.79, blue: 0.67, alpha: 1)
        let skinEdge = NSColor(srgbRed: 0.70, green: 0.45, blue: 0.38, alpha: 1)
        // legs and feet (feet up: seen as ovals, turned out a little)
        for s in [-1.0, 1.0] as [CGFloat] {
            let leg = smoothPath([CGPoint(x: X(3.55), y: cy + s * 0.08 * h), CGPoint(x: X(3.75), y: cy + s * 0.78 * h),
                                  CGPoint(x: X(5.5), y: cy + s * 0.62 * h), CGPoint(x: X(7.1), y: cy + s * 0.50 * h),
                                  CGPoint(x: X(7.2), y: cy + s * 0.30 * h), CGPoint(x: X(5.5), y: cy + s * 0.20 * h),
                                  CGPoint(x: X(4.2), y: cy + s * 0.06 * h)], closed: true)
            skin.setFill(); leg.fill()
            skinEdge.withAlphaComponent(0.6).setStroke(); leg.lineWidth = 0.5; leg.stroke()
            let foot = NSBezierPath(ovalIn: NSRect(x: X(7.05), y: cy + s * 0.42 * h - 1.6, width: 0.42 * h, height: 3.2))
            skin.setFill(); foot.fill()
            skinEdge.withAlphaComponent(0.6).setStroke(); foot.lineWidth = 0.5; foot.stroke()
        }
        // arms along the sides
        for s in [-1.0, 1.0] as [CGFloat] {
            let arm = smoothPath([CGPoint(x: X(1.3), y: cy + s * 0.92 * h), CGPoint(x: X(1.5), y: cy + s * 1.22 * h),
                                  CGPoint(x: X(3.0), y: cy + s * 1.14 * h), CGPoint(x: X(4.15), y: cy + s * 1.05 * h),
                                  CGPoint(x: X(4.5), y: cy + s * 0.95 * h), CGPoint(x: X(4.1), y: cy + s * 0.84 * h),
                                  CGPoint(x: X(3.0), y: cy + s * 0.86 * h), CGPoint(x: X(1.8), y: cy + s * 0.84 * h)], closed: true)
            skin.setFill(); arm.fill()
            skinEdge.withAlphaComponent(0.6).setStroke(); arm.lineWidth = 0.5; arm.stroke()
        }
        // the torso in a light gown, the neck
        let torso = smoothPath([CGPoint(x: X(1.2), y: cy - 0.55 * h), CGPoint(x: X(1.42), y: cy - 0.88 * h), CGPoint(x: X(2.2), y: cy - 0.80 * h),
                                CGPoint(x: X(2.75), y: cy - 0.62 * h), CGPoint(x: X(3.4), y: cy - 0.80 * h), CGPoint(x: X(3.95), y: cy - 0.70 * h),
                                CGPoint(x: X(3.95), y: cy + 0.70 * h), CGPoint(x: X(3.4), y: cy + 0.80 * h), CGPoint(x: X(2.75), y: cy + 0.62 * h),
                                CGPoint(x: X(2.2), y: cy + 0.80 * h), CGPoint(x: X(1.42), y: cy + 0.88 * h), CGPoint(x: X(1.2), y: cy + 0.55 * h)], closed: true)
        NSColor(srgbRed: 0.60, green: 0.78, blue: 0.96, alpha: 1).setFill(); torso.fill()
        NSColor(srgbRed: 0.34, green: 0.50, blue: 0.72, alpha: 1).setStroke(); torso.lineWidth = 0.5; torso.stroke()
        skin.setFill()
        NSBezierPath(roundedRect: NSRect(x: X(0.92), y: cy - 0.26 * h, width: 0.42 * h, height: 0.52 * h), xRadius: 1, yRadius: 1).fill()
        // the organs, faint through the gown: lungs, heart (to her left, up), liver (her right), stomach, the gut, bladder
        let organs: [(NSBezierPath, NSColor)] = [
            (NSBezierPath(ovalIn: NSRect(x: X(1.55), y: cy - 0.70 * h, width: 0.95 * h, height: 0.55 * h)), NSColor(srgbRed: 1, green: 0.55, blue: 0.68, alpha: 0.75)),
            (NSBezierPath(ovalIn: NSRect(x: X(1.55), y: cy + 0.10 * h, width: 0.95 * h, height: 0.58 * h)), NSColor(srgbRed: 1, green: 0.55, blue: 0.68, alpha: 0.75)),
            (NSBezierPath(ovalIn: NSRect(x: X(2.05), y: cy - 0.42 * h, width: 0.48 * h, height: 0.46 * h)), NSColor(srgbRed: 0.92, green: 0.15, blue: 0.24, alpha: 0.9)),
            (NSBezierPath(ovalIn: NSRect(x: X(2.55), y: cy + 0.02 * h, width: 0.50 * h, height: 0.62 * h)), NSColor(srgbRed: 0.62, green: 0.25, blue: 0.22, alpha: 0.7)),
            (NSBezierPath(ovalIn: NSRect(x: X(2.55), y: cy - 0.58 * h, width: 0.48 * h, height: 0.44 * h)), NSColor(srgbRed: 1, green: 0.68, blue: 0.45, alpha: 0.8)),
            (NSBezierPath(ovalIn: NSRect(x: X(3.0), y: cy - 0.48 * h, width: 0.62 * h, height: 0.96 * h)), NSColor(srgbRed: 0.98, green: 0.62, blue: 0.50, alpha: 0.55)),
            (NSBezierPath(ovalIn: NSRect(x: X(3.68), y: cy - 0.16 * h, width: 0.22 * h, height: 0.32 * h)), NSColor(srgbRed: 0.98, green: 0.88, blue: 0.45, alpha: 0.8)),
        ]
        for (p, c) in organs { c.setFill(); p.fill() }
        // the head on the pillow: hair round the crown, closed eyes, a small smile
        let head = NSBezierPath(ovalIn: NSRect(x: X(0), y: cy - 0.42 * h, width: 0.98 * h, height: 0.84 * h))
        NSColor(srgbRed: 0.36, green: 0.22, blue: 0.16, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: X(-0.12), y: cy - 0.50 * h, width: 0.80 * h, height: 1.0 * h)).fill()
        skin.setFill(); head.fill()
        NSColor(srgbRed: 0.36, green: 0.22, blue: 0.16, alpha: 1).setFill()
        let fringe = NSBezierPath()
        fringe.appendArc(withCenter: CGPoint(x: X(0.47), y: cy), radius: 0.44 * h, startAngle: 112, endAngle: 248)
        fringe.close(); fringe.fill()
        ink.setStroke()
        for s in [-1.0, 1.0] as [CGFloat] {
            let e = NSBezierPath()
            e.move(to: CGPoint(x: X(0.44), y: cy + s * 0.13 * h - 0.7)); e.line(to: CGPoint(x: X(0.44), y: cy + s * 0.13 * h + 0.7))
            e.lineWidth = 0.7; e.lineCapStyle = .round; e.stroke()
        }
        let smile = NSBezierPath()
        smile.appendArc(withCenter: CGPoint(x: X(0.72), y: cy), radius: 0.9, startAngle: -60, endAngle: 60)
        smile.lineWidth = 0.6; smile.stroke()

        // where the traveller is
        guard let spot, let tint else { return }
        let p = mapPoint(spot, in: r)
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let halo = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [tint.withAlphaComponent(0.85).cgColor, tint.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
        g.drawRadialGradient(halo, startCenter: p, startRadius: 0, endCenter: p, endRadius: 6.5, options: [])
        tint.setFill()
        NSBezierPath(ovalIn: NSRect(x: p.x - 2.1, y: p.y - 2.1, width: 4.2, height: 4.2)).fill()
        NSColor.white.setStroke()
        let ring = NSBezierPath(ovalIn: NSRect(x: p.x - 2.1, y: p.y - 2.1, width: 4.2, height: 4.2))
        ring.lineWidth = 0.8; ring.stroke()
    }

    // MARK: A journey

    private static func drawJourney(_ m: AnatomyModel, at t: Double, strip: AnatomyStrip) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let j = m.current, n = j.stops.count
        let layout = strip.layout
        let p = m.position(at: t)
        let st = strip.state(at: p)
        let cam = st.camera
        // the stop the words and the light are for: the nearer one while gliding
        let shown = min(max(Int(p.rounded()), 0), n)
        let frac = p - floor(p)
        let gliding = m.glideProgress(at: t) < 1
        let wordsAlpha: CGFloat = gliding ? CGFloat(min(1, abs(frac - 0.5) * 2.4)) : 1

        g.saveGState()
        NSBezierPath(rect: layout.scene).addClip()
        // the diagrams in view
        let litGroup = shown < n ? strip.group(of: shown) : -1
        for (gi, grp) in strip.groups.enumerated() {
            let x = grp.x - cam
            guard x < layout.width, grp.textX + grp.textWidth - cam > layout.scene.minX else { continue }
            let lit = gi == litGroup ? j.stops[shown].part : nil
            AnatomyDiagrams.draw(grp.diagram, lit: lit, mute: gi == litGroup ? 0.38 : 0.58, at: CGPoint(x: x, y: AnatomyStrip.artTop))
            // words: the stop's name and fact beside its diagram; other diagrams carry the name she meets next/last
            if gi == litGroup {
                let s = j.stops[shown]
                text(s.name, at: CGPoint(x: grp.textX - cam, y: 2), nameFont, Palette.text.withAlphaComponent(wordsAlpha))
                text(s.fact, at: CGPoint(x: grp.textX - cam, y: 15), factFont, NSColor.white.withAlphaComponent(0.82 * wordsAlpha))
            } else {
                let ahead = litGroup >= 0 && gi > litGroup
                let i = ahead ? grp.stops.lowerBound : grp.stops.upperBound - 1
                text(j.stops[i].name, at: CGPoint(x: grp.textX - cam, y: 3), captionFont, NSColor.white.withAlphaComponent(0.34))
            }
        }
        // the finish card
        let fx = strip.finishX - cam
        if fx - badgeRadius < layout.width {
            drawFinish(j, at: CGPoint(x: fx, y: 14.5), layout: layout, cheer: m.cheerAge(at: t), alpha: shown == n ? wordsAlpha : 0.35, recap: shown == n)
        }
        // the traveller (a trail while it glides)
        let look = blendedLook(j, p)
        var tp = travellerCentre(CGPoint(x: st.traveller.x - cam, y: st.traveller.y))
        if gliding { tp.y = max(5.2, tp.y - CGFloat(sin(.pi * frac)) * 2.2) }
        if let a = m.cheerAge(at: t), a < AnatomyModel.cheerTime { tp.y -= CGFloat(abs(sin(a * .pi * 3))) * 2.5 * CGFloat(1 - a / AnatomyModel.cheerTime) }
        if gliding {
            let back = strip.state(at: max(-1, p - 0.12))
            for k in 1...3 {
                let by = travellerCentre(back.traveller).y
                let q = CGPoint(x: tp.x + (back.traveller.x - back.camera - tp.x) * CGFloat(k) / 3, y: tp.y + (by - tp.y) * CGFloat(k) / 3)
                look.color.withAlphaComponent(0.22 / CGFloat(k)).setFill()
                NSBezierPath(ovalIn: NSRect(x: q.x - 3, y: q.y - 3, width: 6, height: 6)).fill()
            }
        }
        drawTraveller(look.look, look.color, at: tp, happy: shown == n || !gliding)
        if let a = m.cheerAge(at: t), a < AnatomyModel.cheerTime { drawSparkles(around: tp, age: a, tint: j.tint) }
        // soft edges where the strip runs under the map and off the bar
        fade(NSRect(x: layout.scene.minX, y: 0, width: 8, height: 30), leftToRight: true)
        fade(NSRect(x: layout.width - 36, y: 0, width: 36, height: 30), leftToRight: false)
        g.restoreGState()

        drawTrack(j, position: p, layout: layout)
        let spot = spotAt(j, p)
        drawMap(layout.map, spot: spot, tint: j.tint)
    }

    /// The traveller's look at a fractional position: its colour blends on the way to a stop that changes it.
    static func blendedLook(_ j: AnatomyJourney, _ p: Double) -> (look: TravellerLook, color: NSColor) {
        let n = j.stops.count
        let lo = min(max(Int(floor(p)), 0), n - 1), hi = min(max(Int(ceil(p)), 0), n - 1)
        let f = CGFloat(min(max(p - floor(p), 0), 1))
        let a = j.stops[lo].look, b = j.stops[hi].look
        let c = lookColor(a).blended(withFraction: p < 0 ? 0 : f, of: lookColor(b)) ?? lookColor(b)
        return (f < 0.5 || p < 0 ? a : b, c)
    }

    static func spotAt(_ j: AnatomyJourney, _ p: Double) -> BodySpot {
        let n = j.stops.count
        let lo = min(max(Int(floor(p)), 0), n - 1), hi = min(max(Int(ceil(p)), 0), n - 1)
        let f = CGFloat(min(max(p - floor(p), 0), 1))
        let a = j.stops[lo].spot, b = j.stops[hi].spot
        return BodySpot(u: a.u + (b.u - a.u) * f, v: a.v + (b.v - a.v) * f)
    }

    private static func fade(_ r: NSRect, leftToRight: Bool) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [bg.cgColor, bg.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
        g.saveGState()
        NSBezierPath(rect: r).addClip()
        g.drawLinearGradient(grad, start: CGPoint(x: leftToRight ? r.minX : r.maxX, y: 0), end: CGPoint(x: leftToRight ? r.maxX : r.minX, y: 0), options: [])
        g.restoreGState()
    }

    // MARK: The route line

    private static func drawTrack(_ j: AnatomyJourney, position p: Double, layout: AnatomyLayout) {
        let n = j.stops.count
        let y = layout.trackY
        let line = NSBezierPath()
        line.move(to: CGPoint(x: layout.trackFrom, y: y)); line.line(to: CGPoint(x: layout.trackTo, y: y))
        line.lineWidth = 0.8
        NSColor.white.withAlphaComponent(0.16).setStroke(); line.stroke()
        let reached = CGFloat(min(max(p, 0), Double(n - 1)))
        let done = NSBezierPath()
        done.move(to: CGPoint(x: layout.trackFrom, y: y)); done.line(to: CGPoint(x: layout.trackX(Double(reached), count: n), y: y))
        done.lineWidth = 1.1
        j.tint.withAlphaComponent(0.75).setStroke(); done.stroke()
        for i in 0..<n {
            let x = layout.trackX(Double(i), count: n)
            let r: CGFloat = 1.25
            let dot = NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
            if Double(i) <= p + 1e-6 {
                lookColor(j.stops[i].look).setFill(); dot.fill()
            } else {
                bg.setFill(); dot.fill()
                NSColor.white.withAlphaComponent(0.38).setStroke(); dot.lineWidth = 0.6; dot.stroke()
            }
        }
        // where she is now
        if p >= 0 && p <= Double(n - 1) + 1e-6 {
            let x = layout.trackX(p, count: n)
            guard let g = NSGraphicsContext.current?.cgContext else { return }
            let c = CGPoint(x: x, y: y)
            let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [j.tint.withAlphaComponent(0.9).cgColor, j.tint.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
            g.drawRadialGradient(glow, startCenter: c, startRadius: 0, endCenter: c, endRadius: 4.5, options: [])
            NSColor.white.setFill()
            NSBezierPath(ovalIn: NSRect(x: x - 1.6, y: y - 1.6, width: 3.2, height: 3.2)).fill()
        }
    }

    // MARK: The finish card

    static let finishTitle = "Journey complete ✓"
    static let finishFont = NSFont.systemFont(ofSize: 10, weight: .semibold)

    struct FinishLayout {
        var lines: [String]
        var font: NSFont
        /// The title on its own line above one recap line; else "Journey" / "complete ✓" beside two recap lines.
        var titleAbove: Bool
        /// The ✓ badge before the words (dropped only when a narrow bar needs its room).
        var badge: Bool
        /// Where the words start, on the bar, with the card at the anchor.
        var textX: CGFloat
        var lineX: CGFloat
    }

    static let titleColumn = max(width("Journey", finishFont), width("complete ✓", finishFont)) + 10

    /// How the recap is set at the finish for a bar this wide: one line under the title if it fits, else two lines
    /// beside the title, else the same without the badge; 8 pt down to 7 pt.
    static func finishLayout(_ j: AnatomyJourney, layout: AnatomyLayout) -> FinishLayout {
        let anchor = layout.scene.minX + 12
        let recap = j.recap
        let parts = recap.components(separatedBy: " → ")
        for badge in [true, false] {
            let x0 = anchor + (badge ? 2 * badgeRadius + 8 : 0)
            let room = layout.width - 8 - x0
            for size in stride(from: 8.0, through: 7.0, by: -0.5) as StrideThrough<CGFloat> {
                let f = NSFont.systemFont(ofSize: size, weight: .regular)
                if badge, width(recap, f) <= room { return FinishLayout(lines: [recap], font: f, titleAbove: true, badge: true, textX: x0, lineX: x0) }
            }
            let room2 = room - titleColumn
            for size in stride(from: 8.0, through: 7.0, by: -0.5) as StrideThrough<CGFloat> {
                let f = NSFont.systemFont(ofSize: size, weight: .regular)
                // the most even split that fits
                let cuts = (1..<parts.count).sorted { abs($0 - parts.count / 2) < abs($1 - parts.count / 2) }
                for cut in cuts {
                    let a = parts[..<cut].joined(separator: " → ") + " →", b = parts[cut...].joined(separator: " → ")
                    if width(a, f) <= room2 && width(b, f) <= room2 {
                        return FinishLayout(lines: [a, b], font: f, titleAbove: false, badge: badge, textX: x0, lineX: x0 + titleColumn)
                    }
                }
            }
        }
        let x0 = anchor + 2 * badgeRadius + 8
        return FinishLayout(lines: [recap], font: NSFont.systemFont(ofSize: 7, weight: .regular), titleAbove: true, badge: true, textX: x0, lineX: x0)
    }

    /// The finish card: the badge, the title and (once she is there) the route in short.
    private static func drawFinish(_ j: AnatomyJourney, at c: CGPoint, layout: AnatomyLayout, cheer: Double?, alpha: CGFloat, recap: Bool) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let f = finishLayout(j, layout: layout)
        // c is where the badge's centre is (it is where the traveller lands, badge or not)
        let dx = c.x - (layout.scene.minX + 12 + badgeRadius)
        if f.badge {
            let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [j.tint.withAlphaComponent(0.55 * alpha).cgColor, j.tint.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
            g.drawRadialGradient(glow, startCenter: c, startRadius: 0, endCenter: c, endRadius: badgeRadius + 6, options: [])
            let badge = NSBezierPath(ovalIn: NSRect(x: c.x - badgeRadius, y: c.y - badgeRadius, width: 2 * badgeRadius, height: 2 * badgeRadius))
            j.tint.withAlphaComponent(0.25 * alpha).setFill(); badge.fill()
            j.tint.withAlphaComponent(alpha).setStroke(); badge.lineWidth = 1.2; badge.stroke()
        }
        let x = f.textX + dx, lx = f.lineX + dx
        if !recap {
            text(finishTitle, at: CGPoint(x: x, y: 3), captionFont, NSColor.white.withAlphaComponent(alpha))
            return
        }
        if f.titleAbove {
            text(finishTitle, at: CGPoint(x: x, y: 2), finishFont, Palette.text.withAlphaComponent(alpha))
            text(f.lines[0], at: CGPoint(x: lx, y: 15.2), f.font, NSColor.white.withAlphaComponent(0.8 * alpha))
        } else {
            text("Journey", at: CGPoint(x: x, y: 2.5), finishFont, Palette.text.withAlphaComponent(alpha))
            text("complete ✓", at: CGPoint(x: x, y: 13.5), finishFont, Palette.text.withAlphaComponent(alpha))
            text(f.lines[0], at: CGPoint(x: lx, y: 4), f.font, NSColor.white.withAlphaComponent(0.8 * alpha))
            text(f.lines[1], at: CGPoint(x: lx, y: 14.5), f.font, NSColor.white.withAlphaComponent(0.8 * alpha))
        }
    }

    private static func drawSparkles(around c: CGPoint, age a: Double, tint: NSColor) {
        let k = CGFloat(a / AnatomyModel.cheerTime)
        for i in 0..<8 {
            let ang = CGFloat(i) * .pi / 4 + 0.3
            let r = 5 + 9 * k
            let p = CGPoint(x: c.x + cos(ang) * r, y: c.y + sin(ang) * r * 0.8)
            let s = 1.8 * (1 - k)
            (i % 2 == 0 ? tint : NSColor(srgbRed: 1, green: 0.86, blue: 0.35, alpha: 1)).withAlphaComponent(1 - k).setFill()
            let star = NSBezierPath()
            star.move(to: CGPoint(x: p.x, y: p.y - s)); star.line(to: CGPoint(x: p.x + s * 0.3, y: p.y - s * 0.3))
            star.line(to: CGPoint(x: p.x + s, y: p.y)); star.line(to: CGPoint(x: p.x + s * 0.3, y: p.y + s * 0.3))
            star.line(to: CGPoint(x: p.x, y: p.y + s)); star.line(to: CGPoint(x: p.x - s * 0.3, y: p.y + s * 0.3))
            star.line(to: CGPoint(x: p.x - s, y: p.y)); star.line(to: CGPoint(x: p.x - s * 0.3, y: p.y - s * 0.3))
            star.close(); star.fill()
        }
    }

    // MARK: The traveller

    static func lookColor(_ l: TravellerLook) -> NSColor {
        switch l {
        case .bloodBlue: return NSColor(srgbRed: 0.42, green: 0.48, blue: 1.00, alpha: 1)
        case .bloodRed, .oxygenInBlood: return NSColor(srgbRed: 1.00, green: 0.24, blue: 0.30, alpha: 1)
        case .bolus: return NSColor(srgbRed: 0.86, green: 0.62, blue: 0.36, alpha: 1)
        case .chyme: return NSColor(srgbRed: 0.95, green: 0.82, blue: 0.50, alpha: 1)
        case .stool: return NSColor(srgbRed: 0.66, green: 0.42, blue: 0.22, alpha: 1)
        case .oxygen: return NSColor(srgbRed: 1.00, green: 0.36, blue: 0.36, alpha: 1)
        case .impulse: return NSColor(srgbRed: 1.00, green: 0.88, blue: 0.30, alpha: 1)
        case .filtrate: return NSColor(srgbRed: 0.55, green: 0.86, blue: 1.00, alpha: 1)
        case .urine: return NSColor(srgbRed: 1.00, green: 0.88, blue: 0.40, alpha: 1)
        case .photon: return NSColor(srgbRed: 1.00, green: 0.97, blue: 0.70, alpha: 1)
        case .signal: return NSColor(srgbRed: 0.75, green: 1.00, blue: 0.55, alpha: 1)
        case .sound: return NSColor(srgbRed: 1.00, green: 0.56, blue: 0.82, alpha: 1)
        }
    }

    static let travellerRadius: CGFloat = 3.7

    /// Where the traveller is drawn for an anchor: kept fully inside the bar and above the route line.
    static func travellerCentre(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x, y: min(max(p.y, 5.2), 23.4))
    }

    /// The little traveller, centred at c (about 7.5 pt across), with a face.
    static func drawTraveller(_ look: TravellerLook, _ color: NSColor, at c: CGPoint, happy: Bool) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let r = travellerRadius
        g.saveGState()
        g.setShadow(offset: .zero, blur: 3, color: color.withAlphaComponent(0.9).cgColor)
        switch look {
        case .bloodBlue, .bloodRed, .oxygenInBlood:
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r * 0.92, width: 2 * r, height: 2 * r * 0.92)).fill()
            g.restoreGState(); g.saveGState()
            (color.blended(withFraction: 0.3, of: .black) ?? color).setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - r * 0.5, y: c.y - r * 0.42, width: r, height: r * 0.84)).fill()
            if look == .oxygenInBlood {
                for dx in [-1.0, 1.0] as [CGFloat] {
                    NSColor(srgbRed: 1, green: 0.95, blue: 0.6, alpha: 1).setFill()
                    NSBezierPath(ovalIn: NSRect(x: c.x + r * 0.7 + dx * 0.9 - 1.1, y: c.y - r - 0.6, width: 2.2, height: 2.2)).fill()
                }
            }
        case .bolus, .chyme, .stool:
            color.setFill()
            let blob = smoothPath((0..<8).map { k -> CGPoint in
                let a = CGFloat(k) / 8 * 2 * .pi
                let rr = r * (look == .chyme ? (k % 2 == 0 ? 1.06 : 0.92) : (k % 3 == 0 ? 1.05 : 0.97))
                return CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr * 0.92)
            }, closed: true)
            blob.fill()
            g.restoreGState(); g.saveGState()
            (color.blended(withFraction: 0.35, of: .white) ?? color).setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - r * 0.55, y: c.y - r * 0.75, width: r * 0.7, height: r * 0.45)).fill()
        case .oxygen:
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - r * 0.25 - 2.9, y: c.y - 2.9 - 1.4, width: 5.8, height: 5.8)).fill()
            NSBezierPath(ovalIn: NSRect(x: c.x - r * 0.95, y: c.y - r * 0.9 + 0.6, width: 2 * r * 0.9, height: 2 * r * 0.9)).fill()
            g.restoreGState(); g.saveGState()
            NSColor.white.withAlphaComponent(0.5).setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - r * 0.6, y: c.y - r * 0.5, width: 2, height: 1.4)).fill()
        case .impulse, .signal:
            color.setFill()
            let star = NSBezierPath()
            for k in 0..<12 {
                let a = CGFloat(k) / 12 * 2 * .pi - .pi / 2
                let rr = k % 2 == 0 ? r * 1.2 : r * 0.78
                let p = CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr)
                if k == 0 { star.move(to: p) } else { star.line(to: p) }
            }
            star.close(); star.fill()
        case .filtrate, .urine:
            color.setFill()
            let drop = NSBezierPath()
            drop.move(to: CGPoint(x: c.x, y: c.y - r * 1.35))
            drop.curve(to: CGPoint(x: c.x + r * 0.95, y: c.y + r * 0.2), controlPoint1: CGPoint(x: c.x + r * 0.4, y: c.y - r * 0.7), controlPoint2: CGPoint(x: c.x + r * 0.95, y: c.y - r * 0.4))
            drop.curve(to: CGPoint(x: c.x - r * 0.95, y: c.y + r * 0.2), controlPoint1: CGPoint(x: c.x + r * 0.95, y: c.y + r * 1.25), controlPoint2: CGPoint(x: c.x - r * 0.95, y: c.y + r * 1.25))
            drop.curve(to: CGPoint(x: c.x, y: c.y - r * 1.35), controlPoint1: CGPoint(x: c.x - r * 0.95, y: c.y - r * 0.4), controlPoint2: CGPoint(x: c.x - r * 0.4, y: c.y - r * 0.7))
            drop.fill()
            g.restoreGState(); g.saveGState()
            NSColor.white.withAlphaComponent(0.6).setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - r * 0.6, y: c.y - r * 0.3, width: 1.4, height: 2)).fill()
        case .photon:
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - r * 0.9, y: c.y - r * 0.9, width: 1.8 * r, height: 1.8 * r)).fill()
            g.restoreGState(); g.saveGState()
            let wave = NSBezierPath()
            for k in 0...12 {
                let x = c.x - r - CGFloat(k) * 0.7
                let p = CGPoint(x: x, y: c.y + sin(CGFloat(k) * 0.9) * 1.3)
                if k == 0 { wave.move(to: p) } else { wave.line(to: p) }
            }
            wave.lineWidth = 0.7
            color.withAlphaComponent(0.8).setStroke(); wave.stroke()
        case .sound:
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - r * 0.9, y: c.y - r * 0.9, width: 1.8 * r, height: 1.8 * r)).fill()
            g.restoreGState(); g.saveGState()
            for k in 1...2 {
                let arc = NSBezierPath()
                arc.appendArc(withCenter: c, radius: r * 0.9 + CGFloat(k) * 1.6, startAngle: -40, endAngle: 40)
                arc.lineWidth = 0.7
                color.withAlphaComponent(0.9 - 0.3 * CGFloat(k)).setStroke(); arc.stroke()
            }
        }
        g.restoreGState()
        // the face
        let eyeY = c.y - 0.55
        ink.setFill()
        for s in [-1.0, 1.0] as [CGFloat] {
            NSBezierPath(ovalIn: NSRect(x: c.x + s * 1.2 - 0.5, y: eyeY - 0.6, width: 1.0, height: 1.2)).fill()
        }
        let mouth = NSBezierPath()
        mouth.move(to: CGPoint(x: c.x - 1.05, y: c.y + 0.9))
        mouth.curve(to: CGPoint(x: c.x + 1.05, y: c.y + 0.9), controlPoint1: CGPoint(x: c.x - 0.5, y: c.y + (happy ? 2.0 : 1.4)),
                    controlPoint2: CGPoint(x: c.x + 0.5, y: c.y + (happy ? 2.0 : 1.4)))
        mouth.lineWidth = 0.65
        mouth.lineCapStyle = .round
        ink.setStroke(); mouth.stroke()
    }
}
