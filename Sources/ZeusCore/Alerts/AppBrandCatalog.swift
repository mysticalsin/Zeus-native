import Foundation

/// Apps whose own icon Zeus shows (alerts, lists), identified by bundle id. The icon itself is read from
/// the installed app at runtime (`NSWorkspace.icon(forFile:)`), so no trademark artwork is bundled. This
/// table only says which bundle ids are the same app (stable, beta and renamed builds), where the app
/// usually lives when launch services cannot find it, and a neutral symbol for when it is not installed.
public enum AppBrandCatalog {
    public struct Brand: Equatable, Sendable {
        public var name: String
        public var bundleIDs: [String]
        /// Absolute paths tried when no bundle id resolves.
        public var paths: [String]
        /// An SF Symbol, never a brand mark.
        public var glyph: String
        /// Hosts of the meeting links this app opens, for a call app. Empty for every other app.
        public var linkHosts: [String] = []
    }

    public static let brands: [Brand] = [
        Brand(name: "Spotify", bundleIDs: ["com.spotify.client"], paths: ["/Applications/Spotify.app"], glyph: "music.note"),
        Brand(name: "Google Chrome",
              bundleIDs: ["com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary"],
              paths: ["/Applications/Google Chrome.app"], glyph: "globe"),
        Brand(name: "Notion", bundleIDs: ["notion.id", "com.notion.desktop"], paths: ["/Applications/Notion.app"], glyph: "doc.text"),
        Brand(name: "Notion Calendar", bundleIDs: ["com.cron.electron", "notion.calendar"],
              paths: ["/Applications/Notion Calendar.app"], glyph: "calendar"),
        Brand(name: "Dropbox", bundleIDs: ["com.getdropbox.dropbox"], paths: ["/Applications/Dropbox.app"], glyph: "shippingbox"),
        Brand(name: "Terminal", bundleIDs: ["com.apple.Terminal"], paths: ["/System/Applications/Utilities/Terminal.app"], glyph: "terminal"),
        Brand(name: "iTerm", bundleIDs: ["com.googlecode.iterm2"], paths: ["/Applications/iTerm.app"], glyph: "terminal"),
        Brand(name: "Ghostty", bundleIDs: ["com.mitchellh.ghostty"], paths: ["/Applications/Ghostty.app"], glyph: "terminal"),
        Brand(name: "Warp", bundleIDs: ["dev.warp.Warp-Stable", "dev.warp.Warp"], paths: ["/Applications/Warp.app"], glyph: "terminal"),
        Brand(name: "Alacritty", bundleIDs: ["org.alacritty"], paths: ["/Applications/Alacritty.app"], glyph: "terminal"),
        Brand(name: "kitty", bundleIDs: ["net.kovidgoyal.kitty"], paths: ["/Applications/kitty.app"], glyph: "terminal"),
        Brand(name: "WezTerm", bundleIDs: ["com.github.wez.wezterm"], paths: ["/Applications/WezTerm.app"], glyph: "terminal"),
        Brand(name: "Zoom", bundleIDs: ["us.zoom.xos"], paths: ["/Applications/zoom.us.app"], glyph: "video",
              linkHosts: ["zoom.us"]),
        Brand(name: "Microsoft Teams", bundleIDs: ["com.microsoft.teams2", "com.microsoft.teams"],
              paths: ["/Applications/Microsoft Teams.app"], glyph: "person.2",
              linkHosts: ["teams.microsoft.com", "teams.live.com"]),
        Brand(name: "Webex", bundleIDs: ["Cisco-Systems.Spark", "com.cisco.webexmeetingsapp", "com.webex.meetingmanager"],
              paths: ["/Applications/Webex.app"], glyph: "video", linkHosts: ["webex.com"]),
        Brand(name: "Google Meet", bundleIDs: ["com.google.meet"], paths: ["/Applications/Google Meet.app"], glyph: "video",
              linkHosts: ["meet.google.com"]),
    ]

    public static func brand(for bundleID: String) -> Brand? {
        let key = bundleID.lowercased()
        return brands.first { $0.bundleIDs.contains { $0.lowercased() == key } }
    }

    /// The id itself first, then the other bundle ids of the same app. Always at least `[bundleID]`.
    public static func candidateBundleIDs(for bundleID: String) -> [String] {
        guard let brand = brand(for: bundleID) else { return [bundleID] }
        return [bundleID] + brand.bundleIDs.filter { $0.lowercased() != bundleID.lowercased() }
    }

    public static func fallbackPaths(for bundleID: String) -> [String] { brand(for: bundleID)?.paths ?? [] }

    /// A neutral symbol for a known app, or nil.
    public static func glyph(for bundleID: String) -> String? { brand(for: bundleID)?.glyph }

    /// Words when a bundle has no symbol. A known id stays quiet, the same path `glyph(for:)` takes
    /// when it returns a symbol. The bundle id is not spoken.
    public static func glyphReadout(bundleID: String, note: String = "") -> String {
        AppBrandGlyphReadout.title(bundleID: bundleID, note: note)
    }
}

/// Words when a bundle has no catalog symbol.
///
/// A known id stays quiet. An id that is empty or only space, tab, newline, carriage return, and
/// U+00A0 speaks `No app`. Any other unknown id speaks `Missing`. A note is trimmed to those five
/// scalars. U+200B, U+000B, and U+3000 stay. The bundle id is not spoken.
public enum AppBrandGlyphReadout {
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

    /// Empty when the catalog already has a symbol. Otherwise the reason, then the trimmed note.
    public static func title(bundleID: String, note: String) -> String {
        let id = trimmedNote(bundleID)
        let head: String
        if id.isEmpty {
            head = "No app"
        } else if AppBrandCatalog.brand(for: id) != nil {
            return ""
        } else {
            head = "Missing"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
