import Cocoa
_ = NSApplication.shared

// The lab range quiz, proved offscreen: every lab parses, 5,000 generated questions are well-formed (three
// different choices, exactly one right, decoys believable and formatted like the real range), scoring and
// streaks behave, and stills of every state (the answer buttons drawn the way the Touch Bar shows them).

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
struct Rng { var s: UInt64
    mutating func next() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) } }
var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") { print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)"); if !ok { failures += 1 } }
let outPath = CommandLine.arguments[1]

print("the lab book:")
let unparsed = LabBook.values.filter { LabRange($0.range) == nil }.map { $0.abbr }
check("every lab range parses", unparsed.isEmpty, unparsed.isEmpty ? "(\(LabBook.values.count) labs)" : "(\(unparsed))")
check("formatting a range gives back the book's text", LabBook.values.allSatisfy { LabRange($0.range)!.text == $0.range },
      "(\(LabBook.values.filter { LabRange($0.range)!.text != $0.range }.map { "\($0.abbr): \(LabRange($0.range)!.text) vs \($0.range)" }))")

print("\n5,000 generated questions:")
var rng = Rng(s: 42)
let e = QuizEngine(random: { rng.next() })
var bad: [String] = []
var siblingDecoys = 0, repeats = 0, perLab: [String: Int] = [:]
var lastAbbrs: [String] = []
var exampleBySibling = ""
for _ in 0..<5000 {
    e.next()
    let q = e.question!
    perLab[q.lab.abbr, default: 0] += 1
    if lastAbbrs.suffix(4).contains(q.lab.abbr) { repeats += 1 }
    lastAbbrs.append(q.lab.abbr)
    let truth = LabRange(q.lab.range)!.text
    if q.choices.count != 3 || Set(q.choices).count != 3 { bad.append("\(q.lab.abbr): choices \(q.choices)") }
    if q.choices.filter({ $0 == truth }).count != 1 || q.choices[q.correct] != truth { bad.append("\(q.lab.abbr): truth not exactly once") }
    let tr = LabRange(q.lab.range)!
    for c in q.choices where c != truth {
        guard let r = LabRange(c) else { bad.append("\(q.lab.abbr): decoy \(c) does not parse"); continue }
        if (r.low ?? 1) <= 0 || r.high <= 0 { bad.append("\(q.lab.abbr): decoy \(c) not positive") }
        if r.decimals != tr.decimals { bad.append("\(q.lab.abbr): decoy \(c) formatted differently from \(truth)") }
        if (r.low == nil) != (tr.low == nil) { bad.append("\(q.lab.abbr): decoy \(c) is a different kind of range") }
        if let sib = LabBook.values.first(where: { $0.abbr != q.lab.abbr && $0.units == q.lab.units && LabRange($0.range)?.text == c }) {
            siblingDecoys += 1
            if exampleBySibling.isEmpty { exampleBySibling = "e.g. \(sib.abbr)'s \(c) offered for \(q.lab.abbr) (\(truth))" }
        }
    }
}
let kinds = Set(bad.map { $0.components(separatedBy: ": ").last ?? $0 }).prefix(4)
check("every question: three different choices, exactly one right, decoys parse, positive, same format", bad.isEmpty,
      bad.isEmpty ? "" : "(\(bad.count) problems, e.g. \(Array(kinds)))")
check("no lab comes back within 4 questions", repeats == 0, "(\(repeats))")
check("every lab gets asked", perLab.count == LabBook.values.count, "(\(perLab.count) of \(LabBook.values.count); fewest \(perLab.values.min() ?? 0), most \(perLab.values.max() ?? 0))")
check("some decoys are another lab's real range (the classic mix-up)", siblingDecoys > 200, "(\(siblingDecoys) times; \(exampleBySibling))")
var ex = ""
for _ in 0..<4 { e.next(); ex += "\n      \(e.question.lab.abbr) (\(e.question.lab.units)):  " + e.question.choices.enumerated().map { $0.offset == e.question.correct ? "[\($0.element)]" : $0.element }.joined(separator: "   ") }
print("  four examples (right answer in brackets):" + ex)

print("\nscoring:")
var rng2 = Rng(s: 7)
var bestSeen = 0
let s = QuizEngine(bestStreak: 2, random: { rng2.next() })
s.onBestStreak = { bestSeen = $0 }
for _ in 0..<3 { s.answer(s.question.correct); s.next() }
check("three right in a row: streak 3, new best 3 reported", s.streak == 3 && bestSeen == 3 && s.right == 3 && s.asked == 3)
let wrong = (s.question.correct + 1) % 3
s.answer(wrong)
check("a wrong answer resets the streak, keeps the best", s.streak == 0 && s.bestStreak == 3 && s.asked == 4 && s.right == 3)
s.answer(s.question.correct)
check("only the first answer to a question counts", s.asked == 4 && s.right == 3 && s.streak == 0)

// ---------------------------------------------------------------- stills
func boardState(_ abbr: String, seed: UInt64, setup: (QuizEngine) -> Void) -> QuizEngine {
    var r = Rng(s: seed)
    let q = QuizEngine(random: { r.next() })
    var n = 0
    while q.question.lab.abbr != abbr && n < 500 { q.next(); n += 1 }
    setup(q)
    return q
}
struct Shot { let name: String; let e: QuizEngine; let age: Double?; let right: Bool; let pressed: Int? }
let fresh = boardState("K", seed: 3) { _ in }
let streaky = boardState("Na", seed: 5) { q in
    for _ in 0..<5 { let abbr = q.question.lab.abbr; q.answer(q.question.correct); q.next(); if q.question.lab.abbr == abbr { q.next() } }
    var n = 0; while q.question.lab.abbr != "Na" && n < 500 { q.next(); n += 1 }
}
let rightOne = boardState("Cr", seed: 9) { q in q.answer(q.question.correct) }
let wrongOne = boardState("Cl", seed: 11) { q in q.answer((q.question.correct + 1) % 3) }
let units = boardState("WBC", seed: 13) { _ in }
let shots: [Shot] = [
    Shot(name: "a question: K, three ranges to choose from", e: fresh, age: nil, right: true, pressed: nil),
    Shot(name: "units shown under the lab (WBC, x10^9/L)", e: units, age: nil, right: true, pressed: nil),
    Shot(name: "right! the tick pops (0.1 s)", e: rightOne, age: 0.1, right: true, pressed: rightOne.answered),
    Shot(name: "right! (0.4 s), the card glows green", e: rightOne, age: 0.4, right: true, pressed: rightOne.answered),
    Shot(name: "wrong: a cross, a shake, and the real range (0.15 s)", e: wrongOne, age: 0.15, right: false, pressed: wrongOne.answered),
    Shot(name: "wrong (0.8 s): the real range stays up to read", e: wrongOne, age: 0.8, right: false, pressed: wrongOne.answered),
    Shot(name: "on a streak: the flame from 3 in a row", e: streaky, age: nil, right: true, pressed: nil),
]
do {
    let sc: CGFloat = 3, W = QuizBar.preferredWidth, H: CGFloat = 30
    let rowH = H * sc + 30
    let (rep, g) = newSheet(Int(W * sc) + 40, Int(rowH * CGFloat(shots.count)) + 14)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    for (i, sh) in shots.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - 10 - CGFloat(i + 1) * rowH + 6
        label(sh.name, 20, y0 + H * sc + 4)
        drawTopDown(g, origin: CGPoint(x: 20, y: y0), scale: sc, height: H) {
            NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
            QuizArt.drawBoard(sh.e, feedbackAge: sh.age, right: sh.right, in: NSRect(x: 0, y: 0, width: QuizBoardView.preferredWidth, height: H))
            // the three answer buttons, drawn the way the Touch Bar draws a separated segmented control
            let q = sh.e.question!
            for k in 0..<3 {
                let r = NSRect(x: QuizBoardView.preferredWidth + 6 + CGFloat(k) * (QuizBar.answerWidth + 2), y: 1, width: QuizBar.answerWidth, height: H - 2)
                var fill = NSColor(white: 0.24, alpha: 1)
                if let p = sh.pressed, p == k { fill = (sh.right ? QuizArt.good : QuizArt.bad) }
                fill.setFill(); NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill()
                let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white]
                let t = q.choices[k] as NSString
                let sz = t.size(withAttributes: attrs)
                t.draw(at: NSPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2), withAttributes: attrs)
            }
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
}

// both hosts (the board view itself)
do {
    let v = QuizBoardView(); v.engine = wrongOne; v.feedback = (false, 0); v.frozenFeedbackAge = 0.15
    func pixels(_ flipped: Bool) -> NSBitmapImageRep {
        let (b, bg) = newSheet(Int(QuizBoardView.preferredWidth * 2), 60)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
        drawTopDown(bg, origin: .zero, scale: 2, height: 30, flipped: flipped) { NSColor.black.setFill(); v.bounds.fill(); v.draw(v.bounds) }
        NSGraphicsContext.restoreGraphicsState()
        return b
    }
    let a = pixels(false), b = pixels(true)
    var t = 0.0; let n = a.bytesPerRow * a.pixelsHigh
    for k in 0..<n { t += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
    check("\nthe board draws the same picture on a bottom-up and a top-down host", t / Double(n) < 1, String(format: "(%.4f / 255)", t / Double(n)))
}
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote \(outPath)")
