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
}
