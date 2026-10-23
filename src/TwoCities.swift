import Cocoa

// ===========================================================================
// TWO CITIES: the small two-city sky of the 🌍 bar (Sky.swift), opened up to the WHOLE bar. Beirut on the left half,
// Montreal on the right, live: each city's real sky colour and its sun or moon where it really is right now (Sky.swift's
// astronomy), its skyline (Raouché's Pigeon Rocks, the corniche, a cedar / the Olympic Stadium's leaning tower, downtown,
// Mount Royal and its cross), its clock, the date when the two differ, and the temperature with a weather glyph. Between
// them the little plane flies slowly back and forth, over "7 h apart · 8,670 km". A tap on a city shows its sunrise and
// sunset; the ‹ in the first 28 pt goes back.
//
//   CityLight       the light in one city at one moment (pure)
//   TwoCitiesArt    pure drawing, shared with Ahmad's plane (MomentPlane.swift)
//   WeatherFetcher  open-meteo, no key, cached 30 min, fetched only while the view is shown; a failure = no temperature
//   TwoCitiesView   the NSButton on the bar (BarGame): a 12 fps clock only while it is shown, nothing while paused
//
// Everything is drawn TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

// MARK: - The light in a city

/// The light in one city at one moment, from Sky.swift's astronomy (the same sums as its tiles).
struct CityLight {
    var isDay: Bool
    /// 0...1 along the sun's arc (by day) or the moon's (by night).
    var progress: Double
    /// 0 night ... 1 full day.
    var dayness: Double
    /// 0...1: the warm band around sunrise and sunset.
    var glow: Double
    var moonPhase: Double
    /// Sunrise and sunset, minutes after local midnight.
    var rise: Double
    var set: Double

    var night: CGFloat { CGFloat(1 - dayness) }
    /// How visible the stars are.
    var dark: CGFloat { CGFloat((1 - dayness) * (1 - glow * 0.8)) }

    static func of(_ city: SkyCity, at date: Date) -> CityLight {
        let m = SkyMath.localMinutes(date, zone: city.zone)
        let t = SkyMath.sunTimes(lat: city.lat, lon: city.lon, zone: city.zone, date: date) ?? (rise: 360, set: 1080)
        let span = t.set > t.rise ? t.set - t.rise : t.set + 1440 - t.rise
        let sinceRise = (m - t.rise + 1440).truncatingRemainder(dividingBy: 1440)
        let isDay = sinceRise <= span
        let progress = isDay ? sinceRise / span : (sinceRise - span) / (1440 - span)
        func circ(_ a: Double, _ b: Double) -> Double {
            let d = abs(a - b).truncatingRemainder(dividingBy: 1440); return min(d, 1440 - d)
        }
        let dEvent = min(circ(m, t.rise), circ(m, t.set))
        let dayness = isDay ? TwoCitiesArt.smooth(min(sinceRise, span - sinceRise) / 45) : 0
        return CityLight(isDay: isDay, progress: progress, dayness: dayness, glow: exp(-pow(dEvent / 30, 2)),
                         moonPhase: SkyMath.moonPhase(date), rise: t.rise, set: t.set)
    }

    /// The sky at the top of the bar and at the horizon: a purple night (the app's), a soft blue day, warm at the edges.
    var sky: (top: NSColor, bottom: NSColor) {
        let A = TwoCitiesArt.self
        let top = A.mix(A.mix(A.rgb(14, 9, 40), A.rgb(44, 106, 200), dayness), A.rgb(104, 60, 156), glow * 0.85)
        let bottom = A.mix(A.mix(A.rgb(40, 27, 86), A.rgb(118, 176, 232), dayness), A.rgb(240, 132, 84), glow * 0.85)
        return (top, bottom)
    }
}

// MARK: - The art

enum TwoCitiesArt {

    static let beirut = SkyView.cities[0]
    static let montreal = SkyView.cities[1]
    /// Where the skylines stand; the water runs below it to the bottom edge.
    static let ground: CGFloat = 25.5
    static let height: CGFloat = 30

    // MARK: Helpers

    static func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> NSColor {
        NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
    }

    static func mix(_ a: NSColor, _ b: NSColor, _ t: Double) -> NSColor {
        guard let x = a.usingColorSpace(.sRGB), let y = b.usingColorSpace(.sRGB) else { return a }
        let k = CGFloat(max(0, min(1, t)))
        return NSColor(srgbRed: x.redComponent + (y.redComponent - x.redComponent) * k,
                       green: x.greenComponent + (y.greenComponent - x.greenComponent) * k,
                       blue: x.blueComponent + (y.blueComponent - x.blueComponent) * k,
                       alpha: x.alphaComponent + (y.alphaComponent - x.alphaComponent) * k)
    }

    static func mix(_ a: NSColor, _ b: NSColor, _ t: CGFloat) -> NSColor { mix(a, b, Double(t)) }

    static func smooth(_ x: Double) -> Double { let t = max(0, min(1, x)); return t * t * (3 - 2 * t) }

    /// Cheap deterministic noise, 0..<1.
    static func noise(_ a: Int, _ b: Int) -> CGFloat {
        var h = UInt32(truncatingIfNeeded: a &* 73856093 ^ b &* 19349663 &+ 0x9E3779B9)
        h ^= h >> 13; h = h &* 0x5bd1e995; h ^= h >> 15
        return CGFloat(h % 10000) / 10000
    }

    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    private static func gradient(_ colors: [NSColor], _ locations: [CGFloat]? = nil) -> CGGradient {
        CGGradient(colorsSpace: space, colors: colors.map { $0.cgColor } as CFArray, locations: locations)!
    }

    // MARK: Sky

    /// The sky from `a` (left) to `b` (right), each city's own colours, blended between x0 and x1.
    static func drawSky(_ a: CityLight, _ b: CityLight, in r: NSRect, blendFrom x0: CGFloat, to x1: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let ca = a.sky, cb = b.sky
        let opts: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        g.saveGState()
        g.clip(to: r)
        g.drawLinearGradient(gradient([ca.top, ca.bottom]), start: CGPoint(x: 0, y: r.minY), end: CGPoint(x: 0, y: ground), options: opts)
        g.beginTransparencyLayer(in: r, auxiliaryInfo: nil)
        g.drawLinearGradient(gradient([cb.top, cb.bottom]), start: CGPoint(x: 0, y: r.minY), end: CGPoint(x: 0, y: ground), options: opts)
        g.setBlendMode(.destinationIn)
        g.drawLinearGradient(gradient([NSColor(white: 0, alpha: 0), NSColor(white: 0, alpha: 1)]),
                             start: CGPoint(x: x0, y: 0), end: CGPoint(x: x1, y: 0), options: opts)
        g.endTransparencyLayer()
        g.restoreGState()
    }

    /// Stars where it is dark (`dark` gives how dark at an x), twinkling with `t` (nil: still).
    static func drawStars(in r: NSRect, dark: (CGFloat) -> CGFloat, t: Double?, seed: Int = 1) {
        let n = Int(r.width / 11)
        for k in 0..<n {
            let x = r.minX + noise(k, seed) * r.width
            let d = dark(x)
            guard d > 0.05 else { continue }
            let y = 1.6 + noise(k, seed + 7) * (ground - 9)
            let big = noise(k, seed + 3) > 0.86
            var tw: CGFloat = 0.85
            if let t {
                let rate: Double = 1.3 + Double(noise(k, seed + 5)) * 1.6
                let phase: Double = t * rate + Double(k) * 2.1
                tw = 0.62 + 0.38 * CGFloat(sin(phase))
            }
            NSColor.white.withAlphaComponent(min(1, d * tw * (big ? 1 : 0.8))).setFill()
            let s: CGFloat = big ? 1.3 : 0.9
            NSBezierPath(ovalIn: NSRect(x: x - s / 2, y: y - s / 2, width: s, height: s)).fill()
            if big {
                // a tiny cross of light on the bright ones
                NSColor.white.withAlphaComponent(min(1, d * tw * 0.45)).setFill()
                NSRect(x: x - 1.6, y: y - 0.15, width: 3.2, height: 0.3).fill()
                NSRect(x: x - 0.15, y: y - 1.6, width: 0.3, height: 3.2).fill()
            }
        }
    }

    /// Where the sun (or the moon) is on its arc over [x0, x1]: up from the horizon to near the top.
    static func orb(_ l: CityLight, from x0: CGFloat, to x1: CGFloat, top: CGFloat = 6) -> CGPoint {
        let a = Double.pi * l.progress
        let cx = (x0 + x1) / 2, hw = (x1 - x0) / 2
        return CGPoint(x: cx - hw * CGFloat(cos(a)), y: ground - 1 - (ground - 1 - top) * CGFloat(sin(a)))
    }

    static func drawSun(at p: CGPoint, radius R: CGFloat = 3.8) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.drawRadialGradient(gradient([rgb(255, 210, 63, 0.55), rgb(255, 210, 63, 0)]), startCenter: p, startRadius: 0,
                             endCenter: p, endRadius: R * 2.6, options: [])
        rgb(255, 214, 70).setFill()
        NSBezierPath(ovalIn: NSRect(x: p.x - R, y: p.y - R, width: 2 * R, height: 2 * R)).fill()
    }

    /// The moon with its real phase (Sky.swift's drawing, top-down): waxing lit on the right.
    static func drawMoon(at c: CGPoint, phase f: Double, radius R: CGFloat = 3.9) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.drawRadialGradient(gradient([rgb(220, 225, 255, 0.3), rgb(220, 225, 255, 0)]), startCenter: c, startRadius: 0,
                             endCenter: c, endRadius: R * 2.3, options: [])
        rgb(62, 66, 112).setFill()
        NSBezierPath(ovalIn: NSRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R)).fill()
        let s: CGFloat = f < 0.5 ? 1 : -1
        let k = CGFloat(cos(2 * Double.pi * f))
        let lit = NSBezierPath()
        let n = 16
        for i in 0...n {
            let t = -Double.pi / 2 + Double.pi * Double(i) / Double(n)
            let p = NSPoint(x: c.x + s * R * CGFloat(cos(t)), y: c.y + R * CGFloat(sin(t)))
            if i == 0 { lit.move(to: p) } else { lit.line(to: p) }
        }
        for i in 0...n {
            let t = Double.pi / 2 - Double.pi * Double(i) / Double(n)
            lit.line(to: NSPoint(x: c.x + s * R * k * CGFloat(cos(t)), y: c.y + R * CGFloat(sin(t))))
        }
        lit.close()
        rgb(246, 242, 222).setFill()
        lit.fill()
    }

    static func drawOrb(_ l: CityLight, at p: CGPoint, scale k: CGFloat = 1) {
        if l.isDay { drawSun(at: p, radius: 3.8 * k) } else { drawMoon(at: p, phase: l.moonPhase, radius: 3.9 * k) }
    }

    /// A soft little cloud, `w` wide, centred on c.
    static func drawCloud(at c: CGPoint, width w: CGFloat, color: NSColor) {
        color.setFill()
        let h = w * 0.36
        let p = NSBezierPath(roundedRect: NSRect(x: c.x - w / 2, y: c.y - h * 0.15, width: w, height: h * 0.6), xRadius: h * 0.3, yRadius: h * 0.3)
        p.append(NSBezierPath(ovalIn: NSRect(x: c.x - w * 0.32, y: c.y - h * 0.62, width: w * 0.36, height: h * 0.9)))
        p.append(NSBezierPath(ovalIn: NSRect(x: c.x - w * 0.06, y: c.y - h * 0.85, width: w * 0.42, height: h * 1.1)))
        p.fill()
    }

    // MARK: Water

    static func water(_ night: CGFloat) -> NSColor { mix(rgb(44, 112, 168), rgb(12, 26, 62), night) }

    /// The sea along the bottom from x0 to x1, coloured by the light at each end, with little waves moving with `t`.
    static func drawWater(from x0: CGFloat, to x1: CGFloat, left: CityLight, right: CityLight,
                          blendFrom b0: CGFloat, to b1: CGFloat, t: Double, body: Bool = true, waves: Bool = true) {
        guard let g = NSGraphicsContext.current?.cgContext, x1 > x0 else { return }
        let r = NSRect(x: x0, y: ground, width: x1 - x0, height: height - ground)
        g.saveGState()
        g.clip(to: r)
        if body {
            g.drawLinearGradient(gradient([water(left.night), water(right.night)]), start: CGPoint(x: b0, y: 0), end: CGPoint(x: b1, y: 0),
                                 options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            // a lighter line where the sea meets the sky
            NSColor.white.withAlphaComponent(0.16).setFill()
            NSRect(x: x0, y: ground, width: x1 - x0, height: 0.5).fill()
        }
        guard waves else { g.restoreGState(); return }
        // waves: short light dashes drifting slowly to the left, each bobbing a little
        let n = Int((x1 - x0) / 13) + 1
        let wave = CGMutablePath()
        for i in 0..<n {
            let row = i % 3
            let speed = 2.2 + CGFloat(row) * 0.9
            let span = x1 - x0 + 20
            var x = (CGFloat(i) * 13.7 + noise(i, 41) * 9 - speed * CGFloat(t)).truncatingRemainder(dividingBy: span)
            if x < 0 { x += span }
            x += x0 - 10
            let y = ground + 1.4 + CGFloat(row) * 1.0 + 0.25 * CGFloat(sin(t * 1.7 + Double(i)))
            wave.addRect(CGRect(x: x, y: y, width: 2.5 + noise(i, 43) * 2.5, height: 0.5))
        }
        g.addPath(wave)
        g.setFillColor(NSColor(srgbRed: 0.75, green: 0.9, blue: 1, alpha: 0.32).cgColor)
        g.fillPath()
        g.restoreGState()
    }

    // MARK: Beirut

    /// Beirut on its peninsula, left to right inside `r`: the sea and Raouché's Pigeon Rocks, the corniche (lamps, a
    /// palm), the city (a mosque's dome and minarets among the blocks), a cedar, the land's tip. Lit windows at night.
    static func drawBeirut(in r: NSRect, light: CityLight, t: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let n = light.night, gy = ground
        let landX = beirutLand(r).lowerBound
        let seaW = landX - r.minX
        g.saveGState()
        g.clip(to: NSRect(x: r.minX, y: 0, width: r.width, height: height))

        drawPigeonRocks(x: r.minX + seaW * 0.42, n: n, t: t)

        // the land, with the corniche's sea wall at its left end
        let land = NSBezierPath(roundedRect: NSRect(x: landX, y: gy - 0.8, width: r.maxX - landX - 1, height: height - gy + 2), xRadius: 1.2, yRadius: 1.2)
        mix(rgb(178, 160, 128), rgb(28, 22, 42), n).setFill()
        land.fill()
        mix(rgb(222, 208, 180), rgb(52, 42, 70), n).setFill()
        NSRect(x: landX, y: gy - 0.8, width: r.maxX - landX - 1, height: 0.9).fill()      // the promenade

        // the cedar stands back from the land's tip, which stays clear (Ahmad's envelope lands there)
        let cedarX = r.maxX - 22
        let cornicheW = min(26, (cedarX - 8 - landX) * 0.45)
        // the city between the corniche and the cedar
        drawBeirutBlocks(from: landX + cornicheW + 2, to: cedarX - 7, n: n)
        drawCorniche(from: landX, width: cornicheW, n: n)
        drawCedar(x: cedarX, ground: gy - 0.4, size: 1, n: n)
        g.restoreGState()
    }

    /// Where Beirut's land is inside its rect (the sea and the rocks are left of it).
    static func beirutLand(_ r: NSRect) -> ClosedRange<CGFloat> { (r.minX + max(24, min(46, r.width * 0.3)))...(r.maxX - 1) }
    /// Where Montreal's island is inside (and just past) its rect (the river is left of it).
    static func montrealLand(_ r: NSRect) -> ClosedRange<CGFloat> { (r.minX + max(4, min(12, r.width * 0.07)))...(r.maxX + 4) }

    /// Raouché: the big rock with its arch, and the smaller one beside it, standing in the sea.
    static func drawPigeonRocks(x cx: CGFloat, n: CGFloat, t: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let base = ground + 1.2
        func pts(_ p: [(CGFloat, CGFloat)], at x0: CGFloat) -> NSBezierPath {
            let b = NSBezierPath()
            b.move(to: NSPoint(x: x0 + p[0].0, y: base + p[0].1))
            for q in p.dropFirst() { b.line(to: NSPoint(x: x0 + q.0, y: base + q.1)) }
            b.close()
            return b
        }
        let big = pts([(-10.5, 0), (-10.8, -5), (-9.8, -9.5), (-7.6, -12.6), (-4.2, -14.6), (0.6, -14.3), (4.6, -12.8),
                       (7.6, -10.2), (9.6, -6.6), (10.6, -2.8), (10.8, 0)], at: cx)
        // the arch: a doorway right through it, the sea and the sky showing behind
        let arch = NSBezierPath()
        arch.move(to: NSPoint(x: cx - 6.4, y: base))
        arch.line(to: NSPoint(x: cx - 6.4, y: base - 3.6))
        arch.curve(to: NSPoint(x: cx - 0.4, y: base - 3.6), controlPoint1: NSPoint(x: cx - 6.2, y: base - 8.4),
                   controlPoint2: NSPoint(x: cx - 0.6, y: base - 8.4))
        arch.line(to: NSPoint(x: cx - 0.4, y: base))
        arch.close()
        big.append(arch)
        big.windingRule = .evenOdd
        let small = pts([(-3.6, 0), (-3.2, -4.6), (-1.8, -8.2), (0.2, -9.4), (2.2, -7.2), (3.4, -3.2), (3.8, 0)], at: cx + 15.5)

        let rock = mix(rgb(214, 168, 118), rgb(62, 46, 66), n)
        let shade = mix(rgb(160, 112, 78), rgb(40, 30, 50), n)
        for p in [big, small] {
            rock.setFill(); p.fill()
            // the shaded east face
            g.saveGState()
            p.addClip()
            shade.withAlphaComponent(0.85).setFill()
            NSRect(x: p.bounds.midX + p.bounds.width * 0.12, y: 0, width: p.bounds.width, height: height).fill()
            // a little green on top
            mix(rgb(96, 140, 70), rgb(30, 40, 44), n).setFill()
            NSRect(x: p.bounds.minX, y: p.bounds.minY - 1, width: p.bounds.width, height: 1.5).fill()
            g.restoreGState()
        }
        // foam where the sea breaks on them
        NSColor.white.withAlphaComponent(0.55 - 0.2 * n).setFill()
        let foam = CGFloat(sin(t * 2.1)) * 0.6
        for (x, w) in [(cx - 10.8 - foam, 3.2), (cx + 8.2 + foam, 3.0), (cx + 12 - foam, 2.2), (cx + 18.6 + foam, 2.2)] as [(CGFloat, CGFloat)] {
            NSRect(x: x, y: ground + 0.9, width: w, height: 0.6).fill()
        }
    }

    /// The corniche: the sea wall's railing, lamp posts (lit at night) and a palm.
    static func drawCorniche(from x0: CGFloat, width w: CGFloat, n: CGFloat) {
        guard w > 8, let g = NSGraphicsContext.current?.cgContext else { return }
        let gy = ground - 0.8
        // railing
        NSColor.white.withAlphaComponent(0.35 + 0.15 * (1 - n)).setFill()
        NSRect(x: x0 + 0.5, y: gy - 1.7, width: w, height: 0.4).fill()
        // lamp posts
        var lamps: [CGFloat] = []
        var x = x0 + 2.5
        while x < x0 + w { lamps.append(x); x += 9 }
        for lx in lamps {
            mix(rgb(70, 70, 80), rgb(80, 70, 100), n).setFill()
            NSRect(x: lx - 0.35, y: gy - 7, width: 0.7, height: 7).fill()
            NSRect(x: lx - 0.35, y: gy - 7, width: 1.8, height: 0.6).fill()
            let head = CGPoint(x: lx + 1.3, y: gy - 6.1)
            if n > 0.2 {
                g.drawRadialGradient(gradient([rgb(255, 214, 130, 0.55 * Double(n)), rgb(255, 214, 130, 0)]), startCenter: head,
                                     startRadius: 0, endCenter: head, endRadius: 3.6, options: [])
            }
            mix(rgb(250, 246, 230), rgb(255, 222, 140), n).setFill()
            NSBezierPath(ovalIn: NSRect(x: head.x - 0.7, y: head.y - 0.5, width: 1.4, height: 1.1)).fill()
        }
        // a palm between the first two lamps
        drawPalm(x: x0 + min(w - 2, 7), ground: gy, n: n)
    }

    static func drawPalm(x: CGFloat, ground gy: CGFloat, n: CGFloat) {
        let top = CGPoint(x: x + 1.6, y: gy - 10.5)
        let trunk = NSBezierPath()
        trunk.move(to: NSPoint(x: x, y: gy))
        trunk.curve(to: top, controlPoint1: NSPoint(x: x + 0.2, y: gy - 4), controlPoint2: NSPoint(x: x + 1.4, y: gy - 7))
        trunk.lineWidth = 1.1
        trunk.lineCapStyle = .round
        mix(rgb(138, 100, 62), rgb(46, 34, 48), n).setStroke()
        trunk.stroke()
        let leaf = mix(rgb(52, 146, 78), rgb(20, 52, 44), n)
        leaf.setStroke()
        for (dx, dy) in [(-5.2, 2.4), (-3.4, 3.6), (5.0, 2.6), (3.2, 3.8), (0.4, -1.4)] as [(CGFloat, CGFloat)] {
            let f = NSBezierPath()
            f.move(to: top)
            f.curve(to: NSPoint(x: top.x + dx, y: top.y + dy), controlPoint1: NSPoint(x: top.x + dx * 0.45, y: top.y - 1.6),
                    controlPoint2: NSPoint(x: top.x + dx * 0.85, y: top.y + dy * 0.2))
            f.lineWidth = 1.0
            f.lineCapStyle = .round
            f.stroke()
        }
    }

    /// Beirut's blocks: cream and sand by day, lit windows at night, and the dome and minarets of a mosque downtown.
    static func drawBeirutBlocks(from x0: CGFloat, to x1: CGFloat, n: CGFloat) {
        guard x1 - x0 > 6, let g = NSGraphicsContext.current?.cgContext else { return }
        let gy = ground - 0.6
        let tones = [rgb(240, 226, 198), rgb(226, 204, 170), rgb(232, 190, 160), rgb(214, 214, 204)]
        let mosqueW: CGFloat = 13
        let mosqueAt: CGFloat? = x1 - x0 > 46 ? (x0 + (x1 - x0) * 0.42).rounded() : nil
        var x = x0, k = 0
        let windows = CGMutablePath()
        while x < x1 - 3 {
            if let m = mosqueAt, x >= m - 1, x < m + mosqueW {
                drawMosque(x: m, ground: gy, n: n)
                x = m + mosqueW + 1
                continue
            }
            let w = min(4.2 + noise(k, 11) * 4.2, x1 - x)
            let h = 5 + noise(k, 13) * 7.5 + (k % 4 == 2 ? 2 : 0)
            mix(tones[k % tones.count], rgb(30, 25, 50), n).setFill()
            NSRect(x: x, y: gy - h, width: w, height: h).fill()
            // a darker roof edge and, by day, a few shaded windows; at night some are lit
            mix(rgb(150, 130, 110), rgb(22, 18, 38), n).setFill()
            NSRect(x: x, y: gy - h, width: w, height: 0.6).fill()
            var wy = gy - h + 1.8
            var row = 0
            while wy < gy - 1.2 {
                var wx = x + 1.0
                var col = 0
                while wx < x + w - 1.2 {
                    if noise(k * 31 + row, col + 5) < (n > 0.3 ? 0.42 : 0.5) {
                        windows.addRect(CGRect(x: wx, y: wy, width: 0.9, height: 0.9))
                    }
                    wx += 1.9; col += 1
                }
                wy += 2.2; row += 1
            }
            x += w + 0.7
            k += 1
        }
        g.addPath(windows)
        if n > 0.3 { g.setFillColor(rgb(255, 212, 120, Double(0.95 * n)).cgColor) }
        else { g.setFillColor(rgb(120, 110, 104, 0.45).cgColor) }
        g.fillPath()
    }

    /// A downtown mosque (Beirut's Mohammad Al-Amin): a blue dome on a block, a minaret either side.
    static func drawMosque(x: CGFloat, ground gy: CGFloat, n: CGFloat) {
        let stone = mix(rgb(236, 220, 190), rgb(34, 28, 54), n)
        let dome = mix(rgb(54, 104, 186), rgb(30, 36, 78), n)
        stone.setFill()
        NSRect(x: x + 2.5, y: gy - 4.5, width: 8, height: 4.5).fill()
        dome.setFill()
        NSBezierPath(ovalIn: NSRect(x: x + 2.9, y: gy - 8.6, width: 7.2, height: 7.2)).fill()
        stone.setFill()
        NSRect(x: x + 2.5, y: gy - 5, width: 8, height: 1).fill()
        for mx in [x + 0.9, x + 12.1] {
            stone.setFill()
            NSRect(x: mx - 0.6, y: gy - 12.5, width: 1.2, height: 12.5).fill()
            NSRect(x: mx - 1.0, y: gy - 9.6, width: 2.0, height: 0.7).fill()          // the balcony
            let cone = NSBezierPath()
            cone.move(to: NSPoint(x: mx - 0.75, y: gy - 12.5))
            cone.line(to: NSPoint(x: mx, y: gy - 15.2))
            cone.line(to: NSPoint(x: mx + 0.75, y: gy - 12.5))
            cone.close()
            dome.setFill(); cone.fill()
        }
        // a golden crescent on the dome
        mix(rgb(250, 210, 90), rgb(240, 200, 110), n).setFill()
        NSRect(x: x + 6.2, y: gy - 10.4, width: 0.6, height: 1.6).fill()
    }

    /// The cedar of the flag: tiers of green over a short trunk.
    static func drawCedar(x cx: CGFloat, ground gy: CGFloat, size k: CGFloat, n: CGFloat) {
        mix(rgb(120, 82, 52), rgb(40, 30, 42), n).setFill()
        NSRect(x: cx - 0.7 * k, y: gy - 2.6 * k, width: 1.4 * k, height: 2.6 * k).fill()
        mix(rgb(30, 146, 76), rgb(16, 58, 46), n).setFill()
        let tiers: [(w: CGFloat, y: CGFloat)] = [(11.5, 2.0), (9.4, 4.8), (7.0, 7.4), (4.4, 9.8)]
        for tier in tiers {
            let yb = gy - tier.y * k, w = tier.w * k, h = 4.0 * k
            let p = NSBezierPath()
            p.move(to: NSPoint(x: cx - w / 2, y: yb + 0.5 * k))
            p.curve(to: NSPoint(x: cx, y: yb - h), controlPoint1: NSPoint(x: cx - w * 0.25, y: yb), controlPoint2: NSPoint(x: cx - 0.6 * k, y: yb - h * 0.8))
            p.curve(to: NSPoint(x: cx + w / 2, y: yb + 0.5 * k), controlPoint1: NSPoint(x: cx + 0.6 * k, y: yb - h * 0.8), controlPoint2: NSPoint(x: cx + w * 0.25, y: yb))
            p.line(to: NSPoint(x: cx, y: yb - 0.2 * k))
            p.close()
            p.fill()
        }
    }

    // MARK: Montreal

    /// Montreal, left to right inside `r`: the St. Lawrence, the Olympic Stadium under its leaning tower, downtown (Place
    /// Ville Marie's beacon, 1000 de La Gauchetière's copper top), Mount Royal behind with its cross, lit at night. The
    /// mountain wears the season: green, autumn red and gold, or snow.
    static func drawMontreal(in r: NSRect, light: CityLight, date: Date, t: Double?) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let n = light.night, gy = ground
        g.saveGState()
        g.clip(to: NSRect(x: r.minX, y: 0, width: r.width, height: height))
        let landX = montrealLand(r).lowerBound
        // Mount Royal behind the towers, at the right end
        let mw = max(38, min(92, r.width * 0.44))
        drawMountRoyal(from: r.maxX - mw, to: r.maxX + 4, n: n, date: date, t: t)
        // the island
        let land = NSBezierPath(roundedRect: NSRect(x: landX, y: gy - 0.6, width: r.maxX - landX + 4, height: height - gy + 2), xRadius: 1.2, yRadius: 1.2)
        mix(rgb(84, 100, 88), rgb(20, 22, 38), n).setFill()
        land.fill()
        // the stadium and its tower, then downtown up to the mountain's slope
        let stadiumX = landX + 3
        let towerTop = drawOlympicStadium(x: stadiumX, n: n, t: t)
        _ = towerTop
        drawDowntown(from: stadiumX + 44, to: r.maxX - mw * 0.45, n: n, t: t)
        g.restoreGState()
    }

    static func mountainColor(_ date: Date) -> NSColor {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = montreal.zone
        switch cal.component(.month, from: date) {
        case 9, 10, 11: return rgb(176, 92, 50)        // autumn on the mountain
        case 12, 1, 2, 3: return rgb(206, 212, 224)    // snow
        default: return rgb(62, 128, 78)
        }
    }

    static func drawMountRoyal(from x0: CGFloat, to x1: CGFloat, n: CGFloat, date: Date, t: Double?) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let gy = ground, w = x1 - x0
        let peak = CGPoint(x: x0 + w * 0.5, y: gy - 11.5)
        let hill = NSBezierPath()
        hill.move(to: NSPoint(x: x0, y: gy + 1))
        hill.curve(to: peak, controlPoint1: NSPoint(x: x0 + w * 0.22, y: gy - 2), controlPoint2: NSPoint(x: x0 + w * 0.3, y: peak.y))
        hill.curve(to: NSPoint(x: x1, y: gy + 1), controlPoint1: NSPoint(x: x0 + w * 0.72, y: peak.y), controlPoint2: NSPoint(x: x0 + w * 0.8, y: gy - 3))
        hill.close()
        let base = mountainColor(date)
        mix(base, rgb(20, 22, 42), n).setFill()
        hill.fill()
        // the trees: a speckle of the season's colours
        g.saveGState()
        hill.addClip()
        let autumn = base.redComponent > 0.6 && base.greenComponent < 0.45
        let speck = autumn ? [rgb(224, 150, 54), rgb(150, 44, 36), rgb(200, 120, 40)] : [rgb(40, 100, 60), rgb(90, 150, 90), rgb(120, 130, 120)]
        let trees = CGMutablePath()
        var i = 0
        var x = x0 + 1
        while x < x1 {
            for row in 0..<4 {
                let y = peak.y + 2 + CGFloat(row) * 3 + noise(i, row) * 2
                trees.addEllipse(in: CGRect(x: x + noise(row, i) * 2, y: y, width: 1.6, height: 1.3))
            }
            x += 2.3; i += 1
        }
        g.addPath(trees)
        g.setFillColor(mix(speck[0], rgb(24, 26, 46), n).withAlphaComponent(0.8).cgColor)
        g.fillPath()
        g.restoreGState()
        // the cross on the summit (lit white at night)
        let c = CGPoint(x: peak.x + 3.5, y: peak.y + 0.6)
        if n > 0.2 {
            g.drawRadialGradient(gradient([rgb(240, 240, 255, 0.45 * Double(n)), rgb(240, 240, 255, 0)]),
                                 startCenter: CGPoint(x: c.x, y: c.y - 3.6), startRadius: 0,
                                 endCenter: CGPoint(x: c.x, y: c.y - 3.6), endRadius: 6.5, options: [])
        }
        mix(rgb(236, 236, 242), rgb(255, 255, 255), n).setFill()
        NSRect(x: c.x - 0.45, y: c.y - 7.2, width: 0.9, height: 7.2).fill()
        NSRect(x: c.x - 2.0, y: c.y - 5.6, width: 4.0, height: 0.9).fill()
    }

    /// The Olympic Stadium: a low shell, and the tower leaning over it at 45 degrees with the roof's cables. Returns the
    /// tower's tip.
    @discardableResult
    static func drawOlympicStadium(x x0: CGFloat, n: CGFloat, t: Double?) -> CGPoint {
        let gy = ground - 0.6
        let x1 = x0 + 30
        let concrete = mix(rgb(232, 232, 236), rgb(52, 54, 80), n)
        let shadow = mix(rgb(176, 178, 190), rgb(36, 38, 60), n)
        // the shell
        let bowl = NSBezierPath()
        bowl.move(to: NSPoint(x: x0, y: gy))
        bowl.curve(to: NSPoint(x: x0 + 15, y: gy - 5.6), controlPoint1: NSPoint(x: x0 + 2, y: gy - 4.6), controlPoint2: NSPoint(x: x0 + 8, y: gy - 5.6))
        bowl.curve(to: NSPoint(x: x1, y: gy), controlPoint1: NSPoint(x: x0 + 22, y: gy - 5.6), controlPoint2: NSPoint(x: x1 - 2, y: gy - 4.6))
        bowl.close()
        concrete.setFill(); bowl.fill()
        // its ribs
        shadow.setFill()
        for k in 1..<7 {
            let rx = x0 + CGFloat(k) * 30 / 7
            NSRect(x: rx - 0.25, y: gy - 3.2, width: 0.5, height: 3.2).fill()
        }
        // the tower: from its foot at the shell's east end, curving up and over it
        // nearly straight at 45 degrees and a little concave, as it is: no hook
        let b = CGPoint(x: x1 + 2.2, y: gy), c = CGPoint(x: x1 - 2.4, y: gy - 9.0), tip = CGPoint(x: x1 - 10.5, y: gy - 17.5)
        func at(_ u: CGFloat) -> CGPoint {
            let v = 1 - u
            return CGPoint(x: v * v * b.x + 2 * v * u * c.x + u * u * tip.x, y: v * v * b.y + 2 * v * u * c.y + u * u * tip.y)
        }
        var left: [CGPoint] = [], right: [CGPoint] = []
        let steps = 14
        for i in 0...steps {
            let u = CGFloat(i) / CGFloat(steps)
            let p = at(u), q = at(min(1, u + 0.02)), o = at(max(0, u - 0.02))
            let dx = q.x - o.x, dy = q.y - o.y, len = max(0.001, hypot(dx, dy))
            let half = (4.6 - 2.4 * u) / 2
            left.append(CGPoint(x: p.x + dy / len * half, y: p.y - dx / len * half))
            right.append(CGPoint(x: p.x - dy / len * half, y: p.y + dx / len * half))
        }
        let tower = NSBezierPath()
        tower.move(to: left[0])
        for p in left.dropFirst() { tower.line(to: p) }
        for p in right.reversed() { tower.line(to: p) }
        tower.close()
        // the cables holding the roof
        let cables = NSBezierPath()
        for (u, x) in [(0.62, x0 + 21), (0.74, x0 + 16), (0.86, x0 + 11.5), (0.95, x0 + 7.5)] as [(CGFloat, CGFloat)] {
            cables.move(to: at(u)); cables.line(to: NSPoint(x: x, y: gy - 5.2))
        }
        cables.lineWidth = 0.35
        concrete.withAlphaComponent(0.7).setStroke(); cables.stroke()
        concrete.setFill(); tower.fill()
        shadow.withAlphaComponent(0.6).setFill()
        // the observatory at the top, and its lit windows at night
        let deck = NSBezierPath(roundedRect: NSRect(x: tip.x - 2.6, y: tip.y - 1.2, width: 5.0, height: 3.0), xRadius: 0.9, yRadius: 0.9)
        concrete.setFill(); deck.fill()
        if n > 0.3 {
            rgb(255, 222, 150, Double(0.9 * n)).setFill()
            NSRect(x: tip.x - 1.6, y: tip.y + 0.4, width: 3.4, height: 0.7).fill()
            rgb(255, 60, 60, Double(n)).setFill()
            NSBezierPath(ovalIn: NSRect(x: tip.x - 2.9, y: tip.y - 1.6, width: 1.3, height: 1.3)).fill()
        }
        return tip
    }

    /// Downtown: glass towers, Place Ville Marie (its beacon sweeping at night) and 1000 de La Gauchetière's copper top.
    static func drawDowntown(from x0: CGFloat, to x1: CGFloat, n: CGFloat, t: Double?) {
        guard x1 - x0 > 8, let g = NSGraphicsContext.current?.cgContext else { return }
        let gy = ground - 0.5
        struct Tower { let w: CGFloat; let h: CGFloat; let kind: Int }     // 0 plain, 1 PVM, 2 the copper top, 3 notched
        let icons: [Tower] = [Tower(w: 4.5, h: 9.5, kind: 0), Tower(w: 6.5, h: 13.5, kind: 1), Tower(w: 3.6, h: 8, kind: 0),
                              Tower(w: 5.0, h: 15.5, kind: 2), Tower(w: 4.8, h: 14, kind: 3), Tower(w: 4.0, h: 10.5, kind: 0),
                              Tower(w: 5.2, h: 12, kind: 0), Tower(w: 3.8, h: 7.5, kind: 0)]
        let filler = { (k: Int) -> Tower in Tower(w: 3.6 + noise(k, 61) * 3, h: 5 + noise(k, 67) * 6, kind: 0) }
        // the icons in the middle, plain blocks either side as the room allows
        let iconsW = icons.reduce(0) { $0 + $1.w + 0.8 }
        var list: [Tower] = []
        if iconsW > x1 - x0 {
            list = icons.filter { $0.kind != 0 }
        } else {
            var room = (x1 - x0 - iconsW) / 2, k = 0
            var before: [Tower] = []
            while room > 6 { let f = filler(k); before.append(f); room -= f.w + 0.8; k += 1 }
            list = before + icons
            room = x1 - x0 - list.reduce(0) { $0 + $1.w + 0.8 }
            while room > 6 { let f = filler(k); list.append(f); room -= f.w + 0.8; k += 1 }
        }
        let glass = [rgb(150, 170, 200), rgb(128, 146, 176), rgb(170, 184, 206), rgb(110, 124, 150)]
        let night = rgb(24, 28, 50)
        var x = x0
        let warm = CGMutablePath(), cool = CGMutablePath()
        for (k, tw) in list.enumerated() where x + tw.w <= x1 + 2 {
            let col = mix(glass[k % glass.count], night, n)
            col.setFill()
            let top = gy - tw.h
            NSRect(x: x, y: top, width: tw.w, height: tw.h).fill()
            switch tw.kind {
            case 2:   // 1000 de La Gauchetière: a copper-green pyramid
                let p = NSBezierPath()
                p.move(to: NSPoint(x: x, y: top)); p.line(to: NSPoint(x: x + tw.w / 2, y: top - 3.6)); p.line(to: NSPoint(x: x + tw.w, y: top)); p.close()
                mix(rgb(96, 168, 150), rgb(40, 70, 72), n).setFill(); p.fill()
            case 3:   // a notched crown
                col.setFill()
                NSRect(x: x + tw.w * 0.3, y: top - 1.6, width: tw.w * 0.4, height: 1.6).fill()
            case 1:   // Place Ville Marie: its beacon sweeps the sky at night
                if n > 0.3, let t {
                    let a = CGFloat(t * 1.4).truncatingRemainder(dividingBy: 2 * .pi)
                    let c = CGPoint(x: x + tw.w / 2, y: top - 0.6)
                    let len: CGFloat = 16
                    let beam = NSBezierPath()
                    beam.move(to: c)
                    beam.line(to: NSPoint(x: c.x + len * cos(a - 0.08), y: c.y - abs(len * sin(a - 0.08)) * 0.45))
                    beam.line(to: NSPoint(x: c.x + len * cos(a + 0.08), y: c.y - abs(len * sin(a + 0.08)) * 0.45))
                    beam.close()
                    NSColor.white.withAlphaComponent(0.16 * n * CGFloat(abs(cos(Double(a))))).setFill()
                    beam.fill()
                }
                if n > 0.3 {
                    NSColor.white.withAlphaComponent(0.9 * n).setFill()
                    NSBezierPath(ovalIn: NSRect(x: x + tw.w / 2 - 0.7, y: top - 1.3, width: 1.4, height: 1.4)).fill()
                }
            default: break
            }
            // windows: rows of lit slits at night, faint by day
            var wy = top + 1.6, row = 0
            while wy < gy - 1 {
                var wx = x + 0.9, c = 0
                while wx < x + tw.w - 1 {
                    if noise(k * 17 + row, c + 3) < 0.45 {
                        let rect = CGRect(x: wx, y: wy, width: 0.9, height: 0.8)
                        if noise(k + 5, row * 7 + c) < 0.5 { warm.addRect(rect) } else { cool.addRect(rect) }
                    }
                    wx += 1.7; c += 1
                }
                wy += 2.0; row += 1
            }
            x += tw.w + 0.8
        }
        if n > 0.3 {
            g.addPath(warm); g.setFillColor(rgb(255, 214, 130, Double(0.95 * n)).cgColor); g.fillPath()
            g.addPath(cool); g.setFillColor(rgb(214, 232, 255, Double(0.85 * n)).cgColor); g.fillPath()
        } else {
            g.addPath(warm); g.addPath(cool)
            g.setFillColor(rgb(232, 240, 255, 0.4).cgColor); g.fillPath()
        }
    }

    // MARK: The plane, its trail, the envelope

    /// The little plane of the two-city sky (the same outline as SkyView's), seen from above, nose along `heading`
    /// (radians, top-down: 0 = right, pi = left). A dark rim so it reads on a day sky too.
    static func drawPlane(at c: CGPoint, heading: CGFloat, scale k: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let half: [(CGFloat, CGFloat)] = [
            (4.0, 0.0), (3.1, 0.55), (1.0, 0.6), (-0.7, 3.5), (-1.7, 3.5), (-1.2, 0.6),
            (-3.0, 0.6), (-3.7, 1.7), (-4.3, 1.7), (-4.0, 0.0)
        ]
        let plane = NSBezierPath()
        plane.move(to: NSPoint(x: half[0].0, y: half[0].1))
        for p in half.dropFirst() { plane.line(to: NSPoint(x: p.0, y: p.1)) }
        for p in half.reversed().dropFirst() { plane.line(to: NSPoint(x: p.0, y: -p.1)) }
        plane.close()
        plane.lineJoinStyle = .round
        g.saveGState()
        g.translateBy(x: c.x, y: c.y)
        g.rotate(by: heading)
        g.scaleBy(x: k, y: k)
        NSColor(srgbRed: 0.10, green: 0.06, blue: 0.22, alpha: 0.55).setStroke()
        plane.lineWidth = 1.1 / k
        plane.stroke()
        NSColor.white.setFill()
        plane.fill()
        // a pink stripe along the fuselage: Loulou's colours
        DoctorArt.letterPink.setFill()
        NSRect(x: -2.6, y: -0.18, width: 4.6, height: 0.36).fill()
        g.restoreGState()
    }

    /// A contrail through `points` (newest first): wide and faint, thin and bright, fading with `alpha` (per point).
    static func drawContrail(_ points: [CGPoint], alpha: [CGFloat], width w: CGFloat = 1) {
        guard points.count > 1 else { return }
        for i in 1..<points.count {
            let a = alpha[i]
            guard a > 0.01 else { continue }
            let seg = NSBezierPath()
            seg.move(to: points[i - 1]); seg.line(to: points[i])
            seg.lineCapStyle = .round
            NSColor.white.withAlphaComponent(0.16 * a).setStroke()
            seg.lineWidth = (2.2 + 1.6 * CGFloat(i) / CGFloat(points.count)) * w
            seg.stroke()
            NSColor.white.withAlphaComponent(0.62 * a).setStroke()
            seg.lineWidth = 0.7 * w
            seg.stroke()
        }
    }

    /// A pink envelope with a red heart seal, `w` wide, centred on c, turned by `angle`. `open` 0...1 lifts the flap.
    static func drawEnvelope(at c: CGPoint, width w: CGFloat, angle: CGFloat = 0, open: CGFloat = 0) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let h = w * 0.66
        g.saveGState()
        g.translateBy(x: c.x, y: c.y)
        g.rotate(by: angle)
        let body = NSBezierPath(roundedRect: NSRect(x: -w / 2, y: -h / 2, width: w, height: h), xRadius: 0.6, yRadius: 0.6)
        DoctorArt.letterPink.setFill(); body.fill()
        DoctorArt.ink.withAlphaComponent(0.75).setStroke(); body.lineWidth = 0.5; body.stroke()
        // the flap: closed it points down into the envelope; open it stands up above it
        let tipY = -h / 2 + (h * 0.62) * (1 - 2 * open)
        let flap = NSBezierPath()
        flap.move(to: NSPoint(x: -w / 2 + 0.2, y: -h / 2 + 0.2))
        flap.line(to: NSPoint(x: 0, y: tipY))
        flap.line(to: NSPoint(x: w / 2 - 0.2, y: -h / 2 + 0.2))
        if open > 0.5 {
            flap.close()
            NSColor(srgbRed: 1.0, green: 0.78, blue: 0.86, alpha: 1).setFill(); flap.fill()
        }
        DoctorArt.ink.withAlphaComponent(0.6).setStroke(); flap.lineWidth = 0.45; flap.lineJoinStyle = .round; flap.stroke()
        if open < 0.5 {
            NSColor(srgbRed: 0.92, green: 0.16, blue: 0.32, alpha: 1).setFill()
            MascotArt.heartPath(center: CGPoint(x: 0, y: h * 0.06), size: w * 0.34).fill()
        }
        g.restoreGState()
    }

    // MARK: Text

    /// Text with a soft dark halo, so it reads on a day sky and a night one alike.
    static func drawText(_ s: NSAttributedString, at p: CGPoint) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.setShadow(offset: .zero, blur: 2.5, color: NSColor(srgbRed: 0.03, green: 0.02, blue: 0.08, alpha: 0.9).cgColor)
        s.draw(at: p)
        g.restoreGState()
    }
}

// MARK: - The weather

/// The temperature and weather in both cities from open-meteo (free, no key). Cached 30 min; fetched only when the Two
/// Cities view is on screen and the reading is stale; a reading is shown for up to 3 h. Any failure is simply no
/// temperature (never an error on screen); a failed city waits 5 min before it is tried again.
final class WeatherFetcher {

    struct Place: Equatable {
        let key: String
        let lat: Double
        let lon: Double
        var url: URL {
            URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,weather_code&timezone=auto")!
        }
    }

    struct Reading: Equatable {
        let celsius: Double
        let code: Int
        let at: Date
    }

    static let beirut = Place(key: "beirut", lat: 33.89, lon: 35.50)
    static let montreal = Place(key: "montreal", lat: 45.50, lon: -73.57)
    static let places = [beirut, montreal]
    static let freshFor: TimeInterval = 30 * 60
    static let keepFor: TimeInterval = 3 * 3600
    static let retryAfter: TimeInterval = 5 * 60

    /// The one the app uses: its cache outlives each Two Cities view.
    static let shared = WeatherFetcher()

    /// The network, injectable so the preview never touches it: a URL in, the body (or nil) out, on any queue.
    var load: (URL, @escaping (Data?) -> Void) -> Void = { url, done in
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        WeatherFetcher.session.dataTask(with: req) { d, r, e in
            let ok = e == nil && ((r as? HTTPURLResponse)?.statusCode ?? 0) == 200
            done(ok ? d : nil)
        }.resume()
    }
    var now: () -> Date = { Date() }
    var log: (String) -> Void = { Log.write($0) }
    /// A reading arrived (on the main thread).
    var onChange: (() -> Void)?

    private(set) var readings: [String: Reading] = [:]
    private var inFlight: Set<String> = []
    private var lastTry: [String: Date] = [:]
    private(set) var requests = 0

    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.timeoutIntervalForResource = 20
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    /// The reading to show for a place: nil when there is none younger than 3 h.
    func reading(_ p: Place) -> Reading? {
        guard let r = readings[p.key], now().timeIntervalSince(r.at) < Self.keepFor else { return nil }
        return r
    }

    /// Asks for every place whose reading is older than 30 min (and that is not already asked for, or failed < 5 min ago).
    func refreshIfStale(_ places: [Place] = WeatherFetcher.places) {
        let t = now()
        for p in places {
            if let r = readings[p.key], t.timeIntervalSince(r.at) < Self.freshFor { continue }
            if inFlight.contains(p.key) { continue }
            if let last = lastTry[p.key], t.timeIntervalSince(last) < Self.retryAfter { continue }
            inFlight.insert(p.key)
            lastTry[p.key] = t
            requests += 1
            load(p.url) { [weak self] data in
                if Thread.isMainThread { self?.received(data, for: p) }
                else { DispatchQueue.main.async { self?.received(data, for: p) } }
            }
        }
    }

    private func received(_ data: Data?, for p: Place) {
        inFlight.remove(p.key)
        guard let r = Self.parse(data, at: now()) else {
            log("weather: \(p.key) unavailable")
            return
        }
        readings[p.key] = r
        log("weather: \(p.key) updated")
        onChange?()
    }

    /// open-meteo's answer: {"current": {"temperature_2m": 18.4, "weather_code": 2, ...}}; anything else is nil.
    static func parse(_ data: Data?, at date: Date) -> Reading? {
        guard let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cur = obj["current"] as? [String: Any],
              let temp = (cur["temperature_2m"] as? NSNumber)?.doubleValue,
              let code = (cur["weather_code"] as? NSNumber)?.intValue,
              temp.isFinite, temp > -80, temp < 70, (0...99).contains(code) else { return nil }
        return Reading(celsius: temp, code: code, at: date)
    }

    /// A glyph for a WMO weather code, by day or by night.
    static func glyph(_ code: Int, day: Bool) -> String {
        switch code {
        case 0: return day ? "☀️" : "🌙"
        case 1, 2: return day ? "🌤️" : "☁️"
        case 3: return "☁️"
        case 45, 48: return "🌫️"
        case 51...57, 80...82: return "🌦️"
        case 61...67: return "🌧️"
        case 71...77, 85, 86: return "🌨️"
        case 95...99: return "⛈️"
        default: return "☁️"
        }
    }
}

// MARK: - The facts between them

enum TwoCities {

    /// Great-circle distance between the two cities, in km (haversine on the mean Earth radius).
    static let distanceKm: Double = {
        let a = TwoCitiesArt.beirut, b = TwoCitiesArt.montreal
        let r = Double.pi / 180, R = 6371.0088
        let dLat = (b.lat - a.lat) * r, dLon = (b.lon - a.lon) * r
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(a.lat * r) * cos(b.lat * r) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * R * asin(min(1, sqrt(h)))
    }()

    /// "8,670 km": to the nearest 10 km.
    static var distanceLabel: String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        let km = (distanceKm / 10).rounded() * 10
        return (f.string(from: NSNumber(value: km)) ?? "\(Int(km))") + " km"
    }

    /// How many hours Beirut is ahead of Montreal at `date` (their real zones, so it changes with the DST weeks: 7 h
    /// most of the year, 6 h for the week or so when one has changed its clocks and the other not yet).
    static func hoursApart(at date: Date) -> Double {
        Double(TwoCitiesArt.beirut.zone.secondsFromGMT(for: date) - TwoCitiesArt.montreal.zone.secondsFromGMT(for: date)) / 3600
    }

    static func apartLabel(at date: Date) -> String {
        let h = hoursApart(at: date)
        let s = h == h.rounded() ? "\(Int(abs(h)))" : String(format: "%.1f", abs(h))
        return "\(s) h apart"
    }

    static func clock(_ date: Date, in zone: TimeZone) -> String { formatter("HH:mm", zone).string(from: date) }
    static func day(_ date: Date, in zone: TimeZone) -> String { formatter("EEE d", zone).string(from: date) }

    /// Minutes after midnight as "06:12".
    static func hhmm(_ minutes: Double) -> String {
        let m = (Int(minutes.rounded()) % 1440 + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    private static var formatters: [String: DateFormatter] = [:]
    private static func formatter(_ pattern: String, _ zone: TimeZone) -> DateFormatter {
        let key = pattern + zone.identifier
        if let f = formatters[key] { return f }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = pattern
        f.timeZone = zone
        formatters[key] = f
        return f
    }
}

// MARK: - What the view shows at one moment

/// Everything a Two Cities frame depends on: the real date, the animation's seconds, the taps, the weather.
struct TwoCitiesState {
    var date: Date
    var t: Double
    var details: [Bool] = [false, false]
    var weather: [WeatherFetcher.Reading?] = [nil, nil]
}

extension TwoCitiesArt {

    /// The back button's room at the left end.
    static let backWidth: CGFloat = 28

    struct Layout {
        let width: CGFloat
        /// The middle, where the plane flies.
        let centre: NSRect
        /// Each city's half (Beirut, Montreal), the back button excluded.
        let halves: [NSRect]
        /// Each city's clock-and-words block, at the outer end of its half.
        let blocks: [NSRect]
        /// Where each skyline stands.
        let skylines: [NSRect]
        let clockSize: CGFloat

        init(width w: CGFloat) {
            width = w
            let cw = min(186, max(110, w * 0.19))
            let c = NSRect(x: ((w + backWidth - cw) / 2).rounded(), y: 0, width: cw, height: TwoCitiesArt.height)
            centre = c
            halves = [NSRect(x: backWidth, y: 0, width: c.minX - backWidth, height: TwoCitiesArt.height),
                      NSRect(x: c.maxX, y: 0, width: w - c.maxX, height: TwoCitiesArt.height)]
            let narrow = halves[0].width < 300
            clockSize = narrow ? 16 : 19
            let bw: CGFloat = narrow ? 116 : 128
            blocks = [NSRect(x: halves[0].minX + 4, y: 0, width: bw, height: TwoCitiesArt.height),
                      NSRect(x: halves[1].maxX - 4 - bw, y: 0, width: bw, height: TwoCitiesArt.height)]
            skylines = [NSRect(x: blocks[0].maxX + 4, y: 0, width: halves[0].maxX - blocks[0].maxX - 4, height: TwoCitiesArt.height),
                        NSRect(x: halves[1].minX, y: 0, width: blocks[1].minX - 4 - halves[1].minX, height: TwoCitiesArt.height)]
        }

        /// Which city a tap at x is for (0 Beirut, 1 Montreal), nil for the back button.
        func city(at x: CGFloat) -> Int? { x < backWidth ? nil : (x < centre.midX ? 0 : 1) }
    }

    /// The plane's route over the middle: an arc from Beirut's side to Montreal's.
    static func route(_ c: NSRect) -> (from: CGPoint, to: CGPoint, lift: CGFloat) {
        (CGPoint(x: c.minX + 16, y: 12.5), CGPoint(x: c.maxX - 16, y: 12.5), 7)
    }

    static func routePoint(_ c: NSRect, _ s: CGFloat) -> CGPoint {
        let r = route(c)
        return CGPoint(x: r.from.x + (r.to.x - r.from.x) * s, y: r.from.y - r.lift * sin(.pi * s))
    }

    /// Back and forth along the route: 9 s each way, easing into each turn.
    static let crossing: Double = 9

    static func planeS(_ t: Double) -> CGFloat { CGFloat((1 - cos(Double.pi * t / crossing)) / 2) }

    /// The picture in four layers, bottom to top: the sky; the stars (they twinkle); everything that changes only with
    /// the minute, a tap or the weather (suns and moons, the sea, the cities, the words); what moves every frame (the
    /// waves, the plane). The view keeps the sky and the minute's layer as images, so a frame draws only the stars, the
    /// waves and the plane over two images.
    enum Layer { case sky, stars, still, moving }

    /// A key for the still layer: it is redrawn only when this changes.
    static func stillKey(_ s: TwoCitiesState, width w: CGFloat) -> String {
        let minute = Int(s.date.timeIntervalSince1970 / 60)
        let wx = s.weather.map { $0.map { "\($0.celsius),\($0.code)" } ?? "-" }.joined(separator: "/")
        return "\(Int(w * 10))|\(minute)|\(s.details)|\(wx)"
    }

    /// The whole Two Cities bar, or some of its layers.
    static func drawTwoCities(_ s: TwoCitiesState, in b: NSRect, layers: Set<Layer> = [.sky, .stars, .still, .moving]) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let L = Layout(width: b.width)
        let cities = [beirut, montreal]
        let lights = cities.map { CityLight.of($0, at: s.date) }
        g.saveGState()
        g.translateBy(x: b.minX, y: b.minY)
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: b.width, height: height)).addClip()

        // one sky: each city's own over its half, blended over the middle
        if layers.contains(.sky) {
            drawSky(lights[0], lights[1], in: NSRect(x: 0, y: 0, width: b.width, height: height), blendFrom: L.centre.minX + 10, to: L.centre.maxX - 10)
        }
        if layers.contains(.stars) {
            drawStars(in: NSRect(x: 0, y: 0, width: b.width, height: height),
                      dark: { x in x < L.centre.midX ? lights[0].dark : lights[1].dark }, t: s.t, seed: 3)
        }
        if layers.contains(.still) { drawStill(s, L, lights) }
        if layers.contains(.moving) { drawMoving(s, L, lights) }
        g.restoreGState()
    }

    private static func drawStill(_ s: TwoCitiesState, _ L: Layout, _ lights: [CityLight]) {
        let cities = [beirut, montreal]
        let w = L.width
        // each sun or moon on its own arc, over its skyline (never behind the words)
        for i in 0..<2 {
            let r = L.skylines[i]
            drawOrb(lights[i], at: orb(lights[i], from: r.minX + 8, to: r.maxX - 8, top: 5.5), scale: 1.1)
        }
        drawWater(from: 0, to: w, left: lights[0], right: lights[1], blendFrom: L.centre.minX, to: L.centre.maxX, t: 0, waves: false)
        drawBeirut(in: L.skylines[0], light: lights[0], t: 0)
        drawMontreal(in: L.skylines[1], light: lights[1], date: s.date, t: nil)

        // the plane's dashed route over the middle
        let route = NSBezierPath()
        for k in 0...24 {
            let p = routePoint(L.centre, CGFloat(k) / 24)
            if k == 0 { route.move(to: p) } else { route.line(to: p) }
        }
        route.setLineDash([1.4, 2.6], count: 2, phase: 0)
        route.lineWidth = 0.6
        NSColor.white.withAlphaComponent(0.3).setStroke()
        route.stroke()

        // how far apart, under the route
        let small = NSFont.systemFont(ofSize: 8.5, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [.font: small, .foregroundColor: NSColor.white.withAlphaComponent(0.88)]
        var label = NSAttributedString(string: "\(TwoCities.apartLabel(at: s.date))  ·  \(TwoCities.distanceLabel)", attributes: attrs)
        // the plane turns at the route's ends: on a narrow bar the words must stay inside them
        let ends = TwoCitiesArt.route(L.centre), span = ends.to.x - ends.from.x
        if label.size().width > span - 30 {
            let h = TwoCities.apartLabel(at: s.date).replacingOccurrences(of: " apart", with: "")
            label = NSAttributedString(string: "\(h) · \(TwoCities.distanceLabel)", attributes: attrs)
        }
        let lw = label.size().width
        drawText(label, at: CGPoint(x: (L.centre.midX - lw / 2).rounded(), y: 16.5))

        // the clocks and the words, at the outer ends
        let localDays = cities.map { TwoCities.day(s.date, in: $0.zone) }
        let differ = localDays[0] != localDays[1]
        for i in 0..<2 {
            // a narrow bar says just the weekday
            let day = L.clockSize < 19 ? String(localDays[i].prefix(3)) : localDays[i]
            drawBlock(city: i, in: L.blocks[i], clockSize: L.clockSize, date: s.date, light: lights[i],
                      day: differ ? day : nil, weather: s.weather[i], details: s.details[i])
        }

        // the way back
        GameMenuArt.drawBack(in: NSRect(x: 0, y: 0, width: backWidth, height: height))
    }

    private static func drawMoving(_ s: TwoCitiesState, _ L: Layout, _ lights: [CityLight]) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        // the waves, on the open water only (not over the land)
        let bl = beirutLand(L.skylines[0]), ml = montrealLand(L.skylines[1])
        g.saveGState()
        g.clip(to: [NSRect(x: 0, y: 0, width: bl.lowerBound, height: height),
                    NSRect(x: bl.upperBound, y: 0, width: ml.lowerBound - bl.upperBound, height: height),
                    NSRect(x: ml.upperBound, y: 0, width: max(0, L.width - ml.upperBound), height: height)])
        drawWater(from: 0, to: L.width, left: lights[0], right: lights[1], blendFrom: L.centre.minX, to: L.centre.maxX, t: s.t, body: false)
        g.restoreGState()

        // the plane, back and forth over the middle, with a short trail
        var trail: [CGPoint] = [], alpha: [CGFloat] = []
        for k in 0..<14 {
            let tt = s.t - Double(k) * 0.09
            trail.append(routePoint(L.centre, planeS(tt)))
            alpha.append(0.8 * (1 - CGFloat(k) / 14))
        }
        drawContrail(trail, alpha: alpha, width: 0.8)
        let p = routePoint(L.centre, planeS(s.t)), q = routePoint(L.centre, planeS(s.t + 0.25))
        let heading = hypot(q.x - p.x, q.y - p.y) < 0.01 ? (sin(Double.pi * s.t / crossing) >= 0 ? 0 : .pi) : atan2(q.y - p.y, q.x - p.x)
        drawPlane(at: p, heading: heading, scale: 1.25)
    }

    /// A layer drawn once into an image at the bar's pixel scale (top-down inside), to be blitted every frame.
    static func layerImage(_ s: TwoCitiesState, width w: CGFloat, scale k: CGFloat, layers: Set<Layer>) -> CGImage? {
        let pw = Int((w * k).rounded(.up)), ph = Int((height * k).rounded(.up))
        guard pw > 0, ph > 0, let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(ph))
        ctx.scaleBy(x: k, y: -k)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        drawTwoCities(s, in: NSRect(x: 0, y: 0, width: w, height: height), layers: layers)
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    /// Blits a layer image into the (top-down) bar at `b`.
    static func drawLayerImage(_ img: CGImage, in b: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.translateBy(x: b.minX, y: b.minY + height)
        g.scaleBy(x: 1, y: -1)
        g.interpolationQuality = .none
        g.draw(img, in: CGRect(x: 0, y: 0, width: b.width, height: height))
        g.restoreGState()
    }

    /// One city's words: the clock big, then its name (and the day when the two cities' dates differ) and the weather;
    /// after a tap, its sunrise and sunset instead. Beirut's block reads from the left end, Montreal's from the right.
    static func drawBlock(city i: Int, in r: NSRect, clockSize: CGFloat, date: Date, light: CityLight, day: String?,
                          weather: WeatherFetcher.Reading?, details: Bool) {
        let city = i == 0 ? beirut : montreal
        let clockFont = NSFont.monospacedDigitSystemFont(ofSize: clockSize, weight: .semibold)
        let clock = NSAttributedString(string: TwoCities.clock(date, in: city.zone), attributes: [.font: clockFont, .foregroundColor: NSColor.white])
        let cw = clock.size().width
        let clockY = 15 + clockFont.capHeight / 2 - clockFont.ascender
        let small = NSFont.systemFont(ofSize: 9, weight: .semibold)
        let dim = NSColor.white.withAlphaComponent(0.82)
        var lines: [NSAttributedString] = []
        if details {
            let sun = NSFont.systemFont(ofSize: 8.5, weight: .medium)
            func line(_ label: String, _ v: Double) -> NSAttributedString {
                let s = NSMutableAttributedString(string: label + " ", attributes: [.font: sun, .foregroundColor: dim])
                s.append(NSAttributedString(string: TwoCities.hhmm(v), attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold), .foregroundColor: NSColor.white]))
                return s
            }
            lines = [line("sunrise", light.rise), line("sunset", light.set)]
        } else {
            let name = NSMutableAttributedString(string: i == 0 ? "Beirut" : "Montreal", attributes: [.font: small, .foregroundColor: NSColor.white])
            if let day { name.append(NSAttributedString(string: "  " + day, attributes: [.font: NSFont.systemFont(ofSize: 8.5, weight: .medium), .foregroundColor: dim])) }
            lines.append(name)
            if let w = weather {
                let s = NSMutableAttributedString(string: WeatherFetcher.glyph(w.code, day: light.isDay) + " ", attributes: [.font: NSFont.systemFont(ofSize: 8.5)])
                s.append(NSAttributedString(string: "\(Int(w.celsius.rounded()))°", attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold), .foregroundColor: NSColor.white]))
                lines.append(s)
            }
        }
        let words = lines.map { $0.size().width }.max() ?? 0
        let gap: CGFloat = 6
        let tops: [CGFloat] = lines.count == 1 ? [9.5] : [3.6, 15.4]
        if i == 0 {
            drawText(clock, at: CGPoint(x: r.minX + 2, y: clockY))
            for (k, l) in lines.enumerated() { drawText(l, at: CGPoint(x: r.minX + 2 + cw + gap, y: tops[k])) }
        } else {
            drawText(clock, at: CGPoint(x: r.maxX - 2 - cw, y: clockY))
            for (k, l) in lines.enumerated() {
                drawText(l, at: CGPoint(x: r.maxX - 2 - cw - gap - l.size().width, y: tops[k]))
            }
        }
        _ = words
    }
}

// MARK: - The view

/// The Two Cities bar, the whole Touch Bar (BarGame, like the full-bar games): the app builds it with `TwoCitiesView()`
/// and nothing else, sets the callbacks, and pauses it whenever it is not what she is looking at.
final class TwoCitiesView: NSButton, BarGame {

    /// Known to fit any bar; the host widens it to the whole bar (~988 pt).
    static let preferredWidth: CGFloat = 572
    /// Slow is plenty: the plane drifts, the stars twinkle, the sea moves.
    static let fps: Double = 12

    // BarGame
    /// No timers at all while paused (or off screen).
    var paused = false { didSet { if paused != oldValue { sync() } } }
    /// The ‹ (the first 28 pt): back to the 🌍 bar.
    var onExit: (() -> Void)?
    /// Every tap (the bar's idle clock).
    var onTouch: (() -> Void)?
    /// A light tap when she toggles a city's sunrise and sunset.
    var onHaptic: ((Bool) -> Void)?
    /// Frames really drawn: an item too wide for the bar is silently left out and draws nothing.
    private(set) var framesDrawn = 0

    /// The animation's clock (seconds); the preview replaces it and calls tick() itself.
    var now: () -> CFTimeInterval = { CACurrentMediaTime() }
    /// The real time in the two cities; the preview sets any moment.
    var date: () -> Date = { Date() }
    var weather: WeatherFetcher = .shared
    var log: (String) -> Void = { Log.write($0) }
    /// Whether it is on screen: in a window. The preview says yes without one.
    var onScreen: () -> Bool = { false }

    /// The sunrise/sunset line, per city (Beirut, Montreal).
    private(set) var details = [false, false]
    private(set) var isOpen = false
    var isTicking: Bool { timer != nil }

    private var timer: Timer?
    /// The sky and the minute's still layer as images (key, pixel scale), redrawn when the minute, a tap, the weather or
    /// the width changes.
    private var cache: (key: String, scale: CGFloat, sky: CGImage, still: CGImage)?
    /// Turn the images off (the preview compares a cached frame with a full drawing).
    var cachesLayers = true
    private(set) var layerRedraws = 0
    private var openedAt: CFTimeInterval = 0
    private var lastMinute = -1
    private var toldNoPosition = false

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: 30) }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
        onScreen = { [weak self] in self?.window != nil }
    }

    required init?(coder: NSCoder) { fatalError("TwoCitiesView is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    }

    deinit { timer?.invalidate() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        sync()
    }

    /// Opens (clock on, weather asked for if stale) when it is shown and not paused; closes (nothing left running)
    /// otherwise. Called on every change of either.
    func sync() {
        let show = !paused && onScreen()
        if show && !isOpen { open() } else if !show && isOpen { close() }
    }

    private func open() {
        isOpen = true
        openedAt = now()
        lastMinute = -1
        log("twocities: open at \(Int(bounds.width)) pt")
        weather.onChange = { [weak self] in self?.needsDisplay = true }
        weather.refreshIfStale()
        let t = Timer(timeInterval: 1.0 / Self.fps, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)          // a default-mode timer freezes while a touch is tracked
        timer = t
        needsDisplay = true
    }

    private func close() {
        isOpen = false
        timer?.invalidate(); timer = nil
        log("twocities: closed (\(framesDrawn) frames at \(Int(bounds.width)) pt)")
    }

    /// One frame: the plane moves on; once a minute the weather is checked for staleness (no request if fresh).
    func tick() {
        guard isOpen, !paused else { return }
        let minute = Int(date().timeIntervalSince1970 / 60)
        if minute != lastMinute {
            lastMinute = minute
            weather.refreshIfStale()
        }
        needsDisplay = true
    }

    /// What it shows right now.
    var shown: TwoCitiesState {
        TwoCitiesState(date: date(), t: isOpen ? now() - openedAt : 0, details: details,
                       weather: WeatherFetcher.places.map { weather.reading($0) })
    }

    // MARK: Taps (on the release, with the position in the current event)

    @objc private func tapped() {
        let e = NSApp.currentEvent
        let x = Self.x(of: e, in: self)
        if x == nil && !toldNoPosition {
            toldNoPosition = true
            log("twocities: a tap without a position (event type \(e.map { String($0.type.rawValue) } ?? "none"))")
        }
        tap(atX: x)
    }

    /// A tap at x: the ‹ leaves; a city toggles its sunrise and sunset.
    func tap(atX x: CGFloat?) {
        onTouch?()
        guard let x else { return }
        let L = TwoCitiesArt.Layout(width: bounds.width)
        guard let i = L.city(at: x) else {
            if isOpen { close() }
            onExit?()
            return
        }
        details[i].toggle()
        onHaptic?(false)
        if paused { paused = false }
        needsDisplay = true
    }

    static func x(of event: NSEvent?, in view: NSView) -> CGFloat? {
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
        let s = shown
        guard cachesLayers, let g = NSGraphicsContext.current?.cgContext else { TwoCitiesArt.drawTwoCities(s, in: bounds); return }
        let ctm = g.ctm
        let scale = min(4, max(1, (hypot(ctm.a, ctm.b) * 2).rounded() / 2))
        let key = TwoCitiesArt.stillKey(s, width: bounds.width)
        if cache?.key != key || cache?.scale != scale {
            if let sky = TwoCitiesArt.layerImage(s, width: bounds.width, scale: scale, layers: [.sky]),
               let still = TwoCitiesArt.layerImage(s, width: bounds.width, scale: scale, layers: [.still]) {
                cache = (key, scale, sky, still)
                layerRedraws += 1
            } else {
                cache = nil
            }
        }
        guard let c = cache else { TwoCitiesArt.drawTwoCities(s, in: bounds); return }
        TwoCitiesArt.drawLayerImage(c.sky, in: bounds)
        TwoCitiesArt.drawTwoCities(s, in: bounds, layers: [.stars])
        TwoCitiesArt.drawLayerImage(c.still, in: bounds)
        TwoCitiesArt.drawTwoCities(s, in: bounds, layers: [.moving])
    }
}
