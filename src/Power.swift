import Cocoa
import IOKit.ps

// ===========================================================================
// PowerMonitor
//
// Built for an 88%-health cell in a country where mains is not a given.
// The number that matters is not "100%" -- it is "how long have I actually
// got", and whether that just changed.
// ===========================================================================

struct PowerState {
    var percent: Int
    var onAC: Bool
    var charging: Bool
    var minutesRemaining: Int?   // nil = still calculating

    var icon: String {
        if onAC { return charging ? "⚡️" : "🔌" }
        switch percent {
        case 0..<15:  return "🪫"
        default:      return "🔋"
        }
    }

    var color: NSColor {
        if onAC { return Palette.good }
        switch percent {
        case 0..<15:  return Palette.bad
        case 15..<35: return Palette.warn
        default:      return Palette.text
        }
    }

    /// "⚡️ 100%" on mains, "🔋 62% · 3h12m" on battery -- runtime is the
    /// useful part and only appears when it is actually meaningful.
    var display: String {
        var s = "\(icon) \(percent)%"
        if !onAC, let m = minutesRemaining, m > 0 {
            s += String(format: " · %dh%02dm", m / 60, m % 60)
        }
        return s
    }
}

enum PowerMonitor {

    /// Reads the internal battery straight from IOKit.
    ///
    /// This used to run `pmset -g batt` and call waitUntilExit() on the main
    /// thread. NSTask.waitUntilExit() keeps the main run loop spinning, so
    /// AppKit's own Touch Bar code (NSFunctionRow) ran in the MIDDLE of
    /// openBar() -> refresh() and found its function-row list mutated while it
    /// was enumerating it: an uncaught NSGenericException, SIGABRT. Seen once,
    /// on a wake/unlock greeting. A direct IOKit read does no I/O wait and
    /// never touches the run loop.
    static func read() -> PowerState {
        let fallback = PowerState(percent: 0, onAC: true, charging: false, minutesRemaining: nil)
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return fallback }

        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?
                    .takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType
            else { continue }

            let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = d[kIOPSMaxCapacityKey] as? Int ?? 100
            let pct = max > 0 ? Int((Double(cur) / Double(max) * 100).rounded()) : cur
            let onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false

            // minutes to empty; -1 while macOS is still working it out
            var mins: Int? = nil
            if !onAC, let m = d[kIOPSTimeToEmptyKey] as? Int, m > 0 { mins = m }

            return PowerState(percent: pct, onAC: onAC, charging: charging, minutesRemaining: mins)
        }
        return fallback
    }

    // --- transition logging -------------------------------------------------
    // Records every mains<->battery flip. Weeks of this reveals her own
    // typical cut windows, which is something no generic widget can know.

    private static var lastOnAC: Bool?

    /// Same rule as DeadlineStore: files in ~/Documents are only ever touched
    /// off the main thread, because macOS can hold open() there behind a
    /// consent prompt.
    private static let io = DispatchQueue(label: "ca.loulou.power.io", qos: .utility)
    private static let logURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Documents/loulou/power-log.tsv")

    /// Returns true if the mains state just changed (so the UI can shout).
    @discardableResult
    static func noteTransition(_ s: PowerState) -> Bool {
        defer { lastOnAC = s.onAC }
        guard let was = lastOnAC, was != s.onAC else { return false }

        let f = ISO8601DateFormatter()
        let line = "\(f.string(from: Date()))\t\(s.onAC ? "MAINS" : "BATTERY")\t\(s.percent)\n"
        if let data = line.data(using: .utf8) {
            io.async {
                try? FileManager.default.createDirectory(
                    at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                if FileManager.default.fileExists(atPath: logURL.path),
                   let h = try? FileHandle(forWritingTo: logURL) {
                    h.seekToEndOfFile(); h.write(data); try? h.close()
                } else {
                    try? data.write(to: logURL)
                }
            }
        }
        return true
    }
}
