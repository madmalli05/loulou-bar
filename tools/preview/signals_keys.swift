import Cocoa
_ = NSApplication.shared

// KeyWatch + NoteFetcher, checked without a keyboard or a network:
//   - typing rhythm on synthetic key streams in simulated time (wpm, on fire, bursts, long messages, pauses),
//     driven exactly like KeyWatch drives it (one timer for the next due moment), counting the wake-ups
//   - key kinds and shortcuts from key codes + modifiers, through the real tap handler with synthetic CGEvents
//   - the fake-typing hook in real time
//   - note parsing, the pending rules, ETag / offline cache, and that no log line carries a character or a URL
// Writes a timeline still of a simulated session (through a bottom-up AND a top-down host, compared).
//   bash tools/preview.sh signals_keys out.png          checks + still
//   LIVE=1 bash tools/preview.sh signals_keys out.png   the real tap for 20 s: kinds and stats only, never characters
//   (or `live` as argv[2], once preview.sh passes extra arguments on; today it passes only out.png)

func newSheet(_ w: Int, _ h: Int) -> (NSBitmapImageRep, NSGraphicsContext) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return (r, NSGraphicsContext(bitmapImageRep: r)!)
}
func label(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 13, color: NSColor = NSColor(white: 0.85, alpha: 1)) {
    (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: color])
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

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}

let outPath = CommandLine.arguments[1]

// ===========================================================================
// LIVE: the real tap for 20 s. Prints kinds and numbers only.
// ===========================================================================
if (CommandLine.arguments.count > 2 && CommandLine.arguments[2] == "live") || ProcessInfo.processInfo.environment["LIVE"] == "1" {
    let kw = KeyWatch()
    kw.log = { print("log: \($0)") }
    var keys = 0
    kw.onKey = { e in
        keys += 1
        let name: String
        if case .letter = e.kind { name = "letter" } else { name = "\(e.kind)" }   // never the character
        print("key \(name)\(e.printable ? " (printable)" : "")\(e.isRepeat ? " (repeat)" : "")")
    }
    kw.onRhythm = { print("rhythm \($0)") }
    kw.start()
    print("secure input: \(kw.isSecureInput ? "ON (password field: the tap sees nothing)" : "off"); type for 20 s...")
    let t0 = Date()
    while Date().timeIntervalSince(t0) < 20 {
        RunLoop.main.run(until: Date().addingTimeInterval(2))
        print(String(format: "  %4.0f s  keys %d  wpm %.0f  typing %@  on fire %@", Date().timeIntervalSince(t0), keys, kw.wpm,
                     kw.rhythm.typing ? "yes" : "no", kw.rhythm.onFire ? "yes" : "no"))
    }
    kw.stop()
    exit(0)
}

// ===========================================================================
// 1. Typing rhythm in simulated time
// ===========================================================================

/// Deterministic random numbers, so a failure can be replayed.
struct SplitMix { var s: UInt64
    mutating func next() -> Double {
        s &+= 0x9E3779B97F4A7C15; var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }
}

/// Feeds a TypingRhythm the way KeyWatch does: keys as they come, and ONE pending timer for the next due moment
/// (armed when none is pending, re-armed when it fires), so `wakeups` is what the real app would spend.
struct Sim {
    var r = TypingRhythm()
    var events: [(t: Double, e: RhythmEvent)] = []
    var keys: [KeyEvent] = []
    var pending: Double?
    var wakeups = 0
    var t = 0.0
    var rng = SplitMix(s: 7)

    mutating func advance(to end: Double) {
        while let p = pending, p <= end {
            wakeups += 1
            for e in r.tick(at: p) { events.append((p, e)) }
            pending = r.nextDue
        }
        t = max(t, end)
    }
    mutating func key(_ kind: KeyKind, printable: Bool = true, repeating: Bool = false, at time: Double? = nil) {
        let at = time ?? t
        advance(to: at)
        let k = KeyEvent(kind: kind, printable: printable, isRepeat: repeating, time: at)
        keys.append(k)
        for e in r.key(k) { events.append((at, e)) }
        if pending == nil { pending = r.nextDue }
    }
    /// Types words ("aaaa ") at `wpm` for `seconds`, each gap off by up to +-jitter. Returns the wpm readings
    /// (time, measured) taken at every key.
    @discardableResult
    mutating func type(wpm: Double, seconds: Double, jitter: Double = 0.3) -> [(Double, Double)] {
        let gap = 60 / (wpm * 5), end = t + seconds
        var readings: [(Double, Double)] = [], i = 0
        while t + gap <= end {
            t += gap * (1 + jitter * (rng.next() * 2 - 1))
            i += 1
            key(i % 5 == 0 ? .space : .letter("a"))
            readings.append((t, r.wpm(at: t)))
        }
        return readings
    }
    mutating func wait(_ s: Double) { advance(to: t + s) }
    func times(_ e: RhythmEvent) -> [Double] { events.filter { $0.e == e }.map { $0.t } }
}

print("typing rhythm (simulated time)")
for wpm in [30.0, 45, 60, 70, 90, 120] {
    var s = Sim(); s.rng = SplitMix(s: UInt64(wpm))
    let readings = s.type(wpm: wpm, seconds: 40)
    let start = readings.first!.0
    let early = readings.filter { $0.0 - start >= 3 && $0.0 - start < 10 }.map { abs($0.1 - wpm) / wpm }.max()!
    let steady = readings.filter { $0.0 - start >= 10 }.map { abs($0.1 - wpm) / wpm }.max()!
    check(String(format: "wpm %3.0f, typed with +-30%% jitter", wpm), steady <= 0.10 && early <= 0.10,
          String(format: "(worst error %.1f%% from 10 s on, %.1f%% in seconds 3-10)", steady * 100, early * 100))
}

do {
    var s = Sim()
    s.type(wpm: 45, seconds: 40)
    let fire = s.times(.onFire)
    check("on fire after 12 s at 45 wpm", fire.count == 1 && fire[0] >= 12 && fire[0] <= 15,
          fire.first.map { String(format: "(at %.1f s)", $0) } ?? "(never)")
    let stopAt = s.t
    s.wait(1)
    s.type(wpm: 45, seconds: 5)                   // a 1 s hesitation does not cool her down
    check("a 1 s hesitation keeps the fire", s.times(.cooled).isEmpty && s.r.onFire)
    let last = s.t
    s.wait(600)
    let cooled = s.times(.cooled), stopped = s.times(.typingStopped), paused = s.times(.pause)
    check("cools 3 s after the last key", cooled.count == 1 && abs(cooled[0] - (last + 3)) < 1e-9,
          cooled.first.map { String(format: "(+%.2f s)", $0 - last) } ?? "(never)")
    check("typing stops 1.5 s after the last key, not during a 1 s hesitation",
          stopped.count == 1 && abs(stopped[0] - (last + 1.5)) < 1e-9, String(format: "(hesitated at %.1f s)", stopAt))
    check("one pause, 5 s after the last key", paused.count == 1 && abs(paused[0] - (last + 5)) < 1e-9)
    check("nothing pending once she has paused (no timer while idle)", s.r.nextDue == nil && s.pending == nil)
}
do {
    var s = Sim()
    s.type(wpm: 45, seconds: 18)
    let slow = s.t
    s.type(wpm: 18, seconds: 20, jitter: 0.1)
    let cooled = s.times(.cooled)
    check("slowing to 18 wpm without a pause cools her too", s.times(.onFire).count == 1 && cooled.count == 1 && s.r.typing,
          cooled.first.map { String(format: "(%.1f s after slowing down)", $0 - slow) } ?? "(never)")
}
for wpm in [25.0, 30] {
    var s = Sim(); s.rng = SplitMix(s: 99)
    s.type(wpm: wpm, seconds: 120)
    check(String(format: "never on fire at %.0f wpm (2 minutes)", wpm), s.times(.onFire).isEmpty)
}
do {
    var s = Sim()
    s.type(wpm: 75, seconds: 9); s.wait(4); s.type(wpm: 75, seconds: 9)
    check("on fire needs 12 s without a 3 s break (9 + 9 s with a 4 s gap)", s.times(.onFire).isEmpty)
    s.wait(6); s.type(wpm: 75, seconds: 3)
    let readings = s.type(wpm: 75, seconds: 0.5)
    check("after a pause the wpm starts fresh (no left-over keys)", readings.allSatisfy { abs($0.1 - 75) / 75 < 0.25 },
          String(format: "(%.0f wpm 3 s into the new burst)", readings.last!.1))
}
do {
    var s = Sim()
    s.type(wpm: 70, seconds: 60)
    let typingWake = s.wakeups
    s.wait(5.01)
    let w = s.wakeups
    s.wait(3600)
    check("timer wake-ups: about one per 1.5 s while typing", typingWake <= 45, "(\(typingWake) in 60 s of typing)")
    check("timer wake-ups: none in the hour after the pause", s.wakeups == w)
}

print("\nbackspaces, messages, typing started/stopped")
do {
    var s = Sim()
    for k in 0..<4 { s.key(.backspace, printable: false, at: 10 + 0.3 * Double(k)) }
    check("4 backspaces in 0.9 s: a burst", s.times(.backspaceBurst).count == 1)
    for k in 0..<4 { s.key(.backspace, printable: false, at: 20 + 0.6 * Double(k)) }
    check("4 backspaces over 1.8 s: no burst", s.times(.backspaceBurst).count == 1)
    for k in 0..<8 { s.key(.backspace, printable: false, at: 30 + 0.1 * Double(k)) }
    check("8 quick backspaces: one burst (one per run)", s.times(.backspaceBurst).count == 2)
    s.key(.backspace, printable: false, at: 40)
    for k in 1...5 { s.key(.backspace, printable: false, repeating: true, at: 40 + 0.08 * Double(k)) }
    check("holding backspace down counts", s.times(.backspaceBurst).count == 3)
    for k in 1...120 { s.key(.backspace, printable: false, repeating: true, at: 40.4 + 0.03 * Double(k)) }
    check("held 4 s in all at the fastest key repeat: still that one burst", s.times(.backspaceBurst).count == 3)
    for k in 0..<4 { s.key(.backspace, printable: false, at: 46 + 0.2 * Double(k)) }
    check("a new run after a 1.5 s break: a new burst", s.times(.backspaceBurst).count == 4)
}
func message(_ chars: Int, _ s: inout Sim) { for _ in 0..<chars { s.t += 0.15; s.key(.letter("a")) }; s.t += 0.2; s.key(.enter, printable: false) }
do {
    var s = Sim()
    message(45, &s)
    check("45 characters then Enter: long message sent", s.times(.longMessageSent).count == 1)
    message(30, &s)
    check("30 characters then Enter: not long", s.times(.longMessageSent).count == 1)
    for _ in 0..<25 { s.t += 0.15; s.key(.letter("a")) }; s.wait(6)
    message(25, &s)
    check("25, a pause, 25 more then Enter: not long (a pause starts over)", s.times(.longMessageSent).count == 1)
    s.key(.letter("a"))
    for _ in 0..<60 { s.t += 0.03; s.key(.letter("a"), repeating: true) }
    s.key(.enter, printable: false)
    check("a key held down is not typing (60 repeats then Enter)", s.times(.longMessageSent).count == 1)
    for _ in 0..<50 { s.t += 0.15; s.key(.copy, printable: false) }
    s.key(.enter, printable: false)
    check("shortcuts are not characters", s.times(.longMessageSent).count == 1)
    let started = s.times(.typingStarted).count, stopped = s.times(.typingStopped).count
    s.wait(10)
    check("typing started/stopped pair up", s.times(.typingStarted).count == s.times(.typingStopped).count,
          "(\(started) starts, \(stopped)->\(s.times(.typingStopped).count) stops)")
    var q = Sim()
    q.key(.arrow, printable: false); q.key(.escape, printable: false); q.key(.capsLock(true), printable: false)
    check("arrows, escape and caps lock are not typing", q.events.isEmpty && q.r.nextDue == nil)
}

// ===========================================================================
// 2. Key kinds and shortcuts
// ===========================================================================
print("\nkey kinds and shortcuts")
let cmd = CGEventFlags.maskCommand, shift = CGEventFlags.maskShift
let table: [(String, Int, CGEventFlags, Character?, KeyKind)] = [
    ("⌘C", 8, cmd, "c", .copy), ("⌘V", 9, cmd, "v", .paste), ("⌘X", 7, cmd, "x", .cut),
    ("⌘Z", 6, cmd, "z", .undo), ("⇧⌘Z", 6, [cmd, shift], "Z", .redo), ("⌘S", 1, cmd, "s", .save),
    ("⌘A", 0, cmd, "a", .selectAll), ("⌘F", 3, cmd, "f", .find),
    ("⌘Z on AZERTY (the W key)", 13, cmd, "z", .undo), ("⌘A on AZERTY (the Q key)", 12, cmd, "a", .selectAll),
    ("⌘C on the Arabic layout (ؤ)", 8, cmd, "ؤ", .copy), ("⌘Q", 12, cmd, "q", .other), ("⌘Tab", 48, cmd, "\t", .other),
    ("Return", 36, [], "\r", .enter), ("keypad Enter", 76, [], "\u{3}", .enter), ("Tab", 48, [], "\t", .tab),
    ("Space", 49, [], " ", .space), ("Delete", 51, [], "\u{8}", .backspace), ("Escape", 53, [], "\u{1b}", .escape),
    ("Left", 123, [], "\u{F702}", .arrow), ("Up", 126, [], "\u{F700}", .arrow),
    ("k", 40, [], "k", .letter("k")), ("K", 40, shift, "K", .letter("K")), ("Arabic ب", 11, [], "ب", .letter("ب")),
    ("é", 19, [], "é", .letter("é")), ("7", 26, [], "7", .digit), ("Arabic-Indic ٧", 26, [], "٧", .digit),
    (".", 47, [], ".", .other), ("F5", 96, [], "\u{F708}", .other),
]
var mapped = 0
for (name, code, flags, ch, want) in table {
    let got = KeyKind.classify(keyCode: code, flags: flags, char: ch)
    if got == want { mapped += 1 } else { check("classify \(name)", false, "(got \(got), want \(want))") }
}
check("\(table.count) key codes + modifiers map to the right kind", mapped == table.count)
let printables: [(String, Int, CGEventFlags, Character?, Bool)] = [
    ("letter", 40, [], "k", true), ("space", 49, [], " ", true), (".", 47, [], ".", true), ("digit", 26, [], "7", true),
    ("⌘K", 40, cmd, "k", false), ("⌃A", 0, .maskControl, "\u{1}", false), ("F5", 96, [], "\u{F708}", false),
    ("forward delete", 117, [], "\u{F728}", false), ("Return", 36, [], "\r", false), ("Delete", 51, [], "\u{8}", false),
]
check("printable: letters, digits, space, punctuation; not shortcuts, F-keys, Return, Delete",
      printables.allSatisfy { KeyEvent(keyCode: $0.1, flags: $0.2, char: $0.3, isRepeat: false, time: 0).printable == $0.4 })

// Through the real tap handler, with synthetic events (creating them needs no permission and posts nothing).
do {
    let kw = KeyWatch()
    var logs: [String] = []
    kw.log = { logs.append($0) }
    var seen: [KeyEvent] = []
    kw.onKey = { seen.append($0) }
    func ev(_ code: Int, _ flags: CGEventFlags = [], _ text: String? = nil, type: CGEventType = .keyDown, repeating: Bool = false) -> CGEvent {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true)!
        e.flags = flags
        if let text { let u = Array(text.utf16); e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u) }
        if repeating { e.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
        e.type = type
        return e
    }
    kw.handle(.keyDown, ev(40, [], "k"))
    kw.handle(.keyDown, ev(8, cmd, "c"))
    kw.handle(.keyDown, ev(6, [cmd, shift], "Z"))
    kw.handle(.flagsChanged, ev(57, .maskAlphaShift, type: .flagsChanged))
    kw.handle(.flagsChanged, ev(57, [], type: .flagsChanged))
    kw.handle(.flagsChanged, ev(56, shift, type: .flagsChanged))        // shift alone: not a key
    kw.handle(.keyDown, ev(51, [], "\u{8}", repeating: true))
    kw.handle(.keyDown, ev(11, [], "ب"))
    let kinds = seen.map { $0.kind }
    check("the tap handler: k, ⌘C, ⇧⌘Z, caps on, caps off, held Delete, ب",
          kinds == [.letter("k"), .copy, .redo, .capsLock(true), .capsLock(false), .backspace, .letter("ب")],
          "(\(kinds.count) keys)")
    check("held keys are flagged as repeats", seen.map { $0.isRepeat } == [false, false, false, false, false, true, false])

    // the cost of one key in the tap callback (the classification, the rhythm, the timer check)
    let events = (0..<500).map { i in ev(i % 7 == 0 ? 49 : 40, [], i % 7 == 0 ? " " : "k") }
    kw.onKey = { _ in }
    let t0 = Date()
    for k in 0..<100_000 { kw.handle(.keyDown, events[k % events.count]) }
    let us = Date().timeIntervalSince(t0) / 100_000 * 1e6
    check("one key costs well under a millisecond in the tap", us < 50, String(format: "(%.1f µs a key)", us))
    check("no log line per key (100,007 keys, \(logs.count) lines)", logs.isEmpty)
    kw.handle(.tapDisabledByTimeout, ev(0))
    check("a timed-out tap is re-enabled and logged once, without a key in it",
          logs.count == 1 && logs[0].contains("re-enabled"), "(\(logs.first ?? "-"))")
    print("  secure input on this Mac right now: \(kw.isSecureInput ? "on" : "off")")
}

// ===========================================================================
// 3. The fake typing hook, in real time
// ===========================================================================
print("\nfake typing hook (real time, ~11 s)")
do {
    let kw = KeyWatch()
    var logs: [String] = []
    kw.log = { logs.append($0) }
    var keys = 0
    var rhythm: [(Double, RhythmEvent)] = []
    let t0 = ProcessInfo.processInfo.systemUptime
    kw.onKey = { _ in keys += 1 }
    kw.onRhythm = { rhythm.append((ProcessInfo.processInfo.systemUptime - t0, $0)) }
    kw.simulateTyping(wpm: 150, seconds: 4)
    DispatchQueue.main.asyncAfter(deadline: .now() + 9) { kw.simulateBackspaces() }
    RunLoop.main.run(until: Date().addingTimeInterval(11))
    let seq = rhythm.map { $0.1 }
    print("  " + rhythm.map { String(format: "%.1fs %@", $0.0, "\($0.1)") }.joined(separator: ", "))
    check("~50 keys at 150 wpm for 4 s, then Enter", abs(keys - 56) <= 4, "(\(keys) keys incl. Enter and 5 backspaces)")
    check("started, long message, stopped, pause, then a backspace burst",
          seq == [.typingStarted, .longMessageSent, .typingStopped, .pause, .typingStarted, .backspaceBurst])
    if let stop = rhythm.first(where: { $0.1 == .typingStopped }), let pause = rhythm.first(where: { $0.1 == .pause }) {
        check("the due timer fires on time", abs(pause.0 - stop.0 - 3.5) < 0.2, String(format: "(stopped %.2f s, paused %.2f s)", stop.0, pause.0))
    }
    check("its log line says the rate, nothing typed", logs == ["keys: simulating 150 wpm for 4 s"])
}

// ===========================================================================
// 4. Notes from Ahmad
// ===========================================================================
print("\nnotes: parsing")
let gist = """
# Notes for Loulou -- only the lines without a # show.
# Keep it under 140 characters.

Good luck on the   cardio exam today!
   You've got this 💪
"""
check("comments dropped, whitespace collapsed", NoteFetcher.parse(gist) == "Good luck on the cardio exam today! You've got this 💪")
check("only comments: no note", NoteFetcher.parse("# nothing yet\n  # still nothing\n\n") == nil)
check("empty: no note", NoteFetcher.parse("") == nil && NoteFetcher.parse(" \n\t \n") == nil)
check("an indented '#' line is still a comment", NoteFetcher.parse("  # reminder\nhi") == "hi")
let long = String(repeating: "Loulou is the best future doctor ", count: 8)
let capped = NoteFetcher.parse(long)!
check("capped at 140 at a word, with an ellipsis", capped.count <= 140 && capped.hasSuffix("…") && !capped.hasSuffix(" …")
      && long.hasPrefix(String(capped.dropLast())) && long.dropFirst(capped.count - 1).first == " ",
      "(\(capped.count) chars: …\(capped.suffix(24)))")
let exact = String(repeating: "x", count: 140)
check("exactly 140 is kept whole", NoteFetcher.parse(exact) == exact)
check("a word ending at character 139 is kept", NoteFetcher.parse(String(repeating: "abcd ", count: 40))
      == String(repeating: "abcd ", count: 27) + "abcd…")
let oneWord = String(repeating: "y", count: 200)
check("one 200-character word is cut hard", NoteFetcher.parse(oneWord)!.count == 140)
check("identity is stable and differs between texts",
      NoteFetcher.identity("hi") == NoteFetcher.identity("hi") && NoteFetcher.identity("hi") != NoteFetcher.identity("hi!")
      && NoteFetcher.identity("hi").count == 16)

print("\nnotes: pending, cache, network")
let suite = "ca.loulou.preview.notes"
let defaults = UserDefaults(suiteName: suite)!
defaults.removePersistentDomain(forName: suite)
var clock = Date(timeIntervalSince1970: 1_800_000_000)
var noteLogs: [String] = []
func makeFetcher() -> NoteFetcher {
    let f = NoteFetcher(url: URL(string: "https://gist.githubusercontent.com/madmalli05/0000/raw/loulou-note.txt")!, defaults: defaults)
    f.now = { clock }
    f.log = { noteLogs.append($0) }
    return f
}
let notes = makeFetcher()
var announced: [String] = []
notes.onNew = { announced.append($0) }
check("nothing yet", notes.text == nil && notes.pending == nil)
notes.receive(raw: gist)
check("a new note is announced and pending", announced.count == 1 && notes.pending == announced[0])
notes.markShown(); clock += 20; notes.markShown(); clock += 20; notes.markShown()
check("wake, unlock and screen-on greetings within a minute count once", defaults.integer(forKey: "noteShown") == 1)
clock += 3600; notes.markShown()
check("still pending after 2 greetings", notes.pending != nil)
clock += 3600; notes.markShown()
check("not pending after 3 greetings", notes.pending == nil && notes.text != nil)
clock += 3600; notes.markShown()
check("markShown with nothing pending is a no-op", defaults.integer(forKey: "noteShown") == 3)
notes.receive(raw: "# a new comment for me\n" + gist + "\n\n  ")
check("same text (new comments, spacing) is not announced again", announced.count == 1 && notes.pending == nil)
notes.receive(raw: "Proud of you. Dinner on me Friday 🍕")
check("a different note is announced, fresh", announced.count == 2 && notes.pending == "Proud of you. Dinner on me Friday 🍕")
clock += 47 * 3600
check("pending at 47 h", notes.pending != nil)
clock += 2 * 3600
check("not pending at 49 h (never shown)", notes.pending == nil && notes.text != nil)
let relaunch = makeFetcher()
check("a relaunch keeps the last note (offline cache)", relaunch.text == "Proud of you. Dinner on me Friday 🍕")
notes.receive(raw: "Text me when you land ✈️")
check("survives a relaunch while pending", makeFetcher().pending == "Text me when you land ✈️")

// The network: fake responses, delivered like URLSession's (another queue), then back on main.
var requests: [URLRequest] = []
var reply: (Data?, Int?, String?) = (nil, nil, nil)
notes.load = { req, done in
    requests.append(req)
    DispatchQueue.global().async {
        let (body, status, etag) = reply
        let r = status.map { HTTPURLResponse(url: req.url!, statusCode: $0, httpVersion: nil,
                                             headerFields: etag.map { ["ETag": $0] } ?? [:])! }
        done(body, r, status == nil ? URLError(.notConnectedToInternet) : nil)
    }
}
func fetchNow(_ reason: String = "test") { notes.fetch(reason: reason); RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
reply = ("# hi Ahmad\nGo get that A+".data(using: .utf8), 200, "\"etag-1\"")
fetchNow()
check("200: the note arrives", announced.last == "Go get that A+" && notes.pending == "Go get that A+")
reply = (nil, 304, "\"etag-1\"")
fetchNow()
check("the next request sends If-None-Match", requests.last?.value(forHTTPHeaderField: "If-None-Match") == "\"etag-1\"")
check("304: nothing changes", notes.pending == "Go get that A+" && announced.count == 4)
noteLogs.removeAll()
reply = (nil, nil, nil)
for k in 0..<5 { clock += 600; fetchNow(k == 0 ? "wake" : "timer") }
check("offline: the cached note stays", notes.text == "Go get that A+" && notes.pending == "Go get that A+")
check("offline: logged once in 50 minutes", noteLogs.count == 1, "(\(noteLogs.first ?? "-"))")
clock += 3600; fetchNow("timer")
check("offline: logged again after an hour", noteLogs.count == 2)
reply = (nil, 500, nil)
clock += 3600; fetchNow("timer")
check("a server error keeps the cache too", notes.text == "Go get that A+" && noteLogs.last?.contains("HTTP 500") == true)
reply = ("# only comments now".data(using: .utf8), 200, "\"etag-2\"")
fetchNow()
check("an emptied gist means no note", notes.text == nil && notes.pending == nil)
check("no If-None-Match without a cached note", { reply = (nil, 304, nil); fetchNow(); return requests.last?.value(forHTTPHeaderField: "If-None-Match") == nil }())
let allNoteLogs = noteLogs.joined(separator: "\n")
check("no log line carries a URL or a note's words",
      !allNoteLogs.contains("http") && !allNoteLogs.contains("gist") && !allNoteLogs.contains("A+") && !allNoteLogs.contains("Friday"),
      "(\(noteLogs.count) lines, e.g. \"\(noteLogs.first ?? "")\")")
let cfg = NoteFetcher.session.configuration
check("the real session: 15 s, no URL cache, waits for Wi-Fi after a wake",
      cfg.timeoutIntervalForRequest == 15 && cfg.timeoutIntervalForResource == 15 && cfg.waitsForConnectivity
      && cfg.requestCachePolicy == .reloadIgnoringLocalCacheData && requests.first?.url?.host == "gist.githubusercontent.com")
defaults.removePersistentDomain(forName: suite)

// ===========================================================================
// 5. A timeline still: one simulated session, wpm and the moments, for a human to read
// ===========================================================================
var sess = Sim(); sess.rng = SplitMix(s: 3)
sess.wait(2)
sess.type(wpm: 72, seconds: 26)                                  // on fire at ~22 s
sess.wait(1.2); sess.type(wpm: 72, seconds: 8)                    // a hesitation, still on fire
sess.key(.enter, printable: false)                                // a long message sent
let typo = sess.t + 0.9
for k in 0..<5 { sess.key(.backspace, printable: false, at: typo + 0.2 * Double(k)) }  // a typo, rubbed out
sess.type(wpm: 50, seconds: 6)
sess.wait(7)                                                      // cools, stops, pauses
sess.type(wpm: 40, seconds: 18)
sess.key(.enter, printable: false)
sess.wait(8)
// the wpm curve: the same keys replayed through a fresh rhythm, read at 10 Hz (wpm(at:) is a pure read)
var curve: [(Double, Double)] = []
do {
    var r = TypingRhythm(), i = 0
    for k in 0...Int(sess.t * 10) {
        let t = Double(k) / 10
        while i < sess.keys.count && sess.keys[i].time <= t { _ = r.key(sess.keys[i]); i += 1 }
        _ = r.tick(at: t)
        curve.append((t, r.wpm(at: t)))
    }
}

let CW: CGFloat = 1100, CH: CGFloat = 300
func drawChart() {
    // top-down: y grows downward, like every view on the bar
    let left: CGFloat = 50, right: CGFloat = CW - 20, top: CGFloat = 50, bottom: CGFloat = CH - 40
    let tMax = sess.t, wMax = 100.0
    func x(_ t: Double) -> CGFloat { left + CGFloat(t / tMax) * (right - left) }
    func y(_ w: Double) -> CGFloat { bottom - CGFloat(min(w, wMax) / wMax) * (bottom - top) }
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: CW, height: CH).fill()
    // typing bands
    var since: Double?
    for (t, e) in sess.events {
        if e == .typingStarted { since = t }
        if e == .typingStopped, let s = since {
            NSColor(calibratedRed: 0.2, green: 0.35, blue: 0.6, alpha: 0.35).setFill()
            NSRect(x: x(s), y: top, width: x(t) - x(s), height: bottom - top).fill(); since = nil
        }
    }
    // on-fire band
    if let f = sess.times(.onFire).first, let c = sess.times(.cooled).first {
        NSColor(calibratedRed: 1, green: 0.45, blue: 0.1, alpha: 0.35).setFill()
        NSRect(x: x(f), y: top, width: x(c) - x(f), height: bottom - top).fill()
    }
    // grid
    NSColor(white: 0.3, alpha: 1).setStroke()
    for w in stride(from: 0.0, through: wMax, by: 20) {
        let p = NSBezierPath(); p.move(to: NSPoint(x: left, y: y(w))); p.line(to: NSPoint(x: right, y: y(w))); p.lineWidth = 0.5; p.stroke()
        label("\(Int(w))", 14, y(w) - 8, size: 11, color: NSColor(white: 0.55, alpha: 1))
    }
    let fireLine = NSBezierPath(); fireLine.move(to: NSPoint(x: left, y: y(TypingRhythm.fireWPM))); fireLine.line(to: NSPoint(x: right, y: y(TypingRhythm.fireWPM)))
    NSColor.systemOrange.setStroke(); fireLine.setLineDash([4, 3], count: 2, phase: 0); fireLine.stroke()
    for s in stride(from: 0.0, through: tMax, by: 10) { label("\(Int(s)) s", x(s) - 8, bottom + 6, size: 11, color: NSColor(white: 0.55, alpha: 1)) }
    // wpm
    let line = NSBezierPath()
    for (k, (t, w)) in curve.enumerated() { let p = NSPoint(x: x(t), y: y(w)); if k == 0 { line.move(to: p) } else { line.line(to: p) } }
    NSColor.white.setStroke(); line.lineWidth = 1.6; line.stroke()
    // moments
    let names: [RhythmEvent: (String, NSColor)] = [
        .onFire: ("on fire", .systemOrange), .cooled: ("cooled", .systemTeal), .backspaceBurst: ("backspace burst", .systemRed),
        .longMessageSent: ("long message sent", .systemGreen), .pause: ("pause", .systemPurple)]
    var row = 0
    for (t, e) in sess.events {
        guard let (n, c) = names[e] else { continue }
        c.setStroke()
        let p = NSBezierPath(); p.move(to: NSPoint(x: x(t), y: top - 4)); p.line(to: NSPoint(x: x(t), y: bottom)); p.lineWidth = 1.2; p.stroke()
        label(n, x(t) + 3, top - 22 - CGFloat(row % 2) * 16 + 16, size: 11, color: c)
        row += 1
    }
    label("typing rhythm, one simulated session: wpm (white), typing (blue), on fire (orange band), the fire threshold (dashed)", left, 6, size: 12)
}
var worst = 0.0
do {
    func render(_ flipped: Bool) -> NSBitmapImageRep {
        let (rep, g) = newSheet(Int(CW * 2), Int(CH * 2))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        drawTopDown(g, origin: .zero, scale: 2, height: CH, flipped: flipped) {
            // a host that is not flipped: flip into top-down space, as the views do
            if let host = NSGraphicsContext.current, !host.isFlipped {
                let cg = host.cgContext
                cg.translateBy(x: 0, y: CH); cg.scaleBy(x: 1, y: -1)
                NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
            }
            drawChart()
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }
    let a = render(false), b = render(true)
    var t = 0.0; let n = a.bytesPerRow * a.pixelsHigh
    for k in 0..<n { t += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
    worst = t / Double(n)
    try! b.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
}
print("\ntimeline still")
check("bottom-up and top-down hosts draw the same pixels", worst == 0, String(format: "(mean diff %.4f)", worst))
let missing = [RhythmEvent.onFire, .cooled, .backspaceBurst, .longMessageSent, .pause].filter { sess.times($0).isEmpty }
check("the session hits every moment", missing.isEmpty, missing.isEmpty ? "" : "(missing \(missing))")

print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote \(outPath)")
exit(failures == 0 ? 0 : 1)
