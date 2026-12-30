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

    var color: Color {
        switch banner.kind {
        case .ok: return .green
        case .warn: return .orange
        case .error: return .red
        case .info: return .accentColor
        }
    }

    var icon: String {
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
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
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
                    .fill(.quaternary)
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
                if state.isBusy || state.isApplying {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .buttonStyle(.borderless)
            .help(state.t("popover.refresh"))
            .disabled(state.isBusy || state.isApplying)

            Button {
                state.openSettings()
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .buttonStyle(.borderless)
            .help(state.t("popover.open_settings_help"))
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
            HStack {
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
        .padding(10)
        .background(.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    private var batteryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                if let b = state.lastBattery {
                    if b.isCharging && b.percent < 100 && !state.isAsleep {
                        // Official v1.02 tool hides raw % while charging (<100%) because voltage climbs under charge.
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 20, weight: .bold))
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
                            .fill(.quaternary)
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
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
    }

    private func quickControlsCard(cfg: MouseConfig) -> some View {
        let wired = state.lastIdentity?.isWired ?? false
        let primaryRates: [PollingRate] = [.hz1000, .hz2000, .hz4000]
        return VStack(alignment: .leading, spacing: 10) {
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
                        ForEach(primaryRates) { rate in
                            let selected = cfg.polling == rate
                            Button {
                                state.quickApply { $0.polling = rate }
                            } label: {
                                Text(rate.shortLabel)
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 4)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(selected ? .accentColor : .gray.opacity(0.28))
                            .foregroundStyle(selected ? .white : .primary)
                            .controlSize(.small)
                            .disabled(!state.canWrite)
                        }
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
                                Image(systemName: "ellipsis")
                                    .frame(width: 24, height: 22)
                            }
                            .menuStyle(.borderlessButton)
                            .disabled(!state.canWrite)
                        }
                    }
                }
            }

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
                                    .font(.caption2.monospacedDigit().weight(selected ? .bold : .regular))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(selected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(selected ? Color.accentColor : Color.clear, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(!state.canWrite)
                    }
                }
            }

            HStack(spacing: 6) {
                QuickChip(title: state.t("sensor.motion_sync"), isOn: cfg.motionSync, enabled: state.canWrite) {
                    state.quickApply { $0.motionSync.toggle() }
                }
                if cfg.gen == 2 {
                    QuickChip(title: state.t("sensor.glass"), isOn: cfg.glass, enabled: state.canWrite) {
                        state.quickApply {
                            $0.glass.toggle()
                            $0.sanitizeForGen()
                        }
                    }
                }
            }
            HStack(spacing: 6) {
                QuickChip(title: state.t("sensor.angle_snap"), isOn: cfg.angleSnap, enabled: state.canWrite) {
                    state.quickApply { $0.angleSnap.toggle() }
                }
                QuickChip(title: state.t("sensor.ripple"), isOn: cfg.ripple, enabled: state.canWrite) {
                    state.quickApply { $0.ripple.toggle() }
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
                Spacer()
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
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

private struct QuickChip: View {
    let title: String
    let isOn: Bool
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Circle()
                    .fill(isOn ? Color.accentColor : Color.secondary.opacity(0.4))
                    .frame(width: 6, height: 6)
                Text(title)
                    .font(.caption2.weight(.medium))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(isOn ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

// MARK: - Settings Window

private enum SettingsTab: Int, CaseIterable, Identifiable {
    case sensor = 0, buttons = 1, power = 2, device = 3
    var id: Int { rawValue }

    var titleKey: String {
        switch self {
        case .sensor: return "tab.sensor"
        case .buttons: return "tab.buttons"
        case .power: return "tab.power"
        case .device: return "tab.device"
        }
    }

    var icon: String {
        switch self {
        case .sensor: return "scope"
        case .buttons: return "computermouse"
        case .power: return "bolt.fill"
        case .device: return "gearshape"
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
            HStack(spacing: 6) {
                ForEach(SettingsTab.allCases) { tab in
                    let isSelected = (selectedTab == tab)
                    Button {
                        state.selectedSettingsTab = tab.rawValue
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: tab.icon)
                                .font(.caption)
                            Text(state.t(tab.titleKey))
                                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .foregroundStyle(isSelected ? .white : .primary)
                        .background(
                            isSelected ? Color.accentColor : Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            Group {
                switch selectedTab {
                case .sensor:
                    SensorSettingsTab(state: state)
                case .buttons:
                    ButtonsSettingsTab(state: state)
                case .power:
                    PowerSettingsTab(state: state)
                case .device:
                    DeviceSettingsTab(state: state)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let banner = state.banner {
                BannerStrip(banner: banner, language: state.language)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }

            Divider()
            HStack(spacing: 10) {
                if state.hasPendingChanges {
                    Text(state.t("footer.unsaved"))
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else if let id = state.lastIdentity, !id.verifiedWrite {
                    Text(state.t("footer.read_only"))
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else {
                    Text(state.t("footer.auto_backup"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(state.t("footer.refresh_mouse")) {
                    state.refresh(includeConfig: true)
                }
                .disabled(state.isBusy || state.isApplying)

                if state.hasPendingChanges {
                    Button(state.t("footer.reset")) {
                        state.resetDraft()
                    }
                    .disabled(state.isApplying)
                }

                Button(state.isApplying ? state.t("footer.saving") : state.t("footer.save")) {
                    state.applyDraft()
                }
                .buttonStyle(.borderedProminent)
                .tint((state.hasPendingChanges && state.canWrite) ? .accentColor : .gray.opacity(0.4))
                .disabled(!state.hasPendingChanges || !state.canWrite)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(width: 600, height: 575)
    }
}

private struct SensorSettingsTab: View {
    @ObservedObject var state: AppState

    var body: some View {
        ScrollView {
            if let draft = bindingForDraft() {
                let gen = draft.wrappedValue.gen
                let step = gen == 2 ? 10 : 50
                let minCPI = gen == 2 ? 10 : 50
                let maxCPI = gen == 2 ? 30000 : 26000
                let wired = state.lastIdentity?.isWired ?? false

                VStack(alignment: .leading, spacing: 14) {
                    GroupBox(state.t("sensor.cpi_group")) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(state.t("sensor.stage_count"))
                                Picker("", selection: draft.levels) {
                                    ForEach(1...4, id: \.self) { n in
                                        Text("\(n)").tag(n)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 160)
                                .onChange(of: draft.wrappedValue.levels) { _, newVal in
                                    if draft.wrappedValue.activeStage >= newVal {
                                        draft.wrappedValue.activeStage = max(0, newVal - 1)
                                    }
                                }
                                Spacer()
                                Text("\(state.t("sensor.step")) \(step) CPI")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            ForEach(0..<4, id: \.self) { i in
                                let enabled = i < draft.wrappedValue.levels
                                HStack(spacing: 8) {
                                    Button {
                                        draft.wrappedValue.activeStage = i
                                    } label: {
                                        Image(systemName: draft.wrappedValue.activeStage == i ? "largecircle.fill.circle" : "circle")
                                            .foregroundStyle(stageDotColor(i))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(!enabled)

                                    Text("CPI \(i + 1)")
                                        .font(.subheadline.monospacedDigit())
                                        .frame(width: 48, alignment: .leading)

                                    Toggle("X/Y", isOn: Binding(
                                        get: { draft.wrappedValue.cpi[i].xyIndependent },
                                        set: { val in
                                            draft.wrappedValue.cpi[i].xyIndependent = val
                                            if !val { draft.wrappedValue.cpi[i].y = draft.wrappedValue.cpi[i].x }
                                        }
                                    ))
                                    .toggleStyle(.checkbox)
                                    .disabled(!enabled)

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
                                    .frame(width: 74)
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

                                    if draft.wrappedValue.cpi[i].xyIndependent {
                                        Text("Y:")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        TextField("Y", value: Binding(
                                            get: { draft.wrappedValue.cpi[i].y },
                                            set: { val in
                                                draft.wrappedValue.cpi[i].y = MouseConfig.clampCPI(val, gen: gen)
                                            }
                                        ), format: .number)
                                        .frame(width: 74)
                                        .disabled(!enabled)
                                    }

                                    Spacer()
                                }
                                .opacity(enabled ? 1.0 : 0.45)
                            }
                        }
                        .padding(6)
                    }

                    GroupBox(state.t("sensor.group")) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(state.t("sensor.polling"))
                                Picker("", selection: draft.polling) {
                                    ForEach(PollingRate.options(forGen: gen, wired: false)) { rate in
                                        Text(rate.label(language: state.language)).tag(rate)
                                    }
                                }
                                .frame(width: 175)
                                .disabled(wired)
                                Spacer()
                                Text(state.t("sensor.lod"))
                                Picker("", selection: draft.lodMM) {
                                    ForEach(draft.wrappedValue.lodOptions, id: \.self) { mm in
                                        Text(String(format: "%.1f %@", mm, state.t("status.mm"))).tag(mm)
                                    }
                                }
                                .frame(width: 105)
                            }

                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                                Toggle(state.t("sensor.motion_sync"), isOn: draft.motionSync)
                                Toggle(state.t("sensor.angle_snap"), isOn: draft.angleSnap)
                                Toggle(state.t("sensor.ripple"), isOn: draft.ripple)
                                if gen == 2 {
                                    Toggle(state.t("sensor.glass"), isOn: Binding(
                                        get: { draft.wrappedValue.glass },
                                        set: { val in
                                            draft.wrappedValue.glass = val
                                            draft.wrappedValue.sanitizeForGen()
                                        }
                                    ))
                                    Toggle(state.t("sensor.max_fps"), isOn: draft.maxFps)
                                }
                                Toggle(state.t("sensor.led_liftoff"), isOn: draft.ledLiftoff)
                            }
                        }
                        .padding(6)
                    }
                }
                .padding(16)
            } else {
                emptyConfigView
            }
        }
    }

    private func bindingForDraft() -> Binding<MouseConfig>? {
        guard let initial = state.draftConfig else { return nil }
        return Binding(
            get: { state.draftConfig ?? initial },
            set: { if state.draftConfig != nil { state.draftConfig = $0 } }
        )
    }

    private var emptyConfigView: some View {
        VStack(spacing: 10) {
            Image(systemName: "computermouse")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(state.t("sensor.empty_title"))
                .font(.headline)
            Text(state.t("sensor.empty_body"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 300)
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
        ScrollView {
            if let initial = state.draftConfig {
                let draft = Binding(
                    get: { state.draftConfig ?? initial },
                    set: { if state.draftConfig != nil { state.draftConfig = $0 } }
                )
                VStack(alignment: .leading, spacing: 14) {
                    GroupBox(state.t("buttons.global_filters")) {
                        HStack(spacing: 20) {
                            Toggle(state.t("buttons.slamclick"), isOn: draft.slamclick)
                            if draft.wrappedValue.gen == 2 {
                                Toggle(state.t("buttons.multiclick"), isOn: draft.multiclick)
                            } else {
                                Toggle(state.t("buttons.jitter"), isOn: draft.jitter)
                            }
                            Spacer()
                        }
                        .padding(6)
                    }

                    GroupBox(state.t("buttons.list_group")) {
                        VStack(spacing: 6) {
                            ForEach(0..<draft.wrappedValue.buttons.count, id: \.self) { i in
                                let btn = draft.wrappedValue.buttons[i]
                                HStack {
                                    Text(btn.name(language: state.language))
                                        .font(.subheadline)
                                        .frame(width: 100, alignment: .leading)
                                    Text(btn.mappingSummary(language: state.language))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    if i < 5 {
                                        Picker("", selection: Binding(
                                            get: { draft.wrappedValue.buttons[i].filter },
                                            set: { draft.wrappedValue.buttons[i].filter = $0 }
                                        )) {
                                            ForEach(filterOptions, id: \.0) { pair in
                                                Text(pair.1).tag(pair.0)
                                            }
                                        }
                                        .accessibilityLabel(btn.name(language: state.language))
                                        .frame(width: 112)
                                    } else {
                                        Text("—")
                                            .font(.caption)
                                            .foregroundStyle(.tertiary)
                                            .frame(width: 112)
                                    }
                                }
                                if i < draft.wrappedValue.buttons.count - 1 {
                                    Divider()
                                }
                            }
                        }
                        .padding(6)
                    }

                    Text(state.t("buttons.remap_note"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
            } else {
                Text(state.t("sensor.empty_title"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 300)
            }
        }
    }
}

private struct PowerSettingsTab: View {
    @ObservedObject var state: AppState

    var body: some View {
        ScrollView {
            if let initial = state.draftConfig {
                let draft = Binding(
                    get: { state.draftConfig ?? initial },
                    set: { if state.draftConfig != nil { state.draftConfig = $0 } }
                )
                VStack(alignment: .leading, spacing: 14) {
                    GroupBox(state.t("power.saving_group")) {
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(state.t("power.saving_enable"), isOn: draft.powerSaving.enabled)
                            HStack {
                                Text(state.t("power.inactive_after"))
                                Slider(value: Binding(
                                    get: { Double(draft.wrappedValue.powerSaving.minutes) },
                                    set: { draft.wrappedValue.powerSaving.minutes = Int($0.rounded()) }
                                ), in: 1...120, step: 1)
                                Text("\(draft.wrappedValue.powerSaving.minutes) \(state.t("status.min"))")
                                    .monospacedDigit()
                                    .frame(width: 68, alignment: .trailing)
                            }
                            .disabled(!draft.wrappedValue.powerSaving.enabled)
                        }
                        .padding(6)
                    }

                    GroupBox(state.t("power.deep_group")) {
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(state.t("power.deep_enable"), isOn: draft.deepSleep.enabled)
                            HStack {
                                Text(state.t("power.inactive_after"))
                                Slider(value: Binding(
                                    get: { Double(draft.wrappedValue.deepSleep.minutes) },
                                    set: { draft.wrappedValue.deepSleep.minutes = Int($0.rounded()) }
                                ), in: 1...120, step: 1)
                                Text("\(draft.wrappedValue.deepSleep.minutes) \(state.t("status.min"))")
                                    .monospacedDigit()
                                    .frame(width: 68, alignment: .trailing)
                            }
                            .disabled(!draft.wrappedValue.deepSleep.enabled)
                        }
                        .padding(6)
                    }

                    GroupBox(state.t("power.notify_group")) {
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(state.t("power.notify_enable"), isOn: $state.notifyLowBattery)
                            HStack {
                                Text(state.t("power.notify_threshold"))
                                Slider(value: Binding(
                                    get: { Double(state.lowBatteryThreshold) },
                                    set: { state.lowBatteryThreshold = Int($0.rounded()) }
                                ), in: 10...30, step: 5)
                                Text("\(state.lowBatteryThreshold)%")
                                    .monospacedDigit()
                                    .frame(width: 44, alignment: .trailing)
                            }
                            .disabled(!state.notifyLowBattery)
                        }
                        .padding(6)
                    }
                }
                .padding(16)
            } else {
                Text(state.t("sensor.empty_title"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 300)
            }
        }
    }
}

private struct DeviceSettingsTab: View {
    @ObservedObject var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox(state.t("device.info_group")) {
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                        GridRow {
                            Text(state.t("device.model")).foregroundStyle(.secondary)
                            Text(state.lastIdentity?.name ?? "—")
                        }
                        GridRow {
                            Text(state.t("device.usb_id")).foregroundStyle(.secondary)
                            Text(state.lastIdentity.map { String(format: "0x%04X:0x%04X", EndgameGearModel.vendorID, $0.usbPID) } ?? "—")
                                .monospaced()
                        }
                        GridRow {
                            Text(state.t("device.mouse_pid")).foregroundStyle(.secondary)
                            Text(state.lastIdentity.map { String(format: "0x%04X (gen %d)", $0.mousePID, $0.gen) } ?? "—")
                                .monospaced()
                        }
                        GridRow {
                            Text(state.t("device.mouse_fw")).foregroundStyle(.secondary)
                            Text(state.lastIdentity?.mouseFW ?? "—")
                        }
                        GridRow {
                            Text(state.t("device.dongle_fw")).foregroundStyle(.secondary)
                            Text(state.lastIdentity?.dongleFW ?? "—")
                        }
                        GridRow {
                            Text(state.t("device.permission")).foregroundStyle(.secondary)
                            Text(EndgameHIDReader.hasListenEventPermission() ? state.t("perm.granted") : state.t("perm.denied"))
                                .foregroundStyle(EndgameHIDReader.hasListenEventPermission() ? .green : .red)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                }

                GroupBox(state.t("device.app_group")) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(state.t("device.language"))
                            Picker("", selection: $state.language) {
                                ForEach(AppLanguage.allCases) { lang in
                                    Text(lang.displayName).tag(lang)
                                }
                            }
                            .frame(width: 170)
                            Spacer()
                        }
                        HStack {
                            Text(state.t("device.poll_interval"))
                            Picker("", selection: $state.pollInterval) {
                                Text("30 \(state.t("device.sec"))").tag(30.0)
                                Text("1 \(state.t("status.min"))").tag(60.0)
                                Text("2 \(state.t("status.min"))").tag(120.0)
                                Text("5 \(state.t("status.min"))").tag(300.0)
                            }
                            .frame(width: 120)
                            Spacer()
                        }
                        Toggle(state.t("device.launch_login"), isOn: Binding(
                            get: { state.launchAtLogin },
                            set: { state.toggleLaunchAtLogin($0) }
                        ))
                    }
                    .padding(6)
                }

                GroupBox(state.t("device.tools_group")) {
                    VStack(spacing: 8) {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            Button {
                                state.exportBackupNow()
                            } label: {
                                Text(state.t("device.export_backup"))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity)
                            }
                            .disabled(state.liveConfig == nil)

                            Button {
                                state.openBackupsFolder()
                            } label: {
                                Text(state.t("device.open_backups"))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity)
                            }

                            Button {
                                state.copyDiagnostics()
                            } label: {
                                Text(state.t("device.copy_diag"))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity)
                            }
                        }

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            Button {
                                state.openWebConfigurator()
                            } label: {
                                Text(state.t("device.open_web"))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                    .frame(maxWidth: .infinity)
                            }

                            Button {
                                state.openInputMonitoring()
                            } label: {
                                Text(state.t("device.open_perm"))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .padding(6)
                }
            }
            .padding(16)
        }
    }
}
