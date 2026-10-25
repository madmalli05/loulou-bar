import Cocoa
_ = NSApplication.shared

// The 🌍 bar's fit (GlobeBar.swift), proved offscreen: the greeting by the hour; the widths against her measured room
// (346 pt between the mode slide and the close box); the decision (compact unless it already failed for this greeting
// in this room); the check's one log line for every outcome; and a run of bars through the same decide / check / fall
// back steps main.swift takes, proving a failure falls back to the classic bar ONCE and never loops, while another
// room or another greeting tries compact again. main.swift reads the real bar; everything it decides is here.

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

// ============================================================ 4. a run of bars: decide, check, fall back once
print("4. a run of bars")
/// main.swift's steps: items(for: .life) decides (UserDefaults + this run's set); 0.6 s later checkGlobe reads the bar,
/// logs, and on a compact failure remembers it and rebuilds (openBar -> items(for: .life) again) unless it already fell
/// back for that key in this run. `fitsCompact(greeting, room)` stands in for the real bar.
final class Sim {
    var defaults: [String: Bool] = [:]
    var fellBack: Set<String> = []
    var log: [String] = []
    var builds: [GlobeLayout] = []
    let fitsCompact: (String, Int) -> Bool
    init(_ fits: @escaping (String, Int) -> Bool) { fitsCompact = fits }
    func open(_ greeting: String, room: Int) {
        let layout = GlobeBar.layout(greeting: greeting, room: room) { [self] k in fellBack.contains(k) || defaults[k] == true }
        builds.append(layout)
        let w = GlobeBar.widths(layout)
        let skyOn = layout == .classic ? false : fitsCompact(greeting, room)     // classic never fits her 346 pt with the sky
        let seen = [GlobeBar.Seen(name: "greeting", onBar: true, width: 160, asked: 160),
                    GlobeBar.Seen(name: "monitor", onBar: true, width: w.monitor, asked: w.monitor),
                    GlobeBar.Seen(name: "sky", onBar: skyOn, width: skyOn ? w.sky : 0, asked: w.sky)]
        let key = GlobeBar.failureKey(greeting: greeting, room: room)
        var v = GlobeBar.verdict(layout, items: seen, room: room, greeting: greeting, gaps: skyOn ? (0, 0) : nil)
        if v.fallBack && fellBack.contains(key) { v.fallBack = false }
        log.append(v.line)
        guard v.fallBack else { return }
        fellBack.insert(key); defaults[key] = true
        open(greeting, room: room)                                                // the one rebuild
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
