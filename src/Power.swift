import Cocoa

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

    static func read() -> PowerState {
        let t = Process()
        t.launchPath = "/usr/bin/pmset"
        t.arguments = ["-g", "batt"]
        let p = Pipe(); t.standardOutput = p
        try? t.run(); t.waitUntilExit()
        let out = String(data: p.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""

        let onAC = out.contains("AC Power")
        let charging = out.contains("; charging")

        var pct = 0
        if let r = out.range(of: #"(\d+)%"#, options: .regularExpression) {
            pct = Int(out[r].dropLast()) ?? 0
        }

        var mins: Int? = nil
        if let r = out.range(of: #"(\d+):(\d\d) remaining"#, options: .regularExpression) {
            let parts = out[r].replacingOccurrences(of: " remaining", with: "").split(separator: ":")
            if parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) {
                let total = h * 60 + m
                if total > 0 { mins = total }
            }
        }

        return PowerState(percent: pct, onAC: onAC, charging: charging, minutesRemaining: mins)
    }

    // --- transition logging -------------------------------------------------
    // Records every mains<->battery flip. Weeks of this reveals her own
    // typical cut windows, which is something no generic widget can know.

    private static var lastOnAC: Bool?
    private static let logURL: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents/loulou", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("power-log.tsv")
    }()

    /// Returns true if the mains state just changed (so the UI can shout).
    @discardableResult
    static func noteTransition(_ s: PowerState) -> Bool {
        defer { lastOnAC = s.onAC }
        guard let was = lastOnAC, was != s.onAC else { return false }

        let f = ISO8601DateFormatter()
        let line = "\(f.string(from: Date()))\t\(s.onAC ? "MAINS" : "BATTERY")\t\(s.percent)\n"
        if let data = line.data(using: .utf8) {
            if FileManager.default.fileExists(atPath: logURL.path),
               let h = try? FileHandle(forWritingTo: logURL) {
                h.seekToEndOfFile(); h.write(data); try? h.close()
            } else {
                try? data.write(to: logURL)
            }
        }
        return true
    }
}
