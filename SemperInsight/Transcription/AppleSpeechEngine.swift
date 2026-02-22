@preconcurrency import Speech
@preconcurrency import AVFoundation

final class AppleSpeechEngine: TranscriptionEngine, @unchecked Sendable {
    let transcriptStream: AsyncStream<TranscriptionResult>
    private let continuation: AsyncStream<TranscriptionResult>.Continuation

    private let speechRecognizer: SFSpeechRecognizer
    private let chunkInterval: TimeInterval
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var bufferManager: AudioBufferManager?
    private var chunkTimer: Task<Void, Never>?
    private var isRunning = false

    init(language: String = "en-US", chunkInterval: TimeInterval = 5.0) {
        let locale = Locale(identifier: language)
        guard let recognizer = SFSpeechRecognizer(locale: locale)
            ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")) else {
            fatalError("No speech recognizer available for locale \(language) or en-US fallback")
        }
        self.speechRecognizer = recognizer
        self.chunkInterval = chunkInterval

        var cont: AsyncStream<TranscriptionResult>.Continuation!
        self.transcriptStream = AsyncStream { continuation in
            cont = continuation
        }
        self.continuation = cont
    }

    func startTranscription(bufferManager: AudioBufferManager) async throws {
        self.bufferManager = bufferManager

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

        // Start the chunk timer — processes audio every chunkInterval seconds
        chunkTimer = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled && self.isRunning {
                try? await Task.sleep(for: .seconds(self.chunkInterval))
                guard !Task.isCancelled && self.isRunning else { break }
                await self.processNextChunk()
            }
        }

        Log.transcription.info("Apple Speech engine started (language: \(self.speechRecognizer.locale.identifier), chunk interval: \(self.chunkInterval)s)")
    }

    func stopTranscription() async {
        isRunning = false
        chunkTimer?.cancel()
        chunkTimer = nil

        cancelCurrentRecognition()

        continuation.finish()
        Log.transcription.info("Apple Speech engine stopped")
    }

    // MARK: - Private

    private func processNextChunk() async {
        guard let bufferManager else { return }

        // Get the latest audio chunk
        guard let audioBuffer = await bufferManager.getChunk(duration: chunkInterval) else {
            Log.transcription.debug("No audio buffer available for speech recognition chunk")
            return
        }

        Log.transcription.debug("Processing audio chunk: \(audioBuffer.frameLength) frames, format: \(audioBuffer.format.sampleRate)Hz \(audioBuffer.format.channelCount)ch interleaved=\(audioBuffer.format.isInterleaved)")

        // Cancel any in-flight recognition
        cancelCurrentRecognition()

        // Create a new recognition request
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation              // Optimizes for natural speech (better word boundaries)
        request.addsPunctuation = true             // Adds punctuation which improves readability

        if speechRecognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        self.recognitionRequest = request

        // Start recognition task
        recognitionTask = speechRecognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }

            if let result {
                let text = result.bestTranscription.formattedString
                guard !text.isEmpty else { return }

                Log.transcription.info("Speech recognized (isFinal=\(result.isFinal)): \(text.prefix(80))...")

                let transcriptionResult = TranscriptionResult(
                    text: text,
                    isFinal: result.isFinal,
                    confidence: result.bestTranscription.segments.last?.confidence ?? 0.0,
                    timestamp: Date()
                )

                self.continuation.yield(transcriptionResult)
            }

            if let error {
                Log.transcription.error("Recognition error: \(error.localizedDescription)")
            }
        }

        // Feed the audio buffer to the recognition request
        request.append(audioBuffer)
        request.endAudio()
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
