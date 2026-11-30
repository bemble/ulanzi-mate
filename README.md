# Ulanzi Mate

A lightweight, native macOS companion app for Ulanzi controllers.

> **Early development.** Ulanzi Mate shows which devices are connected and, for the VibeKey, its battery level. Your keys and knob keep working exactly as before. Customizing them comes next.

## Supported devices

| Device | Connection |
| --- | --- |
| Ulanzi VibeKey (AU05) | USB dongle |
| Ulanzi D100H Dial | Bluetooth |

## Install

There is no release yet. A Homebrew cask (`brew install --cask ulanzi-mate`) is planned.

To build and run from source (macOS 15 or later):

```sh
make bootstrap   # installs SwiftFormat and SwiftLint (needs Xcode)
make run         # builds "Ulanzi Mate.app" and opens it
```

Ulanzi Mate lives in the menu bar (look for the dial icon); it has no Dock icon. Next to the icon, one dot per device shows its state: gray when disconnected or off, then green, yellow, orange or red as the battery runs down.

## Permissions

Ulanzi Mate asks for **Input Monitoring** so it can read your Ulanzi devices. Grant it from the menu, or in *System Settings → Privacy & Security → Input Monitoring*.

## More

- How the project works: [AGENT.md](AGENT.md)
- Specs, plans and decisions: [docs/](docs/)

Ulanzi Mate is an independent project and isn't affiliated with Ulanzi. Released under the [MIT License](LICENSE).
