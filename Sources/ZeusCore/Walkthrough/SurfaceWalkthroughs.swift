import Foundation

/// Guides for the top bar, Music, the whiteboard marks, and HeyClicky.
///
/// Each guide tells a person what to look at. It does not play, skip, seek, erase,
/// capture, paste, type, accept a pointing card, or change a setting. Soft Digests
/// and Zeus Desk (#754) are not surfaces.
///
/// Window ids here are catalog names for the machine. They were not read from a live window.
/// Control ids that match a view are `notch.tab.home`, `notch.more`, `notch.tab.music`,
/// `music.playPause`, `music.previous`, `music.next`, `music.scrub`, and `music.output`.
/// `notch.open`, `notch.position`, the whiteboard ids, and the HeyClicky ids are catalog names.
/// The password-field and window-moved lines are the notices in `PointingController`.
/// The Screen Recording line is a shorter form of that notice and does not request permission.
/// This file does not call `PointingController`.
///
/// A finished guide in a test means the test supplied each expected look or confirmation.
/// That is not a Mac human-qa run, not a measured click, and not tip-exact acceptance.
public enum SurfaceWalkthroughs {
    /// The capture revision stored on a guide. The host replaces it when the live window changes.
    public static let captureRevision = 1

    public enum Surface: String, CaseIterable, Equatable, Sendable {
        case topBar = "top-bar"
        case music
        case whiteboard
        case heyClicky = "heyclicky"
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
        /// A click would play, skip, seek, erase, capture, paste, type, accept, or change a setting.
        public var handsOff: Bool
    }

    private static let notch = "notch"
    private static let overlay = "annotation-overlay"
    private static let pointing = "pointing-overlay"

    /// Names that must not become a step. #754 stays held. Soft Digests stay void.
    private static let heldIDs: Set<String> = [
        "soft-digest", "soft digest", "soft digests", "softdigests", "softdigest",
        "754", "#754", "zeus-desk", "zeus desk",
        "whiteboard.capture", "whiteboard.screenshot", "whiteboard.erase",
        "music.seek", "music.command.playpause",
        "heyclicky.capture", "heyclicky.accept", "heyclicky.type", "heyclicky.click",
        "pointing.capture",
        "capture", "screenshot", "erase", "playpause", "paste",
    ]

    public static let controls: [Control] = [
        Control(id: "notch.open", surface: .topBar, windowID: notch,
                instruction: "Move the pointer to the top of the screen until the bar opens.",
                textAlternative: "The top bar opens when the pointer reaches the top of the screen.",
                expected: .hover, observation: .resultingState, success: .verifiedObservation, handsOff: true),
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
        Control(id: "music.playPause", surface: .music, windowID: notch,
                instruction: "Read the play button. Do not press it.",
                textAlternative: "The center music button says Play or Pause. This step does not press it.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),
        Control(id: "music.previous", surface: .music, windowID: notch,
                instruction: "Read Previous. Do not press it.",
                textAlternative: "Previous is on the Music row when the source can go back. This step does not press it.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),
        Control(id: "music.next", surface: .music, windowID: notch,
                instruction: "Read Next. Do not press it.",
                textAlternative: "Next is on the Music row when the source can skip ahead. This step does not press it.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),
        Control(id: "music.scrub", surface: .music, windowID: notch,
                instruction: "Look at the progress line. Do not drag it.",
                textAlternative: "The progress line shows how far the track has played. A look does not seek.",
                expected: .hover, observation: .resultingState, success: .verifiedObservation, handsOff: true),
        Control(id: "music.output", surface: .music, windowID: notch,
                instruction: "Look at the output menu. Do not change the device.",
                textAlternative: "The output menu names where sound plays. This step does not change it.",
                expected: .hover, observation: .resultingState, success: .verifiedObservation, handsOff: true),

        Control(id: "whiteboard.ring", surface: .whiteboard, windowID: overlay,
                instruction: "Confirm the ring is on the whiteboard.",
                textAlternative: "A ring is a mark on the annotation overlay. This step does not capture the screen.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),
        Control(id: "whiteboard.arrow", surface: .whiteboard, windowID: overlay,
                instruction: "Confirm the arrow is on the whiteboard.",
                textAlternative: "An arrow is a mark on the annotation overlay. This step does not capture the screen.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),
        Control(id: "whiteboard.ink", surface: .whiteboard, windowID: overlay,
                instruction: "Confirm the ink is on the whiteboard.",
                textAlternative: "Ink is a mark on the annotation overlay. This step does not capture or erase it.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),
        Control(id: "whiteboard.card", surface: .whiteboard, windowID: overlay,
                instruction: "Confirm the card is on the whiteboard.",
                textAlternative: "A card is a mark on the annotation overlay. This step does not capture the screen.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),

        Control(id: "heyclicky.ring", surface: .heyClicky, windowID: pointing,
                instruction: "Look at the pointing ring. Do not click the control under it.",
                textAlternative: "The ring is guidance on the pointing overlay. A look does not click the app underneath.",
                expected: .hover, observation: .resultingState, success: .verifiedObservation, handsOff: true),
        Control(id: "heyclicky.next", surface: .heyClicky, windowID: pointing,
                instruction: "Read the dashed ring for the next pointing step. Do not click it.",
                textAlternative: "A dashed ring marks the next pointing step. This step does not click it.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),
        Control(id: "heyclicky.card", surface: .heyClicky, windowID: pointing,
                instruction: "Read the confirmation card. Do not accept it.",
                textAlternative: "The confirmation card names the action. This step does not accept it, so nothing is written or inserted.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),
        Control(id: "heyclicky.secure", surface: .heyClicky, windowID: pointing,
                instruction: "Confirm a password field is refused. Do not type.",
                textAlternative: "That is a password field, so I won't look at it or act on it.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),
        Control(id: "heyclicky.moved", surface: .heyClicky, windowID: pointing,
                instruction: "Confirm a moved window hides the marks. Do not recapture.",
                textAlternative: "The window moved. Hold the keys and ask again. This step does not capture the screen.",
                expected: .confirm, observation: .unavailable, success: .userConfirmation, handsOff: true),
        Control(id: "heyclicky.permission", surface: .heyClicky, windowID: pointing,
                instruction: "Confirm Screen Recording stays as it is. Do not turn it on.",
                textAlternative: "Pointing does not ask for Screen Recording. Without it, the turn says to turn it on and still works from what is under the pointer.",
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
