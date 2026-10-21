import Cocoa

// ===========================================================================
// Clinical mode — study aids, not clinical decision tools.
//
// The dose readout carries a visible "study aid" marker: arithmetic on a
// teaching mg/kg figure, no formulary, no renal/hepatic adjustment, no age or
// indication logic. Fine for revision and for the vibes; the ward has its own
// validated sources and this is not one of them.
// ===========================================================================

struct Drug {
    let name: String
    let perKg: Double       // mg/kg
    let maxMg: Double?      // typical single-dose ceiling, nil = none quoted
    let note: String
}

enum DoseBook {
    /// Common teaching figures. Deliberately short -- a long list invites
    /// treating this as a reference rather than a revision aid.
    static let drugs: [Drug] = [
        Drug(name: "Paracetamol", perKg: 15,   maxMg: 1000, note: "q6h"),
        Drug(name: "Ibuprofen",   perKg: 10,   maxMg: 400,  note: "q8h"),
        Drug(name: "Amoxicillin", perKg: 25,   maxMg: 1000, note: "q8h"),
        Drug(name: "Ceftriaxone", perKg: 50,   maxMg: 2000, note: "q24h"),
        Drug(name: "Gentamicin",  perKg: 5,    maxMg: nil,  note: "q24h"),
        Drug(name: "Morphine",    perKg: 0.1,  maxMg: 10,   note: "IV"),
        Drug(name: "Midazolam",   perKg: 0.1,  maxMg: 5,    note: "IV"),
        Drug(name: "Adrenaline",  perKg: 0.01, maxMg: 0.5,  note: "IM 1:1000")
    ]

    static func dose(_ d: Drug, weightKg: Double) -> (mg: Double, capped: Bool) {
        let raw = d.perKg * weightKg
        if let m = d.maxMg, raw > m { return (m, true) }
        return (raw, false)
    }

    static func format(_ mg: Double) -> String {
        if mg < 1  { return String(format: "%.2f mg", mg) }
        if mg < 10 { return String(format: "%.1f mg", mg) }
        return String(format: "%.0f mg", mg)
    }
}

/// NSButton subclass — custom NSViews don't get Touch Bar taps.
final class DoseView: NSButton {

    var weightKg: Double = 70
    var drugIndex = 0

    override var isFlipped: Bool { true }

    convenience init() {
        self.init(frame: .zero)
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
    }

    override func draw(_ dirty: NSRect) {
        let d = DoseBook.drugs[drugIndex % DoseBook.drugs.count]
        let r = DoseBook.dose(d, weightKg: weightKg)

        // top line: drug + dose
        let main = "\(d.name)  \(DoseBook.format(r.mg))\(r.capped ? " (max)" : "")"
        let mainAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 14, weight: .semibold),
            .foregroundColor: r.capped ? Palette.warn : Palette.text
        ]
        (main as NSString).draw(at: NSPoint(x: 4, y: 1), withAttributes: mainAttrs)

        // bottom line: the basis, plus the honesty marker
        let sub = "\(Int(weightKg.rounded()))kg × \(d.perKg) mg/kg · \(d.note) · study aid"
        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9, weight: .regular),
            .foregroundColor: Palette.textDim
        ]
        (sub as NSString).draw(at: NSPoint(x: 4, y: 17), withAttributes: subAttrs)
    }
}

// ===========================================================================
// Lab reference — pure lookup, the software equivalent of a pocket card.
// ===========================================================================

struct LabValue {
    let abbr: String
    let range: String
    let units: String
}

enum LabBook {
    static let values: [LabValue] = [
        LabValue(abbr: "Na",   range: "135–145", units: "mmol/L"),
        LabValue(abbr: "K",    range: "3.5–5.0", units: "mmol/L"),
        LabValue(abbr: "Cl",   range: "98–107",  units: "mmol/L"),
        LabValue(abbr: "HCO₃", range: "22–28",   units: "mmol/L"),
        LabValue(abbr: "Urea", range: "2.5–7.1", units: "mmol/L"),
        LabValue(abbr: "Cr",   range: "60–110",  units: "µmol/L"),
        LabValue(abbr: "Gluc", range: "3.9–5.6", units: "mmol/L"),
        LabValue(abbr: "Hb",   range: "120–160", units: "g/L (F)"),
        LabValue(abbr: "WBC",  range: "4–11",    units: "×10⁹/L"),
        LabValue(abbr: "Plt",  range: "150–400", units: "×10⁹/L"),
        LabValue(abbr: "INR",  range: "0.8–1.2", units: ""),
        LabValue(abbr: "CRP",  range: "<5",      units: "mg/L"),
        LabValue(abbr: "ALT",  range: "7–56",    units: "U/L"),
        LabValue(abbr: "Alb",  range: "35–50",   units: "g/L"),
        LabValue(abbr: "Ca",   range: "2.2–2.6", units: "mmol/L")
    ]
}

/// NSScrubber-backed lab carousel — flick through, tap to read the range.
final class LabScrubber: NSObject, NSScrubberDataSource, NSScrubberDelegate {

    let scrubber = NSScrubber()
    private let itemID = NSUserInterfaceItemIdentifier("lab")
    var onSelect: ((LabValue) -> Void)?

    override init() {
        super.init()
        scrubber.register(NSScrubberTextItemView.self, forItemIdentifier: itemID)
        scrubber.mode = .free
        scrubber.selectionBackgroundStyle = .roundedBackground
        scrubber.showsArrowButtons = false
        scrubber.dataSource = self
        scrubber.delegate = self
        scrubber.selectedIndex = 0
    }

    func numberOfItems(for scrubber: NSScrubber) -> Int { LabBook.values.count }

    func scrubber(_ scrubber: NSScrubber, viewForItemAt index: Int) -> NSScrubberItemView {
        let v = scrubber.makeItem(withIdentifier: itemID, owner: nil) as! NSScrubberTextItemView
        v.textField.stringValue = LabBook.values[index].abbr
        v.textField.font = .systemFont(ofSize: 13, weight: .medium)
        return v
    }

    func scrubber(_ scrubber: NSScrubber, didSelectItemAt index: Int) {
        onSelect?(LabBook.values[index])
    }
}
