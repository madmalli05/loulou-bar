import Cocoa

// ===========================================================================
// ECGGreetingView
//
// A heartbeat trace draws itself left to right across the strip, and the
// greeting lights up character by character as the sweep passes over it.
// Plays once, ~1.3s, then holds still. Animation as punctuation, not
// decoration.
//
// NSButton subclass because custom NSViews never receive Touch Bar taps.
// ===========================================================================

final class ECGGreetingView: NSButton {

    var text: String = ""
    private var progress: CGFloat = 0      // 0...1 sweep position
    private var timer: Timer?
    private let duration: CFTimeInterval = 1.3
    private var startedAt: CFTimeInterval = 0

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }

    convenience init() {
        self.init(frame: .zero)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
    }

    /// Restart the sweep from zero.
    func play() {
        timer?.invalidate()
        progress = 0
        startedAt = CACurrentMediaTime()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            let e = CACurrentMediaTime() - self.startedAt
            // easeOutCubic: quick off the mark, settles gently at the end
            let p = min(e / self.duration, 1)
            self.progress = CGFloat(1 - pow(1 - p, 3))
            self.needsDisplay = true
            if p >= 1 { t.invalidate(); self.timer = nil }
        }
    }

    func stop() { timer?.invalidate(); timer = nil }
    deinit { timer?.invalidate() }

    // MARK: - Waveform

    /// One PQRST complex in normalised coordinates.
    /// x: 0...1 across the beat, y: -1...1 with positive meaning upward.
    private static let beat: [(CGFloat, CGFloat)] = [
        (0.00,  0.00),
        (0.10,  0.00),
        (0.14,  0.16),   // P wave
        (0.18,  0.00),
        (0.25,  0.00),
        (0.27, -0.12),   // Q
        (0.30,  1.00),   // R  -- the spike
        (0.33, -0.34),   // S
        (0.36,  0.00),
        (0.48,  0.00),
        (0.56,  0.30),   // T wave
        (0.64,  0.00),
        (1.00,  0.00)
    ]

    private func wavePath(in r: NSRect, beats: Int) -> NSBezierPath {
        let path = NSBezierPath()
        let mid = r.midY
        let amp = r.height * 0.40
        let bw = r.width / CGFloat(beats)
        var first = true
        for b in 0..<beats {
            let x0 = r.minX + CGFloat(b) * bw
            for (nx, ny) in Self.beat {
                let pt = NSPoint(x: x0 + nx * bw, y: mid - ny * amp)
                if first { path.move(to: pt); first = false }
                else { path.line(to: pt) }
            }
        }
        path.lineWidth = 1.8
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        return path
    }

    // MARK: - Draw

    override func draw(_ dirty: NSRect) {
        let r = bounds
        let sweepX = r.minX + r.width * progress

        // --- the trace, revealed only up to the sweep ---
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: r.minX, y: r.minY,
                                  width: max(sweepX - r.minX, 0), height: r.height)).setClip()

        let path = wavePath(in: r.insetBy(dx: 2, dy: 4), beats: 3)
        Palette.accent.withAlphaComponent(0.95).setStroke()
        path.stroke()

        NSGraphicsContext.restoreGraphicsState()

        // --- leading edge: a bright dot riding the trace ---
        if progress > 0.01 && progress < 0.995 {
            let glow = NSRect(x: sweepX - 2.5, y: r.midY - 2.5, width: 5, height: 5)
            NSColor.white.withAlphaComponent(0.9).setFill()
            NSBezierPath(ovalIn: glow).fill()
            Palette.accent.withAlphaComponent(0.35).setFill()
            NSBezierPath(ovalIn: glow.insetBy(dx: -4, dy: -4)).fill()
        }

        // --- greeting, lighting up as the sweep passes each character ---
        guard !text.isEmpty else { return }
        let font = NSFont.systemFont(ofSize: 17, weight: .semibold)
        let full = text as NSString
        let totalW = full.size(withAttributes: [.font: font]).width
        var x = r.midX - totalW / 2
        let y = r.midY - font.capHeight - 1

        for ch in text {
            let s = String(ch) as NSString
            let w = s.size(withAttributes: [.font: font]).width
            // ramp in over 26pt so letters bloom rather than snap on
            let a = max(0, min(1, (sweepX - x + 26) / 26))
            if a > 0.01 {
                s.draw(at: NSPoint(x: x, y: y), withAttributes: [
                    .font: font,
                    .foregroundColor: Palette.text.withAlphaComponent(a)
                ])
            }
            x += w
        }
    }
}
