import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSToolbarDelegate, NSWindowDelegate {
    private let state = AppState()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var popoverHosting: NSHostingController<PopoverView>?
    private var settingsWindow: NSWindow?
    private var settingsToolbar: NSToolbar?
    private var lastFittedTab: Int = -1
    private var fitGeneration: Int = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        let hosting = NSHostingController(rootView: PopoverView(state: state))
        hosting.sizingOptions = .preferredContentSize
        popoverHosting = hosting

        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = hosting

        if let button = statusItem.button {
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        state.onStatusAppearanceChanged = { [weak self] in
            self?.updateStatusButton()
            self?.syncPopoverSize()
            self?.refreshSettingsChrome()
        }
        state.onOpenSettingsRequested = { [weak self] in
            self?.popover.performClose(nil)
            self?.openSettingsWindow()
        }

        updateStatusButton()
        state.start()
    }

    private func syncPopoverSize() {
        guard let hosting = popoverHosting else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.popover.isShown else { return }
            hosting.view.layoutSubtreeIfNeeded()
            let fit = hosting.view.fittingSize
            if fit.width > 0 && fit.height > 0 {
                self.popover.contentSize = NSSize(width: 332, height: fit.height)
            }
        }
    }

    private func updateStatusButton() {
        guard let button = statusItem.button else { return }
        if let img = NSImage(systemSymbolName: state.menuBarSymbol, accessibilityDescription: "EggControl") {
            img.isTemplate = true
            button.image = img
        }
        button.title = state.menuBarTitle
        button.toolTip = state.menuBarTooltip
        button.appearsDisabled = state.isDisconnected || state.isAsleep
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            let menu = buildContextMenu()
            statusItem.menu = menu
            button.performClick(nil)
            statusItem.menu = nil
            return
        }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            if let hosting = popoverHosting {
                hosting.view.layoutSubtreeIfNeeded()
                let fit = hosting.view.fittingSize
                if fit.height > 0 {
                    popover.contentSize = NSSize(width: 332, height: fit.height)
                }
            }
            state.refresh(includeConfig: false)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            syncPopoverSize()
        }
    }

    private func buildContextMenu() -> NSMenu {
        let menu = NSMenu()
        let refresh = NSMenuItem(title: state.t("menu.refresh"), action: #selector(menuRefresh), keyEquivalent: "r")
        refresh.target = self
        menu.addItem(refresh)

        let settings = NSMenuItem(title: state.t("menu.settings"), action: #selector(menuOpenSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: state.t("menu.quit"), action: #selector(menuQuit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        return menu
    }

    @objc private func menuRefresh() { state.refresh(includeConfig: true) }
    @objc private func menuOpenSettings() { openSettingsWindow() }
    @objc private func menuQuit() { NSApp.terminate(nil) }

    func openSettingsWindow() {
        if let w = settingsWindow {
            refreshSettingsChrome()
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            state.refresh(includeConfig: true)
            return
        }
        let defaultWidth: CGFloat = 720
        let initialTab = SettingsTab(rawValue: state.selectedSettingsTab) ?? .sensor
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: defaultWidth, height: fallbackContentHeight(for: initialTab)),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.minSize = NSSize(width: 700, height: 420)
        window.title = state.t(initialTab.titleKey)
        window.toolbarStyle = .preference
        window.delegate = self

        let toolbar = NSToolbar(identifier: "EggControlSettingsToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsUserCustomization = false
        toolbar.selectedItemIdentifier = NSToolbarItem.Identifier(initialTab.toolbarIdentifier)
        window.toolbar = toolbar
        settingsToolbar = toolbar

        let hosting = NSHostingController(rootView: SettingsWindowView(state: state))
        // Prevent NSHostingController from shrinking the NSWindow down to minSize on mount.
        hosting.sizingOptions = []
        window.contentViewController = hosting
        window.setContentSize(NSSize(width: defaultWidth, height: fallbackContentHeight(for: initialTab)))
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow = window
        lastFittedTab = initialTab.rawValue
        fitSettingsWindowHeight(for: initialTab, animated: false)
        state.refresh(includeConfig: true)
    }

    private func fallbackContentHeight(for tab: SettingsTab) -> CGFloat {
        switch tab {
        case .general: return 500
        case .sensor: return 758
        case .buttons: return 648
        case .power: return 500
        case .device: return 560
        case .about: return 470
        }
    }

    private func fitSettingsWindowHeight(for tab: SettingsTab, animated: Bool) {
        fitGeneration += 1
        let generation = fitGeneration
        let applyFit: @MainActor (Bool) -> Void = { [weak self] animate in
            guard let self, generation == self.fitGeneration,
                  let window = self.settingsWindow,
                  let contentView = window.contentView else { return }
            contentView.layoutSubtreeIfNeeded()

            var formDocHeight: CGFloat = 0
            var scrollViews: [NSScrollView] = []
            @MainActor func findFormDoc(_ view: NSView) {
                if let sv = view as? NSScrollView, let dv = sv.documentView {
                    scrollViews.append(sv)
                    dv.layoutSubtreeIfNeeded()
                    formDocHeight = max(formDocHeight, dv.frame.height)
                }
                for sub in view.subviews { findFormDoc(sub) }
            }
            findFormDoc(contentView)

            let footerHeight: CGFloat = tab.showsSaveFooter ? 53 : 0
            let measured = formDocHeight > 100
                ? (ceil(formDocHeight) + footerHeight + 16)
                : self.fallbackContentHeight(for: tab)

            let chromeHeight = window.frame.height - window.contentLayoutRect.height
            let maxContentHeight: CGFloat
            if let screen = window.screen ?? NSScreen.main {
                maxContentHeight = max(420, screen.visibleFrame.height - chromeHeight - 24)
            } else {
                maxContentHeight = 820
            }
            let overflows = measured > maxContentHeight
            for sv in scrollViews {
                sv.hasHorizontalScroller = false
                sv.horizontalScroller?.isHidden = true
                sv.hasVerticalScroller = overflows
                sv.verticalScroller?.isHidden = !overflows
            }
            let targetContentHeight = min(max(420, measured), maxContentHeight)
            let targetWidth = max(700, window.contentLayoutRect.width)

            var frame = window.frame
            let targetFrameHeight = targetContentHeight + chromeHeight
            let deltaH = targetFrameHeight - frame.height
            guard abs(deltaH) > 2 || abs(targetWidth - window.contentLayoutRect.width) > 2 else { return }
            // Keep the window's top edge anchored when switching tabs.
            frame.origin.y -= deltaH
            frame.size.height = targetFrameHeight
            frame.size.width = max(700, frame.size.width)
            window.setFrame(frame, display: true, animate: animate)
        }
        DispatchQueue.main.async { applyFit(animated) }
        // Re-measure after SwiftUI commits dynamic banner/tab layout changes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { applyFit(false) }
    }

    private func refreshSettingsChrome() {
        guard let window = settingsWindow else { return }
        let tab = SettingsTab(rawValue: state.selectedSettingsTab) ?? .sensor
        window.title = state.t(tab.titleKey)
        if let toolbar = settingsToolbar {
            toolbar.selectedItemIdentifier = NSToolbarItem.Identifier(tab.toolbarIdentifier)
            for item in toolbar.items {
                if let matched = SettingsTab.allCases.first(where: { $0.toolbarIdentifier == item.itemIdentifier.rawValue }) {
                    item.label = state.t(matched.titleKey)
                }
            }
        }
        if lastFittedTab != tab.rawValue {
            lastFittedTab = tab.rawValue
            fitSettingsWindowHeight(for: tab, animated: true)
        }
    }

    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === settingsWindow {
            lastFittedTab = -1
        }
    }

    @objc private func toolbarTabClicked(_ sender: NSToolbarItem) {
        if let tab = SettingsTab.allCases.first(where: { $0.toolbarIdentifier == sender.itemIdentifier.rawValue }) {
            state.selectedSettingsTab = tab.rawValue
            refreshSettingsChrome()
        }
    }

    nonisolated func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SettingsTab.allCases.map { NSToolbarItem.Identifier($0.toolbarIdentifier) }
    }

    nonisolated func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    nonisolated func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    nonisolated func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let tab = SettingsTab.allCases.first(where: { $0.toolbarIdentifier == itemIdentifier.rawValue }) else {
            return nil
        }
        return MainActor.assumeIsolated {
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            item.label = state.t(tab.titleKey)
            item.image = NSImage(systemSymbolName: tab.icon, accessibilityDescription: state.t(tab.titleKey))
            item.target = self
            item.action = #selector(toolbarTabClicked(_:))
            return item
        }
    }
}

// MARK: - CLI Modes

private func runSelfTest() -> Int32 {
    var passed = 0
    func expect(_ cond: @autoclosure () -> Bool, _ msg: String) {
        if !cond() {
            fputs("FAIL: \(msg)\n", stderr)
            exit(1)
        }
        passed += 1
    }

    // 1. Battery decode (64B OK, zero-padded 65B, stripped 63B, sleep 0x08, busy 0x03, bounds)
    var okBat = [UInt8](repeating: 0, count: 64)
    okBat[0] = 0xA1; okBat[1] = 0x01; okBat[16] = 55; okBat[17] = 0xEC; okBat[18] = 0x0E // 3820 mV
    expect(ConfigCodec.decodeBattery(okBat) == .ok(percent: 55, voltageMillivolts: 3820), "battery 64B")
    expect(ConfigCodec.decodeBattery([0x00] + okBat) == .ok(percent: 55, voltageMillivolts: 3820), "battery 65B")
    expect(ConfigCodec.decodeBattery(Array(okBat.dropFirst())) == .ok(percent: 55, voltageMillivolts: 3820), "battery 63B")

    var asleepBat = okBat; asleepBat[1] = 0x08
    expect(ConfigCodec.decodeBattery(asleepBat) == .asleep(rawStatus: 0x08), "battery sleep 0x08")

    var busyBat = okBat; busyBat[1] = 0x03
    expect(ConfigCodec.decodeBattery(busyBat) == .busy, "battery busy 0x03")

    var badVolt = okBat; badVolt[17] = 0xFF; badVolt[18] = 0xFF
    if case .invalid = ConfigCodec.decodeBattery(badVolt) {
        expect(true, "implausible voltage rejected")
    } else {
        expect(false, "implausible voltage rejected")
    }

    var zeroVolt = okBat; zeroVolt[17] = 0x00; zeroVolt[18] = 0x00
    expect(ConfigCodec.decodeBattery(zeroVolt) == .ok(percent: 55, voltageMillivolts: nil), "zero voltage stays nil")

    var badPct = okBat; badPct[16] = 150
    if case .invalid = ConfigCodec.decodeBattery(badPct) {
        expect(true, "battery >100% rejected")
    } else {
        expect(false, "battery >100% rejected")
    }

    // 2. Dongle FW (hex minor padded: 0x10 -> 1.10)
    var dfw = [UInt8](repeating: 0, count: 64)
    dfw[0] = 0xA1; dfw[1] = 0x01; dfw[16] = 1; dfw[17] = 0x10
    expect(ConfigCodec.parseDongleFW(dfw) == "1.10", "dongle FW hex minor")

    // 3. Mouse Info (0x0E) stale check + valid XM2w 4k v2 (0x1982) + unknown PID read-only
    var info = [UInt8](repeating: 0, count: 64)
    info[0] = 0xA1; info[1] = 0x01; info[16] = 0x67; info[17] = 0x33; info[18] = 0x82; info[19] = 0x19; info[22] = 1; info[23] = 0x07
    expect(ConfigCodec.parseMouseInfo(info) == .ok(mousePID: 0x1982, name: "XM2w 4k v2", gen: 2, verifiedWrite: true, mouseFW: "1.07"), "mouse info v2")
    var staleInfo = info; staleInfo[16] = 0x00; staleInfo[17] = 0x00
    expect(ConfigCodec.parseMouseInfo(staleInfo) == .asleep(0x08), "stale 0x0E rejected")
    var unkInfo = info; unkInfo[18] = 0xFF; unkInfo[19] = 0x19
    if case .ok(_, _, _, let verified, _) = ConfigCodec.parseMouseInfo(unkInfo) {
        expect(!verified, "unknown PID stays read-only")
    } else {
        expect(false, "unknown PID stays read-only")
    }
    var op18kInfo = info; op18kInfo[18] = 0x64; op18kInfo[19] = 0x19
    if case .ok(let pid, let name, let gen, let verified, _) = ConfigCodec.parseMouseInfo(op18kInfo) {
        expect(pid == 0x1964 && name.contains("OP1 8k") && gen == 1 && !verified, "OP1 8k stays read-only")
    } else {
        expect(false, "OP1 8k stays read-only")
    }

    // 4. Bulk report extraction (normal + v2 echo)
    var blob = [UInt8](repeating: 0, count: 1024)
    blob[0x01] = 0x02 // angleTune pass-through
    blob[0x03] = 10   // deepSleep 10 min
    blob[0x04] = 0x80 // powerSaving off
    blob[0x05] = 0x02 // 4000 Hz
    blob[0x06] = 0x21 // slamclick + multiclick
    blob[0x07] = 0x5A // unk7 pass-through
    blob[0x08] = 1    // ledLiftoff
    blob[0x09] = 3    // 1.0 mm
    blob[0x0A] = 0; blob[0x0B] = 1; blob[0x0C] = 1 // ripple + motionSync
    blob[0x0D] = 1; blob[0x0E] = 4 // active stage 1, 4 levels
    blob[0x23] = 0; blob[0x24] = 0x20; blob[0x25] = 0x03; blob[0x26] = 0x20; blob[0x27] = 0x03
    blob[0x28] = 1; blob[0x29] = 0x40; blob[0x2A] = 0x06; blob[0x2B] = 0xB0; blob[0x2C] = 0x04
    blob[0x3D] = 0xF0 // button 0 GX Safe
    blob[0x44] = 4    // button 1 4 ms
    blob[0x6F] = 0    // glass off

    var bulk1 = [UInt8](repeating: 0, count: 1041)
    bulk1[0] = 0xA0; bulk1[1] = 0x01
    for i in 0..<1024 { bulk1[16 + i] = blob[i] }
    expect(ConfigCodec.extractBlob(fromBulkReport: bulk1) == blob, "bulk extract normal")

    var bulk2 = [UInt8](repeating: 0, count: 1041)
    bulk2[0] = 0xA0; bulk2[1] = 0xA1; bulk2[2] = 0x01
    for i in 0..<1024 { bulk2[17 + i] = blob[i] }
    expect(ConfigCodec.extractBlob(fromBulkReport: bulk2) == blob, "bulk extract v2 echo")

    // 5. Parse & rebuild payloads (gen 2)
    guard let cfg = ConfigCodec.parseBlob(blob, gen: 2) else {
        expect(false, "parseBlob gen2")
        return 1
    }
    expect(cfg.polling == .hz4000 && cfg.motionSync && cfg.ripple && cfg.slamclick && cfg.multiclick, "parsed flags")
    expect(cfg.lodMM == 1.0 && cfg.activeStage == 1 && cfg.cpi[1].x == 1600 && cfg.cpi[1].y == 1200, "parsed CPI/LOD")
    expect(cfg.ledLiftoff == true, "raw blob[0x08]=1 maps to ledLiftoff=true (LED enabled on lift-off)")
    var disabledLedCfg = cfg
    disabledLedCfg.ledLiftoff = false
    expect(ConfigCodec.buildSensorPayload(disabledLedCfg)[1] == 0, "Disable LED on Lift-Off ON encodes p[1]=0")
    expect(ConfigCodec.buildSensorPayload(cfg)[1] == 1, "Disable LED on Lift-Off OFF encodes p[1]=1")
    expect(cfg.powerSaving.enabled == false && cfg.deepSleep.minutes == 10, "parsed timers")
    expect(cfg.buttons[0].filter == 0xF0 && cfg.buttons[1].filter == 4, "parsed button filters")

    let sensor = ConfigCodec.buildSensorPayload(cfg)
    expect(sensor.count == 28 && sensor[0] == 0x5A && sensor[5] == 0x02 && sensor[2] == 3, "sensor payload pass-through")
    let powerV2 = ConfigCodec.buildPowerPayload(cfg)
    expect(powerV2.count == 11 && powerV2[0] == 1 && powerV2[1] == 0x02 && powerV2[2] == 0x21 && powerV2[3] == 0x80 && powerV2[4] == 0xF0 && powerV2[5] == 4 && powerV2[9] == 10 && powerV2[10] == 0, "power payload gen2")

    // 6. Gen 1 power payload truncated to 10 bytes + CPI step 50
    var cfgV1 = cfg
    cfgV1.gen = 1
    expect(ConfigCodec.buildPowerPayload(cfgV1).count == 10, "power payload gen1 length 10")
    expect(MouseConfig.clampCPI(813, gen: 2) == 810 && MouseConfig.clampCPI(5, gen: 2) == 10, "gen2 CPI clamp")
    expect(MouseConfig.clampCPI(830, gen: 1) == 850 && MouseConfig.clampCPI(28000, gen: 1) == 26000, "gen1 CPI clamp")

    // 7. Verify mismatch detection
    expect(ConfigCodec.verify(expected: cfg, actual: cfg, checkSensor: true, checkPower: true).isEmpty, "verify exact match")
    var drifted = cfg; drifted.polling = .hz2000
    expect(ConfigCodec.verify(expected: cfg, actual: drifted, checkSensor: false, checkPower: true) == ["Polling Rate"], "verify detects polling mismatch")

    // 8. Command frame shape
    let cmd = EndgameGearModel.makeCommand(cmd: 0x15, target: 0x0F, payload: powerV2, lenByte: 0x0A)
    expect(cmd.count == 64 && cmd[0] == 0xA1 && cmd[1] == 0x15 && cmd[2] == 0x0F && cmd[3] == 0x0A && cmd[16] == 1 && cmd[26] == 0, "write 0x15 frame shape")
    let resetCmd = EndgameGearModel.makeCommand(cmd: EndgameGearModel.cmdFactoryReset)
    expect(resetCmd[0] == 0xA1 && resetCmd[1] == 0x13 && resetCmd[2] == 0x00 && resetCmd[3] == 0x00, "factory reset 0x13 frame")
    let pairCmd = EndgameGearModel.makeCommand(cmd: EndgameGearModel.cmdPairDefault)
    expect(pairCmd[0] == 0xA1 && pairCmd[1] == 0x71 && pairCmd[2] == 0x00 && pairCmd[3] == 0x00, "pair default 0x71 frame")

    // 8b. Angle tuning signed Int8 + presets + BackupFile round-trip
    var angleCfg = cfg
    angleCfg.angleTuneDegrees = -15
    expect(angleCfg.angleTuneRaw == 0xF1 && angleCfg.angleTuneDegrees == -15, "angleTune negative Int8")
    angleCfg.angleTuneDegrees = 200
    expect(angleCfg.angleTuneDegrees == 127, "angleTune clamped +127")
    var presetCfg = cfg
    ConfigPreset.defaults.apply(to: &presetCfg, wired: false)
    expect(presetCfg.polling == .hz1000 && presetCfg.ledLiftoff == true && presetCfg.lodMM == 1.0 && presetCfg.angleTuneRaw == 0, "defaults preset")
    ConfigPreset.fps.apply(to: &presetCfg, wired: false)
    expect(presetCfg.polling == .hz4000 && presetCfg.maxFps == true && presetCfg.ledLiftoff == false, "fps preset")
    ConfigPreset.drawing.apply(to: &presetCfg, wired: false)
    expect(presetCfg.angleSnap == true && presetCfg.ripple == true, "drawing preset")
    let backupObj = BackupFile(createdAt: "2026-12-30T00:00:00Z", model: "XM2w 4k v2", mousePID: "0x1982", mouseFW: "1.07", rawBlobHex: "00", config: cfg)
    if let encoded = try? JSONEncoder().encode(backupObj), let decoded = try? JSONDecoder().decode(BackupFile.self, from: encoded) {
        expect(decoded.mousePID == "0x1982" && decoded.config.polling == cfg.polling, "BackupFile JSON round-trip")
    } else {
        expect(false, "BackupFile JSON round-trip")
    }
    expect(AppState.isNewerVersion("v1.0.2", than: "1.0.1"), "semver newer patch")
    expect(AppState.isNewerVersion("1.1.0", than: "1.0.9"), "semver newer minor")
    expect(!AppState.isNewerVersion("v1.0.1", than: "1.0.1"), "semver equal")
    expect(!AppState.isNewerVersion("1.0.0", than: "1.0.1"), "semver older")
    expect(AppState.parseReleaseTag(fromLocation: "https://github.com/Strikysha/egg-mac-control/releases/tag/v1.0.0") == "v1.0.0", "parse release tag")
    expect(AppState.parseReleaseTag(fromLocation: "https://github.com/Strikysha/egg-mac-control/releases/tag/v1.2.3?ref=x") == "v1.2.3", "parse release tag with query")
    expect(AppState.parseReleaseTag(fromLocation: "https://github.com/Strikysha/egg-mac-control/releases") == nil, "parse release tag missing")

    // 9. Sleep timer edge cases + disabled minutes preservation + editability
    expect(SleepTimer.decode(0x80).enabled == false && SleepTimer.decode(0x80).encodedByte == 0x80, "sleep timer off")
    expect(SleepTimer.decode(0x85).enabled == false && SleepTimer.decode(0x85).encodedByte == 0x85, "sleep timer preserves disabled minutes")
    var editedDisabled = SleepTimer.decode(0x80); editedDisabled.minutes = 12
    expect(editedDisabled.encodedByte == (0x80 | 12), "disabled timer minutes edit respected")
    expect(SleepTimer.decode(0x00).encodedByte == 0x00, "sleep timer raw 0x00 idempotent")
    expect(SleepTimer.decode(15).enabled == true && SleepTimer.decode(15).minutes == 15, "sleep timer 15m")

    // 10. Unknown flagsByte bits preserved on rebuild
    var reservedFlags = cfg
    reservedFlags.rawFlags = 0x80 | 0x21
    expect(((reservedFlags.flagsByte) & 0x80) == 0x80, "unknown flags bit preserved")

    // 10. Localization key parity across every language
    let baseKeys = Set(L10n.english.keys)
    for (lang, table) in L10n.allTables {
        let missing = baseKeys.subtracting(table.keys)
        let extra = Set(table.keys).subtracting(baseKeys)
        expect(missing.isEmpty && extra.isEmpty, "L10n parity \(lang.rawValue) missing=\(missing) extra=\(extra)")
    }

    print("SELFTEST OK (\(passed)/\(passed))")
    return 0
}

private func runProbeCLI() -> Int32 {
    let reader = EndgameHIDReader()
    print("InputMonitoring granted: \(EndgameHIDReader.hasListenEventPermission())")
    let res = reader.readSnapshot(includeConfig: true, debugLog: { print("[debug] \($0)") })
    switch res {
    case .snapshot(let snap):
        let id = snap.identity
        print(String(format: "MODEL: %@ (usb=0x%04X mouse=0x%04X gen=%d wired=%@ verifiedWrite=%@)",
                     id.name, id.usbPID, id.mousePID, id.gen,
                     id.isWired ? "yes" : "no", id.verifiedWrite ? "yes" : "no"))
        print("FW: mouse=\(id.mouseFW ?? "—") dongle=\(id.dongleFW ?? "—")")
        if let b = snap.battery {
            print("BATTERY: \(b.percent)% (\(b.voltageString(language: .en) ?? "no V")) charging=\(b.isCharging)")
        }
        if let c = snap.config {
            print("CONFIG: polling=\(c.polling.englishLabel) active=\(c.activeStage + 1)/\(c.levels) cpi=[\(c.cpi.prefix(c.levels).map(\.displayText).joined(separator: ", "))] lod=\(String(format: "%.1f", c.lodMM))mm glass=\(c.glass) motionSync=\(c.motionSync) angleSnap=\(c.angleSnap) ripple=\(c.ripple) maxFps=\(c.maxFps) slam=\(c.slamclick) multi=\(c.multiclick) powerSaving=\(c.powerSaving.summary(language: .en)) deepSleep=\(c.deepSleep.summary(language: .en))")
            print("FILTERS: \(c.buttons.prefix(5).map { "\($0.name(language: .en))=\($0.filterLabel(language: .en))" }.joined(separator: ", "))")
        }
        return 0
    case .asleep(let id, let b):
        print("ASLEEP: \(id?.name ?? "unknown") lastBattery=\(b.map { "\($0.percent)%" } ?? "none")")
        return 2
    case .permissionDenied(let pid):
        print(String(format: "PERMISSION_DENIED: PID=0x%04X", pid))
        return 3
    case .disconnected:
        print("DISCONNECTED")
        return 4
    case .error(let msg):
        print("ERROR: \(msg)")
        return 1
    }
}

let args = CommandLine.arguments
if args.contains("--self-test") {
    exit(runSelfTest())
}
if args.contains("--probe") {
    exit(runProbeCLI())
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
