# Contributing to EggControl

Thanks for helping improve EggControl! This project is intentionally small, dependency-free (Swift + SwiftUI + IOKit), and safety-first.

## Local Setup

Requirements:

- macOS 14+ (Sonoma or newer)
- Xcode or Xcode Command Line Tools (`swiftc`)
- Optional linters: `shellcheck`, `actionlint`, `swiftlint`

```bash
git clone https://github.com/Strikysha/egg-mac-control.git
cd egg-mac-control
make audit          # runs linters, builds EggControl.app, and runs self-tests
make install        # installs to /Applications/EggControl.app
```

> **Tip:** To keep macOS Input Monitoring permission across local rebuilds, create a self-signed code-signing certificate in your login keychain and pass `EGG_SIGN_IDENTITY="Your Cert Name" make install`.

## Repository Layout

| Path | Purpose |
| --- | --- |
| `Sources/EggProtocol.swift` | Protocol constants, config codec, presets, backup schema |
| `Sources/HIDReader.swift` | Safe IOKit HID reader/writer (`0xFF01 / 0x0002` only) |
| `Sources/AppState.swift` | `@MainActor` app state, polling, backup import/export, alerts |
| `Sources/Views.swift` | Menu bar popover and native macOS Settings window |
| `Sources/L10n.swift` | Localization tables (`en`, `ru`, `de`, `es`, `fr`, `ja`, `zh-Hans`) |
| `Sources/main.swift` | App delegate, `NSToolbar`, `--self-test`, `--probe` |
| `scripts/generate_icon.swift` | Generates `AppIcon.icns` |
| `packaging/homebrew/eggcontrol.rb` | Homebrew Cask template for a personal tap |

## Safety Rules for PRs

- **Never** open pointer (`0x01 / 0x02`) HID interfaces.
- **Never** add firmware flashing, bootloader access, or unverified button remapping (`0x16`).
- **Keep fail-closed backups:** any destructive or write operation (`0x13`, `0x14`, `0x15`) must read fresh state and save a JSON backup first.
- Keep `Sources/EggProtocol.swift` free of UI logic and `Sources/L10n.swift` in exact key parity across all languages (enforced by `--self-test`).
- Do **not** use `@State` in SwiftUI views — the CLI `swiftc` build runs without the `SwiftUIMacros` plugin, so state lives on `AppState`.

## Common Contributions

### Adding or Improving a Translation

1. Edit `Sources/L10n.swift` (keep exact key parity across all language dictionaries).
2. Run `make test` to verify key parity passes.
3. Prefer natural macOS system phrasing over literal translations (no trailing colons on grouped `Form` row labels).

### Adding Support for Another 4K Model

1. Run `/Applications/EggControl.app/Contents/MacOS/EggControl --probe` and attach the output to a **Hardware compatibility report** issue.
2. Add new PIDs as **read-only** (`verifiedWrite: false`) until real hardware read-back verification confirms every write byte.

## Pull Request Checklist

- [ ] Code, comments, docs, and commit messages are in English (Conventional Commits).
- [ ] `make audit` passes with zero SwiftLint / ShellCheck warnings.
- [ ] UI changes were checked in both light and dark modes without scrollbars or truncation.
- [ ] `README.md` / `CHANGELOG.md` updated if user-facing behavior changed.
