import AppKit
import CryptoKit
import Foundation
import Observation
import ZeusCore

/// Opt-in Mac fan controller powered by the Rust `RustFanController` curve DSP & thermal safety engine
/// and a strictly scoped, user-installed privileged SMC helper (`/Library/PrivilegedHelperTools/app.zeus.smc-helper`).
///
/// Safety invariants:
/// - Launches off (`fan.controlEnabled` default false, protected against settings import).
/// - Never requests administrator privileges at launch or while off; helper installs ONLY when the owner
///   explicitly clicks "Install fan helper...".
/// - Automatically restores macOS native automatic fan control on app exit, sleep, disable, mode=Auto,
///   or whenever the Rust thermal/stale-sensor safety guard trips (`>= safetyCutoffC` or stale > 15 s).
final class FanHelperGenerationGate: @unchecked Sendable {
    private let lock = NSLock()
    private var generation: UInt64 = 0

    func current() -> UInt64 { lock.withLock { generation } }
    @discardableResult
    func bump() -> UInt64 {
        lock.withLock {
            generation &+= 1
            return generation
        }
    }
}

actor FanHelperExecutor {
    private let gate: FanHelperGenerationGate
    private let helperPath: String

    private let launch: @Sendable (String, [String]) async -> Void

    init(gate: FanHelperGenerationGate, helperPath: String,
         launch: @escaping @Sendable (String, [String]) async -> Void) {
        self.gate = gate
        self.helperPath = helperPath
        self.launch = launch
    }

    func applyTarget(args: [String], expectedGeneration: UInt64) async {
        guard gate.current() == expectedGeneration,
              FileManager.default.isExecutableFile(atPath: helperPath) else { return }
        await run(args)
    }

    func restoreAuto(indices: [Int]) async {
        guard FileManager.default.isExecutableFile(atPath: helperPath) else { return }
        for idx in indices {
            if let args = FanControlPolicy.automaticRestoreArguments(fanIndex: idx) {
                await run(args)
            }
        }
    }

    private func run(_ args: [String]) async {
        let path = helperPath
        let launch = launch
        await FanControlController.runHelper(
            arguments: args, binary: try? Data(contentsOf: URL(fileURLWithPath: path)), ownerUID: getuid()
        ) { await launch(path, $0) }
    }
}

@MainActor
@Observable
final class FanControlController {
    static let shared = FanControlController()

    nonisolated static let helperPath = "/Library/PrivilegedHelperTools/app.zeus.smc-helper"

    private(set) var fans: [FanControlPolicy.FanReading] = []
    private(set) var helperInstalled: Bool = false
    /// Why an installed helper will not be asked to set fan speeds (an older one, or another account's).
    private(set) var helperIssue: String?
    private(set) var safetyTripped: Bool = false
    private(set) var lastTargetRPM: Int?
    private(set) var statusNote: String?
    private(set) var busy: Bool = false

    @ObservationIgnored private let installedHelperPath: String
    @ObservationIgnored private let launchHelper: @Sendable (String, [String]) async -> Void
    /// A refused helper is asked once per launch to hand the fans back.
    @ObservationIgnored private var releasedForRefusedHelper = false
    @ObservationIgnored private let engine = RustFanController()
    @ObservationIgnored private let helperGate = FanHelperGenerationGate()
    @ObservationIgnored private lazy var helperExecutor = FanHelperExecutor(gate: helperGate, helperPath: installedHelperPath, launch: launchHelper)
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var sleepObserver: NSObjectProtocol?
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    @ObservationIgnored private var lastSensorSampleAt: TimeInterval = 0
    @ObservationIgnored private var lastTempC: Double?
    @ObservationIgnored private var lastAppliedCurveKey: String?
    @ObservationIgnored private var controlActive = false
    @ObservationIgnored private var isSleeping = false
    @ObservationIgnored private var tickInFlight = false

    init(
        helperPath: String = FanControlController.helperPath,
        launch: @escaping @Sendable (String, [String]) async -> Void = {
            _ = await FanControlController.runAsyncProcess(path: $0, args: $1)
        }
    ) {
        installedHelperPath = helperPath
        launchHelper = launch
    }

    var isEnabled: Bool {
        SettingsStore.shared.bool(FanControlPolicy.enabledSettingID)
    }

    var mode: FanControlPolicy.Mode {
        FanControlPolicy.Mode(rawValue: SettingsStore.shared.string(FanControlPolicy.modeSettingID)) ?? .auto
    }

    var preset: FanControlPolicy.Preset {
        FanControlPolicy.Preset(rawValue: SettingsStore.shared.string(FanControlPolicy.presetSettingID)) ?? .balanced
    }

    var manualRPM: Double {
        FanControlPolicy.parseRPM(SettingsStore.shared.string(FanControlPolicy.manualRPMSettingID))
    }

    var safetyCutoffC: Double {
        FanControlPolicy.parseSafetyCutoffC(SettingsStore.shared.string(FanControlPolicy.safetyCutoffSettingID))
    }

    func refreshHelperStatus() {
        helperInstalled = FileManager.default.isExecutableFile(atPath: installedHelperPath)
        helperIssue = helperInstalled ? FanHelperIdentity.refusal(
            arguments: ["set-rpm"], binary: try? Data(contentsOf: URL(fileURLWithPath: installedHelperPath)), ownerUID: getuid()
        ) : nil
    }

    /// Fans forced by the Zeus that installed an older helper would otherwise stay forced.
    func releaseFansIfHelperRefused() {
        refreshHelperStatus()
        guard helperIssue != nil, !releasedForRefusedHelper else { return }
        releasedForRefusedHelper = true
        restoreAllAuto(immediate: false)
    }

    func sync() {
        refreshHelperStatus()
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else {
            stop(immediate: false)
            return
        }
        releaseFansIfHelperRefused()
        guard isEnabled else {
            stop(immediate: false)
            return
        }
        guard !isSleeping else { return }
        engine.configure(
            mode: mode,
            manualRPM: manualRPM,
            hysteresisC: 2.0,
            safetyCutoffC: safetyCutoffC,
            staleTimeoutSeconds: 15.0
        )
        applyCurveIfNeeded(preset)
        installSleepGuards()
        if timer == nil {
            tick()
            timer = PointingTimers.repeating(every: 3.0) { [weak self] in
                self?.tick()
            }
        } else {
            tick()
        }
    }

    /// Stops active fan control and restores Apple automatic control across all fans.
    /// Pass `immediate: true` during `applicationWillTerminate` or `willSleepNotification`.
    func stop(immediate: Bool = true) {
        helperGate.bump()
        timer?.invalidate()
        timer = nil
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
            self.sleepObserver = nil
        }
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        if controlActive {
            restoreAllAuto(immediate: immediate)
        }
        controlActive = false
        isSleeping = false
        lastTargetRPM = nil
        lastAppliedCurveKey = nil
        safetyTripped = false
        engine.reset()
    }

    func restoreAllAuto(immediate: Bool = false) {
        helperGate.bump()
        refreshHelperStatus()
        guard helperInstalled else {
            controlActive = false
            lastTargetRPM = nil
            return
        }
        let indices = fans.isEmpty ? [0, 1] : fans.map(\.index)
        controlActive = false
        lastTargetRPM = nil
        if immediate {
            Self.spawnHelperImmediate(args: ["set-auto-all"])
        } else {
            let executor = helperExecutor
            Task.detached(priority: .utility) {
                await executor.restoreAuto(indices: indices)
            }
        }
    }

    /// Switches settings back to Auto (macOS) and immediately releases hardware fan control.
    func switchToAutoAndRestore() {
        SettingsStore.shared.set(FanControlPolicy.modeSettingID, FanControlPolicy.Mode.auto.rawValue)
        restoreAllAuto(immediate: false)
    }

    /// Explicitly installs the audited, single-purpose SMC fan helper after standard macOS administrator consent.
    func installHelper() {
        guard !TopBarStyle.isSnapshot, !busy else { return }
        busy = true
        statusNote = "Building and installing fan helper…"
        Task { @MainActor [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) {
                await Self.compileAndInstallHelper()
            }.value
            guard let self else { return }
            self.busy = false
            self.refreshHelperStatus()
            self.statusNote = outcome
            if self.helperInstalled && self.isEnabled {
                self.sync()
            }
        }
    }

    /// Restores macOS Auto fan control, waits for helper auto-restore to finish, and removes the privileged helper cleanly.
    func uninstallHelper() {
        guard !TopBarStyle.isSnapshot, !busy else { return }
        helperGate.bump()
        SettingsStore.shared.set(FanControlPolicy.modeSettingID, FanControlPolicy.Mode.auto.rawValue)
        controlActive = false
        lastTargetRPM = nil
        let indices = fans.isEmpty ? [0, 1] : fans.map(\.index)
        let executor = helperExecutor
        busy = true
        statusNote = "Removing fan helper…"
        Task { @MainActor [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) {
                await executor.restoreAuto(indices: indices)
                return await Self.removeInstalledHelper()
            }.value
            guard let self else { return }
            self.busy = false
            self.refreshHelperStatus()
            self.statusNote = outcome
        }
    }

    private func applyCurveIfNeeded(_ preset: FanControlPolicy.Preset) {
        let customRaw = SettingsStore.shared.string(FanControlPolicy.customCurvePointsSettingID)
        let key = preset == .custom ? "custom:\(customRaw)" : preset.rawValue
        guard lastAppliedCurveKey != key else { return }
        lastAppliedCurveKey = key
        if preset == .custom {
            let pts = FanControlPolicy.parseCustomCurve(customRaw)
            engine.setCurve(pts.map { (tempC: $0.tempC, fraction: $0.fraction) })
        } else {
            engine.setCurve(preset.points)
        }
    }

    private func installSleepGuards() {
        let center = NSWorkspace.shared.notificationCenter
        if sleepObserver == nil {
            sleepObserver = center.addObserver(
                forName: NSWorkspace.willSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isSleeping = true
                    self.timer?.invalidate()
                    self.timer = nil
                    self.restoreAllAuto(immediate: true)
                }
            }
        }
        if wakeObserver == nil {
            wakeObserver = center.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isSleeping = false
                    if self.isEnabled {
                        self.sync()
                    }
                }
            }
        }
    }

    private func tick() {
        guard !tickInFlight, !isSleeping else { return }
        tickInFlight = true
        let tickGen = helperGate.current()
        Task { @MainActor [weak self] in
            let snapshot = await Task.detached(priority: .utility) {
                (SystemTelemetrySampler.fanReadings(), SystemTelemetrySampler.hardwareTemperatureCelsius())
            }.value
            guard let self else { return }
            defer { self.tickInFlight = false }
            self.fans = snapshot.0
            let now = ProcessInfo.processInfo.systemUptime
            if let temp = snapshot.1 {
                self.lastTempC = temp
                self.lastSensorSampleAt = now
            }
            guard self.isEnabled, !self.isSleeping, self.helperGate.current() == tickGen else { return }
            // Re-read current live settings after awaiting sensors so mode/RPM changes are never clobbered by stale captures.
            let currentMode = self.mode
            let currentManual = self.manualRPM
            let currentCutoff = self.safetyCutoffC
            let currentPreset = self.preset
            let perFanOverrides = FanControlPolicy.parsePerFanManual(
                SettingsStore.shared.string(FanControlPolicy.perFanManualRPMSettingID)
            )
            self.engine.configure(
                mode: currentMode,
                manualRPM: currentManual,
                hysteresisC: 2.0,
                safetyCutoffC: currentCutoff,
                staleTimeoutSeconds: 15.0
            )
            self.applyCurveIfNeeded(currentPreset)

            guard !self.fans.isEmpty else {
                self.statusNote = "No hardware fans detected on this Mac."
                return
            }
            let age = self.lastTempC == nil ? 999.0 : max(0.0, now - self.lastSensorSampleAt)
            let tempC = self.lastTempC ?? Double.nan
            let primaryMin = Double(self.fans.map(\.minRPM).max() ?? 1200)
            let primaryMax = Double(self.fans.map(\.maxRPM).min() ?? 6000)
            let result = self.engine.eval(
                tempC: tempC,
                sensorAgeSeconds: age,
                minRPM: primaryMin,
                maxRPM: max(primaryMin, primaryMax)
            )
            self.safetyTripped = result.safetyTripped
            if result.releaseToAuto {
                if self.controlActive {
                    self.restoreAllAuto(immediate: false)
                }
                self.lastTargetRPM = nil
                if result.safetyTripped {
                    self.statusNote = "Thermal safety restored macOS automatic fan control."
                } else {
                    self.statusNote = nil
                }
                return
            }
            let safeTargetRPM = result.targetRPM.isFinite
                ? Int(min(max(result.targetRPM.rounded(), 0), 20_000))
                : 0
            guard self.helperInstalled else {
                self.lastTargetRPM = safeTargetRPM
                self.statusNote = "Install the opt-in fan helper to apply \(safeTargetRPM) RPM."
                return
            }
            if let issue = self.helperIssue {
                self.lastTargetRPM = safeTargetRPM
                self.statusNote = issue
                return
            }
            self.controlActive = true
            self.lastTargetRPM = safeTargetRPM
            self.statusNote = nil
            let executor = self.helperExecutor
            let applyGen = self.helperGate.current()
            let safeFraction = result.fraction.isFinite ? min(max(result.fraction, 0), 1) : 0
            let safeManualRPM = currentManual.isFinite
                ? Int(min(max(currentManual.rounded(), 0), 20_000))
                : safeTargetRPM
            for fan in self.fans {
                let interpolated = Double(fan.minRPM) + safeFraction * Double(max(0, fan.maxRPM - fan.minRPM))
                let target = interpolated.isFinite ? Int(min(max(interpolated.rounded(), 0), 20_000)) : fan.minRPM
                let rpm: Int
                if currentMode == .manual {
                    rpm = perFanOverrides[fan.index] ?? safeManualRPM
                } else {
                    rpm = target
                }
                if let args = FanControlPolicy.validatedHelperArguments(
                    fanIndex: fan.index,
                    targetRPM: rpm,
                    minRPM: fan.minRPM,
                    maxRPM: fan.maxRPM
                ) {
                    Task.detached(priority: .utility) {
                        await executor.applyTarget(args: args, expectedGeneration: applyGen)
                    }
                }
            }
        }
    }

    private nonisolated static func spawnHelperImmediate(args: [String]) {
        guard FileManager.default.isExecutableFile(atPath: helperPath) else { return }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: helperPath)
        proc.arguments = args
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try? proc.run()
    }

    /// The one door to the privileged helper. Returns why it stayed shut, or nil when it ran.
    @discardableResult
    nonisolated static func runHelper(
        arguments: [String],
        binary: Data?,
        ownerUID: UInt32,
        launch: @Sendable ([String]) async -> Void
    ) async -> String? {
        if let why = FanHelperIdentity.refusal(arguments: arguments, binary: binary, ownerUID: ownerUID) { return why }
        await launch(arguments)
        return nil
    }

    nonisolated static func helperCompileArguments(source: String, binary: String, ownerUID: UInt32) -> [String] {
        ["-O2", "-Wall", "-DZEUS_OWNER_UID=\(ownerUID)", "-framework", "IOKit", "-framework", "CoreFoundation", source, "-o", binary]
    }

    private nonisolated static func compileAndInstallHelper() async -> String {
        let clangPath = "/usr/bin/clang"
        guard FileManager.default.isExecutableFile(atPath: clangPath) else {
            return "Xcode Command Line Tools (/usr/bin/clang) are needed. Run `xcode-select --install` in Terminal, then click Install again."
        }
        let fm = FileManager.default
        let stagingBase = ZeusPaths.supportDirectory.appendingPathComponent("Staging", isDirectory: true)
        let tempDir = stagingBase.appendingPathComponent("zeus-smc-\(UUID().uuidString)", isDirectory: true)
        let srcURL = tempDir.appendingPathComponent("zeus_smc_helper.c")
        let binURL = tempDir.appendingPathComponent("app.zeus.smc-helper")
        defer { try? fm.removeItem(at: tempDir) }
        do {
            try fm.createDirectory(at: stagingBase, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try fm.createDirectory(at: tempDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try helperCSource.write(to: srcURL, atomically: true, encoding: .utf8)
        } catch {
            return "Could not stage fan helper source."
        }
        let compiled = await runAsyncProcess(
            path: clangPath,
            args: helperCompileArguments(source: srcURL.path, binary: binURL.path, ownerUID: getuid())
        )
        guard compiled, let binData = try? Data(contentsOf: binURL), !binData.isEmpty else {
            return "Could not compile fan helper. Ensure Command Line Tools are installed (`xcode-select --install`)."
        }
        let expectedSHA256 = SHA256.hash(data: binData).map { String(format: "%02x", $0) }.joined()
        let script = """
        on run argv
            set srcPath to quoted form of (item 1 of argv)
            set dstPath to quoted form of (item 2 of argv)
            set expectedHash to quoted form of (item 3 of argv)
            set cmd to "umask 077 && /bin/mkdir -p /Library/PrivilegedHelperTools && tmp=$(/usr/bin/mktemp /Library/PrivilegedHelperTools/.app.zeus.smc-helper.XXXXXX) && trap '/bin/rm -f \\"$tmp\\"' EXIT && /bin/cp " & srcPath & " \\"$tmp\\" && actual=$(/usr/bin/shasum -a 256 \\"$tmp\\" | /usr/bin/awk '{print $1}') && [ \\"$actual\\" = " & expectedHash & " ] && /usr/sbin/chown root:wheel \\"$tmp\\" && /bin/chmod 4755 \\"$tmp\\" && /bin/mv -f \\"$tmp\\" " & dstPath
            do shell script cmd with administrator privileges
        end run
        """
        let installed = await runAsyncProcess(
            path: "/usr/bin/osascript",
            args: ["-e", script, "--", binURL.path, helperPath, expectedSHA256]
        )
        guard installed else {
            return "Administrator authorization cancelled; macOS automatic fan control unchanged."
        }
        return "Fan helper installed. macOS automatic control restores on quit, sleep, or high temperature."
    }

    private nonisolated static func removeInstalledHelper() async -> String {
        let script = """
        on run argv
            set dstPath to quoted form of (item 1 of argv)
            do shell script "/bin/rm -f " & dstPath with administrator privileges
        end run
        """
        let removed = await runAsyncProcess(
            path: "/usr/bin/osascript",
            args: ["-e", script, "--", helperPath]
        )
        guard removed else {
            return "Could not remove fan helper."
        }
        return "Fan helper removed and macOS automatic fan control restored."
    }

    nonisolated static func runAsyncProcess(path: String, args: [String]) async -> Bool {
        await withCheckedContinuation { continuation in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: path)
            proc.arguments = args
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            proc.terminationHandler = { finished in
                continuation.resume(returning: finished.terminationStatus == 0)
            }
            do {
                try proc.run()
            } catch {
                proc.terminationHandler = nil
                continuation.resume(returning: false)
            }
        }
    }

    /// Minimal, strictly scoped AppleSMC fan helper C source.
    /// Accepts ONLY `set-auto-all`, `set-auto <fan 0..7>`, or `set-rpm <fan 0..7> <rpm>` (clamped to hardware `F{i}Mn`..`F{i}Mx`, min 1200 RPM).
    /// Automatic restore attempts both the mode byte and this fan's force bit (`FanControlPolicy.automaticRestoreWrites`).
    /// A proximity reading at or above `FanControlPolicy.helperHeatBackstopC` (or zero readable thermal sensors) turns `set-rpm` into that restore.
    nonisolated static let helperCSource = #"""
    #include <CoreFoundation/CoreFoundation.h>
    #include <IOKit/IOKitLib.h>
    #include <errno.h>
    #include <fcntl.h>
    #include <math.h>
    #include <stdint.h>
    #include <stdio.h>
    #include <stdlib.h>
    #include <string.h>
    #include <sys/event.h>
    #include <sys/file.h>
    #include <sys/types.h>
    #include <unistd.h>

    #ifndef ZEUS_OWNER_UID
    #error "ZEUS_OWNER_UID must name the account that installs the helper"
    #endif
    #define ZEUS_TEXT2(x) #x
    #define ZEUS_TEXT(x) ZEUS_TEXT2(x)
    /* FanHelperIdentity.marker: the app reads this from the file and never runs a helper without it. */
    static const char helper_marker[] = "ZEUS-SMC-HELPER protocol=2 owner=" ZEUS_TEXT(ZEUS_OWNER_UID) ";";
    /* Fixed in every installed build. Only the test harness points these somewhere else. */
    #ifndef HELPER_PATH
    #define HELPER_PATH "/Library/PrivilegedHelperTools/app.zeus.smc-helper"
    #endif
    #ifndef WATCHDOG_LOCK_DIR
    #define WATCHDOG_LOCK_DIR "/var/run"
    #endif

    typedef struct { uint8_t major, minor, build, reserved; uint16_t release; } SMCVers;
    typedef struct { uint16_t version, length; uint32_t cpuPLimit, gpuPLimit, memPLimit; } SMCPLimit;
    typedef struct { uint32_t dataSize, dataType; uint8_t dataAttributes; } SMCKeyInfo;
    typedef struct {
        uint32_t key;
        SMCVers vers;
        SMCPLimit pLimitData;
        SMCKeyInfo keyInfo;
        uint8_t result, status, data8;
        uint32_t data32;
        uint8_t bytes[32];
    } SMCKeyData;
    _Static_assert(sizeof(SMCKeyData) == 80, "SMCKeyData must be 80 bytes");

    static uint32_t fourcc(const char *s) {
        return ((uint32_t)(uint8_t)s[0] << 24) | ((uint32_t)(uint8_t)s[1] << 16)
             | ((uint32_t)(uint8_t)s[2] << 8)  |  (uint32_t)(uint8_t)s[3];
    }

    static int smc_read_info(io_connect_t conn, uint32_t key, SMCKeyInfo *info) {
        SMCKeyData in = {0}, out = {0};
        size_t outSize = sizeof(SMCKeyData);
        in.key = key;
        in.data8 = 9;
        if (IOConnectCallStructMethod(conn, 2, &in, sizeof(in), &out, &outSize) != KERN_SUCCESS || out.result != 0) return -1;
        *info = out.keyInfo;
        return 0;
    }

    static int smc_read_bytes(io_connect_t conn, const char *k, uint8_t *buf, uint32_t expectedLen, SMCKeyInfo *outInfo) {
        SMCKeyInfo info;
        uint32_t key = fourcc(k);
        if (smc_read_info(conn, key, &info) != 0 || info.dataSize == 0) return -1;
        if (expectedLen > 0 && info.dataSize != expectedLen) return -1;
        if (info.dataSize > 32) return -1;
        SMCKeyData in = {0}, out = {0};
        size_t outSize = sizeof(SMCKeyData);
        in.key = key;
        in.keyInfo.dataSize = info.dataSize;
        in.data8 = 5;
        if (IOConnectCallStructMethod(conn, 2, &in, sizeof(in), &out, &outSize) != KERN_SUCCESS || out.result != 0) return -1;
        memcpy(buf, out.bytes, info.dataSize);
        if (outInfo) *outInfo = info;
        return 0;
    }

    static int smc_read_val(io_connect_t conn, const char *k, double *val) {
        SMCKeyInfo info;
        uint8_t rawBytes[32] = {0};
        if (smc_read_bytes(conn, k, rawBytes, 0, &info) != 0) return -1;
        if (info.dataType == fourcc("flt ") && info.dataSize == 4) {
            float f = 0; memcpy(&f, rawBytes, 4);
            if (!isfinite(f)) return -1;
            *val = (double)f; return 0;
        }
        if (info.dataType == fourcc("fpe2") && info.dataSize == 2) {
            uint16_t raw = ((uint16_t)rawBytes[0] << 8) | rawBytes[1];
            *val = (double)raw / 4.0; return 0;
        }
        if (info.dataType == fourcc("sp78") && info.dataSize == 2) {
            int16_t raw = (int16_t)(((uint16_t)rawBytes[0] << 8) | rawBytes[1]);
            *val = (double)raw / 256.0; return 0;
        }
        return -1;
    }

    static int smc_write_bytes(io_connect_t conn, const char *k, const uint8_t *buf, uint32_t len) {
        SMCKeyInfo info;
        uint32_t key = fourcc(k);
        if (smc_read_info(conn, key, &info) != 0 || info.dataSize != len) return -1;
        SMCKeyData in = {0}, out = {0};
        size_t outSize = sizeof(SMCKeyData);
        in.key = key;
        in.keyInfo.dataSize = len;
        in.data8 = 6;
        memcpy(in.bytes, buf, len);
        return (IOConnectCallStructMethod(conn, 2, &in, sizeof(in), &out, &outSize) == KERN_SUCCESS && out.result == 0) ? 0 : -1;
    }

    static int smc_write_rpm(io_connect_t conn, const char *k, double rpm) {
        if (!isfinite(rpm) || rpm < 0.0) return -1;
        SMCKeyInfo info;
        uint32_t key = fourcc(k);
        if (smc_read_info(conn, key, &info) != 0) return -1;
        uint8_t buf[4] = {0};
        if (info.dataType == fourcc("flt ") && info.dataSize == 4) {
            float f = (float)rpm; memcpy(buf, &f, 4);
            return smc_write_bytes(conn, k, buf, 4);
        }
        if (info.dataType == fourcc("fpe2") && info.dataSize == 2) {
            uint16_t raw = (uint16_t)fmin(65535.0, fmax(0.0, round(rpm * 4.0)));
            buf[0] = (uint8_t)(raw >> 8); buf[1] = (uint8_t)(raw & 0xFF);
            return smc_write_bytes(conn, k, buf, 2);
        }
        return -1;
    }

    static int smc_update_force_mask(io_connect_t conn, int fan, int enable) {
        uint8_t fs[2] = {0, 0};
        /* A failed read must not write a zero mask: that would clear every fan's force bit. */
        if (smc_read_bytes(conn, "FS! ", fs, 2, NULL) != 0) return -1;
        uint16_t mask = ((uint16_t)fs[0] << 8) | fs[1];
        if (enable) {
            mask |= (uint16_t)(1u << fan);
        } else {
            mask &= (uint16_t)~(1u << fan);
        }
        fs[0] = (uint8_t)(mask >> 8);
        fs[1] = (uint8_t)(mask & 0xFF);
        return smc_write_bytes(conn, "FS! ", fs, 2);
    }

    /* mode-auto AND clear-force-bit. Success when either write lands. */
    static int release_auto(io_connect_t conn, int fan, const char *mdKey) {
        int released = 0;
        uint8_t zero = 0;
        if (smc_write_bytes(conn, mdKey, &zero, 1) == 0) released = 1;
        if (smc_update_force_mask(conn, fan, 0) == 0) released = 1;
        return released ? 0 : -1;
    }

    /* mode-manual AND set-force-bit. The caller writes the target only when this returns 0. */
    static int engage_manual(io_connect_t conn, int fan, const char *mdKey) {
        int engaged = 0;
        uint8_t one = 1;
        if (smc_write_bytes(conn, mdKey, &one, 1) == 0) engaged = 1;
        if (smc_update_force_mask(conn, fan, 1) == 0) engaged = 1;
        return engaged ? 0 : -1;
    }

    /* FanControlPolicy.helperHeatBackstopC. Covers Intel and Apple Silicon M1-M4 CPU+GPU sensors. Fails closed when zero sensors read. */
    static int heat_at_or_above_backstop(io_connect_t conn) {
        int validReadings = 0;
        static const char *keys[] = {"TC0P", "TC0D", "TG0P"};
        for (int i = 0; i < 3; i++) {
            double val = 0.0;
            if (smc_read_val(conn, keys[i], &val) == 0 && isfinite(val) && val > 0.0 && val <= 135.0) {
                validReadings++;
                if (val >= 95.0 && val <= 135.0) return 1;
            }
        }
        static const char *extraIntelKeys[] = {"TC0E", "TC0F", "TG0D"};
        for (int i = 0; i < (int)(sizeof(extraIntelKeys) / sizeof(extraIntelKeys[0])); i++) {
            double val = 0.0;
            if (smc_read_val(conn, extraIntelKeys[i], &val) == 0 && isfinite(val) && val > 0.0 && val <= 135.0) {
                validReadings++;
                if (val >= 95.0 && val <= 135.0) return 1;
            }
        }
        static const char *appleSiliconKeys[] = {
            "Tp09", "Tp0T", "Tp01", "Te05", "Tp05", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0X", "Tp0b",
            "Tp0g", "Tp0j", "Tp0r", "Tp0z", "Tp1h", "Tp1t", "Tp1p", "Tp1l",
            "Te09", "Te0H", "Te0L", "Te0P", "Te0S",
            "Tg05", "Tg0D", "Tg0L", "Tg0T", "Tg0U", "Tg0X", "Tg0d", "Tg0e", "Tg0f", "Tg0g", "Tg0j", "Tg0k"
        };
        for (int i = 0; i < (int)(sizeof(appleSiliconKeys) / sizeof(appleSiliconKeys[0])); i++) {
            double val = 0.0;
            if (smc_read_val(conn, appleSiliconKeys[i], &val) == 0 && isfinite(val) && val > 0.0 && val <= 135.0) {
                validReadings++;
                if (val >= 95.0 && val <= 135.0) return 1;
            }
        }
        return validReadings == 0 ? 1 : 0;
    }

    static int parse_fan_index(const char *s, int *outFan) {
        if (!s || *s == '\0') return -1;
        errno = 0;
        char *end = NULL;
        long val = strtol(s, &end, 10);
        if (errno != 0 || end == s || *end != '\0' || val < 0 || val > 7) return -1;
        *outFan = (int)val;
        return 0;
    }

    static int parse_rpm(const char *s, double *outRpm) {
        if (!s || *s == '\0') return -1;
        errno = 0;
        char *end = NULL;
        double val = strtod(s, &end);
        if (errno != 0 || end == s || *end != '\0' || !isfinite(val) || val < 0.0) return -1;
        *outRpm = val;
        return 0;
    }

    static int acquire_helper_lock(void) {
        int fd = open("/var/run/app.zeus.smc-helper.lock", O_CREAT | O_NOFOLLOW | O_RDWR, 0600);
        if (fd < 0) return -1;
        if (flock(fd, LOCK_EX) != 0) {
            close(fd);
            return -1;
        }
        return fd;
    }

    /* Set-uid root, so anyone could run it. Only the installing account (or root) may. */
    static int caller_allowed(uid_t caller, uid_t owner) {
        return caller == owner || caller == 0;
    }

    /* Returns 0 once the process is gone. */
    static int wait_for_exit(pid_t pid) {
        int queue = kqueue();
        if (queue < 0) return -1;
        struct kevent change, event;
        EV_SET(&change, pid, EVFILT_PROC, EV_ADD | EV_ONESHOT, NOTE_EXIT, 0, NULL);
        int count = -1;
        do {
            count = kevent(queue, &change, 1, &event, 1, NULL);
        } while (count < 0 && errno == EINTR);
        int gone = (count == 1 && (!(event.flags & EV_ERROR) || event.data == ESRCH))
            || (count < 0 && errno == ESRCH);
        close(queue);
        return gone ? 0 : -1;
    }

    /* If Zeus crashes or is force quit, hand the fans back. One watcher per Zeus process. */
    static void start_watchdog(pid_t app) {
        if (app <= 1) return;
        if (fork() != 0) return;
        setsid();
        int null = open("/dev/null", O_RDWR);
        if (null >= 0) {
            dup2(null, 0); dup2(null, 1); dup2(null, 2);
            if (null > 2) close(null);
        }
        char lockPath[1024];
        snprintf(lockPath, sizeof(lockPath), "%s/app.zeus.smc-watchdog.%d.lock", WATCHDOG_LOCK_DIR, (int)app);
        int fd = open(lockPath, O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_RDWR, 0600);
        if (fd < 0 || flock(fd, LOCK_EX | LOCK_NB) != 0) {
            if (fd >= 0) close(fd);
            _exit(0);
        }
        int exited = wait_for_exit(app);
        unlink(lockPath);
        close(fd);
        if (exited == 0) {
            /* A fixed root-owned path: argv[0] is the caller's to choose. */
            execl(HELPER_PATH, HELPER_PATH, "set-auto-all", (char *)NULL);
        }
        _exit(0);
    }

    int main(int argc, char **argv) {
        pid_t app = getppid();
        if (!caller_allowed(getuid(), (uid_t)ZEUS_OWNER_UID)) return 3;
        if (argc == 2 && strcmp(argv[1], "version") == 0) { puts(helper_marker); return 0; }
        if (argc < 2) return 2;
        int isAutoAll = (strcmp(argv[1], "set-auto-all") == 0 && argc == 2);
        int fan = 0;
        if (!isAutoAll) {
            if (argc < 3 || parse_fan_index(argv[2], &fan) != 0) return 2;
        }

        int lockFd = acquire_helper_lock();

        io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
        if (!svc) {
            if (lockFd >= 0) { flock(lockFd, LOCK_UN); close(lockFd); }
            return 1;
        }
        io_connect_t conn = 0;
        if (IOServiceOpen(svc, mach_task_self(), 0, &conn) != KERN_SUCCESS) {
            IOObjectRelease(svc);
            if (lockFd >= 0) { flock(lockFd, LOCK_UN); close(lockFd); }
            return 1;
        }

        int rc = 0;
        int engaged = 0;
        if (isAutoAll) {
            int anyReleased = 0;
            for (int i = 0; i < 8; i++) {
                char key[5];
                snprintf(key, sizeof(key), "F%dMd", i);
                if (release_auto(conn, i, key) == 0) anyReleased = 1;
            }
            rc = anyReleased ? 0 : -1;
        } else {
            char mdKey[5], tgKey[5], mnKey[5], mxKey[5];
            snprintf(mdKey, sizeof(mdKey), "F%dMd", fan);
            snprintf(tgKey, sizeof(tgKey), "F%dTg", fan);
            snprintf(mnKey, sizeof(mnKey), "F%dMn", fan);
            snprintf(mxKey, sizeof(mxKey), "F%dMx", fan);

            if (strcmp(argv[1], "set-auto") == 0 && argc == 3) {
                rc = release_auto(conn, fan, mdKey);
            } else if (strcmp(argv[1], "set-rpm") == 0 && argc == 4) {
                double req = 0.0;
                if (parse_rpm(argv[3], &req) != 0) {
                    rc = 2;
                } else if (app <= 1) {
                    /* Caller already reparented to PID 1: no watchdog can track exit, so fail safe to auto. */
                    (void)release_auto(conn, fan, mdKey);
                    rc = -1;
                } else if (heat_at_or_above_backstop(conn)) {
                    rc = release_auto(conn, fan, mdKey);
                } else {
                    double mn = 1200.0, mx = 6000.0;
                    if (smc_read_val(conn, mnKey, &mn) != 0 || !isfinite(mn) || mn < 1200.0) mn = 1200.0;
                    if (smc_read_val(conn, mxKey, &mx) != 0 || !isfinite(mx) || mx < mn) mx = fmax(mn, 6000.0);
                    if (req < mn) req = mn;
                    if (req > mx) req = mx;
                    engaged = engage_manual(conn, fan, mdKey) == 0;
                    rc = engaged ? smc_write_rpm(conn, tgKey, req) : -1;
                }
            } else {
                rc = 2;
            }
        }

        IOServiceClose(conn);
        IOObjectRelease(svc);
        if (lockFd >= 0) { flock(lockFd, LOCK_UN); close(lockFd); }
        if (engaged) start_watchdog(app);
        return rc == 0 ? 0 : (rc == 2 ? 2 : 1);
    }
    """#
}
