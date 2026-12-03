---
device: Ulanzi VibeKey (model AU05)
status: draft
last_reviewed: 2026-11-26
---

# Ulanzi VibeKey (AU05)

## Summary

The VibeKey is a small wireless macro controller with three keys, a clickable rotary knob, a 4-channel LED ring and a built-in microphone. It connects to the Mac through a **2.4 GHz USB dongle**. The dongle stays attached when the device is off; it then reports the device as "powered off" rather than disappearing.

Unlike the D100H, the VibeKey has a **vendor command channel**: the host can read battery, firmware and serial number, and can control the LEDs, microphone and power timeouts. Every message on that channel is encrypted with TEA (Tiny Encryption Algorithm) and a fixed key.

### Verification levels

| Label | Meaning |
| --- | --- |
| **confirmed** | Verified by us on our own hardware. |
| **upstream** | Implemented and exercised in the source project on real hardware, but not yet re-verified by us. |
| **assumed** | Inferred or unclear; must be verified before we rely on it. |

Everything below is **upstream** unless marked otherwise. Facts verified on our own unit are marked **confirmed** (unit: AU05, firmware 4.4.2, macOS 27).

## Capabilities

| Control / feature | Direction | Notes |
| --- | --- | --- |
| K1, K2, K3 keys | Input | Separate down and up events → short/long press possible |
| Knob press | Input | Down and up events |
| Knob rotate left / right | Input | One down/up pair per step (**confirmed**; upstream said a single event) |
| LEDs (4 channels) | Output | Modes: auto (firmware-driven), solid, breathing, off |
| Microphone on/off | Output + query | |
| Microphone noise reduction | Output + query | Levels 0 (off) to 3 (high) |
| Battery | Query | Voltage, percent, charging, fully-charged |
| Firmware version, serial number | Query | |
| Standby and power-off ("sleep") timeouts | Output + query | Upstream factory defaults: standby 300 s, sleep 3600 s (this unit read 1800 s / 3600 s) |
| Reboot | Output | |

## USB / HID identity

| Field | Value |
| --- | --- |
| Vendor ID | `0xFFF1` (generic ID from the radio chipset, shared with other Ulanzi devices such as the D100H) |
| Product ID | `0x00DD` |
| Command interface | Usage page `0xFFFC`, usage `0x0001` (vendor-defined) |
| Report ID | `0x55` |
| Report size | 64 bytes (report ID + 63 bytes of payload) |
| Secondary interface | Usage page `0x000C`, usage `0x0001` (Consumer Control). Used only as a **wake signal**: any report on it means the user touched the device. |

Match on vendor ID, product ID **and** usage page: the vendor ID alone is not unique to Ulanzi.

## Encryption

All payloads on the command interface are encrypted with standard 32-round **TEA** in ECB mode (each 8-byte block encrypted on its own).

| Parameter | Value |
| --- | --- |
| Key (4 × UInt32) | `0xCAA5BACA, 0xBC2A8A6D, 0xCA5A9EBA, 0x9BB88BCA` |
| Delta | `0x9E3779B9` |
| Word order | Each 8-byte block is two **little-endian** UInt32 values (left, right) |
| Decrypt initial sum | `0xC6EF3720` (= delta × 32) |

**Test vectors** (one 8-byte block):

| Plaintext | Ciphertext |
| --- | --- |
| `01 06 50 01 00 00 00 00` | `57 DF 12 E6 02 D7 9D FD` |
| `00 00 00 00 00 00 00 00` | `38 90 C4 99 A3 60 AA AD` |

### Sending (output reports)

1. Build a 64-byte plaintext, zero-padded.
2. Encrypt all 64 bytes (8 blocks).
3. Send `[0x55] + first 63 bytes of ciphertext` as an output report with report ID `0x55`.

The last block is therefore truncated by one byte. That is harmless because every command field sits in the first 56 bytes (7 full blocks).

### Receiving (input reports)

1. Strip the leading `0x55` if the OS delivered it as part of the buffer (IOKit's report callback passes the report ID separately; check it rather than guessing from the first byte).
2. Decrypt as many whole 8-byte blocks as are available (usually 56 bytes = 7 blocks).

## Plaintext message format

```
byte 0   type      low 5 bits = message class; device responses set bit 7 (e.g. 0x01 → 0x81)
byte 1   group
byte 2   command
byte 3   op / flag (query, set, or response flag depending on the command)
byte 4…  payload   multi-byte integers are little-endian
```

When matching device messages, compare `byte0 & 0x1F`, not the raw byte.

**assumed:** the meaning of `byte 3` isn't consistent across commands (set uses `0x02`, `0x04` or `0x00` depending on the command). Treat the values in the tables below as opaque constants, not as a general rule.

## Host → device commands

All rows show the plaintext before encryption. Unlisted bytes are `0x00`.

| Command | Bytes 0–3 | Payload (byte 4+) |
| --- | --- | --- |
| Heartbeat | `06 01 23 00` | `[4]=01` |
| Software online / offline | `01 01 10 00` | `[4]=03` online, `00` offline |
| Query battery | `01 01 02 01` | — |
| Query firmware version | `01 04 04 01` | — |
| Query serial number | `01 01 0B 01` | — |
| Query standby timeout | `01 01 2C 01` | — |
| Set standby timeout | `01 01 2C 02` | `[4..7]` = seconds, UInt32 LE (**confirmed**) |
| Query sleep timeout | `01 01 42 01` | — |
| Set sleep timeout | `01 01 42 02` | `[4..7]` = seconds, UInt32 LE (**confirmed**) |
| Query mic noise reduction | `01 01 90 01` | — |
| Set mic noise reduction | `01 01 90 04` | `[4]` = level 0…3 (**not confirmed**, see below) |
| Query mic enabled | `01 01 2A 01` | — |
| Set mic enabled | `01 01 2A 00` | `[4]` = 1 on, 0 off (**doesn't stick**, see below) |
| LED: solid on | `01 0B 88 04` | `[4]=01 [5]=00 [6]=01` (**confirmed**: steady white, all four) |
| LED: off | `01 0B 88 04` | `[4]=01 [5]=00 [6]=00` (**confirmed**) |
| LED: auto (factory) | `01 0B 88 04` | `[4]=01 [5]=00 [6]=02` (**confirmed**: dark at rest) |
| LED: breathing | `01 0B 88 04` | `[4]=7C [5]=channel (0…3)`, then 4 groups of 5 bytes starting at byte 8: `02 0A 02 02 02` (acknowledged, but looks like steady on) |
| Hooks mode | `01 0B 89 04` | `[4]` = 1 on, 0 off |
| Audio-button system mode | `01 06 51 04` | `[4]` = 1 on, 0 off |
| Reboot | `01 01 0C 00` | — |

**assumed:**
- **LED breathing:** what the 5-byte groups mean (likely timing and brightness per phase) hasn't been decoded. Only the values above are known to work.
- **Hooks mode and audio-button system mode:** the exact effect of each is undocumented. The source project turns both **off** when it resets the device to defaults.
- **Brightness:** the source API takes a brightness parameter for LEDs but never sends it. Brightness control is unknown.

## Device → host messages

### Input events

Matches when `byte0 & 0x1F == 0x0B` and `byte1 == 0x10`.

| `byte 4` | Control | Phase |
| --- | --- | --- |
| `0` | K1 (top key) | `byte 3`: 1 = down, otherwise up |
| `1` | K2 (middle key) | same |
| `2` | K3 (bottom key) | same |
| `3` | Knob press | same |
| `4` | Knob rotate right | `byte 3`: 1 = down, 0 = up. One down/up pair (~5 ms apart) per detent: count steps on **down** only (**confirmed**) |
| `5` | Knob rotate left | same |

**confirmed:** input events arrive on the command interface **without online mode**. `byte 0` is `0x8B` (bit 7 set); `byte 2` changes with the control (`0x6F` for K1, `0x72` for knob right, `0x73` for knob left) and is otherwise not understood (**assumed** irrelevant).

### Notices

Matches when `byte0 & 0x1F == 0x0B` (and the message isn't an input event).

| `byte 1` | Notice | Payload |
| --- | --- | --- |
| `0x0D` | Standby state | `byte 2 != 0` → entered standby |
| `0x0B` | Device on/off | `byte 2 & 0x01` → device on. Arrives in rapid on/off pairs around power transitions. |
| `0xF0` | Power-on | — |

### Battery report (unsolicited)

**confirmed** (2026-11-30): without any query and without online mode, the device sends this about every 10–30 s while it is on:

```
0B 7B B9 0E 00 3C 27 02 00 …
```

| Bytes | Meaning |
| --- | --- |
| `0 & 0x1F == 0x0B`, `1 == 0x7B` | Battery report |
| `[2..3]` | millivolts, UInt16 LE (**confirmed:** 3769 mV, 6 mV below the queried 3775 mV and drifting down over the run) |
| `[5]` | percent (**confirmed:** 60, the same as the query) |
| `[4]` | **assumed:** charging flag (0 while on battery) |
| `[6..7]` | unknown (`0x0227`/`0x0226`, slowly decreasing; maybe a raw ADC value or a temperature) |

### Query responses

Responses mirror the query header with bit 7 set on byte 0 (`0x81 …`).

| Header | Response | Payload layout |
| --- | --- | --- |
| `81 01 02`, `byte3 & 0x11 == 0x11` | Battery | `[4..5]` mV (UInt16 LE), `[6..7]` percent (UInt16 LE, clamp to 100), `[10]` charging (≠0), `[11] & 0x08` fully charged |
| `81 01 2C`, `byte3 & 0x11 == 0x11` | Standby timeout | `[4..7]` seconds, UInt32 LE |
| `81 01 42`, `byte3 & 0x11 == 0x11` | Sleep timeout | `[4..7]` seconds, UInt32 LE |
| `81 01 90`, `byte3 & 0x11 == 0x11` | Mic noise reduction | `[4]` level |
| `81 01 2A`, `byte3 & 0x11 == 0x11` | Mic enabled | `[4]` ≠ 0 |
| `81 01 2C` / `81 01 42`, `byte3 == 0x12` | Standby / sleep **set acknowledgment** | `[4..7]` new seconds, UInt32 LE (**confirmed**) |
| `81 0B 88 14 01 00` | LED **set acknowledgment** | `[6]` mode: 0 off, 1 on, 2 auto (**confirmed**; there's no LED query) |
| `81 0B 88 14 7C` | LED breathing acknowledgment | `[5]` channel, then the pattern echoed |
| `81 01 2A 10` | Mic set echo | `[4]` value sent; the next query still read 0 |
| `81 04 04` | Firmware version | `[10].[11].[12]` = major.minor.patch |
| `81 01 0B` | Serial number chunk | `[4]` chunk length, `[5]` segment index, `[6…]` ASCII. Join segments in index order; reject non-printable chunks. |

## Confirmed observations

From `ulanzi-probe` on 2026-11-30 (AU05, firmware 4.4.2, dongle at location `0x8320000`):

- **confirmed:** the HID identity above (VID `0xFFF1`, PID `0x00DD`, command interface `0xFFFC/0x01`, Consumer interface `0x0C/0x01`). The dongle stays enumerated while the VibeKey is off.
- **confirmed:** the command interface can be opened and written **without Input Monitoring**. The Consumer interface needs it (`kIOReturnNotPermitted` otherwise).
- **confirmed:** the encryption, framing and query layouts for battery, firmware, serial and standby timeout. Responses arrive about 5–20 ms after each query.
- **confirmed:** **status queries are answered without software online mode.** With the VibeKey off or asleep, queries get no answer at all (no error either).
- **confirmed:** serial-number chunks may be sent **several times** (each segment was received 2–3 times); assembly must be idempotent.
- **confirmed:** the standby timeout on this unit read **1800 s**, so the 300 s "factory default" isn't universal. Read it from the device.

From `ulanzi-probe settings` / `set` on 2026-12-03, with the user watching the device (plan 0007):

- **confirmed:** **standby** = the LED ring turns off; **any key wakes it**, and that press only wakes it (no key is sent). Set to 60 s, it entered standby after a minute idle.
- **confirmed:** the **sleep** timeout **powers the VibeKey off**: it then needs a long press on the power button. Set to 120 s, it powered off two minutes after its last use. "Never" (0 or `0xFFFFFFFF`) was **not tried**: 0 might power it off at once.
- **confirmed:** both timeouts survive a power cycle; sets are acknowledged with byte 3 = `0x12` echoing the new value.
- **confirmed:** LED **off**, **on** (steady white, all four) and **auto** work and are acknowledged; the mode survives a power cycle. In **auto** the ring stayed dark at rest and didn't react to keys or the knob. In **off** it occasionally blinked. There's no LED query, so the current mode can't be read.
- **confirmed:** commands sent while the device is **asleep or just powered on** may get no answer and do nothing; resend once it answers queries.
- **not confirmed:** **mic enabled** read 0 while macOS used the VibeKey as its default input (USB `AU05`, 2 channels). Setting it to 1 got an echo (`81 01 2A 10 01`) but the next query still read 0. It isn't the USB microphone; its meaning is unknown. **Noise reduction** answers `00 64 00 64` (level 0, then two unknown `0x64` = 100 values); its set wasn't tried, as it belongs to the same unknown microphone path.
- **LED breathing** with the documented pattern looked like a steady light.

Captured plaintexts (first 16 bytes):

```
battery   81 01 02 11 BF 0E 3C 00 2A 02 00 00 00 00 00 00   3775 mV, 60 %, not charging
firmware  81 04 04 11 41 00 00 28 28 01 04 04 02 26 08 13   4.4.2
serial 0  81 01 0B 11 0A 00 43 34 44 33 35 49 30 31 38 55   "C4D35I018U"
serial 1  81 01 0B 11 07 01 33 36 37 37 36 30 35 00 00 00   "3677605"
standby   81 01 2C 11 08 07 00 00 00 00 00 00 00 00 00 00   1800 s
sleep     81 01 42 11 10 0E 00 00 00 00 00 00 00 00 00 00   3600 s
set ack   81 01 2C 12 3C 00 00 00 00 00 00 00 00 00 00 00   standby set to 60 s
mic       81 01 2A 11 00 00 00 00 00 00 00 00 00 00 00 00   0
noise     81 01 90 11 00 64 00 64 00 00 00 00 00 00 00 00   level 0
led ack   81 0B 88 14 01 00 01 00 00 00 00 00 00 00 00 00   on
```

## Composite keyboard / mouse / media interface

**confirmed** from the I/O Registry on 2026-11-30: besides the command interface, the dongle exposes **one** composite HID device. Its primary usage is Consumer `0x0C/0x01`, with usage pairs Consumer `0x0C/0x01`, Mouse `0x01/0x02`, Pointer `0x01/0x01` and Keyboard `0x01/0x06`. Max input report: 9 bytes. Opening it requires Input Monitoring.

Report descriptor (decoded):

| Report ID | Collection | Layout after the ID byte |
| --- | --- | --- |
| `1` | Consumer Control | one 16-bit usage (`0x000`–`0x3FF`), little-endian |
| `2` | Mouse | buttons (5 bits + 3 padding), X (int8), Y (int8), **wheel** (int8), **AC Pan** (int8, consumer `0x238`) |
| `3` | Keyboard | modifiers (8 bits, `E0`–`E7`), reserved byte, 6 key usages (`0x00`–`0xA4`); output: 5 LED bits |

So the factory behavior is plain HID: the keys are **keyboard** reports and the knob scroll is a **mouse wheel** report.

**confirmed** by capture on 2026-11-30 (`ulanzi-probe observe` and `seize`, no online mode):

| Control | Composite report (down → up) | Command-channel event |
| --- | --- | --- |
| K1 | `03 08 00 00…` (⌘ alone), then `03 08 00 0B…` (⌘H) → `03 00 00 0B…` → `03 00 00 00…` | yes, `byte 2` `0x6F` |
| K2 | `03 00 00 28…` (Return) → `03 00 00 00…` | **none** |
| K3 | `03 00 00 29…` (Escape) → `03 00 00 00…` | **none** |
| Knob press | `03 00 00 2A…` (Backspace) → `03 00 00 00…` | **none** |
| Knob left, per step | `02 00 00 00 FF 00` (wheel −1) → `02 00 00 00 00 00` | yes, `byte 2` `0x73` |
| Knob right, per step | `02 00 00 00 01 00` (wheel +1) → `02 00 00 00 00 00` | yes, `byte 2` `0x72` |

- Only K1 and the knob turn report on the command channel; **K2, K3 and the knob press only exist as composite reports**. The composite interface is therefore the only complete input source.
- A held key sends a single key-down report and a single key-up report when released (K2 held 3.7 s, K1 held 1.8 s); auto-repeat comes from macOS, not the device. Long press is measurable from the composite reports.
- No consumer (report 1) or AC Pan values were seen.
- Opening the composite interface **exclusively** (`kIOHIDOptionsTypeSeizeDevice`) still delivers every report to the app, and the command channel keeps working alongside it.

## Factory key behaviour

**confirmed** by the user on 2026-11-30, with no app driving the device (firmware 4.4.2). These come from the device itself, on its standard HID interfaces, not from the command channel:

| Control | Label on the key | Effect on macOS |
| --- | --- | --- |
| K1 | microphone | ⌘H, hides the front app (**confirmed** by capture) |
| K2 | check mark | Return |
| K3 | cross | Escape (**confirmed** by capture) |
| Knob turn | | Scroll |
| Knob press | | Delete one character (Backspace) |

Upstream's "defaults" (K1 Fn, K2 Return, K3 ⌘⌫, knob press ⌥⌘A) are that app's own choices, not the device's.

## Session lifecycle

> **Ulanzi Mate doesn't use online mode** (decision in plan 0002, step 5): status queries, input events and battery reports all work without it, so the factory key behaviour is never touched. The upstream lifecycle below is kept for reference.

The firmware has a host-online mode, which the host has to keep alive with heartbeats.

**On connect** (the command interface appears):

1. Send *software offline* to reset to a known baseline.
2. Send *software online* **once**.
3. Send a heartbeat.
4. Query battery, firmware, serial, standby, sleep, mic noise reduction and mic enabled, **25 ms apart**.

**While active:**
- Send a **heartbeat every 0.8 s**.
- **Never** resend *software online* as part of the heartbeat: the source reports that it causes LED flashing and firmware watchdog resets.
- Poll the battery about every 180 s.

**Power saving:**
- When the host has been idle for the device's standby timeout, or macOS is going to sleep, send *software offline* and **stop all traffic**. The device then drops to deep sleep (~15–30 µA, as reported upstream). Continuous heartbeats otherwise drain the battery overnight.
- Resume when any of these happens: a key or knob event, a report on the Consumer Control interface (the wake signal), a standby-exit, "device on" or power-on notice, or macOS waking. To resume, send *software online* and a heartbeat, then restart the timers.
- A device standby notice on its own does **not** require going offline: the source notes the device stays responsive in online mode.

**Reset to defaults** (sequence used upstream):
hooks mode off → audio-button system mode off → LED auto → mic noise reduction 0 → mic on → standby 300 s → sleep 3600 s → software online → heartbeat.

## macOS permissions

- **Input Monitoring** is needed to open the HID interfaces (`IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)`).
- **Accessibility** is needed only for actions that synthesize keyboard or mouse events. It isn't part of the protocol.

## Open questions

- What do hooks mode and audio-button system mode actually change?
- What are the breathing parameters, and is per-channel solid colour or brightness possible?
- How should `byte 3` be read in general?
- Is there a way to write key bindings to the device (offline remapping)? None are known.
- Does the device support more than one dongle or host?

## Source

Derived from [patrick-fu/vibekey-elements](https://github.com/patrick-fu/vibekey-elements) (MIT, © 2026 Patrick Fu) at commit `3f43b46`: `Sources/VibeKeyCore/{VibeKeyCore,VibeKeyProtocol,HIDManager}.swift` and `Tests/VibeKeyCoreTests/`. This spec describes the protocol in our own words. If we reuse any code from that project, keep its copyright notice.
