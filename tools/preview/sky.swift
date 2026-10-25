import Cocoa
_ = NSApplication.shared

// The two-city sky, offscreen: chosen moments through a bottom-up and a top-down host (they must agree), at the classic
// 100 pt and at the compact globe bar's 72 pt; then checks: both widths lay out two equal tiles with the plane between
// them, and the sun and the moon clear each flag at every point of their arc (the flag's real ink, measured).

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}

func cal(_ id: String) -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: id)!; return c }
func at(_ tz: String, _ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
    cal(tz).date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
}

struct Row { let label: String; let date: Date; let peek: Bool }
let bey = "Asia/Beirut"
let rows = [
    Row(label: "right now",                      date: Date(), peek: false),
    Row(label: "Beirut noon, Montreal 5 am",     date: at(bey, 2026, 10, 21, 12, 0), peek: false),
    Row(label: "Beirut golden hour",             date: at(bey, 2026, 10, 21, 17, 30), peek: false),
    Row(label: "Beirut night, Montreal day",     date: at(bey, 2026, 10, 21, 21, 30), peek: false),
    Row(label: "tap to peek",                    date: Date(), peek: true),
]
let scale: CGFloat = 5
let vw = SkyView.preferredWidth, vh: CGFloat = 30, cw = SkyView.compactWidth
let labelW: CGFloat = 300, colGap: CGFloat = 50
let rowH = vh * scale + 36
let W = Int(labelW + 2 * (vw * scale) + cw * scale + 2 * colGap + 20), H = Int(rowH * CGFloat(rows.count) + 60)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let base = NSGraphicsContext(bitmapImageRep: rep)!

/// Draw `v` through a host that is bottom-up (flipped = false) or top-down (true).
func draw(_ v: NSView, in g: NSGraphicsContext, origin: CGPoint, scale s: CGFloat, height h: CGFloat, flipped: Bool) {
    let cg = g.cgContext
    cg.saveGState()
    if flipped { cg.translateBy(x: origin.x, y: origin.y + h * s); cg.scaleBy(x: s, y: -s) }
    else       { cg.translateBy(x: origin.x, y: origin.y);         cg.scaleBy(x: s, y: s) }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: flipped)
    NSColor.black.setFill(); NSRect(x: 0, y: 0, width: v.bounds.width, height: h).fill()
    v.draw(v.bounds)
    NSGraphicsContext.restoreGraphicsState()
    cg.restoreGState()
}
func makeView(_ r: Row, width: CGFloat = vw) -> SkyView {
    let v = SkyView(); v.frame = NSRect(x: 0, y: 0, width: width, height: vh); v.now = { r.date }; v.showTimes = r.peek; return v
}

NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = base
NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
let la: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor(white: 0.85, alpha: 1)]
("bottom-up host" as NSString).draw(at: NSPoint(x: labelW, y: CGFloat(H) - 34), withAttributes: la)
("top-down host (the real bar)" as NSString).draw(at: NSPoint(x: labelW + vw * scale + colGap, y: CGFloat(H) - 34), withAttributes: la)
("compact, \(Int(cw)) pt" as NSString).draw(at: NSPoint(x: labelW + 2 * (vw * scale + colGap), y: CGFloat(H) - 34), withAttributes: la)
for (i, row) in rows.enumerated() {
    let y0 = CGFloat(H) - 50 - CGFloat(i + 1) * rowH + 20
    (row.label as NSString).draw(at: NSPoint(x: 14, y: y0 + vh * scale / 2), withAttributes: la)
    for (k, flipped) in [false, true].enumerated() {
        draw(makeView(row), in: base, origin: CGPoint(x: labelW + CGFloat(k) * (vw * scale + colGap), y: y0), scale: scale, height: vh, flipped: flipped)
    }
    draw(makeView(row, width: cw), in: base, origin: CGPoint(x: labelW + 2 * (vw * scale + colGap), y: y0), scale: scale, height: vh, flipped: true)
}
NSGraphicsContext.restoreGraphicsState()

// the objective check: both hosts must give the same pixels
func bitmap(_ r: Row, flipped: Bool, width vw: CGFloat = vw) -> NSBitmapImageRep {
    let w = Int(vw * 4), h = Int(vh * 4)
    let b = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let g = NSGraphicsContext(bitmapImageRep: b)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    draw(makeView(r, width: vw), in: g, origin: .zero, scale: 4, height: vh, flipped: flipped)
    NSGraphicsContext.restoreGraphicsState()
    return b
}
var worst = 0.0
for r in rows { for w in [vw, cw] {
    let a = bitmap(r, flipped: false, width: w), b = bitmap(r, flipped: true, width: w)
    let n = a.bytesPerRow * a.pixelsHigh
    var t = 0.0
    for i in 0..<n { t += abs(Double(a.bitmapData![i]) - Double(b.bitmapData![i])) }
    worst = max(worst, t / Double(n))
} }
print(String(format: "orientation check, %d moments at %.0f and %.0f pt: worst mean pixel difference %.4f / 255 -> %@",
             rows.count, vw, cw, worst, worst < 1.0 ? "SAME PICTURE ON BOTH HOSTS" : "HOSTS DISAGREE"))
check("both hosts give the same picture, at both widths", worst < 1.0, String(format: "(%.4f / 255)", worst))
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
print("wrote \(CommandLine.arguments[1])")

// ---- the layout at both widths: two equal tiles inside the view, the plane in the gap between them
for w in [vw, cw] {
    let b = NSRect(x: 0, y: 0, width: w, height: vh)
    let t = SkyView.tiles(in: b)
    let gap = t[1].minX - t[0].maxX
    check("\(Int(w)) pt: two equal tiles inside the view, \(String(format: "%.1f", t[0].width)) pt each, the plane's 8 pt in the \(Int(gap)) pt between them",
          t.count == 2 && t[0].width == t[1].width && t[0].minX >= 0 && t[1].maxX <= w && abs(t[0].maxX + gap / 2 - b.midX) < 0.01 && gap >= 8.5)
}

// ---- the sun and the moon clear each flag at every point of their arc. The flag's ink is measured by drawing it
// alone (an emoji's ink is smaller than its line box); the orb is its disc (the glows are faint and may overlap).
func flagInk(_ flag: String) -> NSRect {
    let s: CGFloat = 10, size: CGFloat = 20
    let b = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size * s), pixelsHigh: Int(size * s), bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let g = NSGraphicsContext(bitmapImageRep: b)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    g.cgContext.scaleBy(x: s, y: s)                                    // bottom-up, like the tile's own drawing
    (flag as NSString).draw(at: NSPoint(x: 5, y: 5), withAttributes: [.font: SkyView.flagFont])
    NSGraphicsContext.restoreGraphicsState()
    var minX = Int.max, maxX = -1, minY = Int.max, maxY = -1
    for y in 0..<b.pixelsHigh { for x in 0..<b.pixelsWide where (b.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1 {
        minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
    } }
    // bitmap rows run top-down: y pixel row 0 is the top
    let top = size - CGFloat(minY) / s, bottom = size - CGFloat(maxY + 1) / s
    return NSRect(x: CGFloat(minX) / s - 5, y: bottom - 5, width: CGFloat(maxX + 1 - minX) / s, height: top - bottom)  // from the origin
}
for w in [vw, cw] {
    var worstClear = CGFloat.greatestFiniteMagnitude, worstAt = ""
    for (city, r) in zip(SkyView.cities, SkyView.tiles(in: NSRect(x: 0, y: 0, width: w, height: vh))) {
        let o = SkyView.flagOrigin(in: r), ink = flagInk(city.flag)
        let flag = NSRect(x: o.x + ink.minX, y: o.y + ink.minY, width: ink.width, height: ink.height)
        for k in 0...1000 {
            let c = SkyView.orbCenter(in: r, progress: Double(k) / 1000)
            let dx = max(flag.minX - c.x, 0, c.x - flag.maxX), dy = max(flag.minY - c.y, 0, c.y - flag.maxY)
            let clear = (dx * dx + dy * dy).squareRoot() - SkyView.moonRadius     // the moon is the bigger disc
            if clear < worstClear { worstClear = clear; worstAt = "\(city.flag) at \(k / 10)% of the arc" }
        }
    }
    check("\(Int(w)) pt: the sun and the moon pass the flags, never behind them", worstClear >= 0,
          String(format: "(closest %.2f pt, %@; arc %.1f pt high, %.2f pt half-wide)", worstClear, worstAt,
                 SkyView.arc(in: SkyView.tiles(in: NSRect(x: 0, y: 0, width: w, height: vh))[0]).peak,
                 SkyView.arc(in: SkyView.tiles(in: NSRect(x: 0, y: 0, width: w, height: vh))[0]).hw))
}
// ---- the peek's clock stays inside its tile (the widest a 24-hour time gets, in monospaced digits)
for w in [vw, cw] {
    let t = SkyView.tiles(in: NSRect(x: 0, y: 0, width: w, height: vh))[0]
    let f = SkyView.timeFont("00:00", in: t)
    let tw = ("00:00" as NSString).size(withAttributes: [.font: f]).width
    check("\(Int(w)) pt: the peek's clock fits its \(String(format: "%.1f", t.width)) pt tile", tw <= t.width - 4 && (w < vw || f.pointSize == 11),
          String(format: "(%.1f pt at %.1f pt)", tw, f.pointSize))
}
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED"))
if failures > 0 { exit(1) }
