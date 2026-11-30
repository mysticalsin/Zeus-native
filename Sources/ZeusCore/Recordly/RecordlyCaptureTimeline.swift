import Foundation

/// ScreenCaptureKit timestamps use the host clock, not a zero-based movie timeline.
/// The first usable video frame establishes the origin for both the writer and cursor log.
public struct RecordlyCaptureTimeline: Sendable {
    public enum Admission: Equatable, Sendable {
        case drop
        case startSession
        case append
    }

    public private(set) var origin: Double?

    public init() {}

    /// Call only for an input that is ready and, for video, a complete frame.
    /// Audio arriving before the first video frame cannot establish a movie's origin.
    public mutating func admit(presentationTime: Double, isVideo: Bool) -> Admission {
        guard presentationTime.isFinite, presentationTime >= 0 else { return .drop }
        if let origin { return presentationTime >= origin ? .append : .drop }
        guard isVideo else { return .drop }
        origin = presentationTime
        return .startSession
    }

    /// Cursor events share the sample clock; wall-clock adjustments cannot move them in the movie.
    public func elapsed(at hostTime: Double) -> Double? {
        guard let origin, hostTime.isFinite, hostTime >= origin else { return nil }
        return hostTime - origin
    }

    /// Words for a sample the timeline already judged. The host time is not an argument.
    /// A drop before the movie opens stays quiet.
    public func captureReadout(admission: Admission, note: String = "") -> String {
        RecordlyCaptureReadout.title(hasOrigin: origin != nil, admission: admission, note: note)
    }
}

/// Words for a sample the timeline already judged.
///
/// A drop before the movie opens stays quiet. The first video frame speaks first, then a
/// later sample on that clock, then a sample that falls before the origin. The host time
/// is not an argument. A note is trimmed to space, tab, newline, carriage return, and
/// U+00A0. U+200B, U+000B, and U+3000 stay.
public enum RecordlyCaptureReadout {
    /// Space, tab, newline, carriage return, and no-break space.
    /// A zero-width space, a vertical tab, and an ideographic space stay.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a note is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedNote(_ raw: String) -> String {
        let scalars = raw.unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, blankScalars.contains(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if blankScalars.contains(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }

    /// Empty when the drop never opened a movie. Otherwise the judgment, then the trimmed note when it is not empty.
    public static func title(hasOrigin: Bool, admission: RecordlyCaptureTimeline.Admission, note: String) -> String {
        let head: String
        switch admission {
        case .startSession:
            head = "Started"
        case .append:
            head = "Frame"
        case .drop:
            guard hasOrigin else { return "" }
            head = "Dropped"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
