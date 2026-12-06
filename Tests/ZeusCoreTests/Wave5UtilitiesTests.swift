import Foundation
import Testing
@testable import ZeusCore

@Suite("Wave 5 core utilities")
struct Wave5UtilitiesTests {
    @Test func systemTelemetryAlertsRespectThresholdsCooldownAndOfflineTransition() {
        var evaluator = SystemTelemetryAlerts.Evaluator(thresholds: .init(
            cpuPercent: 90, gpuPercent: 90, fanRPM: 5000, temperatureCelsius: 95, cooldownSeconds: 60
        ))
        let t0 = Date(timeIntervalSince1970: 1_000)
        let hot = SystemTelemetryAlerts.Sample(cpuPercent: 95, gpuPercent: 94, fanRPM: 5400, temperatureCelsius: 97, networkOnline: false)

        // Disabled yields nothing.
        #expect(evaluator.evaluate(hot, enabled: false, at: t0).isEmpty)

        // Enabled fires CPU, GPU, fan, thermal (network was already offline from previous call).
        let t1 = t0.addingTimeInterval(10)
        let backOnline = SystemTelemetryAlerts.Sample(cpuPercent: 20, gpuPercent: 10, networkOnline: true)
        #expect(evaluator.evaluate(backOnline, enabled: true, at: t1).isEmpty)

        let t2 = t1.addingTimeInterval(5)
        let fired = evaluator.evaluate(hot, enabled: true, at: t2)
        #expect(Set(fired.map(\.kind)) == [.highCPU, .highGPU, .highFan, .highThermal, .networkOffline])

        // Cooldown suppresses immediate repeat.
        #expect(evaluator.evaluate(hot, enabled: true, at: t2.addingTimeInterval(30)).isEmpty)

        // After cooldown elapses, high load alerts can fire again.
        let again = evaluator.evaluate(hot, enabled: true, at: t2.addingTimeInterval(65))
        #expect(again.contains(where: { $0.kind == .highGPU }))
        #expect(SystemTelemetryAlerts.formatRate(2_097_152) == "2.0 MB/s")

        // Sustained load requires consecutive high samples and ignores a transient 1-sample spike.
        var sustained = SystemTelemetryAlerts.Evaluator(thresholds: .init(cpuPercent: 90, cooldownSeconds: 60, sustainedSamples: 3))
        let spike = SystemTelemetryAlerts.Sample(cpuPercent: 96, networkOnline: true)
        let cool = SystemTelemetryAlerts.Sample(cpuPercent: 30, networkOnline: true)
        #expect(sustained.evaluate(spike, enabled: true, at: t0).isEmpty)
        #expect(sustained.evaluate(cool, enabled: true, at: t0.addingTimeInterval(2)).isEmpty)
        #expect(sustained.evaluate(spike, enabled: true, at: t0.addingTimeInterval(4)).isEmpty)
        #expect(sustained.evaluate(spike, enabled: true, at: t0.addingTimeInterval(6)).isEmpty)
        let firedSustained = sustained.evaluate(spike, enabled: true, at: t0.addingTimeInterval(8))
        #expect(firedSustained.map(\.kind) == [.highCPU])
    }

    @Test func commandBarEngineRanksUnifiedResultsAndFiltersPortsWithLeadingColon() {
        let items: [CommandBarEngine.Item] = [
            .init(id: "app:safari", category: .application, title: "Safari", subtitle: "/Applications"),
            .init(id: "act:ocr", category: .action, title: "Capture text (OCR)", keywords: "screenshot"),
            .init(id: "port:3000", category: .port, title: ":3000 node", subtitle: "PID 42"),
            .init(id: "port:8080", category: .port, title: ":8080 python3", subtitle: "PID 99"),
            .init(id: "clip:1", category: .clipboard, title: "Hello Safari world"),
        ]
        let safariHits = CommandBarEngine.search("safari", in: items)
        #expect(safariHits.first?.id == "app:safari")
        #expect(safariHits.count == 2)

        let portHits = CommandBarEngine.search(":3000", in: items)
        #expect(portHits.map(\.id) == ["port:3000"])
        #expect(CommandBarEngine.stepSelection(current: 0, delta: -1, count: 3) == 2)
    }

    @Test func quitAllRadialGeometryAndCleaningLockBehaveSafely() {
        let apps: [QuitAllPolicy.AppInfo] = [
            .init(bundleID: "com.apple.finder", name: "Finder"),
            .init(bundleID: "com.zeus.app", name: "Zeus"),
            .init(bundleID: "com.example.keep", name: "Keep"),
            .init(bundleID: "com.example.close", name: "Close"),
            .init(bundleID: "com.example.bg", name: "BG", isRegular: false),
        ]
        let targets = QuitAllPolicy.targets(running: apps, ownBundleID: "com.zeus.app", userExcluded: ["com.example.keep"])
        #expect(targets.map(\.bundleID) == ["com.example.close"])

        #expect(RadialMenuGeometry.sectorIndex(dx: 0, dy: 5, count: 6) == nil)
        #expect(RadialMenuGeometry.sectorIndex(dx: 0, dy: 60, count: 6) == 0)
        #expect(RadialMenuGeometry.sectorIndex(dx: 60, dy: 0, count: 6) == 1 || RadialMenuGeometry.sectorIndex(dx: 60, dy: 0, count: 6) == 2)

        var lock = CleaningLockMachine(maxDuration: 30)
        let start = Date(timeIntervalSince1970: 5_000)
        lock.lock(at: start)
        #expect(lock.isLocked)
        lock.escapeDown(at: start.addingTimeInterval(2))
        let tickBeforeHold = lock.tick(at: start.addingTimeInterval(3.5))
        #expect(!tickBeforeHold)
        let tickAtHold = lock.tick(at: start.addingTimeInterval(4.0))
        #expect(tickAtHold)
        #expect(!lock.isLocked)

        lock.lock(at: start)
        let tickAtTimeout = lock.tick(at: start.addingTimeInterval(31))
        #expect(tickAtTimeout)
        #expect(!lock.isLocked)
    }

    @Test func dockUtilityPolicyMapsInteractionsAndClampsPreviewOrigin() {
        #expect(DockUtilityPolicy.actionForDockInteraction(enabled: false, isMiddleClick: true, scrollDeltaY: 0, isAppRunning: true, isFrontmost: false) == .none)
        #expect(DockUtilityPolicy.actionForDockInteraction(enabled: true, isMiddleClick: true, scrollDeltaY: 0, isAppRunning: true, isFrontmost: false) == .quitApp)
        #expect(DockUtilityPolicy.actionForDockInteraction(enabled: true, isMiddleClick: false, scrollDeltaY: -2, isAppRunning: true, isFrontmost: false) == .minimizeAll)

        let screen = DisplayDesk.Frame(x: 0, y: 0, width: 1440, height: 900)
        let clamped = DockUtilityPolicy.previewOrigin(anchorX: 1430, anchorY: 20, panelWidth: 300, panelHeight: 90, screenFrame: screen, edge: .bottom)
        #expect(clamped.x == 1132)
        #expect(clamped.y == 34)
        #expect(clamped.x <= 1440 - 300 - 8)
        #expect(clamped.y >= 8)
    }

    @Test func aNonFiniteOrOversizedPreviewStaysInsideTheMonitor() throws {
        let screen = DisplayDesk.Frame(x: 0, y: 0, width: 1440, height: 900)
        let fitted = DockUtilityPolicy.previewFrame(
            anchorX: 10, anchorY: 10, panelWidth: 4_000, panelHeight: 2_000,
            screenFrame: screen, edge: .bottom)
        let frame = try #require(fitted)
        #expect(frame.x == 8)
        #expect(frame.width == 1440 - 16)
        #expect(frame.x + frame.width <= 1440)
        #expect(frame.y >= 8)
        #expect(frame.y + frame.height <= 900)

        let leftScreen = DisplayDesk.Frame(x: -1920, y: 0, width: 1920, height: 1080)
        let left = try #require(DockUtilityPolicy.previewFrame(
            anchorX: -1800, anchorY: 400, panelWidth: 300, panelHeight: 90,
            screenFrame: leftScreen, edge: .left))
        #expect(left.x >= -1920 && left.y >= 0)
        #expect(left.x + left.width <= 0)
        #expect(left.y + left.height <= 1080)

        #expect(DockUtilityPolicy.previewFrame(
            anchorX: .nan, anchorY: 0, panelWidth: 300, panelHeight: 90,
            screenFrame: screen, edge: .bottom) == nil)
        #expect(DockUtilityPolicy.previewFrame(
            anchorX: 0, anchorY: 0, panelWidth: 0, panelHeight: 90,
            screenFrame: screen, edge: .right) == nil)
        #expect(DockUtilityPolicy.previewFrame(
            anchorX: 0, anchorY: 0, panelWidth: 100, panelHeight: 40,
            screenFrame: DisplayDesk.Frame(x: .infinity, y: 0, width: 100, height: 100),
            edge: .bottom) == nil)
        let fallen = DockUtilityPolicy.previewOrigin(
            anchorX: .nan, anchorY: .nan, panelWidth: .nan, panelHeight: .nan,
            screenFrame: DisplayDesk.Frame(x: .nan, y: .nan, width: .nan, height: .nan),
            edge: .bottom)
        #expect(fallen.x == 0 && fallen.y == 0)
        #expect(fallen.x.isFinite && fallen.y.isFinite)
    }

    @Test func mouseUtilityTransformLeavesTrackpadNativeAndTransformsMouse() {
        let cfg = MouseUtilityTransform.Config(reverseWheel: true, smoothScroll: true, linearAcceleration: true, sideButtons: true, debounceMilliseconds: 45)
        // Trackpad continuous scroll is completely untouched.
        #expect(MouseUtilityTransform.scrollDelta(rawDeltaY: 10, isContinuous: true, config: cfg) == 10)
        // External notched mouse is reversed cleanly without distorting magnitude.
        #expect(MouseUtilityTransform.scrollDelta(rawDeltaY: 10, isContinuous: false, config: cfg) == -10)
        // Real temporal smooth-scroll interpolator spreads impulse smoothly across multiple frames and resets on reversal.
        var animator = MouseUtilityTransform.SmoothScrollAnimator()
        #expect(animator.addImpulse(pixels: -36, reduceMotion: false) == nil)
        #expect(animator.isActive)
        var emitted: [Double] = []
        for _ in 0..<40 where animator.isActive {
            emitted.append(animator.step(dt: 1.0 / 120.0))
        }
        #expect(emitted.count > 5)
        #expect(abs(emitted.reduce(0, +) - (-36)) < 0.01)
        // Reversal cancels prior momentum immediately; Reduce Motion delivers immediately without animation.
        _ = animator.addImpulse(pixels: -36, reduceMotion: false)
        _ = animator.addImpulse(pixels: 18, reduceMotion: false)
        #expect(animator.remainingPixels == 18)
        #expect(animator.addImpulse(pixels: -24, reduceMotion: true) == -24)
        #expect(!animator.isActive)

        #expect(MouseUtilityTransform.sideButtonAction(buttonNumber: 3, enabled: true) == .back)
        #expect(MouseUtilityTransform.sideButtonAction(buttonNumber: 4, enabled: true) == .forward)
        #expect(MouseUtilityTransform.sideButtonAction(buttonNumber: 3, enabled: false) == .passThrough)
        #expect(MouseUtilityTransform.shouldDebounceClick(previousTimestamp: 10.0, nowTimestamp: 10.02, debounceMilliseconds: 45))
        #expect(!MouseUtilityTransform.shouldDebounceClick(previousTimestamp: 10.0, nowTimestamp: 10.08, debounceMilliseconds: 45))
    }

    @Test func finderCutPasteProtectsTextFieldsAndDMGPlanKeepsRollbackCopy() {
        var state = FinderCutPastePolicy.State()
        // Inside rename text field -> pass through!
        #expect(state.handleKeyDown(enabled: true, frontmostBundleID: "com.apple.finder", focusedAXRole: "AXTextField", keyCharacter: "x", command: true, option: false, shift: false, control: false) == .passThrough)
        #expect(!state.cutPending)

        // Over file list -> Cmd+X rewrites to Cmd+C, then Cmd+V rewrites to Cmd+Option+V.
        #expect(state.handleKeyDown(enabled: true, frontmostBundleID: "com.apple.finder", focusedAXRole: "AXOutline", keyCharacter: "x", command: true, option: false, shift: false, control: false) == .rewriteCutToCopy)
        #expect(state.cutPending)
        #expect(state.handleKeyDown(enabled: true, frontmostBundleID: "com.apple.finder", focusedAXRole: "AXOutline", keyCharacter: "v", command: true, option: false, shift: false, control: false) == .rewritePasteToMove)
        #expect(!state.cutPending)

        let plan = DMGInstallPolicy.makePlan(mountedAppPath: "/Volumes/App/Demo.app", applicationsDirectory: "/Applications", destinationExists: true, timestampTag: "12345")
        #expect(plan?.destinationAppPath == "/Applications/Demo.app")
        #expect(plan?.rollbackPath == "/Applications/Demo.zeus-rollback-12345.app")
    }

    @Test func maintenanceModelsParsePortsBrewLeftoversAndSparkleAppcast() {
        let lsof = "p1234\ncnode\nn*:3000\np1\nclaunchd\nn127.0.0.1:80\n"
        let ports = MaintenanceModels.parseLsofPorts(lsof)
        #expect(ports.count == 2)
        #expect(ports[0].port == 80 && !ports[0].canSafelyStop)
        #expect(ports[1].port == 3000 && ports[1].canSafelyStop)
        #expect(!ports[1].canSafelyStop(ownPID: 1234))

        let brewJSON = #"{"formulae":[{"name":"jq","installed_versions":["1.7"],"current_version":"1.7.1"}],"casks":[{"name":"iterm2","installed_versions":["3.4"],"current_version":"3.5"}]}"#
        let outdated = MaintenanceModels.parseBrewOutdated(Data(brewJSON.utf8))
        #expect(outdated.count == 2)
        #expect(outdated.contains(where: { $0.name == "jq" && $0.kind == .formula }))
        #expect(outdated.contains(where: { $0.name == "iterm2" && $0.kind == .cask }))

        #expect(MaintenanceModels.confinedLeftoverPaths(homeDirectory: "/Users/test", bundleID: "../etc", appName: "Bad").isEmpty)
        let paths = MaintenanceModels.confinedLeftoverPaths(homeDirectory: "/Users/test", bundleID: "com.example.demo", appName: "Demo")
        #expect(paths.allSatisfy { $0.hasPrefix("/Users/test/Library/") })

        let xml = #"<rss><channel><item><enclosure url="https://example.com/app-2.10.dmg" sparkle:shortVersionString="2.10.0"/></item><item><sparkle:shortVersionString>2.12.1</sparkle:shortVersionString><enclosure url="https://example.com/app-2.12.1.dmg"/></item><item><enclosure url="http://insecure.example.com/app-9.dmg" sparkle:shortVersionString="9.0.0"/></item></channel></rss>"#
        let parsed = MaintenanceModels.parseSparkleAppcast(xml: xml)
        #expect(parsed?.version == "2.12.1")
        #expect(parsed?.url == "https://example.com/app-2.12.1.dmg")
        #expect(MaintenanceModels.isNewerVersion("2.10.0", than: "2.9.9"))
    }
}
