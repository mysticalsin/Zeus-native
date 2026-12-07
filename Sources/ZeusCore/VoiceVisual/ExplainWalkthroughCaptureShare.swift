import Foundation

/// What an explain or a walkthrough may read from a capture, and what may leave the Mac.
///
/// The caller supplies the Screen Recording bit, the words, and the capture revision.
/// This type never calls ScreenCaptureKit, never requests the permission, and never
/// holds image bytes. A missing grant withholds the screen facts. The explain still
/// speaks from its local outline. A walkthrough with no current capture asks the
/// person to confirm and does not invent a click.
public enum ExplainWalkthroughCaptureShare {
    public enum Flow: String, Equatable, Sendable {
        case explain
        case walkthrough
    }

    public enum Withhold: String, Equatable, Sendable {
        case notThisFlow
        case permissionRequired
        case noCapture
        case staleCapture
        case secretOnly
    }

    public struct Word: Equatable, Sendable {
        public var id: String
        public var text: String
        /// True when the word was read from a Zeus window. Those words stay out of a share
        /// until the owner turns on "Show Zeus in screen shares".
        public var fromZeusSurface: Bool
        /// Optional screen bounding box for this word from an already-granted OCR read.
        public var box: VoiceVisualWordBox?

        public init(id: String, text: String, fromZeusSurface: Bool, box: VoiceVisualWordBox? = nil) {
            self.id = id
            self.text = text
            self.fromZeusSurface = fromZeusSurface
            self.box = box
        }
    }

    public struct Offer: Equatable, Sendable {
        public var flow: Flow
        public var utterance: String
        /// Already-known `CGPreflightScreenCaptureAccess` result. This type does not request it.
        public var screenRecordingGranted: Bool
        /// Separate one-shot choice to attach pixels to a model request. Default off.
        public var pixelsAuthorized: Bool
        public var showZeusInShare: Bool
        /// Negative when the caller has no capture for this look.
        public var captureRevision: Int
        public var displayID: String
        public var windowID: String
        public var words: [Word]
        public var wantedTargetID: String?
        /// The revision a walkthrough step is still holding. Nil on the first look.
        public var heldRevision: Int?
        /// Optional display bounds matching the OCR word boxes.
        public var display: VoiceVisualDisplayBox?

        public init(flow: Flow, utterance: String, screenRecordingGranted: Bool, pixelsAuthorized: Bool,
                    showZeusInShare: Bool, captureRevision: Int, displayID: String, windowID: String,
                    words: [Word], wantedTargetID: String?, heldRevision: Int?, display: VoiceVisualDisplayBox? = nil) {
            self.flow = flow
            self.utterance = utterance
            self.screenRecordingGranted = screenRecordingGranted
            self.pixelsAuthorized = pixelsAuthorized
            self.showZeusInShare = showZeusInShare
            self.captureRevision = captureRevision
            self.displayID = displayID
            self.windowID = windowID
            self.words = words
            self.wantedTargetID = wantedTargetID
            self.heldRevision = heldRevision
            self.display = display
        }
    }

    public struct Packet: Equatable, Sendable {
        public var flow: Flow
        /// Set when screen facts are withheld. An explain can still have a local turn.
        public var withhold: Withhold?
        public var sharedWords: [String]
        public var hint: VoiceVisualScreenHint
        public var explainTurn: VoiceVisualExplainTurn?
        public var walkthroughTarget: WalkthroughMachine.Target?
        /// The on-device tour may use a capture it already holds. This is not permission to send it.
        public var localCaptureAllowed: Bool
        /// True only when the owner authorized pixels and the capture has no secret and no hidden Zeus word.
        /// The packet still contains no image bytes.
        public var mayAttachPixels: Bool

        public init(flow: Flow, withhold: Withhold?, sharedWords: [String], hint: VoiceVisualScreenHint,
                    explainTurn: VoiceVisualExplainTurn?, walkthroughTarget: WalkthroughMachine.Target?,
                    localCaptureAllowed: Bool, mayAttachPixels: Bool) {
            self.flow = flow
            self.withhold = withhold
            self.sharedWords = sharedWords
            self.hint = hint
            self.explainTurn = explainTurn
            self.walkthroughTarget = walkthroughTarget
            self.localCaptureAllowed = localCaptureAllowed
            self.mayAttachPixels = mayAttachPixels
        }
    }

    /// Explain owns explain-shaped asks. "How do I", "how can I", and "how could I" are walkthroughs.
    public static func flow(for utterance: String) -> Flow? {
        if VoiceVisualExplainRouter.handles(utterance) { return .explain }
        if isHowTo(utterance) { return .walkthrough }
        return nil
    }

    /// A model line cannot turn pixel attachment on.
    public static func pixelsAuthorized(byUntrusted text: String) -> Bool {
        _ = text
        return false
    }

    /// A model line cannot become a verified walkthrough click.
    public static func verifiedEvent(fromUntrusted text: String) -> WalkthroughMachine.Event? {
        _ = text
        return nil
    }

    public static func admit(_ offer: Offer) -> Packet {
        let mismatched = flowMismatch(offer)
        let granted = offer.screenRecordingGranted
        let display = offer.displayID.trimmingCharacters(in: .whitespacesAndNewlines)
        let window = offer.windowID.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasCapture = granted && offer.captureRevision >= 0 && !display.isEmpty
        let stale = offer.flow == .walkthrough && hasCapture && offer.heldRevision != nil
            && offer.heldRevision != offer.captureRevision
        let anySecret = offer.words.contains { isSecret($0.text) }
        let zeusHidden = offer.words.contains { $0.fromZeusSurface } && !offer.showZeusInShare
        let safe = (mismatched || !hasCapture || stale) ? [] : shareable(offer.words, showZeus: offer.showZeusInShare)
        let withhold: Withhold?
        if mismatched {
            withhold = .notThisFlow
        } else if !granted {
            withhold = .permissionRequired
        } else if offer.captureRevision < 0 || display.isEmpty {
            withhold = .noCapture
        } else if stale {
            withhold = .staleCapture
        } else if safe.isEmpty && anySecret {
            withhold = .secretOnly
        } else {
            withhold = nil
        }
        var hint = VoiceVisualScreenHint()
        if !safe.isEmpty {
            hint.words = safe.map(\.text)
            let safeBoxes = safe.compactMap(\.box)
            if !safeBoxes.isEmpty, let display = offer.display {
                hint.boxes = safeBoxes
                hint.display = display
            }
            if let wanted = offer.wantedTargetID, safe.contains(where: { $0.id == wanted }) {
                hint.targetId = wanted
                hint.captureRevision = offer.captureRevision
            } else if offer.flow == .explain,
                      let subject = VoiceVisualExplainRouter.screenSubject(in: offer.utterance),
                      let match = matchingWord(subject: subject, words: safe) {
                hint.targetId = match.id
                hint.captureRevision = offer.captureRevision
            }
        }
        let target: WalkthroughMachine.Target?
        if offer.flow == .walkthrough, !stale, !window.isEmpty,
           let wanted = offer.wantedTargetID, safe.contains(where: { $0.id == wanted }) {
            target = WalkthroughMachine.Target(id: wanted, captureRevision: offer.captureRevision, windowID: window)
        } else {
            target = nil
        }
        let explainTurn = offer.flow == .explain && !mismatched
            ? VoiceVisualExplainRouter.plan(utterance: offer.utterance, grounding: hint)
            : nil
        let localCaptureAllowed = !mismatched && hasCapture && !stale
        let mayAttachPixels = offer.pixelsAuthorized && localCaptureAllowed && !anySecret && !zeusHidden
        return Packet(flow: offer.flow, withhold: withhold, sharedWords: safe.map(\.text), hint: hint,
                      explainTurn: explainTurn, walkthroughTarget: target,
                      localCaptureAllowed: localCaptureAllowed, mayAttachPixels: mayAttachPixels)
    }

    /// A step the walkthrough machine can start. No current target means the person confirms it.
    /// The step never carries a verified click of its own.
    public static func step(id: String, instruction: String, from offer: Offer) -> WalkthroughMachine.Step? {
        let instruction = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !instruction.isEmpty else { return nil }
        var copy = offer
        copy.flow = .walkthrough
        if copy.utterance.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            copy.utterance = instruction
        }
        let packet = admit(copy)
        let bound = packet.walkthroughTarget
        return WalkthroughMachine.Step(
            id: id,
            instruction: instruction,
            target: bound,
            expected: .click,
            observation: bound == nil ? .unavailable : .resultingState,
            recovery: bound == nil ? .askToConfirm : .reground,
            success: bound == nil ? .userConfirmation : .verifiedObservation,
            needsAccessibility: false,
            textAlternative: instruction
        )
    }

    private static func flowMismatch(_ offer: Offer) -> Bool {
        if offer.utterance.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        switch offer.flow {
        case .explain:
            return !VoiceVisualExplainRouter.handles(offer.utterance)
        case .walkthrough:
            return VoiceVisualExplainRouter.handles(offer.utterance)
        }
    }

    private static func isHowTo(_ utterance: String) -> Bool {
        let key = normalize(utterance)
        guard key.hasPrefix("how can i ") || key.hasPrefix("how do i ") || key.hasPrefix("how could i ") else {
            return false
        }
        return key.split(separator: " ").count > 3
    }

    private static let secretTokens: Set<String> = ["password", "secret", "token", "pin", "passwd", "otp"]

    private static func isSecret(_ text: String) -> Bool {
        Set(normalize(text).split(separator: " ").map(String.init)).contains { secretTokens.contains($0) }
    }

    private static func shareable(_ words: [Word], showZeus: Bool) -> [Word] {
        var seen: Set<String> = []
        var kept: [Word] = []
        for word in words {
            let id = word.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let text = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, !text.isEmpty, seen.insert(id).inserted else { continue }
            if word.fromZeusSurface && !showZeus { continue }
            if isSecret(text) { continue }
            kept.append(Word(id: id, text: text, fromZeusSurface: word.fromZeusSurface, box: word.box))
        }
        return kept
    }

    private static func matchingWord(subject: String, words: [Word]) -> Word? {
        let wanted = Set(normalize(subject).split(separator: " ").map(String.init).filter { $0.count > 2 && !secretTokens.contains($0) })
        guard !wanted.isEmpty else { return nil }
        return words.first { word in
            let seen = Set(normalize(word.text).split(separator: " ").map(String.init))
            return !wanted.isDisjoint(with: seen)
        }
    }

    private static func normalize(_ text: String) -> String {
        let folded = text.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'").lowercased()
        let spaced = folded.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        return String(spaced).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
