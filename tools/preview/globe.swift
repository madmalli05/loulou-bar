import Cocoa
_ = NSApplication.shared

// The 🌍 bar's fit (GlobeBar.swift), proved offscreen: the greeting by the hour; the widths against her measured room
// (346 pt between the mode slide and the close box); the decision (compact unless it already failed for this greeting
// in this room); the check's one log line for every outcome; the readings it never judges (mid-layout, an older bar's
// slide and close box, nothing made yet, no frames yet, the other layout's views, a bar the system put away): never
// remembered, never rebuilt, looked at once more; and a run of bars through the same decide / check / fall back steps
// main.swift takes, proving a failure falls back to the classic bar ONCE and never loops, while another room, another
// greeting or a forgotten key tries compact again. main.swift reads the real bar; everything it decides is here.

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}

// ============================================================ 1. the greeting
print("1. the greeting")
let lead: [String: CGFloat] = ["☀️  Sabaho Loulou": 157, "👋  Hey Loulou": 127, "🌙  Bonsoir, Loulou": 162, "✨  Still up, Loulou?": 165]
do {
    let slots = [(5, 12, "☀️  Sabaho Loulou"), (12, 18, "👋  Hey Loulou"), (18, 23, "🌙  Bonsoir, Loulou")]
    var ok = true
    for h in 0..<24 {
        let want = slots.first { h >= $0.0 && h < $0.1 }?.2 ?? "✨  Still up, Loulou?"
        if Greeting.text(hour: h) != want { ok = false; print("    \(h):00 says '\(Greeting.text(hour: h))', not '\(want)'") }
    }
    check("every hour: Sabaho 5-12, Hey 12-18, Bonsoir 18-23, Still up 23-5", ok)
    check("four greetings, morning first", Greeting.all == ["☀️  Sabaho Loulou", "👋  Hey Loulou", "🌙  Bonsoir, Loulou", "✨  Still up, Loulou?"])
    check("nothing left of the old English lines", !Greeting.all.contains { $0.contains("Good morning") || $0.contains("Good evening") })
}

// ============================================================ 2. the widths in her room
print("2. the widths in her 346 pt room")
let room = 346
let font = NSFont.systemFont(ofSize: 18, weight: .semibold)
/// The greeting as the bar builds it (main.swift's label(): an NSTextField label, 18 pt semibold).
func labelWidth(_ s: String) -> CGFloat {
    let f = NSTextField(labelWithString: s)
    f.font = font
    return f.fittingSize.width
}
do {
    let c = GlobeBar.widths(.compact), k = GlobeBar.widths(.classic)
    check("compact asks for a 100 pt monitor and a 72 pt sky", c.monitor == 100 && c.sky == 72 && c.monitor == PowerMonitorView.compactWidth
          && c.sky == SkyView.compactWidth)
    check("classic asks for what it always did: 132 and 100", k.monitor == 132 && k.sky == 100 && k.monitor == PowerMonitorView.preferredWidth
          && k.sky == SkyView.preferredWidth)
    for g in Greeting.all {
        let text = (g as NSString).size(withAttributes: [.font: font]).width
        let lw = labelWidth(g)
        check(String(format: "'%@': %.0f pt of text (Ahmad measured %.0f), the label %.0f pt", g, text, lead[g]!, lw), abs(text - lead[g]!) < 1.5 && lw - text < 6)
        let compact = lw + c.monitor + c.sky
        let classic = lw + k.monitor + k.sky
        print(String(format: "      compact %.0f + %.0f + %.0f = %.0f pt, %+.0f pt left in %d for the small space after the slide and any gaps the bar adds (classic %.0f pt + 3 small spaces)",
                     lw, c.monitor, c.sky, compact, CGFloat(room) - compact, room, classic))
    }
}

// ============================================================ 3. the decision and the log line
print("3. the decision and the check's log line")
do {
    let g = Greeting.text(hour: 9)
    let key = GlobeBar.failureKey(greeting: g, room: 346)
    check("the failure key holds the room and the greeting", key.contains("346") && key.contains(g), key)
    check("another room, another greeting, an unmeasured room: other keys",
          Set([key, GlobeBar.failureKey(greeting: g, room: 402), GlobeBar.failureKey(greeting: Greeting.text(hour: 13), room: 346),
               GlobeBar.failureKey(greeting: g, room: nil)]).count == 4)
    check("nothing remembered: compact (try our luck)", GlobeBar.layout(greeting: g, room: 346) { _ in false } == .compact)
    check("an unmeasured room: compact too", GlobeBar.layout(greeting: g, room: nil) { _ in false } == .compact)
    check("a failure remembered for this greeting in this room: classic", GlobeBar.layout(greeting: g, room: 346) { $0 == key } == .classic)
    check("the room measured as measureRoom trusts it (250...800 pt, whole points)",
          GlobeBar.room(stripMaxX: 200, closeMinX: 546.6) == 346 && GlobeBar.room(stripMaxX: 400, closeMinX: 210) == nil
          && GlobeBar.room(stripMaxX: 0, closeMinX: 900) == nil)

    typealias S = GlobeBar.Seen
    let fits = [S(name: "greeting", onBar: true, width: 161, asked: 161), S(name: "monitor", onBar: true, width: 100, asked: 100),
                S(name: "sky", onBar: true, width: 72, asked: 72)]
    let a = GlobeBar.verdict(.compact, items: fits, room: 346, greeting: g, gaps: (0, 0))
    check("compact, all on the bar: one line, no fallback", !a.fallBack && a.line == "globe bar: compact, all on the bar (greeting 161 pt, monitor 100 pt, sky 72 pt; gaps 0/0 pt; room 346 pt)", a.line)
    let noSky = [fits[0], fits[1], S(name: "sky", onBar: false, width: 0, asked: 72)]
    let b = GlobeBar.verdict(.compact, items: noSky, room: 346, greeting: g, gaps: nil)
    check("compact without the sky: falls back, and says so", b.fallBack
          && b.line == "globe bar: compact did not fit (room 346 pt, '☀️  Sabaho Loulou'): sky NOT on the bar; back to the classic layout", b.line)
    let squeezed = [fits[0], S(name: "monitor", onBar: true, width: 96, asked: 100), fits[2]]
    let c = GlobeBar.verdict(.compact, items: squeezed, room: 346, greeting: g, gaps: (0, 0))
    check("compact with a squeezed monitor: falls back", c.fallBack && c.line.contains("monitor 96 pt (asked for 100)"), c.line)
    let cut = [S(name: "greeting", onBar: true, width: 140, asked: 161), fits[1], fits[2]]
    check("a greeting cut short counts too", GlobeBar.verdict(.compact, items: cut, room: 346, greeting: g, gaps: nil).fallBack)
    let classicNoSky = [S(name: "greeting", onBar: true, width: 161, asked: 161), S(name: "monitor", onBar: true, width: 132, asked: 132),
                        S(name: "sky", onBar: false, width: 0, asked: 100)]
    let d = GlobeBar.verdict(.classic, items: classicNoSky, room: 346, greeting: g, gaps: nil)
    check("classic without the sky: reported, never a fallback", !d.fallBack && d.line == "globe bar: classic, sky NOT on the bar (room 346 pt)", d.line)
    let e = GlobeBar.verdict(.classic, items: [classicNoSky[0], classicNoSky[1], S(name: "sky", onBar: true, width: 100, asked: 100)],
                             room: nil, greeting: g, gaps: (8, 8))
    check("classic, all on the bar", !e.fallBack && e.line == "globe bar: classic, all on the bar (greeting 161 pt, monitor 132 pt, sky 100 pt; gaps 8/8 pt; room unmeasured)", e.line)
    let lines = [a.line, b.line, c.line, d.line, e.line]
    check("every line is one line and starts 'globe bar: '",
          lines.allSatisfy { $0.hasPrefix("globe bar: ") && !$0.contains("\n") })
}

// ============================================================ 3b. readings it does not judge
print("3b. readings the check never judges (nothing remembered, nothing rebuilt; one more look)")
do {
    typealias S = GlobeBar.Seen
    let g = Greeting.text(hour: 23)
    let good = [S(name: "greeting", onBar: true, width: 169, asked: 169), S(name: "monitor", onBar: true, width: 100, asked: 100),
                S(name: "sky", onBar: true, width: 72, asked: 72)]
    let noSky = [good[0], good[1], S(name: "sky", onBar: false, width: 0, asked: 72)]
    func run(_ items: [S], controls: String? = nil, raw: CGFloat? = 346, visible: Bool = true, again: Bool = false,
             mayRebuild: Bool = true, layout: GlobeLayout = .compact) -> GlobeBar.Step {
        GlobeBar.assess(layout, greeting: g, controls: controls, rawRoom: raw, visible: visible, items: items, gaps: nil,
                        again: again, mayRebuild: mayRebuild)
    }
    func acts(_ s: GlobeBar.Step) -> Bool { if case .verdict(_, let r, let b) = s { return r || b }; return false }
    func line(_ s: GlobeBar.Step) -> String {
        switch s { case .verdict(let l, _, _), .lookAgain(let l), .leave(let l): return l }
    }
    func looksAgain(_ s: GlobeBar.Step) -> Bool { if case .lookAgain = s { return true }; return false }
    func leaves(_ s: GlobeBar.Step) -> Bool { if case .leave = s { return true }; return false }

    // the reviewer's case: 23:30, the bar still mid-layout at the 0.6 s check (v1.41 measured -190 pt), views in their
    // windows with no frames yet. It used to read 'monitor 0 pt (asked for 100)' and save the failure for good.
    let midViews = [S(name: "greeting", onBar: true, width: 0, asked: 169), S(name: "monitor", onBar: true, width: 0, asked: 100),
                    S(name: "sky", onBar: true, width: 0, asked: 72)]
    let mid = run(midViews, raw: -190)
    check("mid-layout (-190 pt): not judged, looked at again, nothing saved", looksAgain(mid) && !acts(mid)
          && line(mid) == "globe bar: compact, not checked yet (mid-layout, room -190 pt); again in 2 s", line(mid))
    let mid2 = run(midViews, raw: -190, again: true)
    check("... still mid-layout at the second look: only the line, nothing saved, no third look", leaves(mid2) && !acts(mid2)
          && line(mid2) == "globe bar: compact, not checked (mid-layout, room -190 pt); left as it is", line(mid2))
    check("a room of 900 pt is mid-layout too", looksAgain(run(noSky, raw: 900)))
    let noFrames = run(midViews)
    check("a sane room but views with no frames yet: not judged (never 'monitor 0 pt (asked for 100)')",
          looksAgain(noFrames) && !acts(noFrames) && line(noFrames).contains("has no frame yet") && !line(noFrames).contains("asked for"), line(noFrames))
    let zeroLater = run([good[0], S(name: "monitor", onBar: true, width: 0, asked: 100), good[2]], again: true)
    check("... still 0 pt at the second look in a sane room: judged (that is what the bar gives it)",
          acts(zeroLater) && line(zeroLater).contains("monitor 0 pt (asked for 100)"), line(zeroLater))
    // views that look fine in a bar still mid-layout used to say 'all on the bar' just before the sky was dropped
    let early = run(good, raw: -190)
    check("all three looking fine mid-layout: not 'all on the bar' either (looked at again)", looksAgain(early)
          && !line(early).contains("all on the bar"), line(early))
    let older = run(noSky, controls: "its mode slide and close box are not made yet", raw: nil)
    check("an older bar's mode slide and close box: not judged", looksAgain(older) && !acts(older)
          && line(older) == "globe bar: compact, not checked yet (its mode slide and close box are not made yet, room unmeasured); again in 2 s", line(older))
    let offScreen = run(noSky, controls: "the bar is not on screen", raw: nil)
    check("the slide and close box with no window: not judged, looked at again", looksAgain(offScreen) && !acts(offScreen))
    check("... and at the second look only the line", leaves(run(noSky, controls: "the bar is not on screen", raw: nil, again: true)))
    let none = run([S(name: "greeting", made: false, onBar: false, width: 0, asked: 1), S(name: "monitor", made: false, onBar: false, width: 0, asked: 100),
                    S(name: "sky", made: false, onBar: false, width: 0, asked: 72)])
    check("none of the three made for this bar yet: not judged (never 'NOT on the bar')", looksAgain(none) && !acts(none)
          && !line(none).contains("NOT on the bar"), line(none))
    let skyNeverMade = run([good[0], good[1], S(name: "sky", made: false, onBar: false, width: 0, asked: 72)])
    check("the greeting and the monitor made, the sky never asked for: judged, it did not fit",
          acts(skyNeverMade) && line(skyNeverMade).contains("sky NOT on the bar"), line(skyNeverMade))
    // the views of the other layout (re-picking 🌍 on a bar whose decision changed): never judged against this one
    let stale = run([good[0], S(name: "monitor", onBar: true, width: 132, asked: 132), S(name: "sky", onBar: false, width: 0, asked: 100)])
    check("classic views judged as a compact bar: not judged, nothing saved", !acts(stale) && line(stale).contains("made for the other layout"), line(stale))
    let staleBack = run([good[0], good[1], good[2]], layout: .classic)
    check("compact views judged as a classic bar: not 'classic, all on the bar (monitor 100 pt, sky 72 pt)'",
          !line(staleBack).contains("all on the bar") && line(staleBack).contains("made for the other layout"), line(staleBack))
    // the system closed the bar (its X) before the check: isPresented is stale, isVisible is not
    let closed = run(noSky, visible: false)
    check("compact without the sky on a bar the system no longer shows: no save, no rebuild, looked at again",
          looksAgain(closed) && !acts(closed) && line(closed).contains("the bar is not on screen"), line(closed))
    let closed2 = run(noSky, visible: false, again: true)
    check("... still not shown at the second look: left as it is (never reopened)", leaves(closed2) && !acts(closed2))
    if case .verdict(let l, false, false) = run(good, visible: false) {
        check("all on the bar while not (yet) shown: only reported", l.contains("compact, all on the bar"), l)
    } else { check("all on the bar while not (yet) shown: only reported", false) }
    // a trusted reading: judged on the room read NOW (not the room an earlier bar measured)
    let now = run(noSky, raw: 350.6)
    if case .verdict(let l, true, true) = now {
        check("judged: remembered and rebuilt; the line has the room read now (350 pt)",
              l == "globe bar: compact did not fit (room 350 pt, '✨  Still up, Loulou?'): sky NOT on the bar; back to the classic layout", l)
    } else { check("judged: remembered and rebuilt", false, line(now)) }
    let second = run(noSky, mayRebuild: false)
    if case .verdict(let l, true, false) = second {
        check("on the classic rebuild itself: remembered, never rebuilt again", l.hasSuffix("; this bar is already the classic rebuild, left as it is"), l)
    } else { check("on the classic rebuild itself: remembered, never rebuilt again", false, line(second)) }
    if case .verdict(let l, false, false) = run([good[0], S(name: "monitor", onBar: true, width: 132, asked: 132),
                                                 S(name: "sky", onBar: false, width: 0, asked: 100)], layout: .classic) {
        check("classic without the sky: reported only", l == "globe bar: classic, sky NOT on the bar (room 346 pt)", l)
    } else { check("classic without the sky: reported only", false) }
    check("the second look waits past the ~2 s a new bar can take to report isVisible", GlobeBar.lookAgainDelay >= 2 && GlobeBar.checkDelay == 0.6)
}

// ============================================================ 4. a run of bars: decide, check, fall back once
print("4. a run of bars")
/// main.swift's steps: items(for: .life) decides (UserDefaults only); 0.6 s later checkGlobe reads the bar and
/// GlobeBar.assess judges it: on a compact failure the key is remembered and the bar rebuilt (openBar ->
/// items(for: .life) again), and that rebuilt bar is never rebuilt again. `fitsCompact(greeting, room)` stands in for
/// the real bar; `sticks` false is a defaults write that did not hold (it must still never loop).
final class Sim {
    var defaults: [String: Bool] = [:]
    var sticks = true
    var log: [String] = []
    var builds: [GlobeLayout] = []
    let fitsCompact: (String, Int) -> Bool
    init(_ fits: @escaping (String, Int) -> Bool) { fitsCompact = fits }
    func open(_ greeting: String, room: Int, rebuilt: Bool = false) {
        guard builds.count < 100 else { return }                                  // a loop would stop here (and fail)
        let layout = GlobeBar.layout(greeting: greeting, room: room) { [self] k in defaults[k] == true }
        builds.append(layout)
        let w = GlobeBar.widths(layout)
        let skyOn = layout == .classic ? false : fitsCompact(greeting, room)     // classic never fits her 346 pt with the sky
        let seen = [GlobeBar.Seen(name: "greeting", onBar: true, width: 160, asked: 160),
                    GlobeBar.Seen(name: "monitor", onBar: true, width: w.monitor, asked: w.monitor),
                    GlobeBar.Seen(name: "sky", onBar: skyOn, width: skyOn ? w.sky : 0, asked: w.sky)]
        let step = GlobeBar.assess(layout, greeting: greeting, controls: nil, rawRoom: CGFloat(room), visible: true, items: seen,
                                   gaps: skyOn ? (0, 0) : nil, again: false, mayRebuild: !rebuilt)
        guard case .verdict(let line, let remember, let rebuild) = step else { log.append("unexpected: not judged"); return }
        log.append(line)
        if remember && sticks { defaults[GlobeBar.failureKey(greeting: greeting, room: room)] = true }
        if rebuild { open(greeting, room: room, rebuilt: true) }                  // the one rebuild
    }
}
do {
    let morning = Greeting.text(hour: 9), night = Greeting.text(hour: 23)
    // Sabaho fits, Still up does not (her 346 pt room)
    let sim = Sim { g, r in g == morning && r == 346 }
    sim.open(morning, room: 346)
    check("Sabaho fits: compact, one build, one line", sim.builds == [.compact] && sim.log.count == 1 && sim.log[0].contains("compact, all on the bar"))
    sim.builds = []; sim.log = []
    sim.open(night, room: 346)
    check("Still up does not: compact, then classic ONCE, two lines", sim.builds == [.compact, .classic] && sim.log.count == 2
          && sim.log[0].contains("did not fit") && sim.log[1].hasPrefix("globe bar: classic"), sim.log.joined(separator: " | "))
    sim.builds = []; sim.log = []
    for _ in 0..<5 { sim.open(night, room: 346) }
    check("Still up again (5 openings): classic straight away every time, no flicker", sim.builds == Array(repeating: .classic, count: 5))
    sim.builds = []
    sim.open(morning, room: 346)
    check("the morning is not affected by the night's failure", sim.builds == [.compact])
    sim.builds = []
    sim.open(night, room: 402)
    check("another Control Strip (402 pt): compact is tried again", sim.builds.first == .compact)
    // nothing fits anywhere: still exactly one fallback per greeting and room, never a loop
    let never = Sim { _, _ in false }
    for g in Greeting.all { for r in [346, 347, 402] { for _ in 0..<3 { never.open(g, room: r) } } }
    let compactTries = never.builds.filter { $0 == .compact }.count
    check("nothing ever fits: one compact try per greeting and room, then classic for good", compactTries == 12 && never.builds.count == 12 + 36,
          "(\(compactTries) compact tries, \(never.builds.count) builds for 36 openings)")
    // a failure written by an earlier run (UserDefaults) is honoured at once
    let later = Sim { _, _ in true }
    later.defaults[GlobeBar.failureKey(greeting: morning, room: 346)] = true
    later.open(morning, room: 346)
    check("a failure remembered from an earlier launch: classic at once", later.builds == [.classic])
    // Ahmad forgets a key over SSH (README): the next opening tries compact again, no relaunch (nothing in memory holds it)
    let forget = Sim { _, _ in false }
    forget.open(night, room: 346)
    forget.defaults.removeValue(forKey: GlobeBar.failureKey(greeting: night, room: 346))
    forget.builds = []; forget.log = []
    forget.open(night, room: 346)
    check("a forgotten key: the next opening tries compact again in the same run, and falls back once",
          forget.builds == [.compact, .classic] && forget.log[0].hasSuffix("back to the classic layout"), forget.log.joined(separator: " | "))
    forget.builds = []
    forget.open(night, room: 346)
    check("... and is remembered again", forget.builds == [.classic])
    // a defaults write that does not hold: at most one rebuild per opening, still never a loop
    let leaky = Sim { _, _ in false }
    leaky.sticks = false
    for _ in 0..<3 { leaky.open(night, room: 346) }
    check("a remembered failure that does not hold: one rebuild per opening, never a loop",
          leaky.builds == Array(repeating: [GlobeLayout.compact, .compact], count: 3).flatMap { $0 }
          && leaky.log.filter { $0.hasSuffix("this bar is already the classic rebuild, left as it is") }.count == 3,
          leaky.log.joined(separator: " | "))
}

// ============================================================ 5. the views it builds
print("5. the views")
do {
    let p = PowerMonitorView(), s = SkyView()
    check("PowerMonitorView() and SkyView() are wired like every view on the bar (their setup ran in init(frame:))",
          tapViewWiringProblem(p) == nil && tapViewWiringProblem(s) == nil)
    let p2 = PowerMonitorView(frame: NSRect(x: 0, y: 0, width: 100, height: 30)), s2 = SkyView(frame: NSRect(x: 0, y: 0, width: 72, height: 30))
    check("... and so are the same views made with a frame", tapViewWiringProblem(p2) == nil && tapViewWiringProblem(s2) == nil)
    check("a monitor starts classic; compact is a choice made before it is on screen", !p.compact && p.geometry == .classic)
}

print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED"))
if failures > 0 { exit(1) }
