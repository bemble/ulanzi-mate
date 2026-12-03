---
status: accepted
plan: docs/plans/0005-functions.md
---

# 0005: Functions

## Summary

A new behavior, **Function**, next to Factory, Shortcut and Disabled (spec 0004). It sends a system action that can't be recorded as a keyboard shortcut: media keys, volume, brightness, scrolling, dictation, and a few system features. The user picks it from a list instead of pressing keys.

Functions don't depend on the device: they're one shared catalog, available wherever a control can be mapped. This spec makes them available on the VibeKey, the only device with mappings today (spec 0004). The D100H mapping spec offers the same catalog, with no extra work per function.

## Motivation

Many things people want on a macro pad aren't shortcuts: play/pause, volume on a knob, scroll in the other direction, start dictation with a key. Built-in keyboards send these as special keys or system events, and the shortcut recorder can't capture them (pressing a media key in the recorder doesn't record it, it plays music). Without them, the most natural mappings are impossible, like the VibeKey's K1 (mic icon) starting dictation, or a D100H knob controlling the volume.

## Behavior

### The Function behavior

- Every control's behavior menu gains **Function**, between Shortcut and Disabled, in the global profile and in app profiles.
- Choosing it shows a second menu, grouped by category, to pick the function. Like Shortcut, nothing changes until a function is picked.
- The row shows the chosen function's name (for example "Volume up").
- A function fires once per trigger: once per press, once per long press, once per knob step. There is no repeat while held (same as spec 0004).
- The catalog is the same for every device and every control. Any function can go on any trigger (a key can scroll, a knob step can play/pause).

### Functions

| Category | Functions |
| --- | --- |
| Media | Play/Pause, Next track, Previous track |
| Sound | Volume up, Volume down, Mute |
| Display | Brightness up, Brightness down |
| Scroll | Scroll up, Scroll down, Scroll left, Scroll right |
| System | Start/stop dictation, Switch dictation language, Mission Control, Show desktop, Spotlight, Lock screen |

- **Media, sound and display** behave exactly like the keys of an Apple keyboard: they control the app that owns media playback, and volume and brightness show the system indicator.
- **Scroll** moves the content under the pointer by one step in the named direction (the same amount as the VibeKey's factory knob step). The direction is about the content, as with a mouse wheel, and follows the "Natural scrolling" setting like a mouse does. This lets a knob scroll the other way, or sideways.
- **Start/stop dictation** starts (and, pressed again, stops) macOS dictation in the focused text field, like the dictation key of an Apple keyboard. Dictation must be enabled in System Settings → Keyboard. If macOS doesn't allow the app to start it directly, the function instead sends the dictation shortcut set in System Settings, and Settings explains how to choose one when none is set.
- **Switch dictation language**, while dictation is on, switches to the next dictation language enabled in System Settings, as choosing it from the language label of the dictation popup would (French ↔ English with two). While dictation is off, it does nothing.
- **Mission Control, Show desktop, Spotlight** behave like their keys or default shortcuts, and keep working if the user changed those shortcuts.
- **Lock screen** locks the Mac immediately.

The plan checks on this Mac which mechanism works for each function before building them (see Open questions).

### Permissions

Functions need the same Accessibility permission as shortcuts (spec 0004 › Permissions), asked the same way. No other permission is requested.

### Compatibility

- Mappings saved by spec 0004 keep working unchanged.
- A function unknown to this version (from a newer version of the app) is treated as **Factory** for that trigger, and the rest of the file is kept.

## Out of scope

- D100H mapping itself (its own spec, which reuses this catalog).
- Opening an app, running a Shortcut from the Shortcuts app, typing text, running a command (possible later specs, added to the same catalog).
- Repeat while held (for example holding a key to keep raising the volume).
- Functions with a parameter (scroll amount, volume step size).
- Media keys for a specific player rather than the one macOS chooses.

## Acceptance criteria

1. VibeKey knob right → Volume up and knob left → Volume down change the volume one step per detent, with the system volume indicator.
2. K2 → Play/Pause plays and pauses Music (or the app playing media).
3. Knob left → Scroll up and knob right → Scroll down reverse the factory scroll direction, with natural scrolling on and off.
4. K1 → Start/stop dictation starts dictation in a text field, and a second press stops it.
5. K1 long press → Switch dictation language, during dictation, switches between the enabled languages.
6. Mission Control, Show desktop, Spotlight and Lock screen each do what their name says.
7. An app profile can set a trigger to a function, and it applies only in that app.
8. A mappings file from spec 0004 loads unchanged; a file with an unknown function loads, with that trigger on Factory.
9. The function catalog and how it's performed live outside any device-specific code, so the D100H can use it as is.
10. Encoding, decoding and resolution of functions are covered by tests.

## Open questions

- **Dictation:** can a synthesized event start dictation (the dictation key's HID usage, or a system-defined event), or does the app have to send the user's dictation shortcut? Checked first, on this Mac.
- **Mission Control, Spotlight, Lock screen:** which mechanism works without private APIs and survives customized shortcuts (special key codes of Apple keyboards, opening the system app, or a system call)?
- **Brightness:** do synthesized brightness keys work on external displays, or only the built-in one? If only built-in, the function says so.
