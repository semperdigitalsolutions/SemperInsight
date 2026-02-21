import Foundation

actor ConversationMemory {
    private var turns: [(user: String, assistant: String)] = []
    private var maxTurns: Int
    private var systemPrompt: String

    init(systemPrompt: String, maxTurns: Int = 5) {
        self.systemPrompt = systemPrompt
        self.maxTurns = maxTurns
    }

    func addTurn(userMessage: String, assistantResponse: String) {
        turns.append((user: userMessage, assistant: assistantResponse))

        // Trim from the front if exceeding max
        if turns.count > maxTurns {
            turns.removeFirst(turns.count - maxTurns)
        }
    }

    func buildMessages(currentTranscript: String) -> [ChatMessage] {
        var messages: [ChatMessage] = []

        // System prompt first
        messages.append(ChatMessage(role: .system, content: systemPrompt))

        // Historical turns
        for turn in turns {
            messages.append(ChatMessage(role: .user, content: turn.user))
            messages.append(ChatMessage(role: .assistant, content: turn.assistant))
        }

        // Current transcript
        messages.append(ChatMessage(role: .user, content: currentTranscript))

        return messages
    }

    func updateSystemPrompt(_ prompt: String) {
        systemPrompt = prompt
    }

    func updateMaxTurns(_ max: Int) {
        maxTurns = max
        if turns.count > maxTurns {
            turns.removeFirst(turns.count - maxTurns)
        }
    }

    func clear() {
        turns.removeAll()
    }

    func turnCount() -> Int {
        turns.count
    }
}
