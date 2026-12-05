import Foundation
import Testing
@testable import Zeus
import ZeusCore

@Suite("Wave 2 Rust Telemetry/Fan FFI bridge and default-off/import-safety proof")
struct Wave2TelemetryAndDisplayProofTests {
    @Test func rustFanCurveTelemetryRingAndAlertEngineRoundTrip() {
        let fan = RustFanController()
        fan.configure(mode: .curve, manualRPM: 3000, hysteresisC: 3.0, safetyCutoffC: 95.0, staleTimeoutSeconds: 10.0)
        fan.setCurve(FanControlPolicy.Preset.balanced.points)

        let normal = fan.eval(tempC: 65.0, sensorAgeSeconds: 0.5, minRPM: 1200, maxRPM: 6200)
        #expect(!normal.releaseToAuto)
        #expect(!normal.safetyTripped)
        #expect(normal.targetRPM >= 2900 && normal.targetRPM <= 3000)

        // Thermal safety cutoff immediately releases fan control back to macOS Auto.
        let overheat = fan.eval(tempC: 96.0, sensorAgeSeconds: 0.5, minRPM: 1200, maxRPM: 6200)
        #expect(overheat.releaseToAuto)
        #expect(overheat.safetyTripped)

        // Telemetry ring tracks 60 samples and session byte accumulators.
        let ring = RustTelemetryRing()
        for i in 1...70 {
            ring.push(
                cpuPercent: Double(i),
                gpuPercent: 25,
                memoryPercent: 60,
                temperatureC: 58,
                fanRPM: 2400,
                netDownBPS: 4096,
                netUpBPS: 1024,
                deltaDownBytes: 1000,
                deltaUpBytes: 500
            )
        }
        let cpuHist = ring.history(.cpu, maxCount: 60)
        #expect(cpuHist.count == 60)
        #expect(cpuHist.first == 11.0)
        #expect(cpuHist.last == 70.0)
        #expect(ring.sessionDownBytes == 70_000)
        #expect(ring.sessionUpBytes == 35_000)
        ring.resetSession()
        #expect(ring.sessionDownBytes == 0)

        // Alert engine fires memory pressure and low disk alerts after sustained streak.
        let alerts = RustAlertEngine()
        alerts.setThresholds(SystemTelemetryAlerts.Thresholds(
            cpuPercent: 90,
            memoryPercent: 85,
            diskLowBytes: 10 * 1_073_741_824,
            cooldownSeconds: 120,
            sustainedSamples: 2
        ))
        let stressed = SystemTelemetryAlerts.Sample(
            cpuPercent: 50,
            memoryPercent: 90,
            memoryPressureLevel: 2,
            diskFreeBytes: 6 * 1_073_741_824,
            diskTotalBytes: 500 * 1_073_741_824
        )
        #expect(alerts.evaluate(stressed, enabled: true, nowUptime: 10.0).isEmpty)
        let fired = alerts.evaluate(stressed, enabled: true, nowUptime: 12.0)
        let kinds = Set(fired.map(\.kind))
        #expect(kinds.contains(.highMemoryPressure))
        #expect(kinds.contains(.lowDiskSpace))
    }

    @MainActor
    @Test func everyWave2SwitchDefaultsOffAndIsImportProtected() {
        let wave2Toggles = [
            "music.blockMediaKeyOnly",
            "display.halfStepBrightness",
            "display.xdrHeadroom",
            "fan.controlEnabled",
            "keepAwake.onSelectedApps",
            "keepAwake.onACPower",
            "keepAwake.onExternalDisplay",
        ]
        for key in wave2Toggles {
            let option = SettingsCatalog.option(key)
            #expect(option != nil, "Missing catalog option \(key)")
            #expect(option?.defaultValue == "false", "\(key) must default to false")
            #expect(SettingsStore.neverEnabledByImport.contains(key), "\(key) must be protected against import")
        }
    }
}
