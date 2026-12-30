# EggControl — Copilot Instructions

Native macOS (Swift/SwiftUI, AppKit, IOKit) menu bar battery monitor and configurator for **Endgame Gear 4K wireless mice** (`VID 0x3367`).

## Architecture
- `Sources/EggProtocol.swift`: pure protocol constants, models, presets, backup schema, report normalization, encoders/decoders, read-back verifier.
- `Sources/HIDReader.swift`: thread-safe IOKit HID transport (`UsagePage 0xFF01 / Usage 0x0002` only).
- `Sources/L10n.swift`: zero-dependency localization (`system`, `en`, `ru`, `de`, `es`, `fr`, `ja`, `zh-Hans`).
- `Sources/AppState.swift`: `@MainActor ObservableObject` managing polling, backups, import/export, notifications, login item, diagnostics, and manual update check.
- `Sources/Views.swift`: SwiftUI popover and 6-tab `NSToolbar` settings window (`General`, `Sensor`, `Buttons & Filters`, `Power`, `Device`, `About`).
- `Sources/main.swift`: `AppDelegate`, `NSPopover` dynamic sizing, window height fitting, `--self-test`, `--probe`.

## Non-Negotiable Safety Rules
1. Never open pointer interface (`UsagePage 0x01 / Usage 0x02`); only open `UsagePage 0xFF01 / Usage 0x0002`.
2. Never add bootloader flashing, firmware updates, or button remapping (`0x16`) UI without explicit hardware verification.
3. Hardware factory reset (`0x13`) must require `verifiedWrite == true`, a fail-closed JSON backup, and double confirmation.
4. Every write (`0x14`/`0x15`) must: re-verify model identity (`0x0E` with `VID == 0x3367`), read fresh `0x12` blob, write a JSON+hex backup to Application Support, send only changed blocks, keep `unk7` (and `angleTuneRaw` on gen 1) pass-through, and read back `0x12` to verify.
5. `blob[0x08]` (`ledLiftoff`) is inverted in firmware (`0x00` = disabled on lift-off, `0x01` = enabled). Keep raw wire semantics in `MouseConfig` and invert only in UI/presets.
6. Keep `0xA1` reports strictly **64 bytes** (`Report Count = 63` + 1-byte Report ID).
7. On wireless dongles, send `Probe 0x0F` before querying and read `0xB4` twice to avoid stale `0x08` buffers.
8. Never ignore `0x08`/`0x11` asleep status — do not show stale battery bytes.
9. Never bypass macOS TCC (`Input Monitoring`); detect `kIOReturnNotPermitted` and guide the user.
10. Do not use `@State` in SwiftUI views (`swiftc` CLI build lacks `SwiftUIMacros`).
11. `Check for Updates` must use `HEAD github.com/.../releases/latest` (redirect `Location`), not `api.github.com`.
12. Keep all code, comments, docs, and commits in English; keep all `L10n` language tables in exact key parity with `english`.

## Verification Commands
- `./build.sh` (builds with `-warnings-as-errors` and runs `--self-test`)
- `make audit` (`shellcheck`, `actionlint`, `swiftlint lint --strict`, build + self-tests)
