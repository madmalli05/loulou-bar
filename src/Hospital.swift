import Cocoa

// ===========================================================================
// THE HOSPITAL (full bar): a dense, busy hospital like LAU Medical Center in Beirut, cut open from end to end of the bar.
// From the right: the ambulance bay (the Red Cross backs in, the crew wheels a patient in through the sliding doors), the
// ER (triage, a crowded waiting room, a kid with a balloon, a curtained bay), radiology (films glowing on the lightbox, a
// CT taking a patient in), the lab (a microscope, the centrifuge, test tubes in Lab Sort's colours), OR 2 (the big lamp,
// three in gowns round the table, the anaesthetist's monitor), the ICU (two beds, monitors beeping, drips), the lift,
// the pharmacy's dancing green cross, maternity (babies in their cribs, a happy family, "Mabrouk" bunting) and the café,
// where the mug is the barista. Along the corridor, nurses push carts, a cleaner mops, a porter wheels a patient, visitors
// bring flowers and chocolates; and Dr. Layal (DoctorArt's own doctor, in her white coat) does her rounds through it all.
//
// REAL TIME: busy by day, a quieter night shift (23:00-06:00: dim lights, the moon in the windows, the triage nurse
// dozing at her desk, the mug napping), the city's windows and the sky of the very minute.
//
// TOUCH: a tap on a department zooms in on it (1.5x, the rest dimmed) with its name and a little story ("OR 2:
// appendectomy, going well"; another tap there, another story) and calls Layal there (she runs if it is far). A DRAG
// pans along the hospital (zoomed in), and on lifting it settles on the department in the middle. A tap on the card, or
// 30 s without a touch, zooms back out; a tap on Layal makes her wave. ‹ (the first 28 pt) calls onExit.
//
// THE IDLE SCREEN: `asIdleScreen = true` (set after init) draws it without the ‹ (572 pt beside the Control Strip: the
// departments that matter most) and any tap calls onWake.
//
// 60 FPS while shown, nothing at all otherwise: the still building is three images per department (back, front, glow;
// HospitalArt), drawn once per minute at 2x or more whatever the context reports, and rebuilt a tile per frame when the
// minute turns; everyone is a sprite (HospitalFolk) drawn once per pose frame. Zoomed in, both are redrawn at 3x
// (a few per frame) so nothing is ever stretched for long. The frame itself is drawn into one private bitmap in the
// window's colour space and blitted once (see renderFrame: ~90 small images played back by Core Animation cost ~12 ms;
// one image in DeviceRGB ~2 ms to colour-match; one in the window's space ~0.7 ms). Measured through a layer-backed
// window: ~2.5-3 ms a frame, ~4 ms zoomed in, ~4 ms while dragging. Log: "hospital: open"/"closed", focus, drags; never
// anything personal.
// ===========================================================================

/// One touch from landing to lifting, whichever way the bar delivers it (Piano's tracker, with drags): a tap acts once,
/// on the lift if touches come, else on the button's release; a drag never counts as a tap.
struct HospitalTouches {
    struct Touch {
        var x0: CGFloat
        var x: CGFloat
        var at: Double
        var id: AnyHashable?
        var acted: Bool
        var endedAt: Double?
        var dragged: Bool
    }
    static let tolerance: CGFloat = 16
    static let holdLimit = 12.0
    static let releaseGrace = 1.0
    private(set) var touches: [Touch] = []

    mutating func down(x: CGFloat, at t: Double, id: AnyHashable?) {
        prune(at: t)
        touches.append(Touch(x0: x, x: x, at: t, id: id, acted: false, endedAt: nil, dragged: false))
    }

    /// The finger moved: returns its touch (nil if it is not one we know).
    @discardableResult
    mutating func moved(x: CGFloat, id: AnyHashable?, at t: Double, slop: CGFloat) -> Touch? {
        guard let i = find(x: x, id: id, open: true, moving: true) else { return nil }
        touches[i].x = x
        if abs(x - touches[i].x0) >= slop { touches[i].dragged = true; touches[i].acted = true }
        return touches[i]
    }

    /// The finger lifted: where to act (a tap), or nil (a drag, already acted, cancelled). `dragged` says whether it was a drag.
    mutating func up(x: CGFloat?, id: AnyHashable?, at t: Double, cancelled: Bool) -> (x: CGFloat?, dragged: Bool) {
        prune(at: t)
        guard let i = find(x: x, id: id, open: true, moving: false) else { return (nil, false) }
        touches[i].endedAt = t
        if let x { touches[i].x = x }
        let dragged = touches[i].dragged
        guard !touches[i].acted, !cancelled else { return (nil, dragged) }
        touches[i].acted = true
        return (touches[i].x0, false)
    }

    /// The button's action (the release): where to act, or nil if the touch already did (or was a drag).
    mutating func release(x: CGFloat?, at t: Double) -> (x: CGFloat?, dragged: Bool) {
        prune(at: t)
        guard let i = find(x: x, id: nil, open: false, moving: false) else { return (x, false) }
        let touch = touches.remove(at: i)
        return (touch.acted ? nil : touch.x0, touch.dragged)
    }

    private func find(x: CGFloat?, id: AnyHashable?, open: Bool, moving: Bool) -> Int? {
        if let id, let i = touches.firstIndex(where: { $0.id == id && (!open || $0.endedAt == nil) }) { return i }
        let candidates = touches.indices.filter { !open || touches[$0].endedAt == nil }
        guard let x else { return candidates.first }
        // a moving finger may be far from where it landed; match it by its last position
        let reach = moving ? Self.tolerance * 2 : Self.tolerance
        return candidates.filter { abs(touches[$0].x - x) <= reach }.min { abs(touches[$0].x - x) < abs(touches[$1].x - x) }
    }

    private mutating func prune(at t: Double) {
        touches.removeAll { t - $0.at > Self.holdLimit || ($0.endedAt.map { t - $0 > Self.releaseGrace } ?? false) }
    }
}

final class HospitalView: NSButton, BarGame {

    static let preferredWidth: CGFloat = 988
    static let idleWidth: CGFloat = 572
    static let fps: Double = 60
    /// How much darker the night shift is (a navy wash over everything that does not give light).
    static let nightWash = FolkArt.rgb(0.03, 0.04, 0.16, 0.46)

    // BarGame
    var paused = false { didSet { if paused != oldValue { sync() } } }
    var onExit: (() -> Void)?
    var onTouch: (() -> Void)?
    var onHaptic: ((Bool) -> Void)?
    private(set) var framesDrawn = 0

    /// The idle-screen variant: no ‹, any tap wakes the bar (onWake). Set after init.
    var asIdleScreen = false { didSet { if asIdleScreen != oldValue { scene = nil; needsDisplay = true } } }
    var onWake: (() -> Void)?

    /// The animation's clock (seconds) and the real time; the preview replaces both and calls tick() itself.
    var now: () -> CFTimeInterval = { CACurrentMediaTime() }
    var date: () -> Date = { Date() }
    var calendar = Calendar.current
    var log: (String) -> Void = { Log.write($0) }
    /// Whether it is on screen: in a window. The preview says yes without one.
    var onScreen: () -> Bool = { false }

    static var asksForTouches = true
    static var sawTouchDown = false

    private(set) var isOpen = false
    var isTicking: Bool { timer != nil }
    var tickInterval: TimeInterval? { timer?.timeInterval }
    /// The frame clock runs in the run loop's common modes (a default-mode one freezes while a touch is tracked).
    var tickerInCommonModes: Bool {
        guard let t = timer else { return false }
        return CFRunLoopContainsTimer(CFRunLoopGetMain(), unsafeBitCast(t, to: CFRunLoopTimer.self), .commonModes)
    }
    private var timer: Timer?
    private(set) var scene: HospitalScene?
    private var epoch: CFTimeInterval?
    private(set) var tracker = HospitalTouches()
    private var toldNoPosition = false

    /// The still layers as images: per (department, layer, pixel scale): the minute and layout they show.
    private struct Tile { let layout: HospitalLayout; let minute: Int; let scale: CGFloat; let image: CGImage; let rect: NSRect }
    private var tiles: [Int: Tile] = [:]
    /// Turn the images off (the preview compares a cached frame with a full drawing).
    var cachesLayers = true
    private(set) var tilesBuilt = 0
    /// The pixel scale of the last frame's tiles and their pixel sizes (the preview checks them).
    private(set) var lastTileScale: CGFloat = 0
    var cachedTileSizes: [(points: CGSize, pixels: CGSize)] {
        tiles.values.filter { $0.scale == lastTileScale }.map { ($0.rect.size, CGSize(width: $0.image.width, height: $0.image.height)) }
    }

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: asIdleScreen ? Self.idleWidth : Self.preferredWidth, height: 30) }

    /// ALL the setup is here: the app builds the view with `HospitalView()`, and any other way in lands here too.
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
        if Self.asksForTouches { allowedTouchTypes = [.direct] }
        onScreen = { [weak self] in self?.window != nil }
    }

    required init?(coder: NSCoder) { fatalError("HospitalView is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    }

    deinit { timer?.invalidate() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        sync()
    }

    // MARK: Open and close

    /// Opens (clock on) when it is shown and not paused; closes (nothing left running) otherwise.
    func sync() {
        let show = !paused && onScreen()
        if show && !isOpen { open() } else if !show && isOpen { close() }
    }

    /// Scene time (seconds): continuous across opens, so everyone carries on where they were.
    var sceneTime: Double {
        if epoch == nil { epoch = now() - Double(Int(date().timeIntervalSince1970) % 100_000) }
        return now() - epoch!
    }

    var clock: HospitalClock { HospitalClock(date: date(), calendar: calendar) }

    /// The scene for the current width (rebuilt when the width or the variant changes).
    @discardableResult
    func currentScene() -> HospitalScene {
        let w = max(bounds.width, 200)
        if let s = scene, s.layout.width == w, s.layout.idle == asIdleScreen { return s }
        let s = HospitalScene(layout: HospitalLayout(width: w, idle: asIdleScreen), clock: clock)
        s.layal.startRounds(at: sceneTime)
        if isOpen, scene != nil { log("hospital: now at \(Int(w)) pt, \(s.layout.depts.count) departments") }
        scene = s
        return s
    }

    private func open() {
        isOpen = true
        let s = currentScene()
        let c = clock
        s.setClock(c)
        let shift = ["day", "evening", "night"][c.tier.rawValue]
        log("hospital: open at \(Int(bounds.width)) pt" + (asIdleScreen ? " (idle screen)" : "") + ", \(s.layout.depts.count) departments, \(s.cast.count + 1) people, \(shift)")
        let tm = Timer(timeInterval: 1.0 / Self.fps, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(tm, forMode: .common)          // a default-mode timer freezes while a touch is tracked
        timer = tm
        needsDisplay = true
    }

    private func close() {
        isOpen = false
        timer?.invalidate(); timer = nil
        scene?.reset(at: sceneTime)
        tracker = HospitalTouches()
        log("hospital: closed (\(framesDrawn) frames at \(Int(bounds.width)) pt)")
    }

    /// One frame: a new minute brings a new sky (and maybe a new shift), Layal's arrivals are folded in.
    func tick() {
        guard isOpen, !paused else { return }
        let s = currentScene()
        let c = clock
        if c != s.clock {
            let before = s.clock.tier
            s.setClock(c)
            if c.tier != before { log("hospital: \(["day", "evening", "night"][c.tier.rawValue]) shift, \(s.cast.count + 1) people") }
        }
        prewarm(s)
        let wasFocused = s.focus != nil
        s.advance(to: sceneTime)
        if wasFocused && s.focus == nil { log("hospital: focus let go (no touch for \(Int(HospitalScene.focusTimeout)) s)") }
        needsDisplay = true
    }

    /// The cast's sprites, made ahead a couple of milliseconds a frame after it opens (each costs ~0.1 ms the first time
    /// it is needed; made ahead, no frame ever has to make dozens at once).
    // the scene itself, not its address: a freed scene's address can come back as the next scene
    private var warm: (scene: HospitalScene, tier: HospitalClock.Tier, scale: CGFloat, needs: [(FolkLook, FolkPose, FolkCarry)], next: Int)?
    private(set) var lastBase: CGFloat = 0
    var prewarmDone: Bool { warm.map { $0.next >= $0.needs.count } ?? false }

    private func prewarm(_ s: HospitalScene) {
        guard lastBase > 0 else { return }                   // after the first frame: then the scale is known
        if warm == nil || warm!.scene !== s || warm!.tier != s.clock.tier || warm!.scale != lastBase {
            warm = (s, s.clock.tier, lastBase, s.spriteNeeds(), 0)
        }
        guard var w = warm, w.next < w.needs.count else { return }
        let t0 = CACurrentMediaTime()
        FolkArt.imageSpace = imageSpace
        while w.next < w.needs.count && CACurrentMediaTime() - t0 < 0.002 {
            let (l, p, c) = w.needs[w.next]
            _ = FolkArt.sprite(l, p, carry: c, scale: w.scale)
            w.next += 1
        }
        warm = w
    }

    // MARK: Input: the landing and drags (touches, if the bar sends them) and the release (the button's action, always)

    override func touchesBegan(with event: NSEvent) {
        super.touchesBegan(with: event)
        for t in event.touches(matching: .began, in: self) { touchDown(x: t.location(in: self).x, id: Self.identity(t)) }
    }

    override func touchesMoved(with event: NSEvent) {
        super.touchesMoved(with: event)
        for t in event.touches(matching: .moved, in: self) { touchMoved(x: t.location(in: self).x, id: Self.identity(t)) }
    }

    override func touchesEnded(with event: NSEvent) {
        super.touchesEnded(with: event)
        for t in event.touches(matching: .ended, in: self) { touchUp(x: t.location(in: self).x, id: Self.identity(t), cancelled: false) }
    }

    override func touchesCancelled(with event: NSEvent) {
        super.touchesCancelled(with: event)
        for t in event.touches(matching: .cancelled, in: self) { touchUp(x: t.location(in: self).x, id: Self.identity(t), cancelled: true) }
    }

    private static func identity(_ t: NSTouch) -> AnyHashable? { (t.identity as? NSObject).map { AnyHashable($0) } }

    /// A finger landed (the preview calls these directly).
    func touchDown(x: CGFloat, id: AnyHashable? = nil) {
        if !Self.sawTouchDown { Self.sawTouchDown = true; log("hospital: touch-down input works") }
        onTouch?()
        if paused { paused = false }
        let t = sceneTime
        tracker.down(x: x, at: t, id: id)
        currentScene().dragBegan(atX: x, at: t)
    }

    func touchMoved(x: CGFloat, id: AnyHashable? = nil) {
        let t = sceneTime
        let s = currentScene()
        guard let touch = tracker.moved(x: x, id: id, at: t, slop: HospitalScene.dragSlop), touch.dragged else { return }
        let was = s.dragging
        s.dragMoved(toX: x, at: t)
        if !was && s.dragging { log("hospital: drag") }
        needsDisplay = true
    }

    func touchUp(x: CGFloat, id: AnyHashable? = nil, cancelled: Bool) {
        let t = sceneTime
        let s = currentScene()
        let r = tracker.up(x: x, id: id, at: t, cancelled: cancelled)
        if r.dragged {
            if cancelled { s.cancelDrag(at: t) } else if let d = s.dragEnded(at: t) { log("hospital: dragged to \(d.key)"); onHaptic?(false) }
        } else {
            s.cancelDrag(at: t)
            if let ax = r.x { act(at: ax, t: t) }
        }
        needsDisplay = true
    }

    @objc private func tapped() {
        let e = NSApp.currentEvent
        let x = Self.x(of: e, in: self)
        if x == nil && !toldNoPosition {
            toldNoPosition = true
            log("hospital: a tap without a position (event type \(e.map { String($0.type.rawValue) } ?? "none"))")
        }
        release(atX: x)
    }

    /// The button's action: a tap ended at x (nil: the bar did not say where). The preview calls this directly.
    func release(atX x: CGFloat?) {
        onTouch?()
        if paused { paused = false }
        let t = sceneTime
        let s = currentScene()
        let r = tracker.release(x: x, at: t)
        if r.dragged {
            if s.dragging, let d = s.dragEnded(at: t) { log("hospital: dragged to \(d.key)") }
            return
        }
        s.cancelDrag(at: t)
        guard let ax = r.x else {
            if x == nil && asIdleScreen { wake() }               // the idle screen wakes on any tap, even without a position
            return
        }
        act(at: ax, t: t)
    }

    private func wake() {
        log("hospital: wake")
        onWake?()
    }

    /// A tap at bar x.
    private func act(at x: CGFloat, t: Double) {
        let s = currentScene()
        switch s.tap(atX: x, at: t, captionWidth: captionWidth(s)) {
        case .exit:
            if isOpen { close() }
            onExit?()
        case .wake: wake()
        case .focus(let d): log("hospital: focus \(d.key)"); onHaptic?(false)
        case .story: onHaptic?(false)
        case .unfocus: log("hospital: focus let go"); onHaptic?(false)
        case .layal: onHaptic?(false)
        case .none: break
        }
        needsDisplay = true
    }

    static func x(of event: NSEvent?, in view: NSView) -> CGFloat? {
        guard let e = event else { return nil }
        switch e.type {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged:
            guard e.window != nil, e.window === view.window else { return nil }
            return view.convert(e.locationInWindow, from: nil).x
        case .directTouch:
            let t = e.touches(matching: .ended, in: view).first ?? e.allTouches().first
            return t.map { $0.location(in: view).x }
        default:
            return nil
        }
    }

    // MARK: The caption

    static let titleFont = HospitalArt.font(7.6, .heavy)
    static let storyFont = HospitalArt.font(7.0, .semibold)

    func captionWidth(_ s: HospitalScene) -> CGFloat {
        guard let f = s.focus else { return 150 }
        return max(HospitalArt.textWidth(f.dept.title, Self.titleFont), HospitalArt.textWidth(s.story ?? "", Self.storyFont))
    }

    static func accent(_ d: HospitalDept) -> NSColor {
        switch d {
        case .cafe: return FolkArt.rgb(1.0, 0.72, 0.42)
        case .maternity: return FolkArt.rgb(1.0, 0.56, 0.74)
        case .pharmacy: return FolkArt.rgb(0.36, 0.92, 0.56)
        case .elevator: return FolkArt.rgb(0.80, 0.82, 0.90)
        case .icu: return FolkArt.rgb(0.50, 0.72, 1.0)
        case .or: return FolkArt.rgb(0.40, 0.90, 0.84)
        case .lab: return FolkArt.rgb(0.70, 0.60, 1.0)
        case .xray: return FolkArt.rgb(1.0, 0.82, 0.30)
        case .er: return FolkArt.rgb(1.0, 0.40, 0.42)
        case .bay: return FolkArt.rgb(1.0, 0.40, 0.42)
        }
    }

    // MARK: Draw

    /// The bar is TOP-DOWN. Whatever the host does, draw in that space.
    override func draw(_ dirty: NSRect) {
        framesDrawn += 1
        guard let host = NSGraphicsContext.current else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if !host.isFlipped {
            let cg = host.cgContext
            cg.translateBy(x: 0, y: bounds.minY + bounds.maxY)
            cg.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        }
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let s = currentScene()
        let t = sceneTime
        // at least 2x whatever the context says (the real bar's says 1x: v1.41.1's pixelated layers)
        let k = AmbulanceArt.tileScale(backing: window?.backingScaleFactor, context: g)
        lastBase = k
        // every image in the window's own colour space: Core Animation then has nothing to convert (DeviceRGB frames
        // cost ~2 ms each to match; these cost ~0.6 ms)
        let ws = window?.colorSpace?.cgColorSpace ?? Self.sRGB
        if ws != imageSpace { imageSpace = ws; tiles = [:]; frameContext = nil; sceneContext = nil; smallImages = [:]; cardCache = nil }
        FolkArt.imageSpace = ws
        if rendersOffscreen, let img = renderFrame(s, t: t, scale: k) {
            g.saveGState()
            g.interpolationQuality = .high
            g.translateBy(x: 0, y: bounds.height)
            g.scaleBy(x: 1, y: -1)
            g.draw(img, in: CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height))
            g.restoreGState()
        } else {
            drawFrame(s, t: t, g: g, base: k)
        }
    }

    /// The whole frame in ONE image: drawn into a private bitmap at the bar's pixels (k a point), then blitted once.
    /// Measured: ~90 small images a frame (tiles and people) cost ~12 ms when Core Animation plays a layer-backed view's
    /// drawing back, against ~2 ms drawn straight into a bitmap; one big image costs next to nothing to play back.
    var rendersOffscreen = true
    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    private(set) var imageSpace: CGColorSpace = HospitalView.sRGB
    private var frameContext: CGContext?
    /// The pixel size of the last frame's image (the preview checks it is >= 2x).
    private(set) var framePixels = CGSize.zero

    private func renderFrame(_ s: HospitalScene, t: Double, scale k: CGFloat) -> CGImage? {
        let pw = Int((bounds.width * k).rounded(.up)), ph = Int((bounds.height * k).rounded(.up))
        guard pw > 0, ph > 0 else { return nil }
        if frameContext?.width != pw || frameContext?.height != ph {
            frameContext = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: imageSpace,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
        guard let ctx = frameContext else { return nil }
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(ph))
        ctx.scaleBy(x: k, y: -k)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        drawFrame(s, t: t, g: ctx, base: k)
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
        framePixels = CGSize(width: pw, height: ph)
        return ctx.makeImage()
    }

    /// Per-part timings of the last frame (ms), when `profiles` is on (the preview).
    var profiles = false
    /// Parts left out (the preview's cost hunt only).
    var skipParts: Set<String> = []
    private(set) var lastProfile: [(String, Double)] = []
    private(set) var lastCTMScale: CGFloat = 0

    /// Everything, at scene time t.
    func drawFrame(_ s: HospitalScene, t: Double, g: CGContext, base: CGFloat) {
        var stamp = CACurrentMediaTime()
        lastProfile = []
        func mark(_ name: String) {
            guard profiles else { return }
            let n = CACurrentMediaTime(); lastProfile.append((name, (n - stamp) * 1000)); stamp = n
        }
        lastCTMScale = hypot(g.ctm.a, g.ctm.b)
        let Lo = s.layout
        let W = Lo.width, H: CGFloat = 30
        let env = HospitalArt.Env(layout: Lo, clock: s.clock)
        let cam = s.camera(at: t)
        let people = s.people(at: t)
        let zoomed = cam.z > 1.001
        let settled = zoomed && !s.cameraMoving(at: t) && !s.dragging
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        mark("setup")

        if zoomed && !settled && cachesLayers, let img = sceneImage(s, t: t, people: people, env: env, base: base) {
            // the zoom on its way, or a drag: the whole hospital drawn as it is, then this frame's camera applied to that
            // one picture (cheap; a little soft while it moves). Meanwhile the sharp 2.8x pieces are made, a few a frame.
            g.saveGState()
            g.clip(to: CGRect(x: Lo.left, y: 0, width: W - Lo.left, height: H))
            g.translateBy(x: Lo.left - cam.left * cam.z, y: HospitalScene.zoomAnchorY * (1 - cam.z))
            g.scaleBy(x: cam.z, y: cam.z)
            drawImage(img, in: NSRect(x: 0, y: 0, width: W, height: H), g: g)
            g.restoreGState()
            mark("scaled scene")
            prebuild(s, people: people, env: env, base: base, t: t)
            mark("prebuild")
        } else {
            var c = cam
            var scale = base
            var offY = HospitalScene.zoomAnchorY * (1 - cam.z)
            if settled {
                // pixel-exact: the pieces at exactly the frame's pixels a point, the camera on their pixel grid
                scale = base * cam.z
                c.left = (cam.left * scale).rounded() / scale
                offY = (offY * base).rounded() / base
            }
            drawScene(s, t: t, g: g, cam: c, offY: offY, scale: scale, base: base, settled: settled, people: people, env: env, mark: mark)
        }
        lastTileScale = settled ? base * cam.z : base
        drawFocus(s, cam: cam, t: t, people: people)
        if !Lo.idle { GameMenuArt.drawBack(in: NSRect(x: 0, y: 0, width: HospitalLayout.backWidth, height: H)) }
        mark("overlay")
    }

    /// The hospital through a camera: the cached layers and everything that moves between them.
    private func drawScene(_ s: HospitalScene, t: Double, g: CGContext, cam: HospitalScene.Camera, offY: CGFloat, scale want: CGFloat, base: CGFloat,
                           settled: Bool, people: [FolkState], env: HospitalArt.Env, mark: (String) -> Void) {
        let Lo = s.layout
        let W = Lo.width, H: CGFloat = 30
        var budget = settled ? 2 : 3
        g.saveGState()
        g.clip(to: CGRect(x: Lo.left, y: 0, width: W - Lo.left, height: H))
        g.translateBy(x: Lo.left - cam.left * cam.z, y: offY)
        g.scaleBy(x: cam.z, y: cam.z)
        let visible = (cam.left - 2)...(cam.left + (W - Lo.left) / cam.z + 2)
        FolkArt.buildBudget = settled ? 14 : Int.max
        FolkArt.fallbackScale = settled ? base : nil
        let spriteScale: CGFloat? = cachesLayers ? want : nil
        func layer(_ l: HospitalArt.Layer) {
            for (i, r) in Lo.rects.enumerated() where r.maxX >= visible.lowerBound && r.minX <= visible.upperBound {
                if cachesLayers, let tile = tile(i, l, env, scale: want, fallback: base, budget: &budget) {
                    drawImage(tile.image, in: tile.rect, g: g)
                } else {
                    HospitalArt.drawStill(l, env, clip: tileRect(r, scale: want))
                }
            }
        }
        let sk = skipParts
        if !sk.contains("tiles") { layer(.back) }; mark("back tiles")
        if !sk.contains("live") { HospitalArt.drawLive(.back, s, people: people, t: t, env: env, spriteScale: spriteScale, visible: visible) }; mark("live back")
        if !sk.contains("people") { HospitalArt.drawPeople(people, back: true, t: t, spriteScale: spriteScale, visible: visible) }; mark("people back")
        if !sk.contains("tiles") { layer(.front) }; mark("front tiles")
        if !sk.contains("live") { HospitalArt.drawLive(.front, s, people: people, t: t, env: env, spriteScale: spriteScale, visible: visible) }; mark("live front")
        if !sk.contains("people") { HospitalArt.drawPeople(people, back: false, t: t, spriteScale: spriteScale, visible: visible) }; mark("people front")
        if env.night { Self.nightWash.setFill(); NSRect(x: Lo.left, y: -20, width: W - Lo.left, height: H + 40).fill() }
        if !sk.contains("tiles") { layer(.glow) }; mark("glow tiles")
        if !sk.contains("live") { HospitalArt.drawLive(.glow, s, people: people, t: t, env: env, spriteScale: spriteScale, visible: visible) }; mark("live glow")
        g.restoreGState()
        FolkArt.buildBudget = Int.max
        FolkArt.fallbackScale = nil
    }

    /// The whole hospital at 1x zoom in an image (for the zoom's way in and out, and drags).
    private var sceneContext: CGContext?
    private func sceneImage(_ s: HospitalScene, t: Double, people: [FolkState], env: HospitalArt.Env, base: CGFloat) -> CGImage? {
        let W = s.layout.width
        let pw = Int((W * base).rounded(.up)), ph = Int((30 * base).rounded(.up))
        if sceneContext?.width != pw || sceneContext?.height != ph {
            sceneContext = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: imageSpace,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
        guard let ctx = sceneContext else { return nil }
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(ph))
        ctx.scaleBy(x: base, y: -base)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: 30).fill()
        drawScene(s, t: t, g: ctx, cam: HospitalScene.Camera(z: 1, left: s.layout.left), offY: 0, scale: base, base: base, settled: false,
                  people: people, env: env, mark: { _ in })
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
        return ctx.makeImage()
    }

    /// While the camera moves toward a department: its sharp tiles and people at the zoomed scale, a few a frame.
    private func prebuild(_ s: HospitalScene, people: [FolkState], env: HospitalArt.Env, base: CGFloat, t: Double) {
        guard let d = s.focus?.dept else { return }
        let target = s.camera(for: d)
        let scale = base * target.z
        let lo = target.left - 2, hi = target.left + s.sceneWidth / target.z + 2
        var budget = 2
        outer: for (i, r) in env.layout.rects.enumerated() where r.maxX >= lo && r.minX <= hi {
            for l in HospitalArt.Layer.allCases {
                let key = tileKey(i, l, scale)
                if let have = tiles[key], have.layout == env.layout, have.minute == env.clock.minuteOfDay { continue }
                if budget <= 0 { break outer }
                _ = tile(i, l, env, scale: scale, fallback: scale, budget: &budget)
            }
        }
        FolkArt.buildBudget = 10
        for p in people where p.visible && p.x >= lo && p.x <= hi { _ = FolkArt.sprite(p.look, p.pose, carry: p.carry, scale: scale) }
        FolkArt.buildBudget = Int.max
    }

    /// A department's tile: its rect and a point either side (neighbours overlap, drawn identically: no seams), on the
    /// pixel grid of its scale (so it lands on whole pixels).
    private func tileRect(_ r: NSRect, scale k: CGFloat) -> NSRect {
        let x0 = ((r.minX - 1) * k).rounded(.down) / k, x1 = ((r.maxX + 1) * k).rounded(.up) / k
        return NSRect(x: x0, y: 0, width: x1 - x0, height: 30)
    }

    private func tileKey(_ i: Int, _ l: HospitalArt.Layer, _ scale: CGFloat) -> Int { (i * 3 + l.rawValue) * 1000 + Int((scale * 10).rounded()) }

    private func tile(_ i: Int, _ l: HospitalArt.Layer, _ env: HospitalArt.Env, scale: CGFloat, fallback: CGFloat, budget: inout Int) -> Tile? {
        let key = tileKey(i, l, scale)
        let rect = tileRect(env.layout.rects[i], scale: scale)
        if let t = tiles[key], t.layout == env.layout {
            if t.minute == env.clock.minuteOfDay || budget <= 0 { return t }          // a stale minute waits its turn
        } else if scale != fallback && budget <= 0 {
            // zoomed in and not drawn at this scale yet: the normal one, stretched, for a frame or two
            return tile(i, l, env, scale: fallback, fallback: fallback, budget: &budget)
        }
        budget -= 1
        guard let img = render(rect, l, env, scale: scale) else { return nil }
        tilesBuilt += 1
        let t = Tile(layout: env.layout, minute: env.clock.minuteOfDay, scale: scale, image: img, rect: rect)
        tiles[key] = t
        return t
    }

    private func render(_ rect: NSRect, _ l: HospitalArt.Layer, _ env: HospitalArt.Env, scale s: CGFloat) -> CGImage? {
        let pw = Int((rect.width * s).rounded(.up)), ph = Int((rect.height * s).rounded(.up))
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: imageSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(ph))
        ctx.scaleBy(x: s, y: -s)
        ctx.translateBy(x: -rect.minX, y: -rect.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        HospitalArt.drawStill(l, env, clip: rect)
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    private func drawImage(_ img: CGImage, in r: NSRect, g: CGContext) {
        g.saveGState()
        g.interpolationQuality = .high
        g.translateBy(x: r.minX, y: r.maxY)
        g.scaleBy(x: 1, y: -1)
        g.draw(img, in: CGRect(x: 0, y: 0, width: r.width, height: r.height))
        g.restoreGState()
    }

    /// Forget the cached images (the preview; and a change of width makes new ones anyway).
    func forgetTiles() { tiles = [:] }

    /// The zoom's dimming of everything else, the card with the department's name and story, and where Layal is.
    private func drawFocus(_ s: HospitalScene, cam: HospitalScene.Camera, t: Double, people: [FolkState]) {
        let Lo = s.layout
        let k = min(1, max(0, (cam.z - 1) / (HospitalScene.zoom - 1)))
        guard k > 0.01 else { return }
        guard let f = s.focus else {
            // dragging: the department in the middle is the one it will settle on
            let mid = s.worldX(Lo.left + s.sceneWidth / 2, cam)
            if s.dragging, let d = Lo.dept(at: mid) { dimAround(Lo.rect(d), s, cam: cam, k: k) }
            return
        }
        guard let r = Lo.rect(f.dept) else { return }
        dimAround(r, s, cam: cam, k: k)
        // the card (drawn once into an image while it holds still: text is the slow part of a frame)
        let tw = captionWidth(s)
        guard let card = s.captionRect(at: t, textWidth: tw) else { return }
        let a = k * k
        let story = s.story ?? ""
        if a > 0.999, let g = NSGraphicsContext.current?.cgContext {
            let key = "\(f.dept.key)|\(story)|\(card.minX)|\(card.width)"
            let k2 = AmbulanceArt.tileScale(backing: window?.backingScaleFactor, context: g)
            if cardCache?.key != key || cardCache?.scale != k2 {
                cardCache = nil
                let r = NSRect(x: 0, y: 0, width: card.width + 2, height: card.height + 2)
                let pw = Int((r.width * k2).rounded(.up)), ph = Int((r.height * k2).rounded(.up))
                if let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: imageSpace,
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                    ctx.translateBy(x: 0, y: CGFloat(ph)); ctx.scaleBy(x: k2, y: -k2)
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
                    drawCard(NSRect(x: 1, y: 1, width: card.width, height: card.height), dept: f.dept, story: story, alpha: 1)
                    NSGraphicsContext.restoreGraphicsState()
                    if let img = ctx.makeImage() { cardCache = (key, k2, img) }
                }
            }
            if let c = cardCache {
                drawImage(c.image, in: NSRect(x: card.minX - 1, y: card.minY - 1, width: card.width + 2, height: card.height + 2), g: g)
            } else {
                drawCard(card, dept: f.dept, story: story, alpha: a)
            }
        } else {
            drawCard(card, dept: f.dept, story: story, alpha: a)
        }
        // Layal on her way: a chip at the edge she is coming from
        if let ls = people.last, ls.isLayal, !s.layal.arrived(at: t) {
            let sx = s.screenX(ls.x, cam)
            let chipFont = HospitalArt.font(6.0, .bold)
            if sx < Lo.left + 4 || sx > Lo.width - 4, let g = NSGraphicsContext.current?.cgContext {
                let left = sx < Lo.left + 4
                let label = left ? "‹ Dr. Layal" : "Dr. Layal ›"
                let w = HospitalArt.textWidth(label, chipFont) + 8
                let chip = NSRect(x: left ? Lo.left + 3 : Lo.width - 3 - w, y: 21.5, width: w, height: 7)
                let k2 = AmbulanceArt.tileScale(backing: window?.backingScaleFactor, context: g)
                if let img = smallImage(label, size: chip.size, scale: k2, {
                    HospitalArt.round(NSRect(origin: .zero, size: chip.size), 3.5, FolkArt.rgb(0.42, 0.24, 0.66, 0.95))
                    HospitalArt.text(label, chipFont, .white, x: chip.width / 2, midY: chip.height / 2)
                }) {
                    g.saveGState(); g.setAlpha(a); drawImage(img, in: chip, g: g); g.restoreGState()
                }
            }
        }
    }

    private var cardCache: (key: String, scale: CGFloat, image: CGImage)?
    private var smallImages: [String: CGImage] = [:]

    /// A small picture drawn once (top-down, origin at its top-left) at `scale`.
    private func smallImage(_ key: String, size: CGSize, scale k: CGFloat, _ body: () -> Void) -> CGImage? {
        let full = "\(key)|\(size.width)|\(k)"
        if let img = smallImages[full] { return img }
        let pw = Int((size.width * k).rounded(.up)), ph = Int((size.height * k).rounded(.up))
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: imageSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(ph)); ctx.scaleBy(x: k, y: -k)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        body()
        NSGraphicsContext.restoreGraphicsState()
        if smallImages.count > 64 { smallImages = [:] }
        let img = ctx.makeImage()
        smallImages[full] = img
        return img
    }

    private func drawCard(_ card: NSRect, dept: HospitalDept, story: String, alpha a: CGFloat) {
        let accent = Self.accent(dept)
        HospitalArt.round(card, 5, FolkArt.rgb(0.08, 0.06, 0.14, 0.90 * a), edge: accent.withAlphaComponent(0.6 * a), line: 0.8)
        HospitalArt.round(NSRect(x: card.minX + 4, y: card.minY + 4, width: 2.2, height: card.height - 8), 1.1, accent.withAlphaComponent(a))
        HospitalArt.text(dept.title, Self.titleFont, accent.withAlphaComponent(a), x: card.minX + 10, midY: card.minY + 7.6, align: 0)
        HospitalArt.text(story, Self.storyFont, NSColor.white.withAlphaComponent(a), x: card.minX + 10, midY: card.minY + 16.8, align: 0)
    }

    private func dimAround(_ r: NSRect?, _ s: HospitalScene, cam: HospitalScene.Camera, k: CGFloat) {
        let Lo = s.layout
        let alpha = 0.52 * k
        guard let r else { return }
        let a = s.screenX(r.minX, cam), b = s.screenX(r.maxX, cam)
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let edge: CGFloat = 6
        let shade = NSColor.black.withAlphaComponent(alpha)
        if a > Lo.left { shade.setFill(); NSRect(x: Lo.left, y: 0, width: max(0, a - edge - Lo.left), height: 30).fill() }
        if b < Lo.width { shade.setFill(); NSRect(x: b + edge, y: 0, width: max(0, Lo.width - b - edge), height: 30).fill() }
        let grad = CGGradient(colorsSpace: HospitalArt.space, colors: [shade.cgColor, NSColor.black.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
        g.saveGState(); g.clip(to: CGRect(x: max(Lo.left, a - edge), y: 0, width: min(edge, a - Lo.left), height: 30))
        g.drawLinearGradient(grad, start: CGPoint(x: a - edge, y: 0), end: CGPoint(x: a, y: 0), options: []); g.restoreGState()
        g.saveGState(); g.clip(to: CGRect(x: b, y: 0, width: min(edge, max(0, Lo.width - b)), height: 30))
        g.drawLinearGradient(grad, start: CGPoint(x: b + edge, y: 0), end: CGPoint(x: b, y: 0), options: []); g.restoreGState()
    }
}
