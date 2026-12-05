import AppKit
import ApplicationServices
import ZeusCore

/// `Zeus --composer-outline`
///
/// Opens the chat window and draws Fixture B: a red outline around the Message Zeus
/// field and a pill that does not cover it. The overlay is click-through, so typing
/// still reaches the field and nothing is sent.
///
/// Live bounds come from the field's own view and, when the accessibility tree returns
/// the same control, from that frame. A labeled mock is used only when both are missing.
@MainActor
final class ComposerOutlineHarness {
    static let shared = ComposerOutlineHarness()
    private let overlay = GuidanceOverlayController()
    private var chat: ChatWindowController?
    private var window: NSWindow?
    private var tokens: [NSObjectProtocol] = []
    private var captureRevision: UInt64 = 1
    private var lastRect: CGRect?
    private var lastReceipt = ""
    private var sawLiveBounds = false
    private var mockTask: Task<Void, Never>?

    func launch() {
        let controller = ChatWindowController()
        chat = controller
        controller.showComposerOutlineFixture()
    }

    func attach(to window: NSWindow) {
        self.window = window
        observe(window)
        ComposerFieldAnchor.shared.onChange = { [weak self] in
            self?.reground(allowMock: false)
        }
        reground(allowMock: false)
        mockTask?.cancel()
        mockTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled, !sawLiveBounds else { return }
            reground(allowMock: true)
        }
    }

    func dismiss() {
        mockTask?.cancel()
        overlay.clearAll()
        lastReceipt = ""
    }

    private func reground(allowMock: Bool) {
        ComposerFieldAnchor.shared.republish?()
        guard let window, window.isVisible else {
            overlay.clearAll()
            return
        }
        let layout = Self.currentLayout()
        let probe = ComposerFieldAnchor.shared.desktopRect
        let accessibility = ComposerAXGrounding.frame(in: window)
        if probe != nil || accessibility != nil { sawLiveBounds = true }
        let anchor = probe ?? accessibility
        guard allowMock || anchor != nil else { return }
        let display = anchor.flatMap { display(containing: $0, layout: layout) } ?? layout.displays.first
        guard let display else { return }
        if let anchor, let lastRect, Self.movement(lastRect, anchor) >= 0.5 {
            captureRevision += 1
        }
        if let anchor { lastRect = anchor }
        let input = ComposerGroundingInput(
            appProvidedRect: probe, accessibilityRect: accessibility,
            accessibilityTrusted: AXIsProcessTrusted(),
            cornerRadiusPt: ComposerFieldAnchor.shared.cornerRadiusPt,
            cursorDesktop: NSEvent.mouseLocation, displayID: display.id, windowID: window.windowNumber,
            layoutRevision: layout.revision, captureRevision: captureRevision,
            timestamp: ProcessInfo.processInfo.systemUptime, placeholder: "Message")
        let mock = ComposerOutlineFixture.mockDesktopRect(on: display)
        guard let grounding = ComposerGrounding.resolve(input, mockRect: allowMock ? mock : nil),
              let plan = ComposerOutlineFixture.plan(grounding: grounding, layout: layout, reduceMotion: Motion.reduced,
                                                    timestamp: input.timestamp) else {
            overlay.clear(scope: .turn)
            return
        }
        if plan.receipt != lastReceipt {
            lastReceipt = plan.receipt
            print(plan.receipt)
            if !grounding.note.isEmpty { print(grounding.note) }
        }
        let announcement = grounding.labeledMock
            ? "Mock outline. The Message Zeus field could not be measured."
            : ComposerOutlineFixture.frameAccessibility
        overlay.replaceTurn(with: plan.store, policy: plan.policy, screens: layout.displays,
                            reduceMotion: Motion.reduced, announcement: announcement)
    }

    private func observe(_ window: NSWindow) {
        let center = NotificationCenter.default
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didChangeScreenNotification] {
            tokens.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reground(allowMock: false) }
            })
        }
        tokens.append(center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss() }
        })
        tokens.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reground(allowMock: false) }
        })
    }

    private func display(containing rect: CGRect, layout: GuidanceDisplayLayout) -> GuidanceDisplay? {
        layout.displays.filter { area($0.frame.intersection(rect)) > 0 }
            .max { area($0.frame.intersection(rect)) < area($1.frame.intersection(rect)) }
    }

    private func area(_ rect: CGRect) -> CGFloat {
        guard !rect.isNull, !rect.isEmpty else { return 0 }
        return rect.width * rect.height
    }

    private static func movement(_ previous: CGRect, _ next: CGRect) -> CGFloat {
        max(abs(previous.minX - next.minX), abs(previous.minY - next.minY),
            abs(previous.maxX - next.maxX), abs(previous.maxY - next.maxY))
    }

    static func currentLayout() -> GuidanceDisplayLayout {
        let screens = NSScreen.screens
        let displays = screens.map { screen in
            let mirrored = screens.filter { $0.frame.equalTo(screen.frame) }.count > 1
            return GuidanceDisplay(id: screenNumber(screen), frame: screen.frame,
                                   backingScale: Double(screen.backingScaleFactor),
                                   refreshHz: Double(screen.maximumFramesPerSecond), mirrored: mirrored)
        }
        return GuidanceDisplayLayout(displays: displays)
    }

    private static func screenNumber(_ screen: NSScreen) -> Int {
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return number.intValue
        }
        return Int(screen.frame.minX) ^ Int(screen.frame.minY)
    }
}
