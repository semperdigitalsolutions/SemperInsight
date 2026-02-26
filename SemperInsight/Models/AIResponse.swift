import Foundation

struct AIResponse: Identifiable {
    let id = UUID()
    let topic: String
    let talkingPoints: [String]
    let timestamp: Date
    let rawText: String
    let refinedQuestion: String?
}
