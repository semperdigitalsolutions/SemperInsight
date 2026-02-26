import Foundation

struct MiniMaxClient: AIProvider {
    let name = "MiniMax"

    private let apiKey: String
    private let model: String
    private let temperature: Double
    private let maxTokens: Int
    private let endpoint = URL(string: "https://api.minimax.io/v1/text/chatcompletion_v2")!

    init(apiKey: String, model: String = "MiniMax-M2.5-highspeed", temperature: Double = 0.7, maxTokens: Int = 512) {
        self.apiKey = apiKey
        self.model = model
        self.temperature = temperature
        self.maxTokens = maxTokens
    }

    func sendMessage(messages: [ChatMessage]) async throws -> AIProviderResponse {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30

        let body = MiniMaxRequest(
            model: model,
            messages: messages.map { MiniMaxMessage(role: $0.role.rawValue, content: $0.content) },
            temperature: temperature,
            max_tokens: maxTokens
        )
        request.httpBody = try JSONEncoder().encode(body)

        let (data, _) = try await performRequest(request)

        let response = try JSONDecoder().decode(MiniMaxResponse.self, from: data)

        // CRITICAL: MiniMax returns errors inside HTTP 200 responses
        if let baseResp = response.base_resp, baseResp.status_code != 0 {
            switch baseResp.status_code {
            case 2049:
                throw AIProviderError.invalidAPIKey
            case 1004:
                throw AIProviderError.rateLimited(retryAfter: nil)
            case 1008:
                throw AIProviderError.insufficientBalance
            default:
                throw AIProviderError.serverError(
                    statusCode: baseResp.status_code,
                    message: baseResp.status_msg ?? "Unknown MiniMax error"
                )
            }
        }

        let msg = response.choices?.first?.message
        guard let content = Self.firstNonEmpty(msg?.content, msg?.reasoning_content) else {
            throw AIProviderError.invalidResponse(details: "No content in MiniMax response")
        }

        return AIProviderResponse(
            content: content,
            tokensUsed: response.usage?.total_tokens,
            model: model
        )
    }

    func streamMessage(messages: [ChatMessage]) -> AsyncThrowingStream<AIStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    var request = URLRequest(url: endpoint)
                    request.httpMethod = "POST"
                    request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.timeoutInterval = 60

                    let body = MiniMaxStreamRequest(
                        model: model,
                        messages: messages.map { MiniMaxMessage(role: $0.role.rawValue, content: $0.content) },
                        temperature: temperature,
                        max_tokens: maxTokens
                    )
                    request.httpBody = try JSONEncoder().encode(body)

                    Log.ai.info("MiniMax: sending request to \(self.endpoint) with model=\(self.model)")

                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    guard let httpRes = response as? HTTPURLResponse else {
                        throw AIProviderError.invalidResponse(details: "Non-HTTP response")
                    }

                    Log.ai.info("MiniMax: HTTP \(httpRes.statusCode)")

                    if httpRes.statusCode != 200 {
                        // Try to read the error body for diagnostics
                        var errorBody = ""
                        for try await line in bytes.lines {
                            errorBody += line
                            if errorBody.count > 500 { break }
                        }
                        Log.ai.error("MiniMax HTTP error body: \(errorBody.prefix(500))")
                        throw AIProviderError.serverError(
                            statusCode: httpRes.statusCode,
                            message: "HTTP \(httpRes.statusCode): \(errorBody.prefix(200))"
                        )
                    }

                    var eventCount = 0
                    var tokenCount = 0

                    for try await sseEvent in SSEParser.events(from: bytes) {
                        eventCount += 1
                        guard let jsonData = sseEvent.data.data(using: .utf8) else {
                            Log.ai.debug("MiniMax SSE: could not convert event data to UTF-8")
                            continue
                        }

                        // Log first event for diagnostics
                        if eventCount == 1 {
                            Log.ai.info("MiniMax SSE first event: \(sseEvent.data.prefix(300))")
                        }

                        // Decode the stream chunk — log failures with detail and fall back to regex extraction
                        let chunk: MiniMaxStreamChunk?
                        do {
                            chunk = try JSONDecoder().decode(MiniMaxStreamChunk.self, from: jsonData)
                        } catch let decodingError {
                            Log.ai.warning("MiniMax SSE: failed to decode chunk #\(eventCount): \(decodingError) — raw: \(sseEvent.data.prefix(500))")
                            // Fallback: try to extract content via regex when JSON decode fails
                            // (e.g. MiniMax reasoning models may produce JSON with unescaped chars)
                            let token = Self.extractContentFallback(from: sseEvent.data)
                            if let token, !token.isEmpty {
                                tokenCount += 1
                                continuation.yield(AIStreamEvent(token: token))
                            }
                            chunk = nil
                        }

                        if let chunk {
                            // Check for MiniMax in-band errors
                            if let baseResp = chunk.base_resp, baseResp.status_code != 0 {
                                Log.ai.error("MiniMax in-band error: code=\(baseResp.status_code) msg=\(baseResp.status_msg ?? "nil")")
                                switch baseResp.status_code {
                                case 2049: throw AIProviderError.invalidAPIKey
                                case 1004: throw AIProviderError.rateLimited(retryAfter: nil)
                                case 1008: throw AIProviderError.insufficientBalance
                                default:
                                    throw AIProviderError.serverError(
                                        statusCode: baseResp.status_code,
                                        message: baseResp.status_msg ?? "Unknown MiniMax error"
                                    )
                                }
                            }

                            // MiniMax may return content in `delta` (streaming) or `message` (single-chunk).
                            // M2.5-highspeed reasoning models send `reasoning_content` first (thinking tokens)
                            // then `content` (the actual answer). We only stream `content` — reasoning is internal.
                            let delta = chunk.choices?.first?.delta
                            let message = chunk.choices?.first?.message
                            let content = Self.firstNonEmpty(delta?.content, message?.content)
                            if let content {
                                tokenCount += 1
                                continuation.yield(AIStreamEvent(token: content))
                            }
                        }
                    }

                    Log.ai.info("MiniMax stream complete: \(eventCount) SSE events, \(tokenCount) content tokens")
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    /// Returns the first non-nil, non-empty string from the candidates.
    private static func firstNonEmpty(_ candidates: String?...) -> String? {
        for candidate in candidates {
            if let c = candidate, !c.isEmpty { return c }
        }
        return nil
    }

    /// Fallback content extraction when JSONDecoder fails (e.g. unescaped chars in reasoning JSON).
    /// Extracts the `"content":"<value>"` field via simple pattern matching.
    /// Only extracts `content`, not `reasoning_content` (which is internal model thinking).
    private static func extractContentFallback(from raw: String) -> String? {
        for key in ["content"] {
            let pattern = "\"\(key)\":\"" // e.g. "reasoning_content":"
            guard let startRange = raw.range(of: pattern) else { continue }
            let afterKey = raw[startRange.upperBound...]
            // Find the closing quote that isn't escaped
            var result = ""
            var escaped = false
            for char in afterKey {
                if escaped {
                    result.append(char)
                    escaped = false
                } else if char == "\\" {
                    escaped = true
                    result.append(char)
                } else if char == "\"" {
                    break
                } else {
                    result.append(char)
                }
            }
            if !result.isEmpty { return result }
        }
        return nil
    }

    func validateAPIKey() async throws -> Bool {
        let testMessages = [
            ChatMessage(role: .user, content: "Hello")
        ]
        _ = try await sendMessage(messages: testMessages)
        return true
    }

}

// MARK: - Request/Response Types

private struct MiniMaxRequest: Encodable {
    let model: String
    let messages: [MiniMaxMessage]
    let temperature: Double
    let max_tokens: Int
}

private struct MiniMaxMessage: Codable {
    let role: String
    let content: String
}

private struct MiniMaxResponse: Decodable {
    let id: String?
    let choices: [MiniMaxChoice]?
    let usage: MiniMaxUsage?
    let base_resp: MiniMaxBaseResp?
}

private struct MiniMaxChoice: Decodable {
    let message: MiniMaxResponseMessage
}

private struct MiniMaxResponseMessage: Decodable {
    let role: String?
    let content: String?
    let reasoning_content: String?
}

private struct MiniMaxUsage: Decodable {
    let total_tokens: Int?
}

private struct MiniMaxBaseResp: Decodable {
    let status_code: Int
    let status_msg: String?
}

// MARK: - Streaming Types

private struct MiniMaxStreamRequest: Encodable {
    let model: String
    let messages: [MiniMaxMessage]
    let temperature: Double
    let max_tokens: Int
    let stream: Bool = true
}

private struct MiniMaxStreamChunk: Decodable {
    let choices: [MiniMaxStreamChoice]?
    let base_resp: MiniMaxBaseResp?
}

private struct MiniMaxStreamChoice: Decodable {
    let delta: MiniMaxDelta?
    let message: MiniMaxDelta?  // MiniMax may return full response in `message` instead of `delta`
}

private struct MiniMaxDelta: Decodable {
    let content: String?
    let reasoning_content: String?
}
