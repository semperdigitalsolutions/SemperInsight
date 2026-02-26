@preconcurrency import AVFoundation

// AVAudioPCMBuffer is reference-type but safe to send across actors when
// we ensure single-ownership (actor isolation provides this guarantee).
extension AVAudioPCMBuffer: @retroactive @unchecked Sendable {}

actor AudioBufferManager {
    private var buffers: [(buffer: AVAudioPCMBuffer, timestamp: Date)] = []
    private let maxDuration: TimeInterval
    private let sampleRate: Double = 16000.0

    /// Real-time stream of audio buffers for continuous speech recognition.
    nonisolated let bufferStream: AsyncStream<AVAudioPCMBuffer>
    private let bufferContinuation: AsyncStream<AVAudioPCMBuffer>.Continuation

    init(maxDuration: TimeInterval = 60.0) {
        self.maxDuration = maxDuration

        var cont: AsyncStream<AVAudioPCMBuffer>.Continuation!
        self.bufferStream = AsyncStream { continuation in
            cont = continuation
        }
        self.bufferContinuation = cont
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        buffers.append((buffer: buffer, timestamp: Date()))
        trimToMaxDuration()
        bufferContinuation.yield(buffer)
    }

    /// Returns the last `duration` seconds of audio as a single merged buffer
    func getChunk(duration: TimeInterval) -> AVAudioPCMBuffer? {
        let cutoff = Date().addingTimeInterval(-duration)
        let recentBuffers = buffers.filter { $0.timestamp >= cutoff }.map(\.buffer)

        guard !recentBuffers.isEmpty else { return nil }
        return mergeBuffers(recentBuffers)
    }

    /// Returns peak audio level (0.0–1.0) from the most recent buffer
    func peakLevel() -> Float {
        guard let lastBuffer = buffers.last?.buffer,
              let channelData = lastBuffer.floatChannelData?[0] else {
            return 0.0
        }

        let frameCount = Int(lastBuffer.frameLength)
        guard frameCount > 0 else { return 0.0 }

        var peak: Float = 0.0
        for i in 0..<frameCount {
            let sample = abs(channelData[i])
            if sample > peak { peak = sample }
        }

        return min(peak, 1.0)
    }

    func finish() {
        bufferContinuation.finish()
    }

    func clear() {
        buffers.removeAll()
    }

    func currentDuration() -> TimeInterval {
        let totalFrames = buffers.reduce(0) { $0 + Int($1.buffer.frameLength) }
        return Double(totalFrames) / sampleRate
    }

    func isEmpty() -> Bool {
        buffers.isEmpty
    }

    // MARK: - Private

    private func trimToMaxDuration() {
        let cutoff = Date().addingTimeInterval(-maxDuration)
        buffers.removeAll { $0.timestamp < cutoff }
    }

    private func mergeBuffers(_ buffers: [AVAudioPCMBuffer]) -> AVAudioPCMBuffer? {
        guard let format = buffers.first?.format else {
            return nil
        }

        let totalFrames = buffers.reduce(0) { $0 + Int($1.frameLength) }
        guard totalFrames > 0,
              let merged = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(totalFrames)) else {
            return nil
        }

        merged.frameLength = AVAudioFrameCount(totalFrames)

        guard let destChannelData = merged.floatChannelData else { return nil }

        var offset = 0
        for buffer in buffers {
            let frameCount = Int(buffer.frameLength)
            guard let srcChannelData = buffer.floatChannelData else { continue }

            for channel in 0..<Int(format.channelCount) {
                destChannelData[channel].advanced(by: offset)
                    .update(from: srcChannelData[channel], count: frameCount)
            }
            offset += frameCount
        }

        return merged
    }
}
