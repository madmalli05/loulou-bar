import Cocoa
import CryptoKit
import Security

// ===========================================================================
// Updater -- LoulouBar keeps itself up to date from GitHub Releases.
//
// Her Mac is in Beirut and Ahmad keeps sending updates. He publishes a release (tools/release.sh); her login agent's
// copy of the app finds it (2 min after launch, every 3 h, after a wake), downloads it with a read-only token he
// installed by hand, checks it (SHA-256, the tar's shape, his own code signature, the version in the signed
// Info.plist) and keeps it staged. At a quiet moment (nothing playing, nobody at the Mac) it swaps it into
// /Applications atomically and exits; launchd (KeepAlive) starts the new version, which proves itself by running
// 120 s awake with a working main thread. A separate launchd job, the watchdog, puts the previous version back if
// it does not.
//
// Only her login agent (XPC_SERVICE_NAME), never a test run. Never on the main thread: the network, files, the
// signature checks, tar and launchctl all run on one private serial queue. The log gets versions and short reasons:
// never the token, never a URL. Every path is injectable (UpdaterPaths), so tools/preview/updater.swift proves all
// of it in a temp folder without touching /Applications, ~/Library or ~/Documents.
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
    var stagedApp: URL { stateDir.appendingPathComponent("staged/LoulouBar.app", isDirectory: true) }
    var previousApp: URL { stateDir.appendingPathComponent("previous/LoulouBar.app", isDirectory: true) }
    var stateFile: URL { stateDir.appendingPathComponent("state.json") }
    var watchdogScript: URL { stateDir.appendingPathComponent("watchdog.sh") }
    var watchdogLog: URL { stateDir.appendingPathComponent("watchdog.log") }
    var watchdogPlist: URL { launchAgentsDir.appendingPathComponent("\(UpdateRules.watchdogLabel).plist") }
    func healthyMarker(_ version: String) -> URL { stateDir.appendingPathComponent("healthy-\(version)") }
}

/// What state.json says: the updater is installing `installing` over `previous`.
struct InstallRecord: Codable, Equatable {
    var installing: String
    var previous: String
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
    /// The staged copy is not newer than what runs (an ssh deploy overtook it): drop it.
    case discardStaged
    case wait(String)
    case install
}

struct UpdateError: Error, CustomStringConvertible {
    let why: String
    var description: String { why }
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
    /// The quiet moment: the Touch Bar untouched this long, and nobody at the Mac this long (or the display asleep).
    static let untouchedBar: Double = 600
    static let idleMac: Double = 300
    static let minBattery = 20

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
    /// Fast mode (update.fastOnce) only waits for nothing to be running.
    static func quietDecision(staged: String?, running: String, fast: Bool, _ q: QuietInputs) -> QuietDecision {
        guard let staged else { return .nothing }
        guard isNewer(staged, than: running) else { return .discardStaged }
        if let b = q.busy { return .wait(b) }
        if fast { return .install }
        if q.cameraOn { return .wait("a camera is on") }
        if q.secondsSinceBarTouch < untouchedBar { return .wait("the Touch Bar was touched in the last 10 min") }
        if !q.displayAsleep && (q.hidIdle ?? 0) < idleMac { return .wait("someone is at the Mac") }
        if !q.onAC && q.batteryPercent < minBattery { return .wait("on battery below \(minBattery)%") }
        return .install
    }

    // MARK: the watchdog

    /// The launchd job that outlives the app (see the script's header).
    static func watchdogPlist(_ p: UpdaterPaths, new: String, previous: String) -> Data? {
        guard components(new) != nil, components(previous) != nil else { return nil }
        let job: [String: Any] = [
            "Label": watchdogLabel,
            "ProgramArguments": ["/bin/bash", p.watchdogScript.path, new, previous],
            "RunAtLoad": true,
            "KeepAlive": false,
            "StandardOutPath": p.watchdogLog.path,
            "StandardErrorPath": p.watchdogLog.path,
        ]
        return try? PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0)
    }

    /// A string as one single-quoted shell word.
    static func shellQuoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: #"'\''"#) + "'" }

    /// The watchdog script. Versions are validated before they go anywhere near it; paths are single-quoted words.
    static func watchdogScript(_ p: UpdaterPaths, new: String, previous: String) -> String? {
        guard components(new) != nil, components(previous) != nil else { return nil }
        let q = shellQuoted
        return #"""
        #!/bin/bash
        # LoulouBar's update watchdog, written by Updater.swift for the install of v\#(new) over v\#(previous).
        # The next install writes a new one: do not edit.
        #
        # Its own launchd job (\#(watchdogLabel)), never a child of the app: when the app exits, launchd kills
        # what is left of the app job's process group, and a child would die with it. It uses nothing from either
        # version of the app.
        #
        # The new version proves itself by writing healthy-<version> after 120 s awake with a working main thread.
        # Without that within 120 checks 5 s apart (sleep does not count while the Mac sleeps: ~10 min awake), the
        # previous version goes back into /Applications and the bad one is remembered (update.badVersions), never
        # installed again. If the installed version changes under it (an ssh deploy), it leaves everything alone.
        # The environment overrides exist only for tools/preview/updater.swift: launchd sets none of them.
        set -u
        PATH=/usr/bin:/bin:/usr/sbin:/sbin

        D_STATE=\#(q(p.stateDir.path))
        D_APPS=\#(q(p.appsDir.path))
        D_AGENTS=\#(q(p.launchAgentsDir.path))
        D_APPLOG=\#(q(p.appLog.path))
        STATE="${UPDATE_STATE_DIR:-$D_STATE}"
        APPS="${APPS_DIR:-$D_APPS}"
        AGENTS="${LAUNCH_AGENTS_DIR:-$D_AGENTS}"
        APPLOG="${APP_LOG:-$D_APPLOG}"
        LAUNCHCTL="${LAUNCHCTL:-/bin/launchctl}"
        DEFAULTS="${DEFAULTS:-/usr/bin/defaults}"
        CODESIGN="${CODESIGN:-/usr/bin/codesign}"
        PKILL="${PKILL:-/usr/bin/pkill}"
        PLISTBUDDY="${PLISTBUDDY:-/usr/libexec/PlistBuddy}"
        OSASCRIPT="${OSASCRIPT:-/usr/bin/osascript}"
        ITERATIONS="${WATCHDOG_ITERATIONS:-120}"
        NAP="${WATCHDOG_SLEEP:-5}"
        GRACE="${WATCHDOG_GRACE:-12}"
        SETTLE="${WATCHDOG_SETTLE:-1}"

        LABEL=\#(watchdogLabel)
        DOMAIN="gui/$(/usr/bin/id -u)"
        APP="$APPS/LoulouBar.app"
        INCOMING="$APPS/.LoulouBar-incoming.app"
        MAIN_PLIST="$AGENTS/\#(mainLabel).plist"
        SELF_PLIST="$AGENTS/$LABEL.plist"
        RECORD="$STATE/state.json"
        PREVIOUS="$STATE/previous/LoulouBar.app"
        REJECTED="$STATE/rejected/LoulouBar.app"

        say() { echo "$(/bin/date '+%Y-%m-%d %H:%M:%S')  $*"; }

        # Last of all: forget this job. Its plist first (so a login does not start it again), then the job itself,
        # which ends this script.
        finish() {
          /bin/rm -f "$SELF_PLIST"
          "$LAUNCHCTL" bootout "$DOMAIN/$LABEL" >/dev/null 2>&1
          exit "$1"
        }

        NEW="${1:-\#(new)}"
        PREV="${2:-\#(previous)}"
        VERSION_RE='^[0-9]+(\.[0-9]+){1,3}$'
        if ! [[ $NEW =~ $VERSION_RE && $PREV =~ $VERSION_RE ]]; then say "bad arguments"; finish 2; fi
        MARKER="$STATE/healthy-$NEW"

        installed_version() { "$PLISTBUDDY" -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist" 2>/dev/null; }

        # renamex_np(RENAME_SWAP) through JavaScript for Automation (part of macOS): both paths trade places at once.
        swap_paths() {
          [ "$("$OSASCRIPT" -l JavaScript -e 'ObjC.import("stdio"); function run(a) { return String($.renamex_np(a[0], a[1], 2)) }' "$1" "$2" 2>/dev/null)" = "0" ]
        }

        # The previous version back in as $APP. With the swap there is never a moment without an app there; without
        # it (no JavaScript for Automation), two renames back to back. The bad version is kept aside, out of /Applications.
        restore_previous() {
          /bin/rm -rf "$INCOMING"
          /bin/mv "$PREVIOUS" "$INCOMING" || return 1
          if [ -e "$APP" ] && ! swap_paths "$INCOMING" "$APP"; then
            say "no atomic swap: two renames"
            /bin/rm -rf "$INCOMING.old"
            /bin/mv "$APP" "$INCOMING.old" || { /bin/mv "$INCOMING" "$PREVIOUS"; return 1; }
            if ! /bin/mv "$INCOMING" "$APP"; then /bin/mv "$INCOMING.old" "$APP"; /bin/mv "$INCOMING" "$PREVIOUS"; return 1; fi
            /bin/mv "$INCOMING.old" "$INCOMING"
          elif [ ! -e "$APP" ]; then
            /bin/mv "$INCOMING" "$APP" || return 1
          fi
          /bin/mkdir -p "$STATE/rejected"
          /bin/rm -rf "$REJECTED"
          /bin/mv "$INCOMING" "$REJECTED" 2>/dev/null || /bin/rm -rf "$INCOMING"
          return 0
        }

        say "watching v$NEW (previous v$PREV): $ITERATIONS checks, ${NAP}s apart"
        seen=0
        i=0
        while [ "$i" -lt "$ITERATIONS" ]; do
          /bin/sleep "$NAP"
          i=$((i + 1))
          if [ -e "$MARKER" ]; then
            say "v$NEW is healthy"
            /bin/rm -f "$SELF_PLIST"
            /bin/rm -f "$RECORD" "$MARKER"
            finish 0
          fi
          now="$(installed_version)"
          if [ "$now" = "$NEW" ]; then
            seen=1
          elif [ "$seen" = 1 ] || [ "$now" != "$PREV" ] || [ "$i" -ge "$GRACE" ]; then
            # someone deployed something else, or the install never happened: not ours to judge
            say "the installed app is v${now:-?}, not v$NEW: leaving everything as it is"
            finish 0
          fi
        done
        if [ "$seen" != 1 ]; then say "v$NEW never showed up: leaving everything as it is"; finish 0; fi

        say "v$NEW not healthy after $ITERATIONS checks: rolling back to v$PREV"
        if [ ! -d "$PREVIOUS" ]; then
          say "no previous version kept: cannot roll back"
          echo "$(/bin/date '+%H:%M:%S')  update: v$NEW not healthy after 10 min awake, no previous version to roll back to" >> "$APPLOG"
          finish 1
        fi
        "$LAUNCHCTL" unload "$MAIN_PLIST" >/dev/null 2>&1
        "$PKILL" -x LoulouBar >/dev/null 2>&1
        /bin/sleep "$SETTLE"
        if restore_previous; then
          if "$CODESIGN" --verify --deep --strict "$APP" >/dev/null 2>&1; then say "v$PREV restored, its signature verifies"
          else say "WARNING: the restored v$PREV does not verify"; fi
          "$DEFAULTS" write \#(bundleID) update.badVersions -array-add "$NEW"
          echo "$(/bin/date '+%H:%M:%S')  update: v$NEW not healthy after 10 min awake, rolled back to v$PREV" >> "$APPLOG"
        else
          say "rollback FAILED: v$NEW stays"
          echo "$(/bin/date '+%H:%M:%S')  update: v$NEW not healthy after 10 min awake, rollback failed" >> "$APPLOG"
        fi
        "$LAUNCHCTL" load "$MAIN_PLIST" >/dev/null 2>&1
        /bin/rm -f "$RECORD" "$MARKER"
        finish 0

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

    enum Key {
        static let paused = "updatesPaused", fastOnce = "update.fastOnce", badVersions = "update.badVersions"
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
    /// After a verified install, on main: main.swift's teardown and exit(0). launchd (KeepAlive) starts the new version.
    var onRestart: (() -> Void)?

    // main thread
    private(set) var fast = false
    private var checksOn = false
    private(set) var staged: String?
    private var installing = false
    private(set) var healthPending = false
    private var healthMarked = false
    private var launchedAt: CFTimeInterval = 0
    private var nextLook: CFTimeInterval = 0
    private var waitLogged: String?
    private var timer: DispatchSourceTimer?
    private var wakeObserver: NSObjectProtocol?

    // updater queue
    private var qStaged: String?
    private var qHealthPending = false
    private var lastCheck = Date.distantPast
    private var lastOutcome: String?

    init(running: String, paths: UpdaterPaths = .real, defaults: UserDefaults = .standard) {
        self.running = running
        self.paths = paths
        self.defaults = defaults
    }

    // MARK: launch

    /// At launch, on main. `checks`: may it look for and install updates (not --no-update, not paused)? The health
    /// check of a version it just installed runs either way (or the watchdog would roll a good version back).
    /// `launchState` gets true when this launch is such an install (main.swift skips the greeting then), on main,
    /// within half a second even if the disk is slow.
    func start(checks: Bool, launchState: @escaping (_ justInstalled: Bool) -> Void) {
        launchedAt = clock()
        checksOn = checks
        if !checks { log("update: not checking (--no-update or updatesPaused)") }
        if checks && defaults.bool(forKey: Key.fastOnce) {
            defaults.removeObject(forKey: Key.fastOnce)          // one shot
            fast = true
            log("update: fast mode on (update.fastOnce, now cleared): checking in 15 s, installing as soon as nothing is running")
        }
        var answered = false
        let answer: (Bool) -> Void = { justInstalled in
            guard !answered else { return }
            answered = true
            launchState(justInstalled)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { answer(false) }
        queue.async {
            let justInstalled = self.readLaunchRecord()
            DispatchQueue.main.async {
                if justInstalled {
                    self.healthPending = true
                    self.log("update: v\(self.running) was just installed: no greeting, healthy after \(Int(Self.healthyAfter)) s awake")
                }
                answer(justInstalled)
            }
            guard checks else { return }
            let s = self.findStaged()
            DispatchQueue.main.async { self.staged = s }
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

    /// state.json at launch (updater queue). True when it says this very version is being installed and it has not
    /// been proven healthy yet. A record naming another version (rolled back, or replaced over ssh) is deleted.
    func readLaunchRecord() -> Bool {
        let fm = FileManager.default
        guard let data = try? Data(contentsOf: paths.stateFile) else { return false }
        let record = try? JSONDecoder().decode(InstallRecord.self, from: data)
        if let record, record.installing == running {
            guard !fm.fileExists(atPath: paths.healthyMarker(running).path) else {
                // proven already, and its watchdog is gone (it would have cleaned up): nothing left to do
                try? fm.removeItem(at: paths.stateFile)
                try? fm.removeItem(at: paths.healthyMarker(running))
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

    /// A verified copy staged by an earlier launch (updater queue): kept if still newer and still verifying.
    private func findStaged() -> String? {
        let app = paths.stagedApp
        guard FileManager.default.fileExists(atPath: app.path) else { return nil }
        if let v = UpdateRules.bundleVersion(app), UpdateRules.isNewer(v, than: running), UpdateRules.verifyApp(app, version: v) == nil {
            qStaged = v
            log("update: v\(v) is staged from before, waiting for a quiet moment")
            return v
        }
        try? FileManager.default.removeItem(at: app.deletingLastPathComponent())
        qStaged = nil
        return nil
    }

    // MARK: checking

    /// The harness runs a check synchronously (with `fetch` injected).
    func checkNow(reason: String = "test") { queue.sync { check(reason: reason) } }
    /// Waits for whatever the updater queue is doing (the harness).
    func drain() { queue.sync {} }
    var stagedOnQueue: String? { queue.sync { qStaged } }

    /// A check outcome goes in the log only when it differs from the last one.
    private func outcome(_ s: String) {
        guard s != lastOutcome else { return }
        lastOutcome = s
        log("update: \(s)")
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

    /// Steps 1-4 (updater queue): the latest release, judged, and its two assets downloaded into the state folder.
    private func check(reason: String) {
        guard !qHealthPending else { return }       // this version proves itself first (its watchdog is counting)
        guard !defaults.bool(forKey: Key.paused) else { outcome("paused (updatesPaused), not checking"); return }
        let token: String
        switch UpdateRules.readToken(at: paths.tokenFile, uid: uid) {
        case .success(let t): token = t
        case .failure(let problem): outcome("\(problem), not checking"); return
        }
        lastCheck = Date()
        let latestURL = URL(string: "https://api.github.com/repos/\(UpdateRules.repo)/releases/latest")!
        let latest = fetch(request(latestURL, token: token, accept: "application/vnd.github+json"), 1 << 20, nil, 30)
        guard latest.status == 200, latest.error == nil, let body = latest.data else {
            switch latest.status {
            // a private repo answers 404 to a token that cannot see it, too
            case 404: outcome("no release published yet (or the token cannot see the repo)")
            case 401, 403: outcome("GitHub refused the token (HTTP \(latest.status))")
            default: outcome("check failed (\(latest.why))")
            }
            return
        }
        let bad = defaults.stringArray(forKey: Key.badVersions) ?? []
        switch UpdateRules.evaluateRelease(body, running: running, badVersions: bad) {
        case .upToDate(let v): outcome("up to date (latest release v\(v))")
        case .knownBad(let v): outcome("v\(v) was rolled back once, not installing it again")
        case .rejected(let why): outcome("latest release ignored (\(why))")
        case .update(let v, let tar, let sum):
            if qStaged == v { outcome("v\(v) is downloaded, waiting for a quiet moment"); return }
            log("update: v\(v) found (\(reason) check), downloading")
            lastOutcome = nil
            if let why = download(v, tarball: tar, checksum: sum, token: token) { outcome("v\(v) not staged (\(why))") }
        }
    }

    private func download(_ v: String, tarball: ReleaseAsset, checksum: ReleaseAsset, token: String) -> String? {
        let fm = FileManager.default
        let dir = paths.stateDir.appendingPathComponent("download", isDirectory: true)
        try? fm.removeItem(at: dir)
        guard (try? makeDir(dir)) != nil else { return "cannot make the download folder" }
        defer { try? fm.removeItem(at: dir) }
        let tarFile = dir.appendingPathComponent(tarball.name), sumFile = dir.appendingPathComponent(checksum.name)
        let jobs: [(ReleaseAsset, URL, Int, TimeInterval)] = [
            (checksum, sumFile, UpdateRules.maxChecksumFile, 60),
            (tarball, tarFile, UpdateRules.maxTarball, 600),     // 3 MB over a slow line in Beirut: minutes, not 30 s
        ]
        for (asset, file, limit, timeout) in jobs {
            let url = URL(string: "https://api.github.com/repos/\(UpdateRules.repo)/releases/assets/\(asset.id)")!
            let r = fetch(request(url, token: token, accept: "application/octet-stream"), limit, file, timeout)
            guard r.status == 200, r.error == nil else { return "\(asset.name): \(r.why)" }
        }
        return stage(tarball: tarFile, checksum: sumFile, version: v)
    }

    /// Steps 5-9 on a downloaded pair (updater queue, or the harness): the checksum, the tar's shape, the signature
    /// and the signed Info.plist, a copy for rollback.sh, then <state>/staged/LoulouBar.app. Nil when staged.
    func stage(tarball: URL, checksum: URL, version v: String) -> String? {
        let fm = FileManager.default
        guard let text = try? String(contentsOf: checksum, encoding: .utf8),
              let want = UpdateRules.expectedSHA256(fromChecksumFile: text) else { return "the .sha256 file is malformed" }
        guard let got = UpdateRules.sha256(of: tarball) else { return "cannot read the tarball" }
        guard got == want else { return "SHA-256 mismatch" }
        let x = paths.stateDir.appendingPathComponent("extract", isDirectory: true)
        try? fm.removeItem(at: x)
        guard (try? makeDir(x)) != nil else { return "cannot make the extract folder" }
        defer { try? fm.removeItem(at: x) }
        let tar = Updater.run("/usr/bin/tar", ["-xzf", tarball.path, "-C", x.path])
        guard tar.status == 0 else { return "tar failed (\(tar.status))" }
        let app: URL
        switch UpdateRules.extractedApp(in: x) {
        case .success(let a): app = a
        case .failure(let e): return e.why
        }
        if let why = UpdateRules.verifyApp(app, version: v) { return why }
        keepForRollbackScript(tarball, version: v)
        let dir = paths.stagedApp.deletingLastPathComponent()
        do {
            try? fm.removeItem(at: dir)                  // an older staged version goes
            try makeDir(dir)
            try fm.moveItem(at: app, to: paths.stagedApp)
        } catch { return "cannot stage the app" }
        qStaged = v
        DispatchQueue.main.async { self.staged = v; self.waitLogged = nil }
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

    // MARK: installing

    /// Every second from main.swift's tick: the health check of a version just installed, and, while a verified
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
        switch UpdateRules.quietDecision(staged: s, running: running, fast: fast, inputs()) {
        case .nothing:
            return
        case .discardStaged:
            staged = nil
            log("update: dropping the staged v\(s), not newer than v\(running)")
            queue.async {
                try? FileManager.default.removeItem(at: self.paths.stagedApp.deletingLastPathComponent())
                self.qStaged = nil
            }
        case .wait(let why):
            if waitLogged != s { waitLogged = s; log("update: v\(s) waits for a quiet moment (\(why))") }
        case .install:
            installing = true
            log("update: installing v\(s)\(fast ? " (fast mode)" : "")")
            queue.async {
                let ok = self.install(s)
                let left = self.qStaged
                DispatchQueue.main.async { self.installed(s, ok, staged: left) }
            }
        }
    }

    private func installed(_ v: String, _ ok: Bool, staged left: String?) {
        guard ok else {
            installing = false
            staged = left
            nextLook = clock() + 3600                    // try again in an hour, not every 5 s
            return
        }
        log("update: installed v\(v), restarting")      // on main: written to the file before the exit
        if let restart = onRestart { restart() } else { exit(0) }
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

    /// Steps a-d (updater queue). True when the new version is in /Applications and the old one kept for the
    /// watchdog; false when /Applications is as it was (and why is logged).
    func install(_ v: String) -> Bool {
        let fm = FileManager.default
        let staged = paths.stagedApp, live = paths.installedApp, incoming = paths.incomingApp, previous = paths.previousApp
        let domain = "gui/\(uid)", job = "gui/\(uid)/\(UpdateRules.watchdogLabel)"
        func fail(_ why: String) -> Bool { log("update: install of v\(v) aborted (\(why))"); return false }

        // a. the staged copy once more, right before it goes live (TOCTOU), and the app it replaces is the one running
        guard UpdateRules.isNewer(v, than: running) else { return fail("not newer than v\(running)") }
        if let why = UpdateRules.verifyApp(staged, version: v) {
            try? fm.removeItem(at: staged.deletingLastPathComponent())
            qStaged = nil
            return fail("the staged copy no longer verifies: \(why)")
        }
        guard UpdateRules.bundleVersion(live) == running else { return fail("the app in Applications is not the running v\(running)") }

        // b. what the new version reads at launch (and no stale marker from an earlier run, which the watchdog would
        // take for this launch proving itself)
        try? fm.removeItem(at: paths.healthyMarker(v))
        do {
            try makeDir(paths.stateDir)
            try JSONEncoder().encode(InstallRecord(installing: v, previous: running)).write(to: paths.stateFile, options: .atomic)
        } catch { return fail("cannot write state.json") }
        func forgetRecord() { try? fm.removeItem(at: paths.stateFile) }

        // c. the watchdog, a launchd job of its own (a child of the app would die with it)
        guard let script = UpdateRules.watchdogScript(paths, new: v, previous: running),
              let plist = UpdateRules.watchdogPlist(paths, new: v, previous: running) else { forgetRecord(); return fail("bad versions") }
        do {
            try Data(script.utf8).write(to: paths.watchdogScript, options: .atomic)
            guard chmod(paths.watchdogScript.path, 0o700) == 0 else { throw UpdateError(why: "chmod") }
            try fm.createDirectory(at: paths.launchAgentsDir, withIntermediateDirectories: true)
            try plist.write(to: paths.watchdogPlist, options: .atomic)
            guard chmod(paths.watchdogPlist.path, 0o644) == 0 else { throw UpdateError(why: "chmod") }
        } catch {
            try? fm.removeItem(at: paths.watchdogPlist)
            forgetRecord()
            return fail("cannot write the watchdog")
        }
        _ = launchctl(["bootout", job])                  // a leftover from an earlier run, if any
        var booted = launchctl(["bootstrap", domain, paths.watchdogPlist.path]) == 0
        if !booted { Thread.sleep(forTimeInterval: 1); booted = launchctl(["bootstrap", domain, paths.watchdogPlist.path]) == 0 }
        guard booted else {
            try? fm.removeItem(at: paths.watchdogPlist)
            forgetRecord()
            return fail("launchctl bootstrap of the watchdog failed")
        }
        func undo(_ why: String) -> Bool {
            _ = launchctl(["bootout", job])
            try? fm.removeItem(at: paths.watchdogPlist)
            forgetRecord()
            return fail(why)
        }

        // d. the atomic swap: /Applications/LoulouBar.app is never missing, even if the power goes now
        do {
            try? fm.removeItem(at: incoming)             // left by an install cut short
            try makeDir(previous.deletingLastPathComponent())
            try? fm.removeItem(at: previous)             // the backup from the update before
            try fm.moveItem(at: staged, to: incoming)
        } catch {
            if fm.fileExists(atPath: incoming.path) && !fm.fileExists(atPath: staged.path) { try? fm.moveItem(at: incoming, to: staged) }
            return undo("cannot put the new version next to the app")
        }
        guard swapItems(incoming, live) else {
            try? fm.moveItem(at: incoming, to: staged)
            return undo("the atomic swap failed")
        }
        // the old version is now at the incoming path: keep it where the watchdog looks
        do {
            try fm.moveItem(at: incoming, to: previous)
        } catch {
            if swapItems(incoming, live) {
                try? fm.moveItem(at: incoming, to: staged)
                return undo("cannot keep the previous version")
            }
            log("update: v\(v) is in place but the previous version could not be kept: no rollback possible")
        }
        qStaged = nil
        return true
    }

    // MARK: helpers

    private func makeDir(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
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
