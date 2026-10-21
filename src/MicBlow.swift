import AVFoundation
import CoreAudio
import Foundation

// ===========================================================================
// MicBlow: she blows toward the laptop and the mug's steam is blown away.
//
// The microphone is on ONLY while listen(for:) asks for it, then it stops by
// itself. Nothing is recorded or stored: each buffer is reduced to two numbers
// (loudness, how much of it is low-frequency) and dropped. macOS shows its
// orange mic dot for as long as we listen, so keep the windows short (a few
// seconds, when the mug invites it).
//
// Blowing on a MacBook mic is wind noise: loud, broadband, mostly low rumble,
// lasting a breath. Speech comes in syllables with gaps and most of its energy
// higher up; a tap or a click lasts a few ms; a fan is steady and sets the
// noise floor. BlowDetector is the pure part, tested on synthetic audio by
// tools/preview/signals_audio.swift.
// ===========================================================================

struct BlowDetector {
    static let frameSeconds = 0.01
    /// The noise floor is measured over the first 300 ms...
    static let calibrateSeconds = 0.3
    /// ...but never above this, so a blow already going when the mic opens still counts (a steady
    /// rumble louder than this is rare; its peaks would then have to pass -24 dBFS for a quarter second).
    static let floorCapDb = -36.0
    /// Loud: this far above the floor, and never quieter than minLevelDb.
    static let minRiseDb = 12.0
    static let minLevelDb = -38.0
    /// Low: this share of the run's energy below ~300 Hz (one-pole low-pass). Wind is ~0.75-0.95;
    /// vowels 0.4-0.6, a fan ~0.15, keyboard clicks less.
    static let lowCutoffHz = 300.0
    static let minLowShare = 0.65
    /// Long: a breath, not a syllable. Gaps up to 40 ms (turbulence) do not break it.
    static let minSeconds = 0.25
    static let gapSeconds = 0.04
    static let rateLimitSeconds = 1.5

    let sampleRate: Double
    private(set) var floorDb = floorCapDb
    /// The latest frame, for the live calibration mode of the harness.
    private(set) var lastDb = -120.0
    private(set) var lastLowShare = 0.0

    private let frameLength: Int
    private let lowAlpha: Float
    private var lp: Float = 0
    private var inFrame = 0
    private var frameAll = 0.0, frameLow = 0.0
    private var frames = 0
    private var calibEnergy = 0.0
    private var runFrames = 0, gapFrames = 0
    private var runAll = 0.0, runLow = 0.0, runPeakDb = -120.0
    private var lastFire = Int.min / 2

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        frameLength = max(1, Int(sampleRate * Self.frameSeconds))
        lowAlpha = Float(1 - exp(-2 * Double.pi * Self.lowCutoffHz / sampleRate))
    }

    /// Feed any number of mono samples; calls onBlow(strength 0...1) at most once per 1.5 s of audio.
    mutating func feed(_ samples: UnsafeBufferPointer<Float>, onBlow: (Double) -> Void) {
        for x in samples {
            lp += lowAlpha * (x - lp)
            frameAll += Double(x * x)
            frameLow += Double(lp * lp)
            inFrame += 1
            if inFrame == frameLength {
                endFrame(onBlow)
                inFrame = 0; frameAll = 0; frameLow = 0
            }
        }
    }

    private mutating func endFrame(_ onBlow: (Double) -> Void) {
        let n = Double(frameLength)
        let db = 10 * log10(frameAll / n + 1e-12)
        lastDb = db
        lastLowShare = frameAll > 0 ? frameLow / frameAll : 0
        frames += 1
        let calibFrames = Int(Self.calibrateSeconds / Self.frameSeconds)
        if frames <= calibFrames {
            calibEnergy += frameAll / n
            if frames == calibFrames { floorDb = min(10 * log10(calibEnergy / Double(calibFrames) + 1e-12), Self.floorCapDb) }
        }

        if db >= max(floorDb + Self.minRiseDb, Self.minLevelDb) {
            runFrames += 1 + gapFrames
            gapFrames = 0
            runAll += frameAll; runLow += frameLow
            runPeakDb = max(runPeakDb, db)
        } else if runFrames > 0, gapFrames < Int(Self.gapSeconds / Self.frameSeconds) {
            gapFrames += 1
        } else {
            runFrames = 0; gapFrames = 0
            runAll = 0; runLow = 0; runPeakDb = -120
            // the room changes slowly (a fan spins up): follow it on quiet frames only
            if frames > calibFrames { floorDb = min(floorDb + 0.02 * (db - floorDb), Self.floorCapDb) }
        }

        if runFrames >= Int(Self.minSeconds / Self.frameSeconds), runLow >= Self.minLowShare * runAll,
           frames - lastFire >= Int(Self.rateLimitSeconds / Self.frameSeconds) {
            lastFire = frames
            // -40 dBFS (a soft breath) -> 0, -8 dBFS (right at the mic) -> 1
            onBlow(min(1, max(0, (runPeakDb + 40) / 32)))
        }
    }
}

final class MicBlow {
    /// Fires on the main thread with the blow's strength (0...1).
    var onBlow: ((Double) -> Void)?
    private(set) var listening = false

    // the engine is only touched on this queue: starting it opens the mic, which can take a moment
    private let queue = DispatchQueue(label: "ca.loulou.micblow", qos: .userInitiated)
    private var engine: AVAudioEngine?
    private var until = Date.distantPast
    private var generation = 0
    private var denied = false
    private var asking = false
    private var saidBluetooth = false, saidSpeakers = false
    /// The detector limits itself within a window; this covers two windows back to back.
    private var lastBlow = Date.distantPast

    /// Listen for `seconds` (extends the window if already listening). Asks for the mic the first time;
    /// once refused, it never asks again this launch.
    func listen(for seconds: TimeInterval) {
        guard !denied, !asking else { return }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            break
        case .notDetermined:
            Log.write("mic: asking for the microphone")
            asking = true
            // stop() while the prompt is up (she closed the bar) means: do not open the mic after Allow
            let g = generation
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] ok in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.asking = false
                    if !ok { self.refuse("refused") } else if self.generation == g { self.listen(for: seconds) }
                }
            }
            return
        default:
            refuse("not allowed")
            return
        }
        // Opening a Bluetooth headset's mic drops it into call quality (her music would turn tinny),
        // and it would not hear a blow at the laptop anyway.
        let input = CoreAudioProps.defaultDevice(output: false)
        let transport = CoreAudioProps.uint32(input, kAudioDevicePropertyTransportType)
        if transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE {
            if !saidBluetooth { saidBluetooth = true; Log.write("mic: input is a Bluetooth headset, not listening") }
            return
        }
        // Music or a video on the speakers reaches the mic as a steady bass rumble, which reads as blowing
        // (the harness's bass-line scenario fires). Checked only when opening: our own engine may run the output.
        let output = CoreAudioProps.defaultDevice(output: true)
        if !listening, CoreAudioProps.isRunning(output), !OutputRoute.read(output).isHeadphones {
            if !saidSpeakers { saidSpeakers = true; Log.write("mic: sound is playing on the speakers, not listening") }
            return
        }

        until = max(until, Date().addingTimeInterval(seconds))
        scheduleEnd()
        guard !listening else { return }
        listening = true
        Log.write(String(format: "mic: listening %.0f s", seconds))
        queue.async { [weak self] in self?.startEngine() }
    }

    func stop() {
        generation += 1
        guard listening else { return }
        listening = false
        until = .distantPast
        Log.write("mic: stopped")
        queue.async { [weak self] in
            self?.engine?.inputNode.removeTap(onBus: 0)
            self?.engine?.stop()
            self?.engine = nil
        }
    }

    /// Test hook (--fake-blow): as if she had blown.
    func simulateBlow(_ strength: Double = 0.7) {
        Log.write(String(format: "mic: blow %.2f (fake)", strength))
        onBlow?(strength)
    }

    // MARK: -

    private func refuse(_ why: String) {
        denied = true
        Log.write("mic: microphone \(why); blowing is off until the next launch")
    }

    private func scheduleEnd() {
        generation += 1
        let g = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.05, until.timeIntervalSinceNow)) { [weak self] in
            guard let self, self.generation == g else { return }
            self.stop()
        }
    }

    /// On `queue`. A fresh engine and detector per window, so every window measures its own room.
    private func startEngine() {
        let e = AVAudioEngine()
        let node = e.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return failed("no input format") }
        var detector = BlowDetector(sampleRate: format.sampleRate)
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let ch = buffer.floatChannelData?[0] else { return }
            detector.feed(UnsafeBufferPointer(start: ch, count: Int(buffer.frameLength))) { strength in
                DispatchQueue.main.async { self?.blew(strength) }
            }
        }
        do {
            try e.start()
            engine = e
        } catch {
            node.removeTap(onBus: 0)
            failed("engine: \(error.localizedDescription)")
        }
    }

    private func failed(_ why: String) {
        DispatchQueue.main.async { [weak self] in
            Log.write("mic: could not listen (\(why))")
            self?.stop()
        }
    }

    private func blew(_ strength: Double) {
        guard listening, Date().timeIntervalSince(lastBlow) >= BlowDetector.rateLimitSeconds else { return }
        lastBlow = Date()
        Log.write(String(format: "mic: blow %.2f", strength))
        onBlow?(strength)
    }
}
