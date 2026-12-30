import Foundation
import IOKit
import IOKit.hid

final class EndgameHIDReader: @unchecked Sendable {
    private let lock = NSRecursiveLock()
    private static let probeWait: TimeInterval = 0.25
    private static let infoWait: TimeInterval = 0.16
    private static let batteryWait: TimeInterval = 0.30
    private static let attemptGap: TimeInterval = 0.10
    private static let blobWait: TimeInterval = 0.25
    private static let writeSettle: TimeInterval = 0.50

    static func hasListenEventPermission() -> Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    @discardableResult
    static func requestListenEventPermission() -> Bool {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    static var backupsDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("EggControl/backups", isDirectory: true)
    }

    func findCandidates() -> [(device: IOHIDDevice, pid: Int)] {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        defer { IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone)) }
        let matches: [[String: Any]] = EndgameGearModel.supportedUSBPIDs.map { pid in
            [
                kIOHIDVendorIDKey as String: EndgameGearModel.vendorID,
                kIOHIDProductIDKey as String: pid
            ]
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, matches as CFArray)
        guard let deviceSet = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else {
            return []
        }

        var result: [(device: IOHIDDevice, pid: Int)] = []
        for dev in deviceSet {
            guard let pid = intProperty(dev, key: kIOHIDProductIDKey),
                  supportsVendorCollection(dev, page: EndgameGearModel.vendorUsagePage, usage: EndgameGearModel.vendorUsage)
            else {
                continue
            }
            result.append((dev, pid))
        }

        result.sort { a, b in
            let aw = EndgameGearModel.isWired(pid: a.pid) ? 0 : 1
            let bw = EndgameGearModel.isWired(pid: b.pid) ? 0 : 1
            if aw != bw { return aw < bw }
            return a.pid > b.pid
        }
        return result
    }

    func readSnapshot(includeConfig: Bool, debugLog: ((String) -> Void)? = nil) -> PollOutcome {
        lock.lock()
        defer { lock.unlock() }
        let candidates = findCandidates()
        guard !candidates.isEmpty else {
            return .disconnected
        }

        var lastAsleepIdentity: MouseIdentity?
        var lastAsleepBattery: BatteryReading?
        var lastError: String?
        var deniedPID: Int?

        for (device, usbPID) in candidates {
            let wired = EndgameGearModel.isWired(pid: usbPID)
            debugLog?(String(format: "candidate vid=0x%04X pid=0x%04X wired=%@", EndgameGearModel.vendorID, usbPID, wired ? "yes" : "no"))

            let openRC = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
            if openRC == kIOReturnNotPermitted {
                debugLog?(String(format: "open failed: kIOReturnNotPermitted (0x%08X)", UInt32(bitPattern: openRC)))
                deniedPID = deniedPID ?? usbPID
                continue
            }
            if openRC != kIOReturnSuccess {
                let msg = String(format: "Failed to open 0x%04X (IOReturn 0x%08X)", usbPID, UInt32(bitPattern: openRC))
                debugLog?(msg)
                lastError = msg
                continue
            }
            defer { IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone)) }

            if !wired {
                let probeOK = sendProbe(device, target: EndgameGearModel.probeTargetMouse, debugLog: debugLog)
                    || sendProbe(device, target: EndgameGearModel.probeTargetAlt, debugLog: debugLog)
                if !probeOK {
                    // Do not fabricate a placeholder model/gen identity when the mouse is asleep.
                    lastAsleepIdentity = nil
                    continue
                }
            }

            // 1. Dongle firmware (0x0D) — tolerate 0x07 (wired) and 0x08/0x11 (asleep)
            var dongleFW: String?
            if !wired, let r = transactCmd(device, cmd: EndgameGearModel.cmdDongleFW, wait: Self.infoWait, debugLog: debugLog) {
                dongleFW = ConfigCodec.parseDongleFW(r)
                debugLog?("dongleFW=\(dongleFW ?? "nil")")
            }

            // 2. Mouse identity & firmware (0x0E)
            var identity = MouseIdentity(
                usbPID: usbPID,
                mousePID: usbPID,
                name: EndgameGearModel.mousePIDs[usbPID]?.name ?? "Endgame Gear 4K",
                gen: EndgameGearModel.mousePIDs[usbPID]?.gen ?? 2,
                verifiedWrite: EndgameGearModel.mousePIDs[usbPID]?.verifiedWrite ?? false,
                isWired: wired,
                mouseFW: nil,
                dongleFW: dongleFW
            )
            var mouseReachable = wired
            if let r = transactCmd(device, cmd: EndgameGearModel.cmdMouseInfo, wait: Self.infoWait, debugLog: debugLog) {
                switch ConfigCodec.parseMouseInfo(r) {
                case .ok(let mPID, let name, let gen, let verified, let fw):
                    identity = MouseIdentity(
                        usbPID: usbPID,
                        mousePID: mPID,
                        name: name,
                        gen: gen,
                        verifiedWrite: verified,
                        isWired: wired,
                        mouseFW: fw,
                        dongleFW: dongleFW
                    )
                    mouseReachable = true
                    debugLog?(String(format: "mouse=%@ pid=0x%04X gen=%d fw=%@ verified=%@", name, mPID, gen, fw, verified ? "yes" : "no"))
                case .asleep(let st):
                    debugLog?(String(format: "0x0E asleep/stale (0x%02X)", st))
                    mouseReachable = false
                case .invalid(let reason):
                    debugLog?("0x0E invalid: \(reason)")
                }
            }

            // 3. Battery (0xB4) — queried twice over wireless to refresh dongle buffer
            var battery: BatteryReading?
            let batResult = readBatteryTwice(device, wired: wired, debugLog: debugLog)
            if case .reading(let b) = batResult {
                battery = b
                mouseReachable = true
            } else if case .asleep = batResult {
                if !mouseReachable {
                    lastAsleepIdentity = identity
                    lastAsleepBattery = battery
                    continue
                }
            }

            if !mouseReachable && battery == nil {
                lastAsleepIdentity = identity
                continue
            }

            // 4. Optional full 1024-byte config blob (0x12 -> 0xA0)
            var config: MouseConfig?
            var rawBlobHex: String?
            if includeConfig {
                if let blob = readBlob(device, debugLog: debugLog) {
                    config = ConfigCodec.parseBlob(blob, gen: identity.gen)
                    rawBlobHex = EndgameGearModel.hex(blob, limit: EndgameGearModel.blobSize)
                    debugLog?("blob OK: polling=\(config?.polling.englishLabel ?? "nil") active=\(config?.activeStage ?? -1) cpi=\(config?.activeCPI.displayText ?? "nil")")
                } else {
                    debugLog?("blob read skipped/failed")
                }
            }

            return .snapshot(DeviceSnapshot(
                identity: identity,
                battery: battery,
                config: config,
                rawBlobHex: rawBlobHex,
                timestamp: Date()
            ))
        }

        if let id = lastAsleepIdentity {
            return .asleep(identity: id, battery: lastAsleepBattery)
        }
        if let pid = deniedPID {
            return .permissionDenied(usbPID: pid)
        }
        return .error(lastError ?? "No response from device")
    }

    func applyConfig(baseline: MouseConfig, desired rawDesired: MouseConfig, debugLog: ((String) -> Void)? = nil) -> ApplyOutcome {
        lock.lock()
        defer { lock.unlock() }
        var desired = rawDesired
        desired.gen = baseline.gen
        desired.unk7 = baseline.unk7
        desired.angleTuneRaw = baseline.angleTuneRaw
        desired.rawFlags = baseline.rawFlags
        desired.sanitizeForGen()

        let candidates = findCandidates()
        guard !candidates.isEmpty else {
            return ApplyOutcome(snapshot: nil, wroteSensor: false, wrotePower: false, backupURL: nil, mismatches: [], error: .deviceMissing)
        }

        for (device, usbPID) in candidates {
            let wired = EndgameGearModel.isWired(pid: usbPID)
            let openRC = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
            if openRC == kIOReturnNotPermitted {
                return ApplyOutcome(snapshot: nil, wroteSensor: false, wrotePower: false, backupURL: nil, mismatches: [], error: .noPermission)
            }
            if openRC != kIOReturnSuccess {
                continue
            }
            defer { IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone)) }

            if !wired {
                let probeOK = sendProbe(device, target: EndgameGearModel.probeTargetMouse, debugLog: debugLog)
                    || sendProbe(device, target: EndgameGearModel.probeTargetAlt, debugLog: debugLog)
                if !probeOK {
                    return ApplyOutcome(snapshot: nil, wroteSensor: false, wrotePower: false, backupURL: nil, mismatches: [], error: .mouseAsleep)
                }
            }

            // Re-verify identity & write guard for EVERY transport (wired and wireless).
            guard let infoRaw = transactCmd(device, cmd: EndgameGearModel.cmdMouseInfo, wait: Self.infoWait, debugLog: debugLog),
                  case .ok(let mPID, let name, let gen, let verified, let fw) = ConfigCodec.parseMouseInfo(infoRaw) else {
                return ApplyOutcome(snapshot: nil, wroteSensor: false, wrotePower: false, backupURL: nil, mismatches: [], error: .identityFailed)
            }
            guard verified else {
                return ApplyOutcome(snapshot: nil, wroteSensor: false, wrotePower: false, backupURL: nil, mismatches: [], error: .unverifiedModel)
            }
            let identity = MouseIdentity(usbPID: usbPID, mousePID: mPID, name: name, gen: gen, verifiedWrite: verified, isWired: wired, mouseFW: fw, dongleFW: nil)

            // Fresh read + mandatory fail-closed backup before any write.
            guard let preBlob = readBlob(device, debugLog: debugLog),
                  let preConfig = ConfigCodec.parseBlob(preBlob, gen: identity.gen) else {
                return ApplyOutcome(snapshot: nil, wroteSensor: false, wrotePower: false, backupURL: nil, mismatches: [], error: .preReadFailed)
            }

            // Preserve pass-through fields and unknown flag/timer bits from the freshest blob.
            desired.unk7 = preConfig.unk7
            if preConfig.gen != 2 {
                desired.angleTuneRaw = preConfig.angleTuneRaw
            }
            desired.rawFlags = preConfig.rawFlags
            desired.powerSaving.rawByte = (desired.powerSaving.enabled == preConfig.powerSaving.enabled && desired.powerSaving.minutes == preConfig.powerSaving.minutes) ? preConfig.powerSaving.rawByte : nil
            desired.deepSleep.rawByte = (desired.deepSleep.enabled == preConfig.deepSleep.enabled && desired.deepSleep.minutes == preConfig.deepSleep.minutes) ? preConfig.deepSleep.rawByte : nil
            desired.gen = preConfig.gen
            desired.sanitizeForGen()

            // Recompute diffs against the freshest preConfig so only actually-changed blocks are sent.
            let preSensor = ConfigCodec.buildSensorPayload(preConfig)
            let newSensor = ConfigCodec.buildSensorPayload(desired)
            let prePower = ConfigCodec.buildPowerPayload(preConfig)
            let newPower = ConfigCodec.buildPowerPayload(desired)
            let glassChanged = preConfig.gen == 2 && preConfig.glass != desired.glass
            let needSensor = (newSensor != preSensor) || glassChanged
            let needPower = (newPower != prePower) || glassChanged

            if !needSensor && !needPower {
                return ApplyOutcome(snapshot: nil, wroteSensor: false, wrotePower: false, backupURL: nil, mismatches: [], error: nil)
            }

            guard let backupURL = saveBackup(blob: preBlob, config: preConfig, identity: identity) else {
                return ApplyOutcome(snapshot: nil, wroteSensor: false, wrotePower: false, backupURL: nil, mismatches: [], error: .backupFailed)
            }
            debugLog?("backup saved: \(backupURL.path)")

            var wroteSensor = false
            var wrotePower = false

            if needPower {
                let payload = ConfigCodec.buildPowerPayload(desired)
                // Official v1.02 tool declares lenByte=0x0A even when sending 11 bytes on v2 (glass mode).
                let status = transactWrite(device, cmd: EndgameGearModel.cmdWritePower, payload: payload, lenByte: 0x0A, debugLog: debugLog)
                if status == .asleep {
                    return ApplyOutcome(snapshot: nil, wroteSensor: wroteSensor, wrotePower: wrotePower, backupURL: backupURL, mismatches: [], error: .mouseAsleep)
                }
                guard status == .ok else {
                    return ApplyOutcome(snapshot: nil, wroteSensor: wroteSensor, wrotePower: wrotePower, backupURL: backupURL, mismatches: [], error: .writePowerFailed)
                }
                wrotePower = true
            }

            if needSensor {
                let payload = ConfigCodec.buildSensorPayload(desired)
                let status = transactWrite(device, cmd: EndgameGearModel.cmdWriteSensor, payload: payload, lenByte: UInt8(payload.count), debugLog: debugLog)
                if status != .ok {
                    // Best-effort rollback of power block if we already wrote it.
                    var rollbackFailed = false
                    if wrotePower {
                        let rbStatus = transactWrite(device, cmd: EndgameGearModel.cmdWritePower, payload: prePower, lenByte: 0x0A, debugLog: debugLog)
                        rollbackFailed = (rbStatus != .ok)
                        debugLog?("rollback 0x15 status=\(rbStatus)")
                    }
                    let err: ApplyError = (status == .asleep) ? .mouseAsleep : .writeSensorFailed
                    return ApplyOutcome(snapshot: nil, wroteSensor: wroteSensor, wrotePower: wrotePower, backupURL: backupURL, mismatches: [], error: err, rollbackFailed: rollbackFailed)
                }
                wroteSensor = true
            }

            // Read back & verify
            var dongleFW: String?
            if !wired, let r = transactCmd(device, cmd: EndgameGearModel.cmdDongleFW, wait: Self.infoWait, debugLog: debugLog) {
                dongleFW = ConfigCodec.parseDongleFW(r)
            }
            let updatedIdentity = MouseIdentity(
                usbPID: identity.usbPID, mousePID: identity.mousePID, name: identity.name,
                gen: identity.gen, verifiedWrite: identity.verifiedWrite, isWired: wired,
                mouseFW: identity.mouseFW, dongleFW: dongleFW
            )

            var battery: BatteryReading?
            if case .reading(let b) = readBatteryTwice(device, wired: wired, debugLog: debugLog) {
                battery = b
            }

            guard let postBlob = readBlob(device, debugLog: debugLog),
                  let postConfig = ConfigCodec.parseBlob(postBlob, gen: identity.gen) else {
                return ApplyOutcome(snapshot: nil, wroteSensor: wroteSensor, wrotePower: wrotePower, backupURL: backupURL, mismatches: [], error: .postReadFailed)
            }

            let mismatches = ConfigCodec.verify(expected: desired, actual: postConfig, checkSensor: wroteSensor, checkPower: wrotePower)
            let snap = DeviceSnapshot(
                identity: updatedIdentity,
                battery: battery,
                config: postConfig,
                rawBlobHex: EndgameGearModel.hex(postBlob, limit: EndgameGearModel.blobSize),
                timestamp: Date()
            )
            return ApplyOutcome(snapshot: snap, wroteSensor: wroteSensor, wrotePower: wrotePower, backupURL: backupURL, mismatches: mismatches, error: nil)
        }

        return ApplyOutcome(snapshot: nil, wroteSensor: false, wrotePower: false, backupURL: nil, mismatches: [], error: .openFailed)
    }

    func saveBackup(blob: [UInt8], config: MouseConfig, identity: MouseIdentity) -> URL? {
        do {
            try FileManager.default.createDirectory(
                at: Self.backupsDirectory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            var st = stat()
            guard lstat(Self.backupsDirectory.path, &st) == 0,
                  (st.st_mode & S_IFMT) == S_IFDIR else {
                NSLog("EggControl backup dir is not a regular directory")
                return nil
            }
            let fmt = ISO8601DateFormatter()
            fmt.formatOptions = [.withFullDate, .withTime, .withDashSeparatorInDate, .withFractionalSeconds]
            let stamp = fmt.string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let shortID = String(UUID().uuidString.prefix(6)).lowercased()
            let url = Self.backupsDirectory.appendingPathComponent("egg-backup-\(stamp)-\(shortID).json")

            let payload = BackupFile(
                createdAt: ISO8601DateFormatter().string(from: Date()),
                model: identity.name,
                mousePID: String(format: "0x%04X", identity.mousePID),
                mouseFW: identity.mouseFW,
                rawBlobHex: EndgameGearModel.hex(blob, limit: EndgameGearModel.blobSize),
                config: config
            )
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try enc.encode(payload)
            try data.write(to: url, options: .withoutOverwriting)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return url
        } catch {
            NSLog("EggControl backup failed: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Low-level HID helpers

    private enum BatteryReadResult {
        case reading(BatteryReading)
        case asleep
        case failed
    }

    private func readBatteryTwice(_ device: IOHIDDevice, wired: Bool, debugLog: ((String) -> Void)?) -> BatteryReadResult {
        for attempt in 1...2 {
            let cmd = EndgameGearModel.makeCommand(cmd: EndgameGearModel.cmdBattery)
            guard setFeatureReport(device, packet: cmd) == kIOReturnSuccess else {
                return .failed
            }
            Thread.sleep(forTimeInterval: Self.batteryWait)
            guard let raw = getFeatureReport(device, reportID: EndgameGearModel.reportIDCmd, length: EndgameGearModel.reportSizeCmd) else {
                return .failed
            }
            let norm = EndgameGearModel.normalizeReport(raw, expectedReportID: EndgameGearModel.reportIDCmd, expectedSize: EndgameGearModel.reportSizeCmd)
            debugLog?("battery attempt \(attempt): \(EndgameGearModel.hex(norm, limit: 20))")
            if attempt == 1 && !wired {
                Thread.sleep(forTimeInterval: Self.attemptGap)
                continue
            }
            switch ConfigCodec.decodeBattery(norm) {
            case .ok(let pct, let mv):
                return .reading(BatteryReading(
                    percent: pct,
                    voltageMillivolts: mv,
                    isCharging: wired,
                    timestamp: Date(),
                    rawHex: EndgameGearModel.hex(norm, limit: 64)
                ))
            case .asleep:
                return .asleep
            case .busy:
                if attempt == 1 {
                    Thread.sleep(forTimeInterval: 0.25)
                    continue
                }
                return .failed
            case .invalid:
                return .failed
            }
        }
        return .failed
    }

    private func readBlob(_ device: IOHIDDevice, debugLog: ((String) -> Void)?) -> [UInt8]? {
        for round in 1...3 {
            let cmd = EndgameGearModel.makeCommand(cmd: EndgameGearModel.cmdReadBlob)
            guard setFeatureReport(device, packet: cmd) == kIOReturnSuccess else {
                debugLog?("0x12 SetReport failed (round \(round))")
                return nil
            }
            Thread.sleep(forTimeInterval: Self.blobWait)

            for i in 0..<3 {
                guard let raw = getFeatureReport(device, reportID: EndgameGearModel.reportIDBulk, length: EndgameGearModel.reportSizeBulk) else {
                    debugLog?("0xA0 GetReport failed (round \(round).\(i))")
                    Thread.sleep(forTimeInterval: 0.12)
                    continue
                }
                let norm = EndgameGearModel.normalizeReport(raw, expectedReportID: EndgameGearModel.reportIDBulk, expectedSize: EndgameGearModel.reportSizeBulk)
                if let blob = ConfigCodec.extractBlob(fromBulkReport: norm) {
                    debugLog?("0xA0 blob OK (round \(round), \(raw.count)B, head=\(EndgameGearModel.hex(blob, limit: 16)))")
                    return blob
                }
                let status = norm.count > 1 ? norm[1] : 0xFF
                debugLog?(String(format: "0xA0 not ready (round %d.%d, len=%d, status=0x%02X)", round, i, raw.count, status))
                if status == EndgameGearModel.statusBusy {
                    Thread.sleep(forTimeInterval: 0.25)
                    continue
                }
                break
            }
            Thread.sleep(forTimeInterval: 0.20)
        }
        return nil
    }

    private func sendProbe(_ device: IOHIDDevice, target: UInt8, debugLog: ((String) -> Void)?) -> Bool {
        guard let r = transactCmd(device, cmd: EndgameGearModel.cmdProbe, target: target, wait: Self.probeWait, debugLog: debugLog) else {
            return false
        }
        let status = r.count > 1 ? r[1] : 0xFF
        debugLog?(String(format: "probe(0x%02X) status=0x%02X", target, status))
        return status == EndgameGearModel.statusOK
    }

    private func transactCmd(_ device: IOHIDDevice, cmd: UInt8, target: UInt8 = 0x00, wait: TimeInterval, debugLog: ((String) -> Void)?) -> [UInt8]? {
        let packet = EndgameGearModel.makeCommand(cmd: cmd, target: target)
        for attempt in 1...3 {
            let rc = setFeatureReport(device, packet: packet)
            guard rc == kIOReturnSuccess else {
                debugLog?(String(format: "cmd 0x%02X SetReport err=0x%08X", cmd, UInt32(bitPattern: rc)))
                Thread.sleep(forTimeInterval: 0.08)
                continue
            }
            Thread.sleep(forTimeInterval: wait)
            guard let raw = getFeatureReport(device, reportID: EndgameGearModel.reportIDCmd, length: EndgameGearModel.reportSizeCmd) else {
                debugLog?(String(format: "cmd 0x%02X GetReport failed", cmd))
                Thread.sleep(forTimeInterval: 0.08)
                continue
            }
            let norm = EndgameGearModel.normalizeReport(raw, expectedReportID: EndgameGearModel.reportIDCmd, expectedSize: EndgameGearModel.reportSizeCmd)
            let status = norm.count > 1 ? norm[1] : 0xFF
            if status == EndgameGearModel.statusBusy && attempt < 3 {
                Thread.sleep(forTimeInterval: 0.20 * Double(attempt))
                continue
            }
            return norm
        }
        return nil
    }

    private enum WriteStatus {
        case ok
        case asleep
        case failed
    }

    struct ResetOutcome {
        let backupURL: URL?
        let outcome: PollOutcome?
        let error: ApplyError?
    }

    func factoryReset(debugLog: ((String) -> Void)? = nil) -> ResetOutcome {
        lock.lock()
        defer { lock.unlock() }
        let candidates = findCandidates()
        guard !candidates.isEmpty else {
            return ResetOutcome(backupURL: nil, outcome: nil, error: .deviceMissing)
        }
        for (device, usbPID) in candidates {
            let wired = EndgameGearModel.isWired(pid: usbPID)
            let openRC = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
            if openRC == kIOReturnNotPermitted {
                return ResetOutcome(backupURL: nil, outcome: nil, error: .noPermission)
            }
            if openRC != kIOReturnSuccess { continue }
            defer { IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone)) }

            if !wired {
                let ok = sendProbe(device, target: EndgameGearModel.probeTargetMouse, debugLog: debugLog)
                    || sendProbe(device, target: EndgameGearModel.probeTargetAlt, debugLog: debugLog)
                if !ok { return ResetOutcome(backupURL: nil, outcome: nil, error: .mouseAsleep) }
            }

            guard let infoRaw = transactCmd(device, cmd: EndgameGearModel.cmdMouseInfo, wait: Self.infoWait, debugLog: debugLog),
                  case .ok(let mPID, let name, let gen, let verified, let fw) = ConfigCodec.parseMouseInfo(infoRaw) else {
                return ResetOutcome(backupURL: nil, outcome: nil, error: .identityFailed)
            }
            guard verified else {
                return ResetOutcome(backupURL: nil, outcome: nil, error: .unverifiedModel)
            }
            let identity = MouseIdentity(usbPID: usbPID, mousePID: mPID, name: name, gen: gen, verifiedWrite: verified, isWired: wired, mouseFW: fw, dongleFW: nil)

            // Mandatory fail-closed backup before hardware factory reset (0x13).
            guard let preBlob = readBlob(device, debugLog: debugLog),
                  let preConfig = ConfigCodec.parseBlob(preBlob, gen: gen) else {
                return ResetOutcome(backupURL: nil, outcome: nil, error: .preReadFailed)
            }
            guard let backupURL = saveBackup(blob: preBlob, config: preConfig, identity: identity) else {
                return ResetOutcome(backupURL: nil, outcome: nil, error: .backupFailed)
            }
            debugLog?("pre-reset backup saved: \(backupURL.path)")

            let packet = EndgameGearModel.makeCommand(cmd: EndgameGearModel.cmdFactoryReset, target: EndgameGearModel.targetDefault)
            guard setFeatureReport(device, packet: packet) == kIOReturnSuccess else {
                return ResetOutcome(backupURL: backupURL, outcome: nil, error: .writePowerFailed)
            }
            Thread.sleep(forTimeInterval: wired ? 1.2 : 1.6)
            if let raw = getFeatureReport(device, reportID: EndgameGearModel.reportIDCmd, length: EndgameGearModel.reportSizeCmd) {
                let norm = EndgameGearModel.normalizeReport(raw, expectedReportID: EndgameGearModel.reportIDCmd, expectedSize: EndgameGearModel.reportSizeCmd)
                if norm.count >= 2, norm[1] != EndgameGearModel.statusOK {
                    debugLog?(String(format: "factory reset post-read transitional status=0x%02X", norm[1]))
                }
            }
            return ResetOutcome(backupURL: backupURL, outcome: nil, error: nil)
        }
        return ResetOutcome(backupURL: nil, outcome: nil, error: .openFailed)
    }

    func pairDongle(defaultMode: Bool, debugLog: ((String) -> Void)? = nil) -> ApplyError? {
        lock.lock()
        defer { lock.unlock() }
        let dongles = findCandidates().filter { !EndgameGearModel.isWired(pid: $0.pid) }
        guard !dongles.isEmpty else { return .deviceMissing }
        for (device, _) in dongles {
            let openRC = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
            if openRC == kIOReturnNotPermitted { return .noPermission }
            if openRC != kIOReturnSuccess { continue }
            defer { IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone)) }

            let cmd = defaultMode ? EndgameGearModel.cmdPairDefault : EndgameGearModel.cmdPairDongle
            let packet = EndgameGearModel.makeCommand(cmd: cmd, target: EndgameGearModel.targetDefault)
            guard setFeatureReport(device, packet: packet) == kIOReturnSuccess else {
                return .noResponse
            }
            Thread.sleep(forTimeInterval: 0.30)
            if let raw = getFeatureReport(device, reportID: EndgameGearModel.reportIDCmd, length: EndgameGearModel.reportSizeCmd) {
                let norm = EndgameGearModel.normalizeReport(raw, expectedReportID: EndgameGearModel.reportIDCmd, expectedSize: EndgameGearModel.reportSizeCmd)
                if norm.count >= 2, norm[1] != EndgameGearModel.statusOK {
                    debugLog?(String(format: "pair cmd 0x%02X transitional status=0x%02X", cmd, norm[1]))
                }
            }
            debugLog?(String(format: "pair cmd 0x%02X sent", cmd))
            return nil
        }
        return .openFailed
    }

    func getPairData(debugLog: ((String) -> Void)? = nil) -> Result<String, ApplyError> {
        lock.lock()
        defer { lock.unlock() }
        let dongles = findCandidates().filter { !EndgameGearModel.isWired(pid: $0.pid) }
        guard !dongles.isEmpty else { return .failure(.deviceMissing) }
        for (device, _) in dongles {
            let openRC = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
            if openRC == kIOReturnNotPermitted { return .failure(.noPermission) }
            if openRC != kIOReturnSuccess { continue }
            defer { IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone)) }

            guard let resp = transactCmd(device, cmd: EndgameGearModel.cmdGetPairData, target: EndgameGearModel.targetDefault, wait: 0.35, debugLog: debugLog),
                  resp.count >= 32, resp[1] == EndgameGearModel.statusOK else {
                return .failure(.noResponse)
            }
            let slice = Array(resp[16..<32])
            let hex = EndgameGearModel.hex(slice, limit: 16).uppercased()
            return .success(hex)
        }
        return .failure(.openFailed)
    }

    private func transactWrite(_ device: IOHIDDevice, cmd: UInt8, payload: [UInt8], lenByte: UInt8, debugLog: ((String) -> Void)?) -> WriteStatus {
        let packet = EndgameGearModel.makeCommand(cmd: cmd, target: EndgameGearModel.targetWrite, payload: payload, lenByte: lenByte)
        for attempt in 1...3 {
            let rc = setFeatureReport(device, packet: packet)
            guard rc == kIOReturnSuccess else {
                debugLog?(String(format: "write 0x%02X SetReport err=0x%08X", cmd, UInt32(bitPattern: rc)))
                Thread.sleep(forTimeInterval: 0.08)
                continue
            }
            Thread.sleep(forTimeInterval: Self.writeSettle)
            guard let raw = getFeatureReport(device, reportID: EndgameGearModel.reportIDCmd, length: EndgameGearModel.reportSizeCmd) else {
                debugLog?(String(format: "write 0x%02X GetReport failed", cmd))
                continue
            }
            let norm = EndgameGearModel.normalizeReport(raw, expectedReportID: EndgameGearModel.reportIDCmd, expectedSize: EndgameGearModel.reportSizeCmd)
            let status = norm.count > 1 ? norm[1] : 0xFF
            debugLog?(String(format: "write 0x%02X attempt %d status=0x%02X", cmd, attempt, status))
            if status == EndgameGearModel.statusOK {
                return .ok
            }
            if status == EndgameGearModel.statusAsleep || status == EndgameGearModel.statusUnreachableAlt {
                return .asleep
            }
            if status == EndgameGearModel.statusBusy && attempt < 3 {
                Thread.sleep(forTimeInterval: 0.25 * Double(attempt))
                continue
            }
            return .failed
        }
        return .failed
    }

    private func setFeatureReport(_ device: IOHIDDevice, packet: [UInt8]) -> IOReturn {
        packet.withUnsafeBufferPointer { ptr in
            guard let base = ptr.baseAddress else { return kIOReturnBadArgument }
            return IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, CFIndex(packet[0]), base, packet.count)
        }
    }

    private func getFeatureReport(_ device: IOHIDDevice, reportID: UInt8, length: Int) -> [UInt8]? {
        var buffer = [UInt8](repeating: 0, count: length)
        buffer[0] = reportID
        var actualLength: CFIndex = length
        let rc = buffer.withUnsafeMutableBufferPointer { ptr -> IOReturn in
            guard let base = ptr.baseAddress else { return kIOReturnBadArgument }
            return IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, CFIndex(reportID), base, &actualLength)
        }
        guard rc == kIOReturnSuccess, actualLength > 0 else {
            return nil
        }
        return Array(buffer.prefix(actualLength))
    }

    private func intProperty(_ device: IOHIDDevice, key: String) -> Int? {
        guard let val = IOHIDDeviceGetProperty(device, key as CFString) else { return nil }
        return (val as? NSNumber)?.intValue
    }

    private func supportsVendorCollection(_ device: IOHIDDevice, page: Int, usage: Int) -> Bool {
        let primaryPage = intProperty(device, key: kIOHIDPrimaryUsagePageKey)
        let primaryUsage = intProperty(device, key: kIOHIDPrimaryUsageKey)
        // Never open a pointer interface (0x01 / 0x02), even if vendor collections appear on it.
        if primaryPage == 0x01 && primaryUsage == 0x02 {
            return false
        }
        if primaryPage == page && primaryUsage == usage {
            return true
        }
        guard let pairs = IOHIDDeviceGetProperty(device, kIOHIDDeviceUsagePairsKey as CFString) as? [[String: Any]] else {
            return false
        }
        for pair in pairs {
            let p = (pair[kIOHIDDeviceUsagePageKey as String] as? NSNumber)?.intValue
            let u = (pair[kIOHIDDeviceUsageKey as String] as? NSNumber)?.intValue
            if p == page && u == usage {
                return true
            }
        }
        return false
    }
}
