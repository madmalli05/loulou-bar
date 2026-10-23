import Cocoa

// ===========================================================================
// AnatomyView: the anatomy journeys on the whole Touch Bar (the host presents it with placement 1, like the games).
//
// Built with `AnatomyView()` and nothing else: init(frame:) does ALL the setup, and the only other initializers are
// `convenience init()` (which goes through it) and init?(coder:). No initializer takes default arguments: v1.38's
// Heartbeat was built through the plain init() every NSButton inherits, never ran its own setup, had no action, and
// stranded her at placement 1 (see tapViewWiringProblem in Moments.swift).
//
// Taps: the action fires on the RELEASE; its x comes from NSApp.currentEvent (only x: the bar is 30 pt tall). x < 28 is
// the ‹ (a journey -> the tiles; the tiles -> onExit). Frames (30 fps, .common modes) run only while something moves:
// the tile's flash, a glide, the finish's cheer. Still or paused: no timer at all.
// ===========================================================================

final class AnatomyView: NSButton, BarGame {

    static let preferredWidth: CGFloat = 988
    static let fps: Double = 30
    static let doneKey = "anatomy.done"

    // BarGame
    var paused = false {
        didSet {
            guard paused != oldValue else { return }
            if !paused { model.resume(at: now()) }
            schedule()
            needsDisplay = true
        }
    }
    var onExit: (() -> Void)?
    var onTouch: (() -> Void)?
    var onHaptic: ((Bool) -> Void)?
    private(set) var framesDrawn = 0

    /// The clock; the preview replaces it and calls tick() itself.
    var now: () -> CFTimeInterval = { CACurrentMediaTime() }
    /// Where the transitions go (open, a journey started / complete / left). Never per tap.
    var log: (String) -> Void = { Log.write($0) }
    /// Where the explored journeys are remembered (the preview uses its own suite).
    var defaults: UserDefaults = .standard { didSet { done = Self.readDone(defaults) } }

    private(set) var model = AnatomyModel()
    /// The journeys she has finished (their tiles say ✓ explored).
    private(set) var done: Set<String> = []
    /// A frame clock is running (only while something moves).
    var isTicking: Bool { frameTimer != nil }

    private var frameTimer: Timer?
    private var toldNoPosition = false

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: AnatomyLayout.height) }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
        done = Self.readDone(defaults)
    }

    required init?(coder: NSCoder) { fatalError("AnatomyView is made in code") }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    }

    deinit { frameTimer?.invalidate() }

    private static func readDone(_ d: UserDefaults) -> Set<String> { Set(d.stringArray(forKey: doneKey) ?? []) }

    // MARK: Input

    @objc private func tapped() {
        let e = NSApp.currentEvent
        let x = Self.x(of: e, in: self)
        if x == nil && !toldNoPosition {
            toldNoPosition = true
            log("anatomy: a tap without a position (event type \(e.map { String($0.type.rawValue) } ?? "none"))")
        }
        tap(atX: x)
    }

    /// A tap at x along the bar (nil: the bar did not say where: in a journey it still means "next").
    func tap(atX x: CGFloat?) {
        onTouch?()
        if paused { paused = false }            // a tap means she can see it
        let layout = AnatomyLayout(width: bounds.width, tiles: model.journeys.count)
        handle(model.tap(layout.target(at: x, on: model.screen), at: now()))
        needsDisplay = true
        schedule()
    }

    /// Where the tap landed along the view, from the event that delivered it (the release, on the real bar).
    static func x(of event: NSEvent?, in view: NSView) -> CGFloat? {
        guard let e = event else { return nil }
        switch e.type {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged:
            guard e.window != nil, e.window === view.window else { return nil }
            return view.convert(e.locationInWindow, from: nil).x
        case .directTouch:
            return e.allTouches().first.map { $0.location(in: view).x }
        default:
            return nil
        }
    }

    private func handle(_ events: [AnatomyModel.Event]) {
        for ev in events {
            switch ev {
            case .exit:
                log("anatomy: exit")
                onExit?()
            case .started(let j):
                log("anatomy: \(model.journeys[j].key) started")
            case .arrived:
                onHaptic?(false)
            case .completed(let j):
                let key = model.journeys[j].key
                log("anatomy: \(key) complete")
                onHaptic?(true)
                if !done.contains(key) {
                    done.insert(key)
                    defaults.set(done.sorted(), forKey: Self.doneKey)
                }
            case .home(let left):
                if let left { log("anatomy: \(model.current.key) left at stop \(left + 1) of \(model.stopCount)") }
            case .picked, .heading, .ignored:
                break
            }
        }
    }

    /// Back to the tiles at once (the host can call it when the bar is put away).
    func reset() {
        model.goHome()
        stopTimer()
        needsDisplay = true
    }

    // MARK: Clock: frames only while something moves; nothing while paused

    /// Moves the timeline on to now and redraws. The frame timer calls it; so does the preview.
    func tick() {
        guard !paused else { return }
        handle(model.advance(to: now()))
        needsDisplay = true
        schedule()
    }

    private func schedule() {
        guard !paused, model.isAnimating(at: now()) else { stopTimer(); return }
        guard frameTimer == nil else { return }
        // .common modes: a default-mode timer freezes while a touch is being tracked
        let t = Timer(timeInterval: 1.0 / Self.fps, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        frameTimer = t
    }

    private func stopTimer() {
        frameTimer?.invalidate()
        frameTimer = nil
    }

    // MARK: Draw

    /// The bar is TOP-DOWN. Whatever the host does, draw in that space.
    override func draw(_ dirty: NSRect) {
        if framesDrawn == 0 { log("anatomy: open, drawn at \(Int(bounds.width)) x \(Int(bounds.height)) pt") }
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
        // the moment the timeline was last moved on to: a redraw for any other reason shows the same picture
        AnatomyArt.draw(model, at: model.clock, in: bounds, done: done)
    }
}
