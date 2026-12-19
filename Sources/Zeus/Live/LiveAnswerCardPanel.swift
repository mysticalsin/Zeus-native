import AppKit
import SwiftUI
import ZeusCore

private final class LiveAnswerCardWindow: NSPanel, CaptureAlwaysExcludedPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// What the card shows. The panel writes it; `LiveAnswerCardView` reads it.
@MainActor @Observable
final class LiveAnswerCardModel {
    var text = ""
    var style = AnswerCardStyle.preset(.dark)
    var isPinned = false
    var copied = false
}

@MainActor
struct LiveAnswerCardActions {
    var copy: () -> Void = {}
    var togglePin: () -> Void = {}
    var close: () -> Void = {}
    var cycleStyle: () -> Void = {}
    var hoverChanged: (Bool) -> Void = { _ in }
}

extension AnswerCardFont {
    func font(size: Double) -> Font {
        switch self {
        case .system: .system(size: size)
        case .rounded: .system(size: size, design: .rounded)
        case .serif: .system(size: size, design: .serif)
        case .mono: .system(size: size, design: .monospaced)
        case .zeusDisplay: .system(size: size, weight: .semibold, design: .rounded)
        }
    }
}

extension LiveColor {
    var swiftUIColor: Color { Color(red: red, green: green, blue: blue) }
}

/// The answer card: text on the person's chosen style, with the two-tone rim and the contrast guard.
struct LiveAnswerCardView: View {
    let model: LiveAnswerCardModel
    var actions = LiveAnswerCardActions()
    static let buttonRowHeight: CGFloat = 30

    var body: some View {
        let style = model.style.clamped
        let chrome = style.chromeColor.swiftUIColor
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let hint = style.lowContrastHint {
                    // On its own solid pill: the hint is the one thing that must stay readable on a card that is not.
                    Text(hint)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.black))
                }
                Spacer(minLength: 0)
                LiveButton(help: "Card style", action: actions.cycleStyle) {
                    Text("Aa").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(chrome)
                }
                LiveButton(help: model.copied ? "Copied" : "Copy answer", action: actions.copy) {
                    Image(systemName: model.copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(chrome)
                }
                LiveButton(help: model.isPinned ? "Unpin" : "Pin", action: actions.togglePin) {
                    Image(systemName: model.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(chrome)
                }
                LiveButton(help: "Close", action: actions.close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold)).foregroundStyle(chrome)
                }
            }
            .frame(height: Self.buttonRowHeight - 6)
            Text(model.text)
                .font(style.font.font(size: style.size.points))
                .foregroundStyle(style.textColor.swiftUIColor)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(shape.fill(style.backgroundColor.swiftUIColor.opacity(style.backgroundOpacity)))
        .overlay(shape.strokeBorder(Color.white.opacity(style.outerRimOpacity), lineWidth: 1))
        .overlay(shape.inset(by: 1).strokeBorder(Color.black.opacity(style.innerRimOpacity), lineWidth: 1))
        .onHover { actions.hoverChanged($0) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Zeus answer")
    }
}

/// Puts the drag surface behind the card's own buttons: a plain drag anywhere else on the card moves it, and the
/// buttons keep their clicks.
private final class LiveAnswerCardContainer: NSView {
    let dragView: ExplanationCardDragView
    let host: NSView

    init(dragView: ExplanationCardDragView, host: NSView) {
        self.dragView = dragView
        self.host = host
        super.init(frame: .zero)
        addSubview(dragView)
        addSubview(host)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        dragView.frame = bounds
        host.frame = bounds
    }

    /// The button row is the top strip of the card (y grows up in AppKit).
    private var buttonRow: NSRect {
        NSRect(x: 0, y: bounds.height - LiveAnswerCardView.buttonRowHeight - 12, width: bounds.width,
               height: LiveAnswerCardView.buttonRowHeight + 12)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        if buttonRow.contains(local) { return host.hitTest(point) ?? dragView.hitTest(point) }
        return dragView.hitTest(point)
    }
}

/// The Zeus Live answer card window. Moves by plain drag (the `ExplanationCardDragView` pattern), remembers its
/// place per display, hides itself on a timer that hovering pauses and Pin turns off.
@MainActor
final class LiveAnswerCardPanel {
    static let shared = LiveAnswerCardPanel()

    let model = LiveAnswerCardModel()
    private var window: LiveAnswerCardWindow?
    private var hostingView: NSHostingView<LiveAnswerCardView>?
    private var deck = AnswerCardDeck()
    private var currentID: Int?
    private var positions = AnswerCardPositionStore()
    private var dragSession: ExplanationCardDragSession?
    private var watchdog: Task<Void, Never>?
    private let nowMs: () -> Double = { ProcessInfo.processInfo.systemUptime * 1_000 }

    /// Where the cursor last went, in AppKit points, so the card sits beside it.
    var targetProvider: @MainActor () -> CGRect? = { nil }
    /// Frames the card must not cover (the review card).
    var avoidProvider: @MainActor () -> [CGRect] = { [] }
    var styleProvider: @MainActor () -> AnswerCardStyle = { LiveSettingsStore.load(from: .standard).answerCardStyle }

    var isVisible: Bool { window?.isVisible == true }

    private init() {
        if let data = UserDefaults.standard.data(forKey: LiveSettingsStore.Key.answerCardPositions),
           let stored = try? JSONDecoder().decode(AnswerCardPositionStore.self, from: data) {
            positions = stored
        }
    }

    // MARK: Showing

    func show(text: String) {
        model.text = text
        model.style = styleProvider().clamped
        model.copied = false
        let id = deck.present(text: text, atMs: nowMs())
        currentID = id
        model.isPinned = false
        let window = window ?? makeWindow()
        place(window)
        window.alphaValue = 1
        window.orderFrontRegardless()
        startWatchdog()
    }

    func close() {
        if let currentID { deck.close(currentID) }
        currentID = nil
        watchdog?.cancel()
        window?.orderOut(nil)
    }

    private func startWatchdog() {
        watchdog?.cancel()
        watchdog = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self else { return }
                if !self.deck.expire(atMs: self.nowMs()).isEmpty {
                    self.window?.orderOut(nil)
                    self.currentID = nil
                    return
                }
            }
        }
    }

    // MARK: Actions

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(model.text, forType: .string)
        model.copied = true
    }

    private func togglePin() {
        guard let currentID else { return }
        deck.togglePin(currentID)
        model.isPinned.toggle()
    }

    private func cycleStyle() {
        let order: [AnswerCardPreset] = [.dark, .light, .highContrast]
        let next = order[((order.firstIndex(of: model.style.preset) ?? -1) + 1) % order.count]
        model.style = AnswerCardStyle.preset(next)
        if let window { place(window, keepsPosition: true) }
    }

    private func hoverChanged(_ hovering: Bool) {
        guard let currentID else { return }
        deck.hover(currentID, began: hovering, atMs: nowMs())
    }

    // MARK: Placement and dragging

    private func displayID(of screen: NSScreen) -> UInt32 {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    private func place(_ window: LiveAnswerCardWindow, keepsPosition: Bool = false) {
        guard let hostingView else { return }
        let width: CGFloat = model.style.size == .large ? 420 : 340
        hostingView.frame.size = CGSize(width: width, height: 10)
        let fitted = hostingView.fittingSize
        let size = CGSize(width: width, height: max(fitted.height, 60))
        let target = targetProvider()
        let screen = NSScreen.screens.first { screen in target.map { screen.frame.intersects($0) } ?? false }
            ?? NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens[0]
        let frame: CGRect
        if keepsPosition {
            frame = CGRect(origin: window.frame.origin, size: size)
        } else {
            frame = AnswerCardPlacement.placed(remembered: positions.position(displayID: displayID(of: screen)), size: size,
                                               target: target, avoid: avoidProvider(), screen: screen.visibleFrame)
        }
        window.setFrame(frame, display: true)
    }

    private func beginDrag(pointer: CGPoint) {
        guard let window else { return }
        let frame = window.frame
        dragSession = ExplanationCardDragSession(
            frame: ExplanationRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height),
            pointerX: pointer.x, pointerY: pointer.y)
    }

    private func continueDrag(pointer: CGPoint) {
        guard let session = dragSession, let window else { return }
        let moved = ExplanationCardDrag.clamp(
            session.frame(pointerX: pointer.x, pointerY: pointer.y),
            screens: NSScreen.screens.map { ExplanationRect(x: $0.visibleFrame.minX, y: $0.visibleFrame.minY,
                                                            width: $0.visibleFrame.width, height: $0.visibleFrame.height) })
        window.setFrame(NSRect(x: moved.x, y: moved.y, width: moved.width, height: moved.height), display: true)
    }

    private func endDrag() {
        dragSession = nil
        guard let window, let screen = window.screen else { return }
        positions.remember(window.frame.origin, displayID: displayID(of: screen))
        if let data = try? JSONEncoder().encode(positions) {
            UserDefaults.standard.set(data, forKey: LiveSettingsStore.Key.answerCardPositions)
        }
    }

    private func makeWindow() -> LiveAnswerCardWindow {
        let panel = LiveAnswerCardWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 120),
                                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)

        let actions = LiveAnswerCardActions(
            copy: { [weak self] in self?.copy() }, togglePin: { [weak self] in self?.togglePin() },
            close: { [weak self] in self?.close() }, cycleStyle: { [weak self] in self?.cycleStyle() },
            hoverChanged: { [weak self] in self?.hoverChanged($0) })
        let host = NSHostingView(rootView: LiveAnswerCardView(model: model, actions: actions))
        host.sizingOptions = []
        let dragView = ExplanationCardDragView(frame: .zero)
        dragView.onDragBegan = { [weak self] pointer in self?.beginDrag(pointer: pointer) }
        dragView.onDragMoved = { [weak self] pointer in self?.continueDrag(pointer: pointer) }
        dragView.onDragEnded = { [weak self] in self?.endDrag() }
        panel.contentView = LiveAnswerCardContainer(dragView: dragView, host: host)
        window = panel
        hostingView = host
        return panel
    }
}
