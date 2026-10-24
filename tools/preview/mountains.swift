import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// The weekend in the mountains (src/FamilyMountains.swift), proved offscreen: both views built exactly as the app
// builds them (MountainTripScene(), MountainTripView()) and wired; the season, the light and the road; the moment on a
// simulated 60 fps clock (its haptics, its end, the car stopping at the house, the sandwiches going back, everyone out
// and in their places); the game (its clock only while shown and driving, parked after two quiet minutes, a honk, a
// wave, the photo stop, a drag the road follows, one tap = one action whichever way the bar sends it, a drag never a
// tap); both hosts drawing the same pixels; a frame through a context that reports 1x as sharp as at 2x; the cost of
// a frame at 60 fps (2x bitmap and a layer-backed window); stills of every state at real 2x size at 988 and 572 pt,
// magnified close-ups, and GIFs.
//   bash tools/preview.sh mountains /path/out.png

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}
func newSheet(_ w: Int, _ h: Int) -> (NSBitmapImageRep, NSGraphicsContext) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return (r, NSGraphicsContext(bitmapImageRep: r)!)
}
func savePNG(_ rep: NSBitmapImageRep, _ path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
func writeGIF(_ frames: [CGImage], _ path: String, fps: Double) {
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / fps]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
}
func meanDiff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
    var total = 0.0; let n = a.bytesPerRow * a.pixelsHigh
    for k in 0..<n { total += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
    return total / Double(n)
}
func flippedCopy(_ a: NSBitmapImageRep) -> NSBitmapImageRep {
    let (fl, fg) = newSheet(a.pixelsWide, a.pixelsHigh)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
    fg.cgContext.translateBy(x: 0, y: CGFloat(a.pixelsHigh)); fg.cgContext.scaleBy(x: 1, y: -1)
    fg.cgContext.draw(a.cgImage!, in: CGRect(x: 0, y: 0, width: a.pixelsWide, height: a.pixelsHigh))
    NSGraphicsContext.restoreGraphicsState()
    return fl
}
let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }

/// `body` drawn into a w x h point bitmap at `scale` px/pt, through a top-down host (or a bottom-up one).
func render(_ w: CGFloat, _ h: CGFloat, scale: CGFloat = 2, flipped: Bool = true, _ body: () -> Void) -> NSBitmapImageRep {
    let (rep, g) = newSheet(Int(w * scale), Int(h * scale))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor.black.setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    let cg = g.cgContext
    cg.saveGState()
    cg.scaleBy(x: scale, y: scale)
    if flipped { cg.translateBy(x: 0, y: h); cg.scaleBy(x: 1, y: -1) }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: flipped)
    body()
    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}
/// A view's own draw(), the way a host calls it.
func pixels(_ v: NSView, flipped: Bool = true, scale: CGFloat = 2) -> NSBitmapImageRep {
    render(v.bounds.width, v.bounds.height, scale: scale, flipped: flipped) { v.draw(v.bounds) }
}
/// The real bar's situation: a context whose CTM says 1x, shown on a 2x display. A PDF page reports 1x while it
/// records and is rasterized later at whatever scale it is shown; this rasterizes it at 2x.
func viaOneXRecording(width w: CGFloat, height h: CGFloat, _ body: () -> Void) -> (NSBitmapImageRep, CGFloat) {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: w, height: h)
    let pdf = CGContext(consumer: CGDataConsumer(data: data as CFMutableData)!, mediaBox: &box, nil)!
    pdf.beginPDFPage(nil)
    pdf.translateBy(x: 0, y: h); pdf.scaleBy(x: 1, y: -1)
    let reported = hypot(pdf.ctm.a, pdf.ctm.b)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: pdf, flipped: true)
    NSColor.black.setFill(); NSRect(x: 0, y: 0, width: w, height: h).fill()
    body()
    NSGraphicsContext.restoreGraphicsState()
    pdf.endPDFPage(); pdf.closePDF()
    let doc = CGPDFDocument(CGDataProvider(data: data as CFData)!)!
    let (b, g) = newSheet(Int(w * 2), Int(h * 2))
    g.cgContext.scaleBy(x: 2, y: 2)
    g.cgContext.drawPDFPage(doc.page(at: 1)!)
    return (b, reported)
}
func blit(_ rep: NSBitmapImageRep, into g: NSGraphicsContext, x: CGFloat, y: CGFloat, zoom: CGFloat) {
    g.cgContext.saveGState()
    g.cgContext.interpolationQuality = .none
    g.cgContext.draw(rep.cgImage!, in: CGRect(x: x, y: y, width: CGFloat(rep.pixelsWide) * zoom, height: CGFloat(rep.pixelsHigh) * zoom))
    g.cgContext.restoreGState()
}
func label(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 13) {
    (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: NSColor(white: 0.85, alpha: 1)])
}
/// Rows of 2x frames, each under its caption, magnified `zoom` times nearest-neighbour.
func sheet(_ rows: [(String, NSBitmapImageRep)], zoom: CGFloat, _ file: String) {
    let w = rows.map { $0.1.pixelsWide }.max()! * Int(zoom) + 20
    let rowH = rows.map { $0.1.pixelsHigh }.max()! * Int(zoom) + 22
    let (s, g) = newSheet(w, rowH * rows.count + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.07, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: s.pixelsWide, height: s.pixelsHigh).fill()
    for (i, (name, rep)) in rows.enumerated() {
        let y = CGFloat(s.pixelsHigh - (i + 1) * rowH)
        blit(rep, into: g, x: 10, y: y, zoom: zoom)
        label(name, 10, y + CGFloat(rep.pixelsHigh) * zoom + 3)
    }
    NSGraphicsContext.restoreGraphicsState()
    savePNG(s, file)
}
func zoomed(_ rep: NSBitmapImageRep, _ x0: CGFloat, _ x1: CGFloat) -> NSBitmapImageRep {
    NSBitmapImageRep(cgImage: rep.cgImage!.cropping(to: CGRect(x: 2 * x0, y: 0, width: 2 * (x1 - x0), height: 60))!)
}
func beirut(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
    var c = DateComponents(); c.year = y; c.month = mo; c.day = d; c.hour = h; c.minute = mi
    c.timeZone = TwoCitiesArt.beirut.zone
    return Calendar(identifier: .gregorian).date(from: c)!
}
func near(_ a: CGFloat, _ b: CGFloat, _ tol: CGFloat = 0.01) -> Bool { abs(a - b) <= tol }

let friday = beirut(2026, 10, 23, 17, 20)            // a Friday evening in October: dusk on the corniche
let winterDay = beirut(2027, 1, 15, 13, 0), springEve = beirut(2027, 4, 16, 18, 40), summerDay = beirut(2026, 7, 10, 11, 0)
let winterNight = beirut(2027, 1, 15, 20, 30), lateNight = beirut(2026, 10, 23, 21, 30)
let S = MountainTripScript.self

func momentFrame(_ t: Double, _ w: CGFloat, start: Date = friday, season: MountainSeason? = nil) -> MountainFrame {
    S.frame(at: t, width: w, start: start, season: season ?? MountainSeason.of(start))
}
func still(_ f: MountainFrame) -> NSBitmapImageRep {
    render(f.width, 30) { MountainArt.draw(f, in: NSRect(x: 0, y: 0, width: f.width, height: 30)) }
}

/// A game view on a simulated clock, built the app's way.
final class Rig {
    let view = MountainTripView()
    var clock = 1000.0
    var logs: [String] = [], haptics: [Bool] = [], exits = 0, touches = 0
    init(width: CGFloat = 988, date: Date = beirut(2026, 10, 24, 11, 0)) {
        view.frame = NSRect(x: 0, y: 0, width: width, height: 30)
        view.now = { [unowned self] in self.clock }
        view.clock = { [unowned self] in date.addingTimeInterval(self.clock - 1000) }
        view.log = { [unowned self] in self.logs.append($0) }
        view.onHaptic = { [unowned self] in self.haptics.append($0) }
        view.onExit = { [unowned self] in self.exits += 1 }
        view.onTouch = { [unowned self] in self.touches += 1 }
        view.drive.random = { 0.5 }
    }
    func run(_ seconds: Double) { for _ in 0..<Int((seconds * 60).rounded()) { clock += 1.0 / 60; view.tick() } }
    var frame: MountainFrame { view.shownFrame }
    /// A spot on the bar with nothing to wave at and no car: a photo stop.
    func scenery(from x0: CGFloat? = nil) -> CGFloat {
        var x = x0 ?? frame.width - 24
        while view.target(at: x) != .scenery && x > 200 { x -= 13 }
        return x
    }
}
var rigsKept: [Rig] = []

// ============================================================ 1. wiring
print("1. wiring (built with MountainTripScene() and MountainTripView(), exactly as the app does)")
do {
    let scene = MountainTripScene()
    let p = tapViewWiringProblem(scene)
    check("MountainTripScene() can take her taps", p == nil, p ?? "")
    check("...the bar's size before the host sizes it, top-down", scene.bounds.size == NSSize(width: 988, height: 30) && scene.isFlipped)
    check("...no timer before play()", !scene.isTicking && scene.framesDrawn == 0)
    let asMoment: MomentView = scene
    check("...it is a MomentView", asMoment.framesDrawn == 0)
    let game = MountainTripView()
    let q = gameWiringProblem(game)
    check("MountainTripView() can take her taps", q == nil, q ?? "")
    check("...the bar's size, top-down, asks for the touches themselves (drags)", game.bounds.size == NSSize(width: 988, height: 30)
          && game.isFlipped && game.allowedTouchTypes.contains(.direct))
    check("...made paused: no timer", game.paused && !game.isTicking)
    var taps = 0
    scene.onTap = { taps += 1 }
    scene.performClick(nil)
    check("a tap on the moment (its button's own action) reaches onTap", taps == 1)
}

// ============================================================ 2. the season, the light, the road
print("\n2. the season, the light, the road")
do {
    check("seasons: January winter, March still winter (Faraya skis), April spring, July summer, October autumn",
          MountainSeason.of(beirut(2027, 1, 10, 12, 0)) == .winter && MountainSeason.of(beirut(2027, 3, 20, 12, 0)) == .winter
          && MountainSeason.of(beirut(2027, 4, 20, 12, 0)) == .spring && MountainSeason.of(beirut(2026, 7, 1, 12, 0)) == .summer
          && MountainSeason.of(friday) == .autumn)
    let dusk = MountainLight.at(friday), noon = MountainLight.at(beirut(2026, 10, 23, 12, 0)), late = MountainLight.at(lateNight)
    check("Friday 23 Oct 17:20 in Beirut is dusk (the warm band), noon is day, 21:30 is night",
          dusk.glow > 0.3 && noon.day > 0.95 && noon.isDay && late.dark > 0.9 && !late.isDay,
          String(format: "(dusk glow %.2f, noon day %.2f, night dark %.2f)", dusk.glow, noon.day, late.dark))
    let l0 = S.frame(at: 0, width: 988, start: friday, season: .autumn).light, l1 = S.frame(at: 16, width: 988, start: friday, season: .autumn).light
    check("the sky runs on as they drive (48 min of sky in 16 s: dusk deepens)", l1.dark > l0.dark + 0.1, String(format: "(dark %.2f -> %.2f)", l0.dark, l1.dark))
    check("street lamps and windows are off by day, on at night", noon.lamps == 0 && late.lamps == 1)

    let W = MountainWorld.self
    var zones: [MountainZone] = []
    var t = 0.0
    while t <= S.stopAt { let z = W.zone(S.distance(at: t), W.nearMap, W.loop); if zones.last != z { zones.append(z) }; t += 1 / 60 }
    check("the moment drives Beirut -> the coast -> the villages -> the mountains -> the cedars", zones == [.city, .coast, .village, .alpine, .cedars],
          zones.map { "\($0)" }.joined(separator: " -> "))
    var loopZones: [MountainZone] = []
    var u: CGFloat = 0
    while u < W.loop + 1 { let z = W.zone(u, W.nearMap, W.loop); if loopZones.last != z { loopZones.append(z) }; u += 5 }
    check("one loop of the game's road: up to the cedars and back down to Beirut", loopZones == [.city, .coast, .village, .alpine, .cedars, .alpine, .village, .coast, .city],
          loopZones.map { "\($0)" }.joined(separator: " "))
    check("the road wraps: the same stretch a loop later (near and middle distance)",
          (0..<200).allSatisfy { i in let q = CGFloat(i) * 23.7 - 700; return W.zone(q, W.nearMap, W.loop) == W.zone(q + W.loop, W.nearMap, W.loop)
              && W.zone(q, W.midMap, W.midLoop) == W.zone(q + W.midLoop * 3, W.midMap, W.midLoop) })
    var jump: CGFloat = 0
    var q: CGFloat = -420
    while q < W.midLoop - 420 { jump = max(jump, abs(MountainArt.midTop(q + 0.5) - MountainArt.midTop(q))); q += 0.5 }
    check("the hills never jump where two stretches meet (every 0.5 pt of the middle distance's loop)", jump < 0.35, String(format: "(largest step %.3f pt)", jump))
    var altJump: CGFloat = 0
    u = -700
    while u < W.loop - 700 { altJump = max(altJump, abs(W.altitude(at: u + 1) - W.altitude(at: u))); u += 1 }
    check("the far range grows smoothly as the car climbs", altJump < 0.01, String(format: "(largest step %.4f per pt)", altJump))
    func zoneOf(_ k: MountainWorld.Landmark) -> MountainZone { W.zone(W.landmarkList.first { $0.kind == k }!.u, W.nearMap, W.loop) }
    check("the ka'ak seller is on the corniche, the shepherd in a village, the house among the cedars",
          zoneOf(.kaak) == .city && zoneOf(.shepherd) == .village && W.zone(W.house, W.nearMap, W.loop) == .cedars)
    check("landmarks keep clear of each other", W.landmarkList.enumerated().allSatisfy { i, a in
        W.landmarkList.enumerated().allSatisfy { j, b in i == j || a.kind == .walker || b.kind == .walker || abs(a.u - b.u) > a.kind.clearance + b.kind.clearance } })
}

// ============================================================ 3. the moment on a simulated clock
print("\n3. the moment (a simulated clock at 60 fps)")
do {
    for w in [988.0, 572.0] as [CGFloat] {
        let v = MountainTripScene()
        v.frame = NSRect(x: 0, y: 0, width: w, height: 30)
        var clock = 100.0
        var logs: [String] = [], haptics: [(Double, Bool)] = [], done = 0
        v.now = { clock }
        v.log = { logs.append($0) }
        v.date = friday
        v.onHaptic = { haptics.append((clock - 100, $0)) }
        v.play { done += 1 }
        check("[\(Int(w)) pt] play(): a 60 fps clock, logged once", v.isTicking && logs == ["mountains: trip (autumn) plays at \(Int(w)) pt, 16.0 s"], logs.joined(separator: " | "))
        var drawn = 0, step = 0
        var monotone = true, last: CGFloat = -1
        while clock - 100 < 17 && v.isPlaying {
            clock += 1.0 / 60
            v.tick()
            step += 1
            if step % 6 == 0 && v.isPlaying { _ = pixels(v); drawn += 1 }
            let s = v.shownFrame.s
            if s < last - 0.0001 { monotone = false }
            last = s
        }
        check("[\(Int(w)) pt] it ends by itself at 16 s, done exactly once, no timer after", done == 1 && !v.isTicking && abs(v.t - 16) < 0.02,
              String(format: "(done %d at %.2f s)", done, v.t))
        check("[\(Int(w)) pt] the car only ever goes forward", monotone)
        check("[\(Int(w)) pt] its frames were counted (the proof on the real bar)", v.framesDrawn == drawn && logs.last == "mountains: trip (autumn) done, \(drawn) frames drawn at \(Int(w)) pt",
              logs.last ?? "")
        let want = S.haptics
        check("[\(Int(w)) pt] every haptic once, on time, in order (the honk and the stop firm)", haptics.count == want.count
              && zip(haptics, want).allSatisfy { abs($0.0 - $1.at) < 1.0 / 60 + 0.001 && $0.1 == $1.firm },
              haptics.map { String(format: "%.2f%@", $0.0, $0.1 ? "!" : "") }.joined(separator: " "))
        clock += 5; v.tick()
        check("[\(Int(w)) pt] a stray tick afterwards does nothing", done == 1 && !v.isTicking && logs.count == 2)
        let v2 = MountainTripScene()
        var d2 = 0, c2 = 0.0
        v2.now = { c2 }; v2.log = { _ in }
        v2.play { d2 += 1 }
        for _ in 0..<300 { c2 += 1.0 / 60; v2.tick() }
        v2.stop()
        for _ in 0..<1200 { c2 += 1.0 / 60; v2.tick() }
        check("[\(Int(w)) pt] stop() half way: no done, no timer, nothing moves after", d2 == 0 && !v2.isTicking && abs(v2.t - 5) < 0.02)
    }
}

// ============================================================ 4. the moment's story
print("\n4. the moment's story (who is where, when)")
do {
    check("the speed: shaped by hand, then exactly to the house: it stops at \(S.stopAt) s", near(S.distance(at: S.stopAt), S.arrival, 0.01)
          && S.speed(at: S.stopAt + 0.01) == 0 && near(S.distance(at: 15), S.arrival, 0.01) && S.speed(at: 5) > 140 && S.speed(at: 5) < 190,
          String(format: "(%.1f pt by %.1f s, cruising at %.0f pt/s)", S.distance(at: S.stopAt), S.stopAt, S.speed(at: 5)))
    for w in [988.0, 572.0] as [CGFloat] {
        let f = momentFrame(15, w)
        let house = MountainWorld.house - (f.s - f.carX)
        check("[\(Int(w)) pt] the car stops with the house \(Int(S.houseAhead)) pt ahead, on the bar", near(house, f.carX + S.houseAhead, 0.05) && house + 30 < w,
              String(format: "(car at %.0f, house at %.1f)", f.carX, house))
        check("[\(Int(w)) pt] at 15 s nobody is left in the car; all five stand in front of the house, in their own poses",
              f.riders.isEmpty && f.walkers.count == 5 && f.walkers.allSatisfy { $0.pose == .signature && !$0.walking }
              && f.walkers.map(\.member) == [.yasso, .ahmad, .loulou, .mama, .baba]
              && f.walkers.allSatisfy { abs($0.x - house) < 34 } && f.walkers.last!.x + FamilyArt.halfWidth(.baba, scale: MountainArt.familyScale) < w - 4,
              f.walkers.map { "\($0.member.name) \(Int($0.x))" }.joined(separator: ", "))
        let xs = f.walkers.map(\.x)
        check("[\(Int(w)) pt] side by side, 13 pt apart (shoulder to shoulder, nobody on top of anybody)", zip(xs, xs.dropFirst()).allSatisfy { near($1 - $0, 13) })
        let arrivals = S.exits.map { e -> Double in
            var t = e.at
            while t < 16 && S.walker(e.m, out: e.at, spot: e.spot, t: t, carX: f.carX)?.pose != .signature { t += 0.01 }
            return t
        }
        check("[\(Int(w)) pt] everyone is in their place before \"Wsolna!\" has been up a second", arrivals.allSatisfy { $0 < 14.95 },
              arrivals.map { String(format: "%.2f", $0) }.joined(separator: " "))
        let k = S.frame(at: 1.5, width: w, start: friday, season: .autumn)
        let kaak = 440 - (k.s - k.carX)
        check("[\(Int(w)) pt] the ka'ak seller is ahead of the car, in view, when Baba honks (and still on the bar when he answers)",
              kaak > MountainArt.carSpan(k.carX).upperBound + 10 && kaak < w - 20 && 440 - (S.distance(at: 3.0) - k.carX) < w,
              String(format: "(he is at %.0f, the car's front at %.0f)", kaak, MountainArt.carSpan(k.carX).upperBound))
        let sh = stride(from: 8.1, through: 9.9, by: 0.05).allSatisfy { t in let fr = momentFrame(t, w); let x = 1360 - (fr.s - fr.carX); return x > 30 && x < w - 30 }
        check("[\(Int(w)) pt] the shepherd is on the bar the whole time they wave and he answers", sh)
        for (t, name) in [(1.5, "opening"), (14.5, "arrival")] {
            let fr = momentFrame(t, w)
            guard let c = fr.caption else { check("[\(Int(w)) pt] the \(name) caption", false); continue }
            let font = MountainArt.captionFont(c.text, room: c.lane.width - 14)
            let pill = CelebrationArt.pill(c.text, font: font, centredIn: c.lane)
            let fits = CelebrationArt.lineWidth(c.text, font) <= pill.width - 13
            let clearOfCar = pill.minX > MountainArt.carSpan(fr.carX).upperBound || pill.maxX < MountainArt.carSpan(fr.carX).lowerBound
            let clearOfFamily = name == "opening" || pill.minX > fr.walkers.map(\.x).max()! + 8 || pill.maxX < MountainArt.carSpan(fr.carX).lowerBound
            check("[\(Int(w)) pt] the \(name) caption \"\(c.text)\" fits its pill, on the bar, clear of the car\(name == "arrival" ? " and the family" : "")",
                  fits && pill.minX >= 0 && pill.maxX <= w && clearOfCar && clearOfFamily,
                  String(format: "(%.1f pt font, pill %.0f-%.0f)", font.pointSize, pill.minX, pill.maxX))
        }
    }
    var meets = true
    for h in S.handOffs where !h.toss {
        let tm = h.at + S.meetTime + 0.001
        let a = S.handOff(h.from, at: tm), b = S.handOff(h.to, at: tm)
        meets = meets && a != nil && b != nil && near(a!.hand.x, h.point.x) && near(a!.hand.y, h.point.y) && near(b!.hand.x, h.point.x) && near(b!.hand.y, h.point.y)
            && a!.back && !b!.back
    }
    check("every hand-off: the giver turned round, both hands meet at the same point", meets)
    let pillars: [ClosedRange<CGFloat>] = [-2.6...1.6, -25.4...(-21.2)]
    check("...where she can see it: above the sills, clear of the pillars",
          S.handOffs.allSatisfy { h in h.point.y < MountainArt.belt - 1.5 && pillars.allSatisfy { !$0.contains(h.point.x) } }
          && [S.tossFrom, S.tossTo].allSatisfy { p in p.y < MountainArt.belt - 1.5 && pillars.allSatisfy { !$0.contains(p.x) } })
    let toss = S.handOffs.first { $0.toss }!
    let fl0 = S.flight(at: toss.at + S.release + 0.0001)!, fl1 = S.flight(at: toss.at + S.land - 0.0001)!
    check("Ahmad's toss leaves his hand and lands in Yasso's", near(fl0.at.x, S.tossFrom.x, 0.05) && near(fl1.at.x, S.tossTo.x, 0.05) && near(fl1.at.y, S.tossTo.y, 0.1)
          && near(S.handOff(.ahmad, at: toss.at + S.release)!.hand.x, S.tossFrom.x, 0.05)
          && near(S.handOff(.yasso, at: toss.at + S.land)!.hand.x, S.tossTo.x, 0.05))
    check("Mama hands out three; Loulou, Ahmad and Yasso each end up with one and eat it; all gone by the villages",
          S.handOffs.filter { $0.from == .mama }.count == 3
          && [FamilyMember.loulou, .ahmad, .yasso].allSatisfy { S.holds($0, at: 7.2) && S.rider($0, at: 7.2).pose == .eat && S.rider($0, at: 7.2).held == .sandwich }
          && !S.holds(.mama, at: 7.2) && FamilyMember.allCases.allSatisfy { !S.holds($0, at: 8.0) })
    check("Baba drives the whole way; Mama navigates on her phone; Ahmad's arm is out of the window",
          stride(from: 0.0, to: S.stopAt, by: 0.05).allSatisfy { S.rider(.baba, at: $0).pose == .drive }
          && S.rider(.mama, at: 1).held == .phone && S.rider(.mama, at: 11).held == .phone && S.rider(.ahmad, at: 2).armOut && S.rider(.ahmad, at: 12).armOut)
    check("they all wave at the shepherd and cheer at the mountains (Baba keeps his hands on the wheel)",
          [FamilyMember.mama, .loulou, .ahmad, .yasso].allSatisfy { S.rider($0, at: 8.5).pose == .wave && S.rider($0, at: 10).pose == .cheer })
    check("Yasso's curls blow out of her window at speed (the wind is full while they cruise)", momentFrame(6, 988).speed >= 110)
    check("the moment never shows a ‹ (a tap anywhere ends it)", !momentFrame(5, 988).back && !momentFrame(15, 572).back)
    check("it fades in from black and out to black", momentFrame(0, 988).shade == 1 && momentFrame(16, 988).shade > 0.999 && momentFrame(5, 988).shade == 0)
}

// ============================================================ 5. the game: the clock
print("\n5. the game: the clock (60 fps only while shown and driving; nothing paused or parked)")
do {
    let r = Rig()
    check("made: paused, no timer", r.view.paused && !r.view.isTicking)
    r.view.paused = false
    check("shown: a 60 fps clock (1/60 s), logged", r.view.isTicking && abs((r.view.frameInterval ?? 0) - 1.0 / 60) < 1e-9
          && r.logs == ["mountains: drive open at 988 pt (autumn)"], r.logs.joined(separator: " | "))
    let s0 = r.view.drive.s
    r.run(10)
    check("it cruises at 150 pt/s (10 s: 1,500 pt of road)", abs(r.view.drive.s - s0 - 1500) < 2, String(format: "(%.1f pt)", r.view.drive.s - s0))
    r.view.paused = true
    check("paused: no timer at all, logged closed", !r.view.isTicking && r.logs.last == "mountains: drive closed (0 photos, 0 honks, 0 waves)", r.logs.last ?? "")
    let s1 = r.view.drive.s
    r.run(5)
    check("a stray tick while paused moves nothing", r.view.drive.s == s1)
    r.clock += 3600
    r.view.paused = false
    r.run(1.0 / 60)
    check("shown again an hour later: it goes on from where it was (not an hour of road at once)", r.view.drive.s - s1 < 20 && r.view.isTicking,
          String(format: "(+%.1f pt)", r.view.drive.s - s1))
    r.run(MountainDrive.quietUntilParking + MountainDrive.parkTime + 0.5)
    check("two minutes without a touch: it pulls over and parks, logged, and the clock STOPS", r.view.drive.phase == .parked && !r.view.isTicking
          && r.logs.contains("mountains: parked (2 quiet minutes)"))
    let f = r.frame
    check("parked: engine off, \"Tap to drive on\"", !f.engineOn && f.speed == 0 && f.caption?.text == "🚗 Tap to drive on")
    let sp = r.view.drive.s
    r.run(3)
    check("parked: nothing moves", r.view.drive.s == sp)
    r.view.release(atX: 700)
    check("a tap drives on: the clock is back, logged, no photo from that tap", r.view.drive.phase == .driving && r.view.isTicking && r.view.drive.photos == 0
          && r.logs.last == "mountains: drive on")
    r.run(3)
    check("...and it is driving again", r.view.drive.s > sp + 200)
    var seen: [MountainZone] = []
    for _ in 0..<(30 * 60) { r.clock += 1.0 / 60; r.view.tick(); let z = MountainWorld.zone(r.view.drive.s, MountainWorld.nearMap, MountainWorld.loop); if seen.last != z { seen.append(z) } }
    check("a long drive goes round the whole loop and back to Beirut", Set(seen).count == 5 && seen.contains(.city), seen.map { "\($0)" }.joined(separator: " "))
    check("cars come the other way along the coast and villages, and go once they are far behind",
          r.view.drive.traffic.allSatisfy { $0.u > r.view.drive.s - 1600 } && r.view.drive.traffic.count < 12, "(\(r.view.drive.traffic.count) on the road)")
}

// ============================================================ 6. the game: taps, the photo stop, drags
print("\n6. the game: taps, the photo stop, drags, one tap = one action")
do {
    let r = Rig()
    r.view.paused = false
    r.run(0.5)
    let cx = r.frame.carX
    check("the car sits clear of the ‹ (its middle at \(Int(cx)) pt)", MountainArt.carSpan(cx).lowerBound > 28)
    r.view.release(atX: cx)
    check("a tap on the car: Baba honks (bip bip!), a firm haptic", r.view.drive.honks == 1 && r.haptics == [true] && r.frame.honk != nil && r.touches == 1)
    r.run(1)
    check("...for a moment", r.frame.honk == nil)
    var shepherd: (x: CGFloat, u: CGFloat)? = nil
    for _ in 0..<(60 * 40) {
        r.clock += 1.0 / 60; r.view.tick()
        let f = r.frame, off = f.s - f.carX
        if let m = MountainWorld.landmarks(from: off, to: off + f.width).first(where: { $0.kind == .shepherd }) {
            let x = m.u - off
            if x > MountainArt.carSpan(f.carX).upperBound + 30 && x < f.width - 40 { shepherd = (x, m.u); break }
        }
    }
    check("driving on, the shepherd comes along", shepherd != nil)
    if let sh = shepherd {
        check("a tap on him (or his flock) is a wave", r.view.target(at: sh.x) == .folk(u: sh.u, text: "Ahla w sahla!") && r.view.target(at: sh.x + 20) == .folk(u: sh.u, text: "Ahla w sahla!"))
        r.view.release(atX: sh.x)
        r.run(0.5)
        let f = r.frame
        check("...everyone waves out of the windows, a light haptic, and he waves back: \"Ahla w sahla!\"",
              r.view.drive.waves == 1 && r.haptics.last == false && f.greeted?.text == "Ahla w sahla!"
              && [FamilyMember.mama, .loulou, .ahmad, .yasso].allSatisfy { f.riders[$0]?.pose == .wave } && f.riders[.baba]?.pose == .drive)
        r.run(2.5)
        check("...for a moment", r.frame.greeted == nil && r.frame.riders[.mama]?.pose != .wave)
    }
    let spot = r.scenery()
    check("a tap on the scenery (nobody there) is a photo stop", r.view.target(at: spot) == .scenery, "(at \(Int(spot)))")
    let before = r.haptics.count
    r.view.release(atX: spot)
    check("...logged, a light haptic", r.view.drive.phase == .photo && r.logs.last == "mountains: photo stop" && r.haptics.count == before + 1)
    r.run(1.02)
    check("...the car pulls over and stops within a second", r.view.drive.speed == 0)
    r.run(1.9)
    var f = r.frame
    check("...everyone gets out and takes their place (Baba laughs, Mama waves, Loulou and Yasso make peace signs, Ahmad flexes)",
          f.riders.isEmpty && f.walkers.count == 5 && f.walkers.allSatisfy { $0.pose == MountainDrive.photoPoses[$0.member] }, f.walkers.map { "\($0.member.name) \($0.pose)" }.joined(separator: ", "))
    check("...3, 2, 1", ["📸 3…", "📸 2…", "📸 1…"].contains(f.caption?.text ?? ""), f.caption?.text ?? "none")
    r.view.release(atX: spot - 30)
    check("a tap during the photo does not start another", r.view.drive.photos == 1)
    let firm = r.haptics.filter { $0 }.count
    while r.view.drive.t - r.view.drive.photoAt < MountainDrive.flashAt + 0.05 { r.clock += 1.0 / 60; r.view.tick() }
    f = r.frame
    check("the flash (a firm haptic), \"Jebneh! 📸\", the polaroid round the family", r.haptics.filter { $0 }.count == firm + 1 && f.flash > 0.5
          && f.caption?.text == "Jebneh! 📸" && f.polaroid != nil && f.walkers.allSatisfy { f.polaroid!.rect.minX < $0.x && $0.x < f.polaroid!.rect.maxX })
    while r.view.drive.t - r.view.drive.photoAt < MountainDrive.startAt { r.clock += 1.0 / 60; r.view.tick() }
    f = r.frame
    check("everyone back in the car before it moves off", f.riders.count == 5 && f.walkers.isEmpty && r.view.drive.speed == 0)
    r.run(MountainDrive.photoLength - MountainDrive.startAt + 0.1)
    check("...and off they go again, cruising", r.view.drive.phase == .driving && abs(r.view.drive.speed - MountainDrive.cruise) < 1)

    let s0 = r.view.drive.s, photos = r.view.drive.photos, honks = r.view.drive.honks
    let id = AnyHashable(NSString(string: "finger-1"))
    r.view.touchDown([(x: 700, id: id)])
    var x: CGFloat = 700
    var back = false
    for _ in 0..<12 {
        r.clock += 1.0 / 60; r.view.tick()
        x -= 22; r.view.touchMoved([(x: x, id: id)])
        if r.view.drive.s < s0 { back = true }
    }
    f = r.frame
    check("dragging left: the road follows the finger, fast (\(Int(r.view.drive.speed)) pt/s), the back row cheers", r.view.drive.dragging
          && r.view.drive.speed > MountainDrive.whee && [FamilyMember.loulou, .ahmad, .yasso].allSatisfy { f.riders[$0]?.pose == .cheer })
    r.view.touchUp([(x: x, id: id)], cancelled: false)
    r.view.release(atX: x)
    check("the drag is never a tap: no photo, no honk, not on lifting, not from the release that follows", r.view.drive.photos == photos && r.view.drive.honks == honks && !r.view.drive.dragging)
    let fast = r.view.drive.speed
    r.run(0.5)
    check("let go: a flick coasts on", r.view.drive.speed > MountainDrive.cruise + 60 && r.view.drive.speed < fast, String(format: "(%.0f pt/s)", r.view.drive.speed))
    r.run(5)
    check("...then settles back to cruising", abs(r.view.drive.speed - MountainDrive.cruise) < 5)
    let id2 = AnyHashable(NSString(string: "finger-2"))
    r.view.touchDown([(x: 400, id: id2)])
    let sb = r.view.drive.s
    var minS = sb
    x = 400
    for _ in 0..<20 { r.clock += 1.0 / 60; r.view.tick(); x += 15; r.view.touchMoved([(x: x, id: id2)]); minS = min(minS, r.view.drive.s) }
    check("dragging right brakes to a stop, and never drives backwards", r.view.drive.speed < 1 && minS >= sb && !back)
    r.view.touchUp([(x: x, id: id2)], cancelled: false)
    r.run(4)
    let p0 = r.view.drive.photos
    let id3 = AnyHashable(NSString(string: "finger-3"))
    let sx = r.scenery()
    r.view.touchDown([(x: sx, id: id3)])
    r.clock += 0.08
    r.view.touchUp([(x: sx + 2, id: id3)], cancelled: false)
    check("a tap through the touches acts on the lift", r.view.drive.photos == p0 + 1 && r.logs.contains("mountains: touch input works (drags on)"))
    r.view.release(atX: sx + 2)
    check("...and the release that follows is the same tap: dropped", r.view.drive.photos == p0 + 1)
    r.run(MountainDrive.photoLength + 0.2)
    let h0 = r.view.drive.honks
    r.view.release(atX: r.frame.carX - 20)
    check("a release on its own (no touches came) acts by itself", r.view.drive.honks == h0 + 1)
    let t0 = r.touches
    r.view.release(atX: nil)
    check("a tap without a position: counted as a touch, changes nothing", r.touches == t0 + 1 && r.view.drive.honks == h0 + 1 && r.view.drive.photos == p0 + 1)
    let f4 = AnyHashable(NSString(string: "f4"))
    r.view.touchDown([(x: 600, id: f4)])
    r.view.touchUp([(x: 600, id: f4)], cancelled: true)
    r.view.release(atX: 600)
    check("a cancelled touch does nothing, and neither does its release", r.view.drive.photos == p0 + 1)
    r.view.release(atX: 12)
    check("‹ (the first 28 pt): onExit, once", r.exits == 1)
    let ro = Rig()
    MountainTripView.sawTouches = false
    ro.view.paused = false
    for i in 0..<6 { ro.view.release(atX: ro.frame.carX + CGFloat(i)); ro.run(1) }
    check("a bar that never sends the touches: taps still work, logged once as release-only", ro.view.drive.honks == 6
          && ro.logs.filter { $0.hasPrefix("mountains: release-only input") }.count == 1)
    var tr = MountainTouches()
    tr.down(x: 100, at: 0, id: nil)
    _ = tr.moved(x: 130, id: nil, at: 0.05)
    _ = tr.moved(x: 155, id: nil, at: 0.1)
    let up = tr.up(x: 160, id: nil, at: 0.2, cancelled: false)
    check("the tracker: a touch that moves 6+ pt is a drag (no tap on lifting, even with no identity), its release found where it ended",
          up.tap == nil && up.wasDrag && tr.release(x: 160, at: 0.25) == nil && tr.touches.isEmpty)
    tr.down(x: 300, at: 1, id: nil)
    let up2 = tr.up(x: 303, id: nil, at: 1.1, cancelled: false)
    check("the tracker: a small wobble is still a tap", up2.tap == 303 && !up2.wasDrag && tr.release(x: 303, at: 1.2) == nil)
}

// ============================================================ 7. hosts, resolution, cost
print("\n7. hosts, resolution and cost")
var bitmapMs = 0.0, layerMs = 0.0, layerWorst = 0.0
do {
    func playedScene(_ w: CGFloat, at t: Double, start: Date = friday) -> MountainTripScene {
        let v = MountainTripScene()
        v.frame = NSRect(x: 0, y: 0, width: w, height: 30)
        var c = 0.0
        v.now = { c }; v.log = { _ in }; v.date = start
        v.play {}
        while c < t { c += 1.0 / 60; v.tick() }
        return v
    }
    var worst = 0.0, apart = 999.0
    let rig = Rig(width: 572); rigsKept.append(rig); rig.view.paused = false; rig.run(3)
    for v in [playedScene(988, at: 5.4) as NSView, playedScene(572, at: 14.6, start: winterNight), playedScene(988, at: 9, start: winterDay), rig.view] {
        let a = pixels(v, flipped: false), b = pixels(v, flipped: true)
        worst = max(worst, meanDiff(a, b))
        apart = min(apart, meanDiff(b, flippedCopy(b)))
    }
    check("the same picture on a bottom-up and a top-down host (the moment and the game, 988 and 572 pt)", worst < 0.5,
          String(format: "(worst mean difference %.4f / 255; upside down would be %.1f)", worst, apart))
    let day = playedScene(988, at: 4, start: summerDay)
    let (shown, reported) = viaOneXRecording(width: 988, height: 30) { day.draw(day.bounds) }
    let direct = pixels(day)
    let d = meanDiff(shown, direct)
    check("through a context that reports 1x, shown at 2x: as sharp as drawing at 2x (nothing is cached, so nothing is stretched up)",
          reported == 1 && d < 1.5, String(format: "(the context reports %.0fx; mean difference %.3f / 255; v1.41.1's 1x cache stretched up: 6.65)", reported, d))
    sheet([("drawn at 2x", zoomed(direct, 300, 560)), ("through a context that reports 1x, shown at 2x (the real bar)", zoomed(shown, 300, 560))], zoom: 4, path("1x-host"))

    let frames: [MountainFrame] = [momentFrame(1.5, 988), momentFrame(5.4, 988), momentFrame(8.6, 988), momentFrame(10.5, 988, start: winterDay),
                                   momentFrame(14.6, 988, start: winterNight), momentFrame(2, 988, start: lateNight)]
    let (_, g) = newSheet(988 * 2, 60)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    g.cgContext.scaleBy(x: 2, y: 2); g.cgContext.translateBy(x: 0, y: 30); g.cgContext.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: g.cgContext, flipped: true)
    var worstMs = 0.0, sum = 0.0
    for f in frames {
        let n = 30, t0 = CFAbsoluteTimeGetCurrent()
        for _ in 0..<n { MountainArt.draw(f, in: NSRect(x: 0, y: 0, width: 988, height: 30)) }
        let ms = (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1000
        worstMs = max(worstMs, ms); sum += ms
    }
    NSGraphicsContext.restoreGraphicsState()
    bitmapMs = sum / Double(frames.count)
    print(String(format: "  bitmap 2x: %.2f ms a frame on average, %.2f ms at the busiest -> %.1f%% of a core at 60 fps", bitmapMs, worstMs, bitmapMs * 6))
    for (name, make) in [("moment at 5.4 s", { () -> NSView in playedScene(988, at: 5.4) }),
                         ("moment at 14.6 s, winter night", { playedScene(988, at: 14.6, start: winterNight) }),
                         ("game, driving", { let r = Rig(); r.view.paused = false; r.run(2); rigsKept.append(r); return r.view })] {
        let v = make()
        let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 988, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
        root.wantsLayer = true
        win.contentView = root
        v.frame = root.bounds
        root.addSubview(v)
        win.orderFrontRegardless()
        v.needsDisplay = true; v.displayIfNeeded(); CATransaction.flush()
        var times: [Double] = []
        for _ in 0..<40 {
            v.needsDisplay = true
            let t0 = CACurrentMediaTime()
            v.displayIfNeeded(); CATransaction.flush()
            times.append((CACurrentMediaTime() - t0) * 1000)
        }
        times.sort()
        print(String(format: "  layer-backed window, %@: median %.2f ms, worst %.2f ms (window at %.0fx)", name as NSString, times[20], times.last!, win.backingScaleFactor))
        layerMs = max(layerMs, times[20]); layerWorst = max(layerWorst, times.last!)
        v.removeFromSuperview()
        win.orderOut(nil)
    }
    check("a frame through a layer-backed window costs under 5 ms (so nothing needs caching)", layerMs < 5, String(format: "(worst median %.2f ms)", layerMs))
}

// ============================================================ 8. stills and GIFs
print("\n8. stills and GIFs")
do {
    var rows: [(String, NSBitmapImageRep)] = []
    let beats: [(Double, String)] = [(0.9, "the corniche: Raouché, the fisherman, the palms, \"Tal3in 3al jabal!\""), (1.9, "Baba honks at the ka'ak seller: \"Ka3ik!\""),
                                     (3.3, "the coast road, the Faraya sign"), (4.2, "Mama turns round: the sandwiches go back"),
                                     (5.35, "Ahmad tosses one to Yasso"), (7.2, "everyone eating; the villages"), (8.6, "waving at the shepherd: \"Ahla w sahla!\""),
                                     (10.0, "the mountains: they cheer"), (11.6, "the cedars"), (12.9, "the house: everyone out"), (15.0, "\"Wsolna!\"")]
    for (t, name) in beats { rows.append((String(format: "%.1f s  %@", t, name), still(momentFrame(t, 988)))) }
    sheet(rows, zoom: 1, path("moment-988"))
    rows = []
    for (t, name) in beats { rows.append((String(format: "%.1f s  %@  (572 pt)", t, name), still(momentFrame(t, 572)))) }
    sheet(rows, zoom: 1, path("moment-572"))
    rows = []
    for (name, d) in [("winter noon", winterDay), ("spring sunset", springEve), ("summer morning", summerDay), ("winter night", winterNight)] {
        for t in [1.5, 6.0, 9.5, 11.4, 15.0] { rows.append(("\(name), \(t) s", still(momentFrame(t, 988, start: d)))) }
    }
    sheet(rows, zoom: 1, path("seasons"))
    let z: [(String, MountainFrame, CGFloat, CGFloat)] = [
        ("the car: Baba drives, Mama turned round, a sandwich going back (4.2 s)", momentFrame(4.2, 988), 280, 520),
        ("Ahmad's toss in the air (5.4 s)", momentFrame(5.4, 988), 280, 520),
        ("Yasso's curls, Ahmad's arm out of the window (2.5 s, summer)", momentFrame(2.5, 988, start: summerDay), 280, 520),
        ("the corniche at dusk: Raouché, the fisherman", momentFrame(0.9, 988), 0, 260),
        ("the ka'ak seller and Beirut's skyline", momentFrame(1.9, 988), 460, 720),
        ("the coast road: the Faraya sign, oleanders, umbrella pines, Harissa", momentFrame(3.0, 988, start: summerDay), 440, 700),
        ("a village and the shepherd's flock", momentFrame(8.6, 988), 300, 560),
        ("winter: the ski slopes, the chairlift, a snowman, the skis on the roof", momentFrame(9.6, 988, start: winterDay), 230, 490),
        ("the cedars and the house, winter", momentFrame(12.0, 988, start: winterDay), 470, 730),
        ("out in front of the house", momentFrame(15, 988), 380, 640),
        ("winter night: the house lit, everyone out", momentFrame(15, 988, start: winterNight), 380, 640),
        ("night on the corniche: lamps, the city lit, headlights", momentFrame(1.9, 988, start: lateNight), 280, 540),
    ]
    sheet(z.map { ($0.0, zoomed(still($0.1), $0.2, $0.3)) }, zoom: 3, path("closeups"))

    var game: [(String, NSBitmapImageRep)] = []
    for w in [988.0, 572.0] as [CGFloat] {
        let r = Rig(width: w, date: beirut(2026, 10, 24, 16, 30)); rigsKept.append(r)
        r.view.paused = false
        r.run(2)
        game.append(("game \(Int(w)) pt: driving (Saturday 16:30)", pixels(r.view)))
        r.view.release(atX: r.frame.carX); r.run(0.25)
        game.append(("tap the car: bip bip!", pixels(r.view)))
        r.run(1)
        r.view.release(atX: r.scenery())
        r.run(2.0); game.append(("tap the scenery: a photo stop, everyone out", pixels(r.view)))
        r.run(1.4); game.append(("3, 2, 1", pixels(r.view)))
        while r.view.drive.t - r.view.drive.photoAt < MountainDrive.flashAt + 0.06 { r.clock += 1.0 / 60; r.view.tick() }
        game.append(("the flash", pixels(r.view)))
        r.run(0.6); game.append(("\"Jebneh!\": the polaroid", pixels(r.view)))
        r.run(MountainDrive.photoLength)
        let id = AnyHashable(NSString(string: "g"))
        r.view.touchDown([(x: w - 100, id: id)])
        var x = w - 100
        for _ in 0..<10 { r.clock += 1.0 / 60; r.view.tick(); x -= 24; r.view.touchMoved([(x: x, id: id)]) }
        game.append(("drag the road: whee!", pixels(r.view)))
        r.view.touchUp([(x: x, id: id)], cancelled: false)
        r.run(MountainDrive.quietUntilParking + 3)
        game.append(("two quiet minutes: parked", pixels(r.view)))
    }
    sheet(game, zoom: 1, path("game"))

    var gif: [CGImage] = []
    var t = 0.0
    while t <= 16 { gif.append(still(momentFrame(t, 988)).cgImage!); t += 1.0 / 20 }
    writeGIF(gif, path("moment", "gif"), fps: 20)
    var wgif: [CGImage] = []
    t = 6
    while t <= 16 { wgif.append(still(momentFrame(t, 572, start: winterDay)).cgImage!); t += 1.0 / 20 }
    writeGIF(wgif, path("moment-winter-572", "gif"), fps: 20)
    let r = Rig(date: beirut(2026, 10, 24, 16, 30)); rigsKept.append(r)
    r.view.paused = false
    var ggif: [CGImage] = []
    func film(_ seconds: Double) { for i in 0..<Int(seconds * 60) { r.clock += 1.0 / 60; r.view.tick(); if i % 3 == 0 { ggif.append(pixels(r.view).cgImage!) } } }
    film(1.5)
    r.view.release(atX: r.frame.carX); film(1.2)
    let id = AnyHashable(NSString(string: "gg"))
    r.view.touchDown([(x: 800, id: id)])
    var x: CGFloat = 800
    for i in 0..<24 { r.clock += 1.0 / 60; r.view.tick(); x -= 20; r.view.touchMoved([(x: x, id: id)]); if i % 3 == 0 { ggif.append(pixels(r.view).cgImage!) } }
    r.view.touchUp([(x: x, id: id)], cancelled: false)
    film(2.5)
    r.view.release(atX: r.scenery())
    film(MountainDrive.photoLength + 1)
    writeGIF(ggif, path("game", "gif"), fps: 20)
    print("  GIFs: the moment (\(gif.count) frames), winter at 572 pt (\(wgif.count)), the game: a honk, a drag, a photo stop (\(ggif.count))")
}

print(String(format: "\nCOST at 60 fps while it moves: bitmap 2x %.2f ms a frame (%.1f%% of a core), layer-backed %.2f ms median, %.2f ms worst; nothing at all when paused, parked or done",
             bitmapMs, bitmapMs * 6, layerMs, layerWorst))
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote files next to \(outPath)")
