import Cocoa
import AVFoundation
import CoreAudio
import CoreMediaIO
_ = NSApplication.shared

// The three system watchers have no picture of their own, so this harness tests their pure parts:
//   1. which outputs count as headphones, 2. the sound debouncer in simulated time,
//   3. the blow detector on SYNTHETIC audio (no microphone), drawn as a chart (out.png).
// On a real Mac (preview.sh passes only out.png, so the mode can also come from SIGNALS):
//   SIGNALS="live 60" bash tools/preview.sh signals_audio out.png      headphones / sound / camera now, then every change
//   SIGNALS="live mic 10" bash tools/preview.sh signals_audio out.png  the blow detector on the real mic (asks for it),
//                                                                     MicBlow itself, and whether listening opens the output

let outPath = CommandLine.arguments[1]
let argv = CommandLine.arguments.count > 2 ? Array(CommandLine.arguments.dropFirst(2))
    : (ProcessInfo.processInfo.environment["SIGNALS"] ?? "").split(separator: " ").map(String.init)

func label(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 12, color: NSColor = NSColor(white: 0.85, alpha: 1)) {
    (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
        .font: NSFont.monospacedSystemFont(ofSize: size, weight: .medium), .foregroundColor: color])
}
func pad(_ s: String, _ n: Int) -> String { s.padding(toLength: max(n, s.count), withPad: " ", startingAt: 0) }
func newSheet(_ w: Int, _ h: Int) -> (NSBitmapImageRep, NSGraphicsContext) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return (r, NSGraphicsContext(bitmapImageRep: r)!)
}

// ============================================================ LIVE (on her Mac)
if argv.first == "live" {
    func pump(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
    func stamp() -> String { let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f.string(from: Date()) }

    if argv.dropFirst().first == "mic" {
        let seconds = argv.count > 2 ? Double(argv[2]) ?? 8 : 8
        print("mic permission: \(AVCaptureDevice.authorizationStatus(for: .audio).rawValue) (0 not asked, 2 denied, 3 allowed)")
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            var answered = false
            AVCaptureDevice.requestAccess(for: .audio) { _ in answered = true }
            while !answered { pump(0.1) }
        }
        let engine = AVAudioEngine()
        let format = engine.inputNode.outputFormat(forBus: 0)
        print("input: \(Int(format.sampleRate)) Hz, \(format.channelCount) ch. Blow toward the laptop, talk, tap... (\(Int(seconds)) s)")
        let lock = NSLock()
        var detector = BlowDetector(sampleRate: format.sampleRate)
        var peakDb = -120.0, maxShare = 0.0, blows: [Double] = []
        engine.inputNode.installTap(onBus: 0, bufferSize: 4800, format: format) { buffer, _ in
            guard let ch = buffer.floatChannelData?[0] else { return }
            lock.lock(); defer { lock.unlock() }
            detector.feed(UnsafeBufferPointer(start: ch, count: Int(buffer.frameLength))) { blows.append($0) }
            peakDb = max(peakDb, detector.lastDb); maxShare = max(maxShare, detector.lastLowShare)
        }
        // Does opening the mic also open the OUTPUT? If so AudioWatch reads "sound playing" while the app listens.
        let audio = AudioWatch()
        audio.onSound = { on in print("\(stamp())  AudioWatch: sound \(on ? "PLAYING" : "stopped")") }
        audio.start()
        print("default output running before the mic opens: \(CoreAudioProps.isRunning(CoreAudioProps.defaultDevice(output: true)))")
        // the app's own path (its own engine, queue and auto-stop) beside this harness's level meter
        let mic = MicBlow()
        mic.onBlow = { print(String(format: "%@  MicBlow.onBlow %.2f", stamp(), $0)) }
        mic.listen(for: seconds)
        print("MicBlow listening: \(mic.listening)\(mic.listening ? "" : " (not: Bluetooth input, sound on the speakers or refused; see the log)")")
        do { try engine.start() } catch { print("could not start the mic: \(error)"); exit(1) }
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            pump(0.25)
            lock.lock()
            let threshold = max(detector.floorDb + BlowDetector.minRiseDb, BlowDetector.minLevelDb)
            print(String(format: "  %@  level %6.1f dBFS (peak)  low share %.2f  floor %6.1f  threshold %6.1f  out %@  %@", stamp(),
                         peakDb, maxShare, detector.floorDb, threshold,
                         CoreAudioProps.isRunning(CoreAudioProps.defaultDevice(output: true)) ? "running" : "idle",
                         blows.map { String(format: "BLOW %.2f", $0) }.joined(separator: " ")))
            peakDb = -120; maxShare = 0; blows = []
            lock.unlock()
        }
        engine.stop()
        pump(0.5)
        print("MicBlow stopped by itself: \(!mic.listening)")
        exit(0)
    }

    let seconds = argv.count > 1 ? Double(argv[1]) ?? 0 : 0
    // every output the Mac has, and what we would make of it
    var addr = CoreAudioProps.address(kAudioHardwarePropertyDevices)
    var size: UInt32 = 0
    AudioObjectGetPropertyDataSize(CoreAudioProps.system, &addr, 0, nil, &size)
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    AudioObjectGetPropertyData(CoreAudioProps.system, &addr, 0, nil, &size, &ids)
    print("outputs:")
    for id in ids {
        var s = CoreAudioProps.address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput)
        var n: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &s, 0, nil, &n) == noErr, n > 0 else { continue }
        let r = OutputRoute.read(id)
        let src = r.dataSource.map { "'" + (String(bytes: withUnsafeBytes(of: $0.bigEndian) { Array($0) }, encoding: .ascii) ?? "?") + "'" } ?? "-"
        print("  \(id == CoreAudioProps.defaultDevice(output: true) ? "* " : "  ")\(pad(r.name, 34)) \(pad(r.kind, 12)) source \(src)  -> \(r.isHeadphones ? "HEADPHONES" : "not headphones")")
    }
    let input = CoreAudioProps.defaultDevice(output: false)
    print("default input: \(OutputRoute.read(input).name) (\(OutputRoute.read(input).kind))")

    let audio = AudioWatch()
    audio.onHeadphones = { on, name in print("\(stamp())  headphones \(on ? "ON" : "off")  (\(name))") }
    audio.onSound = { on in print("\(stamp())  sound \(on ? "PLAYING" : "stopped")") }
    audio.start()
    print("\(stamp())  default output running right now: \(CoreAudioProps.isRunning(CoreAudioProps.defaultDevice(output: true))) (debounced value follows in 1.5 s if so)")

    // the camera: listeners as the app uses them, and a 1 s poll beside them to see whether the listener missed anything
    let camera = CameraWatch()
    var listenerSaw: [Bool] = [], pollSaw: [Bool] = []
    camera.onCamera = { on in listenerSaw.append(on); print("\(stamp())  camera \(on ? "ON" : "off")  (listener, \(camera.deviceCount) device(s))") }
    camera.start()
    var polled = CameraWatch.anyRunning(CameraWatch.videoDevices())
    pollSaw.append(polled)
    let poll = Timer(timeInterval: 1, repeats: true) { _ in
        let now = CameraWatch.anyRunning(CameraWatch.videoDevices())
        if now != polled { polled = now; pollSaw.append(now); print("\(stamp())  camera \(now ? "ON" : "off")  (poll)") }
    }
    RunLoop.main.add(poll, forMode: .common)
    if seconds > 0 { print("watching for \(Int(seconds)) s: plug or unplug headphones, play and pause something, open Photo Booth...") }
    pump(max(2, seconds))
    print("\nnow: headphones \(audio.headphonesOn ? "on" : "off") (\(audio.deviceName)), sound \(audio.soundPlaying ? "playing" : "not playing"), camera \(camera.cameraOn ? "on" : "off")")
    print("camera changes  listener: \(listenerSaw)  poll: \(pollSaw)  -> " +
          (listenerSaw == pollSaw ? "LISTENER SAW EVERYTHING THE POLL SAW" : "LISTENER MISSED CHANGES: set CameraWatch.pollOnly"))
    exit(0)
}

// ============================================================ TESTS
var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}

// ---- 1. which outputs are headphones
print("1. headphones or not (default output -> headphonesOn)")
let ispk = CoreAudioProps.fourCC("ispk"), hdpn = CoreAudioProps.fourCC("hdpn")
let routes: [(OutputRoute, Bool)] = [
    (OutputRoute(transport: kAudioDeviceTransportTypeBluetooth, name: "WH-CH720N", dataSource: nil), true),
    (OutputRoute(transport: kAudioDeviceTransportTypeBluetooth, name: "Loulou's WH-CH720N", dataSource: nil), true),
    (OutputRoute(transport: kAudioDeviceTransportTypeBluetoothLE, name: "AirPods Pro", dataSource: nil), true),
    (OutputRoute(transport: kAudioDeviceTransportTypeBluetooth, name: "JBL Charge 5 Speaker", dataSource: nil), false),
    (OutputRoute(transport: kAudioDeviceTransportTypeBluetooth, name: "Bose SoundLink Flex", dataSource: nil), false),
    (OutputRoute(transport: kAudioDeviceTransportTypeBluetooth, name: "Samsung Soundbar Q60", dataSource: nil), false),
    (OutputRoute(transport: kAudioDeviceTransportTypeBluetooth, name: "[LG] webOS TV", dataSource: nil), false),
    (OutputRoute(transport: kAudioDeviceTransportTypeBluetooth, name: "HomePod mini", dataSource: nil), false),
    (OutputRoute(transport: kAudioDeviceTransportTypeBluetooth, name: "Steve's Headset", dataSource: nil), true),
    (OutputRoute(transport: kAudioDeviceTransportTypeBuiltIn, name: "MacBook Pro Speakers", dataSource: ispk), false),
    (OutputRoute(transport: kAudioDeviceTransportTypeBuiltIn, name: "External Headphones", dataSource: hdpn), true),
    (OutputRoute(transport: kAudioDeviceTransportTypeBuiltIn, name: "External Headphones", dataSource: nil), true),
    (OutputRoute(transport: kAudioDeviceTransportTypeBuiltIn, name: "Built-in Output", dataSource: hdpn), true),
    (OutputRoute(transport: kAudioDeviceTransportTypeUSB, name: "USB Audio Headset", dataSource: nil), true),
    (OutputRoute(transport: kAudioDeviceTransportTypeUSB, name: "Scarlett 2i2 USB", dataSource: nil), false),
    (OutputRoute(transport: kAudioDeviceTransportTypeAirPlay, name: "Living Room", dataSource: nil), false),
    (OutputRoute(transport: kAudioDeviceTransportTypeHDMI, name: "LG UltraFine", dataSource: nil), false),
    (OutputRoute(transport: kAudioDeviceTransportTypeVirtual, name: "BlackHole 2ch", dataSource: nil), false),
    (OutputRoute(transport: 0, name: "?", dataSource: nil), false),
]
for (r, want) in routes {
    check("\(pad(r.name, 24)) \(pad(r.kind, 12))", r.isHeadphones == want, want ? "headphones" : "not headphones")
}

// ---- 2. the sound debouncer, in simulated time
print("\n2. sound playing: on after 1.5 s running, off after 3 s idle (simulated clock)")
final class World {
    var t = 0.0
    var queue: [(Double, () -> Void)] = []
    func schedule(_ d: TimeInterval, _ f: @escaping () -> Void) { queue.append((t + d, f)) }
    func run(to target: Double) {
        while let i = queue.indices.min(by: { queue[$0].0 < queue[$1].0 }), queue[i].0 <= target {
            let (when, f) = queue.remove(at: i); t = when; f()
        }
        t = target
    }
}
/// Feeds a script of (time, running) to a fresh debouncer and returns its published changes with their times.
func debounce(_ script: [(Double, Bool)], until end: Double) -> [(Double, Bool)] {
    let w = World(), d = Debouncer(onAfter: 1.5, offAfter: 3)
    d.schedule = { w.schedule($0, $1) }
    var out: [(Double, Bool)] = []
    d.onChange = { out.append((w.t, $0)) }
    for (t, r) in script { w.run(to: t); d.feed(r) }
    w.run(to: end)
    return out
}
func same(_ a: [(Double, Bool)], _ b: [(Double, Bool)]) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy { abs($0.0 - $1.0) < 1e-9 && $0.1 == $1.1 }
}
func show(_ a: [(Double, Bool)]) -> String { a.isEmpty ? "nothing" : a.map { String(format: "%@ at %.1f s", $0.1 ? "on" : "off", $0.0) }.joined(separator: ", ") }
let cases: [(String, [(Double, Bool)], Double, [(Double, Bool)])] = [
    ("a notification sound (0.8 s)", [(1, true), (1.8, false)], 10, []),
    ("a video, 20 s", [(1, true), (21, false)], 30, [(2.5, true), (24, false)]),
    ("exactly 1.5 s of sound", [(1, true), (2.5, false)], 10, [(2.5, true), (5.5, false)]),
    ("song, 2 s gap between tracks", [(0, true), (10, false), (12, true), (30, false)], 40, [(1.5, true), (33, false)]),
    ("flapping every 1 s", (0..<10).map { (Double($0), $0 % 2 == 0) }, 20, []),
    ("pause 3 s then resume", [(0, true), (10, false), (13, true)], 20, [(1.5, true), (13, false), (14.5, true)]),
    ("repeated true is not a restart", [(0, true), (1, true), (1.4, true)], 5, [(1.5, true)]),
]
for (name, script, end, want) in cases {
    let got = debounce(script, until: end)
    check(pad(name, 34), same(got, want), show(got))
}
do {   // reset() drops what was pending
    let w = World(), d = Debouncer(onAfter: 1.5, offAfter: 3)
    d.schedule = { w.schedule($0, $1) }
    var n = 0; d.onChange = { _ in n += 1 }
    d.feed(true); w.run(to: 1); d.reset(); w.run(to: 10)
    check("reset() cancels a pending change         ", n == 0 && !d.value, "\(n) change(s)")
}

// ---- 3. the blow detector on synthetic audio
print("\n3. blow detector on synthetic audio (48 kHz, 10 ms frames)")
struct Rng {
    var s: UInt64
    mutating func next() -> Double {   // uniform -1...1
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return Double(s >> 11) / Double(1 << 52) - 1
    }
}
func dbToAmp(_ db: Double) -> Double { pow(10, db / 20) }
func rms(_ x: ArraySlice<Float>) -> Double { sqrt(x.reduce(0) { $0 + Double($1 * $1) } / Double(max(1, x.count))) }
func onePole(_ x: inout [Float], _ fc: Double, _ sr: Double) {
    let a = Float(1 - exp(-2 * Double.pi * fc / sr)); var y: Float = 0
    for i in x.indices { y += a * (x[i] - y); x[i] = y }
}
/// `seconds` of noise low-passed twice at `fc` (fc 0 = white), scaled to `db` dBFS RMS.
func noise(_ seconds: Double, _ db: Double, lowpass fc: Double, sr: Double, seed: UInt64) -> [Float] {
    var r = Rng(s: seed), x = (0..<Int(seconds * sr)).map { _ in Float(r.next()) }
    if fc > 0 { onePole(&x, fc, sr); onePole(&x, fc, sr) }
    let g = Float(dbToAmp(db) / max(1e-12, rms(x[...])))
    return x.map { $0 * g }
}
/// A voiced sound: harmonics of f0 (gliding to f1) with formant peaks, scaled to `db` dBFS RMS.
func voiced(_ seconds: Double, _ db: Double, f0: Double, f1: Double? = nil, formants: [Double], sr: Double, envelope: Bool) -> [Float] {
    let n = Int(seconds * sr); var x = [Float](repeating: 0, count: n); var phase = [Double](repeating: 0, count: 40)
    for i in 0..<n {
        let f = f0 + ((f1 ?? f0) - f0) * Double(i) / Double(n)
        var v = 0.0
        for k in 1..<40 where Double(k) * f < 4000 {
            var a = 1 / Double(k)
            for F in formants { a += 1.5 / Double(k) * exp(-pow((Double(k) * f - F) / 150, 2)) }
            phase[k] += 2 * Double.pi * Double(k) * f / sr
            v += a * sin(phase[k])
        }
        let env = envelope ? sin(Double.pi * Double(i) / Double(n)) : 1
        x[i] = Float(v * env)
    }
    let g = Float(dbToAmp(db) / max(1e-12, rms(x[...])))
    return x.map { $0 * g }
}
func click(_ peakDb: Double, sr: Double, seed: UInt64) -> [Float] {
    var r = Rng(s: seed); let n = Int(0.005 * sr)
    return (0..<n).map { i in Float(r.next() * dbToAmp(peakDb) * exp(-Double(i) / (0.001 * sr))) }
}

struct Scenario {
    let name: String
    let seconds: Double
    let want: ClosedRange<Int>
    let note: String
    var info = false   // documented behaviour, not a pass/fail check
    let events: (Double) -> [(Double, [Float])]   // (start time, samples) mixed over a quiet room
}
func render(_ sc: Scenario, sr: Double) -> [Float] {
    var x = noise(sc.seconds, -65, lowpass: 0, sr: sr, seed: 7)   // a quiet room
    for (t, ev) in sc.events(sr) {
        let s = Int(t * sr)
        for i in ev.indices where s + i < x.count { x[s + i] += ev[i] }
    }
    return x
}
struct Trace { var db: [Double] = [], share: [Double] = [], threshold: [Double] = [], fires: [(Double, Double)] = [] }
/// Runs the detector over the signal in chunks of `chunk` samples; records each frame when chunk == one frame.
func detect(_ x: [Float], sr: Double, chunk: Int) -> Trace {
    var d = BlowDetector(sampleRate: sr), tr = Trace(), pos = 0
    x.withUnsafeBufferPointer { buf in
        while pos < x.count {
            let n = min(chunk, x.count - pos)
            d.feed(UnsafeBufferPointer(rebasing: buf[pos..<pos + n])) { tr.fires.append((Double(pos + n) / sr, $0)) }
            pos += n
            tr.db.append(d.lastDb); tr.share.append(d.lastLowShare)
            tr.threshold.append(max(d.floorDb + BlowDetector.minRiseDb, BlowDetector.minLevelDb))
        }
    }
    return tr
}

typealias Events = (Double) -> [(Double, [Float])]
func blow(_ t: Double, _ seconds: Double, _ db: Double) -> Events {
    { sr in [(t, noise(seconds, db, lowpass: 300, sr: sr, seed: 11))] }
}
func speechBursts(_ sr: Double) -> [(Double, [Float])] {
    (0..<7).map { (i: Int) -> (Double, [Float]) in
        let formants: [Double] = i % 2 == 0 ? [700, 1200] : [300, 800]
        return (0.6 + Double(i) * 0.3, voiced(0.18, -22, f0: 170 + Double(i % 3) * 15, formants: formants, sr: sr, envelope: true))
    }
}
func connectedSpeech(_ sr: Double) -> [(Double, [Float])] {
    [(0.5, voiced(0.5, -22, f0: 180, f1: 200, formants: [700, 1200], sr: sr, envelope: false)),
     (1.0, voiced(0.5, -22, f0: 200, f1: 150, formants: [300, 800], sr: sr, envelope: false)),
     (1.5, voiced(0.5, -22, f0: 150, f1: 170, formants: [400, 2000], sr: sr, envelope: false))]
}
func typing(_ sr: Double) -> [(Double, [Float])] {
    (0..<18).map { (i: Int) -> (Double, [Float]) in (0.4 + Double(i) * 0.13 + Double(i % 3) * 0.02, click(-10, sr: sr, seed: UInt64(20 + i))) }
}
var scenarios: [Scenario] = []
func add(_ name: String, _ seconds: Double, _ want: ClosedRange<Int>, _ note: String, info: Bool = false, _ events: @escaping Events) {
    scenarios.append(Scenario(name: name, seconds: seconds, want: want, note: note, info: info, events: events))
}
add("blow: 0.6 s, -20 dBFS, ~300 Hz", 2, 1...1, "the reference blow", blow(0.6, 0.6, -20))
add("soft blow: 0.6 s, -30 dBFS", 2, 1...1, "", blow(0.6, 0.6, -30))
add("strong blow: 1 s, -8 dBFS", 2, 1...1, "", blow(0.6, 1.0, -8))
add("blow as the mic opens (t=0)", 2, 1...1, "floor capped at -36", blow(0, 0.8, -20))
add("blow over a fan (-40 dBFS)", 3, 1...1, "") { sr in
    [(0, noise(3, -40, lowpass: 0, sr: sr, seed: 3)), (1.2, noise(0.6, -20, lowpass: 300, sr: sr, seed: 11))] }
add("long blow: 3 s", 4, 2...2, "once per 1.5 s", blow(0.5, 3, -20))
add("two puffs 0.8 s apart", 3, 1...1, "rate limit") { sr in
    [(0.5, noise(0.4, -20, lowpass: 300, sr: sr, seed: 11)), (1.3, noise(0.4, -20, lowpass: 300, sr: sr, seed: 12))] }
add("two blows 2 s apart", 4, 2...2, "") { sr in
    [(0.5, noise(0.5, -20, lowpass: 300, sr: sr, seed: 11)), (2.5, noise(0.5, -20, lowpass: 300, sr: sr, seed: 12))] }
add("short puff: 0.15 s", 2, 0...0, "too short", blow(0.6, 0.15, -15))
add("faint breath: -46 dBFS", 2, 0...0, "too quiet", blow(0.6, 0.8, -46))
add("speech-like bursts (syllables)", 3, 0...0, "short + not low", speechBursts)
add("connected speech 1.5 s", 2.5, 0...0, "not low enough", connectedSpeech)
add("a click (5 ms, -3 dBFS peak)", 1.5, 0...0, "too short") { sr in [(0.7, click(-3, sr: sr, seed: 5))] }
add("typing (clicks every ~130 ms)", 3, 0...0, "", typing)
add("a tap on the palm rest (thump)", 1.5, 0...0, "low but short") { sr in [(0.7, noise(0.06, -12, lowpass: 120, sr: sr, seed: 9))] }
add("quiet room", 3, 0...0, "") { _ in [] }
add("steady fan, -40 dBFS", 3, 0...0, "broadband") { sr in [(0, noise(3, -40, lowpass: 0, sr: sr, seed: 3))] }
add("steady low rumble (AC), -35 dBFS", 3, 0...0, "under the floor") { sr in [(0, noise(3, -35, lowpass: 120, sr: sr, seed: 4))] }
add("a hummed 'mmm', 1 s, -22 dBFS", 2, 0...1, "may count: harmless", info: true) { sr in
    [(0.5, voiced(1, -22, f0: 120, formants: [], sr: sr, envelope: false))] }
add("music with a bass line, -25 dBFS", 3, 0...2, "counts: MicBlow does not listen while the speakers play", info: true) { sr in
    [(0.3, voiced(2.5, -25, f0: 55, f1: 82, formants: [], sr: sr, envelope: false)),
     (0.3, voiced(2.5, -31, f0: 220, f1: 330, formants: [900, 2500], sr: sr, envelope: false))] }

let sr = 48_000.0, frame = Int(sr * BlowDetector.frameSeconds)
var traces: [Trace] = []
for sc in scenarios {
    let x = render(sc, sr: sr)
    let tr = detect(x, sr: sr, chunk: frame)
    traces.append(tr)
    let fires = tr.fires.map { String(format: "%.2f s (%.2f)", $0.0, $0.1) }.joined(separator: ", ")
    let want = sc.want.lowerBound == sc.want.upperBound ? "\(sc.want.lowerBound)" : "\(sc.want.lowerBound)-\(sc.want.upperBound)"
    let name = "\(pad(sc.name, 36)) want \(want) got \(tr.fires.count)\(fires.isEmpty ? "" : "  at " + fires)"
    if sc.info { print("  info \(name)  [\(sc.note)]") } else { check(name, sc.want.contains(tr.fires.count), sc.note.isEmpty ? "" : "[\(sc.note)]") }
}

print("\n   details")
let ref = traces[0]
check("reference blow fires 0.25-0.35 s after it starts", ref.fires.count == 1 && (0.85...0.95).contains(ref.fires[0].0),
      String(format: "at %.2f s (blow starts 0.60)", ref.fires.first?.0 ?? -1))
let strengths = [traces[1], traces[0], traces[2]].map { $0.fires.first?.1 ?? -1 }
check("strength grows with loudness (-30 < -20 < -8 dBFS)", strengths[0] < strengths[1] && strengths[1] < strengths[2],
      strengths.map { String(format: "%.2f", $0) }.joined(separator: " < "))
let long = traces[5].fires
check("the long blow's two fires are >= 1.5 s apart", long.count == 2 && long[1].0 - long[0].0 >= 1.5 - 1e-9,
      long.count == 2 ? String(format: "%.2f s apart", long[1].0 - long[0].0) : "")
let blowShare = { () -> Double in
    let x = noise(0.6, -20, lowpass: 300, sr: sr, seed: 11)
    var lp: Float = 0; let a = Float(1 - exp(-2 * Double.pi * BlowDetector.lowCutoffHz / sr)); var all = 0.0, low = 0.0
    for v in x { lp += a * (v - lp); all += Double(v * v); low += Double(lp * lp) }
    return low / all
}()
check("synthetic blow's low share clears the bar", blowShare >= BlowDetector.minLowShare,
      String(format: "%.2f >= %.2f", blowShare, BlowDetector.minLowShare))
// the chunk size the audio thread happens to deliver must not matter
let refSignal = render(scenarios[5], sr: sr)
let byChunk = [1, 480, 1000, 1024, 4800].map { c in detect(refSignal, sr: sr, chunk: c).fires.map { ($0.1 * 1000).rounded() } }
check("same answer for chunks of 1/480/1000/1024/4800 samples", byChunk.allSatisfy { $0 == byChunk[0] }, "\(byChunk[0].count) fires each")
// another sample rate (a USB mic at 44.1 kHz)
let at441 = scenarios.prefix(1) + scenarios.filter { $0.name.hasPrefix("speech") || $0.name.hasPrefix("steady") }
let ok441 = at441.allSatisfy { sc in sc.want.contains(detect(render(sc, sr: 44_100), sr: 44_100, chunk: 4410).fires.count) }
check("same verdicts at 44.1 kHz (blow, speech, fan, rumble)", ok441)
// cost on the audio thread
do {
    let x = render(scenarios[0], sr: sr)
    let t0 = Date()
    for _ in 0..<20 { _ = detect(x, sr: sr, chunk: 4800) }
    let perSecond = Date().timeIntervalSince(t0) / 20 / scenarios[0].seconds
    check("cheap: well under 1% of a core while listening", perSecond < 0.01, String(format: "%.3f%% of a core", perSecond * 100))
}

// ---- the chart: each scenario's level per 10 ms frame, the threshold, the low share and the fires
do {
    let pxPerSec: CGFloat = 220, rowH: CGFloat = 92, left: CGFloat = 300, maxSec = scenarios.map(\.seconds).max()!
    let W = Int(left + CGFloat(maxSec) * pxPerSec + 20), H = Int(CGFloat(scenarios.count) * rowH + 50)
    let (rep, g) = newSheet(W, H)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.05, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    label("BlowDetector on synthetic audio: level per 10 ms frame (white, -80..0 dBFS), threshold (amber),", 12, CGFloat(H) - 22)
    label("low-frequency share (blue, 0..1; the bar at 0.65 is the cut), detected blows (red)", 12, CGFloat(H) - 40)
    for (i, sc) in scenarios.enumerated() {
        let tr = traces[i]
        let y0 = CGFloat(H) - 50 - CGFloat(i + 1) * rowH + 8, h = rowH - 16
        let ok = sc.want.contains(tr.fires.count)
        label(sc.name, 12, y0 + h - 16, size: 11)
        label("want \(sc.want.lowerBound == sc.want.upperBound ? "\(sc.want.lowerBound)" : "0-1"), got \(tr.fires.count)", 12, y0 + h - 34, size: 11,
              color: sc.info ? NSColor(white: 0.6, alpha: 1) : ok ? NSColor.systemGreen : NSColor.systemRed)
        if !sc.note.isEmpty { label(sc.note, 12, y0 + h - 52, size: 10, color: NSColor(white: 0.55, alpha: 1)) }
        NSColor(white: 0.11, alpha: 1).setFill()
        NSRect(x: left, y: y0, width: CGFloat(sc.seconds) * pxPerSec, height: h).fill()
        let x = { (f: Int) -> CGFloat in left + CGFloat(Double(f) * BlowDetector.frameSeconds) * pxPerSec }
        let yDb = { (db: Double) -> CGFloat in y0 + h * CGFloat((max(-80, min(0, db)) + 80) / 80) }
        // low share, as thin bars along the bottom third, only on frames above the threshold
        for f in tr.share.indices where tr.db[f] >= tr.threshold[f] {
            NSColor.systemBlue.withAlphaComponent(0.8).setFill()
            NSRect(x: x(f), y: y0, width: max(1, pxPerSec * 0.01), height: h * 0.35 * CGFloat(tr.share[f])).fill()
        }
        NSColor.systemBlue.withAlphaComponent(0.5).setFill()
        NSRect(x: left, y: y0 + h * 0.35 * CGFloat(BlowDetector.minLowShare), width: CGFloat(sc.seconds) * pxPerSec, height: 1).fill()
        for (vals, color, width) in [(tr.threshold, NSColor.systemOrange, CGFloat(1.5)), (tr.db, NSColor.white, CGFloat(1))] {
            let p = NSBezierPath(); p.lineWidth = width
            for f in vals.indices { let pt = NSPoint(x: x(f), y: yDb(vals[f])); f == 0 ? p.move(to: pt) : p.line(to: pt) }
            color.setStroke(); p.stroke()
        }
        for (t, s) in tr.fires {
            NSColor.systemRed.setFill()
            NSRect(x: left + CGFloat(t) * pxPerSec - 1.5, y: y0, width: 3, height: h).fill()
            label(String(format: "%.2f", s), left + CGFloat(t) * pxPerSec + 4, y0 + h - 14, size: 10, color: .systemRed)
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
}

print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote \(outPath)")
exit(failures == 0 ? 0 : 1)
