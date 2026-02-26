import Foundation

enum AIResponseError: LocalizedError {
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .emptyResponse:
            "AI returned an empty response. Retrying..."
        }
    }
}

actor AIResponseManager {
    private let provider: any AIProvider
    private let memory: ConversationMemory
    private let responseInterval: TimeInterval
    private var timerTask: Task<Void, Never>?
    private var lastTranscript: String = ""
    private var isProcessing = false

    private var getTranscript: (@Sendable () async -> String)?
    private var onResponse: (@Sendable (AIResponse) async -> Void)?
    private var onStreamingText: (@Sendable (String) async -> Void)?
    private var onError: (@Sendable (Error) async -> Void)?

    init(
        provider: any AIProvider,
        systemPrompt: String,
        responseInterval: TimeInterval = 15.0,
        memoryDepth: Int = 5
    ) {
        self.provider = provider
        self.memory = ConversationMemory(systemPrompt: systemPrompt, maxTurns: memoryDepth)
        self.responseInterval = responseInterval
    }

    func start(
        getTranscript: @escaping @Sendable () async -> String,
        onResponse: @escaping @Sendable (AIResponse) async -> Void,
        onStreamingText: @escaping @Sendable (String) async -> Void,
        onError: @escaping @Sendable (Error) async -> Void
    ) {
        self.getTranscript = getTranscript
        self.onResponse = onResponse
        self.onStreamingText = onStreamingText
        self.onError = onError

        timerTask = Task { [weak self] in
            guard let self else { return }
            await self.timerLoop()
        }

        Log.ai.info("AI Response Manager started (interval: \(self.responseInterval)s, provider: \(self.provider.name))")
    }

    func stop() {
        timerTask?.cancel()
        timerTask = nil
        getTranscript = nil
        onResponse = nil
        onStreamingText = nil
        onError = nil
        isProcessing = false
        Log.ai.info("AI Response Manager stopped")
    }

    /// Trigger an immediate AI analysis of the current transcript.
    /// If a detected question is provided, it is prepended to the user message
    /// so the AI knows exactly what to focus on.
    func triggerNow(questionContext: String? = nil) async {
        await processTranscript(questionContext: questionContext)
    }

    // MARK: - Private

    private func timerLoop() async {
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(responseInterval))
            } catch {
                break // Task was cancelled
            }
            guard !Task.isCancelled else { break }
            await processTranscript(questionContext: nil)
        }
    }

    private func processTranscript(questionContext: String? = nil) async {
        guard !isProcessing else { return } // Skip if already streaming
        guard let getTranscript, let onResponse, let onStreamingText, let onError else { return }

        let fullTranscript = await getTranscript()

        // Skip if empty or unchanged
        guard !fullTranscript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              fullTranscript != lastTranscript else {
            return
        }

        isProcessing = true
        defer { isProcessing = false }

        // Extract only the NEW transcript since the last AI response.
        // This prevents topic blending — each AI call focuses on the latest segment,
        // while conversation memory preserves prior topic context in separate turns.
        let newTranscript: String
        if lastTranscript.isEmpty {
            newTranscript = fullTranscript
        } else if fullTranscript.hasPrefix(lastTranscript) {
            newTranscript = String(fullTranscript.dropFirst(lastTranscript.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            // Transcript was reset or diverged — use the full thing
            newTranscript = fullTranscript
        }

        guard !newTranscript.isEmpty else { return }

        // If a question was detected, prepend it so the AI focuses on it
        let userMessage: String
        if let questionContext = questionContext {
            userMessage = "[DETECTED QUESTION: \(questionContext)]\n\nTranscript:\n\(newTranscript)"
        } else {
            userMessage = newTranscript
        }

        Log.ai.info("Processing transcript delta (\(newTranscript.count) chars, total \(fullTranscript.count)): \"\(newTranscript.prefix(100))...\"")

        do {
            let messages = await memory.buildMessages(currentTranscript: userMessage)
            let historyCount = await memory.turnCount()
            Log.ai.info("Sending \(messages.count) messages to AI provider (\(historyCount) history turns)")

            // Signal streaming has started.
            // onStreamingText is fire-and-forget (no MainActor blocking),
            // but we still throttle to avoid flooding the MainActor with Tasks.
            await onStreamingText("")

            var fullText = ""
            var lastUIUpdate = ContinuousClock.now

            for try await event in provider.streamMessage(messages: messages) {
                fullText += event.token

                let now = ContinuousClock.now
                if now - lastUIUpdate >= .milliseconds(150) {
                    await onStreamingText(fullText)
                    lastUIUpdate = now
                }
            }

            // Final flush — ensure the UI shows the complete text
            await onStreamingText(fullText)

            // Only commit lastTranscript AFTER a successful non-empty response.
            // If the AI returns empty, we reset UI and allow retry on the next timer tick.
            guard !fullText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                Log.ai.warning("AI returned empty response — resetting streaming state, will retry on next interval")
                await onError(AIResponseError.emptyResponse)
                return
            }

            lastTranscript = fullTranscript

            // Parse the complete response into structured format
            let aiResponse = ResponseParser.parse(fullText)

            // Store only the new segment in conversation memory (not the full accumulated transcript)
            await memory.addTurn(userMessage: userMessage, assistantResponse: fullText)

            // Deliver parsed response to UI
            await onResponse(aiResponse)

            Log.ai.info("AI streaming response complete (\(fullText.count) chars)")
        } catch {
            Log.ai.error("AI request failed: \(error.localizedDescription)")
            await onError(error)
        }
    }
}
