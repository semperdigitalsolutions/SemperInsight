import SwiftUI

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

enum TranscriptionEngineType: String, CaseIterable {
    case appleSpeech = "apple"
    case whisperKit = "whisperkit"

    var displayName: String {
        switch self {
        case .appleSpeech: "Apple Speech (Built-in)"
        case .whisperKit: "WhisperKit (Higher Accuracy)"
        }
    }
}

enum SessionType: String, CaseIterable, Codable, Identifiable {
    case interview = "interview"
    case phoneCall = "phone-call"
    case meeting = "meeting"
    case general = "general"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .interview: "Interview"
        case .phoneCall: "Phone Call"
        case .meeting: "Meeting"
        case .general: "General"
        }
    }

    var iconName: String {
        switch self {
        case .interview: "person.2.fill"
        case .phoneCall: "phone.fill"
        case .meeting: "rectangle.3.group.bubble.fill"
        case .general: "sparkles"
        }
    }

    var defaultPromptId: String {
        switch self {
        case .interview: "expert-coach"
        case .phoneCall: "phone-assistant"
        case .meeting: "meeting-assistant"
        case .general: "general-assistant"
        }
    }

    var sessionLabel: String {
        switch self {
        case .interview: "Interview Session"
        case .phoneCall: "Phone Call"
        case .meeting: "Meeting"
        case .general: "Session"
        }
    }

    var exportTitle: String {
        switch self {
        case .interview: "Interview Session"
        case .phoneCall: "Phone Call"
        case .meeting: "Meeting Notes"
        case .general: "Session"
        }
    }
}

@Observable
final class Configuration: @unchecked Sendable {
    @MainActor static let shared = Configuration()

    // AI Settings
    @ObservationIgnored @AppStorage("selectedProvider") var selectedProvider: String = AIProviderType.minimax.rawValue
    @ObservationIgnored @AppStorage("selectedModel") var selectedModel: String = AIProviderType.minimax.defaultModel
    @ObservationIgnored @AppStorage("responseInterval") var responseInterval: Double = 15.0
    @ObservationIgnored @AppStorage("transcriptionChunkInterval") var transcriptionChunkInterval: Double = 5.0
    @ObservationIgnored @AppStorage("conversationMemoryDepth") var conversationMemoryDepth: Int = 5
    @ObservationIgnored @AppStorage("temperature") var temperature: Double = 0.7
    @ObservationIgnored @AppStorage("maxTokens") var maxTokens: Int = 2048
    @ObservationIgnored @AppStorage("selectedPromptId") var selectedPromptId: String = "auto"
    @ObservationIgnored @AppStorage("sessionType") var sessionTypeRaw: String = SessionType.interview.rawValue
    @ObservationIgnored @AppStorage("preSessionContext") var preSessionContext: String = ""

    // Audio Settings
    @ObservationIgnored @AppStorage("transcriptionEngine") var transcriptionEngine: String = TranscriptionEngineType.appleSpeech.rawValue
    @ObservationIgnored @AppStorage("speechLanguage") var speechLanguage: String = "en-US"

    // UI Settings
    @ObservationIgnored @AppStorage("overlayOpacity") var overlayOpacity: Double = 0.9
    @ObservationIgnored @AppStorage("launchAtLogin") var launchAtLogin: Bool = false

    // Session Settings
    @ObservationIgnored @AppStorage("autoSaveSession") var autoSaveSession: Bool = false
    @ObservationIgnored @AppStorage("sessionSaveDirectory") var sessionSaveDirectory: String = "~/Documents/SemperInsight/Sessions/"

    // Onboarding
    @ObservationIgnored @AppStorage("hasCompletedOnboarding") var hasCompletedOnboarding: Bool = false

    var providerType: AIProviderType {
        get { AIProviderType(rawValue: selectedProvider) ?? .minimax }
        set { selectedProvider = newValue.rawValue }
    }

    var engineType: TranscriptionEngineType {
        get { TranscriptionEngineType(rawValue: transcriptionEngine) ?? .appleSpeech }
        set { transcriptionEngine = newValue.rawValue }
    }

    var sessionType: SessionType {
        get { SessionType(rawValue: sessionTypeRaw) ?? .interview }
        set { sessionTypeRaw = newValue.rawValue }
    }

    private init() {}
}
