import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// THE HOSPITAL (src/Hospital.swift, HospitalWorld, HospitalArt, HospitalLive, HospitalFolk), proved offscreen:
//   1  built exactly as the app builds it (HospitalView()), wired for taps, both variants
//   2  the clock: 60 fps in the common modes only while shown and not paused; nothing otherwise; open/closed logged
//   3  the layout at 572-1004 pt; the cast by day and by night; everyone inside the bar; nobody jumps; the same picture
//      whatever the frame rate (everything comes from the time)
//   4  taps (‹, a department, its story, the card, Layal, the 30 s let-go, the idle screen's wake), touch-down de-dupe,
//      the release-only path, drags (pan, settle, never a tap)
//   5  Layal's rounds, called away and back; the ambulance crew; the lift's doors; the ER's sliding doors
//   6  both hosts identical; the cached layers = the full drawing; >= 2x through a context that says 1x; the tiles
//      redrawn only when the minute turns, a few a frame
//   7  the cost at 60 fps (2x bitmap, layer-backed window; zoomed; dragging)
//   8  stills at real 2x size (988 and 572; day, dusk, night; every department zoomed; the ambulance; the cast; Layal
//      next to DoctorArt), close-ups, GIFs
//   bash tools/preview.sh hospital <out.png>        (HOSPITAL_MODE=quick|stills|cast|cost|... for one part)

func newSheet(_ w: Int, _ h: Int) -> (NSBitmapImageRep, NSGraphicsContext) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return (r, NSGraphicsContext(bitmapImageRep: r)!)
}
func label(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 12) {
    (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: NSColor(white: 0.85, alpha: 1)])
}
func drawTopDown(_ g: NSGraphicsContext, origin: CGPoint, scale s: CGFloat, height h: CGFloat, flipped: Bool = true, _ body: () -> Void) {
    let cg = g.cgContext
    cg.saveGState()
    if flipped { cg.translateBy(x: origin.x, y: origin.y + h * s); cg.scaleBy(x: s, y: -s) }
    else       { cg.translateBy(x: origin.x, y: origin.y);         cg.scaleBy(x: s, y: s) }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: flipped)
    body()
    NSGraphicsContext.restoreGraphicsState()
    cg.restoreGState()
}
func save(_ rep: NSBitmapImageRep, _ path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
func meanDiff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
    var total = 0.0; let n = min(a.bytesPerRow * a.pixelsHigh, b.bytesPerRow * b.pixelsHigh)
    for k in 0..<n { total += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
    return total / Double(n)
}
/// The real bar's situation: a context whose CTM says 1x, shown on a 2x display. A PDF page is exactly that: it reports
/// 1x while it records, and is rasterized later at whatever scale it is shown.
func viaOneXRecording(width w: CGFloat, height h: CGFloat, _ body: () -> Void) -> (NSBitmapImageRep, CGFloat) {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: w, height: h)
    let pdf = CGContext(consumer: CGDataConsumer(data: data as CFMutableData)!, mediaBox: &box, nil)!
    pdf.beginPDFPage(nil)
    pdf.translateBy(x: 0, y: h); pdf.scaleBy(x: 1, y: -1)
    let reported = hypot(pdf.ctm.a, pdf.ctm.b)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: pdf, flipped: true)
    body()
    NSGraphicsContext.restoreGraphicsState()
    pdf.endPDFPage(); pdf.closePDF()
    let doc = CGPDFDocument(CGDataProvider(data: data as CFData)!)!
    let (b, g) = newSheet(Int(w * 2), Int(h * 2))
    g.cgContext.scaleBy(x: 2, y: 2)
    g.cgContext.drawPDFPage(doc.page(at: 1)!)
    return (b, reported)
}

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}

let H: CGFloat = 30
let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }
var beirut: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Beirut")!; return c }()
func at(_ h: Int, _ m: Int, s: Int = 0, day: Int = 23) -> Date { beirut.date(from: DateComponents(year: 2026, month: 10, day: day, hour: h, minute: m, second: s))! }
let mode = ProcessInfo.processInfo.environment["HOSPITAL_MODE"] ?? "all"
func wants(_ m: String) -> Bool { mode == "all" || mode.split(separator: ",").contains { $0 == m } }

/// A HospitalView built the app's way, on a simulated clock and date.
final class Rig {
    var clock: CFTimeInterval = 5000
    var date: Date
    let view = HospitalView()
    var logs: [String] = []
    var exits = 0, touches = 0, wakes = 0, haptics: [Bool] = []
    var shown = false
    init(width: CGFloat = 988, date: Date, idle: Bool = false) {
        self.date = date
        view.asIdleScreen = idle
        view.frame = NSRect(x: 0, y: 0, width: width, height: H)
        view.calendar = beirut
        view.now = { [unowned self] in self.clock }
        view.date = { [unowned self] in self.date }
        view.log = { [unowned self] s in self.logs.append(s) }
        view.onScreen = { [unowned self] in self.shown }
        view.onExit = { [unowned self] in self.exits += 1 }
        view.onTouch = { [unowned self] in self.touches += 1 }
        view.onWake = { [unowned self] in self.wakes += 1 }
        view.onHaptic = { [unowned self] f in self.haptics.append(f) }
    }
    func show() { shown = true; view.sync() }
    func hide() { shown = false; view.sync() }
    func run(_ seconds: Double, fps: Double = HospitalView.fps, each: (() -> Void)? = nil) {
        let end = clock + seconds
        var ticks = 0
        while clock < end - 1e-9 {
            ticks += 1
            clock += 1 / fps
            date = date.addingTimeInterval(1 / fps)
            if view.isTicking { view.tick() }
            each?()
        }
        lastRunTicks = ticks
    }
    var lastRunTicks = 0
    var scene: HospitalScene { view.scene! }
    var t: Double { view.sceneTime }
}

func pixels(_ v: HospitalView, flipped: Bool = true, scale: CGFloat = 2) -> NSBitmapImageRep {
    let W = v.bounds.width
    let (b, bg) = newSheet(Int(W * scale), Int(H * scale))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
    drawTopDown(bg, origin: .zero, scale: scale, height: H, flipped: flipped) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        v.draw(v.bounds)
    }
    NSGraphicsContext.restoreGraphicsState()
    return b
}

var rigs: [Rig] = []          // a view calls back into its rig: keep them alive
func rig(_ date: Date, width: CGFloat = 988, idle: Bool = false, t: Double = 6) -> Rig {
    let r = Rig(width: width, date: date, idle: idle)
    rigs.append(r)
    r.show()
    r.run(t)
    return r
}
func shot(_ date: Date, width: CGFloat = 988, t: Double = 6, idle: Bool = false, _ setup: ((Rig) -> Void)? = nil) -> HospitalView {
    let r = rig(date, width: width, idle: idle, t: t)
    setup?(r)
    return r.view
}

func sheet(_ shots: [(String, HospitalView)], width W: CGFloat, mag: CGFloat, to file: String) {
    let rowH = H * 2 * mag + 30
    let (rep, g) = newSheet(Int(W * 2 * mag) + 40, Int(rowH * CGFloat(shots.count)) + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    for (i, s) in shots.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - CGFloat(i + 1) * rowH
        label(s.0, 20, y0 + H * 2 * mag + 6, size: 16)
        g.cgContext.draw(pixels(s.1).cgImage!, in: CGRect(x: 20, y: y0, width: W * 2 * mag, height: H * 2 * mag))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, file)
}

/// A close-up of part of the bar: real 2x pixels, magnified `zoom` times, nearest-neighbour.
func closeUp(_ v: HospitalView, from x0: CGFloat, width cw: CGFloat, zoom: CGFloat, to file: String) {
    let full = pixels(v)
    let (close, cg) = newSheet(Int(cw * 2 * zoom) + 40, Int(H * 2 * zoom) + 40)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = cg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: close.pixelsWide, height: close.pixelsHigh).fill()
    cg.cgContext.interpolationQuality = .none
    cg.cgContext.draw(full.cgImage!.cropping(to: CGRect(x: x0 * 2, y: 0, width: cw * 2, height: 60))!, in: CGRect(x: 20, y: 20, width: cw * 2 * zoom, height: H * 2 * zoom))
    NSGraphicsContext.restoreGraphicsState()
    save(close, file)
}

func writeGIF(_ frames: [CGImage], fps: Double, to file: String) {
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: file) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / fps]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
}

let day = at(11, 20), night = at(2, 40), dusk = at(18, 10)

// ============================================================ 1. built the way the app builds it
if wants("wiring") {
    print("wiring (built with HospitalView(), exactly as the app does):")
    let v = HospitalView()
    let problem = tapViewWiringProblem(v)
    check("HospitalView() can take her taps", problem == nil, problem ?? "")
    check("...and passes the games' own check", gameWiringProblem(v) == nil)
    check("the bar's size before the host sizes it, top-down", v.bounds.size == NSSize(width: 988, height: 30) && v.isFlipped)
    check("not in a window: not open, no timer", !v.isOpen && !v.isTicking)
    let g: BarGameView = v
    check("it is a BarGameView (paused, onExit, onTouch, onHaptic, framesDrawn)", g.framesDrawn == 0 && !g.paused)
    check("touch-down asked for (allowedTouchTypes .direct)", v.allowedTouchTypes.contains(.direct))
    let idle = HospitalView()
    idle.asIdleScreen = true
    check("the idle-screen variant (asIdleScreen set after init) is wired the same", tapViewWiringProblem(idle) == nil && idle.intrinsicContentSize.width == 572)
}

// ============================================================ 2. the clock
if wants("clock") {
    print("\nthe clock (60 fps only while shown and not paused; nothing otherwise):")
    let r = Rig(date: day); rigs.append(r)
    check("made, not shown yet: no timer", !r.view.isTicking && !r.view.isOpen)
    r.show()
    check("shown: open, a 1/60 s clock in the common run-loop modes", r.view.isOpen && r.view.isTicking && r.view.tickerInCommonModes
          && abs((r.view.tickInterval ?? 0) - 1.0 / 60) < 1e-9, String(format: "(every %.4f s)", r.view.tickInterval ?? -1))
    check("the open is logged with the width and the shift", r.logs.contains { $0.hasPrefix("hospital: open at 988 pt") && $0.hasSuffix("day") }, r.logs.first ?? "")
    r.run(3)
    r.view.paused = true
    check("paused: no timer at all, logged closed", !r.view.isTicking && !r.view.isOpen && r.logs.last?.hasPrefix("hospital: closed") == true)
    let frames = r.view.framesDrawn
    r.view.tick()
    check("a stray tick while paused draws nothing", r.view.framesDrawn == frames && !r.view.needsDisplay || r.view.framesDrawn == frames)
    r.view.paused = false
    check("unpaused: open again", r.view.isTicking && r.view.isOpen)
    r.hide()
    check("off screen (out of its window): no timer", !r.view.isTicking && !r.view.isOpen)
    let opens = r.logs.filter { $0.hasPrefix("hospital: open") }.count, closes = r.logs.filter { $0.hasPrefix("hospital: closed") }.count
    check("every open logged once, every close once", opens == 2 && closes == 2, "(\(opens) opens, \(closes) closes)")
    let i = Rig(width: 572, date: day, idle: true); rigs.append(i)
    i.view.paused = true; i.show()
    check("the idle screen, paused: no timer", !i.view.isTicking)
    i.view.paused = false
    check("the idle screen, shown: 60 fps", i.view.isTicking && i.logs.last?.contains("(idle screen)") == true)
    let personal = r.logs + i.logs
    check("the log holds only the hospital's own words", personal.allSatisfy { $0.hasPrefix("hospital: ") }, "(\(personal.count) lines)")
}

// ============================================================ 3. layout, cast, motion
if wants("world") {
    print("\nthe layout, the cast, the motion:")
    for (w, idle) in [(572, true), (572, false), (700, false), (988, false), (1004, false)] as [(CGFloat, Bool)] {
        let L = HospitalLayout(width: w, idle: idle)
        var ok = L.rects.first!.minX == L.left && L.rects.last!.maxX == w
        for k in 1..<L.rects.count { ok = ok && L.rects[k].minX == L.rects[k - 1].maxX }
        ok = ok && zip(L.depts, L.rects).allSatisfy { $0.1.width >= $0.0.minimum - 0.5 }
        ok = ok && L.depts == L.depts.sorted { $0.rawValue < $1.rawValue }
        ok = ok && [HospitalDept.er, .bay, .or, .icu, .maternity, .cafe].allSatisfy { L.has($0) }
        ok = ok && L.dept(at: L.left - 1) == nil && L.dept(at: w - 0.5) == .bay
        check("layout at \(Int(w)) pt\(idle ? " (idle, no ‹)" : ""): \(L.depts.count) departments edge to edge, in order, none under its minimum", ok,
              "(" + L.depts.map { "\($0.key) \(Int(L.rect($0)!.width))" }.joined(separator: ", ") + ")")
    }
    let L = HospitalLayout(width: 988, idle: false)
    check("at 988 pt all ten are there", L.depts.count == 10)
    let dayScene = HospitalScene(layout: L, clock: HospitalClock(minuteOfDay: 11 * 60))
    let nightScene = HospitalScene(layout: L, clock: HospitalClock(minuteOfDay: 2 * 60))
    let idleScene = HospitalScene(layout: HospitalLayout(width: 572, idle: true), clock: HospitalClock(minuteOfDay: 11 * 60))
    let nd = dayScene.cast.count + 1, nn = nightScene.cast.count + 1, ni = idleScene.cast.count + 1
    check("very dense by day: 55+ people at 988 pt", nd >= 55, "(\(nd) people, Layal included)")
    check("a quieter night shift", nn < nd * 6 / 10 && nn >= 20, "(\(nn) at night)")
    check("the idle screen at 572 pt is full too", ni >= 35, "(\(ni) people)")
    check("the clock's shifts: day 07-19, evening, night 23-06", HospitalClock(minuteOfDay: 7 * 60).tier == .day && HospitalClock(minuteOfDay: 18 * 60 + 59).tier == .day
          && HospitalClock(minuteOfDay: 19 * 60).tier == .evening && HospitalClock(minuteOfDay: 23 * 60).tier == .night
          && HospitalClock(minuteOfDay: 5 * 60 + 59).tier == .night && HospitalClock(minuteOfDay: 6 * 60).tier == .evening)

    // everyone stays on the bar and nobody jumps (10 simulated minutes at 60 fps, both shifts and the idle screen)
    for (name, sc) in [("day", dayScene), ("night", nightScene), ("idle 572", idleScene)] {
        var outside = 0, worstJump: CGFloat = 0, jumper = ""
        var last: [String: (CGFloat, Bool)] = [:]
        let lo = sc.layout.left, hi = sc.layout.width
        var t = 1000.0
        sc.layal.startRounds(at: t)
        for _ in 0..<(600 * 60) {
            t += 1.0 / 60
            for p in sc.people(at: t) where p.visible {
                if p.x < lo + 1 || p.x > hi - 1 { outside += 1 }
                if let (x0, vis) = last[p.name], vis {
                    let d = abs(p.x - x0)
                    if d > worstJump { worstJump = d; jumper = p.name }
                }
            }
            for p in sc.people(at: t) { last[p.name] = (p.x, p.visible) }
        }
        check("\(name): in 10 minutes nobody leaves the bar, nobody jumps (worst step a frame)", outside == 0 && worstJump < 1.5,
              String(format: "(%d outside; worst %.2f pt by %@)", outside, worstJump, jumper))
    }

    // the same picture whatever the frame rate: everything comes from the time
    let a = Rig(date: day), b = Rig(date: day); rigs += [a, b]
    a.show(); b.show()
    a.run(2); b.run(2, fps: 15)
    a.view.release(atX: 600); b.view.release(atX: 600)
    a.run(7); b.run(7, fps: 15)
    let pa = a.scene.people(at: a.t), pb = b.scene.people(at: b.t)
    let same = abs(a.t - b.t) < 1e-6 && zip(pa, pb).allSatisfy { abs($0.x - $1.x) < 0.01 && $0.pose == $1.pose && $0.visible == $1.visible }
    check("60 fps and 15 fps show the same moment (positions, poses, the zoom)", same && a.scene.camera(at: a.t) == b.scene.camera(at: b.t),
          "(\(pa.count) people compared)")
}

// ============================================================ 4. taps and drags
if wants("input") {
    print("\ntaps and drags:")
    let r = rig(day, t: 3)
    let L = r.scene.layout
    let or = L.rect(.or)!, er = L.rect(.er)!
    r.view.release(atX: or.midX)
    check("a tap on OR 2 zooms in on it, logs it, a light haptic", r.scene.focus?.dept == .or && r.logs.last == "hospital: focus or" && r.haptics == [false])
    let story1 = r.scene.story
    r.run(1)
    let c = r.scene.camera(at: r.t)
    check("the camera: 1.5x, OR 2 in the middle", abs(c.z - 1.5) < 1e-6 && abs(r.scene.screenX(or.midX, c) - (L.left + (988 - L.left) / 2)) < 1, String(format: "(z %.2f)", c.z))
    let s1 = r.scene.layal.state(at: r.t)
    check("Layal is called there (she runs: it is far)", r.scene.layal.target == .or && (s1.act == .run || r.scene.layal.arrived(at: r.t)), "(\(s1.act))")
    r.run(12)
    let s2 = r.scene.layal.state(at: r.t)
    check("...and arrives at OR 2's door within 13 s", r.scene.layal.arrived(at: r.t) && abs(s2.x - r.scene.layal.spot(.or).x) < 0.5)
    let cap = r.scene.captionRect(at: r.t, textWidth: r.view.captionWidth(r.scene))!
    let x2 = r.scene.screenX(or.midX, r.scene.camera(at: r.t))
    r.view.release(atX: x2)
    check("a second tap on it: the next story", r.scene.focus?.dept == .or && r.scene.story != story1, "(\"\(story1 ?? "")\" -> \"\(r.scene.story ?? "")\")")
    r.view.release(atX: cap.midX)
    check("a tap on the card lets go (zooms back out)", r.scene.focus == nil && r.logs.last == "hospital: focus let go")
    r.run(1)
    check("...the whole hospital again", r.scene.camera(at: r.t) == HospitalScene.Camera(z: 1, left: L.left))
    r.run(3)
    let x0 = r.scene.layal.state(at: r.t).x
    r.run(HospitalLayal.stayTime + 4)
    check("Layal's rounds go on from OR 2", { if case .rounds = r.scene.layal.mode { return true }; return false }() && abs(r.scene.layal.state(at: r.t).x - x0) > 3)
    // the timeout
    r.view.release(atX: er.midX)
    r.view.touchDown(x: 300)                      // a touch that never ends (the bar lost it) must not hold the focus forever
    r.run(29)
    check("a focus nobody touches stays 30 s...", r.scene.focus?.dept == .er)
    r.run(2)
    check("...and then lets go by itself (even with a touch the bar never ended)", r.scene.focus == nil && r.logs.contains { $0.hasPrefix("hospital: focus let go (no touch") })
    // Layal herself
    r.run(2)
    let ls = r.scene.layal.state(at: r.t)
    r.view.release(atX: ls.x)
    r.run(0.3)
    check("a tap on Layal: she waves (where she is)", r.scene.layal.state(at: r.t).act == .wave && abs(r.scene.layal.state(at: r.t).x - ls.x) < 0.5 && r.scene.focus == nil)
    r.run(HospitalLayal.waveTime)
    check("...then carries on", r.scene.layal.state(at: r.t).act != .wave)
    // the ‹
    let exits = r.exits
    r.view.release(atX: 12)
    check("‹ (first 28 pt): onExit once, the clock stopped", r.exits == exits + 1 && !r.view.isTicking)
    // the idle screen
    let i = rig(day, width: 572, idle: true, t: 2)
    i.view.release(atX: 12)
    i.view.release(atX: 400)
    i.view.release(atX: nil)
    check("the idle screen: every tap wakes the bar (no ‹, no zoom; even without a position)", i.wakes == 3 && i.scene.focus == nil && i.exits == 0)
    i.view.touchDown(x: 300); i.view.touchMoved(x: 250); i.view.touchUp(x: 220, cancelled: false)
    check("...and a drag there is not a pan (nothing zooms)", i.scene.focus == nil && i.scene.camera(at: i.t).z == 1)

    // touch-down de-dupe (the piano's pattern) and the release-only path
    let d = rig(day, t: 2)
    let ix = d.scene.layout.rect(.icu)!.midX
    d.view.touchDown(x: ix)
    check("a landing alone does nothing yet (a tap acts when the finger lifts)", d.scene.focus == nil)
    d.view.touchUp(x: ix + 2, cancelled: false)
    check("the lift: one tap, ICU in focus", d.scene.focus?.dept == .icu)
    let fl = d.logs.filter { $0.hasPrefix("hospital: focus") }.count
    d.view.release(atX: ix + 2)
    check("the button's release that follows is the same tap: nothing more", d.logs.filter { $0.hasPrefix("hospital: focus") }.count == fl && d.scene.focus?.dept == .icu)
    let e = rig(day, t: 2)
    e.view.release(atX: e.scene.layout.rect(.lab)!.midX)
    check("release only (the bar sends no touches): the tap still works", e.scene.focus?.dept == .lab)
    e.view.touchDown(x: 500); e.view.touchUp(x: 500, cancelled: true)
    check("a cancelled touch does nothing", e.scene.focus?.dept == .lab)

    // drags
    let g = rig(day, t: 2)
    let gx = g.scene.layout.rect(.lab)!.midX
    g.view.touchDown(x: gx)
    g.view.touchMoved(x: gx - 4)
    check("a few points of wobble is not a drag", !g.scene.dragging)
    var lefts: [CGFloat] = []
    for k in 1...30 {
        g.view.touchMoved(x: gx - CGFloat(k) * 8)
        g.run(1.0 / 60)
        lefts.append(g.scene.camera(at: g.t).left)
    }
    let moved = lefts.last! - lefts.first!
    check("a drag zooms in and pans with the finger (moving left shows what is to the right)", g.scene.dragging && g.scene.camera(at: g.t).z == HospitalScene.zoom
          && moved > 100, String(format: "(the camera moved %.0f pt of the hospital)", moved))
    let nearest = g.scene.settleTarget(c: HospitalScene.Camera(z: HospitalScene.zoom, left: lefts.last!))
    let mid = g.scene.worldX(g.scene.layout.left + g.scene.sceneWidth / 2, HospitalScene.Camera(z: HospitalScene.zoom, left: lefts.last!))
    g.view.touchUp(x: gx - 240, cancelled: false)
    check("lifting settles on the department in the middle, in focus, logged", g.scene.focus?.dept == nearest && g.logs.last == "hospital: dragged to \(nearest.key)"
          && g.scene.layout.dept(at: mid) == nearest, "(\(nearest.key))")
    let before = g.scene.focus?.dept
    g.view.release(atX: gx - 240)
    check("the release after a drag is not a tap", g.scene.focus?.dept == before && g.exits == 0)
    g.run(1)
    check("...the camera settles on it", g.scene.camera(at: g.t) == g.scene.camera(for: nearest))
    // a drag at the end of the hospital, where the view cannot move: the focus stays
    let h = rig(day, t: 2)
    h.view.release(atX: h.scene.layout.rect(.bay)!.midX); h.run(1)
    h.view.touchDown(x: 700)
    for k in 1...20 { h.view.touchMoved(x: 700 - CGFloat(k) * 10); h.run(1.0 / 60) }
    h.view.touchUp(x: 500, cancelled: false)
    check("a drag that cannot move the view (the bay, at the end) keeps the focus where it was", h.scene.focus?.dept == .bay)
    check("touch-down input logged once", (g.logs + d.logs).filter { $0 == "hospital: touch-down input works" }.count <= 1)
}

// ============================================================ 5. Layal, the ambulance, the lift, the doors
if wants("life") {
    print("\nLayal, the ambulance, the lift, the doors:")
    let L = HospitalLayout(width: 988, idle: false)
    let sc = HospitalScene(layout: L, clock: HospitalClock(minuteOfDay: 11 * 60))
    sc.layal.startRounds(at: 0)
    var visited = Set<HospitalDept>()
    var t = 0.0
    while t < sc.layal.script.period {
        let s = sc.layal.state(at: t)
        if s.act != .walk, let d = L.dept(at: s.x) { visited.insert(d) }
        t += 0.5
    }
    check("Layal's rounds take in every department (but the lift)", visited == Set(L.depts.filter { $0 != .elevator }),
          String(format: "(a round is %.0f s; %d departments)", sc.layal.script.period, visited.count))
    let coffee = sc.layal.script.legs.contains { $0.carry == .coffee }
    check("...and a coffee from the mug at the café", coffee)

    let amb = sc.ambulance!
    var crewOK = true, doorsOK = true, stretcherIn = false, parkedOK = true
    t = 0
    while t < amb.period {
        let a = amb.state(at: t)
        let crew = sc.cast.filter { $0.name.hasPrefix("bay.medic") }.map { $0.state(at: t) }
        if t < HospitalAmbulance.crewOut || t > amb.crewIn + 0.01 { crewOK = crewOK && crew.allSatisfy { !$0.visible } }
        if t > HospitalAmbulance.arrive && t < amb.leave { parkedOK = parkedOK && a.visible && a.rear == amb.parked && !a.moving }
        let people = sc.people(at: t)
        for p in crew where p.visible && p.act.pushes {
            if case .stretcher = p.prop, abs(p.x - L.rect(.er)!.maxX) < 20 {
                doorsOK = doorsOK && HospitalArt.erDoorOpen(L.rect(.er)!, people: people) > 0.99
                if p.cargo { stretcherIn = true }
            }
        }
        t += 0.05
    }
    check("the ambulance backs in, stays parked while the crew is out, drives off", parkedOK && !amb.state(at: amb.gone + 1).visible
          && amb.state(at: 1).backing, String(format: "(every %.0f s by day; crew out %.1f-%.1f s, gone at %.1f s)", amb.period, HospitalAmbulance.crewOut, amb.crewIn, amb.gone))
    check("the crew is only out while it is parked", crewOK)
    check("the patient comes in on the stretcher; the ER's doors are open whenever it passes them", stretcherIn && doorsOK)

    var openWhenIn = true, closed = 0, samples = 0
    t = 0
    while t < 600 {
        let people = sc.people(at: t)
        let open = HospitalArt.elevatorOpen(people, scene: sc, t: t)
        for a in sc.cast {
            let p = a.script.period
            var lt = (t + a.offset).truncatingRemainder(dividingBy: p); if lt < 0 { lt += p }
            let leg = a.script.legs[a.script.leg(at: lt)]
            if leg.inElevator, lt - leg.start > 0.5, leg.end - lt > 0.5, a.script.legs.firstIndex(where: { $0.start == leg.start }).map({ $0 > 0 && a.script.legs[$0 - 1].kind == .hidden }) == true {
                openWhenIn = openWhenIn && open > 0.99
            }
        }
        if open < 0.01 { closed += 1 }
        samples += 1
        t += 0.25
    }
    check("the lift opens for whoever steps out of it; shut much of the time", openWhenIn && closed > samples / 5,
          "(shut \(closed * 100 / samples)% of 10 minutes)")
}

// ============================================================ 6. pixels: hosts, caches, resolution
if wants("pixels") {
    print("\nhosts, caches and resolution:")
    var worst = 0.0, apart = 999.0
    for v in [shot(day), shot(night, width: 572, idle: true), shot(dusk) { $0.view.release(atX: 500); $0.run(2) }] {
        for _ in 0..<40 { _ = pixels(v) }                     // the zoomed pieces are made a few a frame: let them all be made
        let a = pixels(v, flipped: false), b = pixels(v, flipped: true)
        worst = max(worst, meanDiff(a, b))
        let (fl, fg) = newSheet(b.pixelsWide, b.pixelsHigh)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
        fg.cgContext.translateBy(x: 0, y: CGFloat(b.pixelsHigh)); fg.cgContext.scaleBy(x: 1, y: -1)
        fg.cgContext.draw(b.cgImage!, in: CGRect(x: 0, y: 0, width: b.pixelsWide, height: b.pixelsHigh))
        NSGraphicsContext.restoreGraphicsState()
        apart = min(apart, meanDiff(b, fl))
    }
    check("the same picture on a bottom-up and a top-down host (day, night idle, zoomed)", worst < 0.5,
          String(format: "(worst mean difference %.4f / 255; upside down would be %.1f)", worst, apart))

    for (name, v) in [("day", shot(day)), ("night 572", shot(night, width: 572, idle: true)), ("zoomed into the ER", shot(day) { $0.view.release(atX: 850); $0.run(3) })] {
        for _ in 0..<40 { _ = pixels(v) }
        let a = pixels(v)
        v.cachesLayers = false
        let b = pixels(v)
        v.cachesLayers = true
        let d = meanDiff(a, b)
        check("cached layers and sprites = everything drawn as vectors (\(name))", d < 1.0, String(format: "(mean difference %.3f / 255)", d))
    }

    // FULL RESOLUTION: the frame and every cached piece at 2x or more, whatever the context reports
    let v = shot(day)
    v.forgetTiles()
    _ = pixels(v, scale: 1)
    let fp = v.framePixels
    let sizes = v.cachedTileSizes
    check("through a context that reports 1x: the frame is drawn at >= 2x", fp.width >= 2 * v.bounds.width && fp.height >= 2 * H,
          "(\(Int(fp.width)) x \(Int(fp.height)) px for \(Int(v.bounds.width)) x 30 pt)")
    check("...and every cached tile is >= 2x its point size", !sizes.isEmpty && sizes.allSatisfy { $0.pixels.width >= 2 * $0.points.width - 0.5 && $0.pixels.height >= 2 * $0.points.height },
          "(\(sizes.count) tiles, at \(v.lastTileScale)x)")
    let sprite = FolkArt.sprite(FolkLook.layal, .stand(0), carry: .none, scale: 2)!
    check("...and every person's sprite is >= 2x", CGFloat(sprite.width) >= 2 * FolkArt.canvas.width && CGFloat(sprite.height) >= 2 * FolkArt.canvas.height,
          "(\(sprite.width) x \(sprite.height) px for \(Int(FolkArt.canvas.width)) x \(Int(FolkArt.canvas.height)) pt)")
    let (shown, reported) = viaOneXRecording(width: v.bounds.width, height: H) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: v.bounds.width, height: H).fill()
        v.draw(v.bounds)
    }
    let direct = pixels(v)
    let dd = meanDiff(shown, direct)
    check("the real bar's case (a context that says 1x, shown at 2x): the same sharp picture as drawing at 2x", reported == 1 && dd < 0.5,
          String(format: "(context reports %.0fx; mean difference %.3f / 255)", reported, dd))
    // a close-up for the eye: the 1x-recorded frame, magnified
    let (close, cg) = newSheet(Int(240 * 2 * 4) + 40, Int(H * 2 * 4) * 2 + 100)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = cg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: close.pixelsWide, height: close.pixelsHigh).fill()
    cg.cgContext.interpolationQuality = .none
    for (row, (name, rep)) in [("drawn at 2x", direct), ("through a context that reports 1x, shown at 2x (the real bar)", shown)].enumerated() {
        let y0 = CGFloat(close.pixelsHigh) - CGFloat(row + 1) * (H * 2 * 4 + 50)
        label(name, 20, y0 + H * 2 * 4 + 8, size: 18)
        cg.cgContext.draw(rep.cgImage!.cropping(to: CGRect(x: 748 * 2, y: 0, width: 240 * 2, height: 60))!, in: CGRect(x: 20, y: y0, width: 240 * 2 * 4, height: H * 2 * 4))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(close, path("1x-host"))
    let s3 = shot(day)
    _ = pixels(s3, scale: 3)
    check("drawn at 3x: drawn at 3x (never below the context's own scale)", s3.framePixels.width == 3 * s3.bounds.width)

    // the still layers: once per minute, a few a frame when it turns
    let r = Rig(date: at(11, 20, s: 30)); rigs.append(r); r.show()
    _ = pixels(r.view)
    let built0 = r.view.tilesBuilt
    for _ in 0..<120 { r.run(1.0 / 60); _ = pixels(r.view) }
    let built1 = r.view.tilesBuilt
    r.run(30)                                   // the minute turns
    var perFrame: [Int] = []
    for _ in 0..<20 { let b = r.view.tilesBuilt; _ = pixels(r.view); perFrame.append(r.view.tilesBuilt - b); r.run(1.0 / 60) }
    check("the still building: \(built0) tiles once, none again for 2 s of frames (120 at 60 fps)", built1 == built0, "(\(built1 - built0) redrawn)")
    check("when the minute turns, redrawn at most 3 a frame, all within 20 frames", perFrame.max()! <= 3 && perFrame.reduce(0, +) >= built0,
          "(per frame: \(perFrame.map(String.init).joined(separator: " ")))")
}

/// One frame's cost into a 2x bitmap (median of n frames, the clock moving on).
func bitmapCost(_ r: Rig, frames n: Int = 120, each: (() -> Void)? = nil) -> (median: Double, worst: Double) {
    let W = r.view.bounds.width
    let (_, g) = newSheet(Int(W * 2), 60)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    var times: [Double] = []
    for _ in 0..<n {
        r.run(1 / 60)
        each?()
        let t0 = CFAbsoluteTimeGetCurrent()
        drawTopDown(g, origin: .zero, scale: 2, height: H) { r.view.draw(r.view.bounds) }
        times.append((CFAbsoluteTimeGetCurrent() - t0) * 1000)
    }
    NSGraphicsContext.restoreGraphicsState()
    times.sort()
    return (times[n / 2], times.last!)
}

/// One frame's cost the bar's way: the view in a layer-backed window, drawn by Core Animation.
func layerCost(width: CGFloat, date: Date, idle: Bool = false, frames n: Int = 60, warm: Int = 40, setup: ((HospitalView) -> Void)? = nil,
               each: ((HospitalView, Int) -> Void)? = nil) -> (median: Double, worst: Double) {
    let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: width, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
    let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 30))
    root.wantsLayer = true
    win.contentView = root
    let v = HospitalView()
    v.asIdleScreen = idle
    v.calendar = beirut
    var fake: CFTimeInterval = 1000
    v.now = { fake }
    let d0 = date
    v.date = { d0.addingTimeInterval(fake - 1000) }
    v.log = { _ in }
    v.frame = root.bounds
    root.addSubview(v)
    win.orderFrontRegardless()
    setup?(v)
    for k in 0..<warm { fake += 1.0 / 60; v.tick(); each?(v, k); v.displayIfNeeded(); CATransaction.flush() }
    var times: [Double] = []
    for k in 0..<n {
        fake += 1.0 / 60
        v.tick()
        each?(v, warm + k)
        v.needsDisplay = true
        let t0 = CACurrentMediaTime()
        v.displayIfNeeded(); CATransaction.flush()
        times.append((CACurrentMediaTime() - t0) * 1000)
    }
    times.sort()
    win.orderOut(nil)
    v.removeFromSuperview()
    return (times[n / 2], times.last!)
}

if wants("prof") {
    let r = rig(day, t: 3)
    r.view.release(atX: 900); r.run(2)
    _ = pixels(r.view); _ = pixels(r.view)
    HospitalArt.liveTimes = [:]
    for _ in 0..<100 { r.run(1.0 / 60); _ = pixels(r.view) }
    print("  live parts per frame: " + HospitalArt.liveTimes!.sorted { $0.value > $1.value }.prefix(12).map { String(format: "%@ %.3f", $0.key, $0.value / 100) }.joined(separator: ", "))
    HospitalArt.liveTimes = nil
    for z in [1.5] as [CGFloat] {
        HospitalScene.zoom = z
        var parts = ""
        var sum: [String: Double] = [:]
        let c = layerCost(width: 988, date: day, warm: 120, setup: { $0.profiles = true; $0.release(atX: 600) }, each: { v, k in
            if k >= 120 { for (n, ms) in v.lastProfile { sum[n, default: 0] += ms / 60 } }
            parts = sum.sorted { $0.value > $1.value }.map { String(format: "%@ %.2f", $0.key, $0.value) }.joined(separator: ", ") })
        print(String(format: "  zoom %.1f: %.2f ms (worst %.2f)  ", z, c.median, c.worst) + parts)
    }
    HospitalScene.zoom = 1.4
    let e = layerCost(width: 988, date: day, setup: { $0.skipParts = ["tiles", "live", "people"] })
    print(String(format: "  nothing but the frame's own image: %.2f ms", e.median))
    var parts = ""
    let d = layerCost(width: 988, date: day, setup: { $0.profiles = true; $0.touchDown(x: 700) }, each: { v, k in v.touchMoved(x: 700 - CGFloat(k % 200) * 2); parts = v.lastProfile.map { String(format: "%@ %.2f", $0.0, $0.1) }.joined(separator: ", ") })
    print(String(format: "  drag: %.2f ms  ", d.median) + parts)
}
// ============================================================ 7. cost
var costLines: [String] = []
if wants("cost") {
    print("\nthe cost of a frame at 60 fps (only while it is shown):")
    for (name, d) in [("day", day), ("night", night)] {
        let r = rig(d, t: 1)
        _ = pixels(r.view)
        let c = bitmapCost(r)
        let l = layerCost(width: 988, date: d)
        let z = layerCost(width: 988, date: d, warm: 120, setup: { $0.release(atX: 600) })     // 2 s in: settled, its 3x pieces made
        let line = String(format: "%@: bitmap 2x %.2f ms; layer-backed %.2f ms (worst %.2f); zoomed in %.2f ms (worst %.2f)", name, c.median, l.median, l.worst, z.median, z.worst)
        print("  " + line); costLines.append(line)
        check("\(name): a frame through a layer-backed window under 5 ms, zoomed in too", l.median < 5 && z.median < 5)
    }
    let drag = layerCost(width: 988, date: day, setup: { $0.touchDown(x: 700) }, each: { v, k in v.touchMoved(x: 700 - CGFloat(k % 200) * 2) })
    let idle = layerCost(width: 572, date: day, idle: true)
    let line = String(format: "dragging (the scaled picture) %.2f ms; the idle screen at 572 pt %.2f ms", drag.median, idle.median)
    print("  " + line); costLines.append(line)
    check("dragging and the idle screen under 5 ms a frame", drag.median < 5 && idle.median < 5)
    print("  sprites cached: \(FolkArt.spriteCount) (cap \(FolkArt.spriteLimit))")
    let w = rig(day, t: 0.1)
    _ = pixels(w.view)
    let need = w.scene.spriteNeeds().count
    var frames = 0
    while !w.view.prewarmDone && frames < 2000 { w.run(1.0 / 60); frames += 1 }
    check("the cast's sprites are made ahead within a few seconds of opening (2 ms a frame at most)", w.view.prewarmDone && frames < 600,
          String(format: "(%d sprites in %d frames, %.1f s; the cache holds %d)", need, frames, Double(frames) / 60, FolkArt.spriteCount))
}

// ============================================================ 8. stills, close-ups, GIFs
if mode == "nighter" {
    closeUp(shot(night), from: 700, width: 240, zoom: 4, to: path("close-night-er"))
}
if wants("stills") {
    sheet([("DAY 11:20 (988 pt, the whole bar)", shot(day)),
           ("MORNING 07:40", shot(at(7, 40))),
           ("DUSK 18:10", shot(dusk)),
           ("EVENING 21:15", shot(at(21, 15))),
           ("NIGHT 02:40: the night shift (dim, the moon, the triage nurse dozing, the mug napping)", shot(night))], width: 988, mag: 1, to: path("stills-988"))
    sheet([("IDLE SCREEN 572 pt, day 11:20", shot(day, width: 572, idle: true)),
           ("IDLE SCREEN 572 pt, dusk 18:10", shot(dusk, width: 572, idle: true)),
           ("IDLE SCREEN 572 pt, night 02:40", shot(night, width: 572, idle: true))], width: 572, mag: 2, to: path("stills-572"))
    var zooms: [(String, HospitalView)] = []
    for d in HospitalDept.allCases {
        let v = shot(day, t: 4) { r in r.view.release(atX: r.scene.layout.rect(d)!.midX); r.run(9) }
        zooms.append(("tap on \(d.title): \"\(v.scene!.story ?? "-")\"", v))
    }
    zooms.append(("night, tap on the ER", shot(night, t: 4) { r in r.view.release(atX: r.scene.layout.rect(.er)!.midX); r.run(9) }))
    sheet(zooms, width: 988, mag: 1, to: path("zooms"))
    var amb: [(String, HospitalView)] = []
    for u in [2.0, 6.0, 9.5, 14.0, 20.0, 26.0, 30.0] {
        let v = shot(day, t: 0.1) { r in
            let a = r.scene.ambulance!
            let now = r.t
            r.run((now / a.period).rounded(.up) * a.period + u - now)
        }
        amb.append(("the ambulance's cycle at \(u) s", v))
    }
    sheet(amb, width: 988, mag: 1, to: path("ambulance"))
    let d = shot(day), n = shot(night)
    for (k, x0) in [28, 268, 508, 748].enumerated() {
        closeUp(d, from: CGFloat(x0), width: 240, zoom: 4, to: path("close-day-\(k)"))
        closeUp(n, from: CGFloat(x0), width: 240, zoom: 4, to: path("close-night-\(k)"))
    }
    closeUp(n, from: 700, width: 240, zoom: 4, to: path("close-night-er"))
    closeUp(amb[1].1, from: 680, width: 308, zoom: 4, to: path("close-ambulance"))
    closeUp(zooms[HospitalDept.or.rawValue].1, from: 300, width: 400, zoom: 3, to: path("close-zoom-or"))
    closeUp(zooms[HospitalDept.maternity.rawValue].1, from: 60, width: 400, zoom: 3, to: path("close-zoom-maternity"))
    let i = shot(day, width: 572, idle: true)
    closeUp(i, from: 0, width: 286, zoom: 4, to: path("close-idle-left"))
    closeUp(i, from: 286, width: 286, zoom: 4, to: path("close-idle-right"))
}

if wants("cast") {
    // everyone, at real 2x pixels magnified 5x
    let L988 = HospitalLayout(width: 988, idle: false)
    var looks: [(FolkLook, FolkAct, FolkCarry, FolkAgent.Prop)] = [(FolkLook.layal, .wave, .none, .none)]
    var seen = Set<String>(["layal"])
    for tier in [HospitalClock(minuteOfDay: 11 * 60), HospitalClock(minuteOfDay: 2 * 60)] {
        let sc = HospitalScene(layout: L988, clock: tier)
        for a in sc.cast where !seen.contains(a.look.id) {
            seen.insert(a.look.id)
            let leg = a.script.legs.first { $0.kind == .stay } ?? a.script.legs[0]
            looks.append((a.look, leg.act, leg.carry, a.prop))
        }
    }
    let cell: CGFloat = 40, cols = 12
    let rowsN = (looks.count + cols - 1) / cols
    let mag: CGFloat = 5
    let (rep, g) = newSheet(Int(cell * 2 * mag) * cols, Int((H * 2 * mag + 24) * CGFloat(rowsN)))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    for (i, l) in looks.enumerated() {
        let (b, bg) = newSheet(Int(cell * 2), 60)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
        drawTopDown(bg, origin: .zero, scale: 2, height: H) {
            HospitalArt.room(.icu).wall.setFill(); NSRect(x: 0, y: 0, width: cell, height: 30).fill()
            let pose = FolkAgent.pose(l.1, x: 10, facing: 1, time: 0.7, seed: 3, scale: l.0.scale)
            var prop = l.3
            if case .none = prop, l.1 == .sit || l.1 == .doze || l.1 == .desk { prop = .chair(HospitalArt.rgb(0.5, 0.5, 0.6)) }
            let st = FolkState(name: l.0.id, look: l.0, x: 15, feet: 28, facing: 1, act: l.1, pose: pose, carry: l.2, visible: true,
                               inElevator: false, cargo: true, prop: prop)
            HospitalArt.drawPerson(st, t: 0.7, spriteScale: 2)
        }
        NSGraphicsContext.restoreGraphicsState()
        let cx = CGFloat(i % cols) * cell * 2 * mag, cy = CGFloat(rep.pixelsHigh) - CGFloat(i / cols + 1) * (H * 2 * mag + 24)
        g.cgContext.draw(b.cgImage!, in: CGRect(x: cx, y: cy, width: cell * 2 * mag, height: H * 2 * mag))
        label(l.0.id, cx + 6, cy + H * 2 * mag + 4, size: 14)
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, path("cast"))
    print("\nthe cast sheet: \(looks.count) people (Layal first)")

    // Layal next to the pill's own doctor (DoctorArt), mid-stride: the same doctor
    let (cmp, cg) = newSheet(80 * 2 * 6, 60 * 6)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = cg
    cg.cgContext.interpolationQuality = .none
    let (b, bg) = newSheet(160, 60)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
    drawTopDown(bg, origin: .zero, scale: 2, height: H) {
        NSColor(white: 0.2, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 80, height: 30).fill()
        var f = DoctorFrame(); f.activity = .walk; f.t = 0.125; f.x = 20; f.facing = 1
        DoctorArt.draw(f, in: NSRect(x: 0, y: 0, width: 40, height: 30))
        FolkArt.draw(FolkLook.layal, .walk(3), feet: CGPoint(x: 60, y: 26.4), facing: 1, scale: nil)
    }
    NSGraphicsContext.restoreGraphicsState()
    cg.cgContext.draw(b.cgImage!, in: CGRect(x: 0, y: 0, width: 960, height: 360))
    NSGraphicsContext.restoreGraphicsState()
    save(cmp, path("layal-vs-doctorart"))
    // the same figure: Layal drawn at the pill's scale over DoctorArt's walk, pixel for pixel in the figure's box
    var big = FolkLook.layal; big.scale = 0.92
    func figure(_ body: () -> Void) -> NSBitmapImageRep {
        let (r, gg) = newSheet(80, 60)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = gg
        drawTopDown(gg, origin: .zero, scale: 2, height: H) { NSColor(white: 0.2, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 40, height: 30).fill(); body() }
        NSGraphicsContext.restoreGraphicsState()
        return r
    }
    let docRep = figure {
        let g = NSGraphicsContext.current!.cgContext
        g.saveGState(); g.clip(to: CGRect(x: 0, y: 0, width: 40, height: 26.0))
        var f = DoctorFrame(); f.activity = .walk; f.t = 0.125; f.x = 20; f.facing = 1
        DoctorArt.draw(f, in: NSRect(x: 0, y: 0, width: 80, height: 30.1)); g.restoreGState()        // her feet at 26.5 (a whole pixel)
    }
    let mine = figure {
        let g = NSGraphicsContext.current!.cgContext
        g.saveGState(); g.clip(to: CGRect(x: 0, y: 0, width: 40, height: 26.0))
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 80, height: 30.1), xRadius: 6, yRadius: 6).addClip()
        FolkArt.draw(big, .walk(3), feet: CGPoint(x: 20, y: 26.5), facing: 1, scale: nil); g.restoreGState()
    }
    let dl = meanDiff(docRep, mine)
    check("Layal is DoctorArt's doctor (her walk drawn both ways, same size: mean difference)", dl < 1.0, String(format: "(%.3f / 255)", dl))
}

if wants("gif") {
    // 14 s of the whole bar at 25 fps (a GIF cannot do 60): a tap on the ER at 3 s, a drag at 8.5 s, then let go
    let gifFPS = 25.0
    let r = rig(at(10, 5), t: 1)
    var frames: [CGImage] = []
    for k in 0..<Int(14 * gifFPS) {
        let s = Double(k) / gifFPS
        if k == Int(3 * gifFPS) { r.view.release(atX: r.scene.layout.rect(.er)!.midX) }
        if k == Int(8.5 * gifFPS) { r.view.touchDown(x: 430) }
        if s > 8.5 && s < 10 { r.view.touchMoved(x: 430 + CGFloat(s - 8.5) * 200) }       // a drag to the right: along to the lab and the OR
        if k == Int(10 * gifFPS) { r.view.touchUp(x: 730, cancelled: false) }
        if k == Int(12.5 * gifFPS) { r.view.release(atX: r.scene.captionRect(at: r.t, textWidth: r.view.captionWidth(r.scene))?.midX ?? 500) }
        r.run(1 / gifFPS)
        frames.append(pixels(r.view).cgImage!)
    }
    writeGIF(frames, fps: gifFPS, to: path("scene", "gif"))
    let i = rig(at(22, 40), width: 572, idle: true, t: 1)
    var iframes: [CGImage] = []
    for _ in 0..<Int(8 * gifFPS) { i.run(1 / gifFPS); iframes.append(pixels(i.view).cgImage!) }
    writeGIF(iframes, fps: gifFPS, to: path("idle-572", "gif"))
    print("\nGIFs: the whole bar 14 s (a tap on the ER, a drag, let go) and the idle screen at 572 pt 8 s, at 25 fps (the view runs at 60)")
}

if !costLines.isEmpty { print("\nCOST at 60 fps while shown:\n  " + costLines.joined(separator: "\n  ")) }
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote files next to \(outPath)")
if failures > 0 { exit(1) }
