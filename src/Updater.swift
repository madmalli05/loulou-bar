import Cocoa
import CryptoKit
import Security

// ===========================================================================
// Updater -- LoulouBar keeps itself up to date from GitHub Releases.
//
// Her Mac is in Beirut and Ahmad keeps sending updates. He publishes a release (tools/release.sh); her login agent's
// copy of the app finds it (2 min after launch, every 3 h, after a wake), downloads it with a read-only token he
// installed by hand, checks it (SHA-256, gzip unpacked under a size cap, the tar's shape, his own code signature, the
// version in the signed Info.plist) and keeps it staged. At a quiet moment (nothing playing, nobody at the Mac), and
// only once a check in this run has confirmed it is still the latest release, it swaps it into /Applications
// atomically and exits; launchd (KeepAlive) starts the new version, which proves itself by running 120 s awake with
// a working main thread. A separate launchd job, the watchdog, puts the previous version back if it does not, or if
// it crash-loops in its first 24 h awake. That job is permanent and the same for every version (registered once,
// while the laptop is still with Ahmad), so macOS never shows Layal a Background Items notice with an update.
//
// Only her login agent (XPC_SERVICE_NAME) checks and installs, never a test run (a test run of a just-installed
// version only proves it healthy). Never on the main thread: the network, files, the signature checks, gzip, tar
// and launchctl all run on one private serial queue. The log gets versions and short reasons: never the token, never
// a URL. Every path is injectable (UpdaterPaths), so tools/preview/updater.swift proves all of it in a temp folder
// without touching /Applications, ~/Library or ~/Documents.
// ===========================================================================

/// Everything on disk the updater touches.
struct UpdaterPaths {
    /// ~/Library/Application Support/LoulouBar/update: the staged and previous apps, state.json, the watchdog.
    var stateDir: URL
    /// The fine-grained read-only GitHub token Ahmad installs himself (plain file, mode 0600 or 0400).
    var tokenFile: URL
    var appsDir: URL
    var launchAgentsDir: URL
    /// ~/Documents/loulou/releases: a copy of each release, so rollback.sh keeps working.
    var releasesDir: URL
    /// The app's own log (the watchdog appends its rollback line there).
    var appLog: URL

    static let real: UpdaterPaths = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let support = home.appendingPathComponent("Library/Application Support/LoulouBar", isDirectory: true)
        return UpdaterPaths(stateDir: support.appendingPathComponent("update", isDirectory: true),
                            tokenFile: support.appendingPathComponent("github-token"),
                            appsDir: URL(fileURLWithPath: "/Applications", isDirectory: true),
                            launchAgentsDir: home.appendingPathComponent("Library/LaunchAgents", isDirectory: true),
                            releasesDir: home.appendingPathComponent("Documents/loulou/releases", isDirectory: true),
                            appLog: home.appendingPathComponent("Library/Logs/LoulouBar.log"))
    }()

    var installedApp: URL { appsDir.appendingPathComponent("LoulouBar.app", isDirectory: true) }
    /// Next to the installed app (same volume), for the atomic swap.
    var incomingApp: URL { appsDir.appendingPathComponent(".LoulouBar-incoming.app", isDirectory: true) }
    var stagedDir: URL { stateDir.appendingPathComponent("staged", isDirectory: true) }
    var stagedApp: URL { stagedDir.appendingPathComponent("LoulouBar.app", isDirectory: true) }
    /// Which release upload the staged app came from (StagedRelease).
    var stagedRecord: URL { stagedDir.appendingPathComponent("release.json") }
    var previousApp: URL { stateDir.appendingPathComponent("previous/LoulouBar.app", isDirectory: true) }
    /// The backup from the update before, moved aside during an install and deleted once the new backup is in place.
    var olderApp: URL { stateDir.appendingPathComponent("previous-older/LoulouBar.app", isDirectory: true) }
    var stateFile: URL { stateDir.appendingPathComponent("state.json") }
    /// The watchdog's own progress through a watch (awake seconds, crash times), saved every minute so a reboot or a
    /// logout resumes it. Only the watchdog writes it.
    var watchProgress: URL { stateDir.appendingPathComponent("watch-progress") }
    var watchdogScript: URL { stateDir.appendingPathComponent("watchdog.sh") }
    var watchdogLog: URL { stateDir.appendingPathComponent("watchdog.log") }
    var watchdogPlist: URL { launchAgentsDir.appendingPathComponent("\(UpdateRules.watchdogLabel).plist") }
    func healthyMarker(_ version: String) -> URL { stateDir.appendingPathComponent("healthy-\(version)") }
    /// The watchdog touches this as soon as it runs: the install swaps nothing until it exists.
    func watchdogUpMarker(_ version: String) -> URL { stateDir.appendingPathComponent("watchdog-up-\(version)") }
}

/// What state.json says: the updater is installing `installing` over `previous`. It is all the watchdog reads (its
/// launchd job has no per-install arguments). `id` names this one install, so the watchdog never resumes another
/// install's progress; every install writes one (nil only in a record written by hand).
struct InstallRecord: Codable, Equatable {
    var installing: String
    var previous: String
    var id: String? = nil

    /// Sorted keys: the same bytes every time, and easy for the watchdog's bash to read.
    func encoded() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return try e.encode(self)
    }
}

/// What is staged: the version and the release upload it came from. A staged copy is installed only while a check
/// in this run says it is still exactly the latest release (same version, same asset), so a release Ahmad pulls or
/// re-uploads never goes in from an old download.
struct StagedRelease: Codable, Equatable {
    var version: String
    var asset: Int
    var sha256: String
}

struct ReleaseAsset: Equatable {
    let id: Int
    let name: String
    let size: Int
}

enum ReleaseCheck: Equatable {
    case update(version: String, tarball: ReleaseAsset, checksum: ReleaseAsset)
    case upToDate(latest: String)
    /// The watchdog rolled this version back once (update.badVersions): never again.
    case knownBad(String)
    case rejected(String)
}

enum RedirectDecision: Equatable {
    case follow(keepAuthorization: Bool)
    case refuse
}

/// What main.swift knows about the bar right now, for the quiet-moment decision.
struct QuietInputs {
    /// Something running that an update must not cut short (the greeting, a game...), nil if nothing.
    var busy: String? = nil
    var cameraOn = false
    var secondsSinceBarTouch: Double = .infinity
    /// Seconds since any input at all (BarTouchWatch.hidIdle()), nil if unknown.
    var hidIdle: Double? = nil
    var displayAsleep = false
    var onAC = true
    var batteryPercent = 100
}

enum QuietDecision: Equatable {
    case nothing
    /// The staged copy must go (not newer than what runs, or rolled back once): why.
    case discardStaged(String)
    /// It failed to install too many times: left alone until a newer release (or Ahmad) starts over.
    case gaveUp
    /// The watchdog's launchd job cannot be loaded (switched off in Login Items?): no install without it. Said once
    /// when it was found off, not at every tick.
    case safetyNetOff
    case wait(String)
    case install
}

struct UpdateError: Error, CustomStringConvertible {
    let why: String
    var description: String { why }
}

/// Why a downloaded release was not staged. `refused` is a verdict on the release itself, remembered for that upload
/// (update.rejected) so it is not downloaded and unpacked again every 3 h; anything else may pass next time.
struct StageFailure: Error, Equatable, CustomStringConvertible {
    let why: String
    let refused: Bool
    static func refused(_ why: String) -> StageFailure { StageFailure(why: why, refused: true) }
    static func transient(_ why: String) -> StageFailure { StageFailure(why: why, refused: false) }
    var description: String { why }
}

/// How an install attempt ended. `superseded`: what was staged changed under it (a newer release staged meanwhile,
/// or the release was pulled); `safetyNetOff`: the watchdog's job cannot be loaded. In both, nothing was touched and
/// it does not count as a failure.
enum InstallOutcome: Equatable {
    case installed, failed, superseded, safetyNetOff
}

/// What making sure of the watchdog's launchd job found (Updater.ensureWatchdogJob).
enum SafetyNet: Equatable {
    /// Loaded already, its plist exactly as it should be: nothing was touched.
    case alreadyOn
    /// Loaded now: what had to be done (its plist written, or the job bootstrapped).
    case setUp(String)
    /// It cannot be loaded: why (for the harness; the log says one fixed line).
    case off(String)
    var isOn: Bool { if case .off = self { return false }; return true }
}

/// The updater's rules, all pure (or touching only the paths they are given): the harness proves each one.
enum UpdateRules {
    static let repo = "madmalli05/loulou-bar"
    static let bundleID = "ca.loulou.touchbar"
    static let mainLabel = "ca.loulou.touchbar"
    static let watchdogLabel = "ca.loulou.touchbar.update-watchdog"
    /// Every genuine build is signed by Ahmad's stable identity (build.sh) and satisfies exactly this.
    static let requirement = #"identifier "ca.loulou.touchbar" and certificate root = H"4d6cdd609a0571520edb643aac8f41d42d76638d""#
    static let maxTarball = 50 * 1024 * 1024
    static let maxChecksumFile = 4096
    /// What the tarball may unpack to (the real app is ~10 MB): gzip's output is cut off past this.
    static let maxUnpacked = 200 * 1024 * 1024
    /// Install attempts per version before it is left alone (each one adds and removes a background item).
    static let maxInstallAttempts = 3
    /// The quiet moment: the Touch Bar untouched this long, and nobody at the Mac this long (or the display asleep).
    static let untouchedBar: Double = 600
    static let idleMac: Double = 300
    static let minBattery = 20

    // The watchdog's clock, all in awake seconds (sleep does not count). Fixed in the script: only the harness
    // shortens them (--harness, which launchd never passes).
    /// The new version must write healthy-<version> within this (looked for every `healthCheckEvery`).
    static let healthBudget = 600
    static let healthCheckEvery = 5
    /// Then it stays armed this long after the install, one `launchctl print` of the login agent every `pollEvery`.
    static let watchBudget = 24 * 3600
    static let pollEvery = 30
    /// A crash loop: this many abnormal exits of the login agent within `crashWindow`.
    static let crashLimit = 5
    static let crashWindow = 600

    // MARK: versions

    /// "1.44" -> [1, 44]: ^[0-9]+(\.[0-9]+){1,3}$ (ASCII digits only, at most 9 per part so nothing overflows).
    static func components(_ v: String) -> [Int]? {
        let parts = v.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...4).contains(parts.count) else { return nil }
        var out: [Int] = []
        for p in parts {
            guard !p.isEmpty, p.utf8.count <= 9, p.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }), let n = Int(p) else { return nil }
            out.append(n)
        }
        return out
    }

    /// Numerically, missing parts count as 0 (1.44 == 1.44.0 < 1.44.1 < 1.45 < 1.100). Nil if either is malformed.
    static func compare(_ a: String, _ b: String) -> ComparisonResult? {
        guard let x = components(a), let y = components(b) else { return nil }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l < r ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }

    static func isNewer(_ a: String, than b: String) -> Bool { compare(a, b) == .orderedDescending }

    /// "v1.45" -> "1.45"; anything else (v1.45-beta, v1, ../v1, "v1.45; rm -rf") -> nil.
    static func version(fromTag tag: String) -> String? {
        guard tag.hasPrefix("v") else { return nil }
        let v = String(tag.dropFirst())
        return components(v) == nil ? nil : v
    }

    // MARK: the release

    /// GitHub's releases/latest answer, judged against the running version.
    static func evaluateRelease(_ json: Data, running: String, badVersions: [String], maxTarball: Int = maxTarball) -> ReleaseCheck {
        guard let o = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] else { return .rejected("not a release") }
        // releases/latest never returns these; checked anyway
        if (o["draft"] as? Bool) != false { return .rejected("a draft") }
        if (o["prerelease"] as? Bool) != false { return .rejected("a prerelease") }
        guard let tag = o["tag_name"] as? String, let v = version(fromTag: tag) else { return .rejected("its tag is not vX.Y") }
        guard isNewer(v, than: running) else { return .upToDate(latest: v) }
        if badVersions.contains(v) { return .knownBad(v) }
        let assets = o["assets"] as? [[String: Any]] ?? []
        func asset(_ name: String) -> ReleaseAsset? {
            let found = assets.filter { $0["name"] as? String == name }
            guard found.count == 1, let a = found.first,
                  let id = a["id"] as? Int, id > 0, let size = a["size"] as? Int, size >= 0,
                  (a["state"] as? String ?? "uploaded") == "uploaded" else { return nil }
            return ReleaseAsset(id: id, name: name, size: size)
        }
        let name = "LoulouBar-v\(v).tar.gz"
        guard let tar = asset(name) else { return .rejected("no \(name)") }
        guard let sum = asset(name + ".sha256") else { return .rejected("no \(name).sha256") }
        guard tar.size > 0, tar.size <= maxTarball else { return .rejected("the tarball is \(tar.size / 1_048_576) MB, over 50 MB") }
        guard sum.size > 0, sum.size <= maxChecksumFile else { return .rejected("the .sha256 is not a checksum file") }
        return .update(version: v, tarball: tar, checksum: sum)
    }

    /// GitHub answers an asset download with a 302 to a pre-signed storage URL: the token goes along only to
    /// api.github.com itself (https, default port); anything that is not https is not followed at all.
    static func redirect(to url: URL?) -> RedirectDecision {
        guard let url, url.scheme?.lowercased() == "https", let host = url.host?.lowercased(), !host.isEmpty else { return .refuse }
        let keep = host == "api.github.com" && (url.port == nil || url.port == 443) && url.user == nil
        return .follow(keepAuthorization: keep)
    }

    // MARK: checksum

    /// The first whitespace-separated token of the .sha256 file ("<hex>  LoulouBar-v1.45.tar.gz"): 64 lowercase hex.
    static func expectedSHA256(fromChecksumFile text: String) -> String? {
        guard let first = text.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" }).first else { return nil }
        let h = String(first)
        guard h.utf8.count == 64, h.utf8.allSatisfy({ ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x66) }) else { return nil }
        return h
    }

    static func sha256(of file: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        do {
            while true {
                guard let chunk = try h.read(upToCount: 1 << 20), !chunk.isEmpty else { break }
                hasher.update(data: chunk)
            }
        } catch { return nil }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    // MARK: the token

    enum TokenProblem: Error, Equatable, CustomStringConvertible {
        case missing, notAFile, wrongOwner, tooOpen(String), unreadable, malformed
        var description: String {
            switch self {
            case .missing: return "no token installed (Application Support/LoulouBar/github-token)"
            case .notAFile: return "the token is not a plain file"
            case .wrongOwner: return "the token file belongs to another user"
            case .tooOpen(let m): return "the token file is readable by others (mode \(m), needs 600 or 400)"
            case .unreadable: return "the token file cannot be read"
            case .malformed: return "the token file does not hold a token"
            }
        }
    }

    /// The token, trimmed. Refused unless it is a regular file (not a symlink) owned by this user with mode 0600 or
    /// 0400. Opened with O_NOFOLLOW and checked with fstat on that same descriptor.
    static func readToken(at url: URL, uid: uid_t = getuid()) -> Result<String, TokenProblem> {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            switch errno {
            case ENOENT: return .failure(.missing)
            case ELOOP: return .failure(.notAFile)
            default: return .failure(.unreadable)
            }
        }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0 else { return .failure(.unreadable) }
        guard st.st_mode & S_IFMT == S_IFREG else { return .failure(.notAFile) }
        guard st.st_uid == uid else { return .failure(.wrongOwner) }
        let perms = st.st_mode & 0o7777
        guard perms == 0o600 || perms == 0o400 else { return .failure(.tooOpen(String(perms, radix: 8))) }
        var buf = [UInt8](repeating: 0, count: 4097)
        let n = read(fd, &buf, buf.count)
        guard n >= 0 else { return .failure(.unreadable) }
        guard n > 0, n <= 4096 else { return .failure(.malformed) }
        let token = String(decoding: buf[0..<n], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...1024).contains(token.utf8.count), token.utf8.allSatisfy({ $0 > 0x20 && $0 < 0x7f }) else { return .failure(.malformed) }
        return .success(token)
    }

    // MARK: unpacking

    /// The tarball gunzipped into `out` (a plain tar), refused unless it is gzip and unpacks to at most `limit`
    /// bytes. `tar -xzf` would take any format libarchive knows (bzip2, xz, zip...) whatever the -z, and nothing
    /// bounds what it writes: a few KB can unpack to terabytes and fill her disk before the signature is looked at.
    /// Here gzip's output is cut off past the cap, and the plain tar's size then bounds what tar can write.
    static func gunzip(_ tarball: URL, to out: URL, limit: Int) -> StageFailure? {
        guard let h = try? FileHandle(forReadingFrom: tarball) else { return .transient("cannot read the tarball") }
        let magic = (try? h.read(upToCount: 3)) ?? nil
        try? h.close()
        guard magic == Data([0x1f, 0x8b, 0x08]) else { return .refused("the tarball is not gzip") }
        guard FileManager.default.createFile(atPath: out.path, contents: nil, attributes: [.posixPermissions: 0o600]),
              let w = try? FileHandle(forWritingTo: out) else { return .transient("cannot write the unpacked tar") }
        defer { try? w.close() }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        p.arguments = ["-dc", "--", tarball.path]
        p.environment = ["PATH": "/usr/bin:/bin"]           // no GZIP options from the environment
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return .transient("cannot run gzip") }
        let r = pipe.fileHandleForReading
        var total = 0
        var failure: StageFailure?
        while true {
            let chunk: Data
            do {
                guard let c = try r.read(upToCount: 1 << 20), !c.isEmpty else { break }
                chunk = c
            } catch { failure = .transient("cannot read gzip's output"); break }
            total += chunk.count
            if total > limit { failure = .refused("it unpacks to over \(limit / 1_048_576) MB"); break }
            do { try w.write(contentsOf: chunk) } catch { failure = .transient("cannot write the unpacked tar"); break }
        }
        if failure != nil, p.isRunning { p.terminate() }
        try? r.close()
        p.waitUntilExit()
        if let failure { return failure }
        guard p.terminationReason == .exit, p.terminationStatus == 0 else { return .refused("gzip could not unpack it (\(p.terminationStatus))") }
        return nil
    }

    /// The unpacked tar's first 512-byte header: a tar (ustar magic) whose first entry is LoulouBar.app, or the pax
    /// header bsdtar writes for it. That also rules out a second compressed layer, which tar would sniff and unpack
    /// by itself: no compressor's magic starts with "LoulouBar.app" or "PaxHeader/".
    static func isAppTar(firstBlock: Data) -> Bool {
        guard firstBlock.count >= 512 else { return false }
        let b = [UInt8](firstBlock.prefix(512))
        guard Array(b[257..<262]) == Array("ustar".utf8) else { return false }
        let name = b[0..<100]
        return name.starts(with: Array("LoulouBar.app".utf8)) || name.starts(with: Array("PaxHeader/LoulouBar.app".utf8))
    }

    /// Deletes a file or folder whatever tar left in it. A folder with mode 000 cannot be listed, so FileManager
    /// cannot delete it or anything under it (and a reused extract folder would then hold it forever): each folder is
    /// made u+rwx and every flag cleared first. Symlinks are removed, never followed. True when it is gone.
    @discardableResult
    static func removeTree(_ url: URL) -> Bool {
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return errno == ENOENT }
        _ = lchflags(url.path, 0)
        if st.st_mode & S_IFMT == S_IFDIR {
            _ = chmod(url.path, 0o700)
            for name in (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? [] {
                removeTree(url.appendingPathComponent(name))
            }
            return rmdir(url.path) == 0
        }
        return unlink(url.path) == 0
    }

    // MARK: the app

    /// What tar left must be exactly one thing: LoulouBar.app, a real directory (never a symlink).
    static func extractedApp(in dir: URL) -> Result<URL, UpdateError> {
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return .failure(UpdateError(why: "nothing extracted")) }
        guard entries == ["LoulouBar.app"] else { return .failure(UpdateError(why: "the tarball holds \(entries.count) top-level entries, not just LoulouBar.app")) }
        let app = dir.appendingPathComponent("LoulouBar.app", isDirectory: true)
        var st = stat()
        guard lstat(app.path, &st) == 0, st.st_mode & S_IFMT == S_IFDIR else { return .failure(UpdateError(why: "LoulouBar.app is not a real folder")) }
        return .success(app)
    }

    /// CFBundleShortVersionString of an app on disk, read straight from its Info.plist (Bundle caches by path).
    static func bundleInfo(_ app: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    static func bundleVersion(_ app: URL) -> String? { bundleInfo(app)?["CFBundleShortVersionString"] as? String }

    /// Nil when `app` is signed by Ahmad's identity (every architecture, strict, nested code) and its sealed
    /// Info.plist says ca.loulou.touchbar at exactly `version`; otherwise why not. The Info.plist is covered by the
    /// signature, so an old signed build relabeled as a new version fails: no downgrade, no replay.
    static func verifyApp(_ app: URL, version: String, requirement: String = requirement) -> String? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return "not an app" }
        var req: SecRequirement?
        guard SecRequirementCreateWithString(requirement as CFString, [], &req) == errSecSuccess, let req else { return "bad requirement" }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        let status = SecStaticCodeCheckValidity(code, flags, req)
        guard status == errSecSuccess else { return "its signature is not Ahmad's (\(status))" }
        guard let info = bundleInfo(app) else { return "no Info.plist" }
        guard info["CFBundleIdentifier"] as? String == bundleID else { return "wrong bundle identifier" }
        guard info["CFBundleShortVersionString"] as? String == version else { return "its Info.plist is not v\(version)" }
        return nil
    }

    // MARK: the quiet moment

    /// Install now, wait, or drop the staged copy? Fed every few seconds by main.swift's tick while one is staged.
    /// Fast mode (update.fastOnce) only waits for nothing to be running. `safetyNet`: the watchdog's job is loaded.
    static func quietDecision(staged: String?, running: String, fast: Bool, badVersions: [String] = [],
                              failedInstalls: Int = 0, safetyNet: Bool = true, _ q: QuietInputs) -> QuietDecision {
        guard let staged else { return .nothing }
        guard isNewer(staged, than: running) else { return .discardStaged("not newer than v\(running)") }
        if badVersions.contains(staged) { return .discardStaged("rolled back once (update.badVersions)") }
        if failedInstalls >= maxInstallAttempts { return .gaveUp }
        if !safetyNet { return .safetyNetOff }
        if let b = q.busy { return .wait(b) }
        if fast { return .install }
        if q.cameraOn { return .wait("a camera is on") }
        if q.secondsSinceBarTouch < untouchedBar { return .wait("the Touch Bar was touched in the last 10 min") }
        if !q.displayAsleep && (q.hidIdle ?? 0) < idleMac { return .wait("someone is at the Mac") }
        if !q.onAC && q.batteryPercent < minBattery { return .wait("on battery below \(minBattery)%") }
        return .install
    }

    // MARK: the watchdog

    /// The watchdog's launchd job (see the script's header). The same bytes for every version and every install: no
    /// arguments (what to watch is in state.json), so the plist is written once and never rewritten, and macOS shows
    /// Layal its Background Items notice once, when Ahmad registers it, never with an update. PropertyListSerialization
    /// writes a dictionary's keys sorted, whatever order Swift's hashing gives them in a process.
    static func watchdogPlist(_ p: UpdaterPaths) -> Data? {
        let job: [String: Any] = [
            "Label": watchdogLabel,
            // bash -p: no BASH_ENV, no functions and no SHELLOPTS from the environment (`launchctl setenv` reaches every
            // job in her session), and nothing after the script's path (the script takes no settings without --harness)
            "ProgramArguments": ["/bin/bash", "-p", p.watchdogScript.path],
            // at every login: a watch cut short by a reboot or a logout resumes; with nothing to watch it exits at once
            "RunAtLoad": true,
            "KeepAlive": false,
            "StandardOutPath": p.watchdogLog.path,
            "StandardErrorPath": p.watchdogLog.path,
            // launchd.plist(5): an app that installs a legacy plist names itself here. Its program is /bin/bash and
            // Ahmad's certificate has no Team ID, so macOS may still list the item as "bash" (README: what Layal sees).
            "AssociatedBundleIdentifiers": [bundleID],
        ]
        return try? PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0)
    }

    /// A string as one single-quoted shell word.
    static func shellQuoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: #"'\''"#) + "'" }

    /// The watchdog script: paths and rules only, nothing about any one install (it reads state.json). Paths are
    /// single-quoted words. Bash 3.2 (/bin/bash on macOS): no associative arrays, no mapfile.
    static func watchdogScript(_ p: UpdaterPaths) -> String {
        let q = shellQuoted
        return #"""
        #!/bin/bash
        # LoulouBar's update watchdog. Updater.swift writes this file right before each install: the version that is
        # about to install writes it, never the version being watched. Do not edit.
        #
        # Its own launchd job (\#(watchdogLabel)): one permanent job whose plist is the same for every version,
        # with no arguments (/bin/bash -p and this file). It runs at every login (RunAtLoad) and when an install
        # starts it (launchctl kickstart -k).
        # It is never a child of the app (when the app exits, launchd kills what is left of the app job's process
        # group) and uses nothing from either version of the app. What to watch is in state.json, which only an install
        # writes: with none (every ordinary login) it exits at once.
        #
        # 1. Health. The new version proves itself by writing healthy-<version> after 120 s awake with a working main
        #    thread (any run of it: her login agent, or a test run started by hand). Without that within 10 min awake
        #    (looked for every 5 s; a reboot starts the 10 min again), the previous version goes back into
        #    /Applications and the bad one is remembered (update.badVersions), never installed again.
        # 2. Crash loops. Once healthy it stays armed until 24 h awake after the install: one `launchctl print` of the
        #    login agent every 30 s, nothing else. \#(crashLimit) abnormal exits (a signal other than SIGTERM or SIGKILL, or a
        #    non-zero exit code) within 10 min awake roll it back the same way. Exit 0, SIGTERM and SIGKILL (pkill,
        #    deploys, the app's own restart for an update), an unloaded agent and anything it cannot read never count.
        # Awake time is counted in naps (sleep stops while the Mac sleeps) and saved to watch-progress every minute, so
        # a reboot or a logout resumes the watch where it was. At the end, or after a rollback, it disarms: state.json,
        # watch-progress and the marker go; previous/ stays as the one manual backup.
        #
        # It leaves everything alone if the installed app changes under it (an ssh deploy, even a rebuild of the same
        # version), if the login agent is not loaded when it decides (someone testing by hand; both looked at once more
        # right before it stops the agent), or if the kept previous version is not Ahmad's signed v<previous>. To stand
        # a watch down by hand, remove state.json.
        #
        # Every path, tool and timing below is fixed: the environment changes none of them (`launchctl setenv` reaches
        # every job in her session). Only tools/preview/updater.swift changes them, by passing --harness first, which
        # launchd never does (the job's ProgramArguments are /bin/bash -p and this file) and nothing in the environment
        # can add. bash -p: no BASH_ENV, no functions and no SHELLOPTS from the environment either.
        set -u
        PATH=/usr/bin:/bin:/usr/sbin:/sbin

        HARNESS=""
        if [ "${1:-}" = --harness ]; then HARNESS=1; fi
        # setting NAME VARIABLE VALUE: NAME is VALUE, or under --harness the environment's VARIABLE when it is set
        setting() {
          local v="$3"
          if [ -n "$HARNESS" ] && [ -n "${!2:-}" ]; then v="${!2}"; fi
          printf -v "$1" '%s' "$v"
        }
        setting STATE UPDATE_STATE_DIR \#(q(p.stateDir.path))
        setting APPS APPS_DIR \#(q(p.appsDir.path))
        setting AGENTS LAUNCH_AGENTS_DIR \#(q(p.launchAgentsDir.path))
        setting APPLOG APP_LOG \#(q(p.appLog.path))
        setting LAUNCHCTL LAUNCHCTL /bin/launchctl
        setting DEFAULTS DEFAULTS /usr/bin/defaults
        setting CODESIGN CODESIGN /usr/bin/codesign
        setting PKILL PKILL /usr/bin/pkill
        setting PGREP PGREP /usr/bin/pgrep
        setting PLISTBUDDY PLISTBUDDY /usr/libexec/PlistBuddy
        setting OSASCRIPT OSASCRIPT /usr/bin/osascript
        # awake seconds
        setting HEALTH_BUDGET WATCHDOG_HEALTH_SECONDS \#(healthBudget)
        setting CHECK WATCHDOG_CHECK_SECONDS \#(healthCheckEvery)
        setting WATCH_BUDGET WATCHDOG_WATCH_SECONDS \#(watchBudget)
        setting POLL WATCHDOG_POLL_SECONDS \#(pollEvery)
        setting GRACE WATCHDOG_GRACE_SECONDS 60
        CRASH_LIMIT=\#(crashLimit)
        CRASH_WINDOW=\#(crashWindow)
        SAVE_EVERY=60
        # real seconds. WATCHDOG_NAP: every nap sleeps this instead, while the awake seconds above still count
        setting NAP WATCHDOG_NAP ''
        setting SETTLE WATCHDOG_SETTLE 1
        setting KILL_WAIT WATCHDOG_KILL_WAIT 2
        setting STRIP_WAIT WATCHDOG_STRIP_WAIT 2
        # what the app requires of every download (UpdateRules.requirement): a rollback puts back only Ahmad's own build
        REQ=\#(q(requirement))

        MAIN_JOB="gui/$UID/\#(mainLabel)"
        APP="$APPS/LoulouBar.app"
        INCOMING="$APPS/.LoulouBar-incoming.app"
        MAIN_PLIST="$AGENTS/\#(mainLabel).plist"
        RECORD="$STATE/state.json"
        PROGRESS="$STATE/watch-progress"
        PREVIOUS="$STATE/previous/LoulouBar.app"
        REJECTED="$STATE/rejected/LoulouBar.app"

        VERSION_RE='^[0-9]+(\.[0-9]+){1,3}$'
        ID_RE='^[0-9A-Fa-f-]{36}$'
        NUM_RE='^(0|[1-9][0-9]{0,8})$'
        CRASHES_RE='^(-|(0|[1-9][0-9]{0,8})(,(0|[1-9][0-9]{0,8}))*)$'
        RE_INSTALLING='"installing":"([^"]*)"'
        RE_PREVIOUS='"previous":"([^"]*)"'
        RE_ID='"id":"([^"]*)"'

        say() { echo "$(/bin/date '+%Y-%m-%d %H:%M:%S')  $*"; }
        applog() { echo "$(/bin/date '+%H:%M:%S')  update: $*" >> "$APPLOG"; }
        nap() { /bin/sleep "${NAP:-$1}"; }

        # state.json -> R_NEW, R_PREV, R_ID, with builtins only (no process). False when it is missing or is not what
        # an install writes.
        read_record() {
          R_NEW="" R_PREV="" R_ID=""
          [ -f "$RECORD" ] || return 1
          local s=""
          IFS= read -r -d '' s < "$RECORD"
          [[ $s =~ $RE_INSTALLING ]] && R_NEW="${BASH_REMATCH[1]}"
          [[ $s =~ $RE_PREVIOUS ]] && R_PREV="${BASH_REMATCH[1]}"
          [[ $s =~ $RE_ID ]] && R_ID="${BASH_REMATCH[1]}"
          [[ $R_NEW =~ $VERSION_RE && $R_PREV =~ $VERSION_RE && $R_ID =~ $ID_RE ]]
        }
        # state.json still names this very install (not removed by the app or by hand, not replaced by a newer install)
        still_armed() { read_record && [ "$R_ID" = "$ID" ]; }

        # watch-progress: "<install id> <awake seconds> <inode of LoulouBar.app or -> <crash times or ->", the crash
        # times in awake seconds, comma-separated. Written whole, then renamed into place.
        save() {
          printf '%s %s %s %s\n' "$ID" "$AWAKE" "${SEEN_ID:--}" "${CRASHES:--}" > "$PROGRESS.tmp" && /bin/mv -f "$PROGRESS.tmp" "$PROGRESS"
          SAVED=$AWAKE
        }
        save_now_and_then() { if [ $((AWAKE - SAVED)) -ge "$SAVE_EVERY" ]; then save; fi; }
        drop_progress() {
          local p_id="" rest=""
          if [ -f "$PROGRESS" ]; then { read -r p_id rest || :; } < "$PROGRESS"; fi
          if [ "$p_id" = "$ID" ]; then /bin/rm -f "$PROGRESS"; fi
        }

        # The watch is over: state.json (only while it still names this install: a newer one may have just replaced
        # it), this watch's progress and the marker go. previous/ stays.
        disarm() {
          if still_armed; then /bin/rm -f "$RECORD"; fi
          drop_progress
          /bin/rm -f "$MARKER"
        }
        # not ours to judge: nothing is touched but this watch's own files
        stand_down() { say "$1: leaving everything as it is"; disarm; exit 0; }
        # state.json was removed (by the app, or by hand) or replaced by a newer install's: that watch is not this one
        stop() { say "$1: stopping"; drop_progress; exit 0; }

        version_of() { "$PLISTBUDDY" -c 'Print :CFBundleShortVersionString' "$1/Contents/Info.plist" 2>/dev/null; }
        installed_version() { version_of "$APP"; }
        # which folder is at $APP (its inode, which APFS keeps across reboots and never reuses): a deploy that replaces
        # it, even with the same version, changes it
        app_identity() { /usr/bin/stat -f '%i' "$APP" 2>/dev/null; }

        # renamex_np(RENAME_SWAP) through JavaScript for Automation (part of macOS): both paths trade places at once.
        swap_paths() {
          [ "$("$OSASCRIPT" -l JavaScript -e 'ObjC.import("stdio"); function run(a) { return String($.renamex_np(a[0], a[1], 2)) }' "$1" "$2" 2>/dev/null)" = "0" ]
        }

        # The previous version back in as $APP. With the swap there is never a moment without an app there; without
        # it (no JavaScript for Automation), two renames back to back. The bad version is kept aside, out of /Applications.
        restore_previous() {
          /bin/rm -rf "$INCOMING"
          /bin/mv "$PREVIOUS" "$INCOMING" || return 1
          if [ ! -e "$APP" ]; then
            /bin/mv "$INCOMING" "$APP" || return 1
          elif swap_paths "$INCOMING" "$APP"; then
            :
          elif [ "$(installed_version)" = "$PREV" ] && [ "$(version_of "$INCOMING")" = "$NEW" ]; then
            say "osascript did not answer 0, but the swap happened"
          else
            say "no atomic swap: two renames"
            /bin/rm -rf "$INCOMING.old"
            /bin/mv "$APP" "$INCOMING.old" || { /bin/mv "$INCOMING" "$PREVIOUS"; return 1; }
            if ! /bin/mv "$INCOMING" "$APP"; then /bin/mv "$INCOMING.old" "$APP"; /bin/mv "$INCOMING" "$PREVIOUS"; return 1; fi
            /bin/mv "$INCOMING.old" "$INCOMING"
          fi
          /bin/mkdir -p "$STATE/rejected"
          /bin/rm -rf "$REJECTED"
          /bin/mv "$INCOMING" "$REJECTED" 2>/dev/null || /bin/rm -rf "$INCOMING"
          return 0
        }

        # 113 (no such job): the login agent is not loaded
        agent_unloaded() { "$LAUNCHCTL" print "$MAIN_JOB" >/dev/null 2>&1; [ "$?" = 113 ]; }

        # One look at the login agent: one `launchctl print`, nothing else. launchd prints `runs = N` (starts so far;
        # it starts over when the job is loaded again), then `last exit code = 0`, `= N`, `= N: text` or
        # `= (never exited)`, or `last terminating signal = Segmentation fault: 11` (strsignal), or for a jetsam kill
        # only `last exit reason = ...`. Sets A_RUNS, A_LAST (ok, crash or unknown) and A_WHAT (for the log).
        # Returns 0 when read, 1 when the agent is not loaded, 2 when the output cannot be read.
        NL=$'\n'
        RE_RUNS="${NL}[[:blank:]]+runs = ([0-9]{1,9})${NL}"
        RE_SIGNAL="${NL}[[:blank:]]+last terminating signal = ([^${NL}]*)${NL}"
        RE_CODE="${NL}[[:blank:]]+last exit code = ([^${NL}]*)${NL}"
        RE_REASON="${NL}[[:blank:]]+last exit reason = ([^${NL}]*)${NL}"
        RE_SIGNAL_NUMBER=':[[:blank:]]*([0-9]+)$'
        RE_EXIT_NUMBER='^([0-9]+)(:.*)?$'
        look_at_agent() {
          local out rc
          A_RUNS="" A_LAST="" A_WHAT=""
          out="$("$LAUNCHCTL" print "$MAIN_JOB" 2>/dev/null)"
          rc=$?
          if [ "$rc" = 113 ]; then return 1; fi
          if [ "$rc" != 0 ]; then A_WHAT="launchctl print answered $rc"; return 2; fi
          out="$NL$out$NL"
          if ! [[ $out =~ $RE_RUNS ]]; then A_WHAT="no runs line"; return 2; fi
          A_RUNS="${BASH_REMATCH[1]}"
          A_LAST=unknown
          if [[ $out =~ $RE_SIGNAL ]]; then
            A_WHAT="signal: ${BASH_REMATCH[1]}"
            if [[ ${BASH_REMATCH[1]} =~ $RE_SIGNAL_NUMBER ]]; then
              case "${BASH_REMATCH[1]}" in 9|15) A_LAST=ok ;; *) A_LAST=crash ;; esac
            fi
          elif [[ $out =~ $RE_CODE ]]; then
            A_WHAT="exit code ${BASH_REMATCH[1]}"
            if [ "${BASH_REMATCH[1]}" = "(never exited)" ]; then
              A_LAST=ok
            elif [[ ${BASH_REMATCH[1]} =~ $RE_EXIT_NUMBER ]]; then
              if [ "${BASH_REMATCH[1]}" = 0 ]; then A_LAST=ok; else A_LAST=crash; fi
            fi
          elif [[ $out =~ $RE_REASON ]]; then
            A_WHAT="exit reason ${BASH_REMATCH[1]}"
          else
            A_WHAT="no exit line"
          fi
          return 0
        }

        # Crash times older than the window go (and any from the future: a damaged progress file). Sets NCRASH.
        prune() {
          local kept="" n=0 t rest="$CRASHES"
          while [ -n "$rest" ]; do
            t="${rest%%,*}"
            if [ "$t" = "$rest" ]; then rest=""; else rest="${rest#*,}"; fi
            if [ "$t" -le "$AWAKE" ] && [ $((AWAKE - t)) -lt "$CRASH_WINDOW" ]; then kept="${kept:+$kept,}$t"; n=$((n + 1)); fi
          done
          CRASHES="$kept"
          NCRASH=$n
        }

        # Every 30 s once healthy: the starts since the last look, counted as crashes when the last exit was one (a
        # crash loop under KeepAlive restarts it every ~10 s, so a look sees several). An agent not loaded, or loaded
        # again (runs started over), or output it cannot read: the next look starts from scratch, nothing counted.
        BASE=""
        UNREADABLE=0
        NCRASH=0
        poll() {
          local d k
          look_at_agent
          case $? in
            1) BASE=""; return 0 ;;
            2) BASE=""
               if [ "$UNREADABLE" = 0 ]; then UNREADABLE=1; say "cannot read the login agent's launchctl print ($A_WHAT): nothing counts until it can"; fi
               return 0 ;;
          esac
          UNREADABLE=0
          if [ -z "$BASE" ] || [ "$A_RUNS" -lt "$BASE" ]; then BASE="$A_RUNS"; return 0; fi
          d=$((A_RUNS - BASE))
          BASE="$A_RUNS"
          [ "$d" -gt 0 ] || return 0
          case "$A_LAST" in
            crash)
              if [ "$d" -gt "$CRASH_LIMIT" ]; then d="$CRASH_LIMIT"; fi
              k=0
              while [ "$k" -lt "$d" ]; do CRASHES="${CRASHES:+$CRASHES,}$AWAKE"; k=$((k + 1)); done
              prune
              save
              say "the login agent exited abnormally ($A_WHAT), $d time(s): $NCRASH within 10 min awake" ;;
            unknown)
              say "the login agent started $d more time(s), last exit unclear ($A_WHAT): not counted" ;;
          esac
          return 0
        }

        # The login agent not loaded when it decides means someone is working on this Mac by hand (a test run with
        # open -n, a deploy): not ours to judge. Only this watch's own files go.
        hands_off_unloaded() {
          say "the login agent is not loaded (someone working by hand?): not judging v$NEW, leaving everything as it is"
          applog "v$NEW $1, but the login agent was not loaded: no rollback"
          disarm
          exit 0
        }

        roll_back() {
          local why="$1" kept now
          if agent_unloaded; then hands_off_unloaded "$why"; fi
          say "v$NEW $why: rolling back to v$PREV"
          if [ ! -d "$PREVIOUS" ] && [ -d "$INCOMING" ] && [ "$(version_of "$INCOMING")" = "$PREV" ]; then
            # cut short (a power cut) between the install's swap and keeping the old app: it is still next to the app
            /bin/mkdir -p "$STATE/previous" && /bin/mv "$INCOMING" "$PREVIOUS" && say "v$PREV found next to the app (an install cut short)"
          fi
          if [ ! -d "$PREVIOUS" ]; then
            say "no previous version kept: cannot roll back"
            applog "v$NEW $why, no previous version to roll back to"
            disarm
            exit 1
          fi
          # never swap in a damaged copy, nor anything but Ahmad's own build (previous/ and state.json are only files
          # in her Library: the same requirement the app holds every download to): checked before anything is stopped
          kept="$(version_of "$PREVIOUS")"
          if [ "$kept" != "$PREV" ] || ! "$CODESIGN" --verify --deep --strict -R "=$REQ" "$PREVIOUS" >/dev/null 2>&1; then
            say "the kept copy (v${kept:-?}) is not Ahmad's sound v$PREV: not rolling back"
            applog "v$NEW $why, but the kept v$PREV does not verify: no rollback"
            disarm
            exit 1
          fi
          # The last moment before it stops anything (verifying the copy takes a second or so): an ssh deploy may have
          # landed since it decided (even a rebuild of the same version), or a newer install replaced state.json. Then
          # it touches nothing at all. Or someone unloaded the agent to work by hand: hands off, as above.
          now="$(installed_version)"
          if [ "$now" != "$NEW" ] || [ "$(app_identity)" != "$SEEN_ID" ] || ! still_armed; then
            say "LoulouBar.app or state.json changed at the last moment (the app is v${now:-?}; an ssh deploy?): not rolling back, leaving everything as it is"
            exit 0
          fi
          if agent_unloaded; then hands_off_unloaded "$why"; fi
          "$LAUNCHCTL" unload "$MAIN_PLIST" >/dev/null 2>&1
          "$PKILL" -x LoulouBar >/dev/null 2>&1
          /bin/sleep "$SETTLE"
          if "$PGREP" -x LoulouBar >/dev/null 2>&1; then
            # a hung main thread never handles SIGTERM (main.swift handles it on the main queue)
            /bin/sleep "$KILL_WAIT"
            "$PKILL" -9 -x LoulouBar >/dev/null 2>&1
            /bin/sleep "$SETTLE"
          fi
          if restore_previous; then
            if "$CODESIGN" --verify --deep --strict -R "=$REQ" "$APP" >/dev/null 2>&1; then say "v$PREV restored, its signature verifies"
            else say "WARNING: the restored v$PREV does not verify"; fi
            "$DEFAULTS" write \#(bundleID) update.badVersions -array-add "$NEW"
            applog "v$NEW $why, rolled back to v$PREV"
          else
            say "rollback FAILED: v$NEW stays"
            applog "v$NEW $why, rollback failed"
          fi
          # The version that was killed never released its Control Strip item, which can wedge ControlStrip
          # (brightness, volume, Siri gone): restart it, as rollback.sh does. It respawns in ~2 s.
          "$PKILL" -x ControlStrip >/dev/null 2>&1
          /bin/sleep "$STRIP_WAIT"
          "$LAUNCHCTL" load "$MAIN_PLIST" >/dev/null 2>&1
          disarm
          exit 0
        }

        # ---- what to watch: nothing at an ordinary login ----
        if ! read_record; then
          if [ -e "$RECORD" ]; then say "state.json is not an install record: nothing to watch"; fi
          if [ -e "$PROGRESS" ]; then /bin/rm -f "$PROGRESS"; fi
          exit 0
        fi
        NEW="$R_NEW"
        PREV="$R_PREV"
        ID="$R_ID"
        MARKER="$STATE/healthy-$NEW"
        # the install waits for this before it swaps anything: never an update without a watchdog actually running
        : > "$STATE/watchdog-up-$NEW"

        # ---- where this watch was, if a reboot or a logout cut it short ----
        AWAKE=0
        SEEN_ID=""
        CRASHES=""
        p_id="" p_awake="" p_app="" p_crashes=""
        if [ -f "$PROGRESS" ]; then { read -r p_id p_awake p_app p_crashes || :; } < "$PROGRESS"; fi
        if [ "$p_id" = "$ID" ] && [[ $p_awake =~ $NUM_RE && ( $p_app = - || $p_app =~ $NUM_RE ) && $p_crashes =~ $CRASHES_RE ]]; then
          AWAKE="$p_awake"
          if [ "$p_app" != - ]; then SEEN_ID="$p_app"; fi
          if [ "$p_crashes" != - ]; then CRASHES="$p_crashes"; fi
          say "resuming the watch of v$NEW (previous v$PREV): ${AWAKE} s awake since the install"
        else
          if [ "$p_id" = "$ID" ]; then say "watch-progress is damaged: starting this watch over"; fi
          say "watching v$NEW (previous v$PREV)"
        fi
        prune
        save

        # ---- 1. health: healthy-<version> within 10 min awake ----
        if [ ! -e "$MARKER" ]; then
          t=0
          while :; do
            nap "$CHECK"
            t=$((t + CHECK))
            AWAKE=$((AWAKE + CHECK))
            still_armed || stop "state.json no longer names this install"
            if [ -e "$MARKER" ]; then break; fi
            now="$(installed_version)"
            if [ "$now" = "$NEW" ]; then
              id="$(app_identity)"
              if [ -z "$SEEN_ID" ]; then
                SEEN_ID="$id"
                save
              elif [ "$id" != "$SEEN_ID" ]; then
                stand_down "LoulouBar.app was replaced by another v$NEW (an ssh deploy?)"
              fi
            elif [ -n "$SEEN_ID" ] || [ "$now" != "$PREV" ] || [ "$t" -ge "$GRACE" ]; then
              # someone deployed something else, or the install never happened: not ours to judge
              stand_down "the installed app is v${now:-?}, not v$NEW"
            fi
            save_now_and_then
            if [ "$t" -ge "$HEALTH_BUDGET" ]; then break; fi
          done
          if [ ! -e "$MARKER" ]; then
            if [ -z "$SEEN_ID" ]; then stand_down "v$NEW never showed up"; fi
            roll_back "not healthy after 10 min awake"
          fi
          say "v$NEW is healthy: watching for a crash loop until $WATCH_BUDGET s awake after the install"
        fi

        # ---- 2. crash loops, until 24 h awake after the install ----
        now="$(installed_version)"
        if [ "$now" != "$NEW" ]; then stand_down "the installed app is v${now:-?}, not v$NEW"; fi
        id="$(app_identity)"
        if [ -z "$SEEN_ID" ]; then
          SEEN_ID="$id"
        elif [ "$id" != "$SEEN_ID" ]; then
          stand_down "LoulouBar.app was replaced by another v$NEW (an ssh deploy?)"
        fi
        save
        poll
        while [ "$AWAKE" -lt "$WATCH_BUDGET" ]; do
          nap "$POLL"
          AWAKE=$((AWAKE + POLL))
          still_armed || stop "state.json no longer names this install"
          poll
          if [ "$NCRASH" -ge "$CRASH_LIMIT" ]; then roll_back "crash-looped after it was healthy ($NCRASH crashes within 10 min awake)"; fi
          save_now_and_then
        done
        say "v$NEW watched for $AWAKE s awake: done, disarmed"
        disarm
        exit 0

        """#
    }
}

// MARK: - the network

struct FetchResult {
    var status = 0
    var data: Data?
    var error: String?
    /// For the log: a short reason, never a URL.
    var why: String { error ?? "HTTP \(status)" }
}

/// One GET, blocking the calling (updater) queue until it ends; its delegate runs on a queue of its own. The body
/// goes to memory or straight into a file, and the request is cut off past `limit` bytes.
final class UpdateFetch: NSObject, URLSessionDataDelegate {
    let limit: Int
    var file: FileHandle?
    private(set) var body = Data()
    private(set) var received = 0
    private(set) var status = 0
    private(set) var failure: String?
    let done = DispatchSemaphore(value: 0)

    init(limit: Int) { self.limit = limit }

    static func run(_ request: URLRequest, limit: Int, to file: URL?, timeout: TimeInterval) -> FetchResult {
        let d = UpdateFetch(limit: limit)
        if let file {
            guard FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]),
                  let h = try? FileHandle(forWritingTo: file) else { return FetchResult(error: "cannot write the download") }
            d.file = h
        }
        let c = URLSessionConfiguration.ephemeral
        c.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        c.urlCache = nil
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        c.urlCredentialStorage = nil
        c.timeoutIntervalForRequest = 30                 // 30 s without a byte
        c.timeoutIntervalForResource = timeout
        c.waitsForConnectivity = true                    // right after a wake Wi-Fi takes a few seconds to come back
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        let session = URLSession(configuration: c, delegate: d, delegateQueue: q)
        let task = session.dataTask(with: request)
        task.resume()
        if d.done.wait(timeout: .now() + timeout + 30) == .timedOut {
            task.cancel()
            q.addOperation { d.failure = "timed out" }
            q.waitUntilAllOperationsAreFinished()
        }
        session.finishTasksAndInvalidate()
        q.addOperation { try? d.file?.close() }
        q.waitUntilAllOperationsAreFinished()
        return FetchResult(status: d.status, data: file == nil ? d.body : nil, error: d.failure)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        switch UpdateRules.redirect(to: request.url) {
        case .refuse:
            completionHandler(nil)                      // the 3xx itself becomes the answer, and fails
        case .follow(let keep):
            var r = request
            if !keep { r.setValue(nil, forHTTPHeaderField: "Authorization") }   // never to the storage host
            completionHandler(r)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status != 200 { failure = "HTTP \(status)"; completionHandler(.cancel); return }
        if response.expectedContentLength > Int64(limit) { failure = "too big"; completionHandler(.cancel); return }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard failure == nil else { return }
        received += data.count
        if received > limit { failure = "too big"; dataTask.cancel(); return }
        if let file {
            do { try file.write(contentsOf: data) } catch { failure = "cannot write the download"; dataTask.cancel() }
        } else {
            body.append(data)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if failure == nil, let e = error as NSError? {
            switch e.code {
            case NSURLErrorTimedOut: failure = "timed out"
            case NSURLErrorCancelled: failure = "cancelled"
            default: failure = "offline"
            }
        }
        done.signal()
    }
}

// MARK: - the updater

final class Updater {
    static let firstCheck: TimeInterval = 120
    static let fastFirstCheck: TimeInterval = 15
    static let every: TimeInterval = 3 * 3600
    static let wakeGap: TimeInterval = 30 * 60
    /// Awake seconds (CACurrentMediaTime does not advance in sleep) before a just-installed version calls itself healthy.
    static let healthyAfter: CFTimeInterval = 120
    /// After a failed install, the next attempt (at most UpdateRules.maxInstallAttempts per version).
    static let retryAfter: CFTimeInterval = 3600

    enum Key {
        static let paused = "updatesPaused", fastOnce = "update.fastOnce", badVersions = "update.badVersions"
        /// "<version>:<tarball asset id>" of a release upload that failed verification: not downloaded again.
        static let rejected = "update.rejected"
        /// "<version>:<count>": failed install attempts of the staged version.
        static let installFailures = "update.installFailures"
        /// Test hook, one shot: the next just-installed version does not report healthy, so the watchdog rolls it back.
        static let failHealthOnce = "update.failHealthOnce"
    }

    /// Her login agent's own process (launchd sets this), never a test run started with `open -n`.
    static func isLoginAgent(_ env: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        env["XPC_SERVICE_NAME"] == UpdateRules.mainLabel
    }

    let paths: UpdaterPaths
    let running: String
    private let defaults: UserDefaults
    private let queue = DispatchQueue(label: "ca.loulou.touchbar.update", qos: .utility)

    /// Log.write appends from whatever thread calls it, without a lock: the updater only ever logs on main.
    var log: (String) -> Void = { m in
        if Thread.isMainThread { Log.write(m) } else { DispatchQueue.main.async { Log.write(m) } }
    }
    /// launchctl: arguments in, exit status out (injectable for the harness).
    var launchctl: ([String]) -> Int32 = { Updater.run("/bin/launchctl", $0).status }
    /// The atomic exchange of two paths (injectable, so the harness can make it fail).
    var swapItems: (URL, URL) -> Bool = { a, b in renamex_np(a.path, b.path, UInt32(RENAME_SWAP)) == 0 }
    /// The network (injectable: the harness has none).
    var fetch: (URLRequest, Int, URL?, TimeInterval) -> FetchResult = { UpdateFetch.run($0, limit: $1, to: $2, timeout: $3) }
    var clock: () -> CFTimeInterval = { CACurrentMediaTime() }
    var uid: uid_t = getuid()
    /// What a release may unpack to (injectable: the harness proves the cap without writing 200 MB).
    var maxUnpacked = UpdateRules.maxUnpacked
    /// How long an install waits for the watchdog it started to show it is running (it takes milliseconds).
    var watchdogStartWait: TimeInterval = 15
    /// After a verified install, on main: main.swift's teardown and exit(0). launchd (KeepAlive) starts the new version.
    var onRestart: (() -> Void)?

    // main thread
    private(set) var fast = false
    private var checksOn = false
    /// The staged version a check in this run has confirmed is still the latest release: the only one tick installs.
    private(set) var staged: String?
    private var installing = false
    private(set) var healthPending = false
    private var healthMarked = false
    private var launchedAt: CFTimeInterval = 0
    private var nextLook: CFTimeInterval = 0
    private var waitLogged: String?
    private var gaveUpLogged: String?
    private var timer: DispatchSourceTimer?
    private var wakeObserver: NSObjectProtocol?
    /// The watchdog's launchd job is loaded (ensureWatchdogJob): no install without it. False until it has looked.
    private(set) var safetyNetOn = false

    // updater queue
    /// What the last look at the watchdog's job found (nil: not looked yet).
    private var qSafetyNet: Bool?
    private var qStaged: StagedRelease?
    /// qStaged was confirmed as the latest release by a check in this run (a copy found at launch is not, yet).
    private var qConfirmed = false
    private var qHealthPending = false
    private var lastCheck = Date.distantPast
    private var lastOutcome: String?

    init(running: String, paths: UpdaterPaths = .real, defaults: UserDefaults = .standard) {
        self.running = running
        self.paths = paths
        self.defaults = defaults
    }

    // MARK: launch

    /// At launch, on main, in her login agent. `checks`: may it look for and install updates at all (false only with
    /// --no-update)? updatesPaused is read at every check and every tick, so setting it back to NO resumes without a
    /// restart. The health check of a version it just installed runs either way (or the watchdog would roll a good
    /// version back), and so does making sure of the watchdog's launchd job (a watch may be running). `launchState`
    /// gets true when this launch is such an install (main.swift skips the greeting then), on main, within half a
    /// second even if the disk is slow.
    func start(checks: Bool, launchState: @escaping (_ justInstalled: Bool) -> Void) {
        launchedAt = clock()
        checksOn = checks
        let paused = defaults.bool(forKey: Key.paused)
        if !checks { log("update: not checking (--no-update)") }
        else if paused { log("update: paused (updatesPaused): no checks or installs until it is set back to NO") }
        if checks && defaults.bool(forKey: Key.fastOnce) {
            if paused {
                log("update: update.fastOnce waits for a launch that is not paused")
            } else {
                defaults.removeObject(forKey: Key.fastOnce)          // one shot
                fast = true
                log("update: fast mode on (update.fastOnce, now cleared): checking in 15 s, installing as soon as nothing is running")
            }
        }
        var answered = false
        let answer: (Bool) -> Void = { justInstalled in
            guard !answered else { return }
            answered = true
            launchState(justInstalled)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { answer(false) }
        queue.async {
            self.sweep()
            let justInstalled = self.readLaunchRecord()
            DispatchQueue.main.async {
                if justInstalled {
                    if self.defaults.bool(forKey: Key.failHealthOnce) {
                        self.defaults.removeObject(forKey: Key.failHealthOnce)
                        self.log("update: v\(self.running) was just installed: no greeting, and update.failHealthOnce (now cleared) says it must NOT report healthy: the watchdog should roll it back (a test)")
                    } else {
                        self.healthPending = true
                        self.log("update: v\(self.running) was just installed: no greeting, healthy after \(Int(Self.healthyAfter)) s awake")
                    }
                }
                answer(justInstalled)
            }
            // after the launch record: a record whose watchdog is gone is cleared first (readLaunchRecord)
            self.ensureWatchdogJob()
            guard checks else { return }
            self.findStaged()
        }
        guard checks else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + (fast ? Self.fastFirstCheck : Self.firstCheck), repeating: Self.every, leeway: .seconds(30))
        t.setEventHandler { [weak self] in self?.check(reason: "timer") }
        t.resume()
        timer = t
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                guard Date().timeIntervalSince(self.lastCheck) > Self.wakeGap else { return }
                self.check(reason: "wake")
            }
        }
    }

    /// Any run that is not her login agent (Ahmad testing by hand with `open -n`): it never checks or installs, but if
    /// it is the version just installed it proves it healthy too (a test run inside the watchdog's 10 minutes must not
    /// get a good version rolled back). It only reads state.json: it never deletes anything and the greeting is as usual.
    func startHealthOnly() {
        launchedAt = clock()
        queue.async {
            guard let data = try? Data(contentsOf: self.paths.stateFile),
                  let record = try? JSONDecoder().decode(InstallRecord.self, from: data), record.installing == self.running,
                  !FileManager.default.fileExists(atPath: self.paths.healthyMarker(self.running).path) else { return }
            self.qHealthPending = true
            DispatchQueue.main.async {
                self.healthPending = true
                self.log("update: v\(self.running) was just installed: this run (not the login agent) proves it healthy too after \(Int(Self.healthyAfter)) s awake")
            }
        }
    }

    /// state.json at launch (updater queue). True when it says this very version is being installed and it has not
    /// been proven healthy yet. A record naming another version (rolled back, or replaced over ssh) is deleted.
    func readLaunchRecord() -> Bool {
        let fm = FileManager.default
        guard let data = try? Data(contentsOf: paths.stateFile) else { return false }
        let record = try? JSONDecoder().decode(InstallRecord.self, from: data)
        if let record, record.installing == running {
            if fm.fileExists(atPath: paths.healthyMarker(running).path) {
                // Proven already, and still watched: the watchdog stays armed until 24 h awake after the install (a
                // crash loop rolls it back), and this launch may be its restart after a crash, a pkill or a reboot.
                // state.json arms it, the marker tells it the first 10 minutes are over, watch-progress is how far it
                // got: all three stay, the watchdog disarms itself at the end. Only with no watchdog job left at all
                // (its plist gone) are they ours to clear.
                if !fm.fileExists(atPath: paths.watchdogPlist.path) {
                    try? fm.removeItem(at: paths.stateFile)
                    try? fm.removeItem(at: paths.healthyMarker(running))
                    try? fm.removeItem(at: paths.watchProgress)
                }
                return false
            }
            qHealthPending = true
            return true
        }
        try? fm.removeItem(at: paths.stateFile)
        let named = record.flatMap { UpdateRules.components($0.installing) == nil ? nil : "v\($0.installing)" } ?? "an unreadable one"
        log("update: cleared an old install record (\(named), running v\(running))")
        return false
    }

    /// A verified copy staged by an earlier launch (updater queue): kept if still newer, not rolled back once and still
    /// verifying, but not installed before a check in this run confirms it is still the latest release.
    private func findStaged() {
        guard FileManager.default.fileExists(atPath: paths.stagedDir.path) else { return }
        let bad = defaults.stringArray(forKey: Key.badVersions) ?? []
        if let data = try? Data(contentsOf: paths.stagedRecord),
           let r = try? JSONDecoder().decode(StagedRelease.self, from: data),
           UpdateRules.isNewer(r.version, than: running), !bad.contains(r.version),
           UpdateRules.verifyApp(paths.stagedApp, version: r.version) == nil {
            qStaged = r
            qConfirmed = false
            log("update: v\(r.version) is staged from before: it goes in once a check confirms it is still the latest release")
            return
        }
        UpdateRules.removeTree(paths.stagedDir)
        qStaged = nil
        qConfirmed = false
    }

    // MARK: checking

    /// The harness runs a check synchronously (with `fetch` injected).
    func checkNow(reason: String = "test") { queue.sync { check(reason: reason) } }
    /// Waits for whatever the updater queue is doing (the harness).
    func drain() { queue.sync {} }
    var stagedOnQueue: String? { queue.sync { qStaged?.version } }
    /// The harness: take this as what is staged (its app already in place), as a check would have left it.
    func adoptStaged(_ r: StagedRelease, confirmed: Bool = true) {
        queue.sync { qStaged = r; qConfirmed = confirmed; publish() }
    }

    /// A check outcome goes in the log only when it differs from the last one.
    private func outcome(_ s: String) {
        guard s != lastOutcome else { return }
        lastOutcome = s
        log("update: \(s)")
    }

    /// Main's view of what may be installed (updater queue, after every change): only a confirmed staged version.
    private func publish() {
        let v = qConfirmed ? qStaged?.version : nil
        DispatchQueue.main.async {
            if self.staged != v { self.waitLogged = nil }
            self.staged = v
        }
    }

    /// The staged copy goes (updater queue): it is not the latest release any more, or it was rolled back once.
    private func dropStaged(_ why: String) {
        let had = qStaged?.version
        if FileManager.default.fileExists(atPath: paths.stagedDir.path) { UpdateRules.removeTree(paths.stagedDir) }
        qStaged = nil
        qConfirmed = false
        if let had { log("update: dropped the staged v\(had) (\(why))") }
        publish()
    }

    private func request(_ url: URL, token: String, accept: String) -> URLRequest {
        var r = URLRequest(url: url)
        r.httpMethod = "GET"
        r.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")      // a header, never the URL
        r.setValue(accept, forHTTPHeaderField: "Accept")
        r.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        r.setValue("LoulouBar", forHTTPHeaderField: "User-Agent")
        return r
    }

    /// One check (updater queue), then main learns what may be installed. Fast mode lasts one check, unless that check
    /// leaves a confirmed update staged: then it lasts until the first install attempt.
    private func check(reason: String) {
        // switched back on in Login Items since? (while it is on, the install looks again right before it goes)
        if qSafetyNet == false { ensureWatchdogJob() }
        runCheck(reason: reason)
        publish()
        DispatchQueue.main.async {
            guard self.fast, self.staged == nil else { return }
            self.fast = false
            self.log("update: fast mode off (the first check left nothing to install)")
        }
    }

    /// Steps 1-4 (updater queue): the latest release, judged, and its two assets downloaded into the state folder.
    private func runCheck(reason: String) {
        guard !qHealthPending else { return }       // this version proves itself first (its watchdog is counting)
        guard !defaults.bool(forKey: Key.paused) else { outcome("paused (updatesPaused), not checking"); return }
        let token: String
        switch UpdateRules.readToken(at: paths.tokenFile, uid: uid) {
        case .success(let t): token = t
        case .failure(let problem): outcome("\(problem), not checking"); return
        }
        lastCheck = Date()
        sweep()
        let latestURL = URL(string: "https://api.github.com/repos/\(UpdateRules.repo)/releases/latest")!
        let latest = fetch(request(latestURL, token: token, accept: "application/vnd.github+json"), 1 << 20, nil, 30)
        guard latest.status == 200, latest.error == nil, let body = latest.data else {
            switch latest.status {
            // a private repo answers 404 to a token that cannot see it, too
            case 404:
                outcome("no release published yet (or the token cannot see the repo)")
                dropStaged("no release is published any more")
            case 401, 403: outcome("GitHub refused the token (HTTP \(latest.status))")
            default: outcome("check failed (\(latest.why))")
            }
            return
        }
        let bad = defaults.stringArray(forKey: Key.badVersions) ?? []
        let verdict = UpdateRules.evaluateRelease(body, running: running, badVersions: bad)
        // what is staged goes in only while it is exactly the latest release: same version, same upload
        if case .update(let v, let tar, _) = verdict, let s = qStaged, s.version == v, s.asset == tar.id {
            qConfirmed = true
            outcome("v\(v) is downloaded, waiting for a quiet moment")
            return
        }
        if qStaged != nil { dropStaged("it is no longer the latest release") }
        switch verdict {
        case .upToDate(let v): outcome("up to date (latest release v\(v))")
        case .knownBad(let v): outcome("v\(v) was rolled back once, not installing it again")
        case .rejected(let why): outcome("latest release ignored (\(why))")
        case .update(let v, let tar, let sum):
            let upload = "\(v):\(tar.id)"
            if defaults.object(forKey: Key.rejected) as? String == upload {
                outcome("v\(v) failed verification once: not downloading this upload again")
                return
            }
            log("update: v\(v) found (\(reason) check), downloading")
            lastOutcome = nil
            guard let f = download(v, tarball: tar, checksum: sum, token: token) else { return }
            if f.refused {
                defaults.set(upload, forKey: Key.rejected)
                outcome("v\(v) refused (\(f.why)): not downloading this upload again")
            } else {
                outcome("v\(v) not staged (\(f.why))")
            }
        }
    }

    private func download(_ v: String, tarball: ReleaseAsset, checksum: ReleaseAsset, token: String) -> StageFailure? {
        guard let dir = makeWorkDir("download") else { return .transient("cannot make a download folder") }
        defer { removeWork(dir) }
        let tarFile = dir.appendingPathComponent(tarball.name), sumFile = dir.appendingPathComponent(checksum.name)
        let jobs: [(ReleaseAsset, URL, Int, TimeInterval)] = [
            (checksum, sumFile, UpdateRules.maxChecksumFile, 60),
            (tarball, tarFile, UpdateRules.maxTarball, 600),     // 3 MB over a slow line in Beirut: minutes, not 30 s
        ]
        for (asset, file, limit, timeout) in jobs {
            let url = URL(string: "https://api.github.com/repos/\(UpdateRules.repo)/releases/assets/\(asset.id)")!
            let r = fetch(request(url, token: token, accept: "application/octet-stream"), limit, file, timeout)
            guard r.status == 200, r.error == nil else { return .transient("\(asset.name): \(r.why)") }
            // a cut connection is not the release's fault: only a complete download can be judged
            let size = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int
            guard size == asset.size else { return .transient("\(asset.name): incomplete download") }
        }
        return stage(tarball: tarFile, checksum: sumFile, version: v, asset: tarball.id)
    }

    /// Steps 5-9 on a downloaded pair (updater queue, or the harness): the checksum, gzip unpacked under a cap, the
    /// tar's shape, the signature and the signed Info.plist, a copy for rollback.sh, then <state>/staged/LoulouBar.app
    /// with its release.json. Nil when staged. Everything is unpacked in a folder of its own (extract-<uuid>), never a
    /// reused one, and removed whatever modes tar gave it.
    func stage(tarball: URL, checksum: URL, version v: String, asset: Int = 0) -> StageFailure? {
        let fm = FileManager.default
        guard let text = try? String(contentsOf: checksum, encoding: .utf8),
              let want = UpdateRules.expectedSHA256(fromChecksumFile: text) else { return .refused("the .sha256 file is malformed") }
        guard let got = UpdateRules.sha256(of: tarball) else { return .transient("cannot read the tarball") }
        guard got == want else { return .refused("SHA-256 mismatch") }
        guard let work = makeWorkDir("extract") else { return .transient("cannot make an extract folder") }
        defer { removeWork(work) }
        let payload = work.appendingPathComponent("payload.tar")
        if let f = UpdateRules.gunzip(tarball, to: payload, limit: maxUnpacked) { return f }
        let head = (try? FileHandle(forReadingFrom: payload)).flatMap { h -> Data? in defer { try? h.close() }; return try? h.read(upToCount: 512) }
        guard let head, UpdateRules.isAppTar(firstBlock: head) else { return .refused("it is not a tar of LoulouBar.app") }
        let x = work.appendingPathComponent("x", isDirectory: true)
        guard (try? fm.createDirectory(at: x, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])) != nil
        else { return .transient("cannot make an extract folder") }
        let tar = Updater.run("/usr/bin/tar", ["-xf", payload.path, "-C", x.path,
                                                "--no-same-owner", "--no-acls", "--no-fflags", "--no-xattrs", "--no-mac-metadata"],
                              env: ["PATH": "/usr/bin:/bin"])
        guard tar.status == 0 else {
            // a full disk is not the release's fault; anything else is
            let free = (try? paths.stateDir.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity ?? 0
            return free >= 1 << 30 ? .refused("tar failed (\(tar.status))") : .transient("tar failed (\(tar.status)), the disk is nearly full")
        }
        try? fm.removeItem(at: payload)
        let app: URL
        switch UpdateRules.extractedApp(in: x) {
        case .success(let a): app = a
        case .failure(let e): return .refused(e.why)
        }
        if let why = UpdateRules.verifyApp(app, version: v) { return .refused(why) }
        keepForRollbackScript(tarball, version: v)
        let release = StagedRelease(version: v, asset: asset, sha256: got)
        UpdateRules.removeTree(paths.stagedDir)              // an older staged version goes
        qStaged = nil
        qConfirmed = false
        do {
            try makeDir(paths.stagedDir)
            try fm.moveItem(at: app, to: paths.stagedApp)
            try JSONEncoder().encode(release).write(to: paths.stagedRecord, options: .atomic)
        } catch {
            UpdateRules.removeTree(paths.stagedDir)
            publish()
            return .transient("cannot stage the app")
        }
        qStaged = release
        qConfirmed = true                                   // straight from the latest release
        publish()
        log("update: v\(v) downloaded and verified")
        return nil
    }

    /// Best effort: ~/Documents/loulou/releases/LoulouBar-v<ver>.tar.gz, for rollback.sh.
    private func keepForRollbackScript(_ tarball: URL, version v: String) {
        let fm = FileManager.default
        let dest = paths.releasesDir.appendingPathComponent("LoulouBar-v\(v).tar.gz")
        let part = paths.releasesDir.appendingPathComponent(".LoulouBar-v\(v).tar.gz.part")
        do {
            try fm.createDirectory(at: paths.releasesDir, withIntermediateDirectories: true)
            try? fm.removeItem(at: part)
            try fm.copyItem(at: tarball, to: part)
            guard rename(part.path, dest.path) == 0 else { throw UpdateError(why: "rename") }
        } catch {
            try? fm.removeItem(at: part)
            log("update: could not keep a copy for rollback.sh (carrying on)")
        }
    }

    // MARK: the safety net

    /// The watchdog's launchd job, made sure of (updater queue: at launch, before each install, and at each check
    /// while it is off). It is one permanent job with the same plist for every version: macOS shows Layal its
    /// Background Items notice once, when Ahmad registers it by deploying this version, never with an update. The
    /// plist is written only when it is missing or its bytes differ (an identical one is never rewritten: that could
    /// bring the notice back), and the job is bootstrapped only when `launchctl print` says it is not loaded. When it
    /// cannot be loaded (switched off in Login Items?) it says so once and nothing is installed (checks may still
    /// stage); her running app is never touched. True when the job is loaded.
    @discardableResult
    func ensureWatchdogJob() -> Bool {
        let found = setUpWatchdogJob()
        let was = qSafetyNet
        qSafetyNet = found.isOn
        switch found {
        case .alreadyOn:
            if was == false { log("update: the update safety net is back on, updates resume") }
        case .setUp(let what):
            log(was == false ? "update: the update safety net is back on (\(what)), updates resume" : "update: the update safety net: \(what)")
        case .off:
            if was != false { log("update: the update safety net is off (Login Items?), updates are paused") }
        }
        let on = found.isOn
        DispatchQueue.main.async { self.safetyNetOn = on }
        return on
    }

    /// What ensureWatchdogJob does, and found (the harness checks each case).
    func setUpWatchdogJob() -> SafetyNet {
        let fm = FileManager.default
        let plist = paths.watchdogPlist
        let job = "gui/\(uid)/\(UpdateRules.watchdogLabel)"
        guard let want = UpdateRules.watchdogPlist(paths) else { return .off("no plist") }
        var did: [String] = []
        if (try? Data(contentsOf: plist)) != want {
            let had = fm.fileExists(atPath: plist.path)
            do {
                try fm.createDirectory(at: paths.launchAgentsDir, withIntermediateDirectories: true)
                try want.write(to: plist, options: .atomic)
            } catch { return .off("cannot write its plist") }
            did.append(had ? "its plist was not as it should be: rewritten" : "its plist written")
        }
        // launchd refuses a plist that others can write
        if let mode = (try? fm.attributesOfItem(atPath: plist.path))?[.posixPermissions] as? Int, mode != 0o644 {
            guard chmod(plist.path, 0o644) == 0 else { return .off("cannot chmod its plist") }
        }
        // The script, only when there is none and nothing is being watched, so the job has something to run at
        // registration and at each login. Otherwise only an install writes it (the version that is about to install),
        // never a version whose own watch may be running.
        if !fm.fileExists(atPath: paths.watchdogScript.path) && !fm.fileExists(atPath: paths.stateFile.path) {
            do {
                try makeDir(paths.stateDir)
                try Data(UpdateRules.watchdogScript(paths).utf8).write(to: paths.watchdogScript, options: .atomic)
                guard chmod(paths.watchdogScript.path, 0o700) == 0 else { throw UpdateError(why: "chmod") }
            } catch { return .off("cannot write its script") }
        }
        var loaded = launchctl(["print", job]) == 0
        if loaded && !did.isEmpty {
            // still running its old definition: out and in again (a watch it was running resumes, RunAtLoad)
            _ = launchctl(["bootout", job])
            loaded = false
        }
        if !loaded {
            if launchctl(["bootstrap", "gui/\(uid)", plist.path]) != 0 {
                Thread.sleep(forTimeInterval: 1)                     // a bootout takes a moment to finish
                _ = launchctl(["bootstrap", "gui/\(uid)", plist.path])
            }
            // bootstrap also fails for a job that is loaded already: what counts is whether it is loaded now
            guard launchctl(["print", job]) == 0 else { return .off("launchctl bootstrap failed") }
            did.append("its launchd job loaded (macOS may say Background Items Added)")
        }
        return did.isEmpty ? .alreadyOn : .setUp(did.joined(separator: ", "))
    }

    // MARK: installing

    /// Every second from main.swift's tick: the health check of a version just installed, and, while a confirmed
    /// update is staged, whether this is a quiet moment for it (looked at every 5 s; `inputs` only read then).
    func tick(_ inputs: () -> QuietInputs) {
        // a main-thread timer firing 120 s of awake time after launch: a hung main thread never gets here
        if healthPending, !healthMarked, clock() - launchedAt >= Self.healthyAfter {
            healthMarked = true
            queue.async { self.markHealthy() }
        }
        guard checksOn, !installing, let s = staged, clock() >= nextLook else { return }
        nextLook = clock() + 5
        guard !defaults.bool(forKey: Key.paused) else { return }
        let bad = defaults.stringArray(forKey: Key.badVersions) ?? []
        switch UpdateRules.quietDecision(staged: s, running: running, fast: fast, badVersions: bad,
                                         failedInstalls: installFailures(s), safetyNet: safetyNetOn, inputs()) {
        case .nothing, .safetyNetOff:
            return                                          // the safety net said so once, when it found it off
        case .discardStaged(let why):
            staged = nil
            queue.async { self.dropStaged(why) }
        case .gaveUp:
            logGaveUp(s)
        case .wait(let why):
            if waitLogged != s { waitLogged = s; log("update: v\(s) waits for a quiet moment (\(why))") }
        case .install:
            installing = true
            log("update: installing v\(s)\(fast ? " (fast mode)" : "")")
            queue.async {
                let result = self.install(s)
                let left = self.qConfirmed ? self.qStaged?.version : nil
                DispatchQueue.main.async { self.installed(s, result, staged: left) }
            }
        }
    }

    /// Failed install attempts of version `v` so far (UserDefaults "<version>:<count>"; another version's count is 0).
    private func installFailures(_ v: String) -> Int {
        guard let s = defaults.object(forKey: Key.installFailures) as? String,
              let i = s.lastIndex(of: ":"), String(s[..<i]) == v, let n = Int(s[s.index(after: i)...]) else { return 0 }
        return n
    }

    private func installed(_ v: String, _ result: InstallOutcome, staged left: String?) {
        switch result {
        case .installed:
            log("update: installed v\(v), restarting")      // on main: written to the file before the exit
            if let restart = onRestart { restart() } else { exit(0) }
        case .superseded, .safetyNetOff:
            installing = false
            staged = left                                   // the next tick looks at what is staged now
        case .failed:
            installing = false
            staged = left
            fast = false                                    // one attempt, then the normal quiet moment again
            let n = installFailures(v) + 1
            defaults.set("\(v):\(n)", forKey: Key.installFailures)
            nextLook = clock() + Self.retryAfter             // not every 5 s
            if n < UpdateRules.maxInstallAttempts { log("update: install attempt \(n) of \(UpdateRules.maxInstallAttempts) for v\(v) failed, next in an hour") }
            else { logGaveUp(v) }
        }
    }

    /// Once per version per run (a launch that finds the count already at the limit says it once too).
    private func logGaveUp(_ v: String) {
        guard gaveUpLogged != v else { return }
        gaveUpLogged = v
        log("update: v\(v) failed to install \(UpdateRules.maxInstallAttempts) times: not trying it again (a newer release starts over, or `defaults delete ca.loulou.touchbar update.installFailures`)")
    }

    private func markHealthy() {
        do {
            try makeDir(paths.stateDir)
            try Data().write(to: paths.healthyMarker(running))
            log("update: v\(running) healthy")
        } catch {
            log("update: could not write the health marker for v\(running)")
        }
        qHealthPending = false
    }

    /// Steps a-d (updater queue). `installed` when the new version is in /Applications and the old one kept for the
    /// watchdog; otherwise /Applications is as it was (and why is logged).
    func install(_ v: String) -> InstallOutcome {
        let fm = FileManager.default
        let staged = paths.stagedApp, live = paths.installedApp, incoming = paths.incomingApp
        let previous = paths.previousApp, older = paths.olderApp
        let job = "gui/\(uid)/\(UpdateRules.watchdogLabel)"
        func fail(_ why: String) -> InstallOutcome { log("update: install of v\(v) aborted (\(why))"); return .failed }

        // a. still what is staged and confirmed (a check may have staged a newer one, or dropped it, since the main
        // thread decided), never a version rolled back once, and the staged copy once more right before it goes live
        // (TOCTOU); the app it replaces is the one running
        guard let release = qStaged, release.version == v, qConfirmed else {
            log("update: v\(v) is no longer what is staged: not installing it")
            return .superseded
        }
        if (defaults.stringArray(forKey: Key.badVersions) ?? []).contains(v) {
            dropStaged("rolled back once (update.badVersions)")
            return .superseded
        }
        guard UpdateRules.isNewer(v, than: running) else { return fail("not newer than v\(running)") }
        if let why = UpdateRules.verifyApp(staged, version: v) {
            dropStaged("it no longer verifies")
            return fail("the staged copy no longer verifies: \(why)")
        }
        guard UpdateRules.bundleVersion(live) == running else { return fail("the app in Applications is not the running v\(running)") }
        // never an install without the safety net: the watchdog's job loaded (it is permanent; this looks, and loads
        // it again if it was not, but nothing is rewritten when it is as it should be)
        guard ensureWatchdogJob() else {
            log("update: v\(v) not installed: the update safety net is off")
            return .safetyNetOff
        }

        // b. what the new version reads at launch, and all the watchdog reads (and no stale marker from an earlier
        // run, which the watchdog would take for this launch proving itself)
        try? fm.removeItem(at: paths.healthyMarker(v))
        // the watch of this running version, if its 24 h are not over: an install that stops short puts it back
        let earlier = (try? Data(contentsOf: paths.stateFile)).flatMap { d in
            (try? JSONDecoder().decode(InstallRecord.self, from: d))?.installing == running ? d : nil
        }
        let record = InstallRecord(installing: v, previous: running, id: UUID().uuidString)
        do {
            try makeDir(paths.stateDir)
            try record.encoded().write(to: paths.stateFile, options: .atomic)
        } catch { return fail("cannot write state.json") }
        // only while it is still this install's
        func forgetRecord() {
            guard let d = try? Data(contentsOf: paths.stateFile), (try? JSONDecoder().decode(InstallRecord.self, from: d)) == record else { return }
            if let earlier, (try? earlier.write(to: paths.stateFile, options: .atomic)) != nil {
                _ = launchctl(["kickstart", "-k", job])  // that watch goes on (from its start, if its progress is gone)
            } else {
                try? fm.removeItem(at: paths.stateFile)
            }
        }

        // c. the watchdog: this version's script (the one judging the new version is always the old version's code),
        // then its permanent job (re)started: -k ends a watch of an earlier install, if one is running
        do {
            try Data(UpdateRules.watchdogScript(paths).utf8).write(to: paths.watchdogScript, options: .atomic)
            guard chmod(paths.watchdogScript.path, 0o700) == 0 else { throw UpdateError(why: "chmod") }
        } catch {
            forgetRecord()
            return fail("cannot write the watchdog")
        }
        let up = paths.watchdogUpMarker(v)
        try? fm.removeItem(at: up)
        var started = launchctl(["kickstart", "-k", job]) == 0
        if !started { Thread.sleep(forTimeInterval: 1); started = launchctl(["kickstart", "-k", job]) == 0 }
        guard started else {
            forgetRecord()
            return fail("launchctl kickstart of the watchdog failed")
        }
        // the backup from the update before goes back where it was if this install stops short
        func restoreOlder() {
            if fm.fileExists(atPath: older.path) && !fm.fileExists(atPath: previous.path) { try? fm.moveItem(at: older, to: previous) }
        }
        // The job stays (it is permanent): with state.json no longer this install's, a watchdog that did start for it
        // stops at its next look.
        func undo(_ why: String) -> InstallOutcome {
            restoreOlder()
            forgetRecord()
            return fail(why)
        }
        // launchd can accept the job and still never run it (its background item switched off in Login Items): no
        // swap without a watchdog that has actually started
        let deadline = Date().addingTimeInterval(watchdogStartWait)
        while !fm.fileExists(atPath: up.path) && Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
        guard fm.fileExists(atPath: up.path) else { return undo("the watchdog did not start (switched off in Login Items?)") }
        try? fm.removeItem(at: up)

        // d. the atomic swap: /Applications/LoulouBar.app is never missing, even if the power goes now. The backup from
        // the update before is only moved aside, and deleted once the new backup is in place.
        UpdateRules.removeTree(incoming)                 // left by an install cut short
        UpdateRules.removeTree(older.deletingLastPathComponent())
        do {
            try makeDir(previous.deletingLastPathComponent())
            if fm.fileExists(atPath: previous.path) {
                try makeDir(older.deletingLastPathComponent())
                try fm.moveItem(at: previous, to: older)
            }
            try fm.moveItem(at: staged, to: incoming)
        } catch {
            if fm.fileExists(atPath: incoming.path) && !fm.fileExists(atPath: staged.path) { try? fm.moveItem(at: incoming, to: staged) }
            return undo("cannot put the new version next to the app")
        }
        guard swapItems(incoming, live) else {
            try? fm.moveItem(at: incoming, to: staged)
            return undo("the atomic swap failed")
        }
        // the old version is now at the incoming path: keep it where the watchdog looks (and, should the power go
        // before this rename, the watchdog finds it at the incoming path)
        do {
            try fm.moveItem(at: incoming, to: previous)
        } catch {
            if swapItems(incoming, live) {
                try? fm.moveItem(at: incoming, to: staged)
                return undo("cannot keep the previous version")
            }
            log("update: v\(v) is in place but the previous version could not be kept: no rollback possible")
        }
        UpdateRules.removeTree(older.deletingLastPathComponent())
        UpdateRules.removeTree(paths.stagedDir)
        qStaged = nil
        qConfirmed = false
        return .installed
    }

    // MARK: helpers

    private func makeDir(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    /// A fresh, empty, uniquely named folder in the state folder (download-<uuid>, extract-<uuid>): never one an
    /// earlier run left behind.
    private func makeWorkDir(_ kind: String) -> URL? {
        let d = paths.stateDir.appendingPathComponent("\(kind)-\(UUID().uuidString)", isDirectory: true)
        do {
            try makeDir(paths.stateDir)
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        } catch { return nil }
        return d
    }

    private func removeWork(_ d: URL) {
        if !UpdateRules.removeTree(d) { log("update: could not clear a work folder (carrying on)") }
    }

    /// Work folders a check cut short left behind (updater queue: at launch and before each check).
    private func sweep() {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: paths.stateDir.path) else { return }
        for n in names where n == "download" || n == "extract" || n.hasPrefix("download-") || n.hasPrefix("extract-")
            || n.hasPrefix("watchdog-up-") {
            UpdateRules.removeTree(paths.stateDir.appendingPathComponent(n))
        }
    }

    /// A tool with an argument array (never a shell). Off the main thread only.
    static func run(_ tool: String, _ args: [String], env: [String: String]? = nil) -> (status: Int32, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        if let env { p.environment = env }
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
