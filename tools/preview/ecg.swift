import Cocoa
_ = NSApplication.shared

// The greeting bar, rendered offscreen at chosen moments of both styles.
// ECGGreetingView is flipped (top-down) itself, and the real Touch Bar host draws it top-down, so this renders
// through a top-down host. Also prints when each haptic would fire.

func newSheet(_ w: Int, _ h: Int) -> (NSBitmapImageRep, NSGraphicsContext) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return (r, NSGraphicsContext(bitmapImageRep: r)!)
}
func label(_ s: String, _ x: CGFloat, _ y: CGFloat) {
    (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
        .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor(white: 0.85, alpha: 1)])
}

let outPath = CommandLine.arguments[1]
let text = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "☀️  Good morning, Loulou"

struct Frame { let style: ECGGreetingView.Style; let t: Double; let name: String; var absolute = false }
let frames: [Frame] = [
    Frame(style: .welcome, t: 0.47, name: "welcome 0.47 s: first heart, lub"),
    Frame(style: .welcome, t: 0.64, name: "welcome 0.64 s: dub (second, smaller beat)"),
    Frame(style: .welcome, t: 3.5,  name: "welcome 3.5 s: mid-sweep"),
    Frame(style: .welcome, t: 7.0,  name: "welcome 7.0 s: done"),
    Frame(style: .defib, t: 0.5,  name: "defib 0.5 s: flat line"),
    Frame(style: .defib, t: 1.5,  name: "defib 1.5 s: fibrillating, Clear!"),
    Frame(style: .defib, t: 2.4,  name: "defib 2.4 s: charged (amber)"),
    Frame(style: .defib, t: 2.75, name: "defib 2.75 s: SHOCK, flash at full"),
    Frame(style: .defib, t: 2.95, name: "defib 2.95 s: flash fading, shock spike"),
    Frame(style: .defib, t: 3.62, name: "defib 3.62 s: first heart beats (lub)"),
    Frame(style: .defib, t: 5.5,  name: "defib 5.5 s: rhythm back, greeting lighting up"),
    Frame(style: .defib, t: 9.0,  name: "defib 9.0 s: sweep done"),
    // the mug, after the sweep (absolute seconds from the start of the greeting)
    Frame(style: .welcome, t: 6.45, name: "welcome 6.45 s: before the mug", absolute: true),
    Frame(style: .welcome, t: 6.80, name: "welcome 6.80 s: mug hops in", absolute: true),
    Frame(style: .welcome, t: 7.35, name: "welcome 7.35 s: arm comes up", absolute: true),
    Frame(style: .welcome, t: 7.60, name: "welcome 7.60 s: waving", absolute: true),
    Frame(style: .welcome, t: 7.85, name: "welcome 7.85 s: waving, other way", absolute: true),
    Frame(style: .welcome, t: 8.95, name: "welcome 8.95 s: standing, smiling", absolute: true),
    Frame(style: .defib, t: 13.80, name: "defib 13.8 s: mug hops in", absolute: true),
    Frame(style: .defib, t: 14.55, name: "defib 14.55 s: waving", absolute: true),
    Frame(style: .defib, t: 15.45, name: "defib 15.45 s: standing", absolute: true),
]

let scale: CGFloat = 3, bw: CGFloat = ECGGreetingView.preferredWidth, bh: CGFloat = 30
let rowH = bh * scale + 26
let W = Int(bw * scale + 40), H = Int(rowH * CGFloat(frames.count) + 20)
let (rep, g) = newSheet(W, H)
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
for (i, f) in frames.enumerated() {
    let v = ECGGreetingView()
    v.frame = NSRect(x: 0, y: 0, width: bw, height: bh)
    v.text = text
    v.prepare(f.style)
    v.seek(f.absolute ? f.t : (f.style == .defib ? f.t * ECGGreetingView.defibPace : f.t))   // sweep frames are in natural seconds
    let y0 = CGFloat(H) - 10 - CGFloat(i + 1) * rowH + 6
    label(f.name, 20, y0 + bh * scale + 4)
    let cg = g.cgContext
    cg.saveGState()
    cg.translateBy(x: 20, y: y0 + bh * scale); cg.scaleBy(x: scale, y: -scale)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
    NSColor.black.setFill(); NSRect(x: 0, y: 0, width: bw, height: bh).fill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: bw, height: bh)).addClip()
    v.draw(v.bounds)
    NSGraphicsContext.restoreGraphicsState()
    cg.restoreGState()
}
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))

// the mug zone alone, big: does the wave read as a wave? Rendered whole, then cropped (the view's own
// band clipping replaces any clip a harness sets, so cropping the bitmap is the only reliable way).
do {
    let times: [Double] = [6.45, 6.75, 7.05, 7.30, 7.55, 7.80, 8.05, 8.30, 8.55, 8.95]
    let z = ECGGreetingView.mugZone, sc: CGFloat = 8, gap: CGFloat = 12, W = ECGGreetingView.preferredWidth
    let (rep, g) = newSheet(Int(CGFloat(times.count) * (z * sc + gap)) + 20, Int(30 * sc) + 50)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    for (i, t) in times.enumerated() {
        let v = ECGGreetingView(); v.frame = NSRect(x: 0, y: 0, width: W, height: 30)
        v.text = text; v.prepare(.welcome); v.seek(t)
        let (fr, fg) = newSheet(Int(W * sc), Int(30 * sc))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
        let cg = fg.cgContext
        cg.translateBy(x: 0, y: 30 * sc); cg.scaleBy(x: sc, y: -sc)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: 30).fill()
        v.draw(v.bounds)
        NSGraphicsContext.restoreGraphicsState()
        let ox = 10 + CGFloat(i) * (z * sc + gap)
        label(String(format: "%.2f s", t), ox, CGFloat(30) * sc + 28)
        if let crop = fr.cgImage?.cropping(to: CGRect(x: (W - z) * sc, y: 0, width: z * sc, height: 30 * sc)) {
            g.cgContext.draw(crop, in: CGRect(x: ox, y: 10, width: z * sc, height: 30 * sc))
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath.replacingOccurrences(of: ".png", with: "-mug.png")))
}

// text width, so the greeting is known to fit between the hearts
let font = NSFont.systemFont(ofSize: 16, weight: .semibold)
print(String(format: "greeting text width: %.0f pt (the clear stretch between the hearts in defib is ~240 pt)",
             (text as NSString).size(withAttributes: [.font: font]).width))

// haptic schedule, and a simulated run of the 60 fps clock to prove each pulse fires exactly once
for style in [ECGGreetingView.Style.welcome, .defib] {
    let v = ECGGreetingView(); v.frame = NSRect(x: 0, y: 0, width: bw, height: bh)
    v.prepare(style)
    var fired: [(Double, String)] = []
    var before = 0.0
    let dur = ECGGreetingView.duration(style)
    var t = 0.0
    while t < dur {
        t = min(t + 1.0 / 60, dur)
        for (when, p) in v.schedule where when > before && when <= t { fired.append((when, "\(p)")) }
        before = t
    }
    let lubs = fired.filter { $0.1 == "lub" }.count, dubs = fired.filter { $0.1 == "dub" }.count, shocks = fired.filter { $0.1 == "shock" }.count
    let gaps = zip(v.schedule, v.schedule.dropFirst()).filter { $0.0.1 == .lub && $0.1.1 == .dub }.map { $0.1.0 - $0.0.0 }
    print(String(format: "%@: %d lub, %d dub, %d shock over %.0f s; lub-to-dub gap %.2f s; first pulse at %.2f s",
                 "\(style)" as NSString, lubs, dubs, shocks, dur, gaps.first ?? 0, v.schedule.first?.0 ?? 0))
}

// animated previews: the real 60 fps timeline sampled at 20 fps, 2x pixels, looping
import ImageIO
import UniformTypeIdentifiers
func makeGIF(_ style: ECGGreetingView.Style, to path: String) {
    let dur = ECGGreetingView.duration(style) + ECGGreetingView.tail
    let hold = 1.0                                            // sit on the last frame
    let fps = 20.0
    let n = Int((dur + hold) * fps)
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.gif.identifier as CFString, n, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    let v = ECGGreetingView(); v.frame = NSRect(x: 0, y: 0, width: ECGGreetingView.preferredWidth, height: 30)
    v.text = text; v.prepare(style)
    let sc: CGFloat = 2
    for i in 0..<n {
        v.seek(min(Double(i) / fps, dur))
        let (rep, g) = newSheet(Int(ECGGreetingView.preferredWidth * sc) + 40, Int(30 * sc) + 20)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
        let cg = g.cgContext
        cg.translateBy(x: 20, y: 10 + 30 * sc); cg.scaleBy(x: sc, y: -sc)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: ECGGreetingView.preferredWidth, height: 30)).addClip()
        v.draw(v.bounds)
        NSGraphicsContext.restoreGraphicsState()
        CGImageDestinationAddImage(dest, rep.cgImage!, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / fps]] as CFDictionary)
    }
    CGImageDestinationFinalize(dest)
}
makeGIF(.welcome, to: outPath.replacingOccurrences(of: ".png", with: "-welcome.gif"))
makeGIF(.defib, to: outPath.replacingOccurrences(of: ".png", with: "-defib.gif"))
print("wrote \(outPath.replacingOccurrences(of: ".png", with: "-welcome.gif")) and -defib.gif")
print("wrote \(outPath)")
