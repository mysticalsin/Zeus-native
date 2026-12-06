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
    private var lastScroll: CGPoint = .zero
    private var lastReceipt = ""
    private var sawLiveBounds = false
    private var mockTask: Task<Void, Never>?
    private var cue: ComposerOutlineCue = .staticFallback

    func launch() {
        cue = Self.cue(from: CommandLine.arguments)
        let controller = ChatWindowController()
        chat = controller
        controller.showComposerOutlineFixture()
    }

    /// Ends the outline because the session was canceled. The composer is left as it is.
    func cancelSession() {
        mockTask?.cancel()
        overlay.clearAll()
        lastReceipt = ""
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

    func dismiss(ifWindow target: NSWindow? = nil) {
        if let target, window !== target { return }
        mockTask?.cancel()
        clearObservers()
        ComposerFieldAnchor.shared.onChange = nil
        window = nil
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
        let display = anchor.flatMap { self.display(containing: $0, layout: layout) } ?? layout.displays.first
        guard let display else { return }
        if let anchor, let lastRect, Self.movement(lastRect, anchor) >= 0.5 {
            captureRevision += 1
        }
        if let anchor { lastRect = anchor }
        let scroll = ComposerFieldAnchor.shared.scrollOffset
        if Self.movement(CGRect(origin: lastScroll, size: .zero), CGRect(origin: scroll, size: .zero)) >= 0.5 {
            captureRevision += 1
        }
        lastScroll = scroll
        let occlusion = window.occlusionState
        // An empty occlusion state has not been measured yet. Do not treat that as covered.
        let covered = !occlusion.isEmpty && !occlusion.contains(.visible)
        let input = ComposerGroundingInput(
            appProvidedRect: probe, accessibilityRect: accessibility,
            accessibilityTrusted: AXIsProcessTrusted(),
            cornerRadiusPt: ComposerFieldAnchor.shared.cornerRadiusPt,
            cursorDesktop: NSEvent.mouseLocation, displayID: display.id, windowID: window.windowNumber,
            layoutRevision: layout.revision, captureRevision: captureRevision,
            timestamp: ProcessInfo.processInfo.systemUptime, placeholder: "Message",
            scrollOffset: scroll, covered: covered)
        let mock = ComposerOutlineFixture.mockDesktopRect(on: display)
        guard let grounding = ComposerGrounding.resolve(input, mockRect: allowMock ? mock : nil),
              let plan = ComposerOutlineFixture.plan(grounding: grounding, layout: layout, reduceMotion: Motion.reduced,
                                                    timestamp: input.timestamp, stroke: Self.strokeColor(), cue: cue) else {
            overlay.clear(scope: .turn)
            return
        }
        let check = ComposerTargetCheck(windowID: window.windowNumber, scrollOffset: scroll, covered: covered,
                                        displayID: display.id, layoutRevision: layout.revision)
        if case .clear = ComposerOutlineFixture.revalidate(plan, check: check, layout: layout) {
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
                            reduceMotion: Motion.reduced, announcement: announcement, cue: plan.cue)
    }

    private func clearObservers() {
        let center = NotificationCenter.default
        for token in tokens { center.removeObserver(token) }
        tokens.removeAll()
    }

    private func observe(_ window: NSWindow) {
        clearObservers()
        let center = NotificationCenter.default
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didChangeScreenNotification,
                     NSWindow.didChangeOcclusionStateNotification] {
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
        tokens.append(center.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.cancelSession() }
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

    /// `Zeus --composer-outline --phrase-onset 1.2` starts the stroke 1.2 s after launch.
    /// Without the flag the stroke is a static fallback and is not claimed to match speech.
    static func cue(from arguments: [String]) -> ComposerOutlineCue {
        guard let index = arguments.firstIndex(of: "--phrase-onset"), arguments.indices.contains(index + 1),
              let onset = Double(arguments[index + 1]), onset.isFinite, onset >= 0 else {
            return .staticFallback
        }
        return ComposerOutlineCue(phraseID: "message-zeus", onsetSeconds: onset, source: .phraseOnset)
    }

    static func strokeColor() -> GuidanceColor {
        let raw = UserDefaults(suiteName: "com.apple.universalaccess")?.dictionary(forKey: "cursorFill")
        let numbers = raw?.compactMapValues { ($0 as? NSNumber)?.doubleValue }
        if let fill = PointerFillColor.parse(numbers), let color = GuidanceColor(red: fill.red, green: fill.green, blue: fill.blue) {
            return color
        }
        return .composerRed
    }

    private static func screenNumber(_ screen: NSScreen) -> Int {
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return number.intValue
        }
        return Int(screen.frame.minX) ^ Int(screen.frame.minY)
    }
}
