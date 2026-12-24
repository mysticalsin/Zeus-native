import AppKit
import Carbon.HIToolbox
import Observation
import SwiftUI
import ZeusCore

/// Floating compact Desktop Copilot command bar (adapted from saadkamal/opensky bar.js & bar-bounds.js, MIT License).
///
/// - Capture-excluded (`sharingType = .none`) so models never see or click their own controls.
/// - Anchor-preserving layout via `DesktopBarBounds`.
/// - Automatically parks out of the way when overlapping a click target and restores without stealing focus.
/// - Double-Escape within 1 second stops an active run (a global tap consumes it while a run is active).
///   When nothing runs, double-Escape hides the bar.
@MainActor
@Observable
final class DesktopCopilotBarController {
    static let shared = DesktopCopilotBarController()

    private(set) var isVisible = false
    var draft = ""
    private(set) var answerPreview = ""

    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var boundsLayout = DesktopBarBounds()
    @ObservationIgnored private var parkedForAction = false
    @ObservationIgnored private var escapeSuspended = false
    @ObservationIgnored private var localKeyMonitor: Any?
    @ObservationIgnored private var submitGeneration: UInt64 = 0
    @ObservationIgnored private var submitTask: Task<Void, Never>?

    private init() {
        DesktopStopController.shared.onEscapeOutcome = { [weak self] outcome in
            self?.showEscapeOutcome(outcome)
        }
    }

    /// Connects bar parking, focus detection, and Escape suspension to `DesktopCopilotExecutor`.
    func bindExecutor() {
        let executor = DesktopCopilotExecutor.shared
        executor.onParkWindowIfCovering = { [weak self] quartzPoint in
            guard let self else { return false }
            return self.parkIfCovering(quartzPoint: quartzPoint)
        }
        executor.onRestoreParkedWindow = { [weak self] in
            self?.restoreIfParked()
        }
        executor.isBarFocused = { [weak self] in
            guard let self, let panel = self.panel, self.isVisible else { return false }
            return panel.isKeyWindow && (NSApp?.isActive == true)
        }
        executor.onSuspendEscapeShortcut = { [weak self] suspended in
            self?.escapeSuspended = suspended
        }
    }

    func toggle() {
        if isVisible {
            close()
        } else {
            show()
        }
    }

    func show() {
        guard DesktopCopilotAgent.shared.settings.enabled else { return }
        bindExecutor()
        ensurePanel()
        positionPanel(expanded: !answerPreview.isEmpty)
        isVisible = true
        parkedForAction = false
        installKeyMonitor()
        panel?.orderFrontRegardless()
        panel?.makeKey()
    }

    func close() {
        submitGeneration &+= 1
        submitTask?.cancel()
        submitTask = nil
        removeKeyMonitor()
        parkedForAction = false
        isVisible = false
        panel?.orderOut(nil)
    }

    func submitDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        answerPreview = ""
        positionPanel(expanded: false)
        submitGeneration &+= 1
        let gen = submitGeneration
        submitTask?.cancel()
        submitTask = Task { @MainActor [weak self] in
            let reply = await DesktopCopilotAgent.shared.run(text, fromVoice: false)
            guard let self, self.submitGeneration == gen, !Task.isCancelled else { return }
            self.answerPreview = reply
            if self.isVisible && !self.parkedForAction {
                self.positionPanel(expanded: !reply.isEmpty)
            }
        }
    }

    func stopAll() {
        submitGeneration &+= 1
        submitTask?.cancel()
        submitTask = nil
        DesktopCopilotAgent.shared.stop()
        if GeminiLiveController.shared.isRunning {
            GeminiLiveController.shared.stop()
        }
        if OpenAILiveController.shared.isRunning {
            OpenAILiveController.shared.stop()
        }
    }

    var isLiveVoiceActive: Bool {
        GeminiLiveController.shared.isRunning || OpenAILiveController.shared.isRunning
    }

    func toggleLiveVoice() {
        if isLiveVoiceActive {
            GeminiLiveController.shared.stop()
            OpenAILiveController.shared.stop()
            answerPreview = "Live voice stopped."
            if isVisible { positionPanel(expanded: true) }
            return
        }
        guard DesktopCopilotAgent.shared.settings.enabled else {
            answerPreview = DesktopCopilotAgent.offMessage
            return
        }
        DesktopCopilotAgent.shared.beginUserLiveSession()
        let pref = DesktopCopilotSettings.shared.connection
        let useOpenAI: Bool
        switch pref {
        case .openAILive:
            useOpenAI = true
        case .geminiLive:
            useOpenAI = false
        default:
            useOpenAI = GeminiTTSVoice.apiKey() == nil && OpenAILiveKey.isSaved
        }
        let result: Result<String, ZeusMessageError>
        if useOpenAI {
            result = OpenAILiveController.shared.start(withMicrophone: true)
        } else {
            result = GeminiLiveController.shared.start(model: VoiceSettings.shared.geminiLiveModel, withMicrophone: true)
        }
        switch result {
        case .success(let msg):
            answerPreview = msg
        case .failure(let err):
            answerPreview = err.localizedDescription
        }
        if isVisible { positionPanel(expanded: true) }
    }

    // MARK: - Parking & Layout

    @discardableResult
    private func parkIfCovering(quartzPoint: DesktopPoint?) -> Bool {
        guard isVisible, let panel, !parkedForAction else { return false }
        if let quartzPoint {
            let mainHeight = Double(NSScreen.screens.first?.frame.height ?? 900)
            let appKitPoint = NSPoint(x: quartzPoint.x, y: mainHeight - quartzPoint.y)
            guard panel.frame.insetBy(dx: -10, dy: -10).contains(appKitPoint) else {
                return false
            }
        }
        parkedForAction = true
        panel.orderOut(nil)
        return true
    }

    private func restoreIfParked() {
        guard parkedForAction else { return }
        parkedForAction = false
        guard isVisible else { return }
        panel?.orderFrontRegardless()
    }

    private func positionPanel(expanded: Bool) {
        guard let panel else { return }
        let screen = NSScreen.screens.first ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let mainHeight = Double(NSScreen.screens.first?.frame.height ?? 900)

        // Convert AppKit visibleFrame (bottom-left) -> top-left work area for DesktopBarBounds.
        let workTop = mainHeight - Double(visible.maxY)
        let workArea = DesktopRect(
            x: Double(visible.minX),
            y: workTop,
            width: Double(visible.width),
            height: Double(visible.height)
        )
        let currentRect: DesktopRect? = isVisible ? DesktopRect(
            x: Double(panel.frame.minX),
            y: mainHeight - Double(panel.frame.maxY),
            width: Double(panel.frame.width),
            height: Double(panel.frame.height)
        ) : nil

        let desiredHeight: Double = expanded ? 124 : DesktopBarBounds.compactHeight
        let placed = boundsLayout.place(workArea: workArea, current: currentRect, height: desiredHeight, expanded: expanded)
        let appKitY = mainHeight - (placed.y + placed.height)
        let nextFrame = NSRect(x: placed.x, y: appKitY, width: placed.width, height: placed.height)
        let animate = !Motion.reduced && isVisible
        panel.setFrame(nextFrame, display: true, animate: animate)
    }

    private func ensurePanel() {
        if let panel {
            ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard, force: true)
            panel.sharingType = .none
            return
        }
        let p = KeyableDesktopCopilotPanel(
            contentRect: NSRect(x: 0, y: 0, width: DesktopBarBounds.compactWidth, height: DesktopBarBounds.compactHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        ZeusWindowSharing.applyCurrent(to: p)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.isReleasedWhenClosed = false
        ZeusWindowSharing.apply(to: p, visibleInShare: false, surface: .zeusStandard, force: true)
        p.sharingType = .none
        p.contentView = NSHostingView(rootView: DesktopCopilotBarView(controller: self))
        panel = p
    }

    // MARK: - Double-Escape Key Monitor

    private func installKeyMonitor() {
        removeKeyMonitor()
        localKeyMonitor = Self.createEscapeMonitor { [weak self] in
            MainActor.assumeIsolated {
                self?.consumeEscapeIfTargeted() ?? false
            }
        }
    }

    private func removeKeyMonitor() {
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        localKeyMonitor = nil
    }

    /// Escape reaches the bar here when the global tap is not running (no Accessibility, or only live voice is
    /// active). While a run is active the tap consumes it first, so the same press never counts twice. The
    /// two-presses-to-stop rule and the review-card cancel live in `DesktopStopController`.
    private func consumeEscapeIfTargeted() -> Bool {
        guard isVisible, !escapeSuspended else { return false }
        let busy = DesktopCopilotAgent.shared.isRunning || isLiveVoiceActive
        let barIsKey = panel?.isKeyWindow == true
        guard busy || barIsKey || DesktopActionReviewController.shared.isReviewing else { return false }
        let outcome = DesktopStopController.shared.handleEscape(
            atMs: ProcessInfo.processInfo.systemUptime * 1000.0,
            runActive: busy,
            barIsKey: barIsKey
        )
        return outcome.consumed
    }

    /// What the bar says and does for an Escape press the controller handled.
    private func showEscapeOutcome(_ outcome: DesktopEscapeTracker.Outcome) {
        switch outcome {
        case .armStop: answerPreview = "Press Esc again to stop."
        case .showHideHint: answerPreview = "Press Esc again to hide."
        case .hideBar:
            close()
            return
        case .passThrough, .cancelReview, .stop, .swallow: return
        }
        if isVisible { positionPanel(expanded: true) }
    }

    private nonisolated static func createEscapeMonitor(
        shouldConsumeEscape: @escaping @Sendable () -> Bool
    ) -> Any? {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: escapeHandler(shouldConsumeEscape: shouldConsumeEscape))
    }

    /// The monitor's decision for one key-down: a plain Escape the person pressed is consumed when the bar wants
    /// it. An Escape Zeus posted itself (the drag-abort key carries the Zeus tag) is never the person's, so it
    /// passes through without reaching the stop logic.
    nonisolated static func escapeHandler(
        shouldConsumeEscape: @escaping @Sendable () -> Bool
    ) -> (NSEvent) -> NSEvent? {
        { event in
            let flags = event.modifierFlags.intersection([.command, .shift, .control, .option])
            let userData = event.cgEvent?.getIntegerValueField(.eventSourceUserData)
            if event.keyCode == UInt16(kVK_Escape), flags.isEmpty,
               !DriveInputAttribution.isOwnEvent(userData: userData), shouldConsumeEscape() {
                return nil
            }
            return event
        }
    }
}

private final class KeyableDesktopCopilotPanel: NSPanel, CaptureAlwaysExcludedPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private struct DesktopCopilotBarView: View {
    let controller: DesktopCopilotBarController
    private var agent: DesktopCopilotAgent { DesktopCopilotAgent.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    controller.toggleLiveVoice()
                } label: {
                    Image(systemName: controller.isLiveVoiceActive ? "waveform.circle.fill" : "mic.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(controller.isLiveVoiceActive ? Color.red : Color(red: 0.25, green: 0.56, blue: 1.0))
                }
                .buttonStyle(.plain)
                .help(controller.isLiveVoiceActive ? "Stop Live Voice" : "Start Live Voice")
                .accessibilityLabel(controller.isLiveVoiceActive ? "Stop Live Voice" : "Start Live Voice")

                TextField("Tell Zeus what to do on screen...", text: Binding(
                    get: { controller.draft },
                    set: { controller.draft = $0 }
                ))
                .textFieldStyle(.plain)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(.white)
                .onSubmit { controller.submitDraft() }
                .accessibilityLabel("Desktop Copilot command input")

                if agent.isRunning || controller.isLiveVoiceActive {
                    Button {
                        controller.stopAll()
                    } label: {
                        Text("Stop")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.red.opacity(0.85)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Stop Desktop Copilot")
                } else {
                    Button {
                        controller.submitDraft()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(controller.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? .white.opacity(0.32)
                                : Color(red: 0.25, green: 0.56, blue: 1.0))
                    }
                    .buttonStyle(.plain)
                    .disabled(controller.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Send Desktop Copilot command")
                }

                Button {
                    controller.close()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Hide Desktop Copilot bar")
            }
            .padding(.horizontal, 14)
            .frame(height: 52)

            if !controller.answerPreview.isEmpty || agent.isRunning {
                Divider().overlay(.white.opacity(0.12))
                HStack(spacing: 8) {
                    Circle()
                        .fill(agent.isRunning ? Color(red: 0.25, green: 0.56, blue: 1.0) : Color.green.opacity(0.85))
                        .frame(width: 7, height: 7)
                    Text(agent.isRunning ? agent.statusText : controller.answerPreview)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.white.opacity(0.88))
                        .lineLimit(3)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(red: 0.08, green: 0.11, blue: 0.16).opacity(0.95))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.42), radius: 18, y: 8)
    }
}
