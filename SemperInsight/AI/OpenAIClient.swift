import Foundation

struct OpenAIClient: AIProvider {
    let name = "OpenAI"

    private let apiKey: String
    private let model: String
    private let temperature: Double
    private let maxTokens: Int
    private let endpoint = URL(string: "https://api.openai.com/v1/chat/completions")!

    init(apiKey: String, model: String = "gpt-4o", temperature: Double = 0.7, maxTokens: Int = 512) {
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

        let body = OpenAIRequest(
            model: model,
            messages: messages.map { OpenAIMessage(role: $0.role.rawValue, content: $0.content) },
            temperature: temperature,
            max_tokens: maxTokens
        )
        request.httpBody = try JSONEncoder().encode(body)

        let (data, httpResponse) = try await performRequest(request)

        switch httpResponse.statusCode {
        case 200:
            break
        case 401:
            throw AIProviderError.invalidAPIKey
        case 429:
            let retryAfter = httpResponse.value(forHTTPHeaderField: "Retry-After")
                .flatMap(TimeInterval.init)
            throw AIProviderError.rateLimited(retryAfter: retryAfter)
        default:
            let errorBody = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw AIProviderError.serverError(statusCode: httpResponse.statusCode, message: errorBody)
        }

        let response = try JSONDecoder().decode(OpenAIResponse.self, from: data)

        guard let content = response.choices.first?.message.content else {
            throw AIProviderError.invalidResponse(details: "No content in OpenAI response")
        }

        return AIProviderResponse(
            content: content,
            tokensUsed: response.usage?.total_tokens,
            model: response.model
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

                    let body = OpenAIStreamRequest(
                        model: model,
                        messages: messages.map { OpenAIMessage(role: $0.role.rawValue, content: $0.content) },
                        temperature: temperature,
                        max_tokens: maxTokens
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
                        let retryAfter = httpResponse.value(forHTTPHeaderField: "Retry-After")
                            .flatMap(TimeInterval.init)
                        throw AIProviderError.rateLimited(retryAfter: retryAfter)
                    default:
                        throw AIProviderError.serverError(
                            statusCode: httpResponse.statusCode,
                            message: "HTTP \(httpResponse.statusCode)"
                        )
                    }

                    for try await sseEvent in SSEParser.events(from: bytes) {
                        guard let jsonData = sseEvent.data.data(using: .utf8) else { continue }

                        let chunk: OpenAIStreamChunk
                        do {
                            chunk = try JSONDecoder().decode(OpenAIStreamChunk.self, from: jsonData)
                        } catch {
                            Log.ai.warning("OpenAI SSE: failed to decode chunk: \(error.localizedDescription) — raw: \(sseEvent.data.prefix(200))")
                            continue
                        }

                        if let content = chunk.choices.first?.delta.content, !content.isEmpty {
                            continuation.yield(AIStreamEvent(token: content))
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

private struct OpenAIRequest: Encodable {
    let model: String
    let messages: [OpenAIMessage]
    let temperature: Double
    let max_tokens: Int
}

private struct OpenAIMessage: Codable {
    let role: String
    let content: String
}

private struct OpenAIResponse: Decodable {
    let model: String
    let choices: [OpenAIChoice]
    let usage: OpenAIUsage?
}

private struct OpenAIChoice: Decodable {
    let message: OpenAIMessage
}

private struct OpenAIUsage: Decodable {
    let total_tokens: Int?
}

// MARK: - Streaming Types

private struct OpenAIStreamRequest: Encodable {
    let model: String
    let messages: [OpenAIMessage]
    let temperature: Double
    let max_tokens: Int
    let stream: Bool = true
}

private struct OpenAIStreamChunk: Decodable {
    let choices: [OpenAIStreamChoice]
}

private struct OpenAIStreamChoice: Decodable {
    let delta: OpenAIDelta
}

private struct OpenAIDelta: Decodable {
    let content: String?
}
