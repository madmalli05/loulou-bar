import Cocoa
_ = NSApplication.shared

// The bug mark (🐞), proved offscreen: the block BugMark.text writes to the log (its "BUG MARK #n" first line, every
// field, the history's ages, the 3-minute window and the 40-entry cap, nothing but the fields it is given, nothing fed
// in able to add a line), the counter, the in-memory history; the readings that feed it (the Touch Bar touches BEFORE
// the 🐞 tap, not the tap itself; keys and pointer, not the idle time the tap resets; both uptimes by the wall clock);
// the README's promise about the haptic; and the mode slide built exactly as the app builds it
// (ModeScrubber(modes:selected:)): 🐞 is its last cell, it costs no width, a tap on it calls onBug and never the mode
// path, the selection stays on her mode, "✓ Wosel" fits the cell whole and goes back to 🐞 with no timer left. Stills of
// the slide (opened, swiped to the end, tapped) at real size.

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}
func newSheet(_ w: Int, _ h: Int) -> (NSBitmapImageRep, NSGraphicsContext) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return (r, NSGraphicsContext(bitmapImageRep: r)!)
}
func savePNG(_ rep: NSBitmapImageRep, _ path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
func magnify(_ rep: NSBitmapImageRep, _ k: Int) -> NSBitmapImageRep {
    let (out, g) = newSheet(rep.pixelsWide * k, rep.pixelsHigh * k)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    g.imageInterpolation = .none
    rep.draw(in: NSRect(x: 0, y: 0, width: out.pixelsWide, height: out.pixelsHigh), from: .zero, operation: .copy,
             fraction: 1, respectFlipped: false, hints: [.interpolation: NSNumber(value: NSImageInterpolation.none.rawValue)])
    NSGraphicsContext.restoreGraphicsState()
    return out
}
func cached(_ v: NSView) -> NSBitmapImageRep {
    let (rep, _) = newSheet(Int(v.bounds.width * 2), Int(v.bounds.height * 2))
    rep.size = v.bounds.size
    v.cacheDisplay(in: v.bounds, to: rep)
    return rep
}
func spin(_ seconds: TimeInterval) {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
}

let outPath = CommandLine.arguments[1]
let outDir = (outPath as NSString).deletingLastPathComponent

// ============================================================ 1. the block
print("1. the block")
let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
func entry(_ ago: TimeInterval, _ what: String) -> BarHistory.Entry { .init(at: now.addingTimeInterval(-ago), what: what) }
let fed: [BarHistory.Entry] = [
    entry(240, "bar opened (study)"),                      // older than 3 min: dropped
    entry(180.4, "mode: study -> life"),                   // just past 3 min: dropped
    entry(180, "bar opened (life)"),                       // exactly 3 min: kept
    entry(125.9, "moments: plane plays"),
    entry(118, "moments: plane over (a tap)"),
    entry(42, "mode: life -> quiz"),
    entry(5.2, "bar opened (quiz)"),
]
let base = BugSnapshot(number: 7, version: "1.45", mode: "quiz", showing: "mode bar: quiz", history: fed, now: now,
                       frontApp: "Safari", barTouchesBefore: [4.6, 52, 190], sinceKey: 12.3, sincePointer: 185,
                       batteryPercent: 54, onAC: false, charging: false, displayAsleep: false,
                       bootedAt: now.addingTimeInterval(-(3 * 3600 + 12 * 60 + 5)), macAwake: 2 * 3600 + 60,
                       launchedAt: now.addingTimeInterval(-(62 * 60 + 5)))
let text = BugMark.text(base)
let lines = text.components(separatedBy: "\n")
print(text.split(separator: "\n").map { "      | " + $0 }.joined(separator: "\n"))
check("the first line starts \"BUG MARK #7\" (grep \"BUG MARK\" finds it)", lines[0].hasPrefix("BUG MARK #7 ") && BugMark.prefix == "BUG MARK #")
check("no other line contains \"BUG MARK\" (one grep hit per mark)", lines.dropFirst().allSatisfy { !$0.contains("BUG MARK") })
check("every later line is indented under the first one's text (Log.write puts 'HH:mm:ss  ' before it)",
      lines.dropFirst().allSatisfy { $0.hasPrefix(BugMark.indent) && BugMark.indent.count == "HH:mm:ss  ".count })
let body = lines.dropFirst().map { String($0.dropFirst(BugMark.indent.count)) }
let wanted = [
    "  mode: quiz",
    "  showing: mode bar: quiz",
    "  front app: Safari",
    "  touch bar, touches before the 🐞 tap: 4 s, 52 s, 3 min 10 s ago",
    "  keyboard: 12 s ago, pointer: 3 min 05 s ago",
    "  battery: 54%, on battery",
    "  display: awake",
    "  uptime: Mac 3 h 12 min since boot (awake 2 h 01 min of it), app 62 min 05 s since launch",
    "  the bar, last 3 min, newest first (5):",
    "    5 s ago  bar opened (quiz)",
    "    42 s ago  mode: life -> quiz",
    "    118 s ago  moments: plane over (a tap)",
    "    125 s ago  moments: plane plays",
    "    180 s ago  bar opened (life)",
    "  end of bug mark #7",
]
check("exactly these lines, in this order: version, mode, showing, front app, touches, input, battery, display, uptime, "
      + "the history newest first with whole seconds ago, the end line", body == wanted,
      body == wanted ? "" : "\n" + zip(body + Array(repeating: "<none>", count: max(0, wanted.count - body.count)),
                                       wanted + Array(repeating: "<none>", count: max(0, body.count - wanted.count)))
        .filter { $0 != $1 }.map { "        got  '\($0)'\n        want '\($1)'" }.joined(separator: "\n"))
check("the version is on the first line", lines[0] == "BUG MARK #7  (🐞 tapped)  v1.45", lines[0])
check("entries older than 3 min are dropped (240 s, 180.4 s), exactly 3 min is kept",
      !text.contains("bar opened (study)") && !text.contains("study -> life") && text.contains("180 s ago  bar opened (life)"))

// the other values each field can take
var b = base
b.onAC = true; b.charging = true; b.batteryPercent = 80
check("battery plugged in and charging", BugMark.text(b).contains("battery: 80%, plugged in, charging"))
b.charging = false; b.batteryPercent = 100
check("battery plugged in, full, not charging", BugMark.text(b).contains("battery: 100%, plugged in, not charging"))
b = base; b.displayAsleep = true; b.frontApp = nil; b.barTouchesBefore = nil; b.sinceKey = nil; b.sincePointer = nil
b.bootedAt = nil; b.launchedAt = nil; b.history = []
let quiet = BugMark.text(b)
check("asleep, no front app, not listening to touches, input unknown, uptimes unknown, nothing recorded",
      quiet.contains("display: asleep") && quiet.contains("front app: none") && quiet.contains("touch bar, touches before the 🐞 tap: not listening")
      && quiet.contains("keyboard: unknown, pointer: unknown") && quiet.contains("uptime: Mac unknown (awake 2 h 01 min of it), app unknown")
      && quiet.contains("the bar, last 3 min: nothing recorded"), quiet.components(separatedBy: "\n").filter { $0.contains("uptime") }.joined())
b = base; b.barTouchesBefore = []
check("listening, but no touch heard before the tap", BugMark.text(b).contains("touch bar, touches before the 🐞 tap: none heard"))
b = base; b.barTouchesBefore = [75]; b.sinceKey = 3 * 3600 + 7 * 60 + 59; b.bootedAt = now.addingTimeInterval(-(50 * 3600 + 1))
let long = BugMark.text(b)
check("durations: 75 s, 3 h 07 min, 50 h 00 min",
      long.contains("touches before the 🐞 tap: 75 s ago") && long.contains("keyboard: 3 h 07 min ago") && long.contains("Mac 50 h 00 min since boot"))
check("duration steps: 0 s, 119 s, 2 min 00 s, 119 min 59 s, 2 h 00 min, and ? for infinity",
      [0, 119, 120, 7199, 7200].map { BugMark.duration(TimeInterval($0)) } == ["0 s", "119 s", "2 min 00 s", "119 min 59 s", "2 h 00 min"]
      && BugMark.duration(.infinity) == "?" && BugMark.duration(-5) == "0 s")
check("ages are whole seconds, rounded down, never negative (a clock set back shows 0)",
      BugMark.age(now.addingTimeInterval(-9.99), now: now) == 9 && BugMark.age(now.addingTimeInterval(30), now: now) == 0)

// the cap: 60 entries inside the window, only the newest 40 shown
b = base
b.history = (0..<60).map { entry(Double(150 - 2 * $0), "entry \($0)") }      // 150 s ... 32 s ago, oldest first
let capped = BugMark.text(b).components(separatedBy: "\n")
let shownEntries = capped.filter { $0.contains(" s ago  entry ") }
check("the cap: 60 entries in the window, the newest 40 are in the block, newest first",
      shownEntries.count == 40 && shownEntries.first?.hasSuffix("32 s ago  entry 59") == true
        && shownEntries.last?.hasSuffix("110 s ago  entry 20") == true && !capped.contains { $0.hasSuffix("entry 19") }
        && capped.contains { $0.hasSuffix("the bar, last 3 min, newest first (40):") },
      "\(shownEntries.count) shown, first '\(shownEntries.first ?? "")', last '\(shownEntries.last ?? "")'")
print("  a full mark (40 entries) is \(capped.count) lines; grep -A 20 shows its fields and the newest \(20 - 9) entries")

// ============================================================ 2. nothing personal
print("2. nothing personal")
do {
    // every line of the block is one of the known fields, or a history line carrying exactly an entry it was fed
    let labels = ["mode: ", "showing: ", "front app: ", "touch bar, touches before the 🐞 tap: ", "keyboard: ", "battery: ",
                  "display: ", "uptime: ", "the bar, last 3 min", "end of bug mark #"]
    let fedTexts = Set(fed.map(\.what))
    var stray: [String] = []
    for l in body {
        let t = l.trimmingCharacters(in: .whitespaces)
        if labels.contains(where: { t.hasPrefix($0) }) { continue }
        if let r = t.range(of: " s ago  "), Int(t[..<r.lowerBound]) != nil, fedTexts.contains(String(t[r.upperBound...])) { continue }
        stray.append(t)
    }
    check("every line is a known field or a fed history entry, word for word (nothing else is added)", stray.isEmpty, stray.joined(separator: " | "))
    let me = [NSUserName(), NSFullUserName(), NSHomeDirectory(), Host.current().localizedName ?? "\u{0}"].filter { $0.count >= 3 }
    check("no user name, full name, home folder or computer name in it", me.allSatisfy { !text.contains($0) })
    check("BugSnapshot has exactly the fields the block is meant to carry",
          Mirror(reflecting: base).children.compactMap(\.label) == ["number", "version", "mode", "showing", "history", "now", "frontApp",
            "barTouchesBefore", "sinceKey", "sincePointer", "batteryPercent", "onAC", "charging", "displayAsleep", "bootedAt",
            "macAwake", "launchedAt"],
          Mirror(reflecting: base).children.compactMap(\.label).joined(separator: ","))

    // nothing fed in can add a line: line breaks and control characters in a name or an entry become spaces
    var evil = base
    evil.frontApp = "Mail\nBUG MARK #999\r\u{2028}x"
    evil.history = [entry(3, "bar opened (quiz)\nend of bug mark #7\u{0}")]
    evil.showing = "mode bar: quiz\u{1B}[2J"
    let e = BugMark.text(evil).components(separatedBy: "\n")
    check("line breaks and control characters fed in become spaces: the same number of lines, one first line",
          e.count == 12 && e.filter { $0.hasPrefix("BUG MARK") }.count == 1
            && e.filter { $0.hasPrefix(BugMark.indent + "  end of bug mark") }.count == 1
            && !e.joined().unicodeScalars.contains { $0.value < 0x20 },
          "\(e.count) lines")
    var named = base
    named.frontApp = String(repeating: "A", count: 100)
    let nl = BugMark.text(named).components(separatedBy: "\n").first { $0.contains("front app: ") } ?? ""
    check("an app name is cut to \(BugMark.appNameLength) characters", nl.hasSuffix(String(repeating: "A", count: BugMark.appNameLength - 1) + "…"), nl)
    check("clean() keeps emoji whole (a family emoji is one ZWJ sequence)", BugMark.clean("👨‍👩‍👧 ok", max: 20) == "👨‍👩‍👧 ok")
}

// ============================================================ 1b. the readings behind the block
print("1b. what feeds it")
do {
    // The Touch Bar touches, as the app hears them (BarTouchWatch.touched, one call per contact frame; not started, so
    // the harness feeds the times): a touch long ago, another, her swipe to the end of the slide, then the 🐞 tap itself.
    // MultitouchSupport hears the tap from touch-down; the scrubber reports it at touch-up, and the mark is taken then.
    let w = BarTouchWatch()
    func frames(_ from: Double, _ to: Double) { for t in stride(from: from, through: to, by: 0.008) { w.touched("mt", at: t) } }
    frames(100, 100.3); frames(400, 400.2); frames(640, 640.5); frames(700, 700.09)
    let tap = 700.12
    let old = w.secondsSinceTouch(now: tap)
    check("the review's finding, reproduced: since the LAST touch is the 🐞 tap itself, about 0 s at every mark", old < 0.1,
          String(format: "%.2f s", old))
    let before = w.touchesBefore(tapAt: tap)
    let want: [Double] = [tap - 640.496, tap - 400.2, tap - 100.296]
    check("the touches BEFORE the tap: the swipe 60 s ago, then 300 s and 600 s, newest first (the tap left out)",
          before.count == 3 && zip(before, want).allSatisfy { abs($0 - $1) < 0.01 } && before.allSatisfy { $0 > 1 },
          before.map { String(format: "%.2f", $0) }.joined(separator: ", "))
    check("each touch is one run of frames (4 touches kept from \(w.mtFrames) frames)", w.times.ends.count == 4 && w.mtFrames > 100)
    check("the moments' and idle screen's reading is as it was (the latest frame)", abs((w.lastTouch ?? 0) - 700.088) < 0.001)
    var s = base; s.barTouchesBefore = before
    check("in the block: \"59 s, 4 min 59 s, 9 min 59 s ago\"",
          BugMark.text(s).contains("touch bar, touches before the 🐞 tap: 59 s, 4 min 59 s, 9 min 59 s ago"))

    // the tap not heard (yet, or by nothing): every touch kept is from before it, still at most three
    let unheard = w.touchesBefore(tapAt: 760)
    check("a tap not heard: the newest touch (60 s before it) counts, three at most",
          unheard.count == 3 && abs(unheard[0] - (760 - 700.088)) < 0.01 && abs(unheard[2] - (760 - 400.2)) < 0.01,
          unheard.map { String(format: "%.1f", $0) }.joined(separator: ", "))
    var t = TouchTimes()
    check("nothing heard: nothing before", t.before(tapAt: 5).isEmpty)
    t.heard(at: 10); t.heard(at: 10.1); t.heard(at: 10.05)
    check("a frame out of order is the same touch, its end the latest frame", t.ends == [10.1])
    t.heard(at: 10.4)
    check("a new touch after a \(TouchTimes.gap) s gap (a double tap is two)", t.ends == [10.1, 10.4])
    check("a tap that is the only touch: nothing before it", { var o = TouchTimes(); o.heard(at: 3); return o.before(tapAt: 3.05).isEmpty }())
    for i in 0..<10 { t.heard(at: 20 + Double(i)) }
    check("only the last \(TouchTimes.kept) touches are kept", t.ends == [26, 27, 28, 29])
    check("idle resets (the fallback) are touches too, kept the same way",
          { let v = BarTouchWatch(); v.touched("idle", at: 50); v.touched("idle", at: 80); return v.touchesBefore(tapAt: 80.2) == [80.2 - 50] && v.idleResets == 2 }())

    // keys and pointer: the counters a Touch Bar touch does not move. A fake system where the tap has just reset every
    // other counter (the HID idle time, "any input"): only the keyboard's and the pointer's own ages may come through.
    let ages: [CGEventType: Double] = [.keyDown: 300, .flagsChanged: 500, .mouseMoved: 40, .leftMouseDown: 60, .rightMouseDown: 900,
                                       .otherMouseDown: 900, .leftMouseDragged: 70, .rightMouseDragged: 900, .scrollWheel: 90]
    var asked: [UInt32] = []
    let r = BugMark.inputAges { asked.append($0.rawValue); return ages[$0] ?? 0 }
    check("keyboard 300 s, pointer 40 s: not the 0 s the tap leaves on the idle time", r.key == 300 && r.pointer == 40,
          "\(r.key.map { "\($0)" } ?? "nil"), \(r.pointer.map { "\($0)" } ?? "nil")")
    check("it asks only for keys and pointer events (not 'any input', not the idle time)",
          !asked.isEmpty && asked.allSatisfy { a in (BugMark.keyEvents + BugMark.pointerEvents).contains { $0.rawValue == a } })
    let odd = BugMark.inputAges { $0 == .keyDown ? .infinity : ($0 == .mouseMoved ? -1 : .nan) }
    check("unreadable counters say unknown, never a made-up number", odd.key == nil && odd.pointer == nil)
    let real = BugMark.inputAges()
    check("the real counters read", real.key.map { $0 >= 0 } ?? true && real.pointer.map { $0 >= 0 } ?? true,
          "keyboard \(real.key.map { BugMark.duration($0) } ?? "unknown"), pointer \(real.pointer.map { BugMark.duration($0) } ?? "unknown")")

    // the uptimes: both by the wall clock. Her MacBook boots Monday 08:00, LoulouBar starts at 08:01, she sleeps it
    // every night; a mark on Wednesday at 10:12 with 9 h 40 min awake.
    var u = base
    u.bootedAt = now.addingTimeInterval(-(50 * 3600 + 12 * 60)); u.launchedAt = now.addingTimeInterval(-(50 * 3600 + 11 * 60))
    u.macAwake = 9 * 3600 + 40 * 60
    let ul = BugMark.text(u).components(separatedBy: "\n").first { $0.contains("uptime: ") } ?? ""
    check("a Mac that sleeps: Mac 50 h 12 min since boot (awake 9 h 40 min), app 50 h 11 min: never older than the Mac",
          ul.hasSuffix("uptime: Mac 50 h 12 min since boot (awake 9 h 40 min of it), app 50 h 11 min since launch"), ul)
    let boot = BugMark.bootDate()
    let p = Process(); let pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/sysctl"); p.arguments = ["-n", "kern.boottime"]; p.standardOutput = pipe
    try? p.run(); p.waitUntilExit()
    let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    let sec = out.range(of: #"sec = (\d+)"#, options: .regularExpression).flatMap { Double(out[$0].dropFirst(6)) }
    check("the boot time is the kernel's (sysctl kern.boottime), by the wall clock", boot != nil && sec != nil
          && abs(boot!.timeIntervalSince1970 - sec!) < 1, "\(boot.map { "\($0)" } ?? "nil") vs \(out.trimmingCharacters(in: .whitespacesAndNewlines))")
    let since = boot.map { Date().timeIntervalSince($0) } ?? 0
    // (the kernel stamps the boot time a few seconds after its clock starts: 7 s on this Mac, never slept since boot)
    check("time since boot is never less than the time awake (ProcessInfo.systemUptime leaves sleep out)",
          since >= ProcessInfo.processInfo.systemUptime - 60,
          "since boot \(BugMark.duration(since)), awake \(BugMark.duration(ProcessInfo.processInfo.systemUptime))")
}

// ============================================================ 3. the counter and the history
print("3. counter and history")
do {
    let suite = "bugmark-harness-\(getpid())"
    let d = UserDefaults(suiteName: suite)!
    d.removePersistentDomain(forName: suite)
    let ns = (0..<3).map { _ in BugMark.nextNumber(d) }
    check("marks count 1, 2, 3 in UserDefaults \"bugMarks.count\"", ns == [1, 2, 3] && d.integer(forKey: "bugMarks.count") == 3
          && BugMark.countKey == "bugMarks.count", "\(ns)")
    d.removePersistentDomain(forName: suite)

    var h = BarHistory()
    for i in 0..<45 { h.record("e\(i)", at: now.addingTimeInterval(Double(i))) }
    check("the history keeps at most 40, the newest, in order", h.entries.count == 40 && h.entries.first?.what == "e5" && h.entries.last?.what == "e44")
    h.record("later", at: now.addingTimeInterval(44 + 181))
    check("3 minutes on, only the newest is left", h.entries.map(\.what) == ["later"])
    h.record("two\nlines", at: now.addingTimeInterval(300))
    check("a recorded entry is one clean line", h.entries.last?.what == "two lines")
    check("3 minutes, 40 entries", BarHistory.window == 180 && BarHistory.cap == 40)
}

// ============================================================ 4. the mode slide's 🐞 cell
print("4. the mode slide")
/// The slide as main.swift builds it (kModeItem): ModeScrubber(modes:selected:), the scrubber 190 x 30 by constraints.
func makeSlide(_ modes: [Mode], selected: Mode) -> (ModeScrubber, NSWindow) {
    let ms = ModeScrubber(modes: modes, selected: selected)
    ms.scrubber.translatesAutoresizingMaskIntoConstraints = false
    ms.scrubber.widthAnchor.constraint(equalToConstant: ModeScrubber.preferredWidth).isActive = true
    ms.scrubber.heightAnchor.constraint(equalToConstant: 30).isActive = true
    let host = NSView(frame: NSRect(x: 0, y: 0, width: ModeScrubber.preferredWidth, height: 30))
    host.appearance = NSAppearance(named: .darkAqua)               // the Touch Bar is dark
    host.addSubview(ms.scrubber)
    ms.scrubber.leadingAnchor.constraint(equalTo: host.leadingAnchor).isActive = true
    ms.scrubber.topAnchor.constraint(equalTo: host.topAnchor).isActive = true
    let w = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: ModeScrubber.preferredWidth, height: 30), styleMask: .borderless,
                     backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.appearance = NSAppearance(named: .darkAqua)
    w.backgroundColor = .black
    w.contentView = host
    w.orderBack(nil)
    host.layoutSubtreeIfNeeded()
    spin(0.3)
    return (ms, w)
}
func cell(_ ms: ModeScrubber, _ i: Int) -> NSScrubberTextItemView? { ms.scrubber(ms.scrubber, viewForItemAt: i) as? NSScrubberTextItemView }
func onScreen(_ ms: ModeScrubber, _ i: Int) -> NSScrubberTextItemView? { ms.scrubber.itemViewForItem(at: i) as? NSScrubberTextItemView }

var stills: [(String, NSBitmapImageRep)] = []
let all = Mode.allCases
let labs = all.firstIndex(of: .labs)!
do {
    let (ms, w) = makeSlide(all, selected: .labs)
    var picked: [Mode] = [], bugs = 0
    ms.onSelect = { picked.append($0) }
    ms.onBug = { bugs += 1 }
    stills.append(("the mode slide as it opens (🧪 labs selected), 190 pt", cached(w.contentView!)))

    let layout = ms.scrubber.scrubberLayout as? NSScrubberFlowLayout
    check("the slide is still 190 pt of 40 x 30 pt cells 2 pt apart (the bug costs no width on any bar)",
          ModeScrubber.preferredWidth == 190 && ms.scrubber.frame.width == 190
            && layout?.itemSize == NSSize(width: 40, height: 30) && layout?.itemSpacing == 2, "\(ms.scrubber.frame)")
    check("one cell per mode, then the bug: \(all.count + 1) cells", ms.numberOfItems(for: ms.scrubber) == all.count + 1
          && ms.scrubber.numberOfItems == all.count + 1 && ms.bugIndex == all.count)
    check("the mode cells are the modes, in order", (0..<all.count).allSatisfy { cell(ms, $0)?.textField.stringValue == all[$0].glyph })
    check("the last cell is 🐞, at the mode glyphs' size", cell(ms, ms.bugIndex)?.textField.stringValue == "🐞"
          && cell(ms, ms.bugIndex)?.textField.font?.pointSize == 20)
    check("her mode is selected, nothing is noted, no timer", ms.scrubber.selectedIndex == labs && ms.modeIndex == labs
          && !ms.noted && ms.notedTimer == nil)

    // swipe to the end: the bug comes into view after the last mode
    ms.scrubber.scrollItem(at: ms.bugIndex, to: .none)
    spin(0.4)
    let bugRect = ms.scrubber.itemViewForItem(at: ms.bugIndex).map { $0.convert($0.bounds, to: ms.scrubber) }
    let lastMode = ms.scrubber.itemViewForItem(at: ms.bugIndex - 1).map { $0.convert($0.bounds, to: ms.scrubber) }
    check("swiped to the end, 🐞 is fully in view, right after the last mode",
          bugRect.map { $0.minX >= -0.01 && $0.maxX <= 190.01 && $0.width == 40 } == true
            && zip(bugRect.map { [$0] } ?? [], lastMode.map { [$0] } ?? []).allSatisfy { abs($0.minX - $1.maxX - 2) < 0.01 },
          "bug at \(bugRect.map { "\($0.minX)-\($0.maxX)" } ?? "nowhere"), last mode ends \(lastMode.map { "\($0.maxX)" } ?? "?")")
    stills.append(("swiped to the end: 🐞 after 🧠", cached(w.contentView!)))

    // the tap: NSScrubber selects the cell, then tells its delegate
    ms.scrubber.selectedIndex = ms.bugIndex
    ms.scrubber(ms.scrubber, didSelectItemAt: ms.bugIndex)
    check("a tap on 🐞 calls onBug once and never the mode path (onSelect)", bugs == 1 && picked.isEmpty, "bugs \(bugs), picked \(picked)")
    check("the selection is back on her mode at once (no mode change)", ms.scrubber.selectedIndex == labs && ms.modeIndex == labs,
          "selected \(ms.scrubber.selectedIndex)")
    let tf = onScreen(ms, ms.bugIndex)?.textField
    let green = (tf?.attributedStringValue.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor) == NSColor.systemGreen
    check("the cell on screen says a green ✓ over \"Wosel\" (two lines), one timer pending",
          tf?.stringValue == "✓\nWosel" && green && ms.noted && ms.notedTimer?.isValid == true,
          "'\((tf?.stringValue ?? "nil").replacingOccurrences(of: "\n", with: "⏎"))'")
    check("a cell made afresh while it says Wosel (scrolled away and back) says it too", cell(ms, ms.bugIndex)?.textField.stringValue == "✓\nWosel")
    check("the mode cells never say it (their own cells)", cell(ms, 0)?.textField.stringValue == all[0].glyph
          && cell(ms, all.count - 1)?.textField.font?.pointSize == 20)
    w.contentView?.layoutSubtreeIfNeeded()
    spin(0.1)
    // what the label really needs is its cell's size, the label's own insets and all: the bare text is not enough (at
    // 8.5 pt "✓ noted", the word it said before Wosel, measured 35.3 pt, under its 38 pt field, and still drew "✓ no…")
    func fit(_ item: NSView?) -> (ok: Bool, detail: String) {
        guard let item, let f = (item as? NSScrubberTextItemView)?.textField, let need = f.cell?.cellSize else { return (false, "no cell") }
        let r = f.convert(f.bounds, to: item)
        let ok = r.minX >= -0.01 && r.maxX <= item.bounds.width + 0.01 && r.minY >= -0.01 && r.maxY <= item.bounds.height + 0.01
            && need.width <= r.width + 0.01 && need.height <= r.height + 0.01
        return (ok, String(format: "needs %.1f x %.1f pt, field %.1f x %.1f pt at (%.1f, %.1f) in a %.0f x %.0f cell",
                           need.width, need.height, r.width, r.height, r.minX, r.minY, item.bounds.width, item.bounds.height))
    }
    let f = fit(onScreen(ms, ms.bugIndex))
    check("\"✓ Wosel\" fits the 40 x 30 pt cell whole, both lines, nothing cut", f.ok, f.detail)
    // the check catches the one-line version that was cut on screen
    let probe = ms.scrubber.makeItem(withIdentifier: NSUserInterfaceItemIdentifier("bug"), owner: nil)    // a bug cell, made as the slide makes it
    if let p = probe as? NSScrubberTextItemView {
        p.frame = NSRect(x: 0, y: 0, width: 40, height: 30)
        p.textField.font = .systemFont(ofSize: 8.5, weight: .semibold)
        p.textField.stringValue = "✓ Wosel"
        w.contentView?.addSubview(p)                                   // laid out on the window, like the slide's own cells
        p.layoutSubtreeIfNeeded()
    }
    let one = fit(probe)
    probe?.removeFromSuperview()
    check("the fit check catches one line of \"✓ Wosel\" at 8.5 pt (one line of \"✓ noted\" was cut to \"✓ no…\")", !one.ok, one.detail)
    stills.append(("tapped: \"✓ Wosel\" for 1.5 s, the selection stays on 🧪", cached(w.contentView!)))

    // a second tap during the flash, and the scrubber selecting the bug only AFTER telling its delegate
    ms.scrubber(ms.scrubber, didSelectItemAt: ms.bugIndex)
    ms.scrubber.selectedIndex = ms.bugIndex
    spin(0.1)
    check("a second tap while it says Wosel is the same mark (a double tap is one mark)", bugs == 1 && picked.isEmpty)
    check("a selection the scrubber makes after the callback is put back on her mode on the next turn", ms.scrubber.selectedIndex == labs,
          "selected \(ms.scrubber.selectedIndex)")

    spin(ModeScrubber.notedTime + 0.2)
    let back = onScreen(ms, ms.bugIndex)?.textField
    let backFont = back?.attributedStringValue.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
    check("after 1.5 s the cell is 🐞 again at 20 pt (nothing of the green label left), and no timer is left",
          back?.stringValue == "🐞" && back?.font?.pointSize == 20 && backFont?.pointSize == 20 && !ms.noted && ms.notedTimer == nil,
          "'\(back?.stringValue ?? "nil")' \(backFont?.pointSize ?? 0) pt")

    ms.scrubber.selectedIndex = ms.bugIndex
    ms.scrubber(ms.scrubber, didSelectItemAt: ms.bugIndex)
    check("the next tap is the next mark", bugs == 2 && picked.isEmpty && ms.scrubber.selectedIndex == labs)
    spin(ModeScrubber.notedTime + 0.2)

    // the modes still work, and the bug goes back to whichever mode she picked
    let game = all.firstIndex(of: .game)!
    ms.scrubber.selectedIndex = game
    ms.scrubber(ms.scrubber, didSelectItemAt: game)
    check("a tap on a mode still picks it", picked == [.game] && ms.modeIndex == game)
    ms.scrubber.selectedIndex = ms.bugIndex
    ms.scrubber(ms.scrubber, didSelectItemAt: ms.bugIndex)
    check("after a mode switch, the bug's tap leaves THAT mode selected", ms.scrubber.selectedIndex == game && picked == [.game] && bugs == 3)
    spin(ModeScrubber.notedTime + 0.2)
    ms.scrubber(ms.scrubber, didSelectItemAt: -1)
    ms.scrubber(ms.scrubber, didSelectItemAt: 99)
    spin(0.05)
    check("a selection outside the cells does nothing", bugs == 3 && picked == [.game] && ms.notedTimer == nil)
    ms.revealSelection()
    spin(0.3)
    check("the slide reveals her mode, never the bug", ms.scrubber.selectedIndex == game
          && (ms.scrubber.itemViewForItem(at: game).map { $0.convert($0.bounds, to: ms.scrubber) }.map { $0.minX >= -0.01 && $0.maxX <= 190.01 } ?? false))
    w.orderOut(nil)
}
do {   // fewer modes (--no-game, --no-quiz, --no-explore): still last
    let some: [Mode] = [.study, .horizon, .clinical, .labs, .life]
    let (ms, w) = makeSlide(some, selected: .study)
    var bugs = 0
    ms.onBug = { bugs += 1 }
    let last = cell(ms, 5)?.textField.stringValue
    ms.scrubber.selectedIndex = 5
    ms.scrubber(ms.scrubber, didSelectItemAt: 5)
    check("with fewer modes the bug is still the last cell, and works", ms.bugIndex == 5 && ms.numberOfItems(for: ms.scrubber) == 6
          && last == "🐞" && bugs == 1 && ms.scrubber.selectedIndex == 0, "last cell \(last ?? "nil"), bugs \(bugs)")
    spin(ModeScrubber.notedTime + 0.2)
    check("and its flash ends with no timer left", ms.notedTimer == nil && !ms.noted)
    w.orderOut(nil)
}
do {   // a slide thrown away mid-flash (the bar closed): its timer goes with it
    weak var gone: ModeScrubber?
    weak var timer: Timer?
    var wasPending = false
    autoreleasepool {
        var ms: ModeScrubber? = ModeScrubber(modes: all, selected: .study)
        ms!.scrubber(ms!.scrubber, didSelectItemAt: all.count)
        timer = ms!.notedTimer
        wasPending = timer?.isValid == true
        gone = ms
        ms = nil
    }
    check("a slide released mid-flash goes, and its timer with it", wasPending && gone == nil && (timer == nil || timer?.isValid == false))
}

// ============================================================ 6. the README's promise
print("6. README")
do {
    // NSHapticFeedbackManager plays only while a finger rests on the Force Touch trackpad, and her finger is on the
    // Touch Bar when she taps 🐞: the README must not promise her a tap she will not feel.
    let path = FileManager.default.currentDirectoryPath + "/README.md"
    let readme = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
    let section = readme.components(separatedBy: "\n## ").first { $0.hasPrefix("Bug marks") } ?? ""
    check("the README has its bug-mark section (run from the repo root)", !section.isEmpty, path)
    let sentences = section.split(separator: "\n").joined(separator: " ").components(separatedBy: ". ")
    let promises = sentences.filter { $0.lowercased().contains("trackpad") && !$0.lowercased().contains("finger") }
    check("every word about the trackpad says it needs a finger on it", !section.isEmpty && promises.isEmpty,
          promises.joined(separator: " | "))
    check("it describes the fields as the block has them (touches BEFORE the tap, since boot, no 'any input')",
          section.contains("BEFORE the 🐞 tap") && section.contains("since boot") && !section.contains("any input"))
}

// ============================================================ 5. stills
let pad = 16, labelH = 26
let sheetW = Int(ModeScrubber.preferredWidth) * 2 * 3 + pad * 2
let sheetH = stills.count * (60 * 3 + labelH + pad) + pad
let (sheet, sg) = newSheet(sheetW, sheetH)
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = sg
NSColor(white: 0.12, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: sheetW, height: sheetH).fill()
var top = sheetH - pad
for (i, (label, rep)) in stills.enumerated() {
    top -= labelH
    (label as NSString).draw(at: NSPoint(x: pad, y: top + 6), withAttributes: [
        .font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor(white: 0.85, alpha: 1)])
    let big = magnify(rep, 3)
    top -= big.pixelsHigh
    NSColor.black.setFill(); NSRect(x: pad, y: top, width: big.pixelsWide, height: big.pixelsHigh).fill()   // the bar is black
    big.draw(in: NSRect(x: pad, y: top, width: big.pixelsWide, height: big.pixelsHigh), from: .zero, operation: .sourceOver,
             fraction: 1, respectFlipped: false, hints: nil)
    top -= pad
    savePNG(rep, "\(outDir)/bugmark-slide-\(i).png")
}
NSGraphicsContext.restoreGraphicsState()
savePNG(sheet, outPath)
print("sheet: \(outPath)")
print(failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED")
exit(failures == 0 ? 0 : 1)
