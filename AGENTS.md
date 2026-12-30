# EggControl — Agent Guide

Native macOS (Swift, SwiftUI, AppKit, IOKit) menu bar battery monitor and configurator for **Endgame Gear 4K wireless mice** (`VID 0x3367`). Zero external dependencies.

## Layout

| Path | Responsibility |
| --- | --- |
| `Sources/EggProtocol.swift` | Protocol constants, models, presets, backup schema, encoders/decoders, read-back verifier |
| `Sources/HIDReader.swift` | Thread-safe IOKit HID transport (`UsagePage 0xFF01 / Usage 0x0002` only) |
| `Sources/AppState.swift` | `@MainActor ObservableObject` state, polling, backup import/export, alerts, manual update check |
| `Sources/Views.swift` | Popover and 6-tab `NSToolbar` preference window (`General`, `Sensor`, `Buttons & Filters`, `Power`, `Device`, `About`) |
| `Sources/L10n.swift` | Localization tables (`system`, `en`, `ru`, `de`, `es`, `fr`, `ja`, `zh-Hans`) |
| `Sources/main.swift` | `AppDelegate`, toolbar delegate, dynamic window height fitting, `--self-test`, `--probe` |
| `packaging/homebrew/eggcontrol.rb` | Mirror of `Casks/eggcontrol.rb` in `Strikysha/homebrew-tap` |

## Safety Rules (Non-Negotiable)

1. Open **only** `UsagePage 0xFF01 / Usage 0x0002`; never open pointer interface (`0x01 / 0x02`).
2. Never add firmware flashing, bootloader access, or button remapping UI (`0x16`).
3. Every write (`0x14`/`0x15`) must: re-verify identity (`0x0E` with `VID == 0x3367`), read fresh `0x12` blob, write a fail-closed JSON+hex backup, send only changed blocks, keep `unk7` (and `angleTuneRaw` on gen 1) pass-through, and read back `0x12` to verify.
4. Hardware factory reset (`0x13`) requires `verifiedWrite == true`, a fail-closed JSON backup, and double confirmation.
5. `blob[0x08]` (`ledLiftoff`) is **inverted** in official v1.02 firmware (`0x00` = LED disabled on lift-off, `0x01` = LED enabled). Keep the model field equal to the raw wire byte for JSON backup compatibility and invert only in UI/presets.
6. Wired USB (`0x1982`) ignores polling-rate writes and preserves the stored wireless rate; show `Charging` until 100%.
7. Never bypass macOS TCC (`Input Monitoring`); detect `kIOReturnNotPermitted` and guide the user.
8. `Check for Updates` uses `HEAD https://github.com/Strikysha/egg-mac-control/releases/latest` (redirect `Location`), never `api.github.com` (60/hr IP rate limit).

## Build Quirks

- Compiled directly via `swiftc` (`build.sh`): **do not use `@State`** in SwiftUI views (no `SwiftUIMacros` plugin); store state on `AppState`.
- Keep top-level code inside `Sources/main.swift`.
- Keep `Sources/L10n.swift` tables in exact key parity with `english` (enforced by `--self-test`).
- All code, comments, docs, and commits are in English (Conventional Commits).
- Sign local builds with the persistent local cert (auto-detected by `build.sh`) so TCC `Input Monitoring` survives rebuilds; ad-hoc sign public releases (`--options runtime --sign -`).

## Verification & Release

- `make audit` — runs `shellcheck`, `actionlint`, `swiftlint lint --strict`, builds `EggControl.app`, runs `--self-test`.
- `make install` — builds, tests, and installs to `/Applications/EggControl.app`.
- After a public release zip changes, update both `packaging/homebrew/eggcontrol.rb` and `Strikysha/homebrew-tap`'s `Casks/eggcontrol.rb` with the new SHA256.
