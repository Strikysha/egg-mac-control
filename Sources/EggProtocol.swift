import Foundation

// MARK: - Protocol constants (Endgame Gear 4K wireless family, VID 0x3367)

enum EndgameGearModel {
    static let vendorID: Int = 0x3367
    static let vendorUsagePage: Int = 0xFF01
    static let vendorUsage: Int = 0x0002

    static let reportIDCmd: UInt8 = 0xA1
    static let reportIDBulk: UInt8 = 0xA0
    static let reportSizeCmd: Int = 64
    static let reportSizeBulk: Int = 1041
    static let blobSize: Int = 1024

    static let cmdDongleFW: UInt8 = 0x0D
    static let cmdMouseInfo: UInt8 = 0x0E
    static let cmdProbe: UInt8 = 0x0F
    static let cmdReadBlob: UInt8 = 0x12
    static let cmdFactoryReset: UInt8 = 0x13
    static let cmdWriteSensor: UInt8 = 0x14
    static let cmdWritePower: UInt8 = 0x15
    static let cmdPairDongle: UInt8 = 0x70
    static let cmdPairDefault: UInt8 = 0x71
    static let cmdGetPairData: UInt8 = 0x72
    static let cmdBattery: UInt8 = 0xB4

    static let targetDefault: UInt8 = 0x00
    static let targetWrite: UInt8 = 0x0F
    static let probeTargetMouse: UInt8 = 0x0F
    static let probeTargetAlt: UInt8 = 0x01

    static let statusOK: UInt8 = 0x01
    static let statusBusy: UInt8 = 0x03
    static let statusNotApplicable: UInt8 = 0x07
    static let statusAsleep: UInt8 = 0x08
    static let statusUnreachableAlt: UInt8 = 0x11

    static let wirelessPIDs: [Int: String] = [
        0x1970: "HS Dongle",
        0x1969: "Dongle (0x1969)"
    ]

    /// Known 4K wireless family PIDs + experimental read-only 8K wired PIDs: (display name, generation, verifiedWrite)
    /// 8K wired models share the 0xFF01 interface and 1024B blob layout, but use 0x11 full-block write (kept read-only for safety).
    static let mousePIDs: [Int: (name: String, gen: Int, verifiedWrite: Bool)] = [
        0x1982: ("XM2w 4k v2", 2, true),
        0x1981: ("XM2w 4k v2", 2, true),
        0x1984: ("OP1w 4k v2", 2, true),
        0x1983: ("OP1w 4k v2 (0x1983)", 2, false),
        0x1968: ("XM2w 4k", 1, true),
        0x1967: ("XM2w 4k (0x1967)", 1, false),
        0x1972: ("OP1w 4k", 1, true),
        0x1971: ("OP1w 4k (0x1971)", 1, false),
        // Experimental read-only 8K wired family (same 0xFF01 / 1024B read layout)
        0x1980: ("XM2 8k v2 (read-only)", 2, false),
        0x1978: ("OP1 8k v2 (read-only)", 2, false),
        0x1966: ("XM2 8k (read-only)", 1, false),
        0x1964: ("OP1 8k (read-only)", 1, false)
    ]

    static var supportedUSBPIDs: [Int] {
        // Prefer wired PIDs when both cable and dongle are connected.
        return mousePIDs.keys.sorted() + wirelessPIDs.keys.sorted()
    }

    static func isWired(pid: Int) -> Bool {
        mousePIDs[pid] != nil
    }

    static func formatFW(major: UInt8, minor: UInt8) -> String {
        String(format: "%d.%02x", major, minor)
    }

    static func makeCommand(cmd: UInt8, target: UInt8 = targetDefault, payload: [UInt8]? = nil, lenByte: UInt8? = nil) -> [UInt8] {
        var packet = [UInt8](repeating: 0, count: reportSizeCmd)
        packet[0] = reportIDCmd
        packet[1] = cmd
        packet[2] = target
        packet[3] = lenByte ?? UInt8(payload?.count ?? 0)
        if let payload {
            let maxLen = min(payload.count, reportSizeCmd - 16)
            for i in 0..<maxLen {
                packet[16 + i] = payload[i]
            }
        }
        return packet
    }

    static func normalizeReport(_ raw: [UInt8], expectedReportID: UInt8, expectedSize: Int) -> [UInt8] {
        var bytes = raw
        if bytes.count == expectedSize + 1, bytes[0] == 0x00 {
            bytes.removeFirst()
        }
        if let first = bytes.first, first == expectedReportID {
            return Array(bytes.prefix(expectedSize))
        }
        if bytes.count == expectedSize - 1 {
            return [expectedReportID] + bytes
        }
        return bytes
    }

    static func hex(_ bytes: [UInt8], limit: Int = 64) -> String {
        bytes.prefix(limit).map { String(format: "%02x", $0) }.joined(separator: " ")
    }
}

// MARK: - Domain types

enum PollingRate: UInt8, CaseIterable, Identifiable, Codable {
    case hz4000 = 0x02
    case hz2000 = 0x04
    case hz1000 = 0x08
    case hz1000Eco = 0x80
    case hz125Office = 0x40

    var id: UInt8 { rawValue }

    var shortLabel: String {
        switch self {
        case .hz4000: return "4K"
        case .hz2000: return "2K"
        case .hz1000: return "1K"
        case .hz1000Eco: return "1K Eco"
        case .hz125Office: return "125"
        }
    }

    func label(language: AppLanguage) -> String {
        switch self {
        case .hz4000: return "4000 Hz"
        case .hz2000: return "2000 Hz"
        case .hz1000: return "1000 Hz"
        case .hz1000Eco: return L10n.text("rate.1000_eco", language: language)
        case .hz125Office: return L10n.text("rate.125_office", language: language)
        }
    }

    var englishLabel: String { label(language: .en) }

    static func options(forGen gen: Int, wired: Bool) -> [PollingRate] {
        if wired { return [.hz1000] }
        if gen == 1 { return [.hz4000, .hz2000, .hz1000] }
        return [.hz4000, .hz2000, .hz1000, .hz1000Eco, .hz125Office]
    }
}

struct CPIStage: Equatable, Codable, Identifiable {
    let index: Int
    var xyIndependent: Bool
    var x: Int
    var y: Int

    var id: Int { index }

    var effectiveY: Int { xyIndependent ? y : x }
    var displayText: String {
        xyIndependent && x != y ? "\(x)×\(y)" : "\(x)"
    }
}

struct ButtonEntry: Equatable, Codable, Identifiable {
    let index: Int
    var type: UInt8
    var code: UInt8
    var key: UInt8
    var filter: UInt8

    var id: Int { index }

    func name(language: AppLanguage) -> String {
        L10n.text("btn.\(index)", language: language)
    }

    func mappingSummary(language: AppLanguage) -> String {
        switch type {
        case 0x00:
            return L10n.text("btn.disabled", language: language)
        case 0x01:
            switch code {
            case 0x01: return L10n.text("btn.0", language: language)
            case 0x02: return L10n.text("btn.1", language: language)
            case 0x04: return L10n.text("btn.2", language: language)
            case 0x08: return L10n.text("btn.3", language: language)
            case 0x10: return L10n.text("btn.4", language: language)
            default: return "\(L10n.text("btn.mouse_code", language: language)) 0x\(String(format: "%02X", code))"
            }
        case 0x02:
            return String(format: "%@ (0x%02X/0x%02X)", L10n.text("btn.key_code", language: language), code, key)
        case 0x04:
            return String(format: "%@ 0x%02X", L10n.text("btn.media_code", language: language), code)
        default:
            return String(format: "%@ 0x%02X / 0x%02X", L10n.text("btn.type_code", language: language), type, code)
        }
    }

    func filterLabel(language: AppLanguage) -> String {
        switch filter {
        case 0x00: return L10n.text("status.off", language: language)
        case 0xF0: return "GX Safe"
        case 0xF1: return "GX Speed"
        default: return "\(filter) \(L10n.text("status.ms", language: language))"
        }
    }
}

struct SleepTimer: Equatable, Codable {
    var enabled: Bool
    var minutes: Int
    var rawByte: UInt8?

    var encodedByte: UInt8 {
        if let rawByte {
            let decoded = Self.decode(rawByte)
            if decoded.enabled == enabled && decoded.minutes == minutes {
                return rawByte
            }
        }
        let m = UInt8(max(1, min(120, minutes)))
        return enabled ? m : (0x80 | m)
    }

    static func decode(_ byte: UInt8) -> SleepTimer {
        if (byte & 0x80) != 0 {
            let m = Int(byte & 0x7F)
            return SleepTimer(enabled: false, minutes: max(1, min(120, m == 0 ? 5 : m)), rawByte: byte)
        }
        return SleepTimer(enabled: true, minutes: max(1, min(120, Int(byte & 0x7F))), rawByte: byte)
    }

    func summary(language: AppLanguage) -> String {
        enabled ? "\(minutes) \(L10n.text("status.min", language: language))" : L10n.text("status.off", language: language)
    }
}

struct MouseConfig: Equatable, Codable {
    var gen: Int
    var unk7: UInt8
    var angleTuneRaw: UInt8
    var rawFlags: UInt8?
    var ledLiftoff: Bool
    var lodMM: Double
    var angleSnap: Bool
    var ripple: Bool
    var motionSync: Bool
    var polling: PollingRate
    var slamclick: Bool
    var jitter: Bool
    var multiclick: Bool
    var maxFps: Bool
    var powerSaving: SleepTimer
    var deepSleep: SleepTimer
    var glass: Bool
    var levels: Int
    var activeStage: Int
    var cpi: [CPIStage]
    var buttons: [ButtonEntry]

    static func clampCPI(_ raw: Int, gen: Int) -> Int {
        if gen == 2 {
            let clamped = max(10, min(30000, raw))
            return Int((Double(clamped) / 10.0).rounded()) * 10
        } else {
            let clamped = max(50, min(26000, raw))
            return Int((Double(clamped) / 50.0).rounded()) * 50
        }
    }

    var lodOptions: [Double] {
        if gen == 1 || glass { return [1.0, 2.0] }
        return (7...17).map { Double($0) / 10.0 }
    }

    mutating func sanitizeForGen() {
        levels = max(1, min(4, levels))
        activeStage = max(0, min(levels - 1, activeStage))
        for i in 0..<cpi.count {
            cpi[i].x = Self.clampCPI(cpi[i].x, gen: gen)
            cpi[i].y = cpi[i].xyIndependent ? Self.clampCPI(cpi[i].y, gen: gen) : cpi[i].x
        }
        if gen == 1 || glass {
            lodMM = (lodMM >= 1.5) ? 2.0 : 1.0
        } else {
            let rounded = (lodMM * 10.0).rounded() / 10.0
            lodMM = max(0.7, min(1.7, rounded))
        }
    }

    var lodByte: UInt8 {
        if gen == 1 || glass {
            return UInt8(lodMM >= 1.5 ? 2 : 1)
        }
        let v = Int((lodMM * 10.0).rounded()) - 7
        return UInt8(max(0, min(10, v)))
    }

    var flagsByte: UInt8 {
        // Preserve any unknown/reserved bits from rawFlags; only update known bits for this gen.
        var f = rawFlags ?? 0
        let knownMask: UInt8 = (gen == 2) ? (0x01 | 0x20 | 0x40) : (0x01 | 0x10)
        f &= ~knownMask
        if slamclick { f |= 0x01 }
        if gen == 1 && jitter { f |= 0x10 }
        if gen == 2 && multiclick { f |= 0x20 }
        if gen == 2 && maxFps { f |= 0x40 }
        return f
    }

    var activeCPI: CPIStage {
        if activeStage >= 0 && activeStage < cpi.count {
            return cpi[activeStage]
        }
        return cpi[0]
    }

    /// Signed sensor rotation angle in degrees (-127...127, gen 2 only).
    var angleTuneDegrees: Int {
        get { Int(Int8(bitPattern: angleTuneRaw)) }
        set {
            let clamped = max(-127, min(127, newValue))
            angleTuneRaw = UInt8(bitPattern: Int8(clamped))
        }
    }
}

struct BackupFile: Codable {
    let createdAt: String
    let model: String
    let mousePID: String
    let mouseFW: String?
    let rawBlobHex: String
    let config: MouseConfig
}

enum ConfigPreset: String, CaseIterable, Identifiable {
    case defaults
    case officeEco
    case office125
    case fps
    case moba
    case drawing

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .defaults: return "preset.defaults"
        case .officeEco: return "preset.office_eco"
        case .office125: return "preset.office_125"
        case .fps: return "preset.fps"
        case .moba: return "preset.moba"
        case .drawing: return "preset.drawing"
        }
    }

    func apply(to cfg: inout MouseConfig, wired: Bool) {
        switch self {
        case .defaults:
            cfg.levels = 4
            cfg.activeStage = 1
            cfg.cpi = [
                CPIStage(index: 0, xyIndependent: false, x: 400, y: 400),
                CPIStage(index: 1, xyIndependent: false, x: 800, y: 800),
                CPIStage(index: 2, xyIndependent: false, x: 1600, y: 1600),
                CPIStage(index: 3, xyIndependent: false, x: 3200, y: 3200)
            ]
            if !wired { cfg.polling = .hz1000 }
            cfg.lodMM = 1.0
            cfg.motionSync = false
            cfg.angleSnap = false
            cfg.ripple = false
            cfg.glass = false
            cfg.maxFps = false
            cfg.ledLiftoff = true // 0x01 = LED enabled on lift-off (official default)
            cfg.slamclick = true
            cfg.multiclick = false
            cfg.jitter = false
            cfg.angleTuneRaw = 0
            cfg.powerSaving.enabled = true
            cfg.powerSaving.minutes = 1
            cfg.deepSleep.enabled = true
            cfg.deepSleep.minutes = 3
            for i in 0..<min(5, cfg.buttons.count) {
                cfg.buttons[i].filter = 8
            }
        case .officeEco, .office125:
            if !wired {
                cfg.polling = (self == .officeEco) ? .hz1000Eco : .hz125Office
            }
            cfg.motionSync = false
            cfg.angleSnap = false
            cfg.ripple = false
            if cfg.gen == 2 {
                cfg.glass = false
                cfg.maxFps = false
            }
            cfg.ledLiftoff = false // 0x00 = Disable LED on lift-off
            cfg.slamclick = true
            cfg.powerSaving.enabled = true
            cfg.powerSaving.minutes = 1
            cfg.deepSleep.enabled = true
            cfg.deepSleep.minutes = 3
        case .fps:
            if !wired { cfg.polling = .hz4000 }
            cfg.activeStage = 0
            cfg.lodMM = (cfg.gen == 2 && !cfg.glass) ? 0.7 : 1.0
            cfg.motionSync = false
            cfg.angleSnap = false
            cfg.ripple = false
            if cfg.gen == 2 {
                cfg.maxFps = true
                cfg.angleTuneRaw = 0
            }
            cfg.ledLiftoff = false
            cfg.slamclick = true
        case .moba:
            if !wired { cfg.polling = .hz2000 }
            cfg.activeStage = min(1, cfg.levels - 1)
            cfg.lodMM = 1.0
            cfg.motionSync = false
            cfg.angleSnap = false
            cfg.ripple = false
            if cfg.gen == 2 { cfg.maxFps = false }
            cfg.slamclick = true
        case .drawing:
            if !wired { cfg.polling = .hz1000 }
            cfg.lodMM = (cfg.gen == 2 && !cfg.glass) ? 1.5 : 2.0
            cfg.angleSnap = true
            cfg.ripple = true
            cfg.motionSync = false
            if cfg.gen == 2 { cfg.maxFps = false }
        }
        cfg.sanitizeForGen()
    }
}

struct BatteryReading: Equatable {
    let percent: Int
    let voltageMillivolts: Int?
    let isCharging: Bool
    let timestamp: Date
    let rawHex: String

    func voltageString(language: AppLanguage) -> String? {
        guard let mv = voltageMillivolts else { return nil }
        return String(format: "%.2f %@", Double(mv) / 1000.0, L10n.text("status.volt", language: language))
    }
}

struct MouseIdentity: Equatable {
    let usbPID: Int
    let mousePID: Int
    let name: String
    let gen: Int
    let verifiedWrite: Bool
    let isWired: Bool
    let mouseFW: String?
    let dongleFW: String?
}

struct DeviceSnapshot: Equatable {
    let identity: MouseIdentity
    let battery: BatteryReading?
    let config: MouseConfig?
    let rawBlobHex: String?
    let timestamp: Date
}

enum DecodeResult: Equatable {
    case ok(percent: Int, voltageMillivolts: Int?)
    case asleep(rawStatus: UInt8)
    case busy
    case invalid(reason: String)
}

enum ConfigCodec {
    static func looksLikeBlob(_ b: [UInt8]) -> Bool {
        guard b.count == EndgameGearModel.blobSize else { return false }
        let levels = b[0x0E]
        let poll = b[0x05]
        return (1...4).contains(levels) && PollingRate(rawValue: poll) != nil
    }

    static func decodeBattery(_ raw: [UInt8]) -> DecodeResult {
        let report = EndgameGearModel.normalizeReport(raw, expectedReportID: EndgameGearModel.reportIDCmd, expectedSize: EndgameGearModel.reportSizeCmd)
        guard report.count >= 19 else {
            return .invalid(reason: "Short reply (\(report.count) B)")
        }
        guard report[0] == EndgameGearModel.reportIDCmd else {
            return .invalid(reason: String(format: "Unexpected Report ID: 0x%02X", report[0]))
        }
        let status = report[1]
        switch status {
        case EndgameGearModel.statusOK:
            let pct = Int(report[16])
            guard (0...100).contains(pct) else {
                return .invalid(reason: "Invalid percent: \(pct)")
            }
            let mv = Int(report[17]) | (Int(report[18]) << 8)
            if mv != 0 && !(2500...5000).contains(mv) {
                return .invalid(reason: "Implausible battery voltage (\(mv) mV) — possible stale reply")
            }
            let validMV = (2500...5000).contains(mv) ? mv : nil
            return .ok(percent: pct, voltageMillivolts: validMV)
        case EndgameGearModel.statusBusy:
            return .busy
        case EndgameGearModel.statusAsleep, EndgameGearModel.statusUnreachableAlt:
            return .asleep(rawStatus: status)
        case EndgameGearModel.statusNotApplicable:
            return .invalid(reason: "Command not applicable (0x07)")
        default:
            return .invalid(reason: String(format: "Unexpected status: 0x%02X", status))
        }
    }

    static func parseDongleFW(_ raw: [UInt8]) -> String? {
        let r = EndgameGearModel.normalizeReport(raw, expectedReportID: EndgameGearModel.reportIDCmd, expectedSize: EndgameGearModel.reportSizeCmd)
        guard r.count >= 18, r[0] == EndgameGearModel.reportIDCmd, r[1] == EndgameGearModel.statusOK else {
            return nil
        }
        return EndgameGearModel.formatFW(major: r[16], minor: r[17])
    }

    enum MouseInfoResult: Equatable {
        case ok(mousePID: Int, name: String, gen: Int, verifiedWrite: Bool, mouseFW: String)
        case asleep(UInt8)
        case invalid(String)
    }

    static func parseMouseInfo(_ raw: [UInt8]) -> MouseInfoResult {
        let r = EndgameGearModel.normalizeReport(raw, expectedReportID: EndgameGearModel.reportIDCmd, expectedSize: EndgameGearModel.reportSizeCmd)
        guard r.count >= 24, r[0] == EndgameGearModel.reportIDCmd else {
            return .invalid("Short 0x0E reply (\(r.count) B)")
        }
        let status = r[1]
        if status == EndgameGearModel.statusAsleep || status == EndgameGearModel.statusUnreachableAlt {
            return .asleep(status)
        }
        if status != EndgameGearModel.statusOK {
            return .invalid(String(format: "0x0E status: 0x%02X", status))
        }
        let vid = Int(r[16]) | (Int(r[17]) << 8)
        // Stale-buffer guard: an OK reply without Endgame Gear's VID is a leftover reply.
        guard vid == EndgameGearModel.vendorID else {
            return .asleep(EndgameGearModel.statusAsleep)
        }
        let pid = Int(r[18]) | (Int(r[19]) << 8)
        let fw = EndgameGearModel.formatFW(major: r[22], minor: r[23])
        if let info = EndgameGearModel.mousePIDs[pid] {
            return .ok(mousePID: pid, name: info.name, gen: info.gen, verifiedWrite: info.verifiedWrite, mouseFW: fw)
        }
        return .ok(mousePID: pid, name: String(format: "Unknown (0x%04X)", pid), gen: 2, verifiedWrite: false, mouseFW: fw)
    }

    static func extractBlob(fromBulkReport raw: [UInt8]) -> [UInt8]? {
        let r = EndgameGearModel.normalizeReport(raw, expectedReportID: EndgameGearModel.reportIDBulk, expectedSize: EndgameGearModel.reportSizeBulk)
        var status = r.count > 1 ? r[1] : 0
        var offset = 16
        // v2 firmware echo layout: [0xA0, 0xA1, 0x01, ..., blob @ 17]
        if r.count > 2, r[1] == 0xA1, r[2] == 0x01 {
            status = 0x01
            offset = 17
        }
        guard status == EndgameGearModel.statusOK, r.count >= offset + EndgameGearModel.blobSize else {
            return nil
        }
        let blob = Array(r[offset..<(offset + EndgameGearModel.blobSize)])
        return looksLikeBlob(blob) ? blob : nil
    }

    static func parseBlob(_ b: [UInt8], gen: Int) -> MouseConfig? {
        guard looksLikeBlob(b) else { return nil }
        let glass = (gen == 2 && b[0x6F] != 0)
        let lodRaw = max(0, min(10, Int(b[0x09])))
        let lodMM: Double
        if gen == 1 || glass {
            lodMM = (lodRaw == 1) ? 1.0 : 2.0
        } else {
            lodMM = Double(lodRaw + 7) / 10.0
        }

        let flags = b[0x06]
        var stages: [CPIStage] = []
        for n in 0..<4 {
            let o = 0x23 + 5 * n
            let x = Int(b[o + 1]) | (Int(b[o + 2]) << 8)
            let y = Int(b[o + 3]) | (Int(b[o + 4]) << 8)
            stages.append(CPIStage(index: n, xyIndependent: b[o] != 0, x: x, y: y))
        }

        var buttons: [ButtonEntry] = []
        for n in 0..<8 {
            let o = 0x37 + 7 * n
            buttons.append(ButtonEntry(index: n, type: b[o], code: b[o + 1], key: b[o + 2], filter: b[o + 6]))
        }

        var cfg = MouseConfig(
            gen: gen,
            unk7: b[0x07],
            angleTuneRaw: b[0x01],
            rawFlags: flags,
            // Official v1.02 exe (0x411250 sete cl) stores INVERTED semantics:
            // 0x01 = LED stays ON on lift-off ("Disable LED" unchecked), 0x00 = LED OFF on lift-off ("Disable LED" checked).
            // Keep `ledLiftoff` equal to the raw wire value for JSON backup compatibility.
            ledLiftoff: b[0x08] != 0,
            lodMM: lodMM,
            angleSnap: b[0x0A] != 0,
            ripple: b[0x0B] != 0,
            motionSync: b[0x0C] != 0,
            polling: PollingRate(rawValue: b[0x05]) ?? .hz1000,
            slamclick: (flags & 0x01) != 0,
            jitter: (flags & 0x10) != 0,
            multiclick: (flags & 0x20) != 0,
            maxFps: (flags & 0x40) != 0,
            powerSaving: SleepTimer.decode(b[0x04]),
            deepSleep: SleepTimer.decode(b[0x03]),
            glass: glass,
            levels: max(1, min(4, Int(b[0x0E]))),
            activeStage: Int(b[0x0D] & 0x03),
            cpi: stages,
            buttons: buttons
        )
        cfg.sanitizeForGen()
        return cfg
    }

    static func buildSensorPayload(_ cfg: MouseConfig) -> [UInt8] {
        var p = [UInt8](repeating: 0, count: 28)
        p[0] = cfg.unk7 // pass-through
        p[1] = cfg.ledLiftoff ? 1 : 0
        p[2] = cfg.lodByte
        p[3] = cfg.angleSnap ? 1 : 0
        p[4] = cfg.ripple ? 1 : 0
        p[5] = cfg.angleTuneRaw // pass-through
        p[6] = UInt8(max(1, min(4, cfg.levels)))
        p[7] = UInt8(max(0, min(3, cfg.activeStage)))
        for n in 0..<4 {
            let o = 8 + 5 * n
            let stage = cfg.cpi[n]
            let x = max(0, min(65535, stage.x))
            let y = stage.xyIndependent ? max(0, min(65535, stage.y)) : x
            p[o] = stage.xyIndependent ? 1 : 0
            p[o + 1] = UInt8(x & 0xFF)
            p[o + 2] = UInt8((x >> 8) & 0xFF)
            p[o + 3] = UInt8(y & 0xFF)
            p[o + 4] = UInt8((y >> 8) & 0xFF)
        }
        return p
    }

    static func buildPowerPayload(_ cfg: MouseConfig) -> [UInt8] {
        var p = [UInt8](repeating: 0, count: 11)
        p[0] = cfg.motionSync ? 1 : 0
        p[1] = cfg.polling.rawValue
        p[2] = cfg.flagsByte
        p[3] = cfg.powerSaving.encodedByte
        for i in 0..<5 {
            p[4 + i] = i < cfg.buttons.count ? cfg.buttons[i].filter : 8
        }
        p[9] = cfg.deepSleep.encodedByte
        p[10] = (cfg.gen == 2 && cfg.glass) ? 1 : 0
        return cfg.gen == 2 ? p : Array(p.prefix(10))
    }

    static func verify(expected: MouseConfig, actual: MouseConfig, checkSensor: Bool, checkPower: Bool) -> [String] {
        var mismatches: [String] = []
        if checkSensor {
            if expected.lodByte != actual.lodByte { mismatches.append("LOD") }
            if expected.angleSnap != actual.angleSnap { mismatches.append("Angle Snapping") }
            if expected.ripple != actual.ripple { mismatches.append("Ripple") }
            if expected.ledLiftoff != actual.ledLiftoff { mismatches.append("LED Lift-Off") }
            if expected.gen == 2 && expected.angleTuneRaw != actual.angleTuneRaw { mismatches.append("Angle Tuning") }
            if expected.levels != actual.levels { mismatches.append("CPI stages") }
            if expected.activeStage != actual.activeStage { mismatches.append("Active CPI") }
            for n in 0..<4 {
                if expected.cpi[n].xyIndependent != actual.cpi[n].xyIndependent
                    || expected.cpi[n].x != actual.cpi[n].x
                    || expected.cpi[n].effectiveY != actual.cpi[n].effectiveY {
                    mismatches.append("CPI \(n + 1)")
                }
            }
        }
        if checkPower {
            if expected.polling != actual.polling { mismatches.append("Polling Rate") }
            if expected.motionSync != actual.motionSync { mismatches.append("Motion Sync") }
            if expected.slamclick != actual.slamclick { mismatches.append("Slamclick") }
            if expected.gen == 1 && expected.jitter != actual.jitter { mismatches.append("Jitter") }
            if expected.gen == 2 && expected.multiclick != actual.multiclick { mismatches.append("Multiclick") }
            if expected.gen == 2 && expected.maxFps != actual.maxFps { mismatches.append("Max FPS") }
            if expected.powerSaving.encodedByte != actual.powerSaving.encodedByte { mismatches.append("Power Saving") }
            if expected.deepSleep.encodedByte != actual.deepSleep.encodedByte { mismatches.append("Deep Sleep") }
            if expected.gen == 2 && expected.glass != actual.glass { mismatches.append("Glass Mode") }
            for i in 0..<5 where expected.buttons[i].filter != actual.buttons[i].filter {
                mismatches.append("Filter \(i + 1)")
            }
        }
        return mismatches
    }
}

enum PollOutcome {
    case snapshot(DeviceSnapshot)
    case asleep(identity: MouseIdentity?, battery: BatteryReading?)
    case permissionDenied(usbPID: Int)
    case disconnected
    case error(String)
}

enum ApplyError: Error, Equatable {
    case deviceMissing
    case noPermission
    case mouseAsleep
    case unverifiedModel
    case identityFailed
    case preReadFailed
    case writePowerFailed
    case writeSensorFailed
    case postReadFailed
    case backupFailed
    case openFailed
    case noResponse

    var l10nKey: String {
        switch self {
        case .deviceMissing: return "err.device_missing"
        case .noPermission: return "err.no_permission"
        case .mouseAsleep: return "err.mouse_asleep"
        case .unverifiedModel: return "err.unverified_model"
        case .identityFailed: return "err.identity_failed"
        case .preReadFailed: return "err.pre_read_failed"
        case .writePowerFailed: return "err.write_power_failed"
        case .writeSensorFailed: return "err.write_sensor_failed"
        case .postReadFailed: return "err.post_read_failed"
        case .backupFailed: return "err.backup_failed"
        case .openFailed: return "err.open_failed"
        case .noResponse: return "err.no_response"
        }
    }
}

struct ApplyOutcome {
    let snapshot: DeviceSnapshot?
    let wroteSensor: Bool
    let wrotePower: Bool
    let backupURL: URL?
    let mismatches: [String]
    let error: ApplyError?
    let rollbackFailed: Bool

    init(
        snapshot: DeviceSnapshot?,
        wroteSensor: Bool,
        wrotePower: Bool,
        backupURL: URL?,
        mismatches: [String],
        error: ApplyError?,
        rollbackFailed: Bool = false
    ) {
        self.snapshot = snapshot
        self.wroteSensor = wroteSensor
        self.wrotePower = wrotePower
        self.backupURL = backupURL
        self.mismatches = mismatches
        self.error = error
        self.rollbackFailed = rollbackFailed
    }
}
