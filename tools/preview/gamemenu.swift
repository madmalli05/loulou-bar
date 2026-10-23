import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared

// The game menu (🎮), proved offscreen: which tile every tap picks at the widths her bar can give it, every name
// fitting its tile, the NEW badge inside its tile, both hosts drawing the same pixels, a pick flashing once and
// opening exactly one game, nothing ticking while the menu just sits there, and stills of each state at real size.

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
/// A view drawn the way the bar draws it: through its own draw(), in a host that is flipped or not.
func renderView(_ v: NSView, flipped: Bool) -> NSBitmapImageRep {
    let W = v.bounds.width, H = v.bounds.height
    let (rep, g) = newSheet(Int(W * 2), Int(H * 2))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor.black.setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    let cg = g.cgContext
    cg.saveGState()
    cg.scaleBy(x: 2, y: 2)
    if flipped { cg.translateBy(x: 0, y: H); cg.scaleBy(x: 1, y: -1) }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: flipped)
    v.draw(v.bounds)
    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}
func samePixels(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Bool {
    guard a.pixelsWide == b.pixelsWide, a.pixelsHigh == b.pixelsHigh, let pa = a.bitmapData, let pb = b.bitmapData else { return false }
    return memcmp(pa, pb, a.bytesPerRow * a.pixelsHigh) == 0
}
func savePNG(_ rep: NSBitmapImageRep, _ path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
/// Nearest-neighbour magnification, to judge the real-size pixels.
func magnify(_ rep: NSBitmapImageRep, _ k: Int) -> NSBitmapImageRep {
    let (out, g) = newSheet(rep.pixelsWide * k, rep.pixelsHigh * k)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    g.imageInterpolation = .none
    rep.draw(in: NSRect(x: 0, y: 0, width: out.pixelsWide, height: out.pixelsHigh), from: .zero, operation: .copy,
             fraction: 1, respectFlipped: false, hints: [.interpolation: NSNumber(value: NSImageInterpolation.none.rawValue)])
    NSGraphicsContext.restoreGraphicsState()
    return out
}

let outPath = CommandLine.arguments[1]
let outDir = (outPath as NSString).deletingLastPathComponent
let widths: [CGFloat] = [374, 402]
let n = GameKind.games.count

// ============================================================ 1. which tile a tap picks
print("1. taps")
for W in widths {
    var ok = true, detail = ""
    for i in 0..<n {
        let r = GameMenuArt.tileRect(i, width: W, count: n)
        for x in [r.minX + 1, r.midX, r.maxX - 1] where GameMenuArt.tile(at: x, width: W, count: n) != i {
            ok = false; detail += " x=\(Int(x))->\(GameMenuArt.tile(at: x, width: W, count: n)) (want \(i))"
        }
        if i < n - 1 {
            let gapX = r.maxX + GameMenuArt.gap / 2
            if GameMenuArt.tile(at: gapX, width: W, count: n) != i { ok = false; detail += " gap after \(i)" }
        }
        if r.maxX > W + 0.01 || r.minX < 0 { ok = false; detail += " tile \(i) outside the view" }
        if r.width < 60 { ok = false; detail += " tile \(i) only \(Int(r.width)) pt wide" }
    }
    check("every tile's own taps pick it at \(Int(W)) pt", ok, detail)
    check("taps past the ends go to the end tiles at \(Int(W)) pt",
          GameMenuArt.tile(at: -6, width: W, count: n) == 0 && GameMenuArt.tile(at: W + 6, width: W, count: n) == n - 1)
}

// ============================================================ 2. the words fit
print("2. names")
for W in widths {
    var ok = true, detail = ""
    for shelf in [GameKind.games, GameKind.explore] { let n = shelf.count; for (i, k) in shelf.enumerated() {
        let r = GameMenuArt.tileRect(i, width: W, count: n)
        let textX = r.minX + GameMenuArt.iconBox + 1
        let room = r.maxX - textX - 3
        let (label, f) = GameMenuArt.tileLabel(k, room: room)
        let w = (label as NSString).size(withAttributes: [.font: f]).width
        detail += " \(label)=\(String(format: "%.1f", f.pointSize))pt"
        if w > room + 0.01 { ok = false; detail += "(OVER by \(String(format: "%.1f", w - room)))" }
        for p in ["best 9999", "level 20", "round 15"] {
            let pw = (p as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 7.5, weight: .medium)]).width
            if pw > room { ok = false; detail += " '\(p)' over" }
        }
        let bf = NSFont.systemFont(ofSize: 6.5, weight: .heavy)
        let pillRight = textX + ("NEW" as NSString).size(withAttributes: [.font: bf]).width + 7 + 4 + 2.6
        if pillRight > r.maxX - 1 { ok = false; detail += " NEW badge over" }
    } }
    check("names, scores and the NEW badge fit their tiles at \(Int(W)) pt", ok, detail)
}

// ============================================================ 2b. every full-bar game built exactly as the app builds it
print("2b. wiring")
do {
    var ok = true, detail = ""
    for k in GameKind.allCases where k.isBuilt {
        guard let v = k.makeView() else { ok = false; detail += " \(k.key): no view"; continue }
        if let p = gameWiringProblem(v) { ok = false; detail += " \(k.key): \(p)" } else { detail += " \(k.key) ok" }
        if !v.wantsLayer { ok = false; detail += " (\(k.key) has no layer)" }
    }
    check("every full-bar game, made by makeView() as the app does, can take taps", ok, detail)
    // the trap itself, so the check keeps meaning something: a button built through the plain init() it inherits
    final class Unwired: NSButton, BarGame {
        var paused = false; var onExit: (() -> Void)?; var onTouch: (() -> Void)?; var onHaptic: ((Bool) -> Void)?
        var framesDrawn = 0
        convenience init(defaults: UserDefaults = .standard) { self.init(frame: .zero); target = self; action = #selector(go); isBordered = false }
        @objc func go() {}
    }
    check("the check catches a view built through the inherited init() (v1.38's Heartbeat)", gameWiringProblem(Unwired()) != nil,
          gameWiringProblem(Unwired()) ?? "missed it")
}

// ============================================================ 3. states
func state(new: Bool, last: GameKind? = nil, pressed: Int? = nil, flash: CGFloat = 0) -> GameMenuState {
    let progress: [GameKind: String] = [.mugRun: "best 23", .germs: "best 340", .ambulance: "best 2410",
                                        .labSort: "level 6", .memory: "round 9"]
    return GameMenuState(tiles: GameKind.games.map {
        GameMenuState.Tile(kind: $0, progress: (new && $0 != .mugRun) ? nil : progress[$0], isNew: new && $0 != .mugRun)
    }, last: last, pressed: pressed, flash: flash)
}
let firstLook = state(new: true, last: .mugRun)
let played = state(new: false, last: .germs)
let picking = state(new: false, last: .germs, pressed: 2, flash: 0.5)
var noScore = state(new: false)
noScore.tiles[2].progress = nil

// ============================================================ 4. both hosts
print("3. both hosts")
for W in widths {
    var same = true
    for s in [firstLook, played, picking, noScore] {
        let v = GameMenuView()
        v.frame = NSRect(x: 0, y: 0, width: W, height: 30)
        v.shown = s
        if !samePixels(renderView(v, flipped: true), renderView(v, flipped: false)) { same = false }
    }
    check("flipped and unflipped hosts draw identical pixels at \(Int(W)) pt", same)
}
let back = GameBackButton()
check("the back button draws the same in both hosts", samePixels(renderView(back, flipped: true), renderView(back, flipped: false)))

// ============================================================ 5. picking
print("4. picking")
do {
    let v = GameMenuView()
    v.frame = NSRect(x: 0, y: 0, width: 402, height: 30)
    v.shown = played
    var picks: [GameKind] = []
    v.onPick = { picks.append($0) }
    check("no timer while the menu just sits there", v.flashTimer == nil)
    let t0 = CACurrentMediaTime()
    v.pick(at: GameMenuArt.tileRect(1, width: 402, count: n).midX)
    v.pick(at: GameMenuArt.tileRect(3, width: 402, count: n).midX)       // a second tap during the flash
    check("a pick starts the flash", v.flashTimer != nil && v.shown.pressed == 1)
    while CACurrentMediaTime() - t0 < 0.5 { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    check("the flash opens exactly the game tapped, once", picks == [.germs], "\(picks)")
    check("the timer is gone after the flash", v.flashTimer == nil && v.shown.pressed == nil)
}

// ============================================================ 6. frame cost
do {
    let v = GameMenuView()
    v.frame = NSRect(x: 0, y: 0, width: 402, height: 30)
    v.shown = played
    let t0 = CACurrentMediaTime()
    for _ in 0..<200 { _ = renderView(v, flipped: true) }
    let ms = (CACurrentMediaTime() - t0) / 200 * 1000
    print("  a menu frame costs \(String(format: "%.2f", ms)) ms (drawn only when something changes)")
}

// ============================================================ 7. stills at real size (2x pixels) + magnified
let rows: [(String, GameMenuState, CGFloat)] = [
    ("first look: Mug Run has a best, the four new games say NEW (402 pt)", firstLook, 402),
    ("after playing: how far she got; the last game played has the bright rim (402 pt)", played, 402),
    ("picking Lab Sort: the tile flashes for 0.16 s, then the game opens (402 pt)", picking, 402),
    ("played, no score yet on Lab Sort (402 pt)", noScore, 402),
    ("first look at 374 pt (if the bar gives less room)", firstLook, 374),
    ("after playing at 374 pt", played, 374),
]
let pad = 16, labelH = 26
let sheetW = 402 * 2 * 2 + pad * 2
var y = 0
let mugRunRowH = 60 * 2 + labelH
let sheetH = rows.count * (60 * 2 + labelH + pad) + mugRunRowH + pad * 3
let (sheet, sg) = newSheet(sheetW, sheetH)
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = sg
NSColor(white: 0.12, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: sheetW, height: sheetH).fill()
sg.imageInterpolation = .none
var top = sheetH - pad
func put(_ rep: NSBitmapImageRep, _ text: String) {
    top -= labelH
    (text as NSString).draw(at: NSPoint(x: pad, y: top + 6), withAttributes: [
        .font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor(white: 0.85, alpha: 1)])
    let big = magnify(rep, 2)
    top -= big.pixelsHigh
    big.draw(in: NSRect(x: pad, y: top, width: big.pixelsWide, height: big.pixelsHigh))
    top -= pad
}
for (text, s, W) in rows {
    let v = GameMenuView()
    v.frame = NSRect(x: 0, y: 0, width: W, height: 30)
    v.shown = s
    let rep = renderView(v, flipped: true)
    put(rep, text)
    savePNG(rep, "\(outDir)/gamemenu-\(Int(W))-\(rows.firstIndex { $0.0 == text }!).png")
}
// Mug Run as it plays on the menu's bar: the back button, then the game it always was
do {
    let W = GameBackButton.preferredWidth + 2 + MugRunView.preferredWidth
    let (rep, g) = newSheet(Int(W * 2), 60)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor.black.setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    drawTopDown(g, origin: .zero, scale: 2, height: 30) {
        GameMenuArt.drawBack(in: NSRect(x: 0, y: 0, width: GameBackButton.preferredWidth, height: 30))
        MugRunArt.draw(MugRunEngine(width: MugRunView.preferredWidth, best: 23),
                       in: NSRect(x: GameBackButton.preferredWidth + 2, y: 0, width: MugRunView.preferredWidth, height: 30))
    }
    NSGraphicsContext.restoreGraphicsState()
    put(rep, "Mug Run picked: it plays right there, with the ‹ back to the menu on its left")
    savePNG(rep, "\(outDir)/gamemenu-mugrun.png")
}
NSGraphicsContext.restoreGraphicsState()
savePNG(sheet, outPath)
print("sheet: \(outPath)")
print(failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED")
exit(failures == 0 ? 0 : 1)
