import Cocoa
import CryptoKit

// The self-updater (Updater.swift), proved offscreen with no network and without going near the real /Applications,
// ~/Library or ~/Documents: every path lives in a temp sandbox whose names have spaces in them. Versions and tags,
// the release JSON, the redirect's Authorization rule (the pure decision and the real delegate method), checksums,
// the token file's rules, the code signature (a dummy app signed with Ahmad's identity the way build.sh signs passes;
// ad-hoc, unsigned, another identifier or a relabeled Info.plist fail), unpacking (gzip only, under a cap, one tar of
// LoulouBar.app, work folders that are always fresh and always removed), a whole check with the network injected
// (a pulled or re-uploaded release drops the staged copy, a refused upload is not downloaded again), the install
// (stage -> atomic swap -> previous kept, and failures that leave /Applications as it was, a newer release staged
// meanwhile), the watchdog's permanent launchd job (its plist byte-identical for every version and install, never
// rewritten; made sure of at launch: missing, different, identical, not loaded, and a job that cannot be loaded, which
// pauses installs and touches nothing), the generated watchdog run for real with shim tools (nothing to watch at
// login; state.json the only input; the 10 health minutes: healthy, rollback with ControlStrip restarted and a hung
// app killed, a damaged backup, a power cut mid-install, the agent unloaded, someone else's version or the same version
// redeployed, an install that never happened; then 24 h of crash-loop watching against launchctl print's real format:
// 5 abnormal exits in 10 awake minutes roll back, 4 do not, SIGTERM/SIGKILL/exit 0 never count, a reload's runs reset,
// output it cannot read never counts, progress resumed after a reboot, disarmed at the end, and a deploy that lands or
// an agent unloaded at the last moment makes it stand down; only a kept copy signed by Ahmad goes back in, checked with
// the real codesign; nothing in the environment changes a path, a tool or a timing, nor a BASH_ENV, unless the harness
// passes --harness), the quiet-moment table, and the health check after a launch (any run of the new version, the
// rollback test hook, nothing the watchdog needs deleted during its 24 h).
//
// No launchctl here is ever the real one: every Updater gets a FakeLaunchd, and the watchdog runs with a shim (its runs
// without --harness, as launchd runs it, stop before any tool but the real PlistBuddy reading a sandbox app).
//
// Every app it signs with Ahmad's identity is a 0.x version, so none of them could ever be newer than a real install
// (and its files are called harness-...); they are deleted at the end even when a check fails.
//
//   bash tools/preview.sh updater /tmp/updater-check.png
//   UPDATER_VERIFY_TARBALL=LoulouBar-v1.45.tar.gz UPDATER_VERIFY_VERSION=1.45 bash tools/preview.sh updater /tmp/x.png
//     (also runs the app's own stage pipeline on a real release tarball and its .sha256, as release.sh produces them)

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}

let fm = FileManager.default
let sandbox = fm.temporaryDirectory.appendingPathComponent("loulou updater harness \(getpid())", isDirectory: true)
try? fm.removeItem(at: sandbox)
try! fm.createDirectory(at: sandbox, withIntermediateDirectories: true)

func sh(_ tool: String, _ args: [String], env: [String: String]? = nil) -> (status: Int32, output: String) {
    Updater.run(tool, args, env: env)
}
func dir(_ u: URL) -> URL { try! fm.createDirectory(at: u, withIntermediateDirectories: true); return u }
func write(_ s: String, to u: URL, mode: mode_t? = nil) {
    try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? fm.removeItem(at: u)
    try! Data(s.utf8).write(to: u)
    if let mode { chmod(u.path, mode) }
}
let q = UpdateRules.shellQuoted

/// Log lines collected from any thread (the updater logs from its own queue).
final class Lines {
    private var lines: [String] = []
    private let lock = NSLock()
    func add(_ s: String) { lock.lock(); lines.append(s); lock.unlock() }
    var all: [String] { lock.lock(); defer { lock.unlock() }; return lines }
    var last: String? { all.last }
    func contains(_ s: String) -> Bool { all.contains(s) }
    func contains(where f: (String) -> Bool) -> Bool { all.contains(where: f) }
    func count(_ f: (String) -> Bool) -> Int { all.filter(f).count }
}
let logs = Lines()
func inode(_ u: URL) -> UInt64? { (try? fm.attributesOfItem(atPath: u.path))?[.systemFileNumber] as? UInt64 }
func exists(_ u: URL) -> Bool { fm.fileExists(atPath: u.path) }
func size(_ u: URL) -> Int { (try? fm.attributesOfItem(atPath: u.path))?[.size] as? Int ?? 0 }
/// Folders a check works in (download-<uuid>, extract-<uuid>) left in the state folder.
func workLeft(_ P: UpdaterPaths) -> [String] {
    ((try? fm.contentsOfDirectory(atPath: P.stateDir.path)) ?? []).filter { $0.hasPrefix("download") || $0.hasPrefix("extract") }
}

/// An UpdaterPaths entirely inside the sandbox ("Application Support", "Launch Agents": spaces everywhere).
func sandboxPaths(_ name: String) -> UpdaterPaths {
    let root = dir(sandbox.appendingPathComponent(name, isDirectory: true))
    let support = root.appendingPathComponent("Application Support/LoulouBar", isDirectory: true)
    return UpdaterPaths(stateDir: support.appendingPathComponent("update", isDirectory: true),
                        tokenFile: support.appendingPathComponent("github-token"),
                        appsDir: dir(root.appendingPathComponent("Applications", isDirectory: true)),
                        launchAgentsDir: dir(root.appendingPathComponent("Launch Agents", isDirectory: true)),
                        releasesDir: root.appendingPathComponent("Documents/loulou/releases", isDirectory: true),
                        appLog: root.appendingPathComponent("Logs/LoulouBar.log"))
}

/// UserDefaults that never reach ~/Library/Preferences.
final class MemoryDefaults: UserDefaults {
    var store: [String: Any] = [:]
    override func object(forKey k: String) -> Any? { store[k] }
    override func bool(forKey k: String) -> Bool { store[k] as? Bool ?? false }
    override func stringArray(forKey k: String) -> [String]? { store[k] as? [String] }
    override func set(_ v: Any?, forKey k: String) { store[k] = v }
    override func removeObject(forKey k: String) { store[k] = nil }
}
func memoryDefaults() -> MemoryDefaults { MemoryDefaults(suiteName: "ca.loulou.touchbar.updater-harness")! }

func spin(until cond: () -> Bool, timeout: TimeInterval = 5) -> Bool {
    let end = Date().addingTimeInterval(timeout)
    while !cond() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    return cond()
}

// ---------------------------------------------------------------------------------------------------------------
// dummy apps: a tiny real executable in a LoulouBar.app, signed like build.sh signs (or not). Always 0.x versions.

let tinyExe = sandbox.appendingPathComponent("tiny")
write("int main(void) { return 0; }\n", to: sandbox.appendingPathComponent("tiny.c"))
if sh("/usr/bin/cc", ["-o", tinyExe.path, sandbox.appendingPathComponent("tiny.c").path]).status != 0 {
    try? fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: tinyExe)
}

let signKeychain = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Keychains/loulou-signing.keychain-db").path
let signPassword = (try? String(contentsOfFile: fm.homeDirectoryForCurrentUser
    .appendingPathComponent(".config/loulou-signing/keychain-password").path, encoding: .utf8))?
    .trimmingCharacters(in: .whitespacesAndNewlines)
let signID = "4D6CDD609A0571520EDB643AAC8F41D42D76638D"
var keychainUnlocked = false

enum Signing { case none, adhoc, ahmad }

@discardableResult
func makeApp(in parent: URL, version: String, bundleID: String = "ca.loulou.touchbar", signing: Signing, extraFile: (String, Int)? = nil) -> URL {
    precondition(version.hasPrefix("0."), "the harness only ever makes 0.x apps (never newer than a real install)")
    let app = parent.appendingPathComponent("LoulouBar.app", isDirectory: true)
    try? fm.removeItem(at: app)
    let macos = dir(app.appendingPathComponent("Contents/MacOS", isDirectory: true))
    try! fm.copyItem(at: tinyExe, to: macos.appendingPathComponent("LoulouBar"))
    let info: [String: Any] = ["CFBundleExecutable": "LoulouBar", "CFBundleIdentifier": bundleID, "CFBundleName": "LoulouBar",
                               "CFBundleShortVersionString": version, "CFBundleVersion": version, "CFBundlePackageType": "APPL"]
    try! PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        .write(to: app.appendingPathComponent("Contents/Info.plist"))
    if let (name, bytes) = extraFile {
        try! Data(count: bytes).write(to: dir(app.appendingPathComponent("Contents/Resources")).appendingPathComponent(name))
    }
    switch signing {
    case .none: break
    case .adhoc: _ = sh("/usr/bin/codesign", ["--force", "--deep", "--sign", "-", app.path])
    case .ahmad:
        if !keychainUnlocked, let pw = signPassword {
            keychainUnlocked = sh("/usr/bin/security", ["unlock-keychain", "-p", pw, signKeychain]).status == 0
        }
        let r = sh("/usr/bin/codesign", ["--force", "--deep", "--keychain", signKeychain, "--sign", signID, app.path])
        if r.status != 0 { print("  (codesign with Ahmad's identity failed: \(r.output.trimmingCharacters(in: .whitespacesAndNewlines)))") }
    }
    return app
}

func setVersion(_ app: URL, _ v: String) {
    let plist = app.appendingPathComponent("Contents/Info.plist")
    var info = UpdateRules.bundleInfo(app)!
    info["CFBundleShortVersionString"] = v
    try! PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plist)
}

/// A release pair the way release.sh makes it (COPYFILE_DISABLE=1 tar with no metadata, and "<hex>  <name>"), under a
/// harness- name so it can never be mistaken for a real release file.
func makeRelease(_ name: String, from parent: URL, items: [String] = ["LoulouBar.app"], into out: URL, tolerateTarErrors: Bool = false) -> (tar: URL, sum: URL) {
    let tar = dir(out).appendingPathComponent("harness-" + name)
    try? fm.removeItem(at: tar)
    let r = sh("/usr/bin/tar", ["--no-mac-metadata", "--no-xattrs", "--no-acls", "--no-fflags", "-czf", tar.path, "-C", parent.path] + items,
               env: ["COPYFILE_DISABLE": "1", "PATH": "/usr/bin:/bin"])
    if r.status != 0 && !tolerateTarErrors { print("  (tar failed: \(r.output))") }
    return (tar, writeSum(for: tar, name: name))
}
func writeSum(for tar: URL, name: String) -> URL {
    let sum = tar.deletingLastPathComponent().appendingPathComponent(tar.lastPathComponent + ".sha256")
    write("\(UpdateRules.sha256(of: tar) ?? "")  \(name)\n", to: sum)
    return sum
}
/// launchd as the updater sees it: the watchdog's job (loaded or not) and every call recorded. A bootstrap (RunAtLoad)
/// or a kickstart starts the watchdog, which touches watchdog-up-<the version state.json names> as soon as it runs,
/// unless `starts` is false (launchd took the job but never runs it: its background item switched off).
final class FakeLaunchd {
    let P: UpdaterPaths
    var loaded: Bool
    var bootstrapWorks = true
    var kickstartWorks = true
    var starts = true
    private let lock = NSLock()
    private var log: [[String]] = []
    var calls: [[String]] { lock.lock(); defer { lock.unlock() }; return log }
    func count(_ verb: String) -> Int { calls.filter { $0.first == verb }.count }
    init(_ P: UpdaterPaths, loaded: Bool = false) { self.P = P; self.loaded = loaded }
    func run(_ args: [String]) -> Int32 {
        lock.lock(); log.append(args); lock.unlock()
        switch args.first {
        case "print": return loaded ? 0 : 113
        case "bootstrap":
            guard bootstrapWorks else { return 5 }
            loaded = true
            started()
            return 0
        case "bootout": loaded = false; return 0
        case "kickstart":
            guard loaded else { return 113 }
            guard kickstartWorks else { return 5 }
            started()
            return 0
        default: return 0
        }
    }
    private func started() {
        guard starts, let d = try? Data(contentsOf: P.stateFile), let r = try? JSONDecoder().decode(InstallRecord.self, from: d) else { return }
        write("", to: P.watchdogUpMarker(r.installing))
    }
}
/// The watchdog's job as Ahmad's registration leaves it: its plist written (0644). Pair with FakeLaunchd(loaded: true).
func registerJob(_ P: UpdaterPaths) {
    try? fm.createDirectory(at: P.launchAgentsDir, withIntermediateDirectories: true)
    try! UpdateRules.watchdogPlist(P)!.write(to: P.watchdogPlist)
    chmod(P.watchdogPlist.path, 0o644)
}
/// Every Updater the harness makes: never the real launchctl (a bootstrap would register a job on this Mac).
func makeUpdater(_ running: String, _ P: UpdaterPaths, _ d: UserDefaults? = nil, launchd: FakeLaunchd? = nil) -> Updater {
    let u = Updater(running: running, paths: P, defaults: d ?? memoryDefaults())
    u.launchctl = (launchd ?? FakeLaunchd(P)).run
    u.log = { logs.add($0) }
    return u
}
/// What a file is right now: its bytes, inode and modification date (a rewrite changes at least one).
func fileState(_ u: URL) -> String {
    let a = try? fm.attributesOfItem(atPath: u.path)
    return "\((try? Data(contentsOf: u)).map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() } ?? "none") \(inode(u) ?? 0) \((a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
}
/// A staged copy as an earlier launch left it: the app and its release.json.
func stageByHand(_ P: UpdaterPaths, _ v: String, asset: Int, signing: Signing = .ahmad) {
    makeApp(in: dir(P.stagedDir), version: v, signing: signing)
    try! JSONEncoder().encode(StagedRelease(version: v, asset: asset, sha256: "")).write(to: P.stagedRecord)
}

let fakeToken = "github_pat_HARNESS_not_a_real_token_0123456789"

// ---------------------------------------------------------------------------------------------------------------
print("1. versions")
let ladder = ["1.44", "1.44.1", "1.45", "1.100"]
for (a, b) in zip(ladder, ladder.dropFirst()) {
    check("\(a) < \(b)", UpdateRules.compare(a, b) == .orderedAscending && UpdateRules.isNewer(b, than: a) && !UpdateRules.isNewer(a, than: b))
}
check("1.44 == 1.44.0 (missing parts are 0)", UpdateRules.compare("1.44", "1.44.0") == .orderedSame && !UpdateRules.isNewer("1.44.0", than: "1.44"))
check("1.45 == 1.45: not newer", UpdateRules.compare("1.45", "1.45") == .orderedSame && !UpdateRules.isNewer("1.45", than: "1.45"))
check("2.0 > 1.100", UpdateRules.isNewer("2.0", than: "1.100"))
check("four parts", UpdateRules.components("1.2.3.4") == [1, 2, 3, 4])
check("every harness version (0.x) is older than any real release", ["0.0", "0.1", "0.2", "0.3", "0.4"].allSatisfy { UpdateRules.isNewer("1.44", than: $0) })
for bad in ["1", "1.", ".1", "1..2", "1.2.3.4.5", "1.a", "", " 1.2", "1.2 ", "-1.2", "1.2\n", "v1.2", "1.2-beta", "１.２", "1.٤٥", "9999999999.1", "1,2"] {
    check("malformed \(bad.debugDescription) rejected", UpdateRules.components(bad) == nil && UpdateRules.compare(bad, "1.0") == nil
          && !UpdateRules.isNewer(bad, than: "1.0") && !UpdateRules.isNewer("1.0", than: bad))
}

print("2. tags")
check("v1.45 -> 1.45", UpdateRules.version(fromTag: "v1.45") == "1.45")
check("v1.44.1 -> 1.44.1", UpdateRules.version(fromTag: "v1.44.1") == "1.44.1")
for bad in ["v1.45; rm -rf", "v1.45-beta", "../v1", "v1", "1.45", "V1.45", "v1.45\n", "v 1.45", "v1.45/..", "vv1.45", "v1.2.3.4.5", "", "v$(id)", "v1.45 "] {
    check("tag \(bad.debugDescription) rejected", UpdateRules.version(fromTag: bad) == nil)
}

print("3. the release JSON")
func releaseJSON(tag: String = "v1.45", draft: Bool? = false, prerelease: Bool? = false, assets: [(Int, String, Int, String)]) -> Data {
    var o: [String: Any] = ["tag_name": tag, "name": tag, "assets": assets.map { ["id": $0.0, "name": $0.1, "size": $0.2, "state": $0.3,
        "url": "https://api.github.com/repos/madmalli05/loulou-bar/releases/assets/\($0.0)"] }]
    if let draft { o["draft"] = draft }
    if let prerelease { o["prerelease"] = prerelease }
    return try! JSONSerialization.data(withJSONObject: o)
}
func isRejected(_ c: ReleaseCheck) -> Bool { if case .rejected = c { return true }; return false }
let tarA = (13, "LoulouBar-v1.45.tar.gz", 2_894_418, "uploaded"), sumA = (14, "LoulouBar-v1.45.tar.gz.sha256", 89, "uploaded")
let decoys = [(11, "LoulouBar-v1.45.tar.gz.sig", 100, "uploaded"), (12, "LoulouBar-v1.44.tar.gz", 2_800_000, "uploaded"), (15, "notes.txt", 10, "uploaded")]
let goodRelease = releaseJSON(assets: decoys + [tarA, sumA])
check("the right two assets are picked", UpdateRules.evaluateRelease(goodRelease, running: "1.44", badVersions: [])
      == .update(version: "1.45", tarball: ReleaseAsset(id: 13, name: tarA.1, size: tarA.2), checksum: ReleaseAsset(id: 14, name: sumA.1, size: sumA.2)))
check("no .sha256: rejected", isRejected(UpdateRules.evaluateRelease(releaseJSON(assets: decoys + [tarA]), running: "1.44", badVersions: [])))
check("no tarball: rejected", isRejected(UpdateRules.evaluateRelease(releaseJSON(assets: [sumA]), running: "1.44", badVersions: [])))
let big = (13, "LoulouBar-v1.45.tar.gz", 50 * 1024 * 1024 + 1, "uploaded"), justFits = (13, "LoulouBar-v1.45.tar.gz", 50 * 1024 * 1024, "uploaded")
check("over 50 MB: rejected", isRejected(UpdateRules.evaluateRelease(releaseJSON(assets: [big, sumA]), running: "1.44", badVersions: [])))
check("exactly 50 MB: fine", { if case .update = UpdateRules.evaluateRelease(releaseJSON(assets: [justFits, sumA]), running: "1.44", badVersions: []) { return true }; return false }())
check("a draft: rejected", isRejected(UpdateRules.evaluateRelease(releaseJSON(draft: true, assets: [tarA, sumA]), running: "1.44", badVersions: [])))
check("a prerelease: rejected", isRejected(UpdateRules.evaluateRelease(releaseJSON(prerelease: true, assets: [tarA, sumA]), running: "1.44", badVersions: [])))
check("draft/prerelease flags missing: rejected", isRejected(UpdateRules.evaluateRelease(releaseJSON(draft: nil, prerelease: nil, assets: [tarA, sumA]), running: "1.44", badVersions: [])))
check("same version: up to date", UpdateRules.evaluateRelease(goodRelease, running: "1.45", badVersions: []) == .upToDate(latest: "1.45"))
check("older release: up to date", UpdateRules.evaluateRelease(goodRelease, running: "1.46", badVersions: []) == .upToDate(latest: "1.45"))
check("rolled back once: skipped", UpdateRules.evaluateRelease(goodRelease, running: "1.44", badVersions: ["1.45"]) == .knownBad("1.45"))
check("tag v1.45-beta: rejected", isRejected(UpdateRules.evaluateRelease(releaseJSON(tag: "v1.45-beta", assets: [tarA, sumA]), running: "1.44", badVersions: [])))
check("two tarballs with the same name: rejected", isRejected(UpdateRules.evaluateRelease(releaseJSON(assets: [tarA, tarA, sumA]), running: "1.44", badVersions: [])))
check("an asset still uploading: rejected", isRejected(UpdateRules.evaluateRelease(releaseJSON(assets: [(13, tarA.1, tarA.2, "open"), sumA]), running: "1.44", badVersions: [])))
check("not JSON: rejected", isRejected(UpdateRules.evaluateRelease(Data("<html>".utf8), running: "1.44", badVersions: [])))

print("4. redirects: the token never leaves api.github.com")
let redirects: [(String?, RedirectDecision)] = [
    ("https://api.github.com/repos/madmalli05/loulou-bar/releases/assets/13", .follow(keepAuthorization: true)),
    ("https://API.GitHub.com/repositories/1/releases/assets/13", .follow(keepAuthorization: true)),
    ("https://objects.githubusercontent.com/github-production-release-asset-2e65be/1/2?X-Amz-Signature=abc", .follow(keepAuthorization: false)),
    ("https://release-assets.githubusercontent.com/github-production-release-asset/1?sig=abc", .follow(keepAuthorization: false)),
    ("https://api.github.com.evil.example/x", .follow(keepAuthorization: false)),
    ("https://api.github.com:8443/x", .follow(keepAuthorization: false)),
    ("https://someone@api.github.com/x", .follow(keepAuthorization: false)),
    ("http://api.github.com/x", .refuse),
    ("http://objects.githubusercontent.com/x", .refuse),
    ("ftp://api.github.com/x", .refuse),
    (nil, .refuse),
]
for (u, want) in redirects {
    check("\(u ?? "nil") -> \(want)", UpdateRules.redirect(to: u.flatMap { URL(string: $0) }) == want)
}
do {
    let session = URLSession(configuration: .ephemeral)
    let task = session.dataTask(with: URL(string: "https://api.github.com/")!)       // never resumed: no network
    let from = HTTPURLResponse(url: URL(string: "https://api.github.com/repos/madmalli05/loulou-bar/releases/assets/13")!,
                               statusCode: 302, httpVersion: "HTTP/1.1", headerFields: nil)!
    func follow(_ to: String) -> (called: Bool, request: URLRequest?) {
        var r = URLRequest(url: URL(string: to)!)
        r.setValue("Bearer \(fakeToken)", forHTTPHeaderField: "Authorization")
        r.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        var called = false, out: URLRequest?
        UpdateFetch(limit: 10).urlSession(session, task: task, willPerformHTTPRedirection: from, newRequest: r) { called = true; out = $0 }
        return (called, out)
    }
    let storage = follow("https://objects.githubusercontent.com/github-production-release-asset/1?X-Amz-Signature=abc")
    check("delegate: to the storage host, Authorization removed",
          storage.called && storage.request != nil && storage.request?.value(forHTTPHeaderField: "Authorization") == nil
          && storage.request?.value(forHTTPHeaderField: "Accept") == "application/octet-stream")
    let api = follow("https://api.github.com/repositories/1/releases/assets/13")
    check("delegate: within api.github.com, Authorization kept", api.request?.value(forHTTPHeaderField: "Authorization") == "Bearer \(fakeToken)")
    let plain = follow("http://objects.githubusercontent.com/x")
    check("delegate: not https, not followed", plain.called && plain.request == nil)
    session.invalidateAndCancel()
}

print("5. checksums")
let blob = sandbox.appendingPathComponent("blob with spaces.bin")
var bytes = [UInt8](repeating: 0, count: 3 * 1024 * 1024 + 17)       // over the 1 MB read size
for i in bytes.indices { bytes[i] = UInt8(truncatingIfNeeded: i &* 31 &+ i >> 7) }
try! Data(bytes).write(to: blob)
let blobHash = UpdateRules.sha256(of: blob) ?? ""
let cliHash = sh("/usr/bin/shasum", ["-a", "256", blob.path]).output.split(separator: " ").first.map(String.init) ?? "?"
check("streamed SHA-256 equals shasum -a 256", blobHash == cliHash, blobHash)
check("'<hex>  name' parsed", UpdateRules.expectedSHA256(fromChecksumFile: "\(blobHash)  LoulouBar-v1.45.tar.gz\n") == blobHash)
check("the hex alone parsed", UpdateRules.expectedSHA256(fromChecksumFile: blobHash) == blobHash)
check("uppercase rejected", UpdateRules.expectedSHA256(fromChecksumFile: blobHash.uppercased()) == nil)
check("63 characters rejected", UpdateRules.expectedSHA256(fromChecksumFile: String(blobHash.dropLast())) == nil)
check("65 characters rejected", UpdateRules.expectedSHA256(fromChecksumFile: blobHash + "0") == nil)
check("not hex rejected", UpdateRules.expectedSHA256(fromChecksumFile: String(repeating: "g", count: 64)) == nil)
check("empty rejected", UpdateRules.expectedSHA256(fromChecksumFile: "  \n") == nil)
check("a different file does not match", UpdateRules.sha256(of: tinyExe) != blobHash)

print("6. the token file")
let tokDir = dir(sandbox.appendingPathComponent("token dir", isDirectory: true))
let tok = tokDir.appendingPathComponent("github-token")
write("  \(fakeToken)\n", to: tok, mode: 0o600)
check("0600: read and trimmed", UpdateRules.readToken(at: tok) == .success(fakeToken))
chmod(tok.path, 0o400)
check("0400: read", UpdateRules.readToken(at: tok) == .success(fakeToken))
chmod(tok.path, 0o644)
check("0644: refused", UpdateRules.readToken(at: tok) == .failure(.tooOpen("644")))
chmod(tok.path, 0o640)
check("0640: refused", UpdateRules.readToken(at: tok) == .failure(.tooOpen("640")))
chmod(tok.path, 0o600)
check("owned by someone else: refused", UpdateRules.readToken(at: tok, uid: getuid() + 1) == .failure(.wrongOwner))
check("missing: refused", UpdateRules.readToken(at: tokDir.appendingPathComponent("nope")) == .failure(.missing))
let link = tokDir.appendingPathComponent("link")
try? fm.createSymbolicLink(at: link, withDestinationURL: tok)
check("a symlink: refused", UpdateRules.readToken(at: link) == .failure(.notAFile))
check("a folder: refused", UpdateRules.readToken(at: tokDir) == .failure(.notAFile))
write("", to: tokDir.appendingPathComponent("empty"), mode: 0o600)
check("empty: refused", UpdateRules.readToken(at: tokDir.appendingPathComponent("empty")) == .failure(.malformed))
write("two words\n", to: tokDir.appendingPathComponent("spaced"), mode: 0o600)
check("a space inside: refused", UpdateRules.readToken(at: tokDir.appendingPathComponent("spaced")) == .failure(.malformed))
check("the problem never quotes the token", !"\(UpdateRules.TokenProblem.tooOpen("644"))".contains(fakeToken))

print("7. the code signature")
let haveIdentity = exists(URL(fileURLWithPath: signKeychain)) && signPassword != nil
check("Ahmad's signing keychain is on this Mac", haveIdentity, haveIdentity ? "" : "(needed to sign the dummy app)")
let sig = dir(sandbox.appendingPathComponent("signatures", isDirectory: true))
let ahmadApp = makeApp(in: dir(sig.appendingPathComponent("ahmad")), version: "0.2", signing: .ahmad)
check("signed with Ahmad's identity (as build.sh signs): passes", UpdateRules.verifyApp(ahmadApp, version: "0.2") == nil,
      UpdateRules.verifyApp(ahmadApp, version: "0.2") ?? "")
let cliReq = sh("/usr/bin/codesign", ["--verify", "--deep", "--strict", "-R=" + UpdateRules.requirement, ahmadApp.path])
check("codesign -R agrees (release.sh's own check)", cliReq.status == 0, cliReq.output.trimmingCharacters(in: .whitespacesAndNewlines))
check("the same app as another version: fails", UpdateRules.verifyApp(ahmadApp, version: "0.3") != nil)
let adhocApp = makeApp(in: dir(sig.appendingPathComponent("adhoc")), version: "0.2", signing: .adhoc)
check("ad-hoc signed: fails", UpdateRules.verifyApp(adhocApp, version: "0.2") != nil, UpdateRules.verifyApp(adhocApp, version: "0.2") ?? "")
check("codesign -R agrees for ad-hoc (the fallback build.sh warns about)",
      sh("/usr/bin/codesign", ["--verify", "--deep", "--strict", "-R=" + UpdateRules.requirement, adhocApp.path]).status != 0)
let unsignedApp = makeApp(in: dir(sig.appendingPathComponent("unsigned")), version: "0.2", signing: .none)
check("unsigned: fails", UpdateRules.verifyApp(unsignedApp, version: "0.2") != nil)
let otherID = makeApp(in: dir(sig.appendingPathComponent("other id")), version: "0.2", bundleID: "ca.loulou.other", signing: .ahmad)
check("Ahmad's identity but another bundle id: fails", UpdateRules.verifyApp(otherID, version: "0.2") != nil)
let relabeled = makeApp(in: dir(sig.appendingPathComponent("relabeled")), version: "0.1", signing: .ahmad)
setVersion(relabeled, "0.3")
check("an old signed build relabeled as v0.3: fails (Info.plist is sealed)", UpdateRules.verifyApp(relabeled, version: "0.3") != nil,
      UpdateRules.verifyApp(relabeled, version: "0.3") ?? "")

print("8. unpacking and the whole stage pipeline")
let rel = dir(sandbox.appendingPathComponent("releases out", isDirectory: true))
let goodParent = dir(sandbox.appendingPathComponent("good 0.2", isDirectory: true))
makeApp(in: goodParent, version: "0.2", signing: .ahmad)
let good = makeRelease("LoulouBar-v0.2.tar.gz", from: goodParent, into: rel)
// the first tar header
func header(name: String, magic: String = "ustar") -> Data {
    var b = [UInt8](repeating: 0, count: 512)
    for (i, c) in name.utf8.prefix(100).enumerated() { b[i] = c }
    for (i, c) in magic.utf8.enumerated() { b[257 + i] = c }
    return Data(b)
}
check("first header LoulouBar.app/: a tar of the app", UpdateRules.isAppTar(firstBlock: header(name: "LoulouBar.app/")))
check("first header PaxHeader/LoulouBar.app (xattrs): a tar of the app", UpdateRules.isAppTar(firstBlock: header(name: "PaxHeader/LoulouBar.app")))
check("first entry named like bzip2's magic (tar would unpack a second layer): refused", !UpdateRules.isAppTar(firstBlock: header(name: "BZh91AY&SY")))
check("no ustar magic: refused", !UpdateRules.isAppTar(firstBlock: header(name: "LoulouBar.app/", magic: "xxxxx")))
check("shorter than a header: refused", !UpdateRules.isAppTar(firstBlock: Data(header(name: "LoulouBar.app/").prefix(300))))
do {
    let out = sandbox.appendingPathComponent("gunzip out.tar")
    check("gunzip of a real release: fine, and it is a tar of the app", UpdateRules.gunzip(good.tar, to: out, limit: 50 << 20) == nil
          && UpdateRules.isAppTar(firstBlock: (try? Data(contentsOf: out)) ?? Data()))
    check("gunzip under a cap smaller than the tar: refused", UpdateRules.gunzip(good.tar, to: out, limit: 1000)?.refused == true)
    let removeMe = dir(sandbox.appendingPathComponent("remove me/inner/deeper", isDirectory: true))
    write("x", to: removeMe.appendingPathComponent("f"))
    chmod(removeMe.path, 0o000)
    chmod(removeMe.deletingLastPathComponent().path, 0o000)
    let top = sandbox.appendingPathComponent("remove me")
    check("FileManager cannot delete a folder holding a mode-000 one (why removeTree exists)", (try? fm.removeItem(at: top)) == nil && exists(top))
    check("removeTree deletes it anyway", UpdateRules.removeTree(top) && !exists(top))
    check("removeTree of nothing: fine", UpdateRules.removeTree(top))
}
let S = sandboxPaths("stage test")
let sd = memoryDefaults()
let stager = makeUpdater("0.1", S, sd)
let staged = stager.stage(tarball: good.tar, checksum: good.sum, version: "0.2", asset: 13)
check("a good release is staged", staged == nil && UpdateRules.bundleVersion(S.stagedApp) == "0.2" && stager.stagedOnQueue == "0.2", staged?.why ?? "")
check("the staged copy still verifies", UpdateRules.verifyApp(S.stagedApp, version: "0.2") == nil)
let stagedRecord = (try? Data(contentsOf: S.stagedRecord)).flatMap { try? JSONDecoder().decode(StagedRelease.self, from: $0) }
check("release.json says which upload it came from", stagedRecord == StagedRelease(version: "0.2", asset: 13, sha256: UpdateRules.sha256(of: good.tar)!))
check("stage() confirms it for main (it came from the latest release)", spin(until: { stager.staged == "0.2" }))
let kept = S.releasesDir.appendingPathComponent("LoulouBar-v0.2.tar.gz")
check("a copy kept for rollback.sh", exists(kept) && UpdateRules.sha256(of: kept) == UpdateRules.sha256(of: good.tar))
check("no work folder left behind", workLeft(S).isEmpty, "\(workLeft(S))")
check("logged: downloaded and verified", logs.contains("update: v0.2 downloaded and verified"))
// failures (each must leave nothing new staged, and no work folder behind)
func stageFails(_ name: String, _ tar: URL, _ sum: URL, version: String = "0.3", expect: String, refused: Bool = true,
                cap: Int? = nil, then: ((UpdaterPaths, Updater) -> Void)? = nil) {
    let P = sandboxPaths("stage fail \(name)")
    let u = makeUpdater("0.1", P)
    if let cap { u.maxUnpacked = cap }
    let f = u.stage(tarball: tar, checksum: sum, version: version)
    check("\(name): \(refused ? "refused" : "not staged")", f != nil && f!.why.contains(expect) && f!.refused == refused
          && !exists(P.stagedApp) && u.stagedOnQueue == nil, f.map { "\($0.why) (refused: \($0.refused))" } ?? "staged!")
    check("\(name): no work folder left behind", workLeft(P).isEmpty, "\(workLeft(P))")
    then?(P, u)
}
let wrongSum = rel.appendingPathComponent("wrong.sha256")
write("\(blobHash)  LoulouBar-v0.2.tar.gz\n", to: wrongSum)
stageFails("checksum mismatch", good.tar, wrongSum, version: "0.2", expect: "SHA-256")
let badSum = rel.appendingPathComponent("bad.sha256")
write("not a checksum\n", to: badSum)
stageFails("malformed .sha256", good.tar, badSum, version: "0.2", expect: ".sha256")
let extraParent = dir(sandbox.appendingPathComponent("extra entry", isDirectory: true))
makeApp(in: extraParent, version: "0.3", signing: .ahmad)
write("hello", to: extraParent.appendingPathComponent("extra.txt"))
let extra = makeRelease("LoulouBar-v0.3.tar.gz", from: extraParent, items: ["LoulouBar.app", "extra.txt"], into: dir(rel.appendingPathComponent("extra")))
stageFails("an extra top-level entry", extra.tar, extra.sum, expect: "top-level")
let linkParent = dir(sandbox.appendingPathComponent("symlinked", isDirectory: true))
let realElsewhere = dir(sandbox.appendingPathComponent("elsewhere", isDirectory: true))
makeApp(in: realElsewhere, version: "0.3", signing: .ahmad)
try? fm.createSymbolicLink(atPath: linkParent.appendingPathComponent("LoulouBar.app").path, withDestinationPath: realElsewhere.appendingPathComponent("LoulouBar.app").path)
let linked = makeRelease("LoulouBar-v0.3.tar.gz", from: linkParent, into: dir(rel.appendingPathComponent("symlink")))
stageFails("LoulouBar.app as a symlink", linked.tar, linked.sum, expect: "real folder")
let adhocParent = dir(sandbox.appendingPathComponent("adhoc release", isDirectory: true))
makeApp(in: adhocParent, version: "0.3", signing: .adhoc)
let adhocRel = makeRelease("LoulouBar-v0.3.tar.gz", from: adhocParent, into: dir(rel.appendingPathComponent("adhoc")))
stageFails("an ad-hoc signed release", adhocRel.tar, adhocRel.sum, expect: "signature")
stageFails("a release whose app is another version", good.tar, good.sum, version: "0.3", expect: "Info.plist")
// a decompression bomb, three ways: another compressor under the .tar.gz name, a gzip that unpacks past the cap, and a
// second compressed layer inside the gzip
let bombDir = dir(rel.appendingPathComponent("bombs"))
let bz = bombDir.appendingPathComponent("harness-bzip2-as.tar.gz")
_ = sh("/bin/bash", ["-c", "/usr/bin/tar -cf - -C \(q(goodParent.path)) LoulouBar.app | /usr/bin/bzip2 -9 > \(q(bz.path))"])
check("(bzip2 under a .tar.gz name: tar -xzf would take it)", sh("/usr/bin/tar", ["-tzf", bz.path]).status == 0)
stageFails("bzip2 named .tar.gz", bz, writeSum(for: bz, name: "LoulouBar-v0.2.tar.gz"), version: "0.2", expect: "not gzip")
let fatParent = dir(sandbox.appendingPathComponent("fat 0.3", isDirectory: true))
makeApp(in: fatParent, version: "0.3", signing: .none, extraFile: ("zeros", 3 << 20))
let fat = makeRelease("LoulouBar-v0.3.tar.gz", from: fatParent, into: dir(rel.appendingPathComponent("fat")))
check("(the fat release is tiny compressed: \(size(fat.tar)) bytes for 3 MB)", size(fat.tar) < 100_000)
stageFails("unpacks past the cap (1 MB here, 200 MB for real)", fat.tar, fat.sum, expect: "unpacks to over", cap: 1 << 20)
let layered = bombDir.appendingPathComponent("harness-layered.tar.gz")
_ = sh("/bin/bash", ["-c", "/usr/bin/tar -cf - -C \(q(goodParent.path)) LoulouBar.app | /usr/bin/bzip2 | /usr/bin/gzip -c > \(q(layered.path))"])
stageFails("gzip around another compressed layer", layered, writeSum(for: layered, name: "LoulouBar-v0.2.tar.gz"), version: "0.2", expect: "not a tar of LoulouBar.app")
// a tar holding a mode-000 folder: refused, removed, and the next genuine release is not blocked by it
let lockedParent = dir(sandbox.appendingPathComponent("locked", isDirectory: true))
makeApp(in: lockedParent, version: "0.3", signing: .ahmad)
let z = dir(lockedParent.appendingPathComponent("z", isDirectory: true))
chmod(z.path, 0o000)
let locked = makeRelease("LoulouBar-v0.3.tar.gz", from: lockedParent, items: ["LoulouBar.app", "z"], into: dir(rel.appendingPathComponent("locked")), tolerateTarErrors: true)
chmod(z.path, 0o755)
check("(the locked tar holds z/ with mode 000)", sh("/usr/bin/tar", ["-tvzf", locked.tar.path]).output.contains("d---------"))
stageFails("a tar with a mode-000 folder", locked.tar, locked.sum, expect: "top-level") { P, u in
    let newerParent = dir(sandbox.appendingPathComponent("good 0.3 after locked", isDirectory: true))
    makeApp(in: newerParent, version: "0.3", signing: .ahmad)
    let next = makeRelease("LoulouBar-v0.3.tar.gz", from: newerParent, into: dir(rel.appendingPathComponent("after locked")))
    let f = u.stage(tarball: next.tar, checksum: next.sum, version: "0.3")
    check("... and a genuine release after it still stages", f == nil && UpdateRules.bundleVersion(P.stagedApp) == "0.3", f?.why ?? "")
}
// a newer one replaces the staged one
let newerParent = dir(sandbox.appendingPathComponent("good 0.3", isDirectory: true))
makeApp(in: newerParent, version: "0.3", signing: .ahmad)
let newer = makeRelease("LoulouBar-v0.3.tar.gz", from: newerParent, into: dir(rel.appendingPathComponent("newer")))
check("a newer release replaces the staged one", stager.stage(tarball: newer.tar, checksum: newer.sum, version: "0.3", asset: 31) == nil
      && UpdateRules.bundleVersion(S.stagedApp) == "0.3" && stager.stagedOnQueue == "0.3")

print("9. a whole check, the network injected")
let C = sandboxPaths("check test")
let cd = memoryDefaults()
let checker = makeUpdater("0.1", C, cd)
let checkLogs = Lines()
checker.log = { checkLogs.add($0); logs.add($0) }
var requests: [(URLRequest, Int, URL?, TimeInterval)] = []
/// What each asset id serves.
var served: [Int: URL] = [13: good.tar, 14: good.sum]
func assetsJSON(_ v: String, tar: Int, sum: Int, tarSize: Int? = nil) -> Data {
    releaseJSON(tag: "v\(v)", assets: decoys + [(tar, "LoulouBar-v\(v).tar.gz", tarSize ?? size(served[tar]!), "uploaded"),
                                                (sum, "LoulouBar-v\(v).tar.gz.sha256", size(served[sum]!), "uploaded")])
}
var latestBody = assetsJSON("0.2", tar: 13, sum: 14)
var latestStatus = 200
checker.fetch = { req, limit, file, timeout in
    requests.append((req, limit, file, timeout))
    let base = "/repos/madmalli05/loulou-bar/releases/"
    let path = req.url?.path ?? ""
    if path == base + "latest" { return FetchResult(status: latestStatus, data: latestStatus == 200 ? latestBody : Data()) }
    if path.hasPrefix(base + "assets/"), let id = Int(path.dropFirst((base + "assets/").count)), let src = served[id], let file {
        try? fm.removeItem(at: file); try? fm.copyItem(at: src, to: file); return FetchResult(status: 200)
    }
    return FetchResult(status: 404, error: "HTTP 404")
}
checker.checkNow()
check("no token: nothing asked", requests.isEmpty && checkLogs.contains(where: { $0.contains("no token installed") }))
checker.checkNow()
check("no token: said once", checkLogs.count({ $0.contains("no token installed") }) == 1)
write("\(fakeToken)\n", to: C.tokenFile, mode: 0o644)
checker.checkNow()
check("a token readable by others: nothing asked", requests.isEmpty && checkLogs.contains(where: { $0.contains("mode 644") }))
chmod(C.tokenFile.path, 0o600)
cd.set(true, forKey: Updater.Key.paused)
checker.checkNow()
check("paused: nothing asked", requests.isEmpty && checkLogs.contains(where: { $0.contains("paused") }))
cd.removeObject(forKey: Updater.Key.paused)
// work folders an earlier check left (one with a mode-000 folder inside) are swept before a check
let staleWork = dir(C.stateDir.appendingPathComponent("extract-STALE/x/z", isDirectory: true))
chmod(staleWork.path, 0o000)
_ = dir(C.stateDir.appendingPathComponent("download", isDirectory: true))
checker.checkNow()
check("a new release: downloaded, verified and staged", checker.stagedOnQueue == "0.2" && UpdateRules.bundleVersion(C.stagedApp) == "0.2",
      checkLogs.last ?? "")
check("work folders left by an earlier check (even mode 000) are swept", workLeft(C).isEmpty, "\(workLeft(C))")
check("three requests: latest, the .sha256, the tarball", requests.map { $0.0.url?.path ?? "" } == [
    "/repos/madmalli05/loulou-bar/releases/latest", "/repos/madmalli05/loulou-bar/releases/assets/14", "/repos/madmalli05/loulou-bar/releases/assets/13"])
check("every request is https to api.github.com", requests.allSatisfy { $0.0.url?.scheme == "https" && $0.0.url?.host == "api.github.com" })
check("the token only in the Authorization header", requests.allSatisfy {
    $0.0.value(forHTTPHeaderField: "Authorization") == "Bearer \(fakeToken)" && !($0.0.url?.absoluteString.contains(fakeToken) ?? true) })
check("GitHub's headers", requests.allSatisfy { $0.0.value(forHTTPHeaderField: "X-GitHub-Api-Version") == "2022-11-28"
    && $0.0.value(forHTTPHeaderField: "User-Agent") == "LoulouBar" && $0.0.cachePolicy == .reloadIgnoringLocalAndRemoteCacheData })
check("Accept: the API's JSON, then octet-stream for the assets",
      requests.first?.0.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json"
      && requests.dropFirst().allSatisfy { $0.0.value(forHTTPHeaderField: "Accept") == "application/octet-stream" })
check("downloads land in the updater's own folder, never /tmp", requests.dropFirst().allSatisfy {
    $0.2?.path.hasPrefix(C.stateDir.path) == true && !($0.2?.path.hasPrefix("/tmp") ?? true) })
check("limits: 50 MB for the tarball, 4 KB for the .sha256", requests.count == 3 && requests[2].1 == 50 * 1024 * 1024 && requests[1].1 == 4096)
check("no download folder left behind", workLeft(C).isEmpty)
check("main may install it (confirmed by this check)", spin(until: { checker.staged == "0.2" }))
requests.removeAll()
checker.checkNow()
check("checked again: already downloaded, only the release asked", requests.count == 1 && checker.stagedOnQueue == "0.2")
// Ahmad re-uploads v0.2 (a fix under the same version): the old download goes, the new upload comes
served[23] = good.tar; served[24] = good.sum
latestBody = assetsJSON("0.2", tar: 23, sum: 24)
requests.removeAll()
checker.checkNow()
check("same version, a new upload: the staged copy dropped and the new upload downloaded", requests.count == 3
      && checkLogs.contains("update: dropped the staged v0.2 (it is no longer the latest release)") && checker.stagedOnQueue == "0.2"
      && (try? Data(contentsOf: C.stagedRecord)).flatMap { try? JSONDecoder().decode(StagedRelease.self, from: $0) }?.asset == 23)
// Ahmad pulls v0.2 (the latest is back to an older one): never installed from the old download
latestBody = releaseJSON(tag: "v0.1", assets: [])
checker.checkNow()
check("the release pulled (latest is older again): the staged copy dropped", checker.stagedOnQueue == nil && !exists(C.stagedDir)
      && spin(until: { checker.staged == nil }))
latestBody = assetsJSON("0.2", tar: 23, sum: 24)
checker.checkNow()
check("(staged again)", checker.stagedOnQueue == "0.2")
latestStatus = 404
checker.checkNow()
check("no release published any more (404): the staged copy dropped", checker.stagedOnQueue == nil && !exists(C.stagedDir))
check("404 said plainly", checkLogs.contains("update: no release published yet (or the token cannot see the repo)"))
latestStatus = 200
checker.checkNow()
check("(staged again)", checker.stagedOnQueue == "0.2")
latestStatus = 503
checker.checkNow()
check("a server error says nothing about the release: the staged copy stays", checker.stagedOnQueue == "0.2" && spin(until: { checker.staged == "0.2" }))
latestStatus = 200
// a version rolled back once
served[41] = good.tar; served[42] = good.sum
latestBody = assetsJSON("0.4", tar: 41, sum: 42)
cd.set(["0.4"], forKey: Updater.Key.badVersions)
requests.removeAll()
checker.checkNow()
check("a version rolled back once is never downloaded again", requests.count == 1 && checkLogs.last?.contains("rolled back once") == true)
check("... and what was staged (not the latest any more) dropped", checker.stagedOnQueue == nil)
cd.removeObject(forKey: Updater.Key.badVersions)
// an upload that fails verification is remembered: not downloaded and unpacked again every 3 h
served[31] = adhocRel.tar; served[32] = adhocRel.sum
latestBody = assetsJSON("0.3", tar: 31, sum: 32)
requests.removeAll()
checker.checkNow()
check("an ad-hoc signed upload: refused, and remembered (update.rejected)", requests.count == 3 && checker.stagedOnQueue == nil
      && cd.object(forKey: Updater.Key.rejected) as? String == "0.3:31", checkLogs.last ?? "")
requests.removeAll()
checker.checkNow()
checker.checkNow()
check("... the same upload is not downloaded again", requests.count == 2 && requests.allSatisfy { $0.0.url?.path.hasSuffix("/latest") == true })
check("... and said once", checkLogs.count({ $0.contains("failed verification once") }) == 1)
served[33] = newer.tar; served[34] = newer.sum
latestBody = assetsJSON("0.3", tar: 33, sum: 34)
requests.removeAll()
checker.checkNow()
check("a new upload of that version is tried, and stages", requests.count == 3 && checker.stagedOnQueue == "0.3")
// a cut connection is not a verdict on the release
let tCut = sandboxPaths("check cut")
let cutDefaults = memoryDefaults()
let cutter = makeUpdater("0.1", tCut, cutDefaults)
write("\(fakeToken)\n", to: tCut.tokenFile, mode: 0o600)
var cutRequests = 0
cutter.fetch = { req, _, file, _ in
    cutRequests += 1
    if req.url?.path.hasSuffix("/latest") == true { return FetchResult(status: 200, data: assetsJSON("0.2", tar: 13, sum: 14, tarSize: size(good.tar) + 1)) }
    let src = req.url?.path.hasSuffix("/13") == true ? good.tar : good.sum
    try? fm.copyItem(at: src, to: file!); return FetchResult(status: 200)
}
cutter.checkNow()
cutter.checkNow()
check("an incomplete download is not staged and not remembered: tried again next check", cutRequests == 6
      && cutDefaults.object(forKey: Updater.Key.rejected) == nil && cutter.stagedOnQueue == nil && workLeft(tCut).isEmpty)
check("the log never holds the token or a URL", logs.all.allSatisfy { !$0.contains(fakeToken) && !$0.contains("http") && !$0.contains("github.com") })

print("10. installing (stage -> atomic swap -> previous kept)")
let watchdogJob = "gui/501/ca.loulou.touchbar.update-watchdog"
let offLine = "update: the update safety net is off (Login Items?), updates are paused"
/// A sandbox ready to install v0.2 over the running v0.1, v0.2 staged and confirmed. `registered`: the watchdog's job
/// is in place and loaded, as her login agent's launch leaves it.
func installSetup(_ name: String, installed: String = "0.1", olderBackup: Bool = false, registered: Bool = true) -> (UpdaterPaths, Updater, FakeLaunchd) {
    let P = sandboxPaths(name)
    makeApp(in: P.appsDir, version: installed, signing: .ahmad)
    stageByHand(P, "0.2", asset: 13)
    if olderBackup { makeApp(in: dir(P.previousApp.deletingLastPathComponent()), version: "0.0", signing: .none) }
    if registered { registerJob(P) }
    let launchd = FakeLaunchd(P, loaded: registered)
    let u = makeUpdater("0.1", P, launchd: launchd)
    u.uid = 501
    u.adoptStaged(StagedRelease(version: "0.2", asset: 13, sha256: ""))
    return (P, u, launchd)
}
func installRecord(_ P: UpdaterPaths) -> InstallRecord? {
    (try? Data(contentsOf: P.stateFile)).flatMap { try? JSONDecoder().decode(InstallRecord.self, from: $0) }
}
func perms(_ u: URL) -> Int? { (try? fm.attributesOfItem(atPath: u.path))?[.posixPermissions] as? Int }
let uuidRE = "^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$"
do {
    let (P, u, launchd) = installSetup("install ok", olderBackup: true)
    let plistBefore = fileState(P.watchdogPlist)
    write("", to: P.healthyMarker("0.2"))           // left by an earlier run that never cleaned up
    let ok = u.install("0.2")
    check("installed", ok == .installed)
    check("a stale healthy-0.2 is cleared first (the watchdog must wait for THIS launch)", !exists(P.healthyMarker("0.2")))
    check("/Applications/LoulouBar.app is v0.2 and still verifies", UpdateRules.bundleVersion(P.installedApp) == "0.2"
          && UpdateRules.verifyApp(P.installedApp, version: "0.2") == nil)
    check("the old v0.1 kept as previous, the older backup (v0.0) gone only now", UpdateRules.bundleVersion(P.previousApp) == "0.1"
          && !exists(P.olderApp) && !exists(P.olderApp.deletingLastPathComponent()))
    check("nothing left at the incoming path or in staged", !exists(P.incomingApp) && !exists(P.stagedDir))
    let rec = installRecord(P)
    check("state.json: installing 0.2 over 0.1, with this install's own id", rec?.installing == "0.2" && rec?.previous == "0.1"
          && rec?.id?.range(of: uuidRE, options: .regularExpression) != nil, "\(String(describing: rec))")
    let raw = (try? String(contentsOf: P.stateFile, encoding: .utf8)) ?? ""
    check("state.json is one line with its keys sorted (what the watchdog's bash reads)",
          raw == #"{"id":"\#(rec?.id ?? "")","installing":"0.2","previous":"0.1"}"#, raw)
    check("watchdog.sh written (0700): this version's script, bash -n clean", perms(P.watchdogScript) == 0o700
          && (try? String(contentsOf: P.watchdogScript, encoding: .utf8)) == UpdateRules.watchdogScript(P)
          && sh("/bin/bash", ["-n", P.watchdogScript.path]).status == 0)
    check("launchctl: the job looked at, then (re)started with kickstart -k: no bootstrap, no bootout (it is permanent)",
          launchd.calls == [["print", watchdogJob], ["kickstart", "-k", watchdogJob]], "\(launchd.calls)")
    check("the job's plist is never rewritten by an install (same bytes, inode and date)", fileState(P.watchdogPlist) == plistBefore)
    check("the watchdog's start marker is not left behind", !exists(P.watchdogUpMarker("0.2")))
    // the next update, installed by v0.2 within v0.2's own 24 h
    stageByHand(P, "0.3", asset: 31)
    let launchd2 = FakeLaunchd(P, loaded: true)
    let u2 = makeUpdater("0.2", P, launchd: launchd2)
    u2.uid = 501
    u2.adoptStaged(StagedRelease(version: "0.3", asset: 31, sha256: ""))
    check("the next install (v0.3, by v0.2 during its watch): installed", u2.install("0.3") == .installed
          && UpdateRules.bundleVersion(P.installedApp) == "0.3" && UpdateRules.bundleVersion(P.previousApp) == "0.2")
    let rec2 = installRecord(P)
    check("... state.json simply replaced: v0.3 over v0.2, a new id", rec2?.installing == "0.3" && rec2?.previous == "0.2"
          && rec2?.id != nil && rec2?.id != rec?.id)
    check("... kickstart -k restarts the watchdog for the newer version", launchd2.calls == [["print", watchdogJob], ["kickstart", "-k", watchdogJob]],
          "\(launchd2.calls)")
    check("... and the plist is still the very same file, byte for byte (no new Background Items notice)", fileState(P.watchdogPlist) == plistBefore)
}
do {
    // v0.1 is itself inside its 24 h watch (state.json names it) when its install of v0.2 stops short
    let (P, u, launchd) = installSetup("install stops short mid-watch", olderBackup: true)
    let earlier = try! InstallRecord(installing: "0.1", previous: "0.0", id: UUID().uuidString).encoded()
    try! earlier.write(to: P.stateFile)
    u.swapItems = { _, _ in false }
    check("an install that stops short during the running version's own watch: failed", u.install("0.2") == .failed)
    check("... that watch's state.json put back as it was, and the watchdog restarted for it",
          (try? Data(contentsOf: P.stateFile)) == earlier && launchd.count("kickstart") == 2, "\(launchd.calls)")
}
do {
    let (P, u, launchd) = installSetup("install watchdog never starts", olderBackup: true)
    launchd.starts = false
    u.watchdogStartWait = 0.3
    let before = inode(P.installedApp), plistBefore = fileState(P.watchdogPlist)
    check("launchd took the kickstart but never ran it (switched off in Login Items): aborts, no swap without a watchdog",
          u.install("0.2") == .failed && inode(P.installedApp) == before && UpdateRules.bundleVersion(P.installedApp) == "0.1"
          && UpdateRules.bundleVersion(P.stagedApp) == "0.2" && UpdateRules.bundleVersion(P.previousApp) == "0.0")
    check("... state.json removed; the job and its plist stay exactly as they were (never booted out or deleted)",
          !exists(P.stateFile) && fileState(P.watchdogPlist) == plistBefore && launchd.loaded && launchd.count("bootout") == 0)
}
do {
    let (P, u, launchd) = installSetup("install swap fails", olderBackup: true)
    let before = inode(P.installedApp)
    u.swapItems = { _, _ in false }
    check("a failed swap aborts", u.install("0.2") == .failed)
    check("the original app untouched", inode(P.installedApp) == before && UpdateRules.bundleVersion(P.installedApp) == "0.1")
    check("the new version back in staged, nothing at the incoming path", UpdateRules.bundleVersion(P.stagedApp) == "0.2" && !exists(P.incomingApp))
    check("the older backup back where it was", UpdateRules.bundleVersion(P.previousApp) == "0.0" && !exists(P.olderApp))
    check("no state.json; the job still loaded and its plist in place", !exists(P.stateFile) && launchd.loaded && exists(P.watchdogPlist)
          && launchd.count("bootout") == 0)
}
do {
    let (P, u, launchd) = installSetup("install kickstart fails")
    launchd.kickstartWorks = false
    let before = inode(P.installedApp)
    check("launchctl kickstart failing (twice) aborts", u.install("0.2") == .failed && launchd.count("kickstart") == 2)
    check("the original untouched, the update still staged, no state.json", inode(P.installedApp) == before
          && UpdateRules.bundleVersion(P.installedApp) == "0.1" && UpdateRules.bundleVersion(P.stagedApp) == "0.2" && !exists(P.stateFile))
}
do {
    let (P, u, launchd) = installSetup("install safety net off", registered: false)
    launchd.bootstrapWorks = false
    let before = inode(P.installedApp)
    let said = logs.count { $0 == offLine }
    check("the watchdog's job cannot be loaded: not installed, and not a failed attempt", u.install("0.2") == .safetyNetOff)
    check("... nothing touched: the app, the staged copy, no state.json, nothing started", inode(P.installedApp) == before
          && UpdateRules.bundleVersion(P.stagedApp) == "0.2" && !exists(P.stateFile) && launchd.count("kickstart") == 0)
    check("... said in one clear line", logs.count { $0 == offLine } == said + 1)
}
do {
    let (P, u, _) = installSetup("install tampered")
    var info = UpdateRules.bundleInfo(P.stagedApp)!     // changed after it was verified: the seal breaks
    info["CFBundleName"] = "Someone Else"
    try! PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        .write(to: P.stagedApp.appendingPathComponent("Contents/Info.plist"))
    let before = inode(P.installedApp)
    check("a staged copy changed since it was verified: aborts (checked again right before)", u.install("0.2") == .failed)
    check("the original untouched, the bad copy dropped", inode(P.installedApp) == before && !exists(P.stagedApp) && !exists(P.stateFile))
}
do {
    let (P, u, _) = installSetup("install not running", installed: "0.0")
    check("the app in Applications is not the one running: aborts", u.install("0.2") == .failed && UpdateRules.bundleVersion(P.installedApp) == "0.0"
          && !exists(P.stateFile))
}
do {
    // the main thread decided to install v0.2; a check that was already downloading staged v0.3 first
    let (P, u, launchd) = installSetup("install superseded")
    check("(v0.3 staged meanwhile)", u.stage(tarball: newer.tar, checksum: newer.sum, version: "0.3", asset: 33) == nil)
    let before = inode(P.installedApp)
    check("an install of what is no longer staged: superseded, not a failure", u.install("0.2") == .superseded)
    check("... the newer staged v0.3 kept, nothing touched", UpdateRules.bundleVersion(P.stagedApp) == "0.3" && u.stagedOnQueue == "0.3"
          && inode(P.installedApp) == before && !exists(P.stateFile) && launchd.calls.isEmpty)
}
do {
    let (P, _, _) = installSetup("install bad version")
    let d = memoryDefaults()
    d.set(["0.2"], forKey: Updater.Key.badVersions)
    let u2 = makeUpdater("0.1", P, d, launchd: FakeLaunchd(P, loaded: true))
    u2.adoptStaged(StagedRelease(version: "0.2", asset: 13, sha256: ""))
    check("a version marked bad after it was staged is never installed, and dropped", u2.install("0.2") == .superseded
          && UpdateRules.bundleVersion(P.installedApp) == "0.1" && !exists(P.stagedDir) && u2.stagedOnQueue == nil)
}
do {
    let (P, u, _) = installSetup("install unconfirmed")
    u.adoptStaged(StagedRelease(version: "0.2", asset: 13, sha256: ""), confirmed: false)
    check("a staged copy no check has confirmed in this run is not installed", u.install("0.2") == .superseded
          && UpdateRules.bundleVersion(P.installedApp) == "0.1" && UpdateRules.bundleVersion(P.stagedApp) == "0.2")
}

print("11. the update safety net: one permanent launchd job, the same bytes for every version")
do {
    let P = sandboxPaths("plist")
    let plist = UpdateRules.watchdogPlist(P) ?? Data()
    let golden = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
    \t<key>AssociatedBundleIdentifiers</key>
    \t<array>
    \t\t<string>ca.loulou.touchbar</string>
    \t</array>
    \t<key>KeepAlive</key>
    \t<false/>
    \t<key>Label</key>
    \t<string>ca.loulou.touchbar.update-watchdog</string>
    \t<key>ProgramArguments</key>
    \t<array>
    \t\t<string>/bin/bash</string>
    \t\t<string>-p</string>
    \t\t<string>\(P.watchdogScript.path)</string>
    \t</array>
    \t<key>RunAtLoad</key>
    \t<true/>
    \t<key>StandardErrorPath</key>
    \t<string>\(P.watchdogLog.path)</string>
    \t<key>StandardOutPath</key>
    \t<string>\(P.watchdogLog.path)</string>
    </dict>
    </plist>

    """
    check("the plist is exactly these bytes, keys sorted (the same in every process, whatever Swift's hash seed)",
          plist == Data(golden.utf8), String(decoding: plist, as: UTF8.self))
    check("... and the same every time it is made", UpdateRules.watchdogPlist(P) == plist && UpdateRules.watchdogPlist(P) == UpdateRules.watchdogPlist(P))
    let job = (try? PropertyListSerialization.propertyList(from: plist, format: nil)) as? [String: Any] ?? [:]
    check("no per-install arguments: /bin/bash -p and the script, nothing else (no --harness: the script then takes no settings from the environment)",
          job["ProgramArguments"] as? [String] == ["/bin/bash", "-p", P.watchdogScript.path])
    check("RunAtLoad (a watch resumes after a reboot), not KeepAlive; its log; named for Login Items",
          job["RunAtLoad"] as? Bool == true && job["KeepAlive"] as? Bool == false && job["Label"] as? String == "ca.loulou.touchbar.update-watchdog"
          && job["StandardOutPath"] as? String == P.watchdogLog.path && job["StandardErrorPath"] as? String == P.watchdogLog.path
          && job["AssociatedBundleIdentifiers"] as? [String] == ["ca.loulou.touchbar"])
    registerJob(P)
    check("plutil -lint is happy", sh("/usr/bin/plutil", ["-lint", P.watchdogPlist.path]).status == 0)
    check("the script path has spaces and survives as one argument",
          P.watchdogScript.path.contains(" ") && sh("/usr/bin/plutil", ["-extract", "ProgramArguments.2", "raw", P.watchdogPlist.path])
            .output.trimmingCharacters(in: .newlines) == P.watchdogScript.path)
}
enum PlistNow { case missing, same, other }
func ensureSetup(_ name: String, plist: PlistNow, loaded: Bool) -> (UpdaterPaths, Updater, FakeLaunchd) {
    let P = sandboxPaths(name)
    switch plist {
    case .missing: break
    case .same: registerJob(P)
    case .other: write("<plist/>", to: P.watchdogPlist, mode: 0o644)
    }
    let launchd = FakeLaunchd(P, loaded: loaded)
    let u = makeUpdater("0.1", P, launchd: launchd)
    u.uid = 501
    return (P, u, launchd)
}
func isSetUp(_ s: SafetyNet) -> Bool { if case .setUp = s { return true }; return false }
do {
    let (P, u, launchd) = ensureSetup("ensure missing", plist: .missing, loaded: false)
    let r = u.setUpWatchdogJob()
    check("missing: the plist written (0644), the job bootstrapped, loaded now", isSetUp(r) && (try? Data(contentsOf: P.watchdogPlist)) == UpdateRules.watchdogPlist(P)
          && perms(P.watchdogPlist) == 0o644
          && launchd.calls == [["print", watchdogJob], ["bootstrap", "gui/501", P.watchdogPlist.path], ["print", watchdogJob]], "\(r) \(launchd.calls)")
    check("... with a script to run (none there, nothing watched): exits at once at registration and at each login",
          (try? String(contentsOf: P.watchdogScript, encoding: .utf8)) == UpdateRules.watchdogScript(P) && perms(P.watchdogScript) == 0o700)
}
do {
    let (P, u, launchd) = ensureSetup("ensure identical", plist: .same, loaded: true)
    let before = fileState(P.watchdogPlist)
    check("identical and loaded: nothing written, nothing loaded, one launchctl print", u.setUpWatchdogJob() == .alreadyOn
          && fileState(P.watchdogPlist) == before && launchd.calls == [["print", watchdogJob]], "\(launchd.calls)")
}
do {
    let (P, u, launchd) = ensureSetup("ensure not loaded", plist: .same, loaded: false)
    let before = fileState(P.watchdogPlist)
    let r = u.setUpWatchdogJob()
    check("identical but not loaded: bootstrapped, the plist NOT rewritten", isSetUp(r) && fileState(P.watchdogPlist) == before
          && launchd.calls == [["print", watchdogJob], ["bootstrap", "gui/501", P.watchdogPlist.path], ["print", watchdogJob]], "\(launchd.calls)")
}
do {
    let (P, u, launchd) = ensureSetup("ensure different", plist: .other, loaded: true)
    let r = u.setUpWatchdogJob()
    check("different bytes (loaded): rewritten, then out and in again so launchd runs the new definition", isSetUp(r)
          && (try? Data(contentsOf: P.watchdogPlist)) == UpdateRules.watchdogPlist(P)
          && launchd.calls == [["print", watchdogJob], ["bootout", watchdogJob], ["bootstrap", "gui/501", P.watchdogPlist.path], ["print", watchdogJob]],
          "\(launchd.calls)")
}
do {
    let (P, u, _) = ensureSetup("ensure mode", plist: .same, loaded: true)
    chmod(P.watchdogPlist.path, 0o666)
    let i = inode(P.watchdogPlist), bytes = try? Data(contentsOf: P.watchdogPlist)
    check("identical bytes but writable by others: only chmod 0644 (launchd refuses it), not rewritten", u.setUpWatchdogJob() == .alreadyOn
          && perms(P.watchdogPlist) == 0o644 && inode(P.watchdogPlist) == i && (try? Data(contentsOf: P.watchdogPlist)) == bytes)
}
do {
    let (P, u, _) = ensureSetup("ensure keeps the script", plist: .same, loaded: true)
    write("# the script the last install wrote\n", to: P.watchdogScript, mode: 0o700)
    _ = u.setUpWatchdogJob()
    check("a launch never rewrites the script an install wrote", (try? String(contentsOf: P.watchdogScript, encoding: .utf8)) == "# the script the last install wrote\n")
    try? fm.removeItem(at: P.watchdogScript)
    write("{}", to: P.stateFile)
    _ = u.setUpWatchdogJob()
    check("... nor writes one while a watch is armed (state.json there): only the version about to install writes it", !exists(P.watchdogScript))
}
do {
    let (P, u, launchd) = ensureSetup("ensure cannot load", plist: .missing, loaded: false)
    launchd.bootstrapWorks = false
    let oLogs = Lines()
    u.log = { oLogs.add($0); logs.add($0) }
    check("bootstrap refused (switched off in Login Items): off", u.ensureWatchdogJob() == false && !u.setUpWatchdogJob().isOn)
    u.ensureWatchdogJob()
    check("... said once, in one clear line", oLogs.all == [offLine], "\(oLogs.all)")
    check("... main learns it: no install", spin(until: { !u.safetyNetOn }) && exists(P.watchdogPlist))
    launchd.bootstrapWorks = true
    check("switched back on: on again, said so", u.ensureWatchdogJob() && spin(until: { u.safetyNetOn })
          && oLogs.last?.hasPrefix("update: the update safety net is back on") == true, oLogs.last ?? "")
}
func confirmingFetch(_ v: String, tar: Int) -> (URLRequest, Int, URL?, TimeInterval) -> FetchResult {
    { req, _, _, _ in
        req.url?.path.hasSuffix("/latest") == true
            ? FetchResult(status: 200, data: releaseJSON(tag: "v\(v)", assets: [(tar, "LoulouBar-v\(v).tar.gz", 1000, "uploaded"),
                                                                                (tar + 1, "LoulouBar-v\(v).tar.gz.sha256", 89, "uploaded")]))
            : FetchResult(status: 404, error: "HTTP 404")
    }
}
do {
    // her login agent launches with the job switched off: checks still stage, nothing is installed, her app untouched
    let T = sandboxPaths("safety net off at launch")
    makeApp(in: T.appsDir, version: "0.1", signing: .ahmad)
    stageByHand(T, "0.2", asset: 13)
    write("\(fakeToken)\n", to: T.tokenFile, mode: 0o600)
    let td = memoryDefaults()
    let launchd = FakeLaunchd(T, loaded: false)
    launchd.bootstrapWorks = false
    var now: CFTimeInterval = 50
    let u = makeUpdater("0.1", T, td, launchd: launchd)
    u.clock = { now }
    u.uid = 501
    u.fetch = confirmingFetch("0.2", tar: 13)
    let oLogs = Lines()
    u.log = { oLogs.add($0); logs.add($0) }
    var restarted = false
    u.onRestart = { restarted = true }
    var answer: Bool?
    u.start(checks: true) { answer = $0 }
    check("launch with the job off: one clear line, and the launch itself as usual", spin(until: { oLogs.contains(offLine) }) && !u.safetyNetOn
          && spin(until: { answer == false }))
    u.checkNow()
    check("checks still stage (the staged copy confirmed)", spin(until: { u.staged == "0.2" }))
    for _ in 0..<3 {
        now += 6
        u.tick { QuietInputs(secondsSinceBarTouch: 700, hidIdle: 400) }
        u.drain()
    }
    _ = spin(until: { restarted }, timeout: 0.3)
    check("quiet moments install nothing, start nothing, and count no failed attempt", !restarted && launchd.count("kickstart") == 0
          && UpdateRules.bundleVersion(T.installedApp) == "0.1" && td.object(forKey: Updater.Key.installFailures) == nil && !exists(T.stateFile))
    check("... said once, not at every tick or check", oLogs.count { $0 == offLine } == 1)
    launchd.bootstrapWorks = true                       // she switches it back on
    u.checkNow()
    check("switched back on: the next check notices and says so", spin(until: { u.safetyNetOn })
          && oLogs.contains { $0.hasPrefix("update: the update safety net is back on") })
    now += 6
    u.tick { QuietInputs(secondsSinceBarTouch: 700, hidIdle: 400) }
    check("... and the next quiet moment installs", spin(until: { restarted }) && UpdateRules.bundleVersion(T.installedApp) == "0.2")
}

print("12. the watchdog, run for real in the sandbox (shim launchctl/defaults/codesign/pkill/pgrep)")
let shims = dir(sandbox.appendingPathComponent("shim tools", isDirectory: true))
let callLog = shims.appendingPathComponent("calls.log")
/// A tool that logs its arguments and exits 0, or SHIM_CODE_<name> (default 1) when its arguments contain
/// SHIM_FAIL_<name> ("*": always). SHIM_HOOK_<name>, a bash script, runs first when its arguments contain
/// SHIM_HOOK_MATCH_<name>: something else happening on the Mac at that very moment.
func shim(_ name: String, extra: String = "") -> String {
    let u = shims.appendingPathComponent(name)
    write("""
    #!/bin/bash
    echo "\(name) $*" >> \(q(callLog.path))
    hook="${SHIM_HOOK_\(name):-}"
    if [ -n "$hook" ] && [[ "$*" == *"${SHIM_HOOK_MATCH_\(name):-}"* ]]; then /bin/bash "$hook"; fi
    \(extra)
    fail="${SHIM_FAIL_\(name):-}"
    if [ -n "$fail" ] && { [ "$fail" = "*" ] || [[ "$*" == *"$fail"* ]]; }; then exit "${SHIM_CODE_\(name):-1}"; fi
    exit 0

    """, to: u, mode: 0o755)
    return u.path
}
/// launchctl print of the login agent, when SHIM_AGENT names a file of states (one per print, the last one again when
/// they run out): "<exit status>|<runs or ->|<the exit line or ->". Laid out like the real thing on this Mac (macOS 27:
/// tab-indented, nested blocks, `runs = N`, then `last exit code = ...` / `last terminating signal = ...` /
/// `last exit reason = ...`), 113 and launchd's words for a job that is not loaded.
let agentPrintShim = #"""
if [ "$1" = print ] && [ "${2:-}" = "gui/$UID/ca.loulou.touchbar" ] && [ -n "${SHIM_AGENT:-}" ]; then
  n=1
  if [ -f "$SHIM_AGENT.n" ]; then n=$(( $(cat "$SHIM_AGENT.n") + 1 )); fi
  echo "$n" > "$SHIM_AGENT.n"
  total=$(grep -c '' "$SHIM_AGENT")
  if [ "$n" -gt "$total" ]; then n=$total; fi
  line="$(sed -n "${n}p" "$SHIM_AGENT")"
  IFS='|' read -r status runs last <<< "$line"
  if [ "$status" != 0 ]; then
    if [ "$status" = 113 ]; then printf 'Bad request.\nCould not find service "ca.loulou.touchbar" in domain for user gui: %s\n' "$UID" >&2; fi
    exit "$status"
  fi
  T=$'\t'
  echo "gui/$UID/ca.loulou.touchbar = {"
  echo "${T}active count = 1"
  echo "${T}path = /Users/someone/Library/LaunchAgents/ca.loulou.touchbar.plist"
  echo "${T}type = LaunchAgent"
  echo "${T}state = running"
  echo ""
  echo "${T}program = /Applications/LoulouBar.app/Contents/MacOS/LoulouBar"
  echo "${T}arguments = {"
  echo "${T}${T}/Applications/LoulouBar.app/Contents/MacOS/LoulouBar"
  echo "${T}${T}--placement"
  echo "${T}${T}0"
  echo "${T}}"
  echo ""
  echo "${T}environment = {"
  echo "${T}${T}XPC_SERVICE_NAME => ca.loulou.touchbar"
  echo "${T}}"
  echo ""
  echo "${T}domain = gui/$UID [100022]"
  echo "${T}asid = 100022"
  echo "${T}minimum runtime = 10"
  echo "${T}exit timeout = 5"
  if [ "$runs" != - ]; then echo "${T}runs = $runs"; fi
  echo "${T}pid = 4242"
  echo "${T}immediate reason = inefficient"
  echo "${T}forks = 0"
  echo "${T}execs = 1"
  echo "${T}initialized = 1"
  echo "${T}trampolined = 1"
  if [ "$last" != - ]; then echo "${T}$last"; fi
  echo ""
  echo "${T}semaphores = {"
  echo "${T}${T}successful exit => 0"
  echo "${T}}"
  echo ""
  echo "${T}endpoints = {"
  echo "${T}${T}\"com.apple.tsm.portname\" = {"
  echo "${T}${T}${T}port = 0x9d44b"
  echo "${T}${T}${T}active = 1"
  echo "${T}${T}${T}state = active"
  echo "${T}${T}}"
  echo "${T}}"
  echo ""
  echo "${T}spawn type = interactive (4)"
  echo "${T}properties = keepalive | runatload | inferred program"
  echo "}"
  exit 0
fi
"""#
let shimEnv = ["LAUNCHCTL": shim("launchctl", extra: agentPrintShim), "DEFAULTS": shim("defaults"), "CODESIGN": shim("codesign"),
               "PKILL": shim("pkill"), "PGREP": shim("pgrep"), "SHIM_FAIL_pgrep": "*",          // pgrep: no LoulouBar left after the SIGTERM
               // awake seconds, shortened: 4 health checks, and 300 s of crash-loop watching; every nap 0.02 s for real
               "WATCHDOG_HEALTH_SECONDS": "20", "WATCHDOG_WATCH_SECONDS": "300", "WATCHDOG_NAP": "0.02",
               "WATCHDOG_SETTLE": "0", "WATCHDOG_KILL_WAIT": "0", "WATCHDOG_STRIP_WAIT": "0", "PATH": "/usr/bin:/bin"]
let uidNow = getuid()
let agentPrint = "launchctl print gui/\(uidNow)/ca.loulou.touchbar"

/// A sandbox mid-install: `installed` in Applications, v0.1 kept as previous, state.json for v0.2 over v0.1 (a fresh
/// id, returned), the watchdog's registered plist and the agent's. `healthy`: v0.2 already wrote its marker.
/// `previousSigning`: how the kept copy is signed (only the real codesign looks: the shim passes anything).
func watchdogSetup(_ name: String, installed: String, previous: String? = "0.1", healthy: Bool = false,
                   previousSigning: Signing = .none) -> (UpdaterPaths, String) {
    let P = sandboxPaths(name)
    makeApp(in: P.appsDir, version: installed, signing: .none)
    if let previous { makeApp(in: dir(P.previousApp.deletingLastPathComponent()), version: previous, signing: previousSigning) }
    let id = UUID().uuidString
    try! InstallRecord(installing: "0.2", previous: "0.1", id: id).encoded().write(to: dir(P.stateDir).appendingPathComponent("state.json"))
    registerJob(P)
    write("<plist/>", to: P.launchAgentsDir.appendingPathComponent("ca.loulou.touchbar.plist"))
    write("", to: P.appLog)
    write(UpdateRules.watchdogScript(P), to: P.watchdogScript, mode: 0o700)
    if healthy { write("", to: P.healthyMarker("0.2")) }
    return (P, id)
}
var agentFiles = 0
/// The job's command line, exactly as its plist hands it to launchd: /bin/bash -p and the script.
func jobCommand(_ P: UpdaterPaths) -> [String] {
    let job = UpdateRules.watchdogPlist(P).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
    return job?["ProgramArguments"] as? [String] ?? ["(no plist)"]
}
/// The script run as launchd runs it (the plist's own command line), plus --harness so that the shims and shortened
/// timings in the environment count (`harness: false`: exactly what launchd runs, the environment ignored), plus `args`
/// (to prove they are ignored). `command`: another command line in place of the plist's. `agent`: the states its
/// launchctl prints of the login agent go through.
func runWatchdog(_ P: UpdaterPaths, harness: Bool = true, args: [String] = [], env extra: [String: String] = [:], agent: [String]? = nil,
                 command: [String]? = nil) -> (status: Int32, calls: [String], output: String) {
    try? fm.removeItem(at: callLog)
    var env = shimEnv.merging(extra) { $1 }
    if let agent {
        agentFiles += 1
        let f = shims.appendingPathComponent("agent states \(agentFiles)")
        write(agent.joined(separator: "\n") + "\n", to: f)
        env["SHIM_AGENT"] = f.path
    }
    let cmd = (command ?? jobCommand(P)) + (harness ? ["--harness"] : []) + args
    let r = sh(cmd[0], Array(cmd.dropFirst()), env: env)
    let calls = ((try? String(contentsOf: callLog, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    return (r.status, calls, r.output)
}
func lastAppLogLine(_ P: UpdaterPaths) -> String {
    ((try? String(contentsOf: P.appLog, encoding: .utf8)) ?? "").split(separator: "\n").last.map(String.init) ?? ""
}
/// The watchdog's check of an app: strict, nested code, and Ahmad's requirement (the same the app holds downloads to).
func verifyCall(_ app: URL) -> String { "codesign --verify --deep --strict -R =\(UpdateRules.requirement) \(app.path)" }
func disarmed(_ P: UpdaterPaths) -> Bool { !exists(P.stateFile) && !exists(P.watchProgress) && !exists(P.healthyMarker("0.2")) }
/// Everything but the looks at the login agent.
func actions(_ calls: [String]) -> [String] { calls.filter { $0 != agentPrint } }
func prints(_ calls: [String]) -> Int { calls.filter { $0 == agentPrint }.count }

do {
    let P = sandboxPaths("watchdog idle")
    write(UpdateRules.watchdogScript(P), to: P.watchdogScript, mode: 0o700)
    write("0123 60 - -\n", to: P.watchProgress)                       // left by a watch long over
    let t0 = Date()
    let r = runWatchdog(P)
    check("nothing to watch (every ordinary login): exits 0 at once, silent, runs no tool at all", r.status == 0 && r.calls.isEmpty
          && r.output.isEmpty && Date().timeIntervalSince(t0) < 2, r.output)
    check("... no start marker, a stale watch-progress cleared", !exists(P.watchProgress)
          && !((try? fm.contentsOfDirectory(atPath: P.stateDir.path)) ?? []).contains { $0.hasPrefix("watchdog-up-") })
}
for (label, body) in [("not JSON", "garbage"), ("without an id", #"{"installing":"0.2","previous":"0.1"}"#),
                      ("with a shell in a version", #"{"id":"\#(UUID().uuidString)","installing":"0.2; rm -rf ~","previous":"0.1"}"#),
                      ("with a bad id", #"{"id":"$(id)","installing":"0.2","previous":"0.1"}"#)] {
    let (P, _) = watchdogSetup("watchdog record \(label)", installed: "0.2")
    write(body, to: P.stateFile)
    let before = inode(P.installedApp)
    let r = runWatchdog(P)
    check("state.json \(label): nothing to watch, nothing run or touched (the app clears it at launch)", r.status == 0 && r.calls.isEmpty
          && r.output.contains("not an install record") && exists(P.stateFile) && inode(P.installedApp) == before, r.output)
}
do {
    let (P, _) = watchdogSetup("watchdog args ignored", installed: "0.2", healthy: true)
    let r = runWatchdog(P, args: ["0.9", "0.8"], env: ["WATCHDOG_WATCH_SECONDS": "60"], agent: ["0|1|last exit code = (never exited)"])
    check("arguments after --harness are ignored: it watches what state.json says", r.status == 0 && r.output.contains("watching v0.2 (previous v0.1)")
          && !r.output.contains("0.9") && disarmed(P), r.output)
}
do {
    let (P, _) = watchdogSetup("watchdog healthy", installed: "0.2", healthy: true)
    let r = runWatchdog(P, agent: ["0|1|last exit code = (never exited)"])
    check("healthy: exits 0 when the watch is over", r.status == 0, r.output)
    check("healthy: 300 s awake (shortened) watched with one launchctl print every 30 s and nothing else", r.calls == Array(repeating: agentPrint, count: 11),
          "\(r.calls.count): \(Set(r.calls))")
    check("healthy: then disarmed: state.json, watch-progress and the marker gone", disarmed(P))
    check("healthy: v0.2 stays, previous/ kept as the one manual backup", UpdateRules.bundleVersion(P.installedApp) == "0.2"
          && UpdateRules.bundleVersion(P.previousApp) == "0.1")
    check("healthy: the job itself stays (never booted out, its plist in place)", exists(P.watchdogPlist) && !r.calls.contains { $0.contains("bootout") })
    check("it touched watchdog-up-0.2 as soon as it ran (what the install waits for)", exists(P.watchdogUpMarker("0.2")))
}
do {
    let (P, _) = watchdogSetup("watchdog healthy later", installed: "0.2")
    let writer = Thread { Thread.sleep(forTimeInterval: 0.15); write("", to: P.healthyMarker("0.2")) }
    writer.start()
    let r = runWatchdog(P, env: ["WATCHDOG_HEALTH_SECONDS": "600", "WATCHDOG_WATCH_SECONDS": "300"], agent: ["0|1|last exit code = (never exited)"])
    check("healthy within the 10 minutes: no rollback, then the crash-loop watch until 300 s awake after the install, then disarmed",
          r.status == 0 && r.output.contains("v0.2 is healthy") && actions(r.calls).isEmpty && prints(r.calls) >= 2
          && disarmed(P) && UpdateRules.bundleVersion(P.installedApp) == "0.2", "\(r.calls.count) \(r.output)")
}
func rollbackChecks(_ label: String, env: [String: String] = [:], setup: ((UpdaterPaths) -> Void)? = nil,
                    extraCalls: [String] = [], output: (String) -> Bool = { _ in true }) {
    let (P, _) = watchdogSetup("watchdog rollback \(label)", installed: "0.2")
    setup?(P)
    let r = runWatchdog(P, env: env)
    let mainPlist = P.launchAgentsDir.appendingPathComponent("ca.loulou.touchbar.plist").path
    check("rollback (\(label)): exits 0", r.status == 0, r.status == 0 ? "" : r.output)
    check("rollback (\(label)): v0.1 back in Applications", UpdateRules.bundleVersion(P.installedApp) == "0.1")
    check("rollback (\(label)): v0.2 kept aside, nothing left at the incoming path",
          UpdateRules.bundleVersion(P.stateDir.appendingPathComponent("rejected/LoulouBar.app")) == "0.2"
          && !exists(P.incomingApp) && !exists(P.appsDir.appendingPathComponent(".LoulouBar-incoming.app.old")) && !exists(P.previousApp))
    let want = [agentPrint, verifyCall(P.previousApp), agentPrint, "launchctl unload \(mainPlist)", "pkill -x LoulouBar",
                "pgrep -x LoulouBar"] + extraCalls + [verifyCall(P.installedApp),
                "defaults write ca.loulou.touchbar update.badVersions -array-add 0.2", "pkill -x ControlStrip", "launchctl load \(mainPlist)"]
    check("rollback (\(label)): backup verified first (Ahmad's requirement), the agent looked at again; unload, pkill, bad version recorded, ControlStrip restarted, load",
          r.calls == want, "\(r.calls)")
    let line = lastAppLogLine(P)
    check("rollback (\(label)): the app log says so", line.hasSuffix("  update: v0.2 not healthy after 10 min awake, rolled back to v0.1")
          && line.range(of: #"^\d\d:\d\d:\d\d  "#, options: .regularExpression) != nil, line)
    check("rollback (\(label)): disarmed, the job left in place", disarmed(P) && exists(P.watchdogPlist))
    check("rollback (\(label)): how it swapped", output(r.output), output(r.output) ? "" : r.output)
}
rollbackChecks("atomic swap", output: { !$0.contains("two renames") && !$0.contains("swap happened") })
rollbackChecks("no osascript, two renames", env: ["OSASCRIPT": "/usr/bin/false"], output: { $0.contains("no atomic swap: two renames") })
rollbackChecks("a hung app (SIGTERM ignored): SIGKILL", env: ["SHIM_FAIL_pgrep": ""], extraCalls: ["pkill -9 -x LoulouBar"])
do {
    // osascript did swap, but its answer was not exactly "0": the two-rename fallback must not swap them back
    let fake = shims.appendingPathComponent("osascript that swaps and chatters")
    write("""
    #!/bin/bash
    /bin/mv "$5" "$5.tmp" && /bin/mv "$6" "$5" && /bin/mv "$5.tmp" "$6"
    echo "osascript: a warning"
    echo 0

    """, to: fake, mode: 0o755)
    rollbackChecks("swapped, but osascript chattered", env: ["OSASCRIPT": fake.path],
                   output: { $0.contains("the swap happened") && !$0.contains("two renames") })
}
// a power cut between the install's swap and keeping the old app: previous/ missing, v0.1 still at the incoming path
rollbackChecks("previous left at the incoming path", setup: { P in
    try? fm.removeItem(at: P.previousApp.deletingLastPathComponent())
    makeApp(in: P.appsDir, version: "0.1", signing: .none)                   // writes Applications/LoulouBar.app...
    try! fm.moveItem(at: P.installedApp, to: P.incomingApp)                 // ...moved to the incoming path
    makeApp(in: P.appsDir, version: "0.2", signing: .none)
}, output: { $0.contains("found next to the app") })
do {
    let (P, _) = watchdogSetup("watchdog damaged backup", installed: "0.2")
    let before = inode(P.installedApp)
    let r = runWatchdog(P, env: ["SHIM_FAIL_codesign": "/previous/LoulouBar.app"])
    check("a backup that does not verify: nothing stopped, nothing swapped, the version not marked bad",
          r.calls == [agentPrint, verifyCall(P.previousApp)]
          && inode(P.installedApp) == before && UpdateRules.bundleVersion(P.previousApp) == "0.1", "\(r.calls)")
    check("... said in the app log, and disarmed", lastAppLogLine(P).hasSuffix("update: v0.2 not healthy after 10 min awake, but the kept v0.1 does not verify: no rollback")
          && !exists(P.stateFile) && exists(P.watchdogPlist), lastAppLogLine(P))
}
do {
    let (P, _) = watchdogSetup("watchdog wrong backup", installed: "0.2", previous: "0.0")
    let r = runWatchdog(P)
    check("a backup of another version: not swapped in", r.calls == [agentPrint] && UpdateRules.bundleVersion(P.installedApp) == "0.2", "\(r.calls)")
}
do {
    let (P, _) = watchdogSetup("watchdog agent unloaded", installed: "0.2")
    let before = inode(P.installedApp)
    let r = runWatchdog(P, env: ["SHIM_FAIL_launchctl": "print", "SHIM_CODE_launchctl": "113"])
    check("the login agent not loaded when it decides (someone testing by hand): no rollback, disarmed",
          r.calls == [agentPrint] && inode(P.installedApp) == before && disarmed(P) && exists(P.watchdogPlist), "\(r.calls)")
    check("... said in the app log", lastAppLogLine(P).hasSuffix("update: v0.2 not healthy after 10 min awake, but the login agent was not loaded: no rollback"))
    let r2 = runWatchdog(watchdogSetup("watchdog print error", installed: "0.2").0, env: ["SHIM_FAIL_launchctl": "print", "SHIM_CODE_launchctl": "5"])
    check("any other launchctl print error does not stop a rollback", r2.calls.contains("defaults write ca.loulou.touchbar update.badVersions -array-add 0.2"))
}
do {
    let (P, _) = watchdogSetup("watchdog someone else", installed: "0.3")
    let before = inode(P.installedApp), prevBefore = inode(P.previousApp)
    let r = runWatchdog(P)
    check("installed version changed (an ssh deploy): exits without touching the apps, the agent or the defaults", r.status == 0
          && inode(P.installedApp) == before && UpdateRules.bundleVersion(P.installedApp) == "0.3" && inode(P.previousApp) == prevBefore
          && r.calls.isEmpty, "\(r.calls)")
    check("... only its own watch forgotten (state.json, watch-progress)", disarmed(P) && exists(P.watchdogPlist))
}
do {
    // the same version deployed again over ssh (another build of v0.2): not the install it was watching
    let (P, _) = watchdogSetup("watchdog same version redeployed", installed: "0.2")
    let replacement = dir(P.appsDir.appendingPathComponent("redeploy", isDirectory: true))
    makeApp(in: replacement, version: "0.2", signing: .none)
    let swapper = Thread {
        Thread.sleep(forTimeInterval: 0.3)
        _ = renamex_np(replacement.appendingPathComponent("LoulouBar.app").path, P.installedApp.path, UInt32(RENAME_SWAP))
    }
    swapper.start()
    let r = runWatchdog(P, env: ["WATCHDOG_HEALTH_SECONDS": "200", "WATCHDOG_NAP": "0.05"])
    check("LoulouBar.app replaced by another v0.2: leaves everything alone", r.calls.isEmpty
          && r.output.contains("replaced by another v0.2") && UpdateRules.bundleVersion(P.previousApp) == "0.1",
          r.output.contains("replaced by another v0.2") ? "" : "\(r.calls) \(r.output)")
}
do {
    let (P, _) = watchdogSetup("watchdog never installed", installed: "0.1")
    let before = inode(P.installedApp)
    let r = runWatchdog(P, env: ["WATCHDOG_HEALTH_SECONDS": "30", "WATCHDOG_GRACE_SECONDS": "10"])
    check("the install never happened (still v0.1 after the grace): leaves everything alone",
          r.calls.isEmpty && inode(P.installedApp) == before && UpdateRules.bundleVersion(P.previousApp) == "0.1"
          && r.output.contains("not v0.2"), "\(r.calls)")
}
do {
    let (P, _) = watchdogSetup("watchdog swap pending", installed: "0.1")
    // the app swaps right after starting it: the first checks see v0.1, then v0.2, then (no marker) rollback
    let swapper = Thread {
        Thread.sleep(forTimeInterval: 0.08)
        try? fm.moveItem(at: P.installedApp, to: P.appsDir.appendingPathComponent("old.app"))
        makeApp(in: P.appsDir, version: "0.2", signing: .none)
    }
    swapper.start()
    let r = runWatchdog(P, env: ["WATCHDOG_HEALTH_SECONDS": "40", "WATCHDOG_NAP": "0.05"])
    check("an install that lands a moment after the watchdog starts is still watched (and rolled back without a marker)",
          r.calls.contains("defaults write ca.loulou.touchbar update.badVersions -array-add 0.2") && UpdateRules.bundleVersion(P.installedApp) == "0.1",
          "\(r.calls)")
}
do {
    let real = UpdateRules.watchdogScript(UpdaterPaths.real)
    check("the real script's defaults: 10 min of health checks 5 s apart, 24 h watched, one look every 30 s, 5 crashes in 10 min",
          real.contains("setting HEALTH_BUDGET WATCHDOG_HEALTH_SECONDS 600\n") && real.contains("setting CHECK WATCHDOG_CHECK_SECONDS 5\n")
          && real.contains("setting WATCH_BUDGET WATCHDOG_WATCH_SECONDS 86400\n") && real.contains("setting POLL WATCHDOG_POLL_SECONDS 30\n")
          && real.contains("CRASH_LIMIT=5\n") && real.contains("CRASH_WINDOW=600\n") && real.contains("setting NAP WATCHDOG_NAP ''\n"))
    check("... and the real tools and places", real.contains("setting PGREP PGREP /usr/bin/pgrep\n") && real.contains("setting LAUNCHCTL LAUNCHCTL /bin/launchctl\n")
          && real.contains("setting APPS APPS_DIR '/Applications'\n"))
    check("... and Ahmad's requirement, for the kept copy and for the restored app", real.contains("REQ=\(q(UpdateRules.requirement))\n")
          && real.components(separatedBy: #"--verify --deep --strict -R "=$REQ""#).count - 1 == 2 && !real.contains("--strict \"$"))
    // nothing reads the environment but `setting`, which honors it only under --harness
    let fromEnv = try! NSRegularExpression(pattern: #"\$\{!?(LAUNCHCTL|DEFAULTS|CODESIGN|PKILL|PGREP|PLISTBUDDY|OSASCRIPT|UPDATE_STATE_DIR|APPS_DIR|LAUNCH_AGENTS_DIR|APP_LOG|WATCHDOG_[A-Z_]*)"#)
    let gate = #"  if [ -n "$HARNESS" ] && [ -n "${!2:-}" ]; then v="${!2}"; fi"#
    check("... and no path, tool or timing taken from the environment but through `setting` (under --harness only)",
          fromEnv.numberOfMatches(in: real, range: NSRange(real.startIndex..., in: real)) == 0 && real.contains(gate + "\n")
          && real.components(separatedBy: "HARNESS=1").count - 1 == 1 && real.contains(#"if [ "${1:-}" = --harness ]; then HARNESS=1; fi"#))
}
let quoted = UpdateRules.shellQuoted("/a b/it's here")
check("paths are single-quoted words (even with a quote)", sh("/bin/bash", ["-c", "printf %s \(quoted)"]).output == "/a b/it's here")

print("13. the watchdog's 24 h: crash loops, read from launchctl print")
let neverExited = "0|1|last exit code = (never exited)"
func sig(_ runs: Int, _ text: String = "Segmentation fault: 11") -> String { "0|\(runs)|last terminating signal = \(text)" }
func code(_ runs: Int, _ c: String) -> String { "0|\(runs)|last exit code = \(c)" }
let notLoaded = "113|-|-"
func rollbackActions(_ P: UpdaterPaths) -> [String] {
    let mainPlist = P.launchAgentsDir.appendingPathComponent("ca.loulou.touchbar.plist").path
    return [verifyCall(P.previousApp), "launchctl unload \(mainPlist)", "pkill -x LoulouBar", "pgrep -x LoulouBar",
            verifyCall(P.installedApp), "defaults write ca.loulou.touchbar update.badVersions -array-add 0.2",
            "pkill -x ControlStrip", "launchctl load \(mainPlist)"]
}
do {
    // KeepAlive restarts a crashing app every ~10 s: each look sees a few more starts, the last exit a crash
    let (P, _) = watchdogSetup("crash loop", installed: "0.2", healthy: true)
    let r = runWatchdog(P, agent: [neverExited, sig(3), sig(6, "Abort trap: 6")])
    check("healthy, then 5 abnormal exits within 10 min awake: rolled back", r.status == 0 && UpdateRules.bundleVersion(P.installedApp) == "0.1",
          r.output)
    check("... exactly as after a failed health check: backup verified, unload, pkill, swap, bad version recorded, ControlStrip, load",
          actions(r.calls) == rollbackActions(P), "\(actions(r.calls))")
    check("... two looks to see it (plus two to check the agent is still loaded: when it decides, and right before it stops it)",
          prints(r.calls) == 5, "\(prints(r.calls))")
    check("... the app log says why", lastAppLogLine(P).hasSuffix("update: v0.2 crash-looped after it was healthy (5 crashes within 10 min awake), rolled back to v0.1"),
          lastAppLogLine(P))
    check("... and disarmed, previous/ used, the job left in place", disarmed(P) && !exists(P.previousApp) && exists(P.watchdogPlist))
}
do {
    let (P, _) = watchdogSetup("crash loop 4", installed: "0.2", healthy: true)
    let r = runWatchdog(P, agent: [neverExited, sig(3), code(5, "1")])
    check("4 abnormal exits (a signal, a non-zero exit code): no rollback, watched to the end and disarmed", r.status == 0 && actions(r.calls).isEmpty
          && UpdateRules.bundleVersion(P.installedApp) == "0.2" && r.output.contains("4 within 10 min awake") && disarmed(P), r.output)
}
do {
    let (P, _) = watchdogSetup("crash loop spread", installed: "0.2", healthy: true)
    let r = runWatchdog(P, env: ["WATCHDOG_WATCH_SECONDS": "720"], agent: [neverExited, sig(5)] + Array(repeating: sig(5), count: 20) + [sig(6)])
    check("5 abnormal exits, but not within 10 min awake (4, then 1 eleven minutes later): no rollback", actions(r.calls).isEmpty
          && UpdateRules.bundleVersion(P.installedApp) == "0.2" && r.output.contains("1 within 10 min awake"), r.output)
}
do {
    let (P, _) = watchdogSetup("crash loop normal exits", installed: "0.2", healthy: true)
    let r = runWatchdog(P, agent: [neverExited, sig(4, "Terminated: 15"), sig(8, "Killed: 9"), code(12, "0"), sig(16, "Terminated: 15"),
                                   code(20, "0"), sig(24, "Killed: 9")])
    check("23 restarts by SIGTERM, SIGKILL and exit 0 (pkill, deploys, its own restart): never counted", actions(r.calls).isEmpty
          && !r.output.contains("abnormally") && UpdateRules.bundleVersion(P.installedApp) == "0.2" && disarmed(P), r.output)
}
do {
    let (P, _) = watchdogSetup("crash loop resets", installed: "0.2", healthy: true)
    // runs 9 -> 2 (loaded again between two looks), unloaded, loaded again from 1: only the 4 real crashes count
    let r = runWatchdog(P, agent: [sig(9), sig(2), sig(4), notLoaded, neverExited, sig(3)])
    check("runs starting over (the agent unloaded and loaded again): never counted, nothing negative", actions(r.calls).isEmpty
          && r.output.components(separatedBy: "exited abnormally").count - 1 == 2 && r.output.contains("4 within 10 min awake"), r.output)
    let (P2, _) = watchdogSetup("crash loop after a reload", installed: "0.2", healthy: true)
    let r2 = runWatchdog(P2, agent: [neverExited, sig(3), notLoaded, neverExited, sig(4)])
    check("... while crashes after a reload still count (2 + 3: rolled back)", actions(r2.calls) == rollbackActions(P2), r2.output)
}
do {
    let (P, _) = watchdogSetup("crash loop unreadable", installed: "0.2", healthy: true)
    let r = runWatchdog(P, agent: [neverExited, "0|-|-", "0|9|-", "0|14|last terminating signal = Weird", "0|19|last exit code = (abandoned)",
                                   "0|24|last exit reason = JETSAM_REASON_MEMORY_PERPROCESSLIMIT", "5|-|-", code(30, "1"), code(33, "1"), "0|-|-", code(99, "1")])
    check("output it cannot read never counts (no runs, no exit line, a signal without a number, (abandoned), jetsam, print failing)",
          actions(r.calls).isEmpty && UpdateRules.bundleVersion(P.installedApp) == "0.2" && disarmed(P), r.output)
    check("... a crash is counted only between two readable looks (3 here, from runs 30 to 33), and only then", r.output.contains("3 within 10 min awake")
          && r.output.components(separatedBy: "exited abnormally").count - 1 == 1, r.output)
    check("... each unreadable stretch said once in watchdog.log, each unclear restart said too",
          r.output.components(separatedBy: "cannot read the login agent's launchctl print").count - 1 == 3
          && r.output.components(separatedBy: "not counted").count - 1 == 3, r.output)
    let (P2, _) = watchdogSetup("crash loop always unreadable", installed: "0.2", healthy: true)
    let r2 = runWatchdog(P2, agent: ["0|-|-"])
    check("... a format it never understands: said once, never rolled back", actions(r2.calls).isEmpty
          && r2.output.components(separatedBy: "cannot read").count - 1 == 1 && disarmed(P2), r2.output)
}
do {
    let (P, _) = watchdogSetup("crash loop agent unloaded at the end", installed: "0.2", healthy: true)
    let r = runWatchdog(P, agent: [neverExited, sig(3), sig(6), notLoaded])
    check("a crash loop, but the agent unloaded when it decides (someone working by hand): no rollback, disarmed",
          actions(r.calls).isEmpty && UpdateRules.bundleVersion(P.installedApp) == "0.2" && disarmed(P)
          && lastAppLogLine(P).hasSuffix("update: v0.2 crash-looped after it was healthy (5 crashes within 10 min awake), but the login agent was not loaded: no rollback"),
          lastAppLogLine(P))
}
do {
    // an ssh deploy lands in the last seconds: right when the kept backup is verified, before the agent is stopped
    for (label, hookBody) in [("the same version rebuilt", #"/bin/cp -R "$APP" "$APP.new" && /bin/rm -rf "$APP" && /bin/mv "$APP.new" "$APP""#),
                              ("another version", #"/usr/libexec/PlistBuddy -c 'Set :CFBundleShortVersionString 0.3' "$APP/Contents/Info.plist""#),
                              ("a newer install's state.json", #"printf '{"id":"00000000-0000-0000-0000-000000000000","installing":"0.3","previous":"0.2"}' > "$STATE/state.json""#)] {
        let (P, _) = watchdogSetup("race \(label)", installed: "0.2", healthy: true)
        let hook = shims.appendingPathComponent("hook \(label)")
        write("APP=\(q(P.installedApp.path))\nSTATE=\(q(P.stateDir.path))\n\(hookBody)\n", to: hook)
        let stateBefore = try? Data(contentsOf: P.stateFile)
        let r = runWatchdog(P, env: ["SHIM_HOOK_codesign": hook.path, "SHIM_HOOK_MATCH_codesign": "/previous/LoulouBar.app"],
                            agent: [neverExited, sig(3), sig(6)])
        check("race, \(label) at the last moment: stands down, stops nothing, swaps nothing, marks nothing bad",
              r.status == 0 && actions(r.calls) == [verifyCall(P.previousApp)]
              && r.output.contains("changed at the last moment") && UpdateRules.bundleVersion(P.previousApp) == "0.1"
              && !exists(P.stateDir.appendingPathComponent("rejected")), "\(actions(r.calls)) \(r.output)")
        check("race, \(label): not even its own files touched", exists(P.stateFile) && exists(P.watchProgress) && exists(P.healthyMarker("0.2"))
              && (label.hasPrefix("a newer") || (try? Data(contentsOf: P.stateFile)) == stateBefore))
    }
}

do {
    // Ahmad unloads the agent to test by hand (README) in the second the kept copy is being verified: the race re-check
    // asks launchd again, and leaves his test run and the app alone
    let (P, _) = watchdogSetup("race agent unloaded", installed: "0.2", healthy: true)
    let hook = shims.appendingPathComponent("hook agent unloaded")
    write(#"echo '113|-|-' >> "$SHIM_AGENT""# + "\n", to: hook)
    let before = inode(P.installedApp)
    let r = runWatchdog(P, env: ["SHIM_HOOK_codesign": hook.path, "SHIM_HOOK_MATCH_codesign": "/previous/LoulouBar.app"],
                        agent: [neverExited, sig(3), sig(6)])
    check("race, the agent unloaded at the last moment (someone testing by hand): no unload, no pkill, no swap, nothing marked bad, nothing loaded",
          r.status == 0 && actions(r.calls) == [verifyCall(P.previousApp)] && prints(r.calls) == 5 && inode(P.installedApp) == before
          && UpdateRules.bundleVersion(P.previousApp) == "0.1" && !exists(P.stateDir.appendingPathComponent("rejected")), "\(r.calls) \(r.output)")
    check("... said in the app log and disarmed, as when the agent is not loaded when it decides", disarmed(P) && exists(P.watchdogPlist)
          && lastAppLogLine(P).hasSuffix("update: v0.2 crash-looped after it was healthy (5 crashes within 10 min awake), but the login agent was not loaded: no rollback"),
          lastAppLogLine(P))
}
do {
    // previous/ and state.json are files any process of hers can write: only Ahmad's own build goes back in. The real
    // codesign this time (logged, then run).
    let realCodesign = shim("codesign-real", extra: #"exec /usr/bin/codesign "$@""#)
    let (A, _) = watchdogSetup("kept copy ad-hoc", installed: "0.2", previousSigning: .adhoc)
    let before = inode(A.installedApp)
    let r = runWatchdog(A, env: ["CODESIGN": realCodesign])
    check("a kept copy that is validly signed, but ad-hoc (not Ahmad's): never swapped in, nothing stopped, nothing marked bad",
          r.calls == [agentPrint, "codesign-real" + String(verifyCall(A.previousApp).dropFirst("codesign".count))] && inode(A.installedApp) == before
          && UpdateRules.bundleVersion(A.previousApp) == "0.1" && r.output.contains("is not Ahmad's sound v0.1"), "\(r.calls) \(r.output)")
    check("... said in the app log, and disarmed", lastAppLogLine(A).hasSuffix("update: v0.2 not healthy after 10 min awake, but the kept v0.1 does not verify: no rollback")
          && disarmed(A), lastAppLogLine(A))
    let (B, _) = watchdogSetup("kept copy Ahmad's", installed: "0.2", previousSigning: .ahmad)
    let r2 = runWatchdog(B, env: ["CODESIGN": realCodesign])
    check("a kept copy signed with Ahmad's identity: rolled back, and the restored app verifies against his requirement",
          UpdateRules.bundleVersion(B.installedApp) == "0.1" && r2.output.contains("v0.1 restored, its signature verifies")
          && r2.calls.contains("defaults write ca.loulou.touchbar update.badVersions -array-add 0.2"), r2.output)
}
do {
    // `launchctl setenv` reaches every job in her session. Run as the plist runs it (no --harness), nothing in the
    // environment changes where the watchdog looks, what it runs or how long it waits.
    let A = sandboxPaths("env ignored here")                                 // the folders it was written for: nothing to watch
    write(UpdateRules.watchdogScript(A), to: A.watchdogScript, mode: 0o700)
    let (B, _) = watchdogSetup("env ignored there", installed: "0.2", healthy: true)
    let stateB = try? Data(contentsOf: B.stateFile)
    let toB = ["UPDATE_STATE_DIR": B.stateDir.path, "APPS_DIR": B.appsDir.path, "LAUNCH_AGENTS_DIR": B.launchAgentsDir.path, "APP_LOG": B.appLog.path]
    let r = runWatchdog(A, harness: false, env: toB, agent: [neverExited])
    check("as launchd runs it, folders named in the environment are ignored: its own have nothing to watch, it exits at once",
          r.status == 0 && r.calls.isEmpty && r.output.isEmpty && (try? Data(contentsOf: B.stateFile)) == stateB && !exists(B.watchdogUpMarker("0.2")), r.output)
    let r2 = runWatchdog(A, env: toB, agent: [neverExited])
    check("... (under --harness the same environment counts: it watches those)", exists(B.watchdogUpMarker("0.2")) && r2.output.contains("watching v0.2"), r2.output)
    let plistBuddyShim = ["PLISTBUDDY": shim("PlistBuddy")]
    let (C, _) = watchdogSetup("env tools ignored", installed: "0.3", healthy: true)
    let r3 = runWatchdog(C, harness: false, env: plistBuddyShim)
    check("as launchd runs it, tools named in the environment are ignored: the real PlistBuddy reads v0.3 (no shim runs) and it stands down",
          r3.status == 0 && r3.calls.isEmpty && r3.output.contains("the installed app is v0.3, not v0.2"), "\(r3.calls) \(r3.output)")
    let (C2, _) = watchdogSetup("env tools honored", installed: "0.3", healthy: true)
    let r4 = runWatchdog(C2, env: plistBuddyShim)
    check("... (under --harness the shim runs instead)", r4.calls.contains { $0.hasPrefix("PlistBuddy -c Print :CFBundleShortVersionString") }, "\(r4.calls)")
    // BASH_ENV: plain bash reads that file before the script, and a `readonly CODESIGN=/usr/bin/true` there outlives
    // anything the script sets (it acts only in the watchdog itself, not in the shims it runs)
    let sourced = shims.appendingPathComponent("BASH_ENV was read")
    let bashEnv = shims.appendingPathComponent("BASH_ENV file")
    write("if [ \"$PPID\" = \"\(getpid())\" ]; then echo read >> \(q(sourced.path)); readonly CODESIGN=/usr/bin/true; fi\n", to: bashEnv)
    let (E, _) = watchdogSetup("env BASH_ENV", installed: "0.2")
    let beforeE = inode(E.installedApp)
    let r5 = runWatchdog(E, env: ["BASH_ENV": bashEnv.path, "SHIM_FAIL_codesign": "/previous/LoulouBar.app"])
    check("as its plist runs it (bash -p), a BASH_ENV is never read: a kept copy that does not verify still stops the rollback",
          !exists(sourced) && r5.calls == [agentPrint, verifyCall(E.previousApp)] && inode(E.installedApp) == beforeE, "\(r5.calls) \(r5.output)")
    let (E2, _) = watchdogSetup("env BASH_ENV plain bash", installed: "0.2")
    let r6 = runWatchdog(E2, env: ["BASH_ENV": bashEnv.path, "SHIM_FAIL_codesign": "/previous/LoulouBar.app"], command: ["/bin/bash", E2.watchdogScript.path])
    check("... (plain bash would read it, and that copy would go in: why the plist says -p)", exists(sourced) && UpdateRules.bundleVersion(E2.installedApp) == "0.1",
          r6.output)
}

print("14. a reboot or a logout in the middle: the watch resumes")
func progress(_ P: UpdaterPaths, _ id: String, awake: Int, app: String? = nil, crashes: String = "-") {
    write("\(id) \(awake) \(app ?? inode(P.installedApp).map { String($0) } ?? "-") \(crashes)\n", to: P.watchProgress)
}
do {
    let (P, id) = watchdogSetup("resume crashes", installed: "0.2", healthy: true)
    progress(P, id, awake: 600, crashes: "590,595")
    let r = runWatchdog(P, env: ["WATCHDOG_WATCH_SECONDS": "900"], agent: [neverExited, sig(4)])
    check("crash times survive a reboot (2 saved, 3 after it: 5 within 10 min awake): rolled back",
          r.output.contains("resuming the watch of v0.2 (previous v0.1): 600 s awake since the install")
          && actions(r.calls) == rollbackActions(P), r.output)
    let (P2, id2) = watchdogSetup("resume crashes control", installed: "0.2", healthy: true)
    progress(P2, id2, awake: 600)
    let r2 = runWatchdog(P2, env: ["WATCHDOG_WATCH_SECONDS": "720"], agent: [neverExited, sig(4)])
    check("... (the same 3 alone: no rollback)", actions(r2.calls).isEmpty && UpdateRules.bundleVersion(P2.installedApp) == "0.2", r2.output)
}
do {
    let (P, id) = watchdogSetup("resume awake", installed: "0.2", healthy: true)
    progress(P, id, awake: 240)
    let r = runWatchdog(P, agent: [neverExited])
    check("awake time survives a reboot: 240 of 300 s done, so two more looks (and the first) and it is over", prints(r.calls) == 3
          && disarmed(P), "\(prints(r.calls)) \(r.output)")
    let (P2, _) = watchdogSetup("resume another install", installed: "0.2", healthy: true)
    progress(P2, UUID().uuidString, awake: 240, crashes: "200,210,220,230")
    let r2 = runWatchdog(P2, agent: [neverExited, sig(2)])
    check("another install's progress is never taken for this one: the whole watch, its crashes ignored", prints(r2.calls) == 11
          && actions(r2.calls).isEmpty && r2.output.contains("watching v0.2 (previous v0.1)") && !r2.output.contains("resuming"), r2.output)
    let (P3, id3) = watchdogSetup("resume damaged", installed: "0.2", healthy: true)
    write("\(id3) banana\n", to: P3.watchProgress)
    let r3 = runWatchdog(P3, agent: [neverExited])
    check("a damaged watch-progress: this watch starts over", prints(r3.calls) == 11 && r3.output.contains("damaged") && disarmed(P3), r3.output)
}
do {
    // 590 s of the first 10 min used before a reboot, not healthy yet: the version needs 120 s of running to prove itself
    let (P, id) = watchdogSetup("resume health", installed: "0.2")
    progress(P, id, awake: 590)
    let writer = Thread { Thread.sleep(forTimeInterval: 0.4); write("", to: P.healthyMarker("0.2")) }
    writer.start()
    let r = runWatchdog(P, env: ["WATCHDOG_HEALTH_SECONDS": "600", "WATCHDOG_WATCH_SECONDS": "1200"], agent: [neverExited])
    check("a reboot gives the new version its 10 minutes again (it wrote its marker 100 s after the reboot): no rollback",
          actions(r.calls).isEmpty && r.output.contains("v0.2 is healthy") && UpdateRules.bundleVersion(P.installedApp) == "0.2", r.output)
    let (P2, id2) = watchdogSetup("resume health redeployed", installed: "0.2")
    progress(P2, id2, awake: 100, app: "1")                // the inode it saw before the reboot is not the app there now
    let r2 = runWatchdog(P2)
    check("... and the app it saw before the reboot replaced meanwhile (an ssh deploy): stands down", r2.calls.isEmpty
          && r2.output.contains("replaced by another v0.2") && UpdateRules.bundleVersion(P2.previousApp) == "0.1", r2.output)
}
do {
    let (P, id) = watchdogSetup("progress every minute", installed: "0.2", healthy: true)
    let seq = shims.appendingPathComponent("agent states every minute")
    write(neverExited + "\n", to: seq)
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/bash")
    p.arguments = Array(jobCommand(P).dropFirst()) + ["--harness"]
    p.environment = shimEnv.merging(["WATCHDOG_WATCH_SECONDS": "86400", "SHIM_AGENT": seq.path]) { $1 }
    let out = Pipe()
    p.standardOutput = out
    p.standardError = out
    try! p.run()
    var seen: [Int] = []
    func saved() -> (String, Int)? {
        guard let s = try? String(contentsOf: P.watchProgress, encoding: .utf8) else { return nil }
        let f = s.split(separator: " ")
        guard f.count == 4, let a = Int(f[1]) else { return nil }
        if seen.last != a { seen.append(a) }
        return (String(f[0]), a)
    }
    let reached = spin(until: { (saved()?.1 ?? 0) >= 180 }, timeout: 10)
    check("watch-progress saved every minute of awake time, with this install's id", reached && saved()?.0 == id && seen.allSatisfy { $0 % 60 == 0 },
          "\(seen)")
    try? fm.removeItem(at: P.stateFile)                    // Ahmad stands it down by hand
    let stopped = spin(until: { !p.isRunning }, timeout: 5)
    let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    check("state.json removed (stood down by hand): it stops at its next look, its progress gone, nothing touched", stopped
          && p.terminationStatus == 0 && text.contains("stopping") && !exists(P.watchProgress) && UpdateRules.bundleVersion(P.installedApp) == "0.2"
          && exists(P.healthyMarker("0.2")), text)
    if p.isRunning { p.terminate() }
}
do {
    // a newer install during the 24 h: state.json replaced, then the job restarted (kickstart -k) for it
    let (P, _) = watchdogSetup("newer install", installed: "0.2", healthy: true)
    let seq = shims.appendingPathComponent("agent states newer")
    write(neverExited + "\n", to: seq)
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/bash")
    p.arguments = Array(jobCommand(P).dropFirst()) + ["--harness"]
    p.environment = shimEnv.merging(["WATCHDOG_WATCH_SECONDS": "86400", "SHIM_AGENT": seq.path]) { $1 }
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    try! p.run()
    _ = spin(until: { exists(P.watchProgress) }, timeout: 5)
    let newer = try! InstallRecord(installing: "0.3", previous: "0.2", id: UUID().uuidString).encoded()
    try! newer.write(to: P.stateFile, options: .atomic)
    let stopped = spin(until: { !p.isRunning }, timeout: 5)
    check("the old watch stops at its next look and leaves the newer install's state.json alone", stopped
          && (try? Data(contentsOf: P.stateFile)) == newer)
    if p.isRunning { p.terminate() }
    let r = runWatchdog(P, env: ["WATCHDOG_GRACE_SECONDS": "5"])
    check("... and the restarted watchdog watches v0.3 from the start", r.output.contains("watching v0.3 (previous v0.2)") && !r.output.contains("resuming"),
          r.output)
}

print("15. the quiet moment")
let calm = QuietInputs(busy: nil, cameraOn: false, secondsSinceBarTouch: 900, hidIdle: 400, displayAsleep: false, onAC: true, batteryPercent: 80)
func qi(_ change: (inout QuietInputs) -> Void) -> QuietInputs { var c = calm; change(&c); return c }
func isWait(_ d: QuietDecision) -> Bool { if case .wait = d { return true }; return false }
func isDiscard(_ d: QuietDecision) -> Bool { if case .discardStaged = d { return true }; return false }
let table: [(String, String?, String, Bool, [String], Int, QuietInputs, (QuietDecision) -> Bool)] = [
    ("nothing staged", nil, "1.44", false, [], 0, calm, { $0 == .nothing }),
    ("staged == running: drop it", "1.44", "1.44", false, [], 0, calm, isDiscard),
    ("staged older (an ssh deploy overtook it): drop it", "1.44", "1.45", false, [], 0, calm, isDiscard),
    ("all quiet: install", "1.45", "1.44", false, [], 0, calm, { $0 == .install }),
    ("marked bad after it was staged: drop it", "1.45", "1.44", false, ["1.45"], 0, calm, isDiscard),
    ("another version marked bad: install", "1.45", "1.44", false, ["1.46"], 0, calm, { $0 == .install }),
    ("2 failed installs: install (the 3rd attempt)", "1.45", "1.44", false, [], 2, calm, { $0 == .install }),
    ("3 failed installs: give up", "1.45", "1.44", false, [], 3, calm, { $0 == .gaveUp }),
    ("3 failed installs, fast: give up", "1.45", "1.44", true, [], 3, calm, { $0 == .gaveUp }),
    ("the greeting: wait", "1.45", "1.44", false, [], 0, qi { $0.busy = "the greeting" }, isWait),
    ("a focus session: wait", "1.45", "1.44", false, [], 0, qi { $0.busy = "a focus session" }, isWait),
    ("a camera on (a call): wait", "1.45", "1.44", false, [], 0, qi { $0.cameraOn = true }, isWait),
    ("bar touched 599 s ago: wait", "1.45", "1.44", false, [], 0, qi { $0.secondsSinceBarTouch = 599 }, isWait),
    ("bar touched 600 s ago: install", "1.45", "1.44", false, [], 0, qi { $0.secondsSinceBarTouch = 600 }, { $0 == .install }),
    ("HID idle 299 s: wait", "1.45", "1.44", false, [], 0, qi { $0.hidIdle = 299 }, isWait),
    ("HID idle 300 s: install", "1.45", "1.44", false, [], 0, qi { $0.hidIdle = 300 }, { $0 == .install }),
    ("HID idle unknown, display on: wait", "1.45", "1.44", false, [], 0, qi { $0.hidIdle = nil }, isWait),
    ("typing but the display asleep: install", "1.45", "1.44", false, [], 0, qi { $0.hidIdle = 2; $0.displayAsleep = true }, { $0 == .install }),
    ("battery 19% unplugged: wait", "1.45", "1.44", false, [], 0, qi { $0.onAC = false; $0.batteryPercent = 19 }, isWait),
    ("battery 20% unplugged: install", "1.45", "1.44", false, [], 0, qi { $0.onAC = false; $0.batteryPercent = 20 }, { $0 == .install }),
    ("battery 5% on the charger: install", "1.45", "1.44", false, [], 0, qi { $0.batteryPercent = 5 }, { $0 == .install }),
    ("fast: touched a second ago, someone typing: install", "1.45", "1.44", true, [], 0, qi { $0.secondsSinceBarTouch = 1; $0.hidIdle = 0 }, { $0 == .install }),
    ("fast: a Mug Run: wait", "1.45", "1.44", true, [], 0, qi { $0.busy = "a Mug Run" }, isWait),
    ("fast: not newer: drop it", "1.44", "1.44", true, [], 0, calm, isDiscard),
]
for (name, staged, running, fast, bad, failed, inputs, want) in table {
    let d = UpdateRules.quietDecision(staged: staged, running: running, fast: fast, badVersions: bad, failedInstalls: failed, inputs)
    check(name, want(d), "\(d)")
}
check("the safety net off: never installs, even fast and all quiet", UpdateRules.quietDecision(staged: "1.45", running: "1.44", fast: false,
      safetyNet: false, calm) == .safetyNetOff && UpdateRules.quietDecision(staged: "1.45", running: "1.44", fast: true, safetyNet: false, calm) == .safetyNetOff)
check("the safety net off: a staged copy that must go still goes", isDiscard(UpdateRules.quietDecision(staged: "1.44", running: "1.44", fast: false,
      safetyNet: false, calm)))

print("16. after an install: no greeting, then healthy after 120 s awake")
do {
    let H = sandboxPaths("health test")
    write(#"{"installing":"0.2","previous":"0.1"}"#, to: H.stateFile)
    var now: CFTimeInterval = 1000
    let u = makeUpdater("0.2", H)
    u.clock = { now }
    let hLogs = Lines()
    u.log = { hLogs.add($0) }
    var answer: Bool?
    u.start(checks: false) { answer = $0 }
    check("the launch answers at once: just installed, no greeting", spin(until: { answer != nil }, timeout: 0.4) && answer == true)
    check("health pending", u.healthPending)
    now = 1119
    u.tick { QuietInputs() }
    u.drain()
    check("119 s awake: not yet", !exists(H.healthyMarker("0.2")))
    now = 1120.5
    u.tick { QuietInputs() }
    u.drain()
    check("120 s awake (main-thread tick): healthy-0.2 written and logged", exists(H.healthyMarker("0.2")) && hLogs.contains("update: v0.2 healthy"))
    try? fm.removeItem(at: H.healthyMarker("0.2"))
    now = 2000
    u.tick { QuietInputs() }
    u.drain()
    check("written once", !exists(H.healthyMarker("0.2")))
    check("the record stays for the watchdog", exists(H.stateFile))
}
do {
    let H = sandboxPaths("health other version")
    write(#"{"installing":"0.3","previous":"0.2"}"#, to: H.stateFile)
    let u = makeUpdater("0.2", H)
    check("a record naming another version (rolled back, ssh): greet as usual, record deleted", !u.readLaunchRecord() && !exists(H.stateFile))
    write("garbage", to: H.stateFile)
    check("an unreadable record: deleted", !u.readLaunchRecord() && !exists(H.stateFile))
    check("no record: a normal launch", !u.readLaunchRecord())
    write(#"{"installing":"0.2","previous":"0.1"}"#, to: H.stateFile)
    write("", to: H.healthyMarker("0.2"))
    write("x 300 - -\n", to: H.watchProgress)
    registerJob(H)
    check("within the 24 h, a launch of the healthy version (after a crash, a pkill, a reboot): a normal launch, and the record, the marker and watch-progress all LEFT for the watchdog",
          !u.readLaunchRecord() && exists(H.stateFile) && exists(H.healthyMarker("0.2")) && exists(H.watchProgress))
    // ...and the watchdog (resumed at login by RunAtLoad) carries on with its crash-loop watch
    let (W, wid) = watchdogSetup("health relaunch then watchdog", installed: "0.2", healthy: true)
    progress(W, wid, awake: 3600)
    let uw = makeUpdater("0.2", W)
    _ = uw.readLaunchRecord()
    let r = runWatchdog(W, env: ["WATCHDOG_WATCH_SECONDS": "3660"], agent: [neverExited])
    check("... so the watchdog resumes where it was after that launch, and disarms at the end", r.calls == Array(repeating: agentPrint, count: 3)
          && r.output.contains("resuming") && UpdateRules.bundleVersion(W.installedApp) == "0.2" && disarmed(W), "\(r.calls) \(r.output)")
    try? fm.removeItem(at: H.watchdogPlist)
    check("proven and no watchdog job left at all: a normal launch, all three cleaned", !u.readLaunchRecord() && !exists(H.stateFile)
          && !exists(H.healthyMarker("0.2")) && !exists(H.watchProgress))
    var answer: Bool?
    u.start(checks: false) { answer = $0 }
    check("start() answers false on a normal launch", spin(until: { answer != nil }, timeout: 0.4) && answer == false && !u.healthPending)
}
do {
    // the rollback test hook: the next just-installed version does not report healthy, once
    let H = sandboxPaths("health fail once")
    write(#"{"installing":"0.2","previous":"0.1"}"#, to: H.stateFile)
    let d = memoryDefaults()
    d.set(true, forKey: Updater.Key.failHealthOnce)
    var now: CFTimeInterval = 1000
    let u = makeUpdater("0.2", H, d)
    u.clock = { now }
    let hLogs = Lines()
    u.log = { hLogs.add($0) }
    var answer: Bool?
    u.start(checks: true) { answer = $0 }
    check("update.failHealthOnce: still no greeting, the flag cleared at once", spin(until: { answer != nil }, timeout: 0.4) && answer == true
          && spin(until: { d.object(forKey: Updater.Key.failHealthOnce) == nil }) && hLogs.contains(where: { $0.contains("must NOT report healthy") }))
    now = 2000
    u.tick { QuietInputs() }
    u.drain()
    check("... and it never writes healthy-0.2 (the watchdog will roll it back)", !u.healthPending && !exists(H.healthyMarker("0.2")))
}
do {
    // a test run (not the login agent) of the version just installed
    let H = sandboxPaths("health test run")
    write(#"{"installing":"0.2","previous":"0.1"}"#, to: H.stateFile)
    var now: CFTimeInterval = 50
    let u = makeUpdater("0.2", H)
    u.clock = { now }
    u.startHealthOnly()
    check("a test run of the version just installed: health pending too", spin(until: { u.healthPending }))
    now = 171
    u.tick { QuietInputs() }
    u.drain()
    check("... it writes healthy-0.2 after 120 s awake (no rollback of a good version Ahmad is testing)", exists(H.healthyMarker("0.2")) && exists(H.stateFile))
    let O = sandboxPaths("health test run other")
    write(#"{"installing":"0.3","previous":"0.2"}"#, to: O.stateFile)
    let o = makeUpdater("0.2", O)
    o.startHealthOnly()
    o.drain()
    _ = spin(until: { false }, timeout: 0.1)
    check("a test run of another version: nothing pending, the record never deleted", !o.healthPending && exists(O.stateFile))
}
do {
    // her login agent at launch registers the job (Ahmad's deploy of this version), and never again after that
    let H = sandboxPaths("launch registers")
    let launchd = FakeLaunchd(H, loaded: false)
    let u = makeUpdater("0.1", H, launchd: launchd)
    u.uid = 501
    var answer: Bool?
    u.start(checks: false) { answer = $0 }
    check("the first launch of this version (even with --no-update) registers the job: plist written, bootstrapped",
          spin(until: { u.safetyNetOn }) && answer != nil && launchd.count("bootstrap") == 1 && (try? Data(contentsOf: H.watchdogPlist)) == UpdateRules.watchdogPlist(H))
    let before = fileState(H.watchdogPlist)
    let u2 = makeUpdater("0.1", H, launchd: launchd)
    u2.uid = 501
    u2.start(checks: false) { _ in }
    u2.drain()
    check("every launch after it: one launchctl print, the plist untouched", spin(until: { u2.safetyNetOn }) && launchd.count("bootstrap") == 1
          && launchd.calls.last == ["print", watchdogJob] && fileState(H.watchdogPlist) == before)
}

print("17. the main-thread path: staged at launch, confirmed by a check, fast mode, tick -> install -> restart")
do {
    let T = sandboxPaths("tick test")
    makeApp(in: T.appsDir, version: "0.1", signing: .ahmad)
    stageByHand(T, "0.2", asset: 13)
    write("\(fakeToken)\n", to: T.tokenFile, mode: 0o600)
    let td = memoryDefaults()
    td.set(true, forKey: Updater.Key.fastOnce)
    var now: CFTimeInterval = 50
    let u = makeUpdater("0.1", T, td)
    u.clock = { now }
    u.uid = 501
    u.fetch = confirmingFetch("0.2", tar: 13)
    let tLogs = Lines()
    u.log = { tLogs.add($0) }
    var restarted = false
    u.onRestart = { restarted = true }
    u.start(checks: true) { _ in }
    check("update.fastOnce: cleared at once, fast mode on and logged", td.object(forKey: Updater.Key.fastOnce) == nil && u.fast
          && tLogs.contains(where: { $0.contains("fast mode on") }))
    check("a verified copy staged before is found at launch", spin(until: { u.stagedOnQueue == "0.2" }) && tLogs.contains(where: { $0.contains("staged from before") }))
    u.tick { QuietInputs() }
    _ = spin(until: { restarted }, timeout: 0.3)
    check("... but not installed before a check confirms it is still the latest release", !restarted && u.staged == nil
          && UpdateRules.bundleVersion(T.installedApp) == "0.1")
    u.checkNow()
    check("the check confirms it", spin(until: { u.staged == "0.2" }) && u.fast)
    now += 6
    u.tick { QuietInputs(busy: "a focus session") }
    check("a focus session: waits (and says so once)", !restarted && tLogs.count({ $0.contains("waits for a quiet moment") }) == 1)
    now += 6
    u.tick { QuietInputs(busy: "a focus session") }
    check("still waiting, said once", tLogs.count({ $0.contains("waits for a quiet moment") }) == 1)
    now += 6
    u.tick { QuietInputs(secondsSinceBarTouch: 1, hidIdle: 0) }
    check("fast mode: installs as soon as nothing is running", spin(until: { restarted }))
    check("v0.2 in Applications, v0.1 kept", UpdateRules.bundleVersion(T.installedApp) == "0.2" && UpdateRules.bundleVersion(T.previousApp) == "0.1")
    check("logged: installed, restarting (last)", tLogs.last == "update: installed v0.2, restarting", tLogs.last ?? "")
}
do {
    let T = sandboxPaths("fast once")
    write("\(fakeToken)\n", to: T.tokenFile, mode: 0o600)
    let td = memoryDefaults()
    td.set(true, forKey: Updater.Key.fastOnce)
    let u = makeUpdater("0.1", T, td)
    u.fetch = { _, _, _, _ in FetchResult(status: 404, error: "HTTP 404") }
    let fLogs = Lines()
    u.log = { fLogs.add($0) }
    u.start(checks: true) { _ in }
    u.checkNow()
    check("fast mode lasts one check: nothing found, it is off again (not for the app's whole life)",
          spin(until: { !u.fast }) && fLogs.contains(where: { $0.contains("fast mode off") }))
}
do {
    let T = sandboxPaths("tick paused")
    makeApp(in: T.appsDir, version: "0.1", signing: .ahmad)
    stageByHand(T, "0.2", asset: 13)
    write("\(fakeToken)\n", to: T.tokenFile, mode: 0o600)
    let td = memoryDefaults()
    td.set(true, forKey: Updater.Key.paused)            // paused when the agent launched
    var now: CFTimeInterval = 50
    let u = makeUpdater("0.1", T, td)
    u.clock = { now }
    var asked = 0
    let confirm = confirmingFetch("0.2", tar: 13)
    u.fetch = { asked += 1; return confirm($0, $1, $2, $3) }
    let pLogs = Lines()
    u.log = { pLogs.add($0); logs.add($0) }
    var restarted = false
    u.onRestart = { restarted = true }
    u.start(checks: true) { _ in }
    check("launched paused: said so", pLogs.contains(where: { $0.contains("paused (updatesPaused)") }))
    _ = spin(until: { u.stagedOnQueue == "0.2" })
    u.checkNow()
    check("paused: a check asks nothing", asked == 0)
    td.removeObject(forKey: Updater.Key.paused)         // Ahmad sets it back to NO, no restart
    u.checkNow()
    check("set back to NO: the next check runs (no restart needed)", asked == 1 && spin(until: { u.staged == "0.2" }))
    td.set(true, forKey: Updater.Key.paused)
    u.tick { QuietInputs(secondsSinceBarTouch: 700, hidIdle: 400) }
    _ = spin(until: { restarted }, timeout: 0.3)
    check("updatesPaused: a quiet moment installs nothing", !restarted && UpdateRules.bundleVersion(T.installedApp) == "0.1")
    td.removeObject(forKey: Updater.Key.paused)
    now += 6
    u.tick { QuietInputs(secondsSinceBarTouch: 30, hidIdle: 400) }
    _ = spin(until: { restarted }, timeout: 0.3)
    check("normal mode: the bar touched 30 s ago, no install", !restarted)
    now += 6
    u.tick { QuietInputs(secondsSinceBarTouch: 700, hidIdle: 400) }
    check("normal mode: a quiet moment installs", spin(until: { restarted }) && UpdateRules.bundleVersion(T.installedApp) == "0.2")
}
do {
    let T = sandboxPaths("tick gives up")
    makeApp(in: T.appsDir, version: "0.1", signing: .ahmad)
    stageByHand(T, "0.2", asset: 13)
    write("\(fakeToken)\n", to: T.tokenFile, mode: 0o600)
    let td = memoryDefaults()
    var now: CFTimeInterval = 50
    let launchd = FakeLaunchd(T)
    let u = makeUpdater("0.1", T, td, launchd: launchd)
    u.clock = { now }
    var swaps = 0
    u.swapItems = { _, _ in swaps += 1; return false }       // e.g. App Management says no, every time
    u.fetch = confirmingFetch("0.2", tar: 13)
    let gLogs = Lines()
    u.log = { gLogs.add($0); logs.add($0) }
    var restarted = false
    u.onRestart = { restarted = true }
    u.start(checks: true) { _ in }
    _ = spin(until: { u.stagedOnQueue == "0.2" })
    u.checkNow()
    _ = spin(until: { u.staged == "0.2" })
    for attempt in 1...3 {
        u.tick { QuietInputs(secondsSinceBarTouch: 700, hidIdle: 400) }
        _ = spin(until: { td.object(forKey: Updater.Key.installFailures) as? String == "0.2:\(attempt)" })
        now += 30
        u.tick { QuietInputs(secondsSinceBarTouch: 700, hidIdle: 400) }      // within the hour: no new attempt
        u.drain()
        now += 3600
    }
    check("a swap that always fails: three attempts an hour apart, counted", swaps == 3 && launchd.count("kickstart") == 3
          && td.object(forKey: Updater.Key.installFailures) as? String == "0.2:3", "swaps \(swaps), \(td.object(forKey: Updater.Key.installFailures) ?? "nil")")
    for _ in 0..<3 {
        u.tick { QuietInputs(secondsSinceBarTouch: 700, hidIdle: 400) }
        u.drain()
        now += 3600
    }
    check("then it gives up on that version: no more attempts, said once",
          swaps == 3 && launchd.count("kickstart") == 3 && !restarted && gLogs.count({ $0.contains("failed to install 3 times") }) == 1)
    check("... the staged copy kept, the app in Applications untouched", UpdateRules.bundleVersion(T.stagedApp) == "0.2"
          && UpdateRules.bundleVersion(T.installedApp) == "0.1")
    check("... and the job registered once at launch, never again (no bootstrap per install)", launchd.count("bootstrap") == 1)
}
check("the log never holds the token or a URL (all sections)", logs.all.allSatisfy { !$0.contains(fakeToken) && !$0.contains("http") && !$0.contains("github.com") })

if let tarPath = ProcessInfo.processInfo.environment["UPDATER_VERIFY_TARBALL"],
   let version = ProcessInfo.processInfo.environment["UPDATER_VERIFY_VERSION"] {
    print("18. a real release tarball, through the app's own pipeline")
    let tar = URL(fileURLWithPath: tarPath)
    let V = sandboxPaths("real release")
    let u = makeUpdater("0.1", V)
    u.log = { _ in }
    let f = u.stage(tarball: tar, checksum: URL(fileURLWithPath: tarPath + ".sha256"), version: version)
    check("\(tar.lastPathComponent): checksum, gzip under the cap, shape, Ahmad's signature, Info.plist v\(version)", f == nil, f?.why ?? "")
}

/// Every app signed with Ahmad's identity and every release tarball the harness made goes, pass or fail.
func removeSignedArtifacts(_ u: URL) {
    for name in (try? fm.contentsOfDirectory(atPath: u.path)) ?? [] {
        let p = u.appendingPathComponent(name)
        var st = stat()
        guard lstat(p.path, &st) == 0 else { continue }
        if name.hasSuffix(".app") || name.hasSuffix(".tar.gz") || name.hasSuffix(".tar") { UpdateRules.removeTree(p); continue }
        if st.st_mode & S_IFMT == S_IFDIR { chmod(p.path, 0o700); removeSignedArtifacts(p) }
    }
}
if failures == 0 {
    UpdateRules.removeTree(sandbox)
} else {
    removeSignedArtifacts(sandbox)
    print("  (sandbox kept for its logs, every app and tarball in it deleted: \(sandbox.path))")
}
print(failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED")
exit(failures == 0 ? 0 : 1)
