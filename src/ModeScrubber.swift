import Cocoa

// ===========================================================================
// ModeScrubber -- the mode switcher as a horizontal slide.
//
// The old switcher was a row of six fixed 38pt cells (228pt) that crowded every
// bar. This is a 190pt window. The same idea as the lab section's scrubber: a short window onto
// the modes. Flick left and right to slide through them, tap one to go there.
// A fade at the edge says there is more to scroll to. The window is narrower than
// the row, so every bar gets room back, and more modes can be added later without
// the bar getting any more crowded.
//
// Built from the same pieces as LabScrubber (NSScrubber, free scrolling, rounded
// selection) because that one is proven on her bar.
//
// After the modes comes one more cell, 🐞: Layal's "something just happened" button (BugMark.swift). It lives
// INSIDE the slide, so it costs no width on any bar (some mode bars use 402 of their 430 pt, and the Touch Bar
// silently drops an item that does not fit). It is not a mode: a tap on it changes nothing but the cell itself
// (a green ✓ over "Wosel" for 1.5 s), the mode stays selected and the bar stays as it is.
// ===========================================================================

final class ModeScrubber: NSObject, NSScrubberDataSource, NSScrubberDelegate {

    /// About four and a half cells: the half-visible one is the hint that it slides. (152pt, three and a half cells,
    /// felt too narrow on the real bar; Ahmad asked for about 190.)
    static let preferredWidth: CGFloat = 190
    /// The cells' size and spacing.
    static let cellSize = NSSize(width: 40, height: 30)
    static let cellSpacing: CGFloat = 2

    /// The bug cell, at rest.
    static let bugGlyph = "🐞"
    /// What it says for a moment after a tap: a green ✓ over "Wosel" (Ahmad's word), two short lines inside the 40 pt
    /// cell: the word is 24.8 pt at 8 pt semibold, the label needs 31.7 pt with its insets, of a 38 pt field. (It used
    /// to say "noted". On one line, "✓ noted" needed 40.4 pt with the label's own insets even at 8 pt, in that 38 pt
    /// field: it came out "✓ not…", and "✓ no…" at 8.5. The harness measures the label's cell on a real scrubber.)
    static let notedLabel: NSAttributedString = {
        let p = NSMutableParagraphStyle()
        p.alignment = .center
        let s = NSMutableAttributedString(string: "✓\n", attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .bold), .foregroundColor: NSColor.systemGreen, .paragraphStyle: p])
        s.append(NSAttributedString(string: "Wosel", attributes: [
            .font: NSFont.systemFont(ofSize: 8, weight: .semibold), .foregroundColor: NSColor.systemGreen, .paragraphStyle: p]))
        return s
    }()
    /// How long "✓ Wosel" stays before the 🐞 comes back (one timer, which then is gone).
    static let notedTime: TimeInterval = 1.5

    let scrubber = NSScrubber()
    private let itemID = NSUserInterfaceItemIdentifier("mode")
    private let bugID = NSUserInterfaceItemIdentifier("bug")
    private let modes: [Mode]
    var onSelect: ((Mode) -> Void)?
    /// A tap on 🐞 (not during its "✓ Wosel": a double tap is one mark).
    var onBug: (() -> Void)?

    /// The bug cell's index: right after the modes.
    var bugIndex: Int { modes.count }
    /// The selected mode's index: the selection goes back to it after a tap on the bug.
    private(set) var modeIndex: Int
    /// "✓ Wosel" is showing; the one-shot timer that brings the 🐞 back (nil whenever nothing is pending).
    private(set) var noted = false
    private(set) var notedTimer: Timer?

    init(modes: [Mode], selected: Mode) {
        self.modes = modes
        self.modeIndex = modes.firstIndex(of: selected) ?? 0
        super.init()
        scrubber.register(NSScrubberTextItemView.self, forItemIdentifier: itemID)
        scrubber.register(NSScrubberTextItemView.self, forItemIdentifier: bugID)   // its own cells: a mode cell never inherits "Wosel"
        scrubber.mode = .free
        scrubber.selectionBackgroundStyle = .roundedBackground
        scrubber.showsArrowButtons = false
        scrubber.showsAdditionalContentIndicators = true         // the edge fade: "there is more this way"
        let layout = NSScrubberFlowLayout()
        layout.itemSize = Self.cellSize
        layout.itemSpacing = Self.cellSpacing
        scrubber.scrubberLayout = layout
        scrubber.dataSource = self
        scrubber.delegate = self
        scrubber.selectedIndex = modeIndex
        // once it has a size, slide the current mode into view
        DispatchQueue.main.async { [weak self] in self?.revealSelection() }
    }

    deinit { notedTimer?.invalidate() }

    /// Slide just far enough that the selected mode is fully visible.
    func revealSelection() {
        guard scrubber.selectedIndex >= 0, scrubber.selectedIndex < modes.count else { return }
        scrubber.scrollItem(at: scrubber.selectedIndex, to: .none)
    }

    func numberOfItems(for scrubber: NSScrubber) -> Int { modes.count + 1 }

    func scrubber(_ scrubber: NSScrubber, viewForItemAt index: Int) -> NSScrubberItemView {
        if index >= modes.count {
            let v = scrubber.makeItem(withIdentifier: bugID, owner: nil) as! NSScrubberTextItemView
            configureBug(v)
            return v
        }
        let v = scrubber.makeItem(withIdentifier: itemID, owner: nil) as! NSScrubberTextItemView
        v.textField.stringValue = modes[index].glyph
        v.textField.font = .systemFont(ofSize: 20)
        v.textField.alignment = .center
        return v
    }

    func scrubber(_ scrubber: NSScrubber, didSelectItemAt index: Int) {
        if index == bugIndex { bugTapped(); return }
        guard index >= 0, index < modes.count else { return }
        modeIndex = index
        onSelect?(modes[index])
        revealSelection()
    }

    // MARK: The bug cell

    /// 🐞 was tapped: the selection goes straight back to her mode (no mode change, nothing reopens), the cell says
    /// "✓ Wosel" for a moment, and onBug marks the moment in the log.
    private func bugTapped() {
        scrubber.selectedIndex = modeIndex                       // a programmatic change tells no delegate: no selectMode
        DispatchQueue.main.async { [weak self] in                // and once more after the scrubber is done with the tap
            guard let self, self.scrubber.selectedIndex == self.bugIndex else { return }
            self.scrubber.selectedIndex = self.modeIndex
        }
        guard !noted else { return }                             // already noted: a double tap is one mark
        noted = true
        showBug()
        onBug?()
        let t = Timer(timeInterval: Self.notedTime, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.notedTimer = nil
            self.noted = false
            self.showBug()
        }
        RunLoop.main.add(t, forMode: .common)
        notedTimer = t
    }

    /// The bug cell on screen (if it is), redrawn for the current state. Never a reload: the slide keeps its place.
    private func showBug() {
        if let v = scrubber.itemViewForItem(at: bugIndex) as? NSScrubberTextItemView { configureBug(v) }
    }

    private func configureBug(_ v: NSScrubberTextItemView) {
        v.textField.alignment = .center
        if noted {
            v.textField.attributedStringValue = Self.notedLabel
        } else {
            v.textField.font = .systemFont(ofSize: 20)                   // set before the text: it takes these
            v.textField.textColor = .alternateSelectedControlTextColor   // the item view's own default
            v.textField.stringValue = Self.bugGlyph
        }
    }
}
