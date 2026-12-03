---
status: superseded
---

# 0006: Claude Desktop functions

> **Not pursued (2026-12-03).** Claude Desktop has no callback for Quick Entry or its dictation: its `claude://` links only cover the main window (`hotkey`, `claude.ai/new`), Cowork and Code, and `sable-otter` needs a per-launch secret. The user prefers to keep Claude's own shortcuts, recorded as Shortcut behaviors. "Dictation in floating panels" below shipped with spec 0005 (the focused app is used, not the frontmost one).

## Summary

When the Claude desktop app is installed, the function list (spec 0005) gains a **Claude** category: open Quick Entry, open it with dictation already running, and similar actions that drive Claude directly instead of making the user record its shortcuts. Combined with app profiles (spec 0004), a control can do something Claude-related only in a given app, for example in a meeting app.

## Motivation

Claude is a natural target for a macro pad: one key to ask something, by voice, from anywhere. Today it takes a recorded shortcut (⌥C) and a second step to start dictation, and macOS dictation started from the VibeKey went to the app behind Quick Entry instead of Quick Entry. Claude stores its shortcuts in its settings file, so Ulanzi Mate can follow them without the user re-recording anything.

## Behavior

### Claude functions

Shown in the function menu only when Claude is installed (`com.anthropic.claudefordesktop`).

| Function | Effect |
| --- | --- |
| **Open Quick Entry** | Opens Claude's Quick Entry, as its shortcut does. |
| **Quick Entry with dictation** | Opens Quick Entry and starts dictating into it, in one press. Pressed again, stops dictation. |
| **Claude dictation** | Starts or stops Claude's own Quick Entry dictation, as its dictation shortcut does. |

- Ulanzi Mate reads Claude's shortcuts from Claude's settings (`claude_desktop_config.json` › `preferences.quickEntryShortcut`, `quickEntryDictationShortcut`) each time, so changing them in Claude needs nothing in Ulanzi Mate.
- If Claude isn't running, the function launches it first.
- If a shortcut is turned off in Claude, the function does nothing and Settings says why next to the row.
- Which dictation "Quick Entry with dictation" uses (Claude's own or macOS dictation) is decided after the hardware check (Open questions).

### Dictation in floating panels

Start/stop dictation and Switch dictation language (spec 0005) act on the window that has keyboard focus, even when its app isn't the active one, as with Claude's Quick Entry panel.

### Claude in meetings (investigation only)

The user would like a control, in a meeting app such as MeetLoaf, to invite Claude to the current meeting. This spec only checks whether a supported way exists (a link scheme, a Claude feature, or a public API) and records the answer. Building it is a later spec, if possible at all.

## Out of scope

- Other apps' integrations (same pattern, later specs).
- Reading or sending anything to Claude's servers, or using Claude's private interfaces.
- Changing Claude's settings.

## Acceptance criteria

1. With Claude installed, the Claude category appears in the function menu; without it, it doesn't.
2. Knob press → Open Quick Entry opens Quick Entry, also after changing its shortcut in Claude.
3. One press of Quick Entry with dictation opens Quick Entry and dictation starts in it; a second press stops it.
4. Start/stop dictation (spec 0005) dictates into Quick Entry when it's open.
5. A Claude function on an app profile (for example MeetLoaf) only applies in that app.
6. Parsing Claude's shortcut settings is covered by tests, including a missing or turned-off shortcut.

## Open questions

- **Claude's dictation trigger** is Caps Lock here: is it tap to start / tap to stop, or hold to talk? Does a Caps Lock press sent by Ulanzi Mate trigger it?
- **Quick Entry with dictation**: Claude's own dictation, or macOS dictation (with FR/EN switching)?
- **Meetings**: is there a supported way to invite Claude to a meeting from another app?
