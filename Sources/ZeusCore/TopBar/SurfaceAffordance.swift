import Foundation

/// Selection, playhead, and record affordances for the Music and Record pages.
///
/// They follow the top-bar rule already used by a selected toggle: a filled capsule and a rim,
/// plus a spoken value. Colour alone is not the state. A line that can be dragged shows its
/// playhead before the drag. Recording red is the live stop square only.
/// This type does not seek, start a recording, or draw a view.
public enum SurfaceAffordance {
    /// White over the panel. The same strength as the top-bar on capsule.
    public static let fillOpacity = 0.30
    /// The rim, stronger than the fill so the edge reads against the panel.
    public static let strokeOpacity = 0.50

    public static func fill(selected: Bool) -> Double { selected ? fillOpacity : 0 }
    public static func stroke(selected: Bool) -> Double { selected ? strokeOpacity : 0 }

    /// What VoiceOver says for a plain selected or unselected control.
    public static func spoken(_ selected: Bool) -> String { selected ? "on" : "off" }

    /// A selected row carries a check. An unselected row does not.
    public static func showsCheck(selected: Bool) -> Bool { selected }
}

/// The music progress line. A seekable line always shows a playhead, so the control is visible
/// before a drag. A passive line is a thin bar with no knob. The knob stays inside the line.
public enum PlayheadAffordance {
    public static let restingBar: Double = 3
    public static let seekableBar: Double = 5
    public static let knob: Double = 11

    public static func showsKnob(seekable: Bool) -> Bool { seekable }

    public static func barHeight(seekable: Bool) -> Double {
        seekable ? seekableBar : restingBar
    }

    /// Leading edge of the knob. A missing or non-finite line sits at the start.
    public static func knobOrigin(fraction: Double, width: Double) -> Double {
        guard width.isFinite, width > 0, fraction.isFinite else { return 0 }
        let shown = min(max(fraction, 0), 1)
        let origin = width * shown - knob / 2
        return min(max(origin, 0), max(0, width - knob))
    }
}

/// The Record control's word and glyph. Red is allowed only while a recording is running.
public enum RecordAffordance {
    public enum Phase: String, Equatable, Sendable {
        case idle, countdown, starting, recording, stopping
    }

    public enum Glyph: String, Equatable, Sendable {
        case recordDot, cancel, stopSquare, quietSquare
    }

    public static func glyph(_ phase: Phase) -> Glyph {
        switch phase {
        case .idle, .starting: .recordDot
        case .countdown: .cancel
        case .recording: .stopSquare
        case .stopping: .quietSquare
        }
    }

    /// Recording red is the live stop square. Countdown, starting, and saving stay quiet.
    public static func usesRecordingRed(_ phase: Phase) -> Bool { phase == .recording }

    /// A selected option never borrows recording red. Selection is the top-bar capsule.
    public static func chipUsesRecordingRed(selected: Bool) -> Bool {
        _ = selected
        return false
    }

    public static func headline(_ phase: Phase, remaining: Int) -> String {
        switch phase {
        case .idle: "Record"
        case .countdown: "Starting in \(min(3, max(1, remaining)))"
        case .starting: "Starting"
        case .recording: "Stop"
        case .stopping: "Saving"
        }
    }

    public static func enabled(_ phase: Phase, canRecord: Bool) -> Bool {
        switch phase {
        case .idle: canRecord
        case .countdown, .starting, .recording: true
        case .stopping: false
        }
    }
}
