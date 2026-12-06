import Foundation

/// Host for the support-folder layout. The macOS app target compiles this file as `.macOS`.
/// A Windows validation package compiles the same file as `.windows`.
public enum ZeusPathHost: String, Sendable, CaseIterable {
    case macOS
    case windows
}

/// Support-folder layout shared by the macOS app target and the Windows validation package.
///
/// The Mac folder stays `Library/Application Support/Zeus` under the home directory.
/// A Windows host uses the roaming application-support directory plus `Zeus`.
/// Display strings use `/` on macOS and `\` on Windows. Foundation `URL` joining uses
/// the separator of the toolchain that compiled the file.
public enum ZeusPathLayout {
    public static let macOSSupportRelative = "Library/Application Support/Zeus"
    public static let windowsSupportFolder = "Zeus"
    public static let binDirectoryName = "bin"
    public static let chromeExtensionDirectoryName = "ChromeExtension"
    public static let runsDirectoryName = "runs"
    public static let socketFileName = "zeus.sock"
    public static let chromeSocketFileName = "chrome.sock"
    public static let insomniaJournalFileName = "insomnia-journal.json"
    public static let handsLogFileName = "hands-commands.log"
    public static let learnedShortcutsFileName = "learned-shortcuts.json"

    /// Child names inside the support folder. Both hosts use these names.
    public static let sharedInteriorNames = [
        binDirectoryName,
        chromeExtensionDirectoryName,
        runsDirectoryName,
        socketFileName,
        chromeSocketFileName,
        insomniaJournalFileName,
        handsLogFileName,
        learnedShortcutsFileName,
    ]

    /// The macOS app target, its linked Apple products, and transports the Windows
    /// package does not compile. `Sources/ZeusCore` is not in this list.
    public static let macOSOnlyMarkers = [
        "Sources/Zeus",
        "ZeusFling",
        "ZeusObjCGuard",
        "ZeusWhisperKit",
        "CZeusVisual",
        "FluidAudio",
        "unix-socket-transport",
        "chrome-native-host-file",
    ]

    /// Windows Chrome native messaging is a registry value. This process does not write it.
    public static let windowsChromeNativeHostRegistry = #"HKCU\Software\Google\Chrome\NativeMessagingHosts\com.zeus.bridge"#

    public static let sharedSource = "Sources/ZeusCore/ZeusPaths.swift"

    public static func separator(on host: ZeusPathHost) -> Character {
        host == .windows ? "\\" : "/"
    }

    public static func supportRelativePath(on host: ZeusPathHost) -> String {
        switch host {
        case .macOS: return macOSSupportRelative
        case .windows: return windowsSupportFolder
        }
    }

    /// Joins `root` and `relative` with `separator`. A root that already ends in that separator is not doubled.
    /// An empty root returns `relative` alone.
    public static func join(root: String, relative: String, separator: Character) -> String {
        if root.isEmpty { return relative }
        if relative.isEmpty { return root }
        if root.hasSuffix(String(separator)) { return root + relative }
        return root + String(separator) + relative
    }

    /// Display path for the support folder. A non-empty override replaces the host root and is not joined.
    public static func supportDisplayPath(home: String, appData: String, override: String?, host: ZeusPathHost) -> String {
        if let override, !override.isEmpty { return override }
        switch host {
        case .macOS:
            return join(root: home, relative: macOSSupportRelative, separator: "/")
        case .windows:
            return join(root: appData, relative: windowsSupportFolder, separator: "\\")
        }
    }

    public static func interiorDisplayPath(support: String, name: String, host: ZeusPathHost) -> String {
        join(root: support, relative: name, separator: separator(on: host))
    }

    /// `shared-source`, `shared-interior`, `macOS-only`, or `unlisted`.
    public static func share(of marker: String) -> String {
        if marker == sharedSource { return "shared-source" }
        if sharedInteriorNames.contains(marker) { return "shared-interior" }
        if macOSOnlyMarkers.contains(marker) { return "macOS-only" }
        return "unlisted"
    }
}

public enum ZeusPaths {
    public static let bundleIdentifier = "app.zeus.mac"
    public static let nativeHostName = "com.zeus.bridge"
    /// Fixed by the public `key` in extension/manifest.json, so it is the same wherever the
    /// unpacked extension is loaded from.
    public static let extensionID = "dkpclhaealkdnnihlccglmonmmjfjobe"

    /// The host this compilation uses. The macOS app target is `.macOS`. Windows is `.windows`.
    /// Linux compiles of this file stay on the Mac layout: the production app target is macOS.
    public static var compiledHost: ZeusPathHost {
        #if os(Windows)
        return .windows
        #else
        return .macOS
        #endif
    }

    /// Support folder for `host`. A non-empty override wins on every host.
    /// macOS appends `Library/Application Support/Zeus` to `home`.
    /// Windows appends `Zeus` to `appData` and does not use the Mac suffix.
    public static func locatedSupportDirectory(home: URL, appData: URL, override: String?, host: ZeusPathHost) -> URL {
        if let override, !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        switch host {
        case .macOS:
            return home.appendingPathComponent(ZeusPathLayout.macOSSupportRelative, isDirectory: true)
        case .windows:
            return appData.appendingPathComponent(ZeusPathLayout.windowsSupportFolder, isDirectory: true)
        }
    }

    /// ~/Library/Application Support/Zeus on the macOS app target.
    /// `ZEUS_SUPPORT_DIR` moves it (tests, a second build), so a ZEUS you are running is never touched.
    /// A Windows compile uses the roaming application-support directory plus `Zeus`.
    public static var supportDirectory: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        #if os(Windows)
        let appData = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? home
        #else
        let appData = home
        #endif
        return locatedSupportDirectory(
            home: home,
            appData: appData,
            override: ProcessInfo.processInfo.environment["ZEUS_SUPPORT_DIR"],
            host: compiledHost)
    }

    /// Unix socket shared by the app, `zeus-hook` and `zeus-bridge`.
    /// `ZEUS_SOCKET` moves just the socket.
    public static var socket: URL {
        if let override = ProcessInfo.processInfo.environment["ZEUS_SOCKET"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        return supportDirectory.appendingPathComponent(ZeusPathLayout.socketFileName)
    }

    /// Served by `zeus-bridge` while Chrome has it running; the app sends browser requests here.
    public static var chromeSocket: URL { supportDirectory.appendingPathComponent(ZeusPathLayout.chromeSocketFileName) }

    /// Stable copies of the helpers, outside the app bundle.
    public static var binDirectory: URL { supportDirectory.appendingPathComponent(ZeusPathLayout.binDirectoryName, isDirectory: true) }

    /// Where "Connect Chrome" puts the unpacked extension for Load unpacked.
    public static var extensionDirectory: URL {
        supportDirectory.appendingPathComponent(ZeusPathLayout.chromeExtensionDirectoryName, isDirectory: true)
    }

    /// The lid-closed (Insomnia) recovery journal, written before every system change.
    public static var insomniaJournal: URL { supportDirectory.appendingPathComponent(ZeusPathLayout.insomniaJournalFileName) }

    /// Every hands command and shell gate verdict, one line each. Local only.
    public static var handsLog: URL { supportDirectory.appendingPathComponent(ZeusPathLayout.handsLogFileName) }

    /// Saved "when I say X, do Y" shortcuts.
    public static var learnedShortcuts: URL { supportDirectory.appendingPathComponent(ZeusPathLayout.learnedShortcutsFileName) }

    /// Working directory for one brain turn.
    public static func runDirectory(turn: UUID) -> URL {
        supportDirectory.appendingPathComponent("\(ZeusPathLayout.runsDirectoryName)/\(turn.uuidString)", isDirectory: true)
    }

    /// macOS Chrome native-host file. Windows Chrome reads the registry value named by
    /// `ZeusPathLayout.windowsChromeNativeHostRegistry`. This function does not write that key.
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
