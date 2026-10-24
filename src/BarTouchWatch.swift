import Cocoa
import IOKit
import IOKit.hid

// ===========================================================================
// BarTouchWatch: is anyone touching the Touch Bar? Anywhere on it: her own bar, the Control Strip's brightness and
// volume, the doctor, another app's buttons. A moment (Moments.swift) never takes the bar while it is being touched.
//
// The Touch Bar is its own touch device (an AppleMultitouchDevice, its sensor 232 x 8 mm, next to the trackpad's).
// Measured on her bar (v1.39.1's --probe-touches, Ahmad sliding brightness and volume and tapping the doctor):
//   mt    MultitouchSupport's contact frames from that device: 563 frames. THE way (the device is picked by its
//         sensor's shape: very wide, short).
//   idle  the HID system's idle time resetting while the keyboard and the pointer were still: 10 of them. The
//         fallback, used only if mt cannot start.
//   hid   a listen-only HID manager on its digitizer: opened fine, heard nothing. Dropped.
// Nothing is seized or changed, and no touch position is kept or logged: only when the last touch was.
// ===========================================================================

final class BarTouchWatch {

    /// When the bar was last touched, by any method that works (nil: no method has seen a touch yet).
    private(set) var lastTouch: CFTimeInterval?
    /// What each method has seen (the probe's log line).
    private(set) var hidValues = 0, mtFrames = 0, idleResets = 0
    private(set) var methods: [String] = []

    func secondsSinceTouch(now: CFTimeInterval = CACurrentMediaTime()) -> CFTimeInterval {
        lastTouch.map { now - $0 } ?? .infinity
    }

    /// When her last few touches ended, for the 🐞 bug mark (BugMark.swift).
    private(set) var times = TouchTimes()

    /// How long before the 🐞 tap at `tap` her last touches BEFORE it ended, newest first. Not secondsSinceTouch(): the
    /// tap is itself a touch on the bar, so that always read 0 s at a mark.
    func touchesBefore(tapAt tap: CFTimeInterval = CACurrentMediaTime()) -> [CFTimeInterval] { times.before(tapAt: tap) }

    private var manager: IOHIDManager?
    private var idleTimer: Timer?
    private var lastIdle: Double = 0
    private var mtDevices: [UnsafeMutableRawPointer] = []
    /// The device list MultitouchSupport handed over: kept, so the devices the callbacks are registered on stay alive.
    private var mtList: [AnyObject] = []

    /// Started for good (not just probed): restarts after a wake keep trying until the bar's device is back.
    private var wantsMT = false
    private var retry: DispatchWorkItem?
    private var probing = false

    func start(probe: Bool = false) {
        guard methods.isEmpty else { return }
        wantsMT = true
        probing = probe
        if probe { startHID() }
        startMultitouch()
        if probe || methods.isEmpty { startIdle() }
        Log.write("bar touches: listening by \(methods.isEmpty ? "nothing" : methods.joined(separator: ", "))")
    }

    /// A touch was heard (by `how`: hid, mt or idle). Called on the main thread.
    func touched(_ how: String, at now: CFTimeInterval = CACurrentMediaTime()) {
        lastTouch = now
        times.heard(at: now)
        switch how {
        case "hid": hidValues += 1
        case "mt": mtFrames += 1
        default: idleResets += 1
        }
    }

    // MARK: hid

    private func startHID() {
        let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let match: [String: Any] = [kIOHIDDeviceUsagePageKey: 0x0D, kIOHIDDeviceUsageKey: 0x04]
        IOHIDManagerSetDeviceMatching(m, match as CFDictionary)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputValueCallback(m, { ctx, _, _, _ in
            guard let ctx else { return }
            Unmanaged<BarTouchWatch>.fromOpaque(ctx).takeUnretainedValue().touched("hid")
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let r = IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone))
        let n = (IOHIDManagerCopyDevices(m) as? Set<IOHIDDevice>)?.count ?? 0
        Log.write("bar touches: hid open \(r == kIOReturnSuccess ? "ok" : String(format: "0x%08x", r)), \(n) device(s)")
        if r == kIOReturnSuccess && n > 0 { manager = m; methods.append("hid") }
    }

    /// After a wake the touch devices can come back as new objects: stop listening to the old ones and start again.
    func restartAfterWake() { restart(attempt: 0) }

    private func restart(attempt: Int) {
        guard wantsMT else { return }
        retry?.cancel()
        if let lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW),
           let pStop = dlsym(lib, "MTDeviceStop") {
            let stop = unsafeBitCast(pStop, to: Stop.self)
            for dev in mtDevices { _ = stop(dev) }
        }
        mtDevices = []
        mtList = []
        methods.removeAll { $0 == "mt" }
        startMultitouch()
        if mtDevices.isEmpty {
            if idleTimer == nil { startIdle() }            // hear what we can meanwhile
            let delays: [Double] = [5, 15, 60]
            if attempt < delays.count {
                let w = DispatchWorkItem { [weak self] in self?.restart(attempt: attempt + 1) }
                retry = w
                DispatchQueue.main.asyncAfter(deadline: .now() + delays[attempt], execute: w)
            }
        } else if !probing, let t = idleTimer {
            t.invalidate(); idleTimer = nil                 // mt is back: no need for the idle poll
            methods.removeAll { $0 == "idle" }
        }
        Log.write("bar touches: listening again after a wake (\(methods.isEmpty ? "nothing yet" : methods.joined(separator: ", ")))")
    }

    // MARK: mt (MultitouchSupport, private)

    private typealias Stop = @convention(c) (UnsafeMutableRawPointer) -> Int32

    private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    private typealias Register = @convention(c) (UnsafeMutableRawPointer, ContactCallback) -> Void
    private typealias Start = @convention(c) (UnsafeMutableRawPointer, Int32) -> Int32
    private typealias Dimensions = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32
    fileprivate typealias ContactCallback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32

    private func startMultitouch() {
        guard let lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW),
              let pList = dlsym(lib, "MTDeviceCreateList"), let pReg = dlsym(lib, "MTRegisterContactFrameCallback"),
              let pStart = dlsym(lib, "MTDeviceStart") else { Log.write("bar touches: mt not available"); return }
        let createList = unsafeBitCast(pList, to: CreateList.self)
        let register = unsafeBitCast(pReg, to: Register.self)
        let startDevice = unsafeBitCast(pStart, to: Start.self)
        let dims = dlsym(lib, "MTDeviceGetSensorSurfaceDimensions").map { unsafeBitCast($0, to: Dimensions.self) }
        guard let list = createList()?.takeRetainedValue() as? [AnyObject] else { Log.write("bar touches: mt no devices"); return }
        mtList = list
        var described: [String] = []
        for d in list {
            let dev = Unmanaged.passUnretained(d).toOpaque()
            var w: Int32 = 0, h: Int32 = 0
            _ = dims?(dev, &w, &h)
            described.append("\(w)x\(h)")
            // the Touch Bar's sensor is ~10x wider than tall; a trackpad is ~1.5x
            guard h > 0, w / max(h, 1) >= 6 else { continue }
            BarTouchWatch.shared = self
            register(dev, { dev, _, n, _, _ in
                if n > 0 { DispatchQueue.main.async { BarTouchWatch.shared?.touched("mt") } }
                return 0
            })
            _ = startDevice(dev, 0)
            mtDevices.append(dev)
        }
        Log.write("bar touches: mt devices \(described.joined(separator: ", ")), watching \(mtDevices.count)")
        if !mtDevices.isEmpty { methods.append("mt") }
    }
    fileprivate static weak var shared: BarTouchWatch?

    // MARK: idle

    /// The HID system's idle time (seconds since any input at all).
    static func hidIdle() -> Double? {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"), &it) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(it) }
        let entry = IOIteratorNext(it)
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        guard let v = IORegistryEntryCreateCFProperty(entry, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber
        else { return nil }
        return v.doubleValue / 1_000_000_000
    }

    private func startIdle() {
        guard Self.hidIdle() != nil else { return }
        methods.append("idle")
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.checkIdle() }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        idleTimer = t
    }

    private func checkIdle() {
        guard let idle = Self.hidIdle() else { return }
        defer { lastIdle = idle }
        // input just happened (the idle time fell back to ~0) ...
        guard idle < 0.3, lastIdle >= 0.3 else { return }
        // ... and it was neither a key nor the pointer (both still for over a second): the Touch Bar
        let src = CGEventSourceStateID.hidSystemState
        let keys = CGEventSource.secondsSinceLastEventType(src, eventType: .keyDown)
        let flags = CGEventSource.secondsSinceLastEventType(src, eventType: .flagsChanged)
        let move = CGEventSource.secondsSinceLastEventType(src, eventType: .mouseMoved)
        let click = CGEventSource.secondsSinceLastEventType(src, eventType: .leftMouseDown)
        let scroll = CGEventSource.secondsSinceLastEventType(src, eventType: .scrollWheel)
        if min(keys, flags, move, click, scroll) > 1.0 { touched("idle") }
    }

    /// The probe's summary line (--probe-touches).
    var summary: String { "hid \(hidValues) values, mt \(mtFrames) frames, idle \(idleResets) resets with keyboard and pointer still" }
}


/// The Touch Bar's last few touches, as when each one ended (no position, nothing else). A touch is a run of contact
/// frames with no gap of `gap` or more between them (MultitouchSupport sends one every few ms while a finger is on the
/// bar); an idle reset (the fallback) is a touch of its own. Pure: the harness feeds it times (tools/preview/bugmark.swift).
struct TouchTimes {
    static let gap: CFTimeInterval = 0.25
    /// Touches kept: the 🐞 tap and the three before it.
    static let kept = 4
    /// The most a mark lists.
    static let shown = 3
    /// A touch that ended this close to a mark is the 🐞 tap itself (heard from touch-down on; the scrubber reports the
    /// tap at touch-up, so its frames are in by then).
    static let tapSlack: CFTimeInterval = 1

    /// When each of the last `kept` touches ended (the newest: its last frame so far), oldest first.
    private(set) var ends: [CFTimeInterval] = []

    mutating func heard(at t: CFTimeInterval) {
        if let last = ends.last, t - last < Self.gap {           // the same touch still (or a frame out of order)
            ends[ends.count - 1] = max(last, t)
            return
        }
        ends.append(t)
        if ends.count > Self.kept { ends.removeFirst(ends.count - Self.kept) }
    }

    /// How long before `tap` the touches before it ended, newest first, at most `shown`. The tap is left out (the newest
    /// touch, if it ended within tapSlack), so a mark says what she did BEFORE it; if the tap was not heard, every
    /// touch kept is from before it.
    func before(tapAt tap: CFTimeInterval) -> [CFTimeInterval] {
        var e = ends
        if let last = e.last, tap - last <= Self.tapSlack { e.removeLast() }
        return Array(e.reversed().prefix(Self.shown).map { max(0, tap - $0) })
    }
}
