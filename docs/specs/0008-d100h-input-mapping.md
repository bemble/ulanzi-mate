---
status: accepted
plan: docs/plans/0008-d100h-input-mapping.md
---

# 0008: D100H input mapping

## Summary

Users can choose what each D100H control does, exactly as for the VibeKey (specs [0004](0004-vibekey-input-mapping.md) and [0005](0005-functions.md)): keep its factory behavior, send a shortcut, run a function, or do nothing, globally or per app. The D100H page in Settings, which says "Coming soon" today, gets the same controls as the VibeKey page.

## Motivation

The D100H's factory layout is fixed and half of it is useless on a Mac: its four editing keys send **Ctrl**+V, C, Y and Z, which don't paste, copy, redo or undo in most Mac apps. The dial only does volume. Remapping on the Mac is the only option: the device can't be reconfigured ([d100h.md](devices/d100h.md) › Summary).

## Behavior

### Triggers

Eighteen triggers:

| Control | Factory | Triggers |
| --- | --- | --- |
| Top-left key | Previous track | Press, Long press |
| Top-middle key | Play/Pause | Press, Long press |
| Top-right key | Next track | Press, Long press |
| Left-top key | Ctrl+V | Press, Long press |
| Left-bottom key | Ctrl+C | Press, Long press |
| Right-top key | Ctrl+Y | Press, Long press |
| Right-bottom key | Ctrl+Z | Press, Long press |
| Dial press | Mute | Press, Long press |
| Dial turn | Volume down / up | Left (per step), Right (per step) |

Rows are named by position and factory action, for example "Top left (Previous)" and "Left top (Ctrl+V)", so they can be recognized on the device.

Press and long press work as on the VibeKey: with a custom long press, the press fires on release before **1 s**, and the long press fires once at 1 s. The device-switch button underneath isn't a trigger: it sends nothing to the Mac.

### Behaviors, profiles, permissions

Everything else is the same as the VibeKey:

- Behaviors: **Factory**, **Shortcut** (including a single key such as Caps Lock or right ⌘), **Function** (the shared catalog), **Disabled**, and **Use global** in app profiles.
- Resolution per trigger: frontmost app's profile → global profile → factory.
- Shortcuts and functions need **Accessibility**; until it's granted, the D100H keeps its factory behavior.
- The D100H's mappings are its own, separate from the VibeKey's, in the same mappings file.

### Factory behavior is sacred

- With no D100H mapping, the app doesn't touch the D100H's input at all: it behaves exactly as without the app.
- While at least one D100H trigger isn't Factory, the app takes the D100H's input exclusively and re-creates the factory behavior of every other control: media keys and volume through the system (with the volume indicator), editing keys as the same Ctrl keystrokes, held keys repeating as before.
- The D100H's battery reading (spec 0003) and its haptics are unaffected.
- When the D100H disconnects (sleep, another host selected, out of range) and comes back, overrides resume on their own.

## Out of scope

- Changing the D100H's LEDs, haptics or layout on the device (no known way to do it).
- A preset that turns the editing keys into ⌘ shortcuts. Users map them; a preset can come later.
- Dial acceleration (bigger steps when turning fast).

## Acceptance criteria

1. With no D100H mapping, every D100H control behaves exactly as without the app.
2. Mapping the left-top key to ⌘V globally makes it paste in any app; the other controls keep their factory behavior, including the volume dial and its indicator.
3. Mapping the dial turn to Scroll up / Scroll down in one app makes the dial scroll there and change the volume everywhere else.
4. A long press on a key with a custom long press fires only the long-press action; a short press fires only the press action.
5. Without Accessibility permission, the notice appears and factory behavior is kept.
6. After the D100H disconnects and reconnects, mappings apply again without restarting the app.
7. The D100H page in Settings lists its eighteen triggers, with the same profile picker as the VibeKey page.
8. Report decoding and the D100H's factory actions are covered by tests.

## Open questions

Checked on hardware in the plan's first step, before building anything:

- Can the app take the D100H's input exclusively over Bluetooth, as it does with the VibeKey over USB, so macOS stops acting on it?
- What exactly do the keyboard reports look like (Ctrl+V etc.), and on which collection does the dial press arrive?
- Does each dial step arrive as a separate press and release, even when turning fast?
- Does taking the input exclusively disturb the battery reading or the connection?
