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
// ===========================================================================

final class ModeScrubber: NSObject, NSScrubberDataSource, NSScrubberDelegate {

    /// About four and a half cells: the half-visible one is the hint that it slides. (152pt, three and a half cells,
    /// felt too narrow on the real bar; Ahmad asked for about 190.)
    static let preferredWidth: CGFloat = 190

    let scrubber = NSScrubber()
    private let itemID = NSUserInterfaceItemIdentifier("mode")
    private let modes: [Mode]
    var onSelect: ((Mode) -> Void)?

    init(modes: [Mode], selected: Mode) {
        self.modes = modes
        super.init()
        scrubber.register(NSScrubberTextItemView.self, forItemIdentifier: itemID)
        scrubber.mode = .free
        scrubber.selectionBackgroundStyle = .roundedBackground
        scrubber.showsArrowButtons = false
        scrubber.showsAdditionalContentIndicators = true         // the edge fade: "there is more this way"
        let layout = NSScrubberFlowLayout()
        layout.itemSize = NSSize(width: 40, height: 30)
        layout.itemSpacing = 2
        scrubber.scrubberLayout = layout
        scrubber.dataSource = self
        scrubber.delegate = self
        scrubber.selectedIndex = modes.firstIndex(of: selected) ?? 0
        // once it has a size, slide the current mode into view
        DispatchQueue.main.async { [weak self] in self?.revealSelection() }
    }

    /// Slide just far enough that the selected mode is fully visible.
    func revealSelection() {
        guard scrubber.selectedIndex >= 0, scrubber.selectedIndex < modes.count else { return }
        scrubber.scrollItem(at: scrubber.selectedIndex, to: .none)
    }

    func numberOfItems(for scrubber: NSScrubber) -> Int { modes.count }

    func scrubber(_ scrubber: NSScrubber, viewForItemAt index: Int) -> NSScrubberItemView {
        let v = scrubber.makeItem(withIdentifier: itemID, owner: nil) as! NSScrubberTextItemView
        v.textField.stringValue = modes[index].glyph
        v.textField.font = .systemFont(ofSize: 20)
        v.textField.alignment = .center
        return v
    }

    func scrubber(_ scrubber: NSScrubber, didSelectItemAt index: Int) {
        guard index >= 0, index < modes.count else { return }
        onSelect?(modes[index])
        revealSelection()
    }
}
