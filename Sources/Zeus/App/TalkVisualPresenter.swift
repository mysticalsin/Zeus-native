import AppKit
import Foundation
import ZeusCore

/// What the talk turn asks of the on-screen drawing. The turn calls these on the main actor and never
/// reads anything back, so a fake stands in for the screen in tests.
@MainActor
protocol TalkVisualPresenting: AnyObject {
    /// A draw tag arrived for this capture. Nothing is shown yet.
    /// `token` names the turn; later calls with another token (a late callback of an earlier turn) are ignored.
    func begin(_ draw: TalkDraw, shot: ScreenShot, token: UUID) -> Bool
    /// The line for this sentence index has started to play: show its marks.
    func reveal(sentence: Int, token: UUID)
    /// The last sentence has finished playing: hide the marks soon.
    func answerFinished(token: UUID)
    /// Hide everything now.
    func clear()
    /// Replace the visible marks with this frame so a pen stroke can grow one point at a time.
    /// False when this turn has no matching display, so the caller does not fly a pen over nothing.
    func showFrame(_ draw: TalkDraw, token: UUID) -> Bool
    /// The Roadster example only. Same as `showFrame`, with each caption drawn as a card.
    func showRoadsterFrame(_ draw: TalkDraw, token: UUID) -> Bool
    /// The pen for `token` should go home. True when that drawing was cleared, or it still owns
    /// the turn and the latest frame could not be drawn. A newer turn does not count.
    func penShouldStop(_ token: UUID) -> Bool
}

extension TalkVisualPresenting {
    func showFrame(_ draw: TalkDraw, token: UUID) -> Bool { false }
    func showRoadsterFrame(_ draw: TalkDraw, token: UUID) -> Bool { showFrame(draw, token: token) }
    func penShouldStop(_ token: UUID) -> Bool { false }
}

/// Draws the marks of one talk answer on the display it was captured from. The marks of a sentence appear
/// when that sentence starts to play, and go a few seconds after the last one, or at once when the screen
/// layout or the frontmost app changes (the marks would then sit on the wrong thing).
@MainActor
final class TalkVisualPresenter: TalkVisualPresenting {
    struct Screen { var id: UInt32; var frame: CGRect; var scale: Double }

    static let autoHideSeconds = 3.0

    private let overlay = ExplanationOverlay()
    private let screens: @MainActor () -> [Screen]
    private let reduceMotion: @MainActor () -> Bool
    private var capture: ExplanationCaptureContext?
    private var pending: [Int: [ExplanationObject]] = [:]
    private var shown: [ExplanationObject] = []
    private var hideTask: Task<Void, Never>?
    private var token: UUID?
    /// The token `clear` just removed, until a newer drawing replaces it.
    private var abandoned: UUID?
    private var lastFrameFailed = false
    private var identity: (session: UUID, scene: UUID, revision: Int)?
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private var shot: ScreenShot?

    var isShowing: Bool { overlay.isVisible }
    var hideIsArmed: Bool { hideTask != nil }
    /// One scene per turn: its marks keep their identity while later sentences add to it.
    var sceneIdentity: (session: UUID, scene: UUID, revision: Int)? { identity }

    init(screens: @escaping @MainActor () -> [Screen] = TalkVisualPresenter.currentScreens,
         reduceMotion: @escaping @MainActor () -> Bool = { Motion.reduced }) {
        self.screens = screens
        self.reduceMotion = reduceMotion
        TalkVisualPresenterBridge.shared = self
    }

    func applyScreenSharePolicy(visibleInShare: Bool) {
        overlay.applyScreenSharePolicy(visibleInShare: visibleInShare)
    }

    static func currentScreens() -> [Screen] {
        NSScreen.screens.compactMap { screen in
            (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map {
                Screen(id: $0.uint32Value, frame: screen.frame, scale: Double(screen.backingScaleFactor))
            }
        }
    }

    @discardableResult
    func begin(_ draw: TalkDraw, shot: ScreenShot, token: UUID) -> Bool {
        clear()
        // The shot carries no display id: the screen whose frame it was taken from is the one to draw on.
        guard let screen = screens().first(where: { Self.sameFrame($0.frame, shot.displayFrame) }),
              let geometry = try? TalkDrawScene.geometry(shot: shot, displayID: screen.id, backingScale: screen.scale,
                                                         captureID: UUID()) else {
            VoiceLog.log("draw", "skipped: no screen matches the capture")
            return false
        }
        capture = ExplanationCaptureContext(geometry: geometry, currentDisplay: geometry.display)
        self.token = token
        abandoned = nil
        lastFrameFailed = false
        self.shot = shot
        identity = (UUID(), UUID(), 0)
        pending = TalkDrawScene.objects(draw, shot: shot, captureID: geometry.captureID)
        watchForStaleScreen()
        return true
    }

    @discardableResult
    func showFrame(_ draw: TalkDraw, token: UUID) -> Bool {
        present(draw, token: token) { draw, shot, captureID in
            TalkDrawScene.objects(draw, shot: shot, captureID: captureID)
        }
    }

    @discardableResult
    func showRoadsterFrame(_ draw: TalkDraw, token: UUID) -> Bool {
        present(draw, token: token) { draw, shot, captureID in
            Self.roadsterCaptionObjects(draw, shot: shot, captureID: captureID)
        }
    }

    /// Caption cards for the Roadster example. Rings, arrows, and ink stay as the talk scene built them.
    private static func roadsterCaptionObjects(_ draw: TalkDraw, shot: ScreenShot, captureID: UUID) -> [Int: [ExplanationObject]] {
        var result = TalkDrawScene.objects(draw, shot: shot, captureID: captureID)
        let chips = RoadsterExplainCards.chips(in: draw, imageWidth: Double(shot.pixelWidth), imageHeight: Double(shot.pixelHeight))
        for chip in chips {
            let id = "td\(chip.markIndex)"
            for key in Array(result.keys) {
                guard var marks = result[key] else { continue }
                let before = marks.count
                marks.removeAll { $0.id == id }
                if marks.count == before { continue }
                if marks.isEmpty {
                    result[key] = nil
                } else {
                    result[key] = marks
                }
            }
            let object = ExplanationObject(
                id: id, space: .capture, captureID: captureID,
                geometry: ExplanationGeometry(kind: .card, size: .init(x: chip.width, y: chip.height, z: 0),
                                              radius: RoadsterExplainCards.cardCornerRadius),
                transform: ExplanationTransform(position: .init(x: chip.x, y: chip.y)),
                style: ExplanationStyle(fill: .clear, stroke: .ink, lineWidth: RoadsterExplainCards.cardLineWidth),
                text: chip.text, accessibleDescription: "Caption card: \(chip.text)")
            result[chip.beat, default: []].append(object)
        }
        return result
    }

    private func present(_ draw: TalkDraw, token: UUID,
                         objects: (TalkDraw, ScreenShot, UUID) -> [Int: [ExplanationObject]]) -> Bool {
        guard token == self.token, let capture, let shot, var identity else { return false }
        hideTask?.cancel()
        hideTask = nil
        let grouped = objects(draw, shot, capture.geometry.captureID)
        shown = grouped.keys.sorted().flatMap { grouped[$0] ?? [] }
        pending = [:]
        identity.revision += 1
        self.identity = identity
        let scene = ExplanationScene(sessionID: identity.session, sceneID: identity.scene, revision: identity.revision,
                                     canvasSize: capture.geometry.imageSize,
                                     captureID: capture.geometry.captureID,
                                     objects: Dictionary(shown.map { ($0.id, $0) }, uniquingKeysWith: { $1 }))
        guard overlay.present(scene: scene, capture: capture, reduceMotion: reduceMotion()) else {
            lastFrameFailed = true
            VoiceLog.log("draw", "pen frame could not be drawn")
            return false
        }
        lastFrameFailed = false
        return true
    }

    func penShouldStop(_ token: UUID) -> Bool {
        (self.token == token && lastFrameFailed) || (self.token == nil && abandoned == token)
    }

    func reveal(sentence: Int, token: UUID) {
        guard token == self.token, let capture, var identity, let marks = pending.removeValue(forKey: sentence) else { return }
        hideTask?.cancel()
        hideTask = nil
        shown += marks
        identity.revision += 1
        self.identity = identity
        let scene = ExplanationScene(sessionID: identity.session, sceneID: identity.scene, revision: identity.revision,
                                     canvasSize: capture.geometry.imageSize,
                                     captureID: capture.geometry.captureID,
                                     objects: Dictionary(shown.map { ($0.id, $0) }, uniquingKeysWith: { $1 }))
        if !overlay.present(scene: scene, capture: capture, reduceMotion: reduceMotion()) {
            VoiceLog.log("draw", "marks could not be drawn")
        }
    }

    func answerFinished(token: UUID) {
        guard capture != nil, token == self.token else { return }
        hideTask?.cancel()
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.autoHideSeconds))
            guard !Task.isCancelled else { return }
            self?.clear()
        }
    }

    private var scrollMonitor: Any?

    func clear() {
        hideTask?.cancel()
        hideTask = nil
        for observer in observers { observer.center.removeObserver(observer.token) }
        observers = []
        if let scrollMonitor {
            NSEvent.removeMonitor(scrollMonitor)
            self.scrollMonitor = nil
        }
        overlay.hide()
        capture = nil
        shot = nil
        abandoned = token
        lastFrameFailed = false
        token = nil
        identity = nil
        pending = [:]
        shown = []
    }

    private func watchForStaleScreen() {
        let workspace = NSWorkspace.shared.notificationCenter
        let names: [(NotificationCenter, Notification.Name)] = [
            (.default, NSApplication.didChangeScreenParametersNotification),
            (workspace, NSWorkspace.didActivateApplicationNotification),
            (workspace, NSWorkspace.activeSpaceDidChangeNotification),
            (workspace, NSWorkspace.willSleepNotification),
            (workspace, NSWorkspace.didWakeNotification),
            (workspace, NSWorkspace.screensDidSleepNotification),
        ]
        observers = names.map { center, name in
            (center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.clear() }
            })
        }
        if scrollMonitor == nil {
            scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] _ in
                MainActor.assumeIsolated { self?.clear() }
            }
        }
    }

    private static func sameFrame(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 1 && abs(a.minY - b.minY) < 1 && abs(a.width - b.width) < 1 && abs(a.height - b.height) < 1
    }
}
