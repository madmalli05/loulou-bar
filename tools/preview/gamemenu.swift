import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared

// The game menu (🎮), proved offscreen: when the row spreads and when it becomes a slide, which tile every tap picks
// when spread, the slide's item size and spacing, every name fitting its tile (spread and at the slide's width), the
// NEW badge inside its tile, both hosts drawing the same pixels (the spread row and every slide tile through its item
// view), a slide tile being pixel-for-pixel a spread tile, a pick flashing once and opening exactly one game (both
// paths), the last game played slid into view, nothing ticking while the menu just sits there, and stills of each
// state at real size (the slides through the real NSScrubber, with the system's edge fade).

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
/// How many pixels differ, and by how much at most (0-255, any channel).
func pixelDiff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> (count: Int, worst: Int, at: String) {
    guard a.pixelsWide == b.pixelsWide, a.pixelsHigh == b.pixelsHigh, let pa = a.bitmapData, let pb = b.bitmapData else { return (Int.max, 255, "size") }
    var count = 0, worst = 0, at = ""
    for y in 0..<a.pixelsHigh { for x in 0..<a.pixelsWide {
        var d = 0
        for c in 0..<4 { d = max(d, abs(Int(pa[y * a.bytesPerRow + x * 4 + c]) - Int(pb[y * b.bytesPerRow + x * 4 + c]))) }
        if d > 0 { count += 1; if d > worst { worst = d; at = "(\(x),\(y))" } }
    } }
    return (count, worst, at)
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
let TW = GameMenuView.slideTileWidth, gap = GameMenuArt.gap
/// Every kind there is, games first: the "more games are coming" rows (7 and 9 tiles).
let everything = GameKind.games + GameKind.explore
func f1(_ x: CGFloat) -> String { String(format: "%.1f", x) }

/// A menu built exactly as the app builds it, then given these tiles and this width.
func makeMenu(_ s: GameMenuState, width W: CGFloat) -> GameMenuView {
    let v = GameMenuView()
    v.frame = NSRect(x: 0, y: 0, width: W, height: 30)
    v.shown = s
    return v
}
/// The menu as the bar draws it: the spread row through its button's own draw(); a slide as its item views (made by
/// the menu's data source, the app's path) at the flow layout's places, scrolled by `offset`, clipped to the menu.
func renderMenu(_ v: GameMenuView, flipped: Bool, offset: CGFloat = 0) -> NSBitmapImageRep {
    if !v.slides { return renderView(v.spread, flipped: flipped) }
    let W = v.bounds.width, H = v.bounds.height
    let (rep, g) = newSheet(Int(W * 2), Int(H * 2))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor.black.setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    let cg = g.cgContext
    cg.saveGState()
    cg.scaleBy(x: 2, y: 2)
    cg.clip(to: CGRect(x: 0, y: 0, width: W, height: H))
    for i in 0..<v.numberOfItems(for: v.slide) {
        let x = CGFloat(i) * (TW + gap) - offset
        guard x < W, x + TW > 0 else { continue }
        let item = v.scrubber(v.slide, viewForItemAt: i)
        item.frame = NSRect(x: 0, y: 0, width: TW, height: 30)
        cg.saveGState()
        cg.translateBy(x: x, y: 0)
        if flipped { cg.translateBy(x: 0, y: H); cg.scaleBy(x: 1, y: -1) }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: flipped)
        item.draw(item.bounds)
        cg.restoreGState()
    }
    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}
/// The menu on a real (offscreen) window: the real NSScrubber lays out, scrolls and draws its edge fade.
func onWindow(_ v: GameMenuView) -> NSWindow {
    let w = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: v.bounds.width, height: 30), styleMask: .borderless,
                     backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.contentView = v
    w.orderBack(nil)
    v.layoutSubtreeIfNeeded()
    for _ in 0..<15 { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    return w
}
func cached(_ v: NSView) -> NSBitmapImageRep {
    let (rep, _) = newSheet(Int(v.bounds.width * 2), Int(v.bounds.height * 2))
    rep.size = v.bounds.size
    v.cacheDisplay(in: v.bounds, to: rep)
    return rep
}
/// Where item i really is on the slide (in the scrubber's own coordinates), or nil if it is not on screen.
func placed(_ v: GameMenuView, _ i: Int) -> NSRect? {
    v.slide.itemViewForItem(at: i).map { $0.convert($0.bounds, to: v.slide) }
}
func crop(_ rep: NSBitmapImageRep, x: Int, w: Int) -> NSBitmapImageRep {
    let (out, g) = newSheet(w, rep.pixelsHigh)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    rep.draw(in: NSRect(x: 0, y: 0, width: w, height: rep.pixelsHigh),
             from: NSRect(x: x, y: 0, width: w, height: rep.pixelsHigh), operation: .copy, fraction: 1, respectFlipped: false, hints: nil)
    NSGraphicsContext.restoreGraphicsState()
    return out
}

// ============================================================ states
func state(_ kinds: [GameKind] = GameKind.games, new: Bool, last: GameKind? = nil, pressed: Int? = nil, flash: CGFloat = 0) -> GameMenuState {
    let progress: [GameKind: String] = [.mugRun: "best 23", .germs: "best 340", .ambulance: "best 2410",
                                        .labSort: "level 6", .memory: "round 9", .anatomy: "4 explored"]
    return GameMenuState(tiles: kinds.map {
        GameMenuState.Tile(kind: $0, progress: (new && $0 != .mugRun) ? nil : progress[$0], isNew: new && $0 != .mugRun)
    }, last: last, pressed: pressed, flash: flash)
}
// The "today" illustrative scenarios are pinned to exactly 5 of the games (the row's original, clean-division
// width: 5 x 84 + 4 x 4 = 436 pt), not however many this build happens to have added to GameKind.games since.
let five = Array(GameKind.games.prefix(5))
let firstLook = state(five, new: true, last: .mugRun)
let played = state(five, new: false, last: .germs)
let picking = state(five, new: false, last: .germs, pressed: 2, flash: 0.5)
var noScore = state(five, new: false)
noScore.tiles[2].progress = nil
let today4 = state(Array(GameKind.games.prefix(4)), new: false, last: .labSort)       // her 🎮 today (no --ambulance)
let explore = state(GameKind.explore, new: true, last: nil)
let seven = state(Array(everything.prefix(7)), new: false, last: .germs)
var sevenNew = state(Array(everything.prefix(7)), new: false, last: .memory)
for i in 4..<7 { sevenNew.tiles[i].isNew = true; sevenNew.tiles[i].progress = nil }
let nine = state(everything, new: false, last: .breathe)                            // last played far along the row
/// Wherever .breathe actually sits in `everything` (games first, however many games this build has, then explore).
let breatheIndex = everything.firstIndex(of: .breathe)!
let ninePicking = state(everything, new: false, last: .breathe, pressed: breatheIndex, flash: 0.5)

// ============================================================ 0. when the row slides
print("0. spread or slide")
do {
    var table = ""
    var ok = true
    for W in [374, 402] as [CGFloat] {
        let firstSlide = (1...12).first { GameMenuView.slides(width: W, count: $0) } ?? 0
        table += " \(Int(W)) pt: 1-\(firstSlide - 1) spread, \(firstSlide)+ slide;"
        for c in 1...12 {
            let slides = GameMenuView.slides(width: W, count: c)
            if slides != (c > 1 && GameMenuArt.tileWidth(W, count: c) < GameMenuView.comfortableWidth) { ok = false }
            if slides, CGFloat(c) * TW + CGFloat(c - 1) * gap <= W { ok = false; table += " (\(c) slide with nothing to swipe to)" }
        }
    }
    check("the row slides exactly when a spread tile would be under \(Int(GameMenuView.comfortableWidth)) pt, and then always has more to swipe to", ok, table)
    check("at her 402 pt: 4 tiles spread, 5 spread (\(f1(GameMenuArt.tileWidth(402, count: 5))) pt each), 7 slide",
          !GameMenuView.slides(width: 402, count: 4) && !GameMenuView.slides(width: 402, count: 5) && GameMenuView.slides(width: 402, count: 7))
    check("her shelves today stay spread at 402 pt (games 4, or 5 with --ambulance; explore 4)",
          [4, 5, GameKind.explore.count].allSatisfy { !GameMenuView.slides(width: 402, count: $0) })
    // the real view, as the app builds it
    let v4 = makeMenu(today4, width: 402), v7 = makeMenu(seven, width: 402)
    check("a 4-tile menu shows the spread row and hides the slide", !v4.slides && !v4.spread.isHidden && v4.slide.isHidden)
    check("a 7-tile menu shows the slide and hides the spread row", v7.slides && v7.spread.isHidden && !v7.slide.isHidden)
    let v5 = makeMenu(state(Array(GameKind.games.prefix(5)), new: false), width: 402)
    let at402 = v5.slides
    v5.frame.size.width = 374; let at374 = v5.slides
    v5.frame.size.width = 402; let back = v5.slides
    check("5 tiles: spread at 402 pt, slide when the bar gives only 374, spread again at 402", !at402 && at374 && !back)
    v4.shown = seven; let grew = v4.slides
    v4.shown = today4; let shrank = v4.slides
    check("more tiles on reload turn the spread row into a slide, and back", grew && !shrank)
    let fifth = (402 - 4 * (TW + gap)) / TW
    print("  on 402 pt the slide shows 4 whole tiles and \(Int((fifth * 100).rounded()))% of the fifth (the hint that it goes on)")
}

// ============================================================ 1. which tile a tap picks (the spread row)
print("1. taps on the spread row")
for (W, c) in [(402, 5), (402, 4), (374, 4)] as [(CGFloat, Int)] {
    var ok = true, detail = ""
    for i in 0..<c {
        let r = GameMenuArt.tileRect(i, width: W, count: c)
        for x in [r.minX + 1, r.midX, r.maxX - 1] where GameMenuArt.tile(at: x, width: W, count: c) != i {
            ok = false; detail += " x=\(Int(x))->\(GameMenuArt.tile(at: x, width: W, count: c)) (want \(i))"
        }
        if i < c - 1 {
            let gapX = r.maxX + GameMenuArt.gap / 2
            if GameMenuArt.tile(at: gapX, width: W, count: c) != i { ok = false; detail += " gap after \(i)" }
        }
        if r.maxX > W + 0.01 || r.minX < 0 { ok = false; detail += " tile \(i) outside the view" }
        if r.width < GameMenuView.comfortableWidth - 1 { ok = false; detail += " tile \(i) only \(Int(r.width)) pt wide" }
    }
    check("every tile's own taps pick it, \(c) tiles at \(Int(W)) pt", ok, detail)
    check("taps past the ends go to the end tiles, \(c) tiles at \(Int(W)) pt",
          GameMenuArt.tile(at: -6, width: W, count: c) == 0 && GameMenuArt.tile(at: W + 6, width: W, count: c) == c - 1)
}

// ============================================================ 1b. the slide's shape
print("1b. the slide")
do {
    let v = makeMenu(seven, width: 402)
    let layout = v.slide.scrubberLayout as? NSScrubberFlowLayout
    check("a flow layout of fixed \(Int(TW)) x 30 pt items, \(Int(gap)) pt apart (the spread row's gap)",
          layout?.itemSize == NSSize(width: TW, height: 30) && layout?.itemSpacing == gap,
          "\(layout.map { "\($0.itemSize) spacing \($0.itemSpacing)" } ?? "no flow layout")")
    check("free scrolling, not continuous (sliding a finger along never picks), no arrows, the edge fade on",
          v.slide.mode == .free && !v.slide.isContinuous && !v.slide.showsArrowButtons && v.slide.showsAdditionalContentIndicators)
    check("no system selection look (the tiles keep their own), nothing selected",
          v.slide.selectionBackgroundStyle == nil && v.slide.selectionOverlayStyle == nil && v.slide.selectedIndex == -1)
    check("one item per tile", v.numberOfItems(for: v.slide) == 7)
    let w = onWindow(v)
    var ok = true, detail = ""
    for i in 0..<5 {
        guard let r = placed(v, i) else { ok = false; detail += " \(i) not placed"; continue }
        let want = NSRect(x: CGFloat(i) * (TW + gap), y: 0, width: TW, height: 30)
        if abs(r.minX - want.minX) > 0.01 || r.size != want.size { ok = false; detail += " \(i) at \(r)" }
    }
    check("on a real window the scrubber puts the tiles at 0, 88, 176, 264, 352 pt (84 pt each)", ok, detail)
    w.orderOut(nil)
}

// ============================================================ 2. the words fit
print("2. names")
func wordsFit(_ k: GameKind, in r: NSRect) -> (ok: Bool, label: String, size: CGFloat, detail: String) {
    var ok = true, detail = ""
    let textX = r.minX + GameMenuArt.iconBox + 1
    let room = r.maxX - textX - 3
    let (label, f) = GameMenuArt.tileLabel(k, room: room)
    let w = (label as NSString).size(withAttributes: [.font: f]).width
    if w > room + 0.01 { ok = false; detail += "(\(label) OVER by \(f1(w - room)))" }
    for p in ["best 9999", "level 20", "round 15", "12 explored", "tap to play", "tap to open"] {
        let pw = (p as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 7.5, weight: .medium)]).width
        if pw > room { ok = false; detail += " '\(p)' over" }
    }
    let bf = NSFont.systemFont(ofSize: 6.5, weight: .heavy)
    let pillRight = textX + ("NEW" as NSString).size(withAttributes: [.font: bf]).width + 7 + 4 + 2.6
    if pillRight > r.maxX - 1 { ok = false; detail += " NEW badge over" }
    return (ok, label, f.pointSize, detail)
}
for (W, shelf) in [(402, GameKind.games), (402, GameKind.explore), (374, Array(GameKind.games.prefix(4))), (374, GameKind.explore)] as [(CGFloat, [GameKind])] {
    let c = shelf.count
    guard !GameMenuView.slides(width: W, count: c) else { continue }
    var ok = true, detail = ""
    for (i, k) in shelf.enumerated() {
        let r = wordsFit(k, in: GameMenuArt.tileRect(i, width: W, count: c))
        ok = ok && r.ok
        detail += " \(r.label)=\(f1(r.size))pt\(r.detail)"
    }
    check("spread: names, scores and the NEW badge fit, \(c) tiles at \(Int(W)) pt", ok, detail)
}
do {
    var ok = true, full = true, detail = ""
    for k in GameKind.allCases {
        let r = wordsFit(k, in: GameMenuArt.itemTileRect(NSRect(x: 0, y: 0, width: TW, height: 30)))
        ok = ok && r.ok
        if r.label != k.name || r.size < 8.5 { full = false }
        detail += " \(r.label)=\(f1(r.size))pt\(r.detail)"
    }
    check("slide: every name, score and NEW badge fits a \(Int(TW)) pt tile", ok, detail)
    check("slide: every game shows its FULL name at 8.5 pt or more (no 'Germs', no 'Dash')", full)
}

// ============================================================ 2b. everything built exactly as the app builds it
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

    // the menu, built as main.swift builds it: `GameMenuView()`
    let m = GameMenuView()
    check("GameMenuView(): its spread row can take taps", tapViewWiringProblem(m.spread) == nil, tapViewWiringProblem(m.spread) ?? "")
    check("GameMenuView(): the spread row's taps come back to the menu", m.spread.onTap != nil)
    check("GameMenuView(): the slide's data source and delegate are the menu",
          m.slide.dataSource === m && m.slide.delegate === m && m.wantsLayer)
    check("GameTilesButton() on its own runs its setup", tapViewWiringProblem(GameTilesButton()) == nil,
          tapViewWiringProblem(GameTilesButton()) ?? "")
    let made = m.slide.makeItem(withIdentifier: GameTileItemView.itemID, owner: nil)
    check("the scrubber makes a GameTileItemView for a tile (registered), with its layer", made is GameTileItemView && made?.wantsLayer == true,
          "\(made.map { String(describing: type(of: $0)) } ?? "nil")")
    check("GameTileItemView() on its own runs the same setup", GameTileItemView().wantsLayer)
}

// ============================================================ 3. both hosts
print("3. both hosts")
for W in [402, 374] as [CGFloat] {
    var same = true, which = ""
    for s in [firstLook, played, picking, noScore, today4, explore] {
        let v = makeMenu(s, width: W)
        if !samePixels(renderMenu(v, flipped: true), renderMenu(v, flipped: false)) { same = false }
        which = v.slides ? "slide" : "spread"
    }
    check("flipped and unflipped hosts draw identical pixels at \(Int(W)) pt (5 tiles: \(which))", same)
}
do {
    var same = true, tiles = 0
    for s in [seven, sevenNew, nine, ninePicking] {
        let v = makeMenu(s, width: 402)
        for i in 0..<s.tiles.count {
            let item = v.scrubber(v.slide, viewForItemAt: i)
            item.frame = NSRect(x: 0, y: 0, width: TW, height: 30)
            if !samePixels(renderView(item, flipped: true), renderView(item, flipped: false)) { same = false }
            tiles += 1
        }
        for off: CGFloat in [0, 130, CGFloat(s.tiles.count) * (TW + gap) - gap - 402] {
            if !samePixels(renderMenu(v, flipped: true, offset: off), renderMenu(v, flipped: false, offset: off)) { same = false }
        }
    }
    check("every slide tile, through its item view at 2x, draws identical pixels in both hosts (\(tiles) tiles, 7 and 9 rows, scrolled)", same)
    // the same tile, spread or slid: a spread row exactly 84 pt a tile (5 x 84 + 4 x 4 = 436 pt) against each item view
    var exact = true, detail = "", off = 0, total = 0, worst = 0
    for s in [played, firstLook, picking] {
        let v = makeMenu(s, width: 5 * TW + 4 * gap)
        let row = renderView(v.spread, flipped: true)
        let sv = makeMenu(state(everything, new: false), width: 402)       // any slide: the item view only draws what it is given
        sv.shown = GameMenuState(tiles: s.tiles + s.tiles, last: s.last, pressed: s.pressed, flash: s.flash)
        for i in 0..<s.tiles.count {
            let item = sv.scrubber(sv.slide, viewForItemAt: i)
            item.frame = NSRect(x: 0, y: 0, width: TW, height: 30)
            let d = pixelDiff(crop(row, x: Int(CGFloat(i) * (TW + gap) * 2), w: Int(TW * 2)), renderView(item, flipped: true))
            total += Int(TW * 2) * 60
            off += d.count; worst = max(worst, d.worst)
            // the text's antialiasing can land 1/255 apart at a different offset along the row: invisible, allowed
            if d.worst > 2 || d.count > 8 { exact = false; detail += " \(s.tiles[i].kind.key): \(d.count) px, worst \(d.worst) at \(d.at)" }
        }
    }
    check("a slide tile is the spread tile, pixel for pixel (glow, rim, icon, name, progress / NEW, the flash)", exact,
          "\(off) of \(total) px differ, by at most \(worst)/255 (text antialiasing at another offset)" + detail)
}
let back = GameBackButton()
check("the back button draws the same in both hosts", samePixels(renderView(back, flipped: true), renderView(back, flipped: false)))

// ============================================================ 4. picking
print("4. picking")
do {   // the spread row: a tap at x, as before
    let v = makeMenu(played, width: 402)
    var picks: [GameKind] = []
    v.onPick = { picks.append($0) }
    check("no timer while the menu just sits there", v.flashTimer == nil)
    let t0 = CACurrentMediaTime()
    v.pick(at: GameMenuArt.tileRect(1, width: 402, count: five.count).midX)
    v.pick(at: GameMenuArt.tileRect(3, width: 402, count: five.count).midX)       // a second tap during the flash
    check("spread: a pick starts the flash", v.flashTimer != nil && v.shown.pressed == 1)
    while CACurrentMediaTime() - t0 < 0.5 { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    check("spread: the flash opens exactly the game tapped, once", picks == [.germs], "\(picks)")
    check("spread: the timer is gone after the flash", v.flashTimer == nil && v.shown.pressed == nil)
}
do {   // the slide: what the scrubber calls on her tap (on release), through the menu as its delegate
    let v = makeMenu(nine, width: 402)
    let w = onWindow(v)
    var picks: [GameKind] = [], touches = 0
    v.onPick = { picks.append($0) }
    v.onTouch = { touches += 1 }
    check("slide: no timer while it just sits there (even after the reveal)", v.flashTimer == nil)
    v.didBeginInteracting(with: v.slide); v.didFinishInteracting(with: v.slide)
    check("slide: a swipe counts as a touch (the idle clock) and picks nothing", touches == 2 && picks.isEmpty && v.flashTimer == nil)
    let t0 = CACurrentMediaTime()
    v.slide.selectedIndex = breatheIndex                                // what the scrubber does on the tap...
    v.scrubber(v.slide, didSelectItemAt: breatheIndex)                  // ...and tells its delegate
    v.scrubber(v.slide, didSelectItemAt: 2)                             // a second tap during the flash
    check("slide: a tap starts the flash on that tile", v.flashTimer != nil && v.shown.pressed == breatheIndex && touches == 4)
    var midPress: CGFloat = 0, others: CGFloat = 0, onScreen: CGFloat = 0
    while CACurrentMediaTime() - t0 < 0.5 {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        if v.shown.pressed == breatheIndex, v.shown.flash > 0.35, v.shown.flash < 0.65 {
            midPress = max(midPress, (v.scrubber(v.slide, viewForItemAt: breatheIndex) as? GameTileItemView)?.press ?? 0)
            onScreen = max(onScreen, (v.slide.itemViewForItem(at: breatheIndex) as? GameTileItemView)?.press ?? 0)
            others = max(others, (v.scrubber(v.slide, viewForItemAt: breatheIndex - 1) as? GameTileItemView)?.press ?? 0)
        }
    }
    check("slide: mid-flash the tapped tile glows (made afresh and the one on screen), its neighbour does not",
          midPress > 0.8 && onScreen > 0.8 && others == 0, "press \(f1(midPress)) / on screen \(f1(onScreen)) / neighbour \(f1(others))")
    check("slide: the flash opens exactly the game tapped, once", picks == [.breathe], "\(picks)")
    check("slide: the timer is gone and nothing is left selected", v.flashTimer == nil && v.shown.pressed == nil && v.slide.selectedIndex == -1)
    v.slide.selectedIndex = breatheIndex
    v.scrubber(v.slide, didSelectItemAt: breatheIndex)
    let t1 = CACurrentMediaTime()
    while CACurrentMediaTime() - t1 < 0.4 { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    check("slide: the same tile picks again next time (her last game is the likeliest tap)", picks == [.breathe, .breathe], "\(picks)")
    v.scrubber(v.slide, didSelectItemAt: -1)
    v.scrubber(v.slide, didSelectItemAt: 99)
    for _ in 0..<5 { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    check("slide: a selection outside the tiles does nothing", v.flashTimer == nil && picks.count == 2)
    w.orderOut(nil)
}

// ============================================================ 5. the last game played slides into view
print("5. reveal")
var revealed: [String: NSBitmapImageRep] = [:]
do {
    for (name, s) in [("nine-last-breathe", nine), ("seven-last-germs", seven), ("nine-last-twocities", state(everything, new: false, last: .twoCities)),
                      ("nine-last-anatomy", state(everything, new: false, last: .anatomy)), ("seven-last-mugrun", state(Array(everything.prefix(7)), new: false, last: .mugRun))] {
        let v = makeMenu(s, width: 402)
        let w = onWindow(v)
        let i = s.tiles.firstIndex { $0.kind == s.last }!
        let r = placed(v, i)
        let first = placed(v, 0), lastR = placed(v, s.tiles.count - 1)
        let inView = r.map { $0.minX >= -0.01 && $0.maxX <= 402.01 } ?? false
        let noBlank = (first.map { $0.minX <= 0.01 } ?? true) && (lastR.map { $0.maxX >= 401.99 } ?? true)
        // as near the middle as the ends allow: scrolled by the tile's centre less half the menu, kept within the row
        let maxOffset = CGFloat(s.tiles.count) * (TW + gap) - gap - 402
        let offset = min(max(CGFloat(i) * (TW + gap) + TW / 2 - 201, 0), maxOffset)
        let centred = r.map { abs($0.minX - (CGFloat(i) * (TW + gap) - offset)) < 0.6 } ?? false
        check("\(name): the last game played (tile \(i)) is fully in view when the menu opens, as central as the ends allow, no blank past either end",
              inView && noBlank && centred, r.map { "at \(f1($0.minX))-\(f1($0.maxX)) pt" } ?? "not on screen")
        revealed[name] = cached(v)
        w.orderOut(nil)
    }
}

// ============================================================ 6. frame cost
do {
    let v = makeMenu(played, width: 402)
    let t0 = CACurrentMediaTime()
    for _ in 0..<200 { _ = renderMenu(v, flipped: true) }
    let ms = (CACurrentMediaTime() - t0) / 200 * 1000
    let item = makeMenu(nine, width: 402).scrubber(makeMenu(nine, width: 402).slide, viewForItemAt: 3)
    item.frame = NSRect(x: 0, y: 0, width: TW, height: 30)
    let t1 = CACurrentMediaTime()
    for _ in 0..<200 { _ = renderView(item, flipped: true) }
    let ims = (CACurrentMediaTime() - t1) / 200 * 1000
    print("  a spread menu frame costs \(String(format: "%.2f", ms)) ms, one slide tile \(String(format: "%.2f", ims)) ms (drawn only when something changes; the scrubber scrolls drawn tiles)")
}

// ============================================================ 7. stills at real size (2x pixels) + magnified
var rows: [(String, String, NSBitmapImageRep)] = []
for (text, file, s, W) in [
    ("fits: her 🎮 today, 4 tiles spread across 402 pt (Lab Sort played last)", "fit-4", today4, 402),
    ("fits: 5 tiles spread across 402 pt, first look (NEW)", "fit-5-new", firstLook, 402),
    ("fits: 5 tiles after playing, the last game played has the bright rim", "fit-5-played", played, 402),
    ("fits: picking Lab Sort, the tile flashes for 0.16 s, then the game opens", "fit-5-picking", picking, 402),
    ("fits: the ✨ shelf, 4 tiles, first look", "fit-explore", explore, 402),
] as [(String, String, GameMenuState, CGFloat)] {
    let rep = renderMenu(makeMenu(s, width: W), flipped: true)
    rows.append((text, file, rep))
}
for (text, file, s) in [
    ("slides: 7 tiles at 402 pt, opened (Germs played last, already in view); the real scrubber with its edge fade", "slide-7", seven),
    ("slides: 7 tiles, three new games at the far end (NEW)", "slide-7-new", sevenNew),
] as [(String, String, GameMenuState)] {
    let v = makeMenu(s, width: 402)
    let w = onWindow(v)
    rows.append((text, file, cached(v)))
    v.slide.scrollItem(at: s.tiles.count - 1, to: .none)
    for _ in 0..<15 { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    rows.append((text.components(separatedBy: ",").first! + ", swiped to the end", file + "-end", cached(v)))
    w.orderOut(nil)
}
rows.append(("slides: 9 tiles, opened with Breathe (played last) slid into view", "slide-9-reveal", revealed["nine-last-breathe"]!))
rows.append(("slides: 9 tiles, opened with Two Cities (played last, the very end) slid into view", "slide-9-reveal-end", revealed["nine-last-twocities"]!))
do {
    let v = makeMenu(state(everything, new: false, last: .mugRun), width: 402)
    let w = onWindow(v)
    rows.append(("slides: 9 tiles, opened with Mug Run played last (nothing to slide)", "slide-9-start", cached(v)))
    w.orderOut(nil)
    let p = makeMenu(ninePicking, width: 402)
    rows.append(("slides: 9 tiles, picking Breathe (item views composed, no fade), the same 0.16 s flash", "slide-9-picking",
                 renderMenu(p, flipped: true, offset: CGFloat(9) * (TW + gap) - gap - 402)))
}
let pad = 16, labelH = 26
let sheetW = 402 * 2 * 2 + pad * 2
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
for (text, file, rep) in rows {
    put(rep, text)
    savePNG(rep, "\(outDir)/gamemenu-\(file).png")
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
