import Cocoa

// ===========================================================================
// The piano (full bar, from the Explore menu): the whole bar is a keyboard. C3-C6 on her bar (22 white keys of 38 pt),
// fewer octaves on a narrower one. Tap a key and it sounds (a piano tone made in code, PianoSynth.swift), glows warm
// and sends a little note floating up; the mug at the right end bobs along. A song chip beside the ‹ plays demos with
// the keys lighting up (Fayrouz's Ya Ana Ya Ana on Mozart's 40th, Zourouni, Ala Dal'ouna, Lamma Bada, Salma Ya Salama,
// Ala Rozana, Wa Habibi, the national anthem, a dabke in maqam Hijaz, Twinkle, Ode to Joy, Frère Jacques), its name on
// the chip while it plays; each tap on the chip plays the next song, and a key stops the demo.
//
//   PianoKeyboard    the layout: a width in, rectangles and the key under any x out (pure)
//   PianoSong        the demos (pure data)
//   PianoTapTracker  one tap = one note, whichever way the bar delivers it (pure)
//   PianoScene       what is lit and floating, at a time (pure: no clock of its own)
//   PianoArt         pure drawing
//   PianoView        the NSButton: taps in, sound out; a 60 fps clock only while something moves
//
// Taps. On the real bar a button's action fires on RELEASE, 50-150 ms after the finger lands, with the position in the
// current event; mouseDown never comes. For a piano that delay matters, so the view also asks for the touches
// themselves (allowedTouchTypes .direct, touchesBegan): if they arrive, a key sounds the instant the finger lands and
// the release that follows is recognised as the same tap. Nobody knows yet whether touches reach a view on her bar
// (the log says which: "piano: touch-down input works" or "piano: release-only input"); the release path stands on
// its own. Only x is reliable, so the key under x is the one whose TOP is there: a black key's column plays the black
// key (its column is as wide as a D's, G's or A's: the fairest split), anywhere else the white key.
//
// Everything is drawn TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

// MARK: - The layout

struct PianoKeyboard {

    enum Zone: Equatable { case back, chip, key(Int), mug }

    static let height: CGFloat = 30
    static let backWidth: CGFloat = 28
    static let mugWidth: CGFloat = 30
    /// A black key's width (and tap column) as a share of a white key's. Half would make every target equal (a black
    /// key and the white column between two black keys); a hair more looks like a piano and costs the whites ~1 pt.
    static let blackShare: CGFloat = 0.52
    static let felt: CGFloat = 1.5
    /// Black keys reach this far down: 60% of the bar.
    static let blackBottom: CGFloat = 18.5
    /// The white keys must be at least this wide; the widest range that allows it is shown.
    static let minWhite: CGFloat = 28
    static let ranges: [(low: Int, high: Int)] = [(48, 84), (53, 84), (60, 84), (60, 79)]     // C3-C6, F3-C6, C4-C6, C4-G5

    static let chipFont = NSFont.systemFont(ofSize: 8.5, weight: .semibold)
    /// A name too long for one line goes on two, a little smaller.
    static let chipFontTwoLines = NSFont.systemFont(ofSize: 8, weight: .semibold)
    static let chipLineHeight: CGFloat = 9
    /// The widest a line of the name may be: the chip (its icon, its name, its margins) must stay within 86 pt, or the
    /// keys on her bar would lose their 38 pt (988 pt: the ‹, the chip and 22 white keys of 38 pt, then the mug).
    static let chipTextLimit: CGFloat = 64
    static let chipWidthLimit: CGFloat = 86

    /// How the chip writes a name: one line if it fits, else two, broken at the first space that lets both lines fit
    /// (a title reads best with its first word on top: "Salma / Ya Salama", "Koullouna / lil Watan").
    static func chipLines(_ name: String) -> (lines: [String], font: NSFont) {
        if let known = chipLinesMade[name] { return known }          // the chip is drawn every frame: measure once
        let made = breakName(name)
        chipLinesMade[name] = made
        return made
    }
    private static var chipLinesMade: [String: (lines: [String], font: NSFont)] = [:]

    private static func breakName(_ name: String) -> (lines: [String], font: NSFont) {
        func width(_ s: String, _ f: NSFont) -> CGFloat { (s as NSString).size(withAttributes: [.font: f]).width }
        if width(name, chipFont) <= chipTextLimit { return ([name], chipFont) }
        let words = name.split(separator: " ").map(String.init)
        guard words.count > 1 else { return ([name], chipFontTwoLines) }
        func longer(_ k: Int) -> CGFloat {
            max(width(words[..<k].joined(separator: " "), chipFontTwoLines), width(words[k...].joined(separator: " "), chipFontTwoLines))
        }
        let k = (1..<words.count).first { longer($0) <= chipTextLimit } ?? (1..<words.count).min { longer($0) < longer($1) }!
        return ([words[..<k].joined(separator: " "), words[k...].joined(separator: " ")], chipFontTwoLines)
    }

    /// Wide enough for the widest line of any song's name, so the chip never changes size.
    static let chipWidth: CGFloat = {
        let w = PianoSong.all.map { song -> CGFloat in
            let c = chipLines(song.name)
            return c.lines.map { ($0 as NSString).size(withAttributes: [.font: c.font]).width }.max() ?? 0
        }.max() ?? 50
        return min(chipWidthLimit, (w + 22).rounded(.up))
    }()

    let width: CGFloat
    let chip: NSRect
    /// The white keys' span (all of the tappable keyboard).
    let keys: NSRect
    /// The mug's corner at the right end.
    let mug: NSRect
    let low: Int
    let high: Int
    /// The white keys, left to right (MIDI numbers).
    let whites: [Int]
    let whiteWidth: CGFloat
    let blackWidth: CGFloat

    init(width w: CGFloat) {
        width = w
        chip = NSRect(x: Self.backWidth + 2, y: 3, width: Self.chipWidth, height: 24)
        let left = chip.maxX + 4, right = w - Self.mugWidth - 2
        var pick = Self.ranges.last!
        for r in Self.ranges where (right - left) / CGFloat(Self.whiteCount(r.low, r.high)) >= Self.minWhite { pick = r; break }
        low = pick.low; high = pick.high
        whites = (low...high).filter { !Self.isBlack($0) }
        // whole half-points, so every edge sits on a pixel at 2x; what is left over goes evenly to both sides
        let ww = max(8, ((right - left) / CGFloat(whites.count) * 2).rounded(.down) / 2)
        whiteWidth = ww
        blackWidth = (ww * Self.blackShare * 2).rounded() / 2
        let spare = (right - left) - ww * CGFloat(whites.count)
        keys = NSRect(x: left + ((spare / 2) * 2).rounded(.down) / 2, y: 0, width: ww * CGFloat(whites.count), height: Self.height)
        mug = NSRect(x: w - Self.mugWidth, y: 0, width: Self.mugWidth, height: Self.height)
    }

    static func isBlack(_ m: Int) -> Bool { [1, 3, 6, 8, 10].contains(((m % 12) + 12) % 12) }
    static func whiteCount(_ lo: Int, _ hi: Int) -> Int { (lo...hi).filter { !isBlack($0) }.count }
    /// A white key with a black key just above it (C, D, F, G, A).
    static func hasSharp(_ m: Int) -> Bool { [0, 2, 5, 7, 9].contains(((m % 12) + 12) % 12) }

    static let names = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "G♯", "A", "B♭", "B"]
    static func name(_ m: Int) -> String { names[((m % 12) + 12) % 12] + "\(m / 12 - 1)" }
    var rangeName: String { "\(Self.name(low))-\(Self.name(high))" }

    var blacks: [Int] { (low...high).filter { Self.isBlack($0) } }
    func contains(_ m: Int) -> Bool { m >= low && m <= high }

    /// White key i's slot (the drawing leaves a 1 pt gap between keys).
    func whiteRect(_ i: Int) -> NSRect {
        NSRect(x: keys.minX + CGFloat(i) * whiteWidth, y: 0, width: whiteWidth, height: Self.height)
    }

    /// A black key's rectangle (centred on the line between its two white keys).
    func blackRect(_ m: Int) -> NSRect? {
        guard Self.isBlack(m), let i = whites.firstIndex(of: m - 1), i + 1 < whites.count else { return nil }
        let line = keys.minX + CGFloat(i + 1) * whiteWidth
        return NSRect(x: line - blackWidth / 2, y: 0, width: blackWidth, height: Self.blackBottom)
    }

    /// Where a key's note floats up from, along the bar.
    func centerX(_ m: Int) -> CGFloat {
        if let r = blackRect(m) { return r.midX }
        if let i = whites.firstIndex(of: m) { return whiteRect(i).midX }
        return keys.midX
    }

    /// The x range that plays key m (its tap column): a black key's own width; a white key's top between its black
    /// neighbours (the first and last white keys also own the gaps beside the keyboard).
    func column(_ m: Int) -> ClosedRange<CGFloat>? {
        if let r = blackRect(m) { return r.minX...r.maxX }
        guard let i = whites.firstIndex(of: m) else { return nil }
        let r = whiteRect(i)
        let lo = i > 0 && Self.hasSharp(whites[i - 1]) ? r.minX + blackWidth / 2 : r.minX
        let hi = i + 1 < whites.count && Self.hasSharp(m) ? r.maxX - blackWidth / 2 : r.maxX
        return lo...hi
    }

    /// The key a tap at x plays (x is clamped onto the keyboard).
    func key(at x: CGFloat) -> Int {
        let u = min(max((x - keys.minX) / whiteWidth, 0), CGFloat(whites.count) - 0.0001)
        let i = Int(u.rounded(.down))
        let into = (u - CGFloat(i)) * whiteWidth                       // points into white key i
        let half = blackWidth / 2
        if into >= whiteWidth - half, i + 1 < whites.count, Self.hasSharp(whites[i]) { return whites[i] + 1 }
        if into < half, i > 0, Self.hasSharp(whites[i - 1]) { return whites[i - 1] + 1 }
        return whites[i]
    }

    /// What a tap at x is for: the ‹ (its 28 pt), the song chip, a key, or the mug in its corner. The gaps between
    /// them go to the nearer neighbour.
    func zone(at x: CGFloat) -> Zone {
        if x < Self.backWidth { return .back }
        if x < (chip.maxX + keys.minX) / 2 { return .chip }
        if x >= (keys.maxX + mug.minX) / 2 { return .mug }
        return .key(key(at: x))
    }
}

// MARK: - The demos

struct PianoSong {
    struct Note: Equatable {
        var t: Double            // seconds from the start
        var midi: Int
        var length: Double       // seconds held
        var velocity: Float
    }

    let name: String
    /// Who made it (for the record and the log; the chip shows only the name).
    let credit: String
    /// True: reconstructed from memory, without a score to check it against. The maqam (or key) and the metre are
    /// right; the tune itself wants Ahmad's ear before it is trusted (bash tools/preview.sh piano renders it to a .wav).
    let reconstructed: Bool
    /// Seconds a beat, beats a bar, and the beats before the first bar line (a pickup).
    let beat: Double
    let bar: Double
    let pickup: Double
    let notes: [Note]
    /// What a written score could not read, and the bar lines (|) that did not fall on a bar's end (the rhythm does not
    /// add up there): both empty for every song (the harness checks).
    let problems: [String]
    let misplacedBars: [Int]
    var length: Double { notes.map { $0.t + $0.length }.max() ?? 0 }
    /// The felt pulse (the chip's note bobs to it): a beat, doubled until it is no faster than 0.4 s.
    var pulse: Double { var p = beat; while p < 0.4 { p *= 2 }; return p }

    /// From (pitches, beats) steps at `beat` seconds a beat: no pitch is a rest, several are a chord. The first beat of
    /// every `bar` beats is a little louder.
    init(_ name: String, by credit: String = "", reconstructed: Bool = false, beat: Double, bar: Double = 4,
         pickup: Double = 0, _ steps: [([Int], Double)]) {
        self.name = name
        self.credit = credit
        self.reconstructed = reconstructed
        self.beat = beat
        self.bar = bar
        self.pickup = pickup
        var t = 0.0, beats = 0.0
        var out: [Note] = []
        for (pitches, n) in steps {
            let into = ((beats - pickup).truncatingRemainder(dividingBy: bar) + bar).truncatingRemainder(dividingBy: bar)
            let strong = into < 0.01 || bar - into < 0.01
            for p in pitches {
                out.append(Note(t: t, midi: p, length: n * beat * 0.92, velocity: pitches.count > 1 ? 0.85 : (strong ? 0.8 : 0.66)))
            }
            t += n * beat
            beats += n
        }
        notes = out
        problems = []
        misplacedBars = []
    }

    /// From a written score: "Eb5/.5 D5/.5 | D5/1 r/1 D4+G4+Bb4/3 |". Each step is a pitch (C4 is middle C; b or # after
    /// the letter), a rest (r) or a chord (pitches joined by +), then / and its length in beats. A | is a bar line: it
    /// must fall where a bar ends (`pickup` beats in, then every `bar` beats), which proves the rhythm adds up.
    init(_ name: String, by credit: String, reconstructed: Bool = false, beat: Double, bar: Double = 4, pickup: Double = 0,
         score: String) {
        var steps: [([Int], Double)] = []
        var problems: [String] = [], misplaced: [Int] = []
        var beats = 0.0, barLine = 0
        for token in score.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }) {
            if token == "|" {
                barLine += 1
                let into = ((beats - pickup).truncatingRemainder(dividingBy: bar) + bar).truncatingRemainder(dividingBy: bar)
                if into > 0.001 && bar - into > 0.001 { misplaced.append(barLine) }
                continue
            }
            let parts = token.split(separator: "/")
            guard parts.count == 2, let n = Double(parts[1]), n > 0 else { problems.append(String(token)); continue }
            if parts[0] == "r" { steps.append(([], n)); beats += n; continue }
            let pitches = parts[0].split(separator: "+").map { Self.midi(String($0)) }
            guard !pitches.isEmpty, pitches.allSatisfy({ $0 != nil }) else { problems.append(String(token)); continue }
            steps.append((pitches.map { $0! }, n))
            beats += n
        }
        let s = PianoSong(name, by: credit, reconstructed: reconstructed, beat: beat, bar: bar, pickup: pickup, steps)
        self.name = s.name; self.credit = s.credit; self.reconstructed = s.reconstructed
        self.beat = beat; self.bar = bar; self.pickup = pickup
        self.notes = s.notes
        self.problems = problems
        self.misplacedBars = misplaced
    }

    /// "C4" is 60 (middle C), "Eb5" 75, "F#4" 66; nil if it is not a note.
    static func midi(_ s: String) -> Int? {
        var chars = Array(s)
        guard let letter = chars.first, let pc = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11][String(letter)] else { return nil }
        chars.removeFirst()
        var shift = 0
        while let c = chars.first, c == "b" || c == "#" { shift += c == "b" ? -1 : 1; chars.removeFirst() }
        guard let octave = Int(String(chars)), octave >= 0, octave <= 9 else { return nil }
        return 12 * (octave + 1) + pc + shift
    }

    private static let C4 = 60, D4 = 62, Eb4 = 63, E4 = 64, F4 = 65, Fs4 = 66, G4 = 67, A4 = 69, Bb4 = 70, C5 = 72, D5 = 74

    /// The reconstructed songs play too (Ahmad asked for them by name). false hides them from the chip until he has
    /// heard them and said they are right (the .wav files in the piano preview are for exactly that).
    static let playsReconstructed = true

    /// Every song the chip offers, in the order it offers them.
    static let all: [PianoSong] = library.filter { playsReconstructed || !$0.reconstructed }

    /// All public domain: traditional tunes, or composers who died long ago, or classical. Nothing by the Rahbani
    /// brothers or Ziad Rahbani (still under copyright): where Fayrouz sings one of these, only the old tune is here,
    /// never their arrangement. The keyboard always reaches C4-C6 (it is C3-C6 on her bar), so every note is in there.
    ///
    /// Ya Ana Ya Ana: Fayrouz's song on the theme of Mozart's Symphony No. 40 in G minor (1788): the theme's first two
    /// phrases exactly as Mozart wrote them for the violins (bars 1-9), twice, the second time closing on a G minor chord.
    /// Koullouna lil Watan: the Lebanese national anthem (music Wadih Sabra, 1925; he died in 1952). The notes follow a
    /// published transcription of the melody line by line (verse, then the refrain); its rhythm is not written down, so
    /// the march rhythm (a dotted pair, then the long syllable: "kul-lu-NA, lil-wa-TAN") is by ear.
    /// Reconstructed from memory (see `reconstructed`), each in its own maqam, approximated for a piano (a quarter-tone
    /// becomes the nearest key: in Bayati the second note is played as E): Zourouni (Sayed Darwish, 1921; maqam Ajam,
    /// here in G), Ala Dal'ouna (the Levantine dabke folk song: five notes, D to A), Lamma Bada Yatathanna (the Andalusian
    /// muwashshah: maqam Nahawand on G, the nawa, in the 10/8 sama'i thaqil, the voice coming in one eighth before the
    /// bar; a khana, then the dawr around B-flat, then home), Salma Ya Salama (Sayed Darwish, 1919; maqam Bayati on D), Ala Rozana (the
    /// Levantine folk song, maqam Ajam, in E-flat), Wa Habibi (the traditional Good Friday hymn, slow, maqam Kurd on D).
    /// And the first four: Twinkle (the 18th-century French tune), Beethoven's Ode to Joy (1824), the traditional Frère
    /// Jacques, and an original little dabke in maqam Hijaz (D Eb F# G A Bb C), the sound of a Lebanese wedding line,
    /// written for the piano (not a traditional tune), ending on a stomp.
    static let library: [PianoSong] = [
        PianoSong("Ya Ana Ya Ana", by: "Mozart, Symphony No. 40 (Fayrouz)", beat: 0.3, bar: 4, pickup: 1, score: """
            Eb5/.5 D5/.5 |
            D5/1 Eb5/.5 D5/.5 D5/1 Eb5/.5 D5/.5 | D5/1 Bb5/1 r/1 Bb5/.5 A5/.5 |
            G5/1 G5/.5 F5/.5 Eb5/1 Eb5/.5 D5/.5 | C5/1 C5/1 r/1 D5/.5 C5/.5 |
            C5/1 D5/.5 C5/.5 C5/1 D5/.5 C5/.5 | C5/1 A5/1 r/1 A5/.5 G5/.5 |
            F#5/1 F#5/.5 Eb5/.5 D5/1 D5/.5 C5/.5 | Bb4/1 Bb4/1 r/1 Eb5/.5 D5/.5 |
            D5/1 Eb5/.5 D5/.5 D5/1 Eb5/.5 D5/.5 | D5/1 Bb5/1 r/1 Bb5/.5 A5/.5 |
            G5/1 G5/.5 F5/.5 Eb5/1 Eb5/.5 D5/.5 | C5/1 C5/1 r/1 D5/.5 C5/.5 |
            C5/1 D5/.5 C5/.5 C5/1 D5/.5 C5/.5 | C5/1 A5/1 r/1 A5/.5 G5/.5 |
            F#5/1 F#5/.5 Eb5/.5 D5/1 D5/.5 C5/.5 | Bb4/1 D4+G4+Bb4/3 |
            """),
        PianoSong("Zourouni", by: "Sayed Darwish (Fayrouz)", reconstructed: true, beat: 0.38, bar: 2, score: """
            D5/1 E5/.5 D5/.5 | C5/.5 B4/.5 C5/.5 D5/.5 | B4/1 A4/1 |
            A4/.5 B4/.5 C5/1 | B4/.5 A4/.5 G4/.5 A4/.5 | B4/.5 A4/.5 G4/1 |
            D5/1 E5/.5 D5/.5 | C5/.5 B4/.5 C5/.5 D5/.5 | B4/1 A4/1 |
            A4/.5 B4/.5 C5/1 | B4/.5 A4/.5 G4/.5 A4/.5 | B4/.5 A4/.5 G4/1 | G4+B4+D5/2 |
            """),
        PianoSong("Ala Dal’ouna", by: "Levantine folk (dabke)", reconstructed: true, beat: 0.28, bar: 4, score: """
            A4/.5 A4/.5 G4/.5 F4/.5 G4/1 A4/1 | G4/.5 G4/.5 F4/.5 E4/.5 F4/1 G4/1 |
            F4/.5 G4/.5 A4/.5 G4/.5 F4/.5 E4/.5 F4/.5 G4/.5 | E4/.5 F4/.5 E4/.5 D4/.5 D4/2 |
            A4/.5 A4/.5 G4/.5 F4/.5 G4/1 A4/1 | G4/.5 G4/.5 F4/.5 E4/.5 F4/1 G4/1 |
            F4/.5 G4/.5 A4/.5 G4/.5 F4/.5 E4/.5 F4/.5 G4/.5 | E4/.5 F4/.5 E4/.5 D4/.5 D4+A4/2 |
            """),
        PianoSong("Lamma Bada", by: "Andalusian muwashshah (Fayrouz)", reconstructed: true, beat: 0.16, bar: 10, pickup: 1, score: """
            G4/1 |
            G4/2 A4/2 Bb4/3 A4/2 G4/1 | F#4/2 G4/5 r/2 G4/1 |
            Bb4/2 C5/2 D5/3 C5/2 Bb4/1 | A4/2 Bb4/5 r/2 D5/1 |
            D5/2 Eb5/2 D5/3 C5/2 Bb4/1 | A4/2 Bb4/1 C5/2 Bb4/2 A4/2 G4/1 |
            A4/2 G4/1 F#4/2 G4/2 A4/2 F#4/1 | G4/5 r/4 Bb4/1 |
            Bb4/2 Bb4/2 C5/3 Bb4/2 A4/1 | Bb4/2 C5/1 D5/2 C5/2 Bb4/2 A4/1 |
            G4/2 A4/2 Bb4/3 A4/2 G4/1 | F#4/2 G4/1 A4/2 F#4/2 G4+Bb4+D5/3 |
            """),
        PianoSong("Salma Ya Salama", by: "Sayed Darwish", reconstructed: true, beat: 0.26, bar: 2, score: """
            D5/.5 D5/.5 C5/.5 Bb4/.5 | A4/.5 Bb4/.5 C5/1 | Bb4/.5 C5/.5 Bb4/.5 A4/.5 | G4/.5 A4/.5 Bb4/1 |
            A4/.5 Bb4/.5 A4/.5 G4/.5 | F4/.5 G4/.5 A4/1 | G4/.5 F4/.5 E4/.5 F4/.5 | D4/2 |
            D5/.5 D5/.5 C5/.5 Bb4/.5 | A4/.5 Bb4/.5 C5/1 | Bb4/.5 C5/.5 Bb4/.5 A4/.5 | G4/.5 A4/.5 Bb4/1 |
            A4/.5 Bb4/.5 A4/.5 G4/.5 | F4/.5 G4/.5 A4/1 | G4/.5 F4/.5 E4/.5 F4/.5 | D4+A4/2 |
            """),
        PianoSong("Ala Rozana", by: "Levantine folk", reconstructed: true, beat: 0.3, bar: 2, score: """
            G4/.5 Ab4/.5 Bb4/.5 Bb4/.5 | Bb4/1 Ab4/.5 G4/.5 | Ab4/.5 Bb4/.5 C5/.5 Bb4/.5 | Ab4/1 G4/1 |
            G4/.5 Ab4/.5 Bb4/.5 Ab4/.5 | G4/.5 F4/.5 G4/1 | F4/.5 G4/.5 F4/.5 Eb4/.5 | F4/2 |
            Bb4/.5 Bb4/.5 C5/.5 D5/.5 | Eb5/1 D5/.5 C5/.5 | Bb4/.5 C5/.5 Bb4/.5 Ab4/.5 | G4/2 |
            Ab4/.5 G4/.5 F4/.5 G4/.5 | Ab4/.5 G4/.5 F4/.5 D4/.5 | Eb4/2 | Eb4+G4+Bb4/2 |
            """),
        PianoSong("Wa Habibi", by: "Good Friday hymn, traditional (Fayrouz)", reconstructed: true, beat: 0.5, bar: 4, score: """
            A4/1 Bb4/.5 A4/.5 G4/1 A4/1 | F4/.5 G4/.5 A4/1 G4/2 |
            G4/.5 A4/.5 Bb4/1 A4/.5 G4/.5 F4/1 | G4/.5 F4/.5 Eb4/1 D4/2 |
            D4/.5 Eb4/.5 F4/1 G4/1 A4/1 | Bb4/1 A4/.5 G4/.5 A4/2 |
            G4/.5 F4/.5 Eb4/1 F4/.5 Eb4/.5 D4/1 | D4/2 D4+A4/2 |
            """),
        PianoSong("Koullouna lil Watan", by: "Wadih Sabra, the national anthem", beat: 0.45, bar: 4, score: """
            G4/.75 G4/.25 C5/1 D5/.75 D5/.25 E5/1 | G4/.75 G4/.25 A4/1 B4/.75 B4/.25 C5/1 | r/.5 G4/.5 A4/.5 B4/.5 C5/2 |
            G4/.75 G4/.25 C5/1 D5/.75 D5/.25 E5/1 | G5/.75 F5/.25 E5/1 D5/.75 D5/.25 C5/1 | r/.5 G4/.5 A4/.5 B4/.5 C5/2 |
            E5/.75 F5/.25 G5/1 G5/.75 G5/.25 G5/.5 F5/.5 | E5/.75 F5/.25 G5/1 G5/.75 G5/.25 G5/1 |
            F5/.75 E5/.25 D5/1 D5/.75 D5/.25 D5/.5 C5/.5 | B4/.75 C5/.25 D5/1 D5/.75 D5/.25 D5/1 |
            G4/.75 G4/.25 E5/1 E5/.75 E5/.25 E5/1 | C5/.75 B4/.25 A4/1 A4/.75 A4/.25 A4/1 |
            F5/.75 D5/.25 G5/1 B4/.75 B4/.25 C5/1 | r/.5 G4/.5 A4/.5 B4/.5 C4+E4+G4+C5/2 |
            """),
        PianoSong("Dabke", by: "an original, in maqam Hijaz", beat: 0.2, bar: 4, [
            ([D4], 1), ([Eb4], 1), ([Fs4], 1), ([G4], 1), ([A4], 2), ([A4], 2),
            ([Bb4], 1), ([A4], 1), ([G4], 1), ([Fs4], 1), ([G4], 4),
            ([G4], 1), ([A4], 1), ([Bb4], 1), ([C5], 1), ([D5], 2), ([C5], 1), ([Bb4], 1),
            ([A4], 2), ([G4], 1), ([Fs4], 1), ([G4], 4),
            ([Fs4], 1), ([G4], 1), ([A4], 1), ([Bb4], 1), ([A4], 1), ([G4], 1), ([Fs4], 1), ([Eb4], 1),
            ([D4], 2), ([], 2), ([D4, A4, D5], 3),
        ]),
        PianoSong("Twinkle", by: "French, 18th century", beat: 0.42, [
            ([C4], 1), ([C4], 1), ([G4], 1), ([G4], 1), ([A4], 1), ([A4], 1), ([G4], 2),
            ([F4], 1), ([F4], 1), ([E4], 1), ([E4], 1), ([D4], 1), ([D4], 1), ([C4], 2),
        ]),
        PianoSong("Ode to Joy", by: "Beethoven, 1824", beat: 0.33, [
            ([E4], 1), ([E4], 1), ([F4], 1), ([G4], 1), ([G4], 1), ([F4], 1), ([E4], 1), ([D4], 1),
            ([C4], 1), ([C4], 1), ([D4], 1), ([E4], 1), ([E4], 1.5), ([D4], 0.5), ([D4], 2),
            ([E4], 1), ([E4], 1), ([F4], 1), ([G4], 1), ([G4], 1), ([F4], 1), ([E4], 1), ([D4], 1),
            ([C4], 1), ([C4], 1), ([D4], 1), ([E4], 1), ([D4], 1.5), ([C4], 0.5), ([C4], 2),
        ]),
        PianoSong("Frère Jacques", by: "French, traditional", beat: 0.34, [
            ([F4], 1), ([G4], 1), ([A4], 1), ([F4], 1), ([F4], 1), ([G4], 1), ([A4], 1), ([F4], 1),
            ([A4], 1), ([Bb4], 1), ([C5], 2), ([A4], 1), ([Bb4], 1), ([C5], 2),
            ([C5], 0.5), ([D5], 0.5), ([C5], 0.5), ([Bb4], 0.5), ([A4], 1), ([F4], 1),
            ([C5], 0.5), ([D5], 0.5), ([C5], 0.5), ([Bb4], 0.5), ([A4], 1), ([F4], 1),
            ([F4], 1), ([C4], 1), ([F4], 2), ([F4], 1), ([C4], 1), ([F4], 2),
        ]),
    ]
}

// MARK: - One tap, one note

/// The bar may tell the view about a tap twice: when the finger lands (touchesBegan, if touches reach the view at all)
/// and when it lifts (the button's action, always). A key sounds on the landing, if there is one; the ‹, the chip and
/// the mug act when the finger lifts. Each landing is remembered until its lift (or the release action) claims it, so
/// the release of a tap that was already played is recognised and dropped; a release nobody claimed acts by itself.
struct PianoTapTracker {

    struct Touch {
        var x: CGFloat
        var at: Double
        var id: AnyHashable?
        var acted: Bool
        var endedAt: Double?
    }

    /// The finger may roll a little between landing and lifting.
    static let tolerance: CGFloat = 16
    /// A landing held longer than this is forgotten.
    static let holdLimit = 4.0
    /// After the finger lifted, its release action still belongs to it for this long.
    static let releaseGrace = 1.0

    private(set) var touches: [Touch] = []

    /// A finger landed at x. `actsNow`: the view acts on it at once (a key).
    mutating func down(x: CGFloat, at t: Double, id: AnyHashable?, actsNow: Bool) {
        prune(at: t)
        touches.append(Touch(x: x, at: t, id: id, acted: actsNow, endedAt: nil))
    }

    /// A finger lifted (or was cancelled). Returns where to act now, if its landing has not acted yet.
    mutating func up(x: CGFloat?, id: AnyHashable?, at t: Double, cancelled: Bool) -> CGFloat? {
        prune(at: t)
        guard let i = find(x: x, id: id, open: true) else { return nil }
        touches[i].endedAt = t
        guard !touches[i].acted, !cancelled else { return nil }
        touches[i].acted = true
        return touches[i].x
    }

    /// The button's action (the release): returns where to act, or nil if a landing already handled this tap.
    mutating func release(x: CGFloat?, at t: Double) -> CGFloat? {
        prune(at: t)
        guard let i = find(x: x, id: nil, open: false) else { return x }
        let touch = touches.remove(at: i)
        return touch.acted ? nil : touch.x
    }

    /// The touch this event belongs to: by its identity if the bar gave one, else the nearest landing within reach.
    /// `open`: only one still down.
    private func find(x: CGFloat?, id: AnyHashable?, open: Bool) -> Int? {
        if let id, let i = touches.firstIndex(where: { $0.id == id && (!open || $0.endedAt == nil) }) { return i }
        let candidates = touches.indices.filter { !open || touches[$0].endedAt == nil }
        guard let x else { return candidates.first }                    // no position: the oldest
        return candidates.filter { abs(touches[$0].x - x) <= Self.tolerance }
            .min { abs(touches[$0].x - x) < abs(touches[$1].x - x) }
    }

    private mutating func prune(at t: Double) {
        touches.removeAll { t - $0.at > Self.holdLimit || ($0.endedAt.map { t - $0 > Self.releaseGrace } ?? false) }
    }
}

// MARK: - What is lit, what floats

final class PianoScene {

    struct Light { var at: Double; var hold: Double }
    struct Floater { var midi: Int; var born: Double; var beamed: Bool; var sway: Double }
    struct Demo { var song: Int; var t0: Double; var next: Int }

    /// A key's glow fades over this after it is let go; a floating note lives this long.
    static let fade = 0.45
    static let floatLife = 1.15
    static let maxFloaters = 24
    static let hop = 0.34

    private(set) var lights: [Int: Light] = [:]
    private(set) var floaters: [Floater] = []
    private(set) var demo: Demo?
    /// The song the chip offers next.
    private(set) var nextSong = 0
    private(set) var lastNoteAt = -100.0
    private(set) var mugTapAt = -100.0
    private(set) var chipTapAt = -100.0
    private var floatersMade = 0

    /// A key goes down at t (her tap, or a demo's note held for `hold` seconds).
    func press(_ midi: Int, at t: Double, hold: Double) {
        lights[midi] = Light(at: t, hold: hold)
        if !floaters.contains(where: { $0.midi == midi && t - $0.born < 0.2 }) {      // one note per key per burst
            floatersMade += 1
            floaters.append(Floater(midi: midi, born: t, beamed: floatersMade % 3 == 0, sway: Double(floatersMade % 5) * 1.3))
            if floaters.count > Self.maxFloaters { floaters.removeFirst(floaters.count - Self.maxFloaters) }
        }
        lastNoteAt = max(lastNoteAt, t)
    }

    /// 0 ... 1: how lit a key is at t (full while held, then fading).
    func glow(_ midi: Int, at t: Double) -> CGFloat {
        guard let l = lights[midi] else { return 0 }
        let a = t - l.at
        guard a >= 0 else { return 0 }
        if a < l.hold { return 1 }
        let u = 1 - (a - l.hold) / Self.fade
        return u <= 0 ? 0 : CGFloat(u * u * (3 - 2 * u))
    }

    func startDemo(_ song: Int, at t0: Double) {
        demo = Demo(song: song, t0: t0, next: 0)
        nextSong = (song + 1) % PianoSong.all.count
    }

    func stopDemo() { demo = nil }
    func tapMug(at t: Double) { mugTapAt = t }
    func tapChip(at t: Double) { chipTapAt = t }

    /// 0 ... 1 through the demo playing at t.
    func demoProgress(at t: Double) -> CGFloat? {
        guard let d = demo else { return nil }
        return CGFloat(min(max((t - d.t0) / PianoSong.all[d.song].length, 0), 1))
    }

    /// Moves to t: the demo's notes that are due light up; after its last note the demo ends. Returns the notes lit.
    @discardableResult
    func advance(to t: Double) -> [Int] {
        guard var d = demo else { return [] }
        let song = PianoSong.all[d.song]
        var lit: [Int] = []
        while d.next < song.notes.count, d.t0 + song.notes[d.next].t <= t {
            let n = song.notes[d.next]
            press(n.midi, at: d.t0 + n.t, hold: n.length)
            lit.append(n.midi)
            d.next += 1
        }
        demo = d.next >= song.notes.count && t >= d.t0 + song.length ? nil : d
        return lit
    }

    /// Forgets what has finished.
    func prune(at t: Double) {
        lights = lights.filter { t - $0.value.at < $0.value.hold + Self.fade }
        floaters.removeAll { t - $0.born >= Self.floatLife }
    }

    /// Anything moving at t (the view runs its clock only then).
    func isAnimating(at t: Double) -> Bool {
        demo != nil
            || lights.values.contains { t - $0.at < $0.hold + Self.fade }
            || floaters.contains { t - $0.born < Self.floatLife }
            || t - lastNoteAt < Self.hop
            || t - mugTapAt < 0.9
            || t - chipTapAt < 0.25
    }

    /// Nothing lit, nothing floating, no demo (the piano was closed).
    func clear() {
        lights = [:]
        floaters = []
        demo = nil
        lastNoteAt = -100; mugTapAt = -100; chipTapAt = -100
    }

    /// The mug at t: it hops on every note, jumps when tapped, sings along while anything plays, and smiles at rest.
    func mugPose(at t: Double) -> MascotPose {
        var p = MascotPose()
        p.outfit = Wardrobe.current
        p.headphones = Wardrobe.headphones
        let busy = isAnimating(at: t)
        p.mood = busy ? .excited : .happy
        p.look = busy ? -0.7 : 0
        let a = t - lastNoteAt
        if a >= 0 && a < Self.hop {
            let u = CGFloat(a / Self.hop)
            p.lift = 2.2 * sin(.pi * u)
            p.squash = u < 0.18 ? 0.3 * (1 - u / 0.18) : -0.12 * sin(.pi * u)
        }
        let m = t - mugTapAt
        if m >= 0 && m < 0.5 {
            let u = CGFloat(m / 0.5)
            p.lift = max(p.lift, 3.4 * sin(.pi * u))
            p.squash = -0.18 * sin(.pi * u)
            p.mood = .excited
        }
        return p
    }
}

// MARK: - The drawing

enum PianoArt {

    // ivory keys, a little warm, never glaring white on the black bar
    static let ivoryTop    = NSColor(srgbRed: 0.86, green: 0.82, blue: 0.74, alpha: 1)
    static let ivory       = NSColor(srgbRed: 0.97, green: 0.94, blue: 0.87, alpha: 1)
    static let ivoryLow    = NSColor(srgbRed: 1.00, green: 0.98, blue: 0.94, alpha: 1)
    static let lipTop      = NSColor(srgbRed: 0.84, green: 0.79, blue: 0.70, alpha: 1)
    static let lipBottom   = NSColor(srgbRed: 0.70, green: 0.64, blue: 0.55, alpha: 1)
    // black keys with a hint of the app's purple
    static let ebonyTop    = NSColor(srgbRed: 0.09, green: 0.06, blue: 0.12, alpha: 1)
    static let ebony       = NSColor(srgbRed: 0.17, green: 0.13, blue: 0.21, alpha: 1)
    static let bevelTop    = NSColor(srgbRed: 0.33, green: 0.27, blue: 0.39, alpha: 1)
    static let bevelBottom = NSColor(srgbRed: 0.15, green: 0.11, blue: 0.19, alpha: 1)
    // the felt along the top, raspberry like her stethoscope
    static let felt        = NSColor(srgbRed: 0.62, green: 0.13, blue: 0.36, alpha: 1)
    // the warm glow of a pressed key
    static let glowTop     = NSColor(srgbRed: 1.00, green: 0.74, blue: 0.36, alpha: 1)
    static let glowLow     = NSColor(srgbRed: 1.00, green: 0.89, blue: 0.62, alpha: 1)
    static let glowBlackTop = NSColor(srgbRed: 0.95, green: 0.36, blue: 0.48, alpha: 1)
    static let glowBlackLow = NSColor(srgbRed: 1.00, green: 0.62, blue: 0.36, alpha: 1)
    // the floating notes
    static let noteOnIvory = NSColor(srgbRed: 0.85, green: 0.20, blue: 0.47, alpha: 1)
    static let noteOnEbony = NSColor(srgbRed: 1.00, green: 0.84, blue: 0.33, alpha: 1)
    static let pink        = NSColor(srgbRed: 1.00, green: 0.42, blue: 0.66, alpha: 1)

    private static let space = CGColorSpaceCreateDeviceRGB()
    private static func gradient(_ colors: [NSColor], _ locations: [CGFloat]) -> CGGradient {
        CGGradient(colorsSpace: space, colors: colors.map { $0.cgColor } as CFArray, locations: locations)!
    }

    /// `backingScale`: the window's backingScaleFactor, if the view has a window (0: none). The cached keyboard is
    /// made at no fewer pixels a point than that, and never fewer than 2.
    static func draw(_ s: PianoScene, _ kb: PianoKeyboard, at t: Double, in b: NSRect, backingScale: CGFloat = 0) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: b.minX, y: b.minY)
        NSColor.black.setFill()
        NSRect(x: 0, y: 0, width: b.width, height: b.height).fill()

        drawKeyboard(kb, in: g, backingScale: backingScale)

        // pressed keys: a lit white key is redrawn, then the black keys beside it go back on top of it
        var blacks = Set<Int>()
        for (i, m) in kb.whites.enumerated() {
            let a = s.glow(m, at: t)
            guard a > 0.003 else { continue }
            drawWhite(kb.whiteRect(i), glow: a)
            for n in [m - 1, m + 1] where kb.blackRect(n) != nil { blacks.insert(n) }
        }
        for m in kb.blacks where s.glow(m, at: t) > 0.003 { blacks.insert(m) }
        for m in blacks.sorted() { if let r = kb.blackRect(m) { drawBlack(r, glow: s.glow(m, at: t)) } }

        for f in s.floaters where kb.contains(f.midi) { drawFloater(f, kb, at: t) }

        GameMenuArt.drawBack(in: NSRect(x: 0, y: 0, width: PianoKeyboard.backWidth, height: PianoKeyboard.height))
        drawChip(s, kb, at: t)
        drawMug(s, kb, at: t)
    }

    // MARK: The keys

    /// The idle keyboard (felt and every key), drawn once per width and pixel scale into an image: a frame then only
    /// redraws what is lit. Drawing all 37 keys every frame cost several times as much.
    /// FULL RESOLUTION: the image is made at a FIXED MINIMUM of 2 pixels a point, whatever the drawing context says.
    /// The Touch Bar is a 2x display, but on the real bar the context can report a 1x transform (that is what left
    /// v1.41.1's Two Cities pixelated); a window or a context asking for more gets more. It is drawn back at exactly the
    /// points its pixels cover, with high-quality interpolation: never a smaller bitmap stretched up.
    private static var base: (width: CGFloat, scale: CGFloat, image: CGImage)?
    static let minimumCacheScale: CGFloat = 2

    /// The cached keyboard (the harness checks its pixels against its points).
    static var cachedKeyboard: (width: CGFloat, scale: CGFloat, image: CGImage)? { base }
    /// Forgets the cached keyboard (the harness rebuilds it through a context of its choosing).
    static func dropCachedKeyboard() { base = nil }

    /// Pixels a point for the cached keyboard: max(2, the window's backing scale, the context's own scale (up to 4)).
    static func cacheScale(for g: CGContext, backingScale: CGFloat) -> CGFloat {
        let m = g.userSpaceToDeviceSpaceTransform
        let context = min(4, (m.a * m.a + m.b * m.b).squareRoot())
        return max(minimumCacheScale, backingScale, context)
    }

    private static func drawKeyboard(_ kb: PianoKeyboard, in g: CGContext, backingScale: CGFloat) {
        let scale = cacheScale(for: g, backingScale: backingScale)
        if base == nil || base!.width != kb.width || abs(base!.scale - scale) > 0.01 {
            if let img = renderKeyboard(kb, scale: scale) { base = (kb.width, scale, img) } else { drawKeyboardVector(kb); return }
        }
        let img = base!.image, s = base!.scale
        // the points the pixels cover, exactly: the image's bottom row is the bar's bottom edge (as it was rendered)
        let H = PianoKeyboard.height
        let rect = CGRect(x: 0, y: 0, width: CGFloat(img.width) / s, height: CGFloat(img.height) / s)
        g.saveGState()
        g.interpolationQuality = .high
        // an image drawn into a top-down space would come out upside down: flip about the bar (as HelixArt does)
        g.translateBy(x: 0, y: H); g.scaleBy(x: 1, y: -1)
        g.draw(img, in: rect)
        g.restoreGState()
    }

    private static func renderKeyboard(_ kb: PianoKeyboard, scale: CGFloat) -> CGImage? {
        let H = PianoKeyboard.height
        let pw = Int((kb.width * scale).rounded(.up)), ph = Int((H * scale).rounded(.up))
        guard pw > 0, let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: 0, y: H); ctx.scaleBy(x: 1, y: -1)            // top-down, like the bar
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        drawKeyboardVector(kb)
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    /// The felt and every key at rest.
    static func drawKeyboardVector(_ kb: PianoKeyboard) {
        // the felt strip along the top, with a soft shadow it casts on the keys
        let k = kb.keys
        felt.setFill()
        NSRect(x: k.minX, y: 0, width: k.width, height: PianoKeyboard.felt).fill()
        NSColor.white.withAlphaComponent(0.18).setFill()
        NSRect(x: k.minX, y: 0, width: k.width, height: 0.5).fill()
        for i in kb.whites.indices { drawWhite(kb.whiteRect(i), glow: 0) }
        for m in kb.blacks { if let r = kb.blackRect(m) { drawBlack(r, glow: 0) } }
    }

    /// A white key in its slot: an ivory face, darker under the felt, and the lip of its front edge at the bottom. A
    /// pressed key glows warm and sinks a little (its lip gets thinner).
    static func drawWhite(_ slot: NSRect, glow a: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let top = PianoKeyboard.felt, bottom = PianoKeyboard.height - 0.5
        let key = NSRect(x: slot.minX + 0.5, y: top, width: slot.width - 1, height: bottom - top)
        let shape = roundedBottom(key, radius: 2.4)
        g.saveGState()
        shape.addClip()
        let lip = 3.2 - 1.6 * a
        let face = gradient([ivoryTop, ivory, ivoryLow], [0, 0.22, 1])
        g.drawLinearGradient(face, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom - lip), options: [.drawsAfterEndLocation])
        if a > 0 {
            g.setAlpha(min(1, a))
            g.drawLinearGradient(gradient([glowTop, glowLow], [0, 1]), start: CGPoint(x: 0, y: top),
                                 end: CGPoint(x: 0, y: bottom - lip), options: [.drawsAfterEndLocation])
            // a soft warm bloom low on the key, where the finger is
            let c = CGPoint(x: key.midX, y: bottom - lip - 4)
            g.drawRadialGradient(gradient([NSColor(srgbRed: 1, green: 0.97, blue: 0.86, alpha: 0.9), NSColor(srgbRed: 1, green: 0.85, blue: 0.5, alpha: 0)], [0, 1]),
                                 startCenter: c, startRadius: 0, endCenter: c, endRadius: key.width * 0.55, options: [])
            g.setAlpha(1)
        }
        // the lip: the front edge of the key
        let lipRect = NSRect(x: key.minX, y: bottom - lip, width: key.width, height: lip)
        g.saveGState()
        NSBezierPath(rect: lipRect).addClip()
        g.drawLinearGradient(gradient([a > 0 ? lipTop.blended(withFraction: 0.5 * a, of: glowTop)! : lipTop, lipBottom], [0, 1]),
                             start: CGPoint(x: 0, y: lipRect.minY), end: CGPoint(x: 0, y: lipRect.maxY), options: [])
        g.restoreGState()
        NSColor.white.withAlphaComponent(0.55).setFill()
        NSRect(x: key.minX, y: lipRect.minY, width: key.width, height: 0.5).fill()
        // the felt's shadow on the key's top
        g.drawLinearGradient(gradient([NSColor.black.withAlphaComponent(0.28), NSColor.black.withAlphaComponent(0)], [0, 1]),
                             start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: top + 2.5), options: [])
        g.restoreGState()
    }

    /// A black key: ebony with a lighter sloped front at its bottom end, a soft shadow on the ivory to its right, a
    /// sheen down its left side. Pressed, it glows rose and amber.
    static func drawBlack(_ r: NSRect, glow a: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let top = PianoKeyboard.felt
        let key = NSRect(x: r.minX, y: top, width: r.width, height: r.maxY - top + 0.5 * a)
        // its shadow on the white keys
        NSColor.black.withAlphaComponent(0.22).setFill()
        roundedBottom(NSRect(x: key.minX + 1, y: top, width: key.width + 0.5, height: key.height + 1.2), radius: 2).fill()
        let shape = roundedBottom(key, radius: 1.8)
        g.saveGState()
        shape.addClip()
        let bevel: CGFloat = 3.2 - 1.2 * a
        g.drawLinearGradient(gradient([ebonyTop, ebony], [0, 1]), start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: key.maxY - bevel), options: [])
        if a > 0 {
            g.setAlpha(min(1, a) * 0.92)
            g.drawLinearGradient(gradient([glowBlackTop, glowBlackLow], [0, 1]), start: CGPoint(x: 0, y: top),
                                 end: CGPoint(x: 0, y: key.maxY), options: [])
            g.setAlpha(1)
        }
        // the sloped front
        let front = NSRect(x: key.minX, y: key.maxY - bevel, width: key.width, height: bevel)
        g.saveGState()
        NSBezierPath(rect: front).addClip()
        let fTop = a > 0 ? bevelTop.blended(withFraction: 0.6 * a, of: glowBlackLow)! : bevelTop
        let fLow = a > 0 ? bevelBottom.blended(withFraction: 0.6 * a, of: glowBlackTop)! : bevelBottom
        g.drawLinearGradient(gradient([fTop, fLow], [0, 1]), start: CGPoint(x: 0, y: front.minY), end: CGPoint(x: 0, y: front.maxY), options: [])
        g.restoreGState()
        // a sheen down the left side
        NSColor.white.withAlphaComponent(a > 0 ? 0.3 : 0.13).setFill()
        NSRect(x: key.minX + 1.5, y: top + 1, width: 1, height: max(0, key.height - bevel - 2)).fill()
        g.restoreGState()
    }

    /// A rectangle with its two bottom corners rounded (top-down: the bottom is maxY).
    private static func roundedBottom(_ r: NSRect, radius: CGFloat) -> NSBezierPath {
        let p = NSBezierPath()
        let rr = min(radius, r.width / 2, r.height / 2)
        p.move(to: NSPoint(x: r.minX, y: r.minY))
        p.line(to: NSPoint(x: r.maxX, y: r.minY))
        p.line(to: NSPoint(x: r.maxX, y: r.maxY - rr))
        p.curve(to: NSPoint(x: r.maxX - rr, y: r.maxY), controlPoint1: NSPoint(x: r.maxX, y: r.maxY - rr * 0.45),
                controlPoint2: NSPoint(x: r.maxX - rr * 0.45, y: r.maxY))
        p.line(to: NSPoint(x: r.minX + rr, y: r.maxY))
        p.curve(to: NSPoint(x: r.minX, y: r.maxY - rr), controlPoint1: NSPoint(x: r.minX + rr * 0.45, y: r.maxY),
                controlPoint2: NSPoint(x: r.minX, y: r.maxY - rr * 0.45))
        p.close()
        return p
    }

    // MARK: The floating notes

    private static func drawFloater(_ f: PianoScene.Floater, _ kb: PianoKeyboard, at t: Double) {
        let age = t - f.born
        guard age >= 0, age < PianoScene.floatLife else { return }
        let u = age / PianoScene.floatLife
        let black = PianoKeyboard.isBlack(f.midi)
        let from: CGFloat = black ? 15.5 : 25, to: CGFloat = 9.5
        let ease = CGFloat(1 - (1 - u) * (1 - u))
        let y = from + (to - from) * ease
        let x = kb.centerX(f.midi) + 1.6 * CGFloat(sin(age * 5.5 + f.sway)) - (f.beamed ? 2 : 0)
        let alpha = CGFloat(min(1, age / 0.08) * (u < 0.55 ? 1 : max(0, 1 - (u - 0.55) / 0.45)))
        let pop = CGFloat(0.75 + 0.25 * min(1, age / 0.12))
        drawNote(at: CGPoint(x: x, y: y), scale: pop, beamed: f.beamed,
                 color: black ? noteOnEbony : noteOnIvory,
                 outline: black ? NSColor(white: 0.05, alpha: 0.9) : NSColor(srgbRed: 1, green: 0.98, blue: 0.93, alpha: 0.95), alpha: alpha)
    }

    /// A little eighth note (or two beamed), its head's centre at c: a head, a stem, a flag; outlined so it reads on
    /// ivory and on ebony.
    static func drawNote(at c: CGPoint, scale k: CGFloat, beamed: Bool, color: NSColor, outline: NSColor, alpha: CGFloat) {
        guard alpha > 0.01, let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.setAlpha(alpha)
        g.translateBy(x: c.x, y: c.y)
        g.scaleBy(x: k, y: k)
        let heads: [CGPoint] = beamed ? [CGPoint(x: -0.2, y: 0.4), CGPoint(x: 4.0, y: -0.6)] : [.zero]
        let marks = NSBezierPath()
        for h in heads {
            marks.move(to: NSPoint(x: h.x + 1.35, y: h.y - 0.3))
            marks.line(to: NSPoint(x: h.x + 1.35, y: h.y - 6.6))
        }
        if beamed {
            marks.move(to: NSPoint(x: heads[0].x + 1.35, y: heads[0].y - 6.4))
            marks.line(to: NSPoint(x: heads[1].x + 1.35, y: heads[1].y - 6.4))
        } else {
            marks.move(to: NSPoint(x: 1.35, y: -6.6))
            marks.curve(to: NSPoint(x: 3.6, y: -2.6), controlPoint1: NSPoint(x: 1.8, y: -4.6), controlPoint2: NSPoint(x: 4.2, y: -4.4))
        }
        marks.lineCapStyle = .round
        marks.lineJoinStyle = .round
        func headPath(_ h: CGPoint) -> NSBezierPath {
            let p = NSBezierPath(ovalIn: NSRect(x: -1.75, y: -1.25, width: 3.5, height: 2.5))
            var tr = AffineTransform(translationByX: h.x, byY: h.y)
            tr.rotate(byDegrees: -22)
            p.transform(using: tr)
            return p
        }
        // the outline: everything, fatter, underneath
        outline.setStroke(); outline.setFill()
        marks.lineWidth = beamed ? 2.9 : 2.5; marks.stroke()
        for h in heads { let p = headPath(h); p.lineWidth = 1.6; p.fill(); p.stroke() }
        color.setStroke(); color.setFill()
        marks.lineWidth = beamed ? 1.5 : 1.0; marks.stroke()
        for h in heads { headPath(h).fill() }
        g.restoreGState()
    }

    // MARK: The song chip

    static func drawChip(_ s: PianoScene, _ kb: PianoKeyboard, at t: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let r = kb.chip
        let shape = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)
        NSColor(srgbRed: 0.20, green: 0.09, blue: 0.30, alpha: 1).setFill()
        shape.fill()
        let progress = s.demoProgress(at: t)
        let song = s.demo?.song ?? s.nextSong
        if let p = progress {
            g.saveGState()
            shape.addClip()
            pink.withAlphaComponent(0.30).setFill()
            NSRect(x: r.minX, y: r.minY, width: r.width * p, height: r.height).fill()
            pink.setFill()
            NSRect(x: r.minX, y: r.maxY - 2, width: r.width * p, height: 2).fill()
            g.restoreGState()
        }
        let flash = CGFloat(max(0, 1 - (t - s.chipTapAt) / 0.25))
        if flash > 0 && flash <= 1 {
            NSColor.white.withAlphaComponent(0.22 * flash).setFill()
            shape.fill()
        }
        (progress != nil ? pink.withAlphaComponent(0.9) : NSColor.white.withAlphaComponent(0.25)).setStroke()
        let rim = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 5.5, yRadius: 5.5)
        rim.lineWidth = 1
        rim.stroke()

        // the icon: a play triangle, or a note bobbing to the song's pulse while it plays (up on every beat it feels)
        let ic = CGPoint(x: r.minX + 9.5, y: r.midY)
        if let d = s.demo {
            let playing = PianoSong.all[d.song]
            let phase = (t - d.t0 - playing.pickup * playing.beat) / playing.pulse
            let beat = cos(phase * 2 * .pi)
            drawNote(at: CGPoint(x: ic.x - 1.5, y: ic.y + 3.2 - 1.0 * CGFloat(beat)), scale: 0.95, beamed: false,
                     color: .white, outline: NSColor(srgbRed: 0.20, green: 0.09, blue: 0.30, alpha: 1), alpha: 1)
        } else {
            let tri = NSBezierPath()
            tri.move(to: NSPoint(x: ic.x - 2.6, y: ic.y - 3.6))
            tri.line(to: NSPoint(x: ic.x + 3.4, y: ic.y))
            tri.line(to: NSPoint(x: ic.x - 2.6, y: ic.y + 3.6))
            tri.close()
            tri.lineJoinStyle = .round
            pink.setFill(); tri.fill()
            pink.setStroke(); tri.lineWidth = 0.8; tri.stroke()
        }
        // the name: the song playing, or the one a tap plays next; on two lines when it is long
        let text = chipText(PianoSong.all[song].name, in: r)
        let attrs: [NSAttributedString.Key: Any] = [.font: text.font,
                                                    .foregroundColor: NSColor.white.withAlphaComponent(progress != nil ? 1 : 0.9)]
        for line in text.lines { (line.text as NSString).draw(at: line.frame.origin, withAttributes: attrs) }
    }

    /// Where the chip writes a name (top-down): each line's text and its box. On whole half-points, so the text sits on
    /// the pixel grid at 2x; two lines ride a little high, clear of the progress line along the chip's bottom.
    static func chipText(_ name: String, in r: NSRect) -> (lines: [(text: String, frame: NSRect)], font: NSFont) {
        let (lines, font) = PianoKeyboard.chipLines(name)
        let sizes = lines.map { ($0 as NSString).size(withAttributes: [.font: font]) }
        let lineHeight = lines.count > 1 ? PianoKeyboard.chipLineHeight : sizes[0].height
        let top = ((r.midY - lineHeight * CGFloat(lines.count) / 2 - (lines.count > 1 ? 0.75 : 0)) * 2).rounded() / 2
        let out = lines.indices.map { i -> (text: String, frame: NSRect) in
            let y = ((top + CGFloat(i) * lineHeight - (sizes[i].height - lineHeight) / 2) * 2).rounded() / 2
            return (lines[i], NSRect(origin: NSPoint(x: r.minX + 17, y: y), size: sizes[i]))
        }
        return (out, font)
    }

    // MARK: The mug

    static let mugHeight: CGFloat = 17
    static func mugFeet(_ kb: PianoKeyboard) -> CGPoint { CGPoint(x: kb.mug.midX + 0.5, y: 28.5) }

    static func drawMug(_ s: PianoScene, _ kb: PianoKeyboard, at t: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let feet = mugFeet(kb)
        // a little stage light while she plays
        let warm = CGFloat(max(0, 1 - (t - s.lastNoteAt) / 1.5)) * (s.demo != nil ? 1 : 0.8)
        if warm > 0.01 {
            let c = CGPoint(x: feet.x, y: feet.y - 4)
            g.drawRadialGradient(gradient([Palette.accent.withAlphaComponent(0.42 * warm), Palette.accent.withAlphaComponent(0)], [0, 1]),
                                 startCenter: c, startRadius: 0, endCenter: c, endRadius: 15, options: [])
        }
        MascotArt.draw(s.mugPose(at: t), feet: feet, height: mugHeight)
        let m = t - s.mugTapAt
        if m >= 0 && m < 0.9 { MascotArt.drawSparkles(age: CGFloat(m), feet: feet, scale: 0.62) }
    }
}

// MARK: - The view

final class PianoView: NSButton, BarGame {

    /// What the full bar gives on her Mac (the disco's width); anything from 572 works.
    static let preferredWidth: CGFloat = 988
    static let minimumWidth: CGFloat = 572
    static let fps: Double = 60
    /// Her taps: no pressure on the bar, so one velocity, a little under full.
    static let velocity: Float = 0.85

    /// Ask the bar for the touches themselves (touch-down). If that ever upset the button's own release taps on the real
    /// bar, false here goes back to the release path alone (which works by itself).
    static var asksForTouches = true
    /// What touch input this app has seen, for the log (once per launch, whichever comes first).
    static var sawTouchDown = false
    static var toldReleaseOnly = false

    var onExit: (() -> Void)?
    var onTouch: (() -> Void)?
    var onHaptic: ((Bool) -> Void)?
    /// Frames drawn since the view was made (counted at the top of draw): on the real bar, the proof it is on screen.
    private(set) var framesDrawn = 0
    /// The clock; the preview replaces it and calls tick() itself.
    var now: () -> CFTimeInterval = { CACurrentMediaTime() }
    /// Where transitions are written (open, closed, input, sound). Never per note.
    var log: (String) -> Void = { Log.write($0) }

    let synth = PianoSynth()
    let scene = PianoScene()
    private(set) var tracker = PianoTapTracker()
    private(set) var notesPlayed = 0
    private(set) var demosPlayed = 0
    private var releaseNotes = 0
    private var toldNoPosition = false
    private var timer: Timer?
    private var layoutCache: PianoKeyboard?

    /// Off screen: no timer, no demo, no audio engine. The app sets it whenever the piano is not what she sees.
    var paused = true {
        didSet {
            guard paused != oldValue else { return }
            if paused { close() } else { open() }
        }
    }

    /// A frame clock is running (only while something moves).
    var isTicking: Bool { timer != nil }
    var frameInterval: TimeInterval? { timer?.timeInterval }

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: PianoKeyboard.height) }

    /// ALL the setup is here: the app builds the view with `PianoView()` (the convenience init below), and any other
    /// way in (NSButton's own initializers) also lands here, so the button always has its action.
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
        if Self.asksForTouches { allowedTouchTypes = [.direct] }     // the touches themselves: play on touch-down if they come
        synth.onEvent = { [weak self] in self?.log("piano: \($0)") }
    }

    required init?(coder: NSCoder) { fatalError("PianoView is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: PianoView.preferredWidth, height: PianoKeyboard.height))
    }

    deinit {
        timer?.invalidate()
        synth.stop()
    }

    /// The layout for the current width.
    var keyboard: PianoKeyboard {
        if let k = layoutCache, k.width == bounds.width { return k }
        let k = PianoKeyboard(width: max(bounds.width, 200))
        layoutCache = k
        return k
    }

    // MARK: Open and close

    private func open() {
        notesPlayed = 0
        demosPlayed = 0
        synth.start()
        let kb = keyboard
        log("piano: open at \(Int(bounds.width)) pt, \(kb.rangeName) (\(kb.whites.count) white keys of \(kb.whiteWidth) pt)")
        updateTimer()
        needsDisplay = true
    }

    private func close() {
        if scene.demo != nil { synth.cancelScheduled() }
        scene.clear()
        tracker = PianoTapTracker()
        synth.stop()
        timer?.invalidate(); timer = nil
        log("piano: closed, \(notesPlayed) note\(notesPlayed == 1 ? "" : "s") played" + (demosPlayed > 0 ? ", \(demosPlayed) demo\(demosPlayed == 1 ? "" : "s")" : ""))
        needsDisplay = true
    }

    // MARK: Input: the landing (touches, if the bar sends them) and the release (the button's action, always)

    override func touchesBegan(with event: NSEvent) {
        super.touchesBegan(with: event)
        touchDown(event.touches(matching: .began, in: self).map { (x: $0.location(in: self).x, id: Self.identity($0)) })
    }

    override func touchesEnded(with event: NSEvent) {
        super.touchesEnded(with: event)
        touchUp(event.touches(matching: .ended, in: self).map { (x: $0.location(in: self).x, id: Self.identity($0)) }, cancelled: false)
    }

    override func touchesCancelled(with event: NSEvent) {
        super.touchesCancelled(with: event)
        touchUp(event.touches(matching: .cancelled, in: self).map { (x: $0.location(in: self).x, id: Self.identity($0)) }, cancelled: true)
    }

    private static func identity(_ t: NSTouch) -> AnyHashable? { (t.identity as? NSObject).map { AnyHashable($0) } }

    /// Fingers landed (the preview calls this directly): a key sounds now; the ‹, the chip and the mug wait for the lift.
    func touchDown(_ list: [(x: CGFloat, id: AnyHashable?)]) {
        guard !list.isEmpty else { return }
        if !Self.sawTouchDown { Self.sawTouchDown = true; log("piano: touch-down input works") }
        onTouch?()
        if paused { paused = false }                         // a touch means she can see it
        let t = now()
        var keys: [Int] = []
        for touch in list {
            let zone = keyboard.zone(at: touch.x)
            if case .key(let m) = zone { keys.append(m) }
            if case .key = zone { tracker.down(x: touch.x, at: t, id: touch.id, actsNow: true) }
            else { tracker.down(x: touch.x, at: t, id: touch.id, actsNow: false) }
        }
        if !keys.isEmpty { play(keys, at: t) }
    }

    /// Fingers lifted (the preview calls this directly).
    func touchUp(_ list: [(x: CGFloat, id: AnyHashable?)], cancelled: Bool) {
        let t = now()
        for touch in list {
            if let x = tracker.up(x: touch.x, id: touch.id, at: t, cancelled: cancelled) { act(at: x, t: t, released: false) }
        }
    }

    @objc private func tapped() {
        release(atX: Self.x(of: NSApp.currentEvent, in: self))
    }

    /// The button's action: a tap ended at x (nil: the bar did not say where). The preview calls this directly.
    func release(atX x: CGFloat?) {
        onTouch?()
        if paused { paused = false }
        let t = now()
        if x == nil && !toldNoPosition {
            toldNoPosition = true
            log("piano: a tap without a position (event type \(NSApp.currentEvent.map { String($0.type.rawValue) } ?? "none"))")
        }
        guard let ax = tracker.release(x: x, at: t) else { return }      // the landing already played it (or no position)
        act(at: ax, t: t, released: true)
    }

    private func act(at x: CGFloat, t: Double, released: Bool) {
        switch keyboard.zone(at: x) {
        case .back:
            if scene.demo != nil { synth.cancelScheduled(); scene.stopDemo() }
            onExit?()
        case .chip:
            scene.tapChip(at: t)
            startDemo(scene.nextSong, at: t)
        case .mug:
            scene.tapMug(at: t)
            onHaptic?(false)
        case .key(let m):
            play([m], at: t)
            if released && !Self.sawTouchDown {
                releaseNotes += 1
                if releaseNotes >= 5 && !Self.toldReleaseOnly {
                    Self.toldReleaseOnly = true
                    log("piano: release-only input (5 notes, no touch-down)")
                }
            }
        }
        updateTimer()
        needsDisplay = true
    }

    /// Her keys (one, or a chord): they sound, light up and float a note; a demo stops for her.
    private func play(_ keys: [Int], at t: Double) {
        if scene.demo != nil { synth.cancelScheduled(); scene.stopDemo() }
        for m in keys {
            synth.play(m, velocity: Self.velocity)
            scene.press(m, at: t, hold: 0.12)
            notesPlayed += 1
        }
        onHaptic?(false)
        updateTimer()
        needsDisplay = true
    }

    /// A demo from the start (the chip; a tap on it while one plays goes on to the next song). The notes go to the
    /// synth all at once, sample-accurate; the keys light when each note reaches the speaker.
    func startDemo(_ song: Int, at t: Double) {
        let s = PianoSong.all[song]
        let lead = 0.08
        synth.cancelScheduled()
        synth.schedule(s.notes.map { (midi: $0.midi, velocity: $0.velocity, after: lead + $0.t, length: $0.length) })
        scene.startDemo(song, at: t + lead + synth.latency)
        demosPlayed += 1
        updateTimer()
        needsDisplay = true
    }

    /// Where the tap ended along the view, from the event that delivered it (the release, on the real bar).
    static func x(of event: NSEvent?, in view: NSView) -> CGFloat? {
        guard let e = event else { return nil }
        switch e.type {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged:
            guard e.window != nil, e.window === view.window else { return nil }
            return view.convert(e.locationInWindow, from: nil).x
        case .directTouch:
            let t = e.touches(matching: .ended, in: view).first ?? e.allTouches().first
            return t.map { $0.location(in: view).x }
        default:
            return nil
        }
    }

    // MARK: Clock: 60 fps only while something moves; nothing at rest or while paused. Everything drawn comes from the
    // time (a glow's age, a note's age, the demo's clock), never from a count of frames: more frames, never faster.

    private func updateTimer() {
        let want = !paused && scene.isAnimating(at: now())
        if want, timer == nil {
            // .common modes: a default-mode timer stops while a touch is being tracked
            let tm = Timer(timeInterval: 1 / Self.fps, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(tm, forMode: .common)
            timer = tm
        } else if !want, let tm = timer {
            tm.invalidate()
            timer = nil
        }
    }

    /// One frame: the demo lights what is due, finished things go, and the view is redrawn. (The preview calls this.)
    func tick() {
        guard !paused else { updateTimer(); return }
        let t = now()
        scene.advance(to: t)
        scene.prune(at: t)
        needsDisplay = true
        updateTimer()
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
        PianoArt.draw(scene, keyboard, at: now(), in: bounds, backingScale: window?.backingScaleFactor ?? 0)
    }
}
