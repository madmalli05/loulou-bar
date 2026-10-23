import Cocoa
import Carbon
import IOKit.hid

// ===========================================================================
// KeyWatch -- the bar reacts to her typing.
//
// A listen-only event tap (it can never change or swallow a key) on the main
// run loop. Ahmad is fine with the app knowing which keys, but a character only
// lives as long as its event: it is handed to onKey and never stored or logged.
// Password fields turn on Secure Input, which blinds every tap -- as it should.
//
// Input Monitoring is asked for once. Until it is granted, the permission is
// re-checked every 60 s and the tap starts the moment it is (no relaunch).
//
// TypingRhythm turns the key stream into moments (typing, on fire, a burst of
// backspaces, a long message sent, a pause). It is a pure struct that takes
// the time as an argument, so the preview can type for minutes in an instant.
// Nothing polls: one timer waits for the next moment that is due, and none is
// pending once she has paused.
// ===========================================================================

enum KeyKind: Equatable {
    case letter(Character?), digit, space, backspace, enter, tab, arrow, escape, other
    case copy, paste, cut, undo, redo, save, selectAll, find
    case capsLock(Bool)
    /// ⌘⇧3 (whole screen), ⌘⇧4 (a region or a window), ⌘⇧5 (the screenshot toolbar); `toClipboard` with ⌃ held.
    case screenshot(Int, toClipboard: Bool)

    // Physical key codes (kVK_*), the same on every layout.
    static let codeReturn = 36, codeTab = 48, codeSpace = 49, codeDelete = 51, codeEscape = 53
    static let codeCapsLock = 57, codeKeypadEnter = 76, codeForwardDelete = 117
    static let arrows: ClosedRange<Int> = 123...126
    /// ANSI positions of the shortcut letters, for when the layout's character is not a Latin
    /// letter (Arabic): macOS then takes ⌘ shortcuts from the US position, and so do we.
    static let ansiLetters: [Int: Character] = [0: "a", 1: "s", 3: "f", 6: "z", 7: "x", 8: "c", 9: "v"]

    /// A key press, from its key code, the modifiers held and the character the layout gives (if any).
    static let screenshotKeys: [Int: Int] = [20: 3, 21: 4, 23: 5]   // kVK_ANSI_3, _4, _5: the same on every layout

    static func classify(keyCode: Int, flags: CGEventFlags, char: Character?) -> KeyKind {
        if flags.contains(.maskCommand), flags.contains(.maskShift), let n = screenshotKeys[keyCode] {
            return .screenshot(n, toClipboard: flags.contains(.maskControl))
        }
        if flags.contains(.maskCommand) {
            let latin = char.flatMap { $0.isASCII && $0.isLetter ? Character($0.lowercased()) : nil }
            switch latin ?? ansiLetters[keyCode] {
            case "c": return .copy
            case "v": return .paste
            case "x": return .cut
            case "z": return flags.contains(.maskShift) ? .redo : .undo
            case "s": return .save
            case "a": return .selectAll
            case "f": return .find
            default:  return .other
            }
        }
        switch keyCode {
        case codeReturn, codeKeypadEnter: return .enter
        case codeTab:                     return .tab
        case codeSpace:                   return .space
        case codeDelete:                  return .backspace
        case codeEscape:                  return .escape
        case arrows:                      return .arrow
        default: break
        }
        guard let c = char else { return .other }
        if c.isLetter { return .letter(c) }
        if c.isNumber { return .digit }
        return .other
    }
}

struct KeyEvent {
    var kind: KeyKind
    /// Writes a character (letters, digits, space, punctuation; not with ⌘ or ⌃ held).
    var printable: Bool
    /// Held down and repeating.
    var isRepeat: Bool
    var time: TimeInterval

    init(kind: KeyKind, printable: Bool, isRepeat: Bool = false, time: TimeInterval) {
        self.kind = kind; self.printable = printable; self.isRepeat = isRepeat; self.time = time
    }

    /// A key press as the tap sees it.
    init(keyCode: Int, flags: CGEventFlags, char: Character?, isRepeat: Bool, time: TimeInterval) {
        let kind = KeyKind.classify(keyCode: keyCode, flags: flags, char: char)
        let command = flags.contains(.maskCommand) || flags.contains(.maskControl)
        var printable = false
        switch kind {
        case .letter, .digit, .space: printable = !command
        // punctuation, but not a control character or the private-use codes of F-keys and forward delete
        case .other: printable = !command && char.map { $0.unicodeScalars.allSatisfy {
                         let c = $0.properties.generalCategory
                         return !$0.properties.isWhitespace && c != .control && c != .privateUse } } ?? false
        default: break
        }
        self.init(kind: kind, printable: printable, isRepeat: isRepeat, time: time)
    }
}

enum RhythmEvent: Equatable {
    case typingStarted, typingStopped
    case onFire, cooled
    case backspaceBurst
    case longMessageSent
    case pause
}

struct TypingRhythm {
    static let typingWindow: TimeInterval = 1.5
    static let wpmWindow: TimeInterval = 10
    // Ahmad, after trying it: easier to catch fire (was 60 wpm for 20 s). Cools below 25 so it does not flicker at the edge.
    static let fireWPM = 37.0, fireAfter: TimeInterval = 12, coolAfter: TimeInterval = 3, coolWPM = 25.0
    static let burstCount = 4, burstWindow: TimeInterval = 1.5
    static let longMessage = 40
    static let pauseAfter: TimeInterval = 5

    private(set) var typing = false
    private(set) var onFire = false
    private var lastKey: TimeInterval?
    private var pauseDue = false
    private var burstStart: TimeInterval?          // first key after the last pause, for the early wpm
    private var fireSince: TimeInterval?
    private var sinceSend = 0                      // printable keys since the last Enter or pause
    private var backspaces: [TimeInterval] = []    // the last few, within the burst window
    private var burstFired = false                 // this run of backspaces has had its burst

    /// Printable keys of the last 10 s, in a fixed ring (no allocation per key; 256 is ~300 wpm).
    private var ring = [TimeInterval](repeating: 0, count: 256)
    private var head = 0, count = 0

    /// Words per minute over the last 10 s (5 characters = 1 word). During the first seconds of a burst it
    /// counts the gaps since its first key over the time actually typed, so it is right from the start
    /// instead of climbing for 10 s.
    func wpm(at t: TimeInterval) -> Double {
        var n = 0
        for i in 0..<count where ring[(head + i) % ring.count] > t - Self.wpmWindow { n += 1 }
        let typed = t - (burstStart ?? t)
        let chars = typed < Self.wpmWindow ? max(n - 1, 0) : n
        return Double(chars) / 5 * 60 / min(Self.wpmWindow, max(2, typed))
    }

    mutating func key(_ e: KeyEvent) -> [RhythmEvent] {
        let t = e.time
        var out = tick(at: t)
        if e.kind == .backspace {
            // One burst per run of backspaces: holding Delete repeats ~10-30 times a second, and that is one
            // moment for the mug, not one every 4 repeats. A run ends with a 1.5 s break from Delete.
            if let prev = backspaces.last, t - prev > Self.burstWindow { burstFired = false }
            backspaces.append(t)
            backspaces.removeAll { $0 <= t - Self.burstWindow }
            if !burstFired && backspaces.count >= Self.burstCount { out.append(.backspaceBurst); burstFired = true }
        }
        // Holding a key down is not typing (a held backspace still counts towards a burst above).
        let typed = e.printable || e.kind == .backspace || e.kind == .enter
        guard typed, !e.isRepeat else { return out }

        if !typing { typing = true; out.append(.typingStarted) }
        if burstStart == nil { burstStart = t }
        lastKey = t
        pauseDue = true
        if e.printable {
            sinceSend += 1
            if count == ring.count { head = (head + 1) % ring.count; count -= 1 }
            ring[(head + count) % ring.count] = t
            count += 1
            while count > 0 && ring[head] <= t - Self.wpmWindow { head = (head + 1) % ring.count; count -= 1 }
        }
        if e.kind == .enter {
            if sinceSend >= Self.longMessage { out.append(.longMessageSent) }
            sinceSend = 0
        }
        if onFire {
            // a 3 s pause cools her (tick), and so does slowing right down while still typing
            if wpm(at: t) < Self.coolWPM { onFire = false; fireSince = nil; out.append(.cooled) }
        } else {
            if wpm(at: t) >= Self.fireWPM {
                if fireSince == nil { fireSince = t }
                if let s = fireSince, t - s >= Self.fireAfter { onFire = true; out.append(.onFire) }
            } else {
                fireSince = nil
            }
        }
        return out
    }

    /// The moments that have come due by `t` with no key since: stopped, cooled, paused.
    /// (Compared as `t >= last + window`, the same sum nextDue returns, so a timer set for it always fires it.)
    mutating func tick(at t: TimeInterval) -> [RhythmEvent] {
        guard let last = lastKey else { return [] }
        var out: [RhythmEvent] = []
        if typing && t >= last + Self.typingWindow { typing = false; out.append(.typingStopped) }
        if t >= last + Self.coolAfter {
            if onFire { onFire = false; out.append(.cooled) }
            fireSince = nil
        }
        if pauseDue && t >= last + Self.pauseAfter {
            pauseDue = false
            sinceSend = 0
            burstStart = nil
            count = 0                              // the next burst's wpm starts fresh
            out.append(.pause)
        }
        return out
    }

    /// When tick() next has something to say; nil once she has paused.
    var nextDue: TimeInterval? {
        guard let last = lastKey else { return nil }
        if typing { return last + Self.typingWindow }
        if onFire { return last + Self.coolAfter }
        return pauseDue ? last + Self.pauseAfter : nil
    }
}

final class KeyWatch {

    var onKey: ((KeyEvent) -> Void)?
    var onRhythm: ((RhythmEvent) -> Void)?
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var log: (String) -> Void = { Log.write($0) }

    private(set) var rhythm = TypingRhythm()
    private(set) var running = false
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var due: Timer?
    private var permissionTimer: Timer?
    private var fake: Timer?
    private var chars = [UniChar](repeating: 0, count: 4)
    private var refusalLogged = false

    // The tap holds this object unretained: never let it outlive us.
    deinit { stop() }

    /// Password fields block every tap; worth knowing when reading the log.
    var isSecureInput: Bool { IsSecureEventInputEnabled() }

    var wpm: Double { rhythm.wpm(at: now()) }

    /// Asks for Input Monitoring once, then starts the tap, now or as soon as it is granted.
    func start() {
        guard !running, permissionTimer == nil else { return }
        let access = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)
        if access == kIOHIDAccessTypeUnknown {
            log("keys: asking for Input Monitoring")
            _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        }
        if access == kIOHIDAccessTypeGranted, startTap() { return }
        log("keys: waiting for Input Monitoring (rechecked every 60 s)")
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            guard let self, IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted,
                  self.startTap() else { return }
            self.permissionTimer?.invalidate(); self.permissionTimer = nil
        }
        t.tolerance = 10                                    // no hurry: let macOS batch this wake-up
        RunLoop.main.add(t, forMode: .common)
        permissionTimer = t
    }

    func stop() {
        permissionTimer?.invalidate(); permissionTimer = nil
        due?.invalidate(); due = nil
        fake?.invalidate(); fake = nil
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        tap = nil; source = nil
        running = false
    }

    private func startTap() -> Bool {
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                        eventsOfInterest: mask, callback: keyTapCallback,
                                        userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            // once: the 60 s retry must not fill the log if macOS wants a relaunch first
            if !refusalLogged { refusalLogged = true; log("keys: event tap refused (Input Monitoring not active yet)") }
            return false
        }
        let s = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), s, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        tap = t; source = s; running = true
        log("keys: watching (secure input \(isSecureInput ? "on" : "off"))")
        return true
    }

    /// Runs for every key on the main thread: kept tiny, and the character is never kept.
    func handle(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            log("keys: tap re-enabled (\(type == .tapDisabledByTimeout ? "timeout" : "user input"))")
            return
        }
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags
        if type == .flagsChanged {
            guard code == KeyKind.codeCapsLock else { return }
            deliver(KeyEvent(kind: .capsLock(flags.contains(.maskAlphaShift)), printable: false, time: now()))
            return
        }
        var n = 0
        chars.withUnsafeMutableBufferPointer { event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &n, unicodeString: $0.baseAddress) }
        let char: Character? = n == 1 ? Unicode.Scalar(chars[0]).map(Character.init) : nil
        deliver(KeyEvent(keyCode: code, flags: flags, char: char,
                         isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0, time: now()))
    }

    private func deliver(_ e: KeyEvent) {
        onKey?(e)
        for r in rhythm.key(e) { onRhythm?(r) }
        if due == nil { armDue() }
    }

    /// One timer for the next moment (stopped, cooled, paused); keys in between just move it later.
    private func armDue() {
        guard let at = rhythm.nextDue else { return }
        let t = Timer(timeInterval: max(0.05, at - now()), repeats: false) { [weak self] _ in
            guard let self else { return }
            self.due = nil
            for r in self.rhythm.tick(at: self.now()) { self.onRhythm?(r) }
            self.armDue()
        }
        RunLoop.main.add(t, forMode: .common)
        due = t
    }

    // MARK: - test hooks

    /// Types for real-bar tests without a keyboard: letters with a space after every fifth key at `wpm`,
    /// through exactly the same path as real keys, for `seconds`, then a long message is "sent".
    func simulateTyping(wpm: Double, seconds: TimeInterval) {
        fake?.invalidate()
        let start = now()
        var i = 0
        log(String(format: "keys: simulating %.0f wpm for %.0f s", wpm, seconds))
        let t = Timer(timeInterval: 60 / (wpm * 5), repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            if self.now() - start >= seconds {
                timer.invalidate(); self.fake = nil
                self.deliver(KeyEvent(kind: .enter, printable: false, time: self.now()))
                return
            }
            i += 1
            let kind: KeyKind = i % 6 == 0 ? .space : .letter("a")
            self.deliver(KeyEvent(kind: kind, printable: true, time: self.now()))
        }
        RunLoop.main.add(t, forMode: .common)
        fake = t
    }

    /// A burst of backspaces, as after a typo.
    func simulateBackspaces(_ n: Int = 5) {
        for k in 0..<n {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12 * Double(k)) { [weak self] in
                guard let self else { return }
                self.deliver(KeyEvent(kind: .backspace, printable: false, time: self.now()))
            }
        }
    }
}

/// The tap's C callback: hands the event to its KeyWatch and lets it through untouched (listen-only).
private func keyTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                            refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if let refcon { Unmanaged<KeyWatch>.fromOpaque(refcon).takeUnretainedValue().handle(type, event) }
    return Unmanaged.passUnretained(event)
}
