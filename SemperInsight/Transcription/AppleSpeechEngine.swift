@preconcurrency import Speech
@preconcurrency import AVFoundation

final class AppleSpeechEngine: TranscriptionEngine, @unchecked Sendable {
    let transcriptStream: AsyncStream<TranscriptionResult>
    private let continuation: AsyncStream<TranscriptionResult>.Continuation

    private let speechRecognizer: SFSpeechRecognizer
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var feedTask: Task<Void, Never>?
    private var isRunning = false
    /// Tracks the last partial text so we can emit it as final when a session ends
    /// without Apple producing an isFinal=true result.
    private var lastPartialText: String?

    init(language: String = "en-US") {
        let locale = Locale(identifier: language)
        guard let recognizer = SFSpeechRecognizer(locale: locale)
            ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")) else {
            fatalError("No speech recognizer available for locale \(language) or en-US fallback")
        }
        self.speechRecognizer = recognizer

        // Use a background queue for recognition callbacks to avoid competing
        // with the MainActor. By default, SFSpeechRecognizer dispatches callbacks
        // on the main queue, which adds significant contention.
        recognizer.queue = OperationQueue()

        var cont: AsyncStream<TranscriptionResult>.Continuation!
        self.transcriptStream = AsyncStream { continuation in
            cont = continuation
        }
        self.continuation = cont
    }

    func startTranscription(bufferManager: AudioBufferManager) async throws {
        // Check authorization
        let authStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }

        guard authStatus == .authorized else {
            throw TranscriptionError.notAuthorized
        }

        guard speechRecognizer.isAvailable else {
            throw TranscriptionError.recognizerUnavailable
        }

        // Check on-device support
        if !speechRecognizer.supportsOnDeviceRecognition {
            Log.transcription.warning("On-device recognition not available for \(self.speechRecognizer.locale.identifier). Will use server-based recognition.")
        }

        isRunning = true
        startRecognitionSession()

        // Continuously feed audio buffers from the capture pipeline to the
        // active recognition request. When a recognition session restarts
        // (e.g., Apple's ~60s timeout), the new request is assigned to
        // self.recognitionRequest and subsequent buffers flow into it automatically.
        feedTask = Task { [weak self] in
            for await buffer in bufferManager.bufferStream {
                guard let self, self.isRunning, !Task.isCancelled else { break }
                self.recognitionRequest?.append(buffer)
            }
        }

        Log.transcription.info("Apple Speech engine started (language: \(self.speechRecognizer.locale.identifier), continuous mode)")
    }

    func stopTranscription() async {
        isRunning = false
        feedTask?.cancel()
        feedTask = nil

        recognitionRequest?.endAudio()
        cancelCurrentRecognition()

        continuation.finish()
        Log.transcription.info("Apple Speech engine stopped")
    }

    // MARK: - Private

    private func startRecognitionSession() {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.addsPunctuation = true

        if speechRecognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        self.recognitionRequest = request

        recognitionTask = speechRecognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }

            if let result {
                let text = result.bestTranscription.formattedString
                guard !text.isEmpty else { return }

                Log.transcription.info("Speech recognized (isFinal=\(result.isFinal)): \(text.prefix(80))...")

                if !result.isFinal {
                    self.lastPartialText = text
                }

                self.continuation.yield(TranscriptionResult(
                    text: text,
                    isFinal: result.isFinal,
                    confidence: result.bestTranscription.segments.last?.confidence ?? 0.0,
                    timestamp: Date()
                ))
            }

            if let error {
                Log.transcription.error("Recognition session ended: \(error.localizedDescription)")

                // Emit the last partial text as a final result before restarting.
                // Continuous recognition rarely produces isFinal=true on its own —
                // it only fires when the session ends. This ensures the text from
                // the ending session gets committed to the accumulated transcript.
                if let text = self.lastPartialText {
                    Log.transcription.info("Committing partial text as final on session end (\(text.count) chars)")
                    self.continuation.yield(TranscriptionResult(
                        text: text,
                        isFinal: true,
                        confidence: 0.5,
                        timestamp: Date()
                    ))
                    self.lastPartialText = nil
                }

                // Auto-restart if the engine is still running. This handles
                // Apple's on-device session timeout (~60s) and transient errors.
                guard self.isRunning else { return }
                Task { [weak self] in
                    // Small delay to avoid tight restart loop on persistent errors
                    try? await Task.sleep(for: .milliseconds(300))
                    guard let self, self.isRunning else { return }
                    Log.transcription.info("Restarting recognition session...")
                    self.startRecognitionSession()
                }
            }
        }

        Log.transcription.debug("Recognition session started")
    }

    private func cancelCurrentRecognition() {
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil
    }
}

// MARK: - Errors

enum TranscriptionError: LocalizedError {
    case notAuthorized
    case recognizerUnavailable
    case onDeviceModelNotAvailable

    var errorDescription: String? {
        switch self {
        case .notAuthorized:
            "Speech recognition is not authorized. Please enable it in System Settings > Privacy & Security > Speech Recognition."
        case .recognizerUnavailable:
            "Speech recognizer is not available. Please check your language settings."
        case .onDeviceModelNotAvailable:
            "On-device speech model is not downloaded. Go to System Settings > Keyboard > Dictation to download it."
        }
    }
}
