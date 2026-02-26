import Foundation

enum ChatRole: String, Codable, Sendable {
    case system
    case user
    case assistant
}

struct ChatMessage: Sendable {
    let role: ChatRole
    let content: String
}

struct AIProviderResponse: Sendable {
    let content: String
    let tokensUsed: Int?
    let model: String
}

enum AIProviderError: LocalizedError {
    case invalidAPIKey
    case rateLimited(retryAfter: TimeInterval?)
    case networkError(underlying: Error)
    case invalidResponse(details: String)
    case insufficientBalance
    case serverError(statusCode: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .invalidAPIKey:
            "Invalid API key. Please check your key in Settings."
        case .rateLimited(let retryAfter):
            if let seconds = retryAfter {
                "Rate limited. Please wait \(Int(seconds)) seconds."
            } else {
                "Rate limited. Please try again shortly."
            }
        case .networkError(let underlying):
            "Network error: \(underlying.localizedDescription)"
        case .invalidResponse(let details):
            "Invalid response from AI provider: \(details)"
        case .insufficientBalance:
            "Insufficient account balance. Please top up your account."
        case .serverError(_, let message):
            "Server error: \(message)"
        }
    }
}

/// A single streaming token from an AI provider
struct AIStreamEvent: Sendable {
    let token: String
}

protocol AIProvider: Sendable {
    var name: String { get }
    func sendMessage(messages: [ChatMessage]) async throws -> AIProviderResponse
    func streamMessage(messages: [ChatMessage]) -> AsyncThrowingStream<AIStreamEvent, Error>
    func validateAPIKey() async throws -> Bool
}

// MARK: - Shared Networking

extension AIProvider {
    /// Shared HTTP request execution. Wraps URLSession errors in AIProviderError.networkError.
    func performRequest(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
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

// Default streaming implementation: wraps sendMessage into a single-event stream
extension AIProvider {
    func streamMessage(messages: [ChatMessage]) -> AsyncThrowingStream<AIStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    let response = try await self.sendMessage(messages: messages)
                    continuation.yield(AIStreamEvent(token: response.content))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}
