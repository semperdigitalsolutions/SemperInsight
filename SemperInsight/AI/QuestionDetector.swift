import Foundation

struct QuestionAnalysis {
    let isQuestion: Bool
    let questionText: String?
    let confidence: Double  // 0.0–1.0
}

struct QuestionDetector {

    /// Minimum character length to consider for question detection.
    /// Short fragments like "Yes" or "OK" are never questions.
    private let minimumLength = 10

    /// Interrogative words/phrases that signal a question when they START a sentence.
    private let interrogativeOpeners: [String] = [
        "what ", "how ", "where ", "why ", "when ", "which ", "who ",
        "can you ", "could you ", "would you ", "do you ", "did you ",
        "have you ", "are you ", "is there ", "was there ",
        "tell me ", "describe ", "explain ", "give me ", "walk me through ",
        "talk about ", "share ", "elaborate ",
    ]

    /// Anti-patterns: interrogative opener + first-person subject = answer, not question.
    /// e.g. "What I would do is..." or "How we handled that..."
    private let firstPersonSubjects: [String] = [
        "i ", "i'm ", "i've ", "i'd ", "i'll ",
        "we ", "we're ", "we've ", "we'd ", "we'll ",
        "my ", "our ",
    ]

    func analyze(_ text: String) -> QuestionAnalysis {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        guard trimmed.count >= minimumLength else {
            return QuestionAnalysis(isQuestion: false, questionText: nil, confidence: 0)
        }

        // Check 1: Explicit question mark (highest confidence)
        if trimmed.hasSuffix("?") {
            return QuestionAnalysis(isQuestion: true, questionText: trimmed, confidence: 0.95)
        }

        // Check 2: Starts with interrogative word/phrase
        let lowered = trimmed.lowercased()
        for opener in interrogativeOpeners {
            if lowered.hasPrefix(opener) {
                // Anti-pattern: interrogative + first-person subject = answer, not question
                let afterOpener = String(lowered.dropFirst(opener.count))
                if firstPersonSubjects.contains(where: { afterOpener.hasPrefix($0) }) {
                    return QuestionAnalysis(isQuestion: false, questionText: nil, confidence: 0)
                }
                return QuestionAnalysis(isQuestion: true, questionText: trimmed, confidence: 0.8)
            }
        }

        // Not detected as a question
        return QuestionAnalysis(isQuestion: false, questionText: nil, confidence: 0)
    }
}
