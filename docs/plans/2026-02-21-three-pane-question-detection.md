# Three-Pane Overlay with Question Detection — Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Replace the 2-pane overlay with a 3-pane layout (Questions | AI Insights | My Answers) and add local question detection with AI confirmation to prevent topic confusion.

**Architecture:** A `QuestionDetector` scans finalized transcript chunks using local heuristics (no API calls). Detected questions trigger immediate AI analysis. The AI prompt includes the detected question text for focus. `ResponseParser` extracts a `QUESTION:` line from AI responses to refine the question. The overlay is rebuilt as a 3-pane `HStack` with two `DividerHandle`s.

**Tech Stack:** SwiftUI, `@Observable`, `@AppStorage`, actors, `AsyncThrowingStream`

---

## Files to Modify / Create

| File | Action |
|------|--------|
| `SemperInsight/AI/QuestionDetector.swift` | **Create** — heuristic question detection |
| `SemperInsight/Models/DetectedQuestion.swift` | **Create** — DetectedQuestion struct + QuestionStatus enum |
| `SemperInsightTests/QuestionDetectorTests.swift` | **Create** — tests for heuristic detection |
| `SemperInsightTests/ResponseParserTests.swift` | **Modify** — add test for QUESTION: parsing |
| `SemperInsight/App/AppState.swift` | **Modify** — new state, QuestionDetector integration, question-triggered AI |
| `SemperInsight/AI/AIResponseManager.swift` | **Modify** — accept question context on triggerNow() |
| `SemperInsight/AI/ConversationMemory.swift` | **Modify** — optional questionContext in buildMessages() |
| `SemperInsight/AI/ResponseParser.swift` | **Modify** — parse QUESTION: line |
| `SemperInsight/UI/OverlayContentView.swift` | **Modify** — 3-pane layout with QuestionsPanel and MyAnswersPanel |
| `SemperInsight/UI/OverlayWindow.swift` | **Modify** — increase default/min size |
| `SemperInsight/Utilities/Configuration.swift` | **Modify** — maxTokens default 512→2048 |

---

## Task 1: Create DetectedQuestion model

**Files:**
- Create: `SemperInsight/Models/DetectedQuestion.swift`

**Step 1: Create the Models directory and DetectedQuestion file**

```swift
// SemperInsight/Models/DetectedQuestion.swift
import Foundation

enum QuestionStatus: String, Codable {
    case detected       // Heuristic flagged it, AI hasn't confirmed yet
    case aiConfirmed    // AI confirmed and refined the question text
    case answering      // User is currently responding to this question
    case answered       // Next question detected, this one is done
}

struct DetectedQuestion: Identifiable {
    let id: UUID
    let rawText: String
    var refinedText: String?
    let detectedAt: Date
    var status: QuestionStatus

    /// Best available question text — refined if available, otherwise raw
    var displayText: String {
        refinedText ?? rawText
    }

    init(rawText: String) {
        self.id = UUID()
        self.rawText = rawText
        self.refinedText = nil
        self.detectedAt = Date()
        self.status = .detected
    }
}
```

**Step 2: Regenerate Xcode project and build**

Run: `cd /Users/stevenhagene/Projects/interview_iq && xcodegen generate && xcodebuild build -scheme SemperInsight -configuration Debug -destination 'platform=macOS' -quiet`
Expected: BUILD SUCCEEDED

**Step 3: Commit**

```bash
git add SemperInsight/Models/DetectedQuestion.swift
git commit -m "feat: add DetectedQuestion model and QuestionStatus enum"
```

---

## Task 2: Create QuestionDetector with tests (TDD)

**Files:**
- Create: `SemperInsight/AI/QuestionDetector.swift`
- Create: `SemperInsightTests/QuestionDetectorTests.swift`

**Step 1: Write failing tests first**

```swift
// SemperInsightTests/QuestionDetectorTests.swift
import XCTest
@testable import SemperInsight

final class QuestionDetectorTests: XCTestCase {

    func testDetectsExplicitQuestionMark() {
        let detector = QuestionDetector()
        let result = detector.analyze("Where would you use useMemo in React?")
        XCTAssertTrue(result.isQuestion)
        XCTAssertEqual(result.questionText, "Where would you use useMemo in React?")
    }

    func testDetectsInterrogativeOpener() {
        let detector = QuestionDetector()

        let cases = [
            "What is your experience with distributed systems",
            "How do you handle technical debt",
            "Why would you choose microservices over monolith",
            "Can you explain the SOLID principles",
            "Tell me about a time you led a team",
            "Describe your approach to testing",
            "Explain how garbage collection works",
            "Give me some examples of state management in React",
            "Walk me through your deployment process",
        ]

        for text in cases {
            let result = detector.analyze(text)
            XCTAssertTrue(result.isQuestion, "Should detect as question: '\(text)'")
        }
    }

    func testDoesNotFlagAnswerText() {
        let detector = QuestionDetector()

        let answers = [
            "So I would use useState for local component state",
            "In my experience with React, I found that",
            "The main advantage of TypeScript is type safety",
            "I implemented a CI/CD pipeline using GitHub Actions",
        ]

        for text in answers {
            let result = detector.analyze(text)
            XCTAssertFalse(result.isQuestion, "Should NOT detect as question: '\(text)'")
        }
    }

    func testDetectsRepeatBackAsQuestion() {
        // When user repeats "So you want to know about X?" — has ? so it IS detected
        let detector = QuestionDetector()
        let result = detector.analyze("So you want to know about state management in React?")
        XCTAssertTrue(result.isQuestion)
    }

    func testHandlesEmptyAndShortText() {
        let detector = QuestionDetector()

        XCTAssertFalse(detector.analyze("").isQuestion)
        XCTAssertFalse(detector.analyze("Hi").isQuestion)
        XCTAssertFalse(detector.analyze("Yes").isQuestion)
    }

    func testExtractsCleanQuestionText() {
        let detector = QuestionDetector()
        // Should trim and clean up the question text
        let result = detector.analyze("  What is React and why would you use it?  ")
        XCTAssertTrue(result.isQuestion)
        XCTAssertEqual(result.questionText, "What is React and why would you use it?")
    }

    func testDoesNotDetectCasualQuestionWords() {
        // "what" buried mid-sentence in an answer shouldn't trigger
        let detector = QuestionDetector()
        let result = detector.analyze("I know what the best approach is for this kind of problem")
        XCTAssertFalse(result.isQuestion)
    }
}
```

**Step 2: Run tests to verify they fail**

Run: `cd /Users/stevenhagene/Projects/interview_iq && xcodegen generate && xcodebuild test -scheme SemperInsight -configuration Debug -destination 'platform=macOS' -quiet 2>&1 | tail -20`
Expected: FAIL — `QuestionDetector` not found

**Step 3: Implement QuestionDetector**

```swift
// SemperInsight/AI/QuestionDetector.swift
import Foundation

struct QuestionAnalysis {
    let isQuestion: Bool
    let questionText: String?
    let confidence: Double  // 0.0–1.0
}

struct QuestionDetector {

    /// Minimum character length to consider for question detection.
    /// Short fragments like "Yes" or "OK" are never questions.
    private let minimumLength = 10

    /// Interrogative words/phrases that signal a question when they START a sentence.
    private let interrogativeOpeners: [String] = [
        "what ", "how ", "where ", "why ", "when ", "which ", "who ",
        "can you ", "could you ", "would you ", "do you ", "did you ",
        "have you ", "are you ", "is there ", "was there ",
        "tell me ", "describe ", "explain ", "give me ", "walk me through ",
        "talk about ", "share ", "elaborate ",
    ]

    func analyze(_ text: String) -> QuestionAnalysis {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        guard trimmed.count >= minimumLength else {
            return QuestionAnalysis(isQuestion: false, questionText: nil, confidence: 0)
        }

        // Check 1: Explicit question mark (highest confidence)
        if trimmed.hasSuffix("?") {
            return QuestionAnalysis(isQuestion: true, questionText: trimmed, confidence: 0.95)
        }

        // Check 2: Starts with interrogative word/phrase
        let lowered = trimmed.lowercased()
        for opener in interrogativeOpeners {
            if lowered.hasPrefix(opener) {
                return QuestionAnalysis(isQuestion: true, questionText: trimmed, confidence: 0.8)
            }
        }

        // Not detected as a question
        return QuestionAnalysis(isQuestion: false, questionText: nil, confidence: 0)
    }
}
```

**Step 4: Run tests to verify they pass**

Run: `cd /Users/stevenhagene/Projects/interview_iq && xcodegen generate && xcodebuild test -scheme SemperInsight -configuration Debug -destination 'platform=macOS' -quiet 2>&1 | tail -20`
Expected: ALL TESTS PASSED

**Step 5: Commit**

```bash
git add SemperInsight/AI/QuestionDetector.swift SemperInsightTests/QuestionDetectorTests.swift
git commit -m "feat: add QuestionDetector with heuristic question detection"
```

---

## Task 3: Update ResponseParser to extract QUESTION: line (TDD)

**Files:**
- Modify: `SemperInsight/AI/ResponseParser.swift`
- Modify: `SemperInsightTests/ResponseParserTests.swift`
- Modify: `SemperInsight/App/AppState.swift` (AIResponse struct)

**Step 1: Add `refinedQuestion` field to AIResponse**

In `SemperInsight/App/AppState.swift`, change lines 35-41:

```swift
struct AIResponse: Identifiable {
    let id = UUID()
    let topic: String
    let talkingPoints: [String]
    let timestamp: Date
    let rawText: String
    let refinedQuestion: String?   // NEW: extracted from QUESTION: line in AI response
}
```

**Step 2: Write failing test for QUESTION: parsing**

Add to `SemperInsightTests/ResponseParserTests.swift`:

```swift
func testParsesQuestionLine() {
    let input = """
    QUESTION: Where would you use useMemo in React?
    TOPIC: React useMemo hook usage
    1. Use useMemo to cache expensive calculations derived from props or state.
    2. Wrap computations that filter or sort large arrays.
    3. Avoid overusing — premature memoization hurts readability.
    """

    let result = ResponseParser.parse(input)

    XCTAssertEqual(result.refinedQuestion, "Where would you use useMemo in React?")
    XCTAssertEqual(result.topic, "React useMemo hook usage")
    XCTAssertEqual(result.talkingPoints.count, 3)
}

func testParsesResponseWithoutQuestionLine() {
    let input = """
    TOPIC: General discussion
    1. First point
    2. Second point
    """

    let result = ResponseParser.parse(input)

    XCTAssertNil(result.refinedQuestion)
    XCTAssertEqual(result.topic, "General discussion")
}
```

**Step 3: Run test to verify it fails**

Run: `cd /Users/stevenhagene/Projects/interview_iq && xcodegen generate && xcodebuild test -scheme SemperInsight -configuration Debug -destination 'platform=macOS' -quiet 2>&1 | tail -20`
Expected: FAIL — `refinedQuestion` does not exist

**Step 4: Update ResponseParser to extract QUESTION: line**

In `SemperInsight/AI/ResponseParser.swift`, add a `refinedQuestion` variable alongside `topic` (line 10):

```swift
var topic = ""
var refinedQuestion: String? = nil   // NEW
var talkingPoints: [String] = []
```

The existing code on lines 27-31 already parses `QUESTION:` but assigns it to `topic`. Change that block to store it as both `refinedQuestion` AND allow topic to come from a separate `TOPIC:` line:

Replace lines 27-31:
```swift
if uppercased.hasPrefix("QUESTION:") || uppercased.hasPrefix("QUESTION :") {
    topic = extractContent(from: line, prefix: "QUESTION")
    collectingPoints = true
    continue
}
```
With:
```swift
if uppercased.hasPrefix("QUESTION:") || uppercased.hasPrefix("QUESTION :") {
    refinedQuestion = extractContent(from: line, prefix: "QUESTION")
    // Only use as topic if no separate TOPIC: line exists
    if topic.isEmpty {
        topic = refinedQuestion!
    }
    collectingPoints = true
    continue
}
```

Update the return statements to include `refinedQuestion`. Replace line 76-81:
```swift
return AIResponse(
    topic: cleanMarkdown(topic),
    talkingPoints: limitedPoints.map { cleanMarkdown($0) },
    timestamp: Date(),
    rawText: rawText,
    refinedQuestion: refinedQuestion.map { cleanMarkdown($0) }
)
```

Also update `parseFallback` (lines 139-144) to include `refinedQuestion: nil`:
```swift
return AIResponse(
    topic: cleanMarkdown(topic),
    talkingPoints: points.isEmpty ? [cleanMarkdown(rawText)] : points.map { cleanMarkdown($0) },
    timestamp: Date(),
    rawText: rawText,
    refinedQuestion: nil
)
```

**Step 5: Run tests to verify they pass**

Run: `cd /Users/stevenhagene/Projects/interview_iq && xcodegen generate && xcodebuild test -scheme SemperInsight -configuration Debug -destination 'platform=macOS' -quiet 2>&1 | tail -20`
Expected: ALL TESTS PASSED

**Step 6: Commit**

```bash
git add SemperInsight/AI/ResponseParser.swift SemperInsight/App/AppState.swift SemperInsightTests/ResponseParserTests.swift
git commit -m "feat: parse QUESTION: line from AI responses into refinedQuestion field"
```

---

## Task 4: Update AIResponseManager to accept question context

**Files:**
- Modify: `SemperInsight/AI/AIResponseManager.swift`
- Modify: `SemperInsight/AI/ConversationMemory.swift`

**Step 1: Add questionContext parameter to triggerNow()**

In `SemperInsight/AI/AIResponseManager.swift`, replace lines 68-71:

```swift
/// Trigger an immediate AI analysis of the current transcript
func triggerNow() async {
    await processTranscript()
}
```

With:

```swift
/// Trigger an immediate AI analysis of the current transcript.
/// If a detected question is provided, it is prepended to the user message
/// so the AI knows exactly what to focus on.
private var pendingQuestionContext: String?

func triggerNow(questionContext: String? = nil) async {
    pendingQuestionContext = questionContext
    await processTranscript()
    pendingQuestionContext = nil
}
```

**Step 2: Inject question context into the user message**

In `processTranscript()`, after line 116 (`guard !newTranscript.isEmpty else { return }`), add:

```swift
// If a question was detected, prepend it so the AI focuses on it
let userMessage: String
if let questionContext = pendingQuestionContext {
    userMessage = "[DETECTED QUESTION: \(questionContext)]\n\nTranscript:\n\(newTranscript)"
} else {
    userMessage = newTranscript
}
```

Then change line 121 from:
```swift
let messages = await memory.buildMessages(currentTranscript: newTranscript)
```
To:
```swift
let messages = await memory.buildMessages(currentTranscript: userMessage)
```

And change line 149 from:
```swift
await memory.addTurn(userMessage: newTranscript, assistantResponse: fullText)
```
To:
```swift
await memory.addTurn(userMessage: userMessage, assistantResponse: fullText)
```

**Step 3: Build to verify**

Run: `cd /Users/stevenhagene/Projects/interview_iq && xcodegen generate && xcodebuild build -scheme SemperInsight -configuration Debug -destination 'platform=macOS' -quiet`
Expected: BUILD SUCCEEDED

**Step 4: Commit**

```bash
git add SemperInsight/AI/AIResponseManager.swift
git commit -m "feat: AIResponseManager accepts question context for focused AI analysis"
```

---

## Task 5: Wire QuestionDetector into AppState

**Files:**
- Modify: `SemperInsight/App/AppState.swift`

**Step 1: Add new state properties**

After line 69 (`var activeSessionType: SessionType = .interview`), add:

```swift
// Question detection state
var detectedQuestions: [DetectedQuestion] = []
var activeQuestionId: UUID?
var answerTranscripts: [UUID: String] = [:]  // questionId -> accumulated answer text

private let questionDetector = QuestionDetector()
```

**Step 2: Update handleTranscriptionResult to call QuestionDetector**

Replace the entire `handleTranscriptionResult` method (lines 241-250):

```swift
private func handleTranscriptionResult(_ result: TranscriptionResult) {
    if result.isFinal {
        let entry = TranscriptEntry(text: result.text, timestamp: result.timestamp, isFinal: true)
        transcriptEntries.append(entry)
        accumulatedTranscript += result.text + " "
        currentTranscript = ""

        // Run question detection on finalized text
        let analysis = questionDetector.analyze(result.text)
        if analysis.isQuestion, let questionText = analysis.questionText {
            handleDetectedQuestion(questionText)
        } else if let activeId = activeQuestionId {
            // Not a question — accumulate as answer text for the active question
            answerTranscripts[activeId, default: ""] += result.text + " "
        }
    } else {
        currentTranscript = result.text
    }
}
```

**Step 3: Add handleDetectedQuestion method**

After `handleTranscriptionResult`, add:

```swift
private func handleDetectedQuestion(_ questionText: String) {
    // Mark previous active question as answered
    if let previousId = activeQuestionId,
       let index = detectedQuestions.firstIndex(where: { $0.id == previousId }) {
        detectedQuestions[index].status = .answered
    }

    // Create and append the new question
    var question = DetectedQuestion(rawText: questionText)
    question.status = .answering
    detectedQuestions.append(question)
    activeQuestionId = question.id

    Log.ai.info("Question detected: \"\(questionText.prefix(80))...\"")

    // Trigger immediate AI analysis with question context
    Task {
        await aiResponseManager?.triggerNow(questionContext: questionText)
    }
}
```

**Step 4: Update handleStreamingComplete to refine question**

Replace the `handleStreamingComplete` method (lines 260-265):

```swift
private func handleStreamingComplete(_ response: AIResponse) {
    isStreaming = false
    streamingText = ""
    aiResponses.append(response)
    sessionState = .transcribing

    // If the AI returned a refined question, update the detected question
    if let refined = response.refinedQuestion, let activeId = activeQuestionId,
       let index = detectedQuestions.firstIndex(where: { $0.id == activeId }) {
        detectedQuestions[index].refinedText = refined
        detectedQuestions[index].status = .aiConfirmed
    }
}
```

**Step 5: Clear question state in startSession()**

After line 94 (`aiResponses = []`), add:

```swift
detectedQuestions = []
activeQuestionId = nil
answerTranscripts = [:]
```

**Step 6: Build to verify**

Run: `cd /Users/stevenhagene/Projects/interview_iq && xcodegen generate && xcodebuild build -scheme SemperInsight -configuration Debug -destination 'platform=macOS' -quiet`
Expected: BUILD SUCCEEDED

**Step 7: Run all tests**

Run: `cd /Users/stevenhagene/Projects/interview_iq && xcodebuild test -scheme SemperInsight -configuration Debug -destination 'platform=macOS' -quiet 2>&1 | tail -20`
Expected: ALL TESTS PASSED

**Step 8: Commit**

```bash
git add SemperInsight/App/AppState.swift
git commit -m "feat: wire QuestionDetector into AppState with question-triggered AI"
```

---

## Task 6: Update OverlayWindow size

**Files:**
- Modify: `SemperInsight/UI/OverlayWindow.swift`

**Step 1: Update default and minimum sizes**

In `OverlayPanel.init`, change line 35:
```swift
setContentSize(NSSize(width: 800, height: 600))
```
To:
```swift
setContentSize(NSSize(width: 1100, height: 600))
```

Change line 36:
```swift
minSize = NSSize(width: 600, height: 400)
```
To:
```swift
minSize = NSSize(width: 900, height: 400)
```

In `showOverlay(with:)`, change line 69:
```swift
contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
```
To:
```swift
contentRect: NSRect(x: 0, y: 0, width: 1100, height: 600),
```

**Step 2: Build to verify**

Run: `cd /Users/stevenhagene/Projects/interview_iq && xcodegen generate && xcodebuild build -scheme SemperInsight -configuration Debug -destination 'platform=macOS' -quiet`
Expected: BUILD SUCCEEDED

**Step 3: Commit**

```bash
git add SemperInsight/UI/OverlayWindow.swift
git commit -m "feat: increase overlay window to 1100x600 for 3-pane layout"
```

---

## Task 7: Build the 3-pane overlay UI

**Files:**
- Modify: `SemperInsight/UI/OverlayContentView.swift`

This is the largest task. We replace the 2-pane `HStack` with a 3-pane layout.

**Step 1: Replace the single dividerFraction with two fractions**

Change line 6:
```swift
@AppStorage("splitDividerPosition") private var dividerFraction: Double = 0.35
```
To:
```swift
@AppStorage("leftDividerPosition") private var leftDividerFraction: Double = 0.25
@AppStorage("rightDividerPosition") private var rightDividerFraction: Double = 0.65
```

`leftDividerFraction` = position of the left divider (Questions | AI boundary).
`rightDividerFraction` = position of the right divider (AI | My Answers boundary).
So Questions = 0–25%, AI = 25–65% (40%), My Answers = 65–100% (35%).

**Step 2: Replace the body's HStack with 3-pane layout**

Replace lines 14-27 (the `GeometryReader` + `HStack` block):

```swift
GeometryReader { geometry in
    let totalWidth = geometry.size.width
    let minPanelWidth: CGFloat = 150

    // Calculate panel widths from fractions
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
```

**Step 3: Update DividerHandle to accept configurable min/max**

Replace the entire `DividerHandle` struct (lines 92-140):

```swift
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
```

**Step 4: Replace TranscriptPanel with QuestionsPanel**

Replace the entire `TranscriptPanel` struct (lines 144-204) with:

```swift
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
        case .answering: Color(red: 0.102, green: 0.451, blue: 0.910) // blue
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
```

**Step 5: Add MyAnswersPanel after AIInsightsPanel**

After the `AIInsightsPanel` struct (after line 279), add:

```swift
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
                        if appState.answerTranscripts.isEmpty && appState.currentTranscript.isEmpty {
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
                .onChange(of: appState.answerTranscripts) {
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
```

**Step 6: Build to verify**

Run: `cd /Users/stevenhagene/Projects/interview_iq && xcodegen generate && xcodebuild build -scheme SemperInsight -configuration Debug -destination 'platform=macOS' -quiet`
Expected: BUILD SUCCEEDED

**Step 7: Run all tests**

Run: `cd /Users/stevenhagene/Projects/interview_iq && xcodebuild test -scheme SemperInsight -configuration Debug -destination 'platform=macOS' -quiet 2>&1 | tail -20`
Expected: ALL TESTS PASSED

**Step 8: Commit**

```bash
git add SemperInsight/UI/OverlayContentView.swift
git commit -m "feat: replace 2-pane with 3-pane overlay (Questions | AI | My Answers)"
```

---

## Task 8: Update maxTokens default and add question-aware prompt instructions

**Files:**
- Modify: `SemperInsight/Utilities/Configuration.swift`
- Modify: `SemperInsight/App/AppState.swift` (prompt preamble)

**Step 1: Change maxTokens default from 512 to 2048**

In `SemperInsight/Utilities/Configuration.swift`, change line 114:
```swift
@ObservationIgnored @AppStorage("maxTokens") var maxTokens: Int = 512
```
To:
```swift
@ObservationIgnored @AppStorage("maxTokens") var maxTokens: Int = 2048
```

**Step 2: Update the prompt preamble in AppState.startSession()**

In `SemperInsight/App/AppState.swift`, replace the existing preamble (line 148):
```swift
systemPrompt += "\n\nIMPORTANT INSTRUCTIONS:\n1. The transcript is from real-time speech recognition and may contain errors such as missing spaces between words (e.g. \"reactand\" instead of \"react and\"), homophones, or garbled text. Interpret the speaker's intent rather than taking the text literally.\n2. Focus ONLY on the LATEST topic or question in the current transcript. Do NOT revisit or summarize previous topics from conversation history — those have already been addressed. Each response should cover only what is new."
```
With:
```swift
systemPrompt += """

IMPORTANT INSTRUCTIONS:
1. The transcript is from real-time speech recognition and may contain errors such as missing spaces between words (e.g. "reactand" instead of "react and"), homophones, or garbled text. Interpret the speaker's intent rather than taking the text literally.
2. Focus ONLY on the LATEST topic or question in the current transcript. Do NOT revisit or summarize previous topics from conversation history — those have already been addressed. Each response should cover only what is new.
3. If a [DETECTED QUESTION: ...] marker is present, focus your response EXCLUSIVELY on that question. This is the highest-priority signal.
4. Start your response with a QUESTION: line containing a clean, concise version of the detected question. Then provide TOPIC: and numbered talking points as usual.
5. If the speaker repeats or rephrases a previous question (e.g. "So you want to know about X?"), treat it as confirmation of the original question, NOT as a new question. Do not create a separate response for repeat-backs.
6. If the speaker begins answering the question in the transcript, tailor your coaching to reinforce their good points and fill gaps they're missing.
"""
```

**Step 3: Build and run all tests**

Run: `cd /Users/stevenhagene/Projects/interview_iq && xcodegen generate && xcodebuild test -scheme SemperInsight -configuration Debug -destination 'platform=macOS' -quiet 2>&1 | tail -20`
Expected: BUILD SUCCEEDED, ALL TESTS PASSED

**Step 4: Commit**

```bash
git add SemperInsight/Utilities/Configuration.swift SemperInsight/App/AppState.swift
git commit -m "feat: increase maxTokens to 2048, add question-aware prompt instructions"
```

---

## Verification Checklist

After all tasks are complete:

1. `xcodegen generate && xcodebuild test` — zero errors, all tests pass
2. **Question detection**: Launch app → start session → speak "What is React and why would you use it?" → verify question appears in Questions pane
3. **AI focus**: Verify AI response starts with `QUESTION:` line and focuses on the detected question
4. **My Answers pane**: Speak an answer after the question → verify text appears in the right pane
5. **No topic bleed**: Ask a second question → verify AI focuses on the new question, not the previous one
6. **Timer fallback**: Stop asking questions → verify AI still fires on timer for general discussion
7. **Repeat-back**: Say "So you want to know about React?" → verify AI treats it as confirmation, not a new question
8. **Resize dividers**: Drag both dividers → verify all three panes resize correctly with 150px minimum
9. **Fallback mode**: Start session and speak without any questions → verify My Answers pane shows raw transcript (fallback behavior)
10. **Response not truncated**: Verify AI responses are complete (no mid-sentence cuts) with 2048 token limit
