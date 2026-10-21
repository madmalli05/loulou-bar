import Cocoa

/// Palette — one place, so every widget stays visually of a piece.
enum Palette {
    static let accent     = NSColor.systemPurple
    /// ECG red. Warm enough to read as blood, not orange; vivid on the
    /// Touch Bar's black.
    static let pulse      = NSColor(srgbRed: 1.0, green: 0.22, blue: 0.27, alpha: 1)
    static let accentDim  = NSColor.systemPurple.withAlphaComponent(0.28)
    static let breakColor = NSColor.systemOrange
    static let track      = NSColor.white.withAlphaComponent(0.13)
    static let text       = NSColor.white
    static let textDim    = NSColor.white.withAlphaComponent(0.55)
    static let good       = NSColor.systemGreen
    static let warn       = NSColor.systemOrange
    static let bad        = NSColor.systemRed
}

// ===========================================================================
// Pomodoro engine — plain state machine, no UI.
// ===========================================================================

final class PomodoroEngine {

    enum Phase { case idle, work, rest }

    private(set) var phase: Phase = .idle
    private(set) var startedAt: Date?
    var workLength: TimeInterval = 25 * 60
    var restLength: TimeInterval =  5 * 60
    var onPhaseEnd: ((Phase) -> Void)?

    var duration: TimeInterval {
        switch phase {
        case .work: return workLength
        case .rest: return restLength
        case .idle: return workLength
        }
    }

    /// 0...1 through the current phase.
    var progress: Double {
        guard let s = startedAt, phase != .idle else { return 0 }
        return min(max(Date().timeIntervalSince(s) / duration, 0), 1)
    }

    var remaining: TimeInterval {
        guard let s = startedAt, phase != .idle else { return duration }
        return max(duration - Date().timeIntervalSince(s), 0)
    }

    var isRunning: Bool { phase != .idle && startedAt != nil }

    func toggle() {
        if isRunning { stop() } else { start(.work) }
    }

    func start(_ p: Phase, at date: Date = Date()) {
        phase = p
        startedAt = date
    }

    func stop() {
        phase = .idle
        startedAt = nil
    }

    /// Call on a tick; advances work -> rest -> idle and fires onPhaseEnd.
    func update() {
        guard isRunning, progress >= 1 else { return }
        let finished = phase
        onPhaseEnd?(finished)
        switch finished {
        case .work: start(.rest)
        case .rest: stop()
        case .idle: break
        }
    }

    var label: String {
        switch phase {
        case .idle: return "Tap to focus"
        case .work: return "Focus \(mmss(remaining))"
        case .rest: return "Break \(mmss(remaining))"
        }
    }

    private func mmss(_ t: TimeInterval) -> String {
        let s = Int(t.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// ===========================================================================
// PomodoroView — the strip IS the progress bar.
// No digits needed to know where you are; the fill does it.
// ===========================================================================

/// NSButton subclass, not a bare NSView.
///
/// Touch Bar taps do NOT reach a plain NSView's mouseDown -- they need a
/// gesture recognizer with allowedTouchTypes = .direct. NSButton already has
/// working hit-testing on this hardware (proven by the Control Strip pill and
/// the close box), so we inherit that and just take over the drawing.
final class PomodoroView: NSButton {

    weak var engine: PomodoroEngine?

    /// The little heart that rides the fill. See Mascot.swift.
    let mascot = MascotAnimator()

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }

    convenience init() {
        self.init(frame: .zero)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        mascot.onChange = { [weak self] in self?.needsDisplay = true }
    }

    deinit { mascot.stop() }

    // MARK: Taps on the mug (the wardrobe)

    /// How far either side of the mug's middle a tap still counts as "on the mug" (it is ~20pt wide).
    static let mugReach: CGFloat = 15

    static func onMug(_ x: CGFloat, mugAt m: CGFloat) -> Bool { abs(x - m) <= mugReach }

    /// Where the finger landed on the last press, along the bar; nil if the Touch Bar did not say.
    private var pressX: CGFloat?

    override func mouseDown(with event: NSEvent) {
        pressX = Self.x(of: event, in: self)
        super.mouseDown(with: event)          // the button's own tracking: the action still fires on release, as before
    }

    /// Did the tap that just ended land on the mug? Uses the press if the bar reported one, else the release.
    /// `how` says which, for the log: on the real bar we only learn from the log whether taps carry a position.
    func tapOnMug() -> (hit: Bool, x: CGFloat?, how: String) {
        defer { pressX = nil }
        if let x = pressX { return (Self.onMug(x, mugAt: mascot.displayX), x, "press") }
        let e = NSApp.currentEvent
        if let x = Self.x(of: e, in: self) { return (Self.onMug(x, mugAt: mascot.displayX), x, "release") }
        return (false, nil, "no position (event type \(e.map { String($0.type.rawValue) } ?? "none"))")
    }

    private static func x(of event: NSEvent?, in view: NSView) -> CGFloat? {
        guard let e = event else { return nil }
        switch e.type {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged:
            guard e.window != nil, e.window === view.window else { return nil }
            return view.convert(e.locationInWindow, from: nil).x
        case .directTouch:
            return e.allTouches().first.map { $0.location(in: view).x }
        default:
            return nil
        }
    }

    /// For a moment after she changes the outfit, the idle bar says its name instead of "Tap to focus".
    private var caption: (text: String, until: Date)?

    func showCaption(_ text: String, for seconds: TimeInterval = 1.6) {
        caption = (text, Date().addingTimeInterval(seconds))
        needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds + 0.05) { [weak self] in self?.needsDisplay = true }
    }

    /// The bar is TOP-DOWN. Whatever the host does, draw in that space.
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
        drawBar()
    }

    private func drawBar() {
        guard let e = engine else { return }
        mascot.update(phase: e.phase, progress: e.progress)

        let r = bounds.insetBy(dx: 0, dy: 3)
        let radius = r.height / 2

        // track
        Palette.track.setFill()
        NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()

        // fill
        let p = e.phase == .idle ? 0 : e.progress
        if p > 0 {
            var f = r
            f.size.width = max(r.width * CGFloat(p), r.height)
            let color = (e.phase == .rest) ? Palette.breakColor : Palette.accent
            color.setFill()
            NSBezierPath(roundedRect: f, xRadius: radius, yRadius: radius).fill()
        }

        // idle outline: reads as "tap me"
        if e.phase == .idle {
            Palette.accentDim.setStroke()
            let path = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5),
                                    xRadius: radius, yRadius: radius)
            path.lineWidth = 1
            path.stroke()
        }

        // label: centred while idle, tucked at the right end while a session
        // runs, so the mascot has the rest of the bar to ride along
        let running = e.phase != .idle
        if let c = caption, Date() >= c.until { caption = nil }
        let named = running ? nil : caption?.text
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: running || named != nil ? Palette.text : Palette.textDim
        ]
        let text = (named ?? e.label) as NSString
        let size = text.size(withAttributes: attrs)
        let labelX = running ? r.maxX - 12 - size.width : r.midX - size.width / 2
        text.draw(at: NSPoint(x: labelX, y: r.midY - size.height / 2), withAttributes: attrs)

        // the mascot rides the leading edge of the fill, but never over the
        // label: it waits just before it while the fill finishes underneath
        let edge = r.minX + r.width * CGFloat(p)
        let limit = running ? labelX - 18 : r.maxX
        let target = running ? min(max(edge - 3, r.minX + 12), limit) : r.minX + 16
        mascot.follow(target)
        let feet = CGPoint(x: mascot.displayX, y: r.maxY - 0.5)
        mascot.anchor = feet
        // 17pt: with the hop and the stretch at its peak, the head just clears the bar's top edge
        MascotArt.draw(mascot.currentPose, feet: feet, height: 17)
        MascotArt.drawConfetti(mascot.currentConfetti)
        if let a = mascot.currentSparkleAge { MascotArt.drawSparkles(age: a, feet: feet) }
    }
}
