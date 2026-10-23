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
//   TwoCitiesView   the NSButton on the bar (BarGame): a 60 fps clock only while it is shown, nothing while paused;
//                   its still layers cached at 2x or more (TwoCitiesArt.cacheScale), never at the 1x the bar reports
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
    static func drawPigeonRocks(x cx: CGFloat, n: CGFloat, t: Double, base: CGFloat = ground + 1.2) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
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
            NSRect(x: x, y: base - 0.3, width: w, height: 0.6).fill()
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

    static func drawMountRoyal(from x0: CGFloat, to x1: CGFloat, n: CGFloat, date: Date, t: Double?, gy: CGFloat = ground, height hh: CGFloat = 11.5) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let w = x1 - x0
        let peak = CGPoint(x: x0 + w * 0.5, y: gy - hh)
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
    static func drawOlympicStadium(x x0: CGFloat, n: CGFloat, t: Double?, gy: CGFloat = ground - 0.6) -> CGPoint {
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

    /// The panoramas' rows, top-down: the buildings stand on `base`; the road's two lanes; the promenade where people
    /// walk and the palms and maples stand; the quay, with the front water below it; the open water's horizon between
    /// the two cities.
    enum Row {
        static let base: CGFloat = 22.6
        static let farLane: CGFloat = 23.25
        static let nearLane: CGFloat = 24.2
        static let walk: CGFloat = 25.7
        static let quay: CGFloat = 26.5
        static let horizon: CGFloat = 20.6
    }

    struct Layout {
        let width: CGFloat
        /// Where the two panoramas meet, over the open water.
        let mid: CGFloat
        /// Each city's clock-and-words block, at its end of the bar.
        let blocks: [NSRect]
        let clockSize: CGFloat
        /// Beirut's land ends here: the rocks, the fishing boats and the open water lie beyond.
        let coast: CGFloat
        /// Montreal's island starts here: the St. Lawrence lies before it.
        let shore: CGFloat
        /// The Jacques Cartier bridge leaves the river's far side here.
        let bridgeStart: CGFloat
        /// Where each city's buildings stand (clear of its words).
        let beirutCity: ClosedRange<CGFloat>
        let montrealCity: ClosedRange<CGFloat>
        let narrow: Bool

        init(width w: CGFloat) {
            width = w
            mid = ((w + backWidth) / 2).rounded()
            let half = mid - backWidth
            narrow = half < 340
            clockSize = narrow ? 16 : 19
            let bw: CGFloat = narrow ? 116 : 128
            blocks = [NSRect(x: backWidth + 4, y: 0, width: bw, height: 30), NSRect(x: w - 4 - bw, y: 0, width: bw, height: 30)]
            coast = (mid - max(66, half * 0.24)).rounded()
            shore = (mid + max(58, half * 0.2)).rounded()
            bridgeStart = (mid + (shore - mid) * 0.42).rounded()
            beirutCity = (blocks[0].maxX + 4)...(coast - 9)
            montrealCity = (shore + 1)...(blocks[1].minX - 4)
        }

        /// Which city a tap at x is for (0 Beirut, 1 Montreal), nil for the back button.
        func city(at x: CGFloat) -> Int? { x < backWidth ? nil : (x < mid ? 0 : 1) }

        /// The plane's route: low over the open water, from past Raouché to the bridge.
        var route: (from: CGPoint, to: CGPoint, lift: CGFloat) {
            (CGPoint(x: coast + 44, y: 18.6), CGPoint(x: bridgeStart - 7, y: 18.6), 3.4)
        }

        func routePoint(_ s: CGFloat) -> CGPoint {
            let r = route
            return CGPoint(x: r.from.x + (r.to.x - r.from.x) * s, y: r.from.y - r.lift * sin(.pi * s))
        }

        /// Montreal's landmarks along its waterfront (x of each), packed into the room it has; nil = left out (narrow bar).
        var montreal: MontrealPlan { MontrealPlan(self) }
        var beirut: BeirutPlan { BeirutPlan(self) }
    }

    struct BeirutPlan {
        let mosque: CGFloat           // the mosque's centre (the cathedral's tower stands just right of it)
        let lighthouse: CGFloat
        let rocks: CGFloat
        let cart: CGFloat
        let city: ClosedRange<CGFloat>
        init(_ L: Layout) {
            city = L.beirutCity
            let w = city.upperBound - city.lowerBound
            mosque = (w < 70 ? city.lowerBound + 13 : city.lowerBound + w * 0.42).rounded()
            lighthouse = L.coast - 5
            rocks = L.coast + 19
            cart = L.coast - 30
        }
    }

    struct MontrealPlan {
        let habitat: CGFloat?
        let wheel: CGFloat
        let clockTower: CGFloat?
        let notreDame: CGFloat?
        let downtown: ClosedRange<CGFloat>
        let stadium: CGFloat
        let biosphere: CGFloat
        init(_ L: Layout) {
            let c = L.montrealCity
            stadium = c.upperBound - 34
            biosphere = L.bridgeStart + 13
            var x = c.lowerBound + 9                          // past the bridge's ramp
            let room = stadium - 6 - x
            let full = room > 120
            habitat = full ? x : nil
            if full { x += 22 }
            wheel = x + 7
            x += 16
            clockTower = full ? x + 1.5 : nil
            if full { x += 6 }
            notreDame = full ? x + 3.5 : nil
            if full { x += 10 }
            downtown = x...(stadium - 5)
        }
    }

    /// Back and forth along the route: 9 s each way, easing into each turn.
    static let crossing: Double = 9

    static func planeS(_ t: Double) -> CGFloat { CGFloat((1 - cos(Double.pi * t / crossing)) / 2) }

    // MARK: Life in the windows

    /// Is window `k` lit at `m` minutes after local midnight? They come on one by one from just before sunset to two
    /// hours after, and go dark one by one between 22:00 and 02:30; a few are on before sunrise. Some flats are empty.
    static func lit(_ k: Int, _ m: Double, _ l: CityLight) -> Bool {
        let h1 = Double(noise(k, 101)), h2 = Double(noise(k, 103)), h3 = Double(noise(k, 107))
        guard h3 < 0.78 else { return false }
        let on = l.set - 25 + h1 * 120, off = 22 * 60 + h2 * 270
        let mm = m < 12 * 60 ? m + 1440 : m
        if mm >= on && mm < off { return true }
        if h2 > 0.66, m >= l.rise - 75 + h1 * 40, m < l.rise + 15 { return true }
        return false
    }

    /// Dark glass by day; at night the lit ones warm (or a cool TV-blue now and then).
    static func drawWindows(_ rects: [(CGRect, Int)], minutes m: Double, light l: CityLight) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let dark = CGMutablePath(), warm = CGMutablePath(), cool = CGMutablePath()
        for (r, k) in rects {
            if lit(k, m, l) { if noise(k, 109) < 0.82 { warm.addRect(r) } else { cool.addRect(r) } } else { dark.addRect(r) }
        }
        let n = Double(l.night)
        g.addPath(dark); g.setFillColor(mix(rgb(70, 84, 110, 0.55), rgb(10, 8, 24, 0.75), n).cgColor); g.fillPath()
        g.addPath(warm); g.setFillColor(mix(rgb(120, 110, 90, 0.6), rgb(255, 210, 118, 0.95), n).cgColor); g.fillPath()
        g.addPath(cool); g.setFillColor(mix(rgb(110, 120, 140, 0.6), rgb(170, 205, 255, 0.9), n).cgColor); g.fillPath()
    }

    static func season(_ date: Date, _ zone: TimeZone) -> (autumn: Bool, winter: Bool) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let m = cal.component(.month, from: date)
        return ([9, 10, 11].contains(m), [12, 1, 2, 3].contains(m))
    }

    // MARK: Beirut

    /// Mount Lebanon behind the city: hazy ridges, snow on the high ones in winter, cedars on the ridge.
    static func drawMountLebanon(from x0: CGFloat, to x1: CGFloat, n: CGFloat, date: Date) {
        guard x1 > x0 else { return }
        let w = x1 - x0
        let snowy: Bool = {
            var cal = Calendar(identifier: .gregorian); cal.timeZone = beirut.zone
            return [12, 1, 2, 3, 4].contains(cal.component(.month, from: date))
        }()
        // the far range, then the nearer one
        for (layer, (top, amp, tone)) in [(9.5 as CGFloat, 3.2 as CGFloat, 0), (13.0, 2.4, 1)].enumerated() {
            let ridge = NSBezierPath()
            ridge.move(to: NSPoint(x: x0, y: Row.base + 1))
            var pts: [CGPoint] = []
            let steps = max(8, Int(w / 9))
            for i in 0...steps {
                let u = CGFloat(i) / CGFloat(steps)
                let wave = sin(Double(u) * 9.0 + Double(layer) * 2) * 0.5 + sin(Double(u) * 23.0 + Double(layer)) * 0.3
                let y = top + amp * (0.5 + CGFloat(wave)) + 4 * pow(u, 3)            // it falls toward the sea
                pts.append(CGPoint(x: x0 + w * u, y: y))
            }
            for p in pts { ridge.line(to: p) }
            ridge.line(to: NSPoint(x: x1, y: Row.base + 1))
            ridge.close()
            let day = tone == 0 ? rgb(150, 160, 190) : rgb(118, 134, 160)
            let night = tone == 0 ? rgb(38, 34, 74) : rgb(30, 28, 60)
            mix(day, night, n).setFill()
            ridge.fill()
            if snowy && layer == 0 {
                // snow on the high parts of the far range
                NSGraphicsContext.saveGraphicsState()
                ridge.addClip()
                mix(rgb(250, 250, 255), rgb(150, 150, 190), n).setFill()
                for p in pts where p.y < top + amp * 0.75 { NSRect(x: p.x - 5, y: p.y - 1, width: 10, height: 2.6).fill() }
                NSGraphicsContext.restoreGraphicsState()
            }
            if layer == 1 {
                // cedars along the nearer ridge
                for k in 0..<max(2, Int(w / 70)) {
                    let i = min(pts.count - 1, 2 + k * max(1, pts.count / max(2, Int(w / 70))))
                    drawCedar(x: pts[i].x, ground: pts[i].y + 1.2, size: 0.42, n: n)
                }
            }
        }
    }

    static func drawBeirutPanorama(_ L: Layout, _ l: CityLight, minutes m: Double, date: Date) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let n = l.night
        let P = L.beirut
        // the seaside road, the promenade, the sea wall: the whole way from the ‹ to the coast
        let road = NSRect(x: backWidth, y: Row.base, width: L.coast - backWidth, height: Row.walk - 1 - Row.base)
        mix(rgb(84, 84, 92), rgb(26, 24, 38), n).setFill(); road.fill()
        NSColor.white.withAlphaComponent(0.35 - 0.15 * n).setFill()
        var dx = road.minX + 2
        while dx < road.maxX - 3 { NSRect(x: dx, y: 23.68, width: 2.2, height: 0.3).fill(); dx += 5.5 }
        mix(rgb(222, 208, 182), rgb(50, 44, 66), n).setFill()
        NSRect(x: backWidth, y: Row.walk - 1, width: L.coast - backWidth, height: 1).fill()            // the promenade
        mix(rgb(186, 170, 142), rgb(40, 34, 54), n).setFill()
        NSRect(x: backWidth, y: Row.walk, width: L.coast - backWidth + 2, height: Row.quay - Row.walk).fill()   // the wall

        // the city: blocks with balconies, a few old red-roofed houses, the mosque and the cathedral's bell tower
        let mz0 = P.mosque - 12, mz1 = P.mosque + 15
        var windows: [(CGRect, Int)] = []
        var x = P.city.lowerBound, k = 0
        var tops: [(CGFloat, CGFloat, CGFloat)] = []     // x, width, top (for the laundry)
        let tones = [rgb(242, 230, 204), rgb(228, 206, 172), rgb(236, 196, 170), rgb(220, 220, 210), rgb(244, 220, 180), rgb(210, 196, 178)]
        while x < L.coast - 13 {
            if x + 4 > mz0 && x < mz1 { x = mz1 + 0.6; continue }
            let old = noise(k, 7) < 0.14
            let w = min(old ? 6.5 : 4.6 + noise(k, 11) * 3.8, L.coast - 13 - x)
            guard w > 2.4 else { break }
            let h: CGFloat = old ? 5.6 : 7 + noise(k, 13) * 7.6 + (k % 5 == 3 ? 2.5 : 0)
            let top = Row.base - h
            mix(tones[k % tones.count], rgb(32, 26, 52), n).setFill()
            NSRect(x: x, y: top, width: w, height: h).fill()
            if old {
                // a Lebanese house: a red-tiled pyramid roof and a triple arch
                let roof = NSBezierPath()
                roof.move(to: NSPoint(x: x - 0.6, y: top)); roof.line(to: NSPoint(x: x + w / 2, y: top - 2.6)); roof.line(to: NSPoint(x: x + w + 0.6, y: top)); roof.close()
                mix(rgb(196, 72, 48), rgb(70, 30, 40), n).setFill(); roof.fill()
                for a in 0..<3 {
                    let ax = x + 0.9 + CGFloat(a) * (w - 1.8) / 3
                    windows.append((CGRect(x: ax + 0.2, y: top + 1.6, width: (w - 1.8) / 3 - 0.5, height: 1.8), k * 40 + a))
                }
            } else {
                // balconies: a pale slab under every floor, windows above each
                var fy = top + 1.3, row = 0
                let slab = mix(rgb(255, 252, 240), rgb(60, 52, 80), n)
                while fy < Row.base - 1.4 {
                    var wx = x + 0.7, c = 0
                    while wx < x + w - 1.0 {
                        windows.append((CGRect(x: wx, y: fy, width: 0.85, height: 1.0), k * 40 + row * 6 + c))
                        wx += 1.7; c += 1
                    }
                    slab.setFill()
                    NSRect(x: x - 0.3, y: fy + 1.15, width: w + 0.6, height: 0.42).fill()
                    fy += 2.3; row += 1
                }
                // on the roof: a water tank, a solar heater, an antenna
                mix(rgb(70, 70, 80), rgb(20, 18, 32), n).setFill()
                if noise(k, 17) < 0.55 { NSRect(x: x + w * 0.2, y: top - 1.1, width: 1.3, height: 1.1).fill() }
                if noise(k, 19) < 0.35 { NSRect(x: x + w * 0.62, y: top - 2.4, width: 0.25, height: 2.4).fill() }
                if noise(k, 23) < 0.3 {
                    mix(rgb(60, 90, 140), rgb(22, 24, 44), n).setFill()
                    let p = NSBezierPath(); p.move(to: NSPoint(x: x + w - 2.4, y: top)); p.line(to: NSPoint(x: x + w - 0.6, y: top - 1.2))
                    p.line(to: NSPoint(x: x + w - 0.3, y: top)); p.close(); p.fill()
                }
                tops.append((x, w, top))
            }
            x += w + 0.55
            k += 1
        }
        drawWindows(windows, minutes: m, light: l)
        // laundry on a few balconies
        for (i, b) in tops.enumerated() where noise(i, 29) < 0.4 && b.1 > 4 {
            let y = b.2 + 1.3 + 2.3 * CGFloat(Int(noise(i, 31) * 3)) + 0.9
            guard y < Row.base - 2 else { continue }
            NSColor.white.withAlphaComponent(0.5 - 0.25 * n).setFill()
            NSRect(x: b.0 + 0.4, y: y, width: b.1 - 0.8, height: 0.2).fill()
            let colors = [rgb(240, 80, 110), rgb(80, 170, 230), rgb(250, 220, 90), rgb(255, 255, 255), rgb(120, 200, 120)]
            var lx = b.0 + 0.7, j = 0
            while lx < b.0 + b.1 - 1 {
                mix(colors[(i + j) % colors.count], rgb(50, 40, 70), n).setFill()
                NSRect(x: lx, y: y + 0.2, width: 0.75, height: 0.9 + noise(i, j) * 0.4).fill()
                lx += 1.25; j += 1
            }
        }
        drawAlAmin(x: P.mosque, n: n)
        drawStGeorge(x: P.mosque + 12.5, n: n)

        // the corniche: palms and lamp posts along the promenade, the ka'ak cart, the lighthouse at the point
        // (not behind her clock and words, not in front of the mosque)
        var px = P.city.lowerBound + 2
        var i = 0
        while px < L.coast - 8 {
            if abs(px - P.cart) > 6 && (px < mz0 - 3 || px > mz1 + 2) {
                if i % 2 == 0 { drawPalm(x: px, ground: Row.walk - 1, n: n) } else { drawLamp(x: px, ground: Row.walk - 1, n: n) }
            }
            px += 11; i += 1
        }
        drawKaakCart(x: P.cart, n: n)
        drawManara(x: P.lighthouse, n: n)
        // Zaitunay Bay: yachts in front of downtown; Raouché in the sea
        for (j, yx) in [P.mosque - 22, P.mosque - 12, P.mosque + 4].enumerated() where yx > backWidth + 4 {
            drawYacht(x: yx, n: n, k: j)
        }
        drawPigeonRocks(x: P.rocks, n: n, t: 0, base: Row.quay + 0.9)
        _ = g
    }

    static func drawLamp(x: CGFloat, ground gy: CGFloat, n: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        mix(rgb(70, 70, 80), rgb(80, 70, 100), n).setFill()
        NSRect(x: x - 0.3, y: gy - 6.5, width: 0.6, height: 6.5).fill()
        NSRect(x: x - 0.3, y: gy - 6.5, width: 1.6, height: 0.5).fill()
        let head = CGPoint(x: x + 1.2, y: gy - 5.7)
        if n > 0.2 {
            g.drawRadialGradient(gradient([rgb(255, 214, 130, 0.5 * Double(n)), rgb(255, 214, 130, 0)]), startCenter: head,
                                 startRadius: 0, endCenter: head, endRadius: 3.4, options: [])
        }
        mix(rgb(250, 246, 230), rgb(255, 222, 140), n).setFill()
        NSBezierPath(ovalIn: NSRect(x: head.x - 0.65, y: head.y - 0.45, width: 1.3, height: 1.0)).fill()
    }

    /// The Mohammad al-Amin mosque: a great blue dome on its drum, small domes, four minarets.
    static func drawAlAmin(x c: CGFloat, n: CGFloat) {
        let stone = mix(rgb(222, 190, 150), rgb(40, 32, 56), n)
        let blue = mix(rgb(40, 104, 186), rgb(28, 36, 82), n)
        stone.setFill()
        NSRect(x: c - 7, y: Row.base - 6, width: 14, height: 6).fill()
        NSRect(x: c - 4.2, y: Row.base - 8.2, width: 8.4, height: 2.4).fill()               // the drum
        blue.setFill()
        NSBezierPath(ovalIn: NSRect(x: c - 4.4, y: Row.base - 12.6, width: 8.8, height: 8.8)).fill()
        stone.setFill(); NSRect(x: c - 4.4, y: Row.base - 8.2, width: 8.8, height: 1).fill()
        blue.setFill()
        for sx in [-5.6, 5.6] as [CGFloat] { NSBezierPath(ovalIn: NSRect(x: c + sx - 1.6, y: Row.base - 7.6, width: 3.2, height: 3.2)).fill() }
        for mx in [c - 9.6, c - 7.6, c + 7.6, c + 9.6] {
            stone.setFill()
            NSRect(x: mx - 0.45, y: Row.base - 15.5, width: 0.9, height: 15.5).fill()
            NSRect(x: mx - 0.8, y: Row.base - 11.5, width: 1.6, height: 0.5).fill()
            let cone = NSBezierPath()
            cone.move(to: NSPoint(x: mx - 0.55, y: Row.base - 15.5)); cone.line(to: NSPoint(x: mx, y: Row.base - 17.6)); cone.line(to: NSPoint(x: mx + 0.55, y: Row.base - 15.5)); cone.close()
            blue.setFill(); cone.fill()
        }
        mix(rgb(250, 212, 90), rgb(240, 200, 110), n).setFill()
        NSRect(x: c - 0.3, y: Row.base - 14.2, width: 0.6, height: 1.6).fill()            // the crescent's finial
        // arched windows along the base
        mix(rgb(120, 80, 60), rgb(255, 210, 120), n * 0.8).setFill()
        for a in 0..<4 { NSRect(x: c - 5.2 + CGFloat(a) * 3, y: Row.base - 4, width: 1.2, height: 2.4).fill() }
    }

    /// St. George's Maronite cathedral: the bell tower beside the mosque, belfry and pyramid roof, a cross.
    static func drawStGeorge(x c: CGFloat, n: CGFloat) {
        let stone = mix(rgb(232, 214, 180), rgb(44, 36, 62), n)
        stone.setFill()
        NSRect(x: c - 4, y: Row.base - 5.5, width: 6.5, height: 5.5).fill()               // the church
        NSRect(x: c + 0.8, y: Row.base - 15, width: 3, height: 15).fill()                 // the tower
        let roof = NSBezierPath()
        roof.move(to: NSPoint(x: c + 0.5, y: Row.base - 15)); roof.line(to: NSPoint(x: c + 2.3, y: Row.base - 18.2)); roof.line(to: NSPoint(x: c + 4.1, y: Row.base - 15)); roof.close()
        mix(rgb(160, 110, 80), rgb(60, 40, 60), n).setFill(); roof.fill()
        mix(rgb(70, 50, 50), rgb(255, 214, 130), n * 0.9).setFill()
        NSRect(x: c + 1.6, y: Row.base - 13.6, width: 1.4, height: 2.2).fill()             // the belfry
        NSColor.white.withAlphaComponent(0.85).setFill()
        NSRect(x: c + 2.15, y: Row.base - 20, width: 0.3, height: 1.8).fill()
        NSRect(x: c + 1.6, y: Row.base - 19.5, width: 1.4, height: 0.3).fill()
    }

    /// The new Manara: a black-and-white tower at the point, its lantern lit at night (the beam sweeps in the moving layer).
    static func drawManara(x c: CGFloat, n: CGFloat) {
        let h: CGFloat = 16, top = Row.base - h
        let path = NSBezierPath()
        path.move(to: NSPoint(x: c - 1.6, y: Row.base)); path.line(to: NSPoint(x: c - 1.1, y: top)); path.line(to: NSPoint(x: c + 1.1, y: top)); path.line(to: NSPoint(x: c + 1.6, y: Row.base)); path.close()
        mix(rgb(245, 245, 245), rgb(150, 150, 170), n).setFill(); path.fill()
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        mix(rgb(30, 30, 36), rgb(16, 14, 26), n).setFill()
        var y = top + 1.5
        while y < Row.base { NSRect(x: c - 2, y: y, width: 4, height: 1.6).fill(); y += 3.2 }
        NSGraphicsContext.restoreGraphicsState()
        mix(rgb(40, 40, 48), rgb(20, 18, 30), n).setFill()
        NSRect(x: c - 1.4, y: top - 0.6, width: 2.8, height: 0.6).fill()
        mix(rgb(200, 230, 255), rgb(255, 240, 180), n).setFill()
        NSRect(x: c - 0.8, y: top - 2.2, width: 1.6, height: 1.6).fill()                  // the lantern
        mix(rgb(40, 40, 48), rgb(20, 18, 30), n).setFill()
        let cap = NSBezierPath(); cap.move(to: NSPoint(x: c - 1.1, y: top - 2.2)); cap.line(to: NSPoint(x: c, y: top - 3.2)); cap.line(to: NSPoint(x: c + 1.1, y: top - 2.2)); cap.close(); cap.fill()
    }

    static func manaraLantern(_ L: Layout) -> CGPoint { CGPoint(x: L.beirut.lighthouse, y: Row.base - 17.4) }

    /// The ka'ak cart: a red-and-white canopy, the rings stacked on a pole, a wheel, the seller beside it.
    static func drawKaakCart(x c: CGFloat, n: CGFloat) {
        let gy = Row.walk - 1
        mix(rgb(150, 90, 50), rgb(46, 34, 44), n).setFill()
        NSRect(x: c - 2.4, y: gy - 3.2, width: 4.8, height: 2.0).fill()
        mix(rgb(40, 40, 40), rgb(16, 14, 22), n).setFill()
        NSBezierPath(ovalIn: NSRect(x: c - 0.9, y: gy - 1.6, width: 1.6, height: 1.6)).fill()
        NSRect(x: c - 2.2, y: gy - 6.6, width: 0.3, height: 3.4).fill()
        NSRect(x: c + 1.9, y: gy - 6.6, width: 0.3, height: 3.4).fill()
        for s in 0..<4 {
            (s % 2 == 0 ? mix(rgb(220, 40, 50), rgb(90, 30, 46), n) : mix(rgb(250, 250, 250), rgb(110, 100, 120), n)).setFill()
            NSRect(x: c - 2.8 + CGFloat(s) * 1.4, y: gy - 7.3, width: 1.4, height: 0.8).fill()
        }
        // the sesame rings
        mix(rgb(214, 150, 70), rgb(120, 80, 50), n).setStroke()
        for r in 0..<3 {
            let ring = NSBezierPath(ovalIn: NSRect(x: c - 1.6 + CGFloat(r) * 1.3, y: gy - 5.0, width: 1.2, height: 1.2))
            ring.lineWidth = 0.45; ring.stroke()
        }
        drawPerson(x: c + 3.6, feet: gy, phase: 0, moving: false, shirt: rgb(90, 140, 200), n: n, tuque: nil)
    }

    static func drawYacht(x c: CGFloat, n: CGFloat, k: Int) {
        let y = Row.quay + 1.2 + CGFloat(k % 2) * 1.1
        let hull = NSBezierPath()
        hull.move(to: NSPoint(x: c - 3.2, y: y)); hull.line(to: NSPoint(x: c + 3.4, y: y)); hull.line(to: NSPoint(x: c + 2.4, y: y + 1.3)); hull.line(to: NSPoint(x: c - 2.6, y: y + 1.3)); hull.close()
        mix(rgb(250, 250, 250), rgb(120, 120, 150), n).setFill(); hull.fill()
        mix(rgb(200, 210, 230), rgb(70, 70, 100), n).setFill()
        NSRect(x: c - 1.4, y: y - 0.9, width: 2.6, height: 0.9).fill()
        mix(rgb(230, 230, 236), rgb(110, 110, 140), n).setFill()
        NSRect(x: c - 0.15, y: y - 6, width: 0.3, height: 6).fill()
    }

    /// One walker: a head, a body in `shirt`, legs that swing while `moving`; a tuque in winter.
    static func drawPerson(x: CGFloat, feet: CGFloat, phase: Double, moving: Bool, shirt: NSColor, n: CGFloat, tuque: NSColor?) {
        let skin = mix(rgb(222, 170, 130), rgb(70, 54, 64), n)
        let swing = moving ? CGFloat(sin(phase)) * 0.55 : 0
        mix(rgb(50, 50, 70), rgb(20, 18, 34), n).setFill()
        NSRect(x: x - 0.45 + swing * 0.5, y: feet - 1.2, width: 0.4, height: 1.2).fill()
        NSRect(x: x + 0.05 - swing * 0.5, y: feet - 1.2, width: 0.4, height: 1.2).fill()
        mix(shirt, rgb(40, 34, 60), n * 0.75).setFill()
        NSRect(x: x - 0.55, y: feet - 2.6, width: 1.1, height: 1.5).fill()
        skin.setFill()
        NSBezierPath(ovalIn: NSRect(x: x - 0.5, y: feet - 3.55, width: 1.0, height: 1.0)).fill()
        if let tq = tuque {
            mix(tq, rgb(50, 30, 60), n * 0.6).setFill()
            NSRect(x: x - 0.55, y: feet - 3.75, width: 1.1, height: 0.55).fill()
            NSBezierPath(ovalIn: NSRect(x: x - 0.25, y: feet - 4.15, width: 0.5, height: 0.5)).fill()
        }
    }

    // MARK: Montreal

    static func drawMontrealPanorama(_ L: Layout, _ l: CityLight, minutes m: Double, date: Date) {
        let n = l.night
        let P = L.montreal
        let (autumn, winter) = season(date, montreal.zone)
        // Mount Royal behind downtown, its cross on top
        let d = P.downtown
        drawMountRoyal(from: d.lowerBound + (d.upperBound - d.lowerBound) * 0.3, to: min(L.width + 10, P.stadium + 60), n: n, date: date, t: nil,
                       gy: Row.base, height: 13)
        // the river's island and the Biosphère, then the bridge over them
        drawBiosphere(x: P.biosphere, n: n)
        drawJacquesCartier(L, n: n)
        // the waterfront road, the promenade, the quay
        let road = NSRect(x: L.shore, y: Row.base, width: L.width - L.shore, height: Row.walk - 1 - Row.base)
        mix(rgb(80, 82, 92), rgb(24, 24, 40), n).setFill(); road.fill()
        NSColor.white.withAlphaComponent(0.33 - 0.15 * n).setFill()
        var dx = road.minX + 3
        while dx < road.maxX - 3 { NSRect(x: dx, y: 23.68, width: 2.2, height: 0.3).fill(); dx += 5.5 }
        (winter ? mix(rgb(244, 246, 252), rgb(120, 124, 160), n) : mix(rgb(200, 196, 186), rgb(44, 42, 62), n)).setFill()
        NSRect(x: L.shore, y: Row.walk - 1, width: L.width - L.shore, height: 1).fill()
        mix(rgb(150, 150, 150), rgb(36, 36, 54), n).setFill()
        NSRect(x: L.shore - 2, y: Row.walk, width: L.width - L.shore + 2, height: Row.quay - Row.walk).fill()

        var windows: [(CGRect, Int)] = []
        if let h = P.habitat { drawHabitat67(x: h, n: n, windows: &windows) }
        if let c = P.clockTower { drawClockTower(x: c, n: n) }
        if let nd = P.notreDame { drawNotreDame(x: nd, n: n) }
        drawDowntownPanorama(P.downtown, n: n, windows: &windows)
        drawWindows(windows, minutes: m, light: l)
        drawOlympicStadium(x: P.stadium, n: n, t: nil, gy: Row.base)
        if winter {
            // snow on the roofs
            NSColor.white.withAlphaComponent(0.8 - 0.4 * n).setFill()
            NSRect(x: L.shore, y: Row.base - 0.5, width: L.width - L.shore, height: 0.5).fill()
        }
        // maples along the promenade
        var mx = L.shore + 5, i = 0
        while mx < L.blocks[1].minX - 3 {
            drawMaple(x: mx, n: n, autumn: autumn, winter: winter, k: i)
            mx += 13 + noise(i, 3) * 4; i += 1
        }
    }

    static func drawBiosphere(x c: CGFloat, n: CGFloat) {
        // Île Sainte-Hélène: a low green strip in the river
        mix(rgb(70, 120, 70), rgb(20, 30, 40), n).setFill()
        NSBezierPath(roundedRect: NSRect(x: c - 12, y: Row.base - 0.6, width: 24, height: 2.4), xRadius: 1.2, yRadius: 1.2).fill()
        let r: CGFloat = 4.6, cy = Row.base - 4.4
        let sphere = NSBezierPath(ovalIn: NSRect(x: c - r, y: cy - r, width: 2 * r, height: 2 * r))
        mix(rgb(190, 210, 230, 0.45), rgb(60, 70, 110, 0.5), n).setFill(); sphere.fill()
        NSGraphicsContext.saveGraphicsState()
        sphere.addClip()
        let grid = NSBezierPath()
        for k in -3...3 {
            let y = cy + CGFloat(k) * r / 3.5
            grid.move(to: NSPoint(x: c - r, y: y)); grid.line(to: NSPoint(x: c + r, y: y))
            let x = c + CGFloat(k) * r / 3.5
            grid.move(to: NSPoint(x: x, y: cy - r)); grid.curve(to: NSPoint(x: x, y: cy + r), controlPoint1: NSPoint(x: x + CGFloat(k) * 0.7, y: cy - r / 2), controlPoint2: NSPoint(x: x + CGFloat(k) * 0.7, y: cy + r / 2))
        }
        grid.lineWidth = 0.3
        mix(rgb(240, 245, 255), rgb(140, 150, 190), n).setStroke(); grid.stroke()
        NSGraphicsContext.restoreGraphicsState()
        sphere.lineWidth = 0.5; sphere.stroke()
    }

    /// The Jacques Cartier bridge: a green steel truss over the river, coming down onto the island. Its lights are drawn
    /// with the moving layer (they change colour at night).
    static func bridgeGeometry(_ L: Layout) -> (x0: CGFloat, x1: CGFloat, deck: CGFloat, top: (CGFloat) -> CGFloat) {
        let x0 = L.bridgeStart, x1 = L.shore + 8, deck: CGFloat = 16.4
        let span = x1 - 10 - x0
        return (x0, x1, deck, { x in
            let u = max(0, min(1, (x - x0) / span))
            return deck - 2 - 4.6 * CGFloat(sin(Double.pi * Double(u)))
        })
    }

    static func drawJacquesCartier(_ L: Layout, n: CGFloat) {
        let B = bridgeGeometry(L)
        let steel = mix(rgb(70, 136, 104), rgb(34, 56, 60), n)
        let end = B.x1 - 10
        // piers into the river
        mix(rgb(150, 140, 130), rgb(36, 34, 50), n).setFill()
        for px in [B.x0 + 1, B.x0 + (end - B.x0) * 0.33, B.x0 + (end - B.x0) * 0.66, end] {
            NSRect(x: px - 0.6, y: B.deck, width: 1.2, height: Row.quay - B.deck + 1).fill()
        }
        // the truss over the main span
        let truss = NSBezierPath()
        var x = B.x0
        truss.move(to: NSPoint(x: B.x0, y: B.deck))
        while x <= end { truss.line(to: NSPoint(x: x, y: B.top(x))); x += 1 }
        x = B.x0
        var up = true
        while x < end {
            truss.move(to: NSPoint(x: x, y: B.deck)); truss.line(to: NSPoint(x: x + 1.6, y: B.top(x + 1.6)))
            truss.move(to: NSPoint(x: x + 1.6, y: B.top(x + 1.6))); truss.line(to: NSPoint(x: x + 3.2, y: B.deck))
            x += 3.2; up.toggle()
        }
        truss.lineWidth = 0.45
        steel.setStroke(); truss.stroke()
        // the deck, then the ramp down onto the island
        steel.setFill()
        NSRect(x: B.x0 - 2, y: B.deck, width: end - B.x0 + 2, height: 0.9).fill()
        let ramp = NSBezierPath()
        ramp.move(to: NSPoint(x: end, y: B.deck)); ramp.line(to: NSPoint(x: B.x1 + 4, y: Row.base - 0.4))
        ramp.line(to: NSPoint(x: B.x1 + 4, y: Row.base + 0.5)); ramp.line(to: NSPoint(x: end, y: B.deck + 0.9)); ramp.close()
        ramp.fill()
    }

    static func drawHabitat67(x x0: CGFloat, n: CGFloat, windows: inout [(CGRect, Int)]) {
        let concrete = mix(rgb(214, 206, 192), rgb(54, 50, 70), n)
        let edge = mix(rgb(160, 150, 140), rgb(30, 28, 44), n)
        let boxes: [(CGFloat, CGFloat)] = [(0, 0), (3.2, 0), (6.4, 0), (9.6, 0), (12.8, 0), (1.6, 1), (5.6, 1), (8.8, 1), (12, 1),
                                           (3.2, 2), (7.2, 2), (10.4, 2), (5.6, 3), (8.8, 3), (7.2, 4)]
        for (i, b) in boxes.enumerated() {
            let r = NSRect(x: x0 + b.0, y: Row.base - 2.3 * (b.1 + 1), width: 3.1, height: 2.2)
            concrete.setFill(); r.fill()
            edge.setFill(); NSRect(x: r.minX, y: r.maxY - 0.3, width: r.width, height: 0.3).fill()
            windows.append((CGRect(x: r.minX + 0.5, y: r.minY + 0.6, width: 2.0, height: 0.8), 9000 + i))
        }
    }

    static func drawClockTower(x c: CGFloat, n: CGFloat) {
        let stone = mix(rgb(222, 210, 190), rgb(50, 46, 66), n)
        stone.setFill()
        NSRect(x: c - 1.2, y: Row.base - 12, width: 2.4, height: 12).fill()
        NSRect(x: c - 1.7, y: Row.base - 2.5, width: 3.4, height: 2.5).fill()
        let dome = NSBezierPath(); dome.move(to: NSPoint(x: c - 1.2, y: Row.base - 12)); dome.line(to: NSPoint(x: c, y: Row.base - 14.4)); dome.line(to: NSPoint(x: c + 1.2, y: Row.base - 12)); dome.close()
        mix(rgb(90, 140, 120), rgb(40, 60, 70), n).setFill(); dome.fill()
        mix(rgb(250, 250, 240), rgb(255, 236, 170), n).setFill()
        NSBezierPath(ovalIn: NSRect(x: c - 0.8, y: Row.base - 10.6, width: 1.6, height: 1.6)).fill()      // the clock
    }

    static func drawNotreDame(x c: CGFloat, n: CGFloat) {
        let stone = mix(rgb(176, 170, 164), rgb(44, 42, 62), n)
        stone.setFill()
        NSRect(x: c - 3.4, y: Row.base - 8, width: 6.8, height: 8).fill()
        for tx in [c - 3.4, c + 1.4] {
            NSRect(x: tx, y: Row.base - 13, width: 2.0, height: 13).fill()
            let spire = NSBezierPath(); spire.move(to: NSPoint(x: tx, y: Row.base - 13)); spire.line(to: NSPoint(x: tx + 1, y: Row.base - 15.2)); spire.line(to: NSPoint(x: tx + 2, y: Row.base - 13)); spire.close()
            spire.fill()
        }
        mix(rgb(90, 80, 90), rgb(255, 214, 140), n * 0.7).setFill()
        NSRect(x: c - 0.7, y: Row.base - 6, width: 1.4, height: 2.4).fill()                  // the rose window's glow
        NSRect(x: c - 0.9, y: Row.base - 2.6, width: 1.8, height: 2.6).fill()
    }

    /// Downtown: glass towers, Place Ville Marie (the beacon sweeps with the moving layer), 1000 de La Gauchetière's
    /// copper pyramid, 1250 René-Lévesque's notched crown, plain blocks around them; windows lit one by one.
    static func downtownPlan(_ d: ClosedRange<CGFloat>) -> [(x: CGFloat, w: CGFloat, h: CGFloat, kind: Int)] {
        let icons: [(CGFloat, CGFloat, Int)] = [(4.4, 10, 0), (6.6, 14.2, 1), (3.8, 8.5, 0), (5.0, 16.4, 2), (4.8, 14.6, 3),
                                                (4.2, 11, 0), (5.4, 12.6, 0), (3.6, 7.5, 0)]
        let room = d.upperBound - d.lowerBound
        let iconsW = icons.reduce(0) { $0 + $1.0 + 0.7 }
        var list: [(CGFloat, CGFloat, Int)] = iconsW > room ? icons.filter { $0.2 != 0 } : icons
        if iconsW <= room {
            var left: [(CGFloat, CGFloat, Int)] = [], right: [(CGFloat, CGFloat, Int)] = []
            var spare = room - iconsW, k = 0
            while spare > 5 {
                let f = (3.4 + noise(k, 61) * 3, 5.5 + noise(k, 67) * 6.5, 0)
                if k % 2 == 0 { left.append(f) } else { right.append(f) }
                spare -= f.0 + 0.7; k += 1
            }
            list = left + list + right
        }
        var out: [(CGFloat, CGFloat, CGFloat, Int)] = []
        var x = d.lowerBound
        for t in list where x + t.0 <= d.upperBound + 1 { out.append((x, t.0, t.1, t.2)); x += t.0 + 0.7 }
        return out.map { (x: $0.0, w: $0.1, h: $0.2, kind: $0.3) }
    }

    static func pvmBeacon(_ L: Layout) -> CGPoint? {
        guard let p = downtownPlan(L.montreal.downtown).first(where: { $0.kind == 1 }) else { return nil }
        return CGPoint(x: p.x + p.w / 2, y: Row.base - p.h - 0.7)
    }

    static func drawDowntownPanorama(_ d: ClosedRange<CGFloat>, n: CGFloat, windows: inout [(CGRect, Int)]) {
        let glass = [rgb(150, 170, 200), rgb(128, 146, 176), rgb(172, 186, 208), rgb(108, 122, 150)]
        let night = rgb(24, 28, 50)
        for (k, t) in downtownPlan(d).enumerated() {
            let col = mix(glass[k % glass.count], night, n)
            col.setFill()
            let top = Row.base - t.h
            NSRect(x: t.x, y: top, width: t.w, height: t.h).fill()
            switch t.kind {
            case 2:
                let p = NSBezierPath()
                p.move(to: NSPoint(x: t.x, y: top)); p.line(to: NSPoint(x: t.x + t.w / 2, y: top - 3.6)); p.line(to: NSPoint(x: t.x + t.w, y: top)); p.close()
                mix(rgb(96, 168, 150), rgb(40, 70, 72), n).setFill(); p.fill()
            case 3:
                NSRect(x: t.x + t.w * 0.3, y: top - 1.6, width: t.w * 0.4, height: 1.6).fill()
            case 1:
                // the cross-shaped tower: its wings, lighter at the edges
                mix(rgb(190, 200, 214), rgb(40, 44, 70), n).setFill()
                NSRect(x: t.x, y: top, width: 0.6, height: t.h).fill()
                NSRect(x: t.x + t.w - 0.6, y: top, width: 0.6, height: t.h).fill()
            default: break
            }
            var wy = top + 1.4, row = 0
            while wy < Row.base - 1 {
                var wx = t.x + 0.8, c = 0
                while wx < t.x + t.w - 0.9 {
                    windows.append((CGRect(x: wx, y: wy, width: 0.85, height: 0.75), 5000 + k * 97 + row * 7 + c))
                    wx += 1.6; c += 1
                }
                wy += 1.9; row += 1
            }
        }
    }

    static func drawMaple(x: CGFloat, n: CGFloat, autumn: Bool, winter: Bool, k: Int) {
        let gy = Row.walk - 1
        mix(rgb(100, 70, 50), rgb(36, 28, 40), n).setFill()
        NSRect(x: x - 0.35, y: gy - 3, width: 0.7, height: 3).fill()
        let c = CGPoint(x: x, y: gy - 4.6)
        if winter {
            // bare branches, snow on them
            let br = NSBezierPath()
            for (dx, dy) in [(-2.2, -2.2), (2.0, -2.4), (-0.4, -3.2), (1.2, -1.2), (-1.4, -0.8)] as [(CGFloat, CGFloat)] {
                br.move(to: NSPoint(x: x, y: gy - 2.6)); br.line(to: NSPoint(x: x + dx, y: gy - 2.6 + dy))
            }
            br.lineWidth = 0.4
            mix(rgb(100, 70, 50), rgb(46, 36, 50), n).setStroke(); br.stroke()
            NSColor.white.withAlphaComponent(0.85 - 0.4 * n).setFill()
            NSRect(x: x - 2.2, y: gy - 4.9, width: 4.4, height: 0.4).fill()
            return
        }
        let colors = autumn ? [rgb(214, 54, 36), rgb(236, 120, 30), rgb(246, 180, 40), rgb(180, 40, 40)] : [rgb(60, 140, 70), rgb(80, 160, 80)]
        mix(colors[k % colors.count], rgb(28, 30, 48), n).setFill()
        NSBezierPath(ovalIn: NSRect(x: c.x - 2.4, y: c.y - 2.1, width: 4.8, height: 4.2)).fill()
        mix(colors[(k + 1) % colors.count], rgb(34, 34, 52), n).setFill()
        NSBezierPath(ovalIn: NSRect(x: c.x - 1.0, y: c.y - 2.4, width: 2.6, height: 2.4)).fill()
    }

    // MARK: The layers

    /// The picture in five layers, bottom to top: the sky; the stars (they twinkle); everything that changes only with
    /// the minute (suns and moons, the mountains, the sea, both cities with their windows); what moves every frame (cars,
    /// walkers, boats, birds, the wheel, the beams, the bridge's lights, rain or snow, the plane); and the words. The view
    /// keeps the sky, the minute's still layer and the words as images, so a frame draws only small sprites.
    enum Layer { case sky, stars, still, moving, words }

    /// A key for the still and the words layers: they are redrawn only when this changes.
    static func stillKey(_ s: TwoCitiesState, width w: CGFloat) -> String {
        let minute = Int(s.date.timeIntervalSince1970 / 60)
        let wx = s.weather.map { $0.map { "\($0.celsius),\($0.code)" } ?? "-" }.joined(separator: "/")
        return "\(Int(w * 10))|\(minute)|\(s.details)|\(wx)"
    }

    /// The whole Two Cities bar, or some of its layers.
    static func drawTwoCities(_ s: TwoCitiesState, in b: NSRect, layers: Set<Layer> = [.sky, .stars, .still, .moving, .words]) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let L = Layout(width: b.width)
        let lights = [beirut, montreal].map { CityLight.of($0, at: s.date) }
        g.saveGState()
        g.translateBy(x: b.minX, y: b.minY)
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: b.width, height: height)).addClip()
        if layers.contains(.sky) {
            drawSky(lights[0], lights[1], in: NSRect(x: 0, y: 0, width: b.width, height: height), blendFrom: L.coast + 20, to: L.shore - 20)
        }
        if layers.contains(.stars) {
            drawStars(in: NSRect(x: 0, y: 0, width: b.width, height: Row.base),
                      dark: { x in x < L.mid ? lights[0].dark : lights[1].dark }, t: s.t, seed: 3)
        }
        if layers.contains(.still) { drawStill(s, L, lights) }
        if layers.contains(.moving) { drawMoving(s, L, lights) }
        if layers.contains(.words) { drawWords(s, L, lights) }
        g.restoreGState()
    }

    private static func drawStill(_ s: TwoCitiesState, _ L: Layout, _ lights: [CityLight]) {
        let B = lights[0], M = lights[1]
        // each sun or moon on its own arc, over its city (never behind the words)
        // (clear of the words at the ends and of the distance over the open water)
        drawOrb(B, at: orb(B, from: L.blocks[0].maxX + 8, to: L.coast - 2, top: 5), scale: 1.1)
        drawOrb(M, at: orb(M, from: L.shore + 2, to: L.blocks[1].minX - 8, top: 5), scale: 1.1)
        drawMountLebanon(from: backWidth, to: L.coast + 34, n: B.night, date: s.date)
        // the sea: the open water between them up to its horizon, the front water along the bottom
        if let g = NSGraphicsContext.current?.cgContext {
            g.saveGState()
            g.clip(to: [NSRect(x: L.coast - 2, y: Row.horizon, width: L.shore - L.coast + 4, height: height - Row.horizon),
                        NSRect(x: 0, y: Row.quay, width: L.width, height: height - Row.quay)])
            g.drawLinearGradient(gradient([water(B.night), water(M.night)]), start: CGPoint(x: L.coast, y: 0), end: CGPoint(x: L.shore, y: 0),
                                 options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            NSColor.white.withAlphaComponent(0.18).setFill()
            NSRect(x: L.coast, y: Row.horizon, width: L.shore - L.coast, height: 0.45).fill()
            g.restoreGState()
        }
        let mB = SkyMath.localMinutes(s.date, zone: beirut.zone), mM = SkyMath.localMinutes(s.date, zone: montreal.zone)
        drawBeirutPanorama(L, B, minutes: mB, date: s.date)
        drawMontrealPanorama(L, M, minutes: mM, date: s.date)
        // the plane's dashed route over the open water
        let route = NSBezierPath()
        for k in 0...24 {
            let p = L.routePoint(CGFloat(k) / 24)
            if k == 0 { route.move(to: p) } else { route.line(to: p) }
        }
        route.setLineDash([1.4, 2.6], count: 2, phase: 0)
        route.lineWidth = 0.6
        NSColor.white.withAlphaComponent(0.28).setStroke()
        route.stroke()
    }

    /// Small things on the move: everything here is a pure function of the seconds `s.t` (and the minute's light).
    private static func drawMoving(_ s: TwoCitiesState, _ L: Layout, _ lights: [CityLight]) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let t = s.t, B = lights[0], M = lights[1]
        let (_, winter) = season(s.date, montreal.zone)
        func loop(_ x0: CGFloat, _ x1: CGFloat, _ start: CGFloat, _ v: CGFloat) -> CGFloat {
            let span = x1 - x0
            var x = (start + v * CGFloat(t)).truncatingRemainder(dividingBy: span)
            if x < 0 { x += span }
            return x0 + x
        }
        // waves on the open water and the front water
        g.saveGState()
        g.clip(to: [NSRect(x: L.coast, y: Row.horizon, width: L.shore - L.coast, height: height - Row.horizon),
                    NSRect(x: 0, y: Row.quay, width: L.width, height: height - Row.quay)])
        drawWater(from: 0, to: L.width, left: B, right: M, blendFrom: L.coast, to: L.shore, t: t, body: false)
        g.restoreGState()

        // the Manara's beam and Place Ville Marie's beacon, sweeping at night
        if B.night > 0.3 { drawBeam(from: manaraLantern(L), angle: t * 0.9, length: 40, alpha: 0.2 * B.night) }
        if M.night > 0.3, let p = pvmBeacon(L) { drawBeam(from: p, angle: t * 1.3 + 1, length: 30, alpha: 0.14 * M.night) }
        // the bridge's lights, changing colour at night
        if M.night > 0.3 {
            let br = bridgeGeometry(L)
            var x = br.x0 + 1, k = 0
            while x < br.x1 - 10 {
                let hue = (CGFloat(t) * 0.025 + CGFloat(k) * 0.012).truncatingRemainder(dividingBy: 1)
                NSColor(hue: hue, saturation: 0.75, brightness: 1, alpha: 0.9 * M.night).setFill()
                NSRect(x: x - 0.35, y: br.top(x) - 0.35, width: 0.7, height: 0.7).fill()
                if k % 2 == 0 { NSRect(x: x - 0.3, y: br.deck - 0.3, width: 0.6, height: 0.6).fill() }
                x += 2.4; k += 1
            }
        }
        // the Grande Roue turning at the Old Port
        drawWheel(at: CGPoint(x: L.montreal.wheel, y: Row.base - 7.4), radius: 6.2, angle: CGFloat(t) * 0.12, n: M.night)

        // boats: Beirut's fishermen bobbing on the open water, now and then a boat on the St. Lawrence
        let open = L.shore - L.coast
        for k in 0..<3 {
            let bx = L.coast + 46 + CGFloat(k) * (open - 90) / 2 + 3 * CGFloat(sin(t * 0.13 + Double(k)))
            guard bx < L.bridgeStart - 6 else { continue }
            let mixN = k == 0 ? B.night : (B.night + M.night) / 2
            drawFishingBoat(at: CGPoint(x: bx, y: 24.4 + CGFloat(k % 2) * 2.2 + 0.4 * CGFloat(sin(t * 1.4 + Double(k) * 2))),
                            tilt: 0.08 * CGFloat(sin(t * 1.1 + Double(k))), n: mixN)
        }
        let cycle = t.truncatingRemainder(dividingBy: 50)
        if cycle < 30 {
            let u = CGFloat(cycle / 30)
            drawRiverBoat(at: CGPoint(x: L.shore - 4 - (L.shore - 4 - L.mid - 6) * u, y: 28.4), n: M.night)
        }
        // birds by day: gulls over Beirut's sea, a few over the river
        if B.dayness > 0.3 {
            for k in 0..<4 {
                let a = t * 0.25 + Double(k) * 1.7
                let c = CGPoint(x: L.coast + 10 + CGFloat(k) * 12 + 9 * CGFloat(cos(a)), y: 6.5 + CGFloat(k % 2) * 3 + 2 * CGFloat(sin(a * 1.3)))
                drawBird(at: c, flap: CGFloat(sin(t * 7 + Double(k))), color: NSColor.white.withAlphaComponent(0.9 * CGFloat(B.dayness)))
            }
        }
        if M.dayness > 0.3 {
            for k in 0..<3 {
                let x = loop(L.shore, L.width - 20, CGFloat(k) * 70, 5)
                drawBird(at: CGPoint(x: x, y: 5 + CGFloat(k) * 2.4), flap: CGFloat(sin(t * 6 + Double(k))), color: rgb(40, 40, 60, 0.75 * M.dayness))
            }
        }

        // traffic on both seaside roads, headlights at night; a scooter in Beirut
        let palette = [rgb(230, 60, 60), rgb(250, 250, 250), rgb(60, 110, 200), rgb(250, 200, 60), rgb(40, 40, 46), rgb(120, 200, 180)]
        for (city, x0, x1) in [(0, backWidth, L.coast), (1, L.shore, L.width)] {
            let l = lights[city]
            let count = max(2, Int((x1 - x0) / 40))
            for k in 0..<count {
                let near = k % 2 == 0
                let v: CGFloat = (near ? 1 : -1) * (7 + noise(k, city * 13 + 1) * 5)
                let x = loop(x0 - 6, x1 + 6, noise(k, city * 13 + 2) * (x1 - x0), v)
                drawCar(x: x, lane: near ? Row.nearLane : Row.farLane, dir: near ? 1 : -1, color: palette[(k + city) % palette.count], n: l.night)
            }
        }
        drawScooter(x: loop(backWidth - 6, L.coast + 6, 40, 10), n: B.night)

        // people out walking on both promenades (tuques in a Montreal winter)
        let shirts = [rgb(240, 100, 140), rgb(90, 160, 230), rgb(250, 220, 120), rgb(140, 220, 160), rgb(220, 120, 80), rgb(190, 150, 240)]
        for (city, x0, x1) in [(0, backWidth + 2, L.coast - 2), (1, L.shore + 2, L.width - 2)] {
            let l = lights[city]
            let count = max(3, Int((x1 - x0) / 34))
            for k in 0..<count {
                let v: CGFloat = (k % 2 == 0 ? 1 : -1) * (1.1 + noise(k, city * 7 + 3) * 1.4)
                let x = loop(x0, x1, noise(k, city * 7 + 4) * (x1 - x0), v)
                let tq: NSColor? = city == 1 && winter ? [rgb(220, 40, 60), rgb(40, 120, 220), rgb(250, 200, 40)][k % 3] : nil
                drawPerson(x: x, feet: Row.walk - 0.1, phase: t * 5 + Double(k), moving: true, shirt: shirts[(k + city * 2) % shirts.count],
                           n: l.night, tuque: tq)
            }
        }

        // rain or snow where the weather says so
        for city in 0..<2 {
            guard let w = s.weather[city] else { continue }
            let x0: CGFloat = city == 0 ? backWidth : L.mid, x1: CGFloat = city == 0 ? L.mid : L.width
            drawPrecipitation(code: w.code, from: x0, to: x1, t: t, seed: city)
        }

        // the plane over the open water, with a short trail
        var trail: [CGPoint] = [], alpha: [CGFloat] = []
        for k in 0..<14 {
            trail.append(L.routePoint(planeS(t - Double(k) * 0.09)))
            alpha.append(0.8 * (1 - CGFloat(k) / 14))
        }
        drawContrail(trail, alpha: alpha, width: 0.8)
        let p = L.routePoint(planeS(t)), q = L.routePoint(planeS(t + 0.25))
        let heading = hypot(q.x - p.x, q.y - p.y) < 0.01 ? (sin(Double.pi * t / crossing) >= 0 ? 0 : .pi) : atan2(q.y - p.y, q.x - p.x)
        drawPlane(at: p, heading: heading, scale: 1.2)
    }

    private static func drawWords(_ s: TwoCitiesState, _ L: Layout, _ lights: [CityLight]) {
        // how far apart: small, at the top over the open water
        let small = NSFont.systemFont(ofSize: 8, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [.font: small, .foregroundColor: NSColor.white.withAlphaComponent(0.9)]
        var label = NSAttributedString(string: "\(TwoCities.apartLabel(at: s.date))  ·  \(TwoCities.distanceLabel)", attributes: attrs)
        if label.size().width > L.shore - L.coast - 10 {
            let h = TwoCities.apartLabel(at: s.date).replacingOccurrences(of: " apart", with: "")
            label = NSAttributedString(string: "\(h) · \(TwoCities.distanceLabel)", attributes: attrs)
        }
        let lw = label.size().width
        drawText(label, at: CGPoint(x: ((L.coast + L.shore) / 2 - lw / 2).rounded(), y: 1.2))
        // the clocks and the words, at the two ends
        let localDays = [beirut, montreal].map { TwoCities.day(s.date, in: $0.zone) }
        let differ = localDays[0] != localDays[1]
        for i in 0..<2 {
            let day = L.narrow ? String(localDays[i].prefix(3)) : localDays[i]
            drawBlock(city: i, in: L.blocks[i], clockSize: L.clockSize, date: s.date, light: lights[i],
                      day: differ ? day : nil, weather: s.weather[i], details: s.details[i])
        }
        GameMenuArt.drawBack(in: NSRect(x: 0, y: 0, width: backWidth, height: height))
    }

    // MARK: Sprites

    /// A soft beam from `c` sweeping round: seen from the side it swings left and right, longest when it points at us.
    static func drawBeam(from c: CGPoint, angle a: Double, length: CGFloat, alpha: CGFloat) {
        let dir: CGFloat = cos(a) >= 0 ? 1 : -1
        let len = length * CGFloat(abs(cos(a))) + 3
        let beam = NSBezierPath()
        beam.move(to: c)
        beam.line(to: NSPoint(x: c.x + dir * len, y: c.y - 1.6))
        beam.line(to: NSPoint(x: c.x + dir * len, y: c.y + 1.8))
        beam.close()
        NSColor(srgbRed: 1, green: 0.96, blue: 0.8, alpha: alpha * (0.5 + 0.5 * CGFloat(abs(sin(a))))).setFill()
        beam.fill()
    }

    static func drawWheel(at c: CGPoint, radius r: CGFloat, angle a: CGFloat, n: CGFloat) {
        let frame = mix(rgb(244, 244, 248), rgb(150, 150, 190), n)
        // the legs
        let legs = NSBezierPath()
        legs.move(to: NSPoint(x: c.x - 3.2, y: Row.base)); legs.line(to: c); legs.line(to: NSPoint(x: c.x + 3.2, y: Row.base))
        legs.lineWidth = 0.6
        frame.setStroke(); legs.stroke()
        let rim = NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        rim.lineWidth = 0.55
        frame.setStroke(); rim.stroke()
        let spokes = NSBezierPath()
        for k in 0..<10 {
            let ang = a + CGFloat(k) * .pi / 5
            spokes.move(to: c); spokes.line(to: NSPoint(x: c.x + r * cos(ang), y: c.y + r * sin(ang)))
        }
        spokes.lineWidth = 0.25
        frame.withAlphaComponent(0.8).setStroke(); spokes.stroke()
        // the gondolas: lit in colours at night
        for k in 0..<10 {
            let ang = a + CGFloat(k) * .pi / 5
            let p = CGPoint(x: c.x + r * cos(ang), y: c.y + r * sin(ang) + 0.6)
            (n > 0.3 ? NSColor(hue: CGFloat(k) / 10, saturation: 0.6, brightness: 1, alpha: 0.95) : mix(rgb(250, 250, 250), rgb(120, 120, 160), n)).setFill()
            NSRect(x: p.x - 0.55, y: p.y - 0.5, width: 1.1, height: 1.0).fill()
        }
    }

    static func drawFishingBoat(at c: CGPoint, tilt: CGFloat, n: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.translateBy(x: c.x, y: c.y)
        g.rotate(by: tilt)
        let hull = NSBezierPath()
        hull.move(to: NSPoint(x: -3.0, y: -0.4)); hull.line(to: NSPoint(x: 3.2, y: -0.8)); hull.line(to: NSPoint(x: 2.2, y: 0.9)); hull.line(to: NSPoint(x: -2.4, y: 0.9)); hull.close()
        mix(rgb(40, 110, 190), rgb(30, 40, 80), n).setFill(); hull.fill()
        mix(rgb(250, 250, 250), rgb(120, 120, 150), n).setFill()
        NSRect(x: -2.8, y: -0.5, width: 5.8, height: 0.4).fill()
        drawPerson(x: -0.6, feet: -0.3, phase: 0, moving: false, shirt: rgb(230, 150, 60), n: n, tuque: nil)
        // a fishing rod and its line
        let rod = NSBezierPath()
        rod.move(to: NSPoint(x: 0, y: -2)); rod.line(to: NSPoint(x: 4.4, y: -4.4)); rod.line(to: NSPoint(x: 4.8, y: 0.6))
        rod.lineWidth = 0.25
        mix(rgb(60, 40, 30), rgb(150, 150, 170), n).setStroke(); rod.stroke()
        g.restoreGState()
    }

    static func drawRiverBoat(at c: CGPoint, n: CGFloat) {
        mix(rgb(250, 250, 250), rgb(110, 110, 140), n).setFill()
        let hull = NSBezierPath()
        hull.move(to: NSPoint(x: c.x - 4.4, y: c.y - 0.6)); hull.line(to: NSPoint(x: c.x + 4, y: c.y - 0.6)); hull.line(to: NSPoint(x: c.x + 3, y: c.y + 0.9)); hull.line(to: NSPoint(x: c.x - 3.6, y: c.y + 0.9)); hull.close()
        hull.fill()
        mix(rgb(200, 40, 50), rgb(80, 30, 50), n).setFill()
        NSRect(x: c.x - 4.2, y: c.y - 0.3, width: 8, height: 0.35).fill()
        mix(rgb(230, 230, 236), rgb(90, 90, 120), n).setFill()
        NSRect(x: c.x - 2, y: c.y - 2, width: 4, height: 1.4).fill()
        if n > 0.3 { rgb(255, 220, 140, Double(n)).setFill(); NSRect(x: c.x - 1.6, y: c.y - 1.6, width: 3.2, height: 0.5).fill() }
    }

    static func drawBird(at c: CGPoint, flap: CGFloat, color: NSColor) {
        let p = NSBezierPath()
        let lift = 0.9 * flap
        p.move(to: NSPoint(x: c.x - 1.4, y: c.y - lift))
        p.curve(to: NSPoint(x: c.x, y: c.y), controlPoint1: NSPoint(x: c.x - 0.9, y: c.y - 0.9 - lift), controlPoint2: NSPoint(x: c.x - 0.3, y: c.y - 0.6))
        p.curve(to: NSPoint(x: c.x + 1.4, y: c.y - lift), controlPoint1: NSPoint(x: c.x + 0.3, y: c.y - 0.6), controlPoint2: NSPoint(x: c.x + 0.9, y: c.y - 0.9 - lift))
        p.lineWidth = 0.45
        p.lineCapStyle = .round
        color.setStroke(); p.stroke()
    }

    static func drawCar(x: CGFloat, lane y: CGFloat, dir: CGFloat, color: NSColor, n: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let body = mix(color, rgb(30, 28, 44), n * 0.7)
        body.setFill()
        NSBezierPath(roundedRect: NSRect(x: x - 1.9, y: y - 0.6, width: 3.8, height: 1.1), xRadius: 0.4, yRadius: 0.4).fill()
        NSRect(x: x - 1.0, y: y - 1.2, width: 2.0, height: 0.7).fill()
        mix(rgb(160, 200, 230), rgb(40, 50, 80), n).setFill()
        NSRect(x: x - 0.7 + dir * 0.2, y: y - 1.05, width: 1.4, height: 0.45).fill()
        if n > 0.3 {
            let head = CGPoint(x: x + dir * 1.9, y: y - 0.1)
            g.drawRadialGradient(gradient([rgb(255, 240, 190, 0.6 * Double(n)), rgb(255, 240, 190, 0)]), startCenter: head, startRadius: 0,
                                 endCenter: CGPoint(x: head.x + dir * 2.4, y: head.y), endRadius: 2.8, options: [])
            rgb(255, 250, 220).setFill(); NSRect(x: head.x - 0.25, y: head.y - 0.25, width: 0.5, height: 0.5).fill()
            rgb(255, 50, 50, Double(n)).setFill(); NSRect(x: x - dir * 1.9 - 0.25, y: y - 0.25, width: 0.5, height: 0.5).fill()
        }
    }

    static func drawScooter(x: CGFloat, n: CGFloat) {
        let y = Row.nearLane
        mix(rgb(30, 30, 34), rgb(14, 12, 22), n).setFill()
        NSBezierPath(ovalIn: NSRect(x: x - 1.5, y: y - 0.2, width: 0.9, height: 0.9)).fill()
        NSBezierPath(ovalIn: NSRect(x: x + 0.7, y: y - 0.2, width: 0.9, height: 0.9)).fill()
        mix(rgb(230, 70, 80), rgb(70, 30, 50), n).setFill()
        NSRect(x: x - 1.2, y: y - 0.9, width: 2.4, height: 0.8).fill()
        NSRect(x: x + 1.0, y: y - 2.0, width: 0.35, height: 1.4).fill()
        drawPerson(x: x - 0.2, feet: y - 0.6, phase: 0, moving: false, shirt: rgb(250, 250, 250), n: n, tuque: nil)
        if n > 0.3 { rgb(255, 250, 210, Double(n)).setFill(); NSRect(x: x + 1.3, y: y - 1.4, width: 0.5, height: 0.5).fill() }
    }

    /// Rain (drizzle, rain, showers, storms) or snow over one city's half, falling with `t`.
    static func drawPrecipitation(code: Int, from x0: CGFloat, to x1: CGFloat, t: Double, seed: Int) {
        let rain = (51...67).contains(code) || (80...82).contains(code) || (95...99).contains(code)
        let snow = (71...77).contains(code) || code == 85 || code == 86
        guard (rain || snow), x1 > x0 else { return }
        let w = x1 - x0
        let count = Int(w / (snow ? 9 : 7))
        if rain {
            let p = CGMutablePath()
            for k in 0..<count {
                let x = x0 + (noise(k, 211 + seed) * w - CGFloat(t) * 6).truncatingRemainder(dividingBy: w)
                var y = (noise(k, 223 + seed) * 34 + CGFloat(t) * 38).truncatingRemainder(dividingBy: 34) - 2
                if y < -2 { y += 34 }
                let xx = x < x0 ? x + w : x
                p.move(to: CGPoint(x: xx, y: y)); p.addLine(to: CGPoint(x: xx - 0.5, y: y + 2.2))
            }
            if let g = NSGraphicsContext.current?.cgContext {
                g.addPath(p); g.setStrokeColor(NSColor(srgbRed: 0.75, green: 0.85, blue: 1, alpha: 0.55).cgColor); g.setLineWidth(0.4); g.strokePath()
            }
        } else {
            NSColor.white.withAlphaComponent(0.85).setFill()
            for k in 0..<count {
                var y = (noise(k, 227 + seed) * 34 + CGFloat(t) * 5).truncatingRemainder(dividingBy: 34) - 2
                if y < -2 { y += 34 }
                let x = x0 + noise(k, 229 + seed) * w + 1.2 * CGFloat(sin(t * 1.3 + Double(k)))
                NSBezierPath(ovalIn: NSRect(x: x - 0.45, y: y - 0.45, width: 0.9, height: 0.9)).fill()
            }
        }
    }

    // MARK: Caching

    /// The pixel scale to cache a layer at: NEVER below 2 (the Touch Bar is a 2x display), and never below the window's
    /// backing scale or the drawing context's own. v1.41.1 took the scale from the context alone, which on the real bar
    /// reports 1x: its layers were cached at 1x, stretched onto the 2x bar, and Two Cities came out pixelated (blocky
    /// text and skylines) while everything drawn directly stayed crisp. Rounded UP to a half step, so an image is never
    /// smaller than the pixels it lands on.
    static func cacheScale(context g: CGContext?, window: NSWindow?) -> CGFloat {
        var k: CGFloat = 2
        if let b = window?.backingScaleFactor, b.isFinite { k = max(k, b) }
        if let m = g?.ctm {
            let c = max(hypot(m.a, m.b), hypot(m.c, m.d))
            if c.isFinite { k = max(k, (c * 2 - 0.01).rounded(.up) / 2) }
        }
        return k
    }

    /// An image `w` x `h` points at `k` pixels a point, drawn TOP-DOWN by `body` in points (y grows downward).
    static func cachedImage(width w: CGFloat, height h: CGFloat, scale k: CGFloat, _ body: () -> Void) -> CGImage? {
        let pw = Int((w * k).rounded(.up)), ph = Int((h * k).rounded(.up))
        guard pw > 0, ph > 0, let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(ph))
        ctx.scaleBy(x: k, y: -k)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        body()
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    /// A layer drawn once into an image at `k` pixels a point (top-down inside, k from cacheScale: at least 2), to be
    /// blitted every frame.
    static func layerImage(_ s: TwoCitiesState, width w: CGFloat, scale k: CGFloat, layers: Set<Layer>) -> CGImage? {
        cachedImage(width: w, height: height, scale: k) {
            drawTwoCities(s, in: NSRect(x: 0, y: 0, width: w, height: height), layers: layers)
        }
    }

    /// Blits a cached image (made at `k` pixels a point) into the (top-down) bar with its top-left at `b`'s: at its own
    /// point size (never stretched), with high-quality interpolation, so it stays sharp whatever the context reports.
    static func drawLayerImage(_ img: CGImage, in b: NSRect, scale k: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext, k > 0 else { return }
        let w = CGFloat(img.width) / k, h = CGFloat(img.height) / k
        g.saveGState()
        g.translateBy(x: b.minX, y: b.minY + h)
        g.scaleBy(x: 1, y: -1)
        g.interpolationQuality = .high
        g.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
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
    /// 60 fps while it is shown (Ahmad: the highest frame rate). Cheap because the sky, the minute's still layer and the
    /// words are cached images: a frame blits them and draws only the stars and the small things on the move. Every
    /// position comes from the elapsed seconds, so nothing moves faster than it did at 12 fps, only smoother.
    static let fps: Double = 60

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
    /// The frame clock's interval while it runs (1/60 s), nil when there is none.
    var tickInterval: TimeInterval? { timer?.timeInterval }

    private var timer: Timer?
    /// The sky and the minute's still layer as images (key, pixel scale), redrawn when the minute, a tap, the weather or
    /// the width changes. The scale is at least 2 (cacheScale), whatever the context reports.
    private var cache: (key: String, scale: CGFloat, sky: CGImage, still: CGImage, words: CGImage)?
    /// The cached layers' pixel scale and pixel sizes (sky, still, words), nil before the first cached frame.
    var cachedScale: CGFloat? { cache?.scale }
    var cachedPixelSizes: [CGSize] {
        guard let c = cache else { return [] }
        return [c.sky, c.still, c.words].map { CGSize(width: $0.width, height: $0.height) }
    }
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
        // at least 2x whatever the context says (on the real bar it says 1x: v1.41.1's pixelated layers)
        let scale = TwoCitiesArt.cacheScale(context: g, window: window)
        let key = TwoCitiesArt.stillKey(s, width: bounds.width)
        if cache?.key != key || cache?.scale != scale {
            if let sky = TwoCitiesArt.layerImage(s, width: bounds.width, scale: scale, layers: [.sky]),
               let still = TwoCitiesArt.layerImage(s, width: bounds.width, scale: scale, layers: [.still]),
               let words = TwoCitiesArt.layerImage(s, width: bounds.width, scale: scale, layers: [.words]) {
                cache = (key, scale, sky, still, words)
                layerRedraws += 1
            } else {
                cache = nil
            }
        }
        guard let c = cache else { TwoCitiesArt.drawTwoCities(s, in: bounds); return }
        TwoCitiesArt.drawLayerImage(c.sky, in: bounds, scale: c.scale)
        TwoCitiesArt.drawTwoCities(s, in: bounds, layers: [.stars])
        TwoCitiesArt.drawLayerImage(c.still, in: bounds, scale: c.scale)
        TwoCitiesArt.drawTwoCities(s, in: bounds, layers: [.moving])
        TwoCitiesArt.drawLayerImage(c.words, in: bounds, scale: c.scale)
    }
}
