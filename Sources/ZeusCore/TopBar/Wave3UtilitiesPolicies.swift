import Foundation

/// Pure policies for Wave 3 everyday tools:
/// - Floating Shelf tray & parked text/link items (#36)
/// - Quick Panel favorite actions (#41)
/// - Radial Menu profiles & nested submenus (#45)
/// - Multi-tab Scratchpad with Markdown export (#46)
/// - Notch Recent Downloads filter & embedded camera toggle (#48)
public enum FloatingShelfPolicy {
    public static let nearCursorTraySettingID = "shelf.nearCursorTray"

    public enum ParkedKind: String, Codable, Equatable, Sendable {
        case file
        case text
        case link
    }

    public struct ParkedItem: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID
        public var kind: ParkedKind
        public var title: String
        public var payload: String
        public var createdAt: Date

        public init(id: UUID = UUID(), kind: ParkedKind, title: String, payload: String, createdAt: Date = Date()) {
            self.id = id
            self.kind = kind
            self.title = title
            self.payload = payload
            self.createdAt = createdAt
        }
    }

    public static func makeParkedTextOrLink(_ raw: String, at date: Date = Date()) -> ParkedItem? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let cleaned = LinkClean.cleaned(trimmed) {
            let host = URLComponents(string: cleaned)?.host ?? cleaned
            return ParkedItem(kind: .link, title: host, payload: cleaned, createdAt: date)
        }
        let firstLine = trimmed.split(whereSeparator: \.isNewline).first.map(String.init) ?? trimmed
        let title = firstLine.count > 36 ? String(firstLine.prefix(35)) + "…" : firstLine
        return ParkedItem(kind: .text, title: title, payload: trimmed, createdAt: date)
    }
}

public enum QuickPanelPolicy {
    public static let enabledSettingID = "quickPanel.enabled"

    public struct Tile: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var symbol: String
        public var shortcutHint: String

        public init(id: String, title: String, symbol: String, shortcutHint: String) {
            self.id = id
            self.title = title
            self.symbol = symbol
            self.shortcutHint = shortcutHint
        }
    }

    public static let defaultTiles: [Tile] = [
        Tile(id: "commandBar", title: "Search & Calc", symbol: "magnifyingglass", shortcutHint: "1"),
        Tile(id: "clipboard", title: "Clipboard", symbol: "doc.on.clipboard", shortcutHint: "2"),
        Tile(id: "scratchpad", title: "Scratchpad", symbol: "square.and.pencil", shortcutHint: "3"),
        Tile(id: "quickToggles", title: "Quick Toggles", symbol: "switch.2", shortcutHint: "4"),
        Tile(id: "quitApps", title: "Quit Apps", symbol: "xmark.app", shortcutHint: "5"),
        Tile(id: "floatingShelf", title: "Drop Shelf", symbol: "tray.and.arrow.down", shortcutHint: "6"),
        Tile(id: "cameraPreview", title: "Camera Mirror", symbol: "camera", shortcutHint: "7"),
        Tile(id: "cleaningLock", title: "Cleaning Lock", symbol: "lock.shield", shortcutHint: "8"),
    ]
}

public enum RadialMenuProfilePolicy {
    public struct Sector: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var symbol: String
        public var submenu: [Sector]

        public init(id: String, title: String, symbol: String, submenu: [Sector] = []) {
            self.id = id
            self.title = title
            self.symbol = symbol
            self.submenu = submenu
        }
    }

    public static let profileChoices: [String] = [
        "Essentials",
        "Windowing",
        "Capture & Media",
    ]

    public static func sectors(forProfile name: String) -> [Sector] {
        switch name {
        case "Windowing":
            return [
                Sector(id: "fill", title: "Fill", symbol: "arrow.up.left.and.arrow.down.right"),
                Sector(id: "snapLeft", title: "Left Half", symbol: "rectangle.lefthalf.filled"),
                Sector(id: "snapRight", title: "Right Half", symbol: "rectangle.righthalf.filled"),
                Sector(id: "snapCenter", title: "Center", symbol: "rectangle.center.inset.filled"),
                Sector(id: "moveNextDisplay", title: "Next Screen", symbol: "display.2"),
                Sector(id: "restoreWindow", title: "Restore", symbol: "arrow.uturn.backward"),
            ]
        case "Capture & Media":
            return [
                Sector(id: "ocr", title: "OCR", symbol: "text.viewfinder"),
                Sector(id: "color", title: "Color", symbol: "eyedropper"),
                Sector(id: "cameraPreview", title: "Camera", symbol: "camera"),
                Sector(id: "micMute", title: "Mic Mute", symbol: "mic.slash"),
                Sector(id: "outputMute", title: "Mute Sound", symbol: "speaker.slash"),
                Sector(id: "cycleOutput", title: "Next Output", symbol: "airplayaudio"),
            ]
        default:
            return [
                Sector(id: "search", title: "Search", symbol: "magnifyingglass"),
                Sector(id: "ocr", title: "OCR", symbol: "text.viewfinder"),
                Sector(id: "color", title: "Color", symbol: "eyedropper"),
                Sector(id: "pastePlain", title: "Plain Paste", symbol: "doc.plaintext"),
                Sector(
                    id: "windowSubmenu",
                    title: "Windows",
                    symbol: "macwindow",
                    submenu: [
                        Sector(id: "fill", title: "Fill", symbol: "arrow.up.left.and.arrow.down.right"),
                        Sector(id: "snapLeft", title: "Left", symbol: "rectangle.lefthalf.filled"),
                        Sector(id: "snapRight", title: "Right", symbol: "rectangle.righthalf.filled"),
                        Sector(id: "moveNextDisplay", title: "Next Display", symbol: "display.2"),
                    ]
                ),
                Sector(id: "scratchpad", title: "Note", symbol: "square.and.pencil"),
            ]
        }
    }
}

public struct ScratchpadTab: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var body: String
    public var updatedAt: Date

    public init(id: UUID = UUID(), title: String, body: String = "", updatedAt: Date = Date()) {
        self.id = id
        self.title = title
        self.body = body
        self.updatedAt = updatedAt
    }
}

public struct ScratchpadTabsState: Codable, Equatable, Sendable {
    public static let maxTabs = 12

    public var tabs: [ScratchpadTab]
    public var activeTabID: UUID

    public init(tabs: [ScratchpadTab]? = nil, activeTabID: UUID? = nil) {
        let initial = (tabs?.isEmpty == false) ? tabs! : [ScratchpadTab(title: "Note 1")]
        self.tabs = initial
        if let active = activeTabID, initial.contains(where: { $0.id == active }) {
            self.activeTabID = active
        } else {
            self.activeTabID = initial[0].id
        }
    }

    public var activeTab: ScratchpadTab {
        tabs.first(where: { $0.id == activeTabID }) ?? tabs[0]
    }

    @discardableResult
    public mutating func addTab(title: String? = nil, at date: Date = Date()) -> ScratchpadTab? {
        guard tabs.count < Self.maxTabs else { return nil }
        let name = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = (name?.isEmpty == false) ? name! : "Note \(tabs.count + 1)"
        let tab = ScratchpadTab(title: resolved, body: "", updatedAt: date)
        tabs.append(tab)
        activeTabID = tab.id
        return tab
    }

    public mutating func updateActiveBody(_ body: String, at date: Date = Date()) {
        guard let idx = tabs.firstIndex(where: { $0.id == activeTabID }) else { return }
        tabs[idx].body = body
        tabs[idx].updatedAt = date
    }

    public mutating func renameTab(id: UUID, to rawTitle: String) {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs[idx].title = String(trimmed.prefix(32))
    }

    public mutating func removeTab(id: UUID) {
        guard tabs.count > 1 else {
            tabs[0].body = ""
            return
        }
        tabs.removeAll { $0.id == id }
        if !tabs.contains(where: { $0.id == activeTabID }) {
            activeTabID = tabs[0].id
        }
    }

    /// Produces a safe `.md` or `.txt` export filename from a tab title.
    public static func safeExportFilename(title: String, ext: String = "md") -> String {
        let cleaned = title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .map { ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") ? $0 : "-" }
        let stem = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let base = stem.isEmpty ? "zeus-note" : String(stem.prefix(48))
        let safeExt = (ext == "txt") ? "txt" : "md"
        return "\(base).\(safeExt)"
    }
}

public enum NotchDownloadsPolicy {
    public static let settingID = "notch.downloadsSection"
    public static let embeddedCameraSettingID = "notch.embeddedCamera"
    public static let maxItems = 12

    private static let ignoredExtensions: Set<String> = [
        "crdownload", "download", "part", "tmp", "partial",
    ]

    public struct Entry: Equatable, Sendable, Identifiable {
        public var id: String { path }
        public var path: String
        public var name: String
        public var sizeBytes: UInt64
        public var modifiedAt: Date

        public init(path: String, name: String, sizeBytes: UInt64, modifiedAt: Date) {
            self.path = path
            self.name = name
            self.sizeBytes = sizeBytes
            self.modifiedAt = modifiedAt
        }
    }

    public static func filterAndSort(_ entries: [Entry], limit: Int = maxItems) -> [Entry] {
        let kept = entries.filter { entry in
            guard !entry.name.isEmpty, !entry.name.hasPrefix(".") else { return false }
            let ext = (entry.name as NSString).pathExtension.lowercased()
            return !ignoredExtensions.contains(ext)
        }
        return Array(
            kept.sorted { $0.modifiedAt > $1.modifiedAt }
                .prefix(max(1, limit))
        )
    }

    public static func formatSize(_ bytes: UInt64) -> String {
        let mb = Double(bytes) / 1_048_576.0
        if mb >= 1024 { return String(format: "%.1f GB", mb / 1024.0) }
        if mb >= 1 { return String(format: "%.1f MB", mb) }
        if bytes >= 1024 { return "\(bytes / 1024) KB" }
        return "\(bytes) B"
    }
}
