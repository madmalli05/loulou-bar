import Cocoa

// ===========================================================================
// The 🌍 bar: the greeting, the battery monitor and the two-city sky, and how they share the room.
//
// Since a screenshot button joined her Control Strip, the room between the mode slide and the close box is 346 pt,
// and the classic bar (greeting, small space, monitor 132 pt, small space, sky 100 pt) no longer fits: the Touch Bar
// silently drops the last item, the sky (and with it the way into Two Cities). So the bar first tries its luck
// COMPACT: no small spaces between the three, the monitor at 100 pt and the sky at 72 pt. 0.6 s after it goes up the
// app checks that all three really are on the bar at their widths (one log line, "globe bar: ..."). If they are not,
// that failure is remembered for this greeting in this room (UserDefaults, failureKey) and the bar is rebuilt
// CLASSIC, exactly as before, once: the same greeting in the same room goes classic from then on, so nothing can loop
// or flicker; another Control Strip (another room) or another greeting tries compact again.
//
// Pure: main.swift reads the bar, this decides (tools/preview/globe.swift checks it).
// ===========================================================================

/// The greeting, by the hour: on the 🌍 bar and in the heartbeat greeting at wake and unlock (ECGGreetingView).
/// Two spaces after the emoji, as always.
enum Greeting {
    static func text(hour: Int) -> String {
        switch hour {
        case 5..<12:  return "☀️  Sabaho Loulou"
        case 12..<18: return "👋  Hey Loulou"
        case 18..<23: return "🌙  Bonsoir, Loulou"
        default:      return "✨  Still up, Loulou?"
        }
    }

    /// Every greeting there is, morning first.
    static let all: [String] = [text(hour: 5), text(hour: 12), text(hour: 18), text(hour: 23)]
}

/// How the 🌍 bar is built: compact (the three side by side, narrower) or classic (as it always was).
enum GlobeLayout: String { case compact, classic }

enum GlobeBar {

    /// The compact bar's monitor and sky (the greeting is the same label in both layouts).
    static let compactMonitorWidth = PowerMonitorView.compactWidth
    static let compactSkyWidth = SkyView.compactWidth

    /// What each layout asks for: the monitor's and the sky's widths.
    static func widths(_ layout: GlobeLayout) -> (monitor: CGFloat, sky: CGFloat) {
        layout == .compact ? (compactMonitorWidth, compactSkyWidth) : (PowerMonitorView.preferredWidth, SkyView.preferredWidth)
    }

    /// The room between the mode slide and the close box, in whole points, or nil for a bar caught mid-layout (v1.41
    /// measured -190 pt): the same bounds measureRoom() trusts.
    static func room(stripMaxX: CGFloat, closeMinX: CGFloat) -> Int? {
        let r = closeMinX - stripMaxX
        guard r >= 250, r <= 800 else { return nil }
        return Int(r)
    }

    /// The UserDefaults key that remembers a compact bar did not fit: this greeting, in this much room.
    static func failureKey(greeting: String, room: Int?) -> String {
        "globeCompactFailed.\(room.map(String.init) ?? "unmeasured").\(greeting)"
    }

    /// Compact, unless a compact bar has already failed for this greeting in this room (`failed` reads the key).
    static func layout(greeting: String, room: Int?, failed: (String) -> Bool) -> GlobeLayout {
        failed(failureKey(greeting: greeting, room: room)) ? .classic : .compact
    }

    /// One item as the check found it on the bar.
    struct Seen: Equatable {
        let name: String
        /// Made for this bar and in a window (the Touch Bar leaves an item that does not fit without one).
        let onBar: Bool
        let width: CGFloat
        let asked: CGFloat
        var fits: Bool { onBar && width >= asked - 1 }
        var problem: String? {
            if !onBar { return "\(name) NOT on the bar" }
            if width < asked - 1 { return "\(name) \(Int(width)) pt (asked for \(Int(asked)))" }
            return nil
        }
    }

    /// The check's one log line, and whether a compact bar has to fall back to the classic one. `gaps` are the points
    /// between the greeting and the monitor, and the monitor and the sky, when all three are on the bar.
    static func verdict(_ layout: GlobeLayout, items: [Seen], room: Int?, greeting: String,
                        gaps: (CGFloat, CGFloat)?) -> (line: String, fallBack: Bool) {
        let roomText = room.map { "\($0) pt" } ?? "unmeasured"
        let problems = items.compactMap { $0.problem }
        if problems.isEmpty {
            let sizes = items.map { "\($0.name) \(Int($0.width.rounded())) pt" }.joined(separator: ", ")
            let apart = gaps.map { String(format: "; gaps %.0f/%.0f pt", $0.0, $0.1) } ?? ""
            return ("globe bar: \(layout.rawValue), all on the bar (\(sizes)\(apart); room \(roomText))", false)
        }
        let what = problems.joined(separator: ", ")
        if layout == .compact {
            return ("globe bar: compact did not fit (room \(roomText), '\(greeting)'): \(what); back to the classic layout", true)
        }
        return ("globe bar: classic, \(what) (room \(roomText))", false)
    }
}
