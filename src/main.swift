import Cocoa

// ===========================================================================
// LoulouBar — Phase 1
//   Control Strip pill -> tap -> full-width bar with mode switcher.
//   STUDY: the strip IS the pomodoro.   LIFE: power + clock + greeting.
//   Greeting fires on wake/unlock/login, then hands the app region back.
// ===========================================================================

enum Mode: Int, CaseIterable {
    case study, horizon, clinical, labs, life
    var glyph: String {
        switch self {
        case .study:    return "📚"
        case .horizon:  return "📅"
        case .clinical: return "💊"
        case .labs:     return "🧪"
        case .life:     return "🌍"
        }
    }
}

let kTrayItem  = NSTouchBarItem.Identifier("ca.loulou.touchbar.tray")
let kModeItem  = NSTouchBarItem.Identifier("ca.loulou.touchbar.mode")
let kPomoBar   = NSTouchBarItem.Identifier("ca.loulou.touchbar.pomobar")
let kPomoBtn   = NSTouchBarItem.Identifier("ca.loulou.touchbar.pomobtn")
let kPowerItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.power")
let kClockItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.clock")
let kGreetItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.greet")
let kHorizonItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.horizon")
let kWeightItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.weight")
let kDoseItem   = NSTouchBarItem.Identifier("ca.loulou.touchbar.dose")
let kLabsItem   = NSTouchBarItem.Identifier("ca.loulou.touchbar.labs")
let kLabRange   = NSTouchBarItem.Identifier("ca.loulou.touchbar.labrange")
let kECGItem   = NSTouchBarItem.Identifier("ca.loulou.touchbar.ecg")
let kSoonItem  = NSTouchBarItem.Identifier("ca.loulou.touchbar.soon")
let kCloseItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.close")

let kPlacement: Int64 = {
    let a = CommandLine.arguments
    if let i = a.firstIndex(of: "--placement"), i + 1 < a.count, let v = Int64(a[i + 1]) { return v }
    return 0
}()

let kGreetSeconds: TimeInterval = {
    let a = CommandLine.arguments
    if let i = a.firstIndex(of: "--greet-seconds"), i + 1 < a.count, let v = Double(a[i + 1]) { return v }
    return 6
}()

/// --fast shrinks the pomodoro to seconds so the fill and the end-of-phase
/// haptic can actually be observed during testing.
let kFast = CommandLine.arguments.contains("--fast")

/// Right-align the weight to a constant 3-character width using FIGURE SPACE
/// (U+2007), which renders exactly as wide as a digit.
///
/// Why this matters: NSSliderTouchBarItem sizes itself around its label, so
/// "99 kg" -> "101 kg" grew the whole item by one character and pushed the
/// dose readout off the right edge of the bar. Padding keeps the width fixed
/// across the entire 2-150 kg range.
func weightLabel(_ kg: Double) -> String {
    let n = Int(kg.rounded())
    let digits = "\(n)"
    let pad = String(repeating: "\u{2007}", count: max(0, 3 - digits.count))
    return "\(pad)\(digits) kg"
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSTouchBarDelegate {

    private var trayItem: NSCustomTouchBarItem!
    private var trayButton: NSButton!
    private var trayWidth: NSLayoutConstraint!

    private var fullBar: NSTouchBar?
    private var isPresented = false
    private var mode: Mode = .study

    private let pomo = PomodoroEngine()
    private let deadlines = DeadlineStore()
    private var horizonView: HorizonView?
    private var ecgView: ECGGreetingView?
    /// The greeting is a moment, not a mode: full-width ECG, no switcher,
    /// no close box. It plays, then hands the app region straight back.
    private var showingGreeting = false
    private var doseView: DoseView?
    private var labScrubber: LabScrubber?
    private var labRangeField: NSTextField?
    private var weightSlider: NSSliderTouchBarItem?
    private var pomoView: PomodoroView?
    private var powerField: NSTextField?
    private var clockField: NSTextField?
    private var greetField: NSTextField?

    private var tick: Timer?
    private var greetTimer: Timer?
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ note: Notification) {
        guard TouchBarBridge.isAvailable else {
            print("No Touch Bar on this Mac."); NSApp.terminate(nil); return
        }
        print("placement \(kPlacement)  greet \(kGreetSeconds)s  tz \(TimeZone.current.identifier)")

        TouchBarBridge.showsCloseBox(true)
        buildTray()

        if kFast { pomo.workLength = 25; pomo.restLength = 10 }

        pomo.onPhaseEnd = { [weak self] phase in
            // trackpad haptics: the Touch Bar has no haptic engine, but this does.
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            self?.refresh()
            _ = phase
        }

        deadlines.onChange = { [weak self] in
            self?.horizonView?.focusIndex = 0
            self?.horizonView?.needsDisplay = true
        }

        Log.trimIfLarge()
        Log.write("launch v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")  placement \(kPlacement)")
        installSignalHandlers()
        observeWakeAndUnlock()
        greet()

        tick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.onTick()
        }
    }

    /// Release the Control Strip slot before exiting.
    ///
    /// CRITICAL: if this process dies while it still has an item injected via
    /// addSystemTrayItem, ControlStrip can wedge -- brightness, volume, Siri
    /// and everything else vanish from the right of the bar until ControlStrip
    /// is restarted. pkill during an update is exactly that case.
    func teardown() {
        if let bar = fullBar, isPresented {
            TouchBarBridge.minimizeFullBar(bar)
        }
        TouchBarBridge.setControlStripPresence(kTrayItem, visible: false)
    }

    func applicationWillTerminate(_ note: Notification) { teardown() }

    // MARK: - Control Strip pill

    private func buildTray() {
        trayItem = NSCustomTouchBarItem(identifier: kTrayItem)
        trayButton = NSButton(title: pillGlyph(), target: self, action: #selector(trayTapped))
        trayButton.bezelColor = Palette.accent
        trayButton.font = .systemFont(ofSize: 16, weight: .medium)
        trayButton.translatesAutoresizingMaskIntoConstraints = false
        trayWidth = trayButton.widthAnchor.constraint(equalToConstant: 42)
        trayWidth.isActive = true
        trayItem.view = trayButton
        TouchBarBridge.addToControlStrip(trayItem)
    }

    /// Emoji only — the Control Strip hard-clamps injected items to ~one glyph.
    private func pillGlyph() -> String {
        if pomo.isRunning { return pomo.phase == .rest ? "🟠" : "🍅" }
        let h = Calendar.current.component(.hour, from: Date())
        switch h {
        case 5..<12:  return "☀️"
        case 12..<18: return "👋"
        case 18..<23: return "🌙"
        default:      return "✨"
        }
    }

    /// The moon ALWAYS opens the bar; closing is the ✕'s job.
    ///
    /// It used to toggle on isPresented, but that flag goes stale whenever
    /// the SYSTEM closes the bar behind our back -- the esc-position close
    /// box, Now Playing taking over, an app grabbing the strip. The next tap
    /// then "closed" an already-closed bar and looked dead. Never toggle on
    /// state you can't observe.
    ///
    /// Also: no longer resets to STUDY -- it reopens on whatever mode she
    /// was last in.
    @objc private func trayTapped() {
        greetTimer?.invalidate()
        if showingGreeting { ecgView?.stop(); showingGreeting = false }
        openBar()
    }

    // MARK: - Yielding the Control Strip slot to media

    /// What we last told ControlStrip. nil = unknown (just after a close),
    /// which forces the next update to assert.
    private var trayShown: Bool? = true
    private var lastAudioAt: Date?
    /// Keep yielding this long after audio stops, so pauses, ads and gaps
    /// between songs don't bounce the moon in and out.
    private let yieldLinger: TimeInterval = 8

    /// No pomodoro exception: a test with a focus session running showed the
    /// glitch persisting in exactly that case. The pomodoro keeps running
    /// while the moon steps aside, and still thumps the trackpad at the end.
    private func shouldYieldToMedia() -> Bool {
        guard Media.frontmostIsBrowser() else { return false }
        if Media.isAudioPlaying() { lastAudioAt = Date(); return true }
        if let t = lastAudioAt, Date().timeIntervalSince(t) < yieldLinger { return true }
        return false
    }

    /// Talks to ControlStrip ONLY on a transition. Never while our bar is up
    /// -- hiding the anchor of a presented bar tears the presentation down.
    private func updateTrayPresence() {
        // The greeting is time-bounded; closeBar() re-evaluates when it ends.
        if showingGreeting { return }
        let want = !shouldYieldToMedia()
        if let shown = trayShown, shown == want { return }

        if !want && isPresented {
            // We BELIEVE our bar is up, but macOS may have closed it behind our
            // back: the X at the esc position is drawn by the system and we are
            // never told. Trusting that flag is what stopped the moon yielding
            // in v1.4 -- it stayed put during playback whenever the bar had been
            // closed that way. Minimise (harmless if already closed) and hide
            // the item on the NEXT tick, so the anchor is free by then. Hiding
            // the anchor of a bar that really is up tears the presentation down.
            if let bar = fullBar { TouchBarBridge.minimizeFullBar(bar) }
            isPresented = false
            Log.write("yield wanted, bar believed open -> minimised; hiding next tick")
            return
        }
        TouchBarBridge.setControlStripPresence(kTrayItem, visible: want)
        trayShown = want
        Log.write(want ? "moon shown" : "moon hidden (browser frontmost + audio)")
    }

    // MARK: - Greeting on wake

    /// pkill and launchctl unload send SIGTERM. Default disposition kills us
    /// instantly with no cleanup, leaving an orphaned Control Strip item.
    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { [weak self] in
                self?.teardown()
                exit(0)
            }
            src.resume()
            signalSources.append(src)
        }
    }

    private func observeWakeAndUnlock() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.updateTrayPresence() }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.greet() }
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { [weak self] _ in self?.greet() }
    }

    private func greet() {
        guard kGreetSeconds > 0 else { return }
        // The moon is the anchor the bar is presented from. If it is currently
        // yielding to media, bring it back for the greeting; closeBar() then
        // re-evaluates and yields again.
        if trayShown == false {
            TouchBarBridge.setControlStripPresence(kTrayItem, visible: true)
            trayShown = true
        }
        Log.write("greeting")
        showingGreeting = true
        openBar()
        ecgView?.text = greetingText()
        ecgView?.play()
        greetTimer?.invalidate()
        // Hold until the sweep finishes, plus 2s to read it -- independent of
        // --greet-seconds, so the two can never drift apart.
        let hold = max(kGreetSeconds, ECGGreetingView.duration + 2.0)
        greetTimer = Timer.scheduledTimer(withTimeInterval: hold, repeats: false) { [weak self] _ in
            self?.ecgView?.stop()
            self?.showingGreeting = false
            self?.closeBar()
        }
    }

    // MARK: - Full bar

    private func items(for m: Mode) -> [NSTouchBarItem.Identifier] {
        switch m {
        case .study:
            return [kModeItem, .fixedSpaceSmall, kPomoBar, .flexibleSpace, kCloseItem]
        case .horizon:
            return [kModeItem, .fixedSpaceSmall, kHorizonItem, .flexibleSpace, kCloseItem]
        case .clinical:
            return [kModeItem, .fixedSpaceSmall, kWeightItem, .fixedSpaceSmall, kDoseItem, .flexibleSpace, kCloseItem]
        case .labs:
            return [kModeItem, .fixedSpaceSmall, kLabsItem, .fixedSpaceSmall, kLabRange, .flexibleSpace, kCloseItem]
        case .life:
            return [kModeItem, .fixedSpaceSmall, kGreetItem, .fixedSpaceSmall,
                    kPowerItem, .fixedSpaceSmall, kClockItem, .flexibleSpace, kCloseItem]
        }
    }

    private func openBar() {
        // Only replace a bar we think is up (e.g. the greeting firing over an
        // open bar). Minimising an already-closed bar replayed the anchor
        // animation and made the moon slide away on every tap.
        if isPresented, let old = fullBar { TouchBarBridge.minimizeFullBar(old) }
        let bar = NSTouchBar()
        bar.delegate = self
        bar.defaultItemIdentifiers = showingGreeting
            ? [.flexibleSpace, kECGItem, .flexibleSpace]
            : items(for: mode)
        fullBar = bar
        isPresented = TouchBarBridge.presentFullBar(bar, from: kTrayItem, placement: kPlacement)
        Log.write("bar opened (\(showingGreeting ? "greeting" : "\(mode)"))")
        // NOTE: do NOT hide the tray item here. It is the anchor passed to
        // presentSystemModalTouchBar -- hiding it tears down the whole
        // presentation. The pill staying visible is the cost of placement 0.
        refresh()
    }

    @objc private func closeBar() {
        guard let bar = fullBar else { return }
        TouchBarBridge.minimizeFullBar(bar)   // minimize, never dismiss — dismiss kills the pill
        isPresented = false
        Log.write("bar closed by us")
        // The moon may be yielding to media right now -- let the one place
        // that decides, decide. nil forces it to assert either way.
        trayShown = nil
        updateTrayPresence()
    }

    @objc private func modeChanged(_ sender: NSSegmentedControl) {
        mode = Mode(rawValue: sender.selectedSegment) ?? .study
        greetTimer?.invalidate()
        fullBar?.defaultItemIdentifiers = items(for: mode)
        refresh()
    }

    /// Tap cycles which deadline is labelled.
    @objc private func horizonTapped() {
        let n = max(deadlines.onHorizon.count, 1)
        horizonView?.focusIndex = ((horizonView?.focusIndex ?? 0) + 1) % n
        horizonView?.needsDisplay = true
    }

    @objc private func weightChanged(_ sender: NSSliderTouchBarItem) {
        let kg = sender.slider.doubleValue
        doseView?.weightKg = kg
        sender.label = weightLabel(kg)   // constant width -- see weightLabel
        doseView?.needsDisplay = true
    }

    /// Tap the readout to cycle drugs.
    @objc private func doseTapped() {
        doseView?.drugIndex = ((doseView?.drugIndex ?? 0) + 1) % DoseBook.drugs.count
        doseView?.needsDisplay = true
    }

    @objc private func pomoTapped() {
        pomo.toggle()
        refresh()
    }

    // MARK: - Items

    func touchBar(_ touchBar: NSTouchBar,
                  makeItemForIdentifier id: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        let item = NSCustomTouchBarItem(identifier: id)
        switch id {

        case kModeItem:
            let seg = NSSegmentedControl(labels: Mode.allCases.map { $0.glyph },
                                         trackingMode: .selectOne,
                                         target: self, action: #selector(modeChanged(_:)))
            seg.selectedSegment = mode.rawValue
            // .separated is the only style that reliably renders emoji labels
            // here; .roundRect at 32pt clipped them to invisible while leaving
            // the hit areas live. 38pt is the smallest that still shows them.
            seg.segmentStyle = .separated
            for i in 0..<seg.segmentCount { seg.setWidth(38, forSegment: i) }
            item.view = seg

        case kPomoBar:
            let v = PomodoroView()
            v.engine = pomo
            v.translatesAutoresizingMaskIntoConstraints = false
            v.widthAnchor.constraint(equalToConstant: 330).isActive = true
            v.heightAnchor.constraint(equalToConstant: 28).isActive = true
            v.target = self
            v.action = #selector(pomoTapped)
            pomoView = v
            item.view = v

        case kECGItem:
            let e = ECGGreetingView()
            e.text = greetingText()
            e.translatesAutoresizingMaskIntoConstraints = false
            e.widthAnchor.constraint(equalToConstant: 520).isActive = true
            e.heightAnchor.constraint(equalToConstant: 30).isActive = true
            e.target = self
            e.action = #selector(closeBar)
            ecgView = e
            item.view = e
            DispatchQueue.main.async { e.play() }

        case kHorizonItem:
            let h = HorizonView()
            h.store = deadlines
            h.translatesAutoresizingMaskIntoConstraints = false
            h.widthAnchor.constraint(equalToConstant: 330).isActive = true
            h.heightAnchor.constraint(equalToConstant: 30).isActive = true
            h.target = self
            h.action = #selector(horizonTapped)
            horizonView = h
            item.view = h

        case kWeightItem:
            let sl = NSSliderTouchBarItem(identifier: kWeightItem)
            sl.slider.minValue = 2
            sl.slider.maxValue = 150
            sl.slider.doubleValue = doseView?.weightKg ?? 70
            sl.label = weightLabel(doseView?.weightKg ?? 70)
            sl.slider.isContinuous = true
            sl.target = self
            sl.action = #selector(weightChanged(_:))
            // NB: this sizes the TRACK only -- the item adds its own label and
            // padding on top, so keep it modest or the next item gets pushed
            // off the right edge entirely.
            sl.slider.translatesAutoresizingMaskIntoConstraints = false
            sl.slider.widthAnchor.constraint(equalToConstant: 150).isActive = true
            weightSlider = sl
            sl.customizationLabel = "Patient weight"
            return sl

        case kDoseItem:
            let d = DoseView()
            d.weightKg = doseView?.weightKg ?? 70
            d.drugIndex = doseView?.drugIndex ?? 0
            d.translatesAutoresizingMaskIntoConstraints = false
            d.widthAnchor.constraint(equalToConstant: 180).isActive = true
            d.heightAnchor.constraint(equalToConstant: 30).isActive = true
            d.target = self
            d.action = #selector(doseTapped)
            doseView = d
            item.view = d

        case kLabsItem:
            let ls = LabScrubber()
            ls.onSelect = { [weak self] v in
                self?.labRangeField?.stringValue = "\(v.range)  \(v.units)"
            }
            ls.scrubber.translatesAutoresizingMaskIntoConstraints = false
            ls.scrubber.widthAnchor.constraint(equalToConstant: 185).isActive = true
            labScrubber = ls
            item.view = ls.scrubber

        case kLabRange:
            let f = label("135–145  mmol/L", size: 14, weight: .medium, color: Palette.good)
            labRangeField = f; item.view = f

        case kPowerItem:
            let f = label("", size: 15, weight: .medium, color: Palette.text)
            powerField = f; item.view = f

        case kClockItem:
            let f = label("", size: 15, weight: .regular, color: Palette.textDim)
            clockField = f; item.view = f

        case kGreetItem:
            let f = label(greetingText(), size: 18, weight: .semibold, color: Palette.text)
            greetField = f; item.view = f

        case kSoonItem:
            item.view = label("🩺  Clinical tools — Phase 3", size: 15, weight: .regular, color: Palette.textDim)

        case kCloseItem:
            let b = NSButton(title: "✕", target: self, action: #selector(closeBar))
            b.bezelColor = Palette.accent
            b.font = .systemFont(ofSize: 15, weight: .bold)
            item.view = b

        default: return nil
        }
        return item
    }

    private func label(_ s: String, size: CGFloat, weight: NSFont.Weight, color: NSColor) -> NSTextField {
        let f = NSTextField(labelWithString: s)
        f.font = .systemFont(ofSize: size, weight: weight)
        f.textColor = color
        return f
    }

    // MARK: - Content

    private func greetingText() -> String {
        let h = Calendar.current.component(.hour, from: Date())
        switch h {
        case 5..<12:  return "☀️  Good morning, Loulou"
        case 12..<18: return "👋  Hey Loulou"
        case 18..<23: return "🌙  Good evening, Loulou"
        default:      return "✨  Still up, Loulou?"
        }
    }

    private func clockText() -> String {
        let f = DateFormatter(); f.dateFormat = "EEE HH:mm"
        return "🕐 " + f.string(from: Date())
    }

    private var tickCount = 0

    private func onTick() {
        tickCount += 1
        pomo.update()
        trayButton.title = pillGlyph()
        if isPresented { refresh() }
        updateTrayPresence()
        // NO periodic Control Strip re-claim. v1.2 re-asserted the slot every
        // 5s to win it back from Apple's Now Playing widget -- and won, which
        // broke Safari's media-aware Touch Bar: with a video playing it was
        // left with nothing but back/forward. It also made the moon vanish and
        // slide back in 0-5s after opening the bar. Now Playing gets the slot
        // while media plays; we re-claim only on our own close and on wake.
        // Never fight Apple's own Control Strip items for space.
    }

    private func refresh() {
        let power = PowerMonitor.read()
        if PowerMonitor.noteTransition(power), !power.onAC {
            // mains just dropped — make sure she notices
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        powerField?.stringValue = power.display
        powerField?.textColor   = power.color
        clockField?.stringValue = clockText()
        greetField?.stringValue = greetingText()
        if !showingGreeting { pomoView?.needsDisplay = true }
        horizonView?.needsDisplay = true
    }
}

if CommandLine.arguments.contains("--probe") {
    let caps = TouchBarBridge.capabilities()
    for k in caps.keys.sorted() { print("\(k): \(caps[k]! ? "YES" : "no")") }
    let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
    print("LoulouBar: v\(v)")
    print("tz: \(TimeZone.current.identifier)")
    print("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
    print("power: \(PowerMonitor.read().display)")
    print("audio playing: \(Media.isAudioPlaying())")
    print("frontmost: \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?")  browser: \(Media.frontmostIsBrowser())")
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
