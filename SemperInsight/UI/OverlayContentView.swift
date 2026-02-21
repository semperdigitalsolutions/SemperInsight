import SwiftUI

struct OverlayContentView: View {
    let appState: AppState

    @State private var isAutoScrollEnabled = true
    @State private var scrollProxy: ScrollViewProxy?

    var body: some View {
        VStack(spacing: 0) {
            // Header
            headerBar

            // Content
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        // Transcript entries
                        ForEach(appState.transcriptEntries) { entry in
                            TranscriptBubble(entry: entry)
                        }

                        // Partial transcript
                        if !appState.currentTranscript.isEmpty {
                            TranscriptBubble(
                                entry: TranscriptEntry(
                                    text: appState.currentTranscript,
                                    timestamp: Date(),
                                    isFinal: false
                                )
                            )
                            .opacity(0.6)
                        }

                        // AI responses
                        ForEach(appState.aiResponses) { response in
                            AIResponseCard(response: response)
                                .id(response.id)
                        }

                        // Streaming response (shown while AI is generating)
                        if appState.isStreaming {
                            StreamingResponseCard(text: appState.streamingText)
                                .id("streaming")
                        }

                        // Anchor for auto-scroll
                        Color.clear
                            .frame(height: 1)
                            .id("bottom")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .onAppear { scrollProxy = proxy }
                .onChange(of: appState.aiResponses.count) {
                    if isAutoScrollEnabled {
                        withAnimation(.easeOut(duration: 0.3)) {
                            proxy.scrollTo("bottom", anchor: .bottom)
                        }
                    }
                }
                .onChange(of: appState.transcriptEntries.count) {
                    if isAutoScrollEnabled {
                        withAnimation(.easeOut(duration: 0.3)) {
                            proxy.scrollTo("bottom", anchor: .bottom)
                        }
                    }
                }
                .onChange(of: appState.streamingText) {
                    if isAutoScrollEnabled && appState.isStreaming {
                        withAnimation(.easeOut(duration: 0.15)) {
                            proxy.scrollTo("bottom", anchor: .bottom)
                        }
                    }
                }
            }

            // Status bar
            statusBar
        }
        .background(Color(red: 0.102, green: 0.102, blue: 0.180)) // #1A1A2E
    }

    // MARK: - Components

    private var headerBar: some View {
        HStack {
            Image(systemName: appState.sessionState.iconName)
                .foregroundStyle(appState.sessionState.isActive ? .green : .gray)
                .symbolEffect(.pulse, isActive: appState.sessionState.isActive)

            Text(appState.sessionState.isActive
                ? appState.activeSessionType.sessionLabel
                : "Semper Insight")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))

            Spacer()

            if appState.sessionState.isActive {
                Text(sessionDuration)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.05))
    }

    private var statusBar: some View {
        HStack {
            // Audio level meter
            if appState.sessionState.isActive {
                AudioLevelIndicator(level: appState.audioLevel)
                    .frame(width: 60, height: 4)
            }

            Text(appState.sessionState.statusText)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.5))

            Spacer()

            if let error = appState.errorMessage {
                Text(error)
                    .font(.system(size: 10))
                    .foregroundStyle(.red.opacity(0.8))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.03))
    }

    private var sessionDuration: String {
        guard let start = appState.sessionStartTime else { return "00:00" }
        let elapsed = Date().timeIntervalSince(start)
        let minutes = Int(elapsed) / 60
        let seconds = Int(elapsed) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

// MARK: - Transcript Bubble

struct TranscriptBubble: View {
    let entry: TranscriptEntry

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            // Left border indicator
            RoundedRectangle(cornerRadius: 1)
                .fill(Color(red: 0.2, green: 0.2, blue: 0.333)) // #333355
                .frame(width: 3)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.text)
                    .font(.system(size: 13))
                    .foregroundStyle(Color(white: 0.533)) // #888888
                    .textSelection(.enabled)

                Text(entry.timestamp, style: .time)
                    .font(.system(size: 9))
                    .foregroundStyle(Color(white: 0.3))
            }
        }
    }
}

// MARK: - AI Response Card

struct AIResponseCard: View {
    let response: AIResponse
    @State private var isCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header with ANSWER badge
            HStack {
                Text("ANSWER")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color(red: 0.102, green: 0.451, blue: 0.910)) // #1A73E8
                    .clipShape(RoundedRectangle(cornerRadius: 4))

                Spacer()

                // Copy button
                Button {
                    copyToClipboard()
                } label: {
                    Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .buttonStyle(.plain)

                Text(response.timestamp, style: .time)
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.3))
            }

            // Topic
            Text(response.topic)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))

            // Talking points
            ForEach(Array(response.talkingPoints.enumerated()), id: \.offset) { index, point in
                HStack(alignment: .top, spacing: 6) {
                    Text("\(index + 1).")
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color(red: 0.102, green: 0.451, blue: 0.910))
                        .frame(width: 20, alignment: .trailing)

                    Text(point)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.85))
                        .textSelection(.enabled)
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.white.opacity(0.05))
        )
        .overlay(
            HStack {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color(red: 0.102, green: 0.451, blue: 0.910)) // #1A73E8
                    .frame(width: 3)
                Spacer()
            }
        )
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    private func copyToClipboard() {
        let text = """
        Topic: \(response.topic)

        \(response.talkingPoints.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        isCopied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            isCopied = false
        }
    }
}

// MARK: - Streaming Response Card

struct StreamingResponseCard: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header with ANALYZING badge
            HStack {
                Text("ANALYZING")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.purple)
                    .clipShape(RoundedRectangle(cornerRadius: 4))

                ProgressView()
                    .controlSize(.mini)
                    .tint(.white)

                Spacer()
            }

            // Streaming text — show raw text as it arrives
            if text.isEmpty {
                HStack(spacing: 4) {
                    Text("Thinking")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.5))
                    ProgressView()
                        .controlSize(.mini)
                        .tint(.white.opacity(0.5))
                }
            } else {
                Text(text)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.75))
                    .textSelection(.enabled)
                    .lineLimit(nil)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.white.opacity(0.05))
        )
        .overlay(
            HStack {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.purple)
                    .frame(width: 3)
                Spacer()
            }
        )
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }
}

// MARK: - Audio Level Indicator

struct AudioLevelIndicator: View {
    let level: Float

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.white.opacity(0.1))

                RoundedRectangle(cornerRadius: 2)
                    .fill(level > 0.7 ? Color.red : level > 0.3 ? Color.yellow : Color.green)
                    .frame(width: geometry.size.width * CGFloat(level))
                    .animation(.linear(duration: 0.1), value: level)
            }
        }
    }
}
