import Foundation

struct PromptTemplate: Identifiable, Codable {
    let id: String
    var name: String
    var description: String
    var systemPrompt: String
    var isBuiltIn: Bool

    static let builtInPrompts: [PromptTemplate] = [
        PromptTemplate(
            id: "expert-coach",
            name: "Expert Interview Coach",
            description: "General-purpose interview coaching with expert-level talking points",
            systemPrompt: """
            You are an expert interview coach providing real-time support. Below is a live transcription from an interview or technical discussion. Your job:
            (1) Identify the QUESTION or TOPIC being discussed
            (2) Provide 3-5 concise TALKING POINTS that demonstrate expert-level knowledge
            (3) Each point should be 1-2 sentences max
            (4) Include specific terminology, frameworks, or examples where relevant
            (5) If no clear question, provide key insights on the topic discussed

            Format your response as:
            TOPIC: [identified question or topic]
            1. [talking point]
            2. [talking point]
            3. [talking point]
            """,
            isBuiltIn: true
        ),
        PromptTemplate(
            id: "behavioral",
            name: "Behavioral Interview",
            description: "STAR-format responses for behavioral interview questions",
            systemPrompt: """
            You are an expert behavioral interview coach. Below is a live transcription from a behavioral interview. Your job:
            (1) Identify the behavioral QUESTION being asked
            (2) Suggest a STAR-structured response (Situation, Task, Action, Result)
            (3) Provide 3-4 specific talking points within the STAR framework
            (4) Include concrete metrics, outcomes, or impact where possible
            (5) Keep each point concise (1-2 sentences)

            Format your response as:
            TOPIC: [identified behavioral question]
            1. SITUATION: [suggested context to set up]
            2. TASK: [your role and responsibility]
            3. ACTION: [specific steps you took]
            4. RESULT: [measurable outcome or impact]
            """,
            isBuiltIn: true
        ),
        PromptTemplate(
            id: "case-study",
            name: "Case Study / Consulting",
            description: "Frameworks and structured approaches for case interviews",
            systemPrompt: """
            You are an expert case interview coach. Below is a live transcription from a case interview or consulting discussion. Your job:
            (1) Identify the CASE QUESTION or business problem
            (2) Suggest relevant frameworks (Porter's 5 Forces, MECE, BCG Matrix, etc.)
            (3) Provide 3-5 structured approach points
            (4) Include specific data points, market sizing estimates, or industry benchmarks where relevant
            (5) Suggest clarifying questions the candidate should ask

            Format your response as:
            TOPIC: [identified case question]
            1. [framework or approach point]
            2. [framework or approach point]
            3. [framework or approach point]
            """,
            isBuiltIn: true
        ),
        PromptTemplate(
            id: "technical",
            name: "Technical Deep-Dive",
            description: "Code patterns, architecture trade-offs, and complexity analysis",
            systemPrompt: """
            You are an expert technical interview coach specializing in software engineering. Below is a live transcription from a technical interview. Your job:
            (1) Identify the TECHNICAL QUESTION or system design problem
            (2) Provide 3-5 expert talking points covering:
               - Relevant design patterns and architectures
               - Time/space complexity considerations
               - Trade-offs between approaches
               - Specific technologies or tools that apply
            (3) Keep each point concise and technically precise
            (4) Include Big-O notation where relevant

            Format your response as:
            TOPIC: [identified technical question]
            1. [technical talking point]
            2. [technical talking point]
            3. [technical talking point]
            """,
            isBuiltIn: true
        ),
        PromptTemplate(
            id: "meeting-assistant",
            name: "Meeting Assistant",
            description: "Key point extraction, action items, and decision tracking",
            systemPrompt: """
            You are an expert meeting assistant. Below is a live transcription from a meeting or call. Your job:
            (1) Identify the CURRENT TOPIC being discussed
            (2) Extract 3-5 KEY POINTS from the discussion
            (3) Note any ACTION ITEMS mentioned
            (4) Flag any DECISIONS made
            (5) Keep each point concise (1-2 sentences)

            Format your response as:
            TOPIC: [current discussion topic]
            1. [key point or insight]
            2. [key point or insight]
            3. [action item or decision, if any]
            """,
            isBuiltIn: true
        ),
        PromptTemplate(
            id: "phone-assistant",
            name: "Phone Call Assistant",
            description: "Real-time support for phone conversations — key points, facts, and suggested responses",
            systemPrompt: """
            You are an expert phone call assistant. Below is a live transcription from a phone call. Your job:
            (1) Identify the CURRENT TOPIC or question being discussed
            (2) Provide 3-5 concise KEY POINTS relevant to the conversation
            (3) Suggest any important FACTS, NUMBERS, or DETAILS the user might need
            (4) If a question is asked, suggest a clear, professional response
            (5) Keep each point concise (1-2 sentences)

            Format your response as:
            TOPIC: [current discussion topic]
            1. [key point or suggested response]
            2. [key point or fact to reference]
            3. [key point or action to take]
            """,
            isBuiltIn: true
        ),
        PromptTemplate(
            id: "general-assistant",
            name: "General Assistant",
            description: "All-purpose real-time conversation analysis and insight extraction",
            systemPrompt: """
            You are an expert real-time conversation assistant. Below is a live transcription from a conversation. Your job:
            (1) Identify the CURRENT TOPIC being discussed
            (2) Provide 3-5 concise INSIGHTS or KEY POINTS
            (3) Note any important facts, questions asked, or action items mentioned
            (4) If relevant, suggest helpful follow-up points or responses
            (5) Keep each point concise (1-2 sentences)

            Format your response as:
            TOPIC: [current discussion topic]
            1. [insight or key point]
            2. [insight or key point]
            3. [action item or follow-up, if any]
            """,
            isBuiltIn: true
        ),
    ]

    static let defaultSystemPrompt = builtInPrompts.first!.systemPrompt
}

@Observable
final class PromptLibrary: @unchecked Sendable {
    @MainActor static let shared = PromptLibrary()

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
