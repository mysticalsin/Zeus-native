import Foundation

/// VoiceOver label, value, and hint for one drawn explanation mark.
///
/// This names what is on screen. It does not advance a walkthrough, invent a click
/// receipt, or perform a scroll, hover, or click. A hidden mark is left out of the
/// on-screen summary. A refused chart contributes its reason and none of the rejected numbers.
public enum VisualMarkLabel {
    /// The label names a mark. It never performs the user's action.
    public static let performsUserAction = false

    public struct Words: Equatable, Sendable {
        public var label: String
        public var value: String
        public var hint: String

        public init(label: String, value: String, hint: String) {
            self.label = label
            self.value = value
            self.hint = hint
        }

        /// The three fields in reading order. Empty when there is nothing to say.
        public var spoken: String {
            [label, value, hint].filter { !$0.isEmpty }.joined(separator: " ")
        }
    }

    /// One entry for every object. A mark the renderer omitted is Hidden, Group, or Not drawn.
    public static func catalog(scene: ExplanationScene, reduceMotion: Bool = false,
                               assets: [String: VisualAssetRecord] = [:]) -> [String: Words] {
        let trustPhotos = !assets.isEmpty
        let frame = VisualPrimitiveRenderer.render(scene, reduceMotion: reduceMotion, assets: assets)
        let drawn = Dictionary(frame.marks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [String: Words] = [:]
        for object in scene.objects.values {
            if let mark = drawn[object.id] {
                let row = words(mark, object: object, trustPhotoFallback: trustPhotos)
                result[object.id] = row.spoken.isEmpty ? concealed(object.accessibleDescription) : row
            } else if object.geometry.kind == .group {
                result[object.id] = grouped(object.accessibleDescription)
            } else if object.reveal <= 0 || object.style.opacity <= 0 {
                result[object.id] = concealed(object.accessibleDescription)
            } else {
                result[object.id] = undrawn(object.accessibleDescription)
            }
        }
        return result
    }

    /// One entry for every model part. A hidden or cut-away part stays Hidden.
    public static func modelLabels(scene: ExplanationScene, reduceMotion: Bool = false) -> [String: Words] {
        guard let model = scene.model else { return [:] }
        let frame = VisualPrimitiveRenderer.render(scene, reduceMotion: reduceMotion)
        var result: [String: Words] = [:]
        for part in model.parts.values {
            let cutAway = model.cutaway.style == .hide && model.cutaway.partIDs.contains(part.id)
            if !part.visible || cutAway {
                result[part.id] = concealed(part.accessibleDescription)
                continue
            }
            if part.kind == .group {
                result[part.id] = grouped(part.accessibleDescription)
                continue
            }
            let related = frame.marks.filter { $0.id == part.id || $0.id.hasPrefix(part.id + ".") }
            if related.count == 1, let mark = related.first {
                let row = words(mark, scale: part.transform.scale, trustPhotoFallback: false)
                result[part.id] = row.spoken.isEmpty ? undrawn(part.accessibleDescription) : row
            } else if related.isEmpty {
                result[part.id] = undrawn(part.accessibleDescription)
            } else {
                let lines = related.map { words($0, scale: part.transform.scale, trustPhotoFallback: false).spoken }
                    .filter { !$0.isEmpty }
                result[part.id] = lines.isEmpty
                    ? undrawn(part.accessibleDescription)
                    : Words(label: lines.joined(separator: " "), value: "", hint: "")
            }
        }
        return result
    }

    /// What VoiceOver should hear for the marks actually drawn. Empty when nothing is drawn,
    /// including when Reduce Motion is on. The same wording is kept once.
    public static func summary(scene: ExplanationScene, reduceMotion: Bool = false,
                               assets: [String: VisualAssetRecord] = [:]) -> String {
        let trustPhotos = !assets.isEmpty
        let frame = VisualPrimitiveRenderer.render(scene, reduceMotion: reduceMotion, assets: assets)
        let ordered = frame.marks.enumerated().sorted { left, right in
            let rankLeft = rank(left.element.kind)
            let rankRight = rank(right.element.kind)
            if rankLeft != rankRight { return rankLeft < rankRight }
            return left.offset < right.offset
        }.map(\.element)
        var lines: [String] = []
        var seen: Set<String> = []
        for mark in ordered {
            let spoken = words(mark, object: scene.objects[mark.id], trustPhotoFallback: trustPhotos).spoken
            guard !spoken.isEmpty else { continue }
            guard seen.insert(folded(spoken)).inserted else { continue }
            lines.append(spoken)
        }
        let cap = 16
        var kept = Array(lines.prefix(cap))
        let extra = lines.count - kept.count
        if extra > 0 {
            kept.append("\(extra) more marks are on screen.")
        }
        guard !kept.isEmpty else { return "" }
        let body = kept.joined(separator: " ")
        guard reduceMotion else { return body }
        return "Shown at once. " + body
    }

    public static func words(_ mark: VisualDrawMark, object: ExplanationObject? = nil,
                             scale: ExplanationVector3? = nil, trustPhotoFallback: Bool = false) -> Words {
        let resolvedScale = scale ?? object?.transform.scale
        guard mark.reveal > 0 else { return Words(label: "", value: "", hint: "") }
        let label = labelText(mark, object: object, trustPhotoFallback: trustPhotoFallback)
        let value = valueText(mark, object: object, scale: resolvedScale)
        let hint = hintText(mark)
        return Words(label: label, value: value, hint: hint)
    }

    /// A mark the drawing is not showing. The object list can still name it.
    public static func concealed(_ description: String) -> Words {
        Words(label: prefixed("Hidden", description), value: "", hint: "")
    }

    public static func grouped(_ description: String) -> Words {
        Words(label: prefixed("Group", description), value: "", hint: "")
    }

    public static func undrawn(_ description: String) -> Words {
        Words(label: prefixed("Not drawn", description), value: "", hint: "")
    }

    /// The description alone, when no rendered mark is available.
    public static func described(_ description: String) -> Words {
        let body = finish(description)
        return Words(label: body.isEmpty ? "Mark." : body, value: "", hint: "")
    }

    // MARK: Fields

    private static func labelText(_ mark: VisualDrawMark, object: ExplanationObject?,
                                  trustPhotoFallback: Bool) -> String {
        var pieces: [String] = []
        let description = finish(object?.accessibleDescription ?? mark.accessibleDescription)
        let kind = kindName(mark, object: object)
        if description.isEmpty {
            pieces.append(finish(kind))
        } else if folded(description).hasPrefix(folded(kind)) {
            pieces.append(description)
        } else {
            pieces.append(finish(kind))
            pieces.append(description)
        }
        if let text = mark.text, !skipText(text, mark: mark, trustPhotoFallback: trustPhotoFallback) {
            let spoken = finish(text)
            if !spoken.isEmpty, !mentions(pieces.joined(separator: " "), spoken) {
                pieces.append(spoken)
            }
        }
        return pieces.joined(separator: " ")
    }

    private static func valueText(_ mark: VisualDrawMark, object: ExplanationObject?,
                                  scale: ExplanationVector3?) -> String {
        var pieces: [String] = []
        if mark.kind == .arrow {
            let way = direction(mark.points)
            if !way.isEmpty { pieces.append(finish(way)) }
            let size = sizeWord(scale)
            if !size.isEmpty { pieces.append(size) }
        }
        if mark.kind == .chart {
            pieces.append(contentsOf: chartValue(mark, object: object))
        } else if let rejected = mark.chartRejected {
            let spoken = finish(rejected)
            if !spoken.isEmpty, !mentions(pieces.joined(separator: " "), spoken) {
                pieces.append(spoken)
            }
        }
        return pieces.joined(separator: " ")
    }

    private static func hintText(_ mark: VisualDrawMark) -> String {
        var pieces: [String] = []
        if let guidance = mark.guidance, VisualGuidance(rawValue: guidance) != nil {
            pieces.append("Guidance only. The \(guidance) is not performed.")
        }
        if mark.performsAction {
            let note = "The action was not performed."
            if !mentions(pieces.joined(separator: " "), note) {
                pieces.append(note)
            }
        }
        if mark.flatFallback, mark.kind != .photo, mark.chartRejected == nil {
            pieces.append("Drawn flat.")
        }
        return pieces.joined(separator: " ")
    }

    private static func chartValue(_ mark: VisualDrawMark, object: ExplanationObject?) -> [String] {
        if let rejected = mark.chartRejected {
            let spoken = finish(rejected)
            return spoken.isEmpty ? [] : [spoken]
        }
        guard let object else {
            return bareNumbers(mark)
        }
        guard case .plan(let chart) = ExplanationChartMath.plan(
            kind: object.geometry.kind, values: object.geometry.values ?? [],
            labels: object.geometry.labels ?? [], axis: object.geometry.axis) else {
            let spoken = finish(mark.chartRejected ?? "Chart refused")
            return spoken.isEmpty ? [] : [spoken]
        }
        var pieces: [String] = []
        let units = mark.units ?? chart.unitsCaption
        let cap = 8
        var kept = 0
        for bar in chart.marks where bar.value.isFinite {
            if kept == cap { break }
            let number = spokenNumber(bar.value)
            guard !number.isEmpty else { continue }
            let name = trim(bar.label)
            let unit = units.map { " \($0)" } ?? ""
            let clause = name.isEmpty ? "\(number)\(unit)" : "\(name), \(number)\(unit)"
            pieces.append(finish(clause))
            kept += 1
        }
        let extra = chart.marks.filter { $0.value.isFinite }.count - kept
        if extra > 0 {
            pieces.append("\(extra) more values.")
        }
        let provenance = finish(mark.provenance ?? chart.sourceNote)
        if !provenance.isEmpty, !mentions(pieces.joined(separator: " "), provenance) {
            pieces.append(provenance)
        }
        if chart.isTruncated {
            let note = chart.notes.first { folded($0).contains("not zero") } ?? "Axis does not start at zero"
            let spoken = finish(note)
            if !mentions(pieces.joined(separator: " "), spoken) {
                pieces.append(spoken)
            }
        }
        return pieces
    }

    /// Numbers only, when the object that owns the labels is not in hand. Rejected values are not read.
    private static func bareNumbers(_ mark: VisualDrawMark) -> [String] {
        guard let values = mark.chartValues else { return [] }
        var pieces: [String] = []
        let units = mark.units.map { " \($0)" } ?? ""
        for value in values.prefix(8) {
            let number = spokenNumber(value)
            guard !number.isEmpty else { continue }
            pieces.append(finish(number + units))
        }
        let extra = values.filter(\.isFinite).count - pieces.count
        if extra > 0 { pieces.append("\(extra) more values.") }
        if let provenance = mark.provenance {
            let spoken = finish(provenance)
            if !spoken.isEmpty, !mentions(pieces.joined(separator: " "), spoken) {
                pieces.append(spoken)
            }
        }
        return pieces
    }

    private static func skipText(_ text: String, mark: VisualDrawMark, trustPhotoFallback: Bool) -> Bool {
        if mark.kind == .chart, let rejected = mark.chartRejected, text == rejected { return true }
        if mark.kind == .chart, let provenance = mark.provenance, text == provenance { return true }
        if let guidance = mark.guidance, text == guidance { return true }
        if mark.kind == .photo, !trustPhotoFallback, isPhotoFallback(text) { return true }
        return false
    }

    private static func isPhotoFallback(_ text: String) -> Bool {
        text.hasPrefix("Image unavailable")
            || text.hasPrefix("Generated image needs consent")
            || text.hasPrefix("Generated image unavailable")
    }

    /// Canvas y grows downward, matching the Roadster thrust arrow from a higher y to a lower y.
    private static func direction(_ points: [ExplanationVector3]) -> String {
        guard points.count >= 2 else { return "" }
        let tail = points[points.count - 2]
        let tip = points[points.count - 1]
        let dx = tip.x - tail.x
        let dy = tip.y - tail.y
        guard dx.isFinite, dy.isFinite else { return "" }
        let span = sqrt(dx * dx + dy * dy)
        guard span >= 1 else { return "" }
        let vertical: String
        if abs(dy) < span * 0.35 {
            vertical = ""
        } else {
            vertical = dy < 0 ? "Up" : "Down"
        }
        let horizontal: String
        if abs(dx) < span * 0.35 {
            horizontal = ""
        } else {
            horizontal = dx > 0 ? "Right" : "Left"
        }
        switch (vertical, horizontal) {
        case ("", ""): return ""
        case (let way, ""): return way
        case ("", let way): return way
        case (let way, let side): return "\(way) and \(side.lowercased())"
        }
    }

    private static func sizeWord(_ scale: ExplanationVector3?) -> String {
        guard let scale, scale.x.isFinite, scale.y.isFinite, scale.x > 0, scale.y > 0 else { return "" }
        let largest = max(scale.x, scale.y)
        if largest >= 1.25 { return "Larger." }
        if largest <= 0.75 { return "Smaller." }
        return ""
    }

    private static func kindName(_ mark: VisualDrawMark, object: ExplanationObject?) -> String {
        switch mark.kind {
        case .path: return "Path"
        case .arrow: return "Arrow"
        case .underline: return "Underline"
        case .card: return "Card"
        case .chart: return object?.geometry.kind == .timeline ? "Timeline" : "Chart"
        case .highlight: return "Highlight"
        case .callout: return "Callout"
        case .pill: return "Badge"
        case .frame: return "Frame"
        case .ring: return "Ring"
        case .point: return "Point"
        case .connector: return "Connector"
        case .photo: return "Photo"
        case .primitive:
            let shape = trim(mark.text ?? "")
            return shape.isEmpty ? "Shape" : capitalizedWord(shape)
        }
    }

    private static func rank(_ kind: VisualDrawMark.Kind) -> Int {
        switch kind {
        case .card, .callout, .chart, .photo: return 0
        case .pill, .arrow, .ring, .highlight, .frame: return 1
        case .path, .underline, .connector, .point: return 2
        case .primitive: return 3
        }
    }

    private static func prefixed(_ head: String, _ description: String) -> String {
        let body = finish(description)
        if body.isEmpty { return finish(head) }
        return "\(finish(head)) \(body)"
    }

    private static func capitalizedWord(_ word: String) -> String {
        var scalars = Array(word.unicodeScalars)
        guard let first = scalars.first, first.value >= 97, first.value <= 122,
              let upper = Unicode.Scalar(first.value - 32) else { return word }
        scalars[0] = upper
        return String(String.UnicodeScalarView(scalars))
    }

    private static func spokenNumber(_ value: Double) -> String {
        guard value.isFinite, abs(value) < 1_000_000_000_000 else { return "" }
        let scaled = (value * 1000).rounded() / 1000
        if scaled == scaled.rounded() {
            return String(Int(scaled.rounded()))
        }
        var text = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), scaled)
        while text.last == "0" { text.removeLast() }
        if text.last == "." { text.removeLast() }
        return text
    }

    private static func finish(_ raw: String) -> String {
        let trimmed = trim(raw)
        guard !trimmed.isEmpty else { return "" }
        let last = trimmed.unicodeScalars.last
        if last == "." || last == "!" || last == "?" { return trimmed }
        return trimmed + "."
    }

    /// Space, tab, newline, carriage return, and no-break space. A zero-width space stays.
    private static let blankScalars: Set<Unicode.Scalar> = [" ", "\t", "\n", "\r", "\u{00A0}"]

    private static func trim(_ raw: String) -> String {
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

    private static func mentions(_ haystack: String, _ needle: String) -> Bool {
        let pin = folded(needle)
        guard !pin.isEmpty else { return true }
        return folded(haystack).contains(pin)
    }

    private static func folded(_ text: String) -> String {
        var result = ""
        var pendingSpace = false
        for scalar in text.unicodeScalars {
            let value = scalar.value
            let letter: Unicode.Scalar
            if value >= 65, value <= 90, let lower = Unicode.Scalar(value + 32) {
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
