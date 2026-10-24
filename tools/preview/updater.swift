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
// meanwhile), the generated watchdog run for real with shim tools (healthy, rollback with ControlStrip restarted and a
// hung app killed, a damaged backup, a power cut mid-install, the agent unloaded, someone else's version or the same
// version redeployed, an install that never happened, bad arguments), the quiet-moment table, the plist, and the
// health check after a launch (any run of the new version, the rollback test hook).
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
/// launchctl as the install sees it: every call recorded, and a bootstrap starts the watchdog (which touches its
/// watchdog-up marker as soon as it runs) unless `starts` is false (launchd took the job but never ran it).
func fakeLaunchctl(_ P: UpdaterPaths, starts: Bool = true, record: @escaping ([String]) -> Void = { _ in }) -> ([String]) -> Int32 {
    { args in
        record(args)
        if starts, args.first == "bootstrap", let job = (try? Data(contentsOf: URL(fileURLWithPath: args[2])))
            .flatMap({ try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }),
           let v = (job["ProgramArguments"] as? [String])?.dropFirst(2).first {
            write("", to: P.watchdogUpMarker(v))
        }
        return 0
    }
}
/// A staged copy as an earlier launch left it: the app and its release.json.
func stageByHand(_ P: UpdaterPaths, _ v: String, asset: Int, signing: Signing = .ahmad) {
    makeApp(in: dir(P.stagedDir), version: v, signing: signing)
    try! JSONEncoder().encode(StagedRelease(version: v, asset: asset, sha256: "")).write(to: P.stagedRecord)
}

let logs = Lines()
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
let stager = Updater(running: "0.1", paths: S, defaults: sd)
stager.log = { logs.add($0) }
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
    let u = Updater(running: "0.1", paths: P, defaults: memoryDefaults())
    u.log = { logs.add($0) }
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
let checker = Updater(running: "0.1", paths: C, defaults: cd)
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
let cutter = Updater(running: "0.1", paths: tCut, defaults: cutDefaults)
cutter.log = { logs.add($0) }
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
func installSetup(_ name: String, installed: String = "0.1", olderBackup: Bool = false) -> (UpdaterPaths, Updater, () -> [[String]]) {
    let P = sandboxPaths(name)
    makeApp(in: P.appsDir, version: installed, signing: .ahmad)
    stageByHand(P, "0.2", asset: 13)
    if olderBackup { makeApp(in: dir(P.previousApp.deletingLastPathComponent()), version: "0.0", signing: .none) }
    let u = Updater(running: "0.1", paths: P, defaults: memoryDefaults())
    u.uid = 501
    var calls: [[String]] = []
    u.launchctl = fakeLaunchctl(P) { calls.append($0) }
    u.log = { logs.add($0) }
    u.adoptStaged(StagedRelease(version: "0.2", asset: 13, sha256: ""))
    return (P, u, { calls })
}
do {
    let (P, u, calls) = installSetup("install ok", olderBackup: true)
    write("", to: P.healthyMarker("0.2"))           // left by an earlier run that never cleaned up
    let ok = u.install("0.2")
    check("installed", ok == .installed)
    check("a stale healthy-0.2 is cleared first (the watchdog must wait for THIS launch)", !exists(P.healthyMarker("0.2")))
    check("/Applications/LoulouBar.app is v0.2 and still verifies", UpdateRules.bundleVersion(P.installedApp) == "0.2"
          && UpdateRules.verifyApp(P.installedApp, version: "0.2") == nil)
    check("the old v0.1 kept as previous, the older backup (v0.0) gone only now", UpdateRules.bundleVersion(P.previousApp) == "0.1"
          && !exists(P.olderApp) && !exists(P.olderApp.deletingLastPathComponent()))
    check("nothing left at the incoming path or in staged", !exists(P.incomingApp) && !exists(P.stagedDir))
    let rec = (try? Data(contentsOf: P.stateFile)).flatMap { try? JSONDecoder().decode(InstallRecord.self, from: $0) }
    check("state.json says installing 0.2 over 0.1", rec == InstallRecord(installing: "0.2", previous: "0.1"))
    let perms = (try? fm.attributesOfItem(atPath: P.watchdogScript.path))?[.posixPermissions] as? Int
    check("watchdog.sh written (0700) and bash -n clean", perms == 0o700 && sh("/bin/bash", ["-n", P.watchdogScript.path]).status == 0)
    check("launchctl: bootout the leftover, then bootstrap the watchdog", calls() == [
        ["bootout", "gui/501/ca.loulou.touchbar.update-watchdog"], ["bootstrap", "gui/501", P.watchdogPlist.path]], "\(calls())")
    let plistData = (try? Data(contentsOf: P.watchdogPlist)) ?? Data()
    let job = (try? PropertyListSerialization.propertyList(from: plistData, format: nil)) as? [String: Any] ?? [:]
    check("the plist parses and holds the job", job["Label"] as? String == "ca.loulou.touchbar.update-watchdog"
          && job["ProgramArguments"] as? [String] == ["/bin/bash", P.watchdogScript.path, "0.2", "0.1"]
          && job["RunAtLoad"] as? Bool == true && job["KeepAlive"] as? Bool == false
          && job["StandardOutPath"] as? String == P.watchdogLog.path && job["StandardErrorPath"] as? String == P.watchdogLog.path)
    check("the plist names LoulouBar for Login Items (AssociatedBundleIdentifiers)", job["AssociatedBundleIdentifiers"] as? [String] == ["ca.loulou.touchbar"])
    check("plutil -lint is happy", sh("/usr/bin/plutil", ["-lint", P.watchdogPlist.path]).status == 0)
    check("the script path has spaces and survives as one argument",
          P.watchdogScript.path.contains(" ") && sh("/usr/bin/plutil", ["-extract", "ProgramArguments.1", "raw", P.watchdogPlist.path])
            .output.trimmingCharacters(in: .newlines) == P.watchdogScript.path)
    let plistPerms = (try? fm.attributesOfItem(atPath: P.watchdogPlist.path))?[.posixPermissions] as? Int
    check("the plist is 0644 (launchd refuses group/world-writable ones)", plistPerms == 0o644)
    check("the watchdog's start marker is not left behind", !exists(P.watchdogUpMarker("0.2")))
}
do {
    let (P, u, _) = installSetup("install watchdog never starts", olderBackup: true)
    var calls: [[String]] = []
    u.launchctl = fakeLaunchctl(P, starts: false) { calls.append($0) }
    u.watchdogStartWait = 0.3
    let before = inode(P.installedApp)
    check("launchd took the watchdog but never ran it (switched off in Login Items): aborts, no swap without a watchdog",
          u.install("0.2") == .failed && inode(P.installedApp) == before && UpdateRules.bundleVersion(P.installedApp) == "0.1"
          && UpdateRules.bundleVersion(P.stagedApp) == "0.2" && UpdateRules.bundleVersion(P.previousApp) == "0.0")
    check("... the job booted out, its plist and state.json removed", calls.last == ["bootout", "gui/501/ca.loulou.touchbar.update-watchdog"]
          && !exists(P.watchdogPlist) && !exists(P.stateFile))
}
do {
    let (P, u, calls) = installSetup("install swap fails", olderBackup: true)
    let before = inode(P.installedApp)
    u.swapItems = { _, _ in false }
    check("a failed swap aborts", u.install("0.2") == .failed)
    check("the original app untouched", inode(P.installedApp) == before && UpdateRules.bundleVersion(P.installedApp) == "0.1")
    check("the new version back in staged, nothing at the incoming path", UpdateRules.bundleVersion(P.stagedApp) == "0.2" && !exists(P.incomingApp))
    check("the older backup back where it was", UpdateRules.bundleVersion(P.previousApp) == "0.0" && !exists(P.olderApp))
    check("no state.json, no watchdog plist, the watchdog booted out", !exists(P.stateFile) && !exists(P.watchdogPlist)
          && calls().last == ["bootout", "gui/501/ca.loulou.touchbar.update-watchdog"])
}
do {
    let (P, u, _) = installSetup("install bootstrap fails")
    let before = inode(P.installedApp)
    u.launchctl = { a in a.first == "bootstrap" ? 5 : 0 }
    check("launchctl bootstrap failing aborts", u.install("0.2") == .failed)
    check("the original untouched, the update still staged", inode(P.installedApp) == before && UpdateRules.bundleVersion(P.installedApp) == "0.1"
          && UpdateRules.bundleVersion(P.stagedApp) == "0.2")
    check("no state.json, no watchdog plist", !exists(P.stateFile) && !exists(P.watchdogPlist))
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
    let (P, u, calls) = installSetup("install superseded")
    check("(v0.3 staged meanwhile)", u.stage(tarball: newer.tar, checksum: newer.sum, version: "0.3", asset: 33) == nil)
    let before = inode(P.installedApp)
    check("an install of what is no longer staged: superseded, not a failure", u.install("0.2") == .superseded)
    check("... the newer staged v0.3 kept, nothing touched", UpdateRules.bundleVersion(P.stagedApp) == "0.3" && u.stagedOnQueue == "0.3"
          && inode(P.installedApp) == before && !exists(P.stateFile) && calls().isEmpty)
}
do {
    let (P, u, _) = installSetup("install bad version")
    let d = memoryDefaults()
    d.set(["0.2"], forKey: Updater.Key.badVersions)
    let u2 = Updater(running: "0.1", paths: P, defaults: d)
    u2.log = { logs.add($0) }
    u2.launchctl = fakeLaunchctl(P)
    u2.adoptStaged(StagedRelease(version: "0.2", asset: 13, sha256: ""))
    _ = u
    check("a version marked bad after it was staged is never installed, and dropped", u2.install("0.2") == .superseded
          && UpdateRules.bundleVersion(P.installedApp) == "0.1" && !exists(P.stagedDir) && u2.stagedOnQueue == nil)
}
do {
    let (P, u, _) = installSetup("install unconfirmed")
    u.adoptStaged(StagedRelease(version: "0.2", asset: 13, sha256: ""), confirmed: false)
    check("a staged copy no check has confirmed in this run is not installed", u.install("0.2") == .superseded
          && UpdateRules.bundleVersion(P.installedApp) == "0.1" && UpdateRules.bundleVersion(P.stagedApp) == "0.2")
}

print("11. the watchdog, run for real in the sandbox (shim launchctl/defaults/codesign/pkill/pgrep)")
let shims = dir(sandbox.appendingPathComponent("shim tools", isDirectory: true))
let callLog = shims.appendingPathComponent("calls.log")
/// A tool that logs its arguments and exits 0, or SHIM_CODE_<name> (default 1) when its arguments contain
/// SHIM_FAIL_<name> ("*": always).
func shim(_ name: String) -> String {
    let u = shims.appendingPathComponent(name)
    write("""
    #!/bin/bash
    echo "\(name) $*" >> \(q(callLog.path))
    fail="${SHIM_FAIL_\(name):-}"
    if [ -n "$fail" ] && { [ "$fail" = "*" ] || [[ "$*" == *"$fail"* ]]; }; then exit "${SHIM_CODE_\(name):-1}"; fi
    exit 0

    """, to: u, mode: 0o755)
    return u.path
}
let shimEnv = ["LAUNCHCTL": shim("launchctl"), "DEFAULTS": shim("defaults"), "CODESIGN": shim("codesign"), "PKILL": shim("pkill"),
               "PGREP": shim("pgrep"), "SHIM_FAIL_pgrep": "*",          // pgrep: no LoulouBar left after the SIGTERM
               "WATCHDOG_ITERATIONS": "4", "WATCHDOG_SLEEP": "0.05", "WATCHDOG_SETTLE": "0", "WATCHDOG_KILL_WAIT": "0",
               "WATCHDOG_STRIP_WAIT": "0", "PATH": "/usr/bin:/bin"]
let uidNow = getuid()
let selfBootout = "launchctl bootout gui/\(uidNow)/ca.loulou.touchbar.update-watchdog"
let agentPrint = "launchctl print gui/\(uidNow)/ca.loulou.touchbar"

/// A sandbox mid-install: `installed` in Applications, v0.1 kept as previous, state.json, the watchdog's own plist.
func watchdogSetup(_ name: String, installed: String, previous: String? = "0.1") -> UpdaterPaths {
    let P = sandboxPaths(name)
    makeApp(in: P.appsDir, version: installed, signing: .none)
    if let previous { makeApp(in: dir(P.previousApp.deletingLastPathComponent()), version: previous, signing: .none) }
    write(#"{"installing":"0.2","previous":"0.1"}"#, to: P.stateFile)
    write("<plist/>", to: P.watchdogPlist)
    write("<plist/>", to: P.launchAgentsDir.appendingPathComponent("ca.loulou.touchbar.plist"))
    write("", to: P.appLog)
    write(UpdateRules.watchdogScript(P, new: "0.2", previous: "0.1")!, to: P.watchdogScript, mode: 0o700)
    return P
}
func runWatchdog(_ P: UpdaterPaths, args: [String] = ["0.2", "0.1"], env extra: [String: String] = [:]) -> (status: Int32, calls: [String], output: String) {
    try? fm.removeItem(at: callLog)
    let r = sh("/bin/bash", [P.watchdogScript.path] + args, env: shimEnv.merging(extra) { $1 })
    let calls = ((try? String(contentsOf: callLog, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    return (r.status, calls, r.output)
}
func lastAppLogLine(_ P: UpdaterPaths) -> String {
    ((try? String(contentsOf: P.appLog, encoding: .utf8)) ?? "").split(separator: "\n").last.map(String.init) ?? ""
}
do {
    let P = watchdogSetup("watchdog healthy", installed: "0.2")
    write("", to: P.healthyMarker("0.2"))
    let r = runWatchdog(P)
    check("healthy: exits 0", r.status == 0)
    check("healthy: state.json, the marker and its own plist removed", !exists(P.stateFile) && !exists(P.healthyMarker("0.2")) && !exists(P.watchdogPlist))
    check("healthy: the only launchctl call is its own bootout", r.calls == [selfBootout], "\(r.calls)")
    check("healthy: v0.2 stays, previous untouched", UpdateRules.bundleVersion(P.installedApp) == "0.2" && UpdateRules.bundleVersion(P.previousApp) == "0.1")
    check("it touched watchdog-up-0.2 as soon as it ran (what the install waits for)", exists(P.watchdogUpMarker("0.2")))
}
func rollbackChecks(_ label: String, env: [String: String] = [:], setup: ((UpdaterPaths) -> Void)? = nil,
                    extraCalls: [String] = [], output: (String) -> Bool = { _ in true }) {
    let P = watchdogSetup("watchdog rollback \(label)", installed: "0.2")
    setup?(P)
    let r = runWatchdog(P, env: env)
    let mainPlist = P.launchAgentsDir.appendingPathComponent("ca.loulou.touchbar.plist").path
    check("rollback (\(label)): exits 0", r.status == 0, r.status == 0 ? "" : r.output)
    check("rollback (\(label)): v0.1 back in Applications", UpdateRules.bundleVersion(P.installedApp) == "0.1")
    check("rollback (\(label)): v0.2 kept aside, nothing left at the incoming path",
          UpdateRules.bundleVersion(P.stateDir.appendingPathComponent("rejected/LoulouBar.app")) == "0.2"
          && !exists(P.incomingApp) && !exists(P.appsDir.appendingPathComponent(".LoulouBar-incoming.app.old")) && !exists(P.previousApp))
    let want = [agentPrint, "codesign --verify --deep --strict \(P.previousApp.path)", "launchctl unload \(mainPlist)", "pkill -x LoulouBar",
                "pgrep -x LoulouBar"] + extraCalls + ["codesign --verify --deep --strict \(P.installedApp.path)",
                "defaults write ca.loulou.touchbar update.badVersions -array-add 0.2", "pkill -x ControlStrip", "launchctl load \(mainPlist)", selfBootout]
    check("rollback (\(label)): backup verified first; unload, pkill, bad version recorded, ControlStrip restarted, load, its own bootout last",
          r.calls == want, "\(r.calls)")
    let line = lastAppLogLine(P)
    check("rollback (\(label)): the app log says so", line.hasSuffix("  update: v0.2 not healthy after 10 min awake, rolled back to v0.1")
          && line.range(of: #"^\d\d:\d\d:\d\d  "#, options: .regularExpression) != nil, line)
    check("rollback (\(label)): state.json and its own plist removed", !exists(P.stateFile) && !exists(P.watchdogPlist))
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
    let P = watchdogSetup("watchdog damaged backup", installed: "0.2")
    let before = inode(P.installedApp)
    let r = runWatchdog(P, env: ["SHIM_FAIL_codesign": "/previous/LoulouBar.app"])
    check("a backup that does not verify: nothing stopped, nothing swapped, the version not marked bad",
          r.calls == [agentPrint, "codesign --verify --deep --strict \(P.previousApp.path)", selfBootout]
          && inode(P.installedApp) == before && UpdateRules.bundleVersion(P.previousApp) == "0.1", "\(r.calls)")
    check("... said in the app log, state.json and its plist removed",
          lastAppLogLine(P).hasSuffix("update: v0.2 not healthy after 10 min awake, but the kept v0.1 does not verify: no rollback")
          && !exists(P.stateFile) && !exists(P.watchdogPlist), lastAppLogLine(P))
}
do {
    let P = watchdogSetup("watchdog wrong backup", installed: "0.2", previous: "0.0")
    let r = runWatchdog(P)
    check("a backup of another version: not swapped in", r.calls == [agentPrint, selfBootout] && UpdateRules.bundleVersion(P.installedApp) == "0.2", "\(r.calls)")
}
do {
    let P = watchdogSetup("watchdog agent unloaded", installed: "0.2")
    let before = inode(P.installedApp)
    let r = runWatchdog(P, env: ["SHIM_FAIL_launchctl": "print", "SHIM_CODE_launchctl": "113"])
    check("the login agent not loaded when it decides (someone testing by hand): no rollback",
          r.calls == [agentPrint, selfBootout] && inode(P.installedApp) == before && !exists(P.stateFile) && !exists(P.watchdogPlist), "\(r.calls)")
    check("... said in the app log", lastAppLogLine(P).hasSuffix("update: v0.2 not proven healthy, but the login agent was not loaded: no rollback"))
    let r2 = runWatchdog(watchdogSetup("watchdog print error", installed: "0.2"), env: ["SHIM_FAIL_launchctl": "print", "SHIM_CODE_launchctl": "5"])
    check("any other launchctl print error does not stop a rollback", r2.calls.contains("defaults write ca.loulou.touchbar update.badVersions -array-add 0.2"))
}
do {
    let P = watchdogSetup("watchdog someone else", installed: "0.3")
    let before = inode(P.installedApp), prevBefore = inode(P.previousApp)
    let r = runWatchdog(P)
    check("installed version changed (an ssh deploy): exits without touching anything", r.status == 0
          && inode(P.installedApp) == before && UpdateRules.bundleVersion(P.installedApp) == "0.3"
          && inode(P.previousApp) == prevBefore && exists(P.stateFile))
    check("... no unload, no pkill, no defaults: only its own plist and bootout", r.calls == [selfBootout] && !exists(P.watchdogPlist), "\(r.calls)")
}
do {
    // the same version deployed again over ssh (another build of v0.2): not the install it was watching
    let P = watchdogSetup("watchdog same version redeployed", installed: "0.2")
    let replacement = dir(P.appsDir.appendingPathComponent("redeploy", isDirectory: true))
    makeApp(in: replacement, version: "0.2", signing: .none)
    let swapper = Thread {
        Thread.sleep(forTimeInterval: 0.5)
        _ = renamex_np(replacement.appendingPathComponent("LoulouBar.app").path, P.installedApp.path, UInt32(RENAME_SWAP))
    }
    swapper.start()
    let r = runWatchdog(P, env: ["WATCHDOG_ITERATIONS": "20", "WATCHDOG_SLEEP": "0.1"])
    check("LoulouBar.app replaced by another v0.2: leaves everything alone", r.calls == [selfBootout]
          && r.output.contains("replaced by another v0.2") && exists(P.stateFile) && UpdateRules.bundleVersion(P.previousApp) == "0.1",
          r.output.contains("replaced by another v0.2") ? "" : "\(r.calls) \(r.output)")
}
do {
    let P = watchdogSetup("watchdog never installed", installed: "0.1")
    let before = inode(P.installedApp)
    let r = runWatchdog(P, env: ["WATCHDOG_ITERATIONS": "6", "WATCHDOG_GRACE": "2"])
    check("the install never happened (still v0.1 after the grace): leaves everything alone",
          r.calls == [selfBootout] && inode(P.installedApp) == before && UpdateRules.bundleVersion(P.previousApp) == "0.1" && exists(P.stateFile), "\(r.calls)")
}
do {
    let P = watchdogSetup("watchdog swap pending", installed: "0.1")
    // the app swaps right after bootstrapping it: the first checks see v0.1, then v0.2, then (no marker) rollback
    let swapper = Thread {
        Thread.sleep(forTimeInterval: 0.08)
        try? fm.moveItem(at: P.installedApp, to: P.appsDir.appendingPathComponent("old.app"))
        makeApp(in: P.appsDir, version: "0.2", signing: .none)
    }
    swapper.start()
    let r = runWatchdog(P, env: ["WATCHDOG_ITERATIONS": "8", "WATCHDOG_SLEEP": "0.05"])
    check("an install that lands a moment after the watchdog starts is still watched (and rolled back without a marker)",
          r.calls.contains("defaults write ca.loulou.touchbar update.badVersions -array-add 0.2") && UpdateRules.bundleVersion(P.installedApp) == "0.1",
          "\(r.calls)")
}
do {
    let P = watchdogSetup("watchdog bad args", installed: "0.2")
    let r = runWatchdog(P, args: ["0.2; rm -rf /", "0.1"])
    check("bad arguments: exits 2 and touches nothing but its own job", r.status == 2 && r.calls == [selfBootout]
          && UpdateRules.bundleVersion(P.installedApp) == "0.2" && exists(P.previousApp) && exists(P.stateFile))
}
check("the generator refuses bad versions", UpdateRules.watchdogScript(sandboxPaths("gen"), new: "1.45'; rm -rf ~; '", previous: "1.44") == nil
      && UpdateRules.watchdogPlist(sandboxPaths("gen"), new: "1.45", previous: "$(id)") == nil)
let quoted = UpdateRules.shellQuoted("/a b/it's here")
check("paths are single-quoted words (even with a quote)", sh("/bin/bash", ["-c", "printf %s \(quoted)"]).output == "/a b/it's here")
do {
    let real = UpdateRules.watchdogScript(UpdaterPaths.real, new: "1.45", previous: "1.44") ?? ""
    check("the real script's defaults: 120 checks, 5 s apart, the real tools",
          real.contains(#"ITERATIONS="${WATCHDOG_ITERATIONS:-120}""#) && real.contains(#"NAP="${WATCHDOG_SLEEP:-5}""#)
          && real.contains(#"PGREP="${PGREP:-/usr/bin/pgrep}""#) && real.contains(#"LAUNCHCTL="${LAUNCHCTL:-/bin/launchctl}""#)
          && real.contains("D_APPS='/Applications'"))
}

print("12. the quiet moment")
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

print("13. after an install: no greeting, then healthy after 120 s awake")
do {
    let H = sandboxPaths("health test")
    write(#"{"installing":"0.2","previous":"0.1"}"#, to: H.stateFile)
    var now: CFTimeInterval = 1000
    let u = Updater(running: "0.2", paths: H, defaults: memoryDefaults())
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
    check("the record stays for the watchdog to clean up", exists(H.stateFile))
}
do {
    let H = sandboxPaths("health other version")
    write(#"{"installing":"0.3","previous":"0.2"}"#, to: H.stateFile)
    let u = Updater(running: "0.2", paths: H, defaults: memoryDefaults())
    u.log = { logs.add($0) }
    check("a record naming another version (rolled back, ssh): greet as usual, record deleted", !u.readLaunchRecord() && !exists(H.stateFile))
    write("garbage", to: H.stateFile)
    check("an unreadable record: deleted", !u.readLaunchRecord() && !exists(H.stateFile))
    check("no record: a normal launch", !u.readLaunchRecord())
    write(#"{"installing":"0.2","previous":"0.1"}"#, to: H.stateFile)
    write("", to: H.healthyMarker("0.2"))
    write("<plist/>", to: H.watchdogPlist)
    check("proven, but its watchdog may not have seen it yet: a normal launch, the marker and record LEFT for the watchdog",
          !u.readLaunchRecord() && exists(H.stateFile) && exists(H.healthyMarker("0.2")))
    // ...and the watchdog (a fresh one, as its plist starts it at login) still finds the marker
    let W = watchdogSetup("health relaunch then watchdog", installed: "0.2")
    write("", to: W.healthyMarker("0.2"))
    let uw = Updater(running: "0.2", paths: W, defaults: memoryDefaults())
    uw.log = { logs.add($0) }
    _ = uw.readLaunchRecord()
    let r = runWatchdog(W)
    check("... so a watchdog that starts after that launch sees it: success, no rollback", r.calls == [selfBootout]
          && UpdateRules.bundleVersion(W.installedApp) == "0.2" && !exists(W.stateFile) && !exists(W.healthyMarker("0.2")), "\(r.calls)")
    try? fm.removeItem(at: H.watchdogPlist)
    check("proven and no watchdog left: a normal launch, both cleaned", !u.readLaunchRecord() && !exists(H.stateFile) && !exists(H.healthyMarker("0.2")))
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
    let u = Updater(running: "0.2", paths: H, defaults: d)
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
    let u = Updater(running: "0.2", paths: H, defaults: memoryDefaults())
    u.clock = { now }
    u.log = { logs.add($0) }
    u.startHealthOnly()
    check("a test run of the version just installed: health pending too", spin(until: { u.healthPending }))
    now = 171
    u.tick { QuietInputs() }
    u.drain()
    check("... it writes healthy-0.2 after 120 s awake (no rollback of a good version Ahmad is testing)", exists(H.healthyMarker("0.2")) && exists(H.stateFile))
    let O = sandboxPaths("health test run other")
    write(#"{"installing":"0.3","previous":"0.2"}"#, to: O.stateFile)
    let o = Updater(running: "0.2", paths: O, defaults: memoryDefaults())
    o.log = { logs.add($0) }
    o.startHealthOnly()
    o.drain()
    _ = spin(until: { false }, timeout: 0.1)
    check("a test run of another version: nothing pending, the record never deleted", !o.healthPending && exists(O.stateFile))
}

print("14. the main-thread path: staged at launch, confirmed by a check, fast mode, tick -> install -> restart")
func confirmingFetch(_ v: String, tar: Int) -> (URLRequest, Int, URL?, TimeInterval) -> FetchResult {
    { req, _, _, _ in
        req.url?.path.hasSuffix("/latest") == true
            ? FetchResult(status: 200, data: releaseJSON(tag: "v\(v)", assets: [(tar, "LoulouBar-v\(v).tar.gz", 1000, "uploaded"),
                                                                                (tar + 1, "LoulouBar-v\(v).tar.gz.sha256", 89, "uploaded")]))
            : FetchResult(status: 404, error: "HTTP 404")
    }
}
do {
    let T = sandboxPaths("tick test")
    makeApp(in: T.appsDir, version: "0.1", signing: .ahmad)
    stageByHand(T, "0.2", asset: 13)
    write("\(fakeToken)\n", to: T.tokenFile, mode: 0o600)
    let td = memoryDefaults()
    td.set(true, forKey: Updater.Key.fastOnce)
    var now: CFTimeInterval = 50
    let u = Updater(running: "0.1", paths: T, defaults: td)
    u.clock = { now }
    u.uid = 501
    u.launchctl = fakeLaunchctl(T)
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
    let u = Updater(running: "0.1", paths: T, defaults: td)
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
    let u = Updater(running: "0.1", paths: T, defaults: td)
    u.clock = { now }
    u.launchctl = fakeLaunchctl(T)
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
    let u = Updater(running: "0.1", paths: T, defaults: td)
    u.clock = { now }
    var boots = 0, swaps = 0
    u.launchctl = fakeLaunchctl(T) { a in if a.first == "bootstrap" { boots += 1 } }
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
    check("a swap that always fails: three attempts an hour apart, counted", swaps == 3 && boots == 3
          && td.object(forKey: Updater.Key.installFailures) as? String == "0.2:3", "swaps \(swaps), \(td.object(forKey: Updater.Key.installFailures) ?? "nil")")
    for _ in 0..<3 {
        u.tick { QuietInputs(secondsSinceBarTouch: 700, hidIdle: 400) }
        u.drain()
        now += 3600
    }
    check("then it gives up on that version: no more attempts (no more background items), said once",
          swaps == 3 && boots == 3 && !restarted && gLogs.count({ $0.contains("failed to install 3 times") }) == 1)
    check("... the staged copy kept, the app in Applications untouched", UpdateRules.bundleVersion(T.stagedApp) == "0.2"
          && UpdateRules.bundleVersion(T.installedApp) == "0.1")
}

if let tarPath = ProcessInfo.processInfo.environment["UPDATER_VERIFY_TARBALL"],
   let version = ProcessInfo.processInfo.environment["UPDATER_VERIFY_VERSION"] {
    print("15. a real release tarball, through the app's own pipeline")
    let tar = URL(fileURLWithPath: tarPath)
    let V = sandboxPaths("real release")
    let u = Updater(running: "0.1", paths: V, defaults: memoryDefaults())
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
