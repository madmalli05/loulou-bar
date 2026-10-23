import Cocoa
import AVFoundation
import CoreAudio
import os

// ===========================================================================
// The piano's sound, made in code (no samples). Each note is a handful of harmonics, a little stretched like a real
// string's, struck by a quick hammer (a 3 ms rise and a few ms of soft thump) and dying away exponentially over about
// 1.5 s, the high harmonics first, so a note starts bright and mellows. 16 voices; a 17th note takes the oldest.
//
//   PianoVoices  the voices and the mix. render() is all the audio thread ever calls: no allocation, no waiting on a
//                lock (it only TRIES the inbox's lock, a busy main thread delays a note by one buffer at worst).
//                Offline it is the harness's instrument: the same code, rendered into a buffer.
//   PianoSynth   the AVAudioEngine around it: started when the piano opens, stopped when it pauses or closes (no
//                audio engine runs otherwise). Every engine call happens on its own queue. No output device, a refused
//                start or an output that changes under it (headphones) never crash: the piano goes quiet, or rebuilds.
//
// Level: one note peaks about -12 dBFS, a big chord is held under -6 dBFS by a limiter; the system volume applies as
// for any app.
// ===========================================================================

final class PianoVoices {

    static let maxVoices = 16
    static let maxPartials = 10
    static let inboxCapacity = 256
    static let scheduleCapacity = 512
    /// How long a voice lasts, the fade at its end, and the hammer's rise.
    static let noteSeconds = 1.6
    static let releaseSeconds = 0.2
    static let attackSeconds = 0.003
    /// A single full-velocity note peaks about here (-12 dBFS); the limiter keeps any mix under the ceiling (-6 dBFS).
    static let level: Float = 0.25
    static let ceiling: Float = 0.5
    /// A note that arrives this late (the engine was still starting) is dropped rather than played out of time.
    static let tooLate = 0.25

    enum Kind: UInt8 { case note, cancel }
    struct Event {
        var kind: Kind
        var midi: Int32 = 0
        var velocity: Float = 0
        /// When it should sound, in host seconds (CACurrentMediaTime).
        var at: Double = 0
        /// How long the key is held, in seconds (0: it rings out, as when she taps). The damper then ends it in 0.2 s.
        var length: Double = 0
    }

    /// The clock the events' times are on. The harness renders offline on its own.
    var hostNow: () -> Double = { CACurrentMediaTime() }
    private(set) var sampleRate: Double

    // main thread -> audio thread
    private let lock: UnsafeMutablePointer<os_unfair_lock>
    private let inbox: UnsafeMutablePointer<Event>
    private var inboxCount = 0

    // audio thread only: notes waiting for their sample, the voices, the output stage
    private let pendingSample: UnsafeMutablePointer<Int64>
    private let pendingMidi: UnsafeMutablePointer<Int32>
    private let pendingVelocity: UnsafeMutablePointer<Float>
    private let pendingLength: UnsafeMutablePointer<Double>
    private var pendingCount = 0

    private struct Voice {
        var active = false
        var midi: Int32 = 0
        var age = 0                 // samples since it started
        var length = 0              // samples it lasts
        var wait = 0                // samples to stay silent at the start of the current buffer
        var partials = 0
        var gain: Float = 0
        var thump: Float = 0        // the hammer's noise: its level now, how fast it dies, a one-pole low-pass
        var thumpDecay: Float = 0
        var thumpCut: Float = 0
        var thumpState: Float = 0
        var started: Int64 = 0
    }
    private let voices: UnsafeMutablePointer<Voice>
    // per voice x partial: a rotating phasor (cos, sin), its step, its amplitude and per-sample decay
    private let pc: UnsafeMutablePointer<Float>
    private let ps: UnsafeMutablePointer<Float>
    private let stepC: UnsafeMutablePointer<Float>
    private let stepS: UnsafeMutablePointer<Float>
    private let amp: UnsafeMutablePointer<Float>
    private let decay: UnsafeMutablePointer<Float>

    private var clock: Int64 = 0
    private var noiseSeed: UInt32 = 0x2545F491
    private var dcIn: Float = 0, dcOut: Float = 0
    private var limitEnv: Float = 0
    private var limitRelease: Float = 0.9999

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        lock = .allocate(capacity: 1); lock.initialize(to: os_unfair_lock())
        inbox = .allocate(capacity: Self.inboxCapacity)
        pendingSample = .allocate(capacity: Self.scheduleCapacity)
        pendingMidi = .allocate(capacity: Self.scheduleCapacity)
        pendingVelocity = .allocate(capacity: Self.scheduleCapacity)
        pendingLength = .allocate(capacity: Self.scheduleCapacity)
        voices = .allocate(capacity: Self.maxVoices); voices.initialize(repeating: Voice(), count: Self.maxVoices)
        let n = Self.maxVoices * Self.maxPartials
        pc = .allocate(capacity: n); pc.initialize(repeating: 1, count: n)
        ps = .allocate(capacity: n); ps.initialize(repeating: 0, count: n)
        stepC = .allocate(capacity: n); stepC.initialize(repeating: 1, count: n)
        stepS = .allocate(capacity: n); stepS.initialize(repeating: 0, count: n)
        amp = .allocate(capacity: n); amp.initialize(repeating: 0, count: n)
        decay = .allocate(capacity: n); decay.initialize(repeating: 0, count: n)
        reset(sampleRate: sampleRate)
    }

    deinit {
        lock.deinitialize(count: 1); lock.deallocate()
        inbox.deallocate()
        pendingSample.deallocate(); pendingMidi.deallocate(); pendingVelocity.deallocate(); pendingLength.deallocate()
        voices.deinitialize(count: Self.maxVoices); voices.deallocate()
        for p in [pc, ps, stepC, stepS, amp, decay] { p.deallocate() }
    }

    /// Silence, a fresh clock, maybe a new sample rate. Only while nothing renders (before the engine starts). Notes
    /// already in the inbox stay: a tap made while the engine was starting still sounds (unless it is too late).
    func reset(sampleRate sr: Double) {
        os_unfair_lock_lock(lock)
        sampleRate = sr
        clock = 0
        pendingCount = 0
        for v in 0..<Self.maxVoices { voices[v] = Voice() }
        dcIn = 0; dcOut = 0; limitEnv = 0
        limitRelease = Float(exp(-1 / (0.15 * sr)))
        os_unfair_lock_unlock(lock)
    }

    // MARK: Main thread

    func post(_ events: [Event]) {
        guard !events.isEmpty else { return }
        os_unfair_lock_lock(lock)
        for e in events where inboxCount < Self.inboxCapacity {
            inbox[inboxCount] = e
            inboxCount += 1
        }
        os_unfair_lock_unlock(lock)
    }

    // MARK: Audio thread

    /// Voices sounding now (the harness reads it between renders).
    var activeVoices: Int { (0..<Self.maxVoices).reduce(0) { $0 + (voices[$1].active ? 1 : 0) } }

    /// Fills `out` with the next `n` mono samples.
    func render(_ out: UnsafeMutablePointer<Float>, frames n: Int) {
        if os_unfair_lock_trylock(lock) {
            drainInbox()
            os_unfair_lock_unlock(lock)
        }
        for i in 0..<n { out[i] = 0 }

        // notes due in this buffer start at their own sample
        let end = clock + Int64(n)
        var k = 0
        while k < pendingCount {
            if pendingSample[k] < end {
                start(midi: pendingMidi[k], velocity: pendingVelocity[k], held: pendingLength[k],
                      wait: Int(max(0, pendingSample[k] - clock)))
                pendingCount -= 1
                pendingSample[k] = pendingSample[pendingCount]
                pendingMidi[k] = pendingMidi[pendingCount]
                pendingVelocity[k] = pendingVelocity[pendingCount]
                pendingLength[k] = pendingLength[pendingCount]
            } else {
                k += 1
            }
        }

        for v in 0..<Self.maxVoices where voices[v].active { renderVoice(v, into: out, frames: n) }

        // the output stage: a DC blocker, then a limiter that holds the mix under the ceiling
        let ceiling = Self.ceiling
        for i in 0..<n {
            let x = out[i]
            let y = x - dcIn + 0.999 * dcOut
            dcIn = x; dcOut = y
            limitEnv = max(abs(y), limitEnv * limitRelease)
            let g: Float = limitEnv > ceiling ? ceiling / limitEnv : 1
            out[i] = max(-0.99, min(0.99, y * g))
        }
        clock = end
    }

    private func drainInbox() {
        guard inboxCount > 0 else { return }
        let now = hostNow()
        for i in 0..<inboxCount {
            let e = inbox[i]
            switch e.kind {
            case .cancel:
                pendingCount = 0
            case .note:
                let delay = e.at - now
                guard delay > -Self.tooLate, pendingCount < Self.scheduleCapacity else { continue }
                pendingSample[pendingCount] = clock + Int64(max(0, delay) * sampleRate)
                pendingMidi[pendingCount] = e.midi
                pendingVelocity[pendingCount] = e.velocity
                pendingLength[pendingCount] = e.length
                pendingCount += 1
            }
        }
        inboxCount = 0
    }

    /// The tone: partial n at n * f0 * sqrt(1 + B n^2) (a string's stretch), louder low partials, softer and fewer when
    /// played softly or high up; each partial dies faster than the one below it.
    private static let spectrum: [Float] = [1.0, 0.62, 0.40, 0.25, 0.19, 0.11, 0.07, 0.055, 0.04, 0.03]

    private func start(midi: Int32, velocity vel: Float, held: Double, wait: Int) {
        // a free voice, else the oldest (by then it is nearly silent)
        var v = -1
        var oldest = Int64.max
        for i in 0..<Self.maxVoices {
            if !voices[i].active { v = i; break }
            if voices[i].started < oldest { oldest = voices[i].started; v = i }
        }
        guard v >= 0 else { return }
        let sr = sampleRate
        let f0 = 440 * pow(2, (Double(midi) - 69) / 12)
        let tau = min(0.95, max(0.28, 0.6 * pow(261.63 / f0, 0.4)))     // C4 ~0.6 s, C6 ~0.34 s
        let velocity = max(0.05, min(1, vel))
        let bright = 0.55 + 0.45 * Double(velocity)
        let base = v * Self.maxPartials
        var count = 0
        var sum: Float = 0
        for p in 1...Self.maxPartials {
            let n = Double(p)
            let f = n * f0 * (1 + 0.0004 * n * n).squareRoot()
            if f > min(9000, 0.45 * sr) { break }
            let a = Float(Double(Self.spectrum[p - 1]) * pow(bright, n - 1) * exp(-(f - f0) / 7000))
            let w = 2 * Double.pi * f / sr
            pc[base + count] = 1
            ps[base + count] = 0
            stepC[base + count] = Float(cos(w))
            stepS[base + count] = Float(sin(w))
            amp[base + count] = a
            decay[base + count] = Float(exp(-1 / (tau / (1 + 0.55 * (n - 1)) * sr)))
            sum += a
            count += 1
        }
        var voice = Voice()
        voice.active = count > 0
        voice.midi = midi
        let rings = held > 0 ? min(Self.noteSeconds, max(0.3, held + Self.releaseSeconds)) : Self.noteSeconds
        voice.length = Int(rings * sr)
        voice.wait = wait
        voice.partials = count
        voice.gain = Self.level * velocity / max(sum, 0.001) * 1.55
        voice.thump = 0.5 * velocity
        voice.thumpDecay = Float(exp(-1 / (0.0045 * sr)))
        voice.thumpCut = Float(1 - exp(-2 * Double.pi * min(4500, 2.5 * f0 + 900) / sr))
        voice.started = clock + Int64(wait)
        voices[v] = voice
    }

    private func renderVoice(_ v: Int, into out: UnsafeMutablePointer<Float>, frames n: Int) {
        var voice = voices[v]
        let base = v * Self.maxPartials
        let attack = max(1, Int(Self.attackSeconds * sampleRate))
        let release = max(1, Int(Self.releaseSeconds * sampleRate))
        var i = voice.wait
        voice.wait = 0
        while i < n {
            var s: Float = 0
            for p in base..<(base + voice.partials) {
                s += amp[p] * ps[p]
                let c = pc[p] * stepC[p] - ps[p] * stepS[p]
                ps[p] = pc[p] * stepS[p] + ps[p] * stepC[p]
                pc[p] = c
                amp[p] *= decay[p]
            }
            var env: Float = 1
            if voice.age < attack { env = 0.5 - 0.5 * cos(Float.pi * Float(voice.age) / Float(attack)) }
            let left = voice.length - voice.age
            if left < release { env *= Float(left) / Float(release) }
            // the hammer: a short burst of soft (low-passed) noise
            var thump: Float = 0
            if voice.thump > 0.0005 {
                noiseSeed ^= noiseSeed << 13; noiseSeed ^= noiseSeed >> 17; noiseSeed ^= noiseSeed << 5
                let white = Float(Int32(bitPattern: noiseSeed)) / Float(Int32.max)
                voice.thumpState += voice.thumpCut * (white - voice.thumpState)
                thump = voice.thumpState * voice.thump
                voice.thump *= voice.thumpDecay
            }
            out[i] += voice.gain * (env * s + thump * env)
            voice.age += 1
            if voice.age >= voice.length { voice.active = false; break }
            i += 1
        }
        // keep the phasors on the unit circle (float rounding would slowly change their size)
        for p in base..<(base + voice.partials) {
            let r = 1 / (pc[p] * pc[p] + ps[p] * ps[p]).squareRoot()
            pc[p] *= r; ps[p] *= r
        }
        voices[v] = voice
    }
}

// ===========================================================================
// PianoSynth: the engine around the voices.
// ===========================================================================

final class PianoSynth {

    let voices = PianoVoices(sampleRate: 48_000)
    /// Worth a log line: no output, a refused start, a rebuild after the output changed. Called on the main thread.
    var onEvent: ((String) -> Void)?
    /// Off: no audio engine is ever made (the harness's offline checks).
    var engineAllowed = true
    /// Is there a sound output at all? (The harness pretends there is none.)
    var outputAvailable: () -> Bool = { CoreAudioProps.defaultDevice(output: true) != kAudioObjectUnknown }
    /// The piano is open: notes are taken and the engine runs (or is starting).
    private(set) var wanted = false
    /// Notes handed to the voices since the piano opened (the harness counts them).
    private(set) var notesPosted = 0
    /// From render to the speaker, about: the demo's lights wait this long so they land with the sound. Main thread.
    private(set) var latency: Double = 0.015

    private let queue = DispatchQueue(label: "ca.loulou.piano.sound", qos: .userInteractive)
    private var engine: AVAudioEngine?               // queue only
    private var observer: NSObjectProtocol?          // queue only

    /// The piano opened: the engine starts (on its queue; a note played meanwhile sounds as soon as it runs).
    func start() {
        guard !wanted else { return }
        wanted = true
        notesPosted = 0
        guard engineAllowed else { return }
        queue.async { [self] in build() }
    }

    /// The piano paused or closed: the engine stops and is let go.
    func stop() {
        guard wanted else { return }
        wanted = false
        guard engineAllowed else { return }
        voices.post([PianoVoices.Event(kind: .cancel)])
        queue.async { [self] in teardown() }
    }

    /// Waits until the engine's queue has done what was asked of it (the harness).
    func settle() { queue.sync {} }

    /// An engine exists and runs.
    var isRunning: Bool { queue.sync { engine?.isRunning ?? false } }

    /// A note now.
    func play(_ midi: Int, velocity: Float) {
        guard wanted else { return }
        notesPosted += 1
        voices.post([PianoVoices.Event(kind: .note, midi: Int32(midi), velocity: velocity, at: CACurrentMediaTime())])
    }

    /// Notes at their times, in seconds from now, sample-accurate relative to each other (the demos), each held for
    /// its length.
    func schedule(_ notes: [(midi: Int, velocity: Float, after: Double, length: Double)]) {
        guard wanted else { return }
        notesPosted += notes.count
        let now = CACurrentMediaTime()
        voices.post(notes.map { PianoVoices.Event(kind: .note, midi: Int32($0.midi), velocity: $0.velocity, at: now + $0.after,
                                                  length: $0.length) })
    }

    /// Notes scheduled and not yet sounding are dropped (the ones sounding ring on).
    func cancelScheduled() {
        voices.post([PianoVoices.Event(kind: .cancel)])
    }

    // MARK: The engine (queue only)

    private func build() {
        guard engine == nil else { return }
        guard outputAvailable() else { return report("no sound: no output device") }
        let e = AVAudioEngine()
        let hw = e.outputNode.outputFormat(forBus: 0)
        guard hw.sampleRate > 0, hw.channelCount > 0,
              let format = AVAudioFormat(standardFormatWithSampleRate: hw.sampleRate, channels: 1) else {
            return report("no sound: the output has no format")
        }
        voices.reset(sampleRate: hw.sampleRate)
        let v = voices
        let node = AVAudioSourceNode(format: format) { _, _, frameCount, list -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            guard buffers.count > 0, let first = buffers[0].mData else { return noErr }
            let n = Int(frameCount)
            v.render(first.assumingMemoryBound(to: Float.self), frames: n)
            if buffers.count > 1 {
                for b in 1..<buffers.count { if let d = buffers[b].mData { memcpy(d, first, n * MemoryLayout<Float>.size) } }
            }
            return noErr
        }
        e.attach(node)
        if #available(macOS 27.0, *) {
            // the throwing form (macOS 27): a format the output refuses is an error here, not an exception
            do { try e.connectNode(node, to: e.mainMixerNode, format: format) } catch {
                return report("no sound: the output refused the format (\(error.localizedDescription))")
            }
        } else {
            e.connect(node, to: e.mainMixerNode, format: format)
        }
        e.prepare()
        do {
            try e.start()
        } catch {
            e.stop()
            return report("no sound: the engine would not start (\(error.localizedDescription))")
        }
        engine = e
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: e, queue: nil) {
            [weak self] _ in self?.queue.async { self?.outputChanged(e) }
        }
        let lat = e.outputNode.presentationLatency + 512 / hw.sampleRate
        DispatchQueue.main.async { [weak self] in self?.latency = min(0.2, max(0, lat)) }
    }

    private func teardown() {
        if let o = observer { NotificationCenter.default.removeObserver(o); observer = nil }
        engine?.stop()
        engine = nil
    }

    /// The output changed under the engine (headphones in or out): AVAudioEngine stops itself; build it again.
    private func outputChanged(_ e: AVAudioEngine) {
        guard engine === e else { return }
        teardown()
        build()
        report(engine != nil ? "sound output changed, engine rebuilt" : "sound output changed, no sound now")
    }

    private func report(_ s: String) {
        DispatchQueue.main.async { [weak self] in self?.onEvent?(s) }
    }
}
