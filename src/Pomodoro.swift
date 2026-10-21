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

    func start(_ p: Phase) {
        phase = p
        startedAt = Date()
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

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }

    convenience init() {
        self.init(frame: .zero)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
    }

    override func draw(_ dirty: NSRect) {
        guard let e = engine else { return }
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

        // centred label
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: e.phase == .idle ? Palette.textDim : Palette.text,
            .paragraphStyle: style
        ]
        let str = e.label as NSString
        let h = str.size(withAttributes: attrs).height
        str.draw(in: NSRect(x: r.minX, y: r.midY - h / 2, width: r.width, height: h),
                 withAttributes: attrs)
    }
}
