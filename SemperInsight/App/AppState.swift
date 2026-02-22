import SwiftUI

enum SessionState: String {
    case idle
    case listening
    case transcribing
    case analyzing
    case streaming

    var statusText: String {
        switch self {
        case .idle: "Ready"
        case .listening: "Listening..."
        case .transcribing: "Transcribing..."
        case .analyzing: "Analyzing..."
        case .streaming: "AI is responding..."
        }
    }

    var iconName: String {
        switch self {
        case .idle: "mic"
        case .listening: "mic.fill"
        case .transcribing: "mic.fill"
        case .analyzing: "brain.head.profile"
        case .streaming: "brain.head.profile"
        }
    }

    var isActive: Bool {
        self != .idle
    }
}

struct AIResponse: Identifiable {
    let id = UUID()
    let topic: String
    let talkingPoints: [String]
    let timestamp: Date
    let rawText: String
    let refinedQuestion: String?
}

struct TranscriptEntry: Identifiable {
    let id = UUID()
    let text: String
    let timestamp: Date
    let isFinal: Bool
}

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

        do {
            // 1. Start audio capture
            let captureManager = AudioCaptureManager()
            self.audioCaptureManager = captureManager
            try await captureManager.startCapture()
            sessionState = .listening

            // 2. Start transcription
            let engine = AppleSpeechEngine(
                language: configuration.speechLanguage,
                chunkInterval: configuration.transcriptionChunkInterval
            )
            self.transcriptionEngine = engine
            try await engine.startTranscription(bufferManager: captureManager.bufferManager)
            sessionState = .transcribing

            // 3. Consume transcription results
            transcriptionTask = Task { [weak self] in
                guard let self else { return }
                for await result in engine.transcriptStream {
                    self.handleTranscriptionResult(result)
                }
            }

            // 4. Monitor audio levels
            audioLevelTask = Task { [weak self] in
                guard let self else { return }
                while !Task.isCancelled {
                    let level = await captureManager.bufferManager.peakLevel()
                    await MainActor.run {
                        self.audioLevel = level
                    }
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }

            // 5. Start AI response manager
            let provider = createProvider(for: configuration.providerType)

            // Determine the active session type
            activeSessionType = configuration.sessionType

            // Resolve the prompt: "auto" means use the session type's default
            let effectivePromptId = configuration.selectedPromptId == "auto"
                ? activeSessionType.defaultPromptId
                : configuration.selectedPromptId

            let promptLibrary = PromptLibrary.shared
            var systemPrompt = promptLibrary.getPrompt(id: effectivePromptId)?.systemPrompt
                ?? PromptTemplate.defaultSystemPrompt

            // Preamble: transcript quality, topic focus, and question-detection instructions
            systemPrompt += """

            IMPORTANT INSTRUCTIONS:
            1. The transcript is from real-time speech recognition and may contain errors such as missing spaces between words (e.g. "reactand" instead of "react and"), homophones, or garbled text. Interpret the speaker's intent rather than taking the text literally.
            2. Focus ONLY on the LATEST topic or question in the current transcript. Do NOT revisit or summarize previous topics from conversation history — those have already been addressed. Each response should cover only what is new.
            3. If a [DETECTED QUESTION: ...] marker is present, focus your response EXCLUSIVELY on that question. This is the highest-priority signal.
            4. Start your response with a QUESTION: line containing a clean, concise version of the detected question. Then provide TOPIC: and numbered talking points as usual.
            5. If the speaker repeats or rephrases a previous question (e.g. "So you want to know about X?"), treat it as confirmation of the original question, NOT as a new question. Do not create a separate response for repeat-backs.
            6. If the speaker begins answering the question in the transcript, tailor your coaching to reinforce their good points and fill gaps they're missing.
            """

            // Inject pre-session context if provided
            let context = configuration.preSessionContext.trimmingCharacters(in: .whitespacesAndNewlines)
            if !context.isEmpty {
                systemPrompt += "\n\n## BACKGROUND CONTEXT (provided by user before session):\n\(context)"
            }

            let responseManager = AIResponseManager(
                provider: provider,
                systemPrompt: systemPrompt,
                responseInterval: configuration.responseInterval,
                memoryDepth: configuration.conversationMemoryDepth
            )
            self.aiResponseManager = responseManager
            let currentAccumulatedTranscript = { @MainActor [weak self] () -> String in
                self?.accumulatedTranscript ?? ""
            }
            await responseManager.start(
                getTranscript: { @MainActor in currentAccumulatedTranscript() },
                onResponse: { @Sendable [weak self] (response: AIResponse) in
                    await MainActor.run {
                        self?.handleStreamingComplete(response)
                    }
                },
                onStreamingText: { @Sendable [weak self] (text: String) in
                    await MainActor.run {
                        self?.handleStreamingText(text)
                    }
                },
                onError: { @Sendable [weak self] (error: Error) in
                    await MainActor.run {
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

        // Create and append the new question
        var question = DetectedQuestion(rawText: questionText)
        question.status = .answering
        detectedQuestions.append(question)
        activeQuestionId = question.id

        Log.ai.info("Question detected: \"\(questionText.prefix(80))...\"")

        // Trigger immediate AI analysis with question context
        Task {
            await aiResponseManager?.triggerNow(questionContext: questionText)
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
        let model = configuration.selectedModel

        switch type {
        case .minimax:
            return MiniMaxClient(apiKey: apiKey, model: model, temperature: configuration.temperature, maxTokens: configuration.maxTokens)
        case .openai:
            return OpenAIClient(apiKey: apiKey, model: model, temperature: configuration.temperature, maxTokens: configuration.maxTokens)
        case .anthropic:
            return AnthropicClient(apiKey: apiKey, model: model, temperature: configuration.temperature, maxTokens: configuration.maxTokens)
        case .gemini:
            return GeminiClient(apiKey: apiKey, model: model, temperature: configuration.temperature, maxTokens: configuration.maxTokens)
        }
    }
}
