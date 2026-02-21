@preconcurrency import AVFoundation
@preconcurrency import ScreenCaptureKit

/// Bridge class for SCStreamOutput since actors cannot conform to @objc protocols
private class AudioStreamDelegate: NSObject, SCStreamOutput, SCStreamDelegate {
    let onAudioBuffer: @Sendable (CMSampleBuffer) -> Void
    let onError: @Sendable (Error) -> Void

    init(
        onAudioBuffer: @escaping @Sendable (CMSampleBuffer) -> Void,
        onError: @escaping @Sendable (Error) -> Void
    ) {
        self.onAudioBuffer = onAudioBuffer
        self.onError = onError
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio else { return }
        onAudioBuffer(sampleBuffer)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onError(error)
    }
}

actor AudioCaptureManager {
    let bufferManager = AudioBufferManager()

    private var stream: SCStream?
    private var streamDelegate: AudioStreamDelegate?
    private let audioQueue = DispatchQueue(label: "com.semperdigitalsolutions.SemperInsight.audio", qos: .userInteractive)
    private var isCapturing = false

    /// Check if screen recording permission is granted
    static func checkPermission() async -> Bool {
        do {
            _ = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            return true
        } catch {
            Log.audio.error("Screen recording permission check failed: \(error.localizedDescription)")
            return false
        }
    }

    func startCapture(excludingWindowIDs: [CGWindowID] = []) async throws {
        guard !isCapturing else {
            Log.audio.warning("Audio capture already running")
            return
        }

        // Get available content (also serves as permission check)
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        } catch {
            Log.audio.error("Cannot access screen content: \(error.localizedDescription)")
            throw AudioCaptureError.permissionDenied
        }

        Log.audio.info("Found \(content.displays.count) displays, \(content.windows.count) windows, \(content.applications.count) applications")

        guard let display = content.displays.first else {
            throw AudioCaptureError.noDisplayFound
        }

        // Build content filter — capture entire display audio, exclude our own app
        let selfBundleID = Bundle.main.bundleIdentifier ?? "com.semperdigitalsolutions.SemperInsight"
        let excludedApps = content.applications.filter { app in
            app.bundleIdentifier == selfBundleID
        }

        let filter = SCContentFilter(
            display: display,
            excludingApplications: excludedApps,
            exceptingWindows: []
        )

        // Configure for audio-only capture
        let configuration = SCStreamConfiguration()
        configuration.capturesAudio = true
        configuration.excludesCurrentProcessAudio = true
        configuration.sampleRate = 16000
        configuration.channelCount = 1

        // Minimal video — ScreenCaptureKit requires video config even for audio-only
        configuration.width = 2
        configuration.height = 2
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 1) // 1 fps
        configuration.showsCursor = false

        // Create the delegate
        let delegate = AudioStreamDelegate(
            onAudioBuffer: { [weak self] sampleBuffer in
                guard let self else { return }
                Task {
                    await self.handleAudioBuffer(sampleBuffer)
                }
            },
            onError: { [weak self] error in
                guard let self else { return }
                Log.audio.error("Stream error: \(error.localizedDescription)")
                Task {
                    await self.handleStreamError(error)
                }
            }
        )
        self.streamDelegate = delegate

        // Create and start the stream
        Log.audio.info("Creating SCStream with display \(display.displayID)...")
        let stream = SCStream(filter: filter, configuration: configuration, delegate: delegate)
        try stream.addStreamOutput(delegate, type: .audio, sampleHandlerQueue: audioQueue)
        // Also register for video frames to suppress "stream output NOT found" errors.
        // The delegate's guard on line filters these out — only audio buffers are processed.
        try stream.addStreamOutput(delegate, type: .screen, sampleHandlerQueue: audioQueue)

        Log.audio.info("Starting capture...")
        try await stream.startCapture()

        self.stream = stream
        self.isCapturing = true

        Log.audio.info("Audio capture started (sample rate: 16000, mono)")
    }

    func stopCapture() async throws {
        guard isCapturing, let stream else { return }

        try await stream.stopCapture()
        self.stream = nil
        self.streamDelegate = nil
        self.isCapturing = false

        Log.audio.info("Audio capture stopped")
    }

    var capturing: Bool {
        isCapturing
    }

    // MARK: - Private

    private func handleAudioBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard let pcmBuffer = sampleBuffer.toAVAudioPCMBuffer() else {
            return
        }
        Task {
            await bufferManager.append(pcmBuffer)
        }
    }

    private func handleStreamError(_ error: Error) {
        isCapturing = false
        stream = nil
        streamDelegate = nil

        // Auto-reconnect after a delay
        Task {
            Log.audio.info("Attempting to reconnect audio capture...")
            try? await Task.sleep(for: .seconds(2))
            try? await startCapture()
        }
    }
}

// MARK: - Errors

enum AudioCaptureError: LocalizedError {
    case noDisplayFound
    case permissionDenied
    case captureAlreadyRunning

    var errorDescription: String? {
        switch self {
        case .noDisplayFound: "No display found for audio capture"
        case .permissionDenied: "Screen Recording permission is required to capture system audio. Please grant it in System Settings > Privacy & Security > Screen Recording, then restart the app."
        case .captureAlreadyRunning: "Audio capture is already running"
        }
    }
}

// MARK: - CMSampleBuffer Extension

extension CMSampleBuffer {
    func toAVAudioPCMBuffer() -> AVAudioPCMBuffer? {
        guard let formatDescription = formatDescription,
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription) else {
            return nil
        }

        guard let avFormat = AVAudioFormat(streamDescription: asbd) else {
            return nil
        }

        guard let blockBuffer = CMSampleBufferGetDataBuffer(self) else {
            return nil
        }

        let frameCount = CMSampleBufferGetNumSamples(self)
        guard frameCount > 0 else { return nil }

        guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: avFormat, frameCapacity: AVAudioFrameCount(frameCount)) else {
            return nil
        }

        pcmBuffer.frameLength = AVAudioFrameCount(frameCount)

        var dataPointer: UnsafeMutablePointer<Int8>?
        var totalLength: Int = 0
        let status = CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &totalLength, dataPointerOut: &dataPointer)

        guard status == kCMBlockBufferNoErr, let srcData = dataPointer else {
            return nil
        }

        if let floatData = pcmBuffer.floatChannelData {
            // Float32 format
            let byteCount = min(totalLength, frameCount * Int(avFormat.streamDescription.pointee.mBytesPerFrame))
            memcpy(floatData[0], srcData, byteCount)
        } else if let int16Data = pcmBuffer.int16ChannelData {
            // Int16 format
            let byteCount = min(totalLength, frameCount * Int(avFormat.streamDescription.pointee.mBytesPerFrame))
            memcpy(int16Data[0], srcData, byteCount)
        }

        return pcmBuffer
    }
}
