import Foundation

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

    /// Trigger an immediate AI analysis of the current transcript
    func triggerNow() async {
        await processTranscript()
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
            await processTranscript()
        }
    }

    private func processTranscript() async {
        guard !isProcessing else { return } // Skip if already streaming
        guard let getTranscript, let onResponse, let onStreamingText, let onError else { return }

        let transcript = await getTranscript()

        // Skip if empty or unchanged
        guard !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              transcript != lastTranscript else {
            return
        }

        lastTranscript = transcript
        isProcessing = true
        defer { isProcessing = false }

        do {
            let messages = await memory.buildMessages(currentTranscript: transcript)

            // Signal streaming has started
            await onStreamingText("")

            // Stream tokens and accumulate full response
            var fullText = ""
            for try await event in provider.streamMessage(messages: messages) {
                fullText += event.token
                await onStreamingText(fullText)
            }

            // Parse the complete response into structured format
            let aiResponse = ResponseParser.parse(fullText)

            // Store in conversation memory
            await memory.addTurn(userMessage: transcript, assistantResponse: fullText)

            // Deliver parsed response to UI
            await onResponse(aiResponse)

            Log.ai.info("AI streaming response complete (\(fullText.count) chars)")
        } catch {
            Log.ai.error("AI request failed: \(error.localizedDescription)")
            await onError(error)
        }
    }
}
