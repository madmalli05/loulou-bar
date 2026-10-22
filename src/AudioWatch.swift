import CoreAudio
import Foundation

// ===========================================================================
// AudioWatch: are her headphones on, and is something playing?
//
// Nothing polls. CoreAudio calls back when the default output changes, when
// the device list changes, and when the current output starts or stops
// running; the listeners move with the default device. Reading these needs no
// permission (probed on her Mac over ssh: no prompt).
//
// soundPlaying is "the default output is running somewhere", debounced: on
// after 1.5 s of running, off after 3 s idle. It is the device being OPEN, not
// sound being audible, so these read as playing (known false positives):
//   - a paused video or song for a few seconds to ~30 s after the pause
//     (Safari, Music and Spotify keep the output open a while);
//   - a call or meeting app (Zoom, Teams, FaceTime) for its whole session,
//     even while nobody speaks;
//   - apps that hold the output open while silent (some games, DAWs, a web
//     page with an idle Web Audio context).
// Short system sounds (a notification, a key click) are under 1.5 s and do
// not count.
// ===========================================================================

/// Small CoreAudio readers, shared with MicBlow.
enum CoreAudioProps {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func uint32(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
                       _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var addr = address(selector, scope)
        guard id != kAudioObjectUnknown, AudioObjectHasProperty(id, &addr) else { return nil }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) == noErr ? value : nil
    }

    static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var addr = address(selector)
        guard id != kAudioObjectUnknown, AudioObjectHasProperty(id, &addr) else { return nil }
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(id, &addr, 0, nil, &size, $0) }
        return status == noErr ? value?.takeRetainedValue() as String? : nil
    }

    static func defaultDevice(output: Bool) -> AudioObjectID {
        let sel = output ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice
        return uint32(system, sel).map { AudioObjectID($0) } ?? kAudioObjectUnknown
    }

    static func isRunning(_ id: AudioObjectID) -> Bool {
        (uint32(id, kAudioDevicePropertyDeviceIsRunningSomewhere) ?? 0) != 0
    }

    /// 'hdpn' -> 0x6864706E, the way CoreAudio spells its four-character codes.
    static func fourCC(_ s: String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
}

/// What the default output is, and whether that means headphones. Pure, so the harness can test it.
struct OutputRoute: Equatable {
    var transport: UInt32
    var name: String
    /// The built-in output's data source: 'ispk' the speakers, 'hdpn' the headphone jack. nil when the device has none.
    var dataSource: UInt32?

    static let headphoneJack = CoreAudioProps.fourCC("hdpn")

    static func read(_ id: AudioObjectID) -> OutputRoute {
        OutputRoute(transport: CoreAudioProps.uint32(id, kAudioDevicePropertyTransportType) ?? 0,
                     name: CoreAudioProps.string(id, kAudioObjectPropertyName) ?? "?",
                     dataSource: CoreAudioProps.uint32(id, kAudioDevicePropertyDataSource, kAudioDevicePropertyScopeOutput))
    }

    /// Her Sony WH-CH720N is Bluetooth. Bluetooth speakers are told apart by name only (best effort: a speaker
    /// whose name says none of these, e.g. "JBL Flip 6", counts as headphones).
    var isHeadphones: Bool {
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return !Self.says(name, ["speaker", "soundbar", "sound bar", "homepod", "soundlink", "boombox"]) && !Self.hasWord(name, "tv")
        case kAudioDeviceTransportTypeBuiltIn:
            // Apple silicon shows a plugged jack as its own built-in device, "External Headphones"
            return dataSource == Self.headphoneJack || Self.says(name, ["headphone"])
        case kAudioDeviceTransportTypeUSB:
            return Self.says(name, ["headphone", "headset"])
        default:
            return false
        }
    }

    /// For the log: "bluetooth", "built-in", ...
    var kind: String {
        switch transport {
        case kAudioDeviceTransportTypeBluetooth: return "bluetooth"
        case kAudioDeviceTransportTypeBluetoothLE: return "bluetooth LE"
        case kAudioDeviceTransportTypeBuiltIn: return "built-in"
        case kAudioDeviceTransportTypeUSB: return "usb"
        case kAudioDeviceTransportTypeAirPlay: return "airplay"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
        case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate: return "virtual"
        default: return transport == 0 ? "none" : "other"
        }
    }

    private static func says(_ name: String, _ words: [String]) -> Bool {
        let n = name.lowercased()
        return words.contains { n.contains($0) }
    }
    /// "Samsung TV" but not "Steve's Headset": a whole word, not a substring.
    private static func hasWord(_ name: String, _ word: String) -> Bool {
        name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains { $0 == word }
    }
}

/// A raw on/off signal that only counts once it has held: true after `onAfter` seconds, false after `offAfter`.
/// Event-driven (one scheduled check per change, nothing ticking); the scheduler is injectable for the harness.
final class Debouncer {
    let onAfter: TimeInterval, offAfter: TimeInterval
    var schedule: (TimeInterval, @escaping () -> Void) -> Void = { delay, fn in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: fn)
    }
    var onChange: ((Bool) -> Void)?
    private(set) var value = false
    private var raw = false
    private var generation = 0

    init(onAfter: TimeInterval, offAfter: TimeInterval) { self.onAfter = onAfter; self.offAfter = offAfter }

    func feed(_ r: Bool) {
        guard r != raw else { return }
        raw = r
        generation += 1
        guard raw != value else { return }   // bounced back before the delay ran out: nothing changes
        let g = generation
        schedule(raw ? onAfter : offAfter) { [weak self] in
            guard let self, self.generation == g, self.raw != self.value else { return }
            self.value = self.raw
            self.onChange?(self.value)
        }
    }

    func reset() { generation += 1; raw = false; value = false }
}

final class AudioWatch {
    /// Both fire on the main thread, and only on a change (plus once at start for headphones).
    var onHeadphones: ((Bool, String) -> Void)?
    var onSound: ((Bool) -> Void)?

    private(set) var headphonesOn = false
    private(set) var deviceName = ""
    var soundPlaying: Bool { fakeSound ?? sound.value }

    let sound = Debouncer(onAfter: 1.5, offAfter: 3)

    private var device = AudioObjectID(kAudioObjectUnknown)
    private var systemListener: AudioObjectPropertyListenerBlock?
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var published = false
    private var fakeHeadphones: Bool?
    private var fakeSound: Bool?

    private static let systemProps = [CoreAudioProps.address(kAudioHardwarePropertyDefaultOutputDevice),
                                      CoreAudioProps.address(kAudioHardwarePropertyDevices)]
    private static let deviceProps = [CoreAudioProps.address(kAudioDevicePropertyDeviceIsRunningSomewhere),
                                      CoreAudioProps.address(kAudioDevicePropertyTransportType),
                                      CoreAudioProps.address(kAudioDevicePropertyDataSource, kAudioDevicePropertyScopeOutput)]

    init() {
        sound.onChange = { [weak self] on in
            guard let self, self.fakeSound == nil else { return }
            Log.write("audio: sound \(on ? "playing" : "stopped")")
            self.onSound?(on)
        }
    }

    func start() {
        guard systemListener == nil else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.follow() }
        for var a in Self.systemProps { AudioObjectAddPropertyListenerBlock(CoreAudioProps.system, &a, .main, listener) }
        systemListener = listener
        follow()
    }

    func stop() {
        if let l = systemListener {
            for var a in Self.systemProps { AudioObjectRemovePropertyListenerBlock(CoreAudioProps.system, &a, .main, l) }
        }
        systemListener = nil
        detach()
        sound.reset()
        published = false
    }

    // MARK: Test hooks (--fake-headphones, --fake-sound): pin the fact; real changes to it are then ignored.

    func simulateHeadphones(_ on: Bool, name: String = "WH-CH720N (fake)") {
        fakeHeadphones = on
        Log.write("audio: headphones \(on ? "on" : "off") (fake)")
        publishHeadphones(on, name)
    }

    func simulateSound(_ on: Bool) {
        fakeSound = on
        Log.write("audio: sound \(on ? "playing" : "stopped") (fake)")
        onSound?(on)
    }

    // MARK: -

    /// The default output may have changed (or the device list did): move the device listeners if so, then re-read.
    private func follow() {
        let id = CoreAudioProps.defaultDevice(output: true)
        if id != device {
            detach()
            device = id
            if id != kAudioObjectUnknown {
                let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.refresh() }
                // a device without a data source (Bluetooth) refuses that one listener; the others still work
                for var a in Self.deviceProps where AudioObjectHasProperty(id, &a) {
                    AudioObjectAddPropertyListenerBlock(id, &a, .main, listener)
                }
                deviceListener = listener
            }
        }
        refresh()
    }

    private func detach() {
        // no HasProperty filter here: a device that just went away (headphones off) answers no for everything
        if let l = deviceListener, device != kAudioObjectUnknown {
            for var a in Self.deviceProps { AudioObjectRemovePropertyListenerBlock(device, &a, .main, l) }
        }
        deviceListener = nil
        device = AudioObjectID(kAudioObjectUnknown)
    }

    private func refresh() {
        let route = OutputRoute.read(device)
        if fakeHeadphones == nil, !published || route.isHeadphones != headphonesOn || route.name != deviceName {
            Log.write("audio: output \(route.name) (\(route.kind)) -> headphones \(route.isHeadphones ? "on" : "off")")
            publishHeadphones(route.isHeadphones, route.name)
        }
        sound.feed(CoreAudioProps.isRunning(device))
    }

    private func publishHeadphones(_ on: Bool, _ name: String) {
        let changed = !published || on != headphonesOn
        published = true
        headphonesOn = on
        deviceName = name
        if changed { onHeadphones?(on, name) }
    }
}
