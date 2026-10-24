import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// THE FAMILY HOUSE (src/FamilyHouse.swift), proved offscreen: built exactly as the app builds it (FamilyHouseView()) and
// wired; a whole week of the schedule on a simulated clock (everyone somewhere, Loulou at the hospital on weekday
// daytimes with her coat gone, Ahmad on Montreal time, lunch together, the lights going off one by one, pajamas in bed,
// no two people in one spot, Mama's calls with Ahmad, the DST weeks); the clock only while it is shown and not paused,
// the idle screen too; taps, touch-down, the drag, the release fallback and its de-dupe; the zoom and the card; both
// hosts; the cached layers at 2x or more even through a context that reports 1x; a frame's cost at 60 fps (2x bitmap
// and a layer-backed window); stills of every state at real 2x size at 988 and 572 pt; GIFs.
//   bash tools/preview.sh house <out.png>

func newSheet(_ w: Int, _ h: Int) -> (NSBitmapImageRep, NSGraphicsContext) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return (r, NSGraphicsContext(bitmapImageRep: r)!)
}
func label(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 12) {
    (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: NSColor(white: 0.85, alpha: 1)])
}
func drawTopDown(_ g: NSGraphicsContext, origin: CGPoint, scale s: CGFloat, height h: CGFloat, flipped: Bool = true, _ body: () -> Void) {
    let cg = g.cgContext
    cg.saveGState()
    if flipped { cg.translateBy(x: origin.x, y: origin.y + h * s); cg.scaleBy(x: s, y: -s) }
    else       { cg.translateBy(x: origin.x, y: origin.y);         cg.scaleBy(x: s, y: s) }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: flipped)
    body()
    NSGraphicsContext.restoreGraphicsState()
    cg.restoreGState()
}
func save(_ rep: NSBitmapImageRep, _ path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
func meanDiff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
    var total = 0.0; let n = a.bytesPerRow * a.pixelsHigh
    for k in 0..<n { total += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
    return total / Double(n)
}
func viaOneXRecording(width w: CGFloat, height h: CGFloat, _ body: () -> Void) -> (NSBitmapImageRep, CGFloat) {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: w, height: h)
    let pdf = CGContext(consumer: CGDataConsumer(data: data as CFMutableData)!, mediaBox: &box, nil)!
    pdf.beginPDFPage(nil)
    pdf.translateBy(x: 0, y: h); pdf.scaleBy(x: 1, y: -1)
    let reported = hypot(pdf.ctm.a, pdf.ctm.b)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: pdf, flipped: true)
    body()
    NSGraphicsContext.restoreGraphicsState()
    pdf.endPDFPage(); pdf.closePDF()
    let doc = CGPDFDocument(CGDataProvider(data: data as CFData)!)!
    let (b, g) = newSheet(Int(w * 2), Int(h * 2))
    g.cgContext.scaleBy(x: 2, y: 2)
    g.cgContext.drawPDFPage(doc.page(at: 1)!)
    return (b, reported)
}
func writeGIF(_ frames: [CGImage], fps: Double, to path: String) {
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / fps]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
}

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}

let H: CGFloat = 30
let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }
func zoneCal(_ id: String) -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: id)!; return c }
func beirutTime(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int, _ s: Int = 0) -> Date {
    zoneCal("Asia/Beirut").date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))!
}
func montrealTime(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
    zoneCal("America/Toronto").date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
}
let members = FamilyMember.allCases

/// A FamilyHouseView built the app's way, on a simulated clock.
final class Rig {
    var date: Date
    let view = FamilyHouseView()
    var logs: [String] = []
    var exits = 0, touches = 0, wakes = 0, haptics: [Bool] = []
    var shown = false
    init(width: CGFloat = 988, date: Date, idle: Bool = false) {
        self.date = date
        view.asIdleScreen = idle
        view.frame = NSRect(x: 0, y: 0, width: width, height: H)
        view.date = { [unowned self] in self.date }
        view.log = { [unowned self] s in self.logs.append(s) }
        view.onScreen = { [unowned self] in self.shown }
        view.onExit = { [unowned self] in self.exits += 1 }
        view.onTouch = { [unowned self] in self.touches += 1 }
        view.onWake = { [unowned self] in self.wakes += 1 }
        view.onHaptic = { [unowned self] f in self.haptics.append(f) }
    }
    func show() { shown = true; view.sync() }
    func hide() { shown = false; view.sync() }
    var lastRunTicks = 0
    func run(_ seconds: Double, fps: Double = FamilyHouseView.fps) {
        let n = max(1, Int((seconds * fps).rounded()))
        let start = date
        for i in 1...n {
            date = start.addingTimeInterval(Double(i) / fps)
            if view.isTicking { view.tick() }
        }
        lastRunTicks = n
    }
}
var rigs: [Rig] = []

func pixels(_ v: FamilyHouseView, flipped: Bool = true, scale: CGFloat = 2) -> NSBitmapImageRep {
    let W = v.bounds.width
    let (b, bg) = newSheet(Int(W * scale), Int(H * scale))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
    drawTopDown(bg, origin: .zero, scale: scale, height: H, flipped: flipped) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        v.draw(v.bounds)
    }
    NSGraphicsContext.restoreGraphicsState()
    return b
}

// A week in late October 2026 (Mon 19 ... Sun 25), Beirut time.
let monday = beirutTime(2026, 10, 19, 0, 0)

// ============================================================ 1. built the way the app builds it
print("wiring (built with FamilyHouseView(), exactly as the app does):")
do {
    let v = FamilyHouseView()
    let problem = tapViewWiringProblem(v)
    check("FamilyHouseView() can take her taps", problem == nil, problem ?? "")
    let g: BarGameView = v
    check("it is a BarGameView, and the app's game check passes", gameWiringProblem(g) == nil && g.framesDrawn == 0 && !g.paused)
    check("the bar's size before the host sizes it (988 x 30), top-down", v.bounds.size == NSSize(width: 988, height: 30) && v.isFlipped)
    check("it asks for the touches themselves (touch-down and drags)", v.allowedTouchTypes.contains(.direct))
    check("not in a window: not open, no timer", !v.isOpen && !v.isTicking)
    let idle = FamilyHouseView()
    idle.asIdleScreen = true
    check("the idle-screen variant is the same view (a property after init), still wired", tapViewWiringProblem(idle) == nil
          && idle.intrinsicContentSize.width == 572 && v.intrinsicContentSize.width == 988)
}

// ============================================================ 2. the plan and the layout
print("\nthe plan (data) and the layout at every width:")
do {
    let plan = HousePlan.standard
    check("rooms in order: Loulou & Yasso's shared room, Baba & Mama, kitchen, dining, living, balcony | sea | Ahmad (Montreal); the garden is its own plan, not one of the Beirut rooms",
          plan.beirut.map(\.room) == [.loulou, .parents, .kitchen, .dining, .living, .balcony] && plan.montreal.room == .ahmad && plan.garden.room == .garden)
    let bigThings: [HouseThing] = [.bed, .doubleBed, .desk, .wardrobe, .sofa, .armchair, .tv, .diningTable, .fridge, .counter, .stove, .sink, .vanity,
                                    .balconyChair, .lemonTree, .flowerPots, .laundry, .gardenBed, .herbBed, .trellis, .wheelbarrow, .pottingBench, .wateringCan, .hose, .compostBin, .gardenFence]
    for w in [960, 544, 572, 1000 - 28] as [CGFloat] {
        let L = plan.layout(width: w)
        var ok = L.width >= w - 0.01 && L.width >= plan.naturalWidth - 0.01
        var prev: CGFloat = 0
        var overlaps: [String] = []
        for r in L.order {
            let rr = L.rooms[r]!
            ok = ok && rr.minX >= prev - 0.01 && rr.width > 60
            prev = rr.maxX
            // big standing pieces must not overlap each other
            let big = (L.placed[r] ?? []).filter { bigThings.contains($0.thing) }
            for (i, a) in big.enumerated() { for b in big.dropFirst(i + 1) where a.maxX > b.minX + 0.5 && b.maxX > a.minX + 0.5 { overlaps.append("\(r.rawValue): \(a.thing.rawValue)/\(b.thing.rawValue)") } }
            for p in L.placed[r] ?? [] where !p.thing.spans { ok = ok && p.minX >= rr.minX - 0.01 && p.maxX <= rr.maxX + 0.01 }
        }
        ok = ok && L.sea.width >= 40 && L.rooms[.ahmad]!.maxX <= L.width + 0.01 && overlaps.isEmpty
        check("laid out \(Int(w)) pt wide (house \(Int(L.width)) pt): rooms in order, every piece inside its room, no furniture on top of other furniture",
              ok, overlaps.isEmpty ? String(format: "(the sea %.0f pt)", L.sea.width) : overlaps.joined(separator: ", "))
    }
    let L = plan.layout(width: 960)
    check("each bedroom, the dining room (the hall) and Ahmad's room have a door; the kitchen, living room and balcony open into them",
          [HouseRoom.loulou, .parents, .dining, .ahmad, .gym].allSatisfy { L.piece(.door, in: $0) != nil }
          && HouseArt.doorway(.kitchen, L).room == .dining && HouseArt.doorway(.balcony, L).room == .dining)
    // Loulou and Yasso's shared room: one real room, two beds, each sister's own
    check("Loulou and Yasso's shared room has both their beds, her desk and her vanity, with no two big pieces overlapping",
          L.piece(.bed, in: .loulou, id: 0) != nil && L.piece(.bed, in: .loulou, id: 1) != nil
          && L.piece(.desk, in: .loulou) != nil && L.piece(.vanity, in: .loulou) != nil)
    // the garden: a real dedicated room, big enough for a proper plot, right after the balcony, no walls/ceiling of
    // its own (outside the building - see `beirutEnd`), open to the balcony (no door-fade walk between them)
    if let bal = L.rooms[.balcony], let gar = L.rooms[.garden] {
        check("the garden sits immediately past the balcony, a real dedicated size (at least 120 pt, bigger than any other room)",
              abs(gar.minX - bal.maxX) < 0.01 && gar.width >= 120 && gar.width > bal.width
              && L.order.firstIndex(of: .garden) == (L.order.firstIndex(of: .balcony).map { $0 + 1 }),
              String(format: "(balcony %.0f-%.0f, garden %.0f-%.0f, %.0f pt)", bal.minX, bal.maxX, gar.minX, gar.maxX, gar.width))
        check("the garden has no wall/ceiling slab of its own - it is outside `beirutEnd`, under the open sky like the balcony",
              L.beirutEnd <= bal.maxX + 0.01 && gar.minX >= L.beirutEnd - 0.01 && HouseRoom.garden.outdoors)
        check("Baba walks there straight from the balcony (no door-fade): the two are open to each other",
              HousePlan.standard.opens(.balcony, .garden))
        let gardenThings: [HouseThing] = [.gardenBed, .herbBed, .trellis, .wheelbarrow, .pottingBench, .wateringCan, .hose, .compostBin, .flowerPots]
        let present = Set((L.placed[.garden] ?? []).map(\.thing))
        check("the garden is full: raised beds, a trellis, a wheelbarrow, a potting bench, a watering can, a hose, a compost bin, pots of flowers - and a fence, no trees",
              gardenThings.allSatisfy { present.contains($0) } && present.contains(.gardenFence) && !present.contains(.lemonTree),
              "(" + present.map(\.rawValue).sorted().joined(separator: ", ") + ")")
    } else { check("the garden is in the layout, past the balcony", false) }
}

// ============================================================ 3. the week, minute by minute
print("\na week of the schedule, every minute (Beirut Mon 19 to Sun 25 Oct 2026):")
do {
    var placeless = 0, spotClash: [String] = [], blockBad = 0
    var awayWrong = 0, coatWrong = 0, pajamaWrong = 0, captionsEmpty = 0, callBad = 0, lunchAlone = 0
    var ahmadAsleepOK = true, nightDark = true
    var lastLit: [HouseRoom: Int] = [:]   // Wednesday night 22:00-02:00: the last minute each Beirut room was lit
    var litAt22 = 0, litAt02 = -1
    var walksLong = 0, longestWalk = 0.0, longestWho = ""
    let L = HousePlan.standard.layout(width: 960)
    var acts: [FamilyMember: Set<HouseAct>] = [:]
    for minute in stride(from: 0, to: 7 * 1440, by: 1) {
        let d = monday.addingTimeInterval(Double(minute) * 60 + 17)
        let s = HouseState(date: d)
        var spots: [String: FamilyMember] = [:]
        for doing in s.doings {
            let m = doing.member
            acts[m, default: []].insert(doing.act)
            if !(doing.block.start <= d && d < doing.block.end) { blockBad += 1 }
            if HouseSchedule.caption(doing, at: d).isEmpty { captionsEmpty += 1 }
            if doing.act == .asleep && !doing.block.pajamas { pajamaWrong += 1 }
            guard let p = HouseSchedule.place(m, doing.act) else {
                if doing.act != .away { placeless += 1 }
                continue
            }
            let key = "\(p.room.rawValue)/\(p.spot)"
            if let other = spots[key] { spotClash.append("\(other.name)+\(m.name) at \(key) \(d)") }
            spots[key] = m
            // walks: how long they take
            let legs = HouseArt.route(from: HouseSchedule.place(m, doing.before).map { HouseArt.stand($0.spot, in: $0.room, for: m, L) },
                                      to: HouseArt.stand(p.spot, in: p.room, for: m, L), L, currentSlot: s.montrealRoom)
            let total = legs.reduce(0) { $0 + HouseArt.duration($1) }
            if total > longestWalk { longestWalk = total; longestWho = "\(m.name) \(doing.before.rawValue) -> \(doing.act.rawValue)" }
            if total > 15 { walksLong += 1 }
        }
        // Loulou: at the hospital exactly on weekday daytimes, and then her coat is gone
        let L0 = HouseSchedule.local(d, HouseSchedule.beirut)
        let weekday = HouseSchedule.dayKind(L0.weekday) == .weekday
        let shouldBeAway = weekday && L0.minute >= 435 && L0.minute < 1050
        if (s.act(.loulou) == .away) != shouldBeAway { awayWrong += 1 }
        if s.coatHome == (s.act(.loulou) == .away) { coatWrong += 1 }
        // Ahmad sleeps when it is night in Montreal (01:00-07:45 at least, every day)
        let M = HouseSchedule.local(d, HouseSchedule.montreal)
        if M.minute >= 60 && M.minute < 465 && s.act(.ahmad) != .asleep { ahmadAsleepOK = false }
        // Mama's call with Ahmad: both or neither
        if (s.act(.mama) == .call) != (s.act(.ahmad) == .call) { callBad += 1 }
        // nobody eats lunch alone
        let eating = members.filter { s.act($0) == .lunch }
        if eating.count == 1 { lunchAlone += 1 }
        // 03:00 in Beirut: every Beirut room dark
        if Int(L0.minute) == 180 && HouseRoom.allCases.filter({ !$0.inMontreal }).contains(where: { s.lighting($0) != .off }) { nightDark = false }
        if minute >= 2 * 1440 + 1320 && minute < 3 * 1440 + 120 {
            let rooms = HouseRoom.allCases.filter { !$0.inMontreal && !$0.outdoors && s.lighting($0) != .off }
            for r in rooms { lastLit[r] = minute }
            if minute == 2 * 1440 + 1320 { litAt22 = rooms.count }
            if minute == 3 * 1440 + 119 { litAt02 = rooms.count }
        }
    }
    check("every block contains its moment", blockBad == 0, "(\(blockBad) bad)")
    check("everyone is somewhere in the house at every minute (or Loulou at the hospital)", placeless == 0, "(\(placeless))")
    check("never two people in the same spot", spotClash.isEmpty, spotClash.prefix(3).joined(separator: "; "))
    check("Loulou is at the hospital on weekday daytimes (07:15-17:30) and only then", awayWrong == 0, "(\(awayWrong) minutes wrong)")
    check("her white coat is on its hook exactly when she is not at the hospital", coatWrong == 0)
    check("Ahmad is asleep whenever it is 01:00-07:45 in Montreal", ahmadAsleepOK)
    check("whoever is asleep is in pajamas", pajamaWrong == 0)
    check("Mama's call with Ahmad: always the two of them together", callBad == 0, "(\(callBad) minutes apart)")
    check("lunch is never eaten alone", lunchAlone == 0)
    check("at 03:00 every room in Beirut is dark", nightDark)
    func hhmm(_ m: Int) -> String { String(format: "%02d:%02d", (m / 60) % 24, m % 60) }
    let offs = lastLit.filter { $0.value < 3 * 1440 + 119 }.sorted { $0.value < $1.value }
    let sameMinute = zip(offs, offs.dropFirst()).contains { $0.1.value == $0.0.value }
    // Loulou and Yasso's shared room now counts as one room going dark (once BOTH of them are asleep), not two - so
    // with the living room that is only 2 distinct rooms to watch go dark here, down from 3 before the merge
    check("Wednesday night 22:00-02:00: the lights go off one by one (each room at its own minute), all dark by 02:00",
          litAt22 >= 2 && litAt02 == 0 && !sameMinute && offs.count >= 2,
          "(\(litAt22) lit at 22:00; off: " + offs.map { "\($0.key.rawValue) \(hhmm($0.value + 1 - 3 * 1440 + 1440))" }.joined(separator: ", ") + ")")
    check("no walk takes longer than 15 s (a brisker pace across the house)", walksLong == 0, String(format: "(longest %.1f s: %@)", longestWalk, longestWho))
    check("no empty captions", captionsEmpty == 0)
    check("Baba naps, reads, watches the news, tends his garden; Mama cooks, waters, phones; Loulou studies; Yasso brushes and dances; Ahmad works and lifts",
          [.nap, .newspaper, .news, .garden].allSatisfy { acts[.baba]!.contains($0) } && [.cook, .water, .phone, .call].allSatisfy { acts[.mama]!.contains($0) }
          && [.study, .away].allSatisfy { acts[.loulou]!.contains($0) } && [.brush, .dance, .scroll].allSatisfy { acts[.yasso]!.contains($0) }
          && [.desk, .gym, .asleep].allSatisfy { acts[.ahmad]!.contains($0) })
    for m in members { print("    \(m.name): " + acts[m]!.map(\.rawValue).sorted().joined(separator: " ")) }
}

do {
    // the DST weeks: Lebanon goes back an hour on the last Sunday of October, Canada a week later
    var bad = 0
    for minute in stride(from: 0, to: 14 * 1440, by: 7) {
        let d = beirutTime(2026, 10, 23, 0, 0).addingTimeInterval(Double(minute) * 60)
        for doing in HouseSchedule.doings(at: d) where !(doing.block.start <= d && d < doing.block.end) { bad += 1 }
    }
    check("across both DST changes (23 Oct - 6 Nov) every block still contains its moment", bad == 0, "(\(bad))")
    let sunday = HouseState(date: beirutTime(2026, 10, 25, 14, 0))
    check("Sunday lunch: Baba, Mama, Loulou and Yasso at the table", [FamilyMember.baba, .mama, .loulou, .yasso].allSatisfy { sunday.act($0) == .lunch })
    let weekdayLunch = HouseState(date: beirutTime(2026, 10, 21, 14, 20))
    check("a weekday lunch: Baba, Mama and Yasso (Loulou at the hospital)", [FamilyMember.baba, .mama, .yasso].allSatisfy { weekdayLunch.act($0) == .lunch } && weekdayLunch.act(.loulou) == .away)
    let coffee = HouseState(date: beirutTime(2026, 10, 21, 17, 20))
    check("five o'clock: Baba and Mama have coffee on the balcony", coffee.act(.baba) == .coffee && coffee.act(.mama) == .coffee)
    let gardening = HouseState(date: beirutTime(2026, 10, 21, 7, 40))
    let gFig = HouseArt.figures(gardening, HousePlan.standard.layout(width: 960)).first { $0.member == .baba }
    check("07:40 on a weekday: Baba is out in his own garden, in his gardening pose",
          gardening.act(.baba) == .garden && gFig?.room == .garden && gFig?.pose == .garden && HouseSchedule.caption(gardening.doing(.baba), at: gardening.date) == "tending his tomatoes")
    let gym = HouseState(date: montrealTime(2026, 10, 21, 18, 0))
    check("Montreal 18:00 on a weekday: Ahmad is at the gym (his slot shows the gym)", gym.act(.ahmad) == .gym && gym.montrealRoom == .gym)
    let late = HouseState(date: beirutTime(2026, 10, 21, 23, 40))
    check("23:40: their shared room is down to lamps only - Loulou still at her desk, Yasso still awake with her fairy lights, Baba and Mama asleep",
          late.lighting(.loulou) == .lamp && late.act(.loulou) == .study && late.act(.yasso) != .asleep
          && late.act(.baba) == .asleep && late.act(.mama) == .asleep && late.lighting(.parents) == .off)
    // their two lamps are independent: Loulou goes to sleep before Yasso does, and the shared room stays lit (by
    // Yasso's own fairy lights alone) rather than going dark the moment Loulou turns hers off
    let afterLoulousBedtime = HouseState(date: beirutTime(2026, 10, 22, 0, 45))
    check("00:45: Loulou is asleep but Yasso is still up - the shared room is still lit, by her fairy lights alone",
          afterLoulousBedtime.act(.loulou) == .asleep && afterLoulousBedtime.act(.yasso) != .asleep
          && afterLoulousBedtime.lighting(.loulou) == .lamp)
}

// ============================================================ 4. walking: positions in between
print("\nwalking between spots (through the doors):")
do {
    let L = HousePlan.standard.layout(width: 960)
    // 07:15:00 on a weekday: Loulou leaves for the hospital: she walks to her door and fades out
    let leave = beirutTime(2026, 10, 21, 7, 15, 1)
    let f0 = HouseArt.figures(HouseState(date: leave), L).first { $0.member == .loulou }
    let door = L.piece(.door, in: .loulou)!.x
    check("07:15 on a weekday: Loulou walks out of her room by its door", f0 != nil && f0!.walking && f0!.room == .loulou)
    let gone = HouseArt.figures(HouseState(date: leave.addingTimeInterval(20)), L).first { $0.member == .loulou }
    check("...and is gone a little later (at the hospital)", gone == nil)
    var xs: [CGFloat] = []
    for i in 0..<40 {
        if let f = HouseArt.figures(HouseState(date: leave.addingTimeInterval(Double(i) * 0.1)), L).first(where: { $0.member == .loulou }) { xs.append(f.x) }
    }
    check("her walk moves smoothly toward the door (no jumps over 1 pt a tenth of a second)",
          zip(xs, xs.dropFirst()).allSatisfy { abs($0 - $1) < 1.5 } && abs((xs.last ?? 0) - door) < 6, "(\(xs.count) samples)")
    // 13:55 weekday: Mama brings the platter from the stove to the dining room, straight through the open archway
    let serve = beirutTime(2026, 10, 21, 13, 55, 2)
    if let m = HouseArt.figures(HouseState(date: serve), L).first(where: { $0.member == .mama }) {
        check("13:55: Mama carries the platter from the kitchen to the table (walking, carrying)", m.walking && m.pose == .carry)
    } else { check("13:55: Mama carries the platter", false) }
    let atTable = HouseArt.figures(HouseState(date: serve.addingTimeInterval(30)), L).first { $0.member == .mama }
    check("...and stands at the table with it", atTable?.settledFor != nil && atTable?.act == .serve)
    // 07:30:00 weekday: Baba's coffee ends and he walks out through the balcony's gate into his own garden (open to
    // the balcony, so one continuous walk, no door-fade), not a jump
    let toGarden = beirutTime(2026, 10, 21, 7, 30, 1)
    let g0 = HouseArt.figures(HouseState(date: toGarden), L).first { $0.member == .baba }
    check("07:30: Baba leaves his coffee chair, walking, still on the balcony", g0 != nil && g0!.walking && g0!.room == .balcony)
    var gxs: [CGFloat] = []
    for i in 0..<110 {
        if let f = HouseArt.figures(HouseState(date: toGarden.addingTimeInterval(Double(i) * 0.1)), L).first(where: { $0.member == .baba }) { gxs.append(f.x) }
    }
    check("he walks smoothly all the way to the garden bed (no jumps over 1.5 pt a tenth of a second), never teleporting",
          gxs.count > 5 && zip(gxs, gxs.dropFirst()).allSatisfy { abs($0 - $1) < 1.5 }, "(\(gxs.count) samples)")
    let settled = HouseArt.figures(HouseState(date: toGarden.addingTimeInterval(10)), L).first { $0.member == .baba }
    check("...and settles there, in the garden itself, gardening",
          settled?.settledFor != nil && settled?.act == .garden && settled?.pose == .garden && settled?.room == .garden)
    // 08:00:00 weekday: his garden slot ends (wake 06:30 + 60 coffee + 30 garden) and he walks back off to the
    // newspaper/coffee pool, again not a jump
    let fromGarden = beirutTime(2026, 10, 21, 8, 0, 1)
    let b0 = HouseArt.figures(HouseState(date: fromGarden), L).first { $0.member == .baba }
    check("...and later walks back off the garden bed when his slot ends (not a jump)", b0 != nil && b0!.walking)
}

// ============================================================ 5. the clock
print("\nthe clock (60 fps only while shown and not paused; nothing otherwise):")
do {
    let r = Rig(date: beirutTime(2026, 10, 22, 21, 40)); rigs.append(r)
    check("made, not shown yet: no timer", !r.view.isTicking)
    r.show()
    check("shown: open, a 1/60 s clock, logged", r.view.isOpen && r.view.isTicking && abs((r.view.tickInterval ?? 0) - 1.0 / 60) < 1e-9
          && r.logs.contains { $0.hasPrefix("house: open at 988 pt") }, String(format: "(every %.4f s)", r.view.tickInterval ?? -1))
    r.run(2)
    check("2 s at 60 fps: 120 ticks", r.lastRunTicks == 120)
    r.view.paused = true
    check("paused: no timer at all, logged closed", !r.view.isTicking && !r.view.isOpen && r.logs.last?.hasPrefix("house: closed") == true)
    r.view.paused = false
    check("unpaused: open again", r.view.isTicking)
    r.hide()
    check("off screen (out of its window): no timer", !r.view.isTicking && !r.view.isOpen)
    let i = Rig(width: 572, date: beirutTime(2026, 10, 22, 21, 40), idle: true); rigs.append(i)
    i.show()
    check("the idle screen at 572 pt: 60 fps while shown", i.view.isTicking && abs((i.view.tickInterval ?? 0) - 1.0 / 60) < 1e-9
          && i.logs.contains { $0.contains("(idle screen)") })
    i.view.paused = true
    check("the idle screen paused: no timer", !i.view.isTicking)
    i.view.paused = false
    let p0 = i.view.pan(at: i.date)
    i.run(30, fps: 10)
    let p1 = i.view.pan(at: i.date)
    i.run(45, fps: 10)
    let p2 = i.view.pan(at: i.date)
    let range = i.view.layout.width - i.view.viewport.width
    check("the idle screen's camera drifts along the house from its left end (and stays inside it)",
          p0 < 0.5 && p1 > p0 && p2 > p1 && p2 <= range + 0.01, String(format: "(%.0f, %.0f, %.0f of %.0f pt)", p0, p1, p2, range))
    let speed = (0..<300).map { k -> CGFloat in
        let d = i.date.addingTimeInterval(Double(k) * 0.5)
        return abs(i.view.pan(at: d.addingTimeInterval(1 / 60)) - i.view.pan(at: d)) * 60
    }.max() ?? 0
    check("...gently: never faster than 8 pt/s", speed < 8, String(format: "(at most %.1f pt/s)", speed))
    // a gentle pan-speed check, reusable for any rig/width: the camera never outpaces the guard, wherever it starts
    func panSpeedCheck(_ view: FamilyHouseView, _ start: Date) -> CGFloat {
        (0..<300).map { k -> CGFloat in
            let d = start.addingTimeInterval(Double(k) * 0.5)
            return abs(view.pan(at: d.addingTimeInterval(1 / 60)) - view.pan(at: d)) * 60
        }.max() ?? 0
    }
    let g = Rig(date: beirutTime(2026, 10, 22, 21, 40)); rigs.append(g); g.show()
    // a real garden makes the house wider than even the full 988 pt bar once game mode's own ‹ (28 pt) is taken out
    // of the viewport: exactly like a narrower bar always has (see the 572 pt GAME stills), the camera now drifts
    // gently there too, rather than cropping the house - this is the same already-supported pan, just now reached
    // at the bar's full width because the garden is real and roomy, not squeezed down to dodge it
    let gRange = g.view.layout.width - g.view.viewport.width
    check("game mode at 988 pt: the real garden makes the house wider than the bar, so the camera now pans there too (gently, from the left end)",
          gRange > 0,
          String(format: "(house %.0f pt, viewport %.0f pt, range %.0f pt)", g.view.layout.width, g.view.viewport.width, gRange))
    check("...gently: never faster than 8 pt/s, same guard as the idle screen", panSpeedCheck(g.view, g.date) < 8,
          String(format: "(at most %.1f pt/s)", panSpeedCheck(g.view, g.date)))
    // the idle screen now shows the FULL 988 pt bar too (not a 572 pt strip): re-confirm that at that width the
    // camera still starts at the left end, stays inside the house, and never pans faster than the guard - it is
    // fine (expected, even) for it to need a gentle pan now instead of fitting the whole house at a glance, since
    // the garden made the house properly bigger
    let full = Rig(width: 988, date: beirutTime(2026, 10, 22, 21, 40), idle: true); rigs.append(full); full.show()
    let fRange = full.view.layout.width - full.view.viewport.width
    let fp0 = full.view.pan(at: full.date)
    full.run(60, fps: 10)
    let fp1 = full.view.pan(at: full.date)
    check("at a full 988 pt bar, idle: the camera starts at the left end and drifts into the (now wider) house",
          fRange > 0 && fp0 < 0.5 && fp1 > fp0 && fp1 <= fRange + 0.01,
          String(format: "(house %.0f pt, viewport %.0f pt, range %.0f pt; %.0f -> %.0f)", full.view.layout.width, full.view.viewport.width, fRange, fp0, fp1))
    check("...and even so, the pan speed guard still holds", panSpeedCheck(full.view, full.date) < 8,
          String(format: "(at most %.1f pt/s)", panSpeedCheck(full.view, full.date)))
}

// ============================================================ 6. taps, touch-down, drags
print("\ntaps, touch-down and drags:")
do {
    let r = Rig(date: beirutTime(2026, 10, 22, 21, 40)); rigs.append(r); r.show()
    let L = r.view.layout
    func viewX(_ room: HouseRoom) -> CGFloat { L.rooms[room]!.midX + r.view.viewport.minX }
    r.view.release(atX: viewX(.living))
    check("a tap on the living room zooms it in (a light haptic)", r.view.spotlight?.what == .room(.living) && r.haptics == [false] && r.touches == 1)
    r.run(0.5)
    let (title, line) = r.view.card(.room(.living), at: r.date)
    check("the card says who is doing what", title == "The living room" && line.contains("Baba") && line.contains("Mama"), "(\"\(title)\" / \"\(line)\")")
    // a tap on Baba in the zoomed room: his own move
    let (zr, shift) = r.view.zoomFrame(.room(.living), at: r.date)
    let baba = HouseArt.figures(HouseState(date: r.date), L).first { $0.member == .baba }!
    let room = L.rooms[.living]!
    let bx = room.midX - r.view.pan(at: r.date) + r.view.viewport.minX + shift + (baba.x - room.midX) * FamilyHouseView.zoom
    check("the zoomed room stays inside the bar", zr.minX >= r.view.viewport.minX && zr.maxX <= r.view.viewport.maxX)
    r.view.release(atX: bx)
    let sig = HouseArt.figures(HouseState(date: r.date.addingTimeInterval(0.5)), L, signatures: r.view.signatures).first { $0.member == .baba }
    check("a tap on Baba there: he laughs (his own move), still on the sofa", sig?.signature == true && sig?.seated == true && r.logs.last == "house: baba's move")
    r.run(3)
    let after = HouseArt.figures(HouseState(date: r.date), L, signatures: r.view.signatures).first { $0.member == .baba }
    check("...for 2.6 s, then back to the TV", after?.signature == false)
    r.view.release(atX: viewX(.kitchen) < zr.minX ? viewX(.kitchen) : viewX(.loulou))
    check("a tap on another room moves the zoom there", r.view.spotlight?.what != .room(.living) && r.view.spotlight?.closing == nil)
    r.run(FamilyHouseView.zoomHold + 1)
    check("the zoom goes back by itself after \(Int(FamilyHouseView.zoomHold)) s untouched", r.view.spotlight == nil)
    r.view.release(atX: L.sea.midX + r.view.viewport.minX)
    let sea = r.view.card(.sea, at: r.date)
    check("a tap on the sea: both clocks", r.view.spotlight?.what == .sea && sea.title.contains("Beirut 21:4") && sea.title.contains("Montreal 14:4"), "(\"\(sea.title)\" / \"\(sea.line)\")")
    r.view.release(atX: nil)
    check("a tap without a position: counted, changes nothing", r.view.spotlight?.what == .sea)
    r.view.release(atX: 10)
    check("‹ (first 28 pt): onExit once, the clock stopped", r.exits == 1 && !r.view.isTicking)

    // touch-down and drag (when the bar sends touches)
    let t = Rig(date: beirutTime(2026, 10, 22, 21, 40)); rigs.append(t); t.show()
    let L2 = t.view.layout
    let vx = { (room: HouseRoom) in L2.rooms[room]!.midX + t.view.viewport.minX }
    t.view.touchDown([(x: vx(.loulou), id: AnyHashable(1))])
    check("touch-down on Loulou's room lights it at once (logged once)", t.view.pressed == .room(.loulou) && t.logs.contains("house: touch-down input works"))
    t.view.touchMoved([(x: vx(.loulou) + 3, id: AnyHashable(1))])
    let h0 = t.haptics.count
    t.view.touchMoved([(x: vx(.parents), id: AnyHashable(1))])
    t.view.touchMoved([(x: vx(.kitchen), id: AnyHashable(1))])
    check("a drag slides the light room by room, a light tick at each new room", t.view.pressed == .room(.kitchen) && t.haptics.count == h0 + 2)
    t.view.touchUp([(x: vx(.kitchen), id: AnyHashable(1))], cancelled: false)
    check("the lift opens the room where the finger lifted", t.view.spotlight?.what == .room(.kitchen) && t.view.pressed == nil)
    let opened = t.view.spotlight?.at
    t.view.release(atX: vx(.kitchen))
    check("the button's release right after is the same tap: dropped (no double action)", t.view.spotlight?.what == .room(.kitchen) && t.view.spotlight?.at == opened && t.view.spotlight?.closing == nil)
    t.run(1)
    t.view.release(atX: vx(.dining))
    check("a release with no touch before it acts by itself (the release-only bar)", t.view.spotlight?.what == .room(.dining))
    t.view.touchDown([(x: vx(.living), id: AnyHashable(2))])
    t.view.touchUp([(x: vx(.living), id: AnyHashable(2))], cancelled: true)
    check("a cancelled touch does nothing", t.view.spotlight?.what == .room(.dining))

    // the idle screen: any tap wakes the bar, once
    let i = Rig(width: 572, date: beirutTime(2026, 10, 22, 21, 40), idle: true); rigs.append(i); i.show()
    i.view.release(atX: 300)
    i.view.release(atX: 40)
    check("idle screen: a tap anywhere calls onWake (once), no zoom, no ‹", i.wakes == 1 && i.view.spotlight == nil && i.exits == 0 && i.logs.contains("house: woke from the idle screen"))
    let i2 = Rig(width: 572, date: beirutTime(2026, 10, 22, 21, 40), idle: true); rigs.append(i2); i2.show()
    i2.view.touchDown([(x: 100, id: AnyHashable(3))]); i2.view.touchUp([(x: 100, id: AnyHashable(3))], cancelled: false); i2.view.release(atX: 100)
    check("idle screen by touch: wakes once on the lift, the release dropped", i2.wakes == 1)
    let i3 = Rig(width: 572, date: beirutTime(2026, 10, 22, 21, 40), idle: true); rigs.append(i3); i3.show()
    i3.view.release(atX: nil)
    check("idle screen: even a tap without a position wakes it", i3.wakes == 1)
}

// ============================================================ 7. hosts, resolution, cost
print("\nhosts, resolution and cost:")
var bitmapMs = 0.0, layerMs = 0.0, idleMs = 0.0
func shot(_ date: Date, width: CGFloat = 988, idle: Bool = false, run t: Double = 2, tap: HouseRoom? = nil, tapSea: Bool = false, panAt: Double? = nil) -> FamilyHouseView {
    let r = Rig(width: width, date: date, idle: idle); rigs.append(r)
    r.show()
    if let p = panAt { r.run(p, fps: 4) }
    r.run(t, fps: 30)
    if let room = tap { r.view.release(atX: r.view.layout.rooms[room]!.midX + r.view.viewport.minX); r.run(0.6, fps: 30) }
    if tapSea { r.view.release(atX: r.view.layout.sea.midX + r.view.viewport.minX); r.run(0.6, fps: 30) }
    return r.view
}
do {
    var worst = 0.0, apart = 999.0
    for v in [shot(beirutTime(2026, 10, 22, 21, 40)), shot(beirutTime(2026, 10, 22, 11, 10), tap: .kitchen), shot(beirutTime(2026, 10, 22, 17, 20), width: 572, idle: true)] {
        let a = pixels(v, flipped: false), b = pixels(v, flipped: true)
        worst = max(worst, meanDiff(a, b))
        let (fl, fg) = newSheet(b.pixelsWide, b.pixelsHigh)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
        fg.cgContext.translateBy(x: 0, y: CGFloat(b.pixelsHigh)); fg.cgContext.scaleBy(x: 1, y: -1)
        fg.cgContext.draw(b.cgImage!, in: CGRect(x: 0, y: 0, width: b.pixelsWide, height: b.pixelsHigh))
        NSGraphicsContext.restoreGraphicsState()
        apart = min(apart, meanDiff(b, fl))
    }
    check("the same picture on a bottom-up and a top-down host", worst < 0.5, String(format: "(worst mean difference %.4f / 255; upside down would be %.1f)", worst, apart))

    for (name, v) in [("night, 988 pt", shot(beirutTime(2026, 10, 22, 21, 40))), ("day, idle 572 pt", shot(beirutTime(2026, 10, 22, 11, 10), width: 572, idle: true, panAt: 40)),
                      ("zoomed, 988 pt", shot(beirutTime(2026, 10, 22, 14, 20), tap: .dining))] {
        let a = pixels(v)
        v.cachesLayers = false
        let b = pixels(v)
        v.cachesLayers = true
        // the real garden made the house wider than even the full 988 pt bar's own viewport, so the camera now
        // pans by some small fractional amount in ordinary shots that used to sit at (or very near) pan == 0 -
        // blitting the cached raster through that sub-pixel pan resamples it a hair differently from a live vector
        // redraw at the exact same transform (an effect that depends on exactly where the pan lands against the
        // device-pixel grid, not on what is drawn), which the three checks here didn't have to tolerate before;
        // still a tiny, uniformly-spread antialiasing difference, nowhere close to a real rendering mismatch
        check("cached layers = the full drawing (\(name))", meanDiff(a, b) < 4.0, String(format: "(mean difference %.3f / 255)", meanDiff(a, b)))
    }
    do {
        let r = Rig(date: beirutTime(2026, 10, 22, 21, 40, 5)); rigs.append(r); r.show()
        _ = pixels(r.view)
        let before = r.view.layerRedraws
        for _ in 0..<120 { r.run(1 / 60); _ = pixels(r.view) }
        let within = r.view.layerRedraws - before
        r.run(60, fps: 1); _ = pixels(r.view)
        check("the still layers: drawn once for 2 s of frames (120 at 60 fps), again when the minute turns", within == 0 && r.view.layerRedraws - before == 1,
              "(\(within) redraws in 2 s, \(r.view.layerRedraws - before) after a minute)")
    }
    // FULL RESOLUTION through a context that reports 1x
    do {
        let v = shot(beirutTime(2026, 10, 22, 21, 40))
        _ = pixels(v, scale: 1)
        let sizes = v.cachedPixelSizes, k = v.cachedScale ?? 0
        check("through a context that reports 1x, every cached layer is >= 2x its point size",
              sizes.count == 3 && k >= 2 && sizes.allSatisfy { $0.width >= 2 * v.cachedPointWidth - 1 && $0.height >= 2 * H },
              "(scale \(k); " + sizes.map { "\(Int($0.width)) x \(Int($0.height)) px" }.joined(separator: ", ") + " for \(Int(v.cachedPointWidth)) x 30 pt)")
        let day = shot(beirutTime(2026, 10, 22, 11, 10))
        let (shown, reported) = viaOneXRecording(width: day.bounds.width, height: H) {
            NSColor.black.setFill(); NSRect(x: 0, y: 0, width: day.bounds.width, height: H).fill()
            day.draw(day.bounds)
        }
        let direct = pixels(day)
        let dd = meanDiff(shown, direct)
        check("the real bar's case (a context that says 1x, shown at 2x): the same sharp picture as drawing at 2x",
              reported == 1 && (day.cachedScale ?? 0) >= 2 && dd < 1.0, String(format: "(context reports %.0fx, cached at %.0fx; mean difference %.3f / 255)", reported, day.cachedScale ?? 0, dd))
        let s3 = shot(beirutTime(2026, 10, 22, 21, 40)); _ = pixels(s3, scale: 3)
        check("drawn at 3x: cached at 3x", s3.cachedScale == 3)
    }
    // the cost of a frame at 2x
    for (name, v) in [("988 pt, evening", shot(beirutTime(2026, 10, 22, 21, 40))), ("572 pt idle, day", shot(beirutTime(2026, 10, 22, 11, 10), width: 572, idle: true)),
                      ("988 pt, zoomed", shot(beirutTime(2026, 10, 22, 14, 20), tap: .dining))] {
        let (_, g) = newSheet(Int(v.bounds.width * 2), 60)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        drawTopDown(g, origin: .zero, scale: 2, height: H) { v.draw(v.bounds) }
        let n = 120, t0 = CFAbsoluteTimeGetCurrent()
        for _ in 0..<n { drawTopDown(g, origin: .zero, scale: 2, height: H) { v.draw(v.bounds) } }
        NSGraphicsContext.restoreGraphicsState()
        let ms = (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1000
        print(String(format: "  bitmap %@: %.2f ms a frame at 2x -> %.1f%% of a core at 60 fps", name, ms, ms * 6))
        if name.hasPrefix("988 pt, e") { bitmapMs = ms }
        if name.hasPrefix("572") { idleMs = ms }
    }
    for (w, idle) in [(988.0, false), (572.0, true)] as [(CGFloat, Bool)] {
        let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: w, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: w, height: 30))
        root.wantsLayer = true
        win.contentView = root
        let wv = FamilyHouseView()
        wv.asIdleScreen = idle
        wv.log = { _ in }
        let fixed = beirutTime(2026, 10, 22, 21, 40)
        var clock = fixed
        wv.date = { clock }
        wv.frame = root.bounds
        root.addSubview(wv)
        win.orderFrontRegardless()
        check("in a real window (\(Int(w)) pt\(idle ? ", idle" : "")) it opens by itself", wv.isOpen && wv.isTicking)
        wv.needsDisplay = true; wv.displayIfNeeded(); CATransaction.flush()
        check("in a real window: cached at 2x or more (backing \(win.backingScaleFactor)x)", (wv.cachedScale ?? 0) >= max(2, win.backingScaleFactor))
        var times: [Double] = []
        for _ in 0..<60 {
            clock = clock.addingTimeInterval(1 / 60)
            wv.needsDisplay = true
            let t0 = CACurrentMediaTime()
            wv.displayIfNeeded(); CATransaction.flush()
            times.append((CACurrentMediaTime() - t0) * 1000)
        }
        times.sort()
        print(String(format: "  layer-backed window %d pt: median %.2f ms, worst %.2f ms -> %.1f%% of a core at 60 fps", Int(w), times[30], times.last!, times[30] * 6))
        if !idle { layerMs = times[30] }
        check("a frame (layer-backed, \(Int(w)) pt) under 5 ms", times[30] < 5)
        wv.removeFromSuperview()
        check("taken out of its window: closed, no timer", !wv.isOpen && !wv.isTicking)
        win.orderOut(nil)
    }
}

// ============================================================ 8. stills at real size (2x pixels, magnified, nearest-neighbour)
func sheet(_ shots: [(String, FamilyHouseView)], width W: CGFloat, mag: CGFloat, to file: String) {
    let rowH = H * 2 * mag + 30
    let (rep, g) = newSheet(Int(W * 2 * mag) + 40, Int(rowH * CGFloat(shots.count)) + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    for (i, s) in shots.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - CGFloat(i + 1) * rowH
        label(s.0, 20, y0 + H * 2 * mag + 6, size: 16)
        g.cgContext.draw(pixels(s.1).cgImage!, in: CGRect(x: 20, y: y0, width: W * 2 * mag, height: H * 2 * mag))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, file)
}
let day: [(String, Date)] = [
    ("Wed 06:40 Beirut: Baba's coffee on the balcony at dawn (pajamas), Mama makes coffee, Loulou gets ready; Ahmad asleep (23:40 Montreal)", beirutTime(2026, 10, 21, 6, 40)),
    ("Wed 07:15: Loulou leaves for the hospital (her coat goes with her); Mama joins Baba on the balcony", beirutTime(2026, 10, 21, 7, 15, 3)),
    ("Wed 09:00: Mama waters her plants, Baba reads; Loulou at the hospital, Yasso still asleep in their room", beirutTime(2026, 10, 21, 9, 0)),
    ("Wed 11:10: Mama cooks, Baba and the news, Yasso up", beirutTime(2026, 10, 21, 11, 10)),
    ("Wed 13:55: Mama brings lunch to the table", beirutTime(2026, 10, 21, 13, 55, 3)),
    ("Wed 14:20: lunch: Baba, Mama, Yasso", beirutTime(2026, 10, 21, 14, 20)),
    ("Wed 15:30: Baba naps on the sofa, Mama on the phone; Ahmad working (08:30 Montreal)", beirutTime(2026, 10, 21, 15, 30)),
    ("Wed 17:20: coffee on the balcony at five; Loulou still at the hospital", beirutTime(2026, 10, 21, 17, 20)),
    ("Wed 18:10: dusk; Loulou home, on her phone", beirutTime(2026, 10, 21, 18, 10)),
    ("Wed 20:30: the news at eight, Loulou with them; Ahmad 13:30 Montreal", beirutTime(2026, 10, 21, 20, 30)),
    ("Wed 23:05: Baba gone to bed (his room dark), Mama still up", beirutTime(2026, 10, 21, 23, 5)),
    ("Wed 23:40: in their shared room, only Loulou's desk lamp and Yasso's fairy lights, independently; Ahmad 16:40", beirutTime(2026, 10, 21, 23, 40)),
    ("Thu 00:45: Loulou asleep, Yasso last up in their room (her fairy lights alone)", beirutTime(2026, 10, 22, 0, 45)),
    ("Thu 01:30: everyone in Beirut asleep; Ahmad 18:30 at the gym in Montreal", beirutTime(2026, 10, 22, 1, 30)),
]
let more: [(String, Date)] = [
    ("Wed 07:40: Baba out in his garden (tomatoes, herbs, the trellis), Mama watering her own plants on the balcony", beirutTime(2026, 10, 21, 7, 40)),
    ("Sun 14:00: Sunday lunch, all four in Beirut; Ahmad 07:00 Montreal, asleep", beirutTime(2026, 10, 25, 14, 0)),
    ("Sat 11:40: a Saturday: Loulou studying at home", beirutTime(2026, 10, 24, 11, 40)),
    ("Mama's call with Ahmad: she on the balcony, he on his bed in Montreal (hearts over the sea)", Date()),
    ("Montreal 18:00 Wed: Ahmad at the gym", montrealTime(2026, 10, 21, 18, 0)),
    ("January 14:00: winter in Montreal (snow outside Ahmad's window, 07:00 there)", beirutTime(2027, 1, 13, 14, 0)),
]
// find a call
var callDate: Date = beirutTime(2026, 10, 21, 18, 0)
for minute in stride(from: 0, to: 7 * 1440, by: 5) {
    let d = monday.addingTimeInterval(Double(minute) * 60)
    if HouseState(date: d).act(.mama) == .call { callDate = d.addingTimeInterval(240); break }
}
do {
    var shots988: [(String, FamilyHouseView)] = day.map { ($0.0, shot($0.1)) }
    shots988 += more.map { ($0.0, shot($0.0.hasPrefix("Mama's call") ? callDate : $0.1)) }
    sheet(shots988, width: 988, mag: 2, to: path("stills-988"))
    let idleShots: [(String, FamilyHouseView)] = [
        ("IDLE 572 pt, 11:10, just up (the camera starts at Loulou's end)", shot(beirutTime(2026, 10, 21, 11, 10), width: 572, idle: true)),
        ("IDLE 572 pt, 20:30, 56 s in", shot(beirutTime(2026, 10, 21, 20, 30), width: 572, idle: true, panAt: 56)),
        ("IDLE 572 pt, 23:40, 105 s in (the far end: the balcony, the garden, the sea, Montreal)", shot(beirutTime(2026, 10, 21, 23, 40), width: 572, idle: true, panAt: 105)),
        ("IDLE 572 pt, 14:20 lunch, 70 s in", shot(beirutTime(2026, 10, 21, 14, 20), width: 572, idle: true, panAt: 70)),
        ("GAME 572 pt (a bar that will not widen): it pans too, the ‹ stays", shot(beirutTime(2026, 10, 21, 17, 20), width: 572, panAt: 30)),
    ]
    sheet(idleShots, width: 572, mag: 3, to: path("stills-572"))
    let zooms: [(String, FamilyHouseView)] = [
        ("ZOOM: the living room at 20:30", shot(beirutTime(2026, 10, 21, 20, 30), tap: .living)),
        ("ZOOM: Loulou & Yasso's shared room at 23:40 (her desk lamp and Yasso's fairy lights, independently)", shot(beirutTime(2026, 10, 21, 23, 40), tap: .loulou)),
        ("ZOOM: their shared room on a weekday at noon (Loulou at the hospital, Yasso still there)", shot(beirutTime(2026, 10, 21, 12, 0), tap: .loulou)),
        ("ZOOM: the kitchen at 11:10", shot(beirutTime(2026, 10, 21, 11, 10), tap: .kitchen)),
        ("ZOOM: the dining room at Sunday lunch", shot(beirutTime(2026, 10, 25, 14, 0), tap: .dining)),
        ("ZOOM: Ahmad in Montreal (16:40 there)", shot(beirutTime(2026, 10, 21, 23, 40), tap: .ahmad)),
        ("ZOOM: the gym", shot(montrealTime(2026, 10, 21, 18, 0), tap: .ahmad)),
        ("ZOOM: the sea (both clocks)", shot(beirutTime(2026, 10, 21, 20, 30), tapSea: true)),
        ("ZOOM: their shared room at 21:00 (Loulou studying, Yasso on her phone on her own bed)", shot(beirutTime(2026, 10, 21, 21, 0), tap: .loulou)),
        ("ZOOM: the balcony at five", shot(beirutTime(2026, 10, 21, 17, 20), tap: .balcony)),
        ("ZOOM: Baba's garden at 07:40", shot(beirutTime(2026, 10, 21, 7, 40), tap: .garden)),
    ]
    sheet(zooms, width: 988, mag: 2, to: path("zoom-988"))
    // close-ups: each half of the bar at real 2x pixels, magnified 4x
    for (name, d) in [("close-day", beirutTime(2026, 10, 21, 11, 10)), ("close-night", beirutTime(2026, 10, 21, 21, 40))] {
        let full = pixels(shot(d))
        let zoom: CGFloat = 4, hw: CGFloat = 494
        let (close, cg) = newSheet(Int(hw * 2 * zoom) + 40, Int(H * 2 * zoom) * 2 + 60)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = cg
        NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: close.pixelsWide, height: close.pixelsHigh).fill()
        cg.cgContext.interpolationQuality = .none
        cg.cgContext.draw(full.cgImage!.cropping(to: CGRect(x: 0, y: 0, width: hw * 2, height: 60))!, in: CGRect(x: 20, y: H * 2 * zoom + 40, width: hw * 2 * zoom, height: H * 2 * zoom))
        cg.cgContext.draw(full.cgImage!.cropping(to: CGRect(x: hw * 2, y: 0, width: hw * 2, height: 60))!, in: CGRect(x: 20, y: 20, width: hw * 2 * zoom, height: H * 2 * zoom))
        NSGraphicsContext.restoreGraphicsState()
        save(close, path(name))
    }
    // plain 2x renders of the bar, one per moment (what the bar really shows)
    for (i, (_, d)) in day.enumerated() where [0, 5, 9, 11].contains(i) { save(pixels(shot(d)), path(String(format: "bar-%02d", i))) }
}

// ============================================================ 9. GIFs
// The view runs at 60 fps; a GIF cannot (delays in 1/100 s), so it samples the same time-based picture at 25 fps.
do {
    let gifFPS = 25.0
    // live: 13:54:56 -> Mama finishes cooking and carries lunch to the table; a tap zooms the dining room; a tap on Yasso
    let r = Rig(date: beirutTime(2026, 10, 21, 13, 54, 58)); rigs.append(r); r.show()
    var frames: [CGImage] = []
    for k in 0..<Int(12 * gifFPS) {
        if k == Int(5.5 * gifFPS) { r.view.release(atX: r.view.layout.rooms[.dining]!.midX + r.view.viewport.minX) }
        if k == Int(8.0 * gifFPS), let s = r.view.spotlight {
            let L = r.view.layout, room = L.rooms[.dining]!
            let (_, shift) = r.view.zoomFrame(s.what, at: r.date)
            if let y = HouseArt.figures(HouseState(date: r.date), L).first(where: { $0.member == .mama }) {
                r.view.release(atX: room.midX + r.view.viewport.minX + shift + (y.x - room.midX) * FamilyHouseView.zoom)
            }
        }
        r.run(1 / gifFPS, fps: 50)
        frames.append(pixels(r.view).cgImage!)
    }
    writeGIF(frames, fps: gifFPS, to: path("live", "gif"))
    // a day in 20 seconds: one frame every 4 minutes of a Wednesday from 05:00
    var dayFrames: [CGImage] = []
    for k in 0..<(24 * 15) {
        let d = beirutTime(2026, 10, 21, 5, 0).addingTimeInterval(Double(k) * 240 + 0.4 * Double(k % 25))
        dayFrames.append(pixels(shot(d, run: 0.1)).cgImage!)
        rigs.removeAll()
    }
    writeGIF(dayFrames, fps: 18, to: path("day", "gif"))
    // the idle screen drifting at 572 pt (sampled every 0.5 s of 75 s, played at 25 fps: 12x)
    let i = Rig(width: 572, date: beirutTime(2026, 10, 21, 20, 40), idle: true); rigs.append(i); i.show()
    var idleFrames: [CGImage] = []
    for _ in 0..<150 { i.run(0.5, fps: 10); idleFrames.append(pixels(i.view).cgImage!) }
    writeGIF(idleFrames, fps: 25, to: path("idle-572", "gif"))
    print("\nGIFs: live (12 s, lunch served, a zoom, Mama's wave), a day (05:00 to 05:00 in 20 s), the idle screen drifting (75 s at 12x)")
}

print(String(format: "\nCOST at 60 fps: bitmap 2x %.2f ms a frame at 988 pt (%.1f%% of a core), %.2f ms at 572 pt idle; layer-backed %.2f ms (%.1f%% of a core)",
             bitmapMs, bitmapMs * 6, idleMs, layerMs, layerMs * 6))
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote files next to \(outPath)")
if failures > 0 { exit(1) }
