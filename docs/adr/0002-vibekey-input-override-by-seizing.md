---
status: accepted
date: 2026-11-30
---

# ADR 0002: Override VibeKey controls by seizing its composite HID interface

## Context

Spec 0004 lets users replace a VibeKey control's factory behavior with a keyboard shortcut. The factory keystroke then has to stop reaching macOS, while controls left on Factory must behave exactly as before.

Hardware captures on 2026-11-30 ([vibekey.md](../specs/devices/vibekey.md) › Composite keyboard / mouse / media interface) established:

- All factory behavior comes from one composite HID interface: K1 = ⌘H, K2 = Return, K3 = Escape, knob press = Backspace (keyboard report 3), knob turn = wheel ±1 per step (mouse report 2).
- The command channel (`0xFFFC`) reports only K1 and the knob turn. **K2, K3 and the knob press only exist on the composite interface.**
- A held key sends one down report and one up report; macOS does the auto-repeat.
- Opening the composite interface with `kIOHIDOptionsTypeSeizeDevice` stops macOS from reacting to any VibeKey control (confirmed by the user), and the app still receives every report. The command channel keeps working alongside.

Alternatives considered:

1. **Online mode**: it isn't known to stop factory keystrokes, it brings heartbeats, LED side effects and battery drain (spec 0002 chose never to use it), and it wouldn't help with K2, K3 and the knob press, which the command channel doesn't report. Not tested further.
2. **Event tap** (filter keystrokes in macOS): the VibeKey's keystrokes can't be reliably told apart from the real keyboard's. For K2, K3 and the knob press there is no command-channel event to correlate with, so a real Return could be eaten. Rejected.
3. **Seize the composite interface** and re-create factory behavior ourselves. Chosen.

## Decision

- **Seize only when needed.** While every VibeKey trigger resolves to Factory in the global mapping and every app mapping, the app doesn't open the composite interface at all: the device behaves exactly as without the app (spec 0004, criterion 1). As soon as one trigger isn't Factory, the app seizes it. When mappings go back to all-Factory, the app releases it. macOS releases a seized device automatically when the process exits or crashes.
- **The composite interface is the input source for mapping.** Reports are decoded into control down/up events (keyboard usage `0x0B`+⌘ → K1, `0x28` → K2, `0x29` → K3, `0x2A` → knob press; wheel −n / +n → n knob-left / knob-right steps). Modifier-only reports (K1's leading ⌘) are folded into the control that follows. The command channel stays for status only.
- **Factory re-creation mirrors timing.** For a trigger resolving to Factory, the app posts the factory keystroke with `CGEvent`: key down when the report goes down, key up when it goes up, so holding Backspace still auto-repeats. Keys are posted by **position** (HID usage → macOS virtual key code), as the device does, so the keyboard layout applies the same way. Wheel steps are posted as line-unit scroll events with the same sign as the device's wheel value, adjusted to the user's scroll-direction setting if needed.
- **Accessibility.** Posting events needs the Accessibility permission. Without it, the app doesn't seize (overrides can't fire and factory couldn't be re-created), so the device keeps its factory behavior, as spec 0004 requires.
- **Unknown reports are passed through** as keystrokes or scroll in the same way, so an unexpected control or firmware difference doesn't silently go dead.

## Consequences

- Positive: one source for all ten triggers; exact down/up timing for long press; no online mode; no interference with the user's real keyboard; nothing changes for users who don't customize.
- Negative: while seized, factory behavior is an imitation. Scroll speed and acceleration may differ from the native wheel, and must be checked on hardware (plan 0004, manual verification). The app needs Input Monitoring **and** Accessibility for overrides.
- Revisit if re-created scrolling can't match the native feel, or if a firmware update adds a way to remap or silence keys on the device.
