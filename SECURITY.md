# Security Policy

## Scope & Threat Model

EggControl talks locally to Endgame Gear 4K wireless mice over USB HID. It has:

- **No** background network calls, analytics, or telemetry (the optional `Check for Updates` button in `About` sends a single `HEAD` request to `github.com/.../releases/latest` only when clicked).
- **No** firmware flashing or bootloader commands.
- **No** access to mouse pointer interfaces (`UsagePage 0x01 / Usage 0x02`) — it opens **only** the vendor configuration collection (`0xFF01 / 0x0002`).
- **Mandatory fail-closed backups** before every configuration write (`0x14` / `0x15`) or hardware factory reset (`0x13`).

### Why macOS Asks for Input Monitoring

The Endgame Gear composite vendor interface (`iface=1`) shares a HID descriptor with a keyboard collection (`0x01 / 0x06`), so macOS requires explicit user approval under **System Settings → Privacy & Security → Input Monitoring**. EggControl only sends and reads feature reports (`0xA1` / `0xA0`) for battery and configuration.

## Verifying Downloads

Every GitHub Release includes a `.sha256` checksum file:

```bash
shasum -a 256 -c EggControl-vX.Y.Z-universal.zip.sha256
```

Pre-built release zips are currently ad-hoc signed (not Apple-notarized). Build from source with `make install` if you prefer inspecting and signing the binary yourself.

## Reporting a Vulnerability

If you discover a security or safety issue (for example, a dangerous HID write path or unsafe file handling), please **do not** post exploit details publicly. Use GitHub's **Security → Report a vulnerability** (private security advisory) on this repository:

<https://github.com/Strikysha/egg-mac-control/security/advisories/new>

Include the app version, macOS version, mouse/dongle PID, and steps to reproduce.
