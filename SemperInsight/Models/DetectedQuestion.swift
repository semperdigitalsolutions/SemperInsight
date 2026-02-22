import Foundation

enum QuestionStatus: String, Codable {
    case detected       // Heuristic flagged it, AI hasn't confirmed yet
    case aiConfirmed    // AI confirmed and refined the question text
    case answering      // User is currently responding to this question
    case answered       // Next question detected, this one is done
}

struct DetectedQuestion: Identifiable {
    let id: UUID
    let rawText: String
    var refinedText: String?
    let detectedAt: Date
    var status: QuestionStatus

    /// Best available question text — refined if available, otherwise raw
    var displayText: String {
        refinedText ?? rawText
    }

    init(rawText: String) {
        self.id = UUID()
        self.rawText = rawText
        self.refinedText = nil
        self.detectedAt = Date()
        self.status = .detected
    }
}
