import Cocoa

// ===========================================================================
// Secret words: she types one anywhere on her Mac and the WHOLE bar answers with a ~3 s show (a moment, placement 1,
// like the disco), then her bar comes back. main.swift spots the word and builds `WordScene()`; this file has the
// word list, the three shows and the pieces every celebration shares (the special days in MomentDays.swift use them).
//
//   WordShow             the shows and the words that start them (a whole word, any case, Arabic script too)
//   CelebrationPlan      a show's script: how long it lasts, when the trackpad taps, when confetti flies. Pure data.
//   CelebrationTimeline  the script on a clock it is handed (advance(to:)): each haptic once, the confetti. Pure.
//   CelebrationPlayer    the 60 fps clock: a Timer on the main run loop (.common) only from play() to the end
//   CelebrationScenery   a show's static scenery painted once into a bitmap (never under 2x) and put back every frame
//   CelebrationArt       shared drawing: fireworks, confetti in any colours, captions drawn WHOLE (Arabic joins and
//                        runs right to left), the mug's party hat, hands held, the Lebanese flag and its cedar
//   WordArt              the three shows: a timeline in, pixels out
//   WordScene            the NSButton on the bar
//
// Everything is drawn TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

// MARK: - The words

enum WordShow: String, CaseIterable {
    /// "yalla": a quick dabke line, the doctor leading the mug and two wardrobe mugs, STOMP.
    case dabke
    /// "mabrouk": fireworks over the whole bar.
    case mabrouk
    /// "ahweh": a rakweh pours coffee across the bar into the mug; steam hearts.
    case ahweh

    /// The words that start it, as she would type them: Lebanese Arabizi in lowercase, and Arabic script. Compared
    /// after `normalized` (any case, Arabic diacritics and the tatweel ignored, punctuation around the word dropped).
    var triggers: [String] {
        switch self {
        case .dabke:   return ["yalla", "yallah", "يلا", "يللا"]
        case .mabrouk: return ["mabrouk", "mabrook", "mabruk", "مبروك"]
        case .ahweh:   return ["ahweh", "ahwe", "2ahwe", "2ahweh", "قهوة", "قهوه"]
        }
    }

    /// What the bar says.
    var title: String {
        switch self {
        case .dabke:   return "Yalla! 💃"
        case .mabrouk: return "Mabrouk! 🎉"
        case .ahweh:   return "Ahweh ☕"
        }
    }

    /// Seconds from the first frame to black.
    var length: Double {
        switch self {
        case .dabke:   return 3.3
        case .mabrouk: return 3.0
        case .ahweh:   return 3.4
        }
    }

    /// Every trigger, normalised, to its show.
    static let lookup: [String: WordShow] = {
        var d: [String: WordShow] = [:]
        for s in allCases { for w in s.triggers { d[normalized(w)] = s } }
        return d
    }()

    /// The longest trigger, in characters: a buffer of typed letters never needs more.
    static var longestTrigger: Int { lookup.keys.map { $0.count }.max() ?? 0 }

    /// The show a typed word starts, or nil. The WHOLE word has to be a trigger ("yallas" or "ahwehji" start nothing).
    static func show(for word: String) -> WordShow? { lookup[normalized(word)] }

    /// Lowercase, composed, without Arabic diacritics (harakat, shadda, sukun, the dagger alef) or the tatweel, Persian
    /// yeh and keheh read as Arabic yeh and kaf, and punctuation or spaces around the word dropped ("Yalla!" = yalla).
    static func normalized(_ word: String) -> String {
        let s = word.precomposedStringWithCanonicalMapping.lowercased()
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            switch u.value {
            case 0x064B...0x065F, 0x0670, 0x0640: continue
            case 0x06CC: out.append(Unicode.Scalar(0x064A)!)
            case 0x06A9: out.append(Unicode.Scalar(0x0643)!)
            default: out.append(u)
            }
        }
        return String(out).trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    }
}

// MARK: - The script and its clock (shared by every celebration)

/// A confetti burst in a show's script. Where it comes from is worked out from the bar's width when it fires (the host
/// can widen the view after play()).
struct CelebrationBurst {
    var at: Double
    var count = 26
    var colors: [NSColor]
    var spread: CGFloat = 1
    var origin: (CGFloat) -> CGPoint
}

/// A show's script: how long it lasts, when the trackpad taps (true = firm), when confetti flies. Every cue comes after
/// the first frame (t > 0).
struct CelebrationPlan {
    var length: Double
    var haptics: [(at: Double, firm: Bool)] = []
    var bursts: [CelebrationBurst] = []
}

/// A script played on a clock it is handed: no timer, no view. advance(to:) returns the haptics it crossed, each exactly
/// once and in order, however late or uneven the frames.
final class CelebrationTimeline {
    private(set) var plan = CelebrationPlan(length: 0)
    var width: CGFloat = 988
    var random: () -> CGFloat = { .random(in: 0...1) }
    private(set) var t: Double = 0
    private(set) var confetti: [ConfettiPiece] = []

    var length: Double { plan.length }
    var finished: Bool { t >= plan.length }

    /// A new script, from its start.
    func load(_ p: CelebrationPlan) { plan = p; t = 0; confetti = [] }

    @discardableResult
    func advance(to newT: Double) -> [Bool] {
        let old = t
        guard newT > old else { return [] }
        func crossed(_ x: Double) -> Bool { x > old && x <= newT }
        let felt = plan.haptics.filter { crossed($0.at) }.map { $0.firm }
        for b in plan.bursts where crossed(b.at) {
            confetti += CelebrationArt.confetti(at: b.origin(width), colors: b.colors, count: b.count, spread: b.spread, rand: random)
        }
        // steps of at most a frame, so a late frame throws the confetti no further than frames on time would
        var left = min(newT, plan.length + 2) - old
        while left > 1e-9 {
            let dt = min(left, 1.0 / CelebrationPlayer.fps)
            MascotArt.step(&confetti, dt: CGFloat(dt))
            left -= dt
        }
        t = newT
        return felt
    }
}

/// The clock of a celebration on the bar: a 60 fps Timer on the main run loop in the .common modes (a default-mode
/// timer freezes while a touch is tracked), made by play() and gone at the end or on stop(). Nothing before, nothing
/// after. Every frame is drawn from the seconds since play(), never "one step per tick", so a slow or late frame never
/// slows the show down. The log gets the start, the end and a stop, never a frame.
final class CelebrationPlayer {
    static let fps: Double = 60

    var now: () -> CFTimeInterval = { CACurrentMediaTime() }
    var log: (String) -> Void = { Log.write($0) }
    private(set) var framesDrawn = 0
    var isPlaying: Bool { timer != nil }

    private var timer: Timer?
    private var startedAt: CFTimeInterval = 0
    private var done: (() -> Void)?
    private var step: ((Double) -> Bool)?
    private var feature = ""
    private var width: () -> CGFloat = { 0 }

    /// Starts from the beginning. `step` gets the seconds since play() on every frame and says when the show is over;
    /// then the timer goes and `done` is called, once.
    func play(_ feature: String, length: Double, width: @escaping () -> CGFloat, step: @escaping (Double) -> Bool,
              done: @escaping () -> Void) {
        timer?.invalidate()
        timer = nil
        self.feature = feature
        self.width = width
        self.step = step
        self.done = done
        framesDrawn = 0
        startedAt = now()
        let t = Timer(timeInterval: 1.0 / Self.fps, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        log(String(format: "%@ plays at %d pt, %.1f s", feature, Int(width()), length))
    }

    func tick() {
        guard isPlaying, let step else { return }
        guard step(now() - startedAt) else { return }
        timer?.invalidate()
        timer = nil
        self.step = nil
        let d = done
        done = nil
        log("\(feature) done, \(framesDrawn) frames drawn at \(Int(width())) pt")
        d?()
    }

    /// Now, without `done`. Nothing happens after it.
    func stop() {
        let was = isPlaying
        timer?.invalidate()
        timer = nil
        step = nil
        done = nil
        if was { log("\(feature) stopped after \(framesDrawn) frames") }
    }

    /// The view drew a frame (counted only while it plays: the proof on the real bar that it is on screen).
    func drew() { if isPlaying { framesDrawn += 1 } }

    deinit { timer?.invalidate() }
}

/// A show's static scenery (its wall and whatever on it never moves) painted ONCE into a bitmap and put back on every
/// frame: the wall's gradient alone costs ~0.5 ms a frame across the bar at 2x, putting the bitmap back ~0.03 ms.
/// FULL RESOLUTION: the bitmap has at least 2 device pixels per point whatever the drawing context reports (the Touch
/// Bar is a 2x display, but its context can report 1x: v1.41.1's Two Cities cached at that 1x and came out pixelated),
/// and more when the window or the context has more: max(2, the window's backingScaleFactor, the context's scale). It
/// goes back at its own point size with high-quality interpolation, never stretched up from a smaller bitmap.
/// Each view owns one, so the bitmaps go with the view; the art draws straight in when it is handed none.
final class CelebrationScenery {
    /// The view's window's backingScaleFactor, 0 without a window (the view sets it before every frame).
    var windowScale: CGFloat = 0
    /// How many bitmaps have been painted (previews check that a show paints each of its layers once).
    private(set) var builds = 0

    private struct Layer { let image: CGImage; let rect: NSRect; let scale: CGFloat }
    private var layers: [String: Layer] = [:]

    /// Device pixels per point for a bitmap that will be drawn into `g`: max(2, the window's, the context's).
    static func scale(window: CGFloat, context g: CGContext?) -> CGFloat {
        var s = max(2, window)
        if let m = g?.userSpaceToDeviceSpaceTransform { s = max(s, hypot(m.a, m.b), hypot(m.c, m.d)) }
        return abs(s - s.rounded()) < 0.01 ? s.rounded() : s
    }

    /// Puts layer `key` (covering `r`, top-down) on the bar. It is painted first, with `paint` drawing in the bar's own
    /// top-down coordinates, when it is missing, covers another rect, or is coarser than this context needs.
    func draw(_ key: String, in r: NSRect, paint: () -> Void) {
        guard let g = NSGraphicsContext.current?.cgContext, r.width >= 1, r.height >= 1 else { paint(); return }
        let s = Self.scale(window: windowScale, context: g)
        if layers[key].map({ $0.rect != r || $0.scale < s }) ?? true {
            guard let image = Self.paint(r, scale: s, like: g, paint) else { layers[key] = nil; paint(); return }
            layers[key] = Layer(image: image, rect: r, scale: s)
            builds += 1
        }
        guard let l = layers[key] else { return }
        let w = CGFloat(l.image.width) / l.scale, h = CGFloat(l.image.height) / l.scale     // its own point size
        g.saveGState()
        g.interpolationQuality = .high
        g.translateBy(x: r.minX, y: r.minY + h)              // the bar is top-down; a CGImage is drawn bottom-up
        g.scaleBy(x: 1, y: -1)
        g.draw(l.image, in: CGRect(x: 0, y: 0, width: w, height: h))
        g.restoreGState()
    }

    /// What is cached under `key`: the bitmap and the rect it covers, in points (previews check its resolution).
    func cached(_ key: String) -> (image: CGImage, points: NSRect)? { layers[key].map { ($0.image, $0.rect) } }

    /// `r` painted into a bitmap at `s` pixels per point, in the bar's own colour space when it has an RGB one (so
    /// nothing is converted when it goes back), sRGB otherwise.
    private static func paint(_ r: NSRect, scale s: CGFloat, like g: CGContext, _ paint: () -> Void) -> CGImage? {
        let pw = Int((r.width * s).rounded(.up)), ph = Int((r.height * s).rounded(.up))
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        func bitmap(_ space: CGColorSpace?) -> CGContext? {
            guard let space, space.model == .rgb else { return nil }
            return CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)
        }
        guard let c = bitmap(g.colorSpace) ?? bitmap(CGColorSpace(name: CGColorSpace.sRGB)) else { return nil }
        c.translateBy(x: 0, y: CGFloat(ph))
        c.scaleBy(x: s, y: -s)
        c.translateBy(x: -r.minX, y: -r.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        paint()
        NSGraphicsContext.restoreGraphicsState()
        return c.makeImage()
    }
}

// MARK: - Shared drawing

enum CelebrationArt {

    /// Where everyone stands: the disco's floor line.
    static let ground: CGFloat = DiscoArt.floorTop + 3.6

    static let lebaneseRed   = NSColor(srgbRed: 0.93, green: 0.11, blue: 0.14, alpha: 1)      // #ED1C24
    static let lebaneseGreen = NSColor(srgbRed: 0.00, green: 0.65, blue: 0.32, alpha: 1)      // #00A651
    static let gold          = NSColor(srgbRed: 1.00, green: 0.82, blue: 0.30, alpha: 1)
    static let party: [NSColor] = DiscoArt.colors + [gold, .white]

    static func smooth(_ x: Double) -> CGFloat { let u = CGFloat(min(max(x, 0), 1)); return u * u * (3 - 2 * u) }

    static func backOut(_ x: CGFloat) -> CGFloat {
        let u = min(max(x, 0), 1) - 1
        return 1 + u * u * (2.7 * u + 1.7)
    }

    /// Cheap deterministic noise, 0 ..< 1000.
    static func hash(_ a: Int, _ b: Int, _ c: Int) -> Int {
        var h = UInt32(truncatingIfNeeded: a &* 73856093 ^ b &* 19349663 ^ c &* 83492791)
        h ^= h >> 13; h = h &* 0x5bd1e995; h ^= h >> 15
        return Int(h % 1000)
    }

    static func unit(_ a: Int, _ b: Int, _ c: Int) -> CGFloat { CGFloat(hash(a, b, c)) / 1000 }

    /// Scenery that never moves: from the view's cache when there is one, painted straight in when there is none.
    static func scenery(_ cache: CelebrationScenery?, _ key: String, in r: NSRect, _ paint: () -> Void) {
        if let cache { cache.draw(key, in: r, paint: paint) } else { paint() }
    }

    /// A wall of colour, top to bottom.
    static func wall(_ top: NSColor, _ bottom: NSColor, in r: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [top.cgColor, bottom.cgColor] as CFArray,
                              locations: [0, 1])!
        g.saveGState()
        g.clip(to: r)
        g.drawLinearGradient(grad, start: CGPoint(x: 0, y: r.minY), end: CGPoint(x: 0, y: r.maxY),
                             options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        g.restoreGState()
    }

    /// A few stars twinkling across the top two thirds of the bar.
    static func stars(width w: CGFloat, t: Double, alpha: CGFloat = 1) {
        let gap: CGFloat = 23
        for i in 0..<Int(w / gap) {
            let x = (CGFloat(i) + unit(i, 1, 3)) * gap, y = 1.5 + unit(i, 2, 5) * 17
            let tw = 0.45 + 0.55 * CGFloat(0.5 + 0.5 * sin(t * (1.5 + 2 * Double(unit(i, 4, 1))) + Double(i)))
            let r: CGFloat = unit(i, 7, 7) > 0.8 ? 0.75 : 0.5
            NSColor.white.withAlphaComponent(0.7 * tw * alpha).setFill()
            NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)).fill()
        }
    }

    /// In from the bar's black, and back out to it at the end.
    static func fade(t: Double, length: Double, in r: NSRect, fadeIn: Double = 0.25, fadeOut: Double = 0.4) {
        let shade = max(1 - smooth(t / fadeIn), smooth((t - (length - fadeOut)) / fadeOut))
        guard shade > 0.002 else { return }
        NSColor.black.withAlphaComponent(min(1, shade)).setFill()
        NSBezierPath(rect: r).fill()
    }

    // MARK: Confetti

    /// MascotArt's burst, in any colours and any number.
    static func confetti(at p: CGPoint, colors: [NSColor], count: Int, spread: CGFloat = 1, rand: () -> CGFloat) -> [ConfettiPiece] {
        (0..<count).map { i in
            ConfettiPiece(x: p.x + (rand() - 0.5) * 10, y: p.y,
                          vx: (rand() - 0.5) * 260 * spread, vy: -(15 + rand() * 30),
                          rot: rand() * 6.28, vrot: (rand() - 0.5) * 16,
                          color: colors[i % colors.count], size: 2.2 + rand() * 1.6)
        }
    }

    // MARK: Fireworks

    struct Rocket {
        var at: Double              // launch, seconds into the show
        var x: CGFloat              // where along the bar, 0 ... 1
        var top: CGFloat            // where it bursts, points from the top
        var color: NSColor
        var sparks = 22
        var reach: CGFloat = 1      // how far the sparks fly
    }

    static let climb = 0.38, sparkLife = 1.35

    /// Rockets climb from the floor and burst, the sparks spreading wide (the bar is wide, not tall) and falling.
    /// The disco's fireworks (its own are private to it), with the colours and the timing given.
    static func drawFireworks(_ rockets: [Rocket], t: Double, width w: CGFloat, floor: CGFloat = 26) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.setBlendMode(.plusLighter)
        for (i, r) in rockets.enumerated() {
            let age = t - r.at
            guard age > 0, age < climb + sparkLife else { continue }
            let x = r.x * w, top = r.top, c = r.color
            if age < climb {
                let k = CGFloat(age / climb), y = floor - (floor - top) * (1 - (1 - k) * (1 - k))
                let trail = NSBezierPath()
                trail.move(to: NSPoint(x: x, y: y + 6)); trail.line(to: NSPoint(x: x, y: y))
                c.withAlphaComponent(0.5).setStroke(); trail.lineWidth = 1; trail.stroke()
                NSColor.white.setFill(); NSBezierPath(ovalIn: NSRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8)).fill()
                continue
            }
            let a = age - climb
            let fade = CGFloat(1 - a / sparkLife)
            if a < 0.16 {                                                   // the bang
                let flash = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                       colors: [NSColor.white.withAlphaComponent(0.9 * (1 - a / 0.16)).cgColor,
                                                c.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
                g.drawRadialGradient(flash, startCenter: CGPoint(x: x, y: top), startRadius: 0,
                                     endCenter: CGPoint(x: x, y: top), endRadius: 9, options: [])
            }
            let head = c.blended(withFraction: 0.5, of: .white) ?? c
            // up to ~120 sparks a frame: straight into Core Graphics (an NSBezierPath and an NSColor per spark cost a
            // third more), still one stroke and one dot per spark (they add up where they cross), at NSBezierPath's
            // flatness so the round ends come out the same
            g.setStrokeColor(c.withAlphaComponent(0.85 * fade).cgColor)
            g.setFillColor(head.withAlphaComponent(fade).cgColor)
            g.setLineWidth(1.3)
            g.setLineCap(.round)
            g.setFlatness(NSBezierPath.defaultFlatness)
            for j in 0..<r.sparks {
                let ang = Double(j) / Double(r.sparks) * 2 * .pi + Double(i) * 0.7
                let v = (30 + 14 * unit(i, j, 7)) * r.reach
                func at(_ s: Double) -> NSPoint {
                    let s = max(0, s)
                    return NSPoint(x: x + CGFloat(cos(ang)) * v * CGFloat(s),
                                   y: top + CGFloat(sin(ang)) * v * 0.45 * CGFloat(s) + 16 * CGFloat(s * s))
                }
                let p = at(a), q = at(a - 0.12)
                g.move(to: q); g.addLine(to: p); g.strokePath()
                g.fillEllipse(in: CGRect(x: p.x - 1.1, y: p.y - 1.1, width: 2.2, height: 2.2))
            }
        }
        g.restoreGState()
    }

    // MARK: Captions

    /// The biggest font from `size` down to `minSize` (half a point at a time) that fits `text` in `room` points.
    static func font(for text: String, room: CGFloat, size: CGFloat = 12.5, minSize: CGFloat = 9.5,
                     weight: NSFont.Weight = .semibold) -> NSFont {
        var s = size
        var f = NSFont.systemFont(ofSize: s, weight: weight)
        while s > minSize, lineWidth(text, f) > room {
            s -= 0.5
            f = NSFont.systemFont(ofSize: s, weight: weight)
        }
        return f
    }

    static func lineWidth(_ text: String, _ font: NSFont) -> CGFloat {
        NSAttributedString(string: text, attributes: [.font: font]).size().width
    }

    /// Where a caption's pill goes: centred in `lane`, as wide as its line (never wider than the lane), 19 pt tall.
    static func pill(_ text: String, font: NSFont, centredIn lane: NSRect) -> NSRect {
        let pw = min(lineWidth(text, font) + 14, lane.width)
        return NSRect(x: (lane.midX - pw / 2).rounded(), y: 5, width: pw.rounded(), height: 19)
    }

    /// A caption: a dark pill with a coloured rim and the line in it, popping in over 0.35 s from `age` 0. `bounce`
    /// swells it (on a beat), `slide` moves a line too long for its pill along (toward its start).
    static func drawCaption(_ text: String, font: NSFont, in r: NSRect, rim: NSColor, age: Double, fade: CGFloat = 1,
                            bounce: CGFloat = 0, slide: CGFloat = 0) {
        guard fade > 0.01, age >= 0, let g = NSGraphicsContext.current?.cgContext else { return }
        let pop = CGFloat(min(age / 0.35, 1))
        let k = (0.6 + 0.4 * backOut(pop)) * (1 + bounce)
        g.saveGState()
        g.translateBy(x: r.midX, y: r.midY); g.scaleBy(x: k, y: k); g.translateBy(x: -r.midX, y: -r.midY)
        g.setAlpha(min(1, pop * 1.5) * fade)
        g.beginTransparencyLayer(auxiliaryInfo: nil)
        let box = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        NSColor.black.withAlphaComponent(0.74).setFill(); box.fill()
        rim.withAlphaComponent(0.95).setStroke(); box.lineWidth = 1; box.stroke()
        drawLine(text, font: font, color: .white, in: r.insetBy(dx: 7, dy: 0), slide: slide)
        g.endTransparencyLayer()
        g.restoreGState()
    }

    /// One line, drawn WHOLE as an attributed string (never a character at a time), so Arabic joins and runs right to
    /// left. Centred in `lane` if it fits; otherwise it starts at its beginning (the left end for English, the right
    /// end for a mostly right-to-left line) and `slide` moves it along, clipped to the lane.
    static func drawLine(_ text: String, font: NSFont, color: NSColor, in lane: NSRect, slide: CGFloat = 0) {
        let rtl = ECGGreetingView.isRightToLeft(text)
        let para = NSMutableParagraphStyle()
        para.baseWritingDirection = rtl ? .rightToLeft : .leftToRight
        let s = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: para])
        let w = s.size().width
        let over = max(0, w - lane.width)
        let sl = min(max(slide, 0), over)
        let x = over == 0 ? lane.midX - w / 2 : (rtl ? lane.maxX - w + sl : lane.minX - sl)
        let y = lane.midY + font.capHeight / 2 - font.ascender
        NSGraphicsContext.saveGraphicsState()
        if over > 0 { NSBezierPath(rect: lane).addClip() }
        s.draw(at: NSPoint(x: x, y: y))
        NSGraphicsContext.restoreGraphicsState()
    }

    /// How far a line overflows a pill's text lane (0 if it fits).
    static func overflow(_ text: String, font: NSFont, pill r: NSRect) -> CGFloat {
        max(0, lineWidth(text, font) - (r.width - 14))
    }

    // MARK: The mug's party hat

    /// A striped cone on the mug's rim, tipped to the left (a wisp of steam still shows), in the mug's own space: the
    /// same transform MascotArt.draw and the disco's shades use. Hats from the wardrobe come off for it.
    static func drawPartyHat(pose: MascotPose, feet: CGPoint, height h: CGFloat,
                             color: NSColor = NSColor(srgbRed: 0.45, green: 0.80, blue: 1.0, alpha: 1),
                             stripe: NSColor = NSColor(srgbRed: 1.0, green: 0.88, blue: 0.30, alpha: 1)) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let k = h / 17
        g.saveGState()
        g.translateBy(x: feet.x + pose.jitter, y: feet.y - pose.lift)
        g.scaleBy(x: (1 + 0.2 * pose.squash) * k, y: (1 - 0.2 * pose.squash) * k)
        g.translateBy(x: -2.1 - 2.4, y: -14.2)
        g.rotate(by: -0.26)
        let cone = NSBezierPath()
        cone.move(to: NSPoint(x: -3.7, y: 0)); cone.line(to: NSPoint(x: 0, y: -8.0)); cone.line(to: NSPoint(x: 3.7, y: 0))
        cone.curve(to: NSPoint(x: -3.7, y: 0), controlPoint1: NSPoint(x: 1.6, y: 1.1), controlPoint2: NSPoint(x: -1.6, y: 1.1))
        cone.close()
        cone.lineJoinStyle = .round
        NSColor.white.withAlphaComponent(0.25).setStroke(); cone.lineWidth = 1.6; cone.stroke()
        color.setFill(); cone.fill()
        NSGraphicsContext.saveGraphicsState()
        cone.addClip()
        stripe.setFill()
        for y in [CGFloat(-5.9), -3.0] { NSBezierPath(rect: NSRect(x: -4, y: y, width: 8, height: 1.3)).fill() }
        NSGraphicsContext.restoreGraphicsState()
        MascotArt.mugEdge.setStroke(); cone.lineWidth = 0.6; cone.stroke()
        let pom = NSBezierPath(ovalIn: NSRect(x: -1.4, y: -9.5, width: 2.8, height: 2.8))
        NSColor.white.setFill(); pom.fill()
        MascotArt.mugEdge.setStroke(); pom.lineWidth = 0.5; pom.stroke()
        g.restoreGState()
    }

    /// A pose wearing what she has on, minus a wardrobe hat when a party hat goes on instead.
    static func dressed(_ p: MascotPose, outfit: MugOutfit, headphones: Bool, partyHat: Bool) -> MascotPose {
        var q = p
        q.outfit = partyHat && outfit.coversCup ? .none : outfit
        q.headphones = headphones && !partyHat
        return q
    }

    // MARK: Holding hands

    /// Two dancers' hands joined: a short arm from each, meeting in the middle (the disco's line, which keeps its own private).
    static func holdHands(_ a: CGPoint, _ b: CGPoint, scale k: CGFloat) {
        let mid = CGPoint(x: (a.x + b.x) / 2, y: max(a.y, b.y) + 1.2)
        let arm = NSBezierPath()
        arm.move(to: a)
        arm.curve(to: b, controlPoint1: NSPoint(x: a.x - 2, y: mid.y), controlPoint2: NSPoint(x: b.x + 2, y: mid.y))
        arm.lineCapStyle = .round
        MascotArt.mugEdge.setStroke(); arm.lineWidth = 3.0 * k + 0.4; arm.stroke()
        NSColor(srgbRed: 0.96, green: 0.88, blue: 0.76, alpha: 1).setStroke(); arm.lineWidth = 1.8 * k + 0.2; arm.stroke()
    }

    /// Where a mug of height `h` standing at `feet` (with this pose) holds a hand: its handle (+1) or its other side (-1).
    static func mugHand(_ side: CGFloat, feet: CGPoint, height h: CGFloat, pose: MascotPose) -> CGPoint {
        let k = h / 17
        return CGPoint(x: feet.x + (side > 0 ? 7.0 : -9.5) * k, y: feet.y - pose.lift - 0.5 * h)
    }

    // MARK: The Lebanese flag

    /// Red, white, red (the white twice as tall as each red), the green cedar in the middle of the white touching both
    /// reds, as wide as it is tall. Waving: the cloth ripples from the hoist (left, still) to the fly, with light and
    /// shade on the folds. `grow` 0 ... 1 grows the cedar in (trunk, then the tiers from the bottom up); `unfurl` 0 ... 1
    /// is how much of the cloth is out (from the hoist).
    static func drawLebaneseFlag(in r: NSRect, t: Double, wave amp: CGFloat, grow: CGFloat = 1, unfurl: CGFloat = 1) {
        guard r.width > 2, unfurl > 0.001, let g = NSGraphicsContext.current?.cgContext else { return }
        let lambda = min(160, max(10, r.width / 1.3))
        func phase(_ x: CGFloat) -> Double { Double((x - r.minX) / lambda) * 2 * .pi - t * 2 * .pi * 1.1 }
        func dy(_ x: CGFloat) -> CGFloat {
            let u = min(max((x - r.minX) / r.width, 0), 1)
            return amp * CGFloat(sin(phase(x))) * CGFloat(pow(Double(u), 0.6))
        }
        let right = r.minX + r.width * min(1, unfurl)
        let step = max(1, min(3, r.width / 24))
        var xs: [CGFloat] = []
        var x = r.minX
        while x < right { xs.append(x); x += step }
        xs.append(right)
        func band(_ a: CGFloat, _ b: CGFloat) -> NSBezierPath {
            let p = NSBezierPath()
            for (i, x) in xs.enumerated() {
                let pt = NSPoint(x: x, y: r.minY + r.height * a + dy(x))
                if i == 0 { p.move(to: pt) } else { p.line(to: pt) }
            }
            for x in xs.reversed() { p.line(to: NSPoint(x: x, y: r.minY + r.height * b + dy(x))) }
            p.close()
            return p
        }
        let cloth = band(0, 1)
        lebaneseRed.setFill(); cloth.fill()             // all red, then the white on top: no seam between them
        NSColor.white.setFill(); band(0.25, 0.75).fill()

        g.saveGState()
        cloth.addClip()
        // the cedar rides the cloth
        let cx = r.midX
        if cx < right - 1 {
            let s = r.height * 0.5
            drawCedar(top: CGPoint(x: cx, y: r.minY + r.height * 0.25 + dy(cx)), size: s, grow: grow)
        }
        // light and shade on the folds: a strip every few points (~330 across the whole bar), so straight into Core
        // Graphics (an NSColor and an NSBezierPath per strip cost ~0.5 ms a frame more), the same colours and rects
        for i in 0..<(xs.count - 1) {
            let xm = (xs[i] + xs[i + 1]) / 2
            let l = CGFloat(cos(phase(xm))) * min(1, amp / 1.2)
            g.setFillColor(l > 0 ? foldLight : foldShade)
            g.setAlpha(l > 0 ? 0.10 * l : 0.11 * -l)
            g.fill(CGRect(x: xs[i], y: r.minY - amp - 1, width: xs[i + 1] - xs[i] + 0.05, height: r.height + 2 * amp + 2))
        }
        g.restoreGState()
    }

    private static let foldLight = NSColor.white.cgColor, foldShade = NSColor.black.cgColor

    static let cedarGreen = NSColor(srgbRed: 0.00, green: 0.65, blue: 0.32, alpha: 1)

    /// The flag's cedar, `size` tall and as wide, its top at `top`: a short trunk under five tiers of branches laid like
    /// roofs (a peak, the tips hanging down at the sides, the underside arched), widest at the bottom, all one green, a
    /// thin white line under each tier so the layers read. `grow` 0 ... 1: the trunk first, then each tier springs out
    /// from the bottom up.
    static func drawCedar(top: CGPoint, size s: CGFloat, grow: CGFloat) {
        guard grow > 0, let g = NSGraphicsContext.current?.cgContext else { return }
        // unit cedar: x -0.5 ... 0.5, y 0 (top) ... 1 (bottom)
        let trunkK = smooth(Double(grow / 0.14))
        if trunkK > 0 {
            cedarGreen.setFill()
            let th = 0.24 * trunkK
            NSBezierPath(rect: NSRect(x: top.x - 0.06 * s, y: top.y + (1 - th) * s, width: 0.12 * s, height: th * s)).fill()
        }
        let tiers: [(top: CGFloat, bottom: CGFloat, half: CGFloat)] = [
            (0.50, 0.88, 0.50), (0.37, 0.70, 0.41), (0.24, 0.54, 0.32), (0.12, 0.39, 0.23), (0.00, 0.24, 0.14)]
        for (i, tr) in tiers.enumerated() {
            let start = 0.10 + 0.15 * CGFloat(i)
            let k = backOut((grow - start) / 0.3)
            guard k > 0.001 else { continue }
            let h = (tr.bottom - tr.top) * s, hw = tr.half * s
            g.saveGState()
            g.translateBy(x: top.x, y: top.y + tr.bottom * s)            // it springs out from the middle of its bottom
            g.scaleBy(x: k, y: min(k, 1.15))
            let p = NSBezierPath()
            p.move(to: NSPoint(x: 0, y: -h))                                            // the peak
            p.curve(to: NSPoint(x: hw, y: 0), controlPoint1: NSPoint(x: 0.30 * hw, y: -0.80 * h),
                    controlPoint2: NSPoint(x: 0.78 * hw, y: -0.42 * h))                 // down to the right tip
            p.curve(to: NSPoint(x: -hw, y: 0), controlPoint1: NSPoint(x: 0.45 * hw, y: -0.30 * h),
                    controlPoint2: NSPoint(x: -0.45 * hw, y: -0.30 * h))                // the arched underside
            p.curve(to: NSPoint(x: 0, y: -h), controlPoint1: NSPoint(x: -0.78 * hw, y: -0.42 * h),
                    controlPoint2: NSPoint(x: -0.30 * hw, y: -0.80 * h))
            p.close()
            cedarGreen.setFill(); p.fill()
            if i > 0 {
                let under = NSBezierPath()
                under.move(to: NSPoint(x: hw * 0.92, y: -0.06 * h))
                under.curve(to: NSPoint(x: -hw * 0.92, y: -0.06 * h), controlPoint1: NSPoint(x: 0.45 * hw, y: -0.30 * h),
                            controlPoint2: NSPoint(x: -0.45 * hw, y: -0.30 * h))
                NSColor.white.withAlphaComponent(0.85).setStroke()
                under.lineWidth = max(0.45, 0.04 * s); under.lineCapStyle = .round; under.stroke()
            }
            g.restoreGState()
        }
    }

    /// A little flag on a stick, held up in a hand.
    static func drawHandFlag(at hand: CGPoint, t: Double) {
        let top = CGPoint(x: hand.x + 0.5, y: hand.y - 8.5)
        let stick = NSBezierPath()
        stick.move(to: NSPoint(x: hand.x, y: hand.y + 0.5)); stick.line(to: top)
        stick.lineCapStyle = .round
        NSColor(srgbRed: 0.45, green: 0.28, blue: 0.15, alpha: 1).setStroke(); stick.lineWidth = 0.9; stick.stroke()
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.translateBy(x: top.x, y: 0); g.scaleBy(x: -1, y: 1)                    // the cloth flies out to the left
        drawLebaneseFlag(in: NSRect(x: 0.3, y: top.y, width: 7.5, height: 5), t: t * 1.4, wave: 0.55)
        g.restoreGState()
    }
}

// MARK: - The three shows

enum WordArt {

    static let height: CGFloat = 30

    // MARK: Scripts

    static func plan(_ show: WordShow) -> CelebrationPlan {
        switch show {
        case .dabke:
            var p = CelebrationPlan(length: show.length)
            for i in 0..<dabkeBeats {
                let step = i % 4
                if step == 3 { p.haptics.append((dabkeBeatTime(i), true)) }            // STOMP
                else if step == 0 { p.haptics.append((dabkeBeatTime(i), false)) }
            }
            p.bursts.append(CelebrationBurst(at: 0.32, count: 22, colors: DiscoArt.warm, spread: 0.8) { w in
                let r = dabkeCard(width: w).rect
                return CGPoint(x: r.midX, y: r.minY)
            })
            return p
        case .mabrouk:
            var p = CelebrationPlan(length: show.length)
            p.haptics = [(mabroukPop, true), (1.05, false), (1.75, false)]
            for f in [0.18, 0.82] as [CGFloat] {
                p.bursts.append(CelebrationBurst(at: mabroukPop, count: 26, colors: CelebrationArt.party) { w in
                    let r = mabroukCard(width: w).rect
                    return CGPoint(x: r.minX + r.width * f, y: r.minY)
                })
            }
            return p
        case .ahweh:
            var p = CelebrationPlan(length: show.length)
            p.haptics = [(ahwehLand, false), (ahwehStop + 0.45, false)]
            p.bursts.append(CelebrationBurst(at: 0.40, count: 16, colors: [CelebrationArt.gold, .white,
                                                                             NSColor(srgbRed: 1, green: 0.6, blue: 0.72, alpha: 1)],
                                             spread: 0.6) { w in
                let r = ahwehCard(width: w).rect
                return CGPoint(x: r.midX, y: r.minY)
            })
            return p
        }
    }

    /// A frame of `show` at the timeline's time. `scenery` caches what never moves (the view passes its own; without
    /// one everything is painted straight in, the same picture).
    static func draw(_ show: WordShow, _ tl: CelebrationTimeline, outfit: MugOutfit, headphones: Bool, in b: NSRect,
                     scenery: CelebrationScenery? = nil) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.translateBy(x: b.minX, y: b.minY)
        let r = NSRect(x: 0, y: 0, width: b.width, height: b.height)
        NSBezierPath(rect: r).addClip()
        switch show {
        case .dabke:   drawDabke(tl, outfit: outfit, headphones: headphones, in: r, scenery: scenery)
        case .mabrouk: drawMabrouk(tl, outfit: outfit, headphones: headphones, in: r, scenery: scenery)
        case .ahweh:   drawAhweh(tl, outfit: outfit, headphones: headphones, in: r, scenery: scenery)
        }
        MascotArt.drawConfetti(tl.confetti)
        CelebrationArt.fade(t: tl.t, length: tl.length, in: r)
        g.restoreGState()
    }

    // MARK: Yalla: the dabke

    static let dabkeFirstBeat = 0.30, dabkeBeatLength = 0.36, dabkeBeats = 8

    static func dabkeBeatTime(_ i: Int) -> Double { dabkeFirstBeat + Double(i) * dabkeBeatLength }

    /// Which beat (-1 before the first) and how far through it.
    static func dabkeBeat(_ t: Double) -> (index: Int, phase: CGFloat) {
        guard t >= dabkeFirstBeat else { return (-1, 0) }
        let x = (t - dabkeFirstBeat) / dabkeBeatLength
        let i = min(Int(x), dabkeBeats - 1)
        return (i, CGFloat(min(x - Double(i), 1)))
    }

    /// Where the doctor leads from, and how far the line has stepped along by `t` (a few points on each step).
    static func dabkeHead(width w: CGFloat, t: Double) -> CGFloat {
        let start = (w * 0.16).rounded() + 66
        let (beat, u) = dabkeBeat(t)
        guard beat >= 0 else { return start }
        let stepsDone = (0..<beat).filter { $0 % 4 < 2 }.count
        let moving: CGFloat = beat % 4 < 2 ? CelebrationArt.smooth(Double(u) / 0.8) : 0
        return start + 13 * (CGFloat(stepsDone) + moving)
    }

    static func dabkeCard(width w: CGFloat) -> (rect: NSRect, font: NSFont) {
        let lineEnd = (w * 0.16).rounded() + 66 + 13 * 4 + 16
        let lane = NSRect(x: lineEnd + 30, y: 0, width: max(80, w - 12 - lineEnd - 30), height: height)
        let f = CelebrationArt.font(for: WordShow.dabke.title, room: lane.width - 14, size: 13.5)
        return (CelebrationArt.pill(WordShow.dabke.title, font: f, centredIn: lane), f)
    }

    private static func drawDabke(_ tl: CelebrationTimeline, outfit: MugOutfit, headphones: Bool, in r: NSRect,
                                  scenery: CelebrationScenery?) {
        let w = r.width, t = tl.t
        let (beat, u) = dabkeBeat(t)
        let step = beat < 0 ? -1 : beat % 4                      // 0 step, 1 step, 2 kick, 3 STOMP
        let ground = CelebrationArt.ground
        // a wedding: a warm wall, a wooden floor, lights strung along the whole bar flashing on the beat (the wall, the
        // wire and the floor never move; the bulbs hang well clear of the floor, so they go on after it)
        CelebrationArt.scenery(scenery, "dabke", in: r) {
            CelebrationArt.wall(NSColor(srgbRed: 0.17, green: 0.05, blue: 0.06, alpha: 1),
                                NSColor(srgbRed: 0.09, green: 0.02, blue: 0.04, alpha: 1), in: r)
            drawLightWire(width: w)
            drawBoards(width: w, top: ground - 1.6, height: r.height)
        }
        drawBulbs(width: w, beat: beat, phase: u, palette: DiscoArt.warm)

        let head = dabkeHead(width: w, t: t)
        // the line: the doctor, the mug in its own outfit, two of her wardrobe holding on behind
        let friends = MugOutfit.allCases.filter { $0 != .none && $0 != .headphones && $0 != outfit && $0 != .surgeon }.prefix(2)
        var line: [(x: CGFloat, h: CGFloat, outfit: MugOutfit, phones: Bool)] = [(head - 25, 17, outfit, headphones)]
        for (i, o) in friends.enumerated() { line.append((head - 52 - 22 * CGFloat(i), 12, o, false)) }

        func pose(_ i: Int, _ m: (x: CGFloat, h: CGFloat, outfit: MugOutfit, phones: Bool)) -> MascotPose {
            var p = MascotPose()
            p.outfit = m.outfit
            p.headphones = m.phones
            guard beat >= 0 else { p.mood = .happy; return p }
            let v = max(0, min(1, u - CGFloat(i) * 0.05))        // a ripple down the line
            p.mood = step == 3 ? .excited : .happy
            switch step {
            case 3:  if v < 0.25 { p.squash = 0.55 * (1 - v / 0.25) }
            case 2:  p.lift = 3.0 * sin(.pi * v); p.squash = -0.2 * sin(.pi * v)
            default: p.lift = 1.4 * sin(.pi * v)
            }
            return p
        }
        let poses = line.enumerated().map { pose($0.offset, $0.element) }

        // a STOMP: the floor flashes under the line, a ripple runs out along the boards both ways, dust at every foot
        if step == 3 && u < 0.6 {
            let a = 1 - u / 0.6
            let left = (line.last?.x ?? head) - 12, right = head + 10
            NSColor.white.withAlphaComponent(0.32 * a).setFill()
            NSBezierPath(rect: NSRect(x: left, y: ground - 1.6, width: right - left, height: 2.6)).fill()
            let reach = 700 * CGFloat(Double(u) * dabkeBeatLength)
            for side in [-1.0, 1.0] as [CGFloat] {
                let x = side < 0 ? left - reach : right + reach
                let ripple = NSBezierPath(roundedRect: NSRect(x: x - 14, y: ground - 1.9, width: 28, height: 2.0), xRadius: 1, yRadius: 1)
                DiscoArt.warm[0].withAlphaComponent(0.85 * a).setFill(); ripple.fill()
            }
            for f in line.map({ $0.x }) + [head] {
                let rr = 1 + 3.2 * u / 0.6
                NSColor(white: 0.88, alpha: 0.55 * a).setFill()
                for dx in [-6.0, 6.0] as [CGFloat] {
                    NSBezierPath(ovalIn: NSRect(x: f + dx - rr, y: ground - rr * 0.6, width: 2 * rr, height: rr * 1.2)).fill()
                }
            }
        }
        // the doctor leads with her handkerchief; the mugs hold hands behind her
        let lead = DoctorArt.drawDancer(.dabkeLead, x: head, feet: ground, t: t, beat: max(beat, 0), phase: u)
        var front = lead
        for (i, m) in line.enumerated() {
            let feet = CGPoint(x: m.x, y: ground)
            let handle = CelebrationArt.mugHand(1, feet: feet, height: m.h, pose: poses[i])
            if abs(front.x - handle.x) < 16 { CelebrationArt.holdHands(front, handle, scale: m.h / 17) }
            front = CelebrationArt.mugHand(-1, feet: feet, height: m.h, pose: poses[i])
        }
        for (i, m) in line.enumerated().reversed() { MascotArt.draw(poses[i], feet: CGPoint(x: m.x, y: ground), height: m.h) }

        // "Yalla! 💃", swelling on every STOMP
        let (card, font) = dabkeCard(width: w)
        let swell: CGFloat = step == 3 ? 0.12 * max(0, 1 - u / 0.35) : 0
        CelebrationArt.drawCaption(WordShow.dabke.title, font: font, in: card, rim: DiscoArt.warm[0], age: t - 0.18, bounce: swell)
    }

    /// Bulbs on a wire scalloped across the whole bar; on every beat the other half of them light up.
    static func drawStringLights(width w: CGFloat, beat: Int, phase: CGFloat, palette: [NSColor]) {
        drawLightWire(width: w)
        drawBulbs(width: w, beat: beat, phase: phase, palette: palette)
    }

    static let lightSpan: CGFloat = 96, lightGap: CGFloat = 16

    static func lightWireY(_ x: CGFloat) -> CGFloat { 1.2 + 2.6 * (0.5 - 0.5 * cos(2 * .pi * x / lightSpan)) }

    /// The string lights' wire (it never moves).
    static func drawLightWire(width w: CGFloat) {
        let wire = NSBezierPath()
        var x: CGFloat = 0
        wire.move(to: NSPoint(x: 0, y: lightWireY(0)))
        while x < w { x += 3; wire.line(to: NSPoint(x: x, y: lightWireY(x))) }
        NSColor(white: 0.05, alpha: 0.9).setStroke(); wire.lineWidth = 0.7; wire.stroke()
    }

    /// The bulbs on the wire, lit by the beat: ~60 of them in a few colours and two states, so one path per colour and
    /// state (each glow is 8 pt wide and they hang 16 pt apart: nothing overlaps, the picture is the same as drawing them
    /// one by one, at a fraction of the cost).
    static func drawBulbs(width w: CGFloat, beat: Int, phase: CGFloat, palette: [NSColor]) {
        guard !palette.isEmpty else { return }
        let glows = (0..<palette.count * 2).map { _ in NSBezierPath() }       // [colour * 2 + lit]
        let bulbs = (0..<palette.count * 2).map { _ in NSBezierPath() }
        var i = 0
        var x = lightGap / 2
        while x < w {
            let on = beat < 0 ? true : (i + beat) % 2 == 0
            let k = (i % palette.count) * 2 + (on ? 1 : 0)
            let y = lightWireY(x) + 2.4
            glows[k].appendOval(in: NSRect(x: x - 4, y: y - 4, width: 8, height: 8))
            bulbs[k].appendOval(in: NSRect(x: x - 1.5, y: y - 1.5, width: 3, height: 3.4))
            i += 1
            x += lightGap
        }
        let lit: CGFloat = beat < 0 ? 0.8 : 1 - 0.4 * phase
        for k in glows.indices where !glows[k].isEmpty {
            palette[k / 2].withAlphaComponent(0.22 * (k % 2 == 1 ? lit : 0.25)).setFill()
            glows[k].fill()
        }
        for k in bulbs.indices where !bulbs[k].isEmpty {
            palette[k / 2].withAlphaComponent(max(0.35, k % 2 == 1 ? lit : 0.25)).setFill()
            bulbs[k].fill()
        }
    }

    /// A wooden floor from `top` down to the bottom of the bar.
    static func drawBoards(width w: CGFloat, top: CGFloat, height h: CGFloat) {
        NSColor(srgbRed: 0.36, green: 0.19, blue: 0.09, alpha: 1).setFill()
        NSBezierPath(rect: NSRect(x: 0, y: top, width: w, height: h - top)).fill()
        NSColor(srgbRed: 0.55, green: 0.32, blue: 0.16, alpha: 1).setFill()
        NSBezierPath(rect: NSRect(x: 0, y: top, width: w, height: 0.8)).fill()
        NSColor(srgbRed: 0.20, green: 0.10, blue: 0.05, alpha: 1).setFill()
        var x: CGFloat = 11
        while x < w { NSBezierPath(rect: NSRect(x: x, y: top + 0.8, width: 0.6, height: h - top)).fill(); x += 31 }
    }

    // MARK: Mabrouk: fireworks

    static let mabroukPop = 0.30

    static func mabroukCard(width w: CGFloat) -> (rect: NSRect, font: NSFont) {
        let lane = NSRect(x: w / 2 - 110, y: 0, width: 220, height: height)
        let f = CelebrationArt.font(for: WordShow.mabrouk.title, room: lane.width - 14, size: 14)
        return (CelebrationArt.pill(WordShow.mabrouk.title, font: f, centredIn: lane), f)
    }

    static func mabroukRockets() -> [CelebrationArt.Rocket] {
        let xs: [CGFloat] = [0.07, 0.93, 0.27, 0.73, 0.16, 0.84, 0.38, 0.62, 0.04, 0.96, 0.22, 0.78]
        return xs.enumerated().map { i, x in
            CelebrationArt.Rocket(at: 0.02 + 0.19 * Double(i), x: x, top: 6 + CGFloat(i % 3) * 2.4,
                                  color: CelebrationArt.party[i % CelebrationArt.party.count], sparks: 24,
                                  reach: 1.0 + 0.15 * CGFloat(i % 2))
        }
    }

    private static func drawMabrouk(_ tl: CelebrationTimeline, outfit: MugOutfit, headphones: Bool, in r: NSRect,
                                    scenery: CelebrationScenery?) {
        let w = r.width, t = tl.t, ground = CelebrationArt.ground
        CelebrationArt.scenery(scenery, "mabrouk", in: r) {
            CelebrationArt.wall(NSColor(srgbRed: 0.02, green: 0.02, blue: 0.09, alpha: 1),
                                NSColor(srgbRed: 0.08, green: 0.04, blue: 0.17, alpha: 1), in: r)
        }
        CelebrationArt.stars(width: w, t: t)
        CelebrationArt.drawFireworks(mabroukRockets(), t: t, width: w)

        // the mug and the doctor cheer either side of the word
        let (card, font) = mabroukCard(width: w)
        let beatT = max(0, t - mabroukPop), u = CGFloat((beatT / 0.4).truncatingRemainder(dividingBy: 1)), n = Int(beatT / 0.4)
        var p = MascotPose()
        p.mood = t < mabroukPop ? .surprised : .excited
        p.look = t < mabroukPop ? 1 : 0
        if t >= mabroukPop {
            p.lift = 2.6 * sin(.pi * u)
            p.squash = u < 0.12 ? 0.3 * (1 - u / 0.12) : -0.12 * sin(.pi * u)
            p.wave = CGPoint(x: 1, y: sin(u * 2 * .pi))
        }
        let mugX = card.minX - 22
        MascotArt.draw(CelebrationArt.dressed(p, outfit: outfit, headphones: headphones, partyHat: false),
                       feet: CGPoint(x: mugX, y: ground), height: 17)
        DoctorArt.drawDancer(t < mabroukPop ? .disco : .cheer, x: card.maxX + 20, feet: ground, t: t, beat: n, phase: u)
        CelebrationArt.drawCaption(WordShow.mabrouk.title, font: font, in: card, rim: DiscoArt.colors[0],
                                   age: t - mabroukPop + 0.05)
        // sparkles keep popping at its corners
        for (i, x) in [card.minX + 4, card.maxX - 4].enumerated() where t > mabroukPop + 0.2 {
            let a = (t + Double(i) * 0.4).truncatingRemainder(dividingBy: 0.8)
            MascotArt.drawSparkles(age: CGFloat(a), feet: CGPoint(x: x, y: card.maxY + 2), scale: 0.6)
        }
    }

    // MARK: Ahweh: the rakweh pours

    static let ahwehTilt = 0.15, ahwehPour = 0.50, ahwehLand = 1.02, ahwehStop = 2.05
    static let potScale: CGFloat = 1.2, potTilt: CGFloat = 0.78

    static func ahwehMugX(width w: CGFloat) -> CGFloat { (w * 0.56).rounded() }
    static func ahwehPotX(width w: CGFloat) -> CGFloat { max(30, (w * 0.05).rounded()) }

    static func ahwehCard(width w: CGFloat) -> (rect: NSRect, font: NSFont) {
        let lane = NSRect(x: ahwehMugX(width: w) + 26, y: 0, width: w - 12 - ahwehMugX(width: w) - 26, height: height)
        let f = CelebrationArt.font(for: WordShow.ahweh.title, room: lane.width - 14, size: 13.5)
        return (CelebrationArt.pill(WordShow.ahweh.title, font: f, centredIn: lane), f)
    }

    /// How far the pot is tipped (radians, clockwise on the bar): up to ~55 degrees, then back.
    static func ahwehTiltAngle(_ t: Double) -> CGFloat {
        let on = CelebrationArt.smooth((t - ahwehTilt) / 0.4), off = CelebrationArt.smooth((t - ahwehStop) / 0.4)
        return potTilt * on * (1 - off)
    }

    /// The pot's lip in bar coordinates at a tilt: the pot turns about the front of its base.
    static func ahwehLip(width w: CGFloat, tilt a: CGFloat) -> CGPoint {
        let pivot = CGPoint(x: ahwehPotX(width: w) + 6 * potScale, y: CelebrationArt.ground)
        let lip = CGPoint(x: (6.2 - 6) * potScale, y: -16.3 * potScale)     // relative to the pivot, untilted
        return CGPoint(x: pivot.x + lip.x * cos(a) - lip.y * sin(a), y: pivot.y + lip.x * sin(a) + lip.y * cos(a))
    }

    /// The coffee's arc from the lip to the mug: a quadratic curve, s 0 (lip) ... 1 (into the mug).
    static func ahwehStream(width w: CGFloat, s: CGFloat) -> CGPoint {
        let p0 = ahwehLip(width: w, tilt: potTilt)
        let p2 = CGPoint(x: ahwehMugX(width: w) - 2.1, y: CelebrationArt.ground - 13.6)
        let p1 = CGPoint(x: (p0.x + p2.x) / 2, y: -7)
        let a = (1 - s) * (1 - s), b = 2 * (1 - s) * s, c = s * s
        return CGPoint(x: a * p0.x + b * p1.x + c * p2.x, y: a * p0.y + b * p1.y + c * p2.y)
    }

    private static func drawAhweh(_ tl: CelebrationTimeline, outfit: MugOutfit, headphones: Bool, in r: NSRect,
                                  scenery: CelebrationScenery?) {
        let w = r.width, t = tl.t, ground = CelebrationArt.ground
        // a café wall with a faint pattern of Lebanese floor tiles, a wooden counter (none of it moves)
        CelebrationArt.scenery(scenery, "ahweh", in: r) {
            CelebrationArt.wall(NSColor(srgbRed: 0.10, green: 0.06, blue: 0.10, alpha: 1),
                                NSColor(srgbRed: 0.16, green: 0.08, blue: 0.08, alpha: 1), in: r)
            drawTiles(width: w)
            NSColor(srgbRed: 0.42, green: 0.24, blue: 0.12, alpha: 1).setFill()
            NSBezierPath(rect: NSRect(x: 0, y: ground - 0.8, width: w, height: r.height)).fill()
            NSColor(srgbRed: 0.62, green: 0.40, blue: 0.22, alpha: 1).setFill()
            NSBezierPath(rect: NSRect(x: 0, y: ground - 0.8, width: w, height: 0.9)).fill()
        }

        // the stream: out of the lip, across the bar, into the mug; then its tail follows it in
        let head = CelebrationArt.smooth((t - ahwehPour) / (ahwehLand - ahwehPour))
        let tail = CelebrationArt.smooth((t - ahwehStop) / 0.45)
        if head > 0 && tail < 1 {
            let n = 60
            let path = NSBezierPath()
            for i in 0...n {
                let s = tail + (head - tail) * CGFloat(i) / CGFloat(n)
                let p = ahwehStream(width: w, s: s)
                if i == 0 { path.move(to: p) } else { path.line(to: p) }
            }
            path.lineCapStyle = .round; path.lineJoinStyle = .round
            NSColor(srgbRed: 1.0, green: 0.92, blue: 0.80, alpha: 0.25).setStroke(); path.lineWidth = 4.4; path.stroke()
            NSColor(srgbRed: 0.42, green: 0.21, blue: 0.09, alpha: 1).setStroke(); path.lineWidth = 3.0; path.stroke()
            // the flow: light glints running along it
            NSColor(srgbRed: 0.86, green: 0.62, blue: 0.38, alpha: 0.95).setStroke()
            path.lineWidth = 0.9
            path.setLineDash([3, 7], count: 2, phase: CGFloat(-t * 160))
            path.stroke()
        }
        // a splash where it lands
        let mugX = ahwehMugX(width: w)
        if t > ahwehLand && t < ahwehStop + 0.5 {
            for k in 0..<3 {
                let a = ((t - ahwehLand) * 2.8 + Double(k) / 3).truncatingRemainder(dividingBy: 1)
                let x = mugX - 2.1 + CGFloat(k - 1) * 3.2 * CGFloat(a) * 1.6
                let y = ground - 15.2 - 5 * CGFloat(sin(.pi * a))
                NSColor(srgbRed: 0.88, green: 0.64, blue: 0.40, alpha: 0.9 * (1 - CGFloat(a) * 0.6)).setFill()
                NSBezierPath(ovalIn: NSRect(x: x - 0.6, y: y - 0.6, width: 1.2, height: 1.2)).fill()
            }
        }
        drawRakweh(at: CGPoint(x: ahwehPotX(width: w), y: ground), tilt: ahwehTiltAngle(t), scale: potScale)

        // the mug watches it come, gulps it down, beams
        var p = MascotPose()
        if t < ahwehLand { p.mood = .surprised; p.look = -1 }
        else if t < ahwehStop + 0.4 {
            p.mood = .happy; p.look = -0.4
            let u = CGFloat(((t - ahwehLand) / 0.32).truncatingRemainder(dividingBy: 1))
            p.squash = 0.18 * sin(.pi * u)                         // a gulp
        } else {
            let u = CGFloat(((t - ahwehStop - 0.4) / 0.45).truncatingRemainder(dividingBy: 1))
            p.mood = .excited
            p.lift = 2.2 * sin(.pi * u)
            p.wave = CGPoint(x: 1, y: sin(u * 2 * .pi))
        }
        let feet = CGPoint(x: mugX, y: ground)
        MascotArt.draw(CelebrationArt.dressed(p, outfit: outfit, headphones: headphones, partyHat: false), feet: feet, height: 17)
        drawSteamHearts(from: CGPoint(x: mugX - 2.1, y: ground - 17 - p.lift), t: t)

        let (card, font) = ahwehCard(width: w)
        CelebrationArt.drawCaption(WordShow.ahweh.title, font: font, in: card,
                                   rim: NSColor(srgbRed: 0.85, green: 0.62, blue: 0.35, alpha: 1), age: t - 0.30)
    }

    /// Hearts of steam floating up out of the cup once it is full, swaying, fading.
    static func drawSteamHearts(from c: CGPoint, t: Double) {
        let pink = NSColor(srgbRed: 1.0, green: 0.55, blue: 0.70, alpha: 1)
        for i in 0..<9 {
            let born = 1.30 + 0.21 * Double(i)
            let a = t - born
            guard a > 0, a < 1.25 else { continue }
            let u = CGFloat(a / 1.25)
            let side: CGFloat = i % 2 == 0 ? -1 : 1
            let x = c.x + side * (2.5 + 3.5 * u) + 1.4 * CGFloat(sin(a * 7 + Double(i)))
            let y = c.y - 2 - 13 * u
            let s = 4.2 + 2.6 * u
            let alpha = min(1, u * 5) * (1 - u * u)
            let heart = MascotArt.heartPath(center: CGPoint(x: x, y: y), size: s)
            (i % 3 == 2 ? NSColor.white : pink).withAlphaComponent(0.95 * alpha).setFill()
            heart.fill()
        }
    }

    /// Lebanese cement tiles, very faint on the café wall: a diamond and a dot, repeating.
    private static func drawTiles(width w: CGFloat) {
        NSColor(srgbRed: 0.95, green: 0.75, blue: 0.55, alpha: 0.07).setFill()
        var x: CGFloat = 9
        while x < w {
            for y in [CGFloat(6.5), 18.5] {
                let d = NSBezierPath()
                d.move(to: NSPoint(x: x, y: y - 3.2)); d.line(to: NSPoint(x: x + 3.2, y: y))
                d.line(to: NSPoint(x: x, y: y + 3.2)); d.line(to: NSPoint(x: x - 3.2, y: y)); d.close()
                d.fill()
                NSBezierPath(ovalIn: NSRect(x: x + 5, y: y + 4.5, width: 1.4, height: 1.4)).fill()
            }
            x += 12
        }
    }

    /// The rakweh: a brass Lebanese coffee pot (round belly, narrow waist, flared mouth with a pouring lip on the right,
    /// a long wooden handle out to the left) with a happy little face. `at` is the middle of its base; it tips over its
    /// front edge by `tilt` radians; `scale` 1 is 16 pt tall.
    static func drawRakweh(at base: CGPoint, tilt a: CGFloat, scale k: CGFloat = 1) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let brass = NSColor(srgbRed: 0.92, green: 0.70, blue: 0.30, alpha: 1)
        let brassDark = NSColor(srgbRed: 0.62, green: 0.40, blue: 0.12, alpha: 1)
        let edge = NSColor(srgbRed: 0.36, green: 0.20, blue: 0.06, alpha: 0.95)
        g.saveGState()
        g.translateBy(x: base.x + 6 * k, y: base.y)       // pivot: the front of the base
        g.rotate(by: a)
        g.scaleBy(x: k, y: k)
        g.translateBy(x: -6, y: 0)
        // the handle, behind the pot
        let handle = NSBezierPath()
        handle.move(to: NSPoint(x: -3.2, y: -12.2)); handle.line(to: NSPoint(x: -16.5, y: -12.9))
        handle.lineCapStyle = .round
        edge.setStroke(); handle.lineWidth = 3.0; handle.stroke()
        NSColor(srgbRed: 0.50, green: 0.28, blue: 0.14, alpha: 1).setStroke(); handle.lineWidth = 1.8; handle.stroke()
        // the body: a round belly, a waist, a flared mouth with the lip on the right
        let body = NSBezierPath()
        body.move(to: NSPoint(x: -5.2, y: 0))
        body.line(to: NSPoint(x: 5.2, y: 0))
        body.curve(to: NSPoint(x: 3.2, y: -10.8), controlPoint1: NSPoint(x: 7.6, y: -2.6), controlPoint2: NSPoint(x: 6.4, y: -8.4))
        body.curve(to: NSPoint(x: 6.2, y: -16.3), controlPoint1: NSPoint(x: 3.4, y: -13.4), controlPoint2: NSPoint(x: 5.0, y: -15.2))
        body.line(to: NSPoint(x: -4.6, y: -15.6))
        body.curve(to: NSPoint(x: -3.2, y: -10.8), controlPoint1: NSPoint(x: -4.0, y: -13.8), controlPoint2: NSPoint(x: -3.2, y: -12.6))
        body.curve(to: NSPoint(x: -5.2, y: 0), controlPoint1: NSPoint(x: -6.4, y: -8.4), controlPoint2: NSPoint(x: -7.6, y: -2.6))
        body.close()
        body.lineJoinStyle = .round
        NSColor.white.withAlphaComponent(0.22).setStroke(); body.lineWidth = 1.6; body.stroke()
        NSGraphicsContext.saveGraphicsState()
        body.addClip()
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [brass.cgColor, brassDark.cgColor] as CFArray,
                              locations: [0, 1])!
        g.drawLinearGradient(grad, start: CGPoint(x: -6, y: -14), end: CGPoint(x: 6, y: 0), options: [])
        // an engraved band round the belly, and a shine
        brassDark.withAlphaComponent(0.8).setFill()
        NSBezierPath(rect: NSRect(x: -8, y: -3.4, width: 16, height: 0.7)).fill()
        NSColor.white.withAlphaComponent(0.55).setFill()
        NSBezierPath(roundedRect: NSRect(x: -4.6, y: -8.6, width: 1.1, height: 4.2), xRadius: 0.55, yRadius: 0.55).fill()
        NSGraphicsContext.restoreGraphicsState()
        edge.setStroke(); body.lineWidth = 0.6; body.stroke()
        // a happy face on the belly: ^ ^ and a blush
        let ink = MascotArt.ink
        for sx in [-1.0, 1.0] as [CGFloat] {
            let e = NSBezierPath()
            e.move(to: NSPoint(x: sx * 2.0 - 1.0, y: -5.4))
            e.curve(to: NSPoint(x: sx * 2.0 + 1.0, y: -5.4), controlPoint1: NSPoint(x: sx * 2.0 - 0.5, y: -6.6),
                    controlPoint2: NSPoint(x: sx * 2.0 + 0.5, y: -6.6))
            e.lineWidth = 0.75; e.lineCapStyle = .round
            ink.setStroke(); e.stroke()
            NSColor(srgbRed: 1.0, green: 0.55, blue: 0.55, alpha: 0.55).setFill()
            NSBezierPath(ovalIn: NSRect(x: sx * 3.3 - 0.9, y: -4.4, width: 1.8, height: 1.0)).fill()
        }
        let m = NSBezierPath()
        m.move(to: NSPoint(x: -0.8, y: -3.9)); m.curve(to: NSPoint(x: 0.8, y: -3.9), controlPoint1: NSPoint(x: -0.4, y: -3.0),
                                                        controlPoint2: NSPoint(x: 0.4, y: -3.0))
        m.lineWidth = 0.6; m.lineCapStyle = .round; ink.setStroke(); m.stroke()
        g.restoreGState()
    }
}

// MARK: - The view

/// A secret word's show on the whole bar. Set `show`, then play(). Built by the app with `WordScene()` and nothing else.
final class WordScene: NSButton, MomentScene {

    /// Which show: set it before play().
    var show: WordShow = .dabke {
        didSet { if !isPlaying { timeline.load(WordArt.plan(show)); needsDisplay = true } }
    }
    /// How long the current show lasts, start to black.
    var duration: Double { show.length }

    var onTap: (() -> Void)?
    var onHaptic: ((Bool) -> Void)?
    var framesDrawn: Int { player.framesDrawn }
    var isPlaying: Bool { player.isPlaying }

    /// The clock and the dice; previews replace them (and call tick() themselves).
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

    /// The pure script on its clock (the preview reads it).
    let timeline = CelebrationTimeline()
    /// The wall and whatever else never moves, painted once at 2x or more (the preview checks its resolution).
    let scenery = CelebrationScenery()
    private let player = CelebrationPlayer()
    /// What the mug wears in the show: her outfit and headphones as play() finds them.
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
        timeline.load(WordArt.plan(show))
    }

    required init?(coder: NSCoder) { fatalError("WordScene is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    }

    func play(_ done: @escaping () -> Void) {
        outfit = Wardrobe.current
        headphones = Wardrobe.headphones
        if bounds.width > 10 { timeline.width = bounds.width }
        timeline.load(WordArt.plan(show))
        player.play("words: \(show.rawValue)", length: show.length, width: { [weak self] in self?.bounds.width ?? 0 },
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

    /// One frame of the clock (the timer calls it; previews call it on their own clock).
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
        scenery.windowScale = window?.backingScaleFactor ?? 0
        WordArt.draw(show, timeline, outfit: outfit, headphones: headphones, in: bounds, scenery: scenery)
    }
}
