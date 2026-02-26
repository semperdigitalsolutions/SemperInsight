import SwiftUI

@Observable
@MainActor
final class Configuration {
    static let shared = Configuration()

    // AI Settings
    @ObservationIgnored @AppStorage("selectedProvider") var selectedProvider: String = AIProviderType.minimax.rawValue
    @ObservationIgnored @AppStorage("selectedModel") var selectedModel: String = AIProviderType.minimax.defaultModel
    @ObservationIgnored @AppStorage("responseInterval") var responseInterval: Double = 15.0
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
