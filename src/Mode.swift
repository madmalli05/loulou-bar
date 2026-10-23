import Foundation

/// The bar's modes, in the order the switcher shows them. (Its own file so the preview tools, which compile
/// everything except main.swift, can use it too.)
enum Mode: Int, CaseIterable {
    case study, horizon, clinical, labs, life, game, explore, quiz
    var glyph: String {
        switch self {
        case .study:    return "📚"
        case .horizon:  return "📅"
        case .clinical: return "💊"
        case .labs:     return "🧪"
        case .life:     return "🌍"
        case .game:     return "🎮"
        case .explore:  return "✨"
        case .quiz:     return "🧠"
        }
    }
}
