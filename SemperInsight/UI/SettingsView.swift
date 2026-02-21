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
        .frame(width: 500, height: 560)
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

                Picker("Prompt template", selection: $config.selectedPromptId) {
                    Text("Auto (based on session mode)").tag("auto")
                    Divider()
                    ForEach(PromptLibrary.shared.prompts) { prompt in
                        Text(prompt.name).tag(prompt.id)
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
    }
}
