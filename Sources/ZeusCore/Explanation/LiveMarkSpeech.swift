import Foundation

/// What VoiceOver should hear for the marks a scene is actually drawing.
///
/// The capability matrix names accessibility checks in prose. This sentence is the live one:
/// only marks `VisualPrimitiveRenderer` emits, in reading order, with chart provenance and a
/// flat-fallback reason included. It is not evidence that VoiceOver spoke.
public enum LiveMarkSpeech {
    public static func sentence(scene: ExplanationScene, reduceMotion: Bool = false,
                                assets: [String: VisualAssetRecord] = [:]) -> String {
        let frame = VisualPrimitiveRenderer.render(scene, reduceMotion: reduceMotion, assets: assets)
        let phrases = frame.marks.sorted { lhs, rhs in
            let left = anchor(lhs, scene: scene)
            let right = anchor(rhs, scene: scene)
            if left.y != right.y { return left.y < right.y }
            if left.x != right.x { return left.x < right.x }
            return lhs.id < rhs.id
        }.compactMap { phrase($0) }
        return phrases.joined(separator: " ")
    }

    private static func anchor(_ mark: VisualDrawMark, scene: ExplanationScene) -> (x: Double, y: Double) {
        if let point = mark.points.min(by: { $0.y < $1.y || ($0.y == $1.y && $0.x < $1.x) }) {
            return (point.x, point.y)
        }
        if let object = scene.objects[mark.id] {
            return (object.transform.position.x, object.transform.position.y)
        }
        return (.greatestFiniteMagnitude, .greatestFiniteMagnitude)
    }

    /// Nil when the mark has nothing a listener should hear.
    private static func phrase(_ mark: VisualDrawMark) -> String? {
        let description = mark.accessibleDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = (mark.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")
        var spoken: String
        if mark.kind == .card, mark.reveal < 1 {
            spoken = visible
        } else {
            spoken = description
            if !visible.isEmpty, !alreadySaid(spoken, visible) {
                spoken = join(spoken, visible)
            }
        }
        if mark.flatFallback {
            if let reason = mark.chartRejected?.trimmingCharacters(in: .whitespacesAndNewlines), !reason.isEmpty,
               !alreadySaid(spoken, reason) {
                spoken = join(spoken, reason)
            } else if (mark.chartRejected ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      !alreadySaid(spoken, "flat") {
                spoken = join(spoken, "Shown as a flat drawing.")
            }
        }
        let finished = punctuate(spoken)
        return finished.isEmpty ? nil : finished
    }

    private static func alreadySaid(_ spoken: String, _ extra: String) -> Bool {
        let needle = folded(extra)
        return needle.isEmpty || folded(spoken).contains(needle)
    }

    private static func folded(_ text: String) -> String {
        var words: [String] = []
        var word = ""
        for scalar in text.lowercased().unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                word.unicodeScalars.append(scalar)
            } else if !word.isEmpty {
                words.append(word)
                word = ""
            }
        }
        if !word.isEmpty { words.append(word) }
        return words.joined(separator: " ")
    }

    private static func join(_ left: String, _ right: String) -> String {
        let start = left.trimmingCharacters(in: .whitespacesAndNewlines)
        let end = right.trimmingCharacters(in: .whitespacesAndNewlines)
        if start.isEmpty { return end }
        if end.isEmpty { return start }
        return start.hasSuffix(".") ? "\(start) \(end)" : "\(start). \(end)"
    }

    private static func punctuate(_ raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }
        return text.hasSuffix(".") ? text : text + "."
    }
}
