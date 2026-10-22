import Foundation

// ===========================================================================
// The coffee-cup reading (v1.24). In Lebanon you turn the finished cup of coffee
// over onto its saucer, wait for the grounds to settle, and someone reads the
// shapes they left: a bird is good news, a fish is luck, a road is a journey, an
// eye means someone envies you. During a break, the first tap on the mug turns
// it over and the bar reads her fortune.
//
// Every fortune fits the pomodoro bar at 13pt semibold beside the mug (the
// preview measures them). No fortune comes back until she has seen them all:
// the rest of the shuffled deck is kept in UserDefaults (never ~/Documents).
// ===========================================================================

enum Fortunes {
    static let all: [String] = [
        "🐦 A bird… good news is flying to you",
        "🐟 A fish! Luck swims your way today",
        "🛣️ A long road… it leads to residency",
        "❤️ A heart… someone is thinking of you",
        "🧿 An eye… someone envies your notes",
        "⛰️ A mountain: an exam you will climb",
        "🌳 A tree… you're growing into a doctor",
        "🐎 A horse: a wish is galloping in",
        "🔑 A key… the answer will come to you",
        "🪜 A ladder: one step up, then the next",
        "⭐ A star… your attending will notice",
        "🌙 A moon… someone keeps a sweet secret",
        "☀️ A sun: a bright day, a brighter mind",
        "🚪 A door is opening… walk right in",
        "🐍 A snake: one tricky question. You got it",
        "🕊️ A dove: peace after this exam",
        "🦋 A butterfly… a change for the better",
        "💐 Flowers… someone will celebrate you",
        "👑 A crown: top of the class, habibti",
        "✉️ A letter… good news in your inbox",
        "⚓ An anchor: steadier than you think",
        "🌲 A cedar… strong roots, like home",
        "🐪 A camel: patience, it pays off soon",
        "⛵ A boat… a trip is coming your way",
        "🌉 A bridge: from lectures to the wards",
        "💍 A ring?! Teta will be so happy",
        "☕ Clear grounds: a calm, easy week",
        "🩺 A stethoscope… good news to hear",
        "🫀 A strong heartbeat: you're ready",
        "📖 An open book: it all clicks today",
        "👣 Footsteps… a visitor is on the way",
        "💰 Little dots: money is on its way",
        "🦁 A lion: you'll be brave on rounds",
        "🌈 A rainbow: sunshine after the exam",
        "🐝 A bee: busy now, sweet results later",
        "✈️ A plane… Montreal misses you",
        "🐢 A turtle: slow and steady passes",
        "🍀 A clover: lucky on the MCQs",
        "🎓 A cap… I see a graduation. Yours",
        "🌟 So many stars: Dr. Loulou, it's written",
        "🌸 A flower: your family is proud of you",
        "🫖 A teapot: guests and sweets at home",
        // v1.32, Ahmad: "keep it Lebanese, add about 40 more": the white cup (a pure heart), the letter in the
        // grounds, Fairuz with the morning coffee, the moteur, the Corniche, Raouche, Baalbek, Sannine, Jbeil, Faraya,
        // Teta's tabbouleh, manoushe and knefeh, and the wards.
        "🤍 A white cup: your heart is pure",
        "✨ Inshallah khayr: only good things",
        "🔤 An L in the grounds… L for Loulou!",
        "🌿 Za'atar: a sharp mind for the exam",
        "🫓 A manoushe: Sunday breakfast at home",
        "🍯 Knefeh! Something sweet is coming",
        "💃 A dabke circle: a wedding is coming",
        "🎶 Fairuz in the morning: a good day",
        "💡 A lightbulb: the power stays on today",
        "⚡ A moteur: your energy never cuts out",
        "🌊 The Corniche: a long walk, a clear head",
        "🪨 Raouche: steady against every wave",
        "🏛️ Baalbek: you're building something big",
        "🏔️ Snow on Sannine: a fresh start",
        "🍋 A lemon: tabbouleh at Teta's soon",
        "🫒 An olive branch: peace with a friend",
        "🍇 Grapes: a sweet season is coming",
        "🐕 A dog: a loyal friend by your side",
        "🦉 An owl: wisdom for the next exam",
        "🐈 A cat: a sneaky question. You'll spot it",
        "🔔 A bell: news is ringing your way",
        "☂️ An umbrella: you are protected",
        "🏠 A house: a new home, mabrouk",
        "✋ A hand: someone will help you out",
        "🪞 A mirror: be proud of who you see",
        "🌴 A palm tree: a day by the sea",
        "🐠 Little fish: lots of small wins",
        "🎁 A gift: a surprise from abroad",
        "📞 A phone: a long call with family",
        "🌹 A rose: someone admires you quietly",
        "🧭 A compass: you'll find your specialty",
        "🏆 A trophy: you'll win this one",
        "🔬 A microscope: no detail escapes you",
        "💉 A syringe: a perfect first IV",
        "🧠 A brain: neuro finally makes sense",
        "🦴 A bone: anatomy, all memorized",
        "🩻 An X-ray: you'll see right through it",
        "☕ Ahwe with Mama: a good talk this week",
        "🥙 A shawarma: a late-night treat, earned",
        "🌅 Sunrise over Jbeil: a new beginning",
        "⛷️ Skis: a weekend up in Faraya",
        "🦅 An eagle: you'll rise above it all",
        "🌶️ A chili: a spicy rotation ahead",
        "🎂 A cake: a family celebration soon",
    ]
}

/// Deals the fortunes in a shuffled order and never repeats one until all have been read.
final class FortuneDeck {
    static let key = "mugFortuneDeck"
    private let load: () -> [Int]
    private let save: ([Int]) -> Void
    private let random: (Int) -> Int          // 0 ..< n

    /// The rest of the deck lives in UserDefaults; the preview passes a store in memory instead.
    init(load: @escaping () -> [Int] = { UserDefaults.standard.array(forKey: FortuneDeck.key) as? [Int] ?? [] },
         save: @escaping ([Int]) -> Void = { UserDefaults.standard.set($0, forKey: FortuneDeck.key) },
         random: @escaping (Int) -> Int = { Int.random(in: 0..<$0) }) {
        self.load = load
        self.save = save
        self.random = random
    }

    /// The next fortune, and its number (for the log: which one, never the text).
    func draw() -> (index: Int, text: String) {
        let n = Fortunes.all.count
        var left = load().filter { $0 >= 0 && $0 < n }
        if left.isEmpty { left = shuffled(after: nil) }
        let i = left.removeFirst()
        if left.isEmpty { left = shuffled(after: i) }      // the next round starts now, and not with this one
        save(left)
        return (i, Fortunes.all[i])
    }

    private func shuffled(after last: Int?) -> [Int] {
        var d = Array(0..<Fortunes.all.count)
        for i in stride(from: d.count - 1, to: 0, by: -1) { d.swapAt(i, random(i + 1)) }
        if d.count > 1, d.first == last { d.swapAt(0, d.count - 1) }
        return d
    }
}
