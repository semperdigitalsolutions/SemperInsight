import Foundation

enum AIProviderFactory {
    static func makeProvider(
        type: AIProviderType,
        apiKey: String,
        model: String? = nil,
        temperature: Double = 0.7,
        maxTokens: Int = 512
    ) -> any AIProvider {
        let resolvedModel = model ?? type.defaultModel
        switch type {
        case .minimax:
            return MiniMaxClient(apiKey: apiKey, model: resolvedModel, temperature: temperature, maxTokens: maxTokens)
        case .openai:
            return OpenAIClient(apiKey: apiKey, model: resolvedModel, temperature: temperature, maxTokens: maxTokens)
        case .anthropic:
            return AnthropicClient(apiKey: apiKey, model: resolvedModel, temperature: temperature, maxTokens: maxTokens)
        case .gemini:
            return GeminiClient(apiKey: apiKey, model: resolvedModel, temperature: temperature, maxTokens: maxTokens)
        }
    }
}
