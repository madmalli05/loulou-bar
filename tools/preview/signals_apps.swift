import Cocoa
_ = NSApplication.shared

// The four app signals (src/BrowserWatch, CalendarWatch, BirthdayWatch, PlaceWatch), checked offline: the page
// classifier on lookalikes and tricky hosts, a whole calendar day on a simulated clock (heads-ups once each, no
// timer once the day is done), birthdays including 29 February, and the hospital geofence with its hysteresis on
// synthetic Wi-Fi fixes. Then a summary sheet, drawn through a bottom-up and a top-down host (compared).
//
//   bash tools/preview.sh signals_apps out.png
// LIVE (on her Mac, to see real values and trigger the permission prompts):
//   SIGNALS_LIVE=1 bash tools/preview.sh signals_apps out.png      (or argv[2] == "live"; argv[3] = seconds, default 40)
// A plain binary run from Terminal asks for permissions AS TERMINAL ("Terminal would like to access your
// calendar"); LoulouBar's own grants come from the app itself (see the integration notes for --signals-probe).

let outPath = CommandLine.arguments[1]
var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}

// ------------------------------------------------------------------------------------------------ live mode
let liveArgs = CommandLine.arguments.count > 2 && CommandLine.arguments[2] == "live"
if liveArgs || ProcessInfo.processInfo.environment["SIGNALS_LIVE"] == "1" {
    let secs = CommandLine.arguments.count > 3 ? Double(CommandLine.arguments[3]) ?? 40 : 40
    print("LIVE for \(Int(secs)) s. Bring Safari or Chrome to the front to read its page category.")
    let browser = BrowserWatch(), calendar = CalendarWatch(), birthdays = BirthdayWatch(), place = PlaceWatch()
    browser.onPage = { print("  page: \($0.rawValue)  distraction: \($0.isDistraction)") }
    calendar.onNext = { print("  next event: \($0.map { CalendarPlan.summary($0) } ?? "nothing left today")") }
    calendar.onSoon = { _ in print("  heads-up: an event starts within 15 min") }
    birthdays.onToday = { print("  birthdays today: \($0.count)") }
    place.onPlace = { print("  place: \($0 ?? "not at a hospital")") }
    browser.start(); calendar.start(); birthdays.start(); place.start()
    let end = Date().addingTimeInterval(secs)
    var lastFront = ""
    while Date() < end {
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?"
        if front != lastFront { lastFront = front; print("  front app: \(front)  page: \(browser.current.rawValue)") }
    }
    print("""
    after \(Int(secs)) s:
      front app      \(lastFront)   page \(browser.current.rawValue)
      calendar       \(calendar.plan.events.count) timed events today, \(calendar.eventsLeft) left
      birthdays      \(birthdays.today.count) today
      place          \(place.current ?? "not at a hospital")
    """)
    exit(0)
}

// ------------------------------------------------------------------------------------------------ 1. pages
print("page classifier:")
let pageCases: [(String, PageKind)] = [
    // study
    ("https://www.uptodate.com/contents/heart-failure-clinical-manifestations", .study),
    ("https://next.amboss.com/us/article/X50Mvf", .study),
    ("https://www.osmosis.org/learn/Heart_failure", .study),
    ("https://emedicine.medscape.com/article/163062-overview", .study),
    ("https://pubmed.ncbi.nlm.nih.gov/31504439/", .study),
    ("https://www.ncbi.nlm.nih.gov/books/NBK430873/", .study),
    ("https://pubmed.gov/", .study),
    ("https://www.statpearls.com/point-of-care/22401", .study),
    ("https://www.lecturio.com/medical-courses/cardiology/", .study),
    ("https://www.boardsbeyond.com/", .study),
    ("https://www.sketchy.com/", .study),
    ("https://apps.uworld.com/courseapp/usmle/v12/", .study),
    ("https://quizlet.com/123456/cardio-drugs-flash-cards/", .study),
    ("https://ankiweb.net/decks", .study),
    ("https://radiopaedia.org/articles/pneumothorax", .study),
    ("https://geekymedics.com/cardiovascular-examination-osce-guide/", .study),
    ("https://teachmeanatomy.info/thorax/organs/heart/", .study),
    ("https://moodle.lau.edu.lb/course/view.php?id=4242", .study),
    ("https://blackboard.lau.edu.lb/ultra/course", .study),
    ("https://elearning.lau.edu.lb/", .study),
    ("https://lau.blackboard.com/ultra/stream", .study),
    ("http://uptodate.com", .study),
    // video
    ("https://www.youtube.com/watch?v=dQw4w9WgXcQ", .video),
    ("https://m.youtube.com/watch?v=abc", .video),
    ("https://youtu.be/abc", .video),
    ("https://www.netflix.com/browse", .video),
    ("https://shahid.mbc.net/en/series/123", .video),
    ("https://www.osnplus.com/en/", .video),
    ("https://www.primevideo.com/storefront", .video),
    ("https://www.disneyplus.com/home", .video),
    ("https://www.twitch.tv/somebody", .video),
    ("https://WWW.YOUTUBE.COM/watch?v=CAPS", .video),
    ("https://www.youtube.com./watch?v=trailingdot", .video),
    ("https://www.youtube.com:443/watch?v=port", .video),
    // social
    ("https://www.instagram.com/reels/", .social),
    ("https://instagram.com", .social),
    ("https://www.tiktok.com/foryou", .social),
    ("https://m.facebook.com/", .social),
    ("https://web.facebook.com/messages", .social),
    ("https://x.com/home", .social),
    ("https://mobile.twitter.com/home", .social),
    ("https://old.reddit.com/r/medicalschool/", .social),
    ("https://web.snapchat.com/", .social),
    ("https://www.pinterest.com/ideas/", .social),
    ("https://www.threads.com/", .social),
    // lookalikes, tricks and non-pages
    ("https://notyoutube.com/", .other),
    ("https://youtube.com.evil.io/watch", .other),
    ("https://myinstagram.com/", .other),
    ("https://box.com/files", .other),
    ("https://dropbox.com/home", .other),
    ("https://www.facebook.com.lb.example.org/", .other),
    ("https://youtube.com@evil.example/watch", .other),
    ("https://evil.example/?next=https://www.youtube.com/watch", .other),
    ("https://www.google.com/search?q=youtube+netflix", .other),
    ("https://ncbi.nlm.nih.gov.evil.com/", .other),
    ("https://www.nih.gov/", .other),
    ("https://www.mbc.net/", .other),
    ("https://shahid.mbc.net.evil.com/", .other),
    ("https://sketchy.com.ru/", .other),
    ("https://learn.lau.edu.lb.evil.com/", .other),
    ("https://moodlelau.edu.lb/", .other),
    ("https://www.lau.edu.lb/news/", .other),
    ("https://lau.edu.lb/", .other),
    ("https://mail.google.com/mail/u/0/", .other),
    ("file:///Users/layal/youtube.com.html", .other),
    ("about:blank", .other),
    ("favorites://", .other),
    ("chrome://newtab/", .other),
    ("", .other),
    ("not a url at all", .other),
]
var wrongPages: [String] = []
for (url, want) in pageCases where PageClassifier.kind(of: url) != want {
    wrongPages.append("\(url) -> \(PageClassifier.kind(of: url).rawValue), want \(want.rawValue)")
}
check("\(pageCases.count) URLs classified (study, video, social, lookalikes, tricks)", wrongPages.isEmpty,
      wrongPages.isEmpty ? "" : "\n      " + wrongPages.joined(separator: "\n      "))
check("video and social are distractions; study and other are not",
      PageKind.video.isDistraction && PageKind.social.isDistraction && !PageKind.study.isDistraction && !PageKind.other.isDistraction)
check("every browser bundle id has a script that names that very app",
      BrowserWatch.browsers.allSatisfy { $0.value.script.contains("application id \"\($0.key)\"") } &&
      BrowserWatch.browsers["com.apple.Safari"]?.script.contains("current tab of front window") == true &&
      BrowserWatch.browsers["com.google.Chrome"]?.script.contains("active tab of front window") == true)
// Only browsers installed here can be compiled against (the app only ever compiles the one in front).
let installed = BrowserWatch.browsers.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.key) != nil }
check("the scripts compile (\(installed.map(\.value.name).sorted().joined(separator: ", ")) installed here)", installed.values.allSatisfy { s in
    var err: NSDictionary?
    return NSAppleScript(source: s.script)?.compileAndReturnError(&err) == true
})

// ------------------------------------------------------------------------------------------------ 2. calendar
print("calendar (simulated day):")
let cal = Calendar.current
let day = cal.date(from: DateComponents(year: 2026, month: 10, day: 21, hour: 12))!
func at(_ h: Int, _ m: Int = 0, _ s: Int = 0, dayOffset: Int = 0) -> Date {
    cal.date(byAdding: .day, value: dayOffset, to: cal.date(bySettingHour: h, minute: m, second: s, of: day)!)!
}
func ev(_ key: String, _ title: String, _ start: Date, allDay: Bool = false) -> CalEvent {
    CalEvent(key: key, title: title, start: start, allDay: allDay)
}
// (title, start, minutes long: only for the sheet)
let dayEvents: [(CalEvent, Int)] = [
    (ev("allday", "Exam week", at(0), allDay: true), 0),
    (ev("histo", "Histology", at(8)), 50),
    (ev("cardio", "Cardio lecture", at(10)), 60),
    (ev("small", "Small group", at(10, 10)), 50),
    (ev("anat", "Anatomy lab", at(13, 30)), 120),
    (ev("yesterday", "Late shift", at(23, dayOffset: -1)), 0),
    (ev("tomorrow", "Tomorrow's class", at(8, dayOffset: 1)), 0),
]
var plan = CalendarPlan()
plan.load(dayEvents.map(\.0), day: day, calendar: cal)
check("today's timed events only: all-day, yesterday and tomorrow left out",
      plan.events.map(\.key) == ["histo", "cardio", "small", "anat"], "(\(plan.events.map(\.key)))")
check("next at 07:00 is 08:00 Histology", plan.next(at: at(7)).map { CalendarPlan.summary($0) } == "08:00 Histology")
check("at 08:00:00 sharp it has started: next is 10:00 Cardio lecture",
      plan.next(at: at(8)).map { CalendarPlan.summary($0) } == "10:00 Cardio lecture")
check("after 13:30 nothing is left", plan.next(at: at(13, 30)) == nil && plan.upcoming(at: at(14)).isEmpty)
check("long titles are cut to keep the greeting's width",
      CalendarPlan.summary(ev("x", "Introduction to Clinical Cardiology and Electrophysiology", at(10))) == "10:00 Introduction to Clinical…" &&
      CalendarPlan.summary(ev("x", "Pharmacology:Antiarrhythmics-Review", at(10))) == "10:00 Pharmacology:Antiarrhythmic…")
check("an untitled event still says when", CalendarPlan.summary(ev("x", "  ", at(9, 5))) == "09:05")

// Event-driven, like CalendarWatch.tick: jump from wake to wake, never poll.
var sim = CalendarPlan()
sim.load(dayEvents.map(\.0), day: day, calendar: cal)
var t = at(7)
var headsUps: [(String, Date)] = [], wakes: [Date] = [], nextLog: [(Date, String)] = []
var lastNext: String? = "start"
while true {
    for e in sim.dueSoon(at: t) { headsUps.append((e.key, t)) }
    let n = sim.next(at: t).map { CalendarPlan.summary($0) }
    if n != lastNext { nextLog.append((t, n ?? "nothing left")); lastNext = n }
    guard let w = sim.nextWake(after: t) else { break }
    t = w.addingTimeInterval(0.5)
    wakes.append(t)
    if wakes.count > 100 { break }
}
let wantHeads: [(String, Date)] = [("histo", at(7, 45)), ("cardio", at(9, 45)), ("small", at(9, 55)), ("anat", at(13, 15))]
check("heads-ups exactly 15 min before each class, once each",
      headsUps.count == 4 && zip(headsUps, wantHeads).allSatisfy { $0.0 == $1.0 && abs($0.1.timeIntervalSince($1.1)) < 1 },
      "(\(headsUps.map { "\($0.0)@\(cal.component(.hour, from: $0.1)):\(String(format: "%02d", cal.component(.minute, from: $0.1)))" }))")
check("the timer wakes only when something changes (8 times all day), and stops after the last class",
      wakes.count == 8 && sim.nextWake(after: t) == nil, "(\(wakes.count) wakes)")

// Polled every 30 s instead (as a sleepy Mac might deliver a late timer): still exactly once each.
var poll = CalendarPlan()
poll.load(dayEvents.map(\.0), day: day, calendar: cal)
var polledHeads: [String] = []
var pt = at(7)
while pt < at(15) { polledHeads += poll.dueSoon(at: pt).map(\.key); pt = pt.addingTimeInterval(30) }
check("checked every 30 s, every heads-up still comes exactly once", polledHeads == ["histo", "cardio", "small", "anat"])

var late = CalendarPlan()
late.load(dayEvents.map(\.0), day: day, calendar: cal)
check("launched at 09:52: the 10:00 class is warned at once (late beats never), 10:10 waits for 09:55",
      late.dueSoon(at: at(9, 52)).map(\.key) == ["cardio"] && late.nextWake(after: at(9, 52)) == at(9, 55))
late.load(dayEvents.map(\.0), day: day, calendar: cal)        // EKEventStoreChanged re-reads the same day
check("a calendar reload never repeats a heads-up", late.dueSoon(at: at(9, 53)).isEmpty)
var moved = dayEvents.map(\.0).filter { $0.key != "cardio" }
moved.append(ev("cardio@11", "Cardio lecture", at(11)))
late.load(moved, day: day, calendar: cal)
check("a class moved to 11:00 is a new occurrence: warned again at 10:45, not before",
      late.dueSoon(at: at(10, 30)).isEmpty && late.dueSoon(at: at(10, 45)).map(\.key) == ["cardio@11"])
check("a warning is due at exactly 15:00 to go, not at 15:01",
      { var p = CalendarPlan(); p.load([ev("a", "A", at(10))], day: day, calendar: cal)
        return p.dueSoon(at: at(9, 44, 59)).isEmpty && p.dueSoon(at: at(9, 45)).count == 1 }())

// ------------------------------------------------------------------------------------------------ 3. birthdays
print("birthdays:")
let people = [
    BirthdayPerson(name: "Maya", month: 10, day: 21),
    BirthdayPerson(name: "Rami", month: 2, day: 29),
    BirthdayPerson(name: "Lina", month: 2, day: 28),
    BirthdayPerson(name: "Joe", month: 3, day: 1),
    BirthdayPerson(name: "Maya", month: 10, day: 21),                         // two cards for the same friend
    BirthdayPerson(name: BirthdayMatch.callName(given: "Karim", nickname: "Koko"), month: 10, day: 21),
]
func bday(_ y: Int, _ m: Int, _ d: Int) -> [String] {
    BirthdayMatch.names(people, on: cal.date(from: DateComponents(year: y, month: m, day: d, hour: 9))!, calendar: cal)
}
let bdayCases: [(Int, Int, Int, [String])] = [
    (2026, 10, 21, ["Maya", "Koko"]),
    (2026, 10, 22, []),
    (2027, 2, 28, ["Rami", "Lina"]),         // no 29th in 2027: Rami celebrates on the 28th
    (2027, 3, 1, ["Joe"]),                   // ...not on 1 March
    (2028, 2, 28, ["Lina"]),                 // 2028 is a leap year: Rami waits a day
    (2028, 2, 29, ["Rami"]),
    (2100, 2, 28, ["Rami", "Lina"]),         // 2100 is not a leap year (century rule)
    (2000, 2, 29, ["Rami"]),                 // 2000 is (400 rule)
]
for (y, m, d, want) in bdayCases {
    let got = bday(y, m, d)
    check(String(format: "%04d-%02d-%02d: %@", y, m, d, want.isEmpty ? "nobody" : want.joined(separator: ", ")), got == want,
          got == want ? "" : "(got \(got))")
}
check("the nickname wins; a blank one falls back to the first name",
      BirthdayMatch.callName(given: "Karim", nickname: "Koko") == "Koko" && BirthdayMatch.callName(given: " Maya ", nickname: "  ") == "Maya")

// ------------------------------------------------------------------------------------------------ 4. place
print("hospital geofence:")
let rizk = HospitalSites.builtIn[0], stJohn = HospitalSites.builtIn[1]
/// A point `north` and `east` metres from a site.
func near(_ s: HospitalSite, north: Double, east: Double = 0) -> (Double, Double) {
    (s.lat + north / 111_195, s.lon + east / (111_195 * cos(s.lat * .pi / 180)))
}
let apart = Geofence.distance(rizk.lat, rizk.lon, stJohn.lat, stJohn.lon)
check("Rizk to St. John's is ~15 km (the two sites never overlap)", apart > 14_000 && apart < 16_500, String(format: "(%.1f km)", apart / 1000))
let north300 = near(rizk, north: 300)
check("the distance helper agrees with itself: 300 m north is 300 m",
      abs(Geofence.distance(rizk.lat, rizk.lon, north300.0, north300.1) - 300) < 1)
check("both sites: 250 m", HospitalSites.builtIn.allSatisfy { $0.radius == 250 })

var fence = Geofence(sites: HospitalSites.builtIn)
func fix(_ p: (Double, Double), acc: Double = 80) -> Bool { fence.update(lat: p.0, lon: p.1, accuracy: acc) }
check("300 m out, coming in: not yet (entering needs 250)", !fix(near(rizk, north: 300)) && fence.inside == nil)
check("240 m: arrived at LAU Rizk Hospital", fix(near(rizk, north: 240)) && fence.inside?.name == "LAU Rizk Hospital")
check("a 1.5 km-wide fix (IP guess) changes nothing", !fix(near(rizk, north: 3000), acc: 1500) && fence.inside != nil)
check("an invalid fix (accuracy -1) changes nothing", !fix(near(rizk, north: 3000), acc: -1) && fence.inside != nil)
check("300 m and 345 m (the cafeteria across the road): still there", !fix(near(rizk, north: 300)) && !fix(near(rizk, north: 0, east: 345)) && fence.inside != nil)
check("360 m: left", fix(near(rizk, north: 360)) && fence.inside == nil)
check("St. John's, straight after a sleep: arrives there in one fix", fix(near(stJohn, north: -60, east: 40)) && fence.inside?.name == "LAU St. John's Hospital")
check("and from St. John's straight to Rizk", fix(near(rizk, north: 10)) && fence.inside?.name == "LAU Rizk Hospital")

// A wobbly afternoon: in, then sitting near the edge where Wi-Fi fixes scatter 250-340 m, then home.
var rng: UInt64 = 0x5EED
func rand() -> Double { rng = rng &* 6364136223846793005 &+ 1442695040888963407; return Double(rng >> 11) / Double(1 << 53) }
var walk: [(d: Double, acc: Double)] = []
for i in 0..<14 { walk.append((620 - Double(i) * 40, 60 + rand() * 80)) }                  // walking in
for _ in 0..<18 { walk.append((40 + rand() * 150, 40 + rand() * 90)) }                     // on the ward
walk.append((2400, 1800))                                                                 // one IP-based guess
for _ in 0..<22 { walk.append((215 + rand() * 125, 60 + rand() * 90)) }                    // by the door, scattering
for i in 0..<12 { walk.append((380 + Double(i) * 25, 60 + rand() * 60)) }                  // going home
var wf = Geofence(sites: HospitalSites.builtIn)
var hystChanges = 0, naiveChanges = 0, naiveIn = false
var walkStates: [(inside: Bool, naive: Bool)] = []
for (i, w) in walk.enumerated() {
    let bearing = Double(i) * 0.7
    let p = near(rizk, north: w.d * cos(bearing), east: w.d * sin(bearing))
    if wf.update(lat: p.0, lon: p.1, accuracy: w.acc) { hystChanges += 1 }
    if w.acc <= Geofence.worstAccuracy {
        let nowIn = w.d <= rizk.radius
        if nowIn != naiveIn { naiveChanges += 1; naiveIn = nowIn }
    }
    walkStates.append((wf.inside != nil, naiveIn))
}
check("the wobbly afternoon: in once, out once (without the 100 m margin it would flip \(naiveChanges) times)",
      hystChanges == 2 && naiveChanges > 4, "(\(hystChanges) changes)")

print("places.txt:")
let placesText = """
# my own sites
LAU Rizk Hospital\t33.8855\t35.5150\t300
AUBMC\t33.8977\t35.4855
Clinic in Byblos\t34.1230\t35.6519\t150
broken line without tabs 33.9 35.5
Bad\tnorth\t35.5
Too far\t95.0\t35.5
LAU St. John's Hospital\t33.9823\t35.6312\t0
"""
let parsed = HospitalSites.parse(placesText)
check("parses good lines, skips comments and malformed ones", parsed.map(\.name) == ["LAU Rizk Hospital", "AUBMC", "Clinic in Byblos", "LAU St. John's Hospital"])
check("a missing radius means 250 m", parsed.first { $0.name == "AUBMC" }?.radius == 250)
let merged = HospitalSites.merge(HospitalSites.builtIn, parsed)
check("same name replaces a built-in, radius 0 switches one off, new names are added",
      merged.map(\.name) == ["LAU Rizk Hospital", "AUBMC", "Clinic in Byblos"] && merged[0].radius == 300, "(\(merged.map(\.name)))")
check("no places.txt (or an empty one): the built-ins", HospitalSites.merge(HospitalSites.builtIn, HospitalSites.parse("")) == HospitalSites.builtIn)
var edited = Geofence(sites: HospitalSites.builtIn)
_ = edited.update(lat: stJohn.lat, lon: stJohn.lon, accuracy: 50)
edited.sites = merged
check("inside a site that places.txt then switches off: the next fix leaves it",
      edited.update(lat: stJohn.lat, lon: stJohn.lon, accuracy: 50) && edited.inside == nil)

// ------------------------------------------------------------------------------------------------ 5. the sheet
let SW: CGFloat = 1180, SH: CGFloat = 860
let ink = NSColor(white: 0.86, alpha: 1), dim = NSColor(white: 0.5, alpha: 1)
let kindColor: [PageKind: NSColor] = [
    .study: NSColor(srgbRed: 0.30, green: 0.80, blue: 0.50, alpha: 1), .video: NSColor(srgbRed: 1.0, green: 0.62, blue: 0.20, alpha: 1),
    .social: NSColor(srgbRed: 0.98, green: 0.38, blue: 0.62, alpha: 1), .other: NSColor(white: 0.45, alpha: 1)]
let teal = NSColor(srgbRed: 0.25, green: 0.78, blue: 0.80, alpha: 1)
func text(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 13, color: NSColor = ink, bold: Bool = false) {
    (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular), .foregroundColor: color])
}
func box(_ r: NSRect, _ c: NSColor, radius: CGFloat = 0) { c.setFill(); NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill() }
func hm(_ d: Date) -> String { String(format: "%02d:%02d", cal.component(.hour, from: d), cal.component(.minute, from: d)) }

/// Top-down, like every view on the bar; flips a bottom-up host into that space first (as PomodoroView.draw does).
func drawSheet() {
    guard let host = NSGraphicsContext.current else { return }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    if !host.isFlipped {
        let cg = host.cgContext
        cg.translateBy(x: 0, y: SH); cg.scaleBy(x: 1, y: -1)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
    }
    box(NSRect(x: 0, y: 0, width: SW, height: SH), NSColor(white: 0.06, alpha: 1))
    text("LoulouBar app signals: what the bar can notice (simulated, no real data)", 20, 14, size: 17, bold: true)

    // calendar: a day on a simulated clock
    let cy: CGFloat = 56, x0: CGFloat = 70, x1 = SW - 30
    func cx(_ d: Date) -> CGFloat { x0 + (x1 - x0) * CGFloat(d.timeIntervalSince(at(7)) / (12 * 3600)) }
    text("CALENDAR  a day on a simulated clock: heads-ups 15 min before, the timer wakes only when something changes", 20, cy, bold: true)
    for h in 7...19 {
        let x = cx(at(h)); box(NSRect(x: x, y: cy + 26, width: 1, height: 132), NSColor(white: 0.18, alpha: 1))
        text(String(format: "%02d", h), x - 7, cy + 160, size: 11, color: dim)
    }
    box(NSRect(x: x0, y: cy + 30, width: x1 - x0, height: 18), NSColor(white: 0.16, alpha: 1), radius: 4)
    text("all-day \"Exam week\": not a class, ignored", x0 + 8, cy + 31, size: 12, color: dim)
    for (e, mins) in dayEvents where plan.events.contains(e) {
        let lane: CGFloat = e.key == "small" ? 26 : 0
        let s = CalendarPlan.summary(e)
        let textW = (s as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12)]).width + 10
        let r = NSRect(x: cx(e.start), y: cy + 54 + lane, width: max(textW, cx(e.start.addingTimeInterval(Double(mins) * 60)) - cx(e.start)), height: 22)
        box(r, teal.withAlphaComponent(0.75), radius: 4)
        text(s, r.minX + 5, r.minY + 3, size: 12, color: .black)
    }
    text("heads-up", 14, cy + 108, size: 11, color: dim)
    var labelEnd: CGFloat = -99          // labels of close heads-ups go side by side
    for (_, d) in headsUps {
        let x = cx(d), p = NSBezierPath(), lx = max(x - 15, labelEnd + 4)
        labelEnd = lx + 30
        p.move(to: NSPoint(x: x, y: cy + 106)); p.line(to: NSPoint(x: x - 7, y: cy + 120)); p.line(to: NSPoint(x: x + 7, y: cy + 120)); p.close()
        kindColor[.video]!.setFill(); p.fill()
        text(hm(d), lx, cy + 121, size: 10, color: kindColor[.video]!)
    }
    text("timer", 14, cy + 140, size: 11, color: dim)
    for w in wakes { box(NSRect(x: cx(w) - 1, y: cy + 138, width: 2, height: 14), ink) }
    text("\(wakes.count) wakes all day, none after the last class", cx(at(14)), cy + 138, size: 11, color: dim)
    text("greeting:  " + nextLog.map { "\(hm($0.0)) → \($0.1)" }.joined(separator: "     "), 20, cy + 180, size: 12)

    // place: the wobbly afternoon
    let py: CGFloat = 270, ph: CGFloat = 200, px0: CGFloat = 70, px1 = SW - 30
    text("PLACE  synthetic Wi-Fi fixes around LAU Rizk Hospital: enter within 250 m, leave beyond 350 m", 20, py, bold: true)
    func fy(_ d: Double) -> CGFloat { py + 30 + ph * CGFloat(1 - min(d, 650) / 650) }
    func fxi(_ i: Int) -> CGFloat { px0 + (px1 - px0) * CGFloat(i) / CGFloat(walk.count - 1) }
    box(NSRect(x: px0, y: fy(250), width: px1 - px0, height: fy(0) - fy(250)), teal.withAlphaComponent(0.14))
    let dash = NSBezierPath(); dash.move(to: NSPoint(x: px0, y: fy(350))); dash.line(to: NSPoint(x: px1, y: fy(350)))
    dash.setLineDash([6, 4], count: 2, phase: 0); dim.setStroke(); dash.stroke()
    for (d, s) in [(0.0, "0 m"), (250, "250"), (350, "350 leave"), (600, "600")] { text(s, 14, fy(d) - 8, size: 11, color: dim) }
    for (i, w) in walk.enumerated() {
        let x = fxi(i)
        if w.acc > Geofence.worstAccuracy {
            text("✕ 1.8 km-wide guess, ignored", x - 5, fy(650) - 2, size: 11, color: kindColor[.social]!)
            continue
        }
        (walkStates[i].inside ? teal : NSColor(white: 0.6, alpha: 1)).setFill()
        NSBezierPath(ovalIn: NSRect(x: x - 3.5, y: fy(w.d) - 3.5, width: 7, height: 7)).fill()
    }
    for (row, label, pick, c) in [(0, "with hysteresis", { (s: (inside: Bool, naive: Bool)) in s.inside }, teal),
                                  (1, "radius only", { (s: (inside: Bool, naive: Bool)) in s.naive }, kindColor[.video]!)] {
        let y = py + ph + 42 + CGFloat(row) * 20
        text(label, 14, y - 1, size: 11, color: dim)
        for i in 0..<walk.count where pick(walkStates[i]) {
            box(NSRect(x: fxi(i) - (px1 - px0) / CGFloat(walk.count) / 2, y: y, width: (px1 - px0) / CGFloat(walk.count) + 0.5, height: 12), c)
        }
    }
    text("at the hospital: \(hystChanges) changes with the margin, \(naiveChanges) without", px0 + 520, py + ph + 82, size: 12)

    // pages
    let ty: CGFloat = 600
    text("PAGES  front tab → category (only the category is kept)", 20, ty, bold: true)
    let shown = ["https://www.uptodate.com/contents/…", "https://next.amboss.com/us/article/…", "https://moodle.lau.edu.lb/course/…",
                 "https://m.youtube.com/watch?v=…", "https://shahid.mbc.net/en/series/…", "https://www.instagram.com/reels/",
                 "https://x.com/home", "https://notyoutube.com/", "https://youtube.com.evil.io/watch", "https://box.com/files"]
    for (i, u) in shown.enumerated() {
        let k = PageClassifier.kind(of: u.replacingOccurrences(of: "…", with: "x"))
        let y = ty + 26 + CGFloat(i) * 22
        text(u, 20, y, size: 12)
        box(NSRect(x: 330, y: y, width: 64, height: 18), kindColor[k]!, radius: 9)
        text(k.rawValue, 340, y + 1, size: 12, color: .black, bold: true)
        if k.isDistraction { text("distraction", 402, y + 1, size: 11, color: dim) }
    }

    // birthdays
    let bx: CGFloat = 640
    text("BIRTHDAYS  the greeting's line on each date", bx, ty, bold: true)
    for (i, c) in bdayCases.enumerated() {
        let y = ty + 26 + CGFloat(i) * 24
        text(String(format: "%04d-%02d-%02d", c.0, c.1, c.2), bx, y, size: 12, color: dim)
        text(c.3.isEmpty ? "(no birthday line)" : "🎂 Today: " + c.3.joined(separator: ", "), bx + 96, y, size: 13)
    }
    text("Rami was born on 29 Feb: the 28th in other years", bx, ty + 26 + CGFloat(bdayCases.count) * 24 + 4, size: 11, color: dim)
}

func render(flipped: Bool) -> NSBitmapImageRep {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(SW), pixelsHigh: Int(SH), bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let g = NSGraphicsContext(bitmapImageRep: r)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    let cg = g.cgContext
    cg.saveGState()
    if flipped { cg.translateBy(x: 0, y: SH); cg.scaleBy(x: 1, y: -1) }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: flipped)
    drawSheet()
    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return r
}
print("sheet:")
let up = render(flipped: false), down = render(flipped: true)
var diff = 0.0
let n = up.bytesPerRow * up.pixelsHigh
for k in 0..<n { diff += abs(Double(up.bitmapData![k]) - Double(down.bitmapData![k])) }
check("bottom-up and top-down hosts draw the same sheet", diff / Double(n) < 0.5, String(format: "(mean difference %.4f / 255)", diff / Double(n)))
try! down.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))

print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote \(outPath)")
exit(failures == 0 ? 0 : 1)
