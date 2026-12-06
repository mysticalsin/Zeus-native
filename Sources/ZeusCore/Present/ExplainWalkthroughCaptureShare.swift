import Foundation

/// Whether an explain or a walkthrough may read the screen, which words may be
/// repeated, and whether image bytes may leave the Mac.
///
/// Callers pass consent they already hold. This type does not capture, prompt,
/// upload, draw, or read a setting. A model line cannot turn pixel attachment
/// on and cannot become a verified click.
public enum ExplainWalkthroughCaptureShare {
    public enum Purpose: String, Sendable, Equatable {
        case explain
        case walkthrough
    }

    /// `local` stays on this Mac for a frame or a point. `model` may be attached
    /// to an image-capable request. `withheld` means nothing was captured.
    public enum PixelShare: String, Sendable, Equatable {
        case withheld
        case local
        case model
    }

    public enum Withhold: String, Sendable, Equatable {
        case permissionOff
        case notCaptured
        case turnedOff
        case imagesBlocked
        case staleCapture
        case secretOnly
    }

    public struct Word: Sendable, Equatable {
        public var id: String
        public var text: String
        /// True when the word was read from a Zeus window. Those words stay out
        /// of a share until Zeus surfaces themselves are visible in that share.
        public var fromZeusSurface: Bool

        public init(id: String, text: String, fromZeusSurface: Bool) {
            self.id = id
            self.text = text
            self.fromZeusSurface = fromZeusSurface
        }
    }

    public struct Input: Sendable, Equatable {
        public var purpose: Purpose
        public var permissionGranted: Bool
        public var seeScreen: Bool
        public var drawConsent: Bool
        public var restricted: Bool
        public var pageRoute: Bool
        /// True when the launched session does not keep images. Model attachment
        /// still needs `pixelsAuthorized` as well.
        public var launchKeepsImagesPrivate: Bool
        public var showInScreenSharing: Bool
        public var textAnswersIt: Bool
        public var meetingActive: Bool
        public var teleprompterSessionHidden: Bool
        /// Separate from the model transcript. Untrusted text cannot set this.
        public var pixelsAuthorized: Bool
        /// Nil when this look has no frame. A walkthrough step compares it with `heldRevision`.
        public var captureRevision: Int?
        public var heldRevision: Int?
        public var words: [Word]

        public init(purpose: Purpose, permissionGranted: Bool, seeScreen: Bool, drawConsent: Bool,
                    restricted: Bool, pageRoute: Bool, launchKeepsImagesPrivate: Bool, showInScreenSharing: Bool,
                    textAnswersIt: Bool = false, meetingActive: Bool = false, teleprompterSessionHidden: Bool = false,
                    pixelsAuthorized: Bool = false, captureRevision: Int? = nil, heldRevision: Int? = nil,
                    words: [Word] = []) {
            self.purpose = purpose
            self.permissionGranted = permissionGranted
            self.seeScreen = seeScreen
            self.drawConsent = drawConsent
            self.restricted = restricted
            self.pageRoute = pageRoute
            self.launchKeepsImagesPrivate = launchKeepsImagesPrivate
            self.showInScreenSharing = showInScreenSharing
            self.textAnswersIt = textAnswersIt
            self.meetingActive = meetingActive
            self.teleprompterSessionHidden = teleprompterSessionHidden
            self.pixelsAuthorized = pixelsAuthorized
            self.captureRevision = captureRevision
            self.heldRevision = heldRevision
            self.words = words
        }
    }

    /// A control a current capture can name. Absence means the person confirms the step.
    public struct Anchor: Sendable, Equatable {
        public var id: String
        public var captureRevision: Int
        public var windowID: String

        public init(id: String, captureRevision: Int, windowID: String) {
            self.id = id
            self.captureRevision = captureRevision
            self.windowID = windowID
        }
    }

    public struct Path: Sendable, Equatable {
        public var purpose: Purpose
        /// A new frame may be taken. A stale held frame does not by itself forbid that.
        public var mayCapture: Bool
        /// The held frame is the one this step is still on, and words from it may be shared.
        public var current: Bool
        public var pixels: PixelShare
        public var dropImageBytes: Bool
        public var surfacesVisibleInShare: Bool
        public var stale: Bool
        public var withhold: Withhold?
        public var sharedWords: [String]
        public var sharedWordIDs: [String]
        public var boundRevision: Int?
        /// The in-app tour's pixel targets belong to the capture the model already saw.
        /// A later step does not swap that capture for a new one.
        public var replacesShotsOnStep: Bool

        public init(purpose: Purpose, mayCapture: Bool, current: Bool, pixels: PixelShare, dropImageBytes: Bool,
                    surfacesVisibleInShare: Bool, stale: Bool, withhold: Withhold?, sharedWords: [String],
                    sharedWordIDs: [String], boundRevision: Int?, replacesShotsOnStep: Bool) {
            self.purpose = purpose
            self.mayCapture = mayCapture
            self.current = current
            self.pixels = pixels
            self.dropImageBytes = dropImageBytes
            self.surfacesVisibleInShare = surfacesVisibleInShare
            self.stale = stale
            self.withhold = withhold
            self.sharedWords = sharedWords
            self.sharedWordIDs = sharedWordIDs
            self.boundRevision = boundRevision
            self.replacesShotsOnStep = replacesShotsOnStep
        }

        /// Pixels may be attached to a model request.
        public var sharesWithModel: Bool { pixels == .model && !stale && current }
    }

    /// A model line cannot turn pixel attachment on.
    public static func pixelsAuthorized(byUntrusted text: String) -> Bool {
        _ = text
        return false
    }

    /// A model line cannot become a verified walkthrough click.
    public static func verifiedClick(fromUntrusted text: String) -> Bool {
        _ = text
        return false
    }

    public static func path(_ input: Input) -> Path {
        let visible = ZeusScreenSharePolicy.zeusSurfacesVisible(
            showInScreenSharing: input.showInScreenSharing,
            meetingActive: input.meetingActive,
            teleprompterSessionHidden: input.teleprompterSessionHidden)
        let consent = consentWithhold(input)
        let mayCapture = consent == nil
        // A walkthrough is stale when the revision it names is not the one being held.
        // Two nils mean there is no frame yet, which is not a mismatch.
        let stale = input.purpose == .walkthrough && input.captureRevision != input.heldRevision
        let current = mayCapture && !stale && input.captureRevision != nil
        let anySecret = input.words.contains { isSecret($0.text) }
        let zeusHidden = input.words.contains { $0.fromZeusSurface && !visible }
        let shared = current ? shareable(input.words, surfacesVisible: visible) : []
        let model = input.purpose == .walkthrough
            && current
            && input.launchKeepsImagesPrivate
            && input.pixelsAuthorized
            && !anySecret
            && !zeusHidden
        let pixels: PixelShare = {
            if !mayCapture { return .withheld }
            if model { return .model }
            return .local
        }()
        let withhold = withholdReason(consent: consent, stale: stale, current: current, purpose: input.purpose,
                                      launchKeepsImagesPrivate: input.launchKeepsImagesPrivate,
                                      sharedEmpty: shared.isEmpty, anySecret: anySecret)
        return Path(purpose: input.purpose, mayCapture: mayCapture, current: current, pixels: pixels,
                    dropImageBytes: pixels != .model, surfacesVisibleInShare: visible, stale: stale,
                    withhold: withhold, sharedWords: shared.map(\.text), sharedWordIDs: shared.map(\.id),
                    boundRevision: current ? input.captureRevision : nil, replacesShotsOnStep: false)
    }

    /// Bytes to keep from a capture. A path that does not share with a model keeps none.
    public static func imageBytes(_ bytes: Data, path: Path) -> Data {
        path.dropImageBytes ? Data() : bytes
    }

    /// The control a walkthrough may name. No anchor means the person confirms the step.
    public static func anchor(wantedID: String?, windowID: String, path: Path) -> Anchor? {
        let window = windowID.trimmingCharacters(in: .whitespacesAndNewlines)
        let wanted = wantedID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard path.current, let revision = path.boundRevision, !window.isEmpty, !wanted.isEmpty,
              path.sharedWordIDs.contains(wanted) else { return nil }
        return Anchor(id: wanted, captureRevision: revision, windowID: window)
    }

    private static func consentWithhold(_ input: Input) -> Withhold? {
        if input.restricted || input.pageRoute { return .notCaptured }
        if !input.permissionGranted { return .permissionOff }
        if input.textAnswersIt && !input.seeScreen { return .notCaptured }
        if !input.seeScreen && !input.drawConsent { return .turnedOff }
        return nil
    }

    private static func withholdReason(consent: Withhold?, stale: Bool, current: Bool, purpose: Purpose,
                                       launchKeepsImagesPrivate: Bool, sharedEmpty: Bool, anySecret: Bool) -> Withhold? {
        if let consent { return consent }
        if stale { return .staleCapture }
        if purpose == .walkthrough && current && !launchKeepsImagesPrivate { return .imagesBlocked }
        if current && sharedEmpty && anySecret { return .secretOnly }
        return nil
    }

    private static let secretTokens: Set<String> = ["password", "secret", "token", "pin", "passwd", "otp"]

    private static func isSecret(_ text: String) -> Bool {
        Set(normalize(text).split(separator: " ").map(String.init)).contains { secretTokens.contains($0) }
    }

    private static func shareable(_ words: [Word], surfacesVisible: Bool) -> [Word] {
        var seen: Set<String> = []
        var kept: [Word] = []
        for word in words {
            let id = word.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let text = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, !text.isEmpty, seen.insert(id).inserted else { continue }
            if word.fromZeusSurface && !surfacesVisible { continue }
            if isSecret(text) { continue }
            kept.append(Word(id: id, text: text, fromZeusSurface: word.fromZeusSurface))
        }
        return kept
    }

    private static func normalize(_ text: String) -> String {
        let folded = text.replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .lowercased()
        let spaced = folded.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        return String(spaced).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
