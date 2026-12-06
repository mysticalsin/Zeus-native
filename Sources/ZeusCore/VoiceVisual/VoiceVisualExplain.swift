import Foundation

/// One spoken line of a general explanation. The Roadster list is not this type.
public struct VoiceVisualSpokenPhrase: Equatable, Sendable {
    public var id: String
    public var text: String
    public init(id: String, text: String) {
        self.id = id
        self.text = text
    }
}

/// One word inside an OCR line, with UTF-16 offsets into that exact line.
/// `String.Index(utf16Offset:in:)` rebuilds the range for a per-word bounding box.
public struct VoiceVisualOCRSpan: Equatable, Sendable {
    public var text: String
    public var utf16Start: Int
    public var utf16End: Int
    public init(text: String, utf16Start: Int, utf16End: Int) {
        self.text = text
        self.utf16Start = utf16Start
        self.utf16End = utf16End
    }
}

/// One OCR word the caller already measured. Screen points, bottom-left origin.
/// This value does not capture the screen and does not ask for permission.
public struct VoiceVisualWordBox: Equatable, Sendable {
    public var text: String
    public var minX: Double
    public var minY: Double
    public var width: Double
    public var height: Double
    public init(text: String, minX: Double, minY: Double, width: Double, height: Double) {
        self.text = text
        self.minX = minX
        self.minY = minY
        self.width = width
        self.height = height
    }
}

/// The display those word boxes were measured on. Screen points, bottom-left origin.
public struct VoiceVisualDisplayBox: Equatable, Sendable {
    public var minX: Double
    public var minY: Double
    public var width: Double
    public var height: Double
    public init(minX: Double, minY: Double, width: Double, height: Double) {
        self.minX = minX
        self.minY = minY
        self.width = width
        self.height = height
    }
}

/// Trusted screen facts supplied by Zeus. A model does not get to invent these.
public struct VoiceVisualScreenHint: Equatable, Sendable {
    public var targetId: String?
    public var captureRevision: Int?
    public var words: [String]
    /// Word boxes from a read that already had Screen Recording. Empty when that read was not granted.
    public var boxes: [VoiceVisualWordBox]
    public var display: VoiceVisualDisplayBox?
    public init(targetId: String? = nil, captureRevision: Int? = nil, words: [String] = [],
                boxes: [VoiceVisualWordBox] = [], display: VoiceVisualDisplayBox? = nil) {
        self.targetId = targetId
        self.captureRevision = captureRevision
        self.words = words
        self.boxes = boxes
        self.display = display
    }
}

/// Scene plus the lines to speak in the same turn. Fixtures A and B are not required to build this.
public struct VoiceVisualExplainTurn: Equatable, Sendable {
    public var phrases: [VoiceVisualSpokenPhrase]
    public var events: [VoiceVisualEvent]
    public var speaksWhileDrawing: Bool
    public var usedModelDraft: Bool
    /// Marks the existing talk overlay can show. The scene events remain the source of truth.
    public var overlay: TalkDraw
    public init(phrases: [VoiceVisualSpokenPhrase], events: [VoiceVisualEvent], speaksWhileDrawing: Bool, usedModelDraft: Bool, overlay: TalkDraw) {
        self.phrases = phrases
        self.events = events
        self.speaksWhileDrawing = speaksWhileDrawing
        self.usedModelDraft = usedModelDraft
        self.overlay = overlay
    }
}

/// Any explain request becomes a scene protocol turn. A model draft is accepted only when it validates.
/// Cue `atMs` values here are placeholders. `VoiceVisualExplainScheduler` replaces them from the playback clock.
public enum VoiceVisualExplainRouter {
    /// Canvas the talk overlay already uses. Screenshot pixels, top-left origin.
    private static let canvasWidth = 1280.0
    private static let canvasHeight = 720.0
    /// Same list as `DriveStep`. Kept here so the portable voice-visual package does not import the drive planner.
    /// A line that contains one is not a place to draw.
    private static let secretWords: Set<String> = ["password", "passcode", "passphrase", "pin", "secret", "cvv", "cvc", "otp", "token"]
    private static let secretPhrases = ["card number", "security code", "api key", "verification code"]
    /// Question glue. These are not the word the ring should sit on.
    private static let weakWords: Set<String> = [
        "how", "does", "can", "could", "would", "what", "why", "are", "the", "this", "that",
        "with", "from", "for", "and", "but", "not", "into", "over", "when", "where", "who",
        "which", "your", "you", "about", "than", "then", "just", "only"
    ]

    /// Where a granted word sits on that canvas, when the caller supplied a box inside the display.
    private struct PlacedWord: Equatable {
        var u: Double
        var v: Double
        var halfU: Double
        var halfV: Double
        var radius: Double
    }

    /// Words in one OCR line, in order. Offsets are UTF-16 indexes into `line`, not a trimmed copy.
    /// This does not read an image.
    public static func wordSpans(in line: String) -> [VoiceVisualOCRSpan] {
        var spans: [VoiceVisualOCRSpan] = []
        var index = line.startIndex
        while index < line.endIndex, spans.count < 80 {
            while index < line.endIndex, !isWordCharacter(line[index]) {
                index = line.index(after: index)
            }
            guard index < line.endIndex else { break }
            let start = index
            while index < line.endIndex, isWordCharacter(line[index]) {
                index = line.index(after: index)
            }
            let text = String(line[start..<index])
            guard text.unicodeScalars.contains(where: { CharacterSet.alphanumerics.contains($0) }) else { continue }
            let utf16Start = line[line.startIndex..<start].utf16.count
            let utf16End = line[line.startIndex..<index].utf16.count
            spans.append(VoiceVisualOCRSpan(text: text, utf16Start: utf16Start, utf16End: utf16End))
        }
        return spans
    }

    /// Horizontal slice of a line box for one span. Bottom-left origin, same space as the line.
    /// Used when a recognizer cannot return a per-word rectangle. This does not read an image.
    public static func wordSlice(_ span: VoiceVisualOCRSpan, in line: String, minX: Double, minY: Double, width: Double, height: Double) -> VoiceVisualWordBox? {
        let total = line.utf16.count
        guard total > 0, width > 0, height > 0,
              minX.isFinite, minY.isFinite, width.isFinite, height.isFinite,
              span.utf16Start >= 0, span.utf16End > span.utf16Start, span.utf16End <= total else { return nil }
        let start = Double(span.utf16Start) / Double(total)
        let end = Double(span.utf16End) / Double(total)
        let sliceWidth = (end - start) * width
        guard sliceWidth > 0 else { return nil }
        return VoiceVisualWordBox(text: span.text, minX: minX + start * width, minY: minY, width: sliceWidth, height: height)
    }

    /// The words the explain plan can ground, after the same normalization `handles` uses.
    static func screenSubject(in utterance: String) -> String? {
        subject(in: normalize(utterance))
    }

    public static func handles(_ utterance: String) -> Bool {
        let key = normalize(utterance)
        if key.hasPrefix("point ") || key.hasPrefix("highlight ") || key.hasPrefix("where is ") { return false }
        if key.hasPrefix("how can i ") || key.hasPrefix("how do i ") || key.hasPrefix("how could i ") { return false }
        if key == "what time is it" || key.hasPrefix("what time ") { return false }
        // A bare "why …" question is a brain ask. AheadBrain revises it while the person is still talking.
        // "explain why …" stays here because it matches the explain lead, not this prefix.
        if key == "why" || key.hasPrefix("why ") { return false }
        guard let rest = subject(in: key), !rest.isEmpty else { return false }
        return rest.split(separator: " ").count >= 1 && key.split(separator: " ").count >= 2
    }

    /// `modelJSON` is a JSON array of scene events. Invalid drafts fall back to the local outline.
    /// Target ids and capture revisions on the draft are replaced with `grounding` when Zeus has them.
    /// A single granted OCR word inside the display is where the ring sits. It outranks a target id
    /// the overlay cannot resolve, and it outranks a longer line that only contains the word.
    public static func plan(utterance: String, grounding: VoiceVisualScreenHint = VoiceVisualScreenHint(), modelJSON: String? = nil) -> VoiceVisualExplainTurn? {
        guard handles(utterance) else { return nil }
        let local = localPlan(utterance, grounding: grounding)
        guard let modelJSON, let drafted = modelPlan(modelJSON, utterance: utterance, grounding: grounding) else {
            return local
        }
        return drafted
    }

    private static func localPlan(_ utterance: String, grounding: VoiceVisualScreenHint) -> VoiceVisualExplainTurn? {
        let key = normalize(utterance)
        guard let topic = subject(in: key) else { return nil }
        let shown = String(topic.prefix(TalkDraw.maxTextCharacters))
        let placed = placement(topic: topic, grounding: grounding)
        let seen = placed != nil || (grounding.boxes.isEmpty && grounding.display == nil && mentionsOnScreen(topic, words: grounding.words))
        let opening: String
        if placed != nil {
            opening = "You asked about \(shown). The ring is on that word."
        } else if seen {
            opening = "You asked about \(shown). A matching word is on the screen."
        } else {
            opening = "You asked about \(shown)."
        }
        let phrases = [
            VoiceVisualSpokenPhrase(id: "subject", text: opening),
            VoiceVisualSpokenPhrase(id: "relation", text: "The arrow marks \(shown). The line is only an outline."),
            VoiceVisualSpokenPhrase(id: "question", text: "The card holds the question. This drawing does not prove an outcome that was not supplied."),
        ]
        let ringAnchor: VoiceVisualAnchor
        if let placed {
            ringAnchor = VoiceVisualAnchor(kind: .normalized, u: placed.u, v: placed.v)
        } else if let targetId = grounding.targetId, let revision = grounding.captureRevision, !targetId.isEmpty, revision >= 0 {
            ringAnchor = VoiceVisualAnchor(kind: .target, targetId: targetId, captureRevision: revision)
        } else {
            ringAnchor = VoiceVisualAnchor(kind: .normalized, u: 0.34, v: 0.46)
        }
        let labelAnchor: VoiceVisualAnchor
        if let placed {
            labelAnchor = VoiceVisualAnchor(kind: .normalized, u: placed.u, v: unit(placed.v - placed.halfV - 0.04))
        } else {
            labelAnchor = VoiceVisualAnchor(kind: .normalized, u: 0.34, v: 0.34)
        }
        let ink: [VoiceVisualPoint]
        let arrow: [VoiceVisualPoint]
        if let placed {
            ink = underline(placed)
            arrow = arrowPoints(placed)
        } else {
            ink = [VoiceVisualPoint(u: 0.28, v: 0.62), VoiceVisualPoint(u: 0.62, v: 0.48)]
            arrow = ink
        }
        let objects: [(String, VoiceVisualObject)] = [
            ("subject", VoiceVisualObject(id: "subject-ring", revision: 1, owner: .assistant, scope: .turn, kind: .ring, anchor: ringAnchor, accessibleDescription: "Ring on the subject")),
            ("subject", VoiceVisualObject(id: "subject-label", revision: 1, owner: .assistant, scope: .turn, kind: .label, anchor: labelAnchor, text: shown, accessibleDescription: shown)),
            ("relation", VoiceVisualObject(id: "relation-ink", revision: 1, owner: .assistant, scope: .turn, kind: .path, points: ink, accessibleDescription: "Outline")),
            ("relation", VoiceVisualObject(id: "relation-arrow", revision: 1, owner: .assistant, scope: .turn, kind: .arrow, points: arrow, accessibleDescription: "Arrow")),
            ("question", VoiceVisualObject(id: "question-card", revision: 1, owner: .assistant, scope: .turn, kind: .card, text: shown, accessibleDescription: "Question")),
        ]
        let events = objects.enumerated().map { index, item in
            VoiceVisualEvent(sessionId: "explain", turnId: "turn", generationId: "local", sequence: index, type: .visualCue,
                              payload: .cue(VoiceVisualCue(cueId: item.1.id, phraseId: item.0, atMs: 0, durationMs: 400, ops: [.upsert(item.1), .reveal(objectId: item.1.id, durationMs: 300)])))
        }
        return finish(phrases: phrases, events: events, usedModelDraft: false, shown: shown, placed: placed)
    }

    private static func modelPlan(_ json: String, utterance: String, grounding: VoiceVisualScreenHint) -> VoiceVisualExplainTurn? {
        guard let data = json.data(using: .utf8),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [Any], !rows.isEmpty else { return nil }
        let placed = placement(topic: subject(in: normalize(utterance)) ?? "", grounding: grounding)
        var events: [VoiceVisualEvent] = []
        var spoken: [VoiceVisualSpokenPhrase] = []
        var seated = false
        for row in rows {
            guard JSONSerialization.isValidJSONObject(row),
                  let encoded = try? JSONSerialization.data(withJSONObject: row),
                  let text = String(data: encoded, encoding: .utf8),
                  let event = try? VoiceVisualDecoder.event(from: text) else { return nil }
            let grounded = seatFirstRing(rebind(event, grounding: grounding), on: placed, seated: &seated)
            events.append(grounded)
            if case .text(let line, let phraseId) = grounded.payload {
                spoken.append(VoiceVisualSpokenPhrase(id: uniquePhraseId(phraseId, taken: spoken.map(\.id), fallback: "model-\(spoken.count)"), text: line))
            }
        }
        guard events.contains(where: { $0.cue != nil }) else { return nil }
        if spoken.isEmpty, let local = localPlan(utterance, grounding: grounding) {
            spoken = local.phrases
        }
        guard !spoken.isEmpty else { return nil }
        let shown = String((subject(in: normalize(utterance)) ?? "the question").prefix(TalkDraw.maxTextCharacters))
        return finish(phrases: spoken, events: events, usedModelDraft: true, shown: shown, placed: placed)
    }

    private static func rebind(_ event: VoiceVisualEvent, grounding: VoiceVisualScreenHint) -> VoiceVisualEvent {
        guard case .cue(var cue) = event.payload else { return event }
        cue.ops = cue.ops.map { op in
            guard case .upsert(var object) = op, var anchor = object.anchor, anchor.kind == .target else { return op }
            if let targetId = grounding.targetId, let revision = grounding.captureRevision, !targetId.isEmpty, revision >= 0 {
                anchor.targetId = targetId
                anchor.captureRevision = revision
            } else {
                anchor = VoiceVisualAnchor(kind: .normalized, u: 0.4, v: 0.4)
            }
            object.anchor = anchor
            return .upsert(object)
        }
        var copy = event
        copy.payload = .cue(cue)
        return copy
    }

    /// The first ring in the draft sits on the granted word. Later marks stay where the draft put them.
    private static func seatFirstRing(_ event: VoiceVisualEvent, on placed: PlacedWord?, seated: inout Bool) -> VoiceVisualEvent {
        guard let placed, !seated, case .cue(var cue) = event.payload else { return event }
        var didSeat = false
        cue.ops = cue.ops.map { op in
            guard !didSeat, case .upsert(var object) = op else { return op }
            switch object.kind {
            case .ring, .point, .frame, .highlight:
                didSeat = true
                object.anchor = VoiceVisualAnchor(kind: .normalized, u: placed.u, v: placed.v)
                return .upsert(object)
            default:
                return op
            }
        }
        guard didSeat else { return event }
        seated = true
        var copy = event
        copy.payload = .cue(cue)
        return copy
    }

    private static func finish(phrases: [VoiceVisualSpokenPhrase], events: [VoiceVisualEvent], usedModelDraft: Bool, shown: String, placed: PlacedWord?) -> VoiceVisualExplainTurn {
        let detailed = usedModelDraft ? fillMissingMarks(events, phrases: phrases, shown: shown) : events
        let overlay = talkDraw(events: detailed, phrases: phrases, placed: placed)
        let kinds = objectKinds(in: detailed)
        let draws = kinds.contains(.ring) || kinds.contains(.point) || kinds.contains(.arrow) || kinds.contains(.path) || kinds.contains(.card) || kinds.contains(.label)
            || kinds.contains(.freehand) || kinds.contains(.sticky) || kinds.contains(.shape)
        let hasSubject = kinds.contains(.ring) || kinds.contains(.point) || kinds.contains(.frame) || kinds.contains(.highlight) || kinds.contains(.shape)
        let hasArrow = kinds.contains(.arrow) || kinds.contains(.connector)
        let hasInk = kinds.contains(.path) || kinds.contains(.underline) || kinds.contains(.freehand)
        let hasNote = kinds.contains(.card) || kinds.contains(.sticky)
        let detailedDraw = draws && hasArrow && hasInk && hasNote && hasSubject
        return VoiceVisualExplainTurn(phrases: phrases, events: detailed, speaksWhileDrawing: detailedDraw && !phrases.isEmpty, usedModelDraft: usedModelDraft, overlay: overlay)
    }

    /// A draft that is only a ring, or only speech, still leaves the turn with an arrow, ink, and a card.
    private static func fillMissingMarks(_ events: [VoiceVisualEvent], phrases: [VoiceVisualSpokenPhrase], shown: String) -> [VoiceVisualEvent] {
        guard let base = events.last, !phrases.isEmpty else { return events }
        let present = objectKinds(in: events)
        var taken = Set(events.flatMap { event in
            event.cue?.ops.compactMap { op -> String? in
                if case .upsert(let object) = op { return object.id }
                return nil
            } ?? []
        })
        func phraseId(at index: Int) -> String {
            phrases[min(max(index, 0), phrases.count - 1)].id
        }
        var extra: [(String, VoiceVisualObject)] = []
        let text = String(shown.prefix(TalkDraw.maxTextCharacters))
        if !present.contains(.ring) && !present.contains(.point) && !present.contains(.frame) && !present.contains(.highlight) && !present.contains(.shape),
           taken.insert("subject-ring").inserted {
            extra.append((phraseId(at: 0), VoiceVisualObject(id: "subject-ring", revision: 1, owner: .assistant, scope: .turn, kind: .ring, anchor: VoiceVisualAnchor(kind: .normalized, u: 0.34, v: 0.46), accessibleDescription: "Ring on the subject")))
        }
        if !present.contains(.path) && !present.contains(.underline) && !present.contains(.freehand), taken.insert("relation-ink").inserted {
            extra.append((phraseId(at: 1), VoiceVisualObject(id: "relation-ink", revision: 1, owner: .assistant, scope: .turn, kind: .path, points: [VoiceVisualPoint(u: 0.28, v: 0.62), VoiceVisualPoint(u: 0.62, v: 0.48)], accessibleDescription: "Outline")))
        }
        if !present.contains(.arrow) && !present.contains(.connector), taken.insert("relation-arrow").inserted {
            extra.append((phraseId(at: 1), VoiceVisualObject(id: "relation-arrow", revision: 1, owner: .assistant, scope: .turn, kind: .arrow, points: [VoiceVisualPoint(u: 0.28, v: 0.62), VoiceVisualPoint(u: 0.62, v: 0.48)], accessibleDescription: "Arrow")))
        }
        if !present.contains(.card) && !present.contains(.sticky), taken.insert("question-card").inserted {
            extra.append((phraseId(at: phrases.count - 1), VoiceVisualObject(id: "question-card", revision: 1, owner: .assistant, scope: .turn, kind: .card, text: text, accessibleDescription: "Question")))
        }
        guard !extra.isEmpty else { return events }
        let added = extra.enumerated().map { offset, item in
            VoiceVisualEvent(sessionId: base.sessionId, turnId: base.turnId, generationId: base.generationId,
                              sequence: events.count + offset, type: .visualCue,
                              payload: .cue(VoiceVisualCue(cueId: item.1.id, phraseId: item.0, atMs: 0, durationMs: 400,
                                                           ops: [.upsert(item.1), .reveal(objectId: item.1.id, durationMs: 300)])))
        }
        return events + added
    }

    private static func objectKinds(in events: [VoiceVisualEvent]) -> Set<VoiceVisualKind> {
        Set(events.compactMap { event -> [VoiceVisualKind]? in
            guard let cue = event.cue else { return nil }
            return cue.ops.compactMap { if case .upsert(let object) = $0 { return object.kind }; return nil }
        }.flatMap { $0 })
    }

    private static func uniquePhraseId(_ preferred: String?, taken: [String], fallback: String) -> String {
        let candidate = preferred.flatMap { $0.isEmpty ? nil : $0 } ?? fallback
        if !taken.contains(candidate) { return candidate }
        var suffix = 2
        while taken.contains("\(candidate)-\(suffix)") { suffix += 1 }
        return "\(candidate)-\(suffix)"
    }

    private static func talkDraw(events: [VoiceVisualEvent], phrases: [VoiceVisualSpokenPhrase], placed: PlacedWord?) -> TalkDraw {
        var marks: [TalkDraw.Mark] = []
        var ringUsed = false
        for event in events {
            guard let cue = event.cue else { continue }
            let beat = min(max(phrases.firstIndex { $0.id == cue.phraseId } ?? marks.count, 0), TalkDraw.maxSentenceIndex)
            for op in cue.ops {
                guard case .upsert(let object) = op, marks.count < TalkDraw.maxMarks else { continue }
                if let mark = mark(object, at: beat, placed: placed, ringUsed: &ringUsed) { marks.append(mark) }
            }
        }
        if marks.isEmpty {
            marks.append(TalkDraw.Mark(shape: .card(origin: TalkDraw.Point(x: 180, y: 160), text: "Question"), at: 0))
        }
        return TalkDraw(screen: 1, marks: marks)
    }

    private static func mark(_ object: VoiceVisualObject, at beat: Int, placed: PlacedWord?, ringUsed: inout Bool) -> TalkDraw.Mark? {
        func point(_ u: Double, _ v: Double) -> TalkDraw.Point {
            TalkDraw.Point(x: min(max(u, 0), 1) * canvasWidth, y: min(max(v, 0), 1) * canvasHeight)
        }
        switch object.kind {
        case .ring, .point, .frame, .highlight:
            let center: TalkDraw.Point
            let radius: Double
            if let placed, !ringUsed {
                ringUsed = true
                center = point(placed.u, placed.v)
                radius = placed.radius
            } else if let anchor = object.anchor, anchor.kind == .normalized, let u = anchor.u, let v = anchor.v {
                center = point(u, v)
                radius = 28
            } else {
                center = point(0.34, 0.46)
                radius = 28
            }
            return TalkDraw.Mark(shape: .ring(center: center, radius: radius), at: beat)
        case .arrow, .connector:
            guard let points = object.points, points.count == 2 else { return nil }
            return TalkDraw.Mark(shape: .arrow(from: point(points[0].u, points[0].v), to: point(points[1].u, points[1].v)), at: beat)
        case .path, .underline:
            guard let points = object.points, points.count >= 2 else { return nil }
            return TalkDraw.Mark(shape: .ink(points.map { point($0.u, $0.v) }), at: beat)
        case .label, .badge, .pill, .card:
            let text = String((object.text ?? object.accessibleDescription).prefix(TalkDraw.maxTextCharacters))
            guard !text.isEmpty else { return nil }
            let origin: TalkDraw.Point
            if placed != nil, object.id == "subject-label", let anchor = object.anchor, anchor.kind == .normalized, let u = anchor.u, let v = anchor.v {
                origin = point(u, v)
            } else {
                origin = point(0.18, beat == 0 ? 0.22 : 0.12)
            }
            return TalkDraw.Mark(shape: .card(origin: origin, text: text), at: beat)
        case .freehand:
            guard let points = object.points, points.count >= 2 else { return nil }
            return TalkDraw.Mark(shape: .ink(points.map { point($0.u, $0.v) }), at: beat)
        case .sticky:
            let note = String((object.text ?? object.accessibleDescription).prefix(TalkDraw.maxTextCharacters))
            guard !note.isEmpty else { return nil }
            let origin: TalkDraw.Point
            if let anchor = object.anchor, anchor.kind == .normalized, let u = anchor.u, let v = anchor.v {
                origin = point(u, v)
            } else {
                origin = point(0.18, 0.22)
            }
            return TalkDraw.Mark(shape: .card(origin: origin, text: note), at: beat)
        case .shape:
            switch object.shape {
            case .line, .triangle:
                guard let points = object.points, points.count >= 2 else { return nil }
                return TalkDraw.Mark(shape: .ink(points.map { point($0.u, $0.v) }), at: beat)
            case .rectangle, .ellipse, .none:
                let center: TalkDraw.Point
                if let anchor = object.anchor, anchor.kind == .normalized, let u = anchor.u, let v = anchor.v {
                    center = point(u, v)
                } else {
                    center = point(0.5, 0.5)
                }
                return TalkDraw.Mark(shape: .ring(center: center, radius: 24), at: beat)
            }
        case .chart, .image, .box, .sphere, .cylinder, .cone, .plane:
            return nil
        }
    }

    /// The single granted word whose text is a content word of the topic and whose center lies on the display.
    /// A word box beats a longer line that merely contains that word. The line is used only when no word box matched.
    /// A secret line, a word outside the display, and a read with no boxes return nil.
    private static func placement(topic: String, grounding: VoiceVisualScreenHint) -> PlacedWord? {
        guard let display = grounding.display, finiteDisplay(display) else { return nil }
        // The subject itself is a secret phrase. Its split words ("api", "key") are not landing places.
        guard !isSecretLine(tokens(topic)) else { return nil }
        let content = contentTokens(topic)
        let wanted = Set(content)
        guard !wanted.isEmpty else { return nil }
        struct Choice {
            var box: VoiceVisualWordBox
            var word: Bool
            var tokenIndex: Int
            var overlap: Int
            var top: Double
            var left: Double
            var index: Int
        }
        /// A single word outranks a line. Among words, the earliest subject token wins, then the higher one, then the left one.
        /// Among lines, the line that covers more of the subject wins, then the same reading order.
        func prefers(_ choice: Choice, over current: Choice) -> Bool {
            if choice.word != current.word { return choice.word }
            if choice.word {
                if choice.tokenIndex != current.tokenIndex { return choice.tokenIndex < current.tokenIndex }
            } else if choice.overlap != current.overlap {
                return choice.overlap > current.overlap
            }
            if choice.top != current.top { return choice.top > current.top }
            if choice.left != current.left { return choice.left < current.left }
            return choice.index < current.index
        }
        var best: Choice?
        for (index, box) in grounding.boxes.enumerated() {
            guard finiteBox(box) else { continue }
            let centerX = box.minX + box.width / 2
            let centerY = box.minY + box.height / 2
            guard centerX >= display.minX, centerX <= display.minX + display.width,
                  centerY >= display.minY, centerY <= display.minY + display.height else { continue }
            let words = tokens(box.text)
            guard !words.isEmpty, !isSecretLine(words) else { continue }
            let seen = Set(words)
            let overlap = wanted.intersection(seen).count
            guard overlap > 0 else { continue }
            let word = isWordBox(box.text)
            if word {
                let extras = seen.filter { $0.count > 2 && !wanted.contains($0) }
                if !extras.isEmpty { continue }
            }
            var tokenIndex = content.count
            for (offset, token) in content.enumerated() where seen.contains(token) {
                tokenIndex = offset
                break
            }
            let choice = Choice(box: box, word: word, tokenIndex: tokenIndex, overlap: overlap, top: centerY, left: centerX, index: index)
            if let current = best {
                if prefers(choice, over: current) { best = choice }
            } else {
                best = choice
            }
        }
        guard let box = best?.box else { return nil }
        return placed(box, on: display)
    }

    private static func placed(_ box: VoiceVisualWordBox, on display: VoiceVisualDisplayBox) -> PlacedWord {
        let centerX = box.minX + box.width / 2
        let centerY = box.minY + box.height / 2
        let u = unit((centerX - display.minX) / display.width)
        let v = unit(((display.minY + display.height) - centerY) / display.height)
        let halfU = (box.width / display.width) / 2
        let halfV = (box.height / display.height) / 2
        let radius = min(TalkDraw.maxRingRadius, max(TalkDraw.minRingRadius, max(halfU * canvasWidth, halfV * canvasHeight) + 6))
        return PlacedWord(u: u, v: v, halfU: halfU, halfV: halfV, radius: radius)
    }

    private static func underline(_ placed: PlacedWord) -> [VoiceVisualPoint] {
        var left = unit(placed.u - placed.halfU)
        var right = unit(placed.u + placed.halfU)
        if right - left < 0.01 {
            left = unit(placed.u - 0.01)
            right = unit(placed.u + 0.01)
        }
        let base = unit(placed.v + placed.halfV)
        return [VoiceVisualPoint(u: left, v: base), VoiceVisualPoint(u: right, v: base)]
    }

    private static func arrowPoints(_ placed: PlacedWord) -> [VoiceVisualPoint] {
        var fromU = unit(placed.u - 0.16)
        var fromV = unit(placed.v + 0.12)
        if abs(fromU - placed.u) < 0.02 && abs(fromV - placed.v) < 0.02 {
            fromU = unit(placed.u + 0.16)
            fromV = unit(placed.v - 0.12)
        }
        return [VoiceVisualPoint(u: fromU, v: fromV), VoiceVisualPoint(u: placed.u, v: placed.v)]
    }

    private static func contentTokens(_ topic: String) -> [String] {
        tokens(topic).filter { $0.count > 2 && !secretWords.contains($0) && !weakWords.contains($0) }
    }

    private static func isWordCharacter(_ character: Character) -> Bool {
        !character.unicodeScalars.isEmpty && character.unicodeScalars.allSatisfy { scalar in
            CharacterSet.alphanumerics.contains(scalar) || scalar == "'" || scalar == "\u{2019}" || scalar == "\u{2018}"
        }
    }

    private static func isWordBox(_ text: String) -> Bool {
        !text.unicodeScalars.contains { CharacterSet.whitespacesAndNewlines.contains($0) }
    }

    private static func isSecretLine(_ words: [String]) -> Bool {
        let phrase = words.joined(separator: " ")
        if secretPhrases.contains(where: { phrase.contains($0) }) { return true }
        return words.contains { secretWords.contains($0) }
    }

    private static func finiteDisplay(_ display: VoiceVisualDisplayBox) -> Bool {
        display.width > 1 && display.height > 1
            && display.minX.isFinite && display.minY.isFinite
            && display.width.isFinite && display.height.isFinite
    }

    private static func finiteBox(_ box: VoiceVisualWordBox) -> Bool {
        box.width > 0 && box.height > 0
            && box.minX.isFinite && box.minY.isFinite
            && box.width.isFinite && box.height.isFinite
    }

    private static func unit(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }

    private static func mentionsOnScreen(_ topic: String, words: [String]) -> Bool {
        let parts = tokens(topic)
        if isSecretLine(parts) { return false }
        let wanted = Set(parts.filter { $0.count > 2 && !secretWords.contains($0) })
        guard !wanted.isEmpty else { return false }
        let seen = Set(words.flatMap { tokens($0) }.filter { !secretWords.contains($0) })
        return !wanted.isDisjoint(with: seen)
    }

    private static func subject(in key: String) -> String? {
        let leads = ["walk me through ", "show me how ", "how could ", "how would ", "how does ", "how do ", "how can ", "what is ", "what are ", "explain "]
        guard let lead = leads.first(where: { key.hasPrefix($0) }) else { return nil }
        var words = key.dropFirst(lead.count).split(separator: " ").map(String.init)
        while let first = words.first, ["the", "a", "an", "this"].contains(first) { words.removeFirst() }
        let text = words.joined(separator: " ")
        guard !text.isEmpty, text.count <= 240 else { return nil }
        return text
    }

    private static func tokens(_ text: String) -> [String] {
        normalize(text).split(separator: " ").map(String.init)
    }

    private static func normalize(_ text: String) -> String {
        let folded = text.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'").lowercased()
        let spaced = folded.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        return String(spaced).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// One general explain, with cue times taken from measured phrase samples.
///
/// `sampleCounts` are playback lengths. They are not guessed from the words.
/// Overlay marks use the same phrase index as those cues, so a playhead reveals
/// the line and its marks together. Pause holds the playhead. Cancel drops cues
/// whose phrase has not started and leaves marks already reached.
public struct VoiceVisualExplainSchedule: Equatable, Sendable {
    public var phrases: [VoiceVisualSpokenPhrase]
    public var spans: [VoiceVisualPhraseSpan]
    public var events: [VoiceVisualEvent]
    public var overlay: TalkDraw
    public var clock: VoiceVisualFakeClock

    public func cues(for phraseId: String) -> [VoiceVisualCue] {
        events.compactMap(\.cue).filter { $0.phraseId == phraseId }
    }

    public func marks(for phraseId: String) -> [TalkDraw.Mark] {
        guard let index = phrases.firstIndex(where: { $0.id == phraseId }) else { return [] }
        return overlay.marks.filter { $0.at == index }
    }

    /// After cancel, a phrase that already started keeps the frozen playhead timing.
    /// A phrase that has not started is dropped, matching `visibleMarks()`.
    public func timing(for phraseId: String) -> VoiceVisualCueTiming? {
        guard let cue = cues(for: phraseId).first,
              let span = spans.first(where: { $0.id == phraseId }) else { return nil }
        if clock.cancelled {
            guard span.startSample <= clock.playhead else { return .dropped }
            let past = clock.playheadMs - cue.atMs
            if past < 0 { return .waiting }
            if past <= cue.durationMs { return .due(onsetErrorMs: past) }
            return .late(latenessMs: past - cue.durationMs)
        }
        return clock.timing(atMs: cue.atMs, durationMs: cue.durationMs)
    }

    /// Marks whose phrase has reached its first sample. Later phrases stay hidden.
    public func visibleMarks() -> [TalkDraw.Mark] {
        let admitted = Set(spans.filter { $0.startSample <= clock.playhead }.map(\.id))
        return overlay.marks.filter { mark in
            guard phrases.indices.contains(mark.at) else { return false }
            return admitted.contains(phrases[mark.at].id)
        }
    }
}

public enum VoiceVisualExplainScheduler {
    /// Stamps every cue at the playback-clock millisecond of its phrase.
    /// A count of zero, a missing phrase, or a count that does not match the spoken lines is refused.
    public static func schedule(
        _ turn: VoiceVisualExplainTurn,
        sampleCounts: [Int],
        sampleRate: Int = VoiceVisualFakeClock.defaultSampleRate,
        generationId: String
    ) throws -> VoiceVisualExplainSchedule {
        guard sampleCounts.count == turn.phrases.count, !turn.phrases.isEmpty else {
            throw VoiceVisualFailure.missingField("sampleCount")
        }
        let clock = try VoiceVisualFakeClock(sampleRate: sampleRate, generationId: generationId)
        let spans = try VoiceVisualFakeClock.spans(zip(turn.phrases, sampleCounts).map { ($0.0.id, $0.1) })
        let startMs = Dictionary(uniqueKeysWithValues: spans.map { ($0.id, clock.milliseconds(for: $0.startSample)) })
        var events: [VoiceVisualEvent] = []
        events.reserveCapacity(turn.events.count)
        for event in turn.events {
            guard let cue = event.cue else {
                events.append(event)
                continue
            }
            guard let phraseId = cue.phraseId, let atMs = startMs[phraseId] else {
                throw VoiceVisualFailure.missingField("phraseId")
            }
            var stamped = cue
            stamped.atMs = atMs
            var copy = event
            copy.payload = .cue(stamped)
            events.append(copy)
        }
        return VoiceVisualExplainSchedule(phrases: turn.phrases, spans: spans, events: events, overlay: turn.overlay, clock: clock)
    }
}

/// Which overlay beats a general explain may show.
///
/// Spoken turns reveal the opening beat as soon as the lines are queued, then each later
/// beat only after that phrase's audio start. `ExplainBeatSchedule.gap` does not admit a
/// beat while speech is on. A silent sketch still advances on `silentGap`, which matches
/// that schedule, because no engine will report a start. Sample counts stay on
/// `VoiceVisualExplainScheduler`. This type does not invent them from the words.
public enum VoiceVisualExplainPlayback {
    public static let silentGap: TimeInterval = 0.7

    public static func visibleBeats(
        markIndexes: [Int],
        phraseCount: Int,
        audioStarts: [TimeInterval?],
        elapsed: TimeInterval,
        speak: Bool
    ) -> [Int] {
        let beats = Array(Set(markIndexes.filter { $0 >= 0 })).sorted()
        let indexes = beats.isEmpty ? [0] : beats
        if !speak {
            guard elapsed.isFinite, elapsed > 0 else { return Array(indexes.prefix(1)) }
            let raw = elapsed / silentGap
            if !raw.isFinite || raw >= Double(indexes.count) { return indexes }
            let steps = Int(raw.rounded(.down))
            return Array(indexes.prefix(max(min(indexes.count, steps + 1), 1)))
        }
        let now = (elapsed.isFinite && elapsed > 0) ? elapsed : 0
        let opening = indexes[0]
        return indexes.filter { beat in
            if beat == opening { return true }
            guard phraseCount > 0, beat < phraseCount, beat < audioStarts.count else { return false }
            guard let start = audioStarts[beat], start.isFinite, start >= 0 else { return false }
            return start <= now
        }
    }

    public static func visibleMarks(_ overlay: TalkDraw, beats: [Int]) -> [TalkDraw.Mark] {
        let allowed = Set(beats)
        return overlay.marks.filter { allowed.contains($0.at) }
    }
}
