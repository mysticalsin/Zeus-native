import Foundation

/// The Record page the owner gets. The preferred experience is the fixed grid in
/// `docs/RECORD-LAYOUT.md`: a header, a stage, and a side column. A stored token
/// that names another layout, including a scrolling stage, resolves back here.
public enum RecordExperience: String, Equatable, Sendable, CaseIterable {
    case fixedGrid = "fixedGrid"

    public static let preferred = RecordExperience.fixedGrid
    public static let settingID = "record.experience"

    /// Window tiles on the stage: two columns and three rows, then a pager.
    public static let windowPageColumns = 2
    public static let windowPageRows = 3

    public static var windowPageSize: Int { windowPageColumns * windowPageRows }

    public var isPreferred: Bool { self == Self.preferred }

    /// Empty, unknown, and any non-preferred token stay on the fixed grid.
    public static func resolve(_ stored: String?) -> RecordExperience {
        let token = stored?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard token == preferred.rawValue else { return .preferred }
        return .preferred
    }

    /// A zero or unfinished offer is not a short page. Only a real measurement
    /// below the card scrolls, and only as a fallback under the preferred grid.
    public static func scrolls(offeredHeight: Double, minimumHeight: Double) -> Bool {
        offeredHeight > 0 && minimumHeight > 0 && offeredHeight < minimumHeight
    }
}

/// What the top-bar music capsule may hand to the share sheet. Pure: nothing is
/// opened, copied, or sent. The app shows the sheet only after a press.
public enum MusicCapsuleShare {
    public struct Facts: Equatable, Sendable {
        public var title: String
        public var artist: String
        public var sourceName: String
        public var trackURI: String?
        public var pageURL: String?

        public init(title: String, artist: String, sourceName: String, trackURI: String? = nil, pageURL: String? = nil) {
            self.title = title
            self.artist = artist
            self.sourceName = sourceName
            self.trackURI = trackURI
            self.pageURL = pageURL
        }
    }

    public struct Card: Equatable, Sendable {
        public var text: String
        /// A public https link, or nil when the track has none.
        public var link: String?
        /// Spoken value beside the Share label. The source name is not in it.
        public var spoken: String
        public var label: String
        public var symbol: String
    }

    public static let label = "Share"
    public static let symbol = "square.and.arrow.up"

    /// Nil when the title is empty. The source name is never part of the text.
    public static func card(_ facts: Facts) -> Card? {
        guard let title = line(facts.title, limit: 120) else { return nil }
        let artist = line(facts.artist, limit: 80)
        let text = artist.map { title + " \u{00B7} " + $0 } ?? title
        let spoken = artist.map { title + " by " + $0 } ?? title
        return Card(text: text, link: link(trackURI: facts.trackURI, pageURL: facts.pageURL),
                    spoken: spoken, label: label, symbol: symbol)
    }

    /// The share sheet's items. The line is always first. A link follows only when one exists.
    public static func items(_ card: Card) -> [String] {
        if let link = card.link { return [card.text, link] }
        return [card.text]
    }

    private static func line(_ raw: String, limit: Int) -> String? {
        let collapsed = raw
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        let trimmed = collapsed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.count <= limit { return trimmed }
        let end = trimmed.index(trimmed.startIndex, offsetBy: max(0, limit - 3))
        return String(trimmed[..<end]) + "..."
    }

    private static func link(trackURI: String?, pageURL: String?) -> String? {
        if let track = spotifyOpenURL(trackURI) { return track }
        return publicHTTPS(pageURL)
    }

    /// Matches `ArtworkSource.spotifyTrackID`: a `spotify:track:` id, or an open.spotify.com track URL.
    private static func spotifyOpenURL(_ uri: String?) -> String? {
        guard let id = spotifyTrackID(uri) else { return nil }
        return "https://open.spotify.com/track/\(id)"
    }

    private static func spotifyTrackID(_ uri: String?) -> String? {
        guard let uri else { return nil }
        let parts = uri.split(separator: ":").map(String.init)
        if parts.count == 3, parts[0] == "spotify", parts[1] == "track", isBase62(parts[2]) {
            return parts[2]
        }
        guard let url = URL(string: uri), url.host?.lowercased() == "open.spotify.com" else { return nil }
        let path = url.pathComponents.filter { $0 != "/" }
        guard path.count >= 2, path[path.count - 2] == "track", isBase62(path[path.count - 1]) else { return nil }
        return path[path.count - 1]
    }

    private static func isBase62(_ text: String) -> Bool {
        !text.isEmpty && text.count <= 32 && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    /// https only, a named public host, no credentials and no address.
    private static func publicHTTPS(_ text: String?) -> String? {
        guard let text, let url = URL(string: text), url.scheme?.lowercased() == "https" else { return nil }
        guard url.user == nil, url.password == nil else { return nil }
        guard var host = url.host?.lowercased(), !host.isEmpty else { return nil }
        if host.hasSuffix(".") { host.removeLast() }
        guard host.contains("."), !host.contains(":"), host != "localhost", !host.hasSuffix(".local") else { return nil }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard !labels.contains(where: \.isEmpty) else { return nil }
        let isAddress = labels.allSatisfy { label in
            !label.isEmpty && label.allSatisfy(\.isNumber)
        }
        guard !isAddress else { return nil }
        return url.absoluteString
    }
}
