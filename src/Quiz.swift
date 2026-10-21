import Cocoa

// ===========================================================================
// The lab range quiz (🧠).
//
// A lab comes up ("K", mmol/L); three ranges to choose from: the real one and
// two believable decoys. Decoys come from the true range scaled or shifted, or
// from ANOTHER lab with the same units (Na's 135–145 offered for Cl: the classic
// mix-up). A right answer: a green tick and a growing streak (a flame from 3).
// A wrong one: a red cross, a shake, and the right range, before the next one.
//
//   QuizEngine     pure logic: questions, decoys, scoring (random is injectable)
//   QuizBoardView  the question, the score and the feedback animation
//   QuizBar        the board plus three answer buttons (a segmented control:
//                  the one Touch Bar control already proven to take taps here)
//
// It costs nothing at rest: the board animates only for the ~0.6 s of feedback.
// ===========================================================================

/// A lab range as numbers, so decoys can be made from it.
struct LabRange: Equatable {
    var low: Double?           // nil for "<5"
    var high: Double
    var decimals: Int

    init?(_ s: String) {
        if s.hasPrefix("<") {
            guard let h = Double(s.dropFirst()) else { return nil }
            low = nil; high = h; decimals = LabRange.decimals(String(s.dropFirst()))
            return
        }
        let parts = s.components(separatedBy: "–")
        guard parts.count == 2, let a = Double(parts[0]), let b = Double(parts[1]) else { return nil }
        low = a; high = b; decimals = max(LabRange.decimals(parts[0]), LabRange.decimals(parts[1]))
    }

    init(low: Double?, high: Double, decimals: Int) { self.low = low; self.high = high; self.decimals = decimals }

    static func decimals(_ s: String) -> Int { s.contains(".") ? s.split(separator: ".").last.map { $0.count } ?? 0 : 0 }

    var text: String {
        func f(_ v: Double) -> String { String(format: "%.\(decimals)f", v) }
        if let l = low { return "\(f(l))–\(f(high))" }
        return "<\(f(high))"
    }
}

final class QuizEngine {

    struct Question {
        let lab: LabValue
        let choices: [String]
        let correct: Int
    }

    let labs: [LabValue]
    var random: () -> Double = { Double.random(in: 0..<1) }

    private(set) var question: Question!
    private(set) var asked = 0
    private(set) var right = 0
    private(set) var streak = 0
    private(set) var bestStreak: Int
    /// The answer she gave to the current question (nil = not answered yet).
    private(set) var answered: Int?
    var onBestStreak: ((Int) -> Void)?
    private var recent: [String] = []

    init(labs: [LabValue] = LabBook.values, bestStreak: Int = 0, random: (() -> Double)? = nil) {
        self.labs = labs.filter { LabRange($0.range) != nil }
        self.bestStreak = bestStreak
        if let r = random { self.random = r }
        next()
    }

    private func pick<T>(_ a: [T]) -> T { a[min(a.count - 1, Int(random() * Double(a.count)))] }

    /// A fresh question, never one of the last few labs.
    func next() {
        answered = nil
        var pool = labs.filter { !recent.contains($0.abbr) }
        if pool.isEmpty { pool = labs }
        let lab = pick(pool)
        recent.append(lab.abbr); if recent.count > 4 { recent.removeFirst() }
        let truth = LabRange(lab.range)!.text
        var decoys: [String] = []
        for d in decoyCandidates(for: lab) where d != truth && !decoys.contains(d) {
            decoys.append(d)
            if decoys.count == 2 { break }
        }
        var choices = [truth] + decoys
        // shuffle (Fisher-Yates with our random source)
        for i in stride(from: choices.count - 1, to: 0, by: -1) {
            let j = Int(random() * Double(i + 1)); choices.swapAt(i, min(j, i))
        }
        question = Question(lab: lab, choices: choices, correct: choices.firstIndex(of: truth)!)
    }

    /// Believable wrong answers, best first: another lab with the same units, then scaled, then shifted.
    func decoyCandidates(for lab: LabValue) -> [String] {
        guard let r = LabRange(lab.range) else { return [] }
        var out: [String] = []
        if r.low == nil {                                         // "<5"-style
            let options = [1.0, 3, 10, 20, 50].filter { $0 != r.high }
            var o = options
            while !o.isEmpty { let i = Int(random() * Double(o.count)); out.append(LabRange(low: nil, high: o[min(i, o.count - 1)], decimals: r.decimals).text); o.remove(at: min(i, o.count - 1)) }
            return out
        }
        // another lab's real range only when it could genuinely be confused: same units, same number format, and
        // within a factor of two (Na's 135–145 for Cl, glucose's 3.9–5.6 for K), never a give-away like 22–28 for K
        let mid = ((r.low ?? 0) + r.high) / 2
        let siblings = labs.filter { other in
            guard other.units == lab.units, other.abbr != lab.abbr, other.range != lab.range,
                  let o = LabRange(other.range), let ol = o.low, o.decimals == r.decimals else { return false }
            let ratio = ((ol + o.high) / 2) / mid
            return ratio > 0.5 && ratio < 2.0
        }
        if !siblings.isEmpty, random() < 0.6 { out.append(LabRange(pick(siblings).range)!.text) }
        let low = r.low!, high = r.high
        let factors: [Double] = random() < 0.5 ? [0.6, 1.5, 0.75, 1.8, 1.35] : [1.5, 0.6, 1.8, 0.75, 1.35]
        for f in factors {
            out.append(LabRange(low: rounded(low * f, r.decimals), high: rounded(high * f, r.decimals), decimals: r.decimals).text)
        }
        let width = high - low
        for s in [1.1, -0.9, 1.6] {
            let l = low + width * s, h = high + width * s
            if l > 0 { out.append(LabRange(low: rounded(l, r.decimals), high: rounded(h, r.decimals), decimals: r.decimals).text) }
        }
        return out
    }

    private func rounded(_ v: Double, _ d: Int) -> Double {
        let p = pow(10, Double(d))
        var x = (v * p).rounded() / p
        if d == 0 && x >= 20 { x = (x / 5).rounded() * 5 }      // big integers look made-up unless they end in 0 or 5
        return x
    }

    /// Returns true if right. Only the first answer to a question counts.
    @discardableResult
    func answer(_ i: Int) -> Bool {
        guard answered == nil else { return i == question.correct }
        answered = i
        asked += 1
        let ok = i == question.correct
        if ok {
            right += 1; streak += 1
            if streak > bestStreak { bestStreak = streak; onBestStreak?(bestStreak) }
        } else {
            streak = 0
        }
        return ok
    }
}

// ===========================================================================
// The board: the question, the score, and the feedback animation.
// ===========================================================================

final class QuizBoardView: NSButton {

    static let preferredWidth: CGFloat = 112

    weak var engine: QuizEngine?
    /// When the last answer came in, and whether it was right (drives the 0.6 s tick/cross animation).
    var feedback: (right: Bool, at: CFTimeInterval)?
    /// For previews: draw this moment of the feedback animation.
    var frozenFeedbackAge: Double?

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: 30) }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: QuizBoardView.preferredWidth, height: 30))
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
    }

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
        guard let e = engine else { return }
        let age = frozenFeedbackAge ?? feedback.map { CACurrentMediaTime() - $0.at }
        QuizArt.drawBoard(e, feedbackAge: age, right: feedback?.right ?? true, in: bounds)
    }
}

enum QuizArt {

    static let good = NSColor(srgbRed: 0.30, green: 0.85, blue: 0.45, alpha: 1)
    static let bad = NSColor(srgbRed: 1.00, green: 0.32, blue: 0.38, alpha: 1)

    private static func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ weight: NSFont.Weight,
                             _ color: NSColor, align: CGFloat = 0, mono: Bool = false) -> CGFloat {
        let font = mono ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let w = (s as NSString).size(withAttributes: attrs).width
        (s as NSString).draw(at: NSPoint(x: x - w * align, y: y), withAttributes: attrs)
        return w
    }

    /// The question card: the lab (big) and its units, the streak and the score on the right; over it, for 0.6 s
    /// after an answer, a tick that pops (right) or a cross that shakes (wrong), and on a wrong answer the real range.
    static func drawBoard(_ e: QuizEngine, feedbackAge: Double?, right: Bool, in b: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let q = e.question!
        let card = NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 1.5), xRadius: 7, yRadius: 7)
        var tint = NSColor.white.withAlphaComponent(0.08)
        if let a = feedbackAge, a < 1.2 { tint = (right ? good : bad).withAlphaComponent(0.22 * CGFloat(max(0, 1 - a / 1.2))) }
        tint.setFill(); card.fill()
        Palette.accentDim.setStroke(); card.lineWidth = 1; card.stroke()

        // shake on a wrong answer
        var dx: CGFloat = 0
        if let a = feedbackAge, !right, a < 0.4 { dx = CGFloat(sin(a * 60)) * 3 * CGFloat(1 - a / 0.4) }
        g.saveGState(); g.translateBy(x: dx, y: 0)
        let wrongShown = e.answered != nil && e.answered != q.correct
        if wrongShown {
            // the right answer, plainly
            _ = text(q.lab.abbr, 8, 1.5, 12, .heavy, .white)
            _ = text(q.choices[q.correct], 8, 15, 10.5, .bold, good, mono: true)
        } else {
            let w = text(q.lab.abbr, 8, 0.5, 16, .heavy, .white)
            _ = text("?", 8 + w + 1.5, 2.0, 12, .heavy, Palette.accent)
            if !q.lab.units.isEmpty { _ = text(q.lab.units, 8, 18.2, 8.5, .medium, NSColor.white.withAlphaComponent(0.6)) }
        }
        g.restoreGState()

        // streak and score, right-aligned
        let x = b.maxX - 7
        if e.streak >= 3 { _ = text("🔥\(e.streak)", x, 2.0, 10.5, .bold, .white, align: 1) }
        else if e.streak > 0 { _ = text("×\(e.streak)", x, 2.5, 10, .bold, NSColor.white.withAlphaComponent(0.75), align: 1, mono: true) }
        _ = text("\(e.right)/\(e.asked)", x, 16.5, 9, .semibold, NSColor.white.withAlphaComponent(0.55), align: 1, mono: true)

        // the tick or the cross, popping in
        if let a = feedbackAge, a < 0.9 {
            let p = CGFloat(min(1, a / 0.18))
            let pop = p < 1 ? 0.5 + 0.7 * p : 1.2 - 0.2 * CGFloat(min(1, (a - 0.18) / 0.2))
            let fade = CGFloat(a < 0.6 ? 1 : max(0, 1 - (a - 0.6) / 0.3))
            let c = CGPoint(x: b.midX + 14, y: b.midY)
            let r: CGFloat = 8 * pop
            (right ? good : bad).withAlphaComponent(0.95 * fade).setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)).fill()
            let m = NSBezierPath()
            if right {
                m.move(to: CGPoint(x: c.x - 0.45 * r, y: c.y + 0.02 * r)); m.line(to: CGPoint(x: c.x - 0.1 * r, y: c.y + 0.38 * r))
                m.line(to: CGPoint(x: c.x + 0.5 * r, y: c.y - 0.35 * r))
            } else {
                m.move(to: CGPoint(x: c.x - 0.35 * r, y: c.y - 0.35 * r)); m.line(to: CGPoint(x: c.x + 0.35 * r, y: c.y + 0.35 * r))
                m.move(to: CGPoint(x: c.x + 0.35 * r, y: c.y - 0.35 * r)); m.line(to: CGPoint(x: c.x - 0.35 * r, y: c.y + 0.35 * r))
            }
            NSColor.white.withAlphaComponent(fade).setStroke(); m.lineWidth = 2.2 * pop; m.lineCapStyle = .round; m.lineJoinStyle = .round; m.stroke()
        }
    }
}

// ===========================================================================
// The bar: board + three answers.
// ===========================================================================

final class QuizBar: NSView {

    static let answerWidth: CGFloat = 84
    static let preferredWidth: CGFloat = QuizBoardView.preferredWidth + 6 + 3 * answerWidth + 4

    let engine: QuizEngine
    let board = QuizBoardView()
    let answers: NSSegmentedControl
    /// Told about every tap (so the bar's idle clock knows she is playing).
    var onTouch: (() -> Void)?
    private var animTimer: Timer?
    private var nextWork: DispatchWorkItem?

    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: 30) }

    init(bestStreak: Int, onBestStreak: @escaping (Int) -> Void) {
        engine = QuizEngine(bestStreak: bestStreak)
        engine.onBestStreak = onBestStreak
        answers = NSSegmentedControl(labels: ["", "", ""], trackingMode: .selectOne, target: nil, action: nil)
        super.init(frame: NSRect(x: 0, y: 0, width: QuizBar.preferredWidth, height: 30))
        board.engine = engine
        board.target = self
        board.action = #selector(boardTapped)              // tapping the card skips to the next question
        answers.target = self
        answers.action = #selector(answered(_:))
        answers.segmentStyle = .separated
        for i in 0..<3 { answers.setWidth(Self.answerWidth, forSegment: i) }
        board.frame = NSRect(x: 0, y: 0, width: QuizBoardView.preferredWidth, height: 30)
        answers.frame = NSRect(x: QuizBoardView.preferredWidth + 6, y: 0, width: 3 * Self.answerWidth + 4, height: 30)
        addSubview(board); addSubview(answers)
        showQuestion()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    deinit { animTimer?.invalidate(); nextWork?.cancel() }

    private func showQuestion() {
        let q = engine.question!
        for i in 0..<3 { answers.setLabel(q.choices[i], forSegment: i) }
        answers.selectedSegment = -1
        answers.selectedSegmentBezelColor = nil
        board.feedback = nil
        board.needsDisplay = true
    }

    @objc private func answered(_ sender: NSSegmentedControl) {
        onTouch?()
        let i = sender.selectedSegment
        guard i >= 0, engine.answered == nil else { return }
        let ok = engine.answer(i)
        sender.selectedSegmentBezelColor = ok ? QuizArt.good : QuizArt.bad
        board.feedback = (ok, CACurrentMediaTime())
        animate(for: 1.25)
        nextWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.engine.next(); self?.showQuestion() }
        nextWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (ok ? 1.1 : 2.2), execute: w)   // a wrong answer stays up longer, to read the right range
    }

    @objc private func boardTapped() {
        onTouch?()
        nextWork?.cancel()
        engine.next()
        showQuestion()
    }

    /// The board redraws at 30 fps only while the tick/cross animation plays.
    private func animate(for seconds: Double) {
        animTimer?.invalidate()
        let until = CACurrentMediaTime() + seconds
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] t in
            self?.board.needsDisplay = true
            if CACurrentMediaTime() > until { t.invalidate() }
        }
        RunLoop.main.add(t, forMode: .common)
        animTimer = t
    }
}
