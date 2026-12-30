import SwiftUI

private func batteryColor(_ percent: Int) -> Color {
    switch percent {
    case ..<20: return .red
    case 20..<40: return .orange
    case 40..<60: return .yellow
    default: return .green
    }
}

private func stageDotColor(_ index: Int) -> Color {
    switch index {
    case 0: return .blue
    case 1: return .green
    case 2: return .yellow
    default: return .red
    }
}

struct BannerStrip: View {
    let banner: StatusBanner
    let language: AppLanguage

    private var color: Color {
        switch banner.kind {
        case .ok: return .green
        case .warn: return .orange
        case .error: return .red
        case .info: return .accentColor
        }
    }

    private var icon: String {
        switch banner.kind {
        case .ok: return "checkmark.circle.fill"
        case .warn: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        case .info: return "info.circle.fill"
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .font(.caption)
            Text(banner.resolvedText(language: language))
                .font(.caption)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct InfoLabel: View {
    @ObservedObject var state: AppState
    let titleKey: String
    let infoKey: String

    var body: some View {
        HStack(spacing: 5) {
            Text(state.t(titleKey))
            Button {
                state.activeInfoKey = (state.activeInfoKey == infoKey) ? nil : infoKey
            } label: {
                Image(systemName: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(state.t(infoKey))
            .accessibilityLabel(state.t(titleKey))
            .accessibilityHint(state.t(infoKey))
            .popover(isPresented: Binding(
                get: { state.activeInfoKey == infoKey },
                set: { show in
                    if show {
                        state.activeInfoKey = infoKey
                    } else if state.activeInfoKey == infoKey {
                        state.activeInfoKey = nil
                    }
                }
            ), arrowEdge: .trailing) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(state.t(titleKey))
                        .font(.headline)
                    Text(state.t(infoKey))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(width: 280, alignment: .leading)
            }
        }
    }
}

// MARK: - Menu Bar Popover

struct PopoverView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerSection

            if state.isPermissionDenied {
                permissionCard
            } else {
                batteryCard
                if let cfg = state.liveConfig, !state.isDisconnected {
                    quickControlsCard(cfg: cfg)
                } else if !state.isDisconnected && !state.isAsleep {
                    HStack {
                        Text(state.t("popover.config_missing"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(state.t("popover.load")) {
                            state.refresh(includeConfig: true)
                        }
                        .controlSize(.small)
                        .disabled(state.isBusy)
                    }
                    .padding(10)
                    .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 10))
                }
            }

            if let banner = state.banner,
               !(state.isPermissionDenied && banner.l10nKey == "perm.banner") {
                BannerStrip(banner: banner, language: state.language)
            }

            Divider()
            footerBar
        }
        .padding(14)
        .frame(width: 332)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var headerSection: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(.fill.quaternary)
                    .frame(width: 34, height: 34)
                Image(systemName: state.menuBarSymbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(state.isDisconnected || state.isAsleep ? .secondary : .primary)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(state.lastIdentity?.name ?? "Endgame Gear 4K")
                    .font(.headline)
                HStack(spacing: 6) {
                    connectionBadge
                    if let updated = state.lastUpdated {
                        Text(updated, style: .time)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer()

            Button {
                state.refresh(includeConfig: true)
            } label: {
                Group {
                    if state.isBusy || state.isApplying {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .frame(width: 20, height: 20)
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .help(state.t("popover.refresh"))
            .accessibilityLabel(state.t("popover.refresh"))
            .disabled(state.isBusy || state.isApplying)

            Button {
                state.openSettings()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .help(state.t("popover.open_settings_help"))
            .accessibilityLabel(state.t("popover.open_settings_help"))
        }
    }

    private var connectionBadge: some View {
        let label: String
        let color: Color
        if state.isPermissionDenied {
            label = state.t("status.no_permission"); color = .red
        } else if state.isDisconnected {
            label = state.t("status.disconnected"); color = .secondary
        } else if state.isAsleep {
            label = state.t("status.asleep"); color = .orange
        } else if state.lastBattery?.isCharging == true || state.lastIdentity?.isWired == true {
            label = "\(state.t("status.wired")) ⚡"; color = .green
        } else {
            label = state.t("status.wireless"); color = .blue
        }
        return Text(label)
            .font(.caption2.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.14), in: Capsule())
    }

    private var permissionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(state.t("perm.title"))
                .font(.subheadline.weight(.semibold))
            Text(state.t("perm.body"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(state.t("perm.request")) {
                    state.requestAccess()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                Button(state.t("perm.open_settings")) {
                    state.openInputMonitoring()
                }
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    private var batteryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                if let b = state.lastBattery {
                    if b.isCharging && b.percent < 100 && !state.isAsleep {
                        // Official v1.02 tool hides raw % while charging (<100%) because voltage climbs under charge.
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.green)
                        Text(state.t("status.charging"))
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(.green)
                    } else {
                        Text("\(b.percent)%")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundStyle(state.isAsleep ? .secondary : batteryColor(b.percent))
                        if b.isCharging && !state.isAsleep {
                            Image(systemName: "bolt.fill")
                                .foregroundStyle(.green)
                        }
                    }
                    if let v = b.voltageString(language: state.language) {
                        Text(v)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("—")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let id = state.lastIdentity {
                    VStack(alignment: .trailing, spacing: 1) {
                        if let mfw = id.mouseFW {
                            Text("\(state.t("status.fw_mouse")) \(mfw)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if let dfw = id.dongleFW {
                            Text("\(state.t("status.fw_dongle")) \(dfw)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if let b = state.lastBattery {
                GeometryReader { geo in
                    let chargingUnknown = b.isCharging && b.percent < 100 && !state.isAsleep
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(.fill.tertiary)
                        Capsule()
                            .fill(chargingUnknown ? Color.green : (state.isAsleep ? Color.secondary.opacity(0.5) : batteryColor(b.percent)))
                            .frame(width: chargingUnknown ? geo.size.width : max(6, geo.size.width * CGFloat(max(0, min(100, b.percent))) / 100.0))
                            .opacity(chargingUnknown ? 0.65 : 1.0)
                    }
                }
                .frame(height: 6)
            }
        }
        .padding(12)
        .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }

    private func quickControlsCard(cfg: MouseConfig) -> some View {
        let wired = state.lastIdentity?.isWired ?? false
        let primaryRates: [PollingRate] = [.hz1000, .hz2000, .hz4000]
        return VStack(alignment: .leading, spacing: 10) {
            // Polling rate
            VStack(alignment: .leading, spacing: 4) {
                if wired {
                    HStack {
                        Text(state.t("popover.polling"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(state.t("popover.wired_poll_note")) \(cfg.polling.shortLabel)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    HStack {
                        Text(state.t("popover.polling"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(cfg.polling.label(language: state.language))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 6) {
                        Picker(state.t("popover.polling"), selection: Binding(
                            get: { cfg.polling },
                            set: { newRate in state.quickApply { $0.polling = newRate } }
                        )) {
                            ForEach(primaryRates) { rate in
                                Text(rate.shortLabel).tag(rate)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .controlSize(.small)
                        .disabled(!state.canWrite)

                        if cfg.gen == 2 {
                            Menu {
                                ForEach(PollingRate.options(forGen: cfg.gen, wired: false)) { rate in
                                    Button {
                                        state.quickApply { $0.polling = rate }
                                    } label: {
                                        HStack {
                                            Text(rate.label(language: state.language))
                                            if cfg.polling == rate {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                                    .frame(width: 20, height: 20)
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            .disabled(!state.canWrite)
                        }
                    }
                }
            }

            // Active CPI stage
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(state.t("popover.cpi_active"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(cfg.activeCPI.displayText)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 6) {
                    ForEach(0..<cfg.levels, id: \.self) { idx in
                        let stage = cfg.cpi[idx]
                        let selected = cfg.activeStage == idx
                        Button {
                            state.quickApply { $0.activeStage = idx }
                        } label: {
                            VStack(spacing: 2) {
                                Circle()
                                    .fill(stageDotColor(idx))
                                    .frame(width: 6, height: 6)
                                Text(stage.displayText)
                                    .font(.caption2.monospacedDigit().weight(selected ? .semibold : .regular))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(selected ? Color.accentColor.opacity(0.20) : Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(selected ? Color.accentColor : Color.clear, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("CPI \(idx + 1): \(stage.displayText)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .disabled(!state.canWrite)
                    }
                }
            }

            // Native toggle buttons for quick sensor options (proper accessibility on/off state)
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    Toggle(isOn: Binding(
                        get: { cfg.motionSync },
                        set: { val in state.quickApply { $0.motionSync = val } }
                    )) {
                        Text(state.t("sensor.motion_sync"))
                            .font(.caption2.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .disabled(!state.canWrite)

                    if cfg.gen == 2 {
                        Toggle(isOn: Binding(
                            get: { cfg.glass },
                            set: { val in
                                state.quickApply {
                                    $0.glass = val
                                    $0.sanitizeForGen()
                                }
                            }
                        )) {
                            Text(state.t("sensor.glass"))
                                .font(.caption2.weight(.medium))
                                .frame(maxWidth: .infinity)
                        }
                        .toggleStyle(.button)
                        .controlSize(.small)
                        .disabled(!state.canWrite)
                    }
                }
                GridRow {
                    Toggle(isOn: Binding(
                        get: { cfg.angleSnap },
                        set: { val in state.quickApply { $0.angleSnap = val } }
                    )) {
                        Text(state.t("sensor.angle_snap"))
                            .font(.caption2.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .disabled(!state.canWrite)

                    Toggle(isOn: Binding(
                        get: { cfg.ripple },
                        set: { val in state.quickApply { $0.ripple = val } }
                    )) {
                        Text(state.t("sensor.ripple"))
                            .font(.caption2.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .disabled(!state.canWrite)
                }
            }

            HStack {
                Text(String(
                    format: "LOD %.1f %@ · %@ %@ · %@ %@",
                    cfg.lodMM,
                    state.t("status.mm"),
                    state.t("status.sleep_short"),
                    cfg.powerSaving.summary(language: state.language),
                    state.t("status.deep_short"),
                    cfg.deepSleep.summary(language: state.language)
                ))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
        }
        .padding(12)
        .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }

    private var footerBar: some View {
        HStack {
            Button(state.t("popover.all_settings")) {
                state.openSettings()
            }
            .controlSize(.small)

            Spacer()

            Button(state.t("popover.quit")) {
                state.quit()
            }
            .controlSize(.small)
        }
    }
}

// MARK: - Settings Window (Native macOS HIG grouped Forms + NSToolbar tabs)

enum SettingsTab: Int, CaseIterable, Identifiable {
    case general = 0, sensor = 1, buttons = 2, power = 3, device = 4, about = 5
    var id: Int { rawValue }

    var showsSaveFooter: Bool {
        switch self {
        case .sensor, .buttons, .power, .device: return true
        case .general, .about: return false
        }
    }

    var toolbarIdentifier: String {
        switch self {
        case .general: return "tab.general"
        case .sensor: return "tab.sensor"
        case .buttons: return "tab.buttons"
        case .power: return "tab.power"
        case .device: return "tab.device"
        case .about: return "tab.about"
        }
    }

    var titleKey: String {
        switch self {
        case .general: return "tab.general"
        case .sensor: return "tab.sensor"
        case .buttons: return "tab.buttons"
        case .power: return "tab.power"
        case .device: return "tab.device"
        case .about: return "tab.about"
        }
    }

    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .sensor: return "scope"
        case .buttons: return "computermouse"
        case .power: return "bolt.fill"
        case .device: return "cpu"
        case .about: return "info.circle"
        }
    }
}

private struct ScrollIndicatorSuppressor: NSViewRepresentable {
    let tabID: Int

    func makeNSView(context: Context) -> SuppressorView {
        SuppressorView()
    }

    func updateNSView(_ nsView: SuppressorView, context: Context) {
        if nsView.lastTabID != tabID {
            nsView.lastTabID = tabID
            nsView.suppressNow()
        }
    }

    final class SuppressorView: NSView {
        var lastTabID: Int = -1

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            suppressNow()
        }

        func suppressNow() {
            guard let root = window?.contentView else { return }
            hideScrollers(in: root)
        }

        private func hideScrollers(in view: NSView) {
            if let sv = view as? NSScrollView {
                if sv.hasVerticalScroller { sv.hasVerticalScroller = false }
                if sv.hasHorizontalScroller { sv.hasHorizontalScroller = false }
                if let v = sv.verticalScroller, !v.isHidden { v.isHidden = true }
                if let h = sv.horizontalScroller, !h.isHidden { h.isHidden = true }
            }
            for sub in view.subviews {
                hideScrollers(in: sub)
            }
        }
    }
}

struct SettingsWindowView: View {
    @ObservedObject var state: AppState

    private var selectedTab: SettingsTab {
        SettingsTab(rawValue: state.selectedSettingsTab) ?? .sensor
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch selectedTab {
                case .general:
                    GeneralSettingsTab(state: state)
                case .sensor:
                    SensorSettingsTab(state: state)
                case .buttons:
                    ButtonsSettingsTab(state: state)
                case .power:
                    PowerSettingsTab(state: state)
                case .device:
                    DeviceSettingsTab(state: state)
                case .about:
                    AboutSettingsTab(state: state)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ScrollIndicatorSuppressor(tabID: selectedTab.rawValue))

            if selectedTab.showsSaveFooter {
                Divider()
                HStack(spacing: 10) {
                    if let banner = state.banner {
                        let text = banner.resolvedText(language: state.language)
                        let color: Color = {
                            switch banner.kind {
                            case .ok: return .green
                            case .warn: return .orange
                            case .error: return .red
                            case .info: return .accentColor
                            }
                        }()
                        let icon: String = {
                            switch banner.kind {
                            case .ok: return "checkmark.circle.fill"
                            case .warn: return "exclamationmark.triangle.fill"
                            case .error: return "xmark.octagon.fill"
                            case .info: return "info.circle.fill"
                            }
                        }()
                        HStack(spacing: 6) {
                            Image(systemName: icon)
                                .foregroundStyle(color)
                                .font(.caption)
                            Text(text)
                                .font(.caption)
                                .foregroundStyle(color)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .help(text)
                    } else if let id = state.lastIdentity, !id.verifiedWrite {
                        Text(state.t("footer.read_only"))
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .lineLimit(1)
                    } else if state.hasPendingChanges {
                        Text(state.t("footer.unsaved"))
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .lineLimit(1)
                    } else {
                        Text(state.t("footer.auto_backup"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    if state.isApplying {
                        ProgressView()
                            .controlSize(.small)
                    }

                    Button(state.t("footer.refresh_mouse")) {
                        state.refreshFromMouseWithConfirm()
                    }
                    .disabled(state.isBusy || state.isApplying || state.isDisconnected || state.isPermissionDenied)

                    Button(state.t("footer.reset")) {
                        state.resetDraft()
                    }
                    .disabled(!state.hasPendingChanges || state.isApplying)

                    Button(state.t("footer.save")) {
                        state.applyDraft()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!state.hasPendingChanges || !state.canWrite)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(height: 52)
            }
        }
        .frame(minWidth: 700)
    }
}

private struct SensorSettingsTab: View {
    @ObservedObject var state: AppState

    var body: some View {
        if let draft = bindingForDraft() {
            let gen = draft.wrappedValue.gen
            let step = gen == 2 ? 10 : 50
            let minCPI = gen == 2 ? 10 : 50
            let maxCPI = gen == 2 ? 30000 : 26000
            let wired = state.lastIdentity?.isWired ?? false

            Form {
                Section {
                    LabeledContent {
                        HStack(spacing: 12) {
                            Picker(state.t("sensor.stage_count"), selection: draft.levels) {
                                ForEach(1...4, id: \.self) { n in
                                    Text("\(n)").tag(n)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 150)
                            .onChange(of: draft.wrappedValue.levels) { _, newVal in
                                if draft.wrappedValue.activeStage >= newVal {
                                    draft.wrappedValue.activeStage = max(0, newVal - 1)
                                }
                            }
                            Text("\(state.t("sensor.step")) \(step) CPI")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } label: {
                        InfoLabel(state: state, titleKey: "sensor.stage_count", infoKey: "help.stage_count")
                    }

                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                        GridRow {
                            Text("").gridColumnAlignment(.center)
                            Text("").gridColumnAlignment(.leading)
                            Text("X").font(.caption).foregroundStyle(.secondary).gridColumnAlignment(.center)
                            Text("").gridColumnAlignment(.leading)
                            Text("Y").font(.caption).foregroundStyle(.secondary).gridColumnAlignment(.center)
                            Text("").gridColumnAlignment(.leading)
                            Text("X/Y").font(.caption).foregroundStyle(.secondary).gridColumnAlignment(.center)
                        }

                        ForEach(0..<4, id: \.self) { i in
                            let enabled = i < draft.wrappedValue.levels
                            let xyOn = draft.wrappedValue.cpi[i].xyIndependent
                            GridRow {
                                Button {
                                    draft.wrappedValue.activeStage = i
                                } label: {
                                    Image(systemName: draft.wrappedValue.activeStage == i ? "largecircle.fill.circle" : "circle")
                                        .foregroundStyle(stageDotColor(i))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("CPI \(i + 1)")
                                .accessibilityAddTraits(draft.wrappedValue.activeStage == i ? .isSelected : [])
                                .disabled(!enabled)

                                Text("CPI \(i + 1)")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(enabled ? .primary : .tertiary)

                                TextField("X", value: Binding(
                                    get: { draft.wrappedValue.cpi[i].x },
                                    set: { val in
                                        let c = MouseConfig.clampCPI(val, gen: gen)
                                        draft.wrappedValue.cpi[i].x = c
                                        if !draft.wrappedValue.cpi[i].xyIndependent {
                                            draft.wrappedValue.cpi[i].y = c
                                        }
                                    }
                                ), format: .number)
                                .labelsHidden()
                                .textFieldStyle(.roundedBorder)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 78)
                                .accessibilityLabel("CPI \(i + 1) X")
                                .disabled(!enabled)

                                Stepper("", value: Binding(
                                    get: { draft.wrappedValue.cpi[i].x },
                                    set: { val in
                                        let c = MouseConfig.clampCPI(val, gen: gen)
                                        draft.wrappedValue.cpi[i].x = c
                                        if !draft.wrappedValue.cpi[i].xyIndependent {
                                            draft.wrappedValue.cpi[i].y = c
                                        }
                                    }
                                ), in: minCPI...maxCPI, step: step)
                                .labelsHidden()
                                .disabled(!enabled)

                                TextField("Y", value: Binding(
                                    get: { xyOn ? draft.wrappedValue.cpi[i].y : draft.wrappedValue.cpi[i].x },
                                    set: { val in
                                        draft.wrappedValue.cpi[i].y = MouseConfig.clampCPI(val, gen: gen)
                                    }
                                ), format: .number)
                                .labelsHidden()
                                .textFieldStyle(.roundedBorder)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 78)
                                .accessibilityLabel("CPI \(i + 1) Y")
                                .disabled(!enabled || !xyOn)

                                Stepper("", value: Binding(
                                    get: { xyOn ? draft.wrappedValue.cpi[i].y : draft.wrappedValue.cpi[i].x },
                                    set: { val in
                                        draft.wrappedValue.cpi[i].y = MouseConfig.clampCPI(val, gen: gen)
                                    }
                                ), in: minCPI...maxCPI, step: step)
                                .labelsHidden()
                                .disabled(!enabled || !xyOn)

                                Toggle("X/Y", isOn: Binding(
                                    get: { draft.wrappedValue.cpi[i].xyIndependent },
                                    set: { val in
                                        draft.wrappedValue.cpi[i].xyIndependent = val
                                        if !val { draft.wrappedValue.cpi[i].y = draft.wrappedValue.cpi[i].x }
                                    }
                                ))
                                .toggleStyle(.checkbox)
                                .labelsHidden()
                                .accessibilityLabel("CPI \(i + 1) X/Y")
                                .disabled(!enabled)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                } header: {
                    InfoLabel(state: state, titleKey: "sensor.cpi_group", infoKey: "help.cpi_grid")
                }

                Section(state.t("sensor.group")) {
                    if wired {
                        LabeledContent {
                            Text("\(state.t("popover.wired_poll_note")) \(draft.wrappedValue.polling.label(language: state.language))")
                                .foregroundStyle(.secondary)
                        } label: {
                            InfoLabel(state: state, titleKey: "sensor.polling", infoKey: "help.polling")
                        }
                    } else {
                        LabeledContent {
                            Picker(state.t("sensor.polling"), selection: draft.polling) {
                                ForEach(PollingRate.options(forGen: gen, wired: false)) { rate in
                                    Text(rate.label(language: state.language)).tag(rate)
                                }
                            }
                            .labelsHidden()
                            .accessibilityLabel(state.t("sensor.polling"))
                        } label: {
                            InfoLabel(state: state, titleKey: "sensor.polling", infoKey: "help.polling")
                        }
                    }

                    LabeledContent {
                        Picker(state.t("sensor.lod"), selection: draft.lodMM) {
                            ForEach(draft.wrappedValue.lodOptions, id: \.self) { mm in
                                Text(String(format: "%.1f %@", mm, state.t("status.mm"))).tag(mm)
                            }
                        }
                        .labelsHidden()
                        .accessibilityLabel(state.t("sensor.lod"))
                    } label: {
                        InfoLabel(state: state, titleKey: "sensor.lod", infoKey: "help.lod")
                    }

                    LabeledContent {
                        Toggle(state.t("sensor.motion_sync"), isOn: draft.motionSync)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    } label: {
                        InfoLabel(state: state, titleKey: "sensor.motion_sync", infoKey: "help.motion_sync")
                    }

                    LabeledContent {
                        Toggle(state.t("sensor.angle_snap"), isOn: draft.angleSnap)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    } label: {
                        InfoLabel(state: state, titleKey: "sensor.angle_snap", infoKey: "help.angle_snap")
                    }

                    LabeledContent {
                        Toggle(state.t("sensor.ripple"), isOn: draft.ripple)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    } label: {
                        InfoLabel(state: state, titleKey: "sensor.ripple", infoKey: "help.ripple")
                    }

                    if gen == 2 {
                        LabeledContent {
                            Toggle(state.t("sensor.glass"), isOn: Binding(
                                get: { draft.wrappedValue.glass },
                                set: { val in
                                    draft.wrappedValue.glass = val
                                    draft.wrappedValue.sanitizeForGen()
                                }
                            ))
                            .toggleStyle(.switch)
                            .labelsHidden()
                        } label: {
                            InfoLabel(state: state, titleKey: "sensor.glass", infoKey: "help.glass")
                        }

                        LabeledContent {
                            Toggle(state.t("sensor.max_fps"), isOn: draft.maxFps)
                                .toggleStyle(.switch)
                                .labelsHidden()
                        } label: {
                            InfoLabel(state: state, titleKey: "sensor.max_fps", infoKey: "help.max_fps")
                        }

                        LabeledContent {
                            HStack(spacing: 6) {
                                TextField("°", value: Binding(
                                    get: { draft.wrappedValue.angleTuneDegrees },
                                    set: { draft.wrappedValue.angleTuneDegrees = $0 }
                                ), format: .number)
                                .labelsHidden()
                                .textFieldStyle(.roundedBorder)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 60)
                                .accessibilityLabel(state.t("sensor.angle_tune"))
                                Stepper("", value: Binding(
                                    get: { draft.wrappedValue.angleTuneDegrees },
                                    set: { draft.wrappedValue.angleTuneDegrees = $0 }
                                ), in: -127...127, step: 1)
                                .labelsHidden()
                                Text("°")
                                    .foregroundStyle(.secondary)
                            }
                        } label: {
                            InfoLabel(state: state, titleKey: "sensor.angle_tune", infoKey: "help.angle_tune")
                        }
                    }

                    LabeledContent {
                        // Wire byte 0x08 is inverted in firmware: 0x00 = LED disabled on lift-off, 0x01 = LED enabled.
                        Toggle(state.t("sensor.led_liftoff"), isOn: Binding(
                            get: { !draft.wrappedValue.ledLiftoff },
                            set: { draft.wrappedValue.ledLiftoff = !$0 }
                        ))
                        .toggleStyle(.switch)
                        .labelsHidden()
                    } label: {
                        InfoLabel(state: state, titleKey: "sensor.led_liftoff", infoKey: "help.led_liftoff")
                    }
                }
            }
            .formStyle(.grouped)
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        } else {
            emptyConfigView(state: state)
        }
    }

    private func bindingForDraft() -> Binding<MouseConfig>? {
        guard let initial = state.draftConfig else { return nil }
        return Binding(
            get: { state.draftConfig ?? initial },
            set: { if state.draftConfig != nil { state.draftConfig = $0 } }
        )
    }
}

private struct ButtonsSettingsTab: View {
    @ObservedObject var state: AppState

    private var filterOptions: [(UInt8, String)] {
        var opts: [(UInt8, String)] = [(0, state.t("status.off"))]
        let unit = state.t("status.ms")
        for ms in UInt8(1)...UInt8(25) {
            opts.append((ms, "\(ms) \(unit)"))
        }
        opts.append((0xF0, "GX Safe"))
        opts.append((0xF1, "GX Speed"))
        return opts
    }

    var body: some View {
        if let initial = state.draftConfig {
            let draft = Binding(
                get: { state.draftConfig ?? initial },
                set: { if state.draftConfig != nil { state.draftConfig = $0 } }
            )
            Form {
                Section(state.t("buttons.global_filters")) {
                    LabeledContent {
                        Toggle(state.t("buttons.slamclick"), isOn: draft.slamclick)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    } label: {
                        InfoLabel(state: state, titleKey: "buttons.slamclick", infoKey: "help.slamclick")
                    }
                    if draft.wrappedValue.gen == 2 {
                        LabeledContent {
                            Toggle(state.t("buttons.multiclick"), isOn: draft.multiclick)
                                .toggleStyle(.switch)
                                .labelsHidden()
                        } label: {
                            InfoLabel(state: state, titleKey: "buttons.multiclick", infoKey: "help.multiclick")
                        }
                    } else {
                        LabeledContent {
                            Toggle(state.t("buttons.jitter"), isOn: draft.jitter)
                                .toggleStyle(.switch)
                                .labelsHidden()
                        } label: {
                            InfoLabel(state: state, titleKey: "buttons.jitter", infoKey: "help.jitter")
                        }
                    }
                }

                Section {
                    ForEach(0..<draft.wrappedValue.buttons.count, id: \.self) { i in
                        let btn = draft.wrappedValue.buttons[i]
                        LabeledContent {
                            if i < 5 {
                                Picker(btn.name(language: state.language), selection: Binding(
                                    get: { draft.wrappedValue.buttons[i].filter },
                                    set: { draft.wrappedValue.buttons[i].filter = $0 }
                                )) {
                                    ForEach(filterOptions, id: \.0) { pair in
                                        Text(pair.1).tag(pair.0)
                                    }
                                }
                                .labelsHidden()
                                .fixedSize()
                                .accessibilityLabel(btn.name(language: state.language))
                            } else {
                                Text("—")
                                    .foregroundStyle(.tertiary)
                            }
                        } label: {
                            let btnName = btn.name(language: state.language)
                            let mapping = btn.mappingSummary(language: state.language)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(btnName)
                                if mapping != btnName {
                                    Text("→ \(mapping)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } header: {
                    InfoLabel(state: state, titleKey: "buttons.list_group", infoKey: "help.button_filter")
                } footer: {
                    Text(state.t("buttons.remap_note"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        } else {
            emptyConfigView(state: state)
        }
    }
}

private struct PowerSettingsTab: View {
    @ObservedObject var state: AppState

    var body: some View {
        if let initial = state.draftConfig {
            let draft = Binding(
                get: { state.draftConfig ?? initial },
                set: { if state.draftConfig != nil { state.draftConfig = $0 } }
            )
            Form {
                Section(state.t("preset.group")) {
                    LabeledContent {
                        HStack(spacing: 8) {
                            Button(state.t("preset.office_eco")) {
                                state.applyOfficePreset(pollingRate: .hz1000Eco)
                            }
                            .disabled(!state.canWrite)
                            Button(state.t("preset.office_125")) {
                                state.applyOfficePreset(pollingRate: .hz125Office)
                            }
                            .disabled(!state.canWrite)
                        }
                    } label: {
                        InfoLabel(state: state, titleKey: "preset.office_label", infoKey: "help.preset_office")
                    }

                    LabeledContent {
                        Menu(state.t("preset.load_menu")) {
                            Button(state.t("preset.defaults")) { state.applyPresetToDraft(.defaults) }
                            Divider()
                            Button(state.t("preset.fps")) { state.applyPresetToDraft(.fps) }
                            Button(state.t("preset.moba")) { state.applyPresetToDraft(.moba) }
                            Button(state.t("preset.drawing")) { state.applyPresetToDraft(.drawing) }
                        }
                        .fixedSize()
                        .disabled(!state.canWrite || state.draftConfig == nil)
                    } label: {
                        InfoLabel(state: state, titleKey: "preset.load_label", infoKey: "help.preset_load")
                    }
                }

                Section(state.t("power.saving_group")) {
                    LabeledContent {
                        Toggle(state.t("power.saving_enable"), isOn: draft.powerSaving.enabled)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    } label: {
                        InfoLabel(state: state, titleKey: "power.saving_enable", infoKey: "help.power_saving")
                    }
                    LabeledContent(state.t("power.inactive_after")) {
                        HStack(spacing: 10) {
                            Slider(value: Binding(
                                get: { Double(draft.wrappedValue.powerSaving.minutes) },
                                set: { draft.wrappedValue.powerSaving.minutes = Int($0.rounded()) }
                            ), in: 1...120)
                            Text("\(draft.wrappedValue.powerSaving.minutes) \(state.t("status.min"))")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 58, alignment: .trailing)
                        }
                        .disabled(!draft.wrappedValue.powerSaving.enabled)
                    }
                }

                Section(state.t("power.deep_group")) {
                    LabeledContent {
                        Toggle(state.t("power.deep_enable"), isOn: draft.deepSleep.enabled)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    } label: {
                        InfoLabel(state: state, titleKey: "power.deep_enable", infoKey: "help.deep_sleep")
                    }
                    LabeledContent(state.t("power.inactive_after")) {
                        HStack(spacing: 10) {
                            Slider(value: Binding(
                                get: { Double(draft.wrappedValue.deepSleep.minutes) },
                                set: { draft.wrappedValue.deepSleep.minutes = Int($0.rounded()) }
                            ), in: 1...120)
                            Text("\(draft.wrappedValue.deepSleep.minutes) \(state.t("status.min"))")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 58, alignment: .trailing)
                        }
                        .disabled(!draft.wrappedValue.deepSleep.enabled)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        } else {
            emptyConfigView(state: state)
        }
    }
}

private struct GeneralSettingsTab: View {
    @ObservedObject var state: AppState

    var body: some View {
        let hasPermission = EndgameHIDReader.hasListenEventPermission()
        Form {
            Section(state.t("device.app_group")) {
                LabeledContent {
                    Picker(state.t("device.language"), selection: $state.language) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .accessibilityLabel(state.t("device.language"))
                } label: {
                    InfoLabel(state: state, titleKey: "device.language", infoKey: "help.language")
                }

                LabeledContent {
                    Picker(state.t("device.poll_interval"), selection: $state.pollInterval) {
                        Text("30 \(state.t("device.sec"))").tag(30.0)
                        Text("1 \(state.t("status.min"))").tag(60.0)
                        Text("2 \(state.t("status.min"))").tag(120.0)
                        Text("5 \(state.t("status.min"))").tag(300.0)
                    }
                    .labelsHidden()
                    .accessibilityLabel(state.t("device.poll_interval"))
                } label: {
                    InfoLabel(state: state, titleKey: "device.poll_interval", infoKey: "help.poll_interval")
                }

                LabeledContent {
                    Toggle(state.t("device.launch_login"), isOn: Binding(
                        get: { state.launchAtLogin },
                        set: { state.toggleLaunchAtLogin($0) }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                } label: {
                    InfoLabel(state: state, titleKey: "device.launch_login", infoKey: "help.launch_login")
                }
            }

            Section(state.t("power.notify_group")) {
                LabeledContent {
                    Toggle(state.t("power.notify_enable"), isOn: $state.notifyLowBattery)
                        .toggleStyle(.switch)
                        .labelsHidden()
                } label: {
                    InfoLabel(state: state, titleKey: "power.notify_enable", infoKey: "help.notify_low")
                }
                LabeledContent(state.t("power.notify_threshold")) {
                    HStack(spacing: 10) {
                        Slider(value: Binding(
                            get: { Double(state.lowBatteryThreshold) },
                            set: { state.lowBatteryThreshold = Int(($0 / 5.0).rounded() * 5.0) }
                        ), in: 10...30)
                        Text("\(state.lowBatteryThreshold)%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 58, alignment: .trailing)
                    }
                    .disabled(!state.notifyLowBattery)
                }
            }

            Section(state.t("device.permission")) {
                LabeledContent(state.t("device.permission")) {
                    HStack(spacing: 10) {
                        Text(hasPermission ? state.t("perm.granted") : state.t("perm.denied"))
                            .foregroundStyle(hasPermission ? .green : .red)
                        Button(state.t("device.open_perm")) {
                            state.openInputMonitoring()
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
    }
}

private struct DeviceSettingsTab: View {
    @ObservedObject var state: AppState

    var body: some View {
        Form {
            Section(state.t("device.info_group")) {
                LabeledContent(state.t("device.model")) {
                    Text(state.lastIdentity?.name ?? "—")
                        .textSelection(.enabled)
                }
                LabeledContent(state.t("device.usb_id")) {
                    Text(state.lastIdentity.map { String(format: "0x%04X:0x%04X", EndgameGearModel.vendorID, $0.usbPID) } ?? "—")
                        .monospaced()
                        .textSelection(.enabled)
                }
                LabeledContent(state.t("device.mouse_pid")) {
                    Text(state.lastIdentity.map { String(format: "0x%04X (gen %d)", $0.mousePID, $0.gen) } ?? "—")
                        .monospaced()
                        .textSelection(.enabled)
                }
                LabeledContent(state.t("device.mouse_fw")) {
                    Text(state.lastIdentity?.mouseFW ?? "—")
                        .monospacedDigit()
                        .textSelection(.enabled)
                }
                LabeledContent(state.t("device.dongle_fw")) {
                    Text(state.lastIdentity?.dongleFW ?? "—")
                        .monospacedDigit()
                        .textSelection(.enabled)
                }
            }

            Section(state.t("device.tools_group")) {
                LabeledContent {
                    HStack(spacing: 8) {
                        Button(state.t("device.export_backup")) {
                            state.exportBackupNow()
                        }
                        .disabled(state.liveConfig == nil)
                        Button(state.t("device.import_backup")) {
                            state.importBackupFromDisk()
                        }
                        .disabled(state.draftConfig == nil)
                        Button(state.t("device.open_backups")) {
                            state.openBackupsFolder()
                        }
                    }
                } label: {
                    InfoLabel(state: state, titleKey: "device.backups_label", infoKey: "help.backups")
                }
                LabeledContent {
                    HStack(spacing: 8) {
                        Button(state.t("device.pair_dongle")) {
                            state.pairDongleWithConfirm(defaultMode: false)
                        }
                        .disabled(state.isPermissionDenied || state.isDisconnected || state.isBusy || state.isApplying)
                        Button(state.t("device.pair_default")) {
                            state.pairDongleWithConfirm(defaultMode: true)
                        }
                        .disabled(state.isPermissionDenied || state.isDisconnected || state.isBusy || state.isApplying)
                        Button(state.t("device.pair_data")) {
                            state.readPairData()
                        }
                        .disabled(state.isPermissionDenied || state.isDisconnected || state.isBusy || state.isApplying)
                    }
                } label: {
                    InfoLabel(state: state, titleKey: "device.pairing_label", infoKey: "help.pairing")
                }
                LabeledContent {
                    Button(state.t("device.factory_reset"), role: .destructive) {
                        state.factoryResetWithConfirm()
                    }
                    .disabled(!state.canWrite)
                } label: {
                    InfoLabel(state: state, titleKey: "device.reset_label", infoKey: "help.factory_reset")
                }
                LabeledContent {
                    HStack(spacing: 8) {
                        Button(state.t("device.copy_diag")) {
                            state.copyDiagnostics()
                        }
                        Button(state.t("device.open_web")) {
                            state.openWebConfigurator()
                        }
                    }
                } label: {
                    InfoLabel(state: state, titleKey: "device.diag_label", infoKey: "help.diag")
                }
            }
        }
        .formStyle(.grouped)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
    }
}

private struct AboutSettingsTab: View {
    @ObservedObject var state: AppState

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    if let icon = NSApp.applicationIconImage {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 64, height: 64)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("EggControl")
                            .font(.title2.weight(.semibold))
                        Text("\(state.t("about.version")) \(state.appVersion) (\(state.appBuild))")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                        Text(state.t("about.tagline"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 6)
            }

            Section(state.t("about.links_group")) {
                LabeledContent(state.t("about.updates_label")) {
                    HStack(spacing: 8) {
                        if state.isCheckingUpdates {
                            ProgressView()
                                .controlSize(.small)
                        } else if let msg = state.updateCheckMessage {
                            Text(msg)
                                .font(.caption)
                                .foregroundStyle(state.latestAvailableVersion != nil ? .green : .secondary)
                                .lineLimit(1)
                                .help(msg)
                        }
                        if state.latestAvailableVersion != nil {
                            Button(state.t("about.open_releases")) {
                                state.openReleasesURL()
                            }
                        }
                        Button(state.t("about.check_updates")) {
                            state.checkForUpdates()
                        }
                        .disabled(state.isCheckingUpdates)
                    }
                }
                LabeledContent(state.t("about.repo_label")) {
                    HStack(spacing: 8) {
                        Button(state.t("about.open_github")) {
                            state.openRepoURL()
                        }
                        Button(state.t("about.open_releases")) {
                            state.openReleasesURL()
                        }
                    }
                }
                LabeledContent(state.t("about.feedback_label")) {
                    Button(state.t("about.report_issue")) {
                        state.openIssuesURL()
                    }
                }
            }

            Section {
                LabeledContent {
                    Button {
                        state.openSponsorsURL()
                    } label: {
                        Label(state.t("about.sponsor_button"), systemImage: "heart.fill")
                    }
                    .tint(.pink)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.t("about.support_title"))
                        Text(state.t("about.support_note"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text(state.t("about.support_group"))
            } footer: {
                Text(state.t("about.disclaimer"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
    }
}

@MainActor
private func emptyConfigView(state: AppState) -> some View {
    VStack(spacing: 10) {
        Image(systemName: "computermouse")
            .font(.system(size: 36))
            .foregroundStyle(.secondary)
        Text(state.t("sensor.empty_title"))
            .font(.headline)
        Text(state.t("sensor.empty_body"))
            .font(.caption)
            .foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .padding(24)
}
