import Cocoa
import CryptoKit

// The self-updater (Updater.swift), proved offscreen with no network and without going near the real /Applications,
// ~/Library or ~/Documents: every path lives in a temp sandbox whose names have spaces in them. Versions and tags,
// the release JSON, the redirect's Authorization rule (the pure decision and the real delegate method), checksums,
// the token file's rules, the code signature (a dummy app signed with Ahmad's identity the way build.sh signs passes;
// ad-hoc, unsigned, another identifier or a relabeled Info.plist fail), the tarball's shape, a whole check with the
// network injected, the install (stage -> atomic swap -> previous kept, and failures that leave /Applications as it
// was), the generated watchdog run for real with shim tools (healthy, rollback, someone else's version, an install
// that never happened, bad arguments), the quiet-moment table, the plist, and the health check after a launch.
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
// dummy apps: a tiny real executable in a LoulouBar.app, signed like build.sh signs (or not)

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
func makeApp(in parent: URL, version: String, bundleID: String = "ca.loulou.touchbar", signing: Signing) -> URL {
    let app = parent.appendingPathComponent("LoulouBar.app", isDirectory: true)
    try? fm.removeItem(at: app)
    let macos = dir(app.appendingPathComponent("Contents/MacOS", isDirectory: true))
    try! fm.copyItem(at: tinyExe, to: macos.appendingPathComponent("LoulouBar"))
    let info: [String: Any] = ["CFBundleExecutable": "LoulouBar", "CFBundleIdentifier": bundleID, "CFBundleName": "LoulouBar",
                               "CFBundleShortVersionString": version, "CFBundleVersion": version, "CFBundlePackageType": "APPL"]
    try! PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        .write(to: app.appendingPathComponent("Contents/Info.plist"))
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

/// A release pair the way release.sh makes it: COPYFILE_DISABLE=1 tar -czf, and "<hex>  <name>".
func makeRelease(_ name: String, from parent: URL, items: [String] = ["LoulouBar.app"], into out: URL) -> (tar: URL, sum: URL) {
    let tar = dir(out).appendingPathComponent(name)
    try? fm.removeItem(at: tar)
    let r = sh("/usr/bin/tar", ["-czf", tar.path, "-C", parent.path] + items, env: ["COPYFILE_DISABLE": "1", "PATH": "/usr/bin:/bin"])
    if r.status != 0 { print("  (tar failed: \(r.output))") }
    let sum = out.appendingPathComponent(name + ".sha256")
    write("\(UpdateRules.sha256(of: tar) ?? "")  \(name)\n", to: sum)
    return (tar, sum)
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
let tarA = (13, "LoulouBar-v1.45.tar.gz", 2_894_418, "uploaded"), sumA = (14, "LoulouBar-v1.45.tar.gz.sha256", 89, "uploaded")
let decoys = [(11, "LoulouBar-v1.45.tar.gz.sig", 100, "uploaded"), (12, "LoulouBar-v1.44.tar.gz", 2_800_000, "uploaded"), (15, "notes.txt", 10, "uploaded")]
let goodRelease = releaseJSON(assets: decoys + [tarA, sumA])
check("the right two assets are picked", UpdateRules.evaluateRelease(goodRelease, running: "1.44", badVersions: [])
      == .update(version: "1.45", tarball: ReleaseAsset(id: 13, name: tarA.1, size: tarA.2), checksum: ReleaseAsset(id: 14, name: sumA.1, size: sumA.2)))
check("no .sha256: rejected", { if case .rejected = UpdateRules.evaluateRelease(releaseJSON(assets: decoys + [tarA]), running: "1.44", badVersions: []) { return true }; return false }())
check("no tarball: rejected", { if case .rejected = UpdateRules.evaluateRelease(releaseJSON(assets: [sumA]), running: "1.44", badVersions: []) { return true }; return false }())
let big = (13, "LoulouBar-v1.45.tar.gz", 50 * 1024 * 1024 + 1, "uploaded"), justFits = (13, "LoulouBar-v1.45.tar.gz", 50 * 1024 * 1024, "uploaded")
check("over 50 MB: rejected", { if case .rejected = UpdateRules.evaluateRelease(releaseJSON(assets: [big, sumA]), running: "1.44", badVersions: []) { return true }; return false }())
check("exactly 50 MB: fine", { if case .update = UpdateRules.evaluateRelease(releaseJSON(assets: [justFits, sumA]), running: "1.44", badVersions: []) { return true }; return false }())
check("a draft: rejected", { if case .rejected = UpdateRules.evaluateRelease(releaseJSON(draft: true, assets: [tarA, sumA]), running: "1.44", badVersions: []) { return true }; return false }())
check("a prerelease: rejected", { if case .rejected = UpdateRules.evaluateRelease(releaseJSON(prerelease: true, assets: [tarA, sumA]), running: "1.44", badVersions: []) { return true }; return false }())
check("draft/prerelease flags missing: rejected", { if case .rejected = UpdateRules.evaluateRelease(releaseJSON(draft: nil, prerelease: nil, assets: [tarA, sumA]), running: "1.44", badVersions: []) { return true }; return false }())
check("same version: up to date", UpdateRules.evaluateRelease(goodRelease, running: "1.45", badVersions: []) == .upToDate(latest: "1.45"))
check("older release: up to date", UpdateRules.evaluateRelease(goodRelease, running: "1.46", badVersions: []) == .upToDate(latest: "1.45"))
check("rolled back once: skipped", UpdateRules.evaluateRelease(goodRelease, running: "1.44", badVersions: ["1.45"]) == .knownBad("1.45"))
check("tag v1.45-beta: rejected", { if case .rejected = UpdateRules.evaluateRelease(releaseJSON(tag: "v1.45-beta", assets: [tarA, sumA]), running: "1.44", badVersions: []) { return true }; return false }())
check("two tarballs with the same name: rejected", { if case .rejected = UpdateRules.evaluateRelease(releaseJSON(assets: [tarA, tarA, sumA]), running: "1.44", badVersions: []) { return true }; return false }())
check("an asset still uploading: rejected", { if case .rejected = UpdateRules.evaluateRelease(releaseJSON(assets: [(13, tarA.1, tarA.2, "open"), sumA]), running: "1.44", badVersions: []) { return true }; return false }())
check("not JSON: rejected", { if case .rejected = UpdateRules.evaluateRelease(Data("<html>".utf8), running: "1.44", badVersions: []) { return true }; return false }())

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
let ahmadApp = makeApp(in: dir(sig.appendingPathComponent("ahmad")), version: "1.45", signing: .ahmad)
check("signed with Ahmad's identity (as build.sh signs): passes", UpdateRules.verifyApp(ahmadApp, version: "1.45") == nil,
      UpdateRules.verifyApp(ahmadApp, version: "1.45") ?? "")
let cliReq = sh("/usr/bin/codesign", ["--verify", "--deep", "--strict", "-R=" + UpdateRules.requirement, ahmadApp.path])
check("codesign -R agrees (release.sh's own check)", cliReq.status == 0, cliReq.output.trimmingCharacters(in: .whitespacesAndNewlines))
check("the same app as another version: fails", UpdateRules.verifyApp(ahmadApp, version: "1.46") != nil)
let adhocApp = makeApp(in: dir(sig.appendingPathComponent("adhoc")), version: "1.45", signing: .adhoc)
check("ad-hoc signed: fails", UpdateRules.verifyApp(adhocApp, version: "1.45") != nil, UpdateRules.verifyApp(adhocApp, version: "1.45") ?? "")
check("codesign -R agrees for ad-hoc (the fallback build.sh warns about)",
      sh("/usr/bin/codesign", ["--verify", "--deep", "--strict", "-R=" + UpdateRules.requirement, adhocApp.path]).status != 0)
let unsignedApp = makeApp(in: dir(sig.appendingPathComponent("unsigned")), version: "1.45", signing: .none)
check("unsigned: fails", UpdateRules.verifyApp(unsignedApp, version: "1.45") != nil)
let otherID = makeApp(in: dir(sig.appendingPathComponent("other id")), version: "1.45", bundleID: "ca.loulou.other", signing: .ahmad)
check("Ahmad's identity but another bundle id: fails", UpdateRules.verifyApp(otherID, version: "1.45") != nil)
let relabeled = makeApp(in: dir(sig.appendingPathComponent("relabeled")), version: "1.44", signing: .ahmad)
setVersion(relabeled, "1.46")
check("an old signed build relabeled as v1.46: fails (Info.plist is sealed)", UpdateRules.verifyApp(relabeled, version: "1.46") != nil,
      UpdateRules.verifyApp(relabeled, version: "1.46") ?? "")

print("8. the tarball's shape and the whole stage pipeline")
let rel = dir(sandbox.appendingPathComponent("releases out", isDirectory: true))
let goodParent = dir(sandbox.appendingPathComponent("good 1.45", isDirectory: true))
makeApp(in: goodParent, version: "1.45", signing: .ahmad)
let good = makeRelease("LoulouBar-v1.45.tar.gz", from: goodParent, into: rel)
let S = sandboxPaths("stage test")
let sd = memoryDefaults()
let stager = Updater(running: "1.44", paths: S, defaults: sd)
stager.log = { logs.add($0) }
let staged = stager.stage(tarball: good.tar, checksum: good.sum, version: "1.45")
check("a good release is staged", staged == nil && UpdateRules.bundleVersion(S.stagedApp) == "1.45" && stager.stagedOnQueue == "1.45", staged ?? "")
check("the staged copy still verifies", UpdateRules.verifyApp(S.stagedApp, version: "1.45") == nil)
let kept = S.releasesDir.appendingPathComponent("LoulouBar-v1.45.tar.gz")
check("a copy kept for rollback.sh", exists(kept) && UpdateRules.sha256(of: kept) == UpdateRules.sha256(of: good.tar))
check("no extract folder left behind", !exists(S.stateDir.appendingPathComponent("extract")))
check("logged: downloaded and verified", logs.contains("update: v1.45 downloaded and verified"))
// failures (each must leave nothing new staged)
func stageFails(_ name: String, _ tar: URL, _ sum: URL, version: String = "1.46", expect: String) {
    let P = sandboxPaths("stage fail \(name)")
    let u = Updater(running: "1.44", paths: P, defaults: memoryDefaults())
    u.log = { logs.add($0) }
    let why = u.stage(tarball: tar, checksum: sum, version: version)
    check("\(name): refused", why != nil && why!.contains(expect) && !exists(P.stagedApp) && u.stagedOnQueue == nil, why ?? "staged!")
}
let wrongSum = rel.appendingPathComponent("wrong.sha256")
write("\(blobHash)  LoulouBar-v1.45.tar.gz\n", to: wrongSum)
stageFails("checksum mismatch", good.tar, wrongSum, version: "1.45", expect: "SHA-256")
let badSum = rel.appendingPathComponent("bad.sha256")
write("not a checksum\n", to: badSum)
stageFails("malformed .sha256", good.tar, badSum, version: "1.45", expect: ".sha256")
let extraParent = dir(sandbox.appendingPathComponent("extra entry", isDirectory: true))
makeApp(in: extraParent, version: "1.46", signing: .ahmad)
write("hello", to: extraParent.appendingPathComponent("extra.txt"))
let extra = makeRelease("LoulouBar-v1.46.tar.gz", from: extraParent, items: ["LoulouBar.app", "extra.txt"], into: dir(rel.appendingPathComponent("extra")))
stageFails("an extra top-level entry", extra.tar, extra.sum, expect: "top-level")
let linkParent = dir(sandbox.appendingPathComponent("symlinked", isDirectory: true))
let realElsewhere = dir(sandbox.appendingPathComponent("elsewhere", isDirectory: true))
makeApp(in: realElsewhere, version: "1.46", signing: .ahmad)
try? fm.createSymbolicLink(atPath: linkParent.appendingPathComponent("LoulouBar.app").path, withDestinationPath: realElsewhere.appendingPathComponent("LoulouBar.app").path)
let linked = makeRelease("LoulouBar-v1.46.tar.gz", from: linkParent, into: dir(rel.appendingPathComponent("symlink")))
stageFails("LoulouBar.app as a symlink", linked.tar, linked.sum, expect: "real folder")
let adhocParent = dir(sandbox.appendingPathComponent("adhoc release", isDirectory: true))
makeApp(in: adhocParent, version: "1.46", signing: .adhoc)
let adhocRel = makeRelease("LoulouBar-v1.46.tar.gz", from: adhocParent, into: dir(rel.appendingPathComponent("adhoc")))
stageFails("an ad-hoc signed release", adhocRel.tar, adhocRel.sum, expect: "signature")
stageFails("a release whose app is another version", good.tar, good.sum, version: "1.46", expect: "Info.plist")
// a newer one replaces the staged one
let newerParent = dir(sandbox.appendingPathComponent("good 1.46", isDirectory: true))
makeApp(in: newerParent, version: "1.46", signing: .ahmad)
let newer = makeRelease("LoulouBar-v1.46.tar.gz", from: newerParent, into: dir(rel.appendingPathComponent("newer")))
check("a newer release replaces the staged one", stager.stage(tarball: newer.tar, checksum: newer.sum, version: "1.46") == nil
      && UpdateRules.bundleVersion(S.stagedApp) == "1.46" && stager.stagedOnQueue == "1.46")

print("9. a whole check, the network injected")
let C = sandboxPaths("check test")
let cd = memoryDefaults()
let checker = Updater(running: "1.44", paths: C, defaults: cd)
let checkLogs = Lines()
checker.log = { checkLogs.add($0); logs.add($0) }
var requests: [(URLRequest, Int, URL?, TimeInterval)] = []
var latestBody = releaseJSON(assets: decoys + [(13, tarA.1, (try? fm.attributesOfItem(atPath: good.tar.path)[.size] as? Int) ?? 1, "uploaded"),
                                              (14, sumA.1, (try? fm.attributesOfItem(atPath: good.sum.path)[.size] as? Int) ?? 1, "uploaded")])
var latestStatus = 200
checker.fetch = { req, limit, file, timeout in
    requests.append((req, limit, file, timeout))
    let base = "/repos/madmalli05/loulou-bar/releases/"
    switch req.url?.path ?? "" {
    case base + "latest": return FetchResult(status: latestStatus, data: latestStatus == 200 ? latestBody : Data())
    case base + "assets/13": try? fm.removeItem(at: file!); try? fm.copyItem(at: good.tar, to: file!); return FetchResult(status: 200)
    case base + "assets/14": try? fm.removeItem(at: file!); try? fm.copyItem(at: good.sum, to: file!); return FetchResult(status: 200)
    default: return FetchResult(status: 404, error: "HTTP 404")
    }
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
checker.checkNow()
check("a new release: downloaded, verified and staged", checker.stagedOnQueue == "1.45" && UpdateRules.bundleVersion(C.stagedApp) == "1.45",
      checkLogs.last ?? "")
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
check("no download folder left behind", !exists(C.stateDir.appendingPathComponent("download")))
requests.removeAll()
checker.checkNow()
check("checked again: already downloaded, only the release asked", requests.count == 1)
latestBody = releaseJSON(tag: "v1.47", assets: [(21, "LoulouBar-v1.47.tar.gz", 100, "uploaded"), (22, "LoulouBar-v1.47.tar.gz.sha256", 89, "uploaded")])
cd.set(["1.47"], forKey: Updater.Key.badVersions)
requests.removeAll()
checker.checkNow()
check("a version rolled back once is never downloaded again", requests.count == 1 && checkLogs.last?.contains("rolled back once") == true)
latestStatus = 404
checker.checkNow()
check("no release yet (or no access): said plainly", checkLogs.last == "update: no release published yet (or the token cannot see the repo)")
check("the log never holds the token or a URL", logs.all.allSatisfy { !$0.contains(fakeToken) && !$0.contains("http") && !$0.contains("github.com") })

print("10. installing (stage -> atomic swap -> previous kept)")
func installSetup(_ name: String, installed: String = "1.44") -> (UpdaterPaths, Updater, () -> [[String]]) {
    let P = sandboxPaths(name)
    makeApp(in: P.appsDir, version: installed, signing: .ahmad)
    makeApp(in: dir(P.stagedApp.deletingLastPathComponent()), version: "1.45", signing: .ahmad)
    let u = Updater(running: "1.44", paths: P, defaults: memoryDefaults())
    u.uid = 501
    var calls: [[String]] = []
    u.launchctl = { calls.append($0); return 0 }
    u.log = { logs.add($0) }
    return (P, u, { calls })
}
do {
    let (P, u, calls) = installSetup("install ok")
    write("", to: P.healthyMarker("1.45"))           // left by an earlier run that never cleaned up
    let ok = u.install("1.45")
    check("installed", ok)
    check("a stale healthy-1.45 is cleared first (the watchdog must wait for THIS launch)", !exists(P.healthyMarker("1.45")))
    check("/Applications/LoulouBar.app is v1.45 and still verifies", UpdateRules.bundleVersion(P.installedApp) == "1.45"
          && UpdateRules.verifyApp(P.installedApp, version: "1.45") == nil)
    check("the old v1.44 kept as previous", UpdateRules.bundleVersion(P.previousApp) == "1.44")
    check("nothing left at the incoming path or in staged", !exists(P.incomingApp) && !exists(P.stagedApp))
    let rec = (try? Data(contentsOf: P.stateFile)).flatMap { try? JSONDecoder().decode(InstallRecord.self, from: $0) }
    check("state.json says installing 1.45 over 1.44", rec == InstallRecord(installing: "1.45", previous: "1.44"))
    let perms = (try? fm.attributesOfItem(atPath: P.watchdogScript.path))?[.posixPermissions] as? Int
    check("watchdog.sh written (0700) and bash -n clean", perms == 0o700 && sh("/bin/bash", ["-n", P.watchdogScript.path]).status == 0)
    check("launchctl: bootout the leftover, then bootstrap the watchdog", calls() == [
        ["bootout", "gui/501/ca.loulou.touchbar.update-watchdog"], ["bootstrap", "gui/501", P.watchdogPlist.path]], "\(calls())")
    let plistData = (try? Data(contentsOf: P.watchdogPlist)) ?? Data()
    let job = (try? PropertyListSerialization.propertyList(from: plistData, format: nil)) as? [String: Any] ?? [:]
    check("the plist parses and holds the job", job["Label"] as? String == "ca.loulou.touchbar.update-watchdog"
          && job["ProgramArguments"] as? [String] == ["/bin/bash", P.watchdogScript.path, "1.45", "1.44"]
          && job["RunAtLoad"] as? Bool == true && job["KeepAlive"] as? Bool == false
          && job["StandardOutPath"] as? String == P.watchdogLog.path && job["StandardErrorPath"] as? String == P.watchdogLog.path)
    check("plutil -lint is happy", sh("/usr/bin/plutil", ["-lint", P.watchdogPlist.path]).status == 0)
    check("the script path has spaces and survives as one argument",
          P.watchdogScript.path.contains(" ") && sh("/usr/bin/plutil", ["-extract", "ProgramArguments.1", "raw", P.watchdogPlist.path])
            .output.trimmingCharacters(in: .newlines) == P.watchdogScript.path)
    let plistPerms = (try? fm.attributesOfItem(atPath: P.watchdogPlist.path))?[.posixPermissions] as? Int
    check("the plist is 0644 (launchd refuses group/world-writable ones)", plistPerms == 0o644)
}
do {
    let (P, u, calls) = installSetup("install swap fails")
    let before = inode(P.installedApp)
    u.swapItems = { _, _ in false }
    check("a failed swap aborts", !u.install("1.45"))
    check("the original app untouched", inode(P.installedApp) == before && UpdateRules.bundleVersion(P.installedApp) == "1.44")
    check("the new version back in staged, nothing at the incoming path", UpdateRules.bundleVersion(P.stagedApp) == "1.45" && !exists(P.incomingApp))
    check("no state.json, no watchdog plist, the watchdog booted out", !exists(P.stateFile) && !exists(P.watchdogPlist)
          && calls().last == ["bootout", "gui/501/ca.loulou.touchbar.update-watchdog"])
}
do {
    let (P, u, _) = installSetup("install bootstrap fails")
    let before = inode(P.installedApp)
    u.launchctl = { a in a.first == "bootstrap" ? 5 : 0 }
    check("launchctl bootstrap failing aborts", !u.install("1.45"))
    check("the original untouched, the update still staged", inode(P.installedApp) == before && UpdateRules.bundleVersion(P.installedApp) == "1.44"
          && UpdateRules.bundleVersion(P.stagedApp) == "1.45")
    check("no state.json, no watchdog plist", !exists(P.stateFile) && !exists(P.watchdogPlist))
}
do {
    let (P, u, _) = installSetup("install tampered")
    var info = UpdateRules.bundleInfo(P.stagedApp)!     // changed after it was verified: the seal breaks
    info["CFBundleName"] = "Someone Else"
    try! PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        .write(to: P.stagedApp.appendingPathComponent("Contents/Info.plist"))
    let before = inode(P.installedApp)
    check("a staged copy changed since it was verified: aborts (checked again right before)", !u.install("1.45"))
    check("the original untouched, the bad copy dropped", inode(P.installedApp) == before && !exists(P.stagedApp) && !exists(P.stateFile))
}
do {
    let (P, u, _) = installSetup("install not running", installed: "1.43")
    check("the app in Applications is not the one running: aborts", !u.install("1.45") && UpdateRules.bundleVersion(P.installedApp) == "1.43"
          && !exists(P.stateFile))
}

print("11. the watchdog, run for real in the sandbox (shim launchctl/defaults/codesign/pkill)")
let shims = dir(sandbox.appendingPathComponent("shim tools", isDirectory: true))
let callLog = shims.appendingPathComponent("calls.log")
func shim(_ name: String) -> String {
    let u = shims.appendingPathComponent(name)
    write("#!/bin/bash\necho \"\(name) $*\" >> \(UpdateRules.shellQuoted(callLog.path))\nexit 0\n", to: u, mode: 0o755)
    return u.path
}
let shimEnv = ["LAUNCHCTL": shim("launchctl"), "DEFAULTS": shim("defaults"), "CODESIGN": shim("codesign"), "PKILL": shim("pkill"),
               "WATCHDOG_ITERATIONS": "4", "WATCHDOG_SLEEP": "0.05", "WATCHDOG_SETTLE": "0", "PATH": "/usr/bin:/bin"]
let uidNow = getuid()
let selfBootout = "launchctl bootout gui/\(uidNow)/ca.loulou.touchbar.update-watchdog"

/// A sandbox mid-install: `installed` in Applications, v1.44 kept as previous, state.json, the watchdog's own plist.
func watchdogSetup(_ name: String, installed: String) -> UpdaterPaths {
    let P = sandboxPaths(name)
    makeApp(in: P.appsDir, version: installed, signing: .none)
    makeApp(in: dir(P.previousApp.deletingLastPathComponent()), version: "1.44", signing: .none)
    write(#"{"installing":"1.45","previous":"1.44"}"#, to: P.stateFile)
    write("<plist/>", to: P.watchdogPlist)
    write("<plist/>", to: P.launchAgentsDir.appendingPathComponent("ca.loulou.touchbar.plist"))
    write("", to: P.appLog)
    write(UpdateRules.watchdogScript(P, new: "1.45", previous: "1.44")!, to: P.watchdogScript, mode: 0o700)
    return P
}
func runWatchdog(_ P: UpdaterPaths, args: [String] = ["1.45", "1.44"], env extra: [String: String] = [:]) -> (status: Int32, calls: [String]) {
    try? fm.removeItem(at: callLog)
    let r = sh("/bin/bash", [P.watchdogScript.path] + args, env: shimEnv.merging(extra) { $1 })
    let calls = ((try? String(contentsOf: callLog, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    return (r.status, calls)
}
do {
    let P = watchdogSetup("watchdog healthy", installed: "1.45")
    write("", to: P.healthyMarker("1.45"))
    let r = runWatchdog(P)
    check("healthy: exits 0", r.status == 0)
    check("healthy: state.json, the marker and its own plist removed", !exists(P.stateFile) && !exists(P.healthyMarker("1.45")) && !exists(P.watchdogPlist))
    check("healthy: the only launchctl call is its own bootout", r.calls == [selfBootout], "\(r.calls)")
    check("healthy: v1.45 stays, previous untouched", UpdateRules.bundleVersion(P.installedApp) == "1.45" && UpdateRules.bundleVersion(P.previousApp) == "1.44")
}
func rollbackChecks(_ label: String, env: [String: String]) {
    let P = watchdogSetup("watchdog rollback \(label)", installed: "1.45")
    let r = runWatchdog(P, env: env)
    let mainPlist = P.launchAgentsDir.appendingPathComponent("ca.loulou.touchbar.plist").path
    check("rollback (\(label)): exits 0", r.status == 0)
    check("rollback (\(label)): v1.44 back in Applications", UpdateRules.bundleVersion(P.installedApp) == "1.44")
    check("rollback (\(label)): v1.45 kept aside, nothing left at the incoming path",
          UpdateRules.bundleVersion(P.stateDir.appendingPathComponent("rejected/LoulouBar.app")) == "1.45"
          && !exists(P.incomingApp) && !exists(P.appsDir.appendingPathComponent(".LoulouBar-incoming.app.old")) && !exists(P.previousApp))
    let want = ["launchctl unload \(mainPlist)", "pkill -x LoulouBar", "codesign --verify --deep --strict \(P.installedApp.path)",
                "defaults write ca.loulou.touchbar update.badVersions -array-add 1.45", "launchctl load \(mainPlist)", selfBootout]
    check("rollback (\(label)): unload, pkill, codesign, bad version recorded, load, its own bootout last", r.calls == want, "\(r.calls)")
    let logText = (try? String(contentsOf: P.appLog, encoding: .utf8)) ?? ""
    let line = logText.split(separator: "\n").last.map(String.init) ?? ""
    check("rollback (\(label)): the app log says so", line.hasSuffix("  update: v1.45 not healthy after 10 min awake, rolled back to v1.44")
          && line.range(of: #"^\d\d:\d\d:\d\d  "#, options: .regularExpression) != nil, line)
    check("rollback (\(label)): state.json and its own plist removed", !exists(P.stateFile) && !exists(P.watchdogPlist))
}
rollbackChecks("atomic swap", env: [:])
rollbackChecks("no osascript, two renames", env: ["OSASCRIPT": "/usr/bin/false"])
do {
    let P = watchdogSetup("watchdog someone else", installed: "1.46")
    let before = inode(P.installedApp), prevBefore = inode(P.previousApp)
    let r = runWatchdog(P)
    check("installed version changed (an ssh deploy): exits without touching anything", r.status == 0
          && inode(P.installedApp) == before && UpdateRules.bundleVersion(P.installedApp) == "1.46"
          && inode(P.previousApp) == prevBefore && exists(P.stateFile))
    check("... no unload, no pkill, no defaults: only its own plist and bootout", r.calls == [selfBootout] && !exists(P.watchdogPlist), "\(r.calls)")
}
do {
    let P = watchdogSetup("watchdog never installed", installed: "1.44")
    let before = inode(P.installedApp)
    let r = runWatchdog(P, env: ["WATCHDOG_ITERATIONS": "6", "WATCHDOG_GRACE": "2"])
    check("the install never happened (still v1.44 after the grace): leaves everything alone",
          r.calls == [selfBootout] && inode(P.installedApp) == before && UpdateRules.bundleVersion(P.previousApp) == "1.44" && exists(P.stateFile), "\(r.calls)")
}
do {
    let P = watchdogSetup("watchdog swap pending", installed: "1.44")
    // the app swaps right after bootstrapping it: the first checks see v1.44, then v1.45, then (no marker) rollback
    let swapper = Thread {
        Thread.sleep(forTimeInterval: 0.08)
        try? fm.moveItem(at: P.installedApp, to: P.appsDir.appendingPathComponent("old.app"))
        makeApp(in: P.appsDir, version: "1.45", signing: .none)
    }
    swapper.start()
    let r = runWatchdog(P, env: ["WATCHDOG_ITERATIONS": "8", "WATCHDOG_SLEEP": "0.05"])
    check("an install that lands a moment after the watchdog starts is still watched (and rolled back without a marker)",
          r.calls.contains("defaults write ca.loulou.touchbar update.badVersions -array-add 1.45") && UpdateRules.bundleVersion(P.installedApp) == "1.44",
          "\(r.calls)")
}
do {
    let P = watchdogSetup("watchdog bad args", installed: "1.45")
    let r = runWatchdog(P, args: ["1.45; rm -rf /", "1.44"])
    check("bad arguments: exits 2 and touches nothing but its own job", r.status == 2 && r.calls == [selfBootout]
          && UpdateRules.bundleVersion(P.installedApp) == "1.45" && exists(P.previousApp) && exists(P.stateFile))
}
check("the generator refuses bad versions", UpdateRules.watchdogScript(sandboxPaths("gen"), new: "1.45'; rm -rf ~; '", previous: "1.44") == nil
      && UpdateRules.watchdogPlist(sandboxPaths("gen"), new: "1.45", previous: "$(id)") == nil)
let quoted = UpdateRules.shellQuoted("/a b/it's here")
check("paths are single-quoted words (even with a quote)", sh("/bin/bash", ["-c", "printf %s \(quoted)"]).output == "/a b/it's here")

print("12. the quiet moment")
let calm = QuietInputs(busy: nil, cameraOn: false, secondsSinceBarTouch: 900, hidIdle: 400, displayAsleep: false, onAC: true, batteryPercent: 80)
func q(_ change: (inout QuietInputs) -> Void) -> QuietInputs { var c = calm; change(&c); return c }
func isWait(_ d: QuietDecision) -> Bool { if case .wait = d { return true }; return false }
let table: [(String, String?, String, Bool, QuietInputs, (QuietDecision) -> Bool)] = [
    ("nothing staged", nil, "1.44", false, calm, { $0 == .nothing }),
    ("staged == running: drop it", "1.44", "1.44", false, calm, { $0 == .discardStaged }),
    ("staged older (an ssh deploy overtook it): drop it", "1.44", "1.45", false, calm, { $0 == .discardStaged }),
    ("all quiet: install", "1.45", "1.44", false, calm, { $0 == .install }),
    ("the greeting: wait", "1.45", "1.44", false, q { $0.busy = "the greeting" }, isWait),
    ("a focus session: wait", "1.45", "1.44", false, q { $0.busy = "a focus session" }, isWait),
    ("a camera on (a call): wait", "1.45", "1.44", false, q { $0.cameraOn = true }, isWait),
    ("bar touched 599 s ago: wait", "1.45", "1.44", false, q { $0.secondsSinceBarTouch = 599 }, isWait),
    ("bar touched 600 s ago: install", "1.45", "1.44", false, q { $0.secondsSinceBarTouch = 600 }, { $0 == .install }),
    ("HID idle 299 s: wait", "1.45", "1.44", false, q { $0.hidIdle = 299 }, isWait),
    ("HID idle 300 s: install", "1.45", "1.44", false, q { $0.hidIdle = 300 }, { $0 == .install }),
    ("HID idle unknown, display on: wait", "1.45", "1.44", false, q { $0.hidIdle = nil }, isWait),
    ("typing but the display asleep: install", "1.45", "1.44", false, q { $0.hidIdle = 2; $0.displayAsleep = true }, { $0 == .install }),
    ("battery 19% unplugged: wait", "1.45", "1.44", false, q { $0.onAC = false; $0.batteryPercent = 19 }, isWait),
    ("battery 20% unplugged: install", "1.45", "1.44", false, q { $0.onAC = false; $0.batteryPercent = 20 }, { $0 == .install }),
    ("battery 5% on the charger: install", "1.45", "1.44", false, q { $0.batteryPercent = 5 }, { $0 == .install }),
    ("fast: touched a second ago, someone typing: install", "1.45", "1.44", true, q { $0.secondsSinceBarTouch = 1; $0.hidIdle = 0 }, { $0 == .install }),
    ("fast: a Mug Run: wait", "1.45", "1.44", true, q { $0.busy = "a Mug Run" }, isWait),
    ("fast: not newer: drop it", "1.44", "1.44", true, calm, { $0 == .discardStaged }),
]
for (name, staged, running, fast, inputs, want) in table {
    let d = UpdateRules.quietDecision(staged: staged, running: running, fast: fast, inputs)
    check(name, want(d), "\(d)")
}

print("13. after an install: no greeting, then healthy after 120 s awake")
do {
    let H = sandboxPaths("health test")
    write(#"{"installing":"1.45","previous":"1.44"}"#, to: H.stateFile)
    var now: CFTimeInterval = 1000
    let u = Updater(running: "1.45", paths: H, defaults: memoryDefaults())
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
    check("119 s awake: not yet", !exists(H.healthyMarker("1.45")))
    now = 1120.5
    u.tick { QuietInputs() }
    u.drain()
    check("120 s awake (main-thread tick): healthy-1.45 written and logged", exists(H.healthyMarker("1.45")) && hLogs.contains("update: v1.45 healthy"))
    try? fm.removeItem(at: H.healthyMarker("1.45"))
    now = 2000
    u.tick { QuietInputs() }
    u.drain()
    check("written once", !exists(H.healthyMarker("1.45")))
    check("the record stays for the watchdog to clean up", exists(H.stateFile))
}
do {
    let H = sandboxPaths("health other version")
    write(#"{"installing":"1.46","previous":"1.45"}"#, to: H.stateFile)
    let u = Updater(running: "1.45", paths: H, defaults: memoryDefaults())
    u.log = { logs.add($0) }
    check("a record naming another version (rolled back, ssh): greet as usual, record deleted", !u.readLaunchRecord() && !exists(H.stateFile))
    write("garbage", to: H.stateFile)
    check("an unreadable record: deleted", !u.readLaunchRecord() && !exists(H.stateFile))
    check("no record: a normal launch", !u.readLaunchRecord())
    write(#"{"installing":"1.45","previous":"1.44"}"#, to: H.stateFile)
    write("", to: H.healthyMarker("1.45"))
    check("proven already (its watchdog gone): a normal launch, both cleaned", !u.readLaunchRecord() && !exists(H.stateFile) && !exists(H.healthyMarker("1.45")))
    var answer: Bool?
    u.start(checks: false) { answer = $0 }
    check("start() answers false on a normal launch", spin(until: { answer != nil }, timeout: 0.4) && answer == false && !u.healthPending)
}

print("14. the main-thread path: staged at launch, fast mode, tick -> install -> restart")
do {
    let T = sandboxPaths("tick test")
    makeApp(in: T.appsDir, version: "1.44", signing: .ahmad)
    makeApp(in: dir(T.stagedApp.deletingLastPathComponent()), version: "1.45", signing: .ahmad)
    let td = memoryDefaults()
    td.set(true, forKey: Updater.Key.fastOnce)
    var now: CFTimeInterval = 50
    let u = Updater(running: "1.44", paths: T, defaults: td)
    u.clock = { now }
    u.uid = 501
    u.launchctl = { _ in 0 }
    u.fetch = { _, _, _, _ in FetchResult(status: 404, error: "HTTP 404") }       // the 15 s check must never reach a network
    let tLogs = Lines()
    u.log = { tLogs.add($0) }
    var restarted = false
    u.onRestart = { restarted = true }
    u.start(checks: true) { _ in }
    check("update.fastOnce: cleared at once, fast mode on and logged", td.object(forKey: Updater.Key.fastOnce) == nil && u.fast
          && tLogs.contains(where: { $0.contains("fast mode on") }))
    check("a verified copy staged before is found at launch", spin(until: { u.staged == "1.45" }) && tLogs.contains(where: { $0.contains("staged from before") }))
    u.tick { QuietInputs(busy: "a focus session") }
    check("a focus session: waits (and says so once)", !restarted && tLogs.count({ $0.contains("waits for a quiet moment") }) == 1)
    now += 6
    u.tick { QuietInputs(busy: "a focus session") }
    check("still waiting, said once", tLogs.count({ $0.contains("waits for a quiet moment") }) == 1)
    now += 6
    u.tick { QuietInputs(secondsSinceBarTouch: 1, hidIdle: 0) }
    check("fast mode: installs as soon as nothing is running", spin(until: { restarted }))
    check("v1.45 in Applications, v1.44 kept", UpdateRules.bundleVersion(T.installedApp) == "1.45" && UpdateRules.bundleVersion(T.previousApp) == "1.44")
    check("logged: installed, restarting (last)", tLogs.last == "update: installed v1.45, restarting", tLogs.last ?? "")
}
do {
    let T = sandboxPaths("tick paused")
    makeApp(in: T.appsDir, version: "1.44", signing: .ahmad)
    makeApp(in: dir(T.stagedApp.deletingLastPathComponent()), version: "1.45", signing: .ahmad)
    let td = memoryDefaults()
    var now: CFTimeInterval = 50
    let u = Updater(running: "1.44", paths: T, defaults: td)
    u.clock = { now }
    u.launchctl = { _ in 0 }
    u.fetch = { _, _, _, _ in FetchResult(status: 404, error: "HTTP 404") }
    u.log = { logs.add($0) }
    var restarted = false
    u.onRestart = { restarted = true }
    u.start(checks: true) { _ in }
    _ = spin(until: { u.staged == "1.45" })
    td.set(true, forKey: Updater.Key.paused)
    u.tick { QuietInputs() }
    _ = spin(until: { restarted }, timeout: 0.3)
    check("updatesPaused: a quiet moment installs nothing", !restarted && UpdateRules.bundleVersion(T.installedApp) == "1.44")
    td.removeObject(forKey: Updater.Key.paused)
    now += 6
    u.tick { QuietInputs(secondsSinceBarTouch: 30, hidIdle: 400) }
    _ = spin(until: { restarted }, timeout: 0.3)
    check("normal mode: the bar touched 30 s ago, no install", !restarted)
    now += 6
    u.tick { QuietInputs(secondsSinceBarTouch: 700, hidIdle: 400) }
    check("normal mode: a quiet moment installs", spin(until: { restarted }) && UpdateRules.bundleVersion(T.installedApp) == "1.45")
}

if let tarPath = ProcessInfo.processInfo.environment["UPDATER_VERIFY_TARBALL"],
   let version = ProcessInfo.processInfo.environment["UPDATER_VERIFY_VERSION"] {
    print("15. a real release tarball, through the app's own pipeline")
    let tar = URL(fileURLWithPath: tarPath)
    let V = sandboxPaths("real release")
    let u = Updater(running: "0.1", paths: V, defaults: memoryDefaults())
    u.log = { _ in }
    let why = u.stage(tarball: tar, checksum: URL(fileURLWithPath: tarPath + ".sha256"), version: version)
    check("\(tar.lastPathComponent): checksum, shape, Ahmad's signature, Info.plist v\(version)", why == nil, why ?? "")
}

if failures == 0 { try? fm.removeItem(at: sandbox) } else { print("  (sandbox kept: \(sandbox.path))") }
print(failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED")
exit(failures == 0 ? 0 : 1)
