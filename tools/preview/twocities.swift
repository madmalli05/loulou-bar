import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// Two Cities (src/TwoCities.swift), proved offscreen: built exactly as the app builds it (TwoCitiesView()) and wired; its
// clock only while it is shown and not paused; the ‹ and the city taps; the weather (a fake network: this harness never
// touches the real one) cached 30 min, failures silent; the facts (distance, hours apart across the DST weeks, sunrise and
// sunset); both hosts; the cached layers at 2x or more even through a context that reports 1x (v1.41.1's pixelated bar);
// a frame's cost at 60 fps (bitmap and a layer-backed window); stills at real size; a GIF.
//   bash tools/preview.sh twocities <out.png>

// FIRST: the shared fetcher may never reach the network from here
var sharedRequests: [URL] = []
WeatherFetcher.shared.load = { url, done in sharedRequests.append(url); done(nil) }
WeatherFetcher.shared.log = { _ in }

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
    var total = 0.0; let n = a.bytesPerRow * a.pixelsHigh
    for k in 0..<n { total += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
    return total / Double(n)
}
/// The real bar's situation: a context whose CTM says 1x, shown on a 2x display. A PDF page is exactly that: it reports
/// 1x while it records, and is rasterized later at whatever scale it is shown. Draws `body` (top-down, w x h points) into
/// one, then rasterizes the page at 2x. (PDF's own limits: a radial gradient with alpha drawn straight into it comes back
/// opaque, the night's headlights and lamp glows, so the checks below use daytime frames.)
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
func cal(_ id: String) -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: id)!; return c }
func beirutTime(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
    cal("Asia/Beirut").date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
}

/// A fake open-meteo: answers from a table, counts requests, can be made to fail.
final class FakeNet {
    var requests: [URL] = []
    var failing = false
    var answers: [String: (Double, Int)] = ["33.89": (24.4, 1), "45.5": (7.6, 61)]
    func install(_ f: WeatherFetcher) {
        f.load = { [unowned self] url, done in
            self.requests.append(url)
            if self.failing { done(nil); return }
            let key = self.answers.keys.first { url.absoluteString.contains("latitude=\($0)") }
            guard let k = key, let a = self.answers[k] else { done(nil); return }
            done("{\"latitude\":1,\"current\":{\"time\":\"2026-10-22T21:30\",\"temperature_2m\":\(a.0),\"weather_code\":\(a.1)}}".data(using: .utf8))
        }
    }
}

/// A TwoCitiesView built the app's way, on a simulated clock and date, with a fake network.
final class Rig {
    var clock: CFTimeInterval = 1000
    var date: Date
    let view = TwoCitiesView()
    let net = FakeNet()
    let fetcher = WeatherFetcher()
    var logs: [String] = []
    var exits = 0, touches = 0, haptics: [Bool] = []
    var shown = false
    init(width: CGFloat = 988, date: Date) {
        self.date = date
        view.frame = NSRect(x: 0, y: 0, width: width, height: H)
        net.install(fetcher)
        fetcher.now = { [unowned self] in self.date }
        fetcher.log = { [unowned self] s in self.logs.append(s) }
        view.weather = fetcher
        view.now = { [unowned self] in self.clock }
        view.date = { [unowned self] in self.date }
        view.log = { [unowned self] s in self.logs.append(s) }
        view.onScreen = { [unowned self] in self.shown }
        view.onExit = { [unowned self] in self.exits += 1 }
        view.onTouch = { [unowned self] in self.touches += 1 }
        view.onHaptic = { [unowned self] f in self.haptics.append(f) }
    }
    func show() { shown = true; view.sync() }
    func hide() { shown = false; view.sync() }
    func run(_ seconds: Double, fps: Double = TwoCitiesView.fps) {
        let end = clock + seconds
        var ticks = 0
        while clock < end - 1e-9 {      // (the clock is ~1000 s: without the slack, rounding adds a second tick to a 1-frame run)
            ticks += 1
            clock += 1 / fps
            date = date.addingTimeInterval(1 / fps)
            if view.isTicking { view.tick() }
        }
        lastRunTicks = ticks
    }
    /// How many frames the last run() simulated.
    var lastRunTicks = 0
}

func pixels(_ v: TwoCitiesView, flipped: Bool = true, scale: CGFloat = 2) -> NSBitmapImageRep {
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

// Beirut 21:40 (night), Montreal 14:40 (day)
let evening = beirutTime(2026, 10, 22, 21, 40)

// ============================================================ 1. built the way the app builds it
print("wiring (built with TwoCitiesView(), exactly as the app does):")
do {
    let v = TwoCitiesView()
    v.weather = WeatherFetcher()          // never the shared one here
    let problem = gameWiringProblem(v)
    check("TwoCitiesView() can take her taps", problem == nil, problem ?? "")
    check("the bar's size before the host sizes it", v.bounds.size == NSSize(width: 988, height: 30))
    check("top-down", v.isFlipped)
    check("not in a window: not open, no timer", !v.isOpen && !v.isTicking)
    let g: BarGameView = v
    check("it is a BarGameView", g.framesDrawn == 0 && !g.paused)
}

// ============================================================ 2. the clock: only while shown and not paused
print("\nthe clock (60 fps only while shown; nothing while paused or off screen):")
do {
    let r = Rig(date: evening)
    check("made, not shown yet: no timer, no request", !r.view.isTicking && r.net.requests.isEmpty)
    r.show()
    check("shown: open, 60 fps (a 1/60 s clock), logged", r.view.isOpen && r.view.isTicking && r.logs.contains("twocities: open at 988 pt")
          && TwoCitiesView.fps == 60 && abs((r.view.tickInterval ?? 0) - 1.0 / 60) < 1e-9,
          String(format: "(every %.4f s)", r.view.tickInterval ?? -1))
    check("shown: the weather is asked for, both cities", r.net.requests.count == 2, "(\(r.net.requests.count))")
    r.run(5)
    r.view.paused = true
    check("paused: no timer at all, logged closed", !r.view.isTicking && !r.view.isOpen && r.logs.last?.hasPrefix("twocities: closed") == true)
    let t = r.view.shown.t
    r.view.tick()
    check("a stray tick while paused moves nothing", r.view.shown.t == t)
    r.view.paused = false
    check("unpaused: open again", r.view.isTicking && r.view.isOpen)
    check("...without asking for the weather again (cached 30 min)", r.net.requests.count == 2)
    r.hide()
    check("off screen (out of its window): no timer", !r.view.isTicking && !r.view.isOpen)
    let opens = r.logs.filter { $0.hasPrefix("twocities: open") }.count, closes = r.logs.filter { $0.hasPrefix("twocities: closed") }.count
    check("every open logged once, every close once", opens == 2 && closes == 2, "(\(opens) opens, \(closes) closes)")
}

// ============================================================ 3. taps
print("\ntaps:")
do {
    let r = Rig(date: evening); r.show()
    r.view.tap(atX: 300)
    check("a tap on Beirut shows its sunrise and sunset", r.view.details == [true, false] && r.haptics == [false] && r.touches == 1)
    r.view.tap(atX: 800)
    check("a tap on Montreal shows its own", r.view.details == [true, true])
    r.view.tap(atX: 300)
    check("a second tap on Beirut puts it back", r.view.details == [false, true])
    r.view.tap(atX: nil)
    check("a tap without a position: counted as a touch, changes nothing", r.view.details == [false, true] && r.touches == 4)
    r.view.tap(atX: 12)
    check("‹ (first 28 pt): onExit once, the clock stopped", r.exits == 1 && !r.view.isTicking && r.touches == 5)
    for w in [988, 572, 1004] as [CGFloat] {
        let L = TwoCitiesArt.Layout(width: w)
        let bc = L.beirutCity, mc = L.montrealCity, P = L.montreal
        let route = L.route.to.x - L.route.from.x
        let ok = L.city(at: 27.5) == nil && L.city(at: 28.5) == 0 && L.city(at: w - 1) == 1 && L.city(at: L.mid + 1) == 1
            && L.blocks[0].maxX < bc.lowerBound && bc.upperBound < L.coast && L.coast < L.bridgeStart && L.bridgeStart < L.shore
            && mc.upperBound < L.blocks[1].minX && bc.upperBound - bc.lowerBound > 60 && mc.upperBound - mc.lowerBound > 80
            && route > 35 && P.downtown.upperBound - P.downtown.lowerBound > 20 && P.wheel < P.downtown.lowerBound
            && L.beirut.rocks + 20 < L.route.from.x
        check("layout at \(Int(w)) pt: ‹, Beirut's words, its city, the open water, Montreal's city, its words; nothing overlaps", ok,
              String(format: "(Beirut's city %.0f pt, Montreal's %.0f pt, downtown %.0f pt, the plane's route %.0f pt%@)",
                     bc.upperBound - bc.lowerBound, mc.upperBound - mc.lowerBound, P.downtown.upperBound - P.downtown.lowerBound, route,
                     P.habitat == nil ? "; narrow: no Habitat 67, clock tower, Notre-Dame" : ""))
    }
}

// ============================================================ 4. the weather
print("\nthe weather (a fake network):")
do {
    let r = Rig(date: evening); r.show()
    check("both readings arrive and are kept", r.fetcher.reading(WeatherFetcher.beirut)?.celsius == 24.4 && r.fetcher.reading(WeatherFetcher.montreal)?.code == 61)
    check("the URL is open-meteo's, no key", r.net.requests.first?.absoluteString.hasPrefix("https://api.open-meteo.com/v1/forecast?latitude=33.89&longitude=35.5&current=temperature_2m,weather_code&timezone=auto") == true,
          r.net.requests.first?.absoluteString ?? "")
    r.run(29 * 60, fps: 1)
    check("open for 29 min: no new request", r.net.requests.count == 2, "(\(r.net.requests.count))")
    r.run(2 * 60, fps: 1)
    check("after 30 min, while shown: asked again, once per city", r.net.requests.count == 4, "(\(r.net.requests.count))")
    r.view.paused = true
    r.date = r.date.addingTimeInterval(3600)
    r.run(60, fps: 1)
    check("paused for an hour: no request at all", r.net.requests.count == 4)
    r.net.failing = true
    r.view.paused = false
    check("shown again, stale: asked; it fails", r.net.requests.count == 6)
    check("a failure keeps the last reading while it is younger than 3 h", r.fetcher.reading(WeatherFetcher.beirut) != nil)
    r.run(4 * 60, fps: 1)
    check("a failed city is not asked again within 5 min", r.net.requests.count == 6)
    r.run(2 * 60, fps: 1)
    check("...and is after", r.net.requests.count == 8)
    r.date = r.date.addingTimeInterval(3 * 3600)
    check("older than 3 h: no temperature shown (never an error)", r.fetcher.reading(WeatherFetcher.beirut) == nil && r.view.shown.weather == [nil, nil])
    _ = pixels(r.view)
    check("garbage, an empty body, an absurd value: no reading", WeatherFetcher.parse("nope".data(using: .utf8), at: evening) == nil
          && WeatherFetcher.parse(nil, at: evening) == nil
          && WeatherFetcher.parse("{\"current\":{\"temperature_2m\":900,\"weather_code\":1}}".data(using: .utf8), at: evening) == nil)
    check("glyphs by code, day and night", WeatherFetcher.glyph(0, day: true) == "☀️" && WeatherFetcher.glyph(0, day: false) == "🌙" && WeatherFetcher.glyph(63, day: true) == "🌧️")
    check("the log says which city, never more", r.logs.contains("weather: beirut updated") && r.logs.contains("weather: montreal unavailable"))
}

// ============================================================ 5. the facts
print("\nthe facts:")
do {
    check("great-circle distance Beirut-Montreal", abs(TwoCities.distanceKm - 8675) < 15, String(format: "(%.0f km -> \"%@\")", TwoCities.distanceKm, TwoCities.distanceLabel))
    let oct = TwoCities.hoursApart(at: beirutTime(2026, 10, 22, 12, 0))
    let gap = TwoCities.hoursApart(at: beirutTime(2026, 10, 28, 12, 0))
    let jan = TwoCities.hoursApart(at: beirutTime(2027, 1, 15, 12, 0))
    check("hours apart from the real zones: 7 now, 7 in January", oct == 7 && jan == 7, "(\(oct), \(jan))")
    print("  between Lebanon's change (late October) and Canada's (early November): \(TwoCities.apartLabel(at: beirutTime(2026, 10, 28, 12, 0))) (\(gap))")
    let b = CityLight.of(TwoCitiesArt.beirut, at: evening), m = CityLight.of(TwoCitiesArt.montreal, at: evening)
    print("  22 Oct 2026: Beirut sunrise \(TwoCities.hhmm(b.rise)) sunset \(TwoCities.hhmm(b.set)); Montreal sunrise \(TwoCities.hhmm(m.rise)) sunset \(TwoCities.hhmm(m.set))")
    check("sunrise and sunset look right for late October", b.rise > 6 * 60 && b.rise < 7.5 * 60 && b.set > 17 * 60 && b.set < 18.5 * 60
          && m.rise > 7 * 60 && m.rise < 8 * 60 && m.set > 17.5 * 60 && m.set < 18.5 * 60)
    check("21:40 in Beirut is night, 14:40 in Montreal is day", !b.isDay && m.isDay)
    let late = beirutTime(2026, 10, 23, 6, 30)       // Montreal 23:30 the day before
    check("the dates differ when they do", TwoCities.day(late, in: TwoCitiesArt.beirut.zone) != TwoCities.day(late, in: TwoCitiesArt.montreal.zone),
          "(\(TwoCities.day(late, in: TwoCitiesArt.beirut.zone)) / \(TwoCities.day(late, in: TwoCitiesArt.montreal.zone)))")
}

// ============================================================ 6. both hosts, and the cost
print("\nhosts, resolution and cost:")
var bitmapMs = 0.0, layerMs = 0.0
var rigs: [Rig] = []          // a view calls back into its rig: keep them alive
func shot(_ date: Date, width: CGFloat = 988, t: Double = 3, details: [Bool] = [false, false], weather: Bool = true,
          codes: (Int, Int)? = nil) -> TwoCitiesView {
    let r = Rig(width: width, date: date)
    rigs.append(r)
    if !weather { r.net.failing = true }
    if let c = codes { r.net.answers = ["33.89": (c.0 == 63 ? 17.2 : 15.8, c.0), "45.5": (c.1 == 73 ? -4.6 : 6.1, c.1)] }
    r.show()
    r.run(t)
    for (i, d) in details.enumerated() where d { r.view.tap(atX: i == 0 ? 200 : width - 200) }
    return r.view
}
do {
    var worst = 0.0, apart = 999.0
    for v in [shot(evening), shot(beirutTime(2026, 10, 23, 8, 10), t: 7, details: [true, false]), shot(beirutTime(2026, 10, 22, 17, 2), width: 572)] {
        let a = pixels(v, flipped: false), b = pixels(v, flipped: true)
        worst = max(worst, meanDiff(a, b))
        let (fl, fg) = newSheet(b.pixelsWide, b.pixelsHigh)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
        fg.cgContext.translateBy(x: 0, y: CGFloat(b.pixelsHigh)); fg.cgContext.scaleBy(x: 1, y: -1)
        fg.cgContext.draw(b.cgImage!, in: CGRect(x: 0, y: 0, width: b.pixelsWide, height: b.pixelsHigh))
        NSGraphicsContext.restoreGraphicsState()
        apart = min(apart, meanDiff(b, fl))
    }
    check("the same picture on a bottom-up and a top-down host", worst < 0.5,
          String(format: "(worst mean difference %.4f / 255; upside down would be %.1f)", worst, apart))

    // the cached layers give the same picture as drawing everything, and are redrawn only when they must be
    for (name, v) in [("night/day", shot(evening)), ("details, 572 pt", shot(beirutTime(2026, 10, 23, 8, 10), width: 572, t: 7, details: [true, true]))] {
        let a = pixels(v)
        v.cachesLayers = false
        let b = pixels(v)
        v.cachesLayers = true
        check("cached layers = the full drawing (\(name))", meanDiff(a, b) < 0.6, String(format: "(mean difference %.3f / 255)", meanDiff(a, b)))
    }
    do {
        let r = Rig(date: beirutTime(2026, 10, 22, 21, 40)); rigs.append(r); r.show()
        let before = r.view.layerRedraws
        var frames = 0
        for _ in 0..<Int(2 * TwoCitiesView.fps) { r.run(1 / TwoCitiesView.fps); frames += r.lastRunTicks; _ = pixels(r.view) }   // 2 s at 60 fps
        let within = r.view.layerRedraws - before
        r.view.tap(atX: 300); _ = pixels(r.view)
        let afterTap = r.view.layerRedraws - before
        r.run(61, fps: 1); _ = pixels(r.view)
        let afterMinute = r.view.layerRedraws - before
        check("the still layer: drawn once for 2 s of frames (120 at 60 fps), again after a tap, again when the minute turns",
              frames == 120 && within == 1 && afterTap == 2 && afterMinute == 3, "(\(frames) frames; \(within), \(afterTap), \(afterMinute))")
    }

    // FULL RESOLUTION: the cache is made at 2x or more whatever the context reports. v1.41.1 took its scale from the
    // context alone; the real bar's says 1x, so its layers were cached at 1x and stretched: pixelated text and skylines.
    do {
        let v = shot(evening)
        _ = pixels(v, scale: 1)                                         // a bitmap context whose CTM says 1x
        let sizes = v.cachedPixelSizes, k = v.cachedScale ?? 0
        check("through a context that reports 1x, every cached layer is >= 2x its point size",
              sizes.count == 3 && k >= 2 && sizes.allSatisfy { $0.width >= 2 * v.bounds.width && $0.height >= 2 * H },
              "(scale \(k); " + sizes.map { "\(Int($0.width)) x \(Int($0.height)) px" }.joined(separator: ", ") + " for \(Int(v.bounds.width)) x \(Int(H)) pt)")
        let day = shot(beirutTime(2026, 10, 22, 15, 10), t: 4)          // day in both (see viaOneXRecording)
        let (shown, reported) = viaOneXRecording(width: day.bounds.width, height: H) {
            NSColor.black.setFill(); NSRect(x: 0, y: 0, width: day.bounds.width, height: H).fill()
            day.draw(day.bounds)
        }
        let direct = pixels(day)
        let d = meanDiff(shown, direct)
        check("the real bar's case (a context that says 1x, shown at 2x): the same sharp picture as drawing at 2x",
              reported == 1 && (day.cachedScale ?? 0) >= 2 && d < 0.5,
              String(format: "(context reports %.0fx, cached at %.0fx; mean difference %.3f / 255; v1.41.1's 1x cache: 6.65, pixelated)", reported, day.cachedScale ?? 0, d))
        // a close-up for the eye: Beirut's end drawn at 2x, then the same frame through the 1x context, 4x nearest-neighbour
        let cw: CGFloat = 330, zoom: CGFloat = 4
        let (close, cg) = newSheet(Int(cw * 2 * zoom) + 40, Int(H * 2 * zoom) * 2 + 100)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = cg
        NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: close.pixelsWide, height: close.pixelsHigh).fill()
        cg.cgContext.interpolationQuality = .none
        for (row, (name, rep)) in [("drawn at 2x", direct), ("through a context that reports 1x, shown at 2x (the real bar)", shown)].enumerated() {
            let y0 = CGFloat(close.pixelsHigh) - CGFloat(row + 1) * (H * 2 * zoom + 50)
            label(name, 20, y0 + H * 2 * zoom + 8, size: 18)
            cg.cgContext.draw(rep.cgImage!.cropping(to: CGRect(x: 0, y: 0, width: cw * 2, height: H * 2))!,
                              in: CGRect(x: 20, y: y0, width: cw * 2 * zoom, height: H * 2 * zoom))
        }
        NSGraphicsContext.restoreGraphicsState()
        save(close, path("1x-host"))
        let s2 = shot(evening)
        _ = pixels(s2)
        check("drawn at 2x: cached at 2x (one image pixel per bar pixel, nothing stretched)", s2.cachedScale == 2
              && s2.cachedPixelSizes.allSatisfy { $0.width == 2 * s2.bounds.width })
        let s3 = shot(evening)
        _ = pixels(s3, scale: 3)
        check("drawn at 3x: cached at 3x (never below the context's own scale)", s3.cachedScale == 3)
    }

    let v = shot(evening)
    let (_, g) = newSheet(988 * 2, 60)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    let n = 150, t0 = CFAbsoluteTimeGetCurrent()
    for _ in 0..<n { drawTopDown(g, origin: .zero, scale: 2, height: H) { v.draw(v.bounds) } }
    NSGraphicsContext.restoreGraphicsState()
    let ms = (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1000
    print(String(format: "  bitmap: %.2f ms a frame at 2x -> %.1f%% of a core at %.0f fps, only while it is shown", ms, ms * TwoCitiesView.fps / 10, TwoCitiesView.fps))
    bitmapMs = ms

    let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 988, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    root.wantsLayer = true
    win.contentView = root
    let wv = TwoCitiesView()
    let wr = WeatherFetcher(), wnet = FakeNet(); wnet.install(wr); wv.weather = wr; wv.log = { _ in }
    wv.frame = root.bounds
    root.addSubview(wv)
    win.orderFrontRegardless()
    check("in a real window (and not paused) it opens by itself", wv.isOpen && wv.isTicking)
    wv.needsDisplay = true; wv.displayIfNeeded(); CATransaction.flush()
    check("in a real window: cached at 2x or more (the window's backing scale is \(win.backingScaleFactor)x)",
          (wv.cachedScale ?? 0) >= max(2, win.backingScaleFactor), "(cached at \(wv.cachedScale ?? 0)x)")
    var times: [Double] = []
    for _ in 0..<40 {
        wv.needsDisplay = true
        let t0 = CACurrentMediaTime()
        wv.displayIfNeeded(); CATransaction.flush()
        times.append((CACurrentMediaTime() - t0) * 1000)
    }
    times.sort()
    print(String(format: "  layer-backed window: median %.2f ms, worst %.2f ms -> %.1f%% of a core at %.0f fps", times[20], times.last!, times[20] * TwoCitiesView.fps / 10, TwoCitiesView.fps))
    layerMs = times[20]
    check("a frame (layer-backed) under 4 ms", times[20] < 4)
    wv.removeFromSuperview()
    check("taken out of its window: closed, no timer", !wv.isOpen && !wv.isTicking && wnet.requests.count == 2)
    win.orderOut(nil)
}

// ============================================================ 7. stills at real size (2x pixels, magnified, nearest-neighbour)
func sheet(_ shots: [(String, TwoCitiesView)], width W: CGFloat, mag: CGFloat, to file: String) {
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
do {
    for w in [988, 572] as [CGFloat] {
        sheet([
            ("DAY in both: Beirut 15:10, Montreal 08:10 (October)", shot(beirutTime(2026, 10, 22, 15, 10), width: w, t: 4)),
            ("DUSK in Beirut 18:05 (windows coming on one by one), Montreal 11:05", shot(beirutTime(2026, 10, 22, 18, 5), width: w, t: 6)),
            ("NIGHT in Beirut 21:40, day in Montreal 14:40 (rain there), weather in", shot(evening, width: w)),
            ("NIGHT in Montreal 22:30 (Beirut 05:30 Fri: the dates differ), sunrise/sunset lines shown", shot(beirutTime(2026, 10, 23, 5, 30), width: w, t: 8, details: [true, true])),
            ("late night: Beirut 01:40, Montreal 18:40 (dusk there)", shot(beirutTime(2026, 10, 23, 1, 40), width: w, t: 7)),
            ("WINTER: snow on Mount Lebanon, snowing in Montreal (07:00), bare maples, tuques", shot(beirutTime(2027, 1, 14, 14, 0), width: w, t: 5, codes: (2, 73))),
            ("RAIN in Beirut at night (22:15), clear in Montreal", shot(beirutTime(2026, 11, 12, 22, 15), width: w, t: 3, codes: (63, 0))),
            ("no weather (a failed fetch: simply none)", shot(beirutTime(2026, 10, 22, 17, 52), width: w, t: 2, weather: false)),
        ], width: w, mag: w > 900 ? 2 : 3, to: path("stills-\(Int(w))"))
    }
    // close up: each half at real 2x pixels magnified 5x
    let v = shot(evening)
    let full = pixels(v)
    let zoom: CGFloat = 4, hw: CGFloat = 494
    let (close, cg) = newSheet(Int(hw * 2 * zoom) + 40, Int(H * 2 * zoom) * 2 + 60)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = cg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: close.pixelsWide, height: close.pixelsHigh).fill()
    cg.cgContext.interpolationQuality = .none
    cg.cgContext.draw(full.cgImage!.cropping(to: CGRect(x: 0, y: 0, width: hw * 2, height: 60))!, in: CGRect(x: 20, y: H * 2 * zoom + 40, width: hw * 2 * zoom, height: H * 2 * zoom))
    cg.cgContext.draw(full.cgImage!.cropping(to: CGRect(x: hw * 2, y: 0, width: hw * 2, height: 60))!, in: CGRect(x: 20, y: 20, width: hw * 2 * zoom, height: H * 2 * zoom))
    NSGraphicsContext.restoreGraphicsState()
    save(close, path("close"))
}

// ============================================================ 8. GIF: a full crossing there and back (real 2x pixels)
// The view runs at 60 fps; a GIF cannot (its delays are in 1/100 s and viewers slow anything under 2/100 s to 1/10 s), so
// it samples the same time-based picture at 25 fps (4/100 s a frame).
do {
    let gifFPS = 25.0
    let r = Rig(date: evening); r.show()
    var frames: [CGImage] = []
    for k in 0..<Int(2 * TwoCitiesArt.crossing * gifFPS) {
        if k == Int(3.3 * gifFPS) { r.view.tap(atX: 200) }
        if k == Int(8.3 * gifFPS) { r.view.tap(atX: 200) }
        r.run(1 / gifFPS)
        frames.append(pixels(r.view).cgImage!)
    }
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path("scene", "gif")) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / gifFPS]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
    print("\nGIF: \(frames.count) frames at 25 fps (one crossing there and back, a tap on Beirut at 3.3 s and again at 8.3 s)")
}

check("the real network was never touched", sharedRequests.isEmpty, "(\(sharedRequests.count) requests to the shared fetcher)")
print(String(format: "\nCOST at %.0f fps while animating: bitmap 2x %.2f ms a frame (%.1f%% of a core), layer-backed %.2f ms (%.1f%% of a core)",
             TwoCitiesView.fps, bitmapMs, bitmapMs * TwoCitiesView.fps / 10, layerMs, layerMs * TwoCitiesView.fps / 10))
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote files next to \(outPath)")
if failures > 0 { exit(1) }
