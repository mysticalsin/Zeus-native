import Foundation

/// LLM-authored animated whiteboard explanation protocol (HeyClicky + transparent glass whiteboard).
///
/// The model streams newline-delimited JSON beats (or a single JSON object containing `beats`).
/// Each beat pairs one crisp spoken sentence with 1..6 whiteboard marks drawn progressively via
/// `WhiteboardMotion` while Zeus speaks that sentence.
public enum WhiteboardExplainProtocol {
    public static let maxBeats = 6
    public static let maxMarksPerBeat = 8
    public static let maxTotalMarks = 36
    public static let maxPointsPerMark = 24
    public static let maxTextLength = 120

    public struct MarkSpec: Equatable, Sendable {
        public var id: String
        public var kind: WhiteboardMarkKind
        public var x: Double
        public var y: Double
        public var w: Double
        public var h: Double
        public var radius: Double
        public var points: [[Double]]
        public var fromID: String?
        public var toID: String?
        public var text: String
        public var color: String
        public var dashed: Bool
        public var roughness: Double
        public var fillOpacity: Double
        public var lineWidth: Double
        public var revealMs: Int
        public var pulse: Bool

        public init(
            id: String,
            kind: WhiteboardMarkKind,
            x: Double = 0.5,
            y: Double = 0.5,
            w: Double = 0.16,
            h: Double = 0.08,
            radius: Double = 28,
            points: [[Double]] = [],
            fromID: String? = nil,
            toID: String? = nil,
            text: String = "",
            color: String = "blue",
            dashed: Bool = false,
            roughness: Double = 0.52,
            fillOpacity: Double = 0,
            lineWidth: Double = 3.2,
            revealMs: Int = 560,
            pulse: Bool = false
        ) {
            self.id = id
            self.kind = kind
            self.x = x
            self.y = y
            self.w = w
            self.h = h
            self.radius = radius
            self.points = points
            self.fromID = fromID
            self.toID = toID
            self.text = text
            self.color = color
            self.dashed = dashed
            self.roughness = roughness
            self.fillOpacity = fillOpacity
            self.lineWidth = lineWidth
            self.revealMs = revealMs
            self.pulse = pulse
        }
    }

    public struct Beat: Equatable, Sendable {
        public var title: String?
        public var say: String
        public var marks: [MarkSpec]

        public init(title: String? = nil, say: String, marks: [MarkSpec]) {
            self.title = title
            self.say = say
            self.marks = marks
        }
    }

    public struct Plan: Equatable, Sendable {
        public var title: String
        public var beats: [Beat]

        public init(title: String, beats: [Beat]) {
            self.title = title
            self.beats = beats
        }

        public var spokenText: String {
            beats.map(\.say).filter { !$0.isEmpty }.joined(separator: " ")
        }
    }

    public struct ProjectedMark: Equatable, Sendable {
        public var beatIndex: Int
        public var mark: WhiteboardMark
        public var revealMs: Double
        public var pulse: Bool
    }

    private static let explicitVisualLeads = [
        "draw how ", "draw a diagram ", "draw me ", "diagram ", "visualize ",
        "whiteboard ", "sketch how ", "illustrate ", "show me on the whiteboard ",
    ]

    private static let followUpLeads = [
        "now add ", "add ", "what about ", "and what about ", "now show ",
        "also show ", "zoom in on ", "circle ", "highlight ", "and how does it ",
        "and how do they ", "show the ", "label the ",
    ]

    private static let nonVisualPrefixes = [
        "what is the time", "what's the time", "what time",
        "what is the weather", "what's the weather",
        "what is the date", "what's the date",
        "what is my ", "what's my ", "what are my ",
        "how much is ", "how many ", "how old is ",
        "how do i open ", "how can i open ", "how to open ",
        "point at ", "click ", "scroll ", "open ", "close ", "quit ",
        "draw on screen",
        "add a reminder", "add a todo", "add to my ", "add event",
    ]

    /// True when the ask is inspecting the live screen or requesting an interactive UI walkthrough
    /// (`mac.walkthrough` / `[DRAW:]` over live screenshots) rather than a conceptual whiteboard diagram.
    public static func isLiveScreenOrWalkthroughAsk(_ utterance: String) -> Bool {
        let lower = utterance.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }
        if ScreenAwareness.isScreenQuestion(utterance) { return true }
        let walkthroughLeads = ["walk me through ", "show me how to ", "guide me through ", "step by step how to "]
        if walkthroughLeads.contains(where: { lower.hasPrefix($0) }) { return true }
        let liveScreenCues = [
            "on my screen", "on the screen", "this screen", "this window",
            "this error", "this bug", "this warning", "this button",
            "this page", "this tab", "this code", "this file",
            "this app", "this chart", "right here", "in this app",
        ]
        return liveScreenCues.contains(where: { lower.contains($0) })
    }

    /// True when a spoken or typed ask should trigger an animated LLM whiteboard explanation.
    public static func shouldUseVisualExplain(_ utterance: String) -> Bool {
        let trimmed = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let lower = trimmed.lowercased()
        if nonVisualPrefixes.contains(where: { lower.hasPrefix($0) }) { return false }
        if explicitVisualLeads.contains(where: { lower.hasPrefix($0) }) { return true }
        if isLiveScreenOrWalkthroughAsk(trimmed) { return false }
        return VoiceVisualExplainRouter.handles(trimmed)
    }

    private static let followUpNonVisualKeywords = [
        "weather", "time", "date", "calendar", "reminder", "todo", "to-do",
        "note", "email", "spotify", "music", "song", "timer", "alarm",
        "meeting", "volume", "brightness", "battery", "safari", "chrome",
    ]

    /// True when a drawing is already visible on screen and the user asks a follow-up that
    /// should sketch new marks on top of the existing diagram rather than wiping it.
    public static func shouldContinueVisualExplain(_ utterance: String, hasActiveDrawing: Bool) -> Bool {
        guard hasActiveDrawing else { return false }
        let trimmed = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let lower = trimmed.lowercased()
        if nonVisualPrefixes.contains(where: { lower.hasPrefix($0) }) { return false }
        if followUpNonVisualKeywords.contains(where: { lower.contains($0) }) { return false }
        return followUpLeads.contains(where: { lower.hasPrefix($0) })
    }

    /// System prompt guiding any Zeus brain (Claude, OpenAI, Gemini, Ollama, Any LLM) to emit
    /// streaming NDJSON visual explanation beats drawn live in Excalidraw/HeyClicky hand-drawn style.
    public static func systemPrompt(
        for utterance: String,
        screenHint: String? = nil,
        continuingTitle: String? = nil,
        existingMarks: [String] = []
    ) -> String {
        var lines = [
            "You are Zeus sketching a clear, Excalidraw-style hand-drawn explanation live over the user's screen while speaking aloud.",
            "Output ONLY newline-delimited JSON objects (NDJSON), one beat per line, 3 to 5 beats total (or 2 to 3 beats for a follow-up). No markdown fences, no prose outside JSON.",
            "Each line has the shape:",
            #"{"title":"Short Title (first line only)","say":"One crisp, engaging spoken sentence for this beat.","marks":[...]}"#,
            "Each mark in `marks` (1 to 7 marks per beat, up to 34 total) uses normalized screen coordinates in [0.12, 0.88] (keep top y >= 0.16 clear of the notch and bottom y <= 0.84 clear of the dock):",
            "- `id`: short unique lowercase ascii id (e.g. `wing`, `airflow-top`, `lift-arrow`, `lbl-lift`).",
            "- `kind`: `path` (curved silhouette or freehand sketch via `points`), `arrow` (curved or straight open-chevron vector via `points`), `line`, `rectangle`, `ellipse`, `diamond`, `ring` (hand-drawn circle highlight), `label` (clean floating handwritten callout), `pill` (short force/step tag), `card` (at most 1 concise takeaway card placed in a clean corner margin), `connector` (`fromID` + `toID`).",
            "- Smooth hand-drawn curves: for `path` and curved `arrow`, supply 6 to 12 well-spaced `points` (`[[x1,y1],[x2,y2],...]`) because Zeus smoothly interpolates them into organic ink curves (for example, a curved cambered wing airfoil, sweeping airflow streamlines with `dashed:true`, arcs, waves, circuits, or cells).",
            "- Layout craft: place one big, unmistakable hero sketch in the spacious center (`x: 0.20..0.76, y: 0.24..0.76`), use bold color-coded `arrow`s (`lineWidth: 3.5..4.5`) for forces/flows, keep `label`s short (2 to 4 words) spaced cleanly apart so nothing overlaps, and if you include a `card`, put it cleanly in the bottom-right margin (`x: 0.68, y: 0.72, w: 0.22, h: 0.10`) so it never covers the drawing.",
            "- `color`: `orange`, `blue`, `cyan`, `green`, `red`, `purple`, `white` (color-code distinct roles: e.g. orange for subject, cyan/blue for airflow or inputs, green for lift/output, red for drag/gravity/resistance, purple for core mechanism).",
            "- Optional: `dashed` (bool, great for airflow/motion paths), `roughness` (0.35..0.75, default 0.52), `fillOpacity` (0..0.28, adds Excalidraw diagonal hachure shading inside closed shapes), `lineWidth` (2.5..5), `revealMs` (420..880), `pulse` (bool for key force/focus).",
            "Compact single-beat example:",
            #"{"title":"How Wings Create Lift","say":"A curved wing speeds air over the top and pushes air downward.","marks":[{"id":"wing","kind":"path","points":[[0.26,0.54],[0.34,0.44],[0.48,0.42],[0.64,0.47],[0.74,0.53],[0.60,0.55],[0.40,0.56],[0.26,0.54]],"color":"orange","fillOpacity":0.22,"lineWidth":3.8},{"id":"flow-top","kind":"arrow","points":[[0.16,0.48],[0.30,0.37],[0.48,0.34],[0.68,0.39],[0.82,0.48]],"color":"cyan","dashed":true,"lineWidth":2.8},{"id":"lbl-fast","kind":"label","x":0.48,"y":0.29,"text":"Faster air = lower pressure","color":"cyan"}]}"#,
        ]
        if let continuingTitle, !continuingTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("FOLLOW-UP MODE: You are building on top of the existing on-screen drawing titled \"\(continuingTitle)\". Keep coordinates harmonious with the existing diagram and ONLY emit new marks with fresh unique ids.")
            if !existingMarks.isEmpty {
                lines.append("Existing marks already on screen: \(existingMarks.joined(separator: ", "))")
            }
        }
        if let screenHint, !screenHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("Optional context visible on screen: \(screenHint.prefix(300))")
        }
        lines.append("Topic to explain visually: \(utterance)")
        return lines.joined(separator: "\n")
    }

    /// Parses a complete LLM reply (either NDJSON beats or a single `{"title":...,"beats":[...]}` object).
    public static func parse(_ raw: String, fallbackTitle: String = "Visual explanation") -> Plan? {
        var parser = WhiteboardExplainStreamParser(fallbackTitle: fallbackTitle)
        _ = parser.feed(raw)
        return parser.finish()
    }

    /// Parses one single beat JSON line, returning nil if it isn't a valid beat object.
    public static func parseBeatLine(_ line: String) -> Beat? {
        let cleaned = stripFenceTokens(line)
        guard !cleaned.isEmpty, cleaned.hasPrefix("{"), cleaned.hasSuffix("}") else { return nil }
        guard let data = cleaned.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return decodeBeat(object)
    }

    private static func clampFinite(_ value: Double, lo: Double, hi: Double, fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return min(hi, max(lo, value))
    }

    /// Projects one beat's marks onto `display` coordinates as assistant, turn-scoped `WhiteboardMark`s.
    public static func buildMarks(
        for beat: Beat,
        beatIndex: Int,
        display: WhiteboardDisplayFrame,
        startingZ: Int = 10
    ) -> [ProjectedMark] {
        guard display.isUsable else { return [] }
        let width = display.width
        let height = display.height
        var out: [ProjectedMark] = []
        for (offset, spec) in beat.marks.prefix(maxMarksPerBeat).enumerated() {
            let safeID = sanitizeID(spec.id, fallback: "b\(beatIndex)-m\(offset)")
            let color = sanitizeColor(spec.color)
            let lineWidth = Self.clampFinite(spec.lineWidth, lo: 1.5, hi: 6.0, fallback: 2.5)
            let roughness = Self.clampFinite(spec.roughness, lo: 0, hi: 1.0, fallback: 0.45)
            let defaultFillOpacity: Double = (spec.kind == .card || spec.kind == .badge || spec.kind == .pill) ? 0.22 : (spec.kind.drawsClosedOutline ? 0.12 : 0)
            let rawFill = (spec.fillOpacity.isFinite && spec.fillOpacity > 0) ? spec.fillOpacity : defaultFillOpacity
            let fillOpacity = Self.clampFinite(rawFill, lo: 0, hi: WhiteboardLimits.maxFillOpacity, fallback: defaultFillOpacity)
            let fillColor = fillOpacity > 0 ? color : WhiteboardInkColor.clear.rawValue
            let style = WhiteboardStyle(
                stroke: color,
                fill: fillColor,
                lineWidth: lineWidth,
                dashed: spec.dashed,
                roughness: roughness,
                fillOpacity: fillOpacity,
                opacity: 1
            )

            let origin = WhiteboardPoint(x: clampCoord(spec.x) * width, y: clampCoord(spec.y) * height)
            let rawW = Self.clampFinite(spec.w, lo: 0.04, hi: 0.65, fallback: 0.18) * width
            let rawH = Self.clampFinite(spec.h, lo: 0.03, hi: 0.55, fallback: 0.12) * height
            let size: WhiteboardSize
            switch spec.kind {
            case .label:
                let estW = max(96, min(320, Double(max(spec.text.count, 4)) * 8.4 + 24))
                size = WhiteboardSize(width: estW, height: 30)
            case .badge, .pill:
                let estW = max(108, min(320, Double(max(spec.text.count, 4)) * 8.6 + 28))
                size = WhiteboardSize(width: estW, height: 30)
            case .card:
                let estW = max(rawW, min(340, Double(max(spec.text.count, 10)) * 7.8 + 32))
                let estH = max(rawH, spec.text.count > 42 ? 68 : 48)
                size = WhiteboardSize(width: estW, height: estH)
            default:
                size = WhiteboardSize(width: rawW, height: rawH)
            }

            let points: [WhiteboardPoint] = spec.points.prefix(maxPointsPerMark).compactMap { pair in
                guard pair.count >= 2, pair[0].isFinite, pair[1].isFinite else { return nil }
                return WhiteboardPoint(x: clampCoord(pair[0]) * width, y: clampCoord(pair[1]) * height)
            }

            // Skip vector marks with fewer than 2 points unless it's a connector/shape/text/point/ring.
            if [.arrow, .line, .path, .ink, .underline].contains(spec.kind), points.count < 2 {
                continue
            }
            if spec.kind.isTextBox && spec.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                continue
            }
            let cleanFromID = spec.fromID.map { sanitizeID($0, fallback: "") }.flatMap { $0.isEmpty ? nil : $0 }
            let cleanToID = spec.toID.map { sanitizeID($0, fallback: "") }.flatMap { $0.isEmpty ? nil : $0 }
            if spec.kind == .connector && (cleanFromID == nil || cleanToID == nil) {
                continue
            }

            let radius = spec.kind == .ring ? Self.clampFinite(spec.radius, lo: 14, hi: 80, fallback: 28) : 0
            let seed = stableSeed(safeID)
            let mark = WhiteboardMark(
                id: safeID,
                revision: 1,
                owner: .assistant,
                scope: .turn,
                kind: spec.kind,
                displayID: display.displayID,
                origin: origin,
                size: size,
                points: points,
                radius: radius,
                text: String(spec.text.prefix(maxTextLength)),
                fromID: cleanFromID,
                toID: cleanToID,
                style: style,
                z: startingZ + offset,
                seed: seed,
                userLocked: false,
                accessibleDescription: spec.text.isEmpty ? "\(spec.kind.rawValue) \(safeID)" : spec.text
            )
            let revealMs = Double(min(max(spec.revealMs, 240), 1400))
            out.append(ProjectedMark(beatIndex: beatIndex, mark: mark, revealMs: revealMs, pulse: spec.pulse))
        }
        return out
    }

    // MARK: - Decoding Helpers

    static func decodeBeat(_ object: [String: Any]) -> Beat? {
        let say = ((object["say"] as? String) ?? (object["speak"] as? String) ?? (object["narration"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !say.isEmpty else { return nil }
        let title = (object["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawMarks = (object["marks"] as? [[String: Any]]) ?? (object["draw"] as? [[String: Any]]) ?? []
        var marks: [MarkSpec] = []
        for (index, item) in rawMarks.prefix(maxMarksPerBeat).enumerated() {
            if let spec = decodeMark(item, fallbackIndex: index) {
                marks.append(spec)
            }
        }
        return Beat(title: title?.isEmpty == false ? title : nil, say: say, marks: marks)
    }

    static func decodePlanObject(_ object: [String: Any], fallbackTitle: String) -> Plan? {
        guard let rawBeats = object["beats"] as? [[String: Any]], !rawBeats.isEmpty else { return nil }
        let title = ((object["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines))
            .flatMap { $0.isEmpty ? nil : $0 } ?? fallbackTitle
        var beats: [Beat] = []
        var totalMarks = 0
        for rawBeat in rawBeats.prefix(maxBeats) {
            guard var beat = decodeBeat(rawBeat) else { continue }
            let remaining = max(0, maxTotalMarks - totalMarks)
            if beat.marks.count > remaining {
                beat.marks = Array(beat.marks.prefix(remaining))
            }
            totalMarks += beat.marks.count
            beats.append(beat)
        }
        guard !beats.isEmpty else { return nil }
        return Plan(title: title, beats: beats)
    }

    private static func decodeMark(_ dict: [String: Any], fallbackIndex: Int) -> MarkSpec? {
        let rawKind = ((dict["kind"] as? String) ?? (dict["type"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let kind = parseKind(rawKind) else { return nil }
        let id = (dict["id"] as? String) ?? "m\(fallbackIndex)"
        let x = number(dict["x"]) ?? number((dict["origin"] as? [Any])?.first) ?? 0.5
        let y = number(dict["y"]) ?? number((dict["origin"] as? [Any])?.dropFirst().first) ?? 0.5
        let w = number(dict["w"]) ?? number(dict["width"]) ?? 0.18
        let h = number(dict["h"]) ?? number(dict["height"]) ?? 0.09
        let radius = number(dict["radius"]) ?? number(dict["r"]) ?? 30
        var points: [[Double]] = []
        if let rawPoints = dict["points"] as? [[Any]] {
            for pair in rawPoints.prefix(maxPointsPerMark) {
                if pair.count >= 2, let px = number(pair[0]), let py = number(pair[1]) {
                    points.append([px, py])
                }
            }
        } else if let rawPoints = dict["points"] as? [[String: Any]] {
            for pair in rawPoints.prefix(maxPointsPerMark) {
                if let px = number(pair["x"] ?? pair["u"]), let py = number(pair["y"] ?? pair["v"]) {
                    points.append([px, py])
                }
            }
        } else if let x1 = number(dict["x1"]), let y1 = number(dict["y1"]),
                  let x2 = number(dict["x2"]), let y2 = number(dict["y2"]) {
            points = [[x1, y1], [x2, y2]]
        }
        let text = ((dict["text"] as? String) ?? (dict["label"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let fromID = (dict["fromID"] as? String) ?? (dict["from"] as? String)
        let toID = (dict["toID"] as? String) ?? (dict["to"] as? String)
        let color = (dict["color"] as? String) ?? (dict["stroke"] as? String) ?? "blue"
        let dashed = (dict["dashed"] as? Bool) ?? false
        let roughness = number(dict["roughness"]) ?? 0.52
        let fillOpacity = number(dict["fillOpacity"]) ?? 0
        let lineWidth = number(dict["lineWidth"]) ?? 3.2
        let rawReveal = number(dict["revealMs"]) ?? 560
        let revealMs = Int(min(max(rawReveal, 240), 1400).rounded())
        let pulse = (dict["pulse"] as? Bool) ?? false

        if [.arrow, .line, .path, .ink, .underline].contains(kind), points.count < 2 { return nil }
        if kind.isTextBox && text.isEmpty { return nil }
        if kind == .connector && (fromID == nil || toID == nil) { return nil }

        return MarkSpec(
            id: id, kind: kind, x: x, y: y, w: w, h: h, radius: radius,
            points: points, fromID: fromID, toID: toID, text: text,
            color: color, dashed: dashed, roughness: roughness,
            fillOpacity: fillOpacity, lineWidth: lineWidth,
            revealMs: revealMs, pulse: pulse
        )
    }

    private static func parseKind(_ raw: String) -> WhiteboardMarkKind? {
        switch raw {
        case "rect", "rectangle", "box": .rectangle
        case "ellipse", "oval", "circle": .ellipse
        case "diamond", "rhombus": .diamond
        case "ring": .ring
        case "arrow", "vector": .arrow
        case "line", "segment": .line
        case "path", "curve", "freehand", "ink", "sketch": .path
        case "underline": .underline
        case "highlight": .highlight
        case "frame": .frame
        case "label", "text": .label
        case "badge": .badge
        case "pill": .pill
        case "card", "note", "sticky": .card
        case "point", "dot": .point
        case "connector", "link": .connector
        default: nil
        }
    }

    private static func number(_ raw: Any?) -> Double? {
        if let d = raw as? Double, d.isFinite { return d }
        if let i = raw as? Int { return Double(i) }
        if let n = raw as? NSNumber {
            let v = n.doubleValue
            return v.isFinite ? v : nil
        }
        return nil
    }

    private static func clampCoord(_ value: Double) -> Double {
        guard value.isFinite else { return 0.5 }
        return min(max(value, 0.06), 0.94)
    }

    private static func sanitizeColor(_ raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "red", "crimson", "coral": "red"
        case "blue", "sky", "indigo": "blue"
        case "green", "emerald", "mint", "leaf": "green"
        case "orange", "amber", "ember", "yellow", "gold": "orange"
        case "purple", "violet", "magenta", "pink": "purple"
        case "cyan", "teal", "aqua": "cyan"
        case "white", "ink", "gray", "grey": "ink"
        default: "blue"
        }
    }

    private static func sanitizeID(_ raw: String, fallback: String) -> String {
        let asciiBytes = raw.lowercased().utf8.filter { byte in
            (97...122).contains(byte) || (48...57).contains(byte) || byte == 45 || byte == 95
        }
        let clean = String(decoding: asciiBytes.prefix(40), as: UTF8.self)
        return clean.isEmpty ? fallback : clean
    }

    private static func stableSeed(_ id: String) -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in id.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return max(1, hash)
    }

    static func stripFenceTokens(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("```") { return "" }
        return trimmed
    }
}

/// Incremental streaming parser for `WhiteboardExplainProtocol` LLM output.
/// Emits beats line-by-line as NDJSON arrives; if the model outputs a single multi-line JSON
/// object (`{"title":...,"beats":[...]}`), recovers all beats on `finish()`.
public struct WhiteboardExplainStreamParser: Sendable {
    public private(set) var title: String
    public private(set) var beats: [WhiteboardExplainProtocol.Beat] = []
    public private(set) var rawText = ""
    private var lineBuffer = ""
    private var totalMarks = 0

    public init(fallbackTitle: String = "Visual explanation") {
        self.title = fallbackTitle
    }

    /// Feeds a token delta and returns any newly completed streaming beats.
    public mutating func feed(_ delta: String) -> [WhiteboardExplainProtocol.Beat] {
        rawText.append(delta)
        lineBuffer.append(delta)
        var emitted: [WhiteboardExplainProtocol.Beat] = []
        while let nl = lineBuffer.firstIndex(of: "\n") {
            let line = String(lineBuffer[..<nl])
            lineBuffer.removeSubrange(...nl)
            if let beat = acceptLine(line) {
                emitted.append(beat)
            }
        }
        return emitted
    }

    /// Flushes any trailing buffered line or recovers a multi-line JSON object.
    public mutating func finish() -> WhiteboardExplainProtocol.Plan? {
        if !lineBuffer.isEmpty {
            _ = acceptLine(lineBuffer)
            lineBuffer = ""
        }
        if !beats.isEmpty {
            return WhiteboardExplainProtocol.Plan(title: title, beats: beats)
        }
        // Fallback: extract a single JSON object (even if wrapped in markdown fences or prose).
        let stripped = Self.stripCodeFences(rawText)
        guard let start = stripped.firstIndex(of: "{"),
              let end = stripped.lastIndex(of: "}"),
              start < end else { return nil }
        let slice = String(stripped[start...end])
        guard let data = slice.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let plan = WhiteboardExplainProtocol.decodePlanObject(json, fallbackTitle: title) {
            title = plan.title
            beats = plan.beats
            return plan
        }
        if let single = WhiteboardExplainProtocol.decodeBeat(json) {
            if let beatTitle = single.title { title = beatTitle }
            beats = [single]
            return WhiteboardExplainProtocol.Plan(title: title, beats: beats)
        }
        return nil
    }

    private mutating func acceptLine(_ line: String) -> WhiteboardExplainProtocol.Beat? {
        guard beats.count < WhiteboardExplainProtocol.maxBeats else { return nil }
        guard var beat = WhiteboardExplainProtocol.parseBeatLine(line) else { return nil }
        if beats.isEmpty, let beatTitle = beat.title, !beatTitle.isEmpty {
            title = beatTitle
        }
        let remaining = max(0, WhiteboardExplainProtocol.maxTotalMarks - totalMarks)
        if beat.marks.count > remaining {
            beat.marks = Array(beat.marks.prefix(remaining))
        }
        totalMarks += beat.marks.count
        beats.append(beat)
        return beat
    }

    private static func stripCodeFences(_ raw: String) -> String {
        raw.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }
            .joined(separator: "\n")
    }
}
