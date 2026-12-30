# EggControl

[![CI](https://github.com/Strikysha/egg-mac-control/actions/workflows/ci.yml/badge.svg)](https://github.com/Strikysha/egg-mac-control/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/Strikysha/egg-mac-control)](https://github.com/Strikysha/egg-mac-control/releases)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/Strikysha/egg-mac-control/badge)](https://scorecard.dev/viewer/?uri=github.com/Strikysha/egg-mac-control)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue)](https://github.com/Strikysha/egg-mac-control)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

Native macOS menu bar battery monitor and configurator for **Endgame Gear 4K wireless mice** (Swift + SwiftUI + IOKit, zero external dependencies).

> **Disclaimer:** EggControl is an independent, unofficial open-source project and is not affiliated with or endorsed by Endgame Gear / Pro Gamersware GmbH.

## Screenshots

| Menu Bar Popover | Settings (Sensor) | Settings (Power & Presets) |
| --- | --- | --- |
| ![EggControl menu bar popover](docs/images/popover.png) | ![EggControl Sensor settings](docs/images/settings-sensor.png) | ![EggControl Power and presets settings](docs/images/settings-power.png) |

## Features

- **Menu bar popover:** live battery percentage, voltage (`V`), color-coded bar, connection badge (`2.4 GHz` / `Wired ⚡` / `Asleep`), mouse & dongle firmware versions, one-click **Polling Rate** (`1K / 2K / 4K / 1K Eco / 125`), **CPI stage** selector (`1–4`), `Motion Sync`, `Glass Mode`, `Angle Snap`, and `Ripple`.
- **6-tab native macOS Settings window** (`NSToolbar` preference tabs, grouped `Form`s, localized `ⓘ` explanations for every setting):
  - **General** — app language, background polling interval, launch at login, low battery notifications, and Input Monitoring access
  - **Sensor:** 1–4 CPI stages (independent X/Y, 10 CPI step on v2 / 50 on v1), polling rate, LOD (`0.7–1.7 mm`, or `1.0 / 2.0 mm` in Glass Mode), Motion Sync, Angle Snapping, Ripple Control, Glass Mode, Force Max Sensor FPS, Sensor Angle Tuning (`-127°…+127°` on v2), Disable LED on Lift-Off (matched to official v1.02 inverted polarity: `0x00` = disabled, `0x01` = enabled).
  - **Buttons & Filters:** view all 8 button mappings, toggle global `Slamclick` / `Multiclick` (or `Motion Jitter` on v1), configure per-button click filters (`0–25 ms`, `GX Safe`, `GX Speed`) for buttons 1–5.
  - **Power:** Quick Profiles (`Office 1000 Hz Eco` / `125 Hz Max Battery` one-click apply, plus `Factory Defaults` / `FPS` / `MOBA` / `Drawing` draft presets), Power Saving timer (`1–120 min` / off), Deep Sleep timer (`1–120 min` / off), low battery macOS notification threshold (`10–30%`).
  - **Device:** model, VID:PID, firmware versions, Input Monitoring status, background poll interval (`30 s – 5 min`), launch at login (`SMAppService`), language selector, JSON backup export/import (PID-checked, preserves button mappings), dongle pairing (`0x70` / `0x71` / `0x72`), guarded factory reset (`0x13` with auto-backup and double confirmation), diagnostics copy, link to Web Configurator.
  - **About:** app icon, version/build, manual `Check for Updates` (`github.com/.../releases/latest` redirect, no API rate limit), repository/releases/issues links, and GitHub Sponsors link.
- **Built-in languages:** System (Auto), Deutsch, English, Español, Français, Polski, Русский, 한국어, 日本語, 中文 (简体).

## Hardware Compatibility

| Model | USB PID | Generation | Status |
| --- | --- | --- | --- |
| XM2w 4k v2 (HS Dongle) | `0x3367:0x1970` | gen 2 | Tested on real hardware (read + `0x14`/`0x15` write verified, FW `1.07` / dongle `1.01`) |
| XM2w 4k v2 (wired) | `0x3367:0x1982` | gen 2 | Tested on real hardware (charging status + FW `1.07` verified; shows `Charging` until 100%, matching official tool) |
| XM2w 4k v2 (wired variant) | `0x3367:0x1981` | gen 2 | Implemented (untested on hardware) |
| OP1w 4k v2 | `0x3367:0x1984` | gen 2 | Implemented (untested on hardware) |
| OP1w 4k v2 (variant) | `0x3367:0x1983` | gen 2 | Read-only (unverified) |
| XM2w 4k (v1) | `0x3367:0x1968` | gen 1 | Implemented (untested on hardware) |
| XM2w 4k v1 (variant) | `0x3367:0x1967` | gen 1 | Read-only (unverified) |
| OP1w 4k (v1) | `0x3367:0x1972` | gen 1 | Implemented (untested on hardware) |
| OP1w 4k v1 (variant) | `0x3367:0x1971` | gen 1 | Read-only (unverified) |
| Alternate 4K dongle | `0x3367:0x1969` | — | Implemented (untested on hardware) |
| XM2 8k v2 (wired) | `0x3367:0x1980` | gen 2 | Experimental read-only (`0x11` write disabled) |
| OP1 8k v2 (wired) | `0x3367:0x1978` | gen 2 | Experimental read-only (`0x11` write disabled) |
| XM2 8k (wired) | `0x3367:0x1966` | gen 1 | Experimental read-only (`0x11` write disabled) |
| OP1 8k (wired) | `0x3367:0x1964` | gen 1 | Experimental read-only (`0x11` write disabled) |

**Unsupported (different protocols):** XM2we / OP1we (2020 17-byte EEPROM, `0xFF02`), XM1 / XM1r / OP1 / OP1 RGB (`0xFFA1`).

If you test another 4K model, please open a [Hardware compatibility report](https://github.com/Strikysha/egg-mac-control/issues/new/choose) with `EggControl --probe` output.

## Safety Design

- Opens **only** the vendor HID collection (`UsagePage 0xFF01 / Usage 0x0002`); never opens the pointer interface (`0x01 / 0x02`).
- Strictly **no** firmware flashing, bootloader access, or button remapping (`0x16`).
- Hardware factory reset (`0x13`) requires a `verifiedWrite` model, a mandatory fail-closed JSON backup, and double confirmation.
- Before every write:
  1. Verifies mouse identity (`0x0E` with `VID == 0x3367` stale-buffer guard) and write-verified flag.
  2. Reads a fresh `0x12` 1024-byte configuration blob.
  3. Saves a timestamped JSON + raw hex backup to `~/Library/Application Support/EggControl/backups/`.
  4. Sends **only** changed blocks (`0x14` sensor / `0x15` power; both if `Glass Mode` changes), preserving unknown bytes (`unk7`, and `angleTuneRaw` on gen 1) verbatim.
  5. Re-reads `0x12` and verifies every modified field.
- Ignores stale dongle buffers when the mouse is asleep (`0x08` / `0x11`).

## Install

### Option 1: Homebrew Tap (recommended)

```bash
brew install --cask strikysha/tap/eggcontrol
```

(Or add the tap explicitly: `brew tap strikysha/tap && brew install --cask eggcontrol`.)

Automatically verifies SHA256 and supports clean upgrades (`brew upgrade --cask eggcontrol`). The Cask lives in [`Strikysha/homebrew-tap`](https://github.com/Strikysha/homebrew-tap) (mirrored in [packaging/homebrew/eggcontrol.rb](packaging/homebrew/eggcontrol.rb)).

> Official `homebrew-cask` requires Apple notarization; a personal tap is the recommended Homebrew distribution path for ad-hoc signed releases.

### Option 2: Pre-built Release

Download `EggControl-vX.Y.Z-universal.zip` (and optional `.sha256`) from [GitHub Releases](https://github.com/Strikysha/egg-mac-control/releases), unzip, and move `EggControl.app` into `/Applications`.

```bash
shasum -a 256 -c EggControl-vX.Y.Z-universal.zip.sha256
```

### Option 3: Build from Source

Requires macOS 14+ and Xcode Command Line Tools (`swiftc`).

```bash
git clone https://github.com/Strikysha/egg-mac-control.git
cd egg-mac-control
make install        # builds, runs self-tests, installs /Applications/EggControl.app
open /Applications/EggControl.app
```

Universal binary (`arm64` + `x86_64`):

```bash
make universal
```

## macOS Input Monitoring Permission

The dongle's vendor configuration interface (`iface=1`) shares a composite HID descriptor with a keyboard collection (`0x01 / 0x06`), so macOS requires manual approval once:

**System Settings → Privacy & Security → Input Monitoring → EggControl**

For local rebuilds without losing the TCC grant, sign with a persistent self-signed certificate in your login keychain:

```bash
EGG_SIGN_IDENTITY="Your Local Signing Cert" make install
```

> **Note for pre-built GitHub Releases:** Release zips are ad-hoc signed (not Apple-notarized). On first launch, either right-click → **Open**, or run `xattr -cr /Applications/EggControl.app` only if you trust the build, and re-confirm Input Monitoring after upgrading.

## CLI Modes & Checks

```bash
/Applications/EggControl.app/Contents/MacOS/EggControl --self-test
/Applications/EggControl.app/Contents/MacOS/EggControl --probe
make audit          # shellcheck, actionlint, swiftlint (if installed), build + self-tests
```

## Uninstall

```bash
rm -rf /Applications/EggControl.app
rm -rf ~/Library/Application\ Support/EggControl
```

## Contributing & Security

- See [CONTRIBUTING.md](CONTRIBUTING.md) for architecture notes, safety rules, translation parity checks, and PR workflow.
- See [SECURITY.md](SECURITY.md) for the HID threat model, checksum verification, and private vulnerability reporting.
- See [CHANGELOG.md](CHANGELOG.md) for release history.

## Credits & References

- [Janlhin/Endgame_Gear_Web_Configurator](https://github.com/Janlhin/Endgame_Gear_Web_Configurator) — 4K protocol documentation, blob offsets, and safety practices.
- [stuffz/mouse-battery-monitor](https://github.com/stuffz/mouse-battery-monitor) — wireless probe sequence and stale-buffer handling.
- [johanneszab/vole](https://github.com/johanneszab/vole) — pioneering open-source Endgame Gear reverse engineering.

## License

[MIT](LICENSE)
