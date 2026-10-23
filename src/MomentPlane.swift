import Cocoa

// ===========================================================================
// AHMAD'S PLANE: a moment (Moments.swift) for when his note arrives. The whole bar becomes the sky between them:
// Montreal at the right end (his city: the Olympic Stadium's leaning tower, downtown, Mount Royal and its cross), Beirut
// at the left (Raouché's Pigeon Rocks in the sea, the corniche, a cedar), each under its own real sky right now. A
// little plane takes off from Montreal and flies right to left across the whole bar on a gentle arc, a contrail behind
// it and a pink envelope dangling under it; over Beirut it lets go, the envelope flutters down onto the land's tip (a
// light haptic), opens with a little heart, and his note unrolls across the bar: "💌 Ahmad: <message>". A line too
// long for the bar slides along at 50 pt/s (the greeting's speed), fading at the edges. Then the bar fades to black.
//
//   PlaneNoteLayout    where everything is, from the width
//   PlaneNoteTimeline  the timeline, pure: when each thing happens, how long it all takes
//   PlaneNoteArt       pure drawing: a moment in, pixels out
//   PlaneNoteScene     the NSButton on the bar (MomentScene): 60 fps while something moves, one wake-up across a still
//                      stretch (the note being read), nothing before play() or after it ends; the still backdrop is
//                      cached once per play() at 2x or more (TwoCitiesArt.cacheScale), never at the 1x the bar reports
//
// The note is drawn as ONE line (one NSAttributedString), never character by character, so Arabic joins and runs right
// to left; a mostly right-to-left line starts at its right end and slides the other way (ECG.swift's rule). The log
// gets the length, never the words. Everything is drawn TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

struct PlaneNoteLayout {
    let width: CGFloat
    /// Each city's stretch at its end of the bar.
    let cityW: CGFloat

    init(width w: CGFloat) {
        width = w
        cityW = max(92, min(160, (w * 0.16).rounded()))
    }

    var beirut: NSRect { NSRect(x: 0, y: 0, width: cityW, height: 30) }
    var montreal: NSRect { NSRect(x: width - cityW, y: 0, width: cityW, height: 30) }
    /// Where the envelope comes to rest: the tip of Beirut's land (its centre).
    var landing: CGPoint { CGPoint(x: cityW - 8, y: TwoCitiesArt.ground - 3.9) }
    /// Where the plane lets it go: a little past the landing, which it drifts back to as it falls.
    var drop: CGPoint { CGPoint(x: landing.x + 16, y: 12.5) }
    /// Where the plane takes off: behind downtown Montreal.
    var takeoff: CGPoint { CGPoint(x: montreal.minX + cityW * 0.52, y: TwoCitiesArt.ground - 6) }
    /// The letter, from the envelope to Montreal's shore.
    var ribbon: NSRect { NSRect(x: landing.x - 2, y: 5, width: width - cityW + 6 - (landing.x - 2), height: 20) }
    /// Where the line rests (a line that fits is centred in it); a sliding line fades out over 10 pt beyond each side,
    /// still inside the ribbon (clear of the envelope and of the roll).
    var lane: NSRect { NSRect(x: landing.x + 16, y: 5, width: ribbon.maxX - 16 - (landing.x + 16), height: 20) }
}

/// The plane note's timeline: everything here is seconds since play().
struct PlaneNoteTimeline {

    static let fadeIn = 0.35
    static let takeoff = 0.35          // the plane leaves Montreal
    static let dropAt = 3.25           // over Beirut it lets the envelope go
    static let exitAt = 4.0            // and has left the bar
    static let landAt = 3.8            // the envelope lands: a light haptic
    static let openAt = 3.95           // the flap opens...
    static let heartFrom = 4.05        // ...a heart pops out
    static let heartTo = 4.95
    static let unrollFrom = 4.2        // the letter unrolls to Montreal
    static let unrollTo = 5.0
    static let trailLife = 1.0         // the contrail's age at which it has gone
    /// Nothing moves after this until the line slides (or the end): the plane and its trail have gone, the sea calms.
    static let calmAt = 5.2
    /// Before a long line slides: a moment to start reading. After it: a moment on its end.
    static let startRead = 1.2
    static let endHold = 1.5
    static let fadeOut = 0.5
    /// The greeting's marquee speed (ECG.swift): readable while it moves, ~6 characters a second.
    static let speed: CGFloat = 50

    let width: CGFloat
    /// How much wider the line is than its lane (0 when it fits).
    let overflow: CGFloat
    let slideFrom: Double
    let slideTo: Double
    let fadeFrom: Double
    let length: Double

    init(message: String, width w: CGFloat) {
        width = w
        let lane = PlaneNoteLayout(width: w).lane
        overflow = max(0, PlaneNoteArt.line(message).size().width - lane.width)
        // a line that fits: ~3 s, more for a long one (the greeting's rule); one that slides: a moment, the slide, a moment
        let read = max(3.0, 0.8 + Double(PlaneNoteArt.text(message).count) / 15)
        let start = Self.unrollTo
        if overflow > 0 {
            slideFrom = start + Self.startRead
            slideTo = slideFrom + Double(overflow / Self.speed)
            fadeFrom = max(slideTo + Self.endHold, start + read)
        } else {
            slideFrom = start
            slideTo = start
            fadeFrom = start + read
        }
        length = fadeFrom + Self.fadeOut
    }

    /// If nothing changes on screen from `t`, until when (one wake-up then); nil while something moves.
    func stillUntil(_ t: Double) -> Double? {
        if t >= Self.calmAt && t < slideFrom { return slideFrom }
        if t >= max(Self.calmAt, slideTo) && t < fadeFrom { return fadeFrom }
        return nil
    }

    /// The sea's own clock: it runs with the flight and settles (eased) by calmAt, so a still stretch is really still.
    static func seaTime(_ t: Double) -> Double {
        let a = calmAt - 1
        guard t > a else { return t }
        let u = min(1, (t - a) / 1)
        return a + (1 - (1 - u) * (1 - u)) / 2
    }

    // MARK: The flight

    /// The ease of the crossing: gentle at the takeoff and at the drop, quicker over the middle.
    private static let ease: Double = 0.5

    /// Where the plane is at `t`, in a bar of width w; nil before takeoff and once it has left.
    static func plane(at t: Double, layout L: PlaneNoteLayout) -> CGPoint? {
        guard t >= takeoff, t <= exitAt + 0.05 else { return nil }
        let a = L.takeoff, d = L.drop
        if t <= dropAt {
            let s = (t - takeoff) / (dropAt - takeoff)
            let e = CGFloat(s - ease * sin(2 * Double.pi * s) / (2 * Double.pi))
            let arch: CGFloat = 10.5
            return CGPoint(x: a.x + (d.x - a.x) * e, y: a.y + (d.y - a.y) * e - arch * sin(.pi * e))
        }
        // after the drop: on to the left edge, faster and climbing away
        let u = CGFloat((t - dropAt) / (exitAt - dropAt))
        let v0 = (a.x - d.x) * CGFloat(1 - ease) / CGFloat(dropAt - takeoff)          // its speed at the drop, pt/s
        let k = min(1, max(0, v0 * CGFloat(exitAt - dropAt) / (d.x + 26)))
        let x = d.x - (d.x + 26) * (k * u + (1 - k) * u * u)
        let y = d.y + 3.2 * u - 10 * u * u
        return CGPoint(x: x, y: y)
    }

    /// Its heading (radians, top-down; pi = flying left).
    static func heading(at t: Double, layout L: PlaneNoteLayout) -> CGFloat {
        guard let p = plane(at: t, layout: L), let q = plane(at: t + 0.02, layout: L) ?? plane(at: t - 0.02, layout: L) else { return .pi }
        let forward = plane(at: t + 0.02, layout: L) != nil
        let dx = forward ? q.x - p.x : p.x - q.x, dy = forward ? q.y - p.y : p.y - q.y
        return hypot(dx, dy) < 0.001 ? .pi : atan2(dy, dx)
    }

    /// The envelope: dangling under the plane, then falling with a flutter, then at rest on the land (a little bounce).
    /// `flutter` (-1 or 1) is which way it sways first.
    static func envelope(at t: Double, layout L: PlaneNoteLayout, flutter f: CGFloat) -> (centre: CGPoint, angle: CGFloat)? {
        func carried(_ t: Double) -> (CGPoint, CGFloat)? {
            guard let p = plane(at: t, layout: L) else { return nil }
            let swing = 0.28 * CGFloat(sin(7 * (t - takeoff))) * CGFloat(min(1, (t - takeoff) / 0.4))
            let rope: CGFloat = 6
            return (CGPoint(x: p.x + sin(swing) * rope, y: p.y + 2.5 + cos(swing) * rope), swing * 0.8)
        }
        if t < dropAt { return carried(t).map { (centre: $0.0, angle: $0.1) } }
        guard let (start, a0) = carried(dropAt) else { return nil }
        let end = L.landing
        if t < landAt {
            let u = CGFloat((t - dropAt) / (landAt - dropAt))
            let sway = f * 3.2 * sin(3 * .pi * u) * (1 - u)
            let s = u * u * (3 - 2 * u)
            return (CGPoint(x: start.x + (end.x - start.x) * s + sway, y: start.y + (end.y - start.y) * u * u),
                    a0 * (1 - u) + f * 0.5 * sin(3 * .pi * u) * (1 - u))
        }
        let b = min(1, (t - landAt) / 0.22)
        return (CGPoint(x: end.x, y: end.y - 1.4 * CGFloat(sin(Double.pi * b))), 0)
    }

    /// How far the flap has opened, 0...1.
    static func flap(at t: Double) -> CGFloat { CGFloat(TwoCitiesArt.smooth((t - openAt) / 0.25)) }

    /// How far the letter has unrolled toward Montreal, 0...1 (eased out).
    static func unroll(at t: Double) -> CGFloat {
        let u = max(0, min(1, (t - unrollFrom) / (unrollTo - unrollFrom)))
        return CGFloat(1 - pow(1 - u, 3))
    }

    /// How far the line has slid, 0...1 of its overflow.
    func slide(at t: Double) -> CGFloat {
        guard slideTo > slideFrom else { return 0 }
        let u = max(0, min(1, (t - slideFrom) / (slideTo - slideFrom)))
        return CGFloat(u)
    }
}

// MARK: - The drawing

enum PlaneNoteArt {

    static let font = NSFont.systemFont(ofSize: 14, weight: .semibold)
    static let pink = NSColor(srgbRed: 1.0, green: 0.62, blue: 0.80, alpha: 1)
    static let ribbonFill = NSColor(srgbRed: 0.13, green: 0.05, blue: 0.20, alpha: 0.88)

    /// The note as one line: never more than one line on the bar.
    static func clean(_ message: String) -> String {
        message.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    /// The whole line as it reads: "💌 Ahmad: <message>".
    static func text(_ message: String) -> String {
        let m = clean(message)
        return m.isEmpty ? "💌 from Ahmad" : "💌 Ahmad: " + m
    }

    /// The whole line as ONE attributed string: "Ahmad:" in pink, the message in white, laid out right to left when it
    /// is mostly Arabic (then it starts at its right end).
    static func line(_ message: String) -> NSAttributedString {
        let m = clean(message)
        let full = text(message)
        let para = NSMutableParagraphStyle()
        para.baseWritingDirection = ECGGreetingView.isRightToLeft(full) ? .rightToLeft : .leftToRight
        let s = NSMutableAttributedString(string: full, attributes: [.font: font, .foregroundColor: Palette.text, .paragraphStyle: para])
        let name = (full as NSString).range(of: m.isEmpty ? "from Ahmad" : "Ahmad:")
        if name.location != NSNotFound { s.addAttribute(.foregroundColor, value: pink, range: name) }
        return s
    }

    /// Everything a frame depends on.
    struct Frame {
        var t: Double
        var timeline: PlaneNoteTimeline
        var message: String
        var beirut: CityLight
        var montreal: CityLight
        var date: Date
        var flutter: CGFloat = 1
    }

    /// The scenery that stays the same for the whole moment, under everything that moves: the sky between them, the
    /// stars, each city's sun or moon, the clouds, the sea's body (its waves move, so they are drawn over it each frame).
    /// It depends only on the width and the moment's date (each city's light), so the view draws it ONCE per play() into
    /// an image at 2x or more and blits it every frame (it was ~1.9 ms of a ~3-4 ms frame).
    static func drawBackdrop(_ f: Frame, width w: CGFloat) {
        let L = PlaneNoteLayout(width: w)
        let A = TwoCitiesArt.self
        let full = NSRect(x: 0, y: 0, width: w, height: 30)
        // the sky between them: Beirut's over the left end, Montreal's over the right, blended over the middle
        let rampFrom = L.cityW * 0.7, rampTo = w - L.cityW * 0.7
        A.drawSky(f.beirut, f.montreal, in: full, blendFrom: rampFrom, to: rampTo)
        func darkAt(_ x: CGFloat) -> CGFloat {
            let k = max(0, min(1, (x - rampFrom) / (rampTo - rampFrom)))
            return f.beirut.dark + (f.montreal.dark - f.beirut.dark) * k
        }
        A.drawStars(in: full, dark: darkAt, t: nil, seed: 5)
        A.drawOrb(f.beirut, at: A.orb(f.beirut, from: L.beirut.minX + 10, to: L.beirut.maxX - 10, top: 6))
        A.drawOrb(f.montreal, at: A.orb(f.montreal, from: L.montreal.minX + 10, to: L.montreal.maxX - 10, top: 6))
        // a few clouds over the ocean between them
        for (i, c) in [(0.27, 9.0, 18.0), (0.41, 13.5, 13.0), (0.56, 7.5, 21.0), (0.71, 12.0, 15.0), (0.84, 8.5, 12.0)].enumerated() {
            let x = CGFloat(c.0) * w
            let k = max(0, min(1, (x - rampFrom) / (rampTo - rampFrom)))
            let night = f.beirut.night + (f.montreal.night - f.beirut.night) * k
            let col = A.mix(A.rgb(255, 255, 255, 0.72), A.rgb(92, 76, 140, 0.5), night)
            A.drawCloud(at: CGPoint(x: x, y: CGFloat(c.1)), width: CGFloat(c.2) * (i % 2 == 0 ? 1 : 0.9), color: col)
        }
        A.drawWater(from: 0, to: w, left: f.beirut, right: f.montreal, blendFrom: rampFrom, to: rampTo, t: 0, waves: false)
    }

    /// The backdrop's cache key: it changes only with the width and the moment's date.
    static func backdropKey(_ f: Frame, width w: CGFloat) -> String { "\(Int((w * 100).rounded()))|\(f.date.timeIntervalSince1970)" }

    /// The backdrop as an image at `k` pixels a point (k from TwoCitiesArt.cacheScale: at least 2).
    static func backdropImage(_ f: Frame, width w: CGFloat, scale k: CGFloat) -> CGImage? {
        TwoCitiesArt.cachedImage(width: w, height: 30, scale: k) { drawBackdrop(f, width: w) }
    }

    /// A frame. `backdrop` (an image of drawBackdrop and its pixel scale) is blitted instead of drawing the backdrop.
    static func draw(_ f: Frame, in b: NSRect, backdrop: (image: CGImage, scale: CGFloat)? = nil) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let w = b.width, t = f.t
        let L = PlaneNoteLayout(width: w)
        let T = PlaneNoteTimeline.self
        let A = TwoCitiesArt.self
        g.saveGState()
        g.translateBy(x: b.minX, y: b.minY)
        let full = NSRect(x: 0, y: 0, width: w, height: 30)
        NSBezierPath(rect: full).addClip()

        // the sky, the stars, the sun or moon, the clouds, the sea's body: still for the whole moment
        if let bd = backdrop { A.drawLayerImage(bd.image, in: full, scale: bd.scale) } else { drawBackdrop(f, width: w) }
        let rampFrom = L.cityW * 0.7, rampTo = w - L.cityW * 0.7
        let sea = T.seaTime(t)
        A.drawWater(from: 0, to: w, left: f.beirut, right: f.montreal, blendFrom: rampFrom, to: rampTo, t: sea, body: false)
        A.drawBeirut(in: L.beirut, light: f.beirut, t: sea)
        A.drawMontreal(in: L.montreal, light: f.montreal, date: f.date, t: nil)

        // the contrail: where the plane was over the last second, fading with age
        var trail: [CGPoint] = [], alpha: [CGFloat] = []
        for k in 0..<26 {
            let at = t - Double(k) * T.trailLife / 25
            guard at >= T.takeoff, let p = T.plane(at: at, layout: L) else { continue }
            let age = t - at
            trail.append(CGPoint(x: p.x + 5 * cos(T.heading(at: at, layout: L) + .pi), y: p.y + 5 * sin(T.heading(at: at, layout: L) + .pi)))
            alpha.append(CGFloat(max(0, 1 - age / T.trailLife)) * CGFloat(min(1, (at - T.takeoff) / 0.3)))
        }
        A.drawContrail(trail, alpha: alpha)

        // the letter unrolling from the envelope, and the note on it
        let u = T.unroll(at: t)
        if u > 0 { drawLetter(f, layout: L, unrolled: u) }

        // the envelope, on its rope under the plane, falling, landed, opening
        if let e = T.envelope(at: t, layout: L, flutter: f.flutter) {
            if t < T.dropAt, let p = T.plane(at: t, layout: L) {
                let rope = NSBezierPath()
                rope.move(to: NSPoint(x: p.x, y: p.y + 1.5))
                rope.line(to: NSPoint(x: e.centre.x, y: e.centre.y - 2.6))
                rope.lineWidth = 0.5
                NSColor.white.withAlphaComponent(0.8).setStroke(); rope.stroke()
            }
            A.drawEnvelope(at: e.centre, width: 9.5, angle: e.angle, open: T.flap(at: t))
        }
        if let p = T.plane(at: t, layout: L) {
            g.saveGState()
            g.setAlpha(CGFloat(min(1, (t - T.takeoff) / 0.25)))
            A.drawPlane(at: p, heading: T.heading(at: t, layout: L), scale: 1.7)
            g.restoreGState()
        }

        // the heart out of the envelope, and sparkles
        if t >= T.heartFrom && t < T.heartTo {
            let k = (t - T.heartFrom) / (T.heartTo - T.heartFrom)
            let c = CGPoint(x: L.landing.x + 1.5 * CGFloat(sin(k * 7)), y: L.landing.y - 5 - 13 * CGFloat(1 - pow(1 - k, 2)))
            let size = 3 + 6 * CGFloat(min(1, k / 0.3))
            let fade = CGFloat(1 - max(0, (k - 0.55) / 0.45))
            NSColor(srgbRed: 1.0, green: 0.22, blue: 0.40, alpha: fade).setFill()
            MascotArt.heartPath(center: c, size: size).fill()
            NSColor.white.withAlphaComponent(0.7 * fade).setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - size * 0.28, y: c.y - size * 0.22, width: size * 0.18, height: size * 0.14)).fill()
        }
        if t >= T.openAt { MascotArt.drawSparkles(age: CGFloat(t - T.openAt), feet: CGPoint(x: L.landing.x, y: L.landing.y + 1), scale: 0.8) }

        // in from the bar's black, and back out to it
        let shade = max(1 - TwoCitiesArt.smooth(t / T.fadeIn), TwoCitiesArt.smooth((t - f.timeline.fadeFrom) / T.fadeOut))
        if shade > 0 {
            NSColor.black.withAlphaComponent(CGFloat(shade)).setFill()
            full.fill()
        }
        g.restoreGState()
    }

    /// The letter: a plum ribbon from the envelope toward Montreal with a pink roll at its moving end, the note revealed
    /// as it unrolls; then the line rests (or slides) in its lane.
    static func drawLetter(_ f: Frame, layout L: PlaneNoteLayout, unrolled u: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let r = L.ribbon
        let end = r.minX + 8 + (r.width - 8) * u
        let paper = NSRect(x: r.minX, y: r.minY, width: end - r.minX, height: r.height)
        let shape = NSBezierPath(roundedRect: paper, xRadius: 4, yRadius: 4)
        PlaneNoteArt.ribbonFill.setFill(); shape.fill()
        pink.withAlphaComponent(0.85).setStroke(); shape.lineWidth = 0.8; shape.stroke()

        // the note, clipped to what has unrolled, faded at the lane's ends while it slides
        drawLine(f, lane: L.lane, visibleTo: end - 3)

        // the roll at the moving end
        let roll = NSRect(x: end - 3.2, y: r.minY - 1.6, width: 5.4, height: r.height + 3.2)
        let rp = NSBezierPath(roundedRect: roll, xRadius: 2.7, yRadius: 2.7)
        g.saveGState()
        rp.addClip()
        let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [
            NSColor(srgbRed: 1.0, green: 0.86, blue: 0.92, alpha: 1).cgColor, pink.cgColor,
            NSColor(srgbRed: 0.80, green: 0.36, blue: 0.56, alpha: 1).cgColor] as CFArray, locations: [0, 0.45, 1])!
        g.drawLinearGradient(grad, start: CGPoint(x: roll.minX, y: 0), end: CGPoint(x: roll.maxX, y: 0), options: [])
        g.restoreGState()
        DoctorArt.ink.withAlphaComponent(0.6).setStroke(); rp.lineWidth = 0.5; rp.stroke()
    }

    /// The line, whole: centred if it fits, else slid along its overflow (left for a left-to-right line, right for a
    /// right-to-left one, which starts at its right end), the ends of the lane fading over 10 pt. The fade is a mask over
    /// the whole line, so colour emoji fade with it.
    static func drawLine(_ f: Frame, lane: NSRect, visibleTo: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let s = line(f.message)
        let w = s.size().width
        let rtl = ECGGreetingView.isRightToLeft(text(f.message))
        let over = max(0, w - lane.width)
        let slid = over * f.timeline.slide(at: f.t)
        let x = over == 0 ? (lane.midX - w / 2).rounded() : (rtl ? lane.maxX - w + slid : lane.minX - slid)
        let y = 15 + font.capHeight / 2 - font.ascender
        let outer = lane.insetBy(dx: -10, dy: 0)
        let clip = NSRect(x: outer.minX, y: 0, width: max(0, min(outer.maxX, visibleTo) - outer.minX), height: 30)
        guard clip.width > 0 else { return }
        g.saveGState()
        g.clip(to: clip)
        g.beginTransparencyLayer(in: clip, auxiliaryInfo: nil)
        g.setShadow(offset: .zero, blur: 2, color: NSColor(srgbRed: 0.02, green: 0, blue: 0.06, alpha: 0.9).cgColor)
        s.draw(at: NSPoint(x: x, y: y))
        g.setShadow(offset: .zero, blur: 0, color: nil)
        if over > 0 {
            g.setBlendMode(.destinationIn)
            let clear = NSColor(white: 0, alpha: 0).cgColor, solid = NSColor(white: 0, alpha: 1).cgColor
            let e = 10 / outer.width
            let mask = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [clear, solid, solid, clear] as CFArray,
                                  locations: [0, e, 1 - e, 1])!
            g.drawLinearGradient(mask, start: CGPoint(x: outer.minX, y: 0), end: CGPoint(x: outer.maxX, y: 0), options: [])
        }
        g.endTransparencyLayer()
        g.restoreGState()
    }
}

// MARK: - The view

/// Ahmad's plane on the bar. The host builds it with `PlaneNoteScene()` and nothing else, sets `message`, sizes it to
/// the bar and calls play(); a tap anywhere calls onTap (the host ends the moment with stop()).
final class PlaneNoteScene: NSButton, MomentScene {

    /// 60 fps while something moves (Ahmad: the highest frame rate). The timeline is in seconds, so nothing moves faster
    /// than it did at 30 fps, only smoother; the still backdrop is a cached image, so a frame stays cheap.
    static let fps: Double = 60

    /// His note, set before play(). Any length; English, Arabizi or Arabic.
    var message: String = "" { didSet { needsDisplay = true } }
    var onTap: (() -> Void)?
    /// A light one (false) as the envelope lands.
    var onHaptic: ((Bool) -> Void)?
    /// Frames drawn since play(): the proof on the real bar that it is on screen.
    private(set) var framesDrawn = 0

    /// The clock (seconds); the preview replaces it and calls tick() itself.
    var now: () -> CFTimeInterval = { CACurrentMediaTime() }
    /// The real time, for each city's sky.
    var date: () -> Date = { Date() }
    var random: () -> CGFloat = { .random(in: 0...1) }
    var log: (String) -> Void = { Log.write($0) }

    /// How long play() takes for this message at this width (her bar is ~988 pt): ~5 s of flight, then the time to read
    /// it (~3 s for a short line; a long one slides at 50 pt/s), then 0.5 s back to black.
    static func duration(for message: String, width: CGFloat = 988) -> TimeInterval {
        PlaneNoteTimeline(message: message, width: width).length
    }

    private(set) var timeline: PlaneNoteTimeline?
    /// Seconds since play(), as of the last tick: the picture is a pure function of it.
    private(set) var elapsed: Double = 0
    private(set) var isPlaying = false
    var isTicking: Bool { frameTimer != nil }
    /// The frame clock's interval while it runs (1/60 s), nil when there is none.
    var frameInterval: TimeInterval? { frameTimer?.timeInterval }
    /// When the one wake-up across a still stretch fires (seconds since play()), if one is set.
    private(set) var wakeAt: Double?
    var hasTimer: Bool { frameTimer != nil || wakeTimer != nil }

    /// The backdrop (PlaneNoteArt.drawBackdrop) as an image: key, pixel scale (at least 2), image. Made on the first frame
    /// after play() and kept for the whole moment; remade only if the width, the date or the scale changes.
    private var backdrop: (key: String, scale: CGFloat, image: CGImage)?
    /// Turn the cache off (the preview compares a cached frame with a full drawing).
    var cachesBackdrop = true
    private(set) var backdropRedraws = 0
    var backdropScale: CGFloat? { backdrop?.scale }
    var backdropPixelSize: CGSize? { backdrop.map { CGSize(width: $0.image.width, height: $0.image.height) } }

    private var startedAt: CFTimeInterval = 0
    private var done: (() -> Void)?
    private var frameTimer: Timer?
    private var wakeTimer: Timer?
    private var landed = false
    private var flutter: CGFloat = 1
    private var lights: (CityLight, CityLight, Date)?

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
    }

    required init?(coder: NSCoder) { fatalError("PlaneNoteScene is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    }

    deinit {
        frameTimer?.invalidate()
        wakeTimer?.invalidate()
    }

    // MARK: MomentScene

    func play(_ done: @escaping () -> Void) {
        stopTimers()
        let w = bounds.width > 100 ? bounds.width : 988
        let tl = PlaneNoteTimeline(message: message, width: w)
        timeline = tl
        let d = date()
        lights = (CityLight.of(TwoCitiesArt.beirut, at: d), CityLight.of(TwoCitiesArt.montreal, at: d), d)
        elapsed = 0
        framesDrawn = 0
        landed = false
        flutter = random() < 0.5 ? -1 : 1
        startedAt = now()
        isPlaying = true
        self.done = done
        let fit = tl.overflow > 0 ? "slides \(Int(tl.overflow)) pt" : "fits"
        log("plane: play at \(Int(w)) pt (\(PlaneNoteArt.clean(message).count) chars, \(fit), \(String(format: "%.1f", tl.length)) s)")
        schedule()
        needsDisplay = true
    }

    func stop() {
        guard isPlaying else { stopTimers(); return }
        isPlaying = false
        done = nil
        stopTimers()
        log("plane: stopped after \(framesDrawn) frames at \(Int(bounds.width)) pt")
    }

    /// Moves the moment on to now and redraws. The timers call it; so does the preview.
    func tick() {
        guard isPlaying, let tl = timeline else { return }
        elapsed = max(elapsed, now() - startedAt)
        if !landed && elapsed >= PlaneNoteTimeline.landAt {
            landed = true
            onHaptic?(false)
            log("plane: envelope landed")
        }
        needsDisplay = true
        if elapsed >= tl.length { finish() } else { schedule() }
    }

    private func finish() {
        isPlaying = false
        stopTimers()
        log("plane: done, \(framesDrawn) frames drawn at \(Int(bounds.width)) pt")
        let d = done
        done = nil
        d?()
    }

    /// Frames while something moves; across a still stretch (the line being read) one wake-up at its end; nothing else.
    private func schedule() {
        guard isPlaying, let tl = timeline else { stopTimers(); return }
        if let until = tl.stillUntil(elapsed) {
            frameTimer?.invalidate(); frameTimer = nil
            guard wakeAt != until else { return }
            wakeTimer?.invalidate()
            let tm = Timer(timeInterval: max(0.01, until - elapsed + 0.002), repeats: false) { [weak self] _ in
                self?.wakeTimer = nil; self?.wakeAt = nil
                self?.tick()
            }
            RunLoop.main.add(tm, forMode: .common)       // a default-mode timer freezes while a touch is tracked
            wakeTimer = tm
            wakeAt = until
            return
        }
        wakeTimer?.invalidate(); wakeTimer = nil; wakeAt = nil
        guard frameTimer == nil else { return }
        let tm = Timer(timeInterval: 1.0 / Self.fps, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(tm, forMode: .common)
        frameTimer = tm
    }

    private func stopTimers() {
        frameTimer?.invalidate(); frameTimer = nil
        wakeTimer?.invalidate(); wakeTimer = nil; wakeAt = nil
    }

    /// Any tap: the host ends the moment.
    @objc private func tapped() { onTap?() }

    // MARK: Draw

    /// What is on screen at the last tick.
    var picture: PlaneNoteArt.Frame {
        let d = lights ?? { let n = date(); return (CityLight.of(TwoCitiesArt.beirut, at: n), CityLight.of(TwoCitiesArt.montreal, at: n), n) }()
        return PlaneNoteArt.Frame(t: elapsed, timeline: timeline ?? PlaneNoteTimeline(message: message, width: max(bounds.width, 100)),
                                  message: message, beirut: d.0, montreal: d.1, date: d.2, flutter: flutter)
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
        let f = picture
        guard cachesBackdrop, let g = NSGraphicsContext.current?.cgContext else { PlaneNoteArt.draw(f, in: bounds); return }
        // at least 2x whatever the context says (on the real bar it says 1x, which pixelated v1.41.1's Two Cities)
        let scale = TwoCitiesArt.cacheScale(context: g, window: window)
        let key = PlaneNoteArt.backdropKey(f, width: bounds.width)
        if backdrop?.key != key || backdrop?.scale != scale {
            if let img = PlaneNoteArt.backdropImage(f, width: bounds.width, scale: scale) {
                backdrop = (key, scale, img)
                backdropRedraws += 1
            } else {
                backdrop = nil
            }
        }
        PlaneNoteArt.draw(f, in: bounds, backdrop: backdrop.map { ($0.image, $0.scale) })
    }
}
