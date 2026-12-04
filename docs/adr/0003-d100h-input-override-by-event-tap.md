---
status: accepted
date: 2026-12-04
---

# ADR 0003: Override D100H controls with an event tap filtered by sender

## Context

Spec 0008 lets users remap D100H controls. As on the VibeKey (ADR 0002), the device's own action has to stop reaching macOS for a remapped control, and factory controls must behave exactly as before.

Hardware tests on 2026-12-04 ([d100h.md](../specs/devices/d100h.md) › Input on macOS):

- **Seizing fails** with `kIOReturnNotPrivileged`: macOS sees the D100H as a keyboard, and only root may seize one.
- **A per-device `UserKeyMapping`** silences its Consumer Control usages but is ignored for its keyboard keys.
- **Reading is fine** without seizing: the app receives every report with Input Monitoring.
- **Every event macOS creates from the D100H** (keys, modifiers, media, volume) carries the D100H's event-service registry ID in `CGEvent` field 87. Dropping events with that sender in an event tap silenced every D100H control; the real keyboard was untouched.

Alternatives considered:

1. **A root helper that seizes the device** (as Karabiner does): an installer, a privileged daemon and an approval flow for a menu-bar utility. Rejected.
2. **`UserKeyMapping` for media controls plus something else for the editing keys**: two mechanisms, and the editing keys still need one. Rejected.
3. **Event tap matching key codes only**: can't tell the D100H's ⌘V from the real keyboard's. Rejected.
4. **Event tap filtered by sender ID** (field 87). Chosen.

## Decision

- **Filter only when needed.** While every D100H trigger resolves to Factory in every profile, the app installs no tap for the D100H and changes nothing. As soon as one trigger isn't Factory, it installs a `.cghidEventTap` tap that drops key, modifier and system-defined (media, volume) events whose field 87 is the D100H's event-service registry ID.
- **Look the sender up on every attach.** The registry ID changes on reconnect; the app finds the `IOHIDEventService` with the D100H's vendor and product IDs each time the D100H attaches, and stops filtering when it detaches.
- **Reports are the input source.** The app reads the D100H non-exclusively and decodes its reports into control down/up events, as for the VibeKey. Controls resolving to Factory are re-created from those reports (media and volume through the system-function path, which shows the volume indicator; ⌘V, ⌘C, ⌘⇧Z, ⌘Z as keystrokes, down and up following the key).
- **Accessibility** is required for the tap and for posting events, exactly as for VibeKey overrides; without it, nothing is filtered.
- **Keep the tap healthy.** Re-enable it when macOS disables it for timeout or user input, and keep the callback to a field read and a set lookup.

## Consequences

- Positive: no root, no installer, no driver; precise to one device; the real keyboard is never affected; same mapping engine and factory re-creation as the VibeKey.
- Negative: field 87 is undocumented. If a macOS update removes or changes it, D100H overrides stop silencing the device's own actions (the remapped action and the factory action would both fire). The app should detect this (D100H reports arriving while no D100H event was ever seen in the tap) and log it.
- Revisit if Apple documents a supported way to filter events per device, or if field 87 stops working.
