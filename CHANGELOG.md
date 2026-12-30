# Changelog

All notable changes to EggControl are documented in this file.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and [Semantic Versioning](https://semver.org/).

## [1.0.0] - 2026-12-30

### Added

- Native macOS menu bar battery monitor and configurator for Endgame Gear 4K wireless mice (Swift + SwiftUI + IOKit, zero external dependencies).
- Menu bar popover with live battery percentage, voltage, charging detection over USB, firmware versions, segmented polling rate picker (`1K / 2K / 4K / 1K Eco / 125`), CPI stage selector, and quick sensor toggles.
- Native 6-tab Settings window (`NSToolbar` preference style, grouped `Form`s, dynamic per-tab height fitting, scrollbar suppression, fixed inline footer status):
  - **General:** app language selector, background poll interval, launch at login (`SMAppService`), macOS low battery notifications, and Input Monitoring access.
  - **Sensor:** 1–4 CPI stages (independent X/Y, 10 CPI steps on gen 2 / 50 on gen 1), polling rate, LOD, Motion Sync, Angle Snapping, Ripple Control, Glass Mode, Force Max Sensor FPS, Sensor Angle Tuning (`-127°…+127°` on gen 2), Disable LED on Lift-Off.
  - **Buttons & Filters:** read-only mapping overview for all 8 buttons, global Slamclick / Multiclick (or Jitter on v1), per-button click filters (`0–25 ms`, `GX Safe`, `GX Speed`).
  - **Power:** Quick Profiles (`Office 1000 Hz Eco` / `125 Hz Max Battery` one-click apply, `Factory Defaults` / `FPS` / `MOBA` / `Drawing` draft presets), Power Saving and Deep Sleep timers.
  - **Device:** device info, PID/gen-checked JSON backup export/import, dongle pairing (`0x70` / `0x71` / `0x72`, restricted to dongles), guarded factory reset (`0x13` with auto-backup and double confirmation), diagnostics copy, Web Configurator link.
  - **About:** app icon, version/build, manual `Check for Updates` (`releases/latest` redirect check on click only), repository/releases/issues links, and GitHub Sponsors link.
- Experimental **read-only** support for wired 8K models sharing the `0xFF01` / 1024B read layout: `XM2 8k v2` (`0x1980`), `OP1 8k v2` (`0x1978`), `XM2 8k` (`0x1966`), and `OP1 8k` (`0x1964`).
- Localized `ⓘ` explanation popovers and hover tooltips for every setting across **9 languages** (`Deutsch`, `English`, `Español`, `Français`, `Polski`, `Русский`, `한국어`, `日本語`, `中文 (简体)`) plus `System (Auto)`.
- Safety & reliability: automatic JSON backups (`0o700` dir, `0o600` files, symlink refusal) before every write, read-back verification, `stateEpoch` guard against stale polls overwriting writes, sleep/wake observers, confirm-on-reload when unsaved edits exist, and preserved drafts across sleep/brief disconnects.
- Correct `Disable LED on Lift-Off` (`blob[0x08]`) polarity matching the official v1.02 Windows tool (`0x00` = disabled, `0x01` = enabled).
- Wired USB mode (`0x1982`) displays `Charging` until 100% and shows the stored wireless polling rate read-only.
- Zero telemetry: the only outbound request is a user-initiated `HEAD` check against GitHub Releases.
- Homebrew Cask (`strikysha/tap/eggcontrol`) with `livecheck`, `uninstall quit:`, safer `xattr -d com.apple.quarantine` caveat, and complete `zap` cleanup.
- Open-source docs, CLI modes (`--self-test` 60/60, `--probe`), GitHub Actions CI, CodeQL, OpenSSF Scorecard, SwiftLint, ShellCheck, CodeRabbit, and Dependabot.
