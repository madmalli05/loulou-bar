import Cocoa
_ = NSApplication.shared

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
let vw = SkyView.preferredWidth, vh: CGFloat = 30
let labelW: CGFloat = 300, colGap: CGFloat = 50
let rowH = vh * scale + 36
let W = Int(labelW + 2 * (vw * scale) + colGap + 20), H = Int(rowH * CGFloat(rows.count) + 60)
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
func makeView(_ r: Row) -> SkyView {
    let v = SkyView(); v.frame = NSRect(x: 0, y: 0, width: vw, height: vh); v.now = { r.date }; v.showTimes = r.peek; return v
}

NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = base
NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
let la: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor(white: 0.85, alpha: 1)]
("bottom-up host" as NSString).draw(at: NSPoint(x: labelW, y: CGFloat(H) - 34), withAttributes: la)
("top-down host (the real bar)" as NSString).draw(at: NSPoint(x: labelW + vw * scale + colGap, y: CGFloat(H) - 34), withAttributes: la)
for (i, row) in rows.enumerated() {
    let y0 = CGFloat(H) - 50 - CGFloat(i + 1) * rowH + 20
    (row.label as NSString).draw(at: NSPoint(x: 14, y: y0 + vh * scale / 2), withAttributes: la)
    for (k, flipped) in [false, true].enumerated() {
        draw(makeView(row), in: base, origin: CGPoint(x: labelW + CGFloat(k) * (vw * scale + colGap), y: y0), scale: scale, height: vh, flipped: flipped)
    }
}
NSGraphicsContext.restoreGraphicsState()

// the objective check: both hosts must give the same pixels
func bitmap(_ r: Row, flipped: Bool) -> NSBitmapImageRep {
    let w = Int(vw * 4), h = Int(vh * 4)
    let b = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let g = NSGraphicsContext(bitmapImageRep: b)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    draw(makeView(r), in: g, origin: .zero, scale: 4, height: vh, flipped: flipped)
    NSGraphicsContext.restoreGraphicsState()
    return b
}
var worst = 0.0
for r in rows {
    let a = bitmap(r, flipped: false), b = bitmap(r, flipped: true)
    let n = a.bytesPerRow * a.pixelsHigh
    var t = 0.0
    for i in 0..<n { t += abs(Double(a.bitmapData![i]) - Double(b.bitmapData![i])) }
    worst = max(worst, t / Double(n))
}
print(String(format: "orientation check, %d moments: worst mean pixel difference %.4f / 255 -> %@",
             rows.count, worst, worst < 1.0 ? "SAME PICTURE ON BOTH HOSTS" : "HOSTS DISAGREE"))
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
print("wrote \(CommandLine.arguments[1])")
