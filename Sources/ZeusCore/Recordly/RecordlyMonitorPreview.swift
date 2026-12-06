import CoreGraphics
import Foundation

/// What one click on a monitor does in the Record top bar, and where its preview frame sits.
///
/// A single click selects that display when choosing is allowed, and shows its local screen still.
/// A double click is not this rule (the general source rule still applies). Nothing is captured here.
/// The stage frame comes from the display rect and does not wait for Screen Recording. The page asks
/// the controller for pixels only after Screen Recording is already granted.
public enum RecordlyMonitorPreview {
    public struct Show: Equatable, Sendable {
        public var displayID: UInt32
        /// True when the click may change the selection and must refresh the still.
        public var refreshStill: Bool

        public init(displayID: UInt32, refreshStill: Bool) {
            self.displayID = displayID
            self.refreshStill = refreshStill
        }
    }

    public enum Decision: Equatable, Sendable {
        /// Not a single monitor click. The caller keeps its general rule.
        case pass
        /// A single click that must not select or open (another source is locked in).
        case blocked
        /// Show this display's local still.
        case show(Show)
    }

    /// `count` is the click count. One click on a monitor shows that display. Any other count passes.
    public static func decide(displayID: UInt32, count: Int, canChoose: Bool, isSelected: Bool) -> Decision {
        guard count == 1 else { return .pass }
        guard canChoose || isSelected else { return .blocked }
        return .show(Show(displayID: displayID, refreshStill: canChoose))
    }

    /// The preview stage's frame for one display. A finite screen rect is enough, including one
    /// whose origin is left of the main display. Pixels are a separate flag: they need a still
    /// that was already granted. This does not capture and does not preflight Screen Recording.
    public struct StagePresentation: Equatable, Sendable {
        public var rect: CGRect
        /// True when the frame comes from the display rect. Screen Recording is not required.
        public var frameReady: Bool
        /// Pixels are shown only when a still already exists and Screen Recording is already granted.
        public var showsPixels: Bool

        public init(rect: CGRect, frameReady: Bool, showsPixels: Bool) {
            self.rect = rect
            self.frameReady = frameReady
            self.showsPixels = showsPixels
        }
    }

    public static func stagePresentation(
        displayFrame: CGRect, stageSize: CGSize, screenRecordingGranted: Bool, hasStill: Bool
    ) -> StagePresentation? {
        guard finiteRect(displayFrame),
              let rect = letterboxedStage(content: displayFrame.size, in: stageSize) else { return nil }
        return StagePresentation(rect: rect, frameReady: true, showsPixels: screenRecordingGranted && hasStill)
    }

    /// The display's aspect, centred in the stage. The display origin is not part of the fit:
    /// a screen to the left of the main display uses the same letterbox as one at the origin.
    public static func letterboxedStage(content: CGSize, in stage: CGSize) -> CGRect? {
        guard content.width.isFinite, content.height.isFinite, content.width > 0, content.height > 0,
              stage.width.isFinite, stage.height.isFinite, stage.width > 0, stage.height > 0 else { return nil }
        let scale = min(stage.width / content.width, stage.height / content.height)
        let width = content.width * scale
        let height = content.height * scale
        return CGRect(x: (stage.width - width) / 2, y: (stage.height - height) / 2, width: width, height: height)
    }

    private static func finiteRect(_ rect: CGRect) -> Bool {
        rect.origin.x.isFinite && rect.origin.y.isFinite
            && rect.width.isFinite && rect.height.isFinite
            && rect.width > 0 && rect.height > 0
    }
}
