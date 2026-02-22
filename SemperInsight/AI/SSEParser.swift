import Foundation

/// Parses Server-Sent Events (SSE) from URLSession async byte streams.
/// Used by all AI provider clients for streaming responses.
struct SSEParser: Sendable {

    /// A single SSE event with optional event type and data payload
    struct SSEEvent: Sendable {
        let event: String?  // The "event:" field, nil if absent
        let data: String    // The "data:" field content
    }

    /// Yields SSE events from a URLSession async byte stream.
    /// Terminates when the stream ends or when `data: [DONE]` is encountered.
    static func events(from bytes: URLSession.AsyncBytes) -> AsyncThrowingStream<SSEEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                var currentEvent: String?
                var currentData = ""

                do {
                    for try await line in bytes.lines {
                        if Task.isCancelled {
                            continuation.finish()
                            return
                        }

                        if line.hasPrefix("event:") {
                            currentEvent = String(line.dropFirst("event:".count))
                                .trimmingCharacters(in: .whitespaces)
                        } else if line.hasPrefix("data:") {
                            let dataContent = String(line.dropFirst("data:".count))
                                .trimmingCharacters(in: .whitespaces)

                            // OpenAI/MiniMax termination signal
                            if dataContent == "[DONE]" {
                                // Flush any pending event that wasn't followed by a blank line
                                if !currentData.isEmpty {
                                    continuation.yield(SSEEvent(
                                        event: currentEvent,
                                        data: currentData
                                    ))
                                }
                                continuation.finish()
                                return
                            }

                            currentData = dataContent
                        } else if line.isEmpty {
                            // Empty line = end of SSE event
                            if !currentData.isEmpty {
                                continuation.yield(SSEEvent(
                                    event: currentEvent,
                                    data: currentData
                                ))
                                currentEvent = nil
                                currentData = ""
                            }
                        }
                        // Lines starting with ":" are SSE comments — ignore
                    }
                    // Stream ended naturally — flush any remaining data
                    if !currentData.isEmpty {
                        continuation.yield(SSEEvent(
                            event: currentEvent,
                            data: currentData
                        ))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}
