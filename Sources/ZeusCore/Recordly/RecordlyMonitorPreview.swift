import Foundation

/// What one click on a Record monitor does, and whether the stage shows that screen or the diagram.
///
/// A single click on a display tile, a display chip, or the Display control selects that screen
/// when choosing is allowed. The stage fills with a local still only when Screen Recording is
/// already granted. This type never captures, prompts, or reads a display.
public enum RecordlyMonitorPreview {
    public enum Place: Equatable, Sendable {
        case tile(UInt32)
        case chip(UInt32)
        case monitorIcon
    }

    public enum Effect: Equatable, Sendable {
        /// Not a single monitor click. The caller keeps its own rule.
        case pass
        /// A single click that must not select or refresh (another source is locked in).
        case blocked
        /// Select `displayID` when `select` is true. Fill the stage when `refreshStill` is true.
        case show(displayID: UInt32, select: Bool, refreshStill: Bool)
        /// The Display control asked again for the screen that is already selected.
        case refreshSelected(refreshStill: Bool)
    }

    public enum Stage: Equatable, Sendable {
        case diagram
        case still
    }

    /// `count` is the click count. One click on a monitor is this rule. Any other count passes.
    public static func decide(
        place: Place, count: Int, canChoose: Bool, isSelected: Bool, screenRecordingGranted: Bool
    ) -> Effect {
        guard count == 1 else { return .pass }
        switch place {
        case .tile(let id), .chip(let id):
            guard canChoose || isSelected else { return .blocked }
            return .show(displayID: id, select: canChoose, refreshStill: screenRecordingGranted)
        case .monitorIcon:
            guard isSelected else { return .blocked }
            return .refreshSelected(refreshStill: screenRecordingGranted)
        }
    }

    /// Sources puts the diagram back. A still is shown only after a granted refresh.
    public static func stage(refreshStill: Bool, sourcesPressed: Bool) -> Stage {
        if sourcesPressed || !refreshStill { return .diagram }
        return .still
    }
}
