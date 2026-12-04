import AppKit
import Foundation
import SwiftUI
import Testing
import ZeusCore
@testable import Zeus

/// Own-process AppKit/SwiftUI proof suite for panel hit-testing, first-mouse close buttons,
/// Notch menu/edit keep-open lifecycle, CommandBar, QuickUtilities, Pointing first-hold,
/// and TalkVisualPresenter pen lifecycle. Zero TCC prompts, zero real capture or network.
@MainActor
@Suite("Interactive UI close buttons and panels", .serialized)
struct InteractiveUICloseButtonProofTests {
    private func makeTopBar() -> TopBarModel {
        let suite = NSTemporaryDirectory() + "zeus.ui-proof.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return TopBarModel(defaults: defaults)
    }

    @Test func borderlessKeyPanelHasNoTitlebarOverlayAndHandlesEscape() {
        _ = NSApplication.shared
        let activating = BorderlessKeyPanel(
            contentRect: NSRect(x: 120, y: 120, width: 320, height: 220),
            nonActivating: false,
            level: .floating
        )
        defer { activating.orderOut(nil) }
        #expect(activating.styleMask.contains(.borderless))
        #expect(!activating.styleMask.contains(.titled))
        #expect(!activating.styleMask.contains(.nonactivatingPanel))
        #expect(!activating.hidesOnDeactivate)
        #expect(activating.canBecomeKey)
        #expect(!activating.canBecomeMain)
        #expect(!activating.isReleasedWhenClosed)

        var escaped = false
        activating.onCancel = { escaped = true }
        activating.cancelOperation(nil)
        #expect(escaped)

        let floating = BorderlessKeyPanel(
            contentRect: NSRect(x: 160, y: 160, width: 240, height: 180),
            nonActivating: true,
            level: .floating
        )
        defer { floating.orderOut(nil) }
        #expect(floating.styleMask.contains(.borderless))
        #expect(floating.styleMask.contains(.nonactivatingPanel))
        #expect(!floating.styleMask.contains(.titled))
        #expect(!floating.hidesOnDeactivate)
        #expect(floating.canBecomeKey)
    }

    @Test func firstMouseHostingViewAcceptsFirstClickAndHitTestsCloseButton() {
        _ = NSApplication.shared
        let panel = BorderlessKeyPanel(
            contentRect: NSRect(x: 200, y: 200, width: 200, height: 120),
            nonActivating: true,
            level: .floating
        )
        defer { panel.orderOut(nil) }
        let hosting = FirstMouseHostingView(
            rootView: ZStack(alignment: .topTrailing) {
                Color.clear
                Button("Close") {}
                    .frame(width: 28, height: 28)
            }
            .frame(width: 200, height: 120)
        )
        panel.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        #expect(hosting.acceptsFirstMouse(for: nil))
        #expect(hosting.hitTest(NSPoint(x: 186, y: 106)) != nil)
    }

    @Test func menuBarPanelUsesFirstMouseClampsAndClosesOnEscape() {
        _ = NSApplication.shared
        let panel = MenuBarPanel(rootView: Text("Zeus").frame(height: 100))
        defer { panel.close() }
        #expect(panel.styleMask.contains(.borderless))
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(!panel.styleMask.contains(.titled))
        #expect(!panel.hidesOnDeactivate)
        #expect(panel.canBecomeKey)
        #expect(panel.contentView?.acceptsFirstMouse(for: nil) == true)

        panel.show(below: NSRect(x: 500, y: 780, width: 28, height: 22))
        #expect(panel.isVisible)
        panel.cancelOperation(nil)
        #expect(!panel.isVisible)
    }

    @Test func flingDragViewExcludesTopTrailingCloseCornerAndAcceptsFirstMouse() {
        _ = NSApplication.shared
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 180, height: 220))
        let dragView = FlingStackDragSource.DragView(frame: container.bounds)
        dragView.excludeTopTrailing = CGSize(width: 36, height: 36)
        container.addSubview(dragView)

        #expect(dragView.acceptsFirstMouse(for: nil))
        // Top-right corner is reserved for the SwiftUI X close button (non-flipped AppKit Y).
        #expect(dragView.hitTest(NSPoint(x: 168, y: 208)) == nil)
        #expect(dragView.hitTest(NSPoint(x: 148, y: 190)) == nil)
        // Center and top-left remain draggable/clickable on the paper card.
        #expect(dragView.hitTest(NSPoint(x: 90, y: 110)) === dragView)
        #expect(dragView.hitTest(NSPoint(x: 16, y: 208)) === dragView)
        #expect(dragView.hitTest(NSPoint(x: 168, y: 20)) === dragView)
    }

    @Test func commandBarOpensFiltersStepsAndClosesCleanly() {
        _ = NSApplication.shared
        let topBar = makeTopBar()
        let bar = CommandBarController.shared
        defer { bar.close() }

        bar.open(topBar: topBar)
        #expect(bar.isVisible)
        #expect(!bar.results.isEmpty)
        #expect(bar.selectedIndex == 0)

        bar.query = "scratch"
        #expect(bar.results.contains { $0.id.contains("scratch") || $0.title.localizedCaseInsensitiveContains("scratch") })

        bar.query = ""
        let count = bar.results.count
        #expect(count > 1)
        bar.moveSelection(delta: 1)
        #expect(bar.selectedIndex == 1)
        bar.moveSelection(delta: -1)
        #expect(bar.selectedIndex == 0)

        bar.close()
        #expect(!bar.isVisible)
    }

    @Test func quickUtilitiesScratchpadAndRadialMenuOpenAndDismissCleanly() {
        _ = NSApplication.shared
        let topBar = makeTopBar()
        let quick = QuickUtilitiesController.shared
        defer {
            quick.closeScratchpad()
            quick.closeRadialMenu()
        }

        quick.toggleScratchpad(topBar: topBar)
        #expect(quick.scratchpadVisible)
        quick.toggleScratchpad(topBar: topBar)
        #expect(!quick.scratchpadVisible)

        #expect(QuickUtilitiesController.radialActions.count == 6)
        quick.openRadialMenu(topBar: topBar)
        #expect(quick.radialVisible)
        quick.closeRadialMenu()
        #expect(!quick.radialVisible)

        let apps = [
            QuitAllPolicy.AppInfo(bundleID: "com.apple.finder", name: "Finder", isRegular: true),
            QuitAllPolicy.AppInfo(bundleID: "com.zeus.native", name: "Zeus", isRegular: true),
            QuitAllPolicy.AppInfo(bundleID: "com.apple.Notes", name: "Notes", isRegular: true),
            QuitAllPolicy.AppInfo(bundleID: "com.apple.TextEdit", name: "TextEdit", isRegular: true),
        ]
        let targets = QuitAllPolicy.targets(running: apps, ownBundleID: "com.zeus.native", userExcluded: ["com.apple.Notes"])
        #expect(targets.map(\.bundleID) == ["com.apple.TextEdit"])
    }

    @Test func notchControllerEndsEditingOnCloseAndDismissesCompletionPeek() {
        _ = NSApplication.shared
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let topBar = makeTopBar()
        let controller = NotchController()
        #if DEBUG
        controller.frameOverride = screen
        #endif
        controller.topBar = topBar
        controller.pointer = { CGPoint(x: 756, y: 950) }
        defer { controller.show(.closed) }

        controller.show(.panel)
        #expect(controller.model.presentation == .panel)
        topBar.tabEditing = true
        topBar.homeCustomizing = true

        controller.show(.closed)
        #expect(controller.model.presentation == .closed)
        #expect(!topBar.tabEditing)
        #expect(!topBar.homeCustomizing)

        controller.model.completion = AgentCompletion(
            sessionID: "s1",
            agent: "Claude",
            project: "zeus",
            summary: "Finished task.",
            startedAt: nil
        )
        controller.show(.peek)
        #expect(controller.model.presentation == .peek)
        controller.model.completion = nil
        controller.show(.closed)
        #expect(controller.model.presentation == .closed)
        #expect(controller.model.completion == nil)
    }

    @Test func pointingFirstHoldEnsuresDesktopHistoryAndTalkVisualPenStopsOnlyWhenCleared() {
        _ = NSApplication.shared
        @MainActor final class StubProvider: ExplanationModelProviding {
            func respond(_ request: ExplanationModelRequest,
                         receive: @escaping @MainActor (ExplanationEvent) async throws -> Void) async throws {
                throw ExplanationProviderError.notConfigured
            }
        }
        @MainActor final class StubSpeech: SpeechOutputProvider {
            func render(_ request: ExplanationSpeechRequest) async throws -> ExplanationPreparedAudio {
                throw ExplanationAudioError.unavailable
            }
        }
        let context = ExplanationScreenContext(services: ExplanationScreenServices(
            hasPermission: { false },
            identity: { _ in throw ExplanationScreenContextFailure.unavailable },
            capture: { _ in throw ExplanationScreenContextFailure.unavailable },
            monotonicNow: { 10 },
            observeChanges: { _ in nil },
            observeTime: { _ in ExplanationScreenObservation {} }
        ))
        let explanation = ExplanationController(
            provider: StubProvider(),
            speechProvider: StubSpeech(),
            microphone: ExplanationMicrophone(acquire: {}, release: {}),
            screenContext: context,
            acquireAudio: {},
            releaseAudio: {}
        )
        #expect(!explanation.canInteract)

        var services = PointingController.Services()
        services.now = { 10 }
        services.mouseLocation = { CGPoint(x: 100, y: 100) }
        services.displays = { [PointingDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 1440, height: 900), scale: 2)] }
        services.hasScreenPermission = { false }
        services.frontmostBundleID = { nil }
        services.probe = { _ in nil }
        services.focusedInput = { nil }
        services.enabled = { true }
        services.sendScreenshot = { false }
        services.drawWhileHeld = { true }
        services.log = { _ in }

        let inputs = PointingController.Inputs(begin: { UUID() }, finish: { _ in }, cancel: { _ in })
        let marker = PointingController.Marker(listen: {}, think: {}, idle: {}, flight: { _, _ in true })
        let controller = PointingController(
            explanation: explanation,
            services: services,
            inputs: inputs,
            marker: marker,
            prepare: { [.zeusSetup] }
        )

        controller.handle(.began)
        #expect(explanation.canInteract, "first desktop hold ensures a desktop history exists")
        controller.handle(.cancelled)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        #expect(controller.state == .idle)
        #expect(MarkOverlay.shared.ownedWindows.isEmpty)

        let frame = CGRect(x: 0, y: 0, width: 1280, height: 720)
        let presenter = TalkVisualPresenter(
            screens: { [TalkVisualPresenter.Screen(id: 1, frame: frame, scale: 1)] },
            reduceMotion: { true }
        )
        defer { presenter.clear() }
        let shot = ScreenShot(jpegData: Data(), label: "screen 1", pixelWidth: 1280, pixelHeight: 720, displayFrame: frame)
        let draw = TalkDraw(screen: 1, marks: [.init(shape: .ring(center: .init(x: 100, y: 100), radius: 24), at: 0)])
        let first = UUID()
        #expect(presenter.begin(draw, shot: shot, token: first))
        #expect(!presenter.penShouldStop(first))
        #expect(presenter.showFrame(draw, token: first))
        #expect(!presenter.penShouldStop(first))
        presenter.clear()
        #expect(presenter.penShouldStop(first))
        let second = UUID()
        #expect(presenter.begin(draw, shot: shot, token: second))
        #expect(!presenter.penShouldStop(second))
        #expect(!presenter.penShouldStop(first))
    }

    @Test func topBarHeaderExposesSettingsAndCloseControlsAndDismissesPinnedNotch() {
        _ = NSApplication.shared
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let topBar = makeTopBar()
        topBar.earbudsStatus = TopBarEarbudsStatus(name: "AirPods Pro")
        let controller = NotchController()
        #if DEBUG
        controller.frameOverride = screen
        #endif
        controller.topBar = topBar
        controller.pointer = { CGPoint(x: 756, y: 950) }
        controller.isPolyglotPinned = { true }
        let priorBridge = NotchControllerBridge.controller
        NotchControllerBridge.controller = controller
        defer {
            controller.show(.closed)
            NotchControllerBridge.controller = priorBridge
        }

        // Open on pinned Polyglot: automatic outside-click stays open, explicit header X closes.
        topBar.selectedTab = .polyglot
        controller.show(.panel)
        #expect(controller.model.presentation == .panel)
        controller.dismissAutomatically()
        #expect(controller.model.presentation == .panel, "pinned Polyglot stays open on automatic dismissal")
        NotchControllerBridge.dismissExplicitly()
        #expect(controller.model.presentation == .closed, "header X closes even when Polyglot is pinned")

        // Measure unconstrained intrinsic width with the widest tab ("Clipboard"), daily quick tabs, earbuds pill, and Settings/Close/More.
        topBar.selectedTab = .clipboard
        let headerWidth = GlanceTopBar.bodyWidth - GlanceTopBar.tabRowInset - GlanceTopBar.rowTrailing
        let headerView = TopBarHeader(
            topBar: topBar,
            agentCount: 2,
            needsYou: false,
            notchWidth: GlanceTopBar.closedSize.width,
            height: GlanceTopBar.tabRowHeight
        )
        let unconstrained = FirstMouseHostingView(rootView: headerView)
        unconstrained.layoutSubtreeIfNeeded()
        #expect(unconstrained.acceptsFirstMouse(for: nil))
        #expect(unconstrained.fittingSize.width <= headerWidth, "unconstrained TopBarHeader must fit within open notch body width")

        let panel = BorderlessKeyPanel(
            contentRect: NSRect(x: 100, y: 100, width: headerWidth, height: GlanceTopBar.tabRowHeight),
            nonActivating: true,
            level: .floating
        )
        defer { panel.orderOut(nil) }
        let hosting = FirstMouseHostingView(rootView: headerView.frame(width: headerWidth, height: GlanceTopBar.tabRowHeight))
        panel.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        #expect(hosting.hitTest(NSPoint(x: headerWidth - 14, y: GlanceTopBar.tabRowHeight / 2)) != nil)
        #expect(hosting.hitTest(NSPoint(x: headerWidth - 46, y: GlanceTopBar.tabRowHeight / 2)) != nil)
        #expect(hosting.hitTest(NSPoint(x: headerWidth - 78, y: GlanceTopBar.tabRowHeight / 2)) != nil)

        // Settings window origin sits strictly below the closed notch band + offset so traffic lights are never overlapped.
        let visible = CGRect(x: 0, y: 0, width: 1512, height: 944)
        for offset: CGFloat in [0, 8, 24] {
            let origin = GlanceSettingsWindowController.frameOriginBelowNotch(size: GS.size, visible: visible, topOffset: offset)
            let clearance = max(18, offset + NotchClosedBodyLayout.belowNotch + 12)
            #expect(origin.y + GS.size.height <= visible.maxY - clearance + 1)
            #expect(origin.y >= visible.minY)
        }
    }
}
