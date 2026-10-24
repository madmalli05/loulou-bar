import Cocoa
import IOKit.ps

// ===========================================================================
// What sets a moment off (Moments.swift): the power source changing, a screenshot, a secret word, a special day.
// Each is event-driven: nothing here polls unless something has just happened (a screenshot shortcut) and only
// until it is resolved.
// ===========================================================================

/// What a moment shows. The scene is made when it plays (MomentFactory), with its plain init().
enum MomentRequest: Equatable {
    case plane(test: String?)          // Ahmad's note lands (read when it plays); `test`: a test line, never his note
    case snap                          // she took a screenshot
    case surge                         // the charger went in
    case fullCharge                    // 100%
    case codeBlue(percent: Int)        // 5% or less, unplugged
    case word(String)                  // a secret word (WordShow's raw value)
    case independence                  // 22 November
    case birthday
    case newYear(year: Int, countdown: Bool)
    case familyLunch                   // Sunday, lunchtime
    case familyDabke(sessions: Int)    // her 4th pomodoro of the day
    case goodNight                     // her bedtime
    case mountainTrip                  // Friday evening: up to the mountains

    var key: String {
        switch self {
        case .plane: return "plane"
        case .snap: return "snap"
        case .surge: return "surge"
        case .fullCharge: return "fullcharge"
        case .codeBlue: return "codeblue"
        case .word(let w): return "word-\(w)"
        case .independence: return "independence"
        case .birthday: return "birthday"
        case .newYear(_, let c): return c ? "newyear-countdown" : "newyear"
        case .familyLunch: return "familylunch"
        case .familyDabke: return "familydabke"
        case .goodNight: return "goodnight"
        case .mountainTrip: return "mountaintrip"
        }
    }

    /// It answers something she just did (a screenshot, a word, the charger): it plays at once, even over music or
    /// typing. The others (Ahmad's plane, 100%, 5%, special days) wait until she is not busy.
    var isHerAction: Bool {
        switch self {
        case .snap, .word, .surge: return true
        default: return false
        }
    }

    /// It cannot wait for her to be less busy: the cable (the battery is about to die) and the New Year countdown (on
    /// the clock). Only the hard rules hold these back (the bar touched, a call, the lock screen, the lid).
    var isUrgent: Bool {
        switch self {
        case .codeBlue: return true
        case .newYear(_, let countdown): return countdown
        default: return false
        }
    }

    /// The special day it celebrates (played once that day).
    var specialDay: SpecialDay? {
        switch self {
        case .independence: return .independence
        case .birthday: return .birthday
        case .newYear(_, let countdown): return countdown ? nil : .newYear
        default: return nil
        }
    }

    /// How long it may wait for the bar to be free (nobody touching it, no call...) before it is dropped.
    var patience: TimeInterval {
        switch self {
        case .plane: return 12 * 3600                          // the envelope stays in the pill meanwhile
        case .snap: return 4                                   // it answers what she just did
        case .surge: return 8
        case .fullCharge: return 15 * 60
        case .codeBlue: return 10 * 60                        // and asked again while she stays below 7%
        case .word: return 3
        case .independence, .birthday: return 4 * 3600
        case .newYear(_, let countdown): return countdown ? 2 : 4 * 3600
        case .familyLunch: return 45 * 60                      // most of her lunch, in case she is at the table a while
        case .familyDabke: return 20 * 60                      // the glow of just finishing a session
        case .goodNight: return 60 * 60                        // her own bedtime window
        case .mountainTrip: return 90 * 60                     // the Friday evening window
        }
    }

    /// The same kind does not play again within this.
    var cooldown: TimeInterval {
        switch self {
        case .plane: return 0
        case .snap: return 20
        case .surge: return 60
        case .fullCharge: return 3600
        case .codeBlue: return 10 * 60                        // and asked again while she stays below 7%
        case .word: return 10 * 60
        case .independence, .birthday, .newYear: return 12 * 3600
        case .familyLunch: return 20 * 3600                    // once that Sunday; the next one is a week away anyway
        case .familyDabke: return 20 * 3600                    // once a day (the count only reaches 4 once anyway)
        case .goodNight: return 20 * 3600                      // once a night
        case .mountainTrip: return 6 * 24 * 3600                // once that Friday; the next one is a week away anyway
        }
    }
}

// MARK: - The power source

/// The battery and the charger as they change. IOKit calls back on every change: no polling.
final class PowerWatch {
    var onChange: ((_ old: PowerState?, _ new: PowerState) -> Void)?
    private(set) var last: PowerState?
    private var source: CFRunLoopSource?

    func start() {
        guard source == nil else { return }
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        guard let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            Unmanaged<PowerWatch>.fromOpaque(ctx).takeUnretainedValue().changed()
        }, ctx)?.takeRetainedValue() else { Log.write("power watch: not available"); return }
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        source = src
        last = PowerMonitor.read()
    }

    private func changed() {
        let now = PowerMonitor.read()
        let old = last
        last = now
        onChange?(old, now)
    }

    /// What a change means for the moments (pure, for the preview).
    static func moments(old: PowerState?, new: PowerState, codeBlueArmed: Bool) -> [MomentRequest] {
        var out: [MomentRequest] = []
        guard let old else { return out }
        if new.onAC && !old.onAC { out.append(.surge) }
        if new.onAC && new.percent >= 100 && old.percent < 100 { out.append(.fullCharge) }
        // below 7%, unplugged: the cable, on every change while it lasts (the 10-minute cooldown spaces them out)
        if !new.onAC && new.percent < 7 && codeBlueArmed { out.append(.codeBlue(percent: new.percent)) }
        return out
    }
}

// MARK: - Screenshots

/// Her screenshots, for the snap: KeyWatch says a screenshot shortcut was pressed; this says when the shot was really
/// taken (at once for ⌘⇧3; for ⌘⇧4/5 when macOS shows its thumbnail, the file lands, or the clipboard changes) and
/// hands over the picture, downscaled. The picture is never kept or logged.
final class ScreenshotWatch {
    var onShot: (() -> Void)?
    var onImage: ((CGImage) -> Void)?

    private var pendingSince: Date?
    private var shotSeen = false
    private var toClipboard = false
    private var pasteCount = 0
    private var poll: Timer?
    private var generation = 0
    /// Folder listings and picture decoding happen here, never on the main thread: the first read of a protected
    /// folder (the Desktop) blocks behind macOS's permission prompt, and the app must not freeze meanwhile.
    private let io = DispatchQueue(label: "ca.loulou.touchbar.screenshots")
    private var known: Set<String> = []          // io queue only
    private var looking = false                  // a folder look is under way (main thread)
    private var folderErrorLogged = false        // io queue only

    /// Where macOS saves screenshots (her choice in the screenshot toolbar; the Desktop by default).
    static var folder: URL {
        if let p = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"), !p.isEmpty {
            return URL(fileURLWithPath: (p as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    }

    /// A screenshot shortcut (⌘⇧3/4/5, ⌃ for the clipboard).
    func shortcut(_ n: Int, toClipboard clip: Bool) {
        generation += 1
        let gen = generation
        pendingSince = Date()
        shotSeen = false
        toClipboard = clip
        pasteCount = NSPasteboard.general.changeCount
        looking = false
        if !clip { io.async { [weak self] in self?.known = Set(self?.listing() ?? []) ; _ = gen } }
        if n == 3 { shot() }                         // the whole screen is taken the moment the keys go down
        poll?.invalidate()
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.check() }
        RunLoop.main.add(t, forMode: .common)
        poll = t
    }

    private func shot() {
        guard !shotSeen else { return }
        shotSeen = true
        onShot?()
    }

    private func finish() { poll?.invalidate(); poll = nil; pendingSince = nil; generation += 1 }

    private func check() {
        guard let since = pendingSince else { finish(); return }
        // ⌘⇧4 waits while she picks a region; give up after a minute (she pressed Escape, or recorded a video)
        if Date().timeIntervalSince(since) > 60 { finish(); return }
        if toClipboard {
            let pb = NSPasteboard.general
            guard pb.changeCount != pasteCount else { return }
            pasteCount = pb.changeCount
            // the bytes here, the decoding off the main thread
            guard let data = pb.data(forType: .png) ?? pb.data(forType: .tiff) else { return }
            let gen = generation
            io.async { [weak self] in
                let cg = Self.downscale(data: data)
                DispatchQueue.main.async { [weak self] in
                    guard let self, gen == self.generation else { return }
                    self.shot()
                    if let cg { self.onImage?(cg) }
                    self.finish()
                }
            }
            return
        }
        if !shotSeen && Self.thumbnailShowing() { shot() }
        // the file (after the thumbnail, ~5 s later, unless she clicked it or turned thumbnails off), looked for off
        // the main thread, one look at a time
        guard !looking else { return }
        looking = true
        let gen = generation
        io.async { [weak self] in
            guard let self else { return }
            let now = self.listing()
            let new = now.first { !self.known.contains($0) && Self.isImage($0) }
            let cg = new.flatMap { Self.downscale(url: Self.folder.appendingPathComponent($0)) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.looking = false
                guard gen == self.generation, new != nil else { return }
                self.shot()
                if let cg { self.onImage?(cg) }
                self.finish()
            }
        }
    }

    private func listing() -> [String] {
        do { return try FileManager.default.contentsOfDirectory(atPath: Self.folder.path) }
        catch {
            if !folderErrorLogged { folderErrorLogged = true; Log.write("snap: cannot read the screenshot folder (\((error as NSError).code))") }
            return []
        }
    }

    static func isImage(_ name: String) -> Bool {
        ["png", "jpg", "jpeg", "heic", "tiff", "tif", "pdf"].contains((name as NSString).pathExtension.lowercased())
    }

    /// macOS's floating thumbnail (a small window of screencaptureui) appears the moment a ⌘⇧4/5 shot is taken.
    static func thumbnailShowing() -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return false }
        return list.contains { w in
            guard (w[kCGWindowOwnerName as String] as? String) == "screencaptureui",
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { return false }
            return (b["Width"] ?? 0) < 600 && (b["Height"] ?? 0) < 400 && (b["Width"] ?? 0) > 40
        }
    }

    /// The picture, small enough to draw every frame on the bar (the scene downscales it again to its polaroid).
    static func downscale(url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceThumbnailMaxPixelSize: 2000,      // the scan shows it bar-wide
                                     kCGImageSourceCreateThumbnailWithTransform: true]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    static func downscale(data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 2000]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }
}

// MARK: - Secret words

/// The word she is typing right now, only until it ends (a space, Return, punctuation): never stored, never logged.
/// Repeated letters count once, so "yallaaa" is "yalla" and "mabroukkk" is "mabrouk".
struct SecretWordMatcher {
    private(set) var words: Set<String>
    private var buffer = ""

    init(words: [String]) { self.words = Set(words.map(Self.normal)) }

    static func normal(_ s: String) -> String {
        var out = ""
        for c in s.lowercased() where out.last != c { out.append(c) }
        return out
    }

    /// A key; returns the secret word it just finished, if it was one (normalised).
    mutating func key(_ k: KeyKind) -> String? {
        switch k {
        case .letter(let c?):
            buffer.append(contentsOf: String(c).lowercased())
            if buffer.count > 24 { buffer = String(buffer.suffix(24)) }
            return nil
        case .digit:
            buffer.append("#")                        // Arabizi digits (2ahwe); a digit word is never a secret word
            return nil
        case .backspace:
            if !buffer.isEmpty { buffer.removeLast() }
            return nil
        case .space, .enter, .tab, .other:
            let w = Self.normal(buffer)
            buffer = ""
            return words.contains(w) ? w : nil
        default:
            buffer = ""
            return nil
        }
    }
}

// MARK: - Special days

enum SpecialDay: String {
    case independence, birthday, newYear

    /// Today's, if any (her birthday from UserDefaults "birthday" = "MM-dd", written once by Ahmad's setup).
    static func on(_ date: Date, calendar: Calendar = .current, birthday: String?) -> SpecialDay? {
        let c = calendar.dateComponents([.month, .day], from: date)
        guard let m = c.month, let d = c.day else { return nil }
        if m == 11 && d == 22 { return .independence }
        if m == 1 && d == 1 { return .newYear }
        if let b = birthday, b == String(format: "%02d-%02d", m, d) { return .birthday }
        return nil
    }

    /// 23:59:50 on 31 December: the countdown starts (the moment counts 10 to 0 itself).
    static func countdownStarts(_ date: Date, calendar: Calendar = .current) -> Bool {
        let c = calendar.dateComponents([.month, .day, .hour, .minute, .second], from: date)
        return c.month == 12 && c.day == 31 && c.hour == 23 && c.minute == 59 && (c.second ?? 0) >= 50
    }
}
