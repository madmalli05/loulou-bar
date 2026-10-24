import Cocoa

// ===========================================================================
// The game menu (--games): what the 🎮 mode opens on. A row of tiles, one per game. When there are too many to
// fit at a comfortable width, the row becomes a slide she swipes (like the mode strip), tiles at a fixed width.
//
// Mug Run plays right here, where the menu was (the bar it was tuned for), with a ‹ to come back.
// The other games take over the WHOLE bar (placement 1, like the disco) and carry their own ‹ on
// their left end, which brings her back to this menu. A tile says how far she got (best score,
// level, round), or NEW until she has opened that game once.
//
// It costs nothing: no timer at all, except the 0.16 s flash of the tile she picked (the slide scrolls itself).
// Everything is TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

/// The two tile menus: the games (🎮) and the things to explore (✨).
enum GameShelf { case games, explore }

enum GameKind: Int, CaseIterable {
    // fixed numbers: GameKind.last is saved as one (2 was Heartbeat, removed in v1.38.1)
    case mugRun = 0, germs = 1, labSort = 3, memory = 4, ambulance = 5
    case anatomy = 6, piano = 7, breathe = 8, twoCities = 9
    case coffee = 10, manakish = 11, familyPhoto = 12, familyLunch = 13, mountainTrip = 14

    static let games: [GameKind] = [.mugRun, .germs, .labSort, .memory, .ambulance, .coffee, .manakish, .familyPhoto, .familyLunch, .mountainTrip]
    static let explore: [GameKind] = [.anatomy, .piano, .breathe, .twoCities]
    var shelf: GameShelf { GameKind.explore.contains(self) ? .explore : .games }

    /// What this run shows (main.swift adds the ones its flags turn on); the tiles of a shelf are its kinds in here.
    static var enabled: Set<GameKind> = [.mugRun, .germs, .labSort, .memory]

    var name: String {
        switch self {
        case .mugRun:    return "Mug Run"
        case .germs:     return "Germ Smash"
        case .labSort:   return "Lab Sort"
        case .memory:    return "Memory"
        case .ambulance: return "Ambulance"
        case .anatomy:   return "Anatomy"
        case .piano:     return "Piano"
        case .breathe:   return "Breathe"
        case .twoCities: return "Two Cities"
        case .coffee:      return "Coffee Rush"
        case .manakish:    return "Manakish"
        case .familyPhoto: return "Family Photo"
        case .familyLunch: return "Lunch"
        case .mountainTrip: return "Mountains"
        }
    }

    /// What its tile says when the full name does not fit at a readable size.
    var tileName: String { self == .germs ? "Germs" : self == .ambulance ? "Dash" : name }

    /// For the log and the UserDefaults keys.
    var key: String {
        switch self {
        case .mugRun:    return "mugrun"
        case .germs:     return "germs"
        case .labSort:   return "labsort"
        case .memory:    return "memory"
        case .ambulance: return "ambulance"
        case .anatomy:   return "anatomy"
        case .piano:     return "piano"
        case .breathe:   return "breathe"
        case .twoCities: return "twocities"
        case .coffee:      return "coffee"
        case .manakish:    return "manakish"
        case .familyPhoto: return "familyphoto"
        case .familyLunch: return "familylunch"
        case .mountainTrip: return "mountaintrip"
        }
    }

    /// The tile's icon (Mug Run's is the mug herself, drawn).
    var glyph: String {
        switch self {
        case .mugRun:    return "☕"
        case .germs:     return "🦠"
        case .labSort:   return "🧪"
        case .memory:    return "🧠"
        case .ambulance: return "🚑"
        case .anatomy:   return "🫀"
        case .piano:     return "🎹"
        case .breathe:   return "🫁"
        case .twoCities: return "🌍"
        case .coffee:      return "🥤"
        case .manakish:    return "🫓"
        case .familyPhoto: return "📸"
        case .familyLunch: return "🍽️"
        case .mountainTrip: return "🏔️"
        }
    }

    /// The tile's colour: the glow behind the icon and the rim.
    var tint: NSColor {
        switch self {
        case .mugRun:    return NSColor(srgbRed: 1.00, green: 0.62, blue: 0.30, alpha: 1)
        case .germs:     return NSColor(srgbRed: 0.42, green: 0.90, blue: 0.38, alpha: 1)
        case .labSort:   return NSColor(srgbRed: 0.30, green: 0.82, blue: 1.00, alpha: 1)
        case .memory:    return NSColor(srgbRed: 0.78, green: 0.50, blue: 1.00, alpha: 1)
        case .ambulance: return NSColor(srgbRed: 1.00, green: 0.36, blue: 0.36, alpha: 1)
        case .anatomy:   return NSColor(srgbRed: 1.00, green: 0.45, blue: 0.55, alpha: 1)
        case .piano:     return NSColor(srgbRed: 1.00, green: 0.84, blue: 0.40, alpha: 1)
        case .breathe:   return NSColor(srgbRed: 0.45, green: 0.90, blue: 0.85, alpha: 1)
        case .twoCities: return NSColor(srgbRed: 0.45, green: 0.65, blue: 1.00, alpha: 1)
        case .coffee:      return NSColor(srgbRed: 0.55, green: 0.36, blue: 0.22, alpha: 1)
        case .manakish:    return NSColor(srgbRed: 0.90, green: 0.60, blue: 0.25, alpha: 1)
        case .familyPhoto: return NSColor(srgbRed: 0.95, green: 0.75, blue: 0.30, alpha: 1)
        case .familyLunch: return NSColor(srgbRed: 0.85, green: 0.42, blue: 0.30, alpha: 1)
        case .mountainTrip: return NSColor(srgbRed: 0.45, green: 0.58, blue: 0.70, alpha: 1)
        }
    }

    /// Mug Run plays in the mode's own bar; the others take over the whole bar.
    var fullBar: Bool { self != .mugRun }

    /// What the tile says under the name: how far she got, or nil before she has scored.
    var progress: String? {
        let d = UserDefaults.standard
        switch self {
        case .mugRun:    let b = d.integer(forKey: MugRunView.bestKey); return b > 0 ? "best \(b)" : nil
        case .germs:     let b = d.integer(forKey: "game.germs.best"); return b > 0 ? "best \(b)" : nil
        case .labSort:   let l = d.integer(forKey: "game.labsort.level"); return l > 1 ? "level \(l)" : nil
        case .memory:    let b = d.integer(forKey: "game.memory.best"); return b > 0 ? "round \(b)" : nil
        case .ambulance: let b = d.integer(forKey: AmbulanceView.bestKey); return b > 0 ? "best \(b)" : nil
        case .anatomy:
            let n = (d.array(forKey: "anatomy.done") ?? []).count
            return n > 0 ? "\(n) explored" : nil
        case .piano, .breathe, .twoCities: return nil
        case .coffee:      let b = d.integer(forKey: CoffeeRushView.bestKey); return b > 0 ? "best \(b)" : nil
        case .manakish:    let b = d.integer(forKey: ManakishView.bestKey); return b > 0 ? "best \(b)" : nil
        case .familyPhoto, .familyLunch, .mountainTrip: return nil
        }
    }

    /// Opened at least once from the menu (until then the tile says NEW). Mug Run was never new on the menu.
    var opened: Bool { self == .mugRun || UserDefaults.standard.bool(forKey: "game.opened.\(key)") }
    func markOpened() { if self != .mugRun { UserDefaults.standard.set(true, forKey: "game.opened.\(key)") } }

    /// The game she played last: its tile wears a brighter rim.
    static var last: GameKind? {
        get { UserDefaults.standard.object(forKey: "game.last").flatMap { ($0 as? Int).flatMap(GameKind.init(rawValue:)) } }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: "game.last") }
    }
}

/// Everything a menu frame shows (the harness builds these directly).
struct GameMenuState: Equatable {
    struct Tile: Equatable {
        var kind: GameKind
        var progress: String?
        var isNew: Bool
    }
    var tiles: [Tile]
    var last: GameKind?
    /// The tile being picked (it flashes before the game opens), and how far through the flash (0...1).
    var pressed: Int?
    var flash: CGFloat = 0

    static func current(_ shelf: GameShelf = .games) -> GameMenuState {
        GameMenuState(tiles: GameKind.playable(shelf).map { Tile(kind: $0, progress: $0.progress, isNew: !$0.opened) },
                      last: GameKind.last, pressed: nil)
    }
}

/// The menu itself. Two ways to lay the tiles out, chosen by how many there are and how much room the bar gives:
///  - SPREAD: they all fit at a comfortable width, so they share the menu's width evenly (exactly the menu as it always was). A
///    GameTilesButton draws them and takes the tap (an NSButton: the only kind of custom view that gets Touch Bar taps).
///  - SLIDE: too many to fit (each would be narrower than `comfortableWidth`), so the tiles keep a fixed width and the
///    menu becomes a horizontal NSScrubber she swipes, like the mode strip (ModeScrubber, proven on her bar: a swipe
///    slides, a tap selects). The edge fade says there is more; the last game she played is slid into view.
/// It is a plain NSView holding both (only one is ever shown), like QuizBar holds its card and its answers. A tap on a
/// tile, either way: the tile flashes for 0.16 s, then onPick. No timer at all except that flash.
final class GameMenuView: NSView, NSScrubberDataSource, NSScrubberDelegate {

    /// The quiz's width, which fits beside the mode slide and the close box on her bar.
    static let preferredWidth: CGFloat = 374
    /// A tile narrower than this is too cramped (the name beside the icon): then the menu slides instead.
    static let comfortableWidth: CGFloat = 76
    /// A tile on the slide: every full name fits at a readable size ("Germ Smash" needs 83 pt at 8.5 pt), and on her
    /// 402 pt the fifth tile shows a little more than half, the hint that the row goes on.
    static let slideTileWidth: CGFloat = 84

    var shown = GameMenuState.current() { didSet { showChanged(from: oldValue) } }
    /// Which menu it is (the games, or the things to explore).
    var shelf: GameShelf = .games { didSet { reload() } }
    /// She picked a game (after the tile's flash).
    var onPick: ((GameKind) -> Void)?
    /// Told about every tap (the bar's idle clock), and every swipe of the slide.
    var onTouch: (() -> Void)?

    /// The tiles spread evenly (they all fit).
    let spread = GameTilesButton()
    /// The tiles as a slide (too many to fit).
    let slide = NSScrubber()
    /// Which of the two is showing.
    private(set) var slides = false

    private(set) var flashTimer: Timer?
    private var flashStart: CFTimeInterval = 0
    static let flashTime: CFTimeInterval = 0.16

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: 30) }

    /// The app and the preview both build it as `GameMenuView()`; every path lands in init(frame:), which does all the setup.
    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: GameMenuView.preferredWidth, height: 30))
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        spread.frame = bounds
        spread.autoresizingMask = [.width, .height]
        spread.onTap = { [weak self] x in self?.spreadTapped(at: x) }
        addSubview(spread)

        slide.frame = bounds
        slide.autoresizingMask = [.width, .height]
        slide.register(GameTileItemView.self, forItemIdentifier: GameTileItemView.itemID)
        slide.mode = .free                                   // a swipe slides freely; a tap selects
        slide.isContinuous = false                           // sliding a finger along never picks anything
        slide.selectionBackgroundStyle = nil                 // the tiles look exactly as they do spread out
        slide.selectionOverlayStyle = nil
        slide.showsArrowButtons = false
        slide.showsAdditionalContentIndicators = true        // the edge fade: "there is more this way"
        let layout = NSScrubberFlowLayout()
        layout.itemSize = NSSize(width: Self.slideTileWidth, height: 30)
        layout.itemSpacing = GameMenuArt.gap
        slide.scrubberLayout = layout
        slide.dataSource = self
        slide.delegate = self
        slide.selectedIndex = -1                             // nothing selected, so a tap on ANY tile is a new selection
        addSubview(slide)
        arrange(force: true)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    deinit { flashTimer?.invalidate() }

    /// Reads the tiles afresh (a best score from the game she just left).
    func reload() { shown = GameMenuState.current(shelf) }

    /// Whether `n` tiles in a menu `w` wide have to slide (each would be narrower than comfortable).
    static func slides(width w: CGFloat, count n: Int) -> Bool {
        n > 1 && GameMenuArt.tileWidth(w, count: n) < comfortableWidth
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        arrange(force: false)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { revealLast() }
    }

    private func showChanged(from old: GameMenuState) {
        if old.tiles != shown.tiles || old.last != shown.last { arrange(force: true); return }
        spread.shown = shown
        guard slides else { return }
        // only the flash changed: redraw just the tile(s) it touched, never reload the slide (it would lose its place)
        for i in Set([old.pressed, shown.pressed].compactMap { $0 }) {
            if let v = slide.itemViewForItem(at: i) as? GameTileItemView { configure(v, at: i) }
        }
    }

    /// Spread or slide, for this width and these tiles; `force` reloads the slide (the tiles changed).
    private func arrange(force: Bool) {
        spread.shown = shown
        let s = Self.slides(width: bounds.width, count: shown.tiles.count)
        guard force || s != slides else { return }
        slides = s
        spread.isHidden = s
        slide.isHidden = !s
        if s {
            slide.reloadData()
            slide.selectedIndex = -1
            revealLast()
        }
    }

    /// Slide the last game she played into the middle (once the slide has its size), its neighbours beside it, not
    /// under the edge fade. The scrubber stops at the ends: a tile near either end just comes fully into view.
    func revealLast() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.slides, let k = self.shown.last,
                  let i = self.shown.tiles.firstIndex(where: { $0.kind == k }) else { return }
            self.slide.scrollItem(at: i, to: .center)
        }
    }

    // MARK: The slide's tiles

    func numberOfItems(for scrubber: NSScrubber) -> Int { shown.tiles.count }

    func scrubber(_ scrubber: NSScrubber, viewForItemAt index: Int) -> NSScrubberItemView {
        let v = scrubber.makeItem(withIdentifier: GameTileItemView.itemID, owner: nil) as? GameTileItemView ?? GameTileItemView()
        configure(v, at: index)
        return v
    }

    private func configure(_ v: GameTileItemView, at i: Int) {
        guard shown.tiles.indices.contains(i) else { v.tile = nil; return }
        let t = shown.tiles[i]
        v.tile = t
        v.last = shown.last == t.kind
        v.press = shown.pressed == i ? GameMenuArt.press(shown.flash) : 0
    }

    /// Her tap on a tile of the slide (the scrubber tells it on release; a swipe never selects).
    func scrubber(_ scrubber: NSScrubber, didSelectItemAt index: Int) {
        onTouch?()
        guard index >= 0 else { return }
        pick(tile: index)
    }

    func didBeginInteracting(with scrubber: NSScrubber) { onTouch?() }
    func didFinishInteracting(with scrubber: NSScrubber) { onTouch?() }

    // MARK: Input (the action fires on RELEASE on the real bar; the position comes from the event)

    private func spreadTapped(at x: CGFloat?) {
        onTouch?()
        guard let x else { return }
        pick(at: x)
    }

    /// A tap at x on the spread tiles (the harness calls this directly).
    func pick(at x: CGFloat) {
        guard !shown.tiles.isEmpty else { return }
        pick(tile: GameMenuArt.tile(at: x, width: bounds.width, count: shown.tiles.count))
    }

    /// Tile i was tapped (spread or slide): it flashes, then the game opens. A second tap while one is flashing is
    /// ignored (one game at a time).
    func pick(tile i: Int) {
        guard shown.pressed == nil, shown.tiles.indices.contains(i) else { return }
        shown.pressed = i
        shown.flash = 0
        flashStart = CACurrentMediaTime()
        let kind = shown.tiles[i].kind
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            let f = CGFloat((CACurrentMediaTime() - self.flashStart) / Self.flashTime)
            if f < 1 { self.shown.flash = f; return }
            timer.invalidate()
            self.flashTimer = nil
            self.shown.pressed = nil
            self.shown.flash = 0
            self.slide.selectedIndex = -1                    // so the same tile can be picked again next time
            self.onPick?(kind)
        }
        RunLoop.main.add(t, forMode: .common)
        flashTimer = t
    }

    /// Where the touch was, in this view (see PomodoroView: Touch Bar taps arrive as direct touches or mouse events).
    static func x(of event: NSEvent?, in view: NSView) -> CGFloat? {
        guard let e = event else { return nil }
        switch e.type {
        case .leftMouseUp, .leftMouseDown:
            return view.convert(e.locationInWindow, from: nil).x
        case .directTouch:
            if let t = e.allTouches().first { return t.location(in: view).x }
            return nil
        default:
            return nil
        }
    }
}

/// The tiles spread evenly across the menu: the NSButton that draws them and takes the tap (what GameMenuView itself
/// used to be). All its setup is in init(frame:), so `GameTilesButton()` runs it.
final class GameTilesButton: NSButton {

    var shown = GameMenuState(tiles: [], last: nil, pressed: nil) { didSet { if shown != oldValue { needsDisplay = true } } }
    /// A tap, with where it landed (nil if the event did not say).
    var onTap: ((CGFloat?) -> Void)?

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func tapped() { onTap?(GameMenuView.x(of: NSApp.currentEvent, in: self)) }

    override func draw(_ dirty: NSRect) {
        guard let host = NSGraphicsContext.current else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if !host.isFlipped {
            let cg = host.cgContext
            cg.translateBy(x: 0, y: bounds.minY + bounds.maxY)
            cg.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        }
        GameMenuArt.draw(shown, in: bounds)
    }
}

/// One tile on the slide, drawn by the same GameMenuArt.drawTile as the spread tiles. The scrubber makes these itself
/// through init(frame:), which is where all the setup is (so a plain `GameTileItemView()` is the same thing).
final class GameTileItemView: NSScrubberItemView {

    static let itemID = NSUserInterfaceItemIdentifier("gametile")

    var tile: GameMenuState.Tile? { didSet { if tile != oldValue { needsDisplay = true } } }
    /// The game she played last (the brighter rim).
    var last = false { didSet { if last != oldValue { needsDisplay = true } } }
    /// How far into its flash (0 = not pressed).
    var press: CGFloat = 0 { didSet { if press != oldValue { needsDisplay = true } } }

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Top-down, whatever the host does (as PomodoroView.draw).
    override func draw(_ dirty: NSRect) {
        guard let t = tile, let host = NSGraphicsContext.current else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if !host.isFlipped {
            let cg = host.cgContext
            cg.translateBy(x: 0, y: bounds.minY + bounds.maxY)
            cg.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        }
        GameMenuArt.drawTile(t, in: GameMenuArt.itemTileRect(bounds), last: last, press: press)
    }
}

/// Mug Run's way back to the menu: the same ‹ the full-bar games carry on their left end.
final class GameBackButton: NSButton {

    static let preferredWidth: CGFloat = 26
    var onBack: (() -> Void)?

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: 30) }

    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: GameBackButton.preferredWidth, height: 30))
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
    }

    @objc private func tapped() { onBack?() }

    override func draw(_ dirty: NSRect) {
        guard let host = NSGraphicsContext.current else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if !host.isFlipped {
            let cg = host.cgContext
            cg.translateBy(x: 0, y: bounds.minY + bounds.maxY)
            cg.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        }
        GameMenuArt.drawBack(in: bounds)
    }
}

// ===========================================================================
// GameMenuArt: pure drawing of the menu.
// ===========================================================================

enum GameMenuArt {

    static let gap: CGFloat = 4
    static let iconBox: CGFloat = 24        // the icon's column at the tile's left
    static let nameSize: CGFloat = 9.5
    static let nameMin: CGFloat = 7.5

    static let tileTop    = NSColor(srgbRed: 0.17, green: 0.06, blue: 0.27, alpha: 1)
    static let tileBottom = NSColor(srgbRed: 0.08, green: 0.02, blue: 0.14, alpha: 1)
    static let newPink    = NSColor(srgbRed: 1.00, green: 0.30, blue: 0.62, alpha: 1)

    static func tileWidth(_ w: CGFloat, count n: Int) -> CGFloat { (w - gap * CGFloat(n - 1)) / CGFloat(n) }

    static func tileRect(_ i: Int, width w: CGFloat, count n: Int) -> NSRect {
        let tw = tileWidth(w, count: n)
        return NSRect(x: (CGFloat(i) * (tw + gap)).rounded(), y: 1.5, width: tw.rounded(.down), height: 27)
    }

    /// Which tile a tap at x picks: each tile owns the gap after it, and taps past either end go to the end tiles.
    static func tile(at x: CGFloat, width w: CGFloat, count n: Int) -> Int {
        let tw = tileWidth(w, count: n)
        return min(max(Int((x / (tw + gap)).rounded(.down)), 0), n - 1)
    }

    /// The name's font: as large as fits beside the icon (long names shrink a little rather than run out of the tile).
    static func nameFont(_ s: String, room: CGFloat) -> NSFont {
        var size = nameSize
        while size > nameMin {
            let f = NSFont.systemFont(ofSize: size, weight: .semibold)
            if (s as NSString).size(withAttributes: [.font: f]).width <= room { return f }
            size -= 0.25
        }
        return NSFont.systemFont(ofSize: nameMin, weight: .semibold)
    }

    /// The tile's words: the game's full name when it fits at a comfortable size, else its short name.
    static func tileLabel(_ k: GameKind, room: CGFloat) -> (String, NSFont) {
        let f = nameFont(k.name, room: room)
        if f.pointSize >= 8.5, (k.name as NSString).size(withAttributes: [.font: f]).width <= room { return (k.name, f) }
        return (k.tileName, nameFont(k.tileName, room: room))
    }

    /// A slide tile's rectangle inside its item view: the same height and inset as a spread tile.
    static func itemTileRect(_ b: NSRect) -> NSRect {
        NSRect(x: b.minX, y: b.minY + 1.5, width: b.width.rounded(.down), height: 27)
    }

    /// How bright the picked tile is, through its flash (0 -> 1 -> 0).
    static func press(_ flash: CGFloat) -> CGFloat { sin(.pi * min(max(flash, 0), 1)) }

    static func draw(_ s: GameMenuState, in b: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.translateBy(x: b.minX, y: b.minY)
        let n = s.tiles.count
        for (i, t) in s.tiles.enumerated() {
            let r = tileRect(i, width: b.width, count: n)
            drawTile(t, in: r, last: s.last == t.kind, press: s.pressed == i ? press(s.flash) : 0)
        }
        g.restoreGState()
    }

    /// One tile (spread or on the slide), top-down.
    static func drawTile(_ t: GameMenuState.Tile, in r: NSRect, last: Bool, press: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let tint = t.kind.tint
        let shape = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)

        // the tile: deep purple, with the game's colour glowing behind the icon
        g.saveGState()
        shape.addClip()
        let body = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [tileTop.cgColor, tileBottom.cgColor] as CFArray, locations: [0, 1])!
        g.drawLinearGradient(body, start: CGPoint(x: 0, y: r.minY), end: CGPoint(x: 0, y: r.maxY), options: [])
        let icon = CGPoint(x: r.minX + iconBox / 2 + 1, y: r.midY)
        let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [tint.withAlphaComponent(0.42 + 0.3 * press).cgColor, tint.withAlphaComponent(0).cgColor] as CFArray,
                              locations: [0, 1])!
        g.drawRadialGradient(glow, startCenter: icon, startRadius: 0, endCenter: icon, endRadius: 17 + 6 * press, options: [])
        if press > 0 {
            tint.withAlphaComponent(0.35 * press).setFill()
            r.fill()
        }
        g.restoreGState()

        // the rim: brighter on the game she played last
        tint.withAlphaComponent(last ? 0.95 : 0.45).setStroke()
        let rim = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 5.5, yRadius: 5.5)
        rim.lineWidth = last ? 1.5 : 1
        rim.stroke()

        // the icon
        if t.kind == .mugRun {
            var pose = MascotPose()
            pose.mood = press > 0 ? .excited : .happy
            MascotArt.draw(pose, feet: CGPoint(x: icon.x, y: r.maxY - 6.5), height: 12.5)
        } else {
            let f = NSFont.systemFont(ofSize: 15)
            let a: [NSAttributedString.Key: Any] = [.font: f]
            let sz = (t.kind.glyph as NSString).size(withAttributes: a)
            (t.kind.glyph as NSString).draw(at: NSPoint(x: icon.x - sz.width / 2, y: icon.y - sz.height / 2), withAttributes: a)
        }

        // the name, and under it how far she got (or NEW)
        let textX = r.minX + iconBox + 1
        let room = r.maxX - textX - 3
        let (label, nf) = tileLabel(t.kind, room: room)
        (label as NSString).draw(at: NSPoint(x: textX, y: r.minY + 2.5),
                                       withAttributes: [.font: nf, .foregroundColor: Palette.text])
        if t.isNew {
            let bf = NSFont.systemFont(ofSize: 6.5, weight: .heavy)
            let label = "NEW" as NSString
            let lw = label.size(withAttributes: [.font: bf]).width
            let pill = NSRect(x: textX, y: r.minY + 15.5, width: lw + 7, height: 9)
            newPink.setFill()
            NSBezierPath(roundedRect: pill, xRadius: 4.5, yRadius: 4.5).fill()
            label.draw(at: NSPoint(x: pill.minX + 3.5, y: pill.minY + 0.6), withAttributes: [.font: bf, .foregroundColor: NSColor.white])
            star(at: CGPoint(x: pill.maxX + 4, y: pill.minY + 2), size: 2.6)
        } else if let p = t.progress {
            (p as NSString).draw(at: NSPoint(x: textX, y: r.minY + 14.5),
                                 withAttributes: [.font: NSFont.systemFont(ofSize: 7.5, weight: .medium),
                                                  .foregroundColor: tint.blended(withFraction: 0.45, of: .white) ?? tint])
        } else {
            ((t.kind.shelf == .explore ? "tap to open" : "tap to play") as NSString).draw(at: NSPoint(x: textX, y: r.minY + 14.5),
                                             withAttributes: [.font: NSFont.systemFont(ofSize: 7.5, weight: .medium),
                                                              .foregroundColor: Palette.textDim])
        }
    }

    /// A little gold four-pointed sparkle (beside NEW).
    private static func star(at c: CGPoint, size r: CGFloat) {
        let p = NSBezierPath(), w = r * 0.26
        p.move(to: NSPoint(x: c.x, y: c.y - r))
        p.curve(to: NSPoint(x: c.x + r, y: c.y), controlPoint1: NSPoint(x: c.x + w, y: c.y - w), controlPoint2: NSPoint(x: c.x + w, y: c.y - w))
        p.curve(to: NSPoint(x: c.x, y: c.y + r), controlPoint1: NSPoint(x: c.x + w, y: c.y + w), controlPoint2: NSPoint(x: c.x + w, y: c.y + w))
        p.curve(to: NSPoint(x: c.x - r, y: c.y), controlPoint1: NSPoint(x: c.x - w, y: c.y + w), controlPoint2: NSPoint(x: c.x - w, y: c.y + w))
        p.curve(to: NSPoint(x: c.x, y: c.y - r), controlPoint1: NSPoint(x: c.x - w, y: c.y - w), controlPoint2: NSPoint(x: c.x - w, y: c.y - w))
        p.close()
        NSColor(srgbRed: 1.0, green: 0.86, blue: 0.35, alpha: 1).setFill()
        p.fill()
    }

    /// The ‹ back button: a dark pill with a chevron.
    static func drawBack(in b: NSRect) {
        let pill = NSRect(x: b.minX + 2, y: b.minY + 3, width: b.width - 4, height: b.height - 6)
        NSColor(srgbRed: 0.20, green: 0.09, blue: 0.30, alpha: 1).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 6, yRadius: 6).fill()
        NSColor.white.withAlphaComponent(0.25).setStroke()
        let rim = NSBezierPath(roundedRect: pill.insetBy(dx: 0.5, dy: 0.5), xRadius: 5.5, yRadius: 5.5)
        rim.lineWidth = 1
        rim.stroke()
        let c = CGPoint(x: pill.midX - 0.5, y: pill.midY)
        let v = NSBezierPath()
        v.move(to: NSPoint(x: c.x + 2.5, y: c.y - 5))
        v.line(to: NSPoint(x: c.x - 2.5, y: c.y))
        v.line(to: NSPoint(x: c.x + 2.5, y: c.y + 5))
        v.lineWidth = 2.2
        v.lineCapStyle = .round
        v.lineJoinStyle = .round
        NSColor.white.setStroke()
        v.stroke()
    }
}
