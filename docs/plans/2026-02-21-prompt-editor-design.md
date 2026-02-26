# Inline Prompt Editor Design

**Date:** 2026-02-21
**Status:** Approved

## Summary

Add an inline prompt editor to the AI Settings tab so users can view, edit, create, duplicate, and delete prompt templates directly in the app — no manual JSON editing required.

## Layout

The AI tab's "Response Behavior" section gets two additions:

### Enhanced Prompt Picker Row

```
Prompt template:  [Expert Interview Coach ▼]  [+ New]
```

- Existing picker unchanged
- `+ New` button creates a blank custom prompt and selects it

### Disclosure Group: "Edit Prompt"

Below the picker, a disclosure group expands to show:

- **Name** — editable TextField
- **Description** — editable TextField
- **System Prompt** — multi-line TextEditor (~200px)
- **Action buttons:**
  - **Save Changes** — persists edits
  - **Duplicate** — creates copy with "(Copy)" suffix, selects it
  - **Delete** — custom prompts only, confirms first, switches to "auto"
  - **Reset to Default** — built-in prompts only, restores original text

## Data Flow

- Built-in prompt edits save to `~/Documents/SemperInsight/Prompts/{id}.json` (override file)
- Custom prompts with matching built-in IDs replace the built-in on load
- Editor binds to `@State` copy; changes only persist on explicit "Save"
- `PromptLibrary.loadPrompts()` updated to merge custom overrides over built-ins

## Files Changed

| File | Change |
|------|--------|
| `SemperInsight/UI/SettingsView.swift` | Add `+ New` button, disclosure group with editor fields and action buttons |
| `SemperInsight/AI/PromptLibrary.swift` | Update `loadPrompts()` for built-in override merging; add `resetBuiltInPrompt(id:)` |

## Key Decisions

- All prompts editable including built-ins (with Reset to Default safety net)
- Editor lives inline in AI tab via DisclosureGroup (compact when collapsed)
- Save is explicit (not auto-save on every keystroke)
- Duplicate-then-edit is available but not required
