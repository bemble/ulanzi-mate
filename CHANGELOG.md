# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- Menu-bar app that shows whether a Ulanzi VibeKey or D100H is connected, updated live.
- Input Monitoring permission notice with a shortcut to grant access.
- VibeKey status in the menu: on or off, battery level, charging, with firmware and serial number in an info tooltip. The VibeKey's keys and knob keep their factory behavior.
- Status dots in the menu bar, one per device seen before: gray when disconnected or off, red at 10 % battery or less, orange at 20 % or less, yellow at 30 % or less, green otherwise. The same dot starts each row in the menu.
- D100H battery level, firmware and serial number, read over Bluetooth (asks for the Bluetooth permission only once a D100H has been seen).
- The app stops all traffic to the VibeKey while it's idle or the Mac sleeps, so it doesn't drain the battery.
