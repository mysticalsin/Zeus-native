import Foundation
import Testing
@testable import ZeusCore

@Suite("Wave 2 Sound, Fan Control, Telemetry, Displays, Energy & Permissions Policies")
struct Wave2UtilitiesTests {
    @Test func fanControlPolicyValidatesHelperArgsAndPresets() {
        #expect(FanControlPolicy.validatedHelperArguments(fanIndex: 0, targetRPM: nil, minRPM: 1200, maxRPM: 5800) == ["set-auto", "0"])
        #expect(FanControlPolicy.validatedHelperArguments(fanIndex: 1, targetRPM: 9000, minRPM: 1200, maxRPM: 5800) == ["set-rpm", "1", "5800"])
        #expect(FanControlPolicy.validatedHelperArguments(fanIndex: 0, targetRPM: 300, minRPM: 1200, maxRPM: 5800) == ["set-rpm", "0", "1200"])
        #expect(FanControlPolicy.validatedHelperArguments(fanIndex: -1, targetRPM: 3000, minRPM: 1200, maxRPM: 5800) == nil)
        #expect(FanControlPolicy.validatedHelperArguments(fanIndex: 8, targetRPM: 3000, minRPM: 1200, maxRPM: 5800) == nil)
        #expect(FanControlPolicy.automaticRestoreArguments(fanIndex: 3) == ["set-auto", "3"])
        #expect(FanControlPolicy.automaticRestoreArguments(fanIndex: 8) == nil)
        #expect(FanControlPolicy.parseSafetyCutoffC("92°C") == 92)
        #expect(FanControlPolicy.parseSafetyCutoffC("bad") == 95)
        for preset in FanControlPolicy.Preset.allCases {
            #expect(preset.points.count == 4)
        }
    }

    @Test func keepAwakeTriggersHonorAppsACExternalDisplayAndSafetyGuards() {
        let cfg = KeepAwakeTriggersPolicy.Config(
            onSelectedApps: true,
            triggerAppsRaw: "Xcode, com.apple.FinalCut",
            onACPower: true,
            onExternalDisplay: true
        )
        let appEnv = KeepAwakeTriggersPolicy.Environment(
            runningBundleIDs: ["com.apple.dt.Xcode"],
            runningAppNames: ["Xcode"],
            onACPower: false,
            hasExternalDisplay: false,
            batteryPercent: 50,
            thermalCritical: false
        )
        #expect(KeepAwakeTriggersPolicy.activeTrigger(config: cfg, env: appEnv, batteryFloor: 15, endWhenHot: true) == .appRunning("Xcode"))

        // Low battery blocks auto-trigger when on battery power.
        var lowBat = appEnv
        lowBat.batteryPercent = 10
        #expect(KeepAwakeTriggersPolicy.activeTrigger(config: cfg, env: lowBat, batteryFloor: 15, endWhenHot: true) == nil)

        // Critical thermal blocks auto-trigger even on AC power.
        var hotEnv = appEnv
        hotEnv.onACPower = true
        hotEnv.thermalCritical = true
        #expect(KeepAwakeTriggersPolicy.activeTrigger(config: cfg, env: hotEnv, batteryFloor: 15, endWhenHot: true) == nil)

        // External display triggers when apps aren't running.
        let dispEnv = KeepAwakeTriggersPolicy.Environment(onACPower: false, hasExternalDisplay: true, batteryPercent: 80)
        #expect(KeepAwakeTriggersPolicy.activeTrigger(config: cfg, env: dispEnv, batteryFloor: 15, endWhenHot: true) == .externalDisplay)
    }

    @Test func permissionAuditFlagsOnlyGrantedUnusedPermissions() {
        let granted: [PermissionAuditPolicy.PermissionID: Bool] = [
            .camera: true,
            .screen: true,
            .microphone: true,
            .calendar: false,
        ]
        let active = PermissionAuditPolicy.ActiveFeatures(
            voiceOrDictation: true,
            cameraFeatures: false,
            screenCaptureFeatures: false
        )
        let unused = PermissionAuditPolicy.unusedGrantedPermissions(granted: granted, activeFeatures: active)
        #expect(unused == [.camera, .screen])
    }

    @Test func displayHardwarePolicyEncodesDDCAudioEDIDAndXDRThermalSafety() {
        let vol = DisplayDeskHardwarePolicy.ddcSetAudioVolumePacket(unit: 0.5)
        #expect(vol.count == 6)
        #expect(vol[1] == 0x03)
        #expect(vol[2] == 0x62)
        #expect(vol[4] == 50)

        let mute = DisplayDeskHardwarePolicy.ddcSetAudioMutePacket(muted: true)
        #expect(mute[2] == 0x8D && mute[4] == 1)
        let unmute = DisplayDeskHardwarePolicy.ddcSetAudioMutePacket(muted: false)
        #expect(unmute[2] == 0x8D && unmute[4] == 2)

        #expect(DisplayDeskHardwarePolicy.edidKey(vendor: 0x0610, model: 0xA050, serial: 0x1234, fallbackID: "1") == "0610:a050:00001234")
        #expect(DisplayDeskHardwarePolicy.edidKey(vendor: 0, model: 0, serial: 0, fallbackID: "42") == "display:42")

        #expect(DisplayDeskHardwarePolicy.safeXDRHeadroom(enabled: true, maxPotentialEDR: 3.0, thermalSeriousOrCritical: false) == 2.0)
        #expect(DisplayDeskHardwarePolicy.safeXDRHeadroom(enabled: true, maxPotentialEDR: 3.0, thermalSeriousOrCritical: true) == 1.0)
        #expect(DisplayDeskHardwarePolicy.safeXDRHeadroom(enabled: false, maxPotentialEDR: 3.0, thermalSeriousOrCritical: false) == 1.0)
    }

    @Test func telemetryAlertsCoverMemoryPressureLowDiskAndConfigurableThresholds() {
        let thresholds = SystemTelemetryAlerts.Thresholds(
            cpuPercent: SystemTelemetryAlerts.parsePercent("85%", fallback: 92),
            memoryPercent: SystemTelemetryAlerts.parsePercent("85%", fallback: 90),
            diskLowBytes: SystemTelemetryAlerts.parseDiskLowBytes("20 GB"),
            cooldownSeconds: 60,
            sustainedSamples: 1
        )
        var eval = SystemTelemetryAlerts.Evaluator(thresholds: thresholds)
        let sample = SystemTelemetryAlerts.Sample(
            cpuPercent: 40,
            memoryPercent: 88,
            memoryPressureLevel: 2,
            diskFreeBytes: 12 * 1_073_741_824,
            diskTotalBytes: 500 * 1_073_741_824
        )
        let alerts = eval.evaluate(sample, enabled: true, at: Date(timeIntervalSince1970: 1000))
        let kinds = Set(alerts.map(\.kind))
        #expect(kinds.contains(.highMemoryPressure))
        #expect(kinds.contains(.lowDiskSpace))
        #expect(SystemTelemetryAlerts.parseDiskLowBytes("Off") == 0)
        #expect(SystemTelemetryAlerts.formatMinutesRemaining(125) == "2h 5m")
        #expect(SystemTelemetryAlerts.formatMinutesRemaining(nil) == nil)
    }

    @Test func musicLaunchBlockerMediaKeyWindowGateAndHeadphoneCeiling() {
        let now = Date(timeIntervalSince1970: 2000)
        #expect(!MusicLaunchBlockerPolicy.shouldBlockLaunch(
            enabled: true, bundleID: MusicLaunchBlockerPolicy.appleMusicBundleID,
            allowUntil: nil, now: now, mediaKeyOnly: true, lastMediaKeyAt: nil
        ))
        #expect(MusicLaunchBlockerPolicy.shouldBlockLaunch(
            enabled: true, bundleID: MusicLaunchBlockerPolicy.appleMusicBundleID,
            allowUntil: nil, now: now, mediaKeyOnly: true, lastMediaKeyAt: now.addingTimeInterval(-1.5)
        ))
        #expect(!MusicLaunchBlockerPolicy.shouldBlockLaunch(
            enabled: true, bundleID: MusicLaunchBlockerPolicy.appleMusicBundleID,
            allowUntil: nil, now: now, mediaKeyOnly: true, lastMediaKeyAt: now.addingTimeInterval(-10)
        ))
        #expect(HeadphoneQuiet.parseCeiling("20%") == 0.2)
        let drop = HeadphoneQuiet.drop(symbol: "headphones", name: "AirPods", current: "0.35", ceiling: 0.2)
        #expect(drop?.unit == 0.2)
    }

    @Test func automaticFanRestoreClearsModeAndForceBitAndHeatRefusesManualRPM() {
        #expect(FanControlPolicy.automaticRestoreWrites == ["mode-auto", "clear-force-bit"])
        #expect(FanControlPolicy.manualEngageWrites == ["mode-manual", "set-force-bit", "target-rpm"])
        #expect(FanControlPolicy.releaseSucceeded(modeWriteOK: true, forceMaskWriteOK: false))
        #expect(FanControlPolicy.releaseSucceeded(modeWriteOK: false, forceMaskWriteOK: true))
        #expect(!FanControlPolicy.releaseSucceeded(modeWriteOK: false, forceMaskWriteOK: false))
        #expect(FanControlPolicy.manualTargetMayBeWritten(modeWriteOK: false, forceMaskWriteOK: true))
        #expect(!FanControlPolicy.manualTargetMayBeWritten(modeWriteOK: false, forceMaskWriteOK: false))
        #expect(!FanControlPolicy.forceMaskWriteAllowed(readOK: false))
        #expect(FanControlPolicy.forceMaskWriteAllowed(readOK: true))
        #expect(FanControlPolicy.helperHeatBackstopC == 95)
        #expect(FanControlPolicy.helperCommand(requestedRPM: true, proximityC: 95) == .setAuto)
        #expect(FanControlPolicy.helperCommand(requestedRPM: true, proximityC: 94.9) == .setRPM)
        #expect(FanControlPolicy.helperCommand(requestedRPM: true, proximityC: nil) == .setRPM)
        #expect(FanControlPolicy.helperCommand(requestedRPM: true, proximityC: .nan) == .setRPM)
        #expect(FanControlPolicy.helperCommand(requestedRPM: false, proximityC: 120) == .setAuto)
    }

    @Test func audioPriorityPolicyOrdersMergesAndTargetsHighestConnectedDevice() {
        let parsed = AudioPriorityPolicy.parseOrder("AirPods Pro\nUSB DAC, airpods pro\n\nMacBook Speakers")
        #expect(parsed == ["AirPods Pro", "USB DAC", "MacBook Speakers"])
        #expect(AudioPriorityPolicy.serializeOrder(parsed) == "AirPods Pro\nUSB DAC\nMacBook Speakers")

        let moved = AudioPriorityPolicy.moveEntry(in: parsed, from: 2, delta: -1)
        #expect(moved == ["AirPods Pro", "MacBook Speakers", "USB DAC"])
        #expect(AudioPriorityPolicy.moveEntry(in: parsed, from: 0, delta: -1) == parsed)
        #expect(AudioPriorityPolicy.moveEntry(in: parsed, from: 2, delta: 1) == parsed)

        let dac = AudioPriorityPolicy.Device(uid: "uid-dac", name: "USB DAC", objectID: 42)
        let speakers = AudioPriorityPolicy.Device(uid: "uid-spk", name: "MacBook Speakers", objectID: 11)
        let bt = AudioPriorityPolicy.Device(uid: "uid-bt", name: "Studio Mic", objectID: 77)

        let target = AudioPriorityPolicy.targetDevice(
            connected: [speakers, dac],
            priorityOrder: parsed,
            currentDefaultUID: "uid-spk"
        )
        #expect(target == dac)

        // Already on highest-priority connected device yields nil (no redundant switch).
        let alreadyActive = AudioPriorityPolicy.targetDevice(
            connected: [speakers, dac],
            priorityOrder: parsed,
            currentDefaultUID: "uid-dac"
        )
        #expect(alreadyActive == nil)

        let merged = AudioPriorityPolicy.mergedOrder(saved: ["USB DAC"], connected: [dac, bt])
        #expect(merged == ["USB DAC", "Studio Mic"])
    }

    @Test func displayBrightnessStepXDRBoostAndDDCGetVCPReplyParsing() {
        #expect(DisplayDeskHardwarePolicy.brightnessStepDelta(choice: "Full (1/16)", legacyHalfStep: false) == (1.0 / 16.0))
        #expect(DisplayDeskHardwarePolicy.brightnessStepDelta(choice: "Full (1/16)", legacyHalfStep: true) == (1.0 / 32.0))
        #expect(DisplayDeskHardwarePolicy.brightnessStepDelta(choice: "Half (1/32)", legacyHalfStep: false) == (1.0 / 32.0))
        #expect(DisplayDeskHardwarePolicy.brightnessStepDelta(choice: "Quarter (1/64)", legacyHalfStep: false) == (1.0 / 64.0))

        #expect(DisplayDeskHardwarePolicy.xdrBoostFactor(forChoice: "Standard (1.5x)") == 1.5)
        #expect(DisplayDeskHardwarePolicy.xdrBoostFactor(forChoice: "High (1.75x)") == 1.75)
        #expect(DisplayDeskHardwarePolicy.xdrBoostFactor(forChoice: "Maximum (2.0x)") == 2.0)
        #expect(DisplayDeskHardwarePolicy.safeXDRHeadroom(
            enabled: true,
            maxPotentialEDR: 2.0,
            thermalSeriousOrCritical: false,
            requestedBoost: 1.5
        ) == 1.5)

        let getReq = DisplayDeskHardwarePolicy.ddcGetVCPPacket(vcp: 0x10)
        #expect(getReq.count == 4)
        #expect(getReq[0] == 0x82 && getReq[1] == 0x01 && getReq[2] == 0x10)
        #expect(getReq[3] == (0x6E ^ 0x51 ^ 0x82 ^ 0x01 ^ 0x10))

        // Build valid 11-byte reply: max=100 (0x0064), current=75 (0x004B) for VCP 0x10.
        var body: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x4B]
        var checksum: UInt8 = 0x50
        for b in body { checksum ^= b }
        body.append(checksum)

        let reading = DisplayDeskHardwarePolicy.parseDDCGetVCPReply(body, expectedVCP: 0x10)
        #expect(reading == DisplayDeskHardwarePolicy.DDCVCPReading(vcp: 0x10, currentValue: 75, maxValue: 100))
        #expect(reading?.normalizedUnit == 0.75)

        // Optional leading padding byte is accepted.
        let paddedReading = DisplayDeskHardwarePolicy.parseDDCGetVCPReply([0x00] + body, expectedVCP: 0x10)
        #expect(paddedReading == reading)

        // Wrong VCP or corrupted checksum is rejected.
        #expect(DisplayDeskHardwarePolicy.parseDDCGetVCPReply(body, expectedVCP: 0x62) == nil)
        var bad = body
        bad[10] ^= 0xFF
        #expect(DisplayDeskHardwarePolicy.parseDDCGetVCPReply(bad, expectedVCP: 0x10) == nil)
    }
}
