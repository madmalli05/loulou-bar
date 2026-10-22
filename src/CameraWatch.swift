import CoreMediaIO
import Foundation

// ===========================================================================
// CameraWatch: is any camera on (FaceTime HD, a USB webcam, her iPhone as a
// Continuity Camera)?
//
// CoreMediaIO tells us, without a permission prompt (probed on her Mac): each
// video device has "is running somewhere", and the system object announces
// devices coming and going. Property listeners first, because they cost nothing
// while nothing happens. A 2 s poll of the same property is the fallback, used
// only when a listener cannot be registered or when the app asks for it
// (pollOnly): the listener for the built-in camera could not be exercised from
// ssh (nothing there can turn the camera on), so `SIGNALS="live 60" bash
// tools/preview.sh signals_audio out.png` runs both side by side on her Mac and reports whether the
// listener saw every change the poll saw. If it does not, set pollOnly.
// ===========================================================================

final class CameraWatch {
    /// Fires on the main thread, on a change (and once at start).
    var onCamera: ((Bool) -> Void)?
    private(set) var cameraOn = false
    /// Poll every 2 s instead of trusting the listeners (a test flag, or if her Mac shows they stay quiet). Set before start().
    var pollOnly = false
    /// How many video devices are being watched (for the log and the live harness).
    private(set) var deviceCount = 0

    private var devices: [CMIOObjectID]?   // nil until the first scan, so even "no cameras" gets set up
    private var systemListener: CMIOObjectPropertyListenerBlock?
    private var deviceListener: CMIOObjectPropertyListenerBlock?
    private var poll: Timer?
    private var published = false
    private var fake: Bool?

    private static let system = CMIOObjectID(kCMIOObjectSystemObject)

    private static func address(_ selector: Int) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(selector),
                                  mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                  mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }

    func start() {
        guard systemListener == nil, poll == nil else { return }
        if !pollOnly {
            let listener: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in self?.rescan() }
            var a = Self.address(kCMIOHardwarePropertyDevices)
            if CMIOObjectAddPropertyListenerBlock(Self.system, &a, .main, listener) == noErr { systemListener = listener }
        }
        rescan()
    }

    func stop() {
        if let l = systemListener {
            var a = Self.address(kCMIOHardwarePropertyDevices)
            CMIOObjectRemovePropertyListenerBlock(Self.system, &a, .main, l)
        }
        systemListener = nil
        detach()
        poll?.invalidate(); poll = nil
        published = false
    }

    /// Test hook (--fake-camera): pin the answer; real changes are then ignored.
    func simulateCamera(_ on: Bool) {
        fake = on
        Log.write("camera: \(on ? "on" : "off") (fake)")
        publish(on)
    }

    /// Reads "running somewhere" on every video device right now (also what the poll does).
    static func anyRunning(_ ids: [CMIOObjectID]) -> Bool {
        ids.contains { id in
            var a = address(kCMIODevicePropertyDeviceIsRunningSomewhere)
            var value: UInt32 = 0, used: UInt32 = 0
            return CMIOObjectGetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &value) == noErr && value != 0
        }
    }

    static func videoDevices() -> [CMIOObjectID] {
        var a = address(kCMIOHardwarePropertyDevices)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &a, 0, nil, size, &used, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(used) / MemoryLayout<CMIOObjectID>.size))
    }

    // MARK: -

    /// The device list changed (a USB or Continuity camera came or went): watch the new list, then re-read.
    private func rescan() {
        let ids = Self.videoDevices()
        if ids != devices {
            detach()
            devices = ids
            deviceCount = ids.count
            var listening = !pollOnly && systemListener != nil
            if listening {
                let listener: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in self?.refresh() }
                for id in ids {
                    var a = Self.address(kCMIODevicePropertyDeviceIsRunningSomewhere)
                    if CMIOObjectAddPropertyListenerBlock(id, &a, .main, listener) != noErr { listening = false }
                }
                deviceListener = listener
            }
            setPolling(!listening)
            Log.write("camera: watching \(ids.count) video device(s) by \(listening ? "listener" : "2 s poll")")
        }
        refresh()
    }

    private func detach() {
        if let l = deviceListener {
            for id in devices ?? [] {
                var a = Self.address(kCMIODevicePropertyDeviceIsRunningSomewhere)
                CMIOObjectRemovePropertyListenerBlock(id, &a, .main, l)
            }
        }
        deviceListener = nil
        devices = nil
    }

    private func setPolling(_ on: Bool) {
        guard on != (poll != nil) else { return }
        poll?.invalidate(); poll = nil
        guard on else { return }
        // the poll also rescans, since without a system listener nobody announces a new camera
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.rescan() }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        poll = t
    }

    private func refresh() {
        guard fake == nil else { return }
        let on = Self.anyRunning(devices ?? [])
        if !published || on != cameraOn { Log.write("camera: \(on ? "on" : "off")") }
        publish(on)
    }

    private func publish(_ on: Bool) {
        let changed = !published || on != cameraOn
        published = true
        cameraOn = on
        if changed { onCamera?(on) }
    }
}
