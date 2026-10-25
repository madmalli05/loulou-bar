import Cocoa

// ===========================================================================
// SkyView -- two tiny windows onto the sky: Beirut (hers) and Montreal (his).
//
// Each tile is a little dome. The sun (or the moon, with tonight's real phase)
// travels along the arc at the position it really has in that city right now,
// the sky colour follows the real sunrise and sunset, stars come out at night,
// and a tiny aeroplane flies between the two. Tap it to peek at both clock times.
//
// Pure drawing and arithmetic: no network, no location services, no files, no
// timers of its own. It redraws when the minute changes. It uses each city's
// real time zone, so the gap between the two stays right across DST changes.
//
// NSButton subclass because custom NSViews never receive Touch Bar taps.
// ===========================================================================

struct SkyCity {
    enum Ground { case sea, skyline }
    let flag: String
    let zone: TimeZone
    let lat: Double
    let lon: Double        // east positive
    let ground: Ground
}

enum SkyMath {

    /// Sunrise and sunset in minutes since LOCAL midnight (NOAA solar
    /// calculator). nil only for polar day/night, which neither city has.
    static func sunTimes(lat: Double, lon: Double, zone: TimeZone, date: Date) -> (rise: Double, set: Double)? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let c = cal.dateComponents([.year, .month, .day], from: date)
        guard let noon = cal.date(from: DateComponents(year: c.year, month: c.month, day: c.day, hour: 12))
        else { return nil }

        let rad = Double.pi / 180
        let jd = noon.timeIntervalSince1970 / 86400.0 + 2440587.5
        let t = (jd - 2451545.0) / 36525.0

        let l0 = (280.46646 + t * (36000.76983 + t * 0.0003032)).truncatingRemainder(dividingBy: 360)
        let m  = 357.52911 + t * (35999.05029 - 0.0001537 * t)
        let e  = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
        let eqCenter = sin(m * rad) * (1.914602 - t * (0.004817 + 0.000014 * t))
                     + sin(2 * m * rad) * (0.019993 - 0.000101 * t)
                     + sin(3 * m * rad) * 0.000289
        let omega   = 125.04 - 1934.136 * t
        let appLong = (l0 + eqCenter) - 0.00569 - 0.00478 * sin(omega * rad)
        let obliq0  = 23 + (26 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60) / 60
        let obliq   = obliq0 + 0.00256 * cos(omega * rad)
        let decl    = asin(sin(obliq * rad) * sin(appLong * rad))
        let y       = pow(tan(obliq * rad / 2), 2)
        let eqTime  = 4 / rad * (y * sin(2 * l0 * rad) - 2 * e * sin(m * rad)
                      + 4 * e * y * sin(m * rad) * cos(2 * l0 * rad)
                      - 0.5 * y * y * sin(4 * l0 * rad) - 1.25 * e * e * sin(2 * m * rad))

        let cosH = cos(90.833 * rad) / (cos(lat * rad) * cos(decl)) - tan(lat * rad) * tan(decl)
        guard cosH >= -1, cosH <= 1 else { return nil }
        let ha = acos(cosH) / rad                              // degrees
        let noonUTC = 720 - 4 * lon - eqTime                   // minutes
        let offset = Double(zone.secondsFromGMT(for: noon)) / 60

        func wrap(_ x: Double) -> Double {
            let r = x.truncatingRemainder(dividingBy: 1440)
            return r < 0 ? r + 1440 : r
        }
        return (rise: wrap(noonUTC - 4 * ha + offset), set: wrap(noonUTC + 4 * ha + offset))
    }

    /// 0 = new moon, 0.5 = full, back to 1 = new. Good to about a day.
    static func moonPhase(_ date: Date) -> Double {
        let jd = date.timeIntervalSince1970 / 86400.0 + 2440587.5
        let f = ((jd - 2451550.26) / 29.530588853).truncatingRemainder(dividingBy: 1)
        return f < 0 ? f + 1 : f
    }

    static func localMinutes(_ date: Date, zone: TimeZone) -> Double {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let c = cal.dateComponents([.hour, .minute, .second], from: date)
        return Double(c.hour ?? 0) * 60 + Double(c.minute ?? 0) + Double(c.second ?? 0) / 60
    }
}

final class SkyView: NSButton {

    /// No wider than the clock text this replaces (98-101pt at 15pt), so the 🌍 bar
    /// cannot overflow again (it has before).
    static let preferredWidth: CGFloat = 100
    /// The crowded globe bar's sky (GlobeBar.swift): the same picture from its bounds, each tile 31.5 pt wide.
    static let compactWidth: CGFloat = 72

    static let cities: [SkyCity] = [
        SkyCity(flag: "🇱🇧", zone: TimeZone(identifier: "Asia/Beirut") ?? .current,
                lat: 33.8938, lon: 35.5018, ground: .sea),
        SkyCity(flag: "🇨🇦", zone: TimeZone(identifier: "America/Toronto") ?? .current,
                lat: 45.5017, lon: -73.5673, ground: .skyline)
    ]

    /// Injectable so the look can be rendered for any moment.
    var now: () -> Date = { Date() }
    /// Tap to peek at both clock times for a few seconds.
    var showTimes = false
    /// When set, a tap opens Two Cities on the whole bar instead (which shows the times, and much more).
    var onOpen: (() -> Void)?

    private var peekWork: DispatchWorkItem?
    private var lastMinute = -1

    /// Built with `SkyView()`: init(frame:) does all the setup (see AnatomyView for why).
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(peek)
    }

    required init?(coder: NSCoder) { fatalError("SkyView is made in code") }

    convenience init() {
        self.init(frame: .zero)
    }

    /// Called from the bar's 1-second refresh; only redraws when the minute turns.
    func refreshIfNeeded() {
        let minute = Int(Date().timeIntervalSince1970 / 60)
        if minute != lastMinute { lastMinute = minute; needsDisplay = true }
    }

    @objc private func peek() {
        if let open = onOpen { open(); return }
        showTimes = true
        needsDisplay = true
        peekWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.showTimes = false
            self?.needsDisplay = true
        }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    // MARK: - Colour helpers

    private func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> NSColor {
        NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
    }

    private func mix(_ a: NSColor, _ b: NSColor, _ t: Double) -> NSColor {
        guard let x = a.usingColorSpace(.sRGB), let y = b.usingColorSpace(.sRGB) else { return a }
        let k = CGFloat(max(0, min(1, t)))
        return NSColor(srgbRed: x.redComponent + (y.redComponent - x.redComponent) * k,
                       green: x.greenComponent + (y.greenComponent - x.greenComponent) * k,
                       blue: x.blueComponent + (y.blueComponent - x.blueComponent) * k, alpha: 1)
    }

    private func smooth(_ x: Double) -> Double {
        let t = max(0, min(1, x)); return t * t * (3 - 2 * t)
    }

    // MARK: - Draw

    /// NSButton draws top-down by default (isFlipped is true), and the Touch Bar
    /// host does too. All of this view's geometry is written bottom-up (y grows
    /// upward: horizon near y=0, sky above), so when the host is top-down we
    /// flip into that space first. Without this the whole tile came out upside
    /// down on the real bar: sea and skyline at the top, flags at the bottom.
    /// Text and emoji are drawn upright either way.
    override func draw(_ dirty: NSRect) {
        guard let host = NSGraphicsContext.current else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if host.isFlipped {
            let cg = host.cgContext
            cg.translateBy(x: 0, y: bounds.minY + bounds.maxY)
            cg.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)
        }
        drawSky()
    }

    private func drawSky() {
        let date = now()
        for (city, r) in zip(Self.cities, Self.tiles(in: bounds)) {
            drawTile(city, in: r, date: date)
        }

        drawPlane(at: NSPoint(x: bounds.midX, y: bounds.midY))
    }

    // MARK: - Geometry (bottom-up, as drawn; pure, so the harness can follow the sun and moon at any width)

    /// The two tiles, 9 pt apart, laid out from the view's bounds.
    static func tiles(in b: NSRect) -> [NSRect] {
        let gap: CGFloat = 9
        let tileW = (b.width - gap) / 2
        return (0..<2).map { i in
            NSRect(x: b.minX + CGFloat(i) * (tileW + gap), y: b.minY + 1, width: tileW, height: b.height - 2)
        }
    }

    static let groundHeight: CGFloat = 4

    /// The arc the sun and moon travel in a tile: its middle, half width, horizon and height. Flat enough that the sun
    /// and moon clear the flag in the corner at every hour; and never taller than a half circle, so on a narrow tile
    /// (the compact 72 pt sky: 31.5 pt tiles, hw 9.75) they still pass under the flag rather than behind it. At 100 pt
    /// (hw 16.75) the first limit is the lower one: that picture is unchanged.
    static func arc(in r: NSRect) -> (cx: CGFloat, hw: CGFloat, horizonY: CGFloat, peak: CGFloat) {
        let hw = r.width / 2 - 6
        return (r.midX, hw, r.minY + groundHeight, min(r.height - groundHeight - 11, hw))
    }

    /// Where the sun (by day) or the moon (by night) is, `progress` of the way along its arc.
    static func orbCenter(in r: NSRect, progress: Double) -> NSPoint {
        let (cx, hw, horizonY, peak) = arc(in: r)
        let a = Double.pi * progress
        return NSPoint(x: cx - hw * CGFloat(cos(a)), y: horizonY + peak * CGFloat(sin(a)))
    }

    /// Where the flag is drawn in a tile (draw(at:) origin, 7.5 pt).
    static func flagOrigin(in r: NSRect) -> NSPoint { NSPoint(x: r.minX + 3.5, y: r.maxY - 10.5) }
    static let flagFont = NSFont.systemFont(ofSize: 7.5)
    /// The peek's clock: 11 pt, or a little smaller when the tile is too narrow for it (the compact sky's 31.5 pt
    /// tiles), so it stays inside its own tile and clear of the plane. The 100 pt sky's tiles always take 11 pt.
    static func timeFont(_ s: String, in r: NSRect) -> NSFont {
        let f = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        let w = (s as NSString).size(withAttributes: [.font: f]).width
        let room = r.width - 4
        return w <= room ? f : NSFont.monospacedDigitSystemFont(ofSize: floor(11 * room / w * 2) / 2, weight: .semibold)
    }

    /// The sun's disc and the moon's (their glows are faint and go further).
    static let sunRadius: CGFloat = 3.6
    static let moonRadius: CGFloat = 3.8

    /// A tiny aeroplane between the two skies, nose toward Montreal and climbing a
    /// little. The distance between them, nothing more. (It replaced a heart that
    /// read as too romantic.) Drawn as a vector, not a glyph, so it looks the same
    /// in every font.
    private func drawPlane(at c: NSPoint) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        // top view, nose toward +x: the upper half, tail centre last; mirrored for the lower half
        let half: [(CGFloat, CGFloat)] = [
            (4.0, 0.0), (3.1, 0.55), (1.0, 0.6), (-0.7, 3.5), (-1.7, 3.5), (-1.2, 0.6),
            (-3.0, 0.6), (-3.7, 1.7), (-4.3, 1.7), (-4.0, 0.0)
        ]
        let plane = NSBezierPath()
        plane.move(to: NSPoint(x: half[0].0, y: half[0].1))
        for p in half.dropFirst() { plane.line(to: NSPoint(x: p.0, y: p.1)) }
        for p in half.reversed().dropFirst() { plane.line(to: NSPoint(x: p.0, y: -p.1)) }
        plane.close()
        g.saveGState()
        g.translateBy(x: c.x, y: c.y)
        g.rotate(by: .pi / 10)
        g.scaleBy(x: 0.92, y: 0.92)
        NSColor.white.withAlphaComponent(0.92).setFill()
        plane.fill()
        g.restoreGState()
    }

    private func drawTile(_ city: SkyCity, in r: NSRect, date: Date) {
        let m = SkyMath.localMinutes(date, zone: city.zone)
        let t = SkyMath.sunTimes(lat: city.lat, lon: city.lon, zone: city.zone, date: date)
              ?? (rise: 360, set: 1080)
        let span = t.set > t.rise ? t.set - t.rise : t.set + 1440 - t.rise
        let sinceRise = (m - t.rise + 1440).truncatingRemainder(dividingBy: 1440)
        let isDay = sinceRise <= span
        let progress = isDay ? sinceRise / span : (sinceRise - span) / (1440 - span)

        func circ(_ a: Double, _ b: Double) -> Double {
            let d = abs(a - b).truncatingRemainder(dividingBy: 1440); return min(d, 1440 - d)
        }
        let dEvent = min(circ(m, t.rise), circ(m, t.set))

        // sky: night -> day by the real sun, with a warm band around sunrise/sunset
        let dayness = isDay ? smooth(min(sinceRise, span - sinceRise) / 45) : 0
        let glow = exp(-pow(dEvent / 30, 2))
        let top    = mix(mix(rgb(8, 12, 38),   rgb(58, 134, 240),  dayness), rgb(110, 70, 170), glow * 0.85)
        let bottom = mix(mix(rgb(24, 34, 78),  rgb(150, 205, 255), dayness), rgb(255, 150, 80), glow * 0.85)

        let gH = Self.groundHeight
        let (cx, hw, horizonY, peak) = Self.arc(in: r)          // see arc(in:): flat enough to clear the flag

        NSGraphicsContext.saveGraphicsState()
        let clip = NSBezierPath(roundedRect: r, xRadius: 7, yRadius: 7)
        clip.addClip()
        NSGradient(starting: bottom, ending: top)?.draw(in: r, angle: 90)

        // stars, only when it is really dark
        let dark = (1 - dayness) * (1 - glow * 0.8)
        if dark > 0.05 {
            let stars: [(CGFloat, CGFloat)] = [(0.2, 0.74), (0.44, 0.9), (0.66, 0.7), (0.84, 0.86), (0.32, 0.5)]
            let minute = floor(date.timeIntervalSince1970 / 60)
            for (k, s) in stars.enumerated() {
                let twinkle = 0.65 + 0.35 * sin(minute * 0.7 + Double(k) * 1.9)
                NSColor.white.withAlphaComponent(CGFloat(dark * twinkle * 0.85)).setFill()
                NSBezierPath(ovalIn: NSRect(x: r.minX + r.width * s.0, y: r.minY + r.height * s.1,
                                            width: 1, height: 1)).fill()
            }
        }

        // the arc the sun and moon travel along
        let arc = NSBezierPath()
        let steps = 28
        for k in 0...steps {
            let a = Double.pi * Double(k) / Double(steps)
            let p = NSPoint(x: cx - hw * CGFloat(cos(a)), y: horizonY + peak * CGFloat(sin(a)))
            if k == 0 { arc.move(to: p) } else { arc.line(to: p) }
        }
        arc.setLineDash([1.2, 2.4], count: 2, phase: 0)
        arc.lineWidth = 0.6
        NSColor.white.withAlphaComponent(0.2).setStroke()
        arc.stroke()

        // the sun by day, the moon (with tonight's real phase) by night
        let orb = Self.orbCenter(in: r, progress: progress)
        if isDay { drawSun(at: orb) } else { drawMoon(at: orb, phase: SkyMath.moonPhase(date)) }

        drawGround(city.ground, in: r, height: gH, night: 1 - dayness)
        NSGraphicsContext.restoreGraphicsState()

        // flag in the corner, then a hairline border
        let flagAttrs: [NSAttributedString.Key: Any] = [.font: Self.flagFont]
        (city.flag as NSString).draw(at: Self.flagOrigin(in: r), withAttributes: flagAttrs)
        NSColor.white.withAlphaComponent(0.14).setStroke()
        clip.lineWidth = 0.8
        clip.stroke()

        if showTimes { drawTime(in: r, zone: city.zone, date: date, clip: clip) }
    }

    private func drawSun(at p: NSPoint) {
        NSGradient(colors: [rgb(255, 210, 63, 0.6), rgb(255, 210, 63, 0)])?
            .draw(fromCenter: p, radius: 0, toCenter: p, radius: 9, options: [])
        rgb(255, 214, 70).setFill()
        NSBezierPath(ovalIn: NSRect(x: p.x - Self.sunRadius, y: p.y - Self.sunRadius, width: 2 * Self.sunRadius, height: 2 * Self.sunRadius)).fill()
    }

    private func drawMoon(at c: NSPoint, phase f: Double) {
        let R = Self.moonRadius
        NSGradient(colors: [rgb(220, 225, 255, 0.28), rgb(220, 225, 255, 0)])?
            .draw(fromCenter: c, radius: 0, toCenter: c, radius: 8.5, options: [])
        rgb(62, 72, 112).setFill()
        NSBezierPath(ovalIn: NSRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R)).fill()

        // lit part: the limb on the lit side, back along an elliptical terminator
        let s: CGFloat = f < 0.5 ? 1 : -1                 // waxing lit on the right, waning on the left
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
        rgb(244, 241, 222).setFill()
        lit.fill()
    }

    private func drawGround(_ g: SkyCity.Ground, in r: NSRect, height gH: CGFloat, night: Double) {
        switch g {
        case .sea:
            rgb(9, 46, 68).setFill()
            NSRect(x: r.minX, y: r.minY, width: r.width, height: gH).fill()
            NSColor(srgbRed: 0.6, green: 0.85, blue: 1, alpha: 0.35).setFill()
            for x in [0.2, 0.46, 0.7] as [CGFloat] {
                NSRect(x: r.minX + r.width * x, y: r.minY + 1.3, width: 4, height: 0.7).fill()
            }
        case .skyline:
            rgb(6, 8, 15).setFill()
            var seed: UInt32 = 7
            func next() -> CGFloat {
                seed = seed &* 1664525 &+ 1013904223
                return CGFloat(seed >> 16 & 0xFFFF) / 65535
            }
            var x = r.minX + 1
            while x < r.maxX {
                let w = 2.5 + next() * 2.5
                let h = gH + next() * 4
                NSRect(x: x, y: r.minY, width: w, height: h).fill()
                if night > 0.15 && next() > 0.45 {
                    rgb(255, 214, 120, 0.85 * night).setFill()
                    NSRect(x: x + 0.8, y: r.minY + 1.2 + next() * (h - 2), width: 0.8, height: 0.8).fill()
                    rgb(6, 8, 15).setFill()
                }
                x += w + 0.5
            }
        }
    }

    private func drawTime(in r: NSRect, zone: TimeZone, date: Date, clip: NSBezierPath) {
        NSGraphicsContext.saveGraphicsState()
        clip.addClip()
        NSColor.black.withAlphaComponent(0.5).setFill()
        r.fill()
        NSGraphicsContext.restoreGraphicsState()

        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.timeZone = zone
        let s = f.string(from: date) as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: Self.timeFont(s as String, in: r),
            .foregroundColor: NSColor.white
        ]
        let sz = s.size(withAttributes: attrs)
        s.draw(at: NSPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2), withAttributes: attrs)
    }
}
