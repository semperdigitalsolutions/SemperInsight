import Foundation

struct GeminiClient: AIProvider {
    let name = "Google Gemini"

    private let apiKey: String
    private let model: String
    private let temperature: Double
    private let maxTokens: Int

    init(apiKey: String, model: String = "gemini-2.0-flash", temperature: Double = 0.7, maxTokens: Int = 512) {
        self.apiKey = apiKey
        self.model = model
        self.temperature = temperature
        self.maxTokens = maxTokens
    }

    private var endpoint: URL {
        URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent?key=\(apiKey)")!
    }

    func sendMessage(messages: [ChatMessage]) async throws -> AIProviderResponse {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30

        // Gemini uses systemInstruction for system prompts, and "model" instead of "assistant"
        let systemMessage = messages.first { $0.role == .system }?.content
        let conversationMessages = messages
            .filter { $0.role != .system }
            .map { msg in
                GeminiContent(
                    role: msg.role == .assistant ? "model" : "user",
                    parts: [GeminiPart(text: msg.content)]
                )
            }

        var systemInstruction: GeminiContent?
        if let systemMsg = systemMessage {
            systemInstruction = GeminiContent(role: nil, parts: [GeminiPart(text: systemMsg)])
        }

        let body = GeminiRequest(
            systemInstruction: systemInstruction,
            contents: conversationMessages,
            generationConfig: GeminiGenerationConfig(
                temperature: temperature,
                maxOutputTokens: maxTokens
            )
        )
        request.httpBody = try JSONEncoder().encode(body)

        let (data, httpResponse) = try await performRequest(request)

        switch httpResponse.statusCode {
        case 200:
            break
        case 400:
            let errorBody = String(data: data, encoding: .utf8) ?? "Bad request"
            if errorBody.contains("API_KEY") {
                throw AIProviderError.invalidAPIKey
            }
            throw AIProviderError.serverError(statusCode: 400, message: errorBody)
        case 429:
            throw AIProviderError.rateLimited(retryAfter: nil)
        default:
            let errorBody = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw AIProviderError.serverError(statusCode: httpResponse.statusCode, message: errorBody)
        }

        let response = try JSONDecoder().decode(GeminiResponse.self, from: data)

        guard let text = response.candidates?.first?.content.parts.first?.text else {
            throw AIProviderError.invalidResponse(details: "No text content in Gemini response")
        }

        return AIProviderResponse(
            content: text,
            tokensUsed: response.usageMetadata.map { $0.totalTokenCount },
            model: model
        )
    }

    private var streamEndpoint: URL {
        URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):streamGenerateContent?alt=sse&key=\(apiKey)")!
    }

    func streamMessage(messages: [ChatMessage]) -> AsyncThrowingStream<AIStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    var request = URLRequest(url: streamEndpoint)
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.timeoutInterval = 60

                    let systemMessage = messages.first { $0.role == .system }?.content
                    let conversationMessages = messages
                        .filter { $0.role != .system }
                        .map { msg in
                            GeminiContent(
                                role: msg.role == .assistant ? "model" : "user",
                                parts: [GeminiPart(text: msg.content)]
                            )
                        }

                    var systemInstruction: GeminiContent?
                    if let systemMsg = systemMessage {
                        systemInstruction = GeminiContent(role: nil, parts: [GeminiPart(text: systemMsg)])
                    }

                    let body = GeminiRequest(
                        systemInstruction: systemInstruction,
                        contents: conversationMessages,
                        generationConfig: GeminiGenerationConfig(
                            temperature: temperature,
                            maxOutputTokens: maxTokens
                        )
                    )
                    request.httpBody = try JSONEncoder().encode(body)

                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    guard let httpResponse = response as? HTTPURLResponse else {
                        throw AIProviderError.invalidResponse(details: "Non-HTTP response")
                    }

                    switch httpResponse.statusCode {
                    case 200: break
                    case 400:
                        throw AIProviderError.invalidAPIKey
                    case 429:
                        throw AIProviderError.rateLimited(retryAfter: nil)
                    default:
                        throw AIProviderError.serverError(
                            statusCode: httpResponse.statusCode,
                            message: "HTTP \(httpResponse.statusCode)"
                        )
                    }

                    for try await sseEvent in SSEParser.events(from: bytes) {
                        guard let jsonData = sseEvent.data.data(using: .utf8) else { continue }

                        let chunk: GeminiResponse
                        do {
                            chunk = try JSONDecoder().decode(GeminiResponse.self, from: jsonData)
                        } catch {
                            Log.ai.warning("Gemini SSE: failed to decode chunk: \(error.localizedDescription) — raw: \(sseEvent.data.prefix(200))")
                            continue
                        }

                        if let text = chunk.candidates?.first?.content.parts.first?.text, !text.isEmpty {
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

private struct GeminiRequest: Encodable {
    let systemInstruction: GeminiContent?
    let contents: [GeminiContent]
    let generationConfig: GeminiGenerationConfig?
}

private struct GeminiContent: Codable {
    let role: String?
    let parts: [GeminiPart]
}

private struct GeminiPart: Codable {
    let text: String
}

private struct GeminiGenerationConfig: Encodable {
    let temperature: Double
    let maxOutputTokens: Int
}

private struct GeminiResponse: Decodable {
    let candidates: [GeminiCandidate]?
    let usageMetadata: GeminiUsageMetadata?
}

private struct GeminiCandidate: Decodable {
    let content: GeminiContent
}

private struct GeminiUsageMetadata: Decodable {
    let totalTokenCount: Int
}
