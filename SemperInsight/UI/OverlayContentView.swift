import SwiftUI

struct OverlayContentView: View {
    let appState: AppState

    @AppStorage("leftDividerPosition") private var leftDividerFraction: Double = 0.25
    @AppStorage("rightDividerPosition") private var rightDividerFraction: Double = 0.65

    var body: some View {
        VStack(spacing: 0) {
            // Header
            headerBar

            // 3-pane content: Questions | AI Insights | My Answers
            GeometryReader { geometry in
                let totalWidth = geometry.size.width
                let minPanelWidth: CGFloat = 150

                let leftWidth = max(minPanelWidth, totalWidth * leftDividerFraction)
                let rightWidth = max(minPanelWidth, totalWidth * (1.0 - rightDividerFraction))
                let centerWidth = max(minPanelWidth, totalWidth - leftWidth - rightWidth - 12) // 12 = two 6px dividers

                HStack(spacing: 0) {
                    // Left panel — Questions
                    QuestionsPanel(appState: appState)
                        .frame(width: leftWidth)

                    // Left divider
                    DividerHandle(
                        fraction: $leftDividerFraction,
                        totalWidth: totalWidth,
                        minFraction: minPanelWidth / totalWidth,
                        maxFraction: rightDividerFraction - minPanelWidth / totalWidth
                    )

                    // Center panel — AI Insights
                    AIInsightsPanel(appState: appState)
                        .frame(width: centerWidth)

                    // Right divider
                    DividerHandle(
                        fraction: $rightDividerFraction,
                        totalWidth: totalWidth,
                        minFraction: leftDividerFraction + minPanelWidth / totalWidth,
                        maxFraction: 1.0 - minPanelWidth / totalWidth
                    )

                    // Right panel — My Answers
                    MyAnswersPanel(appState: appState)
                        .frame(maxWidth: .infinity)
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

// MARK: - Divider Handle

struct DividerHandle: View {
    @Binding var fraction: Double
    let totalWidth: CGFloat
    var minFraction: Double = 0.1
    var maxFraction: Double = 0.9

    @State private var isDragging = false
    @State private var startFraction: Double = 0

    var body: some View {
        Rectangle()
            .fill(isDragging ? Color.white.opacity(0.2) : Color.white.opacity(0.08))
            .frame(width: 6)
            .contentShape(Rectangle())
            .onHover { hovering in
                if hovering {
                    NSCursor.resizeLeftRight.push()
                } else {
                    NSCursor.pop()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        if !isDragging {
                            isDragging = true
                            startFraction = fraction
                        }
                        let delta = Double(value.translation.width) / Double(totalWidth)
                        let newFraction = startFraction + delta
                        fraction = min(max(newFraction, minFraction), maxFraction)
                    }
                    .onEnded { _ in
                        isDragging = false
                    }
            )
            .overlay(
                VStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { _ in
                        Circle()
                            .fill(Color.white.opacity(0.2))
                            .frame(width: 3, height: 3)
                    }
                }
            )
    }
}

// MARK: - Questions Panel (Left)

struct QuestionsPanel: View {
    let appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            // Section header
            HStack {
                Image(systemName: "questionmark.bubble")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.4))
                Text("QUESTIONS")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.4))
                    .tracking(1)
                Spacer()
                if !appState.detectedQuestions.isEmpty {
                    Text("\(appState.detectedQuestions.count)")
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.3))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.03))

            // Questions list
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if appState.detectedQuestions.isEmpty {
                            Text("Questions will appear here as they're detected...")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.3))
                                .padding(.top, 20)
                                .frame(maxWidth: .infinity)
                        }

                        ForEach(appState.detectedQuestions) { question in
                            QuestionCard(
                                question: question,
                                isActive: question.id == appState.activeQuestionId
                            )
                            .id(question.id)
                        }

                        Color.clear
                            .frame(height: 1)
                            .id("questions-bottom")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .onChange(of: appState.detectedQuestions.count) {
                    withAnimation(.easeOut(duration: 0.3)) {
                        proxy.scrollTo("questions-bottom", anchor: .bottom)
                    }
                }
            }
        }
    }
}

// MARK: - Question Card

struct QuestionCard: View {
    let question: DetectedQuestion
    let isActive: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            // Status indicator
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)
                .padding(.top, 4)

            VStack(alignment: .leading, spacing: 4) {
                Text(question.displayText)
                    .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? .white.opacity(0.95) : .white.opacity(0.7))
                    .lineLimit(3)
                    .textSelection(.enabled)

                HStack(spacing: 6) {
                    Text(question.detectedAt, style: .time)
                        .font(.system(size: 9))
                        .foregroundStyle(.white.opacity(0.3))

                    Text(statusLabel)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(statusColor)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isActive ? Color.white.opacity(0.08) : Color.clear)
        )
        .overlay(
            HStack {
                RoundedRectangle(cornerRadius: 2)
                    .fill(isActive ? Color(red: 0.102, green: 0.451, blue: 0.910) : Color.clear)
                    .frame(width: 3)
                Spacer()
            }
        )
    }

    private var statusColor: Color {
        switch question.status {
        case .detected: .yellow
        case .aiConfirmed: .green
        case .answering: Color(red: 0.102, green: 0.451, blue: 0.910)
        case .answered: .white.opacity(0.3)
        }
    }

    private var statusLabel: String {
        switch question.status {
        case .detected: "detecting..."
        case .aiConfirmed: "confirmed"
        case .answering: "answering"
        case .answered: "answered"
        }
    }
}

// MARK: - AI Insights Panel (Center)

struct AIInsightsPanel: View {
    let appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            // Section header
            HStack {
                Image(systemName: "brain.head.profile")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.4))
                Text("AI INSIGHTS")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.4))
                    .tracking(1)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.03))

            // AI content
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        // AI responses (chronological, latest on bottom)
                        ForEach(appState.aiResponses) { response in
                            AIResponseCard(response: response)
                                .id(response.id)
                        }

                        // Error card (shown inline)
                        if let error = appState.errorMessage {
                            ErrorCard(message: error)
                                .id("error")
                        }

                        // Streaming response (shown while AI is generating)
                        if appState.isStreaming {
                            StreamingResponseCard(text: appState.streamingText)
                                .id("streaming")
                        }

                        Color.clear
                            .frame(height: 1)
                            .id("insights-bottom")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .onChange(of: appState.aiResponses.count) {
                    withAnimation(.easeOut(duration: 0.3)) {
                        proxy.scrollTo("insights-bottom", anchor: .bottom)
                    }
                }
                .onChange(of: appState.streamingText) {
                    if appState.isStreaming {
                        withAnimation(.easeOut(duration: 0.15)) {
                            proxy.scrollTo("insights-bottom", anchor: .bottom)
                        }
                    }
                }
                .onChange(of: appState.errorMessage) {
                    if appState.errorMessage != nil {
                        withAnimation(.easeOut(duration: 0.3)) {
                            proxy.scrollTo("insights-bottom", anchor: .bottom)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - My Answers Panel (Right)

struct MyAnswersPanel: View {
    let appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            // Section header
            HStack {
                Image(systemName: "person.wave.2")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.4))
                Text("MY ANSWERS")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.4))
                    .tracking(1)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.03))

            // Answers content
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if appState.answerTranscripts.isEmpty && appState.currentTranscript.isEmpty && appState.transcriptEntries.isEmpty {
                            Text("Your spoken responses will appear here...")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.3))
                                .padding(.top, 20)
                                .frame(maxWidth: .infinity)
                        }

                        // Show answer text for each question (in order)
                        ForEach(appState.detectedQuestions) { question in
                            if let answerText = appState.answerTranscripts[question.id],
                               !answerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                AnswerBubble(
                                    questionText: question.displayText,
                                    answerText: answerText,
                                    isActive: question.id == appState.activeQuestionId
                                )
                                .id("answer-\(question.id)")
                            }
                        }

                        // In-progress transcript (partial, not yet finalized)
                        if !appState.currentTranscript.isEmpty, appState.activeQuestionId != nil {
                            AnswerBubble(
                                questionText: nil,
                                answerText: appState.currentTranscript,
                                isActive: true
                            )
                            .opacity(0.5)
                        }

                        // Fallback: show raw transcript if no questions detected yet
                        if appState.detectedQuestions.isEmpty {
                            ForEach(appState.transcriptEntries) { entry in
                                TranscriptBubble(entry: entry)
                            }
                            if !appState.currentTranscript.isEmpty {
                                TranscriptBubble(
                                    entry: TranscriptEntry(
                                        text: appState.currentTranscript,
                                        timestamp: Date(),
                                        isFinal: false
                                    )
                                )
                                .opacity(0.5)
                            }
                        }

                        Color.clear
                            .frame(height: 1)
                            .id("answers-bottom")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .onChange(of: appState.answerTranscripts.count) {
                    withAnimation(.easeOut(duration: 0.3)) {
                        proxy.scrollTo("answers-bottom", anchor: .bottom)
                    }
                }
                .onChange(of: appState.currentTranscript) {
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo("answers-bottom", anchor: .bottom)
                    }
                }
            }
        }
    }
}

// MARK: - Answer Bubble

struct AnswerBubble: View {
    let questionText: String?
    let answerText: String
    let isActive: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Optional question reference
            if let q = questionText {
                Text("Re: \(q)")
                    .font(.system(size: 10))
                    .foregroundStyle(Color(red: 0.4, green: 0.5, blue: 0.7))
                    .lineLimit(1)
            }

            Text(answerText.trimmingCharacters(in: .whitespacesAndNewlines))
                .font(.system(size: 12))
                .foregroundStyle(isActive ? .white.opacity(0.8) : .white.opacity(0.6))
                .textSelection(.enabled)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.white.opacity(0.04))
        )
        .overlay(
            HStack {
                RoundedRectangle(cornerRadius: 2)
                    .fill(isActive ? Color.green.opacity(0.6) : Color.green.opacity(0.2))
                    .frame(width: 3)
                Spacer()
            }
        )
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
                // Speaker label + timestamp
                HStack(spacing: 6) {
                    Text("Speaker")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color(red: 0.4, green: 0.5, blue: 0.7))

                    Text(entry.timestamp, style: .time)
                        .font(.system(size: 9))
                        .foregroundStyle(Color(white: 0.3))
                }

                Text(entry.text)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(white: 0.533)) // #888888
                    .textSelection(.enabled)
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

// MARK: - Error Card

struct ErrorCard: View {
    let message: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.orange)

            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(3)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.orange.opacity(0.08))
        )
        .overlay(
            HStack {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.orange.opacity(0.6))
                    .frame(width: 3)
                Spacer()
            }
        )
        .transition(.opacity.combined(with: .move(edge: .bottom)))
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
