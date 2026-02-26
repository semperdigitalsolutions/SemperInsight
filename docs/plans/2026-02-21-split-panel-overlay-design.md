# Split-Panel Overlay Design

## Summary
Redesign the overlay window from a single-column layout (480×600) to a resizable split-panel layout (800×600) with transcript on the left and AI insights on the right.

## Window
- Default: 800×600, min: 600×400
- Floating NSPanel, same dark theme (#1A1A2E)

## Layout
Resizable drag-split with vertical divider:
- Default: 35% left / 65% right
- Min panel width: 200px either side
- Divider position saved to @AppStorage

## Left Panel — Transcript
- Timestamped chunks with speaker labels
- Partial/in-progress text dimmed at bottom
- Auto-scroll to newest
- "TRANSCRIPT" section header

## Right Panel — AI Insights
- Chronological (latest on bottom), auto-scroll
- AI response cards (ANSWER badge, topic, numbered points)
- Streaming card (ANALYZING badge + spinner)
- Errors appear inline as styled cards (⚠ badge)
- "AI INSIGHTS" section header

## Speaker Labels
- All text shows as "Speaker" for now
- TranscriptEntry gains speakerId field for future diarization

## Files Modified
- OverlayWindow.swift — window size update
- OverlayContentView.swift — full rewrite to split-panel
- AppState.swift — error state for inline error cards
