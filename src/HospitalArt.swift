import Cocoa

// ===========================================================================
// The hospital, drawn (src/Hospital.swift caches and composes it). A dollhouse cut through one floor of a hospital like
// LAU Medical Center - Rizk Hospital in Beirut: the ceiling slab along the top, the floor slab along the bottom, the
// rooms side by side between them, the corridor's floor running along the front, and outside at the right end the
// ambulance bay under its canopy with the city behind it.
//
// Everything still is drawn into THREE layers per department, cached as images per minute (HospitalView):
//   back   walls, windows (the sky of this minute, the city, the moon), furniture behind the people, the lying patients
//   front  what stands in front of the people behind it: counters, the triage desk, the OR's draped table, café tables,
//          the bassinets' clear fronts, the CT's ring
//   glow   what gives light, drawn after the night's dimming so it stays bright: screens, the lightbox, signs, lamps,
//          lit windows across the city
// and the live pieces are drawn every frame (cheap: small paths): ECG traces, the centrifuge, the CT table, the lift and
// the ER's sliding doors, the ambulance, the flag, the mug barista, the babies, steam, drips, zzz.
// Top-down (y grows downward), in bar points.
// ===========================================================================

enum HospitalArt {

    typealias L = HospitalLayout
    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
    static let ink = DoctorArt.ink
    static let space = CGColorSpaceCreateDeviceRGB()

    enum Layer: Int, CaseIterable { case back = 0, front = 1, glow = 2 }

    /// What the still picture depends on: the layout and the minute.
    struct Env: Equatable {
        let layout: HospitalLayout
        let clock: HospitalClock
        var night: Bool { clock.isNight }
    }

    // MARK: Helpers

    static func fill(_ r: NSRect, _ c: NSColor) { c.setFill(); NSBezierPath(rect: r).fill() }
    static func round(_ r: NSRect, _ rad: CGFloat, _ c: NSColor, edge: NSColor? = nil, line: CGFloat = 0.5) {
        let p = NSBezierPath(roundedRect: r, xRadius: rad, yRadius: rad)
        c.setFill(); p.fill()
        if let e = edge { e.setStroke(); p.lineWidth = line; p.stroke() }
    }
    static func oval(_ r: NSRect, _ c: NSColor, edge: NSColor? = nil, line: CGFloat = 0.5) {
        let p = NSBezierPath(ovalIn: r)
        c.setFill(); p.fill()
        if let e = edge { e.setStroke(); p.lineWidth = line; p.stroke() }
    }
    static func dot(_ c: CGPoint, _ r: CGFloat, _ col: NSColor) { oval(NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), col) }
    static func line(_ a: CGPoint, _ b: CGPoint, _ c: NSColor, _ w: CGFloat, cap: NSBezierPath.LineCapStyle = .round) {
        let p = NSBezierPath(); p.move(to: a); p.line(to: b); p.lineWidth = w; p.lineCapStyle = cap; c.setStroke(); p.stroke()
    }
    static func vgrad(_ r: NSRect, _ top: NSColor, _ bottom: NSColor, path: NSBezierPath? = nil) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        (path ?? NSBezierPath(rect: r)).addClip()
        let grad = CGGradient(colorsSpace: space, colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1])!
        g.drawLinearGradient(grad, start: CGPoint(x: 0, y: r.minY), end: CGPoint(x: 0, y: r.maxY), options: [])
        g.restoreGState()
    }
    static func glow(_ c: CGPoint, _ radius: CGFloat, _ col: NSColor, _ alpha: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext, alpha > 0.005 else { return }
        let grad = CGGradient(colorsSpace: space, colors: [col.withAlphaComponent(alpha).cgColor, col.withAlphaComponent(0).cgColor] as CFArray,
                              locations: [0, 1])!
        g.drawRadialGradient(grad, startCenter: c, startRadius: 0, endCenter: c, endRadius: radius, options: [])
    }
    static func mix(_ a: NSColor, _ b: NSColor, _ k: CGFloat) -> NSColor { a.blended(withFraction: min(1, max(0, k)), of: b) ?? a }
    static func lighter(_ c: NSColor, _ k: CGFloat) -> NSColor { mix(c, .white, k) }
    static func darker(_ c: NSColor, _ k: CGFloat) -> NSColor { mix(c, .black, k) }

    static func font(_ size: CGFloat, _ w: NSFont.Weight = .bold) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: w)
        guard let d = base.fontDescriptor.withDesign(.rounded) else { return base }
        return NSFont(descriptor: d, size: size) ?? base
    }
    @discardableResult
    static func text(_ s: String, _ f: NSFont, _ c: NSColor, x: CGFloat, midY: CGFloat, align: CGFloat = 0.5) -> CGSize {
        let a: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: c]
        let sz = (s as NSString).size(withAttributes: a)
        (s as NSString).draw(at: NSPoint(x: x - sz.width * align, y: midY - sz.height / 2), withAttributes: a)
        return sz
    }
    static func textWidth(_ s: String, _ f: NSFont) -> CGFloat { (s as NSString).size(withAttributes: [.font: f]).width }

    /// Cheap deterministic noise, 0 ..< 1.
    static func hash(_ a: Int, _ b: Int, _ c: Int = 0) -> CGFloat {
        var h = UInt32(truncatingIfNeeded: a &* 73856093 ^ b &* 19349663 ^ c &* 83492791)
        h ^= h >> 13; h = h &* 0x5bd1e995; h ^= h >> 15
        return CGFloat(h % 1000) / 1000
    }

    // MARK: Sky and the city

    /// The sky for a minute of the day (top, horizon): night, dawn, the blue day, the gold and pink of dusk.
    static func sky(_ minute: Int) -> (NSColor, NSColor) {
        let h = CGFloat(minute) / 60
        let keys: [(CGFloat, NSColor, NSColor)] = [
            (0, rgb(0.05, 0.06, 0.18), rgb(0.13, 0.12, 0.34)),
            (5.0, rgb(0.05, 0.06, 0.18), rgb(0.13, 0.12, 0.34)),
            (6.0, rgb(0.30, 0.32, 0.64), rgb(0.98, 0.64, 0.52)),
            (7.2, rgb(0.50, 0.74, 0.98), rgb(1.00, 0.88, 0.72)),
            (9.0, rgb(0.33, 0.62, 0.98), rgb(0.70, 0.87, 1.00)),
            (16.4, rgb(0.33, 0.62, 0.98), rgb(0.70, 0.87, 1.00)),
            (17.5, rgb(0.42, 0.48, 0.86), rgb(1.00, 0.68, 0.44)),
            (18.3, rgb(0.26, 0.20, 0.52), rgb(0.94, 0.44, 0.42)),
            (19.3, rgb(0.09, 0.09, 0.26), rgb(0.22, 0.16, 0.40)),
            (24, rgb(0.05, 0.06, 0.18), rgb(0.13, 0.12, 0.34)),
        ]
        for i in 0..<(keys.count - 1) where h >= keys[i].0 && h <= keys[i + 1].0 {
            let k = (h - keys[i].0) / max(0.01, keys[i + 1].0 - keys[i].0)
            return (mix(keys[i].1, keys[i + 1].1, k), mix(keys[i].2, keys[i + 1].2, k))
        }
        return (keys[0].1, keys[0].2)
    }
    static func isDark(_ minute: Int) -> Bool { minute < 5 * 60 + 40 || minute > 19 * 60 + 10 }

    /// The city across a stretch of the bar (world x, so neighbouring windows show one city): blocks with balconies
    /// and windows, the sea behind them; at night the windows are lit (glow layer).
    static func drawCity(from x0: CGFloat, to x1: CGFloat, base: CGFloat, top: CGFloat, minute: Int, layer: Layer) {
        let dark = isDark(minute)
        let dusk = !dark && (minute > 17 * 60 + 20 || minute < 7 * 60 + 10)
        let far = dark ? rgb(0.13, 0.12, 0.27) : (dusk ? rgb(0.50, 0.40, 0.60) : rgb(0.66, 0.74, 0.86))
        let near = dark ? rgb(0.08, 0.07, 0.17) : (dusk ? rgb(0.36, 0.28, 0.46) : rgb(0.84, 0.80, 0.74))
        let room = base - top
        var i = Int(floor((x0 + 2000) / 5.0))
        while CGFloat(i) * 5.0 - 2000 < x1 {
            let bx = CGFloat(i) * 5.0 - 2000
            // the far row (taller, paler) and the near row (with windows)
            let hf = room * (0.45 + 0.45 * hash(i, 3))
            let hn = room * (0.20 + 0.42 * hash(i, 7))
            let wn = 3.4 + 2.2 * hash(i, 11)
            if layer == .back {
                fill(NSRect(x: bx, y: base - hf, width: 5.2, height: hf), far)
                let nb = NSRect(x: bx + 0.4, y: base - hn, width: wn, height: hn)
                fill(nb, near)
                if !dark {
                    let win = dusk ? rgb(0.98, 0.78, 0.50, 0.7) : rgb(0.52, 0.62, 0.78)
                    var wy = nb.minY + 1.0
                    while wy < base - 1.2 {
                        var wx = nb.minX + 0.7
                        while wx < nb.maxX - 0.8 { fill(NSRect(x: wx, y: wy, width: 0.7, height: 0.8), win); wx += 1.5 }
                        wy += 1.9
                    }
                    // a balcony line now and then
                    if hash(i, 13) > 0.5 { fill(NSRect(x: nb.minX, y: nb.minY + 2.6, width: nb.width, height: 0.35), lighter(near, 0.3)) }
                }
            } else if layer == .glow && dark {
                var wy = base - hn + 1.0, row = 0
                while wy < base - 1.2 {
                    var wx = bx + 1.1, col = 0
                    while wx < bx + 0.4 + wn - 0.8 {
                        if hash(i, row, col) > 0.48 {
                            fill(NSRect(x: wx, y: wy, width: 0.7, height: 0.8), hash(i, row, col + 9) > 0.8 ? rgb(0.78, 0.86, 1.0, 0.85) : rgb(1.0, 0.82, 0.46, 0.92))
                        }
                        wx += 1.5; col += 1
                    }
                    wy += 1.9; row += 1
                }
                if hash(i, 5) > 0.86 { dot(CGPoint(x: bx + 2.6, y: base - hf + 0.6), 0.35, rgb(1, 0.25, 0.25, 0.9)) }   // a mast light
            }
            i += 1
        }
    }

    /// A window onto Beirut at this minute: the sky, the sun or the moon, the sea, the city; a white frame.
    static func drawWindow(_ r: NSRect, _ env: Env, layer: Layer) {
        let m = env.clock.minuteOfDay
        let p = NSBezierPath(roundedRect: r, xRadius: 0.8, yRadius: 0.8)
        let h = CGFloat(m) / 60
        if layer == .back {
            let (top, low) = sky(m)
            vgrad(r, top, low, path: p)
            guard let g = NSGraphicsContext.current?.cgContext else { return }
            g.saveGState(); p.addClip()
            // the sun across the day, the moon at night (world x, so it is the same sun in every window)
            if h > 6.1 && h < 18.4 {
                let k = (h - 6.1) / 12.3
                let sy = r.maxY - 2 - sin(k * .pi) * (r.height - 2.5)
                let sx = r.minX + r.width * (0.15 + 0.7 * k)
                glow(CGPoint(x: sx, y: sy), 4.2, rgb(1, 0.92, 0.55), 0.5)
                dot(CGPoint(x: sx, y: sy), 1.5, rgb(1, 0.94, 0.62))
            }
            // the sea, then the city
            fill(NSRect(x: r.minX, y: r.maxY - r.height * 0.36, width: r.width, height: r.height * 0.36),
                 isDark(m) ? rgb(0.08, 0.10, 0.26) : rgb(0.24, 0.50, 0.80))
            drawCity(from: r.minX, to: r.maxX, base: r.maxY, top: r.minY + r.height * 0.32, minute: m, layer: .back)
            g.restoreGState()
            // frame, mullion, sill
            NSColor.white.withAlphaComponent(0.95).setStroke()
            let bars = NSBezierPath()
            bars.move(to: CGPoint(x: r.midX, y: r.minY)); bars.line(to: CGPoint(x: r.midX, y: r.maxY))
            bars.lineWidth = 0.6; bars.stroke()
            p.lineWidth = 1.1; p.stroke()
            ink.withAlphaComponent(0.35).setStroke(); p.lineWidth = 0.35; p.stroke()
            fill(NSRect(x: r.minX - 0.8, y: r.maxY + 0.3, width: r.width + 1.6, height: 0.9), rgb(0.96, 0.96, 0.98))
        } else if layer == .glow {
            guard let g = NSGraphicsContext.current?.cgContext else { return }
            g.saveGState(); p.addClip()
            if isDark(m) {
                // the stars and the moon over Beirut
                for k in 0..<Int(r.width / 3) {
                    let sx = r.minX + hash(Int(r.minX), k) * r.width, sy = r.minY + hash(k, Int(r.minX)) * r.height * 0.5
                    dot(CGPoint(x: sx, y: sy), 0.28, NSColor.white.withAlphaComponent(0.55 + 0.4 * hash(k, 3)))
                }
                let k = CGFloat(((m + 300) % 1440)) / 600
                let mx = r.minX + r.width * (0.2 + 0.6 * min(1, k)), my = r.minY + 3.0
                glow(CGPoint(x: mx, y: my), 4.5, rgb(0.85, 0.88, 1), 0.35)
                dot(CGPoint(x: mx, y: my), 1.7, rgb(1, 0.97, 0.84))
                dot(CGPoint(x: mx + 0.9, y: my - 0.5), 1.45, sky(m).0)
                drawCity(from: r.minX, to: r.maxX, base: r.maxY, top: r.minY + r.height * 0.32, minute: m, layer: .glow)
            }
            g.restoreGState()
        }
    }

    // MARK: The building

    static let concrete = (rgb(0.38, 0.35, 0.42), rgb(0.25, 0.23, 0.30))

    struct Room { let wall: NSColor; let low: NSColor; let floor: NSColor }

    static func room(_ d: HospitalDept) -> Room {
        switch d {
        case .cafe: return Room(wall: rgb(0.95, 0.80, 0.63), low: rgb(0.64, 0.42, 0.28), floor: rgb(0.70, 0.52, 0.37))
        case .maternity: return Room(wall: rgb(0.97, 0.79, 0.85), low: rgb(0.90, 0.60, 0.71), floor: rgb(0.88, 0.82, 0.85))
        case .pharmacy: return Room(wall: rgb(0.74, 0.91, 0.81), low: rgb(0.44, 0.74, 0.58), floor: rgb(0.80, 0.87, 0.85))
        case .elevator: return Room(wall: rgb(0.78, 0.80, 0.86), low: rgb(0.62, 0.64, 0.72), floor: rgb(0.70, 0.72, 0.78))
        case .icu: return Room(wall: rgb(0.76, 0.87, 0.97), low: rgb(0.54, 0.68, 0.88), floor: rgb(0.78, 0.84, 0.91))
        case .or: return Room(wall: rgb(0.56, 0.82, 0.78), low: rgb(0.38, 0.66, 0.64), floor: rgb(0.60, 0.72, 0.72))
        case .lab: return Room(wall: rgb(0.87, 0.85, 0.98), low: rgb(0.68, 0.64, 0.90), floor: rgb(0.82, 0.82, 0.91))
        case .xray: return Room(wall: rgb(0.34, 0.40, 0.56), low: rgb(0.25, 0.29, 0.43), floor: rgb(0.44, 0.48, 0.58))
        case .er: return Room(wall: rgb(0.97, 0.93, 0.83), low: rgb(0.88, 0.50, 0.48), floor: rgb(0.85, 0.83, 0.79))
        case .bay: return Room(wall: rgb(0.5, 0.5, 0.5), low: rgb(0.4, 0.4, 0.4), floor: rgb(0.30, 0.28, 0.33))
        }
    }

    /// Draws one layer of everything still that falls inside `clip` (a tile: a department and a point either side).
    static func drawStill(_ layer: Layer, _ env: Env, clip: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.clip(to: clip)
        defer { g.restoreGState() }
        let Lo = env.layout
        for (i, d) in Lo.depts.enumerated() {
            let r = Lo.rects[i]
            guard r.maxX >= clip.minX - 2 && r.minX <= clip.maxX + 2 else { continue }
            g.saveGState()
            drawDept(d, r, layer, env, first: i == 0)
            g.restoreGState()
        }
    }

    static func drawDept(_ d: HospitalDept, _ r: NSRect, _ layer: Layer, _ env: Env, first: Bool) {
        if layer == .back && d != .bay { drawShell(d, r, env, first: first) }
        switch d {
        case .cafe: cafe(r, layer, env)
        case .maternity: maternity(r, layer, env)
        case .pharmacy: pharmacy(r, layer, env)
        case .elevator: elevator(r, layer, env)
        case .icu: icu(r, layer, env)
        case .or: operatingRoom(r, layer, env)
        case .lab: lab(r, layer, env)
        case .xray: radiology(r, layer, env)
        case .er: emergency(r, layer, env)
        case .bay: bay(r, layer, env)
        }
        if d != .bay {
            if layer == .back { drawSign(d, r, env) }
            if layer == .glow { drawLamps(d, r, env) }
        }
        if layer == .back && d == .bay { drawSlabFront(r) }
    }

    /// Ceiling, wall, the lower wall and its rail, the floor, the slab's cut edge, the partition on the left.
    static func drawShell(_ d: HospitalDept, _ r: NSRect, _ env: Env, first: Bool) {
        let rm = room(d)
        // the ceiling slab, cut
        vgrad(NSRect(x: r.minX, y: 0, width: r.width, height: L.ceiling), concrete.0, concrete.1)
        fill(NSRect(x: r.minX, y: L.ceiling - 0.35, width: r.width, height: 0.35), rgb(0.18, 0.16, 0.22))
        // the wall
        let wall = NSRect(x: r.minX, y: L.ceiling, width: r.width, height: 17.6 - L.ceiling)
        vgrad(wall, lighter(rm.wall, 0.10), rm.wall)
        if d == .or {
            // tiles
            darker(rm.wall, 0.08).setStroke()
            let grid = NSBezierPath()
            var gx = r.minX + 3
            while gx < r.maxX { grid.move(to: CGPoint(x: gx, y: L.ceiling)); grid.line(to: CGPoint(x: gx, y: 17.6)); gx += 4 }
            var gy = L.ceiling + 3
            while gy < 17.6 { grid.move(to: CGPoint(x: r.minX, y: gy)); grid.line(to: CGPoint(x: r.maxX, y: gy)); gy += 4 }
            grid.lineWidth = 0.3; grid.stroke()
        }
        let low = NSRect(x: r.minX, y: 17.6, width: r.width, height: L.wallFoot - 17.6)
        vgrad(low, lighter(rm.low, 0.06), darker(rm.low, 0.06))
        if d == .cafe {
            // wood panelling
            darker(rm.low, 0.22).setStroke()
            let slats = NSBezierPath(); var sx = r.minX + 2
            while sx < r.maxX { slats.move(to: CGPoint(x: sx, y: 17.9)); slats.line(to: CGPoint(x: sx, y: L.wallFoot)); sx += 3 }
            slats.lineWidth = 0.3; slats.stroke()
        }
        fill(NSRect(x: r.minX, y: 17.2, width: r.width, height: 0.75), rgb(0.97, 0.97, 0.98, 0.9))          // the rail
        fill(NSRect(x: r.minX, y: 17.95, width: r.width, height: 0.3), darker(rm.low, 0.3).withAlphaComponent(0.5))
        fill(NSRect(x: r.minX, y: L.wallFoot - 0.7, width: r.width, height: 0.7), darker(rm.low, 0.35))       // skirting
        // the floor: lighter at the back, a sheen, faint seams
        let floor = NSRect(x: r.minX, y: L.wallFoot, width: r.width, height: L.slab - L.wallFoot)
        vgrad(floor, lighter(rm.floor, 0.12), darker(rm.floor, 0.06))
        if d == .cafe {
            darker(rm.floor, 0.25).setStroke()
            let planks = NSBezierPath(); var px = r.minX + 1.5
            while px < r.maxX { planks.move(to: CGPoint(x: px, y: L.wallFoot)); planks.line(to: CGPoint(x: px - 1.2, y: L.slab)); px += 5 }
            planks.lineWidth = 0.3; planks.stroke()
        } else {
            darker(rm.floor, 0.10).setStroke()
            let seams = NSBezierPath(); var px = r.minX + 4
            while px < r.maxX { seams.move(to: CGPoint(x: px, y: L.wallFoot)); seams.line(to: CGPoint(x: px - 1.5, y: L.slab)); px += 8 }
            seams.lineWidth = 0.25; seams.stroke()
        }
        fill(NSRect(x: r.minX, y: L.wallFoot + 1.4, width: r.width, height: 0.5), NSColor.white.withAlphaComponent(0.10))
        drawSlabFront(r)
        // the partition wall on the left (seen edge on), with its cut face
        if !first {
            let pw = NSRect(x: r.minX - 1.0, y: L.ceiling, width: 2.0, height: L.wallFoot - L.ceiling)
            vgrad(pw, rgb(0.92, 0.92, 0.94), rgb(0.80, 0.80, 0.84))
            fill(NSRect(x: pw.minX, y: pw.minY, width: 0.35, height: pw.height), rgb(0.62, 0.62, 0.68))
            fill(NSRect(x: pw.maxX - 0.35, y: pw.minY, width: 0.35, height: pw.height), rgb(0.62, 0.62, 0.68))
        }
    }

    static func drawSlabFront(_ r: NSRect) {
        vgrad(NSRect(x: r.minX, y: L.slab, width: r.width, height: L.height - L.slab), rgb(0.30, 0.27, 0.34), rgb(0.17, 0.15, 0.21))
        fill(NSRect(x: r.minX, y: L.slab, width: r.width, height: 0.4), NSColor.white.withAlphaComponent(0.22))
    }

    /// The department's sign, hanging from the ceiling.
    static func drawSign(_ d: HospitalDept, _ r: NSRect, _ env: Env) {
        let (label, color, u): (String, NSColor, CGFloat)
        switch d {
        case .cafe: (label, color, u) = ("CAFÉ", rgb(0.58, 0.34, 0.20), 0.47)
        case .maternity: (label, color, u) = ("MATERNITY", rgb(0.86, 0.36, 0.56), 0.24)
        case .pharmacy: (label, color, u) = ("PHARMACY", rgb(0.16, 0.56, 0.36), 0.62)
        case .elevator: return
        case .icu: (label, color, u) = ("ICU", rgb(0.22, 0.42, 0.78), 0.66)
        case .or: (label, color, u) = ("OR 2", rgb(0.14, 0.46, 0.46), 0.86)
        case .lab: (label, color, u) = ("LAB", rgb(0.44, 0.34, 0.80), 0.66)
        case .xray: (label, color, u) = ("X-RAY · CT", rgb(0.86, 0.62, 0.10), 0.62)
        case .er: (label, color, u) = ("EMERGENCY", rgb(0.84, 0.16, 0.20), 0.56)
        case .bay: return
        }
        if d == .cafe || d == .er { return }       // the café has its board, the ER its triage sign and the bay's big one
        let f = font(4.6, .heavy)
        let w = textWidth(label, f) + 5
        let cx = min(max(r.minX + r.width * u, r.minX + w / 2 + 2), r.maxX - w / 2 - 2)
        let box = NSRect(x: cx - w / 2, y: 3.0, width: w, height: 4.4)
        line(CGPoint(x: box.minX + 2, y: L.ceiling), CGPoint(x: box.minX + 2, y: box.minY), rgb(0.5, 0.5, 0.55), 0.3)
        line(CGPoint(x: box.maxX - 2, y: L.ceiling), CGPoint(x: box.maxX - 2, y: box.minY), rgb(0.5, 0.5, 0.55), 0.3)
        round(box, 1.0, color, edge: darker(color, 0.35), line: 0.4)
        text(label, f, .white, x: box.midX, midY: box.midY + 0.1)
    }

    /// Ceiling lights: a bright bar every ~26 pt; at night every other one, each with a warm pool on the wall.
    static func drawLamps(_ d: HospitalDept, _ r: NSRect, _ env: Env) {
        let n = max(1, Int((r.width / 26).rounded()))
        for k in 0..<n {
            let cx = r.minX + r.width * (CGFloat(k) + 0.5) / CGFloat(n)
            let on = !env.night || (k + d.rawValue) % 2 == 0
            round(NSRect(x: cx - 3.5, y: L.ceiling - 0.2, width: 7, height: 0.9), 0.4, on ? rgb(1, 0.98, 0.90) : rgb(0.62, 0.62, 0.66))
            guard on else { continue }
            if env.night {
                glow(CGPoint(x: cx, y: L.ceiling + 1), 12, rgb(1, 0.80, 0.52), 0.22)
                glow(CGPoint(x: cx, y: L.wallFoot), 9, rgb(1, 0.78, 0.50), 0.10)
            } else {
                glow(CGPoint(x: cx, y: L.ceiling + 0.5), 8, rgb(1, 0.98, 0.90), 0.16)
            }
        }
    }

    // MARK: The café

    static func cafe(_ r: NSRect, _ layer: Layer, _ env: Env) {
        func X(_ u: CGFloat) -> CGFloat { r.minX + r.width * u }
        let win = NSRect(x: X(HU.cafeWindow.0), y: 4.6, width: X(HU.cafeWindow.1) - X(HU.cafeWindow.0), height: 10.0)
        let c0 = X(HU.cafeCounter.0), c1 = X(HU.cafeCounter.1)
        switch layer {
        case .back:
            drawWindow(win, env, layer: .back)
            // the chalkboard menu
            let board = NSRect(x: X(0.35), y: 4.4, width: X(0.57) - X(0.35), height: 7.6)
            round(board.insetBy(dx: -0.7, dy: -0.7), 0.8, rgb(0.62, 0.40, 0.24))
            fill(board, rgb(0.16, 0.26, 0.22))
            text("CAFÉ", font(3.6, .heavy), rgb(1, 0.92, 0.70), x: board.midX, midY: board.minY + 2.1)
            for k in 0..<3 {
                let y = board.minY + 4.0 + CGFloat(k) * 1.2
                fill(NSRect(x: board.minX + 1.2, y: y, width: board.width * 0.5, height: 0.35), NSColor.white.withAlphaComponent(0.6))
                fill(NSRect(x: board.maxX - 3.2, y: y, width: 2.0, height: 0.35), rgb(1, 0.85, 0.5, 0.8))
            }
            // shelves of cups and tins behind the counter
            for (k, sy) in [8.6, 12.8].enumerated() {
                fill(NSRect(x: c0 + 1, y: sy, width: c1 - c0 - 2, height: 0.7), rgb(0.50, 0.32, 0.20))
                var cx = c0 + 2.5, j = 0
                while cx < c1 - 2.5 {
                    if (j + k) % 3 == 2 {
                        round(NSRect(x: cx - 1.2, y: sy - 3.0, width: 2.4, height: 3.0), 0.4, j % 2 == 0 ? rgb(0.80, 0.18, 0.20) : rgb(0.30, 0.20, 0.14))
                    } else {
                        round(NSRect(x: cx - 1.0, y: sy - 1.8, width: 2.0, height: 1.8), 0.5, rgb(1, 0.98, 0.94), edge: ink.withAlphaComponent(0.4), line: 0.3)
                    }
                    cx += 3.2; j += 1
                }
            }
            // a pendant lamp over each table, and the bistro chairs (behind whoever sits on them)
            for u in HU.cafeTables {
                let tx = X(u)
                line(CGPoint(x: tx, y: L.ceiling), CGPoint(x: tx, y: 7.4), rgb(0.2, 0.18, 0.2), 0.3)
                let shade = NSBezierPath()
                shade.move(to: CGPoint(x: tx - 1.2, y: 7.4)); shade.line(to: CGPoint(x: tx + 1.2, y: 7.4))
                shade.line(to: CGPoint(x: tx + 2.8, y: 9.6)); shade.line(to: CGPoint(x: tx - 2.8, y: 9.6)); shade.close()
                rgb(0.20, 0.42, 0.40).setFill(); shade.fill()
                for s in [CGFloat(-1), 1] {
                    let sx = tx + s * 8.5
                    fill(NSRect(x: sx - 2.6, y: 21.2, width: 5.2, height: 0.8), rgb(0.20, 0.18, 0.20))
                    line(CGPoint(x: sx - 2.2, y: 22), CGPoint(x: sx - 2.6, y: L.backLane), rgb(0.20, 0.18, 0.20), 0.5)
                    line(CGPoint(x: sx + 2.2, y: 22), CGPoint(x: sx + 2.6, y: L.backLane), rgb(0.20, 0.18, 0.20), 0.5)
                    line(CGPoint(x: sx - s * 2.6, y: 15.4), CGPoint(x: sx - s * 2.6, y: 21.4), rgb(0.20, 0.18, 0.20), 0.6)
                }
            }
        case .front:
            // the café tables (over the sitters' knees), a plate of ka'ak on one
            for (k, u) in HU.cafeTables.enumerated() {
                let tx = X(u)
                oval(NSRect(x: tx - 5.2, y: 19.0, width: 10.4, height: 1.6), rgb(0.86, 0.66, 0.46), edge: ink.withAlphaComponent(0.5), line: 0.35)
                fill(NSRect(x: tx - 0.5, y: 20.4, width: 1.0, height: 5.0), rgb(0.22, 0.20, 0.22))
                oval(NSRect(x: tx - 3.0, y: 25.0, width: 6.0, height: 1.2), rgb(0.22, 0.20, 0.22))
                if k == 0 {
                    oval(NSRect(x: tx - 2.2, y: 18.4, width: 4.4, height: 0.9), .white)
                    let ring = NSBezierPath(ovalIn: NSRect(x: tx - 1.5, y: 17.6, width: 3.0, height: 1.2))
                    rgb(0.86, 0.60, 0.30).setStroke(); ring.lineWidth = 0.6; ring.stroke()
                }
            }
            // the counter: marble top, wooden front
            let top = NSRect(x: c0, y: 17.9, width: c1 - c0, height: 1.0)
            vgrad(NSRect(x: c0, y: 18.9, width: c1 - c0, height: 26.8 - 18.9), rgb(0.62, 0.40, 0.26), rgb(0.46, 0.28, 0.18))
            rgb(0.36, 0.22, 0.14).setStroke()
            let slats = NSBezierPath(); var sx = c0 + 2
            while sx < c1 { slats.move(to: CGPoint(x: sx, y: 19.4)); slats.line(to: CGPoint(x: sx, y: 26.4)); sx += 2.6 }
            slats.lineWidth = 0.35; slats.stroke()
            round(top, 0.4, rgb(0.96, 0.95, 0.92), edge: ink.withAlphaComponent(0.4), line: 0.35)
            fill(NSRect(x: c0, y: 26.8, width: c1 - c0, height: 0.8), rgb(0.20, 0.14, 0.12))
            // the pastry case: ka'ak, croissants, manakish with za'atar
            let pc = NSRect(x: X(0.61), y: 13.6, width: X(0.73) - X(0.61), height: 4.3)
            fill(pc, rgb(0.86, 0.94, 1.0, 0.35))
            fill(NSRect(x: pc.minX, y: pc.midY, width: pc.width, height: 0.35), rgb(0.8, 0.85, 0.9))
            var px = pc.minX + 1.6, k = 0
            while px < pc.maxX - 1.2 {
                let c = CGPoint(x: px, y: pc.midY - 0.9)
                switch k % 3 {
                case 0:
                    let ring = NSBezierPath(ovalIn: NSRect(x: c.x - 1.2, y: c.y - 0.6, width: 2.4, height: 1.2)); rgb(0.86, 0.58, 0.28).setStroke(); ring.lineWidth = 0.55; ring.stroke()
                case 1: oval(NSRect(x: c.x - 1.2, y: c.y - 0.5, width: 2.4, height: 1.0), rgb(0.94, 0.70, 0.34))
                default:
                    oval(NSRect(x: c.x - 1.3, y: c.y - 0.45, width: 2.6, height: 0.9), rgb(0.92, 0.80, 0.56))
                    dot(CGPoint(x: c.x - 0.4, y: c.y), 0.25, rgb(0.36, 0.48, 0.18)); dot(CGPoint(x: c.x + 0.5, y: c.y - 0.1), 0.25, rgb(0.36, 0.48, 0.18))
                }
                let c2 = CGPoint(x: px + 0.6, y: pc.maxY - 0.8)
                oval(NSRect(x: c2.x - 1.2, y: c2.y - 0.45, width: 2.4, height: 0.9), k % 2 == 0 ? rgb(0.92, 0.80, 0.56) : rgb(0.80, 0.50, 0.26))
                px += 3.0; k += 1
            }
            round(pc, 0.4, .clear, edge: rgb(0.9, 0.95, 1, 0.9), line: 0.4)
            // the espresso machine
            let em = NSRect(x: X(HU.cafeMachine.0), y: 11.6, width: X(HU.cafeMachine.1) - X(HU.cafeMachine.0), height: 6.3)
            vgrad(em, rgb(0.92, 0.92, 0.96), rgb(0.62, 0.64, 0.70), path: NSBezierPath(roundedRect: em, xRadius: 0.8, yRadius: 0.8))
            round(NSRect(x: em.minX, y: em.minY - 0.8, width: em.width, height: 1.1), 0.4, rgb(0.80, 0.18, 0.20))
            fill(NSRect(x: em.minX + 1.2, y: em.minY + 2.0, width: em.width - 2.4, height: 0.9), rgb(0.30, 0.30, 0.34))
            for gx in [em.minX + em.width * 0.32, em.minX + em.width * 0.68] {
                fill(NSRect(x: gx - 0.6, y: em.minY + 2.9, width: 1.2, height: 1.2), rgb(0.25, 0.25, 0.28))
                round(NSRect(x: gx - 0.9, y: em.maxY - 1.6, width: 1.8, height: 1.6), 0.4, .white)
            }
            round(em, 0.8, .clear, edge: ink.withAlphaComponent(0.45), line: 0.35)
        case .glow:
            drawWindow(win, env, layer: .glow)
            for u in HU.cafeTables {
                glow(CGPoint(x: X(u), y: 9.8), env.night ? 9 : 6, rgb(1, 0.82, 0.50), env.night ? 0.5 : 0.35)
                oval(NSRect(x: X(u) - 1.0, y: 9.2, width: 2.0, height: 1.0), rgb(1, 0.92, 0.70))
            }
        }
    }

    // MARK: Maternity

    static func maternity(_ r: NSRect, _ layer: Layer, _ env: Env) {
        func X(_ u: CGFloat) -> CGFloat { r.minX + r.width * u }
        let win = NSRect(x: X(HU.matWindow.0), y: 4.6, width: X(HU.matWindow.1) - X(HU.matWindow.0), height: 8.4)
        let b0 = X(HU.momBed.0), b1 = X(HU.momBed.1)
        switch layer {
        case .back:
            drawWindow(win, env, layer: .back)
            // bunting and a "Mabrouk" banner (congratulations)
            let g0 = X(0.03), g1 = X(0.52)
            let rope = NSBezierPath(); rope.move(to: CGPoint(x: g0, y: 3.4)); rope.curve(to: CGPoint(x: g1, y: 3.4), controlPoint1: CGPoint(x: g0 + 10, y: 6.0), controlPoint2: CGPoint(x: g1 - 10, y: 6.0))
            rgb(0.6, 0.4, 0.5).setStroke(); rope.lineWidth = 0.3; rope.stroke()
            let flags = [rgb(1, 0.55, 0.72), .white, rgb(0.60, 0.78, 1), rgb(1, 0.86, 0.40)]
            var k = 0, fx = g0 + 2
            while fx < g1 - 1.5 {
                let t = (fx - g0) / (g1 - g0)
                let fy = 3.4 + 2.6 * 4 * t * (1 - t) * 0.75
                let f = NSBezierPath(); f.move(to: CGPoint(x: fx - 1.1, y: fy)); f.line(to: CGPoint(x: fx + 1.1, y: fy)); f.line(to: CGPoint(x: fx, y: fy + 2.2)); f.close()
                flags[k % flags.count].setFill(); f.fill()
                fx += 3.1; k += 1
            }
            // the bassinets: stands and the back of the clear tubs
            for u in HU.cribs {
                let cx = X(u)
                line(CGPoint(x: cx - 3.4, y: L.backLane), CGPoint(x: cx + 2.6, y: 20.6), rgb(0.70, 0.72, 0.78), 0.5)
                line(CGPoint(x: cx + 3.4, y: L.backLane), CGPoint(x: cx - 2.6, y: 20.6), rgb(0.70, 0.72, 0.78), 0.5)
                round(NSRect(x: cx - 4.4, y: 16.2, width: 8.8, height: 4.4), 1.4, rgb(0.92, 0.96, 1.0, 0.75))
            }
            // the bed, mum and her baby
            drawBed(b0, b1, top: 19.4, headAt: b0)
            round(NSRect(x: b0 - 0.6, y: 13.2, width: 2.4, height: 8.4), 0.9, rgb(0.96, 0.62, 0.74), edge: ink.withAlphaComponent(0.6), line: 0.4)
            let pillow = NSBezierPath(roundedRect: NSRect(x: b0 + 1.4, y: 13.8, width: 5.8, height: 6.0), xRadius: 2, yRadius: 2)
            FolkArt.solid(pillow, .white, rgb(0.92, 0.92, 0.96), line: 0.4)
            drawLying(head: CGPoint(x: b0 + 5.0, y: 15.6), toward: 1, length: b1 - b0 - 6.0, bedTop: 19.4, skin: 1, hair: 2, hairLong: true,
                      blanket: rgb(0.62, 0.50, 0.86), awake: !env.night, raised: 2.6)
            // the baby on her chest
            let bc = CGPoint(x: b0 + 10.6, y: 15.4)
            FolkArt.solid(NSBezierPath(roundedRect: NSRect(x: bc.x - 2.4, y: bc.y - 1.2, width: 4.8, height: 2.4), xRadius: 1.2, yRadius: 1.2), rgb(0.80, 0.90, 1), line: 0.35)
            FolkArt.solid(NSBezierPath(ovalIn: NSRect(x: bc.x - 3.6, y: bc.y - 1.7, width: 2.4, height: 2.4)), FolkArt.skins[1].0, line: 0.35)
        case .front:
            // the clear fronts of the bassinets, each with its name card
            for (i, u) in HU.cribs.enumerated() {
                let cx = X(u)
                let tub = NSRect(x: cx - 4.4, y: 17.2, width: 8.8, height: 3.6)
                round(tub, 1.4, rgb(0.90, 0.96, 1.0, 0.45), edge: NSColor.white.withAlphaComponent(0.95), line: 0.5)
                round(NSRect(x: cx - 1.6, y: 18.2, width: 3.2, height: 1.6), 0.3, i == 1 ? rgb(0.70, 0.82, 1) : rgb(1, 0.72, 0.84))
            }
        case .glow:
            drawWindow(win, env, layer: .glow)
        }
    }

    /// Someone lying in a bed: the head on the pillow at `c`, hair, eyes shut or happy, and the body under a blanket from
    /// the shoulders to the feet `length` away (toward +x when `dir` is 1), lying on `bedTop`. `raised` sits the
    /// shoulders up (mum, propped on her pillows). length 0: the head alone (the OR's drapes cover the rest).
    static func drawLying(head c: CGPoint, toward dir: CGFloat, length: CGFloat, bedTop: CGFloat, skin: Int, hair: Int, hairLong: Bool = false,
                          blanket: NSColor, awake: Bool, raised: CGFloat = 0, cap: NSColor? = nil) {
        let sk = FolkArt.skins[min(skin, FolkArt.skins.count - 1)], hc = FolkArt.hairs[min(hair, FolkArt.hairs.count - 1)]
        if length > 4 {
            let xs = c.x + dir * 2.6, xe = c.x + dir * length
            let shoulder = min(c.y + 1.4, bedTop - 1.6)
            let top = bedTop - 3.0 - raised * 0.35
            let bl = NSBezierPath()
            bl.move(to: CGPoint(x: xs, y: bedTop + 0.5))
            bl.line(to: CGPoint(x: xs, y: shoulder + 1.2))
            bl.curve(to: CGPoint(x: xs + dir * 3.0, y: top), controlPoint1: CGPoint(x: xs, y: shoulder - 0.2), controlPoint2: CGPoint(x: xs + dir * 1.2, y: top))
            bl.curve(to: CGPoint(x: xe - dir * 3.4, y: bedTop - 2.0), controlPoint1: CGPoint(x: xs + dir * (length * 0.45), y: top - 0.4), controlPoint2: CGPoint(x: xe - dir * 6, y: bedTop - 2.4))
            bl.curve(to: CGPoint(x: xe, y: bedTop - 0.6), controlPoint1: CGPoint(x: xe - dir * 2.6, y: bedTop - 4.2), controlPoint2: CGPoint(x: xe, y: bedTop - 3.2))
            bl.line(to: CGPoint(x: xe, y: bedTop + 0.5))
            bl.close()
            FolkArt.solid(bl, lighter(blanket, 0.18), darker(blanket, 0.10), line: 0.5)
            // the sheet turned down over it at the shoulders
            let fold = NSBezierPath(roundedRect: NSRect(x: min(xs + dir * 0.6, xs + dir * 2.4), y: top - 0.2, width: 1.8, height: bedTop + 0.4 - top), xRadius: 0.6, yRadius: 0.6)
            FolkArt.solid(fold, .white, rgb(0.90, 0.92, 0.96), line: 0.35)
        }
        // the head
        if hairLong { FolkArt.solid(NSBezierPath(ovalIn: NSRect(x: c.x - 4.3 - dir * 0.4, y: c.y - 3.6, width: 7.8, height: 8.0)), hc.0, hc.1, line: 0.45) }
        let head = NSBezierPath(ovalIn: NSRect(x: c.x - 3.5, y: c.y - 3.5, width: 7.0, height: 7.0))
        FolkArt.solid(head, sk.0, sk.1, line: 0.55)
        NSGraphicsContext.saveGraphicsState(); head.addClip()
        (cap ?? hc.1).setFill()
        NSBezierPath(ovalIn: NSRect(x: c.x - 4.0 - dir * 1.0, y: c.y - 4.8, width: 8.0, height: 4.2)).fill()
        NSGraphicsContext.restoreGraphicsState()
        FolkArt.faceInk.setStroke()
        for s in [CGFloat(-1), 1] {
            let e = NSBezierPath()
            let ex = c.x + s * 1.4 + dir * 0.3, ey = c.y + 0.6
            if awake {
                e.move(to: CGPoint(x: ex - 0.65, y: ey + 0.3)); e.curve(to: CGPoint(x: ex + 0.65, y: ey + 0.3), controlPoint1: CGPoint(x: ex - 0.25, y: ey - 0.6), controlPoint2: CGPoint(x: ex + 0.25, y: ey - 0.6))
            } else {
                e.move(to: CGPoint(x: ex - 0.65, y: ey)); e.curve(to: CGPoint(x: ex + 0.65, y: ey), controlPoint1: CGPoint(x: ex - 0.25, y: ey + 0.7), controlPoint2: CGPoint(x: ex + 0.25, y: ey + 0.7))
            }
            e.lineWidth = 0.5; e.lineCapStyle = .round; e.stroke()
        }
        DoctorArt.blush.setFill()
        for s in [CGFloat(-1), 1] { NSBezierPath(ovalIn: NSRect(x: c.x + s * 2.3 - 0.6, y: c.y + 1.5, width: 1.2, height: 0.7)).fill() }
        if awake {
            let m = NSBezierPath(); m.move(to: CGPoint(x: c.x - 0.7 + dir * 0.3, y: c.y + 2.0)); m.curve(to: CGPoint(x: c.x + 0.7 + dir * 0.3, y: c.y + 2.0), controlPoint1: CGPoint(x: c.x - 0.3, y: c.y + 2.7), controlPoint2: CGPoint(x: c.x + 0.3, y: c.y + 2.7))
            m.lineWidth = 0.45; m.stroke()
        }
    }

    /// A hospital bed with side rails: frame and wheels from x0 to x1, the mattress top at `top`.
    static func drawBed(_ x0: CGFloat, _ x1: CGFloat, top: CGFloat, headAt hx: CGFloat) {
        let frame = rgb(0.48, 0.50, 0.60)
        for wx in [x0 + 2.2, x1 - 2.2] {
            line(CGPoint(x: wx, y: top + 2.4), CGPoint(x: wx, y: L.backLane - 1.0), frame, 0.6)
            dot(CGPoint(x: wx, y: L.backLane - 0.8), 0.8, rgb(0.24, 0.24, 0.28))
        }
        round(NSRect(x: x0, y: top + 1.6, width: x1 - x0, height: 1.2), 0.5, frame)
        round(NSRect(x: x0 + 0.5, y: top, width: x1 - x0 - 1, height: 1.8), 0.8, .white, edge: ink.withAlphaComponent(0.4), line: 0.35)
        // head and foot boards
        let hb = hx < (x0 + x1) / 2 ? x0 - 0.6 : x1 - 1.6
        round(NSRect(x: hb, y: top - 4.4, width: 2.2, height: 7.2), 0.7, rgb(0.70, 0.74, 0.84), edge: ink.withAlphaComponent(0.6), line: 0.4)
        let fb = hx < (x0 + x1) / 2 ? x1 - 1.6 : x0 - 0.6
        round(NSRect(x: fb, y: top - 2.0, width: 2.2, height: 4.8), 0.7, rgb(0.70, 0.74, 0.84), edge: ink.withAlphaComponent(0.6), line: 0.4)
    }

    // MARK: The pharmacy

    static func pharmacy(_ r: NSRect, _ layer: Layer, _ env: Env) {
        func X(_ u: CGFloat) -> CGFloat { r.minX + r.width * u }
        let s0 = X(HU.pharmCounter.0), s1 = X(HU.pharmCounter.1)
        let cross = NSRect(x: X(HU.pharmCross.0), y: 4.2, width: X(HU.pharmCross.1) - X(HU.pharmCross.0), height: 9.0)
        switch layer {
        case .back:
            // the green cross's dark mount
            let c = CGPoint(x: cross.midX, y: cross.midY), a = min(cross.width, cross.height) * 0.5
            round(NSRect(x: c.x - a * 0.36, y: c.y - a, width: a * 0.72, height: 2 * a), 0.6, rgb(0.10, 0.20, 0.14))
            round(NSRect(x: c.x - a, y: c.y - a * 0.36, width: 2 * a, height: a * 0.72), 0.6, rgb(0.10, 0.20, 0.14))
            // shelves full of boxes
            let sh = NSRect(x: s0 + 0.5, y: 3.6, width: s1 - s0 - 1, height: 13.4)
            fill(sh, rgb(0.86, 0.80, 0.70))
            let cols = [rgb(0.95, 0.35, 0.35), rgb(0.30, 0.55, 0.92), rgb(1.0, 0.82, 0.30), rgb(0.40, 0.75, 0.50), rgb(0.95, 0.95, 0.97),
                        rgb(0.70, 0.45, 0.85), rgb(1.0, 0.60, 0.30), rgb(0.35, 0.80, 0.85)]
            for (row, sy) in [7.2, 11.2, 15.2].enumerated() {
                fill(NSRect(x: sh.minX, y: sy + 0.4, width: sh.width, height: 0.6), rgb(0.56, 0.40, 0.26))
                var bx = sh.minX + 0.6, k = 0
                while bx < sh.maxX - 1.2 {
                    let w = 1.4 + 1.4 * hash(row, k, Int(r.minX)), h = 2.0 + 1.3 * hash(k, row, 5)
                    let col = cols[Int(hash(k, row, 9) * CGFloat(cols.count)) % cols.count]
                    fill(NSRect(x: bx, y: sy + 0.4 - h, width: min(w, sh.maxX - 0.6 - bx), height: h), col)
                    fill(NSRect(x: bx, y: sy + 0.4 - h, width: min(w, sh.maxX - 0.6 - bx), height: 0.35), lighter(col, 0.4))
                    bx += w + 0.3; k += 1
                }
            }
            round(sh, 0.4, .clear, edge: rgb(0.56, 0.40, 0.26), line: 0.6)
        case .front:
            vgrad(NSRect(x: s0, y: 18.4, width: s1 - s0, height: 26.8 - 18.4), rgb(0.32, 0.66, 0.48), rgb(0.20, 0.50, 0.36))
            round(NSRect(x: s0, y: 17.5, width: s1 - s0, height: 1.0), 0.4, rgb(0.97, 0.97, 0.98), edge: ink.withAlphaComponent(0.4), line: 0.35)
            let c = CGPoint(x: (s0 + s1) / 2, y: 22.4)
            fill(NSRect(x: c.x - 0.8, y: c.y - 2.4, width: 1.6, height: 4.8), .white)
            fill(NSRect(x: c.x - 2.4, y: c.y - 0.8, width: 4.8, height: 1.6), .white)
            fill(NSRect(x: s0, y: 26.8, width: s1 - s0, height: 0.8), rgb(0.12, 0.24, 0.18))
            // a paper bag and the card reader on the counter
            round(NSRect(x: s0 + 3, y: 14.4, width: 3.4, height: 3.2), 0.3, rgb(0.92, 0.86, 0.72), edge: ink.withAlphaComponent(0.3), line: 0.3)
            round(NSRect(x: s1 - 5, y: 15.8, width: 2.0, height: 1.8), 0.3, rgb(0.20, 0.20, 0.24))
        case .glow:
            let c = CGPoint(x: cross.midX, y: cross.midY), a = min(cross.width, cross.height) * 0.5
            glow(c, a * 2.2, rgb(0.20, 1.0, 0.45), env.night ? 0.42 : 0.22)
        }
    }

    // MARK: The lift

    static func elevator(_ r: NSRect, _ layer: Layer, _ env: Env) {
        let door = elevatorDoor(r)
        switch layer {
        case .back:
            // brushed steel surround, the indicator's housing, the call buttons
            round(door.insetBy(dx: -1.4, dy: -1.2), 0.6, rgb(0.62, 0.64, 0.70), edge: ink.withAlphaComponent(0.4), line: 0.35)
            round(NSRect(x: r.midX - 5.2, y: 3.3, width: 10.4, height: 3.0), 0.5, rgb(0.14, 0.14, 0.18))
            round(NSRect(x: door.maxX + 1.6, y: 13.4, width: 1.8, height: 3.6), 0.4, rgb(0.70, 0.72, 0.78), edge: ink.withAlphaComponent(0.4), line: 0.3)
            dot(CGPoint(x: door.maxX + 2.5, y: 14.4), 0.45, rgb(0.9, 0.9, 0.9)); dot(CGPoint(x: door.maxX + 2.5, y: 16.0), 0.45, rgb(0.9, 0.9, 0.9))
        case .front, .glow: break
        }
    }

    static func elevatorDoor(_ r: NSRect) -> NSRect { NSRect(x: r.minX + 3.6, y: 7.4, width: r.width - 7.2, height: L.backLane - 0.4 - 7.4) }

    // MARK: ICU

    static func icu(_ r: NSRect, _ layer: Layer, _ env: Env) {
        func X(_ u: CGFloat) -> CGFloat { r.minX + r.width * u }
        let wins = [NSRect(x: X(0.07), y: 5.0, width: X(0.23) - X(0.07), height: 7.0), NSRect(x: X(0.77), y: 5.0, width: X(0.93) - X(0.77), height: 7.0)]
        let mon = icuScreens(r)
        switch layer {
        case .back:
            for w in wins { drawWindow(w, env, layer: .back) }
            // curtain rails and bunched curtains
            fill(NSRect(x: r.minX + 1, y: 3.0, width: r.width - 2, height: 0.5), rgb(0.72, 0.74, 0.80))
            for cx in [X(0.015), X(0.985) - 3.4] {
                for k in 0..<3 { round(NSRect(x: cx + CGFloat(k) * 1.1, y: 3.4, width: 1.3, height: 13.0), 0.6, k % 2 == 0 ? rgb(0.62, 0.84, 0.76) : rgb(0.52, 0.76, 0.68)) }
            }
            // the monitors' arm and housing, the gas panel
            fill(NSRect(x: mon[0].minX - 0.6, y: mon[0].maxY + 0.2, width: mon[1].maxX - mon[0].minX + 1.2, height: 0.8), rgb(0.62, 0.64, 0.70))
            for m in mon { round(m.insetBy(dx: -0.7, dy: -0.7), 0.8, rgb(0.22, 0.24, 0.30)) }
            round(NSRect(x: X(0.42), y: 13.2, width: X(0.54) - X(0.42), height: 2.4), 0.4, rgb(0.92, 0.93, 0.96), edge: ink.withAlphaComponent(0.3), line: 0.3)
            dot(CGPoint(x: X(0.45), y: 14.4), 0.5, rgb(0.20, 0.70, 0.30)); dot(CGPoint(x: X(0.48), y: 14.4), 0.5, .white); dot(CGPoint(x: X(0.51), y: 14.4), 0.5, rgb(0.96, 0.80, 0.25))
            // IV poles and bags
            for u in HU.icuIV {
                let px = X(u)
                line(CGPoint(x: px, y: 6.0), CGPoint(x: px, y: L.backLane - 0.6), rgb(0.70, 0.72, 0.78), 0.5)
                line(CGPoint(x: px - 1.6, y: L.backLane - 0.4), CGPoint(x: px + 1.6, y: L.backLane - 0.4), rgb(0.40, 0.40, 0.46), 0.6)
                round(NSRect(x: px - 1.4, y: 6.6, width: 2.8, height: 3.6), 0.9, rgb(0.86, 0.94, 1, 0.85), edge: rgb(0.6, 0.7, 0.8), line: 0.3)
                fill(NSRect(x: px - 1.0, y: 8.4, width: 2.0, height: 1.5), rgb(0.95, 0.86, 0.50, 0.9))
                round(NSRect(x: px - 0.4, y: 10.6, width: 0.8, height: 1.6), 0.3, rgb(0.9, 0.95, 1, 0.9), edge: rgb(0.6, 0.7, 0.8), line: 0.2)
            }
            // the beds and their patients
            let b1 = HU.icuBeds[0], b2 = HU.icuBeds[1]
            drawBed(X(b1.0), X(b1.1), top: 19.6, headAt: X(b1.1))
            drawLying(head: CGPoint(x: X(b1.1) - 4.6, y: 16.6), toward: -1, length: X(b1.1) - X(b1.0) - 7, bedTop: 19.6, skin: 2, hair: 5, blanket: rgb(0.36, 0.58, 0.90), awake: false)
            drawBed(X(b2.0), X(b2.1), top: 19.6, headAt: X(b2.0))
            drawLying(head: CGPoint(x: X(b2.0) + 4.6, y: 16.6), toward: 1, length: X(b2.1) - X(b2.0) - 7, bedTop: 19.6, skin: 1, hair: 1, hairLong: true, blanket: rgb(0.36, 0.58, 0.90), awake: !env.night)
            // the lines from the bags to the patients
            rgb(0.80, 0.88, 0.96).setStroke()
            for (k, u) in HU.icuIV.enumerated() {
                let px = X(u)
                let to = k == 0 ? CGPoint(x: X(b1.1) - 7, y: 19.0) : CGPoint(x: X(b2.0) + 7, y: 19.0)
                let p = NSBezierPath(); p.move(to: CGPoint(x: px, y: 12.2)); p.curve(to: to, controlPoint1: CGPoint(x: px, y: 16), controlPoint2: CGPoint(x: (px + to.x) / 2, y: 20))
                p.lineWidth = 0.3; p.stroke()
            }
        case .front: break
        case .glow:
            for w in wins { drawWindow(w, env, layer: .glow) }
            for (k, m) in mon.enumerated() {
                fill(m, rgb(0.03, 0.08, 0.08))
                text(k == 0 ? "68" : "74", font(2.6, .heavy), rgb(0.35, 1, 0.45), x: m.maxX - 0.4, midY: m.minY + 1.4, align: 1)
                text("98", font(2.2, .heavy), rgb(0.35, 0.85, 1), x: m.maxX - 0.4, midY: m.maxY - 1.2, align: 1)
            }
        }
    }

    static func icuScreens(_ r: NSRect) -> [NSRect] {
        let a = r.minX + r.width * HU.icuMonitors.0, b = r.minX + r.width * HU.icuMonitors.1
        let w = (b - a - 1.4) / 2
        return [NSRect(x: a, y: 5.4, width: w, height: 5.4), NSRect(x: a + w + 1.4, y: 5.4, width: w, height: 5.4)]
    }

    // MARK: OR 2

    static func operatingRoom(_ r: NSRect, _ layer: Layer, _ env: Env) {
        func X(_ u: CGFloat) -> CGFloat { r.minX + r.width * u }
        let t0 = X(HU.orTable.0), t1 = X(HU.orTable.1)
        let lamp = CGPoint(x: X(HU.orLamp), y: 6.2)
        let monitor = NSRect(x: X(HU.orMachine.0) + 0.4, y: 5.4, width: X(HU.orMachine.1) - X(HU.orMachine.0) - 0.8, height: 5.0)
        let viewbox = NSRect(x: X(0.78), y: 4.6, width: X(0.94) - X(0.78), height: 6.6)
        switch layer {
        case .back:
            // the IN USE box over the door side
            round(NSRect(x: X(0.02), y: 3.0, width: 12, height: 3.0), 0.5, rgb(0.16, 0.10, 0.12))
            // the X-ray view box
            round(viewbox.insetBy(dx: -0.6, dy: -0.6), 0.5, rgb(0.70, 0.74, 0.80))
            // the anaesthesia machine
            let m = NSRect(x: X(HU.orMachine.0), y: 11.0, width: X(HU.orMachine.1) - X(HU.orMachine.0), height: L.backLane - 0.6 - 11.0)
            vgrad(m, rgb(0.72, 0.78, 0.86), rgb(0.52, 0.58, 0.68), path: NSBezierPath(roundedRect: m, xRadius: 0.8, yRadius: 0.8))
            for k in 0..<3 { fill(NSRect(x: m.minX + 1, y: m.minY + 4.6 + CGFloat(k) * 3.0, width: m.width - 2, height: 0.35), rgb(0.40, 0.44, 0.52)) }
            dot(CGPoint(x: m.minX + 2.0, y: m.minY + 2.2), 0.8, rgb(0.95, 0.95, 0.98)); dot(CGPoint(x: m.minX + 4.4, y: m.minY + 2.2), 0.8, rgb(0.95, 0.95, 0.98))
            round(NSRect(x: m.maxX - 2.2, y: m.minY - 3.0, width: 1.6, height: 4.2), 0.7, rgb(0.30, 0.55, 0.90))
            round(monitor.insetBy(dx: -0.7, dy: -0.7), 0.7, rgb(0.20, 0.22, 0.28))
            // the lamp's arm from the ceiling
            line(CGPoint(x: lamp.x, y: L.ceiling), CGPoint(x: lamp.x, y: 4.2), rgb(0.70, 0.72, 0.78), 0.9)
            line(CGPoint(x: lamp.x - 6, y: 4.2), CGPoint(x: lamp.x + 7, y: 4.4), rgb(0.70, 0.72, 0.78), 0.7)
            // the drip stand behind the head
            line(CGPoint(x: t0 + 1.0, y: 7.0), CGPoint(x: t0 + 1.0, y: L.backLane - 0.6), rgb(0.70, 0.72, 0.78), 0.45)
            round(NSRect(x: t0 - 0.2, y: 7.4, width: 2.4, height: 3.0), 0.8, rgb(0.86, 0.94, 1, 0.85), edge: rgb(0.6, 0.7, 0.8), line: 0.3)
        case .front:
            // the table and the patient under blue-green drapes, the head by the anaesthetist, the drape screen
            let drape = NSBezierPath()
            drape.move(to: CGPoint(x: t0 + 3.2, y: 22.4))
            drape.line(to: CGPoint(x: t0 + 3.6, y: 18.2))
            drape.curve(to: CGPoint(x: t0 + 9, y: 16.6), controlPoint1: CGPoint(x: t0 + 4.4, y: 17.0), controlPoint2: CGPoint(x: t0 + 6, y: 16.6))
            drape.curve(to: CGPoint(x: t1 - 4, y: 17.6), controlPoint1: CGPoint(x: (t0 + t1) / 2, y: 16.0), controlPoint2: CGPoint(x: t1 - 8, y: 17.2))
            drape.curve(to: CGPoint(x: t1 + 0.4, y: 22.4), controlPoint1: CGPoint(x: t1 - 1.0, y: 18.4), controlPoint2: CGPoint(x: t1 + 0.4, y: 19.4))
            drape.close()
            FolkArt.solid(drape, rgb(0.36, 0.72, 0.76), rgb(0.22, 0.52, 0.60), line: 0.45)
            rgb(0.18, 0.44, 0.52).setStroke()
            for fx in stride(from: t0 + 8, to: t1 - 3, by: 6) { line(CGPoint(x: fx, y: 18.4), CGPoint(x: fx - 0.6, y: 22.2), rgb(0.18, 0.44, 0.52), 0.3) }
            drawLying(head: CGPoint(x: t0 + 0.8, y: 17.0), toward: 1, length: 0, bedTop: 19.4, skin: 2, hair: 1, blanket: rgb(0.36, 0.72, 0.76), awake: false,
                      cap: rgb(0.40, 0.60, 0.90))
            line(CGPoint(x: t0 + 4.6, y: 11.4), CGPoint(x: t0 + 4.6, y: 17.6), rgb(0.62, 0.64, 0.70), 0.5)
            round(NSRect(x: t0 + 4.6, y: 11.4, width: 2.4, height: 6.4), 0.4, rgb(0.30, 0.56, 0.86, 0.92))
            fill(NSRect(x: (t0 + t1) / 2 - 2.0, y: 22.4, width: 4.0, height: 3.0), rgb(0.62, 0.64, 0.72))
            round(NSRect(x: (t0 + t1) / 2 - 4.5, y: 25.2, width: 9, height: 1.2), 0.5, rgb(0.42, 0.44, 0.52))
            // the instrument tray on its stand
            let tr0 = X(HU.orTray.0), tr1 = X(HU.orTray.1)
            line(CGPoint(x: tr0 + 1.2, y: 17), CGPoint(x: tr0 + 1.2, y: 25.6), rgb(0.66, 0.68, 0.74), 0.6)
            line(CGPoint(x: tr0 - 1, y: 25.8), CGPoint(x: tr0 + 4, y: 25.8), rgb(0.44, 0.46, 0.52), 0.7)
            round(NSRect(x: tr0, y: 16.4, width: tr1 - tr0, height: 0.9), 0.3, rgb(0.84, 0.86, 0.92), edge: ink.withAlphaComponent(0.4), line: 0.3)
            for k in 0..<4 { line(CGPoint(x: tr0 + 1.4 + CGFloat(k) * 2.2, y: 16.2), CGPoint(x: tr0 + 2.6 + CGFloat(k) * 2.2, y: 16.2), rgb(0.55, 0.58, 0.66), 0.4) }
        case .glow:
            // the lamp: two heads and their light on the table
            guard let g = NSGraphicsContext.current?.cgContext else { return }
            let cone = NSBezierPath()
            cone.move(to: CGPoint(x: lamp.x - 5, y: lamp.y + 1.4)); cone.line(to: CGPoint(x: lamp.x + 5, y: lamp.y + 1.4))
            cone.line(to: CGPoint(x: lamp.x + 13, y: 17.6)); cone.line(to: CGPoint(x: lamp.x - 13, y: 17.6)); cone.close()
            g.saveGState(); cone.addClip()
            let grad = CGGradient(colorsSpace: space, colors: [rgb(1, 1, 0.92, 0.30).cgColor, rgb(1, 1, 0.92, 0.04).cgColor] as CFArray, locations: [0, 1])!
            g.drawLinearGradient(grad, start: CGPoint(x: 0, y: lamp.y), end: CGPoint(x: 0, y: 17.6), options: [])
            g.restoreGState()
            for (cx, w) in [(lamp.x - 2.5, CGFloat(8.4)), (lamp.x + 6.5, CGFloat(5.0))] {
                let dome = NSBezierPath()
                dome.move(to: CGPoint(x: cx - w / 2, y: lamp.y + 1.4))
                dome.curve(to: CGPoint(x: cx + w / 2, y: lamp.y + 1.4), controlPoint1: CGPoint(x: cx - w / 2, y: lamp.y - 1.8), controlPoint2: CGPoint(x: cx + w / 2, y: lamp.y - 1.8))
                dome.close()
                FolkArt.solid(dome, rgb(0.92, 0.94, 0.98), rgb(0.70, 0.74, 0.82), line: 0.4)
                oval(NSRect(x: cx - w / 2 + 0.6, y: lamp.y + 0.8, width: w - 1.2, height: 1.2), rgb(1, 1, 0.94))
            }
            // the screens
            fill(monitor, rgb(0.03, 0.08, 0.08))
            text("72", font(2.6, .heavy), rgb(0.35, 1, 0.45), x: monitor.maxX - 0.4, midY: monitor.minY + 1.4, align: 1)
            fill(viewbox, rgb(0.86, 0.92, 1.0))
            drawFilm(viewbox.insetBy(dx: 1.0, dy: 0.6), kind: 0)
            text("IN USE", font(2.4, .heavy), rgb(1, 0.30, 0.30), x: X(0.02) + 6, midY: 4.5)
        }
    }

    /// An X-ray film: 0 a chest (ribs, spine, heart), 1 a hand.
    static func drawFilm(_ r: NSRect, kind: Int) {
        fill(r, rgb(0.10, 0.13, 0.20))
        let bone = rgb(0.86, 0.92, 1.0, 0.9)
        if kind == 0 {
            line(CGPoint(x: r.midX, y: r.minY + 0.5), CGPoint(x: r.midX, y: r.maxY - 0.5), bone, 0.6)
            for k in 0..<4 {
                let y = r.minY + 1.0 + CGFloat(k) * (r.height - 2) / 4
                for s in [CGFloat(-1), 1] {
                    let p = NSBezierPath(); p.move(to: CGPoint(x: r.midX, y: y))
                    p.curve(to: CGPoint(x: r.midX + s * r.width * 0.42, y: y + 1.2), controlPoint1: CGPoint(x: r.midX + s * r.width * 0.3, y: y - 0.6), controlPoint2: CGPoint(x: r.midX + s * r.width * 0.42, y: y))
                    p.lineWidth = 0.35; bone.setStroke(); p.stroke()
                }
            }
            oval(NSRect(x: r.midX - r.width * 0.05, y: r.midY, width: r.width * 0.26, height: r.height * 0.32), rgb(0.86, 0.92, 1, 0.35))
        } else {
            for k in 0..<4 {
                let fx = r.minX + r.width * (0.25 + 0.16 * CGFloat(k))
                line(CGPoint(x: fx, y: r.maxY - r.height * 0.42), CGPoint(x: fx + (CGFloat(k) - 1.5) * 0.3, y: r.minY + 0.8 + (k == 0 || k == 3 ? 1.2 : 0)), bone, 0.45)
            }
            line(CGPoint(x: r.minX + r.width * 0.16, y: r.maxY - r.height * 0.35), CGPoint(x: r.minX + 0.6, y: r.midY - 0.4), bone, 0.45)
            oval(NSRect(x: r.minX + r.width * 0.2, y: r.maxY - r.height * 0.45, width: r.width * 0.6, height: r.height * 0.36), bone.withAlphaComponent(0.5))
        }
    }

    // MARK: The lab

    static func lab(_ r: NSRect, _ layer: Layer, _ env: Env) {
        func X(_ u: CGFloat) -> CGFloat { r.minX + r.width * u }
        let screen = NSRect(x: X(HU.labScreen.0), y: 9.6, width: X(HU.labScreen.1) - X(HU.labScreen.0), height: 6.0)
        switch layer {
        case .back:
            // shelves of reagent bottles and flasks
            for (row, sy) in [6.8, 10.6].enumerated() {
                fill(NSRect(x: X(0.04), y: sy, width: X(0.56) - X(0.04), height: 0.6), rgb(0.62, 0.58, 0.72))
                var bx = X(0.05) + 0.8, k = 0
                while bx < X(0.55) - 1.5 {
                    let col = [rgb(0.55, 0.30, 0.14), rgb(0.30, 0.50, 0.90), rgb(0.95, 0.70, 0.20), rgb(0.85, 0.30, 0.45), rgb(0.35, 0.75, 0.55)][(k + row * 2) % 5]
                    if row == 0 {
                        round(NSRect(x: bx, y: sy - 2.8, width: 1.8, height: 2.8), 0.4, col, edge: ink.withAlphaComponent(0.35), line: 0.25)
                        fill(NSRect(x: bx + 0.5, y: sy - 3.4, width: 0.8, height: 0.6), rgb(0.2, 0.2, 0.24))
                    } else {
                        let fl = NSBezierPath()
                        fl.move(to: CGPoint(x: bx + 0.6, y: sy - 3.2)); fl.line(to: CGPoint(x: bx + 1.2, y: sy - 3.2))
                        fl.line(to: CGPoint(x: bx + 1.2, y: sy - 2.0)); fl.line(to: CGPoint(x: bx + 2.0, y: sy)); fl.line(to: CGPoint(x: bx - 0.2, y: sy)); fl.line(to: CGPoint(x: bx + 0.6, y: sy - 2.0)); fl.close()
                        rgb(0.92, 0.96, 1, 0.8).setFill(); fl.fill()
                        fill(NSRect(x: bx, y: sy - 1.0, width: 1.8, height: 1.0), col.withAlphaComponent(0.85))
                    }
                    bx += 2.7; k += 1
                }
            }
            // a CBC chart on the wall
            let ch = NSRect(x: X(0.60), y: 4.0, width: X(0.79) - X(0.60), height: 6.6)
            round(ch, 0.3, rgb(0.98, 0.98, 1), edge: ink.withAlphaComponent(0.3), line: 0.3)
            text("CBC", font(2.2, .heavy), rgb(0.44, 0.34, 0.80), x: ch.minX + 1.0, midY: ch.minY + 1.2, align: 0)
            for k in 0..<5 {
                let h = 1.2 + 3.0 * hash(k, 77)
                fill(NSRect(x: ch.minX + 1.0 + CGFloat(k) * (ch.width - 2) / 5, y: ch.maxY - 0.6 - h, width: (ch.width - 2) / 5 - 0.6, height: h),
                     [rgb(0.95, 0.3, 0.35), rgb(0.3, 0.5, 0.95), rgb(0.95, 0.75, 0.2), rgb(0.35, 0.75, 0.5), rgb(0.65, 0.4, 0.95)][k])
            }
            // the bench and its cupboards
            fill(NSRect(x: r.minX + 1, y: 17.6, width: r.width - 2, height: L.backLane - 0.4 - 17.6), rgb(0.96, 0.96, 0.99))
            for k in 0..<Int((r.width - 2) / 9) {
                let cx = r.minX + 1 + CGFloat(k) * 9
                round(NSRect(x: cx + 0.6, y: 18.8, width: 7.8, height: 5.8), 0.3, .clear, edge: rgb(0.70, 0.70, 0.80), line: 0.3)
                fill(NSRect(x: cx + 3.8, y: 20.6, width: 1.4, height: 0.4), rgb(0.55, 0.55, 0.62))
            }
            round(NSRect(x: r.minX + 0.6, y: 16.8, width: r.width - 1.2, height: 1.0), 0.3, rgb(0.24, 0.24, 0.30))
            // the microscope
            let mx = X(HU.labMicroscope)
            fill(NSRect(x: mx - 2.4, y: 16.0, width: 4.8, height: 0.8), rgb(0.28, 0.28, 0.34))
            let arm = NSBezierPath(); arm.move(to: CGPoint(x: mx + 1.8, y: 16.0)); arm.curve(to: CGPoint(x: mx + 0.2, y: 10.4), controlPoint1: CGPoint(x: mx + 3.0, y: 13.6), controlPoint2: CGPoint(x: mx + 2.2, y: 11.0))
            arm.lineWidth = 1.2; rgb(0.92, 0.92, 0.96).setStroke(); arm.stroke()
            line(CGPoint(x: mx - 0.4, y: 13.6), CGPoint(x: mx - 1.4, y: 9.4), rgb(0.30, 0.30, 0.36), 1.1, cap: .butt)
            fill(NSRect(x: mx - 2.2, y: 13.8, width: 3.8, height: 0.6), rgb(0.30, 0.30, 0.36))
            // the centrifuge's body (its lid turns, live)
            let cx = X(HU.labCentrifuge)
            round(NSRect(x: cx - 3.6, y: 13.2, width: 7.2, height: 3.6), 1.0, rgb(0.94, 0.94, 0.98), edge: ink.withAlphaComponent(0.4), line: 0.35)
            // the tube racks
            let r0 = X(HU.labRacks.0), r1 = X(HU.labRacks.1)
            let n = max(4, Int((r1 - r0) / 2.0))
            for k in 0..<n {
                let tx = r0 + 1.0 + CGFloat(k) * (r1 - r0 - 2) / CGFloat(n - 1)
                let rg = LabSortArt.reagent(k % 10)
                round(NSRect(x: tx - 0.55, y: 12.4, width: 1.1, height: 4.4), 0.55, rgb(0.92, 0.96, 1, 0.8), edge: ink.withAlphaComponent(0.3), line: 0.2)
                round(NSRect(x: tx - 0.45, y: 14.2, width: 0.9, height: 2.5), 0.45, rg.color)
            }
            fill(NSRect(x: r0, y: 14.6, width: r1 - r0, height: 0.5), rgb(0.86, 0.88, 0.94))
            fill(NSRect(x: r0, y: 16.2, width: r1 - r0, height: 0.6), rgb(0.86, 0.88, 0.94))
            // the screen's stand
            round(screen.insetBy(dx: -0.6, dy: -0.6), 0.5, rgb(0.20, 0.20, 0.26))
            fill(NSRect(x: screen.midX - 0.4, y: screen.maxY + 0.6, width: 0.8, height: 0.8), rgb(0.2, 0.2, 0.26))
            // the stool by the microscope
            let sx = r.minX + r.width * (HU.labMicroscope - 0.10)
            fill(NSRect(x: sx - 2.4, y: 21.3, width: 4.8, height: 0.9), rgb(0.30, 0.30, 0.38))
            line(CGPoint(x: sx, y: 22.2), CGPoint(x: sx, y: L.backLane - 0.4), rgb(0.40, 0.40, 0.46), 0.6)
            line(CGPoint(x: sx - 2, y: L.backLane - 0.4), CGPoint(x: sx + 2, y: L.backLane - 0.4), rgb(0.40, 0.40, 0.46), 0.6)
        case .front: break
        case .glow:
            fill(screen, rgb(0.06, 0.10, 0.20))
            for k in 0..<6 {
                let h = 1.0 + 3.8 * hash(k, 31)
                fill(NSRect(x: screen.minX + 0.6 + CGFloat(k) * (screen.width - 1.2) / 6, y: screen.maxY - 0.6 - h, width: (screen.width - 1.2) / 6 - 0.4, height: h), rgb(0.40, 0.85, 1.0))
            }
        }
    }

    // MARK: Radiology

    static func radiology(_ r: NSRect, _ layer: Layer, _ env: Env) {
        func X(_ u: CGFloat) -> CGFloat { r.minX + r.width * u }
        let box = NSRect(x: X(HU.lightbox.0), y: 4.4, width: X(HU.lightbox.1) - X(HU.lightbox.0), height: 10.4)
        let ring = ctRing(r)
        let console = NSRect(x: X(HU.xrayConsole.0), y: 17.4, width: X(HU.xrayConsole.1) - X(HU.xrayConsole.0), height: 1.0)
        switch layer {
        case .back:
            round(box.insetBy(dx: -0.8, dy: -0.8), 0.6, rgb(0.62, 0.66, 0.74))
            // the radiation sign
            let tc = CGPoint(x: X(0.47), y: 6.0)
            dot(tc, 1.9, rgb(1, 0.82, 0.10)); dot(tc, 0.45, rgb(0.1, 0.1, 0.1))
            for k in 0..<3 {
                let a = CGFloat(k) * 2 * .pi / 3 - .pi / 2
                let p = NSBezierPath(); p.move(to: tc)
                p.appendArc(withCenter: tc, radius: 1.6, startAngle: (a - 0.5) * 180 / .pi, endAngle: (a + 0.5) * 180 / .pi)
                p.close(); rgb(0.1, 0.1, 0.1).setFill(); p.fill()
            }
            dot(tc, 0.7, rgb(1, 0.82, 0.10)); dot(tc, 0.4, rgb(0.1, 0.1, 0.1))
            // the bore's dark inside, the table's pedestal
            dot(ring.c, ring.inner, rgb(0.12, 0.14, 0.20))
            let p0 = X(HU.ctTable.0) + 4, p1 = ring.c.x - ring.outer + 2
            round(NSRect(x: p0, y: 20.2, width: max(4, p1 - p0), height: L.backLane - 0.4 - 20.2), 0.6, rgb(0.86, 0.88, 0.92), edge: ink.withAlphaComponent(0.4), line: 0.35)
            // the console's chair
            let sx = X(0.355)
            fill(NSRect(x: sx - 2.4, y: 21.3, width: 4.8, height: 0.9), rgb(0.20, 0.22, 0.30))
            line(CGPoint(x: sx, y: 22.2), CGPoint(x: sx, y: L.backLane - 0.4), rgb(0.40, 0.40, 0.46), 0.6)
        case .front:
            // the gantry: a big white ring round the bore (the patient goes in behind its face)
            let p = NSBezierPath(ovalIn: NSRect(x: ring.c.x - ring.outer, y: ring.c.y - ring.outer, width: 2 * ring.outer, height: 2 * ring.outer))
            p.append(NSBezierPath(ovalIn: NSRect(x: ring.c.x - ring.inner, y: ring.c.y - ring.inner, width: 2 * ring.inner, height: 2 * ring.inner)).reversed)
            FolkArt.solid(p, rgb(0.97, 0.97, 0.99), rgb(0.80, 0.82, 0.88), line: 0.5)
            fill(NSRect(x: ring.c.x - ring.outer * 0.7, y: ring.c.y + ring.outer - 1.0, width: ring.outer * 1.4, height: L.backLane - 0.4 - (ring.c.y + ring.outer - 1.0)), rgb(0.84, 0.86, 0.90))
            text("CT", font(2.4, .heavy), rgb(0.40, 0.50, 0.70), x: ring.c.x, midY: ring.c.y + ring.outer - 2.4)
            // the console desk and its screens
            round(console, 0.3, rgb(0.30, 0.32, 0.40))
            line(CGPoint(x: console.minX + 1, y: console.maxY), CGPoint(x: console.minX + 1, y: L.backLane), rgb(0.30, 0.32, 0.40), 0.6)
            line(CGPoint(x: console.maxX - 1, y: console.maxY), CGPoint(x: console.maxX - 1, y: L.backLane), rgb(0.30, 0.32, 0.40), 0.6)
            for k in 0..<2 { round(xrayScreen(r, k).insetBy(dx: -0.5, dy: -0.5), 0.4, rgb(0.16, 0.16, 0.20)) }
        case .glow:
            glow(CGPoint(x: box.midX, y: box.midY), box.width * 0.7, rgb(0.80, 0.90, 1), env.night ? 0.35 : 0.22)
            fill(box, rgb(0.84, 0.92, 1.0))
            let w = (box.width - 3) / 2
            drawFilm(NSRect(x: box.minX + 1, y: box.minY + 1, width: w, height: box.height - 2), kind: 0)
            drawFilm(NSRect(x: box.minX + 2 + w, y: box.minY + 1, width: w, height: box.height - 2), kind: 1)
            for k in 0..<2 {
                let s = xrayScreen(r, k)
                fill(s, rgb(0.05, 0.06, 0.10))
                oval(NSRect(x: s.midX - 1.6, y: s.midY - 1.8, width: 3.2, height: 3.6), rgb(0.70, 0.74, 0.80))
                oval(NSRect(x: s.midX - 1.1, y: s.midY - 1.3, width: 2.2, height: 2.6), rgb(0.40, 0.44, 0.50))
            }
        }
    }

    static func ctRing(_ r: NSRect) -> (c: CGPoint, outer: CGFloat, inner: CGFloat) {
        (CGPoint(x: r.minX + r.width * HU.ctRing, y: 15.4), 9.0, 4.0)
    }
    static func xrayScreen(_ r: NSRect, _ k: Int) -> NSRect {
        let a = r.minX + r.width * HU.xrayConsole.0, b = r.minX + r.width * HU.xrayConsole.1
        let w = (b - a - 1.6) / 2
        return NSRect(x: a + 0.4 + CGFloat(k) * (w + 0.8), y: 12.6, width: w, height: 4.4)
    }

    // MARK: The ER

    static func emergency(_ r: NSRect, _ layer: Layer, _ env: Env) {
        func X(_ u: CGFloat) -> CGFloat { r.minX + r.width * u }
        let tr0 = X(HU.triage.0), tr1 = X(HU.triage.1)
        let board = NSRect(x: X(HU.erBoard.0), y: 4.4, width: X(HU.erBoard.1) - X(HU.erBoard.0), height: 4.6)
        let tv = NSRect(x: X(0.48), y: 4.4, width: X(0.64) - X(0.48), height: 6.4)
        let bay0 = X(HU.erBay.0), bay1 = X(HU.erBay.1)
        let bm = NSRect(x: X(0.85), y: 5.0, width: X(0.93) - X(0.85), height: 4.8)
        switch layer {
        case .back:
            // the red stripe
            fill(NSRect(x: r.minX, y: 15.8, width: r.width, height: 0.8), rgb(0.86, 0.22, 0.26))
            // TRIAGE sign
            let f = font(4.0, .heavy)
            let tw = textWidth("TRIAGE", f) + 4.4
            let ts = NSRect(x: tr1 - tw - 0.5, y: 3.0, width: tw, height: 4.0)
            round(ts, 1.0, rgb(0.84, 0.16, 0.20), edge: rgb(0.5, 0.08, 0.1), line: 0.4)
            text("TRIAGE", f, .white, x: ts.midX, midY: ts.midY + 0.1)
            // the wall clock: the time of this minute (the second hand is live)
            let cc = CGPoint(x: X(HU.erClock), y: 7.0)
            oval(NSRect(x: cc.x - 2.7, y: cc.y - 2.7, width: 5.4, height: 5.4), .white, edge: rgb(0.20, 0.20, 0.26), line: 0.6)
            let m = env.clock.minuteOfDay
            let ma = CGFloat(m % 60) / 60 * 2 * .pi, ha = (CGFloat(m % 720) / 720) * 2 * .pi
            line(cc, CGPoint(x: cc.x + sin(ha) * 1.3, y: cc.y - cos(ha) * 1.3), rgb(0.15, 0.15, 0.2), 0.55)
            line(cc, CGPoint(x: cc.x + sin(ma) * 2.0, y: cc.y - cos(ma) * 2.0), rgb(0.15, 0.15, 0.2), 0.4)
            // housings: the queue board, the TV, the bay's monitor
            round(board.insetBy(dx: -0.6, dy: -0.6), 0.5, rgb(0.14, 0.14, 0.18))
            round(tv.insetBy(dx: -0.6, dy: -0.6), 0.5, rgb(0.14, 0.14, 0.18))
            round(bm.insetBy(dx: -0.6, dy: -0.6), 0.5, rgb(0.20, 0.22, 0.28))
            // the waiting room's chairs (blue plastic, on one beam)
            let chairs = HU.erChairs.map { X($0) }
            fill(NSRect(x: chairs.first! - 3, y: 22.2, width: chairs.last! - chairs.first! + 6, height: 0.6), rgb(0.40, 0.42, 0.50))
            for cx in chairs {
                round(NSRect(x: cx - 3.2, y: 15.6, width: 1.6, height: 6.2), 0.6, rgb(0.24, 0.46, 0.80))
                round(NSRect(x: cx - 3.2, y: 21.0, width: 6.6, height: 1.2), 0.5, rgb(0.28, 0.52, 0.86))
            }
            for cx in [chairs.first! - 2, chairs.last! + 2] { line(CGPoint(x: cx, y: 22.8), CGPoint(x: cx, y: L.backLane - 0.4), rgb(0.40, 0.42, 0.50), 0.6) }
            // the curtained bay: rail, curtain, the bed and its patient
            fill(NSRect(x: bay0, y: 3.0, width: bay1 - bay0, height: 0.5), rgb(0.72, 0.74, 0.80))
            for k in 0..<4 { round(NSRect(x: bay0 + CGFloat(k) * 1.2, y: 3.4, width: 1.4, height: 17.6), 0.6, k % 2 == 0 ? rgb(0.46, 0.66, 0.90) : rgb(0.38, 0.56, 0.82)) }
            let bed0 = bay0 + 6, bed1 = bay1 - 2.5
            drawBed(bed0, bed1, top: 19.8, headAt: bed1)
            drawLying(head: CGPoint(x: bed1 - 4.4, y: 16.8), toward: -1, length: bed1 - bed0 - 6.5, bedTop: 19.8, skin: 3, hair: 1, blanket: rgb(0.96, 0.62, 0.36), awake: !env.night)
            // the doors' frame at the end (the panels slide, live)
            let d = erDoor(r)
            fill(NSRect(x: d.minX - 1.0, y: d.minY - 1.0, width: d.width + 1.0, height: 1.0), rgb(0.60, 0.62, 0.68))
        case .front:
            // the triage desk
            vgrad(NSRect(x: tr0, y: 17.0, width: tr1 - tr0, height: 26.8 - 17.0), rgb(0.72, 0.18, 0.24), rgb(0.54, 0.12, 0.18))
            round(NSRect(x: tr0, y: 16.2, width: tr1 - tr0, height: 1.0), 0.4, rgb(0.97, 0.97, 0.98), edge: ink.withAlphaComponent(0.4), line: 0.35)
            fill(NSRect(x: tr0, y: 26.8, width: tr1 - tr0, height: 0.8), rgb(0.30, 0.06, 0.10))
            let fc = CGPoint(x: (tr0 + tr1) / 2, y: 21.6)
            fill(NSRect(x: fc.x - 0.7, y: fc.y - 2.0, width: 1.4, height: 4.0), .white)
            fill(NSRect(x: fc.x - 2.0, y: fc.y - 0.7, width: 4.0, height: 1.4), .white)
            // the monitor's back on the desk, a sanitiser
            round(NSRect(x: tr1 - 7.2, y: 11.8, width: 1.6, height: 4.4), 0.3, rgb(0.20, 0.20, 0.24))
            fill(NSRect(x: tr1 - 7.0, y: 16.0, width: 1.2, height: 0.3), rgb(0.20, 0.20, 0.24))
            round(NSRect(x: tr0 + 2.0, y: 13.8, width: 1.4, height: 2.4), 0.4, rgb(0.40, 0.70, 0.95))
        case .glow:
            // the queue board
            fill(board, rgb(0.06, 0.04, 0.04))
            let n = 30 + (env.clock.minuteOfDay / 3) % 60
            text("A\(n)", NSFont.monospacedDigitSystemFont(ofSize: 3.6, weight: .heavy), rgb(1, 0.25, 0.20), x: board.midX, midY: board.midY + 0.1)
            // the TV: the football (a green pitch, the players and the score)
            fill(tv, rgb(0.20, 0.56, 0.26))
            fill(NSRect(x: tv.midX - 0.15, y: tv.minY, width: 0.3, height: tv.height), NSColor.white.withAlphaComponent(0.7))
            let circle = NSBezierPath(ovalIn: NSRect(x: tv.midX - 1.2, y: tv.midY - 1.2, width: 2.4, height: 2.4)); NSColor.white.withAlphaComponent(0.7).setStroke(); circle.lineWidth = 0.25; circle.stroke()
            fill(NSRect(x: tv.minX, y: tv.minY, width: tv.width, height: 1.2), rgb(0.06, 0.06, 0.1, 0.8))
            text("2-1", font(1.4, .heavy), .white, x: tv.minX + 0.4, midY: tv.minY + 0.6, align: 0)
            fill(bm, rgb(0.03, 0.08, 0.08))
            text("88", font(2.4, .heavy), rgb(0.35, 1, 0.45), x: bm.maxX - 0.3, midY: bm.minY + 1.3, align: 1)
        }
    }

    /// The ER's sliding doors, at its right end where the ambulance bay begins.
    static func erDoor(_ r: NSRect) -> NSRect { NSRect(x: r.maxX - 7, y: 7.0, width: 14, height: L.backLane - 0.2 - 7.0) }

    // MARK: Outside: the ambulance bay

    static func bay(_ r: NSRect, _ layer: Layer, _ env: Env) {
        func X(_ u: CGFloat) -> CGFloat { r.minX + r.width * u }
        let m = env.clock.minuteOfDay
        let canopyEnd = X(0.74)
        let sign = baySign(r)
        switch layer {
        case .back:
            let (top, low) = sky(m)
            vgrad(NSRect(x: r.minX, y: 0, width: r.width, height: L.wallFoot), top, low)
            if !isDark(m) && m > 6 * 60 + 10 && m < 18 * 60 + 20 {
                let k = CGFloat(m - 370) / CGFloat(18 * 60 + 20 - 370)
                let sc = CGPoint(x: r.minX + r.width * (0.8 - 0.25 * k), y: 13.5 - 8 * sin(k * .pi))
                glow(sc, 7, rgb(1, 0.92, 0.6), 0.5); dot(sc, 2.0, rgb(1, 0.95, 0.66))
            }
            // Mount Lebanon, far away; the city in front of it
            let mount = NSBezierPath(); mount.move(to: CGPoint(x: r.minX, y: 16))
            var mx = r.minX
            while mx <= r.maxX + 6 { mount.line(to: CGPoint(x: mx, y: 12.4 + 2.6 * sin(mx * 0.06) + 1.4 * sin(mx * 0.17))); mx += 3 }
            mount.line(to: CGPoint(x: r.maxX + 6, y: 20)); mount.line(to: CGPoint(x: r.minX, y: 20)); mount.close()
            (isDark(m) ? rgb(0.10, 0.10, 0.24) : mix(low, rgb(0.46, 0.52, 0.72), 0.55)).setFill(); mount.fill()
            drawCity(from: r.minX, to: r.maxX, base: L.wallFoot, top: 11, minute: m, layer: .back)
            // the palm tree
            let px = X(HU.bayPalm)
            let trunk = NSBezierPath(); trunk.move(to: CGPoint(x: px, y: L.wallFoot)); trunk.curve(to: CGPoint(x: px - 1.8, y: 9.0), controlPoint1: CGPoint(x: px + 0.6, y: 18), controlPoint2: CGPoint(x: px - 1.6, y: 13))
            trunk.lineWidth = 1.4; rgb(0.48, 0.34, 0.22).setStroke(); trunk.stroke()
            for k in 0..<6 {
                let a = CGFloat(k) / 6 * 2 * .pi
                let tip = CGPoint(x: px - 1.8 + cos(a) * 6.2, y: 9.0 + sin(a) * 2.6 + 1.6)
                let fr = NSBezierPath(); fr.move(to: CGPoint(x: px - 1.8, y: 9.0)); fr.curve(to: tip, controlPoint1: CGPoint(x: px - 1.8 + cos(a) * 3, y: 7.2), controlPoint2: CGPoint(x: tip.x, y: tip.y - 1.6))
                fr.lineWidth = 1.1; fr.lineCapStyle = .round; rgb(0.22, 0.52, 0.28).setStroke(); fr.stroke()
            }
            // the street lamp and the flag's pole
            let lx = X(HU.bayLamp)
            line(CGPoint(x: lx, y: L.wallFoot), CGPoint(x: lx, y: 6.2), rgb(0.30, 0.30, 0.36), 0.7)
            line(CGPoint(x: lx, y: 6.2), CGPoint(x: lx + 2.6, y: 6.0), rgb(0.30, 0.30, 0.36), 0.6)
            round(NSRect(x: lx + 1.6, y: 5.8, width: 2.6, height: 0.9), 0.4, rgb(0.30, 0.30, 0.36))
            line(CGPoint(x: X(HU.bayFlag), y: L.wallFoot), CGPoint(x: X(HU.bayFlag), y: 4.6), rgb(0.78, 0.78, 0.82), 0.5)
            // the road: a kerb by the doors, asphalt, the bay's lines
            vgrad(NSRect(x: r.minX, y: L.wallFoot, width: r.width, height: L.slab - L.wallFoot), rgb(0.36, 0.35, 0.40), rgb(0.24, 0.23, 0.28))
            fill(NSRect(x: r.minX, y: L.wallFoot, width: r.width, height: 0.6), rgb(0.62, 0.62, 0.66))
            for k in 0..<Int(r.width / 9) { fill(NSRect(x: r.minX + 6 + CGFloat(k) * 9, y: 27.3, width: 4.5, height: 0.45), rgb(0.95, 0.85, 0.35, 0.85)) }
            // the canopy and its column
            vgrad(NSRect(x: r.minX, y: 0, width: canopyEnd - r.minX, height: 3.0), concrete.0, concrete.1)
            fill(NSRect(x: r.minX, y: 2.6, width: canopyEnd - r.minX, height: 0.4), rgb(0.18, 0.16, 0.22))
            vgrad(NSRect(x: canopyEnd - 3.4, y: 3.0, width: 2.2, height: L.wallFoot - 3.0), rgb(0.90, 0.90, 0.93), rgb(0.72, 0.72, 0.78))
            // the hospital's outer wall, beside the doors
            vgrad(NSRect(x: r.minX, y: 3.0, width: 7.0, height: 4.0), rgb(0.88, 0.86, 0.82), rgb(0.80, 0.78, 0.74))
            round(sign, 0.8, rgb(0.82, 0.12, 0.16), edge: rgb(0.45, 0.05, 0.08), line: 0.5)
        case .front: break
        case .glow:
            // the EMERGENCY sign (and طوارئ), lit
            glow(CGPoint(x: sign.midX, y: sign.midY), sign.width * 0.6, rgb(1, 0.25, 0.25), env.night ? 0.40 : 0.15)
            round(sign.insetBy(dx: 0.6, dy: 0.6), 0.6, rgb(0.92, 0.16, 0.20))
            let f = font(3.9, .heavy), fa = NSFont.systemFont(ofSize: 4.2, weight: .bold)
            let w1 = textWidth("EMERGENCY", f), w2 = textWidth("طوارئ", fa)
            let x0 = sign.midX - (w1 + w2 + 2.4) / 2
            text("EMERGENCY", f, .white, x: x0, midY: sign.midY + 0.1, align: 0)
            text("طوارئ", fa, .white, x: x0 + w1 + 2.4, midY: sign.midY + 0.2, align: 0)
            drawCity(from: r.minX, to: r.maxX, base: L.wallFoot, top: 11, minute: m, layer: .glow)
            if isDark(m) {
                for k in 0..<Int(r.width / 4) {
                    let sx = r.minX + hash(k, 41) * r.width, sy = 3.6 + hash(41, k) * 7
                    if sx > canopyEnd || sy > 3.4 { dot(CGPoint(x: sx, y: sy), 0.28, NSColor.white.withAlphaComponent(0.4 + 0.5 * hash(k, 2))) }
                }
                let lx = X(HU.bayLamp) + 2.9
                glow(CGPoint(x: lx, y: 7.2), 10, rgb(1, 0.78, 0.45), 0.45)
                glow(CGPoint(x: lx, y: L.wallFoot + 1), 9, rgb(1, 0.78, 0.45), 0.22)
                oval(NSRect(x: lx - 1.1, y: 6.4, width: 2.2, height: 0.8), rgb(1, 0.92, 0.70))
            }
        }
    }

    static func baySign(_ r: NSRect) -> NSRect {
        let f = font(3.9, .heavy), fa = NSFont.systemFont(ofSize: 4.2, weight: .bold)
        let w = textWidth("EMERGENCY", f) + textWidth("طوارئ", fa) + 2.4 + 4.4
        let x0 = r.minX + r.width * HU.baySign.0 + 4
        return NSRect(x: x0, y: 3.2, width: w, height: 5.0)
    }
}
