import Cocoa

// ===========================================================================
// The hospital's moving parts (src/Hospital.swift draws them every frame, between the cached layers): the people and
// what they push, the lift, the ER's sliding doors, the ambulance, the screens' traces, the centrifuge, the CT, the
// babies, the mug at the café counter, the green cross, steam, drips, the flag, the odd plane over the city.
// Every one is a function of the time it is given (seconds), so more frames only ever mean smoother, never faster.
// ===========================================================================

extension HospitalArt {

    /// Frames are drawn in this order; each stage draws only its own things.
    enum Stage { case back, front, glow }

    /// The pieces that live behind the people at the back (stage .back), in front of the front tile (.front), or
    /// after the night's dimming (.glow).
    /// Per department and stage, ms (the preview's cost hunt only).
    static var liveTimes: [String: Double]? = nil

    static func drawLive(_ stage: Stage, _ scene: HospitalScene, people: [FolkState], t: Double, env: Env, spriteScale: CGFloat?,
                         visible: ClosedRange<CGFloat> = -1e9...1e9) {
        let Lo = scene.layout
        for (i, d) in Lo.depts.enumerated() where Lo.rects[i].maxX + 30 >= visible.lowerBound && Lo.rects[i].minX - 30 <= visible.upperBound {
            let t0 = liveTimes == nil ? 0 : CACurrentMediaTime()
            defer { if liveTimes != nil { liveTimes!["\(d.key).\(stage)", default: 0] += (CACurrentMediaTime() - t0) * 1000 } }
            let r = Lo.rects[i]
            func X(_ u: CGFloat) -> CGFloat { r.minX + r.width * u }
            switch (d, stage) {
            case (.cafe, .back): liveMug(r, t: t, env: env)
            case (.cafe, .front): steam(CGPoint(x: X((HU.cafeMachine.0 + HU.cafeMachine.1) / 2), y: 11.0), t: t, n: 3)
            case (.maternity, .back): babies(r, t: t, env: env)
            case (.maternity, .glow): maternityGlow(r, t: t, env: env)
            case (.pharmacy, .glow): neonCross(r, t: t, env: env)
            case (.elevator, .back): elevatorLive(r, scene, people: people, t: t, spriteScale: spriteScale)
            case (.elevator, .glow): elevatorIndicator(r, scene, people: people, t: t)
            case (.icu, .back): for u in HU.icuIV { drip(CGPoint(x: X(u), y: 10.8), t: t + Double(u) * 3) }
            case (.icu, .glow):
                let s = icuScreens(r)
                trace(s[0].insetBy(dx: 0.5, dy: 1.6), t: t, bpm: 68, color: rgb(0.35, 1, 0.45), seed: 1)
                trace(s[1].insetBy(dx: 0.5, dy: 1.6), t: t, bpm: 74, color: rgb(0.35, 1, 0.45), seed: 2)
            case (.or, .back): breathingBag(r, t: t)
            case (.or, .glow):
                let m = NSRect(x: X(HU.orMachine.0) + 0.4, y: 5.4, width: X(HU.orMachine.1) - X(HU.orMachine.0) - 0.8, height: 5.0)
                trace(m.insetBy(dx: 0.5, dy: 1.4), t: t, bpm: 72, color: rgb(0.35, 1, 0.45), seed: 3)
                let pulse = 0.5 + 0.5 * CGFloat(sin(t * 2.2))
                glow(CGPoint(x: X(0.02) + 6, y: 4.5), 6, rgb(1, 0.2, 0.2), 0.20 + 0.25 * pulse)
            case (.lab, .back): centrifuge(r, t: t)
            case (.lab, .glow):
                let on = Int(t * 2) % 2 == 0
                dot(CGPoint(x: X(HU.labCentrifuge) + 2.6, y: 14.4), 0.45, on ? rgb(0.3, 1, 0.45) : rgb(0.1, 0.4, 0.2))
            case (.xray, .back): ctTable(r, t: t, env: env)
            case (.xray, .glow): ctGlow(r, t: t)
            case (.er, .back): secondHand(CGPoint(x: X(HU.erClock), y: 7.0), t: t, env: env)
            case (.er, .front): erDoors(r, people: people, t: t)
            case (.er, .glow):
                let bm = NSRect(x: X(0.85), y: 5.0, width: X(0.93) - X(0.85), height: 4.8)
                trace(bm.insetBy(dx: 0.4, dy: 1.5), t: t, bpm: 88, color: rgb(0.35, 1, 0.45), seed: 4)
                // the football moves about the TV
                let tv = NSRect(x: X(0.48), y: 4.4, width: X(0.64) - X(0.48), height: 6.4)
                tvPlayers(tv, t: t)
            case (.bay, .back): bayLive(r, scene, t: t, env: env)
            case (.bay, .glow): sirenGlow(scene, t: t)
            default: break
            }
        }
        if stage == .glow { zzzs(people.filter { visible.contains($0.x) }, t: t) }
    }

    // MARK: People and what they push

    /// Everyone in `lane` (back or front), left to right, with what they push or hold.
    static func drawPeople(_ people: [FolkState], back: Bool, t: Double, spriteScale: CGFloat?, visible: ClosedRange<CGFloat> = -1e9...1e9) {
        let mid = (HospitalLayout.backLane + HospitalLayout.frontLane) / 2
        let lo = visible.lowerBound - 24, hi = visible.upperBound + 24          // what they push reaches ~22 pt ahead
        let row = people.filter { $0.visible && !$0.inElevator && (($0.feet < mid) == back) && $0.x >= lo && $0.x <= hi }.sorted { $0.x < $1.x }
        for p in row { drawPerson(p, t: t, spriteScale: spriteScale) }
    }

    static func drawPerson(_ p: FolkState, t: Double, spriteScale: CGFloat?) {
        let f = p.facing
        let feet = CGPoint(x: p.x, y: p.feet)
        switch p.prop {
        case .cart where p.act.pushes: drawCart(x: p.x + f * 7.0, to: p.x + f * 15.5, feet: p.feet)
        case .wheelchair(let pat) where p.act.pushes:
            drawWheelchair(x: p.x, f: f, feet: p.feet, patient: p.cargo ? pat : nil, t: t, spriteScale: spriteScale)
        case .stretcher(let pat) where p.act.pushes:
            drawStretcher(from: p.x + f * 6.5, to: p.x + f * 21.5, feet: p.feet, patient: p.cargo ? pat : nil, t: t)
        case .ivPole: drawIVPole(x: p.x + f * 5.6, feet: p.feet, t: t)
        case .mopBucket: drawBucket(x: p.x - f * 7.5, feet: p.feet)
        case .chair(let c): drawChair(x: p.x, f: f, feet: p.feet, color: c)
        default: break
        }
        FolkArt.draw(p.look, p.pose, carry: p.carry, feet: feet, facing: f, scale: spriteScale)
        if case .balloon(let c) = p.prop, p.carry == .balloon {
            let h = FolkArt.handB(p.look, p.pose, carry: p.carry, feet: feet, facing: f)
            drawBalloon(from: h, color: c, t: t + Double(p.x) * 0.1, lift: p.look.scale < 0.7 ? 7.5 : 9.5)
        }
    }

    static func drawCart(x a: CGFloat, to b: CGFloat, feet y: CGFloat) {
        let x0 = min(a, b), x1 = max(a, b)
        let body = NSRect(x: x0, y: y - 10.6, width: x1 - x0, height: 8.6)
        FolkArt.solid(NSBezierPath(roundedRect: body, xRadius: 0.8, yRadius: 0.8), rgb(0.90, 0.92, 0.96), rgb(0.76, 0.80, 0.88), line: 0.45)
        for k in 0..<3 {
            let dr = NSRect(x: x0 + 0.8, y: y - 9.6 + CGFloat(k) * 2.6, width: x1 - x0 - 1.6, height: 2.1)
            round(dr, 0.3, [rgb(0.40, 0.62, 0.92), rgb(0.95, 0.70, 0.30), rgb(0.90, 0.40, 0.46)][k])
            fill(NSRect(x: dr.midX - 1, y: dr.midY - 0.15, width: 2, height: 0.3), .white)
        }
        // what is on top: a sharps box, a few boxes
        round(NSRect(x: x0 + 1, y: y - 12.4, width: 2.6, height: 1.8), 0.3, rgb(0.95, 0.85, 0.20))
        round(NSRect(x: x1 - 3.6, y: y - 11.8, width: 2.6, height: 1.2), 0.3, .white, edge: ink.withAlphaComponent(0.3), line: 0.25)
        for wx in [x0 + 1.4, x1 - 1.4] { dot(CGPoint(x: wx, y: y - 0.9), 0.9, rgb(0.20, 0.20, 0.24)) }
    }

    static func drawWheelchair(x: CGFloat, f: CGFloat, feet y: CGFloat, patient: FolkLook?, t: Double, spriteScale: CGFloat?) {
        let frame = rgb(0.30, 0.32, 0.40)
        let back = x + f * 7.6, seatA = x + f * 8.4, seatB = x + f * 15.0
        line(CGPoint(x: back, y: y - 8.4), CGPoint(x: back + f * 0.6, y: y - 4.0), frame, 0.7)
        line(CGPoint(x: back - f * 0.6, y: y - 8.6), CGPoint(x: back + f * 0.4, y: y - 8.6), frame, 0.8)
        if let pat = patient {
            FolkArt.draw(pat, .sit(Int(t / 1.5) % 2), carry: .none, feet: CGPoint(x: x + f * 12.4, y: y), facing: f, scale: spriteScale)
        }
        line(CGPoint(x: seatA, y: y - 4.0), CGPoint(x: seatB, y: y - 4.0), frame, 0.8)
        line(CGPoint(x: seatB, y: y - 4.0), CGPoint(x: seatB + f * 1.6, y: y - 0.6), frame, 0.6)
        let wheel = NSBezierPath(ovalIn: NSRect(x: x + f * 11.0 - 3.0, y: y - 6.0, width: 6.0, height: 6.0))
        frame.setStroke(); wheel.lineWidth = 0.8; wheel.stroke()
        dot(CGPoint(x: x + f * 11.0, y: y - 3.0), 0.5, frame)
        dot(CGPoint(x: seatB + f * 1.6, y: y - 0.6), 0.7, rgb(0.20, 0.20, 0.24))
    }

    static func drawStretcher(from a: CGFloat, to b: CGFloat, feet y: CGFloat, patient: FolkLook?, t: Double) {
        let x0 = min(a, b), x1 = max(a, b)
        let frame = rgb(0.62, 0.64, 0.72)
        line(CGPoint(x: x0 + 2, y: y - 7.0), CGPoint(x: x1 - 2, y: y - 2.0), frame, 0.5)
        line(CGPoint(x: x1 - 2, y: y - 7.0), CGPoint(x: x0 + 2, y: y - 2.0), frame, 0.5)
        round(NSRect(x: x0, y: y - 8.0, width: x1 - x0, height: 1.2), 0.5, rgb(0.86, 0.88, 0.94), edge: ink.withAlphaComponent(0.4), line: 0.3)
        round(NSRect(x: x0 + 0.4, y: y - 9.2, width: x1 - x0 - 0.8, height: 1.4), 0.6, rgb(0.98, 0.70, 0.30))
        if let p = patient {
            drawLying(head: CGPoint(x: x0 + 3.4, y: y - 12.2), toward: 1, length: x1 - x0 - 4.0, bedTop: y - 9.2, skin: p.skin, hair: p.hairColor,
                      hairLong: p.hair == .long, blanket: rgb(0.36, 0.58, 0.90), awake: true)
        }
        for wx in [x0 + 1.6, x1 - 1.6] { dot(CGPoint(x: wx, y: y - 0.9), 0.9, rgb(0.20, 0.20, 0.24)) }
    }

    static func drawIVPole(x: CGFloat, feet y: CGFloat, t: Double) {
        line(CGPoint(x: x, y: y - 20.5), CGPoint(x: x, y: y - 0.8), rgb(0.72, 0.74, 0.80), 0.5)
        line(CGPoint(x: x - 1.8, y: y - 0.6), CGPoint(x: x + 1.8, y: y - 0.6), rgb(0.40, 0.40, 0.46), 0.6)
        round(NSRect(x: x - 1.3, y: y - 20.0, width: 2.6, height: 3.4), 0.9, rgb(0.86, 0.94, 1, 0.9), edge: rgb(0.6, 0.7, 0.8), line: 0.3)
        fill(NSRect(x: x - 0.9, y: y - 18.4, width: 1.8, height: 1.5), rgb(0.95, 0.86, 0.50, 0.9))
        drip(CGPoint(x: x, y: y - 16.4), t: t)
    }

    /// A visitor's chair behind someone sitting (its back on the side away from where they face).
    static func drawChair(x: CGFloat, f: CGFloat, feet y: CGFloat, color: NSColor) {
        let seat = NSRect(x: x - 2.4, y: y - 4.9, width: 6.2, height: 1.1)
        line(CGPoint(x: x - f * 2.6, y: y - 12.0), CGPoint(x: x - f * 2.6, y: y - 0.6), darker(color, 0.3), 0.7)
        round(NSRect(x: x - f * 2.6 - 1.0, y: y - 12.4, width: 2.0, height: 7.0), 0.8, color, edge: ink.withAlphaComponent(0.5), line: 0.35)
        round(f > 0 ? seat : NSRect(x: x - 3.8, y: seat.minY, width: 6.2, height: 1.1), 0.5, color, edge: ink.withAlphaComponent(0.5), line: 0.35)
        line(CGPoint(x: x + f * 3.0, y: y - 4.0), CGPoint(x: x + f * 3.2, y: y - 0.4), darker(color, 0.3), 0.6)
    }

    static func drawBucket(x: CGFloat, feet y: CGFloat) {
        round(NSRect(x: x - 2.6, y: y - 5.0, width: 5.2, height: 4.2), 0.6, rgb(1.0, 0.82, 0.18), edge: ink.withAlphaComponent(0.5), line: 0.4)
        fill(NSRect(x: x - 2.2, y: y - 5.4, width: 4.4, height: 0.7), rgb(0.40, 0.60, 0.95, 0.8))
        line(CGPoint(x: x + 1.8, y: y - 5.0), CGPoint(x: x + 2.6, y: y - 8.4), rgb(0.60, 0.60, 0.66), 0.5)
        for wx in [x - 1.8, x + 1.8] { dot(CGPoint(x: wx, y: y - 0.6), 0.6, rgb(0.2, 0.2, 0.24)) }
    }

    static func drawBalloon(from h: CGPoint, color: NSColor, t: Double, lift: CGFloat) {
        let sway = CGFloat(sin(t * 1.3)) * 0.9
        let c = CGPoint(x: h.x + sway + 0.8, y: h.y - lift + CGFloat(sin(t * 1.9)) * 0.4)
        let s = NSBezierPath(); s.move(to: h); s.curve(to: CGPoint(x: c.x, y: c.y + 2.8), controlPoint1: CGPoint(x: h.x + 0.8, y: h.y - 2), controlPoint2: CGPoint(x: c.x - sway, y: c.y + 4.5))
        s.lineWidth = 0.3; rgb(0.85, 0.85, 0.9).setStroke(); s.stroke()
        FolkArt.solid(NSBezierPath(ovalIn: NSRect(x: c.x - 2.2, y: c.y - 2.8, width: 4.4, height: 5.4)), lighter(color, 0.15), darker(color, 0.12), line: 0.4)
        oval(NSRect(x: c.x - 1.3, y: c.y - 2.0, width: 1.1, height: 1.5), NSColor.white.withAlphaComponent(0.55))
        let knot = NSBezierPath(); knot.move(to: CGPoint(x: c.x - 0.5, y: c.y + 3.1)); knot.line(to: CGPoint(x: c.x + 0.5, y: c.y + 3.1)); knot.line(to: CGPoint(x: c.x, y: c.y + 2.5)); knot.close()
        darker(color, 0.15).setFill(); knot.fill()
    }

    // MARK: Screens, drips and steam

    /// A sweeping ECG on a monitor: the beat moves left to right, a gap clears ahead of the sweep.
    static func trace(_ r: NSRect, t: Double, bpm: Double, color: NSColor, seed: Int) {
        let beat = 60 / bpm
        let sweep = 2.4                                      // seconds across the screen
        let u = CGFloat(t.truncatingRemainder(dividingBy: sweep) / sweep)
        let head = r.minX + r.width * u
        func y(_ x: CGFloat) -> CGFloat {
            let tt = t - Double((head - x) / r.width) * sweep
            var ph = (tt + Double(seed) * 0.21).truncatingRemainder(dividingBy: beat) / beat
            if ph < 0 { ph += 1 }
            let p = 0.12 * exp(-pow((ph - 0.10) / 0.025, 2))
            let qrs = -0.18 * exp(-pow((ph - 0.20) / 0.008, 2)) + 1.0 * exp(-pow((ph - 0.225) / 0.010, 2)) - 0.28 * exp(-pow((ph - 0.25) / 0.010, 2))
            let tw = 0.22 * exp(-pow((ph - 0.45) / 0.05, 2))
            return r.maxY - r.height * 0.25 - r.height * 0.7 * CGFloat(p + qrs + tw)
        }
        let path = NSBezierPath()
        var x = r.minX, started = false
        while x <= r.maxX {
            let ahead = x > head && x < head + r.width * 0.12
            if ahead { started = false } else {
                if !started { path.move(to: CGPoint(x: x, y: y(x))); started = true } else { path.line(to: CGPoint(x: x, y: y(x))) }
            }
            x += 0.35
        }
        path.lineWidth = 0.45; path.lineJoinStyle = .round; color.setStroke(); path.stroke()
        dot(CGPoint(x: head, y: y(head)), 0.45, lighter(color, 0.5))
    }

    static func drip(_ c: CGPoint, t: Double) {
        let u = CGFloat(t.truncatingRemainder(dividingBy: 1.3) / 1.3)
        if u < 0.7 { dot(CGPoint(x: c.x, y: c.y + 1.2 * u / 0.7), 0.28, rgb(0.85, 0.92, 1, 0.95)) }
    }

    static func steam(_ c: CGPoint, t: Double, n: Int) {
        for i in 0..<n {
            let ph = t * 0.9 + Double(i) * 0.73
            let rise = CGFloat(ph.truncatingRemainder(dividingBy: 2.2)) / 2.2
            let w = NSBezierPath()
            let x0 = c.x + CGFloat(i - 1) * 0.9
            w.move(to: CGPoint(x: x0, y: c.y))
            w.curve(to: CGPoint(x: x0 + CGFloat(sin(ph * 2)) * 0.7, y: c.y - 4.0 * (0.35 + 0.65 * rise)),
                    controlPoint1: CGPoint(x: x0 + 1.0, y: c.y - 1.4), controlPoint2: CGPoint(x: x0 - 1.0, y: c.y - 2.6))
            NSColor.white.withAlphaComponent(0.85 * (1 - rise)).setStroke(); w.lineWidth = 0.6; w.lineCapStyle = .round; w.stroke()
        }
    }

    static func secondHand(_ c: CGPoint, t: Double, env: Env) {
        let s = CGFloat(t.truncatingRemainder(dividingBy: 60)) / 60 * 2 * .pi
        line(c, CGPoint(x: c.x + sin(s) * 2.2, y: c.y - cos(s) * 2.2), rgb(0.90, 0.15, 0.20), 0.25)
        dot(c, 0.35, rgb(0.2, 0.2, 0.24))
    }

    // MARK: The café's mug

    /// The mug is the barista, on the counter: it serves (a hop and a sparkle) every few seconds; at night it naps.
    static func liveMug(_ r: NSRect, t: Double, env: Env) {
        let x = r.minX + r.width * HU.cafeMug
        var pose = MascotPose()
        let cycle = t.truncatingRemainder(dividingBy: 7.0)
        if env.night {
            pose.mood = .asleep
            pose.zStep = Int(t / 0.8) % 4
        } else {
            pose.mood = cycle < 1.2 ? .happy : .neutral
            if cycle < 0.6 { pose.lift = 2.6 * CGFloat(sin(.pi * cycle / 0.6)); pose.squash = -0.12 * CGFloat(sin(.pi * cycle / 0.6)) }
            else if cycle < 0.75 { pose.squash = 0.25 * CGFloat(1 - (cycle - 0.6) / 0.15) }
            pose.look = CGFloat(sin(t * 0.6)) * 0.7
            pose.blink = (t + 1.3).truncatingRemainder(dividingBy: 3.7) < 0.12 ? 1 : 0
            if cycle > 1.0 && cycle < 2.8 { pose.wave = CGPoint(x: -1, y: CGFloat(sin((cycle - 1.0) * 2 * .pi * 1.4))) }
        }
        let feet = CGPoint(x: x, y: 18.0)
        MascotArt.draw(pose, feet: feet, height: 10.5)
        if !env.night && cycle < 1.0 { MascotArt.drawSparkles(age: CGFloat(cycle), feet: CGPoint(x: x, y: 17), scale: 0.45) }
    }

    // MARK: Maternity

    static func babies(_ r: NSRect, t: Double, env: Env) {
        for (i, u) in HU.cribs.enumerated() {
            let cx = r.minX + r.width * u
            let k = CGFloat(sin(t * (1.6 + Double(i) * 0.3) + Double(i)))
            let pink = i != 1
            let bundle = NSBezierPath(roundedRect: NSRect(x: cx - 3.0, y: 16.0 + 0.15 * k, width: 5.0, height: 2.6), xRadius: 1.3, yRadius: 1.3)
            FolkArt.solid(bundle, pink ? rgb(1, 0.82, 0.90) : rgb(0.80, 0.90, 1), pink ? rgb(0.96, 0.66, 0.78) : rgb(0.62, 0.76, 0.96), line: 0.4)
            let head = CGPoint(x: cx + 2.4, y: 16.2 + 0.2 * k)
            FolkArt.solid(NSBezierPath(ovalIn: NSRect(x: head.x - 1.7, y: head.y - 1.7, width: 3.4, height: 3.4)), FolkArt.skins[[1, 5, 2][i]].0, line: 0.4)
            FolkArt.faceInk.setStroke()
            let crying = env.night && i == 2 && t.truncatingRemainder(dividingBy: 14) < 2.4
            for s in [CGFloat(-1), 1] {
                let e = NSBezierPath()
                e.move(to: CGPoint(x: head.x + s * 0.7 - 0.35, y: head.y)); e.curve(to: CGPoint(x: head.x + s * 0.7 + 0.35, y: head.y), controlPoint1: CGPoint(x: head.x + s * 0.7 - 0.1, y: head.y + 0.4), controlPoint2: CGPoint(x: head.x + s * 0.7 + 0.1, y: head.y + 0.4))
                e.lineWidth = 0.3; e.stroke()
            }
            if crying { oval(NSRect(x: head.x - 0.4, y: head.y + 0.6, width: 0.8, height: 0.8), FolkArt.faceInk) }
            // a tiny hand that waves now and then
            if !env.night && (t + Double(i) * 2).truncatingRemainder(dividingBy: 5) < 1.2 {
                dot(CGPoint(x: cx + 0.2 + 0.4 * k, y: 15.4 - 0.5 * abs(k)), 0.6, FolkArt.skins[1].0)
            }
        }
    }

    static func maternityGlow(_ r: NSRect, t: Double, env: Env) {
        if env.night {
            let c = r.minX + r.width * HU.cribs[2]
            let u = t.truncatingRemainder(dividingBy: 14)
            if u < 2.4 { text("wah!", font(2.6, .heavy), NSColor.white.withAlphaComponent(0.9), x: c + 4, midY: 12.6 - CGFloat(u) * 0.4) }
            return
        }
        // hearts float up from mum and her baby
        let b0 = r.minX + r.width * HU.momBed.0
        for k in 0..<2 {
            let u = CGFloat((t + Double(k) * 2.1).truncatingRemainder(dividingBy: 4.2) / 4.2)
            let c = CGPoint(x: b0 + 10 + CGFloat(k) * 4 + 1.2 * CGFloat(sin(Double(u) * 8)), y: 14.0 - 8.0 * u)
            rgb(1, 0.36, 0.55, 0.9 * (1 - u)).setFill()
            MascotArt.heartPath(center: c, size: 2.6).fill()
        }
    }

    // MARK: The pharmacy's green cross

    /// Lebanese pharmacies' crosses dance: the arms light one after another, then the whole cross blinks twice.
    static func neonCross(_ r: NSRect, t: Double, env: Env) {
        let cross = NSRect(x: r.minX + r.width * HU.pharmCross.0, y: 4.2, width: r.width * (HU.pharmCross.1 - HU.pharmCross.0), height: 9.0)
        let c = CGPoint(x: cross.midX, y: cross.midY), a = min(cross.width, cross.height) * 0.5
        let cycle = t.truncatingRemainder(dividingBy: 4.0)
        let arms: [NSRect] = [
            NSRect(x: c.x - a * 0.26, y: c.y - a + 0.5, width: a * 0.52, height: a * 0.72),
            NSRect(x: c.x + a * 0.28, y: c.y - a * 0.26, width: a * 0.72 - 0.5, height: a * 0.52),
            NSRect(x: c.x - a * 0.26, y: c.y + a * 0.28, width: a * 0.52, height: a * 0.72 - 0.5),
            NSRect(x: c.x - a + 0.5, y: c.y - a * 0.26, width: a * 0.72 - 0.5, height: a * 0.52),
        ]
        let middle = NSRect(x: c.x - a * 0.26, y: c.y - a * 0.26, width: a * 0.52, height: a * 0.52)
        let lit = rgb(0.30, 1.0, 0.50), dim = rgb(0.08, 0.36, 0.18)
        var on = [false, false, false, false]
        var mid = true
        if cycle < 2.0 { for k in 0..<4 where cycle >= Double(k) * 0.45 { on[k] = true } }
        else if cycle < 3.2 { let b = Int((cycle - 2.0) / 0.3) % 2 == 0; on = [b, b, b, b]; mid = b }
        else { on = [true, true, true, true] }
        for (k, arm) in arms.enumerated() { round(arm, 0.4, on[k] ? lit : dim) }
        round(middle, 0.3, mid ? lit : dim)
        if on.allSatisfy({ $0 }) && mid { glow(c, a * 1.6, lit, 0.30) }
    }

    // MARK: The lift

    /// When the lift's doors stand open (0 shut ... 1 open): someone is about to step in or has just come out.
    static func elevatorOpen(_ people: [FolkState], scene: HospitalScene, t: Double) -> CGFloat {
        scene.layout.has(.elevator) ? scene.liftOpen(at: t) : 0
    }

    static func elevatorLive(_ r: NSRect, _ scene: HospitalScene, people: [FolkState], t: Double, spriteScale: CGFloat?) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let door = elevatorDoor(r)
        let open = elevatorOpen(people, scene: scene, t: t)
        let gap = door.width / 2 * open
        let opening = NSRect(x: door.midX - gap, y: door.minY, width: 2 * gap, height: door.height)
        if gap > 0.05 {
            // the cab inside: warm light, a mirror, a rail
            g.saveGState(); g.clip(to: opening)
            vgrad(door, rgb(0.98, 0.90, 0.72), rgb(0.80, 0.66, 0.50))
            fill(NSRect(x: door.minX + 2, y: door.minY + 3, width: door.width - 4, height: 7), rgb(0.86, 0.90, 0.96, 0.7))
            fill(NSRect(x: door.minX, y: 16.4, width: door.width, height: 0.6), rgb(0.72, 0.72, 0.78))
            for p in people where p.inElevator && p.visible {
                drawPerson(p, t: t, spriteScale: spriteScale)
            }
            g.restoreGState()
        }
        // the two steel leaves
        for s in [CGFloat(-1), 1] {
            let leaf = s < 0 ? NSRect(x: door.minX, y: door.minY, width: door.width / 2 - gap, height: door.height)
                             : NSRect(x: door.midX + gap, y: door.minY, width: door.width / 2 - gap, height: door.height)
            guard leaf.width > 0.05 else { continue }
            vgrad(leaf, rgb(0.86, 0.88, 0.92), rgb(0.66, 0.68, 0.74))
            rgb(0.95, 0.96, 0.98, 0.5).setStroke()
            let sheen = NSBezierPath(); sheen.move(to: CGPoint(x: leaf.minX + leaf.width * 0.3, y: leaf.minY + 1)); sheen.line(to: CGPoint(x: leaf.minX + leaf.width * 0.3, y: leaf.maxY - 1))
            sheen.lineWidth = 0.4; sheen.stroke()
            fill(NSRect(x: s < 0 ? leaf.maxX - 0.3 : leaf.minX, y: leaf.minY, width: 0.3, height: leaf.height), rgb(0.40, 0.42, 0.48))
        }
    }

    static func elevatorIndicator(_ r: NSRect, _ scene: HospitalScene, people: [FolkState], t: Double) {
        let open = elevatorOpen(people, scene: scene, t: t)
        let floor = open > 0.01 ? 2 : 1 + Int((t / 2.6).truncatingRemainder(dividingBy: 6))
        let up = Int(t / 15.6) % 2 == 0
        let c = CGPoint(x: r.midX, y: 4.8)
        text("\(floor)", NSFont.monospacedDigitSystemFont(ofSize: 2.8, weight: .heavy), rgb(1, 0.66, 0.20), x: c.x - 1.0, midY: c.y)
        if open < 0.01 {
            let a = NSBezierPath()
            let dy: CGFloat = up ? -1 : 1
            a.move(to: CGPoint(x: c.x + 1.4, y: c.y + 0.8 * dy)); a.line(to: CGPoint(x: c.x + 3.0, y: c.y + 0.8 * dy)); a.line(to: CGPoint(x: c.x + 2.2, y: c.y - 0.8 * dy)); a.close()
            rgb(1, 0.66, 0.20).setFill(); a.fill()
        }
    }

    // MARK: The ER's sliding doors

    static func erDoorOpen(_ r: NSRect, people: [FolkState]) -> CGFloat {
        let dx = r.maxX
        var k: CGFloat = 0
        for p in people where p.visible && !p.inElevator {
            var reach: CGFloat = 13
            if case .stretcher = p.prop, p.act.pushes { reach = 30 }
            let d = abs(p.x - dx)
            if d < reach { k = max(k, min(1, (reach - d) / 5)) }
        }
        return k
    }

    static func erDoors(_ r: NSRect, people: [FolkState], t: Double) {
        let d = erDoor(r)
        let open = erDoorOpen(r, people: people)
        let half = d.width / 2
        let slide = (half - 0.6) * open
        for s in [CGFloat(-1), 1] {
            let leaf = s < 0 ? NSRect(x: d.minX - slide, y: d.minY, width: half, height: d.height) : NSRect(x: d.midX + slide, y: d.minY, width: half, height: d.height)
            fill(leaf, rgb(0.70, 0.86, 0.96, 0.30))
            round(leaf, 0.2, .clear, edge: rgb(0.62, 0.64, 0.70), line: 0.6)
            line(CGPoint(x: leaf.minX + 1.2, y: leaf.minY + 2), CGPoint(x: leaf.minX + 2.4, y: leaf.minY + 6), NSColor.white.withAlphaComponent(0.6), 0.35)
        }
    }

    // MARK: Lab and radiology

    static func centrifuge(_ r: NSRect, t: Double) {
        let c = CGPoint(x: r.minX + r.width * HU.labCentrifuge - 0.6, y: 13.2)
        oval(NSRect(x: c.x - 2.6, y: c.y - 1.1, width: 5.2, height: 2.0), rgb(0.80, 0.82, 0.90), edge: ink.withAlphaComponent(0.4), line: 0.3)
        let a = CGFloat(t * 9.0)
        for k in 0..<3 {
            let ang = a + CGFloat(k) * 2 * .pi / 3
            dot(CGPoint(x: c.x + cos(ang) * 1.7, y: c.y + sin(ang) * 0.55), 0.35, LabSortArt.reagent(k).color)
        }
    }

    /// The CT table slides the patient into the ring and back out (16 s), drawn between the bore and the ring's face.
    static func ctPhase(_ t: Double) -> CGFloat {
        let u = t.truncatingRemainder(dividingBy: 16)
        func ease(_ x: Double) -> CGFloat { let v = CGFloat(min(1, max(0, x))); return v * v * (3 - 2 * v) }
        if u < 3 { return 0 }
        if u < 6 { return ease((u - 3) / 3) }
        if u < 12 { return 1 }
        return 1 - ease((u - 12) / 3)
    }

    static func ctTable(_ r: NSRect, t: Double, env: Env) {
        let ring = ctRing(r)
        let k = ctPhase(t)
        let len: CGFloat = 16
        let x0 = r.minX + r.width * HU.ctTable.0 + 1 + (ring.c.x - (r.minX + r.width * HU.ctTable.0) - len + 2) * k
        round(NSRect(x: x0, y: 18.6, width: len, height: 1.6), 0.6, rgb(0.92, 0.93, 0.97), edge: ink.withAlphaComponent(0.4), line: 0.3)
        drawLying(head: CGPoint(x: x0 + len - 3.2, y: 15.6), toward: -1, length: len - 5, bedTop: 18.6, skin: 3, hair: 1, blanket: rgb(0.40, 0.62, 0.92), awake: false)
    }

    static func ctGlow(_ r: NSRect, t: Double) {
        let ring = ctRing(r)
        let scanning = ctPhase(t) > 0.98
        let a = CGFloat(t * (scanning ? 7 : 1.2))
        let mid = (ring.outer + ring.inner) / 2
        for k in 0..<16 {
            let ang = CGFloat(k) / 16 * 2 * .pi
            let lit = scanning ? (0.5 + 0.5 * cos(ang - a)) : 0.35
            dot(CGPoint(x: ring.c.x + cos(ang) * mid, y: ring.c.y + sin(ang) * mid), 0.32, rgb(0.35, 0.75, 1, 0.35 + 0.6 * lit))
        }
        if scanning { glow(ring.c, ring.inner + 1.5, rgb(0.5, 0.8, 1), 0.25) }
    }

    static func tvPlayers(_ tv: NSRect, t: Double) {
        let ball = CGPoint(x: tv.midX + CGFloat(sin(t * 0.9)) * tv.width * 0.35, y: tv.midY + 0.6 + CGFloat(sin(t * 1.7)) * 1.2)
        for k in 0..<4 {
            let px = tv.minX + tv.width * (0.2 + 0.2 * CGFloat(k)) + CGFloat(sin(t * 0.8 + Double(k))) * 1.5
            dot(CGPoint(x: px, y: tv.midY + 1.0 + CGFloat(k % 2) * 1.2), 0.4, k % 2 == 0 ? rgb(1, 0.2, 0.25) : .white)
        }
        dot(ball, 0.3, .white)
    }

    static func breathingBag(_ r: NSRect, t: Double) {
        let x = r.minX + r.width * HU.orMachine.0 - 0.8
        let k = CGFloat(0.5 + 0.5 * sin(t * 2 * .pi / 4.2))
        line(CGPoint(x: x + 1.2, y: 13.0), CGPoint(x: x, y: 15.0), rgb(0.40, 0.44, 0.52), 0.5)
        oval(NSRect(x: x - 1.0 - 0.5 * k, y: 15.0, width: 2.0 + k, height: 3.4 + 0.6 * k), rgb(0.24, 0.30, 0.42), edge: ink.withAlphaComponent(0.4), line: 0.3)
    }

    // MARK: Outside

    static func bayLive(_ r: NSRect, _ scene: HospitalScene, t: Double, env: Env) {
        // a plane over the city now and then (MEA, a cedar on its tail)
        let pu = t.truncatingRemainder(dividingBy: 71)
        if pu < 12 && !env.night {
            let k = CGFloat(pu / 12)
            let px = r.maxX + 6 - (r.width + 20) * k, py = 9.0 - 2.0 * k
            fill(NSRect(x: px - 3.4, y: py - 0.5, width: 6.8, height: 1.0), .white)
            let tail = NSBezierPath(); tail.move(to: CGPoint(x: px + 2.6, y: py - 0.4)); tail.line(to: CGPoint(x: px + 3.6, y: py - 2.2)); tail.line(to: CGPoint(x: px + 3.6, y: py)); tail.close()
            rgb(0.85, 0.2, 0.2).setFill(); tail.fill()
            let wing = NSBezierPath(); wing.move(to: CGPoint(x: px - 0.6, y: py)); wing.line(to: CGPoint(x: px + 1.4, y: py + 1.6)); wing.line(to: CGPoint(x: px + 1.8, y: py)); wing.close()
            rgb(0.85, 0.86, 0.9).setFill(); wing.fill()
        }
        // the flag of Lebanon on its pole
        let fx = r.minX + r.width * HU.bayFlag
        drawFlag(at: CGPoint(x: fx + 0.25, y: 4.8), t: t)
        // the ambulance
        guard let amb = scene.ambulance else { return }
        let s = amb.state(at: t)
        guard s.visible else { return }
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let wheels: CGFloat = 26.8
        g.saveGState()
        g.translateBy(x: s.rear, y: wheels)
        g.scaleBy(x: HospitalAmbulance.scale, y: HospitalAmbulance.scale)
        let blink = (t + 0.4).truncatingRemainder(dividingBy: 3.6) < 0.12
        AmbulanceArt.drawAmbulance(at: .zero, lean: 0, siren: s.siren, face: s.moving ? .normal : (blink ? .shut : .happy), onBoard: 0,
                                   wheel: s.rear * 1.0 / HospitalAmbulance.scale)
        if s.door > 0.01 {
            // the back doors, swung open (seen edge on) and the dark inside
            fill(NSRect(x: -0.1, y: -10.4, width: 0.5, height: 8.0), rgb(0.12, 0.12, 0.16))
            round(NSRect(x: -0.6 - 4.4 * s.door, y: -10.6, width: 4.4 * s.door + 0.4, height: 8.6), 0.4, rgb(0.97, 0.97, 0.99), edge: ink.withAlphaComponent(0.6), line: 0.3)
        }
        g.restoreGState()
    }

    static func sirenGlow(_ scene: HospitalScene, t: Double) {
        guard let amb = scene.ambulance else { return }
        let s = amb.state(at: t)
        guard s.visible, s.siren >= 0 else { return }
        let k = HospitalAmbulance.scale
        let y = 26.8 - 12.0 * k
        let red = CGPoint(x: s.rear + 5.3 * k, y: y), blue = CGPoint(x: s.rear + 11.1 * k, y: y)
        if s.siren == 0 { glow(red, 14, rgb(1, 0.2, 0.25), 0.40) } else { glow(blue, 14, rgb(0.3, 0.55, 1), 0.40) }
    }

    /// Red, white, red, the green cedar in the middle, rippling.
    static func drawFlag(at o: CGPoint, t: Double) {
        let w: CGFloat = 7.2, h: CGFloat = 4.8
        func pt(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
            CGPoint(x: o.x + u * w, y: o.y + v * h + CGFloat(sin(t * 3.2 - Double(u) * 4)) * 0.5 * u)
        }
        func band(_ v0: CGFloat, _ v1: CGFloat, _ c: NSColor) {
            let p = NSBezierPath()
            p.move(to: pt(0, v0))
            for k in 1...6 { p.line(to: pt(CGFloat(k) / 6, v0)) }
            for k in (0...6).reversed() { p.line(to: pt(CGFloat(k) / 6, v1)) }
            p.close(); c.setFill(); p.fill()
        }
        band(0, 0.25, rgb(0.90, 0.12, 0.16)); band(0.25, 0.75, .white); band(0.75, 1, rgb(0.90, 0.12, 0.16))
        let c = pt(0.5, 0.5)
        let tree = NSBezierPath()
        tree.move(to: CGPoint(x: c.x, y: c.y - 1.1)); tree.line(to: CGPoint(x: c.x + 1.1, y: c.y + 0.9)); tree.line(to: CGPoint(x: c.x - 1.1, y: c.y + 0.9)); tree.close()
        rgb(0.0, 0.62, 0.30).setFill(); tree.fill()
    }

    // MARK: Sleepers

    static func zzzs(_ people: [FolkState], t: Double) {
        for p in people where p.visible && p.act == .doze {
            let head = FolkArt.headTop(p.look, feet: CGPoint(x: p.x, y: p.feet))
            let stage = Int((t + Double(p.x) * 0.05) / 0.9) % 3
            for k in 0...stage {
                let kk = CGFloat(k)
                let f = font(3.4 + kk * 0.8, .heavy)
                let attrs: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: NSColor.white.withAlphaComponent(0.95 - 0.15 * kk),
                                                            .strokeColor: FolkArt.ink, .strokeWidth: -5.0]
                let str = NSAttributedString(string: "z", attributes: attrs)
                let sz = str.size()
                str.draw(at: NSPoint(x: head.x - p.facing * (3.6 + kk * 1.8) - sz.width / 2, y: head.y + 2.0 - kk * 1.8 - sz.height / 2))
            }
        }
    }
}
