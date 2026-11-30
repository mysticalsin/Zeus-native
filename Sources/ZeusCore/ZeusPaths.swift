import Foundation

public enum ZeusPaths {
    public static let bundleIdentifier = "app.zeus.mac"
    public static let nativeHostName = "com.zeus.bridge"
    /// Fixed by the public `key` in extension/manifest.json, so it is the same wherever the
    /// unpacked extension is loaded from.
    public static let extensionID = "dkpclhaealkdnnihlccglmonmmjfjobe"

    /// ~/Library/Application Support/Zeus. `ZEUS_SUPPORT_DIR` moves it (tests, a second build),
    /// so a ZEUS you are running is never touched.
    public static var supportDirectory: URL {
        if let override = ProcessInfo.processInfo.environment["ZEUS_SUPPORT_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Zeus", isDirectory: true)
    }

    /// Unix socket shared by the app, `zeus-hook` and `zeus-bridge`.
    /// `ZEUS_SOCKET` moves just the socket.
    public static var socket: URL {
        if let override = ProcessInfo.processInfo.environment["ZEUS_SOCKET"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        return supportDirectory.appendingPathComponent("zeus.sock")
    }

    /// Served by `zeus-bridge` while Chrome has it running; the app sends browser requests here.
    public static var chromeSocket: URL { supportDirectory.appendingPathComponent("chrome.sock") }

    /// Stable copies of the helpers, outside the app bundle.
    public static var binDirectory: URL { supportDirectory.appendingPathComponent("bin", isDirectory: true) }

    /// Where "Connect Chrome" puts the unpacked extension for Load unpacked.
    public static var extensionDirectory: URL {
        supportDirectory.appendingPathComponent("ChromeExtension", isDirectory: true)
    }

    /// The lid-closed (Insomnia) recovery journal, written before every system change.
    public static var insomniaJournal: URL { supportDirectory.appendingPathComponent("insomnia-journal.json") }

    /// Every hands command and shell gate verdict, one line each. Local only.
    public static var handsLog: URL { supportDirectory.appendingPathComponent("hands-commands.log") }

    /// Saved "when I say X, do Y" shortcuts.
    public static var learnedShortcuts: URL { supportDirectory.appendingPathComponent("learned-shortcuts.json") }

    /// Working directory for one brain turn.
    public static func runDirectory(turn: UUID) -> URL {
        supportDirectory.appendingPathComponent("runs/\(turn.uuidString)", isDirectory: true)
    }

    public static var chromeNativeHostManifest: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Google/Chrome/NativeMessagingHosts/\(nativeHostName).json")
    }

    /// Whether `ZEUS_SUPPORT_DIR` moved the support folder.
    /// A missing or empty override stays home, the same gate `supportDirectory` uses.
    /// The override path is not spoken.
    public static func supportReadout(override: String?, note: String = "") -> String {
        ZeusPathReadout.title(override: override, note: note)
    }
}

/// Words for where Zeus keeps its support folder.
///
/// A missing or empty override stays home, the same gate `supportDirectory` uses.
/// Any other override moved the folder. The path is not spoken. A note is trimmed
/// to space, tab, newline, carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum ZeusPathReadout {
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

    /// `Home` when the override is missing or empty. `Moved` otherwise. The path is not spoken.
    public static func title(override: String?, note: String) -> String {
        let head = (override?.isEmpty == false) ? "Moved" : "Home"
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
