import Cocoa
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)
func newSheet(_ w: Int, _ h: Int) -> (NSBitmapImageRep, NSGraphicsContext) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return (r, NSGraphicsContext(bitmapImageRep: r)!)
}
func bench(_ name: String, _ body: () -> Void) {
    let (_, g) = newSheet(1976, 60)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    let cg = g.cgContext
    cg.scaleBy(x: 2, y: 2); cg.translateBy(x: 0, y: 30); cg.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
    body()
    let n = 60, t0 = CACurrentMediaTime()
    for _ in 0..<n { body() }
    NSGraphicsContext.restoreGraphicsState()
    print(String(format: "  %-28@ %.3f ms", name as NSString, (CACurrentMediaTime() - t0) / Double(n) * 1000))
}
let r = NSRect(x: 0, y: 0, width: 988, height: 30)
let sc = CelebrationScenery()
let tl = CelebrationTimeline(); tl.load(FamilyDabkeArt.plan(sessions: 4, width: 988)); tl.advance(to: 1.83)
bench("dabke full frame") { FamilyDabkeArt.draw(tl, sessions: 4, outfit: .none, headphones: false, in: r, scenery: sc) }
bench("terrace blit") { CelebrationArt.scenery(sc, "dabke.terrace", in: r) {} }
bench("dabke line") { FamilyArt.dabkeLine(FamilyDabkeArt.dancers, leadX: 300, feet: 29.4, t: 1.53) }
bench("bulbs paint (cache build)") { FamilyDabkeArt.paintBulbs(width: 988, set: -1) }
let (card, font) = FamilyDabkeArt.card(4, width: 988)
bench("caption pop") { FamilyMomentArt.caption(FamilyDabkeArt.caption(4), font: font, in: card, rim: DiscoArt.warm[0], age: 0.03) }
bench("caption settled") { FamilyMomentArt.caption(FamilyDabkeArt.caption(4), font: font, in: card, rim: DiscoArt.warm[0], age: 1.0) }
bench("confetti") { MascotArt.drawConfetti(tl.confetti) }
bench("mug") { MascotArt.draw(MascotPose(), feet: CGPoint(x: 900, y: 20.8), height: 12.5) }
bench("tray") { FamilyArt.drawProp(.tray, at: CGPoint(x: 880, y: 19.8), t: 1.0) }
bench("twinkles") { FamilyMomentArt.twinkles(in: NSRect(x: 130, y: 6.5, width: 680, height: 6), seed: 5, count: 9, t: 1.0) }
bench("glow x10") { for i in 0..<10 { FamilyMomentArt.glow(at: CGPoint(x: 100 + i * 20, y: 10), radius: 3, color: .yellow, alpha: 0.5) } }
let gsc = CelebrationScenery(), sp = FamilyMomentSprites()
bench("night 4.5 full") { GoodNightArt.draw(t: 4.5, outfit: .none, headphones: false, in: r, scenery: gsc, sprites: sp) }
bench("night 12.9 full") { GoodNightArt.draw(t: 12.9, outfit: .none, headphones: false, in: r, scenery: gsc, sprites: sp) }
let L = NightLayout(width: 988)
bench("night figures 4.5") {
    for f in GoodNightArt.figures(t: 4.5, L) { FamilyArt.draw(f.member, pose: f.pose, feet: CGPoint(x: f.x, y: 29.4), t: f.poseT, facing: f.facing, outfit: .pajamas, walking: f.walking) }
}
bench("bubble") { FamilyMomentArt.drawBubble("Tisbahi 3ala kheir 💪", head: CGPoint(x: 600, y: 9), side: -1, clear: 8, width: 988, age: 0.5, life: 1.25) }
bench("tinted person") { FamilyMomentArt.person(dark: 0.8, in: FamilyMomentArt.personBox(400)) { FamilyArt.draw(.loulou, pose: .walk, feet: CGPoint(x: 400, y: 29.4), t: 1, outfit: .pajamas, walking: true) } }
bench("plain person") { FamilyArt.draw(.loulou, pose: .walk, feet: CGPoint(x: 400, y: 29.4), t: 1, outfit: .pajamas, walking: true) }
bench("dark overlay salon") {
    let g = NSGraphicsContext.current!.cgContext
    g.saveGState(); g.clip(to: L.lightRect(.salon)); g.setAlpha(1)
    CelebrationArt.scenery(gsc, "night.dark", in: r) { GoodNightArt.paintNight(L, lit: false, in: r) }
    g.restoreGState()
}
