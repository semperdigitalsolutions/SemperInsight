# Three-Pane Overlay with Question Detection

**Date:** 2026-02-21
**Status:** Approved

## Problem

The current 2-pane overlay (Transcript | AI Insights) has two issues:

1. **Topic bleed** — The AI sometimes confuses a new question with a previous one (e.g., "Where would you use useMemo?" gets interpreted as the prior state management question).
2. **No structure** — The raw transcript mixes interviewer questions with user answers in one undifferentiated stream. The user can't see at a glance what was asked vs what they said.

## Solution

Replace the 2-pane overlay with a 3-pane layout and add local question detection with AI confirmation.

### Layout

```
+-------------------+----------------------+-------------------+
|  QUESTIONS (25%)  |  AI INSIGHTS (40%)   |  MY ANSWERS (35%) |
|                   |                      |                   |
|  Q1: State mgmt   |  TOPIC: useMemo      |  [your spoken     |
|    in React       |                      |   response after  |
|    ✓ answered     |  1. caches expensive |   Q2 detected]    |
|                   |     calculations     |                   |
|  Q2: Where use    |  2. derived from     |  "useMemo is      |
|    useMemo?       |     props/state      |   great for       |
|    ● active       |  3. don't overuse    |   heavy calcs..." |
+-------------------+----------------------+-------------------+
```

- **Questions pane (left):** Detected questions with status badges (● active, ✓ answered)
- **AI Insights pane (center):** Coaching responses, same as today but tagged to specific questions
- **My Answers pane (right):** Transcript text spoken after a question is detected

Default splits: 25% / 40% / 35%. Two draggable dividers. Minimum 150px per pane.
Window default: 1100×600 (min 900×400), up from 800×600.

### Question Detection: QuestionDetector

A lightweight local heuristic that scans finalized transcript chunks. Zero API calls.

**Heuristics (ordered by confidence):**
1. Explicit `?` in the text
2. Interrogative openers: what, how, where, why, when, which, who, can you, could you, tell me, describe, explain, give me, walk me through
3. Topic shift after a period classified as "answer"

Produces a `DetectedQuestion`:
```swift
struct DetectedQuestion: Identifiable {
    let id: UUID
    let rawText: String
    var refinedText: String?     // set by AI confirmation
    let detectedAt: Date
    var status: QuestionStatus   // .detected | .aiConfirmed | .answering | .answered
}
```

Called from `AppState.handleTranscriptionResult()` on each finalized chunk. When detected:
- Appends to `detectedQuestions` array on AppState
- Sets `activeQuestionId` to the new question
- Previous question status changes to `.answered`
- Calls `AIResponseManager.triggerNow()` for immediate analysis

### Repeat-Back Recognition

When the user repeats a question back ("So you want to know about state management in React?"), the heuristic may flag it as a new question. The AI handles deduplication — the prompt says: "If the speaker is repeating or rephrasing a previous question, update that question rather than creating a new one."

### AI Prompt Changes

The system prompt gets question-aware instructions:
1. "A question has been detected: `{question text}`. Focus EXCLUSIVELY on this question."
2. "If the speaker repeats/rephrases a previous question, treat it as confirmation, not a new question."
3. "Use the speaker's partial answer to tailor coaching — reinforce good points, fill gaps."

Response format adds a `QUESTION:` line:
```
QUESTION: Where would you use useMemo in React?
TOPIC: React useMemo hook usage
1. [talking point]
2. [talking point]
3. [talking point]
```

`ResponseParser` updated to extract `QUESTION:` line → feeds back to `DetectedQuestion.refinedText`.

### AI Triggering

- **Question detected** → `triggerNow()` fires immediately with the detected question context
- **Timer fallback** → existing 15s interval still runs for non-question discussion
- Both paths use the same `processTranscript()` with an optional question context parameter

### My Answers Pane

When `activeQuestionId` is set, all subsequent finalized transcript chunks are accumulated into `answerTranscript[activeQuestionId]`. When the next question is detected, the previous question transitions to `.answered`.

The pane displays `TranscriptBubble`-style entries grouped by question, with the active question's answer text updating in real time.

### Data Flow

```
Audio → Transcription → handleTranscriptionResult()
                              |
                    ┌─────────┴──────────┐
                    │                    │
              QuestionDetector      accumulatedTranscript (unchanged)
              (local heuristic)          │
                    │              AIResponseManager
              detectedQuestions[]    (timer every 15s)
                    │                    │
              Question detected? ────────┘
               YES → triggerNow() + question context
               NO  → timer fires normally
                    │
                    v
              AI response includes QUESTION: line
                    │
              ┌─────┴──────────┐
              │                │
        DetectedQuestion    AIResponse
        .refinedText        (existing)
        .status update
              │                │
              v                v
        Questions Pane   AI Insights Pane

        Transcript after question → My Answers Pane
```

### maxTokens Increase

Default `maxTokens` changes from 512 to 2048 to prevent response truncation on detailed coaching.

## Files

### New
| File | Purpose |
|------|---------|
| `InterviewIQ/AI/QuestionDetector.swift` | Heuristic question detection |
| `InterviewIQ/Models/DetectedQuestion.swift` | DetectedQuestion struct + QuestionStatus enum |

### Modified
| File | Change |
|------|--------|
| `AppState.swift` | `detectedQuestions`, `activeQuestionId`, `answerTranscript`. QuestionDetector integration. Question-triggered AI. |
| `AIResponseManager.swift` | Accept optional question context on `triggerNow()`. |
| `ConversationMemory.swift` | Optional `questionContext` parameter in `buildMessages()`. |
| `ResponseParser.swift` | Parse `QUESTION:` line. |
| `AIResponse.swift` or equivalent | Add `refinedQuestion: String?` field. |
| `OverlayContentView.swift` | 3-pane layout: QuestionsPanel, AIInsightsPanel, MyAnswersPanel. Two DividerHandles. |
| `OverlayWindow.swift` | Default 1100×600, min 900×400. |
| `Configuration.swift` | `maxTokens` default 512 → 2048. |
| `PromptLibrary.swift` | Question-aware prompt instructions in built-in prompts. |

### Untouched
- Audio pipeline (AudioCaptureManager, AudioBufferManager)
- Transcription engine (AppleSpeechEngine)
- AI provider clients (MiniMaxClient, AnthropicClient, etc.)
- SSEParser

## Risk

Low-medium. QuestionDetector is additive — if detection fails, the timer fallback still fires and the app works like today. The 3-pane UI follows the same pattern as the existing 2-pane (DividerHandle + ScrollView + cards). No audio or transcription changes.
