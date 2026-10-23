import Cocoa

// ===========================================================================
// SNAP (a moment): she took a screenshot. The mug, at the left end with its little pink instant camera, fires the
// flash: the whole bar goes white for an instant and fades as a wave from left to right (a firm haptic), the mug
// squints at its own flash, and the photo shoots out of the camera and skids to the middle of the bar. There it
// DEVELOPS like a real one: dark grey-blue, warming through sepia, and then HER screenshot fades in. macOS writes the
// file ~5 s after the shot, so the host passes it to show(image:) whenever it has it (before play() or during it);
// it is cut ONCE to the photo's real pixels. With no image by `developTime` it develops into the mug's own selfie
// instead. The picture holds ~2 s, the photo slides off to the right, and her bar comes back.
//
//   SnapTimeline  the timeline: pure, driven by advance(to:), knows when (and whether) the image came
//   SnapArt       pure drawing: a timeline in, pixels out
//   SnapScene     the NSButton on the bar (MomentScene): a 30 fps clock only between play() and the end
//
// Everything is drawn TOP-DOWN (y grows downward), like every view on the bar. Nothing about the screenshot's
// content is ever logged.
// ===========================================================================

// MARK: - The timeline

final class SnapTimeline {

    static let flashLength: Double = 0.45     // the white wave has crossed the bar
    static let ejectAt: Double = 0.30         // the photo leaves the camera...
    static let landAt: Double = 1.40          // ...and comes to rest in the middle
    /// No screenshot by then: the photo develops into the mug's selfie instead (a later screenshot is not shown).
    static let developTime: Double = 5.5
    /// A screenshot that is already there still develops this long after the photo lands (dark, then sepia).
    static let minDevelop: Double = 1.4
    static let revealLength: Double = 1.1     // the picture fades in through the sepia
    static let holdLength: Double = 2.0       // the finished photo, held
    static let exitLength: Double = 0.7       // it slides off and the bar fades out
    /// The longest it can run (no screenshot: the selfie develops at developTime).
    static let maxDuration: Double = developTime + revealLength + holdLength + exitLength

    enum Picture { case none, screenshot, selfie }

    private(set) var t: Double = 0
    /// Which picture develops, decided once: her screenshot if it came before developTime, else the selfie.
    private(set) var picture: Picture = .none
    /// When that picture starts to appear (nil until it is decided).
    private(set) var revealStart: Double?
    /// The host has given us her screenshot (before or during the show).
    private(set) var imageReady = false
    /// Scene time it came (nil: before play()).
    private(set) var imageCameAt: Double?

    var onHaptic: ((Bool) -> Void)?
    var log: ((String) -> Void)?

    /// When the show ends: decided by when the picture develops.
    var length: Double { (revealStart ?? Self.developTime) + Self.revealLength + Self.holdLength + Self.exitLength }
    var exitStart: Double { length - Self.exitLength }
    var finished: Bool { t >= length }

    /// 0 ... 1: how far the picture has faded in.
    var revealed: CGFloat {
        guard let r = revealStart else { return 0 }
        return CGFloat(min(max((t - r) / Self.revealLength, 0), 1))
    }

    /// 0 ... 1: the chemistry, from dark grey-blue (just landed) to warm sepia.
    var developed: CGFloat { CGFloat(min(max((t - Self.landAt) / 3.6, 0), 1)) }

    /// The shutter: starts the show (the flash and its firm haptic).
    func begin() {
        t = 0
        picture = .none
        revealStart = nil
        if imageReady { imageCameAt = nil; choose(.screenshot, from: Self.landAt + Self.minDevelop) }
        onHaptic?(true)
    }

    /// Her screenshot came. `playing`: during the show (at the current `t`), else before it. Returns false when it is
    /// too late (the selfie is already developing) or a second one: the first picture stays.
    @discardableResult
    func screenshotCame(playing: Bool) -> Bool {
        guard !imageReady else { return false }
        if playing {
            guard revealStart == nil, t < Self.developTime else { return false }
            imageReady = true
            imageCameAt = t
            choose(.screenshot, from: max(t, Self.landAt + Self.minDevelop))
        } else {
            imageReady = true
            imageCameAt = nil
        }
        return true
    }

    private func choose(_ p: Picture, from start: Double) {
        picture = p
        revealStart = start
    }

    func advance(to newT: Double) {
        guard newT > t else { return }
        if revealStart == nil && t < Self.developTime && newT >= Self.developTime {
            choose(.selfie, from: Self.developTime)
            log?("snap: no screenshot by \(Self.developTime) s, the mug's selfie develops instead")
        }
        t = newT
    }
}

/// What makes each showing a little different (where the bokeh glows, the flash's afterimages), drawn once at play().
struct SnapDecor {
    var bokeh: [(x: CGFloat, y: CGFloat, r: CGFloat, color: Int, phase: CGFloat)] = []
    var spots: [(x: CGFloat, y: CGFloat, r: CGFloat, color: Int)] = []

    static func make(_ random: () -> CGFloat) -> SnapDecor {
        var d = SnapDecor()
        for i in 0..<11 {
            d.bokeh.append((x: (CGFloat(i) + 0.15 + 0.7 * random()) / 11, y: 4 + 20 * random(), r: 4 + 6 * random(),
                            color: i % SnapArt.bokehColors.count, phase: random() * 6.28))
        }
        for i in 0..<4 {
            d.spots.append((x: 0.08 + 0.26 * CGFloat(i) + 0.08 * random(), y: 9 + 12 * random(), r: 7 + 5 * random(), color: i % 2))
        }
        return d
    }
}

// MARK: - The drawing

enum SnapArt {

    // The instant photo, in points: a white frame, a thicker bottom border for the caption.
    static let photoSize = CGSize(width: 32, height: 18.5)
    static let border: CGFloat = 1.9
    static let chin: CGFloat = 7.1
    static var frameSize: CGSize { CGSize(width: photoSize.width + 2 * border, height: border + photoSize.height + chin) }
    /// The photo at the bar's real pixels (2x): her screenshot is cut to exactly this, once.
    static let photoPixels = (w: 64, h: 37)
    /// Its slight tilt once it has landed (radians; top-down, so negative turns it anticlockwise on the bar).
    static let restAngle: CGFloat = -0.045

    static let floorY: CGFloat = 27.6
    static let mugX: CGFloat = 40
    static let mugHeight: CGFloat = 17

    static let bokehColors: [NSColor] = [
        NSColor(srgbRed: 1.00, green: 0.45, blue: 0.75, alpha: 1), NSColor(srgbRed: 0.68, green: 0.48, blue: 1.00, alpha: 1),
        NSColor(srgbRed: 1.00, green: 0.82, blue: 0.40, alpha: 1), NSColor(srgbRed: 0.40, green: 0.85, blue: 1.00, alpha: 1),
    ]
    static let cameraPink = NSColor(srgbRed: 1.00, green: 0.62, blue: 0.76, alpha: 1)
    static let cameraPinkDark = NSColor(srgbRed: 0.86, green: 0.38, blue: 0.56, alpha: 1)
    static let emulsion = NSColor(srgbRed: 0.17, green: 0.21, blue: 0.29, alpha: 1)     // just out: dark grey-blue
    static let sepia = NSColor(srgbRed: 0.63, green: 0.49, blue: 0.33, alpha: 1)
    static let ink = NSColor(srgbRed: 0.16, green: 0.19, blue: 0.46, alpha: 1)          // a blue pen

    static func smooth(_ x: Double) -> CGFloat { let u = CGFloat(min(max(x, 0), 1)); return u * u * (3 - 2 * u) }
    private static func clamp01(_ x: CGFloat) -> CGFloat { min(max(x, 0), 1) }

    /// Where the photo rests: the middle of the bar.
    static func restCentre(width w: CGFloat) -> CGPoint { CGPoint(x: (w / 2).rounded(), y: 14.75) }

    // MARK: The mug and its camera

    /// The mug's pose this frame and how high its arm holds the camera (MascotPose.wave.x).
    static func mug(_ s: SnapTimeline) -> (pose: MascotPose, feet: CGPoint) {
        let t = s.t
        var p = MascotPose()
        let arm = 0.75 - 0.42 * smooth((t - 1.0) / 0.45)                    // holds the camera up, lowers it once the photo lands
        p.wave = CGPoint(x: arm, y: 0)
        let blink = t.truncatingRemainder(dividingBy: 2.3)
        if t < 0.05 {
            p.mood = .excited                                                // cheese!
        } else if t < 0.62 {
            p.mood = .squint                                                 // its own flash
        } else if let r = s.revealStart, t >= r {
            let done = r + SnapTimeline.revealLength
            let u = (t - done) / 0.5
            p.mood = t < done ? .surprised : .excited
            p.look = 1
            if u > 0 && u < 1 { p.lift = 3 * CGFloat(sin(.pi * u)); p.squash = -0.15 * CGFloat(sin(.pi * u)) }
            if t > done + 0.8 { p.mood = .happy }
        } else if t < SnapTimeline.landAt + 0.3 {
            p.mood = .surprised
            p.look = 1
        } else {
            p.mood = .neutral                                                // waiting for it to develop
            p.look = 1
            if blink > 2.15 { p.blink = 1 }
        }
        if t >= s.exitStart { p.mood = .happy; p.look = 1 }
        return (p, CGPoint(x: mugX, y: floorY))
    }

    /// The mug's raised hand (the same sum MascotArt's arm does, for a mug that is not squashed).
    static func mugHand(_ pose: MascotPose, feet: CGPoint, height h: CGFloat) -> CGPoint {
        let k = h / 17
        let w = pose.wave ?? .zero
        let deg = 150 - 110 * w.x + 24 * w.y * w.x
        let th = deg * .pi / 180
        let shoulder = CGPoint(x: -7.8 + 0.4, y: -7.4)
        let hand = CGPoint(x: shoulder.x - sin(th) * 5.8, y: shoulder.y - cos(th) * 5.8)
        return CGPoint(x: feet.x + (hand.x - 2.1) * k, y: feet.y - pose.lift + hand.y * k)
    }

    /// The camera's centre: held by its right side in the mug's hand.
    static func cameraCentre(_ s: SnapTimeline) -> CGPoint {
        let (pose, feet) = mug(s)
        let h = mugHand(pose, feet: feet, height: mugHeight)
        return CGPoint(x: h.x - 4.6, y: h.y - 0.4)
    }

    /// A pink instant camera seen from the front (it is pointed at her): a big lens, the flash window, the viewfinder,
    /// the slot on top the photo comes out of. `flash` 0...1 lights the flash window.
    static func drawCamera(at c: CGPoint, flash: CGFloat) {
        let body = NSRect(x: c.x - 6.2, y: c.y - 4.6, width: 12.4, height: 9.4)
        // the slot on top, then the body
        NSColor(white: 0.18, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: body.minX + 2.0, y: body.minY - 0.9, width: body.width - 4.0, height: 1.4), xRadius: 0.5, yRadius: 0.5).fill()
        let b = NSBezierPath(roundedRect: body, xRadius: 2.4, yRadius: 2.4)
        gradientFill(b, cameraPink, cameraPinkDark)
        MascotArt.mugEdge.setStroke(); b.lineWidth = 0.6; b.stroke()
        // a lighter band where the hand grips, and a highlight
        NSColor.white.withAlphaComponent(0.35).setFill()
        NSBezierPath(roundedRect: NSRect(x: body.minX + 1.0, y: body.minY + 0.8, width: 3.2, height: 1.0), xRadius: 0.5, yRadius: 0.5).fill()
        // the flash window (top left) and the viewfinder (top right)
        let fw = NSRect(x: body.minX + 1.2, y: body.minY + 2.0, width: 3.0, height: 2.1)
        NSColor(white: 0.92 + 0.08 * flash, alpha: 1).setFill()
        NSBezierPath(roundedRect: fw, xRadius: 0.4, yRadius: 0.4).fill()
        NSColor(srgbRed: 0.10, green: 0.10, blue: 0.16, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: body.maxX - 3.4, y: body.minY + 1.4, width: 2.2, height: 1.8), xRadius: 0.4, yRadius: 0.4).fill()
        // the big lens: rings round a dark glass with a glint
        let lc = CGPoint(x: c.x + 0.4, y: c.y + 1.0)
        for (r, col) in [(3.5, NSColor(white: 0.96, alpha: 1)), (2.7, NSColor(white: 0.28, alpha: 1)),
                         (1.9, NSColor(srgbRed: 0.10, green: 0.12, blue: 0.24, alpha: 1))] as [(CGFloat, NSColor)] {
            col.setFill(); NSBezierPath(ovalIn: NSRect(x: lc.x - r, y: lc.y - r, width: 2 * r, height: 2 * r)).fill()
        }
        NSColor(srgbRed: 0.45, green: 0.55, blue: 1.0, alpha: 0.8).setFill()
        NSBezierPath(ovalIn: NSRect(x: lc.x - 1.2, y: lc.y - 1.3, width: 1.1, height: 0.9)).fill()
        // the shutter button, top right of the body
        NSColor(srgbRed: 1.0, green: 0.86, blue: 0.40, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: body.maxX - 3.6, y: body.minY - 0.8, width: 2.4, height: 1.0), xRadius: 0.4, yRadius: 0.4).fill()
        if flash > 0.01 {
            // the bulb fires: a white star with rays
            let fc = CGPoint(x: fw.midX, y: fw.midY)
            let rays = NSBezierPath()
            for i in 0..<8 {
                let a = CGFloat(i) * .pi / 4
                let r0: CGFloat = 2.2, r1: CGFloat = (i % 2 == 0 ? 9 : 5.5) * flash
                rays.move(to: NSPoint(x: fc.x + cos(a) * r0, y: fc.y + sin(a) * r0))
                rays.line(to: NSPoint(x: fc.x + cos(a) * r1, y: fc.y + sin(a) * r1))
            }
            rays.lineWidth = 1.1; rays.lineCapStyle = .round
            NSColor.white.withAlphaComponent(flash).setStroke(); rays.stroke()
            NSColor.white.withAlphaComponent(flash).setFill()
            NSBezierPath(ovalIn: NSRect(x: fc.x - 2.6 * flash, y: fc.y - 2.6 * flash, width: 5.2 * flash, height: 5.2 * flash)).fill()
        }
    }

    private static func gradientFill(_ p: NSBezierPath, _ top: NSColor, _ bottom: NSColor) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        NSGraphicsContext.saveGraphicsState()
        p.addClip()
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1])!
        g.drawLinearGradient(grad, start: CGPoint(x: 0, y: p.bounds.minY), end: CGPoint(x: 0, y: p.bounds.maxY), options: [])
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: The photo's flight

    /// Where the photo is, how big and how turned (nil before it leaves the camera or once it is gone).
    static func photoPlace(_ s: SnapTimeline, width w: CGFloat) -> (centre: CGPoint, scale: CGFloat, angle: CGFloat)? {
        let t = s.t
        guard t >= SnapTimeline.ejectAt else { return nil }
        let rest = restCentre(width: w)
        if t < SnapTimeline.landAt {
            // out of the slot on top of the camera, growing as it skids along the bar, spinning, settling
            let cam = cameraCentre(s)
            let start = CGPoint(x: cam.x, y: cam.y - 6)
            let u = CGFloat((t - SnapTimeline.ejectAt) / (SnapTimeline.landAt - SnapTimeline.ejectAt))
            let e = 1 - pow(1 - u, 3)
            let grow = smooth(Double(u / 0.42))
            let x = start.x + (rest.x - start.x) * e
            let y = start.y + (rest.y - start.y) * smooth(Double(u / 0.3))
            let angle = restAngle - 0.95 * pow(1 - u, 2) + 0.06 * sin(u * .pi * 2.5) * (1 - u)
            return (CGPoint(x: x, y: y), 0.22 + 0.78 * grow, angle)
        }
        if t >= s.exitStart {
            let u = CGFloat((t - s.exitStart) / SnapTimeline.exitLength)
            guard u < 1 else { return nil }
            return (CGPoint(x: rest.x + (w / 2 + 30) * u * u, y: rest.y - 1.5 * u), 1, restAngle + 0.22 * u * u)
        }
        // landed: a little wobble as it settles
        let a = t - SnapTimeline.landAt
        return (rest, 1, restAngle + 0.035 * CGFloat(exp(-a * 5) * sin(a * 22)))
    }

    // MARK: The whole bar

    static func draw(_ s: SnapTimeline, photo: CGImage?, caption: String, decor: SnapDecor, in b: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let w = b.width, h = b.height, t = s.t
        g.saveGState()
        g.translateBy(x: b.minX, y: b.minY)
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: w, height: h)).addClip()

        // the club: a deep purple wall, soft bokeh, a faint floor
        let wall = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [NSColor(srgbRed: 0.06, green: 0.02, blue: 0.11, alpha: 1).cgColor,
                                       NSColor(srgbRed: 0.14, green: 0.04, blue: 0.21, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
        g.drawLinearGradient(wall, start: .zero, end: CGPoint(x: 0, y: h), options: [.drawsAfterEndLocation])
        g.saveGState()
        g.setBlendMode(.plusLighter)
        for k in decor.bokeh {
            let c = bokehColors[k.color]
            let a = 0.10 + 0.05 * CGFloat(sin(t * 1.3 + Double(k.phase)))
            let p = CGPoint(x: k.x * w, y: k.y)
            let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [c.withAlphaComponent(a).cgColor,
                                  c.withAlphaComponent(a * 0.6).cgColor, c.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 0.7, 1])!
            g.drawRadialGradient(grad, startCenter: p, startRadius: 0, endCenter: p, endRadius: k.r, options: [])
        }
        g.restoreGState()
        NSColor.white.withAlphaComponent(0.07).setFill()
        NSRect(x: 0, y: floorY + 0.3, width: w, height: 0.7).fill()

        // the mug and its camera (the camera behind the hand that holds it)
        let (pose, feet) = mug(s)
        let flashBulb = t < 0.22 ? 1 - CGFloat(t / 0.22) : 0
        drawCamera(at: cameraCentre(s), flash: flashBulb)
        MascotArt.draw(pose, feet: feet, height: mugHeight)

        // the photo, and sparkles once her picture is in
        if let place = photoPlace(s, width: w) {
            drawPolaroid(s, photo: photo, caption: caption, at: place.centre, scale: place.scale, angle: place.angle)
            if let r = s.revealStart, t >= r + SnapTimeline.revealLength, t < s.exitStart {
                let age = CGFloat((t - r - SnapTimeline.revealLength).truncatingRemainder(dividingBy: 1.15))
                let fs = frameSize
                MascotArt.drawSparkles(age: age, feet: CGPoint(x: place.centre.x - fs.width / 2 - 4, y: place.centre.y + 11), scale: 1.0)
                MascotArt.drawSparkles(age: CGFloat((Double(age) + 0.55).truncatingRemainder(dividingBy: 1.15)),
                                       feet: CGPoint(x: place.centre.x + fs.width / 2 + 4, y: place.centre.y + 11), scale: 1.0)
            }
        }

        // the flash: blinding white for an instant, fading as a wave from left to right, then afterimages
        drawFlash(t, width: w, height: h)
        drawAfterimages(t, decor: decor, width: w)

        // out to the bar's black at the end
        let shade = smooth((t - (s.length - 0.4)) / 0.4)
        if shade > 0 {
            NSColor.black.withAlphaComponent(shade).setFill()
            NSRect(x: 0, y: 0, width: w, height: h).fill()
        }
        g.restoreGState()
    }

    /// White over the whole bar, fading as a wave that runs left to right (from the camera) in ~0.4 s.
    static func flashAlpha(_ t: Double, x: CGFloat, width w: CGFloat) -> CGFloat {
        guard t < SnapTimeline.flashLength + 0.05 else { return 0 }
        let start = 0.06 + 0.24 * Double(x / max(w, 1))
        return 1 - smooth((t - start) / 0.15)
    }

    private static func drawFlash(_ t: Double, width w: CGFloat, height h: CGFloat) {
        guard t < SnapTimeline.flashLength + 0.05, let g = NSGraphicsContext.current?.cgContext else { return }
        let n = 16
        var colors: [CGColor] = [], locs: [CGFloat] = []
        for i in 0...n {
            let u = CGFloat(i) / CGFloat(n)
            colors.append(NSColor(srgbRed: 1, green: 1, blue: 0.97, alpha: flashAlpha(t, x: u * w, width: w)).cgColor)
            locs.append(u)
        }
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: locs)!
        g.drawLinearGradient(grad, start: .zero, end: CGPoint(x: w, y: 0), options: [])
        _ = h
    }

    /// The spots a camera flash leaves in your eyes: soft green and magenta blobs that drift and fade.
    private static func drawAfterimages(_ t: Double, decor: SnapDecor, width w: CGFloat) {
        let a = CGFloat(min(max((t - 0.18) / 0.15, 0), 1)) * (1 - smooth((t - 0.45) / 1.1))
        guard a > 0.01, let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.setBlendMode(.plusLighter)
        let tints = [NSColor(srgbRed: 0.55, green: 1.0, blue: 0.65, alpha: 1), NSColor(srgbRed: 1.0, green: 0.45, blue: 0.95, alpha: 1)]
        for s in decor.spots {
            let p = CGPoint(x: s.x * w, y: s.y + CGFloat(t) * 2.5)
            let c = tints[s.color]
            let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [c.withAlphaComponent(0.30 * a).cgColor,
                                  c.withAlphaComponent(0.12 * a).cgColor, c.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 0.6, 1])!
            g.drawRadialGradient(grad, startCenter: p, startRadius: 0, endCenter: p, endRadius: s.r, options: [])
        }
        g.restoreGState()
    }

    // MARK: The instant photo

    /// The photo: a soft shadow, the white frame, the developing picture, the caption on the thick bottom border.
    /// Drawn about its centre, scaled and turned.
    static func drawPolaroid(_ s: SnapTimeline, photo: CGImage?, caption: String, at c: CGPoint, scale k: CGFloat, angle: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let fs = frameSize
        g.saveGState()
        g.translateBy(x: c.x, y: c.y)
        g.rotate(by: angle)
        g.scaleBy(x: k, y: k)
        let frame = NSRect(x: -fs.width / 2, y: -fs.height / 2, width: fs.width, height: fs.height)

        // a soft shadow below and to the right (built from a few translucent layers: the same on any host)
        for i in 0..<4 {
            let d = CGFloat(i) * 0.55
            NSColor.black.withAlphaComponent(0.13).setFill()
            NSBezierPath(roundedRect: frame.offsetBy(dx: 1.0, dy: 1.3).insetBy(dx: -d, dy: -d), xRadius: 1.2 + d, yRadius: 1.2 + d).fill()
        }
        // the frame: warm white card, a hint of shade toward the bottom
        let card = NSBezierPath(roundedRect: frame, xRadius: 0.9, yRadius: 0.9)
        gradientFill(card, NSColor(srgbRed: 1.0, green: 0.995, blue: 0.98, alpha: 1), NSColor(srgbRed: 0.93, green: 0.92, blue: 0.89, alpha: 1))
        NSColor(white: 0.55, alpha: 0.6).setStroke(); card.lineWidth = 0.35; card.stroke()

        let r = NSRect(x: frame.minX + border, y: frame.minY + border, width: photoSize.width, height: photoSize.height)
        drawPicture(s, photo: photo, in: r)

        // the caption, by hand, on the bottom border
        if !caption.isEmpty {
            // an emoji at the front (drawn on its own, smaller, so it sits on the line), then the words by hand; both on
            // one baseline, centred on the border
            var words = caption
            var mark = ""
            if let first = caption.first, first.unicodeScalars.first.map({ $0.properties.isEmojiPresentation }) == true {
                mark = String(first); words = String(caption.dropFirst()).trimmingCharacters(in: .whitespaces)
            }
            let font = captionFont(size: 6.6)
            let markFont = NSFont.systemFont(ofSize: 4.6)
            let wa: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
            let ma: [NSAttributedString.Key: Any] = [.font: markFont]
            let ww = (words as NSString).size(withAttributes: wa).width
            let mw = mark.isEmpty ? 0 : (mark as NSString).size(withAttributes: ma).width + 1.2
            let baseline = frame.maxY - chin / 2 + font.capHeight / 2
            g.saveGState()
            g.translateBy(x: frame.midX, y: baseline)
            g.rotate(by: -0.035)
            let x0 = -(mw + ww) / 2
            if !mark.isEmpty { (mark as NSString).draw(at: NSPoint(x: x0, y: -markFont.ascender + 0.3), withAttributes: ma) }
            (words as NSString).draw(at: NSPoint(x: x0 + mw, y: -font.ascender), withAttributes: wa)
            g.restoreGState()
        }
        g.restoreGState()
    }

    /// A handwriting face (Noteworthy ships with every Mac), the system's rounded-ish bold as a fallback.
    static func captionFont(size: CGFloat) -> NSFont {
        NSFont(name: "Noteworthy-Bold", size: size) ?? NSFont(name: "MarkerFelt-Wide", size: size)
            ?? NSFont.systemFont(ofSize: size, weight: .semibold)
    }

    /// The emulsion: dark grey-blue when it lands, warming through sepia; then the picture fades in through a sepia
    /// cast that clears as it finishes, and a faint gloss.
    private static func drawPicture(_ s: SnapTimeline, photo: CGImage?, in r: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let d = s.developed
        let base = emulsion.blended(withFraction: d, of: sepia) ?? sepia
        // a soft vertical gradient, so it reads as chemistry rather than a flat fill
        let top = base.blended(withFraction: 0.18, of: .white) ?? base, bottom = base.blended(withFraction: 0.18, of: .black) ?? base
        gradientFill(NSBezierPath(rect: r), top, bottom)

        let a = s.revealed
        let picture: CGImage? = s.picture == .screenshot ? photo : (s.picture == .selfie ? selfie : nil)
        if a > 0, let img = picture {
            g.saveGState()
            g.clip(to: r)
            g.setAlpha(a)
            g.interpolationQuality = .high
            // CGImage rows run bottom-up: flip just for the image, in this top-down space
            g.translateBy(x: r.minX, y: r.maxY)
            g.scaleBy(x: 1, y: -1)
            g.draw(img, in: CGRect(x: 0, y: 0, width: r.width, height: r.height))
            g.restoreGState()
            let cast = 0.5 * (1 - a) * (1 - a)
            if cast > 0.005 { sepia.withAlphaComponent(cast).setFill(); r.fill(using: .sourceOver) }
        }
        // the gloss: a faint diagonal sheen across the print
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: r).addClip()
        let sheen = NSBezierPath()
        sheen.move(to: NSPoint(x: r.minX + r.width * 0.52, y: r.minY)); sheen.line(to: NSPoint(x: r.minX + r.width * 0.70, y: r.minY))
        sheen.line(to: NSPoint(x: r.minX + r.width * 0.42, y: r.maxY)); sheen.line(to: NSPoint(x: r.minX + r.width * 0.24, y: r.maxY))
        sheen.close()
        NSColor.white.withAlphaComponent(0.07).setFill(); sheen.fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: Pictures

    /// Her screenshot cut to the photo: aspect-filled, the middle kept, at exactly `pixels`. Done ONCE when it comes
    /// (a big screenshot shrinks in two steps so it does not alias); the frames only ever draw this small copy.
    static func cut(_ image: CGImage, pixels: (w: Int, h: Int) = photoPixels) -> CGImage? {
        let iw = CGFloat(image.width), ih = CGFloat(image.height)
        guard iw >= 1, ih >= 1, pixels.w > 0, pixels.h > 0 else { return nil }
        let target = CGFloat(pixels.w) / CGFloat(pixels.h)
        var crop = CGRect(x: 0, y: 0, width: iw, height: ih)
        if iw / ih > target { crop.size.width = (ih * target).rounded(); crop.origin.x = ((iw - crop.width) / 2).rounded() }
        else { crop.size.height = (iw / target).rounded(); crop.origin.y = ((ih - crop.height) / 2).rounded() }
        guard var src = image.cropping(to: crop) else { return nil }
        while src.width > pixels.w * 4 {
            guard let half = scaled(src, w: max(pixels.w, src.width / 3), h: max(pixels.h, src.height / 3)) else { break }
            src = half
        }
        return scaled(src, w: pixels.w, h: pixels.h)
    }

    private static func scaled(_ img: CGImage, w: Int, h: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// No screenshot in time: the mug's own selfie (it was holding the camera after all), drawn once.
    static let selfie: CGImage? = {
        let (pw, ph) = photoPixels
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pw, pixelsHigh: ph, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        guard let rep, let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        let cg = ctx.cgContext
        let sx = CGFloat(pw) / photoSize.width, sy = CGFloat(ph) / photoSize.height
        cg.translateBy(x: 0, y: CGFloat(ph)); cg.scaleBy(x: sx, y: -sy)          // top-down, in the photo's points
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        let r = NSRect(origin: .zero, size: photoSize)
        // a pink-to-purple party backdrop, a few fairy lights, the mug grinning in the middle, a heart
        gradientFill(NSBezierPath(rect: r), NSColor(srgbRed: 1.0, green: 0.62, blue: 0.70, alpha: 1), NSColor(srgbRed: 0.55, green: 0.32, blue: 0.85, alpha: 1))
        for (i, x) in stride(from: CGFloat(2), to: r.width, by: 4.2).enumerated() {
            let y: CGFloat = 2.0 + (i % 2 == 0 ? 0.6 : 0)
            bokehColors[i % bokehColors.count].blended(withFraction: 0.35, of: .white)!.setFill()
            NSBezierPath(ovalIn: NSRect(x: x - 0.7, y: y - 0.7, width: 1.4, height: 1.4)).fill()
        }
        var p = MascotPose(); p.mood = .happy
        p.wave = CGPoint(x: 1, y: 0.4)                                           // waving at the camera
        MascotArt.draw(p, feet: CGPoint(x: r.midX + 1, y: r.maxY + 0.2), height: 14.5)
        NSColor(srgbRed: 1.0, green: 0.30, blue: 0.45, alpha: 1).setFill()
        MascotArt.heartPath(center: CGPoint(x: r.maxX - 5.5, y: 7.5), size: 5).fill()
        NSColor.white.setFill()
        MascotArt.heartPath(center: CGPoint(x: r.minX + 5.0, y: 10.5), size: 3.2).fill()
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
    }()
}

// MARK: - The view

final class SnapScene: NSButton, MomentScene {

    /// No screenshot by then (seconds into the show): it develops into the mug's selfie instead.
    static let developTime = SnapTimeline.developTime
    /// The longest the show can run (the selfie case). With her screenshot it ends ~3.8 s after it appears.
    static let maxDuration = SnapTimeline.maxDuration

    let timeline = SnapTimeline()
    var onTap: (() -> Void)?
    var onHaptic: ((Bool) -> Void)?
    /// The clocks and the dice; previews replace them (and call tick() themselves).
    var now: () -> CFTimeInterval = { CACurrentMediaTime() }
    var date: () -> Date = { Date() }
    var random: () -> CGFloat = { .random(in: 0...1) }
    var log: (String) -> Void = { Log.write($0) }

    private(set) var framesDrawn = 0
    var isPlaying: Bool { timer != nil }
    /// The running clock's period (nil: no timer). For the preview.
    var frameInterval: TimeInterval? { timer?.timeInterval }

    private var timer: Timer?
    private var startedAt: CFTimeInterval = 0
    private var done: (() -> Void)?
    /// Her screenshot, already cut to the photo's pixels.
    private(set) var photo: CGImage?
    private var caption = ""
    private var decor = SnapDecor()

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
        timeline.onHaptic = { [weak self] firm in self?.onHaptic?(firm) }
        timeline.log = { [weak self] line in self?.log(line) }
    }

    required init?(coder: NSCoder) { fatalError("SnapScene is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    }

    deinit { timer?.invalidate() }

    /// Her screenshot (any size; nil is ignored). Call it whenever the file is there, before play() or during it: it
    /// is cut to the photo's pixels here, once, and fades in as the photo develops. After `developTime` (the selfie is
    /// developing) or a second time, it is not used.
    func show(image: CGImage?) {
        guard let image else { return }
        if isPlaying { timeline.advance(to: now() - startedAt) }
        guard !timeline.imageReady else { log("snap: another screenshot, the first one stays"); return }
        if isPlaying && (timeline.revealStart != nil || timeline.t >= SnapTimeline.developTime) {
            log(String(format: "snap: screenshot came too late (%.1f s), the selfie stays", timeline.t))
            return
        }
        guard let cut = SnapArt.cut(image) else { log("snap: screenshot could not be read"); return }
        photo = cut
        timeline.screenshotCame(playing: isPlaying)
        if let at = timeline.imageCameAt { log(String(format: "snap: screenshot came at %.1f s", at)) }
        else { log("snap: screenshot ready before the flash") }
        needsDisplay = true
    }

    func play(_ done: @escaping () -> Void) {
        timer?.invalidate()
        decor = SnapDecor.make(random)
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        caption = "📸 " + f.string(from: date())
        framesDrawn = 0
        startedAt = now()
        self.done = done
        // .common modes: a default-mode timer freezes while a touch is being tracked
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        timeline.begin()
        log("snap: flash on the bar at \(Int(bounds.width)) pt\(timeline.imageReady ? ", screenshot already here" : "")")
        needsDisplay = true
    }

    func stop() {
        guard timer != nil || done != nil else { return }
        timer?.invalidate(); timer = nil
        done = nil
        log(String(format: "snap: stopped at %.1f s, %d frames drawn", timeline.t, framesDrawn))
    }

    func tick() {
        guard isPlaying else { return }
        timeline.advance(to: now() - startedAt)
        needsDisplay = true
        guard timeline.finished else { return }
        timer?.invalidate(); timer = nil
        let finish = done
        done = nil
        let what = timeline.picture == .screenshot ? "her screenshot" : "the selfie"
        log(String(format: "snap: done after %.1f s with %@, %d frames drawn at %d pt", timeline.t, what, framesDrawn, Int(bounds.width)))
        finish?()
    }

    /// A tap anywhere (it arrives on the release): the host ends the moment.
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
        if isPlaying { framesDrawn += 1 }
        SnapArt.draw(timeline, photo: photo, caption: caption, decor: decor, in: bounds)
    }
}
