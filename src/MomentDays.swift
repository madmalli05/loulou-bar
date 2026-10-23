import Cocoa

// ===========================================================================
// Special days: the WHOLE bar celebrates (a moment, placement 1, like the disco). main.swift decides the day and the
// time; these are the shows. Each is an NSButton conforming to MomentScene, built with its plain `Type()` and nothing
// else; its script is a pure CelebrationPlan played by a CelebrationTimeline at 60 fps, its drawing a pure function of
// that timeline (both in MomentWords.swift, with the fireworks, the captions and the flag); what never moves (the wall,
// the birthday's bunting and table) is painted once into the view's CelebrationScenery, at 2x or more.
//
//   IndependenceScene  22 November: the flag unfurls across the whole bar and the cedar grows in; then it flies on its
//                      pole among red, white and green fireworks, the doctor and the mug cheering either side,
//                      "🇱🇧 Happy Independence Day" and "عيد استقلال مجيد"                              8 s
//   BirthdayScene      balloons rise, the mug blows out the cake's candles (a puff, the flames go out, smoke curls),
//                      confetti, "🎂 Happy Birthday Loulou!" and Ahmad's line (`note`), party hats      9 s (+ a long note)
//   NewYearScene       with `countdown`: 10 ... 1, one a second, then "Happy New Year <year> 🎆", fireworks, the mug and
//                      the doctor dancing; without: the celebration alone (the 1 January greeting)       16 s / 6 s
//
// Everything is drawn TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

private func lerp(_ a: CGFloat, _ b: CGFloat, _ k: CGFloat) -> CGFloat { a + (b - a) * k }

// MARK: - Independence Day

enum IndependenceArt {

    static let length = 8.0
    static let unfurlEnd = 0.9, cedarFrom = 0.7, cedarTo = 2.1, shrinkFrom = 3.0, shrinkTo = 3.8, greet = 3.8

    static let english = "🇱🇧 Happy Independence Day"
    static let arabic = "عيد استقلال مجيد"

    struct Layout {
        var flag: NSRect        // the flag on its pole (2:3), after it has come down from filling the bar
        var pole: CGFloat
        var doctor: CGFloat
        var mug: CGFloat
        var left: NSRect        // lanes for the two lines
        var right: NSRect
    }

    static func layout(width w: CGFloat) -> Layout {
        let cx = (w / 2).rounded()
        let fh: CGFloat = 17
        let flag = NSRect(x: cx - 11, y: 3.2, width: fh * 1.5, height: fh)
        return Layout(flag: flag, pole: cx - 11.8, doctor: cx - 34, mug: cx + 40,
                      left: NSRect(x: 12, y: 0, width: cx - 52 - 12, height: 30),
                      right: NSRect(x: cx + 60, y: 0, width: w - 12 - cx - 60, height: 30))
    }

    typealias Cards = (left: (rect: NSRect, font: NSFont), right: (rect: NSRect, font: NSFont))

    static func cards(width w: CGFloat) -> Cards {
        if let m = cardsMemo, m.width == w { return m.cards }          // fitting the fonts measures the lines: once a width
        let L = layout(width: w)
        let fl = CelebrationArt.font(for: english, room: L.left.width - 14, size: 12.5)
        let fr = CelebrationArt.font(for: arabic, room: L.right.width - 14, size: 13.5)
        let c: Cards = ((CelebrationArt.pill(english, font: fl, centredIn: L.left), fl),
                        (CelebrationArt.pill(arabic, font: fr, centredIn: L.right), fr))
        cardsMemo = (w, c)
        return c
    }
    private static var cardsMemo: (width: CGFloat, cards: Cards)?

    static let colors: [NSColor] = [CelebrationArt.lebaneseRed, .white, CelebrationArt.lebaneseGreen]

    static func plan() -> CelebrationPlan {
        var p = CelebrationPlan(length: length)
        p.haptics = [(cedarTo, true), (greet, true), (4.7, false), (5.6, false), (6.5, false)]
        p.bursts.append(CelebrationBurst(at: cedarTo, count: 34, colors: colors, spread: 1.3) { w in
            CGPoint(x: (w / 2).rounded(), y: 7)
        })
        p.bursts.append(CelebrationBurst(at: greet, count: 26, colors: colors) { w in
            let r = cards(width: w).left.rect
            return CGPoint(x: r.midX, y: r.minY)
        })
        p.bursts.append(CelebrationBurst(at: greet + 0.2, count: 26, colors: colors) { w in
            let r = cards(width: w).right.rect
            return CGPoint(x: r.midX, y: r.minY)
        })
        return p
    }

    static func rockets() -> [CelebrationArt.Rocket] {
        let xs: [CGFloat] = [0.06, 0.94, 0.21, 0.79, 0.33, 0.67, 0.12, 0.88, 0.27, 0.73, 0.03, 0.97, 0.39, 0.61, 0.16, 0.84]
        return xs.enumerated().map { i, x in
            CelebrationArt.Rocket(at: 3.85 + 0.21 * Double(i), x: x, top: 5.5 + CGFloat(i % 3) * 2.3,
                                  color: colors[i % 3], sparks: 22, reach: 1.0 + 0.12 * CGFloat(i % 2))
        }
    }

    /// A frame at the timeline's time. `scenery` caches the sky's wall (the view passes its own; without one it is
    /// painted straight in, the same picture).
    static func draw(_ tl: CelebrationTimeline, outfit: MugOutfit, headphones: Bool, in r: NSRect,
                     scenery: CelebrationScenery? = nil) {
        let w = r.width, t = tl.t, ground = CelebrationArt.ground
        let L = layout(width: w)
        // a night sky; the flag first fills the whole bar, then comes down onto its pole
        CelebrationArt.scenery(scenery, "independence", in: r) {
            CelebrationArt.wall(NSColor(srgbRed: 0.02, green: 0.03, blue: 0.09, alpha: 1),
                                NSColor(srgbRed: 0.05, green: 0.06, blue: 0.16, alpha: 1), in: r)
        }
        CelebrationArt.stars(width: w, t: t)
        let k = CelebrationArt.smooth((t - shrinkFrom) / (shrinkTo - shrinkFrom))
        if k > 0 { CelebrationArt.drawFireworks(rockets(), t: t, width: w) }

        let full = NSRect(x: 0, y: 1.5, width: w, height: 27)
        let fr = NSRect(x: lerp(full.minX, L.flag.minX, k), y: lerp(full.minY, L.flag.minY, k),
                        width: lerp(full.width, L.flag.width, k), height: lerp(full.height, L.flag.height, k))
        let pole = CelebrationArt.smooth((t - (shrinkTo - 0.35)) / 0.4)
        if pole > 0 {
            let top = L.flag.minY - 1.4
            let y0 = lerp(ground, top, pole)
            let stick = NSBezierPath()
            stick.move(to: NSPoint(x: L.pole, y: ground)); stick.line(to: NSPoint(x: L.pole, y: y0))
            NSColor(white: 0.30, alpha: 1).setStroke(); stick.lineWidth = 1.9; stick.stroke()
            NSColor(white: 0.85, alpha: 1).setStroke(); stick.lineWidth = 0.9; stick.stroke()
            CelebrationArt.gold.setFill()
            NSBezierPath(ovalIn: NSRect(x: L.pole - 1.3, y: y0 - 2.2, width: 2.6, height: 2.6)).fill()
        }
        let unfurl = 0.04 + 0.96 * CelebrationArt.smooth(t / unfurlEnd)
        let grow = CGFloat(min(max((t - cedarFrom) / (cedarTo - cedarFrom), 0), 1))
        CelebrationArt.drawLebaneseFlag(in: fr, t: t, wave: 1.25 - 0.55 * k, grow: grow, unfurl: unfurl)
        // the cedar is up: sparkles at its crown (while the flag still fills the bar)
        if t > cedarTo && t < cedarTo + 0.9 {
            MascotArt.drawSparkles(age: CGFloat(t - cedarTo), feet: CGPoint(x: (w / 2).rounded() + 1, y: 21), scale: 0.95)
        }

        // the doctor and the mug pop up either side of the pole and cheer
        if t > shrinkTo - 0.25 {
            let rise = CelebrationArt.backOut(CGFloat((t - (shrinkTo - 0.25)) / 0.4))
            let feetY = ground + 16 * (1 - rise)
            let bt = max(0, t - greet), n = Int(bt / 0.5), u = CGFloat((bt / 0.5).truncatingRemainder(dividingBy: 1))
            let hand = DoctorArt.drawDancer(.cheer, x: L.doctor, feet: feetY, t: t, beat: n, phase: u)
            CelebrationArt.drawHandFlag(at: hand, t: t)
            var p = MascotPose()
            p.mood = .excited
            p.lift = 2.4 * sin(.pi * u)
            p.squash = u < 0.12 ? 0.3 * (1 - u / 0.12) : 0
            p.wave = CGPoint(x: 1, y: sin(u * 2 * .pi))
            MascotArt.draw(CelebrationArt.dressed(p, outfit: outfit, headphones: headphones, partyHat: false),
                           feet: CGPoint(x: L.mug, y: feetY), height: 17)
        }
        let (left, right) = cards(width: w)
        CelebrationArt.drawCaption(english, font: left.font, in: left.rect, rim: CelebrationArt.lebaneseRed, age: t - greet)
        CelebrationArt.drawCaption(arabic, font: right.font, in: right.rect, rim: CelebrationArt.lebaneseGreen, age: t - greet - 0.2)
        MascotArt.drawConfetti(tl.confetti)
        CelebrationArt.fade(t: t, length: length, in: r, fadeIn: 0.3, fadeOut: 0.55)
    }
}

// MARK: - Her birthday

enum BirthdayArt {

    static let baseLength = 9.0
    static let titleAt = 0.5, inhale = 3.9, blow = 4.3, allOut = 4.75, noteAt = 5.3
    /// Each candle goes out a little after the one before it, from the mug's side.
    static let candles = 3
    static func outAt(_ i: Int) -> Double { 4.45 + 0.13 * Double(i) }

    static let title = "🎂 Happy Birthday Loulou!"
    /// A note too long for its pill slides along at this speed once it has been read from its start.
    static let slideSpeed: CGFloat = 45

    static let colors: [NSColor] = [NSColor(srgbRed: 1.0, green: 0.45, blue: 0.70, alpha: 1), CelebrationArt.gold,
                                    NSColor(srgbRed: 0.45, green: 0.85, blue: 1.0, alpha: 1), .white,
                                    NSColor(srgbRed: 0.70, green: 0.50, blue: 1.0, alpha: 1),
                                    NSColor(srgbRed: 0.45, green: 0.95, blue: 0.65, alpha: 1)]

    struct Layout {
        var cake: CGFloat
        var mug: CGFloat
        var doctor: CGFloat
        var left: NSRect
        var right: NSRect
    }

    static func layout(width w: CGFloat) -> Layout {
        let cx = (w / 2).rounded()
        return Layout(cake: cx, mug: cx - 40, doctor: cx + 38,
                      left: NSRect(x: 12, y: 0, width: cx - 60 - 12, height: 30),
                      right: NSRect(x: cx + 58, y: 0, width: w - 12 - cx - 58, height: 30))
    }

    static func titleCard(width w: CGFloat) -> (rect: NSRect, font: NSFont) {
        let L = layout(width: w)
        let f = CelebrationArt.font(for: title, room: L.left.width - 14, size: 12.5)
        return (CelebrationArt.pill(title, font: f, centredIn: L.left), f)
    }

    static func noteCard(_ note: String, width w: CGFloat) -> (rect: NSRect, font: NSFont) {
        if let m = noteMemo, m.note == note, m.width == w { return m.card }    // a long note is measured a few times over
        let L = layout(width: w)
        let f = CelebrationArt.font(for: note, room: L.right.width - 14, size: 12, minSize: 10)
        let card = (CelebrationArt.pill(note, font: f, centredIn: L.right), f)
        noteMemo = (note, w, card, nil)
        return card
    }

    /// When a long note starts to slide, how fast, and how long the whole show then lasts (never more than 20 s).
    static func timing(note: String?, width w: CGFloat) -> (length: Double, slideFrom: Double, speed: CGFloat) {
        let slideFrom = noteAt + 1.4
        guard let note, !note.isEmpty else { return (baseLength, slideFrom, slideSpeed) }
        let (r, f) = noteCard(note, width: w)
        if let m = noteMemo, m.note == note, m.width == w, let known = m.timing { return known }
        let over = CelebrationArt.overflow(note, font: f, pill: r)
        let timing: (length: Double, slideFrom: Double, speed: CGFloat)
        let tail = 1.4 + 0.5                       // read its end, then the fade
        let natural = slideFrom + Double(over / slideSpeed) + tail
        if over <= 0 { timing = (baseLength, slideFrom, slideSpeed) }
        else if natural <= 20 { timing = (max(baseLength, natural), slideFrom, slideSpeed) }
        else { timing = (20, slideFrom, over / CGFloat(20 - tail - slideFrom)) }
        noteMemo?.timing = timing
        return timing
    }

    /// The last note measured (it is drawn every frame, the same note at the same width).
    private static var noteMemo: (note: String, width: CGFloat, card: (rect: NSRect, font: NSFont),
                                  timing: (length: Double, slideFrom: Double, speed: CGFloat)?)?

    static func plan(note: String?, width w: CGFloat) -> CelebrationPlan {
        let has = !(note ?? "").isEmpty
        var p = CelebrationPlan(length: timing(note: note, width: w).length)
        p.haptics = [(titleAt, false), (allOut, true)]
        if has { p.haptics.append((noteAt, false)) }
        p.bursts.append(CelebrationBurst(at: titleAt + 0.03, count: 18, colors: colors, spread: 0.8) { w in
            let r = titleCard(width: w).rect
            return CGPoint(x: r.midX, y: r.minY)
        })
        p.bursts.append(CelebrationBurst(at: allOut + 0.03, count: 40, colors: colors, spread: 1.3) { w in
            CGPoint(x: (w / 2).rounded(), y: CelebrationArt.ground - 20)
        })
        if has, let note {
            p.bursts.append(CelebrationBurst(at: noteAt + 0.03, count: 18, colors: colors, spread: 0.8) { w in
                let r = noteCard(note, width: w).rect
                return CGPoint(x: r.midX, y: r.minY)
            })
        }
        return p
    }

    // MARK: Drawing

    /// A frame at the timeline's time. `scenery` caches the wall, and the bunting and the table the balloons rise
    /// behind (the view passes its own; without one they are painted straight in, the same picture).
    static func draw(_ tl: CelebrationTimeline, note: String?, outfit: MugOutfit, headphones: Bool, in r: NSRect,
                     scenery: CelebrationScenery? = nil) {
        let w = r.width, t = tl.t, ground = CelebrationArt.ground
        let L = layout(width: w)
        CelebrationArt.scenery(scenery, "birthday", in: r) {
            CelebrationArt.wall(NSColor(srgbRed: 0.12, green: 0.03, blue: 0.13, alpha: 1),
                                NSColor(srgbRed: 0.21, green: 0.07, blue: 0.19, alpha: 1), in: r)
        }
        drawBalloons(width: w, t: t)
        CelebrationArt.scenery(scenery, "birthday.front", in: r) {
            drawBunting(width: w)
            // the table
            NSColor(srgbRed: 0.38, green: 0.14, blue: 0.30, alpha: 1).setFill()
            NSBezierPath(rect: NSRect(x: 0, y: ground - 0.6, width: w, height: r.height)).fill()
            NSColor(srgbRed: 0.62, green: 0.30, blue: 0.52, alpha: 1).setFill()
            NSBezierPath(rect: NSRect(x: 0, y: ground - 0.6, width: w, height: 0.8)).fill()
        }

        drawCake(at: L.cake, t: t)

        // the doctor dances, then cheers when the candles are out
        if t < allOut {
            DoctorArt.drawDancer(.disco, x: L.doctor, feet: ground, t: t, beat: Int(t / 0.6),
                                 phase: CGFloat((t / 0.6).truncatingRemainder(dividingBy: 1)))
        } else {
            let bt = t - allOut
            DoctorArt.drawDancer(.cheer, x: L.doctor, feet: ground, t: t, beat: Int(bt / 0.45),
                                 phase: CGFloat((bt / 0.45).truncatingRemainder(dividingBy: 1)))
        }
        // the mug: sways, takes a big breath, blows, then hops for joy
        var p = MascotPose()
        p.look = 1
        if t < inhale {
            p.mood = .happy
            let u = CGFloat((t / 0.6).truncatingRemainder(dividingBy: 1))
            p.lift = 1.0 * sin(.pi * u)
        } else if t < blow {
            p.mood = .surprised
            p.squash = -0.2 * CelebrationArt.smooth((t - inhale) / (blow - inhale))         // a deep breath in
        } else if t < allOut + 0.15 {
            p.mood = .surprised                                                              // the "o" of a puff
            p.squash = 0.22 * (1 - CelebrationArt.smooth((t - blow) / (allOut + 0.15 - blow)))
        } else {
            let u = CGFloat(((t - allOut - 0.15) / 0.45).truncatingRemainder(dividingBy: 1))
            p.mood = .excited
            p.look = 0
            p.lift = 2.6 * sin(.pi * u)
            p.wave = CGPoint(x: 1, y: sin(u * 2 * .pi))
        }
        let feet = CGPoint(x: L.mug, y: ground)
        let dressed = CelebrationArt.dressed(p, outfit: outfit, headphones: headphones, partyHat: true)
        MascotArt.draw(dressed, feet: feet, height: 17)
        CelebrationArt.drawPartyHat(pose: dressed, feet: feet, height: 17,
                                    color: NSColor(srgbRed: 1.0, green: 0.45, blue: 0.70, alpha: 1),
                                    stripe: NSColor(srgbRed: 1.0, green: 0.90, blue: 0.40, alpha: 1))
        if t > blow && t < allOut + 0.25 { drawPuff(from: CGPoint(x: L.mug + 7, y: ground - 7.5), to: L.cake - 7, t: t - blow) }

        let (tr, tf) = titleCard(width: w)
        let swell: CGFloat = t > allOut ? 0.10 * max(0, 1 - CGFloat(t - allOut) / 0.3) : 0
        CelebrationArt.drawCaption(title, font: tf, in: tr, rim: colors[0], age: t - titleAt, bounce: swell)
        if let note, !note.isEmpty {
            let (nr, nf) = noteCard(note, width: w)
            let timing = timing(note: note, width: w)
            let slide = max(0, CGFloat(t - timing.slideFrom)) * timing.speed
            CelebrationArt.drawCaption(note, font: nf, in: nr, rim: CelebrationArt.gold, age: t - noteAt, slide: slide)
        }
        MascotArt.drawConfetti(tl.confetti)
        CelebrationArt.fade(t: t, length: tl.length, in: r, fadeIn: 0.3, fadeOut: 0.5)
    }

    /// A garland of little pennants scalloped along the top of the bar.
    private static func drawBunting(width w: CGFloat) {
        let span: CGFloat = 150
        func y(_ x: CGFloat) -> CGFloat { 0.6 + 2.4 * (0.5 - 0.5 * cos(2 * .pi * x / span)) }
        let string = NSBezierPath()
        string.move(to: NSPoint(x: 0, y: y(0)))
        var x: CGFloat = 0
        while x < w { x += 3; string.line(to: NSPoint(x: x, y: y(x))) }
        NSColor(white: 0.85, alpha: 0.5).setStroke(); string.lineWidth = 0.5; string.stroke()
        var i = 0
        x = 4
        while x < w {
            let y0 = y(x)
            let p = NSBezierPath()
            p.move(to: NSPoint(x: x - 2.4, y: y0)); p.line(to: NSPoint(x: x + 2.4, y: y0)); p.line(to: NSPoint(x: x, y: y0 + 4.2))
            p.close()
            colors[i % colors.count].withAlphaComponent(0.85).setFill(); p.fill()
            i += 1
            x += 8
        }
    }

    struct Balloon { var launch: Double; var x: CGFloat; var speed: CGFloat; var color: NSColor; var sway: Double }

    static func balloons(width w: CGFloat) -> [Balloon] {
        let n = 20
        return (0..<n).map { i in
            let slot = CGFloat((i * 7) % n) + 0.5 + (CelebrationArt.unit(i, 5, 2) - 0.5) * 0.6
            return Balloon(launch: -2.2 + 0.48 * Double(i), x: slot / CGFloat(n) * w,
                           speed: 10 + 5 * CelebrationArt.unit(i, 9, 4), color: colors[i % colors.count],
                           sway: Double(CelebrationArt.unit(i, 3, 3)) * 6)
        }
    }

    /// Balloons drifting up from under the bar and out of its top, swaying on their strings.
    private static func drawBalloons(width w: CGFloat, t: Double) {
        for b in balloons(width: w) {
            let y = 42 - b.speed * CGFloat(t - b.launch)
            guard y > -14, y < 46 else { continue }
            let x = b.x + 1.6 * CGFloat(sin(t * 1.7 + b.sway))
            let lean = 0.9 * CGFloat(cos(t * 1.7 + b.sway))
            let string = NSBezierPath()
            string.move(to: NSPoint(x: x, y: y + 4.6))
            string.curve(to: NSPoint(x: x - lean * 2, y: y + 14), controlPoint1: NSPoint(x: x + 1.6, y: y + 7.5),
                         controlPoint2: NSPoint(x: x - 1.6, y: y + 11))
            NSColor(white: 0.9, alpha: 0.45).setStroke(); string.lineWidth = 0.45; string.stroke()
            let body = NSBezierPath(ovalIn: NSRect(x: x - 3.3, y: y - 4.4, width: 6.6, height: 8.6))
            NSColor.white.withAlphaComponent(0.18).setStroke(); body.lineWidth = 1.4; body.stroke()
            b.color.setFill(); body.fill()
            let knot = NSBezierPath()
            knot.move(to: NSPoint(x: x - 1, y: y + 4.9)); knot.line(to: NSPoint(x: x + 1, y: y + 4.9)); knot.line(to: NSPoint(x: x, y: y + 3.7))
            knot.close(); b.color.setFill(); knot.fill()
            NSColor.white.withAlphaComponent(0.6).setFill()
            NSBezierPath(ovalIn: NSRect(x: x - 2.1, y: y - 3.0, width: 1.5, height: 2.3)).fill()
        }
    }

    /// The cake: a cream tier with pink drips under a pink tier with white icing, sprinkles, three striped candles.
    private static func drawCake(at cx: CGFloat, t: Double) {
        let ground = CelebrationArt.ground
        let edge = NSColor(srgbRed: 0.45, green: 0.16, blue: 0.28, alpha: 0.9)
        // the plate
        NSColor(white: 0.92, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: cx - 17.5, y: ground - 1.6, width: 35, height: 2.4)).fill()
        func tier(_ r: NSRect, body: NSColor, bodyDark: NSColor, icing: NSColor) {
            let p = NSBezierPath(roundedRect: r, xRadius: 1.2, yRadius: 1.2)
            NSColor.white.withAlphaComponent(0.2).setStroke(); p.lineWidth = 1.5; p.stroke()
            NSGraphicsContext.saveGraphicsState()
            p.addClip()
            if let g = NSGraphicsContext.current?.cgContext {
                let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [body.cgColor, bodyDark.cgColor] as CFArray,
                                      locations: [0, 1])!
                g.drawLinearGradient(grad, start: CGPoint(x: 0, y: r.minY), end: CGPoint(x: 0, y: r.maxY), options: [])
            }
            // icing along the top, dripping
            icing.setFill()
            NSBezierPath(rect: NSRect(x: r.minX, y: r.minY, width: r.width, height: 1.7)).fill()
            var x = r.minX + 1.6
            var i = 0
            while x < r.maxX - 1 {
                let d: CGFloat = i % 2 == 0 ? 2.6 : 1.6
                NSBezierPath(roundedRect: NSRect(x: x - 0.9, y: r.minY + 0.8, width: 1.8, height: d + 0.8), xRadius: 0.9, yRadius: 0.9).fill()
                x += 3.2
                i += 1
            }
            NSGraphicsContext.restoreGraphicsState()
            edge.setStroke(); p.lineWidth = 0.6; p.stroke()
        }
        let bottom = NSRect(x: cx - 14, y: ground - 9.2, width: 28, height: 8.2)
        tier(bottom, body: NSColor(srgbRed: 1.0, green: 0.96, blue: 0.89, alpha: 1),
             bodyDark: NSColor(srgbRed: 0.95, green: 0.84, blue: 0.74, alpha: 1),
             icing: NSColor(srgbRed: 1.0, green: 0.50, blue: 0.70, alpha: 1))
        // sprinkles on the bottom tier
        for i in 0..<9 {
            let x = bottom.minX + 2.5 + CGFloat(i) * 2.9, y = bottom.minY + 5.2 + CelebrationArt.unit(i, 1, 1) * 2.2
            colors[i % colors.count].setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: y, width: 1.3, height: 0.6), xRadius: 0.3, yRadius: 0.3).fill()
        }
        let top = NSRect(x: cx - 9.5, y: ground - 14.6, width: 19, height: 5.6)
        tier(top, body: NSColor(srgbRed: 1.0, green: 0.62, blue: 0.76, alpha: 1),
             bodyDark: NSColor(srgbRed: 0.90, green: 0.44, blue: 0.60, alpha: 1),
             icing: NSColor(srgbRed: 1.0, green: 0.97, blue: 0.93, alpha: 1))
        // the candles
        for i in 0..<candles {
            let x = cx + CGFloat(i - 1) * 5.2
            let c = NSRect(x: x - 0.85, y: ground - 19.6, width: 1.7, height: 5.0)
            NSColor(srgbRed: 0.98, green: 0.97, blue: 1.0, alpha: 1).setFill(); NSBezierPath(rect: c).fill()
            colors[(i * 2) % colors.count].setFill()
            for s in 0..<3 { NSBezierPath(rect: NSRect(x: c.minX, y: c.minY + 0.6 + CGFloat(s) * 1.6, width: c.width, height: 0.7)).fill() }
            NSColor(white: 0.2, alpha: 1).setFill()
            NSBezierPath(rect: NSRect(x: x - 0.2, y: c.minY - 1.0, width: 0.4, height: 1.0)).fill()        // the wick
            drawFlame(at: CGPoint(x: x, y: c.minY - 1.0), t: t, out: outAt(i), index: i)
        }
    }

    /// A candle flame, flickering; blown: it leans away from the mug and shrinks to nothing, and smoke curls up.
    private static func drawFlame(at wick: CGPoint, t: Double, out: Double, index i: Int) {
        let lean = CelebrationArt.smooth((t - (blow + 0.05)) / max(0.05, out - blow - 0.05))
        let size = 1 - CelebrationArt.smooth((t - out + 0.12) / 0.12)
        if size > 0.01, let g = NSGraphicsContext.current?.cgContext {
            let flick = 1 + 0.12 * CGFloat(sin(t * 23 + Double(i) * 2.1)) + 0.06 * CGFloat(sin(t * 37 + Double(i)))
            NSColor(srgbRed: 1.0, green: 0.75, blue: 0.3, alpha: 0.22 * size).setFill()
            NSBezierPath(ovalIn: NSRect(x: wick.x - 4.5, y: wick.y - 6.8, width: 9, height: 9)).fill()
            g.saveGState()
            g.translateBy(x: wick.x, y: wick.y)
            g.rotate(by: 0.9 * lean)
            g.scaleBy(x: size * (1 + 0.3 * lean), y: size * flick * (1 - 0.3 * lean))
            let f = NSBezierPath()
            f.move(to: NSPoint(x: 0, y: -4.0))
            f.curve(to: NSPoint(x: 0, y: 0), controlPoint1: NSPoint(x: 1.9, y: -1.8), controlPoint2: NSPoint(x: 1.5, y: 0))
            f.curve(to: NSPoint(x: 0, y: -4.0), controlPoint1: NSPoint(x: -1.5, y: 0), controlPoint2: NSPoint(x: -1.9, y: -1.8))
            f.close()
            NSColor(srgbRed: 1.0, green: 0.62, blue: 0.15, alpha: 1).setFill(); f.fill()
            NSColor(srgbRed: 1.0, green: 0.95, blue: 0.65, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: -0.7, y: -1.9, width: 1.4, height: 1.8)).fill()
            g.restoreGState()
        }
        // smoke: two grey wisps curling up from the wick, fading
        let a = t - out
        guard a > 0, a < 2.0 else { return }
        for k in 0..<2 {
            let u = CGFloat(max(0, a - Double(k) * 0.25) / 1.75)
            guard u > 0, u < 1 else { continue }
            let p = NSBezierPath()
            let n = 10
            for j in 0...n {
                let s = CGFloat(j) / CGFloat(n) * u
                let x = wick.x + 2.2 * sin(s * 9 + CGFloat(k) * 2.5 + CGFloat(i)) * s * 1.4
                let y = wick.y - 1 - s * 14
                if j == 0 { p.move(to: NSPoint(x: x, y: y)) } else { p.line(to: NSPoint(x: x, y: y)) }
            }
            p.lineCapStyle = .round; p.lineJoinStyle = .round
            NSColor(white: 0.86, alpha: 0.8 * (1 - u)).setStroke(); p.lineWidth = 1.4; p.stroke()
        }
    }

    /// The puff: three gusts streaming from the mug's mouth to the candles.
    private static func drawPuff(from m: CGPoint, to x1: CGFloat, t a: Double) {
        let u = CGFloat(min(max(a / 0.45, 0), 1))
        let fade = 1 - CelebrationArt.smooth((a - 0.45) / 0.25)
        for k in 0..<3 {
            let dy = CGFloat(k - 1) * 2.2
            let reach = m.x + (x1 - m.x) * min(1, u * (1.1 - 0.12 * CGFloat(k)))
            let p = NSBezierPath()
            p.move(to: NSPoint(x: m.x, y: m.y + dy))
            p.curve(to: NSPoint(x: reach, y: m.y - 10 + dy * 0.6),
                    controlPoint1: NSPoint(x: m.x + (reach - m.x) * 0.4, y: m.y + dy - 1.5),
                    controlPoint2: NSPoint(x: m.x + (reach - m.x) * 0.7, y: m.y - 8 + dy * 0.6))
            p.lineCapStyle = .round
            NSColor.white.withAlphaComponent(0.8 * fade).setStroke()
            p.setLineDash([5, 2.5], count: 2, phase: CGFloat(-a * 40))
            p.lineWidth = 1.0; p.stroke()
        }
    }
}

// MARK: - New Year

enum NewYearArt {

    static let countdownLength = 10.0, celebrationLength = 6.0

    static func length(countdown: Bool) -> Double { (countdown ? countdownLength : 0) + celebrationLength }
    /// When "Happy New Year" lands: midnight, with the countdown.
    static func midnight(countdown: Bool) -> Double { countdown ? countdownLength : 0 }

    static func title(_ year: Int) -> String { "Happy New Year \(year) 🎆" }

    static let colors: [NSColor] = CelebrationArt.party

    struct Layout {
        var card: NSRect
        var font: NSFont
        var mug: CGFloat
        var doctor: CGFloat
        var bulbs: [CGFloat]        // outermost first, alternating left and right: the order they go out
    }

    static func layout(width w: CGFloat, year: Int) -> Layout {
        let cx = (w / 2).rounded()
        let lane = NSRect(x: cx - 125, y: 0, width: 250, height: 30)
        let f = CelebrationArt.font(for: title(year), room: lane.width - 14, size: 13.5)
        let card = CelebrationArt.pill(title(year), font: f, centredIn: lane)
        let mug = card.minX - 22, doctor = card.maxX + 20
        let l0 = max(18, w * 0.04), l1 = mug - 34, r0 = doctor + 32, r1 = min(w - 18, w * 0.96)
        var bulbs: [CGFloat] = []
        for i in 0..<5 {
            let k = CGFloat(i) / 4
            bulbs.append((l0 + (l1 - l0) * k).rounded())
            bulbs.append((r1 - (r1 - r0) * k).rounded())
        }
        return Layout(card: card, font: f, mug: mug, doctor: doctor, bulbs: bulbs)
    }

    static func plan(countdown: Bool, year: Int) -> CelebrationPlan {
        let m = midnight(countdown: countdown)
        var p = CelebrationPlan(length: length(countdown: countdown))
        if countdown { for s in 1...9 { p.haptics.append((Double(s), false)) } }
        p.haptics.append((max(m, 0.05), true))
        for s in [1.1, 2.3, 3.5] { p.haptics.append((m + s, false)) }
        for f in [0.15, 0.85] as [CGFloat] {
            p.bursts.append(CelebrationBurst(at: m + 0.08, count: 28, colors: colors) { w in
                let r = layout(width: w, year: year).card
                return CGPoint(x: r.minX + r.width * f, y: r.minY)
            })
        }
        p.bursts.append(CelebrationBurst(at: m + 2.6, count: 30, colors: colors, spread: 1.4) { w in
            CGPoint(x: (w / 2).rounded(), y: 4)
        })
        return p
    }

    static func rockets(from m: Double) -> [CelebrationArt.Rocket] {
        let xs: [CGFloat] = [0.10, 0.90, 0.26, 0.74, 0.04, 0.96, 0.18, 0.82, 0.33, 0.67, 0.08, 0.92, 0.22, 0.78, 0.14, 0.86, 0.30, 0.70]
        return xs.enumerated().map { i, x in
            CelebrationArt.Rocket(at: m + 0.02 + 0.25 * Double(i), x: x, top: 5.5 + CGFloat(i % 3) * 2.4,
                                  color: colors[(i * 5) % colors.count], sparks: 24, reach: 1.0 + 0.15 * CGFloat(i % 2))
        }
    }

    /// A frame at the timeline's time. `scenery` caches the sky's wall (the view passes its own; without one it is
    /// painted straight in, the same picture).
    static func draw(_ tl: CelebrationTimeline, countdown: Bool, year: Int, outfit: MugOutfit, headphones: Bool, in r: NSRect,
                     scenery: CelebrationScenery? = nil) {
        let w = r.width, t = tl.t, ground = CelebrationArt.ground
        let m = midnight(countdown: countdown)
        let L = layout(width: w, year: year)
        CelebrationArt.scenery(scenery, "new year", in: r) {
            CelebrationArt.wall(NSColor(srgbRed: 0.01, green: 0.02, blue: 0.08, alpha: 1),
                                NSColor(srgbRed: 0.04, green: 0.05, blue: 0.16, alpha: 1), in: r)
        }
        CelebrationArt.stars(width: w, t: t)
        if t >= m { CelebrationArt.drawFireworks(rockets(from: m), t: t, width: w) }
        drawBulbs(L, t: t, countdown: countdown)

        let after = t >= m
        let bt = after ? t - m : t
        let beatLen = after ? 0.5 : 1.0
        let n = Int(bt / beatLen), u = CGFloat((bt / beatLen).truncatingRemainder(dividingBy: 1))
        // the doctor dances (counting along with her arms before midnight)
        DoctorArt.drawDancer(after ? (n % 8 < 4 ? .disco : .cheer) : .disco, x: L.doctor, feet: ground, t: t, beat: n, phase: u)
        // the mug: watches each number come, then dances: middle, right, middle, left, a hop each beat
        var p = MascotPose()
        var x = L.mug
        if !after {
            p.mood = .surprised
            p.look = 1
            if u < 0.15 { p.squash = 0.25 * (1 - u / 0.15) }
        } else {
            let steps: [CGFloat] = [0, 1, 0, -1]
            let from = steps[n % 4], to = steps[(n + 1) % 4]
            let air = min(max((u - 0.15) / 0.7, 0), 1)
            let travel = air * air * (3 - 2 * air)
            x += 7 * (from + (to - from) * travel)
            p.mood = (n / 2) % 2 == 0 ? .excited : .happy
            p.look = (to - from) * 0.8
            if u < 0.15 { p.squash = 0.3 * (1 - u / 0.15) } else { p.lift = 2.6 * sin(.pi * air) }
            if (n / 4) % 2 == 1 { p.wave = CGPoint(x: 1, y: sin(u * 2 * .pi)) }
        }
        let feet = CGPoint(x: x, y: ground)
        let dressed = CelebrationArt.dressed(p, outfit: outfit, headphones: headphones, partyHat: true)
        MascotArt.draw(dressed, feet: feet, height: 17)
        CelebrationArt.drawPartyHat(pose: dressed, feet: feet, height: 17, color: CelebrationArt.gold,
                                    stripe: NSColor(srgbRed: 0.68, green: 0.42, blue: 1.0, alpha: 1))

        if !after { drawNumber(10 - Int(t), u: CGFloat(t - floor(t)), centre: CGPoint(x: (w / 2).rounded(), y: 15)) }
        else {
            // midnight: a white flash over everything, then the greeting
            CelebrationArt.drawCaption(title(year), font: L.font, in: L.card, rim: CelebrationArt.gold, age: t - m - 0.02)
            for (i, sx) in [L.card.minX + 4, L.card.maxX - 4].enumerated() where t > m + 0.3 {
                let a = (t + Double(i) * 0.4).truncatingRemainder(dividingBy: 0.8)
                MascotArt.drawSparkles(age: CGFloat(a), feet: CGPoint(x: sx, y: L.card.maxY + 2), scale: 0.6)
            }
        }
        MascotArt.drawConfetti(tl.confetti)
        if after && t - m < 0.3 && countdown {
            NSColor.white.withAlphaComponent(0.4 * (1 - CGFloat((t - m) / 0.3))).setFill()
            NSBezierPath(rect: r).fill()
        }
        CelebrationArt.fade(t: t, length: tl.length, in: r, fadeIn: 0.25, fadeOut: 0.5)
    }

    /// The second's number, big: it zooms in toward her and fades as the next one comes.
    static func drawNumber(_ n: Int, u: CGFloat, centre c: CGPoint) {
        guard n >= 1, let g = NSGraphicsContext.current?.cgContext else { return }
        let alpha = min(1, u / 0.1) * (1 - CelebrationArt.smooth(Double((u - 0.62) / 0.38)))
        guard alpha > 0.01 else { return }
        let ease = 1 - (1 - u) * (1 - u)
        let k = 0.55 + 0.7 * ease
        // a warm glow behind it
        let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [CelebrationArt.gold.withAlphaComponent(0.45 * alpha).cgColor,
                                       CelebrationArt.gold.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
        g.drawRadialGradient(glow, startCenter: c, startRadius: 0, endCenter: c, endRadius: 15 * k, options: [])
        let base = NSFont.systemFont(ofSize: 24, weight: .heavy)
        let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 24) } ?? base
        let s = NSAttributedString(string: "\(n)", attributes: [.font: font, .foregroundColor: NSColor.white.withAlphaComponent(alpha)])
        let sz = s.size()
        g.saveGState()
        g.translateBy(x: c.x, y: c.y); g.scaleBy(x: k, y: k)
        s.draw(at: NSPoint(x: -sz.width / 2, y: font.capHeight / 2 - font.ascender))
        g.restoreGState()
    }

    /// Ten bulbs hanging from a wire along the bar: one goes out each second of the countdown, outermost first; at
    /// midnight they all come back on and flash in colours.
    private static func drawBulbs(_ L: Layout, t: Double, countdown: Bool) {
        let m = midnight(countdown: countdown)
        let left = L.bulbs.enumerated().filter { $0.offset % 2 == 0 }.map { $0.element }
        let right = L.bulbs.enumerated().filter { $0.offset % 2 == 1 }.map { $0.element }
        for side in [left, right] where side.count > 1 {
            let wire = NSBezierPath()
            let a = side.min()! - 6, b = side.max()! + 6
            wire.move(to: NSPoint(x: a, y: 2)); wire.curve(to: NSPoint(x: b, y: 2), controlPoint1: NSPoint(x: a + (b - a) * 0.3, y: 6),
                                                          controlPoint2: NSPoint(x: a + (b - a) * 0.7, y: 6))
            NSColor(white: 0.55, alpha: 0.6).setStroke(); wire.lineWidth = 0.5; wire.stroke()
        }
        for (i, x) in L.bulbs.enumerated() {
            // lit until its second: bulb i (outermost first) goes out at t = i + 1
            var lit: CGFloat = 1
            if t < m { lit = 1 - CelebrationArt.smooth((t - Double(i + 1)) / 0.2) }
            let c: NSColor
            if t >= m {
                let beat = Int((t - m) / 0.25)
                c = colors[(i + beat) % colors.count]
            } else {
                c = CelebrationArt.gold
            }
            let y: CGFloat = 9.5
            let cord = NSBezierPath()
            cord.move(to: NSPoint(x: x, y: 4.6)); cord.line(to: NSPoint(x: x, y: y - 2.6))
            NSColor(white: 0.55, alpha: 0.6).setStroke(); cord.lineWidth = 0.5; cord.stroke()
            if lit > 0.01 {
                c.withAlphaComponent(0.25 * lit).setFill()
                NSBezierPath(ovalIn: NSRect(x: x - 5.5, y: y - 5.5, width: 11, height: 11)).fill()
            }
            NSColor(white: 0.25, alpha: 1).blended(withFraction: lit, of: c)!.setFill()
            NSBezierPath(ovalIn: NSRect(x: x - 2.3, y: y - 2.3, width: 4.6, height: 5.0)).fill()
            NSColor(white: 0.5, alpha: 1).setFill()
            NSBezierPath(rect: NSRect(x: x - 1.2, y: y - 3.0, width: 2.4, height: 1.2)).fill()
            // a wisp as it goes out
            if t < m {
                let a = t - Double(i + 1)
                if a > 0 && a < 0.9 {
                    let k = CGFloat(a / 0.9)
                    let p = NSBezierPath()
                    p.move(to: NSPoint(x: x, y: y - 3))
                    p.curve(to: NSPoint(x: x + 1.5 * sin(k * 6), y: y - 3 - 7 * k), controlPoint1: NSPoint(x: x + 1.5, y: y - 5),
                            controlPoint2: NSPoint(x: x - 1.5, y: y - 6))
                    NSColor(white: 0.8, alpha: 0.5 * (1 - k)).setStroke(); p.lineWidth = 0.8; p.stroke()
                }
            }
        }
    }
}

// MARK: - The views

/// 22 November on the whole bar (it plays as that day's wake-up greeting). Built with `IndependenceScene()`.
final class IndependenceScene: NSButton, MomentScene {

    static let length = IndependenceArt.length
    var duration: Double { Self.length }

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
    /// The wall and whatever else never moves, painted once at 2x or more (the preview checks its resolution).
    let scenery = CelebrationScenery()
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
        timeline.load(IndependenceArt.plan())
    }

    required init?(coder: NSCoder) { fatalError("IndependenceScene is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    }

    func play(_ done: @escaping () -> Void) {
        outfit = Wardrobe.current
        headphones = Wardrobe.headphones
        if bounds.width > 10 { timeline.width = bounds.width }
        timeline.load(IndependenceArt.plan())
        player.play("days: independence", length: Self.length, width: { [weak self] in self?.bounds.width ?? 0 },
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
        IndependenceArt.draw(timeline, outfit: outfit, headphones: headphones, in: r, scenery: scenery)
        g.restoreGState()
    }
}

/// Her birthday on the whole bar. Set `note` (Ahmad's line, drawn as given; nil for none) before play().
/// Built with `BirthdayScene()`.
final class BirthdayScene: NSButton, MomentScene {

    static let baseLength = BirthdayArt.baseLength
    /// Ahmad's second line, beside the cake after the candles are out. A long one slides along, and the show lasts
    /// long enough to read it (up to 20 s).
    var note: String? {
        didSet { if !isPlaying { timeline.load(BirthdayArt.plan(note: note, width: timeline.width)); needsDisplay = true } }
    }
    /// How long the show lasts with this note at this width, start to black.
    var duration: Double { BirthdayArt.timing(note: note, width: bounds.width > 10 ? bounds.width : 988).length }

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
    /// The wall and whatever else never moves, painted once at 2x or more (the preview checks its resolution).
    let scenery = CelebrationScenery()
    private let player = CelebrationPlayer()
    private var shownNote: String?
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
        timeline.load(BirthdayArt.plan(note: nil, width: frameRect.width))
    }

    required init?(coder: NSCoder) { fatalError("BirthdayScene is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    }

    func play(_ done: @escaping () -> Void) {
        outfit = Wardrobe.current
        headphones = Wardrobe.headphones
        if bounds.width > 10 { timeline.width = bounds.width }
        shownNote = note
        timeline.load(BirthdayArt.plan(note: note, width: timeline.width))
        player.play("days: birthday" + ((note ?? "").isEmpty ? "" : " with a note"), length: timeline.length,
                    width: { [weak self] in self?.bounds.width ?? 0 },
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
        BirthdayArt.draw(timeline, note: isPlaying || timeline.t > 0 ? shownNote : note, outfit: outfit, headphones: headphones,
                         in: r, scenery: scenery)
        g.restoreGState()
    }
}

/// New Year on the whole bar. With `countdown` (play it at 23:59:50): 10 ... 1, one a second, and "Happy New Year
/// <year>" lands at exactly 10 s. Without: the celebration alone (the 1 January greeting). Built with `NewYearScene()`.
final class NewYearScene: NSButton, MomentScene {

    static let countdownLength = NewYearArt.countdownLength
    static let celebrationLength = NewYearArt.celebrationLength

    /// The year being welcomed. Defaults to the year of the coming 1 January as seen 12 hours from now (so it is right
    /// both at 23:59:50 on 31 December and on New Year's Day), but the host should set it.
    var year: Int = Calendar.current.component(.year, from: Date().addingTimeInterval(12 * 3600)) {
        didSet { reloadIfIdle() }
    }
    var countdown = false {
        didSet { reloadIfIdle() }
    }

    /// Before play() the script follows the settings, so `timeline.plan` and the first frame show what will play.
    private func reloadIfIdle() {
        guard !isPlaying else { return }
        shown = (countdown, year)
        timeline.load(NewYearArt.plan(countdown: countdown, year: year))
        needsDisplay = true
    }
    /// Start to black: 16 s with the countdown, 6 s without.
    var duration: Double { NewYearArt.length(countdown: countdown) }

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
    /// The wall and whatever else never moves, painted once at 2x or more (the preview checks its resolution).
    let scenery = CelebrationScenery()
    private let player = CelebrationPlayer()
    private var shown: (countdown: Bool, year: Int) = (false, 0)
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
        shown = (countdown, year)
        timeline.load(NewYearArt.plan(countdown: countdown, year: year))
    }

    required init?(coder: NSCoder) { fatalError("NewYearScene is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    }

    func play(_ done: @escaping () -> Void) {
        outfit = Wardrobe.current
        headphones = Wardrobe.headphones
        if bounds.width > 10 { timeline.width = bounds.width }
        shown = (countdown, year)
        timeline.load(NewYearArt.plan(countdown: countdown, year: year))
        player.play("days: new year" + (countdown ? " with the countdown" : ""), length: timeline.length,
                    width: { [weak self] in self?.bounds.width ?? 0 },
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
        let s: (countdown: Bool, year: Int) = isPlaying || timeline.t > 0 ? shown : (countdown, year)
        scenery.windowScale = window?.backingScaleFactor ?? 0
        NewYearArt.draw(timeline, countdown: s.countdown, year: s.year, outfit: outfit, headphones: headphones, in: r,
                        scenery: scenery)
        g.restoreGState()
    }
}
