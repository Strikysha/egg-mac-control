# EggControl — Copilot Instructions

Native macOS (Swift/SwiftUI, AppKit, IOKit) menu bar battery monitor and configurator for **Endgame Gear 4K wireless mice** (`VID 0x3367`).

## Architecture
- `Sources/EggProtocol.swift`: pure protocol constants, models, report normalization, encoders/decoders, read-back verifier.
- `Sources/HIDReader.swift`: thread-safe IOKit HID transport (`UsagePage 0xFF01 / Usage 0x0002` only).
- `Sources/L10n.swift`: zero-dependency localization (`system`, `en`, `ru`, `de`, `es`, `fr`, `ja`, `zh-Hans`).
- `Sources/AppState.swift`: `@MainActor ObservableObject` managing polling, backups, notifications, login item, diagnostics.
- `Sources/Views.swift`: SwiftUI popover and 4-tab settings window.
- `Sources/main.swift`: `AppDelegate`, `NSPopover` dynamic sizing, `--self-test`, `--probe`.

## Non-Negotiable Safety Rules
1. Never open pointer interface (`UsagePage 0x01 / Usage 0x02`); only open `UsagePage 0xFF01 / Usage 0x0002`.
2. Never add bootloader flashing, firmware updates, factory reset (`0x13`), or button remapping (`0x16`) without explicit hardware verification.
3. Every write must: re-verify model identity (`0x0E` with `VID == 0x3367`), read fresh `0x12` blob, write a JSON+hex backup to Application Support, send only changed blocks (`0x14`/`0x15`), keep `unk7` and `angleTuneRaw` pass-through, and read back `0x12` to verify.
4. Keep `0xA1` reports strictly **64 bytes** (`Report Count = 63` + 1-byte Report ID).
5. On wireless dongles, send `Probe 0x0F` before querying and read `0xB4` twice to avoid stale `0x08` buffers.
6. Never ignore `0x08`/`0x11` asleep status — do not show stale battery bytes.
7. Never bypass macOS TCC (`Input Monitoring`); detect `kIOReturnNotPermitted` and guide the user.
8. Keep all code, comments, docs, and commits in English; keep all `L10n` language tables in exact key parity with `english`.

## Verification Commands
- `./build.sh` (builds with `-warnings-as-errors` and runs `--self-test`)
- `make lint` (`shellcheck`, `actionlint`, `swiftlint` if installed)
