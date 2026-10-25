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
// CLASSIC, exactly as before, once: the same greeting in the same room goes classic from then on, and a bar that is
// itself that rebuild is never rebuilt again, so nothing can loop or flicker; another Control Strip (another room) or
// another greeting tries compact again.
//
// A reading the check cannot trust is never a verdict (assess): a bar caught mid-layout, a mode slide or close box
// that are not this bar's yet, none of the three made yet, a view in its window with no frame yet, views made for the
// other layout, or (before anything is remembered or rebuilt) a bar the system no longer shows. Then it logs "not
// checked yet", looks once more lookAgainDelay later, and after that only logs: nothing remembered, nothing rebuilt.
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

    /// When the check looks (after the bar goes up), and how long it waits to look once more at a reading it could not
    /// trust: past the ~2 s the system can take before a just-presented bar reports isVisible (the idle screen's and the
    /// moments' 2 s grace in main.swift), so the second look is not cut short by the same thing.
    static let checkDelay: TimeInterval = 0.6
    static let lookAgainDelay: TimeInterval = 2.0

    /// One item as the check found it on the bar.
    struct Seen: Equatable {
        let name: String
        /// Made for this bar (one the bar has not asked for yet, or an older bar's, is not).
        var made = true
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

    /// What the check does with one reading of the bar.
    enum Step: Equatable {
        /// Judged: the log line; whether the failure is remembered (failureKey) and whether the bar is rebuilt classic.
        case verdict(line: String, remember: Bool, rebuild: Bool)
        /// Not judged: log the line and look once more in lookAgainDelay. Nothing remembered, nothing rebuilt.
        case lookAgain(line: String)
        /// Not judged, and it already looked again: only the line.
        case leave(line: String)
    }

    /// Why a reading cannot be judged, or nil when it can. `controls` is main.swift's word on the mode slide and the
    /// close box (not this bar's yet, not on screen), `rawRoom` the points between them as read just now. A view in its
    /// window with no frame is mid-layout at the first look; at the second (2.6 s after the bar went up, in a sane
    /// room) it is judged: 0 pt is then what the bar gives it.
    static func notYet(_ layout: GlobeLayout, controls: String?, rawRoom: CGFloat?, items: [Seen], again: Bool = false) -> String? {
        if let c = controls { return c }
        guard let raw = rawRoom, room(stripMaxX: 0, closeMinX: raw) != nil else { return "mid-layout" }
        guard items.contains(where: { $0.made }) else { return "none of the three made for this bar yet" }
        if !again, let s = items.first(where: { $0.onBar && $0.width < 1 }) { return "mid-layout, the \(s.name) has no frame yet" }
        let w = widths(layout)
        if items.contains(where: { $0.made && (($0.name == "monitor" && $0.asked != w.monitor) || ($0.name == "sky" && $0.asked != w.sky)) }) {
            return "its views were made for the other layout"
        }
        return nil
    }

    /// The check, start to end: judge the reading or not (notYet); a compact failure is acted on only while the system
    /// still shows the bar (`visible`, NSTouchBar.isVisible: isPresented goes stale when the system closes it). `again`
    /// is the second look; `mayRebuild` is false on a bar that is itself the classic rebuild (remembered, not rebuilt).
    static func assess(_ layout: GlobeLayout, greeting: String, controls: String?, rawRoom: CGFloat?, visible: Bool,
                       items: [Seen], gaps: (CGFloat, CGFloat)?, again: Bool, mayRebuild: Bool) -> Step {
        let read = rawRoom.map { "room \(Int($0)) pt" } ?? "room unmeasured"          // as measureRoom logs it
        func notJudged(_ why: String) -> Step {
            again ? .leave(line: "globe bar: \(layout.rawValue), not checked (\(why), \(read)); left as it is")
                  : .lookAgain(line: "globe bar: \(layout.rawValue), not checked yet (\(why), \(read)); again in \(Int(lookAgainDelay)) s")
        }
        if let why = notYet(layout, controls: controls, rawRoom: rawRoom, items: items, again: again) { return notJudged(why) }
        let r = rawRoom.flatMap { room(stripMaxX: 0, closeMinX: $0) }     // the reading taken now (never nil past notYet)
        let v = verdict(layout, items: items, room: r, greeting: greeting, gaps: gaps)
        guard v.fallBack else { return .verdict(line: v.line, remember: false, rebuild: false) }
        guard visible else { return notJudged("the bar is not on screen") }
        guard mayRebuild else {
            let line = v.line.replacingOccurrences(of: "; back to the classic layout",
                                                   with: "; this bar is already the classic rebuild, left as it is")
            return .verdict(line: line, remember: true, rebuild: false)
        }
        return .verdict(line: v.line, remember: true, rebuild: true)
    }
}
