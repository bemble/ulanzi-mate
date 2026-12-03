---
spec: docs/specs/0005-functions.md
status: in-progress
---

# Plan 0005: Functions

## Context

- Spec: [0005](../specs/0005-functions.md). Builds on plan 0004 (mapping model, input pipeline, Settings window, `CGEventPoster`).
- The catalog and its mechanisms live in `UlanziActions`, with no device-specific code, so the D100H mapping reuses them as is.

## Steps

- [x] 1. **Model**: `SystemFunction` (catalog, categories, titles), `Behavior.function`, coded as `{"type": "function", "function": "<name>"}`; an unknown name decodes as Factory. Tests for round trip, unknown name, override. — verify: `make check`
- [x] 2. **Mapper and poster**: a function fires once per trigger. Scroll functions become scroll events (new horizontal scroll), the others a `.function` event performed by `SystemFunctionPerformer`:
  - media, sound, display: `NX_SUBTYPE_AUX_CONTROL_BUTTONS` system events, as Apple keyboards send;
  - dictation: press the front app's Edit menu item `startDictation:` / `stopDictation:` through Accessibility ([Dictation.swift](../../Sources/UlanziActions/Dictation.swift));
  - dictation language: click (real mouse events, pointer restored) the dictation popup's `DictationLanguage` label, then the next language;
  - Mission Control / Show desktop: run Mission Control's executable (no argument / `1`);
  - Spotlight: the user's shortcut from symbolic hot key 64, ⌘Space by default;
  - Lock screen: ⌃⌘Q.
  — verify: `make check`
- [x] 3. **Settings**: Function in the behavior menu; a categorized function menu, "Choose…" until picked. — verify: `make check`
- [ ] 4. **Manual verification** on this Mac: spec criteria 1–6, answering the open questions (dictation, Mission Control, Spotlight, Lock screen, brightness on external displays). Replace any mechanism that fails (dictation fallback: the user's dictation shortcut). — verify: Notes filled in
- [ ] 5. **Docs**: CHANGELOG, README, plan done, spec implemented. — verify: `make check`

## Done when

| Spec criterion | Covered by |
| --- | --- |
| 1–7 behavior | manual (step 4) |
| 8 compatibility | coding tests (step 1) |
| 9 device-agnostic | `SystemFunction` / `SystemFunctionPerformer` in `UlanziActions` (step 2) |
| 10 tests | steps 1–3 |

## Notes

_(append-only, record discoveries during execution)_
- 2026-12-03, step 4: a synthetic `0xB0` key (the dictation key of recent Apple keyboards) does nothing: K1 went silent. AppKit adds "Start Dictation" to Edit menus with the identifier `startDictation:` in every language (checked with a test menu; this Mac is in French), and Accessibility exposes it as `AXIdentifier`, so the app presses that item in the front app. Apps without the item get nothing (shortcut fallback still to do if needed).
- 2026-12-03, step 4: the dictation language is saved in `com.apple.speech.recognition.AppleSpeechRecognition.prefs` (`DictationIMNetworkBasedLocaleIdentifier`, `DictationIMPreferredLanguageIdentifiers`), but the running `DictationIM` ignores outside writes, even with its prefs notification posted, and choosing a language in the popup restarts it (SIP forbids restarting it from outside). The popup is an `AXDialog` of the frontmost app holding `DictationIndicator` and `DictationLanguage` buttons (description = locale, `en_US`); pressing the label adds one `DictationLanguage` button per language. Switch dictation language presses those. Escape doesn't close the expanded list; picking a language does.
- 2026-12-03, step 4: AXPress on the language label opens the list, but the popup's elements then lose their role and identifier, so the languages can't be found. Real mouse clicks (label, then language) keep them readable: the switch works (user: EN → FR). The expanded list may live a few levels deep, so the search is recursive across the app's windows.
- 2026-12-03, step 4: while dictation runs, the menu item becomes "Stop Dictation" with identifier `stopDictation:`; after Escape it stays on Stop for ~15 s although dictation ended. Start/stop now picks the item present, using the popup's `DictationIndicator` to tell whether dictation really runs; a stale Stop is pressed to resync, then Start. User confirmed start, stop, and restart right after Escape.
- 2026-12-03, step 4: once the user speaks, the dictation popup leaves the Accessibility tree. Switch dictation language then restarts dictation (Stop, Start) to get the label back. Clicking a language right after the list opens can miss (still animating): wait 0.2 s, click, retry once. User confirmed switching before and after speaking.
- 2026-12-03: the long-press delay is now 1 s (plan 0004 › Notes).
