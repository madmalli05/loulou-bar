import Cocoa

// ===========================================================================
// The textbook diagrams of the anatomy journeys, at the bar's real size: every diagram is 25 pt tall (drawn from
// y = 2), TOP-DOWN, in its own box starting at x = 0. A stop lights ONE part (a glow and a white rim); the other parts
// are muted toward the background so the lit one reads at a glance. Pure drawing: a diagram, a lit part, pixels out.
//
// Orientation is real: frontal views show the patient's right on the viewer's LEFT (the heart's right side, the
// caecum, the right main bronchus); the visual pathway is the base of the brain seen from below with the eyes at the
// left (so the patient's left is at the top, as on the mini map); sagittal views face left.
// ===========================================================================

/// Draws a diagram's shapes: the lit part bright with a glow and a white rim, the rest muted.
struct AnatomyPen {
    /// The part that glows (nil: none, the whole diagram is muted).
    let lit: Int?
    /// How far unlit parts fade toward the background (0 = full colour).
    let mute: CGFloat

    func isLit(_ parts: [Int]) -> Bool { lit.map { parts.contains($0) } ?? false }

    func color(_ c: NSColor, _ parts: [Int]) -> NSColor {
        isLit(parts) ? c : (c.blended(withFraction: mute, of: AnatomyArt.bg) ?? c)
    }

    func fill(_ p: NSBezierPath, _ c: NSColor, _ parts: Int...) {
        guard isLit(parts), let g = NSGraphicsContext.current?.cgContext else {
            color(c, parts).setFill(); p.fill(); return
        }
        let bright = c.blended(withFraction: 0.18, of: .white) ?? c
        g.saveGState()
        g.setShadow(offset: .zero, blur: 5, color: (c.blended(withFraction: 0.3, of: .white) ?? c).withAlphaComponent(0.95).cgColor)
        bright.setFill(); p.fill()
        g.restoreGState()
        bright.setFill(); p.fill()
        NSColor.white.withAlphaComponent(0.9).setStroke()
        let w = p.lineWidth
        p.lineWidth = 0.7
        p.stroke()
        p.lineWidth = w
    }

    /// A line (a vessel, a nerve, a tube): round caps; lit, it gets a white rim and a glow.
    func stroke(_ p: NSBezierPath, _ c: NSColor, _ width: CGFloat, _ parts: Int...) {
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        guard isLit(parts), let g = NSGraphicsContext.current?.cgContext else {
            p.lineWidth = width
            color(c, parts).setStroke(); p.stroke(); return
        }
        let bright = c.blended(withFraction: 0.18, of: .white) ?? c
        g.saveGState()
        g.setShadow(offset: .zero, blur: 5, color: (c.blended(withFraction: 0.3, of: .white) ?? c).withAlphaComponent(0.95).cgColor)
        p.lineWidth = width + 1.4
        NSColor.white.withAlphaComponent(0.9).setStroke(); p.stroke()
        g.restoreGState()
        p.lineWidth = width
        bright.setStroke(); p.stroke()
    }

    /// A thin detail line that is never lit on its own (folds, rings, fibres): muted with its part.
    func detail(_ p: NSBezierPath, _ c: NSColor, _ width: CGFloat, _ parts: Int...) {
        p.lineWidth = width
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        (isLit(parts) ? c : color(c, parts)).setStroke()
        p.stroke()
    }
}

// MARK: - Path helpers

private func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

/// A smooth curve through the points (Catmull-Rom), open or closed.
func smoothPath(_ pts: [CGPoint], closed: Bool = false) -> NSBezierPath {
    let path = NSBezierPath()
    guard pts.count > 1 else { return path }
    let n = pts.count
    func at(_ i: Int) -> CGPoint {
        if closed { return pts[(i % n + n) % n] }
        return pts[min(max(i, 0), n - 1)]
    }
    path.move(to: pts[0])
    let segs = closed ? n : n - 1
    for i in 0..<segs {
        let p0 = at(i - 1), p1 = at(i), p2 = at(i + 1), p3 = at(i + 2)
        let c1 = P(p1.x + (p2.x - p0.x) / 6, p1.y + (p2.y - p0.y) / 6)
        let c2 = P(p2.x - (p3.x - p1.x) / 6, p2.y - (p3.y - p1.y) / 6)
        path.curve(to: p2, controlPoint1: c1, controlPoint2: c2)
    }
    if closed { path.close() }
    return path
}

private func poly(_ pts: [CGPoint], closed: Bool = true) -> NSBezierPath {
    let p = NSBezierPath()
    p.move(to: pts[0])
    for q in pts.dropFirst() { p.line(to: q) }
    if closed { p.close() }
    return p
}

private func oval(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> NSBezierPath {
    NSBezierPath(ovalIn: NSRect(x: cx - rx, y: cy - ry, width: 2 * rx, height: 2 * ry))
}

private func seg(_ a: CGPoint, _ b: CGPoint) -> NSBezierPath {
    let p = NSBezierPath(); p.move(to: a); p.line(to: b); return p
}

private func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: a)
}

/// Points along a polyline, every `step` pt (for haustra, rings, alveoli along a wall).
private func samples(_ pts: [CGPoint], step: CGFloat) -> [(CGPoint, CGVector)] {
    var out: [(CGPoint, CGVector)] = []
    var carry: CGFloat = 0
    for i in 0..<(pts.count - 1) {
        let a = pts[i], b = pts[i + 1]
        let len = hypot(b.x - a.x, b.y - a.y)
        guard len > 0 else { continue }
        let d = CGVector(dx: (b.x - a.x) / len, dy: (b.y - a.y) / len)
        var s = carry
        while s <= len {
            out.append((P(a.x + d.dx * s, a.y + d.dy * s), d))
            s += step
        }
        carry = s - len
    }
    return out
}

// MARK: - The diagrams

enum AnatomyDiagrams {

    static let height: CGFloat = 25

    // the textbook colours
    static let blueBlood  = rgb(0.36, 0.50, 0.98)
    static let redBlood   = rgb(0.96, 0.24, 0.30)
    static let myocardium = rgb(0.62, 0.17, 0.24)
    static let valve      = rgb(0.97, 0.95, 1.00)
    static let mucosa     = rgb(0.98, 0.64, 0.66)
    static let gutWall    = rgb(0.93, 0.50, 0.55)
    static let skin       = rgb(0.96, 0.78, 0.66)
    static let bone       = rgb(0.95, 0.91, 0.80)
    static let muscle     = rgb(0.86, 0.30, 0.36)
    static let sensory    = rgb(0.45, 0.72, 1.00)
    static let motor      = rgb(1.00, 0.44, 0.42)
    static let nerve      = rgb(1.00, 0.86, 0.42)
    static let grey       = rgb(0.56, 0.42, 0.60)
    static let white      = rgb(0.92, 0.90, 0.96)
    static let lung       = rgb(0.98, 0.66, 0.74)
    static let airway     = rgb(0.98, 0.80, 0.82)
    static let urine      = rgb(0.98, 0.88, 0.50)

    /// Each diagram's width (the height is always 25).
    static func width(_ d: Diagram) -> CGFloat {
        switch d {
        case .heart: return 42
        case .alveolus: return 44
        case .arteries: return 40
        case .capillaries: return 46
        case .veins: return 42
        case .head: return 36
        case .oesophagus: return 52
        case .stomach: return 58
        case .smallBowel: return 46
        case .colon: return 46
        case .analCanal: return 34
        case .airways: return 46
        case .acinus: return 52
        case .legBent, .legKick: return 50
        case .cord: return 64
        case .nmj: return 46
        case .nephron: return 54
        case .kidney: return 40
        case .bladder: return 36
        case .eye: return 46
        case .retina: return 46
        case .visualPath: return 96
        case .outerEar: return 44
        case .middleEar: return 50
        case .cochlea: return 52
        case .auditoryPath: return 92
        case .motorPath: return 96
        }
    }

    /// Where the traveller sits when `part` is lit, in the diagram's box.
    static func anchor(_ d: Diagram, _ part: Int) -> CGPoint {
        let table: [CGPoint]
        switch d {
        case .heart:
            table = [P(9, 4), P(9.5, 11.2), P(11.2, 12.9), P(13, 19.4), P(21.4, 7.9), P(25.4, 6.4),
                     P(39, 9.6), P(31, 10.2), P(29.8, 11.6), P(29.2, 19), P(16.9, 8.1), P(23.2, 2.4)]
        case .alveolus: table = [P(22, 19), P(23, 7.5)]
        case .arteries: table = [P(9, 12.5)]
        case .capillaries: table = [P(23, 12.5)]
        case .veins: table = [P(7, 12.5)]
        case .head: table = [P(10.5, 5.8), P(9.5, 11.3), P(21.7, 13), P(17.2, 20)]
        case .oesophagus: table = [P(25, 12.5)]
        case .stomach: table = [P(46, 12), P(23.5, 16.5), P(10.5, 20)]
        case .smallBowel: table = [P(24, 6.5), P(24, 18.5)]
        case .colon: table = [P(12.5, 19), P(6.5, 21.5), P(7, 11.5), P(22, 6), P(39.5, 10.5), P(32, 20), P(23.2, 22.5)]
        case .analCanal: table = [P(17, 16)]
        case .airways: table = [P(23, 4.5), P(20, 12.6), P(16.8, 18.2), P(15.5, 21.8)]
        case .acinus: table = [P(6, 12.5), P(16, 12.5), P(25, 9.4), P(33.5, 5.6), P(44, 4.8)]
        case .legBent, .legKick: table = [P(34.2, 13.6), P(14, 6.8), P(17, 6.6)]
        case .cord: table = [P(10, 14.4), P(26, 7.2), P(43.4, 14.6), P(43.6, 18.4), P(30, 18.6), P(8, 16.4), P(36.4, 12.4), P(43.4, 17.6)]
        case .nmj: table = [P(10, 6.5), P(28, 11), P(31, 19.5)]
        case .nephron: table = [P(3, 4.4), P(9.2, 6.6), P(13, 3.6), P(21.5, 4.4), P(28.5, 15), P(30.5, 23.4), P(32.5, 14), P(39, 5.6), P(47.5, 16)]
        case .kidney: table = [P(20.5, 8.2), P(27.5, 12.5), P(33.4, 21)]
        case .bladder: table = [P(18, 12)]
        case .eye: table = [P(10.4, 12.5), P(13.1, 12.5), P(15.5, 12.5), P(18.2, 12.5), P(27, 12.5)]
        case .retina: table = [P(10, 12.5), P(31, 12.5), P(9.5, 9.6)]
        case .visualPath: table = [P(15.5, 9.4), P(24.5, 12.5), P(35.5, 16.4), P(45.5, 19.8), P(64, 21.2), P(88, 18.6)]
        case .outerEar: table = [P(7, 9), P(22, 12)]
        case .middleEar: table = [P(9.3, 12.5), P(11.4, 7.5), P(17.6, 7.4), P(25, 13.5), P(30, 13.5)]
        case .cochlea: table = [P(11, 12.5), P(35, 21.3), P(37.4, 9.4)]
        case .auditoryPath: table = [P(15, 17.2), P(27, 16.8), P(36, 9.6), P(54, 8.8), P(66, 8.8), P(85, 7.2)]
        case .motorPath: table = [P(5, 7), P(16, 8.6), P(30, 9.8), P(50, 10.2), P(60.5, 10.2), P(71, 10.4), P(79, 12.5)]
        }
        return table.indices.contains(part) ? table[part] : P(width(d) / 2, height / 2)
    }

    /// How many parts a diagram has (the harness checks every stop's part exists).
    static func partCount(_ d: Diagram) -> Int {
        switch d {
        case .heart: return 12
        case .alveolus: return 2
        case .arteries, .capillaries, .veins, .oesophagus, .analCanal, .bladder: return 1
        case .head: return 4
        case .stomach: return 3
        case .smallBowel: return 2
        case .colon: return 7
        case .airways: return 4
        case .acinus: return 5
        case .legBent, .legKick: return 3
        case .cord: return 8
        case .nmj: return 3
        case .nephron: return 9
        case .kidney: return 3
        case .eye: return 5
        case .retina: return 3
        case .visualPath: return 6
        case .outerEar: return 2
        case .middleEar: return 5
        case .cochlea: return 3
        case .auditoryPath: return 6
        case .motorPath: return 7
        }
    }

    /// Draws diagram `d` with its box's top-left at `origin`.
    static func draw(_ d: Diagram, lit: Int?, mute: CGFloat, at origin: CGPoint) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.translateBy(x: origin.x, y: origin.y)
        let pen = AnatomyPen(lit: lit, mute: mute)
        switch d {
        case .heart: heart(pen)
        case .alveolus: alveolus(pen)
        case .arteries: arteries(pen)
        case .capillaries: capillaries(pen)
        case .veins: veins(pen)
        case .head: head(pen)
        case .oesophagus: oesophagus(pen)
        case .stomach: stomach(pen)
        case .smallBowel: smallBowel(pen)
        case .colon: colon(pen)
        case .analCanal: analCanal(pen)
        case .airways: airways(pen)
        case .acinus: acinus(pen)
        case .legBent: leg(pen, kicked: false)
        case .legKick: leg(pen, kicked: true)
        case .cord: cord(pen)
        case .nmj: nmj(pen)
        case .nephron: nephron(pen)
        case .kidney: kidney(pen)
        case .bladder: bladder(pen)
        case .eye: eye(pen)
        case .retina: retina(pen)
        case .visualPath: visualPath(pen)
        case .outerEar: outerEar(pen)
        case .middleEar: middleEar(pen)
        case .cochlea: cochlea(pen)
        case .auditoryPath: auditoryPath(pen)
        case .motorPath: motorPath(pen)
        }
        g.restoreGState()
    }

    // MARK: Circulation

    /// A frontal four-chamber heart: the right side (blue) on the viewer's left. The ascending aorta rises from the LV
    /// to the right of the pulmonary trunk (the patient's right) and arches over it; the RV's outflow crosses in front.
    private static func heart(_ pen: AnatomyPen) {
        let H = HeartPart.self
        // behind: the descending aorta, the right pulmonary artery, the pulmonary veins
        pen.stroke(smoothPath([P(30, 3.4), P(32.4, 6.5), P(33.2, 11)]), redBlood, 3.4, H.aorta.rawValue)
        pen.stroke(smoothPath([P(22.4, 6.4), P(17, 6.1), P(12.6, 6.6)]), blueBlood, 2.4, H.pt.rawValue)
        for (a, b) in [(P(41.6, 7.4), P(36, 8.8)), (P(41.6, 12.2), P(36, 11.4)), (P(40.6, 3.6), P(35.2, 7.8)), (P(41, 15.6), P(35.4, 12.6))] {
            pen.stroke(seg(a, b), redBlood, 1.7, H.pvs.rawValue)
        }
        // the venae cavae
        pen.stroke(seg(P(9, 0), P(9, 8.6)), blueBlood, 4, H.cavae.rawValue)
        pen.stroke(smoothPath([P(5.2, 25), P(5.6, 20), P(7, 15.5)]), blueBlood, 4.2, H.cavae.rawValue)
        // the muscle
        let body = smoothPath([P(4, 10.5), P(7.5, 7.4), P(13, 7.2), P(17.5, 8.6), P(23.5, 8.3), P(28, 6.6), P(34.5, 6.8),
                               P(38.2, 9.6), P(38.6, 14.6), P(35.6, 19.8), P(29.8, 24.2), P(25.2, 24.6), P(19, 23.4),
                               P(11.5, 21.6), P(5.6, 17.8), P(3.6, 14)], closed: true)
        pen.fill(body, myocardium)
        // the cavities: LV (with its outflow up to the aortic valve, behind the RV's), LA, RA, RV (with its infundibulum)
        let lv = smoothPath([P(16.6, 11.6), P(18.6, 11.6), P(21.6, 14.4), P(25.5, 15.2), P(31, 15.2), P(34.6, 15.8),
                             P(33.4, 18.8), P(29.4, 21.4), P(25.4, 21.4), P(23, 18.6), P(20.4, 15.6), P(17, 13)], closed: true)
        pen.fill(lv, redBlood, H.lv.rawValue)
        let la = smoothPath([P(25, 9.8), P(27.6, 7.9), P(32.2, 7.9), P(36, 9.4), P(36.4, 12.2), P(33, 13.9), P(27.4, 14),
                             P(25, 12.4)], closed: true)
        pen.fill(la, redBlood, H.la.rawValue)
        let ra = smoothPath([P(5, 10.8), P(7.4, 8.4), P(11.8, 8.2), P(15, 9.8), P(15.4, 13.4), P(12.4, 15.6), P(7.2, 15.6),
                             P(5, 13.6)], closed: true)
        pen.fill(ra, blueBlood, H.ra.rawValue)
        let rv = smoothPath([P(6.8, 17.4), P(11, 16.8), P(16, 16.8), P(18.6, 14.6), P(19.6, 11.6), P(21.8, 11.6),
                             P(21.4, 15.6), P(20.6, 19.2), P(18.6, 22), P(13, 21.4), P(8.4, 19.6)], closed: true)
        pen.fill(rv, blueBlood, H.rv.rawValue)
        // the great vessels: the ascending aorta and its arch with three branches, then the pulmonary trunk in front
        for (a, b) in [(P(19.5, 2.4), P(18.8, 0)), (P(23.2, 1.6), P(23.4, 0)), (P(26.8, 2), P(27.8, 0))] {
            pen.stroke(seg(a, b), redBlood, 1.3, H.aorta.rawValue)
        }
        pen.stroke(smoothPath([P(17.6, 11.4), P(16.8, 7), P(18.6, 3), P(23.4, 1.9), P(28.4, 2.6), P(30.4, 4)]), redBlood, 3.6, H.aorta.rawValue)
        pen.stroke(smoothPath([P(20.6, 11.4), P(21.6, 8.2), P(23.6, 6.2), P(28.4, 6.6)]), blueBlood, 3.2, H.pt.rawValue)
        // the valves: tricuspid and mitral (leaflets on chordae to a papillary muscle), pulmonary and aortic (cusps)
        let tv = NSBezierPath()
        tv.append(poly([P(7.6, 16.5), P(9.6, 19.2), P(10.6, 16.6)]))
        tv.append(poly([P(11.6, 16.6), P(13.2, 19.2), P(14.8, 16.6)]))
        pen.fill(tv, valve, H.tv.rawValue)
        let tvChords = NSBezierPath()
        for s in [P(9.6, 19.2), P(13.2, 19.2)] { tvChords.move(to: s); tvChords.line(to: P(11.6, 20.8)) }
        pen.detail(tvChords, valve, 0.45, H.tv.rawValue)
        let mv = NSBezierPath()
        mv.append(poly([P(26, 15.2), P(27.8, 18), P(29, 15.2)]))
        mv.append(poly([P(30, 15.2), P(31.8, 18), P(33.4, 15.4)]))
        pen.fill(mv, valve, H.mv.rawValue)
        let mvChords = NSBezierPath()
        for s in [P(27.8, 18), P(31.8, 18)] { mvChords.move(to: s); mvChords.line(to: P(29.8, 20.2)) }
        pen.detail(mvChords, valve, 0.45, H.mv.rawValue)
        func cusps(_ x0: CGFloat, _ y: CGFloat) -> NSBezierPath {
            let c = NSBezierPath()
            c.move(to: P(x0, y))
            for k in 0..<3 { let a = x0 + CGFloat(k) * 0.95; c.curve(to: P(a + 0.95, y), controlPoint1: P(a + 0.15, y + 1.1), controlPoint2: P(a + 0.8, y + 1.1)) }
            return c
        }
        pen.stroke(cusps(19.25, 11.3), valve, 0.8, H.pv.rawValue)
        pen.stroke(cusps(16.2, 11.7), valve, 0.8, H.av.rawValue)
    }

    /// Alveoli above a pulmonary capillary that runs from blue to red; O₂ in, CO₂ out.
    private static func alveolus(_ pen: AnatomyPen) {
        let A = AlveolusPart.self
        for (cx, cy, r) in [(11.5, 8.4, 6.6), (23.5, 7.4, 7.0), (35, 8.6, 6.2)] as [(CGFloat, CGFloat, CGFloat)] {
            pen.fill(oval(cx, cy, r, r * 0.92), lung, A.alveolus.rawValue)
            pen.fill(oval(cx, cy - 0.4, r - 1.6, r * 0.92 - 1.6), rgb(0.30, 0.12, 0.22), A.alveolus.rawValue)
        }
        // the capillary: a tube under them, blue on the left turning red on the right
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let cap = NSBezierPath(roundedRect: NSRect(x: 0, y: 15.6, width: 44, height: 7), xRadius: 3.5, yRadius: 3.5)
        let lit = pen.isLit([A.capillary.rawValue])
        if lit {
            g.saveGState()
            g.setShadow(offset: .zero, blur: 5, color: rgb(1, 0.5, 0.6, 0.9).cgColor)
            NSColor.white.setFill(); NSBezierPath(roundedRect: NSRect(x: -0.7, y: 14.9, width: 45.4, height: 8.4), xRadius: 4.2, yRadius: 4.2).fill()
            g.restoreGState()
        }
        g.saveGState()
        cap.addClip()
        let cols = [pen.color(blueBlood, [A.capillary.rawValue]), pen.color(redBlood, [A.capillary.rawValue])]
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cols.map(\.cgColor) as CFArray, locations: [0.2, 0.8])!
        g.drawLinearGradient(grad, start: P(0, 0), end: P(44, 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        g.restoreGState()
        // O₂ dots going down into the blood, CO₂ going up
        for x in [15.0, 27.5, 38.5] as [CGFloat] {
            pen.fill(oval(x, 13.2, 1.1, 1.1), rgb(1.0, 0.95, 0.6), A.capillary.rawValue)
            pen.detail(poly([P(x - 1, 14.4), P(x, 15.4), P(x + 1, 14.4)], closed: false), rgb(1.0, 0.95, 0.6), 0.5, A.capillary.rawValue)
        }
        for x in [7.0, 20.5, 31.5] as [CGFloat] {
            pen.fill(oval(x, 14.2, 0.95, 0.95), rgb(0.70, 0.72, 0.80), A.capillary.rawValue)
        }
    }

    /// An artery branching twice into arterioles, with rings of smooth muscle.
    private static func arteries(_ pen: AnatomyPen) {
        let v = VesselPart.vessel.rawValue
        let trunk = [P(0, 12.5), P(13, 12.5)]
        let branches: [[CGPoint]] = [[P(12, 12.5), P(19, 8), P(25, 6.5)], [P(12, 12.5), P(19, 17), P(25, 18.5)]]
        let twigs: [[CGPoint]] = [[P(24, 6.5), P(32, 3.4), P(40, 2.6)], [P(24, 6.5), P(32, 9), P(40, 10)],
                                  [P(24, 18.5), P(32, 16), P(40, 15)], [P(24, 18.5), P(32, 21.6), P(40, 22.4)]]
        for t in twigs { pen.stroke(smoothPath(t), redBlood, 1.8, v) }
        for b in branches { pen.stroke(smoothPath(b), redBlood, 3.2, v) }
        pen.stroke(smoothPath(trunk), redBlood, 5, v)
        // smooth muscle rings
        let ring = NSBezierPath()
        for x in stride(from: CGFloat(2), through: 11, by: 2.6) { ring.move(to: P(x, 10.2)); ring.line(to: P(x, 14.8)) }
        for t in twigs { for (p, d) in samples([t[1], t[2]], step: 2.6).dropFirst() {
            ring.move(to: P(p.x - d.dy * 1, p.y + d.dx * 1)); ring.line(to: P(p.x + d.dy * 1, p.y - d.dx * 1)) } }
        pen.detail(ring, rgb(0.62, 0.08, 0.16), 0.6, v)
        let shine = NSBezierPath()
        shine.move(to: P(1, 11.3)); shine.line(to: P(12, 11.3))
        pen.detail(shine, rgb(1, 0.62, 0.62), 0.6, v)
    }

    /// A capillary bed: an arteriole in (red), a mesh of capillaries among tissue cells, a venule out (blue).
    private static func capillaries(_ pen: AnatomyPen) {
        let v = VesselPart.vessel.rawValue
        for (x, y) in [(15.5, 6.6), (24, 3.6), (31.5, 6.4), (15.5, 18.4), (23.5, 21.6), (31.5, 18.6), (23.5, 12.5)] as [(CGFloat, CGFloat)] {
            pen.fill(oval(x, y, 2.6, 2.1), rgb(0.95, 0.86, 0.72, 0.5), v)
            pen.fill(oval(x + 0.3, y, 0.8, 0.8), rgb(0.62, 0.48, 0.66, 0.8), v)
        }
        let rows: [[CGPoint]] = [
            [P(8, 12.5), P(12, 9.8), P(19.5, 9.6), P(27.5, 9.8), P(35, 9.6), P(38, 12.5)],
            [P(8, 12.5), P(12, 15.2), P(19.5, 15.4), P(27.5, 15.2), P(35, 15.4), P(38, 12.5)],
            [P(10, 11), P(13, 3.2), P(24, 0.8), P(35, 3.2), P(37, 11)],
            [P(10, 14), P(13, 21.8), P(24, 24.2), P(35, 21.8), P(37, 14)],
            [P(19.5, 9.6), P(20, 4.2)], [P(27.5, 9.8), P(27.5, 3.8)], [P(19.5, 15.4), P(19.8, 21)], [P(27.5, 15.2), P(27.4, 21.2)],
        ]
        let mesh = NSBezierPath()
        for r in rows { mesh.append(smoothPath(r)) }
        if let g = NSGraphicsContext.current?.cgContext {
            if pen.isLit([v]) {
                g.saveGState()
                g.setShadow(offset: .zero, blur: 5, color: rgb(0.9, 0.6, 1, 0.9).cgColor)
                mesh.lineWidth = 2.6; NSColor.white.withAlphaComponent(0.9).setStroke(); mesh.stroke()
                g.restoreGState()
            }
            g.saveGState()
            g.addPath(mesh.cgPath); g.setLineWidth(1.3); g.setLineCap(.round); g.replacePathWithStrokedPath(); g.clip()
            let cols = [pen.color(redBlood, [v]), pen.color(rgb(0.70, 0.36, 0.80), [v]), pen.color(blueBlood, [v])]
            let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cols.map(\.cgColor) as CFArray, locations: [0, 0.5, 1])!
            g.drawLinearGradient(grad, start: P(10, 0), end: P(36, 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            g.restoreGState()
        }
        pen.stroke(seg(P(0, 12.5), P(9, 12.5)), redBlood, 3.4, v)
        pen.stroke(seg(P(37, 12.5), P(46, 12.5)), blueBlood, 3.8, v)
    }

    /// A vein with two pocket valves opening toward the heart (to the right), between skeletal muscles (the pump).
    private static func veins(_ pen: AnatomyPen) {
        let v = VesselPart.vessel.rawValue
        for y in [1.5, 20.0] as [CGFloat] {
            let m = NSBezierPath(roundedRect: NSRect(x: 2, y: y, width: 38, height: 3.6), xRadius: 1.8, yRadius: 1.8)
            pen.fill(m, rgb(0.70, 0.24, 0.30), -1)
            let stripes = NSBezierPath()
            for x in stride(from: 4.0, to: 39, by: 2.2) as StrideTo<CGFloat> { stripes.move(to: P(x, y + 0.5)); stripes.line(to: P(x, y + 3.1)) }
            pen.detail(stripes, rgb(0.52, 0.14, 0.20), 0.5, -1)
        }
        pen.fill(NSBezierPath(roundedRect: NSRect(x: 0, y: 8.4, width: 42, height: 8.2), xRadius: 3, yRadius: 3), blueBlood, v)
        pen.fill(NSBezierPath(rect: NSRect(x: 0, y: 9.8, width: 42, height: 5.4)), rgb(0.22, 0.30, 0.70), v)
        for x in [13.0, 29.0] as [CGFloat] {
            let flap = NSBezierPath()
            flap.append(poly([P(x - 3, 9.8), P(x + 3, 12.1), P(x - 3, 11.2)]))
            flap.append(poly([P(x - 3, 15.2), P(x + 3, 12.9), P(x - 3, 13.8)]))
            pen.fill(flap, valve, v)
        }
        let arrow = NSBezierPath()
        arrow.move(to: P(36, 11)); arrow.line(to: P(38.5, 12.5)); arrow.line(to: P(36, 14))
        pen.detail(arrow, rgb(0.75, 0.82, 1.0), 0.8, v)
    }

    // MARK: Head and gut

    /// A sagittal head and neck facing left: the nasal cavity with its conchae, the palate, the tongue, the pharynx
    /// behind, the epiglottis over the larynx, the oesophagus behind the trachea, the cervical spine.
    private static func head(_ pen: AnatomyPen) {
        let H = HeadPart.self
        let face = smoothPath([P(6.5, 0), P(4.2, 3.4), P(2, 6.6), P(4.6, 8.2), P(4.2, 9.8), P(4.8, 11.1), P(4.3, 12.6),
                               P(6, 15), P(5.6, 17.6), P(9.6, 19.6), P(12.8, 20.8), P(13.6, 25), P(33, 25), P(31.6, 17),
                               P(34, 9), P(33.2, 0)], closed: true)
        pen.fill(face, skin.blended(withFraction: 0.25, of: AnatomyArt.bg) ?? skin)
        // cervical vertebrae
        for y in stride(from: 6.0, to: 25, by: 3.2) as StrideTo<CGFloat> {
            pen.fill(NSBezierPath(roundedRect: NSRect(x: 26.2, y: y, width: 4.2, height: 2.6), xRadius: 0.8, yRadius: 0.8), bone)
        }
        // the nasal cavity, with three conchae
        let nasal = smoothPath([P(3.6, 6.8), P(6.6, 3), P(12, 2.2), P(17.6, 2.6), P(20, 4.6), P(20, 7.9), P(12, 8.4), P(4.8, 8)], closed: true)
        pen.fill(nasal, rgb(0.30, 0.14, 0.22), H.nasal.rawValue)
        let conchae = NSBezierPath()
        for (y, x0) in [(3.8, 9.5), (5.4, 8.5), (7.0, 9.0)] as [(CGFloat, CGFloat)] {
            conchae.append(smoothPath([P(17.4, y - 0.4), P(13, y - 0.2), P(x0, y + 0.5), P(x0 + 1.5, y + 0.9)]))
        }
        pen.detail(conchae, mucosa, 1.0, H.nasal.rawValue)
        // the hard palate and the soft palate with the uvula
        pen.stroke(seg(P(5.6, 8.9), P(15, 8.9)), bone, 1.1)
        pen.stroke(smoothPath([P(15, 8.9), P(17.4, 9.6), P(18.8, 11.6)]), mucosa, 1.2)
        // the mouth: lips, teeth, the tongue
        let tongue = smoothPath([P(6.2, 12.4), P(9, 10.5), P(13.6, 10), P(17.4, 11.4), P(18.4, 14.2), P(17.4, 16.4), P(13, 15.4),
                                 P(8, 14.2)], closed: true)
        pen.fill(tongue, rgb(0.95, 0.42, 0.50), H.mouth.rawValue)
        for r in [NSRect(x: 5.4, y: 9.5, width: 1.5, height: 1.5), NSRect(x: 5.4, y: 12.5, width: 1.5, height: 1.4)] {
            pen.fill(NSBezierPath(roundedRect: r, xRadius: 0.4, yRadius: 0.4), valve, H.mouth.rawValue)
        }
        pen.stroke(smoothPath([P(4.5, 9.4), P(5, 10.6), P(4.5, 11.4)]), rgb(0.85, 0.40, 0.45), 1.1, H.mouth.rawValue)
        pen.stroke(smoothPath([P(4.4, 12.2), P(5, 13), P(4.8, 14)]), rgb(0.85, 0.40, 0.45), 1.1, H.mouth.rawValue)
        // the pharynx: a tube behind them, nasopharynx to laryngopharynx
        let pharynx = smoothPath([P(20, 3.4), P(23.6, 3.4), P(24.8, 9), P(24.8, 17.5), P(23.8, 22.4), P(21, 22.4), P(20.2, 18),
                                  P(19, 15), P(19.3, 11.5), P(20.3, 8)], closed: true)
        pen.fill(pharynx, rgb(0.88, 0.42, 0.52), H.pharynx.rawValue)
        // the oesophagus behind, the larynx in front, the epiglottis over its inlet
        pen.stroke(seg(P(22.4, 22), P(22.4, 25.4)), gutWall, 2.6, H.pharynx.rawValue)
        let larynx = smoothPath([P(15.6, 17.2), P(19.4, 16.6), P(20.2, 21.4), P(19.4, 24.4), P(15.8, 24.6), P(14.6, 20.8)], closed: true)
        pen.fill(larynx, rgb(0.86, 0.60, 0.70), H.larynx.rawValue)
        pen.stroke(smoothPath([P(14.6, 17.6), P(14, 20.6), P(15, 23.2)]), bone, 1.0, H.larynx.rawValue)
        pen.stroke(seg(P(16.2, 20.5), P(19, 20.5)), valve, 0.9, H.larynx.rawValue)
        pen.stroke(smoothPath([P(18, 16.2), P(19.4, 14.6), P(20.3, 13)]), bone, 1.1, H.larynx.rawValue)
    }

    /// The oesophagus: a muscular tube, a peristaltic wave squeezing behind the bolus, then the diaphragm and the
    /// cardia of the stomach.
    private static func oesophagus(_ pen: AnatomyPen) {
        let t = TubePart.tube.rawValue
        // the wall narrows where the circular muscle contracts (x ~ 17)
        var top: [CGPoint] = [], bottom: [CGPoint] = []
        for x in stride(from: CGFloat(0), through: 46, by: 2) {
            let squeeze = 2.0 * exp(-pow((x - 17) / 4, 2))
            top.append(P(x, 7.4 + squeeze)); bottom.append(P(x, 17.6 - squeeze))
        }
        let w = NSBezierPath()
        w.move(to: top[0]); for p in top.dropFirst() { w.line(to: p) }
        for p in bottom.reversed() { w.line(to: p) }
        w.close()
        pen.fill(w, gutWall, t)
        var lt: [CGPoint] = [], lb: [CGPoint] = []
        for x in stride(from: CGFloat(0), through: 46, by: 2) {
            let squeeze = 2.9 * exp(-pow((x - 17) / 3.6, 2))
            let open = 1.2 * exp(-pow((x - 25) / 4.5, 2))
            lt.append(P(x, 10.4 + squeeze - open)); lb.append(P(x, 14.6 - squeeze + open))
        }
        let lumen = NSBezierPath()
        lumen.move(to: lt[0]); for p in lt.dropFirst() { lumen.line(to: p) }
        for p in lb.reversed() { lumen.line(to: p) }
        lumen.close()
        pen.fill(lumen, rgb(0.42, 0.14, 0.22), t)
        let folds = NSBezierPath()
        for x in stride(from: 3.0, to: 44, by: 3.5) as StrideTo<CGFloat> where abs(x - 17) > 3.5 {
            folds.move(to: P(x, 8.4)); folds.line(to: P(x + 1.6, 8.4))
            folds.move(to: P(x + 1, 16.6)); folds.line(to: P(x + 2.6, 16.6))
        }
        pen.detail(folds, rgb(1, 0.78, 0.78), 0.6, t)
        // the diaphragm, and the stomach's cardia beyond it
        pen.fill(NSBezierPath(roundedRect: NSRect(x: 38.5, y: 0, width: 3.4, height: 25), xRadius: 1.2, yRadius: 1.2), rgb(0.66, 0.26, 0.32))
        pen.fill(smoothPath([P(44, 7), P(49, 3.5), P(52, 6), P(52, 19), P(49, 21.5), P(44, 18)], closed: true), mucosa.blended(withFraction: 0.35, of: AnatomyArt.bg) ?? mucosa)
    }

    /// Stomach, pylorus and duodenum, frontal: the stomach on the viewer's right (the patient's left), the C of the
    /// duodenum on the viewer's left around the head of the pancreas, the bile duct reaching the major papilla.
    private static func stomach(_ pen: AnatomyPen) {
        let S = StomachPart.self
        // pancreas head in the C, the bile duct
        pen.fill(oval(15.8, 19.6, 4.6, 2.8), rgb(0.95, 0.82, 0.52))
        pen.stroke(smoothPath([P(13.2, 6.5), P(12.6, 12), P(11.6, 18.6)]), rgb(0.45, 0.78, 0.42), 1.2)
        // the duodenum: 1st part right (viewer's left), 2nd down, 3rd across, 4th up to the DJ flexure
        pen.stroke(smoothPath([P(21, 16.2), P(15, 14.6), P(10.2, 16.4), P(9.4, 21), P(13, 24), P(21, 24), P(27, 22.6), P(29.5, 19.6)]),
                   rgb(0.98, 0.66, 0.56), 4.0, S.duodenum.rawValue)
        // the stomach (J), rugae inside
        let st = smoothPath([P(38.8, 4.6), P(43, 1.2), P(50.5, 2), P(55, 8.5), P(54, 16), P(49, 21.8), P(41, 23.4), P(33, 21.8),
                             P(27, 18.8), P(25.2, 16.6), P(26, 14.2), P(31, 14.8), P(35.4, 11.6), P(37.6, 7.6)], closed: true)
        pen.fill(st, rgb(0.97, 0.58, 0.60), S.stomach.rawValue)
        let rugae = NSBezierPath()
        for k in 0..<3 {
            let o = CGFloat(k) * 2.4
            rugae.append(smoothPath([P(30, 17.4 + o * 0.6), P(36, 17 + o), P(42, 16 + o), P(48, 11 + o * 0.8), P(50.5, 5.5 + o)]))
        }
        pen.detail(rugae, rgb(0.80, 0.34, 0.40), 0.6, S.stomach.rawValue)
        pen.stroke(seg(P(39.6, 0), P(39.2, 5)), gutWall, 3.2, S.stomach.rawValue)
        // the pyloric sphincter: a thick ring of muscle
        pen.fill(NSBezierPath(roundedRect: NSRect(x: 21.4, y: 13.6, width: 4.4, height: 5.8), xRadius: 1.6, yRadius: 1.6), rgb(0.80, 0.30, 0.38), S.pylorus.rawValue)
        pen.fill(NSBezierPath(rect: NSRect(x: 21.4, y: 16.1, width: 4.4, height: 0.8)), rgb(0.35, 0.12, 0.18), S.pylorus.rawValue)
    }

    /// Small bowel coils, frontal: the jejunum (wider, feathery folds) above and to the patient's left, the ileum
    /// (narrower, Peyer's patches) below, ending at the bottom left (toward the caecum).
    private static func smallBowel(_ pen: AnatomyPen) {
        let B = BowelPart.self
        let jej = smoothPath([P(44.5, 1.5), P(40, 3.4), P(24, 3.4), P(8, 3.4), P(4.6, 6.4), P(8, 9.6), P(24, 9.6), P(38, 9.6), P(41.6, 12.4)])
        let ile = smoothPath([P(41.6, 12.4), P(38, 15.4), P(24, 15.4), P(8, 15.4), P(4.6, 18.4), P(8, 21.4), P(24, 21.4), P(34, 21.4), P(38, 23), P(36, 25)])
        pen.stroke(jej, rgb(0.98, 0.62, 0.56), 4.0, B.jejunum.rawValue)
        pen.stroke(ile, rgb(0.94, 0.56, 0.64), 3.0, B.ileum.rawValue)
        let plicae = NSBezierPath()
        for y in [3.4, 9.6] as [CGFloat] { for x in stride(from: 10.0, to: 38, by: 2.2) as StrideTo<CGFloat> { plicae.move(to: P(x, y - 1.4)); plicae.line(to: P(x + 0.6, y + 1.4)) } }
        pen.detail(plicae, rgb(1, 0.85, 0.80), 0.5, B.jejunum.rawValue)
        let peyer = NSBezierPath()
        for (x, y) in [(14.0, 15.4), (27.0, 15.4), (18.0, 21.4), (30.0, 21.4)] as [(CGFloat, CGFloat)] { peyer.append(oval(x, y, 1.6, 0.7)) }
        pen.fill(peyer, rgb(0.85, 0.80, 0.98), B.ileum.rawValue)
    }

    /// The large bowel, frontal: caecum and appendix at the bottom left (the patient's right), the ascending colon up,
    /// the transverse colon across (sagging), the splenic flexure higher than the hepatic, the descending colon down,
    /// the sigmoid back to the midline and the smooth rectum. Haustra on the colon, none on the rectum.
    private static func colon(_ pen: AnatomyPen) {
        let C = ColonPart.self
        let col = rgb(0.92, 0.62, 0.48)
        func haustra(_ pts: [CGPoint], r: CGFloat, part: Int) {
            let marks = samples(pts, step: r * 1.15)
            let lit = pen.isLit([part])
            if lit, let g = NSGraphicsContext.current?.cgContext {
                let rim = NSBezierPath()
                for (p, _) in marks { rim.append(oval(p.x, p.y, r + 0.7, r + 0.7)) }
                g.saveGState()
                g.setShadow(offset: .zero, blur: 5, color: rgb(1, 0.85, 0.7, 0.95).cgColor)
                NSColor.white.withAlphaComponent(0.92).setFill(); rim.fill()
                g.restoreGState()
            }
            let path = NSBezierPath()
            for (p, _) in marks { path.append(oval(p.x, p.y, r, r)) }
            (lit ? (col.blended(withFraction: 0.18, of: .white) ?? col) : pen.color(col, [part])).setFill()
            path.fill()
            let folds = NSBezierPath()
            for (p, d) in marks.dropFirst() {
                let q = P(p.x - d.dx * r * 0.58, p.y - d.dy * r * 0.58)
                folds.move(to: P(q.x - d.dy * r * 0.8, q.y + d.dx * r * 0.8)); folds.line(to: P(q.x + d.dy * r * 0.8, q.y - d.dx * r * 0.8))
            }
            pen.detail(folds, rgb(0.62, 0.34, 0.26), 0.6, part)
        }
        // the terminal ileum coming in from the midline
        pen.stroke(smoothPath([P(21, 21.6), P(16, 20), P(12, 19)]), rgb(0.94, 0.56, 0.64), 2.6)
        haustra([P(7, 15.6), P(7, 4.6)], r: 3.1, part: C.ascending.rawValue)
        haustra([P(8.6, 3.6), P(15, 5.4), P(22, 6.2), P(29, 4.8), P(36.2, 2.8)], r: 2.8, part: C.transverse.rawValue)
        haustra([P(39.6, 3.2), P(39.6, 16.6)], r: 2.9, part: C.descending.rawValue)
        haustra([P(39, 18.6), P(36.4, 21.6), P(31.4, 21), P(27.6, 18.4), P(24.4, 18.6)], r: 2.4, part: C.sigmoid.rawValue)
        // the rectum (smooth), the caecum and its appendix
        pen.stroke(smoothPath([P(23.2, 18.4), P(23.2, 22), P(23.4, 25)]), col, 4.4, C.rectum.rawValue)
        pen.stroke(smoothPath([P(5.6, 23.6), P(6.6, 25.2), P(9.4, 24.8), P(10.4, 23.4)]), col, 1.4, C.caecum.rawValue)
        pen.fill(oval(7, 20.4, 4.6, 4.2), col, C.caecum.rawValue)
        // the ileocaecal valve: two lips where the ileum enters
        let lips = NSBezierPath()
        lips.append(smoothPath([P(10.6, 17.6), P(12.2, 18.4), P(13, 19)]))
        lips.append(smoothPath([P(10.6, 20.2), P(12.2, 19.6), P(13, 19)]))
        pen.stroke(lips, valve, 1.0, C.icv.rawValue)
    }

    /// The anal canal, coronal: the rectum funnels down; the internal sphincter (smooth muscle, pale) inside the
    /// external sphincter (skeletal, striated red); the levator ani slanting in from above.
    private static func analCanal(_ pen: AnatomyPen) {
        let t = TubePart.tube.rawValue
        for s in [-1.0, 1.0] as [CGFloat] {
            let lev = smoothPath([P(17 + s * 16.5, 4), P(17 + s * 9, 8.6), P(17 + s * 5.4, 11.4)])
            pen.stroke(lev, rgb(0.74, 0.26, 0.32), 2.4)
        }
        pen.fill(smoothPath([P(9.5, 0), P(24.5, 0), P(23, 6), P(19.4, 10.6), P(14.6, 10.6), P(11, 6)], closed: true), rgb(0.92, 0.62, 0.48))
        for s in [-1.0, 1.0] as [CGFloat] {
            let ext = NSBezierPath(roundedRect: NSRect(x: s < 0 ? 8.6 : 21.4, y: 12.4, width: 4, height: 12.2), xRadius: 1.8, yRadius: 1.8)
            pen.fill(ext, rgb(0.84, 0.26, 0.32), t)
            let stripes = NSBezierPath()
            for y in stride(from: 13.6, to: 24, by: 1.6) as StrideTo<CGFloat> { stripes.move(to: P(s < 0 ? 9.2 : 22, y)); stripes.line(to: P(s < 0 ? 12 : 24.8, y)) }
            pen.detail(stripes, rgb(0.6, 0.12, 0.18), 0.45, t)
            let int = NSBezierPath(roundedRect: NSRect(x: s < 0 ? 12.8 : 18.4, y: 10.6, width: 2.8, height: 11), xRadius: 1.2, yRadius: 1.2)
            pen.fill(int, rgb(0.98, 0.76, 0.70), t)
        }
        pen.fill(NSBezierPath(rect: NSRect(x: 15.6, y: 10.6, width: 2.8, height: 14.4)), rgb(0.42, 0.14, 0.22), t)
    }

    // MARK: Airways

    /// The bronchial tree, frontal: the trachea with its C rings; the right main bronchus (viewer's left) wider,
    /// shorter and steeper than the left; three lobar bronchi on the right, two on the left; segmental twigs; the
    /// lungs behind (three lobes right, two left, the cardiac notch).
    private static func airways(_ pen: AnatomyPen) {
        let A = AirwayPart.self
        let rl = smoothPath([P(19.4, 4.4), P(12, 3.4), P(4.6, 8), P(2, 16), P(3, 23.4), P(12, 24.4), P(19.4, 22.6), P(20.6, 14)], closed: true)
        let ll = smoothPath([P(26.6, 4.4), P(34, 3.4), P(41.4, 8), P(44, 16), P(43, 23.4), P(34, 24.4), P(28.6, 23.4), P(30.4, 19.6),
                             P(27.6, 16.4), P(25.6, 13)], closed: true)
        pen.fill(rl, lung.blended(withFraction: 0.45, of: AnatomyArt.bg) ?? lung)
        pen.fill(ll, lung.blended(withFraction: 0.45, of: AnatomyArt.bg) ?? lung)
        let fissures = NSBezierPath()
        fissures.append(smoothPath([P(19.6, 9.6), P(11, 12.4), P(2.4, 12.4)]))
        fissures.append(smoothPath([P(20, 15.6), P(12, 17.6), P(5, 23.4)]))
        fissures.append(smoothPath([P(28, 8), P(36, 13.6), P(42, 22.6)]))
        pen.detail(fissures, rgb(0.55, 0.28, 0.36), 0.5)
        // segmental twigs, lobar bronchi, main bronchi, trachea
        let twigs: [[CGPoint]] = [[P(14.4, 7.6), P(11.6, 5.6)], [P(14.4, 7.6), P(11, 9.4)], [P(13.6, 16.4), P(10.2, 15)],
                                  [P(13.6, 16.4), P(10.4, 18.6)], [P(17, 20.4), P(14.6, 22.6)], [P(17, 20.4), P(18.4, 23.2)],
                                  [P(35.6, 8.6), P(37.4, 5.6)], [P(35.6, 8.6), P(39.2, 9.8)], [P(33.4, 19.6), P(36.4, 21.4)],
                                  [P(33.4, 19.6), P(32, 22.8)]]
        for t in twigs { pen.stroke(seg(t[0], t[1]), airway, 0.9, A.segmental.rawValue) }
        let lobar: [[CGPoint]] = [[P(21.2, 10.8), P(17.6, 9.4), P(14.4, 7.6)], [P(19.4, 13.6), P(16.4, 15), P(13.6, 16.4)],
                                  [P(19.4, 13.6), P(18, 17), P(17, 20.4)], [P(29.6, 12.6), P(32.6, 10.6), P(35.6, 8.6)],
                                  [P(29.6, 12.6), P(31.6, 16), P(33.4, 19.6)]]
        for l in lobar { pen.stroke(smoothPath(l), airway, 1.5, A.lobar.rawValue) }
        pen.stroke(seg(P(22.4, 8.6), P(19.4, 13.8)), airway, 2.8, A.main.rawValue)     // right: wide, short, steep
        pen.stroke(seg(P(23.6, 8.6), P(29.8, 12.8)), airway, 2.2, A.main.rawValue)     // left: narrower, longer, flatter
        pen.stroke(seg(P(23, 0), P(23, 8.6)), airway, 3.4, A.trachea.rawValue)
        let rings = NSBezierPath()
        for y in stride(from: 0.8, to: 8, by: 1.5) as StrideTo<CGFloat> { rings.move(to: P(21.6, y)); rings.line(to: P(24.4, y)) }
        pen.detail(rings, rgb(1, 1, 1, 0.9), 0.55, A.trachea.rawValue)
    }

    /// A bronchiole and its acinus: smooth-muscle bronchiole, terminal bronchiole, respiratory bronchioles with a few
    /// alveoli budding from the wall, alveolar ducts lined with alveoli, grape-like alveolar sacs.
    private static func acinus(_ pen: AnatomyPen) {
        let A = AcinusPart.self
        let sac = rgb(0.98, 0.62, 0.70)
        // alveolar sacs
        for cy in [4.8, 20.2] as [CGFloat] {
            let grapes = NSBezierPath()
            for (dx, dy) in [(0.0, 0.0), (3.6, -1.8), (3.6, 2.2), (7, 0), (1.2, 3.6), (1.2, -3.4), (6, 3.8), (6, -3.6)] as [(CGFloat, CGFloat)] {
                grapes.append(oval(41.6 + dx, cy + dy, 2.4, 2.4))
            }
            pen.fill(grapes, sac, A.alveoli.rawValue)
        }
        // alveolar ducts lined with alveoli
        for (a, b) in [(P(29, 7.4), P(39, 4.8)), (P(29, 17.6), P(39, 20.2))] {
            let buds = NSBezierPath()
            for (p, d) in samples([a, b], step: 2.4) {
                buds.append(oval(p.x - d.dy * 2, p.y + d.dx * 2, 1.4, 1.4))
                buds.append(oval(p.x + d.dy * 2, p.y - d.dx * 2, 1.4, 1.4))
            }
            pen.fill(buds, sac, A.duct.rawValue)
            pen.stroke(seg(a, b), airway, 2.2, A.duct.rawValue)
        }
        // respiratory bronchioles: the first alveoli on the wall
        for (a, b) in [(P(19.6, 12.5), P(29, 7.4)), (P(19.6, 12.5), P(29, 17.6))] {
            pen.stroke(seg(a, b), airway, 2.2, A.respiratory.rawValue)
            let buds = NSBezierPath()
            for (k, (p, d)) in samples([a, b], step: 3.4).enumerated() where k > 0 && k % 2 == 1 {
                buds.append(oval(p.x - d.dy * 1.8, p.y + d.dx * 1.8, 1.2, 1.2))
            }
            pen.fill(buds, sac, A.respiratory.rawValue)
        }
        pen.stroke(seg(P(11.6, 12.5), P(20, 12.5)), airway, 2.6, A.terminal.rawValue)
        pen.stroke(seg(P(0, 12.5), P(12, 12.5)), airway, 3.4, A.bronchiole.rawValue)
        let spiral = NSBezierPath()
        for x in stride(from: 1.0, to: 11, by: 2) as StrideTo<CGFloat> { spiral.move(to: P(x, 10.9)); spiral.line(to: P(x + 1.2, 14.1)) }
        pen.detail(spiral, rgb(0.82, 0.36, 0.42), 0.6, A.bronchiole.rawValue)
    }

    // MARK: Nerves and muscle

    /// A seated leg from the side, facing right: the quadriceps over the femur to the patella, the patellar tendon
    /// to the tibia, a muscle spindle in the quadriceps with its sensory ending. Bent: the reflex hammer at the
    /// tendon. Kicked: the knee extended.
    private static func leg(_ pen: AnatomyPen, kicked: Bool) {
        let L = LegPart.self
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        // the lower leg (rotated about the knee when kicked)
        g.saveGState()
        if kicked {
            g.translateBy(x: 32, y: 12)
            g.rotate(by: -0.75)
            g.translateBy(x: -32, y: -12)
        }
        let shin = smoothPath([P(28, 13.6), P(35.2, 12.6), P(34.6, 19), P(34, 25.6), P(29, 25.6), P(26.6, 19)], closed: true)
        pen.fill(shin, skin.blended(withFraction: 0.3, of: AnatomyArt.bg) ?? skin)
        pen.stroke(seg(P(31.6, 14.6), P(31.4, 25.6)), bone, 1.8)
        pen.stroke(smoothPath([P(34, 10.8), P(34.4, 13.6), P(33.2, 16.2)]), valve, 1.5, L.tendon.rawValue)
        g.restoreGState()
        // the thigh: skin, femur, quadriceps, patella
        let thigh = smoothPath([P(0, 2.4), P(16, 2.6), P(30, 5), P(35.2, 9), P(34, 14.6), P(28, 15.4), P(14, 15.6), P(0, 15.6)], closed: true)
        pen.fill(thigh, skin.blended(withFraction: 0.3, of: AnatomyArt.bg) ?? skin)
        pen.stroke(seg(P(0, 12.2), P(29.4, 12.4)), bone, 2.2)
        let quad = smoothPath([P(1, 4), P(14, 3.6), P(26, 5.4), P(32, 8.4), P(29, 10.2), P(16, 10.2), P(1, 10.4)], closed: true)
        pen.fill(quad, muscle, L.quadriceps.rawValue)
        let striae = NSBezierPath()
        for y in [5.6, 7.2, 8.8] as [CGFloat] { striae.append(smoothPath([P(3, y), P(16, y - 0.4), P(27, y + 0.8)])) }
        pen.detail(striae, rgb(0.62, 0.14, 0.20), 0.45, L.quadriceps.rawValue)
        pen.fill(oval(33.4, 9.4, 1.8, 2.3), bone, L.tendon.rawValue)
        // the spindle (an intrafusal capsule with the Ia ending coiled round it) and its afferent fibre
        pen.fill(oval(14, 6.8, 3.6, 1.2), rgb(0.95, 0.88, 0.80), L.spindle.rawValue)
        let coil = NSBezierPath()
        for k in 0..<4 { let x = 12.4 + CGFloat(k) * 1.05; coil.move(to: P(x, 5.7)); coil.line(to: P(x + 0.6, 7.9)) }
        pen.detail(coil, sensory, 0.6, L.spindle.rawValue)
        pen.stroke(smoothPath([P(14, 7.9), P(12, 10.4), P(6, 11), P(0, 11)]), sensory, 0.8, L.spindle.rawValue)
        if kicked {
            let motion = NSBezierPath()
            for k in 0..<3 { let r = 15 + CGFloat(k) * 2.6; motion.appendArc(withCenter: P(32, 12), radius: r, startAngle: 40, endAngle: 75) }
            pen.detail(motion, rgb(1, 1, 1, 0.5), 0.6, L.quadriceps.rawValue)
        } else {
            // the reflex hammer, about to tap the tendon
            pen.stroke(seg(P(46, 24), P(40.4, 15.6)), rgb(0.75, 0.78, 0.85), 1.2)
            pen.fill(smoothPath([P(36.4, 13.2), P(40, 11.6), P(42.4, 14.4), P(38.6, 16.4)], closed: true), rgb(0.95, 0.36, 0.36))
        }
    }

    /// The spinal cord in cross-section (dorsal up) with the roots on the viewer's left: the spinal nerve, the
    /// dorsal root and its ganglion (a pseudounipolar cell body), the Ia fibre (blue) reaching the ventral horn and
    /// synapsing on an alpha motor neuron (red), whose axon leaves by the ventral root. The lateral corticospinal
    /// tract sits in the lateral white matter.
    private static func cord(_ pen: AnatomyPen) {
        let C = CordPart.self
        // white matter, grey matter butterfly
        pen.fill(oval(48, 12.5, 14, 10.8), rgb(0.80, 0.78, 0.87))
        pen.fill(smoothPath([P(48, 23.2), P(46.6, 20.4), P(49.4, 20.4)], closed: true), AnatomyArt.bg)       // the anterior median fissure
        let butterfly = NSBezierPath()
        for s in [-1.0, 1.0] as [CGFloat] {
            butterfly.append(smoothPath([P(48, 10.6), P(48 + s * 2.6, 9.4), P(48 + s * 4.6, 5.4), P(48 + s * 6.2, 2.2), P(48 + s * 5.0, 2.0),
                                         P(48 + s * 3.0, 5.6), P(48 + s * 1.2, 9.0)], closed: true))
            butterfly.append(smoothPath([P(48, 11.2), P(48 + s * 3.6, 11.8), P(48 + s * 6.6, 15.2), P(48 + s * 7.4, 18.6), P(48 + s * 5.2, 20.6),
                                         P(48 + s * 2.2, 18.6), P(48, 15.4)], closed: true))
        }
        pen.fill(butterfly, grey)
        // the ventral horn on the roots' side (the anterior horn) lights on its own
        let horn = smoothPath([P(46.4, 12.2), P(41.4, 15.2), P(40.6, 18.6), P(42.8, 20.6), P(45.8, 18.6), P(47.2, 15.4)], closed: true)
        pen.fill(horn, grey, C.anteriorHorn.rawValue)
        pen.fill(oval(48, 13.2, 0.75, 0.75), rgb(0.35, 0.25, 0.40))
        // the lateral corticospinal tract (stippled)
        pen.fill(oval(37.4, 12.6, 2.3, 2.6), rgb(0.50, 0.88, 0.58, 0.85), C.lateralTract.rawValue)
        // the other side's roots (stubs)
        pen.stroke(smoothPath([P(56, 4.6), P(60, 3.6), P(64, 4)]), sensory, 1.2)
        pen.stroke(smoothPath([P(56.4, 19.8), P(60, 21), P(64, 20.8)]), motor, 1.2)
        // spinal nerve (both fibres), dorsal root with the DRG, ventral root
        pen.stroke(smoothPath([P(0, 15.6), P(10, 15.6), P(19.6, 15.6)]), nerve, 3.6, C.nerve.rawValue)
        pen.stroke(smoothPath([P(0, 14.6), P(19.8, 14.6), P(23, 10), P(26, 7.2), P(31, 3.6), P(38, 2.6), P(42.4, 2.8)]), sensory, 0.9, C.afferent.rawValue)
        pen.stroke(smoothPath([P(42.4, 2.8), P(43.8, 6.4), P(44.4, 11.6), P(43.2, 16.2)]), sensory, 0.9, C.synapse.rawValue)
        pen.fill(oval(43.2, 16.4, 0.9, 0.9), sensory, C.synapse.rawValue)
        pen.fill(oval(26, 7.2, 3.6, 2.6), rgb(0.98, 0.86, 0.50), C.drg.rawValue)
        pen.fill(oval(26.4, 6.2, 1.1, 1.1), sensory, C.drg.rawValue)
        pen.stroke(smoothPath([P(43.6, 18.2), P(38, 20.2), P(30, 18.8), P(22, 16.6), P(19.6, 16.6), P(0, 16.6)]), motor, 0.9, C.ventralRoot.rawValue)
        // the alpha motor neuron
        let soma = NSBezierPath()
        for k in 0..<5 {
            let a = CGFloat(k) * 2 * .pi / 5 + 0.3
            soma.move(to: P(43.6, 18.2)); soma.line(to: P(43.6 + cos(a) * 2.6, 18.2 + sin(a) * 2.2))
        }
        pen.detail(soma, motor, 0.6, C.motorNeuron.rawValue)
        pen.fill(oval(43.6, 18.2, 1.4, 1.3), motor, C.motorNeuron.rawValue)
    }

    /// A motor axon (myelinated, nodes of Ranvier) ending in boutons full of vesicles on a striated muscle fibre.
    private static func nmj(_ pen: AnatomyPen) {
        let N = NMJPart.self
        // the muscle fibre: A and I bands, peripheral nuclei
        let fibre = NSBezierPath(roundedRect: NSRect(x: 0, y: 13.4, width: 46, height: 10.6), xRadius: 3, yRadius: 3)
        pen.fill(fibre, rgb(0.90, 0.40, 0.46), N.muscle.rawValue)
        let bands = NSBezierPath()
        for x in stride(from: 1.5, to: 46, by: 3) as StrideTo<CGFloat> { bands.append(NSBezierPath(rect: NSRect(x: x, y: 14.4, width: 1.3, height: 8.8))) }
        pen.fill(bands, rgb(0.66, 0.18, 0.26), N.muscle.rawValue)
        pen.fill(oval(9, 22.2, 2.2, 0.9), rgb(0.42, 0.20, 0.42), N.muscle.rawValue)
        pen.fill(oval(40, 22.2, 2.2, 0.9), rgb(0.42, 0.20, 0.42), N.muscle.rawValue)
        // the axon with myelin and nodes
        pen.stroke(smoothPath([P(0, 6.5), P(20, 6.5), P(24, 8.4)]), nerve, 1.6, N.axon.rawValue)
        for x in stride(from: 0.5, to: 19, by: 5.2) as StrideTo<CGFloat> {
            pen.fill(NSBezierPath(roundedRect: NSRect(x: x, y: 4.4, width: 4.4, height: 4.2), xRadius: 2, yRadius: 2), rgb(0.96, 0.94, 0.88), N.axon.rawValue)
        }
        // the terminal: three boutons on the fibre, vesicles inside
        pen.stroke(smoothPath([P(23, 8), P(26, 10.2), P(31, 10.6), P(36, 10.2)]), nerve, 1.4, N.junction.rawValue)
        for x in [25.0, 30.5, 36.0] as [CGFloat] {
            pen.fill(oval(x, 11.4, 2.6, 1.8), nerve, N.junction.rawValue)
            let ves = NSBezierPath()
            for dx in [-1.2, 0, 1.2] as [CGFloat] { ves.append(oval(x + dx, 11.6, 0.42, 0.42)) }
            pen.fill(ves, rgb(0.55, 0.40, 0.10), N.junction.rawValue)
        }
    }

    // MARK: Kidney

    /// A nephron (colour-coded segments): the afferent arteriole into the glomerulus inside Bowman's capsule, the
    /// convoluted PCT, the thin descending limb down into the medulla, the hairpin, the thick ascending limb back up,
    /// the DCT, and the collecting duct that several nephrons share. A dashed line: cortex above, medulla below.
    private static func nephron(_ pen: AnatomyPen) {
        let N = NephronPart.self
        let border = NSBezierPath()
        border.move(to: P(16, 11)); border.line(to: P(54, 11))
        border.setLineDash([1.2, 1.4], count: 2, phase: 0)
        pen.detail(border, rgb(1, 1, 1, 0.35), 0.5)
        pen.stroke(seg(P(52, 3), P(48.6, 5.2)), urine, 1.6)
        pen.stroke(seg(P(52, 12), P(48.6, 14)), urine, 1.6)
        pen.stroke(seg(P(47.6, 0.5), P(47.6, 25)), urine, 3.0, N.collecting.rawValue)
        pen.stroke(smoothPath([P(32.6, 9), P(33.6, 5.4), P(36, 3.6), P(38.6, 7), P(41.2, 3.6), P(43.6, 6.4), P(46.4, 6.6)]), rgb(0.55, 0.90, 0.56), 2.4, N.dct.rawValue)
        pen.stroke(seg(P(32.6, 21.6), P(32.6, 9)), rgb(0.48, 0.72, 1.0), 2.6, N.tal.rawValue)
        let bend = NSBezierPath()
        bend.move(to: P(28.6, 21)); bend.curve(to: P(32.6, 21), controlPoint1: P(28.6, 25), controlPoint2: P(32.6, 25))
        pen.stroke(bend, rgb(0.95, 0.88, 0.66), 1.4, N.loop.rawValue)
        pen.stroke(seg(P(28.6, 8.2), P(28.6, 21)), rgb(0.95, 0.88, 0.66), 1.4, N.descending.rawValue)
        pen.stroke(smoothPath([P(14.4, 6.6), P(16.6, 3.2), P(19, 7.6), P(21.6, 3.2), P(24.2, 7.2), P(26.4, 3.6), P(28.6, 6), P(28.6, 8.2)]),
                   rgb(0.98, 0.62, 0.48), 2.6, N.pct.rawValue)
        // the corpuscle: Bowman's capsule, the glomerular tuft, the arterioles
        pen.stroke(smoothPath([P(0, 10.6), P(4, 9.4), P(6.4, 8.2)]), rgb(0.75, 0.16, 0.24), 1.3)
        pen.fill(oval(9.6, 6.6, 5, 5), rgb(0.92, 0.94, 0.80), N.capsule.rawValue)
        pen.fill(oval(9.6, 6.6, 4, 4), rgb(0.36, 0.30, 0.22), N.capsule.rawValue)
        let tuft = NSBezierPath()
        for (dx, dy) in [(-1.2, -1.0), (1.0, -1.2), (1.4, 0.9), (-1.0, 1.2), (0, 0)] as [(CGFloat, CGFloat)] { tuft.append(oval(9.2 + dx, 6.6 + dy, 1.35, 1.35)) }
        pen.fill(tuft, redBlood, N.glomerulus.rawValue)
        pen.stroke(smoothPath([P(0, 3), P(3.6, 4), P(6.6, 5.4)]), redBlood, 1.7, N.afferent.rawValue)
    }

    /// A kidney in coronal section, hilum to the viewer's right: cortex, striated pyramids whose papillae open into
    /// minor calyces, the calyces merging into the renal pelvis, the ureter leaving downward.
    private static func kidney(_ pen: AnatomyPen) {
        let K = KidneyPart.self
        let bean = smoothPath([P(15, 0.6), P(24, 2.6), P(27.6, 7), P(24.6, 10.6), P(24.6, 14.4), P(27.6, 18), P(24, 22.4), P(15, 24.4),
                               P(6, 21.6), P(2.6, 12.5), P(6, 3.4)], closed: true)
        pen.fill(bean, rgb(0.66, 0.24, 0.28))
        // the vessels at the hilum
        pen.stroke(seg(P(25, 10.2), P(40, 9.6)), redBlood, 1.6)
        pen.stroke(seg(P(25, 12.2), P(40, 12.6)), blueBlood, 1.8)
        // pyramids (papillae pointing at the hilum)
        let pyr = NSBezierPath()
        let pyramids: [(CGPoint, CGPoint, CGPoint)] = [(P(8, 3.6), P(16.4, 2.2), P(17.6, 7.6)), (P(4.6, 9.6), P(6, 15.6), P(15.6, 12.6)),
                                                       (P(8, 21.4), P(16.4, 22.8), P(17.6, 17.4))]
        for (a, b, c) in pyramids { pyr.append(smoothPath([a, P((a.x + b.x) / 2 - 1, (a.y + b.y) / 2), b, c], closed: true)) }
        pen.fill(pyr, rgb(0.84, 0.42, 0.44))
        // minor calyces around the papillae, the pelvis, the ureter
        pen.stroke(smoothPath([P(17.4, 6.6), P(20.6, 8.4), P(25, 12.5)]), urine, 1.8, K.pelvis.rawValue)
        pen.stroke(smoothPath([P(17.4, 18.4), P(20.6, 16.6), P(25, 12.5)]), urine, 1.8, K.pelvis.rawValue)
        pen.stroke(seg(P(16.4, 12.6), P(25, 12.5)), urine, 1.8, K.pelvis.rawValue)
        pen.fill(smoothPath([P(23, 10.4), P(28, 11), P(30.6, 13.6), P(28, 15.4), P(23, 14.6)], closed: true), urine, K.pelvis.rawValue)
        for c in [P(18.2, 7.2), P(16.6, 12.6), P(18.2, 17.8)] {
            let cupR = NSBezierPath(); cupR.appendArc(withCenter: P(c.x - 0.6, c.y), radius: 2.2, startAngle: -70, endAngle: 70)
            pen.stroke(cupR, urine, 1.3, K.calyx.rawValue)
        }
        pen.stroke(smoothPath([P(29.6, 14.6), P(31.6, 18), P(33.4, 21.6), P(34.4, 25)]), urine, 2.2, K.ureter.rawValue)
    }

    /// The bladder, frontal: the detrusor wall, the ureters entering obliquely, the trigone, the urethra.
    private static func bladder(_ pen: AnatomyPen) {
        let b = TubePart.tube.rawValue
        pen.stroke(smoothPath([P(1, 0), P(6, 6), P(11, 12.6)]), urine, 1.8)
        pen.stroke(smoothPath([P(35, 0), P(30, 6), P(25, 12.6)]), urine, 1.8)
        let wall = smoothPath([P(18, 1.6), P(29, 4.6), P(32, 12), P(27, 19.6), P(21, 21.6), P(15, 21.6), P(9, 19.6), P(4, 12), P(7, 4.6)], closed: true)
        pen.fill(wall, rgb(0.90, 0.50, 0.56), b)
        let lumen = smoothPath([P(18, 4.2), P(27, 6.6), P(29.4, 12), P(25.4, 17.6), P(18, 19.4), P(10.6, 17.6), P(6.6, 12), P(9, 6.6)], closed: true)
        pen.fill(lumen, urine, b)
        pen.fill(poly([P(11.4, 13.2), P(24.6, 13.2), P(18, 19.6)]), rgb(0.98, 0.72, 0.52), b)
        pen.stroke(seg(P(18, 20.4), P(18, 25)), rgb(0.90, 0.50, 0.56), 2.2, b)
    }

    // MARK: Eye and vision

    /// The eye in sagittal section, light from the left: cornea, anterior chamber (aqueous), iris and pupil, the
    /// lens on its zonules, the vitreous, the retina lining the back, the optic nerve leaving; two rays focus on the
    /// fovea.
    private static func eye(_ pen: AnatomyPen) {
        let E = EyePart.self
        let c = P(24, 12.5), r: CGFloat = 11.4
        pen.fill(oval(c.x, c.y, r - 1.4, r - 1.4), rgb(0.40, 0.55, 0.90, 0.22), E.vitreous.rawValue)
        // the optic nerve, then the walls: sclera, choroid, retina
        pen.stroke(smoothPath([P(34, 14.2), P(40, 14.8), P(46, 15)]), rgb(0.96, 0.88, 0.56), 4)
        pen.stroke(smoothPath([P(34, 14.2), P(40, 14.8), P(46, 15)]), rgb(0.85, 0.25, 0.28), 0.6)
        let sclera = NSBezierPath()
        sclera.appendArc(withCenter: c, radius: r, startAngle: -142, endAngle: 142, clockwise: false)
        pen.stroke(sclera, rgb(0.94, 0.94, 0.97), 1.6)
        let retina = NSBezierPath()
        retina.appendArc(withCenter: c, radius: r - 1.4, startAngle: -118, endAngle: 118, clockwise: false)
        pen.stroke(retina, rgb(0.96, 0.46, 0.36), 1.1)
        // the anterior chamber (aqueous) behind the cornea
        let chamber = smoothPath([P(14.6, 4.6), P(11, 8), P(10.2, 12.5), P(11, 17), P(14.6, 20.4), P(15.6, 15), P(16.2, 12.5), P(15.6, 10)], closed: true)
        pen.fill(chamber, rgb(0.55, 0.82, 1.0, 0.55), E.aqueous.rawValue)
        let cornea = smoothPath([P(15.2, 3.9), P(11.4, 6.8), P(9.6, 12.5), P(11.4, 18.2), P(15.2, 21.1)])
        pen.stroke(cornea, rgb(0.62, 0.88, 1.0), 1.5, E.cornea.rawValue)
        // ciliary body and zonules, the lens
        let zon = NSBezierPath()
        for (a, b) in [(P(16.4, 5.2), P(18, 8)), (P(16.4, 19.8), P(18, 17))] { zon.move(to: a); zon.line(to: b) }
        pen.detail(zon, rgb(1, 1, 1, 0.6), 0.4, E.lens.rawValue)
        pen.fill(oval(18.2, 12.5, 2.4, 4.8), rgb(0.86, 0.93, 1.0, 0.95), E.lens.rawValue)
        // the iris: two bars, the pupil between them
        pen.stroke(seg(P(15.4, 4.8), P(15.9, 9.7)), rgb(0.40, 0.58, 0.92), 1.5, E.pupil.rawValue)
        pen.stroke(seg(P(15.4, 20.2), P(15.9, 15.3)), rgb(0.40, 0.58, 0.92), 1.5, E.pupil.rawValue)
        // two rays bent by the cornea and the lens onto the fovea
        let rays = NSBezierPath()
        rays.move(to: P(0, 10)); rays.line(to: P(10, 10.4)); rays.line(to: P(18, 11)); rays.line(to: P(34.2, 12.4))
        rays.move(to: P(0, 15)); rays.line(to: P(10, 14.6)); rays.line(to: P(18, 14)); rays.line(to: P(34.2, 12.6))
        pen.detail(rays, rgb(1, 0.95, 0.55, 0.55), 0.5)
    }

    /// The retina's layers, light from the left (the vitreous side): ganglion cells (their axons run along the inner
    /// surface to the optic disc), bipolar cells, then the rods and cones pointing away from the light, into the
    /// pigment epithelium and the choroid.
    private static func retina(_ pen: AnatomyPen) {
        let R = RetinaPart.self
        pen.fill(NSBezierPath(rect: NSRect(x: 41, y: 0, width: 5, height: 25)), rgb(0.42, 0.14, 0.18))
        pen.fill(NSBezierPath(rect: NSRect(x: 38.4, y: 0, width: 2.8, height: 25)), rgb(0.30, 0.20, 0.16))
        let arrows = NSBezierPath()
        for y in [6.0, 19.0] as [CGFloat] { arrows.move(to: P(0, y)); arrows.line(to: P(2.4, y)); arrows.move(to: P(1.4, y - 0.9)); arrows.line(to: P(2.4, y)); arrows.line(to: P(1.4, y + 0.9)) }
        pen.detail(arrows, rgb(1, 0.95, 0.55, 0.8), 0.6)
        // nerve fibre layer
        pen.stroke(seg(P(4, 0), P(4, 25)), rgb(0.80, 0.70, 1.0), 1.0, R.inner.rawValue, R.ganglion.rawValue)
        // photoreceptors: rods (thin) and cones (conical)
        for (k, y) in stride(from: 2.0, to: 24, by: 2.4).enumerated() {
            if k % 3 == 1 {
                pen.fill(smoothPath([P(26, y - 0.9), P(32, y - 0.9), P(37.6, y - 0.2), P(37.6, y + 0.2), P(32, y + 0.9), P(26, y + 0.9)], closed: true),
                         rgb(1.0, 0.76, 0.42), R.photoreceptors.rawValue)
            } else {
                pen.fill(NSBezierPath(roundedRect: NSRect(x: 25, y: y - 0.55, width: 13.2, height: 1.1), xRadius: 0.5, yRadius: 0.5),
                         rgb(0.80, 0.80, 0.92), R.photoreceptors.rawValue)
            }
            pen.fill(oval(24.4, y, 0.9, 0.9), rgb(0.6, 0.6, 0.75), R.photoreceptors.rawValue)
        }
        // bipolar cells, ganglion cells
        for y in [5.0, 12.5, 20.0] as [CGFloat] {
            pen.stroke(seg(P(13.6, y), P(23.4, y + (y < 12 ? -1.4 : (y > 13 ? 1.4 : 0)))), rgb(0.62, 0.78, 1.0), 0.5, R.inner.rawValue, R.ganglion.rawValue)
            pen.fill(oval(17, y, 1.4, 2.4), rgb(0.62, 0.78, 1.0), R.inner.rawValue, R.ganglion.rawValue)
        }
        for y in [3.6, 9.6, 15.6, 21.6] as [CGFloat] {
            pen.stroke(seg(P(8.4, y), P(15.6, y < 12 ? 5 : 20)), rgb(0.78, 0.62, 1.0), 0.5, R.inner.rawValue, R.ganglion.rawValue)
            pen.fill(oval(8.4, y, 2.2, 2.2), rgb(0.78, 0.62, 1.0), R.inner.rawValue, R.ganglion.rawValue)
            pen.stroke(seg(P(6.2, y), P(4.2, y + 1.4)), rgb(0.80, 0.70, 1.0), 0.5, R.inner.rawValue, R.ganglion.rawValue)
        }
    }

    /// The visual pathway on the base of the brain, seen from below with the eyes at the left (so the patient's LEFT is
    /// at the TOP, as on the mini map). Orange fibres carry the right visual field, cyan the left: each eye's
    /// temporal fibres stay on their side, the nasal ones cross at the chiasm, so the top (left) tract, LGN, radiation
    /// and cortex carry the right field. Meyer's loop swings forward through the temporal lobe.
    private static func visualPath(_ pen: AnatomyPen) {
        let V = VisualPart.self
        let orange = rgb(1.0, 0.66, 0.30), cyan = rgb(0.36, 0.88, 1.0)
        // the cerebrum from below, the midline
        let brain = smoothPath([P(15, 12.5), P(22, 2.6), P(48, 0.4), P(80, 0.6), P(95.4, 6), P(95.4, 19), P(80, 24.4), P(48, 24.6),
                                P(22, 22.4)], closed: true)
        pen.fill(brain, rgb(0.30, 0.22, 0.36))
        pen.detail(seg(P(56, 12.5), P(95.4, 12.5)), rgb(0.16, 0.10, 0.20), 0.9)
        // the cortex at the occipital poles, the calcarine sulci
        pen.fill(smoothPath([P(82, 1.6), P(93.6, 5), P(94, 11.6), P(83, 11.6), P(80.4, 6.6)], closed: true), orange.blended(withFraction: 0.35, of: AnatomyArt.bg)!, V.cortex.rawValue)
        pen.fill(smoothPath([P(82, 23.4), P(93.6, 20), P(94, 13.4), P(83, 13.4), P(80.4, 18.4)], closed: true), cyan.blended(withFraction: 0.35, of: AnatomyArt.bg)!, V.cortex.rawValue)
        pen.detail(smoothPath([P(83.6, 6.8), P(88, 6.4), P(93.2, 7.6)]), rgb(0.12, 0.06, 0.16), 0.7, V.cortex.rawValue)
        pen.detail(smoothPath([P(83.6, 18.2), P(88, 18.6), P(93.2, 17.4)]), rgb(0.12, 0.06, 0.16), 0.7, V.cortex.rawValue)
        // radiations, Meyer's loop forward
        for (s, col) in [(-1.0, orange), (1.0, cyan)] as [(CGFloat, NSColor)] {
            let y0: CGFloat = 12.5 + s * 7.3
            pen.stroke(smoothPath([P(47, y0), P(64, 12.5 + s * 8.6), P(82, 12.5 + s * 6.6)]), col, 1.2, V.radiation.rawValue)
            pen.stroke(smoothPath([P(46.4, y0 + s * 0.8), P(42, 12.5 + s * 10.6), P(54, 12.5 + s * 11.6), P(70, 12.5 + s * 10.4), P(82, 12.5 + s * 8.4)]),
                       col, 0.9, V.radiation.rawValue)
        }
        // optic tracts, LGNs
        pen.stroke(smoothPath([P(26.6, 12), P(36, 8.2), P(44.4, 5.6)]), orange, 1.6, V.tract.rawValue)
        pen.stroke(smoothPath([P(26.6, 13), P(36, 16.8), P(44.4, 19.4)]), cyan, 1.6, V.tract.rawValue)
        for (y, col) in [(5.2, orange), (19.8, cyan)] as [(CGFloat, NSColor)] {
            pen.fill(oval(45.6, y, 2.6, 2.1), col.blended(withFraction: 0.25, of: .white)!, V.lgn.rawValue)
            let layers = NSBezierPath()
            for d in [-0.8, 0, 0.8] as [CGFloat] { layers.move(to: P(43.8, y + d)); layers.line(to: P(47.4, y + d)) }
            pen.detail(layers, rgb(0.3, 0.2, 0.3, 0.6), 0.3, V.lgn.rawValue)
        }
        // optic nerves (each with its temporal and nasal fibres), crossing at the chiasm
        pen.stroke(smoothPath([P(9.4, 5.4), P(18, 9.4), P(26.6, 12)]), orange, 1.0, V.nerve.rawValue)        // left eye, temporal: stays (top)
        pen.stroke(smoothPath([P(9.4, 7.2), P(17, 10), P(22.6, 12.6), P(26.6, 13)]), cyan, 1.0, V.nerve.rawValue)  // left eye, nasal: crosses
        pen.stroke(smoothPath([P(9.4, 19.6), P(18, 15.6), P(26.6, 13)]), cyan, 1.0, V.nerve.rawValue)        // right eye, temporal: stays (bottom)
        pen.stroke(smoothPath([P(9.4, 17.8), P(17, 15), P(22.6, 12.4), P(26.6, 12)]), orange, 1.0, V.nerve.rawValue) // right eye, nasal: crosses
        pen.fill(oval(24.6, 12.5, 2.6, 1.5), rgb(0.96, 0.92, 0.80, 0.55), V.chiasm.rawValue)
        // the eyes
        for y in [6.2, 18.8] as [CGFloat] {
            pen.fill(oval(5.2, y, 4.4, 4.4), rgb(0.94, 0.94, 0.97))
            pen.fill(oval(1.6, y, 1.2, 2.2), rgb(0.40, 0.58, 0.92))
        }
    }

    // MARK: Ear and hearing

    /// The outer ear, coronal: the auricle with its folds, the external acoustic meatus through the temporal bone to
    /// the eardrum.
    private static func outerEar(_ pen: AnatomyPen) {
        let O = OuterEarPart.self
        pen.fill(NSBezierPath(rect: NSRect(x: 18, y: 0, width: 26, height: 25)), bone.blended(withFraction: 0.45, of: AnatomyArt.bg)!)
        pen.fill(NSBezierPath(rect: NSRect(x: 11, y: 0, width: 7.4, height: 25)), skin.blended(withFraction: 0.35, of: AnatomyArt.bg)!)
        let canal = smoothPath([P(11, 10.6), P(20, 10), P(28, 11.2), P(36.6, 10.4), P(36.6, 15), P(28, 15.6), P(20, 14.6), P(11, 14.4)], closed: true)
        pen.fill(canal, rgb(0.92, 0.62, 0.62), O.canal.rawValue)
        pen.stroke(smoothPath([P(36.8, 9.6), P(37.8, 12.6), P(36.8, 15.8)]), rgb(0.92, 0.86, 0.86), 1.2)
        let auricle = smoothPath([P(11.6, 9), P(9, 1.6), P(3.4, 0.6), P(0.6, 5), P(1.6, 12), P(3.4, 18), P(3, 22.4), P(6.4, 24.4),
                                  P(9.6, 21.6), P(10.4, 16.6), P(11.6, 15)], closed: true)
        pen.fill(auricle, skin, O.auricle.rawValue)
        let folds = NSBezierPath()
        folds.append(smoothPath([P(8.4, 9.6), P(6.6, 3.6), P(3.6, 3), P(3, 8), P(4.6, 14.6), P(7.6, 16)]))
        folds.append(smoothPath([P(6, 6.6), P(5.6, 11), P(8, 12.6)]))
        pen.detail(folds, rgb(0.78, 0.50, 0.42), 0.7, O.auricle.rawValue)
    }

    /// The middle ear, zoomed: the eardrum, the malleus (its handle on the drum), the incus, the stapes whose footplate
    /// sits in the oval window; the round window below; the fluid of the inner ear beyond.
    private static func middleEar(_ pen: AnatomyPen) {
        let M = MiddleEarPart.self
        pen.fill(NSBezierPath(rect: NSRect(x: 0, y: 8, width: 7, height: 9)), rgb(0.92, 0.62, 0.62, 0.45))
        pen.fill(NSBezierPath(rect: NSRect(x: 30, y: 0, width: 20, height: 25)), bone.blended(withFraction: 0.5, of: AnatomyArt.bg)!)
        pen.fill(smoothPath([P(30.6, 7.6), P(40, 6), P(49, 9), P(49, 18), P(40, 20.4), P(30.6, 19)], closed: true), rgb(0.40, 0.80, 0.82, 0.6), M.ovalWindow.rawValue)
        pen.stroke(seg(P(29.8, 20.4), P(29.8, 23.6)), rgb(0.92, 0.86, 0.86), 1.0)
        pen.stroke(smoothPath([P(7, 3.4), P(9.4, 8), P(9.8, 12.5), P(9.4, 17), P(7, 21.6)]), rgb(0.92, 0.84, 0.84), 1.5, M.drum.rawValue)
        // malleus: head up, handle down the drum
        pen.stroke(smoothPath([P(12.6, 4.6), P(11.2, 8.6), P(10.2, 12.4)]), bone, 1.6, M.malleus.rawValue)
        pen.fill(oval(12.8, 4.2, 2.3, 2.3), bone, M.malleus.rawValue)
        // incus: body beside the malleus head, long process down, lenticular process to the stapes
        pen.fill(oval(17, 4.6, 2.4, 2.1), bone, M.incus.rawValue)
        pen.stroke(seg(P(18.6, 3.8), P(21.6, 3)), bone, 1.3, M.incus.rawValue)
        pen.stroke(smoothPath([P(17.4, 6), P(18.2, 10.6), P(19.6, 13.4)]), bone, 1.3, M.incus.rawValue)
        // stapes: head, two crura, footplate in the oval window
        pen.fill(oval(21, 13.5, 1.2, 1.1), bone, M.stapes.rawValue)
        let crura = NSBezierPath()
        crura.move(to: P(21.8, 13.2)); crura.curve(to: P(28.4, 10.8), controlPoint1: P(24, 11), controlPoint2: P(26, 10.6))
        crura.move(to: P(21.8, 13.8)); crura.curve(to: P(28.4, 16.2), controlPoint1: P(24, 16), controlPoint2: P(26, 16.4))
        pen.stroke(crura, bone, 1.0, M.stapes.rawValue)
        pen.fill(NSBezierPath(roundedRect: NSRect(x: 28.2, y: 10.2, width: 1.6, height: 6.6), xRadius: 0.6, yRadius: 0.6), bone, M.stapes.rawValue, M.ovalWindow.rawValue)
    }

    /// The cochlea: the spiral (about two and a half turns); the basilar membrane uncoiled (narrow and stiff at the
    /// base, wide at the apex); the hair cells (one inner, three outer) with stereocilia under the tectorial membrane.
    private static func cochlea(_ pen: AnatomyPen) {
        let C = CochleaPart.self
        let spiral = NSBezierPath()
        var first = true
        for k in 0...90 {
            let a = CGFloat(k) / 90 * 2.5 * 2 * .pi
            let r = 10.6 - CGFloat(k) / 90 * 8.6
            let p = P(11.2 + cos(a + .pi) * r, 12.5 + sin(a + .pi) * r * 0.95)
            if first { spiral.move(to: p); first = false } else { spiral.line(to: p) }
        }
        pen.stroke(spiral, rgb(0.98, 0.70, 0.78), 2.6, C.spiral.rawValue)
        // the basilar membrane, uncoiled: base (left) to apex (right)
        pen.fill(poly([P(24, 20.8), P(51, 19.6), P(51, 23.4), P(24, 21.8)]), rgb(0.96, 0.84, 0.50), C.basilar.rawValue)
        // hair cells on it, the tectorial membrane over them
        pen.fill(NSBezierPath(roundedRect: NSRect(x: 25, y: 6.8, width: 25, height: 1.8), xRadius: 0.9, yRadius: 0.9), rgb(0.80, 0.78, 0.96, 0.85))
        for (k, x) in [28.0, 36.0, 40.6, 45.2].enumerated() {
            let cx = CGFloat(x)
            pen.fill(NSBezierPath(roundedRect: NSRect(x: cx - 1.6, y: k == 0 ? 11.4 : 12, width: 3.2, height: k == 0 ? 7 : 7.6), xRadius: 1.4, yRadius: 1.4),
                     rgb(0.98, 0.60, 0.80), C.hairCells.rawValue)
            let cilia = NSBezierPath()
            for (j, h) in [1.4, 2.2, 3.0].enumerated() { let xx = cx - 1 + CGFloat(j); cilia.move(to: P(xx, k == 0 ? 11.4 : 12)); cilia.line(to: P(xx, (k == 0 ? 11.4 : 12) - CGFloat(h))) }
            pen.detail(cilia, rgb(1, 0.92, 0.70), 0.5, C.hairCells.rawValue)
        }
    }

    /// The ascending auditory pathway, schematic and laid on its side (brainstem to cortex, left to right): the
    /// cochlear nerve into the cochlear nuclei, across to the superior olive (both ears meet), up the lateral
    /// lemniscus to the inferior colliculus, the MGN of the thalamus, the auditory cortex. Mostly crossed.
    private static func auditoryPath(_ pen: AnatomyPen) {
        let A = AuditoryPart.self
        let pink = rgb(1.0, 0.56, 0.80)
        let stem = smoothPath([P(20, 6), P(46, 4.6), P(60, 3.6), P(74, 1.6), P(92, 1), P(92, 24), P(74, 23.4), P(60, 21.4), P(46, 20.4), P(20, 19)], closed: true)
        pen.fill(stem, rgb(0.30, 0.22, 0.36))
        pen.detail(seg(P(20, 12.5), P(74, 12.5)), rgb(0.18, 0.12, 0.22), 0.6)
        // the cochlea and its nerve (into the lower side)
        let coil = NSBezierPath()
        for k in 0...40 { let a = CGFloat(k) / 40 * 4 * .pi; let r = 3.6 - CGFloat(k) / 40 * 2.6
            let p = P(5 + cos(a) * r, 18.6 + sin(a) * r); if k == 0 { coil.move(to: p) } else { coil.line(to: p) } }
        pen.detail(coil, rgb(0.98, 0.70, 0.78), 1.1)
        pen.stroke(smoothPath([P(8.6, 18.4), P(16, 17.6), P(26, 16.8)]), nerve, 1.6, A.nerve.rawValue)
        // nuclei both sides; the path crosses at the olive and climbs the far side
        for y in [8.2, 16.8] as [CGFloat] { pen.fill(oval(27, y, 2, 1.6), pink.blended(withFraction: 0.3, of: AnatomyArt.bg)!, y > 12 ? A.nuclei.rawValue : -1) }
        for y in [9.6, 15.4] as [CGFloat] { pen.fill(oval(36, y, 2, 1.5), pink.blended(withFraction: 0.3, of: AnatomyArt.bg)!, A.olive.rawValue) }
        pen.stroke(smoothPath([P(28.4, 16.4), P(33, 13), P(36, 10.2)]), pink, 1.0, A.olive.rawValue)
        pen.stroke(smoothPath([P(28.4, 16.6), P(34.4, 15.6)]), pink.blended(withFraction: 0.45, of: AnatomyArt.bg)!, 0.7, A.olive.rawValue)
        pen.stroke(smoothPath([P(38, 9.4), P(46, 9), P(52, 8.8)]), pink, 1.1, A.colliculus.rawValue)
        pen.stroke(smoothPath([P(38, 15.6), P(46, 16), P(52, 16.2)]), pink.blended(withFraction: 0.45, of: AnatomyArt.bg)!, 0.8, A.colliculus.rawValue)
        for y in [8.8, 16.2] as [CGFloat] { pen.fill(oval(54, y, 2.2, 1.8), rgb(0.95, 0.70, 0.86), A.colliculus.rawValue) }
        pen.stroke(seg(P(56, 8.8), P(64, 8.8)), pink, 1.1, A.mgn.rawValue)
        pen.stroke(seg(P(56, 16.2), P(64, 16.2)), pink.blended(withFraction: 0.45, of: AnatomyArt.bg)!, 0.8, A.mgn.rawValue)
        for y in [8.8, 16.2] as [CGFloat] { pen.fill(oval(66, y, 2.2, 1.8), rgb(0.86, 0.66, 0.98), A.mgn.rawValue) }
        pen.stroke(smoothPath([P(68, 8.6), P(76, 7.4), P(82, 7.2)]), pink, 1.1, A.cortex.rawValue)
        pen.stroke(smoothPath([P(68, 16.4), P(76, 17.6), P(82, 17.8)]), pink.blended(withFraction: 0.45, of: AnatomyArt.bg)!, 0.8, A.cortex.rawValue)
        // Heschl's gyrus on each side
        for y in [7.2, 17.8] as [CGFloat] {
            pen.fill(smoothPath([P(80.6, y - 3), P(90.6, y - 3.4), P(91, y + 3.2), P(80.6, y + 3)], closed: true), rgb(0.80, 0.46, 0.70), A.cortex.rawValue)
            pen.detail(smoothPath([P(82, y), P(86, y - 0.8), P(90, y)]), rgb(0.35, 0.18, 0.32), 0.6, A.cortex.rawValue)
        }
    }

    /// The corticospinal tract, schematic and laid on its side: from the motor cortex (left) the fibres fan in through
    /// the corona radiata, squeeze through the internal capsule between the thalamus and the lentiform nucleus, run in
    /// the cerebral peduncle, break into bundles in the pons, form the pyramid of the medulla, and most of them cross
    /// at the decussation into the other half of the cord.
    private static func motorPath(_ pen: AnatomyPen) {
        let M = MotorPart.self
        let green = rgb(0.50, 0.94, 0.58)
        // a hemisphere (top half) and the brainstem, the cord beyond
        let hemi = smoothPath([P(1, 12.5), P(4, 2), P(20, 0.4), P(40, 1.4), P(46, 6.4), P(46, 12.5)], closed: true)
        pen.fill(hemi, rgb(0.32, 0.24, 0.38))
        let stem = smoothPath([P(44, 6.4), P(56, 6), P(66, 5.2), P(78, 7.4), P(96, 7.6), P(96, 17.4), P(78, 17.6), P(66, 19.8), P(56, 19), P(44, 18.6)], closed: true)
        pen.fill(stem, rgb(0.30, 0.22, 0.36))
        pen.fill(oval(61, 12.5, 6.4, 6.6), rgb(0.36, 0.27, 0.42))
        pen.detail(seg(P(48, 12.5), P(96, 12.5)), rgb(0.18, 0.12, 0.22), 0.5)
        // the cortex: gyri along the edge
        let cortex = NSBezierPath()
        cortex.append(smoothPath([P(2.2, 11), P(3.4, 6), P(6, 2.6), P(12, 1.4)]))
        pen.stroke(cortex, rgb(0.78, 0.62, 0.82), 2.6, M.cortex.rawValue)
        // the thalamus and the lentiform nucleus, with the capsule between
        pen.fill(oval(30, 4.6, 4.4, 2.6), rgb(0.55, 0.45, 0.62))
        pen.fill(oval(30, 14.4, 4.4, 2.4), rgb(0.55, 0.45, 0.62))
        // the fibres: the fan, the capsule, the peduncle, the pons bundles, the pyramid, the crossing
        for (y0, c) in [(3.4, 0.0), (6, 1.0), (9, 2.0)] as [(CGFloat, CGFloat)] {
            pen.stroke(smoothPath([P(4 + c, y0), P(14, 6 + c * 0.6), P(24, 9.4)]), green, 0.8, M.corona.rawValue)
        }
        pen.stroke(seg(P(24, 9.4), P(36, 9.8)), green, 1.8, M.capsule.rawValue)
        pen.stroke(smoothPath([P(36, 9.8), P(46, 10.2), P(55, 10.2)]), green, 1.9, M.peduncle.rawValue)
        let bundles = NSBezierPath()
        for (x, y) in [(57.6, 9.2), (60, 10.8), (62.4, 9.4), (64.6, 10.8), (59.6, 8.4), (63.4, 11.6)] as [(CGFloat, CGFloat)] { bundles.append(oval(x, y, 0.95, 0.95)) }
        pen.fill(bundles, green, M.pons.rawValue)
        let fibresX = NSBezierPath()
        for x in [57.0, 60.0, 63.0, 66.0] as [CGFloat] { fibresX.move(to: P(x, 6.6)); fibresX.line(to: P(x + 0.4, 18.4)) }
        pen.detail(fibresX, rgb(0.62, 0.50, 0.70, 0.7), 0.5)
        pen.stroke(seg(P(67, 10.4), P(75, 10.4)), green, 2.2, M.pyramid.rawValue)
        pen.stroke(smoothPath([P(75, 10.4), P(79, 12.5), P(83, 14.8)]), green, 1.8, M.decussation.rawValue)
        pen.stroke(seg(P(83, 14.8), P(96, 14.8)), green.blended(withFraction: 0.4, of: AnatomyArt.bg)!, 1.6)
        pen.stroke(seg(P(75, 10.6), P(96, 10.6)), green.blended(withFraction: 0.6, of: AnatomyArt.bg)!, 0.6)
    }
}
