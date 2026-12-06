import Foundation

/// Spoken names for marks the live overlay is actually drawing.
///
/// This is not a walkthrough. It does not advance a step, invent a click receipt,
/// or perform a scroll, hover, or click. A hidden mark is omitted. An empty drawing
/// says nothing, including when Reduce Motion is on.
public enum LiveMarkAccessibility {
    /// The overlay may name a mark. It never performs the user's action.
    public static let performsUserAction = false

    /// Cards, labels, arrows, and other drawn marks, then a few shape names.
    /// Repeated wording is spoken once. Reduce Motion adds one "Shown at once." prefix.
    public static func announcement(_ marks: [VisualDrawMark], reduceMotion: Bool = false) -> String {
        let ordered = marks.enumerated().sorted { left, right in
            let rankLeft = rank(left.element)
            let rankRight = rank(right.element)
            if rankLeft != rankRight { return rankLeft < rankRight }
            return left.offset < right.offset
        }.map(\.element)

        var primary: [String] = []
        var shapes: [String] = []
        var seen: Set<String> = []
        for mark in ordered where mark.reveal > 0 {
            let line = sentence(mark)
            guard !line.isEmpty else { continue }
            guard seen.insert(folded(line)).inserted else { continue }
            if mark.kind == .primitive {
                shapes.append(line)
            } else {
                primary.append(line)
            }
        }

        let primaryCap = 16
        let shapeCap = 4
        var lines = Array(primary.prefix(primaryCap))
        let extraPrimary = primary.count - lines.count
        let keptShapes = Array(shapes.prefix(shapeCap))
        lines.append(contentsOf: keptShapes)
        let extraShapes = shapes.count - keptShapes.count
        if extraPrimary > 0 {
            lines.append("\(extraPrimary) more marks are on screen.")
        }
        if extraShapes > 0 {
            lines.append("\(extraShapes) more shapes are on screen.")
        }
        guard !lines.isEmpty else { return "" }
        let body = lines.joined(separator: " ")
        guard reduceMotion else { return body }
        return "Shown at once. " + body
    }

    /// The scene the overlay is drawing. Objects the renderer hides stay unspoken.
    public static func announcement(scene: ExplanationScene, reduceMotion: Bool = false,
                                    assets: [String: VisualAssetRecord] = [:]) -> String {
        announcement(VisualPrimitiveRenderer.render(scene, reduceMotion: reduceMotion, assets: assets).marks,
                     reduceMotion: reduceMotion)
    }

    /// Pins keep the labels they already have. A pointing ring or an ink stroke is named.
    /// The label is the accessibility name. The announcement is what is posted once per change.
    /// Nothing on screen yields empty strings, so a blank full-screen panel is not an element.
    public static func screenMarks(pins: [String], pointerRing: Bool = false, inkStroke: Bool = false,
                                   reduceMotion: Bool = false) -> LiveOverlayWords {
        let kept = pins.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        var labelParts = kept
        var spokenParts = kept
        if pointerRing {
            labelParts.append("Pointing ring")
            spokenParts.append("Pointing ring")
        }
        if inkStroke {
            labelParts.append("Ink on the screen")
            spokenParts.append("Ink on the screen")
        }
        guard !labelParts.isEmpty else { return LiveOverlayWords(label: "", announcement: "") }
        let label = labelParts.joined(separator: ", ")
        var announcement = spokenParts.joined(separator: ". ")
        if reduceMotion {
            announcement = "Shown at once. " + announcement
        }
        return LiveOverlayWords(label: label, announcement: announcement)
    }

    private static func rank(_ mark: VisualDrawMark) -> Int {
        switch mark.kind {
        case .card, .callout, .chart, .photo: return 0
        case .pill, .arrow, .ring, .highlight, .frame: return 1
        case .path, .underline, .connector, .point: return 2
        case .primitive: return 3
        }
    }

    private static func sentence(_ mark: VisualDrawMark) -> String {
        var parts: [String] = []
        let description = finish(mark.accessibleDescription)
        if !description.isEmpty { parts.append(description) }
        if let text = mark.text {
            let spoken = finish(text)
            if !spoken.isEmpty, !mentions(parts.joined(separator: " "), spoken) {
                parts.append(spoken)
            }
        }
        if let rejected = mark.chartRejected {
            let spoken = finish(rejected)
            let soFar = parts.joined(separator: " ")
            if !spoken.isEmpty, mark.kind == .chart, !mentions(soFar, "chart refused") {
                parts.append(mentions(soFar, spoken) ? "Chart refused." : "Chart refused. \(spoken)")
            } else if !spoken.isEmpty, !mentions(soFar, spoken) {
                parts.append(spoken)
            }
        } else if mark.flatFallback, mark.kind != .photo {
            parts.append("Drawn flat.")
        }
        if let guidance = mark.guidance, VisualGuidance(rawValue: guidance) != nil {
            let note = "Guidance only. The \(guidance) is not performed."
            if !mentions(parts.joined(separator: " "), note) {
                parts.append(note)
            }
        }
        if mark.performsAction {
            let note = "The action was not performed."
            if !mentions(parts.joined(separator: " "), note) {
                parts.append(note)
            }
        }
        return parts.joined(separator: " ")
    }

    private static func finish(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let last = trimmed.unicodeScalars.last
        if last == "." || last == "!" || last == "?" { return trimmed }
        return trimmed + "."
    }

    private static func mentions(_ haystack: String, _ needle: String) -> Bool {
        let hay = folded(haystack)
        let pin = folded(needle)
        guard !pin.isEmpty else { return true }
        return hay.contains(pin)
    }

    private static func folded(_ text: String) -> String {
        var result = ""
        var pendingSpace = false
        for scalar in text.unicodeScalars {
            let value = scalar.value
            let letter: Unicode.Scalar
            if value >= 65 && value <= 90, let lower = Unicode.Scalar(value + 32) {
                letter = lower
            } else if (value >= 97 && value <= 122) || (value >= 48 && value <= 57) {
                letter = scalar
            } else {
                pendingSpace = !result.isEmpty
                continue
            }
            if pendingSpace { result.append(" ") }
            pendingSpace = false
            result.unicodeScalars.append(letter)
        }
        return result
    }
}

public struct LiveOverlayWords: Equatable, Sendable {
    public var label: String
    public var announcement: String

    public init(label: String, announcement: String) {
        self.label = label
        self.announcement = announcement
    }
}
