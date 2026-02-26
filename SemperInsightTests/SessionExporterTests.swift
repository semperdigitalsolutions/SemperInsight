import XCTest
@testable import SemperInsight

final class SessionExporterTests: XCTestCase {

    private let testDate = Date(timeIntervalSince1970: 1700000000) // 2023-11-14

    func testExportWithAllSessionTypesProducesCorrectHeaders() {
        let sessionHeaders: [(SessionType, String)] = [
            (.interview, "AI Coaching Responses"),
            (.meeting, "Meeting Notes & Insights"),
            (.phoneCall, "Call Notes"),
            (.general, "AI Responses"),
        ]

        for (type, expectedHeader) in sessionHeaders {
            let md = SessionExporter.exportAsMarkdown(
                transcript: "Test transcript",
                responses: [],
                sessionDate: testDate,
                sessionType: type
            )

            XCTAssertTrue(md.contains("## \(expectedHeader)"), "Session type \(type.rawValue) should contain header '\(expectedHeader)'")
            XCTAssertTrue(md.contains(type.exportTitle), "Should use exportTitle for session type \(type.rawValue)")
        }
    }

    func testEmptyTranscriptProducesPlaceholder() {
        let md = SessionExporter.exportAsMarkdown(
            transcript: "",
            responses: [],
            sessionDate: testDate
        )

        XCTAssertTrue(md.contains("_No transcript recorded._"))
    }

    func testEmptyResponsesProducesPlaceholder() {
        let md = SessionExporter.exportAsMarkdown(
            transcript: "Some transcript",
            responses: [],
            sessionDate: testDate
        )

        XCTAssertTrue(md.contains("_No AI responses generated._"))
    }

    func testPreSessionContextIncludedWhenProvided() {
        let md = SessionExporter.exportAsMarkdown(
            transcript: "Test",
            responses: [],
            sessionDate: testDate,
            preSessionContext: "I am interviewing for a senior role at Acme Corp."
        )

        XCTAssertTrue(md.contains("## Background Context"))
        XCTAssertTrue(md.contains("Acme Corp"))
    }

    func testPreSessionContextOmittedWhenEmpty() {
        let md = SessionExporter.exportAsMarkdown(
            transcript: "Test",
            responses: [],
            sessionDate: testDate,
            preSessionContext: ""
        )

        XCTAssertFalse(md.contains("## Background Context"))
    }

    func testMultipleResponsesNumberedCorrectly() {
        let responses = [
            AIResponse(topic: "Topic 1", talkingPoints: ["Point A"], timestamp: testDate, rawText: "", refinedQuestion: nil),
            AIResponse(topic: "Topic 2", talkingPoints: ["Point B", "Point C"], timestamp: testDate, rawText: "", refinedQuestion: nil),
        ]

        let md = SessionExporter.exportAsMarkdown(
            transcript: "Some words",
            responses: responses,
            sessionDate: testDate
        )

        XCTAssertTrue(md.contains("### Response 1"))
        XCTAssertTrue(md.contains("### Response 2"))
        XCTAssertTrue(md.contains("**Topic:** Topic 1"))
        XCTAssertTrue(md.contains("**Topic:** Topic 2"))
        XCTAssertTrue(md.contains("1. Point A"))
        XCTAssertTrue(md.contains("1. Point B"))
        XCTAssertTrue(md.contains("2. Point C"))
    }
}
