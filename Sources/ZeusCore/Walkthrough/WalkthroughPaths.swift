import CoreGraphics
import Foundation

/// Synthetic walkthroughs for four product paths.
///
/// Each path builds a `WalkthroughMachine` guide from the control ids and frames
/// the surface already uses. A pointer inside a control is guidance. The step
/// advances once when a verified observation arrives. `commandsIssued` stays
/// empty and `liveHostOpened` stays false: this file does not script a player,
/// post a click, or open a window.
public struct WalkthroughControl: Equatable, Sendable {
    public var id: String
    /// The top-bar tab this control teaches. Nil for More and for controls that are not tabs.
    public var tabID: String?
    public var windowID: String
    public var frame: CGRect
    public var action: WalkthroughMachine.UserAction
    public var observation: WalkthroughMachine.Observation
    public var textAlternative: String
    public var needsAccessibility: Bool
    public var captureRevision: Int

    public init(id: String, tabID: String? = nil, windowID: String, frame: CGRect,
                action: WalkthroughMachine.UserAction = .click,
                observation: WalkthroughMachine.Observation = .accessibilityEvent,
                textAlternative: String, needsAccessibility: Bool = false, captureRevision: Int = 1) {
        self.id = id
        self.tabID = tabID
        self.windowID = windowID
        self.frame = frame
        self.action = action
        self.observation = observation
        self.textAlternative = textAlternative
        self.needsAccessibility = needsAccessibility
        self.captureRevision = captureRevision
    }
}

public struct WalkthroughPath: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case topbar, music, whiteboard, heyClicky
    }

    public var kind: Kind
    /// Steps, in order. These are the only controls the machine can complete.
    public var controls: [WalkthroughControl]
    /// Drawn controls that are not steps. A pointer there is a wrong click.
    public var otherControls: [WalkthroughControl]
    public var reduceMotion: Bool
    /// The notch, the Music page, the glass panel, and the HeyClicky overlay are absent from this run.
    public var liveHostAvailable: Bool

    public init(kind: Kind, controls: [WalkthroughControl], otherControls: [WalkthroughControl] = [],
                reduceMotion: Bool, liveHostAvailable: Bool = false) {
        self.kind = kind
        self.controls = controls
        self.otherControls = otherControls
        self.reduceMotion = reduceMotion
        self.liveHostAvailable = liveHostAvailable
    }

    public func guide() -> WalkthroughMachine.Guide {
        let steps = controls.map { control in
            WalkthroughMachine.Step(
                id: control.id,
                instruction: control.textAlternative,
                target: WalkthroughMachine.Target(id: control.id, captureRevision: control.captureRevision, windowID: control.windowID),
                expected: control.action,
                observation: control.observation,
                needsAccessibility: control.needsAccessibility,
                textAlternative: control.textAlternative)
        }
        return WalkthroughMachine.Guide(id: kind.rawValue, steps: steps, reduceMotion: reduceMotion)
    }

    public func control(id: String) -> WalkthroughControl? {
        (controls + otherControls).first { $0.id == id }
    }

    /// Far edges count as inside, matching `HitRect.contains`.
    public static func contains(_ point: CGPoint, in frame: CGRect) -> Bool {
        guard frame.width > 0, frame.height > 0, point.x.isFinite, point.y.isFinite else { return false }
        return point.x >= frame.minX && point.x <= frame.maxX && point.y >= frame.minY && point.y <= frame.maxY
    }
}

/// Home stays first. The ids and help strings match `TopBarTab`. The frames use `GlanceTopBar`.
/// Music is a daily page, so the default row leaves it out. The More circle is always last.
public enum WalkthroughTopBarPath {
    /// Same order as `TopBarLayout.defaultRow`.
    public static let defaultRow = [
        "home", "tiling", "agents", "chat", "notifications", "clipboard", "shelf", "dictation",
        "teleprompter", "insomnia", "polyglot", "recordly", "scribe",
    ]

    public static func standard(reduceMotion: Bool = false, captureRevision: Int = 1) -> WalkthroughPath {
        make(tabIDs: defaultRow, reduceMotion: reduceMotion, captureRevision: captureRevision)
    }

    public static func make(tabIDs: [String], reduceMotion: Bool = false, captureRevision: Int = 1) -> WalkthroughPath {
        var ordered: [String] = []
        var seen = Set<String>()
        for id in tabIDs where titles[id] != nil && seen.insert(id).inserted {
            ordered.append(id)
        }
        if let home = ordered.firstIndex(of: "home") {
            ordered.remove(at: home)
        }
        ordered.insert("home", at: 0)
        ordered = Array(ordered.prefix(GlanceTopBar.maxTabs))
        let controls = frames(tabIDs: ordered, captureRevision: captureRevision) + [more(captureRevision: captureRevision)]
        return WalkthroughPath(kind: .topbar, controls: controls, reduceMotion: reduceMotion)
    }

    private static func frames(tabIDs: [String], captureRevision: Int) -> [WalkthroughControl] {
        var x = GlanceTopBar.tabRowInset + GlanceTopBar.capsuleInset.width
        let y = GlanceTopBar.tabRowTop + GlanceTopBar.capsuleInset.height
        let plain = GlanceTopBar.tabIcon + 2 * GlanceTopBar.tabPadding
        return tabIDs.enumerated().map { index, id in
            let title = titles[id] ?? id
            let width = index == 0 ? GlanceTopBar.selectedPillWidth(title: title) : plain
            let frame = CGRect(x: x, y: y, width: width, height: GlanceTopBar.selectedPill.height)
            x += width + GlanceTopBar.tabSpacing
            return WalkthroughControl(
                id: "topbar.\(id)", tabID: id, windowID: "notch.topbar", frame: frame,
                textAlternative: helpOverride[id] ?? title, captureRevision: captureRevision)
        }
    }

    private static func more(captureRevision: Int) -> WalkthroughControl {
        let x = GlanceTopBar.bodyWidth - GlanceTopBar.rowTrailing - GlanceTopBar.moreSize
        let y = GlanceTopBar.tabRowTop + (GlanceTopBar.tabRowHeight - GlanceTopBar.moreSize) / 2
        let frame = CGRect(x: x, y: y, width: GlanceTopBar.moreSize, height: GlanceTopBar.moreSize)
        return WalkthroughControl(
            id: "topbar.more", windowID: "notch.topbar", frame: frame,
            textAlternative: "More pages on the top bar.", captureRevision: captureRevision)
    }

    /// `TopBarTab.title`.
    private static let titles = [
        "home": "Home", "agents": "Agents", "music": "Music", "calendar": "Calendar", "todo": "To-do",
        "weather": "Weather", "clipboard": "Clipboard", "shelf": "Shelf", "focus": "Focus",
        "dictation": "Murmure", "teleprompter": "Prompter", "chat": "Chat", "today": "Today",
        "notifications": "Alerts", "reminders": "Reminders", "usage": "Usage", "machine": "Machine",
        "insomnia": "Insomnia", "continuity": "Continuity", "waves": "Waves", "tiling": "Tiling",
        "polyglot": "Polyglot", "recordly": "Record", "scribe": "Scribe",
    ]

    /// `TopBarTab.help` where it differs from the title.
    private static let helpOverride = [
        "insomnia": "Insomnia: keep working with the lid closed",
        "continuity": "Continuity: your keyboard and mouse across Macs and PCs (Beamer)",
        "polyglot": "Polyglot: live translated captions",
        "scribe": "Scribe: listens to a meeting and writes your notes",
        "tiling": "Tiling: arrange your windows from the keyboard",
        "machine": "Machine: CPU, memory and battery",
    ]
}

/// Music-page buttons. Identifiers match `MusicControls` and the Music page.
/// Idle draws the same set as `NowPlayingDisplay.visibleControls` with nothing playing.
/// Chrome can pause and open. It cannot skip, so Next is left out.
/// Glyph hits use `max(28, glyph + 16)`, the same frame as `GlyphButton`.
public enum WalkthroughMusicPath {
    public enum Source: String, Equatable, Sendable {
        case idle, music, spotify, chrome
    }

    public static let playPause = "music.playPause"
    public static let next = "music.next"
    public static let previous = "music.previous"
    public static let shuffle = "music.shuffle"
    public static let repeatMode = "music.repeat"
    public static let lyrics = "music.lyrics"
    public static let openPlayer = "music.openPlayer"

    public static func make(source: Source, playing: Bool = false, reduceMotion: Bool = false, captureRevision: Int = 1) -> WalkthroughPath {
        let isPlaying = source != .idle && playing
        let playLabel = isPlaying ? "Pause" : "Play"
        let openLabel = "Open \(openName(source))"
        let drawn = buttons(source: source, playLabel: playLabel, openLabel: openLabel)
        var x = GlanceTopBar.cardInset + albumSide + columnGap
        let y = GlanceTopBar.cardTop + rowDrop
        let controls = drawn.map { button -> WalkthroughControl in
            let side = max(CGFloat(28), button.glyph + 16)
            let frame = CGRect(x: x, y: y, width: side, height: side)
            x += side + buttonGap
            return WalkthroughControl(
                id: button.id, windowID: "notch.music", frame: frame,
                textAlternative: "\(button.label) on the Music page.", captureRevision: captureRevision)
        }
        let stepIDs: Set<String> = [playPause, next, openPlayer]
        return WalkthroughPath(
            kind: .music,
            controls: controls.filter { stepIDs.contains($0.id) },
            otherControls: controls.filter { !stepIDs.contains($0.id) },
            reduceMotion: reduceMotion)
    }

    private static func openName(_ source: Source) -> String {
        switch source {
        case .idle, .music: "Music"
        case .spotify: "Spotify"
        case .chrome: "Chrome"
        }
    }

    private static func buttons(source: Source, playLabel: String, openLabel: String) -> [(id: String, glyph: CGFloat, label: String)] {
        let transport: [(id: String, glyph: CGFloat, label: String)] = [
            (shuffle, 16, "Shuffle"),
            (previous, 16, "Previous"),
            (playPause, 19, playLabel),
            (next, 16, "Next"),
            (repeatMode, 16, "Repeat"),
            (lyrics, 12, "Lyrics"),
            (openPlayer, 12, openLabel),
        ]
        if source == .chrome {
            return transport.filter { $0.id == playPause || $0.id == openPlayer }
        }
        return transport
    }

    /// Album tile on the Music page, then the column gap.
    private static let albumSide: CGFloat = 132
    private static let columnGap: CGFloat = 14
    private static let buttonGap: CGFloat = 8
    /// The transport sits in the page under the title. This offset is the row used by the journey, not a measured screenshot.
    private static let rowDrop: CGFloat = 120
}

/// Pen, ink, and Done. The glass panel is not in this tree, so `liveHostAvailable` stays false.
/// A mark shorter than 4 points stays on the ink step. Empty glass does not become a stroke.
public enum WalkthroughWhiteboardPath {
    public static let penID = "whiteboard.pen"
    public static let inkID = "whiteboard.ink"
    public static let doneID = "whiteboard.done"
    public static let minimumStrokeTravel: Double = 4

    public static func make(reduceMotion: Bool = false, captureRevision: Int = 1) -> WalkthroughPath {
        let pen = WalkthroughControl(
            id: penID, windowID: "whiteboard.glass",
            frame: CGRect(x: 18, y: 82, width: 36, height: 36),
            textAlternative: "Choose the pen.", captureRevision: captureRevision)
        let ink = WalkthroughControl(
            id: inkID, windowID: "whiteboard.glass",
            frame: CGRect(x: 64, y: 82, width: 700, height: 200),
            observation: .resultingState,
            textAlternative: "Draw on the glass. A short click does not count.",
            captureRevision: captureRevision)
        let done = WalkthroughControl(
            id: doneID, windowID: "whiteboard.glass",
            frame: CGRect(x: 780, y: 82, width: 72, height: 36),
            textAlternative: "Tap Done.", captureRevision: captureRevision)
        return WalkthroughPath(kind: .whiteboard, controls: [pen, ink, done], reduceMotion: reduceMotion)
    }
}

/// Two rings, Share then Copy. An inside click moves `ringIndex` the way a guide ring moves,
/// and the walkthrough receipt stays empty until a verified observation.
/// `PointerGuidePlan` stays in the pointing module. This path uses the same inside-edge rule.
public enum WalkthroughHeyClickyPath {
    public static let shareID = "heyclicky.share"
    public static let copyID = "heyclicky.copy"

    public static func make(reduceMotion: Bool = false, captureRevision: Int = 1) -> WalkthroughPath {
        let share = WalkthroughControl(
            id: shareID, windowID: "heyclicky.overlay",
            frame: CGRect(x: 880, y: 36, width: 88, height: 32),
            textAlternative: "Click Share.", needsAccessibility: true, captureRevision: captureRevision)
        let copy = WalkthroughControl(
            id: copyID, windowID: "heyclicky.overlay",
            frame: CGRect(x: 880, y: 84, width: 88, height: 32),
            textAlternative: "Click Copy.", needsAccessibility: true, captureRevision: captureRevision)
        return WalkthroughPath(kind: .heyClicky, controls: [share, copy], reduceMotion: reduceMotion)
    }
}

public struct WalkthroughPathJourney: Equatable, Sendable {
    public let path: WalkthroughPath
    public private(set) var state: WalkthroughMachine.State
    /// Inside-ring clicks on the HeyClicky path. Other paths leave this at zero.
    public private(set) var ringIndex: Int
    public private(set) var commandsIssued: [String]
    public private(set) var liveHostOpened: Bool
    public private(set) var lastEffects: [WalkthroughMachine.Effect]

    public static func start(_ path: WalkthroughPath) -> WalkthroughPathJourney {
        let reduced = WalkthroughMachine.reduce(WalkthroughMachine.State(guide: path.guide()), .start)
        return WalkthroughPathJourney(
            path: path, state: reduced.state, ringIndex: 0, commandsIssued: [],
            liveHostOpened: false, lastEffects: reduced.effects)
    }

    @discardableResult
    public mutating func pointer(at point: CGPoint) -> [WalkthroughMachine.Effect] {
        guard acceptingPointer, let step = state.current, let frame = path.control(id: step.id)?.frame else { return [] }
        if state.phase == .guiding, path.kind == .heyClicky, let ring = currentRing,
           WalkthroughPath.contains(point, in: ring.frame), ringIndex < path.controls.count {
            ringIndex += 1
        }
        if WalkthroughPath.contains(point, in: frame) {
            return apply(.pointerGuess(revision: state.revision))
        }
        if let other = hitID(at: point), other != step.id {
            return apply(.wrongAction(.click, revision: state.revision))
        }
        return []
    }

    /// `revision` nil uses the current step. A caller that kept an older revision cannot move the next step.
    @discardableResult
    public mutating func verified(method: WalkthroughMachine.Observation = .accessibilityEvent,
                                  travel: Double = 0, revision: Int? = nil) -> [WalkthroughMachine.Effect] {
        guard let step = state.current, let target = step.target else { return [] }
        if step.id == WalkthroughWhiteboardPath.inkID {
            let longEnough = travel.isFinite && travel >= WalkthroughWhiteboardPath.minimumStrokeTravel
            guard longEnough, method == .resultingState else {
                let effects: [WalkthroughMachine.Effect] = [.blocked(
                    "A stroke needs a mark of at least \(Int(WalkthroughWhiteboardPath.minimumStrokeTravel)) points. A click was not observed.")]
                lastEffects = effects
                return effects
            }
        }
        return apply(.verified(action: step.expected, targetID: target.id, captureRevision: target.captureRevision,
                               method: method, revision: revision ?? state.revision, displayID: target.displayID))
    }

    @discardableResult
    public mutating func reground(captureRevision: Int, windowID: String? = nil) -> [WalkthroughMachine.Effect] {
        guard let target = state.current?.target else { return [] }
        return apply(.regrounded(targetID: target.id, captureRevision: captureRevision,
                                 windowID: windowID ?? target.windowID, revision: state.revision))
    }

    @discardableResult
    public mutating func arm(_ automation: WalkthroughMachine.AutomationPath, scoped: Bool) -> [WalkthroughMachine.Effect] {
        apply(.authorizeScoped(automation, scoped: scoped))
    }

    /// Records the machine's decision. A `performAutomation` effect is not executed.
    @discardableResult
    public mutating func revalidate(captureRevision: Int) -> [WalkthroughMachine.Effect] {
        guard let target = state.current?.target else { return [] }
        return apply(.revalidateAutomation(targetID: target.id, captureRevision: captureRevision, revision: state.revision))
    }

    private var acceptingPointer: Bool {
        switch state.phase {
        case .guiding, .awaitingConfirmation, .recovering: true
        default: false
        }
    }

    private var currentRing: WalkthroughControl? {
        path.controls.indices.contains(ringIndex) ? path.controls[ringIndex] : nil
    }

    private func hitID(at point: CGPoint) -> String? {
        (path.controls + path.otherControls).first { WalkthroughPath.contains(point, in: $0.frame) }?.id
    }

    private mutating func apply(_ event: WalkthroughMachine.Event) -> [WalkthroughMachine.Effect] {
        let result = WalkthroughMachine.reduce(state, event)
        state = result.state
        lastEffects = result.effects
        return result.effects
    }
}
