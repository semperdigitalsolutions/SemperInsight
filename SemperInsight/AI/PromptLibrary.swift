import Foundation

@Observable
@MainActor
final class PromptLibrary {
    static let shared = PromptLibrary()

    private(set) var prompts: [PromptTemplate] = []
    private let customPromptsDirectory: URL

    private init() {
        let docsDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents/SemperInsight/Prompts")
        self.customPromptsDirectory = docsDir

        // Ensure directory exists
        try? FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)

        loadPrompts()
    }

    func getPrompt(id: String) -> PromptTemplate? {
        prompts.first { $0.id == id }
    }

    func saveCustomPrompt(_ prompt: PromptTemplate) {
        var mutablePrompt = prompt
        mutablePrompt.isBuiltIn = false

        let fileURL = customPromptsDirectory.appendingPathComponent("\(prompt.id).json")
        if let data = try? JSONEncoder().encode(mutablePrompt) {
            try? data.write(to: fileURL)
        }

        loadPrompts()
    }

    func deleteCustomPrompt(id: String) {
        let fileURL = customPromptsDirectory.appendingPathComponent("\(id).json")
        try? FileManager.default.removeItem(at: fileURL)
        loadPrompts()
    }

    func duplicatePrompt(_ prompt: PromptTemplate) -> PromptTemplate {
        let newPrompt = PromptTemplate(
            id: UUID().uuidString,
            name: "\(prompt.name) (Copy)",
            description: prompt.description,
            systemPrompt: prompt.systemPrompt,
            isBuiltIn: false
        )
        saveCustomPrompt(newPrompt)
        return newPrompt
    }

    /// Whether the given ID belongs to a built-in prompt
    func isBuiltInId(_ id: String) -> Bool {
        PromptTemplate.builtInPrompts.contains { $0.id == id }
    }

    /// Whether a built-in prompt has been overridden by a custom file
    func hasCustomOverride(id: String) -> Bool {
        let fileURL = customPromptsDirectory.appendingPathComponent("\(id).json")
        return FileManager.default.fileExists(atPath: fileURL.path)
    }

    /// Reset a built-in prompt to its original text by deleting any custom override
    func resetBuiltInPrompt(id: String) {
        guard isBuiltInId(id) else { return }
        let fileURL = customPromptsDirectory.appendingPathComponent("\(id).json")
        try? FileManager.default.removeItem(at: fileURL)
        loadPrompts()
    }

    /// Create a new blank custom prompt and persist it
    func createNewPrompt() -> PromptTemplate {
        let prompt = PromptTemplate(
            id: UUID().uuidString,
            name: "New Prompt",
            description: "Custom prompt template",
            systemPrompt: "You are a helpful assistant. Below is a live transcription. Your job:\n(1) Identify the current topic\n(2) Provide 3-5 concise key points\n\nFormat your response as:\nTOPIC: [topic]\n1. [point]\n2. [point]\n3. [point]",
            isBuiltIn: false
        )
        saveCustomPrompt(prompt)
        return prompt
    }

    private func loadPrompts() {
        let builtInIds = Set(PromptTemplate.builtInPrompts.map(\.id))
        var allPrompts = PromptTemplate.builtInPrompts
        var overrides: [String: PromptTemplate] = [:]

        // Load custom prompts from disk
        if let files = try? FileManager.default.contentsOfDirectory(at: customPromptsDirectory, includingPropertiesForKeys: nil) {
            for file in files where file.pathExtension == "json" {
                if let data = try? Data(contentsOf: file),
                   let prompt = try? JSONDecoder().decode(PromptTemplate.self, from: data) {
                    if builtInIds.contains(prompt.id) {
                        // Custom file overrides a built-in prompt
                        overrides[prompt.id] = prompt
                    } else {
                        allPrompts.append(prompt)
                    }
                }
            }
        }

        // Apply overrides: replace built-in prompts with custom versions
        if !overrides.isEmpty {
            allPrompts = allPrompts.map { prompt in
                overrides[prompt.id] ?? prompt
            }
        }

        prompts = allPrompts
    }
}
