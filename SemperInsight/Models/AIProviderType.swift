import Foundation

enum AIProviderType: String, CaseIterable, Codable {
    case minimax = "minimax"
    case openai = "openai"
    case anthropic = "anthropic"
    case gemini = "gemini"

    var displayName: String {
        switch self {
        case .minimax: "MiniMax"
        case .openai: "OpenAI"
        case .anthropic: "Anthropic"
        case .gemini: "Google Gemini"
        }
    }

    var defaultModel: String {
        switch self {
        case .minimax: "MiniMax-M2.5-highspeed"
        case .openai: "gpt-4o"
        case .anthropic: "claude-sonnet-4-5-20250514"
        case .gemini: "gemini-2.0-flash"
        }
    }

    var availableModels: [String] {
        switch self {
        case .minimax: ["MiniMax-M2.5-highspeed", "MiniMax-M2.5", "MiniMax-M2.1-highspeed", "MiniMax-M2.1", "MiniMax-M2", "M2-her"]
        case .openai: ["gpt-4o", "gpt-4o-mini"]
        case .anthropic: ["claude-sonnet-4-5-20250514", "claude-haiku-4-5-20251001"]
        case .gemini: ["gemini-2.0-flash", "gemini-2.5-pro"]
        }
    }
}
