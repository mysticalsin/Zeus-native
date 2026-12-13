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
    public static let maxTiles = 12

    public enum TileKind: String, Codable, Equatable, Sendable, CaseIterable {
        case builtIn
        case app
        case file
        case folder
        case url
    }

    public struct Tile: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var symbol: String
        public var shortcutHint: String
        public var kind: TileKind
        public var target: String?

        public init(
            id: String,
            title: String,
            symbol: String,
            shortcutHint: String,
            kind: TileKind = .builtIn,
            target: String? = nil
        ) {
            self.id = id
            self.title = title
            self.symbol = symbol
            self.shortcutHint = shortcutHint
            self.kind = kind
            self.target = target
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

    public static func renumbered(_ tiles: [Tile]) -> [Tile] {
        Array(tiles.prefix(maxTiles)).enumerated().map { idx, tile in
            var copy = tile
            copy.shortcutHint = idx < 9 ? String(idx + 1) : ""
            return copy
        }
    }

    public static func decodeTiles(_ data: Data) -> [Tile]? {
        guard let decoded = try? JSONDecoder().decode([Tile].self, from: data), !decoded.isEmpty else {
            return nil
        }
        return renumbered(decoded)
    }

    public static func encodeTiles(_ tiles: [Tile]) -> Data? {
        try? JSONEncoder().encode(renumbered(tiles))
    }

    /// Strips machine-local `.app`, `.file`, and `.folder` paths and non-HTTPS or local/private links so
    /// Quick Panel tiles are safe for portable dotfiles export and untrusted import.
    public static func portableTiles(_ tiles: [Tile]) -> [Tile] {
        let sanitized: [Tile] = tiles.prefix(40).compactMap { tile in
            let safeTitle = String(tile.title.prefix(80))
            let safeSymbol = String(tile.symbol.prefix(80))
            switch tile.kind {
            case .builtIn:
                return Tile(id: String(tile.id.prefix(80)), title: safeTitle, symbol: safeSymbol, shortcutHint: tile.shortcutHint, kind: .builtIn, target: nil)
            case .url:
                let raw = (tile.target ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !raw.isEmpty, raw.count <= 2_048,
                      !raw.unicodeScalars.contains(where: { $0.value <= 0x20 || $0.value == 0x7f }),
                      let comps = URLComponents(string: raw),
                      comps.scheme?.lowercased() == "https",
                      comps.user == nil, comps.password == nil,
                      let host = comps.host, !host.isEmpty,
                      !ExpiringLinkPolicy.isDisallowedMetadataHost(host) else {
                    return nil
                }
                return Tile(id: String(tile.id.prefix(80)), title: safeTitle, symbol: safeSymbol, shortcutHint: tile.shortcutHint, kind: .url, target: raw)
            case .app, .file, .folder:
                return nil
            }
        }
        return renumbered(sanitized)
    }
}

public enum RadialMenuProfilePolicy {
    public enum SectorKind: String, Codable, Equatable, Sendable, CaseIterable {
        case builtIn
        case app
        case shortcut
        case submenu
    }

    public struct Sector: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var symbol: String
        public var kind: SectorKind
        public var target: String?
        public var submenu: [Sector]

        public init(
            id: String,
            title: String,
            symbol: String,
            kind: SectorKind? = nil,
            target: String? = nil,
            submenu: [Sector] = []
        ) {
            self.id = id
            self.title = title
            self.symbol = symbol
            self.kind = kind ?? (submenu.isEmpty ? .builtIn : .submenu)
            self.target = target
            self.submenu = submenu
        }
    }

    public struct CustomProfile: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var sectors: [Sector]

        public init(id: String = UUID().uuidString, name: String, sectors: [Sector]) {
            self.id = id
            self.name = name
            self.sectors = sectors
        }
    }

    public static let profileChoices: [String] = [
        "Essentials",
        "Windowing",
        "Capture & Media",
    ]

    public static func allProfileNames(customProfiles: [CustomProfile]) -> [String] {
        var names = profileChoices
        for profile in customProfiles {
            let trimmed = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !names.contains(trimmed) {
                names.append(trimmed)
            }
        }
        return names
    }

    public static func sectors(forProfile name: String, customProfiles: [CustomProfile] = []) -> [Sector] {
        if let custom = customProfiles.first(where: { $0.name == name }), !custom.sectors.isEmpty {
            return custom.sectors
        }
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
                Sector(id: "captureSelector", title: "Capture", symbol: "viewfinder"),
                Sector(id: "ocr", title: "OCR", symbol: "text.viewfinder"),
                Sector(id: "qr", title: "QR Scan", symbol: "qrcode.viewfinder"),
                Sector(id: "color", title: "Color", symbol: "eyedropper"),
                Sector(id: "mediaTools", title: "Media Tools", symbol: "film.stack"),
                Sector(id: "cameraPreview", title: "Camera", symbol: "camera"),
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

    public static func decodeCustomProfiles(_ data: Data) -> [CustomProfile] {
        guard data.count <= 1_048_576 else { return [] }
        return (try? JSONDecoder().decode([CustomProfile].self, from: data)) ?? []
    }

    public static func encodeCustomProfiles(_ profiles: [CustomProfile]) -> Data? {
        try? JSONEncoder().encode(profiles)
    }

    public static let maxPortableProfiles = 16
    public static let maxPortableSectorsPerLevel = 12
    public static let maxPortableDepth = 3
    public static let maxPortableTextLength = 80

    /// Recursively strips `.app` paths and `.shortcut` invocations (including inside submenus)
    /// and bounds depth/width/string lengths so untrusted dotfiles cannot DoS or invoke local apps.
    public static func portableSectors(_ sectors: [Sector], depth: Int = 0) -> [Sector] {
        guard depth <= maxPortableDepth else { return [] }
        return sectors.prefix(maxPortableSectorsPerLevel).compactMap { sector in
            let safeID = String(sector.id.prefix(maxPortableTextLength))
            let safeTitle = String(sector.title.prefix(maxPortableTextLength))
            let safeSymbol = String(sector.symbol.prefix(maxPortableTextLength))
            guard !safeID.isEmpty, !safeTitle.isEmpty else { return nil }
            switch sector.kind {
            case .builtIn:
                return Sector(id: safeID, title: safeTitle, symbol: safeSymbol, kind: .builtIn, target: nil, submenu: [])
            case .submenu:
                guard depth < maxPortableDepth else { return nil }
                let cleanedChildren = portableSectors(sector.submenu, depth: depth + 1)
                guard !cleanedChildren.isEmpty else { return nil }
                return Sector(id: safeID, title: safeTitle, symbol: safeSymbol, kind: .submenu, target: nil, submenu: cleanedChildren)
            case .app, .shortcut:
                return nil
            }
        }
    }

    public static func portableProfiles(_ profiles: [CustomProfile]) -> [CustomProfile] {
        profiles.prefix(maxPortableProfiles).compactMap { profile in
            let safeID = String(profile.id.prefix(maxPortableTextLength))
            let safeName = String(profile.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxPortableTextLength))
            guard !safeID.isEmpty, !safeName.isEmpty else { return nil }
            let cleaned = portableSectors(profile.sectors, depth: 0)
            guard !cleaned.isEmpty else { return nil }
            return CustomProfile(id: safeID, name: safeName, sectors: cleaned)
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
