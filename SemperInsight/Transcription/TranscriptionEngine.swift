import Foundation

struct TranscriptionResult: Sendable {
    let text: String
    let isFinal: Bool
    let confidence: Float
    let timestamp: Date
}

protocol TranscriptionEngine: AnyObject, Sendable {
    func startTranscription(bufferManager: AudioBufferManager) async throws
    func stopTranscription() async
    var transcriptStream: AsyncStream<TranscriptionResult> { get }
}
