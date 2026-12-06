import Foundation

/// Guides for the top bar, Music, the whiteboard marks, and the boards beside them.
///
/// Each guide tells a person what to look at. It does not play, skip, seek, erase,
/// capture, paste, or change a setting. Soft Digests and Zeus Desk (#754) are not surfaces.
/// A passing portable test is not a Mac human-qa run and is not tip-exact acceptance.
public enum SurfaceWalkthroughs {
    /// The capture revision stored on a guide. The host replaces it when the live window changes.
    public static let captureRevision = 1

    public enum Surface: String, CaseIterable, Equatable, Sendable {
        case topBar = "top-bar"
        case music
        case whiteboard
        case today
        case stickies
        case clipboard
    }

    public enum BuildFault: Equatable, Error, Sendable {
        case held(String)
        case unknownControl(String)
        case wrongSurface(String, Surface)
        case handsOffClick(String)
    }

    public struct Control: Equatable, Sendable {
        public var id: String
        public var surface: Surface
        public var windowID: String
        public var instruction: String
        public var textAlternative: String
        public var expected: WalkthroughMachine.UserAction
        public var observation: WalkthroughMachine.Observation
        public var success: WalkthroughMachine.SuccessCondition
        /// A click would play, skip, seek, erase, capture, paste, clear, or change a setting.
        public var handsOff: Bool
    }

    private static let notch = "notch"
    private static let overlay = "annotation-overlay"
    private static let talk = "talk"

    /// Names that must not become a step. #754 stays held. Soft Digests stay void.
    private static let heldIDs: Set<String> = [
        "soft-digest", "soft digest", "soft digests", "softdigests",
        "754", "#754", "zeus-desk", "zeus desk",
        "whiteboard.capture", "whiteboard.screenshot", "whiteboard.erase",
        "music.playpause", "music.seek",
        "clipboard.paste", "clipboard.clear",
        "stickies.delete", "today.add",
        "capture", "screenshot", "erase", "playpause", "paste",
    ]

    public static let controls: [Control] = [
        Control(id: "notch.open", surface: .topBar, windowID: notch,
                instruction: "Move the pointer to the top of the screen until the bar opens.",
                textAlternative: "The top bar opens when the pointer reaches the top of the screen.",
                expected: .hover, observation: .resultingState, success: .verifiedObservation, handsOff: false),
        Control(id: "notch.tab.home", surface: .topBar, windowID: notch,
                instruction: "Look at Home. It stays the first tab.",
                textAlternative: "Home is the first tab in the top bar. This step does not move it.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),
        Control(id: "notch.more", surface: .topBar, windowID: notch,
                instruction: "Find More. Leave it closed.",
                textAlternative: "More is the menu at the end of the top bar. This step does not open it.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),
        Control(id: "notch.position", surface: .topBar, windowID: notch,
                instruction: "Confirm this is the bar that just opened. Leave the position slider alone.",
                textAlternative: "The open bar is the one from this step. Its position is not changed.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),

        Control(id: "notch.tab.music", surface: .music, windowID: notch,
                instruction: "Open the Music tab.",
                textAlternative: "Music is the tab with the note. Opening it does not start playback.",
                expected: .click, observation: .accessibilityEvent, success: .verifiedObservation, handsOff: false),
        Control(id: "music.play", surface: .music, windowID: notch,
                instruction: "Read the play button. Do not press it.",
                textAlternative: "The center music button says Play or Pause. This step does not press it.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),
        Control(id: "music.skip", surface: .music, windowID: notch,
                instruction: "Read the skip buttons. Do not skip.",
                textAlternative: "Skip may show next, previous, both, or neither. This step does not skip.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),
        Control(id: "music.scrub", surface: .music, windowID: notch,
                instruction: "Look at the progress line. Do not drag it.",
                textAlternative: "The progress line shows how far the track has played. A look does not seek.",
                expected: .hover, observation: .resultingState, success: .verifiedObservation, handsOff: false),
        Control(id: "music.output", surface: .music, windowID: notch,
                instruction: "Look at the output menu. Do not change the device.",
                textAlternative: "The output menu names where sound plays. This step does not change it.",
                expected: .hover, observation: .resultingState, success: .verifiedObservation, handsOff: false),

        Control(id: "whiteboard.ring", surface: .whiteboard, windowID: overlay,
                instruction: "Confirm the ring is on the whiteboard.",
                textAlternative: "A ring is visible on the annotation overlay. Nothing is captured.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),
        Control(id: "whiteboard.arrow", surface: .whiteboard, windowID: overlay,
                instruction: "Confirm the arrow is on the whiteboard.",
                textAlternative: "An arrow is visible on the annotation overlay. Nothing is captured.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),
        Control(id: "whiteboard.ink", surface: .whiteboard, windowID: overlay,
                instruction: "Confirm the ink is on the whiteboard.",
                textAlternative: "Ink is visible on the annotation overlay. Nothing is captured or erased.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),
        Control(id: "whiteboard.card", surface: .whiteboard, windowID: overlay,
                instruction: "Confirm the card is on the whiteboard.",
                textAlternative: "A card is visible on the annotation overlay. Nothing is captured.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),

        Control(id: "notch.tab.today", surface: .today, windowID: notch,
                instruction: "Open Today.",
                textAlternative: "Today is the tab for the brief. Opening it does not add a to-do.",
                expected: .click, observation: .accessibilityEvent, success: .verifiedObservation, handsOff: false),
        Control(id: "today.card", surface: .today, windowID: notch,
                instruction: "Read the Today card.",
                textAlternative: "The Today card shows the calendar line and the to-do line. This step does not add either.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),

        Control(id: "stickies.card", surface: .stickies, windowID: talk,
                instruction: "Read how many stickies are saved.",
                textAlternative: "The stickies card says how many are saved and how many sit on a screen edge. This step does not open or delete a note.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),

        Control(id: "notch.tab.clipboard", surface: .clipboard, windowID: notch,
                instruction: "Open Clipboard.",
                textAlternative: "Clipboard is the tab for copied items. Opening it does not paste.",
                expected: .click, observation: .accessibilityEvent, success: .verifiedObservation, handsOff: false),
        Control(id: "clipboard.list", surface: .clipboard, windowID: notch,
                instruction: "Read the clipboard list.",
                textAlternative: "The clipboard list shows copied items. This step does not paste or clear them.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),
    ]

    /// The guide for one surface. Nil when the catalog itself is inconsistent.
    public static func guide(_ surface: Surface, reduceMotion: Bool = false) -> WalkthroughMachine.Guide? {
        var steps: [WalkthroughMachine.Step] = []
        for control in controls where control.surface == surface {
            guard case .success(let built) = step(surface: surface, controlID: control.id) else { return nil }
            steps.append(built)
        }
        guard !steps.isEmpty, steps.count <= WalkthroughMachine.maxSteps else { return nil }
        return WalkthroughMachine.Guide(id: surface.rawValue, steps: steps, reduceMotion: reduceMotion)
    }

    /// One step on its own surface. A click on a hands-off control is refused.
    public static func step(surface: Surface, controlID: String,
                            expected: WalkthroughMachine.UserAction? = nil) -> Result<WalkthroughMachine.Step, BuildFault> {
        if let held = heldFault(controlID) { return .failure(held) }
        guard let control = controls.first(where: { $0.id == controlID }) else {
            return .failure(.unknownControl(controlID))
        }
        guard control.surface == surface else { return .failure(.wrongSurface(controlID, surface)) }
        let action = expected ?? control.expected
        if control.handsOff && action == .click { return .failure(.handsOffClick(controlID)) }
        return .success(WalkthroughMachine.Step(
            id: control.id, instruction: control.instruction,
            target: WalkthroughMachine.Target(id: control.id, captureRevision: captureRevision, windowID: control.windowID),
            expected: action, observation: control.observation, success: control.success,
            needsAccessibility: false, textAlternative: control.textAlternative, allowsAutomation: false))
    }

    /// Held names, including Soft Digests and #754, never become a control.
    public static func heldFault(_ name: String) -> BuildFault? {
        let folded = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard heldIDs.contains(folded) else { return nil }
        return .held(name)
    }
}
