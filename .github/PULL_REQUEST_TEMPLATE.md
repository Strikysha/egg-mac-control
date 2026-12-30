## Summary

- What changed and why?

## Type of Change

- [ ] Bug fix
- [ ] New feature
- [ ] Localization
- [ ] Documentation / tooling
- [ ] Hardware PID / protocol support

## Safety & Verification

- [ ] `make audit` passes (ShellCheck, SwiftLint, build, `--self-test`)
- [ ] Does **not** open pointer HID interface (`0x01 / 0x02`) or add firmware flashing / button remapping (`0x16`)
- [ ] Write paths preserve fail-closed JSON backups and read-back verification
- [ ] UI changes inspected in light and dark modes (no truncation or unwanted scrollbars)
- [ ] Hardware tested? Model / USB PID / FW: `...` (or `N/A — UI/docs only`)
