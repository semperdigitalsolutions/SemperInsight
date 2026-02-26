import XCTest
@testable import SemperInsight

final class ConversationMemoryTests: XCTestCase {

    func testBuildMessagesIncludesSystemPrompt() async {
        let memory = ConversationMemory(systemPrompt: "You are an expert.", maxTurns: 5)
        let messages = await memory.buildMessages(currentTranscript: "Hello")

        XCTAssertEqual(messages.first?.role, .system)
        XCTAssertEqual(messages.first?.content, "You are an expert.")
    }

    func testBuildMessagesIncludesCurrentTranscript() async {
        let memory = ConversationMemory(systemPrompt: "System", maxTurns: 5)
        let messages = await memory.buildMessages(currentTranscript: "Current question")

        XCTAssertEqual(messages.last?.role, .user)
        XCTAssertEqual(messages.last?.content, "Current question")
    }

    func testSlidingWindowTrimsTurns() async {
        let memory = ConversationMemory(systemPrompt: "System", maxTurns: 2)

        await memory.addTurn(userMessage: "Turn 1", assistantResponse: "Response 1")
        await memory.addTurn(userMessage: "Turn 2", assistantResponse: "Response 2")
        await memory.addTurn(userMessage: "Turn 3", assistantResponse: "Response 3")

        let count = await memory.turnCount()
        XCTAssertEqual(count, 2)

        let messages = await memory.buildMessages(currentTranscript: "Current")
        // system + (2 turns * 2 messages each) + current = 6
        XCTAssertEqual(messages.count, 6)

        // First turn should be Turn 2 (Turn 1 was trimmed)
        XCTAssertEqual(messages[1].content, "Turn 2")
    }

    func testClearRemovesAllTurns() async {
        let memory = ConversationMemory(systemPrompt: "System", maxTurns: 5)

        await memory.addTurn(userMessage: "Turn 1", assistantResponse: "Response 1")
        await memory.clear()

        let count = await memory.turnCount()
        XCTAssertEqual(count, 0)
    }

    func testUpdateSystemPrompt() async {
        let memory = ConversationMemory(systemPrompt: "Old prompt", maxTurns: 5)
        await memory.updateSystemPrompt("New prompt")

        let messages = await memory.buildMessages(currentTranscript: "Test")
        XCTAssertEqual(messages.first?.content, "New prompt")
    }

    func testUpdateMaxTurnsTrimsImmediately() async {
        let memory = ConversationMemory(systemPrompt: "System", maxTurns: 10)

        await memory.addTurn(userMessage: "Turn 1", assistantResponse: "Response 1")
        await memory.addTurn(userMessage: "Turn 2", assistantResponse: "Response 2")
        await memory.addTurn(userMessage: "Turn 3", assistantResponse: "Response 3")

        // Reduce max turns — should immediately trim to 1
        await memory.updateMaxTurns(1)

        let count = await memory.turnCount()
        XCTAssertEqual(count, 1, "updateMaxTurns should immediately trim excess turns")

        let messages = await memory.buildMessages(currentTranscript: "Current")
        // system + 1 turn (2 messages) + current = 4
        XCTAssertEqual(messages.count, 4)
        // The remaining turn should be the most recent (Turn 3)
        XCTAssertEqual(messages[1].content, "Turn 3")
    }

    func testContextBudgetDropsOldestTurns() async {
        // Set a very tight token budget: 100 tokens ≈ 400 characters
        let memory = ConversationMemory(systemPrompt: "Sys", maxTurns: 10, maxContextTokens: 100)

        // Each turn is ~200 chars user + ~200 chars assistant ≈ 100 tokens
        let longText = String(repeating: "word ", count: 40) // 200 chars
        await memory.addTurn(userMessage: longText, assistantResponse: longText)
        await memory.addTurn(userMessage: longText, assistantResponse: longText)
        await memory.addTurn(userMessage: longText, assistantResponse: longText)

        let messages = await memory.buildMessages(currentTranscript: "Current question")

        // With a 100-token budget, system prompt (~1 token) + current (~4 tokens) leaves ~95 tokens.
        // Each turn is ~100 tokens, so at most 0-1 turns should fit.
        // Messages should be: system + (0 or 1 turn) + current
        XCTAssertTrue(messages.count <= 4, "Expected at most 4 messages (system + 1 turn + current), got \(messages.count)")

        // System prompt is always first
        XCTAssertEqual(messages.first?.content, "Sys")
        // Current transcript is always last
        XCTAssertEqual(messages.last?.content, "Current question")
    }
}
