import Foundation

/// Tiny append-only log, so the app's state can be READ instead of guessed
/// from photos. ~/Library/Logs/LoulouBar.log -- transitions only, never per
/// tick. Trimmed at launch if it ever grows past ~200KB.
enum Log {
    private static let url: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("LoulouBar.log")
    }()

    private static let stamp: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f
    }()

    static func trimIfLarge() {
        if let a = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = a[.size] as? Int, size > 200_000 {
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func write(_ message: String) {
        guard let data = "\(stamp.string(from: Date()))  \(message)\n".data(using: .utf8) else { return }
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(data); try? h.close()
        } else {
            try? data.write(to: url)
        }
    }
}
