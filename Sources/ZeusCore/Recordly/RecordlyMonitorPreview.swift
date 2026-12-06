import CoreGraphics
import Foundation

/// What one click on a monitor does in the Record top bar.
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

    /// The preview stage's frame for one display. A finite screen rect is enough.
    /// Pixels are a separate flag: they need a still that was already granted. This does not capture.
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
        guard GuidanceGeometry.rect(displayFrame),
              let rect = GuidanceCoordinates.letterboxedStage(content: displayFrame.size, in: stageSize) else { return nil }
        return StagePresentation(rect: rect, frameReady: true, showsPixels: screenRecordingGranted && hasStill)
    }
}
