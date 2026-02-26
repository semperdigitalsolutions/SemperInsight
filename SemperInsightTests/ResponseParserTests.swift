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

        XCTAssertEqual(result.talkingPoints.count, 3)
        XCTAssertFalse(result.topic.contains("**"))
        XCTAssertFalse(result.talkingPoints[0].contains("**"))
    }

    func testParsesBoldWrappedNumbers() {
        // This is the format many AI models use — bold around the number AND period
        let input = """
        **TOPIC:** Key discussion points
        **1.** First important point about the project timeline
        **2.** Second point regarding budget allocation
        **3.** Third point about team resources
        **4.** Fourth point on risk mitigation strategies
        **5.** Fifth point covering stakeholder communication
        """

        let result = ResponseParser.parse(input)

        XCTAssertEqual(result.topic, "Key discussion points")
        XCTAssertEqual(result.talkingPoints.count, 5, "Should parse all 5 bold-wrapped numbered points")
        XCTAssertTrue(result.talkingPoints[0].contains("project timeline"))
        XCTAssertTrue(result.talkingPoints[4].contains("stakeholder communication"))
    }

    func testParsesBoldWrappedEntireLines() {
        // Some models bold the entire line including number
        let input = """
        TOPIC: Meeting summary
        **1. Review Q4 targets and adjust projections**
        **2. Assign ownership for the new feature rollout**
        **3. Schedule follow-up sync for next week**
        """

        let result = ResponseParser.parse(input)

        XCTAssertEqual(result.talkingPoints.count, 3, "Should parse bold-wrapped full lines")
        XCTAssertTrue(result.talkingPoints[0].contains("Q4 targets"))
    }

    func testParsesMarkdownHeadingTopic() {
        // Some models use markdown headings for topic
        let input = """
        ### TOPIC: Infrastructure scaling discussion
        1. Consider horizontal scaling with auto-scaling groups
        2. Database read replicas for query distribution
        3. CDN integration for static assets
        """

        let result = ResponseParser.parse(input)

        XCTAssertEqual(result.topic, "Infrastructure scaling discussion")
        XCTAssertEqual(result.talkingPoints.count, 3)
    }

    func testParsesUnstructuredFallback() {
        let input = "The candidate should focus on scalability. Consider horizontal scaling strategies. Mention caching with Redis. Discuss database sharding approaches."

        let result = ResponseParser.parse(input)

        XCTAssertFalse(result.topic.isEmpty)
        XCTAssertFalse(result.talkingPoints.isEmpty)
    }

    func testLimitsToTenTalkingPoints() {
        var lines = ["TOPIC: Many points"]
        for i in 1...15 {
            lines.append("\(i). Point number \(i)")
        }

        let result = ResponseParser.parse(lines.joined(separator: "\n"))

        XCTAssertEqual(result.talkingPoints.count, 10, "Should cap at 10 talking points")
    }

    func testHandlesEmptyInput() {
        let result = ResponseParser.parse("")

        XCTAssertFalse(result.topic.isEmpty) // Should have a fallback topic
    }

    func testParsesEightItems() {
        // Reproduces the user's reported issue: "asked to list 8 items but only got Topic + 1."
        let input = """
        **TOPIC:** Project Planning Checklist
        **1.** Define project scope and objectives clearly
        **2.** Identify key stakeholders and their requirements
        **3.** Create a detailed timeline with milestones
        **4.** Allocate budget and resources appropriately
        **5.** Establish communication channels and meeting cadence
        **6.** Set up risk management and mitigation plans
        **7.** Define success metrics and KPIs
        **8.** Plan for post-launch review and iteration
        """

        let result = ResponseParser.parse(input)

        XCTAssertEqual(result.topic, "Project Planning Checklist")
        XCTAssertEqual(result.talkingPoints.count, 8, "All 8 bold-wrapped points should be parsed")
        XCTAssertTrue(result.talkingPoints[7].contains("post-launch"))
    }

    func testParsesQuestionLine() {
        let input = """
        QUESTION: Where would you use useMemo in React?
        TOPIC: React useMemo hook usage
        1. Use useMemo to cache expensive calculations derived from props or state.
        2. Wrap computations that filter or sort large arrays.
        3. Avoid overusing — premature memoization hurts readability.
        """

        let result = ResponseParser.parse(input)

        XCTAssertEqual(result.refinedQuestion, "Where would you use useMemo in React?")
        XCTAssertEqual(result.topic, "React useMemo hook usage")
        XCTAssertEqual(result.talkingPoints.count, 3)
    }

    func testParsesResponseWithoutQuestionLine() {
        let input = """
        TOPIC: General discussion
        1. First point
        2. Second point
        """

        let result = ResponseParser.parse(input)

        XCTAssertNil(result.refinedQuestion)
        XCTAssertEqual(result.topic, "General discussion")
    }

    func testParsesCurrentTopicPrefix() {
        let input = """
        CURRENT TOPIC: Cloud migration strategies
        1. Lift-and-shift as a first phase
        2. Re-architect for cloud-native patterns
        3. Use managed services where possible
        """

        let result = ResponseParser.parse(input)

        XCTAssertEqual(result.topic, "Cloud migration strategies")
        XCTAssertEqual(result.talkingPoints.count, 3)
    }

    func testQuestionLineUsedAsTopicFallback() {
        // When there's a QUESTION: but no TOPIC: line, QUESTION becomes the topic
        let input = """
        QUESTION: What is React?
        1. React is a JavaScript library for building UIs.
        2. It uses a virtual DOM for efficient rendering.
        """

        let result = ResponseParser.parse(input)

        XCTAssertEqual(result.refinedQuestion, "What is React?")
        XCTAssertEqual(result.topic, "What is React?")
    }
}
