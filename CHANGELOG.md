# Changelog

All notable changes to EggControl are documented in this file.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and [Semantic Versioning](https://semver.org/).

## [1.0.1] - 2026-12-30

### Changed

- Polished localization phrasing across Russian, German, Spanish, French, Japanese, and Simplified Chinese (natural `Время бездействия`, consistent polite Russian `вы` tone, unified terminology).
- Added open-source repository documentation (`CONTRIBUTING.md`, `SECURITY.md`, `CHANGELOG.md`, PR template, issue config) and a Homebrew Cask template (`packaging/homebrew/eggcontrol.rb`).

## [1.0.0] - 2026-12-30

### Added

- Native macOS menu bar battery monitor and configurator for Endgame Gear 4K wireless mice (Swift + SwiftUI + IOKit, zero external dependencies).
- Menu bar popover with live battery percentage, voltage, charging detection over USB, firmware versions, segmented polling rate picker (`1K / 2K / 4K / 1K Eco / 125`), CPI stage selector, and quick sensor toggles.
- Native 4-tab Settings window (`NSToolbar` preference style, grouped `Form`s, dynamic per-tab height fitting):
  - **Sensor:** 1–4 CPI stages (independent X/Y), polling rate, LOD, Motion Sync, Angle Snapping, Ripple Control, Glass Mode, Force Max Sensor FPS, Sensor Angle Tuning (`-127°…+127°` on gen 2), Disable LED on Lift-Off.
  - **Buttons & Filters:** read-only mapping overview for all 8 buttons, global Slamclick / Multiclick (or Jitter on v1), per-button click filters (`0–25 ms`, `GX Safe`, `GX Speed`).
  - **Power:** Quick Profiles (`Office 1000 Hz Eco` / `125 Hz Max Battery` one-click apply, `Factory Defaults` / `FPS` / `MOBA` / `Drawing` draft presets), Power Saving and Deep Sleep timers, low battery macOS notifications.
  - **Device:** device info, poll interval, launch at login (`SMAppService`), language selector, JSON backup export/import (PID-checked), dongle pairing (`0x70` / `0x71` / `0x72`), guarded factory reset (`0x13` with auto-backup and double confirmation), diagnostics copy, Web Configurator link.
- Localized `ⓘ` explanation popovers and hover tooltips for every setting across 7 languages (`en`, `ru`, `de`, `es`, `fr`, `ja`, `zh-Hans`) plus `System (Auto)`.
- CLI modes (`--self-test`, `--probe`), CI workflow, Release workflow (universal binary + SHA256), SwiftLint, ShellCheck, CodeRabbit, Copilot instructions, and Dependabot.

### Fixed

- Fixed inverted `Disable LED on Lift-Off` (`blob[0x08]`) polarity to match the official v1.02 Windows tool (`0x00` = disabled, `0x01` = enabled).
- Wired USB mode (`0x1982`) now displays `Charging` until 100% and shows the stored wireless polling rate read-only.
- Prevented `NSHostingController` from shrinking the Settings window below full content height on launch.
