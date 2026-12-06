import Foundation

/// One word the caller already read off a display.
///
/// The frame is AppKit global points, bottom-left origin. This value does not
/// capture the screen, run OCR, or ask for Screen Recording.
public struct ExplainOCRLine: Equatable, Sendable {
    public var id: String
    public var text: String
    public var minX: Double
    public var minY: Double
    public var width: Double
    public var height: Double

    public init(id: String, text: String, minX: Double, minY: Double, width: Double, height: Double) {
        self.id = id
        self.text = text
        self.minX = minX
        self.minY = minY
        self.width = width
        self.height = height
    }
}

/// A display reading the app supplies after a capture it already chose to make.
///
/// `screenRecordingGranted` is the caller's report. A false flag drops every line.
/// Nothing here starts a capture or prompts for permission.
public struct ExplainDisplayReading: Equatable, Sendable {
    public var displayID: Int
    public var revision: Int
    public var displayMinX: Double
    public var displayMinY: Double
    public var displayWidth: Double
    public var displayHeight: Double
    public var lines: [ExplainOCRLine]
    public var screenRecordingGranted: Bool

    public init(displayID: Int, revision: Int, displayMinX: Double, displayMinY: Double,
                displayWidth: Double, displayHeight: Double, lines: [ExplainOCRLine],
                screenRecordingGranted: Bool) {
        self.displayID = displayID
        self.revision = revision
        self.displayMinX = displayMinX
        self.displayMinY = displayMinY
        self.displayWidth = displayWidth
        self.displayHeight = displayHeight
        self.lines = lines
        self.screenRecordingGranted = screenRecordingGranted
    }
}

/// When an explain turn may read the screen and move marks onto a word.
///
/// The Talk setting is off by default. An utterance that itself asks to draw or
/// annotate is consent for that turn. Neither flag starts a capture by itself.
public struct ExplainDrawOnScreenConsent: Equatable, Sendable {
    public var settingOn: Bool
    public var utteranceAsked: Bool

    public init(settingOn: Bool, utteranceAsked: Bool) {
        self.settingOn = settingOn
        self.utteranceAsked = utteranceAsked
    }

    public var draws: Bool { settingOn || utteranceAsked }
}

/// The explain plan, and whether its subject ring sits on a word from the reading.
public struct ExplainOverlayPlacement: Equatable, Sendable {
    /// Marks to draw when `anchored` and the caller still holds `captureRevision`.
    public var showcase: ExplainShowcase
    /// The same request with no screen reading applied.
    public var conceptual: ExplainShowcase
    public var anchored: Bool
    public var targetID: String?
    public var captureRevision: Int?
    /// Canvas point of the subject ring when the reading moved it. Nil otherwise.
    public var subject: TalkDraw.Point?
    /// Why the marks stayed on the conceptual canvas. Nil when anchored.
    public var unanchoredReason: String?
    /// Words from a granted reading. Empty when draw consent or Screen Recording is absent.
    public var screenWords: [String]

    public init(showcase: ExplainShowcase, conceptual: ExplainShowcase, anchored: Bool,
                targetID: String?, captureRevision: Int?, subject: TalkDraw.Point?,
                unanchoredReason: String?, screenWords: [String]) {
        self.showcase = showcase
        self.conceptual = conceptual
        self.anchored = anchored
        self.targetID = targetID
        self.captureRevision = captureRevision
        self.subject = subject
        self.unanchoredReason = unanchoredReason
        self.screenWords = screenWords
    }

    /// The plan for this capture revision. A different revision, or no anchor, keeps the conceptual marks.
    public func shown(at revision: Int) -> ExplainShowcase {
        guard anchored, captureRevision == revision else { return conceptual }
        return showcase
    }
}

/// Places an explain overlay on a word the caller already read.
///
/// The Mac adapter fills `ExplainDisplayReading`. This type never calls ScreenCaptureKit,
/// Vision, or a permission prompt. A secret line is not a target. Soft-digest text is not a receipt.
public enum ExplainOverlayCapture {
    public static let drawOff = "draw on screen is off"
    public static let recordingOff = "screen recording was not granted"
    public static let noCapture = "no capture"
    public static let noMatch = "no matching word"
    public static let doesNotFit = "the drawing does not fit on that word"
    public static let unusable = "the capture is not usable"

    /// True when this turn may call the capture adapter. The adapter still returns nothing
    /// until Screen Recording is already granted, and it does not prompt.
    public static func shouldCapture(consent: ExplainDrawOnScreenConsent, screenRecordingGranted: Bool) -> Bool {
        consent.draws && screenRecordingGranted
    }

    /// True when the utterance itself asks to draw or annotate. A settings question stays false.
    public static func askedToDraw(_ request: String) -> Bool {
        guard let rewritten = ExplainShowcase.screenDrawRequest(request) else { return false }
        return ExplainShowcase.plan(for: rewritten) != nil || ExplainShowcase.plan(for: request) != nil
    }

    /// Safe words from a reading. Empty unless draw consent and a granted, usable capture.
    public static func words(in reading: ExplainDisplayReading?, consent: ExplainDrawOnScreenConsent) -> [String] {
        guard consent.draws, let reading, usable(reading) else { return [] }
        return safeLines(reading).map(\.text)
    }

    /// Nil when the request is not an explain plan. Consent off keeps the conceptual marks
    /// and ignores any lines the caller attached.
    public static func place(request: String, reading: ExplainDisplayReading?,
                             consent: ExplainDrawOnScreenConsent) -> ExplainOverlayPlacement? {
        let allowed = words(in: reading, consent: consent)
        guard let conceptual = ExplainShowcase.plan(for: request, screenWords: allowed) else { return nil }
        guard consent.draws else {
            return plain(conceptual, reason: drawOff)
        }
        guard let reading else {
            return plain(conceptual, reason: noCapture)
        }
        guard usable(reading) else {
            return plain(conceptual, reason: reading.screenRecordingGranted ? unusable : recordingOff)
        }
        let lines = safeLines(reading)
        guard let match = best(lines, request: request) else {
            return plain(conceptual, reason: noMatch, words: lines.map(\.text))
        }
        guard let moved = move(conceptual, onto: match, reading: reading) else {
            return plain(conceptual, reason: doesNotFit, words: lines.map(\.text))
        }
        return ExplainOverlayPlacement(
            showcase: moved.showcase, conceptual: conceptual, anchored: true,
            targetID: match.id, captureRevision: reading.revision, subject: moved.subject,
            unanchoredReason: nil, screenWords: lines.map(\.text))
    }

    private static func plain(_ conceptual: ExplainShowcase, reason: String, words: [String] = []) -> ExplainOverlayPlacement {
        ExplainOverlayPlacement(
            showcase: conceptual, conceptual: conceptual, anchored: false,
            targetID: nil, captureRevision: nil, subject: nil,
            unanchoredReason: reason, screenWords: words)
    }

    private static func usable(_ reading: ExplainDisplayReading) -> Bool {
        guard reading.screenRecordingGranted, reading.displayID >= 0, reading.revision >= 0 else { return false }
        guard reading.displayWidth.isFinite, reading.displayHeight.isFinite,
              reading.displayWidth > 1, reading.displayHeight > 1,
              reading.displayMinX.isFinite, reading.displayMinY.isFinite else { return false }
        return true
    }

    private static func safeLines(_ reading: ExplainDisplayReading) -> [ExplainOCRLine] {
        reading.lines.prefix(80).filter { line in
            guard lineID(line.id), !isSecret(line.text) else { return false }
            guard line.width.isFinite, line.height.isFinite, line.minX.isFinite, line.minY.isFinite else { return false }
            guard line.width > 1, line.height > 1, line.width <= reading.displayWidth, line.height <= reading.displayHeight else { return false }
            let midX = line.minX + line.width / 2
            let midY = line.minY + line.height / 2
            return midX >= reading.displayMinX && midX <= reading.displayMinX + reading.displayWidth
                && midY >= reading.displayMinY && midY <= reading.displayMinY + reading.displayHeight
        }
    }

    private static func best(_ lines: [ExplainOCRLine], request: String) -> ExplainOCRLine? {
        let wanted = contentWords(in: request)
        guard !wanted.isEmpty else { return nil }
        let ranked = lines.compactMap { line -> (ExplainOCRLine, Int, Bool, Double)? in
            let words = tokens(line.text)
            let hits = wanted.filter { words.contains($0) }.count
            guard hits > 0 else { return nil }
            let exact = words == wanted
            let area = line.width * line.height
            return (line, hits, exact, area)
        }
        return ranked.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            if lhs.2 != rhs.2 { return lhs.2 && !rhs.2 }
            if lhs.3 != rhs.3 { return lhs.3 < rhs.3 }
            return false
        }.first?.0
    }

    private static func move(_ conceptual: ExplainShowcase, onto line: ExplainOCRLine,
                             reading: ExplainDisplayReading) -> (showcase: ExplainShowcase, subject: TalkDraw.Point)? {
        guard let anchor = subjectPoint(conceptual), let target = canvasCenter(line, reading: reading) else { return nil }
        let points = figurePoints(conceptual)
        guard !points.isEmpty else { return nil }
        let clamped = clamp(dx: target.x - anchor.x, dy: target.y - anchor.y, points: points)
        let moved = TalkDraw.Point(x: anchor.x + clamped.dx, y: anchor.y + clamped.dy)
        guard onWord(moved, line: line, reading: reading) else { return nil }
        let stroke = conceptual.stroke.map { shift($0, dx: clamped.dx, dy: clamped.dy) }
        let marks = conceptual.draw.marks.map { shiftMark($0, dx: clamped.dx, dy: clamped.dy, cards: !conceptual.travels) }
        guard let draw = TalkDrawParser.parse(TalkDraw(screen: conceptual.draw.screen, marks: marks).json) else { return nil }
        guard let landed = subjectPoint(ExplainShowcase(
            sentences: conceptual.sentences, draw: draw, travels: conceptual.travels,
            schedule: conceptual.schedule, stroke: stroke, sawSubject: conceptual.sawSubject
        )), near(landed, moved) else { return nil }
        let showcase = ExplainShowcase(
            sentences: conceptual.sentences, draw: draw, travels: conceptual.travels,
            schedule: conceptual.schedule, stroke: stroke, sawSubject: conceptual.sawSubject)
        return (showcase, landed)
    }

    private static func subjectPoint(_ showcase: ExplainShowcase) -> TalkDraw.Point? {
        if showcase.travels, let first = showcase.stroke.first, first.x.isFinite, first.y.isFinite {
            return first
        }
        for mark in showcase.draw.marks {
            if case .ring(let center, let radius) = mark.shape, radius.isFinite, center.x.isFinite, center.y.isFinite {
                return center
            }
        }
        return nil
    }

    /// Capture pixels are not used. AppKit global points map onto the 1280 by 720 explain canvas,
    /// top-left origin, the same y-flip `AnnotationBox.pixelRect` uses for a shot.
    private static func canvasCenter(_ line: ExplainOCRLine, reading: ExplainDisplayReading) -> TalkDraw.Point? {
        let midX = line.minX + line.width / 2
        let midY = line.minY + line.height / 2
        let scaleX = ExplainShowcase.canvasWidth / reading.displayWidth
        let scaleY = ExplainShowcase.canvasHeight / reading.displayHeight
        let x = (midX - reading.displayMinX) * scaleX
        let y = ((reading.displayMinY + reading.displayHeight) - midY) * scaleY
        guard x.isFinite, y.isFinite else { return nil }
        return TalkDraw.Point(x: x, y: y)
    }

    private static func canvasBox(_ line: ExplainOCRLine, reading: ExplainDisplayReading) -> (minX: Double, minY: Double, maxX: Double, maxY: Double)? {
        let scaleX = ExplainShowcase.canvasWidth / reading.displayWidth
        let scaleY = ExplainShowcase.canvasHeight / reading.displayHeight
        let displayMaxY = reading.displayMinY + reading.displayHeight
        let x = (line.minX - reading.displayMinX) * scaleX
        let y = (displayMaxY - (line.minY + line.height)) * scaleY
        let width = line.width * scaleX
        let height = line.height * scaleY
        guard x.isFinite, y.isFinite, width.isFinite, height.isFinite, width > 0, height > 0 else { return nil }
        return (x, y, x + width, y + height)
    }

    private static func onWord(_ point: TalkDraw.Point, line: ExplainOCRLine, reading: ExplainDisplayReading) -> Bool {
        guard let box = canvasBox(line, reading: reading) else { return false }
        let slack = 40.0
        return point.x >= box.minX - slack && point.x <= box.maxX + slack
            && point.y >= box.minY - slack && point.y <= box.maxY + slack
    }

    private static func figurePoints(_ showcase: ExplainShowcase) -> [TalkDraw.Point] {
        var points = showcase.stroke
        for mark in showcase.draw.marks {
            switch mark.shape {
            case .ring(let center, _):
                points.append(center)
            case .arrow(let from, let to):
                points.append(from)
                points.append(to)
            case .ink(let ink):
                points.append(contentsOf: ink)
            case .card(let origin, _):
                if !showcase.travels { points.append(origin) }
            }
        }
        return points.filter { $0.x.isFinite && $0.y.isFinite }
    }

    private static func clamp(dx: Double, dy: Double, points: [TalkDraw.Point]) -> (dx: Double, dy: Double) {
        let margin = 8.0
        let maxX = ExplainShowcase.canvasWidth - margin
        let maxY = ExplainShowcase.canvasHeight - margin
        var loX = -Double.greatestFiniteMagnitude
        var hiX = Double.greatestFiniteMagnitude
        var loY = -Double.greatestFiniteMagnitude
        var hiY = Double.greatestFiniteMagnitude
        for point in points {
            loX = max(loX, margin - point.x)
            hiX = min(hiX, maxX - point.x)
            loY = max(loY, margin - point.y)
            hiY = min(hiY, maxY - point.y)
        }
        guard loX <= hiX, loY <= hiY, dx.isFinite, dy.isFinite else { return (0, 0) }
        return (min(max(dx, loX), hiX), min(max(dy, loY), hiY))
    }

    private static func shift(_ point: TalkDraw.Point, dx: Double, dy: Double) -> TalkDraw.Point {
        TalkDraw.Point(x: point.x + dx, y: point.y + dy)
    }

    private static func shiftMark(_ mark: TalkDraw.Mark, dx: Double, dy: Double, cards: Bool) -> TalkDraw.Mark {
        switch mark.shape {
        case .ring(let center, let radius):
            return TalkDraw.Mark(shape: .ring(center: shift(center, dx: dx, dy: dy), radius: radius), at: mark.at)
        case .arrow(let from, let to):
            return TalkDraw.Mark(shape: .arrow(from: shift(from, dx: dx, dy: dy), to: shift(to, dx: dx, dy: dy)), at: mark.at)
        case .ink(let ink):
            return TalkDraw.Mark(shape: .ink(ink.map { shift($0, dx: dx, dy: dy) }), at: mark.at)
        case .card(let origin, let text):
            guard cards else { return mark }
            return TalkDraw.Mark(shape: .card(origin: shift(origin, dx: dx, dy: dy), text: text), at: mark.at)
        }
    }

    private static func near(_ lhs: TalkDraw.Point, _ rhs: TalkDraw.Point) -> Bool {
        abs(lhs.x - rhs.x) < 0.6 && abs(lhs.y - rhs.y) < 0.6
    }

    private static func contentWords(in request: String) -> [String] {
        var seen: [String] = []
        for word in tokens(request) {
            guard word.count >= 3, !stop.contains(word), !motion.contains(word), !secretWords.contains(word) else { continue }
            if !seen.contains(word) { seen.append(word) }
        }
        return seen
    }

    private static func isSecret(_ text: String) -> Bool {
        let words = tokens(text)
        if words.contains(where: secretWords.contains) { return true }
        let phrase = words.joined(separator: " ")
        return secretPhrases.contains { phrase.contains($0) }
    }

    private static func lineID(_ id: String) -> Bool {
        let bytes = Array(id.utf8)
        return (1...64).contains(bytes.count) && bytes.allSatisfy { byte in
            (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte) || byte == 45 || byte == 95
        }
    }

    private static func tokens(_ text: String) -> [String] {
        let folded = text.replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .lowercased()
        let spaced = folded.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        return String(spaced).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private static let stop: Set<String> = [
        "the", "and", "for", "with", "from", "into", "about", "you", "your",
        "how", "can", "could", "would", "does", "why", "what", "explain", "please",
        "screen", "draw", "annotate", "hey", "zeus", "show", "walk", "through",
        "this", "that", "are", "was",
    ]

    private static let motion: Set<String> = [
        "fly", "flying", "flight", "move", "moving", "motion", "path", "travel", "traveling",
        "rise", "rising", "lift", "drive", "roll", "spin", "jump", "fall", "swim", "run",
    ]

    /// Same words `DriveStep` treats as a secret label. A longer line that contains one is not a target.
    private static let secretWords: Set<String> = [
        "password", "passcode", "passphrase", "pin", "secret", "cvv", "cvc", "otp", "token",
    ]
    private static let secretPhrases = ["card number", "security code", "api key", "verification code"]
}
