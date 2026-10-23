import Cocoa

// ===========================================================================
// The secret disco: five quick taps on the doctor pill and the whole bar turns
// into a dance floor for 8 s. A mirror ball drops in and throws coloured spots
// across the bar, the floor tiles light up on the beat, the mug dances in
// sunglasses, and halfway through a note from Ahmad pops up.
//
//   TapCombo    counts the taps (pure, no clock of its own)
//   DiscoScene  the timeline: beats, confetti. Pure, driven by advance(to:)
//   DiscoArt    pure drawing: a scene in, pixels out
//   DiscoView   the NSButton on the bar: a 60 fps clock only while it plays
//
// Everything is drawn TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

/// N taps inside a sliding window of `window` seconds. register returns true on the Nth and starts over.
struct TapCombo {
    let count: Int
    let window: TimeInterval
    private var taps: [TimeInterval] = []

    init(count: Int = 5, window: TimeInterval = 2.0) {
        self.count = count
        self.window = window
    }

    /// How many taps of a combo have landed so far, the last one included (1 = a lone tap).
    var streak: Int { taps.count }

    mutating func register(at t: TimeInterval) -> Bool {
        taps.append(t)
        taps.removeAll { t - $0 > window }
        guard taps.count >= count else { return false }
        taps.removeAll()
        return true
    }
}

// MARK: - The timeline

final class DiscoScene {

    // Three acts on the WHOLE bar (Ahmad: "take over the whole bar, disco and more"): the disco (the mug in shades and
    // the doctor, lasers, equalisers), then the beat changes and a DABKE line comes in (the doctor leads it with her
    // handkerchief, the mug and her wardrobe hold hands behind her: step, step, kick, STOMP), then fireworks.
    static let length: Double = 13
    static let firstBeat: Double = 0.5        // the ball has dropped in by then
    static let beatLength: Double = 0.5       // 120 bpm
    static let beats = 24                     // the last lands at 12.0 s, then the bar fades
    static let dabkeBeat = 12                 // 6.5 s: the dabke
    static let finaleBeat = 20                // 10.5 s: the fireworks
    static let reveal: Double = 2.5           // Ahmad's note, through the disco...
    static let revealOut: Double = 6.2
    static let encore: Double = 10.6          // ...and once more over the fireworks

    enum Act { case intro, disco, dabke, finale }

    var act: Act {
        let b = beat.index
        if b < 0 { return .intro }
        return b < Self.dabkeBeat ? .disco : (b < Self.finaleBeat ? .dabke : .finale)
    }

    /// When the n-th beat lands.
    static func time(ofBeat n: Int) -> Double { firstBeat + Double(n) * beatLength }

    /// Ahmad's own words, in Lebanese Arabizi: "Good job, you found the secret button!"
    var message = "Aywaaa la2ayte l kabse l serriye 🔒"
    var width: CGFloat = DiscoView.preferredWidth
    var random: () -> CGFloat = { .random(in: 0...1) }
    /// Every beat, numbered from 0 (for haptics).
    var onBeat: ((Int) -> Void)?

    private(set) var t: Double = 0
    private(set) var confetti: [ConfettiPiece] = []

    var finished: Bool { t >= Self.length }

    /// Which beat we are in (-1 before the first) and how far through it, 0...1.
    var beat: (index: Int, phase: CGFloat) {
        guard t >= Self.firstBeat else { return (-1, 0) }
        let x = (t - Self.firstBeat) / Self.beatLength
        let i = min(Int(x), Self.beats - 1)
        return (i, CGFloat(min(x - Double(i), 1)))
    }

    func restart() { t = 0; confetti = [] }

    func advance(to newT: Double) {
        let old = t
        guard newT > old else { return }
        func crossed(_ x: Double) -> Bool { x > old && x <= newT }
        for i in 0..<Self.beats where crossed(Self.firstBeat + Double(i) * Self.beatLength) { onBeat?(i) }
        if crossed(Self.firstBeat) {
            let c = DiscoArt.ballCentre(width: width)
            confetti += MascotArt.burst(at: CGPoint(x: c.x, y: c.y + DiscoArt.ballRadius), rand: random)
        }
        if crossed(Self.reveal) || crossed(Self.encore) {
            let card = DiscoArt.card(message, width: width).rect
            for f in [0.3, 0.7] as [CGFloat] {
                confetti += MascotArt.burst(at: CGPoint(x: card.minX + card.width * f, y: card.minY), rand: random)
            }
        }
        // steps no longer than a frame (60 fps), so a late frame throws the confetti no further than on time
        var left = newT - old
        while left > 1e-9 {
            let dt = min(left, 1.0 / 60)
            MascotArt.step(&confetti, dt: CGFloat(dt))
            left -= dt
        }
        t = newT
    }

    /// A tap on the dance floor throws a handful of confetti from where it landed.
    func sprinkle(at x: CGFloat) {
        confetti += MascotArt.burst(at: CGPoint(x: x, y: 24), rand: random).prefix(14)
    }
}

// MARK: - The drawing

enum DiscoArt {

    static let ballRadius: CGFloat = 6.5
    static let mugHeight: CGFloat = 17
    static let floorTop: CGFloat = 24

    static let colors: [NSColor] = [
        NSColor(srgbRed: 1.00, green: 0.32, blue: 0.72, alpha: 1),     // pink
        NSColor(srgbRed: 0.25, green: 0.85, blue: 1.00, alpha: 1),     // cyan
        NSColor(srgbRed: 1.00, green: 0.86, blue: 0.25, alpha: 1),     // yellow
        NSColor(srgbRed: 0.68, green: 0.42, blue: 1.00, alpha: 1),     // purple
        NSColor(srgbRed: 0.35, green: 1.00, blue: 0.55, alpha: 1),     // green
        NSColor(srgbRed: 1.00, green: 0.55, blue: 0.20, alpha: 1),     // orange
    ]

    /// Where the ball hangs once it has dropped in: top centre.
    static func ballCentre(width w: CGFloat) -> CGPoint { CGPoint(x: (w / 2).rounded(), y: 8) }

    /// The note sits in the right half, clear of the ball; the mug dances in the left half.
    /// A longer text gets a smaller font rather than running off the bar.
    static func card(_ text: String, width w: CGFloat) -> (rect: NSRect, font: NSFont) {
        // measured once per text and width (it is asked for every frame, twice during the dabke)
        let memoKey = "\(w)|\(text)"
        if let c = cardMemo[memoKey] { return c }
        let c = layoutCard(text, width: w)
        if cardMemo.count > 8 { cardMemo.removeAll() }
        cardMemo[memoKey] = c
        return c
    }
    private static var cardMemo: [String: (rect: NSRect, font: NSFont)] = [:]

    private static func layoutCard(_ text: String, width w: CGFloat) -> (rect: NSRect, font: NSFont) {
        let left = w / 2 + ballRadius + 8, right = w - 8
        var size: CGFloat = 12.5
        var font = NSFont.systemFont(ofSize: size, weight: .semibold)
        while size > 9, (text as NSString).size(withAttributes: [.font: font]).width + 12 > right - left {
            size -= 0.5
            font = NSFont.systemFont(ofSize: size, weight: .semibold)
        }
        let tw = (text as NSString).size(withAttributes: [.font: font]).width
        let cw = min(tw + 12, right - left)
        return (NSRect(x: ((left + right - cw) / 2).rounded(), y: 5, width: cw.rounded(), height: 18), font)
    }

    /// Cheap deterministic noise for which tile or facet lights up.
    private static func hash(_ a: Int, _ b: Int, _ c: Int) -> Int {
        var h = UInt32(truncatingIfNeeded: a &* 73856093 ^ b &* 19349663 ^ c &* 83492791)
        h ^= h >> 13; h = h &* 0x5bd1e995; h ^= h >> 15
        return Int(h % 1000)
    }

    private static func smooth(_ x: Double) -> CGFloat { let u = CGFloat(min(max(x, 0), 1)); return u * u * (3 - 2 * u) }

    private static func backOut(_ x: CGFloat) -> CGFloat {
        let u = min(max(x, 0), 1) - 1
        return 1 + u * u * (2.7 * u + 1.7)
    }

    /// The dabke's warm wedding lights: gold, red, orange, cream, rose.
    static let warm: [NSColor] = [
        NSColor(srgbRed: 1.00, green: 0.80, blue: 0.28, alpha: 1),
        NSColor(srgbRed: 0.95, green: 0.24, blue: 0.24, alpha: 1),
        NSColor(srgbRed: 1.00, green: 0.55, blue: 0.20, alpha: 1),
        NSColor(srgbRed: 1.00, green: 0.93, blue: 0.75, alpha: 1),
        NSColor(srgbRed: 1.00, green: 0.45, blue: 0.55, alpha: 1),
        NSColor(srgbRed: 1.00, green: 0.68, blue: 0.35, alpha: 1),
    ]

    /// `backingScale`: the window's backingScaleFactor, when the view has a window.
    static func draw(_ s: DiscoScene, in b: NSRect, backingScale: CGFloat? = nil) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let w = b.width, t = s.t
        let (beat, phase) = s.beat
        let act = s.act
        let palette = act == .dabke ? warm : colors
        g.saveGState()
        g.translateBy(x: b.minX, y: b.minY)
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: w, height: b.height)).addClip()
        // the layers that stay put (the wall; the floor through a beat; the note once it has popped in) are pre-drawn
        // at 2x or more and blitted, the same pixels for less work (60 fps on her 988 pt bar); a magnified preview
        // (over 4x) draws them in full instead
        let m = g.userSpaceToDeviceSpaceTransform
        let scale = cacheScale(context: hypot(m.a, m.b), backing: backingScale)
        let cache: CGFloat? = scale <= 4 && usesLayers ? scale : nil

        // the club: a deep purple wall
        let all = CGRect(x: 0, y: 0, width: w, height: b.height)
        if let c = cache, let img = layer("wall", "wall", in: all, scale: c, opaque: true, drawWall) {
            drawLayer(img, in: all)
        } else {
            drawWall()
        }

        // the ball drops in on its string, then the lights come on
        let drop = backOut(CGFloat(t / DiscoScene.firstBeat))
        let rest = ballCentre(width: w)
        let ball = CGPoint(x: rest.x, y: -ballRadius - 1 + (rest.y + ballRadius + 1) * drop)
        let lights = smooth((t - 0.35) / 0.3)
        if lights > 0 { drawLights(t: t, ball: ball, width: w, alpha: lights, palette: palette) }
        if act == .disco || act == .finale { drawLasers(t: t, width: w, alpha: lights) }
        drawFloor(beat: beat, phase: phase, width: w, height: b.height, palette: palette, cache: cache)
        if beat >= 0 { drawEqualizers(beat: beat, phase: phase, width: w, palette: palette) }
        drawBall(at: ball, t: t, beat: beat)
        if beat >= 0 && beat % 2 == 0 {
            // a glint off the ball on every other beat
            MascotArt.drawSparkles(age: phase * 0.8, feet: CGPoint(x: ball.x, y: ball.y + 12), scale: 0.8)
        }
        if act == .finale { drawFireworks(t - DiscoScene.time(ofBeat: DiscoScene.finaleBeat), width: w) }

        switch act {
        case .intro, .disco:
            // the doctor came to the party (her pill is hidden while the disco has the whole bar), the mug in shades
            DoctorArt.drawDancer(.disco, x: doctorX(width: w), feet: floorTop + 3.6, t: t, beat: max(beat, 0), phase: phase)
            let (pose, feet, glassesDrop) = dancer(s, width: w)
            MascotArt.draw(pose, feet: feet, height: mugHeight)
            drawSunglasses(pose: pose, feet: feet, height: mugHeight, drop: glassesDrop)
        case .dabke, .finale:
            drawDabke(s, width: w)
        }

        // confetti behind the note: it rains for ~2 s and must not hide what it says
        MascotArt.drawConfetti(s.confetti)
        if t >= DiscoScene.reveal && t < DiscoScene.revealOut + 0.3 {
            drawCard(s.message, width: w, age: t - DiscoScene.reveal, fade: 1 - smooth((t - DiscoScene.revealOut) / 0.3), cache: cache)
        }
        if t >= DiscoScene.encore { drawCard(s.message, width: w, age: t - DiscoScene.encore, fade: 1, cache: cache) }

        // fade in from the bar's black, and back out to it at the end
        let shade = max(1 - smooth(t / 0.3), smooth((t - (DiscoScene.length - 0.6)) / 0.6))
        if shade > 0 {
            NSColor.black.withAlphaComponent(shade).setFill()
            NSRect(x: 0, y: 0, width: w, height: b.height).fill()
        }
        g.restoreGState()
    }

    /// Where the doctor dances during the disco (beside the mug), and where she starts leading the dabke from.
    static func doctorX(width w: CGFloat) -> CGFloat { (w * 0.22).rounded() + 70 }

    // MARK: Lights

    /// Coloured spots sweeping across the whole bar, each on a faint beam from the ball.
    private static func drawLights(t: Double, ball: CGPoint, width w: CGFloat, alpha: CGFloat, palette: [NSColor]) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.setBlendMode(.plusLighter)
        let speeds: [Double] = [0.95, -0.8, 1.2, -1.05, 0.7]
        for (i, v) in speeds.enumerated() {
            let a = Double(i) * 1.7
            let p = CGPoint(x: w / 2 + (w / 2 - 14) * CGFloat(sin(v * t + a)), y: 15 + 7 * CGFloat(sin(1.6 * t + a * 2)))
            let c = palette[i % palette.count]
            // beam: a thin wedge from the ball to the spot
            let dx = p.x - ball.x, dy = p.y - ball.y, len = max(1, hypot(dx, dy))
            let nx = -dy / len * 4.5, ny = dx / len * 4.5
            let beam = NSBezierPath()
            beam.move(to: ball)
            beam.line(to: NSPoint(x: p.x + nx, y: p.y + ny))
            beam.line(to: NSPoint(x: p.x - nx, y: p.y - ny))
            beam.close()
            c.withAlphaComponent(0.13 * alpha).setFill()
            beam.fill()
            // spot: a soft round pool of light
            let spot = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [c.withAlphaComponent(0.75 * alpha).cgColor, c.withAlphaComponent(0).cgColor] as CFArray,
                                  locations: [0, 1])!
            g.drawRadialGradient(spot, startCenter: p, startRadius: 0, endCenter: p, endRadius: 8, options: [])
        }
        g.restoreGState()
    }

    // MARK: Floor

    /// Two rows of tiles; on every beat a new set lights up, then dims through the beat. Within a beat only the lit
    /// tiles' brightness changes, so each beat's tiles are pre-drawn once (the dim ones, and the lit ones at full
    /// strength) and the lit layer is blitted at the moment's brightness: the same pixels as filling each tile.
    private static func drawFloor(beat: Int, phase: CGFloat, width w: CGFloat, height h: CGFloat, palette: [NSColor], cache: CGFloat?) {
        let litAlpha = 0.95 - 0.5 * phase
        let key = "\(beat) \(palette == warm ? "warm" : "club")"
        let strip = CGRect(x: 0, y: floorTop, width: w, height: h - floorTop)        // only the floor, not the wall above it
        if let c = cache,
           let dim = layer("floor dim", key, in: strip, scale: c, { drawTiles(beat: beat, width: w, height: h, palette: palette, lit: false, litAlpha: 1) }),
           let lit = layer("floor lit", key, in: strip, scale: c, { drawTiles(beat: beat, width: w, height: h, palette: palette, lit: true, litAlpha: 1) }) {
            drawLayer(dim, in: strip)
            if beat >= 0 { drawLayer(lit, in: strip, alpha: litAlpha) }
            return
        }
        drawTiles(beat: beat, width: w, height: h, palette: palette, lit: false, litAlpha: litAlpha)
        drawTiles(beat: beat, width: w, height: h, palette: palette, lit: true, litAlpha: litAlpha)
    }

    /// The floor's dim tiles (lit: false) or this beat's lit ones at `litAlpha` (lit: true).
    private static func drawTiles(beat: Int, width w: CGFloat, height h: CGFloat, palette: [NSColor], lit wantLit: Bool, litAlpha: CGFloat) {
        let tw: CGFloat = 13
        let rows: [(y: CGFloat, h: CGFloat)] = [(floorTop, 2.7), (floorTop + 3.2, h - floorTop - 3.2)]
        let cols = Int((w / (tw + 1)).rounded(.up))
        let x0 = (w - CGFloat(cols) * (tw + 1)) / 2
        for (r, row) in rows.enumerated() {
            for col in 0..<cols {
                let lit = beat >= 0 && hash(col, r, beat) < 380
                guard lit == wantLit else { continue }
                let c = palette[(col + r * 3 + max(beat, 0)) % palette.count]
                c.withAlphaComponent(lit ? litAlpha : 0.16).setFill()
                NSBezierPath(roundedRect: NSRect(x: x0 + CGFloat(col) * (tw + 1), y: row.y, width: tw, height: row.h),
                             xRadius: 0.8, yRadius: 0.8).fill()
            }
        }
    }

    /// The club's deep purple wall, darker at the top.
    private static func drawWall() {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let wall = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [NSColor(srgbRed: 0.05, green: 0.01, blue: 0.10, alpha: 1).cgColor,
                                       NSColor(srgbRed: 0.13, green: 0.03, blue: 0.20, alpha: 1).cgColor] as CFArray,
                              locations: [0, 1])!
        g.drawLinearGradient(wall, start: .zero, end: CGPoint(x: 0, y: floorTop), options: [.drawsAfterEndLocation])
    }

    // MARK: Pre-drawn layers

    /// Pixels per point for a pre-drawn layer: a FIXED MINIMUM of 2 (the Touch Bar is a 2x display, and on the real
    /// bar the drawing context can report a 1x transform: v1.41.1's Two Cities came out pixelated that way), more
    /// when the window or the context really is denser.
    static func cacheScale(context: CGFloat, backing: CGFloat?) -> CGFloat {
        max(2, backing ?? 0, context)
    }

    /// One pre-drawn layer per slot ("wall", "floor dim", "floor lit", "card"): what it shows (`key`: the beat, the
    /// text...), where (`rect`, in points) and at how many pixels per point. A new key replaces the slot's image, so
    /// the cache never holds more than four small images.
    /// For previews: false draws every layer in full each frame, to prove the pre-drawn ones change no pixel.
    static var usesLayers = true

    private struct Layer { let key: String; let rect: CGRect; let scale: CGFloat; let image: CGImage }
    private static var layers: [String: Layer] = [:]

    /// For previews: the layers pre-drawn so far, as (slot, size in points, the image).
    static var cachedLayers: [(slot: String, points: CGSize, image: CGImage)] {
        layers.sorted { $0.key < $1.key }.map { ($0.key, $0.value.rect.size, $0.value.image) }
    }

    /// The `slot` layer showing `key` over `rect`: drawn once by `body` (in the bar's own top-down points; anything
    /// outside `rect` is cut off) and kept. `opaque`: it covers every pixel (the wall), which blits faster.
    private static func layer(_ slot: String, _ key: String, in rect: CGRect, scale: CGFloat, opaque: Bool = false, _ body: () -> Void) -> CGImage? {
        if let l = layers[slot], l.key == key, l.rect == rect, abs(l.scale - scale) < 0.01 { return l.image }
        let pw = Int((rect.width * scale).rounded(.up)), ph = Int((rect.height * scale).rounded(.up))
        guard pw > 0, ph > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: (opaque ? CGImageAlphaInfo.noneSkipLast : CGImageAlphaInfo.premultipliedLast).rawValue)
        else { return nil }
        ctx.scaleBy(x: CGFloat(pw) / rect.width, y: CGFloat(ph) / rect.height)
        ctx.translateBy(x: 0, y: rect.height); ctx.scaleBy(x: 1, y: -1)          // top-down, like the bar
        ctx.translateBy(x: -rect.minX, y: -rect.minY)                            // in the bar's own points
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        body()
        NSGraphicsContext.restoreGraphicsState()
        guard let img = ctx.makeImage() else { return nil }
        layers[slot] = Layer(key: key, rect: rect, scale: scale, image: img)
        return img
    }

    /// A pre-drawn layer back at its point size and place, smoothly resampled.
    private static func drawLayer(_ img: CGImage, in r: CGRect, alpha: CGFloat = 1) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.interpolationQuality = .high
        if alpha < 1 { g.setAlpha(alpha) }
        // an image drawn into a top-down space would come out upside down: flip about the rect
        g.translateBy(x: 0, y: r.minY + r.maxY); g.scaleBy(x: 1, y: -1)
        g.draw(img, in: r)
        g.restoreGState()
    }

    // MARK: Ball

    /// A mirror ball: silver facets on a turning globe, a few catching the light.
    private static func drawBall(at c: CGPoint, t: Double, beat: Int) {
        let r = ballRadius
        // the string it hangs from
        NSColor(white: 0.75, alpha: 0.9).setStroke()
        let string = NSBezierPath()
        string.move(to: NSPoint(x: c.x, y: -1)); string.line(to: NSPoint(x: c.x, y: c.y - r))
        string.lineWidth = 0.7; string.stroke()

        let disc = NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        NSColor(white: 0.30, alpha: 1).setFill(); disc.fill()
        NSGraphicsContext.saveGraphicsState()
        disc.addClip()
        let rows = 6, cols = 12
        let spin = t * 1.4
        for row in 0..<rows {
            let lat0 = -Double.pi / 2 + Double.pi * Double(row) / Double(rows)
            let lat1 = lat0 + Double.pi / Double(rows)
            let ring = r * CGFloat(cos((lat0 + lat1) / 2))
            let y0 = c.y + r * CGFloat(sin(lat0)), y1 = c.y + r * CGFloat(sin(lat1))
            for col in 0..<cols {
                let lon0 = spin + 2 * Double.pi * Double(col) / Double(cols)
                let lon1 = lon0 + 2 * Double.pi / Double(cols)
                let mid = (lon0 + lon1) / 2
                guard cos(mid) > 0 else { continue }              // the far side
                var xa = c.x + ring * CGFloat(sin(lon0)), xb = c.x + ring * CGFloat(sin(lon1))
                if xb < xa { swap(&xa, &xb) }
                // lit from the top left; a few facets flash a colour on each beat
                let light = 0.45 + 0.35 * cos(mid + 0.6) - 0.12 * Double(row) / Double(rows)
                let flash = beat >= 0 && hash(row, col, beat) < 110
                let color = flash ? colors[(row + col + beat) % colors.count] : NSColor(white: CGFloat(min(max(light, 0.25), 0.95)), alpha: 1)
                color.setFill()
                NSRect(x: xa + 0.25, y: y0 + 0.25, width: max(0.3, xb - xa - 0.5), height: max(0.3, y1 - y0 - 0.5)).fill()
            }
        }
        NSColor.white.withAlphaComponent(0.85).setFill()          // the shine
        NSBezierPath(ovalIn: NSRect(x: c.x - r * 0.62, y: c.y - r * 0.68, width: r * 0.55, height: r * 0.42)).fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor(white: 0.12, alpha: 0.9).setStroke()
        disc.lineWidth = 0.6; disc.stroke()
    }

    // MARK: The dancer

    /// The mug's pose this frame: middle, right, middle, left on the beats, a hop between, a squash on each beat,
    /// the disco point (arm up) every other bar. Before the first beat it stares at the ball while its shades drop on.
    static func dancer(_ s: DiscoScene, width w: CGFloat) -> (pose: MascotPose, feet: CGPoint, glassesDrop: CGFloat) {
        let cx = (w * 0.22).rounded(), ground = (floorTop + 3.6)
        var pose = MascotPose()
        let (beat, u) = s.beat
        guard beat >= 0 else {
            pose.mood = .surprised
            pose.look = 1
            let k = smooth((s.t - 0.1) / 0.4)
            return (pose, CGPoint(x: cx, y: ground), 10 * (1 - k))
        }
        let steps: [CGFloat] = [0, 1, 0, -1]               // starts from the middle, where it stood
        let from = steps[beat % 4], to = steps[(beat + 1) % 4]
        let air = min(max((u - 0.15) / 0.7, 0), 1)
        let travel = air * air * (3 - 2 * air)
        let x = cx + 34 * (from + (to - from) * travel)
        let last = beat >= DiscoScene.dabkeBeat - 1       // the disco's last beat: land and hold, then join the dabke
        pose.mood = (beat / 2) % 2 == 0 ? .excited : .happy
        pose.look = last ? 0 : (to - from) * 0.8
        if u < 0.15 { pose.squash = 0.35 * (1 - u / 0.15) }
        else if !last && air < 1 { pose.lift = 3 * sin(.pi * air); pose.squash = -0.15 * sin(.pi * air) }
        if (beat / 4) % 2 == 1 || last { pose.wave = CGPoint(x: 1, y: sin(u * 2 * .pi)) }
        return (pose, CGPoint(x: last ? cx + 34 * from : x, y: ground), 0)
    }

    /// Shades over the mug's eyes, in the mug's own space (the same transform MascotArt.draw uses): for a 17pt mug
    /// the eyes are at y -7.15, x +-3.7 from the body centre, which is 2.1 left of the feet. `drop` lifts them.
    static func drawSunglasses(pose: MascotPose, feet: CGPoint, height h: CGFloat, drop: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let k = h / 17
        g.saveGState()
        g.translateBy(x: feet.x, y: feet.y - pose.lift)
        g.scaleBy(x: (1 + 0.2 * pose.squash) * k, y: (1 - 0.2 * pose.squash) * k)
        g.translateBy(x: -2.1, y: -7.15 - drop)
        let frame = NSColor(srgbRed: 0.07, green: 0.03, blue: 0.10, alpha: 1)
        // arms back to the cup's edge, and the bridge
        let bars = NSBezierPath()
        bars.move(to: NSPoint(x: -7.7, y: -1.5)); bars.line(to: NSPoint(x: 7.7, y: -1.5))
        bars.lineWidth = 0.9
        frame.setStroke(); bars.stroke()
        for sx in [-1.0, 1.0] as [CGFloat] {
            let cx = sx * 3.7
            // a wayfarer lens: flat top, rounded below
            let lens = NSBezierPath()
            lens.move(to: NSPoint(x: cx - 2.5, y: -1.9))
            lens.line(to: NSPoint(x: cx + 2.5, y: -1.9))
            lens.curve(to: NSPoint(x: cx, y: 1.9), controlPoint1: NSPoint(x: cx + 2.6, y: 0.6), controlPoint2: NSPoint(x: cx + 1.8, y: 1.9))
            lens.curve(to: NSPoint(x: cx - 2.5, y: -1.9), controlPoint1: NSPoint(x: cx - 1.8, y: 1.9), controlPoint2: NSPoint(x: cx - 2.6, y: 0.6))
            lens.close()
            frame.setFill(); lens.fill()
            // a glint, so they read as glass
            NSColor.white.withAlphaComponent(0.9).setFill()
            NSBezierPath(ovalIn: NSRect(x: cx - 1.7, y: -1.3, width: 1.3, height: 0.8)).fill()
        }
        g.restoreGState()
    }

    // MARK: Lasers and equalisers

    /// Three thin beams from each top corner, sweeping down onto the dance floor, with a bright spot where they land.
    private static func drawLasers(t: Double, width w: CGFloat, alpha: CGFloat) {
        guard alpha > 0.01, let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.setBlendMode(.plusLighter)
        for side in 0..<2 {
            let dir: CGFloat = side == 0 ? 1 : -1
            let o = CGPoint(x: side == 0 ? 1 : w - 1, y: 1)
            for i in 0..<3 {
                let sweep = sin(t * (1.1 + 0.35 * Double(i)) + Double(i) * 1.3 + Double(side) * 2.1)
                let ang = 0.03 + 0.30 * (0.5 + 0.5 * sweep)                 // radians below the horizontal
                let hitX = o.x + dir * (floorTop - o.y) / CGFloat(tan(ang))  // where it meets the floor
                let c = colors[(i * 2 + side) % colors.count]
                let beam = NSBezierPath()
                beam.move(to: o); beam.line(to: NSPoint(x: hitX, y: floorTop))
                beam.lineCapStyle = .round
                c.withAlphaComponent(0.18 * alpha).setStroke(); beam.lineWidth = 2.2; beam.stroke()
                c.withAlphaComponent(0.75 * alpha).setStroke(); beam.lineWidth = 0.6; beam.stroke()
                if hitX > 0 && hitX < w {
                    c.withAlphaComponent(0.9 * alpha).setFill()
                    NSBezierPath(ovalIn: NSRect(x: hitX - 2, y: floorTop - 0.8, width: 4, height: 1.6)).fill()
                }
            }
        }
        g.restoreGState()
    }

    /// LED equalisers at both ends of the bar: bars jump on every beat and settle through it.
    private static func drawEqualizers(beat: Int, phase: CGFloat, width w: CGFloat, palette: [NSColor]) {
        let bars = 5, bw: CGFloat = 3.4, gap: CGFloat = 1.6, seg: CGFloat = 2.3
        for side in 0..<2 {
            for i in 0..<bars {
                let x = side == 0 ? 5 + CGFloat(i) * (bw + gap) : w - 5 - bw - CGFloat(i) * (bw + gap)
                let jump = CGFloat(hash(i, side, beat) % 100) / 100
                let level = 0.2 + 0.8 * jump * (1 - 0.55 * phase)
                let n = max(1, Int((3 + 17 * level) / seg))
                for k in 0..<n {
                    let c = k < 4 ? palette[4 % palette.count] : (k < 7 ? palette[2] : palette[0])
                    c.withAlphaComponent(0.9).setFill()
                    NSRect(x: x, y: floorTop - 1.4 - CGFloat(k + 1) * seg + 0.6, width: bw, height: seg - 0.6).fill()
                }
            }
        }
    }

    // MARK: The dabke

    /// The beat changes and the line comes in: the doctor leads it to the right twirling her handkerchief, the mug in
    /// shades holds her hand and her wardrobe holds on behind (scrub cap, glasses, surgeon, stethoscope, grad cap),
    /// all on step, step, kick, STOMP. In the finale they let go and cheer.
    private static func drawDabke(_ s: DiscoScene, width w: CGFloat) {
        let (beat, u) = s.beat
        let ground = floorTop + 3.6
        let t0 = DiscoScene.time(ofBeat: DiscoScene.dabkeBeat), t1 = DiscoScene.time(ofBeat: DiscoScene.finaleBeat)
        let startHead = doctorX(width: w)
        let endHead = max(startHead, min(w * 0.62, card(s.message, width: w).rect.minX - 26))
        let head = startHead + (endHead - startHead) * smooth((s.t - t0) / (t1 - t0))
        let finale = beat >= DiscoScene.finaleBeat
        let step = finale ? -1 : (beat - DiscoScene.dabkeBeat) % 4       // 0 step, 1 step, 2 kick, 3 STOMP

        // who stands where, front to back (the mug in shades walks over from where the disco left it)
        let cx = (w * 0.22).rounded()
        var line: [(x: CGFloat, h: CGFloat, outfit: MugOutfit, shades: Bool)] = []
        let mugSlot = head - 25
        line.append((cx - 34 + (mugSlot - (cx - 34)) * smooth((s.t - t0) / 0.6), mugHeight, .none, true))
        let wardrobe: [MugOutfit] = [.scrubCap, .glasses, .surgeon, .stethoscope, .gradCap]
        // they come in from the left edge together, already holding hands, and catch up with the mug
        let spacing: CGFloat = 22
        let firstSlot = mugSlot - 27
        let backSlot = firstSlot - spacing * CGFloat(wardrobe.count - 1)
        let behind = (backSlot + 30) * (1 - smooth((s.t - t0) / 1.1))      // still offscreen-left by this much
        for (i, o) in wardrobe.enumerated() {
            line.append((firstSlot - spacing * CGFloat(i) - behind, 12, o, false))
        }

        func pose(_ i: Int, outfit: MugOutfit) -> MascotPose {
            var p = MascotPose()
            p.outfit = outfit
            let v = max(0, min(1, u - CGFloat(i) * 0.04))                // a ripple down the line
            if finale {
                p.mood = .excited
                p.lift = 2.2 * sin(.pi * v)
                p.wave = CGPoint(x: 1, y: sin(v * 2 * .pi))
                return p
            }
            p.mood = step == 3 ? .excited : .happy
            switch step {
            case 3:  if v < 0.25 { p.squash = 0.55 * (1 - v / 0.25) }   // STOMP
            case 2:  p.lift = 3.0 * sin(.pi * v); p.squash = -0.2 * sin(.pi * v)
            default: p.lift = 1.4 * sin(.pi * v)
            }
            return p
        }

        // the doctor leads; the line holds hands behind her (drawn before the bodies, so the cups hold them)
        let lead = DoctorArt.drawDancer(finale ? .cheer : .dabkeLead, x: head, feet: ground, t: s.t,
                                        beat: max(beat - DiscoScene.dabkeBeat, 0), phase: u)
        let poses = line.enumerated().map { pose($0.offset, outfit: $0.element.outfit) }
        if !finale {
            // hands are held only between neighbours that have reached each other: an arm never stretches across the bar
            var front = lead
            for (i, m) in line.enumerated() {
                let k = m.h / 17
                let handle = CGPoint(x: m.x + 7.0 * k, y: ground - poses[i].lift - 0.5 * m.h)
                let back = CGPoint(x: m.x - 9.5 * k, y: ground - poses[i].lift - 0.5 * m.h)
                if abs(front.x - handle.x) < 16 { holdHands(front, handle, width: k) }
                front = back
            }
        }
        // a stomp: the floor flashes under the line and dust puffs at every foot
        if step == 3 && u < 0.45 {
            let a = 1 - u / 0.45
            let left = (line.last?.x ?? head) - 10, right = head + 8
            NSColor.white.withAlphaComponent(0.35 * a).setFill()
            NSRect(x: left, y: floorTop, width: right - left, height: 2.6).fill()
            for f in line.map({ $0.x }) + [head] {
                let r = 1 + 3 * u / 0.45
                NSColor(white: 0.85, alpha: 0.5 * a).setFill()
                NSBezierPath(ovalIn: NSRect(x: f - 6 - r, y: ground - r * 0.6, width: 2 * r, height: r * 1.2)).fill()
                NSBezierPath(ovalIn: NSRect(x: f + 6 - r, y: ground - r * 0.6, width: 2 * r, height: r * 1.2)).fill()
            }
        }
        for (i, m) in line.enumerated().reversed() {
            let feet = CGPoint(x: m.x, y: ground)
            MascotArt.draw(poses[i], feet: feet, height: m.h)
            if m.shades { drawSunglasses(pose: poses[i], feet: feet, height: m.h, drop: 0) }
        }
    }

    /// Two dancers' hands joined: a short arm from each, meeting in the middle.
    private static func holdHands(_ a: CGPoint, _ b: CGPoint, width k: CGFloat) {
        let mid = CGPoint(x: (a.x + b.x) / 2, y: max(a.y, b.y) + 1.2)
        let arm = NSBezierPath()
        arm.move(to: a)
        arm.curve(to: b, controlPoint1: NSPoint(x: a.x - 2, y: mid.y), controlPoint2: NSPoint(x: b.x + 2, y: mid.y))
        arm.lineCapStyle = .round
        MascotArt.mugEdge.setStroke(); arm.lineWidth = 3.0 * k + 0.4; arm.stroke()
        NSColor(srgbRed: 0.96, green: 0.88, blue: 0.76, alpha: 1).setStroke(); arm.lineWidth = 1.8 * k + 0.2; arm.stroke()
    }

    // MARK: Fireworks

    /// The finale: rockets climb from the floor all along the bar and burst, the sparks spreading wide (the bar is
    /// wide, not tall) and falling. `t`: seconds since the finale began.
    private static func drawFireworks(_ t: Double, width w: CGFloat) {
        guard t >= 0, let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.setBlendMode(.plusLighter)
        let rockets: [(at: Double, x: CGFloat)] = [(0.0, 0.12), (0.25, 0.88), (0.5, 0.36), (0.75, 0.66), (1.0, 0.5),
                                                   (1.25, 0.22), (1.5, 0.80), (1.7, 0.06), (1.85, 0.94)]
        let climb = 0.42, life = 1.5
        for (i, r) in rockets.enumerated() {
            let age = t - r.at
            guard age > 0 else { continue }
            let x = r.x * w, top = 5.5 + CGFloat(i % 3) * 2.2
            let c = colors[i % colors.count]
            if age < climb {
                let k = CGFloat(age / climb), y = floorTop - (floorTop - top) * (1 - (1 - k) * (1 - k))
                let trail = NSBezierPath()
                trail.move(to: NSPoint(x: x, y: y + 6)); trail.line(to: NSPoint(x: x, y: y))
                c.withAlphaComponent(0.5).setStroke(); trail.lineWidth = 1; trail.stroke()
                NSColor.white.setFill(); NSBezierPath(ovalIn: NSRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8)).fill()
                continue
            }
            let a = age - climb
            guard a < life else { continue }
            let fade = CGFloat(1 - a / life)
            if a < 0.16 {                                                   // the bang
                let flash = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                       colors: [NSColor.white.withAlphaComponent(0.9 * (1 - a / 0.16)).cgColor,
                                                c.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
                g.drawRadialGradient(flash, startCenter: CGPoint(x: x, y: top), startRadius: 0,
                                     endCenter: CGPoint(x: x, y: top), endRadius: 9, options: [])
            }
            // one rocket's sparks share their colours: worked out once, not 24 times (each spark is still its own
            // streak and dot, so where they cross they add up as before)
            let streakColor = c.withAlphaComponent(0.85 * fade).cgColor
            let sparkColor = c.blended(withFraction: 0.5, of: .white)!.withAlphaComponent(fade).cgColor
            g.setLineCap(.round); g.setLineWidth(1.3)
            for j in 0..<24 {
                let ang = Double(j) / 24 * 2 * .pi + Double(i) * 0.7
                let v = 30 + 14 * CGFloat(hash(i, j, 7) % 100) / 100
                let px = x + CGFloat(cos(ang)) * v * CGFloat(a)
                let py = top + CGFloat(sin(ang)) * v * 0.45 * CGFloat(a) + 16 * CGFloat(a * a)
                let tail = 0.12
                let qx = x + CGFloat(cos(ang)) * v * CGFloat(max(0, a - tail))
                let qy = top + CGFloat(sin(ang)) * v * 0.45 * CGFloat(max(0, a - tail)) + 16 * CGFloat(pow(max(0, a - tail), 2))
                g.setStrokeColor(streakColor)
                g.move(to: CGPoint(x: qx, y: qy)); g.addLine(to: CGPoint(x: px, y: py)); g.strokePath()
                g.setFillColor(sparkColor)
                g.fillEllipse(in: CGRect(x: px - 1.1, y: py - 1.1, width: 2.2, height: 2.2))
            }
        }
        g.restoreGState()
    }

    // MARK: The note

    private static func drawCard(_ text: String, width w: CGFloat, age: Double, fade: CGFloat, cache: CGFloat?) {
        guard fade > 0.01 else { return }
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let (r, font) = card(text, width: w)
        let pop = CGFloat(min(age / 0.35, 1))
        let k = 0.6 + 0.4 * backOut(pop)
        func pill() {
            let box = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
            NSColor.black.withAlphaComponent(0.72).setFill(); box.fill()
            colors[3].withAlphaComponent(0.9).setStroke(); box.lineWidth = 1; box.stroke()
            // a text too long even at 9 pt ends in "…" inside the pill rather than running over the ball and off the bar
            let para = NSMutableParagraphStyle()
            para.alignment = .center
            para.lineBreakMode = .byTruncatingTail
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white, .paragraphStyle: para]
            let lineH = (text as NSString).size(withAttributes: attrs).height
            (text as NSString).draw(in: NSRect(x: r.minX + 6, y: r.midY - lineH / 2, width: r.width - 12, height: lineH), withAttributes: attrs)
        }
        // once it has popped in and while it is fully opaque it stands still: pre-drawn, then blitted. (While it pops
        // or fades, its parts are drawn each at the alpha, as always: a pre-drawn pill faded as one would differ.)
        let outer = r.insetBy(dx: -1, dy: -1)                     // the rim's stroke reaches half a point outside
        if pop >= 1 && fade >= 1, let c = cache, let img = layer("card", "\(w)|\(text)", in: outer, scale: c, pill) {
            drawLayer(img, in: outer)
        } else {
            g.saveGState()
            g.translateBy(x: r.midX, y: r.midY); g.scaleBy(x: k, y: k); g.translateBy(x: -r.midX, y: -r.midY)
            g.setAlpha(min(1, pop * 1.5) * fade)
            pill()
            g.restoreGState()
        }
        // sparkles keep popping at its corners
        for (i, x) in [r.minX + 4, r.maxX - 4].enumerated() where fade > 0.5 {
            let a = (age + Double(i) * 0.45).truncatingRemainder(dividingBy: 0.9)
            MascotArt.drawSparkles(age: CGFloat(a), feet: CGPoint(x: x, y: r.maxY + 2), scale: 0.6)
        }
    }
}

// MARK: - The view

final class DiscoView: NSButton {

    /// The same room as the greeting and the helix.
    static let preferredWidth: CGFloat = 572

    let scene = DiscoScene()
    var message: String {
        get { scene.message }
        set { scene.message = newValue; needsDisplay = true }
    }
    /// Every beat while it plays (for trackpad haptics).
    var onBeat: ((Int) -> Void)? {
        get { scene.onBeat }
        set { scene.onBeat = newValue }
    }
    /// The clock; previews replace it and call tick() themselves.
    var now: () -> CFTimeInterval = { CACurrentMediaTime() }
    var isPlaying: Bool { timer != nil }

    private var timer: Timer?
    private var startedAt: CFTimeInterval = 0
    private var completion: (() -> Void)?

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: 30) }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: DiscoView.preferredWidth, height: 30))
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
    }

    deinit { timer?.invalidate() }

    /// Plays the scene once (DiscoScene.length), then stops its clock and calls `completion`.
    func play(completion: (() -> Void)? = nil) {
        timer?.invalidate()
        scene.restart()
        framesDrawn = 0
        startedAt = now()
        self.completion = completion
        // 60 fps, and only while it plays. Everything on screen comes from the clock (scene.advance(to:)), never
        // from counting frames, so a slow or late frame changes nothing but smoothness.
        // .common modes: a default-mode timer freezes while a touch is being tracked
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.timerFires += 1; self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        needsDisplay = true
    }

    /// For previews: the running timer's interval (nil = no timer), and how many times it has fired.
    var frameInterval: TimeInterval? { timer?.timeInterval }
    private(set) var timerFires = 0

    /// Stops at once, without calling the completion (the bar is going away anyway).
    func stop() {
        timer?.invalidate(); timer = nil
        completion = nil
    }

    func tick() {
        guard isPlaying else { return }
        if bounds.width > 10 { scene.width = bounds.width }
        scene.advance(to: now() - startedAt)
        needsDisplay = true
        guard scene.finished else { return }
        timer?.invalidate(); timer = nil
        let done = completion
        completion = nil
        done?()
    }

    /// A tap on the bar (it arrives on the release, with its position in the current event): confetti from there.
    @objc private func tapped() {
        guard isPlaying, let e = NSApp.currentEvent else { return }
        var x: CGFloat?
        switch e.type {
        case .leftMouseDown, .leftMouseUp:
            if e.window != nil, e.window === window { x = convert(e.locationInWindow, from: nil).x }
        case .directTouch:
            x = e.allTouches().first.map { $0.location(in: self).x }
        default: break
        }
        if let x { scene.sprinkle(at: x) }
    }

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
        if isPlaying { framesDrawn += 1 }
        DiscoArt.draw(scene, in: bounds, backingScale: window?.backingScaleFactor)
    }

    /// Frames really drawn since play(): the only way to know on the real bar that it was shown (an item too wide for
    /// the bar is silently left out and draws nothing).
    private(set) var framesDrawn = 0
}
