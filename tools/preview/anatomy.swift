import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// The anatomy journeys, proved offscreen:
//   1. the content: 8-16 stops a journey, the textbook ORDER of every route (encoded below), every fact <= 60
//      characters, every name/fact/recap/tile fitting its room at 988 and 572 pt, real left/right on the mini map,
//      every lit part and traveller anchor inside its diagram;
//   2. navigation on a simulated clock: a tile flashes and opens its journey, a tap = the next stop (0.6 s glide),
//      taps during a glide, ‹ semantics, the finish and back, haptics and log lines, NO timer while still or paused;
//      the glide is time-based (30, 60 and 120 fps: the same glide, the same picture at the same moment);
//   3. where a tap lands at 988 and 572 pt (and the real event path through a window);
//   4. the wiring of `AnatomyView()` exactly as the app builds it;
//   5. both hosts (flipped and unflipped) draw the same pixels; a frame's cost (bitmap, and a layer-backed window);
//   6. stills at real size (2x pixels) of the home screen and of every stop of every journey at 988 pt, the home and
//      several stops at 572 pt, magnified sheets of every diagram with each part lit, and a GIF of Circulation.
//
//   bash tools/preview.sh anatomy out.png  -> out.png (home + a tour, real pixels), -zoom.png, -journeys-988.png,
//   -journeys-572.png, -diagrams.png (magnified), -circulation.gif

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

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}

let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }

let suite = "ca.loulou.preview.anatomy"
func freshDefaults() -> UserDefaults {
    let d = UserDefaults(suiteName: suite)!
    d.removePersistentDomain(forName: suite)
    return d
}

/// An AnatomyView on a virtual clock, built exactly as the app builds it. run() moves time the way the run loop
/// would: a frame every 1/fps s (the view's own rate, AnatomyView.fps) while its frame timer runs, nothing otherwise.
final class Rig {
    var clock: Double = 100
    var fps = AnatomyView.fps
    let view = AnatomyView()
    var logs: [String] = []
    var haptics: [(firm: Bool, at: Double)] = []
    var touches = 0, exits = 0, ticks = 0
    var m: AnatomyModel { view.model }

    init(width: CGFloat = 988) {
        view.frame = NSRect(x: 0, y: 0, width: width, height: 30)
        view.now = { [unowned self] in self.clock }
        view.log = { [unowned self] in self.logs.append($0) }
        view.defaults = freshDefaults()
        view.onHaptic = { [unowned self] firm in self.haptics.append((firm, self.clock)) }
        view.onTouch = { [unowned self] in self.touches += 1 }
        view.onExit = { [unowned self] in self.exits += 1 }
    }
    var layout: AnatomyLayout { AnatomyLayout(width: view.bounds.width, tiles: m.journeys.count) }

    func run(_ dt: Double, onFrame: (() -> Void)? = nil) {
        let end = clock + dt
        while clock < end - 1e-9 {
            if view.isTicking {
                clock = min(end, clock + 1.0 / fps)
                view.tick(); ticks += 1
                onFrame?()
            } else {
                clock = end
            }
        }
    }
    func tapTile(_ i: Int) { view.tap(atX: layout.tileRect(i).midX) }
    func tapScene() { view.tap(atX: view.bounds.width * 0.6) }
    func back() { view.tap(atX: 12) }
    /// Opens journey i and waits until the traveller is at its first stop.
    func open(_ i: Int, onFrame: (() -> Void)? = nil) {
        tapTile(i)
        run(AnatomyModel.flashTime + AnatomyModel.glideTime + 0.2, onFrame: onFrame)
    }
    func next(wait: Double = 0.8, onFrame: (() -> Void)? = nil) { tapScene(); run(wait, onFrame: onFrame) }
    func pixels(flipped: Bool = true, scale: CGFloat = 2) -> NSBitmapImageRep {
        let W = view.bounds.width
        let (b, g) = newSheet(Int(W * scale), Int(30 * scale))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        drawTopDown(g, origin: .zero, scale: scale, height: 30, flipped: flipped) { view.draw(view.bounds) }
        NSGraphicsContext.restoreGraphicsState()
        return b
    }
}

/// Stacks labelled real-size (2x) bar images into one sheet; `magnify` repeats each pixel (nearest neighbour).
func sheet(_ rows: [(String, NSBitmapImageRep)], magnify: Int = 1, crop: CGFloat? = nil) -> NSBitmapImageRep {
    let pad = 8, labelH = 18
    let maxW = rows.map { Int(crop.map { $0 * 2 } ?? CGFloat($0.1.pixelsWide)) }.max() ?? 100
    let W = maxW * magnify + 2 * pad
    let H = rows.reduce(pad) { $0 + labelH + $1.1.pixelsHigh * magnify + pad }
    let (s, g) = newSheet(W, H)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.13, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    g.imageInterpolation = .none
    var y = H - pad
    for (name, rep) in rows {
        y -= labelH
        label(name, CGFloat(pad), CGFloat(y + 3))
        let h = rep.pixelsHigh * magnify
        y -= h
        let srcW = crop.map { min(CGFloat(rep.pixelsWide), $0 * 2) } ?? CGFloat(rep.pixelsWide)
        let img = rep.cgImage!.cropping(to: CGRect(x: 0, y: 0, width: srcW, height: CGFloat(rep.pixelsHigh)))!
        g.cgContext.interpolationQuality = .none
        g.cgContext.draw(img, in: CGRect(x: pad, y: y, width: Int(srcW) * magnify, height: h))
        y -= pad
    }
    NSGraphicsContext.restoreGraphicsState()
    return s
}

let journeys = AnatomyContent.all

// ============================================================ 1. the content
print("1. the content:")
do {
    for j in journeys {
        check("\(j.title): 8-16 stops", (8...16).contains(j.stops.count), "(\(j.stops.count))")
    }
    var long: [String] = []
    for j in journeys { for s in j.stops where s.fact.count > 60 { long.append("\(s.name) (\(s.fact.count))") } }
    check("every fact is at most 60 characters", long.isEmpty, long.joined(separator: ", "))
    var dup: [String] = []
    for j in journeys { let names = j.stops.map(\.name); if Set(names).count != names.count { dup.append(j.title) } }
    check("no stop appears twice in a journey", dup.isEmpty, dup.joined(separator: ", "))
    var badPart: [String] = []
    for j in journeys { for s in j.stops where !(0..<AnatomyDiagrams.partCount(s.diagram)).contains(s.part) { badPart.append(s.name) } }
    check("every stop lights a part its diagram has", badPart.isEmpty, badPart.joined(separator: ", "))
    var outside: [String] = []
    for d in Diagram.allCases {
        for p in 0..<AnatomyDiagrams.partCount(d) {
            let a = AnatomyDiagrams.anchor(d, p)
            if a.x < 0 || a.x > AnatomyDiagrams.width(d) || a.y < 2 || a.y > AnatomyDiagrams.height - 1 { outside.append("\(d.rawValue)#\(p)") }
        }
    }
    check("every traveller anchor sits inside its diagram (and the traveller inside the bar)", outside.isEmpty, outside.joined(separator: ", "))
    var spots: [String] = []
    for j in journeys { for s in j.stops where !(0...1).contains(s.spot.u) || abs(s.spot.v) > 1.25 { spots.append(s.name) } }
    check("every mini-map spot is on the body", spots.isEmpty, spots.joined(separator: ", "))
}

// The routes, in textbook order: every journey's stops must be exactly these, in this order.
print("\nthe routes, in textbook order:")
let routes: [String: [String]] = [
    "circulation": ["Venae cavae", "Right atrium", "Tricuspid valve", "Right ventricle", "Pulmonary valve", "Pulmonary trunk & arteries",
                    "Pulmonary capillaries", "Pulmonary veins", "Left atrium", "Mitral valve", "Left ventricle", "Aortic valve", "Aorta",
                    "Arteries & arterioles", "Capillaries", "Venules & veins"],
    "digestion": ["Mouth", "Pharynx", "Oesophagus", "Stomach", "Pylorus", "Duodenum", "Jejunum", "Ileum", "Ileocaecal valve", "Caecum",
                  "Ascending colon", "Transverse colon", "Descending colon", "Sigmoid colon", "Rectum", "Anal canal"],
    "breathing": ["Nasal cavity", "Pharynx", "Larynx", "Trachea", "Main bronchi", "Lobar bronchi", "Segmental bronchi", "Bronchioles",
                  "Terminal bronchioles", "Respiratory bronchioles", "Alveolar ducts", "Alveoli", "Pulmonary capillary"],
    "reflex": ["Patellar tendon", "Muscle spindle", "Ia afferent fibre", "Dorsal root ganglion", "Spinal cord, L2–L4", "Alpha motor neuron",
               "Ventral root", "Femoral nerve", "Neuromuscular junction", "Quadriceps contracts"],
    "nephron": ["Afferent arteriole", "Glomerulus", "Bowman's capsule", "Proximal convoluted tubule", "Descending limb", "Loop of Henle",
                "Thick ascending limb", "Distal convoluted tubule", "Collecting duct", "Minor calyx", "Renal pelvis", "Ureter", "Bladder"],
    "vision": ["Cornea", "Aqueous humour", "Pupil", "Lens", "Vitreous humour", "Retina", "Rods and cones", "Bipolar & ganglion cells",
               "Optic nerve", "Optic chiasm", "Optic tract", "Lateral geniculate nucleus", "Optic radiation", "Primary visual cortex"],
    "hearing": ["Auricle", "External acoustic meatus", "Tympanic membrane", "Malleus", "Incus", "Stapes", "Oval window", "Cochlea",
                "Basilar membrane", "Hair cells", "Cochlear nerve", "Cochlear nuclei", "Superior olivary complex", "Inferior colliculus",
                "Medial geniculate nucleus", "Primary auditory cortex"],
    "motor": ["Primary motor cortex", "Corona radiata", "Internal capsule", "Cerebral peduncle", "Pons", "Medullary pyramid",
              "Pyramidal decussation", "Lateral corticospinal tract", "Anterior horn", "Ventral root", "Peripheral nerve",
              "Neuromuscular junction", "Muscle fibre"],
]
do {
    for j in journeys {
        let want = routes[j.key] ?? []
        let got = j.stops.map(\.name)
        let firstBad = zip(want, got).enumerated().first { $0.element.0 != $0.element.1 }
        check("\(j.title): the textbook order", got == want,
              got == want ? "(\(got.first!) → … → \(got.last!))" : "(at \(firstBad.map { "stop \($0.offset + 1): \($0.element.1) for \($0.element.0)" } ?? "count \(got.count) vs \(want.count)"))")
    }
    // the cell is blue (deoxygenated) from the venae cavae to the pulmonary arteries, red from the lungs to the
    // arterioles, blue again from the capillaries
    let c = AnatomyContent.circulation.stops
    let lungs = c.firstIndex { $0.name == "Pulmonary capillaries" }!, caps = c.firstIndex { $0.name == "Capillaries" }!
    let colourOK = c.enumerated().allSatisfy { i, s in (i >= lungs && i < caps) ? s.look == .bloodRed : s.look == .bloodBlue }
    check("Circulation: the cell turns red in the lungs and blue again in the tissue capillaries", colourOK)
    check("Circulation: it goes round (the recap ends back at the venae cavae)", AnatomyContent.circulation.loops && AnatomyContent.circulation.recap.hasSuffix("↺"))
    // the photon becomes a signal at the photoreceptors; the sound at the hair cells; the filtrate is urine from the collecting duct
    let v = AnatomyContent.vision.stops, h = AnatomyContent.hearing.stops, n = AnatomyContent.nephron.stops
    check("Vision: a photon until the rods and cones, a signal from there",
          v.prefix { $0.name != "Rods and cones" }.allSatisfy { $0.look == .photon } && v.drop { $0.name != "Rods and cones" }.allSatisfy { $0.look == .signal })
    check("Hearing: a sound until the hair cells, a signal from there",
          h.prefix { $0.name != "Hair cells" }.allSatisfy { $0.look == .sound } && h.drop { $0.name != "Hair cells" }.allSatisfy { $0.look == .signal })
    check("Nephron: filtrate until the collecting duct, urine from there",
          n.prefix { $0.name != "Collecting duct" }.allSatisfy { $0.look == .filtrate } && n.drop { $0.name != "Collecting duct" }.allSatisfy { $0.look == .urine })
    // real left/right on the mini map (she lies face up, head at the left: her LEFT is up, v > 0)
    let sides: [(String, BodySpot, Bool)] = [("heart", .heart, true), ("stomach", .stomach, true), ("descending colon", .descending, true),
                                            ("caecum", .caecum, false), ("ascending colon", .ascending, false), ("duodenum", .duodenum, false),
                                            ("sigmoid colon", .sigmoid, true)]
    let wrong = sides.filter { ($0.1.v > 0) != $0.2 }.map(\.0)
    check("the mini map keeps real sides: heart, stomach, descending + sigmoid colon to her left; caecum, ascending colon, duodenum to her right",
          wrong.isEmpty, wrong.joined(separator: ", "))
    let order = [BodySpot.mouth, .throat, .oesophagus, .stomach, .ileum, .rectum].map(\.u)
    check("the gut's spots run head to tail along the body", order == order.sorted())
}

print("\nwords fit their room:")
do {
    for w in [988, 572] as [CGFloat] {
        let layout = AnatomyLayout(width: w)
        var worst = CGFloat.infinity, worstName = ""
        var finishOK = true, finishInfo: [String] = []
        for j in journeys {
            let strip = AnatomyStrip(j, layout: layout)
            for (gi, grp) in strip.groups.enumerated() {
                // the stop's words, with its diagram at the anchor: clear of the right edge's fade (36 pt)
                let right = grp.textX - strip.camera(group: gi) + grp.textWidth
                let room = w - 36 - right
                if room < worst { worst = room; worstName = "\(j.title) \(grp.diagram.rawValue)" }
                // and clear of the next diagram when the next diagram is in view
                if gi + 1 < strip.groups.count, grp.textX + grp.textWidth > strip.groups[gi + 1].x - 6 { worst = -1; worstName = "overlaps the next diagram" }
            }
            let f = AnatomyArt.finishLayout(j, layout: layout)
            let widest = f.lines.map { AnatomyArt.width($0, f.font) }.max() ?? 0
            let title = f.titleAbove ? AnatomyArt.width(AnatomyArt.finishTitle, AnatomyArt.finishFont) : 0
            if f.lineX + widest > w - 6 || f.textX + title > w - 6 || f.font.pointSize < 7 { finishOK = false }
            finishInfo.append("\(j.key) \(f.lines.count)×\(f.font.pointSize)\(f.badge ? "" : " no badge")")
        }
        check("at \(Int(w)) pt: every stop's name and fact fit beside its diagram, clear of the fade", worst >= 0,
              String(format: "(tightest: %.0f pt to spare, %@)", worst, worstName))
        check("at \(Int(w)) pt: the finish card's recap fits (one line, or two beside the title), at 7 pt or more", finishOK, "(\(finishInfo.joined(separator: ", ")))")
        var tilesOK = true, names: [String] = []
        for i in 0..<journeys.count {
            let r = layout.tileRect(i)
            let tx = r.minX + AnatomyArt.iconBox(r) + 1, room = r.maxX - tx - 3
            let (s, f) = AnatomyArt.tileLabel(journeys[i], room: room)
            let sub = AnatomyArt.tileSub(journeys[i], done: true, room: room)
            if AnatomyArt.width(s, f) > room || AnatomyArt.width(sub, AnatomyArt.subFont) > room || f.pointSize < 7.5 { tilesOK = false }
            names.append("\(s)@\(f.pointSize)")
        }
        check("at \(Int(w)) pt: every tile's name and line fit (\(String(format: "%.0f", layout.tileWidth)) pt tiles)", tilesOK, "(\(names.joined(separator: ", ")))")
    }
    print("  fonts: names \(AnatomyArt.nameFont.pointSize) pt semibold, facts \(AnatomyArt.factFont.pointSize) pt, captions \(AnatomyArt.captionFont.pointSize) pt")
}

// ============================================================ 2. navigation on a simulated clock
print("\n2. navigation (virtual clock):")
do {
    let r = Rig()
    _ = r.pixels()
    check("drawing logs \"anatomy: open\" once, with the size it drew at", r.logs == ["anatomy: open, drawn at 988 x 30 pt"], "(\(r.logs))")
    _ = r.pixels()
    check("...and only once", r.logs.count == 1)
    check("the home screen: no timer at all", !r.view.isTicking)
    r.run(30)
    check("30 s on the home screen: not a single frame", r.ticks == 0)
    r.tapTile(0)
    check("a tile: it flashes (frames run)", r.view.isTicking && r.m.screen == .home && r.m.flashTile == 0)
    r.run(AnatomyModel.flashTime + 0.05)
    check("after the flash the journey starts (logged) and the traveller glides in", r.m.screen == .journey && r.m.target == 0
          && r.logs.last == "anatomy: circulation started" && r.view.isTicking, "(\(r.logs.last ?? ""))")
    r.run(AnatomyModel.glideTime + 0.1)
    check("it reaches stop 1 (a light haptic), then no timer", r.m.position(at: r.clock) == 0 && !r.view.isTicking
          && r.haptics.count == 1 && r.haptics[0].firm == false)
    var before = r.ticks
    r.run(60)
    check("a minute reading stop 1: not a single frame", r.ticks == before)
    let t0 = r.clock
    r.tapScene()
    check("a tap anywhere: heading for stop 2", r.m.target == 1 && r.view.isTicking)
    var positions: [Double] = []
    before = r.ticks
    r.run(1.0) { positions.append(r.m.position(at: r.clock)) }
    let frames = r.ticks - before
    let arrivedAt = r.haptics.last!.at - t0
    let wantFrames = Int((AnatomyModel.glideTime * AnatomyView.fps).rounded())
    check("the glide takes 0.6 s at \(Int(AnatomyView.fps)) fps (\(wantFrames)-\(wantFrames + 1) frames), moves only forward, then stops",
          frames >= wantFrames && frames <= wantFrames + 2
          && positions == positions.sorted() && abs(arrivedAt - 0.6) < 0.04 && !r.view.isTicking,
          String(format: "(%d frames, arrived after %.2f s)", frames, arrivedAt))
    check("one light haptic per stop reached", r.haptics.count == 2 && !r.haptics.contains { $0.firm })
    // taps during a glide: each one heads one stop further, from wherever the traveller is
    r.tapScene(); r.run(0.2); let mid = r.m.position(at: r.clock); r.tapScene()
    r.run(1)
    check("a tap mid-glide heads on from where it is, one stop further", r.m.target == 3 && mid > 1 && mid < 2
          && r.m.position(at: r.clock) == 3, String(format: "(at %.2f when tapped)", mid))
    // ‹ in a journey: back to the tiles, logged; ‹ on the tiles: onExit
    r.back()
    check("‹ in a journey: back to the tiles (logged where she left), no timer", r.m.screen == .home && r.exits == 0 && !r.view.isTicking
          && r.logs.last == "anatomy: circulation left at stop 4 of 16", "(\(r.logs.last ?? ""))")
    r.back()
    check("‹ on the tiles: onExit", r.exits == 1 && r.logs.last == "anatomy: exit")
    // a tap on the mini map on the home screen does nothing
    let mapTap = Rig(); mapTap.view.tap(atX: mapTap.layout.map.midX)
    check("a tap on the mini map (home) does nothing", mapTap.m.screen == .home && !mapTap.view.isTicking && mapTap.m.flashTile == nil)
    // the whole of every journey, to the finish
    var allOK = true, details: [String] = []
    for (i, j) in journeys.enumerated() {
        let q = Rig()
        q.open(i)
        for _ in 1..<j.stops.count { q.next() }
        let atLast = q.m.position(at: q.clock) == Double(j.stops.count - 1)
        q.tapScene()
        q.run(AnatomyModel.glideTime + 0.05)
        let completeLogged = q.logs.contains("anatomy: \(j.key) complete")
        let firm = q.haptics.last?.firm == true
        let light = q.haptics.filter { !$0.firm }.count
        q.run(AnatomyModel.cheerTime + 0.1)
        let still = !q.view.isTicking
        q.tapScene()
        let home = q.m.screen == .home
        let saved = Set(q.view.defaults.stringArray(forKey: AnatomyView.doneKey) ?? []).contains(j.key)
        let ok = atLast && completeLogged && firm && light == j.stops.count && still && home && saved
        if !ok { allOK = false; details.append("\(j.key): last \(atLast) logged \(completeLogged) firm \(firm) light \(light) still \(still) home \(home) saved \(saved)") }
    }
    check("every journey runs to its finish: \"<journey> complete\" logged, a firm haptic, one light haptic per stop, the cheer stops, a tap goes home, remembered as explored",
          allOK, details.joined(separator: "; "))
    // the finish's guard: a tap right after arriving is a leftover
    let f = Rig(); f.open(3)
    for _ in 1..<f.m.stopCount { f.next() }
    f.tapScene(); f.run(AnatomyModel.glideTime + 0.1)
    f.tapScene()
    check("a tap just after the finish arrives is ignored (no accidental skip)", f.m.screen == .journey && f.m.atFinish)
    check("the log for a whole journey: started, complete; nothing per stop", f.logs.filter { $0.hasPrefix("anatomy: reflex") } == ["anatomy: reflex started", "anatomy: reflex complete"],
          "(\(f.logs))")
    f.back()
    check("‹ at the finish: back to the tiles (no 'left at' line)", f.m.screen == .home && !f.logs.contains { $0.contains("left at") })
    // the tile remembers: ✓ explored
    check("an explored journey's tile says so", AnatomyArt.tileSub(journeys[3], done: f.view.done.contains("reflex"), room: 200) == "✓ explored")
    // paused: no timer; a stray tick moves nothing; back on screen mid-glide, it is simply there (no stale haptic)
    let p = Rig(); p.open(1); p.tapScene(); p.run(0.2)
    let hBefore = p.haptics.count
    p.view.paused = true
    check("paused mid-glide: no timer at all", !p.view.isTicking)
    let c0 = p.m.clock
    p.clock += 30; p.view.tick()
    check("a stray tick while paused moves nothing", p.m.clock == c0)
    p.view.paused = false
    check("back on screen: at the stop, still, no stale haptic", p.m.position(at: p.clock) == 1 && !p.view.isTicking && p.haptics.count == hBefore)
    let q = Rig(); q.tapTile(2); q.view.paused = true
    check("paused during a tile's flash: no timer", !q.view.isTicking)
    q.clock += 5; q.view.paused = false
    check("back on screen: the journey opens and glides in", q.m.screen == .journey && q.m.journey == 2 && q.view.isTicking)
    q.run(1)
    check("...and settles", !q.view.isTicking && q.m.position(at: q.clock) == 0)
    let z = Rig(); z.open(0); z.view.paused = true; z.tapScene()
    check("a tap on a paused view un-pauses it (it can never freeze)", !z.view.paused && z.view.isTicking && z.m.target == 1)
    check("every tap reached onTouch", r.touches == 6, "(\(r.touches) taps)")
    // reset() (the host putting it away) goes back to the tiles with no timer
    let rs = Rig(); rs.open(4); rs.tapScene(); rs.view.reset()
    check("reset(): the tiles, no timer", rs.m.screen == .home && !rs.view.isTicking)

    // time-based, not frame-based: the same glide ticked at 30, 60 and 120 fps arrives at the same moment, passes the
    // same place at the same time, and any moment of it is the very same picture (60 fps: smoother, never faster)
    var arrivals: [Double] = [], frameCounts: [Int] = [], pics: [NSBitmapImageRep] = [], at03: [Double] = []
    for fps in [30.0, 60, 120] {
        let g = Rig(); g.fps = fps
        g.open(0)
        let t0 = g.clock, h0 = g.haptics.count, k0 = g.ticks
        g.tapScene()
        g.run(0.3); at03.append(g.m.position(at: g.clock)); pics.append(g.pixels())
        g.run(0.7)
        arrivals.append(g.haptics.count == h0 + 1 ? g.haptics.last!.at - t0 : -1)
        frameCounts.append(g.ticks - k0)
    }
    let picDiff = pics.dropFirst().map { b -> Int in
        var d = 0
        for k in 0..<(b.bytesPerRow * b.pixelsHigh) { d = max(d, abs(Int(b.bitmapData![k]) - Int(pics[0].bitmapData![k]))) }
        return d }.max() ?? 99
    check("the glide is time-based: at 30, 60 and 120 fps it arrives after 0.6 s (within a frame), with ~18 / ~36 / ~72 frames",
          arrivals.allSatisfy { $0 >= 0.6 - 1e-9 && $0 < 0.6 + 1.0 / 30 + 1e-9 } && frameCounts[1] >= 2 * frameCounts[0] - 2 && frameCounts[2] >= 2 * frameCounts[1] - 2,
          "(arrived after \(arrivals.map { String(format: "%.3f", $0) }.joined(separator: " / ")) s; \(frameCounts.map(String.init).joined(separator: " / ")) frames)")
    check("...and 0.3 s in it is at the same place, the same picture, at every rate", at03.allSatisfy { abs($0 - at03[0]) < 1e-9 } && picDiff == 0,
          String(format: "(at stop %.4f; max channel difference %d)", at03[0], picDiff))
    if AnatomyView.fps != 60 {
        print("  NOTE: AnatomyView.fps is \(Int(AnatomyView.fps)): its frame timer is in src/AnatomyView.swift, outside this pass's files."
              + " The glide is proven time-based at 60 fps above, so setting that one constant to 60 makes it smoother, never faster.")
    }
}

// ============================================================ 3. where a tap lands
print("\n3. where a tap lands:")
for w in [988, 572, 1000] as [CGFloat] {
    let L = AnatomyLayout(width: w)
    var ok = true
    var x: CGFloat = 0
    var runs: [(String, CGFloat, CGFloat)] = []
    while x < w {
        let home = L.target(at: x, on: .home), journey = L.target(at: x, on: .journey)
        if (x < 28) != (home == .back) || (x < 28) != (journey == .back) { ok = false }
        if x >= 28 && journey != .scene { ok = false }
        if x >= 28 && x < L.scene.minX - 1 && home != .nothing { ok = false }
        for i in 0..<L.tileCount where L.tileRect(i).minX <= x && x < L.tileRect(i).maxX && home != .tile(i) { ok = false }
        let name: String
        switch home { case .back: name = "‹"; case .nothing: name = "map"; case .tile(let i): name = journeys[i].shortTitle; case .scene: name = "?" }
        if let last = runs.last, last.0 == name { runs[runs.count - 1].2 = x + 0.5 } else { runs.append((name, x, x + 0.5)) }
        x += 0.5
    }
    print("  \(Int(w)) pt, home: " + runs.map { "\($0.0) \(Int($0.1))-\(Int($0.2))" }.joined(separator: ", "))
    check("at \(Int(w)) pt: ‹ is x < 28 on both screens; the map is no tile; each tile's rect picks it; in a journey every other x is \"next\"",
          ok && runs.count == 2 + L.tileCount, String(format: "(tiles %.0f pt wide)", L.tileWidth))
}
check("at 572 pt every tile is still a finger-sized target", AnatomyLayout(width: 572).tileWidth >= 48, String(format: "(%.0f pt)", AnatomyLayout(width: 572).tileWidth))
do {
    // the real path: the release event's position, converted into the view (it sits 8 pt into the bar)
    let win = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 1004, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
    let v = AnatomyView()
    v.log = { _ in }
    v.frame = NSRect(x: 8, y: 0, width: 988, height: 30)
    win.contentView?.addSubview(v)
    var ok = true
    for target in [3.0, 140.0, 520.0, 981.0] as [CGFloat] {
        for type in [NSEvent.EventType.leftMouseUp, .leftMouseDown] {
            let ev = NSEvent.mouseEvent(with: type, location: NSPoint(x: 8 + target, y: 15), modifierFlags: [], timestamp: 0,
                                        windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)
            if AnatomyView.x(of: ev, in: v) != target { ok = false }
        }
    }
    let other = NSWindow(contentRect: NSRect(x: -4000, y: -3000, width: 100, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
    let foreign = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: 50, y: 15), modifierFlags: [], timestamp: 0,
                                     windowNumber: other.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)
    check("a release (or press) event's x is converted into the view; another window's gives none",
          ok && AnatomyView.x(of: foreign, in: v) == nil && AnatomyView.x(of: nil, in: v) == nil)
    // a journey tap without a position still means "next"; on the tiles it picks nothing
    let r = Rig(); r.view.tap(atX: nil)
    check("a tap with no position on the tiles picks nothing", r.m.screen == .home && r.m.flashTile == nil)
    r.open(0); r.view.tap(atX: nil)
    check("...and in a journey still means the next stop", r.m.target == 1)
    // widened mid-journey (the host fits it to the bar): taps follow the new bounds
    let n = Rig(width: 572); n.tapTile(5); n.run(1)
    n.view.frame = NSRect(x: 0, y: 0, width: 988, height: 30)
    n.view.tap(atX: 20)
    check("resized from 572 to 988 pt: the ‹ still works", n.m.screen == .home)
}

// ============================================================ 4. the wiring, exactly as the app builds it
print("\n4. the wiring:")
do {
    let v = AnatomyView()
    check("AnatomyView() can take taps (tapViewWiringProblem)", tapViewWiringProblem(v) == nil, tapViewWiringProblem(v) ?? "")
    check("AnatomyView() is a BarGame the host can use", (v as BarGameView).framesDrawn == 0 && v.frame.size == NSSize(width: 988, height: 30)
          && v.action == NSSelectorFromString("tapped") && v.target === v && v.isFlipped)
    let plain = NSButton()
    check("the check still catches an unwired button (v1.38's Heartbeat)", tapViewWiringProblem(plain) != nil, tapViewWiringProblem(plain) ?? "")
    v.log = { _ in }
    v.performClick(nil)
    check("a click through the button's own action reaches it (onTouch)", { var n = 0; let w = AnatomyView(); w.log = { _ in }; w.onTouch = { n += 1 }; w.performClick(nil); return n == 1 }())
}

// ============================================================ 5. hosts and cost
print("\n5. hosts and frame cost:")
/// Moments across journeys (for the host comparison and the cost).
func moments(width: CGFloat) -> [(String, Rig)] {
    var out: [(String, Rig)] = []
    let h = Rig(width: width); out.append(("home", h))
    for (i, k) in [(0, 0), (0, 6), (1, 3), (2, 7), (3, 4), (4, 5), (5, 9), (6, 4), (7, 2)] {
        let r = Rig(width: width); r.open(i)
        for _ in 0..<k { r.next() }
        out.append(("\(journeys[i].key) stop \(k + 1)", r))
    }
    let g = Rig(width: width); g.open(0); g.tapScene(); g.run(0.3)
    out.append(("circulation mid-glide", g))
    let f = Rig(width: width); f.open(3); for _ in 1..<f.m.stopCount { f.next() }; f.tapScene(); f.run(AnatomyModel.glideTime + 0.3)
    out.append(("reflex finish (cheer)", f))
    return out
}
do {
    var worst = 0, diffCount = 0
    var apartMin = 999.0
    for w in [988, 572] as [CGFloat] {
        for (_, r) in moments(width: w) {
            let a = r.pixels(flipped: false), b = r.pixels(flipped: true)
            let len = a.bytesPerRow * a.pixelsHigh
            var maxD = 0, count = 0
            for k in 0..<len { let d = abs(Int(a.bitmapData![k]) - Int(b.bitmapData![k])); if d > 0 { count += 1; maxD = max(maxD, d) } }
            worst = max(worst, maxD); diffCount = max(diffCount, count)
            // and how far the picture is from its upside-down self (what a wrong-way draw would look like)
            var tot = 0.0
            let h = b.pixelsHigh, rowB = b.bytesPerRow
            for y in 0..<h { for x in 0..<rowB { tot += abs(Double(b.bitmapData![y * rowB + x]) - Double(b.bitmapData![(h - 1 - y) * rowB + x])) } }
            apartMin = min(apartMin, tot / Double(len))
        }
    }
    check("flipped and unflipped hosts draw identical pixels (home, stops of every journey, a glide, the finish; 988 and 572 pt)",
          worst == 0, "(max channel difference \(worst), \(diffCount) bytes)")
    check("...and no picture looks the same upside down (the check would see a flip)", apartMin > 3, String(format: "(closest: %.1f mean difference)", apartMin))

    var costs: [Double] = []
    for (_, r) in moments(width: 988) {
        var ts: [Double] = []
        for _ in 0..<12 { let t0 = CACurrentMediaTime(); _ = r.pixels(); ts.append((CACurrentMediaTime() - t0) * 1000) }
        ts.sort(); costs.append(ts[ts.count / 2])
    }
    let worstCost = costs.max() ?? 0
    print(String(format: "  a frame at 2x, 988 pt (bitmap): median of moments %.2f ms, worst %.2f ms -> %.1f%% of a core at 60 fps while gliding",
                 costs.sorted()[costs.count / 2], worstCost, worstCost * 60 / 10))
    check("a frame fits the 60 fps budget, under 5 ms (frames run only during a 0.6 s glide)", worstCost < 5, String(format: "(%.2f ms)", worstCost))

    // the bar's way: a layer-backed window, drawn by Core Animation
    func measureLayer(_ make: () -> Rig) -> (Double, Double) {
        let r = make()
        let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 988, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
        root.wantsLayer = true
        win.contentView = root
        r.view.frame = root.bounds
        root.addSubview(r.view)
        win.orderFrontRegardless()
        r.view.needsDisplay = true; r.view.displayIfNeeded(); CATransaction.flush()
        var times: [Double] = []
        for _ in 0..<30 {
            r.view.needsDisplay = true
            let t0 = CACurrentMediaTime()
            r.view.displayIfNeeded(); CATransaction.flush()
            times.append((CACurrentMediaTime() - t0) * 1000)
        }
        times.sort()
        win.orderOut(nil)
        return (times[times.count / 2], times.last!)
    }
    let layerHome = measureLayer { Rig() }
    let layerVision = measureLayer { let r = Rig(); r.open(5); for _ in 0..<10 { r.next() }; return r }
    let layerGlide = measureLayer { let r = Rig(); r.open(0); r.tapScene(); r.run(0.3); return r }
    let layerWorst = max(layerHome.0, layerVision.0, layerGlide.0)
    print(String(format: "  through a layer-backed window: home %.2f ms (worst %.2f), vision's pathway %.2f ms (worst %.2f), circulation mid-glide %.2f ms (worst %.2f) -> %.1f%% of a core at 60 fps",
                 layerHome.0, layerHome.1, layerVision.0, layerVision.1, layerGlide.0, layerGlide.1, layerWorst * 60 / 10))
    check("through a layer-backed window too, a frame fits the 60 fps budget (under 5 ms)", layerWorst < 5, String(format: "(%.2f ms)", layerWorst))
    let fps = AnatomyView.fps
    let glideFrames = Int((AnatomyModel.glideTime * fps).rounded())
    print(String(format: "  frames: ~%d per stop (a 0.6 s glide at %d fps), %d for a tile's flash, %d for the finish's cheer; none while she reads",
                 glideFrames, Int(fps), Int((AnatomyModel.flashTime * fps).rounded()) + 1, Int(AnatomyModel.cheerTime * fps)))
}

// ============================================================ 6. stills at real size
print("\n6. stills:")
do {
    // nothing pokes out: every picture is inside the bar by construction (the view clips), so check instead that the
    // traveller never leaves the bar's 30 pt (its top and bottom while it hops)
    var lowest: CGFloat = 99, highest: CGFloat = -99
    for j in journeys {
        let strip = AnatomyStrip(j, layout: AnatomyLayout(width: 988))
        for k in -1...j.stops.count {
            let p = AnatomyArt.travellerCentre(strip.point(k))
            let r = AnatomyArt.travellerRadius * 1.25
            lowest = min(lowest, p.y - r); highest = max(highest, p.y + r)
        }
    }
    check("the traveller stays inside the bar and above the route line (its hop is clamped too)", lowest >= 0 && highest < AnatomyLayout(width: 988).trackY - 0.3, String(format: "(from y %.1f to %.1f)", lowest, highest))

    // home + a tour at 988, the same at 572 (real pixels)
    var tour: [(String, NSBitmapImageRep)] = []
    let home = Rig(); tour.append(("home: the body on the exam table, a tile per journey (988 pt)", home.pixels()))
    let explored = Rig(); explored.view.defaults.set(["circulation", "vision"], forKey: AnatomyView.doneKey); explored.view.defaults = explored.view.defaults
    tour.append(("home after finishing Circulation and Vision (988 pt)", explored.pixels()))
    let flash = Rig(); flash.tapTile(2); flash.run(0.07)
    tour.append(("picking Breathing: the tile flashes", flash.pixels()))
    for (i, k, note) in [(0, 0, "Circulation, stop 1: the venae cavae"), (0, 1, "Circulation, stop 2: the right atrium"),
                         (0, 6, "Circulation, stop 7: the lungs, the cell turns red"), (0, 10, "Circulation, stop 11: the left ventricle"),
                         (1, 3, "Digestion, stop 4: the stomach"), (2, 4, "Breathing, stop 5: the main bronchi"),
                         (3, 4, "Reflex arc, stop 5: the synapse in the cord"), (4, 5, "Nephron, stop 6: the loop of Henle"),
                         (5, 9, "Vision, stop 10: the optic chiasm"), (6, 3, "Hearing, stop 4: the malleus"), (7, 6, "Motor, stop 7: the decussation")] {
        let r = Rig(); r.open(i); for _ in 0..<k { r.next() }
        tour.append((note, r.pixels()))
    }
    let g = Rig(); g.open(0); for _ in 0..<5 { g.next() }; g.tapScene(); g.run(0.3)
    tour.append(("Circulation mid-glide: to the lungs, the strip slides", g.pixels()))
    let fin = Rig(); fin.open(0); for _ in 1..<fin.m.stopCount { fin.next() }; fin.tapScene(); fin.run(0.75)
    tour.append(("Circulation complete: the cheer", fin.pixels()))
    fin.run(2)
    tour.append(("Circulation complete: the route in short", fin.pixels()))
    save(sheet(tour), outPath)
    save(sheet(Array(tour.prefix(6)), magnify: 3, crop: 560), path("zoom"))

    // every stop of every journey at 988, and a selection at 572
    var all988: [(String, NSBitmapImageRep)] = []
    for (i, j) in journeys.enumerated() {
        let r = Rig(); r.open(i)
        for k in 0..<j.stops.count {
            if k > 0 { r.next() }
            all988.append(("\(j.title) \(k + 1)/\(j.stops.count): \(j.stops[k].name)", r.pixels()))
        }
        r.tapScene(); r.run(3)
        all988.append(("\(j.title): complete", r.pixels()))
    }
    save(sheet(all988), path("journeys-988"))
    var all572: [(String, NSBitmapImageRep)] = [("home (572 pt)", Rig(width: 572).pixels())]
    for (i, j) in journeys.enumerated() {
        let r = Rig(width: 572); r.open(i)
        let pick = Set([0, j.stops.count / 2, j.stops.count - 1])
        for k in 0..<j.stops.count {
            if k > 0 { r.next() }
            if pick.contains(k) { all572.append(("\(j.title) \(k + 1)/\(j.stops.count): \(j.stops[k].name) (572 pt)", r.pixels())) }
        }
        r.tapScene(); r.run(3)
        all572.append(("\(j.title): complete (572 pt)", r.pixels()))
    }
    save(sheet(all572), path("journeys-572"))

    // every diagram with each part lit, magnified 4x (8 px a point): the art reviewed at a size a person can judge.
    // One row per diagram and lit part count up to 6 a row; a few diagrams a file (-diagrams-1.png ...).
    var diag: [(String, NSBitmapImageRep)] = []
    func diagramRow(_ d: Diagram, parts: [Int?]) -> NSBitmapImageRep {
        let w = AnatomyDiagrams.width(d)
        let cell = w + 8
        let (b, gc) = newSheet(Int(cell * CGFloat(parts.count) * 2), 60)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = gc
        drawTopDown(gc, origin: .zero, scale: 2, height: 30) {
            AnatomyArt.bg.setFill(); NSRect(x: 0, y: 0, width: cell * CGFloat(parts.count), height: 30).fill()
            for (k, lit) in parts.enumerated() {
                AnatomyDiagrams.draw(d, lit: lit, mute: lit == nil ? 0 : 0.38, at: CGPoint(x: CGFloat(k) * cell + 4, y: 2))
                if let lit {
                    let a = AnatomyDiagrams.anchor(d, lit)
                    let look = journeys.lazy.flatMap { $0.stops }.first { $0.diagram == d && $0.part == lit }?.look ?? .signal
                    AnatomyArt.drawTraveller(look, AnatomyArt.lookColor(look), at: AnatomyArt.travellerCentre(CGPoint(x: CGFloat(k) * cell + 4 + a.x, y: 2 + a.y)), happy: true)
                }
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        return b
    }
    var files = 0
    func flush() {
        guard !diag.isEmpty else { return }
        files += 1
        save(sheet(diag, magnify: 4), path("diagrams-\(files)"))
        diag = []
    }
    for (n, d) in Diagram.allCases.enumerated() {
        let all: [Int?] = [nil] + Array(0..<AnatomyDiagrams.partCount(d))
        for start in stride(from: 0, to: all.count, by: 6) {
            diag.append(("\(d.rawValue) " + (start == 0 ? "(unlit, then each part lit)" : "(more parts)"), diagramRow(d, parts: Array(all[start..<min(start + 6, all.count)]))))
        }
        if n % 3 == 2 { flush() }
    }
    flush()
    print("  wrote \(outPath), -zoom.png, -journeys-988.png (\(all988.count) bars), -journeys-572.png (\(all572.count)), -diagrams-1...\(files).png")
}

// ============================================================ 7. a GIF of Circulation
do {
    var frames: [(CGImage, Double)] = []
    let r = Rig()
    let grab: () -> Void = { frames.append((r.pixels().cgImage!, r.clock)) }
    grab(); r.run(0.8); grab()
    r.tapTile(0)
    r.run(AnatomyModel.flashTime + AnatomyModel.glideTime + 0.1, onFrame: grab)
    for _ in 1..<r.m.stopCount {
        r.run(1.3); grab()
        r.tapScene(); r.run(AnatomyModel.glideTime + 0.1, onFrame: grab)
    }
    r.run(1.3); grab()
    r.tapScene(); r.run(AnatomyModel.glideTime + AnatomyModel.cheerTime + 0.2, onFrame: grab)
    r.run(2.5); grab()
    let gif = path("circulation", "gif")
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: gif) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    var written = 0
    let first = frames[0].1
    for (k, (img, t)) in frames.enumerated() {
        let nextT = k + 1 < frames.count ? frames[k + 1].1 : t + 1.5
        let cs = max(2, Int(((nextT - first) * 100).rounded()) - written)
        written += cs
        CGImageDestinationAddImage(dest, img, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: Double(cs) / 100,
                                                                                        kCGImagePropertyGIFUnclampedDelayTime as String: Double(cs) / 100]] as CFDictionary)
    }
    CGImageDestinationFinalize(dest)
    let size = (try? FileManager.default.attributesOfItem(atPath: gif)[.size] as? Int) ?? 0
    print(String(format: "  GIF: %d frames, %.1f s of journey, %.1f MB -> %@", frames.count, Double(written) / 100, Double(size) / 1e6, gif))
}

UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED"))
if failures > 0 { exit(1) }
