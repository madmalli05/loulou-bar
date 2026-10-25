import Cocoa
_ = NSApplication.shared

// The greeting bar, rendered offscreen at chosen moments of every style, then the messages that can follow it and
// the class heads-up: stills at real pixels, GIFs, both hosts, and checks. The first sheet and the welcome/defib
// GIFs are the pictures from before messages existed and must stay pixel-identical (compare with an older render).
// Also prints when each haptic would fire.

func newSheet(_ w: Int, _ h: Int) -> (NSBitmapImageRep, NSGraphicsContext) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return (r, NSGraphicsContext(bitmapImageRep: r)!)
}
func label(_ s: String, _ x: CGFloat, _ y: CGFloat) {
    (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
        .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor(white: 0.85, alpha: 1)])
}

func drawTopDown(_ g: NSGraphicsContext, origin: CGPoint, scale s: CGFloat, height h: CGFloat,
                 flipped: Bool = true, _ body: () -> Void) {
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
    print("wrote \(path)")
}
var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}

let outPath = CommandLine.arguments[1]
let text = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : Greeting.text(hour: 9)    // "☀️  Sabaho Loulou"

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
func makeGIF(_ style: ECGGreetingView.Style, to path: String, text: String = text, messages: [String] = []) {
    let dur = ECGGreetingView.holdTime(style, text: text, messages: messages)
    let hold = 1.0                                            // sit on the last frame
    let fps = 20.0
    let n = Int((dur + hold) * fps)
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.gif.identifier as CFString, n, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    let v = ECGGreetingView(); v.frame = NSRect(x: 0, y: 0, width: ECGGreetingView.preferredWidth, height: 30)
    v.text = text; v.messages = messages; v.prepare(style)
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

// ===================================================================== messages and the heads-up
let G = ECGGreetingView.self
let ahmad = "💌  Ahmad: Good luck today, you've got this!"
let lecture = "📅  10:00 Cardio lecture"
let birthday = "🎂  Today: Maya's birthday"
let longNote = "💌  Ahmad: Good luck on the cardio exam today, you've totally got this, Loulou!"
let three = [ahmad, lecture, birthday]
let headsUp = "🏃  Cardio lecture in 15 min · 10:00"
let headsUpLong = "🏃  Cardiovascular physiology lecture in 15 min · 10:00"

func makeView(_ style: ECGGreetingView.Style, _ text: String, _ messages: [String], at t: Double) -> ECGGreetingView {
    let v = ECGGreetingView(); v.frame = NSRect(x: 0, y: 0, width: bw, height: bh)
    v.text = text; v.messages = messages; v.prepare(style); v.seek(t)
    return v
}
/// The strip exactly as the bar shows it: 2x pixels, through a top-down (real) or bottom-up host.
func stripPixels(_ v: ECGGreetingView, flipped: Bool = true) -> NSBitmapImageRep {
    let (rep, g) = newSheet(Int(bw * 2), Int(bh * 2))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor.black.setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    drawTopDown(g, origin: .zero, scale: 2, height: bh, flipped: flipped) { v.draw(v.bounds) }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}
func samePixels(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Bool {
    a.pixelsWide == b.pixelsWide && a.pixelsHigh == b.pixelsHigh && memcmp(a.bitmapData!, b.bitmapData!, a.bytesPerRow * a.pixelsHigh) == 0
}
/// Columns (in points) where two strips differ, or nil if they are the same.
func diffColumns(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> (CGFloat, CGFloat)? {
    var lo = Int.max, hi = -1
    let pa = a.bitmapData!, pb = b.bitmapData!
    for y in 0..<a.pixelsHigh { for x in 0..<a.pixelsWide {
        let i = y * a.bytesPerRow + x * 4
        if pa[i] != pb[i] || pa[i + 1] != pb[i + 1] || pa[i + 2] != pb[i + 2] { lo = min(lo, x); hi = max(hi, x) }
    } }
    return hi < 0 ? nil : (CGFloat(lo) / 2, CGFloat(hi + 1) / 2)
}

/// A sheet of moments, each strip at real 2x pixels, magnified 2x nearest-neighbour for the eye.
struct Shot { let name: String; let style: ECGGreetingView.Style; let text: String; let messages: [String]; let t: Double }
func sheet(_ shots: [Shot], _ path: String) {
    let mag: CGFloat = 2, sw = bw * 2 * mag, sh = bh * 2 * mag, row = sh + 26
    let (rep, g) = newSheet(Int(sw + 40), Int(row * CGFloat(shots.count) + 20))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    for (i, s) in shots.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - 10 - CGFloat(i + 1) * row + 6
        label(s.name, 20, y0 + sh + 4)
        let strip = stripPixels(makeView(s.style, s.text, s.messages, at: s.t))
        g.cgContext.draw(strip.cgImage!, in: CGRect(x: 20, y: y0, width: sw, height: sh))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, path)
}
func out(_ suffix: String) -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix)") }

print("\nMESSAGES")
for m in [ahmad, lecture, birthday, longNote, headsUp, headsUpLong] {
    print(String(format: "  %3.0f pt  %@", (m as NSString).size(withAttributes: [.font: font]).width, m))
}
print("  the lane between the hearts: welcome / heads-up 400 pt, defib 226 pt (wider lines slide)")

// the three lines after the everyday greeting
let s3 = G.messageSlots(.welcome, text: text, messages: three)
for (i, s) in s3.enumerated() {
    print(String(format: "  welcome slot %d: %.2f s for %.2f s%@", i, s.start, s.length,
                 s.scrollTo > s.scrollFrom + 0.5 ? "" : ""))
}
sheet([
    Shot(name: "welcome 8.70 s: the greeting, read", style: .welcome, text: text, messages: three, t: s3[0].start - 0.3),
    Shot(name: "8.85 s: the greeting makes way", style: .welcome, text: text, messages: three, t: s3[0].start - 0.15),
    Shot(name: "9.08 s: the hearts beat (lub), the first line fades in", style: .welcome, text: text, messages: three, t: s3[0].start + 0.08),
    Shot(name: "9.30 s: the mug nods", style: .welcome, text: text, messages: three, t: s3[0].start + 0.30),
    Shot(name: "10.5 s: Ahmad's note", style: .welcome, text: text, messages: three, t: s3[0].start + 1.5),
    Shot(name: "line 1 fading out", style: .welcome, text: text, messages: three, t: s3[1].start - 0.15),
    Shot(name: "line 2 fading in, the hearts beat (dub)", style: .welcome, text: text, messages: three, t: s3[1].start + 0.25),
    Shot(name: "the next class", style: .welcome, text: text, messages: three, t: s3[1].start + 1.5),
    Shot(name: "a birthday (the last line stays until the bar closes)", style: .welcome, text: text, messages: three, t: s3[2].start + s3[2].length),
], out("messages.png"))

// one short line, and long lines that have to slide
let s1 = G.messageSlots(.welcome, text: text, messages: [lecture])
let sd = G.messageSlots(.defib, text: text, messages: [ahmad])
let sl = G.messageSlots(.welcome, text: text, messages: [longNote])
sheet([
    Shot(name: "welcome + one short line", style: .welcome, text: text, messages: [lecture], t: s1[0].start + 1.5),
    Shot(name: "defib + Ahmad's note: too wide for the 226 pt lane, it starts at the left...", style: .defib, text: text, messages: [ahmad], t: sd[0].scrollFrom),
    Shot(name: "... slides ...", style: .defib, text: text, messages: [ahmad], t: (sd[0].scrollFrom + sd[0].scrollTo) / 2),
    Shot(name: "... and stops at its end", style: .defib, text: text, messages: [ahmad], t: sd[0].scrollTo + 0.5),
    Shot(name: "welcome + a long note, starting", style: .welcome, text: text, messages: [longNote], t: sl[0].scrollFrom),
    Shot(name: "welcome + a long note, half way", style: .welcome, text: text, messages: [longNote], t: (sl[0].scrollFrom + sl[0].scrollTo) / 2),
    Shot(name: "welcome + a long note, at its end", style: .welcome, text: text, messages: [longNote], t: sl[0].scrollTo),
], out("scroll.png"))

// the heads-up
let hu = G.holdTime(.headsUp, text: headsUp), huLong = G.holdTime(.headsUp, text: headsUpLong)
let huEnd = G.duration(.headsUp)
sheet([
    Shot(name: "heads-up 0.25 s: the first heart", style: .headsUp, text: headsUp, messages: [], t: 0.25),
    Shot(name: "heads-up 0.80 s: the sweep lights the line", style: .headsUp, text: headsUp, messages: [], t: 0.80),
    Shot(name: "heads-up 1.40 s: the last heart, the mug pops in", style: .headsUp, text: headsUp, messages: [], t: 1.40),
    Shot(name: "heads-up 1.75 s: the mug hops (surprised: class soon!)", style: .headsUp, text: headsUp, messages: [], t: 1.75),
    Shot(name: String(format: "heads-up %.1f s: until the bar closes", hu), style: .headsUp, text: headsUp, messages: [], t: hu),
    Shot(name: "a long heads-up: lit by the sweep, cut softly at the lane", style: .headsUp, text: headsUpLong, messages: [], t: huEnd),
    Shot(name: "a long heads-up: slid to its end", style: .headsUp, text: headsUpLong, messages: [], t: huLong),
], out("headsup.png"))

// the mug's nod, big: its zone only
do {
    let st = s3[0].start
    let times = [st - 0.05, st + 0.10, st + 0.20, st + 0.28, st + 0.40, st + 0.55]
    let z = G.mugZone, sc: CGFloat = 8, gap: CGFloat = 12
    let (rep, g) = newSheet(Int(CGFloat(times.count) * (z * sc + gap)) + 20, Int(30 * sc) + 50)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    for (i, t) in times.enumerated() {
        let strip = stripPixels(makeView(.welcome, text, three, at: t))
        let ox = 10 + CGFloat(i) * (z * sc + gap)
        label(String(format: "%+.2f s", t - st), ox, CGFloat(30) * sc + 28)
        let crop = strip.cgImage!.cropping(to: CGRect(x: (bw - z) * 2, y: 0, width: z * 2, height: 60))!
        g.cgContext.draw(crop, in: CGRect(x: ox, y: 10, width: z * sc, height: 30 * sc))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, out("nod.png"))
}

makeGIF(.welcome, to: out("messages.gif"), messages: three)
makeGIF(.defib, to: out("defib-scroll.gif"), messages: [ahmad])
makeGIF(.headsUp, to: out("headsup.gif"), text: headsUp)
makeGIF(.headsUp, to: out("headsup-long.gif"), text: headsUpLong)
print("wrote the messages, defib-scroll and heads-up GIFs")

print("\nCHECKS")
// every greeting the clock can give (Greeting.text, also the 🌍 bar's): its hours, and room to spare between the hearts
do {
    let byHour = (0..<24).map { Greeting.text(hour: $0) }
    let expect = (0..<24).map { h -> String in
        switch h { case 5..<12: return "☀️  Sabaho Loulou"; case 12..<18: return "👋  Hey Loulou"
                   case 18..<23: return "🌙  Bonsoir, Loulou"; default: return "✨  Still up, Loulou?" } }
    check("the greeting by the hour: Sabaho 5-12, Hey 12-18, Bonsoir 18-23, Still up 23-5", byHour == expect)
    check("two spaces after each emoji", Greeting.all.allSatisfy { $0.contains("  ") && !$0.contains("   ") && $0.split(separator: " ").count >= 2 })
    for g in Greeting.all {
        let w = (g as NSString).size(withAttributes: [.font: font]).width
        check("'\(g)' fits between the defibrillator's hearts", w < 226, String(format: "(%.0f pt of the 226 pt lane)", w))
        let v = makeView(.welcome, g, [], at: G.duration(.welcome) + 0.5)
        check("'\(g)': the same picture on both hosts", samePixels(stripPixels(v, flipped: true), stripPixels(v, flipped: false)))
    }
}
// timings: nothing about the approved greeting moves
check("welcome sweep still 7 s", G.duration(.welcome) == 7.0)
check("defib sweep still 13.5 s", G.duration(.defib) == 13.5)
for st in [ECGGreetingView.Style.welcome, .defib] {
    check("\(st): no messages -> held exactly duration + tail, as before", G.holdTime(st, text: text) == G.duration(st) + G.tail,
          String(format: "%.2f s", G.holdTime(st, text: text)))
}
check("heads-up is ~5 s", abs(hu - 5.0) < 0.01, String(format: "%.2f s", hu))
let huOver = (headsUpLong as NSString).size(withAttributes: [.font: font]).width - 400
check("a long heads-up finishes its slide before the bar closes", huLong >= huEnd + 0.8 + Double(huOver) / 50 + 1.0,
      String(format: "(%.0f pt to slide, %.2f s in all)", huOver, huLong))
let h3 = G.holdTime(.welcome, text: text, messages: three)
check("three lines: the hold covers every line", h3 == s3.last!.start + s3.last!.length && h3 > 9.0 + 9.0, String(format: "%.2f s", h3))
check("the first line waits for the greeting to be read", s3[0].start == G.duration(.welcome) + G.tail)
check("lines follow one another without a gap", zip(s3, s3.dropFirst()).allSatisfy { abs($0.start + $0.length - $1.start) < 1e-9 })
check("every line gets ~3 s or more", s3.allSatisfy { $0.length >= 3.0 })
check("a sliding line moves at 50 pt/s or slower (fast enough that a 140-character note does not hold the bar 40 s)", sd[0].scrollTo - sd[0].scrollFrom >= (430 - 226) / 50.0 * 0.5,
      String(format: "%.1f s to slide", sd[0].scrollTo - sd[0].scrollFrom))

// with no messages, the new draw path is the old picture (the first sheet and GIFs are compared with an older
// render outside this harness); here: the same moment with messages=[] and before any message starts agree
for (st, t) in [(ECGGreetingView.Style.welcome, 3.5), (.welcome, 8.65), (.defib, 4.0), (.defib, 15.15)] {
    check("\(st) \(t) s: queued messages change nothing before they start",
          samePixels(stripPixels(makeView(st, text, [], at: t)), stripPixels(makeView(st, text, three, at: t))))
}

// both hosts, every new picture
var hostShots: [(String, ECGGreetingView)] = []
for t in stride(from: 0.0, through: h3, by: 0.37) { hostShots.append((String(format: "welcome+3 %.2f", t), makeView(.welcome, text, three, at: t))) }
for t in stride(from: 0.0, through: G.holdTime(.defib, text: text, messages: [ahmad]), by: 0.61) {
    hostShots.append((String(format: "defib+note %.2f", t), makeView(.defib, text, [ahmad], at: t)))
}
for t in stride(from: 0.0, through: huLong, by: 0.23) { hostShots.append((String(format: "heads-up %.2f", t), makeView(.headsUp, headsUpLong, [], at: t))) }
let hostBad = hostShots.filter { !samePixels(stripPixels($0.1, flipped: true), stripPixels($0.1, flipped: false)) }
check("bottom-up and top-down hosts agree pixel for pixel", hostBad.isEmpty, "(\(hostShots.count) moments\(hostBad.isEmpty ? "" : ", first bad: " + hostBad[0].0))")
// ... and the right way up: the mug's feet are at the bottom of the strip
do {
    let rep = stripPixels(makeView(.welcome, text, three, at: s3[1].start + 1.5))
    var top = 60, bottom = -1
    for y in 0..<60 { for x in Int((bw - G.mugZone) * 2)..<Int(bw * 2) where rep.colorAt(x: x, y: y)!.brightnessComponent > 0.3 { top = min(top, y); bottom = max(bottom, y) } }
    check("right way up: the mug stands on the bottom edge", bottom >= 54 && top > 10, "(rows \(top)...\(bottom) of 60, top-down)")
}

// a sliding line stays between the hearts: compare with an empty line at the same moment
for (name, st, m, slot) in [("defib note", ECGGreetingView.Style.defib, ahmad, sd[0]), ("welcome long note", .welcome, longNote, sl[0])] {
    let first: CGFloat = st == .defib ? 520 * 0.40 : 34, last: CGFloat = 520 - 34
    for f in [0.0, 0.5, 1.0] {
        let t = slot.scrollFrom + (slot.scrollTo - slot.scrollFrom) * f
        let a = stripPixels(makeView(st, text, [m], at: t))
        let b = stripPixels(makeView(st, text, [""], at: t))
        let d = diffColumns(a, b)
        check("\(name) at \(Int(f * 100))% of its slide stays between the hearts",
              d.map { $0.0 >= first + 16 && $0.1 <= last - 16 } ?? false,
              d.map { String(format: "(x %.1f...%.1f, lane %.0f...%.0f)", $0.0, $0.1, first + 16, last - 16) } ?? "(nothing drawn)")
    }
}

// pulses: the heads-up taps twice (lub, dub) per heart, nothing else; messages add no haptics
for (st, msgs, txt) in [(ECGGreetingView.Style.headsUp, [String](), headsUp), (.welcome, three, text)] {
    let v = makeView(st, txt, msgs, at: 0)
    let kinds = v.schedule.map { "\($0.1)" }
    print("  \(st)\(msgs.isEmpty ? "" : " + messages"): pulses \(kinds.joined(separator: " ")) at " + v.schedule.map { String(format: "%.2f", $0.0) }.joined(separator: ", "))
}
check("heads-up: two hearts, lub-dub each", makeView(.headsUp, headsUp, [], at: 0).schedule.count == 4)
check("messages add no pulses", makeView(.welcome, text, three, at: 0).schedule.count == makeView(.welcome, text, [], at: 0).schedule.count)

// battery: redraws through the messages at 60 fps
do {
    let v = makeView(.welcome, text, three, at: 0)
    var before = 0.0, t = 0.0, ticks = 0, draws = 0, msgTicks = 0, msgDraws = 0
    while t < h3 {
        t = min(t + 1.0 / 60, h3)
        let d = v.changes(at: before) || v.changes(at: t)
        ticks += 1; if d { draws += 1 }
        if t >= s3[0].start { msgTicks += 1; if d { msgDraws += 1 } }
        before = t
    }
    print(String(format: "  redraws: %d of %d ticks in all; during the messages %d of %d (%.0f%%)", draws, ticks, msgDraws, msgTicks, 100.0 * Double(msgDraws) / Double(msgTicks)))
    check("a line that just sits is not redrawn", msgDraws < msgTicks / 2)
    let vs = makeView(.defib, text, [ahmad], at: 0), ts = G.messageSlots(.defib, text: text, messages: [ahmad])[0]
    check("a sliding line is redrawn all the way", stride(from: ts.scrollFrom, through: ts.scrollTo, by: 1.0 / 60).allSatisfy { vs.changes(at: $0) })
}

// battery: the timer itself sleeps while nothing moves. Run it as play() does (a tick every 1/60 s, or a jump to
// stillUntil) and prove, pixel for pixel, that every stretch it sleeps through really is still.
for (name, st, txt, msgs) in [("welcome + 3 lines", ECGGreetingView.Style.welcome, text, three),
                              ("defib + sliding note", .defib, text, [ahmad]), ("welcome + long note", .welcome, text, [longNote]),
                              ("heads-up", .headsUp, headsUp, []), ("long heads-up", .headsUp, headsUpLong, [])] {
    let v = makeView(st, txt, msgs, at: 0), dur = G.holdTime(st, text: txt, messages: msgs)
    var t = 0.0, ticks = 0
    var missed: Double? = nil
    while t < dur {
        var next = t + 1.0 / 60
        if let wake = v.stillUntil(t), wake > t {
            let still = stripPixels(makeView(st, txt, msgs, at: t))
            for u in [t + (wake - t) / 3, (t + wake) / 2, wake - 1e-3] where missed == nil {
                if !samePixels(still, stripPixels(makeView(st, txt, msgs, at: u))) { missed = u }
            }
            next = wake
        }
        t = min(next, dur); ticks += 1
    }
    check("\(name): the timer sleeps while still and misses nothing", missed == nil && ticks < Int(dur * 60),
          String(format: "(%d ticks instead of %d%@)", ticks, Int(dur * 60), missed.map { String(format: ", missed %.2f s", $0) } ?? ""))
}

print(failures == 0 ? "\nECG OK" : "\n\(failures) FAILED")
if failures > 0 { exit(1) }
