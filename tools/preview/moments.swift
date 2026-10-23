import Cocoa

// The moments' triggers, proved offscreen (MomentTriggers.swift): which power changes start which moment, the secret
// word matcher (whole words only, repeated letters, Arabic, backspace, nothing kept), the special days, and the
// queue's rules (patience, cooldown).

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}

print("1. power")
func ps(_ p: Int, _ ac: Bool) -> PowerState { PowerState(percent: p, onAC: ac, charging: ac, minutesRemaining: nil) }
check("plugging in is a surge", PowerWatch.moments(old: ps(40, false), new: ps(40, true), codeBlueArmed: true) == [.surge])
check("reaching 100% on the charger is a full charge", PowerWatch.moments(old: ps(99, true), new: ps(100, true), codeBlueArmed: true) == [.fullCharge])
check("staying at 100% is nothing", PowerWatch.moments(old: ps(100, true), new: ps(100, true), codeBlueArmed: true).isEmpty)
check("5% unplugged is a code blue", PowerWatch.moments(old: ps(6, false), new: ps(5, false), codeBlueArmed: true) == [.codeBlue(percent: 5)])
check("6% unplugged is the cable too (below 7%)", PowerWatch.moments(old: ps(7, false), new: ps(6, false), codeBlueArmed: true) == [.codeBlue(percent: 6)])
check("7% is not yet", PowerWatch.moments(old: ps(8, false), new: ps(7, false), codeBlueArmed: true).isEmpty)
check("the cable cannot wait for her to stop typing or her music", MomentRequest.codeBlue(percent: 5).isUrgent && !MomentRequest.plane(test: nil).isUrgent)
check("the countdown is on the clock", MomentRequest.newYear(year: 2027, countdown: true).isUrgent)
check("only once per discharge (disarmed)", PowerWatch.moments(old: ps(5, false), new: ps(4, false), codeBlueArmed: false).isEmpty)
check("unplugging is nothing (OFF GRID is the globe bar's)", PowerWatch.moments(old: ps(50, true), new: ps(50, false), codeBlueArmed: true).isEmpty)
check("the first reading is nothing", PowerWatch.moments(old: nil, new: ps(3, false), codeBlueArmed: true).isEmpty)

print("2. secret words")
func typed(_ s: String, _ m: inout SecretWordMatcher) -> [String] {
    var out: [String] = []
    for c in s {
        let k: KeyKind
        switch c {
        case " ": k = .space
        case "\n": k = .enter
        case "⌫": k = .backspace
        case ".", ",", "!", "?": k = .other
        default: k = c.isNumber ? .digit : .letter(c)
        }
        if let w = m.key(k) { out.append(w) }
    }
    return out
}
var m = SecretWordMatcher(words: ["yalla", "mabrouk", "#ahwe", "يلا"])
check("a word on its own", typed("yalla ", &m) == ["yala"], "\(typed("yalla ", &m))")
check("repeated letters count once", typed("yallaaaa! ", &m) == ["yala"])
check("capitals", typed("MABROUK\n", &m) == ["mabrouk"])
check("not inside another word", typed("yallah yallabye xyalla ", &m).isEmpty)
check("a fixed typo", typed("mabrouz⌫k ", &m) == ["mabrouk"])
check("Arabic", typed("يلا ", &m) == ["يلا"])
check("Arabizi with a digit", typed("2ahwe ", &m) == ["#ahwe"])
check("nothing until the word ends", typed("yalla", &m).isEmpty)
_ = typed(" ", &m)

print("3. special days")
func day(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 9, _ mi: Int = 0, _ s: Int = 0) -> Date {
    Calendar.current.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))!
}
check("22 November is Independence Day", SpecialDay.on(day(2026, 11, 22), birthday: nil) == .independence)
check("1 January is New Year's Day", SpecialDay.on(day(2027, 1, 1), birthday: nil) == .newYear)
check("her birthday from the setting", SpecialDay.on(day(2027, 3, 14), birthday: "03-14") == .birthday)
check("an ordinary day is nothing", SpecialDay.on(day(2026, 10, 23), birthday: "03-14") == nil)
check("the countdown starts at 23:59:50 on 31 December", SpecialDay.countdownStarts(day(2026, 12, 31, 23, 59, 50))
      && !SpecialDay.countdownStarts(day(2026, 12, 31, 23, 59, 49)) && !SpecialDay.countdownStarts(day(2026, 12, 30, 23, 59, 55)))

print("4. the queue's rules")
check("a snap is dropped after a few seconds (it answers what she just did)", MomentRequest.snap.patience <= 5)
check("the plane waits for her for hours", MomentRequest.plane(test: nil).patience >= 3600)
check("a word waits 3 s at most", MomentRequest.word("dabke").patience <= 3)
check("special days play once a day", MomentRequest.independence.cooldown >= 12 * 3600 && MomentRequest.independence.specialDay == .independence)
check("the countdown is not 'New Year's Day'", MomentRequest.newYear(year: 2027, countdown: true).specialDay == nil)

print("5. screenshots")
check("pictures are pictures", ScreenshotWatch.isImage("Screenshot 2026-10-22 at 22.41.07.png") && !ScreenshotWatch.isImage("Screen Recording.mov"))
print("  screenshots are saved in \(ScreenshotWatch.folder.path) on this Mac")

print(failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED")
exit(failures == 0 ? 0 : 1)
