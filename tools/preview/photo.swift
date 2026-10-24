import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// THE FAMILY PHOTO (src/FamilyPhoto.swift), proved offscreen: the view built exactly as the app builds it
// (FamilyPhotoView(), wired); 3,000 photo plans (every theme comes up, all five in every photo, inside the picture,
// nobody's head cut off, eyes open in the flash except Baba's when he blinks); the album saved in UserDefaults
// "family.photos" (seed + date, the last 20) and never the same photo twice; the whole timeline on a simulated clock
// (the family gathers, settles and STOPS: no timer; 3-2-1 with a light haptic each, the firm one at the flash, the
// photo saved at the shutter and on the line 4.1 s later, then still again); paging, holding a photo up, the drag along
// the line and its de-duped release; pause in the middle of anything; both hosts; caches at >= 2x even through a 1x
// context; the frame cost at 60 fps (2x bitmap and a layer-backed window); stills of every state at 988 and 572 pt,
// a sheet of every theme, and a GIF.
//   bash tools/preview.sh photo /path/out.png

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}
func f2(_ x: Double) -> String { String(format: "%.2f", x) }
func newSheet(_ w: Int, _ h: Int) -> (NSBitmapImageRep, NSGraphicsContext) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return (r, NSGraphicsContext(bitmapImageRep: r)!)
}
func savePNG(_ rep: NSBitmapImageRep, _ path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
func label(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 13) {
    (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .medium),
                                                                   .foregroundColor: NSColor(white: 0.85, alpha: 1)])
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
func meanDiff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
    var total = 0.0; let n = a.bytesPerRow * a.pixelsHigh
    for k in 0..<n { total += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
    return total / Double(n)
}
func upsideDown(_ a: NSBitmapImageRep) -> NSBitmapImageRep {
    let (fl, fg) = newSheet(a.pixelsWide, a.pixelsHigh)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
    fg.cgContext.translateBy(x: 0, y: CGFloat(a.pixelsHigh)); fg.cgContext.scaleBy(x: 1, y: -1)
    fg.cgContext.draw(a.cgImage!, in: CGRect(x: 0, y: 0, width: a.pixelsWide, height: a.pixelsHigh))
    NSGraphicsContext.restoreGraphicsState()
    return fl
}
func writeGIF(_ frames: [CGImage], _ path: String, fps: Double) {
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / fps]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
}
/// A bitmap magnified by an integer, nearest-neighbour, onto a sheet at (x, y) bottom-left.
func blit(_ rep: NSBitmapImageRep, into g: NSGraphicsContext, x: CGFloat, y: CGFloat, zoom: CGFloat, crop: CGRect? = nil) {
    var img = rep.cgImage!
    if let c = crop, let cut = img.cropping(to: c) { img = cut }
    g.cgContext.saveGState()
    g.cgContext.interpolationQuality = .none
    g.cgContext.draw(img, in: CGRect(x: x, y: y, width: CGFloat(img.width) * zoom, height: CGFloat(img.height) * zoom))
    g.cgContext.restoreGState()
}

let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }

/// A FamilyPhotoView built exactly as the app builds it, on a virtual clock, with an album store of its own.
final class Rig {
    var clock: Double = 1000
    /// Thu 23 Oct 2026, 21:00 in Beirut when the clock reads 1000.
    let wall = Date(timeIntervalSince1970: 1_792_778_400)
    let view: FamilyPhotoView
    let suite: String
    let defaults: UserDefaults
    var logs: [String] = []
    var exits = 0, touches = 0
    var haptics: [(t: Double, firm: Bool)] = []
    var rng: PhotoRandom
    init(width: CGFloat = 988, seed: Int = 1, photos: [FamilyPhoto] = []) {
        view = FamilyPhotoView()
        suite = "loulou.preview.photo.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        FamilyPhotoAlbum.save(photos, defaults)
        rng = PhotoRandom(seed: seed)
        view.defaults = defaults
        view.frame = NSRect(x: 0, y: 0, width: width, height: 30)
        view.now = { [unowned self] in self.clock }
        view.today = { [unowned self] in self.wall.addingTimeInterval(self.clock - 1000) }
        view.random = { [unowned self] in self.rng.next() }
        view.log = { [unowned self] in self.logs.append($0) }
        view.onExit = { [unowned self] in self.exits += 1 }
        view.onTouch = { [unowned self] in self.touches += 1 }
        view.onHaptic = { [unowned self] in self.haptics.append((self.clock, $0)) }
    }
    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }
    var s: PhotoStudio { view.studio }
    var L: PhotoLayout { view.studio.layout }
    /// Moves time the way the run loop would: a frame every 1/fps s while the view's clock runs, nothing otherwise.
    func run(_ dt: Double, fps: Double = FamilyPhotoView.fps, onFrame: (() -> Void)? = nil) {
        let end = clock + dt
        while clock < end - 1e-9 {
            if view.isTicking { clock = min(end, clock + 1.0 / fps); view.tick(); onFrame?() } else { clock = end }
        }
    }
    func tap(_ x: CGFloat) { view.release(atX: x) }
    func saved() -> [FamilyPhoto] { FamilyPhotoAlbum.load(defaults) }
    func pixels(flipped: Bool = true, scale: CGFloat = 2) -> NSBitmapImageRep {
        let W = view.bounds.width
        let (b, g) = newSheet(Int(W * scale), Int(30 * scale))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        drawTopDown(g, origin: .zero, scale: scale, height: 30, flipped: flipped) { view.draw(view.bounds) }
        NSGraphicsContext.restoreGraphicsState()
        return b
    }
    /// Opens and lets the family gather and settle.
    func openAndSettle() { view.paused = false; run(12) }
    /// Takes one photo all the way to the line and lets it settle.
    func takePhoto() { tap(L.cx); run(3 + PhotoStudio.landAt + PhotoStudio.afterglow + 2) }
}

/// Photos saved earlier: `n` of them, an hour apart (the newest an hour before the rig's wall clock).
func album(_ n: Int, seed: Int = 99) -> [FamilyPhoto] {
    var r = PhotoRandom(seed: seed)
    var out: [FamilyPhoto] = []
    let base = Date(timeIntervalSince1970: 1_792_778_400)
    for i in 0..<n {
        let s = FamilyPhotoAlbum.nextSeed(after: out) { r.next() }
        out.append(FamilyPhoto(seed: s, date: base.addingTimeInterval(-3600 * Double(n - i) - 86_400 * Double((n - i) / 4))))
    }
    return out
}

let QUICK = ProcessInfo.processInfo.environment["PHOTO_QUICK"] != nil

// ============================================================ 1. the view as the app builds it
print("1. the view, built as the app builds it (FamilyPhotoView()):")
do {
    let v = FamilyPhotoView()
    check("FamilyPhotoView() is wired (tapViewWiringProblem == nil)", tapViewWiringProblem(v) == nil, tapViewWiringProblem(v) ?? "")
    let asGame: BarGameView = v
    check("it is a BarGame, a borderless button whose action is its own", gameWiringProblem(asGame) == nil && !v.isBordered
          && v.target === v && v.action != nil && v.bezelStyle == .regularSquare && v.title.isEmpty)
    check("988 x 30, top-down, layer-backed, asks for the touches (the drag)", v.frame.size == NSSize(width: 988, height: 30) && v.isFlipped
          && v.wantsLayer && v.allowedTouchTypes.contains(.direct))
    check("made paused, with no timer (the app unpauses it when it is on the bar)", v.paused && !v.isTicking)
}

// ============================================================ 2. the photos a seed makes
print("\n2. 3,000 seeds -> photos:")
do {
    var themes: [PhotoTheme: Int] = [:]
    var bad: [String] = []
    var eyesShut = 0, eyesChecked = 0, babaClosed = 0, babaPhotos = 0
    var tightest: CGFloat = 99, highest: CGFloat = 99
    var r = PhotoRandom(seed: 4242)
    for _ in 0..<3000 {
        let seed = Int(r.next() % 2_147_483_646) + 1
        let p = PhotoPlan(seed: seed)
        themes[p.theme, default: 0] += 1
        let ms = p.groups.flatMap(\.members)
        if Set(ms).count != 5 || ms.count != 5 { bad.append("\(seed): \(ms.map(\.name))") }
        if PhotoPlan(seed: seed).signature != p.signature { bad.append("\(seed): not repeatable") }
        var singles: [PhotoSpot] = []
        for g in p.groups {
            switch g {
            case .one(let s):
                singles.append(s)
                // inside the picture (Yasso's photobomb leaps in at its edge)
                let edge = abs(s.x) + FamilyArt.halfWidth(s.member)
                let allowed: CGFloat = p.theme == .photobomb && s.member == .yasso ? 50 : 46.5
                if edge > allowed { bad.append("\(seed) \(p.theme): \(s.member.name) out of the picture (\(f2(Double(edge))))") }
                let crown = FamilyArt.crown(s.member, pose: s.pose, feet: CGPoint(x: s.x, y: PhotoPlan.floor - s.lift), t: s.t, facing: s.facing, seated: s.seated)
                highest = min(highest, crown)
                if crown < PhotoPlan.pictureTop - 0.3 { bad.append("\(seed) \(p.theme): \(s.member.name)'s head cut off (\(f2(Double(crown))))") }
                if p.theme == .blink && s.member == .baba {
                    babaPhotos += 1
                    if FamilyArt.blink(.baba, t: s.t) >= 0.9 { babaClosed += 1 }
                } else {
                    eyesChecked += 1
                    if FamilyArt.blink(s.member, t: s.t) > 0 { eyesShut += 1 }
                }
            case .hug(let a, let b, let x, let t):
                for (m, dx, tt) in [(a, -PhotoPlan.hugHalf, t), (b, PhotoPlan.hugHalf, t + 0.4)] {
                    let c = FamilyArt.crown(m, pose: .hug, feet: CGPoint(x: x + dx, y: PhotoPlan.floor), t: tt, seated: false)
                    highest = min(highest, c)
                    if c < PhotoPlan.pictureTop - 0.3 { bad.append("\(seed): \(m.name)'s head cut off in the hug") }
                }
            case .line(let ms, let lead, let f, let t):
                if abs(lead) + 13 > 46.5 || abs(lead - f * FamilyArt.dabkeSpacing * CGFloat(ms.count - 1)) + 9 > 46.5 { bad.append("\(seed): the line is out of the picture") }
                for m in ms { highest = min(highest, FamilyArt.crown(m, pose: .dance, feet: CGPoint(x: 0, y: PhotoPlan.floor), t: t)) }
            }
        }
        for i in singles.indices { for j in singles.indices where j > i { tightest = min(tightest, abs(singles[i].x - singles[j].x)) } }
    }
    check("every theme comes up (13), none dominates", themes.count == PhotoTheme.allCases.count && themes.values.allSatisfy { $0 > 3000 / 13 / 2 },
          PhotoTheme.allCases.map { "\($0.rawValue) \(themes[$0] ?? 0)" }.joined(separator: ", "))
    check("all five in every photo, exactly once; the same seed is the same photo", bad.filter { $0.contains("[") || $0.contains("repeatable") }.isEmpty)
    check("everyone inside the picture, nobody's head cut off", bad.isEmpty, bad.prefix(4).joined(separator: "; ") + String(format: " (highest crown %.2f pt, the picture's top at 1)", Double(highest)))
    check("nobody stands inside anybody (feet at least 9 pt apart)", tightest >= 9, String(format: "(closest %.1f pt)", Double(tightest)))
    check("eyes open in the flash for everyone in every photo", eyesShut == 0, "(\(eyesShut) shut of \(eyesChecked))")
    check("...except Baba in 'Baba blinked!' (his eyes shut in every one)", babaPhotos > 0 && babaClosed == babaPhotos, "(\(babaClosed) of \(babaPhotos))")
}

// ============================================================ 3. the album, saved
print("\n3. the album in UserDefaults \"family.photos\":")
do {
    let suite = "loulou.preview.photo.store"
    let d = UserDefaults(suiteName: suite)!
    d.removePersistentDomain(forName: suite)
    check("empty to begin with", FamilyPhotoAlbum.load(d).isEmpty)
    var photos: [FamilyPhoto] = []
    var r = PhotoRandom(seed: 7)
    var themes: [PhotoTheme] = []
    var repeats = 0, recentRepeats = 0
    for i in 0..<60 {
        let seed = FamilyPhotoAlbum.nextSeed(after: photos) { r.next() }
        let p = PhotoPlan(seed: seed)
        if photos.map({ PhotoPlan(seed: $0.seed).signature }).contains(p.signature) { repeats += 1 }
        if themes.suffix(4).contains(p.theme) { recentRepeats += 1 }
        themes.append(p.theme)
        photos = FamilyPhotoAlbum.adding(FamilyPhoto(seed: seed, date: Date(timeIntervalSince1970: 1_792_000_000 + Double(i) * 600)), to: photos)
        FamilyPhotoAlbum.save(photos, d)
    }
    let back = FamilyPhotoAlbum.load(d)
    check("60 photos taken: the last 20 kept, oldest first, seed and date intact", back.count == 20 && back == photos
          && back.last!.date == Date(timeIntervalSince1970: 1_792_000_000 + 59 * 600))
    let raw = d.array(forKey: FamilyPhotoAlbum.key) as? [[String: Any]]
    check("stored as [{seed, date}] (a number each)", raw?.count == 20 && raw!.allSatisfy { $0["seed"] is NSNumber && $0["date"] is NSNumber })
    check("never the same photo twice: a new arrangement every time, and a theme none of the last four had", repeats == 0 && recentRepeats == 0,
          "(\(repeats) repeats, \(recentRepeats) recent themes; " + themes.prefix(12).map(\.rawValue).joined(separator: " ") + " ...)")
    d.set([["seed": 5, "date": 1_792_000_000.0], ["seed": "x"], 17, ["date": 3.0], ["seed": 9, "date": 1_792_000_100.0]] as [Any], forKey: FamilyPhotoAlbum.key)
    check("anything malformed is skipped, the rest kept", FamilyPhotoAlbum.load(d).map(\.seed) == [5, 9])
    d.removePersistentDomain(forName: suite)
}

// ============================================================ 4. the timeline on a simulated clock
print("\n4. the timeline (simulated clock, 60 fps while it runs):")
do {
    let r = Rig(width: 988, seed: 3, photos: album(3))
    r.view.paused = false
    check("unpaused: it opens, the family walks in, the 60 fps clock runs", r.s.phase == .gathering(1000) && r.view.isTicking
          && abs((r.view.frameInterval ?? 0) - 1.0 / 60) < 1e-9 && r.logs.contains { $0.hasPrefix("photo: open at 988 pt, 3 photos") })
    var gatheredAt = 0.0, stillAt = 0.0
    r.run(12) {
        if gatheredAt == 0, r.s.phase == .idle { gatheredAt = r.clock }
        if stillAt == 0, !r.view.isTicking { stillAt = r.clock }
    }
    check("everyone is in by \(f2(gatheredAt - 1000)) s, and the scene goes STILL by \(f2(stillAt - 1000)) s: no timer at all",
          gatheredAt > 1000 && gatheredAt < 1006 && stillAt > gatheredAt && stillAt < gatheredAt + PhotoStudio.afterglow + 0.6 && !r.view.isTicking)
    check("...holding still between blinks (nobody frozen with their eyes half shut)", !r.s.blinking(at: r.clock))
    let still1 = r.pixels(); r.clock += 30
    let still2 = r.pixels()
    check("a still frame stays still: 30 s later it is the same picture (the family's clock stopped with the scene)", meanDiff(still1, still2) < 0.01,
          String(format: "(%.4f / 255)", meanDiff(still1, still2)))

    // a photo: 3, 2, 1, flash
    let before = r.saved().count
    r.haptics = []
    let t0 = r.clock
    r.tap(r.L.cx)
    check("a tap on the studio starts the countdown", r.s.phase == .countdown(t0) && r.view.isTicking && r.logs.last!.hasPrefix("photo: countdown"))
    r.tap(r.L.cx + 20)
    check("another tap during it changes nothing", r.s.phase == .countdown(t0) && r.logs.filter { $0.hasPrefix("photo: countdown") }.count == 1)
    var shutterSeen = 0.0, savedAtShutter = -1, lineAtShutter = -1
    r.run(3.05) {
        if shutterSeen == 0, case .developing = r.s.phase { shutterSeen = r.clock; savedAtShutter = r.saved().count; lineAtShutter = r.s.album.count }
    }
    let light = r.haptics.filter { !$0.firm }.map { $0.t - t0 }, firm = r.haptics.filter(\.firm).map { $0.t - t0 }
    check("3, 2, 1: a light haptic each, on the second", light.count == 3 && zip(light, [0.0, 1.0, 2.0]).allSatisfy { abs($0 - $1) <= 1.0 / 60 + 1e-6 },
          "(at " + light.map(f2).joined(separator: ", ") + " s)")
    check("the FLASH at 3 s with the firm haptic, the photo saved at once", firm.count == 1 && abs(firm[0] - 3) <= 1.0 / 60 + 1e-6
          && savedAtShutter == before + 1 && lineAtShutter == 3, "(firm at \(f2(firm.first ?? -1)) s; saved \(savedAtShutter), on the line \(lineAtShutter))")
    let shot = r.saved().last!
    check("...with its seed and today's date (the wall clock at the shutter)", abs(shot.date.timeIntervalSince(r.wall) - (shutterSeen - 1000)) < 0.05
          && r.s.pending == shot && r.logs.last!.hasPrefix("photo: snapped ("))
    var landed = 0.0
    r.run(PhotoStudio.landAt + 0.2) { if landed == 0, r.s.phase == .idle { landed = r.clock } }
    check("it flies onto the line \(f2(landed - shutterSeen)) s after the shutter, newest first", abs(landed - shutterSeen - PhotoStudio.landAt) <= 1.0 / 60 + 1e-6
          && r.s.album.count == 4 && r.s.album.first == shot && r.s.album == r.saved().reversed())
    var stillAgain = 0.0
    r.run(8) { if stillAgain == 0, !r.view.isTicking { stillAgain = r.clock } }
    check("then still again (\(f2(stillAgain - landed)) s after it landed): no timer", stillAgain > landed && stillAgain < landed + PhotoStudio.afterglow + 0.8 && !r.view.isTicking)

    // every photo different
    var themes = [PhotoPlan(seed: shot.seed).theme]
    for _ in 0..<5 { r.takePhoto(); themes.append(PhotoPlan(seed: r.saved().last!.seed).theme) }
    check("six photos in a row: six different themes", Set(themes).count == 6, themes.map(\.rawValue).joined(separator: ", "))
    check("the line shows them newest first, the same as saved", r.s.album == r.saved().reversed() && r.s.album.count == 9)

    // the back button, any time
    r.tap(10)
    r.tap(r.L.cx); r.run(1.2); r.tap(14)
    check("‹ exits, idle or in the middle of a countdown", r.exits == 2)
    r.run(10)

    // paused: nothing runs; whatever was under way finishes
    r.tap(r.L.cx); r.run(1.5)
    let n0 = r.saved().count
    r.view.paused = true
    check("paused in a countdown: no timer, no photo, the countdown called off", !r.view.isTicking && r.saved().count == n0 && r.s.phase == .idle)
    r.run(5)
    check("...and nothing ticks while paused", !r.view.isTicking)
    r.view.paused = false; r.run(6)
    r.tap(r.L.cx); r.run(3.5)
    r.view.paused = true
    check("paused just after a flash: the photo is on the line at once, nothing ticks", r.s.album.count == r.saved().count && r.s.album.first == r.saved().last && !r.view.isTicking)
    r.view.paused = false; r.run(1)
    check("back on the bar: still (no timer), it does not walk in again", !r.view.isTicking && r.logs.contains("photo: back on the bar")
          && r.logs.filter { $0.hasPrefix("photo: open") }.count == 1)
    print("  the log (transitions only): " + r.logs.prefix(14).joined(separator: " | "))
}

// ============================================================ 5. the album: pages, a photo held up, the drag
print("\n5. the album: ‹ ›, a photo held up, the drag:")
do {
    let r = Rig(width: 572, seed: 5, photos: album(12))
    r.openAndSettle()
    check("572 pt: 4 photos on the line at a time", r.L.slots == 4 && r.s.maxOffset == 8, "(\(r.L.slots) slots of \(f2(Double(r.L.slotW))) pt)")
    r.tap(r.L.next.midX); r.run(2)
    check("› pages to older photos (3 at a time, so one stays in view)", r.s.offset == 3 && r.haptics.count == 1)
    r.tap(r.L.next.midX); r.run(0.2); r.tap(r.L.next.midX); r.run(3)
    check("...and stops at the oldest", r.s.offset == 8)
    r.tap(r.L.next.midX); r.run(1)
    check("a › with nothing beyond does nothing", r.s.offset == 8 && r.haptics.count == 3)
    r.tap(r.L.prev.midX); r.run(3)
    check("‹ comes back toward the newest", r.s.offset == 5 && !r.view.isTicking, "(offset \(r.s.offset), busy: \(r.s.busy(at: r.clock) ?? "no"))")
    // hold one up
    let x2 = r.L.list.minX + r.L.slotW * 1.5
    r.tap(x2); r.run(0.2)
    check("a tap on a photo holds it up", r.s.viewing?.index == 6 && r.logs.last == "photo: holding up 7 of 12")
    r.run(3)
    check("...and once it is up, nothing ticks", !r.view.isTicking && r.s.viewing != nil)
    r.tap(r.L.cx); r.run(0.1)
    check("a tap on the studio puts it back (no photo taken)", r.s.viewing == nil && r.s.closing != nil && r.s.phase == .idle)
    r.run(3)
    check("...then still", !r.view.isTicking && r.s.liftedIndex == nil)
    // the drag
    let x0 = r.L.list.midX
    r.view.touchDown([(x: x0, id: AnyHashable(1))])
    for k in 1...12 { r.clock += 1.0 / 60; r.view.touchMoved([(x: x0 + CGFloat(k) * 9, id: AnyHashable(1))]); r.view.tick() }
    let during = r.s.stripOffset(at: r.clock)
    check("a drag to the right slides the line toward the newest, with the finger", r.s.dragOffset != nil && during < 5 - 1.4 && during > 5 - 1.9,
          "(offset \(f2(Double(during))) after 108 pt)")
    check("...and the photos swing on their pins", abs(r.s.swing) > 0.01, String(format: "(%.3f rad)", Double(r.s.swing)))
    r.view.touchUp([(x: x0 + 108, id: AnyHashable(1))], cancelled: false)
    r.view.release(atX: x0 + 108)
    r.run(3)
    check("let go: it settles on a photo; its release is not a tap (nothing held up)", r.s.offset == r.s.offset.rounded() && r.s.offset < 4
          && r.s.viewing == nil && r.s.closing == nil && !r.view.isTicking, "(offset \(f2(Double(r.s.offset))))")
    check("past the newest end it gives only a little and springs back", {
        r.view.touchDown([(x: x0, id: AnyHashable(2))])
        for k in 1...30 { r.clock += 1.0 / 60; r.view.touchMoved([(x: x0 + CGFloat(k) * 12, id: AnyHashable(2))]); r.view.tick() }
        let o = r.s.stripOffset(at: r.clock)
        r.view.touchUp([(x: x0 + 360, id: AnyHashable(2))], cancelled: false); r.run(3)
        return o < 0 && o > -2.5 && r.s.offset == 0
    }())
    // a tap through the touches: acts on the lift, its release dropped
    let before = r.logs.count
    let x1 = r.L.list.minX + r.L.slotW * 0.5
    r.view.touchDown([(x: x1, id: AnyHashable(3))]); r.clock += 0.08
    r.view.touchUp([(x: x1 + 1, id: AnyHashable(3))], cancelled: false)
    r.view.release(atX: x1 + 1)
    r.run(0.5)
    check("a tap through the touches acts once (the release that follows is dropped)", r.s.viewing?.index == 0
          && r.logs[before...].filter { $0.hasPrefix("photo: holding up") }.count == 1)
    r.tap(r.L.cx); r.run(2)
    check("the input seen is logged once ('touch-down input works')", r.logs.filter { $0 == "photo: touch-down input works" }.count == 1)
}

// ============================================================ 6. both hosts, caches at full resolution, the cost
print("\n6. hosts, resolution, cost:")
/// A busy moment: the countdown's 1, everyone posing, a full line.
func busy(_ width: CGFloat, at dt: Double = 2.6) -> Rig {
    let r = Rig(width: width, seed: 11, photos: album(20))
    r.openAndSettle()
    r.tap(r.L.cx); r.run(dt)
    return r
}
do {
    var worst = 0.0, apart = 999.0
    for w in [988.0, 572.0] as [CGFloat] {
        for dt in [0.5, 2.6, 3.15, 5.0, 7.4] {
            let r = busy(w, at: dt)
            let a = r.pixels(flipped: false), b = r.pixels(flipped: true)
            worst = max(worst, meanDiff(a, b))
            apart = min(apart, meanDiff(b, upsideDown(b)))
        }
    }
    check("the same picture on a bottom-up and a top-down host (10 states)", worst < 0.3,
          String(format: "(worst mean difference %.4f / 255; upside down would be %.1f)", worst, apart))

    // FULL RESOLUTION through a context that reports 1x
    let r = busy(988)
    PhotoArt.dropCaches()
    _ = r.pixels(scale: 1)
    let bg = PhotoArt.cachedBackground
    check("the room's cache, built through a 1x context, is still 2x: \(bg?.image.width ?? 0) x \(bg?.image.height ?? 0) px for 988 x 30 pt",
          bg != nil && bg!.scale >= 2 && bg!.image.width >= 1976 && bg!.image.height >= 60)
    let pics = PhotoArt.cachedPictures, cards = PhotoArt.cachedCards, fg = PhotoArt.cachedForeground
    check("every photo's picture, rendered through that 1x context, is >= 2x (\(pics.count) of them)", !pics.isEmpty && pics.allSatisfy { $0.scale >= 1.99 },
          String(format: "(lowest %.2f px a point)", Double(pics.map(\.scale).min() ?? 0)))
    check("...and every photo on the line, card and all (\(cards.count)), and the screen in front of the family", !cards.isEmpty
          && cards.allSatisfy { $0.scale >= 1.99 } && (fg?.scale ?? 0) >= 2 && (fg?.image.width ?? 0) >= 32,
          String(format: "(lowest %.2f px a point; the screen %d px for 16 pt)", Double(cards.map(\.scale).min() ?? 0), fg?.image.width ?? 0))
    let (_, c1) = newSheet(10, 10)
    let ctx1 = c1.cgContext
    let at1 = PhotoArt.cacheScale(for: ctx1, backingScale: 0), win3 = PhotoArt.cacheScale(for: ctx1, backingScale: 3)
    ctx1.scaleBy(x: 3, y: -3)
    check("cache scale = max(2, window, context): 1x -> 2, a 3x window -> 3, a 3x context -> 3", at1 == 2 && win3 == 3 && PhotoArt.cacheScale(for: ctx1, backingScale: 1) == 3)
    _ = r.pixels()
    check("drawn at 2x again: the room is one 2x image, not rebuilt every frame", PhotoArt.cachedBackground?.scale == 2 && PhotoArt.cachedBackground?.image.width == 1976)

    // time-based: 30 fps and 60 fps show the same moment the same
    let a = Rig(width: 988, seed: 11, photos: album(6)), b = Rig(width: 988, seed: 11, photos: album(6))
    a.openAndSettle(); b.openAndSettle()
    a.tap(a.L.cx); b.tap(b.L.cx)
    a.run(2.4, fps: 60); b.run(2.4, fps: 30)
    check("time-based: the countdown at 2.4 s is the same picture at 30 and 60 fps", meanDiff(a.pixels(), b.pixels()) < 0.05,
          String(format: "(%.4f / 255)", meanDiff(a.pixels(), b.pixels())))

    // the cost
    for w in [988.0, 572.0] as [CGFloat] {
        let r = busy(w)
        let (_, g) = newSheet(Int(w * 2), 60)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        _ = r.pixels()
        let n = 120, t0 = CFAbsoluteTimeGetCurrent()
        for _ in 0..<n { drawTopDown(g, origin: .zero, scale: 2, height: 30) { r.view.draw(r.view.bounds) } }
        NSGraphicsContext.restoreGraphicsState()
        let ms = (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1000
        print(String(format: "  frame at %d pt (the 1 of the countdown: five posing, a full line), 2x bitmap: %.2f ms -> %.1f%% of a core at 60 fps",
                     Int(w), ms, ms * 6))
        check("under 5 ms a frame at \(Int(w)) pt (2x bitmap)", ms < 5)
    }
    func measureWindow(_ r: Rig) -> (Double, Double) {
        let v = r.view, width = v.bounds.width
        let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: width, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 30))
        root.wantsLayer = true
        win.contentView = root
        v.frame = root.bounds
        root.addSubview(v)
        win.orderFrontRegardless()
        v.needsDisplay = true; v.displayIfNeeded(); CATransaction.flush()
        // the best of three runs of 40 frames (this Mac is often busy with other builds; the bar's is not)
        var best: (Double, Double) = (.infinity, .infinity)
        for _ in 0..<3 {
            var times: [Double] = []
            for _ in 0..<40 {
                v.needsDisplay = true
                let t0 = CACurrentMediaTime()
                v.displayIfNeeded(); CATransaction.flush()
                times.append((CACurrentMediaTime() - t0) * 1000)
            }
            times.sort()
            if times[times.count / 2] < best.0 { best = (times[times.count / 2], times[times.count * 9 / 10]) }
        }
        win.orderOut(nil); v.removeFromSuperview()
        return best
    }
    for (w, dt, name) in [(988.0, 2.6, "the 1, five posing"), (988.0, 0.9, "the 3, five walking"), (572.0, 2.6, "the 1, five posing"),
                          (988.0, 3 + 3.6, "the photo flying in")] as [(CGFloat, Double, String)] {
        let (med, worst) = measureWindow(busy(w, at: dt))
        print(String(format: "  layer-backed window, %d pt, %@: median %.2f ms, 90th percentile %.2f ms -> %.1f%% of a core at 60 fps, only while something moves",
                     Int(w), name as NSString, med, worst, med * 6))
        check("through a layer-backed window at \(Int(w)) pt (\(name)): under 5 ms a frame", med < 5)
    }
}

// ============================================================ 7. stills, the themes, a GIF
print("\n7. stills, themes and GIF:")
let states: [(String, (Rig) -> Void)] = [
    ("the family walks in", { r in r.view.paused = false; r.run(1.9) }),
    ("gathered, waiting (still)", { r in r.openAndSettle() }),
    ("3", { r in r.openAndSettle(); r.tap(r.L.cx); r.run(0.45) }),
    ("2", { r in r.openAndSettle(); r.tap(r.L.cx); r.run(1.4) }),
    ("1: everyone strikes a pose", { r in r.openAndSettle(); r.tap(r.L.cx); r.run(2.75) }),
    ("FLASH", { r in r.openAndSettle(); r.tap(r.L.cx); r.run(3.08) }),
    ("the flash fades: frozen", { r in r.openAndSettle(); r.tap(r.L.cx); r.run(3.3) }),
    ("its frame grows", { r in r.openAndSettle(); r.tap(r.L.cx); r.run(3.62) }),
    ("held up, its caption written", { r in r.openAndSettle(); r.tap(r.L.cx); r.run(5.6) }),
    ("off to the album", { r in r.openAndSettle(); r.tap(r.L.cx); r.run(6.65) }),
    ("on the line, swinging", { r in r.openAndSettle(); r.tap(r.L.cx); r.run(7.45) }),
    ("a photo held up from the album", { r in r.openAndSettle(); r.tap(r.L.list.minX + r.L.slotW * 2.5); r.run(2) }),
    ("the line dragged", { r in
        r.openAndSettle(); r.tap(r.L.next.midX); r.run(2)
        let x0 = r.L.list.midX
        r.view.touchDown([(x: x0, id: AnyHashable(1))])
        for k in 1...8 { r.clock += 1.0 / 60; r.view.touchMoved([(x: x0 + CGFloat(k) * 7, id: AnyHashable(1))]); r.view.tick() } }),
]
func sheet(_ width: CGFloat, _ file: String, photos: Int) {
    let pad: CGFloat = 26, rowH: CGFloat = 60 + pad
    let W = Int(width * 2 + 40), H = Int(CGFloat(states.count + 1) * rowH + 20)
    let (rep, g) = newSheet(W, H)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.08, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    for (i, (name, prep)) in states.enumerated() {
        let r = Rig(width: width, seed: 21, photos: album(photos))
        prep(r)
        let px = r.pixels()
        let y = CGFloat(H) - CGFloat(i + 1) * rowH
        label("\(name)", 20, y + 62)
        blit(px, into: g, x: 20, y: y, zoom: 1)
    }
    let r = Rig(width: width, seed: 21)
    r.openAndSettle()
    let y = CGFloat(H) - CGFloat(states.count + 1) * rowH
    label("the very first time: an empty album", 20, y + 62)
    blit(r.pixels(), into: g, x: 20, y: y, zoom: 1)
    NSGraphicsContext.restoreGraphicsState()
    savePNG(rep, file)
}
sheet(988, outPath, photos: 9)
sheet(572, path("572"), photos: 9)
print("  stills at real 2x pixels: \(outPath), \(path("572"))")

// magnified: what the eye sees on the bar
do {
    let picks: [(String, CGFloat, (Rig) -> Void)] = [
        ("waiting", 988, { r in r.openAndSettle() }),
        ("1", 988, { r in r.openAndSettle(); r.tap(r.L.cx); r.run(2.75) }),
        ("held up", 988, { r in r.openAndSettle(); r.tap(r.L.cx); r.run(5.6) }),
        ("572 waiting", 572, { r in r.openAndSettle() }),
    ]
    let zoom: CGFloat = 4
    let cols: CGFloat = 470
    let (rep, g) = newSheet(Int(cols * 2 * zoom / 2 + 40), Int(CGFloat(picks.count * 2) * (60 * zoom / 2 + 30) + 20))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.08, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    var y = CGFloat(rep.pixelsHigh) - 20
    for (name, w, prep) in picks {
        let r = Rig(width: w, seed: 21, photos: album(9))
        prep(r)
        let px = r.pixels()
        for (part, crop) in [("studio", CGRect(x: 0, y: 0, width: min(px.pixelsWide, Int(r.L.album.minX * 2) + 4), height: 60)),
                             ("album", CGRect(x: Int(r.L.album.minX * 2) - 4, y: 0, width: min(Int(cols), px.pixelsWide - Int(r.L.album.minX * 2) + 4), height: 60))] {
            y -= 60 * zoom / 2 + 30
            label("\(name): the \(part), 2x pixels magnified \(Int(zoom / 2))x", 20, y + 60 * zoom / 2 + 6)
            blit(px, into: g, x: 20, y: y, zoom: zoom / 2, crop: crop)
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    savePNG(rep, path("zoom"))
    print("  magnified: \(path("zoom"))")
}

// every theme: the photo held up (bigK) and on the line (albumK), at real 2x pixels, magnified 3x
do {
    var seeds: [PhotoTheme: [Int]] = [:]
    var r = PhotoRandom(seed: 77)
    while seeds.values.map(\.count).reduce(0, +) < PhotoTheme.allCases.count * 2 {
        let s = Int(r.next() % 2_147_483_646) + 1
        let t = PhotoPlan(seed: s).theme
        if seeds[t, default: []].count < 2 { seeds[t, default: []].append(s) }
    }
    let z: CGFloat = 3
    let bigW = PhotoCard.size(PhotoCard.bigK).width, bigH = PhotoCard.size(PhotoCard.bigK).height
    let cellW = (bigW + 6) * 2 * z, cellH = (bigH + 4) * 2 * z + 24
    let cols = 4
    let rows = Int(ceil(Double(PhotoTheme.allCases.count * 2) / Double(cols)))
    let (rep, g) = newSheet(Int(cellW * CGFloat(cols) + 20), Int(cellH * CGFloat(rows) + 20))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.10, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    var i = 0
    for theme in PhotoTheme.allCases {
        for seed in seeds[theme]! {
            let plan = PhotoPlan(seed: seed)
            let (cell, cg) = newSheet(Int((bigW + 6) * 2), Int((bigH + 4) * 2))
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = cg
            NSColor(srgbRed: 0.27, green: 0.13, blue: 0.21, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: cell.pixelsWide, height: cell.pixelsHigh).fill()
            drawTopDown(cg, origin: .zero, scale: 2, height: bigH + 4) {
                PhotoArt.drawCard(plan, card: PhotoStudio.Card(centre: CGPoint(x: (bigW + 6) / 2, y: (bigH + 4) / 2), k: PhotoCard.bigK, frame: 1, angle: 0), scale: 2)
            }
            NSGraphicsContext.restoreGraphicsState()
            let cx = CGFloat(i % cols) * cellW + 10, cy = CGFloat(rep.pixelsHigh) - CGFloat(i / cols + 1) * cellH
            label("\(plan.caption)  (\(theme.rawValue), seed \(seed))", cx, cy + cellH - 20, size: 12)
            blit(cell, into: g, x: cx, y: cy, zoom: z)
            i += 1
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    savePNG(rep, path("themes"))
    print("  every theme, held up, magnified 3x: \(path("themes"))")
}

if !QUICK {
    // a GIF: they walk in, a photo, it flies to the line, the line paged, a photo held up
    let r = Rig(width: 988, seed: 21, photos: album(9))
    var frames: [CGImage] = []
    let fps = 25.0
    func film(_ dt: Double) {
        let end = r.clock + dt
        while r.clock < end - 1e-9 {
            let next = min(end, r.clock + 1 / fps)
            r.run(next - r.clock)
            frames.append(r.pixels().cgImage!)
        }
    }
    r.view.paused = false
    film(6.5)
    r.tap(r.L.cx); film(3 + PhotoStudio.landAt + 2.4)
    r.tap(r.L.next.midX); film(1.6)
    r.tap(r.L.prev.midX); film(1.2)
    r.tap(r.L.list.minX + r.L.slotW * 1.5); film(2.6)
    r.tap(r.L.cx); film(1.4)
    writeGIF(frames, path("show", "gif"), fps: fps)
    let s = Rig(width: 572, seed: 8, photos: album(5))
    frames = []
    func film2(_ dt: Double) {
        let end = s.clock + dt
        while s.clock < end - 1e-9 { s.run(min(end, s.clock + 1 / fps) - s.clock); frames.append(s.pixels().cgImage!) }
    }
    s.view.paused = false
    film2(6.0)
    s.tap(s.L.cx); film2(3 + PhotoStudio.landAt + 2)
    writeGIF(frames, path("572", "gif"), fps: fps)
    print("  GIFs: \(path("show", "gif")), \(path("572", "gif"))")
}

print(failures == 0 ? "\nALL CHECKS PASS" : "\n\(failures) CHECK(S) FAILED")
exit(failures == 0 ? 0 : 1)
