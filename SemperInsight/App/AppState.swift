import SwiftUI

@Observable
@MainActor
final class AppState {
    // Session state
    var sessionState: SessionState = .idle
    var currentTranscript: String = ""
    var accumulatedTranscript: String = ""
    var transcriptEntries: [TranscriptEntry] = []
    var aiResponses: [AIResponse] = []
    var errorMessage: String?
    var sessionStartTime: Date?
    var audioLevel: Float = 0.0

    // Streaming state
    var isStreaming: Bool = false
    var streamingText: String = ""

    // UI state
    var isOverlayVisible: Bool = false
    var activeSessionType: SessionType = .interview

    // Question detection state
    var detectedQuestions: [DetectedQuestion] = []
    var activeQuestionId: UUID?
    var answerTranscripts: [UUID: String] = [:]

    private let questionDetector = QuestionDetector()

    // Pipeline components
    private var audioCaptureManager: AudioCaptureManager?
    private var transcriptionEngine: (any TranscriptionEngine)?
    private var aiResponseManager: AIResponseManager?
    private var transcriptionTask: Task<Void, Never>?
    private var audioLevelTask: Task<Void, Never>?

    // Question debounce: delays AI trigger so the full question context accumulates
    private var questionDebounceTask: Task<Void, Never>?
    private var pendingQuestionContext: String?

    let configuration = Configuration.shared

    func startSession() async {
        guard sessionState == .idle else { return }

        // Verify API key exists
        guard KeychainHelper.getAPIKey(for: configuration.providerType) != nil else {
            errorMessage = "No API key configured for \(configuration.providerType.displayName). Please add one in Settings."
            return
        }

        errorMessage = nil
        sessionStartTime = Date()
        accumulatedTranscript = ""
        currentTranscript = ""
        transcriptEntries = []
        aiResponses = []
        detectedQuestions = []
        activeQuestionId = nil
        answerTranscripts = [:]
        questionDebounceTask?.cancel()
        questionDebounceTask = nil
        pendingQuestionContext = nil

        do {
            // 1. Start audio capture
            let captureManager = AudioCaptureManager()
            self.audioCaptureManager = captureManager
            try await captureManager.startCapture()
            sessionState = .listening

            // 2. Start transcription
            let engine = AppleSpeechEngine(
                language: configuration.speechLanguage
            )
            self.transcriptionEngine = engine
            try await engine.startTranscription(bufferManager: captureManager.bufferManager)
            sessionState = .transcribing

            // 3. Consume transcription results
            // Use Task.detached so the for-await suspension/resumption happens
            // on a background thread, not the MainActor. Only hop to MainActor
            // for the actual state mutation.
            transcriptionTask = Task.detached { [weak self] in
                for await result in engine.transcriptStream {
                    await MainActor.run { [weak self] in
                        self?.handleTranscriptionResult(result)
                    }
                }
            }

            // 4. Monitor audio levels
            // Use Task.detached to avoid inheriting MainActor isolation —
            // otherwise every suspension/resumption in this loop goes through
            // the MainActor serial queue, adding ~12 jobs/sec of contention.
            audioLevelTask = Task.detached { [weak self] in
                var previousLevel: Float = 0
                while !Task.isCancelled {
                    let level = await captureManager.bufferManager.peakLevel()
                    // Only dispatch to MainActor when the level actually changed
                    // visibly, avoiding unnecessary SwiftUI render cycles.
                    if abs(previousLevel - level) > 0.02 {
                        previousLevel = level
                        // Fire-and-forget: don't block this loop waiting for MainActor.
                        Task { @MainActor [weak self] in
                            self?.audioLevel = level
                        }
                    }
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }

            // 5. Start AI response manager
            let provider = createProvider(for: configuration.providerType)

            // Determine the active session type
            activeSessionType = configuration.sessionType
            let systemPrompt = buildSystemPrompt(for: activeSessionType)

            let responseManager = AIResponseManager(
                provider: provider,
                systemPrompt: systemPrompt,
                responseInterval: configuration.responseInterval,
                memoryDepth: configuration.conversationMemoryDepth
            )
            self.aiResponseManager = responseManager
            let getFullTranscript = { @MainActor [weak self] () -> String in
                let accumulated = self?.accumulatedTranscript ?? ""
                let current = self?.currentTranscript ?? ""
                return (accumulated + current)
            }
            await responseManager.start(
                getTranscript: { @MainActor in getFullTranscript() },
                onResponse: { @Sendable [weak self] (response: AIResponse) in
                    await MainActor.run {
                        self?.handleStreamingComplete(response)
                    }
                },
                onStreamingText: { @Sendable [weak self] (text: String) in
                    // Fire-and-forget: streaming text is overwritten with each
                    // update, so the latest value always wins. Don't block the
                    // AI actor waiting for MainActor — that creates back-pressure
                    // that starves the MainActor after ~1 minute.
                    Task { @MainActor [weak self] in
                        self?.handleStreamingText(text)
                    }
                },
                onError: { @Sendable [weak self] (error: Error) in
                    Task { @MainActor [weak self] in
                        self?.isStreaming = false
                        self?.streamingText = ""
                        self?.sessionState = .transcribing
                        self?.errorMessage = error.localizedDescription
                    }
                }
            )

            Log.general.info("Session started successfully")
        } catch {
            Log.general.error("Failed to start session: \(error.localizedDescription)")
            errorMessage = "Failed to start: \(error.localizedDescription)"
            await stopSession()
        }
    }

    func stopSession() async {
        questionDebounceTask?.cancel()
        questionDebounceTask = nil
        pendingQuestionContext = nil

        // Stop in reverse order
        if let responseManager = aiResponseManager {
            await responseManager.stop()
            self.aiResponseManager = nil
        }

        audioLevelTask?.cancel()
        audioLevelTask = nil

        transcriptionTask?.cancel()
        transcriptionTask = nil

        if let engine = transcriptionEngine {
            await engine.stopTranscription()
            self.transcriptionEngine = nil
        }

        if let captureManager = audioCaptureManager {
            try? await captureManager.stopCapture()
            self.audioCaptureManager = nil
        }

        audioLevel = 0.0
        isStreaming = false
        streamingText = ""
        sessionState = .idle

        // Auto-save if enabled
        if configuration.autoSaveSession, !accumulatedTranscript.isEmpty {
            SessionExporter.autoSave(
                transcript: accumulatedTranscript,
                responses: aiResponses,
                sessionDate: sessionStartTime ?? Date(),
                directory: configuration.sessionSaveDirectory,
                sessionType: activeSessionType,
                preSessionContext: configuration.preSessionContext
            )
        }

        Log.general.info("Session stopped")
    }

    // MARK: - Private

    private func handleTranscriptionResult(_ result: TranscriptionResult) {
        if result.isFinal {
            let entry = TranscriptEntry(text: result.text, timestamp: result.timestamp, isFinal: true)
            transcriptEntries.append(entry)
            accumulatedTranscript += result.text + " "
            currentTranscript = ""

            // Run question detection on finalized text
            let analysis = questionDetector.analyze(result.text)
            if analysis.isQuestion, let questionText = analysis.questionText {
                handleDetectedQuestion(questionText)
            } else if pendingQuestionContext != nil {
                // Speech continues during the debounce window — reset the timer
                // so we wait for a full pause before triggering the AI.
                // The transcript keeps accumulating, giving the AI fuller context.
                scheduleQuestionAITrigger()
            } else if let activeId = activeQuestionId {
                // Not a question — accumulate as answer text for the active question
                answerTranscripts[activeId, default: ""] += result.text + " "
            }
        } else {
            currentTranscript = result.text
        }
    }

    private func handleDetectedQuestion(_ questionText: String) {
        // Mark previous active question as answered
        if let previousId = activeQuestionId,
           let index = detectedQuestions.firstIndex(where: { $0.id == previousId }) {
            detectedQuestions[index].status = .answered
        }

        // Create and append the new question (visible in UI immediately)
        var question = DetectedQuestion(rawText: questionText)
        question.status = .answering
        detectedQuestions.append(question)
        activeQuestionId = question.id
        pendingQuestionContext = questionText

        Log.ai.info("Question detected: \"\(questionText.prefix(80))...\"")

        // Debounce: wait for the speaker to finish before triggering AI.
        // The transcript keeps accumulating during this window, so the AI
        // will see the complete context (not just the first fragment).
        scheduleQuestionAITrigger()
    }

    private func scheduleQuestionAITrigger() {
        questionDebounceTask?.cancel()
        questionDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self else { return }
            guard let questionContext = self.pendingQuestionContext else { return }
            self.questionDebounceTask = nil
            self.pendingQuestionContext = nil
            Log.ai.info("Question debounce complete, triggering AI for: \"\(questionContext.prefix(80))...\"")
            await self.aiResponseManager?.triggerNow(questionContext: questionContext)
        }
    }

    private func handleStreamingText(_ text: String) {
        if !isStreaming {
            isStreaming = true
            sessionState = .streaming
        }
        streamingText = text
    }

    private func handleStreamingComplete(_ response: AIResponse) {
        isStreaming = false
        streamingText = ""
        aiResponses.append(response)
        sessionState = .transcribing

        // If the AI returned a refined question, update the detected question
        if let refined = response.refinedQuestion, let activeId = activeQuestionId,
           let index = detectedQuestions.firstIndex(where: { $0.id == activeId }) {
            detectedQuestions[index].refinedText = refined
            detectedQuestions[index].status = .aiConfirmed
        }
    }

    private func createProvider(for type: AIProviderType) -> any AIProvider {
        let apiKey = KeychainHelper.getAPIKey(for: type) ?? ""
        return AIProviderFactory.makeProvider(
            type: type,
            apiKey: apiKey,
            model: configuration.selectedModel,
            temperature: configuration.temperature,
            maxTokens: configuration.maxTokens
        )
    }

    private func buildSystemPrompt(for sessionType: SessionType) -> String {
        let effectivePromptId = configuration.selectedPromptId == "auto"
            ? sessionType.defaultPromptId
            : configuration.selectedPromptId

        let promptLibrary = PromptLibrary.shared
        var systemPrompt = promptLibrary.getPrompt(id: effectivePromptId)?.systemPrompt
            ?? PromptTemplate.defaultSystemPrompt

        systemPrompt += """

        IMPORTANT INSTRUCTIONS:
        1. The transcript is from real-time speech recognition and may contain errors such as missing spaces between words (e.g. "reactand" instead of "react and"), homophones, or garbled text. Interpret the speaker's intent rather than taking the text literally.
        2. Focus ONLY on the LATEST topic or question in the current transcript. Do NOT revisit or summarize previous topics from conversation history — those have already been addressed. Each response should cover only what is new.
        3. If a [DETECTED QUESTION: ...] marker is present, focus your response EXCLUSIVELY on that question. This is the highest-priority signal.
        4. Start your response with a QUESTION: line containing a clean, concise version of the detected question. Then provide TOPIC: and numbered talking points as usual.
        5. If the speaker repeats or rephrases a previous question (e.g. "So you want to know about X?"), treat it as confirmation of the original question, NOT as a new question. Do not create a separate response for repeat-backs.
        6. If the speaker begins answering the question in the transcript, tailor your coaching to reinforce their good points and fill gaps they're missing.
        """

        let context = configuration.preSessionContext.trimmingCharacters(in: .whitespacesAndNewlines)
        if !context.isEmpty {
            systemPrompt += "\n\n## BACKGROUND CONTEXT (provided by user before session):\n\(context)"
        }

        return systemPrompt
    }
}
