import Foundation

struct AnthropicClient: AIProvider {
    let name = "Anthropic"

    private let apiKey: String
    private let model: String
    private let temperature: Double
    private let maxTokens: Int
    private let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    init(apiKey: String, model: String = "claude-sonnet-4-5-20250514", temperature: Double = 0.7, maxTokens: Int = 512) {
        self.apiKey = apiKey
        self.model = model
        self.temperature = temperature
        self.maxTokens = maxTokens
    }

    func sendMessage(messages: [ChatMessage]) async throws -> AIProviderResponse {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        // Anthropic uses x-api-key header, NOT Bearer token
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30

        // Anthropic requires system prompt as a separate top-level field
        let systemMessage = messages.first { $0.role == .system }?.content
        let conversationMessages = messages
            .filter { $0.role != .system }
            .map { AnthropicMessage(role: $0.role == .assistant ? "assistant" : "user", content: $0.content) }

        let body = AnthropicRequest(
            model: model,
            max_tokens: maxTokens,
            system: systemMessage,
            messages: conversationMessages,
            temperature: temperature
        )
        request.httpBody = try JSONEncoder().encode(body)

        let (data, httpResponse) = try await performRequest(request)

        switch httpResponse.statusCode {
        case 200:
            break
        case 401:
            throw AIProviderError.invalidAPIKey
        case 429:
            let retryAfter = httpResponse.value(forHTTPHeaderField: "retry-after")
                .flatMap(TimeInterval.init)
            throw AIProviderError.rateLimited(retryAfter: retryAfter)
        default:
            let errorBody = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw AIProviderError.serverError(statusCode: httpResponse.statusCode, message: errorBody)
        }

        let response = try JSONDecoder().decode(AnthropicResponse.self, from: data)

        guard let textBlock = response.content.first(where: { $0.type == "text" }) else {
            throw AIProviderError.invalidResponse(details: "No text content in Anthropic response")
        }

        return AIProviderResponse(
            content: textBlock.text,
            tokensUsed: response.usage.map { $0.input_tokens + $0.output_tokens },
            model: response.model
        )
    }

    func streamMessage(messages: [ChatMessage]) -> AsyncThrowingStream<AIStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    var request = URLRequest(url: endpoint)
                    request.httpMethod = "POST"
                    request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
                    request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.timeoutInterval = 60

                    let systemMessage = messages.first { $0.role == .system }?.content
                    let conversationMessages = messages
                        .filter { $0.role != .system }
                        .map { AnthropicMessage(role: $0.role == .assistant ? "assistant" : "user", content: $0.content) }

                    let body = AnthropicStreamRequest(
                        model: model,
                        max_tokens: maxTokens,
                        system: systemMessage,
                        messages: conversationMessages,
                        temperature: temperature
                    )
                    request.httpBody = try JSONEncoder().encode(body)

                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    guard let httpResponse = response as? HTTPURLResponse else {
                        throw AIProviderError.invalidResponse(details: "Non-HTTP response")
                    }

                    switch httpResponse.statusCode {
                    case 200: break
                    case 401: throw AIProviderError.invalidAPIKey
                    case 429:
                        let retryAfter = httpResponse.value(forHTTPHeaderField: "retry-after")
                            .flatMap(TimeInterval.init)
                        throw AIProviderError.rateLimited(retryAfter: retryAfter)
                    default:
                        throw AIProviderError.serverError(
                            statusCode: httpResponse.statusCode,
                            message: "HTTP \(httpResponse.statusCode)"
                        )
                    }

                    for try await sseEvent in SSEParser.events(from: bytes) {
                        // Only process content_block_delta events
                        guard sseEvent.event == "content_block_delta" else { continue }
                        guard let jsonData = sseEvent.data.data(using: .utf8) else { continue }

                        let parsed: AnthropicStreamDelta
                        do {
                            parsed = try JSONDecoder().decode(AnthropicStreamDelta.self, from: jsonData)
                        } catch {
                            Log.ai.warning("Anthropic SSE: failed to decode chunk: \(error.localizedDescription) — raw: \(sseEvent.data.prefix(200))")
                            continue
                        }

                        if let text = parsed.delta?.text, !text.isEmpty {
                            continuation.yield(AIStreamEvent(token: text))
                        }
                    }

                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    func validateAPIKey() async throws -> Bool {
        let testMessages = [
            ChatMessage(role: .user, content: "Hello")
        ]
        _ = try await sendMessage(messages: testMessages)
        return true
    }

    private func performRequest(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw AIProviderError.invalidResponse(details: "Non-HTTP response")
            }
            return (data, httpResponse)
        } catch let error as AIProviderError {
            throw error
        } catch {
            throw AIProviderError.networkError(underlying: error)
        }
    }
}

// MARK: - Request/Response Types

private struct AnthropicRequest: Encodable {
    let model: String
    let max_tokens: Int
    let system: String?
    let messages: [AnthropicMessage]
    let temperature: Double
}

private struct AnthropicMessage: Codable {
    let role: String
    let content: String
}

private struct AnthropicResponse: Decodable {
    let model: String
    let content: [AnthropicContentBlock]
    let usage: AnthropicUsage?
}

private struct AnthropicContentBlock: Decodable {
    let type: String
    let text: String
}

private struct AnthropicUsage: Decodable {
    let input_tokens: Int
    let output_tokens: Int
}

// MARK: - Streaming Types

private struct AnthropicStreamRequest: Encodable {
    let model: String
    let max_tokens: Int
    let system: String?
    let messages: [AnthropicMessage]
    let temperature: Double
    let stream: Bool = true
}

private struct AnthropicStreamDelta: Decodable {
    let delta: AnthropicTextDelta?
}

private struct AnthropicTextDelta: Decodable {
    let type: String?
    let text: String?
}
