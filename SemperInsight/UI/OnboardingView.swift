import SwiftUI
import ScreenCaptureKit

struct OnboardingView: View {
    @Bindable var appState: AppState
    let onComplete: () -> Void

    @State private var currentStep = 0
    @State private var apiKey = ""
    @State private var selectedProvider = AIProviderType.minimax
    @State private var permissionGranted = false
    @State private var validationStatus: OnboardingValidationStatus = .idle

    enum OnboardingValidationStatus {
        case idle, validating, success, failed(String)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Step indicator
            HStack(spacing: 8) {
                ForEach(0..<4, id: \.self) { step in
                    Circle()
                        .fill(step <= currentStep ? Color.blue : Color.gray.opacity(0.3))
                        .frame(width: 8, height: 8)
                }
            }
            .padding(.top, 20)

            Spacer()

            // Step content
            Group {
                switch currentStep {
                case 0: welcomeStep
                case 1: permissionStep
                case 2: apiKeyStep
                case 3: readyStep
                default: EmptyView()
                }
            }
            .frame(maxWidth: 400)

            Spacer()

            // Navigation
            HStack {
                if currentStep > 0 {
                    Button("Back") {
                        withAnimation { currentStep -= 1 }
                    }
                }

                Spacer()

                Button(currentStep == 3 ? "Get Started" : "Next") {
                    if currentStep == 3 {
                        completeOnboarding()
                    } else {
                        withAnimation { currentStep += 1 }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canProceed)
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 24)
        }
        .frame(width: 500, height: 450)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Steps

    private var welcomeStep: some View {
        VStack(spacing: 16) {
            Image(systemName: "brain.head.profile")
                .font(.system(size: 64))
                .foregroundStyle(.blue)

            Text("Welcome to Semper Insight")
                .font(.title.bold())

            Text("Your real-time AI companion for interviews, phone calls, and meetings. Get expert insights as conversations happen.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                feature(icon: "mic.fill", text: "Captures system audio from any app")
                feature(icon: "text.bubble", text: "Transcribes speech on-device (private)")
                feature(icon: "sparkles", text: "Provides real-time AI insights for any conversation")
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 32)
    }

    private var permissionStep: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.shield")
                .font(.system(size: 48))
                .foregroundStyle(.orange)

            Text("Screen Recording Permission")
                .font(.title2.bold())

            Text("Semper Insight needs Screen Recording permission to capture system audio. This is a macOS requirement — the app only listens to audio and never accesses your screen content.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            if permissionGranted {
                Label("Permission granted", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Button("Grant Permission") {
                    Task { await requestPermission() }
                }
                .buttonStyle(.borderedProminent)

                Text("A system dialog will appear. Click \"Allow\" to continue.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 32)
        .onAppear {
            Task { permissionGranted = await AudioCaptureManager.checkPermission() }
        }
    }

    private var apiKeyStep: some View {
        VStack(spacing: 16) {
            Image(systemName: "key.fill")
                .font(.system(size: 48))
                .foregroundStyle(.purple)

            Text("Connect Your AI Provider")
                .font(.title2.bold())

            Picker("Provider", selection: $selectedProvider) {
                ForEach(AIProviderType.allCases, id: \.self) { provider in
                    Text(provider.displayName).tag(provider)
                }
            }
            .pickerStyle(.segmented)

            SecureField("Enter your \(selectedProvider.displayName) API key", text: $apiKey)
                .textFieldStyle(.roundedBorder)

            Button("Validate Key") {
                Task { await validateKey() }
            }
            .disabled(apiKey.isEmpty)
            .buttonStyle(.borderedProminent)

            switch validationStatus {
            case .idle:
                EmptyView()
            case .validating:
                ProgressView("Validating...")
                    .controlSize(.small)
            case .success:
                Label("API key is valid!", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            case .failed(let msg):
                Label(msg, systemImage: "xmark.circle.fill")
                    .foregroundStyle(.red)
                    .font(.caption)
            }
        }
        .padding(.horizontal, 32)
    }

    private var readyStep: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 64))
                .foregroundStyle(.green)

            Text("You're All Set!")
                .font(.title.bold())

            Text("Semper Insight is ready to use. Click the menu bar icon to start a session before your next interview, call, or meeting. You can add background context in Settings to help the AI provide better responses.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                feature(icon: "menubar.rectangle", text: "Click the menu bar icon to start/stop")
                feature(icon: "rectangle.on.rectangle", text: "Overlay window shows live responses")
                feature(icon: "gearshape", text: "Customize in Settings anytime")
            }
        }
        .padding(.horizontal, 32)
    }

    // MARK: - Helpers

    private func feature(icon: String, text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .frame(width: 20)
                .foregroundStyle(.blue)
            Text(text)
                .font(.system(size: 13))
        }
    }

    private var canProceed: Bool {
        switch currentStep {
        case 1: permissionGranted
        case 2: validationStatus == .success
        default: true
        }
    }

    private func requestPermission() async {
        // Triggering SCShareableContent.current will prompt the system permission dialog
        permissionGranted = await AudioCaptureManager.checkPermission()
    }

    private func validateKey() async {
        validationStatus = .validating
        try? KeychainHelper.saveAPIKey(apiKey, for: selectedProvider)

        let provider: any AIProvider
        switch selectedProvider {
        case .minimax: provider = MiniMaxClient(apiKey: apiKey)
        case .openai: provider = OpenAIClient(apiKey: apiKey)
        case .anthropic: provider = AnthropicClient(apiKey: apiKey)
        case .gemini: provider = GeminiClient(apiKey: apiKey)
        }

        do {
            _ = try await provider.validateAPIKey()
            validationStatus = .success
            // Save the selected provider
            Configuration.shared.providerType = selectedProvider
        } catch {
            validationStatus = .failed(error.localizedDescription)
        }
    }

    private func completeOnboarding() {
        Configuration.shared.hasCompletedOnboarding = true
        onComplete()
    }
}

extension OnboardingView.OnboardingValidationStatus: Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.idle, .idle), (.validating, .validating), (.success, .success): true
        case (.failed(let a), .failed(let b)): a == b
        default: false
        }
    }
}
