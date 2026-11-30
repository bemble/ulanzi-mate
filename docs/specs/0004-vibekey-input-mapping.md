---
status: accepted
plan: docs/plans/0004-vibekey-input-mapping.md
---

# 0004: VibeKey input mapping

## Summary

Users can choose what each VibeKey control does: keep its factory behavior, or replace it with a keyboard shortcut. Mappings can be global, or specific to the app in front. A new **Settings** window holds them, per device. This spec covers the VibeKey; the D100H follows in its own spec, with the same screen and model.

## Motivation

The VibeKey's factory actions (Return, Escape, Backspace, scroll, hide window) are fixed and the same in every app. Users want them to fit their tools: for example, the knob scrolling in a browser but zooming in a design app, or K1 pushing to talk in a call app. That's the core value of a companion app.

## Behavior

### Triggers

Ten customizable triggers on the VibeKey:

| Control | Triggers |
| --- | --- |
| K1 (microphone), K2 (check), K3 (cross) | Press, Long press |
| Knob press | Press, Long press |
| Knob turn | Left (per step), Right (per step) |

- **Press** fires immediately when the key goes down, unless the same key has a custom **long press**. In that case the press fires on release if the key was held less than **0.5 s**, and the long press fires as soon as 0.5 s is reached (once, no repeat).
- **Knob turn** fires once per step (detent).

### What a trigger can do

Each trigger has one of these behaviors:

| Behavior | Effect |
| --- | --- |
| **Factory** (default) | What the VibeKey does without the app (K1 hides the window, K2 Return, K3 Escape, knob scrolls, knob press deletes). |
| **Shortcut** | Sends a keyboard shortcut: one key with any modifiers (⌘ ⌥ ⌃ ⇧ Fn), recorded by pressing it. Includes function keys and media keys. The shortcut is pressed and released at once. |
| **Disabled** | Does nothing. |

For long press, **Factory** means "no long-press behavior": the key acts as a plain press.

### Global and per-app mappings

- The **global** mapping applies everywhere.
- An **app mapping** applies while that app is frontmost. It only lists the triggers it changes; for every other trigger the global mapping applies.
- Resolution, per trigger: **frontmost app's mapping → global mapping → factory.**
- An app mapping can set a trigger to Factory or Disabled explicitly, to undo a global mapping in that app.

### Settings window

- Opened from **Settings…** in the menu (⌘,), and from the ⓘ / row of a device.
- A sidebar lists the devices seen before (spec 0002). Only the VibeKey is editable in this spec; the D100H page says "Coming soon".
- On the VibeKey page:
  - A **profile picker**: "All applications" (global), then one entry per app mapping, with **+** to add an app (picked from running apps or from /Applications) and **−** to remove one.
  - A table of the ten triggers. Each row: the trigger name, a behavior menu (Factory / Shortcut / Disabled, plus **Use global** in app mappings, which is the default there), and a shortcut recorder when Shortcut is chosen.
  - Changes apply immediately and are saved automatically.
- Mappings are stored on this Mac in a file that survives updates (Application Support).

### Permissions

- Sending shortcuts needs the macOS **Accessibility** permission. The app asks the first time a Shortcut is set. Until it's granted, a notice in the menu and in Settings explains it, and shortcuts don't fire (factory behavior is kept).
- VibeKey-only, factory-only users are never asked.

### Factory behavior is sacred

- A trigger set to Factory must behave **exactly** as without the app.
- With no mapping at all, the app must not change anything about how the VibeKey behaves (as in spec 0002).
- If the technique used to override a control also silences its neighbors (for example, the whole device), the app must re-create their factory behavior faithfully. The plan checks on hardware what is possible before building (see Open questions).

## Out of scope

- Actions other than keyboard shortcuts (open app, run command, text snippets, media/scroll presets).
- Key sequences, holding a shortcut down while the key is held, repeat while held.
- D100H mapping (next spec).
- Import/export, sync between Macs.
- Changing VibeKey LEDs or microphone.

## Acceptance criteria

1. With no mapping, every VibeKey control behaves exactly as without the app.
2. Mapping K2 Press to ⌘S globally makes K2 save in any app; K1, K3 and the knob keep their factory behavior.
3. Mapping Knob Right to ⌘+ in one app makes the knob zoom there, and scroll everywhere else.
4. An app mapping set to Disabled stops the trigger in that app only.
5. A long press on a key with a custom long press fires only the long-press action; a short press fires only the press action.
6. Without Accessibility permission, the notice appears and factory behavior is kept.
7. Mappings survive an app restart; a corrupted mappings file doesn't crash the app (it is set aside and defaults are used).
8. The Settings window opens from the menu and ⌘, and lists the devices seen before.
9. The resolution rules, long-press timing and file format are covered by tests.

## Open questions

- **How to stop the factory keystroke of an overridden control?** Candidates, to test on hardware first:
  1. Open the VibeKey's keyboard/media interface exclusively (seize), so macOS no longer receives it, and re-create factory behavior for controls left on Factory.
  2. Switch the VibeKey to online mode, if that stops its factory keystrokes (untested so far).
  3. Intercept the keystrokes in macOS (event tap), using the VibeKey's own key events on its command channel to recognize which keystrokes came from it.

  The choice is recorded in an ADR. If none can keep Factory controls identical, this spec comes back for a decision.
- **What exactly does K1 send?** "Hides the window" suggests ⌘H, but it needs confirming, since re-creating factory behavior requires the exact keystroke.
- **Can knob scrolling be re-created faithfully** (speed, smoothness) if option 1 or 2 is used?
