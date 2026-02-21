import XCTest
@testable import SemperInsight

final class ResponseParserTests: XCTestCase {

    func testParsesStructuredResponse() {
        let input = """
        TOPIC: What is your experience with distributed systems?
        1. I have extensive experience designing microservices architectures using Kubernetes and Docker.
        2. Implemented event-driven systems using Apache Kafka for real-time data processing.
        3. Built fault-tolerant systems with circuit breakers and retry patterns.
        """

        let result = ResponseParser.parse(input)

        XCTAssertEqual(result.topic, "What is your experience with distributed systems?")
        XCTAssertEqual(result.talkingPoints.count, 3)
        XCTAssertTrue(result.talkingPoints[0].contains("microservices"))
        XCTAssertTrue(result.talkingPoints[1].contains("Kafka"))
        XCTAssertTrue(result.talkingPoints[2].contains("circuit breakers"))
    }

    func testParsesBulletedResponse() {
        let input = """
        QUESTION: How do you handle technical debt?
        - Prioritize debt by impact on velocity and system reliability
        - Use a debt register to track and schedule remediation sprints
        - Implement automated quality gates in CI/CD pipelines
        """

        let result = ResponseParser.parse(input)

        XCTAssertEqual(result.topic, "How do you handle technical debt?")
        XCTAssertEqual(result.talkingPoints.count, 3)
    }

    func testParsesResponseWithBoldMarkdown() {
        let input = """
        **TOPIC:** How do you approach system design?
        1. **Start with requirements** — clarify functional and non-functional requirements first.
        2. **Design the API** — define the interface before internal architecture.
        3. **Consider trade-offs** — CAP theorem, consistency vs availability.
        """

        let result = ResponseParser.parse(input)

        XCTAssertFalse(result.topic.contains("**"))
        XCTAssertFalse(result.talkingPoints[0].contains("**"))
    }

    func testParsesUnstructuredFallback() {
        let input = "The candidate should focus on scalability. Consider horizontal scaling strategies. Mention caching with Redis. Discuss database sharding approaches."

        let result = ResponseParser.parse(input)

        XCTAssertFalse(result.topic.isEmpty)
        XCTAssertFalse(result.talkingPoints.isEmpty)
    }

    func testLimitsToFiveTalkingPoints() {
        let input = """
        TOPIC: Lots of points
        1. Point one
        2. Point two
        3. Point three
        4. Point four
        5. Point five
        6. Point six
        7. Point seven
        """

        let result = ResponseParser.parse(input)

        XCTAssertEqual(result.talkingPoints.count, 5)
    }

    func testHandlesEmptyInput() {
        let result = ResponseParser.parse("")

        XCTAssertFalse(result.topic.isEmpty) // Should have a fallback topic
    }
}
