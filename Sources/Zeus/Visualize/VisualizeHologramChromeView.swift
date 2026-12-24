import AppKit
import SwiftUI
import ZeusCore

/// The pill the person grabs to move the hologram panel. A plain `NSView` so the press starts
/// `performDrag` directly (SwiftUI gestures cannot move a window), with an open hand over it and a
/// closed hand while dragging. `.activeAlways` tracking because the panel never activates the app.
final class VisualizeHologramGrabBarView: NSView {
    var onRequestWindowMove: ((NSEvent) -> Void)?
    private var trackingAreaForCursor: NSTrackingArea?

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        NSCursor.closedHand.push()
        onRequestWindowMove?(event)
        NSCursor.pop()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaForCursor { removeTrackingArea(trackingAreaForCursor) }
        let area = NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingAreaForCursor = area
    }

    override func cursorUpdate(with event: NSEvent) { NSCursor.openHand.set() }
    override func mouseEntered(with event: NSEvent) { NSCursor.openHand.set() }
    override func mouseExited(with event: NSEvent) { NSCursor.arrow.set() }
}

private struct VisualizeHologramGrabBarRepresentable: NSViewRepresentable {
    let onRequestWindowMove: (NSEvent) -> Void

    func makeNSView(context: Context) -> VisualizeHologramGrabBarView {
        let view = VisualizeHologramGrabBarView()
        view.onRequestWindowMove = onRequestWindowMove
        return view
    }

    func updateNSView(_ nsView: VisualizeHologramGrabBarView, context: Context) {
        nsView.onRequestWindowMove = onRequestWindowMove
    }
}

/// What floats over the hologram: the grab bar centred on the top edge, close and Studio buttons, and
/// the line being spoken. The bar and buttons show only while the pointer is over the panel.
struct VisualizeHologramChromeView: View {
    let presenter: VisualizePresenter
    let hologramPanel: VisualizeHologramPanel
    let caption: String

    private static let barSize = CGSize(width: 72, height: 14)

    /// The play/pause control for a lesson phase; nil when there is nothing to pause or resume.
    static func playPauseControl(for phase: VisualizePresenter.LessonPhase) -> (symbol: String, label: String)? {
        switch phase {
        case .running: ("pause.fill", "Pause lesson")
        case .paused: ("play.fill", "Resume lesson")
        case .idle, .finished: nil
        }
    }

    var body: some View {
        let isHovered = hologramPanel.pointerHover.isPointerOverPanel
        ZStack {
            VStack(spacing: 0) {
                ZStack(alignment: .top) {
                    grabBar(isVisible: isHovered)
                    HStack {
                        Spacer()
                        HStack(spacing: 6) {
                            if let control = Self.playPauseControl(for: presenter.lessonPhase) {
                                chromeButton(symbol: control.symbol, label: control.label, isVisible: isHovered || presenter.lessonPhase == .paused) {
                                    presenter.toggleLessonPause()
                                }
                            }
                            chromeButton(symbol: "rectangle.on.rectangle", label: "Open in Studio", isVisible: isHovered) {
                                presenter.switchPresentation(to: .studio)
                            }
                            chromeButton(symbol: "xmark", label: "Close lesson", isVisible: isHovered) {
                                presenter.close()
                            }
                        }
                        .padding(.top, 6)
                        .padding(.trailing, 6)
                    }
                }
                Spacer(minLength: 0)
                if !caption.isEmpty {
                    Text(caption)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding(.horizontal, 36)
                        .padding(.bottom, 12)
                        .allowsHitTesting(false)
                }
            }
        }
        .animation(Motion.reducible(.easeOut(duration: Motion.feedbackDuration)), value: isHovered)
    }

    private func grabBar(isVisible: Bool) -> some View {
        ZStack {
            Capsule()
                .fill(Color.white.opacity(0.88))
                .overlay(Capsule().strokeBorder(Color.black.opacity(0.28), lineWidth: 1))
                .frame(width: 44, height: 5)
            VisualizeHologramGrabBarRepresentable { event in
                hologramPanel.requestWindowMove(with: event)
            }
        }
        .frame(width: Self.barSize.width, height: Self.barSize.height)
        .padding(.top, 5)
        .opacity(isVisible ? 1 : 0)
        .allowsHitTesting(isVisible)
        .accessibilityLabel("Move lesson")
        .help("Drag to move")
    }

    private func chromeButton(symbol: String, label: String, isVisible: Bool, action: @escaping () -> Void) -> some View {
        HologramChromeButton(symbol: symbol, label: label, isVisible: isVisible, action: action)
    }
}

/// A round chrome button: pointer cursor on hover, and a brighter disc so it reads as clickable.
private struct HologramChromeButton: View {
    let symbol: String
    let label: String
    let isVisible: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Color.black.opacity(isHovering ? 0.78 : 0.55), in: Circle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            isHovering = inside
            if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
        .opacity(isVisible ? 1 : 0)
        .allowsHitTesting(isVisible)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The hologram's root view: the clear 3D object, the voice-synced labels and the chrome.
struct VisualizeHologramStageView: View {
    let presenter: VisualizePresenter
    let hologramPanel: VisualizeHologramPanel

    @State private var projected3DAnchors: [String: VisualizePoint2D] = [:]

    var body: some View {
        DisplaySynchronizedView(paused: !presenter.shouldTick, preferredFramesPerSecond: 120) { tick in
            let sample = presenter.sampleFrame(at: tick.date)
            let frame = sample.frame
            let theme = presenter.director.theme
            let scene = presenter.director.scene
            let showsLabels = presenter.director.showLabels && presenter.lessonLabelsEnabled
            let visibleLabelIDs = Set(presenter.lessonVisibleLabels.map(\.id))
            let labels = frame.callouts.filter { visibleLabelIDs.contains($0.id) }

            GeometryReader { geo in
                ZStack {
                    VisualizeEngineAView(
                        scene: scene,
                        frame: frame,
                        theme: theme,
                        sceneEpoch: presenter.sceneEpoch,
                        cameraRevision: presenter.director.cameraRevision,
                        isPlaying: presenter.director.isPlaying,
                        dt: sample.dt,
                        selectedPartID: presenter.selectedPartID,
                        onUserInteract: { presenter.handleUserStageInteraction() },
                        onSelectPart: { presenter.selectPart($0) },
                        onProjectedAnchors: { next in
                            if next != projected3DAnchors { projected3DAnchors = next }
                        },
                        presentation: .hologram,
                        revealedThroughStep: presenter.lessonRevealedThroughStep,
                        revealStepByPart: presenter.lessonRevealStepByPart,
                        onRequestWindowMove: { event in hologramPanel.requestWindowMove(with: event) }
                    )

                    if showsLabels, !labels.isEmpty {
                        VisualizeCalloutOverlay(
                            callouts: labels,
                            anchors: projected3DAnchors,
                            viewport: geo.size,
                            engine: .engineA,
                            theme: theme
                        )
                        .allowsHitTesting(false)
                    }

                    VisualizeHologramChromeView(
                        presenter: presenter,
                        hologramPanel: hologramPanel,
                        caption: presenter.lessonCaption
                    )
                }
                .onChange(of: tick.date) { _, newDate in
                    presenter.commitTick(at: newDate)
                }
            }
        }
    }
}
