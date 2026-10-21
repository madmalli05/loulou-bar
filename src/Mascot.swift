import Cocoa

// ===========================================================================
// The mascot: a small character with a face that lives on the pomodoro bar.
// It is a coffee mug (steam, a coffee-ring top, a handle) and the original heart
// is still here behind `MascotArt.style`.
// It rides the leading edge of the fill, blinks, glances around, hops, naps
// when nothing is happening, gets excited near the end of a session, throws
// confetti when one finishes and looks sleepy when the battery is low.
//
// Two halves:
//   MascotArt       pure drawing. A MascotPose in, pixels out. No state, no clock.
//   MascotAnimator  the timeline that decides the pose. Event-driven.
//
// Battery: there is no frame loop. Blinks, glances and the nap's floating Z are
// scheduled events (a few redraws a minute); only a hop (~0.6s) and a confetti
// burst (~2s) run at 30fps, and only when they happen.
//
// Everything is drawn TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

enum MascotMood { case neutral, excited, happy, asleep, sleepy, surprised }

struct MascotPose: Equatable {
    var mood: MascotMood = .neutral
    var blink: CGFloat = 0     // 0 open ... 1 shut (neutral, excited, sleepy, surprised)
    var look: CGFloat = 0      // -1 ... 1: which way the eyes glance
    var lift: CGFloat = 0      // points above where it stands (a hop)
    var squash: CGFloat = 0    // + squashed (wider, shorter), - stretched (taller, thinner)
    var zStep: Int = 0         // 0...3: where the floating Z is, when asleep
    var yawn = false
    /// A raised, waving arm (the mug waves in the greeting). x = how far it is raised 0...1, y = the swing -1...1.
    /// nil = no arm at all, which is every pomodoro pose, so those are drawn exactly as before.
    var wave: CGPoint? = nil
    /// What the mug is wearing (Wardrobe.swift). .none draws exactly the mug of v1.10-v1.21.
    var outfit: MugOutfit = .none
}

struct ConfettiPiece {
    var x: CGFloat
    var y: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var rot: CGFloat
    var vrot: CGFloat
    var color: NSColor
    var size: CGFloat
    var age: CGFloat = 0
}

enum MascotStyle { case heart, mug }

enum MascotArt {

    /// Which character is on the bar. The heart (v1.9) stays in the file: the preview
    /// harness draws it with MASCOT_STYLE=heart to prove adding the mug changed
    /// nothing about it, and it is one word to bring back.
    static var style: MascotStyle = .mug

    static let bodyTop    = NSColor(srgbRed: 1.00, green: 0.43, blue: 0.52, alpha: 1)
    static let bodyBottom = NSColor(srgbRed: 0.90, green: 0.21, blue: 0.35, alpha: 1)
    static let outline    = NSColor(srgbRed: 0.55, green: 0.08, blue: 0.20, alpha: 0.7)
    static let ink        = NSColor(srgbRed: 0.20, green: 0.07, blue: 0.14, alpha: 1)
    static let blush      = NSColor(srgbRed: 1.00, green: 0.80, blue: 0.86, alpha: 0.7)

    /// A chubby heart, `s` wide, centred on `c`. Spans c.y-0.34s ... c.y+0.45s.
    static func heartPath(center c: CGPoint, size s: CGFloat) -> NSBezierPath {
        let p = NSBezierPath()
        let bottom = NSPoint(x: c.x, y: c.y + 0.45 * s)
        let cleft  = NSPoint(x: c.x, y: c.y - 0.22 * s)
        p.move(to: bottom)
        p.curve(to: NSPoint(x: c.x - 0.50 * s, y: c.y - 0.12 * s),
                controlPoint1: NSPoint(x: c.x - 0.12 * s, y: c.y + 0.30 * s),
                controlPoint2: NSPoint(x: c.x - 0.50 * s, y: c.y + 0.10 * s))
        p.curve(to: cleft,
                controlPoint1: NSPoint(x: c.x - 0.50 * s, y: c.y - 0.45 * s),
                controlPoint2: NSPoint(x: c.x - 0.06 * s, y: c.y - 0.50 * s))
        p.curve(to: NSPoint(x: c.x + 0.50 * s, y: c.y - 0.12 * s),
                controlPoint1: NSPoint(x: c.x + 0.06 * s, y: c.y - 0.50 * s),
                controlPoint2: NSPoint(x: c.x + 0.50 * s, y: c.y - 0.45 * s))
        p.curve(to: bottom,
                controlPoint1: NSPoint(x: c.x + 0.50 * s, y: c.y + 0.10 * s),
                controlPoint2: NSPoint(x: c.x + 0.12 * s, y: c.y + 0.30 * s))
        p.close()
        return p
    }

    /// Draws the mascot standing with its feet at `feet`. `h` is the body height.
    static func draw(_ pose: MascotPose, feet: CGPoint, height h: CGFloat) {
        switch style {
        case .heart:       drawHeart(pose, feet: feet, height: h)
        case .mug:         drawMug(pose, feet: feet, height: h)
        }
    }

    // MARK: - The heart (v1.9)

    private static func drawHeart(_ pose: MascotPose, feet: CGPoint, height h: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let s = h / 0.79
        let c = CGPoint(x: 0, y: -1.6 - 0.45 * s)

        g.saveGState()
        g.translateBy(x: feet.x, y: feet.y - pose.lift)
        g.scaleBy(x: 1 + 0.2 * pose.squash, y: 1 - 0.2 * pose.squash)   // squash and stretch, about the feet

        // little feet
        outline.setFill()
        for sx in [-1.0, 1.0] as [CGFloat] {
            NSBezierPath(ovalIn: NSRect(x: sx * 0.15 * s - 0.11 * s, y: -1.9, width: 0.22 * s, height: 1.9)).fill()
        }

        // body: a light rim so it lifts off the purple, a gradient, an outline
        let body = heartPath(center: c, size: s)
        NSColor.white.withAlphaComponent(0.18).setStroke()
        body.lineWidth = 1.8
        body.lineJoinStyle = .round
        body.stroke()

        NSGraphicsContext.saveGraphicsState()
        body.addClip()
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [bodyTop.cgColor, bodyBottom.cgColor] as CFArray,
                              locations: [0, 1])!
        g.drawLinearGradient(grad, start: CGPoint(x: 0, y: c.y - 0.34 * s),
                             end: CGPoint(x: 0, y: c.y + 0.45 * s), options: [])
        NSGraphicsContext.restoreGraphicsState()

        outline.setStroke()
        body.lineWidth = 0.7
        body.stroke()

        // glossy highlight on the left lobe
        NSColor.white.withAlphaComponent(0.42).setFill()
        NSBezierPath(ovalIn: NSRect(x: -0.37 * s, y: c.y - 0.27 * s, width: 0.16 * s, height: 0.09 * s)).fill()

        drawFace(pose, centre: c, s: s)
        if pose.mood == .asleep { drawZ(pose.zStep, origin: CGPoint(x: 0.56 * s, y: c.y - 0.12 * s)) }

        g.restoreGState()
    }

    // MARK: - The coffee mug

    static let mugTop    = NSColor(srgbRed: 1.00, green: 0.98, blue: 0.92, alpha: 1)
    static let mugBottom = NSColor(srgbRed: 0.92, green: 0.80, blue: 0.66, alpha: 1)
    static let mugEdge   = NSColor(srgbRed: 0.40, green: 0.22, blue: 0.14, alpha: 0.85)
    static let coffee    = NSColor(srgbRed: 0.33, green: 0.17, blue: 0.10, alpha: 1)

    /// A chunky mug with a face, steam and a handle. `h` is the nominal body height; the app passes 17
    /// (the mug itself is a little shorter, so the steam fits under the bar's top edge).
    /// Centred on x = 0 including the handle.
    private static func drawMug(_ pose: MascotPose, feet: CGPoint, height h: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let k = h / 17
        let bx: CGFloat = -2.1            // body centre: the handle hangs off the right, this keeps the whole thing centred
        let half: CGFloat = 7.8           // body half-width
        let rimY: CGFloat = -13.2         // centre of the opening
        let bottomY: CGFloat = -1.5

        g.saveGState()
        g.translateBy(x: feet.x, y: feet.y - pose.lift)
        g.scaleBy(x: (1 + 0.2 * pose.squash) * k, y: (1 - 0.2 * pose.squash) * k)   // squash and stretch, about the feet
        g.translateBy(x: bx, y: 0)

        // little feet
        mugEdge.setFill()
        for sx in [-1.0, 1.0] as [CGFloat] {
            NSBezierPath(ovalIn: NSRect(x: sx * 3.8 - 1.8, y: -1.9, width: 3.6, height: 1.9)).fill()
        }

        // steam: behind everything, so it reads as rising out of the cup (unless a hat covers the cup)
        drawOutfitBehind(pose.outfit)
        if !pose.outfit.coversCup { drawSteam(pose, rimY: rimY) }

        // handle: a ring on the right, behind the body
        let handle = NSBezierPath()
        handle.move(to: NSPoint(x: half - 0.5, y: rimY + 2.0))
        handle.curve(to: NSPoint(x: half - 0.5, y: bottomY - 3.2),
                     controlPoint1: NSPoint(x: half + 5.2, y: rimY + 1.2),
                     controlPoint2: NSPoint(x: half + 5.2, y: bottomY - 2.6))
        handle.lineCapStyle = .round
        mugEdge.setStroke(); handle.lineWidth = 3.8; handle.stroke()
        NSColor(srgbRed: 0.96, green: 0.88, blue: 0.76, alpha: 1).setStroke(); handle.lineWidth = 2.4; handle.stroke()

        // body: rounded below, almost square at the top. A light rim lifts it off the purple.
        let body = NSBezierPath()
        let r: CGFloat = 5.2
        body.move(to: NSPoint(x: -half, y: rimY))
        body.line(to: NSPoint(x: -half, y: bottomY - r))
        body.curve(to: NSPoint(x: -half + r, y: bottomY), controlPoint1: NSPoint(x: -half, y: bottomY - r * 0.45),
                   controlPoint2: NSPoint(x: -half + r * 0.45, y: bottomY))
        body.line(to: NSPoint(x: half - r, y: bottomY))
        body.curve(to: NSPoint(x: half, y: bottomY - r), controlPoint1: NSPoint(x: half - r * 0.45, y: bottomY),
                   controlPoint2: NSPoint(x: half, y: bottomY - r * 0.45))
        body.line(to: NSPoint(x: half, y: rimY))
        body.close()
        NSColor.white.withAlphaComponent(0.22).setStroke()
        body.lineWidth = 1.8; body.lineJoinStyle = .round; body.stroke()

        NSGraphicsContext.saveGraphicsState()
        body.addClip()
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [mugTop.cgColor, mugBottom.cgColor] as CFArray, locations: [0, 1])!
        g.drawLinearGradient(grad, start: CGPoint(x: 0, y: rimY), end: CGPoint(x: 0, y: bottomY), options: [])
        NSGraphicsContext.restoreGraphicsState()
        mugEdge.setStroke(); body.lineWidth = 0.7; body.stroke()

        // the opening, seen a little from above: a cream lip around dark coffee
        let lip = NSBezierPath(ovalIn: NSRect(x: -half, y: rimY - 1.7, width: 2 * half, height: 3.4))
        mugEdge.setStroke(); lip.lineWidth = 0.7
        mugTop.setFill(); lip.fill(); lip.stroke()
        coffee.setFill()
        NSBezierPath(ovalIn: NSRect(x: -half + 1.0, y: rimY - 1.15, width: 2 * half - 2.0, height: 2.3)).fill()
        NSColor(srgbRed: 0.72, green: 0.46, blue: 0.28, alpha: 0.9).setFill()
        NSBezierPath(ovalIn: NSRect(x: -half + 2.1, y: rimY - 0.75, width: 2.6, height: 0.8)).fill()   // a glint on the coffee

        // glossy highlight down the left side
        NSColor.white.withAlphaComponent(0.5).setFill()
        NSBezierPath(roundedRect: NSRect(x: -half + 1.0, y: rimY + 3.0, width: 1.1, height: 3.6), xRadius: 0.55, yRadius: 0.55).fill()

        if let w = pose.wave, w.x > 0.03 {
            // a small arm from the left side of the cup (the handle is on the right), raised and waving
            let shoulder = CGPoint(x: -half + 0.4, y: -7.4)
            let deg = 150 - 110 * w.x + 24 * w.y * w.x            // 150 = hanging down-left, 40 = raised up-left
            let th = deg * .pi / 180
            let hand = CGPoint(x: shoulder.x - sin(th) * 5.8, y: shoulder.y - cos(th) * 5.8)
            let arm = NSBezierPath()
            arm.move(to: shoulder); arm.line(to: hand)
            arm.lineCapStyle = .round
            mugEdge.setStroke(); arm.lineWidth = 3.5; arm.stroke()
            NSColor(srgbRed: 0.96, green: 0.88, blue: 0.76, alpha: 1).setStroke(); arm.lineWidth = 2.2; arm.stroke()
            mugEdge.setFill(); NSBezierPath(ovalIn: NSRect(x: hand.x - 2.2, y: hand.y - 2.2, width: 4.4, height: 4.4)).fill()
            NSColor(srgbRed: 0.98, green: 0.90, blue: 0.78, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: hand.x - 1.6, y: hand.y - 1.6, width: 3.2, height: 3.2)).fill()
        }

        drawFace(pose, centre: CGPoint(x: 0, y: -6.6), s: 18.5, eyeBoost: 1.12, blushX: 0.30)
        drawOutfit(pose.outfit)
        if pose.mood == .asleep { drawZ(pose.zStep, origin: zOrigin(pose.outfit, half: half, rimY: rimY)) }

        g.restoreGState()
    }

    /// Two wisps that rise and sway. Fewer when it is sleepy; none when it is asleep (the Z takes over).
    private static func drawSteam(_ pose: MascotPose, rimY: CGFloat) {
        let wisps: [(x: CGFloat, h: CGFloat, lean: CGFloat)]
        switch pose.mood {
        case .asleep:   return
        case .sleepy:   wisps = [(0.4, 1.8, 0.5)]
        case .excited:  wisps = [(-3.0, 2.9, -1.2), (0.0, 3.2, 1.0), (3.0, 2.7, -1.0)]
        case .happy:    wisps = [(-2.4, 2.9, -1.1), (1.6, 3.2, 1.1)]
        case .surprised: wisps = [(-2.4, 3.2, -0.4), (1.6, 3.2, 0.4)]
        case .neutral:  wisps = [(-2.2, 2.8, -1.0), (1.8, 3.1, 1.0)]
        }
        let sway = pose.look * 0.5
        for w in wisps {
            let p = NSBezierPath()
            let y0 = rimY - 1.9
            p.move(to: NSPoint(x: w.x, y: y0))
            p.curve(to: NSPoint(x: w.x + sway, y: y0 - w.h),
                    controlPoint1: NSPoint(x: w.x + w.lean * 1.6, y: y0 - w.h * 0.35),
                    controlPoint2: NSPoint(x: w.x - w.lean * 1.6, y: y0 - w.h * 0.7))
            p.lineCapStyle = .round
            NSColor(srgbRed: 0.30, green: 0.18, blue: 0.40, alpha: 0.45).setStroke()   // a thin dark edge so it shows on white too
            p.lineWidth = 2.5; p.stroke()
            NSColor.white.withAlphaComponent(0.95).setStroke()
            p.lineWidth = 1.6; p.stroke()
        }
    }

    // MARK: - Face

    /// `s` scales the whole face; `eyeBoost` and `blushX` let a smaller body keep readable eyes
    /// and cheeks that stay on it. The defaults are the heart's.
    private static func drawFace(_ pose: MascotPose, centre c: CGPoint, s: CGFloat,
                                 eyeBoost: CGFloat = 1, blushX: CGFloat = 0.32) {
        let eyeY = c.y - 0.03 * s
        let ex = 0.20 * s
        let r = 0.078 * s * eyeBoost
        let look = pose.look * 0.045 * s

        // eyes
        switch pose.mood {
        case .neutral, .excited, .sleepy, .surprised:
            let k: CGFloat = pose.mood == .excited ? 1.2 : (pose.mood == .surprised ? 1.4 : 1.0)
            var open = 1 - pose.blink
            if pose.mood == .sleepy { open *= 0.5 }
            for sx in [-1.0, 1.0] as [CGFloat] {
                let cx = sx * ex + look
                let hh = max(0.4, 2 * r * k * open)
                ink.setFill()
                NSBezierPath(ovalIn: NSRect(x: cx - r * k, y: eyeY - hh / 2, width: 2 * r * k, height: hh)).fill()
                if open > 0.5 {
                    NSColor.white.setFill()
                    NSBezierPath(ovalIn: NSRect(x: cx - r * k * 0.05, y: eyeY - hh / 2 + r * k * 0.15,
                                                width: r * k * 0.62, height: r * k * 0.62)).fill()
                }
                if pose.mood == .sleepy {          // a heavy lid
                    let lid = NSBezierPath()
                    lid.move(to: NSPoint(x: cx - r * 1.2, y: eyeY - hh / 2))
                    lid.line(to: NSPoint(x: cx + r * 1.2, y: eyeY - hh / 2))
                    lid.lineWidth = 0.9
                    lid.lineCapStyle = .round
                    ink.setStroke()
                    lid.stroke()
                }
            }
        case .happy:                                // ^ ^
            for sx in [-1.0, 1.0] as [CGFloat] {
                let cx = sx * ex + look
                let a = NSBezierPath()
                a.move(to: NSPoint(x: cx - r * 1.15, y: eyeY + r * 0.55))
                a.curve(to: NSPoint(x: cx + r * 1.15, y: eyeY + r * 0.55),
                        controlPoint1: NSPoint(x: cx - r * 0.5, y: eyeY - r * 1.35),
                        controlPoint2: NSPoint(x: cx + r * 0.5, y: eyeY - r * 1.35))
                a.lineWidth = 1.0
                a.lineCapStyle = .round
                ink.setStroke()
                a.stroke()
            }
        case .asleep:                               // u u
            for sx in [-1.0, 1.0] as [CGFloat] {
                let cx = sx * ex
                let a = NSBezierPath()
                a.move(to: NSPoint(x: cx - r * 1.15, y: eyeY - r * 0.2))
                a.curve(to: NSPoint(x: cx + r * 1.15, y: eyeY - r * 0.2),
                        controlPoint1: NSPoint(x: cx - r * 0.5, y: eyeY + r * 1.3),
                        controlPoint2: NSPoint(x: cx + r * 0.5, y: eyeY + r * 1.3))
                a.lineWidth = 1.0
                a.lineCapStyle = .round
                ink.setStroke()
                a.stroke()
            }
        }

        // blush
        blush.setFill()
        for sx in [-1.0, 1.0] as [CGFloat] {
            NSBezierPath(ovalIn: NSRect(x: sx * blushX * s - 0.085 * s + look * 0.4, y: c.y + 0.07 * s,
                                        width: 0.17 * s, height: 0.09 * s)).fill()
        }

        // mouth
        let my = c.y + 0.13 * s
        func smile(_ w: CGFloat, _ depth: CGFloat) {
            let m = NSBezierPath()
            m.move(to: NSPoint(x: -w / 2, y: my))
            m.curve(to: NSPoint(x: w / 2, y: my),
                    controlPoint1: NSPoint(x: -w / 4, y: my + depth * 1.6),
                    controlPoint2: NSPoint(x: w / 4, y: my + depth * 1.6))
            m.lineWidth = 0.9
            m.lineCapStyle = .round
            ink.setStroke()
            m.stroke()
        }
        func openMouth(_ w: CGFloat, _ hgt: CGFloat) {
            let m = NSBezierPath()
            m.move(to: NSPoint(x: -w / 2, y: my))
            m.line(to: NSPoint(x: w / 2, y: my))
            m.curve(to: NSPoint(x: -w / 2, y: my),
                    controlPoint1: NSPoint(x: w / 2, y: my + hgt * 1.35),
                    controlPoint2: NSPoint(x: -w / 2, y: my + hgt * 1.35))
            ink.setFill()
            m.fill()
            NSColor(srgbRed: 1, green: 0.5, blue: 0.6, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: -w * 0.22, y: my + hgt * 0.5, width: w * 0.44, height: hgt * 0.4)).fill()
        }
        switch pose.mood {
        case .neutral:   smile(0.15 * s, 0.045 * s)
        case .happy:     openMouth(0.19 * s, 0.10 * s)
        case .excited:   openMouth(0.22 * s, 0.13 * s)
        case .asleep:    smile(0.09 * s, 0.03 * s)
        case .sleepy:
            if pose.yawn {
                ink.setFill()
                NSBezierPath(ovalIn: NSRect(x: -0.06 * s, y: my - 0.02 * s, width: 0.12 * s, height: 0.15 * s)).fill()
            } else {
                let m = NSBezierPath()
                m.move(to: NSPoint(x: -0.05 * s, y: my + 0.02 * s))
                m.line(to: NSPoint(x: 0.05 * s, y: my + 0.02 * s))
                m.lineWidth = 0.9
                m.lineCapStyle = .round
                ink.setStroke()
                m.stroke()
            }
        case .surprised:
            ink.setFill()
            NSBezierPath(ovalIn: NSRect(x: -0.04 * s, y: my - 0.01 * s, width: 0.08 * s, height: 0.09 * s)).fill()
        }
    }

    /// A Z that drifts up and fades over four steps: stop-motion, not a loop.
    private static func drawZ(_ step: Int, origin: CGPoint) {
        let frames: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [   // dx, dy, font size, alpha
            (0.0, 0.0, 6.0, 0.95), (1.6, -2.4, 7.0, 0.9), (3.2, -4.8, 8.0, 0.8), (4.6, -7.0, 8.0, 0.35)
        ]
        let f = frames[step % 4]
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: f.2, weight: .bold),
            .foregroundColor: NSColor.white.withAlphaComponent(f.3)
        ]
        ("z" as NSString).draw(at: NSPoint(x: origin.x + f.0, y: origin.y + f.1), withAttributes: attrs)
    }

    // MARK: - Confetti

    static func drawConfetti(_ pieces: [ConfettiPiece]) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        for p in pieces {
            g.saveGState()
            g.translateBy(x: p.x, y: p.y)
            g.rotate(by: p.rot)
            p.color.withAlphaComponent(max(0, min(1, (1.9 - p.age) * 2))).setFill()
            g.fill(CGRect(x: -p.size / 2, y: -p.size * 0.3, width: p.size, height: p.size * 0.6))
            g.restoreGState()
        }
    }

    static func burst(at p: CGPoint, rand: () -> CGFloat) -> [ConfettiPiece] {
        let colors: [NSColor] = [NSColor(srgbRed: 0.88, green: 0.70, blue: 1.0, alpha: 1), Palette.pulse,
                                 Palette.breakColor, .white,
                                 NSColor(srgbRed: 1, green: 0.78, blue: 0.84, alpha: 1),
                                 NSColor(srgbRed: 0.45, green: 0.90, blue: 0.82, alpha: 1)]
        return (0..<28).map { i in
            ConfettiPiece(x: p.x + (rand() - 0.5) * 10, y: p.y,
                          vx: (rand() - 0.5) * 260, vy: -(15 + rand() * 30),
                          rot: rand() * 6.28, vrot: (rand() - 0.5) * 16,
                          color: colors[i % colors.count], size: 2.2 + rand() * 1.6)
        }
    }

    static func step(_ pieces: inout [ConfettiPiece], dt: CGFloat) {
        for i in pieces.indices {
            pieces[i].vy += 70 * dt
            pieces[i].x += pieces[i].vx * dt
            pieces[i].y += pieces[i].vy * dt
            pieces[i].rot += pieces[i].vrot * dt
            pieces[i].age += dt
        }
        pieces.removeAll { $0.age > 1.9 || $0.y > 44 }
    }
}
