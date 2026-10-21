import Cocoa

// ===========================================================================
// Deadline Horizon
//
// The strip becomes a 30-day time axis: left edge = today, right edge = +30d.
// Each deadline is a dot at its true horizontal position, so proximity is
// SPATIAL -- things physically slide left toward her as days pass. One glance
// answers "how cooked am I".
//
// Data is a plain text file she can edit in TextEdit. No calendar permissions,
// no account, no app. Watched live, so edits appear without a restart.
// ===========================================================================

struct Deadline {
    let date: Date
    let title: String

    var daysAway: Int {
        let cal = Calendar.current
        let a = cal.startOfDay(for: Date())
        let b = cal.startOfDay(for: date)
        return cal.dateComponents([.day], from: a, to: b).day ?? 0
    }

    var color: NSColor {
        switch daysAway {
        case ..<0:   return Palette.textDim          // past
        case 0...1:  return Palette.bad              // today / tomorrow
        case 2...6:  return Palette.warn
        default:     return NSColor.systemTeal
        }
    }

    var shortWhen: String {
        switch daysAway {
        case ..<0:  return "past"
        case 0:     return "today"
        case 1:     return "tomorrow"
        default:    return "\(daysAway)d"
        }
    }
}

final class DeadlineStore {

    static let horizonDays = 30

    /// Read while drawing and only ever assigned, on the main thread.
    private(set) var items: [Deadline] = []
    var onChange: (() -> Void)?

    /// ALL file access happens on this queue, never on the main thread.
    ///
    /// macOS holds the first open() of a file in ~/Documents until someone
    /// answers its "would like to access files in your Documents folder"
    /// prompt -- and asks again for every new build, since each is a new
    /// ad-hoc-signed app. Reading the file on the main thread froze the whole
    /// launch (the Touch Bar item was not even created): 42s the first time it
    /// was caught, with the stack sitting in open() under DeadlineStore.load().
    private let io = DispatchQueue(label: "ca.loulou.deadlines.io", qos: .utility)

    /// Built without touching the disk.
    let url: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Documents/loulou/deadlines.txt")

    private var source: DispatchSourceFileSystemObject?

    init() {
        io.async { [weak self] in
            guard let self else { return }
            try? FileManager.default.createDirectory(
                at: self.url.deletingLastPathComponent(), withIntermediateDirectories: true)
            self.reload()
            self.watch()
        }
    }

    /// Deliberately tolerant: ISO or slashed dates, any run of whitespace or a
    /// tab/comma between date and title, blank lines and # comments ignored.
    /// Tomorrow's spreadsheet export just has to produce one line per row.
    static func parse(_ raw: String) -> [Deadline] {
        var out: [Deadline] = []
        let fmts = ["yyyy-MM-dd", "yyyy/MM/dd", "dd-MM-yyyy", "dd/MM/yyyy", "MM/dd/yyyy"]

        for line in raw.split(separator: "\n") {
            let s = line.trimmingCharacters(in: .whitespaces)
            if s.isEmpty || s.hasPrefix("#") { continue }

            // split on the first run of 2+ spaces, a tab, or a comma
            guard let sep = s.range(of: #"(\s{2,}|\t|,)"#, options: .regularExpression) else { continue }
            let datePart  = String(s[s.startIndex..<sep.lowerBound]).trimmingCharacters(in: .whitespaces)
            let titlePart = String(s[sep.upperBound...]).trimmingCharacters(in: .whitespaces)
            if titlePart.isEmpty { continue }

            for f in fmts {
                let df = DateFormatter()
                df.dateFormat = f
                df.locale = Locale(identifier: "en_US_POSIX")
                if let d = df.date(from: datePart) {
                    out.append(Deadline(date: d, title: titlePart))
                    break
                }
            }
        }
        return out.sorted { $0.date < $1.date }
    }

    /// Runs on `io`: read, parse, then hand the result to the main thread.
    private func reload() {
        let parsed = (try? String(contentsOf: url, encoding: .utf8)).map(Self.parse) ?? []
        DispatchQueue.main.async { [weak self] in
            self?.items = parsed
            self?.onChange?()
        }
    }

    /// Visible on the axis: not past, within the horizon.
    var onHorizon: [Deadline] {
        items.filter { $0.daysAway >= 0 && $0.daysAway <= Self.horizonDays }
    }

    var next: Deadline? { items.first { $0.daysAway >= 0 } }

    /// Runs on `io`.
    private func watch() {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: io)
        s.setEventHandler { [weak self] in
            guard let self else { return }
            self.reload()
            // editors replace rather than modify; re-arm on rename/delete
            s.cancel()
            self.io.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.watch() }
        }
        s.setCancelHandler { close(fd) }
        s.resume()
        source = s
    }
}

// ===========================================================================

/// NSButton subclass — custom NSViews do not receive Touch Bar taps.
final class HorizonView: NSButton {

    var store: DeadlineStore?
    /// Which deadline is currently labelled; tap cycles through them.
    var focusIndex = 0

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
        guard let store else { return }
        let visible = store.onHorizon

        let labelH: CGFloat = 13
        let axisY  = bounds.minY + labelH + 7
        let left   = bounds.minX + 4
        let right  = bounds.maxX - 4
        let span   = right - left

        // --- axis ---
        Palette.track.setFill()
        NSBezierPath(rect: NSRect(x: left, y: axisY - 1, width: span, height: 2)).fill()

        // "today" tick
        Palette.text.setFill()
        NSBezierPath(rect: NSRect(x: left, y: axisY - 5, width: 2, height: 10)).fill()

        // weekly ticks
        Palette.track.setFill()
        for w in 1...4 {
            let x = left + span * CGFloat(w * 7) / CGFloat(DeadlineStore.horizonDays)
            NSBezierPath(rect: NSRect(x: x, y: axisY - 3, width: 1, height: 6)).fill()
        }

        if visible.isEmpty {
            drawLabel("No deadlines — edit Documents/loulou/deadlines.txt",
                      color: Palette.textDim, height: labelH)
            return
        }

        // --- dots ---
        let idx = min(focusIndex, visible.count - 1)
        for (i, d) in visible.enumerated() {
            let x = left + span * CGFloat(d.daysAway) / CGFloat(DeadlineStore.horizonDays)
            let isFocus = (i == idx)
            let r: CGFloat = isFocus ? 5 : 3.5
            d.color.setFill()
            NSBezierPath(ovalIn: NSRect(x: x - r, y: axisY - r, width: r * 2, height: r * 2)).fill()
            if isFocus {   // ring the focused one
                d.color.withAlphaComponent(0.45).setStroke()
                let ring = NSBezierPath(ovalIn: NSRect(x: x - r - 3, y: axisY - r - 3,
                                                       width: (r + 3) * 2, height: (r + 3) * 2))
                ring.lineWidth = 1.5
                ring.stroke()
            }
        }

        let d = visible[idx]
        drawLabel("\(d.title)  ·  \(d.shortWhen)", color: d.color, height: labelH)
    }

    private func drawLabel(_ s: String, color: NSColor, height: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: color
        ]
        (s as NSString).draw(in: NSRect(x: bounds.minX + 4, y: bounds.minY,
                                        width: bounds.width - 8, height: height),
                             withAttributes: attrs)
    }
}
