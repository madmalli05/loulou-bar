import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// The family cast, proved offscreen (src/FamilyArt.swift): the lineup by height measured in PIXELS (the order Ahmad,
// Baba, Loulou, Mama, Yasso and even 0.7 pt steps, the eyes in the same order), every member in every pose in both
// outfits at real 2x size magnified, the helpers (hands meet in a dabke line, handPoint is where the hand is drawn,
// the seated crown, lying length), a GIF of everyone walking and dancing, both hosts drawing the same pixels, the
// cost per figure at 60 fps (2x bitmap and a layer-backed window), sprites at >= 2x even through a 1x context, and that
// nothing in the cast keeps a timer. FamilyArt is pure drawing: no view, no timer of its own.
//   bash tools/preview.sh family /path/out.png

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
func label(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 13, color: NSColor = NSColor(white: 0.85, alpha: 1)) {
    (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: color])
}
func writeGIF(_ frames: [CGImage], _ path: String, fps: Double = 30) {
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
func upsideDown(_ a: NSBitmapImageRep) -> NSBitmapImageRep {
    let (fl, fg) = newSheet(a.pixelsWide, a.pixelsHigh)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
    fg.cgContext.translateBy(x: 0, y: CGFloat(a.pixelsHigh)); fg.cgContext.scaleBy(x: 1, y: -1)
    fg.cgContext.draw(a.cgImage!, in: CGRect(x: 0, y: 0, width: a.pixelsWide, height: a.pixelsHigh))
    NSGraphicsContext.restoreGraphicsState()
    return fl
}
func maxDiff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Int {
    var m = 0; let n = a.bytesPerRow * a.pixelsHigh
    for k in 0..<n { m = max(m, abs(Int(a.bitmapData![k]) - Int(b.bitmapData![k]))) }
    return m
}
let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }

/// Draws `body` top-down into a bitmap `w` x `h` points at `scale` px/pt, on `bg` (nil: transparent).
func render(_ w: CGFloat, _ h: CGFloat, scale: CGFloat = 2, bg: NSColor? = NSColor(srgbRed: 0.16, green: 0.10, blue: 0.24, alpha: 1),
            flipped: Bool = true, _ body: () -> Void) -> NSBitmapImageRep {
    let (rep, g) = newSheet(Int(w * scale), Int(h * scale))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    if let bg { bg.setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill() }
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
/// A bitmap magnified by an integer, nearest-neighbour (every real pixel a block), onto a sheet at (x, y) bottom-left.
func blit(_ rep: NSBitmapImageRep, into g: NSGraphicsContext, x: CGFloat, y: CGFloat, zoom: CGFloat) {
    g.cgContext.saveGState()
    g.cgContext.interpolationQuality = .none
    g.cgContext.draw(rep.cgImage!, in: CGRect(x: x, y: y, width: CGFloat(rep.pixelsWide) * zoom, height: CGFloat(rep.pixelsHigh) * zoom))
    g.cgContext.restoreGState()
}
/// The topmost painted row (alpha > 40) of a transparent render, in points from its top.
func topmostPainted(_ rep: NSBitmapImageRep, scale: CGFloat) -> CGFloat? {
    let d = rep.bitmapData!, bpr = rep.bytesPerRow
    for y in 0..<rep.pixelsHigh {
        for x in 0..<rep.pixelsWide where d[y * bpr + x * 4 + 3] > 40 { return CGFloat(y) / scale }
    }
    return nil
}
/// The x range of painted pixels in a transparent render, in points.
func paintedSpan(_ rep: NSBitmapImageRep, scale: CGFloat) -> (CGFloat, CGFloat)? {
    let d = rep.bitmapData!, bpr = rep.bytesPerRow
    var lo = Int.max, hi = Int.min
    for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide where d[y * bpr + x * 4 + 3] > 40 { lo = min(lo, x); hi = max(hi, x) } }
    return lo <= hi ? (CGFloat(lo) / scale, CGFloat(hi + 1) / scale) : nil
}

let members = FamilyMember.allCases
let poses = FamilyPose.allCases
let floorY: CGFloat = 29.4            // the soles in a 30 pt bar

// ============================================================ 1. The lineup by height, measured in pixels
print("1. the lineup by height (painted pixels, 8x, standing, t = 0.7)")
var crowns: [FamilyMember: CGFloat] = [:]
for m in members {
    // alone on a transparent bitmap, 8 px a point, soles at 40 pt: the topmost painted pixel is the crown
    let rep = render(40, 44, scale: 8, bg: nil) { FamilyArt.draw(m, pose: .stand, feet: CGPoint(x: 20, y: 40), t: 0.7) }
    let top = topmostPainted(rep, scale: 8)!
    crowns[m] = 40 - top
    let eye = 40 - FamilyArt.headCenter(m, pose: .stand, feet: CGPoint(x: 20, y: 40), t: 0.7).y
    print(String(format: "  %-7@ crown %5.2f pt (asked %4.1f)   head centre %5.2f pt above the floor", m.name as NSString, 40 - top, m.height, eye))
}
let order = members.sorted { crowns[$0]! > crowns[$1]! }
check("tallest to shortest is Ahmad, Baba, Loulou, Mama, Yasso", order == FamilyMember.byHeight, order.map(\.name).joined(separator: " > "))
let steps = zip(FamilyMember.byHeight, FamilyMember.byHeight.dropFirst()).map { crowns[$0]! - crowns[$1]! }
check("even steps of 0.7 pt (+-0.12), never a big gap", steps.allSatisfy { abs($0 - 0.7) <= 0.12 }, steps.map { String(format: "%.2f", $0) }.joined(separator: ", "))
check("every crown within 0.12 pt of its height", members.allSatisfy { abs(crowns[$0]! - $0.height) <= 0.12 })
let heads = FamilyMember.byHeight.map { FamilyArt.headCenter($0, pose: .stand, feet: CGPoint(x: 0, y: 40), t: 0.7).y }
check("the eyes come in the same order (no one's head sits higher than a taller one's)", zip(heads, heads.dropFirst()).allSatisfy { $0 < $1 })
check("everyone fits the 30 pt bar standing (soles at 29.4)", members.allSatisfy { floorY - crowns[$0]! >= 1.5 },
      String(format: "Ahmad's crown at %.1f pt from the top", floorY - crowns[.ahmad]!))

// ============================================================ 2. Every member, every pose, both outfits
print("\n2. every member in every pose, both outfits: real 2x pixels, magnified 3x")
let cellW: CGFloat = 34, cellH: CGFloat = 30
func cell(_ m: FamilyMember, _ pose: FamilyPose, _ o: FamilyOutfit, t: Double) -> NSBitmapImageRep {
    render(cellW, cellH) {
        if pose == .sleep {
            NSColor(srgbRed: 0.40, green: 0.24, blue: 0.16, alpha: 1).setFill(); NSRect(x: 0, y: 24, width: cellW, height: 6).fill()
            NSColor.white.setFill(); NSBezierPath(roundedRect: NSRect(x: 1, y: 22.5, width: 32, height: 3), xRadius: 1, yRadius: 1).fill()
            FamilyArt.draw(m, pose: pose, feet: CGPoint(x: 4, y: 23), t: t, outfit: o, scale: 1)
        } else if pose.seated {
            // a chair: its seat at seatHeight
            let seat = floorY - FamilyArt.seatHeight
            NSColor(srgbRed: 0.55, green: 0.34, blue: 0.22, alpha: 1).setFill()
            NSRect(x: 9, y: seat, width: 12, height: 1.2).fill(); NSRect(x: 10, y: seat, width: 1.2, height: floorY - seat).fill()
            NSRect(x: 9, y: seat - 9, width: 1.3, height: 9).fill()
            FamilyArt.draw(m, pose: pose, feet: CGPoint(x: 14, y: floorY), t: t, outfit: o)
            if pose == .eat {
                let top = floorY - FamilyArt.tableHeight
                NSColor(srgbRed: 0.85, green: 0.62, blue: 0.40, alpha: 1).setFill(); NSRect(x: 2, y: top, width: 30, height: 1.4).fill()
                NSColor(srgbRed: 0.98, green: 0.96, blue: 0.92, alpha: 1).setFill(); NSRect(x: 2, y: top + 1.4, width: 30, height: floorY - top - 1.4).fill()
            }
        } else {
            FamilyArt.draw(m, pose: pose, feet: CGPoint(x: 17, y: floorY), t: t, outfit: o)
        }
    }
}
/// The t to show each pose at: a moment where it reads (mid-wave, at the kick, the squeeze, the yawn...).
func showcase(_ pose: FamilyPose, _ m: FamilyMember) -> Double {
    switch pose {
    case .walk: return 0.12
    case .eat: return 0.62
    case .pass: return 1.0
    case .wave: return 0.1
    case .cheer: return 0.3
    case .dance: return 1.25
    case .flex: return 0.35
    case .laugh: return 0.08
    case .yawn: return 1.4
    case .hairFlip: return 0.62
    case .fixHair: return 0.55
    case .signature:
        switch m.signature {
        case .flex: return 0.35
        case .hairFlip: return 0.62
        case .laugh: return 0.08
        case .wave: return 0.1
        default: return 0.55
        }
    default: return 0.7
    }
}
for o in FamilyOutfit.allCases {
    let zoom: CGFloat = 3, cw = cellW * 2 * zoom, ch = cellH * 2 * zoom
    let labelW: CGFloat = 110
    let (sheet, g) = newSheet(Int(labelW + CGFloat(members.count) * (cw + 8) + 8), Int(CGFloat(poses.count) * (ch + 8) + 40))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: sheet.pixelsWide, height: sheet.pixelsHigh).fill()
    for (j, m) in members.enumerated() { label(m.name, labelW + CGFloat(j) * (cw + 8) + 8, CGFloat(sheet.pixelsHigh) - 28, size: 18) }
    for (i, pose) in poses.enumerated() {
        let y = CGFloat(sheet.pixelsHigh) - 40 - CGFloat(i + 1) * (ch + 8)
        label(pose.rawValue, 10, y + ch / 2 - 8, size: 16)
        for (j, m) in members.enumerated() {
            blit(cell(m, pose, o, t: showcase(pose, m)), into: g, x: labelW + CGFloat(j) * (cw + 8) + 8, y: y, zoom: zoom)
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    savePNG(sheet, path("poses-\(o.rawValue)"))
}
print("  wrote poses-everyday.png and poses-pajamas.png (\(poses.count) poses x \(members.count) members each)")

// ============================================================ 3. Close-ups: the lineup at real 2x pixels, magnified
print("\n3. close-ups of the lineup (real 2x pixels, magnified 5x nearest-neighbour)")
func lineup(_ o: FamilyOutfit, pose: FamilyPose = .stand, t: Double = 0.7) -> NSBitmapImageRep {
    render(96, 30) {
        for (i, m) in FamilyMember.byHeight.enumerated() {
            FamilyArt.draw(m, pose: pose, feet: CGPoint(x: 10 + CGFloat(i) * 19, y: floorY), t: t + Double(i) * 0.3, outfit: o)
        }
    }
}
do {
    let zoom: CGFloat = 5
    let rows: [(String, NSBitmapImageRep)] = [("everyday", lineup(.everyday)), ("pajamas", lineup(.pajamas)),
                                              ("sit", lineup(.everyday, pose: .sit)), ("signature", lineup(.everyday, pose: .signature, t: 0.35))]
    let w = CGFloat(rows[0].1.pixelsWide) * zoom, h = CGFloat(rows[0].1.pixelsHigh) * zoom
    let (sheet, g) = newSheet(Int(w), Int(CGFloat(rows.count) * (h + 6)))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: sheet.pixelsWide, height: sheet.pixelsHigh).fill()
    for (i, r) in rows.enumerated() { blit(r.1, into: g, x: 0, y: CGFloat(sheet.pixelsHigh) - CGFloat(i + 1) * (h + 6), zoom: zoom) }
    NSGraphicsContext.restoreGraphicsState()
    savePNG(sheet, path("lineup-zoom"))
}
do {
    // the faces: every member's head in the faces the poses use, real 2x, magnified 8x
    let facePoses: [(FamilyPose, Double)] = [(.stand, 0.7), (.wave, 0.1), (.laugh, 0.08), (.peace, 0.7), (.sleep, 0.7), (.yawn, 1.4), (.flex, 0.35)]
    let zoom: CGFloat = 8, fw: CGFloat = 18, fh: CGFloat = 15
    let (sheet, g) = newSheet(Int(CGFloat(facePoses.count) * (fw * 2 * zoom + 6)), Int(CGFloat(members.count) * (fh * 2 * zoom + 6)))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: sheet.pixelsWide, height: sheet.pixelsHigh).fill()
    for (i, m) in FamilyMember.byHeight.enumerated() {
        for (j, (pose, t)) in facePoses.enumerated() {
            let c = pose == .sleep ? FamilyArt.headCenter(m, pose: pose, feet: CGPoint(x: 0, y: 20), t: t) : FamilyArt.headCenter(m, pose: pose, feet: CGPoint(x: 0, y: 30), t: t)
            let rep = render(fw, fh) {
                FamilyArt.draw(m, pose: pose, feet: CGPoint(x: fw / 2 - c.x, y: (pose == .sleep ? 20 : 30) - c.y + fh / 2), t: t)
            }
            blit(rep, into: g, x: CGFloat(j) * (fw * 2 * zoom + 6), y: CGFloat(sheet.pixelsHigh) - CGFloat(i + 1) * (fh * 2 * zoom + 6), zoom: zoom)
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    savePNG(sheet, path("faces-zoom"))
}

// ============================================================ 4. The helpers tell the truth
print("\n4. the helpers: handPoint is where the hand is drawn, hands meet in the dabke, seats, beds, blinks, the bar's edges")
do {
    // handPoint: the hand's middle is painted, for every member, pose and hand, at several moments
    var misses: [String] = [], tested = 0
    let feet = CGPoint(x: 30, y: 40)
    for m in members { for pose in poses { for t in [0.1, 0.45, 0.9, 1.6] {
        let rep = render(60, 46, scale: 4, bg: nil) { FamilyArt.draw(m, pose: pose, feet: feet, t: t) }
        for hand in [FamilyHand.front, .back] {
            let h = FamilyArt.handPoint(m, pose: pose, hand: hand, feet: feet, t: t)
            let x = Int(h.x * 4), y = Int(h.y * 4)
            tested += 1
            guard x >= 0, y >= 0, x < rep.pixelsWide, y < rep.pixelsHigh,
                  rep.bitmapData![y * rep.bytesPerRow + x * 4 + 3] > 200 else { misses.append("\(m.name) \(pose.rawValue) \(hand) t=\(t)"); continue }
        }
    } } }
    check("handPoint lands on the painted hand (\(tested) hands)", misses.isEmpty, misses.prefix(6).joined(separator: "; "))

    // the dabke: the two held hands of every pair are one point, every frame, any order, any spacing
    var worst: CGFloat = 0
    for order in [FamilyMember.byHeight, FamilyMember.allCases, Array(FamilyMember.byHeight.reversed()), [.loulou, .ahmad, .yasso, .mama, .baba]] {
        for spacing in [12.0, 13.5, 15.0] as [CGFloat] {
            for k in 0..<240 {
                for pair in FamilyArt.dabkeHands(order, leadX: 400, feet: floorY, t: Double(k) / 60, spacing: spacing) {
                    worst = max(worst, hypot(pair.back.x - pair.front.x, pair.back.y - pair.front.y))
                }
            }
        }
    }
    check("dabke: held hands meet exactly (4 s at 60 fps, 4 orders, 12-15 pt apart)", worst < 0.05, String(format: "worst gap %.3f pt", worst))

    // seated: the crown the helper promises is where the pixels end
    var seatErr: CGFloat = 0
    for m in members {
        let rep = render(40, 44, scale: 8, bg: nil) { FamilyArt.draw(m, pose: .sit, feet: CGPoint(x: 20, y: 40), t: 0.7) }
        seatErr = max(seatErr, abs((40 - topmostPainted(rep, scale: 8)!) - FamilyArt.seatedCrown(m)))
    }
    check("seatedCrown matches the painted seated crown", seatErr < 0.3, String(format: "worst %.2f pt; seated crowns %@", seatErr,
          members.map { String(format: "%@ %.1f", $0.name, FamilyArt.seatedCrown($0)) }.joined(separator: ", ")))

    // lying: the length the helper promises is about the painted length
    var lieDetail: [String] = [], lieOK = true
    for m in members {
        let rep = render(46, 30, scale: 4, bg: nil) { FamilyArt.draw(m, pose: .sleep, feet: CGPoint(x: 6, y: 26), t: 0.7) }
        let (lo, hi) = paintedSpan(rep, scale: 4)!
        let L = FamilyArt.lyingLength(m)
        lieOK = lieOK && abs((hi - lo) - L) < 1.2
        lieDetail.append(String(format: "%@ %.1f/%.1f", m.name, hi - lo, L))
    }
    check("lyingLength is the sleeper's painted length (+-1.2 pt)", lieOK, lieDetail.joined(separator: ", "))

    // blinks: everyone blinks, on their own rhythm, and is not forever blinking
    var blinkDetail: [String] = [], blinkOK = true
    for m in members {
        var shut = 0, blinks = 0, was = false
        for k in 0..<(20 * 60) {
            let b = FamilyArt.blink(m, t: Double(k) / 60) > 0.5
            if b { shut += 1 }
            if b && !was { blinks += 1 }
            was = b
        }
        let frac = Double(shut) / Double(20 * 60)
        blinkOK = blinkOK && blinks >= 4 && frac < 0.08
        blinkDetail.append("\(m.name) \(blinks)")
    }
    check("everyone blinks every few seconds (blinks in 20 s)", blinkOK, blinkDetail.joined(separator: ", "))
    let firsts = members.map { m in (0..<600).first { FamilyArt.blink(m, t: Double($0) / 60) > 0.5 } ?? -1 }
    check("nobody blinks in unison with everyone", Set(firsts).count == members.count)

    // the dabke counts: step, step, kick, stomp, and the line travels on the steps only
    let beats = (0..<8).map { FamilyArt.dabkeBeat(Double($0) * 0.5 + 0.25).index }
    let still = abs(FamilyArt.dabkeTravel(1.3) - FamilyArt.dabkeTravel(1.9)) < 0.001
    check("dabkeBeat counts beats; dabkeTravel holds still on kick and stomp", beats == Array(0..<8) && still && FamilyArt.dabkeTravel(4.0) > FamilyArt.dabkeTravel(2.0))

    // the bar: in every pose at every moment, nothing goes above the top of a 30 pt bar with the soles at 29.4
    var highest: (CGFloat, String) = (99, "")
    for m in members { for pose in poses where pose != .sleep { for k in 0..<24 {
        let t = Double(k) * 0.125
        let rep = render(44, 36, scale: 2, bg: nil) { FamilyArt.draw(m, pose: pose, feet: CGPoint(x: 22, y: 35.4), t: t) }
        if let top = topmostPainted(rep, scale: 2), top - 6 < highest.0 { highest = (top - 6, "\(m.name) \(pose.rawValue) t=\(t)") }
    } } }
    check("every pose stays inside the 30 pt bar (soles at 29.4)", highest.0 >= 0, String(format: "highest paint %.1f pt from the top (%@)", highest.0, highest.1))

    // facing -1 is the exact mirror of facing 1, in every pose
    var worstMirror = 0.0, worstMirrorPose = ""
    for m in members { for pose in poses {
        let feet = CGPoint(x: 25, y: pose == .sleep ? 22 : floorY)
        let right = render(50, 30, bg: nil) { FamilyArt.draw(m, pose: pose, feet: feet, t: 0.8) }
        let left = render(50, 30, bg: nil) { FamilyArt.draw(m, pose: pose, feet: feet, t: 0.8, facing: -1) }
        // mirror `left` about x = 25 pt (the bitmap's middle)
        let (mir, mg) = newSheet(left.pixelsWide, left.pixelsHigh)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = mg
        mg.cgContext.translateBy(x: CGFloat(left.pixelsWide), y: 0); mg.cgContext.scaleBy(x: -1, y: 1)
        mg.cgContext.draw(left.cgImage!, in: CGRect(x: 0, y: 0, width: left.pixelsWide, height: left.pixelsHigh))
        NSGraphicsContext.restoreGraphicsState()
        let d = meanDiff(right, mir)
        if d > worstMirror { worstMirror = d; worstMirrorPose = "\(m.name) \(pose.rawValue)" }
    } }
    check("facing left is the mirror of facing right, every member and pose", worstMirror < 0.05,
          String(format: "worst mean difference %.4f / 255 (%@)", worstMirror, worstMirrorPose))

    // shoulderPoint is on the shoulder (painted, near the top of the torso)
    var shoulderMiss: [String] = []
    for m in members {
        let feet = CGPoint(x: 30, y: 40)
        let rep = render(60, 46, scale: 4, bg: nil) { FamilyArt.draw(m, pose: .stand, feet: feet, t: 0.7) }
        for side in [FamilyHand.front, .back] {
            let q = FamilyArt.shoulderPoint(m, side: side, pose: .stand, feet: feet, t: 0.7)
            let x = Int(q.x * 4), y = Int((q.y + 0.6) * 4)
            if rep.bitmapData![y * rep.bytesPerRow + x * 4 + 3] < 200 { shoulderMiss.append("\(m.name) \(side)") }
        }
    }
    check("shoulderPoint is on the painted shoulder", shoulderMiss.isEmpty, shoulderMiss.joined(separator: ", "))

    // pure: the same moment draws the same pixels
    let a = render(40, 30) { FamilyArt.draw(.yasso, pose: .hairFlip, feet: CGPoint(x: 20, y: floorY), t: 0.62) }
    let b = render(40, 30) { FamilyArt.draw(.yasso, pose: .hairFlip, feet: CGPoint(x: 20, y: floorY), t: 0.62) }
    check("pure drawing: the same moment, the same pixels", maxDiff(a, b) == 0)
}

// ============================================================ 5. Scenes at real size, both hosts
print("\n5. the cast at real size on the bar (988 and 572 pt), both hosts")
/// A test view drawn the way every bar view is: the host may be flipped or not, the view flips itself top-down
/// (PomodoroView.draw's pattern), then the scene draws.
final class CastView: NSView {
    var scene: (CGFloat) -> Void = { _ in }
    override func draw(_ dirty: NSRect) {
        guard let host = NSGraphicsContext.current else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if !host.isFlipped {
            let cg = host.cgContext
            cg.translateBy(x: 0, y: bounds.minY + bounds.maxY)
            cg.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        }
        scene(bounds.width)
    }
}
func renderView(_ v: NSView, flipped: Bool, scale: CGFloat = 2) -> NSBitmapImageRep {
    let W = v.bounds.width, H = v.bounds.height
    let (rep, g) = newSheet(Int(W * scale), Int(H * scale))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor.black.setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    let cg = g.cgContext
    cg.saveGState()
    cg.scaleBy(x: scale, y: scale)
    if flipped { cg.translateBy(x: 0, y: H); cg.scaleBy(x: 1, y: -1) }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: flipped)
    v.draw(v.bounds)
    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}
let warmBG = NSColor(srgbRed: 0.18, green: 0.10, blue: 0.20, alpha: 1)
func backdrop(_ W: CGFloat, floor: NSColor = NSColor(srgbRed: 0.42, green: 0.27, blue: 0.20, alpha: 1)) {
    warmBG.setFill(); NSRect(x: 0, y: 0, width: W, height: 30).fill()
    floor.setFill(); NSRect(x: 0, y: floorY - 0.4, width: W, height: 30 - floorY + 0.4).fill()
}
enum Demo: String, CaseIterable { case lineup, signatures, pajamas, walk, dabke, lunch, hugs, goodnight }
func drawDemo(_ d: Demo, W: CGFloat, t: Double) {
    let cx = W / 2
    switch d {
    case .lineup, .pajamas:
        backdrop(W)
        for (i, m) in FamilyMember.byHeight.enumerated() {
            FamilyArt.draw(m, pose: .stand, feet: CGPoint(x: cx + CGFloat(i - 2) * 22, y: floorY), t: t + Double(i) * 0.4, outfit: d == .pajamas ? .pajamas : .everyday)
        }
        if d == .lineup {
            label("Ahmad  Baba  Loulou  Mama  Yasso", 4, 2, size: 0.1)   // nothing: a placeholder keeps the font cache warm
        }
    case .signatures:
        backdrop(W)
        for (i, m) in FamilyMember.byHeight.enumerated() {
            FamilyArt.draw(m, pose: .signature, feet: CGPoint(x: cx + CGFloat(i - 2) * 26, y: floorY), t: t + Double(i) * 0.25)
        }
    case .walk:
        backdrop(W)
        let speed: CGFloat = 14
        for (i, m) in [FamilyMember.baba, .mama, .yasso, .loulou, .ahmad].enumerated() {
            let x0 = CGFloat(i) * 24 + speed * CGFloat(t)
            let x = (x0 + 40).truncatingRemainder(dividingBy: W + 60) - 30
            FamilyArt.draw(m, pose: i == 1 ? .carry : .walk, feet: CGPoint(x: x, y: floorY), t: t + Double(i) * 0.21, walking: true,
                           prop: i == 1 ? .tray : nil)
        }
    case .dabke:
        backdrop(W, floor: NSColor(srgbRed: 0.50, green: 0.30, blue: 0.18, alpha: 1))
        FamilyArt.dabkeLine([.loulou, .ahmad, .yasso, .mama, .baba], leadX: cx + 30 + FamilyArt.dabkeTravel(t).truncatingRemainder(dividingBy: 26.4) - 13, feet: floorY, t: t)
    case .lunch:
        backdrop(W)
        // the table, the family behind it: Baba at the head, everyone eating, Loulou passing a plate, Mama bringing the platter
        let tableTop = floorY - FamilyArt.tableHeight
        let seats: [(FamilyMember, FamilyPose, CGFloat)] = [(.baba, .eat, -36), (.yasso, .eat, -18), (.loulou, .pass, 0), (.ahmad, .eat, 18)]
        for (m, pose, dx) in seats { FamilyArt.draw(m, pose: pose, feet: CGPoint(x: cx + dx, y: floorY), t: t + Double(dx) * 0.03, seated: true) }
        NSColor(srgbRed: 0.86, green: 0.64, blue: 0.42, alpha: 1).setFill(); NSRect(x: cx - 48, y: tableTop, width: 80, height: 1.4).fill()
        NSColor(srgbRed: 0.96, green: 0.93, blue: 0.86, alpha: 1).setFill(); NSRect(x: cx - 47, y: tableTop + 1.4, width: 78, height: floorY - tableTop - 1.4).fill()
        FamilyArt.drawProp(.bowl, at: CGPoint(x: cx - 27, y: tableTop - 1.2))
        FamilyArt.drawProp(.plate, at: CGPoint(x: cx + 9, y: tableTop - 1.0))
        FamilyArt.draw(.mama, pose: .carry, feet: CGPoint(x: cx + 46, y: floorY), t: t, facing: -1)
    case .hugs:
        backdrop(W)
        FamilyArt.drawHug(.mama, .loulou, x: cx - 30, feet: floorY, t: t)
        FamilyArt.drawHug(.baba, .yasso, x: cx + 4, feet: floorY, t: t + 0.7)
        FamilyArt.draw(.ahmad, pose: .peace, feet: CGPoint(x: cx + 34, y: floorY), t: t, facing: -1)
    case .goodnight:
        backdrop(W, floor: NSColor(srgbRed: 0.20, green: 0.14, blue: 0.30, alpha: 1))
        NSColor(srgbRed: 0.05, green: 0.06, blue: 0.20, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: floorY - 0.4).fill()
        for (i, m) in [FamilyMember.baba, .mama, .loulou].enumerated() {
            let x0 = cx - 70 + CGFloat(i) * 36
            let top = floorY - 6
            NSColor(srgbRed: 0.45, green: 0.28, blue: 0.18, alpha: 1).setFill(); NSRect(x: x0 - 2, y: top, width: 33, height: 4.6).fill()
            NSColor.white.setFill(); NSBezierPath(roundedRect: NSRect(x: x0 + 20, y: top - 3.0, width: 9, height: 3.4), xRadius: 1.5, yRadius: 1.5).fill()
            FamilyArt.draw(m, pose: .sleep, feet: CGPoint(x: x0, y: top), t: t, outfit: .pajamas)
            FamilyArt.drawBlanket(over: m, feet: CGPoint(x: x0, y: top), t: t)
            FamilyArt.drawZzz(at: CGPoint(x: x0 + 24, y: top - 14), t: t + Double(i) * 0.9)
        }
        FamilyArt.draw(.yasso, pose: .yawn, feet: CGPoint(x: cx + 46, y: floorY), t: t + 0.3, facing: -1, outfit: .pajamas)
        FamilyArt.draw(.ahmad, pose: .walk, feet: CGPoint(x: cx + 66, y: floorY), t: t, facing: -1, outfit: .pajamas)
    }
}
do {
    var worstHost = 0, worstMean = 0.0, apart = 999.0
    for W in [988.0, 572.0] as [CGFloat] {
        let v = CastView(frame: NSRect(x: 0, y: 0, width: W, height: 30))
        let demos = Demo.allCases
        let (sheet, g) = newSheet(Int(W * 2), demos.count * 66)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: sheet.pixelsWide, height: sheet.pixelsHigh).fill()
        for (i, d) in demos.enumerated() {
            v.scene = { w in drawDemo(d, W: w, t: 1.25) }
            let td = renderView(v, flipped: true), bu = renderView(v, flipped: false)
            worstHost = max(worstHost, maxDiff(td, bu))
            worstMean = max(worstMean, meanDiff(td, bu))
            apart = min(apart, meanDiff(td, upsideDown(td)))
            g.cgContext.draw(td.cgImage!, in: CGRect(x: 0, y: CGFloat(sheet.pixelsHigh) - CGFloat(i + 1) * 66, width: W * 2, height: 60))
        }
        NSGraphicsContext.restoreGraphicsState()
        savePNG(sheet, path("bar-\(Int(W))"))
    }
    check("both hosts (top-down and bottom-up) draw the same picture, every scene at 988 and 572 pt",
          worstMean < 0.05 && worstHost <= 2 && apart > 2,
          String(format: "worst mean difference %.4f / 255, largest %d / 255 (anti-aliasing); upside down would be %.1f", worstMean, worstHost, apart))
    // close-ups of the real-size bar, magnified 3x nearest-neighbour
    let v = CastView(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    let picks: [(Demo, CGFloat, CGFloat)] = [(.dabke, 494 - 60, 160), (.lunch, 494 - 60, 130), (.hugs, 494 - 55, 110), (.goodnight, 494 - 80, 170), (.walk, 0, 160)]
    let zoom: CGFloat = 3
    let (sheet, g) = newSheet(Int(170 * 2 * zoom), Int(CGFloat(picks.count) * (60 * zoom + 8)))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: sheet.pixelsWide, height: sheet.pixelsHigh).fill()
    for (i, (d, x0, w)) in picks.enumerated() {
        v.scene = { ww in drawDemo(d, W: ww, t: 1.25) }
        let full = renderView(v, flipped: true)
        let crop = full.cgImage!.cropping(to: CGRect(x: x0 * 2, y: 0, width: w * 2, height: 60))!
        g.cgContext.interpolationQuality = .none
        g.cgContext.draw(crop, in: CGRect(x: 0, y: CGFloat(sheet.pixelsHigh) - CGFloat(i + 1) * (60 * zoom + 8), width: w * 2 * zoom, height: 60 * zoom))
    }
    NSGraphicsContext.restoreGraphicsState()
    savePNG(sheet, path("bar-zoom"))
    print("  wrote bar-988.png, bar-572.png (every scene at real 2x pixels) and bar-zoom.png (3x close-ups)")
}

// ============================================================ 6. GIFs
print("\n6. GIFs: everyone walking, the dabke, the signatures (60 fps ticks, every other frame kept: a GIF cannot hold 60)")
for (d, W, secs) in [(Demo.walk, 572.0, 4.0), (.dabke, 572.0, 4.0), (.signatures, 572.0, 3.0), (.lunch, 572.0, 3.0), (.goodnight, 572.0, 3.6)] as [(Demo, CGFloat, Double)] {
    let v = CastView(frame: NSRect(x: 0, y: 0, width: W, height: 30))
    var frames: [CGImage] = []
    var k = 0
    while Double(k) / 60 < secs {
        if k % 2 == 0 {
            let t = Double(k) / 60
            v.scene = { w in drawDemo(d, W: w, t: t) }
            frames.append(renderView(v, flipped: true).cgImage!)
        }
        k += 1
    }
    writeGIF(frames, path(d.rawValue, "gif"))
    print("  \(d.rawValue): \(k) ticks, \(frames.count) frames at 30 fps, \(Int(W)) pt at 2x")
}

// ============================================================ 7. What a figure costs
print("\n7. cost at 60 fps (a frame is 16.7 ms)")
do {
    // one person, every pose, into a 2x bitmap
    let (rep, g) = newSheet(80, 64)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    let cg = g.cgContext
    cg.scaleBy(x: 2, y: 2); cg.translateBy(x: 0, y: 32); cg.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
    var worstPose = (0.0, ""), all: [Double] = []
    var byPerson: [String: [Double]] = [:]
    for m in members {
        for pose in poses {
            for o in FamilyOutfit.allCases {
                var times: [Double] = []
                for k in 0..<24 {
                    let t0 = CACurrentMediaTime()
                    FamilyArt.draw(m, pose: pose, feet: CGPoint(x: 20, y: 30), t: Double(k) / 60, outfit: o)
                    times.append((CACurrentMediaTime() - t0) * 1000)
                }
                times.sort()
                let med = times[times.count / 2]
                all.append(med)
                byPerson["\(m.name) \(o.rawValue)", default: []].append(med)
                if med > worstPose.0 { worstPose = (med, "\(m.name) \(pose.rawValue) \(o.rawValue)") }
            }
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    _ = rep
    all.sort()
    for m in members {
        let parts = FamilyOutfit.allCases.map { o -> String in
            let v = byPerson["\(m.name) \(o.rawValue)"]!.sorted()
            return String(format: "%@ %.3f", o.rawValue, v[v.count / 2])
        }
        print("    \(m.name): " + parts.joined(separator: ", ") + " ms")
    }
    print(String(format: "  one person (2x bitmap): median %.3f ms, worst %.3f ms (%@)", all[all.count / 2], worstPose.0, worstPose.1))
    check("one person costs under a millisecond, every pose and outfit (this harness is an unoptimised build; the app's -O is ~30% faster)", worstPose.0 < 1.0)

    // a whole scene through a layer-backed window, the way the bar draws
    func measure(_ d: Demo, width: CGFloat) -> (Double, Double) {
        let v = CastView(frame: NSRect(x: 0, y: 0, width: width, height: 30))
        var t = 0.0
        v.scene = { w in drawDemo(d, W: w, t: t) }
        let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: width, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 30))
        root.wantsLayer = true
        win.contentView = root
        root.addSubview(v)
        win.orderFrontRegardless()
        v.needsDisplay = true; v.displayIfNeeded(); CATransaction.flush()
        var times: [Double] = []
        for k in 0..<60 {
            t = Double(k) / 60
            v.needsDisplay = true
            let t0 = CACurrentMediaTime()
            v.displayIfNeeded()
            CATransaction.flush()
            times.append((CACurrentMediaTime() - t0) * 1000)
        }
        win.orderOut(nil)
        times.sort()
        return (times[times.count / 2], times.last!)
    }
    var worstScene = 0.0
    for d in [Demo.dabke, .lunch, .goodnight, .walk] {
        let (med, worst) = measure(d, width: 988)
        worstScene = max(worstScene, med)
        print(String(format: "  %-10@ (5 people + a little set) layer-backed window, 988 pt: median %.2f ms, worst %.2f ms", d.rawValue as NSString, med, worst))
    }
    check("a scene of the whole family draws in under 5 ms a frame (layer-backed window)", worstScene < 5)
}

// ============================================================ 8. Sprites: never under 2x
print("\n8. sprites (one person pre-drawn) at >= 2x pixels, even when built through a 1x context")
do {
    let (one, g1) = newSheet(100, 30)                   // a 1x context is current while the sprite is built
    _ = one
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g1
    let s1 = FamilyArt.sprite(.loulou, pose: .sleep, t: 0.7, outfit: .pajamas, pixelScale: 1)!
    let s2 = FamilyArt.sprite(.ahmad, pose: .sit, t: 0.7)!
    let s3 = FamilyArt.sprite(.yasso, pose: .stand, t: 0.7, pixelScale: 3)!
    NSGraphicsContext.restoreGraphicsState()
    check("a sprite asked for at 1x is built at 2x", s1.pixelScale >= 2 && CGFloat(s1.image.width) >= s1.rect.width * 2 - 0.5,
          "\(s1.image.width) x \(s1.image.height) px for \(Int(s1.rect.width)) x \(Int(s1.rect.height)) pt")
    check("sprites follow a finer screen (3x asked, 3x built)", s3.pixelScale >= 3 && s2.pixelScale >= 2)
    // drawn back at point size it is the same picture as drawing the person
    let direct = render(40, 30) { FamilyArt.draw(.ahmad, pose: .sit, feet: CGPoint(x: 20, y: floorY), t: 0.7) }
    let viaSprite = render(40, 30) { s2.draw(feet: CGPoint(x: 20, y: floorY)) }
    var total = 0.0
    let n = direct.bytesPerRow * direct.pixelsHigh
    for k in 0..<n { total += abs(Double(direct.bitmapData![k]) - Double(viaSprite.bitmapData![k])) }
    let mean = total / Double(n)
    check("a sprite drawn back is the same picture as the person drawn straight in", mean < 1.0, String(format: "mean difference %.3f / 255", mean))
}

// ============================================================ 9. Nothing ticks
print("\n9. no timers, no views to wire: the cast is pure drawing")
do {
    let src = FileManager.default.currentDirectoryPath + "/src/FamilyArt.swift"
    if let text = try? String(contentsOfFile: src, encoding: .utf8) {
        let forbidden = ["Timer", "asyncAfter", "DispatchQueue", "CADisplayLink", "perform(", "Log.write", "UserDefaults"]
        let found = forbidden.filter { text.contains($0) }
        check("src/FamilyArt.swift keeps no timer, queue, log or saved state", found.isEmpty, found.joined(separator: ", "))
        let views = ["NSButton", ": NSView", "NSView {"].filter { text.contains($0) }
        check("it defines no view (nothing to wire: the scenes that use it are checked with tapViewWiringProblem)", views.isEmpty)
    } else {
        print("  (run from the worktree root to scan src/FamilyArt.swift)")
    }
}

// ============================================================ 10. A colour made fresh every frame keeps its own gradient
print("\n10. colours made fresh every frame each get their own gradient (v1.43's sleepers' blankets flickered on her bar)")
do {
    // red, green and blue blankets in turn, each a NEW NSColor freed right after (the house makes its duvet colours
    // fresh every frame); a cache keyed by the object's address handed a freed colour's gradient to the next one
    let want: [(String, CGFloat, CGFloat, CGFloat)] = [("red", 1, 0, 0), ("green", 0, 1, 0), ("blue", 0, 0, 1)]
    var wrong: [String] = []
    for i in 0..<300 {
        let (name, r, gr, b) = want[i % 3]
        let (rep, ctx) = newSheet(160, 60)
        autoreleasepool {
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
            let top = NSColor(srgbRed: r, green: gr, blue: b, alpha: 1)
            let bottom = NSColor(srgbRed: r * 0.7, green: gr * 0.7, blue: b * 0.7, alpha: 1)
            FamilyArt.drawBlanket(over: .baba, feet: CGPoint(x: 20, y: 45), t: 0, scale: 2, color: top, shade: bottom)
            NSGraphicsContext.restoreGraphicsState()
        }
        // count the strongly single-channel pixels: the blanket's body must be the colour asked for, and only that
        var counts = [0, 0, 0]
        let px = rep.bitmapData!
        for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide {
            let o = y * rep.bytesPerRow + x * 4
            let c = [Int(px[o]), Int(px[o + 1]), Int(px[o + 2])]
            for k in 0..<3 where c[k] > 128 && c[(k + 1) % 3] < 50 && c[(k + 2) % 3] < 50 { counts[k] += 1 }
        } }
        let k = i % 3
        if !(counts[k] > 50 && counts[(k + 1) % 3] == 0 && counts[(k + 2) % 3] == 0) {
            wrong.append("frame \(i) asked \(name), got r/g/b \(counts)")
        }
    }
    check("smoke test (cannot reproduce the address reuse offscreen): 300 frames of red/green/blue blankets come out as asked", wrong.isEmpty,
          wrong.isEmpty ? "" : "\(wrong.count) wrong, e.g. \(wrong.prefix(3).joined(separator: "; "))")
    // whether a freed colour's address comes back as another colour depends on everything else the app allocates,
    // so check the property itself: the cache is keyed by what the colours ARE, never by which objects they are
    let duvetA = NSColor(srgbRed: 0.78, green: 0.26, blue: 0.32, alpha: 1), shadeA = NSColor(srgbRed: 0.60, green: 0.16, blue: 0.24, alpha: 1)
    let duvetB = NSColor(srgbRed: 0.78, green: 0.26, blue: 0.32, alpha: 1), shadeB = NSColor(srgbRed: 0.60, green: 0.16, blue: 0.24, alpha: 1)
    let orange = NSColor(srgbRed: 1.0, green: 0.72, blue: 0.36, alpha: 1)
    let kA = FamilyArt.gradientKey(duvetA, shadeA), kB = FamilyArt.gradientKey(duvetB, shadeB), kO = FamilyArt.gradientKey(orange, shadeA)
    check("two different colour objects with the same colours share one gradient key (identity never matters)", kA != nil && kA == kB)
    check("different colours never share a gradient key", kA != nil && kO != nil && kA != kO)
    withExtendedLifetime([duvetA, shadeA, duvetB, shadeB, orange]) {}
}

// ============================================================ summary
print(failures == 0 ? "\nALL CHECKS PASS" : "\n\(failures) CHECK(S) FAILED")
exit(failures == 0 ? 0 : 1)
