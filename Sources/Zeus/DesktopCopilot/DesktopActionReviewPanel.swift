import AppKit
import Carbon.HIToolbox
import Observation
import SwiftUI
import ZeusCore

struct DesktopActionReviewRequest: @unchecked Sendable {
    let step: DesktopActionStep
    let controlName: String?
    let previewImage: NSImage?
    let markerPoint: CGPoint?
    let previewSize: CGSize?
    /// Where the action lands, in AppKit global screen coordinates, when the caller knows it. The card opens on
    /// the display holding this point; without it the card follows the pointer.
    var targetScreenPoint: CGPoint? = nil
}

/// Time source for the review timeout, so tests advance it without sleeping.
@MainActor
protocol DesktopReviewClock: AnyObject {
    func sleep(seconds: Double) async throws
}

@MainActor
final class DesktopReviewSystemClock: DesktopReviewClock {
    func sleep(seconds: Double) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }
}

/// Owns the two hot keys that answer the card. Registered only while the card is visible and painted.
@MainActor
protocol DesktopReviewHotKeyRegistering: AnyObject {
    /// Returns false when neither key could be taken. The buttons keep working either way.
    func register(onApprove: @escaping @MainActor () -> Void, onDecline: @escaping @MainActor () -> Void) -> Bool
    func unregister()
}

/// Cmd+Shift+Return (and keypad Enter) and Esc through Carbon `RegisterEventHotKey`: unlike an NSEvent global
/// monitor, a hot key is consumed, so the press never reaches the app being controlled.
///
/// A key that is still down when the review ends stays registered until its release (or a short grace), so the
/// key's auto-repeat is swallowed instead of typing into the target app.
@MainActor
final class CarbonDesktopReviewHotKeys: DesktopReviewHotKeyRegistering {
    struct Key {
        let code: UInt32
        let modifiers: UInt32
        let id: UInt32
        let isApprove: Bool
    }

    static let keys: [Key] = [
        Key(code: UInt32(kVK_Return), modifiers: UInt32(cmdKey | shiftKey), id: 1, isApprove: true),
        Key(code: UInt32(kVK_ANSI_KeypadEnter), modifiers: UInt32(cmdKey | shiftKey), id: 2, isApprove: true),
        Key(code: UInt32(kVK_Escape), modifiers: 0, id: 3, isApprove: false),
    ]
    private static let releaseGraceSeconds = 0.3

    /// The instance whose keys are (or are about to be) registered; the C handler reaches it through here.
    private static var current: CarbonDesktopReviewHotKeys?
    private static var handlerInstalled = false

    private var references: [EventHotKeyRef] = []
    private var heldKeyIDs: Set<UInt32> = []
    private var onApprove: (@MainActor () -> Void)?
    private var onDecline: (@MainActor () -> Void)?

    /// True while the callbacks are gone but a pressed key keeps its registration until released.
    var isHoldingKeysUntilRelease: Bool { onApprove == nil && !heldKeyIDs.isEmpty }

    func register(onApprove: @escaping @MainActor () -> Void, onDecline: @escaping @MainActor () -> Void) -> Bool {
        activate(onApprove: onApprove, onDecline: onDecline)
        var registeredAny = false
        for key in Self.keys where registerKey(key) { registeredAny = true }
        return registeredAny
    }

    /// Installs the handler and takes the callbacks, without registering any key. `register` builds on it; tests
    /// use it to drive the handler with synthetic events and no global registration.
    func activate(onApprove: @escaping @MainActor () -> Void, onDecline: @escaping @MainActor () -> Void) {
        releaseKeys()
        Self.installHandlerOnce()
        self.onApprove = onApprove
        self.onDecline = onDecline
        Self.current = self
    }

    func unregister() {
        onApprove = nil
        onDecline = nil
        guard !heldKeyIDs.isEmpty else {
            releaseKeys()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.releaseGraceSeconds) {
            MainActor.assumeIsolated { [weak self] in
                guard let self, self.onApprove == nil else { return }
                self.releaseKeys()
            }
        }
    }

    private func releaseKeys() {
        for reference in references { UnregisterEventHotKey(reference) }
        references = []
        heldKeyIDs = []
        if Self.current === self { Self.current = nil }
    }

    private func registerKey(_ key: Key) -> Bool {
        var reference: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: CarbonHotkeySignature.desktopReview.rawValue, id: key.id)
        let status = RegisterEventHotKey(key.code, key.modifiers, hotKeyID, GetApplicationEventTarget(), 0, &reference)
        guard status == noErr, let reference else {
            NSLog("Desktop review card could not take hot key id %u (status %d)", key.id, status)
            return false
        }
        references.append(reference)
        return true
    }

    private func pressed(id: UInt32) {
        heldKeyIDs.insert(id)
        guard let key = Self.keys.first(where: { $0.id == id }) else { return }
        if key.isApprove { onApprove?() } else { onDecline?() }
    }

    private func released(id: UInt32) {
        heldKeyIDs.remove(id)
        if heldKeyIDs.isEmpty, onApprove == nil { releaseKeys() }
    }

    private static func installHandlerOnce() {
        guard !handlerInstalled else { return }
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            // Answer only the review card's own keys; every other Zeus hot key has its own handler.
            guard CarbonHotkeySignature.owner(signature: hotKeyID.signature) == .desktopReview else {
                return OSStatus(eventNotHandledErr)
            }
            let id = hotKeyID.id
            let wasRelease = GetEventKind(event) == UInt32(kEventHotKeyReleased)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if wasRelease { CarbonDesktopReviewHotKeys.current?.released(id: id) }
                    else { CarbonDesktopReviewHotKeys.current?.pressed(id: id) }
                }
            }
            return noErr
        }, specs.count, &specs, nil, nil)
        handlerInstalled = status == noErr
    }
}

/// Which display and where on it the card opens.
enum DesktopReviewPlacement {
    struct ScreenArea: Equatable {
        let frame: CGRect
        let visibleFrame: CGRect
    }

    /// The visible area of the display holding the target point, else the pointer's display, else the first (main).
    static func area(screens: [ScreenArea], targetPoint: CGPoint?, pointer: CGPoint) -> CGRect? {
        if let targetPoint, let match = screens.first(where: { $0.frame.contains(targetPoint) }) { return match.visibleFrame }
        if let match = screens.first(where: { $0.frame.contains(pointer) }) { return match.visibleFrame }
        return screens.first?.visibleFrame
    }

    /// A step's normalized (0...1000, top-left) point on a display, as an AppKit global point (bottom-left origin).
    /// `displayBounds` is the display's Quartz frame; AppKit flips y around the primary screen's height.
    static func appKitPoint(
        normalizedX: Double, normalizedY: Double, displayBounds: DesktopRect, primaryScreenHeight: Double
    ) -> CGPoint {
        let quartzX = displayBounds.x + normalizedX / 1000.0 * displayBounds.width
        let quartzY = displayBounds.y + normalizedY / 1000.0 * displayBounds.height
        return CGPoint(x: quartzX, y: primaryScreenHeight - quartzY)
    }

    static func cardFrame(in area: CGRect, size: CGSize) -> CGRect {
        CGRect(
            x: (area.midX - size.width / 2.0).rounded(),
            y: (area.midY - size.height / 2.0).rounded(),
            width: size.width,
            height: size.height
        )
    }
}

/// Non-activating, capture-protected visual review card for model-proposed desktop actions
/// (adapted from saadkamal/opensky controls/review.js, MIT License).
///
/// - Shows a 240x108 cropped target preview with crosshair for clicks, or action text/duration.
/// - Registers Cmd+Shift+Return ("Allow once") and Esc ("Cancel") as consumed Carbon hot keys ONLY while the card
///   is visible and has painted. Nothing is accepted before the first paint.
/// - An approval carrying Zeus's own event tag (`DriveInputAttribution.eventTag`) is refused. Carbon hot key events
///   carry no CGEvent, so that check covers the button path only; the executor posts no input while reviewing.
/// - Auto-cancels after 24 seconds or on display change / explicit cancel / stop. A review resolves once.
@MainActor
@Observable
final class DesktopActionReviewController {
    static let shared = DesktopActionReviewController()

    private(set) var isReviewing = false
    /// Told when a review opens or closes. The Escape tap reads that from its own thread.
    @ObservationIgnored var onReviewingChanged: ((Bool) -> Void)?
    private(set) var reviewCount: UInt64 = 0
    private(set) var activeRequest: DesktopActionReviewRequest?

    /// Test seam: overrides UI approval deterministically without raising a floating window.
    #if DEBUG
    @ObservationIgnored var approvalOverride: (@MainActor (DesktopActionReviewRequest) async -> Bool)?
    /// Test seam: with no override set, decline at once instead of raising a real card nobody will answer.
    @ObservationIgnored var testingDeclinesWithoutOverride = false
    private(set) var unansweredReviewsDeclinedForTests: UInt64 = 0
    #endif

    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var continuation: CheckedContinuation<Bool, Never>?
    @ObservationIgnored private var timeoutTask: Task<Void, Never>?
    @ObservationIgnored private var screenObserver: NSObjectProtocol?
    @ObservationIgnored private var paintObserver: NSObjectProtocol?
    @ObservationIgnored private let clock: DesktopReviewClock
    @ObservationIgnored private let hotKeys: DesktopReviewHotKeyRegistering
    @ObservationIgnored private let schedulePaintOverride: (@MainActor (NSPanel, @escaping @MainActor () -> Void) -> Void)?
    @ObservationIgnored private let currentEventUserData: @MainActor () -> Int64?
    @ObservationIgnored private let timeoutSeconds: Double = 24

    /// True once the card's first paint finished. Approval is refused before this.
    private(set) var isPainted = false

    var panelForTesting: NSPanel? { panel }

    isolated deinit {
        hotKeys.unregister()
        stopObservingPaint()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }

    init(
        clock: DesktopReviewClock = DesktopReviewSystemClock(),
        hotKeys: DesktopReviewHotKeyRegistering = CarbonDesktopReviewHotKeys(),
        schedulePaint: (@MainActor (NSPanel, @escaping @MainActor () -> Void) -> Void)? = nil,
        currentEventUserData: (@MainActor () -> Int64?)? = nil
    ) {
        self.clock = clock
        self.hotKeys = hotKeys
        self.schedulePaintOverride = schedulePaint
        self.currentEventUserData = currentEventUserData ?? {
            NSApp.currentEvent?.cgEvent?.getIntegerValueField(.eventSourceUserData)
        }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                if self?.isReviewing == true {
                    self?.resolve(allowed: false)
                }
            }
        }
    }

    func requestApproval(_ request: DesktopActionReviewRequest) async -> Bool {
        guard !Task.isCancelled else { return false }
        #if DEBUG
        if let approvalOverride {
            reviewCount &+= 1
            return await approvalOverride(request)
        }
        if testingDeclinesWithoutOverride {
            reviewCount &+= 1
            unansweredReviewsDeclinedForTests &+= 1
            return false
        }
        #endif
        guard !isReviewing else { return false }
        isReviewing = true
        onReviewingChanged?(true)
        reviewCount &+= 1
        let token = reviewCount
        activeRequest = request

        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                self.continuation = cont
                self.presentPanel(for: request, token: token)
                self.timeoutTask?.cancel()
                self.timeoutTask = Task { @MainActor [weak self] in
                    guard let self else { return }
                    do { try await self.clock.sleep(seconds: self.timeoutSeconds) } catch { return }
                    guard !Task.isCancelled, self.reviewCount == token else { return }
                    self.resolve(allowed: false)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard let self, self.reviewCount == token else { return }
                self.resolve(allowed: false)
            }
        }
    }

    func cancelActive() {
        resolve(allowed: false)
    }

    /// The Allow once button. The click's own event tag is checked, so a click Zeus posted cannot approve.
    func approveFromButton() {
        resolve(allowed: true, eventUserData: currentEventUserData())
    }

    /// Resolves the review once. Returns false when nothing happened: no review is waiting (a second resolve),
    /// the card has not painted yet, or the approval came from one of Zeus's own tagged events.
    @discardableResult
    func resolve(allowed: Bool, eventUserData: Int64? = nil) -> Bool {
        guard isReviewing || continuation != nil else { return false }
        if allowed {
            guard isPainted else { return false }
            guard !DriveInputAttribution.isOwnEvent(userData: eventUserData) else { return false }
        }
        timeoutTask?.cancel()
        timeoutTask = nil
        hotKeys.unregister()
        stopObservingPaint()
        isPainted = false
        panel?.orderOut(nil)
        activeRequest = nil
        isReviewing = false
        onReviewingChanged?(false)
        let cont = continuation
        continuation = nil
        cont?.resume(returning: allowed)
        return true
    }

    private func markPainted(token: UInt64) {
        guard isReviewing, reviewCount == token, !isPainted else { return }
        stopObservingPaint()
        isPainted = true
        if !hotKeys.register(
            onApprove: { [weak self] in self?.resolve(allowed: true) },
            onDecline: { [weak self] in self?.resolve(allowed: false) }
        ) {
            NSLog("Desktop review card: no hot key could be registered; the buttons still work.")
        }
    }

    /// "Painted" means: the card was laid out and displayed, then either the next main-queue turn ran or the window
    /// finished its next update cycle, whichever comes first. The main-queue turn matters: Zeus is an accessory app
    /// and may be idle, and then no window update fires until some event arrives. This is the best AppKit signal
    /// available; it does not prove pixels reached the screen.
    private func observeFirstPaint(of panel: NSPanel, onPainted: @escaping @MainActor () -> Void) {
        stopObservingPaint()
        paintObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didUpdateNotification, object: panel, queue: .main
        ) { _ in
            MainActor.assumeIsolated { onPainted() }
        }
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        DispatchQueue.main.async {
            MainActor.assumeIsolated { onPainted() }
        }
    }

    private func stopObservingPaint() {
        if let paintObserver { NotificationCenter.default.removeObserver(paintObserver) }
        paintObserver = nil
    }

    private func presentPanel(for request: DesktopActionReviewRequest, token: UInt64) {
        let width: CGFloat = 404
        let height: CGFloat = request.previewImage != nil ? 302 : 200
        let screens = NSScreen.screens.map { DesktopReviewPlacement.ScreenArea(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        let area = DesktopReviewPlacement.area(screens: screens, targetPoint: request.targetScreenPoint, pointer: NSEvent.mouseLocation)
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let frame = DesktopReviewPlacement.cardFrame(in: area, size: CGSize(width: width, height: height))
        isPainted = false

        let p: NSPanel
        if let existing = panel {
            p = existing
        } else {
            p = DesktopActionReviewWindow(
                contentRect: frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            ZeusWindowSharing.applyCurrent(to: p)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 3)
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            p.isReleasedWhenClosed = false
            panel = p
        }
        // Always exclude the approval card from screen capture so models never see or spoof it.
        ZeusWindowSharing.apply(to: p, visibleInShare: false, surface: .zeusStandard, force: true)
        p.sharingType = .none
        p.setFrame(frame, display: true)
        p.contentView = NSHostingView(rootView: DesktopActionReviewCardView(controller: self, request: request))
        p.orderFrontRegardless()
        let onPainted: @MainActor () -> Void = { [weak self] in self?.markPainted(token: token) }
        if let schedulePaintOverride {
            schedulePaintOverride(p, onPainted)
        } else {
            observeFirstPaint(of: p, onPainted: onPainted)
        }
    }
}

private final class DesktopActionReviewWindow: NSPanel, CaptureAlwaysExcludedPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct DesktopActionReviewCardView: View {
    let controller: DesktopActionReviewController
    let request: DesktopActionReviewRequest

    private var detailsLine: String {
        let step = request.step
        if step.action.isClick {
            let pctX = Int(((step.x ?? 0) / 10.0).rounded())
            let pctY = Int(((step.y ?? 0) / 10.0).rounded())
            if let name = request.controlName, !name.isEmpty {
                return "\(name) · \(pctX)%, \(pctY)%"
            }
            return "\(pctX)%, \(pctY)%"
        }
        switch step.action {
        case .record:
            return "\(step.seconds ?? 3) s silent recording"
        case .copyRegion:
            return "Replace clipboard with screenshot"
        default:
            return step.text ?? step.action.reviewTitle
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(red: 0.35, green: 0.65, blue: 1.0))
                Text("Review this action")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text(request.step.action.reviewTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(red: 0.72, green: 0.85, blue: 1.0))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(.white.opacity(0.10)))
            }

            Text(detailsLine)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(2)
                .truncationMode(.tail)

            if let image = request.previewImage {
                ZStack(alignment: .topLeading) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 112)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(.white.opacity(0.18), lineWidth: 1)
                        )
                    if let marker = request.markerPoint, let size = request.previewSize, size.width > 0, size.height > 0 {
                        GeometryReader { geo in
                            let scale = min(geo.size.width / size.width, geo.size.height / size.height)
                            let drawnW = size.width * scale
                            let drawnH = size.height * scale
                            let offsetX = (geo.size.width - drawnW) / 2.0
                            let offsetY = (geo.size.height - drawnH) / 2.0
                            let mx = offsetX + marker.x * scale
                            let my = offsetY + marker.y * scale
                            ZStack {
                                Circle()
                                    .stroke(.white, lineWidth: 4.5)
                                    .frame(width: 18, height: 18)
                                Circle()
                                    .stroke(Color(red: 0.08, green: 0.35, blue: 1.0), lineWidth: 2.5)
                                    .frame(width: 18, height: 18)
                            }
                            .position(x: mx, y: my)
                        }
                        .frame(maxWidth: .infinity, maxHeight: 112)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: 112)
            }

            Text("Check the active app before continuing. Esc cancels.")
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.64))

            HStack(spacing: 10) {
                Button("Cancel") {
                    controller.resolve(allowed: false)
                }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.10)))
                .accessibilityLabel("Cancel proposed desktop action")

                Spacer()

                Button {
                    controller.approveFromButton()
                } label: {
                    HStack(spacing: 6) {
                        Text("Allow once")
                            .font(.system(size: 13, weight: .semibold))
                        Text("⌘⇧↵")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .opacity(0.8)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(red: 0.14, green: 0.45, blue: 0.96))
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Allow proposed desktop action once")
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(red: 0.08, green: 0.11, blue: 0.16).opacity(0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 22, y: 10)
    }
}
