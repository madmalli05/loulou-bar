import Cocoa

// ===========================================================================
// HEARTBEAT: a rhythm game on a patient monitor. It takes the WHOLE Touch Bar.
//
// A glowing ECG trace scrolls right to left at a constant paper speed, like a
// monitor's strip; each beat's R spike travels toward the hit line near the left
// end (a monitor cursor with a heart on it, the way the greeting's hearts sit on
// its trace). Tap anywhere on the bar as a spike crosses the line: PERFECT / GOOD
// / MISS pops up above the line, the combo grows, the heart beats. The tempo climbs
// in steps, 60 -> 150 bpm over ~55 s, each step announced on the strip ("BPM 90")
// and on the HR readout, with musical turns: lub-dub pairs (tap both), DROPPED
// beats (a P wave and no QRS, the heart skipped it: tapping there is a miss) and
// an ARRHYTHMIA (atrial fibrillation: no P waves, a wobbling baseline, irregular
// gaps, in amber). The heart's fill is its health: a miss drains a third of it,
// perfects refill it, so three misses in a row always flatline (the strip goes
// flat, beeeep, then "Clear!" to try again). The end of the song: "Discharged
// home! 💚". A short count-in (3, 2, 1) starts every song.
//
//   HeartbeatEngine  pure game logic: the chart, the judging, the score. Song time
//                    in, events out (advance(to:), tap(releasedAt:)); no clock, no
//                    drawing, an injectable random source.
//   HeartbeatArt     pure drawing: an engine in, pixels out.
//   HeartbeatView    the NSButton on the bar: taps, the back button, a 60 fps clock
//                    only while a song plays, the haptic cues, the best score, the log.
//
// TIMING ON THE REAL BAR. A tap reaches the app when the finger LIFTS: the button's
// action fires on the release, ~50-150 ms after the finger landed (mouseDown never
// arrives on her bar). She aims the LANDING at the beat, so a release is judged as
// if the finger had landed `compensation` earlier (90 ms by default: the middle of
// that range). What is left over after that is her own spread (~40 ms when tapping
// along to a visible, felt beat) plus how much each tap's contact time differs from
// 90 ms (~25 ms), about 47 ms together. Hence the windows:
//   PERFECT  +-75 ms  ~1.6 of that spread: ~89% of a careful player's taps, and still
//                     ~75% if the 90 ms turns out 40 ms off on her bar
//   GOOD     +-160 ms catches every tap that follows the beat at all; at 150 bpm it
//                     leaves 80 ms between neighbouring windows where a tap belongs
//                     to no beat (a stray tap is a miss), so drumming does not work
// A sloppy player (120 ms early or late) lands in GOOD. The compensation can be set
// on her Mac without a rebuild (defaults write ca.loulou.touchbar
// game.heartbeat.compensationMs -int 110) and every song logs the measured release
// lag, which is the number to set it to.
//
// It costs nothing unless a song is playing: the title and result screens are still
// pictures (no timer at all), and `paused` (the bar is not on screen) stops
// everything. Everything is drawn TOP-DOWN (y grows downward), like every view on
// the bar.
// ===========================================================================

// MARK: - The game

final class HeartbeatEngine {

    enum Phase: Equatable { case title, playing, flatline, discharged }
    enum Judgement: Equatable { case perfect, good, miss }

    /// What sits at a moment of the chart.
    enum Kind: Equatable {
        case count(Int)     // the count-in ("3", "2", "1"): drawn dim, felt, never judged
        case single         // one beat: tap it
        case lub, dub       // a pair half a beat apart: tap both
        case afib           // a beat of the arrhythmia (no P wave, an irregular gap to the next): tap it
        case dropped        // a P wave with no QRS: the heart skipped this beat. Do NOT tap
        case outro          // calm beats after the song, for the discharge screen's rhythm: nothing to do
    }

    enum Style: Equatable { case sinus, pairs, block, afib }

    struct Beat {
        let time: Double            // song time at which its R peak reaches the line
        let kind: Kind
        let section: Int            // index into sections; -1 count-in; sections.count the outro
        var judgement: Judgement? = nil
        var error: Double? = nil    // a tap's timing error (s, + = late), after the compensation
        var judgedAt: Double? = nil // song time it was judged (for the flash)

        var isNote: Bool {
            switch kind { case .single, .lub, .dub, .afib: return true; default: return false }
        }
        /// Felt on the trackpad as it reaches the line. A dropped beat is felt by its silence.
        var isFelt: Bool {
            switch kind { case .count, .single, .lub, .dub, .afib: return true; default: return false }
        }
    }

    struct Section {
        let bpm: Int
        let style: Style
        let start: Double           // its first beat
        let end: Double             // where the next section starts
        let tag: String?            // the annotation riding the strip ahead of it
    }

    enum Event: Equatable {
        case beat(firm: Bool)                                   // a beat reached the line (the haptic cue)
        case judged(Judgement, beat: Int?, error: Double?)      // beat nil: a tap on no beat at all
        case flatline
        case discharged
    }

    // MARK: Tuning (the header explains the windows)

    /// Release -> landing: a tap is judged as if the finger landed this long before it lifted.
    static let defaultCompensation: Double = 0.090
    static let perfectWindow: Double = 0.075
    static let goodWindow: Double = 0.160
    /// A beat nobody tapped becomes a miss this long after its GOOD window has closed (judged time), so a release
    /// the main thread was slow to hand over can still claim it.
    static let missSlack: Double = 0.030
    /// The paper speed: points of strip per second. Constant, like a real monitor: a faster rate brings beats closer.
    static let speed: CGFloat = 180
    /// The heart's health: a miss costs a third (three in a row always flatline), a perfect refills, a good a little.
    static let healthPerfect = 0.08, healthGood = 0.03, healthMiss = 0.34
    static let pointsPerfect = 100, pointsGood = 50
    /// How long the end of a song animates before the screen is a still picture.
    static let flatlineOutro: Double = 1.6
    static let dischargeOutro: Double = 2.0
    /// A tap this soon after the end does not start the next song (it was meant for the last beats).
    static let restartGuard: Double = 0.8
    /// The count-in: three beats at 60 bpm reaching the line 1, 2 and 3 s after the starting tap; the song's first beat at 4 s.
    static let countIn = 3
    static let firstNote: Double = 4.0

    /// The song. Each letter is one beat at the section's tempo: s a single beat, p a lub-dub pair (the dub half a
    /// beat later), x a dropped beat (a rest: the P wave comes, the QRS does not), a an arrhythmia beat (its gap to the
    /// next is irregular, 0.72-1.34 of the beat). 91 taps, 7 dropped beats, ~55 s with the count-in.
    static let plan: [(bpm: Int, style: Style, beats: String, tag: String?)] = [
        (60, .sinus, "ssssssss", nil),
        (75, .pairs, "ssspsssp", "BPM 75"),
        (90, .pairs, "sspsssxsspsp", "BPM 90"),
        (105, .block, "spsxsspssxsp", "BPM 105"),
        (120, .afib, "aaaaaaaaaaaaaa", "ARRHYTHMIA"),
        (135, .block, "sssxsssxsssxsssx", "BPM 135"),
        (150, .sinus, "ssssssssssssssssssss", "BPM 150"),
    ]

    var compensation: Double = HeartbeatEngine.defaultCompensation
    /// 0..<1. Only the arrhythmia's gaps are random (a new rhythm every song); everything else is the same song.
    var random: () -> Double = { Double.random(in: 0..<1) }
    var best: Int

    private(set) var phase: Phase = .title
    /// Song time: seconds since the starting tap. The beat at the line is the one whose time is t.
    private(set) var t: Double = 0
    private(set) var beats: [Beat] = []
    private(set) var sections: [Section] = []
    /// Beats that start a section: the firm haptic.
    private(set) var firmBeats: Set<Int> = []
    private(set) var lastNoteTime: Double = 0
    private(set) var score = 0
    private(set) var combo = 0
    private(set) var maxCombo = 0
    private(set) var health: Double = 1
    private(set) var perfects = 0, goods = 0, misses = 0
    /// Misses that were taps: on a dropped beat, or on no beat at all.
    private(set) var droppedTaps = 0, strayTaps = 0
    private(set) var newBest = false
    private(set) var endTime: Double = 0
    /// The latest verdict, for the pop above the line.
    private(set) var lastJudgement: (kind: Judgement, at: Double, beat: Int?)? = nil
    /// The heart's fill drains and refills over a quarter of a second, from here.
    private(set) var healthFrom: Double = 1
    private(set) var healthAt: Double = -10
    /// Signed timing errors of the taps that found a beat (s, after the compensation): the calibration data.
    private(set) var tapErrors: [Double] = []
    /// Confetti thrown at the discharge (positions relative to where it is thrown from).
    private(set) var celebration: [ConfettiPiece] = []

    private var nextBeat = 0        // the next beat to reach the line
    private var nextOpen = 0        // no note before this one is still waiting for a tap

    init(best: Int = 0) {
        self.best = best
        reset()
    }

    var songEnd: Double { lastNoteTime + 1.0 }
    var isOver: Bool { phase == .flatline || phase == .discharged }
    var sinceEnd: Double { t - endTime }
    var outroLength: Double { phase == .flatline ? Self.flatlineOutro : Self.dischargeOutro }
    /// x1 up to a combo of 9, x2 from 10, x3 from 20, x4 from 30.
    var multiplier: Int { min(4, 1 + combo / 10) }
    var noteCount: Int { beats.reduce(0) { $0 + ($1.isNote ? 1 : 0) } }
    var droppedCount: Int { beats.reduce(0) { $0 + ($1.kind == .dropped ? 1 : 0) } }
    /// A frame clock is needed only while a song plays and while its ending animates.
    var needsFrames: Bool {
        switch phase {
        case .title: return false
        case .playing: return true
        case .flatline, .discharged: return sinceEnd < outroLength
        }
    }
    func canRestart(at songTime: Double) -> Bool { isOver && songTime - endTime >= Self.restartGuard }

    /// The section whose beats are reaching the line now (-1 during the count-in).
    var sectionAtLine: Int { sections.lastIndex { $0.start <= t + 1e-9 } ?? -1 }

    /// The score of a song played all PERFECT.
    var perfectScore: Int {
        (1...max(1, noteCount)).reduce(0) { $0 + Self.pointsPerfect * min(4, 1 + $1 / 10) }
    }

    /// The heart's fill as drawn at `time`.
    func shownHealth(at time: Double) -> Double {
        let u = min(1, max(0, (time - healthAt) / 0.25))
        return healthFrom + (health - healthFrom) * u
    }

    // MARK: Control

    /// A new song from its count-in (title screen, or "tap to play again").
    func start() {
        buildChart(random)
        clearScore()
        phase = .playing
    }

    /// Back to the title screen (a song left halfway is forgotten).
    func reset() {
        buildChart { 0.5 }
        clearScore()
        phase = .title
    }

    /// Jump to the still picture at the end of the result's animation (the bar went away during it).
    func finishOutro() {
        if isOver { t = max(t, endTime + outroLength) }
    }

    private func clearScore() {
        t = 0
        score = 0; combo = 0; maxCombo = 0
        health = 1; healthFrom = 1; healthAt = -10
        perfects = 0; goods = 0; misses = 0; droppedTaps = 0; strayTaps = 0
        newBest = false; endTime = 0
        lastJudgement = nil
        tapErrors = []
        celebration = []
        nextBeat = 0; nextOpen = 0
    }

    // MARK: Time

    /// Move the song on to `newT`. Returns what happened, in order: beats reaching the line, beats that went by
    /// untapped (misses), the flatline or the discharge.
    @discardableResult
    func advance(to newT: Double) -> [Event] {
        guard phase != .title, newT > t else { return [] }
        var events: [Event] = []
        if phase == .playing {
            while true {
                while nextOpen < beats.count && !(beats[nextOpen].isNote && beats[nextOpen].judgement == nil) { nextOpen += 1 }
                let beatAt = nextBeat < beats.count ? beats[nextBeat].time : .infinity
                let missAt = nextOpen < beats.count ? beats[nextOpen].time + Self.goodWindow + compensation + Self.missSlack : .infinity
                guard min(beatAt, missAt, songEnd) <= newT else { break }
                if beatAt <= missAt && beatAt <= songEnd {
                    if beats[nextBeat].isFelt { events.append(.beat(firm: firmBeats.contains(nextBeat))) }
                    nextBeat += 1
                } else if missAt <= songEnd {
                    t = max(t, missAt)
                    events += judge(nextOpen, .miss, error: nil, at: missAt)
                    nextOpen += 1
                    if phase != .playing { break }
                } else {
                    t = max(t, songEnd)
                    end(.discharged, at: songEnd)
                    events.append(.discharged)
                    break
                }
            }
        }
        t = newT
        return events
    }

    // MARK: Input

    /// A tap that reached the app at song time `r` (when the finger lifted). Judged as if the finger landed
    /// `compensation` earlier: the nearest beat still waiting whose GOOD window holds that moment. A tap on a dropped
    /// beat, or on no beat at all, is a miss. The count-in and the end of the song are free to tap.
    @discardableResult
    func tap(releasedAt r: Double) -> [Event] {
        guard phase == .playing else { return [] }
        var events = advance(to: r)
        guard phase == .playing else { return events }
        let j = r - compensation
        guard j >= Self.firstNote - Self.goodWindow, j <= lastNoteTime + Self.goodWindow else { return events }
        var pick: Int?
        var distance = Double.infinity
        for i in beats.indices where beats[i].isNote && beats[i].judgement == nil {
            let d = abs(j - beats[i].time)
            if d <= Self.goodWindow && d < distance { pick = i; distance = d }
        }
        let now = max(t, r)
        if let i = pick {
            let err = j - beats[i].time
            tapErrors.append(err)
            events += judge(i, abs(err) <= Self.perfectWindow ? .perfect : .good, error: err, at: now)
        } else {
            let dropped = beats.indices.first { beats[$0].kind == .dropped && abs(beats[$0].time - j) <= Self.goodWindow }
            if dropped != nil { droppedTaps += 1 } else { strayTaps += 1 }
            events += judge(dropped, .miss, error: nil, at: now)
        }
        return events
    }

    private func judge(_ i: Int?, _ verdict: Judgement, error: Double?, at time: Double) -> [Event] {
        if let i { beats[i].judgement = verdict; beats[i].error = error; beats[i].judgedAt = time }
        lastJudgement = (verdict, time, i)
        healthFrom = shownHealth(at: time)
        healthAt = time
        switch verdict {
        case .perfect:
            perfects += 1; combo += 1
            score += Self.pointsPerfect * multiplier
            health = min(1, health + Self.healthPerfect)
        case .good:
            goods += 1; combo += 1
            score += Self.pointsGood * multiplier
            health = min(1, health + Self.healthGood)
        case .miss:
            misses += 1; combo = 0
            health = max(0, health - Self.healthMiss)
        }
        maxCombo = max(maxCombo, combo)
        var events: [Event] = [.judged(verdict, beat: i, error: error)]
        if health <= 1e-9 {
            end(.flatline, at: time)
            events.append(.flatline)
        }
        return events
    }

    private func end(_ p: Phase, at time: Double) {
        phase = p
        endTime = time
        if score > best { best = score; newBest = true }
        if p == .discharged {
            let rand: () -> CGFloat = { [self] in CGFloat(self.random()) }
            celebration = MascotArt.burst(at: .zero, rand: rand)
        }
    }

    // MARK: The chart

    private func buildChart(_ rand: () -> Double) {
        var list: [Beat] = []
        for n in 0..<Self.countIn { list.append(Beat(time: 1 + Double(n), kind: .count(Self.countIn - n), section: -1)) }
        var secs: [Section] = []
        var time = Self.firstNote
        for (si, p) in Self.plan.enumerated() {
            let period = 60 / Double(p.bpm)
            let start = time
            for c in p.beats {
                switch c {
                case "p":
                    list.append(Beat(time: time, kind: .lub, section: si))
                    list.append(Beat(time: time + period / 2, kind: .dub, section: si))
                case "x": list.append(Beat(time: time, kind: .dropped, section: si))
                case "a": list.append(Beat(time: time, kind: .afib, section: si))
                default: list.append(Beat(time: time, kind: .single, section: si))
                }
                time += c == "a" ? period * (0.72 + 0.62 * min(max(rand(), 0), 1)) : period
            }
            secs.append(Section(bpm: p.bpm, style: p.style, start: start, end: time, tag: p.tag))
        }
        lastNoteTime = list.last { $0.isNote }?.time ?? Self.firstNote
        // the patient settles: a calm 66 bpm behind the discharge screen
        let after = list.last?.time ?? lastNoteTime
        for k in 1...14 { list.append(Beat(time: after + 0.9 * Double(k), kind: .outro, section: Self.plan.count)) }
        beats = list
        sections = secs
        var firm: Set<Int> = []
        for si in secs.indices {
            if let i = list.indices.first(where: { list[$0].section == si && list[$0].isFelt }) { firm.insert(i) }
        }
        firmBeats = firm
    }
}

// MARK: - The drawing

enum HeartbeatArt {

    // Geometry, in points, top-down. Everything is laid out from the bounds; only the left end is fixed.
    /// The back button: the first 28 pt.
    static let backWidth: CGFloat = 28
    /// The hit line (the monitor cursor), with the heart on it.
    static let hitX: CGFloat = 50
    /// The numbers on the right, like a monitor's: HR, score, combo.
    static let panelWidth: CGFloat = 96
    /// The strip's baseline and the height of an R spike: the top 8 pt stay free for the verdict and the tags.
    static let baseline: CGFloat = 21
    static let amp: CGFloat = 12.5
    static let heartCentre = CGPoint(x: hitX, y: 17.6)
    static let heartSize: CGFloat = 21

    static let green = NSColor(srgbRed: 0.27, green: 0.93, blue: 0.45, alpha: 1)       // the monitor's trace
    static let amber = NSColor(srgbRed: 1.00, green: 0.72, blue: 0.20, alpha: 1)       // the arrhythmia
    static let red = Palette.pulse
    static let gold = NSColor(srgbRed: 1.00, green: 0.86, blue: 0.35, alpha: 1)
    static let dim = NSColor(white: 0.78, alpha: 1)                                    // the count-in

    private static let popFont = NSFont.systemFont(ofSize: 8, weight: .heavy)
    private static let tagFont = NSFont.systemFont(ofSize: 7, weight: .bold)
    private static let labelFont = NSFont.systemFont(ofSize: 6.5, weight: .bold)
    private static let hrFont = NSFont.monospacedDigitSystemFont(ofSize: 16, weight: .heavy)
    private static let scoreFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .bold)
    private static let comboFont = NSFont.monospacedDigitSystemFont(ofSize: 8, weight: .bold)
    private static let countFont = NSFont.systemFont(ofSize: 17, weight: .heavy)
    private static let titleFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    private static let hintFont = NSFont.systemFont(ofSize: 8.5, weight: .semibold)
    private static let bigFont = NSFont.systemFont(ofSize: 15, weight: .heavy)

    /// Where a moment of the song is on the strip right now.
    static func x(of time: Double, _ e: HeartbeatEngine) -> CGFloat { hitX + CGFloat(time - e.t) * HeartbeatEngine.speed }
    static func traceRight(_ w: CGFloat) -> CGFloat { w - panelWidth - 1 }

    // MARK: The waveform

    /// One complex, as (points from the R peak, height in units of `amp`, + = up). A P wave, the QRS (the spike she
    /// taps), a T wave. A lub-dub pair is a P wave, two QRS (the second a little smaller) and one T wave.
    private static let pWave: [(CGFloat, CGFloat)] = [(-25, 0), (-23, 0.08), (-20.5, 0.15), (-18, 0.08), (-16, 0)]
    private static let qrs: [(CGFloat, CGFloat)] = [(-4.2, 0), (-2.4, -0.12), (0, 1), (2.6, -0.30), (4.6, 0)]
    private static let tWave: [(CGFloat, CGFloat)] = [(10, 0), (13.5, 0.10), (17.5, 0.24), (21.5, 0.10), (25, 0)]
    static let dubHeight: CGFloat = 0.82

    private static func parts(_ k: HeartbeatEngine.Kind) -> [([(CGFloat, CGFloat)], CGFloat)] {
        switch k {
        case .count, .single, .outro: return [(pWave, 1), (qrs, 1), (tWave, 1)]
        case .lub: return [(pWave, 1), (qrs, 1)]
        case .dub: return [(qrs, dubHeight), (tWave, 1)]
        case .afib: return [(qrs, 1), (tWave, 1)]
        case .dropped: return [(pWave, 1)]
        }
    }

    /// The fibrillating baseline of the arrhythmia: small, fast, irregular waves (no P waves).
    private static func fib(_ s: Double) -> CGFloat {
        CGFloat(0.060 * sin(2 * .pi * 6.1 * s) + 0.040 * sin(2 * .pi * 9.3 * s + 1.7) + 0.022 * sin(2 * .pi * 14.7 * s + 0.6))
    }

    /// The strip between song times a and b as points: the sum of every wave that reaches into it (piecewise linear,
    /// so exact at every corner: a spike's tip is always drawn at its full height), plus the fibrillation.
    static func tracePoints(_ e: HeartbeatEngine, from a: Double, to b: Double) -> [CGPoint] {
        guard b > a else { return [] }
        let sp = Double(HeartbeatEngine.speed)
        let collapse = e.phase == .flatline ? CGFloat(max(0, 1 - e.sinceEnd / 0.3)) : 1
        var shapes: [[(Double, CGFloat)]] = []
        for beat in e.beats where beat.time > a - 0.2 && beat.time < b + 0.2 {
            let k: CGFloat = e.phase == .flatline && beat.time > e.endTime ? collapse : 1
            guard k > 0.001 else { continue }
            for (pts, h) in parts(beat.kind) { shapes.append(pts.map { (beat.time + Double($0.0) / sp, $0.1 * h * k) }) }
        }
        var times: [Double] = [a, b]
        for s in shapes { for p in s where p.0 > a && p.0 < b { times.append(p.0) } }
        var fibSpan: (Double, Double)?
        if let f = e.sections.first(where: { $0.style == .afib }) {
            let lo = f.start - 0.32, hi = f.end - 0.22
            if hi > a && lo < b {
                fibSpan = (lo, hi)
                var s = max(a, lo)
                while s < min(b, hi) { times.append(s); s += 0.016 }
            }
        }
        times.sort()
        var out: [CGPoint] = []
        out.reserveCapacity(times.count)
        var lo = 0
        var last = -Double.infinity
        for s in times where s - last > 1e-7 {
            last = s
            while lo < shapes.count && shapes[lo][shapes[lo].count - 1].0 < s { lo += 1 }
            var v: CGFloat = 0
            var i = lo
            while i < shapes.count && shapes[i][0].0 <= s { v += value(shapes[i], at: s); i += 1 }
            if let (f0, f1) = fibSpan, s > f0, s < f1 {
                let env = CGFloat(min(1, (s - f0) / 0.15, (f1 - s) / 0.15))
                let k: CGFloat = e.phase == .flatline && s > e.endTime ? collapse : 1
                v += fib(s) * env * k
            }
            out.append(CGPoint(x: hitX + CGFloat(s - e.t) * HeartbeatEngine.speed, y: baseline - v * amp))
        }
        return out
    }

    private static func value(_ p: [(Double, CGFloat)], at s: Double) -> CGFloat {
        guard s >= p[0].0, s <= p[p.count - 1].0 else { return 0 }
        for i in 1..<p.count where s <= p[i].0 {
            let a = p[i - 1], b = p[i]
            let u = b.0 > a.0 ? CGFloat((s - a.0) / (b.0 - a.0)) : 1
            return a.1 + (b.1 - a.1) * u
        }
        return p[p.count - 1].1
    }

    // MARK: The whole picture

    static func draw(_ e: HeartbeatEngine, in box: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: box.minX, y: box.minY)
        let w = box.width, h = box.height
        g.clip(to: CGRect(x: 0, y: 0, width: w, height: h))
        NSColor.black.setFill()
        NSRect(x: 0, y: 0, width: w, height: h).fill()

        if e.phase == .flatline { drawAlarm(e, width: w, height: h) }
        drawHeart(e)
        drawCursor(e, height: h, glow: false)
        drawTrace(e, width: w, height: h)
        drawCursor(e, height: h, glow: true)
        drawTags(e, width: w)
        switch e.phase {
        case .title: drawTitle(e, width: w)
        case .playing: drawCountIn(e, width: w); drawPop(e)
        case .flatline: drawFlatline(e, width: w)
        case .discharged: drawDischarged(e, width: w)
        }
        drawPanel(e, width: w, height: h)
        drawBack(height: h)
    }

    // MARK: The strip

    private static func drawTrace(_ e: HeartbeatEngine, width w: CGFloat, height h: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let xL = hitX - 17, xR = traceRight(w)
        guard xR > hitX + 20 else { return }
        let sp = Double(HeartbeatEngine.speed)
        let a = e.t + Double(xL - hitX) / sp, b = e.t + Double(xR - hitX) / sp
        let pts = tracePoints(e, from: a, to: b)
        guard pts.count > 1 else { return }
        let path = CGMutablePath()
        path.addLines(between: pts)

        let layer = CGRect(x: xL, y: 0, width: xR - xL, height: h)
        g.saveGState()
        g.clip(to: layer)
        g.beginTransparencyLayer(in: layer, auxiliaryInfo: nil)
        g.setLineJoin(.round); g.setLineCap(.round)

        // colour by stretch of the song: the count-in dim, the arrhythmia amber, a flatline red, the rest monitor green
        let fade: CGFloat = e.phase == .title ? 0.55 : 1
        var regions: [(Double, Double, NSColor)] = []
        switch e.phase {
        case .flatline:
            regions = [(-.infinity, .infinity, red)]
        default:
            let firstNote = HeartbeatEngine.firstNote
            regions.append((-.infinity, firstNote - 0.5, dim))
            if let f = e.sections.first(where: { $0.style == .afib }) {
                regions.append((firstNote - 0.5, f.start - 0.3, green))
                regions.append((f.start - 0.3, f.end - 0.25, amber))
                regions.append((f.end - 0.25, .infinity, green))
            } else {
                regions.append((firstNote - 0.5, .infinity, green))
            }
        }
        for (r0, r1, color) in regions where r1 > a && r0 < b {
            let x0 = max(xL, x(of: max(r0, a - 1), e)), x1 = min(xR, x(of: min(r1, b + 1), e))
            guard x1 > x0 else { continue }
            g.saveGState()
            g.clip(to: CGRect(x: x0, y: 0, width: x1 - x0, height: h))
            stroke(path, color.withAlphaComponent(0.20 * fade), 3.8)
            stroke(path, color.withAlphaComponent(0.95 * fade), 1.35)
            g.restoreGState()
        }

        // the spikes already judged: a white-hot flash for a hit, red for a miss; and the dropped beats' marks
        for (i, beat) in e.beats.enumerated() where beat.time > a - 0.1 && beat.time < b + 0.1 {
            let bx = x(of: beat.time, e)
            if beat.kind == .dropped {
                drawDropped(at: bx, tapped: beat.judgement != nil, age: beat.judgedAt.map { e.t - $0 }, fade: fade)
                continue
            }
            guard beat.isNote, let verdict = beat.judgement else { continue }
            let hgt: CGFloat = beat.kind == .dub ? dubHeight : 1
            let k: CGFloat = e.phase == .flatline && beat.time > e.endTime ? CGFloat(max(0, 1 - e.sinceEnd / 0.3)) : 1
            let spike = CGMutablePath()
            spike.addLines(between: qrs.map { CGPoint(x: bx + $0.0, y: baseline - $0.1 * hgt * k * amp) })
            switch verdict {
            case .miss:
                stroke(spike, red.withAlphaComponent(0.30), 3.8)
                stroke(spike, red, 1.5)
            case .perfect, .good:
                let age = e.t - (beat.judgedAt ?? e.t)
                let f = CGFloat(max(0, 1 - age / 0.35))
                guard f > 0 else { continue }
                let c = verdict == .perfect ? gold : NSColor(srgbRed: 0.75, green: 1.0, blue: 0.80, alpha: 1)
                stroke(spike, c.withAlphaComponent(0.45 * f), 5)
                stroke(spike, NSColor.white.withAlphaComponent(f), 1.6)
            }
            _ = i
        }

        // fade out into the heart on the left, fade in from under the numbers on the right
        g.setBlendMode(.destinationIn)
        let l0 = (hitX - 4 - xL) / (xR - xL), l1 = max(l0 + 0.01, (xR - 26 - xL) / (xR - xL))
        let mask = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [CGColor(red: 1, green: 1, blue: 1, alpha: 0), CGColor(red: 1, green: 1, blue: 1, alpha: 1),
                                       CGColor(red: 1, green: 1, blue: 1, alpha: 1), CGColor(red: 1, green: 1, blue: 1, alpha: 0)] as CFArray,
                              locations: [0, l0, l1, 1])!
        g.drawLinearGradient(mask, start: CGPoint(x: xL, y: 0), end: CGPoint(x: xR, y: 0), options: [])
        g.endTransparencyLayer()
        g.restoreGState()
    }

    private static func stroke(_ p: CGPath, _ c: NSColor, _ width: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.addPath(p)
        g.setStrokeColor(c.cgColor)
        g.setLineWidth(width)
        g.strokePath()
    }

    /// A dropped beat: a little red cross where its spike would have been. Tapped, it flares.
    private static func drawDropped(at x: CGFloat, tapped: Bool, age: Double?, fade: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let flare = tapped ? CGFloat(max(0, 1 - (age ?? 9) / 0.4)) : 0
        let r: CGFloat = 2.3 + 1.2 * flare
        let c = CGPoint(x: x, y: baseline - 6.5)
        let p = CGMutablePath()
        p.move(to: CGPoint(x: c.x - r, y: c.y - r)); p.addLine(to: CGPoint(x: c.x + r, y: c.y + r))
        p.move(to: CGPoint(x: c.x + r, y: c.y - r)); p.addLine(to: CGPoint(x: c.x - r, y: c.y + r))
        g.setLineCap(.round)
        stroke(p, red.withAlphaComponent((tapped ? 0.95 : 0.75) * fade), 1.3 + 0.6 * flare)
    }

    // MARK: The heart and the cursor

    /// The heart on the hit line: its fill is her health, it beats with every beat reaching the line and swells on a
    /// hit; a miss shakes it. In a flatline it is an empty grey outline with a crack.
    private static func drawHeart(_ e: HeartbeatEngine) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let t = e.t
        var scale: CGFloat = 1
        var shake: CGFloat = 0
        if e.phase == .playing || e.phase == .discharged {
            if let tb = e.beats.last(where: { $0.isFelt && $0.time <= t })?.time {
                scale += 0.07 * CGFloat(exp(-pow((t - tb) / 0.07, 2)))
            }
            if let j = e.lastJudgement {
                let age = t - j.at
                switch j.kind {
                case .perfect: scale += 0.24 * CGFloat(exp(-pow(age / 0.10, 2)))
                case .good: scale += 0.14 * CGFloat(exp(-pow(age / 0.10, 2)))
                case .miss: if age < 0.3 { shake = 1.6 * CGFloat(sin(age * 70)) * CGFloat(1 - age / 0.3) }
                }
            }
        }
        let c = CGPoint(x: heartCentre.x + shake, y: heartCentre.y)
        let s = heartSize * scale
        let path = MascotArt.heartPath(center: c, size: s)
        if e.phase == .flatline {
            NSColor(white: 0.6, alpha: 0.10).setFill(); path.fill()
            path.lineWidth = 1.3
            NSColor(white: 0.55, alpha: 0.9).setStroke(); path.stroke()
            let crack = NSBezierPath()
            crack.move(to: NSPoint(x: c.x + 0.3, y: c.y - 0.22 * s))
            crack.line(to: NSPoint(x: c.x - 1.8, y: c.y - 0.04 * s))
            crack.line(to: NSPoint(x: c.x + 1.4, y: c.y + 0.12 * s))
            crack.line(to: NSPoint(x: c.x - 0.6, y: c.y + 0.30 * s))
            crack.lineWidth = 1.1; crack.lineJoinStyle = .round
            NSColor(white: 0.55, alpha: 0.9).setStroke(); crack.stroke()
            return
        }
        let fill = CGFloat(e.phase == .title ? 1 : e.shownHealth(at: t))
        red.withAlphaComponent(0.12).setFill(); path.fill()
        let top = c.y - 0.34 * s, bottom = c.y + 0.45 * s
        let level = bottom - (bottom - top) * fill
        g.saveGState()
        path.addClip()
        red.withAlphaComponent(0.50).setFill()
        NSRect(x: c.x - s, y: level, width: 2 * s, height: bottom - level + 1).fill()
        g.restoreGState()
        // a missed beat flashes it dark
        var edge = red.withAlphaComponent(0.95)
        if let j = e.lastJudgement, j.kind == .miss, t - j.at < 0.3 { edge = NSColor(white: 0.85, alpha: 1) }
        path.lineWidth = 1.4
        edge.setStroke(); path.stroke()
    }

    /// The monitor cursor on the hit line: a thin I-beam. It lights up while a beat's spike is inside the PERFECT window.
    private static func drawCursor(_ e: HeartbeatEngine, height h: CGFloat, glow: Bool) {
        let top: CGFloat = 8, bottom = h - 1.5
        if !glow {
            NSColor.white.withAlphaComponent(e.phase == .flatline ? 0.12 : 0.22).setFill()
            NSRect(x: hitX - 0.5, y: top, width: 1, height: bottom - top).fill()
            return
        }
        var near: CGFloat = 0
        if e.phase == .playing {
            for b in e.beats where b.isNote && abs(b.time - e.t) < HeartbeatEngine.perfectWindow {
                near = max(near, 1 - CGFloat(abs(b.time - e.t) / HeartbeatEngine.perfectWindow))
            }
        }
        let a = 0.45 + 0.55 * near
        let color = NSColor.white.withAlphaComponent(e.phase == .flatline ? 0.25 : a)
        color.setFill()
        for y in [top, bottom - 1] {
            NSRect(x: hitX - 3.5, y: y, width: 7, height: 1).fill()          // the caps of the I-beam
        }
        if near > 0 {
            NSColor.white.withAlphaComponent(0.5 * near).setFill()
            NSRect(x: hitX - 0.5, y: top, width: 1, height: bottom - top).fill()
        }
    }

    // MARK: Words on the strip

    /// "BPM 90", "ARRHYTHMIA": annotations riding the strip just after the first beat of their section, so the change
    /// is seen coming; they fade out before they reach the line (the HR readout takes over there).
    private static func drawTags(_ e: HeartbeatEngine, width w: CGFloat) {
        guard e.phase == .playing else { return }
        for s in e.sections {
            guard let tag = s.tag else { continue }
            let x0 = x(of: s.start, e) + 7
            let width = (tag as NSString).size(withAttributes: [.font: tagFont]).width + 7
            guard x0 < traceRight(w) - 4, x0 + width > hitX else { continue }
            let alpha = max(0, min(1, (x0 - (hitX + 14)) / 30))
            guard alpha > 0.01 else { continue }
            let color = s.style == .afib ? amber : green
            let r = NSRect(x: x0, y: 1, width: width, height: 7.8)
            let pill = NSBezierPath(roundedRect: r, xRadius: 2.5, yRadius: 2.5)
            NSColor.black.withAlphaComponent(0.8 * alpha).setFill(); pill.fill()
            color.withAlphaComponent(0.85 * alpha).setStroke(); pill.lineWidth = 0.8; pill.stroke()
            text(tag, font: tagFont, color: color.withAlphaComponent(alpha), x: x0 + 3.5, capTop: 2.9)
        }
    }

    /// PERFECT / GOOD / MISS above the line: pops in, rises a little, fades.
    private static func drawPop(_ e: HeartbeatEngine) {
        guard let j = e.lastJudgement else { return }
        let age = e.t - j.at
        guard age >= 0, age < 0.5 else { return }
        let (word, color): (String, NSColor) = {
            switch j.kind {
            case .perfect: return ("PERFECT", gold)
            case .good: return ("GOOD", green)
            case .miss: return ("MISS", NSColor(srgbRed: 1.0, green: 0.30, blue: 0.32, alpha: 1))
            }
        }()
        let alpha = CGFloat(min(1, max(0, (0.5 - age) / 0.2)))
        let pop = 1 + 0.25 * CGFloat(max(0, 1 - age / 0.08))
        let rise = 0.6 * CGFloat(min(1, age / 0.4))
        let w = (word as NSString).size(withAttributes: [.font: popFont]).width
        let cx = max(hitX, backWidth + 4 + w / 2 * pop)
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.translateBy(x: cx, y: 4.9 - rise)                       // the cap's middle: clear of the top edge at full pop
        g.scaleBy(x: pop, y: pop)
        text(word, font: popFont, color: color.withAlphaComponent(alpha), x: 0, capTop: -popFont.capHeight / 2, align: 0.5, halo: 0.9 * alpha)
        g.restoreGState()
    }

    /// The count-in: "3", "2", "1" as each count beat crosses the line, and a hint the first time.
    private static func drawCountIn(_ e: HeartbeatEngine, width w: CGFloat) {
        let t = e.t
        guard t < HeartbeatEngine.firstNote - 0.15 else { return }
        let right = traceRight(w)
        let hintAlpha = CGFloat(min(1, t / 0.3, (HeartbeatEngine.firstNote - 0.15 - t) / 0.4))
        text("tap as each spike reaches the heart", font: hintFont, color: NSColor.white.withAlphaComponent(0.8 * hintAlpha),
             x: (hitX + 60 + right) / 2, capTop: 10.5, align: 0.5, halo: 0.9 * hintAlpha)
        guard let b = e.beats.last(where: { if case .count = $0.kind { return $0.time <= t } else { return false } }),
              case .count(let n) = b.kind else { return }
        let age = t - b.time
        let alpha = CGFloat(min(1, max(0, (0.95 - age) / 0.35)))
        guard alpha > 0, let g = NSGraphicsContext.current?.cgContext else { return }
        let pop = 1 + 0.35 * CGFloat(max(0, 1 - age / 0.12))
        g.saveGState()
        g.translateBy(x: hitX + 27, y: 15)
        g.scaleBy(x: pop, y: pop)
        text("\(n)", font: countFont, color: NSColor.white.withAlphaComponent(alpha), x: 0, capTop: -6.2, align: 0.5, halo: 0.9 * alpha)
        g.restoreGState()
    }

    // MARK: The screens

    private static func traceMid(_ w: CGFloat) -> CGFloat { (hitX + 16 + traceRight(w)) / 2 }

    private static func drawTitle(_ e: HeartbeatEngine, width w: CGFloat) {
        text("🫀 Heartbeat — tap on the beat", font: titleFont, color: .white, x: traceMid(w), capTop: 10.4, align: 0.5, halo: 0.95)
    }

    /// The strip goes flat with a red alarm and a long beeeep, then "Clear!" asks for another go.
    private static func drawAlarm(_ e: HeartbeatEngine, width w: CGFloat, height h: CGFloat) {
        let ft = e.sinceEnd
        guard ft < 1.2, Int(ft * 5) % 2 == 0 else { return }
        let r = NSRect(x: backWidth + 2, y: 0.5, width: traceRight(w) - backWidth - 2, height: h - 1)
        let p = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)
        red.withAlphaComponent(0.16).setFill(); p.fill()
        red.withAlphaComponent(0.7).setStroke(); p.lineWidth = 1; p.stroke()
    }

    private static func drawFlatline(_ e: HeartbeatEngine, width w: CGFloat) {
        let ft = e.sinceEnd
        let beepAlpha = CGFloat(min(1, max(0, (1.25 - ft) / 0.25)))
        if beepAlpha > 0 {
            let n = 3 + Int(min(1, ft / 1.0) * 13)
            text("b" + String(repeating: "e", count: n) + "p", font: hintFont, color: red.withAlphaComponent(beepAlpha),
                 x: hitX + 18, capTop: 10.5, halo: 0.9 * beepAlpha, kern: 1.2)
        }
        guard ft >= 1.0 else { return }
        let fade = CGFloat(min(1, (ft - 1.0) / 0.3))
        let charge = CGFloat(min(1, (ft - 1.0) / 0.5))
        let color = NSColor.white.blended(withFraction: charge, of: amber) ?? amber
        let word = "⚡ Clear!", hint = "tap to try again"
        let ww = (word as NSString).size(withAttributes: [.font: bigFont]).width
        let hw = (hint as NSString).size(withAttributes: [.font: hintFont]).width
        let x0 = traceMid(w) - (ww + 8 + hw) / 2
        text(word, font: bigFont, color: color.withAlphaComponent(fade), x: x0, capTop: 9.2, halo: 0.95 * fade)
        text(hint, font: hintFont, color: NSColor.white.withAlphaComponent(0.75 * fade), x: x0 + ww + 8, capTop: 12.3, halo: 0.9 * fade)
    }

    private static func drawDischarged(_ e: HeartbeatEngine, width w: CGFloat) {
        let dt = e.sinceEnd
        let fade = CGFloat(min(1, dt / 0.25))
        let word = "Discharged home! 💚", hint = "tap to play again"
        let ww = (word as NSString).size(withAttributes: [.font: titleFont]).width
        let hw = (hint as NSString).size(withAttributes: [.font: hintFont]).width
        let x0 = traceMid(w) - (ww + 8 + hw) / 2
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let pop = 1 + 0.18 * CGFloat(max(0, 1 - dt / 0.2))
        g.saveGState()
        g.translateBy(x: x0 + ww / 2, y: 15); g.scaleBy(x: pop, y: pop); g.translateBy(x: -(x0 + ww / 2), y: -15)
        g.setAlpha(fade)
        text(word, font: titleFont, color: .white, x: x0, capTop: 10.4, halo: 0.95)
        g.restoreGState()
        let hintAlpha = CGFloat(min(1, max(0, (dt - 0.6) / 0.3)))
        if hintAlpha > 0 {
            text(hint, font: hintFont, color: NSColor.white.withAlphaComponent(0.75 * hintAlpha), x: x0 + ww + 8, capTop: 12.3, halo: 0.9 * hintAlpha)
        }
        // confetti from both ends of the line (computed for this moment from where it was thrown: no state)
        let s = CGFloat(dt)
        var pieces: [ConfettiPiece] = []
        for (n, var p) in e.celebration.enumerated() {
            let from = CGPoint(x: n % 2 == 0 ? x0 + 6 : x0 + ww - 6, y: 9)
            p.x = from.x + p.x + p.vx * s
            p.y = from.y + p.y + p.vy * s + 35 * s * s
            p.rot += p.vrot * s
            p.age = s
            if p.age < 1.9 && p.y < 44 { pieces.append(p) }
        }
        MascotArt.drawConfetti(pieces)
    }

    // MARK: The numbers

    private static func heartRate(_ e: HeartbeatEngine) -> (String, NSColor) {
        switch e.phase {
        case .title: return ("60", green)
        case .flatline: return ("0", red)
        case .discharged: return ("72", green)
        case .playing:
            let i = e.sectionAtLine
            guard i >= 0 else { return ("60", green) }
            let s = e.sections[i]
            return ("\(s.bpm)", s.style == .afib ? amber : green)
        }
    }

    private static func drawPanel(_ e: HeartbeatEngine, width w: CGFloat, height h: CGFloat) {
        let x0 = w - panelWidth
        NSColor.white.withAlphaComponent(0.13).setFill()
        NSRect(x: x0, y: 4, width: 1, height: h - 8).fill()
        // HR, like the monitor's own: it changes (and pops) as each new tempo's first beat reaches the line
        let (hr, color) = heartRate(e)
        text("HR", font: labelFont, color: color.withAlphaComponent(0.75), x: x0 + 7, capTop: 3.2)
        var pop: CGFloat = 1
        if e.phase == .playing, e.sectionAtLine >= 0 {
            let age = e.t - e.sections[e.sectionAtLine].start
            pop += 0.25 * CGFloat(max(0, 1 - age / 0.25))
        }
        if let g = NSGraphicsContext.current?.cgContext {
            g.saveGState()
            g.translateBy(x: x0 + 7, y: 21); g.scaleBy(x: pop, y: pop); g.translateBy(x: -(x0 + 7), y: -21)
            text(hr, font: hrFont, color: color, x: x0 + 7, capTop: 10.2)
            g.restoreGState()
        }
        let right = w - 6
        switch e.phase {
        case .title:
            text("BEST", font: labelFont, color: NSColor.white.withAlphaComponent(0.55), x: right, capTop: 3.2, align: 1)
            text(e.best > 0 ? grouped(e.best) : "—", font: scoreFont, color: NSColor.white.withAlphaComponent(0.9), x: right, capTop: 12, align: 1)
        case .playing:
            text(grouped(e.score), font: scoreFont, color: .white, x: right, capTop: 4, align: 1)
            if e.combo > 0 {
                let cw = text("\(e.combo)", font: comboFont, color: NSColor.white.withAlphaComponent(0.75), x: right, capTop: 18.5, align: 1)
                if e.multiplier > 1 { text("×\(e.multiplier)", font: comboFont, color: gold, x: right - cw - 4, capTop: 18.5, align: 1) }
            }
        case .flatline, .discharged:
            text(grouped(e.score), font: scoreFont, color: .white, x: right, capTop: 4, align: 1)
            if e.newBest {
                let tw = text("NEW BEST", font: labelFont, color: gold, x: right, capTop: 19, align: 1)
                let age = CGFloat(e.sinceEnd)
                MascotArt.drawSparkles(age: age - 0.25, feet: CGPoint(x: right - tw / 2, y: 26), scale: 0.8)
                MascotArt.drawSparkles(age: age - 0.75, feet: CGPoint(x: right - tw / 2 - 6, y: 25), scale: 0.7)
            } else {
                text("BEST \(grouped(e.best))", font: labelFont, color: NSColor.white.withAlphaComponent(0.55), x: right, capTop: 19, align: 1)
            }
        }
    }

    /// The back button: a chevron in a dark pill, the first 28 pt.
    private static func drawBack(height h: CGFloat) {
        let r = NSRect(x: 2.5, y: 4, width: backWidth - 5, height: h - 8)
        let pill = NSBezierPath(roundedRect: r, xRadius: 7, yRadius: 7)
        NSColor(white: 0.22, alpha: 1).setFill(); pill.fill()
        let c = NSBezierPath()
        c.move(to: NSPoint(x: r.midX + 2.2, y: r.midY - 5))
        c.line(to: NSPoint(x: r.midX - 2.8, y: r.midY))
        c.line(to: NSPoint(x: r.midX + 2.2, y: r.midY + 5))
        c.lineWidth = 2.1; c.lineCapStyle = .round; c.lineJoinStyle = .round
        NSColor.white.withAlphaComponent(0.9).setStroke(); c.stroke()
    }

    // MARK: Helpers

    /// `s` with its cap top at `capTop` (top-down), aligned at x by `align` (0 left, 0.5 centre, 1 right), with an
    /// optional black halo so it reads over the trace. Returns its width.
    @discardableResult
    static func text(_ s: String, font: NSFont, color: NSColor, x: CGFloat, capTop: CGFloat, align: CGFloat = 0,
                     halo: CGFloat = 0, kern: CGFloat = 0) -> CGFloat {
        var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if kern != 0 { attrs[.kern] = kern }
        let ns = s as NSString
        let w = ns.size(withAttributes: attrs).width
        let p = NSPoint(x: x - w * align, y: capTop - (font.ascender - font.capHeight))
        if halo > 0.01 {
            var outline = attrs
            outline[.foregroundColor] = nil
            outline[.strokeColor] = NSColor.black.withAlphaComponent(halo)
            outline[.strokeWidth] = 16                                   // positive = outline only: the halo
            ns.draw(at: p, withAttributes: outline)
        }
        ns.draw(at: p, withAttributes: attrs)
        return w
    }

    static func grouped(_ n: Int) -> String {
        let s = String(n)
        var out = ""
        for (i, c) in s.enumerated() {
            if i > 0 && (s.count - i) % 3 == 0 { out.append(",") }
            out.append(c)
        }
        return out
    }
}

// MARK: - The view on the bar

/// The game, full bar. An NSButton because a plain NSView never receives Touch Bar taps; the button's action fires on
/// the RELEASE of a touch, and the touch's position comes from NSApp.currentEvent inside it.
final class HeartbeatView: NSButton {

    static let bestKey = "game.heartbeat.best"
    /// Optional override of the release compensation, in ms (defaults write ... game.heartbeat.compensationMs -int 110).
    static let compensationKey = "game.heartbeat.compensationMs"
    /// The full bar on her Mac (1004 pt) less the system's margins; it works from 572 pt up and lays out from its bounds.
    static let preferredWidth: CGFloat = 988
    static let minimumWidth: CGFloat = 572
    static let height: CGFloat = 30

    let engine = HeartbeatEngine()
    private(set) var defaults: UserDefaults = .standard

    /// Back to the game menu: a tap on the back button (the first 28 pt), at any time. A song in progress is dropped and
    /// the view is left on its title screen.
    var onExit: (() -> Void)?
    /// Every tap, anywhere (so the app's idle clock knows she is there).
    var onTouch: (() -> Void)?
    /// A haptic cue for the trackpad: true firm (a new tempo's first beat, the flatline, the discharge), false light
    /// (every other beat as it reaches the line). The Touch Bar has no haptics of its own.
    var onHaptic: ((Bool) -> Void)?
    /// The clock and the log (the preview replaces both).
    var now: () -> CFTimeInterval = { CACurrentMediaTime() }
    var log: (String) -> Void = { Log.write($0) }
    var random: () -> Double {
        get { engine.random }
        set { engine.random = newValue }
    }

    /// True while the view is not on screen: no timers at all, and a song in progress is dropped (back to the title).
    var paused = false {
        didSet {
            guard paused != oldValue else { return }
            if paused {
                if engine.phase == .playing { abandon("bar put away") }
                engine.finishOutro()
            }
            updateTimer()
            needsDisplay = true
        }
    }

    private var timer: Timer?
    private var startedAt: CFTimeInterval = 0
    private var eventDelays: [Double] = []
    /// Every frame drawn since the view was made: on the real bar, the proof it is on screen (an item too wide for the
    /// bar is silently left out and draws nothing). The end-of-song log line says how many were drawn during the song.
    private(set) var framesDrawn = 0
    private var framesAtStart = 0

    /// Whether a frame clock is running (the preview checks it is not, whenever nothing moves).
    var isTicking: Bool { timer != nil }
    var tickInterval: TimeInterval? { timer?.timeInterval }

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: Self.height) }

    convenience init(defaults: UserDefaults = .standard) {
        self.init(frame: NSRect(x: 0, y: 0, width: HeartbeatView.preferredWidth, height: HeartbeatView.height))
        self.defaults = defaults
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
        engine.best = defaults.integer(forKey: Self.bestKey)
        let ms = defaults.double(forKey: Self.compensationKey)
        if ms > 0 && ms <= 250 { engine.compensation = ms / 1000 }
    }

    deinit { timer?.invalidate() }

    // MARK: Input

    /// The button's action: the touch has just ended. Its position and timestamp are in the current event.
    @objc private func tapped() {
        let e = NSApp.currentEvent
        let delay = Self.eventDelay(e)
        handleTap(x: Self.x(of: e, in: self), at: now() - delay, delay: delay)
    }

    /// One tap, released at `time` on the view's clock (internal: the preview plays songs through it).
    func handleTap(x: CGFloat?, at time: CFTimeInterval, delay: Double = 0) {
        onTouch?()
        if let x, x < HeartbeatArt.backWidth {
            if engine.phase == .playing { abandon("back button") } else { engine.reset() }   // back in: the title screen
            updateTimer()
            needsDisplay = true
            onExit?()
            return
        }
        guard !paused else { return }
        switch engine.phase {
        case .title:
            startSong(at: time)
        case .playing:
            eventDelays.append(delay)
            handle(engine.tap(releasedAt: time - startedAt))
        case .flatline, .discharged:
            if engine.canRestart(at: time - startedAt) { startSong(at: time) }
        }
        updateTimer()
        needsDisplay = true
    }

    /// Where along the bar the event happened (nil if it does not say).
    static func x(of event: NSEvent?, in view: NSView) -> CGFloat? {
        guard let e = event else { return nil }
        switch e.type {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged:
            guard e.window != nil, e.window === view.window else { return nil }
            return view.convert(e.locationInWindow, from: nil).x
        case .directTouch:
            return e.allTouches().first.map { $0.location(in: view).x }
        default:
            return nil
        }
    }

    /// How long ago the event happened (the main thread may have been busy drawing): 0 if unknown or implausible.
    private static func eventDelay(_ e: NSEvent?) -> Double {
        guard let e, e.timestamp > 0 else { return 0 }
        let d = ProcessInfo.processInfo.systemUptime - e.timestamp
        return d > 0 && d < 0.1 ? d : 0
    }

    // MARK: The song

    private func startSong(at time: CFTimeInterval) {
        startedAt = time
        engine.start()
        framesAtStart = framesDrawn
        eventDelays = []
        log("heartbeat: start (best \(engine.best), compensation \(Int((engine.compensation * 1000).rounded())) ms, \(Int(bounds.width)) pt)")
        updateTimer()
    }

    private func abandon(_ why: String) {
        log(String(format: "heartbeat: left at %.1f s (%@), score %d", engine.t, why, engine.score))
        engine.reset()
    }

    /// Advance to the clock's time (the timer calls it 60 times a second while a song plays; the preview calls it).
    func tick() {
        guard !paused, engine.phase != .title else { updateTimer(); return }
        handle(engine.advance(to: now() - startedAt))
        needsDisplay = true
        updateTimer()
    }

    private func handle(_ events: [HeartbeatEngine.Event]) {
        for ev in events {
            switch ev {
            case .beat(let firm):
                onHaptic?(firm)
            case .flatline, .discharged:
                onHaptic?(true)
                if engine.newBest { defaults.set(engine.best, forKey: Self.bestKey) }
                log(summary(ev == .flatline ? "flatline" : "discharged"))
            case .judged:
                break
            }
        }
    }

    /// The end-of-song line. "release lag" is what the compensation should be: the average time from the beat to the
    /// release that answered it, over this song's taps (equal to the compensation plus the mean error).
    private func summary(_ how: String) -> String {
        let e = engine
        var s = String(format: "heartbeat: %@ at %.1f s, score %d%@ (best %d); %d perfect, %d good, %d miss (%d on dropped beats, %d off the beat), max combo %d",
                       how, e.endTime, e.score, e.newBest ? " NEW BEST" : "", e.best, e.perfects, e.goods, e.misses,
                       e.droppedTaps, e.strayTaps, e.maxCombo)
        let errs = e.tapErrors
        if !errs.isEmpty {
            let mean = errs.reduce(0, +) / Double(errs.count)
            let sd = sqrt(errs.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(errs.count))
            let delay = eventDelays.isEmpty ? 0 : eventDelays.reduce(0, +) / Double(eventDelays.count)
            s += String(format: "; timing: release lag %.0f ms (mean error %+.0f ms, sd %.0f ms, n %d) at compensation %.0f ms, event delay %.0f ms",
                        (mean + e.compensation) * 1000, mean * 1000, sd * 1000, errs.count, e.compensation * 1000, delay * 1000)
        }
        return s + "; \(framesDrawn - framesAtStart) frames at \(Int(bounds.width)) pt"
    }

    // MARK: Clock

    /// 60 fps while a song plays (and while its ending animates); nothing at all otherwise.
    private func updateTimer() {
        let want = !paused && engine.needsFrames
        if want && timer == nil {
            // .common modes: a default-mode timer freezes while a touch is being tracked
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !want, let t = timer {
            t.invalidate()
            timer = nil
        }
    }

    // MARK: Draw

    /// The bar is TOP-DOWN. Whatever the host does, draw in that space.
    override func draw(_ dirty: NSRect) {
        framesDrawn += 1
        guard let host = NSGraphicsContext.current else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if !host.isFlipped {
            let cg = host.cgContext
            cg.translateBy(x: 0, y: bounds.minY + bounds.maxY)
            cg.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        }
        HeartbeatArt.draw(engine, in: bounds)
    }

    /// The app may widen the bar right after it appears (572 -> ~988 pt). Nothing in the game depends on the width (the
    /// engine works in song time; the picture is laid out from the bounds every frame), so a new size only needs a
    /// redraw, on the title screen or mid-song alike.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }
}
