import Foundation

actor ConversationMemory {
    private var turns: [(user: String, assistant: String)] = []
    private var maxTurns: Int
    private var systemPrompt: String

    /// Maximum token budget for the message payload.
    /// Reserves headroom for the model's response (maxTokens set on the provider).
    /// Default 120k leaves plenty of room for response + overhead on a 200k model.
    private let maxContextTokens: Int

    init(systemPrompt: String, maxTurns: Int = 5, maxContextTokens: Int = 120_000) {
        self.systemPrompt = systemPrompt
        self.maxTurns = maxTurns
        self.maxContextTokens = maxContextTokens
    }

    func addTurn(userMessage: String, assistantResponse: String) {
        turns.append((user: userMessage, assistant: assistantResponse))

        // Trim from the front if exceeding max
        if turns.count > maxTurns {
            turns.removeFirst(turns.count - maxTurns)
        }
    }

    func buildMessages(currentTranscript: String) -> [ChatMessage] {
        // Start with the fixed parts: system prompt + current transcript
        let systemTokens = estimateTokens(systemPrompt)
        let currentTokens = estimateTokens(currentTranscript)
        var budgetUsed = systemTokens + currentTokens

        // Add historical turns newest-first, drop oldest if over budget
        var includedTurns: [(user: String, assistant: String)] = []
        for turn in turns.reversed() {
            let turnTokens = estimateTokens(turn.user) + estimateTokens(turn.assistant)
            if budgetUsed + turnTokens > maxContextTokens {
                // This turn would exceed the budget — stop including older turns
                Log.ai.info("Context budget reached (\(budgetUsed)/\(self.maxContextTokens) tokens) — dropping \(self.turns.count - includedTurns.count) oldest turn(s)")
                break
            }
            budgetUsed += turnTokens
            includedTurns.append(turn)
        }

        // Build the message array
        var messages: [ChatMessage] = []
        messages.append(ChatMessage(role: .system, content: systemPrompt))

        // Re-reverse to restore chronological order
        for turn in includedTurns.reversed() {
            messages.append(ChatMessage(role: .user, content: turn.user))
            messages.append(ChatMessage(role: .assistant, content: turn.assistant))
        }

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

    // MARK: - Token Estimation

    /// Rough token estimate: ~4 characters per token for English text.
    /// This is conservative (real tokenizers average ~3.5-4 chars/token) which
    /// means we'll trim slightly earlier than needed — safer than overflowing.
    private func estimateTokens(_ text: String) -> Int {
        max(1, text.count / 4)
    }
}
