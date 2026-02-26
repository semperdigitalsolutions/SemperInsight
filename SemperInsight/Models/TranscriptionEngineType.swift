import Foundation

enum TranscriptionEngineType: String, CaseIterable {
    case appleSpeech = "apple"

    var displayName: String {
        switch self {
        case .appleSpeech: "Apple Speech (Built-in)"
        }
    }
}
