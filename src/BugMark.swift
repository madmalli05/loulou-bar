import Foundation
import CoreGraphics

// ===========================================================================
// BugMark -- Layal's "something just happened" button.
//
// She is the tester now, in Lebanon; Ahmad reads her log (~/Library/Logs/LoulouBar.log) remotely. When something goes
// wrong (or is great) she slides the modes to the end and taps 🐞 (the last cell of ModeScrubber). The app then writes
// ONE block to the log, starting "BUG MARK #n", so `grep "BUG MARK" -A 20` finds that exact moment with what was on
// her bar.
//
// The block is built here, by a pure function of plain values (the harness tests it, tools/preview/bugmark.swift).
// Nothing personal ever goes in: no window titles, URLs, typed text, file names or contacts. The frontmost app's NAME
// is the only thing about what she is doing; the history holds the same short descriptions the log already uses
// ("bar opened (quiz)", "moments: plane over (a tap)").
// ===========================================================================

/// What the bar showed lately: in memory only, the last 3 minutes, at most 40 entries.
struct BarHistory {
    struct Entry: Equatable {
        var at: Date
        var what: String
    }

    static let window: TimeInterval = 180
    static let cap = 40

    private(set) var entries: [Entry] = []

    mutating func record(_ what: String, at now: Date = Date()) {
        entries.append(Entry(at: now, what: BugMark.clean(what, max: BugMark.entryLength)))
        entries = Self.recent(entries, now: now)
    }

    /// The entries from the last 3 minutes, the newest 40 of them, in the order they happened.
    static func recent(_ all: [Entry], now: Date) -> [Entry] {
        Array(all.filter { now.timeIntervalSince($0.at) <= window }.suffix(cap))
    }
}

/// Everything a mark says, as plain values (main.swift fills it in; nothing else goes into the text).
struct BugSnapshot {
    var number: Int
    var version: String
    /// The mode she is in ("quiz").
    var mode: String
    /// What the bar is showing now ("mode bar: quiz", "idle: house", "game: coffee"...).
    var showing: String
    var history: [BarHistory.Entry]
    var now: Date
    /// The frontmost app's NAME (nothing else about it), if there is one.
    var frontApp: String?
    /// How long ago her last touches on the Touch Bar BEFORE the 🐞 tap ended, newest first (BarTouchWatch.touchesBefore;
    /// the tap itself is a touch, so "since the last touch" would always be 0). Empty: none heard; nil: not listening.
    var barTouchesBefore: [TimeInterval]?
    /// Seconds since her last key and since the pointer last moved, clicked or scrolled (BugMark.inputAges; not the
    /// HID idle time, which the 🐞 tap itself resets). nil: could not be read.
    var sinceKey: TimeInterval?
    var sincePointer: TimeInterval?
    var batteryPercent: Int
    var onAC: Bool
    var charging: Bool
    var displayAsleep: Bool
    /// When the Mac booted and the app launched: wall-clock instants, so both uptimes count the nights it slept (nil:
    /// unknown). And how much of the Mac's uptime it was awake (ProcessInfo.systemUptime, which leaves sleep out).
    var bootedAt: Date?
    var macAwake: TimeInterval
    var launchedAt: Date?
}

enum BugMark {
    /// Every mark's first line starts with this, then its number.
    static let prefix = "BUG MARK #"
    /// The UserDefaults counter: how many marks she has made, ever.
    static let countKey = "bugMarks.count"
    /// The longest a history entry or an app name may be in a mark.
    static let entryLength = 90
    static let appNameLength = 40
    /// The block's later lines line up under the first one's text (Log.write puts "HH:mm:ss  " before it).
    static let indent = String(repeating: " ", count: 10)

    /// The next mark's number (1, 2, 3... across launches), counted in `defaults`.
    static func nextNumber(_ defaults: UserDefaults = .standard) -> Int {
        let n = max(0, defaults.integer(forKey: countKey)) + 1
        defaults.set(n, forKey: countKey)
        return n
    }

    /// The block for the log: one string, its first line "BUG MARK #n ...", the history newest first (so even a
    /// short `grep -A` shows what happened just before), and a closing line to find the end of it.
    static func text(_ s: BugSnapshot) -> String {
        let history = BarHistory.recent(s.history, now: s.now)
        var lines: [String] = []
        lines.append("\(prefix)\(s.number)  (🐞 tapped)  v\(clean(s.version, max: 20))")
        lines.append("  mode: \(clean(s.mode, max: 20))")
        lines.append("  showing: \(clean(s.showing, max: entryLength))")
        lines.append("  front app: \(s.frontApp.map { clean($0, max: appNameLength) }.flatMap { $0.isEmpty ? nil : $0 } ?? "none")")
        let touches = s.barTouchesBefore.map { $0.isEmpty ? "none heard" : $0.map(duration).joined(separator: ", ") + " ago" }
        lines.append("  touch bar, touches before the 🐞 tap: \(touches ?? "not listening")")
        lines.append("  keyboard: \(ago(s.sinceKey)), pointer: \(ago(s.sincePointer))")
        let plug = s.onAC ? (s.charging ? "plugged in, charging" : "plugged in, not charging") : "on battery"
        lines.append("  battery: \(s.batteryPercent)%, \(plug)")
        lines.append("  display: \(s.displayAsleep ? "asleep" : "awake")")
        let mac = s.bootedAt.map { "\(duration(s.now.timeIntervalSince($0))) since boot" } ?? "unknown"
        let app = s.launchedAt.map { "\(duration(s.now.timeIntervalSince($0))) since launch" } ?? "unknown"
        lines.append("  uptime: Mac \(mac) (awake \(duration(s.macAwake)) of it), app \(app)")
        if history.isEmpty {
            lines.append("  the bar, last 3 min: nothing recorded")
        } else {
            lines.append("  the bar, last 3 min, newest first (\(history.count)):")
            for e in history.reversed() {
                lines.append("    \(age(e.at, now: s.now)) s ago  \(clean(e.what, max: entryLength))")
            }
        }
        lines.append("  end of bug mark #\(s.number)")
        return lines.enumerated().map { $0.offset == 0 ? $0.element : indent + $0.element }.joined(separator: "\n")
    }

    /// "12 s ago", or "unknown".
    private static func ago(_ t: TimeInterval?) -> String { t.map { "\(duration($0)) ago" } ?? "unknown" }

    /// What a key and what the pointer is, for inputAges: the same events BarTouchWatch.checkIdle tells the Touch Bar
    /// apart from (measured on her bar: a Touch Bar touch moves none of them, while it resets the HID idle time).
    static let keyEvents: [CGEventType] = [.keyDown, .flagsChanged]
    static let pointerEvents: [CGEventType] = [.mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown,
                                               .leftMouseDragged, .rightMouseDragged, .scrollWheel]

    /// Seconds since her last key and since the pointer last moved, clicked or scrolled (nil: could not be read).
    /// `since` is CGEventSource's own counter; the harness passes its own.
    static func inputAges(_ since: (CGEventType) -> Double = {
        CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0)
    }) -> (key: TimeInterval?, pointer: TimeInterval?) {
        func newest(_ types: [CGEventType]) -> TimeInterval? { types.map(since).filter { $0.isFinite && $0 >= 0 }.min() }
        return (newest(keyEvents), newest(pointerEvents))
    }

    /// When the Mac last booted, by the wall clock (sysctl kern.boottime; nil if it cannot be read).
    static func bootDate() -> Date? {
        var tv = timeval()
        var size = MemoryLayout<timeval>.size
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&mib, 2, &tv, &size, nil, 0) == 0, tv.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(tv.tv_sec) + TimeInterval(tv.tv_usec) / 1_000_000)
    }

    /// Whole seconds from `at` to `now` (never negative: a clock set back shows 0).
    static func age(_ at: Date, now: Date) -> Int {
        max(0, Int(now.timeIntervalSince(at).rounded(.down)))
    }

    /// "42 s", "3 min 05 s", "2 h 07 min".
    static func duration(_ t: TimeInterval) -> String {
        guard t.isFinite else { return "?" }
        let s = max(0, Int(t.rounded(.down)))
        if s < 120 { return "\(s) s" }
        if s < 7200 { return String(format: "%d min %02d s", s / 60, s % 60) }
        return String(format: "%d h %02d min", s / 3600, (s % 3600) / 60)
    }

    /// One line, at most `n` characters: line breaks and control characters become spaces, so nothing fed in can add
    /// a line of its own to the block.
    static func clean(_ s: String, max n: Int) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            let control = u.value < 0x20 || (0x7F...0x9F).contains(u.value) || u.value == 0x2028 || u.value == 0x2029
            out.append(control ? " " : u)
        }
        var r = String(out).trimmingCharacters(in: .whitespaces)
        if r.count > n { r = String(r.prefix(max(0, n - 1))) + "…" }
        return r
    }
}
