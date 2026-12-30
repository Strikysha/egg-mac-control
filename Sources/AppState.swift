import AppKit
import Combine
import Foundation
import ServiceManagement
import UniformTypeIdentifiers
import UserNotifications

private let kWebConfigURL = "https://janlhin.github.io/Endgame_Gear_Web_Configurator/"
private let kRepoURL = "https://github.com/Strikysha/egg-mac-control"
private let kReleasesURL = "https://github.com/Strikysha/egg-mac-control/releases"
private let kIssuesURL = "https://github.com/Strikysha/egg-mac-control/issues/new/choose"
private let kSponsorsURL = "https://github.com/sponsors/Strikysha"
private let kLatestReleaseURL = "https://github.com/Strikysha/egg-mac-control/releases/latest"
private let kIntervalKey = "pollIntervalSeconds"
private let kNotifyLowKey = "notifyLowBattery"
private let kLowThresholdKey = "lowBatteryThreshold"
private let kLanguageKey = "appLanguage"

enum StatusBannerKind {
    case ok, warn, error, info
}

struct StatusBanner: Equatable {
    let kind: StatusBannerKind
    let l10nKey: String?
    let suffix: String?
    let rawText: String?

    init(kind: StatusBannerKind, key: String, suffix: String? = nil) {
        self.kind = kind
        self.l10nKey = key
        self.suffix = suffix
        self.rawText = nil
    }

    init(kind: StatusBannerKind, rawText: String) {
        self.kind = kind
        self.l10nKey = nil
        self.suffix = nil
        self.rawText = rawText
    }

    func resolvedText(language: AppLanguage) -> String {
        if let rawText { return rawText }
        guard let l10nKey else { return "" }
        let base = L10n.text(l10nKey, language: language)
        if let suffix, !suffix.isEmpty {
            return "\(base) \(suffix)"
        }
        return base
    }
}

private let kAllowedPollIntervals: [TimeInterval] = [30, 60, 120, 300]

private final class NoRedirectSessionDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    static let shared = NoRedirectSessionDelegate()

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var snapshot: DeviceSnapshot?
    @Published var lastBattery: BatteryReading?
    @Published var lastIdentity: MouseIdentity?
    @Published var liveConfig: MouseConfig?
    @Published var draftConfig: MouseConfig?
    @Published var isAsleep = false
    @Published var isDisconnected = false
    @Published var isPermissionDenied = false
    @Published var lastError: String?
    @Published var isBusy = false
    @Published var isApplying = false
    @Published var banner: StatusBanner?
    @Published var lastUpdated: Date?
    @Published var launchAtLogin = false
    @Published var lastBackupURL: URL?
    @Published var selectedSettingsTab: Int = SettingsTab.sensor.rawValue
    @Published var activeInfoKey: String?
    @Published var isCheckingUpdates = false
    @Published var updateCheckMessage: String?
    @Published var latestAvailableVersion: String?

    var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    var appBuild: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1"
    }

    @Published var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: kLanguageKey)
            onStatusAppearanceChanged?()
        }
    }

    @Published var pollInterval: TimeInterval {
        didSet {
            UserDefaults.standard.set(pollInterval, forKey: kIntervalKey)
            restartTimer()
        }
    }

    @Published var notifyLowBattery: Bool {
        didSet {
            UserDefaults.standard.set(notifyLowBattery, forKey: kNotifyLowKey)
        }
    }

    @Published var lowBatteryThreshold: Int {
        didSet {
            UserDefaults.standard.set(lowBatteryThreshold, forKey: kLowThresholdKey)
        }
    }

    var onStatusAppearanceChanged: (() -> Void)?
    var onOpenSettingsRequested: (() -> Void)?

    private let reader = EndgameHIDReader()
    private let queue = DispatchQueue(label: "io.github.strikysha.eggcontrol.hid", qos: .utility)
    private var timer: Timer?
    private var stateEpoch: Int = 0
    private var pendingConfigRefresh: Bool = false
    private var pendingDiscardDraft: Bool = false
    private var pendingShowBanner: Bool = false
    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var bannerDismissWorkItem: DispatchWorkItem?
    private var notifiedLowForCurrentDrop = false
    private var hasLoadedConfigOnce = false

    init() {
        let savedLang = UserDefaults.standard.string(forKey: kLanguageKey) ?? AppLanguage.system.rawValue
        self.language = AppLanguage(rawValue: savedLang) ?? .system

        let savedInterval = UserDefaults.standard.double(forKey: kIntervalKey)
        self.pollInterval = kAllowedPollIntervals.contains(savedInterval) ? savedInterval : 120
        if UserDefaults.standard.object(forKey: kNotifyLowKey) == nil {
            self.notifyLowBattery = true
        } else {
            self.notifyLowBattery = UserDefaults.standard.bool(forKey: kNotifyLowKey)
        }
        let savedThreshold = UserDefaults.standard.integer(forKey: kLowThresholdKey)
        self.lowBatteryThreshold = (10...30).contains(savedThreshold) ? savedThreshold : 20
        self.launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    func t(_ key: String) -> String {
        L10n.text(key, language: language)
    }

    var hasPendingChanges: Bool {
        guard let live = liveConfig, let draft = draftConfig else { return false }
        return ConfigCodec.buildSensorPayload(live) != ConfigCodec.buildSensorPayload(draft)
            || ConfigCodec.buildPowerPayload(live) != ConfigCodec.buildPowerPayload(draft)
            || live.glass != draft.glass
    }

    var canWrite: Bool {
        guard let id = lastIdentity, liveConfig != nil else { return false }
        return id.verifiedWrite && lastError == nil && !isPermissionDenied && !isDisconnected && !isAsleep && !isApplying
    }

    var menuBarTitle: String {
        if isPermissionDenied { return " !" }
        if isDisconnected { return " —" }
        if isAsleep {
            if let b = lastBattery { return " \(b.percent)%" }
            return " zzz"
        }
        if let b = lastBattery {
            if b.isCharging {
                return b.percent >= 100 ? " 100% ⚡" : " ⚡"
            }
            return " \(b.percent)%"
        }
        if lastError != nil { return " ?" }
        return " —"
    }

    var menuBarSymbol: String {
        if isPermissionDenied { return "exclamationmark.triangle" }
        if let b = lastBattery, b.isCharging, !isDisconnected, !isAsleep {
            return "computermouse.fill"
        }
        return "computermouse"
    }

    var menuBarTooltip: String {
        let name = lastIdentity?.name ?? "Endgame Gear 4K"
        if isPermissionDenied { return "\(name): \(t("perm.title"))" }
        if isDisconnected { return "\(name): \(t("status.disconnected"))" }
        if isAsleep {
            if let b = lastBattery { return "\(name): \(t("status.asleep")) (\(b.percent)%)" }
            return "\(name): \(t("status.asleep"))"
        }
        if let b = lastBattery {
            let wired = (lastIdentity?.isWired == true) || b.isCharging
            let mode = wired ? t("status.wired") : t("status.wireless")
            let volt = b.voltageString(language: language).map { ", \($0)" } ?? ""
            if b.isCharging && b.percent < 100 {
                return "\(name): \(t("status.charging"))\(volt) (\(mode))"
            }
            return "\(name): \(b.percent)%\(volt) (\(mode))"
        }
        return "EggControl"
    }

    func start() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        let ws = NSWorkspace.shared.notificationCenter
        sleepObserver = ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.timer?.invalidate()
                self?.timer = nil
            }
        }
        wakeObserver = ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                Task { @MainActor in
                    self?.restartTimer()
                    self?.refresh(includeConfig: true)
                }
            }
        }
        refresh(includeConfig: true)
        restartTimer()
    }

    private func restartTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.isBusy, !self.isApplying else { return }
                self.refresh(includeConfig: false)
            }
        }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh(includeConfig: Bool, discardDraft: Bool = false, showSuccessBanner: Bool = false) {
        if isBusy || isApplying {
            if includeConfig { pendingConfigRefresh = true }
            if discardDraft { pendingDiscardDraft = true }
            if showSuccessBanner { pendingShowBanner = true }
            return
        }
        let wantConfig = includeConfig || !hasLoadedConfigOnce
        isBusy = true
        let epoch = stateEpoch
        let readerRef = reader
        queue.async { [weak self] in
            let outcome = readerRef.readSnapshot(includeConfig: wantConfig)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isBusy = false
                if epoch == self.stateEpoch {
                    self.handlePollOutcome(outcome, requestedConfig: wantConfig, discardDraft: discardDraft, showSuccessBanner: showSuccessBanner)
                }
                self.drainPendingRefreshIfIdle()
            }
        }
    }

    private func drainPendingRefreshIfIdle() {
        guard pendingConfigRefresh, !isBusy, !isApplying else { return }
        let discard = pendingDiscardDraft
        let showBanner = pendingShowBanner
        pendingConfigRefresh = false
        pendingDiscardDraft = false
        pendingShowBanner = false
        refresh(includeConfig: true, discardDraft: discard, showSuccessBanner: showBanner)
    }

    func refreshFromMouseWithConfirm() {
        guard !isBusy && !isApplying else { return }
        if hasPendingChanges {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = t("reload.confirm_title")
            alert.informativeText = t("reload.confirm_body")
            alert.addButton(withTitle: t("reset.cancel"))
            alert.addButton(withTitle: t("reload.confirm_action"))
            guard alert.runModal() == .alertSecondButtonReturn else { return }
            guard !isDisconnected && !isPermissionDenied else { return }
            refresh(includeConfig: true, discardDraft: true, showSuccessBanner: true)
        } else {
            refresh(includeConfig: true, discardDraft: false, showSuccessBanner: true)
        }
    }

    private func handlePollOutcome(_ outcome: PollOutcome, requestedConfig: Bool, discardDraft: Bool = false, showSuccessBanner: Bool = false) {
        isPermissionDenied = false
        isDisconnected = false
        isAsleep = false
        lastError = nil

        switch outcome {
        case .snapshot(let snap):
            let identityChanged = (lastIdentity?.mousePID != snap.identity.mousePID)
                || (lastIdentity?.usbPID != snap.identity.usbPID)
            if identityChanged {
                draftConfig = nil
                liveConfig = nil
                hasLoadedConfigOnce = false
                lastBattery = nil
                setBanner(nil)
            }
            snapshot = snap
            lastIdentity = snap.identity
            lastUpdated = snap.timestamp
            if let b = snap.battery {
                lastBattery = b
                maybeNotifyLowBattery(b, isWired: snap.identity.isWired)
            } else if identityChanged {
                lastBattery = nil
            }
            if let cfg = snap.config {
                let hadPending = hasPendingChanges
                liveConfig = cfg
                if identityChanged || discardDraft || !hadPending || draftConfig == nil {
                    draftConfig = cfg
                }
                hasLoadedConfigOnce = true
                if showSuccessBanner {
                    setBanner(StatusBanner(kind: .ok, key: "banner.reloaded"), autoDismissSeconds: 3.0)
                } else if banner?.l10nKey == "banner.config_retry" {
                    setBanner(nil)
                }
            } else if identityChanged {
                // Trigger an immediate full config read after switching wired <-> wireless.
                DispatchQueue.main.async { [weak self] in
                    self?.refresh(includeConfig: true)
                }
            } else if requestedConfig && liveConfig == nil {
                setBanner(StatusBanner(kind: .warn, key: "banner.config_retry"))
            }
            if banner?.l10nKey == "perm.banner" || (banner?.kind == .error && banner?.rawText != nil) {
                setBanner(nil)
            }
        case .asleep(let id, let bat):
            isAsleep = true
            // Preserve existing lastIdentity/liveConfig/draftConfig across sleep so unsaved edits aren't lost.
            if let id, lastIdentity == nil {
                lastIdentity = id
            }
            if let bat { lastBattery = bat }
        case .permissionDenied:
            isPermissionDenied = true
            setBanner(StatusBanner(kind: .error, key: "perm.banner"))
        case .disconnected:
            isDisconnected = true
            lastBattery = nil
            // Keep draftConfig/liveConfig on brief disconnects (e.g. cable swap or wake re-enumeration);
            // only clear them when a subsequent snapshot confirms a different identity.
            setBanner(nil)
        case .error(let msg):
            lastError = msg
            setBanner(StatusBanner(kind: .error, rawText: msg))
        }
        onStatusAppearanceChanged?()
    }

    func applyDraft() {
        guard let live = liveConfig, let draft = draftConfig else { return }
        apply(baseline: live, desired: draft)
    }

    func quickApply(_ mutate: (inout MouseConfig) -> Void) {
        guard let live = liveConfig else { return }
        // Never silently flush unsaved Settings-window edits from a popover click.
        if hasPendingChanges {
            banner = StatusBanner(kind: .warn, key: "banner.pending_settings")
            return
        }
        var updated = live
        mutate(&updated)
        updated.sanitizeForGen()
        apply(baseline: live, desired: updated)
    }

    func applyOfficePreset(pollingRate: PollingRate) {
        guard let live = liveConfig else {
            setBanner(StatusBanner(kind: .warn, key: "banner.load_first"))
            return
        }
        if hasPendingChanges {
            banner = StatusBanner(kind: .warn, key: "banner.pending_settings")
            return
        }
        let wired = lastIdentity?.isWired ?? false
        let preset: ConfigPreset = (pollingRate == .hz125Office) ? .office125 : .officeEco
        var updated = live
        preset.apply(to: &updated, wired: wired)
        if wired && updated == live {
            setBanner(StatusBanner(kind: .info, key: "preset.wired_note"))
            return
        }
        apply(baseline: live, desired: updated)
    }

    func applyPresetToDraft(_ preset: ConfigPreset) {
        guard var draft = draftConfig else {
            setBanner(StatusBanner(kind: .warn, key: "banner.load_first"))
            return
        }
        preset.apply(to: &draft, wired: lastIdentity?.isWired ?? false)
        draftConfig = draft
        setBanner(StatusBanner(kind: .info, key: "preset.loaded_draft", suffix: "(\(t(preset.titleKey)))"), autoDismissSeconds: 5.0)
        onStatusAppearanceChanged?()
    }

    func importBackupFromDisk() {
        guard lastIdentity != nil, draftConfig != nil else {
            setBanner(StatusBanner(kind: .warn, key: "banner.load_first"))
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = EndgameHIDReader.backupsDirectory
        panel.message = t("device.import_prompt")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // Re-read state after modal loop completes.
        guard let identity = lastIdentity, let currentDraft = draftConfig else {
            setBanner(StatusBanner(kind: .warn, key: "banner.load_first"))
            return
        }
        do {
            let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
            if let size = attrs[.size] as? Int64, size > 1_048_576 {
                banner = StatusBanner(kind: .error, key: "banner.import_failed", suffix: "File too large")
                return
            }
            let data = try Data(contentsOf: url)
            let backup = try JSONDecoder().decode(BackupFile.self, from: data)
            let expectedPID = String(format: "0x%04X", identity.mousePID)
            guard backup.mousePID.caseInsensitiveCompare(expectedPID) == .orderedSame else {
                banner = StatusBanner(kind: .error, key: "banner.import_pid_mismatch", suffix: "(\(backup.mousePID) ≠ \(expectedPID))")
                return
            }
            guard backup.config.gen == identity.gen else {
                banner = StatusBanner(kind: .error, key: "banner.import_pid_mismatch", suffix: "(gen \(backup.config.gen) ≠ \(identity.gen))")
                return
            }
            var imported = backup.config
            // Preserve current button mappings (0x16 stays locked/read-only); restore filters only.
            var mergedButtons = currentDraft.buttons
            for i in 0..<min(5, min(mergedButtons.count, imported.buttons.count)) {
                mergedButtons[i].filter = imported.buttons[i].filter
            }
            imported.buttons = mergedButtons
            if identity.isWired {
                imported.polling = currentDraft.polling
            }
            imported.sanitizeForGen()
            draftConfig = imported
            setBanner(StatusBanner(kind: .info, key: "banner.import_ok", suffix: url.lastPathComponent), autoDismissSeconds: 6.0)
            onStatusAppearanceChanged?()
        } catch {
            banner = StatusBanner(kind: .error, key: "banner.import_failed", suffix: error.localizedDescription)
        }
    }

    func factoryResetWithConfirm() {
        guard canWrite else { return }
        let first = NSAlert()
        first.alertStyle = .critical
        first.messageText = t("reset.confirm1_title")
        first.informativeText = t("reset.confirm1_body")
        first.addButton(withTitle: t("reset.cancel"))
        first.addButton(withTitle: t("reset.continue"))
        guard first.runModal() == .alertSecondButtonReturn else { return }

        let second = NSAlert()
        second.alertStyle = .critical
        second.messageText = t("reset.confirm2_title")
        second.informativeText = t("reset.confirm2_body")
        second.addButton(withTitle: t("reset.cancel"))
        second.addButton(withTitle: t("reset.action"))
        guard second.runModal() == .alertSecondButtonReturn else { return }

        stateEpoch += 1
        isApplying = true
        banner = StatusBanner(kind: .info, key: "banner.resetting")
        let readerRef = reader
        queue.async { [weak self] in
            let res = readerRef.factoryReset()
            DispatchQueue.main.async {
                guard let self else { return }
                self.isApplying = false
                self.drainPendingRefreshIfIdle()
                if let url = res.backupURL { self.lastBackupURL = url }
                if let err = res.error {
                    self.banner = StatusBanner(kind: .error, key: err.l10nKey)
                } else {
                    self.setBanner(StatusBanner(kind: .ok, key: "banner.reset_ok"))
                    self.refresh(includeConfig: true, discardDraft: true)
                }
                self.onStatusAppearanceChanged?()
            }
        }
    }

    func pairDongleWithConfirm(defaultMode: Bool) {
        guard !isBusy && !isApplying else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = t(defaultMode ? "pair.default_title" : "pair.dongle_title")
        alert.informativeText = t(defaultMode ? "pair.default_body" : "pair.dongle_body")
        alert.addButton(withTitle: t("reset.cancel"))
        alert.addButton(withTitle: t(defaultMode ? "device.pair_default" : "device.pair_dongle"))
        guard alert.runModal() == .alertSecondButtonReturn else { return }

        stateEpoch += 1
        isApplying = true
        let readerRef = reader
        queue.async { [weak self] in
            let err = readerRef.pairDongle(defaultMode: defaultMode)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isApplying = false
                self.drainPendingRefreshIfIdle()
                if let err {
                    self.banner = StatusBanner(kind: .error, key: err.l10nKey)
                } else {
                    self.setBanner(StatusBanner(kind: .ok, key: defaultMode ? "banner.pair_default_ok" : "banner.pair_sent"), autoDismissSeconds: 6.0)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                        self?.refresh(includeConfig: true)
                    }
                }
            }
        }
    }

    func readPairData() {
        guard !isBusy && !isApplying else { return }
        isBusy = true
        let readerRef = reader
        queue.async { [weak self] in
            let res = readerRef.getPairData()
            DispatchQueue.main.async {
                guard let self else { return }
                self.isBusy = false
                switch res {
                case .success(let hex):
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(hex, forType: .string)
                    self.setBanner(StatusBanner(kind: .ok, key: "banner.pair_data_ok", suffix: hex), autoDismissSeconds: 8.0)
                case .failure(let err):
                    self.banner = StatusBanner(kind: .error, key: err.l10nKey)
                }
            }
        }
    }

    private func setBanner(_ newBanner: StatusBanner?, autoDismissSeconds: TimeInterval? = nil) {
        bannerDismissWorkItem?.cancel()
        bannerDismissWorkItem = nil
        banner = newBanner
        let dismissAfter = autoDismissSeconds ?? (newBanner?.kind == .ok ? 5.0 : nil)
        if let delay = dismissAfter, newBanner != nil {
            let work = DispatchWorkItem { [weak self] in
                Task { @MainActor in
                    guard let self, self.banner == newBanner else { return }
                    self.banner = nil
                }
            }
            bannerDismissWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    func resetDraft() {
        draftConfig = liveConfig
        if banner?.l10nKey == "banner.pending_settings" {
            setBanner(nil)
        }
    }

    private func apply(baseline: MouseConfig, desired: MouseConfig) {
        guard !isApplying && !isBusy else { return }
        stateEpoch += 1
        isApplying = true
        banner = StatusBanner(kind: .info, key: "banner.saving")
        let readerRef = reader
        queue.async { [weak self] in
            let outcome = readerRef.applyConfig(baseline: baseline, desired: desired)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isApplying = false
                self.drainPendingRefreshIfIdle()
                self.handleApplyOutcome(outcome)
            }
        }
    }

    private func handleApplyOutcome(_ outcome: ApplyOutcome) {
        if let url = outcome.backupURL {
            lastBackupURL = url
        }
        if let err = outcome.error {
            let suffix = outcome.rollbackFailed ? (outcome.backupURL.map { "(\($0.lastPathComponent))" } ?? "(rollback failed)") : nil
            banner = StatusBanner(kind: .error, key: err.l10nKey, suffix: suffix)
            onStatusAppearanceChanged?()
            return
        }
        if !outcome.wroteSensor && !outcome.wrotePower {
            setBanner(StatusBanner(kind: .info, key: "banner.no_changes"), autoDismissSeconds: 4.0)
            return
        }
        if let snap = outcome.snapshot {
            snapshot = snap
            lastIdentity = snap.identity
            lastUpdated = snap.timestamp
            if let b = snap.battery {
                lastBattery = b
            }
            if let cfg = snap.config {
                liveConfig = cfg
                draftConfig = cfg
                hasLoadedConfigOnce = true
            }
        }
        if outcome.mismatches.isEmpty {
            let parts = [outcome.wrotePower ? "0x15" : nil, outcome.wroteSensor ? "0x14" : nil]
                .compactMap { $0 }
                .joined(separator: "+")
            setBanner(StatusBanner(kind: .ok, key: "banner.saved_ok", suffix: "(\(parts))"))
        } else {
            banner = StatusBanner(kind: .warn, key: "banner.mismatch", suffix: outcome.mismatches.joined(separator: ", "))
        }
        onStatusAppearanceChanged?()
    }

    private func maybeNotifyLowBattery(_ reading: BatteryReading, isWired: Bool) {
        if isWired || reading.isCharging || reading.percent > lowBatteryThreshold + 5 {
            notifiedLowForCurrentDrop = false
            return
        }
        guard notifyLowBattery, !notifiedLowForCurrentDrop, reading.percent <= lowBatteryThreshold else { return }
        notifiedLowForCurrentDrop = true

        let content = UNMutableNotificationContent()
        content.title = "\(lastIdentity?.name ?? "Endgame Gear 4K") — \(t("notify.title"))"
        content.body = "\(t("notify.body")) \(reading.percent)%"
        content.sound = .default
        let req = UNNotificationRequest(identifier: "eggcontrol-low-battery", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    func toggleLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            banner = StatusBanner(kind: .error, rawText: error.localizedDescription)
        }
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    func requestAccess() {
        _ = EndgameHIDReader.requestListenEventPermission()
        openInputMonitoring()
    }

    func openInputMonitoring() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    func openWebConfigurator() {
        openExternalURL(kWebConfigURL)
    }

    func openRepoURL() { openExternalURL(kRepoURL) }
    func openReleasesURL() { openExternalURL(kReleasesURL) }
    func openIssuesURL() { openExternalURL(kIssuesURL) }
    func openSponsorsURL() { openExternalURL(kSponsorsURL) }

    private func openExternalURL(_ raw: String) {
        if let url = URL(string: raw) {
            NSWorkspace.shared.open(url)
        }
    }

    nonisolated static func isNewerVersion(_ candidate: String, than current: String) -> Bool {
        let parse: (String) -> [Int] = { str in
            let cleaned = str.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "^v", with: "", options: .regularExpression)
            return cleaned.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
        }
        let a = parse(candidate)
        let b = parse(current)
        for i in 0..<max(a.count, b.count) {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }

    nonisolated static func parseReleaseTag(fromLocation location: String?) -> String? {
        guard let location else { return nil }
        guard let marker = location.range(of: "/releases/tag/") else { return nil }
        let rest = String(location[marker.upperBound...])
        let tag = rest.split(whereSeparator: { $0 == "/" || $0 == "?" || $0 == "#" }).first.map(String.init)
        guard let tag, tag.range(of: #"^v\d+\.\d+\.\d+$"#, options: .regularExpression) != nil else { return nil }
        return tag
    }

    func checkForUpdates() {
        guard !isCheckingUpdates, let url = URL(string: kLatestReleaseURL) else { return }
        isCheckingUpdates = true
        updateCheckMessage = nil
        latestAvailableVersion = nil
        var req = URLRequest(url: url)
        req.httpMethod = "HEAD"
        req.timeoutInterval = 10
        req.setValue("EggControl/\(appVersion)", forHTTPHeaderField: "User-Agent")

        // Use github.com/releases/latest redirect instead of api.github.com to avoid the 60/hr IP rate limit.
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirectSessionDelegate.shared, delegateQueue: nil)
        session.dataTask(with: req) { [weak self] _, response, error in
            session.finishTasksAndInvalidate()
            DispatchQueue.main.async {
                guard let self else { return }
                self.isCheckingUpdates = false
                if let error {
                    self.updateCheckMessage = "\(self.t("update.failed")) \(error.localizedDescription)"
                    return
                }
                guard let http = response as? HTTPURLResponse else {
                    self.updateCheckMessage = self.t("update.failed")
                    return
                }
                guard (301...302).contains(http.statusCode),
                      let loc = http.value(forHTTPHeaderField: "Location"),
                      loc.hasPrefix("https://github.com/Strikysha/egg-mac-control/releases/tag/"),
                      let tag = Self.parseReleaseTag(fromLocation: loc) else {
                    self.updateCheckMessage = "\(self.t("update.failed")) (HTTP \(http.statusCode))"
                    return
                }
                if Self.isNewerVersion(tag, than: self.appVersion) {
                    self.latestAvailableVersion = tag
                    self.updateCheckMessage = "\(self.t("update.available")) \(tag)"
                } else {
                    self.updateCheckMessage = self.t("update.up_to_date")
                }
            }
        }.resume()
    }

    func openBackupsFolder() {
        let dir = EndgameHIDReader.backupsDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    func exportBackupNow() {
        guard let snap = snapshot, let cfg = liveConfig, let rawHex = snap.rawBlobHex else {
            banner = StatusBanner(kind: .warn, key: "banner.load_first")
            return
        }
        let tokens = rawHex.split(separator: " ")
        let bytes = tokens.compactMap { UInt8($0, radix: 16) }
        guard bytes.count == EndgameGearModel.blobSize else {
            banner = StatusBanner(kind: .error, key: "banner.bad_dump")
            return
        }
        if let url = reader.saveBackup(blob: bytes, config: cfg, identity: snap.identity) {
            lastBackupURL = url
            setBanner(StatusBanner(kind: .ok, key: "banner.backup_saved", suffix: url.lastPathComponent))
        } else {
            banner = StatusBanner(kind: .error, key: "banner.backup_failed")
        }
    }

    func copyDiagnostics() {
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        var lines = [
            "EggControl \(appVersion) diagnostics",
            "inputMonitoringGranted=\(EndgameHIDReader.hasListenEventPermission())",
            "isDisconnected=\(isDisconnected) isAsleep=\(isAsleep) isPermissionDenied=\(isPermissionDenied)"
        ]
        if let id = lastIdentity {
            lines.append(String(format: "model=%@ usbPID=0x%04X mousePID=0x%04X gen=%d wired=%@ verifiedWrite=%@ mouseFW=%@ dongleFW=%@",
                                id.name, id.usbPID, id.mousePID, id.gen,
                                id.isWired ? "yes" : "no",
                                id.verifiedWrite ? "yes" : "no",
                                id.mouseFW ?? "nil", id.dongleFW ?? "nil"))
        }
        if let b = lastBattery {
            lines.append("battery=\(b.percent)% voltage_mV=\(b.voltageMillivolts.map(String.init) ?? "nil") charging=\(b.isCharging)")
            lines.append("batteryRawHex=\(b.rawHex)")
        }
        if let cfg = liveConfig {
            lines.append("polling=\(cfg.polling.englishLabel) active=\(cfg.activeStage + 1)/\(cfg.levels) cpi=\(cfg.activeCPI.displayText) lod=\(String(format: "%.1f", cfg.lodMM))mm glass=\(cfg.glass) motionSync=\(cfg.motionSync) powerSaving=\(cfg.powerSaving.summary(language: .en)) deepSleep=\(cfg.deepSleep.summary(language: .en))")
        }
        if let err = lastError {
            lines.append("lastError=\(err)")
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        setBanner(StatusBanner(kind: .ok, key: "banner.diag_copied"))
    }

    func openSettings() {
        onOpenSettingsRequested?()
    }

    func quit() {
        NSApp.terminate(nil)
    }
}
