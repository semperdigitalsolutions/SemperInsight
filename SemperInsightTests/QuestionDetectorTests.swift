import XCTest
@testable import SemperInsight

final class QuestionDetectorTests: XCTestCase {

    func testDetectsExplicitQuestionMark() {
        let detector = QuestionDetector()
        let result = detector.analyze("Where would you use useMemo in React?")
        XCTAssertTrue(result.isQuestion)
        XCTAssertEqual(result.questionText, "Where would you use useMemo in React?")
    }

    func testDetectsInterrogativeOpener() {
        let detector = QuestionDetector()

        let cases = [
            "What is your experience with distributed systems",
            "How do you handle technical debt",
            "Why would you choose microservices over monolith",
            "Can you explain the SOLID principles",
            "Tell me about a time you led a team",
            "Describe your approach to testing",
            "Explain how garbage collection works",
            "Give me some examples of state management in React",
            "Walk me through your deployment process",
        ]

        for text in cases {
            let result = detector.analyze(text)
            XCTAssertTrue(result.isQuestion, "Should detect as question: '\(text)'")
        }
    }

    func testDoesNotFlagAnswerText() {
        let detector = QuestionDetector()

        let answers = [
            "So I would use useState for local component state",
            "In my experience with React, I found that",
            "The main advantage of TypeScript is type safety",
            "I implemented a CI/CD pipeline using GitHub Actions",
        ]

        for text in answers {
            let result = detector.analyze(text)
            XCTAssertFalse(result.isQuestion, "Should NOT detect as question: '\(text)'")
        }
    }

    func testDetectsRepeatBackAsQuestion() {
        // When user repeats "So you want to know about X?" — has ? so it IS detected
        let detector = QuestionDetector()
        let result = detector.analyze("So you want to know about state management in React?")
        XCTAssertTrue(result.isQuestion)
    }

    func testHandlesEmptyAndShortText() {
        let detector = QuestionDetector()

        XCTAssertFalse(detector.analyze("").isQuestion)
        XCTAssertFalse(detector.analyze("Hi").isQuestion)
        XCTAssertFalse(detector.analyze("Yes").isQuestion)
    }

    func testExtractsCleanQuestionText() {
        let detector = QuestionDetector()
        let result = detector.analyze("  What is React and why would you use it?  ")
        XCTAssertTrue(result.isQuestion)
        XCTAssertEqual(result.questionText, "What is React and why would you use it?")
    }

    func testDoesNotDetectCasualQuestionWords() {
        // "what" buried mid-sentence in an answer shouldn't trigger
        let detector = QuestionDetector()
        let result = detector.analyze("I know what the best approach is for this kind of problem")
        XCTAssertFalse(result.isQuestion)
    }
}
