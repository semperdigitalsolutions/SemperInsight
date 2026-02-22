import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem {
                    Label("General", systemImage: "gear")
                }

            AudioSettingsTab()
                .tabItem {
                    Label("Audio", systemImage: "waveform")
                }

            AISettingsTab()
                .tabItem {
                    Label("AI", systemImage: "brain")
                }
        }
        .frame(width: 520, height: 640)
    }
}

// MARK: - General Tab

struct GeneralSettingsTab: View {
    @State private var config = Configuration.shared
    @State private var apiKey: String = ""
    @State private var showAPIKey: Bool = false
    @State private var validationStatus: ValidationStatus = .none

    enum ValidationStatus {
        case none, validating, valid, invalid(String)
    }

    var body: some View {
        Form {
            Section("API Key (\(config.providerType.displayName))") {
                HStack {
                    if showAPIKey {
                        TextField("Enter API key...", text: $apiKey)
                            .textFieldStyle(.roundedBorder)
                    } else {
                        SecureField("Enter API key...", text: $apiKey)
                            .textFieldStyle(.roundedBorder)
                    }

                    Button {
                        showAPIKey.toggle()
                    } label: {
                        Image(systemName: showAPIKey ? "eye.slash" : "eye")
                    }

                    Button("Save") {
                        saveAPIKey()
                    }
                    .disabled(apiKey.isEmpty)

                    Button("Validate") {
                        Task { await validateAPIKey() }
                    }
                    .disabled(apiKey.isEmpty)
                }

                switch validationStatus {
                case .none:
                    EmptyView()
                case .validating:
                    HStack {
                        ProgressView()
                            .controlSize(.small)
                        Text("Validating...")
                            .font(.caption)
                    }
                case .valid:
                    Label("API key is valid", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.caption)
                case .invalid(let message):
                    Label(message, systemImage: "xmark.circle.fill")
                        .foregroundStyle(.red)
                        .font(.caption)
                }
            }

            Section("Appearance") {
                HStack {
                    Text("Overlay Opacity")
                    Slider(value: $config.overlayOpacity, in: 0.5...1.0, step: 0.05)
                    Text("\(Int(config.overlayOpacity * 100))%")
                        .frame(width: 40)
                        .font(.caption)
                }
            }

            Section("Startup") {
                Toggle("Launch at login", isOn: $config.launchAtLogin)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            apiKey = KeychainHelper.getAPIKey(for: config.providerType) ?? ""
        }
    }

    private func saveAPIKey() {
        try? KeychainHelper.saveAPIKey(apiKey, for: config.providerType)
        validationStatus = .none
    }

    private func validateAPIKey() async {
        saveAPIKey()
        validationStatus = .validating

        let provider: any AIProvider
        switch config.providerType {
        case .minimax:
            provider = MiniMaxClient(apiKey: apiKey)
        case .openai:
            provider = OpenAIClient(apiKey: apiKey)
        case .anthropic:
            provider = AnthropicClient(apiKey: apiKey)
        case .gemini:
            provider = GeminiClient(apiKey: apiKey)
        }

        do {
            _ = try await provider.validateAPIKey()
            validationStatus = .valid
        } catch {
            validationStatus = .invalid(error.localizedDescription)
        }
    }
}

// MARK: - Audio Tab

struct AudioSettingsTab: View {
    @State private var config = Configuration.shared

    var body: some View {
        Form {
            Section("Transcription Engine") {
                Picker("Engine", selection: $config.transcriptionEngine) {
                    ForEach(TranscriptionEngineType.allCases, id: \.rawValue) { engine in
                        Text(engine.displayName).tag(engine.rawValue)
                    }
                }

                Picker("Language", selection: $config.speechLanguage) {
                    Text("English (US)").tag("en-US")
                    Text("English (UK)").tag("en-GB")
                    Text("Spanish").tag("es-ES")
                    Text("French").tag("fr-FR")
                    Text("German").tag("de-DE")
                    Text("Japanese").tag("ja-JP")
                    Text("Chinese (Mandarin)").tag("zh-CN")
                }
            }

            Section("Timing") {
                HStack {
                    Text("Transcription chunk interval")
                    Slider(value: $config.transcriptionChunkInterval, in: 2...15, step: 1)
                    Text("\(Int(config.transcriptionChunkInterval))s")
                        .frame(width: 30)
                        .font(.caption)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - AI Tab

struct AISettingsTab: View {
    @State private var config = Configuration.shared
    @State private var apiKeys: [AIProviderType: String] = [:]

    // Prompt editor state
    @State private var editingPrompt: PromptTemplate?
    @State private var showDeleteConfirmation = false
    @State private var promptEditorExpanded = false

    var body: some View {
        Form {
            Section("Session Mode") {
                Picker("Default mode", selection: $config.sessionTypeRaw) {
                    ForEach(SessionType.allCases) { type in
                        Label(type.displayName, systemImage: type.iconName)
                            .tag(type.rawValue)
                    }
                }
                .pickerStyle(.segmented)

                Text("Sets the default AI prompt and export format for new sessions.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Provider") {
                Picker("AI Provider", selection: $config.selectedProvider) {
                    ForEach(AIProviderType.allCases, id: \.rawValue) { provider in
                        Text(provider.displayName).tag(provider.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: config.selectedProvider) { _, newValue in
                    if let type = AIProviderType(rawValue: newValue) {
                        config.selectedModel = type.defaultModel
                    }
                }

                Picker("Model", selection: $config.selectedModel) {
                    ForEach(config.providerType.availableModels, id: \.self) { model in
                        Text(model).tag(model)
                    }
                }
            }

            Section("Response Behavior") {
                HStack {
                    Text("Response interval")
                    Slider(value: $config.responseInterval, in: 5...60, step: 5)
                    Text("\(Int(config.responseInterval))s")
                        .frame(width: 30)
                        .font(.caption)
                }

                HStack {
                    Text("Temperature")
                    Slider(value: $config.temperature, in: 0...1, step: 0.1)
                    Text(String(format: "%.1f", config.temperature))
                        .frame(width: 30)
                        .font(.caption)
                }

                Stepper("Conversation memory: \(config.conversationMemoryDepth) turns",
                        value: $config.conversationMemoryDepth, in: 1...20)

                // Prompt picker with + New button
                HStack {
                    Picker("Prompt template", selection: $config.selectedPromptId) {
                        Text("Auto (based on session mode)").tag("auto")
                        Divider()
                        ForEach(PromptLibrary.shared.prompts) { prompt in
                            Text(prompt.name).tag(prompt.id)
                        }
                    }
                    .onChange(of: config.selectedPromptId) { _, newValue in
                        loadSelectedPromptForEditing(id: newValue)
                    }

                    Button {
                        let newPrompt = PromptLibrary.shared.createNewPrompt()
                        config.selectedPromptId = newPrompt.id
                        editingPrompt = newPrompt
                        promptEditorExpanded = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .help("Create new prompt")
                }

                // Inline prompt editor
                DisclosureGroup("Edit Prompt", isExpanded: $promptEditorExpanded) {
                    if var prompt = editingPrompt {
                        VStack(alignment: .leading, spacing: 8) {
                            // Name field
                            HStack {
                                Text("Name")
                                    .frame(width: 70, alignment: .leading)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextField("Prompt name", text: Binding(
                                    get: { prompt.name },
                                    set: { newValue in
                                        prompt.name = newValue
                                        editingPrompt = prompt
                                    }
                                ))
                                .textFieldStyle(.roundedBorder)
                            }

                            // Description field
                            HStack {
                                Text("Description")
                                    .frame(width: 70, alignment: .leading)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextField("Brief description", text: Binding(
                                    get: { prompt.description },
                                    set: { newValue in
                                        prompt.description = newValue
                                        editingPrompt = prompt
                                    }
                                ))
                                .textFieldStyle(.roundedBorder)
                            }

                            // System prompt editor
                            Text("System Prompt")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            TextEditor(text: Binding(
                                get: { prompt.systemPrompt },
                                set: { newValue in
                                    prompt.systemPrompt = newValue
                                    editingPrompt = prompt
                                }
                            ))
                            .font(.system(size: 11, design: .monospaced))
                            .frame(height: 200)
                            .border(Color.gray.opacity(0.3))

                            Text("\(prompt.systemPrompt.count) characters")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)

                            // Action buttons
                            HStack(spacing: 12) {
                                Button("Save Changes") {
                                    if let p = editingPrompt {
                                        PromptLibrary.shared.saveCustomPrompt(p)
                                        editingPrompt = PromptLibrary.shared.getPrompt(id: p.id)
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)

                                Button("Duplicate") {
                                    if let p = editingPrompt {
                                        let dup = PromptLibrary.shared.duplicatePrompt(p)
                                        config.selectedPromptId = dup.id
                                        editingPrompt = dup
                                    }
                                }
                                .controlSize(.small)

                                // Delete: only for custom prompts (not built-in overrides)
                                if !PromptLibrary.shared.isBuiltInId(prompt.id) {
                                    Button("Delete", role: .destructive) {
                                        showDeleteConfirmation = true
                                    }
                                    .controlSize(.small)
                                }

                                Spacer()

                                // Reset to Default: only for built-in prompts with overrides
                                if PromptLibrary.shared.isBuiltInId(prompt.id),
                                   PromptLibrary.shared.hasCustomOverride(id: prompt.id) {
                                    Button("Reset to Default") {
                                        PromptLibrary.shared.resetBuiltInPrompt(id: prompt.id)
                                        editingPrompt = PromptLibrary.shared.getPrompt(id: prompt.id)
                                    }
                                    .controlSize(.small)
                                    .foregroundStyle(.orange)
                                }
                            }

                            if PromptLibrary.shared.isBuiltInId(prompt.id) {
                                Text("Built-in prompt \(PromptLibrary.shared.hasCustomOverride(id: prompt.id) ? "(modified)" : "")")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .alert("Delete Prompt", isPresented: $showDeleteConfirmation) {
                            Button("Cancel", role: .cancel) { }
                            Button("Delete", role: .destructive) {
                                if let p = editingPrompt {
                                    PromptLibrary.shared.deleteCustomPrompt(id: p.id)
                                    config.selectedPromptId = "auto"
                                    editingPrompt = nil
                                    promptEditorExpanded = false
                                }
                            }
                        } message: {
                            Text("Are you sure you want to delete \"\(prompt.name)\"? This cannot be undone.")
                        }
                    } else {
                        Text("Select a prompt template above to edit it.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .onChange(of: promptEditorExpanded) { _, expanded in
                    if expanded && editingPrompt == nil {
                        loadSelectedPromptForEditing(id: config.selectedPromptId)
                    }
                }
            }

            Section("Session") {
                Toggle("Auto-save sessions", isOn: $config.autoSaveSession)

                if config.autoSaveSession {
                    HStack {
                        Text("Save directory:")
                        TextField("", text: $config.sessionSaveDirectory)
                            .textFieldStyle(.roundedBorder)
                    }
                }
            }

            Section("Pre-Session Context") {
                Text("Paste background info (resume, job description, company details, call agenda) to give the AI relevant context before you start.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextEditor(text: $config.preSessionContext)
                    .font(.system(size: 12))
                    .frame(height: 120)
                    .border(Color.gray.opacity(0.3))

                if !config.preSessionContext.isEmpty {
                    HStack {
                        Text("\(config.preSessionContext.count) characters")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Clear") {
                            config.preSessionContext = ""
                        }
                        .font(.caption)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            loadSelectedPromptForEditing(id: config.selectedPromptId)
        }
    }

    private func loadSelectedPromptForEditing(id: String) {
        if id == "auto" {
            // Resolve auto to the session type's default prompt
            let sessionType = SessionType(rawValue: config.sessionTypeRaw) ?? .general
            editingPrompt = PromptLibrary.shared.getPrompt(id: sessionType.defaultPromptId)
        } else {
            editingPrompt = PromptLibrary.shared.getPrompt(id: id)
        }
    }
}
